//! Hard-Capped Multi-Slot VRAM Brick Pool & Zero-Stutter LRU Streamer.
//!
//! Keeps GPU memory strictly bounded regardless of archive size (even at 50M+ nodes & 50M+ edges):
//! - Default `max_resident_bricks = 1024` => 64 MiB NodeHot pool + 32 MiB EdgeHot pool = **96 MiB VRAM**
//!   for **4,194,304 simultaneous micro-detail nodes + 4,194,304 micro-detail edges**!
//! - Configurable up to `2048` bricks (**192 MiB**, `8.39M` micro-detail nodes + `8.39M` edges),
//!   always strictly below WGPU's `256 MiB` single-buffer ceiling!
//! - All bricks outside the micro-detail pool still render simultaneously via the Macro Density Proxy pass.

use crate::archive::{
    EdgeHot, GraphArchiveV2, NodeHot, EDGES_PER_BRICK_CAP, NODES_PER_BRICK,
};
use crate::camera::{aabb_in_frustum, CameraV2};
use glam::Vec3;

pub const NOT_RESIDENT: u32 = u32::MAX;
/// Per-frame active micro-detail draw budget (256 bricks = 1,048,576 individual SDF spheres
/// + 1,048,576 individual micro edges drawn simultaneously right in front of the camera),
/// while the full `max_resident_bricks` (1024 = 96 MiB) stays hot in VRAM LRU cache.
pub const DEFAULT_ACTIVE_MICRO_BRICKS: usize = 256;

#[allow(dead_code)]
#[derive(Clone, Copy, Debug, Default)]
pub struct StreamFrameMetrics {
    pub visible_frustum_bricks: usize,
    pub wanted_micro_bricks: usize,
    pub resident_bricks: usize,
    pub uploaded_bricks: usize,
    pub uploaded_bytes: u64,
    pub evicted_bricks: usize,
    pub pending_stream_bricks: usize,
    pub active_micro_max_dist: f32,
}

struct SlotState {
    brick_id: Option<u32>,
    last_used_frame: u64,
}

pub struct VramBrickPool {
    pub max_resident_bricks: usize,
    pub node_pool_buffer: wgpu::Buffer,
    pub edge_pool_buffer: wgpu::Buffer,
    pub residency_buffer: wgpu::Buffer,
    brick_to_slot: Vec<u32>,
    slots: Vec<SlotState>,
    free_slots: Vec<u32>,
    frame_clock: u64,
    candidates: Vec<(u32, f32)>,
}

impl VramBrickPool {
    pub fn new(device: &wgpu::Device, total_bricks: usize, max_resident_bricks: usize) -> Self {
        let cap = max_resident_bricks.clamp(16, 2048);
        let node_pool_bytes = (cap * NODES_PER_BRICK * std::mem::size_of::<NodeHot>()) as u64;
        let edge_pool_bytes = (cap * EDGES_PER_BRICK_CAP * std::mem::size_of::<EdgeHot>()) as u64;
        let residency_bytes = ((total_bricks.max(1)) * std::mem::size_of::<u32>()) as u64;

        let node_pool_buffer = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("v2 node brick VRAM pool"),
            size: node_pool_bytes,
            usage: wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        let edge_pool_buffer = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("v2 edge brick VRAM pool"),
            size: edge_pool_bytes,
            usage: wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        let residency_buffer = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("v2 brick residency map"),
            size: residency_bytes.max(64),
            usage: wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });

        let mut free_slots = Vec::with_capacity(cap);
        for s in (0..cap as u32).rev() {
            free_slots.push(s);
        }
        let slots = (0..cap)
            .map(|_| SlotState {
                brick_id: None,
                last_used_frame: 0,
            })
            .collect();

        Self {
            max_resident_bricks: cap,
            node_pool_buffer,
            edge_pool_buffer,
            residency_buffer,
            brick_to_slot: vec![NOT_RESIDENT; total_bricks.max(1)],
            slots,
            free_slots,
            frame_clock: 0,
            candidates: Vec::with_capacity(total_bricks.min(4096)),
        }
    }

    pub fn initialize_gpu_residency(&self, queue: &wgpu::Queue) {
        queue.write_buffer(&self.residency_buffer, 0, bytemuck::cast_slice(&self.brick_to_slot));
    }

    pub fn vram_bytes(&self) -> u64 {
        self.node_pool_buffer.size() + self.edge_pool_buffer.size() + self.residency_buffer.size()
    }

    pub fn resident_count(&self) -> usize {
        self.max_resident_bricks - self.free_slots.len()
    }

    /// Selects visible micro-detail bricks nearest to the camera and streams up to
    /// `max_uploads_per_frame` zero-copy from NVMe mmap into the VRAM LRU pool.
    pub fn stream_for_camera(
        &mut self,
        archive: &GraphArchiveV2,
        camera: &CameraV2,
        width: u32,
        height: u32,
        micro_sse_px: f32,
        max_uploads_per_frame: usize,
        queue: &wgpu::Queue,
    ) -> StreamFrameMetrics {
        self.frame_clock += 1;
        let now = self.frame_clock;
        let bricks = archive.bricks();
        let planes = camera.frustum_planes(width, height);
        let eye = camera.eye();
        let sse_scale = (height.max(1) as f32) / (2.0 * (camera.fov_y * 0.5).tan());

        self.candidates.clear();
        let mut visible_frustum = 0usize;

        for (idx, b) in bricks.iter().enumerate() {
            if !aabb_in_frustum(b.aabb_min, b.aabb_max, &planes) {
                continue;
            }
            visible_frustum += 1;
            let c = Vec3::from_array(b.centroid);
            let dist = (c - eye).length().max(0.25);
            let projected_px = (b.proxy_radius / dist) * sse_scale;
            if projected_px >= micro_sse_px {
                self.candidates.push((idx as u32, dist));
            }
        }

        // Prioritize closest micro-detail bricks first!
        self.candidates
            .sort_unstable_by(|a, b| a.1.total_cmp(&b.1));
        let active_budget = DEFAULT_ACTIVE_MICRO_BRICKS.min(self.max_resident_bricks);
        let budget_count = self.candidates.len().min(active_budget);
        let active_micro_max_dist = if self.candidates.len() > active_budget {
            self.candidates[active_budget - 1].1
        } else {
            f32::MAX
        };

        // Pass 1: Touch all already-resident wanted bricks so LRU never evicts an active brick.
        let mut missing: Vec<u32> = Vec::new();
        for &(brick_id, _) in &self.candidates[..budget_count] {
            let slot = self.brick_to_slot[brick_id as usize];
            if slot != NOT_RESIDENT {
                self.slots[slot as usize].last_used_frame = now;
            } else {
                missing.push(brick_id);
            }
        }

        // Pass 2: Stream up to `max_uploads_per_frame` missing bricks straight from mmap -> VRAM.
        let mut uploaded = 0usize;
        let mut uploaded_bytes = 0u64;
        let mut evicted = 0usize;
        let mut residency_dirty = false;

        let node_stride_bytes = (NODES_PER_BRICK * std::mem::size_of::<NodeHot>()) as u64;
        let edge_stride_bytes = (EDGES_PER_BRICK_CAP * std::mem::size_of::<EdgeHot>()) as u64;

        for brick_id in missing.iter().copied().take(max_uploads_per_frame) {
            let slot = if let Some(free) = self.free_slots.pop() {
                free
            } else {
                // Find least-recently-used slot not touched this frame.
                let mut victim = None;
                let mut oldest = now;
                for (si, st) in self.slots.iter().enumerate() {
                    if st.last_used_frame < oldest {
                        oldest = st.last_used_frame;
                        victim = Some(si as u32);
                    }
                }
                let Some(v) = victim else {
                    break;
                };
                if let Some(old_brick) = self.slots[v as usize].brick_id.take() {
                    self.brick_to_slot[old_brick as usize] = NOT_RESIDENT;
                    evicted += 1;
                }
                v
            };

            let nodes = archive.brick_nodes(brick_id as usize);
            let edges = archive.brick_edges(brick_id as usize);
            let node_bytes: &[u8] = bytemuck::cast_slice(nodes);
            let edge_bytes: &[u8] = bytemuck::cast_slice(edges);

            queue.write_buffer(
                &self.node_pool_buffer,
                (slot as u64) * node_stride_bytes,
                node_bytes,
            );
            if !edge_bytes.is_empty() {
                queue.write_buffer(
                    &self.edge_pool_buffer,
                    (slot as u64) * edge_stride_bytes,
                    edge_bytes,
                );
            }

            self.brick_to_slot[brick_id as usize] = slot;
            self.slots[slot as usize] = SlotState {
                brick_id: Some(brick_id),
                last_used_frame: now,
            };
            uploaded += 1;
            uploaded_bytes += (node_bytes.len() + edge_bytes.len()) as u64;
            residency_dirty = true;
        }

        if residency_dirty {
            queue.write_buffer(
                &self.residency_buffer,
                0,
                bytemuck::cast_slice(&self.brick_to_slot),
            );
        }

        StreamFrameMetrics {
            visible_frustum_bricks: visible_frustum,
            wanted_micro_bricks: budget_count,
            resident_bricks: self.resident_count(),
            uploaded_bricks: uploaded,
            uploaded_bytes,
            evicted_bricks: evicted,
            pending_stream_bricks: missing.len().saturating_sub(uploaded),
            active_micro_max_dist,
        }
    }
}
