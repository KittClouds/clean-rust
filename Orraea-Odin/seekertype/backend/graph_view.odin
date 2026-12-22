package seeker_backend

// What the atlas shows (R08 GraphViewState, narrowed to what SeekerType compiles).
//
// The renderer is frozen and draws every node and edge in the archive it streams, so the
// view is applied when the scene is built: hidden nodes and edges never reach PHXG2.
// Stable ids do not depend on the view (a hidden chapter still names its paragraphs), so a
// node keeps its identity, and its pinned torus position, across filter changes.
//
// Graph_Census counts the full, unfiltered topology the backend could publish; the Style
// Hub shows it beside the toggles so a hidden lane still reports what it holds.

import "core:os"
import "core:strconv"
import "core:strings"
import core "../core"
import sc "../scene"

Graph_Surface :: enum u8 {Entities, Atlas}
Graph_Canvas :: enum u8 {Ink, Grid}
Graph_Scope :: enum u8 {Global, Narrative, Note, Compare}
Graph_Lane :: enum u8 {Entities, Structure, Facts, Discourse}
Structure_Product :: enum u8 {Documents, Episodes, Chapters, Paragraphs, Sentences, Chunks, Evidence}
Fact_Product :: enum u8 {Events, Relationships, Temporal, Causal, Memory_State}
Discourse_Product :: enum u8 {Identity, Context_Evidence}
Review_Kind :: enum u8 {Accepted, Proposed}

// The ten relation families R08 filters on (Accepted/Proposed are review states, not relations).
RELATION_FAMILIES :: bit_set[sc.Edge_Family]{
	.Co_Occurrence, .Observation, .Communication, .Causal, .Temporal,
	.Structural, .Identity, .Relationship, .Event, .Memory_State,
}

GRAPH_SURFACE_NAMES := [Graph_Surface]string{.Entities = "ENTITIES", .Atlas = "ATLAS"}
GRAPH_SCOPE_NAMES := [Graph_Scope]string{.Global = "GLOBAL", .Narrative = "NARRATIVE", .Note = "NOTE", .Compare = "COMPARE"}
GRAPH_LANE_NAMES := [Graph_Lane]string{.Entities = "ENTITIES", .Structure = "STRUCTURE", .Facts = "FACTS", .Discourse = "DISCOURSE"}
STRUCTURE_NAMES := [Structure_Product]string{
	.Documents = "DOCUMENTS", .Episodes = "EPISODES", .Chapters = "CHAPTERS", .Paragraphs = "PARAGRAPHS",
	.Sentences = "SENTENCES", .Chunks = "CHUNKS", .Evidence = "EVIDENCE",
}
FACT_NAMES := [Fact_Product]string{
	.Events = "EVENTS", .Relationships = "RELATIONSHIPS", .Temporal = "TEMPORAL", .Causal = "CAUSAL", .Memory_State = "MEMORY / STATE",
}
DISCOURSE_NAMES := [Discourse_Product]string{.Identity = "IDENTITY", .Context_Evidence = "CONTEXT EVIDENCE"}
// R08 relation popover labels
RELATION_NAMES := [sc.Edge_Family]string{
	.Co_Occurrence = "Co-occurrence", .Observation = "Observation", .Communication = "Communication",
	.Causal = "Causal", .Temporal = "Temporal", .Structural = "Structural", .Identity = "Identity",
	.Relationship = "Relationship", .Event = "Event", .Memory_State = "Memory/state",
	.Accepted = "Accepted", .Proposed = "Proposed",
}

Graph_View :: struct {
	surface:      Graph_Surface,
	canvas:       Graph_Canvas,
	scope:        Graph_Scope,
	lanes:        bit_set[Graph_Lane],
	structure:    bit_set[Structure_Product],
	facts:        bit_set[Fact_Product],
	discourse:    bit_set[Discourse_Product],
	entity_kinds: bit_set[core.Entity_Kind],
	relations:    bit_set[sc.Edge_Family],
	reviews:      bit_set[Review_Kind],
	scope_part:   u32, // the note NOTE scope keeps (Note_Source.part_id); 0 = none open
}

graph_view_default :: proc() -> Graph_View {
	return Graph_View{
		surface = .Atlas, canvas = .Ink, scope = .Global,
		lanes = ~bit_set[Graph_Lane]{}, structure = ~bit_set[Structure_Product]{},
		facts = ~bit_set[Fact_Product]{}, discourse = ~bit_set[Discourse_Product]{},
		entity_kinds = ~bit_set[core.Entity_Kind]{}, relations = RELATION_FAMILIES,
		reviews = {.Accepted},
	}
}

// R08 refuses an empty selection: some lane, entity kind, relation and review stays on.
graph_view_valid :: proc(v: Graph_View) -> bool {
	return v.lanes != {} && v.entity_kinds != {} && v.relations & RELATION_FAMILIES != {} && v.reviews != {}
}

// Applies a view change through the validity rule; returns whether it changed anything.
backend_set_view :: proc(b: ^Backend, next: Graph_View) -> bool {
	if !graph_view_valid(next) || next == b.view do return false
	b.view = next
	b.view_dirty = true
	return true
}

// Broad lane toggle (R08 toggle_family): switching a lane on with no product selected
// selects all of its products, so a lane is never "on" yet empty.
graph_view_toggle_lane :: proc(v: ^Graph_View, l: Graph_Lane) {
	if l in v.lanes {
		v.lanes -= {l}
		return
	}
	v.lanes += {l}
	switch l {
	case .Entities:
	case .Structure: if v.structure == {} do v.structure = ~bit_set[Structure_Product]{}
	case .Facts:     if v.facts == {} do v.facts = ~bit_set[Fact_Product]{}
	case .Discourse: if v.discourse == {} do v.discourse = ~bit_set[Discourse_Product]{}
	}
}

// Product toggles keep the broad lane coupled (R08 toggle_topology_family).
graph_view_toggle_structure :: proc(v: ^Graph_View, p: Structure_Product) {
	v.structure ~= {p}
	if p in v.structure do v.lanes += {.Structure}
	else if v.structure == {} do v.lanes -= {.Structure}
}
graph_view_toggle_fact :: proc(v: ^Graph_View, p: Fact_Product) {
	v.facts ~= {p}
	if p in v.facts do v.lanes += {.Facts}
	else if v.facts == {} do v.lanes -= {.Facts}
}
graph_view_toggle_discourse :: proc(v: ^Graph_View, p: Discourse_Product) {
	v.discourse ~= {p}
	if p in v.discourse do v.lanes += {.Discourse}
	else if v.discourse == {} do v.lanes -= {.Discourse}
}

// "Full detail" / "Overview" (R08 toggle_document_detail): paragraphs and sentences together.
graph_view_detail :: proc(v: Graph_View) -> bool {
	return v.structure & {.Paragraphs, .Sentences} != {}
}
graph_view_toggle_detail :: proc(v: ^Graph_View) {
	show := !graph_view_detail(v^)
	for p in ([]Structure_Product{.Paragraphs, .Sentences}) {
		if (p in v.structure) != show do graph_view_toggle_structure(v, p)
	}
}

Graph_Census :: struct {
	nodes, edges:     int,
	lane_nodes:       [Graph_Lane]int,
	lane_edges:       [Graph_Lane]int,
	kind_nodes:       [core.Entity_Kind]int,
	kind_edges:       [core.Entity_Kind]int, // entity-to-entity edges touching the kind
	structure_nodes:  [Structure_Product]int,
	structure_edges:  [Structure_Product]int,
	relations:        [sc.Edge_Family]int,
	accepted:         int,
	proposed:         int,
	visible_nodes:    int,
	visible_edges:    int,
}

// ------------------------------------------------------------------ persistence

// One line per setting, "view key value". Unknown or malformed lines are ignored, so an
// older or newer file never blocks the atlas.
graph_style_serialize :: proc(v: Graph_View, p: ^sc.Palette, sb: ^strings.Builder) {
	strings.write_string(sb, "SEEKERTYPE-GRAPH-STYLE 1\n")
	w :: proc(sb: ^strings.Builder, k: string, x: u64) {
		strings.write_string(sb, "view ")
		strings.write_string(sb, k)
		strings.write_byte(sb, ' ')
		strings.write_u64(sb, x)
		strings.write_byte(sb, '\n')
	}
	w(sb, "surface", u64(v.surface))
	w(sb, "canvas", u64(v.canvas))
	w(sb, "scope", u64(v.scope))
	w(sb, "lanes", u64(transmute(u8)v.lanes))
	w(sb, "structure", u64(transmute(u8)v.structure))
	w(sb, "facts", u64(transmute(u8)v.facts))
	w(sb, "discourse", u64(transmute(u8)v.discourse))
	w(sb, "kinds", u64(transmute(u8)v.entity_kinds))
	w(sb, "relations", u64(transmute(u16)v.relations))
	w(sb, "reviews", u64(transmute(u8)v.reviews))
	for c, k in p.node {
		strings.write_string(sb, "node ")
		strings.write_string(sb, sc.COLOR_KEY_IDS[k])
		strings.write_byte(sb, ' ')
		strings.write_u64(sb, u64(c), 16)
		strings.write_byte(sb, '\n')
	}
	for c, f in p.edge {
		strings.write_string(sb, "edge ")
		strings.write_u64(sb, u64(f))
		strings.write_byte(sb, ' ')
		strings.write_u64(sb, u64(c), 16)
		strings.write_byte(sb, '\n')
	}
}

graph_style_parse :: proc(data: string, v: ^Graph_View, p: ^sc.Palette) {
	next := graph_view_default()
	pal := sc.palette_default()
	s := data
	if !strings.has_prefix(s, "SEEKERTYPE-GRAPH-STYLE 1") do return
	for line in strings.split_lines_iterator(&s) {
		parts := strings.fields(line, context.temp_allocator)
		if len(parts) != 3 do continue
		switch parts[0] {
		case "view":
			x, ok := strconv.parse_u64(parts[2])
			if !ok do continue
			switch parts[1] {
			case "surface":   if x < len(Graph_Surface) do next.surface = Graph_Surface(x)
			case "canvas":    if x < len(Graph_Canvas) do next.canvas = Graph_Canvas(x)
			case "scope":     if x < len(Graph_Scope) do next.scope = Graph_Scope(x)
			case "lanes":     next.lanes = transmute(bit_set[Graph_Lane])u8(x) & ~bit_set[Graph_Lane]{}
			case "structure": next.structure = transmute(bit_set[Structure_Product])u8(x) & ~bit_set[Structure_Product]{}
			case "facts":     next.facts = transmute(bit_set[Fact_Product])u8(x) & ~bit_set[Fact_Product]{}
			case "discourse": next.discourse = transmute(bit_set[Discourse_Product])u8(x) & ~bit_set[Discourse_Product]{}
			case "kinds":     next.entity_kinds = transmute(bit_set[core.Entity_Kind])u8(x) & ~bit_set[core.Entity_Kind]{}
			case "relations": next.relations = transmute(bit_set[sc.Edge_Family])u16(x) & RELATION_FAMILIES
			case "reviews":   next.reviews = transmute(bit_set[Review_Kind])u8(x) & ~bit_set[Review_Kind]{}
			}
		case "node":
			c, ok := strconv.parse_u64(parts[2], 16)
			if !ok || c > 0xffffff do continue
			for id, k in sc.COLOR_KEY_IDS do if id == parts[1] do pal.node[k] = u32(c)
		case "edge":
			f, ok1 := strconv.parse_u64(parts[1])
			c, ok2 := strconv.parse_u64(parts[2], 16)
			if !ok1 || !ok2 || f >= len(sc.Edge_Family) || c > 0xffffff do continue
			pal.edge[sc.Edge_Family(f)] = u32(c)
		}
	}
	if graph_view_valid(next) do v^ = next
	p^ = pal
}

STYLE_NAME :: "graph-style.txt"

// Reads <meta_dir>/graph-style.txt into the view and the scene palette (defaults if absent).
graph_style_open :: proc(b: ^Backend, meta_dir: string) {
	delete(b.style_path)
	b.style_path = strings.concatenate({meta_dir, "\\", STYLE_NAME})
	data, err := os.read_entire_file(b.style_path, context.temp_allocator)
	if err != nil do return
	part := b.view.scope_part
	graph_style_parse(string(data), &b.view, &b.scene.palette)
	b.view.scope_part = part
	b.view_dirty = true
}

// Writes the style file atomically (temp, sync, rename).
graph_style_save :: proc(b: ^Backend) -> bool {
	if b.style_path == "" do return false
	sb := strings.builder_make(context.temp_allocator)
	graph_style_serialize(b.view, &b.scene.palette, &sb)
	return core.write_atomic(b.style_path, transmute([]u8)strings.to_string(sb))
}

// Palette edits change colours written into PHXG2, so the scene is rebuilt.
backend_set_color :: proc(b: ^Backend, key: sc.Color_Key, rgb: u32) {
	if b.scene.palette.node[key] == rgb do return
	b.scene.palette.node[key] = rgb
	b.view_dirty = true
}
backend_set_edge_color :: proc(b: ^Backend, f: sc.Edge_Family, rgb: u32) {
	if b.scene.palette.edge[f] == rgb do return
	b.scene.palette.edge[f] = rgb
	b.view_dirty = true
}
