//! OS-level process resource containment (Windows Job Object).

pub const DEFAULT_JOB_MEMORY_LIMIT_BYTES: usize = 256 * 1024 * 1024;

#[cfg(windows)]
mod imp {
    use std::ffi::c_void;
    use std::mem::size_of;
    use std::ptr::null_mut;

    type Handle = *mut c_void;

    const JOB_OBJECT_EXTENDED_LIMIT_INFORMATION_CLASS: i32 = 9;
    const JOB_OBJECT_LIMIT_ACTIVE_PROCESS: u32 = 0x0000_0008;
    const JOB_OBJECT_LIMIT_JOB_MEMORY: u32 = 0x0000_0200;
    const JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE: u32 = 0x0000_2000;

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
    struct JobObjectExtendedLimitInformation {
        basic_limit_information: JobObjectBasicLimitInformation,
        io_info: IoCounters,
        process_memory_limit: usize,
        job_memory_limit: usize,
        peak_process_memory_used: usize,
        peak_job_memory_used: usize,
    }

    #[link(name = "kernel32")]
    extern "system" {
        fn CreateJobObjectW(lp_job_attributes: *mut c_void, lp_name: *const u16) -> Handle;
        fn SetInformationJobObject(
            h_job: Handle,
            job_object_information_class: i32,
            lp_job_object_information: *const c_void,
            cb_job_object_information_length: u32,
        ) -> i32;
        fn AssignProcessToJobObject(h_job: Handle, h_process: Handle) -> i32;
        fn GetCurrentProcess() -> Handle;
        fn IsProcessInJob(h_process: Handle, h_job: Handle, result: *mut i32) -> i32;
        fn CloseHandle(h_object: Handle) -> i32;
    }

    pub struct JobGuard {
        _handle: Handle,
    }

    // Handle is intentionally kept open for the process lifetime so
    // JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE does not terminate the process
    // during Rust runtime teardown; the OS closes it automatically on exit.
    unsafe impl Send for JobGuard {}
    unsafe impl Sync for JobGuard {}

    pub fn bind_current_process_to_job(
        max_memory_bytes: usize,
        max_active_processes: u32,
    ) -> Result<JobGuard, String> {
        // SAFETY: Win32 kernel32 FFI with validated repr(C) struct layout and checked return codes.
        unsafe {
            let job = CreateJobObjectW(null_mut(), std::ptr::null());
            if job.is_null() {
                return Err(format!(
                    "CreateJobObjectW failed: {}",
                    std::io::Error::last_os_error()
                ));
            }

            let mut info = JobObjectExtendedLimitInformation::default();
            info.basic_limit_information.limit_flags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
                | JOB_OBJECT_LIMIT_ACTIVE_PROCESS
                | JOB_OBJECT_LIMIT_JOB_MEMORY;
            info.basic_limit_information.active_process_limit = max_active_processes.max(1);
            info.job_memory_limit = max_memory_bytes;

            let ok = SetInformationJobObject(
                job,
                JOB_OBJECT_EXTENDED_LIMIT_INFORMATION_CLASS,
                (&raw const info).cast::<c_void>(),
                size_of::<JobObjectExtendedLimitInformation>() as u32,
            );
            if ok == 0 {
                let err = std::io::Error::last_os_error();
                let _ = CloseHandle(job);
                return Err(format!("SetInformationJobObject failed: {err}"));
            }

            let assigned = AssignProcessToJobObject(job, GetCurrentProcess());
            if assigned == 0 {
                let err = std::io::Error::last_os_error();
                let _ = CloseHandle(job);
                return Err(format!("AssignProcessToJobObject failed: {err}"));
            }

            Ok(JobGuard { _handle: job })
        }
    }

    pub fn current_process_in_job() -> Result<bool, String> {
        unsafe {
            let mut in_job: i32 = 0;
            let ok = IsProcessInJob(GetCurrentProcess(), null_mut(), &raw mut in_job);
            if ok == 0 {
                return Err(format!(
                    "IsProcessInJob failed: {}",
                    std::io::Error::last_os_error()
                ));
            }
            Ok(in_job != 0)
        }
    }
}

#[cfg(not(windows))]
mod imp {
    pub struct JobGuard;

    pub fn bind_current_process_to_job(
        _max_memory_bytes: usize,
        _max_active_processes: u32,
    ) -> Result<JobGuard, String> {
        Ok(JobGuard)
    }

    pub fn current_process_in_job() -> Result<bool, String> {
        Ok(false)
    }
}

pub use imp::{bind_current_process_to_job, current_process_in_job, JobGuard};
