package seeker_core

// Dynamic NER findings (R08 publish_document_ner): each note keeps its own rows, a new
// run on a note replaces that note's rows, and the registry's Found entities are derived
// from the union of all rows. Owner tags (entities.tsv) always win the kind; an entity the
// owner tagged that NER also finds carries both sources. A Found-only entity disappears
// when no note's rows name it any more.

import "core:strings"

Ner_Row :: struct {
	rel:     string, // owned
	kind:    Entity_Kind,
	surface: string, // owned
	count:   u32,    // mentions in that note
	score:   f32,    // best confidence in that note
}

Ner_Find :: struct {
	kind:    Entity_Kind,
	surface: string,
	score:   f32,
}

Ner_Publish_Receipt :: struct {
	rows:       int, // distinct (kind, surface) rows now held for the note
	mentions:   int, // findings submitted
	added:      int, // Found entities new to the registry
	dropped:    int, // Found-only entities that left the registry
	found:      int, // entities carrying the Found source after publication
	rejected:   int, // findings refused (empty, too long, line break, no letter)
}

@(private = "file")
ner_surface_ok :: proc(s: string) -> bool {
	if len(s) < 2 || len(s) > 128 do return false
	letter := false
	for r in s {
		if r == '\n' || r == '\t' || r == '\r' do return false
		if (r >= 'A' && r <= 'Z') || (r >= 'a' && r <= 'z') || r > 0x7f do letter = true
	}
	return letter
}

// Gate on model findings before they become registry identities (SeekerType's own rule, not
// R08's): pronouns and structural headings never become entities, and names (Character,
// Faction, Location, NPC) must carry a capital letter. Lower-case concepts and items pass.
@(private = "file")
ner_find_ok :: proc(kind: Entity_Kind, s: string) -> bool {
	low := strings.to_lower(s, context.temp_allocator)
	switch low {
	case "i", "me", "my", "he", "him", "his", "she", "her", "hers", "it", "its", "they", "them", "their",
	     "we", "us", "our", "you", "your", "this", "that", "these", "those", "someone", "everyone":
		return false
	}
	for p in ([]string{"chapter ", "part ", "book ", "act ", "scene ", "prologue", "epilogue"}) {
		if strings.has_prefix(low, p) do return false
	}
	#partial switch kind {
	case .Character, .Faction, .Location, .NPC:
		for r in s do if r >= 'A' && r <= 'Z' do return true
		return false
	}
	return true
}

// Replaces the note's NER rows and re-derives Found entities. Does not save.
workspace_publish_ner :: proc(ws: ^Workspace, rel: string, finds: []Ner_Find) -> (rc: Ner_Publish_Receipt) {
	rc.mentions = len(finds)
	for i := len(ws.ner) - 1; i >= 0; i -= 1 {
		if ws.ner[i].rel == rel {
			delete(ws.ner[i].rel)
			delete(ws.ner[i].surface)
			ordered_remove(&ws.ner, i)
		}
	}
	first := len(ws.ner)
	outer: for f in finds {
		sf := strings.trim(f.surface, " \t\"'“”‘’.,;:!?()[]")
		if !ner_surface_ok(sf) || !ner_find_ok(f.kind, sf) {
			rc.rejected += 1
			continue
		}
		for &r in ws.ner[first:] {
			if r.surface == sf {
				r.count += 1
				r.score = max(r.score, f.score)
				continue outer
			}
		}
		append(&ws.ner, Ner_Row{rel = strings.clone(rel), kind = f.kind, surface = strings.clone(sf), count = 1, score = f.score})
	}
	rc.rows = len(ws.ner) - first
	rc.added, rc.dropped, rc.found = workspace_apply_found(ws)
	return
}

// Drops every NER row naming surface (the owner deleted or renamed that entity).
workspace_forget_found :: proc(ws: ^Workspace, surface: string) {
	for i := len(ws.ner) - 1; i >= 0; i -= 1 {
		if ws.ner[i].surface == surface {
			delete(ws.ner[i].rel)
			delete(ws.ner[i].surface)
			ordered_remove(&ws.ner, i)
		}
	}
}

// Re-derives the Found source from the NER rows.
workspace_apply_found :: proc(ws: ^Workspace) -> (added, dropped, found: int) {
	r := &ws.registry
	for &e in r.entities do e.found = false
	for row in ws.ner {
		i := registry_find(r, row.surface)
		if i < 0 {
			i = registry_put(r, row.kind, row.surface, row.kind == .Custom ? "Item" : "")
			r.entities[i].tagged = false
			added += 1
		}
		r.entities[i].found = true
	}
	for i := len(r.entities) - 1; i >= 0; i -= 1 {
		e := r.entities[i]
		if !e.tagged && !e.found {
			registry_remove(r, e.surface)
			dropped += 1
		}
	}
	for e in r.entities do if e.found do found += 1
	r.generation += 1
	return
}

ner_serialize :: proc(ws: ^Workspace, sb: ^strings.Builder) {
	for row in ws.ner do ner_write_row(sb, row, row.rel)
}

// One ner.tsv line, filed under `rel`.
@(private)
ner_write_row :: proc(sb: ^strings.Builder, row: Ner_Row, rel: string) {
	strings.write_string(sb, rel)
	strings.write_byte(sb, '\t')
	strings.write_string(sb, entity_kind_name(row.kind))
	strings.write_byte(sb, '\t')
	strings.write_string(sb, row.surface)
	strings.write_byte(sb, '\t')
	strings.write_u64(sb, u64(row.count))
	strings.write_byte(sb, '\t')
	strings.write_int(sb, int(row.score * 1000 + 0.5))
	strings.write_byte(sb, '\n')
}

ner_parse :: proc(ws: ^Workspace, data: string) {
	rest := data
	for len(rest) > 0 {
		nl := strings.index_byte(rest, '\n')
		line := nl < 0 ? rest : rest[:nl]
		rest = nl < 0 ? "" : rest[nl + 1:]
		line = strings.trim_suffix(line, "\r")
		f: [5]string
		n := 0
		for part in strings.split_iterator(&line, "\t") {
			if n < 5 do f[n] = part
			n += 1
		}
		if n != 5 do continue
		kind, ok := entity_kind_parse(f[1])
		if !ok || !ner_surface_ok(f[2]) do continue
		count, score := 0, 0
		for c in transmute([]u8)f[3] do if c >= '0' && c <= '9' do count = count * 10 + int(c - '0')
		for c in transmute([]u8)f[4] do if c >= '0' && c <= '9' do score = score * 10 + int(c - '0')
		append(&ws.ner, Ner_Row{rel = strings.clone(f[0]), kind = kind, surface = strings.clone(f[2]), count = u32(count), score = f32(score) / 1000})
	}
}
