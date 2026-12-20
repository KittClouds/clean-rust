//! The rescue engine must agree with the frozen GR-04 search (which asks K0 world by world), and the
//! demand-directed mode must return exactly the eager mode's consistent set.

use grimoire_abstraction::def::Library;
use grimoire_abstraction::search::{Outcome as Frozen, search as frozen_search};
use grimoire_gr04_harness::tasks_w4;
use grimoire_gr04r::engine::{PRIMITIVE_FIRST, PROBE, adaptive, probe, search};
use grimoire_gr04r::stress::{deep, deep7, dual7, w4_domain};
use grimoire_gr04r::{Gate, Mode, acquire, history, portfolios, problem};

const HISTORY: u64 = 0x6704_0001;
const TASKS: u64 = 0x6704_0002;

#[test]
fn eager_matches_the_frozen_search() {
    let library = acquire(&history(HISTORY), 4);
    let tasks = tasks_w4(TASKS, 32, 48, 5);
    // Every third task covers every class and kind while keeping the K0 search affordable.
    for task in tasks.iter().step_by(3) {
        for lib in [&Library::default(), &library] {
            let frozen = frozen_search(&task.view(), lib, 3_000_000);
            let ours = search(&problem(task), lib, Gate::All, Mode::Eager, 3_000_000);
            let mut want: Vec<String> = frozen.survivors.iter().map(|n| n.encode()).collect();
            want.sort();
            assert_eq!(ours.survivors, want, "{} survivors", task.id);
            assert_eq!(ours.level, frozen.level, "{} level", task.id);
            assert_eq!(ours.level_counts, frozen.level_counts, "{} level counts", task.id);
            assert_ne!(frozen.outcome, Frozen::Incomplete);
        }
    }
}

#[test]
fn demand_matches_eager_for_every_portfolio_and_gate() {
    let library = acquire(&history(HISTORY), 4);
    let tasks = tasks_w4(TASKS, 32, 48, 5);
    let all = portfolios(&library);
    let mut checked = 0;
    for task in &tasks {
        let pb = problem(task);
        for lib in &all {
            for gate in [Gate::All, Gate::Compatible, Gate::Direct, Gate::Definition] {
                let eager = search(&pb, lib, gate, Mode::Eager, 3_000_000);
                for mode in [Mode::Demand, Mode::Factored, Mode::Goal, Mode::Lazy] {
                    let other = search(&pb, lib, gate, mode, 3_000_000);
                    assert_eq!(other.survivors, eager.survivors, "{} {mode:?} survivors", task.id);
                    assert_eq!(other.level, eager.level, "{} {mode:?} level", task.id);
                    checked += 1;
                }
            }
        }
    }
    assert_eq!(checked, 128 * 16 * 4 * 4);
}

/// Levels 5 and 6, where the goal modes drop intermediate programs and expand deferred calls.
#[test]
fn goal_modes_match_eager_on_deeper_workloads() {
    let library = acquire(&history(HISTORY), 4);
    let mut tasks: Vec<_> = deep(0x6704_5104, 16).into_iter().step_by(3).collect();
    tasks.extend(w4_domain(0x6704_5103, 8, 5).into_iter().step_by(4));
    let (mut checked, mut deepest) = (0, 0);
    for task in &tasks {
        let pb = problem(task);
        for lib in [&Library::default(), &library] {
            for gate in [Gate::All, Gate::Compatible] {
                let eager = search(&pb, lib, gate, Mode::Eager, 20_000_000);
                assert!(!eager.incomplete);
                deepest = deepest.max(eager.level.unwrap_or(0));
                for mode in [Mode::Demand, Mode::Factored, Mode::Goal, Mode::Lazy] {
                    let other = search(&pb, lib, gate, mode, 20_000_000);
                    assert_eq!(other.survivors, eager.survivors, "{} {mode:?} survivors", task.id);
                    assert_eq!(other.level, eager.level, "{} {mode:?} level", task.id);
                    checked += 1;
                }
            }
        }
    }
    assert!(deepest >= 5, "no task reached the levels under test");
    assert!(checked > 500);
}

/// Depth 7 is out of eager reach; the goal modes are checked against demand-directed search, which
/// keeps every intermediate level. The adaptive search must return the primitive result when that
/// exists within its bound, and the gated library result otherwise.
#[test]
fn goal_modes_and_adaptive_agree_at_depth_seven() {
    let library = acquire(&history(HISTORY), 4);
    let mut tasks: Vec<_> = deep7(0x6704_5105, 16).into_iter().step_by(7).collect();
    tasks.extend(dual7(0x6704_5106, 16).into_iter().step_by(7));
    for task in &tasks {
        let pb = problem(task);
        for lib in [&Library::default(), &library] {
            for gate in [Gate::All, Gate::Compatible] {
                let want = search(&pb, lib, gate, Mode::Demand, 20_000_000);
                assert!(!want.incomplete);
                for mode in [Mode::Goal, Mode::Lazy] {
                    let got = search(&pb, lib, gate, mode, 20_000_000);
                    assert_eq!(got.survivors, want.survivors, "{} {mode:?}", task.id);
                    assert_eq!(got.level, want.level, "{} {mode:?}", task.id);
                }
            }
        }
        let primitive = search(&pb, &Library::default(), Gate::All, Mode::Demand, 20_000_000);
        let gated = search(&pb, &library, Gate::Compatible, Mode::Demand, 20_000_000);
        let got = adaptive(&pb, &library, Gate::Compatible, 20_000_000);
        let want = if primitive.level.is_some_and(|l| l <= PRIMITIVE_FIRST) { primitive } else { gated };
        assert_eq!(got.survivors, want.survivors, "{} adaptive", task.id);
        assert_eq!(got.level, want.level, "{} adaptive", task.id);
        // The bounded probe: the primitive result, or the gated library's if it is at most PROBE.
        let primitive = search(&pb, &Library::default(), Gate::All, Mode::Demand, 20_000_000);
        let gated = search(&pb, &library, Gate::Compatible, Mode::Demand, 20_000_000);
        let early = primitive.level.is_some_and(|l| l <= PRIMITIVE_FIRST);
        let want = if !early && gated.level.is_some_and(|l| l <= PROBE) { gated } else { primitive };
        let got = probe(&pb, &library, Gate::Compatible, 20_000_000);
        assert_eq!(got.survivors, want.survivors, "{} probe", task.id);
        assert_eq!(got.level, want.level, "{} probe", task.id);
    }
}
