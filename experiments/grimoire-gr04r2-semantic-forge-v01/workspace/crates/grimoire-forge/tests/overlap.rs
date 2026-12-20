//! What scoring tasks share with the tasks a selection is evaluated on. No task may be identical;
//! shared hidden programs are printed, because a selection scored on a program has seen it.

use std::collections::BTreeSet;

use grimoire_forge::transfer::{Loaded, compositions, familiar, load_file};

fn file(name: &str) -> Vec<Loaded> {
    load_file(&format!("{}/../../../populations/{name}", env!("CARGO_MANIFEST_DIR")))
}

fn program(t: &Loaded) -> String {
    t.task.hidden.encode()
}

fn whole(t: &Loaded) -> String {
    format!("{}|{:?}|{:?}", program(t), t.task.worlds, t.task.observed)
}

#[test]
fn scoring_tasks_are_not_evaluation_tasks() {
    let scored_b: Vec<Loaded> = (7320001..=7320004).flat_map(|s| file(&format!("score-b-{s}.jsonl"))).collect();
    let history_b: Vec<Loaded> = ["7300001", "7310001", "7310002", "7310003", "7310004"]
        .iter()
        .flat_map(|s| file(&format!("history-b-{s}.jsonl")))
        .collect();
    let mut evaluated = vec![
        ("dev b", &scored_b, file("dev-b-7310101.jsonl")),
        ("dev b-composed", &scored_b, file("dev-b-composed-7310102.jsonl")),
    ];
    let scored_familiar = familiar(7320005);
    let scored_compositions = compositions(7320006, 16);
    evaluated.push(("dev familiar", &scored_familiar, familiar(7310103)));
    evaluated.push(("dev compositions", &scored_compositions, compositions(7310104, 16)));
    evaluated.push(("fresh b", &scored_b, file("eval-b-7320101.jsonl")));
    evaluated.push(("fresh b-composed", &scored_b, file("eval-b-composed-7320102.jsonl")));
    evaluated.push(("fresh familiar", &scored_familiar, familiar(7320103)));
    evaluated.push(("fresh compositions", &scored_compositions, compositions(7320104, 16)));
    evaluated.push(("rung III b", &scored_b, file("eval-b-7330101.jsonl")));
    evaluated.push(("rung III b-composed", &scored_b, file("eval-b-composed-7330102.jsonl")));
    evaluated.push(("rung III familiar", &scored_familiar, familiar(7330103)));
    evaluated.push(("rung III compositions", &scored_compositions, compositions(7330104, 16)));
    evaluated.push(("rung IV b", &scored_b, file("eval-b-7340101.jsonl")));
    evaluated.push(("rung IV b-composed", &scored_b, file("eval-b-composed-7340102.jsonl")));
    evaluated.push(("rung IV familiar", &scored_familiar, familiar(7340103)));
    evaluated.push(("rung IV compositions", &scored_compositions, compositions(7340104, 16)));
    evaluated.push(("rung V b", &scored_b, file("eval-b-7350101.jsonl")));
    evaluated.push(("rung V b-composed", &scored_b, file("eval-b-composed-7350102.jsonl")));
    evaluated.push(("rung V b-composed 2", &scored_b, file("eval-b-composed-7350105.jsonl")));
    evaluated.push(("rung V b-composed 3", &scored_b, file("eval-b-composed-7350106.jsonl")));
    evaluated.push(("rung V b-composed 4", &scored_b, file("eval-b-composed-7350107.jsonl")));
    evaluated.push(("rung V familiar", &scored_familiar, familiar(7350103)));
    evaluated.push(("rung V compositions", &scored_compositions, compositions(7350104, 16)));
    for (name, scored, tasks) in &evaluated {
        for (what, seen) in [("scoring", *scored), ("B history", &history_b)] {
            let wholes: BTreeSet<String> = seen.iter().map(whole).collect();
            let programs: BTreeSet<String> = seen.iter().map(program).collect();
            let identical = tasks.iter().filter(|t| wholes.contains(&whole(t))).count();
            let shared = tasks.iter().filter(|t| programs.contains(&program(t))).count();
            println!("{name}: {} tasks, {what}: {identical} identical, {shared} with a seen program", tasks.len());
            for t in tasks.iter().filter(|t| programs.contains(&program(t))) {
                println!("SHARED\t{name}\t{what}\t{}", t.task.id);
            }
        }
    }
    for (name, scored, tasks) in &evaluated {
        let wholes: BTreeSet<String> = scored.iter().map(whole).collect();
        assert!(!tasks.iter().any(|t| wholes.contains(&whole(t))), "{name}: a scoring task is evaluated");
    }
}
