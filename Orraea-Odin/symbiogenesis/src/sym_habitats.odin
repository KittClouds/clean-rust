package symbiogenesis

// ============================================================================
// SYMBIOGENESIS-a001 · All 7 Habitats (Train Short -> Eval Long / Shifted)
// Zero task identity leaked to learners!
// ORACLE_CEILING path is strictly separated and labelled NOT A LEARNER.
// Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

import crd "../../credit/src"

// Evaluate a single episode of habitat h on tissue t (or Oracle ceiling if is_oracle).
// Returns (bit_ok, bit_tot, seq_exact).
sym_eval_episode :: proc "contextless" (
	t: ^Sym_Tissue,
	g: ^Sym_Graph,
	h: Sym_Habitat,
	seq_len: int,
	biased_dist: bool,
	rule_b: bool,
	is_oracle: bool,
	ep_seed: u64,
	cnt: ^Sym_Counters,
) -> (bit_ok: u64, bit_tot: u64, seq_ok: u64) {
	rng := ep_seed
	t.s0 = 0; t.s1 = 0
	t.prev_s0 = 0; t.prev_s1 = 0

	next_bit :: #force_inline proc "contextless" (r: ^u64, biased: bool) -> u64 {
		if biased { return 1 if (sym_sm64(r) & 3) != 0 else 0 } // p=0.75 shift!
		return sym_sm64(r) & 1
	}

	switch h {
	case .H0_PARITY:
		par: u64 = 0
		for _ in 0..<seq_len {
			x := next_bit(&rng, biased_dist)
			par ~= x
			cnt.passes_max += 1
			pred: u64
			if is_oracle {
				pred = par
				cnt.passes_run += 1
				cnt.prim_ops += 1
			} else {
				_ = sym_step_tissue(t, g, x, 0, cnt)
				pred = t.s0 & 1
			}
			bit_tot += 1
			if pred == par { bit_ok += 1 }
		}
		if bit_ok == bit_tot { seq_ok = 1 }

	case .H1_DELAYED_PARITY:
		// Streaming parity with lag d=2: output at tick k is parity(x[0..k-2]).
		// On multi-cell graphs, output is read at cell min(2, n-1) so shift pipeline is tested!
		out_cell := u64(2 if t.n >= 3 else 0)
		hist: [2]u64 = {0, 0}
		par: u64 = 0
		for _ in 0..<seq_len {
			x := next_bit(&rng, biased_dist)
			par ~= x
			tgt := hist[0]
			hist[0] = hist[1]
			hist[1] = par
			cnt.passes_max += 1
			pred: u64
			if is_oracle {
				pred = tgt
				cnt.passes_run += 1
				cnt.prim_ops += 2
			} else {
				_ = sym_step_tissue(t, g, x, 0, cnt)
				pred = (t.s0 >> out_cell) & 1
			}
			bit_tot += 1
			if pred == tgt { bit_ok += 1 }
		}
		if bit_ok == bit_tot { seq_ok = 1 }

	case .H2_BINARY_ADD:
		// LSB-first binary addition: (a_k, b_k) -> sum_k, final step flushes carry!
		carry: u64 = 0
		for k in 0..=seq_len {
			a: u64 = next_bit(&rng, biased_dist) if k < seq_len else 0
			b: u64 = next_bit(&rng, biased_dist) if k < seq_len else 0
			s := a ~ b ~ carry
			nc: u64 = 1 if (a + b + carry) >= 2 else 0
			carry = nc
			cnt.passes_max += 1
			pred: u64
			if is_oracle {
				pred = s
				cnt.passes_run += 1
				cnt.prim_ops += 3
			} else {
				_ = sym_step_tissue(t, g, a, b, cnt)
				pred = t.s0 & 1
			}
			bit_tot += 1
			if pred == s { bit_ok += 1 }
		}
		if bit_ok == bit_tot { seq_ok = 1 }

	case .H3_REVERSAL:
		// Spatial sequence reversal across length L (target[i] = x[L-1-i]).
		// For MONOLITHIC (t.n == 1), stream the exact same length L=seq_len sequentially through
		// cell 0 (zero length-1 confounder!).
		L := seq_len if t.n == 1 else t.n
		in0: u64 = 0
		tgt: u64 = 0
		for i in 0..<L {
			b := next_bit(&rng, biased_dist)
			in0 |= b << u64(i)
			tgt |= b << u64(L - 1 - i)
		}
		passes := 4
		if is_oracle {
			cnt.passes_run += 1
			cnt.passes_max += 1
			cnt.prim_ops += u64(L)
			bit_ok = u64(L); bit_tot = u64(L); seq_ok = 1
		} else if t.n == 1 {
			for i in 0..<L {
				cnt.passes_max += 1
				_ = sym_step_tissue(t, g, (in0 >> u64(i)) & 1, 0, cnt)
				bit_tot += 1
				if (t.s0 & 1) == ((tgt >> u64(i)) & 1) { bit_ok += 1 }
			}
			if bit_ok == bit_tot { seq_ok = 1 }
		} else {
			stable: i32 = 0
			for _ in 0..<passes {
				cnt.passes_max += 1
				ch := sym_step_tissue(t, g, in0, 0, cnt)
				if t.stop_m == .EARLY_STOP {
					if !ch { stable += 1 } else { stable = 0 }
					if stable >= 2 { break }
				}
			}
			for i in 0..<L {
				bit_tot += 1
				if ((t.s0 >> u64(i)) & 1) == ((tgt >> u64(i)) & 1) { bit_ok += 1 }
			}
			if bit_ok == bit_tot { seq_ok = 1 }
		}

	case .H4_BOUNDED_SORT:
		// Exact binary sorting across length L (all 1s left to 0..pop-1, all 0s right).
		// MONOLITHIC (t.n == 1) streams the exact same length L=seq_len (no length-1 cheat!).
		L := seq_len if t.n == 1 else t.n
		in0: u64 = 0
		for i in 0..<L {
			in0 |= next_bit(&rng, biased_dist) << u64(i)
		}
		pop := sym_popcount64(in0)
		tgt: u64 = 0
		if pop >= 64 { tgt = ~u64(0) } else if pop > 0 { tgt = (u64(1) << u64(pop)) - 1 }
		passes := int(crd.crd_clamp(i32(sym_msb64(u64(L)) + 2), 3, 6))
		if is_oracle {
			cnt.passes_run += 1
			cnt.passes_max += 1
			cnt.prim_ops += u64(L)
			bit_ok = u64(L); bit_tot = u64(L); seq_ok = 1
		} else if t.n == 1 {
			for i in 0..<L {
				cnt.passes_max += 1
				_ = sym_step_tissue(t, g, (in0 >> u64(i)) & 1, 0, cnt)
				bit_tot += 1
				if (t.s0 & 1) == ((tgt >> u64(i)) & 1) { bit_ok += 1 }
			}
			if bit_ok == bit_tot { seq_ok = 1 }
		} else {
			stable: i32 = 0
			for p_i in 0..<passes {
				cnt.passes_max += 1
				x := in0 if p_i == 0 else 0
				ch := sym_step_tissue(t, g, x, 0, cnt)
				if t.stop_m == .EARLY_STOP {
					if !ch { stable += 1 } else { stable = 0 }
					if stable >= 2 { break }
				}
			}
			for i in 0..<L {
				bit_tot += 1
				if ((t.s0 >> u64(i)) & 1) == ((tgt >> u64(i)) & 1) { bit_ok += 1 }
			}
			if bit_ok == bit_tot { seq_ok = 1 }
		}

	case .H5_COMP_BOOLEAN:
		// Local compositional Boolean function across length L:
		//   tgt[i] = (x[i] ^ x[(i-1) mod L]) & (x[(i+1) mod L] | ~x[i])
		// MONOLITHIC (t.n == 1) streams the exact same length L=seq_len (no length-1 cheat!).
		L := seq_len if t.n == 1 else t.n
		in0: u64 = 0
		for i in 0..<L {
			in0 |= next_bit(&rng, biased_dist) << u64(i)
		}
		tgt: u64 = 0
		for i in 0..<L {
			l := sym_wrap_add(i, L - 1, L)
			r := sym_wrap_add(i, 1, L)
			xi := (in0 >> u64(i)) & 1
			xl := (in0 >> u64(l)) & 1
			xr := (in0 >> u64(r)) & 1
			v := (xi ~ xl) & (xr | (1 - xi))
			tgt |= v << u64(i)
		}
		if is_oracle {
			cnt.passes_run += 1
			cnt.passes_max += 1
			cnt.prim_ops += u64(L * 3)
			bit_ok = u64(L); bit_tot = u64(L); seq_ok = 1
		} else if t.n == 1 {
			for i in 0..<L {
				cnt.passes_max += 1
				_ = sym_step_tissue(t, g, (in0 >> u64(i)) & 1, 0, cnt)
				bit_tot += 1
				if (t.s0 & 1) == ((tgt >> u64(i)) & 1) { bit_ok += 1 }
			}
			if bit_ok == bit_tot { seq_ok = 1 }
		} else {
			stable: i32 = 0
			for _ in 0..<3 {
				cnt.passes_max += 1
				ch := sym_step_tissue(t, g, in0, 0, cnt)
				if t.stop_m == .EARLY_STOP {
					if !ch { stable += 1 } else { stable = 0 }
					if stable >= 2 { break }
				}
			}
			for i in 0..<L {
				bit_tot += 1
				if ((t.s0 >> u64(i)) & 1) == ((tgt >> u64(i)) & 1) { bit_ok += 1 }
			}
			if bit_ok == bit_tot { seq_ok = 1 }
		}

	case .H6_CHANGING_RULE:
		// Phase 1 (!rule_b): running parity(x[0..k]).
		// Phase 2 (rule_b):  unannounced switch to inverted parity (XNOR: 1 ^ parity)!
		par: u64 = 0
		for _ in 0..<seq_len {
			x := next_bit(&rng, biased_dist)
			par ~= x
			tgt := (par ~ 1) if rule_b else par
			cnt.passes_max += 1
			pred: u64
			if is_oracle {
				pred = tgt
				cnt.passes_run += 1
				cnt.prim_ops += 2
			} else {
				_ = sym_step_tissue(t, g, x, 0, cnt)
				pred = t.s0 & 1
			}
			bit_tot += 1
			if pred == tgt { bit_ok += 1 }
		}
		if bit_ok == bit_tot { seq_ok = 1 }
	}
	return
}

// Compute training bit error across a fixed set of SHORT training sequences.
sym_train_loss :: proc "contextless" (
	t: ^Sym_Tissue,
	g: ^Sym_Graph,
	h: Sym_Habitat,
	rule_b: bool,
	tr_seed: u64,
	n_train: int,
	cnt: ^Sym_Counters,
) -> u64 {
	err: u64 = 0
	for k in 0..<n_train {
		rng := tr_seed + u64(k) * 0x101
		seq_len: int
		switch h {
		case .H0_PARITY:         seq_len = 2 + int(sym_sm64(&rng) & 7) // 2..9
		case .H1_DELAYED_PARITY: seq_len = 4 + int(sym_sm64(&rng) & 7) // 4..11
		case .H2_BINARY_ADD:     seq_len = 2 + int(sym_sm64(&rng) & 3) // 2..5
		case .H6_CHANGING_RULE:  seq_len = 2 + int(sym_sm64(&rng) & 7) // 2..9
		case .H3_REVERSAL, .H4_BOUNDED_SORT, .H5_COMP_BOOLEAN:
			seq_len = 8 if t.n == 1 else t.n
		}
		ok, tot, _ := sym_eval_episode(t, g, h, seq_len, false, rule_b, false, tr_seed + u64(k) * 997, cnt)
		err += tot - ok
		cnt.obs_count += 1
	}
	return err
}

// Pure zero-float, zero-gradient evolutionary learner (1+1 elitist + restart escapes).
// NEVER sees task identity, future observations, or target formulas!
sym_train_tissue :: proc "contextless" (
	t: ^Sym_Tissue,
	g: ^Sym_Graph,
	h: Sym_Habitat,
	rule_b: bool,
	seed: u64,
	budget: int,
	n_train: int,
) -> (best_err: u64, steps_used: u64) {
	rng := seed ~ 0xE701_0001
	dummy: Sym_Counters
	global_best := t^
	global_err := sym_train_loss(&global_best, g, h, rule_b, seed ~ 0x3333, n_train, &dummy)
	cur := global_best
	cur_err := global_err
	stale := 0
	for step in 1..=budget {
		if global_err == 0 { break }
		cand := cur
		sym_mutate_tissue(&cand, g, &rng, stale >= 24)
		cerr := sym_train_loss(&cand, g, h, rule_b, seed ~ 0x3333, n_train, &dummy)
		steps_used = u64(step)
		if cerr <= cur_err {
			if cerr < cur_err { stale = 0 } else { stale += 1 }
			cur = cand
			cur_err = cerr
			if cur_err < global_err {
				global_best = cur
				global_err = cur_err
			}
		} else {
			stale += 1
		}
		// Escape local minimum with a fresh random processor restart (same total budget!).
		if stale >= 120 && global_err > 0 {
			n_procs := 1 if cur.shared else cur.n
			for p_i in 0..<n_procs {
				s0_init := u16(sym_sm64(&rng) & 0x3333) if cur.no_comm else u16(sym_sm64(&rng) & 0xFFFF)
				s1_init := u16(sym_sm64(&rng) & 0x3333) if cur.no_comm else u16(sym_sm64(&rng) & 0xFFFF)
				cur.procs[p_i] = Sym_Proc_8{
					lut0 = u16(sym_sm64(&rng) & 0xFFFF),
					lut1 = u16(sym_sm64(&rng) & 0xFFFF),
					sel0 = s0_init,
					sel1 = s1_init,
				}
			}
			cur_err = sym_train_loss(&cur, g, h, rule_b, seed ~ 0x3333, n_train, &dummy)
			stale = 0
		}
	}
	t^ = global_best
	best_err = global_err
	return
}
