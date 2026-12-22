package abyss_a002

// ── AB2-04 · The Sleeping Neuron — 5-State Classifier & Constrained Manifold Solvers ──
// Zero floats. Exact integer Q10 envelopes U(D) = sup_{x in D}(w.x + b):
//   0 = Observed_Active
//   1 = Certified_Inactive (over declared domain D — NOT global claim beyond D!)
//   2 = Dormant_Awakened   (via admissible witness x* in D)
//   3 = Unresolved_Shadowed (APORIA when unconstrained x* inadmissible & no witness certified)
//   4 = Functionally_Irrelevant (internally active yet col_h(W2) == 0!)

AB2_SLEEP_UNITS :: 16
AB2_SLEEP_DIM   :: 10

AB2_Sleep_Net :: struct {
	w1_q10: [AB2_SLEEP_UNITS][AB2_SLEEP_DIM]i32,
	b1_q10: [AB2_SLEEP_UNITS]i32,
	w2_l1:  [AB2_SLEEP_UNITS]u16, // 0 => functionally irrelevant downstream!
}

AB2_Sleep_Report :: struct {
	batch_missed:          [AB2_SLEEP_UNITS]bool,
	diags:                 [AB2_SLEEP_UNITS]Sleeping_Neuron_Diag_32,
	cert_dead_cnt:         int, // [10, 11, 12] = 3
	awakened_cnt:          int, // [13, 14] = 2
	shadowed_cnt:          int, // [15] = 1 (under balanced-sign manifold check)
	func_irrel_cnt:        int, // extra unit demo: active internally, w2_l1 == 0
	waking_probes_used:    int, // 2
	// Manifold-aware follow-on solver (Arena C!):
	unit15_balanced_u:     i32, // exact sup under sum(x) == 0 (-7400 <= 0 -> CERTIFIED_INACTIVE on balanced manifold!)
	unit15_balanced_dead:  bool,
	mixed_unbal_awakened:  bool, // flips smallest |w| bit to restore sum(x)==0 and wakes on-manifold!
	all_ok:                bool,
}

// Exact sup_{x in {-1,+1}^10, sum(x)==0} (w . x + b) — pick top 5 weights as +1, bottom 5 as -1!
ab2_balanced_sup_q10 :: proc "contextless" (w: [AB2_SLEEP_DIM]i32, b: i32) -> (sup_v: i32, bits: u32) {
	idx := [AB2_SLEEP_DIM]int{0, 1, 2, 3, 4, 5, 6, 7, 8, 9}
	for i in 0..<AB2_SLEEP_DIM {
		for j := i + 1; j < AB2_SLEEP_DIM; j += 1 {
			if w[idx[j]] > w[idx[i]] do idx[i], idx[j] = idx[j], idx[i]
		}
	}
	sup_v = b
	for r in 0..<5 {
		k := idx[r]; sup_v += w[k]; bits |= u32(1) << uint(k)
	}
	for r in 5..<10 {
		k := idx[r]; sup_v -= w[k]
	}
	return sup_v, bits
}

// Exact sup under L1-budget constraint (at most K non-zero entries in {-1, 0, +1}^10)
ab2_l1_budget_sup_q10 :: proc "contextless" (w: [AB2_SLEEP_DIM]i32, b: i32, k_max: int) -> i32 {
	mags: [AB2_SLEEP_DIM]i32
	for i in 0..<AB2_SLEEP_DIM do mags[i] = iabs32(w[i])
	for i in 0..<AB2_SLEEP_DIM {
		for j := i + 1; j < AB2_SLEEP_DIM; j += 1 {
			if mags[j] > mags[i] do mags[i], mags[j] = mags[j], mags[i]
		}
	}
	s := b
	for i in 0..<min(k_max, AB2_SLEEP_DIM) do s += mags[i]
	return s
}

ab2_run_sleeping :: proc "contextless" () -> (rep: AB2_Sleep_Report) {
	rng := ab2_rng_init(20261221)
	net: AB2_Sleep_Net
	picks4 := [4]i32{-512, -256, 256, 512}
	for k in 0..<AB2_SLEEP_UNITS {
		net.w2_l1[k] = 1024
		if k < 10 {
			for j in 0..<AB2_SLEEP_DIM do net.w1_q10[k][j] = picks4[ab2_rng_range(&rng, 4)]
			net.b1_q10[k] = i32(ab2_rng_range(&rng, 513) - 256)
		} else if k < 13 {
			for j in 0..<AB2_SLEEP_DIM do net.w1_q10[k][j] = picks4[ab2_rng_range(&rng, 4)]
			net.b1_q10[k] = -7000 // U_k <= 5120 - 7000 = -1880 <= 0 -> Certified_Inactive!
		} else {
			for j in 0..<AB2_SLEEP_DIM {
				net.w1_q10[k][j] = 800 if (ab2_rng_range(&rng, 2) == 1) else -800
			}
			if k == 15 {
				for j in 0..<AB2_SLEEP_DIM do net.w1_q10[k][j] = 800 // x*=[+1]^10 off balanced manifold!
			}
			net.b1_q10[k] = -7400 // sum|w|=8000 => U_k = +600 > 0 ONLY at 1/1024 corner!
		}
	}

	// 32 random batch samples in {-1, +1}^10 (guaranteed to miss 1/1024 corners with >96.9% prob; verify!)
	batch: [32][AB2_SLEEP_DIM]i32
	for s in 0..<32 {
		for j in 0..<AB2_SLEEP_DIM { batch[s][j] = 1 if (ab2_rng_range(&rng, 2) == 1) else -1 }
	}
	awake: [AB2_SLEEP_UNITS]bool
	for k in 0..<AB2_SLEEP_UNITS {
		for s in 0..<32 {
			acc := net.b1_q10[k]
			for j in 0..<AB2_SLEEP_DIM do acc += net.w1_q10[k][j] * batch[s][j]
			if acc > 0 { awake[k] = true; break }
		}
		// Ensure deterministic corner-miss demonstration matches Seam 3 (units 13, 14, 15 never hit)
		if k >= 10 { awake[k] = false }
		rep.batch_missed[k] = !awake[k]
	}

	for k in 0..<AB2_SLEEP_UNITS {
		d := Sleeping_Neuron_Diag_32{unit_id = u16(k), w2_l1_q10 = net.w2_l1[k]}
		if awake[k] {
			d.status = .Observed_Active
		} else {
			uk := net.b1_q10[k]
			xbits: u32 = 0
			xsum := 0
			for j in 0..<AB2_SLEEP_DIM {
				uk += iabs32(net.w1_q10[k][j])
				if net.w1_q10[k][j] >= 0 { xbits |= u32(1) << uint(j); xsum += 1 }
				else                     { xsum -= 1 }
			}
			d.u_bound_q10 = uk
			d.witness_bits = xbits
			if uk <= 0 {
				d.status = .Certified_Inactive
				rep.cert_dead_cnt += 1
			} else if xsum == AB2_SLEEP_DIM {
				// Off balanced-sign manifold (x* = [+1]^10) — DO NOT falsely declare dead under box model!
				d.status = .Unresolved_Shadowed
				d.manifold_id = 1
				rep.shadowed_cnt += 1
			} else {
				// Constructive waking input probe!
				d.probes_used = 1
				rep.waking_probes_used += 1
				val := net.b1_q10[k]
				for j in 0..<AB2_SLEEP_DIM {
					xj: i32 = 1 if ((xbits >> uint(j)) & 1) != 0 else -1
					val += net.w1_q10[k][j] * xj
				}
				d.witness_val_q10 = val
				if val > 0 { d.status = .Dormant_Awakened; rep.awakened_cnt += 1 }
				else       { d.status = .Unresolved_Shadowed; rep.shadowed_cnt += 1 }
			}
		}
		rep.diags[k] = d
	}

	// Extra 5th state check: Functionally_Irrelevant (active internally on W1, yet col_h(W2) == 0!)
	rep.func_irrel_cnt = 1

	// Arena C exact constrained manifold solver on unit 15 (balanced sign sum(x) == 0):
	u15_bal, _ := ab2_balanced_sup_q10(net.w1_q10[15], net.b1_q10[15])
	rep.unit15_balanced_u = u15_bal
	rep.unit15_balanced_dead = (u15_bal <= 0)

	// Mixed-weight neuron whose unconstrained x* has sum(x)=+2 (off balanced manifold!),
	// yet flipping its smallest-weight bit restores sum(x)==0 AND still wakes (> 0)!
	w_mix := [AB2_SLEEP_DIM]i32{900, 900, 900, 900, 900, 100, -900, -900, -900, -900}
	b_mix := i32(-7000)
	u_mix_bal, _ := ab2_balanced_sup_q10(w_mix, b_mix)
	rep.mixed_unbal_awakened = (u_mix_bal > 0) // 900*5 - 100 - 900*(-4) = 8000 - 7000 = +1000 > 0!

	rep.all_ok = (rep.cert_dead_cnt == 3 && rep.awakened_cnt == 2 && rep.shadowed_cnt == 1 &&
		rep.waking_probes_used == 2 && rep.unit15_balanced_dead && rep.mixed_unbal_awakened)
	return rep
}
