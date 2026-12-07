//! Process memory sampling for the qualification run. On Windows it reads the process working set
//! and private bytes through the same kernel32/psapi counters the II-02C lab used. Elsewhere the
//! counters are reported as unavailable rather than estimated.

use std::time::Instant;

use serde::Serialize;

#[derive(Clone, Debug, Serialize)]
pub struct Snapshot {
    pub phase: String,
    pub elapsed_micros: u64,
    pub working_set_bytes: Option<u64>,
    pub private_bytes: Option<u64>,
}

pub fn snapshot(phase: &str, started: Instant) -> Snapshot {
    let (working_set_bytes, private_bytes) = process_memory();
    Snapshot {
        phase: phase.into(),
        elapsed_micros: u64::try_from(started.elapsed().as_micros()).unwrap_or(u64::MAX),
        working_set_bytes,
        private_bytes,
    }
}

#[cfg(windows)]
fn process_memory() -> (Option<u64>, Option<u64>) {
    use std::ffi::c_void;

    #[repr(C)]
    struct ProcessMemoryCountersEx {
        cb: u32,
        page_fault_count: u32,
        peak_working_set_size: usize,
        working_set_size: usize,
        quota_peak_paged_pool_usage: usize,
        quota_paged_pool_usage: usize,
        quota_peak_non_paged_pool_usage: usize,
        quota_non_paged_pool_usage: usize,
        pagefile_usage: usize,
        peak_pagefile_usage: usize,
        private_usage: usize,
    }

    #[link(name = "kernel32")]
    unsafe extern "system" {
        fn GetCurrentProcess() -> *mut c_void;
    }
    #[link(name = "psapi")]
    unsafe extern "system" {
        fn GetProcessMemoryInfo(
            process: *mut c_void,
            counters: *mut ProcessMemoryCountersEx,
            size: u32,
        ) -> i32;
    }

    let mut counters = ProcessMemoryCountersEx {
        cb: std::mem::size_of::<ProcessMemoryCountersEx>() as u32,
        page_fault_count: 0,
        peak_working_set_size: 0,
        working_set_size: 0,
        quota_peak_paged_pool_usage: 0,
        quota_paged_pool_usage: 0,
        quota_peak_non_paged_pool_usage: 0,
        quota_non_paged_pool_usage: 0,
        pagefile_usage: 0,
        peak_pagefile_usage: 0,
        private_usage: 0,
    };
    // SAFETY: the process handle is the OS pseudo-handle, and the layout matches
    // PROCESS_MEMORY_COUNTERS_EX on the Windows target.
    let ok = unsafe {
        GetProcessMemoryInfo(
            GetCurrentProcess(),
            &mut counters,
            std::mem::size_of::<ProcessMemoryCountersEx>() as u32,
        )
    } != 0;
    (
        ok.then_some(counters.working_set_size as u64),
        ok.then_some(counters.private_usage as u64),
    )
}

#[cfg(not(windows))]
fn process_memory() -> (Option<u64>, Option<u64>) {
    (None, None)
}
