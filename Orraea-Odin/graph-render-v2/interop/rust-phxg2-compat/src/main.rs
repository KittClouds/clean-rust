use std::path::Path;

#[derive(Debug)]
pub enum RenderError {
    BrickArchive(String),
}

#[path = "../../../../../systems/orraenix-r11-fdr11-v02-rc/crates/graph-render-wgpu/src/brick_archive.rs"]
mod brick_archive;

fn verify(path: &Path) {
    let archive = brick_archive::GraphArchiveV2::open(path)
        .unwrap_or_else(|error| panic!("Rust PHXG2 open failed for {}: {error:?}", path.display()));
    let bricks = archive.bricks();
    let nodes: u64 = bricks.iter().map(|brick| u64::from(brick.node_count)).sum();
    let intra: u64 = bricks.iter().map(|brick| u64::from(brick.edge_count)).sum();
    assert_eq!(nodes, archive.header.node_count);
    assert_eq!(intra, archive.header.intra_edge_count);
    assert_eq!(archive.total_edge_count(), archive.header.intra_edge_count + archive.header.cross_edge_count);

    for (brick_id, brick) in bricks.iter().enumerate() {
        assert!(usize::try_from(brick.edge_count).unwrap() <= brick_archive::EDGES_PER_BRICK_CAP);
        for edge in archive.brick_edges(brick_id) {
            assert!(u32::from(edge.src_local) < brick.node_count);
            assert!(u32::from(edge.dst_local) < brick.node_count);
        }
    }
    let cross = archive.cross_edges();
    assert_eq!(cross.len() as u64, archive.header.cross_edge_count);
    println!(
        "Rust GraphArchiveV2::open verified {}: nodes={} intra={} cross={} bricks={}",
        path.display(),
        archive.header.node_count,
        archive.header.intra_edge_count,
        archive.header.cross_edge_count,
        archive.header.brick_count,
    );
}

fn main() {
    let args: Vec<_> = std::env::args_os().skip(1).collect();
    assert!(!args.is_empty(), "provide one or more PHXG2 archive paths");
    for path in args {
        verify(Path::new(&path));
    }
}
