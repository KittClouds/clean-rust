package main

import "core:fmt"
import "core:slice"
import "core:strings"
import "core:time"
import en "../src"

SAMPLES :: 1001
QUIET   :: 15 // percent of the machine that other programs may use

Bench :: struct {
	name:  string,
	batch: int,
	run:   proc(ch: ^en.Chain, st: ^en.State, rho: ^en.Rho, n: int) -> u64,
}

BENCHES := [?]Bench{
	{"REDUCED_RHO_7Q", 64, proc(ch: ^en.Chain, st: ^en.State, _: ^en.Rho, n: int) -> (x: u64) {
		for _ in 0..<n { r := en.op_reduced_rho(ch, st); x ~= r.origin_root }
		return x
	}},
	{"COLLISION_6STEP", 16, proc(ch: ^en.Chain, _: ^en.State, _: ^en.Rho, n: int) -> (x: u64) {
		for _ in 0..<n { r := en.op_collision(ch, 6, false); x ~= r.origin_root }
		return x
	}},
	{"DARWINISM_7Q", 16, proc(ch: ^en.Chain, _: ^en.State, _: ^en.Rho, n: int) -> (x: u64) {
		for _ in 0..<n { r := en.op_darwinism(ch, .BRANCHED); x ~= r.origin_root }
		return x
	}},
	{"DFS_4Q", 64, proc(ch: ^en.Chain, _: ^en.State, _: ^en.Rho, n: int) -> (x: u64) {
		for i in 0..<n { r := en.op_dfs(ch, .COLLECTIVE, i); x ~= r.origin_root }
		return x
	}},
	{"KRAUS_STEP", 512, proc(ch: ^en.Chain, _: ^en.State, rho: ^en.Rho, n: int) -> (x: u64) {
		for _ in 0..<n { r := en.op_kraus(ch, rho); x ~= r.origin_root }
		return x
	}},
}

// Up to 20 tries for a window in which other programs stay at or below QUIET before, during and after.
timing_run :: proc() -> string {
	st: en.State
	_ = en.collision_start(&st)
	_ = en.collision_forward(&st, 6)
	rho := en.reduced_rho_qubit0(&st)
	ch := en.chain_init()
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
			sink ~= bench.run(&ch, &st, &rho, bench.batch * 20) // warm-up
			for i in 0..<SAMPLES {
				t := time.tick_now()
				sink ~= bench.run(&ch, &st, &rho, bench.batch)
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
