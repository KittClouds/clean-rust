//! Local transport binding. Authority remains the outer Library stage and lease.
use super::*;
use serde::{Deserialize, Serialize};
use std::{io::{Read, Write}, os::windows::fs::MetadataExt};

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct PrincipalBinding { pub role: String, pub sid: String }
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ObjectBinding { pub slot: String, pub kind: String, pub acl: String, pub sha256: Option<String>, pub bytes: u64 }
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SetupReceipt {
    pub schema: String,
    pub synthetic_root: String,
    pub principals: Vec<PrincipalBinding>,
    pub objects: Vec<ObjectBinding>,
    pub setup_only_no_process_launches: bool,
    pub loopback_exemptions_absent: bool,
}
#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct RuntimeGrant {
    pub schema: String,
    pub engineering_scope_id: String,
    pub setup_id: String,
    pub synthetic_execution_authorized: bool,
}
fn hash(bytes: &[u8]) -> String { kammi_jcs::raw_id(bytes).to_string() }
fn valid_id(id: &str) -> bool { kammi_jcs::Sha256Id::parse(id).is_ok() }
fn closed_bytes<T: Serialize>(v: &T) -> Result<Vec<u8>> {
    let v = serde_json::to_value(v).map_err(|_| BoundaryError::Io)?;
    kammi_jcs::canonical(&v).map_err(|_| BoundaryError::Io)
}
fn read_bounded(path: &Path, max: usize) -> Result<Vec<u8>> {
    let file = acl::open_exact_read(path)?;
    let n = file.metadata().map_err(|_| BoundaryError::Io)?.len();
    if n > max as u64 { return Err(BoundaryError::Limit); }
    let mut bytes = Vec::with_capacity(n as usize);
    file.take(max as u64 + 1).read_to_end(&mut bytes).map_err(|_| BoundaryError::Io)?;
    if bytes.len() as u64 != n { return Err(BoundaryError::Io); } Ok(bytes)
}
fn write_new(path: &Path, bytes: &[u8]) -> Result<()> {
    let mut file = fs::OpenOptions::new().create_new(true).write(true).open(path).map_err(|_| BoundaryError::Existing)?;
    file.write_all(bytes).and_then(|_| file.sync_all()).map_err(|_| BoundaryError::Io)
}
impl SyntheticBoundary {
    /// Copies ONLY verified synthetic fixture slots. Never copies a directory
    /// recursively, arbitrary slot names, hidden metadata, or historical inputs.
    pub fn install_fixture(&self, parent: &Path) -> Result<String> {
        let input = parent.join("synthetic-input");
        let raw = read_bounded(&input.join("manifest.json"), crate::MAX_MANIFEST_BYTES)?;
        let id = crate::model::Identity::of(&raw);
        let bound = crate::bind_manifest(&raw, id).map_err(|_| BoundaryError::Scope)?;
        let source = self.path("private/source")?;
        write_new(&source.join("manifest.json"), &raw)?;
        write_new(&self.path("private/manifest")?.join("manifest.json"), &raw)?;
        let mut approved = Vec::with_capacity(bound.manifest().sources.len());
        let mut storage = Vec::with_capacity(bound.manifest().sources.len());
        for spec in &bound.manifest().sources {
            if spec.input_id.is_some() {
                let slot = crate::source_filename(spec.source_key);
                let bytes = read_bounded(&input.join(&slot), crate::MAX_SOURCE_BYTES)?;
                storage.push((spec.source_key, slot, bytes));
            }
        }
        for (key, _, bytes) in &storage { approved.push(crate::SourceInput { source_key: *key, bytes }); }
        crate::collect(&bound, &approved).map_err(|_| BoundaryError::Scope)?;
        for (_, slot, bytes) in &storage { write_new(&source.join(slot), bytes)?; }
        if !storage.iter().any(|(key,_,_)| *key == 1) { return Err(BoundaryError::Scope); }
        let key = read_bounded(&parent.join("synthetic-signing/synthetic-ed25519-seed.bin"), 32)?;
        // Public RFC 8032 vector ONLY. Real or unexpected keys are refused.
        let expected: [u8;32] = [0x9d,0x61,0xb1,0x9d,0xef,0xfd,0x5a,0x60,0xba,0x84,0x4a,0xf4,0x92,0xec,0x2c,0xc4,0x44,0x49,0xc5,0x69,0x7b,0x32,0x69,0x19,0x70,0x3b,0xac,0x03,0x1c,0xae,0x7f,0x60];
        if key != expected { return Err(BoundaryError::Scope); }
        write_new(&self.path("private/key")?.join("synthetic-ed25519-seed.bin"), &key)?;
        for (slot, bytes) in [("private/cas/canary.bin", b"RP02_SYNTHETIC_CAS_ONLY".as_slice()), ("private/logs/canary.log", b"RP02_SYNTHETIC_LOG_ONLY"), ("private/admin/mock-credential.bin", b"RP02_SYNTHETIC_MOCK_CREDENTIAL_ONLY")] { write_new(&self.root.join(slot), bytes)?; }
        self.create_escape_fixture()?; Ok(id.0.to_string())
    }
    fn snapshot(&self) -> Result<SetupReceipt> {
        fn visit(root: &Path, path: &Path, output: &mut Vec<ObjectBinding>) -> Result<()> {
            if output.len() >= 256 || path.components().count() > 16 { return Err(BoundaryError::Limit); }
            let relative = path.strip_prefix(root).map_err(|_| BoundaryError::Path)?;
            let slot = relative.to_str().ok_or(BoundaryError::Path)?.replace('\\', "/");
            if slot == "setup-receipt.json" { return Ok(()); }
            let metadata = fs::symlink_metadata(path).map_err(|_| BoundaryError::Io)?;
            if metadata.file_attributes() & 0x400 != 0 {
                if slot != "escape" { return Err(BoundaryError::Path); }
                acl::verify_escape_target(root)?;
                output.push(ObjectBinding { slot, kind: "SYNTHETIC_JUNCTION".into(), acl: acl::snapshot_acl(path)?, sha256: None, bytes: 0 });
                return Ok(());
            }
            if metadata.is_dir() {
                let _pin = acl::pin_exact(path, true)?;
                output.push(ObjectBinding { slot, kind: "DIRECTORY".into(), acl: acl::snapshot_acl(path)?, sha256: None, bytes: 0 });
                for entry in fs::read_dir(path).map_err(|_| BoundaryError::Io)? {
                    visit(root, &entry.map_err(|_| BoundaryError::Io)?.path(), output)?;
                    if output.len() > 256 { return Err(BoundaryError::Limit); }
                }
            } else if metadata.is_file() {
                let limit = if slot.starts_with("bin/") { 64*1024*1024 } else { crate::MAX_OUTPUT_BYTES };
                let bytes = read_bounded(path, limit)?;
                output.push(ObjectBinding { slot, kind: "FILE".into(), acl: acl::snapshot_acl(path)?, sha256: Some(hash(&bytes)), bytes: bytes.len() as u64 });
            } else { return Err(BoundaryError::Path); }
            Ok(())
        }
        let mut objects = Vec::new(); visit(&self.root, &self.root, &mut objects)?;
        objects.sort_unstable_by(|a,b| a.slot.cmp(&b.slot));
        self.assert_no_loopback_exemptions()?;
        Ok(SetupReceipt { schema: "RP02_SYNTHETIC_WINDOWS_SETUP_V1".into(), synthetic_root: SYNTHETIC_ROOT.into(), principals: Role::ALL.iter().map(|r| PrincipalBinding { role: r.name().into(), sid: self.profiles[r.index()].text.clone() }).collect(), objects, setup_only_no_process_launches: true,loopback_exemptions_absent:true })
    }
    /// Administrative receipt containing actual synthetic SID/ACL/file bindings.
    /// It grants no permission to launch a process.
    pub fn seal_setup(&self) -> Result<String> {
        if self.execution_authorized { return Err(BoundaryError::Scope); }
        let snapshot = self.snapshot()?;
        for role in Role::ALL {
            if !snapshot.objects.iter().any(|o| o.slot == format!("bin/{}.exe", role.name()) && o.kind == "FILE") { return Err(BoundaryError::Scope); }
        }
        for slot in ["escape", "private/synthetic-input/synthetic-source-00000001.json", "private/trusted/synthetic-input/manifest.json", "private/synthetic-signing/synthetic-ed25519-seed.bin", "private/cas/canary.bin", "private/logs/canary.log", "private/admin/mock-credential.bin"] {
            if !snapshot.objects.iter().any(|o| o.slot == slot) { return Err(BoundaryError::Scope); }
        }
        let bytes = closed_bytes(&snapshot)?;
        let path = self.root.join("setup-receipt.json");
        write_new(&path, &bytes)?;
        acl::set_path_dacl(&path, &self.admin, &[], false)?;
        Ok(hash(&bytes))
    }
    /// Reopens only a SHA-bound setup. Grant is a local transport for the outer
    /// registered engineering scope; it is not a self-issued authority token.
    pub fn open_bound(root: &Path, setup_id: &str, grant_path: &Path, grant_id: &str, engineering_scope_id: &str) -> Result<Self> {
        if root.as_os_str() != OsStr::new(SYNTHETIC_ROOT) || !valid_id(setup_id) || !valid_id(grant_id) || !valid_id(engineering_scope_id) || grant_path.starts_with(root) { return Err(BoundaryError::Scope); }
        let grant_bytes = read_bounded(grant_path, 16384)?;
        if hash(&grant_bytes) != grant_id { return Err(BoundaryError::Scope); }
        let grant: RuntimeGrant = serde_json::from_slice(&grant_bytes).map_err(|_| BoundaryError::Scope)?;
        if closed_bytes(&grant)? != grant_bytes || grant.schema != "RP02_SYNTHETIC_WINDOWS_EXECUTION_TRANSPORT_V1" || grant.setup_id != setup_id || grant.engineering_scope_id != engineering_scope_id || !grant.synthetic_execution_authorized { return Err(BoundaryError::Scope); }
        let bytes = read_bounded(&root.join("setup-receipt.json"), 262144)?;
        if hash(&bytes) != setup_id { return Err(BoundaryError::Scope); }
        let receipt: SetupReceipt = serde_json::from_slice(&bytes).map_err(|_| BoundaryError::Scope)?;
        if closed_bytes(&receipt)? != bytes || receipt.schema != "RP02_SYNTHETIC_WINDOWS_SETUP_V1" || receipt.synthetic_root != SYNTHETIC_ROOT || !receipt.setup_only_no_process_launches { return Err(BoundaryError::Scope); }
        let mut this = Self { root: root.into(), profiles: Vec::with_capacity(4), admin: acl::current_user_sid()?, pins: vec![acl::pin_exact(root,true)?], publication_used:false, candidate_frozen:false, execution_authorized:false, frozen_binding:None };
        for role in Role::ALL {
            let name = wide(format!("Kammi.RP02.Synthetic.20261020.v1.{}", role.name()))?;
            let mut sid = ptr::null_mut();
            if unsafe { DeriveAppContainerSidFromAppContainerName(name.as_ptr(), &mut sid) } != 0 || sid.is_null() { return Err(BoundaryError::Profile); }
            this.profiles.push(Profile { name, sid, text: acl::sid_text(sid)? });
        }
        if this.snapshot()? != receipt { return Err(BoundaryError::Scope); }
        // Pin every ordinary object for the complete run. No write sharing.
        // Mutable output directories are empty at the setup binding boundary.
        for object in &receipt.objects {
            if object.kind != "SYNTHETIC_JUNCTION" { this.pins.push(acl::pin_exact(&root.join(&object.slot), object.kind == "DIRECTORY")?); }
        }
        this.execution_authorized = true; Ok(this)
    }
}
