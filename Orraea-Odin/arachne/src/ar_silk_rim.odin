package arachne

// ── Deliverable C · Three-Lock Phys_Silk (AS-C3) & Rim-Clipped Holonomy (AS-C1)

Phys_Silk_Verdict :: enum u8 {
	Admit_Expendable        = 0,
	Admit_Sustainable       = 1,
	Refuse_Unstable_Anchor  = 2,
	Refuse_Stealth_Leak     = 3,
	Refuse_No_Anchors       = 4,
	Refuse_Strands_Last_Piton = 5,
	Refuse_Horizon          = 6,
}

Holonomy_Verdict :: enum u8 {
	Holonomy_Trivial        = 0,
	Holonomy_Nontrivial     = 1,
	Chart_Clipped_Unresolved = 2,
}

admit_phys_silk :: proc "contextless" (
	r_t:            u32,
	t_dep:          u32,
	t_out:          u32,
	t_ret_teth:     u32,
	t_rec:          u32,
	m_safe:         u32,
	anchors_rem:    u32,
	auth_proven:    bool,
	anchor_horizon: u32,
	stealth_ok:     bool,
	portal:         ^Rim_Portal_16,
) -> Phys_Silk_Verdict {
	need_surv := t_dep + t_out + t_ret_teth + m_safe
	need_sust := need_surv + t_rec
	// Lock 1: Load-Bearing Anchor Stability
	if !auth_proven || anchor_horizon < need_surv do return .Refuse_Unstable_Anchor
	// Lock 2: Secret-Blind Stealth Gate
	if !stealth_ok do return .Refuse_Stealth_Leak
	// Lock 3: Sustainable vs Expendable Piton Horizon + Mandatory Rim Pinning!
	if anchors_rem == 0 do return .Refuse_No_Anchors
	if anchors_rem == 1 {
		if need_sust <= r_t {
			if portal != nil do portal.obligation_pins += 1
			return .Admit_Sustainable
		}
		return .Refuse_Strands_Last_Piton
	}
	if need_surv <= r_t {
		if portal != nil do portal.obligation_pins += 1
		return .Admit_Expendable
	}
	return .Refuse_Horizon
}

eval_loop_holonomy :: #force_inline proc "contextless" (
	witness_clipped: bool,
	lossless_unfold: bool,
	h_gamma_is_id:   bool,
) -> Holonomy_Verdict {
	if witness_clipped && !lossless_unfold do return .Chart_Clipped_Unresolved
	return .Holonomy_Trivial if h_gamma_is_id else .Holonomy_Nontrivial
}

Silk_Rim_Report :: struct {
	rt5_1piton_refused:       bool,
	rt5_2piton_expendable:    bool,
	rt6_1piton_sustainable:   bool,
	unstable_anchor_refused:  bool,
	loud_stealth_refused:     bool,
	obligation_pins_recorded: u32, // 2!
	asc1_clipped_unresolved:  bool,
	asc1_unfolded_nontrivial: bool,
	asc1_inchart_trivial:     bool,
}

run_ar1_g4_g5_silk_rim :: proc() -> (rep: Silk_Rim_Report) {
	portal := Rim_Portal_16{local_slot = 3, flags = 1, min_retreat_out = 4, cold_tile_digest = 0xAA55_1122}
	rep.rt5_1piton_refused      = (admit_phys_silk(5, 1, 2, 1, 1, 1, 1, true, 10, true, &portal) == .Refuse_Strands_Last_Piton)
	rep.rt5_2piton_expendable   = (admit_phys_silk(5, 1, 2, 1, 1, 1, 2, true, 10, true, &portal) == .Admit_Expendable)
	rep.rt6_1piton_sustainable  = (admit_phys_silk(6, 1, 2, 1, 1, 1, 1, true, 10, true, &portal) == .Admit_Sustainable)
	rep.unstable_anchor_refused = (admit_phys_silk(6, 1, 2, 1, 1, 1, 2, false, 3, true, &portal) == .Refuse_Unstable_Anchor)
	rep.loud_stealth_refused    = (admit_phys_silk(6, 1, 2, 1, 1, 1, 2, true, 10, false, &portal) == .Refuse_Stealth_Leak)
	rep.obligation_pins_recorded = portal.obligation_pins

	rep.asc1_clipped_unresolved  = (eval_loop_holonomy(true, false, false) == .Chart_Clipped_Unresolved)
	rep.asc1_unfolded_nontrivial = (eval_loop_holonomy(true, true, false) == .Holonomy_Nontrivial)
	rep.asc1_inchart_trivial     = (eval_loop_holonomy(false, false, true) == .Holonomy_Trivial)
	return rep
}
