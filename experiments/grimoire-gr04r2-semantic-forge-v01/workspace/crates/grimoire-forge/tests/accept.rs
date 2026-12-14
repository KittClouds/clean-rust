//! Independent controls for the acceptance contracts.

use std::collections::BTreeSet;

use grimoire_abstraction::def::Library;
use grimoire_abstraction::equiv::classes;
use grimoire_forge::accept::{Reading, Tree, class};
use grimoire_forge::guided::{self, Options, Staged};
use grimoire_forge::transfer::{self, CAP, GUIDE_ATOMS, Loaded};
use grimoire_gr04_harness::certify;
use grimoire_gr04r::engine::Gate;
use grimoire_gr04r::{kernel_confirms, parse};

fn options(r: &Reading) -> Options {
    Options { lazy: false, guided: r.pb.atoms.len() <= GUIDE_ATOMS, gate: Gate::All, cap: CAP }
}

/// Familiar and composed tasks, thinned.
fn sample(seed: u64, every: usize) -> Vec<Loaded> {
    let mut tasks = transfer::familiar(seed);
    tasks.extend(transfer::compositions(seed + 100, 4));
    tasks.into_iter().step_by(every).collect()
}

#[test]
fn a_bound_no_smaller_than_the_least_size_changes_nothing() {
    let none = Library::default();
    let mut compared = 0;
    for loaded in sample(7_390_001, 6) {
        let r = Reading::new(&loaded.task);
        let full = guided::search(&r.pb, &none, options(&r));
        let Some(least) = full.level else { continue };
        let max = r.pb.universe.max_size;
        for bound in [least, (least + 1).min(max), max] {
            let mut s = Staged::new(&r.pb, &none, options(&r));
            s.advance(4);
            if !s.done() {
                s.bound(bound);
            }
            s.advance(max);
            assert_eq!(s.outcome().survivors, full.survivors, "{} bound {bound}", loaded.task.id);
            compared += 1;
        }
    }
    println!("bounded searches compared: {compared}");
    assert!(compared > 30);
}

#[test]
fn enumeration_agrees_with_the_search_and_with_the_reference_universe() {
    let none = Library::default();
    let (mut certified, mut identified, mut grouped) = (0, 0, 0);
    for loaded in sample(7_390_002, 2) {
        let task = &loaded.task;
        let r = Reading::new(task);
        let max = r.pb.universe.max_size;
        // The reference crate enumerates the whole universe only up to these bounds.
        if max > 5 || r.pb.atoms.len() > 42 {
            continue;
        }
        let full = guided::search(&r.pb, &none, options(&r));
        let mut s = Staged::new(&r.pb, &none, options(&r));
        s.enumerate();
        s.advance(max);
        assert_eq!(s.outcome().level, full.level, "{}", task.id);
        let least: BTreeSet<&str> =
            s.every().iter().filter(|(l, _)| Some(*l) == full.level).map(|(_, t)| t.as_str()).collect();
        assert_eq!(least, full.survivors.iter().map(String::as_str).collect(), "{}", task.id);

        let meanings: BTreeSet<u64> = s.every().iter().map(|(_, t)| class(&r.read(t).meaning())).collect();
        let hidden = class(&r.tree(&task.hidden).meaning());
        let reference = certify(task);
        assert_eq!(
            reference.identified,
            meanings.iter().all(|m| *m == hidden),
            "{}: {} programs here, {} in the reference",
            task.id,
            s.every().len(),
            reference.consistent
        );
        assert_eq!(reference.consistent as usize, s.every().len(), "{}", task.id);
        certified += 1;
        identified += usize::from(reference.identified);

        // Meaning classes agree with the certified equivalence check.
        if !full.survivors.is_empty() {
            let nodes: Vec<_> = full.survivors.iter().map(|t| parse(task, t)).collect();
            let by_meaning: BTreeSet<u64> = nodes.iter().map(|n| class(&r.tree(n).meaning())).collect();
            assert_eq!(classes(&nodes, &task.env.domains).0.len(), by_meaning.len(), "{}", task.id);
            grouped += 1;
        }
    }
    println!("tasks certified {certified}, identified {identified}, classes compared {grouped}");
    assert!(certified > 5 && grouped > 5);
}

#[test]
fn a_witness_is_a_consistent_program_that_means_something_else() {
    let none = Library::default();
    let (mut found, mut missed, mut by_source) = (0, 0, std::collections::BTreeMap::new());
    for loaded in sample(7_390_003, 3) {
        let task = &loaded.task;
        let r = Reading::new(task);
        let full = guided::search(&r.pb, &none, options(&r));
        let Some(first) = full.survivors.first() else { continue };
        // Search from a single answer, as if it were all that had been discovered.
        let member: Tree = r.read(first);
        let limit = r.pb.universe.max_size;
        match r.witness(std::slice::from_ref(&member), limit).0 {
            Some(w) => {
                let text = r.text(&w.tree);
                assert!(kernel_confirms(task, &text).0, "{}: {text}", task.id);
                let nodes = [parse(task, first), parse(task, &text)];
                assert_eq!(classes(&nodes, &task.env.domains).0.len(), 2, "{}: {text}", task.id);
                assert!(nodes[1].cost() <= limit);
                *by_source.entry(w.source).or_insert(0) += 1;
                found += 1;
            }
            None => missed += 1,
        }
    }
    println!("witness found {found}, none {missed}, by source {by_source:?}");
    assert!(found > 0);
}
