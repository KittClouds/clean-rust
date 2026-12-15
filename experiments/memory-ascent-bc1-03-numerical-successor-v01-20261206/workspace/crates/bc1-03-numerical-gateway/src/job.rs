//! Fail-closed Windows Job-object memory ceiling for the successor gateway.
//!
//! The gateway places its own process in a Job object whose job-wide committed
//! memory limit is the historical 256 MiB ceiling, then proves the ceiling is in
//! force before any store is opened or any frame is read. Every step must read
//! back as configured; any failure stops startup.

use std::fmt;

/// Historical Job ceiling for the gateway process: 256 MiB of job-wide committed memory.
pub const JOB_MEMORY_LIMIT_BYTES: usize = 256 * 1024 * 1024;

#[cfg(windows)]
const SMALL_PROBE_BYTES: usize = 1024 * 1024;
#[cfg(windows)]
const OVER_LIMIT_MARGIN_BYTES: usize = 64 * 1024 * 1024;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct JobError(String);

impl JobError {
    fn new(message: impl Into<String>) -> Self {
        Self(message.into())
    }
}

impl fmt::Display for JobError {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        formatter.write_str(&self.0)
    }
}

impl std::error::Error for JobError {}

/// Evidence that the ceiling was read back and that its behaviour was probed.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct JobReceipt {
    pub limit_bytes: usize,
    pub process_in_job: bool,
    pub limit_read_back_bytes: usize,
    pub small_commit_bytes: usize,
    pub small_commit_succeeded: bool,
    pub over_limit_commit_bytes: usize,
    pub over_limit_commit_refused: bool,
    pub over_limit_win32_error: u32,
}

#[cfg(windows)]
mod platform {
    use std::{
        ffi::c_void,
        mem::{size_of, zeroed},
        ptr::null,
    };

    use windows_sys::{
        Win32::{
            Foundation::{CloseHandle, GetLastError, HANDLE},
            System::{
                JobObjects::{
                    AssignProcessToJobObject, CreateJobObjectW, IsProcessInJob,
                    JOB_OBJECT_LIMIT_JOB_MEMORY, JOBOBJECT_EXTENDED_LIMIT_INFORMATION,
                    JobObjectExtendedLimitInformation, QueryInformationJobObject,
                    SetInformationJobObject,
                },
                Memory::{
                    MEM_COMMIT, MEM_RELEASE, MEM_RESERVE, PAGE_READWRITE, VirtualAlloc, VirtualFree,
                },
                Threading::GetCurrentProcess,
            },
        },
        core::BOOL,
    };

    use super::{
        JOB_MEMORY_LIMIT_BYTES, JobError, JobReceipt, OVER_LIMIT_MARGIN_BYTES, SMALL_PROBE_BYTES,
    };

    /// Owns the job handle for the life of the process.
    pub struct JobGuard(HANDLE);

    impl Drop for JobGuard {
        fn drop(&mut self) {
            // SAFETY: the handle came from CreateJobObjectW and is closed only here.
            unsafe {
                CloseHandle(self.0);
            }
        }
    }

    fn win32_error(step: &str) -> JobError {
        // SAFETY: GetLastError reads thread-local state and has no preconditions.
        let code = unsafe { GetLastError() };
        JobError::new(format!("{step} failed with Win32 error {code}"))
    }

    pub fn enforce(limit: usize) -> Result<(JobGuard, JobReceipt), JobError> {
        if limit != JOB_MEMORY_LIMIT_BYTES {
            return Err(JobError::new("unexpected job memory limit"));
        }
        // SAFETY: each pointer passed to the Win32 calls below points to a live local
        // of the matching type for the duration of that call; the job handle is owned
        // by the returned guard and is never used after it is dropped.
        unsafe {
            let job = CreateJobObjectW(null(), null());
            if job.is_null() {
                return Err(win32_error("CreateJobObjectW"));
            }
            let guard = JobGuard(job);

            let mut limits: JOBOBJECT_EXTENDED_LIMIT_INFORMATION = zeroed();
            limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_JOB_MEMORY;
            limits.JobMemoryLimit = limit;
            let information_length = size_of::<JOBOBJECT_EXTENDED_LIMIT_INFORMATION>() as u32;
            if SetInformationJobObject(
                job,
                JobObjectExtendedLimitInformation,
                (&limits as *const JOBOBJECT_EXTENDED_LIMIT_INFORMATION).cast::<c_void>(),
                information_length,
            ) == 0
            {
                return Err(win32_error("SetInformationJobObject"));
            }

            let process = GetCurrentProcess();
            if AssignProcessToJobObject(job, process) == 0 {
                return Err(win32_error("AssignProcessToJobObject"));
            }
            let mut in_job: BOOL = 0;
            if IsProcessInJob(process, job, &mut in_job) == 0 {
                return Err(win32_error("IsProcessInJob"));
            }
            if in_job == 0 {
                return Err(JobError::new(
                    "process is not a member of the job after assignment",
                ));
            }

            let mut read_back: JOBOBJECT_EXTENDED_LIMIT_INFORMATION = zeroed();
            let mut returned: u32 = 0;
            if QueryInformationJobObject(
                job,
                JobObjectExtendedLimitInformation,
                (&mut read_back as *mut JOBOBJECT_EXTENDED_LIMIT_INFORMATION).cast::<c_void>(),
                information_length,
                &mut returned,
            ) == 0
            {
                return Err(win32_error("QueryInformationJobObject"));
            }
            if read_back.BasicLimitInformation.LimitFlags & JOB_OBJECT_LIMIT_JOB_MEMORY == 0
                || read_back.JobMemoryLimit != limit
            {
                return Err(JobError::new(
                    "job memory limit did not read back as configured",
                ));
            }

            // Positive control: a small commit inside the ceiling must succeed.
            let small = VirtualAlloc(
                null(),
                SMALL_PROBE_BYTES,
                MEM_COMMIT | MEM_RESERVE,
                PAGE_READWRITE,
            );
            if small.is_null() {
                return Err(win32_error("small commit probe inside the ceiling"));
            }
            VirtualFree(small, 0, MEM_RELEASE);

            // Negative control: a commit beyond the ceiling must be refused.
            let over_bytes = limit + OVER_LIMIT_MARGIN_BYTES;
            let over = VirtualAlloc(null(), over_bytes, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
            if !over.is_null() {
                VirtualFree(over, 0, MEM_RELEASE);
                return Err(JobError::new(
                    "commit beyond the job limit succeeded; ceiling is not enforced",
                ));
            }
            let over_limit_win32_error = GetLastError();

            Ok((
                guard,
                JobReceipt {
                    limit_bytes: limit,
                    process_in_job: true,
                    limit_read_back_bytes: read_back.JobMemoryLimit,
                    small_commit_bytes: SMALL_PROBE_BYTES,
                    small_commit_succeeded: true,
                    over_limit_commit_bytes: over_bytes,
                    over_limit_commit_refused: true,
                    over_limit_win32_error,
                },
            ))
        }
    }
}

#[cfg(not(windows))]
mod platform {
    use super::{JobError, JobReceipt};

    pub struct JobGuard;

    pub fn enforce(_limit: usize) -> Result<(JobGuard, JobReceipt), JobError> {
        Err(JobError::new(
            "Job-object enforcement requires Windows; refusing to start",
        ))
    }
}

pub use platform::{JobGuard, enforce as enforce_memory_ceiling};
