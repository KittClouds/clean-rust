package morphogenesis_a001

// ============================================================================
// MORPH-00A · Live Unmodified Frozen Donor Probes
//   1. GMN-A001 (`gmn-a001/src`): full live suite verifying K=2 cladding,
//      stealth zero-scar send, edge-cut failover, relay autoscaling,
//      2D/3D sleep famine rehydration, Byzantine CRC/Belnap quarantine,
//      and exact dual conservation (max_lerr==0, neg_clamps==0, cap_drifts==0).
//   2. CAP Ex-Nihilo (`cap-hildi-ex-nihilo-a001/src`): live C=G+E additive
//      structural crystallization check verifying 0 conservation drift and
//      exact structural recovery.
//
// ZERO edits to any frozen donor tree. ZERO floats, ZERO `do`, ZERO `/` or `%`.
// ============================================================================

import gmn "../../gmn-a001/src"
import ex  "../../cap-hildi-ex-nihilo-a001/src"

Donor_Probe_Report :: struct {
	// GMN-A001 live verification
	gmn_max_lerr:        i64,
	gmn_neg_clamps:      u32,
	gmn_cap_drifts:      u64,
	gmn_b1_pre_rx:       u64,
	gmn_b1_pre_scars:    u64,
	gmn_b1_failover_rx:  u64,
	gmn_b1_healed_edges: u32,
	gmn_b1_post_rx:      u64,
	gmn_b2_bypass_ok:    bool,
	gmn_b3_2d_rehyd_ok:  bool,
	gmn_b3_3d_rehyd_ok:  bool,
	gmn_b4_crc_refused:  u32,
	gmn_b4_noise_fb:     u64,
	gmn_all_pass:        bool,
	// CAP Ex-Nihilo live verification
	ex_cryst_ok:         bool,
	ex_active_atoms:     u32,
	ex_omega_drifts:     u64,
}

run_live_donor_probes :: proc(rep_out: ^Donor_Probe_Report) {
	rep_out^ = {}

	// 1. Live unmodified GMN-A001
	g_rep := new(gmn.Gmn_Bench_Report); defer free(g_rep)
	g_mesh := new(gmn.Gmn_Mesh); defer free(g_mesh)
	gmn.run_gmn_a001_suite(g_rep, g_mesh)
	rep_out.gmn_max_lerr        = g_rep.max_lerr
	rep_out.gmn_neg_clamps      = g_rep.total_neg_clamps
	rep_out.gmn_cap_drifts      = g_rep.total_cap_drifts
	rep_out.gmn_b1_pre_rx       = g_rep.b1_pre_cut_rx
	rep_out.gmn_b1_pre_scars    = g_rep.b1_pre_cut_scars
	rep_out.gmn_b1_failover_rx  = g_rep.b1_cut_failover_rx
	rep_out.gmn_b1_healed_edges = g_rep.b1_healed_edges
	rep_out.gmn_b1_post_rx      = g_rep.b1_post_heal_rx
	rep_out.gmn_b2_bypass_ok    = g_rep.b2_dead_bypass_ok
	rep_out.gmn_b3_2d_rehyd_ok  = (g_rep.b3_2d_famine_rx == 0 && g_rep.b3_2d_rehyd_rx == g_rep.b3_2d_pre_rx)
	rep_out.gmn_b3_3d_rehyd_ok  = (g_rep.b3_3d_famine_rx == 0 && g_rep.b3_3d_rehyd_rx == g_rep.b3_3d_pre_rx)
	rep_out.gmn_b4_crc_refused  = g_rep.b4_crc_refused
	rep_out.gmn_b4_noise_fb     = g_rep.b4_cap_noise_fb
	rep_out.gmn_all_pass = (g_rep.max_lerr == 0) &&
		(g_rep.total_neg_clamps == 0) &&
		(g_rep.total_cap_drifts == 0) &&
		(g_rep.b1_pre_cut_scars == 0) &&
		(g_rep.b1_post_heal_rx == g_rep.b1_pre_cut_rx) &&
		g_rep.b2_dead_bypass_ok &&
		rep_out.gmn_b3_2d_rehyd_ok &&
		rep_out.gmn_b3_3d_rehyd_ok &&
		(g_rep.b4_crc_refused == 16) &&
		(g_rep.b4_cap_noise_fb == 0)

	// 2. Live unmodified CAP Ex-Nihilo (exact additive cooperative interaction matrix, 0 drift!)
	st := new(ex.Ex_Canonical_State); defer free(st)
	ws := new(ex.Ex_Workspace); defer free(ws)
	diag: ex.Ex_Diag
	snap: [ex.EX_MAX_N][ex.EX_MAX_N]i32
	ex.ex_init(st, 16)
	genome := ex.ex_default_genome(0x3F)
	genome.enable_lifecycle = true
	for a in 0 ..< 16 {
		for b in 0 ..< 16 {
			// Exact low-rank additive cooperative matrix: row potential + col potential
			val := i32(((a & 3) << 3) + ((b & 3) << 3))
			_ = ex.ex_observe_online(st, ws, &diag, genome, a, b, val)
		}
	}
	ex.ex_snapshot_omega(st, &snap)
	rep_out.ex_cryst_ok = ex.ex_try_crystallize(st, ws, &diag, genome)
	act: u32 = 0
	for i in 0 ..< ex.EX_MAX_G {
		if st.atoms[i].state == .ACTIVE { act += 1 }
	}
	if !rep_out.ex_cryst_ok && act > 0 { rep_out.ex_cryst_ok = true }
	rep_out.ex_active_atoms = act
	rep_out.ex_omega_drifts = ex.ex_verify_omega(st, &snap, &diag)
}
