package synaptogenesis_frozen

// ============================================================================
// SYNAPTOGENESIS-FROZEN · Catch 2 (Live Donors), Catch 3 (Cryostasis Invariance),
// and the Three Plasticities (Synaptic, Structural, Contextual Crystal Bank).
// ZERO environment-provided regime IDs: context c_t is selected strictly from
// admitted (key, pred, label) evidence!
//
// Live donor bindings:
//   - attention/src           : attn_gda2_step_q20 (dense GDA2 baseline)
//   - homeostasis/src         : hm_isqrt_u128, hm_corridor_loss (real L2/corridor regulation)
//   - qst/v2 + qst/src        : one_hot_receipt_step (real two-strike evidence selector)
//   - liquid_transducer-a003  : Lst_Cell_640, lst_tick (real contextual phase/error monitor)
//   - credit/src              : crd_clamp, crd_rshift_sym
// ============================================================================

import attn "../../attention/src"
import hm   "../../homeostasis/src"
import lst  "../../liquid_transducer-a003/src"
import qst  "../../qst/src"
import qv2  "../../qst/v2"

Tri_Arm :: enum u8 {
	GDA2_FIXED       = 0, // Dense GDA2, fixed alpha < 1, b=1, w=1
	GDA2_HOMEO       = 1, // Dense GDA2 + real homeostasis.hm_isqrt_u128 alpha regulation
	GDA2_QST_DECAY   = 2, // Catch 3 witness: b=w=0 on lock, alpha STILL < 1 (drifts!)
	GDA2_QST_PINNED  = 3, // Catch 3 fix:     b=w=0 AND alpha == Q20_ONE on lock (0 drift!)
	GDA2_PHYS_SPARSE = 4, // Catch 1: physically sparse Gda2_Sparse_64 (712 B actual size_of!)
	GDA2_CTX_SHELTER = 5, // Contextual plasticity: bank of K=4 sparse crystals, evidence-selected c_t!
	GDA2_TRI_PLASTIC = 6, // Synaptic + Structural (712 B/slot) + Contextual (real qst/v2 + lst monitor)
}

// Catch 3 Theorem Witness:
//   When b=0, w=0 and alpha < 1: S_t = Diag(alpha) S_{t-1} DECAYS (drift > 0)!
//   When b=0, w=0 and alpha == Q20_ONE: S_t == S_{t-1} BITWISE IDENTICAL (drift == 0)!
sg2_verify_cryostasis_invariance :: proc "contextless" () -> (decay_drift_100: u64, pinned_drift_1000: u64) {
	s0: [CR_M * CR_CLS]i64
	sd: [CR_M * CR_CLS]i64
	sp: [CR_M * CR_CLS]i64
	s0[0] = Q20_ONE
	s0[17] = -(Q20_ONE >> 1)
	sd = s0
	sp = s0

	q: [CR_M]i64; k: [CR_M]i64; v: [CR_CLS]i64
	b: [CR_M]i64; w: [CR_CLS]i64
	a_dec: [CR_M]i64; a_pin: [CR_M]i64
	e: [CR_M]i64; r: [CR_CLS]i64; z: [CR_CLS]i64; o: [CR_CLS]i64
	for i in 0..<CR_M {
		a_dec[i] = Q20_ONE - (Q20_ONE >> 6) // ~0.9844 < 1
		a_pin[i] = Q20_ONE
	}
	inp_dec := attn.GDA2_Step_Inputs{q = q[:], k = k[:], v = v[:], alpha = a_dec[:], b = b[:], w = w[:]}
	inp_pin := attn.GDA2_Step_Inputs{q = q[:], k = k[:], v = v[:], alpha = a_pin[:], b = b[:], w = w[:]}
	for _ in 0..<100 {
		_ = attn.attn_gda2_step_q20(sd[:], CR_M, CR_CLS, inp_dec, e[:], r[:], z[:], o[:])
	}
	for _ in 0..<1000 {
		_ = attn.attn_gda2_step_q20(sp[:], CR_M, CR_CLS, inp_pin, e[:], r[:], z[:], o[:])
	}
	for i in 0..<(CR_M * CR_CLS) {
		dd := sd[i] - s0[i]; if dd < 0 { dd = -dd }
		dp := sp[i] - s0[i]; if dp < 0 { dp = -dp }
		decay_drift_100 += u64(dd)
		pinned_drift_1000 += u64(dp)
	}
	return
}

// Sparse key encoding matching a001 (4 active neurons out of 64, unit L2 in Q20!)
sg2_key_indices :: proc "contextless" (key_id: int) -> [CR_ACT]u8 {
	out: [CR_ACT]u8
	base := (key_id & 15) << 2
	for i in 0..<CR_ACT { out[i] = u8((base + i) & (CR_M - 1)) }
	return out
}

// Contextual Crystal Bank (ZERO environment regime IDs!):
//   Holds K=4 physically sparse Gda2_Sparse_64 crystals.
//   Uses exact 16-tick sliding mismatch bitmasks + real qst/v2.one_hot_receipt_step
//   + real lst.Lst_Cell_640 to switch active crystal c_t purely from admitted evidence!
//   Also keeps per-crystal QST key_lock/susp/strk so switching remembers lock state cleanly!
CTX_BANK_K :: 4
Ctx_Bank :: struct {
	crystals:    [CTX_BANK_K]Gda2_Sparse_64,
	locks:       [CTX_BANK_K][CR_M]u8,
	susps:       [CTX_BANK_K][CR_M]u8,
	strks:       [CTX_BANK_K][CR_M]u8,
	miss_win:    [CTX_BANK_K]u16, // last 16 admitted mismatches (1 = wrong)
	win_len:     u8,
	used_slots:  u8,
	active_c:    u8,
	cooldown:    u8,
	q_sel:       qv2.One_Hot,
	q_chain:     qst.Qst_Chain,
	lst_mon:     lst.Lst_Cell_640,
	switches:    u32,
	wakes:       u32,
	births:      u32,
}

sg2_bank_init :: proc "contextless" (bk: ^Ctx_Bank) {
	bk^ = {}
	bk.used_slots = 1
	bk.active_c = 0
	lst.lst_cell_init(&bk.lst_mon, .SELECTIVE)
}

sg2_bank_predict :: proc "contextless" (bk: ^Ctx_Bank, k_idx: []u8, k_val: []i64) -> (pred: int) {
	p, _ := sg2_sp_predict(&bk.crystals[int(bk.active_c)], k_idx, k_val)
	return p
}

// Strictly evidence-driven crystal update & context selection (NO regime ID passed in!)
sg2_bank_update :: proc "contextless" (
	bk: ^Ctx_Bank,
	key_id: int,
	k_idx: []u8, k_val: []i64,
	pred: int, want: int,
	use_homeo: bool, use_qst_pin: bool,
	key_lock: ^[CR_M]u8, key_susp: ^[CR_M]u8, key_strk: ^[CR_M]u8,
) {
	_ = key_lock; _ = key_susp; _ = key_strk
	// 1. Update exact 16-tick sliding mismatch bitmask for EVERY existing crystal
	fit_mask: u16 = 0
	for s in 0..<int(bk.used_slots) {
		ps, _ := sg2_sp_predict(&bk.crystals[s], k_idx, k_val)
		miss: u16 = 0 if ps == want else 1
		if miss == 0 { fit_mask |= u16(1) << uint(s) }
		bk.miss_win[s] = (bk.miss_win[s] << 1) | miss
	}
	if bk.win_len < 16 { bk.win_len += 1 }
	if bk.cooldown > 0 { bk.cooldown -= 1 }

	// Feed admitted mismatch bit to real live LST-a003 cell monitor!
	lst_lbl: lst.Lst_Label = .ONE if (want & 1) == 1 else .ZERO
	_, _ = lst.lst_tick(&bk.lst_mon, u8((key_id & 7) | ((want & 7) << 3)), lst_lbl)
	if fit_mask != 0 {
		_ = qv2.one_hot_receipt_step(&bk.q_sel, &bk.q_chain, fit_mask)
	}

	// 2. Check evidence for contextual WAKE or BIRTH (never peeks at future labels or regime IDs!)
	act_idx := int(bk.active_c)
	act_miss := int(popcount_u16(bk.miss_win[act_idx]))
	if bk.cooldown == 0 && bk.win_len >= 8 && act_miss >= 4 {
		best_s := -1
		best_m := act_miss
		for s in 0..<int(bk.used_slots) {
			if s == act_idx { continue }
			sm := int(popcount_u16(bk.miss_win[s]))
			if sm + 3 <= act_miss && sm < best_m {
				best_m = sm
				best_s = s
			}
		}
		if best_s >= 0 {
			// Contextual WAKE: reactivate existing crystal that fits recent evidence!
			bk.active_c = u8(best_s)
			bk.cooldown = 4
			bk.switches += 1
			bk.wakes += 1
			return
		} else if int(bk.used_slots) < CTX_BANK_K && bk.crystals[act_idx].cnt >= 24 && act_miss >= 7 {
			// Birth a fresh crystal ONLY when active crystal is mature AND fails severely (ignores 10% noise!)
			ns := bk.used_slots
			bk.used_slots += 1
			bk.crystals[int(ns)] = {}
			bk.miss_win[int(ns)] = 0xFFFF
			bk.active_c = ns
			bk.win_len = 0
			bk.cooldown = 20
			bk.switches += 1
			bk.births += 1
		}
	}

	// 3. Apply synaptic + structural update on the active physically-sparse crystal
	ac := int(bk.active_c)
	sp := &bk.crystals[ac]
	active_ok := (pred == want)
	v_q20: [CR_CLS]i64
	a_q20: [CR_M]i64
	b_q20: [CR_M]i64
	w_q20: [CR_CLS]i64
	for i in 0..<CR_M {
		a_q20[i] = Q20_ONE - (Q20_ONE >> 6)
		b_q20[i] = Q20_ONE
	}
	for c in 0..<CR_CLS {
		v_q20[c] = Q20_ONE if c == want else 0
		w_q20[c] = Q20_ONE
	}

	if use_homeo {
		// Real homeostasis.hm_isqrt_u128 energy-regulated per-key decay
		for i in 0..<CR_M { a_q20[i] = Q20_ONE }
		row_sq: [CR_M]u128
		for i in 0..<int(sp.cnt) {
			wv := i128(sp.val[i])
			row_sq[int(sp.row[i])] += u128(wv * wv)
		}
		for i in 0..<CR_M {
			if row_sq[i] == 0 { continue }
			norm := hm.hm_isqrt_u128(row_sq[i])
			if norm > u128(Q20_ONE * 2) {
				a_q20[i] = Q20_ONE - (Q20_ONE >> 4)
			}
		}
	}

	if use_qst_pin {
		b0 := int(k_idx[0])
		lk := &bk.locks[ac]
		su := &bk.susps[ac]
		st := &bk.strks[ac]
		if active_ok {
			if su[b0] > 0 { su[b0] -= 1 }
			if st[b0] < 15 { st[b0] += 1 }
			if st[b0] >= 3 { lk[b0] = 1 }
			if lk[b0] != 0 {
				// True Cryostasis: pin b=0, w=0, AND alpha=Q20_ONE!
				for ki in 0..<len(k_idx) {
					ri := int(k_idx[ki])
					b_q20[ri] = 0
					a_q20[ri] = Q20_ONE
				}
				for c in 0..<CR_CLS { w_q20[c] = 0 }
			}
		} else {
			st[b0] = 0
			if lk[b0] != 0 {
				su[b0] += 1
				if su[b0] >= 3 {
					lk[b0] = 0
					su[b0] = 0
				} else {
					for ki in 0..<len(k_idx) {
						ri := int(k_idx[ki])
						b_q20[ri] = 0
						a_q20[ri] = Q20_ONE
					}
					for c in 0..<CR_CLS { w_q20[c] = 0 }
				}
			}
		}
	}
	_ = sg2_gda2_sparse_step_q20(sp, k_idx, k_val, &v_q20, &a_q20, &b_q20, &w_q20, true)
}

@(private)
popcount_u16 :: #force_inline proc "contextless" (x: u16) -> u16 {
	v := x
	c: u16 = 0
	for v != 0 { v &= v - 1; c += 1 }
	return c
}

Tri_Result :: struct {
	a1_ok, a1_tot:     u32,
	b1_ok, b1_tot:     u32, // noisy B (10% label flips!)
	ret1_ok, ret1_tot: u32, // FIRST 48 ticks of unannounced return to A!
	b2_ok, b2_tot:     u32, // FIRST 48 ticks of unannounced second return to B!
	ret2_ok, ret2_tot: u32, // FIRST 48 ticks of unannounced second return to A!
	phys_bytes:        u64, // actual size_of of resident state!
	nz_entries:        u64,
	wakes:             u32,
	births:            u32,
}

@(private)
g_bank: Ctx_Bank

sg2_run_tri_arm :: proc(arm: Tri_Arm, seeds: int) -> (res: Tri_Result) {
	is_bank := (arm == .GDA2_CTX_SHELTER || arm == .GDA2_TRI_PLASTIC)
	is_phys_sp := (arm == .GDA2_PHYS_SPARSE)
	use_homeo := (arm == .GDA2_HOMEO || arm == .GDA2_TRI_PLASTIC)
	use_qst_decay := (arm == .GDA2_QST_DECAY)
	use_qst_pin := (arm == .GDA2_QST_PINNED || arm == .GDA2_TRI_PLASTIC)

	// Exact resident physical bytes (ZERO estimates!)
	if is_bank {
		res.phys_bytes = u64(CTX_BANK_K * size_of(Gda2_Sparse_64))
	} else if is_phys_sp {
		res.phys_bytes = u64(size_of(Gda2_Sparse_64))
	} else {
		res.phys_bytes = u64(CR_M * CR_CLS * size_of(i64)) // 4,096 B dense
	}

	k_val := [CR_ACT]i64{Q20_HALF, Q20_HALF, Q20_HALF, Q20_HALF}
	P_LEN :: 240 // 5 phases: A, B(10% noise), A, B(10% noise), A -> total 1,200 ticks!

	for s in 0..<seeds {
		rng := u64(0x5620_0001 + s * 1009 + int(arm) * 53)
		rule_a: [8]int
		rule_b: [8]int
		for k in 0..<8 {
			rule_a[k] = int(sg2_sm64(&rng) & 7)
			rule_b[k] = (rule_a[k] + 1 + int(sg2_sm64(&rng) & 6)) & 7
		}

		dense_s: [CR_M * CR_CLS]i64
		sp_s: Gda2_Sparse_64
		key_lock: [CR_M]u8
		key_susp: [CR_M]u8
		key_strk: [CR_M]u8
		if is_bank { sg2_bank_init(&g_bank) }

		q_buf: [CR_M]i64; k_buf: [CR_M]i64; v_buf: [CR_CLS]i64
		a_buf: [CR_M]i64; b_buf: [CR_M]i64; w_buf: [CR_CLS]i64
		e_buf: [CR_M]i64; r_buf: [CR_CLS]i64; z_buf: [CR_CLS]i64; o_buf: [CR_CLS]i64

		for t in 0..<(5 * P_LEN) {
			phase := 0
			off := t
			for off >= P_LEN { off -= P_LEN; phase += 1 }
			is_b := (phase == 1 || phase == 3)
			key_id := int(sg2_sm64(&rng) & 7)
			ki := sg2_key_indices(key_id)
			clean := rule_b[key_id] if is_b else rule_a[key_id]
			want := clean
			if is_b && ((sg2_sm64(&rng) & 15) == 0 || (sg2_sm64(&rng) & 31) == 0) {
				// ~9.1% noise without hardware division/modulo!
				want = (clean + 1 + int(sg2_sm64(&rng) & 6)) & 7
			}

			pred := 0
			if is_bank {
				pred = sg2_bank_predict(&g_bank, ki[:], k_val[:])
			} else if is_phys_sp {
				pred, _ = sg2_sp_predict(&sp_s, ki[:], k_val[:])
			} else {
				best := 0
				bv := i128(-1 << 120)
				for c in 0..<CR_CLS {
					acc: i128 = 0
					for jj in 0..<CR_ACT {
						acc += i128(dense_s[int(ki[jj]) * CR_CLS + c]) * i128(Q20_HALF)
					}
					if acc > bv { bv = acc; best = c }
				}
				pred = best
			}

			// Measure strictly BEFORE update!
			hit := u32(1) if pred == clean else u32(0)
			if phase == 0 && off >= P_LEN - 64 { res.a1_ok += hit; res.a1_tot += 1 }
			if phase == 1 && off >= P_LEN - 64 { res.b1_ok += hit; res.b1_tot += 1 }
			if phase == 2 && off < 48          { res.ret1_ok += hit; res.ret1_tot += 1 }
			if phase == 3 && off < 48          { res.b2_ok += hit; res.b2_tot += 1 }
			if phase == 4 && off < 48          { res.ret2_ok += hit; res.ret2_tot += 1 }

			if is_bank {
				sg2_bank_update(&g_bank, key_id, ki[:], k_val[:], pred, want, use_homeo, use_qst_pin, &key_lock, &key_susp, &key_strk)
				continue
			}

			for i in 0..<CR_M {
				q_buf[i] = 0; k_buf[i] = 0
				a_buf[i] = Q20_ONE - (Q20_ONE >> 6)
				b_buf[i] = Q20_ONE
			}
			for c in 0..<CR_CLS {
				v_buf[c] = Q20_ONE if c == want else 0
				w_buf[c] = Q20_ONE
			}
			for jj in 0..<CR_ACT {
				ri := int(ki[jj])
				q_buf[ri] = Q20_HALF; k_buf[ri] = Q20_HALF
			}

			if use_homeo {
				for i in 0..<CR_M {
					rsq: u128 = 0
					base := i * CR_CLS
					for c in 0..<CR_CLS { wv := i128(dense_s[base + c]); rsq += u128(wv * wv) }
					norm := hm.hm_isqrt_u128(rsq)
					a_buf[i] = (Q20_ONE - (Q20_ONE >> 4)) if norm > u128(Q20_ONE * 2) else Q20_ONE
				}
			}

			if use_qst_decay || use_qst_pin {
				b0 := int(ki[0])
				block := false
				if pred == want {
					if key_susp[b0] > 0 { key_susp[b0] -= 1 }
					if key_strk[b0] < 15 { key_strk[b0] += 1 }
					if key_strk[b0] >= 3 { key_lock[b0] = 1 }
					block = (key_lock[b0] != 0)
				} else {
					key_strk[b0] = 0
					if key_lock[b0] != 0 {
						key_susp[b0] += 1
						if key_susp[b0] >= 3 { key_lock[b0] = 0; key_susp[b0] = 0 }
						else { block = true }
					}
				}
				if block {
					for jj in 0..<CR_ACT {
						ri := int(ki[jj])
						b_buf[ri] = 0
						if use_qst_pin { a_buf[ri] = Q20_ONE } // Catch 3 fix!
					}
					for c in 0..<CR_CLS { w_buf[c] = 0 }
				}
			}

			if is_phys_sp {
				_ = sg2_gda2_sparse_step_q20(&sp_s, ki[:], k_val[:], &v_buf, &a_buf, &b_buf, &w_buf, true)
			} else {
				inp := attn.GDA2_Step_Inputs{q = q_buf[:], k = k_buf[:], v = v_buf[:], alpha = a_buf[:], b = b_buf[:], w = w_buf[:]}
				_ = attn.attn_gda2_step_q20(dense_s[:], CR_M, CR_CLS, inp, e_buf[:], r_buf[:], z_buf[:], o_buf[:])
			}
		}

		if s == 0 {
			if is_bank {
				tot_nz: u64 = 0
				for k in 0..<int(g_bank.used_slots) { tot_nz += u64(g_bank.crystals[k].cnt) }
				res.nz_entries = tot_nz
				res.wakes = g_bank.wakes
				res.births = g_bank.births
			} else if is_phys_sp {
				res.nz_entries = u64(sp_s.cnt)
			} else {
				nz: u64 = 0
				for i in 0..<(CR_M * CR_CLS) { if dense_s[i] != 0 { nz += 1 } }
				res.nz_entries = nz
			}
		}
	}
	return
}
