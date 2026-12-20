use std::path::PathBuf;

use foundry_lab10::run_fdr10_qualification_suite;

fn main() {
    let out_dir = PathBuf::from(r"C:\code land\clean-rust\experiments\orraenix-foundry-fdr10-v01");
    match run_fdr10_qualification_suite(&out_dir) {
        Ok(rep) => {
            println!(
                "FDR-10 QUALIFICATION: tools={} (preserved={}, foundry={}), investigations={}/{}, exact_p95={:.1}us, adaptive_p95={:.1}us, mcp_p95={:.2}ms, graph_p95={:.1}us, mismatches={}, unauthorized={}",
                rep.workbench_total_tools,
                rep.workbench_preserved_r02_tools,
                rep.workbench_foundry_tools,
                rep.investigations.iter().filter(|i| i.parity_match && i.native_ok && i.mcp_ok).count(),
                rep.investigations.len(),
                rep.performance.warm_exact_lookup_p95_us,
                rep.performance.warm_adaptive_retrieval_p95_us,
                rep.performance.warm_mcp_overhead_p95_us / 1000.0,
                rep.performance.bounded_graph_projection_p95_us,
                rep.performance.native_to_mcp_mismatches,
                rep.performance.unauthorized_disclosures,
            );
        }
        Err(e) => {
            eprintln!("FDR-10 ERROR: {e}");
            std::process::exit(1);
        }
    }
}
