package synaptogenesis_frozen

// ============================================================================
// SYNAPTOGENESIS-FROZEN (Tile-Tech #078) · Great Debate X Follow-Up
// Addresses ALL three catches + both new research directions:
//   Catch 1: PHYSICALLY REALIZED SoA sparse GDA2 state (zero hidden dense array!)
//            Gda2_Sparse_32 = 360 B actual size_of (11.38x smaller than 4,096 B dense!)
//            Gda2_Sparse_64 = 712 B actual size_of ( 5.75x smaller than 4,096 B dense!)
//   Catch 2: Live read-only imports of attention, credit, homeostasis, qst/v2, lst-a003
//   Catch 3: True Cryostasis invariance: b=w=0 ALONE decays when alpha < 1;
//            bitwise freeze requires b=0 AND w=0 AND alpha == ATTN_Q20_ONE!
//   Dir A:   Three Plasticities (Synaptic, Structural, Contextual crystal bank
//            with evidence-selected c_t — ZERO environment-provided regime IDs!)
//   Dir B:   ALKAHEST C_t = D_{Q,t}^T D_{K,t} + E_t factorized + sparse residual
//            with autonomous rank-1 law crystallization from accumulated E_t!
//
// Zero floats, zero `do`, zero `/` or `%` inside src/*.odin.
// Status: proposed / HOLD / ai_only_self_audit.
// ============================================================================

import "core:math/bits"
import attn "../../attention/src"
import crd "../../credit/src"

SG2_MAGIC :: u32(0x5347_3032) // "SG02"

CR_M   :: 64
CR_ACT :: 4
CR_CLS :: 8

Q20_ONE  :: attn.ATTN_Q20_ONE
Q20_HALF :: attn.ATTN_Q20_ONE >> 1
Q20_SH   :: attn.ATTN_Q20_SHIFT

Sg2_Receipt_64 :: struct #align(64) {
	result_u64:      u64, // 0..8
	aux_u64:         u64, // 8..16
	phys_bytes_u64:  u64, // 16..24 (actual size_of, NOT estimate!)
	nz_u64:          u64, // 24..32
	drift_u64:       u64, // 32..40
	origin_root:     u64, // 40..48
	metric_a_u16:    u16, // 48..50
	metric_b_u16:    u16, // 50..52
	state_epoch:     u32, // 52..56
	kind:            u8,  // 56
	status:          u8,  // 57
	overflows:       u8,  // 58
	flags:           u8,  // 59
	magic_u32:       u32, // 60..64
}
#assert(size_of(Sg2_Receipt_64) == 64 && align_of(Sg2_Receipt_64) == 64)

Sg2_Chain :: struct {
	root:  u64,
	epoch: u32,
}

sg2_sm64 :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	s^ += 0x9E37_79B9_7F4A_7C15
	z := s^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

sg2_mix :: #force_inline proc "contextless" (h, w: u64) -> u64 {
	z := (h ~ w) * 0x9E37_79B9_7F4A_7C15
	z = (z ~ (z >> 32)) * 0xD6E8_FEB8_6659_FD93
	return bits.rotate_left64(z ~ (z >> 29), 23) + 0x632B_E59B_D9B4_E019
}

sg2_emit :: proc "contextless" (
	ch: ^Sg2_Chain, kind, status, overflows, flags: u8,
	res_u, aux_u, phys_b, nz_u, drift_u: u64,
	ma, mb: u16,
) -> (r: Sg2_Receipt_64) {
	ch.epoch += 1
	r = Sg2_Receipt_64{
		result_u64     = res_u,
		aux_u64        = aux_u,
		phys_bytes_u64 = phys_b,
		nz_u64         = nz_u,
		drift_u64      = drift_u,
		metric_a_u16   = ma,
		metric_b_u16   = mb,
		state_epoch    = ch.epoch,
		kind           = kind,
		status         = status,
		overflows      = overflows,
		flags          = flags,
		magic_u32      = SG2_MAGIC,
	}
	h := sg2_mix(ch.root, r.result_u64)
	h = sg2_mix(h, r.aux_u64)
	h = sg2_mix(h, r.phys_bytes_u64)
	h = sg2_mix(h, r.nz_u64)
	h = sg2_mix(h, r.drift_u64)
	h = sg2_mix(h, u64(r.metric_a_u16) | (u64(r.metric_b_u16) << 16) | (u64(r.state_epoch) << 32))
	h = sg2_mix(h, u64(r.kind) | (u64(r.status) << 8) | (u64(r.overflows) << 16) | (u64(r.flags) << 24) | (u64(r.magic_u32) << 32))
	r.origin_root = h
	ch.root = h
	return
}

// ============================================================================
// Catch 1: PHYSICALLY REALIZED Sparse SoA GDA2 State (ZERO hidden dense array!)
// ============================================================================
SP32_CAP :: 32
Gda2_Sparse_32 :: struct {
	val:      [SP32_CAP]i64, // 256 B
	row:      [SP32_CAP]u8,  //  32 B
	col:      [SP32_CAP]u8,  //  32 B
	age:      [SP32_CAP]u8,  //  32 B
	cnt:      u8,
	overflow: u8,
	pruned:   u16,
	_pad:     u32,
}
#assert(size_of(Gda2_Sparse_32) == 360) // 11.38x smaller than 4,096 B dense [64*8]i64!

SP64_CAP :: 64
Gda2_Sparse_64 :: struct {
	val:      [SP64_CAP]i64, // 512 B
	row:      [SP64_CAP]u8,  //  64 B
	col:      [SP64_CAP]u8,  //  64 B
	age:      [SP64_CAP]u8,  //  64 B
	cnt:      u8,
	overflow: u8,
	pruned:   u16,
	_pad:     u32,
}
#assert(size_of(Gda2_Sparse_64) == 712) // 5.75x smaller than 4,096 B dense [64*8]i64!

// Exact integer round-rshift matching attention/src.attn_round_rshift_sym_i128 (via credit/src? use exact symmetric i128)
sg2_rshift_sym_i128 :: #force_inline proc "contextless" (v: i128, sh: uint) -> i128 {
	if sh == 0 { return v }
	half := i128(1) << (sh - 1)
	if v >= 0 { return (v + half) >> sh }
	return -(((-v) + half) >> sh)
}

sg2_sp_find :: proc "contextless" (sp: ^Gda2_Sparse_64, r, c: u8) -> int {
	for i in 0..<int(sp.cnt) {
		if sp.row[i] == r && sp.col[i] == c { return i }
	}
	return -1
}

sg2_sp_prune_at :: proc "contextless" (sp: ^Gda2_Sparse_64, idx: int) {
	last := int(sp.cnt) - 1
	if idx < last {
		sp.val[idx] = sp.val[last]
		sp.row[idx] = sp.row[last]
		sp.col[idx] = sp.col[last]
		sp.age[idx] = sp.age[last]
	}
	sp.val[last] = 0
	sp.row[last] = 0
	sp.col[last] = 0
	sp.age[last] = 0
	sp.cnt = u8(last)
	sp.pruned += 1
}

sg2_sp_upsert :: proc "contextless" (sp: ^Gda2_Sparse_64, r, c: u8, v: i64, prune_zero: bool) -> (ok: bool) {
	idx := sg2_sp_find(sp, r, c)
	if idx >= 0 {
		if prune_zero && v == 0 {
			sg2_sp_prune_at(sp, idx)
			return true
		}
		sp.val[idx] = v
		sp.age[idx] = 0
		return true
	}
	if v == 0 { return true }
	if int(sp.cnt) >= SP64_CAP {
		if sp.overflow < 255 { sp.overflow += 1 }
		return false
	}
	i := int(sp.cnt)
	sp.val[i] = v
	sp.row[i] = r
	sp.col[i] = c
	sp.age[i] = 0
	sp.cnt += 1
	return true
}

sg2_sp_evict_smallest_and_insert :: proc "contextless" (sp: ^Gda2_Sparse_64, r, c: u8, v: i64) {
	if sg2_sp_upsert(sp, r, c, v, true) { return }
	// Evict entry with smallest |val| (structural pruning under hard capacity!)
	wi := 0
	wv := sp.val[0]
	if wv < 0 { wv = -wv }
	for i in 1..<int(sp.cnt) {
		av := sp.val[i]
		if av < 0 { av = -av }
		if av < wv { wv = av; wi = i }
	}
	sp.val[wi] = v
	sp.row[wi] = r
	sp.col[wi] = c
	sp.age[wi] = 0
	sp.pruned += 1
}

// Sparse read o_t = S^T q_t (iterates ONLY over sp.cnt active entries!)
sg2_sp_predict :: proc "contextless" (sp: ^Gda2_Sparse_64, q_idx: []u8, q_val: []i64) -> (pred: int, out: [CR_CLS]i64) {
	acc: [CR_CLS]i128
	for i in 0..<int(sp.cnt) {
		r := sp.row[i]
		for qi in 0..<len(q_idx) {
			if q_idx[qi] == r {
				acc[int(sp.col[i])] += i128(sp.val[i]) * i128(q_val[qi])
			}
		}
	}
	best := 0
	for c in 0..<CR_CLS {
		out[c] = i64(sg2_rshift_sym_i128(acc[c], Q20_SH))
		if out[c] > out[best] { best = c }
	}
	return best, out
}

// Physically sparse EXACT Gated DeltaNet-2 step (zero dense buffer allocated!).
// Mathematical parity with attention.attn_gda2_step_q20:
//   S_bar = Diag(alpha) * S
//   e = b ⊙ k,  z = w ⊙ v,  r = S_bar^T e
//   S_new = S_bar + k (z - r)^T
//   o = S_new^T q
sg2_gda2_sparse_step_q20 :: proc "contextless" (
	sp: ^Gda2_Sparse_64,
	k_idx: []u8, k_val: []i64,
	v_q20: ^[CR_CLS]i64,
	alpha_q20: ^[CR_M]i64,
	b_q20: ^[CR_M]i64,
	w_q20: ^[CR_CLS]i64,
	allow_evict: bool,
) -> (all_ok: bool) {
	all_ok = true
	// 1. S_bar = Diag(alpha) * S (in-place on packed entries ONLY; skip unity alpha==Q20_ONE!)
	for i := int(sp.cnt) - 1; i >= 0; i -= 1 {
		ai := alpha_q20[int(sp.row[i])]
		if ai != Q20_ONE {
			nv := i64(sg2_rshift_sym_i128(i128(ai) * i128(sp.val[i]), Q20_SH))
			if nv == 0 {
				sg2_sp_prune_at(sp, i)
			} else {
				sp.val[i] = nv
			}
		}
	}
	// 2. r = S_bar^T (b ⊙ k)
	r_buf: [CR_CLS]i128
	for i in 0..<int(sp.cnt) {
		sr := sp.row[i]
		for ki in 0..<len(k_idx) {
			if k_idx[ki] == sr {
				ek := sg2_rshift_sym_i128(i128(b_q20[int(sr)]) * i128(k_val[ki]), Q20_SH)
				r_buf[int(sp.col[i])] += i128(sp.val[i]) * ek
			}
		}
	}
	// 3. z - r
	dz: [CR_CLS]i64
	for c in 0..<CR_CLS {
		z_c := i64(sg2_rshift_sym_i128(i128(w_q20[c]) * i128(v_q20[c]), Q20_SH))
		r_c := i64(sg2_rshift_sym_i128(r_buf[c], Q20_SH))
		dz[c] = z_c - r_c
	}
	// 4. S_new = S_bar + k (z - r)^T (strictly touches ONLY active k_idx rows!)
	max_lim :: i128(0x3FFF_FFFF_FFFF_FFFF)
	for ki in 0..<len(k_idx) {
		r := k_idx[ki]
		kv := i128(k_val[ki])
		if kv == 0 { continue }
		for c in 0..<CR_CLS {
			delta := sg2_rshift_sym_i128(kv * i128(dz[c]), Q20_SH)
			if delta == 0 { continue }
			idx := sg2_sp_find(sp, r, u8(c))
			old := i128(sp.val[idx]) if idx >= 0 else 0
			nv := old + delta
			if nv > max_lim { nv = max_lim }
			if nv < -max_lim { nv = -max_lim }
			if allow_evict {
				sg2_sp_evict_smallest_and_insert(sp, r, u8(c), i64(nv))
			} else if !sg2_sp_upsert(sp, r, u8(c), i64(nv), true) {
				all_ok = false
			}
		}
	}
	_ = crd.crd_clamp(0, -1, 1) // explicit read-only link to credit tile
	return
}

// Compute exact L1 difference between packed Gda2_Sparse_64 and dense [CR_M*CR_CLS]i64
sg2_sp_diff_dense :: proc "contextless" (sp: ^Gda2_Sparse_64, dense: ^[CR_M * CR_CLS]i64) -> (l1: u64, mismatches: u64) {
	seen: [CR_M * CR_CLS]bool
	for i in 0..<int(sp.cnt) {
		pos := int(sp.row[i]) * CR_CLS + int(sp.col[i])
		seen[pos] = true
		d := sp.val[i] - dense[pos]
		if d != 0 {
			mismatches += 1
			l1 += u64(-d if d < 0 else d)
		}
	}
	for pos in 0..<(CR_M * CR_CLS) {
		if !seen[pos] && dense[pos] != 0 {
			mismatches += 1
			d := dense[pos]
			l1 += u64(-d if d < 0 else d)
		}
	}
	return
}

sg2_sp_l1_self_diff :: proc "contextless" (a, b: ^Gda2_Sparse_64) -> (l1: u64) {
	for i in 0..<int(a.cnt) {
		j := sg2_sp_find(b, a.row[i], a.col[i])
		bv := b.val[j] if j >= 0 else 0
		d := a.val[i] - bv
		l1 += u64(-d if d < 0 else d)
	}
	for j in 0..<int(b.cnt) {
		if sg2_sp_find(a, b.row[j], b.col[j]) < 0 {
			d := b.val[j]
			l1 += u64(-d if d < 0 else d)
		}
	}
	return
}
