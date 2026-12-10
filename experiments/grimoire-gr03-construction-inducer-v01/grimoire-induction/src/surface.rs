//! Typed anti-unification over pre-grouped demonstrations (induction calculus, section 2).
//!
//! A demonstration is read as one or more tilings of its tokens by occurrences. The sentence-final
//! assertion mark is stripped first: it belongs to the base bank's assertion construction, and
//! knowing it is supplied. Alignment keeps every signature that all demonstrations share, every
//! referent choice, and every variable partition that the demonstrations allow.

use grimoire_construction::envelope::{Envelope, Occurrence};
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet};

pub const MARK: &str = ".";
pub const ENTITY: &str = "entity";
/// Segmentation and referent choices per trial (synthesis grammar limits).
pub const MAX_CHOICES: usize = 64;

/// One position of a reading, without its referent.
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
pub enum Cell {
    Lex { lemma: String, form: Option<String> },
    Part { category: String },
}

/// One position of an induced surface pattern.
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
pub enum Item {
    Lex { lemma: String, form: Option<String> },
    /// A participant. Equal numbers are one variable. Numbered in order of first appearance.
    Var(usize),
}

pub type Reading = (Vec<Cell>, Vec<Option<String>>);

/// A surface generalization with one substitution per demonstration: `subst[d][v]` is the referent
/// of variable `v` in demonstration `d`.
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Serialize)]
pub struct Aligned {
    pub items: Vec<Item>,
    pub subst: Vec<Vec<String>>,
}

#[derive(Debug, Clone, Serialize)]
pub struct Alignment {
    pub readings: Vec<Aligned>,
    pub choices: usize,
    /// False when a limit cut the enumeration.
    pub complete: bool,
    pub prunes: BTreeMap<String, usize>,
}

fn prune(prunes: &mut BTreeMap<String, usize>, rule: &str) {
    *prunes.entry(rule.to_string()).or_insert(0) += 1;
}

/// Every tiling of the demonstration's tokens before the final mark. The flag is false when the
/// enumeration was cut.
pub fn readings_of(env: &Envelope) -> (Vec<Reading>, bool) {
    let n = env.tokens.len();
    let mut occ: Vec<&Occurrence> = env.occurrences.iter().collect();
    occ.sort_by(|a, b| a.id.cmp(&b.id));
    let marked = n > 0
        && occ.iter().any(|o| {
            o.from == n - 1 && o.to == n && o.category.is_none() && o.anchor.as_ref().is_some_and(|a| a.lemma == MARK)
        });
    if !marked {
        return (Vec::new(), true);
    }
    let mut out = Vec::new();
    let mut complete = true;
    let mut cells = Vec::new();
    let mut refs = Vec::new();
    tile(&occ, 0, n - 1, &mut cells, &mut refs, &mut out, &mut complete);
    (out, complete)
}

fn tile(
    occ: &[&Occurrence],
    at: usize,
    end: usize,
    cells: &mut Vec<Cell>,
    refs: &mut Vec<Option<String>>,
    out: &mut Vec<Reading>,
    complete: &mut bool,
) {
    if !*complete {
        return;
    }
    if at == end {
        if out.len() >= MAX_CHOICES {
            *complete = false;
            return;
        }
        out.push((cells.clone(), refs.clone()));
        return;
    }
    for o in occ.iter().filter(|o| o.from == at && o.to <= end) {
        let choices: Vec<(Cell, Option<String>)> = match o.category.as_deref() {
            None => match &o.anchor {
                Some(a) => vec![(Cell::Lex { lemma: a.lemma.clone(), form: a.form.clone() }, None)],
                None => Vec::new(),
            },
            Some(ENTITY) => o
                .entities
                .iter()
                .map(|e| (Cell::Part { category: ENTITY.into() }, Some(e.clone())))
                .collect(),
            Some(other) => vec![(Cell::Part { category: other.to_string() }, None)],
        };
        for (cell, referent) in choices {
            cells.push(cell);
            refs.push(referent);
            tile(occ, o.to, end, cells, refs, out, complete);
            cells.pop();
            refs.pop();
        }
    }
}

/// All set partitions of `items`, each as a list of blocks.
fn partitions(items: &[usize]) -> Vec<Vec<Vec<usize>>> {
    let Some((&first, rest)) = items.split_first() else {
        return vec![Vec::new()];
    };
    let mut out = Vec::new();
    for p in partitions(rest) {
        for i in 0..p.len() {
            let mut q = p.clone();
            q[i].insert(0, first);
            out.push(q);
        }
        let mut q = p.clone();
        q.insert(0, vec![first]);
        out.push(q);
    }
    out
}

/// Every admissible generalization of the demonstrations, in a fixed order, without duplicates.
pub fn align(demos: &[&Envelope]) -> Alignment {
    let mut result = Alignment {
        readings: Vec::new(),
        choices: 0,
        complete: true,
        prunes: BTreeMap::new(),
    };
    if demos.is_empty() {
        prune(&mut result.prunes, "no_demonstration");
        return result;
    }
    // Per demonstration: signature to the referent tuples that realise it.
    let mut by_signature: Vec<BTreeMap<Vec<Cell>, BTreeSet<Vec<Option<String>>>>> = Vec::new();
    for d in demos {
        let (readings, complete) = readings_of(d);
        result.complete &= complete;
        let mut map: BTreeMap<Vec<Cell>, BTreeSet<Vec<Option<String>>>> = BTreeMap::new();
        for (cells, refs) in readings {
            map.entry(cells).or_default().insert(refs);
        }
        by_signature.push(map);
    }
    let shared: Vec<Vec<Cell>> = by_signature[0]
        .keys()
        .filter(|k| by_signature.iter().all(|m| m.contains_key(*k)))
        .cloned()
        .collect();
    if shared.is_empty() {
        prune(&mut result.prunes, "no_common_contiguous_pattern");
    }
    let mut seen = BTreeSet::new();
    for signature in shared {
        if signature
            .iter()
            .any(|c| matches!(c, Cell::Part { category } if category != ENTITY))
        {
            prune(&mut result.prunes, "non_entity_participant");
            continue;
        }
        // Joint referent choices across demonstrations, in a fixed order.
        let options: Vec<Vec<&Vec<Option<String>>>> =
            by_signature.iter().map(|m| m[&signature].iter().collect()).collect();
        let mut index = vec![0usize; options.len()];
        loop {
            if result.choices >= MAX_CHOICES {
                result.complete = false;
                prune(&mut result.prunes, "limit_segmentation_choices");
                return result;
            }
            result.choices += 1;
            let rows: Vec<&Vec<Option<String>>> = index.iter().zip(&options).map(|(i, o)| o[*i]).collect();
            for aligned in generalise(&signature, &rows) {
                if seen.insert(aligned.clone()) {
                    result.readings.push(aligned);
                }
            }
            // Odometer.
            let mut k = 0;
            loop {
                if k == index.len() {
                    break;
                }
                index[k] += 1;
                if index[k] < options[k].len() {
                    break;
                }
                index[k] = 0;
                k += 1;
            }
            if k == index.len() {
                break;
            }
        }
    }
    result
}

/// Steps 3 and 4 for one joint choice: positions that hold the same referent in every
/// demonstration may share a variable; every partition of each such group is kept.
fn generalise(signature: &[Cell], rows: &[&Vec<Option<String>>]) -> Vec<Aligned> {
    let slots: Vec<usize> = (0..signature.len())
        .filter(|&i| matches!(signature[i], Cell::Part { .. }))
        .collect();
    let mut groups: BTreeMap<Vec<&str>, Vec<usize>> = BTreeMap::new();
    for &i in &slots {
        let tuple: Option<Vec<&str>> = rows.iter().map(|r| r[i].as_deref()).collect();
        let Some(tuple) = tuple else { return Vec::new() };
        groups.entry(tuple).or_default().push(i);
    }
    let mut combined: Vec<Vec<Vec<usize>>> = vec![Vec::new()];
    for group in groups.values() {
        let mut next = Vec::new();
        for head in &combined {
            for p in partitions(group) {
                let mut v = head.clone();
                v.extend(p);
                next.push(v);
            }
        }
        combined = next;
    }
    let mut out = Vec::new();
    for mut blocks in combined {
        blocks.sort_by_key(|b| b[0]);
        let items: Vec<Item> = signature
            .iter()
            .enumerate()
            .map(|(i, c)| match c {
                Cell::Lex { lemma, form } => Item::Lex { lemma: lemma.clone(), form: form.clone() },
                Cell::Part { .. } => Item::Var(blocks.iter().position(|b| b.contains(&i)).expect("slot is in a block")),
            })
            .collect();
        let subst = rows
            .iter()
            .map(|r| {
                blocks
                    .iter()
                    .map(|b| r[b[0]].clone().expect("checked above"))
                    .collect()
            })
            .collect();
        out.push(Aligned { items, subst });
    }
    out.sort();
    out
}
