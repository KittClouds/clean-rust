use std::{
    alloc::{GlobalAlloc, Layout, System},
    sync::atomic::{AtomicBool, AtomicUsize, Ordering},
    time::Instant,
};

use abyss_aperture_forge_01_afe01::{
    compensated_dot, e0_original_exact::run_e0_query, e1_original_eye::run_e1_query,
    e2_optimized_exact::{run_e2b_query, run_e2c_query, E2Scratch, ExactGenMeta},
    e3_optimized_eye::{
        run_e3d1_profiled, run_e3d1_query, run_e3d2_native_lut_query, run_e3d3_profiled,
        run_e3d5_profiled, run_e3d8_dual_u8_ymm_query, run_e3d8_profiled, EyeGenMeta, EyeScratch,
    },
    exact_score, gamma, next_down, next_up, norm_upper, rank_by, row_codes, AdmittedData, TOP_K,
};
use hashbrown::HashSet;
use serde::Serialize;

struct CountingAllocator;

static TRACKING: AtomicBool = AtomicBool::new(false);
static ALLOC_COUNT: AtomicUsize = AtomicUsize::new(0);
static ALLOC_BYTES: AtomicUsize = AtomicUsize::new(0);
static DEALLOC_COUNT: AtomicUsize = AtomicUsize::new(0);
static REALLOC_COUNT: AtomicUsize = AtomicUsize::new(0);
static LIVE_BYTES: AtomicUsize = AtomicUsize::new(0);
static PEAK_BYTES: AtomicUsize = AtomicUsize::new(0);

#[global_allocator]
static GLOBAL: CountingAllocator = CountingAllocator;

fn update_peak(new_live: usize) {
    let mut cur = PEAK_BYTES.load(Ordering::Relaxed);
    while new_live > cur {
        match PEAK_BYTES.compare_exchange_weak(cur, new_live, Ordering::Relaxed, Ordering::Relaxed)
        {
            Ok(_) => break,
            Err(actual) => cur = actual,
        }
    }
}

unsafe impl GlobalAlloc for CountingAllocator {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        let ptr = System.alloc(layout);
        if !ptr.is_null() && TRACKING.load(Ordering::Relaxed) {
            ALLOC_COUNT.fetch_add(1, Ordering::Relaxed);
            ALLOC_BYTES.fetch_add(layout.size(), Ordering::Relaxed);
            let live = LIVE_BYTES.fetch_add(layout.size(), Ordering::Relaxed) + layout.size();
            update_peak(live);
        }
        ptr
    }

    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        System.dealloc(ptr, layout);
        if TRACKING.load(Ordering::Relaxed) {
            DEALLOC_COUNT.fetch_add(1, Ordering::Relaxed);
            LIVE_BYTES.fetch_sub(layout.size(), Ordering::Relaxed);
        }
    }

    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        let new_ptr = System.realloc(ptr, layout, new_size);
        if !new_ptr.is_null() && TRACKING.load(Ordering::Relaxed) {
            REALLOC_COUNT.fetch_add(1, Ordering::Relaxed);
            if new_size >= layout.size() {
                let delta = new_size - layout.size();
                ALLOC_BYTES.fetch_add(delta, Ordering::Relaxed);
                let live = LIVE_BYTES.fetch_add(delta, Ordering::Relaxed) + delta;
                update_peak(live);
            } else {
                let delta = layout.size() - new_size;
                LIVE_BYTES.fetch_sub(delta, Ordering::Relaxed);
            }
        }
        new_ptr
    }
}

#[derive(Clone, Copy, Debug, Serialize)]
struct AllocSnapshot {
    alloc_count: usize,
    alloc_bytes: usize,
    dealloc_count: usize,
    realloc_count: usize,
    peak_live_bytes: usize,
}

fn measure_allocs<F: FnOnce() -> R, R>(f: F) -> (R, AllocSnapshot) {
    ALLOC_COUNT.store(0, Ordering::SeqCst);
    ALLOC_BYTES.store(0, Ordering::SeqCst);
    DEALLOC_COUNT.store(0, Ordering::SeqCst);
    REALLOC_COUNT.store(0, Ordering::SeqCst);
    LIVE_BYTES.store(0, Ordering::SeqCst);
    PEAK_BYTES.store(0, Ordering::SeqCst);
    TRACKING.store(true, Ordering::SeqCst);
    let r = f();
    TRACKING.store(false, Ordering::SeqCst);
    let snap = AllocSnapshot {
        alloc_count: ALLOC_COUNT.load(Ordering::SeqCst),
        alloc_bytes: ALLOC_BYTES.load(Ordering::SeqCst),
        dealloc_count: DEALLOC_COUNT.load(Ordering::SeqCst),
        realloc_count: REALLOC_COUNT.load(Ordering::SeqCst),
        peak_live_bytes: PEAK_BYTES.load(Ordering::SeqCst),
    };
    (r, snap)
}

#[derive(Serialize)]
struct E1FineProfile {
    query: String,
    query_index: usize,
    rows_refined: usize,
    prep_rotate_ns: u128,
    prep_norm_round_ns: u128,
    aperture_row_codes_ns: u128,
    aperture_comp_dot_ns: u128,
    aperture_z_norm_ns: u128,
    aperture_bounds_ns: u128,
    refine_rank_ns: u128,
    refine_scan_select_ns: u128,
    refine_exact_score_ns: u128,
    refine_pages_ns: u128,
    refine_verify_ns: u128,
    total_instrumented_ns: u128,
}

fn profile_e1_fine(data: &AdmittedData, query_index: usize, query_name: &str) -> E1FineProfile {
    let d = data.dimension;
    let rows = data.rows;
    let q = &data.query_values()[query_index * d..(query_index + 1) * d];
    let exact = data.exact();
    let codes = data.codes();
    let scales = data.scales();
    let centroids = data.codebook.centroids();

    let total_start = Instant::now();
    let t0 = Instant::now();
    let qrot = data.rotation.apply(q);
    let prep_rotate_ns = t0.elapsed().as_nanos();

    let t1 = Instant::now();
    let qnorm = norm_upper(q.iter().map(|x| f64::from(*x)));
    let qround = data.rotation.round_error(q);
    let prep_norm_round_ns = t1.elapsed().as_nanos();

    let mut centers = vec![0.0; rows];
    let mut radii = vec![0.0; rows];
    let mut row_z = vec![0.0; d];

    let mut aperture_row_codes_ns = 0u128;
    let mut aperture_comp_dot_ns = 0u128;
    let mut aperture_z_norm_ns = 0u128;
    let mut aperture_bounds_ns = 0u128;

    for row in 0..rows {
        let a = Instant::now();
        row_codes(
            row,
            codes,
            data.groups,
            data.lanes,
            d,
            centroids,
            scales[row],
            &mut row_z,
        );
        aperture_row_codes_ns += a.elapsed().as_nanos();

        let b = Instant::now();
        let (center, doterr, abs_sum) = compensated_dot(&qrot, &row_z);
        aperture_comp_dot_ns += b.elapsed().as_nanos();

        let c = Instant::now();
        let z_norm = norm_upper(row_z.iter().copied());
        aperture_z_norm_ns += c.elapsed().as_nanos();

        let e = Instant::now();
        centers[row] = center;
        let center_error = next_up(qround * z_norm + doterr + gamma(6 * d + 4) * abs_sum);
        radii[row] = next_up(qnorm * data.residuals[row] + center_error);
        aperture_bounds_ns += e.elapsed().as_nanos();
    }
    let e = Instant::now();
    let mut lows = vec![0.0; rows];
    let mut highs = vec![0.0; rows];
    for row in 0..rows {
        lows[row] = next_down(centers[row] - radii[row]);
        highs[row] = next_up(centers[row] + radii[row]);
    }
    aperture_bounds_ns += e.elapsed().as_nanos();

    let mut exact_scores = vec![None::<(f64, f64)>; rows];
    let mut pages = HashSet::new();
    let mut logical_bytes = 0usize;
    let mut refine_rank_ns = 0u128;
    let mut refine_scan_select_ns = 0u128;
    let mut refine_exact_score_ns = 0u128;
    let mut refine_pages_ns = 0u128;
    let mut refine_verify_ns = 0u128;

    for _round in 0..=rows {
        let r0 = Instant::now();
        let lower_order = rank_by(&lows, &data.keys);
        refine_rank_ns += r0.elapsed().as_nanos();

        let r1 = Instant::now();
        let selected = &lower_order[..TOP_K.min(rows)];
        let kth = *selected.last().unwrap();
        let mut to_refine = Vec::new();
        for row in 0..rows {
            let may_enter = highs[row] > lows[kth]
                || (highs[row] == lows[kth] && data.keys[row] < data.keys[kth]);
            if may_enter && exact_scores[row].is_none() {
                to_refine.push(row);
            }
        }
        refine_scan_select_ns += r1.elapsed().as_nanos();

        if to_refine.is_empty() {
            let r2 = Instant::now();
            let ordered = rank_by(&lows, &data.keys);
            let chosen = &ordered[..TOP_K.min(rows)];
            let floor = lows[*chosen.last().unwrap()];
            let mut outside_ok = true;
            for &row in ordered.iter().skip(chosen.len()) {
                if highs[row] > floor
                    || (highs[row] == floor && data.keys[row] < data.keys[*chosen.last().unwrap()])
                {
                    outside_ok = false;
                    break;
                }
            }
            let adjacent_ok = chosen.windows(2).all(|w| {
                lows[w[0]] > highs[w[1]]
                    || (lows[w[0]] == highs[w[1]] && data.keys[w[0]] < data.keys[w[1]])
            });
            std::hint::black_box((outside_ok, adjacent_ok));
            refine_verify_ns += r2.elapsed().as_nanos();
            break;
        }
        for row in to_refine {
            let r3 = Instant::now();
            let start = row * d;
            let vector = &exact[start..start + d];
            let (score, err) = exact_score(q, vector);
            exact_scores[row] = Some((score, err));
            lows[row] = next_down(score - err);
            highs[row] = next_up(score + err);
            logical_bytes += d * 4;
            refine_exact_score_ns += r3.elapsed().as_nanos();

            let r4 = Instant::now();
            let byte_start = start * 4;
            let byte_end = (start + d) * 4 - 1;
            for page in byte_start / 4096..=byte_end / 4096 {
                pages.insert(page);
            }
            refine_pages_ns += r4.elapsed().as_nanos();
        }
    }
    let r0 = Instant::now();
    let lower_order = rank_by(&lows, &data.keys);
    std::hint::black_box(&lower_order);
    refine_rank_ns += r0.elapsed().as_nanos();

    E1FineProfile {
        query: query_name.to_string(),
        query_index,
        rows_refined: logical_bytes / (d * 4),
        prep_rotate_ns,
        prep_norm_round_ns,
        aperture_row_codes_ns,
        aperture_comp_dot_ns,
        aperture_z_norm_ns,
        aperture_bounds_ns,
        refine_rank_ns,
        refine_scan_select_ns,
        refine_exact_score_ns,
        refine_pages_ns,
        refine_verify_ns,
        total_instrumented_ns: total_start.elapsed().as_nanos(),
    }
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let data = AdmittedData::load()?;
    // Warm up once
    for qm in &data.query_meta {
        let _ = run_e0_query(&data, qm.query_index, &qm.query);
        let _ = run_e1_query(&data, qm.query_index, &qm.query);
    }

    let mut e0_allocs = Vec::new();
    let mut e1_allocs = Vec::new();
    let mut e1_fine = Vec::new();
    let mut e0_timings = Vec::new();
    let mut e1_timings = Vec::new();

    for qm in &data.query_meta {
        let (o0, a0) = measure_allocs(|| run_e0_query(&data, qm.query_index, &qm.query));
        e0_timings.push(o0.elapsed_ns);
        e0_allocs.push((qm.query.clone(), qm.query_index, a0));

        let (o1, a1) = measure_allocs(|| run_e1_query(&data, qm.query_index, &qm.query));
        e1_timings.push((
            qm.query.clone(),
            o1.query_prepare_ns,
            o1.aperture_ns,
            o1.refinement_ns,
            o1.outcome.elapsed_ns,
            o1.outcome.rows_refined,
        ));
        e1_allocs.push((qm.query.clone(), qm.query_index, a1));

        e1_fine.push(profile_e1_fine(&data, qm.query_index, &qm.query));
    }

    let out = serde_json::json!({
        "schema": "abyss.aperture_forge.afe01.autopsy_v1",
        "rows": data.rows,
        "dimension": data.dimension,
        "input_open_ns": data.input_open_ns,
        "residual_construction_ns": data.residual_construction_ns,
        "e0_allocs": e0_allocs.iter().map(|(q, qi, a)| serde_json::json!({"query": q, "query_index": qi, "alloc": a})).collect::<Vec<_>>(),
        "e1_allocs": e1_allocs.iter().map(|(q, qi, a)| serde_json::json!({"query": q, "query_index": qi, "alloc": a})).collect::<Vec<_>>(),
        "e0_elapsed_ns": e0_timings,
        "e1_stage_timings": e1_timings.iter().map(|(q, p, a, r, tot, rr)| serde_json::json!({"query": q, "prep_ns": p, "aperture_ns": a, "refine_ns": r, "total_ns": tot, "rows_refined": rr})).collect::<Vec<_>>(),
        "e1_fine_profile": e1_fine,
    });
    let out_path = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("results/AFE-02-COMPUTATIONAL-AUTOPSY-RAW-V01.json");
    std::fs::create_dir_all(out_path.parent().unwrap())?;
    std::fs::write(&out_path, serde_json::to_vec_pretty(&out)?)?;

    println!("E0 p50={}", {
        let mut v = e0_timings.clone();
        v.sort_unstable();
        v[v.len() / 2]
    });
    println!("E1 alloc sample (q0): {:?}", e1_allocs[0].2);
    println!("E0 alloc sample (q0): {:?}", e0_allocs[0].2);
    let mut sum_fine = [0u128; 11];
    for f in &e1_fine {
        sum_fine[0] += f.prep_rotate_ns;
        sum_fine[1] += f.prep_norm_round_ns;
        sum_fine[2] += f.aperture_row_codes_ns;
        sum_fine[3] += f.aperture_comp_dot_ns;
        sum_fine[4] += f.aperture_z_norm_ns;
        sum_fine[5] += f.aperture_bounds_ns;
        sum_fine[6] += f.refine_rank_ns;
        sum_fine[7] += f.refine_scan_select_ns;
        sum_fine[8] += f.refine_exact_score_ns;
        sum_fine[9] += f.refine_pages_ns;
        sum_fine[10] += f.refine_verify_ns;
    }
    println!(
        "E1 fine avg (ns): prep_rot={} prep_norm={} row_codes={} comp_dot={} z_norm={} bounds={} rank={} scan_sel={} exact_score={} pages={} verify={}",
        sum_fine[0]/12, sum_fine[1]/12, sum_fine[2]/12, sum_fine[3]/12, sum_fine[4]/12,
        sum_fine[5]/12, sum_fine[6]/12, sum_fine[7]/12, sum_fine[8]/12, sum_fine[9]/12, sum_fine[10]/12
    );

    // Measure allocations of E2b and E3d1/E3d2
    let exact_meta = ExactGenMeta::build(&data);
    let eye_meta = EyeGenMeta::build(&data);
    let mut e2_scratch = E2Scratch::new(data.rows, data.dimension);
    let mut eye_scratch = EyeScratch::new(data.rows, data.dimension);
    let _ = run_e2b_query(&data, &exact_meta, &mut e2_scratch, 0, &data.query_meta[0].query);
    let _ = run_e3d1_query(&data, &eye_meta, &mut eye_scratch, 0, &data.query_meta[0].query);
    let (_, a_e2b) = measure_allocs(|| run_e2b_query(&data, &exact_meta, &mut e2_scratch, 0, &data.query_meta[0].query));
    let (_, a_e2c) = measure_allocs(|| run_e2c_query(&data, &exact_meta, &mut e2_scratch, 0, &data.query_meta[0].query));
    let (_, a_e3d1) = measure_allocs(|| run_e3d1_query(&data, &eye_meta, &mut eye_scratch, 0, &data.query_meta[0].query));
    let (_, a_e3d2) = measure_allocs(|| run_e3d2_native_lut_query(&data, &eye_meta, &mut eye_scratch, 0, &data.query_meta[0].query));
    let (_, a_e3d8) = measure_allocs(|| run_e3d8_dual_u8_ymm_query(&data, &eye_meta, &mut eye_scratch, 0, &data.query_meta[0].query));
    println!("E2b  alloc (q0): {:?}", a_e2b);
    println!("E2c  alloc (q0): {:?}", a_e2c);
    println!("E3d1 alloc (q0): {:?}", a_e3d1);
    println!("E3d2 alloc (q0): {:?}", a_e3d2);
    println!("E3d8 alloc (q0): {:?}", a_e3d8);
    let mut d1_sums = [0u128; 4];
    for qm in &data.query_meta {
        let (_, st) = run_e3d1_profiled(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query);
        for k in 0..4 {
            d1_sums[k] += st[k];
        }
    }
    println!(
        "E3d1 avg stage (ns): prep={} lut={} scan={} refine={}",
        d1_sums[0] / 12,
        d1_sums[1] / 12,
        d1_sums[2] / 12,
        d1_sums[3] / 12
    );
    let mut d3_sums = [0u128; 4];
    for qm in &data.query_meta {
        let (_, st) = run_e3d3_profiled(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query, false);
        for k in 0..4 {
            d3_sums[k] += st[k];
        }
    }
    println!(
        "E3d3 avg stage (ns): prep={} lut={} scan={} refine={}",
        d3_sums[0] / 12,
        d3_sums[1] / 12,
        d3_sums[2] / 12,
        d3_sums[3] / 12
    );
    let mut d5_sums = [0u128; 4];
    for qm in &data.query_meta {
        let (o5, st) = run_e3d5_profiled(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query);
        for k in 0..4 {
            d5_sums[k] += st[k];
        }
        println!(
            "  E3d5 q{:02} ({:<32}) ref={:3}/865 prep={:5} lut={:5} scan={:6} ref_ns={:6} tot={:6}",
            qm.query_index,
            &qm.query[..qm.query.len().min(32)],
            o5.rows_refined,
            st[0],
            st[1],
            st[2],
            st[3],
            o5.elapsed_ns
        );
    }
    println!(
        "E3d5 avg stage (ns): prep={} lut={} scan={} refine={}",
        d5_sums[0] / 12,
        d5_sums[1] / 12,
        d5_sums[2] / 12,
        d5_sums[3] / 12
    );
    let mut d8_sums = [0u128; 4];
    for qm in &data.query_meta {
        let (o8, st) = run_e3d8_profiled(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query);
        for k in 0..4 {
            d8_sums[k] += st[k];
        }
        println!(
            "  E3d8 q{:02} ({:<32}) ref={:3}/865 prep={:5} lut={:5} scan={:6} ref_ns={:6} tot={:6}",
            qm.query_index,
            &qm.query[..qm.query.len().min(32)],
            o8.rows_refined,
            st[0],
            st[1],
            st[2],
            st[3],
            o8.elapsed_ns
        );
    }
    println!(
        "E3d8 avg stage (ns): prep={} lut={} scan={} refine={}",
        d8_sums[0] / 12,
        d8_sums[1] / 12,
        d8_sums[2] / 12,
        d8_sums[3] / 12
    );
    // Verify 100% conservative interval containment of E3d8 on all 10,380 pairs against exact_real_dot!
    {
        let d = data.dimension;
        let exact = data.exact();
        let mut enclosure_mismatches = 0usize;
        for qm in &data.query_meta {
            let _ = run_e3d8_profiled(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query);
            let q = &data.query_values()[qm.query_index * d..(qm.query_index + 1) * d];
            for row in 0..data.rows {
                let exact_real = abyss_aperture_forge_01_afe01::e2_optimized_exact::exact_real_dot(q, &exact[row * d..(row + 1) * d]);
                if exact_real < eye_scratch.lows[row] || exact_real > eye_scratch.highs[row] {
                    if enclosure_mismatches < 5 {
                        println!(
                            "  MISS q={} row={} flag={} exact_real={:.15} eye=[{:.15},{:.15}]",
                            qm.query_index,
                            row,
                            eye_scratch.exact_flag[row],
                            exact_real,
                            eye_scratch.lows[row],
                            eye_scratch.highs[row]
                        );
                    }
                    enclosure_mismatches += 1;
                }
            }
        }
        println!("E3d8 exact_real_dot enclosure check (10,380 checks): mismatches={}", enclosure_mismatches);
        assert_eq!(enclosure_mismatches, 0, "E3d8 interval enclosure violated!");
    }
    // Measure raw phoenix-turboquant native TQ4 search (uncertified) for reference
    let mut tq_times = Vec::new();
    let d = data.dimension;
    for qm in &data.query_meta {
        let q = &data.query_values()[qm.query_index * d..(qm.query_index + 1) * d];
        let t0 = Instant::now();
        let hits = data
            .tq
            .as_ref()
            .unwrap()
            .search(q, data.rows, phoenix_turboquant::SearchKernel::Auto)?;
        std::hint::black_box(&hits);
        tq_times.push(t0.elapsed().as_nanos());
    }
    tq_times.sort_unstable();
    println!("Raw phoenix-turboquant tq.search(Auto) p50={} ns", tq_times[tq_times.len() / 2]);
    Ok(())
}
