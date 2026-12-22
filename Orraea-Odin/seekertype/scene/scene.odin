package seeker_scene

// A compiled atlas scene: nodes and edges with stable identities, the six space layouts,
// and PHXG2 archives (graph-render-v2's frozen on-disk contract) written per space.
// The renderer never runs layout code; the host compiles a scene once per cohort.

import "core:math"
import "core:mem"
import "core:os"
import "core:strings"
import gr "../../graph-render-v2/src"
import sub "../../pharos-substrate/src"

// Phoenix graph palette (phoenix-scene-contract GraphPalette::default), node keys.
kind_color :: proc "contextless" (k: Visual_Kind, faction := false) -> u32 {
	if faction do return 0x17b7a3
	#partial switch k {
	case .Entity_Character:     return 0x2450e6
	case .Entity_Location:      return 0x00c48c
	case .Entity_Network:       return 0x22d3ee
	case .Entity_Creature:      return 0xf59e0b
	case .Entity_Npc:           return 0xa855f7
	case .Entity_Event:         return 0xe35216
	case .Entity_Concept:       return 0x00a896
	case .Entity_Other:         return 0x71817b
	case .Document:             return 0x3d8cf5
	case .Episode:              return 0xb852f0
	case .Chapter:              return 0x6652eb
	case .Paragraph:            return 0xa34ddb
	case .Sentence:             return 0xd14cad
	case .Chunk:                return 0xf04482
	case .Evidence:             return 0x35c7d9
	case .Event_Fact:           return 0xfb6f26
	case .Relationship_Fact:    return 0xe84fa8
	case .Temporal_Fact:        return 0xf4df23
	case .Causal_Fact:          return 0xff5964
	case .Memory_State_Fact:    return 0x22d36f
	case .Identity_Discourse:   return 0x9858f5
	case .Contextual_Discourse: return 0x35c7d9
	}
	return 0x71817b
}

// Editable graph colours (R08 GraphColorKey, the node keys SeekerType can draw). The scene
// writes them into each PHXG2 node and edge, so a palette change is a scene rebuild, not a
// renderer change.
Color_Key :: enum u8 {
	Characters, Locations, Networks, Creatures, Npcs, Events, Concepts, Factions, Other_Entities,
	Documents, Episodes, Chapters, Paragraphs, Sentences, Chunks, Evidence,
	Event_Facts, Relationship_Facts, Temporal_Facts, Causal_Facts, Memory_State_Facts,
	Identity_Discourse, Contextual_Discourse,
}

// Stable ids for the style file.
COLOR_KEY_IDS := [Color_Key]string{
	.Characters = "characters", .Locations = "locations", .Networks = "networks", .Creatures = "creatures",
	.Npcs = "npcs", .Events = "events", .Concepts = "concepts", .Factions = "factions", .Other_Entities = "other",
	.Documents = "documents", .Episodes = "episodes", .Chapters = "chapters", .Paragraphs = "paragraphs",
	.Sentences = "sentences", .Chunks = "chunks", .Evidence = "evidence", .Event_Facts = "event-facts",
	.Relationship_Facts = "relationship-facts", .Temporal_Facts = "temporal-facts", .Causal_Facts = "causal-facts",
	.Memory_State_Facts = "memory-facts", .Identity_Discourse = "identity", .Contextual_Discourse = "context",
}

Palette :: struct {
	node: [Color_Key]u32,
	edge: [Edge_Family]u32,
}

color_key_of :: proc "contextless" (k: Visual_Kind, faction := false) -> Color_Key {
	if faction do return .Factions
	#partial switch k {
	case .Entity_Character:     return .Characters
	case .Entity_Location:      return .Locations
	case .Entity_Network:       return .Networks
	case .Entity_Creature:      return .Creatures
	case .Entity_Npc:           return .Npcs
	case .Entity_Event:         return .Events
	case .Entity_Concept:       return .Concepts
	case .Document:             return .Documents
	case .Episode:              return .Episodes
	case .Chapter:              return .Chapters
	case .Paragraph:            return .Paragraphs
	case .Sentence:             return .Sentences
	case .Chunk:                return .Chunks
	case .Evidence:             return .Evidence
	case .Event_Fact:           return .Event_Facts
	case .Relationship_Fact:    return .Relationship_Facts
	case .Temporal_Fact:        return .Temporal_Facts
	case .Causal_Fact:          return .Causal_Facts
	case .Memory_State_Fact:    return .Memory_State_Facts
	case .Identity_Discourse:   return .Identity_Discourse
	case .Contextual_Discourse: return .Contextual_Discourse
	}
	return .Other_Entities
}

palette_default :: proc() -> (p: Palette) {
	KINDS := [Color_Key]Visual_Kind{
		.Characters = .Entity_Character, .Locations = .Entity_Location, .Networks = .Entity_Network,
		.Creatures = .Entity_Creature, .Npcs = .Entity_Npc, .Events = .Entity_Event, .Concepts = .Entity_Concept,
		.Factions = .Entity_Network, .Other_Entities = .Entity_Other, .Documents = .Document, .Episodes = .Episode,
		.Chapters = .Chapter, .Paragraphs = .Paragraph, .Sentences = .Sentence, .Chunks = .Chunk,
		.Evidence = .Evidence, .Event_Facts = .Event_Fact, .Relationship_Facts = .Relationship_Fact,
		.Temporal_Facts = .Temporal_Fact, .Causal_Facts = .Causal_Fact, .Memory_State_Facts = .Memory_State_Fact,
		.Identity_Discourse = .Identity_Discourse, .Contextual_Discourse = .Contextual_Discourse,
	}
	for vk, k in KINDS do p.node[k] = kind_color(vk, k == .Factions)
	p.edge = EDGE_COLORS
	return
}

node_color :: proc "contextless" (p: ^Palette, k: Visual_Kind, faction := false) -> u32 {
	return p.node[color_key_of(k, faction)]
}

Edge_Family :: enum u8 {
	Co_Occurrence,
	Observation,
	Communication,
	Causal,
	Temporal,
	Structural,
	Identity,
	Relationship,
	Event,
	Memory_State,
	Accepted,
	Proposed,
}

EDGE_COLORS := [Edge_Family]u32{
	.Co_Occurrence = 0x58a6ff, .Observation = 0x8bd5ff, .Communication = 0x42d6b5, .Causal = 0xff5964,
	.Temporal = 0xf4df23, .Structural = 0x8b93a7, .Identity = 0x9858f5, .Relationship = 0xe84fa8,
	.Event = 0xfb6f26, .Memory_State = 0x22d36f, .Accepted = 0x42f5b3, .Proposed = 0xf4c95d,
}

EDGE_FAMILY_NAMES := [Edge_Family]string{
	.Co_Occurrence = "Co-occurrence", .Observation = "Mention", .Communication = "Communication",
	.Causal = "Causal", .Temporal = "Temporal", .Structural = "Structure", .Identity = "Identity",
	.Relationship = "Relationship", .Event = "Event", .Memory_State = "Memory", .Accepted = "Accepted",
	.Proposed = "Proposed",
}

Scene_Node :: struct {
	stable_id: u64,
	kind:      Visual_Kind,
	faction:   bool,
	parent:    i32,
	label:     [2]u32, // byte range into Scene.text
	radius:    f32,
	ref:       u64,    // host reference (entity index, note/paragraph), opaque here
	degree:    u32,
}

Scene_Edge :: struct {
	src, dst: u32,
	family:   Edge_Family,
	weight:   f32,
}

Space_Bounds :: struct {
	lo, hi: v3,
}

Scene :: struct {
	nodes:       [dynamic]Scene_Node,
	edges:       [dynamic]Scene_Edge,
	text:        [dynamic]u8,
	pos:         [Space][]v3, // layout positions
	draw:        [Space][]v3, // dequantized positions as the renderer draws them (after archive write)
	bounds:      [Space]Space_Bounds,
	space_dirty: [Space]bool,
	space_gen:   [Space]u64,
	ln_buf:      [dynamic]Layout_Node,
	torus_cache: map[u64][2]f32,
	archive_buf: [dynamic]u8,
	generation:  u64,
	compiled:    bool,
	palette:     Palette,
}

scene_init :: proc(s: ^Scene) {
	s.nodes = make([dynamic]Scene_Node, 0, 256)
	s.edges = make([dynamic]Scene_Edge, 0, 512)
	s.text = make([dynamic]u8, 0, 4096)
	s.ln_buf = make([dynamic]Layout_Node, 0, 256)
	s.torus_cache = make(map[u64][2]f32, 256)
	s.palette = palette_default()
}

scene_reset :: proc(s: ^Scene) {
	clear(&s.nodes)
	clear(&s.edges)
	clear(&s.text)
	for sp in Space {
		s.space_dirty[sp] = true
	}
	// guard against unbounded cache growth across long sessions
	if len(s.torus_cache) > 100_000 do clear(&s.torus_cache)
	s.compiled = false
}

scene_destroy :: proc(s: ^Scene) {
	scene_reset(s)
	for sp in Space {
		delete(s.pos[sp])
		delete(s.draw[sp])
	}
	delete(s.nodes)
	delete(s.edges)
	delete(s.text)
	delete(s.ln_buf)
	delete(s.torus_cache)
	delete(s.archive_buf)
	s^ = {}
}

scene_add_node :: proc(s: ^Scene, stable_id: u64, kind: Visual_Kind, parent: i32, label: string, radius: f32, ref: u64 = 0, faction := false) -> u32 {
	lo := u32(len(s.text))
	append(&s.text, label)
	append(&s.nodes, Scene_Node{stable_id = stable_id, kind = kind, faction = faction, parent = parent, label = {lo, u32(len(s.text))}, radius = radius, ref = ref})
	return u32(len(s.nodes) - 1)
}

scene_add_edge :: proc(s: ^Scene, src, dst: u32, family: Edge_Family, weight: f32 = 1) {
	if src == dst do return
	append(&s.edges, Scene_Edge{src, dst, family, weight})
}

scene_label :: proc(s: ^Scene, i: int) -> string {
	r := s.nodes[i].label
	return string(s.text[r[0]:r[1]])
}

node_role :: proc "contextless" (n: Scene_Node) -> Caps_Role {
	r, _ := role_of_kind(n.kind)
	return r
}

@(private = "file")
scene_prepare_layout_nodes :: proc(s: ^Scene) -> bool {
	n := len(s.nodes)
	for &nd in s.nodes do nd.degree = 0
	for e in s.edges {
		s.nodes[e.src].degree += 1
		s.nodes[e.dst].degree += 1
	}
	resize(&s.ln_buf, n)
	ln := s.ln_buf[:]
	for nd, i in s.nodes {
		role := node_role(nd)
		if nd.stable_id == 0 do return false
		if nd.parent >= 0 {
			if int(nd.parent) >= n || int(nd.parent) == i || node_role(s.nodes[nd.parent]) >= role do return false
		}
		slot: u16 = 0
		if role == .Entity do slot = u16(nd.kind) - 1
		else do slot = 8 + u16(role)
		ln[i] = Layout_Node{
			stable_id = nd.stable_id, role = role, kind = nd.kind, lane = lane_of_kind(nd.kind),
			parent = nd.parent, family_slot = slot, degree = nd.degree,
		}
	}
	scene_assign_siblings(ln)
	return true
}

@(private = "file")
compile_one_space :: proc(s: ^Scene, sp: Space) -> bool {
	n := len(s.nodes)
	if len(s.pos[sp]) != n {
		delete(s.pos[sp])
		s.pos[sp] = make([]v3, n)
	}
	layout_space(sp, s.ln_buf[:n], s.pos[sp], &s.torus_cache)
	b := Space_Bounds{{max(f32), max(f32), max(f32)}, {min(f32), min(f32), min(f32)}}
	for p in s.pos[sp] {
		if !(finite(p.x) && finite(p.y) && finite(p.z)) do return false
		b.lo = {min(b.lo.x, p.x), min(b.lo.y, p.y), min(b.lo.z, p.z)}
		b.hi = {max(b.hi.x, p.x), max(b.hi.y, p.y), max(b.hi.z, p.z)}
	}
	if n == 0 do b = {}
	s.bounds[sp] = b
	s.space_dirty[sp] = false
	s.space_gen[sp] = s.generation
	return true
}

// Ensures one space's layout is up to date for the current scene generation.
scene_ensure_space :: proc(s: ^Scene, sp: Space) -> bool {
	if !s.compiled do return false
	if !s.space_dirty[sp] && s.space_gen[sp] == s.generation do return true
	return compile_one_space(s, sp)
}

// Validates the hierarchy, prepares Layout_Nodes, and compiles only the active space.
// Other spaces are marked dirty and computed lazily by scene_ensure_space.
scene_compile_space :: proc(s: ^Scene, active: Space) -> bool {
	if !scene_prepare_layout_nodes(s) do return false
	s.generation += 1
	for sp in Space do s.space_dirty[sp] = true
	if !compile_one_space(s, active) do return false
	s.compiled = true
	return true
}

// Layouts for all six spaces. Validates the hierarchy the way the Rust compiler does:
// a parent must be a different slot with a strictly shallower role.
scene_compile :: proc(s: ^Scene) -> bool {
	if !scene_prepare_layout_nodes(s) do return false
	s.generation += 1
	for sp in Space {
		if !compile_one_space(s, sp) do return false
	}
	s.compiled = true
	return true
}

@(private = "file")
finite :: #force_inline proc "contextless" (v: f32) -> bool {
	return v == v && abs(v) <= max(f32)
}

// ------------------------------------------------------------------ PHXG2 writer

Archive_Info :: struct {
	bytes:       u64,
	bricks:      u32,
	intra_edges: u64,
	cross_edges: u64,
	digest:      [32]u8,
}

@(private = "file")
pack_color :: #force_inline proc "contextless" (rgb: u32, a: u32 = 255) -> u32 {
	r := (rgb >> 16) & 0xFF
	g := (rgb >> 8) & 0xFF
	b := rgb & 0xFF
	return r | g << 8 | b << 16 | a << 24
}

@(private = "file")
quant :: #force_inline proc "contextless" (v, lo, hi: f32) -> u16 {
	if hi <= lo do return 0
	t := clamp((v - lo) / (hi - lo), 0, 1)
	return u16(t * 65535 + 0.5)
}

// Writes the archive for one space and records the dequantized draw positions.
scene_write_phxg2 :: proc(s: ^Scene, space: Space, path: string) -> (info: Archive_Info, ok: bool) {
	n := len(s.nodes)
	if n == 0 || !s.compiled do return {}, false
	if !scene_ensure_space(s, space) do return {}, false
	pos := s.pos[space]

	// Resolve brick key per node in O(n): structure by owning root doc slot, entities by kind.
	// Map doc slots & entity kinds to dense sorted bucket IDs so ordering is an O(n) counting sort.
	root_of := make([]i32, n, context.temp_allocator)
	for nd, i in s.nodes {
		if node_role(nd) == .Entity {
			root_of[i] = -1
		} else if nd.parent < 0 {
			root_of[i] = i32(i)
		} else if int(nd.parent) < i && root_of[nd.parent] >= 0 {
			root_of[i] = root_of[nd.parent]
		} else {
			cur := i
			for s.nodes[cur].parent >= 0 do cur = int(s.nodes[cur].parent)
			root_of[i] = i32(cur)
		}
	}
	doc_bucket := make([]i32, n, context.temp_allocator)
	for &v in doc_bucket do v = -1
	num_doc_buckets := 0
	for r in root_of {
		if r >= 0 && doc_bucket[r] < 0 {
			doc_bucket[r] = i32(num_doc_buckets)
			num_doc_buckets += 1
		}
	}
	// entity kinds follow all document buckets (1<<63 | kind > doc root slot)
	ent_present: [256]bool
	for nd, i in s.nodes {
		if root_of[i] < 0 do ent_present[u8(nd.kind)] = true
	}
	ent_bucket: [256]i32
	total_buckets := num_doc_buckets
	for k in 0 ..< 256 {
		if ent_present[k] {
			ent_bucket[k] = i32(total_buckets)
			total_buckets += 1
		}
	}
	bucket_of := make([]i32, n, context.temp_allocator)
	bcounts := make([]int, total_buckets + 1, context.temp_allocator)
	for nd, i in s.nodes {
		r := root_of[i]
		bk := r >= 0 ? doc_bucket[r] : ent_bucket[u8(nd.kind)]
		bucket_of[i] = bk
		bcounts[int(bk) + 1] += 1
	}
	for i in 1 ..< len(bcounts) do bcounts[i] += bcounts[i - 1]
	bcursors := make([]int, total_buckets, context.temp_allocator)
	copy(bcursors, bcounts[:total_buckets])
	order := make([]int, n, context.temp_allocator)
	for i in 0 ..< n {
		bk := bucket_of[i]
		order[bcursors[bk]] = i
		bcursors[bk] += 1
	}

	// bricks: runs of equal bucket, split at NODES_PER_BRICK
	Brick :: struct {
		first, count: int,
	}
	bricks := make([dynamic]Brick, 0, total_buckets + 4, context.temp_allocator)
	for bk in 0 ..< total_buckets {
		first, end := bcounts[bk], bcounts[bk + 1]
		for at := first; at < end; at += gr.NODES_PER_BRICK {
			append(&bricks, Brick{at, min(gr.NODES_PER_BRICK, end - at)})
		}
	}
	brick_of := make([]u32, n, context.temp_allocator)
	local_of := make([]u16, n, context.temp_allocator)
	for b, bi in bricks {
		for k in 0 ..< b.count {
			slot := order[b.first + k]
			brick_of[slot] = u32(bi)
			local_of[slot] = u16(k)
		}
	}

	metas := make([]gr.Brick_Meta, len(bricks), context.temp_allocator)
	world_lo := v3{max(f32), max(f32), max(f32)}
	world_hi := v3{min(f32), min(f32), min(f32)}

	// Pass 1: compute edge partition counts so we know exact file size & write directly into archive_buf (zero double-copy).
	intra_counts := make([]u32, len(bricks), context.temp_allocator)
	intra_total := 0
	cross_total := 0
	for e in s.edges {
		ba, bb := brick_of[e.src], brick_of[e.dst]
		if ba == bb && intra_counts[ba] < gr.EDGES_PER_BRICK_CAP {
			intra_counts[ba] += 1
			intra_total += 1
		} else {
			cross_total += 1
		}
	}

	bricks_off := gr.align64(gr.ARCHIVE_HEADER_BYTES)
	brick_bytes := u64(len(metas)) * gr.BRICK_META_BYTES
	nodes_off := gr.align64(bricks_off + brick_bytes)
	node_bytes := u64(n) * gr.NODE_HOT_BYTES
	intra_off := gr.align64(nodes_off + node_bytes)
	edge_bytes := u64(intra_total) * gr.EDGE_HOT_BYTES
	cross_off := gr.align64(intra_off + edge_bytes)
	total := cross_off + u64(cross_total) * gr.CROSS_EDGE_HOT_BYTES

	if len(s.archive_buf) < int(total) do resize(&s.archive_buf, int(total))
	buf := s.archive_buf[:int(total)]
	hots := (cast([^]gr.Node_Hot)&buf[nodes_off])[:n]
	intra_edges := intra_total > 0 ? (cast([^]gr.Edge_Hot)&buf[intra_off])[:intra_total] : nil
	cross := cross_total > 0 ? (cast([^]gr.Cross_Edge_Hot)&buf[cross_off])[:cross_total] : nil

	Vote :: struct {
		color: u32,
		count: u32,
	}
	votes: [32]Vote
	if len(s.draw[space]) != n {
		delete(s.draw[space])
		s.draw[space] = make([]v3, n)
	}
	draw := s.draw[space]
	for b, bi in bricks {
		lo := v3{max(f32), max(f32), max(f32)}
		hi := v3{min(f32), min(f32), min(f32)}
		sum: v3
		n_votes := 0
		for k in 0 ..< b.count {
			slot := order[b.first + k]
			p := pos[slot]
			lo = {min(lo.x, p.x), min(lo.y, p.y), min(lo.z, p.z)}
			hi = {max(hi.x, p.x), max(hi.y, p.y), max(hi.z, p.z)}
			sum += p
			nd := s.nodes[slot]
			col := node_color(&s.palette, nd.kind, nd.faction)
			found := false
			for vi in 0 ..< n_votes {
				if votes[vi].color == col {
					votes[vi].count += 1
					found = true
					break
				}
			}
			if !found && n_votes < len(votes) {
				votes[n_votes] = Vote{col, 1}
				n_votes += 1
			}
		}
		pad: f32 = 0.05
		lo -= {pad, pad, pad}
		hi += {pad, pad, pad}
		centroid := sum / f32(b.count)
		ext := hi - lo
		radius := max(0.5 * math.sqrt(ext.x * ext.x + ext.y * ext.y + ext.z * ext.z), 0.5)
		best, best_n: u32 = 0x71817b, 0
		for vi in 0 ..< n_votes {
			v := votes[vi]
			if v.count > best_n || (v.count == best_n && v.color < best) {
				best, best_n = v.color, v.count
			}
		}
		bm := gr.Brick_Meta{
			aabb_min = lo, node_offset = u32(b.first), aabb_max = hi, node_count = u32(b.count),
			centroid = centroid, proxy_radius = radius, proxy_color = pack_color(best, 200),
		}
		metas[bi] = bm
		world_lo = {min(world_lo.x, lo.x), min(world_lo.y, lo.y), min(world_lo.z, lo.z)}
		world_hi = {max(world_hi.x, hi.x), max(world_hi.y, hi.y), max(world_hi.z, hi.z)}
		for k in 0 ..< b.count {
			slot := order[b.first + k]
			p := pos[slot]
			nd := s.nodes[slot]
			qr := u16(clamp((nd.radius - 0.08) / 6 * 65535, 0, 65535))
			nh := gr.Node_Hot{
				qx = quant(p.x, lo.x, hi.x), qy = quant(p.y, lo.y, hi.y), qz = quant(p.z, lo.z, hi.z),
				qrad = qr, color_rgba8 = pack_color(node_color(&s.palette, nd.kind, nd.faction)), kind_flags = u32(slot),
			}
			hots[b.first + k] = nh
			draw[slot] = gr.dequantize_position(bm, nh)
		}
	}

	intra_off_b := make([]u32, len(bricks), context.temp_allocator)
	running: u32 = 0
	for c, bi in intra_counts {
		metas[bi].edge_offset = running
		metas[bi].edge_count = c
		intra_off_b[bi] = running
		running += c
	}
	intra_cur := make([]u32, len(bricks), context.temp_allocator)
	cross_i := 0
	for e in s.edges {
		a, b := int(e.src), int(e.dst)
		// stronger than a 1x line: the host box-filters a 2x render, halving a 1-pixel line's coverage
		alpha := u32(clamp(160 + e.weight * 40, 160, 255))
		col := pack_color(s.palette.edge[e.family], alpha)
		ba, bb := brick_of[a], brick_of[b]
		if ba == bb && intra_cur[ba] < intra_counts[ba] {
			intra_edges[intra_off_b[ba] + intra_cur[ba]] = gr.Edge_Hot{local_of[a], local_of[b], col}
			intra_cur[ba] += 1
		} else {
			cross[cross_i] = gr.Cross_Edge_Hot{src_pos = draw[a], color_rgba8 = col, dst_pos = draw[b], width_flags = 1}
			cross_i += 1
		}
	}

	h := gr.Archive_Header{
		magic = gr.ARCHIVE_MAGIC, version = gr.ARCHIVE_VERSION, nodes_per_brick = gr.NODES_PER_BRICK,
		node_count = u64(n), intra_edge_count = u64(intra_total), cross_edge_count = u64(cross_total),
		brick_count = u32(len(metas)), world_min = world_lo, world_max = world_hi,
		bricks_offset = bricks_off, nodes_offset = nodes_off, intra_edges_offset = intra_off, cross_edges_offset = cross_off,
	}
	for axis in 0 ..< 3 do if h.world_max[axis] <= h.world_min[axis] do h.world_max[axis] = h.world_min[axis] + 1

	mem.copy(&buf[0], &h, gr.ARCHIVE_HEADER_BYTES)
	mem.copy(&buf[bricks_off], raw_data(metas), int(brick_bytes))
	digest_in := make([]u8, gr.ARCHIVE_HEADER_BYTES + int(brick_bytes), context.temp_allocator)
	copy(digest_in, buf[:gr.ARCHIVE_HEADER_BYTES])
	copy(digest_in[gr.ARCHIVE_HEADER_BYTES:], buf[bricks_off:bricks_off + brick_bytes])
	h.source_blake3 = sub.blake3_hash(digest_in)
	mem.copy(&buf[0], &h, gr.ARCHIVE_HEADER_BYTES)

	if !write_atomic(path, buf) do return {}, false
	return Archive_Info{total, u32(len(metas)), u64(intra_total), u64(cross_total), h.source_blake3}, true
}

@(private = "file")
write_atomic :: proc(path: string, data: []u8) -> bool {
	tmp := strings.concatenate({path, ".tmp"}, context.temp_allocator)
	f, err := os.open(tmp, {.Write, .Create, .Trunc})
	if err != nil do return false
	n, werr := os.write(f, data)
	os.close(f)
	if werr != nil || n != len(data) {
		_ = os.remove(tmp)
		return false
	}
	return os.rename(tmp, path) == nil
}
