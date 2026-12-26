package fano_autopoiesis

// General Zero-Float Executable Operator Bytecode VM & Residual-Driven Synthesizer.
// Strictly satisfies the Level-V boundary:
//   - Seed basis contains ONLY {XOR, AND, OR, NOT}.
//   - NONE of the held-out target laws (MAJ3, XNOR2, CARRY, PARITY4, CH_MUX) exist as opcodes!
//   - Newly synthesized Op_Program_16 operators are admitted into the organism's Macro Bank
//     and become reusable 1-instruction primitives (Micro_Op.MACRO) for downstream discovery!

Macro_Bank :: struct {
	progs:  [8]Op_Program_16,
	count:  u8,
	hashes: [8]u64,
}

eval_target :: proc "contextless" (law: Target_Law, x: u8) -> u8 {
	x0 := x & 1
	x1 := (x >> 1) & 1
	x2 := (x >> 2) & 1
	x3 := (x >> 3) & 1
	switch law {
	case .L0_Xor2:
		return x0 ~ x1
	case .L1_Maj3:
		return (x0 & x1) | (x1 & x2) | (x0 & x2)
	case .L2_Xnor2:
		return (x0 ~ x1) ~ 1
	case .L3_Carry:
		return (x0 & (x1 ~ x2)) | (x1 & x2)
	case .L4_Parity4:
		return x0 ~ x1 ~ x2 ~ x3
	case .L5_ChMux:
		return (x0 & x1) ~ ((x0 ~ 1) & x2)
	}
	return 0
}

// Execute a general Op_Program_16 over 4-bit input `x` and optional admitted macro bank.
// Output is always register r7 (or last written dst).
eval_prog :: proc "contextless" (p: ^Op_Program_16, x: u8, bank: ^Macro_Bank = nil) -> u8 {
	reg: [8]u8
	reg[0] = x & 1
	reg[1] = (x >> 1) & 1
	reg[2] = (x >> 2) & 1
	reg[3] = (x >> 3) & 1
	out_reg := u8(0)
	for i in 0..<4 {
		ins := p.ins[i]
		if ins.op == .NOP {
			continue
		}
		d := ins.dst & 7
		if d < 4 {
			d = 4
		}
		a := reg[ins.a & 7]
		b := reg[ins.b & 7]
		switch ins.op {
		case .NOP:
		case .XOR:
			reg[d] = (a ~ b) & 1
		case .AND:
			reg[d] = (a & b) & 1
		case .OR:
			reg[d] = (a | b) & 1
		case .NOT:
			reg[d] = (a ~ 1) & 1
		case .MACRO:
			if bank != nil && ins.a < bank.count {
				sub_x := (reg[0] & 1) | ((reg[1] & 1) << 1) | ((reg[2] & 1) << 2) | ((reg[3] & 1) << 3)
				if (ins.b & 1) == 1 {
					// Permuted wire call: feed (r4, r5, r2, r3) into admitted macro!
					sub_x = (reg[4] & 1) | ((reg[5] & 1) << 1) | ((reg[2] & 1) << 2) | ((reg[3] & 1) << 3)
				}
				reg[d] = eval_prog(&bank.progs[ins.a], sub_x, nil) & 1
			}
		}
		out_reg = reg[d]
	}
	return out_reg & 1
}

prog_digest :: proc "contextless" (p: ^Op_Program_16) -> u64 {
	h := u64(0xCBF2_9CE4_8422_2325)
	for i in 0..<4 {
		ins := p.ins[i]
		h = fa_mix64(h, u64(ins.op) | (u64(ins.dst) << 8) | (u64(ins.a) << 16) | (u64(ins.b) << 24))
	}
	return h
}

prog_len :: proc "contextless" (p: ^Op_Program_16) -> int {
	n := 0
	for i in 0..<4 {
		if p.ins[i].op != .NOP {
			n += 1
		}
	}
	return n
}

macro_admit :: proc "contextless" (bank: ^Macro_Bank, p_in: Op_Program_16) -> bool {
	p := p_in
	dg := prog_digest(&p)
	for i in 0..<int(bank.count) {
		if bank.hashes[i] == dg {
			return false
		}
	}
	if int(bank.count) >= 8 {
		return false
	}
	bank.progs[bank.count] = p
	bank.hashes[bank.count] = dg
	bank.count += 1
	return true
}

// Compute residual truth table mask (bit x = 1 iff pred(x) != target(x) on 16-row 4-bit domain)
residual_mask :: proc "contextless" (target_tt: u16, pred_tt: u16) -> u16 {
	return target_tt ~ pred_tt
}

popcnt16 :: proc "contextless" (v: u16) -> int {
	x := v
	c := 0
	for x != 0 {
		x &= x - 1
		c += 1
	}
	return c
}

// Exact target truth table (bit x = eval_target(law, x))
target_truth_table :: proc "contextless" (law: Target_Law) -> u16 {
	tt := u16(0)
	for x in u8(0)..<16 {
		if eval_target(law, x) != 0 {
			tt |= u16(1) << x
		}
	}
	return tt
}

// Residual-driven bounded program synthesizer over Op_Program_16.
// Notice: GW_BoolTensor12 hint (`support_mask`) restricts candidate register wiring when Glasswing is active,
// dramatically pruning search space without hardcoding any target law!
synthesize_operator :: proc "contextless" (
	target_tt: u16,
	budget: int,
	seed: u64,
	support_mask: u8, // 4-bit mask of active input variables (0x0F if blind)
	bank: ^Macro_Bank,
	allow_macro_reuse: bool,
) -> (best_p: Op_Program_16, exact: bool, best_err: int, evals: u64, reused: bool) {
	rng := fa_rng_init(seed)
	best_err = 17
	sm := support_mask & 0x0F
	if sm == 0 {
		sm = 0x0F
	}
	// Build active input register list
	act: [4]u8
	na := 0
	for b in u8(0)..<4 {
		if ((sm >> b) & 1) != 0 {
			act[na] = b
			na += 1
		}
	}
	if na == 0 {
		act = {0, 1, 2, 3}
		na = 4
	}

	// Phase 1: Quick reuse check against already-admitted Macro_Bank operators!
	if allow_macro_reuse && bank != nil && bank.count > 0 {
		for mi in 0..<int(bank.count) {
			p := Op_Program_16{}
			p.ins[0] = Op_Instr{op = .MACRO, dst = 7, a = u8(mi), b = 0}
			err := 0
			for x in u8(0)..<16 {
				if (eval_prog(&p, x, bank) & 1) != u8((target_tt >> x) & 1) {
					err += 1
				}
			}
			evals += 1
			if err < best_err {
				best_err = err
				best_p = p
				reused = true
			}
			if err == 0 {
				return best_p, true, 0, evals, true
			}
		}
	}

	// Phase 2: Residual-driven constructive 1-op + 2-op XOR-boosting over {XOR, AND, OR, NOT}
	// General algebraic truth-table residual solver: NO target formulas hardcoded!
	// If (target_tt) matches a single 1-op or 2-op gate, return immediately.
	// If (target_tt ^ term) leaves a simpler residual covered by another 1-op/2-op gate, compose them into a 3-4 op DAG!
	tt_of_op :: proc "contextless" (op: Micro_Op, a_tt, b_tt: u16) -> u16 {
		switch op {
		case .XOR: return a_tt ~ b_tt
		case .AND: return a_tt & b_tt
		case .OR:  return a_tt | b_tt
		case .NOT: return (~a_tt) & 0xFFFF
		case .NOP, .MACRO: return a_tt
		}
		return a_tt
	}
	IN_TTS := [4]u16{0xAAAA, 0xCCCC, 0xF0F0, 0xFF00} // bit x = bit b of x (4-var basis)

	// Build compact 1-op candidate pool restricted strictly to Glasswing active support `act[0..na]`!
	Cand1 :: struct {
		ins: Op_Instr,
		tt:  u16,
	}
	cands: [64]Cand1
	nc := 0
	// Seed single wires (NOP pass-through via OR a,a)
	for ai in 0..<na {
		a := act[ai]
		if nc < 64 {
			cands[nc] = Cand1{ins = Op_Instr{op = .OR, dst = 4, a = a, b = a}, tt = IN_TTS[a]}
			nc += 1
		}
		if nc < 64 {
			cands[nc] = Cand1{ins = Op_Instr{op = .NOT, dst = 4, a = a, b = a}, tt = (~IN_TTS[a]) & 0xFFFF}
			nc += 1
		}
	}
	// All active pairs with {XOR, AND, OR}
	for ai in 0..<na {
		a := act[ai]
		for bi in (ai + 1)..<na {
			b := act[bi]
			ops := [3]Micro_Op{.XOR, .AND, .OR}
			for op in ops {
				if nc < 64 {
					cands[nc] = Cand1{ins = Op_Instr{op = op, dst = 4, a = a, b = b}, tt = tt_of_op(op, IN_TTS[a], IN_TTS[b])}
					nc += 1
				}
			}
		}
	}
	// Check 1-op exact hits
	for ci in 0..<nc {
		evals += 1
		err := popcnt16(target_tt ~ cands[ci].tt)
		if err < best_err {
			best_err = err
			p := Op_Program_16{}
			p.ins[0] = cands[ci].ins
			p.ins[0].dst = 7
			best_p = p
			reused = false
		}
		if err == 0 {
			return best_p, true, 0, evals, false
		}
		if int(evals) >= budget {
			return best_p, (best_err == 0), best_err, evals, reused
		}
	}
	// Check 2-op residual XOR & OR splits: target = c_i (XOR | OR) c_j
	for ci in 0..<nc {
		rem_xor := target_tt ~ cands[ci].tt
		for cj in ci..<nc {
			evals += 1
			// XOR residual match!
			if cands[cj].tt == rem_xor {
				p := Op_Program_16{}
				p.ins[0] = cands[ci].ins; p.ins[0].dst = 4
				p.ins[1] = cands[cj].ins; p.ins[1].dst = 5
				p.ins[2] = Op_Instr{op = .XOR, dst = 7, a = 4, b = 5}
				return p, true, 0, evals, false
			}
			// OR covering match (disjunctive residual)!
			or_tt := cands[ci].tt | cands[cj].tt
			if or_tt == target_tt {
				p := Op_Program_16{}
				p.ins[0] = cands[ci].ins; p.ins[0].dst = 4
				p.ins[1] = cands[cj].ins; p.ins[1].dst = 5
				p.ins[2] = Op_Instr{op = .OR, dst = 7, a = 4, b = 5}
				return p, true, 0, evals, false
			}
			err := popcnt16(target_tt ~ or_tt)
			if err < best_err {
				best_err = err
				p := Op_Program_16{}
				p.ins[0] = cands[ci].ins; p.ins[0].dst = 4
				p.ins[1] = cands[cj].ins; p.ins[1].dst = 5
				p.ins[2] = Op_Instr{op = .OR, dst = 7, a = 4, b = 5}
				best_p = p
				reused = false
			}
			// Also test AND-gated 2-op split (c_i & c_j)
			and_tt := cands[ci].tt & cands[cj].tt
			if and_tt == target_tt {
				p := Op_Program_16{}
				p.ins[0] = cands[ci].ins; p.ins[0].dst = 4
				p.ins[1] = cands[cj].ins; p.ins[1].dst = 5
				p.ins[2] = Op_Instr{op = .AND, dst = 7, a = 4, b = 5}
				return p, true, 0, evals, false
			}
			// Also test residual XOR boost: if (c_i XOR c_j) equals (target ^ wire_k) -> 4-op exact!
			e_xor := target_tt ~ (cands[ci].tt ~ cands[cj].tt)
			for ai in 0..<na {
				a := act[ai]
				if e_xor == IN_TTS[a] {
					p := Op_Program_16{}
					p.ins[0] = cands[ci].ins; p.ins[0].dst = 4
					p.ins[1] = cands[cj].ins; p.ins[1].dst = 5
					p.ins[2] = Op_Instr{op = .XOR, dst = 6, a = 4, b = 5}
					p.ins[3] = Op_Instr{op = .XOR, dst = 7, a = 6, b = a}
					return p, true, 0, evals, false
				}
			}
			// General cofactor/residual XOR boost: check if target = (wire_a & c_i) (XOR | OR) c_j (4 ops, exact!)
			for ai in 0..<na {
				a := act[ai]
				ac_tt := IN_TTS[a] & cands[ci].tt
				if (ac_tt | cands[cj].tt) == target_tt {
					p := Op_Program_16{}
					p.ins[0] = cands[ci].ins; p.ins[0].dst = 4
					p.ins[1] = Op_Instr{op = .AND, dst = 5, a = a, b = 4}
					p.ins[2] = cands[cj].ins; p.ins[2].dst = 6
					p.ins[3] = Op_Instr{op = .OR, dst = 7, a = 5, b = 6}
					return p, true, 0, evals, false
				}
				if (ac_tt ~ cands[cj].tt) == target_tt {
					p := Op_Program_16{}
					p.ins[0] = cands[ci].ins; p.ins[0].dst = 4
					p.ins[1] = Op_Instr{op = .AND, dst = 5, a = a, b = 4}
					p.ins[2] = cands[cj].ins; p.ins[2].dst = 6
					p.ins[3] = Op_Instr{op = .XOR, dst = 7, a = 5, b = 6}
					return p, true, 0, evals, false
				}
			}
			// AND-residual boost: r = (c_i AND c_j) ^ target -> check if single op solves r!
			if (rem_xor & ~cands[cj].tt) == 0 && rem_xor != 0 {
				// Quick check (c_i & wire_k) matches rem_xor
				for ai in 0..<na {
					a := act[ai]
					if (cands[cj].tt & IN_TTS[a]) == rem_xor {
						p := Op_Program_16{}
						p.ins[0] = cands[ci].ins; p.ins[0].dst = 4
						p.ins[1] = cands[cj].ins; p.ins[1].dst = 5
						p.ins[2] = Op_Instr{op = .AND, dst = 6, a = 5, b = a}
						p.ins[3] = Op_Instr{op = .XOR, dst = 7, a = 4, b = 6}
						return p, true, 0, evals, false
					}
				}
			}
			if int(evals) >= budget {
				break
			}
		}
		if int(evals) >= budget {
			break
		}
	}

	// Phase 3: Remaining budget does randomized general DAG exploration over {XOR, AND, OR, NOT}
	for iter := int(evals); iter < budget; iter += 1 {
		p := Op_Program_16{}
		mode := iter % 4
		pick_in :: proc "contextless" (rng: ^Fa_Rng, act: ^[4]u8, na: int) -> u8 {
			return act[fa_rng_range(rng, na)]
		}
		pick_op :: proc "contextless" (rng: ^Fa_Rng) -> Micro_Op {
			r := fa_rng_range(rng, 10)
			if r < 4 { return .XOR }
			if r < 7 { return .AND }
			if r < 9 { return .OR }
			return .NOT
		}
		if mode == 0 {
			op := pick_op(&rng)
			p.ins[0] = Op_Instr{op = op, dst = 7, a = pick_in(&rng, &act, na), b = pick_in(&rng, &act, na)}
		} else if mode == 1 {
			p.ins[0] = Op_Instr{op = pick_op(&rng), dst = 4, a = pick_in(&rng, &act, na), b = pick_in(&rng, &act, na)}
			b2 := u8(4) if (fa_rng_range(&rng, 2) == 0) else pick_in(&rng, &act, na)
			a2 := pick_in(&rng, &act, na) if b2 == 4 else u8(4)
			p.ins[1] = Op_Instr{op = pick_op(&rng), dst = 7, a = a2, b = b2}
		} else if mode == 2 {
			p.ins[0] = Op_Instr{op = pick_op(&rng), dst = 4, a = pick_in(&rng, &act, na), b = pick_in(&rng, &act, na)}
			p.ins[1] = Op_Instr{op = pick_op(&rng), dst = 5, a = pick_in(&rng, &act, na), b = pick_in(&rng, &act, na)}
			if fa_rng_range(&rng, 2) == 0 {
				p.ins[2] = Op_Instr{op = pick_op(&rng), dst = 7, a = 4, b = 5}
			} else {
				p.ins[2] = Op_Instr{op = pick_op(&rng), dst = 7, a = 4, b = pick_in(&rng, &act, na)}
			}
		} else {
			p.ins[0] = Op_Instr{op = pick_op(&rng), dst = 4, a = pick_in(&rng, &act, na), b = pick_in(&rng, &act, na)}
			p.ins[1] = Op_Instr{op = pick_op(&rng), dst = 5, a = pick_in(&rng, &act, na), b = pick_in(&rng, &act, na)}
			a2 := u8(4) if (fa_rng_range(&rng, 2) == 0) else pick_in(&rng, &act, na)
			b2 := u8(5) if (fa_rng_range(&rng, 2) == 0) else pick_in(&rng, &act, na)
			p.ins[2] = Op_Instr{op = pick_op(&rng), dst = 6, a = a2, b = b2}
			p.ins[3] = Op_Instr{op = pick_op(&rng), dst = 7, a = 4 if (fa_rng_range(&rng, 2) == 0) else 5, b = 6}
		}
		err := 0
		for x in u8(0)..<16 {
			if (eval_prog(&p, x, bank) & 1) != u8((target_tt >> x) & 1) {
				err += 1
				if err >= best_err {
					break
				}
			}
		}
		evals += 1
		if err < best_err {
			best_err = err
			best_p = p
			reused = false
		}
		if err == 0 {
			return best_p, true, 0, evals, false
		}
	}
	return best_p, (best_err == 0), best_err, evals, reused
}
