package seeker_scene

// The six ORRÆNIX R08 spaces, ported 1:1 from the Phoenix native scene compiler
// (phoenix-scene-compiler layout/*, phoenix-hybrid-space, phoenix-hopf-space and the
// projection-layout constants in phoenix-scene-contract). These are display charts,
// not metric embeddings; each one is a pure function of stable ids and the hierarchy,
// so the same story produces the same picture on every build.

import "core:math"
import "core:slice"
import sub "../../pharos-substrate/src"

PI  :: f32(math.PI)
TAU :: f32(math.TAU)

Space :: enum u8 {
	Hybrid,
	Torus,
	Hopf,
	Caps,
	Transit,
	Siegel,
}

SPACE_NAMES := [Space]string{
	.Hybrid  = "HYBRID",
	.Torus   = "TORUS",
	.Hopf    = "HOPF",
	.Caps    = "CAPS",
	.Transit = "TRANSIT",
	.Siegel  = "SIEGEL",
}

Caps_Role :: enum u8 {
	Document,
	Chapter,
	Paragraph,
	Sentence,
	Episode,
	Chunk,
	Evidence,
	Event,
	Fact,
	Discourse,
	Entity,
	Memory,
}

Visual_Kind :: enum u8 {
	Entity_Character     = 1,
	Entity_Location      = 2,
	Entity_Network       = 3,
	Entity_Creature      = 4,
	Entity_Npc           = 5,
	Entity_Event         = 6,
	Entity_Concept       = 7,
	Entity_Other         = 8,
	Document             = 20,
	Episode              = 21,
	Chapter              = 22,
	Paragraph            = 23,
	Sentence             = 24,
	Chunk                = 25,
	Evidence             = 26,
	Event_Fact           = 40,
	Relationship_Fact    = 41,
	Temporal_Fact        = 42,
	Causal_Fact          = 43,
	Memory_State_Fact    = 44,
	Identity_Discourse   = 60,
	Contextual_Discourse = 61,
	Unknown              = 255,
}

Hybrid_Lane :: enum u8 {
	Structure,
	Facts,
	Discourse,
	Entities,
}

NO_PARENT :: i32(-1)

// One node of a compiled scene. `parent` is a slot in the same node array whose role
// is strictly shallower; sibling ranks are assigned by scene_assign_siblings.
Layout_Node :: struct {
	stable_id:     u64,
	role:          Caps_Role,
	kind:          Visual_Kind,
	lane:          Hybrid_Lane,
	parent:        i32,
	family_slot:   u16,
	degree:        u32,
	sibling_rank:  u32,
	sibling_count: u32,
}

role_of_kind :: proc "contextless" (k: Visual_Kind) -> (Caps_Role, bool) {
	#partial switch k {
	case .Entity_Character, .Entity_Location, .Entity_Network, .Entity_Creature, .Entity_Npc, .Entity_Event, .Entity_Concept, .Entity_Other:
		return .Entity, true
	case .Document:  return .Document, true
	case .Episode:   return .Episode, true
	case .Chapter:   return .Chapter, true
	case .Paragraph: return .Paragraph, true
	case .Sentence:  return .Sentence, true
	case .Chunk:     return .Chunk, true
	case .Evidence:  return .Evidence, true
	case .Event_Fact: return .Event, true
	case .Relationship_Fact, .Temporal_Fact, .Causal_Fact: return .Fact, true
	case .Memory_State_Fact: return .Memory, true
	case .Identity_Discourse, .Contextual_Discourse: return .Discourse, true
	}
	return .Entity, false
}

lane_of_kind :: proc "contextless" (k: Visual_Kind) -> Hybrid_Lane {
	r, _ := role_of_kind(k)
	#partial switch r {
	case .Entity: return .Entities
	case .Event, .Fact, .Memory: return .Facts
	case .Discourse: return .Discourse
	}
	return .Structure
}

// Sibling rank in node order, per parent (assign_sibling_ranks in v2_projection.rs).
scene_assign_siblings :: proc(nodes: []Layout_Node) {
	n := len(nodes)
	if n == 0 do return
	counts := make([]u32, n + 1, context.temp_allocator)
	for nd in nodes do counts[int(nd.parent) + 1] += 1
	ranks := make([]u32, n + 1, context.temp_allocator)
	for &nd in nodes {
		k := int(nd.parent) + 1
		nd.sibling_count = counts[k]
		r := ranks[k]
		nd.sibling_rank = r
		ranks[k] = r + 1
	}
}

// ------------------------------------------------------------------ shared hashes

stable_mix :: #force_inline proc "contextless" (value: u64) -> u64 {
	v := value
	v ~= v >> 30
	v *= 0xBF58_476D_1CE4_E5B9
	v ~= v >> 27
	v *= 0x94D0_49BB_1331_11EB
	return v ~ (v >> 31)
}

stable_hash :: #force_inline proc "contextless" (id, lane: u64) -> u64 {
	return stable_mix(id ~ (lane * 0x9E37_79B9_7F4A_7C15))
}

stable_unit :: #force_inline proc "contextless" (id, lane: u64) -> f32 {
	return f32(stable_hash(id, lane) >> 40) / f32((u32(1) << 24) - 1)
}

signed_unit :: #force_inline proc "contextless" (id, salt: u64) -> f32 {
	return stable_unit(id, salt) * 2 - 1
}

v3 :: [3]f32

normalize :: proc "contextless" (v: v3) -> v3 {
	l := math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z)
	if l <= 0 do return {}
	return v / l
}

cross :: proc "contextless" (a, b: v3) -> v3 {
	return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x}
}

// ------------------------------------------------------------------ TORUS

// layout::positions torus lane: digest-jittered angles around a degree-sized major ring.
torus_layout :: proc(nodes: []Layout_Node, out: []v3, jitter_cache: ^map[u64][2]f32 = nil) {
	count := f32(max(len(nodes), 1))
	DOMAIN :: "phoenix.native.scene-layout/v1\x00"
	buf: [len(DOMAIN) + 8]u8
	copy(buf[:], DOMAIN)
	jitter :: proc "contextless" (d: [32]u8, off: int) -> f32 {
		v := u32(d[off]) | u32(d[off + 1]) << 8 | u32(d[off + 2]) << 16 | u32(d[off + 3]) << 24
		return f32(f64(v) / f64(max(u32)) * 2 - 1)
	}
	for n, ordinal in nodes {
		id := n.stable_id
		j: [2]f32
		if jitter_cache != nil {
			if cached, ok := jitter_cache^[id]; ok {
				j = cached
			} else {
				for i in 0 ..< 8 do buf[len(DOMAIN) + i] = u8(id >> (8 * u64(i)))
				digest := sub.blake3_hash(buf[:])
				j = {jitter(digest, 0), jitter(digest, 4)}
				jitter_cache^[id] = j
			}
		} else {
			for i in 0 ..< 8 do buf[len(DOMAIN) + i] = u8(id >> (8 * u64(i)))
			digest := sub.blake3_hash(buf[:])
			j = {jitter(digest, 0), jitter(digest, 4)}
		}
		phase := TAU * (f32(ordinal) / count)
		minor := 5 + f32(n.family_slot) * 0.35
		major := 15 + math.ln(f32(n.degree) + 1)
		theta := phase + j[0] * 0.25
		phi := phase * 2 + j[1] * PI
		cphi, sphi := math.cos(phi), math.sin(phi)
		ring := major + minor * cphi
		out[ordinal] = {ring * math.cos(theta), minor * sphi, ring * math.sin(theta)}
	}
}

// ------------------------------------------------------------------ HYBRID

HYBRID_WORLD_RADIUS :: f32(34)

HYBRID_RADII := [Caps_Role]f32{
	.Document = 0.18, .Chapter = 0.24, .Paragraph = 0.31, .Sentence = 0.38, .Episode = 0.46, .Chunk = 0.56,
	.Evidence = 0.64, .Event = 0.71, .Fact = 0.78, .Discourse = 0.82, .Entity = 0.87, .Memory = 0.92,
}

@(private = "file")
Region :: struct {
	lon: [2]f32,
	h:   [2]f32,
}

@(private = "file")
REGION_WORLD :: Region{{-PI, PI}, {-1, 1}}

@(private = "file")
region_direction :: proc "contextless" (r: Region) -> v3 {
	phi := (r.lon[0] + r.lon[1]) * 0.5
	y := (r.h[0] + r.h[1]) * 0.5
	horizontal := math.sqrt(max(1 - y * y, 0))
	return {horizontal * math.cos(phi), y, horizontal * math.sin(phi)}
}

@(private = "file")
region_split :: proc "contextless" (r: Region, fraction: f32) -> (left, right: Region) {
	left, right = r, r
	if (r.lon[1] - r.lon[0]) / TAU >= (r.h[1] - r.h[0]) * 0.5 {
		cut := r.lon[0] + (r.lon[1] - r.lon[0]) * fraction
		left.lon[1] = cut
		right.lon[0] = cut
	} else {
		cut := r.h[0] + (r.h[1] - r.h[0]) * fraction
		left.h[1] = cut
		right.h[0] = cut
	}
	return
}

@(private = "file")
hybrid_partition :: proc(children: []int, prefix: []u64, start, end: int, region: Region, output: []Region) {
	if start == end do return
	if end - start == 1 {
		output[children[start]] = region
		return
	}
	total := prefix[end] - prefix[start]
	half := prefix[start] + total / 2
	// first index in [start+1, end) with prefix[i] >= half (matches linear count of prefix[i] < half)
	split: int
	if end - start <= 24 {
		relative := 0
		for i in start + 1 ..< end {
			if prefix[i] < half do relative += 1
			else do break
		}
		split = min(start + 1 + relative, end - 1)
	} else {
		lo, hi := start + 1, end
		for lo < hi {
			mid := (lo + hi) / 2
			if prefix[mid] < half do lo = mid + 1
			else do hi = mid
		}
		split = min(lo, end - 1)
	}
	fraction := f32(prefix[split] - prefix[start]) / f32(total)
	l, r := region_split(region, fraction)
	hybrid_partition(children, prefix, start, split, l, output)
	hybrid_partition(children, prefix, split, end, r, output)
}

@(private = "file")
role_buckets :: proc(nodes: []Layout_Node) -> (offsets: [len(Caps_Role) + 1]int, order: []int) {
	count := len(nodes)
	for n in nodes do offsets[int(n.role) + 1] += 1
	for i in 1 ..< len(offsets) do offsets[i] += offsets[i - 1]
	cursors := offsets
	order = make([]int, count, context.temp_allocator)
	for n, i in nodes {
		r := int(n.role)
		order[cursors[r]] = i
		cursors[r] += 1
	}
	return
}

@(private = "file")
hybrid_sibling_less :: proc(a, b: int) -> bool {
	na, nb := sort_nodes[a], sort_nodes[b]
	if na.lane != nb.lane do return na.lane < nb.lane
	if na.role != nb.role do return na.role < nb.role
	return na.stable_id < nb.stable_id
}

hybrid_layout :: proc(nodes: []Layout_Node, out: []v3) {
	count := len(nodes)
	if count == 0 do return
	parent_key :: proc "contextless" (n: Layout_Node, count: int) -> int {
		return n.parent < 0 ? count : int(n.parent)
	}
	sort_nodes = nodes
	offsets := make([]int, count + 2, context.temp_allocator)
	for n in nodes do offsets[parent_key(n, count) + 1] += 1
	for i in 1 ..< len(offsets) do offsets[i] += offsets[i - 1]
	cursors := make([]int, count + 1, context.temp_allocator)
	copy(cursors, offsets[:count + 1])
	children := make([]int, count, context.temp_allocator)
	for n, i in nodes {
		pk := parent_key(n, count)
		children[cursors[pk]] = i
		cursors[pk] += 1
	}
	for pk in 0 ..= count {
		grp := children[offsets[pk]:offsets[pk + 1]]
		if len(grp) <= 1 do continue
		if len(grp) <= 32 {
			for i in 1 ..< len(grp) {
				v := grp[i]
				j := i
				for j > 0 && hybrid_sibling_less(v, grp[j - 1]) {
					grp[j] = grp[j - 1]
					j -= 1
				}
				grp[j] = v
			}
		} else {
			slice.sort_by(grp, hybrid_sibling_less)
		}
	}
	role_off, role_order := role_buckets(nodes)
	weights := make([]u64, count, context.temp_allocator)
	for &w in weights do w = 1
	for ri := len(Caps_Role) - 1; ri >= 0; ri -= 1 {
		for i in role_order[role_off[ri]:role_off[ri + 1]] {
			p := nodes[i].parent
			if p >= 0 do weights[p] += weights[i]
		}
	}
	prefix := make([]u64, count + 1, context.temp_allocator)
	for c, k in children do prefix[k + 1] = prefix[k] + weights[c]
	regions := make([]Region, count, context.temp_allocator)
	for &r in regions do r = REGION_WORLD
	hybrid_partition(children, prefix, offsets[count], offsets[count + 1], REGION_WORLD, regions)
	for ri in 0 ..< len(Caps_Role) {
		for i in role_order[role_off[ri]:role_off[ri + 1]] {
			hybrid_partition(children, prefix, offsets[i], offsets[i + 1], regions[i], regions)
		}
	}
	for n, i in nodes {
		out[i] = region_direction(regions[i]) * HYBRID_RADII[n.role] * HYBRID_WORLD_RADIUS
	}
}

// slice.sort_by takes a plain proc, so the comparison reads the node page through a
// thread-local set immediately before the sort.
@(thread_local, private = "file")
sort_nodes: []Layout_Node

// ------------------------------------------------------------------ CAPS

CAPS_WORLD_SCALE :: f32(40)
CAPS_KLEIN_BOUND :: f32(0.96)
SUPER_ROOT_APERTURE :: PI - 0.12
CAP_MARGIN :: f32(0.006)

CAPS_DEPTH := [Caps_Role][2]f32{
	.Document = {0.10, 0.14}, .Chapter = {0.30, 0.34}, .Paragraph = {0.60, 0.64}, .Sentence = {0.90, 0.94},
	.Episode = {0.38, 0.40}, .Chunk = {0.44, 0.46}, .Evidence = {0.50, 0.52}, .Event = {0.54, 0.56},
	.Fact = {0.68, 0.70}, .Discourse = {0.74, 0.76}, .Entity = {0.80, 0.82}, .Memory = {0.85, 0.87},
}

CAPS_APERTURE_LIMIT := [Caps_Role]f32{
	.Document = 2.72, .Chapter = 2.72, .Paragraph = 2.72, .Sentence = 2.72, .Episode = 0.82, .Chunk = 0.50,
	.Evidence = 0.32, .Event = 0.30, .Fact = 0.28, .Discourse = 0.26, .Entity = 0.24, .Memory = 0.18,
}

@(private = "file")
Cap_Frame :: struct {
	center:   v3,
	aperture: f32,
}

@(private = "file")
cap_sort_key_less :: proc(a, b: int, lane: u64) -> bool {
	na, nb := sort_nodes[a], sort_nodes[b]
	if na.kind != nb.kind do return u8(na.kind) < u8(nb.kind)
	ha, hb := stable_hash(na.stable_id, lane), stable_hash(nb.stable_id, lane)
	if ha != hb do return ha < hb
	return na.stable_id < nb.stable_id
}

@(private = "file")
child_aperture :: proc "contextless" (parent: f32, role: Caps_Role, share: f32, count: int, root_group: bool) -> f32 {
	role_limit := CAPS_APERTURE_LIMIT[role]
	if count == 1 {
		if role == .Document || role == .Chapter || role == .Paragraph || role == .Sentence {
			return max(parent - CAP_MARGIN, 0) * 0.97
		}
		return min(parent * (root_group ? 0.92 : 0.58), role_limit)
	}
	scale: f32 = root_group ? 0.74 : 0.68
	desired := parent * math.sqrt(share) * scale
	maximum_factor := root_group ? 0.46 + share * 0.42 : 0.30 + share * 0.34
	minimum := clamp(parent * 0.018, 0.004, 0.024)
	return min(clamp(desired, minimum, parent * maximum_factor), role_limit)
}

@(private = "file")
tangent_basis :: proc "contextless" (d: v3) -> (u, v: v3) {
	reference := abs(d.y) < 0.88 ? v3{0, 1, 0} : v3{1, 0, 0}
	u = normalize(cross(d, reference))
	v = normalize(cross(u, d))
	return
}

@(private = "file")
cap_direction :: proc "contextless" (center: v3, offset, angle: f32) -> v3 {
	if offset <= math.F32_EPSILON do return center
	u, v := tangent_basis(center)
	tangent := u * math.cos(angle) + v * math.sin(angle)
	return normalize(center * math.cos(offset) + tangent * math.sin(offset))
}

@(private = "file")
allocate_group :: proc(slots: []int, parent: Cap_Frame, nodes: []Layout_Node, weights: []u64, frames: []Cap_Frame, root_group: bool) {
	if len(slots) == 0 do return
	total: f64 = 0
	for s in slots do total += f64(weights[s])
	total = max(total, 1)
	phase := stable_unit(nodes[slots[0]].stable_id, 31) * 2 * PI
	for slot, ordinal in slots {
		share := f32(f64(weights[slot]) / total)
		aperture := child_aperture(parent.aperture, nodes[slot].role, share, len(slots), root_group)
		available := max(parent.aperture - aperture - CAP_MARGIN, 0)
		radial: f32 = 0
		if len(slots) > 1 {
			area_fraction := (f32(ordinal) + 0.5) / f32(len(slots))
			radial = math.acos(clamp(1 - area_fraction * (1 - math.cos(available)), -1, 1))
		}
		angle := f32(ordinal) * 2.399_963_1 + phase
		frames[slot] = Cap_Frame{cap_direction(parent.center, radial, angle), aperture}
	}
}

@(private = "file")
semantic_depth_band :: proc "contextless" (kind: Visual_Kind, role: Caps_Role) -> (band, count: u8) {
	#partial switch role {
	case .Fact:
		#partial switch kind {
		case .Relationship_Fact: return 0, 3
		case .Temporal_Fact:     return 1, 3
		case .Causal_Fact:       return 2, 3
		}
	case .Discourse:
		#partial switch kind {
		case .Identity_Discourse:   return 0, 2
		case .Contextual_Discourse: return 1, 2
		}
	case .Entity:
		#partial switch kind {
		case .Entity_Character: return 0, 8
		case .Entity_Location:  return 1, 8
		case .Entity_Network:   return 2, 8
		case .Entity_Creature:  return 3, 8
		case .Entity_Npc:       return 4, 8
		case .Entity_Event:     return 5, 8
		case .Entity_Concept:   return 6, 8
		case .Entity_Other:     return 7, 8
		}
	}
	return 0, 1
}

@(private = "file")
lorentz_to_klein :: proc "contextless" (direction: v3, klein_radius: f32) -> v3 {
	r := clamp(klein_radius, 0, CAPS_KLEIN_BOUND)
	rho := math.atanh(r)
	return normalize(direction) * math.sinh(rho) / math.cosh(rho)
}

caps_layout :: proc(nodes: []Layout_Node, out: []v3) {
	count := len(nodes)
	if count == 0 do return
	sort_nodes = nodes
	// child index, children sorted by (kind, hash19, id)
	offsets := make([]int, count + 1, context.temp_allocator)
	for n in nodes do if n.parent >= 0 do offsets[n.parent + 1] += 1
	for i in 1 ..< len(offsets) do offsets[i] += offsets[i - 1]
	cursors := make([]int, count, context.temp_allocator)
	copy(cursors, offsets[:count])
	kids := make([]int, offsets[count], context.temp_allocator)
	for n, slot in nodes {
		if n.parent < 0 do continue
		kids[cursors[n.parent]] = slot
		cursors[n.parent] += 1
	}
	for p in 0 ..< count {
		ch := kids[offsets[p]:offsets[p + 1]]
		if len(ch) <= 1 do continue
		if len(ch) <= 32 {
			for i in 1 ..< len(ch) {
				v := ch[i]
				j := i
				for j > 0 && cap_sort_key_less(v, ch[j - 1], 19) {
					ch[j] = ch[j - 1]
					j -= 1
				}
				ch[j] = v
			}
		} else {
			slice.sort_by(ch, proc(a, b: int) -> bool { return cap_sort_key_less(a, b, 19) })
		}
	}
	role_off, role_order := role_buckets(nodes)
	weights := make([]u64, count, context.temp_allocator)
	for &w in weights do w = 1
	for ri := len(Caps_Role) - 1; ri >= 0; ri -= 1 {
		for i in role_order[role_off[ri]:role_off[ri + 1]] {
			if nodes[i].parent >= 0 do weights[nodes[i].parent] += weights[i]
		}
	}
	frames := make([]Cap_Frame, count, context.temp_allocator)
	for &f in frames do f = {{0, 0, 1}, 0}
	roots := make([dynamic]int, 0, 16, context.temp_allocator)
	for n, slot in nodes do if n.parent < 0 do append(&roots, slot)
	slice.sort_by(roots[:], proc(a, b: int) -> bool { return cap_sort_key_less(a, b, 23) })
	super_root := Cap_Frame{normalize({0.22, 0.90, 0.38}), SUPER_ROOT_APERTURE}
	docs := make([dynamic]int, 0, len(roots), context.temp_allocator)
	ctx := make([dynamic]int, 0, len(roots), context.temp_allocator)
	for r in roots {
		if nodes[r].role == .Document do append(&docs, r)
		else do append(&ctx, r)
	}
	allocate_group(docs[:], super_root, nodes, weights, frames, true)
	allocate_group(ctx[:], Cap_Frame{-super_root.center, 1.35}, nodes, weights, frames, true)
	for ri in 0 ..< len(Caps_Role) {
		for p in role_order[role_off[ri]:role_off[ri + 1]] {
			ch := kids[offsets[p]:offsets[p + 1]]
			if len(ch) > 0 do allocate_group(ch, frames[p], nodes, weights, frames, false)
		}
	}
	for n, slot in nodes {
		near, far := CAPS_DEPTH[n.role][0], CAPS_DEPTH[n.role][1]
		fill := 0.49 + stable_unit(n.stable_id, 41) * 0.02
		band, bands := semantic_depth_band(n.kind, n.role)
		bw := (far - near) / f32(bands)
		depth := near + bw * (f32(band) + fill)
		out[slot] = lorentz_to_klein(frames[slot].center, depth) * CAPS_WORLD_SCALE
	}
}

// ------------------------------------------------------------------ TRANSIT / SIEGEL

transit_layer_y :: #force_inline proc "contextless" (r: Caps_Role) -> f32 { return 27.5 - f32(u8(r)) * 5 }
transit_layer_radius :: #force_inline proc "contextless" (r: Caps_Role) -> f32 { return 13 + f32(u8(r)) * 0.75 }

@(private = "file")
transit_less :: proc(a, b: int) -> bool {
	na, nb := sort_nodes[a], sort_nodes[b]
	if na.role != nb.role do return na.role < nb.role
	// Option<parent id>: None sorts before Some
	pa_some, pb_some := na.parent >= 0, nb.parent >= 0
	if pa_some != pb_some do return !pa_some
	if pa_some {
		ia, ib := sort_nodes[na.parent].stable_id, sort_nodes[nb.parent].stable_id
		if ia != ib do return ia < ib
	}
	if na.kind != nb.kind do return u8(na.kind) < u8(nb.kind)
	return na.stable_id < nb.stable_id
}

transit_layout :: proc(nodes: []Layout_Node, out: []v3) {
	count := len(nodes)
	if count == 0 do return
	sort_nodes = nodes
	role_off, order := role_buckets(nodes)
	for ri in 0 ..< len(Caps_Role) {
		first, end := role_off[ri], role_off[ri + 1]
		grp := order[first:end]
		if len(grp) > 1 {
			sorted := true
			for i in 1 ..< len(grp) {
				if transit_less(grp[i], grp[i - 1]) {
					sorted = false
					break
				}
			}
			if !sorted do slice.sort_by(grp, transit_less)
		}
		role := Caps_Role(ri)
		n := end - first
		tracks := max((n + 159) / 160, 1)
		per_track := max((n + tracks - 1) / tracks, 1)
		y := transit_layer_y(role)
		base_r := transit_layer_radius(role)
		denom := f32(max(tracks, 2))
		for rank in 0 ..< n {
			slot := grp[rank]
			track := rank / per_track
			track_count := min(per_track, n - track * per_track)
			phase := f32(rank % per_track) / f32(track_count) * TAU
			radius := base_r * (1 - 0.44 * f32(track) / denom)
			out[slot] = {radius * math.cos(phase), y, radius * math.sin(phase)}
		}
	}
}

SIEGEL_BAND_COUNT :: 11

siegel_band :: proc "contextless" (k: Visual_Kind) -> int {
	#partial switch k {
	case .Document: return 0
	case .Chapter, .Episode: return 1
	case .Chunk, .Paragraph, .Sentence: return 2
	case .Event_Fact, .Entity_Event: return 3
	case .Entity_Location: return 4
	case .Entity_Character: return 5
	case .Entity_Network, .Entity_Creature, .Entity_Npc, .Entity_Concept, .Entity_Other: return 6
	case .Memory_State_Fact: return 7
	case .Relationship_Fact, .Temporal_Fact, .Causal_Fact: return 8
	case .Evidence: return 9
	}
	return 10
}

siegel_layout :: proc(nodes: []Layout_Node, out: []v3) {
	for n, i in nodes {
		depth := f32(min(siegel_band(n.kind), SIEGEL_BAND_COUNT - 1))
		center := v3{-26 + depth * 5.2, 22 - depth * 4.4, 0}
		anchor := n.parent >= 0 ? nodes[n.parent].stable_id : n.stable_id
		out[i] = {
			center.x + signed_unit(n.stable_id, 1) * 1.8,
			center.y + signed_unit(anchor, 2) * 1.2 + signed_unit(n.stable_id, 3) * 0.7,
			signed_unit(anchor, 4) * 9 + signed_unit(n.stable_id, 5) * 3.4,
		}
	}
}

// ------------------------------------------------------------------ HOPF

HOPF_WORLD_SCALE :: f32(2)
MAX_HOPF_FIBERS :: 96
MIN_HOPF_FIBERS :: 12
GOLDEN_ANGLE :: PI * (3 - 2.236_068)
MAX_BASE_Z :: f32(0.92)
MIN_BASE_Z :: f32(-0.72)
SOUTH_POLE_EPSILON :: f32(1.0e-5)

hopf_fiber_count :: proc "contextless" (n: int) -> int {
	if n == 0 do return 0
	scaled := (n + 63) / 64
	lower := n < MIN_HOPF_FIBERS ? n : MIN_HOPF_FIBERS
	return clamp(scaled, lower, MAX_HOPF_FIBERS)
}

hopf_base_direction :: proc "contextless" (slot, count: int) -> v3 {
	c := max(count, 1)
	t := (f32(min(slot, c - 1)) + 0.5) / f32(c)
	z := MAX_BASE_Z + (MIN_BASE_Z - MAX_BASE_Z) * t
	r := math.sqrt(max(1 - z * z, 0))
	az := f32(slot) * GOLDEN_ANGLE
	return {r * math.cos(az), r * math.sin(az), z}
}

hopf_fiber_point :: proc "contextless" (base: v3, phase: f32) -> v3 {
	b := base / max(math.sqrt(base.x * base.x + base.y * base.y + base.z * base.z), SOUTH_POLE_EPSILON)
	z1 := math.sqrt(max((1 + b.z) * 0.5, 0))
	z2_re, z2_im: f32 = 1, 0
	if z1 > SOUTH_POLE_EPSILON {
		z2_re = b.x / (2 * z1)
		z2_im = b.y / (2 * z1)
	}
	s, c := math.sin(phase), math.cos(phase)
	x1 := z1 * c
	x2 := z1 * s
	x3 := z2_re * c - z2_im * s
	x4 := z2_re * s + z2_im * c
	inv := 1 / max(1 - x4, SOUTH_POLE_EPSILON)
	return {x1 * inv * HOPF_WORLD_SCALE, x3 * inv * HOPF_WORLD_SCALE, x2 * inv * HOPF_WORLD_SCALE}
}

hopf_layout :: proc(nodes: []Layout_Node, out: []v3) {
	count := len(nodes)
	if count == 0 do return
	is_anchor :: proc "contextless" (r: Caps_Role) -> bool {
		return r == .Document || r == .Chapter || r == .Episode || r == .Entity
	}
	slots := make([dynamic]u16, 0, 32, context.temp_allocator)
	for n in nodes do append(&slots, u16(n.kind))
	slice.sort(slots[:])
	uniq := 0
	for s, i in slots {
		if i == 0 || s != slots[uniq - 1] {
			slots[uniq] = s
			uniq += 1
		}
	}
	semantic := slots[:uniq]
	kind_rank: [256]int
	for s, r in semantic do kind_rank[s] = r
	fibers := hopf_fiber_count(count)
	bases: [MAX_HOPF_FIBERS]v3
	for f in 0 ..< fibers do bases[f] = hopf_base_direction(f, fibers)
	for n, slot in nodes {
		anchor := n.stable_id
		if !is_anchor(n.role) && n.parent >= 0 {
			cur := slot
			for {
				c := nodes[cur]
				if is_anchor(c.role) || c.parent < 0 {
					anchor = c.stable_id
					break
				}
				cur = int(c.parent)
			}
		}
		rank := kind_rank[u16(n.kind)]
		band_start := rank * fibers / len(semantic)
		band_end := min(max((rank + 1) * fibers / len(semantic), band_start + 1), fibers)
		width := band_end - band_start
		fiber := band_start + int(stable_mix(anchor) % u64(width))
		base := bases[fiber]
		sibling := (f32(n.sibling_rank) + 0.5) / f32(max(n.sibling_count, 1))
		rot := u64(u16(n.kind))
		rot = (rot << 17) | (rot >> 47)
		stable := f32(stable_mix(n.stable_id ~ rot) >> 40) / f32((u32(1) << 24) - 1)
		hierarchy := f32(u8(n.role)) * 0.173
		degree := math.ln(f32(n.degree) + 1) * 0.013
		phase := math.mod(TAU * (sibling * 0.42 + stable * 0.58) + hierarchy + degree, TAU)
		if phase < 0 do phase += TAU
		out[slot] = hopf_fiber_point(base, phase)
	}
}

// ------------------------------------------------------------------ dispatch

layout_space :: proc(space: Space, nodes: []Layout_Node, out: []v3, torus_cache: ^map[u64][2]f32 = nil) {
	sort_nodes = nodes
	switch space {
	case .Hybrid:  hybrid_layout(nodes, out)
	case .Torus:   torus_layout(nodes, out, torus_cache)
	case .Hopf:    hopf_layout(nodes, out)
	case .Caps:    caps_layout(nodes, out)
	case .Transit: transit_layout(nodes, out)
	case .Siegel:  siegel_layout(nodes, out)
	}
}
