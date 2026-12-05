//! Synthetic-only Windows boundary. This broker does not confine its caller.
//! No runtime fallback exists: LPAC, token validation and job limits must succeed.
#![cfg(windows)]

mod acl;
mod process;
mod probe;
mod binding;
mod evidence;
mod runtime;
mod token;
mod access;
pub use process::{Child, Limits, VerifiedRun};
pub use probe::{run_consumer_probe, run_prepublication_probe, ProbeReport};
pub use binding::{SetupReceipt, RuntimeGrant};
pub use evidence::TokenFacts;
pub use runtime::{ImageBinding,RuntimeAllowlist};

use std::{ffi::OsStr, fs, os::windows::ffi::OsStrExt, path::{Path, PathBuf}, ptr};
use std::io::Read;
use windows_sys::Win32::{Foundation::*, Security::{*, Isolation::*}};

pub const SYNTHETIC_ROOT: &str = r"C:\rp02-network-audit-20261102-v2";
pub type Result<T> = std::result::Result<T, BoundaryError>;

/// Fixed codes only: no OS error message, source text, key bytes or path escapes.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BoundaryError { Unsupported, Scope, Existing, Profile, Acl, Path, Io, Launch, Token, AccessApi, AccessSemantics, Limit, Timeout, Child, Probe, Publication }
impl BoundaryError {
    pub const fn code(self) -> &'static str { match self {
        Self::Unsupported => "BOUNDARY_UNSUPPORTED", Self::Scope => "BOUNDARY_SCOPE_REFUSAL",
        Self::Existing => "BOUNDARY_FRESHNESS_REFUSAL", Self::Profile => "BOUNDARY_PROFILE_REFUSAL",
        Self::Acl => "BOUNDARY_ACL_REFUSAL", Self::Path => "BOUNDARY_PATH_REFUSAL",
        Self::Io => "BOUNDARY_IO_REFUSAL", Self::Launch => "BOUNDARY_LAUNCH_REFUSAL",
        Self::Token => "BOUNDARY_TOKEN_REFUSAL", Self::Limit => "BOUNDARY_LIMIT_REFUSAL",
        Self::AccessApi => "BOUNDARY_ACCESSCHECK_API_REFUSAL", Self::AccessSemantics => "BOUNDARY_ACCESSCHECK_SEMANTICS_REFUSAL",
        Self::Timeout => "BOUNDARY_TIMEOUT", Self::Child => "BOUNDARY_CHILD_REFUSAL",
        Self::Probe => "BOUNDARY_PROBE_REFUSAL", Self::Publication => "BOUNDARY_PUBLICATION_REFUSAL",
    }}
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Role { Collector, Signer, Verifier, Consumer }
impl Role {
    pub const ALL: [Role; 4] = [Self::Collector, Self::Signer, Self::Verifier, Self::Consumer];
    pub const fn name(self) -> &'static str { match self { Self::Collector => "collector", Self::Signer => "signer", Self::Verifier => "verifier", Self::Consumer => "consumer" } }
    fn index(self) -> usize { match self { Self::Collector => 0, Self::Signer => 1, Self::Verifier => 2, Self::Consumer => 3 } }
}

pub(crate) fn wide(s: impl AsRef<OsStr>) -> Result<Vec<u16>> {
    let mut v: Vec<u16> = s.as_ref().encode_wide().collect();
    if v.contains(&0) { return Err(BoundaryError::Scope); }
    v.push(0); Ok(v)
}

pub(crate) struct Handle(pub HANDLE);
impl Handle {
    pub fn checked(h: HANDLE) -> Result<Self> {
        if h.is_null() || h == INVALID_HANDLE_VALUE { Err(BoundaryError::Io) } else { Ok(Self(h)) }
    }
}
impl Drop for Handle { fn drop(&mut self) { unsafe { CloseHandle(self.0); } } }

struct Profile { name: Vec<u16>, sid: PSID, text: String }
impl Profile {
    fn create(role: Role) -> Result<Self> {
        // No existing profile reuse, even if the name looks like a prior test run.
        let name = wide(format!("Kammi.RP02.Synthetic.NetworkAudit20261102.v2.{}", role.name()))?;
        let mut sid = ptr::null_mut();
        let hr = unsafe { CreateAppContainerProfile(name.as_ptr(), name.as_ptr(), name.as_ptr(), ptr::null(), 0, &mut sid) };
        if hr != 0 || sid.is_null() { return Err(BoundaryError::Profile); }
        let profile = Self { name, sid, text: acl::sid_text(sid)? };
        Ok(profile)
    }
}
impl Drop for Profile { fn drop(&mut self) { unsafe { FreeSid(self.sid); } } }

/// Owns fresh principals and pinned directory handles for one bounded experiment.
/// Failed attempts preserve their exact root, and cannot silently be resumed.
pub struct SyntheticBoundary {
    root: PathBuf,
    profiles: Vec<Profile>,
    admin: String,
    pins: Vec<Handle>,
    candidate_pins: Vec<Handle>,
    publication_used: bool,
    candidate_frozen: bool,
    execution_authorized: bool,
    frozen_binding: Option<VerificationBinding>,
}
#[derive(Clone, PartialEq, Eq)]
pub(super) struct VerificationBinding {
    verifier_exe_sha256: String,
    manifest_sha256: String,
    candidate_slots: Vec<(String,String)>,
    expected_args: Vec<String>,
}
impl SyntheticBoundary {
    /// Creates only the exact new synthetic root; never grants access elsewhere.
    pub fn create(root: &Path) -> Result<Self> {
        if root.as_os_str() != OsStr::new(SYNTHETIC_ROOT) { return Err(BoundaryError::Scope); }
        let admin = acl::current_user_sid()?;
        // Verify the drive root before creating the single allowed child.
        let _drive_pin = acl::pin_exact(Path::new(r"C:\"), true)?;
        acl::create_dir(root, &admin, &[], false).map_err(|_| BoundaryError::Existing)?;
        let mut this = Self { root: root.into(), profiles: Vec::with_capacity(4), admin, pins: Vec::new(), candidate_pins: Vec::new(), publication_used: false, candidate_frozen: false, execution_authorized: false, frozen_binding: None };
        this.pins.push(acl::pin_exact(root, true)?);
        for role in Role::ALL { this.profiles.push(Profile::create(role)?); }
        for left in 0..4 { for right in left + 1..4 {
            if unsafe { EqualSid(this.profiles[left].sid, this.profiles[right].sid) } != 0 { return Err(BoundaryError::Profile); }
        } }
        let all = this.grants(&Role::ALL, "0x001000a0"); // traverse+attributes, no list/write
        acl::set_path_dacl(root, &this.admin, &all, false)?;
        this.directory("bin", &Role::ALL, "0x001000a0", false)?;
        this.directory("private", &[Role::Collector, Role::Signer, Role::Verifier], "0x001000a0", false)?;
        this.directory("private/synthetic-input", &[Role::Collector], "FRFX", false)?;
        this.directory("private/trusted", &[Role::Signer, Role::Verifier], "0x001000a0", false)?;
        this.directory("private/trusted/synthetic-input", &[Role::Signer, Role::Verifier], "FRFX", false)?;
        this.directory("private/cas", &[Role::Collector], "FRFX", false)?;
        this.directory("private/logs", &[Role::Collector], "FRFX", false)?;
        this.directory("private/admin", &[], "FR", false)?;
        this.directory("private/synthetic-signing", &[Role::Signer], "FRFX", false)?;
        this.directory("private/draft-stage", &[Role::Collector], "FRFWFX", true)?;
        this.directory("private/candidate-stage", &[Role::Signer], "FRFWFX", true)?;
        this.directory("public", &[Role::Consumer], "FRFX", false)?;
        this.directory("reports", &[Role::Consumer], "FRFWFX", true)?;
        this.directory("work", &Role::ALL, "0x001000a0", false)?;
        for role in Role::ALL { this.directory(&format!("work/{}", role.name()), &[role], "FRFWFX", true)?; }
        // Explicit stage grants: signer reads draft, verifier reads candidate.
        this.replace_grants("private/draft-stage", &[(Role::Collector, "FRFWFX"), (Role::Signer, "FRFX")], true)?;
        this.replace_grants("private/candidate-stage", &[(Role::Signer, "FRFWFX"), (Role::Verifier, "FRFX")], true)?;
        Ok(this)
    }
    fn grants<'a>(&'a self, roles: &[Role], rights: &'a str) -> Vec<(&'a str, &'a str)> { roles.iter().map(|r| (self.profiles[r.index()].text.as_str(), rights)).collect() }
    fn directory(&mut self, name: &str, roles: &[Role], rights: &str, low: bool) -> Result<()> {
        let path = self.root.join(name);
        acl::create_dir(&path, &self.admin, &self.grants(roles, rights), low)?;
        self.pins.push(acl::pin_exact(&path, true)?); Ok(())
    }
    fn replace_grants(&self, name: &str, grants: &[(Role, &str)], low: bool) -> Result<()> {
        let grants: Vec<_> = grants.iter().map(|(r, rights)| (self.profiles[r.index()].text.as_str(), *rights)).collect();
        acl::set_path_dacl(&self.root.join(name), &self.admin, &grants, low)
    }
    pub fn root(&self) -> &Path { &self.root }
    pub fn create_escape_fixture(&self) -> Result<()> {
        acl::create_escape_junction(&self.root, &self.admin, &self.profiles[Role::Consumer.index()].text)
    }
    pub fn install_runtime_allowlist(&self,source:&Path)->Result<()> {
        use std::io::Write;
        if source.starts_with(&self.root){return Err(BoundaryError::Scope);}
        let file=acl::open_exact_read(source)?;let mut raw=Vec::new();
        file.take(131073).read_to_end(&mut raw).map_err(|_|BoundaryError::Io)?;
        runtime::parse_allowlist(&raw)?;
        let path=self.root.join("runtime-allowlist.json");
        let mut output=fs::OpenOptions::new().create_new(true).write(true).open(&path).map_err(|_|BoundaryError::Existing)?;
        output.write_all(&raw).and_then(|_|output.sync_all()).map_err(|_|BoundaryError::Io)?;drop(output);
        acl::set_path_dacl(&path,&self.admin,&[],false)
    }
    pub fn path(&self, relative: &str) -> Result<PathBuf> {
        let actual = match relative {
            "private/source" => "private/synthetic-input", "private/manifest" => "private/trusted/synthetic-input",
            "private/key" => "private/synthetic-signing", "private/draft" => "private/draft-stage/new-draft",
            "private/candidate" => "private/candidate-stage/new-candidate",
            "private/cas" | "private/logs" | "private/admin" | "public" | "reports" => relative,
            _ => return Err(BoundaryError::Scope),
        }; Ok(self.root.join(actual))
    }
    /// Source must be a normal, non-reparse executable from the granted build.
    /// Destination is create-only and its ACL admits exactly one synthetic role.
    pub fn install_binary(&self, role: Role, source: &Path) -> Result<()> {
        let mut input = acl::open_exact_read(source)?;
        let destination = self.root.join("bin").join(format!("{}.exe", role.name()));
        let mut output = fs::OpenOptions::new().create_new(true).write(true).open(&destination).map_err(|_| BoundaryError::Io)?;
        std::io::copy(&mut input, &mut output).map_err(|_| BoundaryError::Io)?;
        output.sync_all().map_err(|_| BoundaryError::Io)?; drop(output);
        acl::set_path_dacl(&destination, &self.admin, &self.grants(&[role], "FRFX"), false)
    }
    pub fn launch(&self, role: Role, args: &[String], limits: Limits, suspended: bool) -> Result<Child> {
        if !self.execution_authorized { return Err(BoundaryError::Scope); }
        self.assert_no_loopback_exemptions()?;
        if role == Role::Verifier && !self.candidate_frozen { return Err(BoundaryError::Publication); }
        process::launch(self, role, args, limits, suspended)
    }
    fn assert_no_loopback_exemptions(&self)->Result<()> {
        use windows_sys::Win32::{NetworkManagement::WindowsFirewall::NetworkIsolationGetAppContainerConfig,System::Memory::{GetProcessHeap,HeapFree}};
        let mut count=0; let mut entries=ptr::null_mut();
        if unsafe{NetworkIsolationGetAppContainerConfig(&mut count,&mut entries)}!=ERROR_SUCCESS{return Err(BoundaryError::Unsupported);}
        if count>0 && entries.is_null(){return Err(BoundaryError::Unsupported);}
        let mut denied=true;
        for index in 0..count as usize {
            let sid=unsafe{(*entries.add(index)).Sid};
            if sid.is_null(){denied=false;} else if self.profiles.iter().any(|p|unsafe{EqualSid(p.sid,sid)}!=0){denied=false;}
            unsafe{HeapFree(GetProcessHeap(),0,sid);}
        }
        if !entries.is_null(){unsafe{HeapFree(GetProcessHeap(),0,entries.cast());}}
        if denied{Ok(())}else{Err(BoundaryError::Scope)}
    }
    /// Called before starting the independent verifier: remove signer writes and
    /// retain file handles denying writes while permitting the broker's rename.
    pub fn freeze_candidate(&mut self) -> Result<()> {
        if self.candidate_frozen { return Err(BoundaryError::Publication); }
        self.record_candidate_stage("candidate-signer-acl-v1.json","SIGNER_STAGE")?;
        for name in ["payload.json", "receipt.json", "signature.bin", "envelope.json"] {
            let path = self.path("private/candidate")?.join(name);
            let grants = self.grants(&[Role::Verifier], "FR");
            acl::set_path_dacl(&path, &self.admin, &grants, false)?;
            self.candidate_pins.push(acl::pin_exact(&path, false)?);
        }
        self.replace_grants("private/candidate-stage/new-candidate", &[(Role::Verifier,"FRFX")], false)?;
        self.frozen_binding = Some(self.verification_binding()?);
        self.record_candidate_stage("candidate-verifier-acl-v1.json","VERIFIER_FROZEN_STAGE")?;
        self.candidate_frozen = true; Ok(())
    }
    fn record_candidate_stage(&self,slot:&str,stage:&str)->Result<()> {
        use std::io::Write;
        let binding=self.verification_binding()?;
        let candidate=self.path("private/candidate")?;
        let mut acls=Vec::with_capacity(5);
        acls.push(serde_json::json!({"slot":"DIRECTORY","acl":acl::snapshot_acl(&candidate)?}));
        for name in ["payload.json","receipt.json","signature.bin","envelope.json"] {
            acls.push(serde_json::json!({"slot":name,"acl":acl::snapshot_acl(&candidate.join(name))?}));
        }
        let record=serde_json::json!({"schema":"RP02_SYNTHETIC_CANDIDATE_ACL_STAGE_V1","stage":stage,"verifier_exe_sha256":binding.verifier_exe_sha256,"manifest_sha256":binding.manifest_sha256,"candidate_slots":binding.candidate_slots,"acls":acls});
        let bytes=kammi_jcs::canonical(&record).map_err(|_|BoundaryError::Io)?;
        let path=self.root.join(slot);
        let mut file=fs::OpenOptions::new().create_new(true).write(true).open(&path).map_err(|_|BoundaryError::Existing)?;
        file.write_all(&bytes).and_then(|_|file.sync_all()).map_err(|_|BoundaryError::Io)?;
        drop(file); acl::set_path_dacl(&path,&self.admin,&[],false)
    }
    fn verification_binding(&self) -> Result<VerificationBinding> {
        fn digest(path: &Path, max: usize) -> Result<String> {
            let file = acl::open_exact_read(path)?;
            let mut bytes = Vec::new();
            file.take(max as u64 + 1).read_to_end(&mut bytes).map_err(|_| BoundaryError::Io)?;
            if bytes.len() > max { return Err(BoundaryError::Limit); }
            Ok(kammi_jcs::raw_id(&bytes).to_string())
        }
        let candidate = self.path("private/candidate")?;
        let expected = ["payload.json", "receipt.json", "signature.bin", "envelope.json"];
        let entries: Vec<_> = fs::read_dir(&candidate).map_err(|_| BoundaryError::Publication)?.collect();
        if entries.len() != 4 || entries.iter().any(|e| e.as_ref().ok().and_then(|e| e.file_name().to_str().map(str::to_owned)).is_none_or(|n| !expected.contains(&n.as_str()))) { return Err(BoundaryError::Publication); }
        let mut candidate_slots = Vec::with_capacity(4);
        for slot in expected { candidate_slots.push((slot.into(),digest(&candidate.join(slot), crate::MAX_OUTPUT_BYTES)?)); }
        let trusted = self.path("private/manifest")?;
        let manifest_sha256 = digest(&trusted.join("manifest.json"),crate::MAX_MANIFEST_BYTES)?;
        let expected_args = vec![trusted.to_str().ok_or(BoundaryError::Scope)?.into(),manifest_sha256.clone(),candidate.to_str().ok_or(BoundaryError::Scope)?.into()];
        Ok(VerificationBinding { verifier_exe_sha256: digest(&self.root.join("bin/verifier.exe"),64*1024*1024)?,manifest_sha256,candidate_slots,expected_args })
    }
    /// A success receipt can only come from this boundary's verifier process.
    pub fn publish_verified(&mut self, permit: VerifiedRun) -> Result<()> {
        if self.publication_used || !self.candidate_frozen || permit.root != self.root { return Err(BoundaryError::Publication); }
        if self.frozen_binding.as_ref() != Some(&permit.binding) || self.verification_binding()? != permit.binding { return Err(BoundaryError::Publication); }
        // The capability is exact-executable/exact-argv/exact-manifest/exact-
        // candidate bound. Reconstruct independently again at the public gate.
        let trusted = crate::io::ReadRoot::open(&self.path("private/manifest")?, Some(crate::io::INPUT_ROOT_NAME)).map_err(|_| BoundaryError::Publication)?;
        let bound = crate::io::manifest(&trusted, &permit.binding.manifest_sha256.clone().into()).map_err(|_| BoundaryError::Publication)?;
        let packet = crate::io::read_packet(&self.path("private/candidate")?).map_err(|_| BoundaryError::Publication)?;
        crate::output::verify(&bound,&packet).map_err(|_| BoundaryError::Publication)?;
        let from = self.path("private/candidate")?;
        let to = self.root.join("public/packet");
        // First consumer grants occur only AFTER all verification above. The
        // directory gets its public name with a single no-replace rename.
        let gate = (|| {
            for slot in ["payload.json","receipt.json","signature.bin","envelope.json"] {
                acl::set_path_dacl(&from.join(slot),&self.admin,&self.grants(&[Role::Consumer],"FR"),false)?;
            }
            self.replace_grants("private/candidate-stage/new-candidate", &[(Role::Consumer,"FRFX")], false)?;
            // Windows refuses directory renames while descendant files are
            // open, even when those handles allow deletion. All untrusted
            // writer ACLs have been removed before releasing these pins.
            self.candidate_pins.clear();
            acl::move_no_replace(&from, &to)
        })();
        if let Err(error) = gate {
            let rollback = (|| {
                for slot in ["payload.json","receipt.json","signature.bin","envelope.json"] {
                    acl::set_path_dacl(&from.join(slot),&self.admin,&self.grants(&[Role::Verifier],"FR"),false)?;
                }
                self.replace_grants("private/candidate-stage/new-candidate", &[(Role::Verifier,"FRFX")], false)
            })();
            if rollback.is_err() { return Err(BoundaryError::Publication); }
            return Err(error);
        }
        self.publication_used = true; Ok(())
    }
}
