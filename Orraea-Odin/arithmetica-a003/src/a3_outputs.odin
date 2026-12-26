package arithmetica_a003

// ARITHMETICA-a003 · output writers (cold, non-hot: formatted text and binary dumps)

import "core:fmt"
import "core:os"
import "core:strings"

A3_SRC_SHA :: #config(A3_SRC_SHA, "unset")

a3_write_recs :: proc(path: string, recs: []A3_Episode_Rec_64) -> bool {
	if len(recs) == 0 { return os.write_entire_file(path, nil) == nil }
	raw := ([^]u8)(raw_data(recs))[:len(recs) * size_of(A3_Episode_Rec_64)]
	return os.write_entire_file(path, raw) == nil
}

a3_write_wits :: proc(path: string, w: []A3_Witness) -> bool {
	if len(w) == 0 { return os.write_entire_file(path, nil) == nil }
	raw := ([^]u8)(raw_data(w))[:len(w) * size_of(A3_Witness)]
	return os.write_entire_file(path, raw) == nil
}

a3_write_u16s :: proc(path: string, v: []u16) -> bool {
	if len(v) == 0 { return os.write_entire_file(path, nil) == nil }
	raw := ([^]u8)(raw_data(v))[:len(v) * 2]
	return os.write_entire_file(path, raw) == nil
}

a3_write_text :: proc(path: string, sb: ^strings.Builder) -> bool {
	txt := strings.to_string(sb^)
	return os.write_entire_file(path, transmute([]u8)txt) == nil
}

a3_op_name :: proc(op: u16) -> string {
	switch op {
	case A3_OP_P_RAW_BM:   return "P.raw_bm257"
	case A3_OP_P_EYE:      return "P.interval_eye_stern_brocot"
	case A3_OP_P_POLY:     return "P.polyphase_known_phase"
	case A3_OP_P_POLY_UNK: return "P.polyphase_unknown_alignment"
	case A3_OP_P_BM_OFF:   return "P.polyphase_bm_disabled"
	case A3_OP_P_LCM_OFF:  return "P.polyphase_lcm_disabled"
	case A3_OP_P_FIBERREC: return "P.polyphase_fiber_recurrence"
	case A3_OP_P_RANDPART: return "P.polyphase_random_partition"
	case A3_OP_P_WRONGM:   return "P.polyphase_wrong_multiplicity"
	case A3_OP_S_LCM:      return "S.order_lcm"
	case A3_OP_S_MAX:      return "S.order_max_sham"
	case A3_OP_L_ZERO:     return "L.zero"
	case A3_OP_L_LAG1:     return "L.lag1"
	case A3_OP_L_DAMPED:   return "L.damped"
	case A3_OP_L_AR4:      return "L.ar4_ridge"
	case A3_OP_L_GEM:      return "L.gemini_k2_gated"
	case A3_OP_L_GEMUNG:   return "L.gemini_k2_ungated"
	case A3_OP_D_BM:       return "D.faculty_bm"
	case A3_OP_D_CLOCK:    return "D.faculty_clock"
	case A3_OP_D_LOCATE:   return "D.faculty_locate"
	case A3_OP_D_SHAM:     return "D.sham_stub"
	}
	return "unknown"
}

a3_impl_id :: proc(op: u16) -> u64 {
	name := a3_op_name(op)
	h := a3_fnv_bytes(transmute([]u8)name)
	src := A3_SRC_SHA
	return a3_mix64(h, a3_fnv_bytes(transmute([]u8)src))
}

A3_Wit_Agg :: struct {
	op        : u16,
	n         : u64,
	executed  : u64,
	refused   : u64,
	cnt_sum   : [4]u64,
	cnt_min   : [4]u32,
	cnt_max   : [4]u32,
	chain_in  : u64,
	chain_out : u64,
	chain_int : u64,
	first     : [3]A3_Witness,
	n_first   : int,
}

a3_wit_aggregate :: proc(aggs: ^[dynamic]A3_Wit_Agg, ws: []A3_Witness) {
	for w in ws {
		idx := -1
		for i in 0 ..< len(aggs) { if aggs[i].op == w.op_id { idx = i; break } }
		if idx < 0 {
			append(aggs, A3_Wit_Agg{op = w.op_id, cnt_min = {0xFFFF_FFFF, 0xFFFF_FFFF, 0xFFFF_FFFF, 0xFFFF_FFFF}})
			idx = len(aggs) - 1
		}
		a := &aggs[idx]
		a.n += 1
		if w.executed != 0 { a.executed += 1 }
		if w.refused != 0 { a.refused += 1 }
		for k in 0 ..< 4 {
			a.cnt_sum[k] += u64(w.cnt[k])
			if w.cnt[k] < a.cnt_min[k] { a.cnt_min[k] = w.cnt[k] }
			if w.cnt[k] > a.cnt_max[k] { a.cnt_max[k] = w.cnt[k] }
		}
		a.chain_in = a3_mix64(a.chain_in, w.in_digest)
		a.chain_out = a3_mix64(a.chain_out, w.out_digest)
		a.chain_int = a3_mix64(a.chain_int, w.inter_digest)
		if a.n_first < 3 { a.first[a.n_first] = w; a.n_first += 1 }
	}
}

a3_write_witness_json :: proc(path: string, aggs: []A3_Wit_Agg, extra_note: string) -> bool {
	sb := strings.builder_make()
	defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb, "{{\n  \"schema\": \"arithmetica-a003-operator-execution-witnesses-v1\",\n")
	fmt.sbprintf(&sb, "  \"attempt\": \"a003\",\n  \"source_sha256_of_hot_files\": \"%s\",\n", A3_SRC_SHA)
	fmt.sbprintf(&sb, "  \"note\": \"%s\",\n  \"operators\": [\n", extra_note)
	for i in 0 ..< len(aggs) {
		a := aggs[i]
		fmt.sbprintf(&sb, "    {{\"op_id\": %d, \"name\": \"%s\", \"implementation_id\": \"%016x\", \"invocations\": %d, \"executed\": %d, \"refused\": %d,\n",
			a.op, a3_op_name(a.op), a3_impl_id(a.op), a.n, a.executed, a.refused)
		fmt.sbprintf(&sb, "     \"counters_sum\": [%d, %d, %d, %d], \"counters_min\": [%d, %d, %d, %d], \"counters_max\": [%d, %d, %d, %d],\n",
			a.cnt_sum[0], a.cnt_sum[1], a.cnt_sum[2], a.cnt_sum[3], a.cnt_min[0], a.cnt_min[1], a.cnt_min[2], a.cnt_min[3],
			a.cnt_max[0], a.cnt_max[1], a.cnt_max[2], a.cnt_max[3])
		fmt.sbprintf(&sb, "     \"digest_chain_input\": \"%016x\", \"digest_chain_output\": \"%016x\", \"digest_chain_intermediate\": \"%016x\",\n", a.chain_in, a.chain_out, a.chain_int)
		fmt.sbprintf(&sb, "     \"first_witnesses\": [")
		for k in 0 ..< a.n_first {
			w := a.first[k]
			c2 := "," if k + 1 < a.n_first else ""
			fmt.sbprintf(&sb, "{{\"input_digest\": \"%016x\", \"output_digest\": \"%016x\", \"intermediate_digest\": \"%016x\", \"counters\": [%d, %d, %d, %d], \"refused\": %d}}%s",
				w.in_digest, w.out_digest, w.inter_digest, w.cnt[0], w.cnt[1], w.cnt[2], w.cnt[3], w.refused, c2)
		}
		c3 := "," if i + 1 < len(aggs) else ""
		fmt.sbprintf(&sb, "]}}%s\n", c3)
	}
	fmt.sbprintf(&sb, "  ]\n}}\n")
	return a3_write_text(path, &sb)
}

// polyphase detail (per-fiber lengths, degrees, coefficients, LCM intermediates) for seeds < 3
a3_write_p_detail :: proc(path: string, lut: ^[257]u16) -> bool {
	sb := strings.builder_make()
	defer strings.builder_destroy(&sb)
	arms := [4]u8{P_A_RAW_BM, P_A_POLY_KNOWN, P_A_POLY_UNK, P_A_FIBERREC}
	for w in 0 ..< P_N_WORLDS {
		for seed in 0 ..< 3 {
			for ai in 0 ..< 4 {
				o := p_run_episode(u8(w), arms[ai], u32(seed), lut, true)
				r := &o.res
				fmt.sbprintf(&sb, "{{\"world\": %d, \"seed\": %d, \"arm\": %d, \"resolved\": %v, \"code\": %d, \"m\": %d, \"a\": %d, \"D\": %d, \"M\": %d, \"cost\": %d,",
					w, seed, arms[ai], r.resolved, r.code, r.m, r.a, r.D, r.M, r.cost)
				fmt.sbprintf(&sb, " \"counters\": [%d, %d, %d], \"fibers\": [", r.bm_steps, r.poly_ops, r.ann_checks)
				for f in 0 ..< r.nfib {
					fmt.sbprintf(&sb, "{{\"len\": %d, \"L\": %d, \"ok\": %v, \"C\": [", r.fib_len[f], r.fib_L[f], r.fib_ok[f])
					for j in 0 ..= r.fib_L[f] {
						c := "," if j < r.fib_L[f] else ""
						fmt.sbprintf(&sb, "%d%s", r.fib_C[f][j], c)
					}
					fmt.sbprintf(&sb, "], \"charpoly\": [")
					for j in 0 ..= r.fib_poly[f].deg {
						c := "," if j < r.fib_poly[f].deg else ""
						fmt.sbprintf(&sb, "%d%s", r.fib_poly[f].c[j], c)
					}
					c2 := "," if f + 1 < r.nfib else ""
					fmt.sbprintf(&sb, "]}}%s", c2)
				}
				fmt.sbprintf(&sb, "], \"lcm_steps\": [")
				if r.resolved || r.code == P_VD_INSUFF_HISTORY || r.code == P_VD_TRAIN_CHECK_FAIL || r.code == P_VD_NO_CHECK_ROOM {
					for f in 0 ..< r.nfib {
						fmt.sbprintf(&sb, "{{\"after_fiber\": %d, \"gcd\": [", f)
						for j in 0 ..= r.lcm_gcd[f].deg {
							c := "," if j < r.lcm_gcd[f].deg else ""
							fmt.sbprintf(&sb, "%d%s", r.lcm_gcd[f].c[j], c)
						}
						fmt.sbprintf(&sb, "], \"lcm\": [")
						for j in 0 ..= r.lcm_poly[f].deg {
							c := "," if j < r.lcm_poly[f].deg else ""
							fmt.sbprintf(&sb, "%d%s", r.lcm_poly[f].c[j], c)
						}
						c2 := "," if f + 1 < r.nfib else ""
						fmt.sbprintf(&sb, "]}}%s", c2)
					}
				}
				fmt.sbprintf(&sb, "], \"annihilator_poly\": [")
				if r.resolved {
					for j in 0 ..= r.P.deg {
						c := "," if j < r.P.deg else ""
						fmt.sbprintf(&sb, "%d%s", r.P.c[j], c)
					}
				}
				fmt.sbprintf(&sb, "], \"predictions\": [")
				if r.resolved {
					for j in 0 ..< r.n_pred {
						c := "," if j + 1 < r.n_pred else ""
						fmt.sbprintf(&sb, "%d%s", r.pred[j], c)
					}
				}
				fmt.sbprintf(&sb, "], \"candidates\": [")
				for j in 0 ..< r.n_cands {
					cd := r.cands[j]
					c := "," if j + 1 < r.n_cands else ""
					fmt.sbprintf(&sb, "{{\"m\": %d, \"a\": %d, \"resolved\": %v, \"cost\": %d, \"code\": %d}}%s", cd.m, cd.a, cd.resolved, cd.cost, cd.code, c)
				}
				fmt.sbprintf(&sb, "]}}\n")
			}
		}
	}
	return a3_write_text(path, &sb)
}

a3_write_s_theorem :: proc(path: string, ctx: ^S_Ctx) -> bool {
	sb := strings.builder_make()
	defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb, "{{\n  \"schema\": \"arithmetica-a003-s-theorem-v1\",\n  \"tables\": [\n")
	for n in 0 ..< S_NN {
		t := &ctx.tables[n]
		fmt.sbprintf(&sb, "    {{\"N\": %d, \"phi\": %d, \"lambda\": %d, \"lambda_fail\": %d, \"n_fail\": %d, \"fail_bases\": [", t.N, t.phi, t.lambda, t.lam_fail, t.n_fail)
		for i in 0 ..< t.n_fail {
			c := "," if i + 1 < t.n_fail else ""
			fmt.sbprintf(&sb, "%d%s", t.fail_bases[i], c)
		}
		fmt.sbprintf(&sb, "], \"n_restricted_support\": %d, \"n_biased_support\": %d, \"biased_support\": [", t.n_r, t.l_support_n)
		for i in 0 ..< t.l_support_n {
			c := "," if i + 1 < t.l_support_n else ""
			fmt.sbprintf(&sb, "%d%s", t.llist[i], c)
		}
		fmt.sbprintf(&sb, "]}}%s\n", "," if n + 1 < S_NN else "")
	}
	fmt.sbprintf(&sb, "  ],\n  \"cells\": [")
	for i in 0 ..< len(ctx.cells) {
		c := ctx.cells[i]
		fmt.sbprintf(&sb, "[%d,%d,%d,%d]%s", c.nidx, c.contract, c.repl, c.kidx, "," if i + 1 < len(ctx.cells) else "")
	}
	fmt.sbprintf(&sb, "]\n}}\n")
	return a3_write_text(path, &sb)
}

a3_write_l_fits :: proc(path: string, ctx: ^L_Ctx) -> bool {
	sb := strings.builder_make()
	defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb, "{{\n  \"schema\": \"arithmetica-a003-l-fits-v1\",\n  \"tasks\": %d,\n  \"fits\": [\n", len(ctx.tasks))
	first := true
	for f in 0 ..< L_NFOLD {
		for c in 0 ..< L_NCOORD {
			for nm in 0 ..< L_NNORM {
				ft := ctx.fits[f][c][nm]
				if !first { fmt.sbprintf(&sb, ",\n") }
				first = false
				fmt.sbprintf(&sb, "    {{\"fold\": %d, \"coord\": %d, \"norm\": %d, \"n_series\": %d, \"scale_shift\": %d, \"ar_ok\": %v, \"ar_q24\": [%d, %d, %d, %d], \"gem_ok\": %v, \"c1_q24\": %d, \"c2_q24\": %d, \"gate\": [%v, %v, %v, %v], \"authorized\": %v}}",
					f, c, nm, ft.n_ser, ft.sc, ft.ar_ok, ft.ar_c[0], ft.ar_c[1], ft.ar_c[2], ft.ar_c[3], ft.gem_ok, ft.c1, ft.c2,
					ft.gate[0], ft.gate[1], ft.gate[2], ft.gate[3], ft.authorized)
			}
		}
	}
	fmt.sbprintf(&sb, "\n  ]\n}}\n")
	return a3_write_text(path, &sb)
}
