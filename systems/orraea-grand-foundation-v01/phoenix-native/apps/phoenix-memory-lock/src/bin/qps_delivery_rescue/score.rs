use anyhow::{ensure, Result};
use serde::{Deserialize, Serialize};

use super::{
    select::{self, Admission, Delivery, Plan, Workload},
    FLIGHT, PLAN,
};

#[derive(Deserialize)]
pub struct Flight {
    contract: String,
    snapshot: String,
    workload_blake3: String,
    item_budget: usize,
    byte_budget: usize,
    primary_depth: usize,
    cases: Vec<Case>,
}

#[derive(Deserialize)]
struct Case {
    query_id: String,
    admission: Admission,
    outcome: Outcome,
    witness_alternatives: Vec<Vec<Witness>>,
    depths: Vec<Depth>,
}

#[derive(Clone, Copy, PartialEq, Deserialize, Serialize)]
#[serde(rename_all = "snake_case")]
enum Outcome {
    Supported,
    ExplicitNegative,
    UnresolvedConflict,
    Insufficient,
}

#[derive(Deserialize)]
struct Witness {
    passage_id: u64,
    requires_attachment: bool,
}

#[derive(Deserialize)]
struct Depth {
    requested_depth: usize,
    returned_menu: Vec<u64>,
    witness_set_in_internal_pool: bool,
    witness_set_in_returned_menu: bool,
    fits_budget: bool,
    minimum_bytes_at_item_budget: Option<usize>,
    qps: Arm,
    bm25f: Arm,
    runtime_rules: Arm,
}

#[derive(Deserialize)]
struct Arm {
    packed_text: Vec<u64>,
    packed_attachments: Vec<u64>,
    used_bytes: usize,
    complete: bool,
    sufficient_claim: bool,
    false_sufficiency: bool,
}

impl Arm {
    fn delivery(&self) -> Delivery {
        Delivery {
            text: self.packed_text.clone(),
            attachments: self.packed_attachments.clone(),
            bytes: self.used_bytes,
        }
    }
}

fn complete_set(sets: &[Vec<Witness>], delivery: &Delivery) -> bool {
    sets.iter().any(|set| {
        !set.is_empty()
            && set.iter().all(|w| {
                delivery.text.contains(&w.passage_id)
                    && (!w.requires_attachment || delivery.attachments.contains(&w.passage_id))
            })
    })
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
struct Evaluation {
    complete: bool,
    sufficient_claim: bool,
    false_sufficiency: bool,
}

#[derive(Default, Serialize)]
struct Tally {
    complete: usize,
    offers: usize,
    false_offers: usize,
}

impl Tally {
    fn add(&mut self, evaluation: Evaluation) {
        self.complete += usize::from(evaluation.complete);
        self.offers += usize::from(evaluation.sufficient_claim);
        self.false_offers += usize::from(evaluation.false_sufficiency);
    }
}

#[derive(Default, Serialize)]
struct Changes<'a> {
    gains: Vec<&'a str>,
    losses: Vec<&'a str>,
}

impl<'a> Changes<'a> {
    fn add(&mut self, id: &'a str, base: Evaluation, rescue: Evaluation) {
        match (base.complete, rescue.complete) {
            (false, true) => self.gains.push(id),
            (true, false) => self.losses.push(id),
            _ => {}
        }
    }
}

#[derive(Serialize)]
struct Latency {
    samples: usize,
    p50_ns: u64,
    p95_ns: u64,
}

impl Latency {
    fn from_samples(samples: &mut [u64]) -> Self {
        samples.sort_unstable();
        let at = |p| {
            samples
                .get((samples.len() * p as usize).div_ceil(100).saturating_sub(1))
                .copied()
                .unwrap_or(0)
        };
        Self {
            samples: samples.len(),
            p50_ns: at(50),
            p95_ns: at(95),
        }
    }
}

#[derive(Serialize)]
struct Row<'a> {
    id: &'a str,
    outcome: Outcome,
    pool_available: bool,
    menu_available: bool,
    budget_fit: bool,
    oracle_bytes: Option<usize>,
    qps: Evaluation,
    bm25f: Evaluation,
    runtime_rules: Evaluation,
    rescue: Evaluation,
    added: Option<u64>,
    removed: Option<u64>,
    original_bytes: usize,
    rescue_bytes: usize,
}

#[derive(Serialize)]
struct DepthReport<'a> {
    depth: usize,
    all_questions: usize,
    admitted: usize,
    all_witnessed: usize,
    admitted_witnessed: usize,
    admitted_witnessed_budget_fit: usize,
    qps: Tally,
    bm25f: Tally,
    runtime_rules: Tally,
    rescue: Tally,
    versus_qps: Changes<'a>,
    versus_bm25f: Changes<'a>,
    versus_runtime_rules: Changes<'a>,
    runtime_greedy_timing: Latency,
    rescue_total_timing: Latency,
    cases: Vec<Row<'a>>,
}

#[derive(Serialize)]
struct Screen {
    q07_kept: bool,
    q10_recovered: bool,
    no_baseline_complete_losses: bool,
    no_new_false_offers: bool,
}

#[derive(Serialize)]
pub struct Report<'a> {
    contract: &'static str,
    disposition: &'static str,
    scope: &'static str,
    timing_profile: &'static str,
    plan_blake3: String,
    menus_blake3: &'a str,
    workload_blake3: &'a str,
    flight_receipt_blake3: &'a str,
    snapshot: &'a str,
    primary_depth: usize,
    item_budget: usize,
    byte_budget: usize,
    rejected: Vec<(&'a str, Admission, Outcome)>,
    depth_reports: Vec<DepthReport<'a>>,
    screen: Screen,
}

pub fn run<'a>(
    w: &Workload,
    plan: &'a Plan,
    gold: &'a Flight,
    workload_hash: &'a str,
    plan_hash: String,
    flight_hash: &'a str,
) -> Result<Report<'a>> {
    ensure!(
        plan.contract == PLAN
            && gold.contract == FLIGHT
            && w.contract == "phoenix.qps.residual-workload/v1",
        "contract mismatch"
    );
    ensure!(
        w.snapshot == gold.snapshot
            && w.snapshot == plan.snapshot
            && gold.workload_blake3 == workload_hash
            && plan.workload_blake3 == workload_hash
            && plan.flight_receipt_blake3 == flight_hash,
        "receipt identity mismatch"
    );
    ensure!(
        w.item_budget == gold.item_budget
            && w.byte_budget == gold.byte_budget
            && w.primary_depth == gold.primary_depth
            && plan.primary_depth == w.primary_depth
            && w.depths == [24, 32]
            && w.primary_depth == 32
            && w.item_budget == 24
            && w.byte_budget == 32768,
        "budget/depth mismatch"
    );
    ensure!(
        gold.cases.len() == plan.rows.len() && gold.cases.len() == w.queries.len(),
        "roster length mismatch"
    );
    let corpus = select::corpus(w)?;
    let mut rejected = Vec::new();
    let mut reports = Vec::with_capacity(w.depths.len());
    let all_witnessed = gold
        .cases
        .iter()
        .filter(|c| !c.witness_alternatives.is_empty())
        .count();
    let mut no_new_false_offers = true;
    for (slot, &depth) in w.depths.iter().enumerate() {
        let (mut qps, mut bm25f, mut runtime, mut rescue) = (
            Tally::default(),
            Tally::default(),
            Tally::default(),
            Tally::default(),
        );
        let (mut versus_qps, mut versus_bm25f, mut versus_runtime_rules) =
            (Changes::default(), Changes::default(), Changes::default());
        let mut cases = Vec::with_capacity(w.queries.len());
        let mut greedy_ns = Vec::with_capacity(w.queries.len() * select::REPS);
        let mut rescue_ns = Vec::with_capacity(greedy_ns.capacity());
        let mut admitted_witnessed = 0;
        let mut admitted_witnessed_budget_fit = 0;
        for ((q, c), pick) in w.queries.iter().zip(&gold.cases).zip(&plan.rows) {
            let id = &c.query_id;
            ensure!(
                id == &q.id && id == &pick.id && c.admission == pick.admission,
                "roster mismatch"
            );
            if c.admission != Admission::Admitted {
                ensure!(
                    c.depths.is_empty() && pick.depths.is_empty(),
                    "rejected question has deliveries"
                );
                if slot == 0 {
                    rejected.push((id.as_str(), c.admission, c.outcome));
                }
                continue;
            }
            ensure!(
                c.depths.len() == w.depths.len() && pick.depths.len() == w.depths.len(),
                "incomplete depth roster"
            );
            let actual = &c.depths[slot];
            let pick = &pick.depths[slot];
            ensure!(
                actual.requested_depth == depth
                    && pick.depth == depth
                    && pick.runtime_seed == actual.runtime_rules.delivery(),
                "saved menu or seed mismatch"
            );
            let valid = |d: &Delivery| {
                select::delivery_is_valid(d, &corpus, w.byte_budget, w.item_budget)
                    && d.text.iter().all(|id| actual.returned_menu.contains(id))
            };
            let evaluate = |d: &Delivery| {
                let complete = complete_set(&c.witness_alternatives, d);
                let sufficient_claim = select::sufficient_claim(q, &d.attachments, &corpus);
                Evaluation {
                    complete,
                    sufficient_claim,
                    false_sufficiency: sufficient_claim && !complete,
                }
            };
            let baseline = |arm: &Arm| -> Result<Evaluation> {
                let delivery = arm.delivery();
                ensure!(valid(&delivery), "invalid baseline delivery");
                let e = evaluate(&delivery);
                ensure!(
                    e == (Evaluation {
                        complete: arm.complete,
                        sufficient_claim: arm.sufficient_claim,
                        false_sufficiency: arm.false_sufficiency
                    }),
                    "baseline scoring mismatch"
                );
                Ok(e)
            };
            let (a, b, r) = (
                baseline(&actual.qps)?,
                baseline(&actual.bm25f)?,
                baseline(&actual.runtime_rules)?,
            );
            ensure!(valid(&pick.rescue), "invalid proposed delivery");
            let new_ids = pick
                .rescue
                .text
                .iter()
                .filter(|id| !pick.runtime_seed.text.contains(id))
                .copied();
            let dropped_ids = pick
                .runtime_seed
                .text
                .iter()
                .filter(|id| !pick.rescue.text.contains(id))
                .copied();
            ensure!(
                new_ids.eq(pick.added)
                    && dropped_ids.eq(pick.removed)
                    && (pick.added.is_some() || pick.rescue == pick.runtime_seed),
                "proposal exceeds one insertion/swap"
            );
            let s = evaluate(&pick.rescue);
            let witnessed = !c.witness_alternatives.is_empty();
            ensure!(
                witnessed || !(a.complete || b.complete || r.complete || s.complete),
                "unwitnessed question marked complete"
            );
            admitted_witnessed += usize::from(witnessed);
            admitted_witnessed_budget_fit += usize::from(witnessed && actual.fits_budget);
            qps.add(a);
            bm25f.add(b);
            runtime.add(r);
            rescue.add(s);
            versus_qps.add(id, a, s);
            versus_bm25f.add(id, b, s);
            versus_runtime_rules.add(id, r, s);
            no_new_false_offers &= !s.false_sufficiency
                || (a.false_sufficiency && b.false_sufficiency && r.false_sufficiency);
            ensure!(
                pick.runtime_greedy_ns.len() == select::REPS
                    && pick.rescue_total_ns.len() == select::REPS,
                "timing sample count mismatch"
            );
            greedy_ns.extend_from_slice(&pick.runtime_greedy_ns);
            rescue_ns.extend_from_slice(&pick.rescue_total_ns);
            cases.push(Row {
                id,
                outcome: c.outcome,
                pool_available: actual.witness_set_in_internal_pool,
                menu_available: actual.witness_set_in_returned_menu,
                budget_fit: actual.fits_budget,
                oracle_bytes: actual.minimum_bytes_at_item_budget,
                qps: a,
                bm25f: b,
                runtime_rules: r,
                rescue: s,
                added: pick.added,
                removed: pick.removed,
                original_bytes: pick.runtime_seed.bytes,
                rescue_bytes: pick.rescue.bytes,
            });
        }
        reports.push(DepthReport {
            depth,
            all_questions: w.queries.len(),
            admitted: cases.len(),
            all_witnessed,
            admitted_witnessed,
            admitted_witnessed_budget_fit,
            qps,
            bm25f,
            runtime_rules: runtime,
            rescue,
            versus_qps,
            versus_bm25f,
            versus_runtime_rules,
            runtime_greedy_timing: Latency::from_samples(&mut greedy_ns),
            rescue_total_timing: Latency::from_samples(&mut rescue_ns),
            cases,
        });
    }
    let primary = reports
        .iter()
        .find(|d| d.depth == w.primary_depth)
        .expect("bound primary");
    let target = |id| primary.cases.iter().find(|c| c.id == id);
    let q07 = target("q07").ok_or_else(|| anyhow::anyhow!("missing q07 development case"))?;
    let q10 = target("q10").ok_or_else(|| anyhow::anyhow!("missing q10 development case"))?;
    ensure!(
        q07.bm25f.complete
            && q07.budget_fit
            && q10.budget_fit
            && !q10.qps.complete
            && !q10.bm25f.complete
            && !q10.runtime_rules.complete,
        "not the intended development cases"
    );
    let screen = Screen {
        q07_kept: q07.rescue.complete,
        q10_recovered: q10.rescue.complete,
        no_baseline_complete_losses: reports.iter().all(|d| {
            d.versus_qps.losses.is_empty()
                && d.versus_bm25f.losses.is_empty()
                && d.versus_runtime_rules.losses.is_empty()
        }),
        no_new_false_offers,
    };
    let passed = screen.q07_kept
        && screen.q10_recovered
        && screen.no_baseline_complete_losses
        && screen.no_new_false_offers;
    Ok(Report {
        contract: "phoenix.qps.delivery-rescue-development/v1",
        disposition: if passed { "DEVELOPMENT_SCREEN_PASSED" } else { "DEVELOPMENT_RESCUE_NOT_DEMONSTRATED" },
        scope: "exposed Flight 01 menus, offline packing proxy; not confirmatory or production evidence",
        timing_profile: if cfg!(debug_assertions) { "debug diagnostic" } else { "optimized diagnostic" },
        plan_blake3: plan_hash, menus_blake3: &plan.menus_blake3, workload_blake3: workload_hash, flight_receipt_blake3: flight_hash,
        snapshot: &plan.snapshot, primary_depth: w.primary_depth, item_budget: w.item_budget, byte_budget: w.byte_budget,
        rejected, depth_reports: reports, screen,
    })
}

#[cfg(test)]
#[test]
fn accepts_a_complete_alternative_but_never_an_unattached_required_span() {
    let witness = |passage_id, requires_attachment| Witness {
        passage_id,
        requires_attachment,
    };
    let sets = vec![
        vec![witness(1, false), witness(2, false)],
        vec![witness(3, true)],
    ];
    let mut d = Delivery {
        text: vec![1, 3],
        attachments: vec![],
        bytes: 100,
    };
    assert!(!complete_set(&sets, &d));
    d.attachments.push(3);
    assert!(complete_set(&sets, &d));
    assert!(!complete_set(&[], &d));
}
