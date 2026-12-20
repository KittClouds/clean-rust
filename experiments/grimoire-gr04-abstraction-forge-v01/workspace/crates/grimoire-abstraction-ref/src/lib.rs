#![forbid(unsafe_code)]
//! Independent exact reference for GR-04. It does not use the learner crate. Its only shared code is
//! the frozen kernel, which is its normalizer and validator.
//!
//! Templates arrive as kernel source with `?0..?7` for parameters. Matching is by instantiation and
//! kernel canonicalization, not by structural matching. Parameters are entity typed.

use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};

use grimoire_k0::registry::Snapshot;
use grimoire_k0::validate::validate_closed;

/// A parsed canonical expression.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Sx {
    A(String),
    L(Vec<Sx>),
}

impl Sx {
    pub fn parse(s: &str) -> Sx {
        fn read(tokens: &[String], at: &mut usize) -> Sx {
            let t = &tokens[*at];
            *at += 1;
            if t != "(" {
                return Sx::A(t.clone());
            }
            let mut items = Vec::new();
            while tokens[*at] != ")" {
                items.push(read(tokens, at));
            }
            *at += 1;
            Sx::L(items)
        }
        let spaced = s.replace('(', " ( ").replace(')', " ) ");
        let tokens: Vec<String> = spaced.split_whitespace().map(str::to_string).collect();
        read(&tokens, &mut 0)
    }

    pub fn text(&self) -> String {
        match self {
            Sx::A(a) => a.clone(),
            Sx::L(items) => format!("({})", items.iter().map(Sx::text).collect::<Vec<_>>().join(" ")),
        }
    }

    fn head(&self) -> &str {
        match self {
            Sx::A(a) => a,
            Sx::L(items) => match items.first() {
                Some(Sx::A(a)) => a,
                _ => "",
            },
        }
    }

    fn items(&self) -> &[Sx] {
        match self {
            Sx::A(_) => &[],
            Sx::L(items) => items,
        }
    }

    /// Proposition children.
    pub fn children(&self) -> &[Sx] {
        match self.head() {
            "not" | "and" | "or" => &self.items()[1..],
            // The body is last in both the source form (with a binder name) and the canonical form.
            "exists" | "forall" => &self.items()[self.items().len() - 1..],
            _ => &[],
        }
    }

    /// Term positions of an atom, left to right.
    fn atom_terms(&self) -> Vec<&Sx> {
        match self.head() {
            "rel" => self.items()[2..].iter().map(|b| &b.items()[1]).collect(),
            "type" => vec![&self.items()[1]],
            "equal" => self.items()[1..].iter().collect(),
            _ => Vec::new(),
        }
    }

    /// Inline component cost.
    pub fn cost(&self) -> usize {
        1 + self.children().iter().map(Sx::cost).sum::<usize>()
    }
}

#[derive(Debug, Clone)]
pub struct Template {
    pub id: String,
    pub arity: usize,
    /// Kernel source with `?i` parameters and binders named `$w0`, `$w1`, ...
    pub source: String,
}

/// The kernel context used for every canonicalization.
pub struct Kernel<'a> {
    pub snap: &'a Snapshot,
    pub ctx: &'a str,
    /// Domain used to close open expressions.
    pub domain: &'a str,
}

impl Kernel<'_> {
    /// Canonical form of source that may use `$v0..$v{depth-1}`, with those variables as indices.
    pub fn canonical(&self, source: &str, depth: usize) -> Option<String> {
        let mut wrapped = source.to_string();
        for d in (0..depth).rev() {
            wrapped = format!("(exists $v{d} {} {wrapped})", self.domain);
        }
        let cp = validate_closed(&wrapped, self.snap, self.ctx).ok()?;
        let mut s = cp.canonical();
        for _ in 0..depth {
            s = s.strip_prefix(&format!("(exists {} ", self.domain))?.strip_suffix(')')?;
        }
        Some(s.to_string())
    }

    /// Canonical expansion of a template; `None` when rejected or when an operand is lost.
    pub fn instantiate(&self, t: &Template, args: &[String], depth: usize) -> Option<String> {
        let mut s = t.source.clone();
        for (i, a) in args.iter().enumerate() {
            s = s.replace(&format!("?{i}"), a);
        }
        let out = self.canonical(&s, depth)?;
        let written = operand_total(&Sx::parse(&flatten(&Sx::parse(&s)).text()));
        (operand_total(&Sx::parse(&out)) == written).then_some(out)
    }
}

/// Same-operator children folded into their parent, without sorting or deduplication.
fn flatten(x: &Sx) -> Sx {
    match x {
        Sx::A(_) => x.clone(),
        Sx::L(items) => {
            let mut out: Vec<Sx> = Vec::new();
            for (i, c) in items.iter().enumerate() {
                let c = flatten(c);
                if i > 0 && matches!(x.head(), "and" | "or") && c.head() == x.head() {
                    out.extend(c.items()[1..].iter().cloned());
                } else {
                    out.push(c);
                }
            }
            Sx::L(out)
        }
    }
}

fn operand_total(x: &Sx) -> usize {
    x.cost()
}

/// Every argument tuple over the given argument texts.
pub fn tuples(arity: usize, choices: &[String]) -> Vec<Vec<String>> {
    let mut out = vec![Vec::new()];
    for _ in 0..arity {
        out = out
            .into_iter()
            .flat_map(|p| {
                choices.iter().map(move |c| {
                    let mut q = p.clone();
                    q.push(c.clone());
                    q
                })
            })
            .collect();
    }
    out
}

fn arguments(entities: &[String], depth: usize) -> Vec<String> {
    entities
        .iter()
        .map(|e| format!("(ref {e})"))
        .chain((0..depth).map(|d| format!("$v{d}")))
        .collect()
}

/// Canonical text to the argument shapes `(entity arguments, variable arguments)` that denote it.
pub type Expansions = HashMap<String, BTreeSet<(u64, u64)>>;

/// What an application of each template can denote at a binder depth.
pub fn call_expansions(k: &Kernel, defs: &[Template], entities: &[String], depth: usize) -> Vec<Expansions> {
    let choices = arguments(entities, depth);
    defs.iter()
        .map(|d| {
            let mut out = Expansions::new();
            for a in tuples(d.arity, &choices) {
                if let Some(c) = k.instantiate(d, &a, depth) {
                    let vars = a.iter().filter(|x| x.starts_with('$')).count() as u64;
                    out.entry(c).or_default().insert((a.len() as u64 - vars, vars));
                }
            }
            out
        })
        .collect()
}

/// Description-code table widths (A1 section 6), recomputed independently.
#[derive(Debug, Clone, Copy)]
pub struct Widths {
    pub preds: usize,
    pub concepts: usize,
    pub domains: usize,
    pub entities: usize,
    pub literals: usize,
}

fn width(n: usize) -> u64 {
    let mut w = 0;
    while (1usize << w) < n {
        w += 1;
    }
    w
}

fn gamma_len(n: u64) -> u64 {
    let mut floor = 0;
    while n >> (floor + 1) > 0 {
        floor += 1;
    }
    2 * floor + 1
}

#[derive(Clone, Copy)]
pub enum Model {
    Components,
    Bits(Widths),
}

impl Model {
    fn term(&self, t: &Sx, depth: usize, arity: usize) -> u64 {
        let Model::Bits(w) = self else { return 0 };
        2 + match t.head() {
            "ref" => width(w.entities),
            "value" => width(w.literals),
            "var" => width(depth),
            _ => width(arity),
        }
    }

    /// Cost of a node without its proposition children.
    fn own(&self, x: &Sx, depth: usize, arity: usize) -> u64 {
        let Model::Bits(w) = self else { return 1 };
        let terms: u64 = x.atom_terms().iter().map(|t| self.term(t, depth, arity)).sum();
        4 + match x.head() {
            "rel" => width(w.preds) + terms,
            "type" => width(w.concepts) + terms,
            "equal" => terms,
            "and" | "or" => gamma_len(x.children().len() as u64 - 1),
            "exists" | "forall" => width(w.domains),
            _ => 0,
        }
    }

    fn call(&self, args_cost: u64, library: usize) -> u64 {
        match self {
            Model::Components => 1,
            Model::Bits(_) => 4 + width(library) + args_cost,
        }
    }

    fn header(&self, k: usize) -> u64 {
        match self {
            Model::Components => 1,
            Model::Bits(_) => 4 + gamma_len(k as u64 - 1),
        }
    }
}

/// Bits of a template body, with parameters written as `?i`.
fn template_body_bits(x: &Sx, m: &Model, depth: usize, arity: usize) -> u64 {
    let inner = depth + usize::from(matches!(x.head(), "exists" | "forall"));
    m.own(x, depth, arity) + x.children().iter().map(|c| template_body_bits(c, m, inner, arity)).sum::<u64>()
}

/// Bits of one definition: arity, parameter types, body. The body is the least-general canonical
/// text with parameters as `(ref ?i)` placeholders resolved to parameter terms.
pub fn definition_bits(canonical_with_params: &str, arity: usize, w: Widths) -> u64 {
    fn params_as_terms(x: &Sx) -> Sx {
        match x {
            Sx::L(items) if items.len() == 2 && x.head() == "ref" => match &items[1] {
                Sx::A(a) if a.starts_with("__p") => Sx::L(vec![Sx::A("param".into())]),
                _ => x.clone(),
            },
            Sx::L(items) => Sx::L(items.iter().map(params_as_terms).collect()),
            a => a.clone(),
        }
    }
    let body = params_as_terms(&Sx::parse(canonical_with_params));
    gamma_len(arity as u64 + 1) + 3 * arity as u64 + template_body_bits(&body, &Model::Bits(w), 0, arity)
}

pub fn library_header_bits(size: usize) -> u64 {
    gamma_len(size as u64 + 1)
}

/// Least cost of a canonical expression when the listed templates may be applied: every whole-node
/// application and every cover of `and`/`or` operands, found by recursion on the first uncovered one.
pub struct Cheapest<'a> {
    pub model: Model,
    pub library_size: usize,
    pub expansions: &'a [Vec<Expansions>],
}

impl Cheapest<'_> {
    /// `expansions[depth]` must hold `call_expansions` for every depth reached.
    fn call(&self, x: &Sx, depth: usize) -> Option<u64> {
        let text = x.text();
        let mut best: Option<u64> = None;
        for set in &self.expansions[depth] {
            let Some(shapes) = set.get(&text) else { continue };
            for (refs, vars) in shapes {
                let args = match self.model {
                    Model::Components => 0,
                    Model::Bits(w) => refs * (2 + width(w.entities)) + vars * (2 + width(depth)),
                };
                let cost = self.model.call(args, self.library_size);
                best = Some(best.map_or(cost, |b| b.min(cost)));
            }
        }
        best
    }

    pub fn cost(&self, x: &Sx, depth: usize) -> u64 {
        let inner = depth + usize::from(matches!(x.head(), "exists" | "forall"));
        let parts: Vec<u64> = x.children().iter().map(|c| self.cost(c, inner)).collect();
        let mut best = self.model.own(x, depth, 0) + parts.iter().sum::<u64>();
        if let Some(c) = self.call(x, depth) {
            best = best.min(c);
        }
        if matches!(x.head(), "and" | "or") {
            let n = parts.len();
            let mut comps: Vec<(u32, u64)> = (0..n).map(|i| (1 << i, parts[i])).collect();
            for mask in 1u32..(1 << n) - 1 {
                if mask.count_ones() >= 2 {
                    let mut items = vec![x.items()[0].clone()];
                    items.extend((0..n).filter(|i| mask >> i & 1 == 1).map(|i| x.children()[i].clone()));
                    if let Some(c) = self.call(&Sx::L(items), depth) {
                        comps.push((mask, c));
                    }
                }
            }
            self.cover(&comps, 0, (1 << n) - 1, 0, 0, &mut best);
        }
        best
    }

    fn cover(&self, comps: &[(u32, u64)], covered: u32, full: u32, k: usize, spent: u64, best: &mut u64) {
        if covered == full {
            if k >= 2 {
                *best = (*best).min(spent + self.model.header(k));
            }
            return;
        }
        if spent >= *best {
            return;
        }
        let first = (!covered).trailing_zeros();
        for (m, c) in comps {
            if m >> first & 1 == 1 {
                self.cover(comps, covered | m, full, k + 1, spent + c, best);
            }
        }
    }
}

/// Subtrees and operand subsets of at least two, as `(canonical text, depth)`.
pub fn sites(programs: &[String]) -> Vec<(Sx, usize)> {
    fn walk(x: &Sx, depth: usize, seen: &mut HashSet<(String, usize)>, out: &mut Vec<(Sx, usize)>) {
        let mut push = |s: Sx| {
            if s.cost() >= 2 && seen.insert((s.text(), depth)) {
                out.push((s, depth));
            }
        };
        push(x.clone());
        if matches!(x.head(), "and" | "or") {
            let ops = x.children();
            for mask in 1u32..(1 << ops.len()) - 1 {
                if mask.count_ones() >= 2 {
                    let mut items = vec![x.items()[0].clone()];
                    items.extend((0..ops.len()).filter(|i| mask >> i & 1 == 1).map(|i| ops[i].clone()));
                    push(Sx::L(items));
                }
            }
        }
        let inner = depth + usize::from(matches!(x.head(), "exists" | "forall"));
        for c in x.children() {
            walk(c, inner, seen, out);
        }
    }
    let mut seen = HashSet::new();
    let mut out = Vec::new();
    for p in programs {
        walk(&Sx::parse(p), 0, &mut seen, &mut out);
    }
    out
}

/// Kernel source for a canonical tree at `depth` free variables; bound variables become `$w`.
fn source(x: &Sx, outer: usize, inner: usize, terms: &mut impl FnMut(&Sx) -> Option<String>) -> String {
    match x.head() {
        "exists" | "forall" => format!(
            "({} $w{inner} {} {})",
            x.head(),
            x.items()[1].text(),
            source(&x.items()[2], outer, inner + 1, terms)
        ),
        "var" => {
            let Sx::A(i) = &x.items()[1] else { unreachable!() };
            let i: usize = i.parse().expect("index");
            if i < inner {
                format!("$w{}", inner - 1 - i)
            } else if let Some(t) = terms(x) {
                t
            } else {
                format!("$v{}", outer - 1 - (i - inner))
            }
        }
        "ref" | "value" => terms(x).unwrap_or_else(|| x.text()),
        _ => match x {
            Sx::A(a) => a.clone(),
            Sx::L(items) => format!(
                "({})",
                items
                    .iter()
                    .map(|c| source(c, outer, inner, terms))
                    .collect::<Vec<_>>()
                    .join(" ")
            ),
        },
    }
}

/// Canonical form of a template over placeholder entities `__p0..`: the least kernel canonical text
/// over every renaming of its parameters.
pub fn canonical_template(k: &Kernel, t: &Template) -> Option<String> {
    let mut order: Vec<usize> = (0..t.arity).collect();
    let mut best: Option<String> = None;
    loop {
        let args: Vec<String> = order.iter().map(|i| format!("(ref __p{i})")).collect();
        let c = k.instantiate(t, &args, 0)?;
        if best.as_ref().is_none_or(|b| c < *b) {
            best = Some(c);
        }
        // Next permutation in lexicographic order.
        let Some(i) = (0..order.len().saturating_sub(1)).rev().find(|&i| order[i] < order[i + 1]) else {
            break;
        };
        let j = (i + 1..order.len()).rev().find(|&j| order[j] > order[i]).expect("greater");
        order.swap(i, j);
        order[i + 1..].reverse();
    }
    best
}

#[derive(Debug, Clone)]
pub struct Generalization {
    pub template: Template,
    pub canonical: String,
    /// Indices of the sites that are instances.
    pub matches: BTreeSet<usize>,
    pub least: bool,
}

/// Every generalization of every site: each constant kept or parameterized, outer variables always
/// parameterized, and parameters shared in every way that the site's own values allow.
pub fn generalizations(k: &Kernel, programs: &[String]) -> Vec<Generalization> {
    let sites = sites(programs);
    let mut all: BTreeMap<String, Template> = BTreeMap::new();
    for (x, depth) in &sites {
        // Occurrences of terms that refer outside the site, in reading order.
        let mut positions: Vec<(String, bool)> = Vec::new();
        source(x, *depth, 0, &mut |t| {
            let outer_var = t.head() == "var";
            positions.push((t.text(), outer_var));
            None
        });
        let mut group = vec![None::<usize>; positions.len()];
        assign(&positions, 0, &mut group, 0, &mut |group, arity| {
            if arity > 8 {
                return;
            }
            let mut at = 0;
            let src = source(x, *depth, 0, &mut |t| {
                let g = group[at];
                at += 1;
                match g {
                    Some(g) => Some(format!("?{g}")),
                    None => Some(t.text()),
                }
            });
            let t = Template { id: String::new(), arity, source: src };
            if let Some(c) = canonical_template(k, &t) {
                all.entry(c).or_insert(t);
            }
        });
    }
    let mut out: Vec<Generalization> = all
        .into_iter()
        .map(|(canonical, mut template)| {
            template.id = canonical.clone();
            let matches = (0..sites.len()).filter(|&i| is_instance(k, &template, &sites[i])).collect();
            Generalization { template, canonical, matches, least: true }
        })
        .collect();
    // Least general: no other template with the same matches is a strict instance of it.
    let instance = |general: &Generalization, special: &Generalization| {
        let x = Sx::parse(&special.canonical);
        is_instance(k, &general.template, &(x, 0))
    };
    let mut by_matches: HashMap<BTreeSet<usize>, Vec<usize>> = HashMap::new();
    for (i, g) in out.iter().enumerate() {
        by_matches.entry(g.matches.clone()).or_default().push(i);
    }
    for group in by_matches.values() {
        for &i in group {
            let beaten = group
                .iter()
                .any(|&j| i != j && instance(&out[i], &out[j]) && !instance(&out[j], &out[i]));
            out[i].least = !beaten;
        }
    }
    out
}

/// Predicate references in reading order, sorted. Instantiation cannot change them.
fn predicates(s: &str) -> Vec<String> {
    let mut out: Vec<String> = s
        .split_whitespace()
        .filter(|w| w.contains('@'))
        .map(str::to_string)
        .collect();
    out.sort();
    out
}

/// Whether the site is an instance of the template, with arguments drawn from the site's terms.
fn is_instance(k: &Kernel, t: &Template, site: &(Sx, usize)) -> bool {
    let (x, depth) = site;
    if predicates(&t.source) != predicates(&x.text()) {
        return false;
    }
    let target = x.text();
    let mut entities = BTreeSet::new();
    fn entity_names(x: &Sx, out: &mut BTreeSet<String>) {
        if x.head() == "ref" {
            out.insert(x.items()[1].text());
        } else {
            x.items().iter().for_each(|c| entity_names(c, out));
        }
    }
    entity_names(x, &mut entities);
    let entities: Vec<String> = entities.into_iter().collect();
    let choices = arguments(&entities, *depth);
    tuples(t.arity, &choices)
        .iter()
        .any(|a| k.instantiate(t, a, *depth).as_deref() == Some(target.as_str()))
}

fn assign(
    positions: &[(String, bool)],
    at: usize,
    group: &mut Vec<Option<usize>>,
    groups: usize,
    f: &mut impl FnMut(&[Option<usize>], usize),
) {
    if at == positions.len() {
        f(group, groups);
        return;
    }
    let (value, forced) = &positions[at];
    if !forced {
        group[at] = None;
        assign(positions, at + 1, group, groups, f);
    }
    for g in 0..groups {
        let first = group[..at].iter().position(|x| *x == Some(g)).expect("opened");
        if positions[first].0 == *value {
            group[at] = Some(g);
            assign(positions, at + 1, group, groups, f);
        }
    }
    group[at] = Some(groups);
    assign(positions, at + 1, group, groups + 1, f);
    group[at] = None;
}

/// Universe description for the exhaustive enumeration.
#[derive(Debug, Clone)]
pub struct Spec {
    /// `atoms[d]` are canonical atoms under `d` binders, including those that use no variable.
    pub atoms: Vec<Vec<String>>,
    pub negation: bool,
    pub and: bool,
    pub or: bool,
    pub domain: Option<String>,
    pub members: Vec<String>,
    pub max_size: usize,
    pub max_operands: usize,
}

#[derive(Debug, Clone)]
pub struct Item {
    pub text: String,
    pub size: usize,
    /// Operand indices for `and`/`or`; body index for a quantifier or negation.
    pub kids: Vec<usize>,
    pub head: u8,
    free: u32,
    /// Per variable assignment, `(positive, negative)` bit sets over worlds.
    pub status: Vec<(u64, u64)>,
}

pub const ATOM: u8 = 0;
pub const NOT: u8 = 1;
pub const AND: u8 = 2;
pub const OR: u8 = 3;
pub const EXISTS: u8 = 4;
pub const FORALL: u8 = 5;

/// Every universe program, `items[d]` under `d` binders, in order of inline size. `ground` gives the
/// status over all worlds of a ground canonical atom.
pub fn enumerate(spec: &Spec, ground: &dyn Fn(&str) -> (u64, u64)) -> Vec<Vec<Item>> {
    let depths = spec.atoms.len();
    let m = spec.members.len().max(1);
    let mut items: Vec<Vec<Item>> = vec![Vec::new(); depths];
    let mut seen: Vec<HashSet<String>> = vec![HashSet::new(); depths];
    for d in 0..depths {
        for a in &spec.atoms[d] {
            let parsed = Sx::parse(a);
            let free = parsed
                .atom_terms()
                .iter()
                .filter(|t| t.head() == "var")
                .fold(0u32, |f, t| f | 1 << t.items()[1].text().parse::<u32>().expect("index"));
            // Assignment index: variable with de Bruijn index i is base-m digit i.
            let status = (0..m.pow(d as u32))
                .map(|code| {
                    let mut text = a.clone();
                    for i in 0..d {
                        let member = &spec.members[code / m.pow(i as u32) % m];
                        text = text.replace(&format!("(var {i})"), &format!("(ref {member})"));
                    }
                    ground(&text)
                })
                .collect();
            if spec.max_size >= 1 && seen[d].insert(a.clone()) {
                items[d].push(Item { text: a.clone(), size: 1, kids: vec![], head: ATOM, free, status });
            }
        }
    }
    for size in 2..=spec.max_size {
        for d in (0..depths).rev() {
            let mut new = Vec::new();
            if size == 2 && spec.negation {
                for (i, a) in items[d].iter().enumerate().filter(|(_, a)| a.head == ATOM) {
                    new.push(Item {
                        text: format!("(not {})", a.text),
                        size,
                        kids: vec![i],
                        head: NOT,
                        free: a.free,
                        status: a.status.iter().map(|s| (s.1, s.0)).collect(),
                    });
                }
            }
            if let (Some(domain), true) = (&spec.domain, d + 1 < depths) {
                for (head, name) in [(EXISTS, "exists"), (FORALL, "forall")] {
                    for (i, b) in items[d + 1].iter().enumerate() {
                        if b.size + 1 != size || b.free & 1 == 0 {
                            continue;
                        }
                        let status = (0..m.pow(d as u32))
                            .map(|code| {
                                (0..m).map(|x| b.status[x + m * code]).fold(
                                    if head == EXISTS { (0, !0) } else { (!0, 0) },
                                    |a: (u64, u64), s| {
                                        if head == EXISTS {
                                            (a.0 | s.0, a.1 & s.1)
                                        } else {
                                            (a.0 & s.0, a.1 | s.1)
                                        }
                                    },
                                )
                            })
                            .collect();
                        new.push(Item {
                            text: format!("({name} {domain} {})", b.text),
                            size,
                            kids: vec![i],
                            head,
                            free: b.free >> 1,
                            status,
                        });
                    }
                }
            }
            for (head, name, on) in [(AND, "and", spec.and), (OR, "or", spec.or)] {
                if !on {
                    continue;
                }
                // Sets of distinct operands, none of the same connective, whose sizes sum to size-1.
                let pool: Vec<usize> = (0..items[d].len())
                    .filter(|&i| items[d][i].head != head && items[d][i].size + 1 < size)
                    .collect();
                let mut stack = Vec::new();
                subsets(&items[d], &pool, 0, size - 1, spec.max_operands, &mut stack, &mut |kids| {
                    let mut sorted = kids.to_vec();
                    sorted.sort_by(|a, b| items[d][*a].text.cmp(&items[d][*b].text));
                    let text = format!(
                        "({name} {})",
                        sorted.iter().map(|i| items[d][*i].text.as_str()).collect::<Vec<_>>().join(" ")
                    );
                    let mut status = vec![if head == AND { (!0u64, 0u64) } else { (0, !0) }; m.pow(d as u32)];
                    for &k in &sorted {
                        for (a, s) in status.iter_mut().zip(&items[d][k].status) {
                            *a = if head == AND { (a.0 & s.0, a.1 | s.1) } else { (a.0 | s.0, a.1 & s.1) };
                        }
                    }
                    let free = sorted.iter().fold(0, |f, k| f | items[d][*k].free);
                    new.push(Item { text, size, kids: sorted, head, free, status });
                });
            }
            for it in new {
                if seen[d].insert(it.text.clone()) {
                    items[d].push(it);
                }
            }
        }
    }
    items
}

fn subsets(
    items: &[Item],
    pool: &[usize],
    from: usize,
    left: usize,
    max: usize,
    stack: &mut Vec<usize>,
    f: &mut impl FnMut(&[usize]),
) {
    if left == 0 {
        if stack.len() >= 2 {
            f(stack);
        }
        return;
    }
    for i in from..pool.len() {
        let s = items[pool[i]].size;
        // The pool is in size order, so no later operand fits either.
        if s > left || stack.len() >= max {
            break;
        }
        stack.push(pool[i]);
        subsets(items, pool, i + 1, left - s, max, stack, f);
        stack.pop();
    }
}

/// Minimum component cost of every universe program under a library given by its call expansions
/// (`expanded[d]` is the set of texts an application can denote under `d` binders).
pub fn minimum_costs(items: &[Vec<Item>], expanded: &[HashSet<String>]) -> Vec<Vec<usize>> {
    let mut cost: Vec<Vec<usize>> = items.iter().map(|l| vec![0; l.len()]).collect();
    let max = items.iter().flatten().map(|i| i.size).max().unwrap_or(0);
    for size in 1..=max {
        for d in (0..items.len()).rev() {
            for (i, it) in items[d].iter().enumerate() {
                if it.size != size {
                    continue;
                }
                let below = if matches!(it.head, EXISTS | FORALL) { d + 1 } else { d };
                let mut best = 1 + it.kids.iter().map(|&k| cost[below][k]).sum::<usize>();
                if expanded[d].contains(&it.text) {
                    best = 1;
                }
                if matches!(it.head, AND | OR) && best > 3 && it.kids.len() <= 16 {
                    let n = it.kids.len();
                    let name = if it.head == AND { "and" } else { "or" };
                    let mut comps: Vec<(u32, usize)> = (0..n).map(|k| (1 << k, cost[d][it.kids[k]])).collect();
                    for mask in 1u32..(1 << n) - 1 {
                        if mask.count_ones() >= 2 {
                            let parts: Vec<&str> = (0..n)
                                .filter(|k| mask >> k & 1 == 1)
                                .map(|k| items[d][it.kids[k]].text.as_str())
                                .collect();
                            if expanded[d].contains(&format!("({name} {})", parts.join(" "))) {
                                comps.push((mask, 1));
                            }
                        }
                    }
                    if comps.len() > n {
                        small_cover(&comps, 0, (1 << n) - 1, 0, 0, &mut best);
                    }
                }
                cost[d][i] = best;
            }
        }
    }
    cost
}

fn small_cover(comps: &[(u32, usize)], covered: u32, full: u32, k: usize, spent: usize, best: &mut usize) {
    if covered == full {
        if k >= 2 {
            *best = (*best).min(spent + 1);
        }
        return;
    }
    if spent + 1 >= *best {
        return;
    }
    let first = (!covered).trailing_zeros();
    for (m, c) in comps {
        if m >> first & 1 == 1 {
            small_cover(comps, covered | m, full, k + 1, spent + c, best);
        }
    }
}

/// Exact or sampled equivalence of two canonical programs over ground atoms, written independently
/// of the learner: exhaustive assignment loop up to eight atoms, random assignments beyond.
pub fn equivalent(a: &str, b: &str, members: &[String]) -> (bool, bool) {
    fn value(x: &Sx, env: &mut Vec<String>, members: &[String], atom: &mut dyn FnMut(String) -> (bool, bool)) -> (bool, bool) {
        match x.head() {
            "not" => {
                let v = value(&x.items()[1], env, members, atom);
                (v.1, v.0)
            }
            "and" | "or" => {
                let conj = x.head() == "and";
                x.children().iter().fold((conj, !conj), |acc, c| {
                    let v = value(c, env, members, atom);
                    if conj {
                        (acc.0 && v.0, acc.1 || v.1)
                    } else {
                        (acc.0 || v.0, acc.1 && v.1)
                    }
                })
            }
            "exists" | "forall" => {
                let some = x.head() == "exists";
                let mut acc = (!some, some);
                for m in members {
                    env.push(m.clone());
                    let v = value(&x.items()[2], env, members, atom);
                    env.pop();
                    acc = if some { (acc.0 || v.0, acc.1 && v.1) } else { (acc.0 && v.0, acc.1 || v.1) };
                }
                acc
            }
            _ => {
                let mut text = x.text();
                for i in 0..env.len() {
                    text = text.replace(&format!("(var {i})"), &format!("(ref {})", env[env.len() - 1 - i]));
                }
                atom(text)
            }
        }
    }
    let (x, y) = (Sx::parse(a), Sx::parse(b));
    let mut names = BTreeSet::new();
    for p in [&x, &y] {
        value(p, &mut Vec::new(), members, &mut |t| {
            names.insert(t);
            (false, false)
        });
    }
    let names: Vec<String> = names.into_iter().collect();
    let sampled = names.len() > 8;
    let rounds: u64 = if sampled { 4096 } else { 1 << (2 * names.len()) };
    let mut state = 0x5245_4630_u64;
    let index: HashMap<&str, usize> = names.iter().enumerate().map(|(i, n)| (n.as_str(), i)).collect();
    for round in 0..rounds {
        let code: Vec<u64> = if sampled {
            (0..names.len())
                .map(|_| {
                    state = state.wrapping_mul(6_364_136_223_846_793_005).wrapping_add(1);
                    state >> 62
                })
                .collect()
        } else {
            (0..names.len()).map(|i| round >> (2 * i) & 3).collect()
        };
        let mut atom = |t: String| {
            let c = code[index[t.as_str()]];
            (c & 1 == 1, c & 2 == 2)
        };
        if value(&x, &mut Vec::new(), members, &mut atom) != value(&y, &mut Vec::new(), members, &mut atom) {
            return (false, false);
        }
    }
    (true, sampled)
}
