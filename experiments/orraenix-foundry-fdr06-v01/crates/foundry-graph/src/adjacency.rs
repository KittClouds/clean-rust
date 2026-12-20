use std::fs::{self, File};
use std::io::Write;
use std::mem::{align_of, size_of};
use std::path::Path;

use foundry_contract::{Digest, GenerationId, SourceError, WorktreeId};
use foundry_resolution::{
    CodeEdgeKind, ResolvedGraphNode, ResolvedWorkspaceGraph, StableSymbolId,
    scope::EdgeCertainty,
};
use foundry_structure::StringInterner;
use hashbrown::HashMap;
use memmap2::Mmap;
use serde::{Deserialize, Serialize};

const GRAPH_MAGIC: [u8; 8] = *b"FDR06GRP";
const GRAPH_FMT_VERSION: u32 = 1;
pub const GRAPH_NONE: u32 = u32::MAX;

/// 12-byte forward edge exactly matching §8 Physical Graph Representation.
#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct CodeEdge {
    pub target: u32,
    pub witness_id: u32,
    pub kind: u16,
    pub resolution: u8,
    pub flags: u8,
}
const _: () = assert!(size_of::<CodeEdge>() == 12);

/// 16-byte witness binding an edge to exact FDR-02 source coordinates (resolving Gap 1).
#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct EdgeWitnessBin {
    pub worktree_id_str: u32,
    pub file_path_str: u32,
    pub start_byte: u32,
    pub end_byte: u32,
}
const _: () = assert!(size_of::<EdgeWitnessBin>() == 16);

#[repr(C)]
#[derive(Clone, Copy, Debug)]
pub struct CompactNodeBin {
    pub stable_id_str: u32,
    pub name_str: u32,
    pub qualified_name_str: u32,
    pub file_path_str: u32,
    pub worktree_id_str: u32,
    pub repo_name_str: u32,
    pub signature_str: u32,
    pub start_byte: u32,
    pub end_byte: u32,
    pub kind: u16,
    pub flags: u16,
}
const _: () = assert!(size_of::<CompactNodeBin>() == 40);

#[repr(C)]
#[derive(Clone, Copy, Debug)]
pub struct StringSpanBin {
    pub offset: u32,
    pub len: u32,
}
const _: () = assert!(size_of::<StringSpanBin>() == 8);

#[repr(C)]
#[derive(Clone, Copy, Debug)]
pub struct GraphPackHeader {
    pub magic: [u8; 8],
    pub format_version: u32,
    pub _reserved: u32,
    pub generation_id: u64,
    pub seal: [u8; 32],
    pub env_digest: [u8; 32],
    pub node_count: u64,
    pub edge_count: u64,
    pub witness_count: u64,
    pub string_span_count: u64,
    pub string_bytes_len: u64,
    pub nodes_offset: u64,
    pub out_offsets_offset: u64,
    pub out_edges_offset: u64,
    pub in_offsets_offset: u64,
    pub in_edge_ids_offset: u64,
    pub edge_sources_offset: u64,
    pub witnesses_offset: u64,
    pub string_spans_offset: u64,
    pub string_bytes_offset: u64,
}
const _: () = assert!(size_of::<GraphPackHeader>() == 200);

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct EdgeWitness {
    pub witness_id: u32,
    pub worktree_id: WorktreeId,
    pub file_path: String,
    pub content_blake3: Digest,
    pub start_byte: u32,
    pub end_byte: u32,
    pub reference_ord: u32,
    pub reason: String,
}

#[derive(Clone, Debug)]
pub struct ComputationalGraph {
    pub generation: GenerationId,
    pub parent_generation: Option<GenerationId>,
    pub seal: Digest,
    pub env_digest: Digest,
    pub nodes: Box<[ResolvedGraphNode]>,
    pub outgoing_offsets: Box<[u32]>,
    pub outgoing_edges: Box<[CodeEdge]>,
    pub incoming_offsets: Box<[u32]>,
    pub incoming_edge_ids: Box<[u32]>,
    /// Reverse endpoint (`src` for each `edge_id` in `0..outgoing_edges.len()`), 4 B/edge.
    pub edge_sources: Box<[u32]>,
    pub witnesses: Box<[EdgeWitness]>,
    pub by_stable_id: HashMap<StableSymbolId, u32>,
    pub by_name: HashMap<String, Vec<u32>>,
    pub by_qualified: HashMap<String, Vec<u32>>,
}

impl ComputationalGraph {
    pub fn from_resolved(
        generation: GenerationId,
        parent_generation: Option<GenerationId>,
        env_digest: Digest,
        resolved: ResolvedWorkspaceGraph,
    ) -> Self {
        let n = resolved.nodes.len();
        let m = resolved.edges.len();

        let mut per_node_out: Vec<Vec<(CodeEdge, u32)>> = vec![Vec::new(); n];
        let mut witnesses = Vec::with_capacity(m);

        for e in resolved.edges {
            let wid = witnesses.len() as u32;
            witnesses.push(EdgeWitness {
                witness_id: wid,
                worktree_id: e.worktree_id,
                file_path: e.file_path,
                content_blake3: e.content_blake3,
                start_byte: e.start_byte,
                end_byte: e.end_byte,
                reference_ord: e.reference_ord,
                reason: e.reason,
            });
            let edge = CodeEdge {
                target: e.dst_node_idx,
                witness_id: wid,
                kind: e.kind as u16,
                resolution: e.certainty as u8,
                flags: 0,
            };
            if (e.src_node_idx as usize) < n {
                per_node_out[e.src_node_idx as usize].push((edge, e.src_node_idx));
            }
        }

        // Deterministic sort inside every node's outgoing adjacency slice -> guarantees 0 parity drift!
        let mut outgoing_offsets = Vec::with_capacity(n + 1);
        let mut outgoing_edges = Vec::with_capacity(m);
        let mut edge_sources = Vec::with_capacity(m);
        let mut per_node_in: Vec<Vec<u32>> = vec![Vec::new(); n];

        for (src_idx, mut list) in per_node_out.into_iter().enumerate() {
            outgoing_offsets.push(outgoing_edges.len() as u32);
            list.sort_by(|(a, _), (b, _)| {
                a.kind
                    .cmp(&b.kind)
                    .then_with(|| a.resolution.cmp(&b.resolution))
                    .then_with(|| a.target.cmp(&b.target))
                    .then_with(|| a.witness_id.cmp(&b.witness_id))
            });
            for (ce, s) in list {
                let eid = outgoing_edges.len() as u32;
                if (ce.target as usize) < n {
                    per_node_in[ce.target as usize].push(eid);
                }
                outgoing_edges.push(ce);
                edge_sources.push(s);
            }
            let _ = src_idx;
        }
        outgoing_offsets.push(outgoing_edges.len() as u32);

        let mut incoming_offsets = Vec::with_capacity(n + 1);
        let mut incoming_edge_ids = Vec::with_capacity(m);
        for in_list in per_node_in {
            incoming_offsets.push(incoming_edge_ids.len() as u32);
            incoming_edge_ids.extend_from_slice(&in_list);
        }
        incoming_offsets.push(incoming_edge_ids.len() as u32);

        let mut by_stable_id = HashMap::with_capacity(n);
        let mut by_name: HashMap<String, Vec<u32>> = HashMap::new();
        let mut by_qualified: HashMap<String, Vec<u32>> = HashMap::new();
        for node in &resolved.nodes {
            by_stable_id.insert(node.stable_id.clone(), node.node_idx);
            by_name.entry(node.name.clone()).or_default().push(node.node_idx);
            by_qualified
                .entry(node.qualified_name.clone())
                .or_default()
                .push(node.node_idx);
        }

        // Compute deterministic cryptographic generation seal over sorted nodes + edges + env_digest
        let mut sh = blake3::Hasher::new();
        sh.update(b"fdr06-graph-seal-v1\0");
        sh.update(&env_digest.0);
        for node in &resolved.nodes {
            sh.update(node.stable_id.0.as_bytes());
            sh.update(&[node.kind as u8]);
        }
        sh.update(as_bytes(&outgoing_edges));
        let seal = Digest(*sh.finalize().as_bytes());

        Self {
            generation,
            parent_generation,
            seal,
            env_digest,
            nodes: resolved.nodes.into_boxed_slice(),
            outgoing_offsets: outgoing_offsets.into_boxed_slice(),
            outgoing_edges: outgoing_edges.into_boxed_slice(),
            incoming_offsets: incoming_offsets.into_boxed_slice(),
            incoming_edge_ids: incoming_edge_ids.into_boxed_slice(),
            edge_sources: edge_sources.into_boxed_slice(),
            witnesses: witnesses.into_boxed_slice(),
            by_stable_id,
            by_name,
            by_qualified,
        }
    }

    pub fn verify_seal(&self) -> bool {
        let mut sh = blake3::Hasher::new();
        sh.update(b"fdr06-graph-seal-v1\0");
        sh.update(&self.env_digest.0);
        for node in self.nodes.iter() {
            sh.update(node.stable_id.0.as_bytes());
            sh.update(&[node.kind as u8]);
        }
        sh.update(as_bytes(&self.outgoing_edges));
        Digest(*sh.finalize().as_bytes()) == self.seal
    }

    #[inline]
    pub fn outgoing_slice(&self, node_idx: u32) -> &[CodeEdge] {
        let i = node_idx as usize;
        if i + 1 >= self.outgoing_offsets.len() {
            return &[];
        }
        let s = self.outgoing_offsets[i] as usize;
        let e = self.outgoing_offsets[i + 1] as usize;
        &self.outgoing_edges[s..e]
    }

    #[inline]
    pub fn incoming_ids_slice(&self, node_idx: u32) -> &[u32] {
        let i = node_idx as usize;
        if i + 1 >= self.incoming_offsets.len() {
            return &[];
        }
        let s = self.incoming_offsets[i] as usize;
        let e = self.incoming_offsets[i + 1] as usize;
        &self.incoming_edge_ids[s..e]
    }

    /// Writes a compact 16-byte aligned packed mmap sidecar of this generation (`FDR06GRP`).
    pub fn write_mmap_pack(&self, path: &Path) -> Result<u64, SourceError> {
        if let Some(p) = path.parent() {
            fs::create_dir_all(p).map_err(|e| SourceError::Storage(e.to_string()))?;
        }
        let mut interner = StringInterner::with_capacity(self.nodes.len() * 2);
        let mut cnodes = Vec::with_capacity(self.nodes.len());
        for n in self.nodes.iter() {
            let flags = u16::from(n.is_public) | (u16::from(n.is_test) << 1);
            cnodes.push(CompactNodeBin {
                stable_id_str: interner.intern(&n.stable_id.0),
                name_str: interner.intern(&n.name),
                qualified_name_str: interner.intern(&n.qualified_name),
                file_path_str: interner.intern(&n.file_path),
                worktree_id_str: interner.intern(&n.worktree_id.0),
                repo_name_str: interner.intern(&n.repository_name),
                signature_str: interner.intern(&n.signature),
                start_byte: n.start_byte,
                end_byte: n.end_byte,
                kind: n.kind as u16,
                flags,
            });
        }
        let mut cwits = Vec::with_capacity(self.witnesses.len());
        for w in self.witnesses.iter() {
            cwits.push(EdgeWitnessBin {
                worktree_id_str: interner.intern(&w.worktree_id.0),
                file_path_str: interner.intern(&w.file_path),
                start_byte: w.start_byte,
                end_byte: w.end_byte,
            });
        }

        let mut cursor = align16(size_of::<GraphPackHeader>());
        let nodes_offset = cursor as u64;
        cursor = align16(cursor + cnodes.len() * size_of::<CompactNodeBin>());
        let out_offsets_offset = cursor as u64;
        cursor = align16(cursor + self.outgoing_offsets.len() * size_of::<u32>());
        let out_edges_offset = cursor as u64;
        cursor = align16(cursor + self.outgoing_edges.len() * size_of::<CodeEdge>());
        let in_offsets_offset = cursor as u64;
        cursor = align16(cursor + self.incoming_offsets.len() * size_of::<u32>());
        let in_edge_ids_offset = cursor as u64;
        cursor = align16(cursor + self.incoming_edge_ids.len() * size_of::<u32>());
        let edge_sources_offset = cursor as u64;
        cursor = align16(cursor + self.edge_sources.len() * size_of::<u32>());
        let witnesses_offset = cursor as u64;
        cursor = align16(cursor + cwits.len() * size_of::<EdgeWitnessBin>());
        let string_spans_offset = cursor as u64;
        cursor = align16(cursor + interner.spans.len() * size_of::<StringSpanBin>());
        let string_bytes_offset = cursor as u64;

        let hdr = GraphPackHeader {
            magic: GRAPH_MAGIC,
            format_version: GRAPH_FMT_VERSION,
            _reserved: 0,
            generation_id: self.generation.0,
            seal: self.seal.0,
            env_digest: self.env_digest.0,
            node_count: cnodes.len() as u64,
            edge_count: self.outgoing_edges.len() as u64,
            witness_count: cwits.len() as u64,
            string_span_count: interner.spans.len() as u64,
            string_bytes_len: interner.bytes.len() as u64,
            nodes_offset,
            out_offsets_offset,
            out_edges_offset,
            in_offsets_offset,
            in_edge_ids_offset,
            edge_sources_offset,
            witnesses_offset,
            string_spans_offset,
            string_bytes_offset,
        };

        let tmp = path.with_extension("bin.tmp");
        let mut f = File::create(&tmp).map_err(|e| SourceError::Storage(e.to_string()))?;
        let mut cur = write_padded(&mut f, 0, std::slice::from_ref(&hdr))?;
        cur = write_padded(&mut f, cur, &cnodes)?;
        cur = write_padded(&mut f, cur, &self.outgoing_offsets)?;
        cur = write_padded(&mut f, cur, &self.outgoing_edges)?;
        cur = write_padded(&mut f, cur, &self.incoming_offsets)?;
        cur = write_padded(&mut f, cur, &self.incoming_edge_ids)?;
        cur = write_padded(&mut f, cur, &self.edge_sources)?;
        cur = write_padded(&mut f, cur, &cwits)?;
        cur = write_padded_raw(&mut f, cur, as_bytes(&interner.spans))?;
        let _ = write_padded_raw(&mut f, cur, &interner.bytes)?;
        f.sync_all().map_err(|e| SourceError::Storage(e.to_string()))?;
        drop(f);
        fs::rename(&tmp, path).map_err(|e| SourceError::Storage(e.to_string()))?;
        Ok(fs::metadata(path).map_or(0, |m| m.len()))
    }
}

pub struct MappedGraphPack {
    mmap: Mmap,
    pub header: GraphPackHeader,
}

impl MappedGraphPack {
    pub fn open(path: &Path) -> Result<Self, SourceError> {
        let f = File::open(path).map_err(|e| SourceError::Storage(e.to_string()))?;
        let mmap = unsafe { Mmap::map(&f) }.map_err(|e| SourceError::Storage(e.to_string()))?;
        if mmap.len() < size_of::<GraphPackHeader>() {
            return Err(SourceError::IntegrityFailure("graph pack truncated".into()));
        }
        let header = *unsafe { &*mmap.as_ptr().cast::<GraphPackHeader>() };
        if header.magic != GRAPH_MAGIC || header.format_version != GRAPH_FMT_VERSION {
            return Err(SourceError::IntegrityFailure("invalid graph pack magic".into()));
        }
        Ok(Self { mmap, header })
    }

    pub fn nodes(&self) -> Result<&[CompactNodeBin], SourceError> {
        unsafe { cast_slice(&self.mmap, self.header.nodes_offset, self.header.node_count) }
    }

    pub fn outgoing_offsets(&self) -> Result<&[u32], SourceError> {
        unsafe { cast_slice(&self.mmap, self.header.out_offsets_offset, self.header.node_count + 1) }
    }

    pub fn outgoing_edges(&self) -> Result<&[CodeEdge], SourceError> {
        unsafe { cast_slice(&self.mmap, self.header.out_edges_offset, self.header.edge_count) }
    }

    pub fn incoming_offsets(&self) -> Result<&[u32], SourceError> {
        unsafe { cast_slice(&self.mmap, self.header.in_offsets_offset, self.header.node_count + 1) }
    }

    pub fn incoming_edge_ids(&self) -> Result<&[u32], SourceError> {
        unsafe { cast_slice(&self.mmap, self.header.in_edge_ids_offset, self.header.edge_count) }
    }

    pub fn resolve_str(&self, id: u32) -> Option<&str> {
        let spans: &[StringSpanBin] = unsafe {
            cast_slice(&self.mmap, self.header.string_spans_offset, self.header.string_span_count).ok()?
        };
        let sp = spans.get(id as usize)?;
        let base = self.header.string_bytes_offset as usize;
        let s = base + sp.offset as usize;
        let e = s + sp.len as usize;
        std::str::from_utf8(self.mmap.get(s..e)?).ok()
    }
}

#[inline]
fn align16(n: usize) -> usize {
    (n + 15) & !15
}

fn as_bytes<T: Copy>(slice: &[T]) -> &[u8] {
    unsafe { std::slice::from_raw_parts(slice.as_ptr().cast::<u8>(), std::mem::size_of_val(slice)) }
}

fn write_padded<T: Copy>(f: &mut File, cursor: usize, slice: &[T]) -> Result<usize, SourceError> {
    write_padded_raw(f, cursor, as_bytes(slice))
}

fn write_padded_raw(f: &mut File, cursor: usize, data: &[u8]) -> Result<usize, SourceError> {
    f.write_all(data)
        .map_err(|e| SourceError::Storage(e.to_string()))?;
    let end = cursor + data.len();
    let aligned = align16(end);
    if aligned > end {
        f.write_all(&vec![0u8; aligned - end])
            .map_err(|e| SourceError::Storage(e.to_string()))?;
    }
    Ok(aligned)
}

unsafe fn cast_slice<T: Copy>(bytes: &[u8], offset: u64, count: u64) -> Result<&[T], SourceError> {
    let start = offset as usize;
    let blen = (count as usize)
        .checked_mul(size_of::<T>())
        .ok_or_else(|| SourceError::IntegrityFailure("slice overflow".into()))?;
    let end = start
        .checked_add(blen)
        .ok_or_else(|| SourceError::IntegrityFailure("slice end overflow".into()))?;
    let sub = bytes
        .get(start..end)
        .ok_or_else(|| SourceError::IntegrityFailure("graph pack truncated".into()))?;
    if !sub.is_empty() && !(sub.as_ptr() as usize).is_multiple_of(align_of::<T>()) {
        return Err(SourceError::IntegrityFailure("graph pack misaligned".into()));
    }
    Ok(unsafe { std::slice::from_raw_parts(sub.as_ptr().cast::<T>(), count as usize) })
}

pub fn certainty_permitted(c: EdgeCertainty, include_candidates: bool) -> bool {
    match c {
        EdgeCertainty::StructurallyResolved
        | EdgeCertainty::CompilerResolved
        | EdgeCertainty::RuntimeObserved
        | EdgeCertainty::SyntaxObserved => true,
        EdgeCertainty::Candidate | EdgeCertainty::AgentProposed | EdgeCertainty::Unresolved => {
            include_candidates
        }
    }
}

pub fn kind_matches(edge_kind_u16: u16, filter: &[CodeEdgeKind]) -> bool {
    if filter.is_empty() {
        return true;
    }
    CodeEdgeKind::from_u16(edge_kind_u16).is_some_and(|k| filter.contains(&k))
}
