package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import any "../src"

rng_next :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x ~= x >> 12
	x ~= x << 25
	x ~= x >> 27
	s^ = x
	return x * 2685821657736338717
}

main :: proc() {
	out_path := `C:\orraea-odin-target\anyonica-a001\anyonica_a001_run1.json`
	if len(os.args) >= 2 { out_path = os.args[1] }

	t0 := time.now()
	sb := strings.builder_make()
	defer strings.builder_destroy(&sb)

	fmt.println("=== ANYONICA-A001: NON-ABELIAN ANYONS & TOPOLOGICAL BRAIDING CONFIRMATION SUITE ===")
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"campaign\": \"anyonica-v01\",\n")
	strings.write_string(&sb, "  \"attempt\": \"anyonica-a001\",\n")
	fmt.sbprintf(&sb, "  \"abi\": {{ \"zi64_bytes\": %d, \"zeta10_bytes\": %d, \"ising_state_bytes\": %d, \"fib2_state_bytes\": %d, \"fib3_state_bytes\": %d }},\n",
		size_of(any.Zi64), size_of(any.Zeta10), size_of(any.Ising_State), size_of(any.Fib2_State), size_of(any.Fib3_State))

	// ---- CRUCIBLE 1: Exact Artin Braid Algebra & Bell Entanglement ----
	{
		ising_yb_ok, ising_far_ok := 0, 0
		for b in u8(0) ..< 4 {
			st := any.ising_basis(b)
			for k in i8(1) ..= 4 {
				wl := [3]i8{k, k + 1, k}; wr := [3]i8{k + 1, k, k + 1}
				if any.ising_apply_word(st, wl[:]) == any.ising_apply_word(st, wr[:]) { ising_yb_ok += 1 }
			}
			for i in i8(1) ..= 5 {
				for j in i + 2 ..= 5 {
					wl := [2]i8{i, j}; wr := [2]i8{j, i}
					if any.ising_apply_word(st, wl[:]) == any.ising_apply_word(st, wr[:]) { ising_far_ok += 1 }
				}
			}
		}
		bell := any.ising_braid(any.ising_basis(0), 2)
		bell_conc := any.ising_concurrence_sq_ppm(bell)
		bell_unit := any.ising_norm_is_exact_unit(bell)

		// Fibonacci 3-anyon & 4-anyon exact algebra
		B1 := any.fib3_gen_mat(1); B2 := any.fib3_gen_mat(2); B3 := any.fib3_gen_mat(3)
		fib3_far := (any.fib3_mat_mul(B1, B3) == any.fib3_mat_mul(B3, B1))
		fib3_yb12 := (any.fib3_mat_mul(any.fib3_mat_mul(B1, B2), B1) == any.fib3_mat_mul(any.fib3_mat_mul(B2, B1), B2))
		fib3_yb23 := (any.fib3_mat_mul(any.fib3_mat_mul(B2, B3), B2) == any.fib3_mat_mul(any.fib3_mat_mul(B3, B2), B3))

		fmt.printf("1. Exact Artin Algebra   | Ising B6: YB=%d/16 Far=%d/24 Bell_C2=%d_ppm (unit=%v) | Fib4: Far=%v YB12=%v YB23=%v\n",
			ising_yb_ok, ising_far_ok, bell_conc, bell_unit, fib3_far, fib3_yb12, fib3_yb23)
		fmt.sbprintf(&sb, "  \"c1_exact_artin_algebra\": {{ \"ising_yb_ok\": %d, \"ising_yb_total\": 16, \"ising_far_ok\": %d, \"ising_far_total\": 24, \"bell_concurrence_sq_ppm\": %d, \"bell_exact_unit\": %v, \"fib4_far_ok\": %v, \"fib4_yb12_ok\": %v, \"fib4_yb23_ok\": %v }},\n",
			ising_yb_ok, ising_far_ok, bell_conc, bell_unit, fib3_far, fib3_yb12, fib3_yb23)
	}

	// ---- CRUCIBLE 2: Unbounded Ising Depth (100,000 Braids) vs Finite Clifford Orbit Ceiling ----
	{
		seed := u64(700202)
		DEPTH :: 100_000
		word := make([]i8, DEPTH)
		defer delete(word)
		st := any.ising_basis(0)
		max_shift: u8 = 0
		unit_ok := true
		for i in 0 ..< DEPTH {
			g := i8(1 + (rng_next(&seed) % 5))
			if (rng_next(&seed) & 1) != 0 { g = -g }
			word[i] = g
			st = any.ising_braid(st, g)
			if st.shift > max_shift { max_shift = st.shift }
			if (i & 1023) == 0 && !any.ising_norm_is_exact_unit(st) { unit_ok = false }
		}
		if !any.ising_norm_is_exact_unit(st) { unit_ok = false }
		// Exact 100,000-braid reversal!
		rev := st
		for i := DEPTH - 1; i >= 0; i -= 1 {
			rev = any.ising_braid(rev, -word[i])
		}
		exact_rev := (rev == any.ising_basis(0))

		orb1, sh1 := any.ising_count_projective_orbit(true)
		orb2, sh2 := any.ising_count_projective_orbit(false)

		fmt.printf("2. Ising Depth vs Orbit  | 100,000 braids: max_shift=%d exact_unit=%v exact_rev=%v | Finite orbits: 1q=%d (sh=%d) 2q=%d (sh=%d)\n",
			max_shift, unit_ok, exact_rev, orb1, sh1, orb2, sh2)
		fmt.sbprintf(&sb, "  \"c2_ising_depth_vs_clifford_orbit\": {{ \"braid_depth\": %d, \"max_shift\": %d, \"exact_unit\": %v, \"exact_reversal\": %v, \"orbit_1q_states\": %d, \"orbit_2q_states\": %d }},\n",
			DEPTH, max_shift, unit_ok, exact_rev, orb1, orb2)
	}

	// ---- CRUCIBLE 3: Universal Fibonacci Gate Synthesis, 4-Anyon Leakage & Galois Growth Ceiling ----
	{
		syn := any.fib2_synthesize_gates(12)
		// Verify exact synthesized NOT and Hadamard words cleanly
		not_st := any.fib2_apply_word(any.fib2_basis(0), syn.not_word[:syn.not_len])
		had_st := any.fib2_apply_word(any.fib2_basis(0), syn.had_word[:syn.had_len])
		not_unit := (any.fib2_norm_z10(not_st) == any.Z10_ONE)
		had_unit := (any.fib2_norm_z10(had_st) == any.Z10_ONE)

		// 4-anyon leakage measurement under B2 followed by B3
		leak_w := [2]i8{2, 3}
		leak_st := any.fib3_apply_word(any.fib3_basis(0), leak_w[:])
		leak_ppm, leak_unit := any.fib3_probs_ppm(leak_st)

		// Galois-conjugate pseudo-Anosov bit-width growth: (B1^2 B2^-2)^reps
		reps_list := [6]int{5, 10, 20, 30, 40, 60} // lengths 20, 40, 80, 120, 160, 240
		bits_out: [6]u32
		unit_out: [6]bool
		for ri in 0 ..< 6 {
			bits_out[ri], unit_out[ri] = any.fib2_pseudo_anosov_growth(reps_list[ri])
		}

		fmt.printf("3. Universal Fibonacci   | depth=12 (%d words): NOT=%d_ppm (len=%d) HAD=%d_ppm (err=%d) bins=%d/1001 | 4a_leak=%d_ppm | Galois bits@L20/40/80/120/160/240=%d/%d/%d/%d/%d/%d\n",
			syn.words_evaluated, syn.not_p_tau_ppm, syn.not_len, syn.had_p0_ppm, syn.had_err_ppm, syn.distinct_ppm_bins,
			leak_ppm[1], bits_out[0], bits_out[1], bits_out[2], bits_out[3], bits_out[4], bits_out[5])

		// Serialize synthesized NOT & HAD words explicitly so independent Python cmath oracle can cross-check them!
		fmt.sbprintf(&sb, "  \"c3_universal_fibonacci\": {{\n")
		fmt.sbprintf(&sb, "    \"search_depth\": 12, \"words_evaluated\": %d, \"distinct_0p1pct_bins\": %d,\n", syn.words_evaluated, syn.distinct_ppm_bins)
		fmt.sbprintf(&sb, "    \"not_p_tau_ppm\": %d, \"not_exact_unit\": %v, \"not_word\": [", syn.not_p_tau_ppm, not_unit)
		for i in 0 ..< int(syn.not_len) {
			if i > 0 { strings.write_string(&sb, ", ") }
			fmt.sbprintf(&sb, "%d", syn.not_word[i])
		}
		strings.write_string(&sb, "],\n")
		fmt.sbprintf(&sb, "    \"had_p0_ppm\": %d, \"had_err_ppm\": %d, \"had_exact_unit\": %v, \"had_word\": [", syn.had_p0_ppm, syn.had_err_ppm, had_unit)
		for i in 0 ..< int(syn.had_len) {
			if i > 0 { strings.write_string(&sb, ", ") }
			fmt.sbprintf(&sb, "%d", syn.had_word[i])
		}
		strings.write_string(&sb, "],\n")
		fmt.sbprintf(&sb, "    \"fib4_leakage_ppm\": %d, \"fib4_leakage_exact_unit\": %v,\n", leak_ppm[1], leak_unit)
		fmt.sbprintf(&sb, "    \"galois_growth\": {{ \"L20\": %d, \"L40\": %d, \"L80\": %d, \"L120\": %d, \"L160\": %d, \"L240\": %d, \"all_unit\": %v }}\n",
			bits_out[0], bits_out[1], bits_out[2], bits_out[3], bits_out[4], bits_out[5],
			unit_out[0] && unit_out[1] && unit_out[2] && unit_out[3] && unit_out[4] && unit_out[5])
		strings.write_string(&sb, "  },\n")
	}

	// ---- CRUCIBLE 4: 2D Worldline Topological Shake Immunity vs Non-Topological Geometric Phase Control ----
	{
		// Circuit A: 6-anyon Ising Bell-entangling 8-braid circuit (spacing = 16, y_amp = 16)
		ising_word := [8]i8{2, 1, -3, 4, 2, -5, 1, 3}
		wl_ising, ok_i := any.build_2d_braid_schedule(6, ising_word[:], 16, 16)
		assert(ok_i)
		ref_ising := any.ising_apply_word(any.ising_basis(0), ising_word[:])
		ref_geom := any.nontopological_geometric_phase(&wl_ising)

		// Circuit B: 3-anyon Fibonacci topological NOT circuit (using first 8 gens of synthesized/known strong NOT)
		fib_word := [8]i8{2, 2, -1, -1, 2, 2, -1, 2}
		wl_fib, ok_f := any.build_2d_braid_schedule(3, fib_word[:], 16, 16)
		assert(ok_f)
		ref_fib := any.fib2_apply_word(any.fib2_basis(0), fib_word[:])

		amps := [9]i32{0, 1, 2, 4, 6, 7, 8, 10, 12}
		trials :: 64
		strings.write_string(&sb, "  \"c4_2d_topological_shake\": {\n")
		strings.write_string(&sb, "    \"spacing\": 16, \"y_amp\": 16, \"trials_per_amp\": 64,\n")
		strings.write_string(&sb, "    \"sweep\": [\n")
		for ai in 0 ..< len(amps) {
			amp := amps[ai]
			ising_ok, fib_ok, geom_ok, ising_col := 0, 0, 0, 0
			sum_l1: u64 = 0
			for tr in 0 ..< trials {
				s1 := u64(900400 + ai * 1000 + tr)
				sh_i, l1 := any.shake_worldlines(&wl_ising, amp, s1)
				sum_l1 += l1
				if any.nontopological_geometric_phase(&sh_i) == ref_geom { geom_ok += 1 }
				bw_i, _, col_i := any.extract_braid_from_worldlines(&sh_i)
				if col_i { ising_col += 1 }
				if !col_i && any.ising_apply_word(any.ising_basis(0), bw_i.gens[:bw_i.len]) == ref_ising {
					ising_ok += 1
				}

				sh_f, _ := any.shake_worldlines(&wl_fib, amp, s1 + 77777)
				bw_f, _, col_f := any.extract_braid_from_worldlines(&sh_f)
				if !col_f && any.fib2_apply_word(any.fib2_basis(0), bw_f.gens[:bw_f.len]) == ref_fib {
					fib_ok += 1
				}
			}
			fmt.printf("4. 2D Shake amp=%2d/16    | Ising=%2d/64  Fib=%2d/64  GeomControl=%2d/64  collisions=%2d  mean_L1=%d\n",
				amp, ising_ok, fib_ok, geom_ok, ising_col, sum_l1 / trials)
			comma := "," if ai < len(amps) - 1 else ""
			fmt.sbprintf(&sb, "      {{ \"amp\": %d, \"ising_exact\": %d, \"fib_exact\": %d, \"geom_control_exact\": %d, \"collisions\": %d, \"mean_l1\": %d }}%s\n",
				amp, ising_ok, fib_ok, geom_ok, ising_col, sum_l1 / trials, comma)
		}
		strings.write_string(&sb, "    ]\n  },\n")
	}

	// ---- CRUCIBLE 5: Topological Braid Vault & Non-Abelian Order-Tamper Detection vs Abelian Control ----
	{
		seed := u64(700505)
		trials :: 500
		dec_ok, op_swap_caught, state_swap_caught, abelian_swap_caught := 0, 0, 0, 0
		key: [64]i8
		for tr in 0 ..< trials {
			for i in 0 ..< 64 {
				g := i8(1 + (rng_next(&seed) % 5))
				if (rng_next(&seed) & 1) != 0 { g = -g }
				key[i] = g
			}
			// Ensure position `pos` has an adjacent non-commuting pair (|g1| - |g2| == +-1)
			pos := int(rng_next(&seed) % 63)
			k1 := i8(1 + (rng_next(&seed) % 4))
			k2 := k1 + 1
			key[pos] = k1 if (rng_next(&seed) & 1) == 0 else -k1
			key[pos + 1] = k2 if (rng_next(&seed) & 1) == 0 else -k2

			payload := u8(tr & 3)
			c := any.ising_braid_vault_encrypt(payload, key[:])
			dec, ok := any.ising_braid_vault_decrypt(c, key[:])
			if ok && dec == payload { dec_ok += 1 }

			key_sw := key
			key_sw[pos], key_sw[pos + 1] = key_sw[pos + 1], key_sw[pos]

			// Abelian control: strictly commutative -> fooled 100%!
			if any.abelian_control_eval(payload, key[:]) != any.abelian_control_eval(payload, key_sw[:]) {
				abelian_swap_caught += 1
			}
			// Single-payload state swap detection (honest measurement!)
			c_sw := any.ising_braid_vault_encrypt(payload, key_sw[:])
			if !any.ising_projective_equal(c, c_sw) {
				state_swap_caught += 1
			}
			// Full 4-basis braid operator swap detection (checks all 4 basis states of the 6-anyon register!)
			op_diff := false
			for b in u8(0) ..< 4 {
				u0 := any.ising_braid_vault_encrypt(b, key[:])
				u1 := any.ising_braid_vault_encrypt(b, key_sw[:])
				if !any.ising_projective_equal(u0, u1) {
					op_diff = true
					break
				}
			}
			if op_diff { op_swap_caught += 1 }
		}
		fmt.printf("5. Non-Abelian Vault     | decrypt=%d/%d | order_swap caught: full_op=%d/%d single_state=%d/%d | Abelian_control=%d/%d\n",
			dec_ok, trials, op_swap_caught, trials, state_swap_caught, trials, abelian_swap_caught, trials)
		fmt.sbprintf(&sb, "  \"c5_nonabelian_vault\": {{ \"trials\": %d, \"decrypt_exact\": %d, \"full_op_swap_caught\": %d, \"single_state_swap_caught\": %d, \"abelian_control_caught\": %d }},\n",
			trials, dec_ok, op_swap_caught, state_swap_caught, abelian_swap_caught)
	}

	// ---- CRUCIBLE 6: 4-Anyon Fibonacci Qutrit (dim=3) Exact Reversibility & Non-Abelian Order Divergence ----
	{
		seed := u64(700606)
		trials :: 128
		unit_ok, rev_ok, swap_div := 0, 0, 0
		w: [24]i8
		for _ in 0 ..< trials {
			for i in 0 ..< 24 {
				g := i8(1 + (rng_next(&seed) % 3))
				if (rng_next(&seed) & 1) != 0 { g = -g }
				w[i] = g
			}
			// Plant adjacent non-commuting pair (1,2) or (2,3) at index 10
			p := 10
			base_g := i8(1) if (rng_next(&seed) & 1) == 0 else i8(2)
			w[p] = base_g
			w[p + 1] = base_g + 1

			s0 := any.fib3_basis(0)
			sf := any.fib3_apply_word(s0, w[:])
			if any.fib3_norm_z10(sf) == any.Z10_ONE { unit_ok += 1 }

			// Exact reversal w * w^-1 == I
			sr := sf
			for i := 23; i >= 0; i -= 1 { sr = any.fib3_braid(sr, -w[i]) }
			if sr == s0 { rev_ok += 1 }

			// Swap non-commuting adjacent pair at index 10
			w_sw := w
			w_sw[p], w_sw[p + 1] = w_sw[p + 1], w_sw[p]
			sf_sw := any.fib3_apply_word(s0, w_sw[:])
			if sf != sf_sw { swap_div += 1 }
		}
		fmt.printf("6. Fib4 Qutrit (dim=3)   | 24-braid exact_unit=%d/%d  exact_rev=%d/%d  noncommuting_swap_div=%d/%d\n",
			unit_ok, trials, rev_ok, trials, swap_div, trials)
		fmt.sbprintf(&sb, "  \"c6_fib4_qutrit_reversibility\": {{ \"trials\": %d, \"word_len\": 24, \"exact_unit\": %d, \"exact_reversal\": %d, \"noncommuting_swap_div\": %d }}\n",
			trials, unit_ok, rev_ok, swap_div)
	}

	strings.write_string(&sb, "}\n")
	werr := os.write_entire_file(out_path, transmute([]u8)strings.to_string(sb))
	if werr != nil {
		fmt.eprintf("ERROR writing %s: %v\n", out_path, werr)
		os.exit(1)
	}
	fmt.printf("\nWrote deterministic ANYONICA-A001 JSON -> %s (elapsed: %.3f s)\n", out_path, time.duration_seconds(time.since(t0)))
}
