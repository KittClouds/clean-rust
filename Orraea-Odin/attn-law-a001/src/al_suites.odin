package attn_law

// ============================================================================
// Complete Pass III Torture Suite + Multi-Seed Adversarial Benchmarks
// Runs AT3-T1..AT3-T5, pure-noise controls, 2x2 bracket ablation,
// 512-law [L,G,L,G] screening + writer-tau violation check,
// 64-seed Cryostasis streaming, and cbwa-v2 Cold-H crystal seal!
// Zero floats, zero `do`, zero division/modulo operators.
// ============================================================================

AT3_T1_Summary :: struct {
	dense_monopolist_killed:   bool,
	sym_silent_credit:         i64,
	asym_silent_credit:        i64,
	asym_excit_credit:         i64,
	asym_net_adv:              i64,
	asym_abs_adv:              i64,
	self_derived_inhib_match:  bool,
	dense_inhib_fp_killed:     bool,
	dense_inhib_fp_silent:     i64,
}

AT3_T2_Summary :: struct {
	unigram_pred:        i32,
	unigram_pos:         i32,
	unigram_pair_sum:    i32,
	bigram_pred:         i32,
	bigram_pos:          i32,
	no_match_pred:       i32,
	br_flat_hits:        int,
	br_belnap_only_hits: int,
	br_depth_only_hits:  int,
	br_both_hits:        int,
	br_total_pairs:      int,
	depth6_both_hits:    int,
	depth6_total_pairs:  int,
	unbal_flagged:       bool,
}

AT3_T3_Summary :: struct {
	noisy_status:           u8,
	noisy_axis:             u8,
	noisy_mask:             u64,
	multi_status:           u8,
	multi_axis:             u8,
	multi_mask:             u64,
	oblique_status:         u8,
	oblique_axis:           u8,
	oblique_conserved_100:  bool,
	noise_status:           u8,
	noise_64_false_gov:     int,
	noise_64_false_contest: int,
	noisy_64_exact:         int,
	multi_64_exact:         int,
	oblique_64_unaligned:   int,
	drift_total:            int,
}

AT3_T4_Summary :: struct {
	eq7_mismatches:           int,
	base_lglg_targets_6:      int, // baseline Pass III [L,G,L,G] alone on seed 20261224
	base_lglg_64_hits_384:    int, // baseline Pass III [L,G,L,G] across 64 seeds (out of 384)
	norm_lglg_64_hits_384:    int, // hillclimbed [L,G,L,G]+L1_norm across 64 seeds (out of 384)
	targets_in_shortlist:     int, // hillclimbed shortlist used for 300-tick Cryo stream
	writer_tau_drops_count:   int,
	overflow_guard_status:    u8,
	// Seed 20261224 headline (300 ticks, 6 regimes, six 2-tick glitches)
	cryo_hits_300:            int,
	cryo_scans_300:           int,
	cryo_glitch_surv_12:      int,
	stateless_hits_300:       int,
	stateless_scans_300:      int,
	stateless_glitch_surv_12: int,
	streak1_hits_300:         int,
	streak1_scans_300:        int,
	// 3-tick burst glitch trade-off (honest boundary: thaw_thresh=3 breaks on 3-tick burst!)
	cryo_3tick_burst_surv:   int,
	cryo_3tick_burst_total:   int,
	// 64-seed streaming statistics
	cryo_64_hits_sum:         int,
	cryo_64_scans_sum:        int,
	cryo_64_glitch_sum:       int,
	stateless_64_hits_sum:    int,
	stateless_64_scans_sum:   int,
	stateless_64_glitch_sum:  int,
	cryo_64_drift:            int,
	cbwa_ok:                  bool,
	cbwa_bytes:               u64,
	cbwa_sha256:              [32]u8,
}

AT3_T5_Summary :: struct {
	drop_weak_err:      i64,
	drop_strong_err:    i64,
	rand64_weak_sum:    i64,
	rand64_strong_sum:  i64,
	belnap_noninterf:   bool,
	belnap_veto_refuse: bool,
}

AT3_Full_Report :: struct {
	t1:       AT3_T1_Summary,
	t2:       AT3_T2_Summary,
	t3:       AT3_T3_Summary,
	t4:       AT3_T4_Summary,
	t5:       AT3_T5_Summary,
	cryo_end: Attn_Law_Cryo_State_64,
	receipts: [8]Attn_Law_Receipt_64,
	final_root: u64,
}

run_at3_t1 :: proc() -> AT3_T1_Summary {
	T :: 64
	M :: 8
	S_T :: 21
	zK: [T * M]i32
	for p in 0 ..< T {
		if (p & 7) != 0 { zK[p * M + 0] = 3 if p == S_T else 2 } // 87.5% dense excitatory monopolist
		if p == 4 || p == S_T || p == 39 || p == 55 { zK[p * M + 1] = 4 } // 6.25% sparse excitatory
		if p != S_T && (p & 7) < 5 { zK[p * M + 2] = 2 } // 62.5% inhibitory exclusion (SILENT at S_T!)
		if (p & 15) != 0 { zK[p * M + 3] = 2 } // 93.75% dense inhibitory false-positive!
	}
	zQ := [M]i32{2, 3, 2, 2, 0, 0, 0, 0}
	Mm: [M * M]i32
	Mm[0 * M + 0] = 20
	Mm[1 * M + 1] = 5
	Mm[2 * M + 2] = -3
	Mm[3 * M + 3] = -3

	derived := derive_inhibitory_mask(Mm[:], M)
	expected_inhib := (u64(1) << 2) | (u64(1) << 3)
	scratch: [M]i64

	// Symmetric cap (<= 1/8 for all)
	sym_mask := asymmetric_rate_cap_mask(zK[:], T, M, 0, 3, 1, 3)
	zQ_sym: [M]i32
	for a in 0 ..< M { zQ_sym[a] = zQ[a] if ((sym_mask >> uint(a)) & 1) != 0 else 0 }
	pa_sym := centered_signed_pair_audit(zQ_sym[:], zK[:], T, M, Mm[:], S_T, scratch[:])

	// Asymmetric cap (excitatory <= 1/8, inhibitory <= 3/4) using self-derived inhibitory mask!
	asym_mask := asymmetric_rate_cap_mask(zK[:], T, M, derived, 3, 3, 2)
	zQ_asym: [M]i32
	for a in 0 ..< M { zQ_asym[a] = zQ[a] if ((asym_mask >> uint(a)) & 1) != 0 else 0 }
	pa_asym := centered_signed_pair_audit(zQ_asym[:], zK[:], T, M, Mm[:], S_T, scratch[:])

	// Isolate neuron 3 alone (93.75% dense inhibitory) after cap
	zQ_fp: [M]i32
	zQ_fp[3] = zQ[3] if ((asym_mask >> 3) & 1) != 0 else 0
	pa_fp := centered_signed_pair_audit(zQ_fp[:], zK[:], T, M, Mm[:], S_T, scratch[:])

	return {
		dense_monopolist_killed  = ((asym_mask >> 0) & 1) == 0,
		sym_silent_credit        = pa_sym.silent_adv,
		asym_silent_credit       = pa_asym.silent_adv,
		asym_excit_credit        = pa_asym.excit_adv,
		asym_net_adv             = pa_asym.net_adv,
		asym_abs_adv             = pa_asym.abs_adv,
		self_derived_inhib_match = (derived == expected_inhib),
		dense_inhib_fp_killed    = ((asym_mask >> 3) & 1) == 0,
		dense_inhib_fp_silent    = pa_fp.silent_adv,
	}
}

count_exact_pairs :: proc "contextless" (got: []Bracket_Pair, truth: []Bracket_Pair) -> int {
	hits := 0
	for g in got {
		for tr in truth {
			if g.open_pos == tr.open_pos && g.close_pos == tr.close_pos {
				hits += 1
				break
			}
		}
	}
	return hits
}

run_at3_t2 :: proc() -> AT3_T2_Summary {
	toks := [10]i32{1, 7, 9, 4, 2, 7, 12, 5, 3, 7}
	uni := sconv4_induction_predict(toks[:], {0, 8, 0, 0}, 0)

	// Bigram disambiguation: [2, 5, 11, 3, 5, 14, 1, 2, 5] -> unigram `5` favors stale-less 14,
	// multi-tap {4,8,0,0} matches `2,5` at s=2 -> predicts 11!
	btoks := [9]i32{2, 5, 11, 3, 5, 14, 1, 2, 5}
	bi := sconv4_ngram_predict(btoks[:], {4, 8, 0, 0}, 4)

	// No-match abstention
	ntoks := [5]i32{1, 2, 3, 4, 9}
	nm := sconv4_induction_predict(ntoks[:], {0, 8, 0, 0}, 0)

	// Depth-4 nested brackets: ((()())(()))
	br4 := [12]i32{1, 1, 1, -1, 1, -1, -1, 1, 1, -1, -1, -1}
	tr4 := [6]Bracket_Pair{{2,3},{4,5},{1,6},{8,9},{7,10},{0,11}}
	bo: [16]u8; od: [16]i32; outp: [16]Bracket_Pair

	n0, _ := match_nested_brackets(br4[:], false, false, bo[:], od[:], outp[:])
	h0 := count_exact_pairs(outp[:n0], tr4[:])
	n1, _ := match_nested_brackets(br4[:], true, false, bo[:], od[:], outp[:])
	h1 := count_exact_pairs(outp[:n1], tr4[:])
	n2, _ := match_nested_brackets(br4[:], false, true, bo[:], od[:], outp[:])
	h2 := count_exact_pairs(outp[:n2], tr4[:])
	n3, _ := match_nested_brackets(br4[:], true, true, bo[:], od[:], outp[:])
	h3 := count_exact_pairs(outp[:n3], tr4[:])

	// Depth-6 nested brackets: (((((()())))))
	br6 := [14]i32{1, 1, 1, 1, 1, 1, -1, 1, -1, -1, -1, -1, -1, -1}
	tr6 := [7]Bracket_Pair{{5,6},{7,8},{4,9},{3,10},{2,11},{1,12},{0,13}}
	n6, _ := match_nested_brackets(br6[:], true, true, bo[:], od[:], outp[:])
	h6 := count_exact_pairs(outp[:n6], tr6[:])

	// Unbalanced extra ')'
	bru := [4]i32{1, -1, -1, 1}
	_, unb := match_nested_brackets(bru[:], true, true, bo[:], od[:], outp[:])

	return {
		unigram_pred        = uni.pred_tok,
		unigram_pos         = uni.win_pos,
		unigram_pair_sum    = uni.pair_sum,
		bigram_pred         = bi.pred_tok,
		bigram_pos          = bi.win_pos,
		no_match_pred       = nm.pred_tok,
		br_flat_hits        = h0,
		br_belnap_only_hits = h1,
		br_depth_only_hits  = h2,
		br_both_hits        = h3,
		br_total_pairs      = len(tr4),
		depth6_both_hits    = h6,
		depth6_total_pairs  = len(tr6),
		unbal_flagged       = unb,
	}
}

check_conserved_obs :: proc "contextless" (
	bank: []Law_Atom_8,
	law_mask: u64,
	xs0, xs1: []i32,
	ctxs: []u8,
	orig_Y, resid_E: []i32,
) -> int {
	bad := 0
	for i in 0 ..< len(orig_Y) {
		pred: i32 = 0
		for m in 0 ..< len(bank) {
			if ((law_mask >> uint(m)) & 1) != 0 {
				pred += eval_law(bank[m], xs0[i], xs1[i], ctxs[i])
			}
		}
		if pred + resid_E[i] != orig_Y[i] { bad += 1 }
	}
	return bad
}

run_at3_t3 :: proc() -> (s: AT3_T3_Summary) {
	N :: 96
	cbank := [3]Law_Atom_8{
		{grammar = GRAM_C0_HALFSPACE, var_idx = 0, flag = 0, lo = -8, m = 4, b = 0},
		{grammar = GRAM_C0_HALFSPACE, var_idx = 0, flag = 0, lo = -8, m = -4, b = 0},
		{grammar = GRAM_C2_PARITY,    var_idx = 0, flag = 1, mask = 0b1011, m = 0, b = 14},
	}
	cids := [3]int{0, 1, 2}
	xs0: [N]i32; xs1: [N]i32; ctxs: [N]u8
	yv: [N]i32; ev: [N]i32

	// Multi-seed sweep (64 seeds) + seed 0 headline!
	for seed in 0 ..< 64 {
		rng := Rng{s = u64(0xA300_0001) + u64(seed) * 101}
		for i in 0 ..< N {
			xs0[i] = rng_range(&rng, -8, 8)
			xs1[i] = rng_range(&rng, -8, 8)
			ctxs[i] = u8(rng_below(&rng, 16))
		}
		// Case A: Noisy 2-way temporal split
		for i in 0 ..< N {
			base := eval_law(cbank[0 if i < 48 else 1], xs0[i], xs1[i], ctxs[i])
			noise := (i32(-40) if rng_below(&rng, 2) == 0 else i32(40)) if rng_below(&rng, 10) == 0 else rng_range(&rng, -2, 2)
			yv[i] = base + noise
		}
		ra := govern_with_multi_split_audit(cbank[:], cids[:], xs0[:], xs1[:], ctxs[:], yv[:], ev[:])
		if seed == 0 { s.noisy_status = ra.status; s.noisy_axis = ra.split_axis; s.noisy_mask = ra.law_mask }
		if ra.status == ST_CONTESTED_SPLIT && ra.split_axis == SPLIT_TEMPORAL && ra.law_mask == 0b011 { s.noisy_64_exact += 1 }
		if ra.status == ST_GOVERNED_EXACT { s.drift_total += check_conserved_obs(cbank[:], ra.law_mask, xs0[:], xs1[:], ctxs[:], yv[:], ev[:]) }
		else { s.drift_total += check_conserved_obs(cbank[:], 0, xs0[:], xs1[:], ctxs[:], yv[:], ev[:]) }

		// Case B: 3-way multi-regime temporal split
		for i in 0 ..< N {
			idx := 0 if i < 24 else (1 if i < 48 else 2)
			yv[i] = eval_law(cbank[idx], xs0[i], xs1[i], ctxs[i])
		}
		rb := govern_with_multi_split_audit(cbank[:], cids[:], xs0[:], xs1[:], ctxs[:], yv[:], ev[:])
		if seed == 0 { s.multi_status = rb.status; s.multi_axis = rb.split_axis; s.multi_mask = rb.law_mask }
		if rb.status == ST_CONTESTED_MULTI && rb.split_axis == SPLIT_QUARTER_4 && rb.law_mask == 0b111 { s.multi_64_exact += 1 }
		if rb.status != ST_GOVERNED_EXACT { s.drift_total += check_conserved_obs(cbank[:], 0, xs0[:], xs1[:], ctxs[:], yv[:], ev[:]) }

		// Case C: Oblique hidden split (x0 + x1 >= 0 -> L0, < 0 -> L1)
		for i in 0 ..< N {
			yv[i] = eval_law(cbank[0 if (xs0[i] + xs1[i] >= 0) else 1], xs0[i], xs1[i], ctxs[i])
		}
		rc := govern_with_multi_split_audit(cbank[:], cids[:], xs0[:], xs1[:], ctxs[:], yv[:], ev[:])
		if seed == 0 {
			s.oblique_status = rc.status
			s.oblique_axis = rc.split_axis
			s.oblique_conserved_100 = (check_conserved_obs(cbank[:], 0, xs0[:], xs1[:], ctxs[:], yv[:], ev[:]) == 0)
		}
		if rc.status == ST_CONTESTED_UNALIGNED && rc.split_axis == SPLIT_UNALIGNED { s.oblique_64_unaligned += 1 }
		if rc.status != ST_GOVERNED_EXACT { s.drift_total += check_conserved_obs(cbank[:], 0, xs0[:], xs1[:], ctxs[:], yv[:], ev[:]) }

		// Case D: Pure noise negative control (must return ST_NO_GOVERNOR, NOT ST_CONTESTED_UNALIGNED!)
		for i in 0 ..< N { yv[i] = rng_range(&rng, -15, 15) }
		rd := govern_with_multi_split_audit(cbank[:], cids[:], xs0[:], xs1[:], ctxs[:], yv[:], ev[:])
		if seed == 0 { s.noise_status = rd.status }
		if rd.status == ST_GOVERNED_EXACT { s.noise_64_false_gov += 1 }
		if rd.status == ST_CONTESTED_SPLIT || rd.status == ST_CONTESTED_MULTI || rd.status == ST_CONTESTED_UNALIGNED {
			s.noise_64_false_contest += 1
		}
		if rd.status != ST_GOVERNED_EXACT { s.drift_total += check_conserved_obs(cbank[:], 0, xs0[:], xs1[:], ctxs[:], yv[:], ev[:]) }
	}
	return s
}

in_int_slice :: #force_inline proc "contextless" (s: []int, v: int) -> bool {
	for x in s { if x == v { return true } }
	return false
}

run_at3_t4 :: proc() -> (s: AT3_T4_Summary, cryo_end: Attn_Law_Cryo_State_64) {
	rng := Rng{s = 20261224}

	// ---- Part 1: 512-Law Bank 4-Query Causal [L,G,L,G] DoSA++ Screening ----
	base_q: [AL_NUM_HEADS * AL_HEAD_DIM]i32
	w_h: [AL_NUM_HEADS]i32
	for h in 0 ..< AL_NUM_HEADS {
		w_h[h] = 2
		blk := (h >> 2) * 2
		base_q[h * AL_HEAD_DIM + blk] = 4 if (h & 1) == 0 else -4
		base_q[h * AL_HEAD_DIM + blk + 1] = 4 if ((h >> 1) & 1) == 0 else -4
	}
	q_grp: [AL_NUM_QUERIES][AL_NUM_HEADS * AL_HEAD_DIM]i32
	for r in 0 ..< AL_NUM_QUERIES {
		for h in 0 ..< AL_NUM_HEADS {
			for d in 0 ..< AL_HEAD_DIM {
				noise: i32 = 0
				if (d >> 1) == (h >> 2) {
					noise = rng_range(&rng, -1, 1)
				}
				q_grp[r][h * AL_HEAD_DIM + d] = base_q[h * AL_HEAD_DIM + d] + noise
			}
		}
	}
	keys512: [AL_BANK_SIZE * AL_HEAD_DIM]i32
	for i in 0 ..< len(keys512) { keys512[i] = rng_range(&rng, -5, 5) }
	plant_ids := [6]int{10, 74, 138, 202, 266, 330}
	for lid, idx_p in plant_ids {
		blk := idx_p & 3
		amp: i32 = 28 if blk == 1 else 22
		keys512[lid * AL_HEAD_DIM + blk * 2] = amp
		keys512[lid * AL_HEAD_DIM + blk * 2 + 1] = amp
	}

	seeds512: [32]int
	for i in 0 ..< 32 { seeds512[i] = 1 + i * 16 }

	ex512: [AL_NUM_QUERIES][AL_BANK_SIZE]i64
	B512: [AL_NUM_QUERIES][AL_TOP_K]int
	tau512: [AL_NUM_QUERIES]i64
	for r in 0 ..< AL_NUM_QUERIES {
		for i in 0 ..< AL_BANK_SIZE {
			tot, _ := exact_multihead_key_score(q_grp[r][:], w_h[:], keys512[i * AL_HEAD_DIM : (i + 1) * AL_HEAD_DIM], AL_NUM_HEADS, AL_HEAD_DIM)
			ex512[r][i] = tot
		}
		tsc: [AL_TOP_K]i64
		tid: [AL_TOP_K]int
		for &id in tid { id = -1 }
		for si in seeds512 { topk_insert(tsc[:], tid[:], AL_TOP_K, ex512[r][si], si) }
		B512[r] = tid
		tau512[r] = tsc[AL_TOP_K - 1]
	}

	// Build causal [L, G, L, G] proposals
	props: [AL_NUM_QUERIES][AL_CAND_MAX]int
	q_fold: [AL_HEAD_DIM]i64
	probes_buf: [8 * AL_HEAD_DIM]i32
	for r in 0 ..< AL_NUM_QUERIES {
		is_local := (r & 1) == 0
		cand_sc: [AL_BANK_SIZE]i64
		if !is_local {
			// Global screen (64 strided probes -> top 8)
			pt_sc: [8]i64; pt_id: [8]int
			for &id in pt_id { id = -1 }
			for i := 0; i < AL_BANK_SIZE; i += 8 {
				topk_insert(pt_sc[:], pt_id[:], 8, ex512[r][i], i)
			}
			for pi in 0 ..< 8 {
				id := pt_id[pi]
				for d in 0 ..< AL_HEAD_DIM { probes_buf[pi * AL_HEAD_DIM + d] = keys512[id * AL_HEAD_DIM + d] }
			}
			st := fold_query_checked(q_grp[r][:], w_h[:], probes_buf[:], 8, AL_NUM_HEADS, AL_HEAD_DIM, q_fold[:])
			if st == ST_GOVERNED_EXACT {
				for i in 0 ..< AL_BANK_SIZE {
					cand_sc[i] = dot_i64_i32(q_fold[:], keys512[i * AL_HEAD_DIM : (i + 1) * AL_HEAD_DIM])
				}
			}
		} else {
			// Local segment screen (8 segments x 64 laws -> 16 probes -> top 4 per seg)
			for seg in 0 ..< AL_NUM_SEGS {
				lo := seg << 6
				hi := lo + AL_SEG_SIZE
				pt_sc: [4]i64; pt_id: [4]int
				for &id in pt_id { id = -1 }
				for i := lo; i < hi; i += 4 {
					topk_insert(pt_sc[:], pt_id[:], 4, ex512[r][i], i)
				}
				for pi in 0 ..< 4 {
					id := pt_id[pi]
					for d in 0 ..< AL_HEAD_DIM { probes_buf[pi * AL_HEAD_DIM + d] = keys512[id * AL_HEAD_DIM + d] }
				}
				st := fold_query_checked(q_grp[r][:], w_h[:], probes_buf[:4 * AL_HEAD_DIM], 4, AL_NUM_HEADS, AL_HEAD_DIM, q_fold[:])
				if st == ST_GOVERNED_EXACT {
					for i in lo ..< hi {
						cand_sc[i] = dot_i64_i32(q_fold[:], keys512[i * AL_HEAD_DIM : (i + 1) * AL_HEAD_DIM])
					}
				}
			}
		}
		csc: [AL_CAND_MAX]i64; cid: [AL_CAND_MAX]int
		for &id in cid { id = -1 }
		for i in 0 ..< AL_BANK_SIZE {
			if in_int_slice(seeds512[:], i) { continue }
			topk_insert(csc[:], cid[:], AL_CAND_MAX, cand_sc[i], i)
		}
		props[r] = cid
	}

	// Exact Eq. 7 verification across all 4 causal queries (BOTH baseline LGLG and hillclimbed LGLG+L1_norm!)
	// First compute query-independent O(D) L1-norm top-32 proposal channel (fixes opposite-sign head cancellation!)
	l1_sc: [AL_CAND_MAX]i64; l1_id: [AL_CAND_MAX]int
	for &id in l1_id { id = -1 }
	for i in 0 ..< AL_BANK_SIZE {
		if in_int_slice(seeds512[:], i) { continue }
		n1: i64 = 0
		for d in 0 ..< AL_HEAD_DIM { n1 += i64(iabs32(keys512[i * AL_HEAD_DIM + d])) }
		topk_insert(l1_sc[:], l1_id[:], AL_CAND_MAX, n1, i)
	}

	shortlist_base: [AL_TOP_K]int
	shortlist_final: [AL_TOP_K]int
	for r in 0 ..< AL_NUM_QUERIES {
		// Gather Cr_base = union_{t <= r} props[t]
		cr_base: [AL_BANK_SIZE]bool
		cr_plus: [AL_BANK_SIZE]bool
		for t in 0 ..= r {
			for id in props[t] {
				if id >= 0 { cr_base[id] = true; cr_plus[id] = true }
			}
		}
		for id in l1_id { if id >= 0 { cr_plus[id] = true } }
		// Path A: pruned by reader's own tau_r (over hillclimbed Cr_plus)
		sc_a: [AL_TOP_K]i64; id_a: [AL_TOP_K]int
		for &id in id_a { id = -1 }
		for si in B512[r] { topk_insert(sc_a[:], id_a[:], AL_TOP_K, ex512[r][si], si) }
		for i in 0 ..< AL_BANK_SIZE {
			if !cr_plus[i] { continue }
			if ex512[r][i] >= tau512[r] && !in_int_slice(B512[r][:], i) {
				topk_insert(sc_a[:], id_a[:], AL_TOP_K, ex512[r][i], i)
			}
		}
		// Path B: full unpruned seed U Cr_plus
		sc_b: [AL_TOP_K]i64; id_b: [AL_TOP_K]int
		for &id in id_b { id = -1 }
		for si in seeds512 { topk_insert(sc_b[:], id_b[:], AL_TOP_K, ex512[r][si], si) }
		for i in 0 ..< AL_BANK_SIZE {
			if cr_plus[i] && !in_int_slice(seeds512[:], i) {
				topk_insert(sc_b[:], id_b[:], AL_TOP_K, ex512[r][i], i)
			}
		}
		for k in 0 ..< AL_TOP_K {
			if id_a[k] != id_b[k] { s.eq7_mismatches += 1 }
		}
		if r == AL_NUM_QUERIES - 1 {
			shortlist_final = id_a
			// Also compute baseline [L,G,L,G] alone shortlist for honest comparison!
			sc_bs: [AL_TOP_K]i64; id_bs: [AL_TOP_K]int
			for &id in id_bs { id = -1 }
			for si in seeds512 { topk_insert(sc_bs[:], id_bs[:], AL_TOP_K, ex512[r][si], si) }
			for i in 0 ..< AL_BANK_SIZE {
				if cr_base[i] && !in_int_slice(seeds512[:], i) {
					topk_insert(sc_bs[:], id_bs[:], AL_TOP_K, ex512[r][i], i)
				}
			}
			shortlist_base = id_bs
		}
	}
	for pid in plant_ids {
		if in_int_slice(shortlist_base[:], pid) { s.base_lglg_targets_6 += 1 }
		if in_int_slice(shortlist_final[:], pid) { s.targets_in_shortlist += 1 }
	}

	// Honest 64-seed recall audit: baseline [L,G,L,G] vs hillclimbed [L,G,L,G]+L1_norm!
	for sd in 0 ..< 64 {
		rs := Rng{s = 10000 + u64(sd) * 37}
		qg_s: [AL_NUM_QUERIES][AL_NUM_HEADS * AL_HEAD_DIM]i32
		for r in 0 ..< AL_NUM_QUERIES {
			for h in 0 ..< AL_NUM_HEADS {
				for d in 0 ..< AL_HEAD_DIM {
					noise: i32 = rng_range(&rs, -1, 1) if (d >> 1) == (h >> 2) else 0
					qg_s[r][h * AL_HEAD_DIM + d] = base_q[h * AL_HEAD_DIM + d] + noise
				}
			}
		}
		ks: [AL_BANK_SIZE * AL_HEAD_DIM]i32
		for i in 0 ..< len(ks) { ks[i] = rng_range(&rs, -5, 5) }
		for lid, idx_p in plant_ids {
			blk := idx_p & 3
			amp: i32 = 28 if blk == 1 else 22
			ks[lid * AL_HEAD_DIM + blk * 2] = amp
			ks[lid * AL_HEAD_DIM + blk * 2 + 1] = amp
		}
		exs: [AL_NUM_QUERIES][AL_BANK_SIZE]i64
		for r in 0 ..< AL_NUM_QUERIES {
			for i in 0 ..< AL_BANK_SIZE {
				tot, _ := exact_multihead_key_score(qg_s[r][:], w_h[:], ks[i * AL_HEAD_DIM : (i + 1) * AL_HEAD_DIM], AL_NUM_HEADS, AL_HEAD_DIM)
				exs[r][i] = tot
			}
		}
		crb: [AL_BANK_SIZE]bool
		crn: [AL_BANK_SIZE]bool
		for r in 0 ..< AL_NUM_QUERIES {
			csc_s: [AL_CAND_MAX]i64; cid_s: [AL_CAND_MAX]int
			for &id in cid_s { id = -1 }
			c_sc: [AL_BANK_SIZE]i64
			if (r & 1) == 1 {
				pts: [8]i64; pti: [8]int; for &id in pti { id = -1 }
				for i := 0; i < AL_BANK_SIZE; i += 8 { topk_insert(pts[:], pti[:], 8, exs[r][i], i) }
				for pi in 0 ..< 8 {
					id := pti[pi]
					for d in 0 ..< AL_HEAD_DIM { probes_buf[pi * AL_HEAD_DIM + d] = ks[id * AL_HEAD_DIM + d] }
				}
				if fold_query_checked(qg_s[r][:], w_h[:], probes_buf[:], 8, AL_NUM_HEADS, AL_HEAD_DIM, q_fold[:]) == ST_GOVERNED_EXACT {
					for i in 0 ..< AL_BANK_SIZE { c_sc[i] = dot_i64_i32(q_fold[:], ks[i * AL_HEAD_DIM : (i + 1) * AL_HEAD_DIM]) }
				}
			} else {
				for seg in 0 ..< AL_NUM_SEGS {
					lo := seg << 6; hi := lo + AL_SEG_SIZE
					pts: [4]i64; pti: [4]int; for &id in pti { id = -1 }
					for i := lo; i < hi; i += 4 { topk_insert(pts[:], pti[:], 4, exs[r][i], i) }
					for pi in 0 ..< 4 {
						id := pti[pi]
						for d in 0 ..< AL_HEAD_DIM { probes_buf[pi * AL_HEAD_DIM + d] = ks[id * AL_HEAD_DIM + d] }
					}
					if fold_query_checked(qg_s[r][:], w_h[:], probes_buf[:4 * AL_HEAD_DIM], 4, AL_NUM_HEADS, AL_HEAD_DIM, q_fold[:]) == ST_GOVERNED_EXACT {
						for i in lo ..< hi { c_sc[i] = dot_i64_i32(q_fold[:], ks[i * AL_HEAD_DIM : (i + 1) * AL_HEAD_DIM]) }
					}
				}
			}
			for i in 0 ..< AL_BANK_SIZE {
				if in_int_slice(seeds512[:], i) { continue }
				topk_insert(csc_s[:], cid_s[:], AL_CAND_MAX, c_sc[i], i)
			}
			for id in cid_s { if id >= 0 { crb[id] = true; crn[id] = true } }
		}
		ns_sc: [AL_CAND_MAX]i64; ns_id: [AL_CAND_MAX]int; for &id in ns_id { id = -1 }
		for i in 0 ..< AL_BANK_SIZE {
			if in_int_slice(seeds512[:], i) { continue }
			n1: i64 = 0
			for d in 0 ..< AL_HEAD_DIM { n1 += i64(iabs32(ks[i * AL_HEAD_DIM + d])) }
			topk_insert(ns_sc[:], ns_id[:], AL_CAND_MAX, n1, i)
		}
		for id in ns_id { if id >= 0 { crn[id] = true } }
		sb1: [AL_TOP_K]i64; ib1: [AL_TOP_K]int; for &id in ib1 { id = -1 }
		sn1: [AL_TOP_K]i64; in1: [AL_TOP_K]int; for &id in in1 { id = -1 }
		for si in seeds512 {
			topk_insert(sb1[:], ib1[:], AL_TOP_K, exs[3][si], si)
			topk_insert(sn1[:], in1[:], AL_TOP_K, exs[3][si], si)
		}
		for i in 0 ..< AL_BANK_SIZE {
			if in_int_slice(seeds512[:], i) { continue }
			if crb[i] { topk_insert(sb1[:], ib1[:], AL_TOP_K, exs[3][i], i) }
			if crn[i] { topk_insert(sn1[:], in1[:], AL_TOP_K, exs[3][i], i) }
		}
		for pid in plant_ids {
			if in_int_slice(ib1[:], pid) { s.base_lglg_64_hits_384 += 1 }
			if in_int_slice(in1[:], pid) { s.norm_lglg_64_hits_384 += 1 }
		}
	}

	// Negative counterexample: filtering query 3's candidates with WRITER query 0's tau_0 drops valid keys!
	for i in 0 ..< AL_BANK_SIZE {
		if ex512[0][i] < tau512[0] && ex512[3][i] >= tau512[3] && in_int_slice(shortlist_final[:], i) {
			s.writer_tau_drops_count += 1
		}
	}

	// Overflow guard test (force huge q_heads -> MUST return ST_REFUSED_OVERFLOW!)
	big_q: [AL_NUM_HEADS * AL_HEAD_DIM]i32
	for &x in big_q { x = 100000 }
	big_p: [8 * AL_HEAD_DIM]i32
	for &x in big_p { x = 1 }
	s.overflow_guard_status = fold_query_checked(big_q[:], w_h[:], big_p[:], 8, AL_NUM_HEADS, AL_HEAD_DIM, q_fold[:])

	// ---- Part 2: 300-Tick 6-Regime Streaming (2-tick glitches + 3-tick burst + 64 seeds!) ----
	bank512: [AL_BANK_SIZE]Law_Atom_8
	for &a in bank512 { a = {grammar = GRAM_C0_HALFSPACE, var_idx = 0, flag = 0, lo = 0, m = 1, b = 0} }
	regime_laws := [6]Law_Atom_8{
		{grammar = GRAM_C0_HALFSPACE, var_idx = 0, flag = 0, lo = -8, m = 2, b = 1},
		{grammar = GRAM_C0_HALFSPACE, var_idx = 0, flag = 0, lo = -8, m = -3, b = 2},
		{grammar = GRAM_C1_INTERVAL,  var_idx = 0, lo = -4, hi = 5, b = 11},
		{grammar = GRAM_C2_PARITY,    var_idx = 0, flag = 1, mask = 0b1011, m = 0, b = 15},
		{grammar = GRAM_C3_BILINEAR,  var_idx = 0, flag = 2, lo = -8, m = 3},
		{grammar = GRAM_C0_HALFSPACE, var_idx = 0, flag = 0, lo = -8, m = 2, b = 1},
	}
	for rl, idx_p in regime_laws { bank512[plant_ids[idx_p]] = rl }
	glitch_2 := [12]int{25, 26, 75, 76, 125, 126, 175, 176, 225, 226, 275, 276}
	xs0_c := [6]i32{-6, -4, -2, 2, 4, 6}
	xs1_c := [4]i32{-5, -3, 3, 5}

	run_stream :: proc(
		seed: u64,
		bank512: []Law_Atom_8,
		plant_ids: []int,
		shortlist: []int,
		glitches: []int,
		xs0_c, xs1_c: []i32,
		thaw_t, freeze_s: u8,
	) -> (hits, scans, g_surv, drift: int, end_st: Attn_Law_Cryo_State_64) {
		rng := Rng{s = seed}
		frozen := false
		locked: i32 = -1
		susp: u8 = 0
		cstr: u8 = 0
		resid_sum: i64 = 0
		reg := 0
		reg_rem := 50
		for tick in 0 ..< 300 {
			if reg_rem == 0 { reg += 1; reg_rem = 50 }
			reg_rem -= 1
			true_id := plant_ids[reg]
			x0 := xs0_c[rng_below(&rng, len(xs0_c))]
			x1 := xs1_c[rng_below(&rng, len(xs1_c))]
			ctx := u8(rng_below(&rng, 16))
			clean_y := eval_law(bank512[true_id], x0, x1, ctx)
			is_g := in_int_slice(glitches, tick)
			obs_y := (clean_y + 99) if is_g else clean_y

			o := cryo_attention_tick(frozen, locked, susp, cstr, thaw_t, freeze_s, bank512, shortlist, x0, x1, ctx, obs_y, 2)
			frozen = o.frozen; locked = o.locked_law_id; susp = o.suspicion_u4; cstr = o.confirm_streak
			scans += int(o.scans_used)
			resid_sum += i64(o.residual_e)
			if o.pred_used + o.residual_e != obs_y { drift += 1 }
			if locked >= 0 && (int(locked) == true_id || bank512[locked] == bank512[true_id]) {
				hits += 1
				if is_g { g_surv += 1 }
			}
		}
		end_st = Attn_Law_Cryo_State_64{
			active_mask    = (u64(1) << uint(locked)) if locked >= 0 else 0,
			epoch_id       = 300,
			resid_sum      = resid_sum,
			ticks_seen     = 300,
			scans_used     = u32(scans),
			glitch_hits    = u32(g_surv),
			drift_count    = u32(drift),
			locked_law_id  = locked,
			frozen         = 1 if frozen else 0,
			suspicion_u4   = susp,
			confirm_streak = cstr,
			thaw_thresh    = thaw_t,
			freeze_streak  = freeze_s,
			last_status    = ST_GOVERNED_EXACT if frozen else ST_NO_GOVERNOR,
			last_split     = SPLIT_NONE,
			magic          = AL_MAGIC,
		}
		end_st.state_hash = mix64(end_st.epoch_id ~ u64(end_st.locked_law_id) ~ end_st.active_mask ~ u64(end_st.scans_used))
		return
	}

	// Headline single-seed (20261224)
	s.cryo_hits_300, s.cryo_scans_300, s.cryo_glitch_surv_12, _, cryo_end = run_stream(
		20261224, bank512[:], plant_ids[:], shortlist_final[:], glitch_2[:], xs0_c[:], xs1_c[:], 3, 2,
	)
	s.stateless_hits_300, s.stateless_scans_300, s.stateless_glitch_surv_12, _, _ = run_stream(
		20261224, bank512[:], plant_ids[:], shortlist_final[:], glitch_2[:], xs0_c[:], xs1_c[:], 3, 1,
	)
	// Compare naive Stateless (re-scan every tick): force via thaw_t=0 / direct call
	{
		rng_sl := Rng{s = 20261224}
		sh, ss, sg := 0, 0, 0
		reg, rem := 0, 50
		for tick in 0 ..< 300 {
			if rem == 0 { reg += 1; rem = 50 }
			rem -= 1
			tid := plant_ids[reg]
			x0 := xs0_c[rng_below(&rng_sl, 6)]; x1 := xs1_c[rng_below(&rng_sl, 4)]; ctx := u8(rng_below(&rng_sl, 16))
			cy := eval_law(bank512[tid], x0, x1, ctx)
			ig := in_int_slice(glitch_2[:], tick)
			oy := (cy + 99) if ig else cy
			o := cryo_attention_tick(false, -1, 0, 0, 3, 1, bank512[:], shortlist_final[:], x0, x1, ctx, oy, 2)
			ss += int(o.scans_used)
			if o.locked_law_id >= 0 && (int(o.locked_law_id) == tid || bank512[o.locked_law_id] == bank512[tid]) {
				sh += 1; if ig { sg += 1 }
			}
		}
		s.streak1_hits_300 = s.stateless_hits_300
		s.streak1_scans_300 = s.stateless_scans_300
		s.stateless_hits_300 = sh; s.stateless_scans_300 = ss; s.stateless_glitch_surv_12 = sg
	}

	// 3-tick burst glitch trade-off probe (honest boundary: thaw_thresh=3 MUST thaw on tick 3!)
	glitch_3 := [6]int{25, 26, 27, 175, 176, 177}
	_, _, s.cryo_3tick_burst_surv, _, _ = run_stream(
		20261224, bank512[:], plant_ids[:], shortlist_final[:], glitch_3[:], xs0_c[:], xs1_c[:], 3, 2,
	)
	s.cryo_3tick_burst_total = len(glitch_3)

	// 64-seed hardened streaming comparison
	for sd in 0 ..< 64 {
		seed := u64(0xC000_0001) + u64(sd) * 997
		ch, csc, cg, cd, _ := run_stream(seed, bank512[:], plant_ids[:], shortlist_final[:], glitch_2[:], xs0_c[:], xs1_c[:], 3, 2)
		s.cryo_64_hits_sum += ch; s.cryo_64_scans_sum += csc; s.cryo_64_glitch_sum += cg; s.cryo_64_drift += cd
		rng_sl := Rng{s = seed}
		reg, rem := 0, 50
		for tick in 0 ..< 300 {
			if rem == 0 { reg += 1; rem = 50 }
			rem -= 1
			tid := plant_ids[reg]
			x0 := xs0_c[rng_below(&rng_sl, 6)]; x1 := xs1_c[rng_below(&rng_sl, 4)]; ctx := u8(rng_below(&rng_sl, 16))
			cy := eval_law(bank512[tid], x0, x1, ctx)
			ig := in_int_slice(glitch_2[:], tick)
			oy := (cy + 99) if ig else cy
			o := cryo_attention_tick(false, -1, 0, 0, 3, 1, bank512[:], shortlist_final[:], x0, x1, ctx, oy, 2)
			s.stateless_64_scans_sum += int(o.scans_used)
			if o.locked_law_id >= 0 && (int(o.locked_law_id) == tid || bank512[o.locked_law_id] == bank512[tid]) {
				s.stateless_64_hits_sum += 1; if ig { s.stateless_64_glitch_sum += 1 }
			}
		}
	}
	return s, cryo_end
}

run_at3_t5 :: proc() -> (s: AT3_T5_Summary) {
	p_sc := [12]i32{10, 10, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2}
	ov_v := [12]i32{10, 10, 1, -1, 1, -1, 1, -1, 1, -1, 1, 1}
	base := ov_band_ablation_sum(p_sc[:], ov_v[:], 0)
	dw := u64(((1 << 12) - 1) ~ 0b11)
	ds := u64(0b11)
	s.drop_weak_err = iabs64(base - ov_band_ablation_sum(p_sc[:], ov_v[:], dw))
	s.drop_strong_err = iabs64(base - ov_band_ablation_sum(p_sc[:], ov_v[:], ds))

	// 64-seed randomized equal-mass ablation
	rng := Rng{s = 0xB500_0001}
	for _ in 0 ..< 64 {
		ov_r: [12]i32
		ov_r[0] = 10; ov_r[1] = 10
		for i in 2 ..< 12 { ov_r[i] = -1 if rng_below(&rng, 2) == 0 else 1 }
		br := ov_band_ablation_sum(p_sc[:], ov_r[:], 0)
		s.rand64_weak_sum += iabs64(br - ov_band_ablation_sum(p_sc[:], ov_r[:], dw))
		s.rand64_strong_sum += iabs64(br - ov_band_ablation_sum(p_sc[:], ov_r[:], ds))
	}

	// Belnap 4-valued non-interference + full veto refusal
	scores := [4]i32{50, 90, 30, 70}
	clean := [4]u8{BELNAP_UNKNOWN, BELNAP_TRUE, BELNAP_UNKNOWN, BELNAP_CONTESTED}
	veto_other := [4]u8{BELNAP_FALSE, BELNAP_TRUE, BELNAP_FALSE, BELNAP_CONTESTED}
	all_veto := [4]u8{BELNAP_FALSE, BELNAP_FALSE, BELNAP_FALSE, BELNAP_FALSE}
	sc1, w1 := belnap_select_winner(scores[:], clean[:])
	sc2, w2 := belnap_select_winner(scores[:], veto_other[:])
	sc3, w3 := belnap_select_winner(scores[:], all_veto[:])
	s.belnap_noninterf = (sc1 == ST_GOVERNED_EXACT && sc2 == ST_GOVERNED_EXACT && w1 == 1 && w2 == 1)
	s.belnap_veto_refuse = (sc3 == ST_REFUSED_VETOED && w3 == -1)
	return s
}

run_full_pass3 :: proc() -> (rep: AT3_Full_Report) {
	led := Ledger{root = AL_CHAIN_SEED}
	rep.t1 = run_at3_t1()
	rep.receipts[0] = Attn_Law_Receipt_64{result_u64 = u64(rep.t1.asym_silent_credit), aux_u64 = u64(rep.t1.asym_excit_credit), delta_l1_i64 = rep.t1.asym_net_adv, resid_l1_i64 = rep.t1.asym_abs_adv - rep.t1.asym_net_adv, organ = .SILENCE_CAP, status = ST_GOVERNED_EXACT}
	seal_receipt(&led, &rep.receipts[0])

	rep.t2 = run_at3_t2()
	rep.receipts[1] = Attn_Law_Receipt_64{result_u64 = u64(rep.t2.unigram_pred) | (u64(rep.t2.bigram_pred) << 16), aux_u64 = u64(rep.t2.br_both_hits) | (u64(rep.t2.depth6_both_hits) << 16), organ = .SCONV_INDUCTION, status = ST_GOVERNED_EXACT}
	seal_receipt(&led, &rep.receipts[1])

	rep.receipts[2] = Attn_Law_Receipt_64{result_u64 = u64(rep.t2.br_both_hits), aux_u64 = u64(rep.t2.br_flat_hits), organ = .NESTED_BRACKETS, status = ST_GOVERNED_EXACT}
	seal_receipt(&led, &rep.receipts[2])

	rep.t3 = run_at3_t3()
	rep.receipts[3] = Attn_Law_Receipt_64{result_u64 = rep.t3.multi_mask, aux_u64 = rep.t3.noisy_mask, delta_l1_i64 = i64(rep.t3.noisy_64_exact + rep.t3.multi_64_exact), resid_l1_i64 = i64(rep.t3.drift_total), organ = .CONTESTED_AUDIT, status = rep.t3.multi_status, split_axis = rep.t3.multi_axis}
	seal_receipt(&led, &rep.receipts[3])

	t4, cryo := run_at3_t4()
	rep.t4 = t4
	rep.cryo_end = cryo
	rep.receipts[4] = Attn_Law_Receipt_64{result_u64 = u64(t4.targets_in_shortlist), aux_u64 = u64(t4.eq7_mismatches), organ = .DOSA_512_SCREEN, status = ST_GOVERNED_EXACT if t4.eq7_mismatches == 0 else ST_REFUSED_CONSERVATION_FALLBACK}
	seal_receipt(&led, &rep.receipts[4])

	rep.receipts[5] = Attn_Law_Receipt_64{result_u64 = u64(t4.cryo_hits_300), aux_u64 = u64(t4.cryo_scans_300), resid_l1_i64 = i64(t4.cryo_64_drift), organ = .CRYO_STREAM, status = ST_GOVERNED_EXACT}
	seal_receipt(&led, &rep.receipts[5])

	rep.t5 = run_at3_t5()
	rep.receipts[6] = Attn_Law_Receipt_64{result_u64 = u64(rep.t5.drop_strong_err), aux_u64 = u64(rep.t5.drop_weak_err), organ = .BAND_POTENCY, status = ST_GOVERNED_EXACT}
	seal_receipt(&led, &rep.receipts[6])

	cok, cbytes, csha := al_cbwa_seal_state(&rep.cryo_end, rep.receipts[:7])
	rep.t4.cbwa_ok = cok
	rep.t4.cbwa_bytes = cbytes
	rep.t4.cbwa_sha256 = csha
	rep.receipts[7] = Attn_Law_Receipt_64{result_u64 = cbytes, aux_u64 = 1 if cok else 0, organ = .CBWA_SEAL, status = ST_GOVERNED_EXACT if cok else ST_REFUSED_OVERFLOW}
	seal_receipt(&led, &rep.receipts[7])
	rep.final_root = led.root
	return rep
}

ST_REFUSED_CONSERVATION_FALLBACK :: ST_REFUSED_OVERFLOW
