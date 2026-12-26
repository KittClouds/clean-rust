package synaptogenesis

// ============================================================================
// SYNAPTOGENESIS · Plastic Interaction Graph & Gated DeltaNet Reaction Crucible
// Zero floats, zero `do`, zero `/` or `%` inside src/*.odin.
// Reuses frozen credit/src (crd_clamp, crd_rshift_sym) read-only.
//
// Design integrity:
//   - No oracle leakage: prediction ALWAYS runs before seeing current label.
//   - Fair baselines: static random NBA, fixed low-rank D_Q^T D_K, plastic
//     low-rank D_Q/D_K, fixed global-decay Gated DeltaNet.
//   - Explicit low-rank vs direct sparse C_ab accounting (density, active edges, bytes).
// ============================================================================

import "core:math/bits"
import attn "../../attention/src"
import crd "../../credit/src"

// Compact online feature model over sparse neuron activations (M = 64 features, |A| = 4 active -> 6.25% density)
// preserving Goodfire's ~4.7%-5.9% sparse regime while allowing fast multi-seed, multi-habitat tournaments in pure L1/L2!
CR_M      :: 64
CR_ACT    :: 4   // 4 / 64 = 6.25% active density (matches Goodfire's ~5-6% regime)
CR_D      :: 16  // low-rank projection dimension for factorized D_Q, D_K
CR_CLS    :: 8   // output classes / values
CR_CAP    :: 12  // DENDRITE edge cap per (query neuron, class) or per query neuron
CR_W_MAX  :: i32(63)

Cr_Sparse :: struct {
	idx: [CR_ACT]u8,
	val: [CR_ACT]i8,
}

// Sparse plastic synaptic readout / interaction graph:
//   For context-dependent matching (query features z_Q, key features z_K):
//   score[cls] = sum_{a in A_Q, b in A_K} z_a^Q * C_{cls, a, b} * z_b^K
//   Using bounded sparse edge slots for DENDRITE arms vs full array for dense/factorized arms.
Cr_Graph_Model :: struct {
	// Direct interaction tensor per class: 2 contexts isolated via BOUNDARY when enabled
	w:         [CR_CLS][CR_M]i16,     // direct unary/key->class weights (for H1, H2, H4)
	c_pair:    [CR_CLS][CR_M][CR_M]i8, // bilinear interaction C[cls, q_feat, k_feat] (for H3 context-match + general!)
	// DENDRITE structural edge mask: active edge set per (q_feat, k_feat) (bitmask over k_feat)
	edge_on:   [CR_M]u64,
	// QST-style Cryostasis per-edge/feature evidence & suspicion lock
	locked:    [CR_CLS][CR_M]u8,      // 0 = plastic, 1 = frozen crystal
	susp:      [CR_CLS][CR_M]u8,      // disagreement streak counter
	streak:    [CR_CLS][CR_M]u8,      // agreement streak counter
	// HOMEOSTASIS per-neuron firing excitability bias & norm accumulator
	exc_bias:  [CR_CLS]i32,
	win_ema:   [CR_CLS]i32,           // Q8 sliding firing count per class
	// Factorized low-rank dictionaries (for NBA_FACTORIZED_FIXED / PLASTIC)
	dq:        [CR_CLS][CR_M][CR_D]i8, // low-rank query/class projection
	dk:        [CR_M][CR_D]i8,         // low-rank key projection
	// Boundary context-split bank (second bank used only when SYN_FULL_ORGAN enables BOUNDARY)
	c_ctx1:    [CR_CLS][CR_M][CR_M]i8,
	w_ctx1:    [CR_CLS][CR_M]i16,
	locked1:   [CR_CLS][CR_M]u8,
	susp1:     [CR_CLS][CR_M]u8,
	streak1:   [CR_CLS][CR_M]u8,
	// Accounting
	edge_ops:  u64,
	nz_edges:  u64,
	// Saved Rule-A crystal snapshot for BOUNDARY / QST shelter comparison
	has_sh:    bool,
	sh_w:      [CR_CLS][CR_M]i16,
	sh_miss:   u8,
}

// REAL Gated DeltaNet-2 memory (reuses frozen attention/src.attn_gda2_step_q20, arXiv:2605.22791v2!):
//   S_bar = Diag(alpha_t) * S_{t-1}   (alpha_t driven by HOMEOSTASIS)
//   e_t   = b_t ⊙ k_t                 (erase gate b_t driven by QST Cryostasis)
//   z_t   = w_t ⊙ v_t                 (write gate w_t driven by QST Cryostasis)
//   r_t   = S_bar^T e_t
//   S_t   = S_bar + k_t (z_t - r_t)^T
//   o_t   = S_t^T q_t
// Sparse unit-L2 key: 4 active entries each = Q20_ONE >> 1 (sum sq = 4 * 1/4 = 1.0 exact!).
GDA2_Q20_ONE  :: attn.ATTN_Q20_ONE
GDA2_Q20_HALF :: attn.ATTN_Q20_ONE >> 1

Cr_DeltaNet :: struct {
	s:          [CR_M * CR_CLS]i64, // row-major [d_k=CR_M, d_v=CR_CLS] in Q20
	q_buf:      [CR_M]i64,
	k_buf:      [CR_M]i64,
	v_buf:      [CR_CLS]i64,
	a_buf:      [CR_M]i64,
	b_buf:      [CR_M]i64,
	w_buf:      [CR_CLS]i64,
	e_buf:      [CR_M]i64,
	r_buf:      [CR_CLS]i64,
	z_buf:      [CR_CLS]i64,
	out_buf:    [CR_CLS]i64,
	key_mask:   [CR_M]u8,
	key_age:    [CR_M][CR_CLS]u8,
	key_lock:   [CR_M]u8,
	key_susp:   [CR_M]u8,
	key_strk:   [CR_M]u8,
	overflows:  u32,
	edge_ops:   u64,
}

// Deterministic sparse encoding of (key_id in 0..15, ctx in 0..1):
//   q encodes context + query cue as CR_ACT=4 sparse neurons (6.25% density)
//   k encodes key identity as CR_ACT=4 sparse neurons (6.25% density)
// Overlapping neuron codes mimic realistic distributed sparse dictionaries!
cr_encode_pair :: proc "contextless" (key_id: int, ctx_bit: int) -> (zq: Cr_Sparse, zk: Cr_Sparse) {
	q_base := ((ctx_bit & 1) << 5) | ((key_id & 7) << 2)
	k_base := (key_id & 15) << 2
	for i in 0..<CR_ACT {
		zq.idx[i] = u8((q_base + i) & (CR_M - 1))
		zq.val[i] = 1
		zk.idx[i] = u8((k_base + i) & (CR_M - 1))
		zk.val[i] = 1
	}
	return
}

// Build associative feature vector for H1/H2/H4 (key only, ctx=0)
cr_encode_key :: proc "contextless" (key_id: int, ctx_bit: int) -> (zq: Cr_Sparse, zk: Cr_Sparse) {
	// Spread each key's 4 active neurons across the 64-neuron dictionary deterministically
	h := u64(key_id + 1) * 0x9E37_79B9_7F4A_7C15
	used_q: u64 = 0
	for i := 0; i < CR_ACT; {
		bit := int(h & (CR_M - 1))
		h = bits.rotate_left64(h, 7) ~ 0xD6E8_FEB8_6659_FD93
		if (used_q & (u64(1) << uint(bit))) != 0 { continue }
		used_q |= u64(1) << uint(bit)
		zk.idx[i] = u8(bit)
		zk.val[i] = 1
		zq.idx[i] = u8((bit + ((ctx_bit & 1) << 5)) & (CR_M - 1))
		zq.val[i] = 1
		i += 1
	}
	return
}

cr_argmax :: proc "contextless" (scores: [CR_CLS]i64) -> int {
	best := 0
	bv := scores[0]
	for c in 1..<CR_CLS {
		if scores[c] > bv {
			bv = scores[c]
			best = c
		}
	}
	return best
}

// Helper: predict using Cr_Graph_Model strictly BEFORE seeing label (zero oracle leakage!)
cr_graph_predict :: proc "contextless" (m: ^Cr_Graph_Model, arm: Sg_Arm, zq, zk: ^Cr_Sparse, ctx_bit: int) -> (pred: int, scores: [CR_CLS]i64) {
	use_ctx1 := (arm == .SYN_FULL_ORGAN && ctx_bit == 1)
	if arm == .NBA_FACTORIZED_FIXED || arm == .NBA_FACTORIZED_PLASTIC {
		// Low-rank path: compute key vector k_vec[CR_D] = sum_{b in A_K} dk[b] * z_b^K
		k_vec: [CR_D]i64
		for ib in 0..<CR_ACT {
			b := int(zk.idx[ib])
			vb := i64(zk.val[ib])
			for d in 0..<CR_D { k_vec[d] += i64(m.dk[b][d]) * vb }
			m.edge_ops += CR_D
		}
		for c in 0..<CR_CLS {
			s: i64 = 0
			for ia in 0..<CR_ACT {
				a := int(zq.idx[ia])
				va := i64(zq.val[ia])
				dot: i64 = 0
				for d in 0..<CR_D { dot += i64(m.dq[c][a][d]) * k_vec[d] }
				s += va * dot
				m.edge_ops += CR_D
			}
			scores[c] = s
		}
		return cr_argmax(scores), scores
	}

	// Sparse active-feature bilinear graph path: sum_{a in A_Q, b in A_K} z_a^Q * C_{c,a,b} * z_b^K
	for c in 0..<CR_CLS {
		s: i64 = 0
		if arm == .SYN_SPARSE_HOMEO || arm == .SYN_FULL_ORGAN {
			s += i64(m.exc_bias[c])
		}
		for ia in 0..<CR_ACT {
			a := int(zq.idx[ia])
			va := i64(zq.val[ia])
			for ib in 0..<CR_ACT {
				b := int(zk.idx[ib])
				vb := i64(zk.val[ib])
				if (arm == .SYN_SPARSE_DENDRITE || arm == .SYN_FULL_ORGAN) && ((m.edge_on[a] & (u64(1) << uint(b))) == 0) {
					continue
				}
				cw := i64(m.c_ctx1[c][a][b]) if use_ctx1 else i64(m.c_pair[c][a][b])
				s += va * cw * vb
				m.edge_ops += 1
			}
		}
		scores[c] = s
	}
	return cr_argmax(scores), scores
}

// Helper: update Cr_Graph_Model AFTER prediction using target `want` (0..CR_CLS-1)
cr_graph_update :: proc "contextless" (m: ^Cr_Graph_Model, arm: Sg_Arm, zq, zk: ^Cr_Sparse, ctx_bit: int, pred: int, want: int) {
	if arm == .NBA_STATIC_RAND || arm == .NBA_FACTORIZED_FIXED {
		return // static baselines never adapt online
	}
	use_ctx1 := (arm == .SYN_FULL_ORGAN && ctx_bit == 1)

	if arm == .NBA_FACTORIZED_PLASTIC {
		// Low-rank delta update on D_Q[pred/want] and D_K
		if pred == want { return }
		k_vec: [CR_D]i64
		for ib in 0..<CR_ACT {
			b := int(zk.idx[ib])
			for d in 0..<CR_D { k_vec[d] += i64(m.dk[b][d]) }
		}
		for ia in 0..<CR_ACT {
			a := int(zq.idx[ia])
			for d in 0..<CR_D {
				sgn_k := i32(1) if k_vec[d] > 0 else (i32(-1) if k_vec[d] < 0 else i32(0))
				m.dq[want][a][d] = i8(crd.crd_clamp(i32(m.dq[want][a][d]) + sgn_k, -15, 15))
				m.dq[pred][a][d] = i8(crd.crd_clamp(i32(m.dq[pred][a][d]) - sgn_k, -15, 15))
			}
		}
		// Gently align active key dictionary toward target's query prototype
		for ib in 0..<CR_ACT {
			b := int(zk.idx[ib])
			a0 := int(zq.idx[0])
			for d in 0..<CR_D {
				dqv := i32(m.dq[want][a0][d])
				sgn := i32(1) if dqv > 0 else (i32(-1) if dqv < 0 else i32(0))
				m.dk[b][d] = i8(crd.crd_clamp(i32(m.dk[b][d]) + sgn, -15, 15))
			}
		}
		return
	}

	// HOMEOSTASIS excitability regulation (keeps classes balanced without killing signal)
	if arm == .SYN_SPARSE_HOMEO || arm == .SYN_FULL_ORGAN {
		for c in 0..<CR_CLS {
			target_ema := i32(256 >> 3) // 1/8 ideal rate in Q8
			hit := i32(256) if c == pred else i32(0)
			m.win_ema[c] = m.win_ema[c] + ((hit - m.win_ema[c]) >> 4)
			if m.win_ema[c] > target_ema + 12 { m.exc_bias[c] = crd.crd_clamp(m.exc_bias[c] - 1, -24, 24) }
			else if m.win_ema[c] + 12 < target_ema { m.exc_bias[c] = crd.crd_clamp(m.exc_bias[c] + 1, -24, 24) }
		}
	}

	// DENDRITE grow active co-firing edges on error (bounded to CR_CAP per query neuron!)
	if arm == .SYN_SPARSE_DENDRITE || arm == .SYN_FULL_ORGAN {
		for ia in 0..<CR_ACT {
			a := int(zq.idx[ia])
			for ib in 0..<CR_ACT {
				b := int(zk.idx[ib])
				bt := u64(1) << uint(b)
				if (m.edge_on[a] & bt) == 0 {
					if int(bits.count_ones(m.edge_on[a])) < CR_CAP {
						m.edge_on[a] |= bt
					} else if pred != want {
						// Prune weakest connected edge on this query neuron to make room!
						weak_b := -1
						weak_e := i32(1 << 28)
						for kb in 0..<CR_M {
							if (m.edge_on[a] & (u64(1) << uint(kb))) == 0 { continue }
							en: i32 = 0
							for c in 0..<CR_CLS {
								cv := i32(m.c_ctx1[c][a][kb]) if use_ctx1 else i32(m.c_pair[c][a][kb])
								if cv < 0 { en -= cv } else { en += cv }
							}
							if en < weak_e { weak_e = en; weak_b = kb }
						}
						if weak_b >= 0 {
							m.edge_on[a] &= ~(u64(1) << uint(weak_b))
							m.edge_on[a] |= bt
						}
					}
				}
			}
		}
	}

	// QST Cryostasis evidence lock (protects established synapses from transient noise!)
	use_qst := (arm == .SYN_SPARSE_QST || arm == .SYN_FULL_ORGAN)
	lock_arr := &m.locked1 if use_ctx1 else &m.locked
	susp_arr := &m.susp1   if use_ctx1 else &m.susp
	strk_arr := &m.streak1 if use_ctx1 else &m.streak
	c_arr    := &m.c_ctx1  if use_ctx1 else &m.c_pair

	if use_qst {
		for ib in 0..<CR_ACT {
			b := int(zk.idx[ib])
			if pred == want {
				if susp_arr[want][b] > 0 { susp_arr[want][b] -= 1 }
				if strk_arr[want][b] < 15 { strk_arr[want][b] += 1 }
				if strk_arr[want][b] >= 3 { lock_arr[want][b] = 1 }
			} else {
				strk_arr[pred][b] = 0
				if lock_arr[pred][b] != 0 {
					susp_arr[pred][b] += 1
					if susp_arr[pred][b] >= 3 {
						lock_arr[pred][b] = 0
						susp_arr[pred][b] = 0
					}
				}
			}
		}
	}

	if pred == want { return }

	// Local CREDIT interaction update: C[want,a,b] += step, C[pred,a,b] -= step
	step: i32 = 2
	for ia in 0..<CR_ACT {
		a := int(zq.idx[ia])
		for ib in 0..<CR_ACT {
			b := int(zk.idx[ib])
			if (arm == .SYN_SPARSE_DENDRITE || arm == .SYN_FULL_ORGAN) && ((m.edge_on[a] & (u64(1) << uint(b))) == 0) {
				continue
			}
			if !use_qst || lock_arr[want][b] == 0 {
				c_arr[want][a][b] = i8(crd.crd_clamp(i32(c_arr[want][a][b]) + step, -CR_W_MAX, CR_W_MAX))
			}
			if !use_qst || lock_arr[pred][b] == 0 {
				c_arr[pred][a][b] = i8(crd.crd_clamp(i32(c_arr[pred][a][b]) - step, -CR_W_MAX, CR_W_MAX))
			}
		}
	}

	// HOMEOSTASIS weight-energy decay when total magnitude grows hot
	if arm == .SYN_SPARSE_HOMEO || arm == .SYN_FULL_ORGAN {
		for ia in 0..<CR_ACT {
			a := int(zq.idx[ia])
			for ib in 0..<CR_ACT {
				b := int(zk.idx[ib])
				if c_arr[pred][a][b] > 48 || c_arr[pred][a][b] < -48 {
					c_arr[pred][a][b] = i8(crd.crd_rshift_sym(i64(c_arr[pred][a][b]) * 15, 4))
				}
			}
		}
	}
}

cr_graph_count_nz :: proc "contextless" (m: ^Cr_Graph_Model, arm: Sg_Arm) -> (nz: u64, state_bytes: u64) {
	if arm == .NBA_FACTORIZED_FIXED || arm == .NBA_FACTORIZED_PLASTIC {
		for c in 0..<CR_CLS {
			for a in 0..<CR_M {
				for d in 0..<CR_D { if m.dq[c][a][d] != 0 { nz += 1 } }
			}
		}
		for b in 0..<CR_M {
			for d in 0..<CR_D { if m.dk[b][d] != 0 { nz += 1 } }
		}
		return nz, CR_CLS * CR_M * CR_D + CR_M * CR_D
	}
	for c in 0..<CR_CLS {
		for a in 0..<CR_M {
			for b in 0..<CR_M {
				if (arm == .SYN_SPARSE_DENDRITE || arm == .SYN_FULL_ORGAN) && ((m.edge_on[a] & (u64(1) << uint(b))) == 0) {
					continue
				}
				if m.c_pair[c][a][b] != 0 { nz += 1 }
			}
		}
	}
	sb: u64 = CR_CLS * CR_M * CR_M
	if arm == .SYN_FULL_ORGAN {
		sb += CR_CLS * CR_M * CR_M + CR_M * 8
	} else if arm == .SYN_SPARSE_DENDRITE {
		sb = CR_M * 8 + CR_CLS * CR_M * CR_CAP
	}
	return nz, sb
}

// ============================================================================
// REAL Gated DeltaNet-2 Reaction Crucible (calls frozen attention.attn_gda2_step_q20!)
// ============================================================================

cr_dn_init :: proc "contextless" (dn: ^Cr_DeltaNet, sparse: bool) {
	dn^ = {}
	if sparse {
		for b in 0..<CR_M { dn.key_mask[b] = 0 }
	} else {
		for b in 0..<CR_M { dn.key_mask[b] = 0xFF }
	}
}

cr_dn_predict :: proc "contextless" (dn: ^Cr_DeltaNet, arm: Sg_Arm, zq: ^Cr_Sparse) -> (pred: int, y: [CR_CLS]i64) {
	use_dend := (arm == .DN_DENDRITE || arm == .DN_FULL)
	for c in 0..<CR_CLS {
		acc: i128 = 0
		for ia in 0..<CR_ACT {
			b := int(zq.idx[ia])
			if use_dend && ((dn.key_mask[b] & (u8(1) << uint(c))) == 0) { continue }
			acc += i128(dn.s[b * CR_CLS + c]) * i128(GDA2_Q20_HALF)
			dn.edge_ops += 1
		}
		y[c] = i64(acc >> attn.ATTN_Q20_SHIFT)
	}
	return cr_argmax(y), y
}

cr_dn_update :: proc "contextless" (dn: ^Cr_DeltaNet, arm: Sg_Arm, zk: ^Cr_Sparse, pred: int, want: int) {
	use_homeo := (arm == .DN_HOMEO || arm == .DN_FULL)
	use_qst   := (arm == .DN_QST || arm == .DN_FULL)
	use_dend  := (arm == .DN_DENDRITE || arm == .DN_FULL)

	for i in 0..<CR_M {
		dn.q_buf[i] = 0
		dn.k_buf[i] = 0
		dn.a_buf[i] = GDA2_Q20_ONE - (GDA2_Q20_ONE >> 6) // global fixed alpha ~ 0.9844
		dn.b_buf[i] = GDA2_Q20_ONE
	}
	for c in 0..<CR_CLS {
		dn.v_buf[c] = GDA2_Q20_ONE if c == want else 0
		dn.w_buf[c] = GDA2_Q20_ONE
	}
	for ib in 0..<CR_ACT {
		b := int(zk.idx[ib])
		dn.q_buf[b] = GDA2_Q20_HALF
		dn.k_buf[b] = GDA2_Q20_HALF
	}

	// HOMEOSTASIS drives per-key decay alpha_t instead of uniform global decay!
	if use_homeo {
		for i in 0..<CR_M {
			en: i128 = 0
			base := i * CR_CLS
			for c in 0..<CR_CLS {
				v := i128(dn.s[base + c])
				en += -v if v < 0 else v
			}
			if en > i128(GDA2_Q20_ONE) * 3 {
				dn.a_buf[i] = GDA2_Q20_ONE - (GDA2_Q20_ONE >> 4)
			} else {
				dn.a_buf[i] = GDA2_Q20_ONE
			}
		}
	}

	// QST Cryostasis drives GDA2's independent erase (b_t) and write (w_t) gates!
	if use_qst {
		b0 := int(zk.idx[0])
		if pred == want {
			if dn.key_susp[b0] > 0 { dn.key_susp[b0] -= 1 }
			if dn.key_strk[b0] < 15 { dn.key_strk[b0] += 1 }
			if dn.key_strk[b0] >= 3 { dn.key_lock[b0] = 1 }
			if dn.key_lock[b0] != 0 {
				for ib in 0..<CR_ACT { dn.b_buf[int(zk.idx[ib])] = 0 }
				for c in 0..<CR_CLS { dn.w_buf[c] = 0 }
			}
		} else {
			dn.key_strk[b0] = 0
			if dn.key_lock[b0] != 0 {
				dn.key_susp[b0] += 1
				if dn.key_susp[b0] >= 3 {
					dn.key_lock[b0] = 0
					dn.key_susp[b0] = 0
				} else {
					for ib in 0..<CR_ACT { dn.b_buf[int(zk.idx[ib])] = 0 }
					for c in 0..<CR_CLS { dn.w_buf[c] = 0 }
				}
			}
		}
	}

	inp := attn.GDA2_Step_Inputs{
		q     = dn.q_buf[:],
		k     = dn.k_buf[:],
		v     = dn.v_buf[:],
		alpha = dn.a_buf[:],
		b     = dn.b_buf[:],
		w     = dn.w_buf[:],
	}
	if attn.attn_gda2_step_q20(dn.s[:], CR_M, CR_CLS, inp, dn.e_buf[:], dn.r_buf[:], dn.z_buf[:], dn.out_buf[:]) {
		dn.overflows += 1
	}

	// DENDRITE: maintain sparse active-feature connectivity mask on S_t rows
	if use_dend {
		for ib in 0..<CR_ACT {
			b := int(zk.idx[ib])
			dn.key_mask[b] |= u8(1) << uint(want)
			dn.key_age[b][want] = 0
			base := b * CR_CLS
			for c in 0..<CR_CLS {
				if c == want { continue }
				sv := dn.s[base + c]
				if ((dn.key_mask[b] & (u8(1) << uint(c))) != 0) && sv < (GDA2_Q20_ONE >> 4) && sv > -(GDA2_Q20_ONE >> 4) {
					if dn.key_age[b][c] < 255 { dn.key_age[b][c] += 1 }
					if dn.key_age[b][c] >= 12 {
						dn.key_mask[b] &= ~(u8(1) << uint(c))
						dn.s[base + c] = 0
					}
				}
			}
		}
	}
}

cr_dn_count_nz :: proc "contextless" (dn: ^Cr_DeltaNet, sparse: bool) -> (nz: u64, state_bytes: u64) {
	for b in 0..<CR_M {
		base := b * CR_CLS
		for c in 0..<CR_CLS {
			if sparse && ((dn.key_mask[b] & (u8(1) << uint(c))) == 0) { continue }
			if dn.s[base + c] != 0 { nz += 1 }
		}
	}
	sb: u64 = CR_M * CR_CLS * 8
	if sparse { sb = nz * 8 + CR_M }
	return nz, sb
}
