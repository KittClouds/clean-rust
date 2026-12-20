package syve_span

import sw "../../syve-weave/src"

quantum_score_masks :: #force_inline proc "contextless" (
	plan:          ^sw.Query_Plan,
	quantum_count: u8,
	group_masks:   [MAX_SPAN_GROUPS]u64,
	group_masses:  [MAX_SPAN_GROUPS]f32,
	group_infos:   [MAX_SPAN_GROUPS]f32,
	matched:       [MAX_SPAN_GROUPS]bool,
) -> Quantum_Score {
	out := Quantum_Score{}
	if plan == nil || quantum_count <= 2 || quantum_count > MAX_QUANTA do return out
	matched_mass: f32 = 0
	matched_count := 0
	for gi in 0 ..< plan.visible_groups {
		if matched[gi] {
			matched_mass += group_masses[gi]
			matched_count += 1
		}
	}
	out.matched_groups = u16(matched_count)
	if matched_count < 2 || matched_mass <= 0 do return out

	best_mass: f32 = -1
	best_q: int = 0
	for q in 0 ..< int(quantum_count) {
		bit := u64(1) << u8(q)
		mass: f32 = 0
		for gi in 0 ..< plan.visible_groups {
			if matched[gi] && (group_masks[gi] & bit) != 0 {
				mass += group_masses[gi]
			}
		}
		if mass > best_mass {
			best_mass = mass
			best_q = q
		}
	}
	if best_mass < 0 do best_mass = 0

	second_delta: f32 = -1
	second_q: int = 0
	best_bit := u64(1) << u8(best_q)
	for q in 0 ..< int(quantum_count) {
		if q == best_q do continue
		bit := u64(1) << u8(q)
		delta: f32 = 0
		for gi in 0 ..< plan.visible_groups {
			if !matched[gi] do continue
			if (group_masks[gi] & bit) != 0 && (group_masks[gi] & best_bit) == 0 {
				delta += group_masses[gi]
			}
		}
		if delta > second_delta {
			second_delta = delta
			second_q = q
		}
	}
	if second_delta < 0 do second_delta = 0

	conc1 := best_mass / matched_mass
	conc2 := (best_mass + second_delta) / matched_mass
	conc1 = clamp(conc1, f32(0), f32(1))
	conc2 = clamp(conc2, conc1, f32(1))
	out.conc1p = conc1
	out.conc2p = conc2
	out.winner_first = u8(best_q)
	out.winner_second = u8(second_q)

	seq_weight: f32 = 0
	seq_score: f32 = 0
	previous := -1
	for gi in 0 ..< plan.visible_groups {
		if !matched[gi] do continue
		if previous >= 0 {
			i_mask := group_masks[previous]
			j_mask := group_masks[gi]
			pair_weight := min(group_infos[previous], group_infos[gi])
			if pair_weight > 0 {
				ordered := (i_mask & (j_mask | (j_mask >> 1))) != 0
				nearby := (i_mask & (j_mask | (j_mask << 1) | (j_mask >> 1))) != 0
				ordered_score := f32(1) if ordered else f32(0)
				nearby_score := f32(1) if nearby else f32(0)
				seq_score += pair_weight * (f32(0.6) * ordered_score + f32(0.4) * nearby_score)
				seq_weight += pair_weight
			}
		}
		previous = gi
	}
	if seq_weight > 0 do out.q_sdm = clamp(seq_score / seq_weight, f32(0), f32(1))
	out.phi = clamp(f32(0.50)*conc2 + f32(0.30)*conc1 + f32(0.20)*out.q_sdm, f32(0), f32(1))
	return out
}

quantum_score_plan :: proc(
	plan: ^sw.Query_Plan,
	doc:  ^Quantum_Doc,
	ungated := false,
) -> Quantum_Score {
	if plan == nil || doc == nil || (!ungated && doc.quantum_count<=2) do return {}
	group_masks: [MAX_SPAN_GROUPS]u64
	group_masses: [MAX_SPAN_GROUPS]f32
	group_infos: [MAX_SPAN_GROUPS]f32
	matched: [MAX_SPAN_GROUPS]bool
	for gi in 0 ..< plan.visible_groups {
		g := plan.groups[gi]
		if !g.visible || g.role != .Content do continue
		quality: f32
		mask: u64 = 0
		for ei in 0 ..< int(g.exp_count) {
			exp := g.exps[ei]
			term_mask, ok := quantum_mask_for_term(doc, exp.term_id)
			if !ok || term_mask == 0 do continue
			mask |= term_mask
			quality = max(quality, exp.q_weight)
		}
		if mask == 0 || g.w_info <= 0 do continue
		group_masks[gi] = mask
		group_infos[gi] = g.w_info
		// Match Ring 2's per-document grp_qual, independent of gain.
		group_masses[gi] = g.w_info * quality
		matched[gi] = group_masses[gi] > 0
	}
	return quantum_score_masks(plan, max(u8(3),doc.quantum_count), group_masks, group_masses, group_infos, matched)
}

quantum_score_for_id :: proc(
	plan:    ^sw.Query_Plan,
	sidecar: ^Quantum_Sidecar,
	ext_doc_id: u32,
) -> Quantum_Score {
	doc, ok := quantum_doc_for_id(sidecar, ext_doc_id)
	if !ok do return {}
	return quantum_score_plan(plan, doc)
}

