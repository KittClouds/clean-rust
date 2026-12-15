//! The model of the library step against the step itself: whether it answers, at what level, and
//! whether the answer is a single wrong program, for random libraries on tasks it was not built from.

use grimoire_abstraction::node::Node;
use grimoire_forge::cross::{history_from, spread};
use grimoire_forge::economics::Corpus;
use grimoire_forge::guided::{Options, PROBE, search_to};
use grimoire_forge::transfer::{CAP, Loaded, load_file};
use grimoire_forge::utility::{Cost, Effect, Evidence, scoring};
use grimoire_gr04r::engine::Gate;
use grimoire_gr04r::{problem, verdict};

fn file(name: &str) -> Vec<Loaded> {
    load_file(&format!("{}/../../../populations/{name}", env!("CARGO_MANIFEST_DIR")))
}

fn splitmix(state: &mut u64) -> u64 {
    *state = state.wrapping_add(0x9E37_79B9_7F4A_7C15);
    let mut z = *state;
    z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
    z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
    z ^ (z >> 31)
}

#[test]
fn predicted_answers_are_the_library_step_s_answers() {
    let programs: Vec<Node> = file("history-b-7300001.jsonl").into_iter().map(|t| t.task.hidden).collect();
    let history = history_from(&spread(&programs, 48));
    let corpus = Corpus::new(&history, &[]);
    let sample: Vec<Loaded> = file("score-b-7320001.jsonl").into_iter().step_by(3).collect();
    let tasks = scoring(vec![(0, sample)], 1);
    let evidence = Evidence::new(&tasks, &corpus, 8);
    let flat = Cost { base: 0.0, per_op: 0.0, per_call: 0.0, per_pair: 0.0 };
    let mut state = 5;
    let (mut checked, mut answered, mut wrong) = (0, 0, 0);
    for size in [1, 4, 16, 64, 200] {
        let mut members: Vec<usize> = Vec::new();
        while members.len() < size.min(corpus.pool.len()) {
            let m = (splitmix(&mut state) % corpus.pool.len() as u64) as usize;
            if !members.contains(&m) {
                members.push(m);
            }
        }
        let mut effect = Effect::new(&evidence, flat);
        members.iter().for_each(|&m| effect.add(m));
        let steps = effect.steps();
        let library = corpus.library(&members);
        let mut here_wrong = 0;
        for (i, task) in tasks.iter().enumerate().filter(|(_, t)| t.invoked) {
            let pb = problem(&task.loaded.task);
            let options = Options { lazy: true, guided: false, gate: Gate::Compatible, cap: CAP };
            let out = search_to(&pb, &library, options, PROBE);
            let id = &task.loaded.task.id;
            assert_eq!(usize::from(steps[i].0), out.level.unwrap_or(0), "size {size}, task {id}");
            assert_eq!(steps[i].1, out.work.calls_distinct, "calls, size {size}, task {id}");
            let v = verdict(&task.loaded.task, &out.survivors);
            here_wrong += usize::from(v.classes == 1 && !v.holds_target);
            checked += 1;
            answered += usize::from(out.level.is_some());
        }
        assert_eq!(effect.summary(false).2, here_wrong, "single wrong answers, size {size}");
        wrong += here_wrong;
    }
    println!("checked {checked}, answered {answered}, wrong {wrong}");
    assert!(answered > 0);
}
