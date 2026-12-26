package ntt_cli

import "core:fmt"
import "core:slice"
import "core:strings"
import "core:time"
import ntt "../src"

foreign import kernel32 "system:Kernel32.lib"
@(default_calling_convention = "system")
foreign kernel32 {
	GetSystemTimes :: proc(idle, kernel, user: ^u64) -> i32 ---
}

QUIET_PERCENT :: 15

// Load of the whole machine over half a second, in percent.
cpu_load :: proc() -> int {
	idle0, kernel0, user0, idle1, kernel1, user1: u64
	GetSystemTimes(&idle0, &kernel0, &user0)
	time.sleep(500 * time.Millisecond)
	GetSystemTimes(&idle1, &kernel1, &user1)
	total := (kernel1 - kernel0) + (user1 - user0) // kernel time includes idle time
	return int((total - (idle1 - idle0)) * 100 / max(total, 1))
}

Bench :: struct {
	c:                     ntt.Ctx,
	x, y:                  [512]i64,
	out:                   [512]i64,
	z:                     [512]i128,
	a, b, q, r:            []u64,
	save_a, save_b:        []u64,
	h, g:                  [64]u16,
	fir:                   ntt.Fir,
	n:                     int,
	digest:                ntt.Swifft_Digest,
	sink:                  u64,
}

Case :: struct {
	name:  string,
	n:     int, // size, or kernel length, or words
	per:   int, // divide the time by this many outputs
	run:   proc(s: ^Bench),
	setup: proc(s: ^Bench),
}

fir_direct :: proc(s: ^Bench) { s.fir, _ = ntt.fir_make(&s.c, s.y[:s.n], .DIRECT) }
fir_spectral :: proc(s: ^Bench) { s.fir, _ = ntt.fir_make(&s.c, s.y[:s.n], .SPECTRAL) }
fir_run :: proc(s: ^Bench) { s.sink += ntt.fir_push(&s.c, &s.fir, s.out[:256], s.x[:256]).result_u64 }
big_direct :: proc(s: ^Bench) { _, r := ntt.big_mul(&s.c, s.q, {false, s.a[:s.n]}, {false, s.b[:s.n]}, .DIRECT); s.sink += r.result_u64 }
big_spectral :: proc(s: ^Bench) { _, r := ntt.big_mul(&s.c, s.q, {false, s.a[:s.n]}, {false, s.b[:s.n]}, .SPECTRAL); s.sink += r.result_u64 }
points :: proc(s: ^Bench) { s.sink += ntt.poly_multipoint_eval(&s.c, s.q[:s.n], s.a[:s.n], s.b[:s.n]).result_u64 }
points_horner :: proc(s: ^Bench) { for v in s.b[:s.n] { s.sink += ntt.horner(s.a[:s.n], v) } }
divmod :: proc(s: ^Bench) { _, _, r := ntt.poly_divmod_checked(&s.c, s.q, s.r, s.a[:s.n], s.b[:s.n / 2]); s.sink += r.result_u64 }

CASES := [?]Case {
	{"DIF_DIT_256", 256, 1, proc(s: ^Bench) { ntt.cyclic_p1(&s.c.plan, s.a[:256], s.b[:256]); s.sink += s.a[0] }, nil},
	{"FUSED_NEG_256", 256, 1, proc(s: ^Bench) { ntt.negacyclic_p1(&s.c.plan, s.a[:256], s.b[:256]); s.sink += s.a[0] }, nil},
	{"P2_DIF_DIT_256", 256, 1, proc(s: ^Bench) { ntt.cyclic_p2(&s.c.plan, s.a[:256], s.b[:256]); s.sink += s.a[0] }, proc(s: ^Bench) { for i in 0 ..< 256 { s.a[i] %= ntt.P2; s.b[i] %= ntt.P2 } }},
	{"CRT2_256", 256, 1, proc(s: ^Bench) { s.sink += ntt.auto_cyclic_conv_signed(&s.c, s.z[:256], s.x[:256], s.y[:256]).result_u64 }, proc(s: ^Bench) { for i in 0 ..< 256 { s.x[i] = i64(max(i32)) - i64(i); s.y[i] = s.x[i] } }},
	{"HARVEY_12289_64", 64, 1, proc(s: ^Bench) { ntt.negacyclic_q(&s.c.q, &s.h, &s.g, false); s.sink += u64(s.h[0]) }, nil},
	{"SWIFFT_4_BLOCKS", 4, 1, proc(s: ^Bench) { s.sink += ntt.swifft_hash(&s.c, &s.digest, s.a[:4]).result_u64 }, nil},
	{"POLY_DIVMOD_128", 128, 1, divmod, nil},
	{"FIR_DIRECT_16", 16, 256, fir_run, fir_direct}, {"FIR_TRANSFORM_16", 16, 256, fir_run, fir_spectral},
	{"FIR_DIRECT_32", 32, 256, fir_run, fir_direct}, {"FIR_TRANSFORM_32", 32, 256, fir_run, fir_spectral},
	{"FIR_DIRECT_64", 64, 256, fir_run, fir_direct}, {"FIR_TRANSFORM_64", 64, 256, fir_run, fir_spectral},
	{"FIR_DIRECT_128", 128, 256, fir_run, fir_direct}, {"FIR_TRANSFORM_128", 128, 256, fir_run, fir_spectral},
	{"FIR_DIRECT_256", 256, 256, fir_run, fir_direct}, {"FIR_TRANSFORM_256", 256, 256, fir_run, fir_spectral},
	{"BIGINT_DIRECT_1024", 16, 1, big_direct, nil}, {"BIGINT_TRANSFORM_1024", 16, 1, big_spectral, nil},
	{"BIGINT_DIRECT_4096", 64, 1, big_direct, nil}, {"BIGINT_TRANSFORM_4096", 64, 1, big_spectral, nil},
	{"BIGINT_DIRECT_8192", 128, 1, big_direct, nil}, {"BIGINT_TRANSFORM_8192", 128, 1, big_spectral, nil},
	{"BIGINT_DIRECT_16384", 256, 1, big_direct, nil}, {"BIGINT_TRANSFORM_16384", 256, 1, big_spectral, nil},
	{"BIGINT_DIRECT_32768", 512, 1, big_direct, nil}, {"BIGINT_TRANSFORM_32768", 512, 1, big_spectral, nil},
	{"BIGINT_DIRECT_65536", 1024, 1, big_direct, nil}, {"BIGINT_TRANSFORM_65536", 1024, 1, big_spectral, nil},
	{"HORNER_128", 128, 1, points_horner, nil}, {"MULTIPOINT_128", 128, 1, points, nil},
	{"HORNER_512", 512, 1, points_horner, nil}, {"MULTIPOINT_512", 512, 1, points, nil},
	{"HORNER_2048", 2048, 1, points_horner, nil}, {"MULTIPOINT_2048", 2048, 1, points, nil},
}

SAMPLES :: 201
SAMPLE_NS :: 40_000 // calls are batched until one sample takes about this long

timing :: proc(out_dir: string) {
	s := new(Bench)
	s.c = must_ctx(14)
	block := make([]u64, 6 * 4096)
	s.a, s.b, s.q, s.r = block[:4096], block[4096:8192], block[8192:12288], block[12288:16384]
	s.save_a, s.save_b = block[16384:20480], block[20480:]
	rng := Rng{0x80}
	for i in 0 ..< 4096 { s.save_a[i], s.save_b[i] = next(&rng) % ntt.P1, next(&rng) % ntt.P1 }

	p50, p95: [len(CASES)]i64
	before, after, attempt := 0, 0, 0
	for attempt < 5 { // repeated only for a busy machine, never for the times
		attempt += 1
		before = cpu_load()
		for wait := 0; before > QUIET_PERCENT && wait < 10; wait += 1 { before = cpu_load() }
		for start := time.tick_now(); time.tick_since(start) < 300 * time.Millisecond; { s.sink = ntt.mix64(s.sink) } // wake the clock up
		for test, index in CASES {
			copy(s.a, s.save_a)
			copy(s.b, s.save_b)
			for i in 0 ..< 512 { s.x[i], s.y[i] = i64(s.a[i]) >> 40, i64(s.b[i]) >> 40 }
			s.n = test.n
			if test.setup != nil { test.setup(s) }
			batch := 1
			for {
				start := time.tick_now()
				for _ in 0 ..< batch { test.run(s) }
				if time.duration_nanoseconds(time.tick_since(start)) >= SAMPLE_NS || batch >= 1 << 20 { break }
				batch *= 2
			}
			buffer: [SAMPLES]i64
			times := buffer[:SAMPLES if batch > 1 else 51] // long calls need fewer samples to settle
			for &t in times {
				start := time.tick_now()
				for _ in 0 ..< batch { test.run(s) }
				t = time.duration_nanoseconds(time.tick_since(start)) * 1000 / i64(batch * test.per)
			}
			if s.fir.hop != 0 { ntt.fir_destroy(&s.fir) }
			slice.sort(times)
			p50[index], p95[index] = times[len(times) / 2], times[len(times) * 95 / 100]
		}
		after = cpu_load()
		if max(before, after) <= QUIET_PERCENT { break }
	}
	host := "QUIET_HOST" if max(before, after) <= QUIET_PERCENT else "QUIET_HOST_BLOCKED"
	b := strings.builder_make()
	fmt.sbprintf(&b, "{{\n  \"host\": \"%s\", \"attempts\": %d, \"cpu_before_percent\": %d, \"cpu_after_percent\": %d,\n  \"unit\": \"picoseconds per call; per sample for FIR\"", host, attempt, before, after)
	for test, i in CASES {
		fmt.sbprintf(&b, ",\n  \"%s\": {{\"p50\": %d, \"p95\": %d}}", test.name, p50[i], p95[i])
		fmt.printf("%-24s p50 %12d ps  p95 %12d ps\n", test.name, p50[i], p95[i])
	}
	fmt.sbprintf(&b, ",\n  \"sink\": %d\n}}\n", s.sink)
	fmt.printf("NTT_TIMING %s attempts=%d cpu_before=%d%% cpu_after=%d%%\n", host, attempt, before, after)
	write_file(out_dir, "ntt_timing.json", b.buf[:])
}
