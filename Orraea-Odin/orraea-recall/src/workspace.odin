package orraea_recall

import "core:mem"
import "core:strings"
import sy "../../syve/src"
import sw "../../syve-weave/src"

DEFAULT_WS_ARENA_BYTES :: 8 * 1024 * 1024
CORRESP_INIT_CAP       :: 1024

Corresp_Key :: struct {
	domain_id:   string,
	local_id:    string,
	revision_id: string,
	span_start:  u64,
	span_end:    u64,
}

Corresp_Slot :: struct {
	gen:       u32,
	hash:      u64,
	cand_idx:  u32,
	key:       Corresp_Key,
}

// Reusable per-worker/session scratch workspace:
// Target = 0 steady-state heap allocations on warm execute_recall & Context_Environment calls.
Recall_Workspace :: struct {
	base_allocator: mem.Allocator,

	// Bump arena for ephemeral strings, query tokens, SQLite column reads, and excerpts
	arena_backing:  []u8,
	arena:          mem.Arena,

	// Reusable per-organ and fusion buffers (retains capacity across queries)
	candidates:     [dynamic]Recall_Candidate,
	ranked:         [dynamic]Recall_Candidate,
	corresp_slots:  []Corresp_Slot,
	corresp_gen:    u32,

	// Reusable Ring 2 syve-weave workspace & output buffer (0 steady-state allocs)
	has_weave_ws:   bool,
	weave_ws:       sw.Weave_Workspace,
	weave_num_docs: u32,
	syve_hits:      [dynamic]sy.Scored_Hit,
	lex_hits:       [dynamic]Lexical_Hit,
	acl_bitset:     [dynamic]u64,

	// Trace & warning accumulators
	trace:          [dynamic]Organ_Trace_Entry,
	warnings:       [dynamic]string,

	// Telemetry
	warm_queries:   u64,
}

workspace_init :: proc(arena_bytes := DEFAULT_WS_ARENA_BYTES, allocator := context.allocator) -> Recall_Workspace {
	ws := Recall_Workspace{
		base_allocator = allocator,
		arena_backing  = make([]u8, max(256 * 1024, arena_bytes), allocator),
		candidates     = make([dynamic]Recall_Candidate, 0, 256, allocator),
		ranked         = make([dynamic]Recall_Candidate, 0, 128, allocator),
		corresp_slots  = make([]Corresp_Slot, CORRESP_INIT_CAP, allocator),
		corresp_gen    = 1,
		syve_hits      = make([dynamic]sy.Scored_Hit, 0, 256, allocator),
		lex_hits       = make([dynamic]Lexical_Hit, 0, 256, allocator),
		acl_bitset     = make([dynamic]u64, 0, 64, allocator),
		trace          = make([dynamic]Organ_Trace_Entry, 0, 16, allocator),
		warnings       = make([dynamic]string, 0, 16, allocator),
	}
	mem.arena_init(&ws.arena, ws.arena_backing)
	return ws
}

workspace_destroy :: proc(ws: ^Recall_Workspace) {
	if ws == nil do return
	alloc := ws.base_allocator
	if ws.has_weave_ws do sw.weave_workspace_destroy(&ws.weave_ws)
	delete(ws.syve_hits)
	delete(ws.lex_hits)
	delete(ws.acl_bitset)
	delete(ws.trace)
	delete(ws.warnings)
	delete(ws.candidates)
	delete(ws.ranked)
	delete(ws.corresp_slots, alloc)
	delete(ws.arena_backing, alloc)
	ws^ = {}
}

workspace_allocator :: proc(ws: ^Recall_Workspace) -> mem.Allocator {
	return mem.arena_allocator(&ws.arena)
}

workspace_reset :: proc(ws: ^Recall_Workspace) {
	if ws == nil do return
	mem.arena_free_all(&ws.arena)
	clear(&ws.candidates)
	clear(&ws.ranked)
	clear(&ws.syve_hits)
	clear(&ws.lex_hits)
	clear(&ws.trace)
	clear(&ws.warnings)
	ws.corresp_gen += 1
	if ws.corresp_gen == 0 {
		for &slot in ws.corresp_slots do slot.gen = 0
		ws.corresp_gen = 1
	}
}

workspace_ensure_weave :: proc(ws: ^Recall_Workspace, num_docs: u32, max_k: int = 1024) -> ^sw.Weave_Workspace {
	n := max(u32(64), num_docs)
	if !ws.has_weave_ws || ws.weave_num_docs < n {
		if ws.has_weave_ws do sw.weave_workspace_destroy(&ws.weave_ws)
		new_n := max(n, u32(1024))
		// Keep allocate_taat true for fast TAAT while staying reusable & 0-alloc per query
		ws.weave_ws = sw.weave_workspace_init(new_n, max_k, true)
		ws.weave_num_docs = new_n
		ws.has_weave_ws = true
	}
	return &ws.weave_ws
}

// ── Open-Addressed Correspondence Hash Table (0 Per-Candidate Heap Allocs) ───

corresp_hash :: proc "contextless" (k: Corresp_Key) -> u64 {
	h: u64 = 14695981039346656037
	mix_str :: #force_inline proc "contextless" (hv: u64, s: string) -> u64 {
		res := hv
		#no_bounds_check for i in 0 ..< len(s) {
			res ~= u64(s[i])
			res *= 1099511628211
		}
		res ~= 0xff
		res *= 1099511628211
		return res
	}
	h = mix_str(h, k.domain_id)
	h = mix_str(h, k.local_id)
	h = mix_str(h, k.revision_id)
	h ~= k.span_start * 0x9e3779b97f4a7c15
	h *= 1099511628211
	h ~= k.span_end * 0xc2b2ae3d27d4eb4f
	return h if h != 0 else 1
}

corresp_eq :: proc "contextless" (a, b: Corresp_Key) -> bool {
	return a.span_start == b.span_start &&
		a.span_end == b.span_end &&
		a.domain_id == b.domain_id &&
		a.local_id == b.local_id &&
		a.revision_id == b.revision_id
}

corresp_table_grow :: proc(ws: ^Recall_Workspace) {
	old := ws.corresp_slots
	new_cap := max(CORRESP_INIT_CAP, len(old) * 2)
	ns := make([]Corresp_Slot, new_cap, ws.base_allocator)
	mask := u64(new_cap - 1)
	gen := ws.corresp_gen
	for slot in old {
		if slot.gen != gen do continue
		idx := int(slot.hash & mask)
		for ns[idx].gen == gen {
			idx = (idx + 1) & int(mask)
		}
		ns[idx] = slot
	}
	delete(old, ws.base_allocator)
	ws.corresp_slots = ns
}

// Look up or reserve slot for k. Returns (cand_idx, found).
corresp_lookup_or_insert :: proc(ws: ^Recall_Workspace, k: Corresp_Key, new_cand_idx: u32) -> (u32, bool) {
	if len(ws.ranked) * 2 >= len(ws.corresp_slots) {
		corresp_table_grow(ws)
	}
	mask := u64(len(ws.corresp_slots) - 1)
	h := corresp_hash(k)
	gen := ws.corresp_gen
	idx := int(h & mask)
	for {
		slot := &ws.corresp_slots[idx]
		if slot.gen != gen {
			slot^ = Corresp_Slot{
				gen      = gen,
				hash     = h,
				cand_idx = new_cand_idx,
				key      = k,
			}
			return new_cand_idx, false
		}
		if slot.hash == h && corresp_eq(slot.key, k) {
			return slot.cand_idx, true
		}
		idx = (idx + 1) & int(mask)
	}
}

ws_clone_str :: proc(ws_alloc: mem.Allocator, s: string) -> string {
	if len(s) == 0 do return ""
	return strings.clone(s, ws_alloc)
}
