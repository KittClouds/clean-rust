package docalc

import "core:testing"

@(private)
t_lut6_and :: proc "contextless" () -> u64 {
	lut: u64 = 0
	for idx in uint(0) ..< 64 {
		if (idx & 3) == 3 { lut |= u64(1) << idx }
	}
	return lut
}

@(private)
t_lut6_or3 :: proc "contextless" () -> u64 {
	lut: u64 = 0
	for idx in uint(0) ..< 64 {
		if (idx & 7) != 0 { lut |= u64(1) << idx }
	}
	return lut
}

@(test)
test_dcl_banzhaf_volterra_flip :: proc(t: ^testing.T) {
	rng := dcl_rng_seed(0xD0CA_1C01)
	mm: u32 = 0
	for _ in 0 ..< 64 {
		lut := dcl_rng_u64(&rng)
		for k in uint(0) ..< 6 {
			bf: u32 = 0
			for idx in uint(0) ..< 64 {
				if ((idx >> k) & 1) == 0 && (((lut >> idx) & 1) != ((lut >> (idx ~ (uint(1) << k))) & 1)) {
					bf += 1
				}
			}
			if pins6_banzhaf_inf(lut, k) != bf { mm += 1 }
		}
	}
	testing.expect(t, mm == 0, "banzhaf mismatch")
	and_l := t_lut6_and()
	testing.expect(t, pins6_volterra_2nd_buggy(and_l, 0, 0) == 16, "bug1 repro")
	testing.expect(t, pins6_volterra_2nd(and_l, 0, 0) == 0, "bug1 fixed")
	testing.expect(t, pins6_volterra_2nd(and_l, 0, 1) == 16, "volterra off-diag")
	or3 := t_lut6_or3()
	bc, _, _ := pins6_minimal_flip_set_buggy(or3, 7)
	fc, fn, fm := pins6_minimal_flip_set_exact(or3, 7)
	sc, sn, sm := pins6_minimal_flip_set_shell(or3, 7)
	testing.expect(t, bc == 0, "bug2 repro")
	testing.expect(t, fc == 3 && fn == 1 && fm == 7, "bug2 exact")
	testing.expect(t, sc == fc && sn == fn && sm == fm, "shell parity")
}

@(test)
test_dcl_shannon_anf_parity :: proc(t: ^testing.T) {
	rng := dcl_rng_seed(0xD0CA_1C02)
	for _ in 0 ..< 64 {
		lut := dcl_rng_u64(&rng)
		anf := pins6_to_anf(lut)
		pins := [6]u64{
			dcl_rng_u64(&rng), dcl_rng_u64(&rng), dcl_rng_u64(&rng),
			dcl_rng_u64(&rng), dcl_rng_u64(&rng), dcl_rng_u64(&rng),
		}
		r_sc := pins6_eval_64worlds(lut, pins)
		r_sh := pins6_eval_64worlds_shannon(lut, pins)
		r_an := pins6_eval_64worlds_anf(anf, pins)
		testing.expect(t, r_sh == r_sc, "shannon mismatch")
		testing.expect(t, r_an == r_sc, "anf mismatch")
	}
}

@(test)
test_dcl_root_cut_balke_narcissus :: proc(t: ^testing.T) {
	exog: [6]u64
	for b in uint(0) ..< 6 {
		for w in uint(0) ..< 64 {
			if ((w >> b) & 1) != 0 { exog[b] |= u64(1) << w }
		}
	}
	id_lut: u64 = 0
	for idx in uint(0) ..< 64 { if (idx & 1) != 0 { id_lut |= u64(1) << idx } }
	xor_lut: u64 = 0
	for idx in uint(0) ..< 64 { if ((idx & 1) ~ ((idx >> 1) & 1)) != 0 { xor_lut |= u64(1) << idx } }

	g := [1]Dcl_Gate_16{{lut = id_lut, srcs = {0, 0, 0, 0, 0, 0}}}
	cvals := [7]u64{DCL_MASK64, 0, 0, 0, 0, 0, 0}
	ob: [7]u64; of: [7]u64
	dag_eval_mutilate_buggy(exog[:], g[:], 1, cvals[:], ob[:])
	dag_eval_mutilate(exog[:], g[:], 1, cvals[:], of[:])
	testing.expect(t, ob[6] == exog[0] && of[6] == DCL_MASK64, "root clamp fix")

	ok_b, out_b := cut_join_world_guard_buggy(Dcl_Cut_Guard_16{mask = 1 << 6, val = (1 << 6) | (1 << 7)}, Dcl_Cut_Guard_16{mask = 1 << 7, val = 0})
	ok_f, out_f := cut_join_world_guard(Dcl_Cut_Guard_16{mask = 1 << 6, val = (1 << 6) | (1 << 7)}, Dcl_Cut_Guard_16{mask = 1 << 7, val = 0})
	testing.expect(t, ok_b && ((out_b.val >> 7) & 1) == 1, "bug4 repro")
	testing.expect(t, ok_f && ((out_f.val >> 7) & 1) == 0 && ((out_f.val >> 6) & 1) == 1, "bug4 fix")

	s_xor := [2]Dcl_Gate_16{{lut = id_lut, srcs = {0, 0, 0, 0, 0, 0}}, {lut = xor_lut, srcs = {6, 1, 0, 0, 0, 0}}}
	s_ind := [2]Dcl_Gate_16{{lut = id_lut, srcs = {0, 0, 0, 0, 0, 0}}, {lut = id_lut,  srcs = {1, 0, 0, 0, 0, 0}}}
	comm := [2][]Dcl_Gate_16{s_xor[:], s_ind[:]}
	mn, md, xn, xd, ok := balke_pearl_committee_pn_bounds(exog[:], comm[:], 0b11, 6, 7)
	testing.expect(t, ok && mn == 0 && md == 16 && xn == 16 && xd == 16, "balke-pearl bounds")

	fw: Dcl_Firewall
	for s in u64(0) ..< 100 { _, _, _ = dream_firewall_admit(&fw, .Dream_Witness, 1000 + s, false) }
	testing.expect(t, fw.n_roots == 0 && fw.dream_props == 100, "dream isolation")
	_, _, a1 := dream_firewall_admit(&fw, .Actual_Witness, 42, true)
	_, _, a2 := dream_firewall_admit(&fw, .Actual_Witness, 42, false)
	_, _, a3 := dream_firewall_admit(&fw, .Actual_Witness, 42, false)
	testing.expect(t, !a1 && a2 && !a3 && fw.n_roots == 1 && fw.tainted_props == 1 && fw.dup_hits == 1, "taint + dedup")
}
