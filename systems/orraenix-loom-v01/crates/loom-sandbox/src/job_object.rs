use std::ffi::c_void;
use std::fs::File;
use std::io;
use std::os::windows::ffi::OsStrExt;
use std::os::windows::io::{FromRawHandle, RawHandle};
use std::path::Path;

const JOB_OBJECT_BASIC_UI_RESTRICTIONS_CLASS: i32 = 4;
const JOB_OBJECT_EXTENDED_LIMIT_INFORMATION_CLASS: i32 = 9;

const JOB_OBJECT_LIMIT_PROCESS_TIME: u32 = 0x00000002;
const JOB_OBJECT_LIMIT_ACTIVE_PROCESS: u32 = 0x00000008;
const JOB_OBJECT_LIMIT_PROCESS_MEMORY: u32 = 0x00000100;
const JOB_OBJECT_LIMIT_DIE_ON_UNHANDLED_EXCEPTION: u32 = 0x00000400;
const JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE: u32 = 0x00002000;

const UI_RESTRICT_ALL: u32 = 0x000000FF; // HANDLES | READCLIPBOARD | WRITECLIPBOARD | SYSTEMPARAMETERS | DISPLAYSETTINGS | GLOBALATOMS | DESKTOP | EXITWINDOWS

const TOKEN_ASSIGN_PRIMARY: u32 = 0x0001;
const TOKEN_DUPLICATE: u32 = 0x0002;
const TOKEN_QUERY: u32 = 0x0008;
const DISABLE_MAX_PRIVILEGE: u32 = 0x0001;

const STARTF_USESTDHANDLES: u32 = 0x00000100;
const CREATE_SUSPENDED: u32 = 0x00000004;
const CREATE_NO_WINDOW: u32 = 0x08000000;
const CREATE_UNICODE_ENVIRONMENT: u32 = 0x00000400;
const HANDLE_FLAG_INHERIT: u32 = 0x00000001;
const STILL_ACTIVE: u32 = 259;

#[repr(C)]
#[derive(Default)]
struct JobObjectBasicLimitInformation {
    per_process_user_time_limit: i64,
    per_job_user_time_limit: i64,
    limit_flags: u32,
    minimum_working_set_size: usize,
    maximum_working_set_size: usize,
    active_process_limit: u32,
    affinity: usize,
    priority_class: u32,
    scheduling_class: u32,
}

#[repr(C)]
#[derive(Default)]
struct IoCounters {
    read_operation_count: u64,
    write_operation_count: u64,
    other_operation_count: u64,
    read_transfer_count: u64,
    write_transfer_count: u64,
    other_transfer_count: u64,
}

#[repr(C)]
#[derive(Default)]
struct JobObjectExtendedLimitInformation {
    basic_limit_information: JobObjectBasicLimitInformation,
    io_info: IoCounters,
    process_memory_limit: usize,
    job_memory_limit: usize,
    peak_process_memory_used: usize,
    peak_job_memory_used: usize,
}

#[repr(C)]
struct JobObjectBasicUiRestrictions {
    ui_restrictions_class: u32,
}

#[repr(C)]
struct StartupInfoW {
    cb: u32,
    lp_reserved: *mut u16,
    lp_desktop: *mut u16,
    lp_title: *mut u16,
    dw_x: u32,
    dw_y: u32,
    dw_x_size: u32,
    dw_y_size: u32,
    dw_x_count_chars: u32,
    dw_y_count_chars: u32,
    dw_fill_attribute: u32,
    dw_flags: u32,
    w_show_window: u16,
    cb_reserved2: u16,
    lp_reserved2: *mut u8,
    h_std_input: *mut c_void,
    h_std_output: *mut c_void,
    h_std_error: *mut c_void,
}

#[repr(C)]
#[derive(Default)]
struct ProcessInformation {
    h_process: *mut c_void,
    h_thread: *mut c_void,
    dw_process_id: u32,
    dw_thread_id: u32,
}

#[repr(C)]
struct SecurityAttributes {
    n_length: u32,
    lp_security_descriptor: *mut c_void,
    b_inherit_handle: i32,
}

#[link(name = "kernel32")]
unsafe extern "system" {
    fn CreateJobObjectW(lp_job_attributes: *const c_void, lp_name: *const u16) -> *mut c_void;
    fn SetInformationJobObject(
        h_job: *mut c_void,
        job_object_information_class: i32,
        lp_job_object_information: *const c_void,
        cb_job_object_information_length: u32,
    ) -> i32;
    fn AssignProcessToJobObject(h_job: *mut c_void, h_process: *mut c_void) -> i32;
    fn TerminateJobObject(h_job: *mut c_void, u_exit_code: u32) -> i32;
    fn CloseHandle(h_object: *mut c_void) -> i32;
    fn GetCurrentProcess() -> *mut c_void;
    fn CreatePipe(
        h_read_pipe: *mut *mut c_void,
        h_write_pipe: *mut *mut c_void,
        lp_pipe_attributes: *const SecurityAttributes,
        n_size: u32,
    ) -> i32;
    fn SetHandleInformation(h_object: *mut c_void, dw_mask: u32, dw_flags: u32) -> i32;
    fn ResumeThread(h_thread: *mut c_void) -> u32;
    fn GetExitCodeProcess(h_process: *mut c_void, lp_exit_code: *mut u32) -> i32;
    fn WaitForSingleObject(h_handle: *mut c_void, dw_milliseconds: u32) -> u32;
}

#[link(name = "advapi32")]
unsafe extern "system" {
    fn OpenProcessToken(
        process_handle: *mut c_void,
        desired_access: u32,
        token_handle: *mut *mut c_void,
    ) -> i32;
    fn CreateRestrictedToken(
        existing_token_handle: *mut c_void,
        flags: u32,
        disable_sid_count: u32,
        sids_to_disable: *const c_void,
        delete_privilege_count: u32,
        privileges_to_delete: *const c_void,
        restricted_sid_count: u32,
        sids_to_restrict: *const c_void,
        new_token_handle: *mut *mut c_void,
    ) -> i32;
    fn CreateProcessAsUserW(
        h_token: *mut c_void,
        lp_application_name: *const u16,
        lp_command_line: *mut u16,
        lp_process_attributes: *const c_void,
        lp_thread_attributes: *const c_void,
        b_inherit_handles: i32,
        dw_creation_flags: u32,
        lp_environment: *const c_void,
        lp_current_directory: *const u16,
        lp_startup_info: *const StartupInfoW,
        lp_process_information: *mut ProcessInformation,
    ) -> i32;
}

/// Hardened Win32 Job Object:
/// - `KILL_ON_JOB_CLOSE` + `DIE_ON_UNHANDLED_EXCEPTION`
/// - `ACTIVE_PROCESS_LIMIT = 1` (blocks spawning any child processes)
/// - `PROCESS_MEMORY_LIMIT` (OS commit cap)
/// - `PROCESS_TIME` (kernel CPU user-time limit)
/// - `BasicUIRestrictions` (`UI_RESTRICT_ALL`: blocks clipboard/desktop/window handles/display/exit)
pub struct Win32JobGuard {
    handle: *mut c_void,
}

unsafe impl Send for Win32JobGuard {}
unsafe impl Sync for Win32JobGuard {}

impl Win32JobGuard {
    pub fn new(process_memory_limit_bytes: usize, cpu_user_time_ms: u64) -> io::Result<Self> {
        unsafe {
            let handle = CreateJobObjectW(std::ptr::null(), std::ptr::null());
            if handle.is_null() {
                return Err(io::Error::last_os_error());
            }

            let mut info = JobObjectExtendedLimitInformation::default();
            info.basic_limit_information.limit_flags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
                | JOB_OBJECT_LIMIT_ACTIVE_PROCESS
                | JOB_OBJECT_LIMIT_PROCESS_MEMORY
                | JOB_OBJECT_LIMIT_DIE_ON_UNHANDLED_EXCEPTION
                | JOB_OBJECT_LIMIT_PROCESS_TIME;
            info.basic_limit_information.active_process_limit = 1;
            // Windows expects 100-nanosecond intervals
            info.basic_limit_information.per_process_user_time_limit =
                (cpu_user_time_ms.max(500) as i64) * 10_000;
            info.process_memory_limit = process_memory_limit_bytes;

            if SetInformationJobObject(
                handle,
                JOB_OBJECT_EXTENDED_LIMIT_INFORMATION_CLASS,
                (&raw const info).cast::<c_void>(),
                std::mem::size_of::<JobObjectExtendedLimitInformation>() as u32,
            ) == 0
            {
                let err = io::Error::last_os_error();
                CloseHandle(handle);
                return Err(err);
            }

            let ui = JobObjectBasicUiRestrictions {
                ui_restrictions_class: UI_RESTRICT_ALL,
            };
            if SetInformationJobObject(
                handle,
                JOB_OBJECT_BASIC_UI_RESTRICTIONS_CLASS,
                (&raw const ui).cast::<c_void>(),
                std::mem::size_of::<JobObjectBasicUiRestrictions>() as u32,
            ) == 0
            {
                let err = io::Error::last_os_error();
                CloseHandle(handle);
                return Err(err);
            }

            Ok(Self { handle })
        }
    }

    pub fn new_for_native_child() -> io::Result<Self> {
        unsafe {
            let handle = CreateJobObjectW(std::ptr::null(), std::ptr::null());
            if handle.is_null() {
                return Err(io::Error::last_os_error());
            }
            let mut info = JobObjectExtendedLimitInformation::default();
            info.basic_limit_information.limit_flags =
                JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE | JOB_OBJECT_LIMIT_DIE_ON_UNHANDLED_EXCEPTION;
            if SetInformationJobObject(
                handle,
                JOB_OBJECT_EXTENDED_LIMIT_INFORMATION_CLASS,
                (&raw const info).cast::<c_void>(),
                std::mem::size_of::<JobObjectExtendedLimitInformation>() as u32,
            ) == 0
            {
                let err = io::Error::last_os_error();
                CloseHandle(handle);
                return Err(err);
            }
            Ok(Self { handle })
        }
    }

    pub fn assign_raw(&self, process_handle: RawHandle) -> io::Result<()> {
        unsafe {
            if AssignProcessToJobObject(self.handle, process_handle) == 0 {
                return Err(io::Error::last_os_error());
            }
            Ok(())
        }
    }

    pub fn raw_handle(&self) -> *mut c_void {
        self.handle
    }

    pub fn terminate(&self, exit_code: u32) {
        unsafe {
            TerminateJobObject(self.handle, exit_code);
        }
    }
}

impl Drop for Win32JobGuard {
    fn drop(&mut self) {
        unsafe {
            if !self.handle.is_null() {
                TerminateJobObject(self.handle, 1);
                CloseHandle(self.handle);
                self.handle = std::ptr::null_mut();
            }
        }
    }
}

/// Asynchronous cancellation handle holding a raw job object handle so any thread can terminate a looping worker cleanly.
#[derive(Clone)]
pub struct JobCancelHandle {
    job_handle: usize,
}

impl JobCancelHandle {
    pub fn from_guard(guard: &Win32JobGuard) -> Self {
        Self {
            job_handle: guard.raw_handle() as usize,
        }
    }

    pub fn terminate_now(&self) {
        if self.job_handle != 0 {
            unsafe {
                TerminateJobObject(self.job_handle as *mut c_void, 9);
            }
        }
    }
}

/// Execution-owned hooks installed ONLY while this exact run_token is actively executing.
#[derive(Default)]
pub struct ActiveRunHooks {
    pub owner_token: u64,
    pub v8_job: Option<JobCancelHandle>,
    pub native_job: Option<JobCancelHandle>,
}

/// Per-execution cancellation token with strict ownership semantics:
/// Cancelling queued job B sets B's flag and NEVER terminates active job A's worker!
#[derive(Clone)]
pub struct RunCancellation {
    pub run_token: u64,
    pub flag: std::sync::Arc<std::sync::atomic::AtomicBool>,
    pub hooks: std::sync::Arc<std::sync::Mutex<ActiveRunHooks>>,
}

impl RunCancellation {
    pub fn new(run_token: u64) -> Self {
        Self {
            run_token,
            flag: std::sync::Arc::new(std::sync::atomic::AtomicBool::new(false)),
            hooks: std::sync::Arc::new(std::sync::Mutex::new(ActiveRunHooks {
                owner_token: run_token,
                v8_job: None,
                native_job: None,
            })),
        }
    }

    pub fn from_atomic(run_token: u64, flag: std::sync::Arc<std::sync::atomic::AtomicBool>) -> Self {
        Self {
            run_token,
            flag,
            hooks: std::sync::Arc::new(std::sync::Mutex::new(ActiveRunHooks {
                owner_token: run_token,
                v8_job: None,
                native_job: None,
            })),
        }
    }

    pub fn is_cancelled(&self) -> bool {
        self.flag.load(std::sync::atomic::Ordering::Acquire)
    }

    /// Install V8 job handle ONLY if this exact run_token has not yet been cancelled.
    /// Returns `false` if already cancelled (caller must immediately terminate its newly spawned job!).
    pub fn install_v8_job(&self, handle: JobCancelHandle) -> bool {
        if let Ok(mut guard) = self.hooks.lock() {
            if self.is_cancelled() || guard.owner_token != self.run_token {
                return false;
            }
            guard.v8_job = Some(handle);
            true
        } else {
            false
        }
    }

    pub fn clear_v8_job(&self) {
        if let Ok(mut guard) = self.hooks.lock() {
            if guard.owner_token == self.run_token {
                guard.v8_job = None;
            }
        }
    }

    /// Install native worker job handle ONLY if this exact run_token has not yet been cancelled.
    pub fn install_native_job(&self, handle: JobCancelHandle) -> bool {
        if let Ok(mut guard) = self.hooks.lock() {
            if self.is_cancelled() || guard.owner_token != self.run_token {
                return false;
            }
            guard.native_job = Some(handle);
            true
        } else {
            false
        }
    }

    pub fn clear_native_job(&self) {
        if let Ok(mut guard) = self.hooks.lock() {
            if guard.owner_token == self.run_token {
                guard.native_job = None;
            }
        }
    }

    /// Trigger cancellation strictly for THIS execution's active jobs (zero effect on any sibling run).
    pub fn trigger(&self) {
        self.flag.store(true, std::sync::atomic::Ordering::Release);
        if let Ok(guard) = self.hooks.lock() {
            if guard.owner_token == self.run_token {
                if let Some(ref h) = guard.v8_job {
                    h.terminate_now();
                }
                if let Some(ref h) = guard.native_job {
                    h.terminate_now();
                }
            }
        }
    }
}

pub struct ConfinedProcess {
    h_process: *mut c_void,
    pub stdin: Option<File>,
    pub stdout: Option<File>,
    pub stderr: Option<File>,
    pub job: Win32JobGuard,
    pub restricted_token_applied: bool,
}

unsafe impl Send for ConfinedProcess {}

impl ConfinedProcess {
    pub fn try_wait_code(&self) -> Option<u32> {
        unsafe {
            let mut code: u32 = STILL_ACTIVE;
            if GetExitCodeProcess(self.h_process, &mut code) != 0 && code != STILL_ACTIVE {
                Some(code)
            } else {
                None
            }
        }
    }

    pub fn kill_and_wait(&mut self) {
        self.job.terminate(9);
        unsafe {
            if !self.h_process.is_null() {
                WaitForSingleObject(self.h_process, 2000);
            }
        }
    }
}

impl Drop for ConfinedProcess {
    fn drop(&mut self) {
        self.kill_and_wait();
        unsafe {
            if !self.h_process.is_null() {
                CloseHandle(self.h_process);
                self.h_process = std::ptr::null_mut();
            }
        }
    }
}

fn quote_win32_arg(arg: &str) -> String {
    if !arg.is_empty() && !arg.contains([' ', '\t', '"']) {
        return arg.to_string();
    }
    let mut out = String::from("\"");
    let mut backslashes = 0usize;
    for ch in arg.chars() {
        match ch {
            '\\' => backslashes += 1,
            '"' => {
                out.push_str(&"\\".repeat(backslashes * 2 + 1));
                out.push('"');
                backslashes = 0;
            }
            _ => {
                if backslashes > 0 {
                    out.push_str(&"\\".repeat(backslashes));
                    backslashes = 0;
                }
                out.push(ch);
            }
        }
    }
    if backslashes > 0 {
        out.push_str(&"\\".repeat(backslashes * 2));
    }
    out.push('"');
    out
}

fn to_wide_null(s: &str) -> Vec<u16> {
    std::ffi::OsStr::new(s)
        .encode_wide()
        .chain(std::iter::once(0))
        .collect()
}

fn build_minimal_env_block() -> Vec<u16> {
    let mut block = Vec::new();
    for var in ["SYSTEMDRIVE", "SystemRoot"] {
        if let Ok(val) = std::env::var(var) {
            let entry = format!("{var}={val}");
            block.extend(entry.encode_utf16());
            block.push(0);
        }
    }
    block.push(0);
    block
}

/// Spawn an executable suspended, under a Win32 `CreateRestrictedToken(..., DISABLE_MAX_PRIVILEGE)`
/// minimal environment, assigned BEFORE first instruction to a hardened `Win32JobGuard`, then resumed.
pub fn spawn_confined_process(
    exe: &Path,
    args: &[String],
    memory_limit_bytes: usize,
    cpu_user_time_ms: u64,
) -> io::Result<ConfinedProcess> {
    let job = Win32JobGuard::new(memory_limit_bytes, cpu_user_time_ms)?;

    unsafe {
        let mut h_cur_token: *mut c_void = std::ptr::null_mut();
        if OpenProcessToken(
            GetCurrentProcess(),
            TOKEN_DUPLICATE | TOKEN_QUERY | TOKEN_ASSIGN_PRIMARY,
            &mut h_cur_token,
        ) == 0
        {
            return Err(io::Error::last_os_error());
        }

        let mut h_restricted: *mut c_void = std::ptr::null_mut();
        if CreateRestrictedToken(
            h_cur_token,
            DISABLE_MAX_PRIVILEGE,
            0,
            std::ptr::null(),
            0,
            std::ptr::null(),
            0,
            std::ptr::null(),
            &mut h_restricted,
        ) == 0
        {
            let err = io::Error::last_os_error();
            CloseHandle(h_cur_token);
            return Err(err);
        }
        CloseHandle(h_cur_token);

        let sa = SecurityAttributes {
            n_length: std::mem::size_of::<SecurityAttributes>() as u32,
            lp_security_descriptor: std::ptr::null_mut(),
            b_inherit_handle: 1,
        };

        let (mut in_r, mut in_w) = (std::ptr::null_mut(), std::ptr::null_mut());
        let (mut out_r, mut out_w) = (std::ptr::null_mut(), std::ptr::null_mut());
        let (mut err_r, mut err_w) = (std::ptr::null_mut(), std::ptr::null_mut());

        if CreatePipe(&mut in_r, &mut in_w, &sa, 0) == 0
            || CreatePipe(&mut out_r, &mut out_w, &sa, 0) == 0
            || CreatePipe(&mut err_r, &mut err_w, &sa, 0) == 0
        {
            let err = io::Error::last_os_error();
            CloseHandle(h_restricted);
            return Err(err);
        }

        SetHandleInformation(in_w, HANDLE_FLAG_INHERIT, 0);
        SetHandleInformation(out_r, HANDLE_FLAG_INHERIT, 0);
        SetHandleInformation(err_r, HANDLE_FLAG_INHERIT, 0);

        let mut cmdline = quote_win32_arg(&exe.to_string_lossy());
        for a in args {
            cmdline.push(' ');
            cmdline.push_str(&quote_win32_arg(a));
        }
        let app_w = to_wide_null(&exe.to_string_lossy());
        let mut cmd_w = to_wide_null(&cmdline);
        let env_block = build_minimal_env_block();

        let si = StartupInfoW {
            cb: std::mem::size_of::<StartupInfoW>() as u32,
            lp_reserved: std::ptr::null_mut(),
            lp_desktop: std::ptr::null_mut(),
            lp_title: std::ptr::null_mut(),
            dw_x: 0,
            dw_y: 0,
            dw_x_size: 0,
            dw_y_size: 0,
            dw_x_count_chars: 0,
            dw_y_count_chars: 0,
            dw_fill_attribute: 0,
            dw_flags: STARTF_USESTDHANDLES,
            w_show_window: 0,
            cb_reserved2: 0,
            lp_reserved2: std::ptr::null_mut(),
            h_std_input: in_r,
            h_std_output: out_w,
            h_std_error: err_w,
        };
        let mut pi = ProcessInformation::default();

        let created = CreateProcessAsUserW(
            h_restricted,
            app_w.as_ptr(),
            cmd_w.as_mut_ptr(),
            std::ptr::null(),
            std::ptr::null(),
            1,
            CREATE_SUSPENDED | CREATE_NO_WINDOW | CREATE_UNICODE_ENVIRONMENT,
            env_block.as_ptr().cast::<c_void>(),
            std::ptr::null(),
            &si,
            &mut pi,
        );
        CloseHandle(h_restricted);
        CloseHandle(in_r);
        CloseHandle(out_w);
        CloseHandle(err_w);

        if created == 0 {
            let err = io::Error::last_os_error();
            CloseHandle(in_w);
            CloseHandle(out_r);
            CloseHandle(err_r);
            return Err(err);
        }

        // Bind to hardened Win32 Job Object BEFORE resuming a single thread instruction!
        if let Err(err) = job.assign_raw(pi.h_process) {
            CloseHandle(pi.h_thread);
            CloseHandle(pi.h_process);
            CloseHandle(in_w);
            CloseHandle(out_r);
            CloseHandle(err_r);
            return Err(err);
        }

        ResumeThread(pi.h_thread);
        CloseHandle(pi.h_thread);

        let f_in = File::from_raw_handle(in_w);
        let f_out = File::from_raw_handle(out_r);
        let f_err = File::from_raw_handle(err_r);

        Ok(ConfinedProcess {
            h_process: pi.h_process,
            stdin: Some(f_in),
            stdout: Some(f_out),
            stderr: Some(f_err),
            job,
            restricted_token_applied: true,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::{spawn_confined_process, Win32JobGuard};
    use std::io::Read;
    use std::path::Path;

    #[test]
    fn win32_job_object_initializes_and_terminates_cleanly() {
        let job = Win32JobGuard::new(96 * 1024 * 1024, 5000).expect("CreateJobObjectW");
        job.terminate(0);
    }

    #[test]
    fn confined_restricted_token_process_runs_node_cleanly() {
        let mut proc = spawn_confined_process(
            Path::new(r"C:\Program Files\nodejs\node.exe"),
            &["--version".to_string()],
            96 * 1024 * 1024,
            5000,
        )
        .expect("spawn_confined_process with DISABLE_MAX_PRIVILEGE");
        assert!(proc.restricted_token_applied);
        drop(proc.stdin.take());
        let mut out = String::new();
        proc.stdout.take().unwrap().read_to_string(&mut out).unwrap();
        assert!(out.trim().starts_with("v24."));
    }
}
