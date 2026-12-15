//! V2 Spatial-Hierarchical Brick-Tree Graph Archive (`PHXG2`).
//!
//! Zero-copy memory-mapped SoA storage designed for 50M+ nodes and 50M+ edges:
//! - `NodeHot` = 16 bytes (brick-relative quantized `u16x3` + `u16` radius + `RGBA8` + `kind_flags`)
//! - `EdgeHot` = 8 bytes (intra-brick `u16` pair + `RGBA8` color — zero cross-brick pointer chasing)
//! - `CrossEdgeHot` = 28 bytes (optional macro inter-brick skeleton edges)
//! - `BrickMeta` = 64 bytes (tight AABB + LOD proxy centroid/radius/color + slice offsets)

use anyhow::{anyhow, bail, Context, Result};
use bytemuck::{Pod, Zeroable};
use memmap2::Mmap;
use std::fs::File;
use std::path::{Path, PathBuf};

pub const ARCHIVE_MAGIC: [u8; 8] = *b"PHXG2\0\0\0";
pub const ARCHIVE_VERSION: u32 = 2;
pub const NODES_PER_BRICK: usize = 4096;
pub const EDGES_PER_BRICK_CAP: usize = 4096;

#[repr(C)]
#[derive(Clone, Copy, Debug, Default, Pod, Zeroable)]
pub struct ArchiveHeader {
    pub magic: [u8; 8],
    pub version: u32,
    pub nodes_per_brick: u32,
    pub node_count: u64,
    pub intra_edge_count: u64,
    pub cross_edge_count: u64,
    pub brick_count: u32,
    pub _pad0: u32,
    pub world_min: [f32; 3],
    pub _pad1: f32,
    pub world_max: [f32; 3],
    pub _pad2: f32,
    pub bricks_offset: u64,
    pub nodes_offset: u64,
    pub intra_edges_offset: u64,
    pub cross_edges_offset: u64,
    pub header_blake3: [u8; 32],
}

const _: () = assert!(std::mem::size_of::<ArchiveHeader>() == 144);

#[repr(C)]
#[derive(Clone, Copy, Debug, Default, Pod, Zeroable)]
pub struct BrickMeta {
    pub aabb_min: [f32; 3],
    pub node_offset: u32,
    pub aabb_max: [f32; 3],
    pub node_count: u32,
    pub centroid: [f32; 3],
    pub proxy_radius: f32,
    pub proxy_color: u32,
    pub edge_offset: u32,
    pub edge_count: u32,
    pub flags: u32,
}

const _: () = assert!(std::mem::size_of::<BrickMeta>() == 64);

#[repr(C)]
#[derive(Clone, Copy, Debug, Default, Pod, Zeroable)]
pub struct NodeHot {
    pub qx: u16,
    pub qy: u16,
    pub qz: u16,
    pub radius_q: u16, // radius * 256.0 (0.0 .. 255.996)
    pub color_rgba8: u32,
    pub kind_flags: u32,
}

const _: () = assert!(std::mem::size_of::<NodeHot>() == 16);

#[repr(C)]
#[derive(Clone, Copy, Debug, Default, Pod, Zeroable)]
pub struct EdgeHot {
    pub src_local: u16,
    pub dst_local: u16,
    pub color_rgba8: u32,
}

const _: () = assert!(std::mem::size_of::<EdgeHot>() == 8);

#[repr(C)]
#[derive(Clone, Copy, Debug, Default, Pod, Zeroable)]
pub struct CrossEdgeHot {
    pub src_pos: [f32; 3],
    pub color_rgba8: u32,
    pub dst_pos: [f32; 3],
    pub width_flags: u32,
}

const _: () = assert!(std::mem::size_of::<CrossEdgeHot>() == 32);

#[inline]
pub fn pack_rgba8(r: f32, g: f32, b: f32, a: f32) -> u32 {
    let rb = (r.clamp(0.0, 1.0) * 255.0 + 0.5) as u32;
    let gb = (g.clamp(0.0, 1.0) * 255.0 + 0.5) as u32;
    let bb = (b.clamp(0.0, 1.0) * 255.0 + 0.5) as u32;
    let ab = (a.clamp(0.0, 1.0) * 255.0 + 0.5) as u32;
    rb | (gb << 8) | (bb << 16) | (ab << 24)
}

#[inline]
pub fn quantize_pos(pos: [f32; 3], aabb_min: [f32; 3], aabb_max: [f32; 3]) -> (u16, u16, u16) {
    let q = |v: f32, lo: f32, hi: f32| -> u16 {
        let span = hi - lo;
        if span <= 1e-6 {
            32768
        } else {
            let t = ((v - lo) / span).clamp(0.0, 1.0);
            (t * 65535.0 + 0.5) as u16
        }
    };
    (
        q(pos[0], aabb_min[0], aabb_max[0]),
        q(pos[1], aabb_min[1], aabb_max[1]),
        q(pos[2], aabb_min[2], aabb_max[2]),
    )
}

#[inline]
pub fn dequantize_pos(node: &NodeHot, brick: &BrickMeta) -> [f32; 3] {
    let inv = 1.0 / 65535.0;
    [
        brick.aabb_min[0] + (brick.aabb_max[0] - brick.aabb_min[0]) * (node.qx as f32 * inv),
        brick.aabb_min[1] + (brick.aabb_max[1] - brick.aabb_min[1]) * (node.qy as f32 * inv),
        brick.aabb_min[2] + (brick.aabb_max[2] - brick.aabb_min[2]) * (node.qz as f32 * inv),
    ]
}

#[inline]
pub fn pack_radius(radius: f32) -> u16 {
    (radius.clamp(0.01, 255.0) * 256.0 + 0.5) as u16
}

#[inline]
pub fn unpack_radius(radius_q: u16) -> f32 {
    (radius_q as f32) / 256.0
}

#[inline]
pub fn align64(offset: u64) -> u64 {
    (offset + 63) & !63
}

/// Optional cold metadata sidecar for human-readable node inspection (kept out of VRAM).
#[derive(Clone, Debug, serde::Serialize, serde::Deserialize)]
pub struct ColdNodeLabel {
    pub domain_id: String,
    pub local_id: String,
    pub revision_id: String,
    pub title: String,
    pub kind: String,
    pub authority: String,
}

/// Zero-copy memory-mapped handle to a `PHXG2` spatial brick-tree archive.
#[allow(dead_code)]
pub struct GraphArchiveV2 {
    pub path: PathBuf,
    pub header: ArchiveHeader,
    mmap: Mmap,
    pub cold_labels: Option<Vec<ColdNodeLabel>>,
}

impl GraphArchiveV2 {
    pub fn open(path: impl AsRef<Path>) -> Result<Self> {
        let path = path.as_ref().to_path_buf();
        let file = File::open(&path)
            .with_context(|| format!("open graph v2 archive {}", path.display()))?;
        // SAFETY: Archive files are written atomically before open and never mutated in place.
        let mmap = unsafe { Mmap::map(&file) }
            .with_context(|| format!("mmap graph v2 archive {}", path.display()))?;
        let hdr_len = std::mem::size_of::<ArchiveHeader>();
        if mmap.len() < hdr_len {
            bail!("archive truncated before header");
        }
        let header: ArchiveHeader = *bytemuck::from_bytes(&mmap[..hdr_len]);
        if header.magic != ARCHIVE_MAGIC {
            bail!("invalid PHXG2 archive magic");
        }
        if header.version != ARCHIVE_VERSION {
            bail!("unsupported PHXG2 version {}", header.version);
        }

        // Verify exact byte bounds for every section.
        let bricks_bytes = (header.brick_count as u64) * (std::mem::size_of::<BrickMeta>() as u64);
        let nodes_bytes = header.node_count * (std::mem::size_of::<NodeHot>() as u64);
        let intra_bytes = header.intra_edge_count * (std::mem::size_of::<EdgeHot>() as u64);
        let cross_bytes = header.cross_edge_count * (std::mem::size_of::<CrossEdgeHot>() as u64);
        let file_len = mmap.len() as u64;
        for (name, off, len) in [
            ("bricks", header.bricks_offset, bricks_bytes),
            ("nodes", header.nodes_offset, nodes_bytes),
            ("intra_edges", header.intra_edges_offset, intra_bytes),
            ("cross_edges", header.cross_edges_offset, cross_bytes),
        ] {
            let end = off
                .checked_add(len)
                .ok_or_else(|| anyhow!("{name} section offset overflow"))?;
            if off % 64 != 0 || end > file_len {
                bail!("{name} section out of bounds or unaligned ({off}..{end} > {file_len})");
            }
        }

        // Optional cold metadata sidecar (`<archive>.meta.json`).
        let meta_path = path.with_extension("meta.json");
        let cold_labels = if meta_path.exists() {
            std::fs::read(&meta_path)
                .ok()
                .and_then(|b| serde_json::from_slice::<Vec<ColdNodeLabel>>(&b).ok())
        } else {
            None
        };

        Ok(Self {
            path,
            header,
            mmap,
            cold_labels,
        })
    }

    #[inline]
    pub fn file_size_bytes(&self) -> u64 {
        self.mmap.len() as u64
    }

    #[inline]
    pub fn bricks(&self) -> &[BrickMeta] {
        let start = self.header.bricks_offset as usize;
        let len = (self.header.brick_count as usize) * std::mem::size_of::<BrickMeta>();
        bytemuck::cast_slice(&self.mmap[start..start + len])
    }

    #[inline]
    pub fn brick_nodes(&self, brick_idx: usize) -> &[NodeHot] {
        let b = &self.bricks()[brick_idx];
        let start = self.header.nodes_offset as usize
            + (b.node_offset as usize) * std::mem::size_of::<NodeHot>();
        let len = (b.node_count as usize) * std::mem::size_of::<NodeHot>();
        bytemuck::cast_slice(&self.mmap[start..start + len])
    }

    #[inline]
    pub fn brick_edges(&self, brick_idx: usize) -> &[EdgeHot] {
        let b = &self.bricks()[brick_idx];
        if b.edge_count == 0 {
            return &[];
        }
        let start = self.header.intra_edges_offset as usize
            + (b.edge_offset as usize) * std::mem::size_of::<EdgeHot>();
        let len = (b.edge_count as usize) * std::mem::size_of::<EdgeHot>();
        bytemuck::cast_slice(&self.mmap[start..start + len])
    }

    #[inline]
    pub fn cross_edges(&self) -> &[CrossEdgeHot] {
        if self.header.cross_edge_count == 0 {
            return &[];
        }
        let start = self.header.cross_edges_offset as usize;
        let len = (self.header.cross_edge_count as usize) * std::mem::size_of::<CrossEdgeHot>();
        bytemuck::cast_slice(&self.mmap[start..start + len])
    }

    pub fn describe_node(&self, brick_idx: usize, local_idx: u32) -> String {
        let global_id = self.bricks()[brick_idx].node_offset as usize + local_idx as usize;
        if let Some(labels) = self.cold_labels.as_ref() {
            if let Some(lbl) = labels.get(global_id) {
                return format!(
                    "{}/{} · {} [{} · {}]",
                    lbl.domain_id, lbl.local_id, lbl.title, lbl.kind, lbl.authority
                );
            }
        }
        format!("node#{global_id} (brick {brick_idx}, local {local_idx})")
    }
}

/// 3D Morton code (10 bits per axis -> 30-bit Z-order curve) for spatial brick sorting.
#[inline]
pub fn morton_3d(x: f32, y: f32, z: f32, wmin: [f32; 3], wmax: [f32; 3]) -> u32 {
    fn expand_bits(mut v: u32) -> u32 {
        v = (v | (v << 16)) & 0x0300_00FF;
        v = (v | (v << 8)) & 0x0300_F00F;
        v = (v | (v << 4)) & 0x030C_30C3;
        v = (v | (v << 2)) & 0x0924_9249;
        v
    }
    let norm = |v: f32, lo: f32, hi: f32| -> u32 {
        let span = (hi - lo).max(1e-6);
        let t = ((v - lo) / span).clamp(0.0, 1.0);
        (t * 1023.0 + 0.5) as u32
    };
    let ix = expand_bits(norm(x, wmin[0], wmax[0]));
    let iy = expand_bits(norm(y, wmin[1], wmax[1]));
    let iz = expand_bits(norm(z, wmin[2], wmax[2]));
    ix | (iy << 1) | (iz << 2)
}
