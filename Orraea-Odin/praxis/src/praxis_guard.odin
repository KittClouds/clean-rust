package praxis

import "core:math/bits"

// ── Deliverable B · Belnap_Guard_256 & Conservative Outer-Carving (PR1-G3) ────
// Exact 64-byte (2 x [4]u64) 3-state truth table over k_ess <= 8 binary features:
//   valid_bits:   proven valid states
//   invalid_bits: proven singleton counterexamples
//   untested:     ~(valid_bits | invalid_bits)
//   Invariant:    (valid_bits & invalid_bits) == 0 always!

Bits_256 :: [4]u64

Belnap_Guard_256 :: struct #align(64) {
	valid_bits:   Bits_256, // 0..32
	invalid_bits: Bits_256, // 32..64
}
#assert(size_of(Belnap_Guard_256) == 64)
#assert(align_of(Belnap_Guard_256) == 64)

Guard_Eval :: enum u8 {
	Certified_Valid   = 0,
	Certified_Invalid = 1,
	Ambiguous         = 2,
}

// 256 B ROM FEAT_MASK_1[8]: bit x of FEAT_MASK_1[b] is 1 iff ((x >> b) & 1) == 1.
build_feat_masks_256 :: proc "contextless" () -> (masks: [8]Bits_256) {
	for b in 0..<8 {
		for x in 0..<256 {
			if ((x >> u32(b)) & 1) != 0 {
				masks[b][x >> 6] |= u64(1) << u32(x & 63)
			}
		}
	}
	return masks
}

FEAT_MASK_1_256 := [8]Bits_256{
	{0xAAAA_AAAA_AAAA_AAAA, 0xAAAA_AAAA_AAAA_AAAA, 0xAAAA_AAAA_AAAA_AAAA, 0xAAAA_AAAA_AAAA_AAAA},
	{0xCCCC_CCCC_CCCC_CCCC, 0xCCCC_CCCC_CCCC_CCCC, 0xCCCC_CCCC_CCCC_CCCC, 0xCCCC_CCCC_CCCC_CCCC},
	{0xF0F0_F0F0_F0F0_F0F0, 0xF0F0_F0F0_F0F0_F0F0, 0xF0F0_F0F0_F0F0_F0F0, 0xF0F0_F0F0_F0F0_F0F0},
	{0xFF00_FF00_FF00_FF00, 0xFF00_FF00_FF00_FF00, 0xFF00_FF00_FF00_FF00, 0xFF00_FF00_FF00_FF00},
	{0xFFFF_0000_FFFF_0000, 0xFFFF_0000_FFFF_0000, 0xFFFF_0000_FFFF_0000, 0xFFFF_0000_FFFF_0000},
	{0xFFFF_FFFF_0000_0000, 0xFFFF_FFFF_0000_0000, 0xFFFF_FFFF_0000_0000, 0xFFFF_FFFF_0000_0000},
	{0, 0xFFFF_FFFF_FFFF_FFFF, 0, 0xFFFF_FFFF_FFFF_FFFF},
	{0, 0, 0xFFFF_FFFF_FFFF_FFFF, 0xFFFF_FFFF_FFFF_FFFF},
}
#assert(size_of(FEAT_MASK_1_256) == 256)

b256_all :: #force_inline proc "contextless" () -> Bits_256 {
	return {~u64(0), ~u64(0), ~u64(0), ~u64(0)}
}

b256_popcnt :: #force_inline proc "contextless" (a: Bits_256) -> u128 {
	return u128(bits.count_ones(a[0])) + u128(bits.count_ones(a[1])) +
		u128(bits.count_ones(a[2])) + u128(bits.count_ones(a[3]))
}

b256_is_zero :: #force_inline proc "contextless" (a: Bits_256) -> bool {
	return (a[0] | a[1] | a[2] | a[3]) == 0
}

// Construct exact compatible subcube S(known_mask, val_bits) in <= 8 bit-ops!
subcube_mask_256 :: proc "contextless" (known_mask: u8, val_bits: u8) -> (s: Bits_256) {
	s = b256_all()
	for b in 0..<8 {
		if ((known_mask >> u32(b)) & 1) == 0 do continue
		fm := FEAT_MASK_1_256[b]
		if ((val_bits >> u32(b)) & 1) != 0 {
			for w in 0..<4 do s[w] &= fm[w]
		} else {
			for w in 0..<4 do s[w] &= ~fm[w]
		}
	}
	return s
}

guard_eval_partial :: proc "contextless" (g: ^Belnap_Guard_256, known_mask, val_bits: u8) -> Guard_Eval {
	s := subcube_mask_256(known_mask, val_bits)
	bad_v: u64 = 0
	bad_i: u64 = 0
	for w in 0..<4 {
		bad_v |= s[w] & ~g.valid_bits[w]
		bad_i |= s[w] & ~g.invalid_bits[w]
	}
	if bad_v == 0 do return .Certified_Valid
	if bad_i == 0 do return .Certified_Invalid
	return .Ambiguous
}

// Conservative Belnap Outer-Carving:
// - ALWAYS strip ENTIRE compatible subcube S from valid_bits (0 false admissions!).
// - Mark invalid_bits |= S ONLY iff popcnt(S) == 1 (exact singleton counterexample!).
guard_carve_counterexample :: proc "contextless" (g: ^Belnap_Guard_256, known_mask, val_bits: u8) {
	s := subcube_mask_256(known_mask, val_bits)
	for w in 0..<4 do g.valid_bits[w] &= ~s[w]
	if b256_popcnt(s) == 1 {
		for w in 0..<4 do g.invalid_bits[w] |= s[w]
	}
}

guard_certify_subcube :: proc "contextless" (g: ^Belnap_Guard_256, known_mask, val_bits: u8) -> bool {
	s := subcube_mask_256(known_mask, val_bits)
	clash: u64 = 0
	for w in 0..<4 do clash |= s[w] & g.invalid_bits[w]
	if clash != 0 do return false // never overwrite a proven counterexample!
	for w in 0..<4 do g.valid_bits[w] |= s[w]
	return true
}

// Zero-loop APORIA EC^2 bit selector directly over [4]u64 subcube!
// Note: conservatively groups .Untested with .Invalid (S_bad = S & ~valid_bits) for soundness.
guard_best_aporia_bit :: proc "contextless" (
	g:          ^Belnap_Guard_256,
	known_mask: u8,
	val_bits:   u8,
) -> (best_bit: int, best_gain: u128, n_conf: u128) {
	s := subcube_mask_256(known_mask, val_bits)
	s_val: Bits_256
	s_bad: Bits_256
	for w in 0..<4 {
		s_val[w] = s[w] & g.valid_bits[w]
		s_bad[w] = s[w] & ~g.valid_bits[w]
	}
	n_conf = b256_popcnt(s_val) * b256_popcnt(s_bad)
	best_bit = -1
	for b in 0..<8 {
		if ((known_mask >> u32(b)) & 1) != 0 do continue
		fm := FEAT_MASK_1_256[b]
		v1, b1, v0, b0: Bits_256
		for w in 0..<4 {
			v1[w] = s_val[w] & fm[w]
			b1[w] = s_bad[w] & fm[w]
			v0[w] = s_val[w] & ~fm[w]
			b0[w] = s_bad[w] & ~fm[w]
		}
		c1 := b256_popcnt(v1) * b256_popcnt(b1)
		c0 := b256_popcnt(v0) * b256_popcnt(b0)
		worst := c1 if c1 > c0 else c0
		gain := n_conf - worst if worst < n_conf else 0
		if best_bit == -1 || gain > best_gain {
			best_gain = gain
			best_bit  = b
		}
	}
	return best_bit, best_gain, n_conf
}

Guard_Report :: struct {
	size_64_exact:          bool,
	parity_valid_popcnt:    u128, // exact 128/256
	parity_errors:          u32,
	partial_eval_ambiguous: bool,
	ec2_picked_bit:         int,  // exact 2
	ec2_gain:               u128, // 1024
	ec2_total_conf:         u128, // 1024
	po_false_admissions:    u32,
	po_sibling_poisoned:    bool,
	po_recovered_exact:     bool,
}

run_pr1_g3_belnap_guard :: proc() -> (rep: Guard_Report) {
	rep.size_64_exact = (size_of(Belnap_Guard_256) == 64 && align_of(Belnap_Guard_256) == 64)

	// 1. Pyrlar's 3-variable parity poison: valid iff (x0 ^ x1 ^ x2 == 0)
	gp := Belnap_Guard_256{valid_bits = b256_all()}
	triples := [4]u8{0b001, 0b010, 0b100, 0b111}
	for tr in triples {
		guard_carve_counterexample(&gp, 0b0000_0111, tr)
	}
	rep.parity_valid_popcnt = b256_popcnt(gp.valid_bits)
	for x in 0..<256 {
		exp_ok := ((x & 1) ~ ((x >> 1) & 1) ~ ((x >> 2) & 1)) == 0
		got_ok := ((gp.valid_bits[x >> 6] >> u32(x & 63)) & 1) != 0
		if exp_ok != got_ok do rep.parity_errors += 1
	}
	// Partial obs: x0=0, x1=1, x2=? -> Ambiguous, EC^2 picks bit 2 with 1024/1024!
	rep.partial_eval_ambiguous = (guard_eval_partial(&gp, 0b011, 0b010) == .Ambiguous)
	rep.ec2_picked_bit, rep.ec2_gain, rep.ec2_total_conf = guard_best_aporia_bit(&gp, 0b011, 0b010)

	// 2. Partial-Observability Outer-Carving Recovery Control:
	//    Bit 0 unobserved -> carves {0, 1} from valid_bits, invalid_bits stays 0!
	gpo := Belnap_Guard_256{valid_bits = b256_all()}
	guard_carve_counterexample(&gpo, 0b1111_1110, 0b0000_0000)
	if guard_eval_partial(&gpo, 0b1111_1111, 0b0000_0001) == .Certified_Valid do rep.po_false_admissions += 1
	if guard_eval_partial(&gpo, 0b1111_1111, 0b0000_0000) == .Certified_Invalid do rep.po_sibling_poisoned = true
	if !b256_is_zero(gpo.invalid_bits) do rep.po_sibling_poisoned = true
	// Singleton recovery: certify 0, refute 1!
	ok_c := guard_certify_subcube(&gpo, 0b1111_1111, 0b0000_0000)
	guard_carve_counterexample(&gpo, 0b1111_1111, 0b0000_0001)
	rep.po_recovered_exact = ok_c &&
		guard_eval_partial(&gpo, 0b1111_1111, 0b0000_0000) == .Certified_Valid &&
		guard_eval_partial(&gpo, 0b1111_1111, 0b0000_0001) == .Certified_Invalid

	return rep
}
