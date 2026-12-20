package syve_bridge

// syve-bridge v0.1: wires the frozen syve-weave Ring 2 lexical core to the Pharos source table and cohort
// publication, additively. Read-only over syve, syve-weave, pharos-substrate and pharos-ingest.
//
// Contract (see README.md):
//   * Full cohort rebuild: bridge_build indexes one published cohort; no incremental posting updates.
//   * Documents are the current, non-withdrawn revisions of each source. Tokenisation is done entirely inside
//     syve-weave (weave_build_index); the bridge only passes field strings through.
//   * Pre-retrieval ACL: the principal mask is passed straight into weave_search_text as query_acl_mask, so
//     syve's per-posting gate `(acl_mask & principal) != 0` runs before any candidate is scored.
//   * Output is snippet-free: each hit is a Text_Handle {rev_id, 0, byte_len}. Text never leaves the bridge.
//   * Read_Policy is enforced against the live source table at query time (stale and withdrawn revisions).

import "core:mem"
import sy "../../syve/src"
import sw "../../syve-weave/src"
import sub "../../pharos-substrate/src"
import ing "../../pharos-ingest/src"
import grp "../../pharos-graph/src"

// Frozen Ring 2 default profile (R2_E_ZFBXQ_RIDF) and field weights, as in syve-resolve a022 and the Ring 2 bench.
BRIDGE_SCORER     :: sy.Scorer_Kind.ZF_BXQ_Plus
BRIDGE_COVERAGE   :: sw.COV_RIDF_LIN
BRIDGE_MODE       :: sw.Weave_Mode.Group_Adaptive
BRIDGE_WEIGHTS    :: [sy.MAX_FIELDS]f32{4.0, 2.0, 1.5, 1.0}

Bridge_Status :: enum u8 {
	Ok              = 0,
	Stale           = 1, // a newer revision of this source is current; returned only under Allow_Historical
	Withdrawn       = 2, // revision withdrawn; never returned
	Cohort_Mismatch = 3, // reader cohort is not the cohort this index was built from; fail closed
}

// Caller-supplied ACL for one source. The bridge does not infer ACLs; they must come from the same
// Source_Mutation list that produced the source revisions.
Bridge_Source :: struct {
	source_id: sub.Source_Id,
	acl_mask:  u64,
}

Bridge_Doc :: struct {
	source_id: sub.Source_Id,
	rev_id:    sub.Rev_Id,
	acl_mask:  u64,
	byte_len:  u32,
}

Bridge_Index :: struct {
	cohort_id: u64,
	weave:     sw.Weave_Index,
	docs:      []Bridge_Doc, // indexed by ext_doc_id (dense, 0-based)
	built:     bool,         // true only when weave/docs own resources (a failed checked build owns none)
	file_buf:  []u8,         // SYVF01-backed index: arrays are slices of this 64-byte-aligned buffer
}

// v0.2: graph-node ACL cross-check.
//
// Seam (read from pharos-ingest / pharos-graph): a source revision is projected into the cohort graph under
// its partition id. Graph_Node.owner_part is that partition id, and every projected node of the partition
// (root and exports) carries the partition acl_mask. The graph does not store source_id, so the mapping
// Source_Id -> part_id must be supplied by the caller (it lives in Ingest_Coordinator.part_states, not in the
// reader view). Entity nodes owned by REGISTRY_PART_ID belong to no source and are not used for any document.
Acl_Verify_Mode :: enum u8 {
	Subset,       // reject if caller_mask grants any bit the graph mask does not (caller & ~graph) != 0
	Strict_Equal, // reject if caller_mask != graph_mask
}

Ungraphed_Policy :: enum u8 {
	Allow_Caller_Acl,  // admit documents with no live graph node, using the caller ACL (counted in ungraphed_docs)
	Deny_Fail_Closed,  // exclude documents with no live graph node (counted in rejected_ungraphed_docs)
}

Bridge_Build_Error :: enum u8 {
	None,
	Acl_Graph_Mismatch, // any mismatch fails the whole build closed: no index is produced
}

Source_Partition :: struct {
	source_id: sub.Source_Id,
	part_id:   u32,
}

Bridge_Build_Options :: struct {
	graph:      ^grp.Pharos_Graph, // nil = v0.1 behaviour, no cross-check
	partitions: []Source_Partition,
	verify:     Acl_Verify_Mode,
	ungraphed:  Ungraphed_Policy,
}

Bridge_Build_Stats :: struct {
	verified_graph_docs:          u32, // docs with >= 1 live graph node whose mask was checked
	ungraphed_docs:               u32, // docs with no live graph node
	rejected_ungraphed_docs:      u32, // ungraphed and excluded by Deny_Fail_Closed
	rejected_acl_mismatches:      u32,
	intra_doc_mask_heterogeneous: u32, // verified docs whose graph nodes disagree on acl_mask (intersection used)
	first_mismatch_source:        sub.Source_Id,
}

Bridge_Hit :: struct {
	source_id: sub.Source_Id,
	rev_id:    sub.Rev_Id,
	handle:    sub.Text_Handle,
	score:     f32,
	status:    Bridge_Status,
	// v0.3 span refinement (bridge_query_spans); bridge_query leaves span = handle, span_kind = .Document.
	span:        sub.Text_Handle,
	span_kind:   Span_Kind,
	span_groups: u16,
}

Bridge_Workspace :: struct {
	ws:      sw.Weave_Workspace,
	scored:  [dynamic]sy.Scored_Hit,
	hits:    [dynamic]Bridge_Hit,
	max_k:   int,
	// v0.3 span refinement scratch (reused across queries)
	plan:     sw.Query_Plan,
	span_sub: sub.Structural_Substrate,
	span_sc:  sub.Substrate_Scratch,
}

// Graph-derived document mask: per partition, the intersection of acl_mask over its live nodes.
Graph_Part_Mask :: struct {
	mask:   u64,
	count:  u32,
	hetero: bool,
}

graph_part_masks :: proc(g: ^grp.Pharos_Graph, out: ^map[u32]Graph_Part_Mask) {
	for i in 0 ..< len(g.nodes) {
		if grp.node_is_dead(g, u32(i)) do continue
		n := g.nodes[i]
		if n.owner_part == ing.REGISTRY_PART_ID do continue
		m, ok := out[n.owner_part]
		if !ok {
			out[n.owner_part] = Graph_Part_Mask{mask = n.acl_mask, count = 1}
			continue
		}
		if m.mask != n.acl_mask do m.hetero = true
		m.mask &= n.acl_mask
		m.count += 1
		out[n.owner_part] = m
	}
}

// Build the immutable index for one published cohort (v0.1 path, no graph cross-check).
bridge_build :: proc(st: ^sub.Source_Table, acls: []Bridge_Source, cohort_id: u64) -> Bridge_Index {
	idx, _, _ := bridge_build_checked(st, acls, cohort_id, Bridge_Build_Options{})
	return idx
}

// Build with the graph-node ACL cross-check (v0.2). Returns an index only when no mismatch was found.
// On Acl_Graph_Mismatch the index is empty (built = false) and must not be destroyed by the caller.
bridge_build_checked :: proc(st: ^sub.Source_Table, acls: []Bridge_Source, cohort_id: u64, opts: Bridge_Build_Options) -> (Bridge_Index, Bridge_Build_Stats, Bridge_Build_Error) {
	stats: Bridge_Build_Stats
	part_of := make(map[sub.Source_Id]u32, len(opts.partitions))
	defer delete(part_of)
	for sp in opts.partitions do part_of[sp.source_id] = sp.part_id
	part_masks: map[u32]Graph_Part_Mask
	defer delete(part_masks)
	if opts.graph != nil do graph_part_masks(opts.graph, &part_masks)

	docs := make([dynamic]Bridge_Doc, 0, len(acls))
	inputs := make([dynamic]sw.Weave_Doc_Input, 0, len(acls))
	defer delete(inputs)

	for entry in acls {
		if entry.source_id == 0 || int(entry.source_id) >= len(st.current_by_src) do continue
		rev_id := st.current_by_src[entry.source_id]
		if rev_id == 0 || int(rev_id) >= len(st.revisions) do continue
		rev := st.revisions[rev_id]
		if !rev.is_current || rev.is_withdrawn do continue

		if opts.graph != nil {
			gm, has_graph := graph_mask_for_source(entry.source_id, part_of, part_masks)
			if !has_graph {
				stats.ungraphed_docs += 1
				if opts.ungraphed == .Deny_Fail_Closed {
					stats.rejected_ungraphed_docs += 1
					continue
				}
			} else {
				stats.verified_graph_docs += 1
				pm := part_masks[part_of[entry.source_id]]
				if pm.hetero do stats.intra_doc_mask_heterogeneous += 1
				mismatch := entry.acl_mask & ~gm != 0 if opts.verify == .Subset else entry.acl_mask != gm
				if mismatch {
					if stats.rejected_acl_mismatches == 0 do stats.first_mismatch_source = entry.source_id
					stats.rejected_acl_mismatches += 1
					continue
				}
			}
		}

		ext := u32(len(docs))
		start := rev.data_off
		end := start + u64(rev.byte_len)
		text := string(st.blob_arena[start:end])

		var_fields: [sy.MAX_FIELDS]string
		var_fields[sy.MAX_FIELDS - 1] = text // body; title and heading fields are empty in v0.1

		append(&docs, Bridge_Doc{source_id = entry.source_id, rev_id = rev_id, acl_mask = entry.acl_mask, byte_len = rev.byte_len})
		append(&inputs, sw.Weave_Doc_Input{ext_doc_id = ext, acl_mask = entry.acl_mask, fields = var_fields})
	}

	if stats.rejected_acl_mismatches > 0 {
		delete(docs)
		return Bridge_Index{}, stats, .Acl_Graph_Mismatch
	}

	// syve-weave copies tokens during the build; `inputs` borrows the arena only for this call.
	weave := sw.weave_build_index(inputs[:], BRIDGE_WEIGHTS, BRIDGE_SCORER)
	return Bridge_Index{cohort_id = cohort_id, weave = weave, docs = docs[:], built = true}, stats, .None
}

// Mask of the partition that projects this source. ok = false when the source has no partition or the
// partition has no live graph node (ungraphed).
graph_mask_for_source :: proc(source_id: sub.Source_Id, part_of: map[sub.Source_Id]u32, part_masks: map[u32]Graph_Part_Mask) -> (mask: u64, ok: bool) {
	pid, has_part := part_of[source_id]
	if !has_part do return 0, false
	pm, has_mask := part_masks[pid]
	if !has_mask || pm.count == 0 do return 0, false
	return pm.mask, true
}

bridge_index_destroy :: proc(b: ^Bridge_Index) {
	if b == nil do return
	if b.built {
		if b.file_buf != nil {
			// Arrays live in file_buf; only the rebuilt map (and the empty build-time maps) are separate allocations.
			delete(b.weave.ns_term_map)
			delete(b.weave.core.ext_to_int)
			delete(b.weave.core.term_hash_map)
			mem.free_bytes(b.file_buf)
		} else {
			sw.weave_index_destroy(&b.weave)
			delete(b.docs)
		}
	}
	b^ = {}
}

// Workspace is sized once (max_k and the number of indexed documents). Warm queries reuse it.
bridge_workspace_init :: proc(num_docs: int, max_k: int) -> Bridge_Workspace {
	bws := Bridge_Workspace{max_k = max_k}
	bws.ws = sw.weave_workspace_init(u32(max(1, num_docs)), max_k, true)
	bws.scored = make([dynamic]sy.Scored_Hit, 0, max_k)
	bws.hits = make([dynamic]Bridge_Hit, 0, max_k)
	bws.span_sub = sub.structural_substrate_init()
	bws.span_sc = sub.substrate_scratch_init()
	return bws
}

bridge_workspace_destroy :: proc(bws: ^Bridge_Workspace) {
	sw.weave_workspace_destroy(&bws.ws)
	delete(bws.scored)
	delete(bws.hits)
	sub.structural_substrate_destroy(&bws.span_sub)
	sub.substrate_scratch_destroy(&bws.span_sc)
	bws^ = {}
}

// Query one cohort's index. `view` is the reader cohort the caller acquired (ing.acquire_reader_cohort); the
// index must match its cohort id, otherwise the query fails closed with Cohort_Mismatch and returns no hits.
// `principal` is the caller's ACL mask; zero admits nothing. `k` caps the result; stale and withdrawn revisions
// removed by policy can make fewer hits come back.
bridge_query :: proc(
	b:         ^Bridge_Index,
	bws:       ^Bridge_Workspace,
	st:        ^sub.Source_Table,
	view:      ^ing.Reader_Cohort_View,
	query:     string,
	principal: u64,
	k:         int,
	policy:    sub.Read_Policy,
) -> []Bridge_Hit {
	clear(&bws.hits)
	if b == nil || bws == nil || st == nil || k <= 0 || k > bws.max_k do return bws.hits[:]
	if view != nil && view.meta.cohort_id != b.cohort_id {
		append(&bws.hits, Bridge_Hit{status = .Cohort_Mismatch})
		return bws.hits[:]
	}

	// Pre-retrieval ACL: passed into syve-weave, which filters postings before any scoring.
	_, _ = sw.weave_search_text(&b.weave, &bws.ws, query, principal, k, BRIDGE_SCORER, BRIDGE_COVERAGE, BRIDGE_MODE, &bws.scored)

	for hit in bws.scored {
		doc := b.docs[hit.doc_id]
		status := resolve_status(st, doc)
		if status == .Withdrawn do continue
		if status == .Stale && policy == .Require_Current do continue
		append(&bws.hits, Bridge_Hit{
			source_id = doc.source_id,
			rev_id    = doc.rev_id,
			handle    = sub.Text_Handle{rev_id = doc.rev_id, start_byte = 0, end_byte = doc.byte_len},
			score     = hit.score,
			status    = status,
			span      = sub.Text_Handle{rev_id = doc.rev_id, start_byte = 0, end_byte = doc.byte_len},
		})
	}
	return bws.hits[:]
}

// Live check of an indexed revision against the source table.
resolve_status :: proc(st: ^sub.Source_Table, doc: Bridge_Doc) -> Bridge_Status {
	if int(doc.rev_id) >= len(st.revisions) do return .Withdrawn
	rev := st.revisions[doc.rev_id]
	if rev.is_withdrawn do return .Withdrawn
	if int(doc.source_id) >= len(st.current_by_src) do return .Stale
	if st.current_by_src[doc.source_id] != doc.rev_id do return .Stale
	return .Ok
}
