package lacey_a006

// ============================================================================
// PANTHEON-LACEY-a006 · 18 Live Frozen Zero-Float Odin Donor Adapters
//   11 inherited lacey-a005 donors + 7 cross-lab sealed donors (incl. zeta-a001!)
// Zero-div, zero-float, zero-do, zero bright-eye imports, read-only!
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
// 7 cross-laboratory live frozen Odin donors:
import zt  "../../zeta-a001/zeta_tile/src"
import frg "../../../../forage/src"
import chr "../../../../chronocyte/src"
import cs  "../../../../chronospindle/src"
import sp  "../../../../spectre/src"
import pw  "../../../../phantomwing/src"
import axt "../../../../axon_tile/src"

DUAL_OP_MASKS := [8]u64{
	0x0000_0000_0000_0000, 0x55AA_55AA_55AA_55AA, 0xAA55_AA55_AA55_AA55, 0x33CC_33CC_33CC_33CC,
	0xCC33_CC33_CC33_CC33, 0x5555_5555_5555_5555, 0xAAAA_AAAA_AAAA_AAAA, 0xFFFF_FFFF_FFFF_FFFF,
}

total_state_sizes_m6 :: proc "contextless" (s: ^Spec_M6) -> (persist_b, temp_b: i64) {
	p: i64 = 16 + 64 + 64 // bel + ot/om + streak + win
	if (s.mask & EL_PRISMATIC)    != 0 { p += i64(size_of(pr.Observer)) }
	if (s.mask & EL_ECHOMANTIA)   != 0 { p += 32 }
	if (s.mask & EL_NOESIS)       != 0 { p += 64 }
	if (s.mask & EL_FERRYMAN)     != 0 { p += i64(size_of(fm.State)) }
	if (s.mask & EL_SYZYGY)       != 0 { p += i64(size_of(syz.Syz_Seam_Frame_64)) + 16 }
	if (s.mask & EL_GLASSWING)    != 0 { p += i64(size_of(gw.GW_Two_Speed_Cusum)) }
	if (s.mask & EL_CREDIT)       != 0 { p += 128 }
	if (s.mask & EL_PALINDROMIA)  != 0 { p += i64(size_of(pal.Palindromia_Cell_128)) }
	if (s.mask & EL_YGGDRASIL)    != 0 { p += 32 }
	if (s.mask & EL_AETHER)       != 0 { p += MAX_CTX * i64(size_of(am.FOEM_Factor_32)) }
	if (s.mask & EL_LOCAL_THAW)   != 0 { p += 64 }
	if (s.mask & EL_HOMEOSTASIS)  != 0 { p += 32 }
	if (s.mask & EL_ZETA_A001)    != 0 { p += i64(size_of(zt.Char_FP_16) + size_of(zt.Val_Vec_32)) }
	if (s.mask & EL_FORAGE)       != 0 { p += i64(size_of(frg.Frg_Cusum_64)) }
	if (s.mask & EL_CHRONOCYTE)   != 0 { p += 32 }
	if (s.mask & EL_CHRONOSPINDLE)!= 0 { p += i64(size_of(cs.CS_Echo)) }
	if (s.mask & EL_SPECTRE)      != 0 { p += i64(size_of(sp.Spectre_State_64)) }
	if (s.mask & EL_PHANTOMWING)  != 0 { p += 32 }
	if (s.mask & EL_AXON_TILE)    != 0 { p += i64(size_of(axt.Axon_Window_16)) }
	if (s.mask & EL_AZOTH_DERIV)  != 0 { p += 32 }
	if (s.mask & EL_RX_EQUIV)     != 0 { p += 48 }
	if (s.mask & EL_EVID_LOCAL)   != 0 { p += 64 }
	// M04 queue billing
	qcap := max(i64(s.queue_cap), 1)
	if s.contra_m != .Direct_Auth && s.contra_m != .Write_Rollback {
		p += qcap * 32
	}
	return p, 512 + i64(size_of(fm.State))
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
	n := min(len(s), ec.MAX_SERIES); poly: [ec.MAX_SERIES + 1]u16
	ord = ec.berlekamp_massey_257(s[:n], &poly)
	return ord, (ord > 0 && 2*ord + 1 <= n && ord <= 4), i64(n * n), 2
}

ad_noesis :: proc "contextless" (basis: []u64, target: u64, nc: int) -> (in_s: bool, d_ops, a_ops: i64) {
	B: [16]u64; piv: [16]int; m := min(len(basis), 16)
	rk := no.noe_gf2_rref(basis[:m], nc, B[:], piv[:])
	ok, _ := no.noe_gf2_in_rowspan(B[:], piv[:], rk, target)
	return ok, i64(m * nc + rk), 4
}

ad_ferryman :: proc(base_r, obs_r, seen_r: [8]u8, perm_out: ^[8]u8) -> (uniq: bool, cost_s: i32, d_ops, a_ops: i64) {
	cost: [64]i32
	for rn in 0 ..< 8 { sn := seen_r[rn]; for ro in 0 ..< 8 { cost[rn*8 + ro] = i32(pop64(u64((obs_r[rn] ~ base_r[ro]) & sn))) } }
	a_ops = 64; c := fm.chain_begin(); s: fm.State
	if !fm.state_init(&s, 8) { return false, 999, 16, a_ops }
	rc := fm.op_lapjv(&c, &s, cost[:])
	for i in 0 ..< 8 { perm_out[i] = u8(s.row_assign[i]) }
	return (rc.status == .OK_EXACT), i32(s.objective), i64(rc.evals_u32), a_ops
}

ad_ferryman_dual :: proc(base_tbl, ot, om: u64) -> (bm: u64, bp: [8]u8, bc: i32, uniq: bool, d_ops, a_ops: i64) {
	br: [8]u8; for r in 0 ..< 8 { br[r] = u8((base_tbl >> uint(r*8)) & 0xFF) }
	bc = 999; ties := 0
	for mi in 0 ..< len(DUAL_OP_MASKS) {
		M := DUAL_OP_MASKS[mi]; adj := ot ~ M; orow: [8]u8; oseen: [8]u8
		for r in 0 ..< 8 { orow[r] = u8((adj >> uint(r*8)) & 0xFF); oseen[r] = u8((om >> uint(r*8)) & 0xFF) }
		cp: [8]u8; uq, mc, d_o, a_o := ad_ferryman(br, orow, oseen, &cp)
		d_ops += d_o; a_ops += a_o + 8
		if mc < bc { bc = mc; bm = M; bp = cp; ties = 1 if uq else 2 }
		else if mc == bc { ties += 1 }
	}
	return bm, bp, bc, (ties == 1), d_ops, a_ops
}

ad_syzygy :: proc "contextless" (perm: [8]u8, inv: ^[8]u8) -> (ok: bool, d_ops, a_ops: i64) {
	p := perm; v, _, _, _ := syz.syz_audit_and_invert_perm(p[:], inv[:])
	return (v == .Admitted_Invertible), 20, 4
}

ad_pal_rt :: proc "contextless" (tbl: u64) -> (ok: bool, d_ops: i64) {
	cell: pal.Palindromia_Cell_128
	pal.cell_init(&cell, pal.Planes{tbl, ~tbl, tbl ~ 0x5555_AAAA_5555_AAAA, tbl ~ 0xAAAA_5555_AAAA_5555}, pal.VAULT_4X4, .FEISTEL2X2)
	_ = pal.cell_evolve(&cell, 4); r := pal.cell_reverse(&cell, 4)
	return (r.status == .OK_REVERSED && cell.planes[0] == tbl), 16
}

ad_ygg :: proc(a, b: u64) -> (dp: int, d_ops, a_ops: i64) { return ygg.depth_bin(a, b, 6), 6, 2 }

Ctx_Bank :: struct { factors: [MAX_CTX]am.FOEM_Factor_32, perms: [MAX_CTX][8]u8, n_ctx: u8 }

ad_aether_save :: proc "contextless" (cb: ^Ctx_Bank, tbl: u64, epoch: u32, perm: [8]u8) -> (d_ops, grew: i64) {
	for i in 0 ..< int(cb.n_ctx) {
		if pop64(cb.factors[i].val_bits ~ tbl) < 8 {
			cb.factors[i].val_bits = tbl; cb.perms[i] = perm
			if cb.factors[i].hit_count < 65535 { cb.factors[i].hit_count += 1 }
			return 4, 0
		}
	}
	if int(cb.n_ctx) < MAX_CTX {
		idx := int(cb.n_ctx)
		cb.factors[idx] = am.FOEM_Factor_32{key_bits=u64(idx+1), val_bits=tbl, coeff_q4=16, birth_epoch=epoch, hit_count=1}
		cb.perms[idx] = perm; cb.n_ctx += 1; return 8, i64(size_of(am.FOEM_Factor_32))
	}
	vic := 0; for i in 1 ..< MAX_CTX { if cb.factors[i].hit_count < cb.factors[vic].hit_count { vic = i } }
	cb.factors[vic].val_bits = tbl; cb.factors[vic].birth_epoch = epoch; cb.factors[vic].hit_count = 1; cb.perms[vic] = perm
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

Homeo_Gov :: struct { theta, ema: i32, clamps: i64 }
hm_init :: proc "contextless" (g: ^Homeo_Gov, init_th: i32) {
	t := init_th * 100; if t < 100 { t = 100 }; if t > 600 { t = 600 }; g.theta = t; g.ema = 0; g.clamps = 0
}
hm_step :: #force_inline proc "contextless" (g: ^Homeo_Gov, eb, rev: bool, tbp: i32) -> (i32, i64) {
	g.ema = ema_bp(g.ema, eb); err := g.ema - tbp; ae := -err if err < 0 else err
	if ae > 400 || rev {
		d := -(err >> 5); if rev { d += 48 }
		if d > 60 { d = 60; g.clamps += 1 }; if d < -60 { d = -60; g.clamps += 1 }
		g.theta += d; if g.theta < 100 { g.theta = 100; g.clamps += 1 }; if g.theta > 600 { g.theta = 600; g.clamps += 1 }
	}
	if g.theta < 150 { return 1, 6 }; if g.theta < 250 { return 2, 6 }
	if g.theta < 350 { return 3, 6 }; if g.theta < 450 { return 4, 6 }
	if g.theta < 550 { return 5, 6 }; return 6, 6
}

// ── Cross-lab sealed donor adapters (7 additional live Odin packages!) ──

ad_zeta_witness :: proc "contextless" (u, v: [4]i128, n_a, n_b: u64) -> (novel: bool, vp97: i16, chi_eq: bool, d_ops: i64) {
	fa := zt.char_fp_compute(n_a)
	fb := zt.char_fp_compute(n_b)
	chi_eq = (fa.neg_mask == fb.neg_mask && fa.zero_mask == fb.zero_mask)
	w, ok := zt.wedge2_d4(u, v)
	if !ok { return true, -1, chi_eq, 128 }
	novel = !zt.wedge2_is_zero(w)
	vp97 = zt.wedge2_vp_max_minor(w, 97)
	return novel, vp97, chi_eq, 140
}

ad_forage_step :: #force_inline proc "contextless" (fc: ^frg.Frg_Cusum_64, err_bits: int) -> (alarm: u8, d_ops: i64) {
	return frg.frg_cusum_step_dual(fc, err_bits), 12
}

ad_chronocyte_bk_eq :: proc "contextless" (a, b: []u64, out: []u64) -> (cout: u64, d_ops: i64) {
	cout = chr.chr_add_bk(a, b, out)
	return cout, i64(len(out) * 4)
}

ad_chronospindle_probe :: proc "contextless" (e: ^cs.CS_Echo, x: u16, y: i8) -> (tau: int, d_ops: i64) {
	cs.cs_echo_push(e, x, y)
	tau, _, _ = cs.cs_echo_select_lag(e)
	return tau, 64
}

ad_spectre_bell_check :: proc "contextless" (idx: u8) -> (out_b: u16, ok: bool, d_ops: i64) {
	s := sp.sp_prepare_bell(idx)
	out_b, ok = sp.sp_readout_bell(&s)
	return out_b, ok, 24
}

ad_phantomwing_cover :: proc "contextless" (sel: []int) -> (cov: int, d_ops: i64) {
	return pw.pw_cover_count(sel, len(sel)), i64(len(sel) * 8)
}

ad_axon_win_step :: #force_inline proc "contextless" (w: ^axt.Axon_Window_16, seq: u32) -> (res: axt.AXT_Win_Result, d_ops: i64) {
	return axt.axt_win_put(w, seq), 4
}

// Verify ALL 18 live frozen Odin donors execute faithfully on real inputs!
verify_all_18_donors :: proc() -> (ok_count: int, all_ok: bool) {
	cnt := 0
	// 1-11 inherited lacey-a005 donors
	pm := [3]u64{1,2,3}; pp := [3]u8{0,1,0}; c, rk, _, _ := ad_prismatic(pm[:], pp[:], 4)
	if c == 1 && rk == 2 { cnt += 1 }
	fib := [12]u16{1,1,2,3,5,8,13,21,34,55,89,144}; ord, low, _, _ := ad_echomantia(fib[:])
	if ord == 2 && low { cnt += 1 }
	br := [2]u64{3,5}; i1, _, _ := ad_noesis(br[:], 6, 4); i2, _, _ := ad_noesis(br[:], 8, 4)
	if i1 && !i2 { cnt += 1 }
	b_r := [8]u8{1,2,4,8,16,32,64,128}; o_r := [8]u8{128,1,2,4,8,16,32,64}; sn := [8]u8{255,255,255,255,255,255,255,255}
	po: [8]u8; u, mc, _, _ := ad_ferryman(b_r, o_r, sn, &po)
	if u && mc == 0 { cnt += 1 }
	inv: [8]u8; s1, _, _ := ad_syzygy(po, &inv); s2, _, _ := ad_syzygy([8]u8{0,0,1,2,3,4,5,6}, &inv)
	if s1 && !s2 { cnt += 1 }
	tsc: gw.GW_Two_Speed_Cusum; gw.gw_tsc_init(&tsc, 0); gf := false
	for ti in 0 ..< 20 { a, _ := gw.gw_tsc_step(&tsc, 10, 4, ti); if a { gf = true } }
	if gf { cnt += 1 }
	cs_s, _, _ := crd.crd_bitplane_surprise(0b1010, 0b1100, 0b1111); nw, _ := crd.crd_update_ternary_v2(0, 0, 6, 0, 4, 2, 7, 1)
	if cs_s == 2 && nw > 0 { cnt += 1 }
	pok, _ := ad_pal_rt(0xDEAD_BEEF_CAFE_BABE)
	if pok { cnt += 1 }
	dp, _, _ := ad_ygg(0b010100, 0b011100)
	if dp == 3 { cnt += 1 }
	cb: Ctx_Bank; _, _ = ad_aether_save(&cb, 0x0F0F_3333_5555_AAAA, 1, po); aro, rt, _ := ad_aether_recall(&cb, 0x0F0F_3333_5555_AAAA, 0xFFFF)
	if aro && rt == 0x0F0F_3333_5555_AAAA { cnt += 1 }
	rsq, rok := hm.hm_rsqrt_exact_q(16, 16)
	if rok && rsq == 16384 { cnt += 1 }
	// 12: ZETA-a001 (immutable sealed tile!)
	zn, zvp, zce, _ := ad_zeta_witness([4]i128{1,2,3,5}, [4]i128{1,2,3,102}, 2, 2*317*317)
	if zn && zvp == 1 && zce { cnt += 1 }
	// 13: FORAGE dual-Huber CUSUM
	fc: frg.Frg_Cusum_64; frg.frg_cusum_init(&fc, 0, 4, 0); fal: u8 = 0
	for _ in 0 ..< 16 { al, _ := ad_forage_step(&fc, 16); if al != 0 { fal = al } }
	if fal != 0 { cnt += 1 }
	// 14: CHRONOCYTE Brent-Kung prefix adder
	ca := [4]u64{0xAAAA, 0xCCCC, 0, 0}; cb2 := [4]u64{0xAAAA, 0, 0, 0}; co: [4]u64
	_, _ = ad_chronocyte_bk_eq(ca[:], cb2[:], co[:])
	if co[0] == 0 && (co[1] & 0xAAAA) == 0x2222 { cnt += 1 }
	// 15: CHRONOSPINDLE echo lag bank
	ec_st: cs.CS_Echo; cs.cs_echo_reset(&ec_st)
	for ti in 0 ..< 16 { _, _ = ad_chronospindle_probe(&ec_st, u16(ti * 3 + 1), 1 if (ti & 1) == 0 else -1) }
	if ec_st.filled == cs.CS_MAX_LAG { cnt += 1 }
	// 16: SPECTRE Bell readout (exact p2=0!)
	sb_out, sb_ok, _ := ad_spectre_bell_check(3)
	if sb_ok && sb_out == 3 { cnt += 1 }
	// 17: PHANTOMWING Hamming ball cover
	pwsel := [2]int{0, 255}; pwc, _ := ad_phantomwing_cover(pwsel[:])
	if pwc == 18 { cnt += 1 }
	// 18: AXON_TILE RFC-1982 window
	aw: axt.Axon_Window_16; ar1, _ := ad_axon_win_step(&aw, 0); ar2, _ := ad_axon_win_step(&aw, 0)
	if ar1 == .Accept && ar2 == .Duplicate { cnt += 1 }
	return cnt, cnt == 18
}
