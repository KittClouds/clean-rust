//! Times first (verifying) and second access to each manifold's pages.
//! cold_pages <archive.psa>
use phoenix_scene_archive::{ArchiveManifold, PageKey, PageKind, PhoenixSceneArchiveV1};
use std::time::Instant;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let path = std::env::args().nth(1).ok_or("archive path")?;
    let started = Instant::now();
    let archive = PhoenixSceneArchiveV1::open(&path)?;
    println!("open {:?}", started.elapsed());
    for manifold in ArchiveManifold::ALL {
        for pass in ["cold", "warm"] {
            let started = Instant::now();
            let mut bytes = 0;
            for kind in [
                PageKind::Positions,
                PageKind::Guides,
                PageKind::StraightPaths,
                PageKind::CurvedPaths,
                PageKind::BundledPaths,
            ] {
                let key = PageKey::manifold(kind, manifold);
                if archive.has_page(key) {
                    bytes += archive.page(key)?.bytes.len();
                }
            }
            println!("{manifold:?} {pass}: {bytes} bytes in {:?}", started.elapsed());
        }
    }
    Ok(())
}
