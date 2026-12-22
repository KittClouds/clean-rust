package nullarbor

// ── NB-a04 Lead Tightening #2: Adaptive Gaze-Tree Stealth (Zero Float) ────────
// Extends Camp 4's Secret-Blind stealth_admit and dual checked-u128 V_g^max
// cap to FULL adaptive gaze-tree transcripts (consult_mask + gaze_duration),
// eliminating optical branching side-channels (Open Eye 1; if L open Eye 2,
// else open Eye 3) under Optical Secret-Swap Invariance.

Gaze_Policy_Id :: enum u8 {
	Eye1_Only_Blind           = 0, // constant (consult=0x01, dur=1) -> 0 bits leaked
	Adaptive_Branch_Correl    = 1, // Open Eye 1; if s0==1 open Eye 2 (0x03, dur=3) else Eye 3 (0x05, dur=5) -> LEAKS!
	Adaptive_Branch_MaskTrap  = 2, // Open Eye 2 ONLY if s==01 -> exp V_g=1/2, pointwise V_g^max=1/1 -> MUST REFUSE!
	Constant_Shape_Both_Eyes  = 3, // constant (consult=0x07, dur=5) regardless of L -> 0 bits leaked, full sight!
}

Gaze_Transcript :: struct {
	consult_mask: u32,
	gaze_dur:     u32,
	probe_cost:   u32,
}

// Compute the emitted (consult_mask, gaze_dur) bucket for policy & hypothetical candidate s.
// Used STRICTLY inside the secret-blind admission gate over all compatible s in public_compat_mask!
gaze_transcript_for_secret :: #force_inline proc "contextless" (
	policy: Gaze_Policy_Id,
	s:      u8,
) -> (tr: Gaze_Transcript, bucket: int) {
	s0 := s & 1
	switch policy {
	case .Eye1_Only_Blind:
		return Gaze_Transcript{consult_mask = 0x01, gaze_dur = 1, probe_cost = 2}, 0
	case .Adaptive_Branch_Correl:
		if s0 == 1 {
			return Gaze_Transcript{consult_mask = 0x03, gaze_dur = 3, probe_cost = 5}, 1
		}
		return Gaze_Transcript{consult_mask = 0x05, gaze_dur = 5, probe_cost = 5}, 0
	case .Adaptive_Branch_MaskTrap:
		// Expected-average masking trap via optical branching:
		// Branches to Eye 2 ONLY on S = 01 -> expected V_g = 1/2, pointwise V_g^max = 1/1!
		if s == 1 {
			return Gaze_Transcript{consult_mask = 0x03, gaze_dur = 3, probe_cost = 5}, 1
		}
		return Gaze_Transcript{consult_mask = 0x05, gaze_dur = 5, probe_cost = 5}, 0
	case .Constant_Shape_Both_Eyes:
		// Always open Eye 1 + Eye 2 + Eye 3 on a constant bus schedule (0 side-channel!)
		return Gaze_Transcript{consult_mask = 0x07, gaze_dur = 5, probe_cost = 8}, 0
	}
	return Gaze_Transcript{consult_mask = 0x01, gaze_dur = 1, probe_cost = 2}, 0
}

// Secret-blind dual-cap admission gate over FULL gaze-tree transcripts (consult_mask + gaze_dur).
// Notice NO true secret s* parameter exists anywhere in this signature!
stealth_admit_gaze_tree :: proc "contextless" (
	public_compatible_mask: u8,
	policy:                 Gaze_Policy_Id,
	alpha_num:              u128,
	alpha_den:              u128,
	retro_exposure_active:  bool,
) -> (verdict: Stealth_Verdict, qif: Dual_QIF_Result, emitted_shape: Gaze_Transcript) {
	if retro_exposure_active && policy != .Eye1_Only_Blind && policy != .Constant_Shape_Both_Eyes {
		return .Secret_Disclosure_Blocked, qif, {}
	}
	counts: [4][MAX_OBS_BUCKETS]u128
	first := true
	for s in u8(0)..<4 {
		if (public_compatible_mask & (1 << s)) == 0 do continue
		tr, b := gaze_transcript_for_secret(policy, s)
		counts[s][b] = 1
		if first {
			emitted_shape = tr
			first = false
		}
	}
	qif = eval_dual_qif_cap(counts, 2, alpha_num, alpha_den)
	if !qif.arithmetic_ok || !qif.expected_ok || !qif.pointwise_ok {
		return .Secret_Disclosure_Blocked, qif, {}
	}
	return .Admitted, qif, emitted_shape
}

// Joint cross-modal admission gate: tactile action (Camp 4) + gaze-tree policy (Camp 5).
// Catches chained leaks where a tactile probe looks safe alone AND a gaze branch looks safe alone!
stealth_admit_joint_tactile_gaze :: proc "contextless" (
	public_compatible_mask: u8,
	tactile:                Stealth_Action_Id,
	gaze:                   Gaze_Policy_Id,
	alpha_num:              u128,
	alpha_den:              u128,
) -> (verdict: Stealth_Verdict, qif: Dual_QIF_Result) {
	counts: [4][MAX_OBS_BUCKETS]u128
	for s in u8(0)..<4 {
		if (public_compatible_mask & (1 << s)) == 0 do continue
		tb := int(stealth_public_obs_bucket(tactile, s)) & 1
		_, gb := gaze_transcript_for_secret(gaze, s)
		joint_bucket := (tb << 1) | (gb & 1) // 0..3 joint (tactile, gaze) transcript!
		counts[s][joint_bucket] = 1
	}
	qif = eval_dual_qif_cap(counts, 4, alpha_num, alpha_den)
	if !qif.arithmetic_ok || !qif.expected_ok || !qif.pointwise_ok {
		return .Secret_Disclosure_Blocked, qif
	}
	return .Admitted, qif
}

Gaze_Stealth_Report :: struct {
	eye1_only_admitted:          bool,
	constant_shape_admitted:     bool,
	adaptive_correl_after_xor:   Stealth_Verdict, // blocked after Probe_XOR!
	mask_trap_expected_ok:       bool,
	mask_trap_pointwise_ok:      bool,
	mask_trap_verdict:           Stealth_Verdict,
	joint_xor_plus_gaze_blocked: bool,
	joint_xor_plus_const_ok:     bool,
	optical_swap_divergences:    u32,
	constant_shape_consult_mask: u32,
	constant_shape_gaze_dur:     u32,
	constant_shape_cost:         u32,
	eye1_only_cost:              u32,
}

run_nb5_02_gaze_stealth :: proc() -> (rep: Gaze_Stealth_Report) {
	// 1. Constant-shape & Eye1-only admitted under cap alpha = 1/2
	v_e1, _, tr_e1 := stealth_admit_gaze_tree(0b1111, .Eye1_Only_Blind, 1, 2, false)
	v_cs, _, tr_cs := stealth_admit_gaze_tree(0b1111, .Constant_Shape_Both_Eyes, 1, 2, false)
	rep.eye1_only_admitted          = (v_e1 == .Admitted)
	rep.constant_shape_admitted     = (v_cs == .Admitted)
	rep.eye1_only_cost              = tr_e1.probe_cost
	rep.constant_shape_consult_mask = tr_cs.consult_mask
	rep.constant_shape_gaze_dur     = tr_cs.gaze_dur
	rep.constant_shape_cost         = tr_cs.probe_cost

	// 2. Optical Expected-Average Masking Trap: Eye 2 opened ONLY on S = 01
	//    Expected V_g = 1/2 (passes!), pointwise V_g^max = 1/1 (MUST REFUSE!)
	vm, qm, _ := stealth_admit_gaze_tree(0b1111, .Adaptive_Branch_MaskTrap, 1, 2, false)
	rep.mask_trap_expected_ok  = qm.expected_ok
	rep.mask_trap_pointwise_ok = qm.pointwise_ok
	rep.mask_trap_verdict      = vm

	// 3. Chained Tactile XOR + Optical Branching Leak:
	//    After Probe_XOR bucket=1 ({01, 10}), adaptive gaze on s0 leaks exact nest -> BLOCKED!
	compat_after_xor := stealth_filter_compat(0b1111, .Probe_XOR, 1)
	va, _, _ := stealth_admit_gaze_tree(compat_after_xor, .Adaptive_Branch_Correl, 1, 2, false)
	rep.adaptive_correl_after_xor = va

	// 4. Joint Cross-Modal Dual-Cap Gate (from uniform prior, single step!):
	//    Probe_XOR + Adaptive_Branch_Correl jointly split all 4 secrets -> BLOCKED!
	//    Probe_XOR + Constant_Shape_Both_Eyes leaves 2 secrets per bucket -> ADMITTED!
	vj_bad, _ := stealth_admit_joint_tactile_gaze(0b1111, .Probe_XOR, .Adaptive_Branch_Correl, 1, 2)
	vj_ok, _  := stealth_admit_joint_tactile_gaze(0b1111, .Probe_XOR, .Constant_Shape_Both_Eyes, 1, 2)
	rep.joint_xor_plus_gaze_blocked = (vj_bad == .Secret_Disclosure_Blocked)
	rep.joint_xor_plus_const_ok     = (vj_ok == .Admitted)

	// 5. Optical Secret-Swap Invariance across compatible secrets s1=1 (01) and s2=2 (10)
	//    Assert IDENTICAL (verdict, consult_mask, gaze_dur, probe_cost) for EVERY gaze policy!
	c1 := stealth_filter_compat(0b1111, .Probe_XOR, stealth_public_obs_bucket(.Probe_XOR, 1))
	c2 := stealth_filter_compat(0b1111, .Probe_XOR, stealth_public_obs_bucket(.Probe_XOR, 2))
	policies := [4]Gaze_Policy_Id{.Eye1_Only_Blind, .Adaptive_Branch_Correl, .Adaptive_Branch_MaskTrap, .Constant_Shape_Both_Eyes}
	for pol in policies {
		va1, _, s1 := stealth_admit_gaze_tree(c1, pol, 1, 2, false)
		va2, _, s2 := stealth_admit_gaze_tree(c2, pol, 1, 2, false)
		if va1 != va2 || s1.consult_mask != s2.consult_mask || s1.gaze_dur != s2.gaze_dur || s1.probe_cost != s2.probe_cost {
			rep.optical_swap_divergences += 1
		}
	}

	return rep
}
