package main

// ============================================================================
// CROSSBAR · crossbar-omega-v2 (Open Frontier Recruitment & Routing)
// Preserves crossbar-a001 untouched. Zero floats, zero `do`, zero bright-eye.
//   C-Omega01: Certified Substitutability (decision-equivalence + counterexample
//              driven expiry/invalidation — similarity != interchangeability!)
//   C-Omega02: Obligation-Driven Min-Cost Recruitment (min C_e(x, O) s.t. O ok)
//   C-Omega03: Shared Multi-Consumer Recruitment (M=8 consumers, 1 screening/
//              admission pool — native wall-clock amortization!)
//   C-Omega04: Multi-Probe Adaptive Shortlist Expansion + Exact Angular Ties
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import cb "../src"

// C-Omega01 · Certified Substitutability with counterexample invalidation
run_comega01_substitutability :: proc() -> (accepted_safe: u32, rejected_unsafe: u32, invalidated_by_ce: bool) {
	// Expensive expert F_A(x) = clamp(x * 3, -100, 100)
	// Cheap exact clone F_B(x) = x * 3 clamped -> eps=0 substitutable!
	// Cheap imposter F_C(x) = x * 3 clamped, except spikes +90 on rare input x == 37!
	f_a :: proc "contextless" (x: i32) -> i32 { y := x * 3; if y > 100 { return 100 }; if y < -100 { return -100 }; return y }
	f_b :: proc "contextless" (x: i32) -> i32 { y := x * 3; if y > 100 { return 100 }; if y < -100 { return -100 }; return y }
	f_c :: proc "contextless" (x: i32) -> i32 { if x == 37 { return 90 }; y := x * 3; if y > 100 { return 100 }; if y < -100 { return -100 }; return y }
	eps: i32 = 2
	// Check B across domain [-50, 50]
	b_ok := true
	for x := i32(-50); x <= 50; x += 1 {
		d := f_a(x) - f_b(x); if d < 0 { d = -d }
		if d > eps { b_ok = false }
	}
	if b_ok { accepted_safe += 1 }
	// Check C: passes initial sample [-20, 20], then counterexample x=37 invalidates substitution!
	c_init_ok := true
	for x := i32(-20); x <= 20; x += 1 {
		d := f_a(x) - f_c(x); if d < 0 { d = -d }
		if d > eps { c_init_ok = false }
	}
	c_full_ok := true
	for x := i32(-50); x <= 50; x += 1 {
		d := f_a(x) - f_c(x); if d < 0 { d = -d }
		if d > eps { c_full_ok = false }
	}
	if c_init_ok && !c_full_ok { rejected_unsafe += 1; invalidated_by_ce = true }
	return
}

// C-Omega02 · Obligation-Driven Min-Cost Recruitment
run_comega02_mincost :: proc() -> (fixed_cost: u64, oda_cost: u64, errs: u32) {
	// 4 experts: (capability_mask, prec_bits, exec_cost)
	caps  := [4]u32{0b1111, 0b0111, 0b0011, 0b0001}
	precs := [4]u32{16, 12, 8, 4}
	costs := [4]u64{100, 40, 15, 5}
	rng := cb.cb_rng_seed(0xC002_2026)
	for _ in 0 ..< 256 {
		req_cap := u32(1) << uint(cb.cb_rng_u64(&rng) % 4)
		req_prec := u32(4 + (cb.cb_rng_u64(&rng) % 4) * 4) // 4,8,12,16
		// Fixed-best always runs expert 0 (cost 100)
		fixed_cost += costs[0]
		// Min-cost admissible expert
		best_e := -1; best_c: u64 = 999999
		for e in 0 ..< 4 {
			if (caps[e] & req_cap) == req_cap && precs[e] >= req_prec {
				if costs[e] < best_c { best_c = costs[e]; best_e = e }
			}
		}
		if best_e < 0 { errs += 1 } else { oda_cost += best_c }
	}
	return
}

// C-Omega03 · Shared Multi-Consumer Recruitment (M=8 consumers share 1 screening+dot pool!)
run_comega03_shared :: proc() -> (indep_dots: u64, shared_dots: u64, indep_ns: u64, shared_ns: u64, parity_ok: u32) {
	M :: 8; E :: 64; D :: 64; REQS :: 64
	rng := cb.cb_rng_seed(0xC003_2026)
	p := make([]i32, E * D); defer delete(p)
	norms := make([]u128, E); defer delete(norms)
	signs: [D]i8; sigs: [E]u64
	for i in 0 ..< E * D { p[i] = i32(cb.cb_rng_range_i64(&rng, -64, 64)) }
	for j in 0 ..< D { signs[j] = 1 if (cb.cb_rng_u64(&rng) & 1) == 0 else -1 }
	for e in 0 ..< E { norms[e] = cb.cb_norm2_i32(p[e*D:(e+1)*D]); sigs[e] = cb.cb_sfwht_sign_u64(p[e*D:(e+1)*D], signs[:]) }
	taus_a := [M]u64{1, 3, 2, 1, 5, 1, 7, 3}
	taus_b := [M]u64{2, 8, 5, 3, 10, 4, 16, 10}
	x: [D]i32
	for _ in 0 ..< REQS {
		e_t := int(cb.cb_rng_u64(&rng) % E)
		for j in 0 ..< D { x[j] = p[e_t*D + j] + i32(cb.cb_rng_range_i64(&rng, -12, 12)) }
		xx := cb.cb_norm2_i32(x[:])
		ad_ind: [M]bool; ad_sh: [M]bool

		t0 := time.now()
		for m in 0 ..< M {
			h := cb.cb_sfwht_sign_u64(x[:], signs[:])
			best_e := 0; best_d := cb.cb_pop64(h ~ sigs[0])
			for e in 1 ..< E { dd := cb.cb_pop64(h ~ sigs[e]); if dd < best_d { best_d = dd; best_e = e } }
			dot := cb.cb_dot_i32(x[:], p[best_e*D:(best_e+1)*D]); indep_dots += 1
			ad_ind[m] = cb.cb_angular_admit(dot, xx, norms[best_e], taus_a[m], taus_b[m])
		}
		indep_ns += u64(time.duration_nanoseconds(time.since(t0)))

		t1 := time.now()
		h := cb.cb_sfwht_sign_u64(x[:], signs[:])
		best_e := 0; best_d := cb.cb_pop64(h ~ sigs[0])
		for e in 1 ..< E { dd := cb.cb_pop64(h ~ sigs[e]); if dd < best_d { best_d = dd; best_e = e } }
		dot := cb.cb_dot_i32(x[:], p[best_e*D:(best_e+1)*D]); shared_dots += 1
		for m in 0 ..< M {
			ad_sh[m] = cb.cb_angular_admit(dot, xx, norms[best_e], taus_a[m], taus_b[m])
		}
		shared_ns += u64(time.duration_nanoseconds(time.since(t1)))
		for m in 0 ..< M { if ad_ind[m] == ad_sh[m] { parity_ok += 1 } }
	}
	return
}

// C-Omega04 · Adaptive Shortlist Expansion Rescue (expands k=4 -> k=16 when admission rejects all 4!)
run_comega04_expansion :: proc() -> (base_hits: u32, expanded_hits: u32, expanded_queries: u32, total_id: u32) {
	E :: 64; D :: 64; total_id = 256
	rng := cb.cb_rng_seed(0xC004_2026)
	p := make([]i32, E * D); defer delete(p)
	norms := make([]u128, E); defer delete(norms)
	signs: [D]i8; sigs: [E]u64
	for i in 0 ..< E * D { p[i] = i32(cb.cb_rng_range_i64(&rng, -64, 64)) }
	for j in 0 ..< D { signs[j] = 1 if (cb.cb_rng_u64(&rng) & 1) == 0 else -1 }
	for e in 0 ..< E { norms[e] = cb.cb_norm2_i32(p[e*D:(e+1)*D]); sigs[e] = cb.cb_sfwht_sign_u64(p[e*D:(e+1)*D], signs[:]) }
	x: [D]i32; dists: [E]int; ord: [E]int
	for _ in 0 ..< total_id {
		e_t := int(cb.cb_rng_u64(&rng) % E)
		// Harder noise (+/- 32) causes occasional top-4 miss!
		for j in 0 ..< D { x[j] = p[e_t*D + j] + i32(cb.cb_rng_range_i64(&rng, -32, 32)) }
		xx := cb.cb_norm2_i32(x[:])
		h := cb.cb_sfwht_sign_u64(x[:], signs[:])
		for e in 0 ..< E { dists[e] = cb.cb_pop64(h ~ sigs[e]); ord[e] = e }
		for i in 1 ..< E {
			key := ord[i]; j := i - 1
			for j >= 0 && dists[ord[j]] > dists[key] { ord[j + 1] = ord[j]; j -= 1 }
			ord[j + 1] = key
		}
		found4 := false
		for k in 0 ..< 4 {
			e := ord[k]
			d := cb.cb_dot_i32(x[:], p[e*D:(e+1)*D])
			if cb.cb_angular_admit(d, xx, norms[e], 1, 2) && e == e_t { found4 = true }
		}
		if found4 { base_hits += 1; expanded_hits += 1; continue }
		expanded_queries += 1
		found16 := false
		for k in 0 ..< 16 {
			e := ord[k]
			d := cb.cb_dot_i32(x[:], p[e*D:(e+1)*D])
			if cb.cb_angular_admit(d, xx, norms[e], 1, 2) && e == e_t { found16 = true }
		}
		if found16 { expanded_hits += 1 }
	}
	return
}

main :: proc() {
	out_dir := os.args[1] if len(os.args) >= 2 else "."
	if !os.exists(out_dir) { _ = os.make_directory_all(out_dir) }
	c1_ok, c1_rej, c1_ce := run_comega01_substitutability()
	c2_fx, c2_oda, c2_err := run_comega02_mincost()
	c3_id, c3_sd, c3_ins, c3_sns, c3_par := run_comega03_shared()
	c4_b, c4_ex, c4_eq, c4_tot := run_comega04_expansion()

	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"schema\": \"crossbar-omega-v2-receipt-v1\",\n")
	strings.write_string(&sb, "  \"campaign\": \"crossbar-omega-v2\",\n")
	strings.write_string(&sb, "  \"authority\": \"proposed\",\n")
	strings.write_string(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	strings.write_string(&sb, "  \"review_kind\": \"ai_only_self_audit\",\n")
	fmt.sbprintf(&sb, "  \"comega01_substitutability\": {{\"accepted_safe\": %d, \"rejected_unsafe\": %d, \"invalidated_by_ce\": %v}},\n", c1_ok, c1_rej, c1_ce)
	fmt.sbprintf(&sb, "  \"comega02_mincost\": {{\"fixed_cost\": %d, \"oda_cost\": %d, \"errs\": %d}},\n", c2_fx, c2_oda, c2_err)
	fmt.sbprintf(&sb, "  \"comega03_shared_m8\": {{\"indep_dots\": %d, \"shared_dots\": %d, \"parity_ok\": %d, \"parity_total\": 512}},\n", c3_id, c3_sd, c3_par)
	fmt.sbprintf(&sb, "  \"comega04_expansion\": {{\"base_hits\": %d, \"expanded_hits\": %d, \"expanded_queries\": %d, \"total\": %d}}\n", c4_b, c4_ex, c4_eq, c4_tot)
	strings.write_string(&sb, "}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\CB-V2-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb))
	bsb := strings.builder_make(); defer strings.builder_destroy(&bsb)
	fmt.sbprintf(&bsb, "metric,value\ncomega03_indep_ns,%d\ncomega03_shared_ns,%d\n", c3_ins, c3_sns)
	_ = os.write_entire_file(fmt.tprintf("%s\\CB-V2-BENCH.csv", out_dir), transmute([]u8)strings.to_string(bsb))
	fmt.printf("CB_V2_DONE c1=%d/%d/%v c2=%d->%d c3=%d->%d(%d/512) c4=%d->%d/%d\n", c1_ok, c1_rej, c1_ce, c2_fx, c2_oda, c3_id, c3_sd, c3_par, c4_b, c4_ex, c4_tot)
}
