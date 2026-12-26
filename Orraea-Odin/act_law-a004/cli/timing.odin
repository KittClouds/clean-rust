package main

import al "../src"
import "core:fmt"
import "core:os"
import "core:slice"
import "core:strings"
import win "core:sys/windows"
import "core:time"

foreign import kernel32 "system:Kernel32.lib"
@(default_calling_convention = "system")
foreign kernel32 {
	GetSystemTimes :: proc(idle, kernel, user: ^win.FILETIME) -> win.BOOL ---
}

BATCHES :: 101

Timed :: struct {
	eco:     al.Ecology,
	obs:     [al.CAP]al.Obs,
	bench:   al.Bench,
	x, y:    [256]i32,
	xc, r:   [256]i32,
	bin:     [16]i64,
	fold:    [al.DIM]i64,
	bent:    [al.MAX_LAWS]al.Law_Atom,
	n_bent:  int,
	i:       int,
	seen:    u64,
}

// Time per call in picoseconds, middle and 95th percentile of the batches.
measure :: proc(b: ^strings.Builder, q: ^Timed, name: string, reps: int, f: proc(q: ^Timed)) {
	took: [BATCHES]int
	for _ in 0 ..< 3 * reps {f(q)}
	for &t in took {
		from := time.tick_now()
		for _ in 0 ..< reps {f(q)}
		t = int(time.duration_nanoseconds(time.tick_since(from))) * 1000 / reps
	}
	slice.sort(took[:])
	p50, p95 := took[BATCHES / 2], took[BATCHES * 95 / 100]
	fmt.sbprintf(b, ",\n \"%s\": {{\"p50_ps\": %d, \"p95_ps\": %d}}", name, p50, p95)
	fmt.printfln("%-20s p50 %8d.%d ns  p95 %8d.%d ns", name, p50 / 1000, p50 % 1000 / 100, p95 / 1000, p95 % 1000 / 100)
}

// Share of all processors in use over 0.8 s, in tenths of a percent.
host_load :: proc() -> int {
	read :: proc() -> (idle, all: u64) {
		i, k, u: win.FILETIME
		GetSystemTimes(&i, &k, &u)
		ticks :: proc(t: win.FILETIME) -> u64 {return u64(t.dwHighDateTime) << 32 | u64(t.dwLowDateTime)}
		return ticks(i), ticks(k) + ticks(u) // kernel time includes idle time
	}
	idle, all := read()
	time.sleep(800 * time.Millisecond)
	idle2, all2 := read()
	return 1000 - int((idle2 - idle) * 1000 / max(all2 - all, 1))
}

run_timing :: proc(dir: string) -> int {
	before := host_load()
	for wait := 0; before > 150 && wait < 25; wait += 1 {before = host_load()} // up to 20 s for a quiet moment
	win.SetThreadPriority(win.GetCurrentThread(), 2)
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	q := new(Timed)
	defer free(q)
	w := al.world(4)
	al.fill_world(&w, 1, &q.obs)
	al.make_bench(1, &q.bench)
	rng := al.Rng{3}
	for i in 0 ..< 256 {
		q.x[i] = al.between(&rng, -16, 15)
		q.y[i] = 7 * q.x[i] - 11 + al.between(&rng, -2, 2)
	}
	for &v in q.bin {v = i64(al.below(&rng, 1000))}
	al.observe(&q.eco, q.obs[:])
	q.fold, _ = al.fold_query_checked(&q.bench.heads[0], q.bench.keys[:al.SEEDS])
	measure(&b, q, "EVAL_LAW", 100_000, proc(q: ^Timed) {
		q.i = (q.i + 1) & (al.CAP - 1)
		g, _ := al.eval_law(al.c0(0, 0, 2, 4, -3), q.eco.obs[q.i])
		q.seen += u64(g)
	})
	measure(&b, q, "FIT_AFFINE_ZDIV", 20, proc(q: ^Timed) {
		m, bias := al.fit_l1_affine_zero_div(q.x[:], q.y[:], q.xc[:], q.r[:])
		q.seen += u64(m + bias)
	})
	measure(&b, q, "WHT16_MASK", 10_000, proc(q: ^Timed) {
		q.i += 1
		q.bin[q.i & 15] += 1
		q.seen += u64(al.wht16_int(q.bin)[0])
	})
	measure(&b, q, "PROPOSE_ANALYTIC", 1, proc(q: ^Timed) {
		best := al.propose_analytic(&q.eco)
		q.seen += u64(best.score)
	})
	// A pair that refitting one law at a time leaves bent, from the bent state each time.
	bent := al.World{laws = {0 = al.c0(1, 0, -5, -5, -1), 1 = al.c2(1, 1, 15, -1, -10)}, n_law = 2}
	al.fill_world(&bent, 2, &q.obs)
	q.eco = {}
	al.observe(&q.eco, q.obs[:])
	al.learn(&q.eco)
	al.re_equilibrate_laws(&q.eco)
	q.bent, q.n_bent = q.eco.active, q.eco.n_active
	measure(&b, q, "REFIT_PAIRS_BENT", 1, proc(q: ^Timed) {
		q.eco.active, q.eco.n_active = q.bent, q.n_bent
		al.rebuild(&q.eco)
		q.seen += u64(al.refit_pairs(&q.eco))
	})
	// The same call where the laws are already right and only noise is left.
	al.fill_noisy(&w, 9, &q.obs)
	q.eco = {}
	q.eco.active[0], q.eco.active[1], q.eco.n_active = w.laws[0], w.laws[1], 2
	al.observe(&q.eco, q.obs[:])
	measure(&b, q, "REFIT_PAIRS_NOISE", 1, proc(q: ^Timed) {q.seen += u64(al.refit_pairs(&q.eco))})
	measure(&b, q, "FOLD_QUERY_16H", 1000, proc(q: ^Timed) {
		q.i += 1
		f, _ := al.fold_query_checked(&q.bench.heads[q.i & 3], q.bench.keys[:al.SEEDS])
		q.seen += u64(f[0])
	})
	measure(&b, q, "SCAN_512_KEYS", 100, proc(q: ^Timed) {
		q.fold[0] += 1
		s := al.screen_local(&q.fold, &q.bench.keys)
		q.seen += s[0]
	})

	after := host_load()
	quiet := max(before, after) <= 150
	info := win.PROCESS_MEMORY_COUNTERS{cb = size_of(win.PROCESS_MEMORY_COUNTERS)}
	win.GetProcessMemoryInfo(win.GetCurrentProcess(), &info, size_of(info))
	verdict := "QUIET_HOST" if quiet else "QUIET_HOST_BLOCKED"
	text := fmt.tprintf("{{\n \"host\": \"%s\",\n \"cpu_before_permille\": %d,\n \"cpu_after_permille\": %d,\n \"peak_working_set_bytes\": %d%s,\n \"folded\": %d\n}}\n", verdict, before, after, info.PeakWorkingSetSize, strings.to_string(b), q.seen & 1)
	if os.write_entire_file(fmt.tprintf("%s/timing.json", dir), transmute([]u8)text) != nil {return 2}
	fmt.printfln("%s cpu_before=%d.%d%% cpu_after=%d.%d%% peak_mib=%d", verdict, before / 10, before % 10, after / 10, after % 10, info.PeakWorkingSetSize >> 20)
	return 0
}
