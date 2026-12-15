//! Graph Engine V2 — GPU-Driven Spatial Brick Engine & Hard-Capped VRAM LRU Pool.
//!
//! Renders zero-copy `mmap`'d `PHXG2` archives from 7K up to 50M+ nodes & 50M+ edges
//! directly inside ORRÆNIX R01's embedded WGPU viewport:
//! - Configurable VRAM Pool Tier (`48 MiB`, `96 MiB`, `192 MiB`, strictly < 256 MiB WGPU cap)
//! - Nearest-256 active micro-brick cutoff (`1.05M` simultaneous live SDF spheres + `1.05M` edges)
//! - Phase 3 smooth Macro<->Micro SSE cross-fade band (`[sse_lo, sse_hi]`)
//! - Phase 3 live LOD heatmap toggle (`lod_debug`)
//! - Zero-GPU-pass silent spatial brick-tree CPU ray picker with `O(1)` cold label lookup.

use crate::brick_archive::{
    dequantize_pos, dequantize_radius, BrickMeta, CrossEdgeHot, EdgeHot, GraphArchiveV2, NodeHot,
    EDGES_PER_BRICK_CAP, NODES_PER_BRICK,
};
use crate::camera::Camera;
use crate::RenderError;
use bytemuck::{Pod, Zeroable};
use glam::{Vec3, Vec4};
use phoenix_scene_contract::GraphProjection;
use std::path::{Path, PathBuf};

pub const NOT_RESIDENT: u32 = u32::MAX;
pub const DEFAULT_ACTIVE_MICRO_BRICKS: usize = 256;

#[derive(Clone, Copy, Debug, Eq, PartialEq, Default)]
pub enum VramPoolTier {
    /// 512 resident bricks = 48 MiB VRAM (2.10M cached micro nodes + 2.10M edges)
    Compact48MiB,
    /// 1024 resident bricks = 96 MiB VRAM (4.19M cached micro nodes + 4.19M edges)
    #[default]
    Standard96MiB,
    /// 2048 resident bricks = 192 MiB VRAM (8.39M cached micro nodes + 8.39M edges)
    Ultra192MiB,
}

impl VramPoolTier {
    #[must_use]
    pub const fn max_bricks(self) -> usize {
        match self {
            Self::Compact48MiB => 512,
            Self::Standard96MiB => 1024,
            Self::Ultra192MiB => 2048,
        }
    }

    #[must_use]
    pub const fn label(self) -> &'static str {
        match self {
            Self::Compact48MiB => "48 MiB",
            Self::Standard96MiB => "96 MiB",
            Self::Ultra192MiB => "192 MiB",
        }
    }
}

#[derive(Clone, Debug, Default)]
pub struct V2EngineTelemetry {
    pub active: bool,
    pub archive_path: Option<PathBuf>,
    pub node_count: u64,
    pub edge_count: u64,
    pub brick_count: u32,
    pub vram_mib: f32,
    pub resident_bricks: usize,
    pub max_resident_bricks: usize,
    pub pool_tier: VramPoolTier,
    pub lod_debug: bool,
    pub sse_threshold_px: f32,
    pub hovered_node: Option<u64>,
    pub selected_node: Option<u64>,
    pub hovered_label: Option<String>,
    pub selected_label: Option<String>,
}

#[derive(Clone, Debug)]
pub struct BrickPickHit {
    pub global_node_id: u64,
    pub position: [f32; 3],
    pub radius: f32,
    pub label: String,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, Pod, Zeroable)]
struct V2CameraUniform {
    view_proj: [[f32; 4]; 4],
    eye_pos: [f32; 4],
    view_right: [f32; 4],
    view_up: [f32; 4],
    viewport_params: [f32; 4],
    frustum_planes: [[f32; 4]; 6],
    highlight_pos_rad: [f32; 4],
    selected_pos_rad: [f32; 4],
    lod_params: [f32; 4],
    mode_flags: [u32; 4],
}

const _: () = assert!(std::mem::size_of::<V2CameraUniform>() == 288);

#[repr(C)]
#[derive(Clone, Copy, Debug, Default, Pod, Zeroable)]
struct IndirectCountersCpu {
    macro_vertex_count: u32,
    macro_instance_count: u32,
    macro_first_vertex: u32,
    macro_first_instance: u32,

    micro_node_vertex_count: u32,
    micro_node_instance_count: u32,
    micro_node_first_vertex: u32,
    micro_node_first_instance: u32,

    micro_edge_vertex_count: u32,
    micro_edge_instance_count: u32,
    micro_edge_first_vertex: u32,
    micro_edge_first_instance: u32,

    culled_bricks: u32,
    micro_brick_count: u32,
    _pad0: u32,
    _pad1: u32,
}

const _: () = assert!(std::mem::size_of::<IndirectCountersCpu>() == 64);

struct SlotState {
    brick_id: Option<u32>,
    last_used_frame: u64,
}

struct VramBrickPool {
    max_resident_bricks: usize,
    node_pool_buffer: wgpu::Buffer,
    edge_pool_buffer: wgpu::Buffer,
    residency_buffer: wgpu::Buffer,
    brick_to_slot: Vec<u32>,
    slots: Vec<SlotState>,
    free_slots: Vec<u32>,
    frame_clock: u64,
    candidates: Vec<(u32, f32)>,
}

impl VramBrickPool {
    fn new(device: &wgpu::Device, total_bricks: usize, max_resident_bricks: usize) -> Self {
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

    fn initialize_gpu_residency(&self, queue: &wgpu::Queue) {
        queue.write_buffer(
            &self.residency_buffer,
            0,
            bytemuck::cast_slice(&self.brick_to_slot),
        );
    }

    fn vram_bytes(&self) -> u64 {
        self.node_pool_buffer.size() + self.edge_pool_buffer.size() + self.residency_buffer.size()
    }

    fn resident_count(&self) -> usize {
        self.max_resident_bricks - self.free_slots.len()
    }

    /// Streams nearest visible micro bricks from NVMe mmap into the VRAM LRU pool.
    /// Returns `(pending_stream_bricks, active_micro_max_dist)`.
    fn stream_for_camera(
        &mut self,
        archive: &GraphArchiveV2,
        camera: &Camera,
        sse_fade_lo: f32,
        max_uploads_per_frame: usize,
        queue: &wgpu::Queue,
    ) -> (usize, f32) {
        self.frame_clock += 1;
        let now = self.frame_clock;
        let bricks = archive.bricks();
        let planes = camera.frustum_planes();
        let eye = camera.eye_position();
        let sse_scale = camera.sse_scale();
        let is_ortho = camera.projection() == GraphProjection::Map;
        let ortho_dist = camera.distance().max(0.25);

        self.candidates.clear();
        for (idx, b) in bricks.iter().enumerate() {
            if !aabb_in_frustum(b.aabb_min, b.aabb_max, &planes) {
                continue;
            }
            let c = Vec3::from_array(b.centroid);
            let dist_3d = (c - eye).length().max(0.25);
            let eff_dist = if is_ortho { ortho_dist } else { dist_3d };
            let projected_px = (b.proxy_radius / eff_dist) * sse_scale;
            if projected_px >= sse_fade_lo {
                self.candidates.push((idx as u32, dist_3d));
            }
        }

        self.candidates
            .sort_unstable_by(|a, b| a.1.total_cmp(&b.1));
        let active_budget = DEFAULT_ACTIVE_MICRO_BRICKS.min(self.max_resident_bricks);
        let budget_count = self.candidates.len().min(active_budget);
        let active_micro_max_dist = if self.candidates.len() > active_budget {
            self.candidates[active_budget - 1].1
        } else {
            f32::MAX
        };

        let mut missing: Vec<u32> = Vec::new();
        for &(brick_id, _) in &self.candidates[..budget_count] {
            let slot = self.brick_to_slot[brick_id as usize];
            if slot != NOT_RESIDENT {
                self.slots[slot as usize].last_used_frame = now;
            } else {
                missing.push(brick_id);
            }
        }

        let mut uploaded = 0usize;
        let mut residency_dirty = false;
        let node_stride_bytes = (NODES_PER_BRICK * std::mem::size_of::<NodeHot>()) as u64;
        let edge_stride_bytes = (EDGES_PER_BRICK_CAP * std::mem::size_of::<EdgeHot>()) as u64;

        for brick_id in missing.iter().copied().take(max_uploads_per_frame) {
            let slot = if let Some(free) = self.free_slots.pop() {
                free
            } else {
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
            residency_dirty = true;
        }

        if residency_dirty {
            queue.write_buffer(
                &self.residency_buffer,
                0,
                bytemuck::cast_slice(&self.brick_to_slot),
            );
        }

        (missing.len().saturating_sub(uploaded), active_micro_max_dist)
    }
}

pub struct BrickEngineV2 {
    archive: GraphArchiveV2,
    pool: VramBrickPool,
    pool_tier: VramPoolTier,
    camera_buf: wgpu::Buffer,
    bricks_buf: wgpu::Buffer,
    macro_list_buf: wgpu::Buffer,
    micro_list_buf: wgpu::Buffer,
    cross_edges_buf: wgpu::Buffer,
    indirect_buf: wgpu::Buffer,
    cull_pipeline: wgpu::ComputePipeline,
    cull_bind_group: wgpu::BindGroup,
    macro_pipeline: wgpu::RenderPipeline,
    cross_edge_pipeline: wgpu::RenderPipeline,
    micro_edge_pipeline: wgpu::RenderPipeline,
    micro_node_pipeline: wgpu::RenderPipeline,
    render_bind_group: wgpu::BindGroup,
    total_bricks: u32,
    cross_edge_count: u32,
    pub sse_threshold_px: f32,
    pub lod_debug: bool,
    pub hovered: Option<BrickPickHit>,
    pub selected: Option<BrickPickHit>,
    pending_stream_bricks: usize,
}

impl BrickEngineV2 {
    pub fn open(
        device: &wgpu::Device,
        queue: &wgpu::Queue,
        surface_format: wgpu::TextureFormat,
        path: &Path,
        tier: VramPoolTier,
        sse_threshold_px: f32,
        lod_debug: bool,
    ) -> Result<Self, RenderError> {
        let archive = GraphArchiveV2::open(path)?;
        Self::from_archive(
            device,
            queue,
            surface_format,
            archive,
            tier,
            sse_threshold_px,
            lod_debug,
        )
    }

    pub fn from_archive(
        device: &wgpu::Device,
        queue: &wgpu::Queue,
        surface_format: wgpu::TextureFormat,
        archive: GraphArchiveV2,
        tier: VramPoolTier,
        sse_threshold_px: f32,
        lod_debug: bool,
    ) -> Result<Self, RenderError> {
        let bricks = archive.bricks();
        let total_bricks = bricks.len() as u32;
        let pool = VramBrickPool::new(device, bricks.len(), tier.max_bricks());
        pool.initialize_gpu_residency(queue);

        let camera_buf = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("v2 engine camera uniform"),
            size: std::mem::size_of::<V2CameraUniform>() as u64,
            usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });

        let bricks_bytes = (bricks.len().max(1) * std::mem::size_of::<BrickMeta>()) as u64;
        let bricks_buf = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("v2 engine brick directory"),
            size: bricks_bytes,
            usage: wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        if !bricks.is_empty() {
            queue.write_buffer(&bricks_buf, 0, bytemuck::cast_slice(bricks));
        }

        let macro_list_buf = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("v2 engine macro list"),
            size: ((bricks.len().max(1)) * std::mem::size_of::<u32>()) as u64,
            usage: wgpu::BufferUsages::STORAGE,
            mapped_at_creation: false,
        });

        let micro_list_buf = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("v2 engine micro list"),
            size: ((pool.max_resident_bricks.max(1)) * 2 * std::mem::size_of::<u32>()) as u64,
            usage: wgpu::BufferUsages::STORAGE,
            mapped_at_creation: false,
        });

        let cross = archive.cross_edges();
        let cross_edge_count = cross.len() as u32;
        let cross_bytes = (cross.len().max(1) * std::mem::size_of::<CrossEdgeHot>()) as u64;
        let cross_edges_buf = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("v2 engine cross edges"),
            size: cross_bytes,
            usage: wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        if !cross.is_empty() {
            queue.write_buffer(&cross_edges_buf, 0, bytemuck::cast_slice(cross));
        }

        let indirect_buf = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("v2 engine indirect counters"),
            size: std::mem::size_of::<IndirectCountersCpu>() as u64,
            usage: wgpu::BufferUsages::STORAGE
                | wgpu::BufferUsages::INDIRECT
                | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });

        let cull_shader = device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some("v2 cull bricks shader"),
            source: wgpu::ShaderSource::Wgsl(include_str!("../shaders/v2_cull_bricks.wgsl").into()),
        });
        let render_shader = device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some("v2 render bricks shader"),
            source: wgpu::ShaderSource::Wgsl(
                include_str!("../shaders/v2_render_bricks.wgsl").into(),
            ),
        });

        let cull_bgl = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("v2 cull bgl"),
            entries: &[
                bgl_uniform(0, wgpu::ShaderStages::COMPUTE),
                bgl_storage(1, wgpu::ShaderStages::COMPUTE, true),
                bgl_storage(2, wgpu::ShaderStages::COMPUTE, true),
                bgl_storage(3, wgpu::ShaderStages::COMPUTE, false),
                bgl_storage(4, wgpu::ShaderStages::COMPUTE, false),
                bgl_storage(5, wgpu::ShaderStages::COMPUTE, false),
            ],
        });
        let cull_bind_group = device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: Some("v2 cull bg"),
            layout: &cull_bgl,
            entries: &[
                wgpu::BindGroupEntry {
                    binding: 0,
                    resource: camera_buf.as_entire_binding(),
                },
                wgpu::BindGroupEntry {
                    binding: 1,
                    resource: bricks_buf.as_entire_binding(),
                },
                wgpu::BindGroupEntry {
                    binding: 2,
                    resource: pool.residency_buffer.as_entire_binding(),
                },
                wgpu::BindGroupEntry {
                    binding: 3,
                    resource: macro_list_buf.as_entire_binding(),
                },
                wgpu::BindGroupEntry {
                    binding: 4,
                    resource: micro_list_buf.as_entire_binding(),
                },
                wgpu::BindGroupEntry {
                    binding: 5,
                    resource: indirect_buf.as_entire_binding(),
                },
            ],
        });
        let cull_pl = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("v2 cull pl"),
            bind_group_layouts: &[&cull_bgl],
            push_constant_ranges: &[],
        });
        let cull_pipeline = device.create_compute_pipeline(&wgpu::ComputePipelineDescriptor {
            label: Some("v2 cull pipeline"),
            layout: Some(&cull_pl),
            module: &cull_shader,
            entry_point: Some("cs_cull_bricks"),
            compilation_options: Default::default(),
            cache: None,
        });

        let render_bgl = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("v2 render bgl"),
            entries: &[
                bgl_uniform(0, wgpu::ShaderStages::VERTEX_FRAGMENT),
                bgl_storage(1, wgpu::ShaderStages::VERTEX, true),
                bgl_storage(2, wgpu::ShaderStages::VERTEX, true),
                bgl_storage(3, wgpu::ShaderStages::VERTEX, true),
                bgl_storage(4, wgpu::ShaderStages::VERTEX, true),
                bgl_storage(5, wgpu::ShaderStages::VERTEX, true),
                bgl_storage(6, wgpu::ShaderStages::VERTEX, true),
                bgl_storage(7, wgpu::ShaderStages::VERTEX, true),
            ],
        });
        let render_bind_group = device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: Some("v2 render bg"),
            layout: &render_bgl,
            entries: &[
                wgpu::BindGroupEntry {
                    binding: 0,
                    resource: camera_buf.as_entire_binding(),
                },
                wgpu::BindGroupEntry {
                    binding: 1,
                    resource: bricks_buf.as_entire_binding(),
                },
                wgpu::BindGroupEntry {
                    binding: 2,
                    resource: macro_list_buf.as_entire_binding(),
                },
                wgpu::BindGroupEntry {
                    binding: 3,
                    resource: micro_list_buf.as_entire_binding(),
                },
                wgpu::BindGroupEntry {
                    binding: 4,
                    resource: pool.node_pool_buffer.as_entire_binding(),
                },
                wgpu::BindGroupEntry {
                    binding: 5,
                    resource: pool.edge_pool_buffer.as_entire_binding(),
                },
                wgpu::BindGroupEntry {
                    binding: 6,
                    resource: cross_edges_buf.as_entire_binding(),
                },
                wgpu::BindGroupEntry {
                    binding: 7,
                    resource: pool.residency_buffer.as_entire_binding(),
                },
            ],
        });
        let render_pl = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("v2 render pl"),
            bind_group_layouts: &[&render_bgl],
            push_constant_ranges: &[],
        });

        let additive_blend = wgpu::BlendState {
            color: wgpu::BlendComponent {
                src_factor: wgpu::BlendFactor::One,
                dst_factor: wgpu::BlendFactor::One,
                operation: wgpu::BlendOperation::Add,
            },
            alpha: wgpu::BlendComponent {
                src_factor: wgpu::BlendFactor::One,
                dst_factor: wgpu::BlendFactor::OneMinusSrcAlpha,
                operation: wgpu::BlendOperation::Add,
            },
        };

        let macro_pipeline = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("v2 macro splat pipeline"),
            layout: Some(&render_pl),
            vertex: wgpu::VertexState {
                module: &render_shader,
                entry_point: Some("vs_macro_splat"),
                buffers: &[],
                compilation_options: Default::default(),
            },
            fragment: Some(wgpu::FragmentState {
                module: &render_shader,
                entry_point: Some("fs_macro_splat"),
                targets: &[Some(wgpu::ColorTargetState {
                    format: surface_format,
                    blend: Some(additive_blend),
                    write_mask: wgpu::ColorWrites::ALL,
                })],
                compilation_options: Default::default(),
            }),
            primitive: wgpu::PrimitiveState {
                topology: wgpu::PrimitiveTopology::TriangleStrip,
                ..Default::default()
            },
            depth_stencil: Some(wgpu::DepthStencilState {
                format: wgpu::TextureFormat::Depth32Float,
                depth_write_enabled: false,
                depth_compare: wgpu::CompareFunction::LessEqual,
                stencil: Default::default(),
                bias: Default::default(),
            }),
            multisample: Default::default(),
            multiview: None,
            cache: None,
        });

        let make_edge_pipeline = |label: &str, vs_entry: &str| {
            device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
                label: Some(label),
                layout: Some(&render_pl),
                vertex: wgpu::VertexState {
                    module: &render_shader,
                    entry_point: Some(vs_entry),
                    buffers: &[],
                    compilation_options: Default::default(),
                },
                fragment: Some(wgpu::FragmentState {
                    module: &render_shader,
                    entry_point: Some("fs_edge"),
                    targets: &[Some(wgpu::ColorTargetState {
                        format: surface_format,
                        blend: Some(wgpu::BlendState::ALPHA_BLENDING),
                        write_mask: wgpu::ColorWrites::ALL,
                    })],
                    compilation_options: Default::default(),
                }),
                primitive: wgpu::PrimitiveState {
                    topology: wgpu::PrimitiveTopology::LineList,
                    ..Default::default()
                },
                depth_stencil: Some(wgpu::DepthStencilState {
                    format: wgpu::TextureFormat::Depth32Float,
                    depth_write_enabled: false,
                    depth_compare: wgpu::CompareFunction::LessEqual,
                    stencil: Default::default(),
                    bias: Default::default(),
                }),
                multisample: Default::default(),
                multiview: None,
                cache: None,
            })
        };

        let cross_edge_pipeline = make_edge_pipeline("v2 cross edge pipeline", "vs_cross_edge");
        let micro_edge_pipeline = make_edge_pipeline("v2 micro edge pipeline", "vs_micro_edge");

        let micro_node_pipeline = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("v2 micro node pipeline"),
            layout: Some(&render_pl),
            vertex: wgpu::VertexState {
                module: &render_shader,
                entry_point: Some("vs_micro_node"),
                buffers: &[],
                compilation_options: Default::default(),
            },
            fragment: Some(wgpu::FragmentState {
                module: &render_shader,
                entry_point: Some("fs_micro_node"),
                targets: &[Some(wgpu::ColorTargetState {
                    format: surface_format,
                    blend: Some(wgpu::BlendState::ALPHA_BLENDING),
                    write_mask: wgpu::ColorWrites::ALL,
                })],
                compilation_options: Default::default(),
            }),
            primitive: wgpu::PrimitiveState {
                topology: wgpu::PrimitiveTopology::TriangleStrip,
                ..Default::default()
            },
            depth_stencil: Some(wgpu::DepthStencilState {
                format: wgpu::TextureFormat::Depth32Float,
                depth_write_enabled: true,
                depth_compare: wgpu::CompareFunction::LessEqual,
                stencil: Default::default(),
                bias: Default::default(),
            }),
            multisample: Default::default(),
            multiview: None,
            cache: None,
        });

        Ok(Self {
            archive,
            pool,
            pool_tier: tier,
            camera_buf,
            bricks_buf,
            macro_list_buf,
            micro_list_buf,
            cross_edges_buf,
            indirect_buf,
            cull_pipeline,
            cull_bind_group,
            macro_pipeline,
            cross_edge_pipeline,
            micro_edge_pipeline,
            micro_node_pipeline,
            render_bind_group,
            total_bricks,
            cross_edge_count,
            sse_threshold_px: sse_threshold_px.clamp(16.0, 200.0),
            lod_debug,
            hovered: None,
            selected: None,
            pending_stream_bricks: 0,
        })
    }

    pub fn world_bounds(&self) -> ([f32; 3], [f32; 3]) {
        (self.archive.header.world_min, self.archive.header.world_max)
    }

    pub fn archive(&self) -> &GraphArchiveV2 {
        &self.archive
    }

    pub fn has_pending_stream(&self) -> bool {
        self.pending_stream_bricks > 0
    }

    pub fn total_vram_bytes(&self) -> u64 {
        self.pool.vram_bytes()
            + self.bricks_buf.size()
            + self.macro_list_buf.size()
            + self.micro_list_buf.size()
            + self.cross_edges_buf.size()
            + self.camera_buf.size()
            + self.indirect_buf.size()
    }

    pub fn telemetry(&self) -> V2EngineTelemetry {
        V2EngineTelemetry {
            active: true,
            archive_path: Some(self.archive.path.clone()),
            node_count: self.archive.header.node_count,
            edge_count: self.archive.total_edge_count(),
            brick_count: self.total_bricks,
            vram_mib: self.total_vram_bytes() as f32 / (1024.0 * 1024.0),
            resident_bricks: self.pool.resident_count(),
            max_resident_bricks: self.pool.max_resident_bricks,
            pool_tier: self.pool_tier,
            lod_debug: self.lod_debug,
            sse_threshold_px: self.sse_threshold_px,
            hovered_node: self.hovered.as_ref().map(|h| h.global_node_id),
            selected_node: self.selected.as_ref().map(|s| s.global_node_id),
            hovered_label: self.hovered.as_ref().map(|h| h.label.clone()),
            selected_label: self.selected.as_ref().map(|s| s.label.clone()),
        }
    }

    /// Streams bricks and encodes the compute frustum+SSE cull pass BEFORE the main render pass.
    pub fn prepare_frame(
        &mut self,
        queue: &wgpu::Queue,
        encoder: &mut wgpu::CommandEncoder,
        camera: &Camera,
        width: u32,
        height: u32,
        show_edges: bool,
        edge_opacity: f32,
        max_uploads_per_frame: usize,
    ) {
        let sse_lo = (self.sse_threshold_px * 0.78).max(12.0);
        let sse_hi = (self.sse_threshold_px * 1.22).max(sse_lo + 4.0);

        let (pending, active_micro_max_dist) =
            self.pool
                .stream_for_camera(&self.archive, camera, sse_lo, max_uploads_per_frame, queue);
        self.pending_stream_bricks = pending;

        let eye = camera.eye_position();
        let (right, up) = camera.view_basis();
        let planes = camera.frustum_planes();
        let is_ortho = camera.projection() == GraphProjection::Map;
        let ortho_wpp = 2.0 * camera.distance() / (height.max(1) as f32);

        let hover_pr = self
            .hovered
            .as_ref()
            .map(|h| [h.position[0], h.position[1], h.position[2], h.radius.max(0.2)])
            .unwrap_or([0.0; 4]);
        let select_pr = self
            .selected
            .as_ref()
            .map(|s| [s.position[0], s.position[1], s.position[2], s.radius.max(0.2)])
            .unwrap_or([0.0; 4]);
        let active_micro_cap = DEFAULT_ACTIVE_MICRO_BRICKS.min(self.pool.max_resident_bricks) as u32;

        let cam_u = V2CameraUniform {
            view_proj: camera.view_projection_matrix().to_cols_array_2d(),
            eye_pos: [eye.x, eye.y, eye.z, active_micro_max_dist],
            view_right: [right.x, right.y, right.z, ortho_wpp],
            view_up: [up.x, up.y, up.z, if is_ortho { 1.0 } else { 0.0 }],
            viewport_params: [
                width.max(1) as f32,
                height.max(1) as f32,
                camera.sse_scale(),
                sse_lo,
            ],
            frustum_planes: planes.map(|p| p.to_array()),
            highlight_pos_rad: hover_pr,
            selected_pos_rad: select_pr,
            lod_params: [sse_hi, camera.distance().max(0.25), edge_opacity, 0.0],
            mode_flags: [
                u32::from(self.lod_debug),
                u32::from(show_edges),
                self.total_bricks,
                active_micro_cap,
            ],
        };
        queue.write_buffer(&self.camera_buf, 0, bytemuck::bytes_of(&cam_u));

        let reset = IndirectCountersCpu {
            macro_vertex_count: 4,
            micro_node_vertex_count: 4,
            micro_edge_vertex_count: 2,
            ..Default::default()
        };
        queue.write_buffer(&self.indirect_buf, 0, bytemuck::bytes_of(&reset));

        let mut cpass = encoder.begin_compute_pass(&wgpu::ComputePassDescriptor {
            label: Some("v2 cull bricks pass"),
            timestamp_writes: None,
        });
        cpass.set_pipeline(&self.cull_pipeline);
        cpass.set_bind_group(0, &self.cull_bind_group, &[]);
        cpass.dispatch_workgroups(self.total_bricks.div_ceil(64).max(1), 1, 1);
    }

    /// Encodes Macro Splats + Cross-Brick Skeleton Edges + Indirect Micro Edges + Indirect Micro SDF Nodes
    /// inside the caller's existing color+depth render pass (right after V1's background pass!).
    pub fn render_in_pass<'a>(&'a self, pass: &mut wgpu::RenderPass<'a>, show_edges: bool) {
        pass.set_bind_group(0, &self.render_bind_group, &[]);

        pass.set_pipeline(&self.macro_pipeline);
        pass.draw_indirect(&self.indirect_buf, 0);

        if show_edges && self.cross_edge_count > 0 {
            pass.set_pipeline(&self.cross_edge_pipeline);
            pass.draw(0..2, 0..self.cross_edge_count);
        }

        if show_edges {
            pass.set_pipeline(&self.micro_edge_pipeline);
            pass.draw_indirect(&self.indirect_buf, 32);
        }

        pass.set_pipeline(&self.micro_node_pipeline);
        pass.draw_indirect(&self.indirect_buf, 16);
    }

    /// Silent zero-GPU-pass spatial brick-tree ray picker over the mounted PHXG2 archive.
    pub fn ray_pick(
        &self,
        camera: &Camera,
        px: f32,
        py: f32,
        max_pixel_radius: f32,
    ) -> Option<BrickPickHit> {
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
        let bricks = self.archive.bricks();

        let mut pierced: Vec<(usize, f32)> = Vec::with_capacity(64);
        for (bi, b) in bricks.iter().enumerate() {
            if b.node_count == 0 {
                continue;
            }
            let pad = if is_ortho {
                max_pixel_radius * ortho_wpp
            } else {
                let approx_d = (Vec3::from_array(b.centroid) - ray_origin).length().max(0.5);
                max_pixel_radius * (2.0 * approx_d * tan_half_fov / height.max(1) as f32)
            };
            let bmin = Vec3::from_array(b.aabb_min) - Vec3::splat(pad);
            let bmax = Vec3::from_array(b.aabb_max) + Vec3::splat(pad);
            if let Some(t_enter) = ray_aabb_slab(ray_origin, inv_dir, bmin, bmax) {
                pierced.push((bi, t_enter));
            }
        }
        pierced.sort_unstable_by(|a, b| a.1.total_cmp(&b.1));

        let mut best: Option<(f32, usize, u32, [f32; 3], f32)> = None;
        let mut best_t = f32::INFINITY;

        for (bi, t_enter) in pierced.into_iter().take(48) {
            if t_enter > best_t {
                break;
            }
            let b = &bricks[bi];
            let nodes = self.archive.brick_nodes(bi);
            for (li, n) in nodes.iter().enumerate() {
                let pos = dequantize_pos(b, n);
                let to_node = Vec3::from_array(pos) - ray_origin;
                let t = to_node.dot(ray_dir);
                if t <= 0.0 || t > best_t {
                    continue;
                }
                let closest = ray_origin + ray_dir * t;
                let perp_sq = (Vec3::from_array(pos) - closest).length_squared();
                let rad = dequantize_radius(n.qrad);
                let px_world = if is_ortho {
                    max_pixel_radius * ortho_wpp
                } else {
                    max_pixel_radius * (2.0 * t * tan_half_fov / height.max(1) as f32)
                };
                let hit_r = rad.max(px_world);
                if perp_sq <= hit_r * hit_r {
                    best_t = t;
                    best = Some((t, bi, li as u32, pos, rad));
                }
            }
        }

        best.map(|(_, bi, li, pos, rad)| {
            let global_node_id = bricks[bi].node_offset as u64 + li as u64;
            BrickPickHit {
                global_node_id,
                position: pos,
                radius: rad,
                label: self.archive.label_for_node(global_node_id),
            }
        })
    }
}

#[inline]
pub(crate) fn aabb_in_frustum(bmin: [f32; 3], bmax: [f32; 3], planes: &[Vec4; 6]) -> bool {
    for p in planes {
        let px = if p.x >= 0.0 { bmax[0] } else { bmin[0] };
        let py = if p.y >= 0.0 { bmax[1] } else { bmin[1] };
        let pz = if p.z >= 0.0 { bmax[2] } else { bmin[2] };
        if p.x * px + p.y * py + p.z * pz + p.w < 0.0 {
            return false;
        }
    }
    true
}

#[inline]
pub(crate) fn ray_aabb_slab(origin: Vec3, inv_dir: Vec3, bmin: Vec3, bmax: Vec3) -> Option<f32> {
    let t1 = (bmin - origin) * inv_dir;
    let t2 = (bmax - origin) * inv_dir;
    let tmin = t1.min(t2).max_element();
    let tmax = t1.max(t2).min_element();
    if tmax >= tmin.max(0.0) {
        Some(tmin.max(0.0))
    } else {
        None
    }
}

fn bgl_uniform(binding: u32, visibility: wgpu::ShaderStages) -> wgpu::BindGroupLayoutEntry {
    wgpu::BindGroupLayoutEntry {
        binding,
        visibility,
        ty: wgpu::BindingType::Buffer {
            ty: wgpu::BufferBindingType::Uniform,
            has_dynamic_offset: false,
            min_binding_size: None,
        },
        count: None,
    }
}

fn bgl_storage(
    binding: u32,
    visibility: wgpu::ShaderStages,
    read_only: bool,
) -> wgpu::BindGroupLayoutEntry {
    wgpu::BindGroupLayoutEntry {
        binding,
        visibility,
        ty: wgpu::BindingType::Buffer {
            ty: wgpu::BufferBindingType::Storage { read_only },
            has_dynamic_offset: false,
            min_binding_size: None,
        },
        count: None,
    }
}
