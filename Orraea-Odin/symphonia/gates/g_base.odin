package symphonia_gates

import "core:fmt"
import "core:simd"
import sy "../src"

E := EVAL_SEED // the final run uses a block of seeds that was never drawn before

g02 :: proc() -> ^Gate {
	g := gate_make("G02", "Exhaustive u8 phase and triangle verification")
	bad8, bad16, odd, lanes, vec, pot, per, addbad := 0, 0, 0, 0, 0, 0, 0, 0
	for i in 0..<256 {
		d := u8(i)
		want_v := i32(i) if i < 64 else i32(128 - i) if i < 192 else i32(i - 256)
		if sy.tri8(d) != want_v || sy.tri8_branch(d) != want_v || sy.tri8_lut(d) != want_v { bad8 += 1 }
		if sy.tri8(d) != -sy.tri8(u8(-i32(i))) { odd += 1 }
		if sy.potential8(d + 1) - sy.potential8(d) != i64(sy.tri8(d) + sy.tri8(d + 1)) { pot += 1 }
		// lane isolation: every value in every lane beside every kind of neighbour
		for j in 0..<256 { for lane in 0..<8 {
			back := u64(j) * 0x0101_0101_0101_0101
			sh := uint(lane * 8)
			w := back & ~(u64(255) << sh) | u64(i) << sh
			x := sy.tri8_swar(w)
			for l in 0..<8 { if i8(x >> uint(l * 8)) != i8(sy.tri8(u8(w >> uint(l * 8)))) { lanes += 1 } }
		}}
		for j in 0..<256 { x := sy.add8_swar(u64(i) * 0x0100_0001_0001_0001, u64(j) * 0x0101_0101_0101_0101); if u8(x) != u8(i + j) || u8(x >> 8) != u8(j) || u8(x >> 56) != u8(i + j) { addbad += 1 } }
		src: [32]u8
		for &s, l in src { s = u8(i + l * 37) }
		r := simd.to_array(sy.tri8_simd(simd.from_array(src)))
		for s, l in src { if i8(r[l]) != i8(sy.tri8(s)) { vec += 1 } }
		// period of a free-running phase, by running it
		p, n := u8(i), 1
		for p != 0 { p += u8(i); n += 1 }
		if n != sy.pulse_period8(i32(i)) { per += 1 }
	}
	for i in 0..<65536 {
		w := i32(i) if i < 16384 else i32(32768 - i) if i < 49152 else i32(i - 65536)
		if sy.tri16(u16(i)) != w || (i != 32768 && sy.tri16(u16(i)) != -sy.tri16(u16(-i32(i)))) { bad16 += 1 }
	}
	num(g, "u8_values", 256); num(g, "u8_mismatches", bad8); num(g, "odd_symmetry_mismatches", odd)
	num(g, "u16_values", 65536); num(g, "u16_mismatches", bad16)
	num(g, "packed_lane_checks", 256 * 256 * 8 * 8); num(g, "packed_lane_mismatches", lanes); num(g, "packed_add_mismatches", addbad)
	num(g, "simd_mismatches", vec); num(g, "potential_derivative_mismatches", pot); num(g, "period_mismatches", per)
	must(g, bad8 + bad16 + odd + lanes + vec + pot + per + addbad == 0, "a phase identity failed")
	return g
}

// Final spread after `ticks` synchronous ticks and the first tick with spread <= 2.
settle :: proc($P: typeid, x: ^Net, mode: sy.Gain_Mode, base: u32, seed: u64, ticks: int, rescue := false) -> (spread, at, work: int) {
	o := osc_make(P, x.g.n, seed)
	assert(sy.cadence_set(&o, &x.g, mode, base) == .OK)
	at = -1
	r := sy.rng_make(seed ~ 99)
	still := 0
	for t in 0..<ticks {
		moved := sy.osc_step(&o, &x.g, 1)
		work += 2 * x.g.m
		if t % 8 == 7 {
			s := sy.arc_spread(o.phase)
			if s <= 2 { return s, t + 1, work }
			still = still + 1 if moved == 0 else 0
			if rescue && still >= 4 { sy.osc_unstick(&o, &x.g, &r); still = 0 }
		}
	}
	return sy.arc_spread(o.phase), at, work
}

g03 :: proc() -> ^Gate {
	g := gate_make("G03", "Synchronization and frequency-disorder")
	RUNS :: 16
	for s in Shape {
		if s == .TWO_PARTS { continue }
		ok, worst, slow, resc := 0, 0, 0, 0
		for k in 0..<RUNS {
			x := net_shape(s, 48, E + u64(k))
			sp, at, _ := settle(u8, &x, GAIN_MODE, GAIN_BASE, E + u64(k), 4096)
			if at >= 0 { ok += 1; slow = max(slow, at) }
			worst = max(worst, sp)
			_, at2, _ := settle(u8, &x, GAIN_MODE, GAIN_BASE, E + u64(k), 4096, true)
			if at2 >= 0 { resc += 1 }
		}
		row(g, fmt.tprintf("%v_synced_of_16__slowest_tick__worst_spread__with_nudge", s), {ok, slow, worst, resc})
		// a cycle can hold phases evenly turned around it, so only these three are expected to always meet
		if s == .COMPLETE || s == .STAR || s == .DENSE { must(g, ok == RUNS, fmt.aprintf("%v did not always synchronize", s)) } else {
			want(g, ok == RUNS, fmt.aprintf("%v graphs: %d of %d runs synchronized within 4096 ticks", s, ok, RUNS))
		}
	}
	// the histogram shortcut for complete graphs must equal the plain step
	off := 0
	for k in 0..<8 {
		x := net_shape(.COMPLETE, 96, E + u64(k))
		o := osc_make(u8, 96, E + u64(k))
		_ = sy.cadence_set(&o, &x.g, .LOCAL_DEGREE, GAIN_BASE)
		p2, r2 := make([]u8, 96), make([]i32, 96)
		copy(p2, o.phase)
		for _ in 0..<200 {
			sy.osc_step(&o, &x.g, 1)
			_ = sy.dense_step(p2, r2, u32(o.shift[0]))
			for v, i in o.phase { if v != p2[i] || o.res[i] != r2[i] { off += 1 } }
		}
	}
	num(g, "histogram_step_mismatches", off)
	must(g, off == 0, "the histogram step differs from the plain step")
	// slow or stuck? the same sparse shapes with a much larger budget, and in-place sweeps at the finest gain
	for s in ([?]Shape{.RING, .CHAIN}) {
		long, fast := 0, 0
		for k in 0..<RUNS {
			x := net_shape(s, 48, E + u64(k))
			_, at, _ := settle(u8, &x, GAIN_MODE, GAIN_BASE, E + u64(k), 65536)
			if at >= 0 { long += 1 }
			o := osc_make(u8, 48, E + u64(k))
			_ = sy.cadence_set(&o, &x.g, .LOCAL_DEGREE, 0)
			for t in 0..<4096 { sy.osc_sweep(&o, &x.g, 1); if t % 8 == 7 && sy.arc_spread(o.phase) <= 2 { fast += 1; break } }
		}
		row(g, fmt.tprintf("%v_synced_of_16_with_65536_ticks__with_4096_strong_sweeps", s), {long, fast})
	}
	// two unconnected halves must stay unrelated: each settles, the whole does not
	apart, inside, joined := 0, 0, 0
	for k in 0..<RUNS {
		x := net_shape(.TWO_PARTS, 48, E + u64(k))
		o := osc_make(u8, 48, E + u64(k))
		_ = sy.cadence_set(&o, &x.g, GAIN_MODE, GAIN_BASE)
		for _ in 0..<4096 { sy.osc_step(&o, &x.g, 1) }
		a, b := sy.arc_spread(o.phase[:24]), sy.arc_spread(o.phase[24:])
		if a <= 2 && b <= 2 { inside += 1; if sy.arc_spread(o.phase) > 4 { apart += 1 } }
		// abrupt topology change: one bridge appears
		e := make([]sy.Edge, x.g.m + 1)
		copy(e, x.edges)
		e[x.g.m] = {0, 24, 1}
		y := net_make(48, e)
		_ = sy.cadence_set(&o, &y.g, GAIN_MODE, GAIN_BASE)
		for _ in 0..<8192 { sy.osc_step(&o, &y.g, 1) }
		if sy.arc_spread(o.phase) <= 2 { joined += 1 }
	}
	row(g, "disconnected_halves_settled__still_apart__joined_after_bridge", {inside, apart, joined})
	must(g, joined >= inside - 1, "a new bridge did not join the halves")
	// exact opposites feel no force
	pair := net_make(2, []sy.Edge{{0, 1, 1}})
	o := osc_make(u8, 2, 1)
	o.phase[0], o.phase[1] = 10, 138
	_ = sy.cadence_set(&o, &pair.g, GAIN_MODE, GAIN_BASE)
	for _ in 0..<1000 { sy.osc_step(&o, &pair.g, 1) }
	stuck := sy.arc_spread(o.phase)
	r := sy.rng_make(E)
	nudged := -1
	for t in 0..<2000 { if sy.osc_step(&o, &pair.g, 1) == 0 && sy.arc_spread(o.phase) > 2 { sy.osc_unstick(&o, &pair.g, &r) } else if sy.arc_spread(o.phase) <= 2 { nudged = t; break } }
	num(g, "antipodal_pair_spread_after_1000_ticks", stuck); num(g, "antipodal_pair_ticks_to_sync_with_nudge", nudged)
	must(g, stuck == 128 && nudged >= 0, "antipodal deadlock did not behave as documented")
	same := osc_make(u8, 48, 3)
	for &p in same.phase { p = 77 }
	cg := net_shape(.DENSE, 48, E)
	_ = sy.cadence_set(&same, &cg.g, GAIN_MODE, GAIN_BASE)
	moved := 0
	for _ in 0..<256 { moved += sy.osc_step(&same, &cg.g, 1) }
	num(g, "identical_start_moves", moved)
	must(g, moved == 0, "identical phases moved")
	// two groups with different speeds: locking holds up to a critical difference and fails beyond it
	for gap in ([?]i32{0, 64, 256, 1024, 2048, 4096, 8192}) {
		locked := 0
		for k in 0..<8 {
			x := net_shape(.COMPLETE, 32, E + u64(k))
			w := osc_make(u16, 32, E + u64(k))
			_ = sy.cadence_set(&w, &x.g, GAIN_MODE, GAIN_BASE)
			for &f, i in w.freq { f = gap if i >= 16 else 0 }
			turn: [2]i64
			for t in 0..<4096 {
				a, b := w.phase[0], w.phase[31]
				sy.osc_step(&w, &x.g, 1)
				if t >= 2048 { turn[0] += i64(i16(w.phase[0] - a)); turn[1] += i64(i16(w.phase[31] - b)) }
			}
			if abs(turn[0] - turn[1]) < 32768 { locked += 1 }
		}
		row(g, fmt.tprintf("two_speeds_gap_%d_locked_of_8", gap), {locked})
		if gap == 0 || gap == 256 { must(g, locked == 8, "small speed differences did not lock") }
		if gap == 8192 { must(g, locked == 0, "an impossible speed difference reported as locked") }
	}
	return g
}

g04 :: proc() -> ^Gate {
	g := gate_make("G04", "Residual conservation")
	r := sy.rng_make(E)
	bad, sign_bad, conv_bad, conv_checks := 0, 0, 0, 0
	for s in 0..=u32(12) { for z in i32(-20000)..=20000 {
		if sy.round_shift(-z, s) != -sy.round_shift(z, s) { sign_bad += 1 }
		rest := z - (sy.round_shift(z, s) << s)
		if abs(rest) > (i32(1) << s) >> 1 { bad += 1 }
	}}
	for s0 in 0..=u32(8) { for s1 in 0..=u32(8) { h := (i32(1) << s0) >> 1; for z in -h..=h {
		q, lost := sy.residual_convert(z, s0, s1)
		conv_checks += 1
		if s1 >= s0 { if q != z << (s1 - s0) || lost != 0 { conv_bad += 1 } } else if (q << (s0 - s1)) + lost != z { conv_bad += 1 }
	}}}
	// long runs: moved * 2^shift + residual equals the force put in, for each force pattern
	ledger := 0
	for pattern in 0..<5 { for s in ([?]u32{1, 4, 7, 10}) {
		res, total, forced := i32(0), i64(0), i64(0)
		for t in 0..<1_000_000 {
			f: i32
			switch pattern {
			case 0: f = 1
			case 1: f = 3 if t & 1 == 0 else -3
			case 2: f = 0
			case 3: f = 64 * 127
			case 4: f = i32(sy.rng_below(&r, 2001)) - 1000
			}
			z := res + f
			q := sy.round_shift(z, s)
			res = z - (q << s)
			total += i64(q)
			forced += i64(f)
		}
		if total << s + i64(res) != forced { ledger += 1 }
		if pattern == 0 && abs(total - 1_000_000 >> s) > 1 { ledger += 1 }
	}}
	// a push too small to show in one tick: with the residual it arrives, without it it is lost
	kept, dropped := i32(0), i32(0)
	res := i32(0)
	for _ in 0..<6400 { z := res + 1; q := sy.round_shift(z, 6); res = z - (q << 6); kept += q; dropped += sy.round_shift(1, 6) }
	// the shipped steps themselves: every node's movement and remainder must equal the force its neighbours exerted
	node := 0
	for way in 0..<2 { for k in 0..<8 {
		x := net_shape(Shape(k % 9), 48, E + u64(k))
		o := osc_make(u8, 48, E + u64(k))
		_ = sy.cadence_set(&o, &x.g, .LOCAL_DEGREE, GAIN_BASE)
		for &v, i in o.freq { v = i32(i % 3) - 1 }
		moved, forced: [48]i64
		for _ in 0..<5000 {
			old: [48]u8
			copy(old[:], o.phase)
			if way == 0 { sy.osc_step(&o, &x.g, 1) } else { sy.osc_sweep(&o, &x.g, 1) }
			for i in 0..<48 {
				for a in x.g.start[i]..<x.g.start[i + 1] {
					j := int(x.g.nbr[a])
					them := o.phase[j] if way == 1 && j < i else old[j]
					forced[i] += i64(x.g.w[a]) * i64(sy.tri8_branch(them - old[i]))
				}
				moved[i] += i64(i8(o.phase[i] - old[i] - u8(o.freq[i])))
			}
		}
		for i in 0..<48 { if moved[i] << uint(o.shift[i]) + i64(o.res[i]) != forced[i] { node += 1 } }
	}}
	num(g, "network_node_ledgers_checked", 2 * 8 * 48); num(g, "network_node_ledger_mismatches", node)
	must(g, node == 0, "a network step lost or made up movement")
	num(g, "rounding_cases", 13 * 40001); num(g, "sign_mismatches", sign_bad); num(g, "residual_out_of_range", bad)
	num(g, "gain_conversions", conv_checks); num(g, "gain_conversion_mismatches", conv_bad)
	num(g, "million_tick_ledgers", 20); num(g, "ledger_mismatches", ledger)
	row(g, "force_1_shift_6_after_6400_ticks_with_and_without_residual", {int(kept), int(dropped)})
	must(g, bad + sign_bad + conv_bad + ledger == 0 && kept == 100 && dropped == 0, "a conservation identity failed")
	return g
}

g05 :: proc() -> ^Gate {
	g := gate_make("G05", "Repulsive optimization and equal-work controls")
	s := new(sy.Discord_Scratch)
	hit, hit_g, over := 0, 0, 0
	for k in 0..<24 {
		x := net_random(16, 1, 3, E + u64(k), k % 2 == 1)
		best := min(i64)
		side: [16]bool
		for m in 0..<1 << 15 { for i in 0..<16 { side[i] = (m >> uint(i)) & 1 != 0 }; best = max(best, sy.cut_value(&x.g, side[:])) }
		a := sy.discord_solve(&x.g, DISCORD, 40_000, E + u64(k), s)
		if a.cut != sy.cut_value(&x.g, s.best[:16]) { over += 1 }
		b := sy.discord_solve(&x.g, GREEDY, 40_000, E + u64(k), s)
		if a.cut == best { hit += 1 }
		if b.cut == best { hit_g += 1 }
	}
	row(g, "small_graphs_optimal_of_24_phase_and_greedy", {hit, hit_g})
	must(g, over == 0, "a reported cut does not match its partition")
	win, loss, tie := 0, 0, 0
	sum: [3]int
	for k in 0..<40 {
		x := net_random(48 + k * 8, 1, 4 if k % 2 == 0 else 16, E + u64(100 + k), k % 4 >= 2)
		bud := i64(x.g.m) * 400
		a := sy.discord_solve(&x.g, DISCORD, bud, E + u64(k), s)
		b := sy.discord_solve(&x.g, GREEDY, bud, E + u64(k), s)
		c := sy.discord_solve(&x.g, {ticks = 32, base = 1, pin = 32, polish = false}, bud, E + u64(k), s)
		sum[0] += int(a.cut); sum[1] += int(b.cut); sum[2] += int(c.cut)
		if a.cut > b.cut { win += 1 } else if a.cut < b.cut { loss += 1 } else { tie += 1 }
	}
	row(g, "large_graphs_equal_work_phase_wins_losses_ties", {win, loss, tie})
	row(g, "cut_sums_phase_polished__multistart_greedy__phase_alone", {sum[0], sum[1], sum[2]})
	r := sy.discord_solve(&net_random_cache().g, DISCORD, 10, 1, s)
	must(g, r.status == .REFUSED_BUDGET, "a budget too small for one start was not refused")
	// sign test at about 5 percent: the lead must exceed twice the square root of the decided games
	want(g, win > loss && (win - loss) * (win - loss) > 4 * (win + loss), "phases show no significant advantage over equal-work multistart greedy (the inherited negative stands)")
	return g
}

net_random_cache :: proc() -> ^Net { x := new(Net); x^ = net_random(32, 1, 4, 5); return x }

g06 :: proc() -> ^Gate {
	g := gate_make("G06", "Harmonic attractor evaluation")
	lone := net_make(2, []sy.Edge{{0, 1, 1}})
	for m in 0..=8 {
		if m == 1 { continue }
		seen: [256]int
		for start in 0..<256 {
			o := osc_make(u8, 2, 1)
			o.phase[0] = u8(start)
			lone.g.n = 1 // a single node: only the pin acts on it
			lone.g.start[1] = 0
			o.shift[0] = 7
			o.pin_k, o.pin_m = 16 if m > 0 else 0, u32(m)
			for _ in 0..<4000 { sy.osc_step(&o, &lone.g, 1) }
			seen[o.phase[0]] += 1
		}
		ends, small, large := 0, 256, 0
		// neighbouring end values are one attractor (256/m need not be whole)
		for i in 0..<256 { if seen[i] > 0 && seen[u8(i - 1)] == 0 { c := 0; for j := i; seen[u8(j)] > 0 && c < 256; j += 1 { c += seen[u8(j)]; if j - i > 255 { break } }; ends += 1; small = min(small, c); large = max(large, c) } }
		if m == 0 { ends = 256; small, large = 1, 1 }
		row(g, fmt.tprintf("order_%d_attractors__smallest_and_largest_basin", m), {ends, small, large})
		// unstable points between attractors are kept exactly, so a few starts may stay where they are
		if m >= 2 { must(g, ends >= m && ends <= 2 * m, fmt.aprintf("order %d has the wrong attractor count", m)) }
	}
	// two-way split on real graphs: share of nodes within 16 of a pole, and raw cut, per pin schedule
	Sched :: enum { NONE, SECOND, FOURTH, ANNEALED, ADAPTIVE }
	for sc in Sched {
		near, all, cut := 0, 0, 0
		for k in 0..<12 {
			x := net_random(64, 1, 6, E + u64(k))
			o := osc_make(u8, 64, E + u64(k))
			o.pin_m = 4 if sc == .FOURTH else 2
			_ = sy.cadence_set(&o, &x.g, .LOCAL_DEGREE, 1)
			level: i32 = 0
			for t in 0..<256 {
				#partial switch sc {
				case .SECOND, .FOURTH: o.pin_k = 8
				case .ANNEALED: o.pin_k = i32(t >> 4)
				case .ADAPTIVE: o.pin_k = level
				}
				if sy.osc_step(&o, &x.g, -1) < 16 && level < 16 { level += 1 }
			}
			side: [64]bool
			for p, i in o.phase { side[i] = p >= 64 && p < 192; d := abs(i32(i8(p << 1))); all += 1; if d <= 32 { near += 1 } }
			cut += int(sy.cut_value(&x.g, side[:]))
		}
		row(g, fmt.tprintf("split_%v_permille_at_poles__cut_sum", sc), {1000 * near / all, cut})
	}
	return g
}

Bind :: struct { tp, fp, fn, vague, wrong_split: int }

g07 :: proc() -> ^Gate {
	g := gate_make("G07", "Feature binding and false-binding")
	run :: proc(seed: u64, groups, noise, obs: int) -> (direct, phase, clus: Bind, w_direct, w_phase: int) {
		r := sy.rng_make(seed)
		c := new(sy.Choir, context.temp_allocator)
		c.n = 24
		who: [24]int
		for &w in who { w = sy.rng_below(&r, groups) }
		for _ in 0..<obs {
			k := sy.rng_below(&r, groups)
			m: u64
			for w, i in who { on := w == k; if sy.rng_below(&r, 256) < noise { on = !on }; if on { m |= 1 << uint(i) } }
			sy.choir_observe(c, CHOIR, m)
		}
		ph: [64]u8
		w_phase = int(sy.choir_settle(c, ph[:], 256, seed))
		w_direct = 24 * 23 / 2
		// conventional control: single-link groups over positive weights
		root: [24]int
		for i in 0..<24 { root[i] = i }
		for i in 0..<24 { for j in 0..<i { if c.w[i][j] >= CHOIR.bind { a, b := root[i], root[j]; for &x in root { if x == a { x = b } } } } }
		score :: proc(b: ^Bind, v: sy.Relation, same: bool) {
			switch v {
			case .BOUND: if same { b.tp += 1 } else { b.fp += 1 }
			case .SEPARATE: if same { b.fn += 1; b.wrong_split += 1 }
			case .AMBIGUOUS: b.vague += 1; if same { b.fn += 1 }
			}
		}
		for i in 0..<24 { for j in 0..<i {
			same := who[i] == who[j]
			score(&direct, sy.choir_direct(c, CHOIR, i, j), same)
			score(&phase, sy.choir_phase_relation(ph[i], ph[j]), same)
			score(&clus, .BOUND if root[i] == root[j] else .SEPARATE, same)
		}}
		return
	}
	for cs in ([?][3]int{{2, 8, 96}, {4, 8, 192}, {4, 32, 256}, {8, 8, 256}, {4, 8, 12}}) {
		sum: [3]Bind
		wd, wp := 0, 0
		for k in 0..<16 {
			a, b, c, x, y := run(E + u64(k), cs[0], cs[1], cs[2])
			for v, i in ([3]Bind{a, b, c}) { sum[i].tp += v.tp; sum[i].fp += v.fp; sum[i].fn += v.fn; sum[i].vague += v.vague }
			wd += x; wp += y
		}
		free_all(context.temp_allocator)
		for name, i in ([3]string{"direct", "phase", "clusters"}) {
			row(g, fmt.tprintf("groups%d_noise%d_obs%d_%s_right_false_missed_ambiguous", cs[0], cs[1], cs[2], name), {sum[i].tp, sum[i].fp, sum[i].fn, sum[i].vague})
		}
		if cs[0] <= 4 && cs[1] == 8 && cs[2] > 12 { must(g, 100 * sum[0].fp <= sum[0].tp && 100 * sum[0].fn <= 2 * sum[0].tp, "direct readout misses its 1 percent bar") }
		if cs[0] == 8 { want(g, 20 * sum[1].fp <= sum[1].tp, "phase readout cannot hold eight groups apart on one dial") }
		if cs[0] == 4 && cs[1] == 8 && cs[2] == 192 { row(g, "pair_reads_direct_and_phase", {wd, wp}) }
	}
	return g
}

g08 :: proc() -> ^Gate {
	g := gate_make("G08", "Verified graph coloring")
	s := new(sy.Chroma_Scratch)
	col: [256]u8
	lies, agree, small := 0, 0, 0
	for k in 0..<60 {
		x := net_random(11, 1, 2, E + u64(k))
		c := 2 + k % 4
		_, v := sy.chroma_exact(&x.g, c, 1 << 22, col[:], s)
		// independent: enumerate every assignment with node 0 fixed
		can := false
		total := 1
		for _ in 0..<10 { total *= c }
		for code := 0; code < total && !can; code += 1 {
			a: [11]int
			y := code
			for i in 1..<11 { a[i] = y % c; y /= c }
			ok := true
			for e in x.edges { if a[e.u] == a[e.v] { ok = false; break } }
			can = ok
		}
		small += 1
		if (v == .COLOURED) == can && v != .UNRESOLVED { agree += 1 }
		for i in 0..<11 { col[i] = u8(i % c) }
		_, v2 := sy.chroma_repair(&x.g, c, 50_000, u64(k), col[:], s)
		if v2 == .COLOURED && !can { lies += 1 }
	}
	row(g, "small_graphs__exact_agrees_with_enumeration__false_colourings", {small, agree, lies})
	must(g, agree == small && lies == 0, "exact search or verification is wrong")
	for k in ([?]int{2, 3, 4, 5, 8}) {
		n: [6]int
		w: [6]int
		for i in 0..<16 {
			x := planted(96, k, 1, 8 if k <= 3 else 5 if k <= 5 else 3, E + u64(i))
			check :: proc(x: ^Net, col: []u8, k: int, v: sy.Chroma_Verdict) -> int {
				if v != .COLOURED { return 0 }
				for e in x.edges { if col[e.u] == col[e.v] || int(col[e.u]) >= k { return -1000 } }
				return 1
			}
			work, v := sy.chroma_phase(&x.g, k, CHROMA_TICKS, CHROMA_PIN, u64(i), col[:], s)
			n[0] += check(&x, col[:], k, v); w[0] += int(work)
			w2, v2 := sy.chroma_repair(&x.g, k, 1_000_000, u64(i), col[:], s)
			n[1] += check(&x, col[:], k, v2); w[1] += int(work + w2)
			r := sy.rng_make(u64(i))
			for &c in col[:96] { c = u8(sy.rng_below(&r, k)) }
			w3, v3 := sy.chroma_repair(&x.g, k, 1_000_000, u64(i), col[:], s)
			n[2] += check(&x, col[:], k, v3); w[2] += int(w3)
			w4, v4 := sy.chroma_greedy(&x.g, k, false, col[:], s)
			n[3] += check(&x, col[:], k, v4); w[3] += int(w4)
			w5, v5 := sy.chroma_greedy(&x.g, k, true, col[:], s)
			n[4] += check(&x, col[:], k, v5); w[4] += int(w5)
			w6, v6 := sy.chroma_repair(&x.g, k, 1_000_000, u64(i), col[:], s)
			n[5] += check(&x, col[:], k, v6); w[5] += int(w5 + w6)
		}
		row(g, fmt.tprintf("k%d_solved_of_16_phase_phase+repair_random+repair_greedy_dsatur_dsatur+repair", k), n[:])
		row(g, fmt.tprintf("k%d_work", k), w[:])
		for v in n { must(g, v >= 0, "an output claimed as a colouring has clashes") }
	}
	x := net_shape(.COMPLETE, 6, 1)
	for i in 0..<6 { col[i] = 0 }
	_, v := sy.chroma_repair(&x.g, 5, 100_000, 1, col[:], s)
	_, v2 := sy.chroma_exact(&x.g, 5, 1 << 20, col[:], s)
	_, v3 := sy.chroma_exact(&x.g, 5, 3, col[:], s)
	must(g, v == .UNRESOLVED && v2 == .PROVEN_IMPOSSIBLE && v3 == .UNRESOLVED, "impossible or over-budget colourings were not reported as such")
	num(g, "six_clique_five_colours", fmt.tprintf("repair %v, exact %v, exact with 3 steps %v", v, v2, v3))
	return g
}

g09 :: proc() -> ^Gate {
	g := gate_make("G09", "Exact Lyapunov energy descent")
	commits, bad_step, bad_total, unfinished := 0, 0, 0, 0
	for k in 0..<64 {
		x := net_random(40, 1, 5, E + u64(k), k % 2 == 1)
		o := osc_make(u8, 40, E + u64(k))
		_ = sy.cadence_set(&o, &x.g, .LOCAL_DEGREE, 0)
		e := sy.energy_total(&x.g, o.phase)
		evals: i64
		quiet := false
		for sweep := 0; sweep < 2000 && !quiet; sweep += 1 {
			quiet = true
			for i in 0..<40 {
				p, d := sy.energy_propose(&x.g, o.phase, i, u32(o.shift[i]), &evals)
				if d == 0 { continue }
				o.phase[i] = p
				now := sy.energy_total(&x.g, o.phase)
				if now - e != d || now >= e { bad_step += 1 }
				e = now
				commits += 1
				quiet = false
			}
		}
		if !quiet { unfinished += 1 }
		y := osc_make(u8, 40, E + u64(k))
		r := sy.energy_descend(&x.g, y.phase, o.shift, 2000, 0)
		if r.energy != sy.energy_total(&x.g, y.phase) || r.energy != e { bad_total += 1 }
	}
	num(g, "strict_descent_commits_checked_against_full_energy", commits); num(g, "wrong_or_non_decreasing", bad_step)
	num(g, "incremental_energy_mismatches", bad_total); num(g, "runs_not_at_rest_in_budget", unfinished)
	must(g, bad_step + bad_total == 0 && commits > 1000, "energy accounting failed")
	want(g, unfinished == 0, "some runs did not come to rest within 2000 sweeps")
	// plateau moves never raise the energy
	x := net_random(40, 1, 5, E + 7, true)
	o := osc_make(u8, 40, E + 7)
	_ = sy.cadence_set(&o, &x.g, .LOCAL_DEGREE, 0)
	a := sy.energy_descend(&x.g, o.phase, o.shift, 500, 0)
	b := sy.energy_descend(&x.g, o.phase, o.shift, 500, 200)
	row(g, "plateau_energy_before_after_moves", {int(a.energy), int(b.energy), b.plateaus})
	must(g, b.energy <= a.energy, "plateau exploration raised the energy")
	// a cycle with an odd number of repelling edges cannot satisfy every edge: descent must rest above the sum of
	// the edges' own minima, and an even one must be able to reach it
	odd_free, even_reached := 0, 0
	for k in 0..<64 {
		n := 4 + k % 5
		e := make([]sy.Edge, n)
		for i in 0..<n { e[i] = {u16(i), u16((i + 1) % n), 1} }
		neg := 1 + k % 2
		for i in 0..<neg { e[i].w = -1 }
		c := net_make(n, e)
		floor := i64(neg) * -sy.potential8(128)
		best := max(i64)
		for z in 0..<16 {
			q := osc_make(u8, n, E + u64(k * 100 + z))
			_ = sy.cadence_set(&q, &c.g, .LOCAL_DEGREE, 0)
			best = min(best, sy.energy_descend(&c.g, q.phase, q.shift, 2000, 50).energy)
		}
		if neg == 1 && best <= floor { odd_free += 1 }
		if neg == 2 && best <= floor + 16 { even_reached += 1 }
	}
	row(g, "signed_cycles_32_odd_wrongly_at_floor__32_even_near_floor", {odd_free, even_reached})
	must(g, odd_free == 0 && even_reached > 0, "frustrated cycles were reported as satisfied")
	return g
}

g10 :: proc() -> ^Gate {
	g := gate_make("G10", "Independent-set batch safety")
	x := net_make(2, []sy.Edge{{0, 1, 1}})
	ph := [2]u8{0, 40}
	mark: [64]bool
	before := sy.energy_total(&x.g, ph[:])
	d0 := sy.energy_delta(&x.g, ph[:], 0, 64)
	d1 := sy.energy_delta(&x.g, ph[:], 1, 232) // 40 - 64
	after := sy.energy_total(&x.g, []u8{64, 232})
	row(g, "adjacent_pair_energy_before__each_move_alone__both_together", {int(before), int(d0), int(d1), int(after)})
	must(g, d0 < 0 && d1 < 0 && after > before, "the counterexample does not show what it should")
	_, st := sy.energy_commit_batch(&x.g, ph[:], []u16{0, 1}, []u8{64, 232}, mark[:])
	must(g, st == .REFUSED_UNSAFE && ph == {0, 40}, "an adjacent batch was accepted or half written")
	_, st2 := sy.energy_commit_batch(&x.g, ph[:], []u16{0, 0}, []u8{1, 2}, mark[:])
	must(g, st2 == .REFUSED_INPUT && ph == {0, 40}, "a repeated node was accepted")
	bad, batches, refused, unsafe_up := 0, 0, 0, 0
	s := new(sy.Chroma_Scratch)
	for k in 0..<32 {
		y := net_random(48, 1, 6, E + u64(k), k % 2 == 1)
		o := osc_make(u8, 48, E + u64(k))
		_ = sy.cadence_set(&o, &y.g, .LOCAL_DEGREE, 0)
		col: [48]u8
		_, v := sy.chroma_greedy(&y.g, 32, true, col[:], s)
		if v != .COLOURED { bad += 1; continue }
		evals: i64
		e := sy.energy_total(&y.g, o.phase)
		for sweep in 0..<40 { for c in 0..<u8(32) {
			_ = sweep
			nodes: [48]u16
			to: [48]u8
			n := 0
			for i in 0..<48 { if col[i] == c { p, d := sy.energy_propose(&y.g, o.phase, i, u32(o.shift[i]), &evals); if d < 0 { nodes[n] = u16(i); to[n] = p; n += 1 } } }
			if n == 0 { continue }
			d, st3 := sy.energy_commit_batch(&y.g, o.phase, nodes[:n], to[:n], mark[:])
			now := sy.energy_total(&y.g, o.phase)
			if st3 != .OK || now - e != d || d >= 0 { bad += 1 }
			e = now
			batches += 1
		}}
		// everybody at once, unchecked
		z := osc_make(u8, 48, E + u64(k))
		_ = sy.cadence_set(&z, &y.g, .FIXED, 0)
		e = sy.energy_total(&y.g, z.phase)
		for _ in 0..<40 {
			nodes: [48]u16
			to: [48]u8
			n := 0
			for i in 0..<48 { p, d := sy.energy_propose(&y.g, z.phase, i, 0, &evals); if d < 0 { nodes[n] = u16(i); to[n] = p; n += 1 } }
			if _, st4 := sy.energy_commit_batch(&y.g, z.phase, nodes[:n], to[:n], mark[:]); st4 == .REFUSED_UNSAFE { refused += 1 }
			for i in 0..<n { z.phase[nodes[i]] = to[i] }
			now := sy.energy_total(&y.g, z.phase)
			if now > e { unsafe_up += 1 }
			e = now
		}
	}
	num(g, "coloured_batches_checked", batches); num(g, "coloured_batch_failures", bad)
	num(g, "adjacent_batches_refused", refused); num(g, "unchecked_simultaneous_sweeps_that_raised_energy", unsafe_up)
	must(g, bad == 0 && batches > 100 && refused > 0, "batch commits are not safe")
	return g
}

Meta_World :: struct { a, b: [32]int }

meta_world :: proc(seed: u64) -> (w: Meta_World) {
	r := sy.rng_make(seed * 17)
	perm: [32]int
	for i in 0..<32 { perm[i] = i }
	for i := 31; i > 0; i -= 1 { j := sy.rng_below(&r, i + 1); perm[i], perm[j] = perm[j], perm[i] }
	for i in 0..<32 { w.a[i] = i / 4; w.b[perm[i]] = i / 4 }
	return w
}

meta_mask :: proc(r: ^sy.Rng, who: [32]int, noise: int) -> (m: u32) {
	k := sy.rng_below(r, 8)
	for w, i in who { on := w == k; if sy.rng_below(r, 256) < noise { on = !on }; if on { m |= 1 << uint(i) } }
	return m
}

meta_score :: proc(m: ^sy.Metamorph, rule: sy.Meta_Rule, who: [32]int) -> (x: Tally) {
	for i in 0..<32 { for j in 0..<32 { if i != j { tally(&x, sy.meta_bound(m, rule, int(m.live), i, j), who[i] == who[j]) } } }
	return x
}

// Observations until F1 reaches 0.95 for eight checks running, or -1.
meta_phase :: proc(m: ^sy.Metamorph, rule: sy.Meta_Rule, r: ^sy.Rng, who: [32]int, obs, noise: int) -> (at: int, end: Tally) {
	good := 0
	at = -1
	for t in 0..<obs {
		sy.meta_observe(m, rule, meta_mask(r, who, noise))
		if f1(meta_score(m, rule, who)) >= 950 { good += 1; if good == 8 && at < 0 { at = t - 6 } } else { good = 0 }
	}
	return at, meta_score(m, rule, who)
}

g11_g12 :: proc() -> (^Gate, ^Gate) {
	g := gate_make("G11", "Online coupling adaptation")
	h := gate_make("G12", "A to B to A restoration")
	N :: 24
	acq, ab, back: [3][dynamic]int // sparse+contexts, sparse alone, dense
	endA, endB, endBack: [3]Tally
	frozen_right, frozen_runs, frozen_changed, retained := 0, 0, 0, 0
	for k in 0..<N {
		w := meta_world(E + u64(k))
		for mode in 0..<2 {
			rule := META
			rule.contexts = mode == 0
			m := new(sy.Metamorph, context.temp_allocator)
			_ = sy.meta_init(m, rule, 32)
			r := sy.rng_make(E * 3 + u64(k))
			x, e1 := meta_phase(m, rule, &r, w.a, 512, 2)
			first := m.live
			snap := m.ctx[first]
			y, e2 := meta_phase(m, rule, &r, w.b, 512, 2)
			if mode == 0 {
				if m.ctx[first] == snap || f1(meta_score_ctx(m, rule, int(first), w.a)) >= 950 { retained += 1 }
				// zero-shot: learning off, only the choice of context may act
				z := new_clone(m^, context.temp_allocator)
				z.frozen = true
				was := z.ctx
				hit := -1
				for t in 0..<256 { sy.meta_observe(z, rule, meta_mask(&r, w.a, 2)); if hit < 0 && z.live == first { hit = t + 1 } }
				frozen_runs += 1
				if hit > 0 && f1(meta_score(z, rule, w.a)) >= 950 { frozen_right += 1 }
				if z.ctx != was { frozen_changed += 1 }
			}
			b, e3 := meta_phase(m, rule, &r, w.a, 512, 2)
			append(&acq[mode], x); append(&ab[mode], y); append(&back[mode], b)
			merge(&endA[mode], e1); merge(&endB[mode], e2); merge(&endBack[mode], e3)
		}
		// dense store, same rule
		c := new(sy.Choir, context.temp_allocator)
		c.n = 32
		r := sy.rng_make(E * 3 + u64(k))
		for ph in 0..<3 {
			who := w.b if ph == 1 else w.a
			good, at := 0, -1
			x: Tally
			for t in 0..<512 {
				sy.choir_observe(c, {META.up, META.down, META.cap, META.bind, META.bind}, u64(meta_mask(&r, who, 2)))
				x = {}
				for i in 0..<32 { for j in 0..<32 { if i != j { tally(&x, c.w[i][j] >= META.bind, who[i] == who[j]) } } }
				if f1(x) >= 950 { good += 1; if good == 8 && at < 0 { at = t - 6 } } else { good = 0 }
			}
			switch ph {
			case 0: append(&acq[2], at); merge(&endA[2], x)
			case 1: append(&ab[2], at); merge(&endB[2], x)
			case 2: append(&back[2], at); merge(&endBack[2], x)
			}
		}
		free_all(context.temp_allocator)
	}
	// a never-learning control
	z := new(sy.Metamorph)
	_ = sy.meta_init(z, META, 32)
	z.frozen = true
	r := sy.rng_make(E)
	w := meta_world(E)
	_, none := meta_phase(z, META, &r, w.a, 512, 2)
	for name, i in ([3]string{"sparse_with_contexts", "sparse", "dense"}) {
		num(g, fmt.tprintf("%s_observations_to_learn_A_median", name), median(acq[i][:]))
		num(g, fmt.tprintf("%s_observations_to_learn_B_median", name), median(ab[i][:]))
		row(g, fmt.tprintf("%s_end_of_A_right_false_missed", name), {endA[i].tp, endA[i].fp, endA[i].fn})
		row(g, fmt.tprintf("%s_end_of_B_right_false_missed", name), {endB[i].tp, endB[i].fp, endB[i].fn})
		num(h, fmt.tprintf("%s_observations_to_restore_A_median", name), median(back[i][:]))
		row(h, fmt.tprintf("%s_after_return_right_false_missed", name), {endBack[i].tp, endBack[i].fp, endBack[i].fn})
	}
	row(g, "store_bytes_sparse_one_context__dense_32", {size_of(sy.Meta_Context), 32 * 32})
	num(g, "frozen_control_bindings", none.tp + none.fp)
	must(g, f1(endA[0]) >= 950 && f1(endB[0]) >= 950, "learning or relearning falls short of F1 0.95")
	must(g, none.tp + none.fp == 0, "a frozen store learned something")
	row(h, "zero_shot_learning_off_restored_of_runs", {frozen_right, frozen_runs}); num(h, "zero_shot_runs_that_changed_weights", frozen_changed)
	row(h, "context_A_kept_through_B", {retained, N})
	must(h, frozen_changed == 0, "the frozen restoration changed weights")
	must(h, 10 * frozen_right >= 9 * frozen_runs, "zero-shot restoration works in fewer than 9 of 10 runs")
	want(h, median(back[0][:]) < median(back[1][:]), "contexts restore no faster than relearning")
	return g, h
}

meta_score_ctx :: proc(m: ^sy.Metamorph, rule: sy.Meta_Rule, ctx: int, who: [32]int) -> (x: Tally) {
	for i in 0..<32 { for j in 0..<32 { if i != j { tally(&x, sy.meta_bound(m, rule, ctx, i, j), who[i] == who[j]) } } }
	return x
}

// Median with -1 (never) counted as very late; -1 back when the median run never got there.
median :: proc(v: []int) -> int {
	a := make([]int, len(v), context.temp_allocator)
	for x, i in v { y := x if x >= 0 else 1 << 30; j := i; for j > 0 && a[j - 1] > y { a[j] = a[j - 1]; j -= 1 }; a[j] = y }
	m := a[len(a) / 2]
	return m if m < 1 << 30 else -1
}

g13 :: proc() -> ^Gate {
	g := gate_make("G13", "Adaptive gain stability")
	RUNS :: 12
	base_of := [sy.Gain_Mode]u32{.FIXED = 5, .GLOBAL_DEGREE = 0, .LOCAL_DEGREE = GAIN_BASE} // each mode's own tuning winner
	totals: [sy.Gain_Mode]int
	for n in ([?]int{16, 48, 160}) { for mode in sy.Gain_Mode { for wide in 0..<2 {
		ok, all := 0, 0
		for s in ([?]Shape{.STAR, .COMPLETE, .DENSE, .WEIGHTED, .HUBS}) { for k in 0..<RUNS {
			x := net_shape(s, n, E + u64(k))
			at := -1
			if wide == 0 { _, at, _ = settle(u8, &x, mode, base_of[mode], E + u64(k), 1024) } else { _, at, _ = settle(u16, &x, mode, base_of[mode], E + u64(k), 1024) }
			all += 1
			if at >= 0 { ok += 1 }
		}}
		row(g, fmt.tprintf("n%d_%v_u%d_synced_of_runs", n, mode, 8 if wide == 0 else 16), {ok, all})
		if wide == 0 { totals[mode] += ok }
	}}}
	must(g, totals[.LOCAL_DEGREE] > totals[.FIXED], "local gain is not better than fixed gain")
	// changing connectivity: hubs appear and vanish every 64 ticks, one node stays alone; the residual ledger must hold
	bad, spread := 0, 0
	for k in 0..<8 {
		o := osc_make(u8, 48, E + u64(k))
		for t in 0..<64 {
			x := net_shape(.STAR if t % 3 == 0 else .SPARSE if t % 3 == 1 else .HUBS, 47, E + u64(k * 100 + t))
			x.g.n = 47
			prev := make([]i32, 47, context.temp_allocator)
			ps := make([]u8, 47, context.temp_allocator)
			copy(prev, o.res[:47]); copy(ps, o.shift[:47])
			d0 := o.discharged
			if sy.cadence_set(&o, &x.g, .LOCAL_DEGREE, GAIN_BASE) != .OK { bad += 1 }
			// value kept plus value reported as given up equals the value before, in units of 2^-31
			sum: i64
			for i in 0..<47 { sum += i64(prev[i]) << (31 - uint(ps[i])) - i64(o.res[i]) << (31 - uint(o.shift[i])) }
			if sum != o.discharged - d0 { bad += 1 }
			for _ in 0..<64 { sy.osc_step(&o, &x.g, 1) }
		}
		spread = max(spread, sy.arc_spread(o.phase[:47]))
		if o.phase[47] != osc_make(u8, 48, E + u64(k)).phase[47] { bad += 1 }
	}
	free_all(context.temp_allocator)
	num(g, "gain_change_ledger_or_isolation_failures", bad); num(g, "worst_spread_after_64_topologies", spread)
	must(g, bad == 0 && spread <= 4, "gain changes lose residual or destabilise the bank")
	// frequency disorder and conservative edge gain, on the same graphs
	node_sum, edge_sum := 0, 0
	for s in ([?]Shape{.STAR, .DENSE}) { for k in 0..<RUNS {
		x := net_shape(s, 48, E + u64(k))
		sp, _, _ := settle(u8, &x, .LOCAL_DEGREE, GAIN_BASE, E + u64(k), 1024)
		node_sum += sp
		edge_sum += symmetria_spread(&x, EDGE_BASE, E + u64(k), 1024)
	}}
	row(g, "sum_of_spreads_local_node_gain__conservative_edge_gain", {node_sum, edge_sum})
	return g
}

symmetria_spread :: proc(x: ^Net, base: u32, seed: u64, ticks: int, extra: u32 = 0) -> int {
	s := sy.Symmetria{res = make([]i32, x.g.m), shift = make([]u8, x.g.m), delta = make([]i32, x.g.n)}
	assert(sy.symmetria_gains(&s, &x.g, base) == .OK)
	for &v in s.shift { v += u8(extra) }
	o := osc_make(u8, x.g.n, seed)
	tot := make([]i64, x.g.n)
	for p, i in o.phase { tot[i] = i64(p) }
	for _ in 0..<ticks { sy.symmetria_step(&s, &x.g, tot) }
	for t, i in tot { o.phase[i] = u8(t) }
	return sy.arc_spread(o.phase)
}
