//! Append-only, fail-closed persistence for IG-01M observation populations.
//!
//! Each attempt writes to a sibling `.partial` file, emits an explicit completion
//! record only after the declared population is complete, syncs it, then renames it
//! into place. `verify_population` independently reopens and validates the records.

use serde::{Deserialize, Serialize};
use serde_json::Value;
use sha2::{Digest, Sha256};
use std::fs::{self, File, OpenOptions};
use std::io::{self, Read, Write};
use std::path::{Path, PathBuf};

pub const POPULATION_SCHEMA: &str = "genesis.ig01m.observation-population/v1";

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct ExpectedPopulation {
    pub attempt_id: String,
    pub workload_id: String,
    pub source_sha256: String,
    pub observation_count: u64,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Observation {
    pub attempt_id: String,
    pub workload_id: String,
    pub source_sha256: String,
    pub sequence: u64,
    pub payload: Value,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct VerificationReceipt {
    pub attempt_id: String,
    pub workload_id: String,
    pub source_sha256: String,
    pub observation_count: u64,
    pub observation_sha256: String,
    pub file_bytes: u64,
}

#[derive(Serialize, Deserialize)]
#[serde(tag = "record_type", rename_all = "snake_case")]
enum PopulationRecord {
    Header {
        schema: String,
        attempt_id: String,
        workload_id: String,
        source_sha256: String,
        expected_observations: u64,
    },
    Observation {
        attempt_id: String,
        workload_id: String,
        source_sha256: String,
        sequence: u64,
        payload: Value,
    },
    Complete {
        attempt_id: String,
        workload_id: String,
        source_sha256: String,
        observation_count: u64,
        observation_sha256: String,
    },
}

pub struct PopulationWriter {
    final_path: PathBuf,
    partial_path: PathBuf,
    expected: ExpectedPopulation,
    file: Option<File>,
    next_sequence: u64,
    observation_hash: Sha256,
}

impl PopulationWriter {
    pub fn create(path: impl AsRef<Path>, expected: ExpectedPopulation) -> io::Result<Self> {
        validate_expected(&expected).map_err(|message| io::Error::new(io::ErrorKind::InvalidInput, message))?;
        let final_path = path.as_ref().to_path_buf();
        if final_path.exists() {
            return Err(io::Error::new(
                io::ErrorKind::AlreadyExists,
                "refusing to overwrite an existing observation population",
            ));
        }
        let partial_path = partial_path(&final_path);
        let mut file = OpenOptions::new().write(true).create_new(true).open(&partial_path)?;
        let header = PopulationRecord::Header {
            schema: POPULATION_SCHEMA.to_owned(),
            attempt_id: expected.attempt_id.clone(),
            workload_id: expected.workload_id.clone(),
            source_sha256: expected.source_sha256.clone(),
            expected_observations: expected.observation_count,
        };
        write_record(&mut file, &header)?;
        Ok(Self {
            final_path,
            partial_path,
            expected,
            file: Some(file),
            next_sequence: 0,
            observation_hash: Sha256::new(),
        })
    }

    pub fn append(&mut self, observation: &Observation) -> Result<(), String> {
        if observation.attempt_id != self.expected.attempt_id
            || observation.workload_id != self.expected.workload_id
            || observation.source_sha256 != self.expected.source_sha256
        {
            return Err("observation binding mismatch".to_owned());
        }
        if observation.sequence != self.next_sequence {
            return Err(format!(
                "observation sequence mismatch: expected {}, got {}",
                self.next_sequence, observation.sequence
            ));
        }
        if self.next_sequence >= self.expected.observation_count {
            return Err("observation count exceeds declared population".to_owned());
        }
        let record = PopulationRecord::Observation {
            attempt_id: observation.attempt_id.clone(),
            workload_id: observation.workload_id.clone(),
            source_sha256: observation.source_sha256.clone(),
            sequence: observation.sequence,
            payload: observation.payload.clone(),
        };
        let bytes = serde_json::to_vec(&record).map_err(|error| error.to_string())?;
        let file = self.file.as_mut().ok_or_else(|| "writer is already finalized".to_owned())?;
        file.write_all(&bytes).map_err(|error| error.to_string())?;
        file.write_all(b"\n").map_err(|error| error.to_string())?;
        self.observation_hash.update(&bytes);
        self.observation_hash.update(b"\n");
        self.next_sequence += 1;
        Ok(())
    }

    pub fn finish(mut self) -> Result<VerificationReceipt, String> {
        if self.next_sequence != self.expected.observation_count {
            return Err(format!(
                "incomplete population: expected {}, wrote {}",
                self.expected.observation_count, self.next_sequence
            ));
        }
        let observation_sha256 = format!("{:x}", self.observation_hash.clone().finalize());
        let complete = PopulationRecord::Complete {
            attempt_id: self.expected.attempt_id.clone(),
            workload_id: self.expected.workload_id.clone(),
            source_sha256: self.expected.source_sha256.clone(),
            observation_count: self.next_sequence,
            observation_sha256,
        };
        let file = self.file.as_mut().ok_or_else(|| "writer is already finalized".to_owned())?;
        write_record(file, &complete).map_err(|error| error.to_string())?;
        file.flush().map_err(|error| error.to_string())?;
        file.sync_all().map_err(|error| error.to_string())?;
        self.file.take();
        fs::rename(&self.partial_path, &self.final_path).map_err(|error| error.to_string())?;
        verify_population(&self.final_path, &self.expected)
    }

    pub fn partial_path(&self) -> &Path {
        &self.partial_path
    }
}

pub fn verify_population(
    path: impl AsRef<Path>,
    expected: &ExpectedPopulation,
) -> Result<VerificationReceipt, String> {
    validate_expected(expected)?;
    let path = path.as_ref();
    let mut bytes = Vec::new();
    File::open(path)
        .and_then(|mut file| file.read_to_end(&mut bytes))
        .map_err(|error| error.to_string())?;
    if bytes.is_empty() || !bytes.ends_with(b"\n") {
        return Err("truncated population: final record is not newline-terminated".to_owned());
    }

    let mut header_seen = false;
    let mut complete_seen = false;
    let mut next_sequence = 0_u64;
    let mut observation_hash = Sha256::new();
    for (line_index, raw_line) in bytes.split_inclusive(|byte| *byte == b'\n').enumerate() {
        if complete_seen {
            return Err("records follow the completion marker".to_owned());
        }
        let line = raw_line
            .strip_suffix(b"\n")
            .ok_or_else(|| "truncated record".to_owned())?;
        let record: PopulationRecord = serde_json::from_slice(line)
            .map_err(|error| format!("malformed record {}: {error}", line_index + 1))?;
        match record {
            PopulationRecord::Header {
                schema,
                attempt_id,
                workload_id,
                source_sha256,
                expected_observations,
            } if line_index == 0 && !header_seen => {
                if schema != POPULATION_SCHEMA
                    || attempt_id != expected.attempt_id
                    || workload_id != expected.workload_id
                    || source_sha256 != expected.source_sha256
                    || expected_observations != expected.observation_count
                {
                    return Err("header identity or expected population mismatch".to_owned());
                }
                header_seen = true;
            }
            PopulationRecord::Header { .. } => {
                return Err("duplicate or misplaced population header".to_owned())
            }
            PopulationRecord::Observation {
                attempt_id,
                workload_id,
                source_sha256,
                sequence,
                ..
            } => {
                if !header_seen || complete_seen {
                    return Err("observation outside the open population".to_owned());
                }
                if attempt_id != expected.attempt_id
                    || workload_id != expected.workload_id
                    || source_sha256 != expected.source_sha256
                {
                    return Err("observation binding mismatch".to_owned());
                }
                if sequence != next_sequence {
                    return Err(format!(
                        "observation sequence mismatch: expected {next_sequence}, got {sequence}"
                    ));
                }
                if next_sequence >= expected.observation_count {
                    return Err("observation count exceeds declared population".to_owned());
                }
                observation_hash.update(raw_line);
                next_sequence += 1;
            }
            PopulationRecord::Complete {
                attempt_id,
                workload_id,
                source_sha256,
                observation_count,
                observation_sha256,
            } => {
                if !header_seen {
                    return Err("completion marker precedes header".to_owned());
                }
                if attempt_id != expected.attempt_id
                    || workload_id != expected.workload_id
                    || source_sha256 != expected.source_sha256
                {
                    return Err("completion binding mismatch".to_owned());
                }
                if observation_count != expected.observation_count
                    || next_sequence != expected.observation_count
                {
                    return Err(format!(
                        "incomplete population: expected {}, observed {}, marker declares {}",
                        expected.observation_count, next_sequence, observation_count
                    ));
                }
                let calculated = format!("{:x}", observation_hash.clone().finalize());
                if observation_sha256 != calculated {
                    return Err("observation payload digest mismatch".to_owned());
                }
                complete_seen = true;
            }
        }
    }
    if !header_seen {
        return Err("population header is missing".to_owned());
    }
    if !complete_seen {
        return Err("completion marker is missing".to_owned());
    }
    Ok(VerificationReceipt {
        attempt_id: expected.attempt_id.clone(),
        workload_id: expected.workload_id.clone(),
        source_sha256: expected.source_sha256.clone(),
        observation_count: next_sequence,
        observation_sha256: format!("{:x}", observation_hash.finalize()),
        file_bytes: bytes.len() as u64,
    })
}

fn validate_expected(expected: &ExpectedPopulation) -> Result<(), String> {
    if expected.attempt_id.trim().is_empty()
        || expected.workload_id.trim().is_empty()
        || expected.source_sha256.trim().is_empty()
    {
        return Err("population identity fields must be non-empty".to_owned());
    }
    if expected.observation_count == 0 {
        return Err("empty observation populations are not admissible".to_owned());
    }
    Ok(())
}

fn partial_path(path: &Path) -> PathBuf {
    let mut name = path.as_os_str().to_os_string();
    name.push(".partial");
    PathBuf::from(name)
}

fn write_record(file: &mut File, record: &PopulationRecord) -> io::Result<()> {
    serde_json::to_writer(&mut *file, record).map_err(io::Error::other)?;
    file.write_all(b"\n")
}
