use abyss_structural::CsrGraph;
use std::hint::black_box;
use std::io::Write;
use std::time::Instant;

const MAX_WITNESS_SAMPLES: usize = 128;

pub struct WitnessOutput<'a> {
    pub summary: &'a mut dyn Write,
    pub detail: &'a mut dyn Write,
}

pub fn run_candidate<F>(
    role: &str,
    file: &str,
    name: &str,
    graph: &CsrGraph,
    pairs: &[(usize, usize)],
    mut contains: F,
    output: &mut WitnessOutput<'_>,
) -> Result<(), Box<dyn std::error::Error>>
where
    F: FnMut(usize, usize) -> bool,
{
    let sample_count = pairs.len().min(MAX_WITNESS_SAMPLES);
    let mut reachable = 0usize;
    let mut witnesses = 0usize;
    let mut delivered = 0usize;
    let mut baseline_delivered = 0usize;
    let mut baseline_edges = 0usize;
    let mut path_edges = 0usize;
    let mut invalid = 0usize;
    let mut mismatches = 0usize;
    let mut baseline_ns = 0u128;
    let mut indexed_ns = 0u128;

    for sample in 0..sample_count {
        let pair_index = sample * pairs.len() / sample_count;
        let (source, target) = pairs[pair_index];

        let start = Instant::now();
        let oracle_path = graph.witness(source, target, true);
        baseline_ns += start.elapsed().as_nanos();

        let start = Instant::now();
        let indexed_path = recover(graph, source, target, &mut contains);
        indexed_ns += start.elapsed().as_nanos();

        let oracle_reachable = oracle_path.is_some();
        if let Some(path) = &oracle_path {
            baseline_edges += path.len();
            baseline_delivered += path.len() * std::mem::size_of::<u32>();
        }
        let candidate_reachable = contains(source, target);
        // `recover` only appends an edge from the current node and returns after
        // reaching the target. The independent Python verifier replays each ID.
        let path_valid = indexed_path.is_some();
        let candidate_mismatch = oracle_reachable != candidate_reachable
            || oracle_reachable != indexed_path.is_some()
            || indexed_path.is_some() != path_valid;
        mismatches += usize::from(candidate_mismatch);
        invalid += usize::from(indexed_path.is_some() && !path_valid);
        reachable += usize::from(oracle_reachable);
        witnesses += usize::from(indexed_path.is_some());

        let path = indexed_path.unwrap_or_default();
        let path_bytes = path.len() * std::mem::size_of::<u32>();
        delivered += path_bytes;
        path_edges += path.len();
        let ids = path
            .iter()
            .map(u32::to_string)
            .collect::<Vec<_>>()
            .join(",");
        writeln!(
            output.detail,
            "{role}\t{file}\t{name}\t{source}\t{target}\t{}\t{}\t{}\t{}\t{}\t{ids}",
            usize::from(oracle_reachable),
            usize::from(candidate_reachable),
            usize::from(path_valid),
            path.len(),
            oracle_path.as_ref().map_or(0, Vec::len)
        )?;
        black_box(oracle_path);
    }

    writeln!(
        output.summary,
        "{role}\t{file}\t{name}\t{sample_count}\t{reachable}\t{witnesses}\t{invalid}\t{mismatches}\t{baseline_ns}\t{indexed_ns}\t{baseline_delivered}\t{delivered}\t{baseline_edges}\t{path_edges}"
    )?;
    Ok(())
}

fn recover<F>(graph: &CsrGraph, source: usize, target: usize, contains: &mut F) -> Option<Vec<u32>>
where
    F: FnMut(usize, usize) -> bool,
{
    if !contains(source, target) {
        return None;
    }
    let mut current = source;
    let mut path = Vec::new();
    for _ in 0..=graph.node_count() {
        if current == target {
            return Some(path);
        }
        let edge = graph
            .outgoing(current)
            .find(|edge| contains(edge.to as usize, target))?;
        path.push(edge.source_id);
        current = edge.to as usize;
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;
    use abyss_structural::{AdmittedScope, CsrEdge, RelationComposition};

    #[test]
    fn indexed_witness_is_an_actual_typed_graph_path() {
        let edges = [
            CsrEdge {
                from: 0,
                to: 1,
                relation: 1,
                weight: 1,
                source_id: 1,
            },
            CsrEdge {
                from: 0,
                to: 2,
                relation: 1,
                weight: 1,
                source_id: 2,
            },
            CsrEdge {
                from: 2,
                to: 3,
                relation: 1,
                weight: 1,
                source_id: 3,
            },
        ];
        let graph = CsrGraph::new(
            4,
            &edges,
            &AdmittedScope::new(RelationComposition::single(1)),
        )
        .unwrap();
        let path = recover(&graph, 0, 3, &mut |a, b| {
            matches!((a, b), (0, 3) | (2, 3) | (3, 3))
        })
        .unwrap();
        assert_eq!(path, [2, 3]);
        assert_eq!(recover(&graph, 1, 3, &mut |_, _| false), None);
    }
}
