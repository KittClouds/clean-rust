//! Graph Engine V2 WGPU Renderer — 100% GPU-Driven Compute Culling + Macro Splat + Indirect SDF Micro Render.
//!
//! Works both in silent windowed `PresentMode::Fifo` mode (zero coil whine!) and headless
//! offscreen RTX 3080 benchmark mode with exact GPU frame timing and indirect counter readback.

use crate::archive::{BrickMeta, CrossEdgeHot, GraphArchiveV2};
use crate::camera::{CameraUniformV2, CameraV2};
use crate::vram_pool::{StreamFrameMetrics, VramBrickPool, DEFAULT_ACTIVE_MICRO_BRICKS};
use anyhow::{anyhow, Context, Result};
use bytemuck::{Pod, Zeroable};
use std::time::Instant;

#[repr(C)]
#[derive(Clone, Copy, Debug, Default, Pod, Zeroable)]
pub struct IndirectCountersCpu {
    pub macro_vertex_count: u32,
    pub macro_instance_count: u32,
    pub macro_first_vertex: u32,
    pub macro_first_instance: u32,
    pub micro_node_vertex_count: u32,
    pub micro_node_instance_count: u32,
    pub micro_node_first_vertex: u32,
    pub micro_node_first_instance: u32,
    pub micro_edge_vertex_count: u32,
    pub micro_edge_instance_count: u32,
    pub micro_edge_first_vertex: u32,
    pub micro_edge_first_instance: u32,
    pub culled_bricks: u32,
    pub micro_brick_count: u32,
    pub _pad0: u32,
    pub _pad1: u32,
}

const _: () = assert!(std::mem::size_of::<IndirectCountersCpu>() == 64);

#[allow(dead_code)]
#[derive(Clone, Copy, Debug, Default)]
pub struct FrameStatsV2 {
    pub total_frame_ms: f64,
    pub stream_ms: f64,
    pub gpu_submit_wait_ms: f64,
    pub stream: StreamFrameMetrics,
    pub counters: IndirectCountersCpu,
}

#[allow(dead_code)]
pub struct GraphRendererV2 {
    pub device: wgpu::Device,
    pub queue: wgpu::Queue,
    pub adapter_name: String,
    pub adapter_backend: String,
    pub format: wgpu::TextureFormat,
    pub width: u32,
    pub height: u32,
    depth_view: wgpu::TextureView,

    pub pool: VramBrickPool,
    camera_buf: wgpu::Buffer,
    bricks_buf: wgpu::Buffer,
    macro_list_buf: wgpu::Buffer,
    micro_list_buf: wgpu::Buffer,
    cross_edges_buf: wgpu::Buffer,
    indirect_buf: wgpu::Buffer,
    indirect_readback_buf: wgpu::Buffer,

    cull_pipeline: wgpu::ComputePipeline,
    cull_bind_group: wgpu::BindGroup,
    macro_pipeline: wgpu::RenderPipeline,
    cross_edge_pipeline: wgpu::RenderPipeline,
    micro_edge_pipeline: wgpu::RenderPipeline,
    micro_node_pipeline: wgpu::RenderPipeline,
    render_bind_group: wgpu::BindGroup,

    total_bricks: u32,
    cross_edge_count: u32,
    pub micro_sse_px: f32,
    pub lod_debug: bool,
    pub show_edges: bool,
}

fn create_depth_view(device: &wgpu::Device, width: u32, height: u32) -> wgpu::TextureView {
    let tex = device.create_texture(&wgpu::TextureDescriptor {
        label: Some("v2 depth texture"),
        size: wgpu::Extent3d {
            width: width.max(1),
            height: height.max(1),
            depth_or_array_layers: 1,
        },
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format: wgpu::TextureFormat::Depth32Float,
        usage: wgpu::TextureUsages::RENDER_ATTACHMENT,
        view_formats: &[],
    });
    tex.create_view(&wgpu::TextureViewDescriptor::default())
}

impl GraphRendererV2 {
    pub fn new(
        device: wgpu::Device,
        queue: wgpu::Queue,
        adapter_info: &wgpu::AdapterInfo,
        format: wgpu::TextureFormat,
        width: u32,
        height: u32,
        archive: &GraphArchiveV2,
        max_resident_bricks: usize,
    ) -> Result<Self> {
        let width = width.max(1);
        let height = height.max(1);
        let bricks = archive.bricks();
        let total_bricks = bricks.len() as u32;
        let pool = VramBrickPool::new(&device, bricks.len(), max_resident_bricks);
        pool.initialize_gpu_residency(&queue);

        let camera_buf = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("v2 camera uniform"),
            size: std::mem::size_of::<CameraUniformV2>() as u64,
            usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });

        let bricks_bytes = (bricks.len().max(1) * std::mem::size_of::<BrickMeta>()) as u64;
        let bricks_buf = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("v2 brick directory"),
            size: bricks_bytes,
            usage: wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        if !bricks.is_empty() {
            queue.write_buffer(&bricks_buf, 0, bytemuck::cast_slice(bricks));
        }

        let macro_list_buf = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("v2 macro visible list"),
            size: ((bricks.len().max(1)) * std::mem::size_of::<u32>()) as u64,
            usage: wgpu::BufferUsages::STORAGE,
            mapped_at_creation: false,
        });
        let micro_list_buf = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("v2 micro visible list"),
            size: ((pool.max_resident_bricks * 2) * std::mem::size_of::<u32>()) as u64,
            usage: wgpu::BufferUsages::STORAGE,
            mapped_at_creation: false,
        });

        let cross_edges = archive.cross_edges();
        let cross_edge_count = cross_edges.len() as u32;
        let cross_bytes = (cross_edges.len().max(1) * std::mem::size_of::<CrossEdgeHot>()) as u64;
        let cross_edges_buf = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("v2 cross-brick edges"),
            size: cross_bytes,
            usage: wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        if !cross_edges.is_empty() {
            queue.write_buffer(&cross_edges_buf, 0, bytemuck::cast_slice(cross_edges));
        }

        let indirect_buf = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("v2 indirect args + counters"),
            size: std::mem::size_of::<IndirectCountersCpu>() as u64,
            usage: wgpu::BufferUsages::STORAGE
                | wgpu::BufferUsages::INDIRECT
                | wgpu::BufferUsages::COPY_DST
                | wgpu::BufferUsages::COPY_SRC,
            mapped_at_creation: false,
        });
        let indirect_readback_buf = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("v2 indirect readback"),
            size: std::mem::size_of::<IndirectCountersCpu>() as u64,
            usage: wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::MAP_READ,
            mapped_at_creation: false,
        });

        // --- Compute Cull Pipeline ---
        let cull_shader = device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some("v2 cull_bricks.wgsl"),
            source: wgpu::ShaderSource::Wgsl(include_str!("shaders/cull_bricks.wgsl").into()),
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
        let cull_pl = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("v2 cull pipeline layout"),
            bind_group_layouts: &[&cull_bgl],
            push_constant_ranges: &[],
        });
        let cull_pipeline = device.create_compute_pipeline(&wgpu::ComputePipelineDescriptor {
            label: Some("v2 cull bricks compute"),
            layout: Some(&cull_pl),
            module: &cull_shader,
            entry_point: Some("cs_cull_bricks"),
            compilation_options: Default::default(),
            cache: None,
        });
        let cull_bind_group = device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: Some("v2 cull bind group"),
            layout: &cull_bgl,
            entries: &[
                wgpu::BindGroupEntry { binding: 0, resource: camera_buf.as_entire_binding() },
                wgpu::BindGroupEntry { binding: 1, resource: bricks_buf.as_entire_binding() },
                wgpu::BindGroupEntry { binding: 2, resource: pool.residency_buffer.as_entire_binding() },
                wgpu::BindGroupEntry { binding: 3, resource: macro_list_buf.as_entire_binding() },
                wgpu::BindGroupEntry { binding: 4, resource: micro_list_buf.as_entire_binding() },
                wgpu::BindGroupEntry { binding: 5, resource: indirect_buf.as_entire_binding() },
            ],
        });

        // --- Render Pipelines ---
        let render_shader = device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some("v2 render_v2.wgsl"),
            source: wgpu::ShaderSource::Wgsl(include_str!("shaders/render_v2.wgsl").into()),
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
            ],
        });
        let render_pl = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("v2 render pipeline layout"),
            bind_group_layouts: &[&render_bgl],
            push_constant_ranges: &[],
        });
        let render_bind_group = device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: Some("v2 render bind group"),
            layout: &render_bgl,
            entries: &[
                wgpu::BindGroupEntry { binding: 0, resource: camera_buf.as_entire_binding() },
                wgpu::BindGroupEntry { binding: 1, resource: bricks_buf.as_entire_binding() },
                wgpu::BindGroupEntry { binding: 2, resource: macro_list_buf.as_entire_binding() },
                wgpu::BindGroupEntry { binding: 3, resource: micro_list_buf.as_entire_binding() },
                wgpu::BindGroupEntry { binding: 4, resource: pool.node_pool_buffer.as_entire_binding() },
                wgpu::BindGroupEntry { binding: 5, resource: pool.edge_pool_buffer.as_entire_binding() },
                wgpu::BindGroupEntry { binding: 6, resource: cross_edges_buf.as_entire_binding() },
            ],
        });

        // 1) Macro additive density splat pipeline (depth test off / write off for luminous nebula)
        let additive_blend = wgpu::BlendState {
            color: wgpu::BlendComponent {
                src_factor: wgpu::BlendFactor::SrcAlpha,
                dst_factor: wgpu::BlendFactor::One,
                operation: wgpu::BlendOperation::Add,
            },
            alpha: wgpu::BlendComponent::OVER,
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
                    format,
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
                depth_compare: wgpu::CompareFunction::Always,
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
                        format,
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
            label: Some("v2 micro SDF node pipeline"),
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
                    format,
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

        let depth_view = create_depth_view(&device, width, height);

        Ok(Self {
            device,
            queue,
            adapter_name: adapter_info.name.clone(),
            adapter_backend: format!("{:?}", adapter_info.backend),
            format,
            width,
            height,
            depth_view,
            pool,
            camera_buf,
            bricks_buf,
            macro_list_buf,
            micro_list_buf,
            cross_edges_buf,
            indirect_buf,
            indirect_readback_buf,
            cull_pipeline,
            cull_bind_group,
            macro_pipeline,
            cross_edge_pipeline,
            micro_edge_pipeline,
            micro_node_pipeline,
            render_bind_group,
            total_bricks,
            cross_edge_count,
            micro_sse_px: 72.0,
            lod_debug: false,
            show_edges: true,
        })
    }

    pub fn resize(&mut self, width: u32, height: u32) {
        self.width = width.max(1);
        self.height = height.max(1);
        self.depth_view = create_depth_view(&self.device, self.width, self.height);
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

    /// Executes 1 full GPU-driven frame: LRU brick streaming -> Compute Frustum/SSE Culling ->
    /// Indirect Macro Splat + Cross Edges + Indirect Micro Edges + Indirect Micro SDF Nodes.
    pub fn render_to_view(
        &mut self,
        target_view: &wgpu::TextureView,
        archive: &GraphArchiveV2,
        camera: &CameraV2,
        highlight_pos_rad: [f32; 4],
        max_uploads_per_frame: usize,
        sync_readback: bool,
    ) -> Result<FrameStatsV2> {
        let t_total = Instant::now();

        let t_stream = Instant::now();
        let stream = self.pool.stream_for_camera(
            archive,
            camera,
            self.width,
            self.height,
            self.micro_sse_px,
            max_uploads_per_frame,
            &self.queue,
        );
        let stream_ms = t_stream.elapsed().as_secs_f64() * 1000.0;

        let active_micro_cap = DEFAULT_ACTIVE_MICRO_BRICKS.min(self.pool.max_resident_bricks) as u32;
        let cam_u = camera.uniform(
            self.width,
            self.height,
            self.micro_sse_px,
            stream.active_micro_max_dist,
            highlight_pos_rad,
            self.lod_debug,
            self.show_edges,
            self.total_bricks,
            active_micro_cap,
        );
        self.queue
            .write_buffer(&self.camera_buf, 0, bytemuck::bytes_of(&cam_u));

        // Reset indirect draw counts before compute pass.
        let reset = IndirectCountersCpu {
            macro_vertex_count: 4,
            micro_node_vertex_count: 4,
            micro_edge_vertex_count: 2,
            ..Default::default()
        };
        self.queue
            .write_buffer(&self.indirect_buf, 0, bytemuck::bytes_of(&reset));

        let t_gpu = Instant::now();
        let mut encoder = self
            .device
            .create_command_encoder(&wgpu::CommandEncoderDescriptor {
                label: Some("v2 frame encoder"),
            });

        // Pass 1: Compute frustum + SSE cull over all bricks.
        {
            let mut cpass = encoder.begin_compute_pass(&wgpu::ComputePassDescriptor {
                label: Some("v2 cull bricks pass"),
                timestamp_writes: None,
            });
            cpass.set_pipeline(&self.cull_pipeline);
            cpass.set_bind_group(0, &self.cull_bind_group, &[]);
            let groups = self.total_bricks.div_ceil(64).max(1);
            cpass.dispatch_workgroups(groups, 1, 1);
        }

        // Pass 2: Main Render Pass (Macro Splats + Cross Edges + Indirect Micro Edges + Indirect Micro Nodes).
        {
            let mut rpass = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: Some("v2 main render pass"),
                color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                    view: target_view,
                    resolve_target: None,
                    ops: wgpu::Operations {
                        load: wgpu::LoadOp::Clear(wgpu::Color {
                            r: 0.012,
                            g: 0.016,
                            b: 0.020,
                            a: 1.0,
                        }),
                        store: wgpu::StoreOp::Store,
                    },
                })],
                depth_stencil_attachment: Some(wgpu::RenderPassDepthStencilAttachment {
                    view: &self.depth_view,
                    depth_ops: Some(wgpu::Operations {
                        load: wgpu::LoadOp::Clear(1.0),
                        store: wgpu::StoreOp::Store,
                    }),
                    stencil_ops: None,
                }),
                timestamp_writes: None,
                occlusion_query_set: None,
            });

            // 2a. Macro additive density splats (indirect!)
            rpass.set_pipeline(&self.macro_pipeline);
            rpass.set_bind_group(0, &self.render_bind_group, &[]);
            rpass.draw_indirect(&self.indirect_buf, 0);

            // 2b. Macro cross-brick skeleton edges
            if self.show_edges && self.cross_edge_count > 0 {
                rpass.set_pipeline(&self.cross_edge_pipeline);
                rpass.set_bind_group(0, &self.render_bind_group, &[]);
                rpass.draw(0..2, 0..self.cross_edge_count);
            }

            // 2c. Micro intra-brick edges (indirect!)
            if self.show_edges {
                rpass.set_pipeline(&self.micro_edge_pipeline);
                rpass.set_bind_group(0, &self.render_bind_group, &[]);
                rpass.draw_indirect(&self.indirect_buf, 32);
            }

            // 2d. Micro crisp SDF nodes (indirect!)
            rpass.set_pipeline(&self.micro_node_pipeline);
            rpass.set_bind_group(0, &self.render_bind_group, &[]);
            rpass.draw_indirect(&self.indirect_buf, 16);
        }

        if sync_readback {
            encoder.copy_buffer_to_buffer(
                &self.indirect_buf,
                0,
                &self.indirect_readback_buf,
                0,
                std::mem::size_of::<IndirectCountersCpu>() as u64,
            );
        }

        self.queue.submit(Some(encoder.finish()));

        let counters = if sync_readback {
            let slice = self.indirect_readback_buf.slice(..);
            let (tx, rx) = std::sync::mpsc::channel();
            slice.map_async(wgpu::MapMode::Read, move |res| {
                let _ = tx.send(res);
            });
            self.device.poll(wgpu::Maintain::Wait);
            rx.recv()
                .map_err(|_| anyhow!("indirect readback channel closed"))?
                .context("map indirect readback buffer")?;
            let data = slice.get_mapped_range();
            let c: IndirectCountersCpu = *bytemuck::from_bytes(&data);
            drop(data);
            self.indirect_readback_buf.unmap();
            c
        } else {
            IndirectCountersCpu::default()
        };

        let gpu_submit_wait_ms = t_gpu.elapsed().as_secs_f64() * 1000.0;
        let total_frame_ms = t_total.elapsed().as_secs_f64() * 1000.0;

        Ok(FrameStatsV2 {
            total_frame_ms,
            stream_ms,
            gpu_submit_wait_ms,
            stream,
            counters,
        })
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

/// Selects the discrete Vulkan GPU (RTX 3080) with clean default limits.
pub fn request_headless_device() -> Result<(wgpu::Device, wgpu::Queue, wgpu::AdapterInfo)> {
    let instance = wgpu::Instance::new(&wgpu::InstanceDescriptor {
        backends: wgpu::Backends::VULKAN | wgpu::Backends::DX12,
        ..Default::default()
    });
    let adapter = pollster::block_on(instance.request_adapter(&wgpu::RequestAdapterOptions {
        power_preference: wgpu::PowerPreference::HighPerformance,
        compatible_surface: None,
        force_fallback_adapter: false,
    }))
    .ok_or_else(|| anyhow!("no suitable GPU adapter found"))?;
    let info = adapter.get_info();
    let (device, queue) = pollster::block_on(adapter.request_device(
        &wgpu::DeviceDescriptor {
            label: Some("graph-engine-v2 headless device"),
            required_features: wgpu::Features::empty(),
            required_limits: wgpu::Limits::default(),
            memory_hints: wgpu::MemoryHints::Performance,
        },
        None,
    ))
    .context("request headless wgpu device")?;
    Ok((device, queue, info))
}
