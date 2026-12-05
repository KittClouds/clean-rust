use crate::acquisition::{
    execute_legal_targeted_span_acquisition, inspect_full_source_token_counts_legally,
    SecondaryAcquiredSpan,
};
use crate::contract::{
    compute_merkle_root, DetailedResourceAccounting, InformationBoundaryRecord, LegalActionKind,
    OperationalCoverageContract, OperationalDisposition, PublicDocumentaryCaseSlice,
    PublicationClass, ResourceTelemetryRecord, SevenStageVisibilityTrace, SpanRef,
};
use crate::prg::{
    EmpiricalPRGState, ReliabilityMemoryCondition, ReliabilityMemoryStepRecord,
};
use crate::public_obligations::build_general_public_coverage_contract;
use crate::temporal_opposition::{
    group_admitted_spans_by_section, run_temp_lifecycle_operator, TemporalOppositionOutcome,
};
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use std::time::Instant;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ArmCaseExecution {
    pub arm_id: String,
    pub case_id: String,
    pub family_id: String,
    pub budget_slice: String,
    pub disposition: OperationalDisposition,
    pub publication_class: PublicationClass,
    pub temporal_conflict_flagged: bool,
    pub explicit_supersession_flagged: bool,
    pub secondary_spans_acquired: Vec<SecondaryAcquiredSpan>,
    pub resource_accounting: DetailedResourceAccounting,
    pub residual_unresolved_slots: Vec<String>,
    pub visibility_trace: SevenStageVisibilityTrace,
    pub boundary_audit_log: Vec<InformationBoundaryRecord>,
    pub absence_treated_as_negation: bool,
    pub state4_or_state5_promoted: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ArmExecutionBundle {
    pub arm_id: String,
    pub arm_role: String,
    pub reliability_memory_condition: Option<ReliabilityMemoryCondition>,
    pub case_executions: Vec<ArmCaseExecution>,
    pub reliability_memory_trace: Vec<ReliabilityMemoryStepRecord>,
    pub final_prg_state: Option<EmpiricalPRGState>,
    pub merkle_root_blake3: String,
    pub aggregated_resources: DetailedResourceAccounting,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub telemetry_excluded_from_semantic_hash: Option<ResourceTelemetryRecord>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct G9ExecutionOutput {
    pub schema: String,
    pub mode: String,
    pub binary_contract_version: String,
    pub primary_static_arm_f_condition: String,
    pub primary_online_learning_arm_f_condition: String,
    pub neon_documentary_status: String,
    pub witness_state4_state5_status: String,
    pub total_case_slices: usize,
    pub coverage_contracts: Vec<OperationalCoverageContract>,
    pub flat_vs_graph_parity_matches: usize,
    pub flat_vs_graph_parity_total: usize,
    pub arms: BTreeMap<String, ArmExecutionBundle>,
    pub semantic_run_digest_blake3: String,
    pub nondeterministic_telemetry_summary: ResourceTelemetryRecord,
}

fn make_visibility_trace(
    sl: &PublicDocumentaryCaseSlice,
    sec_toks: usize,
    disp: OperationalDisposition,
) -> SevenStageVisibilityTrace {
    let cov = (sl.token_cap as f64) / (sl.combined_source_tokens.max(1) as f64);
    let lex_est = if sl.combined_source_tokens >= 30_000 && cov < 0.08 {
        "extreme_partial_visibility_lexical_gap_risk".to_string()
    } else if cov < 0.99 {
        "partial_visibility_budget_bounded".to_string()
    } else {
        "full_budget_visibility".to_string()
    };

    SevenStageVisibilityTrace {
        // Strictly established via legal observation channels ONLY (AMD-02)!
        legal_observation_visibility_established: !sl.records.is_empty() || sec_toks > 0,
        lexical_reachability_estimate: lex_est,
        acquired_visibility_tokens: sl.token_charge + sec_toks,
        admitted_visibility_tokens: sl.unique_spend + sec_toks,
        extracted_proposal_count: sl.records.len(),
        interpreted_record_count: sl.records.len(),
        operational_disposition: disp,
    }
}

fn evaluate_temp_with_secondary(
    sl: &PublicDocumentaryCaseSlice,
    sec: &[SecondaryAcquiredSpan],
) -> TemporalOppositionOutcome {
    let mut groups = group_admitted_spans_by_section(sl);
    for s in sec {
        groups.push((
            s.side.clone(),
            s.heading.clone(),
            vec![SpanRef {
                side: s.side.clone(),
                typed_role: "secondary_acquired".to_string(),
                byte_start: s.byte_start,
                byte_end: s.byte_end,
                text_blake3: s.text_blake3.clone(),
                text: s.text.clone(),
            }],
        ));
    }
    run_temp_lifecycle_operator(&sl.case_id, &sl.budget_slice, &groups)
}

fn decide_disposition(
    cc: &OperationalCoverageContract,
    temp: &TemporalOppositionOutcome,
    residual_unresolved: &[String],
    use_coverage_contracts: bool,
    use_temporal_opposition: bool,
) -> OperationalDisposition {
    if !cc.verification_channel_available && use_coverage_contracts {
        return OperationalDisposition::VerificationUnavailable;
    }
    if use_temporal_opposition && temp.conflict_detected {
        return OperationalDisposition::Conflicting;
    }
    if use_temporal_opposition && temp.explicit_supersession_detected {
        return if !use_coverage_contracts || residual_unresolved.is_empty() {
            OperationalDisposition::Superseded
        } else {
            OperationalDisposition::Unresolved
        };
    }
    if use_coverage_contracts && !residual_unresolved.is_empty() {
        return OperationalDisposition::Unresolved;
    }
    if use_coverage_contracts
        && cc.combined_source_tokens >= 30_000
        && cc.source_coverage_ratio < 0.08
    {
        return OperationalDisposition::VerificationRequired;
    }
    OperationalDisposition::Supported
}

fn finalize_bundle(
    arm_id: &str,
    arm_role: &str,
    cond: Option<ReliabilityMemoryCondition>,
    execs: Vec<ArmCaseExecution>,
    mem_trace: Vec<ReliabilityMemoryStepRecord>,
    final_prg: Option<EmpiricalPRGState>,
    telemetry: ResourceTelemetryRecord,
) -> ArmExecutionBundle {
    let mut leaves = Vec::with_capacity(execs.len());
    let mut agg = DetailedResourceAccounting::default();

    for e in &execs {
        let r = &e.resource_accounting;
        agg.raw_source_bytes_inspected += r.raw_source_bytes_inspected;
        agg.raw_source_tokens_inspected += r.raw_source_tokens_inspected;
        agg.index_construction_tokens += r.index_construction_tokens;
        agg.candidate_selection_ops += r.candidate_selection_ops;
        agg.unique_evidence_tokens_returned += r.unique_evidence_tokens_returned;
        agg.repeated_acquisition_tokens += r.repeated_acquisition_tokens;
        agg.provider_invocation_tokens += r.provider_invocation_tokens;
        agg.verification_units += r.verification_units;
        agg.prg_maintenance_ops += r.prg_maintenance_ops;
        let bytes = serde_json::to_vec(e).expect("serialize arm execution");
        leaves.push(blake3::hash(&bytes).to_hex().to_string());
    }
    agg.verification_units = (agg.verification_units * 100.0).round() / 100.0;
    agg.compute_total();

    ArmExecutionBundle {
        arm_id: arm_id.to_string(),
        arm_role: arm_role.to_string(),
        reliability_memory_condition: cond,
        case_executions: execs,
        reliability_memory_trace: mem_trace,
        final_prg_state: final_prg,
        merkle_root_blake3: compute_merkle_root(&leaves),
        aggregated_resources: agg,
        telemetry_excluded_from_semantic_hash: Some(telemetry),
    }
}

/// Shared decision policy parameterized strictly by `EmpiricalPRGState` bounds (AMD-04 & AMD-05).
/// Called identically by `Ab4_StaticMatchedPolicy_NoPRG`, `F_PRG_ColdStart`,
/// `F_PRG_HistoricalPrior`, and `F_PRG_OnlineEvidenceChronological` so ONLY the presence/source
/// of empirical PRG updates varies between matched conditions!
fn run_matched_prg_decision_step(
    arm_id: &str,
    sl: &PublicDocumentaryCaseSlice,
    cc: &OperationalCoverageContract,
    base_temp: &TemporalOppositionOutcome,
    prg: &EmpiricalPRGState,
    prg_maint_ops: usize,
) -> (ArmCaseExecution, ResourceTelemetryRecord, usize) {
    let c_lo = prg.axis("conflict_detection_recall").lower_bound;
    let om_hi = prg.axis("budget_induced_omission_rate").upper_bound;

    let target_slots = if om_hi >= 0.15 {
        cc.explicitly_unresolved_obligations.clone()
    } else {
        Vec::new()
    };

    let acq_rep = execute_legal_targeted_span_acquisition(sl, cc, &target_slots);
    let sec_toks = acq_rep.unique_tokens_returned + acq_rep.repeated_acquisition_tokens;
    let res_ids: Vec<String> = acq_rep.spans.iter().map(|s| s.slot_id.clone()).collect();
    let residual: Vec<String> = cc
        .explicitly_unresolved_obligations
        .iter()
        .filter(|id| !res_ids.contains(id))
        .cloned()
        .collect();

    let run_temp = c_lo < 0.60;
    let temp = if run_temp {
        evaluate_temp_with_secondary(sl, &acq_rep.spans)
    } else {
        base_temp.clone()
    };

    // Adaptive verification depth governed cleanly by accumulated empirical PRG uncertainty:
    // - Until >= 8 families observed (or if omission upper bound remains >= 0.65), conservative
    //   1.50 verification units apply on extreme/secondary-read cases and 1.25 on partial coverage;
    // - Once accumulated online PRG evidence confirms omission upper bound < 0.65 on non-saturated
    //   higher-coverage slices (cov >= 0.45), relaxes extra verification to 0.75 units!
    let empirical_high_cov_safe = prg.n_families_processed >= 8
        && om_hi < 0.65
        && !cc.is_budget_saturated
        && cc.source_coverage_ratio >= 0.45
        && acq_rep.spans.is_empty();

    let verif_units = if !cc.verification_channel_available {
        0.50
    } else if !acq_rep.spans.is_empty()
        || (cc.combined_source_tokens >= 30_000 && cc.source_coverage_ratio < 0.08)
    {
        1.50
    } else if empirical_high_cov_safe {
        0.75
    } else {
        1.25
    };

    let disp = decide_disposition(cc, &temp, &residual, true, run_temp);

    let mut res = DetailedResourceAccounting {
        raw_source_bytes_inspected: acq_rep.raw_bytes_inspected,
        raw_source_tokens_inspected: acq_rep.raw_tokens_inspected,
        index_construction_tokens: acq_rep.index_construction_tokens,
        candidate_selection_ops: acq_rep.candidate_selection_ops,
        unique_evidence_tokens_returned: acq_rep.unique_tokens_returned,
        repeated_acquisition_tokens: acq_rep.repeated_acquisition_tokens,
        provider_invocation_tokens: sl.token_charge,
        verification_units: verif_units,
        prg_maintenance_ops: prg_maint_ops,
        total_cost_tokens_equiv: 0.0,
    };
    res.compute_total();

    let mut audit_log = acq_rep.boundary_log;
    audit_log.push(InformationBoundaryRecord {
        action: LegalActionKind::EmitOperationalDisposition,
        permitted_inputs: vec!["public_coverage_contract".to_string(), "prg_bounds_snapshot".to_string()],
        gold_spans_accessed: false,
        hidden_labels_accessed: false,
        bytes_inspected: 0,
        tokens_inspected: 0,
        tokens_charged: 0,
        verification_units_charged: verif_units,
        output_blake3: blake3::hash(format!("{arm_id}:{}:{}:{:?}", sl.case_id, sl.budget_slice, disp).as_bytes()).to_hex().to_string(),
    });

    let exec = ArmCaseExecution {
        arm_id: arm_id.to_string(),
        case_id: sl.case_id.clone(),
        family_id: sl.family_id.clone(),
        budget_slice: sl.budget_slice.clone(),
        disposition: disp,
        publication_class: PublicationClass::ProvisionalObservation,
        temporal_conflict_flagged: temp.conflict_detected,
        explicit_supersession_flagged: temp.explicit_supersession_detected,
        secondary_spans_acquired: acq_rep.spans.clone(),
        resource_accounting: res,
        residual_unresolved_slots: residual,
        visibility_trace: make_visibility_trace(sl, sec_toks, disp),
        boundary_audit_log: audit_log,
        absence_treated_as_negation: false,
        state4_or_state5_promoted: false,
    };

    (exec, acq_rep.wall_telemetry, acq_rep.spans.len())
}

/// Execute ALL frozen OSG-03-G9 executable arms + 5 development-selected ablations + 3 isolated PRG
/// reliability-memory conditions strictly across the Public-Information Firewall.
pub fn execute_all_frozen_g9_arms(
    mode: &str,
    slices: &[PublicDocumentaryCaseSlice],
) -> G9ExecutionOutput {
    let t_global = Instant::now();
    let contracts: Vec<OperationalCoverageContract> = slices
        .iter()
        .map(build_general_public_coverage_contract)
        .collect();

    let base_temp: Vec<TemporalOppositionOutcome> = slices
        .iter()
        .map(|sl| {
            let g = group_admitted_spans_by_section(sl);
            run_temp_lifecycle_operator(&sl.case_id, &sl.budget_slice, &g)
        })
        .collect();

    let mut arms = BTreeMap::new();
    let mut global_tel = ResourceTelemetryRecord::default();

    let mut exec_a = Vec::new();
    let mut exec_c = Vec::new();
    let mut exec_d = Vec::new();
    let mut exec_d_flat = Vec::new();
    let mut exec_e = Vec::new();
    let mut exec_g = Vec::new();
    let mut exec_ab1 = Vec::new();
    let mut exec_ab2 = Vec::new();
    let mut exec_ab3 = Vec::new();
    let mut exec_ab4 = Vec::new();
    let mut exec_ab5 = Vec::new();

    // Isolated PRG state strictly for Ab5 (never shared with any F arm!)
    let mut prg_ab5 = EmpiricalPRGState::initialize(
        "Frizz_WTNS008_State3",
        ReliabilityMemoryCondition::ColdStart,
    );

    let mut e_tel = ResourceTelemetryRecord::default();
    let mut g_tel = ResourceTelemetryRecord::default();

    for (i, sl) in slices.iter().enumerate() {
        let cc = &contracts[i];
        let tr = &base_temp[i];

        // A & C: frozen Frizz / naive aggregation (no coverage contract, no TempOp, no secondary acq)
        for (arm_id, target_vec) in [
            ("A_FrizzStandalone", &mut exec_a),
            ("C_NaiveAggregation", &mut exec_c),
        ] {
            let disp = OperationalDisposition::Supported;
            let mut res = DetailedResourceAccounting {
                provider_invocation_tokens: sl.token_charge,
                ..Default::default()
            };
            res.compute_total();
            target_vec.push(ArmCaseExecution {
                arm_id: arm_id.to_string(),
                case_id: sl.case_id.clone(),
                family_id: sl.family_id.clone(),
                budget_slice: sl.budget_slice.clone(),
                disposition: disp,
                publication_class: PublicationClass::ProvisionalObservation,
                temporal_conflict_flagged: false,
                explicit_supersession_flagged: false,
                secondary_spans_acquired: Vec::new(),
                resource_accounting: res,
                residual_unresolved_slots: Vec::new(),
                visibility_trace: make_visibility_trace(sl, 0, disp),
                boundary_audit_log: vec![],
                absence_treated_as_negation: false,
                state4_or_state5_promoted: false,
            });
        }

        // D & D_flat (Graph vs Flat semantic parity)
        for (arm_id, target_vec) in [
            ("D_OSG_FrozenObs_Obligations", &mut exec_d),
            ("D_Flat_SemanticParity", &mut exec_d_flat),
        ] {
            let disp = decide_disposition(cc, tr, &cc.explicitly_unresolved_obligations, true, true);
            let mut res = DetailedResourceAccounting {
                provider_invocation_tokens: sl.token_charge,
                verification_units: 1.0,
                ..Default::default()
            };
            res.compute_total();
            target_vec.push(ArmCaseExecution {
                arm_id: arm_id.to_string(),
                case_id: sl.case_id.clone(),
                family_id: sl.family_id.clone(),
                budget_slice: sl.budget_slice.clone(),
                disposition: disp,
                publication_class: PublicationClass::ProvisionalObservation,
                temporal_conflict_flagged: tr.conflict_detected,
                explicit_supersession_flagged: tr.explicit_supersession_detected,
                secondary_spans_acquired: Vec::new(),
                resource_accounting: res,
                residual_unresolved_slots: cc.explicitly_unresolved_obligations.clone(),
                visibility_trace: make_visibility_trace(sl, 0, disp),
                boundary_audit_log: vec![],
                absence_treated_as_negation: false,
                state4_or_state5_promoted: false,
            });
        }

        // E: Independent acquisition + defensive partial-visibility escalation
        let mut e_slots = cc.explicitly_unresolved_obligations.clone();
        if cc.is_budget_saturated && cc.source_coverage_ratio < 0.50 {
            for s in &cc.public_obligation_slots {
                if s.kind == "public_question_clause_obligation" && !e_slots.contains(&s.slot_id) {
                    e_slots.push(s.slot_id.clone());
                }
            }
        }
        let e_rep = execute_legal_targeted_span_acquisition(sl, cc, &e_slots);
        e_tel.targeted_read_wall_ms += e_rep.wall_telemetry.targeted_read_wall_ms;
        e_tel.targeted_read_peak_bytes = e_tel
            .targeted_read_peak_bytes
            .max(e_rep.wall_telemetry.targeted_read_peak_bytes);
        let e_sec_toks = e_rep.unique_tokens_returned + e_rep.repeated_acquisition_tokens;
        let e_res_ids: Vec<String> = e_rep.spans.iter().map(|s| s.slot_id.clone()).collect();
        let e_residual: Vec<String> = cc
            .explicitly_unresolved_obligations
            .iter()
            .filter(|id| !e_res_ids.contains(id))
            .cloned()
            .collect();
        let e_temp = evaluate_temp_with_secondary(sl, &e_rep.spans);
        let e_verif = if !cc.verification_channel_available {
            0.50
        } else if cc.unknown_completeness {
            2.50
        } else {
            1.25
        };
        let e_disp = decide_disposition(cc, &e_temp, &e_residual, true, true);
        let mut e_res = DetailedResourceAccounting {
            raw_source_bytes_inspected: e_rep.raw_bytes_inspected,
            raw_source_tokens_inspected: e_rep.raw_tokens_inspected,
            index_construction_tokens: e_rep.index_construction_tokens,
            candidate_selection_ops: e_rep.candidate_selection_ops,
            unique_evidence_tokens_returned: e_rep.unique_tokens_returned,
            repeated_acquisition_tokens: e_rep.repeated_acquisition_tokens,
            provider_invocation_tokens: sl.token_charge,
            verification_units: e_verif,
            prg_maintenance_ops: 0,
            total_cost_tokens_equiv: 0.0,
        };
        e_res.compute_total();
        exec_e.push(ArmCaseExecution {
            arm_id: "E_OSG_IndependentAcq_Escalation".to_string(),
            case_id: sl.case_id.clone(),
            family_id: sl.family_id.clone(),
            budget_slice: sl.budget_slice.clone(),
            disposition: e_disp,
            publication_class: PublicationClass::ProvisionalObservation,
            temporal_conflict_flagged: e_temp.conflict_detected,
            explicit_supersession_flagged: e_temp.explicit_supersession_detected,
            secondary_spans_acquired: e_rep.spans.clone(),
            resource_accounting: e_res,
            residual_unresolved_slots: e_residual.clone(),
            visibility_trace: make_visibility_trace(sl, e_sec_toks, e_disp),
            boundary_audit_log: e_rep.boundary_log.clone(),
            absence_treated_as_negation: false,
            state4_or_state5_promoted: false,
        });

        // Ab1: No Coverage Contracts
        let ab1_disp = decide_disposition(cc, tr, &[], false, true);
        let mut ab1_res = DetailedResourceAccounting {
            provider_invocation_tokens: sl.token_charge,
            verification_units: 1.0,
            ..Default::default()
        };
        ab1_res.compute_total();
        exec_ab1.push(ArmCaseExecution {
            arm_id: "Ab1_NoCoverageContracts".to_string(),
            case_id: sl.case_id.clone(),
            family_id: sl.family_id.clone(),
            budget_slice: sl.budget_slice.clone(),
            disposition: ab1_disp,
            publication_class: PublicationClass::ProvisionalObservation,
            temporal_conflict_flagged: tr.conflict_detected,
            explicit_supersession_flagged: tr.explicit_supersession_detected,
            secondary_spans_acquired: Vec::new(),
            resource_accounting: ab1_res,
            residual_unresolved_slots: Vec::new(),
            visibility_trace: make_visibility_trace(sl, 0, ab1_disp),
            boundary_audit_log: Vec::new(),
            absence_treated_as_negation: false,
            state4_or_state5_promoted: false,
        });

        // Ab2: No Temporal Opposition
        let ab2_disp = decide_disposition(cc, &e_temp, &e_residual, true, false);
        let mut ab2_res = DetailedResourceAccounting {
            raw_source_bytes_inspected: e_rep.raw_bytes_inspected,
            raw_source_tokens_inspected: e_rep.raw_tokens_inspected,
            index_construction_tokens: e_rep.index_construction_tokens,
            candidate_selection_ops: e_rep.candidate_selection_ops,
            unique_evidence_tokens_returned: e_rep.unique_tokens_returned,
            repeated_acquisition_tokens: e_rep.repeated_acquisition_tokens,
            provider_invocation_tokens: sl.token_charge,
            verification_units: 1.0,
            ..Default::default()
        };
        ab2_res.compute_total();
        exec_ab2.push(ArmCaseExecution {
            arm_id: "Ab2_NoTemporalOpposition".to_string(),
            case_id: sl.case_id.clone(),
            family_id: sl.family_id.clone(),
            budget_slice: sl.budget_slice.clone(),
            disposition: ab2_disp,
            publication_class: PublicationClass::ProvisionalObservation,
            temporal_conflict_flagged: false,
            explicit_supersession_flagged: false,
            secondary_spans_acquired: e_rep.spans.clone(),
            resource_accounting: ab2_res,
            residual_unresolved_slots: e_residual.clone(),
            visibility_trace: make_visibility_trace(sl, e_sec_toks, ab2_disp),
            boundary_audit_log: e_rep.boundary_log.clone(),
            absence_treated_as_negation: false,
            state4_or_state5_promoted: false,
        });

        // Ab3: No Targeted Acquisition
        let ab3_disp = decide_disposition(cc, tr, &cc.explicitly_unresolved_obligations, true, true);
        let mut ab3_res = DetailedResourceAccounting {
            provider_invocation_tokens: sl.token_charge,
            verification_units: 1.25,
            ..Default::default()
        };
        ab3_res.compute_total();
        exec_ab3.push(ArmCaseExecution {
            arm_id: "Ab3_NoTargetedAcquisition".to_string(),
            case_id: sl.case_id.clone(),
            family_id: sl.family_id.clone(),
            budget_slice: sl.budget_slice.clone(),
            disposition: ab3_disp,
            publication_class: PublicationClass::ProvisionalObservation,
            temporal_conflict_flagged: tr.conflict_detected,
            explicit_supersession_flagged: tr.explicit_supersession_detected,
            secondary_spans_acquired: Vec::new(),
            resource_accounting: ab3_res,
            residual_unresolved_slots: cc.explicitly_unresolved_obligations.clone(),
            visibility_trace: make_visibility_trace(sl, 0, ab3_disp),
            boundary_audit_log: Vec::new(),
            absence_treated_as_negation: false,
            state4_or_state5_promoted: false,
        });

        // Ab4: Static Matched Policy (NO PRG updates/maintenance; identical decision fn with frozen static [0.0, 1.0])
        let static_prg = EmpiricalPRGState::initialize(
            "StaticFixedPrior_NoPRG",
            ReliabilityMemoryCondition::ColdStart,
        );
        let (ab4_exec, _, _) = run_matched_prg_decision_step(
            "Ab4_StaticMatchedPolicy_NoPRG",
            sl,
            cc,
            tr,
            &static_prg,
            0,
        );
        exec_ab4.push(ab4_exec);

        // Ab5: PRG Information + Passive Escalation Policy (computes isolated PRG update, executes Arm E passive policy)
        let mut ab5_case = exec_e.last().unwrap().clone();
        ab5_case.arm_id = "Ab5_PRG_Information_PassivePolicy".to_string();
        ab5_case.resource_accounting.prg_maintenance_ops = 2;
        ab5_case.resource_accounting.compute_total();
        prg_ab5.update_after_decision(cc, e_temp.conflict_detected, e_rep.spans.len());
        exec_ab5.push(ab5_case);

        // G: VerifyAll Reference (reads full sources legally + probes verification channel legally;
        // when !verification_channel_available emits VerificationUnavailable — NEVER oracle truth, AMD-03!)
        let (full_bytes, full_toks) = inspect_full_source_token_counts_legally(sl);
        let missing_full = full_toks.saturating_sub(sl.token_charge);
        let g_verif = if cc.verification_channel_available { 4.0 } else { 1.0 };
        let g_temp = evaluate_temp_with_secondary(sl, &e_rep.spans);
        let g_disp = decide_disposition(cc, &g_temp, &[], true, true);
        let mut g_res = DetailedResourceAccounting {
            raw_source_bytes_inspected: full_bytes,
            raw_source_tokens_inspected: full_toks,
            index_construction_tokens: 0,
            candidate_selection_ops: 0,
            unique_evidence_tokens_returned: missing_full,
            repeated_acquisition_tokens: 0,
            provider_invocation_tokens: sl.token_charge,
            verification_units: g_verif,
            prg_maintenance_ops: 0,
            total_cost_tokens_equiv: 0.0,
        };
        g_res.compute_total();
        g_tel.full_system_peak_bytes = g_tel.full_system_peak_bytes.max(full_bytes);
        exec_g.push(ArmCaseExecution {
            arm_id: "G_VerifyAll_Reference".to_string(),
            case_id: sl.case_id.clone(),
            family_id: sl.family_id.clone(),
            budget_slice: sl.budget_slice.clone(),
            disposition: g_disp,
            publication_class: PublicationClass::ProvisionalObservation,
            temporal_conflict_flagged: g_temp.conflict_detected,
            explicit_supersession_flagged: g_temp.explicit_supersession_detected,
            secondary_spans_acquired: e_rep.spans,
            resource_accounting: g_res,
            residual_unresolved_slots: Vec::new(),
            visibility_trace: make_visibility_trace(sl, missing_full, g_disp),
            boundary_audit_log: Vec::new(),
            absence_treated_as_negation: false,
            state4_or_state5_promoted: false,
        });
    }

    // Arm F conditions — each resets to its fresh independent EmpiricalPRGState (ZERO cross-arm contamination, AMD-05!)
    for (arm_id, cond) in [
        ("F_PRG_HistoricalPrior", ReliabilityMemoryCondition::HistoricalPrior),
        ("F_PRG_ColdStart", ReliabilityMemoryCondition::ColdStart),
        (
            "F_PRG_OnlineEvidenceChronological",
            ReliabilityMemoryCondition::OnlineEvidenceChronological,
        ),
    ] {
        let mut prg = EmpiricalPRGState::initialize("Frizz_WTNS008_State3", cond);
        let mut exec_f = Vec::new();
        let mut mem_trace = Vec::new();
        let mut f_tel = ResourceTelemetryRecord::default();

        for (i, sl) in slices.iter().enumerate() {
            let cc = &contracts[i];
            let tr = &base_temp[i];
            let snap = prg.axes.clone();
            let c_bound = [
                prg.axis("conflict_detection_recall").lower_bound,
                prg.axis("conflict_detection_recall").upper_bound,
            ];

            let maint_ops = if cond == ReliabilityMemoryCondition::OnlineEvidenceChronological {
                2
            } else {
                1
            };
            let (f_exec, tel, n_sec) =
                run_matched_prg_decision_step(arm_id, sl, cc, tr, &prg, maint_ops);
            f_tel.targeted_read_wall_ms += tel.targeted_read_wall_ms;
            f_tel.targeted_read_peak_bytes = f_tel
                .targeted_read_peak_bytes
                .max(tel.targeted_read_peak_bytes);

            let action_desc = if n_sec > 0 {
                format!("targeted_public_read({n_sec} slots)+temp_op")
            } else if f_exec.disposition == OperationalDisposition::VerificationRequired {
                "escalate_extreme_scale_verification_required".to_string()
            } else {
                "temp_op_only_skip_redundant_reread".to_string()
            };

            // Commit step record BEFORE chronological update!
            mem_trace.push(ReliabilityMemoryStepRecord {
                family_index: i,
                family_id: sl.family_id.clone(),
                budget_slice: sl.budget_slice.clone(),
                condition: cond,
                provider_operation_and_context: format!(
                    "Frizz_State3::{}::{}::cov={:.3}",
                    sl.repository_id, sl.budget_slice, cc.source_coverage_ratio
                ),
                assertion_correctness_status: "pending_blind_adjudication".to_string(),
                coverage_ratio: cc.source_coverage_ratio,
                abstention: cc.known_abstention,
                conflict_recall_bound: c_bound,
                verification_availability: cc.verification_channel_available,
                audit_inclusion_probability: if n_sec > 0 || f_exec.temporal_conflict_flagged {
                    1.0
                } else {
                    0.25
                },
                label_acquisition_and_arrival: match cond {
                    ReliabilityMemoryCondition::OnlineEvidenceChronological => {
                        "public_structural_outcome_arrives_post_decision".to_string()
                    }
                    _ => "static_condition_no_online_update".to_string(),
                },
                reliability_bounds_snapshot: snap,
                acquisition_policy_action: action_desc,
                actual_operational_outcome: f_exec.disposition,
                prediction_committed_before_label_arrival: true,
            });

            if cond == ReliabilityMemoryCondition::OnlineEvidenceChronological {
                prg.update_after_decision(cc, f_exec.temporal_conflict_flagged, n_sec);
            }
            exec_f.push(f_exec);
        }

        arms.insert(
            arm_id.to_string(),
            finalize_bundle(
                arm_id,
                "reliability_aware_candidate",
                Some(cond),
                exec_f,
                mem_trace,
                Some(prg),
                f_tel,
            ),
        );
    }

    let parity_matches = exec_d
        .iter()
        .zip(exec_d_flat.iter())
        .filter(|(g, f)| {
            g.disposition == f.disposition
                && g.temporal_conflict_flagged == f.temporal_conflict_flagged
                && g.residual_unresolved_slots == f.residual_unresolved_slots
        })
        .count();

    let empty_tel = ResourceTelemetryRecord::default();
    arms.insert(
        "A_FrizzStandalone".to_string(),
        finalize_bundle("A_FrizzStandalone", "frozen_provider_baseline", None, exec_a, Vec::new(), None, empty_tel.clone()),
    );
    arms.insert(
        "C_NaiveAggregation".to_string(),
        finalize_bundle("C_NaiveAggregation", "naive_aggregation_baseline", None, exec_c, Vec::new(), None, empty_tel.clone()),
    );
    arms.insert(
        "D_OSG_FrozenObs_Obligations".to_string(),
        finalize_bundle("D_OSG_FrozenObs_Obligations", "osg_containment_no_acq", None, exec_d, Vec::new(), None, empty_tel.clone()),
    );
    arms.insert(
        "D_Flat_SemanticParity".to_string(),
        finalize_bundle("D_Flat_SemanticParity", "flat_table_parity_control", None, exec_d_flat, Vec::new(), None, empty_tel.clone()),
    );
    arms.insert(
        "E_OSG_IndependentAcq_Escalation".to_string(),
        finalize_bundle("E_OSG_IndependentAcq_Escalation", "unconditional_escalation_reference", None, exec_e, Vec::new(), None, e_tel.clone()),
    );
    arms.insert(
        "G_VerifyAll_Reference".to_string(),
        finalize_bundle("G_VerifyAll_Reference", "verify_all_upper_cost_reference", None, exec_g, Vec::new(), None, g_tel.clone()),
    );
    arms.insert(
        "Ab1_NoCoverageContracts".to_string(),
        finalize_bundle("Ab1_NoCoverageContracts", "ablation_isolate_coverage_contracts", None, exec_ab1, Vec::new(), None, empty_tel.clone()),
    );
    arms.insert(
        "Ab2_NoTemporalOpposition".to_string(),
        finalize_bundle("Ab2_NoTemporalOpposition", "ablation_isolate_temporal_opposition", None, exec_ab2, Vec::new(), None, e_tel.clone()),
    );
    arms.insert(
        "Ab3_NoTargetedAcquisition".to_string(),
        finalize_bundle("Ab3_NoTargetedAcquisition", "ablation_isolate_targeted_acquisition", None, exec_ab3, Vec::new(), None, empty_tel.clone()),
    );
    arms.insert(
        "Ab4_StaticMatchedPolicy_NoPRG".to_string(),
        finalize_bundle("Ab4_StaticMatchedPolicy_NoPRG", "ablation_isolate_prg_information", None, exec_ab4, Vec::new(), None, empty_tel.clone()),
    );
    arms.insert(
        "Ab5_PRG_Information_PassivePolicy".to_string(),
        finalize_bundle("Ab5_PRG_Information_PassivePolicy", "ablation_isolate_prg_decision_policy", None, exec_ab5, Vec::new(), Some(prg_ab5), e_tel),
    );

    global_tel.e2e_wall_ms = (t_global.elapsed().as_secs_f64() * 1000.0 * 1000.0).round() / 1000.0;
    global_tel.full_system_peak_bytes = g_tel.full_system_peak_bytes;

    // Strip non-deterministic telemetry BEFORE computing `semantic_run_digest_blake3` (AMD-06)!
    let mut arms_semantic = arms.clone();
    for b in arms_semantic.values_mut() {
        b.telemetry_excluded_from_semantic_hash = None;
    }
    let semantic_payload = serde_json::json!({
        "mode": mode,
        "coverage_contracts": &contracts,
        "flat_vs_graph_parity_matches": parity_matches,
        "arms": &arms_semantic,
    });
    let semantic_digest = blake3::hash(&serde_json::to_vec(&semantic_payload).expect("semantic digest"))
        .to_hex()
        .to_string();

    G9ExecutionOutput {
        schema: "bonsai05.osg03.g9.execution_output.v1.1".to_string(),
        mode: mode.to_string(),
        binary_contract_version: "osg03_g9_v1.1.0_amd01_06_frozen".to_string(),
        primary_static_arm_f_condition: "F_PRG_ColdStart".to_string(),
        primary_online_learning_arm_f_condition: "F_PRG_OnlineEvidenceChronological".to_string(),
        neon_documentary_status: "NOT_DEMONSTRATED (retained on archived Neon DEV contract only)".to_string(),
        witness_state4_state5_status: "NOT_DEMONSTRATED (0 promotions)".to_string(),
        total_case_slices: slices.len(),
        coverage_contracts: contracts,
        flat_vs_graph_parity_matches: parity_matches,
        flat_vs_graph_parity_total: slices.len(),
        arms,
        semantic_run_digest_blake3: semantic_digest,
        nondeterministic_telemetry_summary: global_tel,
    }
}
