package main

import "core:fmt"
import "core:slice"
import "core:strings"
import "core:time"
import tb "../src"

SAMPLES :: 1001
QUIET   :: 15 // percent of the machine that other programs may use

Bench :: struct {
	name:  string,
	batch: int,
	run:   proc(ch: ^tb.Chain, n: int) -> u64,
}

BENCHES := [?]Bench{
	{"HELICAL_CA_STEP", 64, proc(ch: ^tb.Chain, n: int) -> (x: u64) {
		l := STATE
		for _ in 0..<n { x ~= tb.op_lattice(ch, &l, 1).origin_root }
		return x
	}},
	{"INSTABILITY_STEP", 256, proc(ch: ^tb.Chain, n: int) -> (x: u64) {
		t := tb.tip_init()
		for i in 0..<n { x ~= tb.op_instability(ch, &t, {credit = 1 if i & 31 < 16 else -1, plant_island = i & 7 == 0}).origin_root }
		return x
	}},
	{"TASEP_26MOTOR", 4, proc(ch: ^tb.Chain, n: int) -> (x: u64) {
		for _ in 0..<n {
			t := traffic_26()
			x ~= tb.op_motors(ch, &t, 18).origin_root
			_ = tb.track_set_tip(&t, 24)
			x ~= tb.op_motors(ch, &t, 200).origin_root
		}
		return x
	}},
	{"RING13_WALK", 4, proc(ch: ^tb.Chain, n: int) -> (x: u64) {
		for _ in 0..<n {
			r := tb.ring_even(6)
			x ~= tb.op_waveguide(ch, &r, 1, 16).origin_root
		}
		return x
	}},
	{"FROHLICH_120", 16, proc(ch: ^tb.Chain, n: int) -> (x: u64) {
		for i in 0..<n { x ~= tb.op_frohlich(ch, i64(4 + i & 31), 120).origin_root }
		return x
	}},
	{"SSH13_APPLY", 256, proc(ch: ^tb.Chain, n: int) -> (x: u64) {
		b := tb.ssh_bonds(tb.N_PROTO, tb.SEAM_CHIRAL)
		psi := tb.PSI_SEAM
		for i in 0..<n {
			psi[i & 7][0] ~= i64(x & 1)
			out := tb.ssh_apply(&b, &psi)
			x ~= u64(out[i & 7][0] + out[12][1]) + u64(i)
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
			sink ~= bench.run(&ch, bench.batch * 20) // warm-up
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
	fmt.sbprintf(&s, " \"unit\": \"picoseconds per operation, receipt included except for SSH13_APPLY; percentiles over %d batch averages\",\n \"operations\": {{", SAMPLES)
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
