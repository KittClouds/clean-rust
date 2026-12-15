//! Immutable, bounded upstream BRZV voice asset. Keep the original WAV separately.
use crate::{Bundle, Engine, Error, Result};
use memmap2::{Mmap, MmapOptions};
use phoenix_tts_contract::{Digest, SynthesisIdentity};
use std::{
    fs::{File, OpenOptions},
    os::windows::fs::OpenOptionsExt,
    path::Path,
};

pub const MAX_VOICE_BYTES: u64 = 512 * 1024;
pub struct VoiceAsset {
    map: Mmap,
    _file: File,
    engine: Engine,
    transcript_start: usize,
    transcript_end: usize,
    hash: Digest,
    transcript_hash: Digest,
    model: Digest,
    codec: Digest,
}
impl VoiceAsset {
    /// Model and codec hashes are enrollment authority, not inferred from BRZV.
    pub fn open(path: &Path, expected: Digest, model: Digest, codec: Digest) -> Result<Self> {
        if expected == [0; 32] || model == [0; 32] || codec == [0; 32] {
            return Err(Error::Invalid("voice enrollment identity"));
        }
        let file = OpenOptions::new().read(true).share_mode(1).open(path)?;
        if !(24..=MAX_VOICE_BYTES).contains(&file.metadata()?.len()) {
            return Err(Error::Invalid("voice file bound"));
        }
        // SAFETY: retained Windows handle denies writes and replacement.
        let map = unsafe { MmapOptions::new().map(&file)? };
        let (engine, transcript_start, transcript_end) = if map.starts_with(b"QWNV") {
            let (start, end) = validate_qwen(&map)?;
            (Engine::Qwen, start, end)
        } else {
            (Engine::Breeze, 24, validate(&map)?)
        };
        let hash = *blake3::hash(&map).as_bytes();
        if hash != expected {
            return Err(Error::Invalid("voice file hash mismatch"));
        }
        let transcript_hash = *blake3::hash(&map[transcript_start..transcript_end]).as_bytes();
        Ok(Self {
            map,
            _file: file,
            engine,
            transcript_start,
            transcript_end,
            hash,
            transcript_hash,
            model,
            codec,
        })
    }
    pub fn bytes(&self) -> &[u8] {
        &self.map
    }
    pub fn transcript(&self) -> &str {
        std::str::from_utf8(&self.map[self.transcript_start..self.transcript_end]).unwrap()
    }
    pub fn engine(&self) -> Engine {
        self.engine
    }
    pub fn hash(&self) -> Digest {
        self.hash
    }
    pub fn identity(
        &self,
        bundle: &Bundle,
        instruction: &str,
        seed: u32,
        max_frames: u64,
    ) -> Result<SynthesisIdentity> {
        if bundle.engine() != self.engine {
            return Err(Error::Invalid("voice belongs to another engine"));
        }
        let mut identity = bundle.identity(instruction, seed, max_frames)?;
        if identity.model != self.model || identity.codec != self.codec {
            return Err(Error::Invalid("voice belongs to another model or codec"));
        }
        identity.voice = self.hash;
        identity.reference_audio = Some(self.hash);
        identity.reference_transcript = Some(self.transcript_hash);
        identity.validate()?;
        Ok(identity)
    }
}

/// QWNV: header, transcript, f32 speaker embedding and 16 codebooks.
fn validate_qwen(bytes: &[u8]) -> Result<(usize, usize)> {
    let invalid = || Error::Invalid("invalid QWNV voice");
    if bytes.len() < 28 || bytes.len() as u64 > MAX_VOICE_BYTES {
        return Err(invalid());
    }
    let word = |at: usize| u32::from_le_bytes(bytes[at..at + 4].try_into().unwrap()) as usize;
    let (version, rate, books, frames, text_len, dim) =
        (word(4), word(8), word(12), word(16), word(20), word(24));
    if version != 1
        || rate != 24_000
        || books != 16
        || !(1..=375).contains(&frames)
        || !(1..=16_384).contains(&text_len)
        || !(1..=4096).contains(&dim)
    {
        return Err(invalid());
    }
    let transcript_end = 28usize.checked_add(text_len).ok_or_else(invalid)?;
    let embedding_bytes = dim.checked_mul(4).ok_or_else(invalid)?;
    let code_bytes = books
        .checked_mul(frames)
        .and_then(|n| n.checked_mul(4))
        .ok_or_else(invalid)?;
    let expected_len = transcript_end
        .checked_add(embedding_bytes)
        .and_then(|n| n.checked_add(code_bytes))
        .ok_or_else(invalid)?;
    if bytes.len() != expected_len {
        return Err(invalid());
    }
    let transcript = std::str::from_utf8(&bytes[28..transcript_end]).map_err(|_| invalid())?;
    if transcript.trim().is_empty() || transcript.contains('\0') {
        return Err(invalid());
    }
    let embedding_end = transcript_end + embedding_bytes;
    if bytes[transcript_end..embedding_end]
        .chunks_exact(4)
        .any(|chunk| !f32::from_le_bytes(chunk.try_into().unwrap()).is_finite())
        || bytes[embedding_end..]
            .chunks_exact(4)
            .any(|chunk| u32::from_le_bytes(chunk.try_into().unwrap()) >= 2048)
    {
        return Err(invalid());
    }
    Ok((28, transcript_end))
}
fn validate(bytes: &[u8]) -> Result<usize> {
    let invalid = || Error::Invalid("invalid BRZV voice");
    if bytes.len() < 24 || bytes.len() as u64 > MAX_VOICE_BYTES || &bytes[..4] != b"BRZV" {
        return Err(invalid());
    }
    let word = |at| u32::from_le_bytes(bytes[at..at + 4].try_into().unwrap()) as usize;
    let (version, rate, books, frames, text) = (word(4), word(8), word(12), word(16), word(20));
    if version != 1
        || rate != 24000
        || books != 16
        || !(1..=375).contains(&frames)
        || !(1..=16384).contains(&text)
    {
        return Err(invalid());
    }
    let end = 24 + text;
    if bytes.len() != end + frames * books * 4 {
        return Err(invalid());
    }
    let transcript = std::str::from_utf8(&bytes[24..end]).map_err(|_| invalid())?;
    if transcript.trim().is_empty() || transcript.contains('\0') {
        return Err(invalid());
    }
    if bytes[end..]
        .chunks_exact(4)
        .any(|c| u32::from_le_bytes(c.try_into().unwrap()) >= 2048)
    {
        return Err(invalid());
    }
    Ok(end)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::Cancellation;
    fn asset() -> Vec<u8> {
        let mut b = b"BRZV".to_vec();
        for n in [1u32, 24000, 16, 1, 2] {
            b.extend(n.to_le_bytes());
        }
        b.extend(b"Hi");
        b.extend([0; 64]);
        b
    }
    fn qwen_asset() -> Vec<u8> {
        let transcript = b"Hello there.";
        let mut bytes = b"QWNV".to_vec();
        for word in [1u32, 24000, 16, 2, transcript.len() as u32, 4] {
            bytes.extend_from_slice(&word.to_le_bytes());
        }
        bytes.extend_from_slice(transcript);
        for value in [0.5f32, -0.25, 1.0, 0.0] {
            bytes.extend_from_slice(&value.to_le_bytes());
        }
        for code in 0..32u32 {
            bytes.extend_from_slice(&code.to_le_bytes());
        }
        bytes
    }
    #[test]
    fn rejects_truncation_trailing_bytes_invalid_codes_and_transcript() {
        let b = asset();
        assert_eq!(validate(&b).unwrap(), 26);
        for n in 0..b.len() {
            assert!(validate(&b[..n]).is_err());
        }
        let mut b = asset();
        b.push(0);
        assert!(validate(&b).is_err());
        let mut b = asset();
        b[26..30].copy_from_slice(&2048u32.to_le_bytes());
        assert!(validate(&b).is_err());
        let mut b = asset();
        b[24] = 255;
        assert!(validate(&b).is_err());
    }
    #[test]
    fn enrollment_pins_bytes_and_rejects_wrong_hash() {
        let root = tempfile::tempdir().unwrap();
        let p = root.path().join("voice.breeze");
        let b = asset();
        std::fs::write(&p, &b).unwrap();
        assert!(VoiceAsset::open(&p, [1; 32], [2; 32], [2; 32]).is_err());
        let voice = VoiceAsset::open(&p, *blake3::hash(&b).as_bytes(), [2; 32], [2; 32]).unwrap();
        assert_eq!(voice.transcript(), "Hi");
        assert!(std::fs::write(&p, b"changed").is_err());
    }

    #[test]
    fn qwen_asset_is_validated_and_rejected_by_breeze_bundle() {
        let root = tempfile::tempdir().unwrap();
        let path = root.path().join("voice.qwen");
        let bytes = qwen_asset();
        std::fs::write(&path, &bytes).unwrap();
        let hash = *blake3::hash(&bytes).as_bytes();
        let voice = VoiceAsset::open(&path, hash, [2; 32], [3; 32]).unwrap();
        assert_eq!(voice.engine(), Engine::Qwen);
        assert_eq!(voice.transcript(), "Hello there.");

        let worker_dir = root.path().join("worker");
        std::fs::create_dir_all(&worker_dir).unwrap();
        let worker = worker_dir.join("worker.exe");
        let model = root.path().join("model.gguf");
        let codec = root.path().join("codec.gguf");
        std::fs::write(&worker, b"worker").unwrap();
        std::fs::write(&model, b"model").unwrap();
        std::fs::write(&codec, b"codec").unwrap();
        let breeze =
            Bundle::open_cancellable(&worker, &model, &worker_dir, &Cancellation::default())
                .unwrap();
        assert!(voice.identity(&breeze, "", 42, 1_440_000).is_err());
    }

    #[test]
    fn qwen_asset_rejects_truncation_and_invalid_code_ids() {
        let bytes = qwen_asset();
        assert_eq!(validate_qwen(&bytes).unwrap(), (28, 40));
        assert!(validate_qwen(&bytes[..bytes.len() - 4]).is_err());
        let mut invalid = bytes;
        let code_start = 40 + 4 * 4;
        invalid[code_start..code_start + 4].copy_from_slice(&2048u32.to_le_bytes());
        assert!(validate_qwen(&invalid).is_err());
    }
}
