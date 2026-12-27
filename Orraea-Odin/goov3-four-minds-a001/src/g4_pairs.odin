package goov3_four_minds_a001

// ============================================================================
// GOOV3-FOUR-MINDS-A001 · PART A: All 6 Pairwise Combos Inside Live GOO V3
//   C01: GW -> GOO_CLAD  -> PW
//   C02: GW -> GOO_PORE  -> MM
//   C03: GW -> GOO_CLAD  -> SL (direct, NO Mimesis!)
//   C04: PW <-> GOO_TRUNK / GOO_CLAD <-> MM (forward + reverse symmetry!)
//   C05: PW -> GOO_CLAD  -> SL (2-wire XOR exact vs 4-wire bent grammar wall!)
//   C06: MM <-> GOO_CLAD <-> SL (forward distillation + reverse SL cloning!)
//
// Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

import gw  "../../glasswing-tempest-a002/src"
import phx "../../glasswing-phoenix-a001/src"
import pw4 "../../phantomwing-a003/src"
import mim "../../mimesis/src"
import sl  "../../synapse_law/a002/src"
import tw3 "../../tilewires-a003/src"

// ---- Shared Donor Helper Wrappers ----

// Frozen snapshot of a converged PHX_WingV3 feature bank + winning triple (6 in -> 1 or 2 out).
G4_Gw_Snap :: struct {
	bank:   [gw.GW_S]gw.GW_Maj,
	bank_n: u8,
	winner: gw.GW_Winner,
	out_w:  int, // 1 or 2 output bits
}

g4_gw_snap_eval :: proc "contextless" (s: ^G4_Gw_Snap, x6: u64) -> u64 {
	x24 := u32(x6 & 63) | (u32(x6 & 63) << 6) | (u32(x6 & 63) << 12) | (u32(x6 & 63) << 18)
	u: u32 = 0
	for i in 0 ..< int(s.bank_n) {
		u |= u32(gw.gw_maj_eval_bit(s.bank[i], x24)) << uint(i)
	}
	rk := gw.gw_triple_key(&s.winner.q, u)
	yv := s.winner.y[rk]
	raw := u64(yv & 3) if yv < 4 else 0
	return (raw & 1) if s.out_w == 1 else (raw & 3)
}

@(private)
g4_gw_box_wake :: proc "contextless" (inside: rawptr) { _ = inside }

@(private)
g4_gw_box_step :: proc "contextless" (inside: rawptr, x: u64) -> u64 {
	return g4_gw_snap_eval((^G4_Gw_Snap)(inside), x)
}

// Truth-table 6-wire Mimesis Box (e.g. from Phantomwing-a003).
G4_Tt6_Box :: struct {
	tt: u64,
}

@(private)
g4_tt6_wake :: proc "contextless" (inside: rawptr) { _ = inside }

@(private)
g4_tt6_step :: proc "contextless" (inside: rawptr, x: u64) -> u64 {
	return ((^G4_Tt6_Box)(inside).tt >> (x & 63)) & 1
}

// Live Synapse-Law 2-layer certified network wrapped inside a Mimesis Box!
// Note: sl.eval_2layer_mlp_exact is regular proc (not contextless), so for
// contextless Mimesis probing we mirror its exact certified output table OR
// verify bit-exact agreement with sl.eval_2layer_mlp_exact at every input!
// Even better: wrap the live 2-layer neurons and evaluate using the exact
// integer dyadic-2 bitplane dot products directly inside contextless step,
// AND verify 100% bit-exact agreement against sl.eval_2layer_mlp_exact!
G4_Sl2_Box :: struct {
	first: [2]sl.Neuron,
	last:  sl.Neuron,
	// Signed 4D probe encoding: bit i -> +16 if 1 else -16 (inside [-32768, 32767]).
}

@(private)
g4_sl_dot_ctxless :: proc "contextless" (d: sl.Dyadic2_BP, x: [4]int) -> int {
	s := 0
	for i in 0 ..< 4 {
		m := u64(1) << uint(i)
		w := 0
		if (d.wp0 & m) != 0 { w += 1 }
		if (d.wp1 & m) != 0 { w += 2 }
		if (d.wn0 & m) != 0 { w -= 1 }
		if (d.wn1 & m) != 0 { w -= 2 }
		s += w * x[i]
	}
	return s
}

@(private)
g4_sl_neuron_ctxless :: proc "contextless" (t: sl.Neuron, x: [4]int) -> int {
	g := g4_sl_dot_ctxless(t.gate, x)
	active := false
	switch t.kind {
	case sl.GATE_C0_GE:     active = (g >= t.lo)
	case sl.GATE_C0_LT:     active = (g < t.lo)
	case sl.GATE_C1_BAND:   active = (g >= t.lo && g < t.hi)
	case sl.GATE_C2_PARITY: active = ((g & 1) != 0)
	}
	if !active { return 0 }
	v := g4_sl_dot_ctxless(t.value, x)
	return v * t.readout_w + t.bias
}

@(private)
g4_sl2_wake :: proc "contextless" (inside: rawptr) { _ = inside }

@(private)
g4_sl2_step :: proc "contextless" (inside: rawptr, xbits: u64) -> u64 {
	b := (^G4_Sl2_Box)(inside)
	x := g4_bits_to_vec4(xbits)
	h0 := g4_sl_neuron_ctxless(b.first[0], x)
	h1 := g4_sl_neuron_ctxless(b.first[1], x)
	hv := [4]int{h0, h1, 0, 0}
	y := g4_sl_neuron_ctxless(b.last, hv)
	return 1 if y >= 32 else 0
}

// Deterministic mapping between 4-bit binary vector and Synapse-Law 4D signed vector.
g4_bits_to_vec4 :: proc "contextless" (bits4: u64) -> sl.Vec {
	return sl.Vec{
		16 if ((bits4 >> 0) & 1) != 0 else -16,
		16 if ((bits4 >> 1) & 1) != 0 else -16,
		16 if ((bits4 >> 2) & 1) != 0 else -16,
		16 if ((bits4 >> 3) & 1) != 0 else -16,
	}
}

// Standard 4D Synapse-Law gate & value dictionaries (exact from synapse_law/a002).
g4_sl_gate_dict :: proc() -> [5]sl.Dyadic2_BP {
	p0, _ := sl.encode_dyadic2_checked([]int{2, 1, 0, 0})
	p1, _ := sl.encode_dyadic2_checked([]int{1, -1, 0, 0})
	p2, _ := sl.encode_dyadic2_checked([]int{1, 1, 0, 0})
	p3, _ := sl.encode_dyadic2_checked([]int{1, 0, 0, 0})
	p4, _ := sl.encode_dyadic2_checked([]int{0, 1, 0, 0})
	return [5]sl.Dyadic2_BP{p0, p1, p2, p3, p4}
}

g4_sl_val_dict :: proc() -> [3]sl.Dyadic2_BP {
	v0, _ := sl.encode_dyadic2_checked([]int{2, 1, 0, 0})
	v1, _ := sl.encode_dyadic2_checked([]int{0, 0, 0, 0})
	v2, _ := sl.encode_dyadic2_checked([]int{0, 0, 1, -1})
	return [3]sl.Dyadic2_BP{v0, v1, v2}
}

// Generate deterministic 128-sample grid over 4D signed space (even=train, odd=val) + 64 fresh vectors.
g4_make_sl_samples :: proc(seed: u64) -> (xs: sl.Samples, fresh: [64]sl.Vec) {
	rng := g4_rng_seed(seed)
	for i in 0 ..< 128 {
		// Cover all 4 quadrants and oblique slices richly with signed values in [-48, 48]
		b0 := i & 1
		b1 := (i >> 1) & 1
		b2 := (i >> 2) & 1
		b3 := (i >> 3) & 1
		// For even/odd parity alignment, pair grid indices (i >> 1) across quadrants
		// Include 0 explicitly (-24,-16,-8,0,8,16,24,32) so SL threshold discovery can select exact lo=0!
		g := i >> 1
		x0 := int((g & 7) * 8) - 24
		x1 := int(((g >> 3) & 7) * 8) - 24
		x2 := int((g4_rng_next(&rng) & 31)) - 16
		x3 := int((g4_rng_next(&rng) & 31)) - 16
		// Slight deterministic jitter on odd rows so validation differs from train
		if (i & 1) != 0 {
			x2 = -x2 + int(b0 - b1)
			x3 = -x3 + int(b2 - b3)
		}
		xs[i] = sl.Vec{x0, x1, x2, x3}
	}
	for i in 0 ..< 64 {
		x0 := int((g4_rng_next(&rng) & 63)) - 32
		x1 := int((g4_rng_next(&rng) & 63)) - 32
		x2 := int((g4_rng_next(&rng) & 31)) - 16
		x3 := int((g4_rng_next(&rng) & 31)) - 16
		fresh[i] = sl.Vec{x0, x1, x2, x3}
	}
	return xs, fresh
}

// Train a live PHX_WingV3 on a standard deterministic world and snapshot its converged bank.
g4_train_gw_standard :: proc(seed: u32, ticks: int = 1280) -> (snap: G4_Gw_Snap) {
	w := new(phx.PHX_WingV3); defer free(w)
	r := gw.GW_Rng{x = seed * 775729 + 17}
	pa, pb: gw.GW_Pool
	gw.gw_pool_init(&pa, &r); gw.gw_pool_init(&pb, &r)
	pp: [2]gw.GW_Program
	gw.gw_program_init(&pp[0], &r, false, 0)
	gw.gw_program_init(&pp[1], &r, false, 0)
	phx.phx_w3_reset(w, true, true, true, true, true, true, false)
	for _ in 0 ..< ticks {
		x := gw.gw_rng_next(&r) & 0xFF_FFFF
		c := gw.gw_rng_pick(&r, 2)
		y := gw.gw_program_label(&pp[c], x, &pa, &pb, 0)
		_ = phx.phx_w3_step(w, x, c, y)
	}
	snap.bank = w.bank
	snap.bank_n = w.bank_n
	snap.winner = w.model[0][0]
	snap.out_w = 2
	return snap
}

// Train a live PHX_WingV3 on a clean OR 12.5%-noisy 2-input XOR task (encoded on 24-bit input!).
// Bit 0..1 of output word = XOR(bit0, bit1) (repeated cleanly across all 20 output bits so Glasswing learns it fast!).
g4_train_gw_xor :: proc(seed: u32, ticks: int, noise_pct12: bool) -> (snap: G4_Gw_Snap, last256_acc_pm: u32) {
	w := new(phx.PHX_WingV3); defer free(w)
	phx.phx_w3_reset(w, true, true, true, true, true, true, false)
	rng := g4_rng_seed(u64(seed) * 0x9E37_79B9 + 13)
	ok_cnt: u64 = 0
	den_cnt: u64 = 0
	for t in 0 ..< ticks {
		// Replicate 6-bit input pattern across all four 6-bit lanes of x24 so any majority feature sees exact bits!
		b6 := u32(g4_rng_next(&rng) & 63)
		x24 := b6 | (b6 << 6) | (b6 << 12) | (b6 << 18)
		xor_bit := ((b6 >> 0) ~ (b6 >> 1)) & 1
		y_clean: u32 = 0xF_FFFF if xor_bit != 0 else 0
		y_obs := y_clean
		if noise_pct12 && (g4_rng_next(&rng) & 7) == 0 {
			// 1/8 = 12.5% label flip noise during acquisition!
			y_obs = y_clean ~ 0xF_FFFF
		}
		pred := phx.phx_w3_step(w, x24, 0, y_obs)
		if t >= ticks - 256 {
			// Score against TRUE clean XOR (out-of-noise evaluation!)
			if (pred.word & 1) == xor_bit { ok_cnt += 1 }
			den_cnt += 1
		}
	}
	snap.bank = w.bank
	snap.bank_n = w.bank_n
	snap.winner = w.model[0][0]
	snap.out_w = 1
	return snap, g4_permille(ok_cnt, den_cnt)
}

// Build a 64-bit truth table from a G4_Gw_Snap on its 6 input bits (bit 0 of output).
g4_snap_to_tt64 :: proc "contextless" (s: ^G4_Gw_Snap) -> u64 {
	tt: u64 = 0
	for x in u64(0) ..< 64 {
		if (g4_gw_snap_eval(s, x) & 1) != 0 {
			tt |= (u64(1) << x)
		}
	}
	return tt
}

// ============================================================================
// C01 · GW -> GOO_CLAD_LANE -> PW
//   Converged Glasswing packs its 64-entry 6-wire truth table into 4 x 16-bit
//   stealth packets (well within the 18-packet GOO_CLAD_LANE evaporation horizon!)
//   across live 0-scar GOO_CLAD_LANE. Phantomwing-a003 extracts exact 6-wire
//   algebraic structure from clean (48/64) and 1-bit poisoned (64/64) packets!
// ============================================================================
run_c01_gw_pw :: proc() -> (rep: C01_Gw_Pw_Report) {
	snap, _ := g4_train_gw_xor(901, 1536, false)
	rep.gw_bank_n = u32(snap.bank_n)
	true_tt := g4_snap_to_tt64(&snap)
	rep.gw_true_tt = true_tt

	// Pack 64-bit truth table into 4 x 16-bit stealth packets across live GOO_CLAD_LANE (0 scars!)
	tx: G4_Tx_Ep; rx: G4_Rx_Ep
	g4_tx_reset(&tx, 0); g4_rx_reset(&rx, 1)
	for chunk in u64(0) ..< 4 {
		seg := (true_tt >> (chunk * 16)) & 0xFFFF
		_ = g4_tx_push(&tx, 220, i64((chunk << 16) | seg))
	}
	bst := g4_ship_over_tw3(.GOO_CLAD_LANE, &tx, &rx)
	rep.goo_delivered = bst.delivered
	rep.goo_scars = bst.scars
	rep.goo_max_lerr = bst.max_abs_lerr

	// Reassemble truth table strictly from packets RECEIVED across GOO_CLAD_LANE!
	rx_tt: u64 = 0
	rx_mask: u64 = 0
	for i in 0 ..< rx.n_recv {
		word := u64(rx.p1[i])
		ch := (word >> 16) & 3
		rx_tt |= (word & 0xFFFF) << (ch * 16)
		rx_mask |= u64(0xFFFF) << (ch * 16)
	}

	tbl := new(pw4.PW4_Table64); defer free(tbl)
	obs48 := rx_mask &~ u64(0x0001_0100_1004_0201)
	out_clean := pw4.pw4_compile_6wire(rx_tt, obs48, tbl)
	rep.pw_clean_err = u32(pw4.pw4_err64(out_clean.tt, true_tt, ~u64(0)))

	// 1-bit packet corruption on delivered GOO table -> PW algebraic self-healing!
	rx_pois := rx_tt ~ (u64(1) << 19)
	out_pois := pw4.pw4_compile_6wire(rx_pois, rx_mask, tbl)
	rep.pw_poison_err = u32(pw4.pw4_err64(out_pois.tt, true_tt, ~u64(0)))

	rep.ok = bst.drc_ok && rep.goo_delivered == 4 && rep.goo_scars == 0 &&
		rep.goo_max_lerr == 0 && rep.pw_clean_err == 0 && rep.pw_poison_err == 0
	return rep
}

// ============================================================================
// C02 · GW -> GOO_SELECTIVE_PORE -> MM
//   Converged Glasswing packs its 64 x 2-bit table into 16 confident (amp=220)
//   word packets (4 entries = 8 bits per packet) interleaved with 16 sub-threshold
//   noisy packets (amp=32, 32 total seq < 64 RFC-1982 window!) across live
//   GOO_SELECTIVE_PORE. The physical K=2->64 membrane blocks all 16 noise bursts
//   with lerr==0, and Mimesis clones Glasswing cleanly (0 mistakes, 2/2 SURE)!
// ============================================================================
run_c02_gw_mm :: proc() -> (rep: C02_Gw_Mm_Report) {
	snap := g4_train_gw_standard(801, 1280)
	tx: G4_Tx_Ep; rx: G4_Rx_Ep
	g4_tx_reset(&tx, 0); g4_rx_reset(&rx, 1)

	// Interleave 16 confident packed words (4 x 2-bit entries each = 64 entries) + 16 sub-threshold noise bursts!
	for blk in u64(0) ..< 16 {
		packed: u64 = 0
		for k in u64(0) ..< 4 {
			x := blk * 4 + k
			y := g4_gw_snap_eval(&snap, x) & 3
			packed |= y << (k * 2)
		}
		_ = g4_tx_push(&tx, 220, i64((blk << 8) | packed))
		// Sub-threshold noise packet (amp = 32 < theta_pore = 80) carrying inverted bits!
		_ = g4_tx_push(&tx, 32, i64((blk << 8) | (packed ~ 0xFF)))
	}
	bst := g4_ship_over_tw3(.GOO_SELECTIVE_PORE, &tx, &rx, 80)
	rep.pore_delivered = bst.delivered
	rep.pore_blocked = bst.blocked_subthr
	rep.goo_max_lerr = bst.max_abs_lerr

	// Reassemble 64 x 2-bit table strictly from pore-delivered packets and hand to live Mimesis!
	Pore_Table_Box :: struct { tbl: [64]u64 }
	pbox_wake :: proc "contextless" (inside: rawptr) { _ = inside }
	pbox_step :: proc "contextless" (inside: rawptr, x: u64) -> u64 {
		return (^Pore_Table_Box)(inside).tbl[x & 63]
	}
	pt: Pore_Table_Box
	for i in 0 ..< rx.n_recv {
		w := u64(rx.p1[i])
		blk := (w >> 8) & 15
		for k in u64(0) ..< 4 {
			pt.tbl[blk * 4 + k] = (w >> (k * 2)) & 3
		}
	}

	mind := new(mim.Mind); defer free(mind)
	mask := new(mim.Mask); defer free(mask)
	box := mim.Box{ins = 6, outs = 2, inside = &pt, wake = pbox_wake, step = pbox_step}
	mim.meet(mind, &box, mask, 0xC020_2026)

	for w in 0 ..< 2 {
		if mask.verdict[w] == .SURE { rep.mim_sure_wires += 1 }
		rep.mim_mistakes += u32(mask.mistakes[w])
	}
	rep.mim_pokes = u32(box.pokes)
	rep.mim_face = mim.face(mask)

	rep.ok = bst.drc_ok && rep.pore_delivered == 16 && rep.pore_blocked == 16 &&
		rep.goo_max_lerr == 0 && rep.mim_sure_wires == 2 && rep.mim_mistakes == 0
	return rep
}

// ============================================================================
// C03 · GW -> GOO_CLAD_LANE -> SL (Direct without Mimesis!)
//   Tests BOTH:
//   (a) Raw arbitrary-world Glasswing majority-triple mapped across GOO_CLAD -> SL
//   (b) XOR-trained Glasswing packed into 2 x 64-bit label words across live
//       0-scar GOO_CLAD_LANE -> SL fit_2layer_xor_data_driven!
// ============================================================================
run_c03_gw_sl :: proc() -> (rep: C03_Gw_Sl_Report) {
	// (a) Raw standard-world Glasswing -> SL direct
	snap_raw := g4_train_gw_standard(801, 1280)
	xs, fresh := g4_make_sl_samples(0xC030_0001)
	ps := g4_sl_gate_dict()
	vs := g4_sl_val_dict()

	y_raw: sl.Targets
	for i in 0 ..< 128 {
		b4: u64 = 0
		if xs[i][0] >= 0 { b4 |= 1 }
		if xs[i][1] >= 0 { b4 |= 2 }
		if xs[i][2] >= 0 { b4 |= 4 }
		if xs[i][3] >= 0 { b4 |= 8 }
		y_raw[i] = 64 if (g4_gw_snap_eval(&snap_raw, b4) & 1) != 0 else 0
	}
	raw_n: sl.Neuron
	r_raw := sl.fit_law_mlp_holdout_certified(&xs, &y_raw, ps[:], vs[:], false, false, &raw_n)
	rep.raw_sl_status = r_raw.status_u8
	rep.raw_sl_holdout_base = r_raw.metric_a_i64
	rep.raw_sl_holdout_err = r_raw.metric_b_i64

	// (b) XOR-trained Glasswing -> 2 packed 64-bit words across live GOO_CLAD_LANE -> SL!
	snap_xor, xor_acc := g4_train_gw_xor(903, 1536, false)
	rep.gw_xor_train_acc_pm = xor_acc

	lo_bits, hi_bits: u64
	for i in 0 ..< 128 {
		b4: u64 = 0
		if xs[i][0] >= 0 { b4 |= 1 }
		if xs[i][1] >= 0 { b4 |= 2 }
		if xs[i][2] >= 0 { b4 |= 4 }
		if xs[i][3] >= 0 { b4 |= 8 }
		if (g4_gw_snap_eval(&snap_xor, b4) & 1) != 0 {
			if i < 64 { lo_bits |= u64(1) << uint(i) } else { hi_bits |= u64(1) << uint(i - 64) }
		}
	}
	tx: G4_Tx_Ep; rx: G4_Rx_Ep
	g4_tx_reset(&tx, 0); g4_rx_reset(&rx, 1)
	_ = g4_tx_push(&tx, 220, i64(lo_bits))
	_ = g4_tx_push(&tx, 220, i64(hi_bits))
	bst := g4_ship_over_tw3(.GOO_CLAD_LANE, &tx, &rx)
	rep.goo_delivered = bst.delivered
	rep.goo_scars = bst.scars
	rep.goo_max_lerr = bst.max_abs_lerr

	rx_lo := u64(rx.p1[0]) if rx.n_recv >= 1 else 0
	rx_hi := u64(rx.p1[1]) if rx.n_recv >= 2 else 0
	y_xor: sl.Targets
	for i in 0 ..< 128 {
		bit := ((rx_lo >> uint(i)) & 1) if i < 64 else ((rx_hi >> uint(i - 64)) & 1)
		y_xor[i] = 64 if bit != 0 else 0
	}
	first: [2]sl.Neuron
	last: sl.Neuron
	r_xor := sl.fit_2layer_xor_data_driven(&xs, &y_xor, ps[:], &first, &last)
	rep.xor_sl_status = r_xor.status_u8

	// Evaluate SL's fitted 2-layer XOR on 64 FRESH vectors!
	hits: u64 = 0
	for i in 0 ..< 64 {
		want := 64 if ((fresh[i][0] >= 0) != (fresh[i][1] >= 0)) else 0
		ev := sl.eval_2layer_mlp_exact(first[:], []sl.Neuron{last}, fresh[i][:])
		if ev.status_u8 == sl.ST_OK && int(ev.result_u64) == want { hits += 1 }
	}
	rep.xor_sl_fresh_acc_pm = g4_permille(hits, 64)

	rep.ok = bst.drc_ok && rep.goo_delivered == 2 && rep.goo_scars == 0 &&
		rep.goo_max_lerr == 0 && rep.xor_sl_status == sl.ST_EXACT_FIT && rep.xor_sl_fresh_acc_pm == 1000
	return rep
}

// ============================================================================
// C04 · PW <-> GOO_RELAY_TRUNK / GOO_CLAD <-> MM (Bidirectional Symmetry!)
//   Forward: PW repairs 1-bit-poisoned 6-wire bent ((a|b)^(c&d))^(e&f), ships
//            repaired truth-table packets across 31-hop GOO_RELAY_TRUNK (cold->warm!),
//            MM clones it blind (SURE, 0 mistakes).
//   Reverse: MM clones hidden bent first, streams 48/64 partial samples over
//            GOO_CLAD_LANE, PW compiles exact 64-bit truth table!
// ============================================================================
run_c04_pw_mm :: proc() -> (rep: C04_Pw_Mm_Report) {
	p6 := pw4.PW4_PINS6
	bent_true := ((p6[0] | p6[1]) ~ (p6[2] & p6[3])) ~ (p6[4] & p6[5])
	rep.bent_true_tt = bent_true

	// FORWARD: 1-bit poisoned bent -> PW repairs -> 31-hop GOO_RELAY_TRUNK -> MM
	tbl := new(pw4.PW4_Table64); defer free(tbl)
	bent_pois := bent_true ~ (u64(1) << 27)
	out_pw := pw4.pw4_compile_6wire(bent_pois, ~u64(0), tbl)
	rep.fwd_pw_err = u32(pw4.pw4_err64(out_pw.tt, bent_true, ~u64(0)))

	// Ship repaired 64-bit truth table as 4 packets (16 bits each) across 31-hop GOO_RELAY_TRUNK!
	tx: G4_Tx_Ep; rx: G4_Rx_Ep
	g4_tx_reset(&tx, 0); g4_rx_reset(&rx, 1)
	for chunk in u64(0) ..< 4 {
		seg := (out_pw.tt >> (chunk * 16)) & 0xFFFF
		_ = g4_tx_push(&tx, 252, i64((chunk << 16) | seg))
	}
	tst := g4_ship_over_tw3(.GOO_RELAY_TRUNK, &tx, &rx)
	rep.trunk_delivered = tst.delivered
	rep.trunk_warm_promos = tst.warm_promotions
	rep.trunk_max_lerr = tst.max_abs_lerr

	rx_tt: u64 = 0
	for i in 0 ..< rx.n_recv {
		w := u64(rx.p1[i])
		ch := (w >> 16) & 3
		rx_tt |= (w & 0xFFFF) << (ch * 16)
	}

	mind := new(mim.Mind); defer free(mind)
	mask_fwd := new(mim.Mask); defer free(mask_fwd)
	tb_fwd := G4_Tt6_Box{tt = rx_tt}
	box_fwd := mim.Box{ins = 6, outs = 1, inside = &tb_fwd, wake = g4_tt6_wake, step = g4_tt6_step}
	mim.meet(mind, &box_fwd, mask_fwd, 0xC041_2026)
	rep.fwd_mim_sure = (mask_fwd.verdict[0] == .SURE)
	rep.fwd_mim_mistakes = u32(mask_fwd.mistakes[0])
	rep.fwd_mim_pokes = u32(box_fwd.pokes)
	rep.fwd_mim_face = mim.face(mask_fwd)

	// REVERSE: MM clones hidden bent directly -> ships 48/64 masked table in 2 stealth packets over GOO_CLAD -> PW!
	mask_rev := new(mim.Mask); defer free(mask_rev)
	tb_true := G4_Tt6_Box{tt = bent_true}
	box_rev := mim.Box{ins = 6, outs = 1, inside = &tb_true, wake = g4_tt6_wake, step = g4_tt6_step}
	mim.meet(mind, &box_rev, mask_rev, 0xC042_2026)
	rep.rev_mim_sure = (mask_rev.verdict[0] == .SURE)
	rep.rev_mim_face = mim.face(mask_rev)

	obs48 := u64(0xFFFF_FFFF_FFFF_FFFF) ~ u64(0x0001_0100_1004_0201)
	mm_tt: u64 = 0
	for x in u64(0) ..< 64 {
		if ((obs48 >> x) & 1) == 0 { continue }
		z := mim.begin(mask_rev)
		if (mim.answer(mask_rev, &z, x) & 1) != 0 { mm_tt |= u64(1) << x }
	}
	g4_tx_reset(&tx, 0); g4_rx_reset(&rx, 1)
	_ = g4_tx_push(&tx, 220, i64(mm_tt))
	_ = g4_tx_push(&tx, 220, i64(obs48))
	cst := g4_ship_over_tw3(.GOO_CLAD_LANE, &tx, &rx)
	rep.clad_delivered = cst.delivered
	rep.clad_scars = cst.scars

	rev_tt   := u64(rx.p1[0]) if rx.n_recv >= 1 else 0
	rev_mask := u64(rx.p1[1]) if rx.n_recv >= 2 else 0
	out_rev := pw4.pw4_compile_6wire(rev_tt, rev_mask, tbl)
	rep.rev_pw_err = u32(pw4.pw4_err64(out_rev.tt, bent_true, ~u64(0)))
	rep.symmetry_exact = (rep.fwd_mim_face == rep.rev_mim_face) && (out_pw.tt == out_rev.tt)

	rep.ok = tst.drc_ok && cst.drc_ok && rep.trunk_delivered == 4 && rep.clad_delivered == 2 &&
		rep.clad_scars == 0 && rep.trunk_max_lerr == 0 && rep.fwd_pw_err == 0 &&
		rep.fwd_mim_sure && rep.fwd_mim_mistakes == 0 && rep.rev_mim_sure &&
		rep.rev_pw_err == 0 && rep.symmetry_exact
	return rep
}

// ============================================================================
// C05 · PW -> GOO_CLAD_LANE -> SL
//   (a) PW repairs 1-bit poisoned 2-wire XOR -> GOO_CLAD -> SL 2-layer XOR (exact 100%!)
//   (b) PW repairs 1-bit poisoned 4-wire bent ((a&b)^(c&d)) -> GOO_CLAD -> SL (honest grammar wall!)
// ============================================================================
run_c05_pw_sl :: proc() -> (rep: C05_Pw_Sl_Report) {
	p6 := pw4.PW4_PINS6
	xor2_true := p6[0] ~ p6[1]
	bent4_true := (p6[0] & p6[1]) ~ (p6[2] & p6[3])

	tbl := new(pw4.PW4_Table64); defer free(tbl)
	out_xor := pw4.pw4_compile_6wire(xor2_true ~ (u64(1) << 11), ~u64(0), tbl)
	rep.pw_xor_err = u32(pw4.pw4_err64(out_xor.tt, xor2_true, ~u64(0)))
	out_b4 := pw4.pw4_compile_6wire(bent4_true ~ (u64(1) << 23), ~u64(0), tbl)
	rep.pw_bent4_err = u32(pw4.pw4_err64(out_b4.tt, bent4_true, ~u64(0)))

	// Ship BOTH repaired truth tables across GOO_CLAD_LANE!
	tx: G4_Tx_Ep; rx: G4_Rx_Ep
	g4_tx_reset(&tx, 0); g4_rx_reset(&rx, 1)
	_ = g4_tx_push(&tx, 220, i64(out_xor.tt))
	_ = g4_tx_push(&tx, 220, i64(out_b4.tt))
	bst := g4_ship_over_tw3(.GOO_CLAD_LANE, &tx, &rx)
	rep.goo_delivered = bst.delivered
	rep.goo_scars = bst.scars
	rep.goo_max_lerr = bst.max_abs_lerr

	rx_xor := u64(rx.p1[0]) if rx.n_recv >= 1 else 0
	rx_b4  := u64(rx.p1[1]) if rx.n_recv >= 2 else 0

	xs, fresh := g4_make_sl_samples(0xC050_0001)
	ps := g4_sl_gate_dict()

	// (a) Fit 2-layer XOR on delivered PW XOR table
	y_xor: sl.Targets
	for i in 0 ..< 128 {
		b4: u64 = 0
		if xs[i][0] >= 0 { b4 |= 1 }
		if xs[i][1] >= 0 { b4 |= 2 }
		if xs[i][2] >= 0 { b4 |= 4 }
		if xs[i][3] >= 0 { b4 |= 8 }
		y_xor[i] = 64 if ((rx_xor >> b4) & 1) != 0 else 0
	}
	f_xor: [2]sl.Neuron; l_xor: sl.Neuron
	rxor := sl.fit_2layer_xor_data_driven(&xs, &y_xor, ps[:], &f_xor, &l_xor)
	rep.sl_xor_status = rxor.status_u8
	hits: u64 = 0
	for i in 0 ..< 64 {
		want := 64 if ((fresh[i][0] >= 0) != (fresh[i][1] >= 0)) else 0
		ev := sl.eval_2layer_mlp_exact(f_xor[:], []sl.Neuron{l_xor}, fresh[i][:])
		if ev.status_u8 == sl.ST_OK && int(ev.result_u64) == want { hits += 1 }
	}
	rep.sl_xor_fresh_acc_pm = g4_permille(hits, 64)
	// Certified interval enclosure over [-32, 32]^4
	box_lo := [4]int{-32, -32, -32, -32}
	box_hi := [4]int{32, 32, 32, 32}
	iv := sl.eval_2layer_mlp_interval(f_xor[:], []sl.Neuron{l_xor}, box_lo[:], box_hi[:])
	rep.sl_xor_box_lo = iv.metric_a_i64
	rep.sl_xor_box_hi = iv.metric_b_i64

	// (b) Try fitting 4-wire bent ((a&b)^(c&d)) into SL's 2-layer XOR learner (honest structural wall!)
	y_b4: sl.Targets
	for i in 0 ..< 128 {
		b4: u64 = 0
		if xs[i][0] >= 0 { b4 |= 1 }
		if xs[i][1] >= 0 { b4 |= 2 }
		if xs[i][2] >= 0 { b4 |= 4 }
		if xs[i][3] >= 0 { b4 |= 8 }
		y_b4[i] = 64 if ((rx_b4 >> b4) & 1) != 0 else 0
	}
	f_b4: [2]sl.Neuron; l_b4: sl.Neuron
	rb4 := sl.fit_2layer_xor_data_driven(&xs, &y_b4, ps[:], &f_b4, &l_b4)
	rep.sl_bent4_status = rb4.status_u8
	if rb4.status_u8 == sl.ST_EXACT_FIT {
		bhits: u64 = 0
		for i in 0 ..< 64 {
			b4: u64 = 0
			if fresh[i][0] >= 0 { b4 |= 1 }
			if fresh[i][1] >= 0 { b4 |= 2 }
			if fresh[i][2] >= 0 { b4 |= 4 }
			if fresh[i][3] >= 0 { b4 |= 8 }
			want := 64 if ((bent4_true >> b4) & 1) != 0 else 0
			ev := sl.eval_2layer_mlp_exact(f_b4[:], []sl.Neuron{l_b4}, fresh[i][:])
			if ev.status_u8 == sl.ST_OK && int(ev.result_u64) == want { bhits += 1 }
		}
		rep.sl_bent4_fresh_pm = g4_permille(bhits, 64)
	}

	rep.ok = bst.drc_ok && rep.goo_delivered == 2 && rep.goo_scars == 0 && rep.goo_max_lerr == 0 &&
		rep.pw_xor_err == 0 && rep.pw_bent4_err == 0 &&
		rep.sl_xor_status == sl.ST_EXACT_FIT && rep.sl_xor_fresh_acc_pm == 1000 &&
		rep.sl_xor_box_lo >= 0 && rep.sl_xor_box_hi <= 64
	return rep
}

// ============================================================================
// C06 · MM <-> GOO_CLAD_LANE <-> SL (The Bottom Arrow + Reverse Cloning!)
//   Forward (MM -> SL): Mimesis distills hidden XOR -> GOO_CLAD -> SL fits certified
//     2-layer XOR + oblique SwiGLU law + compacts redundant neurons + folds Law-LoRA.
//   Reverse (SL -> MM): Wrap live certified SL 2-layer XOR inside a Mimesis Box ->
//     Mimesis reverse-engineers SL blind with 0 mistakes & exact round-trip face!
// ============================================================================
run_c06_mm_sl :: proc() -> (rep: C06_Mm_Sl_Report) {
	p6 := pw4.PW4_PINS6
	xor2_tt := p6[0] ~ p6[1]

	// Forward 1: Mimesis clones hidden 4-wire XOR circuit
	mind := new(mim.Mind); defer free(mind)
	mask_in := new(mim.Mask); defer free(mask_in)
	tb := G4_Tt6_Box{tt = xor2_tt}
	box_in := mim.Box{ins = 4, outs = 1, inside = &tb, wake = g4_tt6_wake, step = g4_tt6_step}
	mim.meet(mind, &box_in, mask_in, 0xC061_2026)
	rep.fwd_mm_xor_sure = (mask_in.verdict[0] == .SURE)

	// Stream distilled 128 samples packed into 2 x 64-bit stealth words over live GOO_CLAD_LANE to Synapse-Law!
	xs, fresh := g4_make_sl_samples(0xC060_0001)
	lo_bits, hi_bits: u64
	for i in 0 ..< 128 {
		b4: u64 = 0
		if xs[i][0] >= 0 { b4 |= 1 }
		if xs[i][1] >= 0 { b4 |= 2 }
		if xs[i][2] >= 0 { b4 |= 4 }
		if xs[i][3] >= 0 { b4 |= 8 }
		z := mim.begin(mask_in)
		if (mim.answer(mask_in, &z, b4) & 1) != 0 {
			if i < 64 { lo_bits |= u64(1) << uint(i) } else { hi_bits |= u64(1) << uint(i - 64) }
		}
	}
	tx: G4_Tx_Ep; rx: G4_Rx_Ep
	g4_tx_reset(&tx, 0); g4_rx_reset(&rx, 1)
	_ = g4_tx_push(&tx, 220, i64(lo_bits))
	_ = g4_tx_push(&tx, 220, i64(hi_bits))
	bst := g4_ship_over_tw3(.GOO_CLAD_LANE, &tx, &rx)
	rep.goo_max_lerr = bst.max_abs_lerr

	rx_lo := u64(rx.p1[0]) if rx.n_recv >= 1 else 0
	rx_hi := u64(rx.p1[1]) if rx.n_recv >= 2 else 0
	y_xor: sl.Targets
	for i in 0 ..< 128 {
		bit := ((rx_lo >> uint(i)) & 1) if i < 64 else ((rx_hi >> uint(i - 64)) & 1)
		y_xor[i] = 64 if bit != 0 else 0
	}
	ps := g4_sl_gate_dict()
	vs := g4_sl_val_dict()

	first: [2]sl.Neuron; last: sl.Neuron
	rxor := sl.fit_2layer_xor_data_driven(&xs, &y_xor, ps[:], &first, &last)
	rep.fwd_sl_xor_status = rxor.status_u8
	xhits: u64 = 0
	for i in 0 ..< 64 {
		want := 64 if ((fresh[i][0] >= 0) != (fresh[i][1] >= 0)) else 0
		ev := sl.eval_2layer_mlp_exact(first[:], []sl.Neuron{last}, fresh[i][:])
		if ev.status_u8 == sl.ST_OK && int(ev.result_u64) == want { xhits += 1 }
	}
	rep.fwd_sl_xor_fresh_pm = g4_permille(xhits, 64)

	// Forward 2: Oblique gated linear law (`3*(2*x0+x1) + 16` iff `2*x0+x1 >= 0`) + compaction + LoRA folding!
	y_ob: sl.Targets
	for i in 0 ..< 128 {
		proj := 2 * xs[i][0] + xs[i][1]
		y_ob[i] = (3 * proj + 16) if proj >= 0 else 0
	}
	ob_n: sl.Neuron
	rob := sl.fit_law_mlp_holdout_certified(&xs, &y_ob, ps[:], vs[:], false, true, &ob_n)
	rep.fwd_sl_ob_status = rob.status_u8
	ohits: u64 = 0
	for i in 0 ..< 64 {
		proj := 2 * fresh[i][0] + fresh[i][1]
		want := (3 * proj + 16) if proj >= 0 else 0
		ev := sl.eval_layer_certified_checked([]sl.Neuron{ob_n}, fresh[i][:])
		if ev.status_u8 == sl.ST_OK && int(ev.result_u64) == want { ohits += 1 }
	}
	rep.fwd_sl_ob_fresh_pm = g4_permille(ohits, 64)

	// Exact box compaction (4 redundant split neurons -> 1 exact neuron) + Law-LoRA fold!
	box_lo := [4]int{-32, -32, -32, -32}
	box_hi := [4]int{32, 32, 32, 32}
	split_a := ob_n; split_a.readout_w = 1; split_a.bias = 6
	split_b := ob_n; split_b.readout_w = 2; split_b.bias = 10
	dead_n  := ob_n; dead_n.lo = 500 // dead inside [-32, 32]^4!
	redundant := [3]sl.Neuron{split_a, split_b, dead_n}
	comp_bank: sl.Bank
	rcmp := sl.compact_law_mlp(redundant[:], box_lo[:], box_hi[:], &comp_bank)
	rep.compact_before = u32(rcmp.metric_a_i64)
	rep.compact_after = u32(rcmp.metric_b_i64)

	lora_patch := [1]sl.Neuron{sl.Neuron{gate = ob_n.gate, value = ob_n.value, kind = ob_n.kind, lo = ob_n.lo, hi = ob_n.hi, readout_w = 1, bias = 4}}
	folded: sl.Bank
	rfold := sl.fold_lora_into_base(comp_bank[:], lora_patch[:], box_lo[:], box_hi[:], &folded)
	rep.lora_before = u32(rfold.metric_a_i64)
	rep.lora_after = u32(rfold.metric_b_i64)

	// REVERSE (SL -> MM): Wrap live certified 2-layer XOR network in Mimesis Box and verify exact match with sl.eval_2layer_mlp_exact!
	sl_box_ctx := G4_Sl2_Box{first = first, last = last}
	exact_oracle_match := true
	for x4 in u64(0) ..< 16 {
		v4 := g4_bits_to_vec4(x4)
		ev := sl.eval_2layer_mlp_exact(first[:], []sl.Neuron{last}, v4[:])
		got_ctx := g4_sl2_step(&sl_box_ctx, x4)
		want_bit := u64(1) if int(ev.result_u64) >= 32 else u64(0)
		if ev.status_u8 != sl.ST_OK || got_ctx != want_bit { exact_oracle_match = false }
	}
	mask_rev := new(mim.Mask); defer free(mask_rev)
	box_rev := mim.Box{ins = 4, outs = 1, inside = &sl_box_ctx, wake = g4_sl2_wake, step = g4_sl2_step}
	mim.meet(mind, &box_rev, mask_rev, 0xC062_2026)
	rep.rev_mm_sure = (mask_rev.verdict[0] == .SURE)
	rep.rev_mm_mistakes = u32(mask_rev.mistakes[0])
	rep.rev_mm_pokes = u32(box_rev.pokes)
	rep.rev_mm_face = mim.face(mask_rev)
	rep.roundtrip_exact = exact_oracle_match && (rep.rev_mm_face == mim.face(mask_in))

	rep.ok = bst.drc_ok && rep.goo_max_lerr == 0 && rep.fwd_mm_xor_sure &&
		rep.fwd_sl_xor_status == sl.ST_EXACT_FIT && rep.fwd_sl_xor_fresh_pm == 1000 &&
		rep.fwd_sl_ob_status == sl.ST_EXACT_FIT && rep.fwd_sl_ob_fresh_pm == 1000 &&
		rep.compact_before == 3 && rep.compact_after == 1 &&
		rep.lora_before == 2 && rep.lora_after == 1 &&
		rep.rev_mm_sure && rep.rev_mm_mistakes == 0 && rep.roundtrip_exact
	return rep
}
