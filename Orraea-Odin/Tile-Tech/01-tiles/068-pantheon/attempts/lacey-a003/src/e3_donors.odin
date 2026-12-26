package lacey_a003

// ============================================================================
// PANTHEON-LACEY-a003 · 11 Live Frozen Zero-Float Odin Donor Adapters
// Read-only imports, explicit donor vs adapter ops billing, zero hidden
// learning, unavailable ACULEUS/CRYOSTASIS never silently proxied.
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

mutable_state_bytes :: proc "contextless" (mask: u32, perm_mode: u8, inh: Inhib_Mode, metab: Metab_Mode) -> i64 {
	b: i64 = 8 + 8 + 64 + 64 // bel + obs_mask/tbl + err_streak[64] + win[32]*2
	if (mask & EL_PRISMATIC)   != 0 { b += i64(size_of(pr.Observer)) }
	if (mask & EL_ECHOMANTIA)  != 0 { b += 32 }
	if (mask & EL_NOESIS)      != 0 { b += 64 }
	if (mask & EL_FERRYMAN)    != 0 { b += i64(size_of(fm.State)) }
	if (mask & EL_SYZYGY)      != 0 { b += i64(size_of(syz.Syz_Seam_Frame_64)) + 16 }
	if (mask & EL_GLASSWING)   != 0 { b += i64(size_of(gw.GW_Two_Speed_Cusum)) }
	if (mask & EL_CREDIT)      != 0 { b += 128 }
	if (mask & EL_PALINDROMIA) != 0 { b += i64(size_of(pal.Palindromia_Cell_128)) }
	if (mask & EL_YGGDRASIL)   != 0 { b += 32 }
	if (mask & EL_AETHER)      != 0 { b += MAX_CTX * i64(size_of(am.FOEM_Factor_32)) }
	if (mask & EL_LOCAL_THAW)  != 0 { b += 64 }
	if (mask & EL_HOMEOSTASIS) != 0 { b += 32 }
	if perm_mode == 2               { b += 72 }
	if inh == .Probation_Revert || inh == .Combined_All { b += i64(size_of(Probation_State)) }
	if inh == .Refractory_Timer || inh == .Combined_All { b += 64 }
	if metab != .Unbounded          { b += 16 }
	return b
}

ad_prismatic :: proc "contextless" (rm: []u64, pp: []u8, nb: int) -> (contr, rank: int, d_ops, a_ops: i64) {
	o: pr.Observer
	if pr.observer_init(&o, nb) != .RESOLVED { return 0, 0, 1, 1 }
	lim := min(len(rm), pr.OBS_MAX)
	for i in 0 ..< lim {
		adm, _ := pr.observe(&o, pr.Obs{mask = rm[i], parity = pp[i] & 1, domain = u8(i & 63), epoch = u32(i)})
		d_ops += 16; a_ops += 2
		if adm == .CONTRADICTION { contr += 1 }
	}
	return contr, pop64(o.pivots), d_ops, a_ops
}

ad_echomantia :: proc "contextless" (s: []u16) -> (ord: int, low: bool, d_ops, a_ops: i64) {
	if len(s) < 6 { return 0, false, 1, 1 }
	n := min(len(s), ec.MAX_SERIES)
	poly: [ec.MAX_SERIES + 1]u16
	ord = ec.berlekamp_massey_257(s[:n], &poly)
	return ord, (ord > 0 && 2*ord + 1 <= n && ord <= 4), i64(n * n), 2
}

ad_noesis :: proc "contextless" (basis: []u64, target: u64, nc: int) -> (in_s: bool, d_ops, a_ops: i64) {
	B: [16]u64; piv: [16]int
	m := min(len(basis), 16)
	rk := no.noe_gf2_rref(basis[:m], nc, B[:], piv[:])
	ok, _ := no.noe_gf2_in_rowspan(B[:], piv[:], rk, target)
	return ok, i64(m * nc + rk), 4
}

ad_ferryman :: proc(base_r, obs_r, seen_r: [8]u8, perm_out: ^[8]u8) -> (uniq: bool, cost_s: i32, d_ops, a_ops: i64) {
	cost: [64]i32
	for rn in 0 ..< 8 {
		sn := seen_r[rn]
		for ro in 0 ..< 8 {
			cost[rn*8 + ro] = i32(pop64(u64((obs_r[rn] ~ base_r[ro]) & sn)))
		}
	}
	a_ops = 64
	c := fm.chain_begin(); s: fm.State
	if !fm.state_init(&s, 8) { return false, 999, 16, a_ops }
	rc := fm.op_lapjv(&c, &s, cost[:])
	for i in 0 ..< 8 { perm_out[i] = u8(s.row_assign[i]) }
	return (rc.status == .OK_EXACT), i32(s.objective), i64(rc.evals_u32), a_ops
}

// E44 · Dual-Space Attack on E30: test ALL 8 canonical global XOR masks symmetrically
// against row-Hamming Ferryman LAPJV, billing EVERY mask hypothesis explicitly!
// Detects tie/ambiguity (multiple optimal (M, perm) pairs!) honestly!
ad_ferryman_dual_op :: proc(
	base_tbl: u64, obs_tbl: u64, obs_mask: u64,
) -> (best_m: u64, best_perm: [8]u8, best_cost: i32, unique: bool, d_ops, a_ops: i64) {
	base_r: [8]u8
	for r in 0 ..< 8 { base_r[r] = u8((base_tbl >> uint(r*8)) & 0xFF) }
	best_cost = 999
	n_ties := 0
	for mi in 0 ..< len(DUAL_OP_MASKS) {
		M := DUAL_OP_MASKS[mi]
		adj := obs_tbl ~ M
		orow: [8]u8; oseen: [8]u8
		for r in 0 ..< 8 {
			orow[r] = u8((adj >> uint(r*8)) & 0xFF)
			oseen[r] = u8((obs_mask >> uint(r*8)) & 0xFF)
		}
		cp: [8]u8
		uq, mc, d_o, a_o := ad_ferryman(base_r, orow, oseen, &cp)
		d_ops += d_o; a_ops += a_o + 8
		if mc < best_cost {
			best_cost = mc; best_m = M; best_perm = cp; n_ties = 1 if uq else 2
		} else if mc == best_cost {
			n_ties += 1
		}
	}
	return best_m, best_perm, best_cost, (n_ties == 1), d_ops, a_ops
}

ad_syzygy :: proc "contextless" (perm: [8]u8, inv: ^[8]u8) -> (ok: bool, d_ops, a_ops: i64) {
	p := perm
	v, _, _, _ := syz.syz_audit_and_invert_perm(p[:], inv[:])
	return (v == .Admitted_Invertible), 20, 4
}

ad_pal_rt :: proc "contextless" (tbl: u64) -> (ok: bool, d_ops: i64) {
	cell: pal.Palindromia_Cell_128
	pal.cell_init(&cell, pal.Planes{tbl, ~tbl, tbl ~ 0x5555_AAAA_5555_AAAA, tbl ~ 0xAAAA_5555_AAAA_5555}, pal.VAULT_4X4, .FEISTEL2X2)
	_ = pal.cell_evolve(&cell, 4)
	r := pal.cell_reverse(&cell, 4)
	return (r.status == .OK_REVERSED && cell.planes[0] == tbl), 16
}

ad_ygg :: proc(a, b: u64) -> (dp: int, d_ops, a_ops: i64) {
	return ygg.depth_bin(a, b, 6), 6, 2
}

ad_credit_surp :: #force_inline proc "contextless" (bel, ot, om: u64) -> (int, i64) {
	c, _, _ := crd.crd_bitplane_surprise(bel, ot, om)
	return c, 4
}

ad_credit_step :: #force_inline proc "contextless" (w, m: i8, d: i32, st: u8, clk: u32) -> (i8, i8) {
	return crd.crd_update_ternary_v2(w, m, d, st, 4, 2, 7, clk)
}

Ctx_Bank :: struct {
	factors: [MAX_CTX]am.FOEM_Factor_32,
	perms:   [MAX_CTX][8]u8,
	op_m:    [MAX_CTX]u64,
	n_ctx:   u8,
}

ad_aether_save :: proc "contextless" (cb: ^Ctx_Bank, tbl: u64, epoch: u32, perm: [8]u8, opm: u64) -> (d_ops, grew: i64) {
	for i in 0 ..< int(cb.n_ctx) {
		if pop64(cb.factors[i].val_bits ~ tbl) < 8 {
			cb.factors[i].val_bits = tbl; cb.perms[i] = perm; cb.op_m[i] = opm
			if cb.factors[i].hit_count < 65535 { cb.factors[i].hit_count += 1 }
			return 4, 0
		}
	}
	if int(cb.n_ctx) < MAX_CTX {
		idx := int(cb.n_ctx)
		cb.factors[idx] = am.FOEM_Factor_32{key_bits=u64(idx+1), val_bits=tbl, coeff_q4=16, birth_epoch=epoch, hit_count=1}
		cb.perms[idx] = perm; cb.op_m[idx] = opm; cb.n_ctx += 1
		return 8, i64(size_of(am.FOEM_Factor_32))
	}
	vic := 0
	for i in 1 ..< MAX_CTX {
		if cb.factors[i].hit_count < cb.factors[vic].hit_count { vic = i }
	}
	cb.factors[vic].val_bits = tbl; cb.factors[vic].birth_epoch = epoch; cb.factors[vic].hit_count = 1
	cb.perms[vic] = perm; cb.op_m[vic] = opm
	return 10, 0
}

ad_aether_recall :: proc "contextless" (cb: ^Ctx_Bank, ot, om: u64) -> (ok: bool, tbl: u64, d_ops: i64) {
	if pop64(om) < 4 { return false, 0, 2 }
	bi := -1; bm := 65
	for i in 0 ..< int(cb.n_ctx) {
		mm := pop64((cb.factors[i].val_bits ~ ot) & om)
		if mm < bm { bm = mm; bi = i }
	}
	d_ops = i64(int(cb.n_ctx) * 3)
	if bi >= 0 && bm == 0 { return true, cb.factors[bi].val_bits, d_ops }
	return false, 0, d_ops
}

// Shift-only zero-div homeostasis governor (uses deadband-slew-P without `/`!)
Homeo_Gov_Z :: struct {
	theta:      i32, // [100..600]
	err_ema_bp: i32,
	clamps:     i64,
}

ad_homeo_init :: proc "contextless" (g: ^Homeo_Gov_Z, init_th: i32) {
	th := init_th * 100
	if th < 100 { th = 100 }
	if th > 600 { th = 600 }
	g.theta = th; g.err_ema_bp = 0; g.clamps = 0
}

ad_homeo_step :: #force_inline proc "contextless" (g: ^Homeo_Gov_Z, err_bit: bool, rev_flag: bool, target_bp: i32) -> (eff_th: i32, d_ops: i64) {
	g.err_ema_bp = ema_bp_step(g.err_ema_bp, err_bit)
	err := g.err_ema_bp - target_bp
	ae := -err if err < 0 else err
	if ae > 400 || rev_flag {
		delta := -(err >> 5) // exact shift-only P (zero-div!)
		if rev_flag { delta += 48 }
		if delta > 60  { delta = 60;  g.clamps += 1 }
		if delta < -60 { delta = -60; g.clamps += 1 }
		g.theta += delta
		if g.theta < 100 { g.theta = 100; g.clamps += 1 }
		if g.theta > 600 { g.theta = 600; g.clamps += 1 }
	}
	// Shift/compare rounding [100..600] -> [1..6] with ZERO division!
	if g.theta < 150 { return 1, 6 }
	if g.theta < 250 { return 2, 6 }
	if g.theta < 350 { return 3, 6 }
	if g.theta < 450 { return 4, 6 }
	if g.theta < 550 { return 5, 6 }
	return 6, 6
}

// Conventional calibrated Bernoulli CUSUM baseline (NOT a donor, NOT enzyme)
Conv_BCusum :: struct { s_q8, thresh, llr_e, llr_o: i32 }

bcusum_step :: #force_inline proc "contextless" (c: ^Conv_BCusum, err_bit: bool) -> bool {
	c.s_q8 += c.llr_e if err_bit else c.llr_o
	if c.s_q8 < 0 { c.s_q8 = 0 }
	if c.s_q8 >= c.thresh { c.s_q8 = 0; return true }
	return false
}

verify_all_11_donors :: proc() -> bool {
	pm := [3]u64{1, 2, 3}; pp := [3]u8{0, 1, 0}
	c, rk, _, _ := ad_prismatic(pm[:], pp[:], 4)
	fib := [12]u16{1,1,2,3,5,8,13,21,34,55,89,144}
	ord, low, _, _ := ad_echomantia(fib[:])
	br := [2]u64{3, 5}
	i1, _, _ := ad_noesis(br[:], 6, 4); i2, _, _ := ad_noesis(br[:], 8, 4)
	base_r := [8]u8{1,2,4,8,16,32,64,128}; obs_r := [8]u8{128,1,2,4,8,16,32,64}; sn := [8]u8{255,255,255,255,255,255,255,255}
	po: [8]u8; u, mc, _, _ := ad_ferryman(base_r, obs_r, sn, &po)
	inv: [8]u8; sy1, _, _ := ad_syzygy(po, &inv); sy2, _, _ := ad_syzygy([8]u8{0,0,1,2,3,4,5,6}, &inv)
	tsc: gw.GW_Two_Speed_Cusum; gw.gw_tsc_init(&tsc, 0); gf := false
	for ti in 0 ..< 20 { a, _ := gw.gw_tsc_step(&tsc, 10, 4, ti); if a { gf = true } }
	cs, _ := ad_credit_surp(0b1010, 0b1100, 0b1111); nw, _ := ad_credit_step(0, 0, 6, 0, 1)
	pok, _ := ad_pal_rt(0xDEAD_BEEF_CAFE_BABE)
	dp, _, _ := ad_ygg(0b010100, 0b011100)
	cb: Ctx_Bank; _, _ = ad_aether_save(&cb, 0x0F0F_3333_5555_AAAA, 1, po, 0)
	aro, rt, _ := ad_aether_recall(&cb, 0x0F0F_3333_5555_AAAA, 0xFFFF)
	rsq, rok := hm.hm_rsqrt_exact_q(16, 16)
	return c==1 && rk==2 && ord==2 && low && i1 && !i2 && u && mc==0 && sy1 && !sy2 && gf && cs==2 && nw>0 && pok && dp==3 && aro && rt==0x0F0F_3333_5555_AAAA && rok && rsq==16384
}
