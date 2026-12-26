package forage

import "core:testing"

@(test)
test_frg_structs_64b_and_zero_ocellus :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Frg_Mother_64), 64)
	testing.expect_value(t, size_of(Frg_Receipt_64), 64)
	testing.expect_value(t, size_of(Frg_State_64), 64)
	testing.expect_value(t, size_of(Frg_Cusum_64), 64)
	m := frg_make_mother()
	testing.expect_value(t, m.ocellus_slots, u32(0))
	testing.expect_value(t, m.abi_version, u32(0x0002_0500))
}

@(test)
test_frg_pow2_neg_q16_exact_anchors :: proc(t: ^testing.T) {
	testing.expect_value(t, frg_pow2_neg_q16(0), u32(65536))
	testing.expect_value(t, frg_pow2_neg_q16(-100), u32(65536))
	testing.expect_value(t, frg_pow2_neg_q16(4096), u32(32768))
	testing.expect_value(t, frg_pow2_neg_q16(8192), u32(16384))
	testing.expect_value(t, frg_pow2_neg_q16(12288), u32(8192))
	testing.expect(t, frg_pow2_neg_q16(2048) >= 46340 && frg_pow2_neg_q16(2048) <= 46342, "2^-0.5 ~ 46341")
	testing.expect_value(t, frg_pow2_neg_q16(17 * 4096), u32(0))
}

@(test)
test_frg_cusum_blackout_immunity_and_mirror :: proc(t: ^testing.T) {
	c: Frg_Cusum_64
	frg_cusum_init(&c, 0, 0, 0)
	// 2-tick 100% blackout MUST NOT trip fast or slow alarm (2*(28-8)=40 < 64; 2*(16-3.5)=25 < 72)
	a1 := frg_cusum_step_dual(&c, 64)
	a2 := frg_cusum_step_dual(&c, 64)
	testing.expect(t, a1 == 0 && a2 == 0, "2-tick blackout must not false-alarm")
	testing.expect(t, c.sf_q8 == 40 * 256, "fast accum should be 40 bits after 2-tick blackout")
	// 2 more inverted ticks trip CONTESTED fast alarm with excursion mean 64 > 48
	a3 := frg_cusum_step_dual(&c, 64)
	a4 := frg_cusum_step_dual(&c, 64)
	testing.expect(t, a3 == 0 && a4 == FRG_BELNAP_CONTESTED, "4-tick inversion trips contested alarm")
	testing.expect(t, frg_check_mirror_excursion(c.exc_sum_q8, c.exc_cnt, FRG_MIRROR_THRESH_Q8), "mirror verified")
	// 50% shift must NOT trigger mirror
	frg_cusum_init(&c, 0, 0, 0)
	al: u8 = 0
	for _ in 0 ..< 4 { al = frg_cusum_step_dual(&c, 32) }
	testing.expect_value(t, al, FRG_BELNAP_CONTESTED)
	testing.expect(t, !frg_check_mirror_excursion(c.exc_sum_q8, c.exc_cnt, FRG_MIRROR_THRESH_Q8), "50% shift not mirror")
}

@(test)
test_frg_split_sample_and_soft_minimax :: proc(t: ^testing.T) {
	testing.expect(t, !frg_split_sample_escalate(12, 0), "12 <= 0 + 12")
	testing.expect(t, frg_split_sample_escalate(13, 0), "13 > 0 + 12")
	testing.expect(t, !frg_split_sample_escalate(21, 9 * 256), "21 <= 9 + 12")
	testing.expect(t, frg_split_sample_escalate(22, 9 * 256), "22 > 9 + 12")
	testing.expect_value(t, frg_pen_q12_from_mu(512), FRG_PEN_LOW_Q12)
	testing.expect_value(t, frg_pen_q12_from_mu(1536), FRG_PEN_MID_Q12)
	testing.expect_value(t, frg_pen_q12_from_mu(3072), FRG_PEN_HIGH_Q12)

	sigs := [4]u64{0b00, 0b01, 0b10, 0b11}
	miss := [4]i32{0, 0, 0, 0}
	visits := [2]i32{5, 0}
	quar := [2]u8{0, 0}
	a := frg_soft_minimax_pick(sigs[:], miss[:], visits[:], quar[:], 4, 2, FRG_PEN_LOW_Q12, 10, false, true, false)
	testing.expect_value(t, a, 1) // diversity tie-break avoids repeatedly visiting pin 0
	visits = [2]i32{0, 0}
	quar = [2]u8{1, 0}
	b := frg_soft_minimax_pick(sigs[:], miss[:], visits[:], quar[:], 4, 2, FRG_PEN_LOW_Q12, 10, false, true, true)
	testing.expect_value(t, b, 1) // quarantine skips pin 0
}
