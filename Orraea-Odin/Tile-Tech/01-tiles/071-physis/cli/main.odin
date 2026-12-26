package main

// PHYSIS a001 CLI Runner (Tag: Tempest)
// Emits deterministic physis_run_raw.json + cold binary snapshot write/verify/corrupt.
// Zero floats, zero `do`.

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import ph "../src"
import pc "../cold"

hex32 :: proc(d: [32]u8) -> (out: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0..<32 {
		out[i * 2]     = alpha[d[i] >> 4]
		out[i * 2 + 1] = alpha[d[i] & 0xF]
	}
	return out
}

main :: proc() {
	out_dir := ""
	cold_path := ""
	cold_write := false
	cold_verify := false
	cold_corrupt := false
	for i := 1; i < len(os.args); i += 1 {
		a := os.args[i]
		if a == "--out-dir" && i + 1 < len(os.args) {
			i += 1; out_dir = os.args[i]
		} else if a == "--cold-file" && i + 1 < len(os.args) {
			i += 1; cold_path = os.args[i]
		} else if a == "--cold-write" {
			cold_write = true
		} else if a == "--cold-verify" {
			cold_verify = true
		} else if a == "--cold-corrupt-verify" {
			cold_corrupt = true
		}
	}

	if out_dir == "" && !cold_write && !cold_verify && !cold_corrupt {
		fmt.eprintln("ERR: --out-dir or --cold-file flags required")
		os.exit(2)
	}

	ch := ph.ph_chain_init()
	receipts: [8]ph.Physis_Receipt_64
	rc := 0

	t0 := time.now()

	// PH-G1: 1,000-layer Clifford + 50/50 (T_odd * H)^40
	cv := [2]ph.Octava{ph.OCT_ONE, ph.OCT_ZERO}
	csde: i32 = 0
	max_sde: i32 = 0
	max_c: i64 = 0
	for _ in 0..<1000 {
		csde = ph.bs_hadamard(&cv, csde)
		cv[1] = ph.oct_mul_i(cv[1])
		if csde > max_sde { max_sde = csde }
		mc := ph.oct_max_abs_coeff(cv[:])
		if mc > max_c { max_c = mc }
	}
	t_odd_pass := 0
	for seed in 0..<50 {
		r := u64(0x7040 + seed)
		nv := [2]ph.Octava{ph.OCT_ONE, ph.OCT_ZERO}
		nsde: i32 = 0
		for _ in 0..<40 {
			nsde = ph.bs_hadamard(&nv, nsde)
			odd_r := int(((ph.ph_sm64_next(&r) & 3) << 1) | 1)
			nv[1] = ph.oct_mul_z_pow(nv[1], odd_r)
		}
		st, _, _ := ph.check_state_admissible(nv[:], nsde)
		if st == .OK_REVERSIBLE { t_odd_pass += 1 }
	}
	receipts[rc] = ph.ph_receipt_emit(&ch, .OCTAVA, .OK_REVERSIBLE, u64(t_odd_pass), u64(max_c), 1, 0, max_sde, 1000)
	rc += 1

	// PH-G2: Closed 8x8 BBM & HPP 32-tick loops
	bbm := ph.run_closed_lattice_loop(&ph.BBM_LUT)
	hpp := ph.run_closed_lattice_loop(&ph.HPP_LUT)
	receipts[rc] = ph.ph_receipt_emit(&ch, .RESERVOIR, .OK_REVERSIBLE, u64(bbm.init_mass), u64(bbm.erased_sink_lost_mass), i64(bbm.absorbed_into_sink), i64(bbm.obs_tape_clicks), 0, 32)
	rc += 1
	receipts[rc] = ph.ph_receipt_emit(&ch, .RESERVOIR, .OK_REVERSIBLE, u64(hpp.init_mass), u64(hpp.erased_sink_lost_mass), i64(hpp.absorbed_into_sink), i64(hpp.obs_tape_clicks), 0, 32)
	rc += 1

	// PH-G3: EV, Zeno 4-cycle, HOM, Born 65,536-shot r=1 and 8-slit (0,1)
	ev_d0, ev_d1, ev_abs, ev_den := ph.ev_sensor(true)
	z0u, z0v, _, _, zau, zav, zden := ph.zeno_4cycle(true)
	zo0, _, zo1, _, _, _, zod := ph.zeno_4cycle(false)
	hb0, hc0, hd0, hok0 := ph.hom_outcome(0)
	hb1, hc1, hd1, hok1 := ph.hom_outcome(1)
	hb2, hc2, hd2, hok2 := ph.hom_outcome(2)
	wd0c, wd0d := ph.hom_witness_dip(0)
	wd1c, wd1d := ph.hom_witness_dip(1)
	wd2c, wd2d := ph.hom_witness_dip(2)
	receipts[rc] = ph.ph_receipt_emit(&ch, .INTERFERENCE, .OK_REVERSIBLE, u64(zden), u64(zau), z0u, z0v, 6, 4)
	rc += 1

	// 65,536-shot Born r=1 MZ
	mz_r1 := [2]ph.Octava{ph.OCT_ONE, ph.OCT_ZERO}
	ms1 := ph.bs_hadamard(&mz_r1, 0)
	mz_r1[1] = ph.oct_mul_z(mz_r1[1])
	ms1 = ph.bs_hadamard(&mz_r1, ms1)
	mz_r1_u, mz_r1_v := ph.oct_norm_sq(mz_r1[0])
	mz_r1_den := i64(1) << uint(ms1)
	rng := u64(0xB074_0001)
	mz_r1_hits0 := 0
	for _ in 0..<65536 {
		if ph.born_sample_exact(mz_r1[:], ms1, ph.ph_sm64_next(&rng)) == 0 {
			mz_r1_hits0 += 1
		}
	}

	// 65,536-shot Born 8-slit DFT-8 (mask = 0b00000011 -> ports 0, 1)
	sl8: [8]ph.Octava
	sl8_sde, _ := ph.slit_diffraction_dft8(0x03, &sl8)
	sl8_counts: [8]int
	for _ in 0..<65536 {
		bin := ph.born_sample_exact(sl8[:], sl8_sde, ph.ph_sm64_next(&rng))
		sl8_counts[bin] += 1
	}
	sl8_u: [8]i64
	sl8_v: [8]i64
	for k in 0..<8 {
		sl8_u[k], sl8_v[k] = ph.oct_norm_sq(sl8[k])
	}

	// PH-G4: Synthesis 3/4, 1/3 Pareto, fault blind spot, 200/200 1-bit flips
	amp34, sde34, u34, v34, den34 := ph.synth_exact_3_4()
	p13_sde, p13_u, p13_v, p13_ok := ph.synth_one_third_pareto_ok(6)
	ao, af, od0, fd0, pd := ph.phase_flip_blind_spot()
	flip_caught := 0
	orig2 := [2]ph.Octava{ph.OCT_ONE, ph.OCT_ONE}
	for i in 0..<200 {
		fv := orig2
		fsde: i32 = 1
		if (i & 1) == 0 {
			fv[i & 1][((i >> 1) & 3)] ~= 1
		} else {
			fsde = 2
		}
		st, _, _ := ph.check_state_admissible(fv[:], fsde)
		if st != .OK_REVERSIBLE { flip_caught += 1 }
	}
	receipts[rc] = ph.ph_receipt_emit(&ch, .INTERFERENCE, .OK_REVERSIBLE, u64(flip_caught), u64(p13_sde), u34, v34, sde34, 200)
	rc += 1

	// PH-G5: Decoherence, Eraser, Observer Boundary
	dec := ph.run_decoherence_suite()
	receipts[rc] = ph.ph_receipt_emit(&ch, .DECOHERENCE, .OK_REVERSIBLE, 1 if dec.all_ok else 0, 0, 1, 0, 2, 5)
	rc += 1

	// PH-G6: LHV, Auditor, Causal Cone, Exact Singlet CHSH + 65,536-shot Born
	lhv_mx, lhv_p2, lhv_n2 := ph.lhv_exhaustive_16()
	aud_c := ph.audit_chsh_contract(1000, 0, 1, 0, false)
	aud_b := ph.audit_chsh_contract(1000, 10, 0, 0, false)
	aud_s := ph.audit_chsh_contract(1000, 0, 0, 1, false)
	cc5 := ph.causal_cone_reached(2, 2, 10, 10, 5)
	cc7 := ph.causal_cone_reached(2, 2, 10, 10, 7)
	chsh := ph.run_singlet_chsh()
	receipts[rc] = ph.ph_receipt_emit(&ch, .CORRELATION, .OK_JOINT_SIM, u64(chsh.s_emp_num), u64(chsh.s_den), chsh.s_u, chsh.s_v, 1, 65536)
	rc += 1

	// Also test explicit refusal receipt for overflow sde=62
	ref_v := [1]ph.Octava{ph.OCT_ONE}
	st62, _, _ := ph.check_state_admissible(ref_v[:], 62)
	receipts[rc] = ph.ph_receipt_emit(&ch, .OCTAVA, st62, 62, 0, 0, 0, 62, 1)
	rc += 1

	elapsed_ms := i64(time.duration_milliseconds(time.since(t0)))

	if cold_write {
		ok, dig, nb := pc.cold_write_snapshot(cold_path, ph.PHYSIS_SEED0, receipts[:rc])
		if !ok { fmt.eprintln("COLD_WRITE_FAIL"); os.exit(1) }
		dh := hex32(dig)
		fmt.printf("COLD_WRITE_OK records=%d bytes=%d final_root=0x%016x sha256=%s\n", rc, nb, ch.root, string(dh[:]))
		return
	}
	if cold_verify {
		vr := pc.cold_verify_snapshot(cold_path, ph.PHYSIS_SEED0)
		if !vr.ok { fmt.eprintln("COLD_VERIFY_FAIL"); os.exit(1) }
		dh := hex32(vr.digest)
		fmt.printf("COLD_VERIFY_OK records=%d sha_ok=%v chain_ok=%v final_root=0x%016x sha256=%s\n", vr.record_count, vr.sha_ok, vr.chain_ok, vr.final_root, string(dh[:]))
		return
	}
	if cold_corrupt {
		vr := pc.cold_verify_snapshot(cold_path, ph.PHYSIS_SEED0)
		if vr.ok { fmt.eprintln("COLD_CORRUPT_FAIL_ACCEPTED"); os.exit(1) }
		fmt.printf("COLD_CORRUPT_REFUSED_OK sha_ok=%v chain_ok=%v\n", vr.sha_ok, vr.chain_ok)
		return
	}

	_ = os.make_directory_all(out_dir)

	// Emit strictly deterministic physis_run_raw.json (ZERO wall-clock fields!)
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	fmt.sbprint(&b, "{\n")
	fmt.sbprint(&b, "  \"schema\": \"physis-a001-run-raw-v1\",\n")
	fmt.sbprint(&b, "  \"authority\": \"proposed\",\n")
	fmt.sbprint(&b, "  \"qualification\": \"HOLD\",\n")
	fmt.sbprint(&b, "  \"classical_exact_integer_only\": true,\n")
	fmt.sbprintf(&b, "  \"receipt_bytes\": %d,\n", size_of(ph.Physis_Receipt_64))
	fmt.sbprintf(&b, "  \"receipt_count\": %d,\n", rc)
	fmt.sbprintf(&b, "  \"final_origin_root\": \"0x%016x\",\n", ch.root)
	fmt.sbprintf(&b, "  \"clifford_1000_max_sde\": %d,\n", max_sde)
	fmt.sbprintf(&b, "  \"clifford_1000_max_coeff\": %d,\n", max_c)
	fmt.sbprintf(&b, "  \"t_odd_40_pass\": %d,\n", t_odd_pass)
	fmt.sbprintf(&b, "  \"bbm_mass_viols\": %d,\n", bbm.mass_violations)
	fmt.sbprintf(&b, "  \"bbm_full_rev_ok\": %v,\n", bbm.complete_system_rev_ok)
	fmt.sbprintf(&b, "  \"bbm_erased_sink_lost\": %d,\n", bbm.erased_sink_lost_mass)
	fmt.sbprintf(&b, "  \"hpp_mass_viols\": %d,\n", hpp.mass_violations)
	fmt.sbprintf(&b, "  \"hpp_full_rev_ok\": %v,\n", hpp.complete_system_rev_ok)
	fmt.sbprintf(&b, "  \"hpp_erased_sink_lost\": %d,\n", hpp.erased_sink_lost_mass)
	fmt.sbprintf(&b, "  \"ev_blocked\": [%d, %d, %d, %d],\n", ev_d0, ev_d1, ev_abs, ev_den)
	fmt.sbprintf(&b, "  \"zeno_open\": [%d, %d, %d],\n", zo0, zo1, zod)
	fmt.sbprintf(&b, "  \"zeno_blocked\": [%d, %d, %d, %d, %d],\n", z0u, z0v, zau, zav, zden)
	fmt.sbprintf(&b, "  \"hom_dist\": [%d, %d, %d, %v],\n", hb0, hc0, hd0, hok0)
	fmt.sbprintf(&b, "  \"hom_boson\": [%d, %d, %d, %v],\n", hb1, hc1, hd1, hok1)
	fmt.sbprintf(&b, "  \"hom_fermion\": [%d, %d, %d, %v],\n", hb2, hc2, hd2, hok2)
	fmt.sbprintf(&b, "  \"hom_dip_0\": [%d, %d],\n", wd0c, wd0d)
	fmt.sbprintf(&b, "  \"hom_dip_1\": [%d, %d],\n", wd1c, wd1d)
	fmt.sbprintf(&b, "  \"hom_dip_2\": [%d, %d],\n", wd2c, wd2d)
	fmt.sbprintf(&b, "  \"born_mz_r1_65536\": [%d, %d, %d, %d],\n", mz_r1_hits0, mz_r1_u, mz_r1_v, mz_r1_den)
	fmt.sbprintf(&b, "  \"born_8slit_counts\": [%d, %d, %d, %d, %d, %d, %d, %d],\n",
		sl8_counts[0], sl8_counts[1], sl8_counts[2], sl8_counts[3],
		sl8_counts[4], sl8_counts[5], sl8_counts[6], sl8_counts[7])
	fmt.sbprintf(&b, "  \"born_8slit_den\": %d,\n", i64(1) << uint(sl8_sde))
	fmt.sbprintf(&b, "  \"born_8slit_u\": [%d, %d, %d, %d, %d, %d, %d, %d],\n",
		sl8_u[0], sl8_u[1], sl8_u[2], sl8_u[3], sl8_u[4], sl8_u[5], sl8_u[6], sl8_u[7])
	fmt.sbprintf(&b, "  \"born_8slit_v\": [%d, %d, %d, %d, %d, %d, %d, %d],\n",
		sl8_v[0], sl8_v[1], sl8_v[2], sl8_v[3], sl8_v[4], sl8_v[5], sl8_v[6], sl8_v[7])
	fmt.sbprintf(&b, "  \"synth_3_4\": [%d, %d, %d, %d, %d, %d, %d, %d],\n", amp34[0], amp34[1], amp34[2], amp34[3], sde34, u34, v34, den34)
	fmt.sbprintf(&b, "  \"synth_1_3_pareto\": [%d, %d, %d, %v],\n", p13_sde, p13_u, p13_v, p13_ok)
	fmt.sbprintf(&b, "  \"phase_flip_blind\": [%d, %d, %d, %d, %d],\n", int(ao), int(af), od0, fd0, pd)
	fmt.sbprintf(&b, "  \"bit_flips_caught\": %d,\n", flip_caught)
	fmt.sbprintf(&b, "  \"decoherence_all_ok\": %v,\n", dec.all_ok)
	fmt.sbprintf(&b, "  \"lhv_16\": [%d, %d, %d],\n", lhv_mx, lhv_p2, lhv_n2)
	fmt.sbprintf(&b, "  \"auditor_refusals\": [%d, %d, %d],\n", int(aud_c), int(aud_b), int(aud_s))
	fmt.sbprintf(&b, "  \"causal_cone_t5_t7\": [%v, %v],\n", cc5, cc7)
	fmt.sbprintf(&b, "  \"chsh_exact\": [%d, %d, %d],\n", chsh.s_u, chsh.s_v, chsh.s_den)
	fmt.sbprintf(&b, "  \"chsh_no_sig_ok\": %v,\n", chsh.no_sig_ok)
	fmt.sbprintf(&b, "  \"chsh_emp_num\": %d,\n", chsh.s_emp_num)
	fmt.sbprintf(&b, "  \"chsh_alice_a0\": [%d, %d, %d, %d]\n",
		chsh.alice_a0_counts[0], chsh.alice_a0_counts[1], chsh.alice_a0_counts[2], chsh.alice_a0_counts[3])
	fmt.sbprint(&b, "}\n")

	raw_path := fmt.tprintf("%s\\physis_run_raw.json", out_dir)
	if os.write_entire_file(raw_path, transmute([]u8)strings.to_string(b)) != nil { os.exit(1) }

	fmt.printf("PHYSIS_RUN_OK receipts=%d elapsed_ms=%d root=0x%016x\n", rc, elapsed_ms, ch.root)
}
