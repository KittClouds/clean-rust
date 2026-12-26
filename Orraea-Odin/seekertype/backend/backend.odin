package seeker_backend

// SeekerType's backend: the frozen ORRÆA Odin stack used in-process, read-only.
//
//   notes + entity registry ──▶ pharos-ingest coordinator (Source_Table, structural substrate,
//   Pharos Eyes scan, Pharos Graph projection, EBR cohort publication)
//   cohort ──▶ Story (documents, chapters, paragraphs, mentions with evidence handles)
//   Story ──▶ seeker_scene (six R08 spaces, PHXG2 archives for graph-render-v2)
//   query ──▶ syve-bridge (Ring 2 lexical index over the same Source_Table, span refinement)
//
// Nothing here edits a frozen package. Untagging an entity flips a tombstone bit in
// retired_entity_bitset (< 1 ms, zero coordinator rebuild) and hides it and its mentions
// across Story, Scene, Evidence and UI immediately; background compaction rebuilds the
// coordinator only when retired slots accumulate and the host is idle.

import "core:math"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"
import core "../core"
import sc "../scene"
import ing "../../pharos-ingest/src"
import sub "../../pharos-substrate/src"
import eye "../../pharos-eyes/src"
import grp "../../pharos-graph/src"
import br "../../syve-bridge/src"

ACL :: u64(1)
AUTHORITY_NS :: u32(0x5345_4b52) // "SEKR"
MENTION_EDGE_KIND :: u16(4)
SEARCH_K :: 24

Note_Source :: struct {
	rel:     string, // owned
	title:   string, // owned
	part_id: u32,
	digest:  [32]u8,
	bytes:   int,
	rev:     sub.Rev_Id,
	gone:    bool, // deleted from the workspace: empty text, hidden from listings
}

Entity_Ref :: struct {
	id:              u64,
	kind:            core.Entity_Kind,
	surface:         string, // owned
	label:           string, // owned
	mentions:        u32,    // active across the workspace (0 while retired)
	unique_mentions: u32,    // active certain mentions (0 while retired)
	notes:           u32,    // active distinct notes mentioning it (0 while retired)
}

Story_Chapter :: struct {
	part:       u32,
	title:      string, // view into the source table bytes of the current revision
	start, end: u32,
	paras:      [2]u32,
}

Story_Para :: struct {
	part:       u32,
	chapter:    i32,
	start, end: u32,
	tokens:     u32,
	dialogue:   bool,
	heading:    bool, // the substrate paragraph is a Markdown heading line
	mentions:   [2]u32,
	node:       u32,
}

Story_Mention :: struct {
	entity:     i32,
	part:       u32,
	para:       i32,
	start, end: u32,
	unique:     bool,
}

Stats :: struct {
	applies:          u64,
	rebuilds:         u64,
	compacts:         u64,
	last_apply_ms:    f64,
	last_story_ms:    f64,
	last_compile_ms:  f64,
	last_archive_ms:  f64,
	last_search_ms:   f64,
	last_compact_ms:  f64,
	last_untag_ms:    f64,
	index_build_ms:   f64,
	dirty_parts:      u32,
	noop_parts:       u32,
	untouched_parts:  u32,
	reused_prefix:    u32,
	reused_suffix:    u32,
	eye_reused:       bool,
	live_nodes:       u32,
	live_edges:       u32,
	retired_entities: int,
	revisions:        int,
	arena_bytes:      int,
	error:            ing.Pipeline_State_Error,
	meta:             ing.Coherent_Cohort_Pointer,
	archive_bytes:    [sc.Space]u64,
	archive_digest:   [sc.Space][32]u8,
	archive_ok:       [sc.Space]bool,
	archive_gen:      [sc.Space]u64, // scene generation each archive was written from
}

Search_Hit :: struct {
	note:       int,
	score:      f32,
	start, end: u32,
	paragraph:  bool,
	excerpt:    string, // view into the source table
}

Cached_Chapter :: struct {
	title_rng:   [2]u32,
	label_rng:   [2]u32,
	start, end:  u32,
	paras_local: [2]u32,
}

Cached_Para :: struct {
	chapter_local:  i32,
	start, end:     u32,
	tokens:         u32,
	dialogue:       bool,
	heading:        bool,
	excerpt_rng:    [2]u32,
	mentions_local: [2]u32,
}

Cached_Mention :: struct {
	entity:     i32,
	para_local: i32,
	start, end: u32,
	unique:     bool,
}

Cached_Ent_Count :: struct {
	entity:   i32,
	mentions: u32,
	unique:   u32,
}

Cached_Obs_Edge :: struct {
	para_local: i32,
	entity:     i32,
	weight:     f32,
}

Cached_Co_Pair :: struct {
	key:    u64,
	weight: f32,
}

Part_Story_Cache :: struct {
	valid:        bool,
	rev_id:       sub.Rev_Id,
	text:         [dynamic]u8,
	chapters:     [dynamic]Cached_Chapter,
	paras:        [dynamic]Cached_Para,
	mentions:     [dynamic]Cached_Mention,
	ent_counts:   [dynamic]Cached_Ent_Count,
	obs_edges:    [dynamic]Cached_Obs_Edge,
	co_pairs:     [dynamic]Cached_Co_Pair,
	ch_base:      int,
	para_base:    int,
	mention_base: int,
}

Backend :: struct {
	coord:                  ^ing.Ingest_Coordinator,
	notes:                  [dynamic]Note_Source,
	entities:               [dynamic]Entity_Ref,
	retired_entity_bitset:  [dynamic]u64, // 1 bit per slot in entities: 1 = retired/hidden
	retired_count:          int,
	retired_dirty:          bool,
	toggled_entities:       [dynamic]int, // slots flipped 1 -> 0 awaiting count restore
	active_mentions:        int,
	active_unique_mentions: int,
	entity_slot:            map[u64]int, // entity node stable id -> index in entities
	coord_epoch:            u64, // bumped whenever b.coord is replaced; review caches key on it
	node_ids:               map[u64]u64, // REF_DOC/REF_ENTITY ref -> published Pharos stable id
	pending_src:            [dynamic]ing.Source_Mutation,
	pending_text:           [dynamic][]u8,
	pending_ent:            [dynamic]ing.Entity_Mutation,
	rebuild:                bool,
	chapters:               [dynamic]Story_Chapter,
	paras:                  [dynamic]Story_Para,
	mentions:               [dynamic]Story_Mention,
	part_cache:             [dynamic]Part_Story_Cache,
	co_map:                 map[u64]f32,
	co_keys:                [dynamic]u64,
	co_keys_dirty:          bool,
	story_dirty_parts:      map[u32]bool,
	story_full_dirty:       bool,
	story_entities_grew:    bool,
	scene:                  sc.Scene,
	story_cohort:           u64,
	stats:                  Stats,
	bridge:                 br.Bridge_Index,
	bws:                    br.Bridge_Workspace,
	bridge_ok:              bool,
	bridge_cohort:          u64,
	hits:                   [dynamic]Search_Hit,
	review:                 Review,
	view:                   Graph_View,
	view_dirty:             bool,
	census:                 Graph_Census,
	style_path:             string, // owned; <ws>/.seekertype/graph-style.txt, empty = not saved
}

backend_init :: proc(b: ^Backend) {
	b.coord = ing.ingest_init(.Pharos_Unicode_V3)
		b.coord_epoch += 1
	b.notes = make([dynamic]Note_Source, 0, 32)
	b.entities = make([dynamic]Entity_Ref, 0, 32)
	b.retired_entity_bitset = make([dynamic]u64, 0, 4)
	b.toggled_entities = make([dynamic]int, 0, 8)
	b.entity_slot = make(map[u64]int, 64)
	b.node_ids = make(map[u64]u64, 64)
	b.chapters = make([dynamic]Story_Chapter, 0, 32)
	b.paras = make([dynamic]Story_Para, 0, 256)
	b.mentions = make([dynamic]Story_Mention, 0, 256)
	b.part_cache = make([dynamic]Part_Story_Cache, 0, 32)
	b.co_map = make(map[u64]f32, 16384)
	b.co_keys = make([dynamic]u64, 0, 16384)
	b.co_keys_dirty = true
	b.story_dirty_parts = make(map[u32]bool, 16)
	b.story_full_dirty = true
	b.hits = make([dynamic]Search_Hit, 0, SEARCH_K)
	sc.scene_init(&b.scene)
	review_init(&b.review)
	b.view = graph_view_default()
}

@(private = "file")
part_cache_destroy :: proc(pc: ^Part_Story_Cache) {
	delete(pc.text)
	delete(pc.chapters)
	delete(pc.paras)
	delete(pc.mentions)
	delete(pc.ent_counts)
	delete(pc.obs_edges)
	delete(pc.co_pairs)
	pc^ = {}
}

backend_destroy :: proc(b: ^Backend) {
	delete(b.style_path)
	review_destroy(&b.review)
	if b.coord != nil do ing.ingest_destroy(b.coord)
	for n in b.notes {
		delete(n.rel)
		delete(n.title)
	}
	delete(b.notes)
	for e in b.entities {
		delete(e.surface)
		delete(e.label)
	}
	delete(b.entities)
	delete(b.retired_entity_bitset)
	delete(b.toggled_entities)
	delete(b.entity_slot)
	delete(b.node_ids)
	for t in b.pending_text do delete(t)
	delete(b.pending_text)
	delete(b.pending_src)
	delete(b.pending_ent)
	delete(b.chapters)
	delete(b.paras)
	delete(b.mentions)
	for &pc in b.part_cache do part_cache_destroy(&pc)
	delete(b.part_cache)
	delete(b.co_map)
	delete(b.co_keys)
	delete(b.story_dirty_parts)
	delete(b.hits)
	if b.bridge_ok {
		br.bridge_index_destroy(&b.bridge)
		br.bridge_workspace_destroy(&b.bws)
	}
	sc.scene_destroy(&b.scene)
	b^ = {}
}

// ------------------------------------------------------------------ tombstone overlay

entity_is_retired :: #force_inline proc "contextless" (b: ^Backend, ei: int) -> bool {
	if ei < 0 do return true
	w := ei >> 6
	if w >= len(b.retired_entity_bitset) do return false
	return (b.retired_entity_bitset[w] & (u64(1) << u64(ei & 63))) != 0
}

@(private = "file")
set_retired_bit :: proc(b: ^Backend, ei: int, retired: bool) {
	w := ei >> 6
	if w >= len(b.retired_entity_bitset) do resize(&b.retired_entity_bitset, w + 1)
	mask := u64(1) << u64(ei & 63)
	if retired do b.retired_entity_bitset[w] |= mask
	else do b.retired_entity_bitset[w] &= ~mask
}

backend_active_entities :: #force_inline proc "contextless" (b: ^Backend) -> int {
	return max(len(b.entities) - b.retired_count, 0)
}

// The source table keeps the full text of every saved revision; only a rebuild lets go of the replaced ones.
SPARE_TEXT :: 16 << 20

backend_text_grown :: proc "contextless" (b: ^Backend) -> bool {
	if b.coord == nil do return false
	live := 0
	for n in b.notes do live += n.bytes
	return len(b.coord.sources.blob_arena) > 2 * live + SPARE_TEXT
}

backend_should_compact :: proc "contextless" (b: ^Backend) -> bool {
	if backend_text_grown(b) do return true
	if b.retired_count <= 0 do return false
	return b.retired_count * 5 >= max(len(b.entities), 1) || b.retired_count >= 32
}

backend_needs_refresh :: #force_inline proc(b: ^Backend) -> bool {
	return backend_pending(b) || b.retired_dirty || b.review.scene_dirty || b.view_dirty || (review_wanted(b) && b.review.stale)
}

// Stable authority identity for a tagged entity: kind + exact surface.
entity_id :: proc(kind: core.Entity_Kind, surface: string) -> u64 {
	h: u64 = 0xcbf2_9ce4_8422_2325
	h = (h ~ u64(kind)) * 0x100_0000_01b3
	for c in transmute([]u8)surface do h = (h ~ u64(c)) * 0x100_0000_01b3
	return h & 0x7fff_ffff_ffff_ffff | 1
}

@(private)
eye_kind :: proc(k: core.Entity_Kind) -> eye.Entity_Kind {
	switch k {
	case .Character: return .Character
	case .Location:  return .Location
	case .NPC:       return .Npc
	case .Faction:   return .Faction
	case .Event:     return .Event
	case .Concept, .Custom: return .Unknown
	}
	return .Unknown
}

visual_kind :: proc(k: core.Entity_Kind) -> sc.Visual_Kind {
	switch k {
	case .Character: return .Entity_Character
	case .Location:  return .Entity_Location
	case .NPC:       return .Entity_Npc
	case .Faction:   return .Entity_Network
	case .Event:     return .Entity_Event
	case .Concept:   return .Entity_Concept
	case .Custom:    return .Entity_Other
	}
	return .Entity_Other
}

// Mirrors the host registry into the Pharos authority registry. New tags become entity
// mutations; removed tags flip a tombstone bit in retired_entity_bitset in O(1) without
// rebuilding the coordinator, and re-tagging a retired entity clears its bit immediately.
backend_sync_registry :: proc(b: ^Backend, reg: ^core.Entity_Registry) {
	t0 := time.tick_now()
	want := make(map[u64]int, len(reg.entities), context.temp_allocator)
	for e, i in reg.entities do want[entity_id(e.kind, e.surface)] = i
	toggled := false
	for &e, ei in b.entities {
		_, wanted := want[e.id]
		retired := entity_is_retired(b, ei)
		if !wanted && !retired {
			set_retired_bit(b, ei, true)
			b.retired_count += 1
			b.active_mentions -= int(e.mentions)
			b.active_unique_mentions -= int(e.unique_mentions)
			e.mentions = 0
			e.unique_mentions = 0
			e.notes = 0
			b.retired_dirty = true
			toggled = true
		} else if wanted && retired {
			set_retired_bit(b, ei, false)
			b.retired_count -= 1
			append(&b.toggled_entities, ei)
			b.retired_dirty = true
			toggled = true
		}
	}
	have := make(map[u64]bool, len(b.entities), context.temp_allocator)
	for e in b.entities do have[e.id] = true
	for e in reg.entities {
		id := entity_id(e.kind, e.surface)
		if have[id] do continue
		have[id] = true
		ei := len(b.entities)
		ref := Entity_Ref{id = id, kind = e.kind, surface = strings.clone(e.surface), label = strings.clone(e.label)}
		append(&b.entities, ref)
		set_retired_bit(b, ei, false)
		append(&b.pending_ent, ing.Entity_Mutation{
			handle = eye.Entity_Handle{authority_ns = AUTHORITY_NS, entity_id = id, acl_mask = ACL, kind = eye_kind(e.kind), class_bit = eye.NO_CLASS_BIT},
			canonical_name = ref.surface,
		})
	}
	b.stats.retired_entities = b.retired_count
	if toggled do b.stats.last_untag_ms = time.duration_milliseconds(time.tick_since(t0))
}

// Rebuilds the coordinator to permanently drop retired entity tombstones and replaced note text.
backend_compact :: proc(b: ^Backend) -> bool {
	if b.retired_count <= 0 && !backend_text_grown(b) do return false
	t0 := time.tick_now()
	kept := make([dynamic]Entity_Ref, 0, len(b.entities) - b.retired_count)
	for e, ei in b.entities {
		if entity_is_retired(b, ei) {
			delete(e.surface)
			delete(e.label)
			continue
		}
		append(&kept, e)
	}
	delete(b.entities)
	b.entities = kept
	clear(&b.retired_entity_bitset)
	clear(&b.toggled_entities)
	b.retired_count = 0
	b.retired_dirty = false
	b.stats.retired_entities = 0
	b.rebuild = true
	ok := backend_commit(b)
	b.stats.compacts += 1
	b.stats.last_compact_ms = time.duration_milliseconds(time.tick_since(t0))
	return ok
}

note_index :: proc(b: ^Backend, rel: string) -> int {
	for n, i in b.notes do if n.rel == rel do return i
	return -1
}

// Queues the note's text as a new source revision (a no-op if the bytes are unchanged).
backend_put_note :: proc(b: ^Backend, rel, title, text: string) {
	i := note_index(b, rel)
	if i < 0 {
		append(&b.notes, Note_Source{rel = strings.clone(rel), title = strings.clone(title), part_id = u32(len(b.notes) + 1)})
		i = len(b.notes) - 1
	} else if b.notes[i].title != title {
		delete(b.notes[i].title)
		b.notes[i].title = strings.clone(title)
	}
	d := sub.blake3_hash(transmute([]u8)text)
	n := &b.notes[i]
	n.gone = false
	if n.rev != 0 && d == n.digest do return
	n.digest = d
	n.bytes = len(text)
	owned := make([]u8, len(text))
	copy(owned, text)
	append(&b.pending_text, owned)
	append(&b.pending_src, ing.Source_Mutation{
		part_id = n.part_id, source_id = sub.Source_Id(n.part_id), raw_bytes = owned, domain = .Narrative, acl_mask = ACL,
	})
}

// A renamed or moved note keeps its part (and so its graph identity): only its path and
// title change. Returns false when `from` is unknown or `to` is already a note.
backend_move_note :: proc(b: ^Backend, from, to, title: string) -> bool {
	i := note_index(b, from)
	if i < 0 || note_index(b, to) >= 0 do return false
	n := &b.notes[i]
	delete(n.rel)
	n.rel = strings.clone(to)
	delete(n.title)
	n.title = strings.clone(title)
	return true
}

// A deleted note: its text is withdrawn (its mentions leave the graph) and it is hidden
// from listings. Putting it again (a restore) brings it back under the same part.
backend_retire_note :: proc(b: ^Backend, rel: string) {
	i := note_index(b, rel)
	if i < 0 do return
	backend_put_note(b, rel, b.notes[i].title, "")
	b.notes[i].gone = true
}

backend_pending :: proc(b: ^Backend) -> bool {
	return b.rebuild || len(b.pending_src) > 0 || len(b.pending_ent) > 0
}

// Applies queued mutations as one cohort. Returns true when a new cohort was published.
backend_commit :: proc(b: ^Backend) -> bool {
	if !backend_pending(b) do return false
	t0 := time.tick_now()
	did_rebuild := b.rebuild
	ent_grew := len(b.pending_ent) > 0
	if b.rebuild {
		// re-seed every note's current bytes into a fresh coordinator
		texts := make([dynamic][]u8, 0, len(b.notes), context.temp_allocator)
		for &n in b.notes {
			queued := false
			for sm in b.pending_src do if sm.part_id == n.part_id do queued = true
			if queued || n.rev == 0 do continue
			bytes, ok := sub.source_get_bytes(&b.coord.sources, n.rev)
			if !ok do continue
			cp := make([]u8, len(bytes), context.temp_allocator)
			copy(cp, bytes)
			append(&texts, cp)
			append(&b.pending_src, ing.Source_Mutation{part_id = n.part_id, source_id = sub.Source_Id(n.part_id), raw_bytes = cp, domain = .Narrative, acl_mask = ACL})
		}
		ing.ingest_destroy(b.coord)
		b.coord = ing.ingest_init(.Pharos_Unicode_V3)
		b.coord_epoch += 1
		clear(&b.pending_ent) // every current active entity is re-admitted exactly once below
		for e, ei in b.entities {
			if entity_is_retired(b, ei) do continue
			append(&b.pending_ent, ing.Entity_Mutation{
				handle = eye.Entity_Handle{authority_ns = AUTHORITY_NS, entity_id = e.id, acl_mask = ACL, kind = eye_kind(e.kind), class_bit = eye.NO_CLASS_BIT},
				canonical_name = e.surface,
			})
		}
		b.rebuild = false
		b.stats.rebuilds += 1
	}
	plan, err := ing.ingest_apply_mutations(b.coord, b.pending_src[:], nil, b.pending_ent[:])
	b.stats.error = err
	b.stats.dirty_parts = u32(len(plan.dirty_partitions))
	b.stats.noop_parts = plan.noop_skipped
	b.stats.untouched_parts = b.coord.last_stats.untouched_partitions
	b.stats.reused_prefix = b.coord.last_stats.reused_prefix_sentences
	b.stats.reused_suffix = b.coord.last_stats.reused_suffix_sentences
	b.stats.eye_reused = b.coord.last_stats.eye1_reused
	if did_rebuild {
		b.story_full_dirty = true
		clear(&b.story_dirty_parts)
	} else {
		for pid in plan.dirty_partitions do b.story_dirty_parts[pid] = true
		if ent_grew do b.story_entities_grew = true
	}
	for &n in b.notes {
		if int(n.part_id) < len(b.coord.sources.current_by_src) do n.rev = b.coord.sources.current_by_src[n.part_id]
	}
	for t in b.pending_text do delete(t)
	clear(&b.pending_text)
	clear(&b.pending_src)
	clear(&b.pending_ent)
	b.stats.applies += 1
	b.stats.last_apply_ms = time.duration_milliseconds(time.tick_since(t0))
	return err == .Ok
}

// ------------------------------------------------------------------ story

@(private)
binding_handles :: proc(g: ^grp.Pharos_Graph, ce: grp.CSR_Edge, out: ^[dynamic]sub.Text_Handle) {
	clear(out)
	if ce.ev_off == grp.NONE_U32 do return
	if ce.flags & grp.EDGE_FLAG_MULTI_EV == 0 {
		if int(ce.ev_off) < len(g.bindings) do append(out, g.bindings[ce.ev_off].handle)
		return
	}
	if int(ce.ev_off) >= len(g.edge_ev_spans) do return
	span := g.edge_ev_spans[ce.ev_off]
	end := int(span.offset) + int(span.length)
	if end > len(g.ev_links) do return
	for bi in g.ev_links[span.offset:end] do if int(bi) < len(g.bindings) do append(out, g.bindings[bi].handle)
}

@(private = "file")
para_at_cached :: proc(paras: []Cached_Para, offset: u32) -> int {
	lo, hi := 0, len(paras)
	for lo < hi {
		mid := (lo + hi) / 2
		if paras[mid].end <= offset do lo = mid + 1
		else do hi = mid
	}
	if lo < len(paras) && paras[lo].start <= offset do return lo
	return -1
}

@(private = "file")
excerpt_trim :: proc(bytes: []u8, start, end: u32, limit := 64) -> string {
	if int(end) > len(bytes) || start >= end do return ""
	s := strings.trim_space(string(bytes[start:end]))
	s = strings.trim_left(s, "#>-*0123456789. ")
	if len(s) > limit {
		cut := limit
		for cut > 0 && (s[cut] & 0xC0) == 0x80 do cut -= 1
		s = s[:cut]
	}
	return s
}

// Label for a chapter with no title (the text before a note's first chapter heading):
// one line, markup stripped, never the note's own "# Title" line, cut at a word with "…".
untitled_chapter_label :: proc(bytes: []u8, start, end: u32, buf: []u8) -> string {
	if int(end) > len(bytes) || start >= end do return "Opening"
	rest := string(bytes[start:end])
	first := true
	for line in strings.split_lines_iterator(&rest) {
		l := strings.trim_space(line)
		if l == "" do continue
		is_title := first && strings.has_prefix(l, "# ")
		first = false
		if is_title do continue
		l = strings.trim_space(strings.trim_left(l, "#>-*+0123456789.) "))
		l, _ = strings.replace_all(l, "**", "", context.temp_allocator)
		l, _ = strings.replace_all(l, "__", "", context.temp_allocator)
		if l == "" do continue
		limit := len(buf) - 3 // room for "…"
		if len(l) <= limit {
			copy(buf, l)
			return string(buf[:len(l)])
		}
		cut := limit
		for cut > 0 && (l[cut] & 0xC0) == 0x80 do cut -= 1
		if sp := strings.last_index_byte(l[:cut], ' '); sp > limit / 2 do cut = sp
		n := copy(buf, strings.trim_right_space(l[:cut]))
		n += copy(buf[n:], "…")
		return string(buf[:n])
	}
	return "Opening"
}

@(private = "file")
append_text :: proc(buf: ^[dynamic]u8, s: string) -> [2]u32 {
	lo := u32(len(buf))
	if len(s) > 0 do append(buf, s)
	return {lo, u32(len(buf))}
}

@(private = "file")
apply_part_deltas :: proc(b: ^Backend, pc: ^Part_Story_Cache, sign: i32) {
	if !pc.valid do return
	for ec in pc.ent_counts {
		if entity_is_retired(b, int(ec.entity)) do continue
		e := &b.entities[ec.entity]
		if sign > 0 {
			e.mentions += ec.mentions
			e.unique_mentions += ec.unique
			e.notes += 1
			b.active_mentions += int(ec.mentions)
			b.active_unique_mentions += int(ec.unique)
		} else {
			e.mentions -= ec.mentions
			e.unique_mentions -= ec.unique
			e.notes -= 1
			b.active_mentions -= int(ec.mentions)
			b.active_unique_mentions -= int(ec.unique)
		}
	}
	for cp in pc.co_pairs {
		if sign > 0 {
			if _, exists := b.co_map[cp.key]; !exists do b.co_keys_dirty = true
			b.co_map[cp.key] += cp.weight
		} else {
			nw := b.co_map[cp.key] - cp.weight
			if nw <= 0 {
				delete_key(&b.co_map, cp.key)
				b.co_keys_dirty = true
			} else {
				b.co_map[cp.key] = nw
			}
		}
	}
}

@(private = "file")
Extract_Scratch :: struct {
	ent_map:  map[i32]Cached_Ent_Count,
	part_co:  map[u64]f32,
	seen:     [dynamic]struct{ent: i32, cnt: f32},
	handles:  [dynamic]sub.Text_Handle,
}

@(private = "file")
extract_part_story :: proc(
	b: ^Backend,
	pc: ^Part_Story_Cache,
	g: ^grp.Pharos_Graph,
	part_id: u32,
	roots: ^map[u32]u32,
	ents: ^map[u32]int,
	sc_tmp: ^Extract_Scratch,
) {
	clear(&pc.text)
	clear(&pc.chapters)
	clear(&pc.paras)
	clear(&pc.mentions)
	clear(&pc.ent_counts)
	clear(&pc.obs_edges)
	clear(&pc.co_pairs)
	pc.valid = false
	pc.rev_id = 0

	ps, ok := &b.coord.part_states[part_id]
	if !ok || !ps.has_substrate do return
	ss := &ps.struct_sub
	bytes, bok := sub.source_get_bytes(&b.coord.sources, ps.rev_id)
	if !bok do return
	pc.rev_id = ps.rev_id
	pc.valid = true

	reserve(&pc.chapters, len(ss.chapters))
	reserve(&pc.paras, len(ss.paragraphs))
	reserve(&pc.text, len(ss.paragraphs) * 64 + len(ss.chapters) * 32)

	for ci in 0 ..< len(ss.chapters) {
		c := ss.chapters[ci]
		th := c.title_handle
		title := ""
		if th.end_byte > th.start_byte && int(th.end_byte) <= len(bytes) do title = string(bytes[th.start_byte:th.end_byte])
		t_rng := append_text(&pc.text, title)
		lbl_buf: [64]u8
		lbl := title != "" ? title : untitled_chapter_label(bytes, c.handle.start_byte, c.handle.end_byte, lbl_buf[:])
		l_rng := title != "" ? t_rng : append_text(&pc.text, lbl)
		append(&pc.chapters, Cached_Chapter{
			title_rng = t_rng, label_rng = l_rng,
			start = c.handle.start_byte, end = c.handle.end_byte,
			paras_local = {c.paragraph_start, c.paragraph_end},
		})
	}
	for pi in 0 ..< len(ss.paragraphs) {
		p := ss.paragraphs[pi]
		chapter: i32 = -1
		if p.chapter_index != sub.UNSET_U32 && int(p.chapter_index) < len(ss.chapters) do chapter = i32(p.chapter_index)
		hs := int(p.handle.start_byte)
		for hs < int(p.handle.end_byte) && hs < len(bytes) && (bytes[hs] == ' ' || bytes[hs] == '\t') do hs += 1
		heading := hs < len(bytes) && bytes[hs] == '#'
		ex_rng := append_text(&pc.text, excerpt_trim(bytes, p.handle.start_byte, p.handle.end_byte, 64))
		append(&pc.paras, Cached_Para{
			chapter_local = chapter, start = p.handle.start_byte, end = p.handle.end_byte,
			tokens = p.token_count, dialogue = p.dialogue_hint != .None, heading = heading,
			excerpt_rng = ex_rng,
		})
	}

	root, rok := roots^[part_id]
	if !rok do return
	handles := &sc_tmp.handles
	take :: proc(pc: ^Part_Story_Cache, g: ^grp.Pharos_Graph, ce: grp.CSR_Edge, ps_rev: sub.Rev_Id, handles: ^[dynamic]sub.Text_Handle, ents: ^map[u32]int) {
		if ce.kind != MENTION_EDGE_KIND || grp.node_is_dead(g, ce.target) do return
		ei, eok := ents^[ce.target]
		if !eok do return
		binding_handles(g, ce, handles)
		unique := ce.certainty != .Candidate
		for h in handles {
			if h.rev_id != ps_rev do continue
			pi := para_at_cached(pc.paras[:], h.start_byte)
			append(&pc.mentions, Cached_Mention{
				entity = i32(ei), para_local = i32(pi),
				start = h.start_byte, end = h.end_byte, unique = unique,
			})
		}
	}
	if int(root) + 1 < len(g.out_offsets) {
		for eid in g.out_offsets[root] ..< g.out_offsets[root + 1] {
			if grp.bitset_get(g.base_edge_dead[:], eid) do continue
			take(pc, g, g.out_edges[eid], ps.rev_id, handles, ents)
		}
	}
	if int(root) < len(g.delta_out_head) {
		deid := g.delta_out_head[root]
		for deid != grp.NONE_U32 {
			de := g.delta_edges[deid]
			if !grp.bitset_get(g.delta_edge_dead[:], deid) do take(pc, g, de.edge, ps.rev_id, handles, ents)
			deid = de.next_out
		}
	}

	ms := pc.mentions[:]
	slice.sort_by(ms, proc(x, y: Cached_Mention) -> bool {
		if x.para_local != y.para_local do return x.para_local < y.para_local
		return x.start < y.start
	})

	clear(&sc_tmp.ent_map)
	clear(&sc_tmp.part_co)
	for m in ms {
		ec := sc_tmp.ent_map[m.entity]
		ec.entity = m.entity
		ec.mentions += 1
		if m.unique do ec.unique += 1
		sc_tmp.ent_map[m.entity] = ec
	}
	reserve(&pc.ent_counts, len(sc_tmp.ent_map))
	for _, ec in sc_tmp.ent_map do append(&pc.ent_counts, ec)

	for k := 0; k < len(ms); {
		j := k
		pl := ms[k].para_local
		for j < len(ms) && ms[j].para_local == pl do j += 1
		if pl >= 0 {
			pc.paras[pl].mentions_local = {u32(k), u32(j)}
			// Single-pass O(m * u) collapse that produces exact observation weights AND exact
			// legacy co-occurrence weights (when first seeing entity m at idx, add count of every
			// earlier distinct entity already seen before idx).
			clear(&sc_tmp.seen)
			for m in ms[k:j] {
				em := m.entity
				found := false
				for &s in sc_tmp.seen {
					if s.ent == em {
						s.cnt += 1
						found = true
						break
					}
				}
				if !found {
					for s in sc_tmp.seen {
						a, c := min(s.ent, em), max(s.ent, em)
						sc_tmp.part_co[u64(a) << 32 | u64(c)] += s.cnt
					}
					append(&sc_tmp.seen, struct{ent: i32, cnt: f32}{em, 1})
				}
			}
			for s in sc_tmp.seen {
				append(&pc.obs_edges, Cached_Obs_Edge{pl, s.ent, s.cnt})
			}
		}
		k = j
	}
	reserve(&pc.co_pairs, len(sc_tmp.part_co))
	for ck, cw in sc_tmp.part_co do append(&pc.co_pairs, Cached_Co_Pair{ck, cw})
}

@(private = "file")
write_part_flat :: proc(b: ^Backend, ni: int, ch_base, p_base, m_base: int) {
	pc := &b.part_cache[ni]
	part_id := b.notes[ni].part_id
	pc.ch_base = ch_base
	pc.para_base = p_base
	pc.mention_base = m_base
	if !pc.valid do return
	for c, ci in pc.chapters {
		b.chapters[ch_base + ci] = Story_Chapter{
			part = part_id,
			title = string(pc.text[c.title_rng[0]:c.title_rng[1]]),
			start = c.start, end = c.end,
			paras = {c.paras_local[0] + u32(p_base), c.paras_local[1] + u32(p_base)},
		}
	}
	for p, pi in pc.paras {
		ch := p.chapter_local >= 0 ? i32(ch_base) + p.chapter_local : -1
		mr := p.mentions_local
		if mr[1] > mr[0] do mr = {mr[0] + u32(m_base), mr[1] + u32(m_base)}
		b.paras[p_base + pi] = Story_Para{
			part = part_id, chapter = ch,
			start = p.start, end = p.end, tokens = p.tokens,
			dialogue = p.dialogue, heading = p.heading, mentions = mr,
		}
	}
	for m, mi in pc.mentions {
		b.mentions[m_base + mi] = Story_Mention{
			entity = m.entity, part = part_id,
			para = m.para_local < 0 ? -1 : i32(p_base) + m.para_local,
			start = m.start, end = m.end, unique = m.unique,
		}
	}
}

@(private = "file")
flatten_story_full :: proc(b: ^Backend) {
	total_ch, total_p, total_m := 0, 0, 0
	for &pc in b.part_cache {
		if !pc.valid do continue
		total_ch += len(pc.chapters)
		total_p += len(pc.paras)
		total_m += len(pc.mentions)
	}
	resize(&b.chapters, total_ch)
	resize(&b.paras, total_p)
	resize(&b.mentions, total_m)
	ch_b, p_b, m_b := 0, 0, 0
	for ni in 0 ..< len(b.notes) {
		write_part_flat(b, ni, ch_b, p_b, m_b)
		pc := &b.part_cache[ni]
		if pc.valid {
			ch_b += len(pc.chapters)
			p_b += len(pc.paras)
			m_b += len(pc.mentions)
		}
	}
}

@(private = "file")
splice_story_part :: proc(b: ^Backend, ni: int, old_ch, old_p, old_m: int) {
	pc := &b.part_cache[ni]
	ch_b, p_b, m_b := pc.ch_base, pc.para_base, pc.mention_base
	new_ch := pc.valid ? len(pc.chapters) : 0
	new_p := pc.valid ? len(pc.paras) : 0
	new_m := pc.valid ? len(pc.mentions) : 0
	d_ch := new_ch - old_ch
	d_p := new_p - old_p
	d_m := new_m - old_m

	// Splice chapters
	tail_ch := len(b.chapters) - (ch_b + old_ch)
	if d_ch > 0 {
		resize(&b.chapters, len(b.chapters) + d_ch)
		if tail_ch > 0 do copy(b.chapters[ch_b + new_ch:], b.chapters[ch_b + old_ch:ch_b + old_ch + tail_ch])
	} else if d_ch < 0 {
		if tail_ch > 0 do copy(b.chapters[ch_b + new_ch:], b.chapters[ch_b + old_ch:ch_b + old_ch + tail_ch])
		resize(&b.chapters, len(b.chapters) + d_ch)
	}
	// Splice paras
	tail_p := len(b.paras) - (p_b + old_p)
	if d_p > 0 {
		resize(&b.paras, len(b.paras) + d_p)
		if tail_p > 0 do copy(b.paras[p_b + new_p:], b.paras[p_b + old_p:p_b + old_p + tail_p])
	} else if d_p < 0 {
		if tail_p > 0 do copy(b.paras[p_b + new_p:], b.paras[p_b + old_p:p_b + old_p + tail_p])
		resize(&b.paras, len(b.paras) + d_p)
	}
	// Splice mentions
	tail_m := len(b.mentions) - (m_b + old_m)
	if d_m > 0 {
		resize(&b.mentions, len(b.mentions) + d_m)
		if tail_m > 0 do copy(b.mentions[m_b + new_m:], b.mentions[m_b + old_m:m_b + old_m + tail_m])
	} else if d_m < 0 {
		if tail_m > 0 do copy(b.mentions[m_b + new_m:], b.mentions[m_b + old_m:m_b + old_m + tail_m])
		resize(&b.mentions, len(b.mentions) + d_m)
	}

	write_part_flat(b, ni, ch_b, p_b, m_b)

	// Shift offsets in trailing notes
	if d_ch != 0 || d_p != 0 || d_m != 0 {
		for k in ni + 1 ..< len(b.notes) {
			b.part_cache[k].ch_base += d_ch
			b.part_cache[k].para_base += d_p
			b.part_cache[k].mention_base += d_m
		}
		if d_p != 0 {
			for &c in b.chapters[ch_b + new_ch:] do c.paras = {u32(int(c.paras[0]) + d_p), u32(int(c.paras[1]) + d_p)}
			for &m in b.mentions[m_b + new_m:] do if m.para >= 0 do m.para = i32(int(m.para) + d_p)
		}
		if d_ch != 0 || d_m != 0 {
			for &p in b.paras[p_b + new_p:] {
				if d_ch != 0 && p.chapter >= 0 do p.chapter = i32(int(p.chapter) + d_ch)
				if d_m != 0 && p.mentions[1] > p.mentions[0] do p.mentions = {u32(int(p.mentions[0]) + d_m), u32(int(p.mentions[1]) + d_m)}
			}
		}
	}
}

@(private = "file")
restore_toggled_entities :: proc(b: ^Backend) {
	if len(b.toggled_entities) == 0 do return
	for ei in b.toggled_entities {
		if ei < 0 || ei >= len(b.entities) || entity_is_retired(b, ei) do continue
		e := &b.entities[ei]
		b.active_mentions -= int(e.mentions)
		b.active_unique_mentions -= int(e.unique_mentions)
		e.mentions = 0
		e.unique_mentions = 0
		e.notes = 0
		target := i32(ei)
		for &pc in b.part_cache {
			if !pc.valid do continue
			for ec in pc.ent_counts {
				if ec.entity == target {
					e.mentions += ec.mentions
					e.unique_mentions += ec.unique
					e.notes += 1
					b.active_mentions += int(ec.mentions)
					b.active_unique_mentions += int(ec.unique)
					break
				}
			}
		}
	}
	clear(&b.toggled_entities)
}

// Reads the latest coherent cohort into the Story tables incrementally using per-note caches.
backend_build_story :: proc(b: ^Backend) -> bool {
	t0 := time.tick_now()
	view, st := ing.acquire_reader_cohort(b.coord)
	if st != .Ok || view == nil do return false
	defer ing.release_reader_cohort(view)
	g := &view.graph
	b.stats.meta = view.meta
	b.stats.live_nodes = g.live_nodes
	b.stats.live_edges = g.live_edges
	b.stats.revisions = len(b.coord.sources.revisions) - 1
	b.stats.arena_bytes = len(b.coord.sources.blob_arena)
	b.stats.retired_entities = b.retired_count

	if len(b.part_cache) < len(b.notes) do resize(&b.part_cache, len(b.notes))

	// Fast path: only tombstone/unretire bit(s) flipped — zero CSR reads, zero flat array copies!
	has_new_notes := false
	for ni in 0 ..< len(b.notes) {
		if !b.part_cache[ni].valid {
			if ps, ok := &b.coord.part_states[b.notes[ni].part_id]; ok && ps.has_substrate {
				has_new_notes = true
				break
			}
		}
	}
	if !b.story_full_dirty && len(b.story_dirty_parts) == 0 && !b.story_entities_grew && !has_new_notes && b.story_cohort != 0 {
		if b.retired_dirty {
			restore_toggled_entities(b)
			b.retired_dirty = false
		}
		b.story_cohort = view.meta.cohort_id
		b.stats.last_story_ms = time.duration_milliseconds(time.tick_since(t0))
		return true
	}

	// Rebuild published node id maps (small: ~1 per note + 1 per entity)
	clear(&b.entity_slot)
	by_id := make(map[u64]int, len(b.entities), context.temp_allocator)
	for e, i in b.entities do by_id[e.id] = i
	roots := make(map[u32]u32, len(b.notes), context.temp_allocator)
	ents := make(map[u32]int, len(b.entities), context.temp_allocator)
	clear(&b.node_ids)
	for nd, idx in g.nodes {
		if grp.node_is_dead(g, u32(idx)) do continue
		q := grp.get_string(g, nd.qualified)
		if strings.has_prefix(q, "part::") {
			if v, ok := strconv.parse_u64(q[6:]); ok {
				roots[u32(v)] = u32(idx)
				b.node_ids[ref_make(REF_DOC, v)] = nd.stable_id
			}
		} else if strings.has_prefix(q, "ent_") {
			if v, ok := strconv.parse_u64(q[4:]); ok {
				if ei, ok2 := by_id[v]; ok2 {
					ents[u32(idx)] = ei
					b.entity_slot[nd.stable_id] = ei
					b.node_ids[ref_make(REF_ENTITY, u64(ei))] = nd.stable_id
				}
			}
		}
	}

	sc_tmp := Extract_Scratch{
		ent_map = make(map[i32]Cached_Ent_Count, max(len(b.entities), 64), context.temp_allocator),
		part_co = make(map[u64]f32, 256, context.temp_allocator),
		seen    = make([dynamic]struct{ent: i32, cnt: f32}, 0, 16, context.temp_allocator),
		handles = make([dynamic]sub.Text_Handle, 0, 8, context.temp_allocator),
	}
	if b.story_full_dirty || b.story_cohort == 0 {
		for &e in b.entities {
			e.mentions = 0
			e.unique_mentions = 0
			e.notes = 0
		}
		b.active_mentions = 0
		b.active_unique_mentions = 0
		clear(&b.co_map)
		b.co_keys_dirty = true
		clear(&b.toggled_entities)
		for n, ni in b.notes {
			extract_part_story(b, &b.part_cache[ni], g, n.part_id, &roots, &ents, &sc_tmp)
			apply_part_deltas(b, &b.part_cache[ni], 1)
		}
		flatten_story_full(b)
		b.story_full_dirty = false
		clear(&b.story_dirty_parts)
		b.story_entities_grew = false
		b.retired_dirty = false
	} else {
		// Recompute any note in story_dirty_parts, any note whose rev_id changed, or any invalid note
		dirty_notes := make([dynamic]int, 0, max(len(b.story_dirty_parts), 4), context.temp_allocator)
		for n, ni in b.notes {
			pc := &b.part_cache[ni]
			ps, ok := &b.coord.part_states[n.part_id]
			rev_mismatch := ok && ps.has_substrate && (!pc.valid || pc.rev_id != ps.rev_id)
			if b.story_dirty_parts[n.part_id] || rev_mismatch {
				append(&dirty_notes, ni)
			}
		}
		if len(dirty_notes) == 1 && b.part_cache[dirty_notes[0]].valid {
			ni := dirty_notes[0]
			pc := &b.part_cache[ni]
			old_ch := len(pc.chapters)
			old_p := len(pc.paras)
			old_m := len(pc.mentions)
			apply_part_deltas(b, pc, -1)
			extract_part_story(b, pc, g, b.notes[ni].part_id, &roots, &ents, &sc_tmp)
			apply_part_deltas(b, pc, 1)
			splice_story_part(b, ni, old_ch, old_p, old_m)
		} else if len(dirty_notes) > 0 {
			for ni in dirty_notes {
				pc := &b.part_cache[ni]
				apply_part_deltas(b, pc, -1)
				extract_part_story(b, pc, g, b.notes[ni].part_id, &roots, &ents, &sc_tmp)
				apply_part_deltas(b, pc, 1)
			}
			flatten_story_full(b)
		}
		if b.retired_dirty {
			restore_toggled_entities(b)
			b.retired_dirty = false
		}
		clear(&b.story_dirty_parts)
		b.story_entities_grew = false
	}

	b.story_cohort = view.meta.cohort_id
	b.stats.last_story_ms = time.duration_milliseconds(time.tick_since(t0))
	return true
}

REF_DOC :: u64(1)
REF_CHAPTER :: u64(2)
REF_PARA :: u64(3)
REF_ENTITY :: u64(4)

ref_make :: #force_inline proc "contextless" (tag, index: u64) -> u64 { return tag << 56 | index }
ref_tag :: #force_inline proc "contextless" (r: u64) -> u64 { return r >> 56 }
ref_index :: #force_inline proc "contextless" (r: u64) -> int { return int(r & 0x00ff_ffff_ffff_ffff) }

// Scene ids reuse the stable ids Pharos published for roots and entities.
@(private)
published_id :: proc(b: ^Backend, tag, index, fallback: u64) -> u64 {
	if v, ok := b.node_ids[ref_make(tag, index)]; ok do return v
	return fallback
}

@(private)
mix_id :: proc "contextless" (a, b: u64) -> u64 {
	return sc.stable_mix(a ~ sc.stable_mix(b)) | 1
}

// Bytes of a note's current revision (a view into the source table).
backend_source_bytes :: proc(b: ^Backend, note: int) -> []u8 {
	if note < 0 || note >= len(b.notes) do return nil
	bytes, ok := sub.source_get_bytes(&b.coord.sources, b.notes[note].rev)
	return ok ? bytes : nil
}

backend_excerpt :: proc(b: ^Backend, part: u32, start, end: u32, limit := 64) -> string {
	n := b.notes[part - 1]
	bytes, ok := sub.source_get_bytes(&b.coord.sources, n.rev)
	if !ok || int(end) > len(bytes) || start >= end do return ""
	s := strings.trim_space(string(bytes[start:end]))
	s = strings.trim_left(s, "#>-*0123456789. ")
	if len(s) > limit {
		cut := limit
		for cut > 0 && (s[cut] & 0xC0) == 0x80 do cut -= 1
		s = s[:cut]
	}
	return s
}

// Story -> atlas scene: documents, chapters and paragraphs (containment), active entities
// (context roots), mention edges paragraph->entity and entity co-occurrence within a paragraph.
// Reuses per-note cached excerpts/observation edges and incremental co_map; compiles active_space
// (or all six spaces when compile_all is true).
backend_build_scene :: proc(b: ^Backend, active_space := sc.Space.Hybrid, compile_all := false) -> bool {
	// candidates follow the Story just read; published decisions carry into this cohort
	if review_wanted(b) do backend_review_refresh(b)
	else do b.review.stale = true
	b.review.scene_dirty = false
	b.view_dirty = false
	t0 := time.tick_now()
	s := &b.scene
	v := b.view
	cen := &b.census
	cen^ = {}
	sc.scene_reset(s)
	reserve(&s.nodes, len(b.notes) + len(b.chapters) + len(b.paras) + backend_active_entities(b))
	reserve(&s.edges, len(b.chapters) + len(b.paras) + b.active_mentions + len(b.co_map))
	reserve(&s.text, len(b.paras) * 64 + len(b.chapters) * 32 + len(b.notes) * 16 + backend_active_entities(b) * 16)

	// what this view keeps (the census below still counts everything)
	atlas := v.surface == .Atlas
	structure := atlas && .Structure in v.lanes
	show_doc := structure && .Documents in v.structure
	show_ch := structure && .Chapters in v.structure
	show_para := structure && .Paragraphs in v.structure
	show_ent := .Entities in v.lanes || !atlas
	accepted_on := .Accepted in v.reviews
	in_scope :: proc(b: ^Backend, v: Graph_View, ni: int) -> bool {
		return v.scope != .Note || b.notes[ni].part_id == v.scope_part
	}
	scoped_ent: []bool
	if v.scope == .Note {
		scoped_ent = make([]bool, len(b.entities), context.temp_allocator)
		for ni in 0 ..< len(b.notes) {
			if !in_scope(b, v, ni) || ni >= len(b.part_cache) || !b.part_cache[ni].valid do continue
			for ec in b.part_cache[ni].ent_counts do if int(ec.entity) < len(scoped_ent) do scoped_ent[ec.entity] = true
		}
	}
	NONE :: max(u32)
	edge :: proc(s: ^sc.Scene, cen: ^Graph_Census, x, y: u32, f: sc.Edge_Family, w: f32, keep: bool) {
		if !keep || x == NONE || y == NONE do return
		sc.scene_add_edge(s, x, y, f, w)
		cen.visible_edges += 1
	}

	doc_node := make([]u32, len(b.notes), context.temp_allocator)
	doc_id := make([]u64, len(b.notes), context.temp_allocator)
	for n, i in b.notes {
		doc_id[i] = published_id(b, REF_DOC, u64(n.part_id), 0x8000_0000_0000_0000 | u64(n.part_id))
		doc_node[i] = NONE
		if n.gone do continue // deleted: no node, and nothing below hangs from it
		cen.structure_nodes[.Documents] += 1
		if show_doc && in_scope(b, v, i) do doc_node[i] = sc.scene_add_node(s, doc_id[i], .Document, sc.NO_PARENT, n.title, 1.1, ref_make(REF_DOC, u64(i)))
	}
	ch_node := make([]u32, len(b.chapters), context.temp_allocator)
	ch_id := make([]u64, len(b.chapters), context.temp_allocator)
	ent_node := make([]u32, len(b.entities), context.temp_allocator)
	for &x in ent_node do x = NONE

	for ni in 0 ..< len(b.notes) {
		if ni >= len(b.part_cache) || !b.part_cache[ni].valid do continue
		pc := &b.part_cache[ni]
		d := doc_node[ni]
		for c, ci in pc.chapters {
			k := pc.ch_base + ci
			ch_id[k] = mix_id(doc_id[ni], u64(c.start) << 1 | 1)
			ch_node[k] = NONE
			cen.structure_nodes[.Chapters] += 1
			cen.structure_edges[.Chapters] += 1
			cen.relations[.Structural] += 1
			if show_ch && in_scope(b, v, ni) {
				label := string(pc.text[c.label_rng[0]:c.label_rng[1]])
				ch_node[k] = sc.scene_add_node(s, ch_id[k], .Chapter, d == NONE ? sc.NO_PARENT : i32(d), label, 0.8, ref_make(REF_CHAPTER, u64(k)))
				edge(s, cen, d, ch_node[k], .Structural, 1, .Structural in v.relations && accepted_on)
			}
		}
	}
	for e, i in b.entities {
		if entity_is_retired(b, i) do continue
		cen.kind_nodes[e.kind] += 1
		if !show_ent || e.kind not_in v.entity_kinds do continue
		if scoped_ent != nil && !scoped_ent[i] do continue
		r := 0.55 + math.ln(f32(e.mentions) + 1) * 0.16
		ent_node[i] = sc.scene_add_node(s, published_id(b, REF_ENTITY, u64(i), e.id | 1 << 62), visual_kind(e.kind), sc.NO_PARENT, e.surface, min(r, 1.6), ref_make(REF_ENTITY, u64(i)), e.kind == .Faction)
	}
	for ni in 0 ..< len(b.notes) {
		if ni >= len(b.part_cache) || !b.part_cache[ni].valid do continue
		pc := &b.part_cache[ni]
		d := doc_node[ni]
		scoped := in_scope(b, v, ni)
		for p, pi in pc.paras {
			k := pc.para_base + pi
			// identity follows the chapter (or document) whether or not that node is shown
			pid := p.chapter_local >= 0 ? ch_id[pc.ch_base + int(p.chapter_local)] : doc_id[ni]
			parent := p.chapter_local >= 0 ? ch_node[pc.ch_base + int(p.chapter_local)] : NONE
			if parent == NONE do parent = d
			b.paras[k].node = NONE
			cen.structure_nodes[.Paragraphs] += 1
			cen.structure_edges[.Paragraphs] += 1
			cen.relations[.Structural] += 1
			if !show_para || !scoped do continue
			label := string(pc.text[p.excerpt_rng[0]:p.excerpt_rng[1]])
			gn := sc.scene_add_node(s, mix_id(pid, u64(p.start) << 1), .Paragraph, parent == NONE ? sc.NO_PARENT : i32(parent), label, 0.32, ref_make(REF_PARA, u64(k)))
			b.paras[k].node = gn
			edge(s, cen, parent, gn, .Structural, 1, .Structural in v.relations && accepted_on)
		}
		for oe in pc.obs_edges {
			if entity_is_retired(b, int(oe.entity)) do continue
			// mention edges are paragraph evidence: R08 files them under structure
			cen.structure_edges[.Paragraphs] += 1
			cen.relations[.Observation] += 1
			pn := b.paras[pc.para_base + int(oe.para_local)].node
			edge(s, cen, pn, ent_node[oe.entity], .Observation, oe.weight, .Observation in v.relations && accepted_on)
		}
	}
	if b.co_keys_dirty {
		clear(&b.co_keys)
		reserve(&b.co_keys, len(b.co_map))
		for k in b.co_map do append(&b.co_keys, k)
		slice.sort(b.co_keys[:])
		b.co_keys_dirty = false
	}
	for k in b.co_keys {
		x := int(k >> 32)
		y := int(k & 0xffff_ffff)
		if entity_is_retired(b, x) || entity_is_retired(b, y) do continue
		cen.relations[.Co_Occurrence] += 1
		cen.lane_edges[.Entities] += 1
		cen.kind_edges[b.entities[x].kind] += 1
		if b.entities[y].kind != b.entities[x].kind do cen.kind_edges[b.entities[y].kind] += 1
		edge(s, cen, ent_node[x], ent_node[y], .Co_Occurrence, b.co_map[k], .Co_Occurrence in v.relations && accepted_on)
	}
	// owner-accepted, published relations (Pharos Accepted_Edge_Record); a co-presence relation
	if len(b.review.accepted_ids) > 0 {
		by_id := make(map[u64]int, len(b.entities), context.temp_allocator)
		for e, i in b.entities do if !entity_is_retired(b, i) do by_id[e.id] = i
		for pr in b.review.accepted_ids {
			ia, ok_a := by_id[pr[0]]
			ic, ok_c := by_id[pr[1]]
			if !ok_a || !ok_c do continue
			cen.relations[.Accepted] += 1
			cen.lane_edges[.Entities] += 1
			edge(s, cen, ent_node[ia], ent_node[ic], .Accepted, 3, .Co_Occurrence in v.relations && accepted_on)
		}
	}
	// relations still waiting in review (R08 "Proposed"); only known while the list is current
	if !b.review.stale {
		for cd in b.review.candidates {
			if cd.published || cd.refusal != .Ok do continue
			cen.relations[.Proposed] += 1
			cen.lane_edges[.Entities] += 1
			edge(s, cen, ent_node[cd.a], ent_node[cd.c], .Proposed, 1, .Co_Occurrence in v.relations && .Proposed in v.reviews)
		}
	}
	cen.accepted = cen.relations[.Structural] + cen.relations[.Observation] + cen.relations[.Co_Occurrence] + cen.relations[.Accepted]
	cen.proposed = cen.relations[.Proposed]
	for p in Structure_Product do cen.lane_nodes[.Structure] += cen.structure_nodes[p]
	for k in core.Entity_Kind do cen.lane_nodes[.Entities] += cen.kind_nodes[k]
	cen.lane_edges[.Structure] = cen.relations[.Structural] + cen.relations[.Observation]
	for l in Graph_Lane do cen.nodes += cen.lane_nodes[l]
	cen.edges = cen.accepted + cen.proposed
	cen.visible_nodes = len(s.nodes)

	ok := compile_all ? sc.scene_compile(s) : sc.scene_compile_space(s, active_space)
	b.stats.last_compile_ms = time.duration_milliseconds(time.tick_since(t0))
	return ok
}

archive_path :: proc(dir: string, space: sc.Space, slot: int, allocator := context.temp_allocator) -> string {
	return strings.concatenate({dir, "\\", sc.SPACE_NAMES[space], slot == 0 ? "-a.phxg2" : "-b.phxg2"}, allocator)
}

// Writes the PHXG2 archive of one space. Two slots alternate, because the renderer keeps
// the archive it streams from open.
backend_write_archive :: proc(b: ^Backend, dir: string, slot: int, sp: sc.Space) -> bool {
	t0 := time.tick_now()
	info, ok := sc.scene_write_phxg2(&b.scene, sp, archive_path(dir, sp, slot))
	b.stats.archive_ok[sp] = ok
	b.stats.archive_bytes[sp] = info.bytes
	b.stats.archive_digest[sp] = info.digest
	b.stats.archive_gen[sp] = ok ? b.scene.generation : 0
	b.stats.last_archive_ms = time.duration_milliseconds(time.tick_since(t0))
	return ok
}

backend_archive_current :: proc(b: ^Backend, sp: sc.Space) -> bool {
	return b.stats.archive_ok[sp] && b.stats.archive_gen[sp] == b.scene.generation
}

// Writes every space (tests, benches).
backend_write_archives :: proc(b: ^Backend, dir: string, slot := 0) -> bool {
	all := true
	for sp in sc.Space do all &&= backend_write_archive(b, dir, slot, sp)
	return all
}

// ------------------------------------------------------------------ search

backend_search_ready :: proc(b: ^Backend) -> bool {
	view, st := ing.acquire_reader_cohort(b.coord)
	if st != .Ok || view == nil do return true // nothing to search, so nothing to wait for
	defer ing.release_reader_cohort(view)
	return b.bridge_ok && b.bridge_cohort == view.meta.cohort_id
}

// Builds the word index of the current cohort if it is not there yet. Its time grows with the workspace (about
// 0.1 s for 400 notes, 0.45 s for 2,000), so the app calls this on the worker, not on the window's thread.
backend_search_prepare :: proc(b: ^Backend) {
	view, st := ing.acquire_reader_cohort(b.coord)
	if st != .Ok || view == nil || len(b.notes) == 0 do return
	defer ing.release_reader_cohort(view)
	if !b.bridge_ok || b.bridge_cohort != view.meta.cohort_id {
		t0 := time.tick_now()
		if b.bridge_ok {
			br.bridge_index_destroy(&b.bridge)
			br.bridge_workspace_destroy(&b.bws)
		}
		acls := make([]br.Bridge_Source, len(b.notes), context.temp_allocator)
		for n, i in b.notes do acls[i] = br.Bridge_Source{sub.Source_Id(n.part_id), ACL}
		b.bridge = br.bridge_build(&b.coord.sources, acls, view.meta.cohort_id)
		b.bws = br.bridge_workspace_init(len(b.notes), SEARCH_K)
		b.bridge_ok = true
		b.bridge_cohort = view.meta.cohort_id
		b.stats.index_build_ms = time.duration_milliseconds(time.tick_since(t0))
	}
}

backend_search :: proc(b: ^Backend, query: string) -> []Search_Hit {
	clear(&b.hits)
	if len(strings.trim_space(query)) == 0 || len(b.notes) == 0 do return b.hits[:]
	backend_search_prepare(b)
	view, st := ing.acquire_reader_cohort(b.coord)
	if st != .Ok || view == nil do return b.hits[:]
	defer ing.release_reader_cohort(view)
	t1 := time.tick_now()
	hits := br.bridge_query_spans(&b.bridge, &b.bws, &b.coord.sources, view, query, ACL, SEARCH_K, .Require_Current)
	for h in hits {
		if h.status != .Ok do continue
		note := int(h.source_id) - 1
		if note < 0 || note >= len(b.notes) || b.notes[note].gone do continue
		append(&b.hits, Search_Hit{
			note = note, score = h.score, start = h.span.start_byte, end = h.span.end_byte,
			paragraph = h.span_kind == .Paragraph, excerpt = backend_excerpt(b, b.notes[note].part_id, h.span.start_byte, h.span.end_byte, 160),
		})
	}
	b.stats.last_search_ms = time.duration_milliseconds(time.tick_since(t1))
	return b.hits[:]
}

// Evidence excerpts for an entity in the current cohort (mention spans with context).
Evidence_Line :: struct {
	note:       int,
	start, end: u32,
	before:     string,
	hit:        string,
	after:      string,
}

backend_entity_evidence :: proc(b: ^Backend, entity: int, out: ^[dynamic]Evidence_Line, limit := 12) {
	clear(out)
	if entity_is_retired(b, entity) do return
	for m in b.mentions {
		if int(m.entity) != entity do continue
		note := int(m.part) - 1
		bytes, ok := sub.source_get_bytes(&b.coord.sources, b.notes[note].rev)
		if !ok || int(m.end) > len(bytes) do continue
		// widen to the enclosing sentence (bounded), never across a line break
		lo := m.start
		for k := 0; k < 160 && lo > 0 && bytes[lo - 1] != '\n'; k += 1 {
			if lo >= 2 && (bytes[lo - 2] == '.' || bytes[lo - 2] == '!' || bytes[lo - 2] == '?') && bytes[lo - 1] == ' ' do break
			lo -= 1
		}
		for lo < m.start && (bytes[lo] & 0xC0) == 0x80 do lo += 1
		hi := m.end
		for k := 0; k < 220 && int(hi) < len(bytes) && bytes[hi] != '\n'; k += 1 {
			c := bytes[hi]
			hi += 1
			if (c == '.' || c == '!' || c == '?') && (int(hi) >= len(bytes) || bytes[hi] == ' ' || bytes[hi] == '\n' || bytes[hi] == '"') do break
		}
		for int(hi) < len(bytes) && hi > m.end && (bytes[hi] & 0xC0) == 0x80 do hi -= 1
		append(out, Evidence_Line{note, m.start, m.end, string(bytes[lo:m.start]), string(bytes[m.start:m.end]), string(bytes[m.end:hi])})
		if len(out) >= limit do return
	}
}
