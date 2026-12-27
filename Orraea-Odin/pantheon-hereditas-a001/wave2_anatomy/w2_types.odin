package wave2_anatomy

// ============================================================================
// Wave II (H03 · SYNAPTOGENESIS + H04 · HOMEOSTASIS)
// Living GOO Maintenance & Adaptive Connectivity on real `tw3` + `gmn`.
// Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

import sh  "../shared"

H4_Maint_Policy :: enum u8 {
	P0_FROZEN_V3_RELAX            = 0,
	P1_TRAFFIC_ONLY               = 1,
	P2_BLIND_DECAY_NO_SHELTER     = 2,
	P3_USEFUL_REINFORCED_HOMEO    = 3,
}

H4_W5_Policy_Score :: struct {
	policy:              H4_Maint_Policy,
	quiet_k_final:       u32,
	quiet_delivery_pm:   u32,
	chatty_k_final:      u32,
	chatty_waste_pm:     u32, // higher means runaway reinforcement on useless channel
	maint_energy_spent:  u64,
	max_abs_lerr:        u64,
	quiet_preserved:     bool,
	junk_pruned:         bool,
}

H4_W6_Result :: struct {
	frozen_pore_deliv_64:    u32,
	frozen_pore_stalled:     bool,
	homeo_pore_deliv_64:     u32,
	homeo_noise_blocked_16:  u32,
	homeo_false_loss_alarms: u32,
	injected_loss_cnt:       u32,
	detected_real_loss_cnt:  u32,
	max_abs_lerr:            u64,
	separation_ok:           bool,
}

H4_Report :: struct {
	frozen_w5_evap_pkts: u32, // reproduced from unmodified tw3 GOO_CLAD_LANE
	frozen_w6_pore_pkts: u32, // reproduced from unmodified tw3 GOO_SELECTIVE_PORE
	w5_rows:             [4]H4_W5_Policy_Score,
	w6:                  H4_W6_Result,
	p3_beats_traffic_only: bool,
	p3_beats_blind_decay:  bool,
	gate:                sh.Disposition,
}

H3_Topo_Arm :: enum u8 {
	T0_FIXED_DIAMOND     = 0,
	T1_DENSE_K4          = 1,
	T2_RANDOM_SPARSE     = 2,
	T3_ADAPTIVE_GOO_SYN  = 3,
}

H3_Row :: struct {
	arm:                  H3_Topo_Arm,
	env0_acc_pm:          u32,
	env1_inv_acc_pm:      u32,
	env2_bypass_acc_pm:   u32,
	diamond_jaccard_pm:   u32,
	active_edges:         u32,
	total_energy_cost:    u64,
	max_abs_lerr:         u64,
	ops:                  u64,
}

H3_Report :: struct {
	rows:                  [4]H3_Row,
	discovers_diamond:     bool,
	beats_fixed_on_shift:  bool,
	lower_energy_than_k4:  bool,
	gate:                  sh.Disposition,
}

W2_Report :: struct {
	h3:        H3_Report,
	h4:        H4_Report,
	total_ops: u64,
	origin:    u64,
}
