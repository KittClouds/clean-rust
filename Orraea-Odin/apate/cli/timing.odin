package main

import ap "../src"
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

BATCHES :: 201

Bench :: struct {
	states: [ap.Kind]ap.State,
	n:      u32,
	seen:   u64,
}

// Time per call in picoseconds, middle and 95th percentile of the batches.
measure :: proc(b: ^strings.Builder, q: ^Bench, name: string, f: proc(q: ^Bench)) {
	took := make([]int, BATCHES)
	defer delete(took)
	REPS :: 200
	for _ in 0 ..< 10 * REPS { f(q) }
	for &t in took {
		from := time.tick_now()
		for _ in 0 ..< REPS { f(q) }
		t = int(time.duration_nanoseconds(time.tick_since(from))) * 1000 / REPS
	}
	slice.sort(took)
	p50, p95 := took[BATCHES / 2], took[BATCHES * 95 / 100]
	fmt.sbprintf(b, ",\n \"%s\": {{\"p50_ps\": %d, \"p95_ps\": %d}}", name, p50, p95)
	fmt.printfln("%-28s p50 %7d.%d ns  p95 %7d.%d ns", name, p50 / 1000, p50 % 1000 / 100, p95 / 1000, p95 % 1000 / 100)
}

// Share of all processors in use over 0.8 s, in tenths of a percent.
host_load :: proc() -> int {
	read :: proc() -> (idle, all: u64) {
		i, k, u: win.FILETIME
		GetSystemTimes(&i, &k, &u)
		ticks :: proc(t: win.FILETIME) -> u64 { return u64(t.dwHighDateTime) << 32 | u64(t.dwLowDateTime) }
		return ticks(i), ticks(k) + ticks(u) // kernel time includes idle time
	}
	idle, all := read()
	time.sleep(800 * time.Millisecond)
	idle2, all2 := read()
	return 1000 - int((idle2 - idle) * 1000 / max(all2 - all, 1))
}

run_timing :: proc(dir: string) -> int {
	before := host_load()
	for wait := 0; before > 150 && wait < 25; wait += 1 { before = host_load() } // up to 20 s for a quiet moment
	win.SetThreadPriority(win.GetCurrentThread(), 2)
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	q := new(Bench)
	defer free(q)
	measure(&b, q, "V3_TICK", proc(q: ^Bench) {
		q.n = q.n * 1664525 + 1013904223
		mask := ap.walsh(5) ~ (1 << (q.n >> 28)) ~ (1 << (q.n >> 20 & 15)) // up to two wrong signs
		key := ap.track(&q.states[.V3], .V3, mask)
		q.seen += u64(key)
	})
	measure(&b, q, "SHIELD_TICK", proc(q: ^Bench) {
		q.n = q.n * 1664525 + 1013904223
		mask := ap.walsh(5) ~ (1 << (q.n >> 28)) ~ (1 << (q.n >> 20 & 15)) // up to two wrong signs
		key := ap.track(&q.states[.SHIELD], .SHIELD, mask)
		key = ap.throw(.SHIELD, &q.states[.SHIELD].count, key, int(q.n >> 8 & 0xFFF) % ap.DIE)
		q.seen += u64(key)
	})
	measure(&b, q, "SHIELD_KNOWN_TICK", proc(q: ^Bench) {
		q.n = q.n * 1664525 + 1013904223
		mask := ap.walsh(5) ~ (1 << (q.n >> 28)) ~ (1 << (q.n >> 20 & 15)) // up to two wrong signs
		key := ap.track(&q.states[.SHIELD_KNOWN], .SHIELD_KNOWN, mask)
		key = ap.throw(.SHIELD_KNOWN, &q.states[.SHIELD_KNOWN].count, key, int(q.n >> 8 & 0xFFF) % ap.DIE)
		q.seen += u64(key)
	})

	after := host_load()
	quiet := max(before, after) <= 150
	info := win.PROCESS_MEMORY_COUNTERS{cb = size_of(win.PROCESS_MEMORY_COUNTERS)}
	win.GetProcessMemoryInfo(win.GetCurrentProcess(), &info, size_of(info))
	verdict := "QUIET_HOST" if quiet else "QUIET_HOST_BLOCKED"
	text := fmt.tprintf("{{\n \"host\": \"%s\",\n \"cpu_before_permille\": %d,\n \"cpu_after_permille\": %d,\n \"peak_working_set_bytes\": %d%s,\n \"folded\": %d\n}}\n", verdict, before, after, info.PeakWorkingSetSize, strings.to_string(b), q.seen & 1)
	if os.write_entire_file(fmt.tprintf("%s/timing.json", dir), transmute([]u8)text) != nil { return 2 }
	fmt.printfln("%s cpu_before=%d.%d%% cpu_after=%d.%d%% peak_mib=%d", verdict, before / 10, before % 10, after / 10, after % 10, info.PeakWorkingSetSize >> 20)
	return 0
}
