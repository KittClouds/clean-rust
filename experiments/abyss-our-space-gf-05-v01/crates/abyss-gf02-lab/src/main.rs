mod lifecycle;
mod witness;
use abyss_structural::{
    AdmittedScope, ChainSuffixIndex, CsrEdge, CsrGraph, ForestPolicy, IntervalIndex, MappedFixture,
    RelationComposition, ResidualIndex, ResidualKind, RootedForest, SparseIncidence,
};
use std::error::Error;
use std::fs::{self, File};
use std::hint::black_box;
use std::io::{BufWriter, Write};
use std::path::{Path, PathBuf};
use std::time::Instant;

const TIMED_PAIR_LIMIT: usize = 256;
const TIMED_REPETITIONS: usize = 8;

fn main() -> Result<(), Box<dyn Error>> {
    let args: Vec<String> = std::env::args().collect();
    let root = PathBuf::from(args.get(1).map(String::as_str).unwrap_or("."));
    let selected_role = args.get(2).map(String::as_str);
    let out = args
        .get(3)
        .map(PathBuf::from)
        .unwrap_or_else(|| root.join("results/gf02/lab-raw"));
    let population_root = args
        .get(4)
        .map(PathBuf::from)
        .unwrap_or_else(|| root.join("data/gf02/populations"));
    fs::create_dir_all(&out)?;
    let mut fixtures_out = BufWriter::new(File::create(out.join("fixtures.tsv"))?);
    let mut parity_out = BufWriter::new(File::create(out.join("parity.tsv"))?);
    let mut witness_out = BufWriter::new(File::create(out.join("witness.tsv"))?);
    let mut indexed_witness_out = BufWriter::new(File::create(out.join("witness-index.tsv"))?);
    let mut indexed_witness_detail_out =
        BufWriter::new(File::create(out.join("witness-index-parity.tsv"))?);
    let mut enum_out = BufWriter::new(File::create(out.join("enumeration.tsv"))?);
    let mut query_out = BufWriter::new(File::create(out.join("query-metrics.tsv"))?);
    let mut distance_out = BufWriter::new(File::create(out.join("distance.tsv"))?);
    let mut distance_parity_out = BufWriter::new(File::create(out.join("distance-parity.tsv"))?);
    let mut forest_out = BufWriter::new(File::create(out.join("forest-sensitivity.tsv"))?);
    let mut mutation_out = BufWriter::new(File::create(out.join("mutations.tsv"))?);
    let mut mutation_parity_out = BufWriter::new(File::create(out.join("mutation-parity.tsv"))?);
    let mut typed_out = BufWriter::new(File::create(out.join("typed-composition.tsv"))?);
    writeln!(fixtures_out, "role\tfile\tn\tm\tfixture_bytes\tload_ns\traw_copy_ns\tcsr_ns\tcsr_bytes\tdag\tforest_ns\tforest_bytes\tinterval_status\tinterval_ns\tinterval_bytes\tinterval_runs\tinterval_max_runs\tchain_status\tchain_ns\tchain_bytes\tchain_count\tchain_max_len\tresidual_edge_status\tresidual_edge_ns\tresidual_edge_bytes\tresidual_edge_count\tresidual_head_status\tresidual_head_ns\tresidual_head_bytes\tresidual_head_count\tresidual_tail_status\tresidual_tail_ns\tresidual_tail_bytes\tresidual_tail_count\tresidual_asym_status\tresidual_asym_ns\tresidual_asym_bytes\tresidual_asym_count\tincidence_status\tincidence_ns\tincidence_bytes\tincidence_nnz\tbatch_ns\tbatch_mismatches\tquery_count\tretained_generation_bytes")?;
    writeln!(parity_out, "role\tfile\tsource\ttarget\ta0_bfs\ttopological_filter\ttree_interval\tpolynomial_ancestry\tinterval_union\tchain_suffix\tresidual_edge\tresidual_head\tresidual_tail\tresidual_asymmetric")?;
    writeln!(witness_out, "role\tfile\tqueries\treachable\twitnesses\tinvalid\tdelivered_bytes\twitness_ns\tnonempty_self_cycle_len")?;
    writeln!(indexed_witness_out, "role\tfile\tcandidate\tsample_queries\treachable\twitnesses\tinvalid\tmismatches\tbaseline_ns\tindexed_ns\tbaseline_evidence_bytes\tcandidate_evidence_bytes\tbaseline_path_edges\tcandidate_path_edges")?;
    writeln!(indexed_witness_detail_out, "role\tfile\tcandidate\tsource\ttarget\toracle_reachable\tcandidate_reachable\tpath_present\tcandidate_path_edges\tbaseline_path_edges\tedge_ids")?;
    writeln!(enum_out, "role\tfile\tsource\tbatch_count\tbatch_mismatches\tinterval_count\tinterval_mismatches\tchain_count\tchain_mismatches\tbytes_delivered\tbatch_nodes\tinterval_nodes\tchain_nodes")?;
    writeln!(
        query_out,
        "role\tfile\toperation\tquery_samples\trepetitions\tp50_ns\tp95_ns\tp99_ns"
    )?;
    writeln!(distance_out, "role\tfile\tmetric\tqueries\tmismatches\tzero_weight_edges\tstrict_or_pseudo\tincidence_nnz\tincidence_bytes")?;
    writeln!(
        distance_parity_out,
        "role\tfile\tsource\ttarget\tlca_path_u64\tsparse_l1_u64\tsqrt_weight_l2_squared_f64"
    )?;
    writeln!(mutation_parity_out, "role\tfile\tscenario\tsource\ttarget\tfloyd_oracle\ta0_bfs\tinterval\tchain\tresidual_variants")?;
    writeln!(forest_out, "role\tfile\tpolicy\tstatus\tresidual_edges\tindex_bytes\tbuild_ns\tquery_count\tmismatches")?;
    writeln!(mutation_out, "role\tfile\tscenario\tstatus\told_retained_bytes\tnew_retained_bytes\toverlap_bytes\tmutation_prep_ns\trebuild_ns\tquery_count\tmismatches")?;
    writeln!(
        typed_out,
        "role\tfile\tone_type_reachable\tauthorized_1_2_reachable\tmixed_only_pairs"
    )?;

    let mut paths = Vec::new();
    for role in ["DEV", "SELECT", "STRESS"] {
        if selected_role.is_some_and(|selected| selected != role) {
            continue;
        }
        for item in fs::read_dir(population_root.join(role))? {
            let path = item?.path();
            if path.extension().is_some_and(|e| e == "abg") {
                paths.push((role.to_string(), path));
            }
        }
    }
    paths.sort();
    for (role, path) in paths {
        process_fixture(
            &role,
            &path,
            &mut fixtures_out,
            &mut parity_out,
            &mut witness_out,
            &mut indexed_witness_out,
            &mut indexed_witness_detail_out,
            &mut enum_out,
            &mut query_out,
            &mut distance_out,
            &mut distance_parity_out,
            &mut forest_out,
            &mut mutation_out,
            &mut mutation_parity_out,
            &mut typed_out,
        )?;
    }
    Ok(())
}

#[allow(clippy::too_many_arguments)]
fn process_fixture(
    role: &str,
    path: &Path,
    fixtures: &mut impl Write,
    parity: &mut impl Write,
    witnesses: &mut impl Write,
    indexed_witnesses: &mut impl Write,
    indexed_witness_detail: &mut impl Write,
    enumeration: &mut impl Write,
    query_metrics: &mut impl Write,
    distances: &mut impl Write,
    distance_parity: &mut impl Write,
    forest_sensitivity: &mut impl Write,
    mutations: &mut impl Write,
    mutation_parity: &mut impl Write,
    typed: &mut impl Write,
) -> Result<(), Box<dyn Error>> {
    let filename = path
        .file_name()
        .and_then(|x| x.to_str())
        .unwrap_or("unknown");
    let start = Instant::now();
    let fixture = MappedFixture::open(path)?;
    let load_ns = start.elapsed().as_nanos();
    let n = fixture.node_count();
    let fixture_bytes = fixture.bytes().len();
    let start = Instant::now();
    let mut raw = Vec::with_capacity(fixture.edge_count());
    for e in fixture.edges()? {
        raw.push(CsrEdge {
            from: e.source(),
            to: e.target(),
            relation: e.relation(),
            weight: e.weight(),
            source_id: e.source_id(),
        });
    }
    let raw_copy_ns = start.elapsed().as_nanos();
    let scope = AdmittedScope::new(RelationComposition::authorized(vec![1])?);
    let start = Instant::now();
    let graph = CsrGraph::new(n, &raw, &scope)?;
    let csr_ns = start.elapsed().as_nanos();
    let dag = graph.is_dag();
    let policies = [
        ForestPolicy::LowestParentId,
        ForestPolicy::HighestParentId,
        ForestPolicy::LowestEdgeWeight,
        ForestPolicy::HighestEdgeWeight,
    ];
    let start = Instant::now();
    let forest = if dag {
        Some(RootedForest::from_graph(&graph, policies[0])?)
    } else {
        None
    };
    let forest_ns = start.elapsed().as_nanos();
    let forest_bytes = forest.as_ref().map_or(0, RootedForest::estimated_bytes);

    let start = Instant::now();
    let interval_result = if dag {
        Some(IntervalIndex::build(&graph))
    } else {
        None
    };
    let interval_ns = start.elapsed().as_nanos();
    let interval = interval_result.as_ref().and_then(|x| x.as_ref().ok());
    let interval_status =
        interval_result
            .as_ref()
            .map_or("not_applicable".to_string(), |x| match x {
                Ok(_) => "admitted".into(),
                Err(e) => format!("refused:{e:?}"),
            });

    let start = Instant::now();
    let chain_result = if dag {
        Some(ChainSuffixIndex::build(&graph))
    } else {
        None
    };
    let chain_ns = start.elapsed().as_nanos();
    let chain = chain_result.as_ref().and_then(|x| x.as_ref().ok());
    let chain_status = chain_result
        .as_ref()
        .map_or("not_applicable".to_string(), |x| match x {
            Ok(_) => "admitted".into(),
            Err(e) => format!("refused:{e:?}"),
        });

    let kinds = [
        ResidualKind::EdgeIndexed,
        ResidualKind::HeadGrouped,
        ResidualKind::TailGrouped,
        ResidualKind::Asymmetric,
    ];
    let mut residual_results = Vec::with_capacity(kinds.len());
    let mut residual_ns = Vec::with_capacity(kinds.len());
    for kind in kinds {
        let start = Instant::now();
        let result = forest
            .as_ref()
            .map(|f| ResidualIndex::build(&graph, f.clone(), kind));
        residual_ns.push(start.elapsed().as_nanos());
        residual_results.push(result);
    }
    let residuals: Vec<Option<&ResidualIndex>> = residual_results
        .iter()
        .map(|x| x.as_ref().and_then(|r| r.as_ref().ok()))
        .collect();
    let incidence_result = forest
        .as_ref()
        .filter(|f| graph.edge_count() + f.roots().len() == n)
        .map(SparseIncidence::build);
    let incidence_ns = start.elapsed().as_nanos();
    let incidence = incidence_result.as_ref().and_then(|x| x.as_ref().ok());

    let mut state = fixture.seed();
    let pair_count = if n <= 128 {
        n * n
    } else if n <= 4096 {
        512
    } else {
        128
    };
    let mut pairs = Vec::with_capacity(pair_count);
    if n <= 128 {
        for a in 0..n {
            for b in 0..n {
                pairs.push((a, b));
            }
        }
    } else {
        for i in 0..pair_count {
            let a = splitmix(&mut state) as usize % n;
            let b = splitmix(&mut state) as usize % n;
            if i < 8 {
                pairs.push((i % n, (i * 17) % n));
            } else {
                pairs.push((a, b));
            }
        }
    }
    let sources: Vec<usize> = (0..n).step_by((n / 8).max(1)).take(8).collect();
    let start = Instant::now();
    let batch = graph.reachable_many(&sources);
    let batch_ns = start.elapsed().as_nanos();
    let mut batch_mismatches = 0usize;
    for (i, &source) in sources.iter().enumerate() {
        for target in 0..n {
            if batch[i].contains(&(target as u32)) != graph.reachable(source, target, true) {
                batch_mismatches += 1;
            }
        }
    }
    let mut witness_output = witness::WitnessOutput {
        summary: indexed_witnesses,
        detail: indexed_witness_detail,
    };
    if let Some(index) = &interval {
        witness::run_candidate(
            role,
            filename,
            "A2b_INTERVAL",
            &graph,
            &pairs,
            |a, b| index.contains(a, b),
            &mut witness_output,
        )?;
    }
    if let Some(index) = &chain {
        witness::run_candidate(
            role,
            filename,
            "A2c_CHAIN_SUFFIX",
            &graph,
            &pairs,
            |a, b| index.contains(a, b),
            &mut witness_output,
        )?;
    }
    for (index, name) in residuals.iter().zip([
        "A2a_EDGE_INDEXED",
        "A2a_HEAD_GROUPED",
        "A2a_TAIL_GROUPED",
        "A2a_ASYMMETRIC",
    ]) {
        if let Some(index) = index {
            witness::run_candidate(
                role,
                filename,
                name,
                &graph,
                &pairs,
                |a, b| index.contains(a, b),
                &mut witness_output,
            )?;
        }
    }

    let mut reachable_count = 0usize;
    let mut witness_count = 0usize;
    let mut invalid = 0usize;
    let mut delivered = 0usize;
    let start = Instant::now();
    for &(a, b) in &pairs {
        let a0 = graph.reachable(a, b, true);
        reachable_count += usize::from(a0);
        let topo = if dag {
            i8::from(graph.reachable_topological(a, b, true))
        } else {
            -1
        };
        let (tree, poly) = forest.as_ref().map_or((-1, -1), |f| {
            (
                i8::from(f.is_ancestor(a, b)),
                i8::from(f.is_ancestor_polynomial(a, b)),
            )
        });
        let iv = interval.map_or(-1, |x| i8::from(x.contains(a, b)));
        let ch = chain.map_or(-1, |x| i8::from(x.contains(a, b)));
        let rv: Vec<i8> = residuals
            .iter()
            .map(|x| x.map_or(-1, |v| i8::from(v.contains(a, b))))
            .collect();
        writeln!(
            parity,
            "{role}\t{filename}\t{a}\t{b}\t{}\t{topo}\t{tree}\t{poly}\t{iv}\t{ch}\t{}\t{}\t{}\t{}",
            i8::from(a0),
            rv[0],
            rv[1],
            rv[2],
            rv[3]
        )?;
        if let Some(path_ids) = graph.witness(a, b, true) {
            witness_count += 1;
            delivered = delivered.saturating_add(path_ids.len() * 4);
            if !validate_witness(&raw, a, b, &path_ids) {
                invalid += 1;
            }
        } else if a0 {
            invalid += 1;
        }
    }
    let witness_ns = start.elapsed().as_nanos();
    let nonempty_self_cycle_len = if !dag {
        graph
            .witness(0, 0, false)
            .filter(|p| !p.is_empty() && validate_witness(&raw, 0, 0, p))
            .map_or(0, |p| p.len())
    } else {
        0
    };

    for (i, &source) in sources.iter().enumerate().take(4) {
        let mut expected = batch[i].clone();
        expected.sort_unstable();
        let ienum = interval.and_then(|ix| ix.enumerate(source));
        let cenum = chain.and_then(|ix| ix.enumerate(source));
        let imismatch = ienum.as_ref().map_or(0, |v| {
            let mut v = v.clone();
            v.sort_unstable();
            usize::from(v != expected)
        });
        let cmismatch = cenum.as_ref().map_or(0, |v| {
            let mut v = v.clone();
            v.sort_unstable();
            usize::from(v != expected)
        });
        let delivered_bytes = (batch[i].len()
            + ienum.as_ref().map_or(0, Vec::len)
            + cenum.as_ref().map_or(0, Vec::len))
            * 4;
        let batch_nodes = list_nodes(&expected);
        let mut interval_sorted = ienum.clone().unwrap_or_default();
        interval_sorted.sort_unstable();
        let mut chain_sorted = cenum.clone().unwrap_or_default();
        chain_sorted.sort_unstable();
        let interval_nodes = if ienum.is_some() {
            list_nodes(&interval_sorted)
        } else {
            String::new()
        };
        let chain_nodes = if cenum.is_some() {
            list_nodes(&chain_sorted)
        } else {
            String::new()
        };
        writeln!(enumeration,"{role}\t{filename}\t{source}\t{}\t{batch_mismatches}\t{}\t{imismatch}\t{}\t{cmismatch}\t{delivered_bytes}\t{batch_nodes}\t{interval_nodes}\t{chain_nodes}",batch[i].len(),ienum.as_ref().map_or(-1isize,|v|v.len() as isize),cenum.as_ref().map_or(-1isize,|v|v.len() as isize))?;
    }

    write_query_metrics(
        query_metrics,
        role,
        filename,
        &pairs,
        "A0_BFS",
        TIMED_REPETITIONS,
        |a, b| graph.reachable(a, b, true),
    )?;
    if dag {
        write_query_metrics(
            query_metrics,
            role,
            filename,
            &pairs,
            "A0_TOPO_FILTER",
            TIMED_REPETITIONS,
            |a, b| graph.reachable_topological(a, b, true),
        )?;
    }
    if let Some(ix) = interval {
        write_query_metrics(
            query_metrics,
            role,
            filename,
            &pairs,
            "A2b_INTERVAL",
            TIMED_REPETITIONS,
            |a, b| ix.contains(a, b),
        )?;
    }
    if let Some(ix) = chain {
        write_query_metrics(
            query_metrics,
            role,
            filename,
            &pairs,
            "A2c_CHAIN_SUFFIX",
            TIMED_REPETITIONS,
            |a, b| ix.contains(a, b),
        )?;
    }
    for (i, ix) in residuals.iter().enumerate() {
        if let Some(ix) = ix {
            write_query_metrics(
                query_metrics,
                role,
                filename,
                &pairs,
                &format!("A2a_{:?}", kinds[i]),
                TIMED_REPETITIONS,
                |a, b| ix.contains(a, b),
            )?;
        }
    }
    if let Some(f) = &forest {
        write_query_metrics(
            query_metrics,
            role,
            filename,
            &pairs,
            "A3_LCA",
            TIMED_REPETITIONS,
            |a, b| f.weighted_distance(a, b).is_some(),
        )?;
    }

    let zero_weights = raw.iter().filter(|e| e.weight == 0).count();
    if let (Some(f), Some(ix)) = (&forest, incidence) {
        let mut l1_mismatch = 0usize;
        let mut l2_mismatch = 0usize;
        for &(a, b) in &pairs {
            let expected = f.weighted_distance(a, b);
            if expected != ix.weighted_l1(a, b) {
                l1_mismatch += 1;
            }
            if expected.map(|x| x as f64) != ix.weighted_l2_squared(a, b) {
                l2_mismatch += 1;
            }
        }
        writeln!(
            distances,
            "{role}\t{filename}\tSparseL1\t{}\t{l1_mismatch}\t{zero_weights}\t{}\t{}\t{}",
            pairs.len(),
            if zero_weights == 0 {
                "strict_metric"
            } else {
                "pseudometric"
            },
            ix.incidence_nnz(),
            ix.storage_bytes()
        )?;
        writeln!(distances,"{role}\t{filename}\tSqrtWeightL2Squared\t{}\t{l2_mismatch}\t{zero_weights}\t{}\t{}\t{}",pairs.len(),if zero_weights==0{"strict_metric"}else{"pseudometric"},ix.incidence_nnz(),ix.storage_bytes())?;
        for &(a, b) in &pairs {
            let lca = f.weighted_distance(a, b);
            let l1 = ix.weighted_l1(a, b);
            let l2 = ix.weighted_l2_squared(a, b);
            writeln!(
                distance_parity,
                "{role}\t{filename}\t{a}\t{b}\t{}\t{}\t{}",
                fmt_option(lca),
                fmt_option(l1),
                l2.map_or_else(|| "NA".into(), |x| format!("{x:.0}"))
            )?;
        }
        write_query_metrics(
            query_metrics,
            role,
            filename,
            &pairs,
            "A3_SPARSE_L1",
            TIMED_REPETITIONS,
            |a, b| ix.weighted_l1(a, b).is_some(),
        )?;
    } else {
        writeln!(
            distances,
            "{role}\t{filename}\tnot_tree\t0\t0\t{zero_weights}\tnot_applicable\t0\t0"
        )?;
    }

    let mut sensitivity_counts = Vec::new();
    if dag {
        for policy in policies {
            let start = Instant::now();
            let attempt = RootedForest::from_graph(&graph, policy);
            let mut mismatch = 0usize;
            let mut count = 0usize;
            let mut bytes = 0usize;
            let status = match attempt {
                Err(e) => format!("refused:{e:?}"),
                Ok(f) => {
                    let ix = ResidualIndex::build(&graph, f.clone(), ResidualKind::EdgeIndexed);
                    match ix {
                        Err(e) => format!("refused:{e:?}"),
                        Ok(ix) => {
                            count = ix.stats().residual_edges;
                            bytes = ix.stats().storage_bytes;
                            for &(a, b) in &pairs {
                                if ix.contains(a, b) != graph.reachable(a, b, true) {
                                    mismatch += 1;
                                }
                            }
                            "admitted".into()
                        }
                    }
                }
            };
            let build_ns = start.elapsed().as_nanos();
            sensitivity_counts.push(count.to_string());
            writeln!(forest_sensitivity,"{role}\t{filename}\t{policy:?}\t{status}\t{count}\t{bytes}\t{build_ns}\t{}\t{mismatch}",pairs.len())?;
        }
    }

    let interval_bytes = interval.map_or(0, IntervalIndex::storage_bytes);
    let interval_runs = interval.map_or(0, IntervalIndex::run_count);
    let interval_max = interval.map_or(0, IntervalIndex::max_runs);
    let chain_bytes = chain.map_or(0, |x| x.stats().storage_bytes);
    let chain_count = chain.map_or(0, |x| x.stats().chain_count);
    let chain_max = chain.map_or(0, |x| x.stats().max_chain_len);
    let incidence_bytes = incidence.map_or(0, SparseIncidence::storage_bytes);
    let incidence_nnz = incidence.map_or(0, SparseIncidence::incidence_nnz);
    let residual_fields: Vec<String> = residual_results
        .iter()
        .enumerate()
        .flat_map(|(i, r)| {
            let status = match r {
                None => "not_applicable".to_string(),
                Some(Ok(_)) => "admitted".to_string(),
                Some(Err(e)) => format!("refused:{e:?}"),
            };
            let bytes = residuals[i].map_or(0, |x| x.stats().storage_bytes);
            let count = residuals[i].map_or(0, |x| x.stats().residual_edges);
            [
                status,
                residual_ns[i].to_string(),
                bytes.to_string(),
                count.to_string(),
            ]
        })
        .collect();
    let retained_bytes = fixture_bytes
        + raw.len() * std::mem::size_of::<CsrEdge>()
        + graph.estimated_bytes()
        + forest_bytes
        + interval_bytes
        + chain_bytes
        + residuals
            .iter()
            .map(|x| x.map_or(0, |v| v.stats().storage_bytes))
            .sum::<usize>()
        + incidence_bytes;
    let mut row = vec![
        role.to_string(),
        filename.to_string(),
        n.to_string(),
        graph.edge_count().to_string(),
        fixture_bytes.to_string(),
        load_ns.to_string(),
        raw_copy_ns.to_string(),
        csr_ns.to_string(),
        graph.estimated_bytes().to_string(),
        dag.to_string(),
        forest_ns.to_string(),
        forest_bytes.to_string(),
        interval_status,
        interval_ns.to_string(),
        interval_bytes.to_string(),
        interval_runs.to_string(),
        interval_max.to_string(),
        chain_status,
        chain_ns.to_string(),
        chain_bytes.to_string(),
        chain_count.to_string(),
        chain_max.to_string(),
    ];
    row.extend(residual_fields);
    row.extend([
        if incidence.is_some() {
            "admitted".into()
        } else if dag {
            "not_tree_or_refused".into()
        } else {
            "not_applicable".into()
        },
        incidence_ns.to_string(),
        incidence_bytes.to_string(),
        incidence_nnz.to_string(),
        batch_ns.to_string(),
        batch_mismatches.to_string(),
        pairs.len().to_string(),
        retained_bytes.to_string(),
    ]);
    writeln!(fixtures, "{}", row.join("\t"))?;
    writeln!(witnesses,"{role}\t{filename}\t{}\t{reachable_count}\t{witness_count}\t{invalid}\t{delivered}\t{witness_ns}\t{nonempty_self_cycle_len}",pairs.len())?;

    if filename.starts_with("typed_bridge") {
        run_typed_bridge(&raw, n, role, filename, parity, typed)?;
    }
    if role == "DEV" && n <= 128 {
        lifecycle::run(
            role,
            filename,
            n,
            &raw,
            &graph,
            fixture_bytes,
            mutations,
            mutation_parity,
        )?;
    }
    Ok(())
}

fn write_query_metrics(
    out: &mut impl Write,
    role: &str,
    file: &str,
    pairs: &[(usize, usize)],
    name: &str,
    repetitions: usize,
    mut f: impl FnMut(usize, usize) -> bool,
) -> Result<(), Box<dyn Error>> {
    let limit = pairs.len().min(TIMED_PAIR_LIMIT);
    let mut samples = Vec::with_capacity(limit);
    for &(a, b) in pairs.iter().take(limit) {
        let start = Instant::now();
        for _ in 0..repetitions {
            black_box(f(a, b));
        }
        samples.push(start.elapsed().as_nanos() / repetitions as u128);
    }
    samples.sort_unstable();
    let q = |p: usize| samples[((samples.len() - 1) * p).div_ceil(100)];
    writeln!(
        out,
        "{role}\t{file}\t{name}\t{}\t{repetitions}\t{}\t{}\t{}",
        samples.len(),
        q(50),
        q(95),
        q(99)
    )?;
    Ok(())
}
fn list_nodes(nodes: &[u32]) -> String {
    nodes
        .iter()
        .map(u32::to_string)
        .collect::<Vec<_>>()
        .join(",")
}
fn fmt_option(value: Option<u64>) -> String {
    value.map_or_else(|| "NA".into(), |x| x.to_string())
}
fn validate_witness(edges: &[CsrEdge], source: usize, target: usize, path: &[u32]) -> bool {
    let mut at = source;
    for &id in path {
        let Some(e) = id.checked_sub(1).and_then(|x| edges.get(x as usize)) else {
            return false;
        };
        if e.from as usize != at {
            return false;
        }
        at = e.to as usize;
    }
    at == target
}
fn splitmix(state: &mut u64) -> u64 {
    *state = state.wrapping_add(0x9e3779b97f4a7c15);
    let mut z = *state;
    z = (z ^ (z >> 30)).wrapping_mul(0xbf58476d1ce4e5b9);
    z = (z ^ (z >> 27)).wrapping_mul(0x94d049bb133111eb);
    z ^ (z >> 31)
}
fn run_typed_bridge(
    raw: &[CsrEdge],
    n: usize,
    role: &str,
    name: &str,
    out: &mut impl Write,
    typed: &mut impl Write,
) -> Result<(), Box<dyn Error>> {
    let one = CsrGraph::new(n, raw, &AdmittedScope::new(RelationComposition::single(1)))?;
    let both = CsrGraph::new(
        n,
        raw,
        &AdmittedScope::new(RelationComposition::authorized(vec![1, 2])?),
    )?;
    let mut one_count = 0usize;
    let mut both_count = 0usize;
    let mut mixed_only = 0usize;
    for a in 0..n {
        for b in 0..n {
            let one_r = one.reachable(a, b, true);
            let both_r = both.reachable(a, b, true);
            one_count += usize::from(one_r);
            both_count += usize::from(both_r);
            mixed_only += usize::from(both_r && !one_r);
            writeln!(
                out,
                "{role}\t{name}-authorized-1+2\t{a}\t{b}\t{}\t-1\t-1\t-1\t-1\t-1\t-1\t-1\t-1\t-1",
                i8::from(both_r)
            )?;
        }
    }
    writeln!(
        typed,
        "{role}\t{name}\t{one_count}\t{both_count}\t{mixed_only}"
    )?;
    Ok(())
}
