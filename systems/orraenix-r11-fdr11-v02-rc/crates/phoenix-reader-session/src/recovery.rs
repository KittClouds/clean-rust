use crate::{
    storage::{hex, owner},
    CastProfile, Digest, DocumentBinding, Error, ReaderSession, Result, SnapshotStore, VoiceChoice,
    VoiceLibrary, VoiceProfile,
};
use serde::{Deserialize, Serialize};
use std::fs::{self, File};
use std::path::Path;
use std::sync::Arc;

pub struct ReaderRecoveryLease {
    _owners: Vec<File>,
}

impl ReaderRecoveryLease {
    pub fn acquire(root: &Path) -> Result<Self> {
        let mut owners = Vec::with_capacity(3);
        for name in ["sessions", "snapshots", "voices"] {
            let path = root.join(name);
            if path.try_exists()? {
                owners.push(owner(&path)?);
            }
        }
        Ok(Self { _owners: owners })
    }
}

#[derive(Clone, Debug, Default, Deserialize, Serialize, Eq, PartialEq)]
#[serde(deny_unknown_fields)]
pub struct ReaderRecoverySummary {
    pub voices: usize,
    pub references: usize,
    pub casts: usize,
    pub sessions: usize,
    pub bookmarks: usize,
    pub selections: usize,
    pub unresolved_historical_casts: Vec<String>,
}

/// Verify the installed Reader authority without opening a writable store.
/// The native caller checks encoded assets with its voice format reader.
pub fn inspect_reader_recovery(
    root: &Path,
    current_source: impl Fn(DocumentBinding) -> Result<Option<Arc<str>>>,
    verify_reference: impl Fn(&Path, &VoiceProfile) -> Result<()>,
) -> Result<ReaderRecoverySummary> {
    let mut summary = ReaderRecoverySummary::default();
    let voices = root.join("voices");
    let snapshots = root.join("snapshots");
    if voices.try_exists()? {
        let profiles = VoiceLibrary::list_at(&voices)?;
        summary.voices = profiles.len();
        for profile in &profiles {
            if let Some(reference) = &profile.reference {
                let stem = hex(reference.encoded);
                let qwen = voices.join(format!("{stem}.qwen"));
                let breeze = voices.join(format!("{stem}.breeze"));
                let path = if qwen.try_exists()? { &qwen } else { &breeze };
                verify_reference(path, profile)?;
                summary.references += 1;
            }
        }
        for entry in fs::read_dir(&voices)? {
            let entry = entry?;
            let name = entry.file_name();
            let Some(name) = name.to_str() else {
                return Err(Error::Invalid("voice filename"));
            };
            if let Some(key) = name.strip_prefix("cast-") {
                let cast: CastProfile = read_bounded(&entry.path(), 32 * 1024 * 1024)?;
                let expected =
                    phoenix_tts_contract::digest(b"phoenix.cast-document/v1", &cast.document)?;
                if hex(expected) != key {
                    return Err(Error::Invalid(
                        "cast filename does not bind the saved document",
                    ));
                }
                let path = snapshots.join(hex(cast.document.content));
                if path.try_exists()? {
                    let source = SnapshotStore::load_at(&snapshots, cast.document.content)?;
                    let text = std::str::from_utf8(source.bytes())
                        .map_err(|_| Error::Invalid("cast source UTF-8"))?;
                    cast.validate_source(text, cast.document)?;
                } else if let Some(text) = current_source(cast.document)? {
                    cast.validate_source(&text, cast.document)?;
                } else {
                    // The cast can only be reached for its exact saved source
                    // digest. Preserve its bytes but do not attest recovery.
                    summary.unresolved_historical_casts.push(name.to_owned());
                    continue;
                }
                VoiceLibrary::load_at(&voices, cast.narrator)?;
                for member in cast.members {
                    VoiceLibrary::load_at(&voices, member.voice)?;
                }
                summary.casts += 1;
            } else if let Some(key) = name.strip_prefix("selected-") {
                parse_digest(key)?;
                let choice: VoiceChoice = read_bounded(&entry.path(), 128)?;
                VoiceLibrary::load_at(&voices, choice)?;
                summary.selections += 1;
            }
        }
    }
    let sessions = root.join("sessions");
    if sessions.try_exists()? {
        for entry in fs::read_dir(&sessions)? {
            let entry = entry?;
            let name = entry.file_name();
            let Some(name) = name.to_str() else {
                return Err(Error::Invalid("checkpoint filename"));
            };
            if name.starts_with('.') || name.ends_with(".writing") {
                continue;
            }
            let session: ReaderSession =
                crate::session::read_checkpoint(&sessions, parse_digest(name)?)?;
            let plan = SnapshotStore::load_plan_at(
                &snapshots,
                session.plan_id(),
                session.document().content,
            )?;
            session.validate(&plan)?;
            summary.sessions += 1;
            summary.bookmarks += session.bookmarks().len();
        }
    }
    summary.unresolved_historical_casts.sort_unstable();
    Ok(summary)
}

pub fn verify_recovery_voice(root: &Path, choice: VoiceChoice) -> Result<()> {
    VoiceLibrary::load_at(root, choice)?;
    Ok(())
}

fn read_bounded<T: serde::de::DeserializeOwned>(path: &Path, limit: u64) -> Result<T> {
    if fs::metadata(path)?.len() > limit {
        return Err(Error::Invalid("Reader recovery record exceeds size bound"));
    }
    Ok(postcard::from_bytes(&fs::read(path)?)?)
}

fn parse_digest(value: &str) -> Result<Digest> {
    let hash = blake3::Hash::from_hex(value)
        .map_err(|_| Error::Invalid("invalid Reader recovery identity"))?;
    Ok(*hash.as_bytes())
}
