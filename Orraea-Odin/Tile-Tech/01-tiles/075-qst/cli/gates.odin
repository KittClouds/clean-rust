package main

import cold "../cold"
import qst "../src"
import v2 "../v2"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strings"

GATES :: 11

GATE_NAMES := [GATES]string {
	"QST-G0 hygiene and determinism", "QST-G1 phase interference, quad phase and Born", "QST-G2 Rabi cure and noisy one-hot", "QST-G3 noisy phase parity",
	"QST-G4 ambiguity and fresh start", "QST-G5 FEISTEL mixing and growth walls", "QST-G6 receipts and snapshot", "QST-V1 skipping transforms is exact",
	"QST-V2 parity tournament", "QST-V3 one-hot tournament", "QST-V4 unlimited reversible mixing",
}

Report :: struct {
	checks, failures: [GATES]int,
	first:            [GATES]string,
	facts:            strings.Builder,
	count:            int,
}

check :: proc(r: ^Report, g: int, ok: bool, what: string) {
	r.checks[g] += 1
	if ok { return }
	r.failures[g] += 1
	if r.first[g] == "" { r.first[g] = what }
}

fact :: proc(r: ^Report, name: string, values: ..u64) {
	fmt.sbprintf(&r.facts, "%s\n  \"%s\": [", "," if r.count != 0 else "", name)
	for v, i in values { fmt.sbprintf(&r.facts, ", %d" if i != 0 else "%d", v) }
	strings.write_string(&r.facts, "]")
	r.count += 1
}

fact_list :: proc(r: ^Report, name: string, values: []$T) {
	wide := make([]u64, len(values), context.temp_allocator)
	for v, i in values { wide[i] = u64(v) }
	fact(r, name, ..wide)
}

run_gates :: proc(dir: string, track: ^mem.Tracking_Allocator) -> int {
	r: Report
	strings.builder_init(&r.facts)
	defer strings.builder_destroy(&r.facts)
	gate_0(&r, track)
	gate_1(&r)
	gate_2(&r)
	gate_3(&r)
	gate_4(&r)
	gate_5(&r)
	gate_6(&r)
	gate_v1_v2(&r)
	gate_v3(&r)
	gate_v4(&r)

	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "{\n \"gates\": [")
	bad, total := 0, 0
	for name, g in GATE_NAMES {
		fmt.sbprintf(&b, "%s\n  {{\"gate\": \"%s\", \"checks\": %d, \"failures\": %d, \"first_failure\": %q}}", "," if g != 0 else "", name, r.checks[g], r.failures[g], r.first[g])
		if r.failures[g] != 0 { fmt.printfln("%s: %d of %d checks failed, first: %s", name, r.failures[g], r.checks[g], r.first[g]) }
		bad += int(r.failures[g] != 0 || r.checks[g] == 0)
		total += r.checks[g]
	}
	fmt.sbprintf(&b, "\n ],\n \"facts\": {{%s\n }}\n}\n", strings.to_string(r.facts))
	if os.write_entire_file(fmt.tprintf("%s/qst_run_raw.json", dir), b.buf[:]) != nil { return 2 }
	fmt.printfln("GATES_FAILED=%d CHECKS=%d FACTS=%d", bad, total, r.count)
	return 0 if bad == 0 else 1
}

random_state :: proc(rng: ^u64, width: uint) -> (s: qst.Qst_State) {
	s = qst.state_uniform()
	for i in 0 ..< qst.N {
		s.re[i] = i64(qst.sm64(rng)) >> (64 - width)
		s.im[i] = i64(qst.sm64(rng)) >> (64 - width)
	}
	return
}

gate_0 :: proc(r: ^Report, track: ^mem.Tracking_Allocator) {
	check(r, 0, size_of(qst.Qst_Receipt_64) == 64 && align_of(qst.Qst_Receipt_64) == 64, "receipt layout")
	rng := u64(1)
	s, p, f, b := qst.state_uniform(), qst.state_uniform(), qst.state_uniform(), qst.state_uniform()
	lst := qst.lst_start()
	one: v2.One_Hot
	wide: v2.Parity(256, 4)
	small: v2.Parity(16, 1)
	ring := v2.ring_from(&s.re, &s.im)
	c: qst.Qst_Chain
	before, bytes := track.total_allocation_count, track.total_memory_allocated
	for i in 0 ..< 10_000 {
		w := qst.sm64(&rng)
		qst.qst_grover_cryo_step(&s, &c, qst.GROVER_DEFAULT, u16(w))
		qst.qst_parity_cryo_step(&p, &c, qst.PARITY_DEFAULT, u16(w))
		if i & 15 == 0 { f, b = qst.state_uniform(), qst.state_uniform() }
		qst.feistel_qst_step(&f.re, &f.im, &c, u16(w), u32(w >> 16))
		qst.qst_born_step(&b.re, &b.im, &c, uint(w >> 20 & 3), w)
		qst.lst_cryo_step(&lst, &c, qst.LST_DEFAULT, u8(w & 15))
		v2.one_hot_receipt_step(&one, &c, u16(w))
		v2.parity16_step(&small, &c, {}, u16(w))
		v2.parity_step(&wide, v2.Policy{}, [4]u64{w, ~w, w >> 7, w << 9})
		v2.ring_step(&ring, u16(w), u32(w >> 16))
	}
	check(r, 0, track.total_allocation_count == before && track.total_memory_allocated == bytes, "a hot call allocated")
	check(r, 0, c.epoch == 70_000, "a receipt went missing")
	fact(r, "hot_calls", 10_000, u64(track.total_allocation_count - before), c.root)
}

gate_1 :: proc(r: ^Report) {
	hits, all_keys := 0, 0
	for key in u8(0) ..< 16 {
		s := qst.state_uniform()
		qst.phase_kick_zi(&s.re, &s.im, qst.parity_code(key), 2)
		qst.wht_inplace_zi(&s.re, &s.im)
		total, peak, lane := qst.norm_and_peak_zi(&s.re, &s.im)
		one_shot := lane == key && peak == total
		all_keys += int(one_shot)
		if key == 11 { hits = int(one_shot) }
	}
	check(r, 1, hits == 1 && all_keys == 16, "one-shot parity")
	// Without signs all 16 answers look the same, so a guess is right for one key in 16.
	level := 0
	for key in u8(0) ..< 16 {
		s := qst.state_uniform()
		qst.phase_kick_zi(&s.re, &s.im, qst.parity_code(key), 2)
		_, _, lane := qst.norm_and_peak_zi(&s.re, &s.im)
		level += int(lane == key)
	}
	check(r, 1, level == 1, "the unsigned guess")
	fact(r, "one_shot_parity", u64(all_keys), u64(level))

	// (1, +i) and (1, -i) have equal magnitudes; half a turn back on lane 1 and one butterfly tell them apart.
	apart := 0
	for lane in uint(0) ..< 8 {
		for turns in ([2]u32{1, 3}) {
			s := qst.state_uniform()
			s.re = 0
			s.re[lane], s.re[lane + 8] = 1, 1
			qst.phase_kick_zi(&s.re, &s.im, 1 << (lane + 8), turns)
			qst.phase_kick_zi(&s.re, &s.im, 0xFF00, 3)
			qst.wht_inplace_zi(&s.re, &s.im)
			low, high := i64(0), i64(0)
			for i in 0 ..< 8 {
				low += s.re[i] * s.re[i] + s.im[i] * s.im[i]
				high += s.re[i + 8] * s.re[i + 8] + s.im[i + 8] * s.im[i + 8]
			}
			apart += int((low == 0) == (turns == 3) && (high == 0) == (turns == 1))
		}
	}
	check(r, 1, apart == 16, "quad phase")
	fact(r, "quad_phase", u64(apart))

	a7, bad7 := qst.born_frequency({0 = 1, 1 = 1, 2 = 1, 3 = 2}, 3, 0x20261224)
	b7, bad7b := qst.born_frequency({0 = 1, 1 = -1, 2 = 2, 3 = 1}, 2, 0x20261225)
	a11, bad11 := qst.born_frequency({0 = 1, 1 = 1, 2 = 3}, 2, 0x20261224)
	fact(r, "born_4_of_7", u64(a7), u64(b7))
	fact(r, "born_9_of_11", u64(a11))
	check(r, 1, bad7 + bad7b + bad11 == 0, "projection")
	near :: proc(hits, num, den: u64) -> bool { // within 6 parts in 1000
		return abs(i64(hits * den) - i64(num * qst.BORN_SHOTS)) * 1000 < i64(6 * den * qst.BORN_SHOTS)
	}
	check(r, 1, near(u64(a7), 4, 7) && near(u64(b7), 4, 7) && near(u64(a11), 9, 11), "frequency")

	// 2/7: symbols of two lanes, the first holding 1 + 1 of 7.
	rng, low := u64(0x20261224), u64(0)
	for _ in 0 ..< qst.BORN_SHOTS {
		re, im := qst.Lanes{0 = 1, 1 = 1, 2 = 1, 3 = 2}, qst.Lanes{}
		sym, total, chosen, status := qst.born_sample_and_project_subspace(&re, &im, 1, qst.sm64(&rng))
		low += u64(sym == 0)
		want := qst.Lanes{0 = 1, 1 = 1} if sym == 0 else qst.Lanes{2 = 1, 3 = 2}
		if re != want || total != 7 || chosen != (2 if sym == 0 else 5) || status != .COHERENT_ACTIVE { check(r, 1, false, "subspace projection") }
	}
	check(r, 1, near(low, 2, 7), "frequency of 2/7")
	fact(r, "born_2_of_7", low)

	// The exact edges: the last word below 2/7 of 2^64 and the first one above.
	edge := u64((u128(2) << 64) / 7)
	for w in ([2]u64{edge, edge + 1}) {
		re, im := qst.Lanes{0 = 1, 1 = 1, 2 = 1, 3 = 2}, qst.Lanes{}
		sym, _, _, _ := qst.born_sample_and_project_subspace(&re, &im, 1, w)
		check(r, 1, (sym == 0) == (w == edge), "edge of 2/7")
	}
	re, im: qst.Lanes
	_, _, _, none := qst.born_sample_and_project_subspace(&re, &im, 0, 1)
	re[4] = qst.SAFE_AMP_CEIL + 1
	kept := re
	_, _, _, over := qst.born_sample_and_project_subspace(&re, &im, 0, 1)
	check(r, 1, none == .REFUSED_ZERO_NORM && over == .REFUSED_OVERFLOW && re == kept, "Born refusals")
	re = qst.SAFE_AMP_CEIL
	im = -qst.SAFE_AMP_CEIL
	last, total, _, _ := qst.born_sample_and_project_subspace(&re, &im, 0, max(u64))
	check(r, 1, last == 15 && total == 1 << 53, "largest norm with the largest word")
}

NOISES := [4]u32{0, 5, 10, 15}

put_score :: proc(r: ^Report, name: string, s: qst.Score) {
	fact(r, name, u64(s.hits), u64(s.false_freezes), u64(s.freezes), u64(s.whts), u64(s.refused))
}

gate_2 :: proc(r: ^Report) {
	c: qst.Qst_Chain
	rabi := qst.rabi_versus_cryostasis(&c)
	fact_list(r, "rabi_share", rabi.share[:])
	fact(r, "rabi", u64(rabi.unitary.hits), u64(rabi.unitary.whts), u64(rabi.cryo.hits), u64(rabi.cryo.whts), u64(rabi.refused_at))
	check(r, 2, rabi.share[2] == 9613 && rabi.share[5] == 204, "Rabi peak and trough")
	check(r, 2, rabi.unitary.hits == 26 && rabi.unitary.whts == 80, "unitary on 40 ticks")
	check(r, 2, rabi.cryo.hits == 38 && rabi.cryo.whts == 8, "Cryostasis on 40 ticks")

	F1 := [4][3]u32{{19100, 0, 1600}, {19042, 0, 1960}, {18936, 0, 2510}, {18842, 3, 3340}}
	F2 := [4][3]u32{{19100, 0, 2400}, {19036, 0, 2970}, {18912, 0, 3850}, {18796, 0, 5170}}
	LST := [4]u32{19400, 19394, 19394, 19356}
	UNI := [4]u32{16358, 6064, 4850, 3948}
	// The inherited table is rounded to 0.01 % (2 hits) and 0.1 transforms per episode (10 in all).
	close :: proc(s: qst.Score, want: [3]u32) -> bool {
		return abs(i32(s.hits) - i32(want[0])) <= 1 && s.false_freezes == want[1] && abs(i32(s.whts) - i32(want[2])) <= 5
	}
	for pct, n in NOISES {
		c = {}
		t := qst.one_hot_tournament(20261224 + pct * 997, pct, &c)
		put_score(r, fmt.tprintf("one_hot.inherited.%d.f1", pct), t.f1)
		put_score(r, fmt.tprintf("one_hot.inherited.%d.f2", pct), t.f2)
		put_score(r, fmt.tprintf("one_hot.inherited.%d.unitary", pct), t.unitary)
		put_score(r, fmt.tprintf("one_hot.inherited.%d.lst", pct), t.lst)
		fact(r, fmt.tprintf("one_hot.inherited.%d.root", pct), c.root)
		check(r, 2, close(t.f1, F1[n]) && close(t.f2, F2[n]), "inherited one-hot scores")
		check(r, 2, abs(i32(t.lst.hits) - i32(LST[n])) <= 1 && t.lst.false_freezes == 0 && t.lst.whts == 0, "inherited reservoir score")
		check(r, 2, abs(i32(t.unitary.hits) - i32(UNI[n])) <= 1 && t.unitary.whts == 40_000, "inherited unitary score")
		check(r, 2, t.f2.hits > 18_000 && t.lst.hits > t.f2.hits && t.f1.refused + t.f2.refused == 0, "the honest order")
	}
	for seed in u32(1) ..= 8 {
		for pct in NOISES {
			c = {}
			t := qst.one_hot_tournament(700_000 + seed * 1000 + pct, pct, &c)
			put_score(r, fmt.tprintf("one_hot.fresh_%d.%d.f1", seed, pct), t.f1)
			put_score(r, fmt.tprintf("one_hot.fresh_%d.%d.f2", seed, pct), t.f2)
			put_score(r, fmt.tprintf("one_hot.fresh_%d.%d.unitary", seed, pct), t.unitary)
			put_score(r, fmt.tprintf("one_hot.fresh_%d.%d.lst", seed, pct), t.lst)
			fact(r, fmt.tprintf("one_hot.fresh_%d.%d.root", seed, pct), c.root)
			check(r, 2, t.f2.hits > 18_000 && t.lst.hits > t.f2.hits, "fresh one-hot streams")
		}
	}
}

gate_3 :: proc(r: ^Report) {
	QST := [4][3]u32{{19100, 0, 800}, {19104, 0, 800}, {19078, 0, 920}, {18978, 2, 1420}}
	for pct, n in NOISES {
		c: qst.Qst_Chain
		t := qst.parity_tournament(20269999 + pct * 313, pct, &c)
		put_score(r, fmt.tprintf("parity.inherited.%d.qst", pct), t.qst)
		put_score(r, fmt.tprintf("parity.inherited.%d.lst", pct), t.lst)
		put_score(r, fmt.tprintf("parity.inherited.%d.always", pct), t.always)
		fact(r, fmt.tprintf("parity.inherited.%d.root", pct), c.root)
		w := QST[n]
		check(r, 3, abs(i32(t.qst.hits) - i32(w[0])) <= 1 && t.qst.false_freezes == w[1] && abs(i32(t.qst.whts) - i32(w[2])) <= 5, "inherited parity scores")
		check(r, 3, t.qst.hits > 18_800 && t.lst.hits == 0 && t.qst.whts <= 1500, "above 94 %, 15 transforms at most, reservoir 0")
	}
	for seed in u32(1) ..= 8 {
		for pct in NOISES {
			c: qst.Qst_Chain
			t := qst.parity_tournament(800_000 + seed * 1000 + pct, pct, &c)
			put_score(r, fmt.tprintf("parity.fresh_%d.%d.qst", seed, pct), t.qst)
			put_score(r, fmt.tprintf("parity.fresh_%d.%d.lst", seed, pct), t.lst)
			put_score(r, fmt.tprintf("parity.fresh_%d.%d.always", seed, pct), t.always)
			fact(r, fmt.tprintf("parity.fresh_%d.%d.root", seed, pct), c.root)
			check(r, 3, t.qst.hits > 18_700 && t.lst.hits == 0, "fresh parity streams")
		}
	}
}

gate_4 :: proc(r: ^Report) {
	put :: proc(r: ^Report, name: string, a: qst.Ambiguity_Result) {
		fact(r, name, u64(a.premature), u64(a.ambiguous), u64(a.top_share), u64(a.freeze_tick + 1), u64(a.crystal + 1))
	}
	c: qst.Qst_Chain
	PAIR, TRIPLE :: u16(1 << 5 | 1 << 11), u16(1 << 2 | 1 << 7 | 1 << 13)
	without := qst.ambiguity_without_reset(PAIR, 1 << 5)
	with := qst.ambiguity_with_reset(&c, PAIR, 1 << 5)
	three := qst.ambiguity_with_reset(&c, TRIPLE, TRIPLE)
	put(r, "ambiguity.pair.without_reset", without)
	put(r, "ambiguity.pair.with_reset", with)
	put(r, "ambiguity.triple.with_reset", three)
	check(r, 4, without.premature == 0 && without.freeze_tick == -1 && without.top_share < 7500, "stall without a fresh start")
	check(r, 4, with.premature == 0 && with.ambiguous == 4 && with.freeze_tick == 18 && with.crystal == 5 && with.top_share < 7500, "rescue at tick 18")
	check(r, 4, three.premature == 0 && three.freeze_tick == -1 && three.top_share < 7500, "three targets")
	// Every pair, and either survivor.
	late, wrong, premature := 0, 0, 0
	for a in uint(0) ..< 16 {
		for b in uint(0) ..< 16 {
			if a == b { continue }
			t := qst.ambiguity_with_reset(&c, 1 << a | 1 << b, 1 << a)
			premature += int(t.premature)
			wrong += int(t.crystal != int(a))
			late = max(late, t.freeze_tick)
		}
	}
	check(r, 4, premature == 0 && wrong == 0 && late == 18, "all 240 pairs")
	fact(r, "ambiguity.all_pairs", u64(premature), u64(wrong), u64(late))
	fact(r, "ambiguity.root", c.root)
}

gate_5 :: proc(r: ^Report) {
	c: qst.Qst_Chain
	f := qst.feistel_suite(&c)
	fact_list(r, "feistel.growth", f.growth[:])
	fact_list(r, "feistel.odd_growth", f.odd_growth[:])
	fact(r, "feistel.suite", u64(f.bijection), u64(f.order_matters), u64(f.reversal_wrong), u64(f.horizon))
	fact(r, "feistel.root", c.root)
	check(r, 5, f.bijection == 16 && f.order_matters && f.reversal_wrong == 0, "bijection, order, reversal")
	check(r, 5, f.growth == [12]i64{1, 2, 7, 8, 13, 13, 53, 65, 118, 423, 379, 1825}, "growth")
	check(r, 5, f.odd_growth[2] == 5 && f.odd_growth[8] == 341, "odd projection growth")
	for x in 0 ..< 16 { // the table is the PALINDROMIA rule
		a, b, d, e := x & 1, x >> 1 & 1, x >> 2 & 1, x >> 3 & 1
		a1 := a ~ (b & d) ~ e
		b1 := b ~ (d | a1)
		d1 := d ~ (a1 & b1)
		check(r, 5, int(qst.FEISTEL16_FWD[x]) == e ~ b1 ~ d1 | a1 << 1 | b1 << 2 | d1 << 3, "FEISTEL rule")
	}
	// At the guard the step works, one above it refuses and changes nothing; both ways.
	for back in ([2]bool{false, true}) {
		for over in ([2]i64{0, 1}) {
			s := qst.state_uniform()
			s.re = (qst.SAFE_AMP_CEIL >> 4) + over
			s.im = -s.re
			kept := s
			q := qst.feistel_qst_unstep(&s.re, &s.im, &c, 1, 2) if back else qst.feistel_qst_step(&s.re, &s.im, &c, 1, 2)
			check(r, 5, (q.status == .REFUSED_OVERFLOW) == (over == 1) && (s == kept) == (over == 1), "growth guard")
		}
	}
	s := qst.state_uniform()
	s.re = qst.GROVER_AMP_CEIL + 1
	kept := s
	q := qst.qst_grover_cryo_step(&s, &c, qst.GROVER_DEFAULT, 1)
	check(r, 5, q.status == .REFUSED_OVERFLOW && s == kept, "Grover guard")
	s.re = 0
	q = qst.qst_grover_cryo_step(&s, &c, qst.GROVER_DEFAULT, 1)
	check(r, 5, q.status == .REFUSED_ZERO_NORM, "Grover zero norm")
	q = qst.feistel_qst_step(&s.re, &s.im, &c, 1, 1)
	check(r, 5, q.status == .REFUSED_ZERO_NORM, "FEISTEL zero norm")

	// Properties on random states: transform twice = 16 times, kick by four quarter turns = nothing, both diffusions
	// agree, the largest accepted Grover input stays under the ceiling.
	rng := u64(5)
	for i in 0 ..< 20_000 {
		w := qst.sm64(&rng)
		a := random_state(&rng, 1 + uint(w & 15))
		b, orig := a, a
		mask, turns := u16(w >> 8), u32(w >> 24)
		qst.phase_kick_zi(&b.re, &b.im, mask, turns)
		qst.phase_kick_zi(&b.re, &b.im, mask, -turns)
		same := b == orig
		qst.wht_inplace_zi(&b.re, &b.im)
		qst.wht_inplace_zi(&b.re, &b.im)
		same &&= b.re == orig.re * 16 && b.im == orig.im * 16
		b = a
		sa, sb := qst.grover_diffuse_zi(&a.re, &a.im), qst.grover_diffuse_mean_zi(&b.re, &b.im)
		check(r, 5, same && a == b && sa == sb, "random state properties")
		if i < 2000 {
			x, y := qst.state_uniform(), qst.state_uniform()
			cx, cy: qst.Qst_Chain
			agree := true
			for t in 0 ..< 12 {
				m := u16(w >> uint(t * 4)) if w & 1 == 0 else 1 << (w >> uint(t >> 2) & 15)
				qx := qst.qst_grover_cryo_step(&x, &cx, qst.GROVER_DEFAULT, m)
				qy := qst.qst_grover_cryo_step(&y, &cy, {2, 3, 4, true}, m)
				agree &&= x == y && qx.result_u64 == qy.result_u64 && qx.status == qy.status && qy.wht_ops_u32 == 0
			}
			check(r, 5, agree, "transform-free Grover steps")
		}
	}
	worst := qst.state_uniform()
	worst.re = qst.GROVER_AMP_CEIL
	worst.re[3] = 1 - qst.GROVER_AMP_CEIL
	q = qst.qst_grover_cryo_step(&worst, &c, qst.GROVER_DEFAULT, 0)
	check(r, 5, q.status < .REFUSED_OVERFLOW && qst.max_abs_amp_zi(&worst.re, &worst.im) <= qst.SAFE_AMP_CEIL, "Grover ceiling")
}

gate_6 :: proc(r: ^Report) {
	// Changing any bit of any field changes the root.
	c := qst.Qst_Chain{root = 9}
	s := qst.state_uniform()
	q := qst.qst_grover_cryo_step(&s, &c, qst.GROVER_DEFAULT, 32)
	check(r, 6, qst.receipt_root(&q, 9) == q.origin_root && qst.receipt_root(&q, 8) != q.origin_root, "root")
	raw := transmute([64]u8)q
	for bit in 0 ..< 512 {
		if bit / 64 == 5 { continue } // the root itself
		copy := raw
		copy[bit / 8] ~= 1 << uint(bit % 8)
		changed := transmute(qst.Qst_Receipt_64)copy
		check(r, 6, qst.receipt_root(&changed, 9) != q.origin_root, "a changed field keeps the root")
	}
	for mode in ([2]qst.Qst_Mode{.GROVER_CRYO, .PARITY_CRYO}) {
		run, image := sample(mode, false)
		defer delete(image)
		back, count, fault := cold.decode(image)
		root := run.chain.root
		check(r, 6, fault == .NONE && count == 20 && back == run, "snapshot comes back")
		a, b := cold.step(&run, 40), cold.step(&back, 40)
		check(r, 6, a == b, "the loaded run goes on alike")
		sum := u64(0)
		for x in image { sum = qst.chain_mix(sum, u64(x)) }
		fact(r, "snapshot.grover" if mode == .GROVER_CRYO else "snapshot.parity", u64(len(image)), root, sum)
	}
}

V2_NOISES := [10]u32{0, 5, 10, 15, 20, 25, 30, 35, 40, 45}
V2_SEED :: u64(0xF1A1_0000)

v2_sweep :: proc(r: ^Report, $K, $W: int, dwell: int) {
	for pct in V2_NOISES {
		c: qst.Qst_Chain
		t := v2.parity_tournament(K, W, V2_SEED + u64(K) * 1000 + u64(dwell) * 100_000 + u64(pct), pct, dwell, 12, &c)
		name := fmt.tprintf("v2_parity.k%d.dwell%d.%d", K, dwell, pct)
		fact(r, name, u64(t.v2.hits), u64(t.v2.whts), u64(t.v2.switches), u64(t.v2_fixed.hits), u64(t.v2_fixed.whts), u64(t.always.hits), u64(t.leaky.hits), u64(t.v1.hits), u64(t.v1.whts))
		check(r, 7, t.eager_differs == 0, "skipping changed the state")
		if K == 16 && dwell == 50 {
			check(r, 8, t.v2.hits > t.v1.hits, "V2 beats V1 at 16 signs")
			if pct <= 15 { check(r, 8, t.v2.hits >= t.always.hits && t.v2.hits > t.leaky.hits, "V2 beats the plain decoders up to 15 %") }
		}
		if K == 256 && pct <= 30 { check(r, 8, t.v2.hits >= 19_990, "256 signs up to 30 %") }
	}
}

gate_v1_v2 :: proc(r: ^Report) {
	v2_sweep(r, 16, 1, 50)
	v2_sweep(r, 16, 1, 20)
	v2_sweep(r, 16, 1, 200)
	v2_sweep(r, 64, 1, 50)
	v2_sweep(r, 256, 4, 50)

	// All 65,536 observations against every reachable evidence level, one key; the bound itself for every key.
	score: [16]i16
	worst := min(i32)
	for m in 0 ..< 65536 {
		v2.spectrum(16, 1, [1]u64{u64(m)}, &score)
		for key in u8(0) ..< 16 {
			own := abs(i32(score[key]))
			d := (16 - own) >> 1
			for v, i in score {
				if i != int(key) { worst = max(worst, abs(i32(v)) - own - (4 * d - 16)) }
			}
			if key == 0 { check(r, 7, i64(score[m & 15]) == qst.parity_dot(u16(m), u8(m & 15)), "spectrum against direct count") }
		}
	}
	check(r, 7, worst == 0, "the bound holds and is reached")
	differs := 0
	for m in 0 ..< 65536 {
		for top in 0 ..< i16(12) {
			a := v2.Parity(16, 1){key = 6, started = true, code = v2.walsh_code(6, 16, 1), top = top}
			a.evidence = top
			a.evidence[6] = 0
			b := a
			v2.parity_step(&a, v2.Policy{fixed = 12}, [1]u64{u64(m)})
			v2.parity_step(&b, v2.Policy{fixed = 12, eager = true}, [1]u64{u64(m)})
			differs += int(a != b)
		}
	}
	check(r, 7, differs == 0, "all observations at all evidence levels")
	fact(r, "v2_exhaustive", u64(i64(worst) + 16), u64(differs))
}

gate_v3 :: proc(r: ^Report) {
	for dwell in ([3]int{10, 50, 200}) {
		for pct in V2_NOISES {
			c: qst.Qst_Chain
			t := v2.one_hot_tournament(V2_SEED + 1 + u64(dwell) * 100_000 + u64(pct), pct, dwell, &c)
			fact(r, fmt.tprintf("v2_one_hot.dwell%d.%d", dwell, pct), u64(t.v2.hits), u64(t.v2.switches), u64(t.last_seen.hits), u64(t.v1.hits), u64(t.lst.hits))
			if dwell == 50 { check(r, 9, t.v2.hits > t.lst.hits && t.v2.hits > t.v1.hits, "V2 beats the reservoir on one-hot") }
		}
	}
	// Ambiguous sets are named exactly, and a broken tie shows on the same tick.
	for a in uint(0) ..< 16 {
		for b in uint(0) ..< 16 {
			if a == b { continue }
			s: v2.One_Hot
			tied, good := u16(1 << a | 1 << b), true
			for _ in 0 ..< 16 {
				_, set := v2.one_hot_step(&s, tied)
				good &&= set == tied
			}
			_, set := v2.one_hot_step(&s, 1 << a)
			answer, _ := v2.one_hot_step(&s, 1 << a)
			check(r, 9, good && set == 1 << a && answer == u8(a), "ambiguous pairs")
		}
	}
	// The one-bit rule against counters with threshold two, on random sets.
	rng := u64(3)
	s: v2.One_Hot
	count: [16]int
	answer, started, differs := 0, false, 0
	for _ in 0 ..< 200_000 {
		w := qst.sm64(&rng)
		mask := u16(w) & u16(w >> 16) & u16(w >> 32) | 1 << (w >> 60)
		got, _ := v2.one_hot_step(&s, mask)
		if !started {
			for mask >> uint(answer) & 1 == 0 { answer += 1 }
			started = true
		} else {
			own := int(mask >> uint(answer) & 1)
			next := -1
			for &n, i in count {
				n = max(0, n + int(mask >> uint(i) & 1) - own)
				if n >= 2 && next < 0 { next = i }
			}
			if next >= 0 { answer, count = next, {} }
		}
		differs += int(int(got) != answer)
	}
	check(r, 9, differs == 0, "one-bit suspects against counters")
}

gate_v4 :: proc(r: ^Report) {
	rng := u64(4)
	s := qst.state_uniform()
	qst.prepare_eigenstate(&s, 0)
	ring := v2.ring_from(&s.re, &s.im)
	first, norm := ring, v2.ring_norm(&ring)
	// While the integer form lasts, it is the same state up to the powers of two it drops.
	c: qst.Qst_Chain
	followed := 0
	drops := uint(0)
	for {
		w := qst.sm64(&rng)
		q := qst.feistel_qst_step(&s.re, &s.im, &c, u16(w), u32(w >> 16))
		if q.status != .COHERENT_ACTIVE { break }
		v2.ring_step(&ring, u16(w), u32(w >> 16))
		followed += 1
		drops += uint(q.result_u64)
		scaled := v2.ring_from(&s.re, &s.im)
		same := true
		for i in 0 ..< 16 {
			left := uint(followed * 2) - drops
			a, b := scaled.re[i], scaled.im[i]
			if left != 0 { a, b = v2.halve(a, left), v2.halve(b, left) }
			same &&= a == ring.re[i] && b == ring.im[i]
		}
		check(r, 10, same, "ring against integers")
	}
	// Then on, far past the wall, and all the way back.
	STEPS :: 1_000_000
	ring = first
	rng = 4
	for _ in 0 ..< STEPS {
		w := qst.sm64(&rng)
		v2.ring_step(&ring, u16(w), u32(w >> 16))
	}
	check(r, 10, v2.ring_norm(&ring) == norm && ring != first, "norm after a million steps")
	out := ring
	for _ in 0 ..< STEPS {
		rng -= 0x9E37_79B9_7F4A_7C15 // the words again, last one first
		z := rng
		w := qst.sm64(&z)
		v2.ring_unstep(&ring, u16(w), u32(w >> 16))
	}
	check(r, 10, ring == first, "back after a million steps")
	fact(r, "ring", u64(followed), STEPS, norm)
	fact_list(r, "ring.re", out.re[:])
	fact_list(r, "ring.im", out.im[:])
	check(r, 10, slice.max(out.re[:]) < v2.P && slice.max(out.im[:]) < v2.P, "residues stay reduced")
}
