//! Windows Job Object process-tree lifecycle guard & real OS process memory telemetry.
//!
//! Ensures every spawned evaluator or staging daemon process tree is bound to a Job Object
//! configured with `JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE`: if the controller drops the handle,
//! times out, or suffers a hard OS crash, Windows automatically terminates the entire
//! child process tree with zero orphaned processes.

#[derive(Debug, Clone, Copy, Default)]
pub struct ProcessMemoryStats {
    pub working_set_bytes: u64,
    pub peak_working_set_bytes: u64,
}

#[cfg(windows)]
mod imp {
    use super::ProcessMemoryStats;
    use std::ffi::c_void;
    use std::os::windows::io::AsRawHandle;
    use std::process::Child;

    type Handle = *mut c_void;
    const JOB_OBJECT_EXTENDED_LIMIT_INFORMATION_CLASS: u32 = 9;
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

    #[repr(C)]
    #[derive(Default)]
    struct ProcessMemoryCounters {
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
    }

    #[link(name = "kernel32")]
    extern "system" {
        fn CreateJobObjectW(lp_job_attributes: *mut c_void, lp_name: *const u16) -> Handle;
        fn SetInformationJobObject(
            h_job: Handle,
            job_object_info_class: u32,
            lp_job_object_info: *const c_void,
            cb_job_object_info_length: u32,
        ) -> i32;
        fn AssignProcessToJobObject(h_job: Handle, h_process: Handle) -> i32;
        fn TerminateJobObject(h_job: Handle, u_exit_code: u32) -> i32;
        fn CloseHandle(h_object: Handle) -> i32;
        fn K32GetProcessMemoryInfo(
            process: Handle,
            ppsmem_counters: *mut ProcessMemoryCounters,
            cb: u32,
        ) -> i32;
        fn GetCurrentProcess() -> Handle;
        fn LocalFree(h_mem: *mut c_void) -> *mut c_void;
    }

    #[link(name = "advapi32")]
    extern "system" {
        fn OpenProcessToken(
            process_handle: Handle,
            desired_access: u32,
            token_handle: *mut Handle,
        ) -> i32;
        fn GetTokenInformation(
            token_handle: Handle,
            token_information_class: u32,
            token_information: *mut c_void,
            token_information_length: u32,
            return_length: *mut u32,
        ) -> i32;
        fn ConvertSidToStringSidW(sid: *mut c_void, string_sid: *mut *mut u16) -> i32;
        fn ConvertStringSecurityDescriptorToSecurityDescriptorW(
            string_security_descriptor: *const u16,
            string_sd_revision: u32,
            security_descriptor: *mut *mut c_void,
            security_descriptor_size: *mut u32,
        ) -> i32;
        fn GetSecurityDescriptorDacl(
            p_security_descriptor: *mut c_void,
            lpb_dacl_present: *mut i32,
            p_dacl: *mut *mut c_void,
            lpb_dacl_defaulted: *mut i32,
        ) -> i32;
        fn SetSecurityInfo(
            handle: Handle,
            object_type: u32,
            security_info: u32,
            psid_owner: *mut c_void,
            psid_group: *mut c_void,
            p_dacl: *mut c_void,
            p_sacl: *mut c_void,
        ) -> u32;
    }

    #[repr(C)]
    struct SidAndAttributes {
        sid: *mut c_void,
        attributes: u32,
    }

    #[repr(C)]
    struct TokenUser {
        user: SidAndAttributes,
    }

    const TOKEN_QUERY: u32 = 0x0008;
    const TOKEN_USER_CLASS: u32 = 1;
    const SDDL_REVISION_1: u32 = 1;
    const SE_KERNEL_OBJECT: u32 = 6;
    const DACL_SECURITY_INFORMATION: u32 = 0x0000_0004;
    const PROTECTED_DACL_SECURITY_INFORMATION: u32 = 0x8000_0000;

    /// RAII Windows Job Object with `JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE`.
    pub struct ProcessJobObject {
        handle: Handle,
    }

    unsafe impl Send for ProcessJobObject {}
    unsafe impl Sync for ProcessJobObject {}

    impl ProcessJobObject {
        pub fn new_kill_on_close() -> Result<Self, std::io::Error> {
            unsafe {
                let handle = CreateJobObjectW(std::ptr::null_mut(), std::ptr::null());
                if handle.is_null() {
                    return Err(std::io::Error::last_os_error());
                }
                let mut info = JobObjectExtendedLimitInformation::default();
                info.basic_limit_information.limit_flags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
                let ok = SetInformationJobObject(
                    handle,
                    JOB_OBJECT_EXTENDED_LIMIT_INFORMATION_CLASS,
                    (&info as *const JobObjectExtendedLimitInformation).cast(),
                    std::mem::size_of::<JobObjectExtendedLimitInformation>() as u32,
                );
                if ok == 0 {
                    let err = std::io::Error::last_os_error();
                    CloseHandle(handle);
                    return Err(err);
                }
                Ok(Self { handle })
            }
        }

        pub fn assign_child(&self, child: &Child) -> Result<(), std::io::Error> {
            unsafe {
                let proc_handle = child.as_raw_handle() as Handle;
                let ok = AssignProcessToJobObject(self.handle, proc_handle);
                if ok == 0 {
                    return Err(std::io::Error::last_os_error());
                }
                Ok(())
            }
        }

        pub fn terminate_tree(&self, exit_code: u32) {
            unsafe {
                let _ = TerminateJobObject(self.handle, exit_code);
            }
        }
    }

    impl Drop for ProcessJobObject {
        fn drop(&mut self) {
            unsafe {
                if !self.handle.is_null() {
                    let _ = TerminateJobObject(self.handle, 1);
                    let _ = CloseHandle(self.handle);
                    self.handle = std::ptr::null_mut();
                }
            }
        }
    }

    pub fn query_child_memory(child: &Child) -> ProcessMemoryStats {
        unsafe {
            let proc_handle = child.as_raw_handle() as Handle;
            let mut counters = ProcessMemoryCounters {
                cb: std::mem::size_of::<ProcessMemoryCounters>() as u32,
                ..Default::default()
            };
            let ok = K32GetProcessMemoryInfo(
                proc_handle,
                &mut counters as *mut ProcessMemoryCounters,
                counters.cb,
            );
            if ok != 0 {
                ProcessMemoryStats {
                    working_set_bytes: counters.working_set_size as u64,
                    peak_working_set_bytes: counters.peak_working_set_size as u64,
                }
            } else {
                ProcessMemoryStats::default()
            }
        }
    }

    /// Harden the CURRENT process's kernel DACL so ONLY `SYSTEM` (`SY`) and the process's own
    /// user SID (`<S-1-5-...>`) are granted access (`D:P(A;;GA;;;SY)(A;;GA;;;<SID>)`).
    ///
    /// Applies to subsequent access checks. The trusted launcher must establish object
    /// ownership and prevent untrusted handles from being granted before this runs.
    pub fn harden_current_process_dacl_owner_and_system_only() -> Result<String, std::io::Error> {
        unsafe {
            let proc_handle = GetCurrentProcess();
            let mut token: Handle = std::ptr::null_mut();
            if OpenProcessToken(proc_handle, TOKEN_QUERY, &mut token) == 0 {
                return Err(std::io::Error::last_os_error());
            }

            let mut needed: u32 = 0;
            let _ = GetTokenInformation(
                token,
                TOKEN_USER_CLASS,
                std::ptr::null_mut(),
                0,
                &mut needed,
            );
            if needed == 0 {
                let err = std::io::Error::last_os_error();
                CloseHandle(token);
                return Err(err);
            }

            let mut buf = vec![0u8; needed as usize];
            if GetTokenInformation(
                token,
                TOKEN_USER_CLASS,
                buf.as_mut_ptr().cast(),
                needed,
                &mut needed,
            ) == 0
            {
                let err = std::io::Error::last_os_error();
                CloseHandle(token);
                return Err(err);
            }
            CloseHandle(token);

            let user_info = &*(buf.as_ptr() as *const TokenUser);
            let mut sid_wstr: *mut u16 = std::ptr::null_mut();
            if ConvertSidToStringSidW(user_info.user.sid, &mut sid_wstr) == 0 || sid_wstr.is_null()
            {
                return Err(std::io::Error::last_os_error());
            }

            let mut len = 0usize;
            while *sid_wstr.add(len) != 0 {
                len += 1;
            }
            let sid_string = String::from_utf16_lossy(std::slice::from_raw_parts(sid_wstr, len));
            LocalFree(sid_wstr.cast());

            let sddl = format!("D:P(A;;GA;;;SY)(A;;GA;;;{sid_string})");
            let sddl_wide: Vec<u16> = sddl.encode_utf16().chain(std::iter::once(0)).collect();

            let mut sd: *mut c_void = std::ptr::null_mut();
            if ConvertStringSecurityDescriptorToSecurityDescriptorW(
                sddl_wide.as_ptr(),
                SDDL_REVISION_1,
                &mut sd,
                std::ptr::null_mut(),
            ) == 0
                || sd.is_null()
            {
                return Err(std::io::Error::last_os_error());
            }

            let mut dacl_present: i32 = 0;
            let mut dacl_defaulted: i32 = 0;
            let mut dacl: *mut c_void = std::ptr::null_mut();
            let got = GetSecurityDescriptorDacl(
                sd,
                &mut dacl_present,
                &mut dacl,
                &mut dacl_defaulted,
            );
            if got == 0 || dacl_present == 0 || dacl.is_null() {
                let err = std::io::Error::last_os_error();
                LocalFree(sd);
                return Err(err);
            }

            let rc = SetSecurityInfo(
                proc_handle,
                SE_KERNEL_OBJECT,
                DACL_SECURITY_INFORMATION | PROTECTED_DACL_SECURITY_INFORMATION,
                std::ptr::null_mut(),
                std::ptr::null_mut(),
                dacl,
                std::ptr::null_mut(),
            );
            LocalFree(sd);
            if rc != 0 {
                return Err(std::io::Error::from_raw_os_error(rc as i32));
            }
            Ok(sddl)
        }
    }
}

#[cfg(not(windows))]
mod imp {
    use super::ProcessMemoryStats;
    use std::process::Child;

    pub struct ProcessJobObject;
    impl ProcessJobObject {
        pub fn new_kill_on_close() -> Result<Self, std::io::Error> {
            Ok(Self)
        }
        pub fn assign_child(&self, _child: &Child) -> Result<(), std::io::Error> {
            Ok(())
        }
        pub fn terminate_tree(&self, _exit_code: u32) {}
    }
    pub fn query_child_memory(_child: &Child) -> ProcessMemoryStats {
        ProcessMemoryStats::default()
    }
    pub fn harden_current_process_dacl_owner_and_system_only() -> Result<String, std::io::Error> {
        Ok("posix-noop".into())
    }
}

pub use imp::{
    harden_current_process_dacl_owner_and_system_only, query_child_memory, ProcessJobObject,
};
