//! Streaming 50M+ Node / 50M+ Edge Spatial Brick-Tree Generator + Live ORRÆNIX Importer.
//!
//! Streams directly to NVMe one spatial brick at a time (< 64 MiB RAM even for 50M nodes + 50M edges!)
//! and builds a real multi-ring cosmic Transit/Torus/Cluster topology with intra-brick edges and
//! long-range cross-brick highways.

use crate::archive::{
    align64, morton_3d, pack_radius, pack_rgba8, quantize_pos, ArchiveHeader, BrickMeta,
    ColdNodeLabel, CrossEdgeHot, EdgeHot, NodeHot, ARCHIVE_MAGIC, ARCHIVE_VERSION,
    EDGES_PER_BRICK_CAP, NODES_PER_BRICK,
};
use anyhow::{bail, Context, Result};
use serde_json::{json, Value};
use std::f32::consts::{PI, TAU};
use std::fs::File;
use std::io::{BufRead, BufReader, BufWriter, Read, Seek, SeekFrom, Write};
use std::os::windows::process::CommandExt;
use std::path::Path;
use std::process::{Command, Stdio};
use std::time::Instant;

#[inline]
fn splitmix64(mut x: u64) -> u64 {
    x = x.wrapping_add(0x9e37_79b9_7f4a_7c15);
    x = (x ^ (x >> 30)).wrapping_mul(0xbf58_476d_1ce4_e5b9);
    x = (x ^ (x >> 27)).wrapping_mul(0x94d0_49bb_1331_11eb);
    x ^ (x >> 31)
}

#[inline]
fn hash_f32(seed: u64) -> f32 {
    let v = splitmix64(seed);
    (v >> 40) as f32 / ((1u32 << 24) - 1) as f32
}

#[inline]
fn hash_signed(seed: u64) -> f32 {
    hash_f32(seed) * 2.0 - 1.0
}

fn palette_color(ring: usize, frac: f32) -> [f32; 4] {
    match ring % 8 {
        0 => [0.20, 0.92, 0.70, 1.0], // Emerald
        1 => [0.28, 0.80, 0.98, 1.0], // Cyan
        2 => [0.80, 0.44, 0.98, 1.0], // Violet
        3 => [0.96, 0.78, 0.30, 1.0], // Gold
        4 => [0.96, 0.44, 0.70, 1.0], // Rose
        5 => [0.40, 0.62, 0.98, 1.0], // Cobalt
        6 => [0.48, 0.86, 0.76, 1.0], // Seafoam
        _ => [0.95, 0.40, 0.36, 1.0], // Coral
    }
    .map(|c| (c * (0.85 + 0.15 * frac)).min(1.0))
}

fn pad_to_64(w: &mut BufWriter<File>, pos: &mut u64) -> Result<()> {
    let aligned = align64(*pos);
    let pad = (aligned - *pos) as usize;
    if pad > 0 {
        let zeros = [0u8; 64];
        w.write_all(&zeros[..pad])?;
        *pos = aligned;
    }
    Ok(())
}

/// Streams a multi-ring galactic Transit/Cluster graph directly to disk in spatial brick order.
/// Uses O(1) RAM (< 32 MiB) regardless of whether `target_nodes` is 1M, 10M, or 50,000,000+.
pub fn generate_synthetic_archive(
    out_path: &Path,
    target_nodes: u64,
    target_edges: u64,
) -> Result<(ArchiveHeader, f64)> {
    let started = Instant::now();
    if target_nodes == 0 {
        bail!("target_nodes must be > 0");
    }
    let brick_count = target_nodes.div_ceil(NODES_PER_BRICK as u64) as usize;
    if brick_count > u32::MAX as usize {
        bail!("brick_count overflow");
    }

    // Distribute edges across bricks (capped at EDGES_PER_BRICK_CAP per brick) plus macro cross-edges.
    let desired_cross = (brick_count.saturating_mul(2)).min(65_536) as u64;
    let total_intra_budget = target_edges.saturating_sub(desired_cross);
    let base_edges_per_brick = (total_intra_budget / brick_count as u64)
        .min(EDGES_PER_BRICK_CAP as u64) as usize;

    let tmp_path = out_path.with_extension("phxg2.tmp");
    let file = File::create(&tmp_path)
        .with_context(|| format!("create temporary archive {}", tmp_path.display()))?;
    let mut w = BufWriter::with_capacity(16 * 1024 * 1024, file);

    // Reserve header space + BrickMeta array space at front of file.
    let header_size = std::mem::size_of::<ArchiveHeader>() as u64;
    let bricks_offset = align64(header_size);
    let bricks_bytes = (brick_count as u64) * (std::mem::size_of::<BrickMeta>() as u64);
    let nodes_offset = align64(bricks_offset + bricks_bytes);

    // Pre-write placeholder header + bricks table.
    w.write_all(&vec![0u8; nodes_offset as usize])?;
    let mut cursor = nodes_offset;

    let mut bricks = Vec::with_capacity(brick_count);
    let mut brick_raw_pos: Vec<[f32; 3]> = Vec::with_capacity(NODES_PER_BRICK);
    let mut brick_nodes: Vec<NodeHot> = Vec::with_capacity(NODES_PER_BRICK);

    // Arrange bricks across 16 luminous stacked concentric rings (3D Transit galaxy).
    let num_rings = 16usize;
    let world_scale = (target_nodes as f32).cbrt() * 2.2;
    let mut world_min = [f32::INFINITY; 3];
    let mut world_max = [f32::NEG_INFINITY; 3];
    let mut node_cursor = 0u64;

    // Pass 1: Stream all NodeHot bricks sequentially (800 MB at 50M nodes).
    for b_idx in 0..brick_count {
        let count = ((target_nodes - node_cursor).min(NODES_PER_BRICK as u64)) as usize;
        let ring = b_idx % num_rings;
        let bricks_in_ring = brick_count.div_ceil(num_rings).max(1);
        let ring_slot = b_idx / num_rings;

        // Multi-track ring center for this spatial brick.
        let tracks = (bricks_in_ring as f32).sqrt().ceil().max(1.0) as usize;
        let track = ring_slot % tracks;
        let angle_idx = ring_slot / tracks;
        let per_track = bricks_in_ring.div_ceil(tracks).max(1);
        let theta = (angle_idx as f32 / per_track as f32) * TAU + (ring as f32 * 0.21);

        let t_ring = ring as f32 / (num_rings - 1).max(1) as f32;
        let y_ring = (0.5 - t_ring) * world_scale * 1.45;
        let outer_r = world_scale * (0.48 + 0.42 * (t_ring * PI).sin());
        let track_r = outer_r * (1.0 - 0.50 * (track as f32 / tracks.max(2) as f32));
        let bx = track_r * theta.cos();
        let bz = track_r * theta.sin();
        let by = y_ring + hash_signed((b_idx as u64) * 13 + 7) * (world_scale * 0.018);

        // Local brick spread sized so adjacent bricks form continuous dense rings.
        let spread = (outer_r * TAU / (per_track as f32).max(4.0))
            .clamp(1.2, world_scale * 0.085);

        brick_raw_pos.clear();
        let mut bmin = [f32::INFINITY; 3];
        let mut bmax = [f32::NEG_INFINITY; 3];
        let mut sum_pos = [0.0f64; 3];

        for local in 0..count {
            let gid = node_cursor + local as u64;
            let a = hash_f32(gid.wrapping_mul(3) + 1) * TAU;
            let r_loc = hash_f32(gid.wrapping_mul(3) + 2).sqrt() * spread;
            let y_loc = hash_signed(gid.wrapping_mul(3) + 3) * spread * 0.32;
            let p = [bx + r_loc * a.cos(), by + y_loc, bz + r_loc * a.sin()];
            for k in 0..3 {
                bmin[k] = bmin[k].min(p[k]);
                bmax[k] = bmax[k].max(p[k]);
                sum_pos[k] += p[k] as f64;
            }
            brick_raw_pos.push(p);
        }

        // Expand degenerate AABB slightly for safe quantization.
        for k in 0..3 {
            if (bmax[k] - bmin[k]) < 1e-3 {
                bmin[k] -= 0.5;
                bmax[k] += 0.5;
            }
            world_min[k] = world_min[k].min(bmin[k]);
            world_max[k] = world_max[k].max(bmax[k]);
        }

        let centroid = [
            (sum_pos[0] / count as f64) as f32,
            (sum_pos[1] / count as f64) as f32,
            (sum_pos[2] / count as f64) as f32,
        ];
        let extent = [
            (bmax[0] - bmin[0]) * 0.5,
            (bmax[1] - bmin[1]) * 0.5,
            (bmax[2] - bmin[2]) * 0.5,
        ];
        let proxy_radius = (extent[0] * extent[0] + extent[1] * extent[1] + extent[2] * extent[2])
            .sqrt()
            .max(0.5);

        let base_col = palette_color(ring, track as f32 / tracks.max(1) as f32);
        let proxy_color = pack_rgba8(base_col[0], base_col[1], base_col[2], 1.0);

        brick_nodes.clear();
        for local in 0..count {
            let gid = node_cursor + local as u64;
            let (qx, qy, qz) = quantize_pos(brick_raw_pos[local], bmin, bmax);
            let jitter = 0.82 + 0.18 * hash_f32(gid.wrapping_mul(5) + 11);
            let col = pack_rgba8(
                base_col[0] * jitter,
                base_col[1] * jitter,
                base_col[2] * jitter,
                1.0,
            );
            let rad = if local == 0 {
                (spread * 0.09).clamp(0.45, 2.2)
            } else {
                (spread * 0.032 * (0.7 + 0.6 * hash_f32(gid + 19))).clamp(0.18, 1.1)
            };
            brick_nodes.push(NodeHot {
                qx,
                qy,
                qz,
                radius_q: pack_radius(rad),
                color_rgba8: col,
                kind_flags: ((ring as u32) << 16),
            });
        }

        let raw_bytes: &[u8] = bytemuck::cast_slice(&brick_nodes);
        w.write_all(raw_bytes)?;
        cursor += raw_bytes.len() as u64;

        let e_count = if count < 2 {
            0
        } else {
            base_edges_per_brick.min(count.saturating_mul(2)).min(EDGES_PER_BRICK_CAP)
        };
        bricks.push(BrickMeta {
            aabb_min: bmin,
            node_offset: node_cursor as u32,
            aabb_max: bmax,
            node_count: count as u32,
            centroid,
            proxy_radius,
            proxy_color,
            edge_offset: 0, // filled during Pass 2
            edge_count: e_count as u32,
            flags: ring as u32,
        });
        node_cursor += count as u64;
    }

    // Pass 2: Stream all intra-brick EdgeHot sequentially (400 MB at 50M edges).
    pad_to_64(&mut w, &mut cursor)?;
    let intra_edges_offset = cursor;
    let mut total_intra_edges = 0u64;
    let mut brick_edges: Vec<EdgeHot> = Vec::with_capacity(EDGES_PER_BRICK_CAP);

    for (b_idx, brick) in bricks.iter_mut().enumerate() {
        brick.edge_offset = total_intra_edges as u32;
        let n = brick.node_count as usize;
        let ec = brick.edge_count as usize;
        if n < 2 || ec == 0 {
            brick.edge_count = 0;
            continue;
        }
        let ring = brick.flags as usize;
        let base_col = palette_color(ring, 0.5);
        let edge_col = pack_rgba8(base_col[0], base_col[1], base_col[2], 0.42);

        brick_edges.clear();
        for ei in 0..ec {
            let (s, d) = if ei < n - 1 {
                // Local hub-and-chain backbone inside brick for realistic graph structure.
                if ei % 16 == 0 {
                    (0u16, (ei + 1) as u16)
                } else {
                    (ei as u16, (ei + 1) as u16)
                }
            } else {
                let h = splitmix64((b_idx as u64).wrapping_mul(1_000_003) + ei as u64);
                let s = (h as usize % n) as u16;
                let mut d = ((h >> 24) as usize % n) as u16;
                if d == s {
                    d = ((s as usize + 1) % n) as u16;
                }
                (s, d)
            };
            brick_edges.push(EdgeHot {
                src_local: s,
                dst_local: d,
                color_rgba8: edge_col,
            });
        }
        let raw_bytes: &[u8] = bytemuck::cast_slice(&brick_edges);
        w.write_all(raw_bytes)?;
        cursor += raw_bytes.len() as u64;
        total_intra_edges += brick_edges.len() as u64;
    }

    // Pass 3: Write macro inter-brick highway skeleton edges.
    pad_to_64(&mut w, &mut cursor)?;
    let cross_edges_offset = cursor;
    let mut cross_edges = Vec::with_capacity(desired_cross as usize);
    let step = (brick_count / (desired_cross as usize).max(1)).max(1);
    for i in (0..brick_count).step_by(step) {
        if cross_edges.len() >= desired_cross as usize {
            break;
        }
        let a = &bricks[i];
        // Connect to next brick on same ring AND vertically to adjacent ring.
        let same_ring_next = (i + num_rings) % brick_count;
        if same_ring_next != i {
            let b = &bricks[same_ring_next];
            cross_edges.push(CrossEdgeHot {
                src_pos: a.centroid,
                color_rgba8: (a.proxy_color & 0x00FF_FFFF) | (96u32 << 24),
                dst_pos: b.centroid,
                width_flags: 1,
            });
        }
        let vert_next = (i + 1) % brick_count;
        if vert_next != i && cross_edges.len() < desired_cross as usize {
            let b = &bricks[vert_next];
            cross_edges.push(CrossEdgeHot {
                src_pos: a.centroid,
                color_rgba8: (b.proxy_color & 0x00FF_FFFF) | (72u32 << 24),
                dst_pos: b.centroid,
                width_flags: 2,
            });
        }
    }
    let cross_bytes: &[u8] = bytemuck::cast_slice(&cross_edges);
    w.write_all(cross_bytes)?;
    let _total_bytes = cursor + cross_bytes.len() as u64;

    // Finalize header + brick directory at start of file.
    let mut header = ArchiveHeader {
        magic: ARCHIVE_MAGIC,
        version: ARCHIVE_VERSION,
        nodes_per_brick: NODES_PER_BRICK as u32,
        node_count: target_nodes,
        intra_edge_count: total_intra_edges,
        cross_edge_count: cross_edges.len() as u64,
        brick_count: bricks.len() as u32,
        _pad0: 0,
        world_min,
        _pad1: 0.0,
        world_max,
        _pad2: 0.0,
        bricks_offset,
        nodes_offset,
        intra_edges_offset,
        cross_edges_offset,
        header_blake3: [0u8; 32],
    };
    let mut hasher = blake3::Hasher::new();
    hasher.update(bytemuck::bytes_of(&header));
    hasher.update(bytemuck::cast_slice(&bricks));
    header.header_blake3 = *hasher.finalize().as_bytes();

    w.flush()?;
    let mut file = w.into_inner()?;
    file.seek(SeekFrom::Start(0))?;
    file.write_all(bytemuck::bytes_of(&header))?;
    file.seek(SeekFrom::Start(bricks_offset))?;
    file.write_all(bytemuck::cast_slice(&bricks))?;
    file.flush()?;
    drop(file);

    if out_path.exists() {
        let _ = std::fs::remove_file(out_path);
    }
    std::fs::rename(&tmp_path, out_path)?;
    Ok((header, started.elapsed().as_secs_f64()))
}

/// Imports the LIVE ORRÆNIX Research Graph directly via `orraenix-workspace.exe` (`graph_snapshot`)
/// into a zero-copy V2 brick archive + cold metadata sidecar!
pub fn import_live_orraenix_archive(
    workspace_exe: &Path,
    host_config: &Path,
    out_path: &Path,
) -> Result<(ArchiveHeader, f64)> {
    let started = Instant::now();
    let mut child = Command::new(workspace_exe)
        .arg("serve")
        .arg(host_config)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .creation_flags(0x0800_0000)
        .spawn()
        .with_context(|| format!("spawn {}", workspace_exe.display()))?;

    let mut stdin = child.stdin.take().expect("piped stdin");
    let mut stdout = BufReader::with_capacity(128 * 1024, child.stdout.take().expect("piped stdout"));

    writeln!(
        stdin,
        "{}",
        json!({"jsonrpc":"2.0","id":1,"method":"initialize","params":{
            "protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"graph-engine-v2","version":"0.1.0"}
        }})
    )?;
    writeln!(
        stdin,
        "{}",
        json!({"jsonrpc":"2.0","method":"notifications/initialized"})
    )?;
    writeln!(
        stdin,
        "{}",
        json!({"jsonrpc":"2.0","id":2,"method":"tools/call",
            "params":{"name":"graph_snapshot","arguments":{"domains":["library","notebook"],"max_nodes":16384,"max_edges":32768}}})
    )?;
    stdin.flush()?;
    drop(stdin);

    let mut line = Vec::new();
    let mut snap_val = Value::Null;
    for expected_id in [1, 2] {
        line.clear();
        if stdout
            .by_ref()
            .take((12 * 1024 * 1024 + 2) as u64)
            .read_until(b'\n', &mut line)?
            == 0
        {
            bail!("unexpected EOF from orraenix-workspace");
        }
        let v: Value = serde_json::from_slice(&line)?;
        if v["id"] != expected_id || v.get("error").is_some() {
            bail!("orraenix-workspace RPC error: {v}");
        }
        if expected_id == 2 {
            let txt = v["result"]["content"][0]["text"]
                .as_str()
                .context("missing content text")?;
            snap_val = serde_json::from_str(txt)?;
        }
    }
    let _ = child.kill();
    let _ = child.wait();

    let table = |key: &str| -> Vec<String> {
        snap_val[key]
            .as_array()
            .map(|a| a.iter().map(|x| x.as_str().unwrap_or("").to_owned()).collect())
            .unwrap_or_default()
    };
    let domains = table("domains");
    let families = table("families");
    let record_kinds = table("record_kinds");
    let lifecycles = table("lifecycles");

    let raw_nodes = snap_val["nodes"]
        .as_array()
        .context("missing nodes array")?;
    let raw_edges = snap_val["edges"]
        .as_array()
        .context("missing edges array")?;

    let n = raw_nodes.len();
    if n == 0 {
        bail!("live ORRÆNIX graph_snapshot returned 0 nodes");
    }

    // Compute Transit multi-ring coordinates for all live ORRÆNIX nodes.
    let mut layers = vec![0usize; n];
    let mut labels = Vec::with_capacity(n);
    for (i, item) in raw_nodes.iter().enumerate() {
        let arr = item.as_array().context("node tuple")?;
        let dom = domains
            .get(arr[0].as_u64().unwrap_or(0) as usize)
            .cloned()
            .unwrap_or_default();
        let local_id = arr[1].as_str().unwrap_or("").to_owned();
        let revision_id = arr[2].as_str().unwrap_or("").to_owned();
        let fam = families
            .get(arr[4].as_u64().unwrap_or(0) as usize)
            .cloned()
            .unwrap_or_default();
        let kind = record_kinds
            .get(arr[5].as_u64().unwrap_or(0) as usize)
            .cloned()
            .unwrap_or_default();
        let auth = lifecycles
            .get(arr[6].as_u64().unwrap_or(0) as usize)
            .cloned()
            .unwrap_or_default();
        let title = arr[8].as_str().unwrap_or(&local_id).to_owned();

        let l = if kind.contains("pain") {
            7
        } else if auth == "verified" || auth == "governing" {
            0
        } else if dom == "notebook" || fam == "collaborative" || fam == "epistemic" {
            2
        } else if fam == "scientific" || kind == "run" || kind == "experiment" {
            1
        } else if fam == "operational" || kind == "receipt" {
            3
        } else if fam == "source" || kind == "artifact" {
            4
        } else {
            5
        };
        layers[i] = l;
        labels.push(ColdNodeLabel {
            domain_id: dom,
            local_id,
            revision_id,
            title,
            kind,
            authority: auth,
        });
    }

    // Assign Transit ring positions.
    let mut by_layer: [Vec<usize>; 8] = Default::default();
    for (i, &l) in layers.iter().enumerate() {
        by_layer[l.min(7)].push(i);
    }
    let active_layers: Vec<usize> = (0..8).filter(|&l| !by_layer[l].is_empty()).collect();
    let mut pos = vec![[0.0f32; 3]; n];
    let mut world_min = [f32::INFINITY; 3];
    let mut world_max = [f32::NEG_INFINITY; 3];
    let y_center = (active_layers.len() as f32 - 1.0) * 0.5;
    for (rank, &l) in active_layers.iter().enumerate() {
        let group = &by_layer[l];
        let count = group.len();
        let y = (y_center - rank as f32) * 11.0;
        let t = rank as f32 / (active_layers.len().saturating_sub(1).max(1)) as f32;
        let outer_r = 24.0 + 18.0 * (0.55 + 0.45 * (t * PI).sin());
        let tracks = count.div_ceil(180).max(1);
        let per_track = count.div_ceil(tracks).max(1);
        for (idx, &orig) in group.iter().enumerate() {
            let track = idx / per_track;
            let tc = per_track.min(count - track * per_track).max(1);
            let phase = (idx % per_track) as f32 / tc as f32 * TAU;
            let r = outer_r * (1.0 - 0.50 * (track as f32 / tracks.max(2) as f32));
            let p = [r * phase.cos(), y, r * phase.sin()];
            pos[orig] = p;
            for k in 0..3 {
                world_min[k] = world_min[k].min(p[k]);
                world_max[k] = world_max[k].max(p[k]);
            }
        }
    }

    // Sort all nodes by 3D Morton code so spatial bricks are spatially tight!
    let mut order: Vec<usize> = (0..n).collect();
    order.sort_unstable_by_key(|&i| morton_3d(pos[i][0], pos[i][1], pos[i][2], world_min, world_max));
    let mut orig_to_sorted = vec![0usize; n];
    let mut sorted_labels = Vec::with_capacity(n);
    for (sorted_idx, &orig) in order.iter().enumerate() {
        orig_to_sorted[orig] = sorted_idx;
        sorted_labels.push(labels[orig].clone());
    }

    let brick_count = n.div_ceil(NODES_PER_BRICK);
    let mut bricks = Vec::with_capacity(brick_count);
    let mut all_nodes = Vec::with_capacity(n);

    for b_idx in 0..brick_count {
        let start = b_idx * NODES_PER_BRICK;
        let end = (start + NODES_PER_BRICK).min(n);
        let count = end - start;
        let mut bmin = [f32::INFINITY; 3];
        let mut bmax = [f32::NEG_INFINITY; 3];
        let mut sum_pos = [0.0f64; 3];
        let mut sum_col = [0.0f64; 3];

        for &orig in &order[start..end] {
            let p = pos[orig];
            let c = palette_color(layers[orig], 0.5);
            for k in 0..3 {
                bmin[k] = bmin[k].min(p[k]);
                bmax[k] = bmax[k].max(p[k]);
                sum_pos[k] += p[k] as f64;
                sum_col[k] += c[k] as f64;
            }
        }
        for k in 0..3 {
            if (bmax[k] - bmin[k]) < 1e-3 {
                bmin[k] -= 0.5;
                bmax[k] += 0.5;
            }
        }
        for &orig in &order[start..end] {
            let (qx, qy, qz) = quantize_pos(pos[orig], bmin, bmax);
            let c = palette_color(layers[orig], 0.6);
            all_nodes.push(NodeHot {
                qx,
                qy,
                qz,
                radius_q: pack_radius(1.1),
                color_rgba8: pack_rgba8(c[0], c[1], c[2], 1.0),
                kind_flags: (layers[orig] as u32) << 16,
            });
        }
        let centroid = [
            (sum_pos[0] / count as f64) as f32,
            (sum_pos[1] / count as f64) as f32,
            (sum_pos[2] / count as f64) as f32,
        ];
        let ext = [
            (bmax[0] - bmin[0]) * 0.5,
            (bmax[1] - bmin[1]) * 0.5,
            (bmax[2] - bmin[2]) * 0.5,
        ];
        let proxy_radius = (ext[0] * ext[0] + ext[1] * ext[1] + ext[2] * ext[2])
            .sqrt()
            .max(1.0);
        let proxy_color = pack_rgba8(
            (sum_col[0] / count as f64) as f32,
            (sum_col[1] / count as f64) as f32,
            (sum_col[2] / count as f64) as f32,
            1.0,
        );
        bricks.push(BrickMeta {
            aabb_min: bmin,
            node_offset: start as u32,
            aabb_max: bmax,
            node_count: count as u32,
            centroid,
            proxy_radius,
            proxy_color,
            edge_offset: 0,
            edge_count: 0,
            flags: 0,
        });
    }

    // Partition edges into intra-brick vs cross-brick (100% of edges preserved!).
    let mut intra_by_brick: Vec<Vec<EdgeHot>> = vec![Vec::new(); brick_count];
    let mut cross_edges = Vec::new();
    for item in raw_edges {
        let Some(arr) = item.as_array() else { continue };
        let Some(u) = arr[0].as_u64().map(|v| v as usize) else { continue };
        let Some(v) = arr[1].as_u64().map(|v| v as usize) else { continue };
        if u >= n || v >= n || u == v {
            continue;
        }
        let su = orig_to_sorted[u];
        let sv = orig_to_sorted[v];
        let bu = su / NODES_PER_BRICK;
        let bv = sv / NODES_PER_BRICK;
        let c = palette_color(layers[u], 0.5);
        let col = pack_rgba8(c[0], c[1], c[2], 0.45);
        if bu == bv && intra_by_brick[bu].len() < EDGES_PER_BRICK_CAP {
            intra_by_brick[bu].push(EdgeHot {
                src_local: (su % NODES_PER_BRICK) as u16,
                dst_local: (sv % NODES_PER_BRICK) as u16,
                color_rgba8: col,
            });
        } else {
            cross_edges.push(CrossEdgeHot {
                src_pos: pos[u],
                color_rgba8: col,
                dst_pos: pos[v],
                width_flags: 1,
            });
        }
    }

    let mut all_intra = Vec::new();
    for (b_idx, list) in intra_by_brick.into_iter().enumerate() {
        bricks[b_idx].edge_offset = all_intra.len() as u32;
        bricks[b_idx].edge_count = list.len() as u32;
        all_intra.extend(list);
    }

    // Write verified PHXG2 file + cold labels sidecar.
    let header_size = std::mem::size_of::<ArchiveHeader>() as u64;
    let bricks_offset = align64(header_size);
    let bricks_bytes = (bricks.len() as u64) * (std::mem::size_of::<BrickMeta>() as u64);
    let nodes_offset = align64(bricks_offset + bricks_bytes);
    let nodes_bytes = (all_nodes.len() as u64) * (std::mem::size_of::<NodeHot>() as u64);
    let intra_edges_offset = align64(nodes_offset + nodes_bytes);
    let intra_bytes = (all_intra.len() as u64) * (std::mem::size_of::<EdgeHot>() as u64);
    let cross_edges_offset = align64(intra_edges_offset + intra_bytes);

    let mut header = ArchiveHeader {
        magic: ARCHIVE_MAGIC,
        version: ARCHIVE_VERSION,
        nodes_per_brick: NODES_PER_BRICK as u32,
        node_count: all_nodes.len() as u64,
        intra_edge_count: all_intra.len() as u64,
        cross_edge_count: cross_edges.len() as u64,
        brick_count: bricks.len() as u32,
        _pad0: 0,
        world_min,
        _pad1: 0.0,
        world_max,
        _pad2: 0.0,
        bricks_offset,
        nodes_offset,
        intra_edges_offset,
        cross_edges_offset,
        header_blake3: [0u8; 32],
    };
    let mut hasher = blake3::Hasher::new();
    hasher.update(bytemuck::bytes_of(&header));
    hasher.update(bytemuck::cast_slice(&bricks));
    header.header_blake3 = *hasher.finalize().as_bytes();

    let tmp_path = out_path.with_extension("phxg2.tmp");
    let mut w = BufWriter::with_capacity(4 * 1024 * 1024, File::create(&tmp_path)?);
    let mut cursor = 0u64;
    w.write_all(bytemuck::bytes_of(&header))?;
    cursor += header_size;
    pad_to_64(&mut w, &mut cursor)?;
    w.write_all(bytemuck::cast_slice(&bricks))?;
    cursor += bricks_bytes;
    pad_to_64(&mut w, &mut cursor)?;
    w.write_all(bytemuck::cast_slice(&all_nodes))?;
    cursor += nodes_bytes;
    pad_to_64(&mut w, &mut cursor)?;
    w.write_all(bytemuck::cast_slice(&all_intra))?;
    cursor += intra_bytes;
    pad_to_64(&mut w, &mut cursor)?;
    w.write_all(bytemuck::cast_slice(&cross_edges))?;
    w.flush()?;
    drop(w);

    if out_path.exists() {
        let _ = std::fs::remove_file(out_path);
    }
    std::fs::rename(&tmp_path, out_path)?;

    let meta_path = out_path.with_extension("meta.json");
    std::fs::write(&meta_path, serde_json::to_vec(&sorted_labels)?)?;

    Ok((header, started.elapsed().as_secs_f64()))
}
