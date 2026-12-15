//! Small OS probes and resource controls (Windows), with inert fallbacks elsewhere.

use std::path::Path;

#[derive(Clone, Copy, Debug, Default, serde::Serialize, serde::Deserialize)]
pub struct ProcessResources {
    pub working_set_bytes: u64,
    pub peak_working_set_bytes: u64,
    pub private_bytes: u64,
    pub cpu_user_ms: u64,
    pub cpu_kernel_ms: u64,
}

impl ProcessResources {
    pub fn cpu_total_ms(&self) -> u64 {
        self.cpu_user_ms + self.cpu_kernel_ms
    }
}

#[cfg(windows)]
mod imp {
    use super::ProcessResources;
    use std::os::windows::ffi::OsStrExt;
    use std::path::Path;
    use windows_sys::Win32::Foundation::FILETIME;
    use windows_sys::Win32::Storage::FileSystem::GetDiskFreeSpaceExW;
    use windows_sys::Win32::System::ProcessStatus::{
        K32GetProcessMemoryInfo, PROCESS_MEMORY_COUNTERS_EX,
    };
    use windows_sys::Win32::System::Threading::{
        GetCurrentProcess, GetCurrentThread, GetProcessTimes, SetThreadPriority,
        THREAD_MODE_BACKGROUND_BEGIN, THREAD_MODE_BACKGROUND_END,
    };

    fn ft_ms(ft: &FILETIME) -> u64 {
        let v = ((ft.dwHighDateTime as u64) << 32) | ft.dwLowDateTime as u64;
        v / 10_000
    }

    pub fn process_resources() -> ProcessResources {
        let mut out = ProcessResources::default();
        // SAFETY: plain Win32 queries on the current-process pseudo handle with correctly sized
        // out-parameters.
        unsafe {
            let h = GetCurrentProcess();
            let mut pmc: PROCESS_MEMORY_COUNTERS_EX = std::mem::zeroed();
            pmc.cb = std::mem::size_of::<PROCESS_MEMORY_COUNTERS_EX>() as u32;
            if K32GetProcessMemoryInfo(h, &mut pmc as *mut _ as *mut _, pmc.cb) != 0 {
                out.working_set_bytes = pmc.WorkingSetSize as u64;
                out.peak_working_set_bytes = pmc.PeakWorkingSetSize as u64;
                out.private_bytes = pmc.PrivateUsage as u64;
            }
            let mut c: FILETIME = std::mem::zeroed();
            let mut e: FILETIME = std::mem::zeroed();
            let mut k: FILETIME = std::mem::zeroed();
            let mut u: FILETIME = std::mem::zeroed();
            if GetProcessTimes(h, &mut c, &mut e, &mut k, &mut u) != 0 {
                out.cpu_kernel_ms = ft_ms(&k);
                out.cpu_user_ms = ft_ms(&u);
            }
        }
        out
    }

    pub fn free_disk_bytes(path: &Path) -> Option<u64> {
        let mut probe = path.to_path_buf();
        while !probe.exists() {
            probe = probe.parent()?.to_path_buf();
        }
        let wide: Vec<u16> = probe
            .as_os_str()
            .encode_wide()
            .chain(std::iter::once(0))
            .collect();
        let mut avail: u64 = 0;
        // SAFETY: NUL-terminated wide path; optional out-params passed as null.
        let ok = unsafe {
            GetDiskFreeSpaceExW(
                wide.as_ptr(),
                &mut avail,
                std::ptr::null_mut(),
                std::ptr::null_mut(),
            )
        };
        (ok != 0).then_some(avail)
    }

    /// Lowers CPU *and* I/O priority of the current thread for the guard's lifetime.
    pub struct BackgroundGuard {
        active: bool,
    }

    impl BackgroundGuard {
        pub fn enter() -> Self {
            // SAFETY: pseudo handle for the calling thread.
            let ok = unsafe { SetThreadPriority(GetCurrentThread(), THREAD_MODE_BACKGROUND_BEGIN) };
            Self { active: ok != 0 }
        }
        pub fn active(&self) -> bool {
            self.active
        }
    }

    impl Drop for BackgroundGuard {
        fn drop(&mut self) {
            if self.active {
                // SAFETY: as above; ends the background mode this guard started.
                unsafe {
                    SetThreadPriority(GetCurrentThread(), THREAD_MODE_BACKGROUND_END);
                }
            }
        }
    }
}

#[cfg(not(windows))]
mod imp {
    use super::ProcessResources;
    use std::path::Path;

    pub fn process_resources() -> ProcessResources {
        ProcessResources::default()
    }

    pub fn free_disk_bytes(_path: &Path) -> Option<u64> {
        None
    }

    pub struct BackgroundGuard;

    impl BackgroundGuard {
        pub fn enter() -> Self {
            Self
        }
        pub fn active(&self) -> bool {
            false
        }
    }
}

pub use imp::BackgroundGuard;

pub fn process_resources() -> ProcessResources {
    imp::process_resources()
}

pub fn free_disk_bytes(path: &Path) -> Option<u64> {
    imp::free_disk_bytes(path)
}
