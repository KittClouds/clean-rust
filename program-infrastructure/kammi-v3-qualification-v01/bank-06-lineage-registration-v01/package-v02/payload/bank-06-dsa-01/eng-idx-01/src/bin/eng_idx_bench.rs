//! Standalone benchmark comparing Direct Scan vs Transient Index vs Persistent Content-Addressed Index.
use eng_idx_01::sectionizer::extract_sections;
use eng_idx_01::snapshot::SnapshotRegistry;
use eng_idx_01::{ImmutableSourceRef, QueryRevision};
use serde::Serialize;
use std::time::Instant;

#[derive(Serialize)]
struct BenchRow {
    query_count_q: usize,
    revision_churn_r: usize,
    direct_scan_ms: f64,
    transient_index_ms: f64,
    persistent_build_ms: f64,
    persistent_lookup_ms: f64,
    persistent_materialize_ms: f64,
    persistent_maint_gc_ms: f64,
    persistent_total_ms: f64,
    persistent_disk_bytes: usize,
}

#[derive(Serialize)]
struct BenchReport {
    schema: &'static str,
    doc_bytes: usize,
    doc_sections: usize,
    rows: Vec<BenchRow>,
    crossover_q_vs_direct: Option<usize>,
    crossover_q_vs_transient: Option<usize>,
}

fn generate_bench_doc(sections_n: usize, seed_rev: u64) -> Vec<u8> {
    let mut s = String::with_capacity(sections_n * 220);
    s.push_str("# Benchmark Multi-Section Corpus\n\n");
    for i in 0..sections_n {
        s.push_str(&format!(
            "## Section {i} Rev {seed_rev}\n\nParagraph {i} analyzes `op_sync_alpha` telemetry metric_A{} and parity check {}.\n\n",
            i % 19,
            (i + seed_rev as usize) % 7
        ));
    }
    s.push_str("## Next\n\nVERDICT: superseded by cut v9.\n");
    s.into_bytes()
}

fn direct_linear_scan(raw: &[u8], query: &str) -> usize {
    let text = std::str::from_utf8(raw).expect("utf8");
    let q_low = query.to_ascii_lowercase();
    let mut matches = 0usize;
    for line in text.lines() {
        if line.to_ascii_lowercase().contains(&q_low) || line.contains("VERDICT:") || line.starts_with("## Next") {
            matches += 1;
        }
    }
    matches
}

fn main() {
    let base_raw = generate_bench_doc(1200, 1);
    let n_sec = extract_sections(&base_raw).unwrap().len();
    let temp_dir = std::env::temp_dir().join("eng_idx_01_bench_store");
    let _ = std::fs::remove_dir_all(&temp_dir);

    let queries = ["op_sync_alpha", "parity", "metric_A3", "superseded", "telemetry", "Section 500"];
    let mut rows = Vec::new();
    let mut crossover_direct = None;
    let mut crossover_transient = None;

    for &q in &[1_usize, 2, 4, 8, 16, 32] {
        // 1. Direct scan Q times
        let t_d = Instant::now();
        let mut sink = 0usize;
        for i in 0..q {
            sink += direct_linear_scan(&base_raw, queries[i % queries.len()]);
        }
        std::hint::black_box(sink);
        let direct_ms = t_d.elapsed().as_secs_f64() * 1000.0;

        // 2. Transient index rebuilt on each query
        let t_tr = Instant::now();
        for i in 0..q {
            let mut reg = SnapshotRegistry::default();
            let src = ImmutableSourceRef { source_id: "bench_doc", raw_bytes: &base_raw };
            reg.build_and_publish(&src, 1, None).unwrap();
            let (sp, _, _, _) = reg.query(1, QueryRevision::Current, &src, queries[i % queries.len()], 3, true).unwrap();
            std::hint::black_box(sp.len());
        }
        let transient_ms = t_tr.elapsed().as_secs_f64() * 1000.0;

        // 3. Persistent index built once + Q lookups
        let mut p_reg = SnapshotRegistry::default();
        let src = ImmutableSourceRef { source_id: "bench_doc", raw_bytes: &base_raw };
        let (_, build_ms, disk_b) = p_reg.build_and_publish(&src, 1, Some(&temp_dir)).unwrap();
        let mut tot_look = 0.0;
        let mut tot_mat = 0.0;
        for i in 0..q {
            let (sp, _, l_ms, m_ms) = p_reg.query(1, QueryRevision::Current, &src, queries[i % queries.len()], 3, true).unwrap();
            std::hint::black_box(sp.len());
            tot_look += l_ms;
            tot_mat += m_ms;
        }
        let pers_total = build_ms + tot_look + tot_mat;
        if crossover_direct.is_none() && pers_total < direct_ms {
            crossover_direct = Some(q);
        }
        if crossover_transient.is_none() && pers_total < transient_ms {
            crossover_transient = Some(q);
        }

        rows.push(BenchRow {
            query_count_q: q,
            revision_churn_r: 0,
            direct_scan_ms: (direct_ms * 1000.0).round() / 1000.0,
            transient_index_ms: (transient_ms * 1000.0).round() / 1000.0,
            persistent_build_ms: (build_ms * 1000.0).round() / 1000.0,
            persistent_lookup_ms: (tot_look * 1000.0).round() / 1000.0,
            persistent_materialize_ms: (tot_mat * 1000.0).round() / 1000.0,
            persistent_maint_gc_ms: 0.0,
            persistent_total_ms: (pers_total * 1000.0).round() / 1000.0,
            persistent_disk_bytes: disk_b,
        });
    }

    // Also measure revision churn R in {1, 4, 16} at Q=8
    for &r in &[1_usize, 4, 16] {
        let mut p_reg = SnapshotRegistry::default();
        let mut build_tot = 0.0;
        let mut maint_tot = 0.0;
        let mut last_bytes = Vec::new();
        let mut disk_b = 0usize;
        for rev in 1..=(r as u64 + 1) {
            last_bytes = generate_bench_doc(1200, rev);
            let src = ImmutableSourceRef { source_id: "bench_churn", raw_bytes: &last_bytes };
            let (_, b_ms, db) = p_reg.build_and_publish(&src, rev, Some(&temp_dir)).unwrap();
            disk_b = db;
            if rev == 1 {
                build_tot = b_ms;
            } else {
                let t_gc = Instant::now();
                p_reg.prune_before("bench_churn", rev);
                maint_tot += b_ms + t_gc.elapsed().as_secs_f64() * 1000.0;
            }
        }
        let src_last = ImmutableSourceRef { source_id: "bench_churn", raw_bytes: &last_bytes };
        let mut look = 0.0;
        let mut mat = 0.0;
        for i in 0..8 {
            let (_, _, lm, mm) = p_reg.query((r + 1) as u64, QueryRevision::Current, &src_last, queries[i % queries.len()], 3, true).unwrap();
            look += lm;
            mat += mm;
        }
        let d_ms = {
            let t0 = Instant::now();
            for i in 0..8 {
                std::hint::black_box(direct_linear_scan(&last_bytes, queries[i % queries.len()]));
            }
            t0.elapsed().as_secs_f64() * 1000.0
        };
        rows.push(BenchRow {
            query_count_q: 8,
            revision_churn_r: r,
            direct_scan_ms: (d_ms * 1000.0).round() / 1000.0,
            transient_index_ms: 0.0,
            persistent_build_ms: (build_tot * 1000.0).round() / 1000.0,
            persistent_lookup_ms: (look * 1000.0).round() / 1000.0,
            persistent_materialize_ms: (mat * 1000.0).round() / 1000.0,
            persistent_maint_gc_ms: (maint_tot * 1000.0).round() / 1000.0,
            persistent_total_ms: ((build_tot + look + mat + maint_tot) * 1000.0).round() / 1000.0,
            persistent_disk_bytes: disk_b,
        });
    }

    let _ = std::fs::remove_dir_all(&temp_dir);
    let report = BenchReport {
        schema: "eng_idx_01.benchmark_results.v1",
        doc_bytes: base_raw.len(),
        doc_sections: n_sec,
        rows,
        crossover_q_vs_direct: crossover_direct,
        crossover_q_vs_transient: crossover_transient,
    };
    println!("{}", serde_json::to_string_pretty(&report).unwrap());
}
