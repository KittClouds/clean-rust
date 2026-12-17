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

import sy "../../syve/src"
import sw "../../syve-weave/src"
import sub "../../pharos-substrate/src"
import ing "../../pharos-ingest/src"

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
}

Bridge_Hit :: struct {
	source_id: sub.Source_Id,
	rev_id:    sub.Rev_Id,
	handle:    sub.Text_Handle,
	score:     f32,
	status:    Bridge_Status,
}

Bridge_Workspace :: struct {
	ws:      sw.Weave_Workspace,
	scored:  [dynamic]sy.Scored_Hit,
	hits:    [dynamic]Bridge_Hit,
	max_k:   int,
}

// Build the immutable index for one published cohort. Sources with no current revision, a withdrawn current
// revision, or no ACL entry are excluded (fail closed). Returns the index; the caller owns it.
bridge_build :: proc(st: ^sub.Source_Table, acls: []Bridge_Source, cohort_id: u64) -> Bridge_Index {
	docs := make([dynamic]Bridge_Doc, 0, len(acls))
	inputs := make([dynamic]sw.Weave_Doc_Input, 0, len(acls))
	defer delete(inputs)

	for entry in acls {
		if entry.source_id == 0 || int(entry.source_id) >= len(st.current_by_src) do continue
		rev_id := st.current_by_src[entry.source_id]
		if rev_id == 0 || int(rev_id) >= len(st.revisions) do continue
		rev := st.revisions[rev_id]
		if !rev.is_current || rev.is_withdrawn do continue

		ext := u32(len(docs))
		start := rev.data_off
		end := start + u64(rev.byte_len)
		text := string(st.blob_arena[start:end])

		var_fields: [sy.MAX_FIELDS]string
		var_fields[sy.MAX_FIELDS - 1] = text // body; title and heading fields are empty in v0.1

		append(&docs, Bridge_Doc{source_id = entry.source_id, rev_id = rev_id, acl_mask = entry.acl_mask, byte_len = rev.byte_len})
		append(&inputs, sw.Weave_Doc_Input{ext_doc_id = ext, acl_mask = entry.acl_mask, fields = var_fields})
	}

	// syve-weave copies tokens during the build; `inputs` borrows the arena only for this call.
	weave := sw.weave_build_index(inputs[:], BRIDGE_WEIGHTS, BRIDGE_SCORER)
	return Bridge_Index{cohort_id = cohort_id, weave = weave, docs = docs[:]}
}

bridge_index_destroy :: proc(b: ^Bridge_Index) {
	sw.weave_index_destroy(&b.weave)
	delete(b.docs)
	b^ = {}
}

// Workspace is sized once (max_k and the number of indexed documents). Warm queries reuse it.
bridge_workspace_init :: proc(num_docs: int, max_k: int) -> Bridge_Workspace {
	bws := Bridge_Workspace{max_k = max_k}
	bws.ws = sw.weave_workspace_init(u32(max(1, num_docs)), max_k, true)
	bws.scored = make([dynamic]sy.Scored_Hit, 0, max_k)
	bws.hits = make([dynamic]Bridge_Hit, 0, max_k)
	return bws
}

bridge_workspace_destroy :: proc(bws: ^Bridge_Workspace) {
	sw.weave_workspace_destroy(&bws.ws)
	delete(bws.scored)
	delete(bws.hits)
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
