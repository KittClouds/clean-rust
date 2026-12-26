package main

// ============================================================================
// SPECTRE-Ω · Isolated Beyond-Scope v2 Experiment
// Three zero-float, zero-`do`, zero-warm-alloc frontiers:
//   V2-I  : Minimax Active Basis Measurement (Phantomwing-Ω x SPECTRE)
//           over 16 distinct n=2 Real-Clifford states (comp, +, ++, Bell!).
//   V2-II : Recurrent Chronospindle x SPECTRE Temporal Phase Memory
//           (1,024 ticks: hidden phase parity + orthogonal bit via V_Bell^dag,
//           plus Sigma prime-stride Z-dephasing survival sweep!).
//   V2-III: Exact n = 2..16 O(2^n) CPU Scaling Wall & L1/L2 Cache Cliff Scan.
// Strictly isolated from a001 src/. Authority: proposed / Qualification: HOLD.
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import sp "../src"

// Build the 16 distinct canonical n=2 Real-Clifford states:
//   0..3  : |00>, |01>, |10>, |11>
//   4..7  : |0+>, |0->, |1+>, |1->
//   8..11 : |++>, |+->, |-+>, |-->
//   12..15: |Phi+>, |Phi->, |Psi+>, |Psi->
build_16_states :: proc "contextless" () -> [16]sp.Spectre_State_64 {
	st: [16]sp.Spectre_State_64
	for i in 0 ..< 4 { st[i] = sp.sp_init_basis(2, u16(i)) }
	for i in 0 ..< 4 {
		s := sp.sp_init_basis(2, u16(i))
		_ = sp.sp_apply_h(&s, 0)
		st[4 + i] = s
	}
	for i in 0 ..< 4 {
		s := sp.sp_init_basis(2, u16(i))
		_ = sp.sp_apply_h(&s, 0)
		_ = sp.sp_apply_h(&s, 1)
		st[8 + i] = s
	}
	for i in 0 ..< 4 {
		st[12 + i] = sp.sp_prepare_bell(u8(i))
	}
	return st
}

// 5 candidate measurement bases: 0=Z (I), 1=H0, 2=H1, 3=H0oH1, 4=V_Bell^dag (H0oCX01)
apply_basis :: proc "contextless" (s: ^sp.Spectre_State_64, basis: int) {
	switch basis {
	case 0: // Z-basis
	case 1: _ = sp.sp_apply_h(s, 0)
	case 2: _ = sp.sp_apply_h(s, 1)
	case 3: _ = sp.sp_apply_h(s, 0); _ = sp.sp_apply_h(s, 1)
	case 4: _ = sp.sp_apply_cx(s, 0, 1); _ = sp.sp_apply_h(s, 0)
	}
}

// Support mask (4 bits: which Z outcomes y in 0..3 have nonzero probability |amp[y]|^2 > 0!)
support_mask_after_basis :: proc "contextless" (s: sp.Spectre_State_64, basis: int) -> u8 {
	tmp := s
	apply_basis(&tmp, basis)
	m: u8 = 0
	for y in 0 ..< 4 {
		if tmp.amp[y] != 0 { m |= u8(1) << u8(y) }
	}
	return m
}

// Sample an exact Born outcome y in 0..3 for state s under basis b using deterministic PRNG.
sample_outcome :: proc "contextless" (s: sp.Spectre_State_64, basis: int, rng: ^sp.SP_Test_Rng) -> u8 {
	tmp := s
	apply_basis(&tmp, basis)
	tot := u64(1) << u64(tmp.p2_norm)
	pick := sp.sp_trng_u64(rng) % tot
	cum: u64 = 0
	for y in 0 ..< 4 {
		a := i64(tmp.amp[y])
		cum += u64(a * a)
		if cum > pick { return u8(y) }
	}
	return 3
}

// V2-I: Multi-copy active hypothesis identification over 16 Real-Clifford states.
// Fresh copy per shot (isolates basis-selection minimax entropy cleanly!).
run_v2_minimax_basis :: proc "contextless" () -> (unique_ok: [3]int, mean_survivors_x100: [3]int, total_trials: int) {
	states := build_16_states()
	N_TRIALS :: 16 * 32 // 512 trials (32 per hidden state!)
	total_trials = N_TRIALS
	surv_sum: [3]int
	for pol in 0 ..< 3 { // 0=Z_only, 1=random_basis, 2=minimax_basis
		rng := sp.sp_trng_seed(u64(5100000 + pol * 1000))
		for tr in 0 ..< N_TRIALS {
			h_true := tr & 15
			alive: [16]bool
			for i in 0 ..< 16 { alive[i] = true }
			for _ in 0 ..< 3 { // 3 measurement shots on fresh copies!
				basis := 0
				if pol == 1 {
					basis = sp.sp_trng_range(&rng, 5)
				} else if pol == 2 {
					// Minimax: pick basis minimizing worst-case surviving bucket size!
					best_wc := 999
					best_b := 0
					for b in 0 ..< 5 {
						wc := 0
						for y in 0 ..< 4 {
							bit := u8(1) << u8(y)
							cnt := 0
							for i in 0 ..< 16 {
								if alive[i] && (support_mask_after_basis(states[i], b) & bit) != 0 {
									cnt += 1
								}
							}
							if cnt > wc { wc = cnt }
						}
						if wc < best_wc { best_wc = wc; best_b = b }
					}
					basis = best_b
				}
				y := sample_outcome(states[h_true], basis, &rng)
				bit := u8(1) << y
				for i in 0 ..< 16 {
					if alive[i] && (support_mask_after_basis(states[i], basis) & bit) == 0 {
						alive[i] = false
					}
				}
			}
			scnt := 0
			for i in 0 ..< 16 { if alive[i] { scnt += 1 } }
			surv_sum[pol] += scnt
			if scnt == 1 && alive[h_true] { unique_ok[pol] += 1 }
		}
		mean_survivors_x100[pol] = (surv_sum[pol] * 100) / N_TRIALS
	}
	return unique_ok, mean_survivors_x100, total_trials
}

// V2-II: Recurrent Chronospindle x SPECTRE Temporal Phase Memory (1,024 ticks!).
// Encodes running XOR parity of bit s_t into Bell relative phase (Z_0) and b_t into bit flip (X_1).
run_v2_phase_memory :: proc "contextless" (gamma_q8: u8) -> (vbell_ok: int, z_ok: int, both_ok: int, norm_viols: u32) {
	N_TICKS :: 1024
	rng := sp.sp_trng_seed(5200000 + u64(gamma_q8))
	s := sp.sp_prepare_bell(0) // |Phi+>
	s.carry[0] = 0
	s.carry[1] = 73
	phase_parity: u8 = 0
	bit_parity: u8 = 0

	for t in 0 ..< N_TICKS {
		st := u8(sp.sp_trng_range(&rng, 2))
		bt := u8(sp.sp_trng_range(&rng, 2))
		if st == 1 { _ = sp.sp_apply_z(&s, 0); phase_parity ~= 1 }
		if bt == 1 { _ = sp.sp_apply_x(&s, 1); bit_parity ~= 1 }

		// Reality Sigma prime-stride Z-dephasing (EXACT unitary Z_0 on carry overflow, 0 norm viols!).
		if gamma_q8 > 0 {
			acc := u16(s.carry[0]) + u16(gamma_q8)
			if acc >= 256 { _ = sp.sp_apply_z(&s, 0) }
			s.carry[0] = u8(acc & 255)
		}
		if !sp.sp_check_norm(&s) { norm_viols += 1 }

		// Non-destructive readout probe via copy (exact clone in 64 B register!), comparing V_Bell^dag vs Z-only!
		probe := s
		got, exact0 := sp.sp_readout_bell(&probe)
		// Expected Bell index: bit1 = bit_parity (Psi vs Phi), bit0 = phase_parity (- vs +)!
		exp_idx := u16((bit_parity << 1) | phase_parity)
		if exact0 && (got & 1) == u16(phase_parity) { vbell_ok += 1 }
		if exact0 && got == exp_idx { both_ok += 1 }

		// Z-only probe is blind to relative phase (always predicts phase_parity = 0!).
		if phase_parity == 0 { z_ok += 1 }
		_ = t
	}
	return vbell_ok, z_ok, both_ok, norm_viols
}

// V2-III: Exact n = 2..16 O(2^n) CPU scaling wall benchmark (pure integer i32 butterfly!).
bench_scale_n :: proc(n: u32, n_gates: int) -> (ns_per_h: u64, state_bytes: u64) {
	dim := 1 << n
	buf := make([]i32, dim); defer delete(buf)
	buf[0] = 1
	step := 1
	t0 := time.now()
	for g in 0 ..< n_gates {
		step = 1 << (u32(g) % n)
		for i := 0; i < dim; i += 2 * step {
			for j in i ..< (i + step) {
				u := buf[j]
				v := buf[j + step]
				buf[j] = u + v
				buf[j + step] = u - v
			}
		}
		// Keep bounded every 2 gates via right-shift (timing kernel only, NOT quantum norm experiment!)
		if (g & 1) == 1 {
			for i in 0 ..< dim { buf[i] >>= 1 }
		}
	}
	el := u64(time.duration_nanoseconds(time.since(t0)))
	if buf[0] == 123456789 { fmt.println("never") }
	return el / u64(n_gates), u64(dim * 2) // 2 B/amp for i16 Spectre footprint
}

main :: proc() {
	out_dir := "C:\\orraea-odin-target\\spectre\\v2"
	if len(os.args) >= 2 { out_dir = os.args[1] }
	_ = os.make_directory_all(out_dir)

	u_ok, m_surv, n_tot := run_v2_minimax_basis()
	pm0_vb, pm0_z, pm0_both, pm0_nv := run_v2_phase_memory(0)
	pm32_vb, _, _, pm32_nv := run_v2_phase_memory(32)
	pm128_vb, _, _, pm128_nv := run_v2_phase_memory(128)

	// Deterministic functional receipt (NO timing!)
	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	fmt.sbprintln(&sb, "{")
	fmt.sbprintln(&sb, "  \"experiment\": \"spectre-omega-v2\",")
	fmt.sbprintfln(&sb, "  \"v2_i_minimax_basis\": {{\"trials\": %d, \"unique_ok\": [%d, %d, %d], \"mean_surv_x100\": [%d, %d, %d]}},",
		n_tot, u_ok[0], u_ok[1], u_ok[2], m_surv[0], m_surv[1], m_surv[2])
	fmt.sbprintfln(&sb, "  \"v2_ii_phase_memory\": {{\"ticks\": 1024, \"g0_vbell_phase\": %d, \"g0_z_only_phase\": %d, \"g0_both_exact\": %d, \"g0_norm_viols\": %d, \"g32_vbell_phase\": %d, \"g32_norm_viols\": %d, \"g128_vbell_phase\": %d, \"g128_norm_viols\": %d}}",
		pm0_vb, pm0_z, pm0_both, pm0_nv, pm32_vb, pm32_nv, pm128_vb, pm128_nv)
	fmt.sbprintln(&sb, "}")
	if os.write_entire_file(fmt.tprintf("%s\\SP-V2-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb)) != nil { os.exit(2) }

	// Separate CPU scaling sidecar: n = 2, 3, 4, 6, 8, 10, 12, 14, 16!
	NS := [9]u32{2, 3, 4, 6, 8, 10, 12, 14, 16}
	GATES := [9]int{200000, 100000, 50000, 20000, 10000, 2000, 500, 200, 50}
	tsb := strings.builder_make(); defer strings.builder_destroy(&tsb)
	fmt.sbprintln(&tsb, "{")
	for i in 0 ..< 9 {
		ns, bytes := bench_scale_n(NS[i], GATES[i])
		cm := "," if i < 8 else ""
		fmt.sbprintfln(&tsb, "  \"n%d\": {{\"bytes_i16\": %d, \"ns_per_h\": %d}}%s", NS[i], bytes, ns, cm)
	}
	fmt.sbprintln(&tsb, "}")
	_ = os.write_entire_file(fmt.tprintf("%s\\SP-V2-SCALING-SIDECAR.json", out_dir), transmute([]u8)strings.to_string(tsb))

	fmt.printfln("SP_V2_OK minimax=%d/%d/%d phase_g0=%d/%d norm_viols=%d",
		u_ok[0], u_ok[1], u_ok[2], pm0_vb, pm0_z, pm0_nv + pm32_nv + pm128_nv)
}
