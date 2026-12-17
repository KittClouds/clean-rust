use anyhow::{ensure, Context, Result};
use hashbrown::{HashMap, HashSet};
use serde::{Deserialize, Serialize};
use std::{borrow::Cow, hint::black_box, time::Instant};

use super::{FLIGHT, MENUS, PLAN};

pub const REPS: usize = 16;

#[derive(Deserialize)]
pub struct ProjectionInput {
    contract: String,
    snapshot: String,
    workload_blake3: String,
    item_budget: usize,
    byte_budget: usize,
    primary_depth: usize,
    cases: Vec<ProjectionCase>,
}

#[derive(Deserialize)]
struct ProjectionCase {
    query_id: String,
    admission: Admission,
    depths: Vec<ProjectionDepth>,
}

#[derive(Deserialize)]
struct ProjectionDepth {
    requested_depth: usize,
    returned_menu: Vec<u64>,
    runtime_rules: ProjectionArm,
}

#[derive(Deserialize)]
struct ProjectionArm {
    order: Vec<u64>,
    packed_text: Vec<u64>,
    packed_attachments: Vec<u64>,
    used_bytes: usize,
}

#[derive(Clone, Copy, Deserialize, Serialize, Eq, PartialEq, Debug)]
#[serde(tag = "status", rename_all = "snake_case", deny_unknown_fields)]
pub enum Admission {
    Admitted,
    QueryRejected { reason: Rejection },
}

#[derive(Clone, Copy, Deserialize, Serialize, Eq, PartialEq, Debug)]
#[serde(rename_all = "snake_case")]
pub enum Rejection {
    EmptyQuery,
    QueryTooLarge,
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Menus {
    contract: String,
    snapshot: String,
    workload_blake3: String,
    receipt_blake3: String,
    item_budget: usize,
    byte_budget: usize,
    primary_depth: usize,
    queries: Vec<MenuCase>,
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct MenuCase {
    id: String,
    admission: Admission,
    depths: Vec<Menu>,
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct Menu {
    depth: usize,
    runtime_order: Vec<u64>,
    runtime_seed: Delivery,
}

#[derive(Deserialize, Serialize, Clone, Debug, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub struct Delivery {
    pub text: Vec<u64>,
    pub attachments: Vec<u64>,
    pub bytes: usize,
}

pub fn project(flight: ProjectionInput, receipt_blake3: String) -> Result<Menus> {
    ensure!(flight.contract == FLIGHT, "expected v2 Flight receipt");
    let queries = flight
        .cases
        .into_iter()
        .map(|c| {
            let depths = c
                .depths
                .into_iter()
                .map(|d| {
                    let base = d.runtime_rules;
                    let mut ordered = base.order.clone();
                    ordered.sort_unstable();
                    let mut returned = d.returned_menu;
                    returned.sort_unstable();
                    ensure!(
                        ordered == returned && !ordered.windows(2).any(|w| w[0] == w[1]),
                        "runtime order is not a menu permutation"
                    );
                    Ok(Menu {
                        depth: d.requested_depth,
                        runtime_order: base.order,
                        runtime_seed: Delivery {
                            text: base.packed_text,
                            attachments: base.packed_attachments,
                            bytes: base.used_bytes,
                        },
                    })
                })
                .collect::<Result<Vec<_>>>()?;
            Ok(MenuCase {
                id: c.query_id,
                admission: c.admission,
                depths,
            })
        })
        .collect::<Result<Vec<_>>>()?;
    Ok(Menus {
        contract: MENUS.into(),
        snapshot: flight.snapshot,
        workload_blake3: flight.workload_blake3,
        receipt_blake3,
        item_budget: flight.item_budget,
        byte_budget: flight.byte_budget,
        primary_depth: flight.primary_depth,
        queries,
    })
}

#[derive(Deserialize)]
pub struct Workload {
    pub contract: String,
    pub snapshot: String,
    pub item_budget: usize,
    pub byte_budget: usize,
    pub primary_depth: usize,
    pub depths: Vec<usize>,
    pub passages: Vec<Passage>,
    pub queries: Vec<Query>,
}

#[derive(Deserialize)]
pub struct Passage {
    pub id: u64,
    text: String,
    attachment_bytes: usize,
    locator: Versions,
    #[serde(default)]
    runtime: Facts,
}

#[derive(Deserialize)]
struct Versions {
    source: String,
    version: String,
    session: Option<String>,
}

#[derive(Default, Deserialize)]
struct Facts {
    #[serde(default)]
    entities: Vec<String>,
    validity: Option<Validity>,
}

#[derive(Deserialize)]
struct Validity {
    from_ms: i64,
    to_ms: Option<i64>,
}

#[derive(Deserialize)]
pub struct Query {
    pub id: String,
    text: String,
    shape: String,
    #[serde(default)]
    hints: Hints,
}

#[derive(Default, Deserialize)]
struct Hints {
    entity: Option<String>,
    as_of_ms: Option<i64>,
    source: Option<String>,
    session: Option<String>,
}

pub fn sufficient_claim(q: &Query, ids: &[u64], passages: &HashMap<u64, &Passage>) -> bool {
    let (Some(entity), Some(t)) = (q.hints.entity.as_ref(), q.hints.as_of_ms) else {
        return false;
    };
    q.shape == "single_state"
        && ids.iter().any(|id| {
            let p = passages[id];
            p.runtime.entities.contains(entity)
                && p.runtime
                    .validity
                    .as_ref()
                    .is_some_and(|v| t >= v.from_ms && v.to_ms.is_none_or(|end| t < end))
                && q.hints
                    .source
                    .as_ref()
                    .is_none_or(|source| source == &p.locator.source)
                && q.hints
                    .session
                    .as_ref()
                    .is_none_or(|session| Some(session) == p.locator.session.as_ref())
        })
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Plan {
    pub contract: String,
    pub snapshot: String,
    pub workload_blake3: String,
    pub menus_blake3: String,
    pub flight_receipt_blake3: String,
    pub primary_depth: usize,
    pub rows: Vec<PlannedCase>,
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct PlannedCase {
    pub id: String,
    pub admission: Admission,
    pub depths: Vec<Planned>,
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Planned {
    pub depth: usize,
    pub runtime_seed: Delivery,
    pub rescue: Delivery,
    pub added: Option<u64>,
    pub removed: Option<u64>,
    pub runtime_greedy_ns: Vec<u64>,
    pub rescue_total_ns: Vec<u64>,
}

fn pack(rows: &[&Passage], budget: usize, items: usize) -> Delivery {
    let mut left = budget;
    let packed: Vec<_> = rows
        .iter()
        .filter(|p| {
            if let Some(rest) = left.checked_sub(p.text.len()) {
                left = rest;
                true
            } else {
                false
            }
        })
        .take(items)
        .copied()
        .collect();
    let attachments = packed
        .iter()
        .filter_map(|p| {
            let cost = p.attachment_bytes;
            if cost == 0 {
                return None;
            }
            left.checked_sub(cost).map(|rest| {
                left = rest;
                p.id
            })
        })
        .collect();
    Delivery {
        text: packed.iter().map(|p| p.id).collect(),
        attachments,
        bytes: budget - left,
    }
}

fn tokens(text: &str) -> impl Iterator<Item = Cow<'_, str>> + '_ {
    text.split(|c: char| !(c.is_alphanumeric() || c == '_'))
        .filter(|s| !s.is_empty())
        .map(|s| {
            if s.is_ascii() {
                if s.bytes().any(|b| b.is_ascii_uppercase()) {
                    Cow::Owned(s.to_ascii_lowercase())
                } else {
                    Cow::Borrowed(s)
                }
            } else {
                Cow::Owned(s.chars().flat_map(char::to_lowercase).collect())
            }
        })
}

#[derive(Clone, Copy)]
struct Feature {
    covers: u128,
    source_version: u32,
    cost: usize,
    relevance: u32,
}

struct Utility {
    rows: Vec<Feature>,
    weights: [u32; 128],
}

impl Utility {
    fn new(q: &Query, rows: &[&Passage]) -> Result<Self> {
        ensure!(
            rows.len() <= 32,
            "this probe is limited to original 24/32 menus"
        );
        let mut words = HashMap::new();
        for token in tokens(&q.text) {
            let next = words.len();
            words.entry(token).or_insert(next);
        }
        ensure!(
            words.len() <= 128,
            "accepted query exceeds diagnostic coverage mask bound"
        );
        let mut counts = [0u32; 128];
        let mut versions = HashMap::new();
        let mut features = Vec::with_capacity(rows.len());
        for (rank, p) in rows.iter().enumerate() {
            let mut mask = 0;
            for token in tokens(&p.text) {
                if let Some(&bit) = words.get(token.as_ref()) {
                    mask |= 1u128 << bit;
                }
            }
            for bit in BitIndices(mask) {
                counts[bit] += 1;
            }
            let next = versions.len();
            let version = *versions
                .entry((&p.locator.source, &p.locator.version))
                .or_insert(next);
            features.push(Feature {
                covers: mask,
                source_version: 1u32 << version,
                cost: p.text.len().saturating_add(p.attachment_bytes),
                relevance: 256 / (rank + 1) as u32,
            });
        }
        Ok(Self {
            rows: features,
            weights: counts.map(|df| if df == 0 { 0 } else { 1024 / df }),
        })
    }

    fn score(&self, mask: u32) -> (u32, usize) {
        let mut cover = 0;
        let mut diversity = 0u32;
        let mut rank = 0;
        let mut bytes = 0usize;
        for n in BitIndices(mask.into()) {
            let f = self.rows[n];
            cover |= f.covers;
            diversity |= f.source_version;
            rank += f.relevance;
            bytes = bytes.saturating_add(f.cost);
        }
        let coverage: u32 = BitIndices(cover).map(|n| self.weights[n]).sum();
        (coverage + rank + 32 * diversity.count_ones(), bytes)
    }
}

struct BitIndices(u128);

impl Iterator for BitIndices {
    type Item = usize;
    fn next(&mut self) -> Option<Self::Item> {
        if self.0 == 0 {
            return None;
        }
        let bit = self.0.trailing_zeros();
        self.0 &= self.0 - 1;
        Some(bit as usize)
    }
}

#[derive(Debug, PartialEq, Eq)]
struct Swap {
    delivery: Delivery,
    added: Option<u64>,
    removed: Option<u64>,
}

fn rescue(
    q: &Query,
    rows: &[&Passage],
    seed: &Delivery,
    budget: usize,
    items: usize,
) -> Result<Swap> {
    let utility = Utility::new(q, rows)?;
    let seed_mask = rows.iter().enumerate().fold(0u32, |mask, (n, p)| {
        mask | ((seed.text.contains(&p.id) as u32) << n)
    });
    let (seed_gain, _) = utility.score(seed_mask);
    let mut best = None;
    for n in 0..rows.len() {
        if seed_mask & (1u32 << n) != 0 {
            continue;
        }
        for remove in std::iter::once(None).chain(BitIndices(seed_mask.into()).map(Some)) {
            let mask = (seed_mask | (1u32 << n)) & !remove.map_or(0, |r| 1u32 << r);
            if mask.count_ones() as usize > items {
                continue;
            }
            let (gain, bytes) = utility.score(mask);
            if bytes > budget || gain <= seed_gain {
                continue;
            }
            // Max utility, then min exact bytes, then stable runtime-order ties.
            if best
                .as_ref()
                .is_none_or(|(g, b, _, _, _)| gain > *g || (gain == *g && bytes < *b))
            {
                best = Some((gain, bytes, mask, n, remove));
            }
        }
    }
    let Some((_, bytes, mask, added, removed)) = best else {
        return Ok(Swap {
            delivery: seed.clone(),
            added: None,
            removed: None,
        });
    };
    let text = BitIndices(mask.into()).map(|n| rows[n].id).collect();
    let attachments = BitIndices(mask.into())
        .filter(|&n| rows[n].attachment_bytes > 0)
        .map(|n| rows[n].id)
        .collect();
    Ok(Swap {
        delivery: Delivery {
            text,
            attachments,
            bytes,
        },
        added: Some(rows[added].id),
        removed: removed.map(|i| rows[i].id),
    })
}

pub fn corpus(w: &Workload) -> Result<HashMap<u64, &Passage>> {
    let rows: HashMap<_, _> = w.passages.iter().map(|p| (p.id, p)).collect();
    ensure!(rows.len() == w.passages.len(), "duplicate passage IDs");
    Ok(rows)
}

pub fn delivery_is_valid(
    d: &Delivery,
    rows: &HashMap<u64, &Passage>,
    budget: usize,
    items: usize,
) -> bool {
    let texts: HashSet<_> = d.text.iter().copied().collect();
    let attrs: HashSet<_> = d.attachments.iter().copied().collect();
    if texts.len() != d.text.len()
        || attrs.len() != d.attachments.len()
        || texts.len() > items
        || !attrs.is_subset(&texts)
    {
        return false;
    }
    let mut bytes = 0usize;
    for id in texts {
        let Some(passage) = rows.get(&id) else {
            return false;
        };
        bytes = bytes.saturating_add(passage.text.len());
        if attrs.contains(&id) {
            if passage.attachment_bytes == 0 {
                return false;
            }
            bytes = bytes.saturating_add(passage.attachment_bytes);
        }
    }
    bytes == d.bytes && bytes <= budget
}

pub fn run(w: &Workload, menus: &Menus, hash: &str, menus_hash: String) -> Result<Plan> {
    ensure!(
        menus.contract == MENUS
            && w.contract == "phoenix.qps.residual-workload/v1"
            && hash == menus.workload_blake3,
        "workload or projection identity mismatch"
    );
    ensure!(
        menus.snapshot == w.snapshot
            && menus.item_budget == w.item_budget
            && menus.byte_budget == w.byte_budget
            && menus.primary_depth == w.primary_depth
            && w.depths == [24, 32]
            && w.primary_depth == 32
            && w.item_budget == 24
            && w.byte_budget == 32768,
        "not the original Flight 01 evaluation settings"
    );
    let by_id = corpus(w)?;
    ensure!(
        w.queries.len() == menus.queries.len(),
        "query roster mismatch"
    );
    let mut plan_rows = Vec::with_capacity(w.queries.len());
    for (q, c) in w.queries.iter().zip(&menus.queries) {
        ensure!(q.id == c.id, "query order mismatch");
        ensure!(
            match c.admission {
                Admission::Admitted => c
                    .depths
                    .iter()
                    .map(|d| d.depth)
                    .eq(w.depths.iter().copied()),
                Admission::QueryRejected { .. } => c.depths.is_empty(),
            },
            "depth roster mismatch"
        );
        let mut depths = Vec::with_capacity(c.depths.len());
        for menu in &c.depths {
            let rows: Vec<_> = menu
                .runtime_order
                .iter()
                .map(|id| by_id.get(id).copied().context("unknown menu member"))
                .collect::<Result<_>>()?;
            let (budget, items) = (w.byte_budget, w.item_budget);
            ensure!(
                rows.len() <= menu.depth
                    && rows.iter().map(|p| p.id).collect::<HashSet<_>>().len() == rows.len(),
                "invalid menu members"
            );
            let seed = pack(&rows, budget, items);
            ensure!(seed == menu.runtime_seed, "baseline packing parity failure");
            let picked = rescue(q, &rows, &seed, budget, items)?;
            let mut greedy_ns = Vec::with_capacity(REPS);
            let mut rescue_ns = Vec::with_capacity(REPS);
            let mut timed_greedy = || {
                let t = Instant::now();
                black_box(pack(black_box(&rows), budget, items));
                greedy_ns.push(t.elapsed().as_nanos() as u64);
            };
            let mut timed_rescue = || -> Result<()> {
                let t = Instant::now();
                let start = pack(black_box(&rows), budget, items);
                black_box(rescue(q, &rows, &start, budget, items)?);
                rescue_ns.push(t.elapsed().as_nanos() as u64);
                Ok(())
            };
            for i in 0..REPS {
                if i % 2 == 0 {
                    timed_greedy();
                    timed_rescue()?;
                } else {
                    timed_rescue()?;
                    timed_greedy();
                }
            }
            depths.push(Planned {
                depth: menu.depth,
                runtime_seed: seed,
                rescue: picked.delivery,
                added: picked.added,
                removed: picked.removed,
                runtime_greedy_ns: greedy_ns,
                rescue_total_ns: rescue_ns,
            });
        }
        plan_rows.push(PlannedCase {
            id: q.id.clone(),
            admission: c.admission,
            depths,
        });
    }
    Ok(Plan {
        contract: PLAN.into(),
        snapshot: w.snapshot.clone(),
        workload_blake3: hash.into(),
        menus_blake3: menus_hash,
        flight_receipt_blake3: menus.receipt_blake3.clone(),
        primary_depth: w.primary_depth,
        rows: plan_rows,
    })
}

#[cfg(test)]
#[path = "tests.rs"]
mod tests;
