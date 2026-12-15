//! What the analysis runtime is made of, read from disk.
//!
//! Atlas Control shows one card per runtime component. The facts here are
//! the ones a person needs to tell "slow" from "broken": which model revision
//! is configured, whether the pinned binaries still match their pins, where a
//! linked install actually points, and how large the weights are. Model files
//! are never hashed here; the loader verifies every pin when it warms, so a
//! resident runtime is the proof. Binaries are small and the pin mismatch is
//! the failure people actually hit, so those are checked up front.

use phoenix_app_core::{AnalysisRuntimeInfo, NativeProducerRuntimeConfig};
use serde::Deserialize;
use sha2::{Digest, Sha256};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::SystemTime;

const NLI_MODEL_FILE_ENV: &str = "PHOENIX_NLI_ONNX_FILE";
// Mirrors the NLI loader's search order so the card names the file it loads.
const NLI_MODEL_CANDIDATES: &[&str] = &[
    "model.onnx",
    "model_quantized.onnx",
    "model_uint8.onnx",
    "model_int8.onnx",
    "model_q4f16.onnx",
    "model_q4.onnx",
    "model_bnb4.onnx",
    "model_fp16.onnx",
    "onnx/model_quantized.onnx",
    "onnx/model_uint8.onnx",
    "onnx/model_int8.onnx",
    "onnx/model_q4f16.onnx",
    "onnx/model_q4.onnx",
    "onnx/model_bnb4.onnx",
    "onnx/model_fp16.onnx",
    "onnx/model.onnx",
];

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) enum RuntimeComponentKind {
    DynamicNer,
    Nli,
    Bridge,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) enum RuntimeComponentState {
    /// Something the component needs is not on disk or no longer matches.
    Missing,
    /// On disk and intact, not loaded.
    Cold,
    Loading,
    Resident,
    /// Resident and executing the active pipeline.
    Running,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub(super) struct RuntimeFact {
    pub(super) label: &'static str,
    pub(super) value: Arc<str>,
    /// The value is the reason the component cannot load.
    pub(super) problem: bool,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub(super) struct RuntimeComponent {
    pub(super) kind: RuntimeComponentKind,
    pub(super) name: Arc<str>,
    pub(super) purpose: &'static str,
    pub(super) state: RuntimeComponentState,
    /// Lifecycle steps reached: on disk, verified, loaded, ready (0..=4).
    pub(super) steps_reached: u8,
    pub(super) disk_bytes: u64,
    pub(super) facts: Vec<RuntimeFact>,
    /// What to do when the component cannot load.
    pub(super) fix: Option<Arc<str>>,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub(super) struct AnalysisRuntimeInventory {
    pub(super) components: [RuntimeComponent; 3],
    /// PID of the resident bridge, for sampling process memory.
    pub(super) bridge_pid: Option<u32>,
}

/// Disk facts for one runtime configuration. Cached by the configuration's
/// identity hash, which changes when any configured path or manifest changes.
#[derive(Clone, Debug)]
pub(super) struct RuntimeDiskInventory {
    identity: [u8; 32],
    ner: ComponentDisk,
    nli: ComponentDisk,
    bridge: ComponentDisk,
}

#[derive(Clone, Debug)]
struct ComponentDisk {
    name: Arc<str>,
    facts: Vec<RuntimeFact>,
    on_disk: bool,
    verified: bool,
    disk_bytes: u64,
    fix: Option<Arc<str>>,
}

#[derive(Deserialize)]
struct GlinerBundle {
    worker: PinnedFile,
    ort: PinnedFile,
    model_root: PathBuf,
    #[serde(default)]
    model_revision: String,
    #[serde(default)]
    threads: u32,
    #[serde(default)]
    files: Vec<PinnedFile>,
}

#[derive(Deserialize)]
struct PinnedFile {
    path: PathBuf,
    hash: [u8; 32],
}

#[derive(Deserialize)]
struct ArmdBundle {
    runner: PathBuf,
    model: PathBuf,
    ort: PathBuf,
    #[serde(default)]
    dll_dirs: Vec<PathBuf>,
}

#[derive(Clone, Copy)]
enum PinHash {
    Blake3([u8; 32]),
    Sha256([u8; 32]),
}

impl PinHash {
    fn prefix(self) -> String {
        let bytes = match self {
            Self::Blake3(bytes) | Self::Sha256(bytes) => bytes,
        };
        bytes[..4].iter().map(|b| format!("{b:02x}")).collect()
    }
}

#[derive(Deserialize, Default)]
struct NliConfig {
    #[serde(default, rename = "_name_or_path")]
    name_or_path: String,
    #[serde(default)]
    model_type: String,
}

impl RuntimeDiskInventory {
    pub(super) fn read(config: &NativeProducerRuntimeConfig, identity: [u8; 32]) -> Self {
        Self {
            identity,
            ner: read_ner(&config.ner_model_root),
            nli: read_nli(&config.nli_model_root),
            bridge: read_bridge(&config.producer_executable),
        }
    }

    pub(super) fn identity(&self) -> [u8; 32] {
        self.identity
    }
}

/// Joins the cached disk facts with the live runtime state.
pub(super) fn inventory(
    disk: Option<&RuntimeDiskInventory>,
    info: &AnalysisRuntimeInfo,
    running: bool,
) -> Option<AnalysisRuntimeInventory> {
    let disk = disk?;
    let receipt = info.warm_receipt.as_ref();
    let component = |kind, purpose, disk: &ComponentDisk, load_micros: Option<u64>| {
        let state = if !disk.on_disk || !disk.verified {
            RuntimeComponentState::Missing
        } else if info.warming {
            RuntimeComponentState::Loading
        } else if info.resident && running {
            RuntimeComponentState::Running
        } else if info.resident {
            RuntimeComponentState::Resident
        } else {
            RuntimeComponentState::Cold
        };
        let steps_reached = match state {
            RuntimeComponentState::Missing => u8::from(disk.on_disk),
            RuntimeComponentState::Cold | RuntimeComponentState::Loading => 2,
            RuntimeComponentState::Resident | RuntimeComponentState::Running => 4,
        };
        let mut facts = disk.facts.clone();
        if let Some(micros) = load_micros.filter(|_| info.resident) {
            facts.push(RuntimeFact {
                label: "Load time",
                value: Arc::from(format_duration(micros)),
                problem: false,
            });
        }
        RuntimeComponent {
            kind,
            name: Arc::clone(&disk.name),
            purpose,
            state,
            steps_reached,
            disk_bytes: disk.disk_bytes,
            facts,
            fix: disk.fix.clone(),
        }
    };
    Some(AnalysisRuntimeInventory {
        components: [
            component(
                RuntimeComponentKind::DynamicNer,
                "Finds people, places and things in the note",
                &disk.ner,
                receipt.map(|receipt| receipt.ner_load_micros),
            ),
            component(
                RuntimeComponentKind::Nli,
                "Checks each proposed relation against the text",
                &disk.nli,
                receipt.map(|receipt| receipt.nli_load_micros),
            ),
            component(
                RuntimeComponentKind::Bridge,
                "Hosts both models and runs the analysis pass",
                &disk.bridge,
                receipt.map(|receipt| receipt.total_micros),
            ),
        ],
        bridge_pid: receipt
            .map(|receipt| receipt.producer_pid)
            .filter(|pid| *pid != 0 && info.resident),
    })
}

fn read_ner(root: &Path) -> ComponentDisk {
    let gliner_path = root.join("gliner25.json");
    if gliner_path.is_file() {
        return read_gliner25_bundle(root, &gliner_path);
    }
    let armd_path = root.join("armd.json");
    if armd_path.is_file() {
        return read_armd_bundle(root, &armd_path);
    }
    let mut disk = ComponentDisk {
        name: Arc::from("GLiNER 2.5"),
        facts: Vec::new(),
        on_disk: false,
        verified: false,
        disk_bytes: 0,
        fix: None,
    };
    disk.facts.push(problem(
        "Bundle",
        format!("no gliner25.json or armd.json in {}", root.display()),
    ));
    disk.fix = Some(Arc::from(format!(
        "Point the dynamic NER root at a folder containing gliner25.json or armd.json ({})",
        root.display()
    )));
    disk
}

fn read_gliner25_bundle(root: &Path, manifest_path: &Path) -> ComponentDisk {
    let mut disk = ComponentDisk {
        name: Arc::from("GLiNER 2.5"),
        facts: Vec::new(),
        on_disk: false,
        verified: false,
        disk_bytes: 0,
        fix: None,
    };
    let bundle = match fs::read(manifest_path)
        .map_err(|error| error.to_string())
        .and_then(|bytes| {
            serde_json::from_slice::<GlinerBundle>(&bytes).map_err(|error| error.to_string())
        }) {
        Ok(bundle) => bundle,
        Err(error) => {
            disk.facts.push(problem("Bundle", format!("unreadable: {error}")));
            disk.fix = Some(Arc::from(format!(
                "Fix or replace invalid gliner25.json in {} ({error})",
                root.display()
            )));
            return disk;
        }
    };
    let (name, revision) = split_revision(&bundle.model_revision);
    if !name.is_empty() {
        disk.name = Arc::from(pretty_model_name(name, "GLiNER 2.5"));
    }
    disk.facts.push(fact(
        "Revision",
        format!("{} @ {revision}", short_name(name)),
    ));
    disk.facts.push(fact(
        "Precision",
        format!(
            "fp32 · CPU · {} threads",
            if bundle.threads == 0 { 1 } else { bundle.threads }
        ),
    ));

    let (present, total, largest) = stat_bundle_files(
        bundle.files.iter().map(|file| file.path.as_path()),
        &mut disk.disk_bytes,
    );
    let files_ok = total > 0 && present == total;
    disk.facts.push(if files_ok {
        fact(
            "Files",
            format!("{total} files · {}", format_bytes(disk.disk_bytes)),
        )
    } else {
        problem("Files", format!("{present} of {total} present"))
    });
    if let Some((size, name)) = largest {
        disk.facts
            .push(fact("Largest", format!("{name} · {}", format_bytes(size))));
    }

    let worker_hash = PinHash::Blake3(bundle.worker.hash);
    let ort_hash = PinHash::Blake3(bundle.ort.hash);
    let worker = pin_status(&bundle.worker.path, worker_hash);
    let ort = pin_status(&bundle.ort.path, ort_hash);
    disk.facts.push(pin_fact("Worker pin", worker_hash, worker));
    disk.facts.push(pin_fact("ORT pin", ort_hash, ort));
    disk.on_disk = files_ok
        && bundle.model_root.is_dir()
        && worker != PinStatus::Missing
        && ort != PinStatus::Missing;
    disk.verified = disk.on_disk && worker == PinStatus::Matches && ort == PinStatus::Matches;
    disk.fix = if !files_ok || !bundle.model_root.is_dir() {
        Some(Arc::from(format!(
            "Model files are missing under {}; restore the bundle or point at another one",
            bundle.model_root.display()
        )))
    } else if worker != PinStatus::Matches {
        Some(Arc::from(pin_fix(
            "GLiNER worker",
            &bundle.worker.path,
            "gliner25.json",
            worker,
        )))
    } else if ort != PinStatus::Matches {
        Some(Arc::from(pin_fix(
            "ONNX Runtime",
            &bundle.ort.path,
            "gliner25.json",
            ort,
        )))
    } else {
        None
    };
    disk
}

fn read_armd_bundle(root: &Path, armd_path: &Path) -> ComponentDisk {
    let mut disk = ComponentDisk {
        name: Arc::from("GLiNER 2.5 Small"),
        facts: Vec::new(),
        on_disk: false,
        verified: false,
        disk_bytes: 0,
        fix: None,
    };
    let bundle = match fs::read(armd_path)
        .map_err(|error| error.to_string())
        .and_then(|bytes| {
            serde_json::from_slice::<ArmdBundle>(&bytes).map_err(|error| error.to_string())
        }) {
        Ok(bundle) => bundle,
        Err(error) => {
            disk.facts
                .push(problem("Bundle", format!("armd.json unreadable: {error}")));
            disk.fix = Some(Arc::from(format!(
                "Fix invalid armd.json under {}",
                root.display()
            )));
            return disk;
        }
    };
    let assets_path = root.join("assets.json");
    let assets = match fs::read(&assets_path)
        .map_err(|error| error.to_string())
        .and_then(|bytes| {
            serde_json::from_slice::<Vec<(PathBuf, String)>>(&bytes)
                .map_err(|error| error.to_string())
        }) {
        Ok(assets) => assets,
        Err(error) => {
            disk.facts
                .push(problem("Assets", format!("assets.json unreadable: {error}")));
            disk.fix = Some(Arc::from(format!(
                "Restore assets.json beside armd.json ({})",
                root.display()
            )));
            return disk;
        }
    };

    let model_name = file_name(&bundle.model);
    let model_lower = model_name.to_ascii_lowercase();
    disk.name = Arc::from(if model_lower.contains("small") {
        "GLiNER 2.5 Small"
    } else if model_lower.contains("base") {
        "GLiNER 2.5 Base"
    } else {
        "GLiNER 2.5"
    });
    let bundle_tag = file_name(root);
    disk.facts
        .push(fact("Revision", format!("{model_name} · {bundle_tag}")));
    let precision = if bundle.model.join("encoder_fp16.onnx").is_file() {
        "fp16 enc · fp32 head · CUDA"
    } else {
        "fp32 · CUDA"
    };
    disk.facts.push(fact("Precision", precision.to_owned()));

    let (present, total, largest) = stat_bundle_files(
        assets.iter().map(|(path, _)| path.as_path()),
        &mut disk.disk_bytes,
    );
    let files_ok = total > 0 && present == total;
    disk.facts.push(if files_ok {
        fact(
            "Files",
            format!("{total} assets · {}", format_bytes(disk.disk_bytes)),
        )
    } else {
        problem("Files", format!("{present} of {total} assets present"))
    });
    if let Some((size, name)) = largest {
        disk.facts
            .push(fact("Largest", format!("{name} · {}", format_bytes(size))));
    }

    let runner_pin = find_armd_pin(&assets, &bundle.runner);
    let ort_pin = find_armd_pin(&assets, &bundle.ort);
    let worker = runner_pin
        .map(|hash| pin_status(&bundle.runner, hash))
        .unwrap_or(PinStatus::Missing);
    let ort = ort_pin
        .map(|hash| pin_status(&bundle.ort, hash))
        .unwrap_or(PinStatus::Missing);
    if let Some(hash) = runner_pin {
        disk.facts.push(pin_fact("Worker pin", hash, worker));
    } else {
        disk.facts
            .push(problem("Worker pin", "runner missing from assets.json".to_owned()));
    }
    if let Some(hash) = ort_pin {
        disk.facts.push(pin_fact("ORT pin", hash, ort));
    } else {
        disk.facts
            .push(problem("ORT pin", "ort missing from assets.json".to_owned()));
    }

    let dll_dirs_ok = bundle.dll_dirs.iter().all(|dir| dir.is_dir());
    let schema_ok = root.join("story-v1.json").is_file();
    disk.on_disk = files_ok
        && bundle.model.is_dir()
        && dll_dirs_ok
        && schema_ok
        && bundle.runner.is_file()
        && bundle.ort.is_file();
    disk.verified = disk.on_disk
        && runner_pin.is_some()
        && ort_pin.is_some()
        && worker == PinStatus::Matches
        && ort == PinStatus::Matches;
    disk.fix = if !files_ok || !bundle.model.is_dir() || !dll_dirs_ok || !schema_ok {
        Some(Arc::from(format!(
            "Bundle files are missing under {}; restore FREEZE-01 assets or point at another NER root",
            bundle.model.display()
        )))
    } else if runner_pin.is_none() || worker != PinStatus::Matches {
        Some(Arc::from(pin_fix(
            "GLiNER runner",
            &bundle.runner,
            "assets.json",
            worker,
        )))
    } else if ort_pin.is_none() || ort != PinStatus::Matches {
        Some(Arc::from(pin_fix(
            "ONNX Runtime",
            &bundle.ort,
            "assets.json",
            ort,
        )))
    } else {
        None
    };
    disk
}

fn stat_bundle_files<'a>(
    paths: impl Iterator<Item = &'a Path>,
    disk_bytes: &mut u64,
) -> (usize, usize, Option<(u64, String)>) {
    let mut present = 0usize;
    let mut total = 0usize;
    let mut largest: Option<(u64, String)> = None;
    for path in paths {
        total += 1;
        if let Ok(metadata) = fs::metadata(path) {
            present += 1;
            *disk_bytes += metadata.len();
            if largest.as_ref().is_none_or(|(size, _)| metadata.len() > *size) {
                largest = Some((metadata.len(), file_name(path)));
            }
        }
    }
    (present, total, largest)
}

fn find_armd_pin(assets: &[(PathBuf, String)], target: &Path) -> Option<PinHash> {
    let target_norm = target.to_string_lossy();
    let (_, hex) = assets.iter().find(|(path, _)| {
        path == target || path.to_string_lossy().eq_ignore_ascii_case(&target_norm)
    })?;
    decode_hex_32(hex).map(PinHash::Sha256)
}

fn decode_hex_32(hex: &str) -> Option<[u8; 32]> {
    let raw = hex.trim().as_bytes();
    if raw.len() != 64 {
        return None;
    }
    let mut out = [0u8; 32];
    for (index, slot) in out.iter_mut().enumerate() {
        let hi = hex_nibble(raw[index * 2])?;
        let lo = hex_nibble(raw[index * 2 + 1])?;
        *slot = (hi << 4) | lo;
    }
    Some(out)
}

const fn hex_nibble(byte: u8) -> Option<u8> {
    match byte {
        b'0'..=b'9' => Some(byte - b'0'),
        b'a'..=b'f' => Some(byte - b'a' + 10),
        b'A'..=b'F' => Some(byte - b'A' + 10),
        _ => None,
    }
}

fn read_nli(root: &Path) -> ComponentDisk {
    let config = fs::read(root.join("config.json"))
        .ok()
        .and_then(|bytes| serde_json::from_slice::<NliConfig>(&bytes).ok());
    let mut disk = ComponentDisk {
        name: Arc::from("ModernBERT NLI"),
        facts: Vec::new(),
        on_disk: false,
        verified: false,
        disk_bytes: 0,
        fix: None,
    };
    if let Some(config) = config.as_ref() {
        if !config.name_or_path.is_empty() {
            disk.facts
                .push(fact("Revision", short_name(&config.name_or_path).to_owned()));
        } else if !config.model_type.is_empty() {
            disk.facts.push(fact("Architecture", config.model_type.clone()));
        }
    }
    let weights = std::env::var(NLI_MODEL_FILE_ENV)
        .ok()
        .map(|file| root.join(file))
        .filter(|path| path.is_file())
        .or_else(|| {
            NLI_MODEL_CANDIDATES
                .iter()
                .map(|candidate| root.join(candidate))
                .find(|path| path.is_file())
        });
    let tokenizer = ["tokenizer.json", "onnx/tokenizer.json"]
        .iter()
        .map(|candidate| root.join(candidate))
        .find(|path| path.is_file());
    match weights.as_ref() {
        Some(path) => {
            let size = fs::metadata(path).map_or(0, |metadata| metadata.len());
            disk.disk_bytes += size;
            let name = file_name(path);
            disk.facts.push(fact("Precision", weight_precision(&name).to_owned()));
            disk.facts
                .push(fact("Weights", format!("{name} · {}", format_bytes(size))));
        }
        None => disk
            .facts
            .push(problem("Weights", "no ONNX model file found".to_owned())),
    }
    match tokenizer.as_ref() {
        Some(path) => {
            let size = fs::metadata(path).map_or(0, |metadata| metadata.len());
            disk.disk_bytes += size;
            disk.facts
                .push(fact("Tokenizer", format!("present · {}", format_bytes(size))));
        }
        None => disk
            .facts
            .push(problem("Tokenizer", "tokenizer.json missing".to_owned())),
    }
    disk.on_disk = config.is_some() && weights.is_some() && tokenizer.is_some();
    // The NLI weights carry no pin; the loader hashes them into the resident
    // identity when it warms.
    disk.verified = disk.on_disk;
    if !disk.on_disk {
        disk.fix = Some(Arc::from(format!(
            "The NLI root needs config.json, tokenizer.json and an ONNX model ({})",
            root.display()
        )));
    }
    disk
}

fn read_bridge(executable: &Path) -> ComponentDisk {
    let mut disk = ComponentDisk {
        name: Arc::from("Analysis bridge"),
        facts: Vec::new(),
        on_disk: false,
        verified: false,
        disk_bytes: 0,
        fix: None,
    };
    let link = linked_install(executable);
    match fs::metadata(executable) {
        Ok(metadata) if metadata.is_file() => {
            disk.on_disk = true;
            disk.verified = true;
            disk.disk_bytes = metadata.len();
            let built = metadata
                .modified()
                .ok()
                .map(format_age)
                .unwrap_or_else(|| "unknown".to_owned());
            disk.facts.push(fact(
                "Build",
                format!("{built} · {}", format_bytes(metadata.len())),
            ));
        }
        _ => {
            disk.facts
                .push(problem("Executable", "not found".to_owned()));
            disk.fix = Some(Arc::from(match link.as_ref() {
                Some((link, target)) if !target.exists() => format!(
                    "{} links to {}, which no longer exists; rebuild the bridge there or relink",
                    link.display(),
                    target.display()
                ),
                _ => format!(
                    "Set PHOENIX_NATIVE_PRODUCER to a built analysis bridge ({})",
                    executable.display()
                ),
            }));
        }
    }
    // Folder names, not full paths: the card is narrow and the folder is
    // what tells two staged installs apart.
    match link {
        Some((link, target)) => {
            disk.facts.push(fact("Install", file_name(&link)));
            disk.facts.push(if target.exists() {
                fact("Links to", file_name(&target))
            } else {
                problem("Links to", format!("{} (missing)", target.display()))
            });
        }
        None => disk.facts.push(fact(
            "Install",
            executable
                .parent()
                .map_or_else(|| executable.display().to_string(), file_name),
        )),
    }
    disk
}

/// The nearest ancestor of `path` that is a link, and where it points.
/// Staged installs are junctions into build folders; when a build folder is
/// removed, the link is the only thing left to explain what went missing.
fn linked_install(path: &Path) -> Option<(PathBuf, PathBuf)> {
    path.ancestors().find_map(|ancestor| {
        let metadata = fs::symlink_metadata(ancestor).ok()?;
        if !is_link(&metadata) {
            return None;
        }
        let target = fs::read_link(ancestor).ok()?;
        let target = strip_verbatim(&target);
        Some((ancestor.to_path_buf(), target))
    })
}

#[cfg(windows)]
fn is_link(metadata: &fs::Metadata) -> bool {
    use std::os::windows::fs::MetadataExt;
    const FILE_ATTRIBUTE_REPARSE_POINT: u32 = 0x400;
    metadata.file_attributes() & FILE_ATTRIBUTE_REPARSE_POINT != 0
}

#[cfg(not(windows))]
fn is_link(metadata: &fs::Metadata) -> bool {
    metadata.file_type().is_symlink()
}

fn strip_verbatim(path: &Path) -> PathBuf {
    let raw = path.to_string_lossy();
    raw.strip_prefix(r"\??\")
        .or_else(|| raw.strip_prefix(r"\\?\"))
        .map_or_else(|| path.to_path_buf(), PathBuf::from)
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum PinStatus {
    Matches,
    Differs,
    Missing,
}

fn pin_status(path: &Path, expected: PinHash) -> PinStatus {
    match fs::read(path) {
        Ok(bytes) => {
            let matches = match expected {
                PinHash::Blake3(hash) => *blake3::hash(&bytes).as_bytes() == hash,
                PinHash::Sha256(hash) => {
                    let digest: [u8; 32] = Sha256::digest(&bytes).into();
                    digest == hash
                }
            };
            if matches {
                PinStatus::Matches
            } else {
                PinStatus::Differs
            }
        }
        Err(_) => PinStatus::Missing,
    }
}

fn pin_fact(label: &'static str, expected: PinHash, status: PinStatus) -> RuntimeFact {
    let pin = expected.prefix();
    match status {
        PinStatus::Matches => fact(label, format!("{pin} · matches")),
        PinStatus::Differs => problem(label, format!("{pin} · file differs")),
        PinStatus::Missing => problem(label, format!("{pin} · file missing")),
    }
}

fn pin_fix(what: &str, path: &Path, manifest: &str, status: PinStatus) -> String {
    match status {
        PinStatus::Missing => format!("The {what} is missing at {}", path.display()),
        _ => format!(
            "The {what} at {} was rebuilt and no longer matches its pin in {manifest}; \
             re-pin the bundle or restore the pinned build",
            path.display()
        ),
    }
}

fn fact(label: &'static str, value: String) -> RuntimeFact {
    RuntimeFact {
        label,
        value: Arc::from(value),
        problem: false,
    }
}

fn problem(label: &'static str, value: String) -> RuntimeFact {
    RuntimeFact {
        label,
        value: Arc::from(value),
        problem: true,
    }
}

fn split_revision(revision: &str) -> (&str, &str) {
    match revision.split_once('@') {
        Some((name, commit)) => (name, &commit[..commit.len().min(7)]),
        None => (revision, "unpinned"),
    }
}

/// `org/model` → `model`.
fn short_name(name: &str) -> &str {
    name.rsplit('/').next().unwrap_or(name)
}

fn pretty_model_name(name: &str, fallback: &str) -> String {
    let short = name.rsplit('/').next().unwrap_or(name);
    if short.to_ascii_lowercase().starts_with("gliner2.5") {
        fallback.to_owned()
    } else {
        short.to_owned()
    }
}

fn weight_precision(file: &str) -> &'static str {
    let file = file.to_ascii_lowercase();
    if file.contains("q4f16") {
        "4-bit weights, fp16 compute"
    } else if file.contains("bnb4") || file.contains("_q4") {
        "4-bit quantized"
    } else if file.contains("quantized") || file.contains("int8") || file.contains("uint8") {
        "8-bit quantized"
    } else if file.contains("fp16") {
        "fp16"
    } else {
        "fp32"
    }
}

fn file_name(path: &Path) -> String {
    path.file_name()
        .map(|name| name.to_string_lossy().into_owned())
        .unwrap_or_else(|| path.display().to_string())
}

pub(super) fn format_bytes(bytes: u64) -> String {
    const KB: f64 = 1024.0;
    let value = bytes as f64;
    if value >= KB * KB * KB {
        format!("{:.1} GB", value / (KB * KB * KB))
    } else if value >= KB * KB {
        format!("{:.0} MB", value / (KB * KB))
    } else if value >= KB {
        format!("{:.0} KB", value / KB)
    } else {
        format!("{bytes} B")
    }
}

pub(super) fn format_duration(micros: u64) -> String {
    if micros >= 1_000_000 {
        format!("{:.1} s", micros as f64 / 1_000_000.0)
    } else {
        format!("{} ms", micros / 1_000)
    }
}

fn format_age(time: SystemTime) -> String {
    let Ok(age) = SystemTime::now().duration_since(time) else {
        return "just now".to_owned();
    };
    let minutes = age.as_secs() / 60;
    match minutes {
        0 => "built just now".to_owned(),
        1..=59 => format!("built {minutes} min ago"),
        60..=2879 => format!("built {} h ago", minutes / 60),
        _ => format!("built {} days ago", minutes / 1440),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn revision_is_shortened_to_a_commit_prefix() {
        assert_eq!(
            split_revision("fastino/gliner2.5-base-v1@72ac19b486cd"),
            ("fastino/gliner2.5-base-v1", "72ac19b")
        );
        assert_eq!(split_revision("local"), ("local", "unpinned"));
    }

    #[test]
    fn precision_follows_the_weight_file() {
        assert_eq!(weight_precision("model_quantized.onnx"), "8-bit quantized");
        assert_eq!(weight_precision("model_q4f16.onnx"), "4-bit weights, fp16 compute");
        assert_eq!(weight_precision("model.onnx"), "fp32");
    }

    #[test]
    fn verbatim_link_targets_read_as_plain_paths() {
        assert_eq!(
            strip_verbatim(Path::new(r"\??\D:\phoenix-target-x")),
            PathBuf::from(r"D:\phoenix-target-x")
        );
    }

    #[test]
    fn a_missing_bundle_names_its_fix() {
        let root = std::env::temp_dir().join("phoenix-runtime-inventory-missing");
        let disk = read_ner(&root);
        assert!(!disk.on_disk);
        assert!(disk.fix.is_some());
        assert!(disk.facts.iter().any(|fact| fact.problem));
    }

    #[test]
    fn a_broken_bundle_pin_is_reported_before_loading() {
        let root = std::env::temp_dir().join(format!(
            "phoenix-runtime-inventory-pin-{}",
            std::process::id()
        ));
        let models = root.join("models");
        fs::create_dir_all(&models).unwrap();
        let worker = root.join("worker.exe");
        let ort = root.join("ort.dll");
        let weights = models.join("encoder.onnx");
        fs::write(&worker, b"rebuilt worker").unwrap();
        fs::write(&ort, b"ort").unwrap();
        fs::write(&weights, b"weights").unwrap();
        let zero = [0u8; 32];
        let manifest = serde_json::json!({
            "worker": { "path": worker, "hash": zero },
            "ort": { "path": ort, "hash": blake3::hash(b"ort").as_bytes() },
            "model_root": models,
            "model_revision": "fastino/gliner2.5-base-v1@72ac19b4",
            "threads": 4,
            "files": [{ "path": weights, "hash": zero }],
        });
        fs::write(root.join("gliner25.json"), manifest.to_string()).unwrap();
        let disk = read_ner(&root);
        assert!(disk.on_disk);
        assert!(!disk.verified);
        assert!(disk.fix.as_deref().unwrap().contains("no longer matches its pin"));
        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn armd_bundle_is_verified_without_requiring_gliner25_json() {
        let root = std::env::temp_dir().join(format!(
            "phoenix-runtime-inventory-armd-{}",
            std::process::id()
        ));
        let model = root.join("gliner2.5-small-v1-onnx-fast");
        let dlls = root.join("dlls");
        fs::create_dir_all(&model).unwrap();
        fs::create_dir_all(&dlls).unwrap();
        let runner = root.join("gliner25-fast-runner.exe");
        let ort = dlls.join("onnxruntime.dll");
        let encoder = model.join("encoder_fp16.onnx");
        let schema = root.join("story-v1.json");
        fs::write(&runner, b"runner").unwrap();
        fs::write(&ort, b"ort").unwrap();
        fs::write(&encoder, b"fp16").unwrap();
        fs::write(&schema, b"{}").unwrap();
        let sha = |bytes: &[u8]| -> String {
            let digest: [u8; 32] = Sha256::digest(bytes).into();
            digest.iter().map(|b| format!("{b:02x}")).collect()
        };
        let armd = serde_json::json!({
            "runner": runner,
            "model": model,
            "ort": ort,
            "dll_dirs": [dlls],
        });
        let assets = serde_json::json!([
            [runner, sha(b"runner")],
            [ort, sha(b"ort")],
            [encoder, sha(b"fp16")],
            [schema, sha(b"{}")],
        ]);
        fs::write(root.join("armd.json"), armd.to_string()).unwrap();
        fs::write(root.join("assets.json"), assets.to_string()).unwrap();

        let disk = read_ner(&root);
        assert!(disk.on_disk);
        assert!(disk.verified, "facts: {:?}", disk.facts);
        assert_eq!(disk.name.as_ref(), "GLiNER 2.5 Small");
        assert!(disk.fix.is_none());

        fs::write(&runner, b"tampered").unwrap();
        let broken = read_ner(&root);
        assert!(broken.on_disk);
        assert!(!broken.verified);
        assert!(broken
            .fix
            .as_deref()
            .unwrap()
            .contains("no longer matches its pin in assets.json"));
        let _ = fs::remove_dir_all(&root);
    }
}
