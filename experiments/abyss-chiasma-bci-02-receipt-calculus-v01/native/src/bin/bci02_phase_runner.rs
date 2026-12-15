#![forbid(unsafe_code)]

use std::path::Path;
use std::time::Instant;

use abyss_bci02_native::phase_b_resurrection::run_phase_b;
use abyss_bci02_native::phase_c_forgetting_and_geometry::run_phase_c;
use abyss_bci02_native::phase_d_algebra::run_phase_d;
use abyss_bci02_native::phase_e_numerical::run_phase_e;
use abyss_bci02_native::phase_f_continuity::{
    run_phase_f_integrated_and_controls, run_rc_h10_autonomous_audit,
};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let base = Path::new(r"C:\code land\clean-rust\experiments\abyss-chiasma-bci-02-receipt-calculus-v01");
    let pop_dir = base.join("foundation-v04/populations");
    let named_path = base.join("foundation-v04/named-confirmation-v04.json");
    let res_dir = base.join("native/results");
    std::fs::create_dir_all(&res_dir)?;

    let args: Vec<String> = std::env::args().collect();
    let phase = args.get(1).map(|s| s.as_str()).unwrap_or("ALL");

    if phase == "ALL" || phase == "B" {
        let t = Instant::now();
        let rb = run_phase_b(&pop_dir, &named_path)?;
        std::fs::write(res_dir.join("PHASE-B-RESULT-V05.json"), rb.to_json() + "\n")?;
        println!(
            "Phase B ok in {:?} | models={}, ctx={}, tog={}, mismatch={}, cert_fail={}",
            t.elapsed(), rb.models_checked, rb.context_checks, rb.toggle_checks, rb.oracle_mismatches, rb.certificate_failures
        );
        assert_eq!(rb.oracle_mismatches, 0);
        assert_eq!(rb.certificate_failures, 0);
    }

    if phase == "ALL" || phase == "C" {
        let t = Instant::now();
        let rc = run_phase_c(&pop_dir, &named_path)?;
        std::fs::write(res_dir.join("PHASE-C-RESULT-V05.json"), rc.to_json() + "\n")?;
        println!(
            "Phase C ok in {:?} | chamber_steps={} (mismatch={}), geom_steps={} (mismatch={})",
            t.elapsed(), rc.chamber_steps, rc.chamber_oracle_mismatches, rc.geometry_steps, rc.geometry_polygon_mismatches
        );
        assert_eq!(rc.chamber_oracle_mismatches, 0);
        assert_eq!(rc.geometry_polygon_mismatches, 0);
    }

    if phase == "ALL" || phase == "D" {
        let t = Instant::now();
        let rd = run_phase_d(&pop_dir, &named_path)?;
        std::fs::write(res_dir.join("PHASE-D-RESULT-V05.json"), rd.to_json() + "\n")?;
        println!(
            "Phase D ok in {:?} | cases={}, ctx={}, mismatch={}, omitted_rej={}",
            t.elapsed(), rd.cases_checked, rd.context_checks, rd.mismatches, rd.omitted_minimal_controls_rejected
        );
        assert_eq!(rd.mismatches, 0);
    }

    if phase == "ALL" || phase == "E" {
        let t = Instant::now();
        let re = run_phase_e(&pop_dir, &named_path)?;
        std::fs::write(res_dir.join("PHASE-E-RESULT-V05.json"), re.to_json() + "\n")?;
        println!(
            "Phase E ok in {:?} | records={}, mismatch={}, finite_iv={}, ov_refusal={}, hists={}",
            t.elapsed(), re.records_checked, re.mismatches, re.finite_intervals, re.overflow_refusals, re.cumulative_histories
        );
        assert_eq!(re.mismatches, 0);
    }

    if phase == "ALL" || phase == "F" {
        let t = Instant::now();
        let rec_dir = base.join("native/runs/phase_f_recovery_fixtures");
        let rf = run_phase_f_integrated_and_controls(&pop_dir, &named_path, &rec_dir)?;
        std::fs::write(res_dir.join("PHASE-F-RESULT-V05.json"), rf.to_json() + "\n")?;
        println!(
            "Phase F integrated ok in {:?} | tx={}, fin_mis={}, num_mis={}, h10_sel={}, h10_alt={}",
            t.elapsed(), rf.transactions_checked, rf.finite_mismatches, rf.numerical_mismatches, rf.rc_h10_autonomous_selections, rf.rc_h10_alternative_baseline_recoveries
        );
        assert_eq!(rf.finite_mismatches, 0);
        assert_eq!(rf.numerical_mismatches, 0);
    }

    if phase == "H10_AUDIT" {
        let t = Instant::now();
        let audit_json = run_rc_h10_autonomous_audit(&pop_dir)?;
        std::fs::write(res_dir.join("PHASE-F-H10-AUDIT-V06.json"), audit_json + "\n")?;
        println!("Phase F RC-H10 Autonomous Audit ok in {:?}", t.elapsed());
    }

    Ok(())
}
