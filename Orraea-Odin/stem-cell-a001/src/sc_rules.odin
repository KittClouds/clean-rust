package stem_cell_a001

// ============================================================================
// STEM-CELL-A001 · Inherited Local Cell Rules (b = 0..8 Bits)
//
// Strict anti-cheating invariants:
//   1. Every cell in a population starts at identical state m = 0.
//   2. Every cell obeys the exact same local update rule taking ONLY (x, r, s, m)
//      (where s is the local sub-threshold substrate probe bit, or 0 if isolated).
//   3. Zero hidden task IDs, zero target-mask access inside cell rules, zero
//      exhaustive search disguised as local learning.
//   4. Individual cell memory m is explicitly masked to `(1 << b) - 1` after
//      every update so no hidden extra bits can ever exist in a b-bit cell!
//
// Zero TwinTsugi, zero floats, zero `do`, zero hardware `/` or `%`.
// ============================================================================

bit_mask_u16 :: #force_inline proc "contextless" (b: u32) -> u16 {
	if b == 0 { return 0 }
	return u16((u32(1) << b) - 1)
}

// ============================================================================
// SC-G0 · Exact Reproduction of Lacey's Act 1 Exhaustive 1-Bit Baseline
//   Identical m = 0, x in {0,1}, r in {0,1}
//   Update: m = (f >> (4*m + 2*x + r)) & 1, f in 0..255
//   Output: y = (g >> (2*m + x)) & 1,       g in 0..15
//   Evaluated frozen (teacher absent) after both orders (0,1) and (1,0),
//   repeated for epochs in {1, 2, 4}.
// ============================================================================
run_sc_g0_baseline :: proc "contextless" (rep: ^Sc_Report) -> (ops: u64) {
	run_epoch :: proc "contextless" (epochs: int) -> (hist: [5]u32, ops_e: u64) {
		orders := [2][2]u8{{0, 1}, {1, 0}}
		for f := u32(0); f < 256; f += 1 {
			for g := u32(0); g < 16; g += 1 {
				acq: u32 = 0
				for tgt := u8(0); tgt < 4; tgt += 1 {
					ok := true
					for oi := 0; oi < 2; oi += 1 {
						m: u32 = 0
						for _ in 0 ..< epochs {
							for xi := 0; xi < 2; xi += 1 {
								x := u32(orders[oi][xi])
								r := u32((tgt >> x) & 1)
								m = (f >> ((m << 2) | (x << 1) | r)) & 1
								ops_e += 1
							}
						}
						// Frozen teacher-absent eval on both inputs
						for x := u32(0); x < 2; x += 1 {
							y := (g >> ((m << 1) | x)) & 1
							ops_e += 1
							if y != u32((tgt >> x) & 1) {
								ok = false
								break
							}
						}
						if !ok { break }
					}
					if ok { acq += 1 }
				}
				hist[acq] += 1
			}
		}
		return hist, ops_e
	}

	op1, op2, op4: u64
	rep.g0_ep1_hist, op1 = run_epoch(1)
	rep.g0_ep2_hist, op2 = run_epoch(2)
	rep.g0_ep4_hist, op4 = run_epoch(4)
	ops += op1 + op2 + op4

	// Two-bit direct truth-table control:
	// m = (m & ~(1<<x)) | (r<<x), all 4 unary targets x all 254 length-8 input sequences containing both 0 and 1!
	exact: u32 = 0
	total: u32 = 0
	for tgt := u8(0); tgt < 4; tgt += 1 {
		for seq := u32(1); seq < 255; seq += 1 { // 0x00 (all 0s) and 0xFF (all 1s) excluded -> 254 sequences
			total += 1
			m: u16 = 0
			for step := u32(0); step < 8; step += 1 {
				x := u8((seq >> step) & 1)
				r := (tgt >> x) & 1
				m = (m & ~(u16(1) << x)) | (u16(r) << x)
				m &= bit_mask_u16(2)
				ops += 1
			}
			// Frozen eval
			y0 := u8(m & 1)
			y1 := u8((m >> 1) & 1)
			ops += 2
			if y0 == (tgt & 1) && y1 == ((tgt >> 1) & 1) {
				exact += 1
			}
		}
	}
	rep.g0_two_bit_exact = exact
	rep.g0_two_bit_total = total

	exp1 := [5]u32{1412, 2424, 260, 0, 0}
	exp2 := [5]u32{1332, 2584, 180, 0, 0}
	rep.g0_exact_match = (rep.g0_ep1_hist == exp1) && (rep.g0_ep2_hist == exp2) && (rep.g0_ep4_hist == exp2) && (exact == 1016) && (total == 1016)
	return ops
}

// ============================================================================
// ISOLATED CELL RULE 1: Local Direct Table (b = 0..8 bits)
//   Stores bit r into slot x if x < b; defaults out-of-budget inputs to 0.
//   Strictly masks m to b bits. Identical initial m = 0.
// ============================================================================
iso_table_train :: #force_inline proc "contextless" (m: ^u16, b: u32, x, r: u8) {
	if u32(x) < b {
		mask := u16(1) << x
		m^ = (m^ & ~mask) | (u16(r & 1) << x)
	}
	m^ &= bit_mask_u16(b)
}

iso_table_eval :: #force_inline proc "contextless" (m: u16, b: u32, x: u8) -> u8 {
	if u32(x) < b { return u8((m >> x) & 1) }
	return 0
}

// ============================================================================
// ISOLATED CELL RULE 2: Local Integer Perceptron (4-bit and 8-bit)
//   Strictly local error-driven weight update packed into exact b bits:
//     - 4-bit: 4 x 1-bit sign weights w_i in {-1, +1} (bit 0 -> -1, bit 1 -> +1)
//     - 8-bit: 4 x 2-bit signed weights w_i in {-2, -1, 0, +1} (stored as w_i + 2 in 0..3; init 0 => raw 0xAA?
//              No: to guarantee IDENTICAL initial m = 0, encode 0 -> 0, 1 -> +1, 2 -> -2, 3 -> -1 (2's complement mod 4)!)
// ============================================================================
perc_4b_eval :: proc "contextless" (m: u16, x: u8) -> u8 {
	score: i32 = 0
	for i := u32(0); i < 3; i += 1 {
		si: i32 = 1 if ((x >> i) & 1) != 0 else -1
		wi: i32 = 1 if ((m >> i) & 1) != 0 else -1
		score += wi * si
	}
	wb: i32 = 1 if ((m >> 3) & 1) != 0 else -1
	score += wb
	return u8(1) if score >= 0 else u8(0)
}

perc_4b_train :: proc "contextless" (m: ^u16, x, r: u8) {
	y := perc_4b_eval(m^, x)
	if y == (r & 1) { return }
	dr: i32 = 1 if (r & 1) != 0 else -1
	nm: u16 = 0
	for i := u32(0); i < 3; i += 1 {
		si: i32 = 1 if ((x >> i) & 1) != 0 else -1
		if dr * si > 0 { nm |= u16(1) << i }
	}
	if dr > 0 { nm |= u16(1) << 3 }
	m^ = nm & bit_mask_u16(4)
}

@(private)
s2_decode :: #force_inline proc "contextless" (code: u16) -> i32 {
	// 2-bit two's complement: 0->0, 1->+1, 2->-2, 3->-1 (so initial m=0 => all weights = 0!)
	c := code & 3
	if c == 0 { return 0 }
	if c == 1 { return 1 }
	if c == 2 { return -2 }
	return -1
}

@(private)
s2_encode :: #force_inline proc "contextless" (v: i32) -> u16 {
	cv := v
	if cv < -2 { cv = -2 }
	if cv > 1 { cv = 1 }
	if cv == 0 { return 0 }
	if cv == 1 { return 1 }
	if cv == -2 { return 2 }
	return 3
}

perc_8b_eval :: proc "contextless" (m: u16, x: u8) -> u8 {
	score: i32 = 0
	for i := u32(0); i < 3; i += 1 {
		si: i32 = 1 if ((x >> i) & 1) != 0 else -1
		wi := s2_decode(m >> (i << 1))
		score += wi * si
	}
	wb := s2_decode(m >> 6)
	score += wb
	return u8(1) if score >= 0 else u8(0)
}

perc_8b_train :: proc "contextless" (m: ^u16, x, r: u8) {
	y := perc_8b_eval(m^, x)
	if y == (r & 1) { return }
	dr: i32 = 1 if (r & 1) != 0 else -1
	nm: u16 = 0
	for i := u32(0); i < 3; i += 1 {
		si: i32 = 1 if ((x >> i) & 1) != 0 else -1
		wi := s2_decode(m^ >> (i << 1)) + dr * si
		nm |= s2_encode(wi) << (i << 1)
	}
	wb := s2_decode(m^ >> 6) + dr
	nm |= s2_encode(wb) << 6
	m^ = nm & bit_mask_u16(8)
}

// ============================================================================
// SUBSTRATE-COUPLED HYBRID RULE ON FIXED PRE-TRAINED SUBSTRATE (b = 0..8)
//   - b = 0: y = s (pure zero-bit expression of pre-trained material!)
//   - b >= 1: bit 0 = global polarity m0 (y_base = s ^ m0).
//             bits 1..(b-1) = local residual XOR patch mask for inputs x < (b-1)!
//   Local update on frozen pre-trained substrate:
//     - If b == 1: on mismatch (y != r), flip polarity bit 0 (`m ^= 1`).
//     - If b >= 2: if x == 0 and mismatch, set polarity bit 0 = s ^ r;
//                  else if x - 1 < b - 1, store exact residual bit `(r ^ (s ^ m0))` at bit `x`!
//   Strictly local (uses ONLY x, r, s, m), identical m = 0 init, masked to b bits!
// ============================================================================
frozen_pre_eval :: #force_inline proc "contextless" (m: u16, b: u32, x, s: u8) -> u8 {
	if b == 0 { return s & 1 }
	pol := u8(m & 1)
	patch: u8 = 0
	if x > 0 && u32(x) < b {
		patch = u8((m >> x) & 1)
	}
	return (s & 1) ~ pol ~ patch
}

frozen_pre_train :: #force_inline proc "contextless" (m: ^u16, b: u32, x, r, s: u8) {
	if b == 0 { return }
	if b == 1 {
		y := (s & 1) ~ u8(m^ & 1)
		if y != (r & 1) { m^ = (m^ ~ 1) & 1 }
		return
	}
	if x == 0 {
		pol := u16((s & 1) ~ (r & 1))
		m^ = (m^ & ~u16(1)) | pol
	} else if u32(x) < b {
		pol := u8(m^ & 1)
		need_patch := u16(((s & 1) ~ pol) ~ (r & 1))
		mask := u16(1) << x
		m^ = (m^ & ~mask) | (need_patch << x)
	}
	m^ &= bit_mask_u16(b)
}

// ============================================================================
// FIRST-BIT SUBSTRATE REGULATORS (Lacey's Prediction Crucible!)
//   All start at identical m = 0, strictly masked to b bits, zero task IDs!
//
//   1. REG_1B_POL (b = 1): bit 0 = polarity (y = s ^ m).
//      - On adaptive substrate: if y == r -> no-op;
//        if m == 0 && s == 0 && r == 1 -> carve(x);
//        if s == 1 && r == 0 (local physical conflict!) -> flip m ^= 1 (instead of futile/corrupting carve!);
//        if m == 1 && y != r -> flip m ^= 1!
//   2. REG_2B_LOCK_POL (b = 2): bit 0 = polarity, bit 1 = locked (consolidated!).
//      - While locked == 0: if s == 0 && r == 1 -> carve(x);
//        if s == 1 && r == 1 (re-encountering an already-carved lane matching teacher!) -> set locked = 1!
//        if s == 1 && r == 0 -> flip polarity & set locked = 1!
//      - Once locked == 1: NEVER carves! On any mismatch y != r, flips polarity bit 0 (`m ^= 1`)!
//   3. REG_1B_LOCK (b = 1): bit 0 = plasticity write-lock gate (m = 0 open, m = 1 sealed).
//      - While m == 0: if s == 0 && r == 1 -> carve(x);
//        if s == 1 && r == 1 (confirming trained material matches!) -> lock m = 1!
//      - Once m == 1: refuses further carving (protects substrate from post-teaching noise bursts!).
//   4. REG_1B_BANK (b = 1): bit 0 = GMN bank selector (Bank 0 = ch 0..3; Bank 1 = ch 4..7).
//      - Reads s = sub_read(bank=m, x).
//      - If s == r -> no-op.
//      - If s == 0 && r == 1 -> carve(bank=m, x).
//      - If s == 1 && r == 0 -> local conflict! Flip bank m ^= 1 (preserves Bank 0 intact!).
//   5. REG_2B_LOCK_BANK (b = 2): bit 0 = bank, bit 1 = current-bank locked.
//      - Locks current bank once an already-carved lane matches r == 1 (second pass confirmation);
//      - On ANY mismatch (s == 1 && r == 0 OR s == 0 && r == 1) while locked -> flips bank bit 0
//        and clears lock bit 1 so the other bank can absorb the new task with ZERO contamination of Bank 0!
// ============================================================================
Reg_Action :: enum u8 {
	NONE  = 0,
	CARVE = 1,
}

reg1b_pol_step :: #force_inline proc "contextless" (m: ^u16, s, r: u8, adaptive: bool) -> Reg_Action {
	pol := u8(m^ & 1)
	y := (s & 1) ~ pol
	if y == (r & 1) { return .NONE }
	if !adaptive {
		m^ = (m^ ~ 1) & 1
		return .NONE
	}
	if pol == 0 && (s & 1) == 0 && (r & 1) == 1 {
		return .CARVE
	}
	// Conflict (s == 1, r == 0) or mismatch while inverted -> flip polarity!
	m^ = (m^ ~ 1) & 1
	return .NONE
}

reg2b_lock_pol_step :: #force_inline proc "contextless" (m: ^u16, s, r: u8) -> Reg_Action {
	pol := u8(m^ & 1)
	locked := u8((m^ >> 1) & 1)
	y := (s & 1) ~ pol
	if locked == 0 {
		if (s & 1) == 1 && (r & 1) == 1 && pol == 0 {
			// Substrate already carved and confirmed -> consolidate lock!
			m^ = (m^ | 2) & 3
			return .NONE
		}
		if (s & 1) == 0 && (r & 1) == 1 && pol == 0 {
			return .CARVE
		}
		if (s & 1) == 1 && (r & 1) == 0 && pol == 0 {
			m^ = (1 | 2) // polarity=1, locked=1
			return .NONE
		}
		return .NONE
	}
	// Locked: never carve! Only flip polarity if y != r.
	if y != (r & 1) {
		m^ = (m^ ~ 1) & 3
	}
	return .NONE
}

reg1b_lock_step :: #force_inline proc "contextless" (m: ^u16, s, r: u8) -> Reg_Action {
	if (m^ & 1) != 0 { return .NONE } // sealed!
	if (s & 1) == 1 && (r & 1) == 1 {
		m^ = 1 // confirmed carved lane -> seal write gate!
		return .NONE
	}
	if (s & 1) == 0 && (r & 1) == 1 {
		return .CARVE
	}
	return .NONE
}

reg1b_bank_step :: #force_inline proc "contextless" (m: ^u16, s, r: u8) -> (act: Reg_Action, bank: u8) {
	bank = u8(m^ & 1)
	if (s & 1) == (r & 1) { return .NONE, bank }
	if (s & 1) == 0 && (r & 1) == 1 { return .CARVE, bank }
	// Conflict (s == 1, r == 0): flip bank without destroying current bank!
	m^ = (m^ ~ 1) & 1
	return .NONE, u8(m^ & 1)
}

reg2b_lock_bank_step :: #force_inline proc "contextless" (m: ^u16, s, r: u8) -> (act: Reg_Action, bank: u8, switched: bool) {
	bank = u8(m^ & 1)
	locked := u8((m^ >> 1) & 1)
	if locked == 0 {
		if (s & 1) == 1 && (r & 1) == 1 {
			m^ = (m^ | 2) & 3 // consolidate current bank!
			return .NONE, bank, false
		}
		if (s & 1) == 0 && (r & 1) == 1 { return .CARVE, bank, false }
		if (s & 1) == 1 && (r & 1) == 0 {
			m^ = (m^ ~ 1) & 1 // switch bank, unlocked
			return .NONE, u8(m^ & 1), true
		}
		return .NONE, bank, false
	}
	// Bank is locked: on ANY mismatch, flip bank and unlock new bank!
	if (s & 1) != (r & 1) {
		m^ = (m^ ~ 1) & 1 // flip bit 0, clear lock bit 1
		return .NONE, u8(m^ & 1), true
	}
	return .NONE, bank, false
}
