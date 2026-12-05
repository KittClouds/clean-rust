use std::env;
use std::error::Error;
use std::path::PathBuf;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use genesis_graph::{
    traverse, BreadthFirst, GraphAutomaton, GraphEdge, GraphWorkspace, IncompleteReason,
    ReadOnlyGraphProvider, SearchStatus, TraversalBudget,
};
use genesis_phoenix_adapter::{build_csr_sidecar_new, Pgg2Fixture, Pgg2OpenOptions, Pgg2Sidecar};
use genesis_types::{AutomatonState, NodeId};

struct AcceptAll;

impl GraphAutomaton for AcceptAll {
    fn transition(&self, state: AutomatonState, _edge: GraphEdge) -> Option<AutomatonState> {
        Some(state)
    }
}

struct RotatingAutomaton;

impl GraphAutomaton for RotatingAutomaton {
    fn transition(&self, state: AutomatonState, edge: GraphEdge) -> Option<AutomatonState> {
        let advance = match edge.relation {
            genesis_types::RelationType::DocumentContainsChapter => 1,
            genesis_types::RelationType::ChapterContainsParagraph => 2,
            genesis_types::RelationType::ParagraphContainsSentence => 3,
            genesis_types::RelationType::DocumentContainsDynamicChunk => 0,
            _ => return None,
        };
        Some(AutomatonState((state.0 + advance) % 4))
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
struct Trace {
    status: SearchStatus,
    edges_examined: u64,
    states_discovered: usize,
    digest: [u8; 32],
}

fn trace<G: ReadOnlyGraphProvider, A: GraphAutomaton>(
    graph: &G,
    automaton: &A,
    starts: &[(NodeId, AutomatonState)],
    budget: TraversalBudget,
) -> Result<Trace, Box<dyn Error>> {
    let mut workspace = GraphWorkspace::default();
    let result = traverse(
        graph,
        automaton,
        &BreadthFirst,
        starts,
        None,
        budget,
        &mut workspace,
    )
    .map_err(|error| format!("graph traversal failed: {error:?}"))?;
    let mut hasher = blake3::Hasher::new();
    hash_status(&mut hasher, result.status);
    hasher.update(&result.edges_examined.to_le_bytes());
    hasher.update(&(result.states_discovered as u64).to_le_bytes());
    for visit in result.visits {
        hasher.update(&visit.node.0.to_le_bytes());
        hasher.update(&visit.state.0.to_le_bytes());
        hasher.update(&visit.depth.to_le_bytes());
        hasher.update(&visit.via_edge.map_or(0, |edge| edge.0).to_le_bytes());
    }
    Ok(Trace {
        status: result.status,
        edges_examined: result.edges_examined,
        states_discovered: result.states_discovered,
        digest: *hasher.finalize().as_bytes(),
    })
}

fn hash_status(hasher: &mut blake3::Hasher, status: SearchStatus) {
    let tag = match status {
        SearchStatus::TargetFound => 0,
        SearchStatus::Exhausted => 1,
        SearchStatus::Incomplete(reason) => 2 + reason as u8,
    };
    hasher.update(&[tag]);
}

fn assert_equal(label: &str, expected: Trace, actual: Trace) -> Result<(), Box<dyn Error>> {
    if expected != actual {
        return Err(
            format!("{label} traversal diverged: expected {expected:?}, got {actual:?}").into(),
        );
    }
    Ok(())
}

fn median(mut values: Vec<Duration>) -> Duration {
    values.sort_unstable();
    values[values.len() / 2]
}

fn benchmark_three(
    global: &impl ReadOnlyGraphProvider,
    csr: &impl ReadOnlyGraphProvider,
    mapped: &impl ReadOnlyGraphProvider,
    starts: &[(NodeId, AutomatonState)],
    budget: TraversalBudget,
    expected: Trace,
) -> Result<[Duration; 3], Box<dyn Error>> {
    let automaton = AcceptAll;
    for _ in 0..5 {
        assert_equal(
            "global warmup",
            expected,
            trace(global, &automaton, starts, budget)?,
        )?;
        assert_equal(
            "CSR warmup",
            expected,
            trace(csr, &automaton, starts, budget)?,
        )?;
        assert_equal(
            "mapped warmup",
            expected,
            trace(mapped, &automaton, starts, budget)?,
        )?;
    }
    let mut samples: [Vec<Duration>; 3] = std::array::from_fn(|_| Vec::with_capacity(75));
    for round in 0..75 {
        let first = round % 3;
        for offset in 0..3 {
            let index = (first + offset) % 3;
            let started = Instant::now();
            let actual = match index {
                0 => trace(global, &automaton, starts, budget)?,
                1 => trace(csr, &automaton, starts, budget)?,
                _ => trace(mapped, &automaton, starts, budget)?,
            };
            samples[index].push(started.elapsed());
            assert_equal("alternating traversal", expected, actual)?;
        }
    }
    Ok([
        median(std::mem::take(&mut samples[0])),
        median(std::mem::take(&mut samples[1])),
        median(std::mem::take(&mut samples[2])),
    ])
}

fn compare_case<G, C, M, A>(
    label: &str,
    providers: (&G, &C, &M),
    automaton: &A,
    starts: &[(NodeId, AutomatonState)],
    budget: TraversalBudget,
    required_status: Option<SearchStatus>,
) -> Result<Trace, Box<dyn Error>>
where
    G: ReadOnlyGraphProvider,
    C: ReadOnlyGraphProvider,
    M: ReadOnlyGraphProvider,
    A: GraphAutomaton,
{
    let (global, csr, mapped) = providers;
    let expected = trace(global, automaton, starts, budget)?;
    if required_status.is_some_and(|status| expected.status != status) {
        return Err(format!(
            "{label} did not exercise the expected status: {:?}",
            expected.status
        )
        .into());
    }
    assert_equal(label, expected, trace(csr, automaton, starts, budget)?)?;
    assert_equal(label, expected, trace(mapped, automaton, starts, budget)?)?;
    println!(
        "case={label} status={:?} edges={} states={} parity=exact",
        expected.status, expected.edges_examined, expected.states_discovered
    );
    Ok(expected)
}

fn unique_temp_sidecar() -> Result<PathBuf, Box<dyn Error>> {
    let ticks = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos();
    Ok(env::temp_dir().join(format!("genesis-r05-{}-{ticks}.gcsr", std::process::id())))
}

fn main() -> Result<(), Box<dyn Error>> {
    let persistent_sidecar = env::args_os().nth(1).map(PathBuf::from);
    let sidecar_path = persistent_sidecar.clone().unwrap_or(unique_temp_sidecar()?);
    let fixture = Pgg2Fixture::open(
        Pgg2OpenOptions::selected_path(),
        Pgg2OpenOptions::selected_r05_entity_candidate(),
    )?;
    let stats = fixture.stats();
    let binding = fixture.binding();
    let csr = fixture.build_transient_csr()?;
    let sidecar_receipt = build_csr_sidecar_new(&fixture, &sidecar_path)?;
    let mapped = Pgg2Sidecar::open(&sidecar_path, binding, sidecar_receipt.file_sha256)?;

    if stats.structural_edge_count == 0 || fixture.node_ids().len() < 2 {
        return Err("selected fixture lacks the structural graph needed for budget checks".into());
    }
    let global = fixture.global_edge_scan();
    let root = fixture.root_node();
    let (max_degree_node, max_degree) = find_max_degree_node(&global, fixture.node_ids())?;
    let full_starts = [(root, AutomatonState(0))];
    let frontier_starts = [(max_degree_node, AutomatonState(0))];
    if max_degree < 2 {
        return Err("selected fixture cannot exercise frontier exhaustion during expansion".into());
    }
    let full_budget = TraversalBudget::new(
        (stats.structural_edge_count as u64).saturating_add(1),
        fixture.node_ids().len().max(1),
        fixture.node_ids().len().max(1),
        4_096,
    );
    let accept_all = AcceptAll;
    let providers = (&global, &csr, &mapped);
    let baseline = compare_case(
        "full",
        providers,
        &accept_all,
        &full_starts,
        full_budget,
        Some(SearchStatus::Exhausted),
    )?;
    let frontier_budget = TraversalBudget::new(100, 1, 100, 10);
    compare_case(
        "max_frontier",
        providers,
        &accept_all,
        &frontier_starts,
        frontier_budget,
        Some(SearchStatus::Incomplete(IncompleteReason::FrontierBudget)),
    )?;

    let source_nodes: Vec<_> = fixture.structural_source_nodes().collect();
    let mut varied_starts = Vec::with_capacity(source_nodes.len() * 4);
    for node in &source_nodes {
        for state in 0..4 {
            varied_starts.push((*node, AutomatonState(state)));
        }
    }
    if varied_starts.len() > 32_768 {
        return Err(
            "fixture requires more start states than the bounded qualification allows".into(),
        );
    }
    let varied_automaton = RotatingAutomaton;
    let varied_budget = TraversalBudget::new(20_000, 40_000, 100_000, 4_096);
    compare_case(
        "multi_start_multi_state_full",
        providers,
        &varied_automaton,
        &varied_starts,
        varied_budget,
        Some(SearchStatus::Exhausted),
    )?;
    println!(
        "varied_starts={} distinct_nodes={} initial_automaton_states=4",
        varied_starts.len(),
        source_nodes.len()
    );
    for edge_cap in [1_u64, 37, 379, 1_895, 7_580, 15_000] {
        let budget = TraversalBudget::new(edge_cap, 40_000, 100_000, 4_096);
        compare_case(
            &format!("multi_start_edge_budget_{edge_cap}"),
            providers,
            &varied_automaton,
            &varied_starts,
            budget,
            Some(SearchStatus::Incomplete(IncompleteReason::EdgeBudget)),
        )?;
    }

    let [global_median, csr_median, mapped_median] =
        benchmark_three(&global, &csr, &mapped, &full_starts, full_budget, baseline)?;
    println!(
        "fixture_bytes={} nodes={} edges={}",
        stats.pgg2_bytes, stats.node_count, stats.structural_edge_count
    );
    println!("pgg2_sha256={}", hex(&binding.file_sha256));
    println!("generation_hash={}", hex(&binding.generation_hash));
    println!(
        "decoder_crosscheck=exact structural_page_blake3={}",
        hex(&stats.structural_page_blake3)
    );
    println!("node_mapping_sha256={}", hex(&binding.node_mapping_sha256));
    println!(
        "review_authority_blake3={}",
        hex(&binding.review_authority.snapshot_blake3)
    );
    println!(
        "sidecar_bytes={} sidecar_sha256={}",
        sidecar_receipt.bytes,
        hex(&sidecar_receipt.file_sha256)
    );
    println!("benchmark=5_warmups_75_alternating_rounds median_full_traversal_us global_scan={} transient_csr={} mmap_sidecar={}", global_median.as_micros(), csr_median.as_micros(), mapped_median.as_micros());

    drop(mapped);
    if persistent_sidecar.is_none() {
        std::fs::remove_file(&sidecar_path)?;
    } else {
        println!("sidecar_path={}", sidecar_path.display());
    }
    Ok(())
}

fn find_max_degree_node<G: ReadOnlyGraphProvider>(
    graph: &G,
    nodes: &[NodeId],
) -> Result<(NodeId, u32), Box<dyn Error>> {
    let mut best = None;
    for node in nodes {
        let degree = match graph.out_degree_hint(*node) {
            Some(degree) => degree,
            None => count_neighbors(graph, *node)?,
        };
        if best.is_none_or(|(_, best_degree)| degree > best_degree) {
            best = Some((*node, degree));
        }
    }
    best.filter(|(_, degree)| *degree > 0)
        .ok_or_else(|| "no node has outgoing structural edges".into())
}

fn count_neighbors<G: ReadOnlyGraphProvider>(
    graph: &G,
    node: NodeId,
) -> Result<u32, Box<dyn Error>> {
    let mut count = 0u32;
    graph
        .for_each_outgoing(node, |_| {
            count = count.saturating_add(1);
            std::ops::ControlFlow::Continue(())
        })
        .map_err(|error| format!("provider scan failed: {error:?}"))?;
    Ok(count)
}

fn hex(bytes: &[u8]) -> String {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let mut output = String::with_capacity(bytes.len() * 2);
    for byte in bytes {
        output.push(HEX[(byte >> 4) as usize] as char);
        output.push(HEX[(byte & 0x0f) as usize] as char);
    }
    output
}
