#![forbid(unsafe_code)]
//! Development harness: registries and evidence worlds (the only place evidence is admitted),
//! histories, transfer tasks, the reference certificate and the bridge to the reference crate.

use std::collections::{BTreeMap, BTreeSet};

use grimoire_abstraction::def::{Def, Library, signature_digests};
use grimoire_abstraction::equiv::{Domains, splitmix};
use grimoire_abstraction::node::{Node, T, program};
use grimoire_abstraction::search::{View, status_of};
use grimoire_abstraction::universe::Universe;
use grimoire_abstraction_ref as reference;
use grimoire_k0::algebra::Status;
use grimoire_k0::registry::{Member, Registry};
use grimoire_k0::signature::Signature;
use grimoire_k0::store::{AdmitRequest, Store, TrustedHarness};
use grimoire_k0::types::Type;

pub const CTX: &str = "history";
pub const DOMAIN: &str = "D";

/// Predicate pool: name and arity.
pub const PREDICATES: [(&str, usize); 5] = [("P", 1), ("Q", 2), ("R", 2), ("U", 2), ("V", 1)];

pub fn roles(arity: usize) -> Vec<(String, Type)> {
    ["x", "y"][..arity].iter().map(|r| (r.to_string(), Type::Entity)).collect()
}

pub struct Env {
    pub registry: Registry,
    pub generation: u64,
    pub store: Store,
    pub signatures: BTreeMap<String, String>,
    pub domains: Domains,
}

/// One registry generation declaring `entities`, the whole predicate pool and, in every context, a
/// complete domain `D` over `members`.
pub fn environment(entities: &[String], members: &[String], contexts: &[String]) -> Env {
    let mut registry = Registry::new();
    // Placeholders used only by the reference to canonicalize templates.
    for e in entities.iter().cloned().chain((0..8).map(|i| format!("__p{i}"))) {
        registry.declare_entity(&e).expect("entity");
    }
    for (p, arity) in PREDICATES {
        registry
            .declare_predicate(Signature::new(p, "1", roles(arity)).expect("signature"))
            .expect("predicate");
    }
    for c in contexts {
        let m = members.iter().map(|e| Member::Entity(e.clone())).collect();
        registry.declare_domain(c, DOMAIN, Type::Entity, true, m).expect("domain");
    }
    let generation = registry.publish().expect("publish");
    let signatures = signature_digests(registry.snapshot(generation).expect("snapshot"));
    let mut sorted = members.to_vec();
    sorted.sort();
    Env {
        registry,
        generation,
        store: Store::default(),
        signatures,
        domains: Domains::from([(DOMAIN.to_string(), sorted)]),
    }
}

impl Env {
    pub fn parse(&self, src: &str) -> Node {
        program(src, self.registry.snapshot(self.generation).expect("snapshot"), CTX).expect("valid program")
    }

    pub fn canonicalize(&self, n: &Node) -> Node {
        self.parse(&n.source())
    }
}

pub fn atom(pred: &str, args: &[&str]) -> Node {
    Node::Rel {
        pred: format!("{pred}@1"),
        args: roles(args.len())
            .into_iter()
            .map(|r| r.0)
            .zip(args.iter().map(|a| match a.strip_prefix('#') {
                Some(i) => T::Var(i.parse().expect("index"), Type::Entity),
                None => match a.strip_prefix('?') {
                    Some(i) => T::Param(i.parse().expect("index"), Type::Entity),
                    None => T::Ref(a.to_string()),
                },
            }))
            .collect(),
    }
}

pub fn not(n: Node) -> Node {
    Node::Not(Box::new(n))
}
pub fn and(v: Vec<Node>) -> Node {
    Node::And(v).normalize().0
}
pub fn or(v: Vec<Node>) -> Node {
    Node::Or(v).normalize().0
}
pub fn exists(body: Node) -> Node {
    Node::Quant { forall: false, domain: DOMAIN.into(), var_ty: Type::Entity, body: Box::new(body) }
}

pub struct Rng(pub u64);

impl Rng {
    pub fn below(&mut self, n: usize) -> usize {
        (splitmix(&mut self.0) % n as u64) as usize
    }
    pub fn pick(&mut self, v: &[String]) -> String {
        v[self.below(v.len())].clone()
    }
    pub fn distinct(&mut self, v: &[String], k: usize) -> Vec<String> {
        let mut pool = v.to_vec();
        (0..k).map(|_| pool.remove(self.below(pool.len()))).collect()
    }
}

/// The four hidden two-parameter templates behind the W1 history. `hub` never varies.
pub fn hidden_template(family: usize, x: &str, y: &str, hub: &str) -> Node {
    match family {
        0 => and(vec![atom("R", &[x, y]), atom("Q", &[y, x])]),
        1 => and(vec![atom("R", &[x, y]), not(atom("Q", &[x, y]))]),
        2 => or(vec![atom("Q", &[x, hub]), atom("R", &[y, x])]),
        _ => and(vec![atom("P", &[x]), atom("R", &[x, y])]),
    }
}

pub fn history_entities() -> Vec<String> {
    ["a", "b", "c", "d", "hub"].iter().map(|s| s.to_string()).collect()
}

/// W1: `per_family` instances of each template. Every second instance of families 0 and 3 carries one
/// extra atom, so definitions must be found inside flattened conjunctions.
pub fn history_w1(seed: u64, per_family: usize) -> Vec<Node> {
    let mut rng = Rng(seed);
    let names: Vec<String> = history_entities()[..4].to_vec();
    let mut out: Vec<Node> = Vec::new();
    for family in 0..4 {
        let mut made = 0;
        while made < per_family {
            let xy = rng.distinct(&names, 2);
            let mut p = hidden_template(family, &xy[0], &xy[1], "hub");
            if made % 2 == 1 && (family == 0 || family == 3) {
                let extra = match rng.below(2) {
                    0 => atom("P", &[&rng.pick(&names)]),
                    _ => atom("Q", &[&rng.pick(&names), &rng.pick(&names)]),
                };
                p = and(vec![p, extra]);
            }
            if p.cost() <= 4 && !out.contains(&p) {
                out.push(p);
                made += 1;
            }
        }
    }
    out
}

pub fn universe_over(preds: &[&str], entities: &[String], max_size: usize) -> Universe {
    Universe {
        preds: preds
            .iter()
            .map(|p| {
                let arity = PREDICATES.iter().find(|x| x.0 == *p).expect("pool predicate").1;
                (format!("{p}@1"), roles(arity))
            })
            .collect(),
        terms: entities.iter().map(|e| T::Ref(e.clone())).collect(),
        negation: true,
        and: true,
        or: true,
        domains: vec![],
        max_quantifiers: 0,
        max_size,
        max_operands: 4,
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub enum Class {
    Beneficial,
    Irrelevant,
    Harmful,
    Ambiguous,
}

impl Class {
    pub fn name(self) -> &'static str {
        match self {
            Class::Beneficial => "beneficial",
            Class::Irrelevant => "irrelevant",
            Class::Harmful => "harmful",
            Class::Ambiguous => "ambiguous",
        }
    }
}

pub struct Task {
    pub id: String,
    pub class: Class,
    pub kind: &'static str,
    pub env: Env,
    pub worlds: Vec<String>,
    pub observed: Vec<Status>,
    pub universe: Universe,
    /// Scoring only. Never passed to acquisition or recruitment.
    pub hidden: Node,
    pub fresh: Vec<String>,
}

impl Task {
    pub fn view(&self) -> View<'_> {
        View {
            registry: &self.env.registry,
            store: &self.env.store,
            generation: self.env.generation,
            worlds: &self.worlds,
            observed: &self.observed,
            universe: &self.universe,
            domains: &self.env.domains,
        }
    }

    /// Status bit sets over worlds for one ground atom.
    pub fn ground_status(&self, key: &str) -> (u64, u64) {
        let mut out = (0, 0);
        for (w, name) in self.worlds.iter().enumerate() {
            if let Some(c) = self.env.store.context(name) {
                let s = c.status(key, c.evidence_generation());
                out.0 |= u64::from(s.pos) << w;
                out.1 |= u64::from(s.neg) << w;
            }
        }
        out
    }
}

/// Ground atom texts of a universe.
pub fn ground_atoms(u: &Universe) -> Vec<String> {
    u.atoms(0).iter().map(Node::encode).collect()
}

/// Admits evidence for `values[atom][world]`.
pub fn admit_worlds(env: &mut Env, worlds: &[String], atoms: &[String], values: &BTreeMap<String, Vec<(bool, bool)>>) {
    let harness = TrustedHarness::acquire("gr04-harness");
    for (w, ctx) in worlds.iter().enumerate() {
        for (i, a) in atoms.iter().enumerate() {
            let (pos, neg) = values[a][w];
            for (on, positive) in [(pos, true), (neg, false)] {
                if on {
                    let receipt = format!("r{i}-{}", u8::from(positive));
                    env.store
                        .admit(
                            &harness,
                            &env.registry,
                            &AdmitRequest {
                                context: ctx,
                                receipt: &receipt,
                                positive,
                                atom: a,
                                generation: env.generation,
                                source: "owner:gr04-harness",
                            },
                        )
                        .expect("admission");
                }
            }
        }
    }
}

pub struct TaskSpec<'a> {
    pub id: String,
    pub class: Class,
    pub kind: &'static str,
    pub preds: &'a [&'a str],
    pub entities: Vec<String>,
    pub fresh: Vec<String>,
    pub hidden: Node,
    /// `(copy, original)` ground atoms forced to agree in every world.
    pub mimics: Vec<(Node, Node)>,
    pub quantifiers: usize,
    pub max_size: usize,
    pub worlds: usize,
    pub seed: u64,
}

pub fn build_task(spec: TaskSpec) -> Task {
    let worlds: Vec<String> = (0..spec.worlds).map(|w| format!("w{w}")).collect();
    let mut contexts = worlds.clone();
    contexts.push(CTX.to_string());
    let mut env = environment(&spec.entities, &spec.entities, &contexts);
    let mut universe = universe_over(spec.preds, &spec.entities, spec.max_size);
    if spec.quantifiers > 0 {
        universe.domains = vec![DOMAIN.to_string()];
        universe.max_quantifiers = spec.quantifiers;
    }
    let atoms = ground_atoms(&universe);
    let mut rng = Rng(spec.seed);
    let mut values: BTreeMap<String, Vec<(bool, bool)>> = atoms
        .iter()
        .map(|a| {
            let v = (0..spec.worlds)
                .map(|_| {
                    let k = rng.below(10);
                    (matches!(k, 0..=3 | 8), matches!(k, 4..=7 | 8))
                })
                .collect();
            (a.clone(), v)
        })
        .collect();
    for (copy, original) in &spec.mimics {
        let v = values[&original.encode()].clone();
        values.insert(copy.encode(), v);
    }
    admit_worlds(&mut env, &worlds, &atoms, &values);
    let hidden = env.canonicalize(&spec.hidden);
    let mut task = Task {
        id: spec.id,
        class: spec.class,
        kind: spec.kind,
        env,
        worlds,
        observed: vec![],
        universe,
        hidden,
        fresh: spec.fresh,
    };
    let source = task.hidden.source();
    task.observed = (0..task.worlds.len())
        .map(|w| status_of(&task.view(), w, &source).expect("hidden program is valid").0)
        .collect();
    task
}

/// Fresh entity names for task `n`; none occurs in any history.
pub fn fresh_entities(n: usize) -> Vec<String> {
    ["m", "n", "o"].iter().map(|s| format!("t{n}{s}")).collect()
}

/// W4: `per_class` tasks of each class.
pub fn tasks_w4(seed: u64, per_class: usize, worlds: usize, max_size: usize) -> Vec<Task> {
    let mut rng = Rng(seed);
    let mut out = Vec::new();
    let mut n = 0;
    for class in [Class::Beneficial, Class::Irrelevant, Class::Harmful, Class::Ambiguous] {
        for i in 0..per_class {
            n += 1;
            let fresh = fresh_entities(n);
            let mut entities = fresh.clone();
            entities.push("hub".into());
            let xy = rng.distinct(&fresh, 2);
            let (x, y) = (xy[0].clone(), xy[1].clone());
            let z = rng.pick(&fresh);
            let family = i % 4;
            let spec = |kind: &'static str, preds: &'static [&'static str], hidden: Node, mimics| {
                TaskSpec {
                    id: format!("{}-{i:02}", class.name()),
                    class,
                    kind,
                    preds,
                    entities: entities.clone(),
                    fresh: fresh.clone(),
                    hidden,
                    mimics,
                    quantifiers: 0,
                    max_size,
                    worlds,
                    seed: seed ^ (n as u64).wrapping_mul(0x9E37_79B9),
                }
            };
            const HISTORY: &[&str] = &["P", "Q", "R"];
            const DISJOINT: &[&str] = &["U", "V", "R"];
            const SHARED: &[&str] = &["U", "Q", "R"];
            let t = match class {
                Class::Beneficial => {
                    let mut hidden = hidden_template(family, &x, &y, "hub");
                    let wrapped = i % 8 >= 4 && (family == 0 || family == 3);
                    if wrapped {
                        hidden = and(vec![hidden, atom("P", &[&z])]);
                        if hidden.cost() > 4 {
                            hidden = hidden_template(family, &x, &y, "hub");
                        }
                    }
                    spec(if wrapped { "wrapped" } else { "instance" }, HISTORY, hidden, vec![])
                }
                Class::Irrelevant => {
                    let hidden = match i % 3 {
                        0 => or(vec![atom("U", &[&x, &y]), atom("U", &[&y, &z])]),
                        1 => and(vec![atom("U", &[&x, &y]), not(atom("U", &[&y, &x]))]),
                        _ => and(vec![atom("U", &[&x, &y]), atom("U", &[&z, &z]), atom("U", &[&y, &y])]),
                    };
                    if i % 2 == 0 {
                        spec("inapplicable-vocabulary", DISJOINT, hidden, vec![])
                    } else {
                        spec("applicable-vocabulary", SHARED, hidden, vec![])
                    }
                }
                Class::Harmful => match i % 3 {
                    // One polarity or connective away from a history template.
                    0 => {
                        let hidden = match family {
                            0 => and(vec![atom("R", &[&x, &y]), not(atom("Q", &[&y, &x]))]),
                            1 => or(vec![atom("R", &[&x, &y]), not(atom("Q", &[&x, &y]))]),
                            2 => and(vec![atom("Q", &[&x, "hub"]), atom("R", &[&y, &x])]),
                            _ => or(vec![atom("P", &[&x]), atom("R", &[&x, &y])]),
                        };
                        spec("near-miss", HISTORY, hidden, vec![])
                    }
                    // A three-atom target unrelated to every template.
                    1 => {
                        let hidden =
                            and(vec![atom("R", &[&x, &x]), atom("Q", &[&y, &y]), atom("P", &[&z])]);
                        spec("cost-level-competitor", HISTORY, hidden, vec![])
                    }
                    // A template instance made observationally identical to an unrelated target.
                    _ => {
                        let hidden = and(vec![atom("R", &[&x, &y]), atom("Q", &[&x, &x])]);
                        let mimics = vec![(atom("Q", &[&y, &x]), atom("Q", &[&x, &x]))];
                        spec("observational-mimic", HISTORY, hidden, mimics)
                    }
                },
                Class::Ambiguous => {
                    // Shared and independent positions cannot be told apart by any supplied world.
                    let hidden = and(vec![atom("R", &[&x, &x]), atom("P", &[&x])]);
                    let mimics = vec![(atom("R", &[&x, &y]), atom("R", &[&x, &x]))];
                    spec("sharing-pattern", HISTORY, hidden, mimics)
                }
            };
            out.push(build_task(t));
        }
    }
    out
}

/// Independent certificate over the whole universe, by the reference.
pub struct Certificate {
    pub consistent: u64,
    pub universe: u64,
    /// Every consistent program is equivalent to the hidden one.
    pub identified: bool,
    pub sampled: bool,
    /// Inline size of the smallest consistent program.
    pub smallest: usize,
}

pub fn reference_spec(u: &Universe, members: &[String]) -> reference::Spec {
    let depth = if u.domains.is_empty() { 0 } else { u.max_quantifiers };
    reference::Spec {
        atoms: (0..=depth).map(|d| u.atoms(d).iter().map(Node::encode).collect()).collect(),
        negation: u.negation,
        and: u.and,
        or: u.or,
        domain: u.domains.first().cloned(),
        members: members.to_vec(),
        max_size: u.max_size,
        max_operands: u.max_operands,
    }
}

pub fn certify(task: &Task) -> Certificate {
    let members = task.env.domains[DOMAIN].clone();
    let spec = reference_spec(&task.universe, &members);
    let items = reference::enumerate(&spec, &|a| task.ground_status(a));
    let mut want = (0u64, 0u64);
    for (w, s) in task.observed.iter().enumerate() {
        want.0 |= u64::from(s.pos) << w;
        want.1 |= u64::from(s.neg) << w;
    }
    let hidden = task.hidden.encode();
    let consistent: Vec<&reference::Item> =
        items[0].iter().filter(|i| i.status[0] == want).collect();
    let mut identified = true;
    let mut sampled = false;
    for c in &consistent {
        let (same, s) = reference::equivalent(&c.text, &hidden, &members);
        sampled |= s;
        if !same {
            identified = false;
            break;
        }
    }
    Certificate {
        consistent: consistent.len() as u64,
        universe: items[0].len() as u64,
        identified,
        sampled,
        smallest: consistent.iter().map(|i| i.size).min().unwrap_or(0),
    }
}

/// A learner template as reference source: `?i` parameters and `$w` binder names.
pub fn template_source(n: &Node) -> String {
    let mut s = n.map_terms(0, &mut |_, t| t.clone()).source();
    // Programs name binders `$v`; templates must not collide with argument variables.
    s = s.replace("$v", "$w");
    for i in 0..8 {
        s = s.replace(&format!("(param {i} entity)"), &format!("?{i}"));
    }
    s
}

pub fn templates(defs: &[Def]) -> Vec<reference::Template> {
    defs.iter()
        .map(|d| reference::Template { id: d.id.clone(), arity: d.params.len(), source: template_source(&d.body) })
        .collect()
}

pub fn entities_of(programs: &[Node]) -> Vec<String> {
    let mut out = BTreeSet::new();
    for p in programs {
        p.visit_terms(0, &mut |_, t| {
            if let T::Ref(e) = t {
                out.insert(e.clone());
            }
        });
    }
    out.into_iter().collect()
}

pub fn library_ids(l: &Library) -> Vec<String> {
    l.defs().iter().map(|d| d.id[..12].to_string()).collect()
}
