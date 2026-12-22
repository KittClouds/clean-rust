package main

// ============================================================================
// PHANTOMWING Σ5 · a001 CLI Runner (Tag: Tempest)
// Executes Experiments 1-4, emits deterministic functional outputs (no timing!),
// writes timing separately to PW-A001-TIMING-SIDECAR.json, and supports child
// Cold-H H0 / H1 / H32 verification & tamper refusal.
// Zero `do`; zero floats in organism computation (f64 ONLY for ns timing JSON).
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import pw "../src"
import gw "../../glasswing-tempest-a002/src"
import cs "../../chronospindle/src"
import pr "../../prism/src"

eval_task_law :: proc "contextless" (task_id: int, a, b, c, d, e: u32, rng: ^pw.PW_Rng) -> u32 {
	switch task_id {
	// Legacy Sigma5 families (0..6):
	case 0: return (a & b) ~ (c & d)              // pair
	case 1: return b ~ (a & (b ~ c))              // mux
	case 2: return ((a | b) ~ (c & d)) & e        // mixed
	case 3: return ((a | b) ~ (c & d)) | e        // dual
	case 4: return ((a | b) ~ (c & d)) & e        // poison (lowest obs bit flipped)
	case 5: return ((a | b) ~ (c & d)) & e        // flip (1 random obs bit flipped)
	case 6: return pw.pw_rng_u32(rng)             // random
	// New sealed topologies (7..12):
	case 7:  return ((a ~ b) | (c & d)) & e       // unseen_xor_or_and
	case 8:  return ((a & b) | (a & c) | (b & c)) & (d ~ e) // sealed_maj3_gated
	case 9:  return (b ~ (a & (b ~ c))) | (d & e) // sealed_mux_or
	case 10: return (((a & b) ~ c) | d) & e       // sealed_chain_xor
	case 11: return ((a & b) | (c ~ d)) | e       // sealed_perm_dual
	case 12: return ((a | c) & (b ~ d)) ~ e       // sealed_neg_parity
	}
	return 0
}

TASK_NAMES := [13]string{
	"pair", "mux", "mixed", "dual", "poison", "flip", "random",
	"unseen_xor_or_and", "sealed_maj3_gated", "sealed_mux_or",
	"sealed_chain_xor", "sealed_perm_dual", "sealed_neg_parity",
}

COMP_NAMES := [8]string{
	"greedy", "beam", "diverse", "follow_cov", "compact_hard", "soft", "matched_beam12", "shadow_pw",
}

sample_perm5 :: proc "contextless" (rng: ^pw.PW_Rng) -> (a, b, c, d, e: u32) {
	p := [5]int{0, 1, 2, 3, 4}
	for i := 4; i > 0; i -= 1 {
		j := pw.pw_rng_range(rng, i + 1)
		p[i], p[j] = p[j], p[i]
	}
	return pw.PW_PINS[p[0]], pw.PW_PINS[p[1]], pw.PW_PINS[p[2]], pw.PW_PINS[p[3]], pw.PW_PINS[p[4]]
}

sample_mask_n :: proc "contextless" (rng: ^pw.PW_Rng, k: int) -> (mask: u32, order: [32]int) {
	for i in 0 ..< 32 { order[i] = i }
	for i := 31; i > 0; i -= 1 {
		j := pw.pw_rng_range(rng, i + 1)
		order[i], order[j] = order[j], order[i]
	}
	mask = 0
	for i in 0 ..< k { mask |= u32(1) << u32(order[i]) }
	return mask, order
}

write_str_file :: proc(path: string, content: string) {
	err := os.write_entire_file(path, transmute([]u8)content)
	if err != nil {
		fmt.eprintfln("WRITE_FAIL %s: %v", path, err)
		os.exit(2)
	}
}

run_cold_child :: proc(mode: string, dir: string, horizon: u32, expect_tamper: bool) {
	mother := pw.pw_make_mother(0x5057_4130_3031_5335)
	cap := pw.PW_Capsule_64{
		policy_id     = pw.PW_POLICY_ID,
		incarnation   = 1 + horizon,
		epoch_horizon = horizon,
		active_tt     = 0xAA55_1234 ~ horizon,
		challenger_tt = 0x55AA_5678 ~ (horizon * 17),
		archive_tt    = [4]u32{0x11, 0x22, 0x33, horizon},
		n_interm      = 8,
		n_archive     = 4,
		auth_status   = pw.PW_AUTH_PROPOSED,
		retract_count = 1 if horizon == 32 else 0,
		total_bills   = u64(774) * u64(horizon + 1),
		lineage_tag   = 0x5057_0001_0000_0000 | u64(horizon),
	}
	cap.state_digest64 = pw.pw_fnv1a_u64(pw.pw_fnv1a_init(), u64(cap.active_tt) | (u64(cap.challenger_tt) << 32))
	prop := pw.PW_Shadow_Proposal_64{
		active_tt     = cap.active_tt,
		challenger_tt = cap.challenger_tt,
		epoch         = horizon,
		guard_pin     = 4,
		guard_op      = pw.PW_GUARD_AND,
		belnap        = pw.PW_BELNAP_TRUE,
		auth_status   = pw.PW_AUTH_PROPOSED,
		compiler_id   = pw.PW_COMP_SHADOW_PW,
		provenance_tag = 0xCAFE_BABE_0000_0000 | u64(horizon),
	}
	prop.proposal_digest64 = pw.pw_proposal_digest(&prop)
	wit := pw.PW_Witness_Receipt_64{
		active_tt      = cap.active_tt,
		challenger_tt  = cap.challenger_tt,
		query_mask     = 0x0000_0010,
		response_mask  = 0x0000_0010,
		epoch          = horizon,
		query_count    = 1,
		verify_ops     = 2,
		channel_kind   = pw.PW_WIT_INDEPENDENT,
		promoted       = 1,
		belnap         = pw.PW_BELNAP_TRUE,
		independent_ok = 1,
		digest64       = 0xDEAD_BEEF_0000_0000 | u64(horizon),
	}

	if mode == "write" {
		r := pw.pw_cold_write(dir, &mother, &cap, &prop, &wit)
		fmt.printfln("COLD_WRITE ok=%v abi=0x%08x horizon=%d records=%d inc=%d digest=%s",
			r.ok, r.envelope_abi, r.horizon, r.record_count, r.incarnation_written, string(r.digest_hex[:]))
		if !r.ok { os.exit(3) }
		return
	}
	if expect_tamper {
		mother.lineage_salt ~= 0x55
	}
	r := pw.pw_cold_verify(dir, &mother, &cap, &prop, &wit)
	fmt.printfln("COLD_VERIFY ok=%v abi=0x%08x horizon=%d records=%d inc=%d->%d reopen_bytes=%d reopen_sha=%d live_h=%d mother_ok=%v cap_ok=%v prop_ok=%v wit_ok=%v digest=%s",
		r.ok, r.envelope_abi, r.horizon, r.record_count, r.incarnation_written, r.incarnation_reopened,
		r.reopen_payload_bytes, r.reopen_payload_sha_checks, r.max_live_handles,
		r.mother_ok, r.capsule_ok, r.proposal_ok, r.witness_ok, string(r.digest_hex[:]))
	if !expect_tamper && !r.ok { os.exit(4) }
	if expect_tamper && r.ok { os.exit(5) }
}

main :: proc() {
	if len(os.args) >= 4 && (os.args[1] == "--cold-write" || os.args[1] == "--cold-verify" || os.args[1] == "--cold-tamper") {
		h_val, ok_h := strconv.parse_int(os.args[3])
		if !ok_h { os.exit(2) }
		if os.args[1] == "--cold-write" {
			run_cold_child("write", os.args[2], u32(h_val), false)
		} else if os.args[1] == "--cold-verify" {
			run_cold_child("verify", os.args[2], u32(h_val), false)
		} else {
			run_cold_child("verify", os.args[2], u32(h_val), true)
		}
		return
	}

	out_dir := "C:\\orraea-odin-target\\phantomwing\\a001"
	if len(os.args) >= 2 { out_dir = os.args[1] }
	_ = os.make_directory_all(out_dir)

	tbl := new(pw.PW_Cand_Table); defer free(tbl)

	// ---- Predecessor Read-Only Non-Mutation Verification ----
	tw5 := new(gw.GW_TinyWingV5); defer free(tw5)
	tile := new(cs.Chronospindle_Tile); defer free(tile)
	po := new(pr.PRISM_Observatory_Core); defer free(po)
	pred := pw.pw_verify_predecessors_readonly(tw5, tile, po)

	// ---- Experiment 1: Compiler Shootout (512 independent worlds x 13 tasks x 8 compilers) ----
	N_COMP_WORLDS :: 512
	hit_sum: [13][8]u64
	exact_sum: [13][8]u64
	bill_sum: [13][8]u64
	aux_sum: [13][8]u64
	dedup_sum: [13][8]u64
	guard_sum: [13][8]u64

	w_sb := strings.builder_make(); defer strings.builder_destroy(&w_sb)
	fmt.sbprintln(&w_sb, "seed,task,policy,correct,exact,gates,aux,dedup_hits,guard_ops")

	for s in 0 ..< N_COMP_WORLDS {
		rng := pw.pw_rng_seed(u64(3100000 + s))
		a, b, c, d, e := sample_perm5(&rng)
		for tid in 0 ..< 13 {
			law := eval_task_law(tid, a, b, c, d, e, &rng)
			mask, _ := sample_mask_n(&rng, 24)
			y_clean := law & mask
			y_obs := y_clean
			if tid == 4 {
				// poison: flip lowest observed index
				y_obs = y_clean ~ (mask & (~mask + 1))
			} else if tid == 5 {
				// flip: flip 1 random observed bit
				obs_idx := [24]int{}
				on := 0
				for bi in 0 ..< 32 {
					if ((mask >> u32(bi)) & 1) != 0 {
						obs_idx[on] = bi
						on += 1
					}
				}
				pick := obs_idx[pw.pw_rng_range(&rng, on)]
				y_obs = y_clean ~ (u32(1) << u32(pick))
			}

			r_greedy := pw.pw_compile_beam(y_obs, mask, 1, false, 0, tbl)
			r_beam   := pw.pw_compile_beam(y_obs, mask, 8, false, 0, tbl)
			r_div    := pw.pw_compile_beam(y_obs, mask, 8, true, 0, tbl)
			r_fcov   := pw.pw_compile_beam(y_obs, mask, 8, false, 1, tbl)
			r_comp   := pw.pw_compile_compact_hard(y_obs, mask, tbl)
			r_soft   := pw.pw_compile_soft(y_obs, mask, tbl)
			r_mb12   := pw.pw_compile_beam(y_obs, mask, pw.PW_MATCHED_BEAM_W, false, 0, tbl)
			prop, r_sh := pw.pw_compile_shadow_proposal(&r_beam, y_obs, mask, u32(s), tbl)
			// Shadow winner is challenger only if strictly better train fit than active; otherwise active intact!
			r_pw := r_sh
			if r_sh.err >= r_beam.err {
				r_pw.tt = r_beam.tt
			}
			// Itemized bill for shadow_pw INCLUDES BOTH compilers (active beam + shadow challenger)!
			r_pw.ledger.total_gate_bill = r_beam.ledger.total_gate_bill + r_sh.ledger.total_gate_bill
			r_pw.ledger.rank_aux_ops    = r_beam.ledger.rank_aux_ops + r_sh.ledger.rank_aux_ops
			r_pw.ledger.dedup_ops       = r_beam.ledger.dedup_ops + r_sh.ledger.dedup_ops
			r_pw.ledger.guard_gen_ops   = r_sh.ledger.guard_gen_ops
			r_pw.dedup_hits             = r_beam.dedup_hits + r_sh.dedup_hits
			_ = prop

			all_r := [8]pw.PW_Compile_Result{r_greedy, r_beam, r_div, r_fcov, r_comp, r_soft, r_mb12, r_pw}
			for pi in 0 ..< 8 {
				rr := all_r[pi]
				hit := u64(8 - pw.pw_err32(rr.tt, law, ~mask))
				ex := u64(1) if rr.tt == law else 0
				aux := rr.ledger.rank_aux_ops + rr.ledger.dedup_ops
				hit_sum[tid][pi] += hit
				exact_sum[tid][pi] += ex
				bill_sum[tid][pi] += rr.ledger.total_gate_bill
				aux_sum[tid][pi] += aux
				dedup_sum[tid][pi] += u64(rr.dedup_hits)
				guard_sum[tid][pi] += rr.ledger.guard_gen_ops
				// Emit per-world rows for paired CI calculation in clean-room verifier (beam, matched_beam12, soft, shadow_pw)
				if pi == 1 || pi == 5 || pi == 6 || pi == 7 {
					fmt.sbprintfln(&w_sb, "%d,%s,%s,%d,%d,%d,%d,%d,%d",
						s, TASK_NAMES[tid], COMP_NAMES[pi], hit, ex, rr.ledger.total_gate_bill, aux, rr.dedup_hits, rr.ledger.guard_gen_ops)
				}
			}
		}
	}
	write_str_file(fmt.tprintf("%s\\PW-A001-WORLDS.csv", out_dir), strings.to_string(w_sb))

	c_sb := strings.builder_make(); defer strings.builder_destroy(&c_sb)
	fmt.sbprintln(&c_sb, "task,policy,hits,denom,exact,mean_gates,mean_aux,mean_dedup_hits,mean_guard_ops")
	for tid in 0 ..< 13 {
		for pi in 0 ..< 8 {
			fmt.sbprintfln(&c_sb, "%s,%s,%d,%d,%d,%d,%d,%d,%d",
				TASK_NAMES[tid], COMP_NAMES[pi], hit_sum[tid][pi], N_COMP_WORLDS * 8, exact_sum[tid][pi],
				bill_sum[tid][pi] / N_COMP_WORLDS, aux_sum[tid][pi] / N_COMP_WORLDS,
				dedup_sum[tid][pi] / N_COMP_WORLDS, guard_sum[tid][pi] / N_COMP_WORLDS)
		}
	}
	write_str_file(fmt.tprintf("%s\\PW-A001-COMPILER.csv", out_dir), strings.to_string(c_sb))

	// ---- Experiment 2A: Two-Hypothesis Witness Channel Study (2048 worlds) ----
	w2_ir, w2_it, w2_nr, w2_nt, w2_sr, w2_st, w2_sfp := 0, 0, 0, 0, 0, 0, 0
	for s in 0 ..< 2048 {
		r2 := pw.pw_witness_two_hyp_trial(u64(3200000 + s))
		w2_ir += r2.indep_rand_ok; w2_it += r2.indep_targ_ok
		w2_nr += r2.noisy_rand_ok; w2_nt += r2.noisy_targ_ok
		w2_sr += r2.shared_rand_ok; w2_st += r2.shared_targ_ok
		w2_sfp += r2.shared_fp_guard
	}

	// ---- Experiment 2B: Full Audit Arbitration Across 4 Channels (512 worlds x 6 tasks) ----
	// Policies: 0=beam, 1=soft, 2=fit, 3=random1, 4=target1, 5=targetfit, 6=randomfit, 7=all4, 8=pw_guarded
	AUD_TASKS := [6]int{0, 1, 2, 3, 5, 6} // pair, mux, mixed, dual, flip, random
	aud_hits: [4][6][9]u64
	aud_exact: [4][6][9]u64
	aud_queries: [4][6][9]u64
	aud_abstains: [4][6][9]u64
	aud_false_promos: [4][6][9]u64

	for ch_i in 0 ..< 4 {
		ch := u8(ch_i)
		for s in 0 ..< 512 {
			rng := pw.pw_rng_seed(u64(3300000 + ch_i * 10000 + s))
			a, b, c, d, e := sample_perm5(&rng)
			for ati in 0 ..< 6 {
				tid := AUD_TASKS[ati]
				law := eval_task_law(tid, a, b, c, d, e, &rng)
				mask, order := sample_mask_n(&rng, 20)
				audit_m := u32(0)
				for i in 20 ..< 24 { audit_m |= u32(1) << u32(order[i]) }
				held_m := pw.PW_FULL_MASK ~ mask ~ audit_m
				y_obs := law & mask
				if tid == 5 { y_obs = (law & mask) ~ (u32(1) << u32(order[0])) }

				u_res := pw.pw_compile_beam(y_obs, mask, 8, false, 0, tbl)
				v_res := pw.pw_compile_soft(y_obs, mask, tbl)
				q_rand := u32(1) << u32(order[20])
				q_targ := pw.pw_target_disagree_bit(u_res.tt, v_res.tt, audit_m)

				for pi in 0 ..< 9 {
					prop := pw.PW_Shadow_Proposal_64{
						active_tt     = u_res.tt,
						challenger_tt = v_res.tt,
						input_scope_mask = mask,
						disagreement_mask = (u_res.tt ~ v_res.tt) & held_m,
						epoch         = u32(s),
					}
					picked := u_res.tt
					rec: pw.PW_Witness_Receipt_64
					switch pi {
					case 0: picked = u_res.tt
					case 1: picked = v_res.tt
					case 2:
						picked, rec = pw.pw_arbitrate_witness(&prop, y_obs, mask, law, 0, pw.PW_WIT_CLOSED, true, false, &rng)
					case 3:
						picked, rec = pw.pw_arbitrate_witness(&prop, y_obs, mask, law, q_rand, ch, false, false, &rng)
					case 4:
						picked, rec = pw.pw_arbitrate_witness(&prop, y_obs, mask, law, q_targ, ch, false, false, &rng)
					case 5:
						picked, rec = pw.pw_arbitrate_witness(&prop, y_obs, mask, law, q_targ, ch, true, false, &rng)
					case 6:
						picked, rec = pw.pw_arbitrate_witness(&prop, y_obs, mask, law, q_rand, ch, true, false, &rng)
					case 7:
						picked, rec = pw.pw_arbitrate_witness(&prop, y_obs, mask, law, audit_m, ch, false, false, &rng)
					case 8:
						picked, rec = pw.pw_arbitrate_witness(&prop, y_obs, mask, law, q_targ, ch, true, true, &rng)
					}
					h := u64(8 - pw.pw_err32(picked, law, held_m))
					aud_hits[ch_i][ati][pi] += h
					if picked == law { aud_exact[ch_i][ati][pi] += 1 }
					aud_queries[ch_i][ati][pi] += u64(rec.query_count)
					aud_abstains[ch_i][ati][pi] += u64(rec.abstained)
					// False promotion: switched to challenger when challenger was WORSE than active on held-out!
					if rec.promoted == 1 && pw.pw_err32(v_res.tt, law, held_m) > pw.pw_err32(u_res.tt, law, held_m) {
						aud_false_promos[ch_i][ati][pi] += 1
					}
				}
			}
		}
	}

	// ---- Experiment 3A: 4-Slot Utility Archive (2048 worlds) ----
	sleep_st: pw.PW_Sleep_Stats
	for s in 0 ..< 2048 {
		pw.pw_run_sleep_trial(u64(3400000 + s), &sleep_st)
	}

	// ---- Experiment 3B: Full Online Acquisition (D=3, D=5 > 4, D=8 > 4 + gradual drift) ----
	onl_d3, onl_d5, onl_d8: pw.PW_Online_Summary
	for s in 0 ..< 32 {
		pw.pw_run_online_world(u64(3500000 + s), 3, 0, &onl_d3, tbl)
		pw.pw_run_online_world(u64(3510000 + s), 5, 16, &onl_d5, tbl)
		pw.pw_run_online_world(u64(3520000 + s), 8, 16, &onl_d8, tbl)
	}

	// ---- Experiment 4a: Spectral Exact Verification + Native Timing Sidecar ----
	pm := new(pw.PW_Parity_Masks); defer free(pm)
	spec_match: [3]int
	spec_tot: [3]int
	spec_mis: [3]int
	spec_direct_ns: [3]u64
	spec_wht_ns: [3]u64
	NS := [3]int{4, 6, 8}
	for ni in 0 ..< 3 {
		n := NS[ni]
		spec_match[ni], spec_tot[ni], spec_mis[ni] = pw.pw_spectral_verify_n(n, u64(3600000 + n), 256, pm)
		// Benchmark (masks precomputed; input conversion INCLUDED for both!)
		rng := pw.pw_rng_seed(u64(3610000 + n))
		ys: [256][pw.PW_SPEC_WORDS]u64
		ms: [256][pw.PW_SPEC_WORDS]u64
		lim := (u64(1) << u64(pm.dim)) - 1 if pm.dim < 64 else ~u64(0)
		for ci in 0 ..< 256 {
			for w in 0 ..< pm.words {
				ys[ci][w] = pw.pw_rng_u64(&rng) & lim
				ms[ci][w] = pw.pw_rng_u64(&rng) & lim
			}
		}
		out_buf: [pw.PW_SPEC_MAX_N]i32
		sink: i64 = 0
		t0 := time.now()
		for _ in 0 ..< 7 {
			for ci in 0 ..< 256 {
				pw.pw_spectral_direct(pm, &ys[ci], &ms[ci], &out_buf)
				sink += i64(out_buf[0])
			}
		}
		spec_direct_ns[ni] = u64(time.duration_nanoseconds(time.since(t0))) / 7
		t1 := time.now()
		for _ in 0 ..< 7 {
			for ci in 0 ..< 256 {
				pw.pw_spectral_wht(pm.dim, pm.words, &ys[ci], &ms[ci], &out_buf)
				sink += i64(out_buf[0])
			}
		}
		spec_wht_ns[ni] = u64(time.duration_nanoseconds(time.since(t1))) / 7
		if sink == 123456789012345 { fmt.println("never") }
	}

	// ---- Write Deterministic Functional JSON (zero timing fields!) ----
	j := strings.builder_make(); defer strings.builder_destroy(&j)
	fmt.sbprintln(&j, "{")
	fmt.sbprintfln(&j, "  \"run\": \"phantomwing-a001\",")
	fmt.sbprintfln(&j, "  \"pw_core_bytes\": %d,", size_of(pw.PW_Core_State))
	fmt.sbprintfln(&j, "  \"pw_shadow_proposal_bytes\": %d,", size_of(pw.PW_Shadow_Proposal_64))
	fmt.sbprintfln(&j, "  \"pw_witness_receipt_bytes\": %d,", size_of(pw.PW_Witness_Receipt_64))
	fmt.sbprintfln(&j, "  \"pw_capsule_bytes\": %d,", size_of(pw.PW_Capsule_64))
	fmt.sbprintln(&j, "  \"predecessors\": {")
	fmt.sbprintfln(&j, "    \"gw_tinywing_v5_bytes\": %d, \"cs_tile_bytes\": %d, \"prism_core_bytes\": %d,",
		pred.gw_bytes, pred.cs_bytes, pred.prism_bytes)
	fmt.sbprintfln(&j, "    \"gw_sha_match\": %v, \"cs_sha_match\": %v, \"prism_sha_match\": %v,",
		pred.gw_sha_match, pred.cs_sha_match, pred.prism_sha_match)
	fmt.sbprintfln(&j, "    \"live_mutations\": %d, \"pw_slots_allocated\": %d, \"all_ok\": %v",
		pred.live_mutations, pred.pw_slots_allocated, pred.all_ok)
	fmt.sbprintln(&j, "  },")
	fmt.sbprintln(&j, "  \"witness_two_hyp_2048\": {")
	fmt.sbprintfln(&j, "    \"indep_rand\": %d, \"indep_targ\": %d, \"noisy_rand\": %d, \"noisy_targ\": %d, \"shared_rand\": %d, \"shared_targ\": %d, \"shared_guard_fp\": %d",
		w2_ir, w2_it, w2_nr, w2_nt, w2_sr, w2_st, w2_sfp)
	fmt.sbprintln(&j, "  },")
	// Emit audit summary for mixed (ati=2) & flip (ati=4) & random (ati=5) across all 4 channels
	CH_NAMES := [4]string{"independent", "noisy_10", "shared_source", "closed"}
	POL_NAMES := [9]string{"beam", "soft", "fit", "random1", "target1", "targetfit", "randomfit", "all4", "pw_guarded"}
	fmt.sbprintln(&j, "  \"audit_channels\": {")
	for ch_i in 0 ..< 4 {
		fmt.sbprintfln(&j, "    \"%s\": {{", CH_NAMES[ch_i])
		total_fp_pw, total_fp_tf, total_fp_fit := u64(0), u64(0), u64(0)
		for ati in 0 ..< 6 {
			total_fp_pw += aud_false_promos[ch_i][ati][8]
			total_fp_tf += aud_false_promos[ch_i][ati][5]
			total_fp_fit += aud_false_promos[ch_i][ati][2]
		}
		fmt.sbprintfln(&j, "      \"total_false_promos_pw_guarded\": %d, \"total_false_promos_targetfit\": %d, \"total_false_promos_fit\": %d,",
			total_fp_pw, total_fp_tf, total_fp_fit)
		fmt.sbprintln(&j, "      \"mixed\": {")
		for pi in 0 ..< 9 {
			comma := "," if pi < 8 else ""
			fmt.sbprintfln(&j, "        \"%s\": {{\"hits\": %d, \"denom\": 4096, \"exact\": %d, \"queries\": %d, \"abstains\": %d, \"false_promos\": %d}}%s",
				POL_NAMES[pi], aud_hits[ch_i][2][pi], aud_exact[ch_i][2][pi], aud_queries[ch_i][2][pi], aud_abstains[ch_i][2][pi], aud_false_promos[ch_i][2][pi], comma)
		}
		fmt.sbprintln(&j, "      }")
		comma_c := "," if ch_i < 3 else ""
		fmt.sbprintfln(&j, "    }}%s", comma_c)
	}
	fmt.sbprintln(&j, "  },")
	fmt.sbprintln(&j, "  \"sleep_4slot_2048\": {")
	SN := [5]string{"accuracy", "recency", "random", "reach", "pw_utility"}
	for p in 0 ..< 5 {
		comma := "," if p < 4 else ""
		fmt.sbprintfln(&j, "    \"%s\": {{\"cov_sum\": %d, \"close_hit\": %d, \"remote_hit\": %d, \"unif_hit\": %d, \"mislead_hit\": %d}}%s",
			SN[p], sleep_st.cov_sum[p], sleep_st.close_hit[p], sleep_st.remote_hit[p], sleep_st.unif_hit[p], sleep_st.mislead_hit[p], comma)
	}
	fmt.sbprintln(&j, "  },")
	emit_onl :: proc(b: ^strings.Builder, name: string, s: ^pw.PW_Online_Summary, comma: string) {
		fmt.sbprintfln(b, "    \"%s\": {{\"new_segs\": %d, \"ret_segs\": %d, \"unfam_probes\": %d, \"plain_ret_e32\": %d, \"plain_ret_l32\": %d, \"rec_ret_e32\": %d, \"rec_ret_l32\": %d, \"ut_ret_e32\": %d, \"ut_ret_l32\": %d, \"rec_new_e32\": %d, \"rec_new_l32\": %d, \"ut_new_e32\": %d, \"ut_new_l32\": %d, \"clone_unfam_e32\": %d, \"clone_unfam_l32\": %d, \"exp_unfam_e32\": %d, \"exp_unfam_l32\": %d, \"struct_exact\": %d, \"struct_total\": %d, \"total_bills\": %d}}%s",
			name, s.n_new_segs, s.n_ret_segs, s.n_unfam_probes,
			s.plain_ret_e32, s.plain_ret_l32,
			s.recency_ret_e32, s.recency_ret_l32,
			s.utility_ret_e32, s.utility_ret_l32,
			s.recency_new_e32, s.recency_new_l32,
			s.utility_new_e32, s.utility_new_l32,
			s.clone_unfam_e32, s.clone_unfam_l32,
			s.exp_unfam_e32, s.exp_unfam_l32,
			s.struct_exact_cnt, s.struct_total_cnt, s.total_bills, comma)
	}
	fmt.sbprintln(&j, "  \"online_32_worlds\": {")
	emit_onl(&j, "d3_abrupt", &onl_d3, ",")
	emit_onl(&j, "d5_drift16", &onl_d5, ",")
	emit_onl(&j, "d8_drift16", &onl_d8, "")
	fmt.sbprintln(&j, "  },")
	fmt.sbprintln(&j, "  \"spectral_parity\": {")
	for ni in 0 ..< 3 {
		comma := "," if ni < 2 else ""
		fmt.sbprintfln(&j, "    \"n%d\": {{\"matched\": %d, \"total\": %d, \"mismatches\": %d}}%s",
			NS[ni], spec_match[ni], spec_tot[ni], spec_mis[ni], comma)
	}
	fmt.sbprintln(&j, "  }")
	fmt.sbprintln(&j, "}")
	write_str_file(fmt.tprintf("%s\\PW-A001-FUNCTIONAL-RECEIPT.json", out_dir), strings.to_string(j))

	// ---- Separate Timing Sidecar (never hashed inside deterministic receipt!) ----
	tsb := strings.builder_make(); defer strings.builder_destroy(&tsb)
	fmt.sbprintln(&tsb, "{")
	fmt.sbprintfln(&tsb, "  \"n4_direct_ns_batch256\": %d, \"n4_wht_ns_batch256\": %d,", spec_direct_ns[0], spec_wht_ns[0])
	fmt.sbprintfln(&tsb, "  \"n6_direct_ns_batch256\": %d, \"n6_wht_ns_batch256\": %d,", spec_direct_ns[1], spec_wht_ns[1])
	fmt.sbprintfln(&tsb, "  \"n8_direct_ns_batch256\": %d, \"n8_wht_ns_batch256\": %d",  spec_direct_ns[2], spec_wht_ns[2])
	fmt.sbprintln(&tsb, "}")
	write_str_file(fmt.tprintf("%s\\PW-A001-TIMING-SIDECAR.json", out_dir), strings.to_string(tsb))

	fmt.printfln("PW_A001_RUN_OK core=%dB pred_ok=%v spectral_mis=%d/%d/%d",
		size_of(pw.PW_Core_State), pred.all_ok, spec_mis[0], spec_mis[1], spec_mis[2])
}
