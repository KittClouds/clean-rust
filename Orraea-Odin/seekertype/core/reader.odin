package seeker_core

// Reader logic that needs no window or audio device: the listening timeline, chapters and
// passage identity, pitch-keeping speed, and what the Reader remembers (voice, speed,
// designed voices, casting, bookmarks), kept in .seekertype/reader.tsv.

import "core:fmt"
import "core:hash"
import "core:math"
import "core:os"
import "core:strconv"
import "core:strings"

// ------------------------------------------------------------------ passages

// Identity of each passage: its words and which repeat of them it is, so casting and
// bookmarks survive edits elsewhere in the note.
passage_keys :: proc(p: ^Narration_Plan, ed: ^Editor, out: ^[dynamic]u64) {
	clear(out)
	seen := make(map[u64]u64, context.temp_allocator)
	for ps in p.passages {
		h := hash.fnv64a(ed.doc.blocks[ps.block].text[ps.lo:ps.hi])
		nth := seen[h]
		seen[h] = nth + 1
		append(out, h + nth * 0x9E3779B97F4A7C15)
	}
}

// First passage of each chapter. A chapter starts at a title or section heading.
passage_chapters :: proc(p: ^Narration_Plan, ed: ^Editor, out: ^[dynamic]int) {
	clear(out)
	last := -1
	for ps, i in p.passages {
		b := &ed.doc.blocks[ps.block]
		if i == 0 || (b.kind == .Heading && b.level <= 2 && ps.block != last) do append(out, i)
		last = ps.block
	}
}

chapter_of :: proc(chapters: []int, passage: int) -> int {
	c := 0
	for first, i in chapters do if first <= passage do c = i
	return c
}

// Replay and Retry read the same selected text again, wherever the cursor is by then,
// for as long as the document has not changed under the plan.
reader_repeats :: proc(p: ^Narration_Plan, revision: u64, selection, ended: bool) -> bool {
	return selection && ended && len(p.passages) > 0 && p.revision == revision
}

// ------------------------------------------------------------------ timeline (R08 reader/timeline.rs)

READER_PACE :: 1.0 / 16.0 // seconds per byte before anything has been heard

// Seconds at 1×. A passage lasts its real length once it has been voiced, else an estimate.
Timeline :: struct {
	bytes:    [dynamic]u32,
	known:    [dynamic]f32, // -1 until voiced
	pace:     f32,
	measured: int,
}

timeline_reset :: proc(t: ^Timeline, p: ^Narration_Plan) {
	clear(&t.bytes)
	clear(&t.known)
	for ps in p.passages {
		append(&t.bytes, ps.hi - ps.lo)
		append(&t.known, -1)
	}
	t.pace, t.measured = READER_PACE, 0
}

timeline_destroy :: proc(t: ^Timeline) {
	delete(t.bytes)
	delete(t.known)
}

timeline_learn :: proc(t: ^Timeline, passage: int, seconds: f32) {
	if passage < 0 || passage >= len(t.known) || t.known[passage] >= 0 || seconds <= 0 do return
	t.known[passage] = seconds
	if t.bytes[passage] == 0 do return
	t.measured += 1
	t.pace += (seconds / f32(t.bytes[passage]) - t.pace) / f32(min(t.measured, 64))
}

timeline_seconds :: proc(t: ^Timeline, passage: int) -> f32 {
	return t.known[passage] >= 0 ? t.known[passage] : f32(t.bytes[passage]) * t.pace
}

timeline_start :: proc(t: ^Timeline, passage: int) -> (s: f32) {
	for i in 0 ..< min(passage, len(t.known)) do s += timeline_seconds(t, i)
	return
}

timeline_total :: proc(t: ^Timeline) -> f32 {
	return timeline_start(t, len(t.known))
}

timeline_locate :: proc(t: ^Timeline, at: f32) -> (passage: int, offset: f32) {
	left := max(at, 0)
	for i in 0 ..< len(t.known) {
		s := timeline_seconds(t, i)
		if left < s || i == len(t.known) - 1 do return i, min(left, s)
		left -= s
	}
	return 0, 0
}

// ------------------------------------------------------------------ speed without pitch (WSOLA)

@(private = "file") FRAME :: 720 // 30 ms at 24 kHz
@(private = "file") HOP :: 360
@(private = "file") SEARCH :: 240

// Streams: call again as src grows. Only the first `limit` output samples are made.
Stretch :: struct {
	speed: f64,
	out:   [dynamic]i16,
	prev:  int, // where the last piece was taken from
	hops:  int,
	done:  bool,
}

stretch_reset :: proc(s: ^Stretch, speed: f64) {
	clear(&s.out)
	s.speed, s.prev, s.hops, s.done = speed, 0, 0, false
}

stretch_push :: proc(s: ^Stretch, src: []i16, final: bool, limit: int) {
	for !s.done && len(s.out) < limit {
		if s.hops == 0 {
			if len(src) < FRAME {
				if final {
					append(&s.out, ..src)
					s.done = true
				}
				return
			}
			append(&s.out, ..src[:HOP])
			s.hops = 1
			continue
		}
		nominal := int(f64(s.hops * HOP) * s.speed)
		if max(nominal + SEARCH, s.prev + HOP) + FRAME > len(src) {
			if final {
				if s.prev + HOP < len(src) do append(&s.out, ..src[s.prev + HOP:])
				s.done = true
			}
			return
		}
		// the piece near the nominal place that best continues what was just heard
		want := src[s.prev + HOP:][:HOP]
		score :: proc(want, got: []i16, stride: int) -> f32 {
			dot, energy: f32 = 0, 1
			for i := 0; i < HOP; i += stride {
				g := f32(got[i])
				dot += f32(want[i]) * g
				energy += g * g
			}
			return dot / math.sqrt(energy)
		}
		lo, hi := max(nominal - SEARCH, 0), nominal + SEARCH
		best, best_score := nominal, min(f32)
		for p := lo; p <= hi; p += 4 {
			if v := score(want, src[p:][:HOP], 3); v > best_score do best, best_score = p, v
		}
		coarse := best
		best_score = min(f32)
		for p in max(coarse - 3, lo) ..= min(coarse + 3, hi) {
			if v := score(want, src[p:][:HOP], 1); v > best_score do best, best_score = p, v
		}
		for i in 0 ..< HOP {
			w := 0.5 - 0.5 * math.cos(f32(math.PI) * (f32(i) + 0.5) / HOP)
			append(&s.out, i16(f32(want[i]) * (1 - w) + f32(src[best + i]) * w))
		}
		s.prev = best
		s.hops += 1
	}
}

// ------------------------------------------------------------------ what the Reader remembers

READER_NAME :: "reader.tsv"
READER_HEADER :: "SEEKERTYPE-READER 1"
READER_SPEEDS := [4]int{850, 1000, 1150, 1300}

Voice_Design :: struct {name, description: string}
Cast_Member :: struct {note: u64, name, voice: string}      // a character's voice in one note
Cast_Line :: struct {note, passage: u64, name: string}      // who speaks a passage
Reader_Mark :: struct {note, passage: u64}

Reader_Book :: struct {
	narrator: string, // voice key; empty = the default
	speed:    int,    // thousandths
	windows:  bool,   // read with the Windows voice
	designs:  [dynamic]Voice_Design,
	members:  [dynamic]Cast_Member,
	lines:    [dynamic]Cast_Line,
	marks:    [dynamic]Reader_Mark,
}

reader_book_destroy :: proc(b: ^Reader_Book) {
	delete(b.narrator)
	for d in b.designs {
		delete(d.name)
		delete(d.description)
	}
	for m in b.members {
		delete(m.name)
		delete(m.voice)
	}
	for l in b.lines do delete(l.name)
	delete(b.designs)
	delete(b.members)
	delete(b.lines)
	delete(b.marks)
	b^ = {}
}

reader_narrator_set :: proc(b: ^Reader_Book, key: string) {
	k := strings.clone(key)
	delete(b.narrator)
	b.narrator = k
}

// Gives `passage` to a character, who keeps one voice through the note.
reader_cast :: proc(b: ^Reader_Book, note, passage: u64, name, voice: string) {
	found := false
	for &m in b.members do if m.note == note && m.name == name {
		v := strings.clone(voice)
		delete(m.voice)
		m.voice = v
		found = true
	}
	if !found do append(&b.members, Cast_Member{note, strings.clone(name), strings.clone(voice)})
	for &l in b.lines do if l.note == note && l.passage == passage {
		n := strings.clone(name)
		delete(l.name)
		l.name = n
		return
	}
	append(&b.lines, Cast_Line{note, passage, strings.clone(name)})
}

// Removes a character and hands their passages back to the narrator.
reader_uncast :: proc(b: ^Reader_Book, member: int) {
	if member < 0 || member >= len(b.members) do return
	m := b.members[member]
	for i := len(b.lines) - 1; i >= 0; i -= 1 do if b.lines[i].note == m.note && b.lines[i].name == m.name {
		delete(b.lines[i].name)
		ordered_remove(&b.lines, i)
	}
	delete(m.name)
	delete(m.voice)
	ordered_remove(&b.members, member)
}

// The character on a passage and their voice; empty when the narrator reads it.
reader_speaker :: proc(b: ^Reader_Book, note, passage: u64) -> (name, voice: string) {
	for l in b.lines do if l.note == note && l.passage == passage {
		for m in b.members do if m.note == note && m.name == l.name do return m.name, m.voice
	}
	return "", ""
}

reader_mark_set :: proc(b: ^Reader_Book, note, passage: u64) {
	for &m in b.marks do if m.note == note {
		m.passage = passage
		return
	}
	append(&b.marks, Reader_Mark{note, passage})
}

reader_mark :: proc(b: ^Reader_Book, note: u64) -> (passage: u64, ok: bool) {
	for m in b.marks do if m.note == note do return m.passage, true
	return 0, false
}

reader_serialize :: proc(b: ^Reader_Book, sb: ^strings.Builder) {
	fmt.sbprintln(sb, READER_HEADER)
	if b.narrator != "" do fmt.sbprintfln(sb, "narrator\t%s", b.narrator)
	fmt.sbprintfln(sb, "speed\t%d", b.speed)
	fmt.sbprintfln(sb, "windows\t%d", int(b.windows))
	for d in b.designs do fmt.sbprintfln(sb, "design\t%s\t%s", d.name, d.description)
	for m in b.members do fmt.sbprintfln(sb, "cast\t%d\t%s\t%s", m.note, m.name, m.voice)
	for l in b.lines do fmt.sbprintfln(sb, "line\t%d\t%d\t%s", l.note, l.passage, l.name)
	for m in b.marks do fmt.sbprintfln(sb, "mark\t%d\t%d", m.note, m.passage)
}

// Rows that do not parse are skipped.
reader_parse :: proc(text: string) -> (b: Reader_Book) {
	b.speed = 1000
	rest := text
	first, _ := strings.split_lines_iterator(&rest)
	if strings.trim_space(first) != READER_HEADER do return
	for line in strings.split_lines_iterator(&rest) {
		f := strings.split(line, "\t", context.temp_allocator)
		note, passage: u64
		if len(f) >= 3 {
			note, _ = strconv.parse_u64_of_base(f[1], 10)
			passage, _ = strconv.parse_u64_of_base(f[2], 10)
		}
		switch {
		case len(f) == 2 && f[0] == "narrator" && f[1] != "":
			reader_narrator_set(&b, f[1])
		case len(f) == 2 && f[0] == "speed":
			n, _ := strconv.parse_int(f[1], 10)
			for s in READER_SPEEDS do if s == n do b.speed = n
		case len(f) == 2 && f[0] == "windows":
			b.windows = f[1] == "1"
		case len(f) == 3 && f[0] == "design" && f[1] != "" && f[2] != "":
			append(&b.designs, Voice_Design{strings.clone(f[1]), strings.clone(f[2])})
		case len(f) == 4 && f[0] == "cast" && note != 0 && f[2] != "" && f[3] != "":
			append(&b.members, Cast_Member{note, strings.clone(f[2]), strings.clone(f[3])})
		case len(f) == 4 && f[0] == "line" && note != 0 && f[3] != "":
			append(&b.lines, Cast_Line{note, passage, strings.clone(f[3])})
		case len(f) == 3 && f[0] == "mark" && note != 0:
			reader_mark_set(&b, note, passage)
		}
	}
	return
}

workspace_load_reader :: proc(ws: ^Workspace) -> Reader_Book {
	data, err := os.read_entire_file(meta_path(ws, READER_NAME), context.temp_allocator)
	return reader_parse(err == nil ? string(data) : "")
}

workspace_save_reader :: proc(ws: ^Workspace, b: ^Reader_Book) -> bool {
	sb := strings.builder_make(context.temp_allocator)
	reader_serialize(b, &sb)
	return write_atomic(meta_path(ws, READER_NAME), transmute([]u8)strings.to_string(sb))
}
