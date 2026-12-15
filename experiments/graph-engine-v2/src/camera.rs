//! 3D orbital + Map camera with exact 6-plane frustum extraction and screen-space ray casting.

use bytemuck::{Pod, Zeroable};
use glam::{Mat4, Vec3, Vec4};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ProjectionMode {
    Spatial3D,
    Map2D,
}

#[derive(Clone, Copy, Debug)]
pub struct CameraV2 {
    pub target: Vec3,
    pub distance: f32,
    pub yaw: f32,
    pub pitch: f32,
    pub fov_y: f32,
    pub near: f32,
    pub far: f32,
    pub mode: ProjectionMode,
    pub world_radius: f32,
}

impl Default for CameraV2 {
    fn default() -> Self {
        Self {
            target: Vec3::ZERO,
            distance: 180.0,
            yaw: 0.65,
            pitch: 0.38,
            fov_y: 45.0_f32.to_radians(),
            near: 0.1,
            far: 50_000.0,
            mode: ProjectionMode::Spatial3D,
            world_radius: 100.0,
        }
    }
}

#[repr(C)]
#[derive(Clone, Copy, Debug, Default, Pod, Zeroable)]
pub struct CameraUniformV2 {
    pub view_proj: [[f32; 4]; 4],
    pub eye_pos: [f32; 4],
    pub view_right: [f32; 4],
    pub view_up: [f32; 4],
    pub viewport_params: [f32; 4], // [width, height, sse_scale, micro_sse_px]
    pub frustum_planes: [[f32; 4]; 6],
    pub highlight_pos_rad: [f32; 4], // [x, y, z, radius] (w <= 0 => no highlight)
    pub mode_flags: [u32; 4],        // [lod_debug, show_edges, total_bricks, max_micro_bricks]
}

const _: () = assert!(std::mem::size_of::<CameraUniformV2>() == 256);

impl CameraV2 {
    pub fn fit_bounds(&mut self, wmin: [f32; 3], wmax: [f32; 3]) {
        let min = Vec3::from_array(wmin);
        let max = Vec3::from_array(wmax);
        self.target = (min + max) * 0.5;
        let radius = ((max - min) * 0.5).length().max(1.0);
        self.world_radius = radius;
        self.distance = (radius / (self.fov_y * 0.5).sin()) * 1.15;
        self.near = (radius * 0.0005).clamp(0.05, 5.0);
        self.far = (radius * 24.0).max(5_000.0);
    }

    pub fn eye(&self) -> Vec3 {
        let (yaw, pitch) = match self.mode {
            ProjectionMode::Spatial3D => (self.yaw, self.pitch),
            ProjectionMode::Map2D => (0.0, 1.54),
        };
        let cp = pitch.cos();
        let offset = Vec3::new(cp * yaw.cos(), pitch.sin(), cp * yaw.sin()) * self.distance;
        self.target + offset
    }

    pub fn basis(&self) -> (Vec3, Vec3, Vec3) {
        let eye = self.eye();
        let forward = (self.target - eye).normalize_or_zero();
        let world_up = if forward.y.abs() > 0.99 {
            Vec3::NEG_Z
        } else {
            Vec3::Y
        };
        let right = forward.cross(world_up).normalize_or_zero();
        let up = right.cross(forward).normalize_or_zero();
        (right, up, forward)
    }

    pub fn view_proj(&self, width: u32, height: u32) -> Mat4 {
        let aspect = (width.max(1) as f32) / (height.max(1) as f32);
        let eye = self.eye();
        let (_, up, _) = self.basis();
        let view = Mat4::look_at_rh(eye, self.target, up);
        let proj = Mat4::perspective_rh(self.fov_y, aspect, self.near, self.far);
        proj * view
    }

    /// Extracts the 6 normalized frustum planes (pointing inward) from `view_proj` (WGPU 0..1 depth).
    pub fn frustum_planes(&self, width: u32, height: u32) -> [Vec4; 6] {
        let m = self.view_proj(width, height);
        let r0 = m.row(0);
        let r1 = m.row(1);
        let r2 = m.row(2);
        let r3 = m.row(3);
        let raw = [
            r3 + r0, // Left
            r3 - r0, // Right
            r3 + r1, // Bottom
            r3 - r1, // Top
            r2,      // Near (WGPU z >= 0)
            r3 - r2, // Far  (WGPU z <= w)
        ];
        raw.map(|p| {
            let len = Vec3::new(p.x, p.y, p.z).length().max(1e-6);
            p / len
        })
    }

    /// World-space ray from cursor pixel `(px, py)` (top-left origin).
    pub fn screen_ray(&self, px: f32, py: f32, width: u32, height: u32) -> (Vec3, Vec3) {
        let w = width.max(1) as f32;
        let h = height.max(1) as f32;
        let ndc_x = (px / w) * 2.0 - 1.0;
        let ndc_y = 1.0 - (py / h) * 2.0;
        let inv = self.view_proj(width, height).inverse();
        let near_clip = inv * Vec4::new(ndc_x, ndc_y, 0.0, 1.0);
        let far_clip = inv * Vec4::new(ndc_x, ndc_y, 1.0, 1.0);
        let p0 = near_clip.truncate() / near_clip.w;
        let p1 = far_clip.truncate() / far_clip.w;
        let dir = (p1 - p0).normalize_or_zero();
        (p0, dir)
    }

    pub fn orbit(&mut self, dx: f32, dy: f32) {
        if self.mode == ProjectionMode::Map2D {
            self.pan(dx, dy);
            return;
        }
        self.yaw -= dx * 0.006;
        self.pitch = (self.pitch + dy * 0.006).clamp(-1.52, 1.52);
    }

    pub fn pan(&mut self, dx: f32, dy: f32) {
        let (right, up, _) = self.basis();
        let scale = self.distance * 0.0014;
        self.target -= right * (dx * scale);
        self.target += up * (dy * scale);
    }

    pub fn zoom(&mut self, delta: f32) {
        let factor = (-delta * 0.14).exp();
        let min_d = (self.world_radius * 0.002).max(0.5);
        let max_d = (self.world_radius * 12.0).max(20_000.0);
        self.distance = (self.distance * factor).clamp(min_d, max_d);
    }

    pub fn uniform(
        &self,
        width: u32,
        height: u32,
        micro_sse_px: f32,
        active_micro_max_dist: f32,
        highlight_pos_rad: [f32; 4],
        lod_debug: bool,
        show_edges: bool,
        total_bricks: u32,
        max_micro_bricks: u32,
    ) -> CameraUniformV2 {
        let vp = self.view_proj(width, height);
        let eye = self.eye();
        let (right, up, _) = self.basis();
        let planes = self.frustum_planes(width, height);
        let sse_scale = (height.max(1) as f32) / (2.0 * (self.fov_y * 0.5).tan());
        CameraUniformV2 {
            view_proj: vp.to_cols_array_2d(),
            eye_pos: [eye.x, eye.y, eye.z, active_micro_max_dist],
            view_right: [right.x, right.y, right.z, 0.0],
            view_up: [up.x, up.y, up.z, 0.0],
            viewport_params: [width.max(1) as f32, height.max(1) as f32, sse_scale, micro_sse_px],
            frustum_planes: planes.map(|p| p.to_array()),
            highlight_pos_rad,
            mode_flags: [
                u32::from(lod_debug),
                u32::from(show_edges),
                total_bricks,
                max_micro_bricks,
            ],
        }
    }
}

/// Fast AABB-vs-6-frustum-planes test (matches the WGSL compute culler identically).
#[inline]
pub fn aabb_in_frustum(bmin: [f32; 3], bmax: [f32; 3], planes: &[Vec4; 6]) -> bool {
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
