package reactogenesis_test

import "core:testing"
import rg "../src"
import nm "../../../../nemesis/src"

@(test)
test_react_program_codec_bijection :: proc(t: ^testing.T) {
	// s' = max(0, (s + a) - b)
	p := rg.React_Program{
		n = 3,
		steps = {
			{.ADD, rg.RG_S_REG, rg.RG_A_REG},
			{.SUB, rg.RG_LEAVES + 0, rg.RG_B_REG},
			{.MAX, rg.RG_LEAVES + 1, 3}, // constant 0 is leaf 3
		},
	}
	code := rg.rg_encode(p)
	p2, ok := rg.rg_decode(code)
	testing.expect(t, ok && p2 == p)
	// Invalid codes refused
	for bad in ([?]u64{0, 0x4_001_001_001, 0x1_001_001_000, 0x1_801_000_000}) {
		_, fine := rg.rg_decode(bad)
		testing.expect(t, !fine)
	}
}

@(test)
test_simd_scalar_exact_parity :: proc(t: ^testing.T) {
	p := rg.React_Program{
		n = 3,
		steps = {
			{.ADD, rg.RG_S_REG, rg.RG_A_REG},
			{.SAR2, rg.RG_S_REG, 0},
			{.SUB, rg.RG_LEAVES + 0, rg.RG_LEAVES + 1},
		},
	}
	led: rg.Donor_Call_Ledger
	blks := rg.rg_build_part_blocks(.RX1_WALSHVEIL_CAP, .FINAL, 1, &led)
	defer delete(blks)
	testing.expect(t, led.walshveil_fwht > 0 && led.cap_frozen_ops > 0)

	b := new(rg.RG_Bench); defer free(b)
	rg.rg_bench_init(b)
	ep: [rg.RG_SIDE]i32
	tot_simd := rg.rg_play_2d(b, p, blks, ep[:])

	// Scalar episode-by-episode exact check
	tot_sc: i64 = 0
	for e in 0 ..< rg.RG_SIDE {
		s: i8 = 0
		acc: i32 = 0
		for tick in 0 ..< rg.RG_TICKS {
			aa := transmute([rg.RG_SIDE]i8)blks[0].a[tick]
			bb := transmute([rg.RG_SIDE]i8)blks[0].b[tick]
			s = rg.rg_eval_step_scalar(p, s, aa[e], bb[e])
			act := rg.rg_action_of(s, false)
			acc += i32(blks[0].gain[tick][act][e])
		}
		testing.expect_value(t, ep[e], acc)
		tot_sc += i64(acc)
	}
	testing.expect_value(t, tot_simd, tot_sc)
}

@(test)
test_cbwa_crystal_roundtrip_and_noise_control :: proc(t: ^testing.T) {
	led: rg.Donor_Call_Ledger
	tbl := rg.RG_Crystal_Table{magic = rg.RG_MAGIC, count = rg.RG_NUM_REACTIONS}
	tbl.codes[0] = 0x1_001_000_000
	tbl.verdicts[0] = u8(nm.Verdict.NOT_CONFIRMED)
	tbl.finals[0] = 42
	ok, rest, sb := rg.rg_cbwa_seal_and_verify(&tbl, &led)
	testing.expect(t, ok && rest == tbl && sb > 0 && led.cbwa_v2_calls == 3)

	// Quick 1-step census on pure noise must NOT falsely DEFEAT on disjoint FINAL!
	c1 := rg.rg_take_census_1d_native(1, &led); defer delete(c1.codes)
	c2 := rg.rg_take_census_2d(1, &led); defer delete(c2.codes)
	sblk := rg.rg_build_part_blocks(.RX0_NOISE_CONTROL, .SEARCH, 1, &led); defer delete(sblk)
	cblk := rg.rg_build_part_blocks(.RX0_NOISE_CONTROL, .CHOICE, 2, &led); defer delete(cblk)
	fblk := rg.rg_build_part_blocks(.RX0_NOISE_CONTROL, .FINAL,  4, &led); defer delete(fblk)
	rec := rg.rg_run_hunt(.RX0_NOISE_CONTROL, &c2, &c1, sblk, cblk, fblk, 1, &led)
	testing.expect(t, rec.verdict != .DEFEATED)
}

@(test)
test_all_14_donors_live_invoked :: proc(t: ^testing.T) {
	led: rg.Donor_Call_Ledger
	r1 := rg.React_Program{n = 1, steps = {{.ADD, rg.RG_S_REG, rg.RG_A_REG}, {}, {}}}
	for rxi in 1 ..< rg.RG_NUM_REACTIONS {
		blks := rg.rg_build_part_blocks(rg.RG_Reaction_Id(rxi), .SEARCH, 1, &led, r1, false)
		delete(blks)
	}
	tbl := rg.RG_Crystal_Table{magic = rg.RG_MAGIC, count = 1}
	ok, _, _ := rg.rg_cbwa_seal_and_verify(&tbl, &led)
	testing.expect(t, ok)
	testing.expect(t, led.walshveil_fwht > 0)
	testing.expect(t, led.cap_frozen_ops > 0)
	testing.expect(t, led.kintsugi_fano_ops > 0)
	testing.expect(t, led.palindromia_ops > 0)
	testing.expect(t, led.qst_v3_steps > 0)
	testing.expect(t, led.jester_v2_probes > 0)
	testing.expect(t, led.synapto_ops > 0)
	testing.expect(t, led.janus_ops > 0)
	testing.expect(t, led.glasswing_cusum > 0)
	testing.expect(t, led.axon_tile_ops > 0)
	testing.expect(t, led.dendrite_axon_ops > 0)
	testing.expect(t, led.credit_clamps > 0)
	testing.expect(t, led.cbwa_v2_calls > 0)
}
