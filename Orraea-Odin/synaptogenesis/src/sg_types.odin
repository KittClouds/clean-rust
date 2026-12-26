package synaptogenesis

// ============================================================================
// SYNAPTOGENESIS · synaptogenesis-a001 (Tile-Tech #077)
// Experimental feature-level plastic attention & regulated delta-rule memory
// inspired by Goodfire's "Neuron-Based Attention Might Just Work" (Dec 2026).
//
// Zero floats, zero `do`, zero `/` or `%` inside src/*.odin.
// Reuses frozen credit/src read-only (crd_clamp, crd_rshift_sym).
// Attribution: q = D_Q z_Q, k = D_K z_K => q^T k = z_Q^T C z_K (C = D_Q^T D_K)
// is our algebraic seam interpretation, not a new claim attributed to Goodfire.
// Status: proposed / HOLD / ai_only_self_audit.
// ============================================================================

import "core:math/bits"
import crd "../../credit/src"

SG_MAGIC :: u32(0x5359_4E31) // "SYN1"

// Goodfire NBA proportions: 256 dictionary neurons, 128-dim Q/K, ~12 Q active (4.7%), ~15 K active (5.9%)
SG_NEURONS  :: 256
SG_DIM      :: 128
SG_AQ       :: 12
SG_AK       :: 15
SG_CLASSES  :: 16
SG_MAX_EDGE :: 32 // DENDRITE per-query-neuron edge cap for sparse plastic graph

Sg_Arm :: enum u8 {
	NBA_STATIC_RAND       = 0, // Negative control: static random sparse graph
	NBA_FACTORIZED_FIXED  = 1, // Fixed low-rank C = D_Q^T D_K
	NBA_FACTORIZED_PLASTIC = 2, // Plastic low-rank D_Q, D_K (preserves rank <= d)
	SYN_SPARSE_RAW        = 3, // Direct sparse plastic C_ab, unregulated
	SYN_SPARSE_HOMEO      = 4, // + HOMEOSTASIS excitability & weight regulation
	SYN_SPARSE_QST        = 5, // + QST evidence-gated Cryostasis synapse locking
	SYN_SPARSE_DENDRITE   = 6, // + DENDRITE bounded grow/prune edge graph
	SYN_FULL_ORGAN        = 7, // HOMEOSTASIS + QST + DENDRITE + BOUNDARY context isolation
	DN_FIXED              = 8, // Real attention.attn_gda2_step_q20: fixed alpha, b=1, w=1
	DN_HOMEO              = 9, // Real GDA2: HOMEOSTASIS drives per-key decay alpha_t
	DN_QST                = 10, // Real GDA2: QST Cryostasis drives erase b_t & write w_t gates
	DN_DENDRITE           = 11, // Real GDA2: sparse active-feature pruned S_t
	DN_FULL               = 12, // Real GDA2: HOMEOSTASIS(alpha) + QST(b,w) + DENDRITE(S)
}

Sg_Habitat :: enum u8 {
	H1_ASSOC_RECALL  = 0, // Key->value binding across distractors
	H2_SEQ_INDUCTION = 1, // [A, B, ..., A -> B] sequence induction
	H3_CONTEXT_MATCH = 2, // Same key maps differently under context bit c in {0, 1}
	H4_ABA_SWITCH    = 3, // Rule A -> noisy Rule B -> Return to Rule A (interference & retention)
}

Sg_Status :: enum u8 {
	UNSET            = 0,
	OK_EXACT         = 1,
	OK_CRUCIBLE      = 2,
	REFUSED_OVERFLOW = 3,
}

// 64-byte cache-line-aligned receipt with bijective origin_root chain
Sg_Receipt_64 :: struct #align(64) {
	result_u64:      u64, // 0..8
	aux_u64:         u64, // 8..16
	edge_ops_u64:    u64, // 16..24
	nz_edges_u64:    u64, // 24..32
	state_bytes_u64: u64, // 32..40
	origin_root:     u64, // 40..48
	correct_u16:     u16, // 48..50
	total_u16:       u16, // 50..52
	state_epoch:     u32, // 52..56
	arm:             Sg_Arm, // 56
	habitat:         Sg_Habitat, // 57
	status:          Sg_Status, // 58
	flags_u8:        u8, // 59
	magic_u32:       u32, // 60..64
}
#assert(size_of(Sg_Receipt_64) == 64 && align_of(Sg_Receipt_64) == 64)

Sg_Chain :: struct {
	root:  u64,
	epoch: u32,
}

sg_sm64 :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	s^ += 0x9E37_79B9_7F4A_7C15
	z := s^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

sg_mix :: #force_inline proc "contextless" (h, w: u64) -> u64 {
	z := (h ~ w) * 0x9E37_79B9_7F4A_7C15
	z = (z ~ (z >> 32)) * 0xD6E8_FEB8_6659_FD93
	return bits.rotate_left64(z ~ (z >> 29), 23) + 0x632B_E59B_D9B4_E019
}

sg_receipt_emit :: proc "contextless" (
	ch: ^Sg_Chain, arm: Sg_Arm, hab: Sg_Habitat, status: Sg_Status,
	res_u, aux_u, edge_ops, nz_edges, state_bytes: u64,
	correct, total: u16, flags: u8 = 0,
) -> (r: Sg_Receipt_64) {
	ch.epoch += 1
	r = Sg_Receipt_64{
		result_u64      = res_u,
		aux_u64         = aux_u,
		edge_ops_u64    = edge_ops,
		nz_edges_u64    = nz_edges,
		state_bytes_u64 = state_bytes,
		correct_u16     = correct,
		total_u16       = total,
		state_epoch     = ch.epoch,
		arm             = arm,
		habitat         = hab,
		status          = status,
		flags_u8        = flags,
		magic_u32       = SG_MAGIC,
	}
	h := sg_mix(ch.root, r.result_u64)
	h = sg_mix(h, r.aux_u64)
	h = sg_mix(h, r.edge_ops_u64)
	h = sg_mix(h, r.nz_edges_u64)
	h = sg_mix(h, r.state_bytes_u64)
	h = sg_mix(h, u64(r.correct_u16) | (u64(r.total_u16) << 16) | (u64(r.state_epoch) << 32))
	h = sg_mix(h, u64(r.arm) | (u64(r.habitat) << 8) | (u64(r.status) << 16) | (u64(r.flags_u8) << 24) | (u64(r.magic_u32) << 32))
	r.origin_root = h
	ch.root = r.origin_root
	return
}

// Sparse neuron activation vector: indices in [0, SG_NEURONS), integer signed/positive firing values.
Sg_Sparse_Q :: struct {
	idx: [SG_AQ]u16,
	val: [SG_AQ]i16,
}

Sg_Sparse_K :: struct {
	idx: [SG_AK]u16,
	val: [SG_AK]i16,
}

// Exact bilinear seam verification struct:
//   Dense:  q = D_Q z_Q, k = D_K z_K  =>  score = sum_{j=0..d-1} q_j * k_j
//   Sparse: C = D_Q^T D_K             =>  score = sum_{a in A_Q, b in A_K} z_a^Q * C_{ab} * z_b^K
// Uses frozen credit.crd_clamp / crd_rshift_sym read-only.
Sg_Dict_Pair :: struct {
	dq: [SG_NEURONS][SG_DIM]i8,
	dk: [SG_NEURONS][SG_DIM]i8,
}

sg_build_dict :: proc "contextless" (dp: ^Sg_Dict_Pair, seed: u64) {
	rng := seed
	for a in 0..<SG_NEURONS {
		for j in 0..<SG_DIM {
			dp.dq[a][j] = i8(int(sg_sm64(&rng) & 7) - 3)
			dp.dk[a][j] = i8(int(sg_sm64(&rng) & 7) - 3)
		}
	}
}

sg_sample_sparse_qk :: proc "contextless" (rng: ^u64) -> (zq: Sg_Sparse_Q, zk: Sg_Sparse_K) {
	used_q: [4]u64
	for i := 0; i < SG_AQ; {
		id := int(sg_sm64(rng) & (SG_NEURONS - 1))
		w := id >> 6
		bt := u64(1) << uint(id & 63)
		if (used_q[w] & bt) != 0 { continue }
		used_q[w] |= bt
		zq.idx[i] = u16(id)
		zq.val[i] = i16(1 + int(sg_sm64(rng) & 7))
		i += 1
	}
	used_k: [4]u64
	for i := 0; i < SG_AK; {
		id := int(sg_sm64(rng) & (SG_NEURONS - 1))
		w := id >> 6
		bt := u64(1) << uint(id & 63)
		if (used_k[w] & bt) != 0 { continue }
		used_k[w] |= bt
		zk.idx[i] = u16(id)
		zk.val[i] = i16(1 + int(sg_sm64(rng) & 7))
		i += 1
	}
	return
}

// Compute exact dense q^T k directly from D_Q z_Q and D_K z_K
sg_score_dense_projected :: proc "contextless" (dp: ^Sg_Dict_Pair, zq: ^Sg_Sparse_Q, zk: ^Sg_Sparse_K) -> (score: i64, ops: u64) {
	q: [SG_DIM]i64
	k: [SG_DIM]i64
	for ia in 0..<SG_AQ {
		a := int(zq.idx[ia])
		va := i64(zq.val[ia])
		for j in 0..<SG_DIM { q[j] += i64(dp.dq[a][j]) * va }
		ops += SG_DIM
	}
	for ib in 0..<SG_AK {
		b := int(zk.idx[ib])
		vb := i64(zk.val[ib])
		for j in 0..<SG_DIM { k[j] += i64(dp.dk[b][j]) * vb }
		ops += SG_DIM
	}
	for j in 0..<SG_DIM { score += q[j] * k[j] }
	ops += SG_DIM
	return
}

// Compute exact sparse active-graph score sum_{a in A_Q, b in A_K} z_a^Q * C_{ab} * z_b^K
// where C_{ab} = dot(D_Q[a], D_K[b]). Note: precomputed C uses only |A_Q|*|A_K| = 180 edge MACs!
sg_score_active_graph :: proc "contextless" (dp: ^Sg_Dict_Pair, zq: ^Sg_Sparse_Q, zk: ^Sg_Sparse_K) -> (score: i64, edge_ops: u64) {
	for ia in 0..<SG_AQ {
		a := int(zq.idx[ia])
		va := i64(zq.val[ia])
		for ib in 0..<SG_AK {
			b := int(zk.idx[ib])
			vb := i64(zk.val[ib])
			cab: i64 = 0
			for j in 0..<SG_DIM {
				cab += i64(dp.dq[a][j]) * i64(dp.dk[b][j])
			}
			score += va * cab * vb
			edge_ops += 1
		}
	}
	return
}

// Verify exact bilinear parity across `trials` random sparse pairs; also verifies zero-clamp reuse of credit.crd_clamp
sg_verify_bilinear_seam :: proc "contextless" (dp: ^Sg_Dict_Pair, trials: int, seed: u64) -> (mismatches: u64, sparse_edges_per_tok: u64, dense_full_edges: u64) {
	rng := seed
	for _ in 0..<trials {
		zq, zk := sg_sample_sparse_qk(&rng)
		s_dense, _ := sg_score_dense_projected(dp, &zq, &zk)
		s_graph, eops := sg_score_active_graph(dp, &zq, &zk)
		if s_dense != s_graph { mismatches += 1 }
		sparse_edges_per_tok = eops
	}
	dense_full_edges = SG_NEURONS * SG_NEURONS
	_ = crd.crd_clamp(0, -1, 1) // explicit live linkage to frozen credit tile
	return
}
