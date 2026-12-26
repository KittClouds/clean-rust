package main

import "core:fmt"
import "core:slice"
import "core:strings"
import "core:time"
import tb "../../tubulina/src"
import tb2 "../src"

SAMPLES :: 1001
QUIET   :: 15 // percent of the machine that other programs may use

Bench :: struct {
	name:  string,
	batch: int,
	run:   proc(ch: ^tb.Chain, n: int) -> u64,
}

BENCHES := [?]Bench{
	{"CA_STEP_A001", 256, proc(ch: ^tb.Chain, n: int) -> u64 {
		l := random_lattice(1)
		tb.ca_run(&l, n)
		return l[0]
	}},
	{"CA_STEP_BEST_RULE", 256, proc(ch: ^tb.Chain, n: int) -> u64 {
		l := random_lattice(1)
		tb2.best_rule_run(&l, n)
		return l[0]
	}},
	{"CA_STEP_WITH_NOTE", 256, proc(ch: ^tb.Chain, n: int) -> u64 {
		l := random_lattice(1)
		g := tb2.log_init(&l)
		for _ in 0..<n { _ = tb2.log_step(&g, &l) }
		return l[0] ~ u64(g.note[n])
	}},
	{"REPAIR_64_TICKS", 4, proc(ch: ^tb.Chain, n: int) -> (x: u64) {
		l := random_lattice(1)
		g := tb2.log_init(&l)
		for t in 0..<64 {
			if t == 30 { l[5] ~= 1 << 40 }
			_ = tb2.log_step(&g, &l)
		}
		for _ in 0..<n {
			damaged := l
			x ~= tb2.op_repair(ch, &g, &damaged).origin_root
		}
		return x
	}},
	{"TRAFFIC_32_MOTORS", 4, proc(ch: ^tb.Chain, n: int) -> (x: u64) {
		s := u64(9)
		for _ in 0..<n {
			t := rush(&s)
			x ~= tb2.op_traffic(ch, &t, tb2.POLICY_BEST).origin_root
		}
		return x
	}},
	{"LONG_WALK_120", 1, proc(ch: ^tb.Chain, n: int) -> (x: u64) {
		for _ in 0..<n {
			r := tb.ring_even(6)
			x ~= tb2.op_long_walk(ch, &r, 1, 120).origin_root
		}
		return x
	}},
}

// Up to 20 tries for a window in which other programs stay at or below QUIET before, during and after.
timing_run :: proc() -> string {
	ch := tb.chain_init()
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
			sink ~= bench.run(&ch, bench.batch) // warm-up
			for i in 0..<SAMPLES {
				t := time.tick_now()
				sink ~= bench.run(&ch, bench.batch)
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
	fmt.sbprintf(&s, " \"unit\": \"picoseconds per operation, CA steps without receipts, the others with; percentiles over %d batch averages\",\n \"operations\": {{", SAMPLES)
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
