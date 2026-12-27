package ten_tile_drive_a001

// ============================================================================
// TRACK T3 · REVERSIBLE LIVING TISSUE x CRYPTOGRAPHIC AEGIS & RECEIPT LINEAGE
//   Live unmodified: stem-cell-a004 (run_g0_to_g4_and_g8_g9 + N=8 live Pool4)
//                  x yggdrasil      (Aegis_Tables, op_protect, op_recover, Ygg_Chain)
//
// 3A: Executes live unmodified `stem-cell-a004`'s full G0..G4 + G8..G9 suite:
//     - N = 8 competing compartments (`M0_OPEN` vs `M6_RETAIN_K`)
//     - N = 16 (`8x32 = 256` nodes, `M0_OPEN` vs `M6_RETAIN_K`)
//     - G1 reversible boundary cycle (`0 -> formed -> dissolved -> reformed`)
//     - G3 graded cooperation (`M3_A003_SELECT` blocked vs `M6_RETAIN_K` dissolves)
//     - Exact energy conservation (`max_lerr == 0`, `neg_clamps == 0`, `stress_ovf == 0`, `wave_leaks == 0`)
// 3B: Trains a live `N = 8` (`8x16`) `M6_RETAIN_K` tissue, packs its live 16-bit
//     membrane topology bitmasks into Yggdrasil's 43-bit AEGIS codewords, hits
//     them with 1, 2, 3, and 5 bit-flips (comparing against 48-bit TMR), and
//     verifies every link in `ygg.Ygg_Chain`!
// ============================================================================

import sc4 "../../stem-cell-a004/src"
import ygg "../../yggdrasil/src"

T3_Report :: struct {
	// 3A: Live Stem-Cell-A004 full suite
	sc_n8_m0_exact:     u32, // /8
	sc_n8_m6_exact:     u32, // /8
	sc_n16_m0_exact:    u32, // /16
	sc_n16_m6_exact:    u32, // /16
	sc_m6_phase_a_mem:  u32,
	sc_m6_phase_b_mem:  u32,
	sc_m6_phase_c_mem:  u32,
	sc_m6_formations:   u32,
	sc_m6_dissolutions: u32,
	sc_m6_rev_cycle:    bool,
	sc_g3_m3_coop:      u32, // /4 (irreversible M3 blocked on graded coop!)
	sc_g3_m6_coop:      u32, // /4 (reversible M6 dissolves & solves graded coop!)
	sc_max_lerr:        i64,
	sc_neg_clamps:      u32,
	sc_stress_ovf:      u32,
	sc_wave_leaks:      u64,
	sc_total_ops:       u64,

	// 3B: Yggdrasil AEGIS on live N=8 Stem-Cell membrane topology state words
	ygg_aegis_1flip_pm: u32,
	ygg_aegis_2flip_pm: u32,
	ygg_aegis_3flip_pm: u32,
	ygg_tmr_3flip_pm:   u32,
	ygg_aegis_5flip_pm: u32,
	ygg_beyond_flagged: u32,
	ygg_chain_links:    u32,
	ygg_chain_ok:       bool,
	ygg_chain_root:     u64,

	all_ok:             bool,
	receipt:            Ttd_Receipt_64,
}

@(private)
t3_pack_live_n8_words :: proc "contextless" (p: ^sc4.Pool4) -> (w: [4]u16) {
	// Pack live 8x16 M6_RETAIN_K membrane topology bits into 4 x u16 state words
	for i in 0 ..< 16 {
		if p.mem_h[i]      { w[0] |= u16(1) << uint(i) }
		if p.mem_h[16 + i] { w[1] |= u16(1) << uint(i) }
		if p.mem_v[i]      { w[2] |= u16(1) << uint(i) }
		if p.mem_v[16 + i] { w[3] |= u16(1) << uint(i) }
	}
	return
}

run_t3_tissue_and_ygg :: proc() -> (rep: T3_Report) {
	sc_rep := new(sc4.Sc4_Report); defer free(sc_rep)
	pool   := new(sc4.Pool4);      defer free(pool)

	sc4.run_g0_to_g4_and_g8_g9(sc_rep, pool)

	rep.sc_n8_m0_exact     = u32(sc_rep.g2_n8_m0_m3_m6[0].exact)
	rep.sc_n8_m6_exact     = u32(sc_rep.g2_n8_m0_m3_m6[2].exact)
	rep.sc_n16_m0_exact    = u32(sc_rep.g2_n16_m0_m6[0].exact)
	rep.sc_n16_m6_exact    = u32(sc_rep.g2_n16_m0_m6[1].exact)
	// g1_rev[3] corresponds to M6_RETAIN_K in g1_arms = {.M3_A003_SELECT, .M4_REV_SYM, .M5_REV_ASYM, .M6_RETAIN_K}
	rep.sc_m6_phase_a_mem  = sc_rep.g1_rev[3].phase_a_mem
	rep.sc_m6_phase_b_mem  = sc_rep.g1_rev[3].phase_b_mem
	rep.sc_m6_phase_c_mem  = sc_rep.g1_rev[3].phase_c_mem
	rep.sc_m6_formations   = sc_rep.g1_rev[3].formations
	rep.sc_m6_dissolutions = sc_rep.g1_rev[3].dissolutions
	rep.sc_m6_rev_cycle    = sc_rep.g1_rev[3].verified_cycle
	rep.sc_g3_m3_coop      = u32(sc_rep.g3_cc[3].h2_after)
	rep.sc_g3_m6_coop      = u32(sc_rep.g3_cc[6].h2_after)
	rep.sc_max_lerr        = sc_rep.max_lerr
	rep.sc_neg_clamps      = sc_rep.total_neg_clamps
	rep.sc_stress_ovf      = sc_rep.total_stress_ovf
	rep.sc_wave_leaks      = sc_rep.total_wave_leaks
	rep.sc_total_ops       = sc_rep.total_ops

	// Train one live N=8 M6_RETAIN_K snapshot so Yggdrasil AEGIS protects real membrane state words
	sc4.pool4_init(pool, 8, 16, .M6_RETAIN_K)
	g8 := sc4.Cell_Geom{
		n_cells = 8,
		rc      = {0, 2, 4, 6, 8, 10, 12, 14, 0, 0, 0, 0, 0, 0, 0, 0},
		tgts    = {sc4.TT2_OR, sc4.TT2_AND_NB, sc4.TT2_NA_AND_B, sc4.TT2_AND, sc4.TT2_X0, sc4.TT2_X1, sc4.TT2_OR, sc4.TT2_AND, 0, 0, 0, 0, 0, 0, 0, 0},
		col_rec = 3,
	}
	for s := u32(0); s < 160; s += 1 {
		sc4.pool4_train_sample(pool, &g8, u8(s & 3), 0, s)
	}
	words := t3_pack_live_n8_words(pool)

	// 3B: Protect live Stem-Cell membrane topology words with live Yggdrasil AEGIS + Ygg_Chain!
	tbl := new(ygg.Aegis_Tables); defer free(tbl)
	ygg.aegis_tables(tbl)
	chain := ygg.chain_begin()
	chain_ok := true
	links: u32 = 0

	rng := u64(0x7303_2026_0001)
	next_rng :: proc "contextless" (s: ^u64) -> u64 {
		s^ += 0x9e37_79b9_7f4a_7c15
		z := s^
		z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
		z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
		return z ~ (z >> 31)
	}

	ok1, ok2, ok3_a, ok3_t, ok5, beyond_cnt: u64
	N_TRIALS :: u64(64)

	for ti := u64(0); ti < N_TRIALS; ti += 1 {
		w := words[ti & 3] ~ u16(ti * 257)
		prev_r := chain.root
		rp := ygg.op_protect(&chain, w)
		if !ygg.receipt_verify(rp, prev_r) { chain_ok = false }
		links += 1
		code := rp.result_u64

		b0 := u32(ttd_div_u64((next_rng(&rng) & 0xFFFF) * 43, 65536))
		prev_r = chain.root
		r1 := ygg.op_recover(&chain, tbl, code ~ (u64(1) << b0))
		if !ygg.receipt_verify(r1, prev_r) { chain_ok = false }
		links += 1
		if u16(r1.result_u64) == w { ok1 += 1 }

		e2a := u32(next_rng(&rng) & 15)
		e2b := u32(16 + (ttd_div_u64((next_rng(&rng) & 0xFFFF) * 15, 65536)))
		d2, cert2 := ygg.aegis_decode(tbl, code ~ (u64(1) << e2a) ~ (u64(1) << e2b))
		if d2 == w && cert2 { ok2 += 1 }

		p_a := u32(next_rng(&rng) & 15)
		p_b := (p_a + 1 + u32(next_rng(&rng) & 3)) & 15
		p_c := (p_b + 1 + u32(next_rng(&rng) & 3)) & 15
		m3 := (u64(1) << p_a) | (u64(1) << p_b) | (u64(1) << p_c)
		d3, cert3 := ygg.aegis_decode(tbl, code ~ m3)
		if d3 == w && cert3 { ok3_a += 1 }

		tmr_c := ygg.tmr_encode(w)
		bi := u32(ti & 3)
		tmr_bad := tmr_c ~ (u64(1) << bi) ~ (u64(1) << (16 + bi)) ~ (u64(1) << (32 + ((bi + 1) & 3)))
		if ygg.tmr_decode(tmr_bad) == w { ok3_t += 1 }

		m5 := u64(0)
		for k := u32(0); k < 5; k += 1 {
			m5 |= u64(1) << ((p_a + k * 3) & 15)
		}
		prev_r = chain.root
		r5 := ygg.op_recover(&chain, tbl, code ~ m5)
		if !ygg.receipt_verify(r5, prev_r) { chain_ok = false }
		links += 1
		if u16(r5.result_u64) == w { ok5 += 1 }
		if (r5.flags & ygg.FLAG_BEYOND_GUARANTEE) != 0 { beyond_cnt += 1 }
	}

	rep.ygg_aegis_1flip_pm = ttd_permille(ok1, N_TRIALS)
	rep.ygg_aegis_2flip_pm = ttd_permille(ok2, N_TRIALS)
	rep.ygg_aegis_3flip_pm = ttd_permille(ok3_a, N_TRIALS)
	rep.ygg_tmr_3flip_pm   = ttd_permille(ok3_t, N_TRIALS)
	rep.ygg_aegis_5flip_pm = ttd_permille(ok5, N_TRIALS)
	rep.ygg_beyond_flagged = u32(beyond_cnt)
	rep.ygg_chain_links    = links
	rep.ygg_chain_ok       = chain_ok
	rep.ygg_chain_root     = chain.root

	rep.all_ok =
		rep.sc_max_lerr == 0 && rep.sc_neg_clamps == 0 &&
		rep.sc_stress_ovf == 0 && rep.sc_wave_leaks == 0 &&
		rep.sc_n8_m6_exact > rep.sc_n8_m0_exact &&
		rep.sc_n16_m6_exact > rep.sc_n16_m0_exact &&
		rep.sc_m6_rev_cycle && rep.sc_g3_m6_coop > rep.sc_g3_m3_coop &&
		rep.ygg_aegis_1flip_pm == 1000 && rep.ygg_aegis_2flip_pm == 1000 &&
		rep.ygg_aegis_3flip_pm == 1000 && rep.ygg_tmr_3flip_pm == 0 &&
		rep.ygg_beyond_flagged > 0 && rep.ygg_chain_ok

	dig := u64(0x7303_CBF2_9CE4_8422)
	dig = ttd_fnv_mix(dig, u64(rep.sc_n8_m6_exact) | (u64(rep.sc_n16_m6_exact) << 8) | (u64(rep.sc_m6_formations) << 16) | (u64(rep.sc_m6_dissolutions) << 32))
	dig = ttd_fnv_mix(dig, rep.ygg_chain_root)

	rep.receipt = Ttd_Receipt_64{
		metric_a    = u64(rep.sc_n8_m6_exact) | (u64(rep.sc_n16_m6_exact) << 16) | (u64(rep.sc_g3_m6_coop) << 32),
		metric_b    = u64(rep.ygg_aegis_3flip_pm) | (u64(rep.ygg_tmr_3flip_pm) << 32),
		metric_c    = u64(rep.ygg_aegis_5flip_pm) | (u64(rep.ygg_beyond_flagged) << 32),
		metric_d    = u64(rep.ygg_chain_links) | (u64(rep.sc_neg_clamps) << 32),
		state_epoch = u64(rep.sc_m6_phase_a_mem) | (u64(rep.sc_m6_phase_b_mem) << 16) | (u64(rep.sc_m6_phase_c_mem) << 32),
		origin_root = dig,
		ops_u32     = u32(rep.sc_total_ops),
		track_id    = 3,
		status      = 1 if rep.all_ok else 0,
		magic       = TTD_MAGIC,
	}
	return
}
