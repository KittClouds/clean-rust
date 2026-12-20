// GPU-Driven Brick Frustum + Screen-Space-Error (SSE) Culler & Indirect Draw Emitter.
// Tests all BrickMeta AABBs in parallel (12,208 bricks at 50M nodes in < 0.05 ms on RTX 3080)
// and emits DrawIndirect args for Macro Density Splats, Micro Edges, and Micro SDF Nodes.

struct CameraUniformV2 {
    view_proj: mat4x4<f32>,
    eye_pos: vec4<f32>,
    view_right: vec4<f32>,
    view_up: vec4<f32>,
    viewport_params: vec4<f32>, // [width, height, sse_scale, micro_sse_px]
    frustum_planes: array<vec4<f32>, 6>,
    highlight_pos_rad: vec4<f32>,
    mode_flags: vec4<u32>,      // [lod_debug, show_edges, total_bricks, max_micro_bricks]
};

struct BrickMeta {
    aabb_min: vec3<f32>,
    node_offset: u32,
    aabb_max: vec3<f32>,
    node_count: u32,
    centroid: vec3<f32>,
    proxy_radius: f32,
    proxy_color: u32,
    edge_offset: u32,
    edge_count: u32,
    flags: u32,
};

struct IndirectCounters {
    // DrawIndirect 0 (byte offset 0): Macro density splats
    macro_vertex_count: u32,
    macro_instance_count: atomic<u32>,
    macro_first_vertex: u32,
    macro_first_instance: u32,
    // DrawIndirect 1 (byte offset 16): Micro SDF nodes (4096 slots per micro brick)
    micro_node_vertex_count: u32,
    micro_node_instance_count: atomic<u32>,
    micro_node_first_vertex: u32,
    micro_node_first_instance: u32,
    // DrawIndirect 2 (byte offset 32): Micro intra-brick edges (4096 slots per micro brick)
    micro_edge_vertex_count: u32,
    micro_edge_instance_count: atomic<u32>,
    micro_edge_first_vertex: u32,
    micro_edge_first_instance: u32,
    // Diagnostic telemetry (byte offset 48)
    culled_bricks: atomic<u32>,
    micro_brick_count: atomic<u32>,
    _pad0: u32,
    _pad1: u32,
};

const NOT_RESIDENT: u32 = 0xFFFFFFFFu;
const BRICK_STRIDE: u32 = 4096u;

@group(0) @binding(0) var<uniform> cam: CameraUniformV2;
@group(0) @binding(1) var<storage, read> bricks: array<BrickMeta>;
@group(0) @binding(2) var<storage, read> residency: array<u32>;
@group(0) @binding(3) var<storage, read_write> macro_list: array<u32>;
@group(0) @binding(4) var<storage, read_write> micro_list: array<u32>;
@group(0) @binding(5) var<storage, read_write> indirect: IndirectCounters;

fn aabb_in_frustum(bmin: vec3<f32>, bmax: vec3<f32>) -> bool {
    for (var i: u32 = 0u; i < 6u; i = i + 1u) {
        let p = cam.frustum_planes[i];
        let px = select(bmin.x, bmax.x, p.x >= 0.0);
        let py = select(bmin.y, bmax.y, p.y >= 0.0);
        let pz = select(bmin.z, bmax.z, p.z >= 0.0);
        if (p.x * px + p.y * py + p.z * pz + p.w < 0.0) {
            return false;
        }
    }
    return true;
}

@compute @workgroup_size(64)
fn cs_cull_bricks(@builtin(global_invocation_id) gid: vec3<u32>) {
    let brick_idx = gid.x;
    let total_bricks = cam.mode_flags.z;
    if (brick_idx >= total_bricks) {
        return;
    }
    let b = bricks[brick_idx];
    if (b.node_count == 0u) {
        return;
    }

    if (!aabb_in_frustum(b.aabb_min, b.aabb_max)) {
        atomicAdd(&indirect.culled_bricks, 1u);
        return;
    }

    let dist = max(length(b.centroid - cam.eye_pos.xyz), 0.25);
    let projected_px = (b.proxy_radius / dist) * cam.viewport_params.z;
    let slot = residency[brick_idx];

    if (slot != NOT_RESIDENT && projected_px >= cam.viewport_params.w && dist <= cam.eye_pos.w) {
        let m_idx = atomicAdd(&indirect.micro_brick_count, 1u);
        if (m_idx < cam.mode_flags.w) {
            micro_list[m_idx * 2u] = brick_idx;
            micro_list[m_idx * 2u + 1u] = slot;
            atomicAdd(&indirect.micro_node_instance_count, BRICK_STRIDE);
            if (cam.mode_flags.y != 0u) {
                atomicAdd(&indirect.micro_edge_instance_count, BRICK_STRIDE);
            }
            return;
        }
    }

    // Fallback or distant brick: emit soft additive macro density proxy.
    let k = atomicAdd(&indirect.macro_instance_count, 1u);
    if (k < total_bricks) {
        macro_list[k] = brick_idx;
    }
}
