package thist_space

import "core:math"
import "core:mem"

// Organ 4 - sparse multi-hierarchy registry.
//
// (Entity_ID, Hierarchy_ID, Revision_ID) -> []Frame_Handle. One canonical entity may occur
// several times in a DAG-shaped hierarchy; every occurrence keeps its own frame handle.
// hierarchy_distance requires both entities Present in the same (Hierarchy_ID, Frame_ID);
// otherwise it returns Absent or Cross_Frame_Incomparable, never a silent 0.
//
// Fixed-weight product metric over the frozen semantic sphere and active hyperbolic factors:
//   D^2 = w_S theta^2 + sum_{j active} w_j d_{H,j}^2,  theta = arccos(clamp(<u_q,u_x>, -1, 1)).
// Weights are fixed and strictly positive; the active set is an explicit query mask; a missing
// factor returns Absent (no silent drop, no pair-dependent renormalisation).

MAX_FRAMES  :: 16
MAX_FACTORS :: 4

Occurrence_Key :: struct {
	entity:    Entity_ID,
	hierarchy: Hierarchy_ID,
	revision:  Revision_ID,
}

Hierarchy_Error :: enum u8 {
	None,
	Too_Many_Frames,
	Bad_Frame,
	Frame_Hierarchy_Mismatch,
	Bad_Node,
	Duplicate_Handle,
}

Hierarchy_Map :: struct {
	occ:         map[Occurrence_Key][dynamic]Frame_Handle,
	frames:      [MAX_FRAMES]^Forest,
	frame_hier:  [MAX_FRAMES]Hierarchy_ID,
	frame_count: int,
	allocator:   mem.Allocator,
}

hierarchy_map_init :: proc(hm: ^Hierarchy_Map, allocator := context.allocator) {
	hm^ = {}
	hm.allocator = allocator
	hm.occ = make(map[Occurrence_Key][dynamic]Frame_Handle, allocator)
}

hierarchy_map_destroy :: proc(hm: ^Hierarchy_Map) {
	for _, list in hm.occ {
		delete(list)
	}
	delete(hm.occ)
	hm^ = {}
}

hm_register_frame :: proc(hm: ^Hierarchy_Map, hier: Hierarchy_ID, f: ^Forest) -> (Frame_ID, Hierarchy_Error) {
	if hm.frame_count >= MAX_FRAMES do return 0, .Too_Many_Frames
	id := Frame_ID(hm.frame_count)
	hm.frames[id] = f
	hm.frame_hier[id] = hier
	hm.frame_count += 1
	return id, .None
}

hm_add_occurrence :: proc(hm: ^Hierarchy_Map, e: Entity_ID, hier: Hierarchy_ID, rev: Revision_ID, frame: Frame_ID, node: i32) -> Hierarchy_Error {
	if int(frame) >= hm.frame_count do return .Bad_Frame
	if hm.frame_hier[frame] != hier do return .Frame_Hierarchy_Mismatch
	f := hm.frames[frame]
	if node < 0 || int(node) >= f.count do return .Bad_Node
	key := Occurrence_Key{e, hier, rev}
	h := Frame_Handle{frame, node}
	list, found := &hm.occ[key]
	if !found {
		hm.occ[key] = make([dynamic]Frame_Handle, 0, 2, hm.allocator)
		list = &hm.occ[key]
	}
	for x in list^ do if x == h do return .Duplicate_Handle
	append(list, h)
	return .None
}

hierarchy_lookup :: proc(hm: ^Hierarchy_Map, e: Entity_ID, hier: Hierarchy_ID, rev: Revision_ID) -> ([]Frame_Handle, Lookup_Status) {
	list, found := hm.occ[Occurrence_Key{e, hier, rev}]
	if !found || len(list) == 0 do return nil, .Absent
	return list[:], .Present
}

// Minimum frame distance over every pair of occurrences sharing a frame.
hierarchy_distance :: proc(hm: ^Hierarchy_Map, a: Entity_ID, ha: Hierarchy_ID, b: Entity_ID, hb: Hierarchy_ID, rev: Revision_ID) -> (d: f64, env: Error_Envelope, status: Lookup_Status) {
	la, sa := hierarchy_lookup(hm, a, ha, rev)
	lb, sb := hierarchy_lookup(hm, b, hb, rev)
	if sa != .Present || sb != .Present do return 0, {}, .Absent
	if ha != hb do return 0, {}, .Cross_Frame_Incomparable
	best := math.inf_f64(1)
	found := false
	for x in la {
		for y in lb {
			if x.frame != y.frame do continue
			dd, ee, st := frame_distance(hm.frames[x.frame], x.node, y.node)
			if st != .Present do return 0, ee, st
			if !found || dd < best {
				best = dd
				env = ee
				found = true
			}
		}
	}
	if !found do return 0, {}, .Cross_Frame_Incomparable
	return best, env, .Present
}

// Exact additive tree distance (minimum over shared-frame occurrence pairs).
hierarchy_weighted_lca_distance :: proc(hm: ^Hierarchy_Map, a: Entity_ID, ha: Hierarchy_ID, b: Entity_ID, hb: Hierarchy_ID, rev: Revision_ID) -> (f64, Lookup_Status) {
	la, sa := hierarchy_lookup(hm, a, ha, rev)
	lb, sb := hierarchy_lookup(hm, b, hb, rev)
	if sa != .Present || sb != .Present do return 0, .Absent
	if ha != hb do return 0, .Cross_Frame_Incomparable
	best := 0.0
	found := false
	for x in la {
		for y in lb {
			if x.frame != y.frame do continue
			dd, st := weighted_lca_distance(hm.frames[x.frame], x.node, y.node)
			if st != .Present do return 0, st
			if !found || dd < best {
				best = dd
				found = true
			}
		}
	}
	if !found do return 0, .Cross_Frame_Incomparable
	return best, .Present
}

// ---------------------------------------------------------------- product metric

Product_Metric :: struct {
	w_s:     f64,
	w_h:     [MAX_FACTORS]f64,
	hier:    [MAX_FACTORS]Hierarchy_ID,
	factors: int,
}

product_metric_init :: proc "contextless" (pm: ^Product_Metric, w_s: f64, w_h: []f64, hiers: []Hierarchy_ID) -> bool {
	if len(w_h) != len(hiers) || len(w_h) > MAX_FACTORS do return false
	if !(w_s > 0) || !is_finite_f64(w_s) do return false
	pm^ = {}
	pm.w_s = w_s
	for i in 0 ..< len(w_h) {
		if !(w_h[i] > 0) || !is_finite_f64(w_h[i]) do return false
		pm.w_h[i] = w_h[i]
		pm.hier[i] = hiers[i]
	}
	pm.factors = len(w_h)
	return true
}

semantic_angle :: proc "contextless" (uq, ux: []f64) -> f64 {
	s := 0.0
	for i in 0 ..< len(uq) do s += uq[i] * ux[i]
	return math.acos(clamp(s, -1, 1))
}

// mask bit j activates hierarchy factor j. A bit outside the declared factors is Invalid_State.
product_distance :: proc(pm: ^Product_Metric, hm: ^Hierarchy_Map, mask: u32, q: Entity_ID, x: Entity_ID, rev: Revision_ID, uq, ux: []f64) -> (f64, Lookup_Status) {
	if len(uq) != len(ux) || len(uq) == 0 do return 0, .Invalid_State
	if mask >> uint(pm.factors) != 0 do return 0, .Invalid_State
	th := semantic_angle(uq, ux)
	d2 := pm.w_s * th * th
	for j in 0 ..< pm.factors {
		if (mask >> uint(j)) & 1 == 0 do continue
		dh, _, st := hierarchy_distance(hm, q, pm.hier[j], x, pm.hier[j], rev)
		if st != .Present do return 0, st
		d2 += pm.w_h[j] * dh * dh
	}
	return math.sqrt(d2), .Present
}
