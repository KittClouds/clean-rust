//! Silent, Zero-Whine Interactive Desktop Viewer (`PresentMode::Fifo` + Event-Driven Redraw).
//!
//! Controls:
//! - Left-drag: Orbit 3D | Right-drag (or Shift+Left-drag): Pan | Wheel: Zoom
//! - F: Fit whole graph | M: Toggle 3D/Map | L: Toggle LOD Debug (Macro vs Micro)
//! - E: Toggle edges | [ / ]: Adjust micro-detail LOD threshold

use crate::archive::GraphArchiveV2;
use crate::camera::{CameraV2, ProjectionMode};
use crate::picker::{ray_pick_node, PickHitV2};
use crate::renderer::GraphRendererV2;
use anyhow::{anyhow, Context, Result};
use std::sync::Arc;
use std::time::{Duration, Instant};
use winit::application::ApplicationHandler;
use winit::dpi::LogicalSize;
use winit::event::{ElementState, KeyEvent, MouseButton, MouseScrollDelta, WindowEvent};
use winit::event_loop::{ActiveEventLoop, ControlFlow, EventLoop};
use winit::keyboard::{Key, NamedKey};
use winit::window::{Window, WindowId};

pub fn run_viewer(archive: GraphArchiveV2, max_resident_bricks: usize) -> Result<()> {
    let event_loop = EventLoop::new().context("create winit event loop")?;
    event_loop.set_control_flow(ControlFlow::Wait);
    let mut app = ViewerApp::new(archive, max_resident_bricks);
    event_loop.run_app(&mut app).context("run v2 viewer loop")
}

struct ViewerApp {
    archive: GraphArchiveV2,
    max_resident_bricks: usize,
    window: Option<Arc<Window>>,
    surface: Option<wgpu::Surface<'static>>,
    surface_config: Option<wgpu::SurfaceConfiguration>,
    renderer: Option<GraphRendererV2>,
    camera: CameraV2,

    dragging_left: bool,
    dragging_right: bool,
    shift_down: bool,
    last_cursor: (f32, f32),
    last_pick_at: Instant,
    hovered: Option<PickHitV2>,
    selected: Option<PickHitV2>,
    needs_redraw: bool,
}

impl ViewerApp {
    fn new(archive: GraphArchiveV2, max_resident_bricks: usize) -> Self {
        let mut camera = CameraV2::default();
        camera.fit_bounds(archive.header.world_min, archive.header.world_max);
        Self {
            archive,
            max_resident_bricks,
            window: None,
            surface: None,
            surface_config: None,
            renderer: None,
            camera,
            dragging_left: false,
            dragging_right: false,
            shift_down: false,
            last_cursor: (0.0, 0.0),
            last_pick_at: Instant::now(),
            hovered: None,
            selected: None,
            needs_redraw: true,
        }
    }

    fn update_title(&self, frame_ms: f64, resident_bricks: usize, pending: usize) {
        let Some(window) = self.window.as_ref() else {
            return;
        };
        let hdr = &self.archive.header;
        let total_edges = hdr.intra_edge_count + hdr.cross_edge_count;
        let pick_str = self
            .hovered
            .as_ref()
            .or(self.selected.as_ref())
            .map(|h| format!(" | Pick: {}", h.label))
            .unwrap_or_default();
        let stream_str = if pending > 0 {
            format!(" (streaming +{pending})")
        } else {
            String::new()
        };
        let mode_str = match self.camera.mode {
            ProjectionMode::Spatial3D => "3D",
            ProjectionMode::Map2D => "Map",
        };
        let lod_str = if self.renderer.as_ref().is_some_and(|r| r.lod_debug) {
            " [LOD-DEBUG]"
        } else {
            ""
        };
        window.set_title(&format!(
            "Graph Engine V2 [Fifo · Silent] — {:.2}M N / {:.2}M E | {mode_str}{lod_str} | {frame_ms:.2} ms | Bricks {resident_bricks}/{}{stream_str}{pick_str}",
            hdr.node_count as f64 / 1_000_000.0,
            total_edges as f64 / 1_000_000.0,
            hdr.brick_count,
        ));
    }

    fn init_gpu(&mut self, event_loop: &ActiveEventLoop) -> Result<()> {
        let attrs = Window::default_attributes()
            .with_title("Graph Engine V2 — Initializing RTX 3080...")
            .with_inner_size(LogicalSize::new(1440.0, 900.0));
        let window = Arc::new(event_loop.create_window(attrs)?);
        let size = window.inner_size();

        let instance = wgpu::Instance::new(&wgpu::InstanceDescriptor {
            backends: wgpu::Backends::VULKAN | wgpu::Backends::DX12,
            ..Default::default()
        });
        let surface = instance.create_surface(Arc::clone(&window))?;
        let adapter = pollster::block_on(instance.request_adapter(&wgpu::RequestAdapterOptions {
            power_preference: wgpu::PowerPreference::HighPerformance,
            compatible_surface: Some(&surface),
            force_fallback_adapter: false,
        }))
        .ok_or_else(|| anyhow!("no GPU adapter for v2 viewer"))?;

        let info = adapter.get_info();
        let (device, queue) = pollster::block_on(adapter.request_device(
            &wgpu::DeviceDescriptor {
                label: Some("graph-engine-v2 viewer device"),
                required_features: wgpu::Features::empty(),
                required_limits: wgpu::Limits::default(),
                memory_hints: wgpu::MemoryHints::Performance,
            },
            None,
        ))?;

        let caps = surface.get_capabilities(&adapter);
        let format = caps
            .formats
            .iter()
            .copied()
            .find(wgpu::TextureFormat::is_srgb)
            .unwrap_or(caps.formats[0]);

        // ALWAYS prefer Fifo (display vsync) — eliminates uncapped 2,000 FPS coil whine completely!
        let present_mode = if caps.present_modes.contains(&wgpu::PresentMode::Fifo) {
            wgpu::PresentMode::Fifo
        } else {
            caps.present_modes[0]
        };

        let config = wgpu::SurfaceConfiguration {
            usage: wgpu::TextureUsages::RENDER_ATTACHMENT,
            format,
            width: size.width.max(1),
            height: size.height.max(1),
            present_mode,
            alpha_mode: caps.alpha_modes[0],
            view_formats: vec![],
            desired_maximum_frame_latency: 2,
        };
        surface.configure(&device, &config);

        let renderer = GraphRendererV2::new(
            device,
            queue,
            &info,
            format,
            config.width,
            config.height,
            &self.archive,
            self.max_resident_bricks,
        )?;

        self.window = Some(Arc::clone(&window));
        self.surface = Some(surface);
        self.surface_config = Some(config);
        self.renderer = Some(renderer);
        self.needs_redraw = true;
        window.request_redraw();
        Ok(())
    }
}

impl ApplicationHandler for ViewerApp {
    fn resumed(&mut self, event_loop: &ActiveEventLoop) {
        if self.window.is_some() {
            return;
        }
        if let Err(err) = self.init_gpu(event_loop) {
            eprintln!("V2 viewer init failed: {err:#}");
            event_loop.exit();
        }
    }

    fn window_event(&mut self, event_loop: &ActiveEventLoop, _: WindowId, event: WindowEvent) {
        match event {
            WindowEvent::CloseRequested => event_loop.exit(),
            WindowEvent::Resized(size) => {
                if let (Some(surface), Some(cfg), Some(renderer)) = (
                    self.surface.as_ref(),
                    self.surface_config.as_mut(),
                    self.renderer.as_mut(),
                ) {
                    cfg.width = size.width.max(1);
                    cfg.height = size.height.max(1);
                    surface.configure(&renderer.device, cfg);
                    renderer.resize(cfg.width, cfg.height);
                    self.needs_redraw = true;
                }
            }
            WindowEvent::ModifiersChanged(m) => {
                self.shift_down = m.state().shift_key();
            }
            WindowEvent::MouseInput { state, button, .. } => {
                let pressed = state == ElementState::Pressed;
                match button {
                    MouseButton::Left => {
                        self.dragging_left = pressed;
                        if pressed && !self.shift_down {
                            if let Some(cfg) = self.surface_config.as_ref() {
                                self.selected = ray_pick_node(
                                    &self.archive,
                                    &self.camera,
                                    self.last_cursor.0,
                                    self.last_cursor.1,
                                    cfg.width,
                                    cfg.height,
                                    9.0,
                                );
                                self.needs_redraw = true;
                            }
                        }
                    }
                    MouseButton::Right => self.dragging_right = pressed,
                    _ => {}
                }
            }
            WindowEvent::CursorMoved { position, .. } => {
                let (nx, ny) = (position.x as f32, position.y as f32);
                let (dx, dy) = (nx - self.last_cursor.0, ny - self.last_cursor.1);
                self.last_cursor = (nx, ny);
                if self.dragging_left {
                    if self.shift_down {
                        self.camera.pan(dx, dy);
                    } else {
                        self.camera.orbit(dx, dy);
                    }
                    self.needs_redraw = true;
                } else if self.dragging_right {
                    self.camera.pan(dx, dy);
                    self.needs_redraw = true;
                } else if self.last_pick_at.elapsed() >= Duration::from_millis(33) {
                    // Throttled 30 Hz silent CPU brick-tree ray pick (0 GPU passes, 0 coil whine!).
                    self.last_pick_at = Instant::now();
                    if let Some(cfg) = self.surface_config.as_ref() {
                        let next_hit = ray_pick_node(
                            &self.archive,
                            &self.camera,
                            nx,
                            ny,
                            cfg.width,
                            cfg.height,
                            8.0,
                        );
                        let changed = self.hovered.as_ref().map(|h| h.global_node_id)
                            != next_hit.as_ref().map(|h| h.global_node_id);
                        self.hovered = next_hit;
                        if changed {
                            self.needs_redraw = true;
                        }
                    }
                }
            }
            WindowEvent::MouseWheel { delta, .. } => {
                let dy = match delta {
                    MouseScrollDelta::LineDelta(_, y) => y,
                    MouseScrollDelta::PixelDelta(p) => (p.y as f32) / 60.0,
                };
                self.camera.zoom(dy);
                self.needs_redraw = true;
            }
            WindowEvent::KeyboardInput {
                event:
                    KeyEvent {
                        logical_key,
                        state: ElementState::Pressed,
                        ..
                    },
                ..
            } => {
                match logical_key {
                    Key::Named(NamedKey::Escape) => event_loop.exit(),
                    Key::Character(ref s) if s.eq_ignore_ascii_case("f") => {
                        self.camera
                            .fit_bounds(self.archive.header.world_min, self.archive.header.world_max);
                        self.needs_redraw = true;
                    }
                    Key::Character(ref s) if s.eq_ignore_ascii_case("m") => {
                        self.camera.mode = match self.camera.mode {
                            ProjectionMode::Spatial3D => ProjectionMode::Map2D,
                            ProjectionMode::Map2D => ProjectionMode::Spatial3D,
                        };
                        self.needs_redraw = true;
                    }
                    Key::Character(ref s) if s.eq_ignore_ascii_case("l") => {
                        if let Some(r) = self.renderer.as_mut() {
                            r.lod_debug = !r.lod_debug;
                            self.needs_redraw = true;
                        }
                    }
                    Key::Character(ref s) if s.eq_ignore_ascii_case("e") => {
                        if let Some(r) = self.renderer.as_mut() {
                            r.show_edges = !r.show_edges;
                            self.needs_redraw = true;
                        }
                    }
                    Key::Character(ref s) if s == "[" => {
                        if let Some(r) = self.renderer.as_mut() {
                            r.micro_sse_px = (r.micro_sse_px * 0.75).clamp(4.0, 200.0);
                            self.needs_redraw = true;
                        }
                    }
                    Key::Character(ref s) if s == "]" => {
                        if let Some(r) = self.renderer.as_mut() {
                            r.micro_sse_px = (r.micro_sse_px * 1.33).clamp(4.0, 200.0);
                            self.needs_redraw = true;
                        }
                    }
                    _ => {}
                }
            }
            WindowEvent::RedrawRequested => {
                let (Some(surface), Some(cfg), Some(renderer)) = (
                    self.surface.as_ref(),
                    self.surface_config.as_ref(),
                    self.renderer.as_mut(),
                ) else {
                    return;
                };
                self.needs_redraw = false;
                let frame = match surface.get_current_texture() {
                    Ok(f) => f,
                    Err(wgpu::SurfaceError::Lost | wgpu::SurfaceError::Outdated) => {
                        surface.configure(&renderer.device, cfg);
                        self.needs_redraw = true;
                        return;
                    }
                    Err(wgpu::SurfaceError::Timeout) => return,
                    Err(e) => {
                        eprintln!("Surface error: {e}");
                        event_loop.exit();
                        return;
                    }
                };
                let view = frame
                    .texture
                    .create_view(&wgpu::TextureViewDescriptor::default());
                let hi = self
                    .hovered
                    .as_ref()
                    .or(self.selected.as_ref())
                    .map(|h| [h.world_pos[0], h.world_pos[1], h.world_pos[2], h.radius.max(0.5)])
                    .unwrap_or([0.0; 4]);

                match renderer.render_to_view(&view, &self.archive, &self.camera, hi, 32, false) {
                    Ok(stats) => {
                        frame.present();
                        self.update_title(
                            stats.total_frame_ms,
                            stats.stream.resident_bricks,
                            stats.stream.pending_stream_bricks,
                        );
                        // Keep streaming smoothly until all visible micro bricks are resident, then go 100% idle!
                        if stats.stream.pending_stream_bricks > 0 {
                            self.needs_redraw = true;
                        }
                    }
                    Err(err) => {
                        eprintln!("V2 render error: {err:#}");
                        event_loop.exit();
                    }
                }
            }
            _ => {}
        }

        if self.needs_redraw {
            if let Some(w) = self.window.as_ref() {
                w.request_redraw();
            }
        }
    }
}
