package syve_bridge

// EXPERIMENTAL two-level Bentley-Saxe delta tier (v0.3). Default off; nothing else in the bridge uses it.
//
// a002 measured full-cohort rebuild crossing interactive latency (50 ms at about 420 documents), so the
// milestone condition for a delta tier is met. Design:
//   * base:  the full index (built or warm-opened from SYVF01).
//   * delta: an index over every source edited since the base, rebuilt from scratch on each edit batch, with the
//            same graph-node ACL cross-check as a full build.
//   * Base copies of edited sources are tombstoned explicitly (not via revision staleness), so an ACL-only change
//     can never leave the old ACL serving from the base.
//   * When the delta exceeds merge_ratio of the base, or the permission epoch changes, the tier merges: full rebuild.
//
// KNOWN LIMIT (measured, not hidden): base and delta are separate collections, so delta scores use the delta's own
// term statistics and are not on the same scale as base scores. Merged rankings can differ from a full rebuild.
// The a003 bench reports the drift; do not treat tiered results as equal to a full rebuild.

import sub "../../pharos-substrate/src"
import ing "../../pharos-ingest/src"

Tiered_Index :: struct {
	base:             Bridge_Index,
	delta:            Bridge_Index,
	delta_src:        map[sub.Source_Id]bool,
	delta_acls:       [dynamic]Bridge_Source,
	base_ws:          Bridge_Workspace,
	delta_ws:         Bridge_Workspace,
	merged:           [dynamic]Bridge_Hit,
	max_k:            int,
	merge_ratio:      f64,
	permission_epoch: u64,
	delta_rebuilds:   u32,
	full_merges:      u32,
}

Tiered_Edit_Result :: enum u8 {
	Delta_Rebuilt,
	Full_Merge,
	Build_Failed, // Acl_Graph_Mismatch: the tier keeps serving nothing new and the caller must not serve stale data
}

// Take ownership of a built or opened base index. The tier is heap-allocated (it holds two ~83 KB workspaces;
// returning it by value overflowed a test thread's stack in an -o:speed build).
tiered_init :: proc(base: Bridge_Index, max_k: int, merge_ratio: f64, permission_epoch: u64) -> ^Tiered_Index {
	ti := new(Tiered_Index)
	ti.base = base
	ti.delta_src = make(map[sub.Source_Id]bool)
	ti.delta_acls = make([dynamic]Bridge_Source)
	ti.merged = make([dynamic]Bridge_Hit, 0, max_k)
	ti.max_k = max_k
	ti.merge_ratio = merge_ratio
	ti.permission_epoch = permission_epoch
	ti.base_ws = bridge_workspace_init(len(ti.base.docs), max_k + tiered_cap(ti))
	ti.delta_ws = bridge_workspace_init(1, max_k)
	return ti
}

tiered_destroy :: proc(ti: ^Tiered_Index) {
	if ti == nil do return
	bridge_index_destroy(&ti.base)
	bridge_index_destroy(&ti.delta)
	delete(ti.delta_src)
	delete(ti.delta_acls)
	bridge_workspace_destroy(&ti.base_ws)
	bridge_workspace_destroy(&ti.delta_ws)
	delete(ti.merged)
	free(ti)
}

// Largest delta (in sources) before a full merge.
@(private = "file")
tiered_cap :: proc(ti: ^Tiered_Index) -> int {
	return max(1, int(ti.merge_ratio * f64(len(ti.base.docs))))
}

// Apply one edit batch. `all_acls` is the caller's full ACL list for the new cohort; `changed` lists the sources
// whose revision or ACL changed (including withdrawn ones).
tiered_apply_edits :: proc(
	ti:       ^Tiered_Index,
	st:       ^sub.Source_Table,
	all_acls: []Bridge_Source,
	changed:  []sub.Source_Id,
	view:     ^ing.Reader_Cohort_View,
	opts:     Bridge_Build_Options,
) -> (Tiered_Edit_Result, Bridge_Build_Stats) {
	cohort_id := view.meta.cohort_id if view != nil else 0
	epoch := view.meta.permission_epoch if view != nil else ti.permission_epoch

	for sid in changed do ti.delta_src[sid] = true

	if len(ti.delta_src) > tiered_cap(ti) || epoch != ti.permission_epoch {
		nb, stats, err := bridge_build_checked(st, all_acls, cohort_id, opts)
		if err != .None do return .Build_Failed, stats
		bridge_index_destroy(&ti.base)
		bridge_index_destroy(&ti.delta)
		ti.base = nb
		clear(&ti.delta_src)
		clear(&ti.delta_acls)
		bridge_workspace_destroy(&ti.base_ws)
		ti.base_ws = bridge_workspace_init(len(ti.base.docs), ti.max_k + tiered_cap(ti))
		ti.permission_epoch = epoch
		ti.full_merges += 1
		return .Full_Merge, stats
	}

	clear(&ti.delta_acls)
	for a in all_acls do if ti.delta_src[a.source_id] do append(&ti.delta_acls, a)
	nd, stats, err := bridge_build_checked(st, ti.delta_acls[:], cohort_id, opts)
	if err != .None do return .Build_Failed, stats
	bridge_index_destroy(&ti.delta)
	ti.delta = nd
	bridge_workspace_destroy(&ti.delta_ws)
	ti.delta_ws = bridge_workspace_init(len(ti.delta.docs), ti.max_k)
	ti.base.cohort_id = cohort_id
	ti.delta_rebuilds += 1
	return .Delta_Rebuilt, stats
}

// Query base (with tombstones) and delta, merge by score. Ties keep base order before delta, then lower source id.
tiered_query :: proc(
	ti:        ^Tiered_Index,
	st:        ^sub.Source_Table,
	view:      ^ing.Reader_Cohort_View,
	query:     string,
	principal: u64,
	k:         int,
	policy:    sub.Read_Policy,
) -> []Bridge_Hit {
	clear(&ti.merged)
	if k <= 0 || k > ti.max_k do return ti.merged[:]
	kb := min(k + len(ti.delta_src), ti.base_ws.max_k)
	base_hits := bridge_query(&ti.base, &ti.base_ws, st, view, query, principal, kb, policy)
	if len(base_hits) == 1 && base_hits[0].status == .Cohort_Mismatch {
		append(&ti.merged, base_hits[0])
		return ti.merged[:]
	}
	delta_hits: []Bridge_Hit
	if ti.delta.built && len(ti.delta.docs) > 0 {
		ti.delta.cohort_id = ti.base.cohort_id
		delta_hits = bridge_query(&ti.delta, &ti.delta_ws, st, view, query, principal, k, policy)
	}

	bi, di := 0, 0
	for len(ti.merged) < k {
		for bi < len(base_hits) && ti.delta_src[base_hits[bi].source_id] do bi += 1
		has_b, has_d := bi < len(base_hits), di < len(delta_hits)
		if !has_b && !has_d do break
		take_base := has_b && (!has_d || base_hits[bi].score >= delta_hits[di].score)
		if take_base {
			append(&ti.merged, base_hits[bi])
			bi += 1
		} else {
			append(&ti.merged, delta_hits[di])
			di += 1
		}
	}
	return ti.merged[:]
}
