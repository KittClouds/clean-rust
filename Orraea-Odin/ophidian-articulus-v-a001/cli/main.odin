package main

// ============================================================================
// OPHIDIAN · ARTICULUS V · EPISTEMIC VISCOSITY CLI Runner
// Executes Stage A (TileWires anatomy), Stage B (pilot), Stage C (256-cell
// parallel tournament), Stage D (7-law hillclimb + Twin Exp + 8 ablations),
// Stage E (sealed H8 EXILE transfer), cbwa-v2 crystal seal, & JSON receipts.
// Zero floats, zero `do`.
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import op "../src"

ARM_NAMES := [op.OP_NUM_ARMS]string{
	"V0_FIXED", "V1_FIXED_RATE", "V2_COMPETENCE", "V3_CUM_UCB",
	"V4_FRESH_UCB", "V5_FIXED_VISC", "V6_ACQ_VISC", "V7_REL_CREDIT",
}
EST_NAMES := [op.OP_NUM_ESTS]string{"CUM_MEAN", "EMA_Q12"}
HAB_NAMES := [op.OP_NUM_HABS]string{
	"H0_ECHO", "H1_SYNERGIA", "H2_VOID", "H3_METAMORPH", "H4_OUROBOROS",
	"H5_SILENT_BLOOM", "H6_FALSE_SPRING", "H7_SEASONS", "H8_EXILE_SEALED",
}
VLAW_NAMES := [op.OP_NUM_VLAWS]string{
	"V_ADD", "V_MUL", "V_ASYM", "V_DUAL", "V_CTX", "V_OUTCOME_TAU", "V_LST_MU",
}

parse_u32_arg :: proc(s: string) -> u32 {
	v: u32 = 0
	for ch in s {
		if ch >= '0' && ch <= '9' { v = v * 10 + u32(ch - '0') }
	}
	return v
}

main :: proc() {
	out_dir := "C:/orraea-odin-target/ophidian-articulus-v-a001/run1"
	n_lives: u32 = 512 // 512 x 4096 x 256 cells = 536,870,912 real ticks!
	n_ticks: u32 = 4096
	for arg in os.args[1:] {
		if strings.has_prefix(arg, "--out=") { out_dir = arg[len("--out="):] }
		else if strings.has_prefix(arg, "--lives=") {
			v := parse_u32_arg(arg[len("--lives="):])
			if v >= 16 { n_lives = v }
		}
	}

	t0 := time.now()
	fmt.printf("==========================================================================\n")
	fmt.printf("OPHIDIAN · ARTICULUS V · EPISTEMIC VISCOSITY (lives=%d, ticks=%d)\n", n_lives, n_ticks)
	fmt.printf("==========================================================================\n")

	led := op.Ledger{root = op.OP_CHAIN_SEED}
	recs: [16]op.Ophidian_Receipt_64
	n_recs := 0

	// ---- STAGE A: Native Anatomy Qualification (REAL TileWires-a002 + Donors) ----
	sa := op.run_stage_a_anatomy()
	fmt.printf("[STAGE A · ANATOMY] pass=%v drc=%v | ECHO(W=%d C=%d) SYN(W=%d C=%d COOP=%d SEV=%d) | H5_eq=%v pkts=%d/%d bad=%d | LST_mu=%d\n",
		sa.passed, sa.drc_ok,
		sa.walsh_only_echo_hits, sa.cap_only_echo_hits,
		sa.walsh_only_syn_hits, sa.cap_only_syn_hits, sa.coop_syn_hits, sa.severed_syn_hits,
		sa.h5_obs_equiv_exact, sa.packets_verified, sa.packets_sealed, sa.packets_bad_crc, sa.lst_mu_q16_after)
	recs[n_recs] = op.Ophidian_Receipt_64{
		result_u64 = u64(sa.coop_syn_hits), aux_u64 = u64(sa.severed_syn_hits),
		stage = 0, status = 0 if sa.passed else 1,
	}
	op.seal_receipt(&led, &recs[n_recs]); n_recs += 1

	// ---- STAGE B: Instrument Pilot (16 paired lifetimes x 1024 ticks across V0..V7 x 8 dev habs) ----
	tc_b := op.run_stage_c_tournament(16, 1024)
	defer delete(tc_b)
	pilot_ok := true
	for c in tc_b {
		if c.lifetimes != 16 || c.hits_sum == 0 { pilot_ok = false }
	}
	fmt.printf("[STAGE B · PILOT] cells=%d ok=%v\n", len(tc_b), pilot_ok)

	// ---- STAGE C: Full 256-Cell Developmental Tournament ----
	tc := op.run_stage_c_tournament(n_lives, n_ticks)
	defer delete(tc)
	total_ticks := u64(len(tc)) * u64(n_lives) * u64(n_ticks)
	fmt.printf("[STAGE C · TOURNAMENT] cells=%d lifetimes=%d total_ticks=%d\n",
		len(tc), u64(len(tc)) * u64(n_lives), total_ticks)

	// Print headline EMA_Q12 CLEAN summary matrix (net_util/life & H5 bloom_lat & H2 void inv)
	fmt.printf("  Arm             | H0_ECHO  | H1_SYN   | H2_VOID(inv) | H3_META  | H4_OURO  | H5_BLM(lat,d%%) | H6_FSPR  | H7_SEAS\n")
	for ai in 0 ..< op.OP_NUM_ARMS {
		idx_base := (ai * op.OP_NUM_ESTS + 1) * op.OP_NUM_DEV_HABS * op.OP_NUM_NOISE // est=EMA_Q12, noise=CLEAN
		h0 := tc[idx_base + 0 * 2].net_util_sum / i64(n_lives)
		h1 := tc[idx_base + 1 * 2].net_util_sum / i64(n_lives)
		h2 := tc[idx_base + 2 * 2].inv_sum / u64(n_lives)
		h3 := tc[idx_base + 3 * 2].net_util_sum / i64(n_lives)
		h4 := tc[idx_base + 4 * 2].net_util_sum / i64(n_lives)
		h5 := tc[idx_base + 5 * 2]
		h5_lat := h5.bloom_lat_sum / u64(n_lives)
		h5_dp := (h5.bloom_disc_sum * 100) / u64(n_lives)
		h6 := tc[idx_base + 6 * 2].net_util_sum / i64(n_lives)
		h7 := tc[idx_base + 7 * 2].net_util_sum / i64(n_lives)
		fmt.printf("  %-15s | %8d | %8d | %12d | %8d | %8d | %6d (%3d%%) | %8d | %8d\n",
			ARM_NAMES[ai], h0, h1, h2, h3, h4, h5_lat, h5_dp, h6, h7)
		recs[n_recs] = op.Ophidian_Receipt_64{
			result_u64 = h5_lat, aux_u64 = h2,
			net_util_i64 = h5.net_util_sum, opp_regret = h5.opp_regret_sum,
			lifetimes = n_lives, stage = 2, arm = u8(ai), est = 1, status = 0,
		}
		op.seal_receipt(&led, &recs[n_recs]); n_recs += 1
	}

	// ---- STAGE D: 7-Law Viscosity Hillclimb + Twin Experiment + 8 Causal Interventions ----
	hl_lives: u32 = min(n_lives, 256)
	hc_rows, best_vl := op.run_stage_d_hillclimb(hl_lives, n_ticks)
	fmt.printf("\n[STAGE D · HILLCLIMB] best_vlaw=%s (lives=%d)\n", VLAW_NAMES[int(best_vl)], hl_lives)
	for r in hc_rows {
		fmt.printf("  %-14s | H2_inv=%5d | H5_lat=%4d (%3d%%) H5_net=%6d | H6_net=%6d | H7_net=%6d | J=%d\n",
			VLAW_NAMES[int(r.vlaw)], r.h2_void_inv / u64(hl_lives),
			r.h5_bloom_lat / u64(hl_lives), (r.h5_bloom_hit * 100) / u64(hl_lives),
			r.h5_net_sum / i64(hl_lives), r.h6_fs_net / i64(hl_lives), r.h7_seas_net / i64(hl_lives),
			r.joint_score / i64(hl_lives))
	}

	tw_rep := op.run_twin_experiment(best_vl, hl_lives)
	fmt.printf("\n[STAGE D · TWIN EXPERIMENT] n=%d | dev_tauB: stat=%d fast=%d | probe384(pr,net): stat=(%d,%d) fast=(%d,%d) transplant=(%d,%d) util_only=%d shuf_net=%d\n",
		tw_rep.n_twins,
		tw_rep.stat_dev_tau_b_avg / u64(tw_rep.n_twins), tw_rep.fast_dev_tau_b_avg / u64(tw_rep.n_twins),
		tw_rep.stat_probe_probes / u64(tw_rep.n_twins), tw_rep.stat_probe_net / i64(tw_rep.n_twins),
		tw_rep.fast_probe_probes / u64(tw_rep.n_twins), tw_rep.fast_probe_net / i64(tw_rep.n_twins),
		tw_rep.transplanted_probes / u64(tw_rep.n_twins), tw_rep.transplanted_net / i64(tw_rep.n_twins),
		tw_rep.util_trans_probes / u64(tw_rep.n_twins), tw_rep.shuffled_net / i64(tw_rep.n_twins))

	abls := op.run_causal_ablations(best_vl, hl_lives, n_ticks)
	fmt.printf("\n[STAGE D · CAUSAL ABLATIONS]\n")
	for a in abls {
		fmt.printf("  %-18s | H1_syn=%7d | H2_inv=%5d | H5_lat=%5d H5_net=%7d | H7_net=%7d\n",
			a.name, a.h1_syn_net / i64(hl_lives), a.h2_void_inv / u64(hl_lives),
			a.h5_lat_avg / u64(hl_lives), a.h5_net / i64(hl_lives), a.h7_net / i64(hl_lives))
	}

	// ---- STAGE E: Frozen Sealed EXILE Transfer (H8, CORRUPTED) ----
	ex_rows := op.run_stage_e_exile(best_vl, hl_lives, n_ticks)
	fmt.printf("\n[STAGE E · SEALED H8 EXILE (CORRUPTED, frozen vlaw=%s)]\n", VLAW_NAMES[int(best_vl)])
	for ai in 0 ..< op.OP_NUM_ARMS {
		er := ex_rows[ai]
		fmt.printf("  %-15s | net=%7d | acc=%2d%% | coop_t=%4d | unprod=%2d | prod=%2d\n",
			ARM_NAMES[ai], er.net_util_sum / i64(hl_lives),
			(er.hits_sum * 100) / (u64(hl_lives) * u64(n_ticks)),
			er.coop_ticks_sum / u64(hl_lives), er.unprod_sum / u64(hl_lives), er.prod_sum / u64(hl_lives))
	}
	recs[n_recs] = op.Ophidian_Receipt_64{
		result_u64 = u64(best_vl), aux_u64 = u64(ex_rows[6].net_util_sum),
		net_util_i64 = ex_rows[6].net_util_sum, opp_regret = ex_rows[6].opp_regret_sum,
		lifetimes = hl_lives, stage = 4, arm = 6, hab = 8, status = 0,
	}
	op.seal_receipt(&led, &recs[n_recs]); n_recs += 1

	// Live cbwa-v2 crystal seal of frozen candidate config + receipts!
	frozen_cfg := op.default_cfg(.V6_ACQ_VISC, .EMA_Q12, best_vl)
	cfg_raw := transmute([size_of(op.Org_Config)]u8)frozen_cfg
	cok, cbytes, csha := op.op_cbwa_seal(cfg_raw[:], recs[:n_recs])
	elapsed_ms := i64(time.duration_milliseconds(time.since(t0)))
	fmt.printf("\n[CBWA-V2] ok=%v bytes=%d | ELAPSED=%d ms | ROOT=%016x\n", cok, cbytes, elapsed_ms, led.root)

	// Export deterministic JSON (note: elapsed_ms excluded from det check in Python oracle)
	sb: strings.Builder
	strings.builder_init(&sb)
	defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb, "{{\n  \"campaign\": \"ophidian-articulus-v-a001\",\n  \"authority\": \"proposed\",\n  \"qualification\": \"HOLD\",\n  \"review\": \"ai_only_self_audit\",\n")
	fmt.sbprintf(&sb, "  \"elapsed_ms\": %d,\n  \"final_chain_root\": \"%016x\",\n  \"n_lives\": %d,\n  \"n_ticks\": %d,\n  \"total_stage_c_ticks\": %d,\n",
		elapsed_ms, led.root, n_lives, n_ticks, total_ticks)
	fmt.sbprintf(&sb, "  \"best_vlaw\": \"%s\",\n  \"cbwa_ok\": %v,\n  \"cbwa_bytes\": %d,\n  \"cbwa_sha256\": \"",
		VLAW_NAMES[int(best_vl)], cok, cbytes)
	for b in csha { fmt.sbprintf(&sb, "%02x", b) }
	strings.write_string(&sb, "\",\n")
	fmt.sbprintf(&sb, "  \"stage_a\": {{\"passed\": %v, \"drc_ok\": %v, \"walsh_echo\": %d, \"cap_echo\": %d, \"walsh_syn\": %d, \"cap_syn\": %d, \"coop_syn\": %d, \"severed_syn\": %d, \"h5_obs_equiv_exact\": %v, \"pkts_sealed\": %d, \"pkts_verified\": %d, \"pkts_bad_crc\": %d, \"lst_mu_q16\": %d}},\n",
		sa.passed, sa.drc_ok, sa.walsh_only_echo_hits, sa.cap_only_echo_hits,
		sa.walsh_only_syn_hits, sa.cap_only_syn_hits, sa.coop_syn_hits, sa.severed_syn_hits,
		sa.h5_obs_equiv_exact, sa.packets_sealed, sa.packets_verified, sa.packets_bad_crc, sa.lst_mu_q16_after)
	strings.write_string(&sb, "  \"stage_c_ema_clean\": [\n")
	for ai in 0 ..< op.OP_NUM_ARMS {
		ib := (ai * op.OP_NUM_ESTS + 1) * op.OP_NUM_DEV_HABS * op.OP_NUM_NOISE
		fmt.sbprintf(&sb, "    {{\"arm\": \"%s\", \"h0_net\": %d, \"h1_net\": %d, \"h2_inv\": %d, \"h3_net\": %d, \"h4_net\": %d, \"h5_net\": %d, \"h5_lat\": %d, \"h5_disc\": %d, \"h6_net\": %d, \"h7_net\": %d}}%s\n",
			ARM_NAMES[ai],
			tc[ib + 0*2].net_util_sum, tc[ib + 1*2].net_util_sum, tc[ib + 2*2].inv_sum,
			tc[ib + 3*2].net_util_sum, tc[ib + 4*2].net_util_sum, tc[ib + 5*2].net_util_sum,
			tc[ib + 5*2].bloom_lat_sum, tc[ib + 5*2].bloom_disc_sum,
			tc[ib + 6*2].net_util_sum, tc[ib + 7*2].net_util_sum,
			"," if ai < op.OP_NUM_ARMS - 1 else "")
	}
	strings.write_string(&sb, "  ],\n  \"stage_c_cum_clean\": [\n")
	for ai in 0 ..< op.OP_NUM_ARMS {
		ib := (ai * op.OP_NUM_ESTS + 0) * op.OP_NUM_DEV_HABS * op.OP_NUM_NOISE
		fmt.sbprintf(&sb, "    {{\"arm\": \"%s\", \"h0_net\": %d, \"h1_net\": %d, \"h2_inv\": %d, \"h3_net\": %d, \"h4_net\": %d, \"h5_net\": %d, \"h5_lat\": %d, \"h5_disc\": %d, \"h6_net\": %d, \"h7_net\": %d}}%s\n",
			ARM_NAMES[ai],
			tc[ib + 0*2].net_util_sum, tc[ib + 1*2].net_util_sum, tc[ib + 2*2].inv_sum,
			tc[ib + 3*2].net_util_sum, tc[ib + 4*2].net_util_sum, tc[ib + 5*2].net_util_sum,
			tc[ib + 5*2].bloom_lat_sum, tc[ib + 5*2].bloom_disc_sum,
			tc[ib + 6*2].net_util_sum, tc[ib + 7*2].net_util_sum,
			"," if ai < op.OP_NUM_ARMS - 1 else "")
	}
	strings.write_string(&sb, "  ],\n  \"stage_d_hillclimb\": [\n")
	for vi in 0 ..< op.OP_NUM_VLAWS {
		r := hc_rows[vi]
		fmt.sbprintf(&sb, "    {{\"vlaw\": \"%s\", \"h2_inv\": %d, \"h5_lat\": %d, \"h5_disc\": %d, \"h5_net\": %d, \"h6_net\": %d, \"h7_net\": %d, \"joint\": %d}}%s\n",
			VLAW_NAMES[vi], r.h2_void_inv, r.h5_bloom_lat, r.h5_bloom_hit, r.h5_net_sum, r.h6_fs_net, r.h7_seas_net, r.joint_score,
			"," if vi < op.OP_NUM_VLAWS - 1 else "")
	}
	strings.write_string(&sb, "  ],\n")
	fmt.sbprintf(&sb, "  \"stage_d_twins\": {{\"n_twins\": %d, \"stat_tau_b\": %d, \"fast_tau_b\": %d, \"stat_nu_b\": %d, \"fast_nu_b\": %d, \"stat_probes\": %d, \"fast_probes\": %d, \"trans_probes\": %d, \"util_only_probes\": %d, \"stat_net\": %d, \"fast_net\": %d, \"trans_net\": %d, \"shuffled_net\": %d}},\n",
		tw_rep.n_twins, tw_rep.stat_dev_tau_b_avg, tw_rep.fast_dev_tau_b_avg,
		tw_rep.stat_dev_nu_b_avg, tw_rep.fast_dev_nu_b_avg,
		tw_rep.stat_probe_probes, tw_rep.fast_probe_probes,
		tw_rep.transplanted_probes, tw_rep.util_trans_probes,
		tw_rep.stat_probe_net, tw_rep.fast_probe_net, tw_rep.transplanted_net, tw_rep.shuffled_net)
	strings.write_string(&sb, "  \"stage_d_ablations\": [\n")
	for ii in 0 ..< len(abls) {
		a := abls[ii]
		fmt.sbprintf(&sb, "    {{\"name\": \"%s\", \"h1_net\": %d, \"h2_inv\": %d, \"h5_lat\": %d, \"h5_net\": %d, \"h7_net\": %d}}%s\n",
			a.name, a.h1_syn_net, a.h2_void_inv, a.h5_lat_avg, a.h5_net, a.h7_net, "," if ii < len(abls) - 1 else "")
	}
	strings.write_string(&sb, "  ],\n  \"stage_e_exile\": [\n")
	for ai in 0 ..< op.OP_NUM_ARMS {
		er := ex_rows[ai]
		fmt.sbprintf(&sb, "    {{\"arm\": \"%s\", \"net\": %d, \"hits\": %d, \"coop_ticks\": %d, \"unprod\": %d, \"prod\": %d}}%s\n",
			ARM_NAMES[ai], er.net_util_sum, er.hits_sum, er.coop_ticks_sum, er.unprod_sum, er.prod_sum,
			"," if ai < op.OP_NUM_ARMS - 1 else "")
	}
	strings.write_string(&sb, "  ]\n}\n")
	_ = os.write_entire_file(fmt.tprintf("%s/ophidian_results.json", out_dir), transmute([]u8)strings.to_string(sb))
}
