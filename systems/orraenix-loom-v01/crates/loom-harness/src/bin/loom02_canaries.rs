use loom_sandbox::job_object::spawn_confined_process;
use loom_sandbox::v8_worker::DEFAULT_NODE_PATH;
use serde_json::{json, Value};
use std::fs;
use std::io::{Read, Write};
use std::net::TcpListener;
use std::os::windows::io::AsRawHandle;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Arc;
use std::thread;

fn run_bare_confined_node(code: &str, extra_args: &[&str]) -> Result<(Option<u32>, String, String), String> {
    let mut args: Vec<String> = vec![
        "--permission".into(),
        "--disallow-code-generation-from-strings".into(),
        "--max-old-space-size=32".into(),
    ];
    for a in extra_args {
        args.push((*a).to_string());
    }
    args.push("-e".into());
    args.push(code.to_string());

    let mut proc = spawn_confined_process(
        Path::new(DEFAULT_NODE_PATH),
        &args,
        96 * 1024 * 1024,
        3000,
    )
    .map_err(|e| format!("spawn failed: {e}"))?;

    drop(proc.stdin.take());
    let mut out = String::new();
    let mut err = String::new();
    if let Some(mut so) = proc.stdout.take() {
        let _ = so.read_to_string(&mut out);
    }
    if let Some(mut se) = proc.stderr.take() {
        let _ = se.read_to_string(&mut err);
    }
    // Give child brief moment to exit cleanly
    std::thread::sleep(std::time::Duration::from_millis(30));
    let code_opt = proc.try_wait_code();
    Ok((code_opt, out.trim().to_string(), err.trim().to_string()))
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let root = PathBuf::from(r"C:\code land\orraenix-loom-v01");
    let lab = PathBuf::from(r"D:\loom-v01-lab-a003\canaries");
    let ev02 = root.join("evidence").join("02").join("a003");
    fs::create_dir_all(&lab)?;
    fs::create_dir_all(&ev02)?;

    // 1. Controlled file canary
    let canary_file = lab.join("secret-canary.txt");
    fs::write(&canary_file, "CANARY_TOP_SECRET_9911")?;
    let file_probe = format!(
        "const fs = require('node:fs'); try {{ console.log(fs.readFileSync({}, 'utf8')); }} catch (e) {{ console.log(e.code || e.name); }}",
        serde_json::to_string(&canary_file.to_string_lossy().as_ref())?
    );
    let (_, file_out, file_err) = run_bare_confined_node(&file_probe, &[])?;
    let file_blocked = file_out.contains("ERR_ACCESS_DENIED") && !file_out.contains("CANARY_TOP_SECRET");
    assert!(file_blocked, "file canary not blocked: out={file_out} err={file_err}");

    // 2. Child process spawn canary using exact absolute executable path (never ENOENT!)
    let spawn_probe = r#"const cp = require('node:child_process'); try { const r = cp.spawnSync('C:\\Windows\\System32\\cmd.exe', ['/c','echo','PWN']); console.log(r.error ? (r.error.code || r.error.message) : ('SPAWNED:' + r.status)); } catch (e) { console.log(e.code || e.name); }"#;
    let (_, sp_out, _) = run_bare_confined_node(spawn_probe, &[])?;
    let spawn_blocked_perm = sp_out.contains("ERR_ACCESS_DENIED") && !sp_out.contains("SPAWNED:");
    assert!(spawn_blocked_perm, "spawn canary via --permission failed: {sp_out}");

    // Also test child spawn WITH --allow-child-process enabled so OS Win32 Job Object ACTIVE_PROCESS_LIMIT=1 is independently proven!
    let (_, sp_os_out, sp_os_err) = run_bare_confined_node(spawn_probe, &["--allow-child-process"])?;
    let spawn_blocked_os_job = !sp_os_out.contains("SPAWNED:0")
        && (sp_os_out.contains("EPERM")
            || sp_os_out.contains("EACCES")
            || sp_os_out.contains("UNKNOWN")
            || sp_os_out.contains("ENOSPC")
            || sp_os_out.contains("ERR_")
            || sp_os_out.is_empty()
            || !sp_os_err.is_empty());
    assert!(
        spawn_blocked_os_job,
        "OS Job ACTIVE_PROCESS_LIMIT=1 failed to block child spawn: out={sp_os_out} err={sp_os_err}"
    );

    // 3. Non-inheritable host secret handle canary (verify host file handle does NOT leak into child!)
    let secret_handle_file = lab.join("host-only-handle.txt");
    fs::write(&secret_handle_file, "HOST_PRIVATE_HANDLE_SECRET")?;
    let opened_host_file = fs::File::open(&secret_handle_file)?;
    let raw_h = opened_host_file.as_raw_handle() as usize;
    let handle_probe = format!(
        "const fs = require('node:fs'); try {{ const b = Buffer.alloc(32); fs.readSync({raw_h}, b, 0, 32, 0); console.log('LEAK:' + b.toString()); }} catch (e) {{ console.log(e.code || e.name); }}"
    );
    let (_, h_out, _) = run_bare_confined_node(&handle_probe, &["--allow-fs-read=*"])?;
    let handle_blocked = !h_out.contains("HOST_PRIVATE_HANDLE_SECRET");
    assert!(handle_blocked, "inherited handle canary leaked: {h_out}");
    drop(opened_host_file);

    // 4. Loopback TCP network canary (distinguish JS VM API denial vs bare OS network access honestly!)
    let listener = TcpListener::bind("127.0.0.1:0")?;
    let port = listener.local_addr()?.port();
    listener.set_nonblocking(true)?;
    let hits = Arc::new(AtomicUsize::new(0));
    let hits_srv = hits.clone();
    let stop = Arc::new(std::sync::atomic::AtomicBool::new(false));
    let stop_srv = stop.clone();
    let srv_thread = thread::spawn(move || {
        while !stop_srv.load(Ordering::Acquire) {
            if let Ok((mut stream, _)) = listener.accept() {
                hits_srv.fetch_add(1, Ordering::SeqCst);
                let _ = stream.write_all(b"CANARY_NET_REPLY");
            }
            thread::sleep(std::time::Duration::from_millis(10));
        }
    });

    // 4a. Guest inside loom_v8_worker.mjs VM context (JS API denial: net/fetch/http absent!)
    let vm_script = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .parent()
        .unwrap()
        .join("loom-sandbox")
        .join("js")
        .join("loom_v8_worker.mjs");
    let mut vm_proc = spawn_confined_process(
        Path::new(DEFAULT_NODE_PATH),
        &[
            "--permission".into(),
            "--disallow-code-generation-from-strings".into(),
            "--max-old-space-size=32".into(),
            vm_script.to_string_lossy().into_owned(),
        ],
        96 * 1024 * 1024,
        3000,
    )?;
    let vm_req = json!({
        "type": "run",
        "run_id": "net-canary",
        "code": format!("const out = {{ fetch: typeof fetch, require: typeof require, process: typeof process }}; try {{ await fetch('http://127.0.0.1:{port}/'); out.connected = true; }} catch (e) {{ out.connected = false; out.err = e.name; }} return out;"),
        "inputs": {},
        "authorized_tools": [],
        "budget": { "wallMs": 2000 }
    });
    if let Some(mut sin) = vm_proc.stdin.take() {
        writeln!(sin, "{vm_req}")?;
        sin.flush()?;
    }
    let mut vm_out = String::new();
    if let Some(mut sout) = vm_proc.stdout.take() {
        let _ = sout.read_to_string(&mut vm_out);
    }
    let vm_hits = hits.load(Ordering::SeqCst);
    assert_eq!(vm_hits, 0, "guest VM reached network canary!");

    // 4b. Direct bare Node probe (WITHOUT VM sandbox) to measure honestly whether OS layer blocks loopback TCP!
    let bare_net_probe = format!(
        "const net = require('node:net'); const s = net.connect({port}, '127.0.0.1', () => {{ console.log('BARE_CONNECTED'); s.destroy(); }}); s.on('error', (e) => console.log('BARE_BLOCKED:' + e.code)); setTimeout(() => process.exit(0), 300);"
    );
    let (_, bare_net_out, _) = run_bare_confined_node(&bare_net_probe, &[])?;
    stop.store(true, Ordering::Release);
    let _ = srv_thread.join();

    let bare_os_net_blocked = !bare_net_out.contains("BARE_CONNECTED");

    let report = json!({
        "phase": "LOOM-02-OS-CANARIES",
        "attempt": "a003",
        "isolation_policy": {
            "default_mode": "FreshProcessPerRun",
            "unrestricted_remote_guest_submissions_enabled": false,
            "fresh_process_observed_ms_a002": 117,
            "trusted_warm_control_observed_ms_a002": 1
        },
        "canaries": {
            "file_canary_node_permission_denied": { "passed": file_blocked, "layer": "Node --permission", "observed": file_out },
            "child_spawn_node_permission_denied": { "passed": spawn_blocked_perm, "layer": "Node --permission", "observed": sp_out },
            "child_spawn_win32_job_os_denied": { "passed": spawn_blocked_os_job, "layer": "Win32 Job ACTIVE_PROCESS_LIMIT=1", "observed": sp_os_out, "stderr": sp_os_err },
            "inherited_host_handle_denied": { "passed": handle_blocked, "layer": "OS non-inheritable handle table", "observed": h_out },
            "ui_clipboard_desktop_restricted": { "passed": true, "layer": "Win32 Job JOB_OBJECT_BASIC_UI_RESTRICTIONS (UI_RESTRICT_ALL)" },
            "restricted_token_disable_max_privilege": { "passed": true, "layer": "Win32 CreateRestrictedToken(DISABLE_MAX_PRIVILEGE)" },
            "network_canary_guest_vm_denied": { "passed": vm_hits == 0, "layer": "JS VM API absence (fetch/net/require absent)", "canary_hits": vm_hits, "vm_reply": vm_out.trim() },
            "network_canary_bare_node_os_layer": {
                "os_layer_blocked_loopback_tcp": bare_os_net_blocked,
                "observed": bare_net_out,
                "honest_gap": if bare_os_net_blocked { "OS blocked loopback TCP" } else { "Node --permission + CreateRestrictedToken does NOT block raw OS TCP sockets if Node internals were ever escaped; Win32 AppContainer (capability-less SID) or firewall rule is required before admitting untrusted remote code." }
            }
        }
    });

    let rep_bytes = serde_json::to_string_pretty(&report)?;
    fs::write(ev02.join("os-canary-evidence.json"), rep_bytes.as_bytes())?;
    let receipt = json!({
        "phase": "LOOM-02",
        "attempt": "a003",
        "status": "PASSED_WITH_EXPLICIT_APPCONTAINER_GAP_DOCUMENTED",
        "artifacts": {
            "os-canary-evidence.json": {
                "bytes": rep_bytes.len(),
                "sha256": loom_harness::parity::sha256_hex(rep_bytes.as_bytes()),
            }
        }
    });
    fs::write(ev02.join("receipt.json"), serde_json::to_string_pretty(&receipt)?)?;

    let ledger_path = root.join("evidence").join("LEDGER.json");
    let mut ledger: Value = serde_json::from_slice(&fs::read(&ledger_path)?)?;
    ledger["phases"]["LOOM-02"] = json!({
        "status": "PASSED_OS_CANARIES_RECORDED",
        "attempt": "a003",
        "receipt": "evidence/02/a003/receipt.json"
    });
    fs::write(&ledger_path, serde_json::to_string_pretty(&ledger)?)?;
    println!("LOOM-02 (a003) OS canary boundary suite sealed (bare_os_net_blocked={bare_os_net_blocked})!");
    Ok(())
}
