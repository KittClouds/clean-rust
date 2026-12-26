package chronospindle

// ============================================================================
// Wing III · Chrysalis
//   - Positive-Clamped Reciprocal Chrysalis on A_al = (K_cov + K_cov^T) * outer(sgn(M1), sgn(M1))
//     Zero hardcoded S or k: discovers S in {1..4} & mixed widths {1,3,5,7}
//   - Subspace Directed Time-Arrow cycle ordering: J_ab = u_b^T (K_cov - K_cov^T) u_a > 0
//   - Ternary demodulation (0 = .Ambiguous; never guesses!)
//   - Streaming SupportLut6 fit (zero raw X buffer)
//   - Nested Hinge_16 execution (SR_LATCH with conflict_prio gating TOGGLE)
// Pure integer, zero floats, zero heap allocs.
// ============================================================================

cs_lut6_reset :: proc "contextless" (lut: ^CS_SupportLut6, w_pos: u8 = 7) {
	lut^ = {}
	lut.w_pos = w_pos
	lut.out_bytes = 202
}

// Stream 1 disambiguated transition (prev_x, flip in {-1,+1}) into SupportLut6.
// Zero raw X buffer: phase 0 accumulates m1_g (m1_budget ticks), locks top6, then phase 1 accumulates lut_v.
cs_lut6_stream :: proc "contextless" (lut: ^CS_SupportLut6, prev_x: u16, flip_pm1: i8, m1_budget: u32 = 2048) {
	w: i32 = i32(lut.w_pos) if flip_pm1 > 0 else -1
	if lut.phase == 0 {
		for i in 0..<CS_D {
			si: i32 = 1 if ((prev_x >> uint(i)) & 1) != 0 else -1
			nv := i32(lut.m1_g[i]) + si * w
			if nv > 32000 { nv = 32000 }
			if nv < -32000 { nv = -32000 }
			lut.m1_g[i] = i16(nv)
		}
		lut.obs_count += 1
		if lut.obs_count >= m1_budget {
			cs_lut6_lock_top6(lut)
		}
	} else if lut.phase == 1 {
		idx := cs_lut6_index(lut, prev_x)
		nv := i32(lut.lut_v[idx]) + w
		if nv > 32000 { nv = 32000 }
		if nv < -32000 { nv = -32000 }
		lut.lut_v[idx] = i16(nv)
		if nv > 0 {
			lut.lut_bits |= u64(1) << uint(idx)
		} else {
			lut.lut_bits &= ~(u64(1) << uint(idx))
		}
		lut.obs_count += 1
	}
}

cs_lut6_lock_top6 :: proc "contextless" (lut: ^CS_SupportLut6) {
	idx: [CS_D]int
	for i in 0..<CS_D { idx[i] = i }
	for i in 1..<CS_D {
		ki := idx[i]
		kv := cs_iabs32(i32(lut.m1_g[ki]))
		j := i - 1
		for j >= 0 {
			jv := cs_iabs32(i32(lut.m1_g[idx[j]]))
			if jv < kv || (jv == kv && idx[j] > ki) {
				idx[j + 1] = idx[j]
				j -= 1
			} else {
				break
			}
		}
		idx[j + 1] = ki
	}
	// Keep top6 sorted ascending for canonical indexing
	t6: [6]u8
	for r in 0..<6 { t6[r] = u8(idx[r]) }
	for i in 1..<6 {
		key := t6[i]
		j := i - 1
		for j >= 0 && t6[j] > key {
			t6[j + 1] = t6[j]
			j -= 1
		}
		t6[j + 1] = key
	}
	lut.top6 = t6
	lut.phase = 1
	lut.obs_count = 0
}

cs_lut6_seal :: proc "contextless" (lut: ^CS_SupportLut6) {
	if lut.phase == 0 {
		cs_lut6_lock_top6(lut)
	}
	lut.lut_bits = 0
	for b in 0..<64 {
		if lut.lut_v[b] > 0 {
			lut.lut_bits |= u64(1) << uint(b)
		}
	}
	lut.phase = 2
	lut.valid = 1
}

cs_lut6_index :: #force_inline proc "contextless" (lut: ^CS_SupportLut6, x: u16) -> int {
	idx := 0
	for b in 0..<6 {
		c := lut.top6[b]
		if ((x >> uint(c)) & 1) != 0 {
			idx |= 1 << uint(b)
		}
	}
	return idx
}

cs_lut6_eval_bit :: #force_inline proc "contextless" (lut: ^CS_SupportLut6, x: u16) -> u8 {
	idx := cs_lut6_index(lut, x)
	return u8((lut.lut_bits >> uint(idx)) & 1)
}

// Positive-Clamped Reciprocal Chrysalis candidate pool extractor (zero hardcoded S or k!).
// Operates strictly on pure-integer (m1c, kcov) — ZERO raw X needed!
cs_chrysalis_extract_candidates :: proc "contextless" (
	m1c: ^[CS_D]i64,
	kcov: ^[CS_D][CS_D]i64,
	out_cands: ^[CS_MAX_STATES]CS_State_Fn,
) -> int {
	// Align temporal affinity: A_al = (K_cov + K_cov^T) * outer(sgn(M1c), sgn(M1c))
	sgn_m: [CS_D]i64
	for i in 0..<CS_D {
		sgn_m[i] = 1 if m1c[i] >= 0 else -1
	}
	a_al: [CS_D][CS_D]i64
	row_pos_e: [CS_D]i128
	for i in 0..<CS_D {
		re: i128 = 0
		for j in 0..<CS_D {
			sym := (kcov[i][j] + kcov[j][i]) * sgn_m[i] * sgn_m[j]
			a_al[i][j] = sym
			if sym > 0 { re += i128(sym) }
		}
		row_pos_e[i] = re
	}

	// Order coordinates by descending positive row energy
	order: [CS_D]int
	for i in 0..<CS_D { order[i] = i }
	for i in 1..<CS_D {
		ki := order[i]
		kv := row_pos_e[ki]
		j := i - 1
		for j >= 0 && row_pos_e[order[j]] < kv {
			order[j + 1] = order[j]
			j -= 1
		}
		order[j + 1] = ki
	}

	widths := [3]int{3, 5, 7}
	claimed: [CS_D]bool
	cnt := 0
	for oi in 0..<CS_D {
		seed_i := order[oi]
		if claimed[seed_i] { continue }

		g: [CS_D]i64
		max_g: i64 = 0
		for j in 0..<CS_D {
			if claimed[j] { g[j] = 0; continue }
			val := a_al[seed_i][j]
			if val > 0 {
				g[j] = val
				if val > max_g { max_g = val }
			}
		}
		if max_g <= 0 { break }

		kc, _ := cs_infer_width_mf(&g, widths[:])
		u_pos: [CS_D]i64
		cs_mark_top_pos(&g, kc, &u_pos)

		// 5 steps of pure-integer Positive-Clamped Reciprocal Iteration on unclaimed coords
		for _ in 0..<5 {
			max_g = 0
			for i in 0..<CS_D {
				if claimed[i] { g[i] = 0; continue }
				s: i128 = 0
				for j in 0..<CS_D {
					if u_pos[j] != 0 { s += i128(a_al[i][j]) }
				}
				if s > 0 {
					// Downshift safely if huge
					val := s
					if val > (1 << 58) { val >>= 6 }
					g[i] = i64(val)
					if g[i] > max_g { max_g = g[i] }
				} else {
					g[i] = 0
				}
			}
			if max_g <= 0 { break }
			kc, _ = cs_infer_width_mf(&g, widths[:])
			u_new: [CS_D]i64
			cs_mark_top_pos(&g, kc, &u_new)
			same := true
			for i in 0..<CS_D {
				if u_new[i] != u_pos[i] { same = false; break }
			}
			u_pos = u_new
			if same { break }
		}
		if max_g <= 0 { break }

		signed_g: [CS_D]i64
		for i in 0..<CS_D { signed_g[i] = g[i] * sgn_m[i] }
		fc, _ := cs_top_k_maj(&signed_g, kc)
		fc.out_sgn = cs_align_sign(m1c, fc)

		dup := false
		for p in 0..<cnt {
			if cs_fn_eq(out_cands[p], fc) { dup = true; break }
		}
		if fc.mask != 0 && !dup {
			out_cands[cnt] = fc
			cnt += 1
			for b in 0..<CS_D {
				if ((fc.mask >> uint(b)) & 1) != 0 {
					claimed[b] = true
				}
			}
		}
		if cnt >= CS_MAX_STATES { break }
	}
	return cnt
}

@(private)
cs_mark_top_pos :: proc "contextless" (g: ^[CS_D]i64, k: int, out_u: ^[CS_D]i64) {
	idx: [CS_D]int
	for i in 0..<CS_D { idx[i] = i }
	for i in 1..<CS_D {
		ki := idx[i]
		kv := g[ki]
		j := i - 1
		for j >= 0 && (g[idx[j]] < kv || (g[idx[j]] == kv && idx[j] > ki)) {
			idx[j + 1] = idx[j]
			j -= 1
		}
		idx[j + 1] = ki
	}
	for r in 0..<k {
		c := idx[r]
		if g[c] > 0 { out_u[c] = 1 }
	}
}

// Compute base 1-state majority from M1c.
cs_chrysalis_base_s1 :: proc "contextless" (m1c: ^[CS_D]i64) -> CS_State_Fn {
	widths := [4]int{1, 3, 5, 7}
	k1, _ := cs_infer_width_mf(m1c, widths[:])
	f_base, _ := cs_top_k_maj(m1c, k1)
	f_base.out_sgn = cs_align_sign(m1c, f_base)
	return f_base
}

// Subspace directed time-arrow: J_{a -> b} = u_b^T (K_cov - K_cov^T) u_a.
// Positive means state a transitions forward into state b.
cs_chrysalis_time_arrow :: proc "contextless" (
	kcov: ^[CS_D][CS_D]i64,
	fa, fb: CS_State_Fn,
) -> i128 {
	ua: [CS_D]i128
	ub: [CS_D]i128
	for i in 0..<CS_D {
		if ((fa.mask >> uint(i)) & 1) != 0 {
			ci: i128 = 1 if ((fa.sgn >> uint(i)) & 1) != 0 else -1
			ua[i] = ci * i128(fa.out_sgn)
		}
		if ((fb.mask >> uint(i)) & 1) != 0 {
			ci: i128 = 1 if ((fb.sgn >> uint(i)) & 1) != 0 else -1
			ub[i] = ci * i128(fb.out_sgn)
		}
	}
	sum: i128 = 0
	for b in 0..<CS_D {
		if ub[b] == 0 { continue }
		for a in 0..<CS_D {
			if ua[a] == 0 { continue }
			skew := i128(kcov[b][a]) - i128(kcov[a][b])
			sum += ub[b] * skew * ua[a]
		}
	}
	return sum
}

// Order a 3-state cycle (0 -> 1 -> 2) using subspace directed time-arrow (fixed node 0).
// Returns [0, next, prev] where next maximizes J_{0 -> next} > J_{0 -> prev}.
cs_chrysalis_order_cycle3 :: proc "contextless" (
	kcov: ^[CS_D][CS_D]i64,
	states: ^[3]CS_State_Fn,
) -> (order: [3]int, j01, j02, j12: i128) {
	j01 = cs_chrysalis_time_arrow(kcov, states[0], states[1])
	j02 = cs_chrysalis_time_arrow(kcov, states[0], states[2])
	j12 = cs_chrysalis_time_arrow(kcov, states[1], states[2])
	// Positive J_{0 -> 1} means 0 -> 1 -> 2; positive J_{0 -> 2} means 0 -> 2 -> 1.
	if j01 >= j02 {
		order = [3]int{0, 1, 2}
	} else {
		order = [3]int{0, 2, 1}
	}
	return order, j01, j02, j12
}

// Ternary demodulation for 2-state systems: returns (state_pm1 in {+1,-1,0}, valid_mask).
// valid_mask == 0 means .Ambiguous (competing states agree on x) — never guesses!
cs_ternary_demod2 :: #force_inline proc "contextless" (f0, f1: CS_State_Fn, x: u16, y_pm1: i8) -> (s_obs: i8, valid_mask: u16) {
	p0 := cs_fn_eval_pm1(f0, x)
	p1 := cs_fn_eval_pm1(f1, x)
	if p0 == p1 {
		return 0, 0
	}
	return 1 if y_pm1 == p0 else -1, 1
}

// Execute one nested Hinge_16 step on state register s_cur (returns s_next).
// Supports: TOGGLE, SR_LATCH (respects conflict_prio bit in flags_belnap), INC_MOD_K, HOLD_RST.
cs_hinge_step :: proc "contextless" (h: Hinge_16, s_cur: u16, pred_a, pred_b: bool) -> u16 {
	// Gate check: if state_read_mask != 0, require all masked bits high
	if h.state_read_mask != 0 {
		gate_on := (s_cur & h.state_read_mask) == h.state_read_mask
		inv := (h.flags_belnap & CS_HF_GATE_SIGN) != 0
		if inv { gate_on = !gate_on }
		if !gate_on { return s_cur }
	}
	w := h.state_write_mask
	op := Hinge_Opcode(h.opcode)
	switch op {
	case .NOP, .TRACK_ONLY, .DELAY_TAP:
		return s_cur
	case .TOGGLE:
		if pred_a { return s_cur ~ w }
		return s_cur
	case .SR_LATCH:
		if pred_a && pred_b {
			set_wins := (h.flags_belnap & CS_HF_CONFLICT_PRIO) != 0
			return (s_cur | w) if set_wins else (s_cur & ~w)
		}
		if pred_a { return s_cur | w }
		if pred_b { return s_cur & ~w }
		return s_cur
	case .HOLD_RST:
		if pred_b { return s_cur & ~w }
		if pred_a { return s_cur | w }
		return s_cur
	case .INC_MOD_K:
		if pred_a && h.param >= 2 {
			// Shift based on lowest set bit of write mask
			shift: uint = 0
			for shift < 16 && ((w >> shift) & 1) == 0 { shift += 1 }
			field := (s_cur & w) >> shift
			nxt := (field + 1) % u16(h.param)
			return (s_cur & ~w) | ((nxt << shift) & w)
		}
		return s_cur
	}
	return s_cur
}
