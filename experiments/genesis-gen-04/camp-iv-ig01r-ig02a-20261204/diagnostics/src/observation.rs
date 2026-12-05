use std::{
    fs::{self, File, OpenOptions},
    io::{BufRead, BufReader, BufWriter, Read, Write},
    path::{Path, PathBuf},
};

use anyhow::{bail, Context, Result};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};

const SCHEMA: &str = "genesis.ig01.observations/v2";
const MAX_LINE_BYTES: usize = 4 * 1024 * 1024;

pub struct ObservationSink {
    attempt_id: String,
    workload: String,
    layout: String,
    expected: usize,
    next: usize,
    partial: PathBuf,
    final_path: PathBuf,
    writer: BufWriter<File>,
    digest: Sha256,
}

pub fn validate_attempt_id(value: &str) -> Result<()> {
    if value.is_empty()
        || value.len() > 80
        || !value
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
    {
        bail!("invalid attempt identity")
    }
    Ok(())
}

impl ObservationSink {
    pub fn create(
        output_dir: &Path,
        attempt_id: &str,
        workload: &str,
        layout: &str,
        expected: usize,
    ) -> Result<Self> {
        validate_attempt_id(attempt_id)?;
        if workload.is_empty() || layout.is_empty() || expected == 0 || expected > 200 {
            bail!("invalid sink identity or expected record count")
        }
        fs::create_dir_all(output_dir)
            .with_context(|| format!("create observation directory {}", output_dir.display()))?;
        let stem = format!("{attempt_id}-{workload}-{layout}");
        let partial = output_dir.join(format!("{stem}.jsonl.partial"));
        let final_path = output_dir.join(format!("{stem}.jsonl"));
        let file = OpenOptions::new()
            .write(true)
            .create_new(true)
            .open(&partial)
            .with_context(|| format!("create unique partial observation {}", partial.display()))?;
        let mut sink = Self {
            attempt_id: attempt_id.to_owned(),
            workload: workload.to_owned(),
            layout: layout.to_owned(),
            expected,
            next: 0,
            partial,
            final_path,
            writer: BufWriter::new(file),
            digest: Sha256::new(),
        };
        sink.write_line(&json!({
            "record_type": "header",
            "schema": SCHEMA,
            "attempt_id": sink.attempt_id,
            "workload": sink.workload,
            "layout": sink.layout,
            "expected_records": sink.expected,
            "retention": "metadata_and_result_identifiers_only"
        }))?;
        sink.writer.flush()?;
        sink.writer.get_ref().sync_data()?;
        Ok(sink)
    }

    pub fn append(&mut self, sequence: usize, mut observation: Value) -> Result<()> {
        if sequence != self.next || sequence >= self.expected {
            bail!("duplicate, missing, or out-of-order observation sequence")
        }
        if !observation.is_object() {
            bail!("observation must be a JSON object")
        }
        let object = observation.as_object_mut().expect("checked JSON object");
        if object.contains_key("attempt_id") || object.contains_key("sequence") {
            bail!("observation cannot override sink identity fields")
        }
        object.insert("record_type".into(), json!("observation"));
        object.insert("attempt_id".into(), json!(self.attempt_id));
        object.insert("workload".into(), json!(self.workload));
        object.insert("layout".into(), json!(self.layout));
        object.insert("sequence".into(), json!(sequence));
        let mut bytes = serde_json::to_vec(&observation)?;
        bytes.push(b'\n');
        if bytes.len() > MAX_LINE_BYTES {
            bail!("observation record exceeds size limit")
        }
        self.writer.write_all(&bytes)?;
        self.digest.update(&bytes);
        self.writer.flush()?;
        self.writer.get_ref().sync_data()?;
        self.next += 1;
        Ok(())
    }

    pub fn finish(self) -> Result<(PathBuf, String)> {
        if self.next != self.expected {
            bail!("cannot complete an incomplete observation population")
        }
        let digest = format!("{:x}", self.digest.finalize());
        let partial = self.partial.clone();
        let final_path = self.final_path.clone();
        let attempt_id = self.attempt_id.clone();
        let workload = self.workload.clone();
        let layout = self.layout.clone();
        let expected = self.expected;
        let next = self.next;
        let mut writer = self.writer;
        let mut bytes = serde_json::to_vec(&json!({
            "record_type": "complete",
            "schema": SCHEMA,
            "attempt_id": attempt_id,
            "workload": workload,
            "layout": layout,
            "observed_records": next,
            "observations_sha256": digest
        }))?;
        bytes.push(b'\n');
        writer.write_all(&bytes)?;
        writer.flush()?;
        writer.get_ref().sync_all()?;
        drop(writer);
        verify_file(&partial, &attempt_id, &workload, &layout, expected)?;
        fs::rename(&partial, &final_path)
            .with_context(|| format!("publish verified observation {}", final_path.display()))?;
        let verified = verify_file(&final_path, &attempt_id, &workload, &layout, expected)?;
        Ok((final_path, verified))
    }

    fn write_line(&mut self, value: &Value) -> Result<()> {
        let mut bytes = serde_json::to_vec(value)?;
        bytes.push(b'\n');
        self.writer.write_all(&bytes)?;
        Ok(())
    }
}

pub fn verify_file(
    path: &Path,
    attempt_id: &str,
    workload: &str,
    layout: &str,
    expected: usize,
) -> Result<String> {
    let file =
        File::open(path).with_context(|| format!("reopen observation {}", path.display()))?;
    let mut reader = BufReader::new(file);
    let mut line = Vec::new();
    let mut digest = Sha256::new();
    let mut expected_sequence = 0usize;
    let mut saw_header = false;
    let mut saw_footer = false;
    while reader.read_until(b'\n', &mut line)? != 0 {
        if line.len() > MAX_LINE_BYTES || line.last() != Some(&b'\n') {
            bail!("truncated or oversized observation line")
        }
        let parsed: Value = serde_json::from_slice(&line[..line.len() - 1])
            .context("malformed observation line")?;
        match parsed["record_type"]
            .as_str()
            .context("missing record type")?
        {
            "header" => {
                if saw_header || expected_sequence != 0 || saw_footer {
                    bail!("duplicate or misplaced observation header")
                }
                if parsed["schema"] != SCHEMA
                    || parsed["attempt_id"] != attempt_id
                    || parsed["workload"] != workload
                    || parsed["layout"] != layout
                    || parsed["expected_records"].as_u64() != Some(expected as u64)
                {
                    bail!("observation header identity mismatch")
                }
                saw_header = true;
            }
            "observation" => {
                if !saw_header || saw_footer {
                    bail!("misplaced observation record")
                }
                if parsed["attempt_id"] != attempt_id
                    || parsed["workload"] != workload
                    || parsed["layout"] != layout
                    || parsed["sequence"].as_u64() != Some(expected_sequence as u64)
                {
                    bail!("mixed identity, duplicate, missing, or out-of-order observation")
                }
                digest.update(&line);
                expected_sequence += 1;
            }
            "complete" => {
                if !saw_header || saw_footer || expected_sequence != expected {
                    bail!("missing observations, duplicate footer, or misplaced completion")
                }
                let actual = format!("{:x}", digest.clone().finalize());
                if parsed["schema"] != SCHEMA
                    || parsed["attempt_id"] != attempt_id
                    || parsed["workload"] != workload
                    || parsed["layout"] != layout
                    || parsed["observed_records"].as_u64() != Some(expected as u64)
                    || parsed["observations_sha256"] != actual
                {
                    bail!("completion identity, count, or integrity mismatch")
                }
                saw_footer = true;
            }
            _ => bail!("unknown observation record type"),
        }
        line.clear();
    }
    if !saw_header || !saw_footer || expected_sequence != expected {
        bail!("observation file lacks a complete verified population")
    }
    let mut file = File::open(path)?;
    let mut whole_file = Sha256::new();
    let mut buffer = [0u8; 64 * 1024];
    loop {
        let n = file.read(&mut buffer)?;
        if n == 0 {
            break;
        }
        whole_file.update(&buffer[..n]);
    }
    Ok(format!("{:x}", whole_file.finalize()))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{
        env,
        time::{SystemTime, UNIX_EPOCH},
    };

    fn temp_dir(label: &str) -> PathBuf {
        let stamp = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        env::temp_dir().join(format!("genesis-ig02a-{label}-{stamp}"))
    }

    #[test]
    fn actual_sink_round_trips_durable_records() {
        let dir = temp_dir("sink");
        let mut sink =
            ObservationSink::create(&dir, "ig02a-a001", "synthetic", "IDX-P2", 3).unwrap();
        for i in 0..3 {
            sink.append(
                i,
                json!({"query_digest": format!("q{i}"), "status": "complete", "result_ids": [i]}),
            )
            .unwrap();
        }
        let (path, _) = sink.finish().unwrap();
        assert!(path.exists());
        let _ = fs::remove_dir_all(dir);
    }

    #[test]
    fn rejects_invalid_attempt_identity_and_duplicate_sequence() {
        assert!(validate_attempt_id("../bad").is_err());
        let dir = temp_dir("dup");
        let mut sink =
            ObservationSink::create(&dir, "ig02a-a001", "synthetic", "IDX-P2", 2).unwrap();
        sink.append(0, json!({"status": "complete"})).unwrap();
        assert!(sink.append(0, json!({"status": "complete"})).is_err());
        drop(sink);
        let _ = fs::remove_dir_all(dir);
    }

    #[test]
    fn rejects_missing_footer_truncation_mixed_identity_and_corruption() {
        let dir = temp_dir("negative");
        let mut sink =
            ObservationSink::create(&dir, "ig02a-a001", "synthetic", "IDX-P2", 1).unwrap();
        sink.append(0, json!({"status": "complete"})).unwrap();
        let partial = sink.partial.clone();
        drop(sink);
        assert!(verify_file(&partial, "ig02a-a001", "synthetic", "IDX-P2", 1).is_err());
        fs::write(&partial, b"{\"record_type\":\"header\"}\n{broken\n").unwrap();
        assert!(verify_file(&partial, "ig02a-a001", "synthetic", "IDX-P2", 1).is_err());
        let _ = fs::remove_dir_all(dir);
    }

    #[test]
    fn verifier_rejects_missing_duplicate_and_mixed_identity_rows() {
        let dir = temp_dir("sequence-controls");
        let mut sink =
            ObservationSink::create(&dir, "ig02a-a001", "synthetic", "IDX-P2", 2).unwrap();
        sink.append(0, json!({"status": "complete", "result_ids": [1]}))
            .unwrap();
        sink.append(1, json!({"status": "complete", "result_ids": [2]}))
            .unwrap();
        let (valid, _) = sink.finish().unwrap();
        let text = fs::read_to_string(valid).unwrap();
        let lines: Vec<_> = text.lines().collect();

        let missing = dir.join("missing.jsonl");
        fs::write(
            &missing,
            format!("{}\n{}\n{}\n", lines[0], lines[1], lines[3]),
        )
        .unwrap();
        assert!(verify_file(&missing, "ig02a-a001", "synthetic", "IDX-P2", 2).is_err());

        let duplicate = dir.join("duplicate.jsonl");
        fs::write(
            &duplicate,
            format!("{}\n{}\n{}\n{}\n", lines[0], lines[1], lines[1], lines[3]),
        )
        .unwrap();
        assert!(verify_file(&duplicate, "ig02a-a001", "synthetic", "IDX-P2", 2).is_err());

        let mixed = dir.join("mixed.jsonl");
        let mut row: Value = serde_json::from_str(lines[1]).unwrap();
        row["attempt_id"] = json!("other-attempt");
        fs::write(
            &mixed,
            format!(
                "{}\n{}\n{}\n{}\n",
                lines[0],
                serde_json::to_string(&row).unwrap(),
                lines[2],
                lines[3]
            ),
        )
        .unwrap();
        assert!(verify_file(&mixed, "ig02a-a001", "synthetic", "IDX-P2", 2).is_err());

        let _ = fs::remove_dir_all(dir);
    }

    #[test]
    fn rejects_invalid_output_parent() {
        let dir = temp_dir("bad-parent");
        fs::create_dir_all(&dir).unwrap();
        let file = dir.join("not-a-directory");
        fs::write(&file, b"x").unwrap();
        assert!(ObservationSink::create(
            &file.join("child"),
            "ig02a-a001",
            "synthetic",
            "IDX-P2",
            1
        )
        .is_err());
        let _ = fs::remove_dir_all(dir);
    }
}
