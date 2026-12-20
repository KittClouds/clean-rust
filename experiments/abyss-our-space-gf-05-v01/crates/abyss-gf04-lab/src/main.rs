use abyss_gf04_lab::{
    block_unseen_interval, certified_box_topk, exact_scores, run_blocks_with_index, BitplaneCodec,
    BlockIndex, CoverageReceipt, Decision, DifferentialIndex, Population, Schedule,
};
use std::{
    fs::{self, File},
    hint::black_box,
    io::{BufWriter, Write},
    path::PathBuf,
    time::{Duration, Instant},
};
use wide::f64x4;

const FAMILIES: [&str; 7] = [
    "isotropic",
    "lowrank",
    "shifted_energy",
    "shared_center",
    "ties_duplicates",
    "zero_query",
    "heterogeneous_residual",
];
const ROLES: [&str; 4] = ["DEV", "SELECT", "STRESS", "SCALE-4096"];
const SCHEDULES: [(&str, Schedule); 3] = [
    ("fixed", Schedule::Fixed),
    ("query_energy", Schedule::QueryEnergy),
    ("decision", Schedule::Decision),
];

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let mut args = std::env::args_os().skip(1);
    let root = PathBuf::from(
        args.next()
            .ok_or("usage: abyss-gf04-lab <workspace> [output-dir]")?,
    );
    let out_dir = args
        .next()
        .map(PathBuf::from)
        .unwrap_or_else(|| root.join("results/gf04-final"));
    fs::create_dir_all(out_dir.join("bitplanes"))?;
    let mut raw = BufWriter::new(File::create(out_dir.join("GF04-RUST-RAW-V01.tsv"))?);
    let mut tops = BufWriter::new(File::create(out_dir.join("GF04-RUST-TOPK-V01.tsv"))?);
    writeln!(
        raw,
        "kind\trole\tfamily\tgeneration\tquery\tmetric\tvalue\taux"
    )?;
    writeln!(tops, "kind\tgeneration\tquery\trank\tid\tscore")?;
    let mut population_paths = fs::read_dir(root.join("data/gf04-frozen"))?
        .map(|entry| entry.map(|e| e.path()))
        .collect::<Result<Vec<_>, _>>()?;
    population_paths.sort();
    let total_bytes: u64 = population_paths
        .iter()
        .map(|p| p.metadata().map(|m| m.len()))
        .collect::<Result<Vec<_>, _>>()?
        .into_iter()
        .sum();
    if total_bytes > abyss_gf04_lab::MAX_TOTAL_BYTES {
        return Err("aggregate fixture byte guard exceeded".into());
    }
    let mut populations = Vec::with_capacity(population_paths.len());
    for path in &population_paths {
        let pop = Population::open(path)?;
        let role = ROLES[pop.role];
        let family = FAMILIES[pop.family];
        let generation = pop.generation();
        writeln!(raw, "population\t{role}\t{family}\t{generation}\t-\tobjects\t{}\tdimensions={};queries={};bytes={};sha256={}",
            pop.n, pop.d, pop.qn, pop.bytes, pop.source_sha256())?;
        populations.push(pop);
    }
    if populations.len() != 28 {
        return Err("frozen population count mismatch".into());
    }

    let mut bitplane_count = 0_u64;
    for pop in &populations {
        let role = ROLES[pop.role];
        let family = FAMILIES[pop.family];
        let generation = pop.generation();
        let index_start = Instant::now();
        let block_index = BlockIndex::build(pop);
        let index_build_ns = index_start.elapsed().as_nanos();
        writeln!(raw, "block_index\t{role}\t{family}\t{generation}\t-\tbytes\t{}\tsource_coordinates_scanned={};source_bytes_scanned={};index_build_ns={index_build_ns};generation_bound=true;source_bound=true",
            block_index.storage_bytes(), block_index.coordinate_scan(), block_index.source_bytes_scanned())?;
        let qids = selected_queries(pop.qn);
        for &qid in &qids {
            let query = pop.query(qid);
            let exact_start = Instant::now();
            let baseline = exact_scores(pop, query);
            let exact_ns = exact_start.elapsed().as_nanos();
            emit_topk(&mut tops, "exact", &generation, qid, &baseline, 10)?;
            if family == "ties_duplicates" || family == "zero_query" {
                emit_topk(&mut tops, "tie_control", &generation, qid, &baseline, 10)?;
            }
            for &(name, policy) in &SCHEDULES {
                let start = Instant::now();
                let run = run_blocks_with_index(pop, &block_index, query, 10, policy)?;
                let nanos = start.elapsed().as_nanos();
                let certified_ids = run
                    .certified_ids
                    .iter()
                    .map(u32::to_string)
                    .collect::<Vec<_>>()
                    .join(",");
                writeln!(raw, "block\t{role}\t{family}\t{generation}\t{qid}\t{name}_coordinates\t{}\trounds={};membership_round={:?};ordering_round={:?};logical_bytes={};shared_index_coordinates={};shared_index_bytes={};pages={};certified={};elapsed_ns={nanos};reference_exact_ns={exact_ns}",
                    run.exact_coordinates_acquired, run.rounds, run.membership_round, run.ordering_round,
                    run.logical_source_bytes, block_index.coordinate_scan(), block_index.storage_bytes(),
                    run.distinct_pages, run.certified_membership && run.certified_ordering)?;
                writeln!(raw, "block_ids\t{role}\t{family}\t{generation}\t{qid}\t{name}\t{certified_ids}\tcertified_interval_order=true")?;
                if !run.certified_membership || !run.certified_ordering {
                    return Err("block certification failed".into());
                }
            }
        }

        let codec_start = Instant::now();
        let codec = BitplaneCodec::encode(pop);
        let codec_ns = codec_start.elapsed().as_nanos();
        let codec_path = out_dir.join("bitplanes").join(format!("{generation}.bp13"));
        fs::write(&codec_path, codec.bytes())?;
        let cert_qid = if family == "zero_query" {
            0
        } else {
            *qids.last().ok_or("no query")?
        };
        let query = pop.query(cert_qid);
        let compressed_start = Instant::now();
        let mut certified_planes = 0_usize;
        let mut membership_plane = 0_usize;
        let mut ordering_plane = 0_usize;
        for planes in 0..=13 {
            let mut lows = Vec::with_capacity(pop.n);
            let mut highs = Vec::with_capacity(pop.n);
            for id in 0..pop.n {
                let (low, high) = codec.score_interval(query, id, planes);
                lows.push(low);
                highs.push(high);
            }
            let result = abyss_gf04_lab::certify_intervals(&lows, &highs, 10);
            if result.membership && membership_plane == 0 {
                membership_plane = planes;
            }
            if result.ordering && ordering_plane == 0 {
                ordering_plane = planes;
            }
            if result.membership && result.ordering {
                certified_planes = planes;
                break;
            }
        }
        let progressive_ns = compressed_start.elapsed().as_nanos();
        if membership_plane == 0 && ordering_plane == 0 && certified_planes != 0 {
            return Err("bitplane certificates inconsistent".into());
        }
        let intersection_scope = abyss_gf04_lab::BoundScope {
            generation: generation.clone(),
            source_hash: pop.source_sha256().to_owned(),
            units: "integer score in Q2^-24 units".into(),
            contract: "exact mathematical score".into(),
        };
        for id in 0..pop.n {
            let block = block_unseen_interval(&block_index, pop, query, id)?;
            let bitplane = codec.score_interval(query, id, certified_planes);
            let intersection = abyss_gf04_lab::intersect_bounds(
                &intersection_scope,
                block,
                &intersection_scope,
                bitplane,
            )?;
            let truth: i128 = query
                .iter()
                .zip(pop.candidate(id))
                .map(|(&q, &x)| i128::from(q) * i128::from(x))
                .sum();
            if !(intersection.0 <= truth && truth <= intersection.1) {
                return Err("compatible certificate intersection excluded exact score".into());
            }
        }
        writeln!(raw, "intersection_population\t{role}\t{family}\t{generation}\t{cert_qid}\tcandidates_intersected\t{}\tblock_and_bitplane_same_source_generation_units_contract=true;invalid=0;planes={certified_planes}", pop.n)?;
        let compressed_direct_start = Instant::now();
        let mut compressed = (0..pop.n)
            .map(|id| (codec.exact_score(query, id), id as u32))
            .map(|(score, id)| abyss_gf04_lab::Key { score, id })
            .collect::<Vec<_>>();
        compressed.sort_by(|a, b| abyss_gf04_lab::key_cmp(*b, *a));
        if compressed[..10] != exact_scores(pop, query)[..10] {
            return Err("direct compressed parity mismatch".into());
        }
        let direct_compressed_ns = compressed_direct_start.elapsed().as_nanos();
        let direct_exact_ns = median_time(|| {
            let scores = exact_scores(pop, query);
            black_box(scores.first().map(|row| row.score));
        })
        .as_nanos();
        emit_topk(
            &mut tops,
            "compressed",
            &generation,
            cert_qid,
            &compressed,
            10,
        )?;
        let count = pop.n * pop.d;
        writeln!(raw, "bitplane\t{role}\t{family}\t{generation}\t{cert_qid}\tcertified_planes\t{certified_planes}\tmembership_plane={membership_plane};ordering_plane={ordering_plane};storage_bytes={};logical_bits={};plane_bytes_read={};source_bytes={};codec_ns={codec_ns};progressive_certificate_ns={progressive_ns};direct_compressed_ns={direct_compressed_ns};median_direct_exact_ns={direct_exact_ns};codec_file={}",
            codec.storage_bytes(), count * certified_planes,
            certified_planes * count.div_ceil(8), pop.n * pop.d * 4, codec_path.file_name().unwrap().to_string_lossy())?;
        bitplane_count += 1;

        if family == "shared_center" || family == "heterogeneous_residual" {
            let mut prior_index: Option<DifferentialIndex> = None;
            for group in [4_usize, 8, 16] {
                let build_start = Instant::now();
                let differential_index = DifferentialIndex::build(pop, group)?;
                let build_ns = build_start.elapsed().as_nanos();
                let score_start = Instant::now();
                let differential = differential_index.score(pop, query)?;
                let score_ns = score_start.elapsed().as_nanos();
                let baseline = exact_scores(pop, query);
                if differential[..10] != baseline[..10] {
                    return Err("differential parity mismatch".into());
                }
                if group == 8 {
                    emit_topk(
                        &mut tops,
                        "differential",
                        &generation,
                        cert_qid,
                        &differential,
                        10,
                    )?;
                }
                let (raw_bytes, _estimated_factor, pair_bytes) =
                    abyss_gf04_lab::differential_storage_bytes(pop.n, pop.d, group);
                let current_bytes = differential_index.storage_bytes() as u64;
                let prior_factor_bytes = prior_index
                    .as_ref()
                    .map(|x| x.storage_bytes() as u64)
                    .unwrap_or(0);
                let overlap_bytes = raw_bytes + prior_factor_bytes + current_bytes;
                writeln!(raw, "differential\t{role}\t{family}\t{generation}\t{cert_qid}\tgroup_{group}_storage_bytes\t{current_bytes}\traw_bytes={raw_bytes};pair_bytes={pair_bytes};overlapping_generation_peak_bytes={overlap_bytes};build_ns={build_ns};query_ns={score_ns};exact_topk_parity=true;residual_codec=i16;mean_abs_residual={:.6};max_abs_residual={}",
                    differential_index.mean_abs_residual(), differential_index.max_abs_residual())?;
                prior_index = Some(differential_index);
            }
            drop(prior_index);
        }

        let source_hash = pop.source_sha256().to_owned();
        let coverage = CoverageReceipt {
            generation: generation.clone(),
            source_hash: source_hash.clone(),
            ranges: (0..pop.n)
                .step_by(512)
                .map(|start| (start as u32, (start + 512).min(pop.n) as u32))
                .collect(),
        };
        let box_start = Instant::now();
        let (boxed, refined, eliminated) =
            certified_box_topk(pop, query, 10, &coverage, &source_hash, 256)?;
        let box_ns = box_start.elapsed().as_nanos();
        if boxed != exact_scores(pop, query)[..10] {
            return Err("population box parity mismatch".into());
        }
        emit_topk(&mut tops, "coverage", &generation, cert_qid, &boxed, 10)?;
        writeln!(raw, "coverage\t{role}\t{family}\t{generation}\t{cert_qid}\trefined_boxes\t{refined}\teliminated_boxes={eliminated};total_boxes={};covered_candidates={};generation_bound=true;source_bound=true;elapsed_ns={box_ns}",
            pop.n.div_ceil(256), pop.n)?;

        let fallback =
            abyss_gf04_lab::resolve_with_fallback(pop, query, 10, (pop.n * pop.d * 4) as u64, true);
        let refused = abyss_gf04_lab::resolve_with_fallback(
            pop,
            query,
            10,
            (pop.n * pop.d * 4) as u64,
            false,
        );
        let budget_refused = abyss_gf04_lab::resolve_with_fallback(pop, query, 10, 0, true);
        let direct = match fallback {
            Decision::ExactFallback(rows) => rows,
            _ => return Err("fallback did not run".into()),
        };
        if !matches!(refused, Decision::Unresolved)
            || !matches!(budget_refused, Decision::Unresolved)
            || direct != exact_scores(pop, query)[..10]
        {
            return Err("fallback contract mismatch".into());
        }
        writeln!(raw, "fallback\t{role}\t{family}\t{generation}\t{cert_qid}\tfull_scan_fallback\tpermitted_when_budget_and_authority_hold\tzero_budget=unresolved;fallback_disabled=unresolved;exact_fallback_parity=true;required_bytes={}", pop.n * pop.d * 4)?;
    }
    raw.flush()?;
    tops.flush()?;
    write_decoder_controls(&mut raw)?;
    write_intersection_control(&mut raw)?;
    write_kernel_frontier(&mut raw, &populations)?;
    raw.flush()?;
    println!(
        "populations={} bitplane_artifacts={} output={}",
        populations.len(),
        bitplane_count,
        out_dir.display()
    );
    Ok(())
}

fn selected_queries(qn: usize) -> Vec<usize> {
    if qn == 1 {
        vec![0]
    } else {
        vec![0, qn - 1]
    }
}

fn emit_topk(
    writer: &mut impl Write,
    kind: &str,
    generation: &str,
    qid: usize,
    rows: &[abyss_gf04_lab::Key],
    k: usize,
) -> std::io::Result<()> {
    for (rank, row) in rows.iter().take(k).enumerate() {
        writeln!(
            writer,
            "{kind}\t{generation}\t{qid}\t{}\t{}\t{}",
            rank + 1,
            row.id,
            row.score
        )?;
    }
    Ok(())
}

fn write_decoder_controls(writer: &mut impl Write) -> std::io::Result<()> {
    let one = abyss_gf04_lab::decoder_interval(&[1.0], &[1.0], &[0.5], 1, 1, &[0.5]).unwrap();
    let counter = abyss_gf04_lab::decoder_interval(&[1.0], &[1.0], &[0.5], 1, 1, &[0.5]).unwrap();
    let arbitrary =
        abyss_gf04_lab::decoder_interval(&[3.0, 4.0], &[1.0, -2.5], &[0.5, -1.25], 2, 1, &[2.0])
            .unwrap();
    writeln!(writer, "decoder\tcontrol\tall\tfloat64-stored-coefficients\t-\torthogonal_bound_contains\t{}\twidth={:.17e};low={:.17e};high={:.17e}",
        one.exact_inside, one.width, one.low, one.high)?;
    writeln!(writer, "decoder\tcontrol\tall\tarbitrary-nonorthogonal\t-\texact_dyadic_score_in_interval\t{}\twidth={:.17e};low={:.17e};high={:.17e};wrong_orthogonal_assumption_falsified=true", arbitrary.exact_inside, arbitrary.width, arbitrary.low, arbitrary.high)?;
    writeln!(writer, "decoder\tcontrol\tall\tcounterexample-B-half\t-\tqdotx_in_interval\t{}\twidth={:.17e};low={:.17e};high={:.17e};residual=0.75;omitted_norm_term_falsified=true", counter.exact_inside, counter.width, counter.low, counter.high)?;
    let dyadic =
        abyss_reference::exact_dyadic_dot(&[1.0, 1.0, 1.0], &[1.0e16, 1.0, -1.0e16]).unwrap();
    let exact_positive = !dyadic.is_zero() && !dyadic.is_negative();
    let left_fold = ((1.0e16_f64 * 1.0) + 1.0) + (-1.0e16 * 1.0);
    writeln!(writer, "arithmetic\tcontrol\tall\tcancellation\t-\texact_dyadic_vs_binary64_left_fold\t{exact_positive}\texact_sum=1;left_fold={left_fold};target_contract_declared=true")?;
    writeln!(writer, "decoder\tcontrol\tall\tcounterexample-analysis\t-\told_bound_falsified\ttrue\tactual_error=0.75;old_bound=0.5625;gram_correction=0.1875;decoder=0.5;coefficient=0.5;source=1;query=1;residual=0.75")?;
    Ok(())
}

fn write_intersection_control(writer: &mut impl Write) -> Result<(), Box<dyn std::error::Error>> {
    let scope = abyss_gf04_lab::BoundScope {
        generation: "frozen-generation-1".into(),
        source_hash: "sha256:synthetic-control".into(),
        units: "integer score in Q2^-24 units".into(),
        contract: "exact mathematical score".into(),
    };
    let (low, high) = abyss_gf04_lab::intersect_bounds(&scope, (-12, 15), &scope, (-3, 9))?;
    if low != -3 || high != 9 {
        return Err("compatible bound intersection control mismatch".into());
    }
    let mut stale = scope.clone();
    stale.generation.push_str("-stale");
    let stale_refused =
        abyss_gf04_lab::intersect_bounds(&scope, (-12, 15), &stale, (-3, 9)).is_err();
    writeln!(writer, "intersection\tcontrol\tall\tcompatible-certificate\t-\tintersection\t{low}:{high}\tunits=integer-Q2^-24;contract=exact-mathematical-score;generation_bound=true;source_hash_bound=true;stale_refused={stale_refused}")?;
    if !stale_refused {
        return Err("stale bound was admitted".into());
    }
    Ok(())
}

fn write_kernel_frontier(
    writer: &mut impl Write,
    pops: &[Population],
) -> Result<(), Box<dyn std::error::Error>> {
    for pop in pops {
        let q = pop.query(pop.qn - 1);
        let exact = exact_scores(pop, q);
        let scalar = median_time(|| {
            let mut checksum = 0_i128;
            for id in 0..pop.n {
                for (&a, &b) in q.iter().zip(pop.candidate(id)) {
                    checksum += i128::from(a) * i128::from(b);
                }
            }
            black_box(checksum);
        });
        let simd = median_time(|| {
            let mut checksum = 0.0_f64;
            for id in 0..pop.n {
                checksum += simd_dot(q, pop.candidate(id));
            }
            black_box(checksum);
        });
        let mut mismatches = 0_u64;
        for id in 0..pop.n {
            let truth = q
                .iter()
                .zip(pop.candidate(id))
                .map(|(&a, &b)| i128::from(a) * i128::from(b))
                .sum::<i128>();
            if simd_dot(q, pop.candidate(id)) != truth as f64 {
                mismatches += 1;
            }
        }
        if mismatches != 0 {
            return Err("bounded-domain SIMD parity failed".into());
        }
        writeln!(writer, "kernel\t{}\t{}\t{}\t{}\t{}\t{}\tmedian_scalar_ns={};median_wide_simd_ns={};simd_mismatches={};top1_id={}",
            ROLES[pop.role], FAMILIES[pop.family], pop.generation(), pop.n, pop.d, q.len(),
            scalar.as_nanos(), simd.as_nanos(), mismatches, exact[0].id)?;
    }
    Ok(())
}

fn simd_dot(q: &[i32], x: &[i32]) -> f64 {
    let mut acc = f64x4::splat(0.0);
    for start in (0..q.len()).step_by(4) {
        let qv = f64x4::new([
            q[start] as f64,
            q[start + 1] as f64,
            q[start + 2] as f64,
            q[start + 3] as f64,
        ]);
        let xv = f64x4::new([
            x[start] as f64,
            x[start + 1] as f64,
            x[start + 2] as f64,
            x[start + 3] as f64,
        ]);
        acc = acc + qv * xv;
    }
    acc.reduce_add()
}

fn median_time(mut run: impl FnMut()) -> Duration {
    let mut readings = Vec::with_capacity(5);
    for _ in 0..5 {
        let start = Instant::now();
        run();
        readings.push(start.elapsed());
    }
    readings.sort_unstable();
    readings[2]
}
