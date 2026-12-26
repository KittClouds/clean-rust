package pantheon_gw_polymer

import gw "../../../../glasswing-tempest-a002/src"

// ============================================================================
// PANTHEON-GW-POLYMER-a001 · Core Types, Receipt ABI & Zero-Alloc Helpers
// Composes frozen glasswing-tempest-a002/src (zero edits to donor).
// Zero binary-real, zero loop-control keyword, zero division or remainder.
// ============================================================================

Gw_Allotrope :: enum u8 {
	SINGLE_GW          = 0,  // Baseline single 24-bit Glasswing tile
	SERIES_2_STRICT    = 1,  // 2-tile conflict-gated cascade (7/8 gate — noise-fragile control)
	SERIES_2_SAFE      = 2,  // 2-tile conflict-gated cascade (1/2 gate: |bal|*2 < cnt)
	SERIES_3_SAFE      = 3,  // 3-tile conflict-gated cascade (1/2 gate)
	PYRAMID_3_APEX     = 4,  // Naive 3-leaf pyramid on 56 bits (46.0% pair coverage)
	FANO_7_1W_APEX     = 5,  // 7-tile Fano PG(2,2) + Apex (1 C2 wire/leaf = 7b)
	FANO_7_2W_APEX     = 6,  // 7-tile Fano PG(2,2) + Apex (Top-2 C2 wires/leaf = 14b <= 24b)
	STEINER_11_64B     = 7,  // Schonheim-optimal 11-tile 24-bit covering of 64 bits (100% pairs)
	STACK_BLIND_XOR4   = 8,  // Blind 2-layer stack on pure i.i.d. XOR_4 (honest negative wall)
	STACK_COUPLED_XOR4 = 9,  // Multi-task coupled-bank stack (degree doubling on XOR_4)
	RING_DELAY_24B     = 10, // 3-tick shift-register delay-series [u_t, u_{t-1}, u_{t-2}]
	RING_RAW_FB        = 11, // Naive self-feedback y_t from [u_t, s_{t-1}] (symmetry kill control)
	RING_DELTA_FB      = 12, // Delta-feedback ring: latch s_{t-1} + Glasswing learns flip_t = y_t^s_{t-1}
}

Gw_Poly_Status :: enum u8 {
	UNSET              = 0,
	OK_EXACT           = 1,
	OK_CONVERGED       = 2,
	WALL_NO_SIGNAL     = 3,
	DEGRADED_NOISE_ESC = 4,
	REFUSED_CONTRACT   = 5,
}

GWP_FLAG_AUX_SUPERVISED :: u16(1 << 0)
GWP_FLAG_NOISE_STRESS   :: u16(1 << 1)
GWP_FLAG_FSM_PERTURBED  :: u16(1 << 2)
GWP_FLAG_DEGREE_DOUBLE  :: u16(1 << 3)
GWP_FLAG_PAIR_COMPLETE  :: u16(1 << 4)

// Exact 64 bytes (1 cache line, zero dead padding)
Gw_Poly_Receipt_64 :: struct #align (64) {
	tick_u64:           u64,            // 0..8
	state_digest:       u64,            // 8..16
	origin_root:        u64,            // 16..24
	allotrope:          Gw_Allotrope,   // 24
	status:             Gw_Poly_Status, // 25
	flags:              u16,            // 26..28
	n_tiles:            u16,            // 28..30
	input_bits:         u16,            // 30..32
	acc_permille:       u32,            // 32..36
	escalated_permille: u32,            // 36..40
	pair_cov_num:       u32,            // 40..44
	pair_cov_den:       u32,            // 44..48
	work_evals:         u64,            // 48..56
	aux_digest:         u64,            // 56..64
}
#assert(size_of(Gw_Poly_Receipt_64) == 64 && align_of(Gw_Poly_Receipt_64) == 64)

Gw_Poly_Thread :: struct {
	root: u64,
	tick: u64,
}

Gw_Rng :: struct {
	state: u64,
}

gwp_mix64 :: #force_inline proc "contextless" (x: u64) -> u64 {
	z := x
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

gwp_absorb :: #force_inline proc "contextless" (h, w: u64) -> u64 {
	return gwp_mix64((h ~ w) + 0x9e37_79b9_7f4a_7c15)
}

gwp_rng_next :: #force_inline proc "contextless" (r: ^Gw_Rng) -> u64 {
	r.state += 0x9e37_79b9_7f4a_7c15
	return gwp_mix64(r.state)
}

gwp_rng_below :: #force_inline proc "contextless" (r: ^Gw_Rng, bound: u32) -> u32 {
	if bound <= 1 { return 0 }
	return u32((u64(u32(gwp_rng_next(r))) * u64(bound)) >> 32)
}

gwp_receipt_root :: proc "contextless" (previous: u64, r: ^Gw_Poly_Receipt_64) -> u64 {
	words := transmute([8]u64)r^
	h := previous
	for w, i in words {
		if i != 2 {
			h = gwp_absorb(h, w)
		}
	}
	return h
}

gwp_receipt_seal :: proc "contextless" (th: ^Gw_Poly_Thread, r: ^Gw_Poly_Receipt_64) {
	th.tick += 1
	r.tick_u64 = th.tick
	r.origin_root = gwp_receipt_root(th.root, r)
	th.root = r.origin_root
}

gwp_iabs32 :: #force_inline proc "contextless" (v: i32) -> i32 {
	return -v if v < 0 else v
}

gwp_iabs64 :: #force_inline proc "contextless" (v: i64) -> i64 {
	return -v if v < 0 else v
}

// Exact integer floor(num * 1000 / den) using binary restoring shift-subtract (zero `/`)
gwp_permille :: proc "contextless" (num, den: u64) -> u32 {
	if den == 0 { return 0 }
	u := num * 1000
	if u < den { return 0 }
	q: u64 = 0
	sh: uint = 0
	for (den << sh) <= (u >> 1) && sh < 62 { sh += 1 }
	for {
		ds := den << sh
		if u >= ds { u -= ds; q |= u64(1) << sh }
		if sh == 0 { break }
		sh -= 1
	}
	return u32(q)
}

// Compute pair bit in Walsh basis matching gw.gw_bt12_get_c2_off:
// s_a = +1 if bit==1 else -1, so s_a * s_b = +1 iff (a^b)==0, else -1.
gwp_pair_bit :: #force_inline proc "contextless" (x: u32, a, b: u8) -> int {
	ba := (x >> uint(a)) & 1
	bb := (x >> uint(b)) & 1
	return 1 if (ba ~ bb) == 0 else -1
}

gwp_bit_pm1 :: #force_inline proc "contextless" (x: u32, i: int) -> int {
	return 1 if ((x >> uint(i)) & 1) != 0 else -1
}

// Active-bit masked support proposer (prevents unused constant-0 padding bits from
// dominating |m1| on class-imbalanced targets such as AND(a^b,c^d) or FSM flips).
gwp_propose_support_masked :: proc "contextless" (bt: ^gw.GW_BoolTensor12, active_bits: int, nv: int, out_vars: ^[6]u8) {
	sc: [gw.GW_D]i64
	id: [gw.GW_D]int
	ab := active_bits
	if ab > gw.GW_D { ab = gw.GW_D }
	for i in 0 ..< ab {
		id[i] = i
		c1 := gwp_iabs64(i64(bt.m1[i]))
		top1: i64 = 0
		top2: i64 = 0
		for j in 0 ..< ab {
			if j == i { continue }
			v := gwp_iabs64(gw.gw_bt12_get_c2_off(bt, i, j))
			if v > top1 { top2 = top1; top1 = v }
			else if v > top2 { top2 = v }
		}
		sc[i] = c1 + top1 + (top2 >> 1)
	}
	for i in 1 ..< ab {
		ki := id[i]
		kv := sc[ki]
		j := i - 1
		for j >= 0 && (sc[id[j]] < kv || (sc[id[j]] == kv && id[j] > ki)) {
			id[j + 1] = id[j]
			j -= 1
		}
		id[j + 1] = ki
	}
	n_pick := nv if nv <= ab else ab
	for i in 0 ..< n_pick { out_vars[i] = u8(id[i]) }
	for i in n_pick ..< 6 { out_vars[i] = 0 }
	for i in 1 ..< n_pick {
		key := out_vars[i]
		j := i - 1
		for j >= 0 && out_vars[j] > key { out_vars[j + 1] = out_vars[j]; j -= 1 }
		out_vars[j + 1] = key
	}
}
