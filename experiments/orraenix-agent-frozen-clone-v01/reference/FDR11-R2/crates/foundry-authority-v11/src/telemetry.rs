use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct ProcessTelemetryV11 {
    pub pid: u32,
    pub working_set_mb: f64,
    pub peak_working_set_mb: f64,
    pub private_bytes_mb: f64,
    pub read_ops: u64,
    pub write_ops: u64,
    pub read_bytes: u64,
    pub write_bytes: u64,
    pub user_cpu_ms: f64,
    pub kernel_cpu_ms: f64,
}

#[cfg(windows)]
pub fn sample_current_process_telemetry() -> ProcessTelemetryV11 {
    use std::mem::size_of;
    use windows_sys::Win32::Foundation::FILETIME;
    use windows_sys::Win32::System::ProcessStatus::{
        K32GetProcessMemoryInfo, PROCESS_MEMORY_COUNTERS_EX,
    };
    use windows_sys::Win32::System::Threading::{
        GetCurrentProcess, GetProcessIoCounters, GetProcessTimes, IO_COUNTERS,
    };

    let mut out = ProcessTelemetryV11 {
        pid: std::process::id(),
        ..Default::default()
    };

    unsafe {
        let h = GetCurrentProcess();
        let mut pmc: PROCESS_MEMORY_COUNTERS_EX = std::mem::zeroed();
        pmc.cb = size_of::<PROCESS_MEMORY_COUNTERS_EX>() as u32;
        if K32GetProcessMemoryInfo(h, (&mut pmc as *mut PROCESS_MEMORY_COUNTERS_EX).cast(), pmc.cb) != 0 {
            out.working_set_mb = pmc.WorkingSetSize as f64 / (1024.0 * 1024.0);
            out.peak_working_set_mb = pmc.PeakWorkingSetSize as f64 / (1024.0 * 1024.0);
            out.private_bytes_mb = pmc.PrivateUsage as f64 / (1024.0 * 1024.0);
        }

        let mut io: IO_COUNTERS = std::mem::zeroed();
        if GetProcessIoCounters(h, &mut io) != 0 {
            out.read_ops = io.ReadOperationCount;
            out.write_ops = io.WriteOperationCount;
            out.read_bytes = io.ReadTransferCount;
            out.write_bytes = io.WriteTransferCount;
        }

        let mut create: FILETIME = std::mem::zeroed();
        let mut exit: FILETIME = std::mem::zeroed();
        let mut kernel: FILETIME = std::mem::zeroed();
        let mut user: FILETIME = std::mem::zeroed();
        if GetProcessTimes(h, &mut create, &mut exit, &mut kernel, &mut user) != 0 {
            let ft_to_ms = |ft: FILETIME| -> f64 {
                let v = ((ft.dwHighDateTime as u64) << 32) | (ft.dwLowDateTime as u64);
                (v as f64) / 10_000.0
            };
            out.kernel_cpu_ms = ft_to_ms(kernel);
            out.user_cpu_ms = ft_to_ms(user);
        }
    }
    out
}

#[cfg(not(windows))]
pub fn sample_current_process_telemetry() -> ProcessTelemetryV11 {
    ProcessTelemetryV11 {
        pid: std::process::id(),
        ..Default::default()
    }
}
