package main

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"
import bm "../src"
import abi "../../ocellus_abi_v2"

// ============================================================================
// CLI for bionic_metasurface_ocellus (a001):
//   --functional <out.json>     Deterministic zero-timestamp receipt (byte-identical double run)
//   --bench <mode> <iters>      Isolated microbench mode for run-bm-g6.ps1
// ============================================================================

@(private)
cli_rng :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x = x ~ (x >> 12)
	x = x ~ (x << 25)
	x = x ~ (x >> 27)
	s^ = x
	return x * 0x2545_f491_4f6c_dd1d
}

write_functional_receipt :: proc(out_path: string) -> bool {
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	s: u64 = 0x2026_1221_0001_b001
	opt_viol := 0
	for _ in 0 ..< 500 {
		d: [8]i64
		for j in 0 ..< 8 {
			d[j] = i64(cli_rng(&s) % 21) - 10
		}
		dead := cli_rng(&s) & 0xFF
		live := u64(0xFF) & ~dead
		_, got_val := bm.optimal_balanced_ternary_mask(d[:], live, 8, true)
		best: i64 = 0
		for code in 0 ..< 6561 {
			tmp := code
			sw := 0
			dot: i64 = 0
			ok := true
			for j in 0 ..< 8 {
				dig := (tmp % 3) - 1
				tmp /= 3
				if dig != 0 && ((dead >> u64(j)) & 1) != 0 {
					ok = false
					break
				}
				sw += dig
				dot += i64(dig) * d[j]
			}
			if ok && sw == 0 && dot > best {
				best = dot
			}
		}
		if got_val != best {
			opt_viol += 1
		}
	}

	N_CH :: 32
	M_HYP :: 12
	hv: [M_HYP][bm.MAX_BM_CHANNELS]i64
	cl: [M_HYP]u32
	for i in 0 ..< M_HYP {
		cl[i] = u32(i % 3)
		for j in 0 ..< N_CH {
			hv[i][j] = i64(cli_rng(&s) % 13) - 6
		}
		for j in int(cl[i]) * 4 ..< int(cl[i]) * 4 + 4 {
			hv[i][j] += 12
		}
	}
	dead := (u64(1) << 2) | (u64(1) << 11) | (u64(1) << 25)
	ap := bm.compile_aperture_canonical(hv[:], cl[:], N_CH, dead, 20, true, dead)
	perm_mm := 0
	for _ in 0 ..< 50 {
		perm: [M_HYP]int
		for i in 0 ..< M_HYP {
			perm[i] = i
		}
		for i := M_HYP - 1; i > 0; i -= 1 {
			j := int(cli_rng(&s) % u64(i + 1))
			perm[i], perm[j] = perm[j], perm[i]
		}
		hp: [M_HYP][bm.MAX_BM_CHANNELS]i64
		cp: [M_HYP]u32
		for i in 0 ..< M_HYP {
			hp[i] = hv[perm[i]]
			cp[i] = cl[perm[i]]
		}
		ap_p := bm.compile_aperture_canonical(hp[:], cp[:], N_CH, dead, 20, true, dead)
		if ap_p.n_rows != ap.n_rows || ap_p.rows[0].pos_mask != ap.rows[0].pos_mask || ap_p.rows[0].neg_mask != ap.rows[0].neg_mask {
			perm_mm += 1
		}
	}

	bk := new(bm.Bareiss_Kernel)
	defer free(bk)
	hw: [bm.MAX_BM_ROWS][bm.MAX_BM_CHANNELS]i128
	for r in 0 ..< 16 {
		for c in 0 ..< 16 {
			hw[r][c] = i128(bm.sylvester_hadamard_entry(r, c))
		}
		for c in 16 ..< 32 {
			hw[r][c] = i128(cli_rng(&s) % 3) - 1
		}
	}
	_ = bm.bareiss_jordan_into(hw[:16], 32, bk)
	had_ker_ok := bm.bareiss_verify_kernel(bk)

	// Shot-noise crossover (N=15, sigma_r^2=4, alpha_s=1, x_dim=1)
	bgs := [4]f64{0.1, 1.0, 10.0, 50.0}
	var_pin: [4]f64
	var_s: [4]f64
	modes: [4]bm.Shot_Mode
	for bi in 0 ..< 4 {
		xv: [15]f64
		xv[0] = 1.0
		for j in 1 ..< 15 {
			xv[j] = bgs[bi]
		}
		d := bm.decide_shot_noise_crossover(15, 4.0, 1.0, xv[:], 0)
		var_pin[bi] = d.var_pin_hi
		var_s[bi] = d.var_s_hi
		modes[bi] = d.mode
	}

	// Crosstalk halo + Rump
	c_xt: [16][bm.MAX_BM_XT_DIM]f64
	for i in 0 ..< 16 {
		c_xt[i][i] = 1.0
		if i + 1 < 16 {
			c_xt[i][i + 1] = 0.05
			c_xt[i + 1][i] = 0.05
		}
	}
	halo := bm.dilate_crosstalk_halo(16, c_xt[:], u64(1) << 5)

	// SEAM-02 outer MAC (export exact hex for Python SHA-256 verification!)
	w_row := bm.Ternary_Row{pos_mask = 0x03, neg_mask = 0x0C}
	cap := bm.seam02_init_capsule(0x02, 0x07, []bm.Ternary_Row{w_row}, 2)
	cap_tampered := cap
	cap_tampered.d_seam[0] ~= 0x01
	mac_tamper_caught := (bm.seam02_verify_mac(&cap_tampered) == .Capsule_Mac_Mismatch)
	mac_hex: [64]u8
	hex_digits := "0123456789abcdef"
	for i in 0 ..< 32 {
		mac_hex[i * 2] = hex_digits[cap.outer_mac[i] >> 4]
		mac_hex[i * 2 + 1] = hex_digits[cap.outer_mac[i] & 0x0F]
	}

	// Spellbook + ABI v2
	sb := bm.run_spellbook_cbwa_protocol("C:/orraea-odin-target/orraea-eyes/bionic-metasurface-ocellus/a001/cold-h-spellbook")
	causal := abi.Causal_Stamp{source_epoch = 2, available_epoch = 2, origin_root = 0x99}
	action := abi.Probe_Action{probe_cost = 7, is_perturbing = false, consult_region_r = 0x0F}
	abi_r, abi_ok := bm.emit_metasurface_receipt(1, 2, &ap, .Chirality_Locked, causal, action)

	// 5/3 wavelet & 2D Laplacian fog invariance
	sig: [25]i64
	sfog: [25]i64
	for j in 0 ..< 25 {
		sig[j] = i64(cli_rng(&s) % 101) - 50
		sfog[j] = sig[j] + 50_000
	}
	w53, _ := bm.make_fused_wavelet_53_spell(25, 7)
	lap, _ := bm.make_fused_laplacian2d_spell(5, 5, 2, 2)
	w53_ok := bm.eval_fused_spell(&w53, sig[:]) == bm.eval_fused_spell(&w53, sfog[:])
	lap_ok := bm.eval_fused_spell(&lap, sig[:]) == bm.eval_fused_spell(&lap, sfog[:])

	fmt.sbprintf(&b, "{{\n")
	fmt.sbprintf(&b, "  \"schema\": \"BIONIC-METASURFACE-OCELLUS-A001-FUNCTIONAL-RECEIPT-V01\",\n")
	fmt.sbprintf(&b, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	fmt.sbprintf(&b, "  \"attempt\": \"bionic-metasurface-ocellus-a001\",\n")
	fmt.sbprintf(&b, "  \"authority\": \"proposed\",\n")
	fmt.sbprintf(&b, "  \"qualification\": \"HOLD\",\n")
	fmt.sbprintf(&b, "  \"g1_compiler\": {{\n")
	fmt.sbprintf(&b, "    \"exhaustive_3p8_trials\": 500,\n")
	fmt.sbprintf(&b, "    \"optimality_violations\": %d,\n", opt_viol)
	fmt.sbprintf(&b, "    \"compiled_n32_rows\": %d,\n", ap.n_rows)
	fmt.sbprintf(&b, "    \"nb2_g1_permutations\": 50,\n")
	fmt.sbprintf(&b, "    \"nb2_g1_mismatches\": %d,\n", perm_mm)
	fmt.sbprintf(&b, "    \"wavelet_53_fog_exact\": %v,\n", w53_ok)
	fmt.sbprintf(&b, "    \"laplacian_2d_fog_exact\": %v\n", lap_ok)
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g2_bareiss\": {{\n")
	fmt.sbprintf(&b, "    \"hadamard_16x32_rank\": %d,\n", bk.rank)
	fmt.sbprintf(&b, "    \"hadamard_16x32_d_final\": %d,\n", bk.d_final)
	fmt.sbprintf(&b, "    \"hadamard_max_pre_div_bits\": %d,\n", bk.max_pre_div_bits)
	fmt.sbprintf(&b, "    \"hadamard_kernel_ok\": %v\n", had_ker_ok)
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g3_shot_crosstalk\": {{\n")
	fmt.sbprintf(&b, "    \"var_pin_bg01\": %.12f, \"var_s_bg01\": %.12f, \"mode_bg01\": \"%v\",\n", var_pin[0], var_s[0], modes[0])
	fmt.sbprintf(&b, "    \"var_pin_bg1\": %.12f, \"var_s_bg1\": %.12f, \"mode_bg1\": \"%v\",\n", var_pin[1], var_s[1], modes[1])
	fmt.sbprintf(&b, "    \"var_pin_bg10\": %.12f, \"var_s_bg10\": %.12f, \"mode_bg10\": \"%v\",\n", var_pin[2], var_s[2], modes[2])
	fmt.sbprintf(&b, "    \"var_pin_bg50\": %.12f, \"var_s_bg50\": %.12f, \"mode_bg50\": \"%v\",\n", var_pin[3], var_s[3], modes[3])
	fmt.sbprintf(&b, "    \"dead_halo_mask\": %d\n", halo)
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g4_seam02\": {{\n")
	fmt.sbprintf(&b, "    \"outer_mac_hex\": \"%s\",\n", string(mac_hex[:]))
	fmt.sbprintf(&b, "    \"mac_tamper_caught\": %v\n", mac_tamper_caught)
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g5_spellbook\": {{\n")
	fmt.sbprintf(&b, "    \"reserve_cap_ok\": %v,\n", sb.reserve_cap_ok)
	fmt.sbprintf(&b, "    \"worst_case_cost\": %d,\n", sb.worst_case_cost)
	fmt.sbprintf(&b, "    \"lossy_refused\": %v,\n", sb.lossy_refused)
	fmt.sbprintf(&b, "    \"envelope_handoff_ok\": %v,\n", sb.envelope_handoff_ok)
	fmt.sbprintf(&b, "    \"cold_h_opened\": %v,\n", sb.cold_h_opened)
	fmt.sbprintf(&b, "    \"reopen_payload_bytes\": %d,\n", sb.reopen_payload_bytes)
	fmt.sbprintf(&b, "    \"chunks_total\": %d,\n", sb.chunks_total)
	fmt.sbprintf(&b, "    \"chunks_read\": %d,\n", sb.chunks_read)
	fmt.sbprintf(&b, "    \"chunks_skipped\": %d,\n", sb.chunks_skipped)
	fmt.sbprintf(&b, "    \"spell_archived_mac_ok\": %v,\n", sb.spell_archived_mac_ok)
	fmt.sbprintf(&b, "    \"spell_retrieved_mac_ok\": %v,\n", sb.spell_retrieved_mac_ok)
	fmt.sbprintf(&b, "    \"regime_aba_exact_match\": %v,\n", sb.regime_aba_exact_match)
	fmt.sbprintf(&b, "    \"redundant_retired_ok\": %v,\n", sb.redundant_retired_ok)
	fmt.sbprintf(&b, "    \"rank_before_retire\": %d,\n", sb.rank_before_retire)
	fmt.sbprintf(&b, "    \"rank_after_retire\": %d,\n", sb.rank_after_retire)
	fmt.sbprintf(&b, "    \"proposer_accepted\": %v,\n", sb.proposer_accepted)
	fmt.sbprintf(&b, "    \"radius_allowed_committed\": %v,\n", sb.radius_allowed_committed)
	fmt.sbprintf(&b, "    \"radius_blocked_secret\": %v,\n", sb.radius_blocked_secret)
	fmt.sbprintf(&b, "    \"radius_blocked_exceeded\": %v,\n", sb.radius_blocked_exceeded)
	fmt.sbprintf(&b, "    \"abi_v2_receipt_ok\": %v,\n", abi_ok)
	fmt.sbprintf(&b, "    \"abi_v2_ocellus_kind\": %d,\n", u8(abi_r.ocellus))
	fmt.sbprintf(&b, "    \"abi_v2_belnap\": \"%v\"\n", abi_r.belnap)
	fmt.sbprintf(&b, "  }}\n")
	fmt.sbprintf(&b, "}}\n")

	err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
	return err == nil
}

run_bench :: proc(mode: string, iters: int) -> bool {
	s: u64 = 0x1234_5678
	hv: [12][bm.MAX_BM_CHANNELS]i64
	cl: [12]u32
	for i in 0 ..< 12 {
		cl[i] = u32(i % 3)
		for j in 0 ..< 32 {
			hv[i][j] = i64(cli_rng(&s) % 13) - 6
		}
		for j in int(cl[i]) * 4 ..< int(cl[i]) * 4 + 4 {
			hv[i][j] += 12
		}
	}
	row := bm.Ternary_Row{pos_mask = 0x0F0F_0F0F, neg_mask = 0xF0F0_F0F0}
	xv: [32]i64
	for j in 0 ..< 32 {
		xv[j] = i64(j + 1)
	}
	bk := new(bm.Bareiss_Kernel)
	defer free(bk)
	hw: [bm.MAX_BM_ROWS][bm.MAX_BM_CHANNELS]i128
	for r in 0 ..< 16 {
		for c in 0 ..< 16 {
			hw[r][c] = i128(bm.sylvester_hadamard_entry(r, c))
		}
	}
	cm: [8][bm.MAX_BM_XT_DIM]f64
	yo: [8]f64
	for i in 0 ..< 8 {
		cm[i][i] = 1.0
		yo[i] = f64(i + 1)
		if i + 1 < 8 {
			cm[i][i + 1] = 0.08
			cm[i + 1][i] = 0.08
		}
	}

	samples := make([]f64, iters)
	defer delete(samples)
	sink: i64 = 0
	ops_per_iter := 1

	for i in 0 ..< iters {
		t0 := time.now()
		switch mode {
		case "APERTURE_COMPILE":
			ops_per_iter = 10
			for _ in 0 ..< 10 {
				ap := bm.compile_aperture_canonical(hv[:], cl[:], 32, 0x02, 20, true, 0x02)
				sink ~= i64(ap.n_rows) ~ i64(ap.rows[0].pos_mask)
			}
		case "TERNARY_DOT_SCALAR":
			ops_per_iter = 500
			for _ in 0 ..< 500 {
				sink ~= bm.ternary_dot_i64(row, xv[:])
			}
		case "TERNARY_DOT_SIMD4":
			ops_per_iter = 500
			for _ in 0 ..< 500 {
				sink ~= bm.ternary_dot_simd4_i64(row, xv[:], 32)
			}
		case "BAREISS_H16":
			ops_per_iter = 10
			for _ in 0 ..< 10 {
				_ = bm.bareiss_jordan_into(hw[:16], 32, bk)
				sink ~= i64(bk.rank)
			}
		case "RUMP_DECONV":
			ops_per_iter = 100
			for _ in 0 ..< 100 {
				dr := bm.rump_crosstalk_deconvolve(8, cm[:], yo[:])
				sink ~= i64(dr.status)
			}
		case:
			return false
		}
		dt := time.duration_seconds(time.diff(t0, time.now())) * 1e6 / f64(ops_per_iter)
		samples[i] = dt
	}
	slice.sort(samples)
	p50 := samples[iters / 2]
	p95 := samples[(iters * 95) / 100]
	p99 := samples[(iters * 99) / 100]
	fmt.printf("{{\"mode\":\"%s\",\"iters\":%d,\"ops_per_iter\":%d,\"p50_us\":%.4f,\"p95_us\":%.4f,\"p99_us\":%.4f,\"sink\":%d}}\n",
		mode, iters, ops_per_iter, p50, p95, p99, sink)
	return true
}

main :: proc() {
	if len(os.args) < 3 {
		fmt.eprintln("usage: bionic_metasurface_ocellus --functional <out.json> | --bench <mode> <iters>")
		os.exit(2)
	}
	if os.args[1] == "--functional" {
		if !write_functional_receipt(os.args[2]) {
			fmt.eprintln("failed to write functional receipt")
			os.exit(1)
		}
		return
	}
	if os.args[1] == "--bench" && len(os.args) >= 4 {
		iters, ok := strconv.parse_int(os.args[3])
		if !ok || iters <= 0 {
			fmt.eprintln("invalid iters")
			os.exit(2)
		}
		if !run_bench(os.args[2], iters) {
			fmt.eprintln("unknown bench mode")
			os.exit(2)
		}
		return
	}
	fmt.eprintln("unknown flag")
	os.exit(2)
}
