package main

import xl "../src"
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
	pool:        xl.Shared_Pool,
	spare:       xl.Shared_Pool,
	h:           Halves,
	y, resid:    [N]i32,
	dear, cheap: [N]i32,
	i:           int,
	seen:        i64,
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
	q.h = halves()
	if !world_pool(&q.pool, BANK[:6]) {return 2}
	noise := noise_of(.BELL, 77)
	q.y = values({.COMP_CHAIN2, F3, G3, -1})
	for i in 0 ..< N {
		q.y[i] += noise[i]
		q.dear[i], q.cheap[i] = dear_and_cheap(.POCKET, i64(XS0[i]), i64(XS1[i]))
	}
	measure(&b, q, "DRC_CHAIN3", 20_000, proc(q: ^Timed) {
		q.i += 1
		q.seen += xl.drc_check_chain3(BANK[:6], 0, 1 + q.i & 1, 3 + q.i & 1, DOM, DOM).range[2].hi
	})
	measure(&b, q, "COMMUTATOR_2", 1000, proc(q: ^Timed) {
		q.i += 1
		d, _ := xl.commutator_defect(BANK[q.i & 1], BANK[G3], XS0[:], XS1[:], CTXS[:])
		q.seen += d
	})
	measure(&b, q, "BUILD_POOL_6x128", 50, proc(q: ^Timed) {q.seen += i64(world_pool(&q.spare, BANK[:6]))})
	measure(&b, q, "COMPILE_FROM_POOL", 10, proc(q: ^Timed) {
		q.i += 1
		q.y[q.i & (N - 1)] ~= 1
		q.seen += xl.compile_from_pool(&q.pool, q.y[:], q.h.a[:], q.h.b[:], 6, 0, q.resid[:]).resid_l1
	})
	measure(&b, q, "CERTIFY_SUB_2D", 50, proc(q: ^Timed) {q.seen += i64(xl.certify_localized_sub_2d(q.dear[:], q.cheap[:], XS0[:], XS1[:], 0).covered)})
	measure(&b, q, "SHAPE_A004", 50, proc(q: ^Timed) {
		q.i += 1
		q.y[q.i & (N - 1)] ~= 1
		q.seen += i64(xl.residual_has_shape_a004(q.y[:], XS0[:], XS1[:], CTXS[:]))
	})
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
