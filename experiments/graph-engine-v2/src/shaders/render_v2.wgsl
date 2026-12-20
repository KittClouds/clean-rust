// Graph Engine V2 Render Shaders:
// 1. Macro Density Splat Pass (additive Gaussian clusters for distant / 50M-scale bricks)
// 2. Cross-Brick Skeleton Edge Pass (macro highways & cross-brick ORRÆNIX relations)
// 3. Indirect Micro Intra-Brick Edge Pass (zero pointer chasing inside resident VRAM brick)
// 4. Indirect Micro SDF Node Pass (unpacked u16x3 quantized positions + crisp 3D SDF spheres + highlight halo)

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

struct NodeHot {
    qxy: u32,        // low16 = qx, high16 = qy
    qz_rad: u32,     // low16 = qz, high16 = radius_q
    color_rgba8: u32,
    kind_flags: u32,
};

struct EdgeHot {
    endpoints: u32,  // low16 = src_local, high16 = dst_local
    color_rgba8: u32,
};

struct CrossEdgeHot {
    src_pos: vec3<f32>,
    color_rgba8: u32,
    dst_pos: vec3<f32>,
    width_flags: u32,
};

const BRICK_STRIDE: u32 = 4096u;

@group(0) @binding(0) var<uniform> cam: CameraUniformV2;
@group(0) @binding(1) var<storage, read> bricks: array<BrickMeta>;
@group(0) @binding(2) var<storage, read> macro_list: array<u32>;
@group(0) @binding(3) var<storage, read> micro_list: array<u32>;
@group(0) @binding(4) var<storage, read> node_pool: array<NodeHot>;
@group(0) @binding(5) var<storage, read> edge_pool: array<EdgeHot>;
@group(0) @binding(6) var<storage, read> cross_edges: array<CrossEdgeHot>;

fn unpack_rgba8(packed: u32) -> vec4<f32> {
    let r = f32(packed & 0xFFu) / 255.0;
    let g = f32((packed >> 8u) & 0xFFu) / 255.0;
    let b = f32((packed >> 16u) & 0xFFu) / 255.0;
    let a = f32((packed >> 24u) & 0xFFu) / 255.0;
    // Approximate sRGB -> linear
    return vec4<f32>(r * r, g * g, b * b, a);
}

fn unpack_node_pos(n: NodeHot, b: BrickMeta) -> vec3<f32> {
    let qx = f32(n.qxy & 0xFFFFu) * (1.0 / 65535.0);
    let qy = f32((n.qxy >> 16u) & 0xFFFFu) * (1.0 / 65535.0);
    let qz = f32(n.qz_rad & 0xFFFFu) * (1.0 / 65535.0);
    return b.aabb_min + (b.aabb_max - b.aabb_min) * vec3<f32>(qx, qy, qz);
}

fn unpack_node_radius(n: NodeHot) -> f32 {
    return f32((n.qz_rad >> 16u) & 0xFFFFu) * (1.0 / 256.0);
}

fn quad_corner(vid: u32) -> vec2<f32> {
    let x = select(-1.0, 1.0, (vid & 1u) != 0u);
    let y = select(-1.0, 1.0, (vid & 2u) != 0u);
    return vec2<f32>(x, y);
}

// ---------------- 1. MACRO DENSITY SPLAT PASS ----------------

struct SplatOut {
    @builtin(position) clip_pos: vec4<f32>,
    @location(0) uv: vec2<f32>,
    @location(1) color: vec4<f32>,
};

@vertex
fn vs_macro_splat(
    @builtin(vertex_index) vid: u32,
    @builtin(instance_index) iid: u32,
) -> SplatOut {
    var out: SplatOut;
    let brick_idx = macro_list[iid];
    let b = bricks[brick_idx];
    let corner = quad_corner(vid);
    let radius = max(b.proxy_radius * 1.15, 0.8);
    let world = b.centroid
        + cam.view_right.xyz * (corner.x * radius)
        + cam.view_up.xyz * (corner.y * radius);
    out.clip_pos = cam.view_proj * vec4<f32>(world, 1.0);
    out.uv = corner;

    var col = unpack_rgba8(b.proxy_color);
    if (cam.mode_flags.x != 0u) {
        // LOD debug: macro bricks glow cool cyan-violet.
        col = vec4<f32>(0.18, 0.45, 0.95, 1.0);
    }
    // Logarithmic mass brightness keeps 50M-node galaxies luminous without whiteout.
    let mass = clamp(log2(f32(b.node_count) + 1.0) / 12.0, 0.15, 1.0);
    out.color = vec4<f32>(col.rgb * (0.28 + 0.34 * mass), 0.30 * mass);
    return out;
}

@fragment
fn fs_macro_splat(in: SplatOut) -> @location(0) vec4<f32> {
    let r2 = dot(in.uv, in.uv);
    if (r2 > 1.0) {
        discard;
    }
    // Soft Gaussian core + bright center star
    let gauss = exp(-r2 * 3.6);
    let core = exp(-r2 * 14.0) * 0.65;
    let intensity = gauss + core;
    return vec4<f32>(in.color.rgb * intensity, in.color.a * gauss);
}

// ---------------- 2 & 3. EDGE PASSES (CROSS-BRICK & INDIRECT MICRO) ----------------

struct EdgeOut {
    @builtin(position) clip_pos: vec4<f32>,
    @location(0) color: vec4<f32>,
};

@vertex
fn vs_cross_edge(
    @builtin(vertex_index) vid: u32,
    @builtin(instance_index) iid: u32,
) -> EdgeOut {
    var out: EdgeOut;
    let e = cross_edges[iid];
    let p = select(e.src_pos, e.dst_pos, vid == 1u);
    out.clip_pos = cam.view_proj * vec4<f32>(p, 1.0);
    var col = unpack_rgba8(e.color_rgba8);
    out.color = vec4<f32>(col.rgb, col.a * 0.48);
    return out;
}

@vertex
fn vs_micro_edge(
    @builtin(vertex_index) vid: u32,
    @builtin(instance_index) iid: u32,
) -> EdgeOut {
    var out: EdgeOut;
    let m_idx = iid / BRICK_STRIDE;
    let local_edge = iid % BRICK_STRIDE;
    let brick_idx = micro_list[m_idx * 2u];
    let slot = micro_list[m_idx * 2u + 1u];
    let b = bricks[brick_idx];

    if (local_edge >= b.edge_count) {
        out.clip_pos = vec4<f32>(2.0, 2.0, 2.0, 1.0);
        out.color = vec4<f32>(0.0);
        return out;
    }

    let e = edge_pool[slot * BRICK_STRIDE + local_edge];
    let src_local = e.endpoints & 0xFFFFu;
    let dst_local = (e.endpoints >> 16u) & 0xFFFFu;
    let n_idx = select(src_local, dst_local, vid == 1u);
    let node = node_pool[slot * BRICK_STRIDE + n_idx];
    let world = unpack_node_pos(node, b);
    out.clip_pos = cam.view_proj * vec4<f32>(world, 1.0);
    let col = unpack_rgba8(e.color_rgba8);
    out.color = vec4<f32>(col.rgb, col.a * 0.42);
    return out;
}

@fragment
fn fs_edge(in: EdgeOut) -> @location(0) vec4<f32> {
    if (in.color.a <= 0.001) {
        discard;
    }
    return in.color;
}

// ---------------- 4. INDIRECT MICRO SDF NODE PASS ----------------

struct NodeOut {
    @builtin(position) clip_pos: vec4<f32>,
    @location(0) uv: vec2<f32>,
    @location(1) color: vec4<f32>,
    @location(2) highlighted: f32,
};

@vertex
fn vs_micro_node(
    @builtin(vertex_index) vid: u32,
    @builtin(instance_index) iid: u32,
) -> NodeOut {
    var out: NodeOut;
    let m_idx = iid / BRICK_STRIDE;
    let local_node = iid % BRICK_STRIDE;
    let brick_idx = micro_list[m_idx * 2u];
    let slot = micro_list[m_idx * 2u + 1u];
    let b = bricks[brick_idx];

    if (local_node >= b.node_count) {
        out.clip_pos = vec4<f32>(2.0, 2.0, 2.0, 1.0);
        out.uv = vec2<f32>(0.0);
        out.color = vec4<f32>(0.0);
        out.highlighted = 0.0;
        return out;
    }

    let node = node_pool[slot * BRICK_STRIDE + local_node];
    let pos = unpack_node_pos(node, b);
    var radius = unpack_node_radius(node);
    // Keep nodes cleanly visible as at least ~1.4 screen pixels at mid-zoom.
    let dist = max(length(pos - cam.eye_pos.xyz), 0.1);
    let min_world_rad = (1.35 * dist) / max(cam.viewport_params.z, 1.0);
    radius = max(radius, min_world_rad);

    var is_hi = 0.0;
    if (cam.highlight_pos_rad.w > 0.0) {
        let d_hi = length(pos - cam.highlight_pos_rad.xyz);
        if (d_hi < max(radius * 0.65, 0.05)) {
            is_hi = 1.0;
            radius = radius * 1.9;
        }
    }

    let corner = quad_corner(vid);
    let world = pos
        + cam.view_right.xyz * (corner.x * radius)
        + cam.view_up.xyz * (corner.y * radius);
    out.clip_pos = cam.view_proj * vec4<f32>(world, 1.0);
    out.uv = corner;

    var col = unpack_rgba8(node.color_rgba8);
    if (cam.mode_flags.x != 0u) {
        // LOD debug: resident micro-detail nodes glow crisp emerald!
        col = vec4<f32>(0.10, 0.90, 0.50, 1.0);
    }
    if (is_hi > 0.5) {
        col = vec4<f32>(1.0, 0.96, 0.72, 1.0);
    }
    out.color = col;
    out.highlighted = is_hi;
    return out;
}

@fragment
fn fs_micro_node(in: NodeOut) -> @location(0) vec4<f32> {
    let r2 = dot(in.uv, in.uv);
    if (r2 > 1.0) {
        discard;
    }
    let r = sqrt(r2);
    let aa = 1.0 - smoothstep(0.82, 1.0, r);
    // Crisp 3D sphere shading + subtle specular rim
    let nz = sqrt(max(0.0, 1.0 - r2));
    let n = vec3<f32>(in.uv.x, in.uv.y, nz);
    let light = normalize(vec3<f32>(0.35, 0.55, 0.76));
    let diff = max(dot(n, light), 0.25);
    let rim = pow(1.0 - nz, 2.5) * 0.35;
    var rgb = in.color.rgb * (0.48 + 0.68 * diff) + vec3<f32>(rim);
    if (in.highlighted > 0.5) {
        let ring = smoothstep(0.62, 0.85, r) * (1.0 - smoothstep(0.88, 1.0, r));
        rgb = mix(rgb, vec3<f32>(0.35, 1.0, 0.85), ring * 0.85);
    }
    return vec4<f32>(rgb, aa);
}
