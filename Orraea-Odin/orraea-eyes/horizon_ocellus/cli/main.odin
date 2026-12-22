package horizon_ocellus_cli

import "core:fmt"
import "core:math"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"
import abi "../../ocellus_abi"
import ho "../src"

xorshift64 :: proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x ~= x << 13
	x ~= x >> 7
	x ~= x << 17
	s^ = x
	return x
}

// Uniform in [0, 1) using top 53 bits of xorshift64.
rand_u01 :: proc "contextless" (s: ^u64) -> f64 {
	return f64(xorshift64(s) >> 11) * (1.0 / 9007199254740992.0)
}

// Box-Muller normal sample (deterministic across runs for same seed).
rand_normal :: proc "contextless" (s: ^u64) -> f64 {
	u1 := max(rand_u01(s), 1.0e-15)
	u2 := rand_u01(s)
	return math.sqrt(-2.0 * math.ln(u1)) * math.cos(2.0 * math.PI * u2)
}

write_f64_hex :: proc(b: ^strings.Builder, x: f64) {
	fmt.sbprintf(b, "\"%016x\"", transmute(u64)x)
}

// Deterministic functional evidence emitter (ZERO timestamps, ZERO timings).
// Produces byte-identical JSON across repeated executions.
run_functional :: proc(out_path: string) {
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	w :: proc(b: ^strings.Builder, s: string) { strings.write_string(b, s) }
	w(&b, "{\n")
	w(&b, "  \"schema\": \"HORIZON-OCELLUS-A001-FUNCTIONAL-RECEIPT-V01\",\n")
	w(&b, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	w(&b, "  \"attempt\": \"horizon-ocellus-a001\",\n")
	w(&b, "  \"authority\": \"proposed\",\n")
	w(&b, "  \"qualification\": \"HOLD\",\n")
	fmt.sbprintf(&b, "  \"saturation_ceiling_bytes\": %d,\n", size_of(ho.Saturation_Ceiling))
	fmt.sbprintf(&b, "  \"ladder_pin_bytes\": %d,\n", size_of(ho.Ladder_Pin))
	fmt.sbprintf(&b, "  \"bit_audit_bytes\": %d,\n", size_of(ho.Bit_Audit))
	fmt.sbprintf(&b, "  \"ood_calib_bytes\": %d,\n", size_of(ho.OOD_Calib))
	fmt.sbprintf(&b, "  \"ocellus_receipt_bytes\": %d,\n", size_of(abi.Ocellus_Receipt))
	fmt.sbprintf(&b, "  \"center_record_bits_1000_control\": %d,\n", ho.CENTER_RECORD_BITS_1000_CONTROL)
	w(&b, "  \"center_record_bits_source_verified\": false,\n")

	// HO-G1: Seeded deterministic saturation, shell-lapse, and two-radius drift sweeps (10,240 cases total).
	// Emits compact summary + exact bit-encoded sample digests verified independently by Python Fraction/mpmath.
	seed := u64(0x484F_5249_5A4F_4E01)
	sat_ok := 0
	sat_ref := 0
	sat_samples: [256]struct{ a1_lo, a1_hi, a2_lo, a2_hi, h_lo, h_hi, r_lo, r_hi, def_hi, f_hi: f64, verdict: u8, err: u8 }
	for i in 0 ..< 4096 {
		a1_base := 0.01 + rand_u01(&seed) * 100.0
		w1 := rand_u01(&seed) * 0.05 * a1_base
		a1 := ho.Interval_F64{a1_base, a1_base + w1}
		ratio := 1.05 + rand_u01(&seed) * 2.85 // within (1, 4) mostly; some edge near 4
		if i % 32 == 0 {
			a1 = ho.interval_point(a1_base)
			ratio = 3.99999 + rand_u01(&seed) * 0.000009
		} else if i % 33 == 0 {
			// Exercise straddling A_2 = 4*A_1 refusal path explicitly.
			ratio = 3.99 + rand_u01(&seed) * 0.05
		}
		a2_base := a1.hi * ratio
		w2 := rand_u01(&seed) * 0.02 * a1_base
		a2 := ho.Interval_F64{a2_base, a2_base + w2}
		res := ho.saturation_doubling_ceiling(a1, a2)
		if res.verdict == .Certified { sat_ok += 1 } else { sat_ref += 1 }
		if i < 256 {
			sat_samples[i] = {a1.lo, a1.hi, a2.lo, a2.hi, res.h_lo, res.h_hi, res.r_lo, res.r_hi, res.deficit_hi, res.f_hi, u8(res.verdict), u8(res.err)}
		}
	}
	lapse_ok := 0
	lapse_ref := 0
	lapse_samples: [256]struct{ a_lo, a_hi, z_lo, z_hi, h_lo, h_hi: f64, verdict: u8, err: u8 }
	for i in 0 ..< 3072 {
		a_lo := 0.1 + rand_u01(&seed) * 50.0
		a_hi := a_lo + rand_u01(&seed) * 5.0
		z_lo := rand_u01(&seed) * 0.96
		z_hi := z_lo + rand_u01(&seed) * 0.08
		if i % 64 == 0 { z_hi = 1.0 }
		res := ho.saturation_shell_lapse(ho.Interval_F64{a_lo, a_hi}, ho.Interval_F64{z_lo, z_hi})
		if res.verdict == .Certified { lapse_ok += 1 } else { lapse_ref += 1 }
		if i < 256 {
			lapse_samples[i] = {a_lo, a_hi, z_lo, z_hi, res.h_lo, res.h_hi, u8(res.verdict), u8(res.err)}
		}
	}
	drift_ok := 0
	drift_ref := 0
	drift_samples: [256]struct{ c, r0, eps, t_lo, h_lo, h_hi: f64, verdict: u8, err: u8 }
	for i in 0 ..< 3072 {
		c := (rand_u01(&seed) - 0.5) * 200.0
		r0 := 0.05 + rand_u01(&seed) * 50.0
		eps := rand_u01(&seed) * 2.0
		t_lo := 0.05 + rand_u01(&seed) * 100.0
		if i % 96 == 0 { r0 = 0.0 }
		if i % 97 == 0 { t_lo = -0.5 }
		res := ho.saturation_two_radius_drift(c, r0, eps, t_lo)
		if res.verdict == .Certified { drift_ok += 1 } else { drift_ref += 1 }
		if i < 256 {
			drift_samples[i] = {c, r0, eps, t_lo, res.h_lo, res.h_hi, u8(res.verdict), u8(res.err)}
		}
	}

	w(&b, "  \"ho_g1_saturation\": {\n")
	fmt.sbprintf(&b, "    \"doubling_total\": 4096, \"doubling_certified\": %d, \"doubling_refused\": %d,\n", sat_ok, sat_ref)
	fmt.sbprintf(&b, "    \"lapse_total\": 3072, \"lapse_certified\": %d, \"lapse_refused\": %d,\n", lapse_ok, lapse_ref)
	fmt.sbprintf(&b, "    \"drift_total\": 3072, \"drift_certified\": %d, \"drift_refused\": %d,\n", drift_ok, drift_ref)
	w(&b, "    \"doubling_samples\": [\n")
	for s, idx in sat_samples {
		if idx > 0 { w(&b, ",\n") }
		w(&b, "      {")
		fmt.sbprintf(&b, "\"a1_lo\":\"%016x\",\"a1_hi\":\"%016x\",\"a2_lo\":\"%016x\",\"a2_hi\":\"%016x\",\"h_lo\":\"%016x\",\"h_hi\":\"%016x\",\"r_lo\":\"%016x\",\"r_hi\":\"%016x\",\"def_hi\":\"%016x\",\"f_hi\":\"%016x\",\"v\":%d,\"e\":%d}",
			transmute(u64)s.a1_lo, transmute(u64)s.a1_hi, transmute(u64)s.a2_lo, transmute(u64)s.a2_hi,
			transmute(u64)s.h_lo, transmute(u64)s.h_hi, transmute(u64)s.r_lo, transmute(u64)s.r_hi,
			transmute(u64)s.def_hi, transmute(u64)s.f_hi, s.verdict, s.err)
	}
	w(&b, "\n    ],\n    \"lapse_samples\": [\n")
	for s, idx in lapse_samples {
		if idx > 0 { w(&b, ",\n") }
		w(&b, "      {")
		fmt.sbprintf(&b, "\"a_lo\":\"%016x\",\"a_hi\":\"%016x\",\"z_lo\":\"%016x\",\"z_hi\":\"%016x\",\"h_lo\":\"%016x\",\"h_hi\":\"%016x\",\"v\":%d,\"e\":%d}",
			transmute(u64)s.a_lo, transmute(u64)s.a_hi, transmute(u64)s.z_lo, transmute(u64)s.z_hi,
			transmute(u64)s.h_lo, transmute(u64)s.h_hi, s.verdict, s.err)
	}
	w(&b, "\n    ],\n    \"drift_samples\": [\n")
	for s, idx in drift_samples {
		if idx > 0 { w(&b, ",\n") }
		w(&b, "      {")
		fmt.sbprintf(&b, "\"c\":\"%016x\",\"r0\":\"%016x\",\"eps\":\"%016x\",\"t_lo\":\"%016x\",\"h_lo\":\"%016x\",\"h_hi\":\"%016x\",\"v\":%d,\"e\":%d}",
			transmute(u64)s.c, transmute(u64)s.r0, transmute(u64)s.eps, transmute(u64)s.t_lo,
			transmute(u64)s.h_lo, transmute(u64)s.h_hi, s.verdict, s.err)
	}
	w(&b, "\n    ]\n  },\n")

	// HO-G2: Strict-antitone ladder (1,024 queries over 32 rungs) + exact 2^b / 2^b+1 bit audits + entropy b=288012
	ladder: [32]f64
	cur := 1000.0
	for i in 0 ..< 32 {
		ladder[i] = cur
		cur = cur * 0.75 - 0.1
	}
	l_cert := 0; l_unres := 0; l_ref := 0
	w(&b, "  \"ho_g2_ladder_and_bits\": {\n")
	w(&b, "    \"ladder_hex\": [")
	for v, i in ladder {
		if i > 0 { w(&b, ",") }
		fmt.sbprintf(&b, "\"%016x\"", transmute(u64)v)
	}
	w(&b, "],\n    \"ladder_samples\": [\n")
	first_ls := true
	for i in 0 ..< 1024 {
		qlo := -5.0 + rand_u01(&seed) * 1015.0
		qhi := qlo + rand_u01(&seed) * 40.0
		if i < 32 {
			// Ensure every rung gets hit squarely at least once
			r := ladder[i]
			pad := 0.01 * abs(r)
			qlo = r - pad
			qhi = r + pad
		}
		pin := ho.ladder_validate_and_pin(ladder[:], ho.Interval_F64{qlo, qhi})
		switch pin.verdict {
		case .Certified:   l_cert += 1
		case .Unresolved:  l_unres += 1
		case .Refused, .Bit_Starved, .Contested: l_ref += 1
		}
		if i < 256 {
			if !first_ls { w(&b, ",\n") }
			first_ls = false
			w(&b, "      {")
			fmt.sbprintf(&b, "\"qlo\":\"%016x\",\"qhi\":\"%016x\",\"k\":%d,\"slo\":%d,\"shi\":%d,\"v\":%d,\"e\":%d}",
				transmute(u64)qlo, transmute(u64)qhi, pin.level_k, pin.straddle_lo, pin.straddle_hi, u8(pin.verdict), u8(pin.err))
		}
	}
	w(&b, "\n    ],\n")
	fmt.sbprintf(&b, "    \"ladder_total\": 1024, \"ladder_certified\": %d, \"ladder_unresolved\": %d, \"ladder_refused\": %d,\n", l_cert, l_unres, l_ref)

	bit_ok := 0; bit_starved := 0
	for bv := u8(1); bv <= 63; bv += 1 {
		p2 := u64(1) << u64(bv)
		a0 := ho.bit_record_code_bound(p2, bv)
		a1 := ho.bit_record_code_bound(p2 + 1, bv)
		if a0.verdict == .Certified && a0.belnap == .True && a0.bit_deficit == 0 { bit_ok += 1 }
		if a1.verdict == .Bit_Starved && a1.belnap == .False && a1.bit_deficit == 1 { bit_starved += 1 }
	}
	ln2_iv := ho.Interval_F64{lo = ho.ln2_lo(), hi = ho.ln2_hi()}
	ent_ok := ho.bit_record_entropy_bound(ho.iv_mul_nonneg(ho.iv_from_u64(ho.CENTER_RECORD_BITS_1000_CONTROL - 1), ln2_iv), ho.CENTER_RECORD_BITS_1000_CONTROL)
	ent_st := ho.bit_record_entropy_bound(ho.iv_mul_nonneg(ho.iv_from_u64(ho.CENTER_RECORD_BITS_1000_CONTROL + 10), ln2_iv), ho.CENTER_RECORD_BITS_1000_CONTROL)
	fmt.sbprintf(&b, "    \"pow2_exact_pass\": %d, \"pow2_plus1_starved\": %d,\n", bit_ok, bit_starved)
	fmt.sbprintf(&b, "    \"entropy_288012_ok_verdict\": %d, \"entropy_288012_starved_verdict\": %d, \"entropy_288012_starved_deficit\": %d\n",
		u8(ent_ok.verdict), u8(ent_st.verdict), ent_st.bit_deficit)
	w(&b, "  },\n")

	// HO-G3: Beta(m/2, (d-m)/2) exact calibration + 2,000 seeded random unit vectors (m=16, d=768)
	M :: u32(16)
	D :: u32(768)
	mu_iv, var_iv, _ := ho.beta_moments_interval(M, D)
	alphas := [4]f64{0.05, 0.01, 0.001, 0.0001}
	w(&b, "  \"ho_g3_ood_beta\": {\n")
	fmt.sbprintf(&b, "    \"m\": %d, \"d\": %d, \"mu_lo\": \"%016x\", \"mu_hi\": \"%016x\", \"var_lo\": \"%016x\", \"var_hi\": \"%016x\",\n",
		M, D, transmute(u64)mu_iv.lo, transmute(u64)mu_iv.hi, transmute(u64)var_iv.lo, transmute(u64)var_iv.hi)
	w(&b, "    \"quantiles\": [\n")
	for al, idx in alphas {
		if idx > 0 { w(&b, ",\n") }
		cant_hi, _ := ho.beta_cantelli_upper_hi(mu_iv, var_iv, al)
		q_iv, _ := ho.beta_upper_quantile_interval(M, D, al)
		w(&b, "      {")
		fmt.sbprintf(&b, "\"alpha\":\"%016x\",\"cant_hi\":\"%016x\",\"q_lo\":\"%016x\",\"q_hi\":\"%016x\"}",
			transmute(u64)al, transmute(u64)cant_hi, transmute(u64)q_iv.lo, transmute(u64)q_iv.hi)
	}
	w(&b, "\n    ],\n")
	p025, _ := ho.beta_upper_tail_interval(M, D, 0.025)
	p_odd, _ := ho.beta_upper_tail_interval(15, 768, 0.04)
	p_odd2, _ := ho.beta_upper_tail_interval(15, 767, 0.04)
	fmt.sbprintf(&b, "    \"p_025_lo\": \"%016x\", \"p_025_hi\": \"%016x\",\n", transmute(u64)p025.lo, transmute(u64)p025.hi)
	fmt.sbprintf(&b, "    \"p_odd_15_768_lo\": \"%016x\", \"p_odd_15_768_hi\": \"%016x\",\n", transmute(u64)p_odd.lo, transmute(u64)p_odd.hi)
	fmt.sbprintf(&b, "    \"p_odd_15_767_lo\": \"%016x\", \"p_odd_15_767_hi\": \"%016x\",\n", transmute(u64)p_odd2.lo, transmute(u64)p_odd2.hi)

	q01, _ := ho.beta_upper_quantile_interval(M, D, 0.01)
	naive_false_pos := 0
	naive_gate_refused := 0
	calib_false_pos := 0
	vec: [D]f64
	vec_scores: [64]struct{ proj, part: f64 }
	for vi in 0 ..< 2000 {
		for k in 0 ..< int(D) {
			vec[k] = rand_normal(&seed)
		}
		proj, part, verr := ho.ood_vector_stats_simd(vec[:], M)
		if verr != .None { os.exit(1) }
		if proj >= 0.025 { naive_false_pos += 1 }
		gn := ho.ood_evaluate_joint_gate(M, D, 0.01, proj, 0.025, 0.2, 0.05, part, 32.0)
		if gn.bulk_collision && gn.verdict == .Refused { naive_gate_refused += 1 }
		gc := ho.ood_evaluate_joint_gate(M, D, 0.01, proj, q01.hi + 1.0e-6, 0.2, 0.05, part, 32.0)
		if gc.accepted_ood { calib_false_pos += 1 }
		if vi < 64 {
			vec_scores[vi] = {proj, part}
		}
	}
	fmt.sbprintf(&b, "    \"random_vecs\": 2000, \"naive_025_exceed\": %d, \"naive_gate_refused\": %d, \"calib_a01_accepted\": %d,\n",
		naive_false_pos, naive_gate_refused, calib_false_pos)
	w(&b, "    \"vec_samples\": [\n")
	for vs, idx in vec_scores {
		if idx > 0 { w(&b, ",\n") }
		w(&b, "      {")
		fmt.sbprintf(&b, "\"proj\":\"%016x\",\"part\":\"%016x\"}", transmute(u64)vs.proj, transmute(u64)vs.part)
	}
	w(&b, "\n    ]\n  },\n")

	// HO-G4: Dialect check summary
	ok_c := abi.Causal_Stamp{source_epoch = 10, available_epoch = 12, origin_root = 0xAA55}
	sat_ex := ho.saturation_doubling_ceiling(ho.interval_point(1.0), ho.interval_point(3.0))
	rs, ok_rs := ho.emit_saturation_receipt(1, sat_ex, ok_c, 0x05)
	rates4 := [4]f64{10.0, 5.0, 2.0, 1.0}
	pa := ho.ladder_validate_and_pin(rates4[:], ho.Interval_F64{4.0, 6.0})
	pb := ho.ladder_validate_and_pin(rates4[:], ho.Interval_F64{1.5, 2.5})
	rc, ok_rc := ho.emit_ladder_contradiction_join(2, pa, pb, ok_c, 0x03)
	pos_inf := transmute(f64)u64(0x7ff0_0000_0000_0000)
	_, ok_inf := ho.emit_pair_scale_receipt(1, ho.Interval_F64{0.0, pos_inf}, 2, ho.interval_point(1.0), ok_c, 1, 1, 1)
	w(&b, "  \"ho_g4_dialect\": {\n")
	fmt.sbprintf(&b, "    \"ocellus_kind\": \"%v\", \"sat_emit_ok\": %v, \"sat_probe_cost\": %d,\n", rs.ocellus, ok_rs, rs.probe_cost)
	fmt.sbprintf(&b, "    \"contradiction_ok\": %v, \"contradiction_belnap\": \"%v\", \"inf_refused\": %v\n", ok_rc, rc.belnap, !ok_inf)
	w(&b, "  }\n}\n")

	if err := os.write_entire_file_from_bytes(out_path, transmute([]u8)strings.to_string(b)); err != nil {
		fmt.eprintfln("write error: %v", err)
		os.exit(1)
	}
}

run_bench :: proc(mode: string, iters: int) {
	if iters < 1 { os.exit(1) }
	lat_ns := make([]f64, iters)
	defer delete(lat_ns)
	rates: [64]f64
	cur := 10000.0
	for i in 0 ..< 64 {
		rates[i] = cur
		cur *= 0.85
	}
	vec: [768]f64
	for i in 0 ..< 768 {
		vec[i] = f64((i % 17) + 1) * 0.05
	}
	sink: u64 = 0
	inner :: 256

	// Warmup
	for w := 0; w < 16; w += 1 {
		if mode == "SAT_DOUBLE" {
			s := ho.saturation_doubling_ceiling(ho.interval_point(1.0), ho.interval_point(3.0))
			sink ~= u64(s.verdict)
		} else if mode == "LADDER_BINSEARCH" {
			p := ho.ladder_pin_prevalidated(rates[:], ho.Interval_F64{rates[20] - 0.1, rates[20] + 0.1})
			sink ~= u64(p.level_k + 1)
		} else if mode == "BETA_EVEN_TAIL" {
			p, _ := ho.beta_upper_tail_interval(16, 768, 0.035)
			sink ~= transmute(u64)p.hi
		} else if mode == "OOD_SIMD_VEC" {
			pr, pt, _ := ho.ood_vector_stats_simd(vec[:], 16)
			sink ~= transmute(u64)pr ~ transmute(u64)pt
		} else if mode == "OOD_JOINT_GATE" {
			g := ho.ood_evaluate_joint_gate(16, 768, 0.01, 0.08, 0.05, 0.2, 0.05, 128.0, 32.0)
			sink ~= u64(g.accepted_ood)
		} else {
			fmt.eprintfln("unknown mode: %s", mode)
			os.exit(1)
		}
	}

	for it := 0; it < iters; it += 1 {
		t0 := time.tick_now()
		for k := 0; k < inner; k += 1 {
			if mode == "SAT_DOUBLE" {
				a1 := 1.0 + f64(k & 7) * 0.01
				a2 := a1 * (2.5 + f64(k & 3) * 0.2)
				s := ho.saturation_doubling_ceiling(ho.interval_point(a1), ho.interval_point(a2))
				sink ~= transmute(u64)s.h_lo ~ transmute(u64)s.h_hi
			} else if mode == "LADDER_BINSEARCH" {
				idx := k & 63
				p := ho.ladder_pin_prevalidated(rates[:], ho.Interval_F64{rates[idx] - 1.0e-5, rates[idx] + 1.0e-5})
				sink ~= u64(p.level_k + 1)
			} else if mode == "BETA_EVEN_TAIL" {
				x := 0.02 + f64(k & 15) * 0.002
				p, _ := ho.beta_upper_tail_interval(16, 768, x)
				sink ~= transmute(u64)p.lo ~ transmute(u64)p.hi
			} else if mode == "OOD_SIMD_VEC" {
				pr, pt, _ := ho.ood_vector_stats_simd(vec[:], 16)
				sink ~= transmute(u64)pr ~ transmute(u64)pt
			} else if mode == "OOD_JOINT_GATE" {
				g := ho.ood_evaluate_joint_gate(16, 768, 0.01, 0.08 + f64(k & 3)*0.01, 0.05, 0.2, 0.05, 128.0, 32.0)
				sink ~= u64(g.accepted_ood) ~ transmute(u64)g.beta_q_hi
			}
		}
		dur := time.tick_since(t0)
		lat_ns[it] = f64(time.duration_nanoseconds(dur)) / f64(inner)
	}
	slice.sort(lat_ns)
	p50 := lat_ns[iters / 2]
	p95 := lat_ns[(iters * 95) / 100]
	p99 := lat_ns[(iters * 99) / 100]
	fmt.print("{")
	fmt.printfln("\"mode\":\"%s\",\"iters\":%d,\"ops_per_iter\":%d,\"p50_ns\":%.3f,\"p95_ns\":%.3f,\"p99_ns\":%.3f,\"sink\":\"%016x\"}",
		mode, iters, inner, p50, p95, p99, sink)
}

main :: proc() {
	if len(os.args) == 3 && os.args[1] == "--functional" {
		run_functional(os.args[2])
		return
	}
	if len(os.args) == 4 && os.args[1] == "--bench" {
		iters, ok := strconv.parse_int(os.args[3])
		if !ok { os.exit(1) }
		run_bench(os.args[2], iters)
		return
	}
	fmt.eprintln("usage: horizon_ocellus --functional <out_json> | --bench <mode> <iters>")
	os.exit(2)
}
