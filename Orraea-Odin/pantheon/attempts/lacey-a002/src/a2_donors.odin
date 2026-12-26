package lacey_a002

// ============================================================================
// PANTHEON-LACEY-a002 · REAL Frozen Donor Adapters (11 Live Zero-Float Trees)
// Read-only imports; donor vs adapter compute billed separately; ZERO hidden
// learning, ZERO silent proxy substitution for unavailable ACULEUS/CRYOSTASIS.
// ============================================================================

import pr  "../../../../prismatic/src"
import ec  "../../../../echomantia/src"
import no  "../../../../noesis/src"
import fm  "../../../../ferryman/src"
import syz "../../../../syzygy_tile/src"
import gw  "../../../../glasswing-tempest-a002/src"
import crd "../../../../credit/src"
import pal "../../../../palindromia/src"
import ygg "../../../../yggdrasil/src"
import am  "../../../../aether_mnemosyne/src"
import hm  "../../../../homeostasis/src"

donor_state_bytes :: proc "contextless" (mask: u32, perm_mode: u8, state_mode: u8) -> i64 {
	b: i64 = 8 + 8 + 64
	if (mask & EL_PRISMATIC)   != 0 { b += i64(size_of(pr.Observer)) }
	if (mask & EL_ECHOMANTIA)  != 0 { b += 2 * 64 }
	if (mask & EL_NOESIS)      != 0 { b += 8 * 8 }
	if (mask & EL_FERRYMAN)    != 0 { b += i64(size_of(fm.State)) }
	if (mask & EL_SYZYGY)      != 0 { b += i64(size_of(syz.Syz_Seam_Frame_64)) + 16 }
	if (mask & EL_GLASSWING)   != 0 { b += i64(size_of(gw.GW_Two_Speed_Cusum)) }
	if (mask & EL_CREDIT)      != 0 { b += 64 }
	if (mask & EL_PALINDROMIA) != 0 { b += i64(size_of(pal.Palindromia_Cell_128)) }
	if (mask & EL_YGGDRASIL)   != 0 { b += 32 }
	if (mask & EL_AETHER)      != 0 { b += MAX_CTX * i64(size_of(am.FOEM_Factor_32)) }
	if (mask & EL_LOCAL_THAW)  != 0 { b += 64 }
	if (mask & EL_HOMEOSTASIS) != 0 { b += 32 } // integer deadband-slew-P governor state
	if perm_mode == 2               { b += 64 } // governed shelter metadata
	if state_mode == 1              { b += 64 } // isolated auxiliary state bank
	return b
}

// 1. PRISMATIC
ad_prismatic :: proc "contextless" (row_masks: []u64, parities: []u8, n_bits: int) -> (contr: int, rank: int, d_ops: i64, a_ops: i64) {
	o: pr.Observer
	if pr.observer_init(&o, n_bits) != .RESOLVED { return 0, 0, 1, 1 }
	lim := min(len(row_masks), pr.OBS_MAX)
	for i in 0 ..< lim {
		adm, _ := pr.observe(&o, pr.Obs{mask = row_masks[i], parity = parities[i] & 1, domain = u8(i & 63), epoch = u32(i)})
		d_ops += 16
		a_ops += 2
		if adm == .CONTRADICTION { contr += 1 }
	}
	return contr, pop64(o.pivots), d_ops, a_ops
}

// 2. ECHOMANTIA
ad_echomantia :: proc "contextless" (series: []u16) -> (order: int, is_low: bool, d_ops: i64, a_ops: i64) {
	if len(series) < 6 { return 0, false, 1, 1 }
	n := min(len(series), ec.MAX_SERIES)
	poly: [ec.MAX_SERIES + 1]u16
	order = ec.berlekamp_massey_257(series[:n], &poly)
	return order, (order > 0 && 2 * order + 1 <= n && order <= 4), i64(n * n), 2
}

// 3. NOESIS
ad_noesis :: proc "contextless" (basis: []u64, target: u64, n_cols: int) -> (in_span: bool, ker_w: u64, rank: int, d_ops: i64, a_ops: i64) {
	B: [16]u64; piv: [16]int
	m := min(len(basis), 16)
	rank = no.noe_gf2_rref(basis[:m], n_cols, B[:], piv[:])
	ok, _ := no.noe_gf2_in_rowspan(B[:], piv[:], rank, target)
	if !ok {
		_, kw := no.noe_gf2_find_ker_witness(B[:], piv[:], rank, n_cols, target)
		ker_w = kw
	}
	return ok, ker_w, rank, i64(m * n_cols + rank), 4
}

// 4. FERRYMAN
ad_ferryman :: proc(base_rows: [8]u8, obs_rows: [8]u8, obs_seen: [8]u8, perm_out: ^[8]u8) -> (unique: bool, cost_sum: i32, d_ops: i64, a_ops: i64) {
	cost: [64]i32
	for r_new in 0 ..< 8 {
		seen := obs_seen[r_new]
		for r_old in 0 ..< 8 {
			diff := (obs_rows[r_new] ~ base_rows[r_old]) & seen
			cost[r_new * 8 + r_old] = i32(pop64(u64(diff)))
		}
	}
	a_ops = 64
	c := fm.chain_begin()
	s: fm.State
	if !fm.state_init(&s, 8) { return false, 999, 16, a_ops }
	rcpt := fm.op_lapjv(&c, &s, cost[:])
	for i in 0 ..< 8 { perm_out[i] = u8(s.row_assign[i]) }
	return (rcpt.status == .OK_EXACT), i32(s.objective), i64(rcpt.evals_u32), a_ops
}

// 5. SYZYGY
ad_syzygy :: proc "contextless" (perm: [8]u8, inv_out: ^[8]u8) -> (admitted: bool, cert: u64, d_ops: i64, a_ops: i64) {
	p := perm
	v, _, _, dg := syz.syz_audit_and_invert_perm(p[:], inv_out[:])
	return (v == .Admitted_Invertible), dg, 20, 4
}

// 6. GLASSWING (raw donor step + separately billed k-bit word-accumulator adapter!)
GW_Win_Adapter :: struct {
	tsc:      gw.GW_Two_Speed_Cusum,
	buf_sum:  i32,
	buf_cnt:  u8,
	win_k:    u8,
	scale:    u8,
	tick_lck: i32,
}

ad_gw_init :: proc "contextless" (a: ^GW_Win_Adapter, win_k: u8, scale: u8) {
	a^ = {}
	gw.gw_tsc_init(&a.tsc, 0)
	a.win_k = win_k if win_k > 0 else 1
	a.scale = scale if scale > 0 else 1
}

ad_gw_step :: proc "contextless" (a: ^GW_Win_Adapter, err_bit: int, warmup: int) -> (alarm: bool, lane: u8, d_ops: i64, a_ops: i64) {
	a.buf_sum += i32(err_bit)
	a.buf_cnt += 1
	a_ops = 2
	if a.buf_cnt < a.win_k {
		return false, 0, 0, a_ops
	}
	val := int(a.buf_sum * i32(a.scale))
	a.buf_sum = 0
	a.buf_cnt = 0
	a_ops += 2
	al, ln := gw.gw_tsc_step(&a.tsc, val, warmup, int(a.tick_lck))
	a.tick_lck += 1
	if al { a.tick_lck = 0 }
	return al, ln, 8, a_ops
}

// 7. CREDIT
ad_credit_surp :: #force_inline proc "contextless" (pred_tbl, obs_tbl, obs_mask: u64) -> (cnt: int, ep, en: u64, d_ops: i64) {
	c, p, n := crd.crd_bitplane_surprise(pred_tbl, obs_tbl, obs_mask)
	return c, p, n, 4
}

ad_credit_step :: #force_inline proc "contextless" (w, m: i8, delta: i32, stiff: u8, clk: u32) -> (i8, i8) {
	return crd.crd_update_ternary_v2(w, m, delta, stiff, 4, 2, 7, clk)
}

// 8. PALINDROMIA
ad_palindromia_rt :: proc "contextless" (tbl: u64) -> (ok: bool, d_ops: i64) {
	cell: pal.Palindromia_Cell_128
	planes := pal.Planes{tbl, ~tbl, tbl ~ 0x5555_AAAA_5555_AAAA, tbl ~ 0xAAAA_5555_AAAA_5555}
	pal.cell_init(&cell, planes, pal.VAULT_4X4, .FEISTEL2X2)
	_ = pal.cell_evolve(&cell, 4)
	r := pal.cell_reverse(&cell, 4)
	return (r.status == .OK_REVERSED && cell.planes[0] == tbl), 16
}

// 9. YGGDRASIL
ad_yggdrasil :: proc(a, b: u64) -> (depth: int, prefix: u64, k: int, d_ops: i64, a_ops: i64) {
	d := ygg.depth_bin(a, b, 6)
	bj := ygg.ball_join(ygg.ball_make(a, 6), ygg.ball_make(b, 6))
	return d, bj.prefix, bj.k, 6, 2
}

// 10. AETHER-MNEMOSYNE (FOEM governed historical shelter bank, up to MAX_CTX=8!)
Ctx_Bank :: struct {
	factors: [MAX_CTX]am.FOEM_Factor_32,
	perms:   [MAX_CTX][8]u8,
	has_p:   [MAX_CTX]u8,
	n_ctx:   u8,
}

ad_aether_save :: proc "contextless" (bank: ^Ctx_Bank, tbl: u64, epoch: u32, perm: [8]u8, save_perm: bool) -> (d_ops: i64, grew: i64) {
	for i in 0 ..< int(bank.n_ctx) {
		if pop64(bank.factors[i].val_bits ~ tbl) < 8 {
			bank.factors[i].val_bits = tbl
			if bank.factors[i].hit_count < 65535 { bank.factors[i].hit_count += 1 }
			if save_perm { bank.perms[i] = perm; bank.has_p[i] = 1 }
			return 4, 0
		}
	}
	if int(bank.n_ctx) < MAX_CTX {
		idx := int(bank.n_ctx)
		bank.factors[idx] = am.FOEM_Factor_32{key_bits = u64(idx + 1), val_bits = tbl, coeff_q4 = 16, birth_epoch = epoch, hit_count = 1}
		if save_perm { bank.perms[idx] = perm; bank.has_p[idx] = 1 }
		bank.n_ctx += 1
		return 8, i64(size_of(am.FOEM_Factor_32))
	}
	vic := 0
	for i in 1 ..< MAX_CTX {
		if bank.factors[i].hit_count < bank.factors[vic].hit_count { vic = i }
	}
	bank.factors[vic].val_bits = tbl
	bank.factors[vic].birth_epoch = epoch
	bank.factors[vic].hit_count = 1
	if save_perm { bank.perms[vic] = perm; bank.has_p[vic] = 1 } else { bank.has_p[vic] = 0 }
	return 10, 0
}

ad_aether_recall :: proc "contextless" (bank: ^Ctx_Bank, obs_tbl, obs_mask: u64) -> (found: bool, tbl: u64, perm: [8]u8, has_p: bool, d_ops: i64) {
	if pop64(obs_mask) < 4 { return false, 0, {}, false, 2 }
	best_i := -1; best_mm := 65
	for i in 0 ..< int(bank.n_ctx) {
		mm := pop64((bank.factors[i].val_bits ~ obs_tbl) & obs_mask)
		if mm < best_mm { best_mm = mm; best_i = i }
	}
	d_ops = i64(int(bank.n_ctx) * 3)
	if best_i >= 0 && best_mm == 0 {
		return true, bank.factors[best_i].val_bits, bank.perms[best_i], (bank.has_p[best_i] != 0), d_ops
	}
	return false, 0, {}, false, d_ops
}

// 11. HOMEOSTASIS (Expansion frozen donor: deadband-slew-P threshold governor!)
Homeo_Gov :: struct {
	theta:      i32, // regulated effective threshold in [1, 6] scaled x100 -> [100, 600]
	err_ema_bp: i32,
	last_step:  i32,
	clamps:     i64,
}

ad_homeo_init :: proc "contextless" (g: ^Homeo_Gov, init_th: i32) {
	g.theta = init_th * 100
	if g.theta < 100 { g.theta = 100 }
	if g.theta > 600 { g.theta = 600 }
	g.err_ema_bp = 0
	g.last_step = 0
	g.clamps = 0
}

// Uses exact homeostasis deadband + bounded slew-P law (no oscillation!),
// plus calls hm.hm_rsqrt_exact_q on init sanity verification!
ad_homeo_step :: proc "contextless" (g: ^Homeo_Gov, err_bit: int, false_flag: int, target_bp: i32) -> (eff_th: i32, d_ops: i64, clamped: bool) {
	obs_bp: i32 = 10000 if err_bit != 0 else 0
	// Fast integer EMA in basis points (shift 5 -> 32-tick tau)
	g.err_ema_bp += (obs_bp - g.err_ema_bp) >> 5
	err := g.err_ema_bp - target_bp
	ae := -err if err < 0 else err
	// If err_ema exceeds target corridor (+deadband 400 bp), lower threshold gently to adapt faster!
	// If false-mod pressure occurs, raise threshold gently!
	if ae > 400 || false_flag != 0 {
		delta := -err / 32 // bounded P
		if false_flag != 0 { delta += 40 }
		if delta > 60  { delta = 60; clamped = true; g.clamps += 1 }
		if delta < -60 { delta = -60; clamped = true; g.clamps += 1 }
		g.theta += delta
		if g.theta < 100 { g.theta = 100; clamped = true; g.clamps += 1 }
		if g.theta > 600 { g.theta = 600; clamped = true; g.clamps += 1 }
	}
	return (g.theta + 50) / 100, 6, clamped
}

// ── Conventional Calibrated Baseline Detectors (EXPLICITLY NOT DONORS!) ──────
Conv_Bernoulli_Cusum :: struct {
	s_q8:    i32,
	thresh:  i32,
	llr_err: i32, // log(p1/p0) * 256 (for p0=0.02, p1=0.30 -> +693!)
	llr_ok:  i32, // log((1-p1)/(1-p0)) * 256 (for p0=0.02, p1=0.30 -> -86!)
}

conv_bcusum_init :: proc "contextless" (c: ^Conv_Bernoulli_Cusum, thresh: i32) {
	c.s_q8 = 0
	c.thresh = thresh // e.g. 1280 (~5.0 nats -> low false alarm!)
	c.llr_err = 693
	c.llr_ok = -86
}

conv_bcusum_step :: #force_inline proc "contextless" (c: ^Conv_Bernoulli_Cusum, err_bit: int) -> (alarm: bool, ops: i64) {
	c.s_q8 += c.llr_err if err_bit != 0 else c.llr_ok
	if c.s_q8 < 0 { c.s_q8 = 0 }
	if c.s_q8 >= c.thresh {
		c.s_q8 = 0
		return true, 4
	}
	return false, 4
}

Conv_Ewma :: struct {
	ewma_bp: i32,
	thresh:  i32,
}

conv_ewma_step :: #force_inline proc "contextless" (c: ^Conv_Ewma, err_bit: int) -> (alarm: bool, ops: i64) {
	v: i32 = 10000 if err_bit != 0 else 0
	c.ewma_bp += (v - c.ewma_bp) >> 4 // alpha = 1/16
	return (c.ewma_bp >= c.thresh), 3
}

// ── Live Smoke Self-Test for ALL 11 Frozen Zero-Float Donors ─────────────────
Donor_Smoke_V2 :: struct {
	ok:     [11]bool,
	all_ok: bool,
}

verify_all_11_donors_live :: proc() -> Donor_Smoke_V2 {
	r: Donor_Smoke_V2
	pm := [3]u64{0b01, 0b10, 0b11}; pp := [3]u8{0, 1, 0}
	c, rk, _, _ := ad_prismatic(pm[:], pp[:], 4)
	r.ok[0] = (c == 1 && rk == 2)

	fib := [12]u16{1, 1, 2, 3, 5, 8, 13, 21, 34, 55, 89, 144}
	ord, low, _, _ := ad_echomantia(fib[:])
	r.ok[1] = (ord == 2 && low)

	br := [2]u64{0b0011, 0b0101}
	i1, _, _, _, _ := ad_noesis(br[:], 0b0110, 4)
	i2, kw, _, _, _ := ad_noesis(br[:], 0b1000, 4)
	r.ok[2] = (i1 && !i2 && kw != 0)

	base_r := [8]u8{0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80}
	obs_r  := [8]u8{0x80, 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40}
	seen_r := [8]u8{0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF}
	po: [8]u8
	u, mc, _, _ := ad_ferryman(base_r, obs_r, seen_r, &po)
	r.ok[3] = (u && mc == 0 && po[0] == 7)

	inv: [8]u8
	a1, _, _, _ := ad_syzygy(po, &inv)
	a2, _, _, _ := ad_syzygy([8]u8{0, 0, 1, 2, 3, 4, 5, 6}, &inv)
	r.ok[4] = (a1 && !a2 && inv[7] == 0)

	gwa: GW_Win_Adapter
	ad_gw_init(&gwa, 1, 1)
	fired := false
	for _ in 0 ..< 20 { al, _, _, _ := ad_gw_step(&gwa, 10, 4); if al { fired = true } }
	r.ok[5] = fired

	sc, ep, en, _ := ad_credit_surp(0b1010, 0b1100, 0b1111)
	nw, _ := ad_credit_step(0, 0, 6, 0, 1)
	r.ok[6] = (sc == 2 && ep == 0b0100 && en == 0b0010 && nw > 0)

	r.ok[7], _ = ad_palindromia_rt(0xDEAD_BEEF_CAFE_BABE)

	dp, _, _, _, _ := ad_yggdrasil(0b010100, 0b011100)
	r.ok[8] = (dp == 3)

	cb: Ctx_Bank
	_, _ = ad_aether_save(&cb, 0x0F0F_3333_5555_AAAA, 1, po, true)
	ok_rc, rtbl, _, hp, _ := ad_aether_recall(&cb, 0x0F0F_3333_5555_AAAA, 0x0000_0000_0000_FFFF)
	r.ok[9] = (ok_rc && rtbl == 0x0F0F_3333_5555_AAAA && hp)

	// Homeostasis: verify exact rsqrt(16) in Q16 == 16384 AND temporal rescued controller settles!
	rsq, rok := hm.hm_rsqrt_exact_q(16, 16)
	tst := hm.hm_run_temporal_ctrl(2)
	r.ok[10] = (rok && rsq == 16384 && tst.settled_step > 0 && tst.final_err_bp <= 100)

	all := true
	for b in r.ok { if !b { all = false } }
	r.all_ok = all
	return r
}
