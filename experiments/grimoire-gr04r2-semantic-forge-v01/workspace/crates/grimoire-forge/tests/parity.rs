//! The guided engine must return exactly what the inherited GR-04R engine returns.

use grimoire_abstraction::def::Library;
use grimoire_forge::guided::{self, Options};
use grimoire_forge::populations::{Population, population};
use grimoire_gr04r::engine::{Gate, Mode, probe, search};
use grimoire_gr04r::problem;

fn load(name: &str) -> Population {
    population(name, &serde_json::Value::Null)
}

/// Every task of the population, for the empty library, the four-definition library and all
/// candidates, unguided and guided.
fn check(name: &str, step: usize) -> usize {
    let p = load(name);
    let mut compared = 0;
    for task in p.tasks.iter().step_by(step) {
        let pb = problem(task);
        let none = Library::default();
        for (library, lazy, gate) in [
            (&none, false, Gate::All),
            (&p.library, false, Gate::All),
            (&p.library, true, Gate::All),
            (&p.every, true, Gate::Compatible),
        ] {
            let want = search(&pb, library, gate, if lazy { Mode::Lazy } else { Mode::Goal }, p.cap);
            for guided in [false, true] {
                let o = Options { lazy, guided, gate, cap: p.cap };
                let got = guided::search(&pb, library, o);
                assert_eq!((got.level, &got.survivors), (want.level, &want.survivors),
                    "{name} {} lazy={lazy} guided={guided} defs={}", task.id, library.defs().len());
                compared += 1;
            }
        }
        let want = probe(&pb, &p.every, Gate::Compatible, p.cap);
        let got = guided::probe(&pb, &p.every, Options { lazy: true, guided: true, gate: Gate::Compatible, cap: p.cap });
        assert_eq!((got.level, got.survivors), (want.level, want.survivors), "{name} {} probe", task.id);
        compared += 1;
    }
    compared
}

#[test]
fn guided_search_matches_inherited_search_on_shallow_workloads() {
    assert!(check("w4", 1) > 1000);
    assert!(check("sparse8", 1) > 1000);
    assert!(check("sparse16", 2) > 500);
}

#[test]
fn guided_search_matches_inherited_search_on_deep_workloads() {
    assert!(check("deep6", 1) > 700);
    assert!(check("deep7", 4) > 100);
    assert!(check("dual7", 4) > 100);
}

#[test]
fn guided_search_matches_inherited_search_on_wider_libraries_and_domains() {
    assert!(check("domain5", 2) > 100);
    assert!(check("lib-arity3", 4) > 200);
    assert!(check("lib-placebo", 4) > 200);
}
