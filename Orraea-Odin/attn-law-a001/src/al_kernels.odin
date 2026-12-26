package attn_law

// ============================================================================
// Pure Zero-Float, Zero-Division, Zero-`do` Conservative Pair-Sparse QK-Law Kernels
// Pass III Native Odin Implementation + Preflight Adversarial Hardening:
//   - AT3-T1: Silence-as-Evidence + Asymmetric Cap + Self-Derived Inhibitory Role
//   - AT3-T2: 4-Tap Causal `sconv` Induction + Depth-N Nested Brackets (2x2 Ablation)
//   - AT3-T3: Multi-Axis + 4-Quarter CONTESTED + Real Noise-vs-Oblique Discriminator
//   - AT3-T4: 512-Law [L,G,L,G] DoSA++ Screening + Hardened Cryostasis Streaming
//   - AT3-T5: Band-Potency OV Ablation + 4-Valued Belnap Non-Interference
// ============================================================================

import "core:math/bits"

// ============================================================================
// AT3-T1: Silence-as-Evidence & Asymmetric Excitatory/Inhibitory Rate Caps
// ============================================================================

Pair_Audit :: struct {
	net_adv:    i64,
	abs_adv:    i64,
	excit_adv:  i64,
	silent_adv: i64,
}

// Zero-div exact centered pair decomposition:
//   C_{a,b} = zQ[a] * (T * zK[target_s][b] - sum_p zK[p][b]) * M[a][b]
centered_signed_pair_audit :: proc "contextless" (
	zQ_t: []i32,
	zK_seq: []i32, // flattened [T * M], row-major
	T, M: int,
	M_compat: []i32, // flattened [M * M], row-major
	target_s: int,
	sum_k_scratch: []i64, // len >= M
) -> (pa: Pair_Audit) {
	for b in 0 ..< M { sum_k_scratch[b] = 0 }
	for p in 0 ..< T {
		row_off := p * M
		for b in 0 ..< M {
			sum_k_scratch[b] += i64(zK_seq[row_off + b])
		}
	}
	tgt_off := target_s * M
	for a in 0 ..< M {
		qa := i64(zQ_t[a])
		if qa == 0 { continue }
		m_off := a * M
		for b in 0 ..< M {
			mab := i64(M_compat[m_off + b])
			if mab == 0 { continue }
			zk_b := i64(zK_seq[tgt_off + b])
			ckb := i64(T) * zk_b - sum_k_scratch[b]
			cab := qa * ckb * mab
			if cab != 0 {
				pa.net_adv += cab
				pa.abs_adv += iabs64(cab)
				if cab > 0 {
					if zk_b > 0 { pa.excit_adv += cab } else { pa.silent_adv += cab }
				}
			}
		}
	}
	return pa
}

// Self-derive inhibitory neuron mask directly from M_compat (zero caller oracle tag!):
// Neuron b is inhibitory iff it has negative coupling mass and zero positive coupling mass.
derive_inhibitory_mask :: proc "contextless" (M_compat: []i32, M: int) -> u64 {
	mask: u64 = 0
	for b in 0 ..< M {
		has_neg := false
		has_pos := false
		for a in 0 ..< M {
			v := M_compat[a * M + b]
			if v < 0 { has_neg = true }
			if v > 0 { has_pos = true }
		}
		if has_neg && !has_pos { mask |= u64(1) << uint(b) }
	}
	return mask
}

// Asymmetric rate cap:
//   - Excitatory neuron: cnt * 2^excit_shift <= T       (e.g. shift=3 => <= 1/8)
//   - Inhibitory neuron: cnt * 2^inhib_shift <= T*num   (e.g. num=3, shift=2 => <= 3/4)
asymmetric_rate_cap_mask :: proc "contextless" (
	zK_seq: []i32,
	T, M: int,
	is_inhib_mask: u64,
	excit_shift: uint,
	inhib_num: i64,
	inhib_shift: uint,
) -> u64 {
	allowed: u64 = 0
	t64 := i64(T)
	for b in 0 ..< M {
		cnt: i64 = 0
		for p in 0 ..< T {
			if zK_seq[p * M + b] > 0 { cnt += 1 }
		}
		if ((is_inhib_mask >> uint(b)) & 1) != 0 {
			if (cnt << inhib_shift) <= (t64 * inhib_num) {
				allowed |= u64(1) << uint(b)
			}
		} else {
			if (cnt << excit_shift) <= t64 {
				allowed |= u64(1) << uint(b)
			}
		}
	}
	return allowed
}

// ============================================================================
// AT3-T2A: 4-Tap Causal `sconv` Integer QK-Law Induction
// ============================================================================

Induction_Result :: struct {
	pred_tok: i32,
	win_pos:  i32,
	pair_sum: i32,
}

// Zero-float, zero-div 4-tap causal `sconv` induction with monotonic recency tie-break.
// Exact Pass III semantics: tap delta checks tokens[s - delta] == tokens[t].
sconv4_induction_predict :: proc "contextless" (
	tokens: []i32,
	tap_weights: [4]i32,
	recency_shift: uint,
) -> Induction_Result {
	if len(tokens) < 2 { return {-1, -1, 0} }
	t := len(tokens) - 1
	q_tok := tokens[t]
	best_s: i32 = -1
	best_sc: i32 = -1
	best_ps: i32 = 0
	for s in 1 ..< t {
		ps: i32 = 0
		for delta in 0 ..< 4 {
			tw := tap_weights[delta]
			if tw != 0 && s >= delta {
				if tokens[s - delta] == q_tok {
					ps += tw
				}
			}
		}
		if ps > 0 {
			sc := ps + (i32(s) >> recency_shift)
			if sc > best_sc {
				best_sc = sc
				best_s = i32(s)
				best_ps = ps
			}
		}
	}
	if best_s < 0 { return {-1, -1, 0} }
	return {tokens[best_s], best_s, best_ps}
}

// Multi-tap causal n-gram induction: tap k compares tokens[s - 1 - k] == tokens[t - k]
// to disambiguate contexts like [2, 5, 11, 3, 5, 14, 1, 2, 5] -> 11 (not 14)!
sconv4_ngram_predict :: proc "contextless" (
	tokens: []i32,
	tap_weights: [4]i32,
	recency_shift: uint,
) -> Induction_Result {
	if len(tokens) < 2 { return {-1, -1, 0} }
	t := len(tokens) - 1
	best_s: i32 = -1
	best_sc: i32 = -1
	best_ps: i32 = 0
	for s in 1 ..< t {
		ps: i32 = 0
		for k in 0 ..< 4 {
			tw := tap_weights[k]
			if tw != 0 && s >= k + 1 && t >= k {
				if tokens[s - 1 - k] == tokens[t - k] {
					ps += tw
				}
			}
		}
		if ps > 0 {
			sc := ps + (i32(s) >> recency_shift)
			if sc > best_sc {
				best_sc = sc
				best_s = i32(s)
				best_ps = ps
			}
		}
	}
	if best_s < 0 { return {-1, -1, 0} }
	return {tokens[best_s], best_s, best_ps}
}

// ============================================================================
// AT3-T2B: Depth-Gated + Belnap-Closed-Veto Nested Bracket Matching
// ============================================================================

Bracket_Pair :: struct {
	open_pos:  i32,
	close_pos: i32,
}

// Full 2x2 ablation support: (use_belnap_veto, use_depth_gate)
// seq entries: +1 for '(', -1 for ')'
// Returns matched pairs written into `out_pairs`, count, and unbalanced flag.
match_nested_brackets :: proc "contextless" (
	seq: []i32,
	use_belnap_veto: bool,
	use_depth_gate: bool,
	belnap_open_scratch: []u8,
	open_depth_scratch: []i32,
	out_pairs: []Bracket_Pair,
) -> (n_pairs: int, unbalanced: bool) {
	n := len(seq)
	for i in 0 ..< n {
		belnap_open_scratch[i] = BELNAP_UNKNOWN
		open_depth_scratch[i] = -1
	}
	cur_d: i32 = 0
	for t in 0 ..< n {
		if seq[t] == 1 {
			open_depth_scratch[t] = cur_d
			belnap_open_scratch[t] = BELNAP_TRUE
			cur_d += 1
		} else {
			if cur_d <= 0 {
				unbalanced = true
				continue
			}
			cur_d -= 1
			target_d := cur_d
			best_s := -1
			for s := t - 1; s >= 0; s -= 1 {
				if seq[s] != 1 { continue }
				if use_belnap_veto && belnap_open_scratch[s] == BELNAP_FALSE { continue }
				if use_depth_gate && open_depth_scratch[s] != target_d { continue }
				best_s = s
				break
			}
			if best_s >= 0 {
				if n_pairs < len(out_pairs) {
					out_pairs[n_pairs] = {i32(best_s), i32(t)}
				}
				n_pairs += 1
				if use_belnap_veto {
					belnap_open_scratch[best_s] = BELNAP_FALSE
				}
			}
		}
	}
	if cur_d != 0 { unbalanced = true }
	return n_pairs, unbalanced
}

// ============================================================================
// AT3-T3: Multi-Axis + 4-Quarter CONTESTED Detector & Exact Noise Discriminator
// ============================================================================

eval_law :: #force_inline proc "contextless" (law: Law_Atom_8, x0, x1: i32, ctx: u8) -> i32 {
	switch law.grammar {
	case GRAM_C0_HALFSPACE:
		xv := x0 if law.var_idx == 0 else x1
		cond := (xv < i32(law.lo)) if law.flag == 1 else (xv >= i32(law.lo))
		return (i32(law.m) * xv + i32(law.b)) if cond else 0
	case GRAM_C1_INTERVAL:
		xv := x0 if law.var_idx == 0 else x1
		return i32(law.b) if (xv >= i32(law.lo) && xv < i32(law.hi)) else 0
	case GRAM_C2_PARITY:
		xv := x0 if law.var_idx == 0 else x1
		par := u8(bits.count_ones(u32(ctx & law.mask)) & 1)
		return (i32(law.m) * xv + i32(law.b)) if (par == law.flag) else 0
	case GRAM_C3_BILINEAR:
		if x0 >= i32(law.lo) {
			return (i32(law.m) * x0 * x1) >> uint(law.flag & 7)
		}
		return 0
	}
	return 0
}

Subset_Eval :: struct {
	pass:  bool,
	d1:    i64,
	dmg:   i64,
	g_l1:  i64,
	n_act: i32,
}

eval_law_on_subset :: proc "contextless" (
	law: Law_Atom_8,
	xs0, xs1: []i32,
	ctxs: []u8,
	resid_E: []i32,
	idxs: []int,
) -> (ev: Subset_Eval) {
	agree: i64 = 0
	disagree: i64 = 0
	for i in idxs {
		g := eval_law(law, xs0[i], xs1[i], ctxs[i])
		if g == 0 { continue }
		ev.n_act += 1
		e := resid_E[i]
		ag := i64(iabs32(g))
		ae := i64(iabs32(e))
		an := i64(iabs32(e - g))
		ev.g_l1 += ag
		ev.d1 += ae - an
		if an > ae { ev.dmg += an - ae }
		if (e > 0 && g > 0) || (e < 0 && g < 0) {
			agree += 1
		} else if (e > 0 && g < 0) || (e < 0 && g > 0) {
			disagree += 1
		}
	}
	d_b := agree - disagree
	n64 := i64(ev.n_act)
	pure_tail := (ev.n_act >= 6) && (disagree == 0) && (agree == n64) && (ev.d1 == ev.g_l1)
	// 4-sigma binomial coherence + strict damage guard (d1 > 2 * dmg)
	stat_gate := (ev.n_act >= 6) &&
		((ev.d1 << 2) >= ev.g_l1) &&
		(d_b > 0) &&
		(d_b * d_b >= (n64 << 4)) &&
		(ev.d1 > (ev.dmg << 1))
	ev.pass = stat_gate || pure_tail
	return ev
}

Govern_Result :: struct {
	status:      u8,
	split_axis:  u8,
	law_mask:    u64,
	orig_l1:     i64,
	rem_l1:      i64,
	unaligned_q: i64, // residual L1 explained by oblique probe (0 on pure noise!)
}

// Upgraded Pass III Governance with REAL Noise-vs-Oblique Discriminator:
//   1. Global interleaved A/B split (strict conservation).
//   2. 4-quarter temporal split -> ST_CONTESTED_MULTI (>= 3 distinct governors).
//   3. 2-way axis-aligned splits (TEMPORAL, X0_SIGN, CTX_PAR) -> ST_CONTESTED_SPLIT.
//   4. Oblique/diagonal conflict probe (x0+x1>=0 vs <0, x0-x1>=0 vs <0):
//      - ONLY emits ST_CONTESTED_UNALIGNED when a diagonal partition produces two distinct
//        4-sigma laws explaining >= 50% of residual L1 (refusing to promote them globally!).
//      - Pure noise fails ALL probes -> emits ST_NO_GOVERNOR (0 false CONTESTED alarms!).
//   NOTE: laws + resid_E == orig_Y on EVERY sample in all branches.
govern_with_multi_split_audit :: proc "contextless" (
	bank: []Law_Atom_8,
	cand_ids: []int,
	xs0, xs1: []i32,
	ctxs: []u8,
	orig_Y: []i32,
	resid_E: []i32, // len == len(orig_Y)
) -> (res: Govern_Result) {
	n := len(orig_Y)
	for i in 0 ..< n {
		resid_E[i] = orig_Y[i]
		res.orig_l1 += i64(iabs32(orig_Y[i]))
	}
	if n == 0 || n > AL_OBS_MAX {
		res.status = ST_NO_GOVERNOR
		res.rem_l1 = res.orig_l1
		return res
	}

	idx_a: [AL_OBS_MAX]int
	idx_b: [AL_OBS_MAX]int
	na, nb := 0, 0
	for i in 0 ..< n {
		if (i & 1) == 0 { idx_a[na] = i; na += 1 } else { idx_b[nb] = i; nb += 1 }
	}

	// Step 1: Global single/pair coalition check
	active_mask: u64 = 0
	for _ in 0 ..< 2 {
		best_m := -1
		best_sc: i64 = 0
		for m in cand_ids {
			if ((active_mask >> uint(m)) & 1) != 0 { continue }
			ea := eval_law_on_subset(bank[m], xs0, xs1, ctxs, resid_E, idx_a[:na])
			if !ea.pass { continue }
			eb := eval_law_on_subset(bank[m], xs0, xs1, ctxs, resid_E, idx_b[:nb])
			if !eb.pass { continue }
			sc := (ea.d1 + eb.d1) - (ea.dmg + eb.dmg)
			if sc > best_sc { best_sc = sc; best_m = m }
		}
		if best_m < 0 { break }
		for i in 0 ..< n {
			resid_E[i] -= eval_law(bank[best_m], xs0[i], xs1[i], ctxs[i])
		}
		active_mask |= u64(1) << uint(best_m)
	}

	res.rem_l1 = 0
	for i in 0 ..< n { res.rem_l1 += i64(iabs32(resid_E[i])) }
	if active_mask != 0 && (res.rem_l1 << 2) <= res.orig_l1 {
		res.status = ST_GOVERNED_EXACT
		res.split_axis = SPLIT_NONE
		res.law_mask = active_mask
		return res
	}

	// Step 2: 4-quarter temporal split (detects 3-way / 4-way multi-regime shifts!)
	qsz := n >> 2
	q_idx: [AL_OBS_MAX]int
	uniq_q: u64 = 0
	q_gain: i64 = 0
	for q in 0 ..< 4 {
		lo := q * qsz
		hi := lo + qsz
		qn := 0
		for i in lo ..< hi { q_idx[qn] = i; qn += 1 }
		bm := -1
		bg: i64 = 0
		for m in cand_ids {
			ev := eval_law_on_subset(bank[m], xs0, xs1, ctxs, resid_E, q_idx[:qn])
			g := ev.d1 - ev.dmg
			if ev.pass && g > bg { bg = g; bm = m }
		}
		if bm >= 0 {
			uniq_q |= u64(1) << uint(bm)
			q_gain += bg
		}
	}
	if bits.count_ones(uniq_q) >= 3 && (q_gain << 1) >= res.rem_l1 {
		res.status = ST_CONTESTED_MULTI
		res.split_axis = SPLIT_QUARTER_4
		res.law_mask = uniq_q
		return res
	}

	// Helper to test a 2-way partition `(pL, pR)`
	best_split_pair :: proc "contextless" (
		bank: []Law_Atom_8,
		cand_ids: []int,
		xs0, xs1: []i32,
		ctxs: []u8,
		resid_E: []i32,
		pL, pR: []int,
	) -> (ok: bool, gain: i64, mask: u64) {
		bL, bR := -1, -1
		gL, gR: i64 = 0, 0
		for m in cand_ids {
			e1 := eval_law_on_subset(bank[m], xs0, xs1, ctxs, resid_E, pL)
			v1 := e1.d1 - e1.dmg
			if e1.pass && v1 > gL { gL = v1; bL = m }
			e2 := eval_law_on_subset(bank[m], xs0, xs1, ctxs, resid_E, pR)
			v2 := e2.d1 - e2.dmg
			if e2.pass && v2 > gR { gR = v2; bR = m }
		}
		if bL >= 0 && bR >= 0 && bL != bR {
			return true, gL + gR, (u64(1) << uint(bL)) | (u64(1) << uint(bR))
		}
		return false, 0, 0
	}

	// Step 3: 2-way axis-aligned splits (TEMPORAL, X0_SIGN, CTX_PAR)
	pL: [AL_OBS_MAX]int
	pR: [AL_OBS_MAX]int
	half := n >> 1
	best_ax := SPLIT_NONE
	best_mask: u64 = 0
	best_gain: i64 = 0

	// 3a. TEMPORAL
	nL, nR := 0, 0
	for i in 0 ..< n {
		if i < half { pL[nL] = i; nL += 1 } else { pR[nR] = i; nR += 1 }
	}
	if ok, g, mk := best_split_pair(bank, cand_ids, xs0, xs1, ctxs, resid_E, pL[:nL], pR[:nR]); ok && g > best_gain {
		best_gain = g; best_ax = SPLIT_TEMPORAL; best_mask = mk
	}
	// 3b. X0_SIGN
	nL, nR = 0, 0
	for i in 0 ..< n {
		if xs0[i] < 0 { pL[nL] = i; nL += 1 } else { pR[nR] = i; nR += 1 }
	}
	if ok, g, mk := best_split_pair(bank, cand_ids, xs0, xs1, ctxs, resid_E, pL[:nL], pR[:nR]); ok && g > best_gain {
		best_gain = g; best_ax = SPLIT_X0_SIGN; best_mask = mk
	}
	// 3c. CTX_PAR
	nL, nR = 0, 0
	for i in 0 ..< n {
		if (ctxs[i] & 1) == 0 { pL[nL] = i; nL += 1 } else { pR[nR] = i; nR += 1 }
	}
	if ok, g, mk := best_split_pair(bank, cand_ids, xs0, xs1, ctxs, resid_E, pL[:nL], pR[:nR]); ok && g > best_gain {
		best_gain = g; best_ax = SPLIT_CTX_PAR; best_mask = mk
	}
	if best_ax != SPLIT_NONE && (best_gain << 1) >= res.rem_l1 {
		res.status = ST_CONTESTED_SPLIT
		res.split_axis = best_ax
		res.law_mask = best_mask
		return res
	}

	// Step 4: REAL diagonal/oblique conflict probe (distinguishes oblique hidden regimes from PURE NOISE!)
	// Never promotes a global law; only flags ST_CONTESTED_UNALIGNED if a diagonal split passes 4-sigma on both halves!
	oblique_gain: i64 = 0
	// Probe x0 + x1 < 0 vs >= 0
	nL, nR = 0, 0
	for i in 0 ..< n {
		if (xs0[i] + xs1[i]) < 0 { pL[nL] = i; nL += 1 } else { pR[nR] = i; nR += 1 }
	}
	if ok, g, _ := best_split_pair(bank, cand_ids, xs0, xs1, ctxs, resid_E, pL[:nL], pR[:nR]); ok && g > oblique_gain {
		oblique_gain = g
	}
	// Probe x0 - x1 < 0 vs >= 0
	nL, nR = 0, 0
	for i in 0 ..< n {
		if (xs0[i] - xs1[i]) < 0 { pL[nL] = i; nL += 1 } else { pR[nR] = i; nR += 1 }
	}
	if ok, g, _ := best_split_pair(bank, cand_ids, xs0, xs1, ctxs, resid_E, pL[:nL], pR[:nR]); ok && g > oblique_gain {
		oblique_gain = g
	}
	res.unaligned_q = oblique_gain
	if active_mask == 0 && oblique_gain > 0 && (oblique_gain << 1) >= res.rem_l1 {
		res.status = ST_CONTESTED_UNALIGNED
		res.split_axis = SPLIT_UNALIGNED
		res.law_mask = 0
		return res
	}

	res.status = ST_NO_GOVERNOR
	res.split_axis = SPLIT_NONE
	res.law_mask = active_mask
	return res
}

// ============================================================================
// AT3-T4: 512-Law Folded Screening (DoSA++ [L,G,L,G]) & Cryostasis Latch
// ============================================================================

exact_multihead_key_score :: proc "contextless" (
	q_heads: []i32, // [H * D]
	w_heads: []i32, // [H]
	kv: []i32,      // [D]
	H, D: int,
) -> (tot: i64, amask: u32) {
	for h in 0 ..< H {
		qoff := h * D
		dot: i64 = 0
		for d in 0 ..< D {
			dot += i64(q_heads[qoff + d]) * i64(kv[d])
		}
		if dot > 0 {
			amask |= u32(1) << uint(h)
			tot += i64(w_heads[h]) * dot
		}
	}
	return tot, amask
}

fold_query_checked :: proc "contextless" (
	q_heads: []i32, // [H * D]
	w_heads: []i32, // [H]
	probes: []i32,  // [n_probes * D]
	n_probes, H, D: int,
	q_fold_out: []i64, // [D]
) -> u8 {
	counts: [AL_NUM_HEADS]i64
	for p in 0 ..< n_probes {
		poff := p * D
		_, am := exact_multihead_key_score(q_heads, w_heads, probes[poff : poff + D], H, D)
		for h in 0 ..< H {
			if ((am >> uint(h)) & 1) != 0 { counts[h] += 1 }
		}
	}
	for d in 0 ..< D { q_fold_out[d] = 0 }
	for h in 0 ..< H {
		coeff := i64(w_heads[h]) * counts[h]
		if coeff != 0 {
			qoff := h * D
			for d in 0 ..< D {
				q_fold_out[d] += coeff * i64(q_heads[qoff + d])
				if iabs64(q_fold_out[d]) > AL_SAFE_FOLD_CEIL {
					for z in 0 ..< D { q_fold_out[z] = 0 }
					return ST_REFUSED_OVERFLOW
				}
			}
		}
	}
	return ST_GOVERNED_EXACT
}

dot_i64_i32 :: #force_inline proc "contextless" (a: []i64, b: []i32) -> i64 {
	s: i64 = 0
	for i in 0 ..< len(a) { s += a[i] * i64(b[i]) }
	return s
}

// Deterministic descending-score, ascending-index top-k insertion
topk_insert :: proc "contextless" (scores: []i64, ids: []int, k: int, sc: i64, id: int) {
	if ids[k - 1] >= 0 && (sc < scores[k - 1] || (sc == scores[k - 1] && id >= ids[k - 1])) {
		return
	}
	pos := k - 1
	for pos > 0 {
		ps := scores[pos - 1]
		pi := ids[pos - 1]
		if pi >= 0 && (ps > sc || (ps == sc && pi < id)) { break }
		scores[pos] = ps
		ids[pos] = pi
		pos -= 1
	}
	scores[pos] = sc
	ids[pos] = id
}

Cryo_Step_Out :: struct {
	frozen:         bool,
	locked_law_id:  i32,
	suspicion_u4:   u8,
	confirm_streak: u8,
	pred_used:      i32, // EXACT law prediction used to compute residual_e (pred_used + residual_e == obs_y ALWAYS!)
	residual_e:     i32,
	scans_used:     u32,
}

// Hardened Cryostasis-Latched Conservative Attention (4-bit suspicion + freeze_streak confirmation)
cryo_attention_tick :: proc "contextless" (
	frozen: bool,
	locked_law_id: i32,
	suspicion_u4: u8,
	confirm_streak: u8,
	thaw_thresh: u8,
	freeze_streak: u8,
	bank: []Law_Atom_8,
	shortlist_ids: []int,
	x0, x1: i32,
	ctx: u8,
	obs_y: i32,
	noise_tol: i32,
) -> (o: Cryo_Step_Out) {
	if frozen && locked_law_id >= 0 {
		pred := eval_law(bank[locked_law_id], x0, x1, ctx)
		err := obs_y - pred
		if iabs32(err) <= noise_tol {
			ns := suspicion_u4 - 1 if suspicion_u4 > 0 else 0
			return {true, locked_law_id, ns, 0, pred, err, 0}
		}
		ns := suspicion_u4 + 1 if suspicion_u4 < 15 else 15
		if ns >= thaw_thresh {
			return {false, -1, 0, 0, pred, err, 0}
		}
		return {true, locked_law_id, ns, 0, pred, err, 0}
	}

	// THAWED: verify tentative candidate first if present (1 bank scan)
	if locked_law_id >= 0 {
		p_prev := eval_law(bank[locked_law_id], x0, x1, ctx)
		err := obs_y - p_prev
		if iabs32(err) <= noise_tol {
			nc := confirm_streak + 1 if confirm_streak < 255 else 255
			return {(nc >= freeze_streak), locked_law_id, 0, nc, p_prev, err, 1}
		}
	}

	// Scan shortlist for matching governor (1 bank scan)
	best_id: i32 = -1
	best_err: i32 = max(i32)
	for m in shortlist_ids {
		p := eval_law(bank[m], x0, x1, ctx)
		ae := iabs32(obs_y - p)
		if ae < best_err {
			best_err = ae
			best_id = i32(m)
		}
	}
	if best_id >= 0 && best_err <= noise_tol {
		pred_new := eval_law(bank[best_id], x0, x1, ctx)
		return {(1 >= freeze_streak), best_id, 0, 1, pred_new, obs_y - pred_new, 1}
	}
	return {false, -1, 0, 0, 0, obs_y, 1}
}

// ============================================================================
// AT3-T5: Band-Potency OV Ablation & 4-Valued Belnap Non-Interference
// ============================================================================

ov_band_ablation_sum :: proc "contextless" (
	pair_scores: []i32,
	ov_values: []i32,
	drop_mask: u64,
) -> (out_v: i64) {
	for i in 0 ..< len(pair_scores) {
		if ((drop_mask >> uint(i)) & 1) == 0 {
			out_v += i64(pair_scores[i]) * i64(ov_values[i])
		}
	}
	return out_v
}

// Strictly ignores BELNAP_FALSE hypotheses; returns ST_REFUSED_VETOED if none remain!
belnap_select_winner :: proc "contextless" (scores: []i32, belnap_state: []u8) -> (status: u8, winner: i32) {
	best_i: i32 = -1
	best_sc: i32 = min(i32)
	for i in 0 ..< len(scores) {
		if belnap_state[i] == BELNAP_FALSE { continue }
		if best_i < 0 || scores[i] > best_sc {
			best_sc = scores[i]
			best_i = i32(i)
		}
	}
	if best_i < 0 { return ST_REFUSED_VETOED, -1 }
	return ST_GOVERNED_EXACT, best_i
}
