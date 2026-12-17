use crate::{Cancellation, Error, Result};
use memmap2::MmapOptions;
use phoenix_tts_contract::{digest, AudioFormat, Digest, SynthesisIdentity};
use std::{
    fs::{File, OpenOptions},
    os::windows::fs::OpenOptionsExt,
    path::{Path, PathBuf},
};

/// GPU engine hosted by a native PBN1 worker.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Engine {
    Breeze,
    Qwen,
}

/// Enrollment hashes the actual model, executable and DLLs. Read-only Windows
/// handles prevent replacement while this bundle can launch workers. Hashes are
/// cache identity, not a claim of third-party model or source qualification.
pub struct Bundle {
    engine: Engine,
    pub(crate) executable: PathBuf,
    pub(crate) model_path: PathBuf,
    pub(crate) codec_path: Option<PathBuf>,
    pub(crate) dll_directory: PathBuf,
    runtime: Digest,
    model: Digest,
    codec: Digest,
    _files: Vec<File>,
}

pub(crate) const QWEN_MAX_CTX: &str = "1280";
const QWEN_MAX_CONTEXT_TOKENS: u32 = 1280;
impl Bundle {
    pub fn open(executable: &Path, model: &Path, dll_directory: &Path) -> Result<Self> {
        Self::open_cancellable(executable, model, dll_directory, &Cancellation::default())
    }
    pub fn open_cancellable(
        executable: &Path,
        model: &Path,
        dll_directory: &Path,
        cancel: &Cancellation,
    ) -> Result<Self> {
        if cancel.is_cancelled() {
            return Err(Error::Cancelled);
        }
        let executable = executable.canonicalize()?;
        let model_path = model.canonicalize()?;
        let dll_directory = dll_directory.canonicalize()?;
        let mut files = Vec::new();
        let model = pin(&model_path, 16 * 1024 * 1024 * 1024, &mut files, cancel)?;
        let exe_hash = pin(&executable, 256 * 1024 * 1024, &mut files, cancel)?;
        let mut dlls = std::fs::read_dir(&dll_directory)?
            .map(|e| e.map(|e| e.path()))
            .collect::<std::io::Result<Vec<_>>>()?;
        let parent = executable
            .parent()
            .ok_or(Error::Invalid("executable parent"))?;
        if parent != dll_directory {
            dlls.extend(
                std::fs::read_dir(parent)?
                    .map(|e| e.map(|e| e.path()))
                    .collect::<std::io::Result<Vec<_>>>()?,
            );
        }
        dlls.retain(|p| p.extension().is_some_and(|x| x.eq_ignore_ascii_case("dll")));
        dlls.sort();
        if dlls.len() > 32 {
            return Err(Error::Invalid("DLL bundle bound"));
        }
        let mut hashes = Vec::with_capacity(dlls.len());
        for path in dlls {
            hashes.push((
                (
                    path.parent() == Some(parent),
                    path.file_name().unwrap().to_string_lossy().into_owned(),
                ),
                pin(&path, 512 * 1024 * 1024, &mut files, cancel)?,
            ));
        }
        let runtime = digest(
            b"phoenix.native-breeze/v1",
            &(
                exe_hash,
                hashes,
                "PBN1;host-visible=off;coopmat2=off;cfg=1;stateless",
            ),
        )?;
        Ok(Self {
            engine: Engine::Breeze,
            executable,
            model_path,
            codec_path: None,
            dll_directory,
            runtime,
            model,
            codec: model,
            _files: files,
        })
    }

    /// Pins a Qwen PBN1 worker, its adjacent DLLs, talker and codec models.
    pub fn open_qwen(
        executable: &Path,
        talker: &Path,
        codec: &Path,
        cancel: &Cancellation,
    ) -> Result<Self> {
        if cancel.is_cancelled() {
            return Err(Error::Cancelled);
        }
        let executable = executable.canonicalize()?;
        let model_path = talker.canonicalize()?;
        let codec_path = codec.canonicalize()?;
        let dll_directory = executable
            .parent()
            .ok_or(Error::Invalid("executable parent"))?
            .to_path_buf();
        let mut files = Vec::new();
        let model = pin(&model_path, 8 * 1024 * 1024 * 1024, &mut files, cancel)?;
        let codec = pin(&codec_path, 2 * 1024 * 1024 * 1024, &mut files, cancel)?;
        let (exe_hash, dll_hashes) = pin_runtime(&executable, &dll_directory, &mut files, cancel)?;
        let runtime = digest(
            b"phoenix.native-qwen/v1",
            &(
                exe_hash,
                dll_hashes,
                format!("PBN1;qwen3-tts-base;ctx={QWEN_MAX_CTX};codec-chunk=4;fa=on"),
            ),
        )?;
        Ok(Self {
            engine: Engine::Qwen,
            executable,
            model_path,
            codec_path: Some(codec_path),
            dll_directory,
            runtime,
            model,
            codec,
            _files: files,
        })
    }

    pub fn engine(&self) -> Engine {
        self.engine
    }
    pub fn max_context_tokens(&self) -> u32 {
        match self.engine {
            Engine::Breeze => 2048,
            Engine::Qwen => QWEN_MAX_CONTEXT_TOKENS,
        }
    }
    pub fn identity(
        &self,
        instruction: &str,
        seed: u32,
        max_frames: u64,
    ) -> Result<SynthesisIdentity> {
        let (provider, direction_domain, generation_domain, generation) = match self.engine {
            Engine::Breeze => (
                b"phoenix.native-breeze/PBN1".as_slice(),
                b"phoenix.breeze-direction/v1".as_slice(),
                b"phoenix.breeze-generation/v1".as_slice(),
                "cfg1;split0;chunk4/25;context2048",
            ),
            Engine::Qwen => (
                b"phoenix.native-qwen/PBN1".as_slice(),
                b"phoenix.qwen-direction/v1".as_slice(),
                b"phoenix.qwen-generation/v1".as_slice(),
                "icl;lang=english;sampling-defaults",
            ),
        };
        let direction = digest(direction_domain, &instruction)?;
        let identity = SynthesisIdentity {
            provider: *blake3::hash(provider).as_bytes(),
            runtime: self.runtime,
            model: self.model,
            tokenizer: self.model,
            codec: self.codec,
            voice: direction,
            reference_audio: None,
            reference_transcript: None,
            direction,
            generation_config: digest(generation_domain, &(seed, max_frames, generation))?,
            transformations: *blake3::hash(b"source-exact/no-pronunciation/v1").as_bytes(),
            postprocessing: *blake3::hash(b"pcm16-round-clamp/24k/v1").as_bytes(),
            seed: seed.into(),
            format: AudioFormat::PCM24,
        };
        identity.validate()?;
        Ok(identity)
    }
}

fn pin_runtime(
    executable: &Path,
    dll_directory: &Path,
    files: &mut Vec<File>,
    cancel: &Cancellation,
) -> Result<(Digest, Vec<((bool, String), Digest)>)> {
    let exe_hash = pin(executable, 256 * 1024 * 1024, files, cancel)?;
    let mut dlls = std::fs::read_dir(dll_directory)?
        .map(|entry| entry.map(|entry| entry.path()))
        .collect::<std::io::Result<Vec<_>>>()?;
    let parent = executable
        .parent()
        .ok_or(Error::Invalid("executable parent"))?;
    if parent != dll_directory {
        dlls.extend(
            std::fs::read_dir(parent)?
                .map(|entry| entry.map(|entry| entry.path()))
                .collect::<std::io::Result<Vec<_>>>()?,
        );
    }
    dlls.retain(|path| {
        path.extension()
            .is_some_and(|ext| ext.eq_ignore_ascii_case("dll"))
    });
    dlls.sort();
    if dlls.len() > 32 {
        return Err(Error::Invalid("DLL bundle bound"));
    }
    let mut hashes = Vec::with_capacity(dlls.len());
    for path in dlls {
        hashes.push((
            (
                path.parent() == Some(parent),
                path.file_name().unwrap().to_string_lossy().into_owned(),
            ),
            pin(&path, 512 * 1024 * 1024, files, cancel)?,
        ));
    }
    Ok((exe_hash, hashes))
}
pub(crate) fn pin(
    path: &Path,
    max: u64,
    files: &mut Vec<File>,
    cancel: &Cancellation,
) -> Result<Digest> {
    let file = OpenOptions::new().read(true).share_mode(1).open(path)?;
    let length = file.metadata()?.len();
    if length == 0 || length > max {
        return Err(Error::Invalid("pinned file size"));
    }
    // SAFETY: the retained file denies writes and deletion for the map lifetime.
    let map = unsafe { MmapOptions::new().map(&file)? };
    let mut hash = blake3::Hasher::new();
    for chunk in map.chunks(1024 * 1024) {
        if cancel.is_cancelled() {
            return Err(Error::Cancelled);
        }
        hash.update(chunk);
    }
    if cancel.is_cancelled() {
        return Err(Error::Cancelled);
    }
    let hash = *hash.finalize().as_bytes();
    files.push(file);
    Ok(hash)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn cancelled_bundle_never_reads_missing_paths() {
        let cancel = Cancellation::default();
        cancel.cancel();
        assert!(matches!(
            Bundle::open_cancellable(
                Path::new("missing"),
                Path::new("missing"),
                Path::new("missing"),
                &cancel
            ),
            Err(Error::Cancelled)
        ));
    }
    #[test]
    fn chunked_pin_keeps_original_digest_and_honors_cancel() {
        let root = tempfile::tempdir().unwrap();
        let path = root.path().join("model");
        let bytes = vec![73; 2 * 1024 * 1024 + 3];
        std::fs::write(&path, &bytes).unwrap();
        let mut files = Vec::new();
        let cancel = Cancellation::default();
        assert_eq!(
            pin(&path, 4 * 1024 * 1024, &mut files, &cancel).unwrap(),
            *blake3::hash(&bytes).as_bytes()
        );
        cancel.cancel();
        assert!(matches!(
            pin(&path, 4 * 1024 * 1024, &mut files, &cancel),
            Err(Error::Cancelled)
        ));
    }

    #[test]
    fn qwen_bundle_pins_both_models_and_has_distinct_provider_identity() {
        let root = tempfile::tempdir().unwrap();
        let worker_dir = root.path().join("worker");
        let model_dir = root.path().join("models");
        std::fs::create_dir_all(&worker_dir).unwrap();
        std::fs::create_dir_all(&model_dir).unwrap();
        let worker = worker_dir.join("phoenix-qwen-worker.exe");
        let dll = worker_dir.join("ggml-vulkan.dll");
        let talker = model_dir.join("talker.gguf");
        let codec = model_dir.join("codec.gguf");
        std::fs::write(&worker, b"worker").unwrap();
        std::fs::write(&dll, b"dll").unwrap();
        std::fs::write(&talker, b"talker").unwrap();
        std::fs::write(&codec, b"codec").unwrap();

        let qwen = Bundle::open_qwen(&worker, &talker, &codec, &Cancellation::default()).unwrap();
        assert_eq!(qwen.engine(), Engine::Qwen);
        assert_eq!(qwen.max_context_tokens(), 1280);
        assert_eq!(
            qwen.codec_path.as_deref(),
            Some(codec.canonicalize().unwrap().as_path())
        );
        let qwen_identity = qwen.identity("", 42, 1_440_000).unwrap();
        assert_eq!(qwen_identity.model, *blake3::hash(b"talker").as_bytes());
        assert_eq!(qwen_identity.codec, *blake3::hash(b"codec").as_bytes());

        let breeze =
            Bundle::open_cancellable(&worker, &talker, &worker_dir, &Cancellation::default())
                .unwrap();
        assert_eq!(breeze.engine(), Engine::Breeze);
        assert_eq!(breeze.max_context_tokens(), 2048);
        assert_ne!(
            qwen_identity.provider,
            breeze.identity("", 42, 1_440_000).unwrap().provider
        );
    }
}
