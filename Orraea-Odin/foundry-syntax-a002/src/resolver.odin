package foundry_syntax_a002

import "base:runtime"
import "core:slice"
import "core:strings"
import fc "../../foundry-catalog-a002/src"
import pg "../../pharos-graph/src"
import ps "../../pharos-substrate/src"

// Links calls to definitions. Only names are known here, not types, so a call is linked when exactly one
// definition is in scope, nearest scope first, and is left out otherwise:
//   Odin   `f(`    the same folder (a package).            Structurally_Resolved
//          `x.f(`  the only `f` in another folder.         Syntax_Observed
//   Rust, Python   the same file, then the same folder.    Structurally_Resolved
//                  then the only one in the worktree.      Syntax_Observed
// The first version linked a call to every definition with that name and called all of them resolved.

syntax_resolver_init :: proc(allocator := context.allocator) -> ^Syntax_Resolver {
	sr := new(Syntax_Resolver, allocator)
	sr^ = Syntax_Resolver{
		allocator       = allocator,
		snapshots       = make(map[fc.File_Id]Syntax_File_Snapshot, 64, allocator),
		sym_by_name     = make(map[string][dynamic]Symbol_Ref, 256, allocator),
		callers_by_name = make(map[string][dynamic]fc.File_Id, 256, allocator),
		dirty           = make(map[fc.File_Id]struct{}, 16, allocator),
	}
	return sr
}

syntax_resolver_destroy :: proc(sr: ^Syntax_Resolver) {
	if sr == nil do return
	alloc := sr.allocator
	for _, &snap in sr.snapshots do syntax_snapshot_destroy(&snap, alloc)
	delete(sr.snapshots)
	for k, arr in sr.sym_by_name {
		delete(k, alloc)
		delete(arr)
	}
	delete(sr.sym_by_name)
	for k, arr in sr.callers_by_name {
		delete(k, alloc)
		delete(arr)
	}
	delete(sr.callers_by_name)
	delete(sr.dirty)
	free(sr, alloc)
}

@(private)
index_add :: proc(m: ^map[string][dynamic]$T, name: string, v: T, alloc := context.allocator) {
	if arr, ok := &m[name]; ok {
		append(arr, v)
		return
	}
	arr := make([dynamic]T, 0, 1, alloc)
	append(&arr, v)
	m[strings.clone(name, alloc)] = arr
}

@(private)
index_drop_if_empty :: proc(m: ^map[string][dynamic]$T, name: string, alloc := context.allocator) {
	arr, ok := m[name]
	if !ok || len(arr) > 0 do return
	k, _ := delete_key(m, name)
	delete(arr)
	delete(k, alloc)
}

// The files that call `name` may link differently now. Once a name is defined in four folders of a worktree, one
// definition more or less changes nothing for a caller in another folder: it had several to choose from anyway.
@(private)
mark_callers :: proc(sr: ^Syntax_Resolver, name: string, dir: u64, wt: fc.Worktree_Id) {
	if sr.all_dirty do return
	callers, ok := sr.callers_by_name[name]
	if !ok do return
	dirs: [4]u64
	n := 0
	for r in sr.sym_by_name[name] {
		if r.wt != wt || slice.contains(dirs[:n], r.dir) do continue
		dirs[n] = r.dir
		n += 1
		if n == len(dirs) do break
	}
	for f in callers {
		if n == len(dirs) && sr.snapshots[f].dir != dir do continue
		sr.dirty[f] = {}
	}
}

@(private)
unregister :: proc(sr: ^Syntax_Resolver, snap: ^Syntax_File_Snapshot, symbols, calls: bool) {
	if symbols do for s in snap.symbols {
		mark_callers(sr, s.name, snap.dir, snap.worktree_id)
		if arr, ok := &sr.sym_by_name[s.name]; ok {
			for r, i in arr do if r.id == s.stable_id {
				unordered_remove(arr, i)
				break
			}
			index_drop_if_empty(&sr.sym_by_name, s.name, sr.allocator)
		}
	}
	if calls do for c in snap.callees {
		if arr, ok := &sr.callers_by_name[c.name]; ok {
			for f, i in arr do if f == snap.file_id {
				unordered_remove(arr, i)
				break
			}
			index_drop_if_empty(&sr.callers_by_name, c.name, sr.allocator)
		}
	}
}

// Takes ownership of `new_snap`. The graph is brought up to date by `syntax_resolver_relink`.
syntax_resolver_upsert :: proc(sr: ^Syntax_Resolver, new_snap: Syntax_File_Snapshot) -> (lanes: Dirty_Lanes) {
	ns := new_snap
	old, has_old := &sr.snapshots[ns.file_id]
	lanes = syntax_diff(old if has_old else nil, &ns)
	if has_old {
		unregister(sr, old, lanes.dirty_symbols, lanes.dirty_calls)
		ns.bindings = old.bindings
		syntax_snapshot_destroy(old, sr.allocator)
	}
	sr.snapshots[ns.file_id] = ns
	if lanes.dirty_symbols do for s in ns.symbols {
		index_add(&sr.sym_by_name, s.name, Symbol_Ref{s.stable_id, ns.dir, ns.file_id, ns.worktree_id}, sr.allocator)
		mark_callers(sr, s.name, ns.dir, ns.worktree_id)
	}
	if lanes.dirty_calls do for c in ns.callees do index_add(&sr.callers_by_name, c.name, ns.file_id, sr.allocator)
	sr.dirty[ns.file_id] = {} // always: any edit moves the positions kept as evidence
	return
}

syntax_resolver_remove :: proc(sr: ^Syntax_Resolver, graph: ^pg.Pharos_Graph, fid: fc.File_Id) -> bool {
	snap, ok := &sr.snapshots[fid]
	if !ok do return false
	unregister(sr, snap, true, true)
	sr.live_bindings -= snap.bindings
	syntax_snapshot_destroy(snap, sr.allocator)
	delete_key(&sr.snapshots, fid)
	delete_key(&sr.dirty, fid)
	if graph != nil {
		runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
		pg.pharos_replace_partition(graph, u32(fid), nil, nil, nil)
	}
	return true
}

// The definition a call means, if only one can be meant.
syntax_resolve_call :: proc(sr: ^Syntax_Resolver, snap: ^Syntax_File_Snapshot, c: Callee) -> (id: u64, certainty: pg.Edge_Certainty, ok: bool) {
	in_file, in_dir, outside, in_tree: int
	file_id, dir_id, out_id, tree_id: u64
	for r in sr.sym_by_name[c.name] {
		if r.wt != snap.worktree_id do continue
		in_tree += 1
		tree_id = r.id
		if r.file == snap.file_id do in_file, file_id = in_file + 1, r.id
		if r.dir == snap.dir do in_dir, dir_id = in_dir + 1, r.id
		else do outside, out_id = outside + 1, r.id
	}
	if snap.lang == .Odin {
		if c.dotted do return out_id, .Syntax_Observed, outside == 1
		if in_file == 1 do return file_id, .Structurally_Resolved, true
		return dir_id, .Structurally_Resolved, in_dir == 1
	}
	if in_file > 0 do return file_id, .Structurally_Resolved, in_file == 1
	if in_dir > 0 do return dir_id, .Structurally_Resolved, in_dir == 1
	return tree_id, .Syntax_Observed, in_tree == 1
}

@(private)
patch_file :: proc(sr: ^Syntax_Resolver, graph: ^pg.Pharos_Graph, snap: ^Syntax_File_Snapshot) {
	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
	ta := context.temp_allocator
	fid := snap.file_id
	nodes := make([]pg.Partition_Input_Node, len(snap.symbols), ta)
	binds := make([dynamic]pg.Partition_Input_Binding, 0, len(snap.symbols) + len(snap.calls), ta)
	own := make([]u32, len(snap.symbols), ta)
	for s, i in snap.symbols {
		own[i] = u32(i)
		append(&binds, pg.Partition_Input_Binding{
			binding_id = s.stable_id,
			handle     = ps.Text_Handle{rev_id = ps.Rev_Id(fid), start_byte = s.span_start, end_byte = s.span_end},
			reason     = "symbol_definition",
			confidence = 1.0,
			role       = .Definition,
		})
		nodes[i] = pg.Partition_Input_Node{
			stable_id   = s.stable_id,
			acl_mask    = snap.acl_mask,
			name        = s.name,
			qualified   = s.qualified_name,
			source_path = snap.rel_path,
			kind        = u16(s.kind),
			domain      = .Code_Symbol,
			flags       = pg.NODE_FLAG_ACCEPTED,
			ev_indices  = own[i:i + 1],
		}
	}

	Target :: struct {id: u64, certainty: pg.Edge_Certainty, ok: bool}
	targets := make([]Target, len(snap.callees), ta)
	for c, i in snap.callees do targets[i].id, targets[i].certainty, targets[i].ok = syntax_resolve_call(sr, snap, c)

	// one edge from a caller to a definition, with every call site as its evidence
	Site :: struct {caller: i32, callee, call: u32}
	sites := make([dynamic]Site, 0, len(snap.calls), ta)
	for c, i in snap.calls do if c.caller >= 0 && targets[c.callee].ok do append(&sites, Site{c.caller, c.callee, u32(i)})
	slice.sort_by(sites[:], proc(a, b: Site) -> bool {
		if a.caller != b.caller do return a.caller < b.caller
		if a.callee != b.callee do return a.callee < b.callee
		return a.call < b.call
	})
	edges := make([dynamic]pg.Partition_Input_Edge, 0, len(sites), ta)
	ev := make([]u32, len(sites), ta)
	for i := 0; i < len(sites); {
		s := sites[i]
		src, tgt := snap.symbols[s.caller].stable_id, targets[s.callee]
		j := i
		for ; j < len(sites) && sites[j].caller == s.caller && sites[j].callee == s.callee; j += 1 {
			c := snap.calls[sites[j].call]
			ev[j] = u32(len(binds))
			append(&binds, pg.Partition_Input_Binding{
				binding_id = src ~ tgt.id,
				handle     = ps.Text_Handle{rev_id = ps.Rev_Id(fid), start_byte = c.span_start, end_byte = c.span_end},
				reason     = "call_site",
				confidence = 1.0,
				role       = .Call_Site,
			})
		}
		append(&edges, pg.Partition_Input_Edge{
			src_stable_id = src,
			dst_stable_id = tgt.id,
			acl_mask      = snap.acl_mask,
			kind          = 1, // CALLS
			certainty     = tgt.certainty,
			flags         = pg.EDGE_FLAG_ACCEPTED,
			ev_indices    = ev[i:j],
		})
		i = j
	}
	pg.pharos_replace_partition(graph, u32(fid), nodes, edges[:], binds[:])
	sr.live_bindings += len(binds) - snap.bindings
	snap.bindings = len(binds)
}

// Writes the graph partitions of every file marked dirty. The graph never drops replaced evidence, even when it
// compacts, so it is built again once more than half of what it holds is dead.
syntax_resolver_relink :: proc(sr: ^Syntax_Resolver, graph: ^pg.Pharos_Graph) -> (files: int) {
	if graph == nil do return 0
	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
	rebuild := sr.all_dirty || len(graph.bindings) > 2 * sr.live_bindings + 4096
	if !rebuild && len(sr.dirty) == 0 do return 0

	ids := make([dynamic]fc.File_Id, 0, len(sr.dirty), context.temp_allocator)
	if rebuild {
		for f, &s in sr.snapshots {
			append(&ids, f)
			s.bindings = 0
		}
		gen, epoch := graph.generation_id, graph.tx_epoch
		pg.graph_destroy(graph)
		graph^ = pg.graph_init(gen)
		graph.tx_epoch = epoch
		sr.live_bindings = 0
		sr.graph_rebuilds += 1
	} else {
		for f in sr.dirty do append(&ids, f)
	}
	slice.sort(ids[:])

	// Definitions first, so that a call to a file with a higher id finds its target.
	if rebuild || len(ids) > 1 {
		for f in ids {
			s := &sr.snapshots[f]
			calls := s.calls
			s.calls = nil
			patch_file(sr, graph, s)
			s.calls = calls
		}
	}
	for f in ids do patch_file(sr, graph, &sr.snapshots[f])
	if rebuild do pg.pharos_compact(graph)
	clear(&sr.dirty)
	sr.all_dirty = false
	return len(ids)
}

syntax_resolver_upsert_and_patch :: proc(sr: ^Syntax_Resolver, graph: ^pg.Pharos_Graph, new_snap: Syntax_File_Snapshot) -> Dirty_Lanes {
	lanes := syntax_resolver_upsert(sr, new_snap)
	syntax_resolver_relink(sr, graph)
	return lanes
}

// Callers of one definition that `principal_acl` may see, counted up to `limit`.
syntax_caller_count :: proc(graph: ^pg.Pharos_Graph, stable_id, principal_acl: u64, limit: int) -> (n: int) {
	idx, ok := graph.stable_to_idx[stable_id]
	if !ok do return 0
	dead :: #force_inline proc "contextless" (bits: []u64, i: u32) -> bool {
		return int(i >> 6) < len(bits) && bits[i >> 6] & (1 << (i & 63)) != 0
	}
	if int(idx) + 1 < len(graph.in_offsets) {
		for k in graph.in_offsets[idx] ..< graph.in_offsets[idx + 1] {
			e := graph.in_edge_ids[k]
			src := graph.edge_sources[e]
			if dead(graph.base_edge_dead[:], e) || dead(graph.node_dead[:], src) do continue
			if graph.out_edges[e].acl_mask & principal_acl == 0 || graph.nodes[src].acl_mask & principal_acl == 0 do continue
			n += 1
			if n == limit do return
		}
	}
	for d := graph.delta_in_head[idx]; d != max(u32); d = graph.delta_edges[d].next_in {
		de := &graph.delta_edges[d]
		if dead(graph.delta_edge_dead[:], d) || dead(graph.node_dead[:], de.src) do continue
		if de.edge.acl_mask & principal_acl == 0 || graph.nodes[de.src].acl_mask & principal_acl == 0 do continue
		n += 1
		if n == limit do return
	}
	return
}
