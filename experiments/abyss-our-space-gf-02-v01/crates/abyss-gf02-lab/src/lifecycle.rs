use abyss_structural::{
    AdmittedScope, ChainSuffixIndex, CsrEdge, CsrGraph, ForestPolicy, IntervalIndex,
    RelationComposition, ResidualIndex, ResidualKind, RootedForest, SparseIncidence,
};
use std::error::Error;
use std::io::Write;
use std::mem::size_of_val;
use std::time::Instant;

struct Bundle {
    bytes: usize,
    graph: CsrGraph,
    _forest: Option<RootedForest>,
    interval: Option<IntervalIndex>,
    chain: Option<ChainSuffixIndex>,
    residuals: Vec<ResidualIndex>,
    _incidence: Option<SparseIncidence>,
}

fn build_bundle(n: usize, raw: &[CsrEdge]) -> Result<Bundle, Box<dyn Error>> {
    let scope = AdmittedScope::new(RelationComposition::authorized(vec![1])?);
    let graph = CsrGraph::new(n, raw, &scope)?;
    let mut bytes = graph.estimated_bytes();
    let mut interval = None;
    let mut chain = None;
    let mut residuals = Vec::new();
    let mut retained_forest = None;
    let mut incidence = None;
    if graph.is_dag() {
        let forest = RootedForest::from_graph(&graph, ForestPolicy::LowestParentId)?;
        bytes += forest.estimated_bytes();
        if let Ok(index) = IntervalIndex::build(&graph) {
            bytes += index.storage_bytes();
            interval = Some(index);
        }
        if let Ok(index) = ChainSuffixIndex::build(&graph) {
            bytes += index.stats().storage_bytes;
            chain = Some(index);
        }
        for kind in [
            ResidualKind::EdgeIndexed,
            ResidualKind::HeadGrouped,
            ResidualKind::TailGrouped,
            ResidualKind::Asymmetric,
        ] {
            if let Ok(index) = ResidualIndex::build(&graph, forest.clone(), kind) {
                bytes += index.stats().storage_bytes;
                residuals.push(index);
            }
        }
        if graph.edge_count() + forest.roots().len() == n {
            if let Ok(index) = SparseIncidence::build(&forest) {
                bytes += index.storage_bytes();
                incidence = Some(index);
            }
        }
        retained_forest = Some(forest);
    }
    Ok(Bundle {
        bytes,
        graph,
        _forest: retained_forest,
        interval,
        chain,
        residuals,
        _incidence: incidence,
    })
}

#[allow(clippy::too_many_arguments)]
pub fn run(
    role: &str,
    file: &str,
    n: usize,
    raw: &[CsrEdge],
    old_graph: &CsrGraph,
    fixture_bytes: usize,
    out: &mut impl Write,
    parity: &mut impl Write,
) -> Result<(), Box<dyn Error>> {
    let old = build_bundle(n, raw)?;
    let old_retained = fixture_bytes + size_of_val(raw) + old.bytes;

    let prep = Instant::now();
    let same = raw.to_vec();
    let prep_ns = prep.elapsed().as_nanos();
    write_case(
        role,
        file,
        "reconstruction",
        n,
        same,
        old_retained,
        prep_ns,
        out,
        parity,
    )?;

    let prep = Instant::now();
    let mut sink = raw.to_vec();
    sink.push(CsrEdge {
        from: 0,
        to: n as u32,
        relation: 1,
        weight: 1,
        source_id: sink.len() as u32 + 1,
    });
    let prep_ns = prep.elapsed().as_nanos();
    write_case(
        role,
        file,
        "append_only_sink",
        n + 1,
        sink,
        old_retained,
        prep_ns,
        out,
        parity,
    )?;

    if old_graph.is_dag() {
        let prep = Instant::now();
        let mut insertion = None;
        'search: for a in 0..n {
            for b in 0..n {
                if a != b
                    && !old_graph.reachable(a, b, false)
                    && !old_graph.reachable(b, a, false)
                    && !raw
                        .iter()
                        .any(|e| e.from as usize == a && e.to as usize == b)
                {
                    insertion = Some((a, b));
                    break 'search;
                }
            }
        }
        if let Some((a, b)) = insertion {
            let mut changed = raw.to_vec();
            changed.push(CsrEdge {
                from: a as u32,
                to: b as u32,
                relation: 1,
                weight: 1,
                source_id: changed.len() as u32 + 1,
            });
            let prep_ns = prep.elapsed().as_nanos();
            write_case(
                role,
                file,
                "existing_vertex_edge_insert",
                n,
                changed,
                old_retained,
                prep_ns,
                out,
                parity,
            )?;
        }

        if !raw.is_empty() {
            let prep = Instant::now();
            let mut deleted = raw.to_vec();
            deleted.remove(0);
            let prep_ns = prep.elapsed().as_nanos();
            write_case(
                role,
                file,
                "edge_deletion",
                n,
                deleted,
                old_retained,
                prep_ns,
                out,
                parity,
            )?;
        }

        let prep = Instant::now();
        let reverse = (0..n)
            .flat_map(|a| (0..n).map(move |b| (a, b)))
            .find(|&(a, b)| {
                a != b
                    && old_graph.reachable(a, b, false)
                    && !raw
                        .iter()
                        .any(|e| e.from as usize == b && e.to as usize == a)
            });
        if let Some((a, b)) = reverse {
            let mut cyclic = raw.to_vec();
            cyclic.push(CsrEdge {
                from: b as u32,
                to: a as u32,
                relation: 1,
                weight: 1,
                source_id: cyclic.len() as u32 + 1,
            });
            let prep_ns = prep.elapsed().as_nanos();
            write_case(
                role,
                file,
                "cycle_forming_insert",
                n,
                cyclic,
                old_retained,
                prep_ns,
                out,
                parity,
            )?;
        }
    }
    Ok(())
}

#[allow(clippy::too_many_arguments)]
fn write_case(
    role: &str,
    file: &str,
    scenario: &str,
    n: usize,
    raw: Vec<CsrEdge>,
    old_retained: usize,
    prep_ns: u128,
    out: &mut impl Write,
    parity: &mut impl Write,
) -> Result<(), Box<dyn Error>> {
    let start = Instant::now();
    let bundle = build_bundle(n, &raw)?;
    let rebuild_ns = start.elapsed().as_nanos();
    let oracle = floyd_closure(n, &raw);
    let mut mismatches = 0usize;
    for a in 0..n {
        for b in 0..n {
            let expected = oracle[a * n + b];
            let graph_value = bundle.graph.reachable(a, b, true);
            if graph_value != expected {
                mismatches += 1;
            }
            if let Some(ix) = &bundle.interval {
                if ix.contains(a, b) != expected {
                    mismatches += 1;
                }
            }
            if let Some(ix) = &bundle.chain {
                if ix.contains(a, b) != expected {
                    mismatches += 1;
                }
            }
            let residual_values = bundle
                .residuals
                .iter()
                .map(|ix| usize::from(ix.contains(a, b)).to_string())
                .collect::<Vec<_>>()
                .join(",");
            for ix in &bundle.residuals {
                if ix.contains(a, b) != expected {
                    mismatches += 1;
                }
            }
            writeln!(
                parity,
                "{role}\t{file}\t{scenario}\t{a}\t{b}\t{}\t{}\t{}\t{}\t{residual_values}",
                usize::from(expected),
                usize::from(graph_value),
                bundle
                    .interval
                    .as_ref()
                    .map_or(-1, |ix| i8::from(ix.contains(a, b))),
                bundle
                    .chain
                    .as_ref()
                    .map_or(-1, |ix| i8::from(ix.contains(a, b)))
            )?;
        }
    }
    let new_retained = size_of_val(raw.as_slice()) + bundle.bytes;
    let overlap = old_retained.saturating_add(new_retained);
    let cycle = scenario == "cycle_forming_insert" && !bundle.graph.is_dag();
    let status = if mismatches != 0 {
        "parity_mismatch"
    } else if cycle {
        "cycle_detected_parity_pass"
    } else {
        "rebuild_parity_pass"
    };
    writeln!(out,"{role}\t{file}\t{scenario}\t{status}\t{old_retained}\t{new_retained}\t{overlap}\t{prep_ns}\t{rebuild_ns}\t{}\t{mismatches}",n*n)?;
    Ok(())
}

fn floyd_closure(n: usize, raw: &[CsrEdge]) -> Vec<bool> {
    let mut closure = vec![false; n * n];
    for e in raw.iter().filter(|e| e.relation == 1) {
        let a = e.from as usize;
        let b = e.to as usize;
        if a < n && b < n {
            closure[a * n + b] = true;
        }
    }
    for i in 0..n {
        closure[i * n + i] = true;
    }
    for k in 0..n {
        for i in 0..n {
            if closure[i * n + k] {
                for j in 0..n {
                    closure[i * n + j] |= closure[k * n + j];
                }
            }
        }
    }
    closure
}
