package dialectic_ocellus

import "core:math/bits"

// ============================================================================
// Blade 2 · Exact Integer Depth-2 ARIADNE Bellman, EC2 Diagnostic,
// 4-Literal Joint Probe Interrogator & Noncommutative Interface Monoid (M, H)
// Zero floats, zero divisions in ARIADNE!
// ============================================================================

// Residual decision loss over surviving set S (in COST_SCALE_MILLI * state units):
//   loss(S) = COST_SCALE_MILLI * (popcnt(S) - max_c popcnt(S & class_mask[c]))
vs_loss_milli :: proc "contextless" (vs: Version_Space_64, s: u64) -> i64 {
	total := int(bits.count_ones(s))
	if total <= 1 {
		return 0
	}
	best_c := 0
	for c := 0; c < int(vs.n_classes); c += 1 {
		cnt := int(bits.count_ones(s & vs.class_mask[c]))
		if cnt > best_c {
			best_c = cnt
		}
	}
	return COST_SCALE_MILLI * i64(total - best_c)
}

// Secondary diagnostic ONLY: Golovin-Krause EC^2 pair-cutting fraction in [0, 1].
// Measures fraction of cross-class pairs separated by probe `p` (never overrides V_2!).
ec2_diagnostic_score :: proc "contextless" (vs: Version_Space_64, s: u64, p: Probe_Def) -> f64 {
	total_edges := 0
	cut_edges := 0
	n_cls := int(vs.n_classes)
	// Count total cross-class unordered pairs in S
	cls_cnt: [MAX_VS_CLASSES]int
	for c := 0; c < n_cls; c += 1 {
		cls_cnt[c] = int(bits.count_ones(s & vs.class_mask[c]))
	}
	for c1 := 0; c1 < n_cls; c1 += 1 {
		for c2 := c1 + 1; c2 < n_cls; c2 += 1 {
			total_edges += cls_cnt[c1] * cls_cnt[c2]
		}
	}
	if total_edges == 0 {
		return 0.0
	}
	// Edges remaining uncut inside each outcome branch
	uncut := 0
	for o := 0; o < int(p.n_outcomes); o += 1 {
		sub := s & p.outcome_mask[o]
		if sub == 0 { continue }
		b_cnt: [MAX_VS_CLASSES]int
		for c := 0; c < n_cls; c += 1 {
			b_cnt[c] = int(bits.count_ones(sub & vs.class_mask[c]))
		}
		for c1 := 0; c1 < n_cls; c1 += 1 {
			for c2 := c1 + 1; c2 < n_cls; c2 += 1 {
				uncut += b_cnt[c1] * b_cnt[c2]
			}
		}
	}
	cut_edges = total_edges - uncut
	return f64(cut_edges) / f64(total_edges)
}

Ariadne_Plan :: struct {
	verdict:          Ariadne_Verdict_Kind,
	best_probe:       int,   // -1 if stay blind / horizon
	best_d1_gain:     i64,   // pure decision-loss reduction (excl. cost) at depth 1
	best_d1_net:      i64,   // decision-loss reduction minus cost at depth 1
	best_d2_gain:     i64,   // pure decision-loss reduction at depth 2
	best_d2_net:      i64,   // exact i64 net gain = base_loss - best_total_cost (scale: 1000 * |S|)
	base_loss:        i64,
	n_surviving:      i64,
}

// Evaluates exact depth-1 minimum total cost (loss + probe cost) on branch S with available mask.
@(private="file")
best_depth1_total_cost :: proc "contextless" (
	vs:        Version_Space_64,
	s:         u64,
	probes:    []Probe_Def,
	avail:     u16,
) -> (min_cost: i64, best_pure_loss: i64) {
	base := vs_loss_milli(vs, s)
	min_cost = base
	best_pure_loss = base
	n_s := i64(bits.count_ones(s))
	if base == 0 {
		return 0, 0
	}
	for p_idx := 0; p_idx < len(probes); p_idx += 1 {
		if (avail & (u16(1) << u16(p_idx))) == 0 {
			continue
		}
		p := probes[p_idx]
		rem_loss := i64(0)
		for o := 0; o < int(p.n_outcomes); o += 1 {
			sub := s & p.outcome_mask[o]
			if sub != 0 {
				rem_loss += vs_loss_milli(vs, sub)
			}
		}
		if rem_loss < best_pure_loss {
			best_pure_loss = rem_loss
		}
		total := rem_loss + n_s*p.cost_milli
		if total < min_cost {
			min_cost = total
		}
	}
	return min_cost, best_pure_loss
}

// Exact integer depth-2 ARIADNE Bellman planner over Version_Space_64.
// Zero floats, zero divisions! Enforces safe_mask and destroys_mask horizon tracking.
ariadne_plan_depth2 :: proc "contextless" (
	vs:        Version_Space_64,
	probes:    []Probe_Def,
	safe_mask: u16,
) -> Ariadne_Plan {
	s := vs.mask
	base := vs_loss_milli(vs, s)
	n_s := i64(bits.count_ones(s))
	plan := Ariadne_Plan{
		verdict     = .Already_Resolved,
		best_probe  = -1,
		base_loss   = base,
		n_surviving = n_s,
	}
	if base == 0 {
		return plan
	}

	// Depth-1 scan (tracks pure decision gain vs net gain separately!)
	d1_min_cost, d1_min_loss := best_depth1_total_cost(vs, s, probes, safe_mask)
	plan.best_d1_gain = base - d1_min_loss
	plan.best_d1_net  = base - d1_min_cost

	// Depth-2 exact Bellman scan
	best_cost := base
	best_loss := base
	best_p := -1

	for p_idx := 0; p_idx < len(probes); p_idx += 1 {
		if (safe_mask & (u16(1) << u16(p_idx))) == 0 {
			continue
		}
		p := probes[p_idx]
		// Remove p itself AND every probe destroyed by p before depth-2 planning!
		avail2 := safe_mask & ~(u16(1) << u16(p_idx)) & ~p.destroys_mask

		tot_cost := n_s * p.cost_milli
		tot_loss := i64(0)
		for o := 0; o < int(p.n_outcomes); o += 1 {
			sub := s & p.outcome_mask[o]
			if sub == 0 { continue }
			sub_cost, sub_loss := best_depth1_total_cost(vs, sub, probes, avail2)
			tot_cost += sub_cost
			tot_loss += sub_loss
		}
		if tot_loss < best_loss {
			best_loss = tot_loss
		}
		if tot_cost < best_cost {
			best_cost = tot_cost
			best_p = p_idx
		}
	}

	plan.best_d2_gain = base - best_loss
	plan.best_d2_net  = base - best_cost
	plan.best_probe   = best_p

	if best_p >= 0 && plan.best_d2_net > 0 {
		plan.verdict = .Probe_Selected
	} else if plan.best_d2_gain == 0 {
		// Proven blind across ALL admissible safe depth-2 words!
		plan.verdict = .Seal_Horizon_Active_Gap
	} else if plan.best_d1_gain == 0 && plan.best_d2_gain > 0 {
		// Zero 1-step gain, non-zero 2-step gain, yet rent exceeds gain -> Stay Blind!
		plan.verdict = .Stay_Blind_Rent_Optimal
	} else {
		plan.verdict = .Stay_Blind_Rent_Optimal
	}
	return plan
}

// Classifies the 1-step state cleanly before calling depth-2 lookahead.
ariadne_depth1_status :: proc "contextless" (plan: Ariadne_Plan) -> Ariadne_Verdict_Kind {
	if plan.base_loss == 0 {
		return .Already_Resolved
	}
	if plan.best_d1_gain == 0 && plan.best_d2_gain > 0 {
		return .No_Immediate_Decision_Gain
	}
	if plan.best_d2_gain == 0 {
		return .Seal_Horizon_Active_Gap
	}
	return plan.verdict
}

// WM-01C zero-evidence invariant: empty evidence mask E_entity == 0 => exact delta s = 0.
wm01c_evidence_delta :: proc "contextless" (evidence_mask: u64, delta_raw: i64) -> i64 {
	if evidence_mask == 0 {
		return 0
	}
	return delta_raw
}

// ============================================================================
// 4-Literal Joint Probe Interrogator over B_4^r (r <= 5 -> <= 32 states)
// Demonstrates forbidden-state parity trap missed (0/16) by all 2- and 3-literal
// probes and caught (16/16) by a 4-literal joint probe.
// ============================================================================

DCond_Report :: struct {
	forbidden_count:      u32,
	caught_by_2lit_max:   u32,
	caught_by_3lit_max:   u32,
	caught_by_4lit_joint: u32,
}

// Over 5 boolean bits (32 states in {0,1}^5), forbidden set F = { x : (x0^x1^x2^x3) == 1 }
// (exactly 16 states!). Any projection onto <= 3 bits is balanced (sees BOTH 0 and 1 in
// permitted states), so ZERO forbidden states are uniquely rejected by any 2- or 3-literal probe.
dcond_verify_4literal_interrogator :: proc "contextless" () -> DCond_Report {
	// Permitted = parity(bits 0..3) == 0 (16 states); Forbidden = parity(bits 0..3) == 1 (16 states)
	permitted := u32(0)
	forbidden := u32(0)
	for s := u32(0); s < 32; s += 1 {
		p := ((s >> 0) ~ (s >> 1) ~ (s >> 2) ~ (s >> 3)) & 1
		if p == 0 {
			permitted |= 1 << s
		} else {
			forbidden |= 1 << s
		}
	}
	// Check max forbidden states caught by ANY 2-literal clause (mask of 2 bits, target value)
	max2 := u32(0)
	for i := 0; i < 5; i += 1 {
		for j := i + 1; j < 5; j += 1 {
			m := (u32(1) << u32(i)) | (u32(1) << u32(j))
			for pat in 0 ..< 4 {
				val := (u32(pat & 1) << u32(i)) | (u32((pat >> 1) & 1) << u32(j))
				// Valid forbidden clause iff NO permitted state matches (s & m == val)
				has_perm := false
				caught := u32(0)
				for s := u32(0); s < 32; s += 1 {
					if (s & m) == val {
						if (permitted & (1 << s)) != 0 { has_perm = true; break }
						if (forbidden & (1 << s)) != 0 { caught += 1 }
					}
				}
				if !has_perm && caught > max2 { max2 = caught }
			}
		}
	}
	// Check max forbidden states caught by ANY 3-literal clause
	max3 := u32(0)
	for i := 0; i < 5; i += 1 {
		for j := i + 1; j < 5; j += 1 {
			for k := j + 1; k < 5; k += 1 {
				m := (u32(1) << u32(i)) | (u32(1) << u32(j)) | (u32(1) << u32(k))
				for pat in 0 ..< 8 {
					val := (u32(pat & 1) << u32(i)) | (u32((pat >> 1) & 1) << u32(j)) | (u32((pat >> 2) & 1) << u32(k))
					has_perm := false
					caught := u32(0)
					for s := u32(0); s < 32; s += 1 {
						if (s & m) == val {
							if (permitted & (1 << s)) != 0 { has_perm = true; break }
							if (forbidden & (1 << s)) != 0 { caught += 1 }
						}
					}
					if !has_perm && caught > max3 { max3 = caught }
				}
			}
		}
	}
	// 4-literal joint probe: catches every state matching odd parity on bits 0..3 (8 odd-weight patterns x 2 values of bit 4 = 16 states!)
	caught4 := u32(0)
	m4 := u32(0x0F)
	for pat := u32(0); pat < 16; pat += 1 {
		if (bits.count_ones(pat) & 1) == 0 { continue }
		has_perm := false
		cnt := u32(0)
		for s := u32(0); s < 32; s += 1 {
			if (s & m4) == pat {
				if (permitted & (1 << s)) != 0 { has_perm = true; break }
				if (forbidden & (1 << s)) != 0 { cnt += 1 }
			}
		}
		if !has_perm {
			caught4 += cnt
		}
	}
	return DCond_Report{
		forbidden_count      = u32(bits.count_ones(forbidden)),
		caught_by_2lit_max   = max2,
		caught_by_3lit_max   = max3,
		caught_by_4lit_joint = caught4,
	}
}

// ============================================================================
// Noncommutative Irreversible Interface Monoid (M, H)
// compose(m1, m2) = (m2 o m1, h1 | preimage(m1, h2))
// Preserves intermediate hazards associatively across arbitrary compositions.
// ============================================================================

monoid_identity :: proc "contextless" (n_states: u8) -> Interface_Monoid {
	m := Interface_Monoid{n_states = n_states}
	for s := u8(0); s < n_states; s += 1 {
		m.map_to[s] = s
	}
	return m
}

compose_monoid :: proc "contextless" (m1, m2: Interface_Monoid) -> (Interface_Monoid, Dialectic_Error) {
	if m1.n_states != m2.n_states || int(m1.n_states) > MAX_MONOID_SIZE {
		return {}, .Dimension_Mismatch
	}
	out := Interface_Monoid{n_states = m1.n_states, hazards = m1.hazards}
	n := int(m1.n_states)
	for s := 0; s < n; s += 1 {
		mid := m1.map_to[s]
		if int(mid) >= n {
			return {}, .Invalid_Parameter
		}
		out.map_to[s] = m2.map_to[mid]
		if (m2.hazards & (u64(1) << u64(mid))) != 0 {
			out.hazards |= u64(1) << u64(s)
		}
	}
	return out, .None
}

// Repeated squaring for depth-k monoid composition (O(log k) compositions).
monoid_pow :: proc "contextless" (base: Interface_Monoid, exp: u32) -> (Interface_Monoid, Dialectic_Error) {
	res := monoid_identity(base.n_states)
	cur := base
	e := exp
	for e > 0 {
		if (e & 1) != 0 {
			var_r, err := compose_monoid(res, cur)
			if err != .None { return {}, err }
			res = var_r
		}
		e >>= 1
		if e > 0 {
			var_c, err := compose_monoid(cur, cur)
			if err != .None { return {}, err }
			cur = var_c
		}
	}
	return res, .None
}

monoid_equal :: proc "contextless" (a, b: Interface_Monoid) -> bool {
	if a.n_states != b.n_states || a.hazards != b.hazards {
		return false
	}
	for i := 0; i < int(a.n_states); i += 1 {
		if a.map_to[i] != b.map_to[i] {
			return false
		}
	}
	return true
}
