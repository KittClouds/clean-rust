use crate::retention::MemorySnapshot;

#[cfg(windows)]
pub fn snapshot(phase: &str, activated_bytes: u64, interpretation: &str) -> MemorySnapshot {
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
    // SAFETY: the process handle is the OS pseudo-handle; the layout matches
    // PROCESS_MEMORY_COUNTERS_EX for the Windows target.
    let success = unsafe {
        GetProcessMemoryInfo(
            GetCurrentProcess(),
            &mut counters,
            std::mem::size_of::<ProcessMemoryCountersEx>() as u32,
        )
    } != 0;
    MemorySnapshot {
        phase: phase.into(),
        working_set_bytes: success.then_some(counters.working_set_size as u64),
        private_bytes: success.then_some(counters.private_usage as u64),
        activated_quantized_payload_bytes: activated_bytes,
        interpretation: interpretation.into(),
    }
}

#[cfg(not(windows))]
pub fn snapshot(phase: &str, activated_bytes: u64, interpretation: &str) -> MemorySnapshot {
    MemorySnapshot {
        phase: phase.into(),
        working_set_bytes: None,
        private_bytes: None,
        activated_quantized_payload_bytes: activated_bytes,
        interpretation: format!("Windows process counters unavailable; {interpretation}"),
    }
}
