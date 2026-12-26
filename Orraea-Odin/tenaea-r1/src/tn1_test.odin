package tenaea_r1

import "core:testing"

@(test)
test_tn1_abi_and_mother :: proc(t: ^testing.T) {
	testing.expect(t, size_of(Tenaea_Page0_4096) == 4096, "Page0 must be 4096 B")
	testing.expect(t, size_of(Tenaea_Page1_4096) == 4096, "Page1 must be 4096 B")
	testing.expect(t, size_of(Tenaea_Page2_4096) == 4096, "Page2 must be 4096 B")
	testing.expect(t, size_of(Tenaea_Page3_4096) == 4096, "Page3 must be 4096 B")
	testing.expect(t, size_of(Tenaea_R1_Core_16384) == 16384, "Core must be 16384 B")
	testing.expect(t, align_of(Tenaea_R1_Core_16384) == 64, "Core align must be 64")
	testing.expect(t, size_of(TN1_Episode_Rec_64) == 64, "Rec must be 64 B")
	testing.expect(t, size_of(Question_Seed_16) == 16, "Question_Seed_16 must be 16 B")
	testing.expect(t, TN1_TOTAL_COUNT == 162816, "Total episode count must be 162,816")
	testing.expect(t, TN1_TOTAL_COUNT * 64 == 10420224, "Total bytes must be 10,420,224")

	// Verify Question_Seed_16 CRC seal & tamper rejection
	qs := Question_Seed_16{magic_u16 = 0x5153, encounter_id = 5, missing_dim_tag = 0xE5, failed_hyp_mask = 0x1F, witness_crc32 = 0xDEAD_BEEF}
	tn1_qseed_seal(&qs)
	testing.expect(t, tn1_qseed_verify(&qs), "Sealed Question_Seed_16 must verify")
	qs.missing_dim_tag = 0xE6
	testing.expect(t, !tn1_qseed_verify(&qs), "Tampered Question_Seed_16 must fail")
}

@(test)
test_tn1_gf257_zero_div_and_bm :: proc(t: ^testing.T) {
	lut: [256]u16
	tn1_gf257_init_lut(&lut)
	for k in u16(1) ..= 256 {
		inv := tn1_gf257_inv_lut(&lut, k)
		prod := tn1_gf257_mul(k, inv)
		testing.expect(t, prod == 1, "GF(257) inverse check failed")
	}
	// Clean L=3 recurrence check: seq[t] = 2*seq[t-1] + 3*seq[t-2] + 5*seq[t-3] (mod 257)
	seq: [22]u16
	seq[0] = 7; seq[1] = 11; seq[2] = 19
	for i in 3 ..< 22 {
		v := u32(2) * u32(seq[i - 1]) + u32(3) * u32(seq[i - 2]) + u32(5) * u32(seq[i - 3])
		seq[i] = tn1_gf257_red_u32(v)
	}
	L, C := tn1_bm257(&lut, seq[:], 14)
	testing.expect(t, L == 3, "BM over GF(257) must recover L=3")
	for i in 14 ..< 22 {
		p := r4_pred_step(&C, L, seq[:], i)
		testing.expect(t, p == seq[i], "BM GF(257) 8-step prediction mismatch")
	}
}

@(test)
test_tn1_boot_pack_and_determinism :: proc(t: ^testing.T) {
	pack, err := tn1_load_and_verify_boot_pack(
		"C:/orraea-odin-target/camp-fang-a001/tenaea-r1-seed-pack",
		"C:/orraea-odin-target/camp-fang-a002/tenaea-r1-blueprint-pack",
	)
	testing.expect(t, pack.all_ok && len(err) == 0, err)

	a := make([]TN1_Episode_Rec_64, 512); defer delete(a)
	b := make([]TN1_Episode_Rec_64, 512); defer delete(b)
	tn1_run_r4(a, &pack, 1)
	tn1_run_r4(b, &pack, 8)
	for i in 0 ..< 512 {
		testing.expect(t, a[i] == b[i], "1T vs 8T mismatch in R4")
	}
}
