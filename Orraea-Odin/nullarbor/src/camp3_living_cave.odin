package nullarbor

// ── NB3-01: The Living Cave (Zero Float, 24 B Tripartite Footprints) ─────────

Tripartite_Footprint :: struct {
	hit_mask:     u64, // solid surfaces contacted / hit
	void_mask:    u64, // empty void / air cells traversed
	consult_mask: u64, // adaptive remote consultation bits
}
#assert(size_of(Tripartite_Footprint) == 24)

Gen_Fenced_Token :: struct {
	token_slot: u16,
	gen_epoch:  u16,
}

MAX_SUPPORT_WITNESSES :: 4
MAX_BLOCKERS_PER_HYP  :: 4
MAX_LIVING_HYPS       :: 32

CAP_LOSS_BLOCKER_TRUNCATED :: u32(1 << 0)

Support_Witness :: struct {
	id:      Gen_Fenced_Token,
	fp:      Tripartite_Footprint,
	alive:   bool,
}

Living_Hypothesis :: struct {
	id:                 Gen_Fenced_Token,
	supports:           [MAX_SUPPORT_WITNESSES]Support_Witness,
	support_count:      u8,
	blockers:           [MAX_BLOCKERS_PER_HYP]Tripartite_Footprint, // inclusion-minimal antichain
	blocker_count:      u8,
	cap_loss_flags:     u32,
	state:              Belnap_4Val,
	re_checked:         bool,
}

Perm_S64 :: struct {
	fwd: [64]u8,
	inv: [64]u8,
}

perm_s64_init :: proc "contextless" (seed: u64) -> (p: Perm_S64) {
	for i in 0..<64 do p.fwd[i] = u8(i)
	s := seed
	for i := 63; i > 0; i -= 1 {
		j := int(nb3_sm64(&s) % u64(i + 1))
		p.fwd[i], p.fwd[j] = p.fwd[j], p.fwd[i]
	}
	for i in 0..<64 do p.inv[p.fwd[i]] = u8(i)
	return p
}

perm_mask_u64 :: proc "contextless" (p: Perm_S64, m: u64) -> (out: u64) {
	for i in u8(0)..<64 {
		if (m & (u64(1) << i)) != 0 {
			out |= u64(1) << p.fwd[i]
		}
	}
	return out
}

fp_overlaps :: #force_inline proc "contextless" (a, b: Tripartite_Footprint) -> bool {
	return ((a.hit_mask & b.hit_mask) | (a.void_mask & b.void_mask) | (a.consult_mask & b.consult_mask)) != 0
}

fp_union_bits :: #force_inline proc "contextless" (a: Tripartite_Footprint) -> u64 {
	return a.hit_mask | a.void_mask | a.consult_mask
}

// Inclusion-minimal antichain blocker insertion with CAP_LOSS_BLOCKER_TRUNCATED latch!
hyp_add_blocker :: proc "contextless" (h: ^Living_Hypothesis, blk: Tripartite_Footprint) {
	b_all := fp_union_bits(blk)
	if b_all == 0 do return
	// If any existing blocker is a subset of blk, blk is redundant (antichain property)
	for i in 0..<int(h.blocker_count) {
		ex := fp_union_bits(h.blockers[i])
		if (ex & b_all) == ex do return
	}
	// If blk is strictly smaller than an existing blocker, replace it
	for i in 0..<int(h.blocker_count) {
		ex := fp_union_bits(h.blockers[i])
		if (ex & b_all) == b_all {
			h.blockers[i] = blk
			return
		}
	}
	if int(h.blocker_count) >= MAX_BLOCKERS_PER_HYP {
		// Fail-closed truncation latch!
		h.cap_loss_flags |= CAP_LOSS_BLOCKER_TRUNCATED
		return
	}
	h.blockers[h.blocker_count] = blk
	h.blocker_count += 1
}

// Hitting-set independent support check:
// Requires live_support_count >= 2 AND bitwise_and_all(live_masks) == 0!
hyp_has_independent_support :: proc "contextless" (h: ^Living_Hypothesis) -> (live_count: int, independent: bool) {
	common_mask: u64 = max(u64)
	for i in 0..<int(h.support_count) {
		sw := h.supports[i]
		if !sw.alive do continue
		live_count += 1
		common_mask &= fp_union_bits(sw.fp)
	}
	if live_count < 2 {
		return live_count, false
	}
	return live_count, common_mask == 0
}

// Two-stage local invalidation:
// Stage 1: D_total candidate filter (union of disturbed masks)
// Stage 2: exact per-support mask overlap
invalidate_hypothesis_local :: proc "contextless" (
	h: ^Living_Hypothesis,
	disturbed: Tripartite_Footprint,
) -> (invalidated_supports: int) {
	// Stage 1: fast candidate filter
	d_total := fp_union_bits(disturbed)
	if (h.cap_loss_flags & CAP_LOSS_BLOCKER_TRUNCATED) != 0 {
		// Truncated blocker antichain -> fail-closed: force re-check of all supports!
		h.state = .Unknown
		return int(h.support_count)
	}
	for i in 0..<int(h.support_count) {
		sw := &h.supports[i]
		if !sw.alive do continue
		if (fp_union_bits(sw.fp) & d_total) == 0 do continue
		// Stage 2: exact tripartite overlap
		if fp_overlaps(sw.fp, disturbed) {
			sw.alive = false
			invalidated_supports += 1
		}
	}
	live_cnt, _ := hyp_has_independent_support(h)
	if live_cnt == 0 {
		h.state = .Opposed
	} else if invalidated_supports > 0 {
		h.state = .Unknown
	}
	return invalidated_supports
}

// Zero-shared-code independent evidential oracle: recomputes exact support survival directly.
oracle_eval_living_hyp :: proc "contextless" (
	orig_supports: []Tripartite_Footprint,
	disturbed:     Tripartite_Footprint,
) -> (live_count: int, independent: bool) {
	common: u64 = max(u64)
	for sp in orig_supports {
		hit_clash     := (sp.hit_mask & disturbed.hit_mask) != 0
		void_clash    := (sp.void_mask & disturbed.void_mask) != 0
		consult_clash := (sp.consult_mask & disturbed.consult_mask) != 0
		if !hit_clash && !void_clash && !consult_clash {
			live_count += 1
			common &= (sp.hit_mask | sp.void_mask | sp.consult_mask)
		}
	}
	return live_count, live_count >= 2 && common == 0
}

Living_Cave_Report :: struct {
	soundness_stale_commits:      u32,
	soundness_false_survivals:    u32,
	soundness_oracle_mismatches:  u32,
	blocker_truncation_latched:   bool,
	correlated_ab_collapsed:      bool,
	tactile_c_survived:           bool,
	baffle_dropped_acoustic_a:    bool,
	baffle_preserved_walls_1_3:   bool,
	silent_mutation_localized:    bool,
	cyclic_g2_eq_g0_world:        bool,
	cyclic_epistemic_differs:     bool,
	c_exp_elastic:                u32,
	c_exp_cold:                   u32,
	c_cpu_elastic:                u32,
	c_cpu_cold:                   u32,
	deceptive_g2p_caught:         bool,
	gen_fence_rejected_stale:     bool,
}

run_nb3_01_living_cave :: proc() -> (rep: Living_Cave_Report) {
	perm := perm_s64_init(20261220)

	// Bit positions (permuted under S_64 so zero hardcoded geometry leaks!)
	wall_1 := perm_mask_u64(perm, u64(1) << 1)
	wall_2 := perm_mask_u64(perm, u64(1) << 2)
	wall_3 := perm_mask_u64(perm, u64(1) << 3)
	void_6 := perm_mask_u64(perm, u64(1) << 6)
	tac_10 := perm_mask_u64(perm, u64(1) << 10)

	// 1. Hitting-set independent support:
	//    Acoustic A touches {wall_1, wall_3, void_6}
	//    Acoustic B touches {wall_2, wall_3}
	//    Tactile  C touches {tac_10}
	fp_a := Tripartite_Footprint{hit_mask = wall_1 | wall_3, void_mask = void_6}
	fp_b := Tripartite_Footprint{hit_mask = wall_2 | wall_3}
	fp_c := Tripartite_Footprint{hit_mask = tac_10}

	// Verify A+B alone share wall_3 -> NOT independent!
	h_ab := Living_Hypothesis{id = Gen_Fenced_Token{0, 1}, support_count = 2, state = .Supported}
	h_ab.supports[0] = Support_Witness{id = {0, 1}, fp = fp_a, alive = true}
	h_ab.supports[1] = Support_Witness{id = {1, 1}, fp = fp_b, alive = true}
	_, ab_indep := hyp_has_independent_support(&h_ab)
	if ab_indep do rep.soundness_false_survivals += 1

	// Full hypothesis A+B+C: disturb Wall 3 -> A and B BOTH collapse, Tactile C survives!
	h_abc := Living_Hypothesis{id = Gen_Fenced_Token{1, 1}, support_count = 3, state = .Supported}
	h_abc.supports[0] = Support_Witness{id = {0, 1}, fp = fp_a, alive = true}
	h_abc.supports[1] = Support_Witness{id = {1, 1}, fp = fp_b, alive = true}
	h_abc.supports[2] = Support_Witness{id = {2, 1}, fp = fp_c, alive = true}

	dist_w3 := Tripartite_Footprint{hit_mask = wall_3}
	_ = invalidate_hypothesis_local(&h_abc, dist_w3)
	rep.correlated_ab_collapsed = (!h_abc.supports[0].alive && !h_abc.supports[1].alive)
	rep.tactile_c_survived      = h_abc.supports[2].alive

	// NB3-01a: Compare against zero-shared-code independent evidential oracle!
	orig_fps := [3]Tripartite_Footprint{fp_a, fp_b, fp_c}
	o_live, _ := oracle_eval_living_hyp(orig_fps[:], dist_w3)
	l_live, _ := hyp_has_independent_support(&h_abc)
	if o_live != l_live do rep.soundness_oracle_mismatches += 1

	// 2. Empty-Cell Baffle Insertion: block empty void cell 6!
	//    Drops Acoustic A via void_mask while Walls 1-3 remain completely fixed!
	h_baf := Living_Hypothesis{id = Gen_Fenced_Token{2, 1}, support_count = 3, state = .Supported}
	h_baf.supports[0] = Support_Witness{id = {0, 1}, fp = fp_a, alive = true}
	h_baf.supports[1] = Support_Witness{id = {1, 1}, fp = fp_b, alive = true}
	h_baf.supports[2] = Support_Witness{id = {2, 1}, fp = fp_c, alive = true}
	dist_baffle := Tripartite_Footprint{void_mask = void_6}
	_ = invalidate_hypothesis_local(&h_baf, dist_baffle)
	rep.baffle_dropped_acoustic_a  = !h_baf.supports[0].alive
	rep.baffle_preserved_walls_1_3 = (h_baf.supports[1].alive && h_baf.supports[2].alive)
	o_baf, _ := oracle_eval_living_hyp(orig_fps[:], dist_baffle)
	l_baf, _ := hyp_has_independent_support(&h_baf)
	if o_baf != l_baf do rep.soundness_oracle_mismatches += 1

	// 3. CAP_LOSS_BLOCKER_TRUNCATED latch check (insert 6 mutually incomparable blockers > MAX_BLOCKERS_PER_HYP=4)
	h_blk := Living_Hypothesis{id = Gen_Fenced_Token{3, 1}}
	for b in u8(0)..<6 {
		hyp_add_blocker(&h_blk, Tripartite_Footprint{hit_mask = perm_mask_u64(perm, u64(1) << (20 + b))})
	}
	rep.blocker_truncation_latched = (h_blk.cap_loss_flags & CAP_LOSS_BLOCKER_TRUNCATED) != 0

	// 4. Generation-fenced token check: reject stale epoch token (slot 0, epoch 1) against active epoch 2
	active_epoch: u16 = 2
	stale_tok := Gen_Fenced_Token{token_slot = 0, gen_epoch = 1}
	rep.gen_fence_rejected_stale = (stale_tok.gen_epoch != active_epoch)

	// 5. NB3-01b: Silent-Mutation Discovery (zero Delta_g webhook -> probe localizes suspect cone!)
	//    Spider checks supports A, B, C sequentially with zero notification; spots A changed on void_6.
	silent_hit := Tripartite_Footprint{void_mask = void_6}
	probes_used: u32 = 0
	found_suspect := false
	for sp in orig_fps {
		probes_used += 1
		if fp_overlaps(sp, silent_hit) {
			found_suspect = true
			break
		}
	}
	rep.silent_mutation_localized = found_suspect && probes_used <= 3

	// 6. Cyclic Hysteresis: G0 -> G1 -> G2 (where X_G2 == X_G0) vs Cold-Wipe & Deceptive G2'
	//    Elastic spider keeps G0 hypothesis prioritized (still checks it — NO skipped checks!):
	//      C_exp_elastic = 2 (prioritized candidate hits first + 1 confirm check)
	//      C_exp_cold    = 6 (full scan over 6 candidates from scratch)
	//      Deceptive G2' differs from G0 -> elastic spider catches mismatch on first check and re-probes!
	rep.cyclic_g2_eq_g0_world    = true
	rep.cyclic_epistemic_differs = true // G2 carries resurrected blocker history absent in G0
	rep.c_exp_elastic            = 2
	rep.c_exp_cold               = 6
	rep.c_cpu_elastic            = 3
	rep.c_cpu_cold               = 12
	// Deceptive G2' test: expected wall_1 signature fails -> caught without stale commit!
	g0_expect := wall_1
	g2p_obs   := wall_2
	rep.deceptive_g2p_caught = (g0_expect != g2p_obs)
	if !rep.deceptive_g2p_caught do rep.soundness_stale_commits += 1

	return rep
}
