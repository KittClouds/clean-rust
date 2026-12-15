//! Harder development workloads (`stress-v1`). Every seed here is a development seed declared in the
//! campaign charter; none is terminal and no result on them qualifies anything.

use grimoire_abstraction::node::Node;
use grimoire_gr04_harness::{Class, Rng, Task, TaskSpec, and, atom, build_task, hidden_template, not, or};

const HISTORY: &[&str] = &["P", "Q", "R"];
const DISJOINT: &[&str] = &["U", "V", "R"];
const SHARED: &[&str] = &["U", "Q", "R"];

fn entities(n: usize, fresh: usize) -> Vec<String> {
    (0..fresh).map(|i| format!("t{n}{}", (b'm' + i as u8) as char)).collect()
}

#[allow(clippy::too_many_arguments)]
fn spec(
    n: usize,
    i: usize,
    seed: u64,
    class: Class,
    kind: &'static str,
    preds: &'static [&'static str],
    fresh: &[String],
    hidden: Node,
    mimics: Vec<(Node, Node)>,
    max_size: usize,
) -> Task {
    let mut names = fresh.to_vec();
    names.push("hub".into());
    build_task(TaskSpec {
        id: format!("{}-{i:02}", class.name()),
        class,
        kind,
        preds,
        entities: names,
        fresh: fresh.to_vec(),
        hidden,
        mimics,
        quantifiers: 0,
        max_size,
        worlds: 48,
        seed: seed ^ (n as u64).wrapping_mul(0x9E37_79B9),
    })
}

/// The GR-04 `tasks_w4` generator with `fresh_count` entities per task in place of three. With
/// `fresh_count == 3` it produces the same tasks (tests/workloads.rs).
pub fn w4_domain(seed: u64, per_class: usize, fresh_count: usize) -> Vec<Task> {
    let mut rng = Rng(seed);
    let mut out = Vec::new();
    let mut n = 0;
    for class in [Class::Beneficial, Class::Irrelevant, Class::Harmful, Class::Ambiguous] {
        for i in 0..per_class {
            n += 1;
            let fresh = entities(n, fresh_count);
            let xy = rng.distinct(&fresh, 2);
            let (x, y) = (xy[0].clone(), xy[1].clone());
            let z = rng.pick(&fresh);
            let family = i % 4;
            let make = |kind, preds, hidden, mimics| spec(n, i, seed, class, kind, preds, &fresh, hidden, mimics, 5);
            out.push(match class {
                Class::Beneficial => {
                    let mut hidden = hidden_template(family, &x, &y, "hub");
                    let wrapped = i % 8 >= 4 && (family == 0 || family == 3);
                    if wrapped {
                        hidden = and(vec![hidden, atom("P", &[&z])]);
                        if hidden.cost() > 4 {
                            hidden = hidden_template(family, &x, &y, "hub");
                        }
                    }
                    make(if wrapped { "wrapped" } else { "instance" }, HISTORY, hidden, vec![])
                }
                Class::Irrelevant => {
                    let hidden = match i % 3 {
                        0 => or(vec![atom("U", &[&x, &y]), atom("U", &[&y, &z])]),
                        1 => and(vec![atom("U", &[&x, &y]), not(atom("U", &[&y, &x]))]),
                        _ => and(vec![atom("U", &[&x, &y]), atom("U", &[&z, &z]), atom("U", &[&y, &y])]),
                    };
                    if i % 2 == 0 {
                        make("inapplicable-vocabulary", DISJOINT, hidden, vec![])
                    } else {
                        make("applicable-vocabulary", SHARED, hidden, vec![])
                    }
                }
                Class::Harmful => match i % 3 {
                    0 => {
                        let hidden = match family {
                            0 => and(vec![atom("R", &[&x, &y]), not(atom("Q", &[&y, &x]))]),
                            1 => or(vec![atom("R", &[&x, &y]), not(atom("Q", &[&x, &y]))]),
                            2 => and(vec![atom("Q", &[&x, "hub"]), atom("R", &[&y, &x])]),
                            _ => or(vec![atom("P", &[&x]), atom("R", &[&x, &y])]),
                        };
                        make("near-miss", HISTORY, hidden, vec![])
                    }
                    1 => {
                        let hidden = and(vec![atom("R", &[&x, &x]), atom("Q", &[&y, &y]), atom("P", &[&z])]);
                        make("cost-level-competitor", HISTORY, hidden, vec![])
                    }
                    _ => {
                        let hidden = and(vec![atom("R", &[&x, &y]), atom("Q", &[&x, &x])]);
                        let mimics = vec![(atom("Q", &[&y, &x]), atom("Q", &[&x, &x]))];
                        make("observational-mimic", HISTORY, hidden, mimics)
                    }
                },
                Class::Ambiguous => {
                    let hidden = and(vec![atom("R", &[&x, &x]), atom("P", &[&x])]);
                    let mimics = vec![(atom("R", &[&x, &y]), atom("R", &[&x, &x]))];
                    make("sharing-pattern", HISTORY, hidden, mimics)
                }
            });
        }
    }
    out
}

pub const DEEP_SIZE: usize = 6;

/// Targets of inline cost 4 to 6 over two fresh entities: compositions in which an acquired
/// definition can remove a level, and compositions in which it cannot.
pub fn deep(seed: u64, per_kind: usize) -> Vec<Task> {
    let mut rng = Rng(seed);
    let mut out = Vec::new();
    let mut n = 0;
    for kind in ["template-or-literal", "template-negated", "irrelevant-deep", "near-miss-deep", "unrelated-deep"] {
        for i in 0..per_kind {
            n += 1;
            let fresh = entities(n, 2);
            let xy = rng.distinct(&fresh, 2);
            let (x, y) = (xy[0].clone(), xy[1].clone());
            let family = i % 4;
            let template = || hidden_template(family, &x, &y, "hub");
            let (class, preds, hidden) = match kind {
                "template-or-literal" => {
                    (Class::Beneficial, HISTORY, or(vec![template(), atom("P", &[&y])]))
                }
                "template-negated" => {
                    let hidden = if family == 2 {
                        and(vec![template(), not(atom("P", &[&x]))])
                    } else {
                        or(vec![template(), not(atom("P", &[&y]))])
                    };
                    (Class::Beneficial, HISTORY, hidden)
                }
                "irrelevant-deep" => {
                    let hidden = or(vec![
                        atom("U", &[&x, &y]),
                        and(vec![atom("U", &[&y, &x]), not(atom("U", &[&x, &x]))]),
                    ]);
                    (Class::Irrelevant, if i % 2 == 0 { DISJOINT } else { SHARED }, hidden)
                }
                "near-miss-deep" => {
                    let near = match family {
                        0 => and(vec![atom("R", &[&x, &y]), not(atom("Q", &[&y, &x]))]),
                        1 => or(vec![atom("R", &[&x, &y]), not(atom("Q", &[&x, &y]))]),
                        2 => and(vec![atom("Q", &[&x, "hub"]), atom("R", &[&y, &x])]),
                        _ => or(vec![atom("P", &[&x]), atom("R", &[&x, &y])]),
                    };
                    (Class::Harmful, HISTORY, or(vec![near, and(vec![atom("P", &[&y]), atom("Q", &[&y, &y])])]))
                }
                _ => {
                    let hidden = and(vec![
                        atom("R", &[&x, &x]),
                        or(vec![atom("Q", &[&y, &y]), not(atom("P", &[&x]))]),
                    ]);
                    (Class::Harmful, HISTORY, hidden)
                }
            };
            // Near-miss compositions that exceed the bound are replaced by their first disjunct.
            let hidden = match &hidden {
                Node::Or(o) | Node::And(o) if hidden.cost() > DEEP_SIZE => o[0].clone(),
                _ => hidden,
            };
            let mut task = spec(n, i, seed, class, kind, preds, &fresh, hidden, vec![], DEEP_SIZE);
            task.id = format!("{kind}-{i:02}");
            out.push(task);
        }
    }
    out
}

/// Unions of two conjunctions over two fresh entities (inline size 7). Added after `deep6` showed that
/// a goal-directed search reaches targets of size 6 before a definition's level reduction can pay.
/// One kind in five is a union of two templates; the rest give the library little or nothing.
pub fn deep7(seed: u64, per_kind: usize) -> Vec<Task> {
    let mut rng = Rng(seed);
    let mut out = Vec::new();
    let mut n = 1000;
    for kind in ["template-union", "half-union", "near-miss-union", "unrelated-union", "irrelevant-union"] {
        for i in 0..per_kind {
            n += 1;
            let fresh = entities(n, 2);
            let xy = rng.distinct(&fresh, 2);
            let (x, y) = (xy[0].clone(), xy[1].clone());
            // The two conjunctive templates of cost 3; family 2 is a disjunction and family 1 costs 4.
            const AND: [usize; 2] = [0, 3];
            let a = hidden_template(AND[i % 2], &x, &y, "hub");
            let b = hidden_template(AND[(i + 1) % 2], &y, &x, "hub");
            let unrelated = and(vec![atom("R", &[&x, &x]), atom("Q", &[&y, &y])]);
            let (class, preds, hidden) = match kind {
                "template-union" => (Class::Beneficial, HISTORY, or(vec![a, b])),
                "half-union" => (Class::Beneficial, HISTORY, or(vec![a, unrelated])),
                "near-miss-union" => (
                    Class::Harmful,
                    HISTORY,
                    or(vec![
                        and(vec![atom("R", &[&x, &y]), atom("Q", &[&x, &y])]),
                        and(vec![atom("P", &[&x]), atom("R", &[&y, &x])]),
                    ]),
                ),
                "unrelated-union" => (
                    Class::Harmful,
                    HISTORY,
                    or(vec![unrelated, and(vec![atom("P", &[&y]), atom("Q", &[&x, "hub"])])]),
                ),
                _ => (
                    Class::Irrelevant,
                    if i % 2 == 0 { DISJOINT } else { SHARED },
                    or(vec![
                        and(vec![atom("U", &[&x, &y]), atom("U", &[&y, &x])]),
                        and(vec![atom("U", &[&x, &x]), atom("U", &[&y, &y])]),
                    ]),
                ),
            };
            let mut task = spec(n, i, seed, class, kind, preds, &fresh, hidden, vec![], 7);
            task.id = format!("{kind}-{i:02}");
            out.push(task);
        }
    }
    out
}

/// The dual of `deep7`, held out from mechanism design: conjunctions of two disjunctions (inline size 7).
pub fn dual7(seed: u64, per_kind: usize) -> Vec<Task> {
    let mut rng = Rng(seed);
    let mut out = Vec::new();
    let mut n = 2000;
    for kind in ["template-product", "half-product", "near-miss-product", "unrelated-product", "irrelevant-product"] {
        for i in 0..per_kind {
            n += 1;
            let fresh = entities(n, 2);
            let xy = rng.distinct(&fresh, 2);
            let (x, y) = (xy[0].clone(), xy[1].clone());
            // Family 2 is the disjunctive template.
            let (a, b) = (hidden_template(2, &x, &y, "hub"), hidden_template(2, &y, &x, "hub"));
            let unrelated = or(vec![atom("R", &[&x, &x]), atom("Q", &[&y, &y])]);
            let (class, preds, hidden) = match kind {
                "template-product" => (Class::Beneficial, HISTORY, and(vec![a, b])),
                "half-product" => (Class::Beneficial, HISTORY, and(vec![a, unrelated])),
                "near-miss-product" => (
                    Class::Harmful,
                    HISTORY,
                    and(vec![
                        or(vec![atom("R", &[&x, &y]), atom("Q", &[&x, &y])]),
                        or(vec![atom("P", &[&x]), atom("R", &[&y, &x])]),
                    ]),
                ),
                "unrelated-product" => (
                    Class::Harmful,
                    HISTORY,
                    and(vec![unrelated, or(vec![atom("P", &[&y]), atom("Q", &[&x, "hub"])])]),
                ),
                _ => (
                    Class::Irrelevant,
                    if i % 2 == 0 { DISJOINT } else { SHARED },
                    and(vec![
                        or(vec![atom("U", &[&x, &y]), atom("U", &[&y, &x])]),
                        or(vec![atom("U", &[&x, &x]), atom("U", &[&y, &y])]),
                    ]),
                ),
            };
            let mut task = spec(n, i, seed, class, kind, preds, &fresh, hidden, vec![], 7);
            task.id = format!("{kind}-{i:02}");
            out.push(task);
        }
    }
    out
}
