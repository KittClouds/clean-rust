//! The indexed selector against GR-04's scorer and against exhaustive re-scoring, and the
//! arithmetic of the codes.

use grimoire_abstraction::def::{Def, Library};
use grimoire_abstraction::node::{Node, T};
use grimoire_abstraction::rewrite::component_cost;
use grimoire_abstraction::select::description_length;
use grimoire_forge::cross::{history_from, select, select_across, spread};
use grimoire_forge::economics::{ALPHA, Code, Corpus, acquire, prequential_bits};
use grimoire_forge::transfer::load_file;
use grimoire_gr04r::History;

fn splitmix(state: &mut u64) -> u64 {
    *state = state.wrapping_add(0x9E37_79B9_7F4A_7C15);
    let mut z = *state;
    z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
    z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
    z ^ (z >> 31)
}

fn a() -> History {
    grimoire_gr04r::history(0x6704_8001)
}

fn b(n: usize) -> History {
    let programs: Vec<Node> = load_file(concat!(env!("CARGO_MANIFEST_DIR"), "/../../../populations/history-b-7300001.jsonl"))
        .into_iter()
        .map(|t| t.task.hidden)
        .collect();
    history_from(&spread(&programs, n))
}

#[test]
fn fixed_width_lengths_equal_gr04_on_random_libraries() {
    for history in [a(), b(48)] {
        let corpus = Corpus::new(&history, &[]);
        let mut state = 17;
        for size in [0, 1, 2, 3, 5, 9, 17, 33] {
            for _ in 0..6 {
                let mut members: Vec<usize> = Vec::new();
                while members.len() < size.min(corpus.pool.len()) {
                    let m = (splitmix(&mut state) % corpus.pool.len() as u64) as usize;
                    if !members.contains(&m) {
                        members.push(m);
                    }
                }
                let (lib, body) = description_length(&history.programs, &corpus.library(&members), &history.tables);
                let score = corpus.score(&members, Code::Fixed);
                assert_eq!(score.library_bits, lib, "library of {size}");
                assert_eq!(score.bits, (lib + body) as f64, "history under {size}");
            }
        }
    }
}

fn ids(library: &Library) -> Vec<String> {
    library.defs().iter().map(|d| d.id.clone()).collect()
}

/// Incremental re-parsing inside the selector against GR-04's selection, which re-scores everything.
#[test]
fn indexed_selection_chooses_what_exhaustive_selection_chooses() {
    for history in [a(), b(48)] {
        let corpus = Corpus::new(&history, &[]);
        let plain = select(&history, &[], &history.candidates, usize::MAX, 8);
        let fast = acquire(&corpus, &[], Code::Fixed, false, 8);
        assert_eq!(ids(&fast.library), ids(&plain.library));
        assert_eq!(fast.after.bits, plain.bits_after as f64);
        let across = select_across(&history, &[], &history.candidates, 8);
        let fast = acquire(&corpus, &[], Code::Fixed, true, 8);
        assert_eq!(ids(&fast.library), ids(&across.library));
        assert_eq!(fast.after.bits, across.bits_after as f64);
    }
}

#[test]
fn the_adaptive_code_is_a_probability_over_call_sequences() {
    // Every sequence of n calls among k definitions: the probabilities sum to one.
    for (k, n) in [(1usize, 4u32), (2, 6), (3, 5), (4, 4)] {
        let mut total = 0.0;
        for mut code in 0..(k as u64).pow(n) {
            let mut counts = vec![0u32; k];
            let mut sequential = 0.0;
            for seen in 0..n {
                let d = (code % k as u64) as usize;
                code /= k as u64;
                sequential -= ((f64::from(counts[d]) + ALPHA) / (f64::from(seen) + k as f64 * ALPHA)).log2();
                counts[d] += 1;
            }
            assert!((sequential - prequential_bits(&counts)).abs() < 1e-9);
            total += 2f64.powf(-prequential_bits(&counts));
        }
        assert!((total - 1.0).abs() < 1e-9, "k={k} n={n} total {total}");
    }
}

/// The owner's two figures, and the one for the adaptive code.
#[test]
fn what_an_unused_definition_costs_existing_calls() {
    let (c, k) = (1000.0, 16.0);
    let smoothed: f64 = c * (1.0 + ALPHA / (c + ALPHA * k)).log2();
    assert!((smoothed - 0.715).abs() < 0.001);
    let mut counts = vec![0u32; 16];
    (0..1000).for_each(|i| counts[i % 16] += 1);
    let before = prequential_bits(&counts);
    counts.push(0);
    let added = prequential_bits(&counts) - before;
    assert!((added - 3.51).abs() < 0.01, "{added}");
}

/// The owner's counterexample: a definition that saves nothing alone saves one component after
/// another has been taken, so an earlier marginal gain does not bound a later one.
#[test]
fn cover_gains_do_not_diminish() {
    let history = a();
    let pred = history.tables.preds.iter().find(|p| p.1.len() == 1).expect("a unary predicate").clone();
    let atom = |name: &str| Node::Rel { pred: pred.0.clone(), args: vec![(pred.1[0].0.clone(), T::Ref(name.into()))] };
    let and = |names: &[&str]| Node::And(names.iter().map(|n| atom(n)).collect()).normalize().0;
    let program = and(&["a", "b", "c", "d", "e", "f"]);
    let def = |names: &[&str]| Def::new(&and(names), &history.signatures).expect("definition");
    let (x, y, z) = (def(&["a", "b", "c"]), def(&["a", "d", "e"]), def(&["b", "c", "f"]));
    // Component cost counts the connective too.
    let components = |defs: &[&Def]| {
        let defs: Vec<Def> = defs.iter().map(|&d| d.clone()).collect();
        component_cost(&Library::from_defs(&defs, &history.signatures).expect("library"), &program) - 1
    };
    assert_eq!(components(&[&x]), 4);
    assert_eq!(components(&[&x, &y]), 3);
    assert_eq!(components(&[&x, &z]), 4);
    assert_eq!(components(&[&x, &y, &z]), 2);
}
