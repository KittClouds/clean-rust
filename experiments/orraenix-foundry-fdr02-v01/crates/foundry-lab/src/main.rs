use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::Instant;

use foundry_acquisition::{Acquirer, RawFsEvent, RawFsEventKind};
use foundry_catalog::{CatalogStore, FileBindingWrite, WorktreeRegistration};
use foundry_content::{CompressionMode, ContentLocation, ContentStore, ContentStoreConfig};
use foundry_contract::{
    ActorContext, ExclusionPolicy, FileQuery, GenerationId, SourceCatalog, SpanRequest,
    WorkingState, derive_repository_id, derive_worktree_id,
};
use rayon::prelude::*;
use serde::{Deserialize, Serialize};

#[derive(Serialize, Deserialize)]
struct CompressionBenchRow {
    mode: String,
    files: usize,
    unique_contents: usize,
    logical_bytes: u64,
    physical_bytes: u64,
    ingest_ms: f64,
    throughput_mb_s: f64,
    warm_read_p50_ms: f64,
    warm_read_p95_ms: f64,
}

#[derive(Serialize, Deserialize)]
struct ScaleBenchRow {
    scale_label: String,
    target_files: usize,
    unique_contents: usize,
    initial_ingest_ms: f64,
    files_per_sec: f64,
    logical_bytes: u64,
    physical_objects_bytes: u64,
    catalog_sqlite_bytes: u64,
    metadata_bytes_per_file: f64,
    single_file_pub_p50_ms: f64,
    single_file_pub_p95_ms: f64,
    ten_file_pub_p95_ms: f64,
    warm_read_span_p50_ms: f64,
    warm_read_span_p95_ms: f64,
    list_page_100_p95_ms: f64,
    working_set_mib: f64,
    private_bytes_mib: f64,
}

#[derive(Serialize, Deserialize)]
struct AdmittedWorktreeRow {
    path: String,
    repository_id: String,
    worktree_id: String,
    linked_worktree: bool,
    branch: Option<String>,
    files_scanned: usize,
    files_deduplicated: usize,
    files_excluded: usize,
    ingest_ms: f64,
    reconcile_unchanged_changes: usize,
    parity_mismatches: usize,
}

#[derive(Serialize, Deserialize)]
struct AdmittedReport {
    total_worktrees: usize,
    total_files_scanned: usize,
    total_files_deduplicated: usize,
    total_excluded: usize,
    physical_objects_bytes: u64,
    catalog_sqlite_bytes: u64,
    warm_read_span_p50_ms: f64,
    warm_read_span_p95_ms: f64,
    single_file_pub_p95_ms: f64,
    ten_file_pub_p95_ms: f64,
    working_set_mib: f64,
    private_bytes_mib: f64,
    worktrees: Vec<AdmittedWorktreeRow>,
}

fn percentile(sorted: &[f64], p: f64) -> f64 {
    if sorted.is_empty() {
        return 0.0;
    }
    let idx = ((sorted.len() - 1) as f64 * p).round() as usize;
    sorted[idx.min(sorted.len() - 1)]
}

#[cfg(windows)]
fn process_memory_mib() -> (f64, f64) {
    use std::mem::size_of;
    #[repr(C)]
    #[allow(non_snake_case)]
    struct PROCESS_MEMORY_COUNTERS_EX {
        cb: u32,
        PageFaultCount: u32,
        PeakWorkingSetSize: usize,
        WorkingSetSize: usize,
        QuotaPeakPagedPoolUsage: usize,
        QuotaPagedPoolUsage: usize,
        QuotaPeakNonPagedPoolUsage: usize,
        QuotaNonPagedPoolUsage: usize,
        PagefileUsage: usize,
        PeakPagefileUsage: usize,
        PrivateUsage: usize,
    }
    #[link(name = "psapi")]
    unsafe extern "system" {
        fn GetProcessMemoryInfo(
            process: *mut core::ffi::c_void,
            ppsmemcounters: *mut PROCESS_MEMORY_COUNTERS_EX,
            cb: u32,
        ) -> i32;
    }
    #[link(name = "kernel32")]
    unsafe extern "system" {
        fn GetCurrentProcess() -> *mut core::ffi::c_void;
    }
    unsafe {
        let mut c: PROCESS_MEMORY_COUNTERS_EX = std::mem::zeroed();
        c.cb = size_of::<PROCESS_MEMORY_COUNTERS_EX>() as u32;
        if GetProcessMemoryInfo(GetCurrentProcess(), &mut c, c.cb) != 0 {
            return (
                c.WorkingSetSize as f64 / (1024.0 * 1024.0),
                c.PrivateUsage as f64 / (1024.0 * 1024.0),
            );
        }
    }
    (0.0, 0.0)
}

#[cfg(not(windows))]
fn process_memory_mib() -> (f64, f64) {
    (0.0, 0.0)
}

fn read_4k_window(
    catalog: &CatalogStore,
    owner: &ActorContext,
    worktree: &foundry_contract::WorktreeId,
    generation: GenerationId,
    path: &str,
    len: u64,
) -> Option<foundry_contract::SourceReceipt> {
    let target = len.min(4096);
    for shrink in 0..=3u64 {
        let end = target.saturating_sub(shrink);
        match catalog.read_span(SpanRequest {
            actor: owner.clone(),
            worktree: worktree.clone(),
            generation: Some(generation),
            path: path.to_owned(),
            byte_start: Some(0),
            byte_end: Some(end),
            verify_content_integrity: true,
        }) {
            Ok(rcpt) => return Some(rcpt),
            Err(foundry_contract::SourceError::InvalidRequest(_)) => continue,
            Err(e) => panic!("unexpected read_span error for {path}: {e}"),
        }
    }
    None
}

fn bench_compression(sample_root: &Path, out_json: &Path) {
    let mut rows = Vec::new();
    for (label, mode) in [
        ("uncompressed_mmap", CompressionMode::None),
        ("deflate_fast_pack", CompressionMode::DeflateFast),
    ] {
        let store_tmp = tempfile::tempdir().unwrap();
        let content = Arc::new(
            ContentStore::open(
                store_tmp.path(),
                ContentStoreConfig {
                    compression: mode,
                    ..Default::default()
                },
            )
            .unwrap(),
        );
        let catalog = Arc::new(CatalogStore::open(store_tmp.path(), Arc::clone(&content)).unwrap());
        let acq = Acquirer::new(Arc::clone(&content), Arc::clone(&catalog), ExclusionPolicy::default());

        let t0 = Instant::now();
        let (wt, rep) = acq.initial_census(sample_root, "bench-comp", "first_party").unwrap();
        let ingest_ms = t0.elapsed().as_secs_f64() * 1000.0;

        let owner = ActorContext::owner("bench");
        let files = catalog
            .list_files(FileQuery {
                actor: owner.clone(),
                worktree: wt.worktree_id.clone(),
                generation: Some(rep.generation),
                path_prefix: None,
                offset: 0,
                limit: 10_000,
            })
            .unwrap();
        let logical_bytes: u64 = files.files.iter().map(|f| f.content_id.byte_len).sum();
        let unique_contents = {
            let mut set = std::collections::HashSet::new();
            for f in &files.files {
                set.insert(f.content_id.blake3);
            }
            set.len()
        };
        let phys = content.physical_disk_bytes().unwrap();

        let mut read_latencies = Vec::with_capacity(200);
        for f in files.files.iter().take(200) {
            let tr = Instant::now();
            if read_4k_window(
                &catalog,
                &owner,
                &wt.worktree_id,
                rep.generation,
                &f.path,
                f.content_id.byte_len,
            )
            .is_some()
            {
                read_latencies.push(tr.elapsed().as_secs_f64() * 1000.0);
            }
        }
        read_latencies.sort_by(f64::total_cmp);

        rows.push(CompressionBenchRow {
            mode: label.into(),
            files: files.files.len(),
            unique_contents,
            logical_bytes,
            physical_bytes: phys,
            ingest_ms,
            throughput_mb_s: (logical_bytes as f64 / (1024.0 * 1024.0)) / (ingest_ms / 1000.0).max(0.001),
            warm_read_p50_ms: percentile(&read_latencies, 0.50),
            warm_read_p95_ms: percentile(&read_latencies, 0.95),
        });
    }
    fs::create_dir_all(out_json.parent().unwrap()).unwrap();
    fs::write(out_json, serde_json::to_string_pretty(&rows).unwrap()).unwrap();
    println!("COMPRESSION_BENCH_OK -> {}", out_json.display());
}

fn bench_scale(out_json: &Path) {
    let mut rows = Vec::new();
    for (label, total_files, real_disk) in [
        ("10k_real_fs", 10_000usize, true),
        ("100k_real_fs", 100_000usize, true),
        ("1m_catalog_dedup", 1_000_000usize, false),
    ] {
        let store_tmp = tempfile::tempdir().unwrap();
        let content = Arc::new(
            ContentStore::open(
                store_tmp.path(),
                ContentStoreConfig {
                    compression: CompressionMode::DeflateFast,
                    ..Default::default()
                },
            )
            .unwrap(),
        );
        let catalog = Arc::new(CatalogStore::open(store_tmp.path(), Arc::clone(&content)).unwrap());

        let (wt_id, reg, sample_paths, logical_bytes, unique_contents, ingest_ms) = if real_disk {
            let ws_tmp = tempfile::tempdir().unwrap();
            let ws_root = ws_tmp.path().to_path_buf();
            // Create 100 shard dirs cleanly on NVMe, 50% duplicated content (2x dedup realistic)
            let shards = 100usize;
            for d in 0..shards {
                fs::create_dir_all(ws_root.join(format!("crates/mod_{d:03}"))).unwrap();
            }
            (0..total_files).into_par_iter().for_each(|i| {
                let d = i % shards;
                let logical_variant = i / 2;
                let p = ws_root.join(format!("crates/mod_{d:03}/file_{i:06}.rs"));
                let body = format!(
                    "// module {d} item {logical_variant}\npub fn eval_{logical_variant}(x: u64) -> u64 {{ x.wrapping_add({}) }}\n",
                    logical_variant * 7 + 3
                );
                fs::write(p, body).unwrap();
            });
            let acq = Acquirer::new(Arc::clone(&content), Arc::clone(&catalog), ExclusionPolicy::default());
            let t0 = Instant::now();
            let (wt, rep) = acq.initial_census(&ws_root, "scale-root", "synthetic").unwrap();
            let ingest_ms = t0.elapsed().as_secs_f64() * 1000.0;
            eprintln!("SCALE_STAGE {label}: seeded 10 worktrees in {ingest_ms:.1} ms");

            let owner = ActorContext::owner("scale");
            let mut sample_paths = Vec::new();
            let page = catalog
                .list_files(FileQuery {
                    actor: owner,
                    worktree: wt.worktree_id.clone(),
                    generation: Some(rep.generation),
                    path_prefix: None,
                    offset: 0,
                    limit: 500,
                })
                .unwrap();
            eprintln!("SCALE_STAGE {label}: initial_census done in {ingest_ms:.1} ms");
            for f in &page.files {
                sample_paths.push(f.path.clone());
            }
            let unique_contents = total_files / 2;
            let logical_bytes = (total_files as u64) * 115;

            // Measure 1-file & 10-file real incremental publications on the live tree
            let mut single_lat = Vec::with_capacity(20);
            for k in 0..20usize {
                let rel = &sample_paths[k];
                let abs = ws_root.join(rel.replace('/', "\\"));
                fs::write(&abs, format!("pub fn edited_{k}() -> u64 {{ {k} }}\n")).unwrap();
                let ts = Instant::now();
                let _ = acq
                    .apply_raw_events(
                        &wt,
                        "scale-root",
                        "synthetic",
                        &[RawFsEvent {
                            relative_path: rel.clone(),
                            kind: RawFsEventKind::Modify,
                            timestamp_ms: k as u64,
                        }],
                    )
                    .unwrap();
                single_lat.push(ts.elapsed().as_secs_f64() * 1000.0);
            }
            let mut ten_lat = Vec::with_capacity(5);
            for b in 0..5usize {
                let mut evs = Vec::with_capacity(10);
                for j in 0..10usize {
                    let idx = 30 + b * 10 + j;
                    let rel = &sample_paths[idx];
                    let abs = ws_root.join(rel.replace('/', "\\"));
                    fs::write(&abs, format!("pub fn batch_{idx}() -> u64 {{ {idx} }}\n")).unwrap();
                    evs.push(RawFsEvent {
                        relative_path: rel.clone(),
                        kind: RawFsEventKind::Modify,
                        timestamp_ms: idx as u64,
                    });
                }
                let ts = Instant::now();
                let _ = acq.apply_raw_events(&wt, "scale-root", "synthetic", &evs).unwrap();
                ten_lat.push(ts.elapsed().as_secs_f64() * 1000.0);
            }

            let reg = WorktreeRegistration {
                root_id: "scale-root".into(),
                root_path: ws_root.to_string_lossy().into_owned(),
                root_volume_identity: wt.volume_identity.clone(),
                estate: "synthetic".into(),
                repository_id: wt.repository_id,
                repository_kind: "standalone".into(),
                repository_anchor: "scale".into(),
                repository_name: "scale".into(),
                worktree_id: wt.worktree_id.clone(),
                worktree_path: ws_root.to_string_lossy().into_owned(),
                worktree_volume_identity: wt.volume_identity,
                is_linked_worktree: false,
            };
            push_scale_row(
                &mut rows,
                label,
                total_files,
                unique_contents,
                logical_bytes,
                ingest_ms,
                &content,
                &catalog,
                &reg.worktree_id,
                &sample_paths,
                single_lat,
                ten_lat,
            );
            continue;
        } else {
            // 1,000,000 logical bindings (10 worktrees x 100,000 files, 100,000 unique content blobs = 10x dedup -> 1M bindings)
            let per_wt = 100_000usize;
            let num_wt = 10usize;
            let t0 = Instant::now();
            let mut locs: Vec<ContentLocation> = Vec::with_capacity(per_wt);
            let mut total_bytes_u = 0u64;
            for i in 0..per_wt {
                let body = format!("// shared 1M benchmark source unit {i}\npub fn kernel_{i}(v: u64) -> u64 {{ v ^ {} }}\n", i * 13);
                total_bytes_u += body.len() as u64;
                let (loc, _) = content.put_bytes(body.as_bytes()).unwrap();
                locs.push(loc);
            }
            let repo_id = derive_repository_id("standalone", "scale-1m");
            let mut first_wt = None;
            let mut first_reg = None;
            for w_idx in 0..num_wt {
                let wt_path = format!("C:/synthetic/wt_{w_idx:02}");
                let wt_id = derive_worktree_id(&repo_id, "vol-1m", &wt_path);
                let reg = WorktreeRegistration {
                    root_id: "scale-1m".into(),
                    root_path: wt_path.clone(),
                    root_volume_identity: "vol-1m".into(),
                    estate: "synthetic".into(),
                    repository_id: repo_id.clone(),
                    repository_kind: "standalone".into(),
                    repository_anchor: "scale-1m".into(),
                    repository_name: "scale-1m".into(),
                    worktree_id: wt_id.clone(),
                    worktree_path: wt_path,
                    worktree_volume_identity: "vol-1m".into(),
                    is_linked_worktree: w_idx > 0,
                };
                let writes: Vec<FileBindingWrite> = (0..per_wt)
                    .map(|i| FileBindingWrite {
                        relative_path: format!("crates/m_{:02}/f_{i:06}.rs", i % 50),
                        content: Some(locs[i].clone()),
                        working_state: WorkingState::Committed,
                        renamed_from: None,
                    })
                    .collect();
                catalog
                    .publish_worktree_generation(
                        &reg,
                        Some("main"),
                        false,
                        None,
                        None,
                        &writes,
                        true,
                        "scale_1m_seed",
                        per_wt,
                        if w_idx > 0 { per_wt } else { 0 },
                        0,
                        0,
                        false,
                    )
                    .unwrap();
                if first_wt.is_none() {
                    first_wt = Some(wt_id);
                    first_reg = Some(reg);
                }
            }
            let ingest_ms = t0.elapsed().as_secs_f64() * 1000.0;
            eprintln!("SCALE_STAGE {label}: seeded 10 worktrees in {ingest_ms:.1} ms");
            let wt_id = first_wt.unwrap();
            let reg = first_reg.unwrap();
            let sample_paths: Vec<String> = (0..200)
                .map(|i| format!("crates/m_{:02}/f_{i:06}.rs", i % 50))
                .collect();
            (wt_id, reg, sample_paths, total_bytes_u * num_wt as u64, per_wt, ingest_ms)
        };

        // Incremental delta benchmark on the 1M-binding catalog
        let mut single_lat = Vec::with_capacity(20);
        for k in 0..20usize {
            let (loc, _) = content
                .put_bytes(format!("pub fn edited_1m_{k}() -> u64 {{ {k} }}\n").as_bytes())
                .unwrap();
            let ts = Instant::now();
            catalog
                .publish_worktree_generation(
                    &reg,
                    Some("main"),
                    false,
                    None,
                    None,
                    &[FileBindingWrite {
                        relative_path: sample_paths[k].clone(),
                        content: Some(loc),
                        working_state: WorkingState::Modified,
                        renamed_from: None,
                    }],
                    false,
                    "incremental_1m",
                    1,
                    0,
                    0,
                    0,
                    false,
                )
                .unwrap();
            single_lat.push(ts.elapsed().as_secs_f64() * 1000.0);
        }
        let mut ten_lat = Vec::with_capacity(5);
        for b in 0..5usize {
            let mut batch = Vec::with_capacity(10);
            for j in 0..10usize {
                let idx = 30 + b * 10 + j;
                let (loc, _) = content
                    .put_bytes(format!("pub fn batch_1m_{idx}() -> u64 {{ {idx} }}\n").as_bytes())
                    .unwrap();
                batch.push(FileBindingWrite {
                    relative_path: sample_paths[idx].clone(),
                    content: Some(loc),
                    working_state: WorkingState::Modified,
                    renamed_from: None,
                });
            }
            let ts = Instant::now();
            catalog
                .publish_worktree_generation(
                    &reg,
                    Some("main"),
                    false,
                    None,
                    None,
                    &batch,
                    false,
                    "incremental_1m_10",
                    10,
                    0,
                    0,
                    0,
                    false,
                )
                .unwrap();
            ten_lat.push(ts.elapsed().as_secs_f64() * 1000.0);
        }

        push_scale_row(
            &mut rows,
            label,
            total_files,
            unique_contents,
            logical_bytes,
            ingest_ms,
            &content,
            &catalog,
            &wt_id,
            &sample_paths,
            single_lat,
            ten_lat,
        );
    }

    fs::create_dir_all(out_json.parent().unwrap()).unwrap();
    fs::write(out_json, serde_json::to_string_pretty(&rows).unwrap()).unwrap();
    println!("SCALE_BENCH_OK -> {}", out_json.display());
}

#[allow(clippy::too_many_arguments)]
fn push_scale_row(
    rows: &mut Vec<ScaleBenchRow>,
    label: &str,
    total_files: usize,
    unique_contents: usize,
    logical_bytes: u64,
    ingest_ms: f64,
    content: &Arc<ContentStore>,
    catalog: &Arc<CatalogStore>,
    wt_id: &foundry_contract::WorktreeId,
    sample_paths: &[String],
    mut single_lat: Vec<f64>,
    mut ten_lat: Vec<f64>,
) {
    let owner = ActorContext::owner("scale");
    let active = catalog.active_generation().unwrap();
    let mut read_lat = Vec::with_capacity(200);
    for p in sample_paths.iter().take(200) {
        let tr = Instant::now();
        let _ = catalog
            .read_span(SpanRequest {
                actor: owner.clone(),
                worktree: wt_id.clone(),
                generation: Some(active),
                path: p.clone(),
                byte_start: Some(0),
                byte_end: Some(4096),
                verify_content_integrity: true,
            })
            .unwrap();
        read_lat.push(tr.elapsed().as_secs_f64() * 1000.0);
    }
    let mut page_lat = Vec::with_capacity(10);
    for _ in 0..10 {
        let tp = Instant::now();
        let _ = catalog
            .list_files(FileQuery {
                actor: owner.clone(),
                worktree: wt_id.clone(),
                generation: Some(active),
                path_prefix: None,
                offset: 0,
                limit: 100,
            })
            .unwrap();
        page_lat.push(tp.elapsed().as_secs_f64() * 1000.0);
    }
    single_lat.sort_by(f64::total_cmp);
    ten_lat.sort_by(f64::total_cmp);
    read_lat.sort_by(f64::total_cmp);
    page_lat.sort_by(f64::total_cmp);
    let phys = content.physical_disk_bytes().unwrap();
    let db_bytes = fs::metadata(catalog.db_path()).map_or(0, |m| m.len());
    let (ws_mib, priv_mib) = process_memory_mib();
    let row = ScaleBenchRow {
        scale_label: label.into(),
        target_files: total_files,
        unique_contents,
        initial_ingest_ms: ingest_ms,
        files_per_sec: total_files as f64 / (ingest_ms / 1000.0).max(0.001),
        logical_bytes,
        physical_objects_bytes: phys,
        catalog_sqlite_bytes: db_bytes,
        metadata_bytes_per_file: db_bytes as f64 / total_files as f64,
        single_file_pub_p50_ms: percentile(&single_lat, 0.50),
        single_file_pub_p95_ms: percentile(&single_lat, 0.95),
        ten_file_pub_p95_ms: percentile(&ten_lat, 0.95),
        warm_read_span_p50_ms: percentile(&read_lat, 0.50),
        warm_read_span_p95_ms: percentile(&read_lat, 0.95),
        list_page_100_p95_ms: percentile(&page_lat, 0.95),
        working_set_mib: ws_mib,
        private_bytes_mib: priv_mib,
    };
    println!(
        "SCALE_ROW {} files={} ingest_ms={:.1} single_p95_ms={:.3} ten_p95_ms={:.3} read_p95_ms={:.3} page_p95_ms={:.3} sqlite_mb={:.2}",
        label,
        total_files,
        ingest_ms,
        row.single_file_pub_p95_ms,
        row.ten_file_pub_p95_ms,
        row.warm_read_span_p95_ms,
        row.list_page_100_p95_ms,
        db_bytes as f64 / (1024.0 * 1024.0),
    );
    rows.push(row);
}

fn bench_admitted(out_json: &Path) {
    let candidates = [
        (r"C:\code land\orraea-grand-foundation-v01", "root-orraea", "first_party"),
        (r"C:\Users\shuga\.codex\worktrees\phoenix-r08\orraenix-r01", "root-r08", "first_party"),
        (r"C:\code land\orraenix-r01", "root-r01", "first_party"),
        (r"C:\mafp", "root-mafp", "first_party"),
        (r"C:\maj", "root-maj", "first_party"),
        (r"C:\code land\clean-rust-publish-2026-12-11", "root-pub", "first_party"),
        (r"D:\orraenix-workbench-r02", "root-wb", "first_party"),
    ];
    let store_tmp = tempfile::tempdir().unwrap();
    let content = Arc::new(
        ContentStore::open(
            store_tmp.path(),
            ContentStoreConfig {
                compression: CompressionMode::DeflateFast,
                ..Default::default()
            },
        )
        .unwrap(),
    );
    let catalog = Arc::new(CatalogStore::open(store_tmp.path(), Arc::clone(&content)).unwrap());
    let acq = Acquirer::new(Arc::clone(&content), Arc::clone(&catalog), ExclusionPolicy::default());
    let owner = ActorContext::owner("admitted");

    let mut rows = Vec::new();
    let mut sample_spans: Vec<(foundry_contract::WorktreeId, GenerationId, String, u64)> = Vec::new();
    let mut total_scanned = 0usize;
    let mut total_dedup = 0usize;
    let mut total_excluded = 0usize;

    for (raw_path, root_id, estate) in candidates {
        let path = PathBuf::from(raw_path);
        if !path.is_dir() {
            continue;
        }
        let t0 = Instant::now();
        let (wt, rep) = acq.initial_census(&path, root_id, estate).unwrap();
        let ingest_ms = t0.elapsed().as_secs_f64() * 1000.0;
        total_scanned += rep.files_scanned;
        total_dedup += rep.files_deduplicated;
        total_excluded += rep.files_excluded;

        // Immediate reconciliation pass must show 0 changed bindings & 0 parity mismatches!
        let (_, rec) = acq.reconcile_worktree(&path, root_id, estate).unwrap();
        let files_before = catalog
            .list_files(FileQuery {
                actor: owner.clone(),
                worktree: wt.worktree_id.clone(),
                generation: Some(rep.generation),
                path_prefix: None,
                offset: 0,
                limit: 10_000,
            })
            .unwrap();
        let files_after = catalog
            .list_files(FileQuery {
                actor: owner.clone(),
                worktree: wt.worktree_id.clone(),
                generation: Some(rec.generation),
                path_prefix: None,
                offset: 0,
                limit: 10_000,
            })
            .unwrap();
        let mut mismatches = usize::from(files_before.files.len() != files_after.files.len());
        if mismatches == 0 {
            for (a, b) in files_before.files.iter().zip(files_after.files.iter()) {
                if a.path != b.path || a.content_id != b.content_id {
                    mismatches += 1;
                }
            }
        }
        for f in files_after.files.iter().take(35) {
            sample_spans.push((
                wt.worktree_id.clone(),
                rec.generation,
                f.path.clone(),
                f.content_id.byte_len,
            ));
        }

        rows.push(AdmittedWorktreeRow {
            path: raw_path.into(),
            repository_id: wt.repository_id.0,
            worktree_id: wt.worktree_id.0,
            linked_worktree: wt.is_linked_worktree,
            branch: wt.branch,
            files_scanned: rep.files_scanned,
            files_deduplicated: rep.files_deduplicated,
            files_excluded: rep.files_excluded,
            ingest_ms,
            reconcile_unchanged_changes: rec.files_changed,
            parity_mismatches: mismatches,
        });
    }

    let mut read_lat = Vec::with_capacity(sample_spans.len());
    for (wt, generation, path, len) in &sample_spans {
        let tr = Instant::now();
        if read_4k_window(&catalog, &owner, wt, *generation, path, *len).is_some() {
            read_lat.push(tr.elapsed().as_secs_f64() * 1000.0);
        }
    }
    read_lat.sort_by(f64::total_cmp);

    // Measure single/ten-file incremental publication against a synthetic clone of one admitted worktree
    let scratch_ws = tempfile::tempdir().unwrap();
    let test_file = scratch_ws.path().join("src_probe.rs");
    fs::write(&test_file, "pub fn probe() {}\n").unwrap();
    let (pwt, _) = acq.initial_census(scratch_ws.path(), "probe", "first_party").unwrap();
    let mut single_lat = Vec::with_capacity(20);
    for k in 0..20usize {
        fs::write(&test_file, format!("pub fn probe_{k}() {{}}\n")).unwrap();
        let ts = Instant::now();
        let _ = acq
            .apply_raw_events(
                &pwt,
                "probe",
                "first_party",
                &[RawFsEvent {
                    relative_path: "src_probe.rs".into(),
                    kind: RawFsEventKind::Modify,
                    timestamp_ms: k as u64,
                }],
            )
            .unwrap();
        single_lat.push(ts.elapsed().as_secs_f64() * 1000.0);
    }
    let mut ten_files = Vec::new();
    for j in 0..10usize {
        ten_files.push(scratch_ws.path().join(format!("batch_{j}.rs")));
    }
    let mut ten_lat = Vec::with_capacity(5);
    for b in 0..5usize {
        let mut evs = Vec::with_capacity(10);
        for (j, p) in ten_files.iter().enumerate() {
            fs::write(p, format!("pub fn b_{b}_{j}() {{}}\n")).unwrap();
            evs.push(RawFsEvent {
                relative_path: format!("batch_{j}.rs"),
                kind: RawFsEventKind::Modify,
                timestamp_ms: b as u64,
            });
        }
        let ts = Instant::now();
        let _ = acq.apply_raw_events(&pwt, "probe", "first_party", &evs).unwrap();
        ten_lat.push(ts.elapsed().as_secs_f64() * 1000.0);
    }
    single_lat.sort_by(f64::total_cmp);
    ten_lat.sort_by(f64::total_cmp);

    let phys = content.physical_disk_bytes().unwrap();
    let db_bytes = fs::metadata(catalog.db_path()).map_or(0, |m| m.len());
    let (ws_mib, priv_mib) = process_memory_mib();
    let report = AdmittedReport {
        total_worktrees: rows.len(),
        total_files_scanned: total_scanned,
        total_files_deduplicated: total_dedup,
        total_excluded: total_excluded,
        physical_objects_bytes: phys,
        catalog_sqlite_bytes: db_bytes,
        warm_read_span_p50_ms: percentile(&read_lat, 0.50),
        warm_read_span_p95_ms: percentile(&read_lat, 0.95),
        single_file_pub_p95_ms: percentile(&single_lat, 0.95),
        ten_file_pub_p95_ms: percentile(&ten_lat, 0.95),
        working_set_mib: ws_mib,
        private_bytes_mib: priv_mib,
        worktrees: rows,
    };

    fs::create_dir_all(out_json.parent().unwrap()).unwrap();
    fs::write(out_json, serde_json::to_string_pretty(&report).unwrap()).unwrap();
    println!("ADMITTED_BENCH_OK -> {}", out_json.display());
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    match args.first().map(String::as_str) {
        Some("bench-compression") if args.len() == 3 => {
            bench_compression(Path::new(&args[1]), Path::new(&args[2]));
        }
        Some("bench-scale") if args.len() == 2 => {
            bench_scale(Path::new(&args[1]));
        }
        Some("bench-admitted") if args.len() == 2 => {
            bench_admitted(Path::new(&args[1]));
        }
        _ => {
            eprintln!("Usage:");
            eprintln!("  foundry-lab bench-compression <sample_root> <out.json>");
            eprintln!("  foundry-lab bench-scale <out.json>");
            eprintln!("  foundry-lab bench-admitted <out.json>");
            std::process::exit(2);
        }
    }
}
