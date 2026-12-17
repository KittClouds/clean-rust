mod archive;
mod bench;
mod camera;
mod generator;
mod picker;
mod renderer;
mod viewer;
mod vram_pool;

use anyhow::{bail, Result};
use std::path::PathBuf;

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let lab_dir = PathBuf::from(r"C:\orraenix-data\graph-v2-lab");
    let max_bricks: usize = args
        .windows(2)
        .find(|w| w[0] == "--max-bricks")
        .and_then(|w| w[1].parse().ok())
        .unwrap_or(1024);

    if args.is_empty() || args.iter().any(|a| a == "--help" || a == "-h") {
        println!(
            "Graph Engine V2 (50M+ Scale Native WGPU Lab)\n\
             Usage:\n\
               graph-engine-v2 --bench [--max-bricks 1024]\n\
               graph-engine-v2 --generate <out.phxg2> <nodes> <edges>\n\
               graph-engine-v2 --import-orraenix <out.phxg2>\n\
               graph-engine-v2 --view <archive.phxg2> [--max-bricks 1024]"
        );
        return Ok(());
    }

    if args[0] == "--bench" {
        let report = bench::run_full_benchmark_suite(&lab_dir, max_bricks)?;
        println!("{}", serde_json::to_string_pretty(&report)?);
        return Ok(());
    }

    if args[0] == "--generate" && args.len() >= 4 {
        let out = PathBuf::from(&args[1]);
        let nodes: u64 = args[2].parse()?;
        let edges: u64 = args[3].parse()?;
        let (hdr, secs) = generator::generate_synthetic_archive(&out, nodes, edges)?;
        println!(
            "Generated {} nodes, {} intra + {} cross edges across {} bricks in {:.2}s -> {}",
            hdr.node_count,
            hdr.intra_edge_count,
            hdr.cross_edge_count,
            hdr.brick_count,
            secs,
            out.display()
        );
        return Ok(());
    }

    if args[0] == "--import-orraenix" && args.len() >= 2 {
        let out = PathBuf::from(&args[1]);
        let exe = PathBuf::from(r"D:\orraenix-workbench-r02\orraenix-workspace.exe");
        let cfg = PathBuf::from(r"D:\orraenix-workbench-r02\website-agent.json");
        let (hdr, secs) = generator::import_live_orraenix_archive(&exe, &cfg, &out)?;
        println!(
            "Imported live ORRÆNIX: {} nodes, {} intra + {} cross edges across {} bricks in {:.2}s -> {}",
            hdr.node_count,
            hdr.intra_edge_count,
            hdr.cross_edge_count,
            hdr.brick_count,
            secs,
            out.display()
        );
        return Ok(());
    }

    if args[0] == "--view" && args.len() >= 2 {
        let path = PathBuf::from(&args[1]);
        let archive = archive::GraphArchiveV2::open(&path)?;
        viewer::run_viewer(archive, max_bricks)?;
        return Ok(());
    }

    bail!("Unknown arguments: {args:?}. Use --help.");
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::archive::{dequantize_pos, GraphArchiveV2};
    use crate::camera::CameraV2;
    use crate::generator::generate_synthetic_archive;
    use crate::picker::ray_pick_node;
    use glam::Vec3;

    #[test]
    fn archive_round_trip_quantization_and_silent_ray_pick() -> Result<()> {
        let tmp = std::env::temp_dir().join("graph_engine_v2_test.phxg2");
        let (hdr, _) = generate_synthetic_archive(&tmp, 25_000, 25_000)?;
        assert_eq!(hdr.node_count, 25_000);
        assert_eq!(hdr.brick_count, 7);

        let arch = GraphArchiveV2::open(&tmp)?;
        assert_eq!(arch.bricks().len(), 7);
        let b0 = &arch.bricks()[0];
        let n0 = &arch.brick_nodes(0)[0];
        let p0 = dequantize_pos(n0, b0);
        assert!(p0.iter().all(|v| v.is_finite()));

        // Aim camera directly at n0 and confirm silent spatial ray picker hits it!
        let mut cam = CameraV2::default();
        cam.target = Vec3::from_array(p0);
        cam.distance = 25.0;
        let hit = ray_pick_node(&arch, &cam, 640.0, 360.0, 1280, 720, 14.0);
        assert!(hit.is_some(), "expected ray_pick_node to hit target node at viewport center");
        let _ = std::fs::remove_file(&tmp);
        Ok(())
    }
}
