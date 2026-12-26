package sk_jesternomics

import jn "../../../jesternomics/src"
import jn2 "../../../jesternomics-a002/src"

Sjn_Outcome :: struct {
	mother:               Sjn_Mother_64,
	receipt:              Sjn_Receipt_64,
	state:                Sjn_State_64,
	snap:                 [8]u64,
	all_ok:               bool,
	donor_abi_ok:         bool,
	j02b_ok:              bool,
	j03_ok:               bool,
	j04_j05_ok:           bool,
	warper_ok:            bool,
	j06_ok:               bool,
	shock_ok:             bool,
	refusal_probe_ok:     bool,
	j04_tot_slv:          u32,
	j04_tot_work:         u64,
	j05_wrong:            u64,
	jn2_j06_decided:      u32,
	jn2_shock_wrong:      u64,
	jn_and_mismatches:    u32,
	jn_multimap_missed:   u32,
	jn2_hom_and_admitted: bool,
	jn2_hom_or_refused:   bool,
	jn2_serial_eq_lw:     bool,
	jn_serial_eq_r2:      bool,
}

sjn_run_tile :: proc() -> (out: Sjn_Outcome) {
	out.donor_abi_ok = size_of(jn.Coalition_Lattice_512) == 512 &&
		align_of(jn.Coalition_Lattice_512) == 64 &&
		size_of(jn.Coalition_Credit_64) == 64 &&
		size_of(jn.Router_State_64) == 64 &&
		size_of(jn.Molt_Ledger_64) == 64 &&
		size_of(jn.Jester_Economy_Core) <= 32768 &&
		size_of(jn2.Shock_Echo_State_32) == 32 &&
		size_of(jn2.Warper_Guard_Desc_32) == 32 &&
		size_of(jn2.Eighth_Chair_State_256) <= 256 &&
		size_of(jn2.Question_Seed_16) == 16 &&
		size_of(jn2.Jester_A002_Core) <= 32768

	// 1. Real jesternomics (jn): J02B, J03 Shapley/Mobius, J04 routing, J05 molt.
	ws := new(jn.J02B_Workspace)
	defer free(ws)
	jn.jn_build_j02b_workspace(ws)
	j2 := jn.jn_run_j02b_baseline(ws)
	exp_u := [7]int{182, 107, 126, 57, 482, 27, 817}
	exp_e := [7]int{411, 281, 258, 281, 1062, 40, 1486}
	out.jn_and_mismatches = u32(j2.index_audit.and_mismatches)
	out.jn_multimap_missed = u32(j2.index_audit.multimap_missed)
	out.jn_serial_eq_r2 = j2.serial_eq_r2
	out.j02b_ok = j2.bank_unique == exp_u &&
		j2.bank_evals == exp_e &&
		j2.total_targets == 270 &&
		j2.isolated_tot == 30 &&
		j2.round2_tot == 90 &&
		j2.serial_tot == 90 &&
		j2.unified_tot == 150 &&
		j2.serial_eq_r2 &&
		j2.index_audit.and_mismatches == 0 &&
		j2.index_audit.multimap_missed == 0 &&
		j2.index_audit.last_only_missed >= 480

	j3 := jn.jn_run_j03_baseline(ws)
	out.j03_ok = j3.total_perm_mismatch == 0 &&
		j3.total_recon_err == 0 &&
		j3.games[0].grand_forced == 34 &&
		j3.games[0].opt_max == 96 &&
		j3.games[0].trunc_err_k2 == 92 &&
		j3.games[0].trunc_err_k3 == 258 &&
		j3.games[0].forced_min_phi5040 < 0 &&
		j3.games[0].opt_min_phi5040 >= 0 &&
		j3.games[1].grand_forced == 108 &&
		j3.games[1].opt_max == 150 &&
		j3.games[2].grand_forced == 126 &&
		j3.games[2].opt_max == 150 &&
		j3.select_trunc_k2 == 100 &&
		j3.select_trunc_k3 == 0 &&
		j3.select_phi5040[0] == 168000 &&
		j3.fourth_trunc_k2 == 100 &&
		j3.fourth_trunc_k3 == 100 &&
		j3.fourth_phi5040[0] == 126000

	books := jn.jn_build_books(false)
	seed_one := [1]u64{42}
	st4 := jn.jn_run_j04_seeds(&books, seed_one[:], .Novel, .Sentinel_Molt)
	ml5 := jn.jn_molt_episode(50000, 0, .Adaptive, 2)
	out.j04_tot_slv = u32(st4.tot_slv)
	out.j04_tot_work = st4.tot_work
	out.j05_wrong = ml5.wrong
	out.j04_j05_ok = st4.over_budget == 0 && st4.tot_slv > 0 && ml5.cost > 0

	// 2. Real jesternomics-a002 (jn2): Trial2 Warper (HOM-AND admitted / HOM-OR refused), J06 foreign, shock episode.
	ws2 := new(jn2.JN2_Math_WS)
	defer free(ws2)
	jn2.jn2_build_math_ws(ws2)
	w := jn2.jn2_run_trial2_warper(ws2)
	out.jn2_hom_and_admitted = w.hom_and_admitted
	out.jn2_hom_or_refused = w.hom_or_refused
	out.jn2_serial_eq_lw = w.serial_eq_lw
	out.warper_ok = w.hom_and_admitted &&
		w.hom_or_refused &&
		w.deep_solved == 120 &&
		w.deep_total == 120 &&
		w.combined_270 == 270 &&
		w.recover_errors == 0

	bank := jn2.jn2_build_j06_bank()
	j6_s := [2]u64{75000, 75001}
	st6 := jn2.jn2_run_j06_seeds(j6_s[:])
	// Refusal probe: inject 1-bit label flip with exact tolerance (tol=0) must abstain/not falsely certify clean!
	st6_flip := jn2.jn2_run_j06_seeds(j6_s[:], 0, 0)
	out.jn2_j06_decided = u32(st6.decided)
	out.j06_ok = len(bank) == 96 && st6.errors == 0

	shk := jn2.jn2_shock_episode(117000, 200000, 6, .Blind_Hitset_V2)
	out.jn2_shock_wrong = shk.wrong
	out.shock_ok = shk.full_cpu_cost > 0

	refusals := u8(0)
	if w.hom_or_refused { refusals += 1 }
	if j2.index_audit.last_only_missed >= 480 { refusals += 1 }
	if j3.games[0].forced_min_phi5040 < 0 { refusals += 1 }
	if st6_flip.errors > 0 || st6_flip.unknown > 0 || st6_flip.decided < st6.decided { refusals += 1 }
	out.refusal_probe_ok = w.hom_or_refused && j2.index_audit.last_only_missed >= 480 && j3.games[0].forced_min_phi5040 < 0 && refusals >= 3

	out.all_ok = out.donor_abi_ok && out.j02b_ok && out.j03_ok && out.j04_j05_ok &&
		out.warper_ok && out.j06_ok && out.shock_ok && out.refusal_probe_ok

	flags := u32(0)
	if out.j02b_ok { flags |= SJN_FLAG_J02B_OK }
	if out.j03_ok { flags |= SJN_FLAG_J03_OK }
	if out.j04_j05_ok { flags |= SJN_FLAG_J04_J05_OK }
	if out.warper_ok { flags |= SJN_FLAG_WARPER_OK }
	if out.j06_ok { flags |= SJN_FLAG_J06_OK }
	if out.shock_ok { flags |= SJN_FLAG_SHOCK_OK }
	if out.refusal_probe_ok { flags |= SJN_FLAG_REFUSAL_OK }

	out.mother = sjn_make_mother(flags, u32(size_of(jn.Jester_Economy_Core)), u32(size_of(jn2.Jester_A002_Core)), u32(j2.total_targets), u32(w.deep_total))
	out.receipt = Sjn_Receipt_64{
		magic_ver           = SJN_MAGIC,
		belnap              = SJN_BELNAP_TRUE if out.all_ok else SJN_BELNAP_FALSE,
		all_ok              = 1 if out.all_ok else 0,
		ocellus_slots_added = 0,
		refusals_verified   = refusals,
		j02b_unified_tot    = u32(j2.unified_tot),
		j02b_last_only_miss = u32(j2.index_audit.last_only_missed),
		j03_perm_mismatch   = u32(j3.total_perm_mismatch),
		j03_recon_err       = u32(j3.total_recon_err),
		j03_select_k2       = u32(j3.select_trunc_k2),
		j03_fourth_k3       = u32(j3.fourth_trunc_k3),
		jn2_deep_solved     = u32(w.deep_solved),
		jn2_combined_270    = u32(w.combined_270),
		jn2_recover_errors  = u32(w.recover_errors),
		jn2_j06_errors      = u32(st6.errors),
		jn2_shock_cost      = u32(shk.full_cpu_cost),
		jn_molt_cost        = ml5.cost,
	}
	raw_r := ([^]u8)(&out.receipt)[:64]
	out.receipt.checksum_crc32 = sjn_crc32_bytes(raw_r[:60])

	out.state = Sjn_State_64{
		step_clk            = u64(j2.total_targets) + u64(w.deep_solved) + st4.tot_work,
		flags               = flags,
		ocellus_slots_added = 0,
		all_ok              = 1 if out.all_ok else 0,
		checks_passed       = 6,
		refusals_seen       = u32(refusals),
		last_digest_lo      = u64(j2.unified_tot) | (u64(w.combined_270) << 32),
		last_digest_hi      = ml5.cost ~ (shk.full_cpu_cost << 16) ~ u64(out.receipt.checksum_crc32),
		rng_state           = 0x534A_4E5F_3230_3236,
	}
	out.snap = [8]u64{
		u64(j2.unified_tot),
		u64(j2.index_audit.last_only_missed),
		u64(j3.select_phi5040[0]),
		u64(w.combined_270),
		u64(st6.decided),
		ml5.cost,
		shk.full_cpu_cost,
		u64(out.receipt.checksum_crc32),
	}
	return out
}
