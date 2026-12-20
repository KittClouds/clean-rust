use std::fs::File;
use std::io::{self, BufWriter, Write};
use std::path::{Path, PathBuf};

use hashbrown::HashMap;
use memchr::memmem;
use memmap2::{Mmap, MmapOptions};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

#[derive(Debug, Deserialize)]
pub struct PopulationManifest {
    pub campaign: String,
    pub records: Vec<RecordSpec>,
    pub tasks: Vec<Task>,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct RecordSpec {
    pub local_id: String,
    pub revision_id: String,
    pub payload_sha256: String,
    pub payload_bytes: usize,
    pub split: String,
    pub path: String,
    pub title: String,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct Task {
    pub task_id: String,
    pub split: String,
    pub kind: String,
    pub target_local_id: String,
    pub expected_revision_id: String,
    pub expected_sha256: String,
    #[serde(default)]
    pub query_title: Option<String>,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize)]
pub struct TaskAnswer {
    pub task_id: String,
    pub local_id: String,
    pub revision_id: String,
    pub payload_sha256: String,
    pub payload_bytes: usize,
    pub payload_offset: u64,
}

#[derive(Debug)]
pub struct FrozenPopulation {
    pub root: PathBuf,
    pub specs: Vec<RecordSpec>,
    pub tasks: Vec<Task>,
    pub payloads: Vec<Mmap>,
}

impl FrozenPopulation {
    pub fn load(root: &Path) -> Result<Self, Box<dyn std::error::Error>> {
        let manifest_path = root.join("WB-01-POPULATION-MANIFEST-V01.json");
        let manifest: PopulationManifest = serde_json::from_slice(&std::fs::read(manifest_path)?)?;
        let mut payloads = Vec::with_capacity(manifest.records.len());
        let mut ids = HashMap::with_capacity(manifest.records.len());
        for (index, spec) in manifest.records.iter().enumerate() {
            if ids.insert(spec.local_id.clone(), index).is_some() {
                return Err(format!("duplicate local identity: {}", spec.local_id).into());
            }
            let file = File::open(root.join(&spec.path))?;
            // SAFETY: admitted source files are frozen read-only snapshots; mapping is read-only.
            let map = unsafe { MmapOptions::new().map(&file)? };
            if map.len() != spec.payload_bytes || hex(&Sha256::digest(&map)) != spec.payload_sha256
            {
                return Err(format!("source parity failure: {}", spec.local_id).into());
            }
            payloads.push(map);
        }
        for task in &manifest.tasks {
            if !ids.contains_key(&task.target_local_id) {
                return Err(format!("task target missing: {}", task.task_id).into());
            }
        }
        Ok(Self {
            root: root.to_path_buf(),
            specs: manifest.records,
            tasks: manifest.tasks,
            payloads,
        })
    }

    pub fn write_pack(&self, path: &Path) -> Result<PackedImage, Box<dyn std::error::Error>> {
        let file = File::create(path)?;
        let mut writer = BufWriter::with_capacity(64 * 1024, file);
        let mut entries = Vec::with_capacity(self.specs.len());
        let mut offset = 0_u64;
        for (spec, payload) in self.specs.iter().zip(&self.payloads) {
            let header = PackHeader {
                local_id: &spec.local_id,
                revision_id: &spec.revision_id,
                title: &spec.title,
                payload_sha256: &spec.payload_sha256,
                payload_bytes: spec.payload_bytes,
            };
            let mut bytes = serde_json::to_vec(&header)?;
            bytes.push(b'\n');
            let payload_offset = offset
                .checked_add(bytes.len() as u64)
                .ok_or("offset overflow")?;
            writer.write_all(&bytes)?;
            writer.write_all(payload)?;
            offset = payload_offset
                .checked_add(payload.len() as u64)
                .ok_or("offset overflow")?;
            entries.push(PackEntry {
                spec: spec.clone(),
                header_offset: payload_offset - bytes.len() as u64,
                payload_offset,
            });
        }
        writer.flush()?;
        let file = File::open(path)?;
        // SAFETY: the newly written pack is closed before a read-only mapping is created.
        let image = unsafe { MmapOptions::new().map(&file)? };
        Ok(PackedImage { image, entries })
    }

    pub fn direct_lookup(&self, task: &Task, packed: &PackedImage) -> Option<TaskAnswer> {
        packed.direct_lookup(task)
    }

    pub fn indexed_lookup(
        &self,
        task: &Task,
        index: &RecordIndex,
        packed: &PackedImage,
    ) -> Option<TaskAnswer> {
        index.lookup(task, packed)
    }
}

#[derive(Serialize)]
struct PackHeader<'a> {
    local_id: &'a str,
    revision_id: &'a str,
    title: &'a str,
    payload_sha256: &'a str,
    payload_bytes: usize,
}

#[derive(Clone, Debug)]
pub struct PackEntry {
    pub spec: RecordSpec,
    pub header_offset: u64,
    pub payload_offset: u64,
}

#[derive(Debug)]
pub struct PackedImage {
    pub image: Mmap,
    pub entries: Vec<PackEntry>,
}

#[derive(Debug)]
pub struct RecordIndex {
    by_id: HashMap<String, usize>,
    by_title: HashMap<String, usize>,
    pub bytes: usize,
}

impl RecordIndex {
    pub fn build(entries: &[PackEntry]) -> Self {
        let mut by_id = HashMap::with_capacity(entries.len());
        let mut by_title = HashMap::with_capacity(entries.len());
        let mut bytes = 0;
        for (i, entry) in entries.iter().enumerate() {
            bytes += entry.spec.local_id.capacity() + std::mem::size_of::<usize>();
            bytes += entry.spec.title.capacity() + std::mem::size_of::<usize>();
            by_id.insert(entry.spec.local_id.clone(), i);
            by_title.insert(entry.spec.title.clone(), i);
        }
        Self {
            by_id,
            by_title,
            bytes,
        }
    }

    pub fn lookup(&self, task: &Task, packed: &PackedImage) -> Option<TaskAnswer> {
        let i = self.lookup_index(task)?;
        answer_for(task, &packed.entries[i])
    }

    pub fn lookup_index(&self, task: &Task) -> Option<usize> {
        if task.kind == "exact_record_identity" {
            self.by_id.get(&task.target_local_id).copied()
        } else {
            self.by_title.get(task.query_title.as_deref()?).copied()
        }
    }
}

impl PackedImage {
    pub fn direct_lookup(&self, task: &Task) -> Option<TaskAnswer> {
        let i = self.direct_lookup_index(task)?;
        answer_for(task, &self.entries[i])
    }

    pub fn direct_lookup_index(&self, task: &Task) -> Option<usize> {
        let needle = if task.kind == "exact_record_identity" {
            task.target_local_id.as_bytes()
        } else {
            task.query_title.as_deref()?.as_bytes()
        };
        let mut cursor = 0_usize;
        for (i, entry) in self.entries.iter().enumerate() {
            let start = usize::try_from(entry.header_offset).ok()?;
            let end = memmem::find(&self.image[start..], b"\n")? + start;
            let header = &self.image[start..end];
            let matches = memmem::find(header, needle).is_some();
            if matches {
                if answer_for(task, entry).is_some() {
                    return Some(i);
                }
            }
            let body_end = usize::try_from(entry.payload_offset)
                .ok()?
                .checked_add(entry.spec.payload_bytes)?;
            if body_end > self.image.len()
                || body_end < cursor
                || i + 1 < self.entries.len()
                    && body_end != usize::try_from(self.entries[i + 1].header_offset).ok()?
            {
                return None;
            }
            cursor = body_end;
        }
        None
    }

    pub fn sequential_bytes(&self) -> usize {
        self.image.len()
    }
}

fn answer_for(task: &Task, entry: &PackEntry) -> Option<TaskAnswer> {
    let id_match = entry.spec.local_id == task.target_local_id;
    let title_match = task
        .query_title
        .as_ref()
        .is_none_or(|t| t == &entry.spec.title);
    if !(id_match && title_match)
        || entry.spec.revision_id != task.expected_revision_id
        || entry.spec.payload_sha256 != task.expected_sha256
    {
        return None;
    }
    Some(TaskAnswer {
        task_id: task.task_id.clone(),
        local_id: entry.spec.local_id.clone(),
        revision_id: entry.spec.revision_id.clone(),
        payload_sha256: entry.spec.payload_sha256.clone(),
        payload_bytes: entry.spec.payload_bytes,
        payload_offset: entry.payload_offset,
    })
}

pub fn sha256(bytes: &[u8]) -> [u8; 32] {
    Sha256::digest(bytes).into()
}
pub fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

pub fn validate_pack(path: &Path, packed: &PackedImage) -> io::Result<()> {
    if packed.image.is_empty() {
        return Err(io::Error::new(io::ErrorKind::InvalidData, "empty image"));
    }
    let disk_len = std::fs::metadata(path)?.len();
    if disk_len != packed.image.len() as u64 {
        return Err(io::Error::new(
            io::ErrorKind::InvalidData,
            "pack length changed",
        ));
    }
    Ok(())
}
