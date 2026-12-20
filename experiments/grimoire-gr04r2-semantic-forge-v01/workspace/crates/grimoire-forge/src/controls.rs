//! Control libraries for attributing a gain to learned content, and what each library costs to hold
//! and to expand. No control reads a task's hidden program.

use std::collections::BTreeSet;
use std::time::Instant;

use grimoire_abstraction::candidates::{minimal, relevant};
use grimoire_abstraction::code::{Tables, encode_library};
use grimoire_abstraction::def::{Def, Library};
use grimoire_abstraction::node::{Node, T};
use grimoire_abstraction::select::placebo;
use grimoire_gr04_harness::{CTX, Rng, and, atom, environment, history_entities, not, or, universe_over};
use grimoire_gr04r::{History, acquire, history};
use grimoire_k0::types::Type;
use serde_json::{Value, json};

/// The acquisition history of the earlier forge run, unchanged.
pub const HISTORY_SEED: u64 = 0x6704_8001;
const PREDS: [(&str, usize); 5] = [("P@1", 1), ("Q@1", 2), ("R@1", 2), ("U@1", 2), ("V@1", 1)];
const ROLES: [&str; 2] = ["x", "y"];

pub struct Named {
    pub name: String,
    pub library: Library,
}

#[derive(Clone, Copy, PartialEq, Eq)]
pub(crate) enum Redraw {
    /// Same connective tree, negation places, parameter count and constants; atoms redrawn.
    Skeleton,
    /// Also every atom keeps its arguments, so parameter sharing is exact; only the predicate of the
    /// same arity and the argument order are redrawn.
    Sharing,
}

/// Predicates the history uses, in the pool's order.
fn vocabulary(h: &History) -> Vec<(&'static str, usize)> {
    let used: BTreeSet<String> = h.tables.preds.iter().map(|p| p.0.clone()).collect();
    PREDS.iter().copied().filter(|p| used.contains(p.0)).collect()
}

fn redraw(n: &Node, mode: Redraw, pool: &[T], vocabulary: &[(&str, usize)], rng: &mut Rng) -> Node {
    match n {
        Node::Rel { args, .. } => {
            let arity = args.len();
            let preds: Vec<&str> = vocabulary
                .iter()
                .filter(|p| mode == Redraw::Skeleton || p.1 == arity)
                .map(|p| p.0)
                .collect();
            let pred_new = preds[rng.below(preds.len())];
            let arity_new = vocabulary.iter().find(|p| p.0 == pred_new).expect("pool").1;
            let terms: Vec<T> = match mode {
                Redraw::Skeleton => (0..arity_new).map(|_| pool[rng.below(pool.len())].clone()).collect(),
                Redraw::Sharing => {
                    let mut t: Vec<T> = args.iter().map(|a| a.1.clone()).collect();
                    if t.len() == 2 && rng.below(2) == 1 {
                        t.swap(0, 1);
                    }
                    t
                }
            };
            Node::Rel {
                pred: pred_new.to_string(),
                args: ROLES.iter().take(arity_new).map(|r| r.to_string()).zip(terms).collect(),
            }
        }
        Node::Not(q) => Node::Not(Box::new(redraw(q, mode, pool, vocabulary, rng))),
        Node::And(o) => Node::And(o.iter().map(|c| redraw(c, mode, pool, vocabulary, rng)).collect()),
        Node::Or(o) => Node::Or(o.iter().map(|c| redraw(c, mode, pool, vocabulary, rng)).collect()),
        other => other.clone(),
    }
}

/// One random definition for each reference definition. Returns the library and how many reference
/// definitions found no admissible partner.
pub(crate) fn matched(reference: &[Def], h: &History, mode: Redraw, seed: u64) -> (Library, usize) {
    let preds = vocabulary(h);
    let taken: BTreeSet<&str> = h.candidates.iter().map(|d| d.id.as_str()).collect();
    let mut rng = Rng(seed);
    let mut out = Library::default();
    let mut missing = 0;
    for d in reference {
        let mut pool: Vec<T> = (0..d.params.len()).map(|i| T::Param(i, Type::Entity)).collect();
        d.body.visit_terms(0, &mut |_, t| {
            if matches!(t, T::Ref(_)) && !pool.contains(t) {
                pool.push(t.clone());
            }
        });
        let found = (0..4000).find_map(|_| {
            let n = Def::new(&redraw(&d.body, mode, &pool, &preds, &mut rng), &h.signatures).ok()?;
            (n.params.len() == d.params.len()
                && n.body.cost() == d.body.cost()
                && !taken.contains(n.id.as_str())
                && out.get(&n.id).is_none())
            .then_some(n)
        });
        match found {
            Some(n) => {
                out.admit(n, &h.signatures).expect("flat");
            }
            None => missing += 1,
        }
    }
    (out, missing)
}

fn random_template(rng: &mut Rng, x: &str, y: &str) -> Node {
    loop {
        let terms = [x, y, "hub"];
        let conj = rng.below(2) == 0;
        let one = |rng: &mut Rng| {
            let k = rng.below(3);
            let a = if k == 0 {
                atom("P", &[terms[rng.below(2)]])
            } else {
                atom(["Q", "R"][k - 1], &[terms[rng.below(3)], terms[rng.below(3)]])
            };
            if rng.below(4) == 0 { not(a) } else { a }
        };
        let ops = vec![one(rng), one(rng)];
        let n = if conj { and(ops) } else { or(ops) };
        let text = n.encode();
        if matches!(n, Node::And(_) | Node::Or(_)) && n.cost() <= 4 && text.contains(x) && text.contains(y) {
            return n;
        }
    }
}

/// A history of the same shape as W1 built from four templates drawn at random.
pub fn unrelated_history(seed: u64) -> History {
    let names = history_entities();
    let env = environment(&names, &names, &[CTX.to_string()]);
    let mut rng = Rng(seed);
    let fresh: Vec<String> = names[..4].to_vec();
    let mut programs: Vec<Node> = Vec::new();
    let mut families = 0;
    while families < 4 {
        // A template is fixed by the state of its own generator, so its instances share a shape.
        let shape = rng.0;
        random_template(&mut rng, "a", "b");
        let mut made: Vec<Node> = Vec::new();
        for attempt in 0..400 {
            if made.len() == 6 {
                break;
            }
            let xy = rng.distinct(&fresh, 2);
            let mut p = random_template(&mut Rng(shape), &xy[0], &xy[1]);
            if attempt % 2 == 1 && matches!(p, Node::And(_)) {
                let extra = match rng.below(2) {
                    0 => atom("P", &[&rng.pick(&fresh)]),
                    _ => atom("Q", &[&rng.pick(&fresh), &rng.pick(&fresh)]),
                };
                p = and(vec![p, extra]);
            }
            let p = env.canonicalize(&p);
            if p.cost() <= 4 && !programs.contains(&p) && !made.contains(&p) {
                made.push(p);
            }
        }
        if made.len() == 6 {
            programs.extend(made);
            families += 1;
        }
    }
    let tables = Tables::from_programs(&programs, env.registry.snapshot(env.generation).expect("snapshot"), CTX);
    let candidates = relevant(&minimal(&programs, &env.signatures).defs, &programs);
    History { programs, tables, signatures: env.signatures.clone(), candidates }
}

/// The history, its libraries and every control, in a fixed order. `notes` records shortfalls.
pub fn libraries() -> (History, Vec<Named>, Vec<Value>) {
    let h = history(HISTORY_SEED);
    let every = Library::from_defs(&h.candidates, &h.signatures).expect("candidates");
    let four = acquire(&h, 4);
    let mut out = vec![
        Named { name: "H109".into(), library: every },
        Named { name: "H4".into(), library: four.clone() },
    ];
    let mut notes = Vec::new();
    let mut add = |name: String, (library, missing): (Library, usize)| {
        notes.push(json!({"library": name.clone(), "unmatched_definitions": missing}));
        out.push(Named { name, library });
    };
    for draw in 0..3u64 {
        add(format!("RS{draw}"), matched(&h.candidates, &h, Redraw::Skeleton, 0x6704_A100 + draw));
        add(format!("RP{draw}"), matched(&h.candidates, &h, Redraw::Sharing, 0x6704_A200 + draw));
    }
    for draw in 0..2u64 {
        add(format!("R4S{draw}"), matched(four.defs(), &h, Redraw::Skeleton, 0x6704_A300 + draw));
    }
    let largest = h.programs.iter().map(Node::cost).max().unwrap_or(1);
    let universe = universe_over(&["P", "Q", "R"], &history_entities(), largest);
    let reference = Library::from_defs(&h.candidates, &h.signatures).expect("candidates");
    add("RF0".into(), (placebo(&reference, &universe, &h.signatures, 0x6704_A400), 0));
    for draw in 0..2u64 {
        let u = unrelated_history(0x6704_A500 + draw);
        let library = Library::from_defs(&u.candidates, &u.signatures).expect("candidates");
        add(format!("U{draw}"), (library, 0));
    }
    (h, out, notes)
}

/// Size, admission time and expansion behaviour of one library over two task entities and `hub`.
pub fn describe(named: &Named, h: &History) -> Value {
    let defs = named.library.defs();
    let mut times: Vec<f64> = (0..5)
        .map(|_| {
            let t = Instant::now();
            drop(Library::from_defs(defs, &h.signatures).expect("library"));
            t.elapsed().as_secs_f64() * 1e6
        })
        .collect();
    times.sort_by(f64::total_cmp);
    let entities: Vec<String> = ["t1m", "t1n", "hub"].iter().map(|s| s.to_string()).collect();
    let universe = universe_over(&["P", "Q", "R"], &entities, 7);
    let (mut bindings, mut admitted) = (0u64, 0u64);
    let mut expansions = BTreeSet::new();
    let mut by_cost = [0u64; 8];
    for d in defs {
        for args in universe.tuples(&d.params, 0) {
            bindings += 1;
            let Ok(n) = named.library.instantiate(&d.id, &args) else { continue };
            if n.cost() > 7 {
                continue;
            }
            admitted += 1;
            let cost = n.cost();
            if expansions.insert(n.encode()) {
                by_cost[cost] += 1;
            }
        }
    }
    let mut params = [0u64; 9];
    defs.iter().for_each(|d| params[d.params.len()] += 1);
    let body: usize = defs.iter().map(|d| d.body.cost()).sum();
    let conj = defs.iter().filter(|d| matches!(d.body, Node::And(_))).count();
    let disj = defs.iter().filter(|d| matches!(d.body, Node::Or(_))).count();
    json!({"library": named.name, "definitions": defs.len(), "params_histogram": params, "body_cost_sum": body,
        "conjunctions": conj, "disjunctions": disj, "encoded_bits": encode_library(&named.library, &h.tables).0.len(),
        "admission_us": times[2], "bindings": bindings, "admitted_calls": admitted,
        "distinct_expansions": expansions.len(), "distinct_expansions_by_cost": by_cost})
}
