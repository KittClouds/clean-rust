package foundry_bench

// One benchmark for the original Foundry and its a002 copies: the packages come in through the collections
// `fcat`, `fsyn` and `fsea`, so the same code measures both. See bench.ps1.
//
//   foundry-bench <tree> <vault> <label> [memory limit MB]
//
// The tree must be a throwaway copy made by prep.py: files in it are edited and deleted.

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"
import win "core:sys/windows"
import fc "fcat:src"
import fs "fsyn:src"
import fe "fsea:src"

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

private_mb :: proc "contextless" () -> f64 {
	m: MEM_EX
	m.cb = size_of(MEM_EX)
	GetProcessMemoryInfo(win.GetCurrentProcess(), &m, m.cb)
	return f64(m.PrivateUsage) / 1e6
}

ft :: proc "contextless" (f: win.FILETIME) -> u64 {return u64(f.dwHighDateTime) << 32 | u64(f.dwLowDateTime)}

// Cumulative busy and total time of the machine, and busy time of this process (100 ns units, all cores).
cpu_times :: proc "contextless" () -> (busy, total, own: u64) {
	i, k, u, c, e, pk, pu: win.FILETIME
	GetSystemTimes(&i, &k, &u)
	win.GetProcessTimes(win.GetCurrentProcess(), &c, &e, &pk, &pu)
	return ft(k) + ft(u) - ft(i), ft(k) + ft(u), ft(pk) + ft(pu)
}

peak_kb: u64
limit_mb: f64 = 6000
phase_name: string

sampler :: proc() {
	for {
		p := private_mb()
		if u64(p * 1000) > sync.atomic_load(&peak_kb) do sync.atomic_store(&peak_kb, u64(p * 1000))
		if p > limit_mb {
			fmt.printfln("%-22s STOPPED: private memory passed %.0f MB", phase_name, limit_mb)
			os.exit(3)
		}
		time.sleep(2 * time.Millisecond)
	}
}

Phase :: struct {t: time.Tick, busy, total, own: u64}

begin :: proc(name: string) -> (p: Phase) {
	phase_name = name
	sync.atomic_store(&peak_kb, u64(private_mb() * 1000))
	p.busy, p.total, p.own = cpu_times()
	p.t = time.tick_now()
	return
}

ms_since :: proc(t: time.Tick) -> f64 {return time.duration_milliseconds(time.tick_since(t))}

finish :: proc(p: Phase, note: string = "") -> f64 {
	ms := ms_since(p.t)
	b, t, o := cpu_times()
	others := 100 * (f64(b - p.busy) - f64(o - p.own)) / max(1, f64(t - p.total)) if t > p.total else 0
	peak := f64(sync.atomic_load(&peak_kb)) / 1000
	note := strings.clone(note)
	defer delete(note)
	free_all(context.temp_allocator)
	fmt.printfln("%-22s %10.1f ms  peak %7.0f MB  after %7.0f MB  other cpu %3.0f%%  %s", phase_name, ms, max(peak, private_mb()), private_mb(), max(0, others), note)
	return ms
}

median :: proc(v: []f64) -> f64 {
	if len(v) == 0 do return 0
	s := slice.clone(v, context.temp_allocator)
	slice.sort(s)
	return s[len(s) / 2]
}

vault_mb :: proc(cat: ^fc.Catalog_Store) -> f64 {return f64(cat.vault.state.hwm_offset) / 1e6}

Target :: struct {path, name: string, id: u64, at, body_at: int} // the first procedure, and just after its opening line

main :: proc() {
	if len(os.args) < 4 {
		fmt.eprintln("foundry-bench <tree> <vault> <label> [memory limit MB]")
		os.exit(2)
	}
	tree, vault := os.args[1], os.args[2]
	if len(os.args) > 4 do limit_mb, _ = strconv.parse_f64(os.args[4])
	os.remove_all(vault)
	thread.create_and_start(sampler)
	fmt.printfln("== %s, tree %s, private memory at start %.0f MB", os.args[3], tree, private_mb())

	cat, ok := fc.catalog_init(vault)
	if !ok {fmt.eprintln("no vault"); os.exit(1)}
	wt, _ := fc.catalog_register_worktree(cat, "bench", tree, 0x01, false)
	sr := fs.syntax_resolver_init()
	eng := fe.foundry_search_init(cat, sr)
	fe.host_token_register(&eng.registry, "t", "bench", 0x01, .Owner)

	step :: proc(cat: ^fc.Catalog_Store, wt: fc.Worktree_Id, eng: ^fe.Foundry_Search_Engine) -> (scan, apply: f64, n: int) {
		t := time.tick_now()
		_, cj, _ := fc.catalog_scan_worktree(cat, wt)
		scan = ms_since(t)
		n = len(cj.entries)
		t = time.tick_now()
		fe.foundry_index_apply_journal(eng, cj)
		apply = ms_since(t)
		fc.change_journal_destroy(&cj)
		return
	}

	p := begin("first scan")
	_, cj, _ := fc.catalog_scan_worktree(cat, wt)
	finish(p, fmt.tprintf("%d files, vault %.0f MB", len(cj.entries), vault_mb(cat)))
	p = begin("first index")
	fe.foundry_index_apply_journal(eng, cj)
	fc.change_journal_destroy(&cj)
	finish(p, fmt.tprintf("%d symbols, %d links", len(eng.sym_meta), eng.graph.live_edges))

	// Files to edit: evenly spread .odin and .rs files that hold a procedure with a body.
	targets := make([dynamic]Target)
	nf := len(cat.files)
	for i := 0; i < nf && len(targets) < 60; i += max(1, nf / 90) {
		f := cat.files[i]
		snap, has := &sr.snapshots[f.file_id]
		if !has || (f.lang != .Odin && f.lang != .Rust) do continue
		data, err := os.read_entire_file(f.full_path, context.temp_allocator)
		if err != nil do continue
		for s in snap.symbols {
			if s.kind != .Proc || !strings.has_suffix(s.signature, "{") do continue
			nl := strings.index_byte(string(data)[s.span_start:], '\n')
			if nl < 0 do break
			append(&targets, Target{strings.clone(f.full_path), strings.clone(s.name), s.stable_id, int(s.span_start), int(s.span_start) + nl + 1})
			break
		}
	}
	free_all(context.temp_allocator)

	p = begin("no change")
	v: [3]f64
	for &x in v {a, b, _ := step(cat, wt, eng); x = a + b}
	finish(p, fmt.tprintf("each %.1f ms", median(v[:])))

	edit :: proc(t: Target, at: int, line: string) {
		data, _ := os.read_entire_file(t.path, context.temp_allocator)
		s := string(data)
		_ = os.write_entire_file(t.path, transmute([]u8)strings.concatenate({s[:at], line, s[at:]}, context.temp_allocator))
	}

	kinds := [?]string{"one-file edit", "comment-only edit", "new procedure"}
	for kind, k in kinds {
		p = begin(kind)
		scans, applies: [dynamic]f64
		n := 0
		for i in 0 ..< 5 {
			t := targets[(k * 5 + i) % len(targets)]
			switch k {
			case 0: edit(t, t.body_at, fmt.tprintf("bench_local_%d(%d);\n", i, i))
			case 1: edit(t, 0, fmt.tprintf("// bench note %d\n", i))
			case 2: edit(t, t.at, fmt.tprintf(strings.has_suffix(t.path, ".odin") ? "bench_new_%d :: proc(x: int) {{}}\n" : "fn bench_new_%d(x: i64) {{}}\n", i))
			}
			a, b, c := step(cat, wt, eng)
			append(&scans, a)
			append(&applies, b)
			n += c
		}
		finish(p, fmt.tprintf("each %.1f ms = scan %.1f + apply %.1f, %d changed", median(scans[:]) + median(applies[:]), median(scans[:]), median(applies[:]), n))
	}

	// Queries: names spread over the symbols, and two-word text queries.
	q := make([dynamic]string)
	for i := 0; i < nf && len(q) < 40; i += max(1, nf / 40) {
		if snap, has := &sr.snapshots[cat.files[i].file_id]; has && len(snap.symbols) > 0 do append(&q, strings.clone(snap.symbols[len(snap.symbols) / 2].name))
	}
	words := [?]string{"read file", "parse error", "hash bytes", "write receipt", "open store"}
	for w in words do append(&q, w)
	p = begin("queries")
	qt := make([dynamic]f64)
	found := 0
	for s, i in q {
		t := time.tick_now()
		r := fe.foundry_search_query(eng, "t", s, nil, 10, true)
		append(&qt, ms_since(t))
		if i < len(q) - len(words) do for h in r.hits do if strings.has_suffix(h.qualified_name, s) {found += 1; break}
		fe.foundry_search_result_destroy(&r)
		free_all(context.temp_allocator)
	}
	finish(p, fmt.tprintf("median %.2f ms, slowest %.2f ms, name found %d of %d", median(qt[:]), slice.max(qt[:]), found, len(q) - len(words)))

	gone := targets[len(targets) - 1]
	os.remove(gone.path)
	p = begin("delete a file")
	a, b, _ := step(cat, wt, eng)
	_, still := eng.sym_meta[gone.id]
	finish(p, fmt.tprintf("each %.1f ms = scan %.1f + apply %.1f, still searchable: %v", a + b, a, b, still))

	// Memory that never comes back: many edits of the same few files, up to 40 seconds.
	settled := private_mb()
	p = begin("repeated edits")
	n := 0
	for n < 200 && ms_since(p.t) < 40_000 {
		t := targets[15 + n % 10] if len(targets) > 26 else targets[n % (len(targets) - 1)]
		edit(t, t.body_at, fmt.tprintf("bench_again_%d(%d);\n", n, n))
		step(cat, wt, eng)
		free_all(context.temp_allocator)
		n += 1
	}
	finish(p, fmt.tprintf("%d edits, %+.2f MB each, vault %.1f MB", n, (private_mb() - settled) / f64(max(1, n)), vault_mb(cat)))
	os.exit(0)
}
