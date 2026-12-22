package main

// CHRONOSPINDLE a001 CLI Runner (Tag: Tempest)
// Modes:
//   --out-dir <dir>            : Run full Worlds 1..14 + Trial 3 suite, emit LF CSV + JSON
//   --cold-dir <dir> --cold-write          : Child-process Cold-H 0x00020500 write
//   --cold-dir <dir> --cold-verify         : Child-process Cold-H 0x00020500 verify
//   --cold-dir <dir> --cold-corrupt-verify : Child-process tamper refusal check

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import cs "../src"
import gw "../../glasswing-tempest/src"

make_cold_fixtures :: proc(mother: ^cs.CS_Mother_Constitutional_State) -> (cap: cs.CS_Capsule_64, rec: cs.Ocellus_Receipt, bus: cs.Twin_Tile_Bus_64) {
	mh := cs.cs_mother_sha256(mother)
	tag := cs.cs_get_u64(mh[:], 0)
	cap = cs.CS_Capsule_64{
		policy_id          = cs.CS_POLICY_ID,
		incarnation        = 1,
		tick_t             = 10000,
		event_e            = 1,
		trans_tau          = 1,
		kappa_renorm       = 0,
		active_states      = 4,
		active_hinges      = 2,
		vernalis_count     = 2,
		tier_admitted      = 2,
		lineage_tag        = tag,
		last_digest_hi     = cs.cs_get_u64(mh[:], 8),
		reactivation_total = 16,
		drift_resolved     = 32,
		bus_packets_sent   = 32768,
	}
	stamp := cs.CS_Causal_Stamp{source_epoch = 10, available_epoch = 10, origin_root = 0x4353_0001}
	act := cs.CS_Probe_Action{probe_cost = 1, is_perturbing = false, consult_region_r = 0x1F}
	rec, _ = cs.cs_ocellus_make_receipt(.Chrono_Continuance, 1, 2, 0, 0, stamp, 0x4353_BEEF, .True, .Confirmed_Distinct, .Iron_Exact, act, cs.OCELLUS_FLAG_IS_DERIVED)
	bus = cs.Twin_Tile_Bus_64{
		magic_ver        = cs.CS_BUS_MAGIC,
		msg_kind         = cs.CS_MSG_COMMIT_HINGE,
		src_tile         = cs.CS_TILE_CHRONOSPINDLE,
		dst_tile         = cs.CS_TILE_GLASSWING,
		belnap           = u8(cs.Belnap_Val.True),
		tick_t           = 10000,
		event_e          = 1,
		trans_tau        = 1,
		input_x          = 0xA5A5,
		prev_x           = 0x5A5A,
		state_bits       = 1,
		state_valid_mask = 1,
		obs_y            = 1,
		pred_y           = 1,
		ref_id           = 0,
		delta_rent       = 250,
		aux_u32          = 0b111,
		custody_tag      = tag,
	}
	return cap, rec, bus
}

main :: proc() {
	out_dir := ""
	cold_dir := ""
	cold_write := false
	cold_verify := false
	cold_corrupt := false
	for i := 1; i < len(os.args); i += 1 {
		a := os.args[i]
		if a == "--out-dir" && i + 1 < len(os.args) {
			i += 1; out_dir = os.args[i]
		} else if a == "--cold-dir" && i + 1 < len(os.args) {
			i += 1; cold_dir = os.args[i]
		} else if a == "--cold-write" {
			cold_write = true
		} else if a == "--cold-verify" {
			cold_verify = true
		} else if a == "--cold-corrupt-verify" {
			cold_corrupt = true
		}
	}

	mother := cs.cs_make_mother()
	mh := cs.cs_mother_sha256(&mother)
	mh_hex := cs.cs_hex32(mh)

	if cold_write || cold_verify || cold_corrupt {
		if cold_dir == "" {
			fmt.eprintln("ERR: --cold-dir required")
			os.exit(2)
		}
		cap, rec, bus := make_cold_fixtures(&mother)
		if cold_write {
			r := cs.cs_cold_write(cold_dir, &mother, &cap, &rec, &bus)
			if !r.ok {
				fmt.eprintln("COLD_WRITE_FAIL")
				os.exit(1)
			}
			fmt.printf("COLD_WRITE_OK abi=0x%08x records=%d inc=%d digest=%s\n", r.envelope_abi, r.record_count, r.incarnation_written, string(r.digest_hex[:]))
			return
		}
		if cold_verify {
			r := cs.cs_cold_verify(cold_dir, &mother, &rec, &bus)
			if !r.ok {
				fmt.eprintf("COLD_VERIFY_FAIL mother=%v rec=%v bus=%v rb=%d rsha=%d lh=%d\n", r.mother_ok, r.receipt_ok, r.bus_ok, r.reopen_payload_bytes, r.reopen_payload_sha_checks, r.max_live_handles)
				os.exit(1)
			}
			fmt.printf("COLD_VERIFY_OK abi=0x%08x records=%d inc=%d->%d reopen_bytes=%d reopen_sha=%d live_h=%d digest=%s\n",
				r.envelope_abi, r.record_count, r.incarnation_written, r.incarnation_reopened,
				r.reopen_payload_bytes, r.reopen_payload_sha_checks, r.max_live_handles, string(r.digest_hex[:]))
			return
		}
		if cold_corrupt {
			r := cs.cs_cold_verify(cold_dir, &mother, &rec, &bus)
			if r.ok {
				fmt.eprintln("COLD_CORRUPT_FAIL_ACCEPTED")
				os.exit(1)
			}
			fmt.println("COLD_CORRUPT_REFUSED_OK")
			return
		}
	}

	if out_dir == "" {
		fmt.eprintln("ERR: --out-dir or cold-h flags required")
		os.exit(2)
	}
	_ = os.make_directory_all(out_dir)

	t0 := time.now()
	tile := new(cs.Chronospindle_Tile)
	defer free(tile)
	bt3 := new(cs.CS_BoolTensor3)
	defer free(bt3)
	tw_scratch := new(gw.GW_TinyWing)
	defer free(tw_scratch)

	rep := cs.cs_run_all_suites(tile, bt3, &mother, mh, tw_scratch)
	elapsed_ms := i64(time.duration_milliseconds(time.since(t0)))

	// 1. Emit LF-normalized deterministic CSV
	cb := strings.builder_make()
	defer strings.builder_destroy(&cb)
	fmt.sbprint(&cb, "gate,world,metric,passed,total,aux_num,aux_den,target_ok,note\n")
	for i in 0..<rep.n_rows {
		rw := rep.rows[i]
		fmt.sbprintf(&cb, "%s,%s,%s,%d,%d,%d,%d,%v,%s\n",
			rw.gate, rw.world, rw.metric, rw.passed, rw.total, rw.aux_num, rw.aux_den, rw.target_ok, rw.note)
	}
	csv_path := fmt.tprintf("%s\\CHRONOSPINDLE-A001-RESULTS.csv", out_dir)
	if os.write_entire_file(csv_path, transmute([]u8)strings.to_string(cb)) != nil { os.exit(1) }

	// 2. Emit Q16 Vernalis 665-point CSV for independent Python Fraction oracle
	vb := strings.builder_make()
	defer strings.builder_destroy(&vb)
	fmt.sbprint(&vb, "p_num,p_den,q_num,q_den,g_win,c_sting,p_eff_q16,ev_q16,p_star_q16,should_wake\n")
	q_nums := [5]u8{0, 1, 2, 4, 8}
	g_vals := [7]i16{1, 1, 1, 2, 2, 3, 4}
	c_vals := [7]i16{1, 2, 4, 1, 3, 2, 1}
	for pn in 1..=19 {
		for qi in 0..<5 {
			for pi in 0..<7 {
				sl := cs.Vernalis_Slot_32{
					p_num = u16(pn), p_den = 20, q_num = q_nums[qi], q_den = 16,
					g_win = g_vals[pi], c_sting = c_vals[pi], backoff_cap = 16,
				}
				ev := cs.cs_vernalis_hazard_eval(&sl)
				fmt.sbprintf(&vb, "%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",
					sl.p_num, sl.p_den, sl.q_num, sl.q_den, sl.g_win, sl.c_sting,
					ev.p_eff_q16, ev.ev_q16, ev.p_star_q16, 1 if ev.should_wake else 0)
			}
		}
	}
	v_path := fmt.tprintf("%s\\CHRONOSPINDLE-A001-VERNALIS-Q16.csv", out_dir)
	if os.write_entire_file(v_path, transmute([]u8)strings.to_string(vb)) != nil { os.exit(1) }

	// 3. Emit GATE-RECEIPT.json (deterministic, zero wall-clock fields!)
	gb := strings.builder_make()
	defer strings.builder_destroy(&gb)
	fmt.sbprint(&gb, "{\n")
	fmt.sbprint(&gb, "  \"schema\": \"chronospindle-a001-gate-receipt-v1\",\n")
	fmt.sbprint(&gb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	fmt.sbprint(&gb, "  \"run\": \"chronospindle-a001\",\n")
	fmt.sbprint(&gb, "  \"tag\": \"Tempest\",\n")
	fmt.sbprint(&gb, "  \"authority\": \"proposed\",\n")
	fmt.sbprint(&gb, "  \"scientific_qualification\": \"HOLD\",\n")
	fmt.sbprint(&gb, "  \"review_kind\": \"ai_only_self_audit\",\n")
	fmt.sbprintf(&gb, "  \"mother_sha256\": \"%s\",\n", string(mh_hex[:]))
	fmt.sbprintf(&gb, "  \"tile_bytes\": %d,\n", size_of(cs.Chronospindle_Tile))
	fmt.sbprintf(&gb, "  \"tile_budget_bytes\": 24576,\n")
	fmt.sbprintf(&gb, "  \"bt3_scratch_bytes\": %d,\n", size_of(cs.CS_BoolTensor3))
	fmt.sbprintf(&gb, "  \"hinge_16_bytes\": %d,\n", size_of(cs.Hinge_16))
	fmt.sbprintf(&gb, "  \"vernalis_slot_32_bytes\": %d,\n", size_of(cs.Vernalis_Slot_32))
	fmt.sbprintf(&gb, "  \"twin_tile_bus_64_bytes\": %d,\n", size_of(cs.Twin_Tile_Bus_64))
	fmt.sbprintf(&gb, "  \"ocellus_receipt_bytes\": %d,\n", size_of(cs.Ocellus_Receipt))
	fmt.sbprintf(&gb, "  \"w1b_ok\": %d,\n", rep.w1b_ok)
	fmt.sbprintf(&gb, "  \"w1b_sym_ctrl_ok\": %d,\n", rep.w1b_sym_ctrl_ok)
	fmt.sbprintf(&gb, "  \"w2_ok\": %d,\n", rep.w2_ok)
	fmt.sbprintf(&gb, "  \"w2_eq_ctrl_ok\": %d,\n", rep.w2_eq_ctrl_ok)
	fmt.sbprintf(&gb, "  \"w3_tau_ok\": %d,\n", rep.w3_tau_ok)
	fmt.sbprintf(&gb, "  \"w4a_ok\": %d,\n", rep.w4a_ok)
	fmt.sbprintf(&gb, "  \"w10a_sum\": %d,\n", rep.w10a_ov0_ok + rep.w10a_ov1_ok + rep.w10a_ov2_ok)
	fmt.sbprintf(&gb, "  \"w10a3_ok\": %d,\n", rep.w10a3_ok)
	fmt.sbprintf(&gb, "  \"w10b_ok\": %d,\n", rep.w10b_ok)
	fmt.sbprintf(&gb, "  \"w10c_ok\": %d,\n", rep.w10c_ok)
	fmt.sbprintf(&gb, "  \"w10_dbl_adv_neg_ok\": %d,\n", rep.w10_dbl_adv_ok)
	fmt.sbprintf(&gb, "  \"w12_s1_ok\": %d,\n", rep.w12_s1_ok)
	fmt.sbprintf(&gb, "  \"w12_s2_ex_ok\": %d,\n", rep.w12_s2_ex_ok)
	fmt.sbprintf(&gb, "  \"w12_s3_ex_ok\": %d,\n", rep.w12_s3_ex_ok)
	fmt.sbprintf(&gb, "  \"w12_s4_ex_ok\": %d,\n", rep.w12_s4_ex_ok)
	fmt.sbprintf(&gb, "  \"w4b_ok\": %d,\n", rep.w4b_ok)
	fmt.sbprintf(&gb, "  \"w6_ok\": %d,\n", rep.w6_ok)
	fmt.sbprintf(&gb, "  \"w6_noprio_desync\": %d,\n", rep.w6_noprio_desync)
	fmt.sbprintf(&gb, "  \"w11_ok\": %d,\n", rep.w11_ok)
	fmt.sbprintf(&gb, "  \"w11_max_dwell_writes\": %d,\n", rep.w11_max_dwell_wr)
	fmt.sbprintf(&gb, "  \"w7_coin_births\": %d,\n", rep.w7_coin_births)
	fmt.sbprintf(&gb, "  \"w7_noise_births\": %d,\n", rep.w7_noise_births)
	fmt.sbprintf(&gb, "  \"w13_exo_t1\": %d,\n", rep.w13_exo_t1)
	fmt.sbprintf(&gb, "  \"w13_exo_t2\": %d,\n", rep.w13_exo_t2)
	fmt.sbprintf(&gb, "  \"w13_in_t1\": %d,\n", rep.w13_in_t1)
	fmt.sbprintf(&gb, "  \"w13_in_t2\": %d,\n", rep.w13_in_t2)
	fmt.sbprintf(&gb, "  \"w8_ambig_ok\": %d,\n", rep.w8_ambig_ok)
	fmt.sbprintf(&gb, "  \"w8_resolve_ok\": %d,\n", rep.w8_resolve_ok)
	fmt.sbprintf(&gb, "  \"w14_wake_ok\": %d,\n", rep.w14_wake_ok)
	fmt.sbprintf(&gb, "  \"w14_wake_tick_sum\": %d,\n", rep.w14_wake_tick_sum)
	fmt.sbprintf(&gb, "  \"w14_c_ok\": %d,\n", rep.w14_c_ok)
	fmt.sbprintf(&gb, "  \"trackb_false_wakes\": %d,\n", rep.trackb_false_wakes)
	fmt.sbprintf(&gb, "  \"trackb_coin_vs_coin_wakes\": %d,\n", rep.trackb_coin_wakes)
	fmt.sbprintf(&gb, "  \"trial3_match_ok\": %d,\n", rep.trial3_match_ok)
	fmt.sbprintf(&gb, "  \"trial3_censored\": %d,\n", rep.trial3_censored)
	fmt.sbprintf(&gb, "  \"all_gates_ok\": %v\n", rep.all_gates_ok)
	fmt.sbprint(&gb, "}\n")
	if os.write_entire_file(fmt.tprintf("%s\\GATE-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(gb)) != nil { os.exit(1) }

	// 4. Emit OCELLUS.json (deterministic)
	rows := [3]u64{0b011, 0b110, 0b101}
	rhs  := [3]u8{1, 1, 1}
	sat, dmask, vcert := cs.cs_f2_solve_or_dual(rows[:], rhs[:])
	ob := strings.builder_make()
	defer strings.builder_destroy(&ob)
	fmt.sbprintf(&ob, "{{\n  \"schema\": \"chronospindle-a001-ocellus-v1\",\n  \"slots\": [15, 16, 17, 18],\n  \"receipt_bytes\": %d,\n  \"f2_3liar_sat\": %v,\n  \"f2_3liar_dual_mask\": \"0b%b\",\n  \"f2_3liar_valid\": %v,\n  \"epistemic_checks\": 10\n}}\n",
		size_of(cs.Ocellus_Receipt), sat, dmask, vcert)
	if os.write_entire_file(fmt.tprintf("%s\\CHRONOSPINDLE-A001-OCELLUS.json", out_dir), transmute([]u8)strings.to_string(ob)) != nil { os.exit(1) }

	// 5. Emit ETHOGRAM.json (deterministic summary digest)
	eh: u64 = 0x4353_E740_0000_0001
	for i in 0..<rep.n_rows {
		eh = cs.cs_mix64(eh, u64(rep.rows[i].passed) | (u64(rep.rows[i].total) << 16) | (u64(1 if rep.rows[i].target_ok else 0) << 32))
	}
	eb := strings.builder_make()
	defer strings.builder_destroy(&eb)
	fmt.sbprintf(&eb, "{{\n  \"schema\": \"chronospindle-a001-ethogram-v1\",\n  \"rows\": %d,\n  \"ethogram_digest\": \"0x%016x\",\n  \"zero_raw_buffer\": true,\n  \"zero_floats\": true,\n  \"zero_oracle\": true\n}}\n", rep.n_rows, eh)
	if os.write_entire_file(fmt.tprintf("%s\\CHRONOSPINDLE-A001-ETHOGRAM.json", out_dir), transmute([]u8)strings.to_string(eb)) != nil { os.exit(1) }

	// 6. Emit TIMING-SIDECAR.json (excluded from dual-pass determinism diff!)
	tb := strings.builder_make()
	defer strings.builder_destroy(&tb)
	fmt.sbprintf(&tb, "{{\n  \"schema\": \"chronospindle-a001-timing-v1\",\n  \"elapsed_ms\": %d\n}}\n", elapsed_ms)
	if os.write_entire_file(fmt.tprintf("%s\\CHRONOSPINDLE-A001-TIMING-SIDECAR.json", out_dir), transmute([]u8)strings.to_string(tb)) != nil { os.exit(1) }

	fmt.printf("CHRONOSPINDLE_RUN_OK all_gates_ok=%v tile_bytes=%d elapsed_ms=%d\n", rep.all_gates_ok, size_of(cs.Chronospindle_Tile), elapsed_ms)
}
