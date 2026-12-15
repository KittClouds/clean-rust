//! Zero-copy memory-mapped `PHXG2` Spatial Brick-Tree Graph Archive reader.
//!
//! Binary-compatible with Graph Engine V2 archives (`orraenix-live.phxg2`,
//! `synth-1m.phxg2`, `synth-10m.phxg2`, `synth-50m.phxg2`):
//! - `ArchiveHeader` = 144 bytes
//! - `BrickMeta`     =  64 bytes (4,096 nodes + up to 4,096 intra-brick edges per brick)
//! - `NodeHot`       =  16 bytes (quantized u16x3 brick-relative coords + radius + RGBA8 + kind/flags)
//! - `EdgeHot`       =   8 bytes (intra-brick u16 pair + RGBA8)
//! - `CrossEdgeHot`  =  32 bytes (macro inter-brick skeleton edges)
//! - Optional `.labels` cold sidecar for `O(1)` metadata lookup on hover/click.

use crate::RenderError;
use bytemuck::{Pod, Zeroable};
use memmap2::Mmap;
use std::fs::File;
use std::path::{Path, PathBuf};

pub const ARCHIVE_MAGIC: [u8; 8] = *b"PHXG2\0\0\0";
pub const ARCHIVE_VERSION: u32 = 2;
pub const NODES_PER_BRICK: usize = 4096;
pub const EDGES_PER_BRICK_CAP: usize = 4096;

#[repr(C)]
#[derive(Clone, Copy, Debug, Pod, Zeroable)]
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
    pub source_blake3: [u8; 32],
}

const _: () = assert!(std::mem::size_of::<ArchiveHeader>() == 144);

#[repr(C)]
#[derive(Clone, Copy, Debug, Pod, Zeroable)]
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
#[derive(Clone, Copy, Debug, Pod, Zeroable)]
pub struct NodeHot {
    pub qx: u16,
    pub qy: u16,
    pub qz: u16,
    pub qrad: u16,
    pub color_rgba8: u32,
    pub kind_flags: u32,
}

const _: () = assert!(std::mem::size_of::<NodeHot>() == 16);

#[repr(C)]
#[derive(Clone, Copy, Debug, Pod, Zeroable)]
pub struct EdgeHot {
    pub src_local: u16,
    pub dst_local: u16,
    pub color_rgba8: u32,
}

const _: () = assert!(std::mem::size_of::<EdgeHot>() == 8);

#[repr(C)]
#[derive(Clone, Copy, Debug, Pod, Zeroable)]
pub struct CrossEdgeHot {
    pub src_pos: [f32; 3],
    pub color_rgba8: u32,
    pub dst_pos: [f32; 3],
    pub width_flags: u32,
}

const _: () = assert!(std::mem::size_of::<CrossEdgeHot>() == 32);

#[inline]
pub fn dequantize_pos(brick: &BrickMeta, node: &NodeHot) -> [f32; 3] {
    let inv = 1.0 / 65535.0;
    [
        brick.aabb_min[0] + (brick.aabb_max[0] - brick.aabb_min[0]) * (node.qx as f32 * inv),
        brick.aabb_min[1] + (brick.aabb_max[1] - brick.aabb_min[1]) * (node.qy as f32 * inv),
        brick.aabb_min[2] + (brick.aabb_max[2] - brick.aabb_min[2]) * (node.qz as f32 * inv),
    ]
}

#[inline]
pub fn dequantize_radius(qrad: u16) -> f32 {
    (qrad as f32 / 65535.0) * 6.0 + 0.08
}

#[derive(Clone, Debug)]
pub struct ColdNodeLabel {
    pub title: String,
    pub kind: String,
    pub domain: String,
}

pub struct GraphArchiveV2 {
    pub path: PathBuf,
    pub header: ArchiveHeader,
    mmap: Mmap,
    cold_labels: Vec<ColdNodeLabel>,
}

impl GraphArchiveV2 {
    pub fn open(path: &Path) -> Result<Self, RenderError> {
        let file = File::open(path).map_err(|e| {
            RenderError::BrickArchive(format!("open {}: {e}", path.display()))
        })?;
        let mmap = unsafe { Mmap::map(&file) }.map_err(|e| {
            RenderError::BrickArchive(format!("mmap {}: {e}", path.display()))
        })?;
        let hdr_len = std::mem::size_of::<ArchiveHeader>();
        if mmap.len() < hdr_len {
            return Err(RenderError::BrickArchive(format!(
                "archive {} truncated ({} bytes)",
                path.display(),
                mmap.len()
            )));
        }
        let header: ArchiveHeader = *bytemuck::from_bytes(&mmap[..hdr_len]);
        if header.magic != ARCHIVE_MAGIC {
            return Err(RenderError::BrickArchive(format!(
                "invalid PHXG2 magic in {}",
                path.display()
            )));
        }
        if header.version != ARCHIVE_VERSION {
            return Err(RenderError::BrickArchive(format!(
                "unsupported PHXG2 version {}",
                header.version
            )));
        }

        // Validate table bounds up front so zero-copy slice access is always safe.
        let bricks_end = header.bricks_offset
            + (header.brick_count as u64) * (std::mem::size_of::<BrickMeta>() as u64);
        let nodes_end = header.nodes_offset
            + header.node_count * (std::mem::size_of::<NodeHot>() as u64);
        let intra_end = header.intra_edges_offset
            + header.intra_edge_count * (std::mem::size_of::<EdgeHot>() as u64);
        let cross_end = header.cross_edges_offset
            + header.cross_edge_count * (std::mem::size_of::<CrossEdgeHot>() as u64);
        let len = mmap.len() as u64;
        if bricks_end > len || nodes_end > len || intra_end > len || cross_end > len {
            return Err(RenderError::BrickArchive(format!(
                "archive {} section bounds exceed file length ({len} bytes)",
                path.display()
            )));
        }

        let sidecar_path = path.with_extension("labels");
        let cold_labels = if sidecar_path.exists() {
            load_cold_labels(&sidecar_path).unwrap_or_default()
        } else {
            Vec::new()
        };

        Ok(Self {
            path: path.to_path_buf(),
            header,
            mmap,
            cold_labels,
        })
    }

    #[inline]
    pub fn bricks(&self) -> &[BrickMeta] {
        let start = self.header.bricks_offset as usize;
        let byte_len = self.header.brick_count as usize * std::mem::size_of::<BrickMeta>();
        bytemuck::cast_slice(&self.mmap[start..start + byte_len])
    }

    #[inline]
    pub fn brick_nodes(&self, brick_idx: usize) -> &[NodeHot] {
        let b = &self.bricks()[brick_idx];
        let start = self.header.nodes_offset as usize
            + b.node_offset as usize * std::mem::size_of::<NodeHot>();
        let count = (b.node_count as usize).min(NODES_PER_BRICK);
        let byte_len = count * std::mem::size_of::<NodeHot>();
        bytemuck::cast_slice(&self.mmap[start..start + byte_len])
    }

    #[inline]
    pub fn brick_edges(&self, brick_idx: usize) -> &[EdgeHot] {
        let b = &self.bricks()[brick_idx];
        let start = self.header.intra_edges_offset as usize
            + b.edge_offset as usize * std::mem::size_of::<EdgeHot>();
        let count = (b.edge_count as usize).min(EDGES_PER_BRICK_CAP);
        let byte_len = count * std::mem::size_of::<EdgeHot>();
        bytemuck::cast_slice(&self.mmap[start..start + byte_len])
    }

    #[inline]
    pub fn cross_edges(&self) -> &[CrossEdgeHot] {
        let start = self.header.cross_edges_offset as usize;
        let byte_len = self.header.cross_edge_count as usize * std::mem::size_of::<CrossEdgeHot>();
        bytemuck::cast_slice(&self.mmap[start..start + byte_len])
    }

    #[inline]
    pub fn total_edge_count(&self) -> u64 {
        self.header.intra_edge_count + self.header.cross_edge_count
    }

    #[inline]
    pub fn label_for_node(&self, global_node_idx: u64) -> String {
        if let Some(l) = self.cold_labels.get(global_node_idx as usize) {
            if !l.domain.is_empty() {
                return format!("{} [{} · {}]", l.title, l.kind, l.domain);
            }
            return format!("{} [{}]", l.title, l.kind);
        }
        format!("Node #{global_node_idx}")
    }
}

fn load_cold_labels(path: &Path) -> std::io::Result<Vec<ColdNodeLabel>> {
    let text = std::fs::read_to_string(path)?;
    let mut out = Vec::new();
    for line in text.lines() {
        let mut parts = line.splitn(3, '\t');
        let domain = parts.next().unwrap_or("").to_string();
        let kind = parts.next().unwrap_or("node").to_string();
        let title = parts.next().unwrap_or("").to_string();
        out.push(ColdNodeLabel {
            title,
            kind,
            domain,
        });
    }
    Ok(out)
}
