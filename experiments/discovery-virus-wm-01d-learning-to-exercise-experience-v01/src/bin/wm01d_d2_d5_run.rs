//! Stage D2–D5 Native Orchestrator (`L1 -> L2 -> L3 -> L4`).
//!
//! Runs strictly on `DA-ACQ (475)` 5-fold OOF and `DA-CAL (163)` prospective validation
//! (+ `DA-REG (326)` base-exposed diagnostic). Zero access to `DA-SELECT`.

use std::fs;
use std::path::Path;
use std::time::Instant;

use discovery_virus_wm_01d::json::Json;
use discovery_virus_wm_01d::wm01d_d2_d3::{run_d2_reliability, run_d3_compatibility};
use discovery_virus_wm_01d::wm01d_d4_d5::{
    extract_traces_for_partition, run_d4_recruitment, run_d5_interpretation,
};
use discovery_virus_wm_01d::wm01d_eval::{
    load_frozen_runtime, load_partition, DA_ACQ_OP_PATH, DA_ACQ_SUP_PATH, DA_CAL_OP_PATH,
    DA_CAL_SUP_PATH, DA_REG_EV_PATH, DA_REG_OP_PATH, WM01D_ROOT,
};
use discovery_virus_wm_01d::wm01d_generation::{Wm01dGenerationManager, Wm01dLearnedGeneration};
use discovery_virus_wm_01d::DV_WM01D_BANK_ROOT;

fn write_text(rel: &str, body: &str) -> Result<(), String> {
    let p = Path::new(WM01D_ROOT).join(rel);
    if let Some(parent) = p.parent() {
        fs::create_dir_all(parent).map_err(|e| format!("mkdir {}: {e}", parent.display()))?;
    }
    fs::write(&p, body).map_err(|e| format!("write {}: {e}", p.display()))
}

fn fmt_f64_opt(v: Option<f64>, digits: usize) -> String {
    match v {
        Some(x) => format!("{:.1$}", x, digits),
        None => "-".to_string(),
    }
}

fn main() -> Result<(), String> {
    let t0 = Instant::now();
    let rt = load_frozen_runtime()?;

    let acq = load_partition("DA-ACQ", DA_ACQ_OP_PATH, DA_ACQ_SUP_PATH, &rt)?;
    let cal = load_partition("DA-CAL", DA_CAL_OP_PATH, DA_CAL_SUP_PATH, &rt)?;
    let reg = load_partition("DA-REG", DA_REG_OP_PATH, DA_REG_EV_PATH, &rt)?;

    println!(
        "[D2-D5] Loaded DA-ACQ={}, DA-CAL={}, DA-REG={} (quarantined={}+{}+{}, ZERO DA-SELECT access)",
        acq.op_docs.len(),
        cal.op_docs.len(),
        reg.op_docs.len(),
        acq.quarantined_count,
        cal.quarantined_count,
        reg.quarantined_count
    );

    // Stage D2: L1 Reliability
    let t_d2 = Instant::now();
    let d2 = run_d2_reliability(&acq, &cal, &rt.cap)?;
    let sec_d2 = t_d2.elapsed().as_secs_f64();

    let mut d2_md = String::new();
    d2_md.push_str("# Stage D2 · Learned Witness Reliability Study (`REL0..REL5`)\n\n");
    d2_md.push_str("- **Qualification:** `HOLD` (Exploratory research only; zero access to `DA-SELECT`)\n");
    d2_md.push_str("- **Evaluation split:** 5-fold component-grouped OOF on `DA-ACQ (475)` + prospective `DA-CAL (163)`\n");
    d2_md.push_str(&format!("- **Wall time:** `{sec_d2:.2}s`\n\n"));
    d2_md.push_str("## Calibration & Discrimination Across Arms (`R_e`, `R_t`, `R_u`)\n\n");
    d2_md.push_str("| Arm | OOF NLL `R_t` | OOF Brier `R_t` | OOF ECE `R_t` | `DA-CAL` NLL `R_t` | `DA-CAL` ECE `R_t` | Cov@0.80 | Wrong@0.80 | Coeff Bytes (f32) |\n");
    d2_md.push_str("|---|---:|---:|---:|---:|---:|---:|---:|---:|\n");
    for r in &d2.arm_reports {
        let arm = r.get("arm").and_then(|v| v.as_str()).unwrap_or("");
        let onll = fmt_f64_opt(r.get("oof_nll_rt").and_then(|v| v.as_f64()), 4);
        let obrier = fmt_f64_opt(r.get("oof_brier_rt").and_then(|v| v.as_f64()), 4);
        let oece = fmt_f64_opt(r.get("oof_ece_rt").and_then(|v| v.as_f64()), 4);
        let cnll = fmt_f64_opt(r.get("cal_nll_rt").and_then(|v| v.as_f64()), 4);
        let cece = fmt_f64_opt(r.get("cal_ece_rt").and_then(|v| v.as_f64()), 4);
        let cov = fmt_f64_opt(r.get("rt_cov_at_080").and_then(|v| v.as_f64()), 4);
        let wrg = fmt_f64_opt(r.get("rt_wrong_rate_at_080").and_then(|v| v.as_f64()), 4);
        let bytes = r
            .get("coeff_bytes_f32")
            .and_then(|v| v.as_u64())
            .map_or("0".to_string(), |b| b.to_string());
        d2_md.push_str(&format!(
            "| `{arm}` | {onll} | {obrier} | {oece} | {cnll} | {cece} | {cov} | {wrg} | {bytes} |\n"
        ));
    }
    d2_md.push_str("\n## Downstream DD4 Consumer Impact (`L1 Write/Weight Gate`)\n\n");
    d2_md.push_str(&format!(
        "- `DA-ACQ` OOF: DD4 baseline `Joint F1 = {:.3}%` (`d={}`, `R={}`, `L={}`, `A={}`, `F={}`) vs L1 Anchor-Gated `Joint F1 = {:.3}%` (`d={}`, `R={}`, `L={}`, `A={}`, `F={}`, `delta={:+.3} pp`)\n",
        d2.baseline_dd4_metrics.joint_f1_1 * 100.0,
        d2.baseline_dd4_metrics.damage_d,
        d2.baseline_dd4_metrics.joint_r,
        d2.baseline_dd4_metrics.joint_l,
        d2.baseline_dd4_metrics.joint_a,
        d2.baseline_dd4_metrics.joint_f,
        d2.oof_anchor_metrics.joint_f1_1 * 100.0,
        d2.oof_anchor_metrics.damage_d,
        d2.oof_anchor_metrics.joint_r,
        d2.oof_anchor_metrics.joint_l,
        d2.oof_anchor_metrics.joint_a,
        d2.oof_anchor_metrics.joint_f,
        (d2.oof_anchor_metrics.joint_f1_1 - d2.baseline_dd4_metrics.joint_f1_1) * 100.0,
    ));
    d2_md.push_str(&format!(
        "- `DA-CAL` Prospective: DD4 baseline `Joint F1 = {:.3}%` (`d={}`, `CRAFT +FP={}`) vs L1 Anchor-Gated `Joint F1 = {:.3}%` (`d={}`, `CRAFT +FP={}`, `delta={:+.3} pp`)\n",
        d2.cal_baseline_dd4_metrics.joint_f1_1 * 100.0,
        d2.cal_baseline_dd4_metrics.damage_d,
        d2.cal_baseline_dd4_metrics.craft_added_joint_fp,
        d2.cal_anchor_metrics.joint_f1_1 * 100.0,
        d2.cal_anchor_metrics.damage_d,
        d2.cal_anchor_metrics.craft_added_joint_fp,
        (d2.cal_anchor_metrics.joint_f1_1 - d2.cal_baseline_dd4_metrics.joint_f1_1) * 100.0,
    ));
    write_text("reports/RELIABILITY-LEARNING-AUDIT.md", &d2_md)?;
    write_text(
        "receipts/RELIABILITY-LEARNING-SUMMARY.json",
        &Json::obj()
            .put("stage", "D2")
            .put("best_arm", d2.best_arm_name.as_str())
            .put("wall_seconds", sec_d2)
            .put("arms", Json::Arr(d2.arm_reports.clone()))
            .put("acq_baseline_dd4", d2.baseline_dd4_metrics.to_json())
            .put("acq_oof_l1_anchor", d2.oof_anchor_metrics.to_json())
            .put("cal_baseline_dd4", d2.cal_baseline_dd4_metrics.to_json())
            .put("cal_l1_anchor", d2.cal_anchor_metrics.to_json())
            .pretty(),
    )?;
    println!("[D2] Done in {sec_d2:.2}s");

    // Stage D3: L2 Bounded Proposal & Relationship Compatibility
    let t_d3 = Instant::now();
    let d3 = run_d3_compatibility(&acq, &cal, &rt.cap)?;
    let sec_d3 = t_d3.elapsed().as_secs_f64();

    let mut d3_md = String::new();
    d3_md.push_str("# Stage D3 · Bounded Relationship Proposal & Learned Compatibility Study (`CMP0..CMP6`)\n\n");
    d3_md.push_str("- **Contract:** `P_learned <= 24` shortlist per admitted candidate; explicit `NULL` competition option; strict `M_identity` missing-cluster mask.\n");
    d3_md.push_str(&format!("- **Wall time:** `{sec_d3:.2}s`\n\n"));
    d3_md.push_str("## Shortlist Recall vs Deterministic `DD4` and `DD3`\n\n```json\n");
    d3_md.push_str(&d3.proposal_recall_stats.pretty());
    d3_md.push_str("\n```\n\n## Compatibility & Downstream `DA-CAL` Arms\n\n```json\n");
    d3_md.push_str(&Json::Arr(d3.arm_reports.clone()).pretty());
    d3_md.push_str("\n```\n");
    write_text("reports/RELATIONSHIP-PROPOSAL-AND-COMPATIBILITY-STUDY.md", &d3_md)?;
    write_text(
        "receipts/RELATIONSHIP-COMPATIBILITY-SUMMARY.json",
        &Json::obj()
            .put("stage", "D3")
            .put("wall_seconds", sec_d3)
            .put("proposal_recall_stats", d3.proposal_recall_stats.clone())
            .put("arms", Json::Arr(d3.arm_reports.clone()))
            .put("cal_dd4_metrics", d3.cal_dd4_metrics.to_json())
            .put("cal_cmp_metrics", d3.cal_cmp_metrics.to_json())
            .pretty(),
    )?;
    println!("[D3] Done in {sec_d3:.2}s");

    // Trace extraction for D4 & D5 (also include DA-REG base-exposed diagnostic for L4 readout)
    let t_tr = Instant::now();
    let acq_traces = extract_traces_for_partition(&acq, &rt.cap, &d3.pair_model);
    let cal_traces = extract_traces_for_partition(&cal, &rt.cap, &d3.pair_model);
    let _reg_traces = extract_traces_for_partition(&reg, &rt.cap, &d3.pair_model);
    println!(
        "[Traces] acq={}, cal={}, extracted in {:.2}s",
        acq_traces.len(),
        cal_traces.len(),
        t_tr.elapsed().as_secs_f64()
    );

    // Stage D4: L3 Counterfactual Recruitment
    let t_d4 = Instant::now();
    let d4 = run_d4_recruitment(&acq_traces, &cal_traces)?;
    let sec_d4 = t_d4.elapsed().as_secs_f64();
    let mut d4_md = String::new();
    d4_md.push_str("# Stage D4 · Learned Counterfactual Computational Recruitment (`REC0..REC8`)\n\n");
    d4_md.push_str("- **Actions:** `A0 (Stop)`, `A1 (Exact)`, `A2 (Exact+Alias)`, `A3 (DD4)`, `A4 (DD3)`.\n");
    d4_md.push_str("- **Comparator:** `REC6` FIREFLY `CA-3` EIG proxy vs `REC7` Counterfactual Utility-Cost (`Q(h,A3) - lambda * C(h,A3)`) vs `REC8` 2-stage Scout-then-Probe.\n");
    d4_md.push_str(&format!("- **Wall time:** `{sec_d4:.2}s`\n\n```json\n"));
    d4_md.push_str(&Json::Arr(d4.arm_reports.clone()).pretty());
    d4_md.push_str("\n```\n");
    write_text("reports/COUNTERFACTUAL-RECRUITMENT-STUDY.md", &d4_md)?;
    write_text(
        "receipts/COUNTERFACTUAL-RECRUITMENT-SUMMARY.json",
        &Json::obj()
            .put("stage", "D4")
            .put("wall_seconds", sec_d4)
            .put("best_lambda", d4.best_lambda)
            .put("at1_at2_exact_valid_on_sp7", d4.at1_at2_exact_valid_on_sp7)
            .put("arms", Json::Arr(d4.arm_reports.clone()))
            .pretty(),
    )?;
    println!("[D4] Done in {sec_d4:.2}s");

    // Stage D5: L4 Contextual Interpretation & ABI Packaging
    let t_d5 = Instant::now();
    let (d5, gen) =
        run_d5_interpretation(&acq, &cal, &acq_traces, &cal_traces, &rt.cap, &d2, &d3, &d4)?;
    let sec_d5 = t_d5.elapsed().as_secs_f64();

    let gen_dir = Path::new(DV_WM01D_BANK_ROOT).join("generations");
    fs::create_dir_all(&gen_dir).map_err(|e| format!("mkdir generations: {e}"))?;
    let gen_path = gen_dir.join("wm01d_cand.wm01dgen");
    let raw_bytes = gen.encode_bytes()?;
    fs::write(&gen_path, &raw_bytes).map_err(|e| format!("write gen: {e}"))?;

    // Lifecycle check through Wm01dGenerationManager
    let mut mgr = Wm01dGenerationManager::new();
    let located = mgr.locate_file(&gen_path)?;
    assert_eq!(located, raw_bytes.len());
    let decoded = mgr.validate_and_decode()?;
    assert_eq!(decoded.payload_sha256, gen.payload_sha256);
    mgr.bind_and_activate_research(decoded, false)?;
    let _ = Wm01dLearnedGeneration::decode_bytes(&raw_bytes)?;
    mgr.disable();
    mgr.enable()?;
    mgr.reset_document_state();
    mgr.retire()?;
    mgr.restore()?;
    mgr.release();

    let mut d5_md = String::new();
    d5_md.push_str("# Stage D5 · Learned Contextual Interpretation Study (`INT0..INT6`, `CI0..CI7`, `C dw=0`)\n\n");
    d5_md.push_str(&format!("- **Wall time:** `{sec_d5:.2}s`\n"));
    d5_md.push_str(&format!("- **Best Low-Rank `UV^T` rank on `DA-CAL`:** `r = {}`\n", d5.best_rank));
    d5_md.push_str(&format!(
        "- **Observed `AT2` diffs under additive `L4` (non-preserving when `L4` residual applied on eligible witnesses):** `{}`\n\n",
        d5.best_at2_diffs_under_l4
    ));
    d5_md.push_str("## Interpretation Arms (`INT0..INT4`)\n\n```json\n");
    d5_md.push_str(&Json::Arr(d5.arm_reports.clone()).pretty());
    d5_md.push_str("\n```\n\n## `CI0..CI7` Information Source Factorial\n\n```json\n");
    d5_md.push_str(&Json::Arr(d5.factorial_ci_reports.clone()).pretty());
    d5_md.push_str("\n```\n\n## Dense (`INT5`) vs Low-Rank `UV^T` (`INT6 r={4,8,16}`)\n\n```json\n");
    d5_md.push_str(&Json::Arr(d5.low_rank_reports.clone()).pretty());
    d5_md.push_str("\n```\n\n## FIREFLY Protected Null-Space Linear Solve (`C dw = 0`)\n\n```json\n");
    d5_md.push_str(&d5.protected_solve_report.pretty());
    d5_md.push_str("\n```\n");
    write_text("reports/CONTEXTUAL-INTERPRETATION-STUDY.md", &d5_md)?;
    write_text(
        "receipts/CONTEXTUAL-INTERPRETATION-SUMMARY.json",
        &Json::obj()
            .put("stage", "D5")
            .put("wall_seconds", sec_d5)
            .put("best_rank", d5.best_rank as u64)
            .put("at2_diffs_under_l4", d5.best_at2_diffs_under_l4 as u64)
            .put("arms", Json::Arr(d5.arm_reports.clone()))
            .put("factorial_ci", Json::Arr(d5.factorial_ci_reports.clone()))
            .put("dense_vs_lowrank", Json::Arr(d5.low_rank_reports.clone()))
            .put("protected_solve", d5.protected_solve_report.clone())
            .put("generation_file", gen_path.to_string_lossy().as_ref())
            .put("generation_bytes", raw_bytes.len() as u64)
            .put("generation_sha256", gen.payload_sha256.as_str())
            .pretty(),
    )?;

    let mut abi_md = String::new();
    abi_md.push_str("# Contract · Learned Capability ABI (`.wm01dgen`)\n\n");
    abi_md.push_str("- **Magic & Version:** `WM1D` (`4` bytes) + `format_version=1` (`u32 LE`) + `payload_len` (`u32 LE`)\n");
    abi_md.push_str("- **Format:** Deterministic little-endian header + parent `DVRVGEN2` identity/hash + feature schema lock + `fp32` linear & low-rank parameters + SHA-256 payload digest.\n");
    abi_md.push_str("- **Parent generation bound:** `");
    abi_md.push_str(&gen.parent_generation_id);
    abi_md.push_str("` (`sha256=");
    abi_md.push_str(&gen.parent_generation_sha256);
    abi_md.push_str("`)\n");
    abi_md.push_str(&format!("- **Serialized artifact:** `{}` (`{} bytes`, `sha256={}`)\n", gen_path.display(), raw_bytes.len(), gen.payload_sha256));
    abi_md.push_str("- **Lifecycle verified:** `locate -> validate -> decode -> bind -> activate(research) -> disable -> enable -> reset -> retire -> restore -> release`\n");
    abi_md.push_str("- **Boundary:** Production consumers (`RF0`, `R`, `C`) cannot activate `Qualification: HOLD` research generations without an explicit custody grant (`verify_authority_fence`).\n");
    write_text("contracts/LEARNED-CAPABILITY-ABI-CONTRACT.md", &abi_md)?;

    println!(
        "[D2-D5] Complete in {:.2}s. Generation {} bytes, sha256={}",
        t0.elapsed().as_secs_f64(),
        raw_bytes.len(),
        gen.payload_sha256
    );
    Ok(())
}
