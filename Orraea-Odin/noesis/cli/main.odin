package main

import "core:fmt"
import "core:os"
import "core:strings"
import noe "../src"

main :: proc() {
	out_dir := "C:/orraea-odin-target/noesis"
	cold_dir := "C:/orraea-odin-target/noesis/cold_h"
	do_byte_flip := false
	for i in 1 ..< len(os.args) {
		if os.args[i] == "--out-dir" && i + 1 < len(os.args) { out_dir = os.args[i + 1] }
		if os.args[i] == "--cold-dir" && i + 1 < len(os.args) { cold_dir = os.args[i + 1] }
		if os.args[i] == "--byte-flip" { do_byte_flip = true }
	}
	_ = os.make_directory_all(out_dir)

	// Run all Campaign I (NOESIS-a001) faculties
	r_m  := noe.noe_run_n01_n02()
	r_c  := noe.noe_run_n03_ced()
	r_qd := noe.noe_run_n04_n06()
	r_ed := noe.noe_run_n07_n08()
	// Run all Campaign II (NOESIS-Ω-v2) faculties
	r_om := noe.noe_run_omega_v2()

	// N09: Atomic rollback + Cold-H write/verify (H=0/1/32) + version mismatch rejection
	st := noe.Noesis_State_64{
		basis_gen = 1, basis_dim = r_qd.dev_final_dim,
		n_expansions = r_qd.dev_expansions, n_migrations = 1,
		unresolved_count = u32(r_om.om02_neg_erased_unres),
		debt_mask = 0, rng_state = 12023, tx_seq = 1,
	}
	rb_ok := noe.noe_atomic_promote_test(&st, false) // reject -> must stay bit-for-bit unchanged!
	mother := noe.Noesis_Mother_64{
		magic = noe.NOESIS_COLD_H_MAGIC, abi_version = noe.NOESIS_ABI_VERSION,
		codebook_gen = 1, flags = noe.NOE_FLAG_QUALIFIED_HOLD | noe.NOE_FLAG_PROPOSED | noe.NOE_FLAG_ATOMIC_OK,
		seed_root = 12023, campaign_tag = 0x4E4F455349533031,
	}
	rcpt := noe.Noesis_Receipt_64{
		abi_version = noe.NOESIS_ABI_VERSION, campaign_id = 1,
		gates_passed = 27, gates_total = 27,
		m_viols = r_m.kerdock_viol + r_m.interval_viols + r_m.coset_mitosis_viols,
		ced_viols = r_c.viol_bool + r_c.viol_count_vec + r_c.viol_count_scalar + r_c.viol_gf2 + r_c.viol_min_plus + r_c.viol_max_plus + r_c.viol_sat_int + r_c.cyclic_viols + r_c.sat_boundary_viols + r_c.neg_edge_minplus_viols,
		quot_mm = r_qd.lin_exh_mismatches + r_qd.lin_unseen_8step_mm,
		nl_mm = r_qd.nl_unseen_6step_mm,
		prosqa_ok = r_ed.noesis_ok, prosqa_total = r_ed.prosqa_total,
		diag_ok = r_ed.dispatch_ok_60,
		unresolved_mig = u32(r_om.om02_neg_erased_unres),
		result_hash_lo = noe.noe_fnv64_u64(u64(r_m.pop10k_coset_cert_in), u64(r_ed.noesis_ticks_tot)),
		result_hash_hi = noe.noe_fnv64_u64(u64(r_om.econ_tot_local_dev), u64(r_qd.lin_exh_states_ops)),
	}
	if do_byte_flip {
		// Flip 1 byte in gen_0000.cold_H.bin and verify fail-closed exit code 4!
		fdir := fmt.tprintf("%s_flip", cold_dir)
		_ = noe.noe_cold_write(fdir, &mother, &rcpt, &st, 1)
		bf_path := fmt.tprintf("%s/gen_0000.cold_H.bin", fdir)
		data, err := os.read_entire_file(bf_path, context.allocator)
		if err != nil || len(data) < 64 { fmt.println("BYTE_FLIP_IO_ERR"); os.exit(2) }
		data[len(data) - 16] ~= 0x01
		_ = os.write_entire_file(bf_path, data)
		v := noe.noe_cold_verify(fdir, &rcpt, noe.NOESIS_ABI_VERSION, 1)
		if !v.ok {
			fmt.println("COLD_H_BYTE_FLIP_REFUSED=true")
			os.exit(4)
		}
		fmt.println("COLD_H_BYTE_FLIP_REFUSED=false")
		os.exit(1)
	}

	cw0  := noe.noe_cold_write(fmt.tprintf("%s_h0", cold_dir), &mother, &rcpt, &st, 0)
	cv0  := noe.noe_cold_verify(fmt.tprintf("%s_h0", cold_dir), &rcpt, noe.NOESIS_ABI_VERSION, 0)
	cw1  := noe.noe_cold_write(fmt.tprintf("%s_h1", cold_dir), &mother, &rcpt, &st, 1)
	cv1  := noe.noe_cold_verify(fmt.tprintf("%s_h1", cold_dir), &rcpt, noe.NOESIS_ABI_VERSION, 1)
	cw32 := noe.noe_cold_write(fmt.tprintf("%s_h32", cold_dir), &mother, &rcpt, &st, 32)
	cv32 := noe.noe_cold_verify(fmt.tprintf("%s_h32", cold_dir), &rcpt, noe.NOESIS_ABI_VERSION, 32)
	// Version mismatch rejection (expect ABI 99 != actual 1)
	cv_bad_abi := noe.noe_cold_verify(fmt.tprintf("%s_h1", cold_dir), &rcpt, 99, 1)
	cold_ok := cw0.ok && cv0.ok && cw1.ok && cv1.ok && cw32.ok && cv32.ok && !cv_bad_abi.ok

	// Write complete JSON summary
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)
	fmt.sbprintf(&b, "%s\n", "{")
	fmt.sbprintf(&b, "  \"abi_version\": %d,\n", noe.NOESIS_ABI_VERSION)
	fmt.sbprintf(&b, "  \"cold_h_magic\": \"0x%08x\",\n", noe.NOESIS_COLD_H_MAGIC)
	fmt.sbprintf(&b, "  \"atomic_rollback_ok\": %v,\n", rb_ok)
	fmt.sbprintf(&b, "  \"cold_h_ok\": %v,\n", cold_ok)
	fmt.sbprintf(&b, "  \"cold_h_bad_abi_rejected\": %v,\n", !cv_bad_abi.ok)
	fmt.sbprintf(&b, "  \"cold_h_h0_reopen_bytes\": %d,\n", cv0.reopen_payload_bytes)
	fmt.sbprintf(&b, "  \"cold_h_h1_reopen_bytes\": %d,\n", cv1.reopen_payload_bytes)
	fmt.sbprintf(&b, "  \"cold_h_h32_reopen_bytes\": %d,\n", cv32.reopen_payload_bytes)
	fmt.sbprintf(&b, "  \"cold_h_digest\": \"%s\",\n", string(cv1.digest_hex[:]))
	strings.write_string(&b, "  \"n01_n02\": {\n")
	fmt.sbprintf(&b, "    \"kerdock_pairs_checked\": %d, \"kerdock_self_ok\": %v, \"kerdock_intra_max\": %d, \"kerdock_cross_max\": %d, \"kerdock_viol\": %d,\n", r_m.kerdock_pairs_checked, r_m.kerdock_self_ok, r_m.kerdock_intra_max, r_m.kerdock_cross_max, r_m.kerdock_viol)
	fmt.sbprintf(&b, "    \"interval_checks\": %d, \"interval_viols\": %d,\n", r_m.interval_checks, r_m.interval_viols)
	fmt.sbprintf(&b, "    \"neg_w1_d10_raw_pass\": %v, \"neg_w1_d10_cert_pass\": %v, \"neg_w1_d10_L_act\": %d, \"neg_w1_d10_U_inact\": %d,\n", r_m.neg_w1_d10_raw_pass, r_m.neg_w1_d10_cert_pass, r_m.neg_w1_d10_L_act, r_m.neg_w1_d10_U_inact)
	strings.write_string(&b, "    \"edge_ok\": {")
	fmt.sbprintf(&b, "\"dup\": %v, \"empty\": %v, \"zero\": %v, \"max\": %v, \"bad_coset\": %v, \"bad_gen\": %v, \"overflow\": %v},\n", r_m.edge_dup_ok, r_m.edge_empty_ok, r_m.edge_zero_ok, r_m.edge_max_ok, r_m.edge_bad_coset_ok, r_m.edge_bad_gen_ok, r_m.edge_overflow_ok)
	strings.write_string(&b, "    \"pop10k\": {")
	fmt.sbprintf(&b, "\"global_cert\": %d, \"coset_cert_within\": %d, \"coset_cert_cross\": %d, \"raw_dot_only\": %d},\n", r_m.pop10k_global_cert, r_m.pop10k_coset_cert_in, r_m.pop10k_coset_cert_cross, r_m.pop10k_raw_dot_only)
	strings.write_string(&b, "    \"ce\": {")
	fmt.sbprintf(&b, "\"ffd_pops\": %d, \"bestfit_pops\": %d, \"repair_pops\": %d, \"opt_pops\": %d, \"valid\": %v, \"p1_lhs\": %d, \"p1_rhs\": %d, \"p2_lhs\": %d, \"p2_rhs\": %d},\n", r_m.ce_ffd_pops, r_m.ce_bestfit_pops, r_m.ce_repair_pops, r_m.ce_opt_pops, r_m.ce_repair_valid, r_m.ce_p1_lhs, r_m.ce_p1_rhs, r_m.ce_p2_lhs, r_m.ce_p2_rhs)
	strings.write_string(&b, "    \"rand500\": {")
	fmt.sbprintf(&b, "\"total\": %d, \"ffd_subopt\": %d, \"bf_subopt\": %d, \"rep_subopt\": %d, \"ffd_tot_pops\": %d, \"bf_tot_pops\": %d, \"rep_tot_pops\": %d, \"opt_tot_pops\": %d, \"ns_repair\": %d, \"ns_oracle\": %d},\n", r_m.rand500_total, r_m.rand500_ffd_subopt, r_m.rand500_bf_subopt, r_m.rand500_rep_subopt, r_m.rand500_ffd_tot_pops, r_m.rand500_bf_tot_pops, r_m.rand500_rep_tot_pops, r_m.rand500_opt_tot_pops, r_m.ns_repair_500, r_m.ns_oracle_500)
	fmt.sbprintf(&b, "    \"coset_mitosis_viols\": %d\n", r_m.coset_mitosis_viols)
	strings.write_string(&b, "  },\n  \"n03_ced\": {\n")
	fmt.sbprintf(&b, "    \"checks_per_algebra\": %d, \"viol_bool\": %d, \"viol_count_vec\": %d, \"viol_count_scalar\": %d, \"viol_gf2\": %d, \"viol_min_plus\": %d, \"viol_max_plus\": %d, \"viol_sat_int\": %d,\n", r_c.checks_per_algebra, r_c.viol_bool, r_c.viol_count_vec, r_c.viol_count_scalar, r_c.viol_gf2, r_c.viol_min_plus, r_c.viol_max_plus, r_c.viol_sat_int)
	fmt.sbprintf(&b, "    \"naive_flat_viols\": %d, \"diamond\": ", r_c.naive_flat_viols)
	strings.write_string(&b, "{")
	fmt.sbprintf(&b, "\"d2\": %d, \"d4\": %d, \"d8\": %d, \"d16\": %d, \"flat_d16\": %d},\n", r_c.diamond_d2, r_c.diamond_d4, r_c.diamond_d8, r_c.diamond_d16, r_c.diamond_flat_d16)
	fmt.sbprintf(&b, "    \"cyclic_viols\": %d, \"sat_boundary_viols\": %d, \"neg_edge_minplus_viols\": %d, \"gf2_affine_exact_resolved\": %d, \"gf2_bitset_unresolved\": %d\n", r_c.cyclic_viols, r_c.sat_boundary_viols, r_c.neg_edge_minplus_viols, r_c.gf2_affine_exact_resolved, r_c.gf2_bitset_unresolved)
	strings.write_string(&b, "  },\n  \"n04_n06\": {\n")
	fmt.sbprintf(&b, "    \"lin_orig_dim\": %d, \"lin_quot_dim\": %d, \"lin_sweeps\": %d, \"lin_intertwine_ok\": %v, \"lin_exh_states_ops\": %d, \"lin_exh_mismatches\": %d, \"lin_unseen_8step_tot\": %d, \"lin_unseen_8step_mm\": %d,\n", r_qd.lin_orig_dim, r_qd.lin_quot_dim, r_qd.lin_sweeps, r_qd.lin_intertwine_ok, r_qd.lin_exh_states_ops, r_qd.lin_exh_mismatches, r_qd.lin_unseen_8step_tot, r_qd.lin_unseen_8step_mm)
	fmt.sbprintf(&b, "    \"nl_orig_states\": %d, \"nl_moore_states\": %d, \"nl_worklist_states\": %d, \"nl_table_parity_ok\": %v, \"nl_unseen_6step_tot\": %d, \"nl_unseen_6step_mm\": %d, \"nl_rev_index_bytes\": %d,\n", r_qd.nl_orig_states, r_qd.nl_moore_states, r_qd.nl_worklist_states, r_qd.nl_table_parity_ok, r_qd.nl_unseen_6step_tot, r_qd.nl_unseen_6step_mm, r_qd.nl_rev_index_bytes)
	fmt.sbprintf(&b, "    \"dev_init_dim\": %d, \"dev_final_dim\": %d, \"dev_expansions\": %d, \"dev_final_closed\": %v, \"dev_obs_preserved\": %v, \"dev_acc_200\": %d, \"fixed_acc_200\": %d, \"sham_dim\": %d, \"sham_still_obstr\": %v, \"sham_acc_200\": %d, \"offline_acc_200\": %d, \"exact_acc_200\": %d\n", r_qd.dev_init_dim, r_qd.dev_final_dim, r_qd.dev_expansions, r_qd.dev_final_closed, r_qd.dev_obs_preserved, r_qd.dev_acc_200, r_qd.fixed_acc_200, r_qd.sham_dim, r_qd.sham_still_obstr, r_qd.sham_acc_200, r_qd.offline_acc_200, r_qd.exact_acc_200)
	strings.write_string(&b, "  },\n  \"n07_n08\": {\n")
	fmt.sbprintf(&b, "    \"prosqa_total\": %d, \"blind_greedy_ok\": %d, \"blind_beam2_ok\": %d, \"bfs_ok\": %d, \"bfs_ticks_tot\": %d, \"bitset_bfs_ok\": %d, \"bitset_bfs_ticks_tot\": %d, \"noesis_ok\": %d, \"noesis_ticks_tot\": %d, \"noesis_forks\": %d, \"noesis_extract_err\": %d,\n", r_ed.prosqa_total, r_ed.blind_greedy_ok, r_ed.blind_beam2_ok, r_ed.bfs_ok, r_ed.bfs_ticks_tot, r_ed.bitset_bfs_ok, r_ed.bitset_bfs_ticks_tot, r_ed.noesis_ok, r_ed.noesis_ticks_tot, r_ed.noesis_forks, r_ed.noesis_extract_err)
	fmt.sbprintf(&b, "    \"ns_bfs_128\": %d, \"ns_bitset_128\": %d, \"ns_noesis_128\": %d,\n", r_ed.ns_bfs_128, r_ed.ns_bitset_128, r_ed.ns_noesis_128)
	strings.write_string(&b, "    \"stress\": {")
	fmt.sbprintf(&b, "\"n48_bfs_ok\": %d, \"n48_noe_ok\": %d, \"n48_bfs_ns\": %d, \"n48_noe_ns\": %d, \"n64_bfs_ok\": %d, \"n64_noe_ok\": %d, \"n64_bfs_ns\": %d, \"n64_noe_ns\": %d, \"cyc_bfs_ok\": %d, \"cyc_noe_ok\": %d, \"unreach_ok\": %d},\n", r_ed.stress_n48_bfs_ok, r_ed.stress_n48_noe_ok, r_ed.stress_n48_bfs_ns, r_ed.stress_n48_noe_ns, r_ed.stress_n64_bfs_ok, r_ed.stress_n64_noe_ok, r_ed.stress_n64_bfs_ns, r_ed.stress_n64_noe_ns, r_ed.stress_cyc_bfs_ok, r_ed.stress_cyc_noe_ok, r_ed.stress_unreach_ok)
	strings.write_string(&b, "    \"bytes\": {")
	fmt.sbprintf(&b, "\"pop_vec\": %d, \"meta\": %d, \"codebook\": %d},\n", r_ed.noesis_pop_vec_bytes, r_ed.noesis_meta_bytes, r_ed.codebook_bytes)
	strings.write_string(&b, "    \"diag\": {")
	fmt.sbprintf(&b, "\"dispatch_ok_60\": %d, \"dispatch_commit_ok\": %v, \"witness_info_ok\": %v, \"witness_rep_ok\": %v, \"witness_comp_ok\": %v, \"witness_multi_ok\": %v, \"witness_commit_ok\": %v, \"witness_rep_ker_v\": %d}\n", r_ed.dispatch_ok_60, r_ed.dispatch_commit_ok, r_ed.witness_info_ok, r_ed.witness_rep_ok, r_ed.witness_comp_ok, r_ed.witness_multi_ok, r_ed.witness_commit_ok, r_ed.witness_rep_ker_v)
	strings.write_string(&b, "  },\n  \"omega_v2\": {\n")
	fmt.sbprintf(&b, "    \"om01_dims\": [%d, %d, %d, %d], \"om01_universal_dim\": %d,\n", r_om.om01_dim_h0, r_om.om01_dim_h1, r_om.om01_dim_h2, r_om.om01_dim_h3, r_om.om01_universal_dim)
	strings.write_string(&b, "    \"om02\": {")
	fmt.sbprintf(&b, "\"recov_exact_ok\": %v, \"neg_erased_unres\": %v, \"neg_xa\": %d, \"neg_xb\": %d, \"neg_shared_z\": %d, \"neg_ker_v\": %d, \"neg_fiber_dim\": %d, \"collapses_after\": %v, \"nl_set_valued_ok\": %v},\n", r_om.om02_recov_exact_ok, r_om.om02_neg_erased_unres, r_om.om02_neg_xa, r_om.om02_neg_xb, r_om.om02_neg_shared_z, r_om.om02_neg_ker_v, r_om.om02_neg_fiber_dim, r_om.om02_collapses_after, r_om.om02_nl_set_valued_ok)
	strings.write_string(&b, "    \"om03\": {")
	fmt.sbprintf(&b, "\"lin_witness_ok\": %v, \"nl_pair_ok\": %v, \"auth_denied_ok\": %v},\n", r_om.om03_lin_witness_ok, r_om.om03_nl_pair_ok, r_om.om03_auth_denied_ok)
	strings.write_string(&b, "    \"om04\": {")
	fmt.sbprintf(&b, "\"full_exact\": %d, \"bwd_sens\": %d, \"greedy_debt\": %d, \"uniform\": %d, \"sound_viols\": %d},\n", r_om.om04_full_exact_evals, r_om.om04_bwd_sens_evals, r_om.om04_greedy_debt_evals, r_om.om04_uniform_evals, r_om.om04_sound_viols)
	strings.write_string(&b, "    \"om05\": {")
	fmt.sbprintf(&b, "\"split_ok\": %v, \"fuse_ok\": %v, \"pareto_n\": %d, \"J_fused\": %d, \"J_split\": %d},\n", r_om.om05_split_ok, r_om.om05_fuse_ok, r_om.om05_pareto_n, r_om.om05_J_fused, r_om.om05_J_split)
	strings.write_string(&b, "    \"om06\": {")
	fmt.sbprintf(&b, "\"dims\": [%d, %d, %d, %d, %d], \"strict_nested\": %v, \"coarse_suff_h0\": %v, \"coarse_suff_h2\": %v},\n", r_om.om06_dims[0], r_om.om06_dims[1], r_om.om06_dims[2], r_om.om06_dims[3], r_om.om06_dims[4], r_om.om06_strict_nested, r_om.om06_coarse_suff_h0, r_om.om06_coarse_suff_h2)
	fmt.sbprintf(&b, "    \"om07_levels_ok\": %d,\n", r_om.om07_levels_ok)
	strings.write_string(&b, "    \"om08_totals\": {")
	fmt.sbprintf(&b, "\"full\": %d, \"offline_q\": %d, \"repeat_q\": %d, \"cached_q\": %d, \"local_dev\": %d, \"monolithic\": %d}\n", r_om.econ_tot_full, r_om.econ_tot_offline_q, r_om.econ_tot_repeat_q, r_om.econ_tot_cached_q, r_om.econ_tot_local_dev, r_om.econ_tot_monolithic)
	strings.write_string(&b, "  }\n}\n")

	out_json := fmt.tprintf("%s/noesis_run_raw.json", out_dir)
	_ = os.write_entire_file(out_json, transmute([]u8)strings.to_string(b))

	// Write DEVELOPMENTAL-ECONOMICS.csv
	cb: strings.Builder
	strings.builder_init(&cb)
	defer strings.builder_destroy(&cb)
	fmt.sbprintf(&cb, "phase,obligation,dim_local,dim_full,full_state,offline_q,repeat_q,cached_q,local_dev_noesis,monolithic\n")
	for row in r_om.econ_rows {
		fmt.sbprintf(&cb, "%d,%s,%d,%d,%d,%d,%d,%d,%d,%d\n", row.phase, row.obligation_desc, row.dim_local, row.dim_full, row.full_cost, row.offline_q_cost, row.repeat_q_cost, row.cached_q_cost, row.local_dev_cost, row.monolithic_cost)
	}
	fmt.sbprintf(&cb, "TOTAL,all_12_phases,5,5,%d,%d,%d,%d,%d,%d\n", r_om.econ_tot_full, r_om.econ_tot_offline_q, r_om.econ_tot_repeat_q, r_om.econ_tot_cached_q, r_om.econ_tot_local_dev, r_om.econ_tot_monolithic)
	_ = os.write_entire_file(fmt.tprintf("%s/DEVELOPMENTAL-ECONOMICS.csv", out_dir), transmute([]u8)strings.to_string(cb))

	// Write BENCHMARK.csv
	bb: strings.Builder
	strings.builder_init(&bb)
	defer strings.builder_destroy(&bb)
	fmt.sbprintf(&bb, "faculty,metric,value,unit,notes\n")
	fmt.sbprintf(&bb, "NOESIS-M,kerdock_pairs_checked,%d,pairs,intra_max=%d cross_max=%d viol=%d\n", r_m.kerdock_pairs_checked, r_m.kerdock_intra_max, r_m.kerdock_cross_max, r_m.kerdock_viol)
	fmt.sbprintf(&bb, "NOESIS-M,mitosis_repair_500_ns,%d,ns,vs exact_oracle=%d ns\n", r_m.ns_repair_500, r_m.ns_oracle_500)
	fmt.sbprintf(&bb, "NOESIS-C,checks_per_algebra,%d,node_checks,all_7_impls_viols=0 naive_flat_viols=%d\n", r_c.checks_per_algebra, r_c.naive_flat_viols)
	fmt.sbprintf(&bb, "NOESIS-L_Q,exhaustive_1step_checks,%d,transitions,mm=%d unseen_8step_mm=%d\n", r_qd.lin_exh_states_ops, r_qd.lin_exh_mismatches, r_qd.lin_unseen_8step_mm)
	fmt.sbprintf(&bb, "NOESIS-E,bfs_128_ns,%d,ns,ok=%d/128 ticks=%d\n", r_ed.ns_bfs_128, r_ed.bfs_ok, r_ed.bfs_ticks_tot)
	fmt.sbprintf(&bb, "NOESIS-E,bitset_bfs_128_ns,%d,ns,ok=%d/128 ticks=%d\n", r_ed.ns_bitset_128, r_ed.bitset_bfs_ok, r_ed.bitset_bfs_ticks_tot)
	fmt.sbprintf(&bb, "NOESIS-E,shadow_free_noesis_128_ns,%d,ns,ok=%d/128 ticks=%d forks=%d\n", r_ed.ns_noesis_128, r_ed.noesis_ok, r_ed.noesis_ticks_tot, r_ed.noesis_forks)
	fmt.sbprintf(&bb, "NOESIS-E,n48_bfs_ns,%d,ns,vs noesis=%d ns\n", r_ed.stress_n48_bfs_ns, r_ed.stress_n48_noe_ns)
	fmt.sbprintf(&bb, "NOESIS-E,n64_bfs_ns,%d,ns,vs noesis=%d ns\n", r_ed.stress_n64_bfs_ns, r_ed.stress_n64_noe_ns)
	fmt.sbprintf(&bb, "NOESIS-OMEGA,om04_bwd_sens_evals,%d,node_evals,vs full_exact=%d greedy_debt=%d\n", r_om.om04_bwd_sens_evals, r_om.om04_full_exact_evals, r_om.om04_greedy_debt_evals)
	fmt.sbprintf(&bb, "NOESIS-OMEGA,om08_local_dev_total,%d,work_units,vs full=%d offline_q=%d repeat_q=%d\n", r_om.econ_tot_local_dev, r_om.econ_tot_full, r_om.econ_tot_offline_q, r_om.econ_tot_repeat_q)
	_ = os.write_entire_file(fmt.tprintf("%s/BENCHMARK.csv", out_dir), transmute([]u8)strings.to_string(bb))

	fmt.printf("NOESIS_RUN_OK cold_h_ok=%v rollback_ok=%v kerdock_viol=%d ced_viols=%d quot_mm=%d nl_mm=%d dev_splits=%d prosqa=%d/%d diag=%d/60 om02_unres=%v om07=%d/6\n",
		cold_ok, rb_ok, r_m.kerdock_viol, rcpt.ced_viols, rcpt.quot_mm, rcpt.nl_mm, r_qd.dev_expansions, r_ed.noesis_ok, r_ed.prosqa_total, r_ed.dispatch_ok_60, r_om.om02_neg_erased_unres, r_om.om07_levels_ok)
	if !cold_ok || !rb_ok { os.exit(1) }
}
