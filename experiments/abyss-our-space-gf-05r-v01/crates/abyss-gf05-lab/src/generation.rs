use crate::{authority::digest, Error};
use std::fs::{self, File, OpenOptions};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::process::Child;
use std::sync::Arc;

#[derive(Debug, Clone)]
pub struct GenerationStore {
    root: PathBuf,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Commit {
    pub id: String,
    pub parent: Option<String>,
    pub payload_hash: String,
    pub manifest_hash: String,
    pub sequence: u64,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GenerationBindings {
    pub canonical_identity: String,
    pub source_snapshot_digest: String,
    pub operation_version: String,
    pub representation_version: String,
    pub configuration_signature: String,
    pub dependency_signature: String,
    pub relationship_policy: String,
    pub arithmetic_contract: String,
    pub evidence_obligations: String,
    pub permission_policy: String,
    pub output_contract: String,
}

impl GenerationBindings {
    pub fn synthetic(payload: &[u8]) -> Self {
        let content = digest(payload);
        Self {
            canonical_identity: format!("synthetic-content-{content}"),
            source_snapshot_digest: content,
            operation_version: "gf05.synthetic-operation.v1".into(),
            representation_version: "gf05.synthetic-representation.v1".into(),
            configuration_signature: digest(b"gf05.synthetic-configuration.v1"),
            dependency_signature: digest(b"gf05.synthetic-dependencies.v1"),
            relationship_policy: "synthetic-typed-policy.v1".into(),
            arithmetic_contract: "byte-exact-v1".into(),
            evidence_obligations: "verified-manifest-and-payload.v1".into(),
            permission_policy: "current-permit-required.v1".into(),
            output_contract: "immutable-payload.v1".into(),
        }
    }

    fn entries(&self) -> [(&'static str, &str); 11] {
        [
            ("canonical_identity", &self.canonical_identity),
            ("source_snapshot_digest", &self.source_snapshot_digest),
            ("operation_version", &self.operation_version),
            ("representation_version", &self.representation_version),
            ("configuration_signature", &self.configuration_signature),
            ("dependency_signature", &self.dependency_signature),
            ("relationship_policy", &self.relationship_policy),
            ("arithmetic_contract", &self.arithmetic_contract),
            ("evidence_obligations", &self.evidence_obligations),
            ("permission_policy", &self.permission_policy),
            ("output_contract", &self.output_contract),
        ]
    }

    fn validate(&self) -> Result<(), Error> {
        if self.entries().iter().any(|(_, value)| {
            value.is_empty() || value.contains('\n') || value.contains('\r') || value.len() > 4096
        }) {
            return Err(Error::InvalidFixture("incomplete generation bindings"));
        }
        Ok(())
    }
}

#[derive(Debug, Clone)]
pub struct PinnedGeneration {
    pub id: String,
    pub parent: Option<String>,
    pub payload: Arc<[u8]>,
    pub payload_hash: String,
}

#[derive(Debug)]
pub struct ChildExitProof {
    pid: u32,
    exit_code: Option<i32>,
}

impl ChildExitProof {
    pub fn wait(mut child: Child) -> Result<Self, Error> {
        let pid = child.id();
        let status = child.wait().map_err(|e| Error::Io(e.to_string()))?;
        Ok(Self {
            pid,
            exit_code: status.code(),
        })
    }
    pub fn pid(&self) -> u32 {
        self.pid
    }
    pub fn exit_code(&self) -> Option<i32> {
        self.exit_code
    }
}

impl GenerationStore {
    pub fn open(root: &Path) -> Result<Self, Error> {
        for name in ["payloads", "manifests", "heads", "staging"] {
            fs::create_dir_all(root.join(name)).map_err(|e| Error::Io(e.to_string()))?;
        }
        Ok(Self {
            root: root.to_owned(),
        })
    }

    pub fn root(&self) -> &Path {
        &self.root
    }

    fn lock_path(&self) -> PathBuf {
        self.root.join("PUBLISH.lock")
    }

    fn acquire(&self) -> Result<PublishLock, Error> {
        let path = self.lock_path();
        let mut f = OpenOptions::new()
            .write(true)
            .create_new(true)
            .open(&path)
            .map_err(|_| Error::Refused("publisher lock exists"))?;
        writeln!(f, "pid={}", std::process::id()).map_err(|e| Error::Io(e.to_string()))?;
        f.flush().map_err(|e| Error::Io(e.to_string()))?;
        Ok(PublishLock { path })
    }

    fn head_unlocked(&self) -> Result<Option<Commit>, Error> {
        let mut commits = Vec::new();
        let entries =
            fs::read_dir(self.root.join("heads")).map_err(|e| Error::Io(e.to_string()))?;
        for entry in entries {
            let path = entry.map_err(|e| Error::Io(e.to_string()))?.path();
            if path.extension().and_then(|x| x.to_str()) != Some("commit") {
                continue;
            }
            commits.push(read_commit(&path)?);
        }
        if commits.is_empty() {
            return Ok(None);
        }
        let parents: std::collections::HashSet<&str> =
            commits.iter().filter_map(|c| c.parent.as_deref()).collect();
        for c in &commits {
            self.verify_commit(c)?;
            if let Some(parent) = &c.parent {
                let p = commits
                    .iter()
                    .find(|candidate| &candidate.id == parent)
                    .ok_or(Error::Integrity)?;
                if p.sequence >= c.sequence {
                    return Err(Error::Integrity);
                }
            } else if c.sequence != 1 {
                return Err(Error::Integrity);
            }
        }
        let mut leaves = commits.iter().filter(|c| !parents.contains(c.id.as_str()));
        let head = leaves.next().cloned().ok_or(Error::Integrity)?;
        if leaves.next().is_some() {
            return Err(Error::Refused("branch has multiple committed heads"));
        }
        Ok(Some(head))
    }

    pub fn head(&self) -> Result<Option<Commit>, Error> {
        self.head_unlocked()
    }

    pub fn publish(
        &self,
        expected_parent: Option<&str>,
        id: &str,
        payload: &[u8],
    ) -> Result<Commit, Error> {
        let bindings = GenerationBindings::synthetic(payload);
        self.publish_with_bindings(expected_parent, id, payload, &bindings)
    }

    pub fn publish_with_bindings(
        &self,
        expected_parent: Option<&str>,
        id: &str,
        payload: &[u8],
        bindings: &GenerationBindings,
    ) -> Result<Commit, Error> {
        validate_id(id)?;
        bindings.validate()?;
        if payload.len() > 32 * 1024 * 1024 {
            return Err(Error::Limit("generation payload"));
        }
        let _lock = self.acquire()?;
        let current = self.head_unlocked()?;
        if current.as_ref().map(|c| c.id.as_str()) != expected_parent {
            return Err(Error::StaleHead);
        }
        self.publish_locked(expected_parent, id, payload, bindings)
    }

    fn publish_locked(
        &self,
        parent: Option<&str>,
        id: &str,
        payload: &[u8],
        bindings: &GenerationBindings,
    ) -> Result<Commit, Error> {
        let staging = self.root.join("staging");
        let staged_payload = staging.join(format!("{id}.payload"));
        let mut file = OpenOptions::new()
            .write(true)
            .create_new(true)
            .open(&staged_payload)
            .map_err(|e| Error::Io(e.to_string()))?;
        file.write_all(payload)
            .map_err(|e| Error::Io(e.to_string()))?;
        file.flush().map_err(|e| Error::Io(e.to_string()))?;
        drop(file);
        fault_injection_point("after-payload-stage");
        let actual_payload_hash = hash_file(&staged_payload)?;
        if actual_payload_hash != digest(payload) {
            return Err(Error::Integrity);
        }
        let mut manifest = format!(
            "schema=gf05.generation.v2\nid={id}\nparent={}\npayload_sha256={actual_payload_hash}\n",
            parent.unwrap_or("GENESIS")
        );
        for (key, value) in bindings.entries() {
            manifest.push_str(key);
            manifest.push('=');
            manifest.push_str(value);
            manifest.push('\n');
        }
        let manifest_hash = digest(manifest.as_bytes());
        let staged_manifest = staging.join(format!("{id}.manifest"));
        write_create_new(&staged_manifest, manifest.as_bytes())?;
        fault_injection_point("after-manifest-stage");
        verify_pair(
            &staged_payload,
            &staged_manifest,
            id,
            parent,
            &actual_payload_hash,
            bindings,
        )?;
        let payload_path = self.root.join("payloads").join(format!("{id}.bin"));
        let manifest_path = self.root.join("manifests").join(format!("{id}.manifest"));
        fs::rename(&staged_payload, &payload_path).map_err(|e| Error::Io(e.to_string()))?;
        fault_injection_point("after-payload-rename");
        fs::rename(&staged_manifest, &manifest_path).map_err(|e| Error::Io(e.to_string()))?;
        fault_injection_point("after-manifest-rename");
        let sequence = self
            .head_unlocked()?
            .map_or(1, |c| c.sequence.saturating_add(1));
        let body = format!(
            "{sequence}\n{id}\n{}\n{actual_payload_hash}\n{manifest_hash}\n",
            parent.unwrap_or("GENESIS")
        );
        let commit_text = format!("{body}{}\n", digest(body.as_bytes()));
        let tmp = staging.join(format!("{id}.commit.tmp"));
        write_create_new(&tmp, commit_text.as_bytes())?;
        fault_injection_point("before-commit-visibility");
        let final_path = self
            .root
            .join("heads")
            .join(format!("{sequence:08}-{id}.commit"));
        fs::rename(tmp, &final_path).map_err(|e| Error::Io(e.to_string()))?;
        fault_injection_point("after-commit-visibility");
        let commit = read_commit(&final_path)?;
        self.verify_commit(&commit)?;
        Ok(commit)
    }

    pub fn pin(&self, id: &str) -> Result<PinnedGeneration, Error> {
        let commit = self
            .find_commit(id)?
            .ok_or(Error::Refused("generation not committed"))?;
        self.verify_commit(&commit)?;
        let payload = fs::read(self.root.join("payloads").join(format!("{id}.bin")))
            .map_err(|e| Error::Io(e.to_string()))?;
        Ok(PinnedGeneration {
            id: id.to_owned(),
            parent: commit.parent,
            payload: Arc::from(payload),
            payload_hash: commit.payload_hash,
        })
    }

    pub fn manifest_bytes(&self, id: &str) -> Result<Vec<u8>, Error> {
        let commit = self
            .find_commit(id)?
            .ok_or(Error::Refused("generation not committed"))?;
        self.verify_commit(&commit)?;
        fs::read(self.root.join("manifests").join(format!("{id}.manifest")))
            .map_err(|_| Error::Integrity)
    }

    pub fn restore(
        &self,
        expected_head: &str,
        old_id: &str,
        new_id: &str,
    ) -> Result<Commit, Error> {
        let old = self.pin(old_id)?;
        self.publish(Some(expected_head), new_id, &old.payload)
    }

    pub fn reclaim_orphans(&self, protected_ids: &[String]) -> Result<u64, Error> {
        let head = self.head_unlocked()?;
        let mut protected: std::collections::HashSet<String> =
            protected_ids.iter().cloned().collect();
        let mut cur = head.map(|c| c.id);
        while let Some(id) = cur {
            if !protected.insert(id.clone()) {
                break;
            }
            cur = self.find_commit(&id)?.and_then(|c| c.parent);
        }
        let mut reclaimed = 0u64;
        for entry in
            fs::read_dir(self.root.join("payloads")).map_err(|e| Error::Io(e.to_string()))?
        {
            let path = entry.map_err(|e| Error::Io(e.to_string()))?.path();
            let Some(name) = path.file_stem().and_then(|x| x.to_str()) else {
                continue;
            };
            if !protected.contains(name) && self.find_commit(name)?.is_none() {
                let len = fs::metadata(&path)
                    .map_err(|e| Error::Io(e.to_string()))?
                    .len();
                fs::remove_file(&path).map_err(|e| Error::Io(e.to_string()))?;
                reclaimed = reclaimed.saturating_add(len);
            }
        }
        Ok(reclaimed)
    }

    pub fn recover_abandoned(&self, proof: &ChildExitProof) -> Result<bool, Error> {
        let path = self.lock_path();
        if !path.exists() {
            return Ok(false);
        }
        let mut text = String::new();
        File::open(&path)
            .and_then(|mut f| f.read_to_string(&mut text))
            .map_err(|e| Error::Io(e.to_string()))?;
        let expected = format!("pid={}\n", proof.pid);
        if !text.starts_with(&expected) || proof.exit_code.is_none() {
            return Err(Error::Refused("lock owner exit not verified"));
        }
        fs::remove_file(path).map_err(|e| Error::Io(e.to_string()))?;
        Ok(true)
    }

    pub fn stage_for_process_exit(&self, id: &str, payload: &[u8]) -> Result<(), Error> {
        validate_id(id)?;
        let lock = self.acquire()?;
        let path = self.root.join("staging").join(format!("{id}.payload"));
        let mut file = OpenOptions::new()
            .write(true)
            .create_new(true)
            .open(path)
            .map_err(|e| Error::Io(e.to_string()))?;
        file.write_all(payload)
            .map_err(|e| Error::Io(e.to_string()))?;
        file.flush().map_err(|e| Error::Io(e.to_string()))?;
        // Deliberately preserve the lock file so the child process-exit test
        // exercises recovery of an abandoned publisher lock.
        std::mem::forget(lock);
        Ok(())
    }

    fn find_commit(&self, id: &str) -> Result<Option<Commit>, Error> {
        for entry in fs::read_dir(self.root.join("heads")).map_err(|e| Error::Io(e.to_string()))? {
            let path = entry.map_err(|e| Error::Io(e.to_string()))?.path();
            if path.extension().and_then(|x| x.to_str()) == Some("commit") {
                let c = read_commit(&path)?;
                if c.id == id {
                    return Ok(Some(c));
                }
            }
        }
        Ok(None)
    }

    fn verify_commit(&self, c: &Commit) -> Result<(), Error> {
        let payload = self.root.join("payloads").join(format!("{}.bin", c.id));
        let manifest = self
            .root
            .join("manifests")
            .join(format!("{}.manifest", c.id));
        if hash_file(&payload)? != c.payload_hash {
            return Err(Error::Integrity);
        }
        let bytes = fs::read(&manifest).map_err(|_| Error::Integrity)?;
        if digest(&bytes) != c.manifest_hash {
            return Err(Error::Integrity);
        }
        let text = String::from_utf8(bytes).map_err(|_| Error::Integrity)?;
        if !text.starts_with("schema=gf05.generation.v2\n")
            || !text.contains(&format!("id={}\n", c.id))
            || !text.contains(&format!(
                "parent={}\n",
                c.parent.as_deref().unwrap_or("GENESIS")
            ))
            || !text.contains(&format!("payload_sha256={}\n", c.payload_hash))
        {
            return Err(Error::Integrity);
        }
        let manifest_bindings = parse_bindings(&text)?;
        manifest_bindings.validate()?;
        Ok(())
    }
}

#[cfg(feature = "gf05r-fault-injection")]
fn fault_injection_point(point: &str) {
    if std::env::var("GF05R_CRASH_AFTER").as_deref() == Ok(point) {
        std::process::exit(80);
    }
}

#[cfg(not(feature = "gf05r-fault-injection"))]
#[inline(always)]
fn fault_injection_point(_: &str) {}

#[derive(Debug)]
struct PublishLock {
    path: PathBuf,
}
impl Drop for PublishLock {
    fn drop(&mut self) {
        let _ = fs::remove_file(&self.path);
    }
}

fn validate_id(id: &str) -> Result<(), Error> {
    if id.is_empty()
        || id.len() > 80
        || !id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
    {
        return Err(Error::InvalidFixture("generation identity"));
    }
    Ok(())
}

fn write_create_new(path: &Path, bytes: &[u8]) -> Result<(), Error> {
    let mut f = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(path)
        .map_err(|e| Error::Io(e.to_string()))?;
    f.write_all(bytes).map_err(|e| Error::Io(e.to_string()))?;
    f.flush().map_err(|e| Error::Io(e.to_string()))?;
    Ok(())
}

fn hash_file(path: &Path) -> Result<String, Error> {
    let mut f = File::open(path).map_err(|e| Error::Io(e.to_string()))?;
    let mut bytes = Vec::new();
    f.read_to_end(&mut bytes)
        .map_err(|e| Error::Io(e.to_string()))?;
    Ok(digest(&bytes))
}

fn verify_pair(
    payload: &Path,
    manifest: &Path,
    id: &str,
    parent: Option<&str>,
    payload_hash: &str,
    bindings: &GenerationBindings,
) -> Result<(), Error> {
    if hash_file(payload)? != payload_hash {
        return Err(Error::Integrity);
    }
    let text = fs::read_to_string(manifest).map_err(|e| Error::Io(e.to_string()))?;
    if !text.starts_with("schema=gf05.generation.v2\n")
        || !text.contains(&format!("id={id}\n"))
        || !text.contains(&format!("parent={}\n", parent.unwrap_or("GENESIS")))
        || !text.contains(&format!("payload_sha256={payload_hash}\n"))
    {
        return Err(Error::Integrity);
    }
    let parsed = parse_bindings(&text)?;
    if &parsed != bindings {
        return Err(Error::Integrity);
    }
    Ok(())
}

fn parse_bindings(text: &str) -> Result<GenerationBindings, Error> {
    let mut values = hashbrown::HashMap::new();
    for line in text.lines() {
        if let Some((key, value)) = line.split_once('=') {
            if values.insert(key, value).is_some() {
                return Err(Error::Integrity);
            }
        }
    }
    let get = |key| values.get(key).copied().ok_or(Error::Integrity);
    Ok(GenerationBindings {
        canonical_identity: get("canonical_identity")?.to_owned(),
        source_snapshot_digest: get("source_snapshot_digest")?.to_owned(),
        operation_version: get("operation_version")?.to_owned(),
        representation_version: get("representation_version")?.to_owned(),
        configuration_signature: get("configuration_signature")?.to_owned(),
        dependency_signature: get("dependency_signature")?.to_owned(),
        relationship_policy: get("relationship_policy")?.to_owned(),
        arithmetic_contract: get("arithmetic_contract")?.to_owned(),
        evidence_obligations: get("evidence_obligations")?.to_owned(),
        permission_policy: get("permission_policy")?.to_owned(),
        output_contract: get("output_contract")?.to_owned(),
    })
}

fn read_commit(path: &Path) -> Result<Commit, Error> {
    let text = fs::read_to_string(path).map_err(|e| Error::Io(e.to_string()))?;
    let mut lines = text.lines();
    let sequence: u64 = lines
        .next()
        .ok_or(Error::Integrity)?
        .parse()
        .map_err(|_| Error::Integrity)?;
    let id = lines.next().ok_or(Error::Integrity)?.to_owned();
    let parent_text = lines.next().ok_or(Error::Integrity)?;
    let payload_hash = lines.next().ok_or(Error::Integrity)?.to_owned();
    let manifest_hash = lines.next().ok_or(Error::Integrity)?.to_owned();
    let signed = lines.next().ok_or(Error::Integrity)?;
    let body = format!("{sequence}\n{id}\n{parent_text}\n{payload_hash}\n{manifest_hash}\n");
    if digest(body.as_bytes()) != signed || lines.next().is_some() {
        return Err(Error::Integrity);
    }
    validate_id(&id)?;
    Ok(Commit {
        id,
        parent: (parent_text != "GENESIS").then(|| parent_text.to_owned()),
        payload_hash,
        manifest_hash,
        sequence,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use tempfile::tempdir;

    #[test]
    fn expected_head_pins_restore_and_reclaim_orphan_only() {
        let tmp = tempdir().unwrap();
        let store = GenerationStore::open(tmp.path()).unwrap();
        let a = store.publish(None, "g1", b"first").unwrap();
        assert_eq!(store.head().unwrap().unwrap().id, "g1");
        let pin = store.pin("g1").unwrap();
        assert!(matches!(
            store.publish(None, "stale", b"bad"),
            Err(Error::StaleHead)
        ));
        let b = store.publish(Some("g1"), "g2", b"second").unwrap();
        assert_eq!(pin.payload.as_ref(), b"first");
        let restored = store.restore(&b.id, &a.id, "g3").unwrap();
        assert_eq!(store.pin("g3").unwrap().payload.as_ref(), b"first");
        fs::write(tmp.path().join("payloads/orphan.bin"), b"orphan").unwrap();
        assert_eq!(store.reclaim_orphans(&["g1".into()]).unwrap(), 6);
        assert!(tmp.path().join("payloads/g1.bin").exists());
        assert_eq!(store.head().unwrap().unwrap().id, restored.id);
    }

    #[test]
    fn damaged_payload_fails_closed_and_refuses_reclamation_of_head() {
        let tmp = tempdir().unwrap();
        let store = GenerationStore::open(tmp.path()).unwrap();
        store.publish(None, "g1", b"content").unwrap();
        fs::write(tmp.path().join("payloads/g1.bin"), b"changed").unwrap();
        assert!(matches!(store.head(), Err(Error::Integrity)));
        assert!(store.reclaim_orphans(&[]).is_err());
    }

    #[test]
    fn missing_payload_and_partial_unpublished_artifacts_fail_closed() {
        let tmp = tempdir().unwrap();
        let store = GenerationStore::open(tmp.path()).unwrap();
        let partial_payload = tmp.path().join("staging/partial.payload");
        fs::write(&partial_payload, b"half a payload").unwrap();
        fs::write(
            tmp.path().join("staging/partial.manifest"),
            b"schema=gf05.generation.v1\nid=",
        )
        .unwrap();
        fs::write(
            tmp.path().join("heads/00000002-partial.commit.tmp"),
            b"truncated commit",
        )
        .unwrap();
        assert!(store.head().unwrap().is_none());
        let committed = store.publish(None, "safe", b"complete").unwrap();
        fs::remove_file(tmp.path().join("payloads/safe.bin")).unwrap();
        assert!(matches!(
            store.pin(&committed.id),
            Err(Error::Integrity) | Err(Error::Io(_))
        ));
        assert!(matches!(
            store.head(),
            Err(Error::Integrity) | Err(Error::Io(_))
        ));
    }

    #[test]
    fn concurrent_expected_genesis_writers_never_both_publish() {
        let tmp = tempdir().unwrap();
        let root = tmp.path().to_owned();
        let a = std::thread::spawn({
            let root = root.clone();
            move || {
                GenerationStore::open(&root)
                    .unwrap()
                    .publish(None, "writer-a", b"a")
            }
        });
        let b = std::thread::spawn({
            let root = root.clone();
            move || {
                GenerationStore::open(&root)
                    .unwrap()
                    .publish(None, "writer-b", b"b")
            }
        });
        let a = a.join().unwrap();
        let b = b.join().unwrap();
        assert_ne!(a.is_ok(), b.is_ok());
        let store = GenerationStore::open(&root).unwrap();
        let head = store.head().unwrap().unwrap();
        assert_eq!(head.sequence, 1);
        assert!(head.id == "writer-a" || head.id == "writer-b");
    }

    #[test]
    fn incomplete_authority_bindings_refuse_before_publication() {
        let tmp = tempdir().unwrap();
        let store = GenerationStore::open(tmp.path()).unwrap();
        let mut bindings = GenerationBindings::synthetic(b"payload");
        bindings.evidence_obligations.clear();
        assert!(store
            .publish_with_bindings(None, "incomplete", b"payload", &bindings)
            .is_err());
        assert!(store.head().unwrap().is_none());
    }

    #[test]
    fn committed_manifest_binds_content_computation_and_authority_contracts() {
        let tmp = tempdir().unwrap();
        let store = GenerationStore::open(tmp.path()).unwrap();
        let mut bindings = GenerationBindings::synthetic(b"payload");
        bindings.operation_version = "operation-r7".into();
        bindings.permission_policy = "policy-epoch-12".into();
        let commit = store
            .publish_with_bindings(None, "bound", b"payload", &bindings)
            .unwrap();
        let manifest = String::from_utf8(store.manifest_bytes(&commit.id).unwrap()).unwrap();
        assert!(manifest.contains("operation_version=operation-r7\n"));
        assert!(manifest.contains("permission_policy=policy-epoch-12\n"));
        assert!(manifest.contains(&format!("payload_sha256={}\n", digest(b"payload"))));
    }
}
