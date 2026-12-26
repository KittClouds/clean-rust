package main

import kf "../src"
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

Bench :: struct {
	rig:  Rig,
	r:    u64,
	seen: u64,
}

// Time per call in picoseconds, middle and 95th percentile of the batches.
measure :: proc(b: ^strings.Builder, q: ^Bench, name: string, f: proc(q: ^Bench)) {
	took := make([]int, BATCHES)
	defer delete(took)
	REPS :: 10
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
	picture(.SCENE, &q.r, &q.rig.p)
	kf.draw(&q.rig.p, &q.rig.whole)
	measure(&b, q, "DRAW_WHOLE_SHEET", proc(q: ^Bench) { kf.draw(&q.rig.p, &q.rig.now); q.seen += u64(q.rig.now[9].v[5]) })
	measure(&b, q, "PAINT_ONE_CELL", proc(q: ^Bench) { q.seen += u64(kf.paint(&q.rig.now, kf.below(&q.r, kf.CELLS), {u8(q.r), 2, 3})) })
	measure(&b, q, "NOTHING_TO_HEAL", proc(q: ^Bench) { _, n := kf.heal(&q.rig.now); q.seen += u64(n) })
	measure(&b, q, "HEAL_HOLE_21X21", proc(q: ^Bench) {
		q.rig.now = q.rig.whole
		kf.hurt(&q.rig.now, .HOLE, kf.below(&q.r, 32), kf.below(&q.r, 32), 21, 21, &q.r)
		_, n := kf.heal(&q.rig.now)
		q.seen += u64(n)
	})
	measure(&b, q, "HEAL_SCRIBBLE_20X20", proc(q: ^Bench) {
		q.rig.now = q.rig.whole
		kf.hurt(&q.rig.now, .SCRIBBLE, kf.below(&q.r, 32), kf.below(&q.r, 32), 20, 20, &q.r)
		_, n := kf.heal(&q.rig.now)
		q.seen += u64(n)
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
