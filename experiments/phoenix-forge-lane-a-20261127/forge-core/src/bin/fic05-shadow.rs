//! FIC-05 · Shadow comparison: forge-producer beside the current Phoenix
//! producer, speaking the same resident protocol, on Complete Enoch revisions.
//!
//! Diagnostic only. Both producers run as separate processes started by this
//! harness (the running Phoenix apps and their producers are not touched).
//! Nothing is published into any operational graph. Request and output
//! artifacts contain text, so they live in a transient work directory and are
//! deleted after each comparison. Receipt is metadata only.
//!
//! Output equality is NOT a pass criterion (different extraction policies).
//! Evaluated independently: protocol compatibility, contract validity,
//! structural agreement, mention-span agreement, identity continuity across
//! revisions, latency and memory.

use anyhow::{bail, ensure, Context, Result};
use forge_core::{
    edits::Edits,
    keys::{ner_dependency, NerConfig},
    pins,
    revision::build_revision,
    util::{elapsed_micros, hex, write_receipt_new},
};
use phoenix_analysis_contract::{
    open_analysis_artifact, open_producer_coordinator, open_structural_artifact, write_message_new,
    DocumentAnalysisRequestBinding, PhoenixAnalysisRequestV1, ANALYSIS_CONTRACT,
};
use serde_json::{json, Value};
use std::{
    collections::{BTreeMap, BTreeSet},
    io::{BufRead, BufReader, Write},
    path::{Path, PathBuf},
    process::{Child, ChildStdin, Command, Stdio},
    sync::{mpsc, Arc},
    time::{Duration, Instant},
};

const SCHEMA: &str = "phoenix_forge_fic05_shadow_v01";
const DOC_ID: &str = "forge-shadow/complete-enoch";

struct Producer {
    name: &'static str,
    child: Child,
    input: ChildStdin,
    lines: mpsc::Receiver<String>,
    ready_fields: usize,
    warm_micros: u64,
}

impl Producer {
    fn start(name: &'static str, exe: &Path, ner: &Path, nli: &Path, env: &[(&str, &Path)]) -> Result<Self> {
        let started = Instant::now();
        let mut cmd = Command::new(exe);
        cmd.arg("serve").arg(ner).arg(nli).stdin(Stdio::piped()).stdout(Stdio::piped()).stderr(Stdio::null());
        if let Some(dir) = exe.parent() {
            cmd.current_dir(dir);
        }
        for (k, v) in env {
            cmd.env(k, v);
        }
        let mut child = cmd.spawn().with_context(|| format!("start {name}"))?;
        let input = child.stdin.take().context("stdin")?;
        let stdout = child.stdout.take().context("stdout")?;
        let (tx, lines) = mpsc::channel();
        std::thread::spawn(move || {
            let mut reader = BufReader::new(stdout);
            let mut line = String::new();
            while reader.read_line(&mut line).map(|n| n > 0).unwrap_or(false) {
                if tx.send(line.trim_end().to_owned()).is_err() {
                    break;
                }
                line.clear();
            }
        });
        let mut p = Self { name, child, input, lines, ready_fields: 0, warm_micros: 0 };
        let ready = p.control(Duration::from_secs(900))?;
        ensure!(ready.first().map(String::as_str) == Some("READY"), "{name}: expected READY, got {ready:?}");
        p.ready_fields = ready.len();
        p.warm_micros = elapsed_micros(started);
        Ok(p)
    }

    fn control(&mut self, timeout: Duration) -> Result<Vec<String>> {
        let deadline = Instant::now() + timeout;
        loop {
            let left = deadline.saturating_duration_since(Instant::now());
            let line = self.lines.recv_timeout(left).with_context(|| format!("{}: control timeout", self.name))?;
            if let Some(rest) = line.strip_prefix("PHOENIX_CONTROL\t") {
                return Ok(rest.split('\t').map(str::to_owned).collect());
            }
        }
    }

    fn analyze(&mut self, req: &Path, out: &Path, st: &Path, co: &Path) -> Result<(bool, String, u64)> {
        let started = Instant::now();
        writeln!(self.input, "ANALYZE\t{}\t{}\t{}\t{}", req.display(), out.display(), st.display(), co.display())?;
        self.input.flush()?;
        let fields = self.control(Duration::from_secs(1800))?;
        let micros = elapsed_micros(started);
        match fields.first().map(String::as_str) {
            Some("DONE") => Ok((true, String::new(), micros)),
            Some("ERROR") => Ok((false, fields.get(1).cloned().unwrap_or_default(), micros)),
            other => bail!("{}: unexpected control {other:?}", self.name),
        }
    }

    fn shutdown(mut self) -> Result<bool> {
        let _ = writeln!(self.input, "SHUTDOWN");
        let _ = self.input.flush();
        let bye = self.control(Duration::from_secs(60)).map(|f| f.first().map(String::as_str) == Some("BYE")).unwrap_or(false);
        let _ = self.child.wait();
        Ok(bye)
    }

    fn peak_working_set(&self) -> Option<u64> {
        peak_of(&self.child)
    }
}

#[cfg(windows)]
fn peak_of(child: &Child) -> Option<u64> {
    use std::os::windows::io::AsRawHandle;
    #[repr(C)]
    struct C { cb: u32, f: u32, peak: usize, ws: usize, a: usize, b: usize, c: usize, d: usize, e: usize, g: usize }
    #[link(name = "psapi")]
    extern "system" {
        fn GetProcessMemoryInfo(p: *mut std::ffi::c_void, c: *mut C, s: u32) -> i32;
    }
    let mut c = C { cb: std::mem::size_of::<C>() as u32, f: 0, peak: 0, ws: 0, a: 0, b: 0, c: 0, d: 0, e: 0, g: 0 };
    // SAFETY: valid child process handle; buffer sized as PSAPI requires.
    let ok = unsafe { GetProcessMemoryInfo(child.as_raw_handle() as _, &mut c, std::mem::size_of::<C>() as u32) };
    (ok != 0).then_some(c.peak as u64)
}
#[cfg(not(windows))]
fn peak_of(_: &Child) -> Option<u64> {
    None
}

struct Observed {
    ok: bool,
    error: String,
    micros: u64,
    contract_valid: bool,
    mentions: Vec<(u32, u32, u64, String)>, // start, end, mention_id, kind tag
    entities: usize,
    entity_ids: BTreeSet<u64>,
    chunks: Vec<(u32, u32, u64)>,
    sentences: Vec<(u32, u32, u64)>,
    capabilities: Vec<String>,
}

fn observe(p: &mut Producer, dir: &Path, req: &Path, tag: &str) -> Result<Observed> {
    let out = dir.join(format!("{tag}.pnda"));
    let st = dir.join(format!("{tag}.pnst"));
    let co = dir.join(format!("{tag}.pnpc"));
    let (ok, error, micros) = p.analyze(req, &out, &st, &co)?;
    let mut o = Observed { ok, error, micros, contract_valid: false, mentions: vec![], entities: 0, entity_ids: BTreeSet::new(),
        chunks: vec![], sentences: vec![], capabilities: vec![] };
    if ok {
        let a = open_analysis_artifact(&out)?;
        let s = open_structural_artifact(&st)?;
        let c = open_producer_coordinator(&co)?;
        let (an, sn, cn) = (a.analysis(), s.structural(), c.coordinator());
        o.contract_valid = an.validate().is_ok() && sn.validate().is_ok() && cn.validate_preliminary(an, sn).is_ok();
        let kinds: BTreeMap<u64, String> = an.ner.entities.iter().map(|e| (e.stable_id, format!("{:?}:{}", e.kind, e.custom_kind.clone().unwrap_or_default()))).collect();
        o.mentions = an.ner.mentions.iter().map(|m| (m.start, m.end, m.mention_id, kinds[&m.entity_id].clone())).collect();
        o.mentions.sort();
        o.entities = an.ner.entities.len();
        o.entity_ids = an.ner.entities.iter().map(|e| e.stable_id).collect();
        o.chunks = sn.chunks.iter().map(|c| (c.start, c.end, c.content_hash)).collect();
        o.sentences = sn.sentences.iter().map(|c| (c.start, c.end, c.content_hash)).collect();
        o.capabilities = cn.capabilities.iter().map(|c| format!("{:?}:{:?}:{:?}", c.product, c.state, c.output_count)).collect();
        drop((a, s, c));
    }
    for f in [&out, &st, &co] {
        let _ = std::fs::remove_file(f);
    }
    Ok(o)
}

fn main() -> Result<()> {
    let args = std::env::args_os().skip(1).map(PathBuf::from).collect::<Vec<_>>();
    if args.len() != 9 {
        bail!("usage: fic05-shadow SOURCE FORGE_PRODUCER FORGE_MODEL_ROOT ORT_DLL BRIDGE_EXE APP_NER_ROOT APP_NLI_ROOT WORK_DIR OUTPUT");
    }
    ensure!(!args[8].exists(), "refusing to overwrite an existing receipt");
    ensure!(!args[7].exists(), "work directory must not exist (it is created and removed)");
    std::fs::create_dir_all(&args[7])?;
    let result = run(&args);
    let _ = std::fs::remove_dir_all(&args[7]);
    let receipt = match result {
        Ok(r) => r,
        Err(e) => json!({"schema":SCHEMA,"status":"FAIL","failure_detail":format!("{e:#}"),"retention":{"transient_work_directory_removed":!args[7].exists()}}),
    };
    write_receipt_new(&args[8], &receipt)?;
    println!("{}", receipt["status"]);
    Ok(())
}

fn run(args: &[PathBuf]) -> Result<Value> {
    let total = Instant::now();
    let source = pins::read_pinned_source(&args[0])?;
    let work = &args[7];
    // Revisions (built in-process from the pinned source).
    let runtime = pins::verify_model_runtime(&args[2], &args[3])?;
    let dep = ner_dependency(&runtime, &NerConfig::reference(4));
    let r0 = build_revision(Arc::from(source.as_str()), &dep, pins::CHUNK_WORDS, pins::OVERLAP_WORDS)?;
    let e = Edits::new(&r0);
    let revisions: Vec<(&str, String)> = vec![
        ("R0_pristine", source.clone()),
        ("R1_character_edit", e.substitute_char(12)?),
        ("R2_line_insertion", e.insert_line(6)?),
        ("R3_chapter_move", e.move_chapter(4, 18)),
        ("R4_unchanged_repeat", e.move_chapter(4, 18)),
    ];

    let mut bridge = Producer::start("current-producer", &args[4], &args[5], &args[6], &[])?;
    let mut forge = Producer::start("forge-producer", &args[1], &args[2], &args[6], &[("ORT_DYLIB_PATH", &args[3])])?;
    let protocol = json!({
        "current_ready_fields": bridge.ready_fields, "forge_ready_fields": forge.ready_fields,
        "ready_field_count_compatible": bridge.ready_fields == forge.ready_fields,
        "current_warm_micros": bridge.warm_micros, "forge_warm_micros": forge.warm_micros,
    });

    let mut rows = Vec::new();
    let mut prev: Option<(String, Observed, Observed)> = None;
    for (index, (name, text)) in revisions.iter().enumerate() {
        let rev_no = index as u64 + 1;
        let req = PhoenixAnalysisRequestV1 {
            schema: ANALYSIS_CONTRACT.to_owned(),
            binding: DocumentAnalysisRequestBinding {
                source_document_id: DOC_ID.into(),
                native_document_id: 1,
                document_revision: rev_no,
                content_hash: *blake3::hash(text.as_bytes()).as_bytes(),
                analysis_generation: rev_no,
                source_registry_revision: 0,
                target_registry_revision: 1,
            },
            text: text.clone(),
            ner_model_root: String::new(),
            nli_model_root: args[6].display().to_string(),
            max_nli_candidates: 1024,
        };
        let mut req_current = req.clone();
        req_current.ner_model_root = args[5].display().to_string();
        let mut req_forge = req;
        req_forge.ner_model_root = args[2].display().to_string();
        let (pc, pf) = (work.join(format!("{name}-current.req")), work.join(format!("{name}-forge.req")));
        write_message_new(&pc, &req_current)?;
        write_message_new(&pf, &req_forge)?;
        let cur = observe(&mut bridge, work, &pc, &format!("{name}-current"))?;
        let frg = observe(&mut forge, work, &pf, &format!("{name}-forge"))?;
        let _ = std::fs::remove_file(&pc);
        let _ = std::fs::remove_file(&pf);

        let spans = |o: &Observed| o.mentions.iter().map(|m| (m.0, m.1)).collect::<BTreeSet<_>>();
        let (sc, sf) = (spans(&cur), spans(&frg));
        let shared = sc.intersection(&sf).count();
        let kind_of = |o: &Observed| o.mentions.iter().map(|m| ((m.0, m.1), m.3.clone())).collect::<BTreeMap<_, _>>();
        let (kc, kf) = (kind_of(&cur), kind_of(&frg));
        let kind_agree = sc.intersection(&sf).filter(|s| kc[s] == kf[s]).count();
        let continuity = prev.as_ref().map(|(old_text, oc, of)| {
            json!({"current": id_continuity(old_text, text, oc, &cur), "forge": id_continuity(old_text, text, of, &frg)})
        });
        rows.push(json!({
            "revision": name,
            "revision_sha256": hex(blake3::hash(text.as_bytes()).as_bytes()),
            "current": summary(&cur),
            "forge": summary(&frg),
            "structural_identical": cur.ok && frg.ok && cur.chunks == frg.chunks && cur.sentences == frg.sentences,
            "mention_spans": {"current": sc.len(), "forge": sf.len(), "shared": shared,
                "current_only": sc.len() - shared, "forge_only": sf.len() - shared,
                "jaccard_permille": if sc.is_empty() && sf.is_empty() { 0 } else { shared * 1000 / (sc.len() + sf.len() - shared) },
                "shared_with_same_entity_kind": kind_agree},
            "identity_continuity_outside_edit": continuity,
            "capabilities_forge": frg.capabilities,
        }));
        prev = Some((text.clone(), cur, frg));
    }
    let peaks = json!({"current_peak_working_set_bytes": bridge.peak_working_set(), "forge_peak_working_set_bytes": forge.peak_working_set()});
    let bye = json!({"current": bridge.shutdown()?, "forge": forge.shutdown()?});
    let all_ok = rows.iter().all(|r| r["current"]["done"] == true && r["forge"]["done"] == true
        && r["current"]["contract_valid"] == true && r["forge"]["contract_valid"] == true);
    Ok(json!({
        "schema": SCHEMA,
        "benchmark_id": "PHOENIX_FORGE_FIC05_SHADOW",
        "status": if all_ok { "SHADOW_DIAGNOSTIC_COMPLETE_PROTOCOL_COMPATIBLE" } else { "SHADOW_DIAGNOSTIC_PROTOCOL_ISSUES" },
        "claim_scope": "diagnostic comparison only; different extraction policies (current: dynamic NER with a 20-window model budget + NLI; forge: full-coverage region-window GLiNER 2.5, NLI not run); output equality is not a correctness criterion; nothing published to an operational graph",
        "source": {"basename": pins::SOURCE_BASENAME, "sha256": pins::SOURCE_SHA256, "text_persisted": false},
        "producers": {
            "current": {"executable_sha256": forge_core::util::hash_file(&args[4])?, "ner_model_root": args[5].display().to_string(), "nli_model_root": args[6].display().to_string()},
            "forge": {"executable_sha256": forge_core::util::hash_file(&args[1])?, "producer_id": forge_core::producer::PRODUCER_ID, "model_manifest_sha256": runtime.model_manifest_sha256}},
        "protocol": protocol,
        "shutdown_bye": bye,
        "revisions": rows,
        "resources": peaks,
        "end_to_end_micros": elapsed_micros(total),
        "authority_boundary": {"operational_graph_written": false, "production_producer_modified": false, "running_apps_touched": false, "library_written": false},
        "retention": {"source_text_persisted": false, "request_and_output_artifacts_deleted_after_each_comparison": true,
            "transient_work_directory_removed_at_end": true, "receipt_contains_only_metadata_counts_hashes_timings": true},
    }))
}

fn summary(o: &Observed) -> Value {
    json!({"done": o.ok, "error": o.error, "contract_valid": o.contract_valid, "latency_micros": o.micros,
        "mentions": o.mentions.len(), "entities": o.entities, "chunks": o.chunks.len(), "sentences": o.sentences.len()})
}

/// Fraction of previous mentions outside the edited window whose mention id
/// (and entity id) survives at the corresponding position.
fn id_continuity(old: &str, new: &str, a: &Observed, b: &Observed) -> Value {
    let (ob, nb) = (old.as_bytes(), new.as_bytes());
    let max = ob.len().min(nb.len());
    let p = (0..max).take_while(|&i| ob[i] == nb[i]).count();
    let s = (0..max - p).take_while(|&i| ob[ob.len() - 1 - i] == nb[nb.len() - 1 - i]).count();
    let old_end = ob.len() - s;
    let delta = nb.len() as i64 - ob.len() as i64;
    // Keyed by span AND kind: one span can carry several labels.
    let now: BTreeMap<(u32, u32, &str), u64> = b.mentions.iter().map(|m| ((m.0, m.1, m.3.as_str()), m.2)).collect();
    let (mut outside, mut same_position, mut same_id) = (0usize, 0usize, 0usize);
    for m in &a.mentions {
        let mapped = if (m.1 as usize) <= p {
            Some((m.0, m.1))
        } else if (m.0 as usize) >= old_end {
            Some(((m.0 as i64 + delta) as u32, (m.1 as i64 + delta) as u32))
        } else {
            None
        };
        if let Some(pos) = mapped {
            outside += 1;
            if let Some(id) = now.get(&(pos.0, pos.1, m.3.as_str())) {
                same_position += 1;
                same_id += usize::from(*id == m.2);
            }
        }
    }
    let entity_ids_kept = a.entity_ids.intersection(&b.entity_ids).count();
    json!({"previous_mentions_outside_edit": outside, "still_present": same_position, "same_mention_id": same_id,
        "mention_id_continuity_permille": if same_position == 0 { 0 } else { same_id * 1000 / same_position },
        "entity_ids_kept": entity_ids_kept, "entity_ids_previous": a.entity_ids.len()})
}
