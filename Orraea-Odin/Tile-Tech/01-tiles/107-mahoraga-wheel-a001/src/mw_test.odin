package mahoraga_wheel

import "core:testing"
import cw2 "../../pantheon/attempts/copywheel-a002/src"
import nm  "../../nemesis/src"

@(test)
test_mahoraga_wheel_live_five_donors :: proc(t: ^testing.T) {
	w := new(Mahoraga_Wheel)
	defer free(w)
	mw_init(w)

	// 1. Live Copywheel CW-13 sparse F_257 polynomial acquisition + portfolio recall
	true_a := cw2.Cw2_Poly_Model{p = cw2.P_257, n_dim = 16, len = 2}
	true_a.terms[0] = cw2.Cw2_Term{vars = {0 = 2, 1 = 7}, deg = 2, coeff = 19}
	true_a.terms[1] = cw2.Cw2_Term{vars = {0 = 11}, deg = 1, coeff = 43}
	teacher_a := cw2.cw2_teacher_init(cw2.P_257, 16, true_a.terms[:true_a.len])

	bill: cw2.Cw2_Bill
	slot_a, ok_a := mw_acquire_poly(w, &teacher_a, 16, 2, 0x101, &bill)
	testing.expect(t, ok_a && slot_a == 0, "live cw2_acquire_cw13 must recover sparse F_257 polynomial")

	tx := [16]u64{3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37, 41, 43, 47, 53, 59}
	ya := cw2.cw2_model_eval(&true_a, tx[:])
	rec_slot, rec_ok := mw_recall_poly(w, tx[:], ya)
	testing.expect(t, rec_ok && rec_slot == 0, "teacher-free portfolio recall must match acquired law")

	// 2. Live Nemesis 2-step Program synthesis + L2 Prequential Airlock promotion + L1 Walshveil
	target_prog := nm.Program{
		n = 2,
		steps = {
			0 = nm.Step{op = .XOR, a = nm.X, b = 4},     // x ^ 2
			1 = nm.Step{op = .ADD, a = nm.LEAVES, b = 3}, // (x ^ 2) + 1
		},
	}
	w_tmp := new(Mahoraga_Wheel)
	defer free(w_tmp)
	mw_init(w_tmp)

	hits_late := 0
	rng := u64(0xDEAD_BEEF)
	xp := i8(0)
	for tick := 0; tick < 64; tick += 1 {
		rng = rng * 6364136223846793005 + 1442695040888963407
		x := i8((rng >> 24) & 31) - 16
		y := mw_exec_nemesis(w_tmp, target_prog, xp, x)
		yhat, _ := mw_step_stream(w, x, xp, u32(tick & 1), y)
		if tick >= 24 && yhat == y { hits_late += 1 }
		xp = x
	}
	testing.expect(t, w.airlock_promos >= 1, "L2 airlock must promote genuine synthesized Nemesis program")
	testing.expect(t, hits_late >= 36, "synthesized live nm.Program must predict >= 36/40 late ticks")

	// 3. Live CBWA v2.5 SHA-256 Revision_Capable_Crystal seal + tamper + broken-chain + restore!
	cryst := mw_seal_crystal(w, tx[:])
	testing.expect(t, cryst.verified, "live CBWA v2.5 crystal seal/verify/tamper/broken/restore must pass")
}
