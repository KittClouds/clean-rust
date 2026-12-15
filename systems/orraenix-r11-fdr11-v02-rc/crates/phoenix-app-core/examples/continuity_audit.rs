//! Prints the first 30 deterministic review candidates from an isolated workspace.

use phoenix_app_core::PhoenixKernel;
use std::{error::Error, path::PathBuf, time::Instant};

fn main() -> Result<(), Box<dyn Error>> {
    let mut args = std::env::args_os().skip(1).map(PathBuf::from);
    let workspace = args.next().ok_or("expected a copied workspace.json")?;
    let publication_root = args
        .next()
        .ok_or("expected an explicit scene publication root")?;
    if args.next().is_some() {
        return Err("usage: continuity_audit <workspace.json> <scene-publication-root>".into());
    }
    let kernel = PhoenixKernel::start_production_at_root(workspace, publication_root)?;
    let snapshot = kernel.snapshot()?;
    let start = Instant::now();
    let review = kernel.scan_continuity()?;
    println!(
        "note={} graph={} candidates={} unresolved_assertions={} scan={:?}",
        review.scanned_note.0,
        review.has_verified_graph,
        review.findings.len(),
        review.unresolved_assertions,
        start.elapsed(),
    );
    let label = |id| {
        snapshot
            .entity_registry
            .entities()
            .iter()
            .find(|entity| entity.id == id)
            .map_or("(removed)", |entity| entity.label.as_str())
    };
    for (index, row) in review.findings.iter().take(30).enumerate() {
        println!(
            "{}. {} / {} / {:?}",
            index + 1,
            label(row.entity),
            row.reason.other_entity().map_or("", label),
            row.reason,
        );
        for evidence in [row.a, row.b] {
            println!(
                "  {}@{} {}..{} {:?}",
                evidence.lease.entry_id.0,
                evidence.lease.revision.0,
                evidence.start,
                evidence.end,
                review.quote(evidence).ok_or("unavailable bound evidence")?,
            );
        }
    }
    kernel.shutdown()?;
    Ok(())
}
