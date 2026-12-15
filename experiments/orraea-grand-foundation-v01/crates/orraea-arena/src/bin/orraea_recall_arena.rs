use std::path::PathBuf;

use orraea_arena::longmemeval::run_longmemeval;
use orraea_arena::tours::run_all_integrated_tours;

fn opt_val(args: &[String], flag: &str) -> Option<String> {
    args.iter()
        .position(|a| a == flag)
        .and_then(|i| args.get(i + 1))
        .cloned()
}

fn has_flag(args: &[String], flag: &str) -> bool {
    args.iter().any(|a| a == flag)
}

fn main() -> Result<(), String> {
    let args: Vec<String> = std::env::args().collect();
    let ep = opt_val(&args, "--ep").unwrap_or_else(|| "cuda".into());
    let run_tours = !has_flag(&args, "--skip-tours");
    let run_lme = !has_flag(&args, "--skip-lme");
    let lme_limit = opt_val(&args, "--lme-limit").and_then(|s| s.parse::<usize>().ok());
    let first_breath = has_flag(&args, "--first-breath");
    if first_breath && opt_val(&args, "--lme-out").is_none() {
        return Err("--first-breath requires a new explicit --lme-out path".into());
    }

    let tours_out = PathBuf::from(
        opt_val(&args, "--tours-out")
            .unwrap_or_else(|| "docs/ORRAEA-II-INTEGRATED-TOURS-RECEIPT.json".into()),
    );
    let lme_out = PathBuf::from(
        opt_val(&args, "--lme-out")
            .unwrap_or_else(|| "docs/ORRAEA-II-LONGMEMEVAL-S-RECEIPT.json".into()),
    );
    let workload_path = PathBuf::from(
        opt_val(&args, "--workload")
            .unwrap_or_else(|| r"D:\phoenix-memory-cut0\longmemeval-small.plmw".into()),
    );
    let gold_path = PathBuf::from(
        opt_val(&args, "--gold")
            .unwrap_or_else(|| r"D:\phoenix-memory-cut0\longmemeval-small.plmg".into()),
    );
    if first_breath && lme_out.exists() {
        return Err("First Breath receipt path already exists".into());
    }

    if run_tours {
        eprintln!("[orraea_recall_arena] Running Section 28 integrated tours (ep={ep})...");
        let receipt = run_all_integrated_tours(&ep, &tours_out)?;
        println!(
            "Integrated Tours: passed={} total_elapsed_ms={:.2} out={}",
            receipt.all_passed,
            receipt.total_elapsed_ms,
            tours_out.display()
        );
        if !receipt.all_passed {
            return Err("one or more integrated tours failed!".into());
        }
    }

    if run_lme {
        eprintln!(
            "[orraea_recall_arena] Running Official Cleaned LongMemEval-S (ep={ep}, limit={lme_limit:?})..."
        );
        let report =
            run_longmemeval(&workload_path, &gold_path, &ep, lme_limit, &lme_out, first_breath)?;
        if first_breath && report.first_breath.as_ref().and_then(|f| f["completed_cases"].as_u64())
            != Some(report.total_cases_executed as u64)
        {
            return Err(format!("First Breath did not complete all cases. See {}", lme_out.display()));
        }
        println!(
            "LongMemEval-S ({} cases, {} sessions, {} unique GPU vectors): eval_wall={:.1}ms out={}",
            report.total_cases_executed,
            report.total_sessions_ingested,
            report.unique_session_embeddings_computed,
            report.evaluation_wall_ms,
            lme_out.display()
        );
        for arm in &report.arms {
            println!(
                "  {} | Hit@1={:.3} Hit@5={:.3} Hit@10={:.3} MRR={:.4} AllSupp@10={:.3} DelivHit@Budget={:.3} p50={}us",
                arm.arm_id,
                arm.hit_at_1,
                arm.hit_at_5,
                arm.hit_at_10,
                arm.mrr,
                arm.all_supporting_at_10,
                arm.delivered_hit_at_budget,
                arm.query_p50_us
            );
        }
    }
    Ok(())
}
