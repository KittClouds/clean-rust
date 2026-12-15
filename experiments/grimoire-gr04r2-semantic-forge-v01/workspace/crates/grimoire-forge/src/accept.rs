//! Acceptance contracts: what may be said about an answer, kept apart from how it was found.
//!
//! The candidate space is the universe's programs up to its size bound, whatever library is held: a
//! library changes construction cost and so the order of discovery, never which programs exist. Three
//! facts follow, all checked in tests/accept.rs.
//!
//! 1. A consistent program of size `s`, however it was found, bounds the least consistent size by `s`,
//!    so searching the universe bounded at `s` returns what searching it at its full bound returns.
//! 2. Exhausting the levels below `s` and finding nothing certifies that `s` is the least size. It
//!    says nothing about which other programs of size `s` exist.
//! 3. Two consistent programs that differ in meaning prove that the observations do not identify the
//!    meaning within the bound. Finding none proves nothing.
//!
//! Anything that is a function of every consistent program, or of every one of least size, does not
//! depend on the order of discovery. Anything that is a function of the programs a particular order
//! happened to reach does.

use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::time::Instant;

use grimoire_abstraction::def::Library;
use grimoire_abstraction::node::Node;
use grimoire_gr04_harness::Task;
use grimoire_gr04r::engine::Gate;
use grimoire_gr04r::{Problem, Sig, parse, problem};
use serde_json::{Value, json};

use crate::body;
use crate::controls::Named;
use crate::guided::{self, Options, PRIMITIVE_FIRST, PROBE, Staged, combine_meaning, search_to};
use crate::interval::{interval, observations};
use crate::recruit::{self, Policy};
use crate::support::{Literals, Lits, covers};
use crate::transfer::{CAP, GUIDE_ATOMS, Loaded};

/// Candidates whose neighbourhood is searched for a competitor.
const WITNESS_MEMBERS: usize = 4;

/// Minimal sets of literals; without quantifiers, equal exactly when the programs are equivalent.
pub type Meaning = Vec<Vec<u16>>;

/// A program over literal indices (`2 * atom`, plus 1 when negated).
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Tree {
    Lit(usize),
    Op(bool, Vec<Tree>),
}

impl Tree {
    pub fn size(&self) -> usize {
        match self {
            Tree::Lit(l) => Literals::weight(*l),
            Tree::Op(_, o) => 1 + o.iter().map(Tree::size).sum::<usize>(),
        }
    }

    fn widest(&self) -> usize {
        match self {
            Tree::Lit(_) => 0,
            Tree::Op(_, o) => o.len().max(o.iter().map(Tree::widest).max().unwrap_or(0)),
        }
    }

    fn literals(&self, out: &mut Lits) {
        match self {
            Tree::Lit(l) => out.insert(*l),
            Tree::Op(_, o) => o.iter().for_each(|c| c.literals(out)),
        }
    }

    pub fn meaning(&self) -> Meaning {
        match self {
            Tree::Lit(l) => vec![vec![*l as u16]],
            Tree::Op(conj, o) => {
                let mut parts = o.iter().map(Tree::meaning);
                let first = parts.next().expect("operand");
                parts.fold(first, |a, b| combine_meaning(*conj, &a, &b))
            }
        }
    }
}

pub fn class(meaning: &Meaning) -> u64 {
    use std::hash::{Hash, Hasher};
    let mut h = std::collections::hash_map::DefaultHasher::new();
    meaning.hash(&mut h);
    h.finish()
}

/// One competitor found, and where.
#[derive(Debug, Clone)]
pub struct Witness {
    pub tree: Tree,
    /// `answer` (already among the candidates), `edit` or `interval`.
    pub source: &'static str,
}

pub struct Reading<'a> {
    pub task: &'a Task,
    pub pb: Problem<'a>,
    pub lits: Literals,
    atom_at: HashMap<String, usize>,
}

impl<'a> Reading<'a> {
    pub fn new(task: &'a Task) -> Reading<'a> {
        let pb = problem(task);
        let lits = Literals::new(&pb);
        let atom_at = lits.atoms.iter().enumerate().map(|(i, a)| (a.clone(), i)).collect();
        Reading { task, pb, lits, atom_at }
    }

    /// A program without quantifiers, negation over atoms only.
    pub fn tree(&self, n: &Node) -> Tree {
        match n {
            Node::Rel { .. } => Tree::Lit(2 * self.atom_at[&n.encode()]),
            Node::Not(q) => match self.tree(q) {
                Tree::Lit(l) => Tree::Lit(l ^ 1),
                op => panic!("negation over {op:?}"),
            },
            Node::And(o) | Node::Or(o) => {
                Tree::Op(matches!(n, Node::And(_)), o.iter().map(|c| self.tree(c)).collect())
            }
            other => panic!("outside the universe: {}", other.encode()),
        }
    }

    pub fn read(&self, text: &str) -> Tree {
        self.tree(&parse(self.task, text))
    }

    pub fn sig(&self, t: &Tree) -> Sig {
        match t {
            Tree::Lit(l) => self.lits.sigs[*l],
            Tree::Op(conj, o) => {
                let mut parts = o.iter().map(|c| self.sig(c));
                let first = parts.next().expect("operand");
                parts.fold(first, |a, b| if *conj { a.and(b) } else { a.or(b) })
            }
        }
    }

    pub fn consistent(&self, t: &Tree) -> bool {
        self.sig(t) == self.pb.target
    }

    /// Canonical program text, as the search writes it.
    pub fn text(&self, t: &Tree) -> String {
        fn source(r: &Reading, t: &Tree) -> Node {
            match t {
                Tree::Lit(l) => {
                    let atom = parse(r.task, &r.lits.atoms[l / 2]);
                    if l % 2 == 1 { Node::Not(Box::new(atom)) } else { atom }
                }
                Tree::Op(true, o) => Node::And(o.iter().map(|c| source(r, c)).collect()),
                Tree::Op(false, o) => Node::Or(o.iter().map(|c| source(r, c)).collect()),
            }
        }
        self.task.env.canonicalize(&source(self, t)).encode()
    }

    /// Admits a competitor only if it is a different meaning, within `limit`, and consistent.
    fn competes(&self, t: &Tree, meaning: &Meaning, limit: usize) -> bool {
        t.size() <= limit
            && t.widest() <= self.task.universe.max_operands
            && self.consistent(t)
            && t.meaning() != *meaning
    }

    /// Looks, without search, for a consistent program of at most `limit` that means something else
    /// than the candidates do. A hit proves ambiguity; a miss proves nothing.
    pub fn witness(&self, members: &[Tree], limit: usize) -> (Option<Witness>, usize) {
        let mut members: Vec<&Tree> = members.iter().collect();
        members.sort_by_key(|t| t.size());
        let Some(first) = members.first() else { return (None, 0) };
        let meaning = first.meaning();
        let mut checked = 0;
        if let Some(other) = members.iter().find(|t| t.size() <= limit && t.meaning() != meaning) {
            return (Some(Witness { tree: (*other).clone(), source: "answer" }), checked);
        }
        let n = self.lits.sigs.len();
        for member in members.iter().take(WITNESS_MEMBERS) {
            let mut found = None;
            edits(member, n, &mut |t| {
                checked += 1;
                if self.competes(&t, &meaning, limit) {
                    found = Some(t);
                }
                found.is_none()
            });
            if let Some(tree) = found {
                return (Some(Witness { tree, source: "edit" }), checked);
            }
        }
        for member in members.iter().take(WITNESS_MEMBERS) {
            let mut support = Lits::default();
            member.literals(&mut support);
            if support.count() > 12 {
                continue;
            }
            for t in self.extremes(support) {
                checked += 1;
                if self.competes(&t, &meaning, limit) {
                    return (Some(Witness { tree: t, source: "interval" }), checked);
                }
            }
        }
        (None, checked)
    }

    /// The least and greatest monotone functions of `support` that fit the observations, written as
    /// programs.
    fn extremes(&self, support: Lits) -> Vec<Tree> {
        let join = |conj: bool, parts: Vec<Tree>| {
            if parts.len() == 1 { parts.into_iter().next().expect("part") } else { Tree::Op(conj, parts) }
        };
        let of = |conj: bool, set: Lits| join(conj, set.iter().map(Tree::Lit).collect());
        let mut out = Vec::new();
        let low = interval(&self.pb, &self.lits, support).low;
        if !low.is_empty() && low.iter().all(|s| s.count() > 0) {
            out.push(join(false, low.into_iter().map(|s| of(true, s)).collect()));
        }
        // The greatest function is zero exactly below a maximal zero; each gives one clause.
        let inside = |p: Lits| support.minus(support.minus(p));
        let zeros: Vec<Lits> = observations(&self.pb, &self.lits).1.into_iter().map(inside).collect();
        let mut maximal: Vec<Lits> = Vec::new();
        let mut sorted = zeros;
        sorted.sort_by_key(|s| (std::cmp::Reverse(s.count()), *s));
        for s in sorted {
            if !maximal.iter().any(|m| s.subset_of(*m)) {
                maximal.push(s);
            }
        }
        if !maximal.is_empty() && maximal.iter().all(|z| *z != support) {
            out.push(join(true, maximal.into_iter().map(|z| of(false, support.minus(z))).collect()));
        }
        out
    }

    /// The least size any consistent program can have, from the literal covers alone.
    pub fn lower_bound(&self) -> Option<usize> {
        let c = covers(&self.pb, &self.lits, self.pb.universe.max_size - 1, guided::COVER_NODES);
        if c.truncated {
            return None;
        }
        c.minimal.iter().map(|m| m.weight() + usize::from(m.count() >= 2)).min()
    }
}

/// Every program one edit away: a literal replaced, a connective switched, an operand dropped or a
/// literal added. Stops when `keep` returns false.
fn edits(t: &Tree, literals: usize, keep: &mut dyn FnMut(Tree) -> bool) -> bool {
    match t {
        Tree::Lit(l) => (0..literals).filter(|x| x != l).all(|x| keep(Tree::Lit(x))),
        Tree::Op(conj, o) => {
            if !keep(Tree::Op(!conj, o.clone())) {
                return false;
            }
            for i in 0..o.len() {
                let mut rest = o.clone();
                rest.remove(i);
                let shrunk = if rest.len() == 1 { rest.pop().expect("operand") } else { Tree::Op(*conj, rest) };
                if !keep(shrunk) {
                    return false;
                }
                let more = edits(&o[i], literals, &mut |child| {
                    let mut changed = o.clone();
                    changed[i] = child;
                    keep(Tree::Op(*conj, changed))
                });
                if !more {
                    return false;
                }
            }
            (0..literals).all(|x| {
                let mut wider = o.clone();
                wider.push(Tree::Lit(x));
                keep(Tree::Op(*conj, wider))
            })
        }
    }
}

/// How often each symbol occurs in the answers of earlier tasks.
#[derive(Debug, Clone, Default)]
pub struct Frequencies {
    weight: BTreeMap<String, f64>,
    unseen: f64,
}

fn symbols(n: &Node, out: &mut Vec<String>) {
    match n {
        Node::Rel { pred, .. } => out.push(pred.clone()),
        Node::Not(_) => out.push("not".into()),
        Node::And(_) => out.push("and".into()),
        Node::Or(_) => out.push("or".into()),
        other => panic!("outside the universe: {}", other.encode()),
    }
    n.children().iter().for_each(|c| symbols(c, out));
}

impl Frequencies {
    /// From the library-free answers on earlier tasks, each task counting once.
    pub fn from_history(tasks: &[Loaded]) -> Frequencies {
        let mut counts: BTreeMap<String, f64> = BTreeMap::new();
        for loaded in tasks {
            let pb = problem(&loaded.task);
            let o = options(&pb, false, Gate::All);
            let found = guided::search(&pb, &Library::default(), o);
            for text in &found.survivors {
                let mut s = Vec::new();
                symbols(&parse(&loaded.task, text), &mut s);
                s.into_iter().for_each(|s| *counts.entry(s).or_default() += 1.0 / found.survivors.len() as f64);
            }
        }
        let total = counts.values().sum::<f64>() + counts.len() as f64 + 1.0;
        Frequencies {
            weight: counts.iter().map(|(s, n)| (s.clone(), -((n + 1.0) / total).ln())).collect(),
            unseen: -(1.0 / total).ln(),
        }
    }

    /// Summed surprise of a program's symbols: a preference, not evidence.
    pub fn weigh(&self, n: &Node) -> f64 {
        let mut s = Vec::new();
        symbols(n, &mut s);
        s.iter().map(|s| *self.weight.get(s).unwrap_or(&self.unseen)).sum()
    }
}

fn options(pb: &Problem, lazy: bool, gate: Gate) -> Options {
    Options { lazy, guided: pb.atoms.len() <= GUIDE_ATOMS, gate, cap: CAP }
}

fn us(since: Instant) -> f64 {
    since.elapsed().as_secs_f64() * 1e6
}

fn median(mut t: Vec<f64>) -> f64 {
    t.sort_by(f64::total_cmp);
    t[t.len() / 2]
}

/// The library-free search deepened one size at a time, each pass bounded at that size. Its answer is
/// the search's; only the pruning differs.
fn deepen(pb: &Problem, none: &Library, o: Options) -> guided::Outcome {
    let max = pb.universe.max_size;
    let mut bound = (PRIMITIVE_FIRST + 1).min(max);
    loop {
        let mut s = Staged::new(pb, none, o);
        s.bound(bound);
        s.advance(bound);
        if s.outcome().level.is_some() || bound == max {
            return s.outcome();
        }
        bound += 1;
    }
}

/// Exhausts the bound, level by level, stopping as soon as two meanings fit: whether the observations
/// identify the meaning within the bound. Returns the meanings seen.
fn justify(r: &Reading, none: &Library) -> BTreeSet<u64> {
    let mut s = Staged::new(&r.pb, none, options(&r.pb, false, Gate::All));
    s.enumerate();
    let mut seen = BTreeSet::new();
    let mut read = 0;
    for level in 1..=r.pb.universe.max_size {
        s.advance(level);
        for (_, text) in &s.every()[read..] {
            seen.insert(class(&r.read(text).meaning()));
            if seen.len() > 1 {
                return seen;
            }
        }
        read = s.every().len();
    }
    assert!(!s.outcome().incomplete, "{}: enumeration incomplete", r.task.id);
    seen
}

fn median_of(repeats: usize, mut run: impl FnMut()) -> f64 {
    median((0..repeats)
        .map(|_| {
            let started = Instant::now();
            run();
            us(started)
        })
        .collect())
}

fn noted(r: &Reading, witness: &Option<Witness>) -> Value {
    witness.as_ref().map_or(Value::Null, |w| {
        let text = r.text(&w.tree);
        assert!(body::confirm(r.task, std::slice::from_ref(&text)).0, "{}: unsound witness {text}", r.task.id);
        json!({"source": w.source, "size": w.tree.size(), "class": class(&w.tree.meaning()).to_string()})
    })
}

/// The programs of an answer, as distinct (meaning, size) with their preference weights.
fn described(r: &Reading, survivors: &[String], weights: &Frequencies) -> Value {
    let mut out: BTreeMap<(u64, usize, u64), usize> = BTreeMap::new();
    for text in survivors {
        let node = parse(r.task, text);
        let tree = r.tree(&node);
        assert!(r.consistent(&tree), "{}: an answer does not fit its evidence: {text}", r.task.id);
        let w = (weights.weigh(&node) * 1e6).round() as u64;
        *out.entry((class(&tree.meaning()), tree.size(), w)).or_default() += 1;
    }
    out.into_iter().map(|((c, size, w), n)| json!([c.to_string(), size, w, n])).collect()
}

/// What is run on every task: the library-free search, the same search told the least size in
/// advance, and each discovery policy followed by the confirmations.
pub struct Plan<'l> {
    /// `(name, policy, bodies, history)`.
    pub arms: Vec<(String, Policy, Vec<&'l Library>, usize)>,
    /// Single bodies whose step is recorded, `(name, library, history)`.
    pub bodies: Vec<(String, &'l Library, usize)>,
    pub weights: Vec<Frequencies>,
}

pub fn plan<'l>(libraries: &'l [Named], histories: &[Vec<Loaded>]) -> Plan<'l> {
    let of = |name: String| &libraries.iter().find(|l| l.name == name).unwrap_or_else(|| panic!("{name}")).library;
    let mut arms = Vec::new();
    let mut bodies = vec![("A.preq".to_string(), of("A.preq".into()), 0)];
    for i in 0..histories.len() {
        let preq = of(format!("AB{i}.preq"));
        let util = of(format!("AB{i}.util"));
        let archive = of(format!("AB{i}.archive"));
        arms.push((format!("P{i}"), Policy::parse("all/4"), vec![preq], i));
        arms.push((format!("U{i}"), Policy::parse("all/4"), vec![util], i));
        arms.push((format!("R{i}"), Policy::parse("s7/4"), vec![of("A.preq".into()), util, archive], i));
        bodies.push((format!("AB{i}.preq"), preq, i));
        bodies.push((format!("AB{i}.util"), util, i));
        bodies.push((format!("AB{i}.archive"), archive, i));
    }
    Plan { arms, bodies, weights: histories.iter().map(|h| Frequencies::from_history(h)).collect() }
}

/// One discovery arm on one task. Times are medians; the answers are asserted equal across repeats.
fn arm(r: &Reading, policy: &Policy, bodies: &[&Library], weights: &Frequencies, repeats: usize, full: &[String]) -> Value {
    let none = Library::default();
    let pb = &r.pb;
    let guided = pb.atoms.len() <= GUIDE_ATOMS;
    let mut times: [Vec<f64>; 5] = Default::default();
    let mut row = Value::Null;
    for _ in 0..repeats {
        let started = Instant::now();
        let mut d = recruit::discover(pb, &none, policy, bodies, guided);
        let Some(hit) = d.hit.take() else {
            let out = d.finish();
            times[0].push(us(started));
            (1..5).for_each(|k| times[k].push(0.0));
            assert_eq!(out.survivors, full, "{}: a miss changed the primitive answer", r.task.id);
            row = json!({"hit": 0, "tried": d.trace.tried, "found": Value::Null});
            continue;
        };
        times[0].push(us(started));
        let trees: Vec<Tree> = hit.survivors.iter().map(|s| r.read(s)).collect();
        let size = trees.iter().map(Tree::size).min().expect("an answer");

        let started = Instant::now();
        let (witness, checked) = r.witness(&trees, size);
        times[1].push(us(started));

        // Confirmation: nothing above `size` is wanted; first the levels below it, then `size`.
        let started = Instant::now();
        d.primitive.bound(size);
        d.primitive.advance(size - 1);
        times[2].push(us(started));
        let found_below = d.primitive.done() && d.primitive.outcome().level.is_some();
        let started = Instant::now();
        d.primitive.advance(size);
        times[3].push(us(started));
        let exact = d.primitive.outcome();
        assert_eq!(exact.survivors, full, "{}: bounded confirmation differs from the search", r.task.id);
        assert!(hit.survivors.iter().all(|s| body::confirm(r.task, std::slice::from_ref(s)).0));

        // The same check, admitting competitors up to the universe's bound.
        let started = Instant::now();
        let (wide, _) = r.witness(&trees, pb.universe.max_size);
        times[4].push(us(started));

        row = json!({"hit": d.trace.hit, "tried": d.trace.tried, "size": size, "found_below": found_below,
            "checked": checked, "witness": noted(r, &witness), "wide": noted(r, &wide),
            "found": described(r, &hit.survivors, weights)});
    }
    let [d_us, w_us, below_us, at_us, wn_us] = times.map(median);
    row["wn_us"] = wn_us.into();
    row["d_us"] = d_us.into();
    row["w_us"] = w_us.into();
    row["below_us"] = below_us.into();
    row["at_us"] = at_us.into();
    row
}

/// One row per task.
pub fn run_tasks(set: &str, tasks: &[Loaded], plan: &Plan, repeats: usize) -> Vec<Value> {
    let none = Library::default();
    let mut rows = Vec::new();
    for (t, loaded) in tasks.iter().enumerate() {
        let r = Reading::new(&loaded.task);
        let pb = &r.pb;
        let max = pb.universe.max_size;
        let primitive = options(pb, false, Gate::All);
        let time_primitive = |bound: Option<usize>| {
            let mut t = Vec::new();
            let mut last = None;
            for _ in 0..repeats {
                let started = Instant::now();
                let mut s = Staged::new(pb, &none, primitive);
                if let Some(b) = bound {
                    s.bound(b);
                }
                s.advance(max);
                t.push(us(started));
                last = Some(s.outcome());
            }
            (median(t), last.expect("ran"))
        };
        let (n0_us, full) = time_primitive(None);
        assert!(!full.incomplete, "{}: incomplete", loaded.task.id);
        // The same search told the least size in advance: the most any incumbent could save it.
        let oracle_us = full.level.map(|l| {
            let (t, out) = time_primitive(Some(l));
            assert_eq!(out.survivors, full.survivors, "{}: the bound changed the answer", loaded.task.id);
            t
        });
        let deepen_us = median_of(repeats, || {
            assert_eq!(deepen(pb, &none, primitive).survivors, full.survivors, "{}: deepening", loaded.task.id);
        });
        let trees: Vec<Tree> = full.survivors.iter().map(|s| r.read(s)).collect();
        let mut wide = None;
        let n0_wn_us = median_of(repeats, || wide = r.witness(&trees, max).0);
        let mut meanings = BTreeSet::new();
        let justify_us = median_of(repeats, || meanings = justify(&r, &none));
        let started = Instant::now();
        let lower = r.lower_bound();
        let lower_us = us(started);

        let mut arms = serde_json::Map::new();
        // Arms are taken from a different start on each task, so that none is always timed first.
        for k in 0..plan.arms.len() {
            let (name, policy, bodies, history) = &plan.arms[(k + t) % plan.arms.len()];
            arms.insert(name.clone(), arm(&r, policy, bodies, &plan.weights[*history], repeats, &full.survivors));
        }
        let invoked = max > PRIMITIVE_FIRST && full.level.is_none_or(|l| l > PRIMITIVE_FIRST);
        let mut bodies = serde_json::Map::new();
        if invoked {
            let step = Options { lazy: true, guided: false, gate: Gate::Compatible, cap: CAP };
            for (name, library, history) in &plan.bodies {
                let started = Instant::now();
                let out = search_to(pb, library, step, PROBE);
                let step_us = us(started);
                bodies.insert(name.clone(),
                    json!({"us": step_us, "found": described(&r, &out.survivors, &plan.weights[*history])}));
            }
        }
        let weighed: Vec<Value> = plan.weights.iter().map(|w| described(&r, &full.survivors, w)).collect();
        rows.push(json!({"set": set, "task": loaded.task.id, "stratum": loaded.stratum, "family": loaded.family,
            "atoms": pb.atoms.len(), "max_size": max, "level": full.level, "invoked": invoked,
            "target": class(&r.tree(&loaded.task.hidden).meaning()).to_string(),
            "n0_us": n0_us, "oracle_us": oracle_us, "deepen_us": deepen_us, "n0_wn_us": n0_wn_us,
            "n0_wide": noted(&r, &wide), "justify_us": justify_us,
            "identified": (meanings.len() == 1).then(|| meanings.first().expect("one").to_string()), "lower": lower, "lower_us": lower_us,
            "n0": weighed, "arms": arms, "bodies": bodies}));
        if t % 16 == 15 {
            eprintln!("{set} {}/{}", t + 1, tasks.len());
        }
    }
    rows
}

/// Every consistent program within the bound, by meaning: the reference for identification. Exhaustive
/// and not timed as a mechanism.
pub fn identify(set: &str, loaded: &Loaded) -> Value {
    let r = Reading::new(&loaded.task);
    let none = Library::default();
    let mut s = Staged::new(&r.pb, &none, options(&r.pb, false, Gate::All));
    s.enumerate();
    let started = Instant::now();
    s.advance(r.pb.universe.max_size);
    let took = us(started);
    let mut classes: BTreeMap<u64, (usize, usize)> = BTreeMap::new();
    for (level, text) in s.every() {
        let tree = r.read(text);
        assert!(r.consistent(&tree) && tree.size() == *level, "{}: enumeration", loaded.task.id);
        let e = classes.entry(class(&tree.meaning())).or_insert((*level, 0));
        e.0 = e.0.min(*level);
        e.1 += 1;
    }
    json!({"set": set, "task": loaded.task.id, "incomplete": s.outcome().incomplete, "us": took,
        "target": class(&r.tree(&loaded.task.hidden).meaning()).to_string(),
        "programs": s.every().len(),
        "classes": classes.into_iter().map(|(c, (size, n))| json!([c.to_string(), size, n])).collect::<Vec<_>>()})
}
