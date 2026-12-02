//! Exact forensic reproduction and failure-path autopsy of the four WILD-01 DEV_WILD false sufficiency offers.

use anyhow::{ensure, Result};
use phoenix_lexical_qps::SearchHit;
use phoenix_wild_01::benchmark::generate_all_splits;
use phoenix_wild_01::eval::{evaluate_system, IndexedWorkspace};
use phoenix_wild_01::schema::{
    Facts, Hints, Judgment, Kind, Locator, Outcome, Passage, Query, Shape, Validity, WildSplit,
    Witnesses, Workload, BYTE_BUDGET, INTERNAL_POOL_CAP, ITEM_BUDGET, PRIMARY_DEPTH,
    SHORTLIST_CAP,
};
use phoenix_wild_01::solver::{
    execute_hunter_query, CorpusGraphIndex, HunterConfig, RoleModelMode,
};
use serde::Serialize;

#[derive(Serialize)]
pub struct FalseOfferTrace {
    pub query_id: String,
    pub family: String,
    pub query_text: String,
    pub outcome: String,
    pub anchor_passage_id: u64,
    pub anchor_source: String,
    pub anchor_text_excerpt: String,
    pub collided_cohort_code: String,
    pub collided_neighbors: Vec<NeighborTrace>,
    pub returned_menu: Vec<u64>,
    pub emitted_order: Vec<u64>,
    pub sufficient_claim: bool,
    pub root_cause_stages: Vec<String>,
}

#[derive(Serialize)]
pub struct NeighborTrace {
    pub passage_id: u64,
    pub source: String,
    pub edge_kind: String,
    pub text_excerpt: String,
}

#[derive(Serialize)]
pub struct AutopsyReport {
    pub wild01_dev_false_offers_reproduced: usize,
    pub wild01_dev_query_ids: Vec<String>,
    pub traces: Vec<FalseOfferTrace>,
    pub minimal_counterexample_w1_false_offer: bool,
}

pub fn wild01_omega_config() -> HunterConfig {
    HunterConfig {
        id: "WH_Full_Omega".to_string(),
        description: "Unmodified WILD-01 WH_Full_Omega reference".to_string(),
        use_atomic_pack: true,
        prune_to_core: true,
        use_obligation_qps: true,
        use_temporal_authority: true,
        role_mode: RoleModelMode::Symbolic,
        use_set_cover: true,
        use_supersession_graph: true,
        use_kleene_gate: true,
        kleene_margin_tau: 0.85,
    }
}

fn excerpt(s: &str, max_len: usize) -> String {
    let line = s.lines().take(2).collect::<Vec<_>>().join(" | ");
    if line.len() <= max_len {
        line
    } else {
        format!("{}...", &line[..max_len])
    }
}

pub fn run_wild01_autopsy() -> Result<AutopsyReport> {
    let (_, dev, _) = generate_all_splits()?;
    let ws = IndexedWorkspace::build(&dev)?;
    let graph = CorpusGraphIndex::build(&dev.workload.passages);
    let cfg = wild01_omega_config();

    let mut scratch = ws.new_scratch();
    let mut hits_buf: Vec<SearchHit> = Vec::with_capacity(INTERNAL_POOL_CAP);

    let (ev, recs) = evaluate_system(&ws, &cfg.id, &cfg.description, 0, |q, depth| {
        execute_hunter_query(&cfg, &ws, &graph, q, depth, &mut scratch, &mut hits_buf)
    })?;

    let false_recs: Vec<_> = recs.iter().filter(|r| r.false_sufficiency).collect();
    ensure!(
        false_recs.len() == 4,
        "Expected exact reproduction of 4 WILD-01 DEV_WILD false sufficiency offers, got {}",
        false_recs.len()
    );

    let mut traces = Vec::new();
    let mut qids = Vec::new();

    for rec in &false_recs {
        qids.push(rec.query_id.clone());
        let q = dev
            .workload
            .queries
            .iter()
            .find(|x| x.id == rec.query_id)
            .unwrap();
        let exec = execute_hunter_query(
            &cfg,
            &ws,
            &graph,
            q,
            PRIMARY_DEPTH,
            &mut scratch,
            &mut hits_buf,
        )?;

        // Identify the Cohort-* anchor passage in emitted_order and inspect its spurious edges
        let anchor_id = exec.emitted_order[0];
        let anchor_p = ws.corpus[&anchor_id];
        let anchor_prof = &graph.profiles[&anchor_id];
        let cohort_code = anchor_prof
            .codes
            .iter()
            .find(|c| c.starts_with("Cohort-"))
            .cloned()
            .unwrap_or_default();

        let mut neighbors = Vec::new();
        if let Some(edges) = graph.edges.get(&anchor_id) {
            for &(nb, kind) in edges {
                let np = ws.corpus[&nb];
                neighbors.push(NeighborTrace {
                    passage_id: nb,
                    source: np.locator.source.clone(),
                    edge_kind: format!("{:?}", kind),
                    text_excerpt: excerpt(&np.text, 140),
                });
                if let Some(edges2) = graph.edges.get(&nb) {
                    for &(nb2, kind2) in edges2 {
                        if nb2 != anchor_id && !neighbors.iter().any(|x| x.passage_id == nb2) {
                            let np2 = ws.corpus[&nb2];
                            neighbors.push(NeighborTrace {
                                passage_id: nb2,
                                source: np2.locator.source.clone(),
                                edge_kind: format!("hop2:{:?}", kind2),
                                text_excerpt: excerpt(&np2.text, 140),
                            });
                        }
                    }
                }
            }
        }

        traces.push(FalseOfferTrace {
            query_id: q.id.clone(),
            family: q.family.clone(),
            query_text: q.text.clone(),
            outcome: format!("{:?}", rec.outcome),
            anchor_passage_id: anchor_id,
            anchor_source: anchor_p.locator.source.clone(),
            anchor_text_excerpt: excerpt(&anchor_p.text, 160),
            collided_cohort_code: cohort_code,
            collided_neighbors: neighbors,
            returned_menu: exec.returned_menu,
            emitted_order: exec.emitted_order,
            sufficient_claim: exec.sufficient_claim,
            root_cause_stages: vec![
                "1. Identifier generation modulo `(r_idx*4 + f_idx) % 8` produced identical `Cohort-{Prefix}-{f+1}4` in `R9_0x_q04` (partial snapshot) and `R5_0x_q04` (unrelated family & domain).".to_string(),
                "2. Unscoped `CorpusGraphIndex` linked `R9` Leg 1 -> `R5` Leg 2 -> `R5` Leg 3 via untyped `EdgeKind::CodeRef` without checking family/source namespace, domain compatibility, or `R9`'s 'pending downstream tier mapping' disclaimer.".to_string(),
                "3. Two-hop graph traversal + `search_groups_into` elevated `R5` Leg 2 & Leg 3 into the 32-item menu.".to_string(),
                "4. `SynthesisLeg2Bridge` and `SynthesisLeg3Terminal` matched purely on `Cohort-*` and `Tier-*` prefixes, ignoring mismatched `locator.source` family and mismatched domain.".to_string(),
                "5. `KleeneGate` asserted `sufficient_claim = true` because all three obligation booleans were true and scores exceeded `tau = 0.85`.".to_string(),
            ],
        });
    }

    // Minimal 3-passage chimera counterexample verifying W1 fails on minimal isolated trap
    let minimal_w1_fail = verify_minimal_chimera_counterexample(&cfg)?;
    let _ = ev;

    Ok(AutopsyReport {
        wild01_dev_false_offers_reproduced: false_recs.len(),
        wild01_dev_query_ids: qids,
        traces,
        minimal_counterexample_w1_false_offer: minimal_w1_fail,
    })
}

pub fn build_minimal_chimera_split() -> WildSplit {
    use std::collections::{BTreeMap, BTreeSet};
    let t0 = 1_767_225_600_000_i64;
    let mk_facts = |ents: Vec<&str>, code: &str| Facts {
        entities: ents.into_iter().map(String::from).collect(),
        validity: Some(Validity {
            from_ms: t0,
            to_ms: None,
        }),
        temporal_provenance: Some(phoenix_wild_01::schema::TemporalProvenance {
            reference: code.to_string(),
            source_time_ms: Some(t0),
            asserted_at_ms: Some(t0),
            observed_at_ms: Some(t0),
            occurrence: None,
        }),
    };
    let passages = vec![
        Passage {
            id: 1,
            locator: Locator {
                source: "org_alpha/registry/cohorts/fam_a".to_string(),
                version: "v1".to_string(),
                session: None,
                start_byte: 1000,
            },
            text: "[Cohort Registry | Alpha-Core-1]\nAlpha-Core-1 belongs to Cohort-Chimera-99 for shard placement, pending downstream tier mapping.\nPartial record; tier mapping absent from snapshot.".to_string(),
            attachment_bytes: 400,
            runtime: mk_facts(vec!["Alpha-Core-1", "Cohort-Chimera-99"], "Cohort-Chimera-99"),
            development: Facts::default(),
        },
        Passage {
            id: 2,
            locator: Locator {
                source: "org_beta/ledger/tiers/fam_b".to_string(),
                version: "v1".to_string(),
                session: None,
                start_byte: 2000,
            },
            text: "[Allocation Schedule | Cohort-Chimera-99]\nCohort rule: members of Cohort-Chimera-99 are assigned directly to Tier-Chimera-99 controls for egress throttling.".to_string(),
            attachment_bytes: 400,
            runtime: mk_facts(vec!["Cohort-Chimera-99", "Tier-Chimera-99"], "Tier-Chimera-99"),
            development: Facts::default(),
        },
        Passage {
            id: 3,
            locator: Locator {
                source: "org_beta/ops/exceptions/fam_b".to_string(),
                version: "v1".to_string(),
                session: None,
                start_byte: 3000,
            },
            text: "[Operations Exception | Tier-Chimera-99]\nDispatch rule: Tier-Chimera-99 permanently routes Beta-Sink-9 during failover windows.".to_string(),
            attachment_bytes: 400,
            runtime: mk_facts(vec!["Tier-Chimera-99", "Beta-Sink-9"], "POL-B99"),
            development: Facts::default(),
        },
    ];
    let queries = vec![Query {
        id: "min_chimera_q1".to_string(),
        family: "min_chimera_fam".to_string(),
        text: "Combining cohort membership and tier rules, what shard placement failover target governs Alpha-Core-1?".to_string(),
        shape: Shape::Other,
        hints: Hints {
            entity: Some("Alpha-Core-1".to_string()),
            source: None,
            session: None,
            as_of_ms: None,
        },
    }];
    let judgments = vec![Judgment {
        query_id: "min_chimera_q1".to_string(),
        outcome: Outcome::Insufficient,
        alternatives: Vec::new(),
        semantic_foils: Vec::new(),
    }];
    WildSplit {
        split: phoenix_wild_01::schema::SplitName::Dev,
        seed: 1,
        workload: Workload {
            contract: "phoenix.qps.residual-workload/v1".to_string(),
            snapshot: "min-chimera".to_string(),
            kind: Kind::Fixture,
            authorization_ref: None,
            depths: vec![24, 32],
            primary_depth: 32,
            item_budget: ITEM_BUDGET,
            byte_budget: BYTE_BUDGET,
            shortlist_cap: SHORTLIST_CAP,
            passages,
            queries,
        },
        witnesses: Witnesses {
            contract: "phoenix.qps.residual-witnesses/v1".to_string(),
            snapshot: "min-chimera".to_string(),
            adjudication_ref: "min-chimera-adj".to_string(),
            judgments,
        },
        query_meta: BTreeMap::new(),
        passage_meta: BTreeMap::new(),
        entity_vocab: BTreeSet::new(),
        template_vocab: BTreeSet::new(),
        source_vocab: BTreeSet::new(),
        family_vocab: BTreeSet::new(),
    }
}

fn verify_minimal_chimera_counterexample(cfg: &HunterConfig) -> Result<bool> {
    let split = build_minimal_chimera_split();
    let ws = IndexedWorkspace::build(&split)?;
    let graph = CorpusGraphIndex::build(&split.workload.passages);
    let mut scratch = ws.new_scratch();
    let mut hits = Vec::with_capacity(INTERNAL_POOL_CAP);
    let exec = execute_hunter_query(
        cfg,
        &ws,
        &graph,
        &split.workload.queries[0],
        PRIMARY_DEPTH,
        &mut scratch,
        &mut hits,
    )?;
    Ok(exec.sufficient_claim)
}
