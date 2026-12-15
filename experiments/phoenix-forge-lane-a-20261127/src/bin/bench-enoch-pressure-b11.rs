//! B11 bounded-memory stress probe.
//!
//! THE COMPLETE Enoch.txt is read once only to bind the receipt to the
//! authorized source revision. The 33 GiB logical stress stream is synthetic,
//! generated as deterministic unique blocks and consumed in fixed-size buffers; no source text,
//! parsed data, or stress payload is written to disk.

use anyhow::{ensure, Context, Result};
use crossbeam_channel::{bounded, TrySendError};
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::{
    fs::{self, OpenOptions},
    io::Write,
    path::{Path, PathBuf},
    sync::{
        atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering},
        Arc,
    },
    thread,
    time::{Duration, Instant},
};

const SOURCE_DEFAULT: &str = r"D:\phoenix-forge-enoch-bench-20261128\THE COMPLETE Enoch.txt";
const SOURCE_ID: &str = "complete-enoch-bench-20261128";
const TARGET_GIB: u64 = 33;
const CHUNK_BYTES: usize = 1024 * 1024;
const WORKERS: usize = 2;
const QUEUE_CAPACITY: usize = 8;

#[derive(Default)]
struct StressResult {
    jobs_completed: u64,
    logical_bytes_processed: u64,
    backpressure_events: u64,
    maximum_queue_depth: usize,
    digest_accumulator: u64,
    elapsed_ms: f64,
    peak_working_set_bytes: Option<u64>,
}

fn run_stress(
    target_bytes: u64,
    chunk_bytes: usize,
    worker_count: usize,
    queue_capacity: usize,
    seed: &[u8; 32],
) -> Result<StressResult> {
    ensure!(target_bytes > 0, "target workload must be nonzero");
    ensure!(
        chunk_bytes >= 8,
        "chunk buffer must fit its sequence header"
    );
    ensure!(
        worker_count > 0 && queue_capacity > 0,
        "workers and queue capacity must be nonzero"
    );
    let chunk_bytes_u64 = chunk_bytes as u64;
    let jobs = target_bytes.div_ceil(chunk_bytes_u64);
    let logical_bytes = jobs
        .checked_mul(chunk_bytes_u64)
        .context("logical byte count overflow")?;
    let (sender, receiver) = bounded::<u64>(queue_capacity);
    let completed = Arc::new(AtomicU64::new(0));
    let digest_sum = Arc::new(AtomicU64::new(0));
    let max_queue = Arc::new(AtomicUsize::new(0));
    let backpressure = Arc::new(AtomicU64::new(0));
    let stop_sampler = Arc::new(AtomicBool::new(false));
    let peak_working_set = Arc::new(AtomicU64::new(0));
    let sampler_stop = Arc::clone(&stop_sampler);
    let sampler_peak = Arc::clone(&peak_working_set);
    let sampler = thread::spawn(move || {
        while !sampler_stop.load(Ordering::Relaxed) {
            let current = current_working_set_bytes();
            if current > 0 {
                sampler_peak.fetch_max(current, Ordering::Relaxed);
            }
            thread::sleep(Duration::from_millis(100));
        }
        let current = current_working_set_bytes();
        if current > 0 {
            sampler_peak.fetch_max(current, Ordering::Relaxed);
        }
    });

    let started = Instant::now();
    thread::scope(|scope| -> Result<()> {
        for _ in 0..worker_count {
            let input = receiver.clone();
            let completed = Arc::clone(&completed);
            let digest_sum = Arc::clone(&digest_sum);
            let seed = *seed;
            scope.spawn(move || {
                let mut buffer = vec![0_u8; chunk_bytes];
                while let Ok(sequence) = input.recv() {
                    generate_block(&seed, sequence, &mut buffer);
                    let word = u64::from_le_bytes(buffer[..8].try_into().expect("block prefix"));
                    digest_sum.fetch_add(word, Ordering::Relaxed);
                    completed.fetch_add(1, Ordering::Relaxed);
                }
            });
        }
        drop(receiver);
        for sequence in 0..jobs {
            match sender.try_send(sequence) {
                Ok(()) => {}
                Err(TrySendError::Full(sequence)) => {
                    backpressure.fetch_add(1, Ordering::Relaxed);
                    max_queue.fetch_max(queue_capacity, Ordering::Relaxed);
                    sender
                        .send(sequence)
                        .context("bounded scheduler disconnected")?;
                }
                Err(TrySendError::Disconnected(_)) => {
                    anyhow::bail!("all stress workers exited early")
                }
            }
            max_queue.fetch_max(sender.len(), Ordering::Relaxed);
        }
        drop(sender);
        Ok(())
    })?;
    let elapsed_ms = started.elapsed().as_secs_f64() * 1_000.0;
    stop_sampler.store(true, Ordering::Relaxed);
    sampler
        .join()
        .map_err(|_| anyhow::anyhow!("working-set sampler panicked"))?;
    let jobs_completed = completed.load(Ordering::Relaxed);
    ensure!(
        jobs_completed == jobs,
        "processed {jobs_completed}/{jobs} stress chunks"
    );
    let maximum_queue_depth = max_queue.load(Ordering::Relaxed);
    ensure!(
        maximum_queue_depth <= queue_capacity,
        "queue exceeded configured capacity"
    );
    Ok(StressResult {
        jobs_completed,
        logical_bytes_processed: logical_bytes,
        backpressure_events: backpressure.load(Ordering::Relaxed),
        maximum_queue_depth,
        digest_accumulator: digest_sum.load(Ordering::Relaxed),
        elapsed_ms,
        peak_working_set_bytes: nonzero(peak_working_set.load(Ordering::Relaxed)),
    })
}

fn nonzero(value: u64) -> Option<u64> {
    (value != 0).then_some(value)
}

fn generate_block(seed: &[u8; 32], sequence: u64, buffer: &mut [u8]) {
    let mut hasher = blake3::Hasher::new_derive_key("phoenix-forge-b11-synthetic-stream-v2");
    hasher.update(seed);
    hasher.update(&sequence.to_le_bytes());
    hasher.finalize_xof().fill(buffer);
}

#[cfg(windows)]
fn current_working_set_bytes() -> u64 {
    use std::{ffi::c_void, mem::size_of};
    #[repr(C)]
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
    #[link(name = "Kernel32")]
    extern "system" {
        fn GetCurrentProcess() -> *mut c_void;
        fn K32GetProcessMemoryInfo(
            process: *mut c_void,
            counters: *mut ProcessMemoryCounters,
            size: u32,
        ) -> i32;
    }
    let mut counters = ProcessMemoryCounters {
        cb: size_of::<ProcessMemoryCounters>() as u32,
        page_fault_count: 0,
        peak_working_set_size: 0,
        working_set_size: 0,
        quota_peak_paged_pool_usage: 0,
        quota_paged_pool_usage: 0,
        quota_peak_non_paged_pool_usage: 0,
        quota_non_paged_pool_usage: 0,
        pagefile_usage: 0,
        peak_pagefile_usage: 0,
    };
    // SAFETY: GetCurrentProcess returns a pseudo-handle; the initialized buffer has the documented C layout.
    let ok = unsafe { K32GetProcessMemoryInfo(GetCurrentProcess(), &mut counters, counters.cb) };
    if ok == 0 {
        0
    } else {
        counters.peak_working_set_size as u64
    }
}

#[cfg(not(windows))]
fn current_working_set_bytes() -> u64 {
    0
}

#[derive(Serialize)]
struct Receipt {
    receipt_id: &'static str,
    status: &'static str,
    source_id: &'static str,
    source_bytes: u64,
    source_sha256: String,
    source_reads: u32,
    scope: &'static str,
    stress_fixture: &'static str,
    target_logical_bytes: u64,
    processed_logical_bytes: u64,
    chunk_bytes: usize,
    worker_count: usize,
    queue_capacity_items: usize,
    maximum_queue_depth: usize,
    backpressure_events: u64,
    jobs_completed: u64,
    elapsed_ms: f64,
    throughput_mib_per_second: f64,
    peak_working_set_bytes: Option<u64>,
    digest_accumulator: u64,
    parsed_source_or_stress_data_persisted: bool,
    qualification_limit: &'static str,
}

fn sha256(bytes: &[u8]) -> String {
    let mut result = String::with_capacity(64);
    for byte in Sha256::digest(bytes) {
        use std::fmt::Write as _;
        let _ = write!(result, "{byte:02x}");
    }
    result
}

fn read_source_once(path: &Path) -> Result<(u64, String)> {
    let bytes = fs::read(path)
        .with_context(|| format!("read authorized Enoch source once: {}", path.display()))?;
    Ok((bytes.len() as u64, sha256(&bytes)))
}

fn run(source: &Path, receipt_path: &Path) -> Result<()> {
    let (source_bytes, source_sha256) = read_source_once(source)?;
    let target_bytes = TARGET_GIB * 1024 * 1024 * 1024;
    let seed = *blake3::hash(source_sha256.as_bytes()).as_bytes();
    let result = run_stress(target_bytes, CHUNK_BYTES, WORKERS, QUEUE_CAPACITY, &seed)?;
    let throughput_mib_per_second =
        result.logical_bytes_processed as f64 / (1024.0 * 1024.0) / (result.elapsed_ms / 1_000.0);
    let receipt = Receipt {
        receipt_id: "PHOENIX_FORGE_ENOCH_B11_RESOURCE_PRESSURE_R3",
        status: "PASS_BOUNDED_SYNTHETIC_STREAM",
        source_id: SOURCE_ID,
        source_bytes,
        source_sha256,
        source_reads: 1,
        scope: "Enoch source hash only; no Bible or manuscript/story corpus opened",
        stress_fixture: "33 GiB logical unique deterministic synthetic XOF stream generated in 1 MiB buffers; not natural documents",
        target_logical_bytes: target_bytes,
        processed_logical_bytes: result.logical_bytes_processed,
        chunk_bytes: CHUNK_BYTES,
        worker_count: WORKERS,
        queue_capacity_items: QUEUE_CAPACITY,
        maximum_queue_depth: result.maximum_queue_depth,
        backpressure_events: result.backpressure_events,
        jobs_completed: result.jobs_completed,
        elapsed_ms: result.elapsed_ms,
        throughput_mib_per_second,
        peak_working_set_bytes: result.peak_working_set_bytes,
        digest_accumulator: result.digest_accumulator,
        parsed_source_or_stress_data_persisted: false,
        qualification_limit: "Synthetic stream generation, scheduler, and bounded working-set probe only; not a physical 33 GiB corpus read or engine parsing/NER/GPU/QPS/quality qualification.",
    };
    if let Some(parent) = receipt_path.parent() {
        fs::create_dir_all(parent)?;
    }
    let mut file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(receipt_path)
        .with_context(|| {
            format!(
                "receipt path already exists or cannot be created: {}",
                receipt_path.display()
            )
        })?;
    file.write_all(&serde_json::to_vec_pretty(&receipt)?)?;
    file.write_all(b"\n")?;
    file.sync_all()?;
    println!(
        "{}: {:.2} GiB logical synthetic stream in {:.1} ms; peak WS {:?}; receipt={}",
        receipt.status,
        result.logical_bytes_processed as f64 / (1024.0 * 1024.0 * 1024.0),
        result.elapsed_ms,
        result.peak_working_set_bytes,
        receipt_path.display()
    );
    Ok(())
}

fn main() -> Result<()> {
    let mut args = std::env::args_os().skip(1);
    let source = args
        .next()
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from(SOURCE_DEFAULT));
    let receipt = args
        .next()
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("receipts/forge-enoch-pressure-b11-r1.json"));
    ensure!(
        args.next().is_none(),
        "usage: bench-enoch-pressure-b11 [SOURCE_PATH] [RECEIPT_PATH]"
    );
    run(&source, &receipt)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn generated_blocks_are_deterministic_and_sequence_bound() {
        let seed = [9_u8; 32];
        let mut first = vec![0; 4_096];
        let mut second = vec![0; 4_096];
        let mut replay = vec![0; 4_096];
        generate_block(&seed, 7, &mut first);
        generate_block(&seed, 8, &mut second);
        generate_block(&seed, 7, &mut replay);
        assert_ne!(first, second);
        assert_eq!(first, replay);
    }

    #[test]
    fn bounded_scheduler_completes_small_stream_without_exceeding_queue() -> Result<()> {
        let result = run_stress(4 * 4_096, 4_096, 2, 2, &[1_u8; 32])?;
        assert_eq!(result.jobs_completed, 4);
        assert_eq!(result.logical_bytes_processed, 4 * 4_096);
        assert!(result.maximum_queue_depth <= 2);
        Ok(())
    }

    #[test]
    fn rejects_invalid_resource_contracts() {
        assert!(run_stress(0, 4_096, 2, 2, &[0_u8; 32]).is_err());
        assert!(run_stress(1, 7, 2, 2, &[0_u8; 32]).is_err());
        assert!(run_stress(1, 8, 0, 2, &[0_u8; 32]).is_err());
        assert!(run_stress(1, 8, 1, 0, &[0_u8; 32]).is_err());
    }
}
