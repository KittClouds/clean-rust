package mahoraga_mimesis_a001

// ============================================================================
// MAHORAGA-MIMESIS-A001 · The 8 Hostile Curse Boxes (Opaque `mimesis.Box` API)
//
// Each curse implements ONLY the opaque `mimesis.Box` interface (`wake`, `step`),
// so neither Mahoraga nor Mimesis ever sees a curse's source code or class ID!
//   C0_NEMESIS_ARITH:  2-step i8 saturating arithmetic `(x ^ 2) + 1` (Mahoraga native!)
//   C1_BENT_6W:        6-in -> 1-out Boolean bent `((a|b)^(c&d))^(e&f)` (.FORMULAS)
//   C2_GF2_LFSR_STATE: 4-in -> 1-out stateful 4-bit GF(2) LFSR (.ODD_EVEN!)
//   C3_MEALY_4STATE:   2-in -> 1-out nonlinear 4-state Mealy lock automaton (.MACHINE!)
//   C4_CHIMERA_SHARED: 6-in -> 2-out hybrid (bit0 = exact C1 bent, bit1 = new quad)
//   C5_BENT_OBFUSCATED: Semantically identical to C1_BENT_6W, written with totally
//                       different algebraic gates -> tests canonical `face()` dedup!
//   C6_WHITE_NOISE:    Pure pseudo-random unpredictable stream (quiescence trap!)
//   C7_STOCHASTIC_12P: C1_BENT_6W + 12.5% stochastic bit flips (honest boundary!)
// ============================================================================

import mim "../../mimesis/src"

Curse_Id :: enum u8 {
	C0_NEMESIS_ARITH   = 0,
	C1_BENT_6W         = 1,
	C2_GF2_LFSR_STATE  = 2,
	C3_MEALY_4STATE    = 3,
	C4_CHIMERA_SHARED  = 4,
	C5_BENT_OBFUSCATED = 5,
	C6_WHITE_NOISE     = 6,
	C7_STOCHASTIC_12P  = 7,
}

Curse_State :: struct {
	id:    Curse_Id,
	state: u64,
	rng:   u64,
	seed:  u64,
}

curse_io_dims :: proc "contextless" (id: Curse_Id) -> (ins, outs: int) {
	switch id {
	case .C0_NEMESIS_ARITH:   return 6, 6
	case .C1_BENT_6W:         return 6, 1
	case .C2_GF2_LFSR_STATE:  return 4, 1
	case .C3_MEALY_4STATE:    return 2, 1
	case .C4_CHIMERA_SHARED:  return 6, 2
	case .C5_BENT_OBFUSCATED: return 6, 1
	case .C6_WHITE_NOISE:     return 6, 1
	case .C7_STOCHASTIC_12P:  return 6, 1
	}
	return 6, 1
}

curse_name :: proc "contextless" (id: Curse_Id) -> string {
	switch id {
	case .C0_NEMESIS_ARITH:   return "C0_NEMESIS_ARITH"
	case .C1_BENT_6W:         return "C1_BENT_6W"
	case .C2_GF2_LFSR_STATE:  return "C2_GF2_LFSR_STATE"
	case .C3_MEALY_4STATE:    return "C3_MEALY_4STATE"
	case .C4_CHIMERA_SHARED:  return "C4_CHIMERA_SHARED"
	case .C5_BENT_OBFUSCATED: return "C5_BENT_OBFUSCATED"
	case .C6_WHITE_NOISE:     return "C6_WHITE_NOISE"
	case .C7_STOCHASTIC_12P:  return "C7_STOCHASTIC_12P"
	}
	return "UNKNOWN"
}

@(private)
curse_wake_cb :: proc "contextless" (inside: rawptr) {
	cs := cast(^Curse_State)inside
	switch cs.id {
	case .C2_GF2_LFSR_STATE:
		cs.state = 0b0101 // non-zero initial GF(2) state
	case .C3_MEALY_4STATE:
		cs.state = 0
	case .C6_WHITE_NOISE, .C7_STOCHASTIC_12P:
		// Intentionally do NOT reset RNG on wake — genuine non-deterministic / noisy world!
		cs.state = 0
	case .C0_NEMESIS_ARITH, .C1_BENT_6W, .C4_CHIMERA_SHARED, .C5_BENT_OBFUSCATED:
		cs.state = 0
	}
}

@(private)
eval_bent6_bit :: #force_inline proc "contextless" (x: u64) -> u64 {
	a := (x >> 0) & 1
	b := (x >> 1) & 1
	c := (x >> 2) & 1
	d := (x >> 3) & 1
	e := (x >> 4) & 1
	f := (x >> 5) & 1
	return ((a | b) ~ (c & d)) ~ (e & f)
}

// Completely different algebraic implementation of the EXACT same Boolean function!
// `(a|b) == a ^ b ^ (a&b)`, plus De Morgan rewrites on `(c&d)` and `(e&f)`!
@(private)
eval_bent6_obfuscated :: #force_inline proc "contextless" (x: u64) -> u64 {
	a := (x >> 0) & 1
	b := (x >> 1) & 1
	c := (x >> 2) & 1
	d := (x >> 3) & 1
	e := (x >> 4) & 1
	f := (x >> 5) & 1
	ab := a ~ b ~ (a & b)
	cd := (~((~c & 1) | (~d & 1))) & 1
	ef := (~((~e & 1) | (~f & 1))) & 1
	return ab ~ cd ~ ef
}

@(private)
curse_step_cb :: proc "contextless" (inside: rawptr, x: u64) -> u64 {
	cs := cast(^Curse_State)inside
	switch cs.id {
	case .C0_NEMESIS_ARITH:
		// Exact 2-step Nemesis law: (x ^ 2) + 1 (6-bit positive domain 0..63, no saturation!)
		xi := i8(x & 63)
		return u64(((xi ~ 2) + 1) & 63)

	case .C1_BENT_6W:
		return eval_bent6_bit(x)

	case .C2_GF2_LFSR_STATE:
		// Pure linear GF(2) 4-bit stateful machine (Mimesis .ODD_EVEN target!):
		//   y = s0 ^ s2 ^ x0 ^ x3
		//   s_next = [s1 ^ x0, s2 ^ x1, s3 ^ x2, s0 ^ s1 ^ x3]
		s := cs.state & 15
		s0 := (s >> 0) & 1; s1 := (s >> 1) & 1; s2 := (s >> 2) & 1; s3 := (s >> 3) & 1
		x0 := (x >> 0) & 1; x1 := (x >> 1) & 1; x2 := (x >> 2) & 1; x3 := (x >> 3) & 1
		y := s0 ~ s2 ~ x0 ~ x3
		ns0 := s1 ~ x0
		ns1 := s2 ~ x1
		ns2 := s3 ~ x2
		ns3 := s0 ~ s1 ~ x3
		cs.state = ns0 | (ns1 << 1) | (ns2 << 2) | (ns3 << 3)
		return y

	case .C3_MEALY_4STATE:
		// Nonlinear 4-state Mealy lock automaton (2 input bits -> 1 output bit, Mimesis .MACHINE target!):
		//   States 0..3 represent lock progress; only emits 1 in state 3 when x == 3,
		//   or state 2 when x == 1, with nonlinear state transitions!
		st := cs.state & 3
		xi := x & 3
		y: u64 = 0
		nst: u64 = 0
		switch st {
		case 0:
			if xi == 1 { nst = 1 } else if xi == 2 { nst = 2 } else { nst = 0 }
			y = 0
		case 1:
			if xi == 3 { nst = 2; y = 1 } else if xi == 0 { nst = 0 } else { nst = 1 }
		case 2:
			if xi == 1 { nst = 3; y = 1 } else if xi == 2 { nst = 0 } else { nst = 1 }
		case 3:
			if xi == 3 { nst = 0; y = 1 } else if xi == 0 { nst = 3; y = 1 } else { nst = 2; y = 0 }
		}
		cs.state = nst
		return y

	case .C4_CHIMERA_SHARED:
		// 6-in -> 2-out hybrid: bit 0 is EXACT C1_BENT_6W (borrowable!), bit 1 is a new 3-term rule `(a&c)^(b&e)^d`
		b0 := eval_bent6_bit(x)
		a := (x >> 0) & 1; b := (x >> 1) & 1; c := (x >> 2) & 1; d := (x >> 3) & 1; e := (x >> 4) & 1
		b1 := (a & c) ~ (b & e) ~ d
		return b0 | (b1 << 1)

	case .C5_BENT_OBFUSCATED:
		return eval_bent6_obfuscated(x)

	case .C6_WHITE_NOISE:
		return mm_rng_next(&cs.rng) & 1

	case .C7_STOCHASTIC_12P:
		// Brand-new unseen 6-wire function `(a&d)^(b&f)^(c|e)` corrupted by 12.5 pct random bit flips!
		a := (x >> 0) & 1; b := (x >> 1) & 1; c := (x >> 2) & 1
		d := (x >> 3) & 1; e := (x >> 4) & 1; f := (x >> 5) & 1
		y := (a & d) ~ (b & f) ~ (c | e)
		if (mm_rng_next(&cs.rng) & 7) == 0 { y ~= 1 }
		return y
	}
	return 0
}

curse_make_box :: proc "contextless" (cs: ^Curse_State, id: Curse_Id, seed: u64) -> mim.Box {
	ins, outs := curse_io_dims(id)
	cs^ = Curse_State{id = id, seed = seed, rng = seed ~ 0xC05E_2026_0001}
	curse_wake_cb(cs)
	return mim.Box{
		ins    = ins,
		outs   = outs,
		inside = cs,
		wake   = curse_wake_cb,
		step   = curse_step_cb,
	}
}
