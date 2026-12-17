use anyhow::{ensure, Context, Result};
use hashbrown::HashMap;
use serde::{Deserialize, Serialize};
use std::{hint::black_box, time::Instant};

use super::{
    receipt::{Admission, Menus},
    signal::{Delta, Evidence, QuerySignal},
    BYTES, DEPTHS, ITEMS, MENUS, PLAN, WORKLOAD,
};

pub const REPS: usize = 12;

#[derive(Deserialize)]
pub struct Workload {
    contract: String,
    pub snapshot: String,
    depths: Vec<usize>,
    primary_depth: usize,
    item_budget: usize,
    byte_budget: usize,
    passages: Vec<Passage>,
    pub queries: Vec<Query>,
}

impl Workload {
    pub fn validate(&self) -> Result<()> {
        ensure!(
            self.contract == WORKLOAD
                && self.depths == DEPTHS
                && self.primary_depth == 32
                && self.item_budget == ITEMS
                && self.byte_budget == BYTES,
            "unexpected workload or budgets"
        );
        Ok(())
    }

    pub fn corpus(&self) -> Result<HashMap<u64, &Passage>> {
        let map: HashMap<_, _> = self.passages.iter().map(|p| (p.id, p)).collect();
        ensure!(map.len() == self.passages.len(), "duplicate passage ID");
        Ok(map)
    }
}

#[derive(Deserialize)]
pub struct Passage {
    id: u64,
    text: String,
    attachment_bytes: usize,
    locator: Locator,
    #[serde(default)]
    runtime: Facts,
}

impl Passage {
    fn whole_cost(&self) -> usize {
        self.text.len().saturating_add(self.attachment_bytes)
    }
}

#[derive(Deserialize)]
struct Locator {
    source: String,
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
    source: Option<String>,
    session: Option<String>,
    as_of_ms: Option<i64>,
}

impl Query {
    pub fn offer(&self, packet: &Packet, map: &HashMap<u64, &Passage>) -> bool {
        let (Some(entity), Some(t)) = (&self.hints.entity, self.hints.as_of_ms) else {
            return false;
        };
        self.shape == "single_state"
            && packet.attachments.iter().any(|id| {
                let p = map[id];
                p.runtime.entities.contains(entity)
                    && p.runtime
                        .validity
                        .as_ref()
                        .is_some_and(|v| t >= v.from_ms && v.to_ms.is_none_or(|end| t < end))
                    && self
                        .hints
                        .source
                        .as_ref()
                        .is_none_or(|hint| hint == &p.locator.source)
                    && self
                        .hints
                        .session
                        .as_ref()
                        .is_none_or(|hint| Some(hint) == p.locator.session.as_ref())
            })
    }
}

#[derive(Debug, Eq, PartialEq, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Packet {
    pub text: Vec<u64>,
    pub attachments: Vec<u64>,
    pub bytes: usize,
}

impl Packet {
    pub fn valid(&self, menu: &[u64], corpus: &HashMap<u64, &Passage>) -> bool {
        if self.text.len() > ITEMS || self.attachments.len() > self.text.len() {
            return false;
        }
        let mut bytes = 0usize;
        for (i, id) in self.text.iter().enumerate() {
            let Some(p) = corpus.get(id) else {
                return false;
            };
            if self.text[..i].contains(id) || !menu.contains(id) {
                return false;
            }
            bytes = bytes.saturating_add(p.text.len());
        }
        for (i, id) in self.attachments.iter().enumerate() {
            if self.attachments[..i].contains(id)
                || !self.text.contains(id)
                || corpus[id].attachment_bytes == 0
            {
                return false;
            }
            bytes = bytes.saturating_add(corpus[id].attachment_bytes);
        }
        bytes <= BYTES && bytes == self.bytes
    }
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Plan {
    pub contract: String,
    pub snapshot: String,
    pub workload_blake3: String,
    pub menus_blake3: String,
    pub flight_blake3: String,
    pub cases: Vec<Case>,
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Case {
    pub id: String,
    pub admission: Admission,
    pub depths: Vec<Probed>,
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Probed {
    pub depth: usize,
    pub requested_role_mask: u8,
    pub seed: Packet,
    pub candidate: Option<Packet>,
    pub moves: Vec<Move>,
    pub chosen_move: Option<usize>,
    pub timings_ns: Vec<Timing>,
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Move {
    pub add: u64,
    pub drop: Option<u64>,
    pub bytes: usize,
    pub signal: Delta,
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Timing {
    pub greedy: u64,
    pub extract: u64,
    pub cached_neighbors: u64,
    pub total: u64,
}

pub fn replay(menu: &[&Passage]) -> Packet {
    let mut remaining = BYTES;
    let mut text = Vec::with_capacity(ITEMS);
    let mut attachments = Vec::new();
    let mut picked = 0u32;
    for (i, p) in menu.iter().enumerate() {
        if let Some(rest) = remaining.checked_sub(p.text.len()) {
            remaining = rest;
            text.push(p.id);
            picked |= 1 << i;
            if text.len() == ITEMS {
                break;
            }
        }
    }
    for i in Bits(picked) {
        let cost = menu[i].attachment_bytes;
        if cost == 0 {
            continue;
        }
        if let Some(rest) = remaining.checked_sub(cost) {
            remaining = rest;
            attachments.push(menu[i].id);
        }
    }
    Packet {
        text,
        attachments,
        bytes: BYTES - remaining,
    }
}

pub fn all_attachments_packet(
    menu: &[&Passage],
    seed: &Packet,
    add: u64,
    drop: Option<u64>,
) -> Packet {
    let mut packet = Packet {
        text: Vec::with_capacity(seed.text.len() + 1),
        attachments: Vec::new(),
        bytes: 0,
    };
    for p in menu {
        if Some(p.id) == drop || !(p.id == add || seed.text.contains(&p.id)) {
            continue;
        }
        packet.text.push(p.id);
        if p.attachment_bytes != 0 {
            packet.attachments.push(p.id);
        }
        packet.bytes = packet.bytes.saturating_add(p.whole_cost());
    }
    packet
}

struct Bits(u32);

impl Iterator for Bits {
    type Item = usize;
    fn next(&mut self) -> Option<usize> {
        if self.0 == 0 {
            return None;
        }
        let bit = self.0.trailing_zeros() as usize;
        self.0 &= self.0 - 1;
        Some(bit)
    }
}

fn extract(q: &QuerySignal, menu: &[&Passage]) -> [Evidence; 32] {
    let mut features = [Evidence::default(); 32];
    for (dst, row) in features.iter_mut().zip(menu) {
        *dst = q.extract(&row.text);
    }
    features
}

fn compare(
    menu: &[&Passage],
    seed: &Packet,
    features: &[Evidence; 32],
    mut record: impl FnMut(Move),
) -> Option<(usize, u64, Option<u64>)> {
    let mask = menu.iter().enumerate().fold(0u32, |mask, (i, p)| {
        mask | ((seed.text.contains(&p.id) as u32) << i)
    });
    let mut left = [Evidence::default(); 33];
    let mut right = [Evidence::default(); 33];
    let mut cost = 0usize;
    for i in 0..menu.len() {
        left[i + 1] = left[i];
        if mask & (1 << i) != 0 {
            left[i + 1] = left[i].union(features[i]);
            // Over-budget rows cannot be in any feasible changed packet.
            // Cap each row here so removing one always subtracts its full
            // contribution rather than subtracting from a saturated sum.
            cost += menu[i].whole_cost().min(BYTES + 1);
        }
    }
    for i in (0..menu.len()).rev() {
        right[i] = right[i + 1];
        if mask & (1 << i) != 0 {
            right[i] = right[i + 1].union(features[i]);
        }
    }
    let base = left[menu.len()];
    let mut best = None;
    let mut best_key = None;
    let mut index = 0usize;
    for (add, p) in menu.iter().enumerate() {
        if mask & (1 << add) != 0 {
            continue;
        }
        for drop in std::iter::once(None).chain(Bits(mask).map(Some)) {
            if drop.is_none() && seed.text.len() == ITEMS {
                continue;
            }
            let already = drop.map_or(base, |i| left[i].union(right[i + 1]));
            let bytes = cost - drop.map_or(0, |i| menu[i].whole_cost().min(BYTES + 1));
            let bytes = bytes + p.whole_cost().min(BYTES + 1);
            if bytes > BYTES {
                continue;
            }
            let signal = already.union(features[add]).delta(base);
            let drop_id = drop.map(|i| menu[i].id);
            if signal.accepts() {
                let key = (std::cmp::Reverse(signal.gain()), add, bytes, index);
                if best_key.is_none_or(|best| key < best) {
                    best_key = Some(key);
                    best = Some((index, p.id, drop_id));
                }
            }
            record(Move {
                add: p.id,
                drop: drop_id,
                bytes,
                signal,
            });
            index += 1;
        }
    }
    best
}

fn ns(started: Instant) -> u64 {
    started.elapsed().as_nanos() as u64
}

fn time(menu: &[&Passage], q: &Query) -> Result<Timing> {
    let t = Instant::now();
    let seed = replay(black_box(menu));
    let greedy = ns(t);
    let mark = Instant::now();
    let sketch = QuerySignal::new(&q.text, &q.shape, q.hints.as_of_ms.is_some())?;
    let features = extract(&sketch, black_box(menu));
    let extract = ns(mark);
    let mark = Instant::now();
    black_box(
        compare(menu, &seed, black_box(&features), |_| {})
            .map(|(_, add, drop)| all_attachments_packet(menu, &seed, add, drop)),
    );
    let cached_neighbors = ns(mark);
    Ok(Timing {
        greedy,
        extract,
        cached_neighbors,
        total: ns(t),
    })
}

pub fn run(w: &Workload, menus: &Menus, work_hash: String, menus_hash: String) -> Result<Plan> {
    w.validate()?;
    ensure!(
        menus.contract == MENUS
            && menus.snapshot == w.snapshot
            && menus.workload_blake3 == work_hash
            && menus.cases.len() == w.queries.len(),
        "projection identity mismatch"
    );
    let map = w.corpus()?;
    let mut cases = Vec::with_capacity(w.queries.len());
    for (q, menu_case) in w.queries.iter().zip(&menus.cases) {
        ensure!(
            q.id == menu_case.id
                && match menu_case.admission {
                    Admission::Admitted => menu_case.depths.iter().map(|d| d.depth).eq(DEPTHS),
                    Admission::QueryRejected { .. } => menu_case.depths.is_empty(),
                },
            "projection roster mismatch"
        );
        let mut depths = Vec::with_capacity(menu_case.depths.len());
        let query = QuerySignal::new(&q.text, &q.shape, q.hints.as_of_ms.is_some())?;
        for depth in &menu_case.depths {
            let menu: Vec<_> = depth
                .order
                .iter()
                .map(|id| map.get(id).copied().context("unknown menu member"))
                .collect::<Result<_>>()?;
            ensure!(
                menu.len() <= depth.depth
                    && menu.len() <= 32
                    && !depth
                        .order
                        .iter()
                        .enumerate()
                        .any(|(i, id)| depth.order[..i].contains(id)),
                "invalid menu"
            );
            let seed = replay(&menu);
            ensure!(seed == depth.seed, "BM25F packet parity failed");
            let features = extract(&query, &menu);
            let mut moves = Vec::new();
            let chosen = compare(&menu, &seed, &features, |m| moves.push(m));
            let candidate =
                chosen.map(|(_, add, drop)| all_attachments_packet(&menu, &seed, add, drop));
            let timings_ns = (0..REPS)
                .map(|_| time(&menu, q))
                .collect::<Result<Vec<_>>>()?;
            depths.push(Probed {
                depth: depth.depth,
                requested_role_mask: query.requested(),
                seed,
                candidate,
                moves,
                chosen_move: chosen.map(|(index, _, _)| index),
                timings_ns,
            });
        }
        cases.push(Case {
            id: q.id.clone(),
            admission: menu_case.admission,
            depths,
        });
    }
    Ok(Plan {
        contract: PLAN.into(),
        snapshot: w.snapshot.clone(),
        workload_blake3: work_hash,
        menus_blake3: menus_hash,
        flight_blake3: menus.flight_blake3.clone(),
        cases,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn row(id: u64, text: String, attachments: usize) -> Passage {
        Passage {
            id,
            text,
            attachment_bytes: attachments,
            locator: Locator {
                source: "s".into(),
                session: None,
            },
            runtime: Facts::default(),
        }
    }

    #[test]
    fn one_swap_can_add_role_without_removing_base_facts_or_exceeding_budget() -> Result<()> {
        let filler = row(1, "compiler ".repeat(3500), 0);
        let decision = row(2, "The compiler was approved.".into(), 3);
        let reason = row(
            3,
            "Because the compiler needed less memory. ".repeat(90),
            11,
        );
        let menu = [&filler, &decision, &reason];
        let seed = replay(&menu);
        assert_eq!(seed.text, [1, 2]);
        let sketch = QuerySignal::new("Why was the compiler approved?", "other", false)?;
        let features = extract(&sketch, &menu);
        let chosen = compare(&menu, &seed, &features, |_| {}).unwrap();
        assert_eq!(chosen, compare(&menu, &seed, &features, |_| {}).unwrap());
        assert_eq!((chosen.1, chosen.2), (3, Some(1)));
        let packet = all_attachments_packet(&menu, &seed, chosen.1, chosen.2);
        assert_eq!(packet.text, [2, 3]);
        assert_eq!(packet.attachments, [2, 3]);
        assert!(packet.bytes <= BYTES);
        Ok(())
    }
}
