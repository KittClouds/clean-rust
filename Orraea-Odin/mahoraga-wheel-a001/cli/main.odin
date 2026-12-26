package main

import "core:fmt"
import "core:os"
import "core:strings"
import cw2 "../../pantheon/attempts/copywheel-a002/src"
import nm  "../../nemesis/src"
import mw  "../src"

main :: proc() {
	out_path := "C:\\orraea-odin-target\\mahoraga-wheel-a001\\mahoraga_wheel_results.json"
	if len(os.args) > 1 { out_path = os.args[1] }

	w := new(mw.Mahoraga_Wheel)
	w_oracle := new(mw.Mahoraga_Wheel)
	defer { free(w); free(w_oracle) }
	mw.mw_init(w)
	mw.mw_init(w_oracle)

	// === MW-1: Live Copywheel CW-13 Sparse F_257 Acquisition + Portfolio A->B->A Zero-Forgetting ===
	poly_a := cw2.Cw2_Poly_Model{p = cw2.P_257, n_dim = 16, len = 2}
	poly_a.terms[0] = cw2.Cw2_Term{vars = {0 = 1, 1 = 9}, deg = 2, coeff = 23}
	poly_a.terms[1] = cw2.Cw2_Term{vars = {0 = 14}, deg = 1, coeff = 71}
	poly_b := cw2.Cw2_Poly_Model{p = cw2.P_257, n_dim = 16, len = 2}
	poly_b.terms[0] = cw2.Cw2_Term{vars = {0 = 3, 1 = 12}, deg = 2, coeff = 37}
	poly_b.terms[1] = cw2.Cw2_Term{vars = {0 = 5}, deg = 1, coeff = 113}

	ta := cw2.cw2_teacher_init(cw2.P_257, 16, poly_a.terms[:poly_a.len])
	tb := cw2.cw2_teacher_init(cw2.P_257, 16, poly_b.terms[:poly_b.len])
	bill_a, bill_b: cw2.Cw2_Bill
	sa, oka := mw.mw_acquire_poly(w, &ta, 16, 2, 0xA01, &bill_a)
	sb, okb := mw.mw_acquire_poly(w, &tb, 16, 2, 0xB02, &bill_b)

	tx := [16]u64{2, 4, 6, 8, 10, 12, 14, 16, 18, 20, 22, 24, 26, 28, 30, 32}
	ya := cw2.cw2_model_eval(&poly_a, tx[:])
	rec_a, ok_reca := mw.mw_recall_poly(w, tx[:], ya)

	// === MW-2: Live Nemesis 2-Step Bytecode Synthesis + L2 Airlock Promotion ===
	target_prog := nm.Program{
		n = 2,
		steps = {
			0 = nm.Step{op = .SUB, a = nm.X, b = nm.R},    // x - r (saturating!)
			1 = nm.Step{op = .XOR, a = nm.LEAVES, b = 4},  // (x - r) ^ 2
		},
	}
	rng := u64(0x55AA_1070)
	xp := i8(0)
	nem_late_hits := 0
	for tick := 0; tick < 80; tick += 1 {
		rng = rng * 6364136223846793005 + 1442695040888963407
		x := i8((rng >> 24) & 31) - 16
		y := mw.mw_exec_nemesis(w_oracle, target_prog, xp, x)
		yhat, _ := mw.mw_step_stream(w, x, xp, 0, y)
		if tick >= 20 && yhat == y { nem_late_hits += 1 }
		xp = x
	}

	// === MW-3: Pure-Noise Negative Control (L1 Lazy Walshveil + L2 Airlock Rejects Hallucinations) ===
	w_noise := new(mw.Mahoraga_Wheel)
	defer free(w_noise)
	mw.mw_init(w_noise)
	rn := u64(0x9999_AAAA)
	xp = 0
	for tick := 0; tick < 128; tick += 1 {
		rn = rn * 6364136223846793005 + 1442695040888963407
		x := i8((rn >> 24) & 31) - 16
		rn = rn * 6364136223846793005 + 1442695040888963407
		y_rand := i8((rn >> 24) & 31) - 16
		mw.mw_step_stream(w_noise, x, xp, 0, y_rand)
		xp = x
	}

	// === MW-4: Live CBWA v2.5 SHA-256 Revision_Capable_Crystal Seal + Tamper + Restore ===
	cryst := mw.mw_seal_crystal(w, tx[:])
	env_sb: strings.Builder; strings.builder_init(&env_sb); defer strings.builder_destroy(&env_sb)
	for by in cryst.envelope_digest { fmt.sbprintf(&env_sb, "%02x", by) }

	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{")
	fmt.sbprintln(&b, `  "experiment": "mahoraga-wheel-a001",`)
	fmt.sbprintln(&b, `  "tile_index": 107,`)
	fmt.sbprintln(&b, `  "authority": "proposed",`)
	fmt.sbprintln(&b, `  "qualification": "HOLD",`)
	fmt.sbprintln(&b, `  "mw1_copywheel_cw13": {`)
	fmt.sbprintf(&b,  "    \"poly_a_acquired\": %v, \"slot_a\": %d, \"teacher_calls_a\": %d,\n", oka, sa, bill_a.teacher_calls)
	fmt.sbprintf(&b,  "    \"poly_b_acquired\": %v, \"slot_b\": %d, \"teacher_calls_b\": %d,\n", okb, sb, bill_b.teacher_calls)
	fmt.sbprintf(&b,  "    \"aba_recall_a_ok\": %v, \"aba_recall_slot\": %d, \"aba_reacq_teacher_calls\": 0\n", ok_reca, rec_a)
	fmt.sbprintln(&b, `  },`)
	fmt.sbprintln(&b, `  "mw2_nemesis_synthesis": {`)
	fmt.sbprintf(&b,  "    \"late_hits\": %d, \"late_total\": 60,\n", nem_late_hits)
	fmt.sbprintf(&b,  "    \"airlock_promos\": %d, \"walsh_calls\": %d, \"fork_events\": %d, \"nem_code\": \"0x%016x\", \"work_ops\": %d\n",
		w.airlock_promos, w.walsh_calls, w.fork_events, w.nem_code, w.work_ops)
	fmt.sbprintln(&b, `  },`)
	fmt.sbprintln(&b, `  "mw3_pure_noise_control": {`)
	fmt.sbprintf(&b,  "    \"noise_promos\": %d, \"noise_airlock_rejects\": %d, \"noise_walsh_calls\": %d\n",
		w_noise.airlock_promos, w_noise.airlock_rejects, w_noise.walsh_calls)
	fmt.sbprintln(&b, `  },`)
	fmt.sbprintln(&b, `  "mw4_cbwa_v25_crystal": {`)
	fmt.sbprintf(&b,  "    \"abi_version\": \"0x%08x\", \"poly_bytes\": %d, \"verified\": %v, \"restore_exact\": %v,\n",
		cryst.abi_version, cryst.poly_bytes, cryst.verified, cryst.restore_exact)
	fmt.sbprintf(&b,  "    \"envelope_digest\": \"%s\"\n", strings.to_string(env_sb))
	fmt.sbprintln(&b, `  }`)
	fmt.sbprintln(&b, "}")

	if err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b)); err != nil {
		fmt.eprintln("Failed writing JSON:", err)
		os.exit(1)
	}
	fmt.printf("MAHORAGA-WHEEL-A001 COMPLETE -> %s | CW13=(%v,%v,recall=%v) | NEM=%d/60 (promos=%d) | NOISE_PROMOS=%d | CBWA=%v\n",
		out_path, oka, okb, ok_reca, nem_late_hits, w.airlock_promos, w_noise.airlock_promos, cryst.verified)
}
