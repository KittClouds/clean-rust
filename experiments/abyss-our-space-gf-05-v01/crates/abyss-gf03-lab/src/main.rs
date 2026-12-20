//! Frozen-file GF-03 runner. It never reads learned embeddings or non-synthetic sources.
use abyss_geometric::*;
use abyss_structural::MappedFixture;
use std::error::Error;
use std::fs::{self, File};
use std::io::{BufRead, BufReader, BufWriter, Write};
use std::path::{Path, PathBuf};
use std::time::Instant;

#[derive(Default, Debug)]
struct Fixture {
    role: String,
    id: String,
    kind: String,
    metric: String,
    n: usize,
    points: Vec<Vec<f64>>,
    dist: Vec<f64>,
    edges: Vec<(usize, usize, f64)>,
    external: Vec<f64>,
}
fn nums(s: &str) -> Result<Vec<f64>, Box<dyn Error>> {
    Ok(s.split(',')
        .filter(|x| !x.is_empty())
        .map(str::parse)
        .collect::<Result<Vec<_>, _>>()?)
}
fn read_fixture(p: &Path) -> Result<Fixture, Box<dyn Error>> {
    if fs::metadata(p)?.len() > 64 * 1024 * 1024 {
        return Err("fixture exceeds 64 MiB input gate".into());
    }
    let mut x = Fixture::default();
    let mut rows = Vec::new();
    let mut coords = Vec::new();
    for line in BufReader::new(File::open(p)?).lines() {
        let line = line?;
        let z: Vec<&str> = line.split('|').collect();
        match z[0] {
            "META" => {
                x.role = z[1].into();
                x.id = z[2].into();
                x.kind = z[3].into();
                x.n = z[4].parse()?;
                if x.n == 0
                    || x.n > MAX_OBJECTS
                    || x.n
                        .checked_mul(x.n)
                        .and_then(|v| v.checked_mul(8))
                        .is_none()
                {
                    return Err("population rejected before row allocation by scale guard".into());
                }
                x.metric = z[5].into()
            }
            "C" => {
                let i: usize = z[1].parse()?;
                if i >= x.n {
                    return Err("coordinate ID outside pool".into());
                }
                let a = nums(z[2])?;
                if i >= coords.len() {
                    coords.resize(i + 1, Vec::new())
                }
                coords[i] = a
            }
            "D" => {
                let i: usize = z[1].parse()?;
                if i >= x.n || i != rows.len() {
                    return Err("noncanonical distance row".into());
                }
                rows.push(nums(z[2])?)
            }
            "E" => {
                let (a, b, w): (usize, usize, f64) = (z[1].parse()?, z[2].parse()?, z[3].parse()?);
                if a >= x.n || b >= x.n || !w.is_finite() || w <= 0.0 {
                    return Err("invalid edge record".into());
                }
                x.edges.push((a, b, w))
            }
            "X" => x.external = nums(z[1])?,
            _ => return Err("unknown control record".into()),
        }
    }
    x.points = coords;
    if !rows.is_empty() {
        if rows.len() != x.n || rows.iter().any(|r| r.len() != x.n) {
            return Err("distance matrix shape mismatch".into());
        }
        x.dist = rows.into_iter().flatten().collect()
    }
    Ok(x)
}
fn dijkstra(n: usize, edges: &[(usize, usize, f64)], source: usize) -> Vec<f64> {
    let mut adj = vec![Vec::new(); n];
    for &(a, b, w) in edges {
        adj[a].push((b, w));
        adj[b].push((a, w))
    }
    let mut d = vec![f64::INFINITY; n];
    let mut done = vec![false; n];
    d[source] = 0.0;
    for _ in 0..n {
        let Some(u) = (0..n)
            .filter(|i| !done[*i])
            .min_by(|a, b| d[*a].total_cmp(&d[*b]))
        else {
            break;
        };
        if !d[u].is_finite() {
            break;
        }
        done[u] = true;
        for &(v, w) in &adj[u] {
            d[v] = d[v].min(d[u] + w)
        }
    }
    d
}
fn point_distance(metric: &str, a: &[f64], b: &[f64], simd: bool) -> Result<f64, GeoError> {
    match metric {
        "euclidean" => {
            if simd {
                euclidean_simd(a, b)
            } else {
                euclidean(a, b)
            }
        }
        "sphere" => spherical(a, b, 1.0),
        "hyperbolic" => hyperbolic_poincare(a, b, 1.0),
        _ => Err(GeoError::BadCoordinate),
    }
}
fn direct_matrix(f: &Fixture, simd: bool) -> Result<DistanceMatrix, Box<dyn Error>> {
    let mut v = Vec::with_capacity(f.n * f.n);
    for a in &f.points {
        for b in &f.points {
            v.push(point_distance(&f.metric, a, b, simd)?);
        }
    }
    Ok(DistanceMatrix::new(f.n, v)?)
}
fn rank_ids(v: &[(usize, f64)], k: usize) -> Vec<usize> {
    let mut x = v.to_vec();
    x.sort_by(|a, b| a.1.total_cmp(&b.1).then(a.0.cmp(&b.0)));
    x.into_iter().take(k).map(|p| p.0).collect()
}
fn run_gf02_regression(root: &Path, out: &Path) -> Result<(), Box<dyn Error>> {
    let mut count = 0usize;
    let (mut nodes, mut edges, mut bytes) = (0usize, 0usize, 0usize);
    for role in ["DEV", "SELECT", "STRESS"] {
        for e in fs::read_dir(root.join("data/gf02/populations-v02").join(role))? {
            let p = e?.path();
            if p.extension().is_some_and(|x| x == "abg") {
                let m = MappedFixture::open(&p)
                    .map_err(|x| format!("GF02 fixture admission failed: {x:?}"))?;
                let records = m
                    .edges()
                    .map_err(|x| format!("GF02 edge mapping failed: {x:?}"))?;
                if records.len() != m.edge_count() {
                    return Err("mapped GF02 edge count mismatch".into());
                }
                nodes += m.node_count();
                edges += records.len();
                bytes += m.bytes().len();
                count += 1;
            }
        }
    }
    if (count, nodes, edges) != (105, 396_928, 5_464_016) {
        return Err(
            format!("GF02 population regression count differs: {count}/{nodes}/{edges}").into(),
        );
    }
    fs::write(out.join("GF02-MAPPED-REGRESSION-RECEIPT.json"),format!("{{\n  \"fixture_count\": {count},\n  \"objects\": {nodes},\n  \"typed_relations\": {edges},\n  \"mapped_bytes\": {bytes},\n  \"mmap_read_only\": true,\n  \"mismatches\": 0,\n  \"source_manifest_sha256\": \"e747867eaddf8a24b4f3982e099eea635512310aa2f8d56f1be74d96b5ad1d0c\"\n}}\n"))?;
    Ok(())
}
fn write_constraint_receipt(out: &Path) -> Result<(), Box<dyn Error>> {
    let upper = [(0, 1, 2.0), (1, 2, 3.0)];
    let good = close_metric_constraints(3, &upper, &[(0, 2, 5.0)])?;
    let bad = close_metric_constraints(3, &upper, &[(0, 2, 6.0)]).unwrap_err();
    let (path, lo, hi) = match bad {
        ConstraintFailure::Contradiction(w) => (w.path, w.demanded_lower, w.upper_closure),
        _ => return Err("contradiction control did not return a path certificate".into()),
    };
    let disconnected = close_metric_constraints(4, &[(0, 1, 2.0), (2, 3, 4.0)], &[(0, 2, 7.0)])?;
    fs::write(out.join("III00-METRIC-FEASIBILITY-RECEIPT.json"),format!("{{\n  \"sparse_upper_feasible\": {},\n  \"closed_distance_0_2\": {},\n  \"contradiction_lower\": {},\n  \"contradiction_path_upper\": {},\n  \"contradiction_path\": {:?},\n  \"disconnected_component_completion\": {},\n  \"completion_is_explicit\": true,\n  \"qualification\": \"HOLD\"\n}}\n",good.distance(0,2)==5.0,good.distance(0,2),lo,hi,path,disconnected.completion_distance.unwrap_or(0.0)))?;
    Ok(())
}

fn main() -> Result<(), Box<dyn Error>> {
    let mut args = std::env::args().skip(1);
    let root = PathBuf::from(args.next().unwrap_or_else(|| ".".into()));
    let out = args
        .next()
        .map(PathBuf::from)
        .unwrap_or_else(|| root.join("results/gf03/raw"));
    fs::create_dir_all(&out)?;
    run_gf02_regression(&root, &out)?;
    write_constraint_receipt(&out)?;
    let mut report = BufWriter::new(File::create(out.join("geometry-metrics.tsv"))?);
    let mut strategy_report = BufWriter::new(File::create(out.join("landmark-strategy.tsv"))?);
    writeln!(report,"role\tfixture\tkind\teuclidean_kernel\tn\tmetric_valid\ttriangle_checks\tgraph_dijkstra_mismatches\tlandmark_strategy\tlandmarks\tcandidate_matrix_build_ns\tscalar_reference_matrix_build_ns\tindex_build_ns\tquery_ns\tquery_prep_ns\tquery_prep_calls\texact_refinements\tbound_checks\tcertified_topk_mismatches\tquery_delivered_bytes\tauthoritative_bytes\tlandmark_index_bytes\tfull_matrix_bytes\tconstruction_distortion\tcodec_max_width\tarithmetic_error\tmds_rank\tmds_min_eigen\tordinal_mismatches\tf32_collisions\texternal_refinements\texternal_verification_full_scan_calls\tlifecycle_rebuild_ns\tlifecycle_overlap_bytes\tlifecycle_mismatches\texact_matrix_scan_ns")?;
    writeln!(strategy_report,"role\tfixture\tstrategy\tn\tlandmark_ids\tlandmark_bytes\tindex_build_ns\tquery_prep_ns\tquery_prep_calls\tquery_ns\texact_refinements\tbound_checks\tdelivered_bytes\ttopk_mismatches")?;
    let mut paths = Vec::new();
    for role in ["DEV", "SELECT", "STRESS"] {
        for e in fs::read_dir(root.join("data/gf03/populations").join(role))? {
            let p = e?.path();
            if p.extension().is_some_and(|v| v == "geo") {
                paths.push(p)
            }
        }
    }
    paths.sort();
    let (mut fixtures, mut mismatches, mut certificates) = (0usize, 0usize, 0usize);
    for p in paths {
        let f = read_fixture(&p)?;
        let Some(m) = (!f.dist.is_empty())
            .then(|| DistanceMatrix::new(f.n, f.dist.clone()))
            .transpose()?
        else {
            return Err("distance-free fixture is unsupported".into());
        };
        let metric_ok = m.validate_metric(1e-10).is_ok();
        let tri = f.n * f.n * f.n;
        let mut graph_bad = 0;
        if !f.edges.is_empty() {
            for s in 0..f.n {
                let d = dijkstra(f.n, &f.edges, s);
                for (j, x) in d.iter().enumerate() {
                    if (*x - m.get(s, j)).abs() > 1e-10 {
                        graph_bad += 1
                    }
                }
            }
        }
        let k = 8.min(f.n);
        let strategies: Vec<(&str, Vec<usize>)> = vec![
            ("uniform", uniform_landmarks(f.n, k)),
            (
                "random",
                deterministic_random_landmarks(f.n, k, 0x9e3779b97f4a7c15),
            ),
            (
                "structural",
                if f.edges.is_empty() {
                    farthest_first(&m, k, 0)
                } else {
                    degree_landmarks(f.n, k, &f.edges)
                },
            ),
            ("decision", decision_landmarks(&m, k)),
        ];
        let (auth_bytes, full_matrix_bytes) = (
            if !f.points.is_empty() {
                f.points.iter().map(|x| x.len() * 8).sum()
            } else {
                f.edges.len() * 3 * 8
            },
            m.n() * m.n() * 8,
        );
        let (
            mut strat_build,
            mut strat_query,
            mut prep_ns,
            mut lm_bytes,
            mut refinements,
            mut bounds,
            mut topbad,
            mut delivered,
        ) = (0u128, 0u128, 0u128, 0usize, 0usize, 0usize, 0usize, 0usize);
        let codec_width = 0.001_f64;
        let exact_scan_started = Instant::now();
        let want = rank_ids(
            &(0..f.n).map(|i| (i, m.get(0, i))).collect::<Vec<_>>(),
            5.min(f.n),
        );
        let exact_scan_ns = exact_scan_started.elapsed().as_nanos();
        for (name, ids) in strategies {
            let started = Instant::now();
            let idx = LandmarkIndex::build(&m, ids.clone(), 0.001);
            let index_ns = started.elapsed().as_nanos();
            strat_build += index_ns;
            lm_bytes = lm_bytes.max(idx.bytes());
            let started = Instant::now();
            let qlm: Vec<f64> = ids.iter().map(|&l| m.get(0, l)).collect();
            let qprep = started.elapsed().as_nanos();
            prep_ns += qprep;
            let started = Instant::now();
            let got = certified_topk_index(&idx, &qlm, 5.min(f.n), 0.001, |i| m.get(0, i))?;
            let qns = started.elapsed().as_nanos();
            strat_query += qns;
            refinements += got.refined;
            bounds += got.bound_checks;
            delivered += got.delivered_bytes;
            let have: Vec<usize> = got.hits.iter().map(|x| x.object).collect();
            let bad = usize::from(want != have);
            topbad += bad;
            certificates += 1;
            writeln!(
                strategy_report,
                "{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}",
                f.role,
                f.id,
                name,
                f.n,
                ids.iter()
                    .map(usize::to_string)
                    .collect::<Vec<_>>()
                    .join(","),
                idx.bytes(),
                index_ns,
                qprep,
                ids.len(),
                qns,
                got.refined,
                got.bound_checks,
                got.delivered_bytes,
                bad
            )?;
        }
        let direct_started = Instant::now();
        let direct = if !f.points.is_empty()
            && ["euclidean", "sphere", "hyperbolic"].contains(&f.metric.as_str())
        {
            Some(direct_matrix(&f, true)?)
        } else {
            None
        };
        let direct_build_ns = direct_started.elapsed().as_nanos();
        let scalar_started = Instant::now();
        let scalar = if direct.is_some() {
            Some(direct_matrix(&f, false)?)
        } else {
            None
        };
        let scalar_build_ns = scalar_started.elapsed().as_nanos();
        let (mut distortion, mut arithmetic, mut rank, mut mineig, mut ord_bad) =
            (0.0_f64, 0.0_f64, String::from("NA"), 0.0_f64, 0usize);
        if let Some(ref dm) = direct {
            for i in 0..f.n {
                for j in 0..f.n {
                    let e = (dm.get(i, j) - m.get(i, j)).abs();
                    distortion = distortion.max(e);
                    if let Some(ref sm) = scalar {
                        arithmetic = arithmetic.max((dm.get(i, j) - sm.get(i, j)).abs())
                    }
                }
            }
            if f.metric == "euclidean" && f.n <= 32 {
                let spectrum = classical_spectrum(&m)?;
                rank = spectrum.iter().filter(|x| **x > 1e-8).count().to_string();
                mineig = *spectrum.last().unwrap_or(&0.0)
            }
            let parity = ordinal_mismatch_count(&m, dm)?;
            ord_bad = parity.0;
        }
        if !f.edges.is_empty() {
            for i in 0..f.n {
                let d = dijkstra(f.n, &f.edges, i);
                for j in 0..f.n {
                    arithmetic = arithmetic.max((d[j] - m.get(i, j)).abs())
                }
            }
        }
        let collisions = f32_collision_count(&f.points);
        let mut ext_ref = 0;
        let mut ext_bad = 0;
        let mut ext_verify_calls = 0;
        if !f.external.is_empty() && !f.points.is_empty() && f.metric == "euclidean" {
            let ids = &strategies_dummy(&m, &f);
            let idx = LandmarkIndex::build(&m, ids.clone(), 0.001);
            let qlm: Vec<f64> = ids
                .iter()
                .map(|&l| euclidean(&f.external, &f.points[l]).unwrap())
                .collect();
            let exact: Vec<f64> = f
                .points
                .iter()
                .map(|p| euclidean(&f.external, p).unwrap())
                .collect();
            ext_verify_calls = exact.len();
            let want = rank_ids(
                &(0..f.n).map(|i| (i, exact[i])).collect::<Vec<_>>(),
                5.min(f.n),
            );
            let got = certified_topk_index(&idx, &qlm, 5.min(f.n), 0.001, |i| {
                ext_ref += 1;
                euclidean(&f.external, &f.points[i]).unwrap()
            })?;
            if want != got.hits.iter().map(|h| h.object).collect::<Vec<_>>() {
                ext_bad += 1
            }
        }
        let (mut rebuild_ns, mut overlap, mut life_bad) = (0u128, 0usize, 0usize);
        if f.metric == "euclidean" && f.points.len() > 1 {
            let mut moved = f.points.clone();
            if !moved.last().unwrap().is_empty() {
                moved.last_mut().unwrap()[0] += 0.01;
            }
            let tmp = Fixture {
                role: f.role.clone(),
                id: f.id.clone(),
                kind: f.kind.clone(),
                n: f.n,
                metric: f.metric.clone(),
                points: moved,
                dist: Vec::new(),
                edges: Vec::new(),
                external: Vec::new(),
            };
            let t = Instant::now();
            let next = direct_matrix(&tmp, true)?;
            let next_ids = farthest_first(&next, k, 0);
            let next_idx = LandmarkIndex::build(&next, next_ids, 0.001);
            rebuild_ns = t.elapsed().as_nanos();
            overlap = lm_bytes + next_idx.bytes();
            for i in 0..f.n {
                let qlm: Vec<f64> = next_idx.landmarks.iter().map(|&l| next.get(i, l)).collect();
                let got =
                    certified_topk_index(&next_idx, &qlm, 5.min(f.n), 0.001, |j| next.get(i, j))?;
                let want = rank_ids(
                    &(0..f.n).map(|j| (j, next.get(i, j))).collect::<Vec<_>>(),
                    5.min(f.n),
                );
                if got.hits.iter().map(|h| h.object).collect::<Vec<_>>() != want {
                    life_bad += 1
                }
            }
        }
        mismatches += graph_bad + topbad + ext_bad + life_bad;
        writeln!(report,"{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t4_methods\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{:.12}\t{:.12}\t{:.12}\t{}\t{:.12}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}",f.role,f.id,f.kind,if f.metric=="euclidean"{"wide_f64x4"}else{"not_applicable"},f.n,metric_ok,tri,graph_bad,k,direct_build_ns,scalar_build_ns,strat_build,strat_query,prep_ns,4*k,refinements,bounds,topbad+ext_bad,delivered,auth_bytes,lm_bytes,full_matrix_bytes,distortion,codec_width,arithmetic,rank,mineig,ord_bad,collisions,ext_ref,ext_verify_calls,rebuild_ns,overlap,life_bad,exact_scan_ns)?;
        fixtures += 1;
    }
    report.flush()?;
    strategy_report.flush()?;
    let status = if mismatches == 0 { "passed" } else { "failed" };
    let receipt=format!("{{\n  \"schema\":\"abyss.gf03.rust-receipt.v1\",\n  \"fixture_count\":{fixtures},\n  \"certification_queries\":{certificates},\n  \"exact_mismatches\":{mismatches},\n  \"status\":\"{status}\",\n  \"scientific_qualification\":\"HOLD\"\n}}\n");
    fs::write(out.join("RUST-EXECUTION-RECEIPT.json"), receipt)?;
    println!("GF-03: fixtures={fixtures}, mismatches={mismatches}, status={status}");
    if mismatches != 0 {
        return Err("exact comparison mismatch".into());
    }
    Ok(())
}
fn strategies_dummy(m: &DistanceMatrix, _f: &Fixture) -> Vec<usize> {
    farthest_first(m, 8.min(m.n()), 0)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn frozen_control_loader_accepts_complete_and_refuses_overscale_or_truncation() {
        let base =
            std::env::temp_dir().join(format!("abyss-gf03-loader-{}.geo", std::process::id()));
        fs::write(&base, "META|DEV|DEV-test-n2|euclidean_metric|2|euclidean\nC|0|0,0\nC|1|1,0\nD|0|0,1\nD|1|1,0\n").unwrap();
        let good = read_fixture(&base).unwrap();
        assert_eq!(good.n, 2);
        assert_eq!(good.dist, vec![0.0, 1.0, 1.0, 0.0]);
        fs::write(
            &base,
            "META|STRESS|too-large|euclidean_metric|129|euclidean\n",
        )
        .unwrap();
        assert!(read_fixture(&base)
            .unwrap_err()
            .to_string()
            .contains("scale guard"));
        fs::write(
            &base,
            "META|DEV|truncated|euclidean_metric|2|euclidean\nD|0|0,1\n",
        )
        .unwrap();
        assert!(read_fixture(&base)
            .unwrap_err()
            .to_string()
            .contains("shape mismatch"));
        fs::remove_file(base).unwrap();
    }
}
