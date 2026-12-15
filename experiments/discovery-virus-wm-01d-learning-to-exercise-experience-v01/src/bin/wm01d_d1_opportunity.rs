//! DV-WM-01D Stage D1-B: Learning Opportunity Atlas (`LO01..LO13`) & Operational Feature Schema.
//!
//! Runs strictly on `DA-ACQ` (`475`), `DA-CAL` (`163`), and `DA-REG` (`326` diagnostic-only).
//! `DA-SELECT` (`160`) is NOT loaded or touched in Stage D1-B.

use std::collections::BTreeMap;
use std::fmt::Write as _;
use std::fs;
use std::path::PathBuf;
use std::time::Instant;

use discovery_virus_wm_01d::acquisition::acquire_witness_relationships_fast;
use discovery_virus_wm_01d::demand_driven::{
    borrow_from_operational_doc, execute_demand_prepared, AttentionExpenditureLedger, DemandConfig,
    DemandScratchArena, RawSpanCountsSource,
};
use discovery_virus_wm_01d::exact_register::{ExactWitnessRegister, ExecutionMode};
use discovery_virus_wm_01d::json::Json;
use discovery_virus_wm_01d::kernel_m2::RecognitionDisposition;
use discovery_virus_wm_01d::lifecycle::{
    PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256,
};
use discovery_virus_wm_01d::sha256;
use discovery_virus_wm_01d::wm01d_eval::{
    load_frozen_runtime, load_partition, DA_ACQ_OP_PATH, DA_ACQ_SUP_PATH, DA_CAL_OP_PATH,
    DA_CAL_SUP_PATH, DA_REG_EV_PATH, DA_REG_OP_PATH, WM01D_ROOT,
};
use discovery_virus_wm_01d::wm01d_features::{
    propose_bounded_candidates_for_doc, D_CAND_BASE, D_REL_NULL, D_REL_PAIR, D_SIT_EVID,
    FEATURE_SCHEMA_ID,
};

#[derive(Default)]
struct OpportunityCounts {
    docs: usize,
    gold_entity_sup: usize,
    gold_type_sup: usize,
    p6_total_cands: usize,
    // Error / residual breakdown across gold_entity_sup + frozen verified joint FPs
    total_frozen_error_targets: usize,
    // LO01..LO13
    lo01_unproposed_p6: usize,
    lo02_proposed_rejected_or_bc1: usize,
    lo02_below_tau_exist: usize,
    lo02_bc1_pruned: usize,
    lo03_admitted_wrong_type: usize,
    lo04_wrong_ontology: usize,
    lo05_valid_witness_unacquired_by_dd4: usize,
    lo05_recoverable_by_dd3: usize,
    lo05_recoverable_by_bounded_prop: usize,
    lo06_acquired_wrong_identity_rel: usize,
    lo07_correct_rel_unreliable_witness: usize,
    lo08_correct_rel_good_witness_ignored: usize,
    lo09_harmful_evidence_exercised: usize,
    lo10_isolated_no_same_cluster_mention: usize,
    lo11_conflicting_same_surface_identities: usize,
    lo12_stopped_too_early_at2_or_cap: usize,
    lo13_boundary_or_deferral_interaction: usize,
    // Denominator matching Phase C's 819 / 1,675 admitted residuals on DA-REG
    admitted_joint_residuals: usize,
    admitted_residuals_dd4_unbridged: usize,
    admitted_residuals_bridged_by_bounded_prop: usize,
    admitted_residuals_same_cluster_exists_unproposed: usize,
}

impl OpportunityCounts {
    fn to_json(&self) -> Json {
        Json::obj()
            .put("docs", self.docs)
            .put("gold_entity_sup", self.gold_entity_sup)
            .put("gold_type_sup", self.gold_type_sup)
            .put("p6_total_cands", self.p6_total_cands)
            .put("total_frozen_error_targets", self.total_frozen_error_targets)
            .put("LO01_unproposed_by_p6", self.lo01_unproposed_p6)
            .put("LO02_proposed_rejected", self.lo02_proposed_rejected_or_bc1)
            .put("LO02_below_tau_exist", self.lo02_below_tau_exist)
            .put("LO02_bc1_pruned", self.lo02_bc1_pruned)
            .put("LO03_admitted_wrong_type", self.lo03_admitted_wrong_type)
            .put("LO04_wrong_ontology", self.lo04_wrong_ontology)
            .put("LO05_valid_witness_unacquired_by_dd4", self.lo05_valid_witness_unacquired_by_dd4)
            .put("LO05_recoverable_by_dd3", self.lo05_recoverable_by_dd3)
            .put("LO05_recoverable_by_bounded_prop", self.lo05_recoverable_by_bounded_prop)
            .put("LO06_acquired_wrong_identity_rel", self.lo06_acquired_wrong_identity_rel)
            .put("LO07_correct_rel_unreliable_witness", self.lo07_correct_rel_unreliable_witness)
            .put("LO08_correct_evidence_ignored", self.lo08_correct_rel_good_witness_ignored)
            .put("LO09_harmful_evidence_exercised", self.lo09_harmful_evidence_exercised)
            .put("LO10_isolated_no_same_cluster_witness", self.lo10_isolated_no_same_cluster_mention)
            .put("LO11_conflicting_identities", self.lo11_conflicting_same_surface_identities)
            .put("LO12_stopped_too_early", self.lo12_stopped_too_early_at2_or_cap)
            .put("LO13_boundary_or_deferral", self.lo13_boundary_or_deferral_interaction)
            .put("admitted_joint_residuals", self.admitted_joint_residuals)
            .put("admitted_residuals_dd4_unbridged", self.admitted_residuals_dd4_unbridged)
            .put(
                "admitted_residuals_bridged_by_bounded_prop",
                self.admitted_residuals_bridged_by_bounded_prop,
            )
            .put(
                "admitted_residuals_same_cluster_unproposed_even_bounded",
                self.admitted_residuals_same_cluster_exists_unproposed,
            )
    }
}

fn analyze_partition(
    part: &discovery_virus_wm_01d::wm01d_eval::LoadedPartition,
    cap: &discovery_virus_wm_01d::head_abi::ComposedCapsule,
) -> OpportunityCounts {
    let mut c = OpportunityCounts {
        docs: part.op_docs.len(),
        ..Default::default()
    };
    let mut arena = DemandScratchArena::new();
    let cfg_dd4 = DemandConfig::dd4_narrow_aq0_aq2_aq7(ExecutionMode::OfflineSymmetric);
    let cfg_dd3 = DemandConfig::dd3_cap3_exact(ExecutionMode::OfflineSymmetric);
    let reg_cfg_dd4 = cfg_dd4.reg_cfg;

    for (doc, truth) in part.op_docs.iter().zip(part.truths.iter()) {
        c.p6_total_cands += doc.candidates.len();

        // Map spans -> truth metadata
        let mut span_to_truth: BTreeMap<(u32, u32), usize> = BTreeMap::new();
        for (oi, o) in truth.occurrences.iter().enumerate() {
            let key = (o.start_byte, o.end_byte);
            match span_to_truth.get(&key) {
                Some(&prev) if truth.occurrences[prev].entity_sup && !o.entity_sup => {}
                _ => {
                    span_to_truth.insert(key, oi);
                }
            }
        }
        let mut span_to_cand: BTreeMap<(u32, u32), usize> = BTreeMap::new();
        for (ci, cand) in doc.candidates.iter().enumerate() {
            span_to_cand.insert((cand.start_byte, cand.end_byte), ci);
        }

        // Cluster map of P6 spans
        let mut cluster_to_cands: BTreeMap<&str, Vec<usize>> = BTreeMap::new();
        for (ci, cand) in doc.candidates.iter().enumerate() {
            if let Some(&oi) = span_to_truth.get(&(cand.start_byte, cand.end_byte)) {
                if let Some(ref cid) = truth.occurrences[oi].cluster_id {
                    cluster_to_cands.entry(cid.as_str()).or_default().push(ci);
                }
            }
        }

        // Run DD4 and DD3 on DemandScratchArena to compare decisions & stopping
        let mut l4 = AttentionExpenditureLedger::default();
        let ws4 = borrow_from_operational_doc(doc, &mut arena).unwrap();
        let _ = execute_demand_prepared(
            &ws4,
            cap,
            true,
            &cfg_dd4,
            RawSpanCountsSource::OperationalCandidates(&doc.candidates),
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            &mut arena,
            &mut l4,
        )
        .unwrap();
        let decs_dd4: BTreeMap<usize, _> = arena
            .decisions
            .iter()
            .map(|d| (d.cand_idx as usize, *d))
            .collect();
        arena.reset();

        let mut l3 = AttentionExpenditureLedger::default();
        let ws3 = borrow_from_operational_doc(doc, &mut arena).unwrap();
        let _ = execute_demand_prepared(
            &ws3,
            cap,
            true,
            &cfg_dd3,
            RawSpanCountsSource::OperationalCandidates(&doc.candidates),
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            &mut arena,
            &mut l3,
        )
        .unwrap();
        let decs_dd3: BTreeMap<usize, _> = arena
            .decisions
            .iter()
            .map(|d| (d.cand_idx as usize, *d))
            .collect();
        arena.reset();

        // Build full register once per doc for witness-level inspection under DD4 & DD3
        let (rels_4_all, _) = acquire_witness_relationships_fast(
            doc,
            &reg_cfg_dd4.acq_cfg,
            reg_cfg_dd4.min_witness_q,
            true,
        );
        let (rels_3_all, _) = acquire_witness_relationships_fast(
            doc,
            &cfg_dd3.reg_cfg.acq_cfg,
            cfg_dd3.reg_cfg.min_witness_q,
            true,
        );
        let mut reg_dd4 = ExactWitnessRegister::new(reg_cfg_dd4);
        reg_dd4.load_relationships(&rels_4_all);
        for cand in &doc.candidates {
            reg_dd4.write_frozen_witness(cand);
        }
        let mut reg_dd3 = ExactWitnessRegister::new(cfg_dd3.reg_cfg);
        reg_dd3.load_relationships(&rels_3_all);
        for cand in &doc.candidates {
            reg_dd3.write_frozen_witness(cand);
        }

        // Bounded learned proposals (`P_learned`, <= 24 per target)
        let bounded_props =
            propose_bounded_candidates_for_doc(doc, ExecutionMode::OfflineSymmetric, true, 24);

        // 1. Check all gold occurrences for LO01..LO04
        for o in &truth.occurrences {
            if !o.entity_sup {
                continue;
            }
            c.gold_entity_sup += 1;
            if o.type_sup && o.mapped_type.is_some() {
                c.gold_type_sup += 1;
            }
            let Some(&ci) = span_to_cand.get(&(o.start_byte, o.end_byte)) else {
                c.lo01_unproposed_p6 += 1;
                c.total_frozen_error_targets += 1;
                continue;
            };
            let cand = &doc.candidates[ci];
            if !cand.admitted_post_bc1 {
                c.lo02_proposed_rejected_or_bc1 += 1;
                if cand.bc1_suppressed {
                    c.lo02_bc1_pruned += 1;
                } else {
                    c.lo02_below_tau_exist += 1;
                }
                c.total_frozen_error_targets += 1;
                continue;
            }

            // Admitted entity: check frozen error vs gold truth
            let is_frozen_err = if o.type_sup && o.mapped_type.is_some() {
                cand.frozen_disposition != RecognitionDisposition::EntityTyped(o.mapped_type.unwrap())
            } else {
                false
            };
            if is_frozen_err {
                c.total_frozen_error_targets += 1;
                match cand.frozen_disposition {
                    RecognitionDisposition::EntityOutOfOntology => c.lo04_wrong_ontology += 1,
                    RecognitionDisposition::EntityTypeUnknown => {
                        c.lo13_boundary_or_deferral_interaction += 1;
                    }
                    RecognitionDisposition::EntityTyped(_) => c.lo03_admitted_wrong_type += 1,
                    _ => {}
                }
            }
        }

        // 2. Inspect ALL admitted_post_bc1 residuals (both missed typed gold & verified typed FPs)
        // matching Phase C's admitted residual denominator!
        let mut gold_spans_set: Vec<(u32, u32)> = truth
            .occurrences
            .iter()
            .filter(|o| o.entity_sup)
            .map(|o| (o.start_byte, o.end_byte))
            .collect();

        for (ci, cand) in doc.candidates.iter().enumerate() {
            if !cand.admitted_post_bc1 {
                continue;
            }
            let opt_o = span_to_truth
                .get(&(cand.start_byte, cand.end_byte))
                .map(|&oi| &truth.occurrences[oi]);
            let overlaps = gold_spans_set.iter().any(|&(gs, ge)| {
                (cand.start_byte, cand.end_byte) != (gs, ge)
                    && cand.start_byte < ge
                    && gs < cand.end_byte
            });

            // Determine whether this admitted candidate is an error under joint supported-type contract (or OOO error)
            let is_admitted_residual = match opt_o {
                Some(o) if o.entity_sup && o.type_sup && o.mapped_type.is_some() => {
                    cand.frozen_disposition
                        != RecognitionDisposition::EntityTyped(o.mapped_type.unwrap())
                }
                Some(o) if !o.entity_sup => cand.frozen_disposition.is_admitted_entity(),
                Some(o) if o.entity_sup && !o.type_sup => {
                    matches!(cand.frozen_disposition, RecognitionDisposition::EntityTyped(_))
                }
                None => {
                    if truth.partially_annotated && !overlaps {
                        false
                    } else {
                        matches!(cand.frozen_disposition, RecognitionDisposition::EntityTyped(_))
                    }
                }
                _ => false,
            };
            if !is_admitted_residual {
                continue;
            }
            c.admitted_joint_residuals += 1;

            let bundle4 = reg_dd4.read_eligible_witnesses(cand);
            let bundle3 = reg_dd3.read_eligible_witnesses(cand);
            let dec4 = decs_dd4.get(&ci);
            let dd4_applied = dec4.is_some_and(|d| d.g_entity > 0.0);

            // Did DD4 get any operational witness?
            let has_dd4_bridge =
                rels_4_all.iter().any(|r| r.target_cand_idx == ci) || !bundle4.witnesses.is_empty();
            let has_dd3_bridge =
                rels_3_all.iter().any(|r| r.target_cand_idx == ci) || !bundle3.witnesses.is_empty();
            let my_cid = opt_o.and_then(|o| o.cluster_id.as_deref());

            let same_cluster_p6_others: Vec<usize> = my_cid
                .and_then(|cid| cluster_to_cands.get(cid))
                .map(|list| {
                    list.iter()
                        .copied()
                        .filter(|&wci| {
                            wci != ci
                                && doc.candidates[wci].admitted_post_bc1
                                && !(doc.candidates[wci].start_byte < cand.end_byte
                                    && cand.start_byte < doc.candidates[wci].end_byte)
                        })
                        .collect()
                })
                .unwrap_or_default();

            let mut same_cluster_acquired_4 = false;
            let mut wrong_cluster_acquired_4 = false;
            let mut reliable_same_cluster_4 = false;
            for rw in &bundle4.witnesses {
                let w_cid = span_to_truth
                    .get(&(rw.witness.start_byte, rw.witness.end_byte))
                    .and_then(|&woi| truth.occurrences[woi].cluster_id.as_deref());
                if my_cid.is_some() && w_cid == my_cid {
                    same_cluster_acquired_4 = true;
                    // Check if witness's frozen prediction matches target gold type!
                    if let Some(o) = opt_o {
                        if o.type_sup && o.mapped_type.is_some() {
                            if rw.witness.frozen_disposition
                                == RecognitionDisposition::EntityTyped(o.mapped_type.unwrap())
                            {
                                reliable_same_cluster_4 = true;
                            }
                        }
                    }
                } else {
                    wrong_cluster_acquired_4 = true;
                }
            }

            if !has_dd4_bridge {
                c.admitted_residuals_dd4_unbridged += 1;
                let prop_hits = &bounded_props[ci];
                let prop_hits_same_cluster = my_cid.is_some_and(|cid| {
                    prop_hits.iter().any(|&(wci, _)| same_cluster_p6_others.contains(&wci))
                });
                if !same_cluster_p6_others.is_empty() {
                    c.lo05_valid_witness_unacquired_by_dd4 += 1;
                    if has_dd3_bridge {
                        c.lo05_recoverable_by_dd3 += 1;
                    }
                    if prop_hits_same_cluster {
                        c.lo05_recoverable_by_bounded_prop += 1;
                        c.admitted_residuals_bridged_by_bounded_prop += 1;
                    } else {
                        c.admitted_residuals_same_cluster_exists_unproposed += 1;
                    }
                } else {
                    c.lo10_isolated_no_same_cluster_mention += 1;
                    if !prop_hits.is_empty() {
                        c.admitted_residuals_bridged_by_bounded_prop += 1;
                    }
                }
            } else {
                if !same_cluster_acquired_4 && wrong_cluster_acquired_4 {
                    c.lo06_acquired_wrong_identity_rel += 1;
                } else if same_cluster_acquired_4 && !reliable_same_cluster_4 {
                    c.lo07_correct_rel_unreliable_witness += 1;
                } else if same_cluster_acquired_4 && reliable_same_cluster_4 && !dd4_applied {
                    c.lo08_correct_rel_good_witness_ignored += 1;
                }
                if dd4_applied {
                    if let Some(d4) = dec4 {
                        if let Some(o) = opt_o {
                            if o.type_sup
                                && o.mapped_type.is_some()
                                && cand.frozen_disposition
                                    == RecognitionDisposition::EntityTyped(o.mapped_type.unwrap())
                                && d4.post_disposition != cand.frozen_disposition
                            {
                                c.lo09_harmful_evidence_exercised += 1;
                            }
                        }
                    }
                }
                if bundle4.has_aq7_conflict || bundle4.competing_hypotheses.len() >= 2 {
                    c.lo11_conflicting_same_surface_identities += 1;
                }
                if !has_dd4_bridge && has_dd3_bridge {
                    c.lo12_stopped_too_early_at2_or_cap += 1;
                } else if let Some(d3) = decs_dd3.get(&ci) {
                    if let Some(d4) = dec4 {
                        if d3.post_disposition != d4.post_disposition {
                            c.lo12_stopped_too_early_at2_or_cap += 1;
                        }
                    }
                }
            }
        }
    }
    c
}

fn main() -> Result<(), String> {
    let t0 = Instant::now();
    let rt = load_frozen_runtime()?;
    let acq = load_partition("DA-ACQ", DA_ACQ_OP_PATH, DA_ACQ_SUP_PATH, &rt)?;
    let cal = load_partition("DA-CAL", DA_CAL_OP_PATH, DA_CAL_SUP_PATH, &rt)?;
    let reg = load_partition("DA-REG", DA_REG_OP_PATH, DA_REG_EV_PATH, &rt)?;
    println!(
        "[D1-B] Loaded ACQ={} (quar={}), CAL={} (quar={}), REG={} in {:.2}s",
        acq.op_docs.len(),
        acq.quarantined_count,
        cal.op_docs.len(),
        cal.quarantined_count,
        reg.op_docs.len(),
        t0.elapsed().as_secs_f64()
    );

    let occ_acq = analyze_partition(&acq, &rt.cap);
    let occ_cal = analyze_partition(&cal, &rt.cap);
    let occ_reg = analyze_partition(&reg, &rt.cap);

    let root = PathBuf::from(WM01D_ROOT);
    let schema_json = Json::obj()
        .put("contract", "wm01d.operational-feature-schema/v1")
        .put("schema_id", FEATURE_SCHEMA_ID)
        .put("d_cand_base", D_CAND_BASE)
        .put("d_sit_evid", D_SIT_EVID)
        .put("d_rel_pair", D_REL_PAIR)
        .put("d_rel_null", D_REL_NULL)
        .put("zero_evidence_identity_rule", "witnesses.is_empty() => sit[0..18] identically 0.0; only sit[18..20] carry observable regime stats")
        .put("causal_invariance_rule", "ExecutionMode::CausalPrefixOnly uses strict prefix-only [0..i) bucket counts, prior-only regime accumulators, and prefix-only candidate proposals")
        .put("prohibited_features", Json::Arr(vec![
            Json::from("document_id"),
            Json::from("source_id"),
            Json::from("gold_labels"),
            Json::from("cluster_id"),
            Json::from("future_tokens_or_suffix_counts_in_causal"),
        ]));
    let schema_str = schema_json.pretty();
    let schema_sha = sha256::digest_hex(schema_str.as_bytes());
    fs::write(root.join("manifests").join("OPERATIONAL-FEATURE-SCHEMA.json"), &schema_str)
        .map_err(|e| e.to_string())?;

    let decomp_json = Json::obj()
        .put("contract", "wm01d.residual-accessibility-decomposition/v1")
        .put("feature_schema_id", FEATURE_SCHEMA_ID)
        .put("feature_schema_sha256", schema_sha)
        .put("da_select_untouched", true)
        .put("DA_ACQ_475", occ_acq.to_json())
        .put("DA_CAL_163", occ_cal.to_json())
        .put("DA_REG_326_diagnostic_only", occ_reg.to_json());
    fs::write(
        root.join("receipts").join("RESIDUAL-ACCESSIBILITY-DECOMPOSITION.json"),
        decomp_json.pretty(),
    )
    .map_err(|e| e.to_string())?;

    let mut md = String::new();
    writeln!(md, "# Learning Opportunity Atlas (`Stage D1-B` · `LO01..LO13`)\n").unwrap();
    writeln!(md, "- **Populations Audited:** `DA-ACQ` (`475` clean docs), `DA-CAL` (`163` clean docs), and `DA-REG` (`326` exposed regression docs). `DA-SELECT` (`160`) remains strictly unopened.\n").unwrap();
    writeln!(md, "## 1. `LO01..LO13` Opportunity Breakdown\n").unwrap();
    writeln!(md, "| Family / Quantity | `DA-ACQ (475)` | `DA-CAL (163)` | `DA-REG (326, Diag)` |").unwrap();
    writeln!(md, "| :--- | ---: | ---: | ---: |").unwrap();
    let rows = [
        ("Gold `entity_sup` occurrences", occ_acq.gold_entity_sup, occ_cal.gold_entity_sup, occ_reg.gold_entity_sup),
        ("Gold `type_sup` (`K=4`) occurrences", occ_acq.gold_type_sup, occ_cal.gold_type_sup, occ_reg.gold_type_sup),
        ("Total `P6` candidate spans", occ_acq.p6_total_cands, occ_cal.p6_total_cands, occ_reg.p6_total_cands),
        ("`LO01` Gold unproposed by frozen `P6`", occ_acq.lo01_unproposed_p6, occ_cal.lo01_unproposed_p6, occ_reg.lo01_unproposed_p6),
        ("`LO02` Gold rejected (`q < tau_exist` or `BC1`)", occ_acq.lo02_proposed_rejected_or_bc1, occ_cal.lo02_proposed_rejected_or_bc1, occ_reg.lo02_proposed_rejected_or_bc1),
        ("`LO03` Admitted gold wrong supported type", occ_acq.lo03_admitted_wrong_type, occ_cal.lo03_admitted_wrong_type, occ_reg.lo03_admitted_wrong_type),
        ("`LO04` Admitted gold wrong ontology (`OOO`)", occ_acq.lo04_wrong_ontology, occ_cal.lo04_wrong_ontology, occ_reg.lo04_wrong_ontology),
        ("Admitted joint residuals (missed gold + verified FP)", occ_acq.admitted_joint_residuals, occ_cal.admitted_joint_residuals, occ_reg.admitted_joint_residuals),
        ("— Unbridged under deterministic `DD4` (`LO05+LO10`)", occ_acq.admitted_residuals_dd4_unbridged, occ_cal.admitted_residuals_dd4_unbridged, occ_reg.admitted_residuals_dd4_unbridged),
        ("`LO05` Same-cluster P6 witness exists, unacquired by `DD4`", occ_acq.lo05_valid_witness_unacquired_by_dd4, occ_cal.lo05_valid_witness_unacquired_by_dd4, occ_reg.lo05_valid_witness_unacquired_by_dd4),
        ("— Recoverable by `DD3` (`AQ1/AQ3/AQ5/AQ6`)", occ_acq.lo05_recoverable_by_dd3, occ_cal.lo05_recoverable_by_dd3, occ_reg.lo05_recoverable_by_dd3),
        ("— Recoverable by bounded `P_learned` (`<=24` shortlist)", occ_acq.lo05_recoverable_by_bounded_prop, occ_cal.lo05_recoverable_by_bounded_prop, occ_reg.lo05_recoverable_by_bounded_prop),
        ("`LO10` Isolated singleton (no admitted same-cluster witness)", occ_acq.lo10_isolated_no_same_cluster_mention, occ_cal.lo10_isolated_no_same_cluster_mention, occ_reg.lo10_isolated_no_same_cluster_mention),
        ("`LO06` Witness acquired, wrong cluster/identity", occ_acq.lo06_acquired_wrong_identity_rel, occ_cal.lo06_acquired_wrong_identity_rel, occ_reg.lo06_acquired_wrong_identity_rel),
        ("`LO07` Correct identity witness, unreliable value", occ_acq.lo07_correct_rel_unreliable_witness, occ_cal.lo07_correct_rel_unreliable_witness, occ_reg.lo07_correct_rel_unreliable_witness),
        ("`LO08` Correct reliable witness ignored (`g=0`)", occ_acq.lo08_correct_rel_good_witness_ignored, occ_cal.lo08_correct_rel_good_witness_ignored, occ_reg.lo08_correct_rel_good_witness_ignored),
        ("`LO09` Harmful evidence exercised (damage)", occ_acq.lo09_harmful_evidence_exercised, occ_cal.lo09_harmful_evidence_exercised, occ_reg.lo09_harmful_evidence_exercised),
        ("`LO11` Competing surface identities (`AQ7` / >=2 hyp)", occ_acq.lo11_conflicting_same_surface_identities, occ_cal.lo11_conflicting_same_surface_identities, occ_reg.lo11_conflicting_same_surface_identities),
        ("`LO12` Stopped / pruned difference (`DD4` vs `DD3`)", occ_acq.lo12_stopped_too_early_at2_or_cap, occ_cal.lo12_stopped_too_early_at2_or_cap, occ_reg.lo12_stopped_too_early_at2_or_cap),
        ("`LO13` Official deferral (`EntityTypeUnknown`)", occ_acq.lo13_boundary_or_deferral_interaction, occ_cal.lo13_boundary_or_deferral_interaction, occ_reg.lo13_boundary_or_deferral_interaction),
    ];
    for (name, a, b, g) in rows {
        writeln!(md, "| {name} | {a} | {b} | {g} |").unwrap();
    }
    fs::write(root.join("reports").join("LEARNING-OPPORTUNITY-ATLAS.md"), &md)
        .map_err(|e| e.to_string())?;
    println!("[D1-B] Opportunity Atlas complete in {:.2}s!", t0.elapsed().as_secs_f64());
    Ok(())
}
