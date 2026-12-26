package main

import q3 "../src"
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
	p16:           q3.Parity(16, 1),
	p64:           q3.Parity(64, 1),
	p256:          q3.Parity(256, 4),
	old:           q3.V2(16, 1),
	hot:           q3.One_Hot,
	tracker:       q3.Tracker,
	chain:         q3.Chain,
	clean, noisy:  [4]u64, // signs of key 5, without and with a third of them wrong
	n:             u64,
	seen:          u64,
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
	rng := q3.Rng{1}
	q.clean = q3.walsh_code(5, 256, 4)
	q.noisy = q.clean
	for i in 0 ..< 256 { if q3.chance(&rng, 30) { q.noisy[i >> 6] ~= 1 << uint(i & 63) } }
	q3.parity_step(&q.p16, q3.Sign.EITHER, [1]u64{q.clean[0] & 65535})
	q3.parity_step(&q.p64, q3.Sign.EITHER, [1]u64{q.clean[0]})
	q3.parity_step(&q.p256, q3.Sign.EITHER, q.clean)
	q3.v2_step(&q.old, false, [1]u64{q.clean[0] & 65535})
	measure(&b, q, "V3_PARITY_16_SKIP", proc(q: ^Bench) {
		k, _ := q3.parity_step(&q.p16, q3.Sign.EITHER, [1]u64{q.clean[0] & 65535})
		q.n += 1
		q.seen += u64(k)
	})
	measure(&b, q, "V3_PARITY_16_TRANSFORM", proc(q: ^Bench) {
		k, _ := q3.parity_step(&q.p16, q3.Sign.EITHER, [1]u64{q.noisy[0] & 65535}, true)
		q.n += 1
		q.seen += u64(k)
	})
	measure(&b, q, "V2_PARITY_16_NOISY", proc(q: ^Bench) {
		k, _ := q3.v2_step(&q.old, false, [1]u64{q.noisy[0] & 65535})
		q.n += 1
		q.seen += u64(k)
	})
	measure(&b, q, "V3_PARITY_64_TRANSFORM", proc(q: ^Bench) {
		k, _ := q3.parity_step(&q.p64, q3.Sign.EITHER, [1]u64{q.noisy[0]}, true)
		q.n += 1
		q.seen += u64(k)
	})
	measure(&b, q, "V3_PARITY_256_SKIP", proc(q: ^Bench) {
		k, _ := q3.parity_step(&q.p256, q3.Sign.EITHER, q.clean)
		q.n += 1
		q.seen += u64(k)
	})
	measure(&b, q, "V3_PARITY_256_TRANSFORM", proc(q: ^Bench) {
		k, _ := q3.parity_step(&q.p256, q3.Sign.EITHER, q.noisy, true)
		q.n += 1
		q.seen += u64(k)
	})
	measure(&b, q, "V3_ONE_HOT", proc(q: ^Bench) {
		k := q3.one_hot_step(&q.hot, u8(q.n >> 3) & 15)
		q.n += 1
		q.seen += u64(k)
	})
	measure(&b, q, "V3_SEALED_STEP", proc(q: ^Bench) {
		k := q3.step(&q.tracker, &q.chain, q.noisy[0] & 65535).root
		q.n += 1
		q.seen += u64(k)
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
