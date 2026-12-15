use std::collections::BTreeMap;
use std::ffi::c_void;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::thread::{self, JoinHandle};

use foundry_first_breath::compute_space_id;
use phoenix_embed_wire::{
    Dim, HEADER_LEN, HandshakeReply, HealthReply, HealthState, Reply, Request,
    SpaceId, decode_request, encode_reply,
};
use windows_sys::Win32::Foundation::{CloseHandle, ERROR_PIPE_CONNECTED, GetLastError, HANDLE, INVALID_HANDLE_VALUE};
use windows_sys::Win32::Storage::FileSystem::{FlushFileBuffers, PIPE_ACCESS_DUPLEX, ReadFile, WriteFile};
use windows_sys::Win32::System::Pipes::{
    ConnectNamedPipe, CreateNamedPipeW, DisconnectNamedPipe, PIPE_READMODE_BYTE, PIPE_TYPE_BYTE,
    PIPE_WAIT,
};

#[derive(Clone, Debug, Default)]
pub struct ProviderStatsSnapshot {
    pub encoded_counts_by_text: BTreeMap<String, usize>,
    pub total_batch_calls: u64,
    pub total_query_calls: u64,
    pub total_handshake_calls: u64,
}

/// Real disposable Windows Named Pipe 768-dim provider implementing the exact `phoenix-embed-wire`
/// framing and passport (`SPACE_DOMAIN`) contract for Stage 11-08 unattended semantic recovery tests.
pub struct DisposableJinaPipeServer {
    pub pipe_name: String,
    pub pipe_path: String,
    pub space_id: SpaceId,
    pub passport_json: String,
    running: Arc<AtomicBool>,
    encoded_counts: Arc<Mutex<BTreeMap<String, usize>>>,
    batch_calls: Arc<AtomicU64>,
    query_calls: Arc<AtomicU64>,
    handshake_calls: Arc<AtomicU64>,
    thread: Option<JoinHandle<()>>,
}

impl DisposableJinaPipeServer {
    pub fn start(pipe_name: &str) -> Self {
        let passport_json = serde_json::json!({
            "producer_id": "disposable-jina-v5-768-test",
            "configuration_sha256": "1111111122222222333333334444444455555555666666667777777788888888",
            "dimension": 768,
            "metric": "inner_product_f32",
            "normalization": "unit_l2",
            "role": "document_and_query"
        })
        .to_string();
        let space_bytes = compute_space_id(&passport_json);
        let space_id = SpaceId(space_bytes);
        let pipe_path = format!(r"\\.\pipe\{pipe_name}");

        let running = Arc::new(AtomicBool::new(true));
        let encoded_counts = Arc::new(Mutex::new(BTreeMap::new()));
        let batch_calls = Arc::new(AtomicU64::new(0));
        let query_calls = Arc::new(AtomicU64::new(0));
        let handshake_calls = Arc::new(AtomicU64::new(0));

        let r_flag = Arc::clone(&running);
        let p_path = pipe_path.clone();
        let p_json = passport_json.clone();
        let ec = Arc::clone(&encoded_counts);
        let bc = Arc::clone(&batch_calls);
        let qc = Arc::clone(&query_calls);
        let hc = Arc::clone(&handshake_calls);

        let handle = thread::spawn(move || {
            let wide: Vec<u16> = p_path.encode_utf16().chain(std::iter::once(0)).collect();
            while r_flag.load(Ordering::SeqCst) {
                unsafe {
                    let h: HANDLE = CreateNamedPipeW(
                        wide.as_ptr(),
                        PIPE_ACCESS_DUPLEX,
                        PIPE_TYPE_BYTE | PIPE_READMODE_BYTE | PIPE_WAIT,
                        4,
                        1024 * 1024,
                        1024 * 1024,
                        1000,
                        std::ptr::null(),
                    );
                    if h == INVALID_HANDLE_VALUE {
                        thread::sleep(std::time::Duration::from_millis(20));
                        continue;
                    }
                    let connected = ConnectNamedPipe(h, std::ptr::null_mut());
                    if connected == 0 && GetLastError() != ERROR_PIPE_CONNECTED {
                        CloseHandle(h);
                        continue;
                    }
                    if !r_flag.load(Ordering::SeqCst) {
                        DisconnectNamedPipe(h);
                        CloseHandle(h);
                        break;
                    }
                    handle_pipe_connection(h, space_id, &p_json, &ec, &bc, &qc, &hc);
                    FlushFileBuffers(h);
                    DisconnectNamedPipe(h);
                    CloseHandle(h);
                }
            }
        });

        // Wait briefly so CreateNamedPipeW has bound its first instance before returning
        thread::sleep(std::time::Duration::from_millis(40));

        Self {
            pipe_name: pipe_name.to_owned(),
            pipe_path,
            space_id,
            passport_json,
            running,
            encoded_counts,
            batch_calls,
            query_calls,
            handshake_calls,
            thread: Some(handle),
        }
    }

    pub fn stats(&self) -> ProviderStatsSnapshot {
        ProviderStatsSnapshot {
            encoded_counts_by_text: self.encoded_counts.lock().unwrap().clone(),
            total_batch_calls: self.batch_calls.load(Ordering::Relaxed),
            total_query_calls: self.query_calls.load(Ordering::Relaxed),
            total_handshake_calls: self.handshake_calls.load(Ordering::Relaxed),
        }
    }

    pub fn stop(mut self) {
        self.running.store(false, Ordering::SeqCst);
        // Wake blocking ConnectNamedPipe cleanly via a quick dummy open!
        let _ = std::fs::OpenOptions::new()
            .read(true)
            .write(true)
            .open(&self.pipe_path);
        if let Some(h) = self.thread.take() {
            let _ = h.join();
        }
    }
}

unsafe fn read_exact_handle(h: HANDLE, buf: &mut [u8]) -> bool {
    let mut off = 0usize;
    while off < buf.len() {
        let mut n = 0u32;
        let ok = unsafe {
            ReadFile(
                h,
                buf[off..].as_mut_ptr(),
                (buf.len() - off) as u32,
                &mut n,
                std::ptr::null_mut(),
            )
        };
        if ok == 0 || n == 0 {
            return false;
        }
        off += n as usize;
    }
    true
}

unsafe fn write_all_handle(h: HANDLE, buf: &[u8]) -> bool {
    let mut off = 0usize;
    while off < buf.len() {
        let mut n = 0u32;
        let ok = unsafe {
            WriteFile(
                h,
                buf[off..].as_ptr() as *const c_void as *const u8,
                (buf.len() - off) as u32,
                &mut n,
                std::ptr::null_mut(),
            )
        };
        if ok == 0 || n == 0 {
            return false;
        }
        off += n as usize;
    }
    true
}

fn deterministic_768_unit_vec(text: &str) -> Vec<f32> {
    let mut v = Vec::with_capacity(768);
    let mut sq_sum = 0.0f64;
    let hash = blake3::hash(text.as_bytes());
    let seed = hash.as_bytes();
    for i in 0..768usize {
        let b0 = seed[i % 32] as f32;
        let b1 = seed[(i * 7 + 3) % 32] as f32;
        // Inject strong token-overlap signal + deterministic salt so semantic ranking matches cold rebuilds identically!
        let tok_boost = if text.to_ascii_lowercase().contains("recovery") && i < 64 {
            3.0
        } else {
            0.0
        };
        let val = ((b0 - 127.5) * 0.01 + (b1 - 127.5) * 0.005) + tok_boost;
        sq_sum += (val as f64) * (val as f64);
        v.push(val);
    }
    let norm = sq_sum.sqrt().max(1e-6) as f32;
    for x in &mut v {
        *x /= norm;
    }
    v
}

unsafe fn handle_pipe_connection(
    h: HANDLE,
    space_id: SpaceId,
    passport_json: &str,
    encoded_counts: &Arc<Mutex<BTreeMap<String, usize>>>,
    batch_calls: &Arc<AtomicU64>,
    query_calls: &Arc<AtomicU64>,
    handshake_calls: &Arc<AtomicU64>,
) {
    loop {
        let mut hdr = [0u8; HEADER_LEN];
        if unsafe { !read_exact_handle(h, &mut hdr) } {
            break;
        }
        let declared = u32::from_le_bytes(hdr[16..20].try_into().unwrap()) as usize;
        if declared > 8 * 1024 * 1024 {
            break;
        }
        let mut frame = hdr.to_vec();
        frame.resize(HEADER_LEN + declared, 0);
        if declared > 0 && unsafe { !read_exact_handle(h, &mut frame[HEADER_LEN..]) } {
            break;
        }
        let Ok((req_id, req)) = decode_request(&frame) else {
            break;
        };
        let req_opcode = req.opcode();
        let reply = match req {
            Request::Handshake { .. } => {
                handshake_calls.fetch_add(1, Ordering::Relaxed);
                Reply::Handshake(HandshakeReply {
                    space_id,
                    ep_kind: "disposable_mock_768".into(),
                    passport: passport_json.to_owned(),
                })
            }
            Request::Health => Reply::Health(HealthReply {
                state: HealthState::Warm,
                ep_kind: "disposable_mock_768".into(),
                vram_mib: 0,
                graph_hits: 0,
                last_load_ms: 0,
            }),
            Request::EmbedQuery { text, .. } => {
                query_calls.fetch_add(1, Ordering::Relaxed);
                Reply::EmbedQuery {
                    vector: deterministic_768_unit_vec(&text),
                }
            }
            Request::EmbedBatch { items, .. } => {
                batch_calls.fetch_add(1, Ordering::Relaxed);
                let mut map = encoded_counts.lock().unwrap();
                let mut values = Vec::with_capacity(items.len() * 768);
                for it in &items {
                    *map.entry(it.clone()).or_insert(0) += 1;
                    values.extend_from_slice(&deterministic_768_unit_vec(it));
                }
                Reply::EmbedBatch {
                    dim: Dim::from_u32(768).unwrap(),
                    values,
                }
            }
            Request::EvictVram => Reply::EvictVram,
        };
        if let Ok(encoded) = encode_reply(req_opcode, req_id, &reply) {
            if unsafe { !write_all_handle(h, &encoded) } {
                break;
            }
        }
    }
}
