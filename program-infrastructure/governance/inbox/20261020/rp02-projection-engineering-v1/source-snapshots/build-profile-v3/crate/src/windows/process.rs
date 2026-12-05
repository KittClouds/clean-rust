//! Mandatory LPAC process creation, token inspection, and bounded owned jobs.
//! API contract: https://learn.microsoft.com/windows/win32/secauthz/implementing-an-appcontainer
use super::*;
use std::{ffi::c_void, mem::{size_of, zeroed}};
use std::time::{Duration,Instant};
use windows_sys::Win32::{System::{Threading::*, JobObjects::*, WindowsProgramming::*, Diagnostics::Debug::DebugSetProcessKillOnExit, SystemInformation::GetWindowsDirectoryW, SystemServices::{JOB_OBJECT_UILIMIT_ALL, SECURITY_MANDATORY_LOW_RID}}};

#[derive(Clone, Copy)]
pub struct Limits { pub memory_bytes: usize, pub cpu_rate: u32, pub cpu_seconds: u32, pub wall_ms: u32 }
impl Default for Limits {
    fn default() -> Self { Self { memory_bytes: 128 * 1024 * 1024, cpu_rate: 2000, cpu_seconds: 5, wall_ms: 15000 } }
}
impl Limits {
    fn validate(self) -> Result<Self> {
        if !(16*1024*1024..=256*1024*1024).contains(&self.memory_bytes) || !(1..=2500).contains(&self.cpu_rate) || !(1..=10).contains(&self.cpu_seconds) || !(1..=30000).contains(&self.wall_ms) { return Err(BoundaryError::Limit); }
        Ok(self)
    }
}
pub struct VerifiedRun { pub(super) root: PathBuf, pub(super) binding: VerificationBinding }
pub struct Child {
    process: Handle,
    thread: Handle,
    job: Handle,
    role: Role,
    root: PathBuf,
    pid: u32,
    deadline: Instant,
    resumed: bool,
    finished: bool,
    verification_binding: Option<VerificationBinding>,
    facts:Option<TokenFacts>,
    watchdog:Option<std::sync::mpsc::SyncSender<()>>,
    runtime:Option<runtime::RuntimeAudit>,
    never_resumed_target:bool,
}
impl Child {
    pub fn process_id(&self) -> u32 { self.pid }
    pub fn token_validated(&self) -> bool { true }
    pub fn token_facts(&self) -> Result<&TokenFacts> { self.facts.as_ref().ok_or(BoundaryError::Token) }
    pub fn is_never_resumed_target(&self)->bool{self.never_resumed_target && !self.resumed}
    pub fn resume(&mut self) -> Result<()> {
        if self.resumed || self.never_resumed_target { return Err(BoundaryError::Launch); }
        if unsafe { ResumeThread(self.thread.0) } != 1 { return Err(BoundaryError::Launch); }
        self.resumed = true; Ok(())
    }
    pub fn terminate_owned(&mut self) -> Result<()> {
        if self.finished { return Ok(()); }
        if !termination_confirmed(unsafe { TerminateJobObject(self.job.0, 125) },self.process.0) { return Err(BoundaryError::Child); }
        if let Some(runtime)=self.runtime.as_mut(){runtime.drain_terminated();}
        if unsafe { WaitForSingleObject(self.process.0, 5000) } != WAIT_OBJECT_0 { return Err(BoundaryError::Timeout); }
        self.finished = true; Ok(())
    }
    pub fn wait_success(mut self) -> Result<Option<VerifiedRun>> {
        if !self.resumed { return Err(BoundaryError::Child); }
        let runtime=self.runtime.as_mut().ok_or(BoundaryError::Launch)?;
        let debug_exit=match runtime.run_to_exit(self.deadline){Ok(exit)=>exit,Err(error)=>{runtime.record_refusal(error);return Err(error);}};
        let remaining = self.deadline.saturating_duration_since(Instant::now()).as_millis().min(u32::MAX as u128) as u32;
        if unsafe { WaitForSingleObject(self.process.0, remaining) } != WAIT_OBJECT_0 { self.terminate_owned()?; return Err(BoundaryError::Timeout); }
        self.finished = true;
        if let Some(watchdog)=self.watchdog.take(){let _=watchdog.try_send(());}
        let mut exit = 1;
        if unsafe { GetExitCodeProcess(self.process.0, &mut exit) } == 0 || exit != 0 || debug_exit!=exit { return Err(BoundaryError::Child); }
        if self.role == Role::Verifier {
            return Ok(Some(VerifiedRun { root:self.root.clone(), binding:self.verification_binding.take().ok_or(BoundaryError::Publication)? }));
        }
        Ok(None)
    }
}
impl Drop for Child {
    fn drop(&mut self) {
        if !self.finished {
            // Never continue a stopped unbound image unless termination was
            // accepted or this exact owned process has already signaled exit.
            if !termination_confirmed(unsafe { TerminateJobObject(self.job.0, 125) },self.process.0){failstop();}
            if let Some(runtime)=self.runtime.as_mut(){runtime.drain_terminated();}
            unsafe{WaitForSingleObject(self.process.0,5000);}
        }
        if let Some(watchdog)=self.watchdog.take(){let _=watchdog.try_send(());}
    }
}
fn termination_confirmed(result:i32,process:HANDLE)->bool{
    result!=0 || unsafe{WaitForSingleObject(process,0)}==WAIT_OBJECT_0
}
#[cold]
fn failstop()->!{
    // DebugSetProcessKillOnExit(TRUE), set before every executing child can
    // resume, makes broker exit terminate its debuggee. No debug continuation.
    eprintln!("BOUNDARY_OWNED_TERMINATION_FAILSTOP");
    std::process::abort()
}
fn watchdog(job:HANDLE,deadline:Instant)->Result<std::sync::mpsc::SyncSender<()>>{
    let mut duplicate=ptr::null_mut();
    if unsafe{DuplicateHandle(GetCurrentProcess(),job,GetCurrentProcess(),&mut duplicate,0,0,DUPLICATE_SAME_ACCESS)}==0{return Err(BoundaryError::Limit);}
    let raw=duplicate as usize;
    let (send,receive)=std::sync::mpsc::sync_channel(1);
    let spawned=std::thread::Builder::new().name("rp02-job-wall-bound".into()).spawn(move||{
        let owned=Handle(raw as HANDLE);
        if receive.recv_timeout(deadline.saturating_duration_since(Instant::now())).is_err(){unsafe{TerminateJobObject(owned.0,125);}}
    });
    if spawned.is_err(){unsafe{CloseHandle(duplicate);}return Err(BoundaryError::Limit);}
    Ok(send)
}

struct Attributes { storage: Vec<usize>, list: LPPROC_THREAD_ATTRIBUTE_LIST }
impl Attributes {
    fn new(count: u32) -> Result<Self> {
        let mut bytes = 0;
        unsafe { InitializeProcThreadAttributeList(ptr::null_mut(), count, 0, &mut bytes); }
        if bytes == 0 || bytes > 65536 { return Err(BoundaryError::Launch); }
        let mut storage = vec![0usize; bytes.div_ceil(size_of::<usize>())];
        let list = storage.as_mut_ptr().cast();
        if unsafe { InitializeProcThreadAttributeList(list, count, 0, &mut bytes) } == 0 { return Err(BoundaryError::Launch); }
        Ok(Self { storage, list })
    }
    fn set<T>(&mut self, attribute: u32, value: &mut T) -> Result<()> {
        if unsafe { UpdateProcThreadAttribute(self.list, 0, attribute as usize, (value as *mut T).cast(), size_of::<T>(), ptr::null_mut(), ptr::null()) } == 0 { return Err(BoundaryError::Launch); }
        Ok(())
    }
}
impl Drop for Attributes { fn drop(&mut self) { unsafe { DeleteProcThreadAttributeList(self.list); } } }

fn job(limits: Limits) -> Result<Handle> {
    let job = Handle::checked(unsafe { CreateJobObjectW(ptr::null(), ptr::null()) }).map_err(|_| BoundaryError::Limit)?;
    let mut info: JOBOBJECT_EXTENDED_LIMIT_INFORMATION = unsafe { zeroed() };
    info.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE | JOB_OBJECT_LIMIT_ACTIVE_PROCESS | JOB_OBJECT_LIMIT_PROCESS_MEMORY | JOB_OBJECT_LIMIT_JOB_MEMORY | JOB_OBJECT_LIMIT_PROCESS_TIME | JOB_OBJECT_LIMIT_DIE_ON_UNHANDLED_EXCEPTION;
    info.BasicLimitInformation.ActiveProcessLimit = 1;
    info.BasicLimitInformation.PerProcessUserTimeLimit = i64::from(limits.cpu_seconds) * 10_000_000;
    info.ProcessMemoryLimit = limits.memory_bytes;
    info.JobMemoryLimit = limits.memory_bytes;
    if unsafe { SetInformationJobObject(job.0, JobObjectExtendedLimitInformation, (&info as *const JOBOBJECT_EXTENDED_LIMIT_INFORMATION).cast(), size_of::<JOBOBJECT_EXTENDED_LIMIT_INFORMATION>() as u32) } == 0 { return Err(BoundaryError::Limit); }
    let cpu = JOBOBJECT_CPU_RATE_CONTROL_INFORMATION { ControlFlags: JOB_OBJECT_CPU_RATE_CONTROL_ENABLE | JOB_OBJECT_CPU_RATE_CONTROL_HARD_CAP, Anonymous: JOBOBJECT_CPU_RATE_CONTROL_INFORMATION_0 { CpuRate: limits.cpu_rate } };
    if unsafe { SetInformationJobObject(job.0, JobObjectCpuRateControlInformation, (&cpu as *const JOBOBJECT_CPU_RATE_CONTROL_INFORMATION).cast(), size_of::<JOBOBJECT_CPU_RATE_CONTROL_INFORMATION>() as u32) } == 0 { return Err(BoundaryError::Limit); }
    let ui = JOBOBJECT_BASIC_UI_RESTRICTIONS { UIRestrictionsClass: JOB_OBJECT_UILIMIT_ALL };
    if unsafe { SetInformationJobObject(job.0, JobObjectBasicUIRestrictions, (&ui as *const JOBOBJECT_BASIC_UI_RESTRICTIONS).cast(), size_of::<JOBOBJECT_BASIC_UI_RESTRICTIONS>() as u32) } == 0 { return Err(BoundaryError::Limit); }
    Ok(job)
}

fn token_dword(token: HANDLE, class: TOKEN_INFORMATION_CLASS) -> Result<u32> {
    let data = acl::token_bytes(token, class)?;
    Ok(unsafe { *data.as_ptr().cast::<u32>() })
}
pub(crate) fn validate_token(process: HANDLE, sid: PSID) -> Result<TokenFacts> {
    let mut token = ptr::null_mut();
    if unsafe { OpenProcessToken(process, TOKEN_QUERY, &mut token) } == 0 { return Err(BoundaryError::Token); }
    let token = Handle(token);
    if token_dword(token.0, TokenIsAppContainer)? != 1 || token_dword(token.0, TokenIsLessPrivilegedAppContainer)? != 1 || token_dword(token.0, TokenHasRestrictions)? != 1 || token_dword(token.0, TokenElevation)? != 0 { return Err(BoundaryError::Token); }
    let package = acl::token_bytes(token.0, TokenAppContainerSid)?;
    let actual = unsafe { (*package.as_ptr().cast::<TOKEN_APPCONTAINER_INFORMATION>()).TokenAppContainer };
    if actual.is_null() || unsafe { EqualSid(actual, sid) } == 0 { return Err(BoundaryError::Token); }
    let capabilities = acl::token_bytes(token.0, TokenCapabilities)?;
    if unsafe { (*capabilities.as_ptr().cast::<TOKEN_GROUPS>()).GroupCount } != 0 { return Err(BoundaryError::Token); }
    let integrity = acl::token_bytes(token.0, TokenIntegrityLevel)?;
    let label = unsafe { (*integrity.as_ptr().cast::<TOKEN_MANDATORY_LABEL>()).Label.Sid };
    if label.is_null() { return Err(BoundaryError::Token); }
    let count = unsafe { *GetSidSubAuthorityCount(label) };
    if count == 0 || unsafe { *GetSidSubAuthority(label, u32::from(count - 1)) } > SECURITY_MANDATORY_LOW_RID as u32 { return Err(BoundaryError::Token); }
    evidence::collect(token.0)
}
pub(crate) fn validate_self_consumer() -> Result<()> {
    let name = wide("Kammi.RP02.Synthetic.20261020.v1.consumer")?;
    let mut sid = ptr::null_mut();
    if unsafe { DeriveAppContainerSidFromAppContainerName(name.as_ptr(), &mut sid) } != 0 || sid.is_null() { return Err(BoundaryError::Token); }
    let result = validate_token(unsafe { GetCurrentProcess() }, sid);
    unsafe { FreeSid(sid); } result.map(|_|())
}

/// Windows quoting; argv is never passed through a shell.
fn command_line(exe: &Path, args: &[String]) -> Result<Vec<u16>> {
    fn quote(text: &str, out: &mut String) -> Result<()> {
        if text.contains('\0') || text.len() > 32768 { return Err(BoundaryError::Scope); }
        out.push('"'); let mut slashes = 0;
        for ch in text.chars() {
            if ch == '\\' { slashes += 1; continue; }
            if ch == '"' { out.extend(std::iter::repeat_n('\\', slashes * 2 + 1)); } else { out.extend(std::iter::repeat_n('\\', slashes)); }
            slashes = 0; out.push(ch);
        }
        out.extend(std::iter::repeat_n('\\', slashes * 2)); out.push('"'); Ok(())
    }
    let mut line = String::new(); quote(exe.to_str().ok_or(BoundaryError::Scope)?, &mut line)?;
    for arg in args { line.push(' '); quote(arg, &mut line)?; }
    if line.encode_utf16().count() >= 32766 { return Err(BoundaryError::Scope); } wide(line)
}

pub(crate) fn launch(boundary: &SyntheticBoundary, role: Role, args: &[String], limits: Limits, suspended: bool) -> Result<Child> {
    let limits = limits.validate()?;
    if args.len() > 16 || args.iter().any(|s| s.len() > 32768) { return Err(BoundaryError::Scope); }
    let verification_binding = if role == Role::Verifier {
        let binding = boundary.frozen_binding.as_ref().ok_or(BoundaryError::Publication)?;
        if args != binding.expected_args.as_slice() || boundary.verification_binding()? != *binding { return Err(BoundaryError::Publication); }
        Some(binding.clone())
    } else { None };
    let exe = boundary.root.join("bin").join(format!("{}.exe", role.name()));
    let _exe_pin = acl::pin_exact(&exe, false)?;
    let runtime_binding=runtime::executable_binding(&exe)?;
    let runtime_allowlist=runtime::read_allowlist(&boundary.root.join("runtime-allowlist.json"))?;
    let exe_wide = wide(&exe)?; let mut command = command_line(&exe, args)?;
    let cwd = boundary.root.join("work").join(role.name()); let cwd_wide = wide(&cwd)?;
    // Explicit, tiny environment. In particular: no PATH, tokens, proxies,
    // developer settings, user home, inherited variables or source locations.
    let mut windows = vec![0u16; 32768];
    let n = unsafe { GetWindowsDirectoryW(windows.as_mut_ptr(), windows.len() as u32) } as usize;
    if n == 0 || n >= windows.len() { return Err(BoundaryError::Launch); }
    let system_root = String::from_utf16(&windows[..n]).map_err(|_| BoundaryError::Launch)?;
    let environment = format!("LOCALAPPDATA={}\0SystemRoot={}\0TEMP={}\0TMP={}\0WINDIR={}\0\0", cwd.display(), system_root, cwd.display(), cwd.display(), system_root);
    let environment: Vec<u16> = environment.encode_utf16().collect();
    let mut capabilities = SECURITY_CAPABILITIES { AppContainerSid: boundary.profiles[role.index()].sid, Capabilities: ptr::null_mut(), CapabilityCount: 0, Reserved: 0 };
    let mut opt_out = PROCESS_CREATION_ALL_APPLICATION_PACKAGES_OPT_OUT;
    let mut child_policy = PROCESS_CREATION_CHILD_PROCESS_RESTRICTED;
    let mut attributes = Attributes::new(3)?;
    attributes.set(PROC_THREAD_ATTRIBUTE_SECURITY_CAPABILITIES, &mut capabilities)?;
    attributes.set(PROC_THREAD_ATTRIBUTE_ALL_APPLICATION_PACKAGES_POLICY, &mut opt_out)?;
    attributes.set(PROC_THREAD_ATTRIBUTE_CHILD_PROCESS_POLICY, &mut child_policy)?;
    let process_sd = acl::Descriptor::new(&boundary.admin, &[], false)?;
    let process_sa = process_sd.attributes();
    let job = job(limits)?;
    let mut startup: STARTUPINFOEXW = unsafe { zeroed() };
    startup.StartupInfo.cb = size_of::<STARTUPINFOEXW>() as u32;
    startup.lpAttributeList = attributes.list;
    let mut info: PROCESS_INFORMATION = unsafe { zeroed() };
    // CREATE_SUSPENDED closes the assignment/validation race. No inherited
    // handles, console, parent-process spoofing, or unrestricted fallback.
    let debug=if suspended{0}else{DEBUG_ONLY_THIS_PROCESS};
    if unsafe { CreateProcessW(exe_wide.as_ptr(), command.as_mut_ptr(), &process_sa, &process_sa, 0, EXTENDED_STARTUPINFO_PRESENT | CREATE_SUSPENDED | CREATE_UNICODE_ENVIRONMENT | CREATE_NO_WINDOW|debug, environment.as_ptr().cast::<c_void>(), cwd_wide.as_ptr(), &startup.StartupInfo, &mut info) } == 0 { return Err(BoundaryError::Launch); }
    let runtime=(!suspended).then(||runtime::RuntimeAudit::new(&boundary.root,info.dwProcessId,runtime_allowlist,runtime_binding));
    let mut child = Child { process: Handle(info.hProcess), thread: Handle(info.hThread), job, role, root: boundary.root.clone(), pid: info.dwProcessId, deadline:Instant::now()+Duration::from_millis(u64::from(limits.wall_ms)), resumed: false, finished: false, verification_binding, facts:None,watchdog:None,runtime,never_resumed_target:suspended };
    // This call requires an established debug connection and affects this
    // broker thread's current/future debuggees. The API default is also TRUE.
    if !suspended && unsafe{DebugSetProcessKillOnExit(1)}==0{
        if !termination_confirmed(unsafe{TerminateProcess(child.process.0,125)},child.process.0){failstop();}
        if let Some(runtime)=child.runtime.as_mut(){runtime.drain_terminated();}
        unsafe{WaitForSingleObject(child.process.0,5000);}child.finished=true;
        return Err(BoundaryError::Launch);
    }
    if unsafe { AssignProcessToJobObject(child.job.0, child.process.0) } == 0 {
        if !termination_confirmed(unsafe { TerminateProcess(child.process.0, 125) },child.process.0){failstop();}
        if let Some(runtime)=child.runtime.as_mut(){runtime.drain_terminated();}
        unsafe{WaitForSingleObject(child.process.0,5000);} child.finished = true; return Err(BoundaryError::Limit);
    }
    child.facts=Some(validate_token(child.process.0, capabilities.AppContainerSid)?);
    child.watchdog=Some(watchdog(child.job.0,child.deadline)?);
    if !suspended { child.resume()?; }
    Ok(child)
}
