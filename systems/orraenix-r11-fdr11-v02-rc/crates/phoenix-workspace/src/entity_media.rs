//! Book-scoped voice and portrait links. Registry redirects are applied on read.
use crate::{
    move_new_file, replace_file, temporary_path, write_synced, ContentHash, EntityRegistry,
    StoryBookId, WorkspaceError,
};
use serde::{Deserialize, Serialize};
use std::{
    fs::{self, File, OpenOptions},
    io::Read,
    os::windows::fs::OpenOptionsExt,
    path::{Path, PathBuf},
};

const FORMAT: &str = "phoenix.native.entity-media/v1";
const MAX_PNG_BYTES: u64 = 24 * 1024 * 1024;
const MAX_LEDGER_BYTES: u64 = 32 * 1024 * 1024;

#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
pub struct EntityVoice {
    pub id: [u8; 32],
    pub revision: u64,
    pub fingerprint: [u8; 32],
}

#[derive(Clone, Debug, Deserialize, PartialEq, Serialize)]
pub struct EntityPortrait {
    pub hash: [u8; 32],
    pub width: u32,
    pub height: u32,
    pub generation_receipt: Option<serde_json::Value>,
}

impl EntityPortrait {
    pub fn import(
        workspace: &Path,
        source: &Path,
        generation_receipt: Option<serde_json::Value>,
    ) -> Result<Self, WorkspaceError> {
        let lease = crate::WorkspaceRootLease::unmanaged(workspace, true)?;
        Self::import_at(lease.manifest(), source, generation_receipt)
    }

    pub fn import_owned(
        owner: &crate::WorkspaceWriteGuard,
        source: &Path,
        generation_receipt: Option<serde_json::Value>,
    ) -> Result<Self, WorkspaceError> {
        Self::import_at(owner.manifest(), source, generation_receipt)
    }

    fn import_at(
        workspace: &Path,
        source: &Path,
        generation_receipt: Option<serde_json::Value>,
    ) -> Result<Self, WorkspaceError> {
        let bytes = read_bounded(source, MAX_PNG_BYTES)?;
        let (width, height) = png_dimensions(&bytes)?;
        let hash = ContentHash::of(&bytes);
        if let Some(receipt) = &generation_receipt {
            let digest = hash.to_hex();
            let valid = receipt["output"]["blake3"].as_str() == Some(digest.as_str())
                && receipt["output"]["bytes"].as_u64() == Some(bytes.len() as u64)
                && receipt["output"]["width"].as_u64() == Some(u64::from(width))
                && receipt["output"]["height"].as_u64() == Some(u64::from(height));
            if !valid {
                return Err(WorkspaceError::InvalidEntityMedia(
                    "image and receipt differ",
                ));
            }
        }

        let portrait = Self {
            hash: hash.0,
            width,
            height,
            generation_receipt,
        };
        let path = portrait.path(workspace)?;
        let directory = parent(&path)?;
        fs::create_dir_all(directory).map_err(|error| io(directory, error))?;
        if !path.exists() {
            let temp = temporary_path(&path);
            let install = write_synced(&temp, &bytes).and_then(|()| move_new_file(&path, &temp));
            if let Err(error) = install {
                let _ = fs::remove_file(&temp);
                if !path.exists() {
                    return Err(error);
                }
            }
        }
        portrait.open(workspace)?;
        Ok(portrait)
    }

    pub fn path(&self, workspace: &Path) -> Result<PathBuf, WorkspaceError> {
        Ok(parent(workspace)?
            .join("portraits-v1")
            .join(format!("{}.png", ContentHash(self.hash).to_hex())))
    }

    pub fn open(&self, workspace: &Path) -> Result<PathBuf, WorkspaceError> {
        let path = self.path(workspace)?;
        let bytes = read_bounded(&path, MAX_PNG_BYTES)?;
        if ContentHash::of(&bytes).0 != self.hash
            || png_dimensions(&bytes)? != (self.width, self.height)
        {
            return Err(WorkspaceError::InvalidEntityMedia(
                "portrait failed verification",
            ));
        }
        Ok(path)
    }
}

#[derive(Clone, Debug, Deserialize, Serialize)]
struct Link<T> {
    revision: u64,
    value: Option<T>,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
struct MediaEntry {
    book: StoryBookId,
    entity: u64,
    voice: Option<Link<EntityVoice>>,
    portrait: Option<Link<EntityPortrait>>,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct EntityMedia {
    format: String,
    revision: u64,
    entries: Vec<MediaEntry>,
}

pub enum MediaChange {
    Voice(Option<EntityVoice>),
    Portrait(Option<EntityPortrait>),
}

impl EntityMedia {
    pub fn load(workspace: &Path) -> Result<Self, WorkspaceError> {
        let path = ledger_path(workspace)?;
        let bytes = match read_bounded(&path, MAX_LEDGER_BYTES) {
            Ok(bytes) => bytes,
            Err(WorkspaceError::Io { source, .. })
                if source.kind() == std::io::ErrorKind::NotFound =>
            {
                return Ok(Self {
                    format: FORMAT.into(),
                    revision: 0,
                    entries: Vec::new(),
                });
            }
            Err(error) => return Err(error),
        };
        let media: Self = serde_json::from_slice(&bytes)
            .map_err(|source| WorkspaceError::Json { path, source })?;
        if media.format != FORMAT || media.entries.len() > 65_536 {
            return Err(WorkspaceError::InvalidEntityMedia("invalid links file"));
        }
        Ok(media)
    }

    pub fn voice(
        &self,
        book: StoryBookId,
        entity: u64,
        registry: &EntityRegistry,
    ) -> Option<EntityVoice> {
        self.link(book, entity, registry, |row| row.voice.as_ref())
            .copied()
    }

    pub fn verify_portraits(&self, workspace: &Path) -> Result<(), WorkspaceError> {
        for portrait in self
            .entries
            .iter()
            .filter_map(|entry| entry.portrait.as_ref()?.value.as_ref())
        {
            portrait.open(workspace)?;
        }
        Ok(())
    }

    pub fn voice_links(&self) -> impl Iterator<Item = EntityVoice> + '_ {
        self.entries
            .iter()
            .filter_map(|entry| entry.voice.as_ref()?.value)
    }

    pub fn voices_for_book(
        &self,
        book: StoryBookId,
        registry: &EntityRegistry,
    ) -> hashbrown::HashMap<u64, EntityVoice> {
        let mut links = hashbrown::HashMap::new();
        for (row, link) in self
            .entries
            .iter()
            .filter(|row| row.book == book)
            .filter_map(|row| row.voice.as_ref().map(|link| (row, link)))
        {
            let Some(entity) = registry.resolve_identity(row.entity) else {
                continue;
            };
            let candidate = (row.entity == entity, link.revision, link.value);
            let saved = links.entry(entity).or_insert(candidate);
            if (candidate.0, candidate.1) > (saved.0, saved.1) {
                *saved = candidate;
            }
        }
        registry
            .entities()
            .iter()
            .filter_map(|row| {
                links
                    .get(&row.id)
                    .and_then(|link| link.2)
                    .map(|voice| (row.id, voice))
            })
            .collect()
    }

    pub fn portrait(
        &self,
        book: StoryBookId,
        entity: u64,
        registry: &EntityRegistry,
    ) -> Option<&EntityPortrait> {
        self.link(book, entity, registry, |row| row.portrait.as_ref())
    }

    fn link<T>(
        &self,
        book: StoryBookId,
        entity: u64,
        registry: &EntityRegistry,
        field: impl Fn(&MediaEntry) -> Option<&Link<T>>,
    ) -> Option<&T> {
        let entity = registry.resolve_identity(entity)?;
        if !registry.entities().iter().any(|row| row.id == entity) {
            return None;
        }
        self.entries
            .iter()
            .filter(|row| row.book == book)
            .filter_map(|row| field(row).map(|link| (row, link)))
            .filter(|(row, _)| registry.resolve_identity(row.entity) == Some(entity))
            // An explicit decision on the surviving entity takes precedence.
            // Otherwise, retain the most recent link from a merged identity.
            .max_by_key(|(row, link)| (row.entity == entity, link.revision))
            .and_then(|(_, link)| link.value.as_ref())
    }

    pub fn update(
        workspace: &Path,
        book: StoryBookId,
        entity: u64,
        registry: &EntityRegistry,
        change: MediaChange,
    ) -> Result<Self, WorkspaceError> {
        let lease = crate::WorkspaceRootLease::unmanaged(workspace, true)?;
        Self::update_at(lease.manifest(), book, entity, registry, change)
    }

    pub fn update_owned(
        owner: &crate::WorkspaceWriteGuard,
        book: StoryBookId,
        entity: u64,
        registry: &EntityRegistry,
        change: MediaChange,
    ) -> Result<Self, WorkspaceError> {
        Self::update_at(owner.manifest(), book, entity, registry, change)
    }

    fn update_at(
        workspace: &Path,
        book: StoryBookId,
        entity: u64,
        registry: &EntityRegistry,
        change: MediaChange,
    ) -> Result<Self, WorkspaceError> {
        let entity = registry
            .resolve_identity(entity)
            .filter(|id| registry.entities().iter().any(|row| row.id == *id))
            .ok_or(WorkspaceError::EntityNotFound(entity))?;
        let path = ledger_path(workspace)?;
        let lock = path.with_extension("lock");
        let _writer = OpenOptions::new()
            .write(true)
            .create(true)
            .truncate(false)
            .share_mode(0)
            .open(&lock)
            .map_err(|error| io(&lock, error))?;
        let mut media = Self::load(workspace)?;
        let revision = media
            .revision
            .checked_add(1)
            .ok_or(WorkspaceError::InvalidEntityMedia("revision exhausted"))?;
        media.revision = revision;
        let i = media
            .entries
            .iter()
            .position(|row| row.book == book && row.entity == entity)
            .unwrap_or(media.entries.len());
        if i == media.entries.len() {
            media.entries.push(MediaEntry {
                book,
                entity,
                voice: None,
                portrait: None,
            });
        }
        let row = &mut media.entries[i];
        match change {
            MediaChange::Voice(value) => row.voice = Some(Link { revision, value }),
            MediaChange::Portrait(value) => row.portrait = Some(Link { revision, value }),
        }
        let bytes = serde_json::to_vec(&media).map_err(|source| WorkspaceError::Json {
            path: path.clone(),
            source,
        })?;
        if bytes.len() as u64 > MAX_LEDGER_BYTES || media.entries.len() > 65_536 {
            return Err(WorkspaceError::InvalidEntityMedia(
                "links file exceeded its limit",
            ));
        }
        let temp = temporary_path(&path);
        let install = write_synced(&temp, &bytes).and_then(|()| {
            if path.exists() {
                replace_file(&path, &temp)
            } else {
                move_new_file(&path, &temp)
            }
        });
        if install.is_err() {
            let _ = fs::remove_file(&temp);
        }
        install?;
        Ok(media)
    }
}

fn png_dimensions(bytes: &[u8]) -> Result<(u32, u32), WorkspaceError> {
    if bytes.len() < 45
        || !bytes.starts_with(b"\x89PNG\r\n\x1a\n\0\0\0\rIHDR")
        || !bytes.ends_with(b"\0\0\0\0IEND\xaeB\x60\x82")
    {
        return Err(WorkspaceError::InvalidEntityMedia(
            "select a complete PNG image",
        ));
    }
    let width = u32::from_be_bytes(bytes[16..20].try_into().unwrap());
    let height = u32::from_be_bytes(bytes[20..24].try_into().unwrap());
    if !(1..=4096).contains(&width) || !(1..=4096).contains(&height) {
        return Err(WorkspaceError::InvalidEntityMedia(
            "maximum portrait size is 4096 × 4096",
        ));
    }
    Ok((width, height))
}

fn read_bounded(path: &Path, limit: u64) -> Result<Vec<u8>, WorkspaceError> {
    let file = File::open(path).map_err(|error| io(path, error))?;
    let len = file.metadata().map_err(|error| io(path, error))?.len();
    if len > limit {
        return Err(WorkspaceError::InvalidEntityMedia(
            "file exceeded its size limit",
        ));
    }
    let mut bytes = Vec::with_capacity(len as usize);
    file.take(limit + 1)
        .read_to_end(&mut bytes)
        .map_err(|error| io(path, error))?;
    if bytes.len() as u64 > limit {
        return Err(WorkspaceError::InvalidEntityMedia(
            "file exceeded its size limit",
        ));
    }
    Ok(bytes)
}

fn ledger_path(workspace: &Path) -> Result<PathBuf, WorkspaceError> {
    Ok(parent(workspace)?.join("entity-media-v1.json"))
}

fn parent(path: &Path) -> Result<&Path, WorkspaceError> {
    path.parent().ok_or(WorkspaceError::InvalidEntityMedia(
        "missing asset directory",
    ))
}

fn io(path: &Path, source: std::io::Error) -> WorkspaceError {
    WorkspaceError::Io {
        path: path.into(),
        source,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{EntryId, RegistryEntityDraft};
    use phoenix_scene_contract::EntityKind;

    fn character(label: &str) -> RegistryEntityDraft {
        RegistryEntityDraft {
            label: label.into(),
            kind: EntityKind::Character,
            custom_kind: None,
            origin_document: Some(EntryId(3)),
            aliases: None,
        }
    }

    #[test]
    fn links_follow_renamed_and_merged_entities_and_assets_reopen() -> Result<(), WorkspaceError> {
        let folder = temporary_path(&std::env::temp_dir().join("phoenix-entity-media"));
        fs::create_dir_all(&folder).map_err(|error| io(&folder, error))?;
        let workspace = folder.join("workspace.json");
        let source = folder.join("input.png");
        let png: &[u8] = &[
            137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, 0, 0, 0, 1,
            8, 2, 0, 0, 0, 144, 119, 83, 222, 0, 0, 0, 12, 73, 68, 65, 84, 8, 215, 99, 248, 207,
            192, 0, 0, 3, 1, 1, 0, 24, 221, 141, 176, 0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130,
        ];
        write_synced(&source, png)?;
        let receipt = serde_json::json!({
            "output": {"blake3": ContentHash::of(png).to_hex(), "bytes": png.len(), "width": 1, "height": 1}
        });
        let portrait = EntityPortrait::import(&workspace, &source, Some(receipt))?;
        let mut registry = EntityRegistry::empty();
        let original = registry.create_entity(character("Ari"))?.entity_id;
        let keeper = registry.create_entity(character("Aria"))?.entity_id;
        let book = StoryBookId::SingleNote(EntryId(3));
        let voice = EntityVoice {
            id: [1; 32],
            revision: 1,
            fingerprint: [2; 32],
        };
        EntityMedia::update(
            &workspace,
            book,
            original,
            &registry,
            MediaChange::Voice(Some(voice)),
        )?;
        EntityMedia::update(
            &workspace,
            book,
            original,
            &registry,
            MediaChange::Portrait(Some(portrait.clone())),
        )?;
        registry.update_entity(original, character("Ari renamed"))?;
        let media = EntityMedia::load(&workspace)?;
        assert_eq!(media.voice(book, original, &registry), Some(voice));
        registry.merge_entities(keeper, original)?;
        assert_eq!(media.voice(book, keeper, &registry), Some(voice));
        assert_eq!(
            media.voice(StoryBookId::SingleNote(EntryId(4)), keeper, &registry),
            None
        );
        let reopened = media
            .portrait(book, keeper, &registry)
            .expect("portrait followed merge");
        assert_eq!(reopened, &portrait);
        fs::remove_file(&source).map_err(|error| io(&source, error))?;
        let file = reopened.open(&workspace)?;
        assert_eq!(read_bounded(&file, MAX_PNG_BYTES)?, png);
        let cleared = EntityMedia::update(
            &workspace,
            book,
            keeper,
            &registry,
            MediaChange::Voice(None),
        )?;
        assert_eq!(cleared.voice(book, keeper, &registry), None);
        assert_eq!(cleared.portrait(book, keeper, &registry), Some(&portrait));
        fs::write(&file, b"corrupt").map_err(|error| io(&file, error))?;
        assert!(portrait.open(&workspace).is_err());
        Ok(())
    }
}
