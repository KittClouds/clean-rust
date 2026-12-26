package pipeline_bench

// What one saved note costs behind the editor, without a window or models: the graph and search backend, and
// memory recall by words. Notes are generated here; nothing is read from a workspace.
//
//   pipeline-bench backend <scratch dir> <notes> [saves]
//   pipeline-bench memory  <scratch dir> <notes> [saves]
//   pipeline-bench models  <scratch dir> 0

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"
import win "core:sys/windows"
import core "../../core"
import be "../../backend"
import md "../../models"

MEM_EX :: struct {
	cb, PageFaultCount: win.DWORD,
	PeakWorkingSetSize, WorkingSetSize, QuotaPeakPagedPoolUsage, QuotaPagedPoolUsage: win.SIZE_T,
	QuotaPeakNonPagedPoolUsage, QuotaNonPagedPoolUsage, PagefileUsage, PeakPagefileUsage, PrivateUsage: win.SIZE_T,
}
foreign import psapi "system:Psapi.lib"
@(default_calling_convention = "system")
foreign psapi {
	GetProcessMemoryInfo :: proc(h: win.HANDLE, m: ^MEM_EX, cb: win.DWORD) -> win.BOOL ---
}
foreign import k32 "system:Kernel32.lib"
@(default_calling_convention = "system")
foreign k32 {
	GetSystemTimes :: proc(idle, kernel, user: ^win.FILETIME) -> win.BOOL ---
}

private_mb :: proc() -> f64 {
	m: MEM_EX
	m.cb = size_of(MEM_EX)
	GetProcessMemoryInfo(win.GetCurrentProcess(), &m, m.cb)
	return f64(m.PrivateUsage) / 1e6
}

ft :: proc(f: win.FILETIME) -> u64 {return u64(f.dwHighDateTime) << 32 | u64(f.dwLowDateTime)}
last_busy, last_total, last_own: u64

// Share of the machine other programs used since the last call.
others :: proc() -> f64 {
	i, k, u, c, e, pk, pu: win.FILETIME
	GetSystemTimes(&i, &k, &u)
	win.GetProcessTimes(win.GetCurrentProcess(), &c, &e, &pk, &pu)
	busy, total, own := ft(k) + ft(u) - ft(i), ft(k) + ft(u), ft(pk) + ft(pu)
	r := 100 * (f64(busy - last_busy) - f64(own - last_own)) / max(1, f64(total - last_total))
	last_busy, last_total, last_own = busy, total, own
	return max(0, r)
}

line :: proc(name_in, text_in: string) {
	name, text := strings.clone(name_in), strings.clone(text_in) // both may be temporary
	defer delete(name)
	defer delete(text)
	free_all(context.temp_allocator)
	fmt.printfln("%-26s private %7.1f MB  other cpu %3.0f%%  %s", name, private_mb(), others(), text)
}

ms :: proc(t: time.Tick) -> f64 {return time.duration_milliseconds(time.tick_since(t))}

med :: proc(v: []f64) -> f64 {
	if len(v) == 0 do return 0
	s := slice.clone(v, context.temp_allocator)
	slice.sort(s)
	return s[len(s) / 2]
}

seed := u64(20261224)
rnd :: proc(n: int) -> int {
	seed = seed * 6364136223846793005 + 1442695040888963407
	return int((seed >> 33) % u64(n))
}
SYL := [?]string{"ka", "ro", "mi", "tel", "van", "dor", "shi", "lum", "per", "os", "gra", "nef", "ti", "bel", "ur", "zan"}
word :: proc(i: int) -> string {return fmt.tprintf("%s%s%s", SYL[i % 16], SYL[(i / 16) % 16], SYL[(i / 256) % 16])}
person :: proc(i: int) -> string {return fmt.tprintf("Q%s V%s", word(i * 7), word(i * 13 + 5))}

// About 6 KB: chapters, paragraphs, two people a paragraph.
make_note :: proc(i: int, extra := "") -> string {
	b := strings.builder_make()
	fmt.sbprintf(&b, "# Note %d\n\n", i)
	for p in 0 ..< 24 {
		if p % 8 == 0 do fmt.sbprintf(&b, "## Chapter %d\n\n", p / 8 + 1)
		for s in 0 ..< 4 {
			if s < 2 do fmt.sbprintf(&b, "%s ", person(rnd(150)))
			for _ in 0 ..< 8 do fmt.sbprintf(&b, "%s ", word(rnd(4000)))
			strings.write_string(&b, ". ")
		}
		strings.write_string(&b, "\n\n")
	}
	fmt.sbprintf(&b, "marker%dend %s\n", i, extra)
	return strings.to_string(b)
}
rel_of :: proc(i: int) -> string {return fmt.tprintf("n%d.md", i)}

b: be.Backend
dir: string
slot := 0

refresh :: proc() -> (commit, story, scene, archive: f64) {
	t := time.tick_now(); be.backend_commit(&b); commit = ms(t)
	t = time.tick_now(); be.backend_build_story(&b); story = ms(t)
	t = time.tick_now(); be.backend_build_scene(&b, .Hybrid, false); scene = ms(t)
	slot = 1 - slot
	t = time.tick_now(); be.backend_write_archive(&b, dir, slot, .Hybrid); archive = ms(t)
	free_all(context.temp_allocator)
	return
}

found :: proc(query: string, note: int) -> bool {
	for h in be.backend_search(&b, query) do if h.note == note do return true
	return false
}

arena_mb :: proc() -> f64 {return f64(len(b.coord.sources.blob_arena)) / 1e6}
live_mb :: proc() -> f64 {
	n := 0
	for x in b.notes do n += x.bytes
	return f64(n) / 1e6
}

bench_backend :: proc(notes, saves: int) {
	be.backend_init(&b)
	reg: core.Entity_Registry
	core.registry_init(&reg)
	for i in 0 ..< 150 do append(&reg.entities, core.Entity{kind = .Character, surface = strings.clone(person(i)), label = ""})
	t := time.tick_now()
	for i in 0 ..< notes {
		s := make_note(i)
		be.backend_put_note(&b, rel_of(i), rel_of(i), s)
		delete(s)
	}
	be.backend_sync_registry(&b, &reg)
	made := ms(t)
	c, st, sc, ar := refresh()
	line("load", fmt.tprintf("%d notes, %.1f MB of text; making it %.0f ms, commit %.0f, story %.0f, scene %.0f, archive %.0f ms", notes, live_mb(), made, c, st, sc, ar))

	one_save :: proc(i, round: int) -> (total: [5]f64) {
		s := make_note(i, fmt.tprintf("round%d", round))
		t := time.tick_now()
		be.backend_put_note(&b, rel_of(i), rel_of(i), s)
		total[0] = ms(t)
		delete(s)
		total[1], total[2], total[3], total[4] = refresh()
		return
	}
	many :: proc(notes, n, from: int, same: bool) -> (m: [5]f64) {
		v: [5][dynamic]f64
		for k in 0 ..< n {
			x := one_save(same ? 0 : k % notes, from + k)
			for y, j in x do append(&v[j], y)
		}
		for &a, j in v {
			m[j] = med(a[:])
			delete(a)
		}
		return
	}
	m := many(notes, 20, 0, false)
	line("save one note", fmt.tprintf("put %.2f, commit %.1f, story %.1f, scene %.1f, archive %.1f ms (middle of 20)", m[0], m[1], m[2], m[3], m[4]))

	first, again: [dynamic]f64
	for k in 0 ..< 5 {
		one_save(k, 100 + k)
		t = time.tick_now()
		be.backend_search(&b, fmt.tprintf("round%d %s", 100 + k, word(77)))
		append(&first, ms(t))
		t = time.tick_now()
		be.backend_search(&b, word(78 + k))
		append(&again, ms(t))
	}
	line("search", fmt.tprintf("first after a save %.1f ms, next %.2f ms", med(first[:]), med(again[:])))

	for part in 0 ..< 3 {
		m = many(notes, saves / 3, 1000 + part * saves, true)
		line(fmt.tprintf("%d more saves", saves / 3), fmt.tprintf("commit %.1f, story %.1f, scene %.1f ms; note text held %.1f MB, current %.1f MB, wants compacting: %v", m[1], m[2], m[3], arena_mb(), live_mb(), be.backend_should_compact(&b)))
	}
	p0 := private_mb()
	t = time.tick_now()
	did := be.backend_should_compact(&b) && be.backend_compact(&b)
	cms := ms(t)
	if did do refresh()
	line("idle compaction", fmt.tprintf("ran: %v, %.0f ms, private %.1f -> %.1f MB, note text held %.1f MB", did, cms, p0, private_mb(), arena_mb()))

	// deleted and renamed notes
	gone := min(5, notes - 1)
	mark := fmt.aprintf("marker%dend", gone)
	before := found(mark, gone)
	be.backend_retire_note(&b, rel_of(gone))
	refresh()
	docs := 0
	for nd in b.scene.nodes do if nd.kind == .Document do docs += 1
	line("delete a note", fmt.tprintf("found before %v, after %v; the graph shows %d notes of %d left", before, found(mark, gone), docs, notes - 1))
	mark = fmt.aprintf("marker%dend", gone - 1)
	be.backend_move_note(&b, rel_of(gone - 1), "moved/new.md", "new")
	refresh()
	line("rename a note", fmt.tprintf("found %v under %s", found(mark, gone - 1), b.notes[gone - 1].rel))

	// untagging
	t = time.tick_now()
	unordered_remove(&reg.entities, 3)
	be.backend_sync_registry(&b, &reg)
	_, st, sc, _ = refresh()
	line("untag one", fmt.tprintf("%.1f ms, compaction wanted: %v", ms(t), be.backend_should_compact(&b)))
	for _ in 0 ..< 40 do unordered_remove(&reg.entities, 3)
	be.backend_sync_registry(&b, &reg)
	refresh()
	p0 = private_mb()
	t = time.tick_now()
	did = be.backend_should_compact(&b) && be.backend_compact(&b)
	cms = ms(t)
	refresh()
	line("untag 40 and compact", fmt.tprintf("ran: %v, %.0f ms, private %.1f -> %.1f MB", did, cms, p0, private_mb()))
	be.backend_destroy(&b)
	line("closed", "")
}

folder_mb :: proc(path: string) -> (total: f64) {
	fis, err := os.read_all_directory_by_path(path, context.temp_allocator)
	if err != nil do return 0
	for f in fis {
		if f.type == .Directory do total += folder_mb(f.fullpath)
		else do total += f64(f.size) / 1e6
	}
	return
}

bench_memory :: proc(notes, saves: int) {
	m: md.Memory
	if !md.memory_open(&m, dir, nil) {
		fmt.println("memory did not open:", m.stats.error)
		return
	}
	texts := make([]md.Memory_Note, notes)
	for &n, i in texts do n = md.Memory_Note{strings.clone(rel_of(i)), strings.clone(rel_of(i)), make_note(i)}
	line("made", "")
	t := time.tick_now()
	ok := md.memory_sync(&m, texts, true)
	line("first sync", fmt.tprintf("%d notes, ok %v, %.0f ms, store %.1f MB", notes, ok, ms(t), folder_mb(m.root)))
	save :: proc(m: ^md.Memory, n: ^md.Memory_Note, i, round: int) -> f64 {
		delete(n.text)
		n.text = make_note(i, fmt.tprintf("round%dtag", round))
		t := time.tick_now()
		md.memory_sync(m, {n^}, false)
		r := ms(t)
		free_all(context.temp_allocator)
		return r
	}
	v: [dynamic]f64
	for k in 0 ..< 10 do append(&v, save(&m, &texts[k % notes], k % notes, k))
	line("save one note", fmt.tprintf("%.1f ms (middle of 10)", med(v[:])))
	for part in 0 ..< 4 {
		clear(&v)
		when #config(SETTLE_OFF, false) do m.settle = 0 // -define:SETTLE_OFF=true: as if a minute passed between saves
		for k in 0 ..< saves / 4 do append(&v, save(&m, &texts[0], 0, 1000 + part * saves + k))
		items: [dynamic]md.Memory_Item
		t = time.tick_now()
		md.memory_recall(&m, "marker3end", "", &items)
		r := ms(t)
		line(fmt.tprintf("%d more saves of one", saves / 4), fmt.tprintf("%.1f ms each, last %.1f; recall %.1f ms, %d results; store %.1f MB", med(v[:]), len(v) > 0 ? v[len(v) - 1] : 0, r, len(items), folder_mb(m.root)))
		md.memory_items_clear(&items)
		delete(items)
	}
	has :: proc(m: ^md.Memory, q, rel: string) -> bool {
		items: [dynamic]md.Memory_Item
		defer delete(items)
		defer md.memory_items_clear(&items)
		md.memory_recall(m, q, "", &items)
		for i in items do if i.rel == rel do return true
		return false
	}
	old := fmt.tprintf("round%dtag", 1000 + 2)
	cur := fmt.tprintf("round%dtag", 1000 + 3 * saves + saves / 4 - 1)
	line("one note, old and new", fmt.tprintf("its replaced text is found: %v, its current text: %v", has(&m, old, texts[0].rel), has(&m, cur, texts[0].rel)))
	before := has(&m, "marker3end", texts[3].rel)
	kept := make([dynamic]md.Memory_Note)
	for n, i in texts do if i != 3 do append(&kept, n)
	kept[3].rel = "moved/new.md" // note 4, renamed
	md.memory_sync(&m, kept[:], true)
	line("delete and rename", fmt.tprintf("deleted note found before %v, after %v; renamed found at its old place %v, new place %v", before, has(&m, "marker3end", texts[3].rel), has(&m, "marker4end", "n4.md"), has(&m, "marker4end", "moved/new.md")))
	md.memory_close(&m)
	line("closed", "")
	t = time.tick_now()
	m = {}
	md.memory_open(&m, dir, nil)
	md.memory_sync(&m, kept[:], true)
	line("open again", fmt.tprintf("%.0f ms", ms(t)))
	md.memory_close(&m)
}

main :: proc() {
	if len(os.args) < 4 {
		fmt.println("pipeline-bench backend|memory <scratch dir> <notes> [saves]")
		os.exit(2)
	}
	dir, _ = filepath.join({os.args[2], os.args[1]})
	os.remove_all(dir)
	_ = os.make_directory_all(dir)
	notes, _ := strconv.parse_int(os.args[3])
	saves := 150
	if len(os.args) > 4 do saves, _ = strconv.parse_int(os.args[4])
	others()
	line("start", fmt.tprintf("%s, %d notes", os.args[1], notes))
	if os.args[1] == "models" { // what the two models hold, before any note
		m: md.Models
		ok := md.models_warm(&m)
		line("models loaded", fmt.tprintf("%v; names %v %.0f ms, meaning %v %.0f ms", ok, m.ner_path, m.ner_ms, m.jina_path, m.jina_ms))
		md.models_destroy(&m)
		line("models closed", "")
	} else if os.args[1] == "memory" do bench_memory(notes, saves)
	else do bench_backend(notes, saves)
}
