package lacey_a008

// ============================================================================
// REALITY Σ · PANTHEON-LACEY-a008 · CRYODYNAMICA · 23 Live Frozen Odin Donors
// Inherits all 19 a007 donors + liquid_transducer-a003 (LST-a003) +
// walshveil + paladin + hepar! Zero floats, zero do, zero `/` `%`, zero bright-eye.
// ============================================================================

import pr  "../../../../prismatic/src"
import ec  "../../../../echomantia/src"
import no  "../../../../noesis/src"
import fm  "../../../../ferryman/src"
import syz "../../../../syzygy_tile/src"
import gw  "../../../../glasswing-tempest-a002/src"
import crd "../../../../credit/src"
import pal_r "../../../../palindromia/src"
import ygg "../../../../yggdrasil/src"
import am  "../../../../aether_mnemosyne/src"
import hm  "../../../../homeostasis/src"
import zt1 "../../zeta-a001/zeta_tile/src"
import zt2 "../../zeta-a002/zeta_tile_a002/src"
import frg "../../../../forage/src"
import chr "../../../../chronocyte/src"
import cs  "../../../../chronospindle/src"
import sp  "../../../../spectre/src"
import pw  "../../../../phantomwing/src"
import axt "../../../../axon_tile/src"
import lst "../../../../liquid_transducer-a003/src"
import wv  "../../../../walshveil/src"
import pld "../../../../paladin/src"
import hpr "../../../../hepar/src"

verify_all_23_donors :: proc() -> (ok_count: int, all_ok: bool) {
	cnt := 0
	// 1. prismatic
	pm := [3]u64{1, 2, 3}; pp := [3]u8{0, 1, 0}
	o: pr.Observer
	if pr.observer_init(&o, 4) == .RESOLVED {
		contr := 0
		for i in 0 ..< 3 {
			adm, _ := pr.observe(&o, pr.Obs{mask = pm[i], parity = pp[i], domain = u8(i), epoch = u32(i)})
			if adm == .CONTRADICTION { contr += 1 }
		}
		if contr == 1 && pop64(o.pivots) == 2 { cnt += 1 }
	}
	// 2. echomantia
	fib := [12]u16{1, 1, 2, 3, 5, 8, 13, 21, 34, 55, 89, 144}; poly: [ec.MAX_SERIES + 1]u16
	if ec.berlekamp_massey_257(fib[:], &poly) == 2 { cnt += 1 }
	// 3. noesis
	br := [2]u64{3, 5}; B: [16]u64; piv: [16]int
	rk := no.noe_gf2_rref(br[:], 4, B[:], piv[:])
	i1, _ := no.noe_gf2_in_rowspan(B[:], piv[:], rk, 6)
	i2, _ := no.noe_gf2_in_rowspan(B[:], piv[:], rk, 8)
	if i1 && !i2 { cnt += 1 }
	// 4. ferryman
	cost: [64]i32
	b_r := [8]u8{1, 2, 4, 8, 16, 32, 64, 128}; o_r := [8]u8{128, 1, 2, 4, 8, 16, 32, 64}
	for rn in 0 ..< 8 { for ro in 0 ..< 8 { cost[rn * 8 + ro] = i32(pop64(u64(o_r[rn] ~ b_r[ro]))) } }
	ch := fm.chain_begin(); s: fm.State
	po: [8]u8
	if fm.state_init(&s, 8) {
		rc := fm.op_lapjv(&ch, &s, cost[:])
		for i in 0 ..< 8 { po[i] = u8(s.row_assign[i]) }
		if rc.status == .OK_EXACT && s.objective == 0 { cnt += 1 }
	}
	// 5. syzygy_tile
	inv: [8]u8; v1, _, _, _ := syz.syz_audit_and_invert_perm(po[:], inv[:])
	badp := [8]u8{0, 0, 1, 2, 3, 4, 5, 6}; v2, _, _, _ := syz.syz_audit_and_invert_perm(badp[:], inv[:])
	if v1 == .Admitted_Invertible && v2 != .Admitted_Invertible { cnt += 1 }
	// 6. glasswing-tempest-a002
	tsc: gw.GW_Two_Speed_Cusum; gw.gw_tsc_init(&tsc, 0); gf := false
	for ti in 0 ..< 20 { a, _ := gw.gw_tsc_step(&tsc, 10, 4, ti); if a { gf = true } }
	if gf { cnt += 1 }
	// 7. credit
	cs_s, _, _ := crd.crd_bitplane_surprise(0b1010, 0b1100, 0b1111)
	nw, _ := crd.crd_update_ternary_v2(0, 0, 6, 0, 4, 2, 7, 1)
	if cs_s == 2 && nw > 0 { cnt += 1 }
	// 8. palindromia
	pcell: pal_r.Palindromia_Cell_128; tbl := u64(0xDEAD_BEEF_CAFE_BABE)
	pal_r.cell_init(&pcell, pal_r.Planes{tbl, ~tbl, tbl ~ 0x5555_AAAA_5555_AAAA, tbl ~ 0xAAAA_5555_AAAA_5555}, pal_r.VAULT_4X4, .FEISTEL2X2)
	_ = pal_r.cell_evolve(&pcell, 4); prc := pal_r.cell_reverse(&pcell, 4)
	if prc.status == .OK_REVERSED && pcell.planes[0] == tbl { cnt += 1 }
	// 9. yggdrasil
	if ygg.depth_bin(0b010100, 0b011100, 6) == 3 { cnt += 1 }
	// 10. aether_mnemosyne
	f := am.FOEM_Factor_32{key_bits = 1, val_bits = 0x0F0F_3333_5555_AAAA, coeff_q4 = 16, birth_epoch = 1, hit_count = 1}
	if size_of(f) == 32 && f.val_bits == 0x0F0F_3333_5555_AAAA { cnt += 1 }
	// 11. homeostasis
	rsq, rok := hm.hm_rsqrt_exact_q(16, 16)
	if rok && rsq == 16384 { cnt += 1 }
	// 12. zeta-a001
	w1, ok1 := zt1.wedge2_d4([4]i128{1, 2, 3, 5}, [4]i128{1, 2, 3, 102})
	if ok1 && zt1.wedge2_vp_max_minor(w1, 97) == 1 { cnt += 1 }
	// 13. zeta-a002
	ct2: zt2.Char_Tables; vt2: zt2.Val_Tables; zt2.char_tables_init(&ct2); zt2.val_tables_init(&vt2)
	f2 := zt2.char_fp_v3_barrett_lut(18480, &ct2); v_2 := zt2.val_vec_v2_exact_inv(18480, &vt2)
	w2, ok2 := zt2.wedge2_d4([4]i128{1, 2, 3, 5}, [4]i128{1, 2, 3, 102})
	if f2.zero_mask == 0x0f && zt2.val_vec_is_complete(v_2) && ok2 && zt2.wedge2_vp_max_minor(w2, 97) == 1 { cnt += 1 }
	// 14. forage
	fc: frg.Frg_Cusum_64; frg.frg_cusum_init(&fc, 0, 4, 0); fal: u8 = 0
	for _ in 0 ..< 16 { al := frg.frg_cusum_step_dual(&fc, 16); if al != 0 { fal = al } }
	if fal != 0 { cnt += 1 }
	// 15. chronocyte
	ca := [4]u64{0xAAAA, 0xCCCC, 0, 0}; cb2 := [4]u64{0xAAAA, 0, 0, 0}; co: [4]u64
	_ = chr.chr_add_bk(ca[:], cb2[:], co[:])
	if co[0] == 0 && (co[1] & 0xAAAA) == 0x2222 { cnt += 1 }
	// 16. chronospindle
	ec_st: cs.CS_Echo; cs.cs_echo_reset(&ec_st)
	for ti in 0 ..< 16 { cs.cs_echo_push(&ec_st, u16(ti * 3 + 1), 1 if (ti & 1) == 0 else -1) }
	if ec_st.filled == cs.CS_MAX_LAG { cnt += 1 }
	// 17. spectre
	sb := sp.sp_prepare_bell(3); sb_out, sb_ok := sp.sp_readout_bell(&sb)
	if sb_ok && sb_out == 3 { cnt += 1 }
	// 18. phantomwing
	pwsel := [2]int{0, 255}
	if pw.pw_cover_count(pwsel[:], 2) == 18 { cnt += 1 }
	// 19. axon_tile
	aw: axt.Axon_Window_16; ar1 := axt.axt_win_put(&aw, 0); ar2 := axt.axt_win_put(&aw, 0)
	if ar1 == .Accept && ar2 == .Duplicate { cnt += 1 }
	// 20. liquid_transducer-a003 (LST-a003!)
	lcell: lst.Lst_Cell_640; lst.lst_cell_init(&lcell, .SELECTIVE)
	lst.lst_load_crystal(&lcell, 0x55AA_55AA_55AA_55AA, max(u64))
	_ = lst.lst_latch_write(&lcell, 0, true)
	lcell.latch[0] += 3 // small disturbance -> E_8(16) repairs cleanly!
	lst_arm := lst.lst_armor_latches(&lcell)
	_, lst_ok := lst.lst_compile_crystal(&lcell)
	if size_of(lcell) == 640 && lst_arm == .LATTICE_REPAIRED && lst_ok && lcell.latch[0] == i16(lst.LST_LATCH_ON) { cnt += 1 }
	// 21. walshveil (exact FWHT involution!)
	wa := [4]i64{1, -1, 1, 1}
	wv.fwht_column(wa[:])
	wv.fwht_column(wa[:])
	if wa[0] == 4 && wa[1] == -4 && wa[2] == 4 && wa[3] == 4 { cnt += 1 }
	// 22. paladin (E_8(16) lattice stabilize!)
	px := [8]i32{128, 3, 0, 0, 0, 0, 0, 0}
	pout, pr2 := pld.lattice_stabilize_8d(px, .E8_L2, 3)
	if pr2.status == .REPAIRED_WITHIN_RADIUS && pout[0] == 128 && pout[1] == 0 { cnt += 1 }
	// 23. hepar (exact integer insurance tier selector!)
	t_rec := hpr.hepar_select_insurance_tier(1, 100)
	t_arc := hpr.hepar_select_insurance_tier(1, 2)
	t_pin := hpr.hepar_select_insurance_tier(99, 100)
	if t_rec == .Recycle && t_arc == .Archive_Recipe && t_pin == .Pin_Active { cnt += 1 }
	return cnt, cnt == 23
}
