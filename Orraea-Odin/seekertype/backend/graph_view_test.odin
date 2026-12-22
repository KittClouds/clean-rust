package seeker_backend

import "core:strings"
import "core:testing"
import core "../core"
import sc "../scene"

@(private = "file")
gv_tag :: proc(reg: ^core.Entity_Registry, kind: core.Entity_Kind, surface: string) {
	append(&reg.entities, core.Entity{kind = kind, surface = strings.clone(surface, reg.allocator)})
	reg.generation += 1
}

@(private = "file")
count_kind :: proc(s: ^sc.Scene, k: sc.Visual_Kind) -> (n: int) {
	for nd in s.nodes do if nd.kind == k do n += 1
	return
}

@(private = "file")
count_family :: proc(s: ^sc.Scene, f: sc.Edge_Family) -> (n: int) {
	for e in s.edges do if e.family == f do n += 1
	return
}

@(private = "file")
id_of :: proc(s: ^sc.Scene, ref: u64) -> u64 {
	for nd in s.nodes do if nd.ref == ref do return nd.stable_id
	return 0
}

@(test)
test_graph_view_filters_census_and_keeps_identity :: proc(t: ^testing.T) {
	reg: core.Entity_Registry
	core.registry_init(&reg)
	defer core.registry_destroy(&reg)
	gv_tag(&reg, .Character, "Mara")
	gv_tag(&reg, .Location, "Vellmoor")
	gv_tag(&reg, .Faction, "Lantern Guild")
	gv_tag(&reg, .Character, "Oren")
	b: Backend
	backend_init(&b)
	defer backend_destroy(&b)
	backend_put_note(&b, "Lantern Road.md", "Lantern Road", NOTE_A)
	backend_put_note(&b, "Vellmoor.md", "Vellmoor", NOTE_B)
	backend_sync_registry(&b, &reg)
	testing.expect(t, backend_commit(&b))
	testing.expect(t, backend_build_story(&b))
	testing.expect(t, backend_build_scene(&b, .Hybrid, false))
	s := &b.scene
	full_nodes, full_edges := len(s.nodes), len(s.edges)
	cen := b.census
	// the default view shows the full published topology, and the census agrees with it
	testing.expect_value(t, cen.visible_nodes, full_nodes)
	testing.expect_value(t, cen.nodes, full_nodes)
	testing.expect_value(t, cen.accepted, full_edges)
	testing.expect_value(t, cen.structure_nodes[.Documents], 2)
	testing.expect_value(t, cen.kind_nodes[.Character], 2)
	testing.expect_value(t, cen.relations[.Co_Occurrence], count_family(s, .Co_Occurrence))
	para0 := ref_make(REF_PARA, 0)
	mara := ref_make(REF_ENTITY, 0)
	para_id, mara_id := id_of(s, para0), id_of(s, mara)
	testing.expect(t, para_id != 0 && mara_id != 0)

	// Overview drops paragraphs (and their mention edges); hiding chapters keeps paragraph ids
	v := b.view
	graph_view_toggle_detail(&v)
	testing.expect(t, !graph_view_detail(v))
	testing.expect(t, backend_set_view(&b, v))
	testing.expect(t, backend_needs_refresh(&b))
	testing.expect(t, backend_build_scene(&b, .Hybrid, false))
	testing.expect_value(t, count_kind(s, .Paragraph), 0)
	testing.expect_value(t, count_family(s, .Observation), 0)
	testing.expect_value(t, b.census.nodes, cen.nodes) // the census still counts what is hidden
	graph_view_toggle_detail(&v)
	graph_view_toggle_structure(&v, .Chapters)
	testing.expect(t, backend_set_view(&b, v))
	testing.expect(t, backend_build_scene(&b, .Hybrid, false))
	testing.expect_value(t, count_kind(s, .Chapter), 0)
	testing.expect_value(t, id_of(s, para0), para_id)
	testing.expect_value(t, id_of(s, mara), mara_id)

	// entity kinds, relation families and the Accepted review mask
	v = graph_view_default()
	v.entity_kinds -= {.Character}
	v.relations -= {.Structural}
	testing.expect(t, backend_set_view(&b, v))
	testing.expect(t, backend_build_scene(&b, .Hybrid, false))
	testing.expect_value(t, id_of(s, mara), 0)
	testing.expect_value(t, count_family(s, .Structural), 0)
	testing.expect(t, count_family(s, .Observation) > 0)
	v.reviews = {}
	testing.expect(t, !backend_set_view(&b, v)) // an empty review selection is refused
	v.reviews = {.Proposed}
	testing.expect(t, backend_set_view(&b, v))
	testing.expect(t, backend_build_scene(&b, .Hybrid, false))
	testing.expect_value(t, count_family(s, .Co_Occurrence) + count_family(s, .Structural) + count_family(s, .Observation), 0)
	testing.expect(t, count_family(s, .Proposed) > 0) // the review list was rebuilt for them
	testing.expect(t, b.census.proposed > count_family(s, .Proposed)) // characters are still hidden

	// ENTITIES surface: only entities; NOTE scope: one note's nodes and the entities it names
	v = graph_view_default()
	v.surface = .Entities
	testing.expect(t, backend_set_view(&b, v))
	testing.expect(t, backend_build_scene(&b, .Hybrid, false))
	testing.expect_value(t, count_kind(s, .Document) + count_kind(s, .Chapter) + count_kind(s, .Paragraph), 0)
	testing.expect_value(t, len(s.nodes), 4)
	v = graph_view_default()
	v.scope = .Note
	v.scope_part = b.notes[1].part_id // Vellmoor.md
	testing.expect(t, backend_set_view(&b, v))
	testing.expect(t, backend_build_scene(&b, .Hybrid, false))
	testing.expect_value(t, count_kind(s, .Document), 1)
	testing.expect_value(t, id_of(s, mara), 0) // Mara is not named in that note

	// style file round trip: view and palette
	v = graph_view_default()
	v.canvas = .Grid
	v.facts = {.Causal}
	v.relations -= {.Temporal}
	pal := sc.palette_default()
	pal.node[.Characters] = 0x123456
	pal.edge[.Accepted] = 0xabcdef
	sb := strings.builder_make(context.temp_allocator)
	graph_style_serialize(v, &pal, &sb)
	v2: Graph_View
	p2: sc.Palette
	graph_style_parse(strings.to_string(sb), &v2, &p2)
	testing.expect(t, v2 == v)
	testing.expect(t, p2 == pal)
	v3 := graph_view_default()
	graph_style_parse("not a style file", &v3, &p2)
	testing.expect(t, v3 == graph_view_default())
}
