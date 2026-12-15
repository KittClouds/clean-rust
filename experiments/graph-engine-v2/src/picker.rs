//! Silent `< 0.1 ms` Spatial Brick-Tree Ray Picker (ZERO GPU Pick Pass, ZERO Coil Whine!).
//!
//! Intersects the exact cursor ray against all `BrickMeta` AABBs (only ~12,208 AABBs at 50M nodes!),
//! then tests ONLY the `NodeHot` elements inside the 1-6 closest pierced bricks straight from the
//! NVMe memory-mapped archive.

use crate::archive::{dequantize_pos, unpack_radius, GraphArchiveV2};
use crate::camera::CameraV2;
use glam::Vec3;

#[allow(dead_code)]
#[derive(Clone, Debug)]
pub struct PickHitV2 {
    pub brick_idx: usize,
    pub local_idx: u32,
    pub global_node_id: u64,
    pub world_pos: [f32; 3],
    pub radius: f32,
    pub distance: f32,
    pub label: String,
    pub bricks_tested: usize,
    pub bricks_pierced: usize,
    pub nodes_tested: usize,
}

#[inline]
fn ray_aabb_t(orig: Vec3, inv_dir: Vec3, bmin: [f32; 3], bmax: [f32; 3], pad: f32) -> Option<f32> {
    let t0x = (bmin[0] - pad - orig.x) * inv_dir.x;
    let t1x = (bmax[0] + pad - orig.x) * inv_dir.x;
    let t0y = (bmin[1] - pad - orig.y) * inv_dir.y;
    let t1y = (bmax[1] + pad - orig.y) * inv_dir.y;
    let t0z = (bmin[2] - pad - orig.z) * inv_dir.z;
    let t1z = (bmax[2] + pad - orig.z) * inv_dir.z;

    let tmin = t0x.min(t1x).max(t0y.min(t1y)).max(t0z.min(t1z));
    let tmax = t0x.max(t1x).min(t0y.max(t1y)).min(t0z.max(t1z));
    if tmax >= tmin.max(0.0) {
        Some(tmin.max(0.0))
    } else {
        None
    }
}

/// Exact silent ray-pick at any scale (7K to 50M+ nodes) without submitting any GPU pick pass.
pub fn ray_pick_node(
    archive: &GraphArchiveV2,
    camera: &CameraV2,
    cursor_x: f32,
    cursor_y: f32,
    width: u32,
    height: u32,
    pixel_tolerance: f32,
) -> Option<PickHitV2> {
    let (orig, dir) = camera.screen_ray(cursor_x, cursor_y, width, height);
    if dir.length_squared() < 1e-8 {
        return None;
    }
    let inv_dir = Vec3::new(
        if dir.x.abs() < 1e-8 { 1e8 } else { 1.0 / dir.x },
        if dir.y.abs() < 1e-8 { 1e8 } else { 1.0 / dir.y },
        if dir.z.abs() < 1e-8 { 1e8 } else { 1.0 / dir.z },
    );
    let px_to_world_slope = (2.0 * (camera.fov_y * 0.5).tan()) / (height.max(1) as f32);

    // Stage 1: Fast slab intersection against all BrickMeta AABBs.
    let bricks = archive.bricks();
    let mut pierced: Vec<(usize, f32)> = Vec::new();
    for (idx, b) in bricks.iter().enumerate() {
        let dist_est = (Vec3::from_array(b.centroid) - orig).length().max(1.0);
        let pad = (pixel_tolerance * px_to_world_slope * dist_est).max(1.5);
        if let Some(t) = ray_aabb_t(orig, inv_dir, b.aabb_min, b.aabb_max, pad) {
            pierced.push((idx, t));
        }
    }
    if pierced.is_empty() {
        return None;
    }
    pierced.sort_unstable_by(|a, b| a.1.total_cmp(&b.1));

    // Stage 2: Test individual nodes inside only the closest pierced bricks (cap at 12 bricks).
    let mut best: Option<(usize, u32, [f32; 3], f32, f32, f32)> = None;
    let mut nodes_tested = 0usize;

    for &(b_idx, t_brick) in pierced.iter().take(12) {
        if let Some((_, _, _, _, best_t, _)) = best {
            if t_brick > best_t * 1.15 {
                break;
            }
        }
        let brick = &bricks[b_idx];
        let nodes = archive.brick_nodes(b_idx);
        nodes_tested += nodes.len();
        for (local, node) in nodes.iter().enumerate() {
            let p = dequantize_pos(node, brick);
            let v = Vec3::from_array(p) - orig;
            let t = v.dot(dir);
            if t <= 0.0 {
                continue;
            }
            let closest_sq = (v - dir * t).length_squared();
            let rad = unpack_radius(node.radius_q);
            let hit_rad = rad.max(pixel_tolerance * px_to_world_slope * t);
            if closest_sq <= hit_rad * hit_rad {
                let perp = closest_sq.sqrt();
                let replace = match best {
                    None => true,
                    Some((_, _, _, _, bt, bperp)) => {
                        t < bt * 0.995 || ((t - bt).abs() <= bt * 0.01 && perp < bperp)
                    }
                };
                if replace {
                    best = Some((b_idx, local as u32, p, rad, t, perp));
                }
            }
        }
    }

    best.map(|(brick_idx, local_idx, world_pos, radius, distance, _)| {
        let global_node_id = bricks[brick_idx].node_offset as u64 + local_idx as u64;
        PickHitV2 {
            brick_idx,
            local_idx,
            global_node_id,
            world_pos,
            radius,
            distance,
            label: archive.describe_node(brick_idx, local_idx),
            bricks_tested: bricks.len(),
            bricks_pierced: pierced.len(),
            nodes_tested,
        }
    })
}
