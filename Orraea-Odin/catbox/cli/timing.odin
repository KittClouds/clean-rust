package main

import cb "../src"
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

BATCHES :: 401

Bench :: struct {
	c:    cb.Chain,
	seen: u64,
}

// Time per call in picoseconds, middle and 95th percentile of the batches.
measure :: proc(b: ^strings.Builder, q: ^Bench, name: string, f: proc(q: ^Bench)) {
	took := make([]int, BATCHES)
	defer delete(took)
	REPS :: 20
	for _ in 0 ..< 50 * REPS { f(q) }
	for &t in took {
		from := time.tick_now()
		for _ in 0 ..< REPS { f(q) }
		t = int(time.duration_nanoseconds(time.tick_since(from))) * 1000 / REPS
	}
	slice.sort(took)
	p50, p95 := took[BATCHES / 2], took[BATCHES * 95 / 100]
	fmt.sbprintf(b, ",\n \"%s\": {{\"p50_ps\": %d, \"p95_ps\": %d}}", name, p50, p95)
	fmt.printfln("%-28s p50 %6d.%d ns  p95 %6d.%d ns", name, p50 / 1000, p50 % 1000 / 100, p95 / 1000, p95 % 1000 / 100)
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
	call :: #force_inline proc(q: ^Bench, r: cb.Request) { q.seen += u64(cb.run(&q.c, r).val_v_i64) }
	measure(&b, q, "CAT4_PARITY", proc(q: ^Bench) { call(q, {op = .CAT_PARITY, a = 1}) })
	measure(&b, q, "WIGNER_5Q_CHSH", proc(q: ^Bench) { call(q, {op = .CHSH_UNDO_ALL}) })
	measure(&b, q, "WIGNER_5Q_ASK_FRIEND", proc(q: ^Bench) { call(q, {op = .CHSH_ASK_FRIEND}) })
	measure(&b, q, "LEGGETT_GARG", proc(q: ^Bench) { // K3 and K4
		call(q, {op = .LEGGETT_GARG, a = 3})
		call(q, {op = .LEGGETT_GARG, a = 4})
	})
	measure(&b, q, "BIASED_POLY", proc(q: ^Bench) { for k in u8(0) ..< 4 { call(q, {.BIASED_POLY, k, 10, 128, 1}) } }) // all four codes
	measure(&b, q, "BIASED_POLY_COUNTED", proc(q: ^Bench) { for k in u8(4) ..< 8 { call(q, {.BIASED_POLY, k, 10, 128, 1}) } })
	measure(&b, q, "ECC_HEISENBERG", proc(q: ^Bench) { call(q, {op = .ECC_SENSE, a = 2, b = 1}) })
	measure(&b, q, "POINCARE_CYCLE", proc(q: ^Bench) { for t in u8(0) ..= 4 { call(q, {op = .POINCARE, a = t}) } })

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
