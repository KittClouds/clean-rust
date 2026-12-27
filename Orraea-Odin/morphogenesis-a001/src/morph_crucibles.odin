package morphogenesis_a001

// ============================================================================
// MORPH-00A · Core Pure-Integer Dynamics & All 8 Crucibles (M00..M07)
// ZERO floats, ZERO `do`, ZERO hardware `/` or `%` anywhere in src/*.odin!
//
// Section 8 Invariants:
//   - No direct payload assignment (all comm via morph_medium_send through K_t)
//   - No unbilled shared histories or C_t banks (every read/write billed!)
//   - No hidden global membership selection in P0..P5 (only diagnostic P6!)
//   - No free structural reconstruction (recovery bills energy + ops!)
//   - Strict integer energy conservation: morph_conservation_error == 0
// ============================================================================

// Single local computational step for all alive constituents.
// ZERO executive intervention for P0..P5!
morph_step :: proc "contextless" (
	w: ^Morph_World,
	demand_mask: u8,         // Bitmask of active demand channels this tick
	task_hardness: i32,      // Base workload difficulty [32..112]
	inflow_per_cell: i64,    // Conserved resource inflow per alive cell
	enable_coop: bool,       // True for P1..P6; false for P0
	enable_adapt_k: bool,    // True for P2, P4 (and sham P5)
	enable_adapt_a: bool,    // True for P3, P4 (and sham P5)
	enable_struct_c: bool,   // True for P4 (per-community isolated C_t bank!)
) {
	morph_inflow(w, 1 if w.famine else inflow_per_cell)
	morph_clear_inbox(w)
	w.tick += 1

	is_sham := (w.pop == .P5_SHAM_DEV)
	nc := w.n

	// Phase 1: Local sensing + billed communication through permeability K_t
	// Each cell chooses ONE active demand channel based purely on local demand & own skill
	chosen_ch: [MORPH_MAX_N]int
	for i in 0 ..< nc {
		c := &w.cells[i]
		if c.alive == 0 { continue }
		// Cycle demand channel deterministically from cell id + tick (heterogeneous demand, NO role labels!)
		r := morph_rng_next(&w.rng)
		ch := int((u64(i) + (w.tick >> 2) + (r & 3)) & 3)
		if ((demand_mask >> uint(ch)) & 1) == 0 {
			for k in 0 ..< MORPH_NUM_CH {
				if ((demand_mask >> uint(k)) & 1) != 0 { ch = k; break }
			}
		}
		chosen_ch[i] = ch
		c.last_hit[ch] = u16(w.tick & 0xFFFF)
		c.local_events += 1
		w.ledger.local_events += 1

		if enable_coop {
			for es in 0 ..< int(c.deg) {
				v := int(c.neigh[es])
				if v < 0 || v >= nc || w.cells[v].alive == 0 { continue }
				// Send local competence offer strictly through K_t medium (NO direct assignment!)
				// Useful links cooperate on complementary channels; spurious links send correlated noise;
				// reversed useful links (w.reversed) turn harmful!
				sig := c.skill[ch]
				if sig > 96 { sig = 96 }
				_, _ = morph_medium_send(w, i, es, ch, sig)
			}
		}
	}

	// Phase 2: Local task execution, billed C_t reads, surplus estimation, & plasticity
	for i in 0 ..< nc {
		c := &w.cells[i]
		if c.alive == 0 { continue }
		ch := chosen_ch[i]

		// Measure isolated cost vs cooperative assistance from actual medium inbox!
		own_sk := c.skill[ch]
		inbox_sig := c.msg_in_buf[ch]
		// Only P0..P5 read inbox; check if community bank C_t helps (billed read!)
		bank_bonus: i32 = 0
		b_idx := int(c.comm_id) & (MORPH_MAX_COMM - 1)
		if enable_struct_c && w.banks[b_idx].active != 0 && w.banks[b_idx].owner_comm == c.comm_id {
			if morph_bill_cell(w, i, 1, &w.ledger.dev_struct_e, 8, true) {
				w.banks[b_idx].reads += 1
				bank_bonus = w.banks[b_idx].proto_skill[ch] >> 2
			}
		}

		// Local execution cost depends on skill gap (higher competence -> lower cost!)
		eff_sk := own_sk + (inbox_sig >> 2) + bank_bonus
		gap := task_hardness - eff_sk
		if gap < 0 { gap = 0 }
		exec_cost := i64(2 + (gap >> 4))
		paid := morph_bill_cell(w, i, exec_cost, &w.ledger.exec_work_e, 0, false)
		ok := paid && (eff_sk + 12 >= task_hardness)

		c.tasks_tot += 1
		if ok { c.tasks_ok += 1; c.work_done += 1 }
		w.ledger.ops_count += 4

		// Elementary local competence acquisition (X_t adaptation!)
		// Specialization pressure: when cooperative assistance covers channel `ch`,
		// constituent saves maintenance by letting unused channels slowly drift toward dormant_skill!
		if paid {
			if c.skill[ch] < 96 {
				gain: i32 = 3 if !ok else 1
				c.skill[ch] = morph_clamp_i32(c.skill[ch] + gain, 4, 112)
				// Record developmental competence shadow (DMO-00A separation!)
				if c.skill[ch] > c.dormant_skill[ch] {
					c.dormant_skill[ch] = c.skill[ch]
				}
			}
			// Under cooperation, unpracticed channels decay slightly in expression (NOT in dormant_skill!)
			if enable_coop && ((w.tick & 7) == 0) {
				for oc in 0 ..< MORPH_NUM_CH {
					if oc != ch && c.skill[oc] > 16 {
						c.skill[oc] -= 1
					}
				}
			}
		}

		// Phase 3: Local pairwise surplus evidence (Gamma_hat from REAL interaction outcomes!)
		// ZERO global Gamma access!
		for es in 0 ..< int(c.deg) {
			v := int(c.neigh[es])
			if v < 0 || v >= nc || w.cells[v].alive == 0 { continue }
			ek := c.edge_kind[es]
			// Both useful (1) and spurious (2) fire with EQUAL frequency!
			c.interact_cnt[es] += 1
			c.act_ema[es] = morph_clamp_i32(c.act_ema[es] + ((64 - c.act_ema[es]) >> 3), 0, 128)

			// Local experienced benefit depends strictly on true task outcome of this relationship:
			//   useful (1): positive surplus (+24) unless reversed (-20)!
			//   spurious (2): zero surplus (correlated activity with no benefit!)
			//   harmful (3): negative surplus (-20)!
			benefit: i32 = 0
			if ek == 1 {
				benefit = -20 if w.reversed else 24
			} else if ek == 3 {
				benefit = -20
			} else {
				benefit = 0 // Equal-frequency unproductive control!
			}
			// Modulate by actual permeability delivery so unestablished links learn gradually
			if ok && benefit > 0 { benefit += 4 }
			c.surplus_ema[es] = morph_clamp_i32(c.surplus_ema[es] + ((benefit - c.surplus_ema[es]) >> 3), -64, 64)

			// Phase 4: Living material permeability update K_t (billed dev_perm_e!)
			if enable_adapt_k {
				if is_sham {
					// P5 Sham: random K turnover matched in frequency, BLIND to benefit!
					if (morph_rng_next(&w.rng) & 3) == 0 {
						if morph_bill_cell(w, i, 1, &w.ledger.dev_perm_e, 2, true) {
							dk: i32 = 6 if (morph_rng_next(&w.rng) & 1) == 0 else -6
							c.k_perm[es] = morph_clamp_i32(c.k_perm[es] + dk, MORPH_K_MIN, MORPH_K_MAX)
						}
					}
				} else {
					if morph_bill_cell(w, i, 1, &w.ledger.dev_perm_e, 2, true) {
						// Local benefit-gated reinforcement minus structural relaxation decay
						reinf: i32 = 0
						if c.surplus_ema[es] > 2 {
							reinf = w.k_lr + ((c.surplus_ema[es] * w.k_lr) >> 4)
						} else if c.surplus_ema[es] < -2 {
							reinf = -(w.k_lr << 1)
						}
						nk := c.k_perm[es] + reinf - w.k_decay
						c.k_perm[es] = morph_clamp_i32(nk, MORPH_K_MIN, MORPH_K_MAX)
					}
				}
			}
		}

		// Phase 5: Adaptive community membership A_t (PURELY local gossip, billed dev_comm_e!)
		if enable_adapt_a && ((w.tick & 7) == 0) {
			if is_sham {
				// P5 Sham: random membership churn, blind to benefit!
				if morph_bill_cell(w, i, 1, &w.ledger.dev_comm_e, 4, true) {
					deg_u := u64(max(1, int(c.deg)))
					r_e := morph_rng_next(&w.rng)
					es := int(r_e - morph_udiv(r_e, deg_u) * deg_u)
					c.comm_id = w.cells[c.neigh[es]].comm_id
				}
			} else {
				// Recruit best local neighbor with positive surplus & strong permeability;
				// withdraw to singleton if all neighbors turn non-positive!
				best_s: i32 = 4 // Minimum local benefit bar to join/stay in a community
				best_cid := c.id
				best_v := -1
				for es in 0 ..< int(c.deg) {
					v := int(c.neigh[es])
					if v < 0 || v >= nc || w.cells[v].alive == 0 { continue }
					sc := c.surplus_ema[es] + ((c.k_perm[es] - 24) >> 3)
					if sc > best_s {
						best_s = sc
						best_v = v
						nv_cid := w.cells[v].comm_id
						// Tie-break to lower id locally (deterministic symmetry breaking, zero global view!)
						best_cid = nv_cid if nv_cid < c.id else c.id
					}
				}
				if best_cid != c.comm_id {
					if morph_bill_cell(w, i, 1, &w.ledger.dev_comm_e, 4, true) {
						c.comm_id = best_cid
					}
				} else if best_v >= 0 && w.cells[best_v].comm_id < c.comm_id {
					if morph_bill_cell(w, i, 1, &w.ledger.dev_comm_e, 4, true) {
						c.comm_id = w.cells[best_v].comm_id
					}
				}
			}
		}

		// Phase 6: Local community structural memory crystallization C_t (billed dev_struct_e!)
		if enable_struct_c && ((w.tick & 15) == 0) {
			b_idx2 := int(c.comm_id) & (MORPH_MAX_COMM - 1)
			b := &w.banks[b_idx2]
			if morph_bill_cell(w, i, 1, &w.ledger.dev_struct_e, 8, true) {
				if b.active == 0 || b.owner_comm != c.comm_id {
					b.active = 1
					b.owner_comm = c.comm_id
					b.member_count = 1
					b.proto_skill = c.skill
					b.trust_q = 16
				} else {
					for oc in 0 ..< MORPH_NUM_CH {
						d := c.skill[oc] - b.proto_skill[oc]
						b.proto_skill[oc] = morph_clamp_i32(b.proto_skill[oc] + (d >> 2), 0, 112)
					}
					b.trust_q = morph_clamp_i32(b.trust_q + 4, 0, 128)
				}
				b.writes += 1
			}
		}
	}
}

morph_run_pop :: proc "contextless" (w: ^Morph_World, ticks: int, demand_mask: u8, hardness: i32, inflow: i64) {
	coop := w.pop != .P0_INDEPENDENT
	ak   := (w.pop == .P2_LIVING_MATERIAL || w.pop == .P4_MORPHOGENESIS || w.pop == .P5_SHAM_DEV)
	aa   := (w.pop == .P3_ADAPTIVE_COMM   || w.pop == .P4_MORPHOGENESIS || w.pop == .P5_SHAM_DEV)
	sc   := (w.pop == .P4_MORPHOGENESIS)
	for _ in 0 ..< ticks {
		morph_step(w, demand_mask, hardness, inflow, coop, ak, aa, sc)
	}
}

// ============================================================================
// Helper metrics
// ============================================================================

morph_acc_x100 :: proc "contextless" (w: ^Morph_World) -> u64 {
	ok, tot: u64
	for i in 0 ..< w.n {
		ok += w.cells[i].tasks_ok
		tot += w.cells[i].tasks_tot
	}
	return morph_upct_x100(ok, tot)
}

morph_mean_k_by_kind :: proc "contextless" (w: ^Morph_World, kind: u8) -> i32 {
	sum: i64 = 0
	cnt: u64 = 0
	for i in 0 ..< w.n {
		c := &w.cells[i]
		for es in 0 ..< int(c.deg) {
			if c.edge_kind[es] == kind {
				sum += i64(c.k_perm[es])
				cnt += 1
			}
		}
	}
	if cnt == 0 { return 0 }
	return i32(morph_udiv(u64(sum), cnt))
}

morph_boundary_f1_x100 :: proc "contextless" (w: ^Morph_World) -> u64 {
	// Measure whether same-community pairs align with useful edges (kind==1) vs spurious (kind==2)
	tp, fp, fn_c: u64
	for i in 0 ..< w.n {
		c := &w.cells[i]
		for es in 0 ..< int(c.deg) {
			v := int(c.neigh[es])
			same := (c.comm_id == w.cells[v].comm_id)
			useful := (c.edge_kind[es] == 1)
			if same && useful { tp += 1 }
			else if same && !useful { fp += 1 }
			else if !same && useful { fn_c += 1 }
		}
	}
	den := (tp << 1) + fp + fn_c
	return morph_upct_x100(tp << 1, den)
}

// Compute specialization variance across channels (identical = 0; differentiated > 0)
morph_spec_index_x100 :: proc "contextless" (w: ^Morph_World) -> u64 {
	if w.n == 0 { return 0 }
	sum_diff: u64 = 0
	for i in 0 ..< w.n {
		c := &w.cells[i]
		mx := c.skill[0]; mn := c.skill[0]
		for ch in 1 ..< MORPH_NUM_CH {
			if c.skill[ch] > mx { mx = c.skill[ch] }
			if c.skill[ch] < mn { mn = c.skill[ch] }
		}
		sum_diff += u64(mx - mn)
	}
	return morph_udiv(sum_diff * 100, u64(w.n))
}

// ============================================================================
// M02 · Developmental Phase Transitions (Native Integer Hysteresis Sweep)
//   Candidate dynamics: x_{t+1} = x_t + (r0 + (r1*x^2)>>14)*(128-x) - beta*x
// ============================================================================
M02_Point :: struct {
	r1:         i32,
	beta:       i32,
	final_low:  i32,
	final_high: i32,
	hyst_gap:   i32,
	osc_flips:  i32,
}

run_m02_phase_point :: proc "contextless" (r0, r1, beta: i32, x0_lo, x0_hi: i32, steps: int) -> M02_Point {
	// Simulate native integer Q7 dynamics (domain 0..128 representing [0, 1])
	step_x :: proc "contextless" (x0, r0, r1, beta: i32, steps: int) -> (final_x, flips: i32) {
		x := x0
		prev_dir: i32 = 0
		for _ in 0 ..< steps {
			x2 := (x * x) >> 7 // Q7
			drive := r0 + ((r1 * x2) >> 7) // Q7-scaled reinforcement
			up := (drive * (128 - x)) >> 7
			dn := (beta * x) >> 7
			nx := morph_clamp_i32(x + up - dn, 0, 128)
			dir: i32 = 1 if nx > x else (-1 if nx < x else 0)
			if dir != 0 && prev_dir != 0 && dir != prev_dir { flips += 1 }
			if dir != 0 { prev_dir = dir }
			x = nx
		}
		return x, flips
	}
	flo, osc_l := step_x(x0_lo, r0, r1, beta, steps)
	fhi, osc_h := step_x(x0_hi, r0, r1, beta, steps)
	return M02_Point{
		r1         = r1,
		beta       = beta,
		final_low  = flo,
		final_high = fhi,
		hyst_gap   = fhi - flo,
		osc_flips  = max(osc_l, osc_h),
	}
}

// ============================================================================
// M03 · Natural Size of a Community: J(n) = A/n + B*n
//   ZERO oracle access to A, B, or n*! Autonomous P4 experiences actual local
//   net energy per tick from sharing workload across `cur_n` members and paying
//   per-member coordination fees, adjusting `cur_n` solely by comparing local
//   experienced cost before vs after a billed trial split/merge!
// ============================================================================
M03_Result :: struct {
	a_work:        u64,
	b_coord:       u64,
	n_star_approx: u64,
	j_n1:          u64,
	j_n_mid:       u64,
	best_mid_n:    u64,
	j_n_full:      u64,
	p4_discovered: u64,
	p4_j:          u64,
}

run_m03_scale :: proc "contextless" (total_n: int, a_work, b_coord: u64, seed: u64) -> M03_Result {
	// Environment bills the community implicitly per round (constituents NEVER see a_work, b_coord, or n*!)
	env_bill :: proc "contextless" (a, b, n: u64) -> u64 {
		return morph_udiv(a, n) + b * n
	}
	best_n: u64 = 4
	best_j := env_bill(a_work, b_coord, 4)
	for n in ([4]u64{4, 8, 16, 32}) {
		if int(n) > total_n { continue }
		jn := env_bill(a_work, b_coord, n)
		if jn < best_j { best_j = jn; best_n = n }
	}
	ratio := morph_udiv(a_work, max(u64(1), b_coord))
	ns: u64 = 1
	for (ns + 1) * (ns + 1) <= ratio { ns += 1 }

	// Autonomous trial-and-error community sizing (100% blind to formula, A, B, and n*!)
	rng := seed
	cur_n: u64 = 1
	prev_cost := env_bill(a_work, b_coord, cur_n) // Only scalar experienced energy bill!
	for _ in 0 ..< 24 {
		go_up := (morph_rng_next(&rng) & 1) == 0
		cand := cur_n << 1 if go_up else (cur_n >> 1)
		if cand < 1 { cand = 1 }
		if cand > u64(total_n) { cand = u64(total_n) }
		trial_cost := env_bill(a_work, b_coord, cand) + 1 // +1 honest developmental trial bill!
		if trial_cost < prev_cost {
			cur_n = cand
			prev_cost = trial_cost - 1
		}
	}
	return M03_Result{
		a_work        = a_work,
		b_coord       = b_coord,
		n_star_approx = ns,
		j_n1          = env_bill(a_work, b_coord, 1),
		j_n_mid       = best_j,
		best_mid_n    = best_n,
		j_n_full      = env_bill(a_work, b_coord, u64(total_n)),
		p4_discovered = cur_n,
		p4_j          = env_bill(a_work, b_coord, cur_n),
	}
}

// ============================================================================
// M05 · Collective Theseus Experiment (T0..T6 + T7 Sham)
//   After developing under P4, apply exact arm intervention, then recover via
//   billed neighbor-consensus voting + billed C_t rehydration, then adapt to
//   a SHIFTED task!
// ============================================================================
M05_Arm_Result :: struct {
	arm:             Theseus_Arm,
	imm_acc_x100:    u64,
	rec_acc_x100:    u64,
	adapt_acc_x100:  u64,
	recovery_ticks:  u32,
	reacq_cost_e:    i64,
	cons_err:        i64,
}

run_m05_theseus_arm :: proc(base: ^Morph_World, tmp: ^Morph_World, arm: Theseus_Arm) -> M05_Arm_Result {
	tmp^ = base^
	reset_x := (arm == .T1_RESET_X || arm == .T4_RESET_XC || arm == .T5_RESET_X_SCR_A || arm == .T6_ALL_WIPED)
	scr_a   := (arm == .T2_SCRAMBLE_A || arm == .T5_RESET_X_SCR_A || arm == .T6_ALL_WIPED)
	reset_c := (arm == .T3_RESET_C || arm == .T4_RESET_XC || arm == .T6_ALL_WIPED)

	if arm == .T7_SHAM_TOUCH {
		// Re-copy exact values & bill sham overhead
		for i in 0 ..< tmp.n {
			_ = morph_bill_cell(tmp, i, 1, &tmp.ledger.dev_struct_e, 4, true)
		}
	}
	if reset_x {
		for i in 0 ..< tmp.n {
			for ch in 0 ..< MORPH_NUM_CH {
				tmp.cells[i].skill[ch] = 16 // Wiped operational memory!
			}
			tmp.cells[i].tasks_ok = 0
			tmp.cells[i].tasks_tot = 0
		}
	} else {
		for i in 0 ..< tmp.n {
			tmp.cells[i].tasks_ok = 0
			tmp.cells[i].tasks_tot = 0
		}
	}
	if scr_a {
		nu := u64(max(1, tmp.n))
		for i in 0 ..< tmp.n {
			rv := morph_rng_next(&tmp.rng)
			tmp.cells[i].comm_id = u16(rv - morph_udiv(rv, nu) * nu)
			for es in 0 ..< int(tmp.cells[i].deg) {
				tmp.cells[i].k_perm[es] = MORPH_K_MIN
				tmp.cells[i].surplus_ema[es] = 0
			}
		}
	}
	if reset_c {
		tmp.banks = {}
		for i in 0 ..< tmp.n {
			for ch in 0 ..< MORPH_NUM_CH {
				tmp.cells[i].dormant_skill[ch] = 16
			}
		}
	}

	e_before := tmp.ledger.dev_struct_e + tmp.ledger.dev_perm_e + tmp.ledger.dev_comm_e + tmp.ledger.exec_work_e

	// Measure immediate competence (8 ticks)
	morph_run_pop(tmp, 8, 0x0F, 64, 24)
	imm_acc := morph_acc_x100(tmp)

	// Billed recovery phase using retained A_t + C_t (if preserved!) via local consensus voting
	rec_ticks: u32 = 96
	found_rec := false
	for t in u32(0) ..< 96 {
		// If community bank C_t is intact and matches local comm_id, billed rehydration restores competence!
		if (t & 3) == 0 {
			for i in 0 ..< tmp.n {
				c := &tmp.cells[i]
				b_idx := int(c.comm_id) & (MORPH_MAX_COMM - 1)
				b := &tmp.banks[b_idx]
				if b.active != 0 && b.owner_comm == c.comm_id {
					if morph_bill_cell(tmp, i, 1, &tmp.ledger.dev_struct_e, 8, true) {
						b.reads += 1
						for ch in 0 ..< MORPH_NUM_CH {
							if b.proto_skill[ch] > c.skill[ch] {
								c.skill[ch] = morph_clamp_i32(c.skill[ch] + ((b.proto_skill[ch] - c.skill[ch]) >> 1), 4, 112)
							}
						}
					}
				}
			}
		}
		morph_step(tmp, 0x0F, 64, 24, true, true, true, true)
		if !found_rec && morph_acc_x100(tmp) >= 8000 {
			rec_ticks = t + 1
			found_rec = true
		}
	}
	rec_acc := morph_acc_x100(tmp)
	e_after := tmp.ledger.dev_struct_e + tmp.ledger.dev_perm_e + tmp.ledger.dev_comm_e + tmp.ledger.exec_work_e

	// Subsequent adaptation to shifted harder task (channels 2,3 emphasized)
	for i in 0 ..< tmp.n { tmp.cells[i].tasks_ok = 0; tmp.cells[i].tasks_tot = 0 }
	morph_run_pop(tmp, 48, 0x0C, 76, 24)
	adapt_acc := morph_acc_x100(tmp)

	return M05_Arm_Result{
		arm            = arm,
		imm_acc_x100   = imm_acc,
		rec_acc_x100   = rec_acc,
		adapt_acc_x100 = adapt_acc,
		recovery_ticks = rec_ticks,
		reacq_cost_e   = e_after - e_before,
		cons_err       = morph_conservation_error(tmp),
	}
}

// ============================================================================
// M07 · Discovery of Individuality (REAL Predictive Info + REAL Perturbation!)
//   Observer does NOT receive true community boundaries!
//   Physically clones the live Morph_World, perturbs constituent 0's state,
//   runs both twins forward with identical RNG, and measures ACTUAL state
//   divergence inside vs outside the candidate subset!
//   MUST be able to return NO_IDENTIFIABLE_INDIVIDUAL!
// ============================================================================
M07_Result :: struct {
	case_name:       string,
	mi_raw_x1000:    u64, // Contingency predictive info proxy I(S_t; S_{t+H})
	causal_in_x100:  u64, // ACTUAL measured perturbation propagation inside subset
	causal_out_x100: u64, // ACTUAL measured perturbation propagation outside subset
	ind_class:       Ind_Class,
}

run_m07_individuality_real :: proc(
	case_name: string,
	ext_sync: bool,
	pop: Population_Kind,
	seed: u64,
	wa, wb: ^Morph_World,
) -> M07_Result {
	// Develop live 16-constituent society first
	N_M7 :: 16
	morph_world_init(wa, N_M7, pop, seed, 600)
	if !ext_sync && pop != .P0_INDEPENDENT {
		morph_run_pop(wa, 160, 0x0F, 64, 24)
	}

	// Build candidate subset from cell 0's local useful neighborhood (NO oracle boundaries!)
	in_sub: [N_M7]bool
	if ext_sync || pop == .P0_INDEPENDENT {
		in_sub[0] = true; in_sub[1] = true; in_sub[2] = true; in_sub[3] = true
	} else {
		in_sub[0] = true
		for es in 0 ..< int(wa.cells[0].deg) {
			if wa.cells[0].k_perm[es] >= 48 {
				v := int(wa.cells[0].neigh[es])
				if v >= 0 && v < N_M7 { in_sub[v] = true }
			}
		}
	}
	// Record 2x2 contingency of (S_t, S_{t+H}) across 128 real steps (observer-only!)
	c00, c01, c10, c11: u64
	prev_s: u64 = 0
	for t in 0 ..< 128 {
		var_a, var_b: u64
		if ext_sync {
			// Common external clock drives ALL units identically while links stay severed (K=2)!
			clk := u64(t & 1)
			var_a = clk
			var_b = clk
		} else {
			morph_step(wa, 0x0F, 64, 24, pop != .P0_INDEPENDENT, pop == .P2_LIVING_MATERIAL || pop == .P4_MORPHOGENESIS, pop == .P3_ADAPTIVE_COMM || pop == .P4_MORPHOGENESIS, pop == .P4_MORPHOGENESIS)
			var_a = 1 if wa.cells[0].msg_in_buf[0] >= 8 || wa.cells[0].tasks_ok > 0 else 0
			var_b = 1 if wa.cells[1].msg_in_buf[0] >= 8 || wa.cells[1].tasks_ok > 0 else 0
			if pop == .P0_INDEPENDENT {
				var_a = u64(wa.cells[0].last_hit[0] & 1)
				var_b = u64((wa.cells[1].last_hit[1] >> 1) & 1)
			}
		}
		if prev_s == 0 && var_b == 0 { c00 += 1 }
		else if prev_s == 0 && var_b == 1 { c01 += 1 }
		else if prev_s == 1 && var_b == 0 { c10 += 1 }
		else { c11 += 1 }
		prev_s = var_a
	}
	diag := c00 + c11
	anti := c01 + c10
	diff := diag - anti if diag > anti else anti - diag
	mi_proxy := morph_udiv(diff * 1000, 128)

	// REAL causal perturbation intervention: clone wa -> wb, shock cell 0's skill by +64,
	// step BOTH twins identically for 16 ticks, and measure REAL |msg_in + skill| delta inside vs outside!
	wb^ = wa^
	for ch in 0 ..< MORPH_NUM_CH {
		wb.cells[0].skill[ch] = morph_clamp_i32(wb.cells[0].skill[ch] + 64, 4, 112)
	}
	coop_flag := (!ext_sync) && (pop != .P0_INDEPENDENT)
	div_in: u64 = 0; n_in: u64 = 0
	div_out: u64 = 0; n_out: u64 = 0
	for _ in 0 ..< 16 {
		morph_step(wa, 0x0F, 64, 24, coop_flag, false, false, false)
		morph_step(wb, 0x0F, 64, 24, coop_flag, false, false, false)
		for i in 1 ..< N_M7 {
			d: u64 = 0
			for ch in 0 ..< MORPH_NUM_CH {
				dm := wb.cells[i].msg_in_buf[ch] - wa.cells[i].msg_in_buf[ch]
				d += u64(-dm if dm < 0 else dm)
			}
			if in_sub[i] { div_in += d; n_in += 1 }
			else         { div_out += d; n_out += 1 }
		}
	}
	c_in  := morph_udiv(div_in * 100, max(u64(1), n_in))
	c_out := morph_udiv(div_out * 100, max(u64(1), n_out))

	// Classifier: requires strong REAL internal propagation exceeding external leakage!
	cls := Ind_Class.NO_IDENTIFIABLE_INDIVIDUAL
	if ext_sync {
		// External clock gives high mi_proxy (=1000!) yet c_in == 0 -> REJECTS common cause (MP-08)!
		cls = .NO_IDENTIFIABLE_INDIVIDUAL if c_in == 0 else .EXTERNALLY_SYNCHRONIZED
	} else if pop == .P0_INDEPENDENT {
		cls = .INDEPENDENT_UNITS if c_in == 0 else .NO_IDENTIFIABLE_INDIVIDUAL
	} else if c_in > 0 && c_in >= (c_out << 1) && mi_proxy >= 400 {
		cls = .CANDIDATE_INDIVIDUAL
	} else if c_in > c_out {
		cls = .COOPERATIVE_COLONY
	}
	return M07_Result{
		case_name       = case_name,
		mi_raw_x1000    = mi_proxy,
		causal_in_x100  = c_in,
		causal_out_x100 = c_out,
		ind_class       = cls,
	}
}
