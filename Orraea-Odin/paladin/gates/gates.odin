package paladin_gates

import "core:math/bits"
import paladin "../src"

// Measures every gate of the PALADIN-a001 charter. Whatever can be checked for all cases is, the rest uses
// fixed seeds. Every field is a plain count, and its name is its name in the run's JSON file.
Report :: struct {
	// G0
	receipt_bytes, receipt_bitflips_caught:                                                    int,
	// G1: BCH64
	ebch_unique_syndromes, ebch_w3_rejected, ebch_w3_miscorrected:                             int,
	ebch_w4_rejected, ebch_w4_miscorrected:                                                    int,
	rm_alpha, rm_col_min, rm_col_max, rm_trials, rm_fails:                                     int,
	seeker_alpha, seeker_col_min, seeker_col_max, seeker_trials, seeker_fails:                 int,
	neg_alpha, neg_rejected, lift_factored:                                                    int,
	// G2: BB72. "silent" means wrong data accepted. _resolved counts are after the reread step.
	bb72_1d1s_immediate, bb72_1d1s_3check, bb72_1d1s_resolved:                                 int,
	bb72_2d1s_trials, bb72_2d1s_resolved:                                                      int,
	bb72_0d2s_unguarded_silent, bb72_0d2s_guarded_silent, bb72_0d2s_guarded_3check:            int,
	bb72_0d2s_resolved:                                                                        int,
	bb72_1d2s_trials, bb72_1d2s_silent_one_pass, bb72_1d2s_silent_after_reread:                int,
	bb72_0d3s_trials, bb72_0d3s_silent_one_pass, bb72_0d3s_silent_after_reread:                int,
	// G3: lattices, trials of 50 rounds that end where they began
	e8_kissing, lattice_trials:                                                                int,
	gauss_z8, gauss_e8, spike_z8, spike_e8, box_z8, box_e8:                                    int,
	lattice_points, lattice_e8_certain, lattice_certain_past_radius, lattice_rejected_changed: int,
	// G4: stream and Floquet
	stream_trials, stream_data_repaired, stream_parity_safe:                                   int,
	stream_single_faults, stream_single_exact:                                                 int,
	stream_pair_faults, stream_pair_exact, stream_pair_refused, stream_pair_silent:            int,
	stream_triple_silent:                                                                      int,
	floquet_noncommuting, floquet_commute_fails, floquet_paulis_detected:                      int,
	// G5: morph and baseline
	mig_trials, mig_unscrubbed_silent, mig_scrubbed_exact, mig_refused:                        int,
	morph_promoted_mask, morph_trials, morph_naive_corrupt, morph_flagged:                     int,
	morph_old6_intact, morph_witness_discharged, morph_ledger_discharged, morph_false_refused: int,
	tmr_trials, tmr_same_lane_fails, ebch_two_bit_exact:                                       int,
}

Rng :: struct {
	s: u64,
}

// SplitMix64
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

Tables :: struct {
	bch: paladin.Bch64_Tables,
	bb:  paladin.Bb72_Tables,
	rm:  paladin.Rm16_Tables,
	p:   [16]u64,
}

tables_init :: proc "contextless" (t: ^Tables) {
	paladin.bch64_tables_init(&t.bch)
	paladin.bb72_tables_init(&t.bb)
	paladin.rm16_tables_init(&t.rm)
	paladin.morph_p_cols_init(&t.bch, &t.p)
}

run :: proc(t: ^Tables) -> (r: Report) {
	receipt_gate(&r)
	bch_gate(t, &r)
	lift_gate(t, &r)
	bb72_gate(t, &r)
	lattice_gate(&r)
	stream_gate(&r)
	floquet_gate(&r)
	morph_gate(t, &r)
	return r
}

@(private)
receipt_gate :: proc(r: ^Report) {
	r.receipt_bytes = size_of(paladin.Paladin_Receipt_64)
	rc := paladin.receipt_init(.STREAM, .REPAIRED_WITHIN_RADIUS, 5)
	paladin.receipt_seal(&rc, 3, 99)
	for bit in 0..<512 {
		raw := transmute([64]u8)rc
		raw[bit >> 3] ~= u8(1) << u32(bit & 7)
		if !paladin.receipt_verify(transmute(paladin.Paladin_Receipt_64)raw, 3, 99) { r.receipt_bitflips_caught += 1 }
	}
}

@(private)
bch_gate :: proc(t: ^Tables, r: ^Report) {
	seen: [paladin.BCH64_SYN_SPACE]bool
	col := t.bch.cols64
	seen[0] = true
	r.ebch_unique_syndromes = 1
	for a in 0..<64 {
		for b := a; b < 64; b += 1 {
			s := col[a] if a == b else col[a] ~ col[b]
			if !seen[s] { seen[s] = true; r.ebch_unique_syndromes += 1 }
		}
	}
	rejects :: proc(t: ^Tables, s: u16) -> bool {
		return s != 0 && t.bch.single_lut[s] == 0xFF && t.bch.pair_lut[s] == 0xFFFF
	}
	for a in 0..<64 {
		for b := a + 1; b < 64; b += 1 {
			for c := b + 1; c < 64; c += 1 {
				s3 := col[a] ~ col[b] ~ col[c]
				if rejects(t, s3) { r.ebch_w3_rejected += 1 } else { r.ebch_w3_miscorrected += 1 }
				for d := c + 1; d < 64; d += 1 {
					if rejects(t, s3 ~ col[d]) { r.ebch_w4_rejected += 1 } else { r.ebch_w4_miscorrected += 1 }
				}
			}
		}
	}
}

// The affine map used as the lawful weight-1 lift on 16 points
@(private)
agl :: proc(x: int) -> int {
	return ((x >> 1) & 1) | (((x >> 2) & 1) << 1) | (((x >> 3) & 1) << 2) | (((x & 1) ~ ((x >> 1) & 1)) << 3)
}

@(private)
apply16 :: proc(cols: ^[16]u16, v: u16) -> (out: u16) {
	for j in 0..<16 { if ((v >> u32(j)) & 1) != 0 { out ~= cols[j] } }
	return out
}

@(private)
lift_gate :: proc(t: ^Tables, r: ^Report) {
	weight16 :: proc(t: ^Tables, v: u16) -> (w: int, best: u16) { // weight up to gauge, and the lightest form
		w = 99
		for g in t.rm.g1_all {
			n := int(bits.count_ones(v ~ g))
			if n < w { w = n; best = v ~ g }
		}
		return
	}
	in_g1 :: proc(t: ^Tables, v: u16) -> bool {
		for g in t.rm.g1_all { if g == v { return true } }
		return false
	}
	heavy: [8]u16
	n := 0
	base, lift: [16]u16
	for j in 0..<16 { base[j] = u16(1) << u32(agl(j)) }
	for g in t.rm.g1_all { if bits.count_ones(g) == 8 && n < 8 { heavy[n] = g; n += 1 } }
	r.rm_col_min = 99
	for j in 0..<16 {
		lift[j] = base[j] ~ heavy[j & 7]
		w := int(bits.count_ones(lift[j]))
		r.rm_col_min = min(r.rm_col_min, w)
		r.rm_col_max = max(r.rm_col_max, w)
		a, _ := weight16(t, lift[j])
		r.rm_alpha = max(r.rm_alpha, a)
	}
	for code in 0..<2048 { // every state: 5 gauge bits and 6 logical bits
		c: u16
		for b in 0..<5 { if ((code >> u32(b)) & 1) != 0 { c ~= paladin.RM16_G1[b] } }
		for b in 0..<6 { if ((code >> u32(5 + b)) & 1) != 0 { c ~= paladin.RM16_L1[b] } }
		want := apply16(&base, c)
		for q in 0..<16 {
			o := apply16(&lift, c ~ (u16(1) << u32(q)))
			fix := t.rm.syn_rec[paladin.rm16_syndrome(o)]
			r.rm_trials += 1
			if fix == 0xFFFF || !in_g1(t, o ~ fix ~ want) { r.rm_fails += 1 }
		}
	}

	rng := Rng{1}
	for _ in 0..<100 { // hide a weight-1 lift behind random gauge, then find it again
		hidden, found: [16]u16
		ok := true
		for j in 0..<16 {
			hidden[j] = base[j] ~ t.rm.g1_all[below(&rng, 32)]
			w, best := weight16(t, hidden[j])
			found[j] = best
			ok &&= w <= 1
		}
		for l in paladin.RM16_L1 { ok &&= in_g1(t, apply16(&hidden, l) ~ apply16(&found, l)) }
		if ok { r.lift_factored += 1 }
	}

	// Seeker lifts. The gauge has 8,192 elements, walked in Gray code order.
	weight64 :: proc(t: ^Tables, v: u64) -> int {
		cur, w := v, int(bits.count_ones(v))
		for i in 1..<u32(1) << paladin.BCH64_M {
			cur ~= t.bch.rref_rows[bits.count_trailing_zeros(i)]
			w = min(w, int(bits.count_ones(cur)))
		}
		return w
	}
	r.seeker_col_min = 99
	for q in 0..<64 {
		e := u64(1) << u32(q)
		up := paladin.bch64_apply_lift_i_plus_cyc_gauge(&t.bch, e)
		w := int(bits.count_ones(up))
		r.seeker_col_min = min(r.seeker_col_min, w)
		r.seeker_col_max = max(r.seeker_col_max, w)
		r.seeker_alpha = max(r.seeker_alpha, weight64(t, up))
		r.neg_alpha = max(r.neg_alpha, weight64(t, paladin.bch64_apply_lift_w3_neg(&t.bch, e)))
	}
	cur := W6
	for _ in 0..<20 {
		moved := paladin.bch64_apply_perm(&t.bch.perm_cyc, cur)
		for q in 0..<64 {
			o := paladin.bch64_apply_lift_i_plus_cyc_gauge(&t.bch, cur ~ (u64(1) << u32(q)))
			fixed, rc := paladin.bch64_repair_blind(&t.bch, o)
			r.seeker_trials += 1
			if rc.status == .REJECTED_OUT_OF_RADIUS || !paladin.bch64_in_gauge(&t.bch, fixed ~ cur ~ moved) { r.seeker_fails += 1 }
		}
		cur = moved
	}
	for q in 0..<64 {
		_, rc := paladin.bch64_repair_blind(&t.bch, paladin.bch64_apply_lift_w3_neg(&t.bch, W6 ~ (u64(1) << u32(q))))
		if rc.status == .REJECTED_OUT_OF_RADIUS { r.neg_rejected += 1 }
	}
}

// A weight-6 logical word: bits 0, 1, 3, 22, 57, 63
W6 :: u64(1) << 0 | u64(1) << 1 | u64(1) << 3 | u64(1) << 22 | u64(1) << 57 | u64(1) << 63

@(private)
bb72_gate :: proc(t: ^Tables, r: ^Report) {
	Outcome :: struct { first: paladin.Paladin_Status, one_pass_ok, one_pass_right, ok, right: bool }
	try :: proc(t: ^Tables, data: paladin.Bb72_Vec, truth, flips: u64, guard := true) -> (o: Outcome) {
		accepted :: proc(s: paladin.Paladin_Status) -> bool { return s == .REPAIRED_WITHIN_RADIUS || s == .CERTIFIED_CLEAN }
		e1, r1 := paladin.bb72_decode_2layer_guarded(&t.bb, truth ~ flips, guard)
		o.first = r1.status
		o.one_pass_ok = accepted(r1.status)
		o.one_pass_right = e1 == data
		e2, r2 := paladin.bb72_resolve_recheck(&t.bb, r1, truth)
		o.ok = accepted(r2.status)
		o.right = e2 == data
		return
	}
	check :: proc(i: int) -> u64 { return u64(1) << u32(i) }
	N, H :: paladin.BB72_N, paladin.BB72_HALF
	for q in 0..<N {
		dq: paladin.Bb72_Vec
		paladin.bb72_vec_set(&dq, q)
		sq := t.bb.col_syns[q]
		for c in 0..<H {
			o := try(t, dq, sq, check(c))
			if o.first == .REPAIRED_WITHIN_RADIUS && o.one_pass_right { r.bb72_1d1s_immediate += 1 }
			if o.first == .AMBIGUOUS_3CHECK_REQUIRED { r.bb72_1d1s_3check += 1 }
			if o.ok && o.right { r.bb72_1d1s_resolved += 1 }
			for c2 := c + 1; c2 < H; c2 += 1 {
				o2 := try(t, dq, sq, check(c) | check(c2))
				r.bb72_1d2s_trials += 1
				if o2.one_pass_ok && !o2.one_pass_right { r.bb72_1d2s_silent_one_pass += 1 }
				if o2.ok && !o2.right { r.bb72_1d2s_silent_after_reread += 1 }
			}
		}
		for q2 := q + 1; q2 < N; q2 += 1 {
			d2 := dq
			paladin.bb72_vec_set(&d2, q2)
			for c in 0..<H {
				o := try(t, d2, sq ~ t.bb.col_syns[q2], check(c))
				r.bb72_2d1s_trials += 1
				if o.ok && o.right { r.bb72_2d1s_resolved += 1 }
			}
		}
	}
	none: paladin.Bb72_Vec
	for a in 0..<H {
		for b := a + 1; b < H; b += 1 {
			u := try(t, none, 0, check(a) | check(b), false)
			if u.one_pass_ok { r.bb72_0d2s_unguarded_silent += 1 }
			g := try(t, none, 0, check(a) | check(b))
			if g.one_pass_ok { r.bb72_0d2s_guarded_silent += 1 }
			if g.first == .AMBIGUOUS_3CHECK_REQUIRED {
				r.bb72_0d2s_guarded_3check += 1
				if g.ok && g.right { r.bb72_0d2s_resolved += 1 }
			}
			for c := b + 1; c < H; c += 1 {
				o := try(t, none, 0, check(a) | check(b) | check(c))
				r.bb72_0d3s_trials += 1
				if o.one_pass_ok && !o.one_pass_right { r.bb72_0d3s_silent_one_pass += 1 }
				if o.ok && !o.right { r.bb72_0d3s_silent_after_reread += 1 }
			}
		}
	}
}

// 2^32 times the chance that a normal value with standard deviation 2.6, rounded, is at most -13, -12, ..., 12
GAUSS :: [26]u64{
	3278, 20896, 115540, 554783, 2315853, 8415819, 26670309,
	73867381, 179299705, 382795201, 722159014, 1211162353, 1819994954, 2474972341,
	3083804942, 3572808281, 3912172094, 4115667590, 4221099914, 4268296986, 4286551476,
	4292651442, 4294412512, 4294851755, 4294946399, 4294964017,
}

Noise :: enum { Gauss, Spike, Box }

noise :: proc "contextless" (rng: ^Rng, kind: Noise, gauss: ^[26]u64) -> (e: [8]i32) {
	for i in 0..<8 {
		switch kind {
		case .Gauss:
			u := next(rng) >> 32
			k: i32 = -13
			for cut in gauss { if cut <= u { k += 1 } }
			e[i] = k
		case .Spike:
			e[i] = i32(below(rng, 3)) - 1 if i > 0 else (9 if below(rng, 2) == 1 else -9)
		case .Box:
			e[i] = i32(below(rng, 13)) - 6
		}
	}
	return e
}

LATTICE_TRIALS :: 1000

@(private)
lattice_gate :: proc(r: ^Report) {
	stays :: proc(v: [8]i32) -> int {
		got, d := paladin.decode_e8_scaled(v, 3)
		return 1 if got == v && d == 0 else 0
	}
	for i in 0..<8 {
		for j := i + 1; j < 8; j += 1 {
			for k in 0..<4 {
				v: [8]i32
				v[i] = 16 if (k & 1) != 0 else -16
				v[j] = 16 if (k & 2) != 0 else -16
				r.e8_kissing += stays(v)
			}
		}
	}
	for m in 0..<u32(256) {
		if (bits.count_ones(m) & 1) != 0 { continue }
		v: [8]i32
		for i in 0..<8 { v[i] = -8 if ((m >> u32(i)) & 1) != 0 else 8 }
		r.e8_kissing += stays(v)
	}
	gauss := GAUSS
	r.lattice_trials = LATTICE_TRIALS
	for kind in Noise {
		rng := Rng{31 + u64(kind)}
		z_ok, e_ok := 0, 0
		for _ in 0..<LATTICE_TRIALS {
			z, e: [8]i32
			for _ in 0..<50 {
				n := noise(&rng, kind, &gauss)
				z, _ = paladin.decode_z8_pow2(z + n, 4)
				e, _ = paladin.decode_e8_scaled(e + n, 3)
			}
			if z == {} { z_ok += 1 }
			if e == {} { e_ok += 1 }
		}
		switch kind {
		case .Gauss: r.gauss_z8, r.gauss_e8 = z_ok, e_ok
		case .Spike: r.spike_z8, r.spike_e8 = z_ok, e_ok
		case .Box:   r.box_z8, r.box_e8 = z_ok, e_ok
		}
	}
	rng := Rng{34}
	for _ in 0..<100_000 {
		x: [8]i32
		for i in 0..<8 { x[i] = i32(below(&rng, 128)) - 64 }
		r.lattice_points += 1
		for mode in paladin.Lattice_Mode {
			out, rc := paladin.lattice_stabilize_8d(x, mode, 3)
			if rc.status == .REJECTED_OUT_OF_RADIUS {
				if out != x { r.lattice_rejected_changed += 1 }
			} else if mode == .E8_L2 {
				r.lattice_e8_certain += 1
				if rc.error_witness_u64 >= 128 { r.lattice_certain_past_radius += 1 }
			}
		}
	}
}

// The seven words the window reads: u_prev, u_cur, u_n1, u_n2, p_cur, p_n1, q_n2
@(private)
window :: proc "contextless" (rng: ^Rng) -> (w: [7]u64) {
	for i in 0..<4 { w[i] = next(rng) }
	w[4] = paladin.stream_parity_p(w[1], w[0])
	w[5] = paladin.stream_parity_p(w[2], w[1])
	w[6] = paladin.stream_parity_q(w[3], w[1])
	return w
}

@(private)
stream_gate :: proc(r: ^Report) {
	repair :: proc(w: [7]u64) -> (u64, paladin.Paladin_Receipt_64) {
		return paladin.stream_window_repair_u64(w[0], w[1], w[2], w[3], w[4], w[5], w[6])
	}
	rng := Rng{4}
	for _ in 0..<10_000 {
		w := window(&rng)
		burst := next(&rng) | 1
		d := w
		d[1] ~= burst
		got, rc := repair(d)
		r.stream_trials += 1
		if got == w[1] && rc.status == .REPAIRED_WITHIN_RADIUS { r.stream_data_repaired += 1 }
		p := w
		p[4 + below(&rng, 3)] ~= burst
		got, rc = repair(p)
		if got == w[1] && rc.status == .CERTIFIED_CLEAN && rc.flags == paladin.PALADIN_FLAG_SIDE_FAULT { r.stream_parity_safe += 1 }
		m := w
		m[1] ~= burst
		m[2] ~= next(&rng)
		m[3] ~= next(&rng)
		got, rc = repair(m)
		if rc.status != .REJECTED_OUT_OF_RADIUS && got != w[1] { r.stream_triple_silent += 1 }
	}
	w := window(&rng)
	for a in 0..<448 {
		d := w
		d[a >> 6] ~= u64(1) << u32(a & 63)
		got, rc := repair(d)
		r.stream_single_faults += 1
		if got == w[1] && rc.status != .REJECTED_OUT_OF_RADIUS { r.stream_single_exact += 1 }
		for b := a + 1; b < 448; b += 1 {
			d2 := d
			d2[b >> 6] ~= u64(1) << u32(b & 63)
			got, rc = repair(d2)
			r.stream_pair_faults += 1
			switch {
			case rc.status == .REJECTED_OUT_OF_RADIUS: r.stream_pair_refused += 1
			case got == w[1]:                          r.stream_pair_exact += 1
			case:                                      r.stream_pair_silent += 1
			}
		}
	}
}

@(private)
floquet_gate :: proc(r: ^Report) {
	P :: paladin.Pauli_6
	rounds := [3][3]P{
		{{3, 0}, {12, 0}, {48, 0}},
		{{6, 6}, {24, 24}, {33, 33}},
		{{0, 3}, {0, 12}, {0, 48}},
	}
	plaquettes := [3]P{{63, 0}, {63, 63}, {0, 63}}
	for a in rounds[0] { for b in rounds[1] { r.floquet_noncommuting += int(paladin.symplectic_inner_6(a, b)) } }
	for p in plaquettes { for rd in rounds { for c in rd { r.floquet_commute_fails += int(paladin.symplectic_inner_6(p, c)) } } }
	for q in 0..<6 {
		bit := u8(1) << u32(q)
		for e in ([3]P{{bit, 0}, {0, bit}, {bit, bit}}) {
			fired := 0
			for p in plaquettes { fired += int(paladin.symplectic_inner_6(e, p)) }
			if fired == 2 { r.floquet_paulis_detected += 1 }
		}
	}
}

@(private)
morph_gate :: proc(t: ^Tables, r: ^Report) {
	rng := Rng{5}
	for _ in 0..<100 {
		c := t.rm.g1_all[below(&rng, 32)]
		m := below(&rng, 64)
		for b in 0..<6 { if ((m >> u32(b)) & 1) != 0 { c ~= paladin.RM16_L1[b] } }
		want := paladin.morph_apply_p(&t.p, c)
		for q in 0..<16 {
			hurt := c ~ (u16(1) << u32(q))
			r.mig_trials += 1
			// Control: carry the damage across, then let the larger code try to repair it
			fixed, rc := paladin.bch64_repair_blind(&t.bch, paladin.morph_apply_p(&t.p, hurt))
			if rc.status != .REJECTED_OUT_OF_RADIUS && !paladin.bch64_in_gauge(&t.bch, fixed ~ want) { r.mig_unscrubbed_silent += 1 }
			got, ok := paladin.morph_migrate_16_to_64(&t.rm, &t.p, hurt, true)
			if ok.status == .REPAIRED_WITHIN_RADIUS && got == want { r.mig_scrubbed_exact += 1 }
			_, no := paladin.morph_migrate_16_to_64(&t.rm, &t.p, hurt, false)
			if no.status == .REFUSED_UNSCRUBBED_MIGRATION { r.mig_refused += 1 }
		}
	}

	r.morph_promoted_mask = int(paladin.morph_compute_hazard_mask(&t.rm))
	rng = Rng{6}
	for _ in 0..<1000 {
		truth := u64(below(&rng, 128)) // logical bits 0..6
		drift := t.rm.g1_all[below(&rng, 32)]
		c := drift ~ (u16(1) << u32(below(&rng, 16)))
		for b in 0..<6 { if ((truth >> u32(b)) & 1) != 0 { c ~= paladin.RM16_L1[b] } }
		if (truth >> 6) != 0 { c ~= paladin.RM16_G1[1] }
		read :: proc(t: ^Tables, s: u16) -> (v: u64) {
			for k in 0..<7 { v |= paladin.morph_read_bit(&t.rm, s, k) << u32(k) }
			return v
		}
		state, rc := paladin.morph_migrate_rm16_g1_to_g2(&t.rm, c, true)
		seen := read(t, state)
		r.morph_trials += 1
		if (seen >> 6) != (truth >> 6) { r.morph_naive_corrupt += 1 }
		if rc.status == .UNRESOLVED_GAUGE_PROMOTED && rc.promoted_logical_mask == 64 { r.morph_flagged += 1 }
		if (seen & 63) == (truth & 63) { r.morph_old6_intact += 1 }
		a, ra := paladin.morph_discharge_witness(&t.rm, state, rc, 64, truth)
		if ra.status == .REPAIRED_WITHIN_RADIUS && read(t, a) == truth { r.morph_witness_discharged += 1 }
		b, rb := paladin.morph_discharge_ledger(&t.rm, state, rc, drift)
		if rb.status == .REPAIRED_WITHIN_RADIUS && read(t, b) == truth { r.morph_ledger_discharged += 1 }
		_, n1 := paladin.morph_discharge_witness(&t.rm, state, rc, 63, truth)
		_, n2 := paladin.morph_discharge_ledger(&t.rm, state, rc, drift ~ paladin.RM16_L1[below(&rng, 6)])
		if n1.status == .UNRESOLVED_GAUGE_PROMOTED && n2.status == .UNRESOLVED_GAUGE_PROMOTED { r.morph_false_refused += 1 }
	}

	rng = Rng{7}
	for _ in 0..<200 {
		word := next(&rng)
		lane := u64(1) << u32(below(&rng, 38))
		r.tmr_trials += 1
		if paladin.tmr_vote_u64(word ~ lane, word ~ lane, word) != word { r.tmr_same_lane_fails += 1 }
		a := below(&rng, 64)
		b := (a + 1 + below(&rng, 63)) & 63
		got, _ := paladin.bch64_repair_blind(&t.bch, W6 ~ (u64(1) << u32(a)) ~ (u64(1) << u32(b)))
		if got == W6 { r.ebch_two_bit_exact += 1 }
	}
}

// Which charter gates hold. PA-G0's file checks and PA-G6 are done by build-paladin.ps1.
passed :: proc(r: Report) -> (g: [6]bool) {
	g[0] = r.receipt_bytes == 64 && r.receipt_bitflips_caught == 512
	g[1] = r.ebch_unique_syndromes == 2081 && r.ebch_w3_rejected == 41664 && r.ebch_w3_miscorrected == 0 &&
	       r.ebch_w4_rejected == 332976 && r.ebch_w4_miscorrected == 302400 &&
	       r.rm_alpha == 1 && r.rm_col_min == 7 && r.rm_col_max == 9 && r.rm_trials == 32768 && r.rm_fails == 0 &&
	       r.seeker_alpha == 2 && r.seeker_col_min == 24 && r.seeker_col_max == 38 && r.seeker_trials == 1280 && r.seeker_fails == 0 &&
	       r.neg_alpha == 3 && r.neg_rejected >= 60 && r.lift_factored == 100
	g[2] = r.bb72_1d1s_immediate == 2376 && r.bb72_1d1s_3check == 216 && r.bb72_1d1s_resolved == 2592 &&
	       r.bb72_2d1s_trials == 92016 && r.bb72_2d1s_resolved == 92016 &&
	       r.bb72_0d2s_unguarded_silent == 216 && r.bb72_0d2s_guarded_silent == 0 &&
	       r.bb72_0d2s_guarded_3check == 216 && r.bb72_0d2s_resolved == 216 &&
	       r.bb72_1d2s_silent_after_reread == 0 && r.bb72_0d3s_silent_after_reread == 72
	n := r.lattice_trials
	g[3] = r.e8_kissing == 240 && (r.gauss_e8 - r.gauss_z8) * 100 > 40 * n &&
	       r.spike_e8 == n && r.spike_z8 * 100 < 35 * n && r.box_z8 == n && r.box_e8 * 100 < 10 * n &&
	       r.lattice_certain_past_radius == 0 && r.lattice_rejected_changed == 0 && r.lattice_e8_certain > 0
	g[4] = r.stream_data_repaired == r.stream_trials && r.stream_parity_safe == r.stream_trials && r.stream_trials == 10_000 &&
	       r.stream_single_exact == r.stream_single_faults && r.stream_pair_silent == 0 && r.stream_triple_silent == 0 &&
	       r.floquet_noncommuting == 6 && r.floquet_commute_fails == 0 && r.floquet_paulis_detected == 18
	g[5] = r.mig_trials == 1600 && r.mig_unscrubbed_silent == 1100 && r.mig_scrubbed_exact == 1600 && r.mig_refused == 1600 &&
	       r.morph_promoted_mask == 64 && r.morph_trials == 1000 && r.morph_flagged == 1000 && r.morph_old6_intact == 1000 &&
	       r.morph_naive_corrupt > 400 && r.morph_naive_corrupt < 600 &&
	       r.morph_witness_discharged == 1000 && r.morph_ledger_discharged == 1000 && r.morph_false_refused == 1000 &&
	       r.tmr_same_lane_fails == 200 && r.ebch_two_bit_exact == 200
	return g
}
