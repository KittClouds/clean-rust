use std::path::PathBuf;

use foundry_lab9::run_complete_suite;

fn main() {
    let out_dir = PathBuf::from(
        r"C:\code land\clean-rust\experiments\orraenix-foundry-fdr09-v01",
    );
    match run_complete_suite(&out_dir) {
        Ok(res) => {
            println!(
                "FDR-09 COMPLETE: baseline={} files ({} syms), Chrysalis speedup={:.1}x, GENESIS speedup={:.1}x, Pharos speedup={:.1}x",
                res.baseline.corpus_files,
                res.baseline.corpus_symbols,
                res.baseline.speedup_chrysalis_x,
                res.baseline.speedup_genesis_x,
                res.baseline.speedup_pharos_x
            );
            println!(
                "Recovery 15/15: passed={}/{}",
                res.recovery.passed_classes, res.recovery.total_classes
            );
            println!(
                "Endurance: edits={}, million_events_ms={:.2}, body_zero_e1={}, ws_zero_rebuild={}, self_guard={}, parity_eq={}",
                res.endurance.individual_source_edits,
                res.endurance.million_event_ingest_ms,
                res.endurance.zero_waste_body_edits_with_zero_e1_calls,
                res.endurance.zero_waste_ws_edits_with_zero_rebuilds,
                res.endurance.self_trigger_guard_verified,
                res.endurance.final_parity_after_endurance.equivalent
            );
            println!(
                "Real census: files={}, syms={}, inc_edit_ms={:.2}, reused_parts={}, parity_eq={}",
                res.real_census.real_files_loaded,
                res.real_census.real_symbols_indexed,
                res.real_census.incremental_single_file_edit_ms,
                res.real_census.incremental_reused_partitions,
                res.real_census.post_edit_parity.equivalent
            );
        }
        Err(e) => {
            eprintln!("FDR-09 ERROR: {e}");
            std::process::exit(1);
        }
    }
}
