package seeker_models

// Semantic index: one Jina v5 vector per prose paragraph of every note, exact cosine search.
// A note re-sync embeds only paragraphs whose bytes changed (keyed by a 64-bit content hash),
// so saving one note costs its edited paragraphs, not the workspace.

import "core:hash"
import "core:slice"
import "core:strings"
import "core:time"

SEM_MIN_BYTES :: 12 // shorter paragraphs (stray markers, one-word lines) are not embedded

Sem_Note :: struct {
	text:   string,    // owned copy of the note markdown (excerpts, offsets)
	paras:  [][2]u32,  // owned
	hashes: []u64,     // owned
	vecs:   []f32,     // owned, len(paras) * DIM
}

Sem_Index :: struct {
	notes:       map[string]^Sem_Note, // key owned
	paragraphs:  int,
	embedded:    int, // paragraphs embedded by the last sync (the rest were reused)
	last_sync_ms: f64,
	last_query_ms: f64,
}

Sem_Hit :: struct {
	rel:        string, // owned
	start, end: u32,
	score:      f32,
	excerpt:    string, // owned
}

sem_init :: proc(ix: ^Sem_Index) {
	ix.notes = make(map[string]^Sem_Note)
}

@(private = "file")
sem_note_free :: proc(n: ^Sem_Note) {
	delete(n.text)
	delete(n.paras)
	delete(n.hashes)
	delete(n.vecs)
	free(n)
}

sem_destroy :: proc(ix: ^Sem_Index) {
	for k, n in ix.notes {
		delete(k)
		sem_note_free(n)
	}
	delete(ix.notes)
	ix^ = {}
}

sem_remove :: proc(ix: ^Sem_Index, rel: string) {
	if k, n, ok := map_entry_find(ix, rel); ok {
		ix.paragraphs -= len(n.paras)
		delete_key(&ix.notes, rel)
		delete(k)
		sem_note_free(n)
	}
}

// A renamed note keeps its vectors under the new path (nothing is re-embedded).
sem_rename :: proc(ix: ^Sem_Index, from, to: string) {
	if from == to do return
	k, n, ok := map_entry_find(ix, from)
	if !ok do return
	sem_remove(ix, to) // a stale entry already at the new path loses
	delete_key(&ix.notes, from)
	delete(k)
	ix.notes[strings.clone(to)] = n
}

// Drops every note not in `keep` (a full workspace sync: deleted or renamed elsewhere).
sem_retain :: proc(ix: ^Sem_Index, keep: map[string]bool) -> (dropped: int) {
	gone := make([dynamic]string, 0, 4, context.temp_allocator)
	for k in ix.notes do if !(k in keep) do append(&gone, strings.clone(k, context.temp_allocator))
	for k in gone do sem_remove(ix, k)
	return len(gone)
}

@(private = "file")
map_entry_find :: proc(ix: ^Sem_Index, rel: string) -> (string, ^Sem_Note, bool) {
	for k, n in ix.notes do if k == rel do return k, n, true
	return "", nil, false
}

// Re-syncs one note. Returns false when embedding failed (the old vectors stay).
sem_sync_note :: proc(ix: ^Sem_Index, m: ^Models, rel, text: string) -> bool {
	t0 := time.tick_now()
	all := make([dynamic][2]u32, 0, 64, context.temp_allocator)
	split_paragraphs(text, &all)
	paras := make([dynamic][2]u32, 0, len(all))
	for p in all do if p[1] - p[0] >= SEM_MIN_BYTES do append(&paras, p)
	hashes := make([]u64, len(paras))
	for p, i in paras do hashes[i] = hash.fnv64a(transmute([]u8)text[p[0]:p[1]])
	vecs := make([]f32, len(paras) * DIM)

	// reuse vectors from the previous version of this note by content hash
	old := ix.notes[rel] if rel in ix.notes else nil
	reuse := make(map[u64]int, 0, context.temp_allocator)
	if old != nil do for h, i in old.hashes do reuse[h] = i
	missing := make([dynamic]int, 0, len(paras), context.temp_allocator)
	for h, i in hashes {
		if j, ok := reuse[h]; ok {
			copy(vecs[i * DIM:(i + 1) * DIM], old.vecs[j * DIM:(j + 1) * DIM])
		} else {
			append(&missing, i)
		}
	}
	if len(missing) > 0 {
		texts := make([]string, len(missing), context.temp_allocator)
		for mi, k in missing do texts[k] = text[paras[mi][0]:paras[mi][1]]
		out := make([]f32, len(missing) * DIM, context.temp_allocator)
		if !models_embed(m, texts, "Document: ", out) {
			delete(paras)
			delete(hashes)
			delete(vecs)
			return false
		}
		for mi, k in missing do copy(vecs[mi * DIM:(mi + 1) * DIM], out[k * DIM:(k + 1) * DIM])
	}

	n := new(Sem_Note)
	n.text = strings.clone(text)
	n.paras = paras[:]
	n.hashes = hashes
	n.vecs = vecs
	if old != nil {
		ix.paragraphs -= len(old.paras)
		k, _, _ := map_entry_find(ix, rel)
		ix.notes[k] = n
		sem_note_free(old)
	} else {
		ix.notes[strings.clone(rel)] = n
	}
	ix.paragraphs += len(n.paras)
	ix.embedded = len(missing)
	ix.last_sync_ms = time.duration_milliseconds(time.tick_since(t0))
	return true
}

// Exact cosine top-k over every indexed paragraph. Appends to out (caller frees with sem_hits_clear).
sem_query :: proc(ix: ^Sem_Index, m: ^Models, query: string, k: int, out: ^[dynamic]Sem_Hit) -> bool {
	t0 := time.tick_now()
	q := strings.trim_space(query)
	if len(q) == 0 || ix.paragraphs == 0 do return true
	qv: [DIM]f32
	if !models_embed(m, {q}, "Query: ", qv[:]) do return false
	Cand :: struct {note: ^Sem_Note, rel: string, para: int, score: f32}
	cands := make([dynamic]Cand, 0, ix.paragraphs, context.temp_allocator)
	for rel, n in ix.notes {
		for p in 0 ..< len(n.paras) {
			v := n.vecs[p * DIM:(p + 1) * DIM]
			s: f32 = 0
			#no_bounds_check for d in 0 ..< DIM do s += v[d] * qv[d]
			append(&cands, Cand{n, rel, p, s})
		}
	}
	slice.sort_by(cands[:], proc(a, b: Cand) -> bool {
		if a.score != b.score do return a.score > b.score
		if a.rel != b.rel do return a.rel < b.rel
		return a.para < b.para
	})
	for c in cands[:min(k, len(cands))] {
		p := c.note.paras[c.para]
		ex := c.note.text[p[0]:p[1]]
		if len(ex) > 200 {
			cut := 200
			for cut > 0 && (ex[cut] & 0xC0) == 0x80 do cut -= 1
			ex = strings.concatenate({ex[:cut], "…"}, context.temp_allocator)
		}
		ex, _ = strings.replace_all(ex, "\n", " ", context.temp_allocator)
		append(out, Sem_Hit{
			rel = strings.clone(c.rel), start = p[0], end = p[1], score = c.score, excerpt = strings.clone(ex),
		})
	}
	ix.last_query_ms = time.duration_milliseconds(time.tick_since(t0))
	return true
}

sem_hits_clear :: proc(hits: ^[dynamic]Sem_Hit) {
	for h in hits {
		delete(h.rel)
		delete(h.excerpt)
	}
	clear(hits)
}
