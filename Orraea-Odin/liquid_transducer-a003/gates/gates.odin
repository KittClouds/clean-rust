package lst_gates

import chr "../../chronocyte/src"
import lst "../src"

// Measures the LST-a001 charter gates and the lst-a002 repairs, on the lst-a003 cell. The six-arm comparison is in experiment/. Every field is a plain count and its name is its name in the run's JSON.
// Random streams are SplitMix64 with fixed seeds, chosen before the first run and not changed since.
Report :: struct {
	// G0
	cell_bytes, receipt_bytes, receipt_bitflips_caught:                                   int,
	// G1: conserved decay
	ls1_pos, ls1_neg:                                                                     int,
	ls1_stuck, ls1_unconserved, ls1_max_asymmetry:                                        int,
	// G2: contraction and E_8 armor
	esp_l1, esp_max_l1_64_starts, envelope_l1_liquid, envelope_l1_viscous, envelope_l1_crystal: int,
	e8_spike_repaired, e8_tie_refused:                                                    int,
	armor_spikes, armor_spikes_repaired, armor_lattice_shifts, armor_lattice_shifts_refused: int,
	// G3: compiled crystals
	robdd_parity_lanes, robdd_parity_ops, robdd_random_rules, robdd_random_mismatches:    int,
	// G4: protocol and latch, 200 episodes each
	protocol_liquid, protocol_rigid, protocol_decays_on_unknown, protocol_skip_unknown:   int,
	protocol_sequences, protocol_sequence_errors:                                         int,
	latch_cell, latch_rigid, latch_liquid_only:                                           int,
	// G5: the 2,560-tick lifecycle
	ls7_hits, ls7_crystal, ls7_glitch_melts, ls7_mid_ramp_locks, ls7_a_wakes, ls7_d_false_wakes: int,
	ls7_false_melts, ls7_plain_hits, ls7_rigid_hits:                                      int,
	// the same over 200 other streams
	sweep_runs, sweep_all_conditions_met, sweep_min_hits, sweep_below_2350:               int,
	sweep_glitch_melts, sweep_mid_ramp_locks, sweep_mid_ramp_corrupt:                     int,
	sweep_runs_a_woke, sweep_d_false_wakes, sweep_false_melts, sweep_false_melts_undone:  int,
	sweep_crystals, sweep_crystals_wrong:                                                 int,
	sweep_hits, sweep_plain_hits, sweep_return_hits, sweep_plain_return_hits:             int,
	// shelter: 5,000 returns, 5,000 unrelated rules, then 1,000 rules at each distance out of 16
	wake_true, wake_novel:                                                                int,
	wake_d1, wake_d2, wake_d3, wake_d4, wake_d5, wake_d6:                                 int,
	// how many of 100 crystals melt, whole or in one place, within 512 ticks of d of their 16 answers changing
	drift_d0, drift_d1, drift_d2, drift_d3, drift_d4, drift_d6, drift_d8:                 int,
	// cold start
	restart_wake_tick:                                                                    int,
	softened_after:                                                                       int,
	// lst-a002: lanes whose path differs from every earlier lane's
	envelope_distinct_lanes:                                                              int,
	// target = the input d ticks ago, which the address does not hold for d > 2. 12 streams, last 1,024 ticks each
	recall_asked, recall_d3, recall_d4, recall_d5, recall_d6, recall_d8, recall_rule_alone: int,
	// how often the envelope answered in the 200 streams, and how both did on those ticks
	sweep_envelope_answers, sweep_envelope_hits, sweep_envelope_rule_hits:                int,
	// 200 streams with 10% wrong labels
	noisy_all_conditions_met, noisy_runs_a_woke, noisy_glitch_melts, noisy_mid_ramp_locks, noisy_d_false_wakes: int,
	noisy_false_melts, noisy_hits, noisy_plain_hits:                                      int,
	// one of 16 answers changes at tick 640 of 1,920, in 200 streams
	change1_learned, change1_asked, change1_hits:                                         int,
}

Rng :: struct {
	s: u64,
}

next :: proc "contextless" (r: ^Rng) -> u64 {
	r.s += 0x9E3779B97F4A7C15
	z := r.s
	z = (z ~ (z >> 30)) * 0xBF58476D1CE4E5B9
	z = (z ~ (z >> 27)) * 0x94D049BB133111EB
	return z ~ (z >> 31)
}

below :: proc "contextless" (r: ^Rng, n: u64) -> int {
	return int(((next(r) >> 32) * n) >> 32)
}

// Four rules over (x_t, x_t-1, x_t-2, context), at least 6 of 16 answers apart
LAW_A :: u64(0x9669) // parity
LAW_B :: u64(0xE880) // three or more ones
LAW_C :: u64(0xCA35)
LAW_D :: u64(0x1F2C) // never seen before it appears

run :: proc(sealed: ^Journal) -> (r: Report) {
	receipt_gate(&r)
	decay_gate(&r)
	contraction_gate(&r)
	armor_gate(&r)
	robdd_gate(&r)
	protocol_gate(&r)
	latch_gate(&r)
	lifecycle_gate(&r, sealed)
	shelter_gate(&r)
	drift_gate(&r)
	restart_gate(&r, sealed)
	recall_gate(&r)
	change_gate(&r)
	return r
}

// The six charter gates, then the lst-a002 repairs
passed :: proc(r: Report) -> [7]bool {
	return {
		r.cell_bytes == 640 && r.receipt_bytes == 64 && r.receipt_bitflips_caught == 512 && r.restart_wake_tick == 24 && r.softened_after > 0,
		r.ls1_pos == 4 && r.ls1_neg == -4 && r.ls1_stuck == 0 && r.ls1_unconserved == 0,
		r.esp_l1 <= 4 && r.e8_spike_repaired == 1 && r.e8_tie_refused == 1 &&
		r.armor_spikes_repaired == r.armor_spikes && r.armor_lattice_shifts_refused == r.armor_lattice_shifts,
		r.robdd_parity_lanes == 64 && r.robdd_parity_ops <= 8 && r.robdd_random_mismatches == 0,
		r.protocol_liquid == 200 && r.protocol_rigid < 200 && r.protocol_sequence_errors == 0 &&
		r.latch_cell == 200 && r.latch_rigid == 0 && r.latch_liquid_only < 200,
		r.ls7_hits >= 2350 && r.ls7_glitch_melts == 0 && r.ls7_mid_ramp_locks == 0 && r.ls7_a_wakes >= 1 && r.ls7_d_false_wakes == 0,
		r.envelope_distinct_lanes == 8 && r.recall_d4 * 10 >= r.recall_asked * 7 && r.recall_rule_alone * 10 < r.recall_asked * 5 * 6 &&
		r.drift_d1 >= 50 && r.drift_d0 <= 10 && r.change1_learned >= 150 && r.sweep_envelope_hits >= r.sweep_envelope_rule_hits,
	}
}

@(private)
receipt_gate :: proc(r: ^Report) {
	r.cell_bytes, r.receipt_bytes = size_of(lst.Lst_Cell_640), size_of(lst.Lst_Receipt_64)
	c: lst.Lst_Cell_640
	lst.lst_cell_init(&c)
	lst.lst_tick(&c, 5, .ONE)
	rc := c.last
	lst.lst_receipt_seal(&rc, 99)
	for bit in 0..<512 {
		raw := transmute([64]u8)rc
		raw[bit >> 3] ~= u8(1) << u32(bit & 7)
		if !lst.lst_receipt_verify(transmute(lst.Lst_Receipt_64)raw, 99) { r.receipt_bitflips_caught += 1 }
	}
}

@(private)
decay_gate :: proc(r: ^Report) {
	a, ra, b, rb := i32(30), i32(32), i32(-30), i32(32)
	for _ in 0..<128 {
		a, ra = lst.lst_decay(a, ra, 6)
		b, rb = lst.lst_decay(b, rb, 6)
	}
	r.ls1_pos, r.ls1_neg = int(a), int(b)
	for k in u32(1)..=6 {
		for start in i32(0)..=511 {
			mid := (i32(1) << k) >> 1
			p, rp, n, rn := start, mid, -start, mid
			for _ in 0..<1024 {
				p0, rp0 := p, rp
				p, rp = lst.lst_decay(p, rp, k)
				n, rn = lst.lst_decay(n, rn, k)
				if (p << k) + rp != (p0 << k) + rp0 - p0 { r.ls1_unconserved += 1 }
				r.ls1_max_asymmetry = max(r.ls1_max_asymmetry, int(abs(p + n)))
			}
			if p != 0 || n != 0 { r.ls1_stuck += 1 }
		}
	}
}

@(private)
contraction_gate :: proc(r: ^Report) {
	k: [16]u32
	res: [16]i32
	speeds := [4]u32{1, 2, 4, 6}
	for i in 0..<16 { k[i], res[i] = speeds[i >> 2], (i32(1) << speeds[i >> 2]) >> 1 }
	for start in 0..=64 { // start 0 is the charter's +300 against -300
		rng := Rng{u64(1000 + start)}
		a, b: [16]i32
		for i in 0..<16 {
			a[i], b[i] = 300, -300
			if start > 0 { a[i], b[i] = i32(below(&rng, 1023)) - 511, i32(below(&rng, 1023)) - 511 }
		}
		ra, rb := res, res
		for _ in 0..<640 {
			u: [16]i32
			for &v in u { v = i32(below(&rng, 3)) * 64 - 64 }
			lst.lst_htanh_step(&a, &ra, k, u)
			lst.lst_htanh_step(&b, &rb, k, u)
		}
		gap := 0
		for i in 0..<16 { gap += int(abs(a[i] - b[i])) }
		if start == 0 { r.esp_l1 = gap } else { r.esp_max_l1_64_starts = max(r.esp_max_l1_64_starts, gap) }
	}

	// the cell's own envelope, held in each phase
	out := [lst.Lst_Phase]^int{.LIQUID = &r.envelope_l1_liquid, .VISCOUS = &r.envelope_l1_viscous, .CRYSTAL = &r.envelope_l1_crystal}
	for phase in lst.Lst_Phase {
		rng := Rng{77}
		a, b: lst.Lst_Cell_640
		lst.lst_cell_init(&a)
		lst.lst_cell_init(&b)
		a.phase, b.phase = phase, phase
		for i in 0..<8 { a.re[i], a.im[i], b.re[i], b.im[i] = 300, 300, -300, -300 }
		for _ in 0..<640 {
			u := i32(below(&rng, 2)) * 2 - 1
			lst.lst_liquid_step(&a, u)
			lst.lst_liquid_step(&b, u)
		}
		for i in 0..<8 { out[phase]^ += int(abs(i32(a.re[i]) - i32(b.re[i])) + abs(i32(a.im[i]) - i32(b.im[i]))) }
	}
}

@(private)
armor_gate :: proc(r: ^Report) {
	y, s := lst.lst_armor({9, -1, 1, 0, -1, 1, 0, 0})
	r.e8_spike_repaired = int(s == .LATTICE_REPAIRED && y == {})
	tie := [8]i32{8, 8, 0, 0, 0, 0, 0, 0}
	y, s = lst.lst_armor(tie)
	r.e8_tie_refused = int(s == .LATTICE_REJECTED && y == tie)

	rng := Rng{31}
	for _ in 0..<32 {
		clean: lst.Lst_Cell_640
		lst.lst_cell_init(&clean)
		for lane in u8(0)..<8 {
			v := below(&rng, 3)
			if v > 0 { lst.lst_latch_write(&clean, lane, v == 1) }
		}
		for lane in 0..<8 {
			for size in i16(-11)..=11 {
				if size == 0 { continue }
				c := clean
				c.latch[lane] += size
				r.armor_spikes += 1
				if lst.lst_armor_latches(&c) == .LATTICE_REPAIRED && c.latch == clean.latch { r.armor_spikes_repaired += 1 }
			}
		}
		// all 240 shortest lattice vectors: each moves the latches onto another lattice point
		for v in 0..<240 {
			c := clean
			if v < 112 {
				at := 0
				for i in 0..<8 {
					for j := i + 1; j < 8; j += 1 {
						if at == v >> 2 {
							c.latch[i] += 16 if v & 1 == 0 else -16
							c.latch[j] += 16 if v & 2 == 0 else -16
						}
						at += 1
					}
				}
			} else {
				bits := v - 112
				odd := bits
				odd ~= odd >> 4
				odd ~= odd >> 2
				odd ~= odd >> 1
				bits |= (odd & 1) << 7
				for i in 0..<8 { c.latch[i] += 8 if (bits >> u32(i)) & 1 == 0 else -8 }
			}
			hurt := c.latch
			r.armor_lattice_shifts += 1
			if lst.lst_armor_latches(&c) == .LATTICE_REJECTED && c.latch == hurt { r.armor_lattice_shifts_refused += 1 }
		}
	}
}

@(private)
robdd_gate :: proc(r: ^Report) {
	pins := chr.CHR_VAR_MASK
	parity := chr.chr_robdd_compile_hillclimb(0x9669_9669_9669_9669)
	diff := chr.chr_eval_pins6(&parity, pins) ~ 0x9669_9669_9669_9669
	r.robdd_parity_lanes, r.robdd_parity_ops = 64 - chr.chr_pop64(diff), parity.basic_ops
	rng := Rng{41}
	for _ in 0..<4096 {
		c: lst.Lst_Cell_640
		lst.lst_cell_init(&c)
		rule := next(&rng)
		lst.lst_load_crystal(&c, rule, max(u64))
		prog, ok := lst.lst_compile_crystal(&c)
		r.robdd_random_rules += 1
		if !ok || chr.chr_eval_pins6(&prog, pins) != rule { r.robdd_random_mismatches += 1 }
	}
}

// Keeps the most recent position of a completed A and A-B, which is the same rule stated without decay
@(private)
protocol_by_position :: proc(tokens: []u8) -> bool {
	at, last_a, last_ab := 0, -9, -9
	fired := false
	for t in tokens {
		if t == 0 { continue }
		at += 1
		if t == 1 { last_a = at }
		if t == 2 && at - last_a <= 3 { last_ab = at }
		if t == 3 && at - last_ab <= 3 { fired = true }
	}
	return fired
}

@(private)
protocol_gate :: proc(r: ^Report) {
	orders := [6][3]u8{{1, 2, 3}, {2, 1, 3}, {1, 3, 2}, {3, 2, 1}, {2, 3, 1}, {3, 1, 2}}
	rng := Rng{60}
	for ep in 0..<200 {
		order := orders[0]
		if ep >= 100 { order = orders[1 + below(&rng, 5)] }
		seq: [64]u8
		n := 0
		for t in order {
			seq[n] = t
			n += 1
			for n < 48 && below(&rng, 100) < 60 { n += 1 } // an unknown token, already 0
		}
		want := ep < 100
		cell: lst.Lst_Protocol
		fired, ticking_fired := false, false
		a, ra, ab, rab := i32(0), i32(2), i32(0), i32(2) // the starter design: unknown tokens leak too
		rigid, skip := 0, 0
		for t in seq[:n] {
			fired |= lst.lst_protocol_step(&cell, t)
			a, ra = lst.lst_decay(a, ra, 2)
			ab, rab = lst.lst_decay(ab, rab, 2)
			if t == 1 { a = min(a + 128, 511) }
			if t == 2 && a >= 48 { ab = min(ab + 128, 511) }
			ticking_fired |= t == 3 && ab >= 48
			if rigid < 3 { rigid = rigid + 1 if rigid >= 0 && int(t) == rigid + 1 else -1 }
			if skip < 3 && t != 0 { skip = skip + 1 if skip >= 0 && int(t) == skip + 1 else -1 }
		}
		r.protocol_liquid += int(fired == want)
		r.protocol_decays_on_unknown += int(ticking_fired == want)
		r.protocol_rigid += int((rigid == 3) == want)
		r.protocol_skip_unknown += int((skip == 3) == want)
	}
	for code in 0..<65536 {
		seq: [8]u8
		for i in 0..<8 { seq[i] = u8((code >> u32(i * 2)) & 3) }
		p: lst.Lst_Protocol
		fired := false
		for t in seq { fired |= lst.lst_protocol_step(&p, t) }
		r.protocol_sequences += 1
		r.protocol_sequence_errors += int(fired != protocol_by_position(seq[:]))
	}
}

// A cue, 256 distractors of which 15% are out of vocabulary, then: what was the cue?
@(private)
latch_gate :: proc(r: ^Report) {
	rng := Rng{61}
	for ep in 0..<200 {
		cue := i32(1 if ep & 1 == 0 else -1)
		c: lst.Lst_Cell_640
		lst.lst_cell_init(&c)
		lst.lst_latch_write(&c, 0, cue > 0)
		lane, res := cue * 128, i32(16) // a lane of the liquid at its slowest leak
		rigid_alive := true
		for _ in 0..<256 {
			addr := u8(below(&rng, 64))
			if below(&rng, 100) < 15 { addr = lst.LST_OOD }
			lst.lst_tick(&c, addr, .NONE)
			if addr == lst.LST_OOD {
				rigid_alive = false // no arc for this symbol
				continue
			}
			lane, res = lst.lst_decay(lane, res, 5)
			lane = lst.lst_clamp(lane + (32 if addr & 1 == 1 else -32), -511, 511)
		}
		r.latch_cell += int(lst.lst_latch_read(&c, 0) == cue)
		r.latch_rigid += int(rigid_alive)
		r.latch_liquid_only += int(lane != 0 && (lane > 0) == (cue > 0))
	}
}

TICKS :: 2560

Journal :: struct {
	items: [64]lst.Lst_Receipt_64,
	len:   int,
	total: int, // how many were sealed, kept or not
}

Life :: struct {
	hits, crystal, glitch_melts, mid_ramp_locks, a_wakes, d_false_wakes, false_melts: int,
	mid_ramp_corrupt, false_melts_undone, crystals, crystals_wrong:                   int,
	plain_hits, rigid_hits, return_hits, plain_return_hits:                           int,
	envelope_answers, envelope_hits, envelope_rule_hits:                              int,
}

is_glitch :: proc "contextless" (t: int) -> bool {
	return t == 300 || t == 301 || t == 800 || t == 801 || t == 1800 || t == 1801
}

// A 0..511, B ..1023, ramp from B to C ..1279, C ..1535, A again ..2047, D ..2559.
// noise% of labels are flipped, and all of them in the three glitches. Hits are counted against the true answer.
lifecycle :: proc(seed: u64, keep: ^Journal, noise := 5) -> (life: Life) {
	rng := Rng{seed}
	x, ctx: [TICKS]u8
	for &v in x { v = u8(next(&rng) >> 63) }
	for &v in ctx { v = u8(next(&rng) >> 63) }
	c: lst.Lst_Cell_640
	lst.lst_cell_init(&c)
	plain, plain_doubt: u64 = 0, max(u64) // all in doubt: the first label is believed
	melted_right := false
	for t in 0..<TICKS {
		addr := x[t] | (ctx[t] << 3)
		if t >= 1 { addr |= x[t - 1] << 1 }
		if t >= 2 { addr |= x[t - 2] << 2 }
		draw := below(&rng, 256)
		noisy := below(&rng, 100) < noise
		law := LAW_A
		switch {
		case t < 512:  law = LAW_A
		case t < 1024: law = LAW_B
		case t < 1280: law = LAW_C if draw < t - 1024 else LAW_B
		case t < 1536: law = LAW_C
		case t < 2048: law = LAW_A
		case:          law = LAW_D
		}
		truth := u8((law >> addr) & 1)
		seen := truth ~ u8(noisy || is_glitch(t))
		before := c.lut
		out, _ := lst.lst_tick(&c, addr, .ONE if seen == 1 else .ZERO)
		hit := int(out == truth)
		life.hits += hit
		if c.last.flags & lst.LST_FLAG_ENVELOPE != 0 {
			life.envelope_answers += 1
			life.envelope_hits += hit
			life.envelope_rule_hits += int(u8((before >> addr) & 1) == truth)
		}
		life.crystal += int(c.phase == .CRYSTAL)
		life.rigid_hits += int(u8((LAW_A >> addr) & 1) == truth)

		// the best simple learner found: no phases, an answer flips after two labels in a row against it
		plain_hit := int(u8((plain >> addr) & 1) == truth)
		life.plain_hits += plain_hit
		if t >= 1536 && t < 1600 {
			life.return_hits += hit
			life.plain_return_hits += plain_hit
		}
		doubt := (plain_doubt >> addr) & 1 == 1
		plain_doubt &= ~(u64(1) << addr)
		if u8((plain >> addr) & 1) != seen {
			if doubt { plain ~= u64(1) << addr } else { plain_doubt |= u64(1) << addr }
		}

		#partial switch c.last.event {
		case .MELTED_ABRUPT, .MELTED_GRADUAL:
			// counted up to 8 ticks after a glitch starts, not only on the glitch itself
			for g in ([3]int{300, 800, 1800}) { life.glitch_melts += int(t >= g && t < g + 8) }
			// the frozen rule was right and nothing had changed
			melted_right = (t < 1024 || t >= 1280) && (before ~ law) & 0xFFFF == 0
			life.false_melts += int(melted_right)
		case .CRYSTALLIZED:
			ramp := t >= 1024 && t < 1280
			life.mid_ramp_locks += int(ramp)
			life.crystals += int(!ramp)
			life.crystals_wrong += int(!ramp && distance(c.lut, law) != 0)
			life.mid_ramp_corrupt += int(ramp && (c.lut ~ LAW_B) & 0xFFFF != 0 && (c.lut ~ LAW_C) & 0xFFFF != 0)
		case .VERNALIS_WAKE:
			own := nearest_law(c.lut) == law // D's own crystal may melt and wake again
			life.a_wakes += int(t >= 1536 && t < 2048 && own)
			life.d_false_wakes += int(t >= 2048 && !own)
			life.false_melts_undone += int(melted_right && own)
		}
		if keep != nil && c.last.event != .NONE { journal_add(keep, c.last) }
	}
	if keep != nil { // damage the latches twice, once within repair and once beyond it
		lst.lst_latch_write(&c, 2, true)
		lst.lst_latch_write(&c, 5, false)
		c.latch[2] += 9
		lst.lst_armor_latches(&c)
		journal_add(keep, c.last)
		c.latch[5] += 40
		lst.lst_armor_latches(&c)
		journal_add(keep, c.last)
	}
	return life
}

@(private)
journal_add :: proc(j: ^Journal, r: lst.Lst_Receipt_64) {
	if j.len < len(j.items) {
		j.items[j.len] = r
		j.len += 1
	}
	j.total += 1
}

@(private)
lifecycle_gate :: proc(r: ^Report, sealed: ^Journal) {
	life := lifecycle(20261223, sealed)
	r.ls7_hits, r.ls7_crystal = life.hits, life.crystal
	r.ls7_glitch_melts, r.ls7_mid_ramp_locks = life.glitch_melts, life.mid_ramp_locks
	r.ls7_a_wakes, r.ls7_d_false_wakes, r.ls7_false_melts = life.a_wakes, life.d_false_wakes, life.false_melts
	r.ls7_plain_hits, r.ls7_rigid_hits = life.plain_hits, life.rigid_hits
	r.sweep_min_hits = TICKS
	for seed in u64(6001)..=6200 { // not used for any earlier version, nor to choose settings
		s := lifecycle(seed, nil)
		r.sweep_runs += 1
		r.sweep_all_conditions_met += int(s.hits >= 2350 && s.glitch_melts == 0 && s.mid_ramp_locks == 0 && s.a_wakes >= 1 && s.d_false_wakes == 0)
		r.sweep_min_hits = min(r.sweep_min_hits, s.hits)
		r.sweep_below_2350 += int(s.hits < 2350)
		r.sweep_glitch_melts += s.glitch_melts
		r.sweep_mid_ramp_locks += s.mid_ramp_locks
		r.sweep_mid_ramp_corrupt += s.mid_ramp_corrupt
		r.sweep_false_melts_undone += s.false_melts_undone
		r.sweep_runs_a_woke += int(s.a_wakes > 0)
		r.sweep_d_false_wakes += s.d_false_wakes
		r.sweep_false_melts += s.false_melts
		r.sweep_crystals += s.crystals
		r.sweep_crystals_wrong += s.crystals_wrong
		r.sweep_hits += s.hits
		r.sweep_plain_hits += s.plain_hits
		r.sweep_return_hits += s.return_hits
		r.sweep_plain_return_hits += s.plain_return_hits
		r.sweep_envelope_answers += s.envelope_answers
		r.sweep_envelope_hits += s.envelope_hits
		r.sweep_envelope_rule_hits += s.envelope_rule_hits

		n := lifecycle(seed, nil, 10)
		r.noisy_all_conditions_met += int(n.hits >= 2350 && n.glitch_melts == 0 && n.mid_ramp_locks == 0 && n.a_wakes >= 1 && n.d_false_wakes == 0)
		r.noisy_runs_a_woke += int(n.a_wakes > 0)
		r.noisy_glitch_melts += n.glitch_melts
		r.noisy_mid_ramp_locks += n.mid_ramp_locks
		r.noisy_d_false_wakes += n.d_false_wakes
		r.noisy_false_melts += n.false_melts
		r.noisy_hits += n.hits
		r.noisy_plain_hits += n.plain_hits
	}
}

@(private)
distance :: proc "contextless" (a, b: u64) -> int {
	return chr.chr_pop64((a ~ b) & 0xFFFF)
}

@(private)
nearest_law :: proc "contextless" (lut: u64) -> (best: u64) {
	best = LAW_A
	for law in ([3]u64{LAW_B, LAW_C, LAW_D}) { if distance(lut, law) < distance(lut, best) { best = law } }
	return best
}

@(private)
flip_answers :: proc "contextless" (rng: ^Rng, law: u64, d: int) -> u64 {
	out := law
	for distance(out, law) < d {
		bit := u64(1) << u32(below(rng, 16))
		out = (out & ~bit) | (~law & bit)
	}
	return out
}

// Does a cell whose shelter holds A, B, C and one more rule wake a crystal in 24 ticks of the given rule?
@(private)
probe_wakes :: proc(rng: ^Rng, law: u64) -> (woke: bool, slot: u8) {
	c: lst.Lst_Cell_640
	lst.lst_cell_init(&c)
	for s in ([4]u64{LAW_A, LAW_B, LAW_C, 0x3C5A}) { lst.lst_shelter_add(&c, s, 0xFFFF, 0) }
	c.probe_ticks = 0
	for _ in 0..<24 {
		addr := u8(below(rng, 16))
		seen := u8((law >> addr) & 1) ~ u8(below(rng, 100) < 5)
		lst.lst_tick(&c, addr, .ONE if seen == 1 else .ZERO)
	}
	return c.last.event == .VERNALIS_WAKE, c.active_shelter
}

@(private)
shelter_gate :: proc(r: ^Report) {
	rng := Rng{500}
	for _ in 0..<5000 {
		woke, slot := probe_wakes(&rng, LAW_A)
		r.wake_true += int(woke && slot == 0)
		novel := next(&rng) & 0xFFFF
		for min(distance(novel, LAW_A), distance(novel, LAW_B), distance(novel, LAW_C), distance(novel, 0x3C5A)) < 6 { novel = next(&rng) & 0xFFFF }
		woke, _ = probe_wakes(&rng, novel)
		r.wake_novel += int(woke)
	}
	near := [6]^int{&r.wake_d1, &r.wake_d2, &r.wake_d3, &r.wake_d4, &r.wake_d5, &r.wake_d6}
	for out, i in near {
		for _ in 0..<1000 {
			woke, slot := probe_wakes(&rng, flip_answers(&rng, LAW_A, i + 1))
			out^ += int(woke && slot == 0)
		}
	}
}

@(private)
drift_gate :: proc(r: ^Report) {
	rng := Rng{600}
	sizes := [7]int{0, 1, 2, 3, 4, 6, 8}
	outs := [7]^int{&r.drift_d0, &r.drift_d1, &r.drift_d2, &r.drift_d3, &r.drift_d4, &r.drift_d6, &r.drift_d8}
	for d, i in sizes {
		for _ in 0..<100 {
			law := flip_answers(&rng, LAW_A, d)
			c: lst.Lst_Cell_640
			lst.lst_cell_init(&c)
			lst.lst_load_crystal(&c, LAW_A, 0xFFFF)
			noticed := false
			for _ in 0..<512 {
				addr := u8(below(&rng, 16))
				seen := u8((law >> addr) & 1) ~ u8(below(&rng, 100) < 5)
				noticed ||= c.phase != .CRYSTAL || c.last.event == .LOCAL_MELT
				if !noticed { lst.lst_tick(&c, addr, .ONE if seen == 1 else .ZERO) } // keep drawing: the stream stays aligned
			}
			outs[i]^ += int(noticed || c.phase != .CRYSTAL || c.last.event == .LOCAL_MELT)
		}
	}
}

@(private)
restart_gate :: proc(r: ^Report, sealed: ^Journal) {
	rng := Rng{700}
	c: lst.Lst_Cell_640
	lst.lst_restore(&c, sealed.items[:sealed.len])
	for t in 1..=64 {
		addr := u8(below(&rng, 16))
		seen := u8((LAW_B >> addr) & 1) ~ u8(below(&rng, 100) < 5)
		lst.lst_tick(&c, addr, .ONE if seen == 1 else .ZERO)
		if c.last.event == .VERNALIS_WAKE && r.restart_wake_tick == 0 { r.restart_wake_tick = t }
	}

	// reach VISCOUS on a stream too noisy to freeze, then change the rule
	lst.lst_cell_init(&c)
	for t := 0; t < 4096 && c.phase != .VISCOUS; t += 1 {
		addr := u8(t & 15)
		seen := u8((LAW_A >> addr) & 1) ~ u8(t & 7 == 7)
		lst.lst_tick(&c, addr, .ONE if seen == 1 else .ZERO)
	}
	if c.phase == .VISCOUS {
		for t in 1..=256 {
			addr := u8(t & 15)
			lst.lst_tick(&c, addr, .ONE if (LAW_A >> addr) & 1 == 0 else .ZERO)
			if c.last.event == .SOFTENED {
				r.softened_after = t
				break
			}
		}
	}
}

@(private)
recall_gate :: proc(r: ^Report) {
	{ // which lanes ever differ from every earlier one?
		rng := Rng{78}
		c: lst.Lst_Cell_640
		lst.lst_cell_init(&c)
		differs: [8][8]bool
		for _ in 0..<640 {
			lst.lst_liquid_step(&c, i32(below(&rng, 2)) * 2 - 1)
			for i in 0..<8 { for j in 0..<i { differs[i][j] |= c.re[i] != c.re[j] || c.im[i] != c.im[j] } }
		}
		for i in 0..<8 {
			own := true
			for j in 0..<i { own &&= differs[i][j] }
			r.envelope_distinct_lanes += int(own)
		}
	}
	r.recall_asked = 12 * 1024
	delays := [5]uint{3, 4, 5, 6, 8}
	outs := [5]^int{&r.recall_d3, &r.recall_d4, &r.recall_d5, &r.recall_d6, &r.recall_d8}
	for d, i in delays {
		for seed in u64(4001)..=4012 {
			rng := Rng{seed}
			c: lst.Lst_Cell_640
			lst.lst_cell_init(&c)
			past: u64 = 0 // newest input in bit 0
			for t in 0..<2048 {
				past = (past << 1) | (next(&rng) >> 63)
				addr := u8(past & 7) | u8(next(&rng) >> 63) << 3
				truth := u8((past >> d) & 1)
				seen := truth ~ u8(below(&rng, 100) < 5)
				ruled := u8((c.lut >> addr) & 1)
				out, _ := lst.lst_tick(&c, addr, .ONE if seen == 1 else .ZERO)
				if t < 1024 { continue }
				outs[i]^ += int(out == truth)
				r.recall_rule_alone += int(ruled == truth) // over all five delays
			}
		}
	}
}

@(private)
change_gate :: proc(r: ^Report) {
	for seed in u64(7001)..=7200 {
		rng := Rng{seed}
		changed := flip_answers(&rng, LAW_A, 1)
		c: lst.Lst_Cell_640
		lst.lst_cell_init(&c)
		for t in 0..<1920 {
			addr := u8(below(&rng, 16))
			truth := u8(((LAW_A if t < 640 else changed) >> addr) & 1)
			seen := truth ~ u8(below(&rng, 100) < 5)
			out, _ := lst.lst_tick(&c, addr, .ONE if seen == 1 else .ZERO)
			if t >= 640 && ((LAW_A ~ changed) >> addr) & 1 == 1 {
				r.change1_asked += 1
				r.change1_hits += int(out == truth)
			}
		}
		r.change1_learned += int(distance(c.lut, changed) == 0)
	}
}
