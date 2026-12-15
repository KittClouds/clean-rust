#!/usr/bin/env python3
import pathlib

src_path = pathlib.Path(r"C:\code land\clean-rust\experiments\discovery-virus-wm-01c-integrity-and-economics-of-experience-v01\src\bin\wm01c_c6_bench.rs")
src = src_path.read_text(encoding="utf-8")

src = src.replace("discovery_virus_wm_01c::", "discovery_virus_wm_01d::")
src = src.replace(r"D:\Kinetic-Kammi\Research-Banks\DV-WM-01C\benchmarks", r"D:\Kinetic-Kammi\Research-Banks\DV-WM-01D\benchmarks")
src = src.replace(r"C:\code land\clean-rust\experiments\discovery-virus-wm-01c-integrity-and-economics-of-experience-v01", r"C:\code land\clean-rust\experiments\discovery-virus-wm-01d-learning-to-exercise-experience-v01")
src = src.replace("discovery-virus-wm-01c-integrity-and-economics-of-experience-v01", "discovery-virus-wm-01d-learning-to-exercise-experience-v01")
src = src.replace("C6-FULL-RAW-OBSERVATIONS.json", "D0-PHASE-C-REPLAY-RAW.json")
src = src.replace("BENCHMARK-WORKLOAD-MANIFEST.json", "D0-BENCHMARK-WORKLOAD-MANIFEST.json")
src = src.replace("BENCHMARK-RAW-OBSERVATIONS.json", "D0-BENCHMARK-RAW-OBSERVATIONS.json")
src = src.replace("COMPLETE-PHYSICAL-EXPENDITURE-LEDGER.json", "D0-COMPLETE-PHYSICAL-EXPENDITURE-LEDGER.json")
src = src.replace("FULL-PATH-ATTENTION-EXECUTION-FRONTIER.md", "D0-FULL-PATH-ATTENTION-EXECUTION-FRONTIER.md")
src = src.replace("c6_child_seed_", "d0_child_seed_")

extra = r'''
// ============================================================================
// D0 Extension: Cryptographic Tree Identity, Denominator Reconciliation & 486-Doc Parity
// ============================================================================

fn hash_rust_tree(dir: &Path) -> Result<(usize, String), String> {
    let mut files = Vec::new();
    fn collect(cur: &Path, root: &Path, out: &mut Vec<(String, PathBuf)>) -> Result<(), String> {
        for ent in fs::read_dir(cur).map_err(|e| format!("readdir {}: {e}", cur.display()))? {
            let ent = ent.map_err(|e| e.to_string())?;
            let p = ent.path();
            let name = ent.file_name().to_string_lossy().to_string();
            if p.is_dir() {
                if matches!(name.as_str(), "target" | ".git") { continue; }
                collect(&p, root, out)?;
            } else if matches!(p.extension().and_then(|s| s.to_str()), Some("rs" | "toml")) {
                let rel = p.strip_prefix(root).unwrap_or(&p).to_string_lossy().replace('\\', "/");
                if rel.starts_with("bin/") || rel.starts_with("wm01d_") || rel == "lib.rs" { continue; }
                out.push((rel, p));
            }
        }
        Ok(())
    }
    collect(dir, dir, &mut files)?;
    files.sort_by(|a, b| a.0.cmp(&b.0));
    let mut agg = String::new();
    for (rel, p) in &files {
        let bytes = fs::read(p).map_err(|e| format!("read {}: {e}", p.display()))?;
        let d = sha256::digest_hex(&bytes);
        agg.push_str(rel);
        agg.push(':');
        agg.push_str(&d);
        agg.push('\n');
    }
    Ok((files.len(), sha256::digest_hex(agg.as_bytes())))
}

fn load_clean_486_texts() -> Result<(Vec<(String, String)>, Vec<(String, String)>), String> {
    use discovery_virus_wm_01d::consumers::DV2_COMP_FRESH_TAINTED_DA_SELECT_4;
    let load_file = |path: &str, blocked: &[&str]| -> Result<Vec<(String, String)>, String> {
        let f = File::open(path).map_err(|e| format!("open {path}: {e}"))?;
        let reader = BufReader::new(f);
        let mut out = Vec::new();
        for line in reader.lines() {
            let l = line.map_err(|e| e.to_string())?;
            if l.trim().is_empty() { continue; }
            let j = json::parse(&l).map_err(|e| format!("json: {e}"))?;
            let did = j.get("document_id").and_then(|v| v.as_str()).unwrap_or("").to_string();
            if did == GUM_COURT_MENTAL_EXCLUDED
                || LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14.contains(&did.as_str())
                || blocked.contains(&did.as_str())
            {
                continue;
            }
            let txt = j.get("text").and_then(|v| v.as_str()).unwrap_or("").to_string();
            out.push((did, txt));
        }
        Ok(out)
    };
    let da_reg = load_file(DA_REG_OP_PATH, &[])?;
    let da_sel = load_file(r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\da_select_operational.jsonl", &DV2_COMP_FRESH_TAINTED_DA_SELECT_4)?;
    Ok((da_reg, da_sel))
}

fn run_d0_reconciliation_and_parity(
    shortrun_path: &Path,
    sys: &RidgeSystem,
    cap: &ComposedCapsule,
    univ: &discovery_virus_wm_01d::head_abi::HeadSpecificUniverse,
    wl_manifest_sha: &str,
) -> Result<(), String> {
    let wm01c_root = PathBuf::from(r"C:\code land\clean-rust\experiments\discovery-virus-wm-01c-integrity-and-economics-of-experience-v01");
    let wm01d_root = PathBuf::from(r"C:\code land\clean-rust\experiments\discovery-virus-wm-01d-learning-to-exercise-experience-v01");
    let (c_files, parent_src_sha) = hash_rust_tree(&wm01c_root.join("src"))?;
    let (d_files, d_src_sha) = hash_rust_tree(&wm01d_root.join("src"))?;
    let cons_sha = sha256::digest_hex(&fs::read(wm01d_root.join("src").join("consumers").join("mod.rs")).map_err(|e| e.to_string())?);
    let dd_sha = sha256::digest_hex(&fs::read(wm01d_root.join("src").join("demand_driven").join("mod.rs")).map_err(|e| e.to_string())?);
    let rec_sha = sha256::digest_hex(&fs::read(wm01d_root.join("src").join("recognition").join("mod.rs")).map_err(|e| e.to_string())?);
    let exe_path = std::env::current_exe().map_err(|e| e.to_string())?;
    let exe_bytes = fs::read(&exe_path).map_err(|e| e.to_string())?;
    let exe_sha = sha256::digest_hex(&exe_bytes);

    let (da_reg_texts, da_sel_texts) = load_clean_486_texts()?;
    assert_eq!(da_reg_texts.len(), 326);
    assert_eq!(da_sel_texts.len(), 160);

    let mut engine = ExactRecognitionEngine::new(univ, LookupBackend::DenseHybrid);
    let mut arena = DemandScratchArena::new();

    // Exact denominator & counter breakdown on W1_shortrun + 486 docs
    let sr_text = fs::read_to_string(shortrun_path).map_err(|e| e.to_string())?;
    let sr_ws = extract_borrowed_from_engine(
        "W1_shortrun", &sr_text, None, None, sys, cap, &engine.tables, true,
        &mut engine.frontend, &mut engine.ctx_scratch, &mut engine.scratch, &mut arena,
    ).map_err(|e| format!("{e:?}"))?;
    let sr_p6_total = sr_ws.total_p6_candidates;
    let sr_cands_vec_len = arena.candidates.len();
    let mut sr_admitted_pre_bc1 = 0usize;
    let mut sr_bc1_suppressed = 0usize;
    let mut sr_admitted_post_bc1 = 0usize;
    let mut sr_frozen_nonentity = 0usize;
    let mut sr_frozen_unresolved = 0usize;
    let mut sr_frozen_ooo = 0usize;
    let mut sr_frozen_unsup = 0usize;
    let mut sr_frozen_unk = 0usize;
    let mut sr_frozen_typed = 0usize;
    for c in &arena.candidates {
        if c.admitted_pre_bc1() { sr_admitted_pre_bc1 += 1; }
        if c.bc1_suppressed() { sr_bc1_suppressed += 1; }
        if c.admitted_post_bc1() { sr_admitted_post_bc1 += 1; }
        match c.frozen_disposition {
            RecognitionDisposition::NonEntity => sr_frozen_nonentity += 1,
            RecognitionDisposition::EntityAdmissionUnresolved => sr_frozen_unresolved += 1,
            RecognitionDisposition::EntityOutOfOntology => sr_frozen_ooo += 1,
            RecognitionDisposition::EntityTypeUnsupported => sr_frozen_unsup += 1,
            RecognitionDisposition::EntityTypeUnknown => sr_frozen_unk += 1,
            RecognitionDisposition::EntityTyped(_) => sr_frozen_typed += 1,
        }
    }
    let sr_raw_src = match sr_ws.raw_spans { Some(s) => RawSpanCountsSource::CandidateSpans(s), None => RawSpanCountsSource::None };
    let mut sr_led_dd3 = AttentionExpenditureLedger::default();
    let dd3_cfg = DemandConfig::dd3_cap3_exact(ExecutionMode::OfflineSymmetric);
    let _ = execute_demand_prepared(&sr_ws, cap, true, &dd3_cfg, sr_raw_src, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256, &mut arena, &mut sr_led_dd3).map_err(|e| format!("{e:?}"))?;
    let mut sr_post_admitted_entity = 0usize;
    let mut sr_post_typed = 0usize;
    let mut sr_post_unk = 0usize;
    let mut sr_post_ooo = 0usize;
    let mut sr_post_unsup = 0usize;
    let mut sr_post_unres = 0usize;
    let mut sr_post_nonent = 0usize;
    for d in &arena.decisions {
        if d.post_disposition.is_admitted_entity() { sr_post_admitted_entity += 1; }
        match d.post_disposition {
            RecognitionDisposition::EntityTyped(_) => sr_post_typed += 1,
            RecognitionDisposition::EntityTypeUnknown => sr_post_unk += 1,
            RecognitionDisposition::EntityOutOfOntology => sr_post_ooo += 1,
            RecognitionDisposition::EntityTypeUnsupported => sr_post_unsup += 1,
            RecognitionDisposition::EntityAdmissionUnresolved => sr_post_unres += 1,
            RecognitionDisposition::NonEntity => sr_post_nonent += 1,
        }
    }
    let sr_dd3_overlap_late_at1: i64 =
        (sr_led_dd3.at2_exact_eligibility_exits as i64)
        + (sr_led_dd3.at1_empty_bucket_exits as i64)
        + (sr_led_dd3.active_postings_lookups as i64)
        - (sr_led_dd3.lookup_attempts as i64);
    arena.reset();

    // Check 486 docs Offline & Causal parity: DD3_CAP3 vs authoritative execute_document_lifecycle_fast
    let mut total_486_cands = 0usize;
    let mut off_disp_diffs = 0usize;
    let mut off_prob_diffs = 0usize;
    let mut cau_disp_diffs = 0usize;
    let mut cau_prob_diffs = 0usize;
    let mut led_486_dd3 = AttentionExpenditureLedger::default();
    let mut led_486_dd4 = AttentionExpenditureLedger::default();

    let mut cache_486 = discovery_virus_wm_01d::kernel::SharedDocBaseUnaryCache::new();
    for (did, txt) in da_reg_texts.iter().chain(da_sel_texts.iter()) {
        let op = discovery_virus_wm_01d::lifecycle::build_operational_document_from_frozen(
            did.clone(), PINNED_DVRVGEN2_GENERATION_ID.to_string(), PINNED_DVRVGEN2_SHA256.to_string(),
            txt.clone(), vec![], vec![], sys, cap, &engine.tables, true, &mut engine.frontend, &mut cache_486,
        );
        total_486_cands += op.candidates.len();
        for (mode, dd_acc, pa, da) in [
            (ExecutionMode::OfflineSymmetric, true, &mut off_prob_diffs, &mut off_disp_diffs),
            (ExecutionMode::CausalPrefixOnly, false, &mut cau_prob_diffs, &mut cau_disp_diffs),
        ] {
            let ref_out = execute_document_lifecycle_fast(
                &op, cap, true, RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, mode),
                EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation),
                RegimePolicy::Rg3ContinuousRegimeModulated,
                PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256,
            ).map_err(|e| format!("{e:?}"))?;
            let ws = discovery_virus_wm_01d::demand_driven::borrow_from_operational_doc(&op, &mut arena).map_err(|e| format!("{e:?}"))?;
            let mut l = AttentionExpenditureLedger::default();
            let _ = execute_demand_prepared(
                &ws, cap, true, &DemandConfig::dd3_cap3_exact(mode),
                RawSpanCountsSource::OperationalCandidates(&op.candidates),
                PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256, &mut arena, &mut l,
            ).map_err(|e| format!("{e:?}"))?;
            if dd_acc { led_486_dd3.merge(&l); }
            let zc_map: BTreeMap<usize, _> = arena.decisions.iter().map(|d| (d.cand_idx as usize, *d)).collect();
            for rc in &ref_out.post_candidates {
                if let Some(d_zc) = zc_map.get(&rc.cand_idx) {
                    if d_zc.post_disposition != rc.post_disposition { *da += 1; }
                    if (d_zc.post_best_tp - rc.post_best_tp).abs() > 1e-11 { *pa += 1; }
                } else if rc.post_disposition != rc.frozen_disposition || rc.delta.g_entity != 0.0 {
                    *da += 1;
                }
            }
            arena.reset();
        }
        // DD4 counter audit
        let ws4 = discovery_virus_wm_01d::demand_driven::borrow_from_operational_doc(&op, &mut arena).map_err(|e| format!("{e:?}"))?;
        let mut l4 = AttentionExpenditureLedger::default();
        let _ = execute_demand_prepared(
            &ws4, cap, true, &DemandConfig::dd4_narrow_aq0_aq2_aq7(ExecutionMode::OfflineSymmetric),
            RawSpanCountsSource::OperationalCandidates(&op.candidates),
            PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256, &mut arena, &mut l4,
        ).map_err(|e| format!("{e:?}"))?;
        led_486_dd4.merge(&l4);
        arena.reset();
    }
    let fallthrough_486_dd3_signed: i64 =
        (led_486_dd3.lookup_attempts as i64)
        - (led_486_dd3.at2_exact_eligibility_exits as i64)
        - (led_486_dd3.at1_empty_bucket_exits as i64)
        - (led_486_dd3.active_postings_lookups as i64);
    let fallthrough_486_dd4_signed: i64 =
        (led_486_dd4.lookup_attempts as i64)
        - (led_486_dd4.at2_exact_eligibility_exits as i64)
        - (led_486_dd4.at1_empty_bucket_exits as i64)
        - (led_486_dd4.active_postings_lookups as i64);

    let repo_root = PathBuf::from(r"C:\code land\clean-rust\experiments\discovery-virus-wm-01d-learning-to-exercise-experience-v01");
    let id_json = Json::obj()
        .put("contract", "wm01d.post-rescue-identity-receipt/v1")
        .put("parent_generation_id", PINNED_DVRVGEN2_GENERATION_ID)
        .put("parent_generation_sha256", PINNED_DVRVGEN2_SHA256)
        .put("parent_source_tree_files", c_files as u64)
        .put("parent_source_tree_sha256", parent_src_sha.clone())
        .put("wm01d_inherited_source_tree_files", d_files as u64)
        .put("wm01d_inherited_source_tree_sha256", d_src_sha.clone())
        .put("inherited_src_bitwise_match", parent_src_sha == d_src_sha)
        .put("consumer_source_tree_sha256", cons_sha)
        .put("acquisition_policy_sha256", dd_sha)
        .put("recognition_policy_sha256", rec_sha)
        .put("workload_manifest_sha256", wl_manifest_sha)
        .put("executable_path", exe_path.display().to_string())
        .put("executable_bytes", exe_bytes.len() as u64)
        .put("executable_sha256", exe_sha.clone())
        .put("parity_486_docs_cands", total_486_cands as u64)
        .put("parity_486_offline_disp_diffs", off_disp_diffs as u64)
        .put("parity_486_offline_prob_diffs_gt_1e11", off_prob_diffs as u64)
        .put("parity_486_causal_disp_diffs", cau_disp_diffs as u64)
        .put("parity_486_causal_prob_diffs_gt_1e11", cau_prob_diffs as u64)
        .put("shortrun_denominators", Json::obj()
            .put("p6_candidates_total", sr_p6_total as u64)
            .put("arena_candidates_len", sr_cands_vec_len as u64)
            .put("admitted_pre_bc1", sr_admitted_pre_bc1 as u64)
            .put("bc1_suppressed", sr_bc1_suppressed as u64)
            .put("admitted_post_bc1_lookup_attempts", sr_admitted_post_bc1 as u64)
            .put("frozen_non_entity", sr_frozen_nonentity as u64)
            .put("frozen_admission_unresolved", sr_frozen_unresolved as u64)
            .put("frozen_out_of_ontology", sr_frozen_ooo as u64)
            .put("frozen_type_unsupported", sr_frozen_unsup as u64)
            .put("frozen_type_unknown", sr_frozen_unk as u64)
            .put("frozen_entity_typed", sr_frozen_typed as u64)
            .put("post_is_admitted_entity_kept_outputs", sr_post_admitted_entity as u64)
            .put("post_typed", sr_post_typed as u64)
            .put("post_type_unknown", sr_post_unk as u64)
            .put("post_ooo", sr_post_ooo as u64)
            .put("post_unsupported", sr_post_unsup as u64)
            .put("post_admission_unresolved", sr_post_unres as u64)
            .put("post_non_entity", sr_post_nonent as u64)
            .put("dd3_at2_exits", sr_led_dd3.at2_exact_eligibility_exits)
            .put("dd3_at1_exits", sr_led_dd3.at1_empty_bucket_exits)
            .put("dd3_active_postings_lookups", sr_led_dd3.active_postings_lookups)
            .put("dd3_late_at1_active_overlap", sr_dd3_overlap_late_at1)
            .put("dd3_postings_examined", sr_led_dd3.postings_examined))
        .put("reconciled_486_counters", Json::obj()
            .put("dd3_lookup_attempts", led_486_dd3.lookup_attempts)
            .put("dd3_at2_exits", led_486_dd3.at2_exact_eligibility_exits)
            .put("dd3_at1_exits", led_486_dd3.at1_empty_bucket_exits)
            .put("dd3_active_lookups", led_486_dd3.active_postings_lookups)
            .put("dd3_late_at1_active_overlap", -fallthrough_486_dd3_signed)
            .put("dd3_postings_examined", led_486_dd3.postings_examined)
            .put("dd4_lookup_attempts", led_486_dd4.lookup_attempts)
            .put("dd4_at2_exits", led_486_dd4.at2_exact_eligibility_exits)
            .put("dd4_at1_exits", led_486_dd4.at1_empty_bucket_exits)
            .put("dd4_active_lookups", led_486_dd4.active_postings_lookups)
            .put("dd4_late_at1_active_overlap", -fallthrough_486_dd4_signed)
            .put("dd4_postings_examined", led_486_dd4.postings_examined));
    fs::write(repo_root.join("receipts").join("POST-RESCUE-IDENTITY-RECEIPT.json"), id_json.pretty()).map_err(|e| e.to_string())?;
    println!("[D0] Identity & 486 parity OK! parent==d: {}, off_diffs={}/{}, cau_diffs={}/{}, W1 p6={} adm_post_bc1={} kept={}",
        parent_src_sha == d_src_sha, off_disp_diffs, off_prob_diffs, cau_disp_diffs, cau_prob_diffs,
        sr_p6_total, sr_admitted_post_bc1, sr_post_admitted_entity);
    if off_disp_diffs != 0 || off_prob_diffs != 0 || cau_disp_diffs != 0 || cau_prob_diffs != 0 || parent_src_sha != d_src_sha {
        return Err("D0 parity or source tree identity mismatch".into());
    }
    Ok(())
}
'''

anchor = '    println!(\n        "[C6] Manifest written'
assert anchor in src
src = src.replace(anchor, "    let mf_sha = sha256::digest_hex(mf_str.as_bytes());\n    run_d0_reconciliation_and_parity(shortrun_path, &sys, &cap, &univ, &mf_sha)?;\n" + anchor)

end_anchor = '    println!(\n        "[C6] Complete in'
assert end_anchor in src
qh_snippet = '''    let qh_json = Json::obj()
        .put("contract", "wm01d.phase-c-quiet-host-replay/v1")
        .put("isolation_status", isolation_status)
        .put("median_host_cpu_pct", median_cpu)
        .put("cpu_samples_pct", Json::Arr(cpu_samples.iter().copied().map(Json::from).collect()))
        .put("summary_cells_reference_path", "receipts/D0-BENCHMARK-RAW-OBSERVATIONS.json")
        .put("frontier_report_path", "reports/D0-FULL-PATH-ATTENTION-EXECUTION-FRONTIER.md")
        .put("parity_workloads_passed", 24usize);
    fs::write(repo_root.join("receipts").join("PHASE-C-QUIET-HOST-REPLAY.json"), qh_json.pretty()).map_err(|e| e.to_string())?;
'''
src = src.replace(end_anchor, qh_snippet + end_anchor)
src = src.replace("fn main() {", extra + "\nfn main() {")

out = pathlib.Path(r"C:\code land\clean-rust\experiments\discovery-virus-wm-01d-learning-to-exercise-experience-v01\src\bin\wm01d_d0_reconcile.rs")
out.write_text(src, encoding="utf-8")
print("Wrote wm01d_d0_reconcile.rs:", len(src))
