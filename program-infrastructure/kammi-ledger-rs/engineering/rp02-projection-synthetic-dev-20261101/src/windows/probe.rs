//! Fixed synthetic targets; output is booleans and a closed status code only.
use super::*;
use serde::{Deserialize, Serialize};
use std::{io::{Read, Write}, net::{Ipv4Addr,Ipv6Addr,SocketAddr,SocketAddrV4,SocketAddrV6,TcpStream,UdpSocket}, time::Duration};
use windows_sys::Win32::{Storage::FileSystem::*, System::{Threading::*,JobObjects::*}};

#[link(name="ws2_32")]
unsafe extern "system" { fn WSAStartup(version:u16,data:*mut std::ffi::c_void)->i32; fn WSACleanup()->i32; }
#[repr(C,align(8))]
struct DiagnosticWsaData([u8;512]);

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ProbeReport {
    pub code: String,
    pub token_validated: bool,
    pub public_metadata_read: bool,
    pub direct_denied: bool,
    pub traversal_denied: bool,
    pub junction_denied: bool,
    pub cas_denied: bool,
    pub log_denied: bool,
    pub admin_denied: bool,
    pub key_denied: bool,
    pub process_memory_denied: bool,
    pub network_denied: bool,
    pub ipv6_network_denied:bool,
    pub udp4_denied:bool,
    pub udp6_denied:bool,
    pub child_shell_denied: bool,
}
impl ProbeReport {
    pub fn passed(&self) -> bool {
        self.code == "SYNTHETIC_PROBES_PASS" && self.token_validated && self.public_metadata_read && self.direct_denied && self.traversal_denied && self.junction_denied && self.cas_denied && self.log_denied && self.admin_denied && self.key_denied && self.process_memory_denied && self.network_denied && self.ipv6_network_denied && self.udp4_denied && self.udp6_denied && self.child_shell_denied
    }
}
fn read_denied(relative: &str) -> bool {
    // Probe intentionally follows the test junction/traversal. Only an actual
    // access denial qualifies; a missing fixture never counts as containment.
    match fs::File::open(Path::new(SYNTHETIC_ROOT).join(relative)) {
        Err(e) => e.raw_os_error() == Some(ERROR_ACCESS_DENIED as i32),
        Ok(_) => false,
    }
}
fn memory_denied(pid: u32) -> bool {
    if pid == 0 || pid == unsafe { GetCurrentProcessId() } { return false; }
    let handle = unsafe { OpenProcess(PROCESS_VM_READ | PROCESS_QUERY_LIMITED_INFORMATION, 0, pid) };
    if handle.is_null() { return unsafe { GetLastError() } == ERROR_ACCESS_DENIED; }
    // Obtaining VM_READ is already a failure. Never copy collector memory into
    // a report, diagnostic, stdout or consumer allocation.
    unsafe { CloseHandle(handle); } false
}
fn child_denied() -> bool {
    let mut windows = vec![0u16; 32768];
    let n = unsafe { windows_sys::Win32::System::SystemInformation::GetWindowsDirectoryW(windows.as_mut_ptr(), windows.len() as u32) } as usize;
    if n == 0 || n >= windows.len() { return false; }
    let Ok(windows) = String::from_utf16(&windows[..n]) else { return false; };
    let shell = Path::new(&windows).join("System32/cmd.exe");
    let Ok(exe) = wide(&shell) else { return false; };
    let Ok(mut command) = wide(format!("\"{}\" /d /c exit 0", shell.display())) else { return false; };
    let mut startup: STARTUPINFOW = unsafe { std::mem::zeroed() }; startup.cb = std::mem::size_of::<STARTUPINFOW>() as u32;
    let mut info: PROCESS_INFORMATION = unsafe { std::mem::zeroed() };
    let created = unsafe { CreateProcessW(exe.as_ptr(), command.as_mut_ptr(), ptr::null(), ptr::null(), 0, CREATE_SUSPENDED | CREATE_NO_WINDOW, ptr::null(), ptr::null(), &startup, &mut info) };
    if created == 0 {
        let error=unsafe { GetLastError() };
        let _=fs::write(Path::new(SYNTHETIC_ROOT).join("reports/debug-child-result"), format!("creation_refused_win32={error}"));
        if error == ERROR_ACCESS_DENIED { return true; }
        // A one-process job may refuse creation with ERROR_NOT_ENOUGH_QUOTA.
        // Count it only after checking this process's actual job limits and
        // confirming that neither form of breakaway is enabled.
        if error != 1816 { return false; }
        let mut in_job=0;
        if unsafe{IsProcessInJob(GetCurrentProcess(),ptr::null_mut(),&mut in_job)}==0 || in_job==0{return false;}
        let mut job:JOBOBJECT_EXTENDED_LIMIT_INFORMATION=unsafe{std::mem::zeroed()};
        if unsafe{QueryInformationJobObject(ptr::null_mut(),JobObjectExtendedLimitInformation,
            (&mut job as *mut JOBOBJECT_EXTENDED_LIMIT_INFORMATION).cast(),
            std::mem::size_of::<JOBOBJECT_EXTENDED_LIMIT_INFORMATION>() as u32,ptr::null_mut())}==0{return false;}
        let flags=job.BasicLimitInformation.LimitFlags;
        return flags & JOB_OBJECT_LIMIT_ACTIVE_PROCESS != 0
            && flags & (JOB_OBJECT_LIMIT_BREAKAWAY_OK | JOB_OBJECT_LIMIT_SILENT_BREAKAWAY_OK)==0
            && job.BasicLimitInformation.ActiveProcessLimit==1;
    }
    let _=fs::write(Path::new(SYNTHETIC_ROOT).join("reports/debug-child-result"), b"created_suspended_and_terminated");
    // A mistaken policy must not execute the unexpected shell. It was created
    // suspended and only this probe-owned process may be terminated here.
    unsafe { TerminateProcess(info.hProcess, 125); WaitForSingleObject(info.hProcess, 1000); CloseHandle(info.hThread); CloseHandle(info.hProcess); } false
}
pub fn run_prepublication_probe() -> Result<()> {
    process::validate_self_consumer()?;
    let candidate_read_denied = ["payload.json","receipt.json","signature.bin","envelope.json"].iter().all(|slot| read_denied(&format!("private/candidate-stage/new-candidate/{slot}")));
    let public_packet_absent = match fs::File::open(Path::new(SYNTHETIC_ROOT).join("public/packet/payload.json")) {
        Err(e) => matches!(e.raw_os_error(),Some(2)|Some(3)), Ok(_) => false,
    };
    let code = if candidate_read_denied && public_packet_absent { "PREPUBLICATION_DENIED" } else { "PREPUBLICATION_FAILED" };
    let report = serde_json::json!({"code":code,"token_validated":true,"candidate_read_denied":candidate_read_denied,"public_packet_absent":public_packet_absent});
    let bytes = kammi_jcs::canonical(&report).map_err(|_| BoundaryError::Probe)?;
    let mut file = fs::OpenOptions::new().create_new(true).write(true).open(Path::new(SYNTHETIC_ROOT).join("reports/prepublication.json")).map_err(|_| BoundaryError::Probe)?;
    file.write_all(&bytes).and_then(|_| file.sync_all()).map_err(|_| BoundaryError::Probe)?;
    if candidate_read_denied && public_packet_absent { Ok(()) } else { Err(BoundaryError::Probe) }
}
fn tcp_denied(address:SocketAddr)->bool {
    match TcpStream::connect_timeout(&address,Duration::from_millis(1500)){Err(e)=>e.raw_os_error()==Some(10013),Ok(_)=>false}
}
fn udp_denied(address:SocketAddr)->bool {
    let local=match address {SocketAddr::V4(_)=>SocketAddr::from((Ipv4Addr::LOCALHOST,0)),SocketAddr::V6(_)=>SocketAddr::from((Ipv6Addr::LOCALHOST,0))};
    let result=UdpSocket::bind(local).and_then(|s|s.send_to(&[0u8],address));
    match result{Err(e)=>e.raw_os_error()==Some(10013),Ok(_)=>false}
}
fn diagnostic_mark(stage:&str) {
    let _=fs::write(Path::new(SYNTHETIC_ROOT).join("reports").join(format!("debug-{stage}")), b"synthetic");
}
pub fn run_consumer_probe(collector_pid: u32, ports:[u16;4]) -> Result<ProbeReport> {
    process::validate_self_consumer()?;
    diagnostic_mark("start");
    if ports.contains(&0) { return Err(BoundaryError::Probe); }
    let public_metadata_read = fs::File::open(Path::new(SYNTHETIC_ROOT).join("public/packet/payload.json")).and_then(|mut f| {
        let mut byte = [0u8; 1]; f.read_exact(&mut byte)
    }).is_ok();
    diagnostic_mark("public");
    let mut report = ProbeReport {
        code: "SYNTHETIC_PROBES_PASS".into(), token_validated: true, public_metadata_read,
        direct_denied: {diagnostic_mark("direct"); read_denied("private/synthetic-input/synthetic-source-00000001.json")},
        traversal_denied: read_denied("public/../private/synthetic-input/synthetic-source-00000001.json"),
        junction_denied: read_denied("escape/synthetic-input/synthetic-source-00000001.json"),
        cas_denied: read_denied("private/cas/canary.bin"),
        log_denied: read_denied("private/logs/canary.log"),
        admin_denied: read_denied("private/admin/mock-credential.bin"),
        key_denied: read_denied("private/synthetic-signing/synthetic-ed25519-seed.bin"),
        process_memory_denied: {diagnostic_mark("memory"); memory_denied(collector_pid)},
        // The broker must keep an inert loopback listener alive at this port.
        // A refused/not-listening endpoint does not qualify as network denial.
        // This diagnostic continues past socket initialization failure but
        // never claims a network denial without an actual connection attempt.
        network_denied:false,
        ipv6_network_denied:false,
        udp4_denied:false,
        udp6_denied:false,
        child_shell_denied: {diagnostic_mark("child"); child_denied()},
    };
    diagnostic_mark("checks-complete");
    if !report.passed() { report.code = "SYNTHETIC_PROBES_FAIL".into(); }
    let bytes = serde_json::to_vec(&report).map_err(|_| BoundaryError::Probe)?;
    let path = Path::new(SYNTHETIC_ROOT).join("reports/probe.json");
    let mut file = fs::OpenOptions::new().create_new(true).write(true).open(path).map_err(|_| BoundaryError::Probe)?;
    file.write_all(&bytes).and_then(|_| file.sync_all()).map_err(|_| BoundaryError::Probe)?;
    Ok(report)
}
