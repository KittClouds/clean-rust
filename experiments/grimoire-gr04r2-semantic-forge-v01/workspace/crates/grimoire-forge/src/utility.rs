//! Selection by what a library does to search.
//!
//! The library is consulted in one bounded step: after the primitive levels, the search tries calls
//! and pairs of cost-1 programs, and if nothing fits it starts the primitive search again. So for a
//! task those levels do not settle, a library costs the step's own time, and either saves the whole
//! primitive search or saves nothing. Whether it answers follows from the applications each
//! definition admits, so it can be computed for any library without searching; only the step's time
//! is estimated, from a fit.
//!
//! Scoring reads tasks generated for scoring, never history or evaluation tasks.

use std::collections::HashMap;
use std::time::Instant;

use grimoire_abstraction::def::{Def, Library};
use grimoire_abstraction::node::Node;
use grimoire_gr04r::engine::{Gate, Sig};
use grimoire_gr04r::{problem, verdict};

use crate::economics::{Code, Corpus};
use crate::guided::{CostOne, Options, PRIMITIVE_FIRST, PROBE, combine_meaning, cost_one, search, search_to};
use crate::support::Literals;
use crate::transfer::{CAP, GUIDE_ATOMS, Loaded};

/// A definition selected by predicted time alone must newly answer at least this many scoring tasks.
pub const MIN_SUPPORT: usize = 2;

/// One scoring task with its library-free search already timed.
pub struct ScoreTask {
    pub loaded: Loaded,
    /// Environment, for weighting: tasks of each environment share equal total weight.
    pub env: usize,
    pub first_us: f64,
    pub full_us: f64,
    /// Whether the primitive levels leave the task to the library step.
    pub invoked: bool,
    /// Whether the library-free answer is a single wrong program.
    pub free_wrong: bool,
    target: Sig,
    hidden: u64,
    max_size: usize,
    max_operands: usize,
}

fn fingerprint(meaning: &[Vec<u16>]) -> u64 {
    use std::hash::{Hash, Hasher};
    let mut h = std::collections::hash_map::DefaultHasher::new();
    meaning.hash(&mut h);
    h.finish()
}

fn meaning_of(n: &Node, negated: bool, atoms: &HashMap<String, usize>) -> Vec<Vec<u16>> {
    match n {
        Node::Rel { .. } => vec![vec![2 * atoms[&n.encode()] as u16 + u16::from(negated)]],
        Node::Not(q) => meaning_of(q, !negated, atoms),
        Node::And(o) | Node::Or(o) => {
            let conj = matches!(n, Node::And(_)) != negated;
            let mut parts = o.iter().map(|c| meaning_of(c, negated, atoms));
            let first = parts.next().expect("operand");
            parts.fold(first, |a, b| combine_meaning(conj, &a, &b))
        }
        _ => unreachable!("targets are quantifier-free formulas"),
    }
}

fn median(mut v: Vec<f64>) -> f64 {
    v.sort_by(f64::total_cmp);
    v[v.len() / 2]
}

fn timed<T>(repeats: usize, f: impl Fn() -> T) -> (f64, T) {
    let mut times = Vec::new();
    let mut last = None;
    for _ in 0..repeats {
        let started = Instant::now();
        let out = f();
        times.push(started.elapsed().as_secs_f64() * 1e6);
        last = Some(out);
        if times[0] > 2e6 {
            break;
        }
    }
    (median(times), last.expect("ran"))
}

/// Times the library-free search on each task, one at a time.
pub fn scoring(sets: Vec<(usize, Vec<Loaded>)>, repeats: usize) -> Vec<ScoreTask> {
    let mut out = Vec::new();
    for (env, tasks) in sets {
        for loaded in tasks {
            let pb = problem(&loaded.task);
            let none = Library::default();
            let guided = pb.atoms.len() <= GUIDE_ATOMS;
            let options = Options { lazy: false, guided, gate: Gate::All, cap: CAP };
            let (first_us, first) = timed(repeats, || search_to(&pb, &none, options, PRIMITIVE_FIRST));
            let (full_us, full) = timed(repeats, || search(&pb, &none, options));
            let answer = verdict(&loaded.task, &full.survivors);
            let lits = Literals::new(&pb);
            let atoms: HashMap<String, usize> = lits.atoms.iter().enumerate().map(|(i, a)| (a.clone(), i)).collect();
            let hidden = fingerprint(&meaning_of(&loaded.task.hidden, false, &atoms));
            let task = ScoreTask {
                env,
                first_us,
                full_us,
                invoked: first.level.is_none() && !first.incomplete && pb.universe.max_size > PRIMITIVE_FIRST,
                free_wrong: answer.classes == 1 && !answer.holds_target,
                target: pb.target,
                hidden,
                max_size: pb.universe.max_size,
                max_operands: pb.universe.max_operands,
                loaded,
            };
            out.push(task);
        }
    }
    out
}

/// The time of the library step, fitted as `base + a·signature ops + b·calls + c·calls²`.
#[derive(Debug, Clone, Copy)]
pub struct Cost {
    pub base: f64,
    pub per_op: f64,
    pub per_call: f64,
    pub per_pair: f64,
}

impl Cost {
    pub fn step(&self, ops: f64, calls: f64) -> f64 {
        self.base + self.per_op * ops + self.per_call * calls + self.per_pair * calls * calls
    }
}

/// Least squares over the terms named by `mask`; the others are zero.
fn solve(rows: &[([f64; 4], f64)], mask: u32) -> Option<[f64; 4]> {
    let used: Vec<usize> = (0..4).filter(|i| mask >> i & 1 == 1).collect();
    let n = used.len();
    let mut a = vec![vec![0.0f64; n + 1]; n];
    for (x, y) in rows {
        for i in 0..n {
            for j in 0..n {
                a[i][j] += x[used[i]] * x[used[j]];
            }
            a[i][n] += x[used[i]] * y;
        }
    }
    for i in 0..n {
        if a[i][i].abs() < 1e-9 {
            return None;
        }
        for r in i + 1..n {
            let f = a[r][i] / a[i][i];
            for c in i..=n {
                a[r][c] -= f * a[i][c];
            }
        }
    }
    let mut w = [0.0f64; 4];
    for i in (0..n).rev() {
        w[used[i]] = (a[i][n] - (i + 1..n).map(|c| a[i][c] * w[used[c]]).sum::<f64>()) / a[i][i];
    }
    Some(w)
}

/// Least squares over measured library steps. Returns the fit and the share of variance it explains.
pub fn calibrate(tasks: &[ScoreTask], libraries: &[Library], every: usize) -> (Cost, f64, usize) {
    let mut rows: Vec<([f64; 4], f64)> = Vec::new();
    for task in tasks.iter().filter(|t| t.invoked).step_by(every) {
        let pb = problem(&task.loaded.task);
        for library in libraries {
            let options = Options { lazy: true, guided: false, gate: Gate::Compatible, cap: CAP };
            let (us, out) = timed(3, || search_to(&pb, library, options, PROBE));
            let n = out.work.calls_distinct as f64;
            rows.push(([1.0, out.work.sig_ops as f64, n, n * n], us));
        }
    }
    // No term may lower the predicted time: a negative coefficient, extrapolated to a large library,
    // would predict that admitting more calls makes the step free. The fit is the best least squares
    // over every subset of the terms whose coefficients all come out non-negative.
    let residual = |w: &[f64; 4]| -> f64 {
        rows.iter().map(|(x, y)| (y - (0..4).map(|i| w[i] * x[i]).sum::<f64>()).powi(2)).sum()
    };
    let w = (1u32..16)
        .filter_map(|mask| solve(&rows, mask))
        .filter(|w| w.iter().all(|&v| v >= 0.0))
        .min_by(|a, b| residual(a).total_cmp(&residual(b)))
        .expect("the constant term alone is non-negative");
    let mean = rows.iter().map(|r| r.1).sum::<f64>() / rows.len() as f64;
    let total: f64 = rows.iter().map(|r| (r.1 - mean).powi(2)).sum();
    let left = residual(&w);
    let cost = Cost { base: w[0], per_op: w[1], per_call: w[2], per_pair: w[3] };
    (cost, 1.0 - left / total, rows.len())
}

/// What one task's library step can see.
struct TaskItems {
    items: Vec<CostOne>,
    atoms: usize,
    /// Per candidate: the items its admitted applications are, and the signature operations.
    calls: Vec<Vec<u32>>,
    ops: Vec<u32>,
}

fn task_items(task: &ScoreTask, pool: &[Library]) -> TaskItems {
    let pb = problem(&task.loaded.task);
    let none = Library::default();
    let (items, atoms, _) = cost_one(&pb, &none);
    let mut items = items;
    let mut known: HashMap<u64, u32> = items.iter().enumerate().map(|(i, x)| (x.hash, i as u32)).collect();
    let mut calls = Vec::with_capacity(pool.len());
    let mut ops = Vec::with_capacity(pool.len());
    for one in pool {
        let (found, skip, spent) = cost_one(&pb, one);
        let mut here = Vec::with_capacity(found.len() - skip);
        for item in found.into_iter().skip(skip) {
            let next = items.len() as u32;
            let id = *known.entry(item.hash).or_insert(next);
            if id == next {
                items.push(item);
            }
            here.push(id);
        }
        calls.push(here);
        ops.push(spent as u32);
    }
    TaskItems { items, atoms, calls, ops }
}

/// The candidates of one corpus as they act on a set of scoring tasks.
pub struct Evidence<'a> {
    tasks: &'a [ScoreTask],
    seen: Vec<Option<TaskItems>>,
    weight: Vec<f64>,
}

impl<'a> Evidence<'a> {
    pub fn new(tasks: &'a [ScoreTask], corpus: &Corpus, threads: usize) -> Evidence<'a> {
        let pool: Vec<Library> = (0..corpus.pool.len()).map(|i| corpus.library(&[i])).collect();
        let seen = std::thread::scope(|scope| {
            let workers: Vec<_> = tasks
                .chunks(tasks.len().div_ceil(threads).max(1))
                .map(|chunk| {
                    let pool = &pool;
                    scope.spawn(move || {
                        chunk.iter().map(|t| t.invoked.then(|| task_items(t, pool))).collect::<Vec<_>>()
                    })
                })
                .collect();
            workers.into_iter().flat_map(|w| w.join().expect("items")).collect()
        });
        let envs = tasks.iter().map(|t| t.env).max().unwrap_or(0) + 1;
        let mut count = vec![0usize; envs];
        tasks.iter().for_each(|t| count[t.env] += 1);
        let used = count.iter().filter(|&&c| c > 0).count() as f64;
        let weight = tasks.iter().map(|t| 1.0 / (used * count[t.env] as f64)).collect();
        Evidence { tasks, seen, weight }
    }
}

/// What a library does on one task.
#[derive(Debug, Clone, Default)]
struct State {
    present: Vec<u32>,
    held: Vec<bool>,
    /// 0 when the step does not answer.
    level: u8,
    /// The first meaning found at that level, and whether another differs.
    first: u64,
    many: bool,
    right: bool,
    ops: f64,
    calls: f64,
}

#[derive(Clone, Copy)]
struct Found {
    level: u8,
    first: u64,
    many: bool,
    right: bool,
}

impl Found {
    fn add(&mut self, level: u8, meaning: u64, hidden: u64) {
        if self.level == 0 || level < self.level {
            *self = Found { level, first: meaning, many: false, right: meaning == hidden };
        } else if level == self.level {
            self.many |= meaning != self.first;
            self.right |= meaning == hidden;
        }
    }

    fn wrong_single(&self) -> bool {
        self.level > 0 && !self.many && !self.right
    }
}

/// The answer after adding `new` items to those present.
fn extend(task: &ScoreTask, seen: &TaskItems, state: &State, new: &[u32], all: bool) -> Found {
    let mut found = Found { level: state.level, first: state.first, many: state.many, right: state.right };
    // Once a task is answered, only the classes of the answer can change.
    if !all && found.level != 0 {
        return found;
    }
    let t = task.target;
    let fresh: Vec<u32> = new.iter().copied().filter(|&i| !state.held[i as usize]).collect();
    for &x in &fresh {
        let item = &seen.items[x as usize];
        if item.sig == t {
            found.add(1, fingerprint(&item.meaning), task.hidden);
        }
    }
    if found.level == 1 {
        return found;
    }
    for conj in [true, false] {
        let fits = |i: u32| {
            let s = seen.items[i as usize].sig;
            if conj { s.covers(t) } else { t.covers(s) }
        };
        let added: Vec<u32> = fresh.iter().copied().filter(|&i| fits(i)).collect();
        if added.is_empty() {
            continue;
        }
        let present: Vec<u32> = state.present.iter().copied().filter(|&i| fits(i)).collect();
        for (at, &x) in added.iter().enumerate() {
            let a = &seen.items[x as usize];
            for &y in present.iter().chain(&added[at + 1..]) {
                let b = &seen.items[y as usize];
                let sig = if conj { a.sig.and(b.sig) } else { a.sig.or(b.sig) };
                if sig != t {
                    continue;
                }
                let operands = |i: &CostOne| {
                    if i.connective == Some(conj) { i.operands.clone() } else { vec![(i.hash, i.size)] }
                };
                let mut all_operands = operands(a);
                all_operands.extend(operands(b));
                all_operands.sort_unstable();
                all_operands.dedup();
                let size = 1 + all_operands.iter().map(|o| o.1).sum::<usize>();
                if all_operands.len() < 2 || all_operands.len() > task.max_operands || size > task.max_size {
                    continue;
                }
                let meaning = combine_meaning(conj, &a.meaning, &b.meaning);
                found.add(3, fingerprint(&meaning), task.hidden);
                if !all || (found.many && found.right) {
                    return found;
                }
            }
        }
    }
    found
}

/// How many of the tasks each member takes part in an answer of: of the programs the step would
/// return, those a member's calls are, or are an operand of.
pub fn usage(evidence: &Evidence, members: &[usize]) -> Vec<u64> {
    let mut counts = vec![0u64; members.len()];
    for (task, seen) in evidence.tasks.iter().zip(&evidence.seen) {
        let Some(seen) = seen else { continue };
        let mut present: Vec<u32> = (0..seen.atoms as u32).collect();
        let mut held = vec![false; seen.items.len()];
        held[..seen.atoms].fill(true);
        for &m in members {
            for &id in &seen.calls[m] {
                if !std::mem::replace(&mut held[id as usize], true) {
                    present.push(id);
                }
            }
        }
        let t = task.target;
        let mut used = vec![false; seen.items.len()];
        let mut direct = false;
        for &x in &present {
            if seen.items[x as usize].sig == t {
                used[x as usize] = true;
                direct = true;
            }
        }
        if !direct {
            for conj in [true, false] {
                let fits: Vec<u32> = present
                    .iter()
                    .copied()
                    .filter(|&i| {
                        let s = seen.items[i as usize].sig;
                        if conj { s.covers(t) } else { t.covers(s) }
                    })
                    .collect();
                for (at, &x) in fits.iter().enumerate() {
                    for &y in &fits[at + 1..] {
                        if pair(task, &seen.items[x as usize], &seen.items[y as usize], conj).is_some() {
                            used[x as usize] = true;
                            used[y as usize] = true;
                        }
                    }
                }
            }
        }
        for (at, &m) in members.iter().enumerate() {
            counts[at] += u64::from(seen.calls[m].iter().any(|&id| used[id as usize]));
        }
    }
    counts
}

/// Whether the program combining two items is admissible and has the target's signature.
fn pair(task: &ScoreTask, a: &CostOne, b: &CostOne, conj: bool) -> Option<()> {
    let sig = if conj { a.sig.and(b.sig) } else { a.sig.or(b.sig) };
    if sig != task.target {
        return None;
    }
    let operands =
        |i: &CostOne| if i.connective == Some(conj) { i.operands.clone() } else { vec![(i.hash, i.size)] };
    let mut all = operands(a);
    all.extend(operands(b));
    all.sort_unstable();
    all.dedup();
    let size = 1 + all.iter().map(|o| o.1).sum::<usize>();
    (all.len() >= 2 && all.len() <= task.max_operands && size <= task.max_size).then_some(())
}

/// A library's effect on the scoring tasks, grown one definition at a time.
pub struct Effect<'e, 'a> {
    evidence: &'e Evidence<'a>,
    cost: Cost,
    states: Vec<State>,
}

#[derive(Debug, Clone, Copy, Default)]
pub struct Change {
    /// Predicted mean log time ratio against no library, over all scoring tasks.
    pub log_ratio: f64,
    pub new_hits: usize,
    pub new_wrong: usize,
}

impl<'e, 'a> Effect<'e, 'a> {
    pub fn new(evidence: &'e Evidence<'a>, cost: Cost) -> Self {
        let states = evidence
            .seen
            .iter()
            .map(|s| {
                s.as_ref().map_or_else(State::default, |s| {
                    let mut held = vec![false; s.items.len()];
                    held[..s.atoms].fill(true);
                    State { present: (0..s.atoms as u32).collect(), held, ..State::default() }
                })
            })
            .collect();
        Effect { evidence, cost, states }
    }

    fn task_log_ratio(&self, i: usize, level: u8, ops: f64, calls: f64, empty: bool) -> f64 {
        let t = &self.evidence.tasks[i];
        if !t.invoked || empty {
            return 0.0;
        }
        let missed = if level == 0 { t.full_us } else { 0.0 };
        ((t.first_us + self.cost.step(ops, calls) + missed) / t.full_us).ln()
    }

    /// The effect with candidate `c` added. `all` also follows the answer classes of tasks already
    /// answered, which the wrong-answer count needs.
    pub fn trial(&self, c: usize, all: bool) -> Change {
        let mut out = Change::default();
        for (i, task) in self.evidence.tasks.iter().enumerate() {
            let Some(seen) = &self.evidence.seen[i] else { continue };
            let state = &self.states[i];
            let found = extend(task, seen, state, &seen.calls[c], all);
            let ops = state.ops + f64::from(seen.ops[c]);
            let calls = state.calls + seen.calls[c].iter().filter(|&&id| !state.held[id as usize]).count() as f64;
            out.log_ratio += self.evidence.weight[i] * self.task_log_ratio(i, found.level, ops, calls, false);
            out.new_hits += usize::from(state.level == 0 && found.level != 0);
            let before = Found { level: state.level, first: state.first, many: state.many, right: state.right };
            out.new_wrong += usize::from(found.wrong_single() && !before.wrong_single() && !task.free_wrong);
        }
        out
    }

    pub fn add(&mut self, c: usize) {
        for (i, task) in self.evidence.tasks.iter().enumerate() {
            let Some(seen) = &self.evidence.seen[i] else { continue };
            let found = extend(task, seen, &self.states[i], &seen.calls[c], true);
            let state = &mut self.states[i];
            state.level = found.level;
            state.first = found.first;
            state.many = found.many;
            state.right = found.right;
            state.ops += f64::from(seen.ops[c]);
            for &id in &seen.calls[c] {
                if !state.held[id as usize] {
                    state.held[id as usize] = true;
                    state.present.push(id);
                    state.calls += 1.0;
                }
            }
        }
    }

    /// Predicted mean log ratio, the tasks the step answers, and how many of those answers are a
    /// single program other than the hidden one.
    pub fn summary(&self, empty: bool) -> (f64, usize, usize) {
        let mut log_ratio = 0.0;
        let (mut hits, mut wrong) = (0, 0);
        for (i, s) in self.states.iter().enumerate() {
            log_ratio += self.evidence.weight[i] * self.task_log_ratio(i, s.level, s.ops, s.calls, empty);
            hits += usize::from(s.level != 0);
            wrong += usize::from(s.level != 0 && !s.many && !s.right);
        }
        (log_ratio, hits, wrong)
    }

    /// Per task: the level at which the step answers (0 for none) and the distinct calls it places.
    pub fn steps(&self) -> Vec<(u8, u64)> {
        self.states.iter().map(|s| (s.level, s.calls as u64)).collect()
    }
}

/// What a selection rule scores a library by.
#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Aim {
    /// Predicted time alone.
    Time,
    /// Predicted time, refusing any step that adds a single wrong answer.
    SafeTime,
    /// Prequential bits plus this many bits for each nat of predicted log ratio over the tasks.
    Joint(f64),
    /// Prequential bits plus this many bits for each call a definition admits on a history task.
    Fanout(f64),
}

pub struct Chosen {
    pub members: Vec<usize>,
    pub scored: u64,
    pub micros: f64,
}

/// Greedy selection from `held`. Every open candidate is scored at every step; ties go to the
/// smaller identifier. The step's fixed cost is paid once however many definitions there are, so a
/// rule that reads time grows the library as if the step ran, and only then keeps it or, holding
/// nothing, returns the empty library if that scores no worse. `fanout[c]` is the mean number of calls candidate `c` admits on history
/// tasks, and is read only by `Aim::Fanout`.
pub fn choose(
    corpus: &Corpus,
    held: &[Def],
    aim: Aim,
    evidence: &Evidence,
    cost: Cost,
    fanout: &[f64],
    threads: usize,
) -> Chosen {
    let started = Instant::now();
    let n = evidence.tasks.len() as f64;
    let mut effect = Effect::new(evidence, cost);
    let mut members: Vec<usize> = held.iter().map(|d| corpus.index_of(&d.id)).collect();
    for &m in &members {
        effect.add(m);
    }
    let value = |members: &[usize], log_ratio: f64| match aim {
        Aim::Time | Aim::SafeTime => log_ratio,
        Aim::Joint(lambda) => corpus.score(members, Code::Prequential).bits + lambda * n * log_ratio,
        Aim::Fanout(lambda) => {
            corpus.score(members, Code::Prequential).bits + lambda * members.iter().map(|&m| fanout[m]).sum::<f64>()
        }
    };
    let timed = !matches!(aim, Aim::Fanout(_));
    let mut best = value(&members, effect.summary(!timed && members.is_empty()).0);
    let mut scored = 0;
    loop {
        let open: Vec<usize> = (0..corpus.pool.len()).filter(|c| !members.contains(c)).collect();
        if open.is_empty() {
            break;
        }
        scored += open.len() as u64;
        let step = std::thread::scope(|scope| {
            let workers: Vec<_> = (0..threads)
                .map(|w| {
                    let (members, open, effect, value) = (&members, &open, &effect, &value);
                    scope.spawn(move || {
                        let mut trial = members.clone();
                        let mut best: Option<(f64, usize)> = None;
                        // Interleaved, because candidates differ widely in cost.
                        for &c in open.iter().skip(w).step_by(threads) {
                            let change = match aim {
                                Aim::Fanout(_) => Change::default(),
                                _ => effect.trial(c, aim == Aim::SafeTime),
                            };
                            let allowed = match aim {
                                Aim::Time => change.new_hits >= MIN_SUPPORT,
                                Aim::SafeTime => change.new_hits >= MIN_SUPPORT && change.new_wrong == 0,
                                _ => true,
                            };
                            if !allowed {
                                continue;
                            }
                            trial.push(c);
                            let v = value(&trial, change.log_ratio);
                            trial.pop();
                            if best.is_none_or(|b| v.total_cmp(&b.0).then(c.cmp(&b.1)).is_lt()) {
                                best = Some((v, c));
                            }
                        }
                        best
                    })
                })
                .collect();
            workers
                .into_iter()
                .filter_map(|w| w.join().expect("scorer"))
                .min_by(|a, b| a.0.total_cmp(&b.0).then(a.1.cmp(&b.1)))
        });
        let Some((v, c)) = step else { break };
        if v >= best - 1e-9 {
            break;
        }
        best = v;
        members.push(c);
        effect.add(c);
    }
    if timed && held.is_empty() && best >= value(&[], 0.0) - 1e-9 {
        members.clear();
    }
    Chosen { members, scored, micros: started.elapsed().as_secs_f64() * 1e6 }
}

/// Mean calls each candidate admits over the given tasks.
pub fn fanout(corpus: &Corpus, tasks: &[Loaded], threads: usize) -> Vec<f64> {
    let pool: Vec<Library> = (0..corpus.pool.len()).map(|i| corpus.library(&[i])).collect();
    let totals: Vec<Vec<u64>> = std::thread::scope(|scope| {
        let workers: Vec<_> = tasks
            .chunks(tasks.len().div_ceil(threads).max(1))
            .map(|chunk| {
                let pool = &pool;
                scope.spawn(move || {
                    let mut sum = vec![0u64; pool.len()];
                    for loaded in chunk {
                        let pb = problem(&loaded.task);
                        for (at, one) in pool.iter().enumerate() {
                            let (items, atoms, _) = cost_one(&pb, one);
                            sum[at] += (items.len() - atoms) as u64;
                        }
                    }
                    sum
                })
            })
            .collect();
        workers.into_iter().map(|w| w.join().expect("fanout")).collect()
    });
    (0..pool.len()).map(|c| totals.iter().map(|t| t[c]).sum::<u64>() as f64 / tasks.len() as f64).collect()
}
