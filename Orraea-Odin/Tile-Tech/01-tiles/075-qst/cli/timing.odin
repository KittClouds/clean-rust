package main

import qst "../src"
import v2 "../v2"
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

BATCHES :: 801

Bench :: struct {
	s:      qst.Qst_State,
	from:   qst.Qst_State,
	c:      qst.Qst_Chain,
	rng:    u64,
	one:    v2.One_Hot,
	lst:    qst.Lst_State,
	p16:    v2.Parity(16, 1),
	p256:   v2.Parity(256, 4),
	ring:   v2.Ring,
	seen:   u64,
	turn:   u32,
	eager:  bool,
	noise:  [4]u64, // 32 wrong signs of 256
}

// Time per call in picoseconds, middle and 95th percentile of the batches.
measure :: proc(b: ^strings.Builder, q: ^Bench, name: string, f: proc(q: ^Bench)) {
	took := make([]int, BATCHES)
	defer delete(took)
	REPS :: 200
	for _ in 0 ..< 20 * REPS { f(q) }
	for &t in took {
		from := time.tick_now()
		for _ in 0 ..< REPS { f(q) }
		t = int(time.duration_nanoseconds(time.tick_since(from))) * 1000 / REPS
	}
	slice.sort(took)
	p50, p95 := took[BATCHES / 2], took[BATCHES * 95 / 100]
	fmt.sbprintf(b, ",\n \"%s\": {{\"p50_ps\": %d, \"p95_ps\": %d}}", name, p50, p95)
	fmt.printfln("%-28s p50 %4d.%d ns  p95 %4d.%d ns", name, p50 / 1000, p50 % 1000 / 100, p95 / 1000, p95 % 1000 / 100)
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
	q.s, q.lst, q.rng = qst.state_uniform(), qst.lst_start(), 1
	q.from = q.s
	q.from.re = {0 = 1, 1 = 1, 2 = 3}
	q.noise = {0x0101_0101_0101_0101, 0x0202_0202_0202_0202, 0x0404_0404_0404_0404, 0x0808_0808_0808_0808}

	measure(&b, q, "WHT_16_ZI", proc(q: ^Bench) {
		qst.wht_inplace_zi(&q.s.re, &q.s.im)
		for i in 0 ..< 16 { q.s.re[i] >>= 2 } // keeps the numbers small
		q.turn += 1
		if q.turn & 7 == 0 { q.s = qst.state_uniform() }
	})
	q.s = qst.state_uniform()
	measure(&b, q, "GROVER_CRYO_STEP", proc(q: ^Bench) { q.seen += qst.qst_grover_cryo_step(&q.s, &q.c, qst.GROVER_DEFAULT, 0x0820).result_u64 })
	measure(&b, q, "GROVER_CRYO_STEP_NO_WHT", proc(q: ^Bench) { q.seen += qst.qst_grover_cryo_step(&q.s, &q.c, {2, 3, 4, true}, 0x0820).result_u64 })
	q.s = qst.state_uniform()
	for _ in 0 ..< 4 { qst.qst_grover_cryo_step(&q.s, &q.c, qst.GROVER_DEFAULT, 32) }
	measure(&b, q, "GROVER_CRYO_STEP_FROZEN", proc(q: ^Bench) { q.seen += qst.qst_grover_cryo_step(&q.s, &q.c, qst.GROVER_DEFAULT, 32).result_u64 })
	q.s = qst.state_uniform()
	measure(&b, q, "PARITY_CRYO_STEP", proc(q: ^Bench) { // two keys in turn, so it never freezes
		q.turn += 1
		q.seen += qst.qst_parity_cryo_step(&q.s, &q.c, qst.PARITY_DEFAULT, 0x6996 if q.turn & 1 == 0 else 0x9669 ~ 0x5555).result_u64
	})
	q.s = qst.state_uniform()
	for _ in 0 ..< 2 { qst.qst_parity_cryo_step(&q.s, &q.c, qst.PARITY_DEFAULT, 0x6996) }
	measure(&b, q, "PARITY_CRYO_STEP_FROZEN", proc(q: ^Bench) { q.seen += qst.qst_parity_cryo_step(&q.s, &q.c, qst.PARITY_DEFAULT, 0x6996).result_u64 })
	measure(&b, q, "FEISTEL_QST_STEP", proc(q: ^Bench) {
		q.turn += 1
		if q.turn & 7 == 0 { q.s = qst.state_uniform() }
		q.seen += qst.feistel_qst_step(&q.s.re, &q.s.im, &q.c, u16(q.turn * 40503), 1).peak_mag_u64
	})
	measure(&b, q, "BORN_PRIME_128", proc(q: ^Bench) {
		s := q.from
		q.seen += qst.qst_born_step(&s.re, &s.im, &q.c, 0, qst.sm64(&q.rng)).result_u64
	})
	measure(&b, q, "LST_BASELINE_STEP", proc(q: ^Bench) { q.seen += qst.lst_cryo_step(&q.lst, &q.c, qst.LST_DEFAULT, 3).result_u64 })
	measure(&b, q, "V2_ONE_HOT_STEP", proc(q: ^Bench) { q.seen += v2.one_hot_receipt_step(&q.one, &q.c, 1 << (qst.sm64(&q.rng) & 1)).result_u64 })
	measure(&b, q, "V2_ONE_HOT_BARE", proc(q: ^Bench) {
		a, _ := v2.one_hot_step(&q.one, 1 << (qst.sm64(&q.rng) & 1))
		q.seen += u64(a)
	})
	measure(&b, q, "V2_PARITY_16_SKIP", proc(q: ^Bench) { q.seen += v2.parity16_step(&q.p16, &q.c, {}, 0x6996).result_u64 })
	measure(&b, q, "V2_PARITY_16_WHT", proc(q: ^Bench) { q.seen += v2.parity16_step(&q.p16, &q.c, {eager = true}, 0x6996).result_u64 })
	wide :: proc(q: ^Bench) {
		mask := v2.walsh_code(0xB7, 256, 4)
		for &m, i in mask { m ~= q.noise[i] }
		k, _ := v2.parity_step(&q.p256, v2.Policy{eager = q.eager}, mask)
		q.seen += u64(k)
	}
	measure(&b, q, "V2_PARITY_256_SKIP", wide)
	q.eager = true
	measure(&b, q, "V2_PARITY_256_WHT", wide)
	measure(&b, q, "V2_RING_STEP", proc(q: ^Bench) {
		q.turn += 1
		v2.ring_step(&q.ring, u16(q.turn * 40503), q.turn)
	})
	q.seen += q.ring.re[3]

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
