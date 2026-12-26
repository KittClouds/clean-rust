package holotsugi_aegis

import "core:testing"
import bnd "../../boundary/src"

@(test)
test_dyadic_laws_and_xor_superposition :: proc(t: ^testing.T) {
	s1 := new(Sheet_1024); defer free(s1)

	// Test bit-parallel rotation exact invertibility for every dyadic scale s=1..256
	r: Row_1024
	for i in 0..<AEGIS_WORDS { r[i] = 0xA55A_1234_5678_9ABC ~ u64(i * 0x1111_2222) }
	for si in 0..<AEGIS_SCALES {
		sc := uint(1) << uint(si)
		rl := row_rol(&r, sc)
		rr := row_ror(&rl, sc)
		testing.expect_value(t, rr, r)
	}
	// Sow & check all 4,718,592 Dyadic-T laws == 0 + exact Rule-150 closure
	testing.expect(t, sow_1024(&r, s1), "1024x512 Rule-150 wrap closure must hold")
	ok, brk := verify_sheet_strict(s1)
	testing.expect(t, ok && brk == 0, "all 4,718,592 Dyadic-T laws must pass")

	// Holographic XOR superposition add_1024 preserves legality and exact invertibility!
	r2: Row_1024
	r2[3] = 0xDEAD_BEEF_CAFE_BABE
	add_1024(s1, &r2)
	ok2, brk2 := verify_sheet_strict(s1)
	testing.expect(t, ok2 && brk2 == 0, "XOR superposition must remain a legal 1024x512 sheet")
	add_1024(s1, &r2)
	testing.expect_value(t, s1[0], r)
}

@(test)
test_aegis_seal_and_adversarial_swap_catch :: proc(t: ^testing.T) {
	sc := new(Mend_Scratch); defer free(sc)
	s1 := new(Sheet_1024);   defer free(s1)
	s2 := new(Sheet_1024);   defer free(s2)
	s3 := new(Sheet_1024);   defer free(s3)
	lost := new(Sheet_1024); defer free(lost)

	pay: [96]u8
	for i in 0..<96 { pay[i] = u8((i * 37 + 13) & 0xFF) }
	_, ok := sow_aegis_seal(&pay, s1)
	testing.expect(t, ok, "sow_aegis_seal must close")

	// 1) 92% erasures (482,344 / 524,288 cells wiped!) must heal bit-exact!
	rng := u64(0x1122_3344_5566_7788)
	fill_random_mask(lost, 482_344, &rng)
	for y in 0..<AEGIS_H {
		for i in 0..<AEGIS_WORDS { s2[y][i] = s1[y][i] &~ lost[y][i] }
	}
	got, rc := heal_and_read_aegis_seal(s2, lost, s3, sc, true)
	testing.expect_value(t, Safety_Status(rc.status), Safety_Status.CERTIFIED_AUTHENTIC)
	testing.expect_value(t, got, pay)
	testing.expect(t, sheet_equal(s3, s1), "92% erasure heal must be bit-exact")

	// 2) Adversarial 45,568-bit legal Rule-150 codeword swap MUST be caught & refused!
	s2^ = s1^
	swap_r: Row_1024
	swap_r[0] = 1
	add_1024(s2, &swap_r)
	testing.expect_value(t, broken_all_dyadic(s2), u32(0)) // legal codeword!
	_, rc_adv := heal_and_read_aegis_seal(s2, nil, s3, sc)
	testing.expect_value(t, Safety_Status(rc_adv.status), Safety_Status.REFUSED_TAMPERED)
}

@(test)
test_plotkin_rm10_and_kerdock20_live :: proc(t: ^testing.T) {
	sc := new(Mend_Scratch); defer free(sc)
	s1 := new(Sheet_1024);   defer free(s1)
	s2 := new(Sheet_1024);   defer free(s2)
	s3 := new(Sheet_1024);   defer free(s3)

	// Verify PLOTKIN_50_RM10 exact 50.00% distance (262,144)!
	v_true := u16(0x6C5)
	testing.expect(t, sow_rm10(v_true, s1))
	testing.expect_value(t, sheet_popcount(s1), u32(AEGIS_RM_D))

	_ = sow_rm10(v_true ~ 1, s2)
	testing.expect_value(t, sheet_hamming(s1, s2), u32(AEGIS_RM_D))

	// Live boundary/src KERDOCK_20 round-trip + tamper refusal!
	gen := bnd.bnd_kerdock_build_gen()
	kv := u32(0x9A3B5)
	testing.expect(t, sow_kerdock20(&gen, kv, s1))
	got_k, rk := heal_and_read_kerdock20(&gen, s1, nil, s3, sc)
	testing.expect_value(t, Safety_Status(rk.status), Safety_Status.CERTIFIED_AUTHENTIC)
	testing.expect_value(t, got_k, kv)

	// Swap legal single-bit Rule-150 codeword -> Kerdock MUST refuse as tampered!
	swap_r: Row_1024
	swap_r[5] = 1 << 17
	add_1024(s1, &swap_r)
	_, rk_bad := heal_and_read_kerdock20(&gen, s1, nil, s3, sc)
	testing.expect_value(t, Safety_Status(rk_bad.status), Safety_Status.REFUSED_TAMPERED)
}
