//! Zero-GPU-Pass Silent Spatial Brick-Tree CPU Picker for Live Interactive Scenes.
//!
//! Eliminates V1's full-resolution `R32Uint` GPU picking pass & staging readback
//! (which combined with `PresentMode::Mailbox` to cause RTX 3080 hover coil whine)
//! while preserving 100% of V1's exact picking contract:
//! - Exact `GpuScene::node_visible_in_view(slot, active_view)` admission parity
//! - Exact V1 screen-space pick diameter:
//!   `visual_diameter = clamp(radius * 2.02 * role_scale(role), 3.50, 34.0) * 1.3662`
//!   `pick_diameter   = clamp(visual_diameter * 0.7 + 6.0, 7.0, 18.0)`
//! - Exact depth-nearest (`ndc.z`) tie-breaking in both 3D Spatial and 2D Map projections.

use crate::brick_engine::ray_aabb_slab;
use crate::camera::Camera;
use crate::gpu_scene::GpuScene;
use glam::Vec3;
use graph_model::NodeId;
use phoenix_scene_contract::{GraphProjection, GraphViewState};

const BRICK_LEAF_SIZE: usize = 256;
const NODE_SCREEN_SCALE: f32 = 1.3662;
const NODE_DIAMETER_SCALE: f32 = 2.02;
const NODE_MIN_DIAMETER_PX: f32 = 3.50;
const NODE_MAX_DIAMETER_PX: f32 = 34.0;
const VISUAL_ROLE_MASK: u16 = 3840;
const VISUAL_ROLE_SHIFT: u16 = 8;

#[inline]
fn role_scale(flags: u16) -> f32 {
    match (flags & VISUAL_ROLE_MASK) >> VISUAL_ROLE_SHIFT {
        1 => 1.72,
        2 => 1.22,
        3 => 1.48,
        4 => 1.95,
        5 => 1.82,
        _ => 1.0,
    }
}

#[inline]
fn pick_radius_px(node_radius: f32, flags: u16) -> f32 {
    let visual_diameter = (node_radius * NODE_DIAMETER_SCALE * role_scale(flags))
        .clamp(NODE_MIN_DIAMETER_PX, NODE_MAX_DIAMETER_PX)
        * NODE_SCREEN_SCALE;
    let pick_diameter = (visual_diameter * 0.7 + 6.0).clamp(7.0, 18.0);
    pick_diameter * 0.5
}

struct PickBrick {
    min: Vec3,
    max: Vec3,
    start: usize,
    count: usize,
}

#[derive(Default)]
pub(crate) struct SilentScenePicker {
    bricks: Vec<PickBrick>,
    slots: Vec<u32>,
    dirty: bool,
}

impl SilentScenePicker {
    pub(crate) fn mark_dirty(&mut self) {
        self.dirty = true;
    }

    pub(crate) fn rebuild_if_dirty(&mut self, scene: &GpuScene) {
        if !self.dirty {
            return;
        }
        self.bricks.clear();
        self.slots.clear();

        let state = scene.state();
        let node_count = state.node_count();
        if node_count == 0 {
            self.dirty = false;
            return;
        }

        // Gather occupied slots and sort by 3D Morton code for tight spatial brick AABBs.
        let mut world_min = Vec3::splat(f32::INFINITY);
        let mut world_max = Vec3::splat(f32::NEG_INFINITY);
        let mut entries: Vec<(u32, Vec3)> = Vec::with_capacity(node_count);
        for (slot, node) in state.nodes_with_slots() {
            let p = Vec3::from_array(node.position);
            if p.is_finite() {
                world_min = world_min.min(p);
                world_max = world_max.max(p);
                entries.push((slot as u32, p));
            }
        }
        if entries.is_empty() {
            self.dirty = false;
            return;
        }

        let extent = (world_max - world_min).max(Vec3::splat(1e-4));
        let inv_extent = Vec3::ONE / extent;
        let mut morton_entries: Vec<(u64, u32, Vec3)> = entries
            .into_iter()
            .map(|(slot, p)| {
                let n = ((p - world_min) * inv_extent).clamp(Vec3::ZERO, Vec3::ONE);
                let mx = (n.x * 1023.0) as u32;
                let my = (n.y * 1023.0) as u32;
                let mz = (n.z * 1023.0) as u32;
                (morton_3d(mx, my, mz), slot, p)
            })
            .collect();
        morton_entries.sort_unstable_by_key(|e| e.0);

        self.slots.reserve(morton_entries.len());
        for chunk in morton_entries.chunks(BRICK_LEAF_SIZE) {
            let start = self.slots.len();
            let mut bmin = Vec3::splat(f32::INFINITY);
            let mut bmax = Vec3::splat(f32::NEG_INFINITY);
            for &(_, slot, p) in chunk {
                bmin = bmin.min(p);
                bmax = bmax.max(p);
                self.slots.push(slot);
            }
            self.bricks.push(PickBrick {
                min: bmin,
                max: bmax,
                start,
                count: chunk.len(),
            });
        }
        self.dirty = false;
    }

    /// Silent zero-GPU-pass pick matching V1's exact screen-space circle & visibility rules.
    pub(crate) fn pick(
        &mut self,
        scene: &GpuScene,
        camera: &Camera,
        view: GraphViewState,
        px: f32,
        py: f32,
    ) -> Option<NodeId> {
        self.rebuild_if_dirty(scene);
        if self.bricks.is_empty() {
            return None;
        }
        let (ray_origin, ray_dir) = camera.viewport_to_ray(px, py);
        if ray_dir.length_squared() < 1e-8 {
            return None;
        }
        let inv_dir = Vec3::new(
            if ray_dir.x.abs() > 1e-8 {
                1.0 / ray_dir.x
            } else {
                1e8
            },
            if ray_dir.y.abs() > 1e-8 {
                1.0 / ray_dir.y
            } else {
                1e8
            },
            if ray_dir.z.abs() > 1e-8 {
                1.0 / ray_dir.z
            } else {
                1e8
            },
        );
        let (_, height) = camera.viewport_size();
        let is_ortho = camera.projection() == GraphProjection::Map;
        let ortho_wpp = 2.0 * camera.distance() / (height.max(1) as f32);
        let tan_half_fov = (std::f32::consts::FRAC_PI_4 * 0.5).tan();
        let max_pick_px = 10.0_f32; // >= max pick radius (18 / 2 = 9 px) + safety margin

        let state = scene.state();
        let mut best: Option<(f32, f32, NodeId)> = None; // (ndc_z, dist2_px, id)

        for brick in &self.bricks {
            let center = (brick.min + brick.max) * 0.5;
            let pad = if is_ortho {
                max_pick_px * ortho_wpp
            } else {
                let d = (center - ray_origin).length().max(0.5);
                max_pick_px * (2.0 * d * tan_half_fov / height.max(1) as f32)
            };
            if ray_aabb_slab(
                ray_origin,
                inv_dir,
                brick.min - Vec3::splat(pad),
                brick.max + Vec3::splat(pad),
            )
            .is_none()
            {
                continue;
            }

            for &slot in &self.slots[brick.start..brick.start + brick.count] {
                if !scene.node_visible_in_view(slot as usize, view) {
                    continue;
                }
                let Some(node) = state.node_at_slot(slot) else {
                    continue;
                };
                let Some((sx, sy, ndc_z)) = camera.project_to_viewport(node.position) else {
                    continue;
                };
                let dx = sx - px;
                let dy = sy - py;
                let dist2 = dx * dx + dy * dy;
                let r = pick_radius_px(node.radius, node.flags);
                if dist2 <= r * r {
                    let better = match best {
                        None => true,
                        Some((best_z, best_d2, _)) => {
                            ndc_z < best_z - 1e-5
                                || ((ndc_z - best_z).abs() <= 1e-5 && dist2 < best_d2)
                        }
                    };
                    if better {
                        best = Some((ndc_z, dist2, node.id));
                    }
                }
            }
        }

        best.map(|(_, _, id)| id)
    }
}

#[inline]
fn split_by_3(mut a: u32) -> u64 {
    a &= 0x3FF;
    let mut x = a as u64;
    x = (x | (x << 16)) & 0x0000_00FF_0000_FFFF;
    x = (x | (x << 8)) & 0x000F_00F0_0F00_F00F;
    x = (x | (x << 4)) & 0x00C3_0C30_C30C_30C3;
    x = (x | (x << 2)) & 0x0924_9249_2492_4924;
    x
}

#[inline]
fn morton_3d(x: u32, y: u32, z: u32) -> u64 {
    split_by_3(x) | (split_by_3(y) << 1) | (split_by_3(z) << 2)
}
