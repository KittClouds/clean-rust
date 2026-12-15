use crate::{EncoderPlacement, ModelState, Runtime, VerifiedModels, PINS};
use serde::{Deserialize, Serialize};
use std::collections::VecDeque;
use std::ffi::OsString;
use std::io::{self, Read};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::mpsc::{self, Receiver, Sender, TryRecvError};
use std::thread::JoinHandle;
use std::time::{Instant, SystemTime, UNIX_EPOCH};

pub const RECEIPT_CONTRACT: &str = "phoenix.image-gen/v1";
const STDERR_TAIL_LINES: usize = 40;

/// What the user asked for. Everything here is recorded in the receipt.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Settings {
    pub prompt: String,
    /// Non-negative so a result can be reproduced; sd-cli treats negative seeds as random.
    pub seed: i64,
    pub width: u32,
    pub height: u32,
    pub steps: u32,
    pub cfg_scale: f32,
    pub encoder: EncoderPlacement,
}

impl Default for Settings {
    fn default() -> Self {
        Self {
            prompt: String::new(),
            seed: 42,
            width: 1024,
            height: 1024,
            steps: 20,
            cfg_scale: 6.0,
            encoder: EncoderPlacement::Cpu,
        }
    }
}

impl Settings {
    pub fn validate(&self) -> Result<(), JobError> {
        let prompt = self.prompt.trim();
        if prompt.is_empty() {
            return Err(JobError::Invalid("the prompt is empty".into()));
        }
        if prompt.chars().count() > 2_000 {
            return Err(JobError::Invalid("the prompt is longer than 2000 characters".into()));
        }
        if self.seed < 0 {
            return Err(JobError::Invalid("the seed must be zero or positive".into()));
        }
        for (name, value) in [("width", self.width), ("height", self.height)] {
            if !(256..=2048).contains(&value) || value % 16 != 0 {
                return Err(JobError::Invalid(format!(
                    "{name} must be between 256 and 2048 in steps of 16"
                )));
            }
        }
        if !(1..=100).contains(&self.steps) {
            return Err(JobError::Invalid("steps must be between 1 and 100".into()));
        }
        if !(1.0..=20.0).contains(&self.cfg_scale) {
            return Err(JobError::Invalid("the guidance scale must be between 1 and 20".into()));
        }
        Ok(())
    }
}

/// Refuses to start a job that would not fit in the memory now free.
/// Phoenix's other GPU work and open apps change these numbers, so the caller
/// passes live values.
pub fn preflight(
    encoder: EncoderPlacement,
    free_ram_mib: u64,
    free_vram_mib: u64,
) -> Result<(), JobError> {
    if free_ram_mib < encoder.required_ram_mib() {
        return Err(JobError::Invalid(format!(
            "needs {} MiB of free RAM for this encoder placement; {} MiB is free",
            encoder.required_ram_mib(),
            free_ram_mib
        )));
    }
    if free_vram_mib < encoder.required_vram_mib() {
        return Err(JobError::Invalid(format!(
            "needs {} MiB of free VRAM for this encoder placement; {} MiB is free",
            encoder.required_vram_mib(),
            free_vram_mib
        )));
    }
    Ok(())
}

/// Builds the sd-cli arguments. Each value is its own argument, so a prompt
/// with spaces or quotes needs no shell quoting.
pub fn build_args(
    models: &VerifiedModels,
    settings: &Settings,
    out: &Path,
) -> Result<Vec<OsString>, JobError> {
    settings.validate()?;
    let file = |role: &str| -> Result<OsString, JobError> {
        models
            .files
            .iter()
            .find(|verified| verified.role == role)
            .map(|verified| verified.path.clone().into_os_string())
            .ok_or_else(|| JobError::Invalid(format!("no verified {role} file")))
    };
    let mut args: Vec<OsString> = vec![
        "--diffusion-model".into(),
        file("denoiser")?,
        "--vae".into(),
        file("vae")?,
        "--llm".into(),
        file("text-encoder")?,
        "-p".into(),
        settings.prompt.trim().into(),
        "-o".into(),
        out.as_os_str().to_owned(),
        "-s".into(),
        settings.seed.to_string().into(),
        "--steps".into(),
        settings.steps.to_string().into(),
        "--cfg-scale".into(),
        format!("{:.1}", settings.cfg_scale).into(),
        "--sampling-method".into(),
        "euler".into(),
        "-W".into(),
        settings.width.to_string().into(),
        "-H".into(),
        settings.height.to_string().into(),
        "--diffusion-fa".into(),
    ];
    if settings.encoder == EncoderPlacement::Cpu {
        args.push("--backend".into());
        args.push("te=cpu".into());
    }
    Ok(args)
}

/// A progress reading from sd-cli's per-step bar.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Progress {
    pub step: u32,
    pub total: u32,
    pub seconds_per_step: f32,
}

/// Reads one sd-cli progress line, e.g. `|=====>  | 2/20 - 2.35s/it`.
/// Loading bars report `MB/s` and are ignored.
pub fn parse_progress(line: &str) -> Option<Progress> {
    let at = line.rfind("s/it")?;
    let before = &line[..at];
    let secs_start = before.rfind(|c: char| !(c.is_ascii_digit() || c == '.'))? + 1;
    let seconds_per_step: f32 = before[secs_start..].parse().ok()?;
    let head = before[..secs_start].trim_end().strip_suffix('-')?.trim_end();
    let slash = head.rfind('/')?;
    let total: u32 = head[slash + 1..].trim().parse().ok()?;
    let step_digits = head[..slash]
        .chars()
        .rev()
        .take_while(|c| c.is_ascii_digit())
        .count();
    let step: u32 = head[..slash][head[..slash].len() - step_digits..].parse().ok()?;
    Some(Progress {
        step,
        total,
        seconds_per_step,
    })
}

fn strip_ansi(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    let mut chars = text.chars();
    while let Some(c) = chars.next() {
        if c == '\u{1b}' {
            for next in chars.by_ref() {
                if next.is_ascii_alphabetic() {
                    break;
                }
            }
        } else {
            out.push(c);
        }
    }
    out
}

/// Reads one of sd-cli's output streams. sd-cli redraws its progress bar with `\r`, so each
/// `\r` or `\n` ends one logical line.
fn read_stream(mut stream: impl Read, progress: Sender<Progress>) -> Vec<String> {
    let mut tail: VecDeque<String> = VecDeque::with_capacity(STDERR_TAIL_LINES);
    let mut pending: Vec<u8> = Vec::new();
    let mut buffer = [0_u8; 4096];
    let finish_line = |pending: &mut Vec<u8>, tail: &mut VecDeque<String>| {
        if pending.is_empty() {
            return;
        }
        let text = strip_ansi(&String::from_utf8_lossy(pending));
        pending.clear();
        if let Some(reading) = parse_progress(&text) {
            let _ = progress.send(reading);
        }
        let line = text.trim();
        if !line.is_empty() {
            if tail.len() == STDERR_TAIL_LINES {
                tail.pop_front();
            }
            tail.push_back(line.to_owned());
        }
    };
    loop {
        match stream.read(&mut buffer) {
            Ok(0) | Err(_) => break,
            Ok(read) => {
                for &byte in &buffer[..read] {
                    if byte == b'\r' || byte == b'\n' {
                        finish_line(&mut pending, &mut tail);
                    } else {
                        pending.push(byte);
                    }
                }
            }
        }
    }
    finish_line(&mut pending, &mut tail);
    tail.into_iter().collect()
}

/// A running generation. Dropping it without `wait` leaves the child running,
/// so callers should always cancel or wait.
pub struct ImageJob {
    child: Child,
    progress: Receiver<Progress>,
    /// sd-cli prints its progress bar on stdout and its diagnostics on stderr,
    /// so both are read; each thread returns its last lines.
    readers: Vec<JoinHandle<Vec<String>>>,
    cancelled: bool,
    started: Instant,
    started_unix: u64,
    out: PathBuf,
    settings: Settings,
    models: VerifiedModels,
    sd_cli: PathBuf,
}

impl ImageJob {
    /// Progress readings since the last call.
    pub fn progress(&self) -> Vec<Progress> {
        let mut readings = Vec::new();
        loop {
            match self.progress.try_recv() {
                Ok(reading) => readings.push(reading),
                Err(TryRecvError::Empty | TryRecvError::Disconnected) => break,
            }
        }
        readings
    }

    /// True once sd-cli has exited (successfully, failed or cancelled).
    pub fn finished(&mut self) -> bool {
        !matches!(self.child.try_wait(), Ok(None))
    }

    /// Stops the generation. VRAM and RAM return when the process exits; the
    /// partial output is removed by `wait`.
    pub fn cancel(&mut self) -> io::Result<()> {
        self.cancelled = true;
        if self.child.try_wait()?.is_none() {
            self.child.kill()?;
        }
        Ok(())
    }

    pub fn wait(mut self) -> Result<JobOutcome, JobError> {
        let status = self.child.wait().map_err(JobError::Io)?;
        let mut tail: Vec<String> = Vec::new();
        for handle in self.readers.drain(..) {
            tail.extend(handle.join().unwrap_or_default());
        }
        let excess = tail.len().saturating_sub(STDERR_TAIL_LINES);
        tail.drain(..excess);
        if self.cancelled {
            let _ = std::fs::remove_file(&self.out);
            return Ok(JobOutcome::Cancelled);
        }
        if !status.success() {
            return Ok(JobOutcome::Failed {
                code: status.code(),
                tail,
            });
        }
        let output = match verify_png(&self.out, self.settings.width, self.settings.height) {
            Ok(output) => output,
            Err(error) => {
                return Ok(JobOutcome::Failed {
                    code: status.code(),
                    tail: vec![error.to_string()],
                })
            }
        };
        let receipt = Receipt {
            contract: RECEIPT_CONTRACT.into(),
            created_unix: self.started_unix,
            elapsed_ms: self.started.elapsed().as_millis() as u64,
            settings: self.settings.clone(),
            models: receipt_models(&self.models),
            runtime: self.sd_cli.display().to_string(),
            residency: "per-job".into(),
            output,
        };
        let json = serde_json::to_string_pretty(&receipt)
            .map_err(|error| JobError::Output(error.to_string()))?;
        std::fs::write(self.out.with_extension("json"), json).map_err(JobError::Io)?;
        Ok(JobOutcome::Completed(receipt))
    }
}

/// Starts a generation. Models must have been verified; the caller supplies
/// current free RAM and VRAM so the job is refused before it can exhaust memory.
pub fn start(
    runtime: &Runtime,
    models: &VerifiedModels,
    settings: &Settings,
    out: &Path,
    free_ram_mib: u64,
    free_vram_mib: u64,
) -> Result<ImageJob, JobError> {
    if models.state == ModelState::Unloaded {
        return Err(JobError::Invalid("the models have not been verified".into()));
    }
    settings.validate()?;
    preflight(settings.encoder, free_ram_mib, free_vram_mib)?;
    let args = build_args(models, settings, out)?;
    if let Some(parent) = out.parent() {
        std::fs::create_dir_all(parent).map_err(JobError::Io)?;
    }

    let mut command = Command::new(&runtime.sd_cli);
    command
        .args(&args)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        // CREATE_NO_WINDOW: a console window must not appear for a worker.
        command.creation_flags(0x0800_0000);
    }
    let mut child = command.spawn().map_err(JobError::Spawn)?;
    let stdout = child
        .stdout
        .take()
        .ok_or_else(|| JobError::Output("stdout was not captured".into()))?;
    let stderr = child
        .stderr
        .take()
        .ok_or_else(|| JobError::Output("stderr was not captured".into()))?;
    let (sender, progress) = mpsc::channel();
    let mut readers = Vec::with_capacity(2);
    let streams: [(&str, Box<dyn Read + Send>); 2] = [("stdout", Box::new(stdout)), ("stderr", Box::new(stderr))];
    for (name, stream) in streams {
        let sender = sender.clone();
        let handle = std::thread::Builder::new()
            .name(format!("phoenix-image-gen-{name}"))
            .spawn(move || read_stream(stream, sender))
            .map_err(JobError::Spawn)?;
        readers.push(handle);
    }
    drop(sender);

    Ok(ImageJob {
        child,
        progress,
        readers,
        cancelled: false,
        started: Instant::now(),
        started_unix: unix_now(),
        out: out.to_path_buf(),
        settings: settings.clone(),
        models: models.clone(),
        sd_cli: runtime.sd_cli.clone(),
    })
}

#[derive(Debug)]
pub enum JobOutcome {
    Completed(Receipt),
    Cancelled,
    Failed {
        code: Option<i32>,
        /// Last lines sd-cli printed, for the failure message.
        tail: Vec<String>,
    },
}

/// What is written next to every image.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Receipt {
    pub contract: String,
    pub created_unix: u64,
    pub elapsed_ms: u64,
    pub settings: Settings,
    pub models: Vec<ReceiptModel>,
    pub runtime: String,
    pub residency: String,
    pub output: OutputInfo,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct ReceiptModel {
    pub role: String,
    pub file: String,
    pub source: String,
    pub sha256: String,
    /// `sha256` when this job's files were fully hashed, `size` otherwise.
    pub verified_by: String,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct OutputInfo {
    pub file: String,
    pub bytes: u64,
    pub width: u32,
    pub height: u32,
    pub blake3: String,
}

fn receipt_models(models: &VerifiedModels) -> Vec<ReceiptModel> {
    models
        .files
        .iter()
        .filter_map(|verified| {
            let pin = PINS.iter().find(|pin| pin.role == verified.role)?;
            Some(ReceiptModel {
                role: verified.role.into(),
                file: pin.file.into(),
                source: pin.source.into(),
                sha256: pin.sha256.into(),
                verified_by: if verified.sha256.is_some() { "sha256" } else { "size" }.into(),
            })
        })
        .collect()
}

#[derive(Debug, thiserror::Error)]
pub enum JobError {
    #[error("{0}")]
    Invalid(String),
    #[error("could not start the image worker: {0}")]
    Spawn(io::Error),
    #[error("image worker I/O: {0}")]
    Io(io::Error),
    #[error("{0}")]
    Output(String),
}

const PNG_SIGNATURE: [u8; 8] = [137, 80, 78, 71, 13, 10, 26, 10];
const PNG_END: [u8; 12] = [0, 0, 0, 0, b'I', b'E', b'N', b'D', 0xAE, 0x42, 0x60, 0x82];

/// Confirms the file is a complete PNG of the requested size, and returns its
/// identity. A cancelled or truncated render fails here rather than being shown.
pub fn verify_png(path: &Path, width: u32, height: u32) -> Result<OutputInfo, JobError> {
    let bytes = std::fs::read(path).map_err(JobError::Io)?;
    if bytes.len() < 24 || bytes[..8] != PNG_SIGNATURE || &bytes[12..16] != b"IHDR" {
        return Err(JobError::Output(format!("{} is not a PNG", path.display())));
    }
    let found_width = u32::from_be_bytes([bytes[16], bytes[17], bytes[18], bytes[19]]);
    let found_height = u32::from_be_bytes([bytes[20], bytes[21], bytes[22], bytes[23]]);
    if (found_width, found_height) != (width, height) {
        return Err(JobError::Output(format!(
            "image is {found_width}x{found_height}, expected {width}x{height}"
        )));
    }
    if !bytes.ends_with(&PNG_END) {
        return Err(JobError::Output("the PNG is truncated (no end chunk)".into()));
    }
    Ok(OutputInfo {
        file: path.display().to_string(),
        bytes: bytes.len() as u64,
        width,
        height,
        blake3: blake3::hash(&bytes).to_hex().to_string(),
    })
}

fn unix_now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|elapsed| elapsed.as_secs())
        .unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::verify::VerifiedFile;

    fn models() -> VerifiedModels {
        VerifiedModels {
            state: ModelState::Verified,
            files: PINS
                .iter()
                .map(|pin| VerifiedFile {
                    role: pin.role,
                    path: PathBuf::from(format!("C:\\models\\{}", pin.file)),
                    sha256: None,
                })
                .collect(),
        }
    }

    #[test]
    fn progress_lines_parse_and_loading_bars_do_not() {
        let step = parse_progress("  |==>      | 1/20 - 7.48s/it\u{1b}[K").unwrap();
        assert_eq!(step, Progress { step: 1, total: 20, seconds_per_step: 7.48 });
        let later = parse_progress("  |=====>   | 12/20 - 2.31s/it").unwrap();
        assert_eq!((later.step, later.total), (12, 20));
        assert!(parse_progress("  |####  | 18/265 - 356.67MB/s").is_none());
        assert!(parse_progress("[I] generating image: 1/1 - seed 42").is_none());
    }

    #[test]
    fn prompts_are_single_arguments_and_cpu_encoder_is_pinned() {
        let settings = Settings {
            prompt: "a fox reading \"the\" news, 'quoted' & spaced".into(),
            ..Settings::default()
        };
        let args = build_args(&models(), &settings, Path::new("C:\\out\\a.png")).unwrap();
        let prompt_at = args.iter().position(|arg| arg == "-p").unwrap();
        assert_eq!(args[prompt_at + 1], settings.prompt.as_str());
        let backend_at = args.iter().position(|arg| arg == "--backend").unwrap();
        assert_eq!(args[backend_at + 1], "te=cpu");
        assert!(args.iter().any(|arg| arg == "--diffusion-fa"));
    }

    #[test]
    fn gpu_encoder_drops_the_backend_override() {
        let settings = Settings {
            prompt: "x".into(),
            encoder: EncoderPlacement::Gpu,
            ..Settings::default()
        };
        let args = build_args(&models(), &settings, Path::new("a.png")).unwrap();
        assert!(!args.iter().any(|arg| arg == "--backend"));
    }

    #[test]
    fn invalid_settings_are_refused_before_a_process_starts() {
        assert!(Settings { prompt: "   ".into(), ..Settings::default() }.validate().is_err());
        assert!(Settings { prompt: "x".into(), width: 1000, ..Settings::default() }.validate().is_err());
        assert!(Settings { prompt: "x".into(), seed: -1, ..Settings::default() }.validate().is_err());
        assert!(Settings { prompt: "x".into(), steps: 0, ..Settings::default() }.validate().is_err());
    }

    #[test]
    fn preflight_names_the_shortfall() {
        assert!(preflight(EncoderPlacement::Cpu, 5_000, 9_000).is_err());
        assert!(preflight(EncoderPlacement::Cpu, 8_000, 5_000).is_err());
        assert!(preflight(EncoderPlacement::Cpu, 8_000, 9_000).is_ok());
    }

    #[test]
    fn png_check_accepts_a_complete_png_and_rejects_truncation() {
        let dir = std::env::temp_dir().join(format!("phoenix-image-gen-png-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let mut png = PNG_SIGNATURE.to_vec();
        png.extend_from_slice(&13_u32.to_be_bytes());
        png.extend_from_slice(b"IHDR");
        png.extend_from_slice(&16_u32.to_be_bytes());
        png.extend_from_slice(&8_u32.to_be_bytes());
        png.extend_from_slice(&[8, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]);
        png.extend_from_slice(&PNG_END);
        let good = dir.join("good.png");
        std::fs::write(&good, &png).unwrap();
        let info = verify_png(&good, 16, 8).unwrap();
        assert_eq!((info.width, info.height), (16, 8));
        assert!(verify_png(&good, 32, 32).is_err());

        let cut = dir.join("cut.png");
        std::fs::write(&cut, &png[..png.len() - 12]).unwrap();
        assert!(verify_png(&cut, 16, 8).is_err());
        let _ = std::fs::remove_dir_all(&dir);
    }
}
