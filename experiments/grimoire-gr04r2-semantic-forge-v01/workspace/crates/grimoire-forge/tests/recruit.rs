//! The contracts recruitment relies on: a search taken up again finds what one pass finds, a policy
//! keeps the primitive answer of every task solved by its trigger, and exact exclusion changes nothing
//! a step returns.

use grimoire_abstraction::def::Library;
use grimoire_abstraction::node::Node;
use grimoire_forge::cross::{history_from, spread};
use grimoire_forge::economics::Corpus;
use grimoire_forge::guided::{Options, PROBE, Staged, search, search_to};
use grimoire_forge::recruit::{Policy, run};
use grimoire_forge::transfer::{CAP, Loaded, load_file};
use grimoire_gr04r::engine::Gate;
use grimoire_gr04r::problem;

fn file(name: &str) -> Vec<Loaded> {
    load_file(&format!("{}/../../../populations/{name}", env!("CARGO_MANIFEST_DIR")))
}

fn bodies() -> (Library, Library) {
    let programs: Vec<Node> = file("history-b-7300001.jsonl").into_iter().map(|t| t.task.hidden).collect();
    let history = history_from(&spread(&programs, 48));
    let corpus = Corpus::new(&history, &[]);
    let pick = |step: usize, n: usize| corpus.library(&(0..n).map(|i| i * step % corpus.pool.len()).collect::<Vec<_>>());
    (pick(1, 8), pick(7, 40))
}

fn primitive(guided: bool) -> Options {
    Options { lazy: false, guided, gate: Gate::All, cap: CAP }
}

#[test]
fn a_search_taken_up_again_finds_what_one_pass_finds() {
    let none = Library::default();
    let (_, large) = bodies();
    for t in file("score-b-7320001.jsonl").iter().step_by(5) {
        let pb = problem(&t.task);
        // The library is searched only as far as the step goes; further is far too expensive.
        let step = Options { lazy: true, ..primitive(false) };
        for (library, options, limit) in [(&none, primitive(true), 7), (&large, step, PROBE)] {
            let once = search_to(&pb, library, options, limit);
            let mut staged = Staged::new(&pb, library, options);
            (1..=limit).for_each(|level| staged.advance(level));
            let pieces = staged.outcome();
            assert_eq!((once.level, &once.survivors), (pieces.level, &pieces.survivors), "{}", t.task.id);
            assert_eq!(once.work.constructed, pieces.work.constructed, "{}", t.task.id);
        }
    }
}

#[test]
fn a_policy_keeps_the_answers_its_contract_says_it_keeps() {
    let none = Library::default();
    let (small, large) = bodies();
    let step = Options { lazy: true, guided: false, gate: Gate::Compatible, cap: CAP };
    let (mut hits, mut misses, mut narrowed) = (0, 0, 0);
    for t in file("score-b-7320001.jsonl").iter().step_by(3) {
        let pb = problem(&t.task);
        let id = &t.task.id;
        let max = pb.universe.max_size;
        let alone = search(&pb, &none, primitive(true));
        for spec in ["all/4", "all/5", "s7/4", "w1500/4", "all/4/x"] {
            let policy = Policy::parse(spec);
            let (out, trace) = run(&pb, &policy, &[&small, &large], true);
            if trace.hit == 0 {
                // No body answered: exactly the primitive search's answer.
                assert_eq!((out.level, &out.survivors), (alone.level, &alone.survivors), "{spec} {id}");
                misses += usize::from(trace.tried > 0);
            } else {
                let body = [&small, &large][trace.hit - 1];
                let direct = search_to(&pb, body, step, PROBE);
                assert_eq!((out.level, &out.survivors), (direct.level, &direct.survivors), "{spec} {id}");
                hits += 1;
            }
            if alone.level.is_some_and(|l| l <= policy.trigger) || (spec == "s7/4" && max < 7) {
                assert_eq!(trace.tried, 0, "{spec} {id}");
            }
            narrowed += usize::from(spec == "all/4/x" && trace.active < small.defs().len() + large.defs().len());
        }
        // Exact exclusion: the same hit, level and programs as the whole body.
        let (with, a) = run(&pb, &Policy::parse("all/4/x"), &[&large], true);
        let (without, b) = run(&pb, &Policy::parse("all/4"), &[&large], true);
        assert_eq!((a.hit, with.level, &with.survivors), (b.hit, without.level, &without.survivors), "{id}");
    }
    println!("hits {hits}, misses {misses}, tasks with a narrowed body {narrowed}");
    assert!(hits > 0 && misses > 0 && narrowed > 0);
}
