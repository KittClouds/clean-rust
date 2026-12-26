package ophione_r1

import "core:testing"

@(test)
test_op1_abi_and_mother :: proc(t: ^testing.T) {
	testing.expect(t, size_of(Ophione_Page0_4096) == 4096 && align_of(Ophione_Page0_4096) == 64, "Page0")
	testing.expect(t, size_of(Ophione_Page1_4096) == 4096 && align_of(Ophione_Page1_4096) == 64, "Page1")
	testing.expect(t, size_of(Ophione_Page2_4096) == 4096 && align_of(Ophione_Page2_4096) == 64, "Page2")
	testing.expect(t, size_of(Ophione_Page3_4096) == 4096 && align_of(Ophione_Page3_4096) == 64, "Page3")
	testing.expect(t, size_of(Ophione_R1_Core_16384) == 16384 && align_of(Ophione_R1_Core_16384) == 64, "Core")
	testing.expect(t, size_of(OP1_Episode_Rec_64) == 64 && align_of(OP1_Episode_Rec_64) == 64, "Rec")
	testing.expect(t, size_of(OP1_Question_Seed_16) == 16, "QSeed")
	testing.expect(t, OP1_TOTAL_COUNT == 156160, "Total eps")
	testing.expect(t, OP1_TOTAL_COUNT * 64 == 9994240, "Total bytes")

	qs := OP1_Question_Seed_16{magic_u16 = 0x5153, encounter_id = 5, missing_dim_tag = 0xE7, failed_hyp_mask = 0xFFFF, witness_crc32 = 0xCAFE_BABE}
	op1_qseed_seal(&qs)
	testing.expect(t, op1_qseed_verify(&qs), "QSeed seal")
	qs.missing_dim_tag = 0xE8
	testing.expect(t, !op1_qseed_verify(&qs), "QSeed tamper")
}

@(test)
test_op1_thread_determinism :: proc(t: ^testing.T) {
	mm := op1_make_mother()
	mw := op1_mother_words(&mm)
	a := make([]OP1_Episode_Rec_64, 512); defer delete(a)
	b := make([]OP1_Episode_Rec_64, 512); defer delete(b)
	op1_run_p4(a, &mm, &mw, 1)
	op1_run_p4(b, &mm, &mw, 8)
	for i in 0 ..< 512 {
		testing.expect(t, a[i] == b[i], "1T vs 8T mismatch in P4")
	}
}
