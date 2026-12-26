package janus

// ============================================================================
// PANTHEON · JANUS-A001 (Bidirectional Reversible Shadow Organs)
//   Forward tissue:  S_0 -> S_1 -> ... -> S_m
//   Reverse tissue:  R_0 <- R_1 <- ... <- R_L
//   Disagreement:    Delta_t = S_t XOR R_t  (zero oracle, zero floats, zero backprop!)
//
// LIVE read-only donors: palindromia/src, qst-v3/src, credit/src.
// Zero floats, zero gradients, zero `do`, zero `/` or `%` inside src/*.odin.
// Zero edits to any frozen or donor package.
// ============================================================================

import pal "../../palindromia/src"
import q3  "../../qst-v3/src"
import crd "../../credit/src"

JANUS_MAGIC      :: u32(0x4A41_4E01) // "JAN\x01"
JANUS_NUM_RULES  :: 5
JANUS_NUM_KEYS   :: 16
JANUS_ALPHABET   :: JANUS_NUM_RULES * JANUS_NUM_KEYS // 80 distinct bijective organs!
JANUS_HALF_SPACE :: JANUS_ALPHABET * JANUS_ALPHABET  // 6,400 two-organ compositions
JANUS_MAX_LEN    :: 6
JANUS_SEEDS      :: 12

// One compact reversible plastic organ (2 bytes payload -> 80 distinct bijections!).
// Forward: p' = pal.evolve_planes(rule, p ^ key_planes(key), 0, 2)
// Reverse: p  = pal.reverse_planes(rule, p', 2, 2) ^ key_planes(key)
J_Organ :: struct {
	rule: pal.Rule_Mode,
	key:  u8, // 0..15
}

// 64-byte cache-line-aligned summary receipt for every JANUS experiment row.
Janus_Receipt_64 :: struct #align(64) {
	magic_ver:   u32,
	exp_id:      u8,
	arm_id:      u8,
	param_u8:    u8,
	reserved:    u8,
	trials:      u32,
	solved:      u32,
	unseen_ok:   u32,
	unseen_tot:  u32,
	extra_u32:   u32,
	evals_sum:   u64,
	dist_sum:    u64,
	origin_root: u64,
}
#assert(size_of(Janus_Receipt_64) == 64 && align_of(Janus_Receipt_64) == 64)

j_sm64 :: #force_inline proc "contextless" (state: ^u64) -> u64 {
	state^ += 0x9E37_79B9_7F4A_7C15
	z := state^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

j_chain :: #force_inline proc "contextless" (prev, a, b, c: u64) -> u64 {
	h := prev ~ 0xCBF2_9CE4_8422_2325
	h = (h ~ a) * 0x1000_0000_1B3
	h = (h ~ b) * 0x1000_0000_1B3
	h = (h ~ c) * 0x1000_0000_1B3
	h = (h ~ (h >> 33)) * 0xFF51_AFD7_ED55_8CCD
	h = (h ~ (h >> 33)) * 0xC4CE_B9FE_1A85_EC53
	return h ~ (h >> 33)
}

// Convert organ ID (0..79) <-> J_Organ without div or mod!
j_organ_from_id :: #force_inline proc "contextless" (id: int) -> J_Organ {
	r := id >> 4
	k := id & 15
	return J_Organ{rule = pal.Rule_Mode(r), key = u8(k)}
}

j_organ_id :: #force_inline proc "contextless" (o: J_Organ) -> int {
	return (int(o.rule) << 4) | int(o.key & 15)
}

// Deterministic non-uniform 256-bit key planes (key == 0 is zero mask).
j_key_planes :: #force_inline proc "contextless" (key: u8) -> (kp: pal.Planes) {
	if (key & 15) == 0 { return {} }
	rng := u64(0x4A4B_0001) + u64(key & 15) * 0x9E37_79B9_7F4A_7C15
	kp[0] = j_sm64(&rng)
	kp[1] = j_sm64(&rng)
	kp[2] = j_sm64(&rng)
	kp[3] = j_sm64(&rng)
	return
}

// Exact forward evolution of one reversible organ (2 Margolus ticks so every cell mixes!).
j_fwd :: #force_inline proc "contextless" (o: J_Organ, p: pal.Planes) -> pal.Planes {
	return pal.evolve_planes(o.rule, p ~ j_key_planes(o.key), 0, 2)
}

// Exact reverse shadow evolution of one reversible organ: j_rev(o, j_fwd(o, p)) == p!
j_rev :: #force_inline proc "contextless" (o: J_Organ, p: pal.Planes) -> pal.Planes {
	return pal.reverse_planes(o.rule, p, 2, 2) ~ j_key_planes(o.key)
}

// Run a chain of n organs forward: S_0 -> S_1 -> ... -> S_n.
j_chain_fwd :: proc "contextless" (organs: []J_Organ, x: pal.Planes, states: []pal.Planes = nil) -> pal.Planes {
	p := x
	if len(states) > 0 { states[0] = p }
	for o, i in organs {
		p = j_fwd(o, p)
		if i + 1 < len(states) { states[i + 1] = p }
	}
	return p
}

// Run a chain of n organs backward (shadow tissue!): R_n -> R_{n-1} -> ... -> R_0.
j_chain_rev :: proc "contextless" (organs: []J_Organ, y: pal.Planes, states: []pal.Planes = nil) -> pal.Planes {
	n := len(organs)
	p := y
	if n < len(states) { states[n] = p }
	for i := n - 1; i >= 0; i -= 1 {
		p = j_rev(organs[i], p)
		if i < len(states) { states[i] = p }
	}
	return p
}

// Fast 64-bit structural fingerprint of a 256-bit state (for zero-heap meet-in-the-middle table!).
j_digest64 :: #force_inline proc "contextless" (p: pal.Planes) -> u64 {
	h: u64 = 0xCBF2_9CE4_8422_2325
	h = (h ~ p[0]) * 0x1000_0000_1B3
	h = (h ~ p[1]) * 0x1000_0000_1B3
	h = (h ~ p[2]) * 0x1000_0000_1B3
	h = (h ~ p[3]) * 0x1000_0000_1B3
	h = (h ~ (h >> 33)) * 0xFF51_AFD7_ED55_8CCD
	return h ~ (h >> 33)
}

j_rand_planes :: #force_inline proc "contextless" (rng: ^u64) -> pal.Planes {
	return {j_sm64(rng), j_sm64(rng), j_sm64(rng), j_sm64(rng)}
}

// Pick a random organ id in [0, 80) with zero div/mod.
j_rand_organ_id :: #force_inline proc "contextless" (rng: ^u64) -> int {
	id := int(j_sm64(rng) & 127)
	for id >= JANUS_ALPHABET { id -= JANUS_ALPHABET }
	return id
}

// Open-addressed stack-safe hash table entry for exact Meet-in-the-Middle (16,384 slots, power-of-2!).
J_MITM_CAP  :: 16_384
J_MITM_MASK :: J_MITM_CAP - 1

J_Mitm_Slot :: struct {
	key:   u64,
	val:   u16, // packed (id0 << 8) | id1
	used:  u8,
	_pad:  [5]u8,
}

J_Mitm_Table :: struct {
	slots: [J_MITM_CAP]J_Mitm_Slot,
}

j_mitm_clear :: proc "contextless" (tb: ^J_Mitm_Table) {
	for i in 0..<J_MITM_CAP { tb.slots[i].used = 0 }
}

j_mitm_insert :: proc "contextless" (tb: ^J_Mitm_Table, key: u64, val: u16) {
	idx := int(key & J_MITM_MASK)
	for _ in 0..<J_MITM_CAP {
		if tb.slots[idx].used == 0 {
			tb.slots[idx].key = key
			tb.slots[idx].val = val
			tb.slots[idx].used = 1
			return
		}
		idx = (idx + 1) & J_MITM_MASK
	}
}

j_mitm_find :: proc "contextless" (tb: ^J_Mitm_Table, key: u64) -> (val: u16, ok: bool) {
	idx := int(key & J_MITM_MASK)
	for _ in 0..<J_MITM_CAP {
		if tb.slots[idx].used == 0 { return 0, false }
		if tb.slots[idx].key == key { return tb.slots[idx].val, true }
		idx = (idx + 1) & J_MITM_MASK
	}
	return 0, false
}

// Exact clamp helper (live credit/src wiring!).
j_clamp_score :: #force_inline proc "contextless" (v: i32) -> i32 {
	return crd.crd_clamp(v, -4096, 4096)
}

// Compute QST-V3 signature of a meeting disagreement (maps organ ID into 16-lane Walsh witness).
j_q3_track_organ :: proc "contextless" (tr: ^q3.Tracker, ch: ^q3.Chain, organ_id: int) -> q3.Receipt_64 {
	code := q3.walsh_code(u16(organ_id & 15), 16, 1)[0]
	return q3.step(tr, ch, code)
}
