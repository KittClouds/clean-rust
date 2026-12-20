//! Minimal Windows Service Control Manager integration for the permanent gateway.
//!
//! `run_service` connects to the SCM dispatcher, reports START_PENDING → RUNNING (once the body
//! signals readiness) → STOP_PENDING → STOPPED, and turns SCM stop/shutdown requests into a
//! graceful-shutdown signal. A body that fails exits with a service-specific error so SCM
//! failure actions (restart) apply. Crash recovery is configured on the service itself
//! (`sc.exe failure`), and queued Live Library work is replayed from SQLite on restart.

use std::future::Future;
use std::pin::Pin;
use std::sync::atomic::{AtomicIsize, AtomicU32, Ordering};
use std::sync::{Mutex, OnceLock};

use anyhow::{anyhow, Result};
use tokio::sync::watch;
use windows_sys::core::PWSTR;
use windows_sys::Win32::System::Services::{
    RegisterServiceCtrlHandlerExW, SetServiceStatus, StartServiceCtrlDispatcherW,
    SERVICE_ACCEPT_SHUTDOWN, SERVICE_ACCEPT_STOP, SERVICE_CONTROL_INTERROGATE,
    SERVICE_CONTROL_SHUTDOWN, SERVICE_CONTROL_STOP, SERVICE_RUNNING, SERVICE_START_PENDING,
    SERVICE_STATUS, SERVICE_STOPPED, SERVICE_STOP_PENDING, SERVICE_TABLE_ENTRYW,
    SERVICE_WIN32_OWN_PROCESS,
};

const NO_ERROR: u32 = 0;
const ERROR_CALL_NOT_IMPLEMENTED: u32 = 120;
const ERROR_SERVICE_SPECIFIC_ERROR: u32 = 1066;

pub type ReadyFn = Box<dyn Fn() + Send + Sync>;
pub type ServiceBody = Box<
    dyn FnOnce(watch::Receiver<bool>, ReadyFn) -> Pin<Box<dyn Future<Output = Result<()>>>> + Send,
>;

struct Ctx {
    name: Vec<u16>,
    body: Mutex<Option<ServiceBody>>,
    shutdown: watch::Sender<bool>,
    handle: AtomicIsize,
    checkpoint: AtomicU32,
    result: Mutex<Option<String>>,
}

static CTX: OnceLock<Ctx> = OnceLock::new();

fn ctx() -> &'static Ctx {
    CTX.get()
        .expect("service context initialised before dispatch")
}

fn set_status(state: u32, exit: u32, specific: u32, wait_hint_ms: u32) {
    let c = ctx();
    let h = c.handle.load(Ordering::Acquire);
    if h == 0 {
        return;
    }
    let accepts = if state == SERVICE_RUNNING {
        SERVICE_ACCEPT_STOP | SERVICE_ACCEPT_SHUTDOWN
    } else {
        0
    };
    let checkpoint = if state == SERVICE_RUNNING || state == SERVICE_STOPPED {
        0
    } else {
        c.checkpoint.fetch_add(1, Ordering::AcqRel) + 1
    };
    let st = SERVICE_STATUS {
        dwServiceType: SERVICE_WIN32_OWN_PROCESS,
        dwCurrentState: state,
        dwControlsAccepted: accepts,
        dwWin32ExitCode: exit,
        dwServiceSpecificExitCode: specific,
        dwCheckPoint: checkpoint,
        dwWaitHint: wait_hint_ms,
    };
    // SAFETY: handle obtained from RegisterServiceCtrlHandlerExW; status struct fully initialised.
    unsafe {
        SetServiceStatus(h, &st);
    }
}

unsafe extern "system" fn ctrl_handler(
    control: u32,
    _event_type: u32,
    _event_data: *mut core::ffi::c_void,
    _context: *mut core::ffi::c_void,
) -> u32 {
    match control {
        SERVICE_CONTROL_STOP | SERVICE_CONTROL_SHUTDOWN => {
            set_status(SERVICE_STOP_PENDING, NO_ERROR, 0, 30_000);
            let _ = ctx().shutdown.send(true);
            NO_ERROR
        }
        SERVICE_CONTROL_INTERROGATE => NO_ERROR,
        _ => ERROR_CALL_NOT_IMPLEMENTED,
    }
}

unsafe extern "system" fn service_main(_argc: u32, _argv: *mut PWSTR) {
    let c = ctx();
    // SAFETY: NUL-terminated service name kept alive in the static context.
    let h = unsafe {
        RegisterServiceCtrlHandlerExW(c.name.as_ptr(), Some(ctrl_handler), std::ptr::null())
    };
    if h == 0 {
        *c.result.lock().unwrap() = Some("RegisterServiceCtrlHandlerExW failed".into());
        return;
    }
    c.handle.store(h, Ordering::Release);
    set_status(SERVICE_START_PENDING, NO_ERROR, 0, 60_000);

    let Some(body) = c.body.lock().unwrap().take() else {
        set_status(SERVICE_STOPPED, ERROR_SERVICE_SPECIFIC_ERROR, 2, 0);
        return;
    };
    let rt = match tokio::runtime::Builder::new_multi_thread()
        .enable_all()
        .build()
    {
        Ok(rt) => rt,
        Err(e) => {
            *c.result.lock().unwrap() = Some(format!("tokio runtime: {e}"));
            set_status(SERVICE_STOPPED, ERROR_SERVICE_SPECIFIC_ERROR, 3, 0);
            return;
        }
    };
    let ready: ReadyFn = Box::new(|| set_status(SERVICE_RUNNING, NO_ERROR, 0, 0));
    let outcome = rt.block_on(body(c.shutdown.subscribe(), ready));
    drop(rt);
    match outcome {
        Ok(()) => set_status(SERVICE_STOPPED, NO_ERROR, 0, 0),
        Err(e) => {
            eprintln!("kammi-link-gateway service body failed: {e:#}");
            *c.result.lock().unwrap() = Some(format!("{e:#}"));
            set_status(SERVICE_STOPPED, ERROR_SERVICE_SPECIFIC_ERROR, 1, 0);
        }
    }
}

/// Runs `body` as the Windows service `service_name`. Blocks until the service stops.
pub fn run_service(service_name: &str, body: ServiceBody) -> Result<()> {
    let name: Vec<u16> = service_name
        .encode_utf16()
        .chain(std::iter::once(0))
        .collect();
    let (tx, _rx) = watch::channel(false);
    CTX.set(Ctx {
        name,
        body: Mutex::new(Some(body)),
        shutdown: tx,
        handle: AtomicIsize::new(0),
        checkpoint: AtomicU32::new(0),
        result: Mutex::new(None),
    })
    .map_err(|_| anyhow!("service context already initialised"))?;
    let c = ctx();
    let table = [
        SERVICE_TABLE_ENTRYW {
            lpServiceName: c.name.as_ptr() as PWSTR,
            lpServiceProc: Some(service_main),
        },
        SERVICE_TABLE_ENTRYW {
            lpServiceName: std::ptr::null_mut(),
            lpServiceProc: None,
        },
    ];
    // SAFETY: NULL-terminated dispatch table whose strings outlive the call.
    let ok = unsafe { StartServiceCtrlDispatcherW(table.as_ptr()) };
    if ok == 0 {
        return Err(anyhow!(
            "StartServiceCtrlDispatcherW failed ({}); --service must be launched by the Service Control Manager",
            std::io::Error::last_os_error()
        ));
    }
    match c.result.lock().unwrap().take() {
        Some(err) => Err(anyhow!(err)),
        None => Ok(()),
    }
}

/// Redirects this process's stdout/stderr (used by `eprintln!`) to an append-only log file.
pub fn redirect_std_streams(path: &std::path::Path) -> Result<()> {
    use std::os::windows::io::IntoRawHandle;
    use windows_sys::Win32::System::Console::{SetStdHandle, STD_ERROR_HANDLE, STD_OUTPUT_HANDLE};
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent)?;
    }
    let f = std::fs::OpenOptions::new()
        .create(true)
        .append(true)
        .open(path)?;
    let f2 = f.try_clone()?;
    // SAFETY: handles are owned files intentionally leaked for the process lifetime.
    unsafe {
        SetStdHandle(STD_ERROR_HANDLE, f.into_raw_handle() as isize);
        SetStdHandle(STD_OUTPUT_HANDLE, f2.into_raw_handle() as isize);
    }
    Ok(())
}
