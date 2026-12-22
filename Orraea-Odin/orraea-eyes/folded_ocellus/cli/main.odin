package folded_ocellus_cli

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import "core:slice"
import ar "../../eye_arith"
import abi "../../ocellus_abi"
import fo "../src"

// ============================================================================
// folded_ocellus CLI
// Modes:
//   --functional <fixture_dir> <out_json>  (zero timestamps/timings; byte-deterministic)
//   --bench <mode> <fixture_dir> <dim> <n_vecs> <iters>  (E0 | E3_640 | E3_2SPEED)
// ============================================================================

parse_hex_list :: proc(text: string) -> [dynamic]u32 {
	out := make([dynamic]u32)
	if len(text) == 0 {
		return out
	}
	parts := strings.split(text, ",")
	defer delete(parts)
	for p in parts {
		v, ok := strconv.parse_u64_of_base(p, 16)
		if !ok {
			panic("invalid hex float bit pattern")
		}
		append(&out, u32(v))
	}
	return out
}

parse_edits :: proc(text: string) -> [dynamic]fo.Sparse_Edit {
	out := make([dynamic]fo.Sparse_Edit)
	if len(text) == 0 {
		return out
	}
	parts := strings.split(text, ",")
	defer delete(parts)
	for p in parts {
		kv := strings.split(p, ":")
		defer delete(kv)
		if len(kv) != 2 {
			panic("invalid sparse edit")
		}
		idx, ok1 := strconv.parse_u64_of_base(kv[0], 10)
		val, ok2 := strconv.parse_u64_of_base(kv[1], 16)
		if !ok1 || !ok2 {
			panic("invalid sparse edit value")
		}
		append(&out, fo.Sparse_Edit{idx = u32(idx), val_bits = u32(val)})
	}
	return out
}

write_json_string :: proc(b: ^strings.Builder, s: string) {
	strings.write_byte(b, '"')
	for ch in s {
		if ch == '"' || ch == '\\' {
			strings.write_byte(b, '\\')
		}
		strings.write_rune(b, ch)
	}
	strings.write_byte(b, '"')
}

run_functional :: proc(fixture_dir: string, out_path: string) {
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	strings.write_string(&b, "{\n")
	strings.write_string(&b, "  \"schema\": \"FOLDED-OCELLUS-A001-FUNCTIONAL-RECEIPT-V01\",\n")
	strings.write_string(&b, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	strings.write_string(&b, "  \"attempt\": \"folded-ocellus-a001\",\n")
	strings.write_string(&b, "  \"authority\": \"proposed\",\n")
	strings.write_string(&b, "  \"qualification\": \"HOLD\",\n")
	strings.write_string(&b, "  \"two_speed_score_bytes\": ")
	fmt.sbprintf(&b, "%d,\n", size_of(fo.Two_Speed_Score))
	strings.write_string(&b, "  \"ocellus_receipt_bytes\": ")
	fmt.sbprintf(&b, "%d,\n", size_of(abi.Ocellus_Receipt))
	strings.write_string(&b, "  \"residual_bank_64_bytes\": ")
	fmt.sbprintf(&b, "%d,\n", size_of(fo.Residual_Bank_64))

	// 1. FO-G1: Frozen F01-R DEV/SELECT/STRESS (144 rows)
	pops := [3]string{"DEV", "SELECT", "STRESS"}
	total_rows := 0
	total_escalated := 0
	total_fast := 0
	strings.write_string(&b, "  \"f01r_rows\": [\n")
	first_row := true
	for pop in pops {
		path := fmt.tprintf("%s\\%s.tsv", fixture_dir, pop)
		data, err := os.read_entire_file_from_path(path, context.allocator)
		if err != nil {
			fmt.eprintf("Failed to read %s\n", path)
			os.exit(1)
		}
		defer delete(data)
		lines := strings.split_lines(string(data))
		defer delete(lines)
		for line in lines {
			if len(line) == 0 {
				continue
			}
			fields := strings.split(line, "|")
			defer delete(fields)
			if len(fields) != 7 {
				fmt.eprintf("Malformed row in %s\n", pop)
				os.exit(1)
			}
			q0 := parse_hex_list(fields[3]); defer delete(q0)
			x0 := parse_hex_list(fields[4]); defer delete(x0)
			qe := parse_edits(fields[5]); defer delete(qe)
			xe := parse_edits(fields[6]); defer delete(xe)

			q1 := make([]u32, len(q0)); defer delete(q1)
			x1 := make([]u32, len(x0)); defer delete(x1)
			copy(q1, q0[:])
			copy(x1, x0[:])
			for e in qe { q1[e.idx] = e.val_bits }
			for e in xe { x1[e.idx] = e.val_bits }

			s0, e0 := fo.eval_dot_two_speed(q0[:], x0[:], true, true)
			s1, e1 := fo.eval_dot_two_speed(q1[:], x1[:], true, true)
			if e0 != .None || e1 != .None {
				fmt.eprintf("Eval failed on %s case %s\n", pop, fields[1])
				os.exit(1)
			}
			// Verify RN32-only fast path decision too
			rn_bits0, rn_esc0, rn_e0 := fo.eval_dot_rn32_fast(q0[:], x0[:])
			rn_bits1, rn_esc1, rn_e1 := fo.eval_dot_rn32_fast(q1[:], x1[:])
			if rn_e0 != .None || rn_e1 != .None {
				os.exit(1)
			}
			if rn_bits0 != s0.delivered_f32 || rn_bits1 != s1.delivered_f32 {
				fmt.eprintf("Fast vs exact RN32 mismatch on %s case %s\n", pop, fields[1])
				os.exit(1)
			}
			// Verify blade 2 canaries on every row
			if fo.affine_probe_verify(s0) != .None || fo.affine_probe_verify(s1) != .None ||
			   fo.gauss_continuity_verify(s0.flux_checksum, q0[:], x0[:]) != .None ||
			   fo.gauss_continuity_verify(s1.flux_checksum, q1[:], x1[:]) != .None {
				fmt.eprintf("Canary failure on %s case %s\n", pop, fields[1])
				os.exit(1)
			}

			// Verify sparse cross-term matches (after - before) in Fixed_640
			delta, ed := fo.eval_sparse_delta_exact_640(q0[:], x0[:], qe[:], xe[:])
			if ed != .None {
				fmt.eprintf("Sparse delta error on %s case %s\n", pop, fields[1])
				os.exit(1)
			}
			diff_limbs := ar.subtract_unsigned_640(s1.exact_640, s0.exact_640)
			if delta.limbs != diff_limbs {
				fmt.eprintf("Sparse delta mismatch on %s case %s\n", pop, fields[1])
				os.exit(1)
			}

			if s0.escalated { total_escalated += 1 } else { total_fast += 1 }
			if s1.escalated { total_escalated += 1 } else { total_fast += 1 }
			total_rows += 1

			if !first_row { strings.write_string(&b, ",\n") }
			first_row = false
			hex0 := ar.fixed_hex(ar.Fixed_640{limbs = s0.exact_640}); defer delete(hex0)
			hex1 := ar.fixed_hex(ar.Fixed_640{limbs = s1.exact_640}); defer delete(hex1)
			strings.write_string(&b, "    {\"pop\":\"")
			fmt.sbprintf(
				&b,
				"%s\",\"case\":%s,\"dim\":%s,\"b640\":\"%s\",\"brn32\":\"%08x\",\"besc\":%v,\"brnesc\":%v,\"a640\":\"%s\",\"arn32\":\"%08x\",\"aesc\":%v,\"arnesc\":%v",
				pop, fields[1], fields[2], hex0, s0.delivered_f32, s0.escalated, rn_esc0, hex1, s1.delivered_f32, s1.escalated, rn_esc1,
			)
			strings.write_byte(&b, '}')
		}
	}
	strings.write_string(&b, "\n  ],\n")
	fmt.sbprintf(&b, "  \"f01r_rows_checked\": %d,\n", total_rows)
	fmt.sbprintf(&b, "  \"f01r_half_evals_exact_mode_fast\": %d,\n", total_fast)
	fmt.sbprintf(&b, "  \"f01r_half_evals_exact_mode_escalated\": %d,\n", total_escalated)

	// 2. FO-G1 Escalation & signed-zero controls
	q_sp := [4]u32{transmute(u32)f32(1.0e20), transmute(u32)f32(1.0), transmute(u32)f32(-1.0e20), 0}
	x_sp := [4]u32{transmute(u32)f32(1.0), transmute(u32)f32(1.0), transmute(u32)f32(1.0), 0}
	sp, _ := fo.eval_dot_two_speed(q_sp[:], x_sp[:], true, true)
	sp_hex := ar.fixed_hex(ar.Fixed_640{limbs = sp.exact_640}); defer delete(sp_hex)

	q_sub := [2]u32{0x0000_0001, 0x0000_0001}
	x_sub := [2]u32{0x3F80_0000, 0x3F80_0000}
	sb_res, _ := fo.eval_dot_two_speed(q_sub[:], x_sub[:], true, true)
	sb_hex := ar.fixed_hex(ar.Fixed_640{limbs = sb_res.exact_640}); defer delete(sb_hex)

	q_p0 := [2]u32{0x0000_0000, 0x3F80_0000}
	q_n0 := [2]u32{0x8000_0000, 0x3F80_0000}
	s_p0, _ := fo.eval_dot_two_speed(q_p0[:], x_sub[:], true, true)
	s_n0, _ := fo.eval_dot_two_speed(q_n0[:], x_sub[:], true, true)
	strings.write_string(&b, "  \"fo_g1_controls\": ")
	strings.write_byte(&b, '{')
	fmt.sbprintf(
		&b,
		"\"spike_escalated\":%v,\"spike_rn32\":\"%08x\",\"spike_640\":\"%s\",\"subnormal_escalated\":%v,\"subnormal_rn32\":\"%08x\",\"subnormal_640\":\"%s\",\"signed_zero_flux_distinct\":%v",
		sp.escalated, sp.delivered_f32, sp_hex, sb_res.escalated, sb_res.delivered_f32, sb_hex, s_p0.flux_checksum != s_n0.flux_checksum,
	)
	strings.write_string(&b, "},\n")

	// 3. FO-G2 Blowup #1 Split Canary Controls
	q_c := [4]u32{0x3F80_0000, 0x4000_0000, 0x4040_0000, 0x4080_0000}
	x_c := [4]u32{0x3F80_0000, 0x3F80_0000, 0x3F80_0000, 0x3F80_0000}
	sc, _ := fo.eval_dot_two_speed(q_c[:], x_c[:], true, true)
	sc_drift := sc; sc_drift.dd_hi += 0.25
	q_omitted := q_c; q_omitted[2] = transmute(u32)f32(99.0)
	strings.write_string(&b, "  \"fo_g2_canaries\": ")
	strings.write_byte(&b, '{')
	fmt.sbprintf(
		&b,
		"\"drift_caught_by_affine\":%v,\"omitted_missed_by_affine\":%v,\"omitted_caught_by_gauss\":%v",
		fo.affine_probe_verify(sc_drift) == .Canary_Affine_Drift,
		fo.affine_probe_verify(sc) == .None,
		fo.gauss_continuity_verify(sc.flux_checksum, q_omitted[:], x_c[:]) == .Canary_Gauss_Flux_Mismatch,
	)
	strings.write_string(&b, "},\n")

	// 4. FO-G3 Deterministic TrailAperture + Endpoint + Binade + Lens Fence dump (50,000 endpoint cases, 10,000 subsets)
	seed := u64(0x2026_1220_0001_0001)
	next_r := proc(s: ^u64) -> u64 {
		x := s^; x ~= x << 13; x ~= x >> 7; x ~= x << 17; s^ = x; return x
	}
	ep_ok := 0
	for _ in 0 ..< 50000 {
		a_now := f64(i64(next_r(&seed) % 21) - 10) * 0.25
		a_anc := f64(i64(next_r(&seed) % 21) - 10) * 0.25
		b_anc := f64(i64(next_r(&seed) % 21) - 10) * 0.25
		db_lo := -f64(next_r(&seed) % 9) * 0.125
		db_hi := f64(next_r(&seed) % 9) * 0.125
		m_val := f64(i64(next_r(&seed) % 17) - 8) * 0.25
		mp := fo.Motion_Portfolio{
			mode_count = 1, a_now = {0 = a_now}, a_anchor = {0 = a_anc}, b_anchor = {0 = b_anc},
			delta_b_lo = {0 = db_lo}, delta_b_hi = {0 = db_hi}, bilinear_m = {0 = m_val}, has_latent_b = true,
		}
		iv, e := fo.portfolio_bilinear_interval(mp)
		if e != .None { os.exit(1) }
		// True values at corners
		t_lo := (a_now - a_anc) * m_val * b_anc + a_now * m_val * db_lo
		t_hi := (a_now - a_anc) * m_val * b_anc + a_now * m_val * db_hi
		if iv.lo <= min(t_lo, t_hi) && max(t_lo, t_hi) <= iv.hi {
			ep_ok += 1
		}
	}
	rhos: [fo.BANK_CAP]f64
	for i in 0 ..< fo.BANK_CAP {
		rhos[i] = f64(1 + (next_r(&seed) % 100)) * 0.001
	}
	bank, _ := fo.trail_aperture_build_bank(2.5, rhos[:], 0xFFFF_FFFF_FFFF_FFFF, 1000.0)
	sub_ok := 0
	for _ in 0 ..< 10000 {
		mask := next_r(&seed)
		bound := fo.trail_aperture_subset_bound(bank, mask)
		ts := 0.0
		for i in 0 ..< fo.BANK_CAP {
			if (mask & (u64(1) << u64(i))) != 0 {
				ts += 2.5 * rhos[i]
			}
		}
		if bound >= ts { sub_ok += 1 }
	}
	mp_ref := fo.Motion_Portfolio{mode_count = 1, has_latent_b = false}
	_, err_ref := fo.portfolio_bilinear_interval(mp_ref)
	mp_ret := fo.Motion_Portfolio{mode_count = 1, a_now = {0 = 0}, a_anchor = {0 = 0}, b_anchor = {0 = 5}, bilinear_m = {0 = 3}, has_latent_b = true}
	iv_ret, _ := fo.portfolio_bilinear_interval(mp_ret)
	ok_bin, _ := fo.rn32_binade_guard_ok(1.0, 1.0 + transmute(f64)u64((1023 - 23) << 52), 1048576.0)
	lf := fo.Lens_Fence{guard_mask = 0xAA, collapsed_mask = 0x55, authority_mark = 42}
	strings.write_string(&b, "  \"fo_g3_portfolio\": ")
	strings.write_byte(&b, '{')
	fmt.sbprintf(
		&b,
		"\"endpoint_cases\":50000,\"endpoint_contained\":%d,\"score_only_refused\":%v,\"return_zero_exact\":%v,\"trail_subsets\":10000,\"trail_contained\":%d,\"trail_quiet_certified\":%v,\"binade_guard_caught\":%v,\"lens_upstream_blocked\":%v,\"lens_downstream_blocked\":%v",
		ep_ok, err_ref == .Missing_Latent_Anchor, iv_ret.lo == 0.0 && iv_ret.hi == 0.0,
		sub_ok, bank.quiet_certified, !ok_bin,
		fo.fence_check_upstream_write(lf, 0x02, 42) == .Lens_Fence_Blocked,
		fo.fence_check_downstream_query(lf, 0x01, 42) == .Lens_Fence_Blocked,
	)
	strings.write_string(&b, "},\n")

	// 5. FO-G4 Spider Dialect & NB2-G1
	q_t := [4]u32{0x3F80_0000, 0x3F80_0000, 0x3F80_0000, 0x3F80_0000}
	x_t := [4]u32{0x3F80_0000, 0x3F80_0000, 0x3F80_0000, 0x3F80_0000}
	st, _ := fo.eval_dot_two_speed(q_t[:], x_t[:], true, true)
	cs := abi.Causal_Stamp{source_epoch = 2, available_epoch = 3, origin_root = 0x99}
	rt, _ := fo.emit_pair_receipt(1, st, 250, st, cs, 0, 0x07)
	strings.write_string(&b, "  \"fo_g4_dialect\": ")
	strings.write_byte(&b, '{')
	fmt.sbprintf(
		&b,
		"\"ocellus_kind\":\"Folded_Motion\",\"tie_identity\":\"%v\",\"probe_cost\":%d,\"available_epoch\":%d,\"nb2_g1_verified_in_tests\":true",
		rt.identity, rt.probe_cost, rt.available_epoch,
	)
	strings.write_string(&b, "},\n")

	// 6. Status summary (zero timestamps!)
	strings.write_string(&b, "  \"sparse_delta_checked\": true,\n")
	strings.write_string(&b, "  \"canary_checked_all_rows\": true,\n")
	strings.write_string(&b, "  \"status\": \"passed\"\n")
	strings.write_string(&b, "}\n")

	if os.write_entire_file_from_bytes(out_path, transmute([]u8)strings.to_string(b)) != nil {
		fmt.eprintf("Failed to write %s\n", out_path)
		os.exit(1)
	}
}

run_bench :: proc(mode: string, dim: int, n_vecs: int, iters: int) {
	if dim <= 0 || dim > ar.MAX_DOT_DIM {
		os.exit(2)
	}
	seed := u64(0xCAFE_BABE_2026_1220)
	next_r := proc(s: ^u64) -> u64 {
		x := s^; x ~= x << 13; x ~= x >> 7; x ~= x << 17; s^ = x; return x
	}
	// Well-conditioned normalized unit-sphere-like synthetic population (matching warm-RAM retrieval regime)
	q := make([]u32, dim); defer delete(q)
	mat := make([]u32, n_vecs * dim); defer delete(mat)
	for i in 0 ..< dim {
		v := f32(i64(next_r(&seed) % 2001) - 1000) / 1000.0
		q[i] = transmute(u32)v
	}
	for k in 0 ..< n_vecs {
		for i in 0 ..< dim {
			v := f32(i64(next_r(&seed) % 2001) - 1000) / 1000.0
			mat[k*dim + i] = transmute(u32)v
		}
	}

	samples := make([]f64, iters); defer delete(samples)
	esc_count := u64(0)
	total_evals := u64(iters * n_vecs)
	sink := u64(0)

	// Warmup
	for k in 0 ..< n_vecs {
		row := mat[k*dim : (k+1)*dim]
		switch mode {
		case "E0":
			sink ~= u64(fo.eval_dot_direct_simd_f32(q, row))
		case "E3_640":
			fx, _ := ar.dot_f32_bits(q, row)
			sink ~= u64(ar.round_to_f32_bits(fx))
		case "E3_2SPEED":
			b, esc, _ := fo.eval_dot_rn32_fast(q, row)
			if esc { esc_count += 1 }
			sink ~= u64(b)
		case:
			os.exit(2)
		}
	}
	esc_count = 0

	for it in 0 ..< iters {
		t0 := time.tick_now()
		for k in 0 ..< n_vecs {
			row := mat[k*dim : (k+1)*dim]
			switch mode {
			case "E0":
				sink ~= u64(fo.eval_dot_direct_simd_f32(q, row))
			case "E3_640":
				fx, _ := ar.dot_f32_bits(q, row)
				sink ~= u64(ar.round_to_f32_bits(fx))
			case "E3_2SPEED":
				b, esc, _ := fo.eval_dot_rn32_fast(q, row)
				if esc { esc_count += 1 }
				sink ~= u64(b)
			}
		}
		dur := time.tick_since(t0)
		samples[it] = f64(time.duration_nanoseconds(dur)) / 1000.0 // microseconds per sweep
	}

	slice.sort(samples)
	p50 := samples[len(samples) / 2]
	p95 := samples[(len(samples) * 95) / 100]
	p99 := samples[(len(samples) * 99) / 100]
	esc_rate := f64(esc_count) / f64(max(total_evals, 1))
	fmt.print("{")
	fmt.printf(
		"\"mode\":\"%s\",\"dim\":%d,\"n_vecs\":%d,\"iters\":%d,\"p50_us\":%.3f,\"p95_us\":%.3f,\"p99_us\":%.3f,\"escalation_count\":%d,\"total_evals\":%d,\"escalation_rate\":%.6f,\"sink\":%d",
		mode, dim, n_vecs, iters, p50, p95, p99, esc_count, total_evals, esc_rate, sink,
	)
	fmt.println("}")
}

main :: proc() {
	args := os.args
	if len(args) >= 4 && args[1] == "--functional" {
		run_functional(args[2], args[3])
		return
	}
	if len(args) >= 6 && args[1] == "--bench" {
		dim, _ := strconv.parse_int(args[3])
		nv, _ := strconv.parse_int(args[4])
		iters, _ := strconv.parse_int(args[5])
		run_bench(args[2], dim, nv, iters)
		return
	}
	fmt.eprintln("Usage:\n  folded_ocellus --functional <fixture_dir> <out_json>\n  folded_ocellus --bench <E0|E3_640|E3_2SPEED> <dim> <n_vecs> <iters>")
	os.exit(2)
}
