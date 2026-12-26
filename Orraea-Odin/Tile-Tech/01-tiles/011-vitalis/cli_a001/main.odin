package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import vt "../src"

main :: proc() {
	if len(os.args) >= 4 && (os.args[1] == "--cold-write" || os.args[1] == "--cold-verify" || os.args[1] == "--cold-tamper") {
		dir := os.args[2]
		hz_i, _ := strconv.parse_int(os.args[3])
		hz := u32(hz_i)

		core: vt.Vitalis_Core
		vt.vt_core_init(&core)
		vt.vt_mint(&core.treasury, vt.VT_CUR_VITA, 200)
		vt.vt_mint(&core.treasury, vt.VT_CUR_LUX, 64)
		vt.vt_mint(&core.treasury, vt.VT_CUR_MEMORIA, 32)
		core.regulator.tick_t = u64(hz) * 100
		// Advance sliding window so bitmap has multiple live bits set!
		ok1, s1, _ := vt.vt_reserve_op(&core, 10 + hz, 0, 1, vt.VT_CUR_VITA, 4, 10)
		if !ok1 { os.exit(3) }
		_, _ = vt.vt_settle_op(&core, s1, 3, vt.VT_OUT_COMMIT, 1, 12)
		// Leave second op IN-FLIGHT (VT_OUT_RESERVED) so reserved > 0 across restart!
		ok2, s2, _ := vt.vt_reserve_op(&core, 11 + hz, 10 + hz, 3, vt.VT_CUR_LUX, 5, 13)
		if !ok2 { os.exit(3) }
		recs2 := [2]vt.Vitalis_Receipt_32{core.receipts[s1 & 63], core.receipts[s2 & 63]}

		if os.args[1] == "--cold-write" {
			wr := vt.vt_cold_write(dir, &core.treasury, &core.regulator, &core.mother, &recs2, hz)
			fmt.printfln("VT_COLD_WRITE ok=%v abi=0x%08x horizon=%d inc=%d inflight=%d win_nz=%v digest=%s",
				wr.ok, wr.envelope_abi, hz, wr.incarnation_written, wr.inflight_reserved_sum, wr.win_mask_nonzero, string(wr.digest_hex[:]))
			if !wr.ok { os.exit(2) }
			return
		}
		tamper := (os.args[1] == "--cold-tamper")
		if tamper { core.mother.constitutional_salt ~= 1 }
		vr := vt.vt_cold_verify(dir, &core.treasury, &core.regulator, &core.mother, &recs2, 10 + hz, hz)
		fmt.printfln("VT_COLD_VERIFY ok=%v abi=0x%08x horizon=%d records=%d inc=%d->%d reopen_bytes=%d reopen_sha=%d live_h=%d tr_ok=%v reg_ok=%v mom_ok=%v rec_ok=%v cons_ok=%v dup_caught=%v inflight=%d win_nz=%v digest=%s",
			vr.ok, vr.envelope_abi, vr.horizon, vr.record_count,
			vr.incarnation_written, vr.incarnation_reopened,
			vr.reopen_payload_bytes, vr.reopen_payload_sha_checks, vr.max_live_handles,
			vr.treasury_ok, vr.regulator_ok, vr.mother_ok, vr.receipts_ok,
			vr.conserv_ok, vr.post_restore_dup_caught, vr.inflight_reserved_sum, vr.win_mask_nonzero,
			string(vr.digest_hex[:]))
		if !tamper && !vr.ok { os.exit(4) }
		return
	}

	out_dir := "C:\\orraea-odin-target\\vitalis\\a001"
	if len(os.args) >= 2 { out_dir = os.args[1] }
	_ = os.make_directory_all(out_dir)

	core := new(vt.Vitalis_Core); defer free(core)

	t0 := time.now()
	end1m := vt.vt_run_endurance_1m(core)
	t_end1m := u64(time.duration_microseconds(time.since(t0)))

	t1 := time.now()
	v7 := vt.vt_run_v7_eqbyte()
	t_v7 := u64(time.duration_microseconds(time.since(t1)))

	t2 := time.now()
	v8a := vt.vt_run_v8a()
	t_v8a := u64(time.duration_microseconds(time.since(t2)))

	t3 := time.now()
	v8bc := vt.vt_run_v8bc()
	t_v8bc := u64(time.duration_microseconds(time.since(t3)))

	t4 := time.now()
	v8d := vt.vt_run_v8d()
	v8e := vt.vt_run_v8e()
	t_v8de := u64(time.duration_microseconds(time.since(t4)))

	t5 := time.now()
	v5 := vt.vt_run_v5_and_v9c(core)
	v9b := vt.vt_run_v9b()
	t_v5_9 := u64(time.duration_microseconds(time.since(t5)))

	// 1. VT-A001-ECONOMY.csv (V8-A + V8-B/C)
	w_names := [5]string{"stable", "switch", "hidden", "partial", "drought"}
	m_names := [3]string{"fixed_lease", "fixed_adaptive", "sigma_reg"}
	bc_names := [6]string{"uniform", "local", "joint", "lease_coalition", "adaptive_joint", "fac_lease_adaptive"}

	esb := strings.builder_make(); defer strings.builder_destroy(&esb)
	fmt.sbprintln(&esb, "suite,world_or_arm,mode,util_or_total,cost_or_tail,maxgap,conserv_viols,extra_a,extra_b")
	for w in 0 ..< 5 {
		for m in 0 ..< 3 {
			r := v8a.rows[w][m]
			fmt.sbprintfln(&esb, "v8a,%s,%s,%d,%d,%d,%d,%d,%d",
				w_names[w], m_names[m], r.util_per_1000, r.cost_per_1000, r.maxgap, r.conserv_viols, r.drought_lux_ops, r.end_lux_q8)
		}
	}
	for m in 0 ..< 6 {
		r := v8bc.rows[m]
		fmt.sbprintfln(&esb, "v8bc,coalition16,%s,%d,%d,%d,%d,%d,%d",
			bc_names[m], r.total_util, r.tail_util, r.fac_maxgap, r.conserv_viol, r.total_cost, r.credit_viol)
	}
	_ = os.write_entire_file(fmt.tprintf("%s\\VT-A001-ECONOMY.csv", out_dir), transmute([]u8)strings.to_string(esb))

	// 2. VT-A001-MEMORY-EQBYTE.csv
	v7_names := [5]string{"LRU_16_256B", "Anchor_16_256B", "Admit_12d_8g8_256B", "Admit_14d_8g4_256B", "Admit_16d_16g_384B_ref"}
	msb := strings.builder_make(); defer strings.builder_destroy(&msb)
	fmt.sbprintln(&msb, "arm,bytes,hits,writes,ret,denied,total,hit_bp")
	for i in 0 ..< 5 {
		r := v7.rows[i]
		fmt.sbprintfln(&msb, "%s,%d,%d,%d,%d,%d,%d,%d",
			v7_names[i], r.bytes, r.hits, r.writes, r.ret, r.denied, r.total, r.hit_bp)
	}
	_ = os.write_entire_file(fmt.tprintf("%s\\VT-A001-MEMORY-EQBYTE.csv", out_dir), transmute([]u8)strings.to_string(msb))

	// 3. VT-A001-DELIBERATION.csv (V5 + Fair KV + V9-C PRISM debt)
	dsb := strings.builder_make(); defer strings.builder_destroy(&dsb)
	fmt.sbprintln(&dsb, "metric,value,denom")
	fmt.sbprintfln(&dsb, "v5_chain_exact_vt,%d,%d", v5.chain_exact_vt, v5.chain_queries)
	fmt.sbprintfln(&dsb, "v5_chain_exact_1hop_kv,%d,%d", v5.chain_exact_kv, v5.chain_queries)
	fmt.sbprintfln(&dsb, "v5_cycles_killed,%d,%d", v5.cycles_killed, v5.cycles_injected)
	fmt.sbprintfln(&dsb, "v5_bogus_refused,%d,%d", v5.bogus_refused, v5.bogus_injected)
	fmt.sbprintfln(&dsb, "v5_vita_reclaimed,%d,0", v5.vita_reclaimed)
	fmt.sbprintfln(&dsb, "ow_mutable_kv,%d,%d", v5.ow_mutable_kv, v5.ow_total_bits)
	fmt.sbprintfln(&dsb, "ow_generation_kv,%d,%d", v5.ow_generation_kv, v5.ow_total_bits)
	fmt.sbprintfln(&dsb, "ow_recency_kv,%d,%d", v5.ow_recency_kv, v5.ow_total_bits)
	fmt.sbprintfln(&dsb, "ow_s1p_delta_foem,%d,%d", v5.ow_s1p_delta_foem, v5.ow_total_bits)
	fmt.sbprintfln(&dsb, "v9c_prism_vol_h0,%d,0", v5.prism_vol_h0)
	fmt.sbprintfln(&dsb, "v9c_prism_vol_h1,%d,0", v5.prism_vol_h1)
	fmt.sbprintfln(&dsb, "v9c_prism_vol_h2,%d,0", v5.prism_vol_h2)
	fmt.sbprintfln(&dsb, "v9c_prism_vol_h3,%d,0", v5.prism_vol_h3)
	fmt.sbprintfln(&dsb, "v9c_prism_lux_debt,%d,0", v5.prism_lux_debt)
	_ = os.write_entire_file(fmt.tprintf("%s\\VT-A001-DELIBERATION.csv", out_dir), transmute([]u8)strings.to_string(dsb))

	// 4. VT-A001-TRANSPLANT.csv (V9-B + V8-D + V8-E)
	d_names := [7]string{"recurring_96", "transient_8", "b_24", "b_28", "b_32", "b_36", "b_40"}
	dm_names := [3]string{"never_invest", "always_invest", "vitalis_gate"}
	tsb := strings.builder_make(); defer strings.builder_destroy(&tsb)
	fmt.sbprintln(&tsb, "suite,label,mode,primary,secondary,tertiary,quaternary")
	fmt.sbprintfln(&tsb, "v9b,newborn,init_%d_%d_%d,%d,%d,0,0",
		v9b.newborn_init_period, v9b.newborn_init_thr, v9b.newborn_init_lux_q8,
		v9b.newborn_total_util, v9b.newborn_early_util)
	fmt.sbprintfln(&tsb, "v9b,transplant,init_%d_%d_%d,%d,%d,%d,%d",
		v9b.transplant_init_period, v9b.transplant_init_thr, v9b.transplant_init_lux_q8,
		v9b.transplant_total_util, v9b.transplant_early_util, v9b.delta_total, v9b.delta_early)
	for r in 0 ..< 7 {
		for m in 0 ..< 3 {
			c := v8d.rows[r][m]
			fmt.sbprintfln(&tsb, "v8d,%s,%s,%d,%d,%d,%d", d_names[r], dm_names[m], c.net_roi, c.invested, c.false_inv, c.false_ref)
		}
	}
	fmt.sbprintfln(&tsb, "v8e,naive_conf,uncalibrated,%d,%d,%d,%d",
		v8e.naive.util_per_1000, v8e.naive.fraud_picks, v8e.naive.fraud_exploit_picks, v8e.naive.post_shift_honest_bp)
	fmt.sbprintfln(&tsb, "v8e,vitalis_cal_trust,guarded,%d,%d,%d,%d",
		v8e.guarded.util_per_1000, v8e.guarded.fraud_picks, v8e.guarded.fraud_exploit_picks, v8e.guarded.post_shift_honest_bp)
	_ = os.write_entire_file(fmt.tprintf("%s\\VT-A001-TRANSPLANT.csv", out_dir), transmute([]u8)strings.to_string(tsb))

	// 5. Deterministic VT-A001-RECEIPT.json (ZERO timings!)
	rsb := strings.builder_make(); defer strings.builder_destroy(&rsb)
	fmt.sbprintln(&rsb, "{")
	fmt.sbprintln(&rsb, "  \"run\": \"vitalis-a001\",")
	fmt.sbprintfln(&rsb, "  \"abi_bytes\": {{\"receipt32\": %d, \"treasury64\": %d, \"regulator64\": %d, \"mother64\": %d, \"core_bytes\": %d, \"ocellus_slots_allocated\": 0}},",
		size_of(vt.Vitalis_Receipt_32), size_of(vt.Vitalis_Treasury_64), size_of(vt.Vitalis_Regulator_64), size_of(vt.VT_Mother_64), size_of(vt.Vitalis_Core))
	fmt.sbprintfln(&rsb, "  \"vt_g2_endurance_1m\": {{\"ticks\": %d, \"commits\": %d, \"partial_reclaims\": %d, \"cancellations\": %d, \"dup_rejected\": %d, \"budget_abstains\": %d, \"drought_lux_ops\": %d, \"total_reclaimed\": %d, \"conserv_viols\": %d, \"neg_balance_viols\": %d}},",
		end1m.ticks, end1m.commits, end1m.partial_reclaims, end1m.cancellations,
		end1m.dup_rejected, end1m.budget_abstains, end1m.drought_lux_ops,
		end1m.total_reclaimed, end1m.conserv_viols, end1m.neg_balance_viols)
	fmt.sbprintln(&rsb, "  \"vt_g3_v7_eqbyte\": [")
	for i in 0 ..< 5 {
		r := v7.rows[i]
		comma := "," if i < 4 else ""
		fmt.sbprintfln(&rsb, "    {{\"arm\": \"%s\", \"bytes\": %d, \"hits\": %d, \"writes\": %d, \"ret\": %d, \"denied\": %d, \"total\": %d, \"hit_bp\": %d}}%s",
			v7_names[i], r.bytes, r.hits, r.writes, r.ret, r.denied, r.total, r.hit_bp, comma)
	}
	fmt.sbprintln(&rsb, "  ],")
	fmt.sbprintln(&rsb, "  \"vt_g4_v8a\": {")
	for w in 0 ..< 5 {
		comma_w := "," if w < 4 else ""
		fmt.sbprintfln(&rsb, "    \"%s\": {{\"fixed_lease\": {{\"util_per_1000\": %d, \"drought_lux_ops\": %d, \"viol\": %d}}, \"fixed_adaptive\": {{\"util_per_1000\": %d, \"drought_lux_ops\": %d, \"viol\": %d}}, \"sigma_reg\": {{\"util_per_1000\": %d, \"drought_lux_ops\": %d, \"end_lux_q8\": %d, \"end_period\": %d, \"viol\": %d}}}}%s",
			w_names[w],
			v8a.rows[w][0].util_per_1000, v8a.rows[w][0].drought_lux_ops, v8a.rows[w][0].conserv_viols,
			v8a.rows[w][1].util_per_1000, v8a.rows[w][1].drought_lux_ops, v8a.rows[w][1].conserv_viols,
			v8a.rows[w][2].util_per_1000, v8a.rows[w][2].drought_lux_ops, v8a.rows[w][2].end_lux_q8, v8a.rows[w][2].end_period, v8a.rows[w][2].conserv_viols,
			comma_w)
	}
	fmt.sbprintln(&rsb, "  },")
	fmt.sbprintln(&rsb, "  \"vt_g4_v8bc\": {")
	for m in 0 ..< 6 {
		r := v8bc.rows[m]
		comma := "," if m < 5 else ""
		fmt.sbprintfln(&rsb, "    \"%s\": {{\"total_util\": %d, \"tail_util\": %d, \"total_cost\": %d, \"fac_maxgap\": %d, \"conserv_viol\": %d, \"credit_viol\": %d}}%s",
			bc_names[m], r.total_util, r.tail_util, r.total_cost, r.fac_maxgap, r.conserv_viol, r.credit_viol, comma)
	}
	fmt.sbprintln(&rsb, "  },")
	fmt.sbprintfln(&rsb, "  \"vt_g5_v8d\": {{\"recurring_96_gate_roi\": %d, \"recurring_96_inv\": %d, \"transient_8_gate_roi\": %d, \"transient_8_inv\": %d, \"transient_8_always_roi\": %d, \"b_24_gate_roi\": %d, \"b_32_gate_roi\": %d, \"b_40_gate_roi\": %d}},",
		v8d.rows[0][2].net_roi, v8d.rows[0][2].invested,
		v8d.rows[1][2].net_roi, v8d.rows[1][2].invested, v8d.rows[1][1].net_roi,
		v8d.rows[2][2].net_roi, v8d.rows[4][2].net_roi, v8d.rows[6][2].net_roi)
	fmt.sbprintfln(&rsb, "  \"vt_g5_v8e\": {{\"naive_util\": %d, \"naive_fraud_picks\": %d, \"naive_fraud_exploit_picks\": %d, \"naive_fraud_bp\": %d, \"naive_post_honest_bp\": %d, \"guarded_util\": %d, \"guarded_fraud_picks\": %d, \"guarded_fraud_exploit_picks\": %d, \"guarded_fraud_bp\": %d, \"guarded_post_honest_bp\": %d, \"guarded_strikes\": %d, \"guarded_mean_trust\": [%d, %d, %d]}},",
		v8e.naive.util_per_1000, v8e.naive.fraud_picks, v8e.naive.fraud_exploit_picks, v8e.naive.fraud_bp, v8e.naive.post_shift_honest_bp,
		v8e.guarded.util_per_1000, v8e.guarded.fraud_picks, v8e.guarded.fraud_exploit_picks, v8e.guarded.fraud_bp, v8e.guarded.post_shift_honest_bp,
		v8e.guarded.strikes, v8e.guarded.mean_trust[0], v8e.guarded.mean_trust[1], v8e.guarded.mean_trust[2])
	fmt.sbprintfln(&rsb, "  \"vt_g6_v5_v9c\": {{\"chain_queries\": %d, \"chain_exact_vt\": %d, \"chain_exact_kv\": %d, \"cycles_killed\": %d, \"cycles_injected\": %d, \"bogus_refused\": %d, \"bogus_injected\": %d, \"vita_reclaimed\": %d, \"conserv_viols\": %d, \"ow_total_bits\": %d, \"ow_mutable_kv\": %d, \"ow_generation_kv\": %d, \"ow_recency_kv\": %d, \"ow_s1p_delta_foem\": %d, \"prism_vol\": [%d, %d, %d, %d], \"prism_lux_debt\": %d}},",
		v5.chain_queries, v5.chain_exact_vt, v5.chain_exact_kv,
		v5.cycles_killed, v5.cycles_injected, v5.bogus_refused, v5.bogus_injected,
		v5.vita_reclaimed, v5.conserv_viols,
		v5.ow_total_bits, v5.ow_mutable_kv, v5.ow_generation_kv, v5.ow_recency_kv, v5.ow_s1p_delta_foem,
		v5.prism_vol_h0, v5.prism_vol_h1, v5.prism_vol_h2, v5.prism_vol_h3, v5.prism_lux_debt)
	fmt.sbprintfln(&rsb, "  \"vt_g6_v9b\": {{\"newborn_init\": [%d, %d, %d], \"transplant_init\": [%d, %d, %d], \"newborn_total\": %d, \"newborn_early\": %d, \"transplant_total\": %d, \"transplant_early\": %d, \"delta_total\": %d, \"delta_early\": %d}}",
		v9b.newborn_init_period, v9b.newborn_init_thr, v9b.newborn_init_lux_q8,
		v9b.transplant_init_period, v9b.transplant_init_thr, v9b.transplant_init_lux_q8,
		v9b.newborn_total_util, v9b.newborn_early_util, v9b.transplant_total_util, v9b.transplant_early_util,
		v9b.delta_total, v9b.delta_early)
	fmt.sbprintln(&rsb, "}")
	if os.write_entire_file(fmt.tprintf("%s\\VT-A001-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(rsb)) != nil { os.exit(2) }

	// 6. Quarantined Timing Sidecar
	qsb := strings.builder_make(); defer strings.builder_destroy(&qsb)
	fmt.sbprintln(&qsb, "{")
	fmt.sbprintfln(&qsb, "  \"endurance_1m_us\": %d,", t_end1m)
	fmt.sbprintfln(&qsb, "  \"v7_eqbyte_us\": %d,", t_v7)
	fmt.sbprintfln(&qsb, "  \"v8a_us\": %d,", t_v8a)
	fmt.sbprintfln(&qsb, "  \"v8bc_us\": %d,", t_v8bc)
	fmt.sbprintfln(&qsb, "  \"v8de_us\": %d,", t_v8de)
	fmt.sbprintfln(&qsb, "  \"v5_v9bc_us\": %d", t_v5_9)
	fmt.sbprintln(&qsb, "}")
	_ = os.write_entire_file(fmt.tprintf("%s\\VT-A001-TIMING-SIDECAR.json", out_dir), transmute([]u8)strings.to_string(qsb))

	fmt.printfln("VT_A001_OK core=%dB end1m_viol=%d dup_rej=%d v7_admit_bp=%d v8bc_top=%d v8e_exp_fraud=%d->%d v5=%d/%d cyc=%d/%d bog=%d/%d v9b_d=%d",
		size_of(vt.Vitalis_Core), end1m.conserv_viols, end1m.dup_rejected, v7.rows[3].hit_bp,
		v8bc.rows[5].total_util, v8e.naive.fraud_exploit_picks, v8e.guarded.fraud_exploit_picks,
		v5.chain_exact_vt, v5.chain_queries, v5.cycles_killed, v5.cycles_injected, v5.bogus_refused, v5.bogus_injected, v9b.delta_total)
}
