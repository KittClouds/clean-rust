// Graph Engine V2 Render Shaders inside ORRÆNIX R01:
// 1. Macro Density Splats (additive Gaussian clusters with smooth SSE cross-fade)
// 2. Cross-Brick Skeleton Edges (macro highways & cross-brick ORRÆNIX relations)
// 3. Indirect Micro Intra-Brick Edges (zero pointer chasing inside resident VRAM pool)
// 4. Indirect Micro SDF Nodes (V1's exact Phoenix 3D lighting: diffuse + specular^28 + rim,
//    hover teal ring, selected amber ring, smooth SSE fade-in, and LOD heatmap toggle)

struct V2CameraUniform {
    view_proj: mat4x4<f32>,
    eye_pos: vec4<f32>,
    view_right: vec4<f32>,
    view_up: vec4<f32>,
    viewport_params: vec4<f32>, // [width, height, sse_scale, sse_fade_lo]
    frustum_planes: array<vec4<f32>, 6>,
    highlight_pos_rad: vec4<f32>, // hover ring [x, y, z, radius]
    selected_pos_rad: vec4<f32>,  // select ring [x, y, z, radius]
    lod_params: vec4<f32>,        // [sse_fade_hi, ortho_dist, edge_opacity, 0.0]
    mode_flags: vec4<u32>,        // [lod_debug, show_edges, total_bricks, max_micro_bricks]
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
    qxy: u32,
    qz_rad: u32,
    color_rgba8: u32,
    kind_flags: u32,
};

struct EdgeHot {
    endpoints: u32,
    color_rgba8: u32,
};

struct CrossEdgeHot {
    src_pos: vec3<f32>,
    color_rgba8: u32,
    dst_pos: vec3<f32>,
    width_flags: u32,
};

const BRICK_STRIDE: u32 = 4096u;
const NOT_RESIDENT: u32 = 0xFFFFFFFFu;

@group(0) @binding(0) var<uniform> cam: V2CameraUniform;
@group(0) @binding(1) var<storage, read> bricks: array<BrickMeta>;
@group(0) @binding(2) var<storage, read> macro_list: array<u32>;
@group(0) @binding(3) var<storage, read> micro_list: array<u32>;
@group(0) @binding(4) var<storage, read> node_pool: array<NodeHot>;
@group(0) @binding(5) var<storage, read> edge_pool: array<EdgeHot>;
@group(0) @binding(6) var<storage, read> cross_edges: array<CrossEdgeHot>;
@group(0) @binding(7) var<storage, read> residency: array<u32>;

fn unpack_rgba8(c: u32) -> vec4<f32> {
    let r = f32(c & 255u) / 255.0;
    let g = f32((c >> 8u) & 255u) / 255.0;
    let b = f32((c >> 16u) & 255u) / 255.0;
    let a = f32((c >> 24u) & 255u) / 255.0;
    // Approximate sRGB->linear so V2 matches V1's rich sRGB surface tone.
    return vec4<f32>(r * r, g * g, b * b, a);
}

fn unpack_node_pos(b: BrickMeta, n: NodeHot) -> vec3<f32> {
    let qx = f32(n.qxy & 0xFFFFu) / 65535.0;
    let qy = f32((n.qxy >> 16u) & 0xFFFFu) / 65535.0;
    let qz = f32(n.qz_rad & 0xFFFFu) / 65535.0;
    return b.aabb_min + (b.aabb_max - b.aabb_min) * vec3<f32>(qx, qy, qz);
}

fn unpack_node_radius(n: NodeHot) -> f32 {
    let qr = f32((n.qz_rad >> 16u) & 0xFFFFu) / 65535.0;
    return qr * 6.0 + 0.08;
}

fn brick_projected_px(b: BrickMeta) -> f32 {
    let is_ortho = cam.view_up.w > 0.5;
    let dist_3d = max(length(b.centroid - cam.eye_pos.xyz), 0.25);
    let eff_dist = select(dist_3d, max(cam.lod_params.y, 0.25), is_ortho);
    return (b.proxy_radius / eff_dist) * cam.viewport_params.z;
}

fn brick_micro_blend(b: BrickMeta, brick_idx: u32) -> f32 {
    let dist_3d = max(length(b.centroid - cam.eye_pos.xyz), 0.25);
    if (residency[brick_idx] == NOT_RESIDENT || dist_3d > cam.eye_pos.w) {
        return 0.0;
    }
    let proj = brick_projected_px(b);
    let sse_lo = cam.viewport_params.w;
    let sse_hi = max(cam.lod_params.x, sse_lo + 1.0);
    return clamp((proj - sse_lo) / (sse_hi - sse_lo), 0.0, 1.0);
}

// ============================================================================
// 1. MACRO DENSITY SPLAT PASS (Additive Gaussian Nebula + Smooth Cross-Fade)
// ============================================================================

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
    let brick_idx = macro_list[iid];
    let b = bricks[brick_idx];
    let corners = array<vec2<f32>, 4>(
        vec2<f32>(-1.0, -1.0),
        vec2<f32>( 1.0, -1.0),
        vec2<f32>(-1.0,  1.0),
        vec2<f32>( 1.0,  1.0),
    );
    let uv = corners[vid];
    let r = max(b.proxy_radius * 1.12, 0.8);
    let world = b.centroid + (cam.view_right.xyz * uv.x + cam.view_up.xyz * uv.y) * r;
    var col = unpack_rgba8(b.proxy_color);
    if (cam.mode_flags.x != 0u) {
        // LOD debug: deep indigo-cyan for Macro Density Splats.
        col = vec4<f32>(0.05, 0.28, 0.78, 0.75);
    }
    let density = clamp(f32(b.node_count) / 4096.0, 0.15, 1.0);
    let micro_blend = brick_micro_blend(b, brick_idx);
    let macro_fade = 1.0 - micro_blend;

    var out: SplatOut;
    out.clip_pos = cam.view_proj * vec4<f32>(world, 1.0);
    out.uv = uv;
    out.color = vec4<f32>(col.rgb, (0.20 + 0.34 * density) * macro_fade);
    return out;
}

@fragment
fn fs_macro_splat(in: SplatOut) -> @location(0) vec4<f32> {
    let d2 = dot(in.uv, in.uv);
    if (d2 > 1.0 || in.color.a < 0.002) {
        discard;
    }
    let core = exp(-d2 * 5.0);
    let halo = exp(-d2 * 1.8) * 0.42;
    let alpha = (core + halo) * in.color.a;
    if (alpha < 0.002) {
        discard;
    }
    let rgb = mix(in.color.rgb, vec3<f32>(1.0, 0.98, 0.95), core * 0.32);
    return vec4<f32>(rgb * alpha, alpha);
}

// ============================================================================
// 2. CROSS-BRICK SKELETON EDGES & 3. INDIRECT MICRO INTRA-BRICK EDGES
// ============================================================================

struct EdgeOut {
    @builtin(position) clip_pos: vec4<f32>,
    @location(0) color: vec4<f32>,
};

@vertex
fn vs_cross_edge(
    @builtin(vertex_index) vid: u32,
    @builtin(instance_index) iid: u32,
) -> EdgeOut {
    let e = cross_edges[iid];
    let pos = select(e.src_pos, e.dst_pos, vid == 1u);
    var col = unpack_rgba8(e.color_rgba8);
    col.a = min(col.a, max(cam.lod_params.z, 0.12));
    var out: EdgeOut;
    out.clip_pos = cam.view_proj * vec4<f32>(pos, 1.0);
    out.color = col;
    return out;
}

@vertex
fn vs_micro_edge(
    @builtin(vertex_index) vid: u32,
    @builtin(instance_index) iid: u32,
) -> EdgeOut {
    let m_idx = iid / BRICK_STRIDE;
    let local_edge = iid % BRICK_STRIDE;
    let brick_idx = micro_list[m_idx * 2u];
    let slot = micro_list[m_idx * 2u + 1u];
    let b = bricks[brick_idx];

    var out: EdgeOut;
    if (local_edge >= b.edge_count) {
        out.clip_pos = vec4<f32>(2.0, 2.0, 2.0, 1.0);
        out.color = vec4<f32>(0.0);
        return out;
    }
    let e = edge_pool[slot * BRICK_STRIDE + local_edge];
    let src_local = e.endpoints & 0xFFFFu;
    let dst_local = (e.endpoints >> 16u) & 0xFFFFu;
    let local_node = select(src_local, dst_local, vid == 1u);
    let node = node_pool[slot * BRICK_STRIDE + local_node];
    let pos = unpack_node_pos(b, node);
    var col = unpack_rgba8(e.color_rgba8);
    let fade = brick_micro_blend(b, brick_idx);
    col.a = min(col.a, max(cam.lod_params.z * 1.45, 0.22)) * fade;
    out.clip_pos = cam.view_proj * vec4<f32>(pos, 1.0);
    out.color = col;
    return out;
}

@fragment
fn fs_edge(in: EdgeOut) -> @location(0) vec4<f32> {
    if (in.color.a < 0.004) {
        discard;
    }
    return in.color;
}

// ============================================================================
// 4. INDIRECT MICRO SDF NODES (Phoenix V1 3D Shading + Hover/Select Rings + LOD Fade)
// ============================================================================

struct NodeOut {
    @builtin(position) clip_pos: vec4<f32>,
    @location(0) uv: vec2<f32>,
    @location(1) color: vec4<f32>,
    @location(2) @interpolate(flat) state: u32, // bit 0 = hover, bit 1 = selected
};

@vertex
fn vs_micro_node(
    @builtin(vertex_index) vid: u32,
    @builtin(instance_index) iid: u32,
) -> NodeOut {
    let m_idx = iid / BRICK_STRIDE;
    let local_idx = iid % BRICK_STRIDE;
    let brick_idx = micro_list[m_idx * 2u];
    let slot = micro_list[m_idx * 2u + 1u];
    let b = bricks[brick_idx];

    var out: NodeOut;
    if (local_idx >= b.node_count) {
        out.clip_pos = vec4<f32>(2.0, 2.0, 2.0, 1.0);
        out.uv = vec2<f32>(0.0);
        out.color = vec4<f32>(0.0);
        out.state = 0u;
        return out;
    }

    let n = node_pool[slot * BRICK_STRIDE + local_idx];
    let pos = unpack_node_pos(b, n);
    let base_rad = unpack_node_radius(n);

    var state = 0u;
    if (cam.highlight_pos_rad.w > 0.0 && length(pos - cam.highlight_pos_rad.xyz) < 0.02) {
        state = state | 1u;
    }
    if (cam.selected_pos_rad.w > 0.0 && length(pos - cam.selected_pos_rad.xyz) < 0.02) {
        state = state | 2u;
    }

    let is_ortho = cam.view_up.w > 0.5;
    let dist_3d = max(length(pos - cam.eye_pos.xyz), 0.05);
    let world_per_pixel = select(
        dist_3d * 0.8284271 / max(cam.viewport_params.y, 1.0),
        cam.view_right.w,
        is_ortho,
    );
    let min_world_rad = 1.85 * world_per_pixel;
    let max_world_rad = 18.0 * world_per_pixel;
    var rad = clamp(base_rad, min_world_rad, max_world_rad);
    if (state != 0u) {
        rad = max(rad * 1.45, 6.0 * world_per_pixel);
    }

    let corners = array<vec2<f32>, 4>(
        vec2<f32>(-1.0, -1.0),
        vec2<f32>( 1.0, -1.0),
        vec2<f32>(-1.0,  1.0),
        vec2<f32>( 1.0,  1.0),
    );
    let uv = corners[vid] * 1.24;
    let world = pos + (cam.view_right.xyz * uv.x + cam.view_up.xyz * uv.y) * rad;

    var col = unpack_rgba8(n.color_rgba8);
    if (cam.mode_flags.x != 0u) {
        // LOD debug: emerald green for live GPU-streamed Micro SDF bricks!
        col = vec4<f32>(0.05, 0.85, 0.42, 1.0);
    }
    let fade = brick_micro_blend(b, brick_idx);
    col.a *= select(fade, 1.0, state != 0u);

    out.clip_pos = cam.view_proj * vec4<f32>(world, 1.0);
    out.uv = uv;
    out.color = col;
    out.state = state;
    return out;
}

@fragment
fn fs_micro_node(in: NodeOut) -> @location(0) vec4<f32> {
    if (in.color.a < 0.005) {
        discard;
    }
    let dist = length(in.uv);
    let deriv = max(fwidth(dist), 0.001);
    let hovered = (in.state & 1u) != 0u;
    let selected = (in.state & 2u) != 0u;

    let circle = 1.0 - smoothstep(1.0 - deriv, 1.0 + deriv, dist);
    let aura = 1.0 - smoothstep(0.92, 1.48, dist);
    if (circle <= 0.001 && aura <= 0.001 && !hovered && !selected) {
        discard;
    }

    // Exact Phoenix V1 3D-shaded SDF sphere lighting!
    let sphere_xy = in.uv * min(1.0, 1.0 / max(dist, 0.0001));
    let sphere_z = sqrt(max(0.0, 1.0 - dot(sphere_xy, sphere_xy)));
    let sphere_normal = normalize(vec3<f32>(sphere_xy, sphere_z));
    let light_dir = normalize(vec3<f32>(-0.48, 0.62, 0.62));
    let half_dir = normalize(light_dir + vec3<f32>(0.0, 0.0, 1.0));
    let diffuse = 0.52 + 0.48 * max(dot(sphere_normal, light_dir), 0.0);
    let specular = pow(max(dot(sphere_normal, half_dir), 0.0), 28.0) * 0.16;
    let rim = pow(1.0 - sphere_z, 2.0) * 0.12;
    let sphere_rgb = min(in.color.rgb * (diffuse + rim) + vec3<f32>(specular), vec3<f32>(1.0));

    let halo_alpha = in.color.a * aura * 0.18;
    var color = vec4<f32>(mix(in.color.rgb, sphere_rgb, circle), max(in.color.a * circle, halo_alpha));

    if (selected) {
        let ring = smoothstep(0.96 - deriv, 1.0, dist) - smoothstep(1.20 - deriv, 1.24, dist);
        color = mix(color, vec4<f32>(1.0, 0.578, 0.022, 1.0), ring);
    } else if (hovered) {
        let ring = smoothstep(0.97 - deriv, 1.0, dist) - smoothstep(1.10 - deriv, 1.14, dist);
        color = mix(color, vec4<f32>(0.019, 0.890, 0.745, 1.0), ring);
    }
    return color;
}
