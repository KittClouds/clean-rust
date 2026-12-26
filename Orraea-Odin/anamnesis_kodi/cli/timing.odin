package main

import "core:fmt"
import "core:slice"
import "core:strings"
import "core:time"
import ak "../src"

SAMPLES :: 1001
QUIET   :: 15 // percent of the machine that other programs may use

Bench :: struct {
	name:  string,
	batch: int,
	run:   proc(ch: ^ak.Chain, book: ^ak.Codebook, n: int) -> u64,
}

BENCHES := [?]Bench{
	{"CODE5_REPAIR", 64, proc(ch: ^ak.Chain, _: ^ak.Codebook, n: int) -> (x: u64) {
		for i in 0..<n { r := ak.op_code5(ch, i, {4, 4}); x ~= r.origin_root }
		return x
	}},
	{"RECOHERENCE_6Q", 32, proc(ch: ^ak.Chain, _: ^ak.Codebook, n: int) -> (x: u64) {
		for i in 0..<n { r := ak.op_recoherence(ch, i & 15, .REPAIRED); x ~= r.origin_root }
		return x
	}},
	{"FEISTEL_CENSUS_T16", 2, proc(ch: ^ak.Chain, book: ^ak.Codebook, n: int) -> (x: u64) {
		for _ in 0..<n { r := ak.op_census(ch, book, 16); x ~= r.origin_root }
		return x
	}},
	{"MINIMAX_FIBER", 32, proc(ch: ^ak.Chain, _: ^ak.Codebook, n: int) -> (x: u64) {
		q := ak.Question_Set{m = 8, n = 6}
		copy(q.signature[:], []u16{24, 37, 16, 58, 11, 12, 15, 63})
		for _ in 0..<n { r := ak.op_minimax(ch, &q); x ~= r.origin_root }
		return x
	}},
	{"BASIS_RETRO_7Q", 16, proc(ch: ^ak.Chain, _: ^ak.Codebook, n: int) -> (x: u64) {
		for i in 0..<n { r := ak.op_basis(ch, .PARITY, 1 + i % 6, .X); x ~= r.origin_root }
		return x
	}},
}

// Up to 20 tries for a window in which other programs stay at or below QUIET before, during and after.
timing_run :: proc() -> string {
	book: ak.Codebook
	ch := ak.chain_init()
	sink: u64
	samples := new([len(BENCHES)][SAMPLES]i64)
	before, during, after := i64(-1), i64(-1), i64(-1)
	quiet, tries := false, 0
	for tries < 20 && !quiet {
		tries += 1
		a := load_now()
		time.sleep(time.Second)
		b := load_now()
		before, during, after = others_percent(a, b), -1, -1 // -1: not measured
		if before > QUIET { continue }
		for bench, k in BENCHES {
			sink ~= bench.run(&ch, &book, bench.batch * 20) // warm-up
			for i in 0..<SAMPLES {
				t := time.tick_now()
				sink ~= bench.run(&ch, &book, bench.batch)
				samples[k][i] = i64(time.tick_since(t)) * 1000 / i64(bench.batch)
			}
		}
		c := load_now()
		time.sleep(time.Second)
		d := load_now()
		during, after = others_percent(b, c), others_percent(c, d)
		quiet = during <= QUIET && after <= QUIET
	}
	s := strings.builder_make()
	fmt.sbprintf(&s, "{{\n \"status\": \"%s\",\n \"limit_percent\": %d,\n \"other_load_percent__before__during__after__or_-1_if_not_measured\": [%d, %d, %d],\n \"tries\": %d,\n", "QUIET" if quiet else "QUIET_HOST_BLOCKED", QUIET, before, during, after, tries)
	fmt.sbprintf(&s, " \"unit\": \"picoseconds per operation, receipt included; percentiles over %d batch averages\",\n \"operations\": {{", SAMPLES)
	if quiet {
		for bench, k in BENCHES {
			slice.sort(samples[k][:])
			p50, p95 := samples[k][SAMPLES / 2], samples[k][SAMPLES * 95 / 100]
			fmt.sbprintf(&s, "%s\n  \"%s\": {{\"batch\": %d, \"p50\": %d, \"p95\": %d}}", "" if k == 0 else ",", bench.name, bench.batch, p50, p95)
		}
	}
	fmt.sbprintf(&s, "\n }},\n \"sink\": \"%x\"\n}}\n", sink)
	fmt.print(strings.to_string(s))
	return strings.to_string(s)
}
