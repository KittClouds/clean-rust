use anyhow::{ensure, Context, Result};
use serde::{Deserialize, Serialize};

use super::{
    probe::{self, Move, Packet, Plan, Timing, Workload},
    signal::ROLE_NAMES,
    BYTES, DEPTHS, FLIGHT, ITEMS, MENUS, PLAN,
};

#[derive(Clone, Copy, Debug, Eq, PartialEq, Deserialize, Serialize)]
#[serde(tag = "status", rename_all = "snake_case", deny_unknown_fields)]
pub enum Admission {
    Admitted,
    QueryRejected { reason: Rejection },
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Deserialize, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum Rejection {
    QueryTooLarge,
    EmptyQuery,
}

#[derive(Deserialize)]
pub struct Flight<G> {
    contract: String,
    snapshot: String,
    workload_blake3: String,
    item_budget: usize,
    byte_budget: usize,
    primary_depth: usize,
    cases: Vec<FlightCase<G>>,
}

#[derive(Deserialize)]
struct FlightCase<G> {
    query_id: String,
    admission: Admission,
    depths: Vec<SavedDepth>,
    #[serde(flatten)]
    gold: G,
}

#[derive(Deserialize)]
pub struct Blind {}

#[derive(Deserialize)]
pub struct Gold {
    witness_alternatives: Vec<Vec<Witness>>,
}

#[derive(Deserialize)]
struct Witness {
    passage_id: u64,
    requires_attachment: bool,
}

#[derive(Deserialize)]
struct SavedDepth {
    requested_depth: usize,
    returned_menu: Vec<u64>,
    bm25f: Bm25f,
}

#[derive(Deserialize)]
struct Bm25f {
    order: Vec<u64>,
    packed_text: Vec<u64>,
    packed_attachments: Vec<u64>,
    used_bytes: usize,
}

impl Bm25f {
    fn into_packet(self) -> Packet {
        Packet {
            text: self.packed_text,
            attachments: self.packed_attachments,
            bytes: self.used_bytes,
        }
    }

    fn same_packet(&self, packet: &Packet) -> bool {
        self.packed_text == packet.text
            && self.packed_attachments == packet.attachments
            && self.used_bytes == packet.bytes
    }
}

impl<G> Flight<G> {
    fn validate(&self) -> Result<()> {
        ensure!(
            self.contract == FLIGHT
                && self.item_budget == ITEMS
                && self.byte_budget == BYTES
                && self.primary_depth == 32,
            "wrong Flight contract or settings"
        );
        for c in &self.cases {
            ensure!(
                match c.admission {
                    Admission::Admitted => c.depths.iter().map(|d| d.requested_depth).eq(DEPTHS),
                    Admission::QueryRejected { .. } => c.depths.is_empty(),
                },
                "unexpected Flight depth roster"
            );
            for d in &c.depths {
                ensure!(
                    d.returned_menu.len() <= d.requested_depth
                        && d.returned_menu.len() == d.bm25f.order.len()
                        && d.bm25f
                            .order
                            .iter()
                            .enumerate()
                            .all(|(i, id)| !d.bm25f.order[..i].contains(id)
                                && d.returned_menu.contains(id)),
                    "BM25F order is not the same returned menu"
                );
            }
        }
        Ok(())
    }
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Menus {
    pub contract: String,
    pub snapshot: String,
    pub workload_blake3: String,
    pub flight_blake3: String,
    pub cases: Vec<MenuCase>,
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct MenuCase {
    pub id: String,
    pub admission: Admission,
    pub depths: Vec<Menu>,
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Menu {
    pub depth: usize,
    pub order: Vec<u64>,
    pub seed: Packet,
}

pub fn project(flight: Flight<Blind>, flight_blake3: String) -> Result<Menus> {
    flight.validate()?;
    let cases = flight
        .cases
        .into_iter()
        .map(|c| MenuCase {
            id: c.query_id,
            admission: c.admission,
            depths: c
                .depths
                .into_iter()
                .map(|d| Menu {
                    depth: d.requested_depth,
                    order: d.bm25f.order.clone(),
                    seed: d.bm25f.into_packet(),
                })
                .collect(),
        })
        .collect();
    Ok(Menus {
        contract: MENUS.into(),
        snapshot: flight.snapshot,
        workload_blake3: flight.workload_blake3,
        flight_blake3,
        cases,
    })
}

fn complete(gold: &Gold, packet: &Packet) -> bool {
    gold.witness_alternatives.iter().any(|set| {
        !set.is_empty()
            && set.iter().all(|w| {
                packet.text.contains(&w.passage_id)
                    && (!w.requires_attachment || packet.attachments.contains(&w.passage_id))
            })
    })
}

#[derive(Serialize)]
struct CaseScore<'a> {
    id: &'a str,
    witnessed: bool,
    baseline_complete: bool,
    probe_complete: bool,
    baseline_offer: bool,
    probe_offer: bool,
    chosen: Option<&'a Move>,
    requested_role_mask: u8,
    feasible_moves: usize,
    signal_eligible_moves: usize,
    witness_complete_moves: usize,
    signal_eligible_witness_complete_moves: usize,
    best_signal_on_complete_move: Option<&'a Move>,
    best_signal_on_incomplete_move: Option<&'a Move>,
}

#[derive(Default, Serialize)]
struct Totals<'a> {
    admitted: usize,
    with_witnesses: usize,
    bm25f_complete: usize,
    probe_complete: usize,
    gains: Vec<&'a str>,
    losses: Vec<&'a str>,
    packets_changed: usize,
    bm25f_offers: usize,
    probe_offers: usize,
    bm25f_false_offers: usize,
    probe_false_offers: usize,
    new_false_offers: Vec<&'a str>,
}

#[derive(Serialize)]
struct Latency {
    p50_ns: u64,
    p95_ns: u64,
}

fn percentiles(samples: &[&Timing], field: impl Fn(&Timing) -> u64) -> Latency {
    let mut times: Vec<_> = samples.iter().map(|t| field(t)).collect();
    times.sort_unstable();
    let at = |p| {
        times
            .get((times.len() * p as usize).div_ceil(100).saturating_sub(1))
            .copied()
            .unwrap_or_default()
    };
    Latency {
        p50_ns: at(50),
        p95_ns: at(95),
    }
}

#[derive(Serialize)]
struct Timings {
    samples: usize,
    greedy: Latency,
    extract: Latency,
    cached_neighbors: Latency,
    total: Latency,
    paired_extra: Latency,
}

#[derive(Serialize)]
struct DepthScore<'a> {
    depth: usize,
    totals: Totals<'a>,
    timings: Timings,
    cases: Vec<CaseScore<'a>>,
}

#[derive(Serialize)]
struct Screen {
    complete_q10: bool,
    retain_q04: bool,
    retain_q07: bool,
    zero_baseline_regressions: bool,
    zero_new_false_offers: bool,
}

#[derive(Serialize)]
pub struct Report<'a> {
    contract: &'static str,
    disposition: &'static str,
    scope: &'static str,
    timing_profile: &'static str,
    role_order: [&'static str; 6],
    plan_blake3: String,
    menus_blake3: &'a str,
    flight_blake3: &'a str,
    workload_blake3: &'a str,
    total_questions: usize,
    rejected: Vec<(&'a str, Admission)>,
    primary_depth: usize,
    item_budget: usize,
    byte_budget: usize,
    screen: Screen,
    depths: Vec<DepthScore<'a>>,
}

fn stronger_signal(previous: Option<&Move>, candidate: &Move) -> bool {
    previous.is_none_or(|p| {
        (
            candidate.signal.accepts(),
            candidate.signal.gain(),
            std::cmp::Reverse(candidate.bytes),
        ) > (
            p.signal.accepts(),
            p.signal.gain(),
            std::cmp::Reverse(p.bytes),
        )
    })
}

pub fn score<'a>(
    w: &Workload,
    flight: &'a Flight<Gold>,
    plan: &'a Plan,
    workload_hash: &'a str,
    flight_hash: &'a str,
    plan_blake3: String,
) -> Result<Report<'a>> {
    w.validate()?;
    flight.validate()?;
    ensure!(
        plan.contract == PLAN
            && w.snapshot == plan.snapshot
            && w.snapshot == flight.snapshot
            && flight.workload_blake3 == workload_hash
            && plan.workload_blake3 == workload_hash
            && plan.flight_blake3 == flight_hash,
        "binding mismatch"
    );
    ensure!(
        flight.cases.len() == w.queries.len() && plan.cases.len() == w.queries.len(),
        "question roster mismatch"
    );
    let map = w.corpus()?;
    let mut depths = Vec::with_capacity(DEPTHS.len());
    let mut rejected = Vec::new();
    for (slot, depth) in DEPTHS.into_iter().enumerate() {
        let mut totals = Totals::default();
        let mut scored_cases = Vec::new();
        let mut samples = Vec::new();
        for ((q, original), result) in w.queries.iter().zip(&flight.cases).zip(&plan.cases) {
            let id = original.query_id.as_str();
            ensure!(
                q.id == id
                    && result.id == id
                    && original.admission == result.admission
                    && original.depths.len() == result.depths.len(),
                "question binding mismatch"
            );
            if original.admission != Admission::Admitted {
                if slot == 0 {
                    rejected.push((id, original.admission));
                }
                continue;
            }
            let old = &original.depths[slot];
            let new = &result.depths[slot];
            ensure!(
                depth == new.depth
                    && old.bm25f.same_packet(&new.seed)
                    && new.seed.valid(&old.returned_menu, &map),
                "BM25F seed mismatch"
            );
            ensure!(
                new.timings_ns.len() == probe::REPS && new.requested_role_mask < 64,
                "bad diagnostic metadata"
            );
            let menu: Vec<_> = old
                .bm25f
                .order
                .iter()
                .map(|id| map.get(id).copied().context("unknown passage"))
                .collect::<Result<_>>()?;
            let chosen = new
                .chosen_move
                .map(|i| new.moves.get(i).context("chosen move outside receipt"))
                .transpose()?;
            let mut witness_complete_moves = 0;
            let mut signal_eligible_witness_complete_moves = 0;
            let mut signal_eligible_moves = 0;
            let mut best_signal_on_complete_move = None;
            let mut best_signal_on_incomplete_move = None;
            let mut pairs = hashbrown::HashSet::new();
            for (i, m) in new.moves.iter().enumerate() {
                ensure!(
                    old.returned_menu.contains(&m.add)
                        && !new.seed.text.contains(&m.add)
                        && m.drop.is_none_or(|drop| new.seed.text.contains(&drop))
                        && pairs.insert((m.add, m.drop)),
                    "invalid saved move"
                );
                let packet = probe::all_attachments_packet(&menu, &new.seed, m.add, m.drop);
                ensure!(
                    m.bytes == packet.bytes && packet.valid(&old.returned_menu, &map),
                    "move violates fixed budget"
                );
                let eligible = m.signal.accepts();
                signal_eligible_moves += usize::from(eligible);
                if complete(&original.gold, &packet) {
                    witness_complete_moves += 1;
                    signal_eligible_witness_complete_moves += usize::from(eligible);
                    if stronger_signal(best_signal_on_complete_move, m) {
                        best_signal_on_complete_move = Some(m);
                    }
                } else if stronger_signal(best_signal_on_incomplete_move, m) {
                    best_signal_on_incomplete_move = Some(m);
                }
                if new.chosen_move == Some(i) {
                    ensure!(
                        eligible && new.candidate.as_ref() == Some(&packet),
                        "saved move is not the eligible chosen packet"
                    );
                }
            }
            ensure!(
                chosen.is_some() == new.candidate.is_some()
                    && chosen.is_some() == (signal_eligible_moves > 0),
                "missing move or packet"
            );
            let actual = new.candidate.as_ref().unwrap_or(&new.seed);
            let witnessed = !original.gold.witness_alternatives.is_empty();
            let baseline_complete = complete(&original.gold, &new.seed);
            let probe_complete = complete(&original.gold, actual);
            let baseline_offer = q.offer(&new.seed, &map);
            let probe_offer = q.offer(actual, &map);
            let baseline_false_offer = baseline_offer && !baseline_complete;
            let probe_false_offer = probe_offer && !probe_complete;
            totals.admitted += 1;
            totals.with_witnesses += usize::from(witnessed);
            totals.bm25f_complete += usize::from(baseline_complete);
            totals.probe_complete += usize::from(probe_complete);
            totals.packets_changed += usize::from(chosen.is_some());
            totals.bm25f_offers += usize::from(baseline_offer);
            totals.probe_offers += usize::from(probe_offer);
            totals.bm25f_false_offers += usize::from(baseline_false_offer);
            totals.probe_false_offers += usize::from(probe_false_offer);
            if probe_false_offer && !baseline_false_offer {
                totals.new_false_offers.push(id);
            }
            match (baseline_complete, probe_complete) {
                (false, true) => totals.gains.push(id),
                (true, false) => totals.losses.push(id),
                _ => {}
            }
            samples.extend(&new.timings_ns);
            scored_cases.push(CaseScore {
                id,
                witnessed,
                baseline_complete,
                probe_complete,
                baseline_offer,
                probe_offer,
                chosen,
                requested_role_mask: new.requested_role_mask,
                feasible_moves: new.moves.len(),
                signal_eligible_moves,
                witness_complete_moves,
                signal_eligible_witness_complete_moves,
                best_signal_on_complete_move,
                best_signal_on_incomplete_move,
            });
        }
        depths.push(DepthScore {
            depth,
            totals,
            cases: scored_cases,
            timings: Timings {
                samples: samples.len(),
                greedy: percentiles(&samples, |t| t.greedy),
                extract: percentiles(&samples, |t| t.extract),
                cached_neighbors: percentiles(&samples, |t| t.cached_neighbors),
                total: percentiles(&samples, |t| t.total),
                paired_extra: percentiles(&samples, |t| t.total.saturating_sub(t.greedy)),
            },
        });
    }
    let primary = &depths[1];
    let target = |id| {
        primary
            .cases
            .iter()
            .find(|c| c.id == id && c.witnessed)
            .context("missing exposed diagnostic case")
    };
    let (q04, q07, q10) = (target("q04")?, target("q07")?, target("q10")?);
    ensure!(
        q04.baseline_complete && q07.baseline_complete && !q10.baseline_complete,
        "unexpected diagnostic baseline"
    );
    let screen = Screen {
        complete_q10: q10.probe_complete,
        retain_q04: q04.probe_complete,
        retain_q07: q07.probe_complete,
        zero_baseline_regressions: depths.iter().all(|d| d.totals.losses.is_empty()),
        zero_new_false_offers: depths.iter().all(|d| d.totals.new_false_offers.is_empty()),
    };
    let passed = screen.complete_q10
        && screen.retain_q04
        && screen.retain_q07
        && screen.zero_baseline_regressions
        && screen.zero_new_false_offers;
    Ok(Report {
        contract: "phoenix.qps.rescue02-development/v1",
        disposition: if passed { "COMPLEMENTARITY_SIGNAL_PASSES_DEVELOPMENT_SCREEN" }
            else { "COMPLEMENTARITY_SIGNAL_NOT_DEMONSTRATED" },
        scope: "exposed saved menus; offline development only; no production or fresh evaluation claims",
        timing_profile: option_env!("QPS_RESCUE02_TIMING_PROFILE").unwrap_or("unspecified diagnostic build"),
        role_order: ROLE_NAMES, plan_blake3, menus_blake3: &plan.menus_blake3,
        flight_blake3: flight_hash, workload_blake3: workload_hash,
        total_questions: w.queries.len(), rejected, primary_depth: 32,
        item_budget: ITEMS, byte_budget: BYTES, screen, depths,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn projection_can_only_emit_the_blind_menu_and_packet() -> Result<()> {
        let depths: Vec<_> = DEPTHS.iter().map(|depth| serde_json::json!({
            "requested_depth": depth, "returned_menu": [20],
            "bm25f": {"order":[20], "packed_text":[20], "packed_attachments":[], "used_bytes":12, "complete":true},
        })).collect();
        let flight = serde_json::from_value(serde_json::json!({
            "contract": FLIGHT, "workload_blake3": "fixture", "snapshot": "fixture",
            "item_budget": ITEMS, "byte_budget": BYTES, "primary_depth": 32,
            "cases":[{"query_id":"test", "admission":{"status":"admitted"}, "depths": depths,
                "witness_alternatives":[[{"passage_id":98765, "requires_attachment":true}]], "outcome":"supported"}]
        }))?;
        let output = serde_json::to_string(&project(flight, "fixture".into())?)?;
        for excluded in ["complete", "witness", "outcome", "98765"] {
            assert!(!output.contains(excluded));
        }
        Ok(())
    }

    #[test]
    fn requires_attachments_and_accepts_alternative_sets() {
        let gold = Gold {
            witness_alternatives: vec![
                vec![Witness {
                    passage_id: 1,
                    requires_attachment: true,
                }],
                vec![Witness {
                    passage_id: 2,
                    requires_attachment: false,
                }],
            ],
        };
        let mut packet = Packet {
            text: vec![1],
            attachments: vec![],
            bytes: 12,
        };
        assert!(!complete(&gold, &packet));
        packet.text.push(2);
        assert!(complete(&gold, &packet));
    }
}
