package main

import sy "../src"
import st "../stab"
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
	k:    Bench,
	s:    st.State,
	by:   sy.Healer,
	rate: int,
	i:    int,
	seen: int,
}

// One healing, the drawing of the damage included.
heal_next :: proc(q: ^Timed) {
	q.i += 1
	sy.draw_flips(&q.k.g, u64(q.i), q.rate if q.rate != 0 else 800, q.k.mishaps[:])
	sy.particles(&q.k.g, q.k.mishaps[:], q.k.marks[:])
	sy.heal_one(&q.k.p, q.by, &q.k.g, q.k.marks[:], nil, q.k.fix[:])
	q.seen += int(q.k.fix[0])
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
	fmt.printfln("%-22s p50 %8d.%d ns  p95 %8d.%d ns", name, p50 / 1000, p50 % 1000 / 100, p95 / 1000, p95 % 1000 / 100)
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
	st.init(&q.s, 1024, 1)
	for i in 0 ..< 30_000 {run_op(&q.s, draw_op(1, i, 1024))}
	measure(&b, q, "CX_1024", 1000, proc(q: ^Timed) {
		q.i += 1
		st.cx(&q.s, q.i & 1023, (q.i + 511) & 1023)
	})
	measure(&b, q, "MEASURE_1024", 5, proc(q: ^Timed) {
		q.i += 1
		p: st.Pauli
		st.put(&p, q.i & 1023, .X if q.i & 1024 == 0 else .Z)
		minus, _ := st.measure(&q.s, &p)
		q.seen += int(minus)
	})
	sy.graph_init(&q.k.g, .FLIP, 13)
	for by in sy.Healer {
		q.by = by
		measure(&b, q, "UNION_D13_8PCT" if by == .UNION else "MATCH_D13_8PCT", 20, heal_next)
	}
	sy.graph_init(&q.k.g, .FLIP, 9, 9)
	q.rate = 200
	for by in sy.Healer {
		q.by = by
		measure(&b, q, "UNION_D9_9ROUNDS_2PCT" if by == .UNION else "MATCH_D9_9ROUNDS_2PCT", 5, heal_next)
	}
	after := host_load()
	quiet := max(before, after) <= 150
	info := win.PROCESS_MEMORY_COUNTERS{cb = size_of(win.PROCESS_MEMORY_COUNTERS)}
	win.GetProcessMemoryInfo(win.GetCurrentProcess(), &info, size_of(info))
	verdict := "QUIET_HOST" if quiet else "QUIET_HOST_BLOCKED"
	text := fmt.tprintf("{{\n \"host\": \"%s\",\n \"cpu_before_permille\": %d,\n \"cpu_after_permille\": %d,\n \"peak_working_set_bytes\": %d%s,\n \"seen\": %d\n}}\n", verdict, before, after, info.PeakWorkingSetSize, strings.to_string(b), q.seen & 1)
	if os.write_entire_file(fmt.tprintf("%s/timing.json", dir), transmute([]u8)text) != nil {return 2}
	fmt.printfln("%s cpu_before=%d.%d%% cpu_after=%d.%d%% peak_mib=%d", verdict, before / 10, before % 10, after / 10, after % 10, info.PeakWorkingSetSize >> 20)
	return 0
}
