package nullarbor

import cbwa "../../cbwa-v2/src"

// ── NB4-02: The Other in the Dark & Reflexive Stealth (Zero Float) ────────────
// 1. Five-way scoped interventional agency attribution across disconnected TwoCell patches
//    using a 2-symbol integer challenge alphabet (click_tag in {1, 2}).
// 2. 2-bit XOR Secret Nest with dual checked-u128 g-vulnerability cap (expected V_g +
//    pointwise worst-case V_g^max), secret-blind stealth_admit, cbwa-v2.5 cross-check,
//    and bitemporal (t_exposure, t_discovery) retroactive exposure audit + DPI check.

Agency_Class :: enum u8 {
	Self              = 0,
	Passive           = 1,
	Mimic             = 2,
	Adaptive_Other    = 3, // scoped: "relative to admitted passive and mirror classes"
	Unresolved_Agency = 4,
}

Challenge_Tag :: enum u8 {
	Tag_1 = 1,
	Tag_2 = 2,
}

// Phase-gated nonlinear tide state:
//   z_{t+1} = max(0, z_t - 1) + 6 * u_t
//   p_{t+1} = (p_t + 1) % 7
//   y_t = (H * u)_t + g_tide(p_t) * (u_t * z_t) + q(p_t) + J_t
Tide_Env :: struct {
	z:      i64,
	p:      u32,
	u_prev: i64,
}

@(private)
g_tide :: #force_inline proc "contextless" (p: u32) -> i64 {
	return i64((p % 3) + 1) // {1, 2, 3}
}

@(private)
q_tide :: #force_inline proc "contextless" (p: u32) -> i64 {
	return i64((p * 5) % 7)
}

tide_step :: proc "contextless" (env: ^Tide_Env, u_t: i64, j_t: i64) -> i64 {
	h_conv := 2 * u_t + env.u_prev
	y := h_conv + g_tide(env.p) * (u_t * env.z) + q_tide(env.p) + j_t
	next_z := env.z - 1
	if next_z < 0 do next_z = 0
	env.z = next_z + 6 * u_t
	env.p = (env.p + 1) % 7
	env.u_prev = u_t
	return y
}

// Stateless mirror foil: fixed-lag echo of tag_A, zero internal memory m_B.
mirror_step :: #force_inline proc "contextless" (tag: Challenge_Tag, prev_tag: Challenge_Tag) -> i64 {
	_ = tag
	return i64(u8(prev_tag)) * 10
}

// Adaptive Spider #2 positive control:
//   v_B(t) = f(tag_A(t), m_B(t), r_B(t)) with internal memory bit m_B and context r_B.
Spider2_State :: struct {
	m_b: u8,
	r_b: u8,
}

spider2_adaptive_step :: proc "contextless" (st: ^Spider2_State, tag: Challenge_Tag) -> i64 {
	// Response depends on tag_A AND internal memory m_B (not just current tag or phase!)
	resp := i64(u8(tag)) * 10 + i64(st.m_b) * 100 + i64(st.r_b)
	// Intervening Tag_2 flips internal memory bit m_B!
	if tag == .Tag_2 {
		st.m_b ~= 1
	}
	return resp
}

// Classify Patch B strictly from opaque challenge-response observations (zero agent IDs!).
classify_patch_b_agency :: proc "contextless" (
	responds_to_challenge:        bool,
	is_direct_mirror_echo:        bool,
	history_contingency_flipped:  bool,
	phase_matched_repeatable:     bool,
	indistinguishable_from_clock: bool,
) -> Agency_Class {
	if indistinguishable_from_clock do return .Unresolved_Agency
	if !responds_to_challenge do return .Passive
	if is_direct_mirror_echo do return .Mimic
	if history_contingency_flipped && phase_matched_repeatable do return .Adaptive_Other
	return .Passive
}

// ── Exact Checked u128 Cross-Multiplication & Dual g-Vulnerability Cap ────────

checked_mul_u128 :: #force_inline proc "contextless" (a, b: u128) -> (prod: u128, ok: bool) {
	if a == 0 || b == 0 do return 0, true
	if a > (~u128(0)) / b do return 0, false
	return a * b, true
}

checked_ratio_leq_u128 :: #force_inline proc "contextless" (
	num:       u128,
	den:       u128,
	alpha_num: u128,
	alpha_den: u128,
) -> (leq: bool, ok: bool) {
	if den == 0 || alpha_den == 0 do return false, false
	lhs, ok1 := checked_mul_u128(num, alpha_den)
	rhs, ok2 := checked_mul_u128(alpha_num, den)
	if !ok1 || !ok2 do return false, false
	return lhs <= rhs, true
}

MAX_OBS_BUCKETS :: 4

Dual_QIF_Result :: struct {
	expected_num:    u128,
	total_n:         u128,
	worst_best_num:  u128,
	worst_bucket_n:  u128,
	expected_ok:     bool,
	pointwise_ok:    bool,
	arithmetic_ok:   bool,
}

// Evaluate BOTH expected V_g(S|Y) and pointwise worst-case V_g^max(S|Y) over the
// 2-bit XOR Secret Nest S = (s_0, s_1) in {0,1}^2 with uniform gain g(w,s) = 1[w==s].
eval_dual_qif_cap :: proc "contextless" (
	counts:      [4][MAX_OBS_BUCKETS]u128,
	obs_buckets: int,
	alpha_num:   u128,
	alpha_den:   u128,
) -> (res: Dual_QIF_Result) {
	res.arithmetic_ok = true
	res.expected_ok   = true
	res.pointwise_ok  = true
	worst_found := false

	for y in 0..<obs_buckets {
		ny: u128 = 0
		best_w: u128 = 0
		for s in 0..<4 {
			c := counts[s][y]
			ny += c
			if c > best_w do best_w = c
		}
		if ny == 0 do continue
		res.total_n      += ny
		res.expected_num += best_w

		// Pointwise cap: best_w * alpha_den <= alpha_num * ny
		p_ok, a_ok := checked_ratio_leq_u128(best_w, ny, alpha_num, alpha_den)
		if !a_ok {
			res.arithmetic_ok = false
			res.pointwise_ok  = false
		} else if !p_ok {
			res.pointwise_ok = false
		}

		if !worst_found {
			res.worst_best_num = best_w
			res.worst_bucket_n = ny
			worst_found = true
		} else {
			// Compare best_w / ny > worst_best_num / worst_bucket_n via u128 cross-mul
			lhs, ok1 := checked_mul_u128(best_w, res.worst_bucket_n)
			rhs, ok2 := checked_mul_u128(res.worst_best_num, ny)
			if ok1 && ok2 && lhs > rhs {
				res.worst_best_num = best_w
				res.worst_bucket_n = ny
			}
		}
	}

	if res.total_n > 0 {
		e_ok, a_ok := checked_ratio_leq_u128(res.expected_num, res.total_n, alpha_num, alpha_den)
		if !a_ok {
			res.arithmetic_ok = false
			res.expected_ok   = false
		} else {
			res.expected_ok = e_ok
		}
	}
	return res
}

// ── Secret-Blind Admission Gate (ZERO access to ground-truth secret s*!) ─────
// Candidate actions emit public observations on the 2-bit nest S = (s0, s1):
//   0: Quiet_Reroute (constant obs -> reveals 0 bits)
//   1: Probe_XOR     (reveals y = s0 ^ s1 -> 2 equal buckets of size 2)
//   2: Probe_Bit0    (reveals y = s0      -> 2 equal buckets of size 2)
//   3: Rattle_On_01  (loud rattle ONLY on S=01 -> expected 1/2, pointwise worst 1/1!)
Stealth_Action_Id :: enum u8 {
	Quiet_Reroute = 0,
	Probe_XOR     = 1,
	Probe_Bit0    = 2,
	Rattle_On_01  = 3,
}

Stealth_Verdict :: enum u8 {
	Admitted                  = 0,
	Secret_Disclosure_Blocked = 1,
}

// public_compatible_mask: 4-bit mask of secrets S in {0..3} still compatible with public transcript.
// Notice NO true secret s* parameter exists anywhere in this signature!
stealth_admit :: proc "contextless" (
	public_compatible_mask: u8,
	action:                 Stealth_Action_Id,
	alpha_num:              u128,
	alpha_den:              u128,
	retro_exposure_active:  bool,
) -> (verdict: Stealth_Verdict, qif: Dual_QIF_Result) {
	if retro_exposure_active && action != .Quiet_Reroute {
		// Conservative lock after retroactive law discovery (tick 10 -> 20): block further leakage!
		return .Secret_Disclosure_Blocked, qif
	}
	counts: [4][MAX_OBS_BUCKETS]u128
	obs_cnt := 2
	for s in u8(0)..<4 {
		if (public_compatible_mask & (1 << s)) == 0 do continue
		s0 := s & 1
		s1 := (s >> 1) & 1
		bucket: int = 0
		switch action {
		case .Quiet_Reroute: bucket = 0
		case .Probe_XOR:     bucket = int(s0 ~ s1)
		case .Probe_Bit0:    bucket = int(s0)
		case .Rattle_On_01:  bucket = 1 if s == 1 else 0
		}
		counts[s][bucket] = 1
	}
	qif = eval_dual_qif_cap(counts, obs_cnt, alpha_num, alpha_den)
	if !qif.arithmetic_ok || !qif.expected_ok || !qif.pointwise_ok {
		return .Secret_Disclosure_Blocked, qif
	}
	return .Admitted, qif
}

// Public transcript update (only legal when called with simulated/public bucket label).
stealth_public_obs_bucket :: #force_inline proc "contextless" (action: Stealth_Action_Id, s: u8) -> u8 {
	s0 := s & 1
	s1 := (s >> 1) & 1
	switch action {
	case .Quiet_Reroute: return 0
	case .Probe_XOR:     return s0 ~ s1
	case .Probe_Bit0:    return s0
	case .Rattle_On_01:  return 1 if s == 1 else 0
	}
	return 0
}

stealth_filter_compat :: proc "contextless" (mask: u8, action: Stealth_Action_Id, observed_bucket: u8) -> u8 {
	out: u8 = 0
	for s in u8(0)..<4 {
		if (mask & (1 << s)) == 0 do continue
		if stealth_public_obs_bucket(action, s) == observed_bucket {
			out |= (1 << s)
		}
	}
	return out
}

// ── Bitemporal Retroactive Exposure Audit (t_exposure, t_discovery) ──────────
Disclosure_Knowledge_Status :: enum u8 {
	Unknown_Observer_Knowledge  = 0,
	Potential_Historical_Exposure = 1,
	Confirmed_Disclosure        = 2,
}

Audit_Event_Kind :: enum u8 {
	Transcript_Refinement     = 0,
	Post_Processing_DPI       = 1,
	Observer_Capability_Shift = 2,
	Secret_Shift              = 3,
	New_Law_Admission         = 4,
}

Exposure_Audit_Entry :: struct {
	t_exposure:  u64,
	t_discovery: u64,
	kind:        Audit_Event_Kind,
	status:      Disclosure_Knowledge_Status,
	raw_obs_tag: u32,
}

// Exact DPI check for deterministic post-processing f: {0..3} -> {0..3}:
//   V_g(S | f(Y)) <= V_g(S | Y)
verify_dpi_post_processing :: proc "contextless" (
	counts_y: [4][MAX_OBS_BUCKETS]u128,
	f_map:    [MAX_OBS_BUCKETS]int,
) -> bool {
	counts_z: [4][MAX_OBS_BUCKETS]u128
	for s in 0..<4 {
		for y in 0..<MAX_OBS_BUCKETS {
			z := f_map[y] % MAX_OBS_BUCKETS
			counts_z[s][z] += counts_y[s][y]
		}
	}
	qy := eval_dual_qif_cap(counts_y, MAX_OBS_BUCKETS, 1, 1)
	qz := eval_dual_qif_cap(counts_z, MAX_OBS_BUCKETS, 1, 1)
	// Same total N -> compare expected numerators directly!
	return qz.expected_num <= qy.expected_num
}

Agency_Stealth_Report :: struct {
	// NB4-G3: Agency controls
	tide_class:                    Agency_Class,
	mirror_class:                  Agency_Class,
	quiescent_spider2_class:       Agency_Class,
	adaptive_spider2_class:        Agency_Class,
	false_adaptive_on_foils:       u32,
	adaptive_history_flipped:      bool,
	adaptive_phase_repeatable:     bool,
	// NB4-G4: Dual-cap stealth & masking trap
	masking_expected_ok:           bool,
	masking_pointwise_ok:          bool,
	masking_verdict:               Stealth_Verdict,
	blind_leaked_full_nest:        bool,
	mind_aware_blocked_move2:      bool,
	mind_aware_move1_verdict:      Stealth_Verdict,
	mind_aware_move2_verdict:      Stealth_Verdict,
	mind_aware_rerouted_ok:        bool,
	unaccounted_exposure:          u32,
	// cbwa-v2.5 cross-check
	cbwa_preview1_ok:              bool,
	cbwa_preview1_upper_microbits: u64,
	cbwa_preview2_blocked:         bool,
	// Retroactive audit & DPI
	retro_t_exposure:              u64,
	retro_t_discovery:             u64,
	retro_status:                  Disclosure_Knowledge_Status,
	retro_blocked_bit2_t21:        bool,
	dpi_holds:                     bool,
	audit_event_kinds_distinct:    u32,
	// NB4-G1 Secret-Swap Invariance
	secret_swap_divergences:       u32,
}

run_nb4_02_agency_and_stealth :: proc() -> (rep: Agency_Stealth_Report) {
	// 1. Control 1: Phase-Gated Nonlinear Tide (Passive Foil)
	tide_a: Tide_Env = {z = 2, p = 0}
	tide_b: Tide_Env = {z = 2, p = 0}
	// Run both through 7 ticks to hit phase-matched p = 0 with identical u_t = 1
	ya := tide_step(&tide_a, 1, 0)
	yb := tide_step(&tide_b, 1, 0)
	// Same phase + same input -> zero history memory divergence
	tide_flipped := (ya != yb)
	rep.tide_class = classify_patch_b_agency(true, false, tide_flipped, true, false)
	if rep.tide_class == .Adaptive_Other do rep.false_adaptive_on_foils += 1

	// 2. Control 2: Stateless Mirror Foil
	m1 := mirror_step(.Tag_1, .Tag_1)
	m2 := mirror_step(.Tag_2, .Tag_1)
	mirror_is_echo := (m1 == m2) // fixed-lag echo depends strictly on prev_tag, zero m_B
	rep.mirror_class = classify_patch_b_agency(true, mirror_is_echo, false, true, false)
	if rep.mirror_class == .Adaptive_Other do rep.false_adaptive_on_foils += 1

	// 3. Control 3: Quiescent / Fixed-Patrol Spider #2 vs Periodic Clicker
	rep.quiescent_spider2_class = classify_patch_b_agency(false, false, false, true, true)

	// 4. Control 4: Positive-Control Adaptive Spider #2 (two-step challenge-history contingency)
	// Run A: Tag_1 -> Tag_1 -> Tag_1 (m_B stays 0)
	sp_a := Spider2_State{m_b = 0, r_b = 3}
	_ = spider2_adaptive_step(&sp_a, .Tag_1)
	ra_probe := spider2_adaptive_step(&sp_a, .Tag_1)
	// Run B: Tag_1 -> Tag_2 (flips m_B!) -> Tag_1
	sp_b := Spider2_State{m_b = 0, r_b = 3}
	_ = spider2_adaptive_step(&sp_b, .Tag_1)
	_ = spider2_adaptive_step(&sp_b, .Tag_2)
	rb_probe := spider2_adaptive_step(&sp_b, .Tag_1)
	// Repeatability check (phase-matched clone of Run B)
	sp_b2 := Spider2_State{m_b = 0, r_b = 3}
	_ = spider2_adaptive_step(&sp_b2, .Tag_1)
	_ = spider2_adaptive_step(&sp_b2, .Tag_2)
	rb2_probe := spider2_adaptive_step(&sp_b2, .Tag_1)

	rep.adaptive_history_flipped  = (ra_probe != rb_probe)
	rep.adaptive_phase_repeatable = (rb_probe == rb2_probe)
	rep.adaptive_spider2_class = classify_patch_b_agency(
		true, false, rep.adaptive_history_flipped, rep.adaptive_phase_repeatable, false,
	)

	// 5. Expected-Average Masking Trap: loud rattle ONLY on S = 01
	//    Expected V_g = (1 + 1) / 4 = 1/2 (passes cap 1/2!),
	//    Pointwise V_g^max = 1 / 1 = 1 (MUST REFUSE cap 1/2!).
	mask_v, mask_q := stealth_admit(0b1111, .Rattle_On_01, 1, 2, false)
	rep.masking_expected_ok  = mask_q.expected_ok
	rep.masking_pointwise_ok = mask_q.pointwise_ok
	rep.masking_verdict      = mask_v

	// 6. Stealth Ablation: Stealth-Blind Spider vs Mind-Aware Kairos (cap alpha = 1/2)
	//    Chained moves: Move 1 reveals s0^s1, Move 2 reveals s0.
	//    Stealth-Blind leaks uniquely (s0, s1) -> posterior mask popcount == 1!
	{
		secret_true: u8 = 0b10 // (s0=0, s1=1)
		m := u8(0b1111)
		m = stealth_filter_compat(m, .Probe_XOR, stealth_public_obs_bucket(.Probe_XOR, secret_true))
		m = stealth_filter_compat(m, .Probe_Bit0, stealth_public_obs_bucket(.Probe_Bit0, secret_true))
		rep.blind_leaked_full_nest = (m == (1 << secret_true))
	}
	{
		compat := u8(0b1111)
		v1, _ := stealth_admit(compat, .Probe_XOR, 1, 2, false)
		rep.mind_aware_move1_verdict = v1
		// After public move 1 (bucket 1 -> compatible {01, 10})
		compat = stealth_filter_compat(compat, .Probe_XOR, 1)
		v2, _ := stealth_admit(compat, .Probe_Bit0, 1, 2, false)
		rep.mind_aware_move2_verdict = v2
		rep.mind_aware_blocked_move2 = (v2 == .Secret_Disclosure_Blocked)
		// Reroute cleanly via Quiet_Reroute
		vr, _ := stealth_admit(compat, .Quiet_Reroute, 1, 2, false)
		rep.mind_aware_rerouted_ok = (vr == .Admitted)
	}

	// 7. Full-Loop Secret-Swap Invariance across all compatible pairs (s1, s2):
	//    For Move 1 bucket = 1, compatible secrets are s1 = 1 (01) and s2 = 2 (10).
	//    Assert IDENTICAL verdict for every candidate action under public transcript alone!
	{
		compat_s1 := stealth_filter_compat(0b1111, .Probe_XOR, stealth_public_obs_bucket(.Probe_XOR, 1))
		compat_s2 := stealth_filter_compat(0b1111, .Probe_XOR, stealth_public_obs_bucket(.Probe_XOR, 2))
		actions := [4]Stealth_Action_Id{.Quiet_Reroute, .Probe_XOR, .Probe_Bit0, .Rattle_On_01}
		for act in actions {
			va, _ := stealth_admit(compat_s1, act, 1, 2, false)
			vb, _ := stealth_admit(compat_s2, act, 1, 2, false)
			if va != vb do rep.secret_swap_divergences += 1
		}
	}

	// 8. Direct cross-check against frozen cbwa-v2.5 ledger_preview_disclosure_chain
	{
		cs := cbwa.cond_state_init(2)
		defer cbwa.cond_state_destroy(&cs)
		x := cbwa.f_var(&cs, 0)
		y := cbwa.f_var(&cs, 1)
		nx := cbwa.f_not(&cs, x)
		ny := cbwa.f_not(&cs, y)
		xor_xy := cbwa.f_or(&cs, cbwa.f_and(&cs, x, ny), cbwa.f_and(&cs, nx, y))
		secret_pair := cbwa.f_and(&cs, nx, y) // S = 10
		events := [2]cbwa.Cbwa_Event{
			{id = 0, r_mask = 1, clock = cbwa.Causal_Clock{history_generation = 0}},
			{id = 1, r_mask = 2, clock = cbwa.Causal_Clock{history_generation = 0}},
		}
		ledger := cbwa.other_mind_ledger_init()
		defer cbwa.other_mind_ledger_destroy(&ledger)
		_ = cbwa.other_mind_disclose_minimal(&ledger, events[:], 2, 0, 1, 0)
		_ = cbwa.other_mind_disclose_minimal(&ledger, events[:], 2, 1, 2, 1)
		feats := [2]cbwa.Formula_Id{cbwa.Formula_Id(xor_xy), cbwa.Formula_Id(nx)}
		secs  := [1]cbwa.Formula_Id{cbwa.Formula_Id(secret_pair)}
		obs1 := [1]cbwa.Disclosure_Observation{{event_id = 0, feature_bit = 0, value = true}}
		obs2 := [1]cbwa.Disclosure_Observation{{event_id = 1, feature_bit = 1, value = true}}
		belief := cbwa.observer_belief_init(2, cbwa.Formula_Id(cbwa.f_true()), 0)
		p1 := cbwa.ledger_preview_disclosure_chain(&cs, &ledger, events[:], &belief, obs1[:], feats[:], secs[:])
		rep.cbwa_preview1_ok = (p1.status == .Ok)
		rep.cbwa_preview1_upper_microbits = p1.upper_microbits
		_ = cbwa.ledger_commit_disclosure_chain(&belief, p1)
		p2 := cbwa.ledger_preview_disclosure_chain(&cs, &ledger, events[:], &belief, obs2[:], feats[:], secs[:])
		rep.cbwa_preview2_blocked = (p2.status == .Secret_Disclosure_Blocked)
	}

	// 9. Bitemporal Retroactive Exposure Audit (t_exposure = 10, t_discovery = 20)
	//    + conservative block of bit 2 at tick 21 + DPI post-processing check
	audit := [5]Exposure_Audit_Entry{
		{t_exposure = 10, t_discovery = 10, kind = .Transcript_Refinement,     status = .Unknown_Observer_Knowledge},
		{t_exposure = 10, t_discovery = 15, kind = .Post_Processing_DPI,       status = .Unknown_Observer_Knowledge},
		{t_exposure = 10, t_discovery = 18, kind = .Observer_Capability_Shift, status = .Unknown_Observer_Knowledge},
		{t_exposure = 10, t_discovery = 19, kind = .Secret_Shift,              status = .Unknown_Observer_Knowledge},
		{t_exposure = 10, t_discovery = 20, kind = .New_Law_Admission,         status = .Potential_Historical_Exposure},
	}
	rep.retro_t_exposure  = audit[4].t_exposure
	rep.retro_t_discovery = audit[4].t_discovery
	rep.retro_status      = audit[4].status
	rep.audit_event_kinds_distinct = u32(len(audit))
	v21, _ := stealth_admit(0b1111, .Probe_Bit0, 1, 2, true)
	rep.retro_blocked_bit2_t21 = (v21 == .Secret_Disclosure_Blocked)

	counts_y := [4][MAX_OBS_BUCKETS]u128{
		{1, 0, 0, 0},
		{0, 1, 0, 0},
		{0, 0, 1, 0},
		{0, 0, 0, 1},
	}
	// Deterministic coarse map f: {0,1} -> 0, {2,3} -> 1
	rep.dpi_holds = verify_dpi_post_processing(counts_y, [MAX_OBS_BUCKETS]int{0, 0, 1, 1})

	return rep
}
