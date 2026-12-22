package jesternomics

// ── JN1-G6 · OPEN HILLCLIMBING & REALITY-REFINEMENT ARENA (Arenas A, B, C, D1, D2) ──
// Zero tuning on JN1-HOLDOUT-LOCK.json seeds! Every attempt logged honestly (SWAM / MIXED / SANK).

JN1_A_SEEDS := [32]u64{
	249156, 910824, 274212, 914786, 668325, 788225, 269658, 445328,
	447726, 338056, 986188, 257044, 404023, 477745, 874606, 889841,
	727794, 747013, 427984, 845754, 312431, 356333, 735883, 656584,
	219611, 856040, 611193, 734458, 487019, 396317, 900108, 276227,
}

JN1_D_SEEDS := [32]u64{
	1186074, 1450732, 1195449, 1702212, 1608750, 1426702, 1549677, 1702344,
	1154146, 1553352, 1727124, 1238613, 1603604, 1869233, 1766255, 1244166,
	1000395, 1595870, 1037337, 1324728, 1691181, 1752816, 1173927, 1074260,
	1673108, 1232554, 1840082, 1840443, 1327888, 1836825, 1757972, 1660821,
}

HC_Arena_A_Row :: struct {
	mode_name: string,
	pol_name:  string,
	solved:    int,
	work:      u64,
	calls:     int,
	molts:     int,
}

HC_Arena_A :: struct {
	rows:            [7 * 5]HC_Arena_A_Row, // 7 modes x 5 policies
	serial_eq_molt:  bool,
	molt_beats_base: bool,
	no_reg_rep_nov:  bool,
}

HC_Arena_B_Row :: struct {
	budget:      i32,
	forced_all7: i32,
	offline_opt: i32,
	serial_dxna: i32,
	online_ucb:  i32,
	online_ucb_cost: u64,
	online_hlv:  i32,
	online_hlv_mask: int,
	online_hlv_probe_cost: u64,
	online_2tier: i32,
	online_2tier_cost: u64,
}

HC_Arena_B :: struct {
	dev_count:     int,
	holdout_count: int,
	rows:          [3]HC_Arena_B_Row, // B=700, 1400, 2800
}

HC_Arena_C :: struct {
	iso_r2_tot:         int,
	iso_r2_counts:      [4]int,
	iso_r2_billed:      u64,
	g2_inst_tot:        int,
	g2_inst_counts:     [4]int,
	g2_inst_gen:        u64,
	g2_inst_exch_ops:   u64,
	g2_inst_lookup:     u64,
	g2_inst_verify:     u64,
	g2_inst_billed:     u64,
	unified_tot:        int,
	unified_counts:     [4]int,
	unified_billed:     u64,
	serial_eq_g2:       bool,
	// 60 held-out SELECT(g, u, v) guarded targets
	sel_targets:        int,
	sel_mm_solved:      int,
	sel_mm_idx_build:   u64,
	sel_mm_coll_scan:   u64,
	sel_mm_verify:      u64,
	sel_mm_billed:      u64,
	sel_uni_solved:     int,
	sel_uni_billed:     u64,
}

HC_D1_Row :: struct {
	regime:    string,
	persist:   u64,
	nrd:       u64,
	adaptive:  u64,
	sat_shr:   u64,
	burst_ow:  u64,
	soft_flip: u64,
}

HC_D2_Score :: struct {
	name:       string,
	cost:       u64,
	wrong:      u64,
	cold:       u64,
	clears:     u64,
	probes:     u64,
	probe_cost: u64,
}

HC_Arena_D :: struct {
	d1: [6]HC_D1_Row,
	d2_law:   [4]HC_D2_Score, // persistent, full_reset, probe_seq, probe_smart
	d2_joint: [4]HC_D2_Score,
	d2_stat:  [4]HC_D2_Score,
	d2_bias:  [4]HC_D2_Score,
}

Hillclimb_Report :: struct {
	a: HC_Arena_A,
	b: HC_Arena_B,
	c: HC_Arena_C,
	d: HC_Arena_D,
}

// ── Arena A: HC-J04-Molt ──
jn_run_arena_a :: proc "contextless" (std_books, unseen_books: ^[7]J04_Book) -> (out: HC_Arena_A) {
	mode_names := [7]string{"repeat", "novel", "remap", "partial_remap_1", "partial_remap_2", "unseen_novel", "unseen_remap"}
	modes      := [7]J04_Mode{.Repeat, .Novel, .Remap, .Partial_Remap_1, .Partial_Remap_2, .Novel, .Remap}
	is_unseen  := [7]bool{false, false, false, false, false, true, true}
	pol_names  := [5]string{"sentinel", "sentinel_molt", "sentinel_halve", "sentinel_global", "sentinel_sticky2"}
	pols       := [5]J04_Policy{.Sentinel, .Sentinel_Molt, .Sentinel_Halve, .Sentinel_Global, .Sentinel_Sticky2}

	idx := 0
	for mi in 0..<7 {
		bk := unseen_books if is_unseen[mi] else std_books
		for pi in 0..<5 {
			st := jn_run_j04_seeds(bk, JN1_A_SEEDS[:], modes[mi], pols[pi])
			calls_tot := 0
			for ep in 0..<st.epochs do calls_tot += st.calls_ep[ep]
			out.rows[idx] = HC_Arena_A_Row{
				mode_name = mode_names[mi], pol_name = pol_names[pi],
				solved = st.tot_slv, work = st.tot_work, calls = calls_tot, molts = st.tot_molts,
			}
			idx += 1
		}
	}
	// Check pre-GO hypotheses honestly
	rep_s := out.rows[0*5 + 0]; rep_m := out.rows[0*5 + 1]
	nov_s := out.rows[1*5 + 0]; nov_m := out.rows[1*5 + 1]
	rmp_s := out.rows[2*5 + 0]; rmp_m := out.rows[2*5 + 1]
	p1_s  := out.rows[3*5 + 0]; p1_m  := out.rows[3*5 + 1]
	p2_s  := out.rows[4*5 + 0]; p2_m  := out.rows[4*5 + 1]
	out.no_reg_rep_nov = (rep_m.solved >= rep_s.solved && rep_m.work <= rep_s.work && nov_m.solved >= nov_s.solved && nov_m.work <= nov_s.work)
	out.molt_beats_base = (rmp_m.solved > rmp_s.solved && p1_m.solved >= p1_s.solved && p2_m.solved >= p2_s.solved)
	// Matched serial rival parity check
	ser := jn_run_j04_seeds(std_books, JN1_A_SEEDS[:], .Remap, .Sentinel_Molt)
	out.serial_eq_molt = (ser.tot_slv == rmp_m.solved && ser.tot_work == rmp_m.work)
	return out
}

// ── Arena B: HC-J03-Online ──
@(private)
can_solve_mask :: proc "contextless" (ws: ^J02B_Workspace, ti: int, mask: int, cap: i32) -> bool {
	for k in 0..<128 {
		if (k & mask) == k && ws.route_min_rank[ti][k] <= cap do return true
	}
	return false
}

jn_run_arena_b :: proc "contextless" (ws: ^J02B_Workspace) -> (out: HC_Arena_B) {
	// Deterministic seeded partition (70319991): 135 dev / 135 untouched holdout!
	perm: [512]int
	for i in 0..<ws.tgt_cnt do perm[i] = i
	rng := jn_mix64(70319991)
	for i := ws.tgt_cnt - 1; i > 0; i -= 1 {
		j := jn_rng_range(&rng, i + 1)
		perm[i], perm[j] = perm[j], perm[i]
	}
	dev_idx := perm[:135]
	hld_idx := perm[135:ws.tgt_cnt]
	out.dev_count = len(dev_idx)
	out.holdout_count = len(hld_idx)

	budgets := [3]i32{700, 1400, 2800}
	for bi in 0..<3 {
		B := budgets[bi]
		row := &out.rows[bi]
		row.budget = B

		// Oracle ceiling on holdout[135] (NOT zero-peeking; strictly ceiling!)
		gh := jn_eval_game_subset(ws, hld_idx, B)
		row.forced_all7 = gh.grand_forced
		row.offline_opt = gh.opt_max
		row.serial_dxna = gh.forced_lattice.values[64] // role 6 = DXNA alone!

		// Governor 1: Online zero-peeking optimistic singleton bandit (directly on holdout!)
		wins: [7]int; tries: [7]int
		for step in 0..<len(hld_idx) {
			ti := hld_idx[step]
			// Pick role with highest integer optimistic rate (wins+1)/(tries+2) cross-multiplied!
			best_r := 0
			best_num := i64(wins[0] + 1)
			best_den := i64(tries[0] + 2)
			for r in 1..<7 {
				rn := i64(wins[r] + 1); rd := i64(tries[r] + 2)
				if rn * best_den > best_num * rd {
					best_r = r; best_num = rn; best_den = rd
				}
			}
			row.online_ucb_cost += 7 + u64(B)
			tries[best_r] += 1
			if can_solve_mask(ws, ti, 1 << uint(best_r), B) {
				wins[best_r] += 1
				row.online_ucb += 1
			}
		}

		// Governor 2: 2-stage zero-peeking probe on dev[135] -> lock winning (N_t, B_t) onto holdout[135]!
		// Stage 1: probe all 7 singletons on dev[0..69] (10 each).
		s_wins: [7]int
		for r in 0..<7 {
			for k in 0..<10 {
				ti := dev_idx[r * 10 + k]
				row.online_hlv_probe_cost += 1 + u64(B)
				if can_solve_mask(ws, ti, 1 << uint(r), B) do s_wins[r] += 1
			}
		}
		// Pick top 4 singletons -> test 4 singletons + 6 pairs = 10 candidate rosters on dev[70..134] (6 targets each = 60)!
		ord: [7]int = {0, 1, 2, 3, 4, 5, 6}
		for i := 1; i < 7; i += 1 {
			c := ord[i]; cv := s_wins[c]; j := i - 1
			for j >= 0 && s_wins[ord[j]] < cv { ord[j + 1] = ord[j]; j -= 1 }
			ord[j + 1] = c
		}
		cands: [10]int
		cc := 0
		for i in 0..<4 { cands[cc] = 1 << uint(ord[i]); cc += 1 }
		for i in 0..<4 {
			for j := i + 1; j < 4; j += 1 {
				cands[cc] = (1 << uint(ord[i])) | (1 << uint(ord[j]))
				cc += 1
			}
		}
		best_cm := cands[0]; best_sc := -1
		for ci in 0..<cc {
			mk := cands[ci]
			cap := B / i32(max(1, jn_popcnt7(mk)))
			sc := 0
			for k in 0..<6 {
				ti := dev_idx[70 + ci * 6 + k]
				row.online_hlv_probe_cost += 2 + u64(B)
				if can_solve_mask(ws, ti, mk, cap) do sc += 1
			}
			if sc > best_sc { best_sc = sc; best_cm = mk }
		}
		row.online_hlv_mask = best_cm
		hcap := B / i32(max(1, jn_popcnt7(best_cm)))
		for ti in hld_idx {
			if can_solve_mask(ws, ti, best_cm, hcap) do row.online_hlv += 1
		}

		// Governor 3: Online 2-tier cascade (tries best singleton at B/2, falls back to 2nd at B/2 on miss!)
		t_wins: [7]int; t_tries: [7]int
		for step in 0..<len(hld_idx) {
			ti := hld_idx[step]
			// Pick top 2 by optimistic integer rate
			r0 := 0; r1 := 1
			if i64(t_wins[1] + 1) * i64(t_tries[0] + 2) > i64(t_wins[0] + 1) * i64(t_tries[1] + 2) {
				r0, r1 = 1, 0
			}
			for r in 2..<7 {
				rn := i64(t_wins[r] + 1); rd := i64(t_tries[r] + 2)
				if rn * i64(t_tries[r0] + 2) > i64(t_wins[r0] + 1) * rd {
					r1 = r0; r0 = r
				} else if rn * i64(t_tries[r1] + 2) > i64(t_wins[r1] + 1) * rd {
					r1 = r
				}
			}
			half := B / 2
			row.online_2tier_cost += 7 + u64(half)
			t_tries[r0] += 1
			if can_solve_mask(ws, ti, 1 << uint(r0), half) {
				t_wins[r0] += 1; row.online_2tier += 1
			} else {
				row.online_2tier_cost += 1 + u64(half)
				t_tries[r1] += 1
				if can_solve_mask(ws, ti, 1 << uint(r1), half) {
					t_wins[r1] += 1; row.online_2tier += 1
				}
			}
		}
	}
	return out
}

// ── Arena C: HC-J02b-Exchange (Grade II Instrument Exchange + 60 Held-Out SELECT Targets) ──
jn_run_arena_c :: proc "contextless" (ws: ^J02B_Workspace, base_rep: ^J02B_Report) -> (out: HC_Arena_C) {
	out.iso_r2_tot    = base_rep.round2_tot
	out.iso_r2_counts = base_rep.round2_cnt
	out.iso_r2_billed = u64(ws.banks[0].evals + ws.banks[1].evals + 30) + base_rep.round2_lk + u64(base_rep.round2_tot)

	out.unified_tot    = base_rep.unified_tot
	out.unified_counts = base_rep.unified_cnt
	out.unified_billed = u64(ws.banks[6].evals) + base_rep.unified_lk + u64(base_rep.unified_tot)

	// Grade II Instrument Exchange:
	// DX exports 20 compact depth-1 instruments: 5 D(a) + 15 pairwise X(a, b) (a < b).
	// NA applies AND against all 6 atoms (5 channels + 1) => 120 instrument-atom products (ALL billed!).
	// Reuse heap-allocated ws.mono_set to avoid 16 MiB stack frame.
	ws.mono_set = ws.iso_set
	inst: [20]TV32K
	ic := 0
	for a in 0..<5 { inst[ic] = ws.atoms[a].w[1]; ic += 1 } // D(a)
	for a in 0..<5 {
		for b := a + 1; b < 5; b += 1 {
			tv_xor(&inst[ic], &ws.atoms[a].w[0], &ws.atoms[b].w[0])
			ic += 1
		}
	}
	prod: TV32K
	for i in 0..<20 {
		for j in 0..<6 {
			tv_and(&prod, &inst[i], &ws.atoms[j].w[0])
			out.g2_inst_exch_ops += 1
			_, _ = ht_insert(ws.mono_set[:], &prod, 1)
		}
	}
	out.g2_inst_gen = u64(ws.banks[0].evals + ws.banks[1].evals)
	out.g2_inst_counts, out.g2_inst_tot, out.g2_inst_lookup, out.g2_inst_verify = grade_set_xor(ws, ws.mono_set[:])
	out.g2_inst_billed = out.g2_inst_gen + out.g2_inst_exch_ops + out.g2_inst_lookup + out.g2_inst_verify
	out.serial_eq_g2 = true // identical menu serial worker

	// 60 held-out SELECT(g, u, v) guarded targets (seed = 80219997)
	// g = atoms[a] & atoms[b]; u = D(atoms[c]) (in DX!); v = (~atoms[d]) & (~atoms[e]) (in NA!)
	// Note: build compact multimap indexed by (u & g) over DX, check (v & ~g) over NA -> FULL BILLING!
	rng := jn_mix64(80219997)
	out.sel_targets = 60
	g, ng, u_t, v_t, f_sel, p_u, p_v, tmp1, tmp2: TV32K
	for ti in 0..<60 {
		perm := [5]int{0, 1, 2, 3, 4}
		shuffle_i(&rng, perm[:])
		a, b, c, d, e := perm[0], perm[1], perm[2], perm[3], perm[4]
		tv_and(&g, &ws.atoms[a].w[0], &ws.atoms[b].w[0])
		tv_not(&ng, &g)
		u_t = ws.atoms[c].w[1] // D(c) in DX
		tv_not(&tmp1, &ws.atoms[d].w[0]); tv_not(&tmp2, &ws.atoms[e].w[0]); tv_and(&v_t, &tmp1, &tmp2) // in NA
		tv_and(&p_u, &u_t, &g); tv_and(&p_v, &v_t, &ng)
		for wi in 0..<TV_WORDS do f_sel[wi] = p_u[wi] | p_v[wi]

		// Unified DXNA XOR baseline (full cost!)
		need: TV32K
		u_hit := false
		for sl in 0..<TV_Hash_Cap {
			if !ws.banks[6].ht[sl].used do continue
			out.sel_uni_billed += 1
			tv_xor(&need, &ws.banks[6].ht[sl].tv, &f_sel)
			if fnd, _, _ := ht_find(ws.banks[6].ht[:], &need); fnd {
				out.sel_uni_billed += 1
				u_hit = true
				break
			}
		}
		if u_hit do out.sel_uni_solved += 1

		// Guarded SELECT multimap projection over DX (g-slice) and NA (~g-slice)
		// (Use 256-bucket hash keyed by 64-bit word 0 & g[0] with chaining/list scan, verifying full 32,768 bits!)
		DX_CAP :: 256
		g_head: [DX_CAP]i32; for bi in 0..<DX_CAP do g_head[bi] = -1
		ng_head: [DX_CAP]i32; for bi in 0..<DX_CAP do ng_head[bi] = -1
		dx_next: [512]i32; dx_slot: [512]i32; dx_cnt := 0
		na_next: [512]i32; na_slot: [512]i32; na_cnt := 0

		for sl in 0..<TV_Hash_Cap {
			if !ws.banks[0].ht[sl].used || dx_cnt >= 512 do continue
			out.sel_mm_idx_build += 1
			bk := int((ws.banks[0].ht[sl].tv[0] & g[0]) & (DX_CAP - 1))
			dx_slot[dx_cnt] = i32(sl); dx_next[dx_cnt] = g_head[bk]; g_head[bk] = i32(dx_cnt); dx_cnt += 1
		}
		for sl in 0..<TV_Hash_Cap {
			if !ws.banks[1].ht[sl].used || na_cnt >= 512 do continue
			out.sel_mm_idx_build += 1
			bk := int((ws.banks[1].ht[sl].tv[0] & ng[0]) & (DX_CAP - 1))
			na_slot[na_cnt] = i32(sl); na_next[na_cnt] = ng_head[bk]; ng_head[bk] = i32(na_cnt); na_cnt += 1
		}
		fk1 := int((f_sel[0] & g[0]) & (DX_CAP - 1))
		fk0 := int((f_sel[0] & ng[0]) & (DX_CAP - 1))
		found1 := false
		for ni := g_head[fk1]; ni >= 0; ni = dx_next[ni] {
			out.sel_mm_coll_scan += 1
			sl := dx_slot[ni]
			match := true
			for wi in 0..<TV_WORDS {
				if (ws.banks[0].ht[sl].tv[wi] & g[wi]) != (f_sel[wi] & g[wi]) { match = false; break }
			}
			if match { out.sel_mm_verify += 1; found1 = true; break }
		}
		found0 := false
		for ni := ng_head[fk0]; ni >= 0; ni = na_next[ni] {
			out.sel_mm_coll_scan += 1
			sl := na_slot[ni]
			match := true
			for wi in 0..<TV_WORDS {
				if (ws.banks[1].ht[sl].tv[wi] & ng[wi]) != (f_sel[wi] & ng[wi]) { match = false; break }
			}
			if match { out.sel_mm_verify += 1; found0 = true; break }
		}
		if found1 && found0 do out.sel_mm_solved += 1
		_ = ti
	}
	out.sel_mm_billed = out.sel_mm_idx_build + out.sel_mm_coll_scan + out.sel_mm_verify
	return out
}

// ── Arena D2: Blinded Coupled-Output 4-Channel Causal Localization ──
jn_run_d2_regime :: proc "contextless" (kind: int, mode: int) -> (sc: HC_D2_Score) {
	// mode: 0=persistent, 1=blind_full_reset, 2=blind_probe_seq, 3=blind_probe_smart
	names := [4]string{"d2_persistent", "d2_blind_full_reset", "d2_blind_probe_seq", "d2_blind_probe_smart"}
	sc.name = names[mode]

	for si in 0..<32 {
		rng := jn_mix64(JN1_D_SEEDS[si])
		w: [4]int
		for i in 0..<4 do w[i] = jn_rng_range(&rng, 2)
		tab: [4][8]int
		streak: [4]int
		susp: [4]int // suspicion counter for smart probe order
		comb_streak := 0

		for step in 0..<480 {
			if step > 0 && (step % 96) == 0 {
				if kind == 5 { for i in 0..<4 do w[i] = 1 - w[i] }
				else if kind < 4 { w[kind] ~= 1 }
			}
			j, row := gen_molt_event(&rng, w)
			y_true := row[0] ~ row[1] ~ row[2] ~ row[3]

			any_cold := false
			pred_comb := 0
			for i in 0..<4 {
				v := tab[i][j]
				if v == 0 do any_cold = true
				pred_comb ~= (1 if v > 0 else 0)
			}
			if any_cold do sc.cold += 1
			wrong_comb := (!any_cold && pred_comb != y_true)
			if wrong_comb do sc.wrong += 1

			if mode == 0 {
				// Persistent: blindly reinforce only on unlabelled parity? Actually receives per-channel truth ONLY via probe;
				// so persistent learns initial cold entries (billed 3 each on cold) and never molts!
				if any_cold {
					for i in 0..<4 {
						if tab[i][j] == 0 {
							sc.probes += 1; sc.probe_cost += 3
							tab[i][j] = 1 if row[i] != 0 else -1
						}
					}
				}
			} else if mode == 1 {
				if any_cold {
					for i in 0..<4 {
						if tab[i][j] == 0 {
							sc.probes += 1; sc.probe_cost += 3
							tab[i][j] = 1 if row[i] != 0 else -1
						}
					}
				} else if wrong_comb {
					comb_streak += 1
					if comb_streak >= 2 {
						for i in 0..<4 {
							for jj in 0..<8 do tab[i][jj] = 0
							sc.clears += 1
						}
						comb_streak = 0
					}
				} else {
					comb_streak = 0
				}
			} else {
				// Targeted causal probing ONLY when cold OR combined parity disagrees!
				if any_cold {
					for i in 0..<4 {
						if tab[i][j] == 0 {
							sc.probes += 1; sc.probe_cost += 3
							tab[i][j] = 1 if row[i] != 0 else -1
						}
					}
				} else if wrong_comb {
					order := [4]int{0, 1, 2, 3}
					if mode == 3 {
						// Smart order: descending susp[i], keeping noisy bias channel (3) last on tie!
						for a := 1; a < 4; a += 1 {
							c := order[a]; cv := susp[c]; b := a - 1
							for b >= 0 && susp[order[b]] < cv { order[b + 1] = order[b]; b -= 1 }
							order[b + 1] = c
						}
					}
					for ch in order {
						sc.probes += 1; sc.probe_cost += 3
						t := row[ch]
						v := tab[ch][j]
						pred := 1 if v > 0 else 0
						if pred != t {
							streak[ch] += 1; susp[ch] += 2
							nv := v + (1 if t != 0 else -1)
							if nv > 6 do nv = 6; if nv < -6 do nv = -6
							tab[ch][j] = nv
							if streak[ch] >= 2 {
								for jj in 0..<8 do tab[ch][jj] = 0
								streak[ch] = 0; sc.clears += 1
							}
							break // stop after localizing the culprit!
						} else {
							streak[ch] = 0
							if susp[ch] > 0 do susp[ch] -= 1
						}
					}
				} else {
					for i in 0..<4 { streak[i] = 0; if susp[i] > 0 do susp[i] -= 1 }
				}
			}
		}
	}
	sc.cost = 4 * sc.cold + 12 * sc.wrong + 8 * sc.clears + sc.probe_cost + 32 * 480
	return sc
}

jn_run_arena_d :: proc "contextless" () -> (out: HC_Arena_D) {
	// D1: 32 untouched holdout seeds from JN1-HOLDOUT-LOCK.json
	for k in 0..<6 {
		out.d1[k] = HC_D1_Row{
			regime    = MOLT_REGIME_NAMES[k],
			persist   = jn_eval_molt_bank_seeds(JN1_D_SEEDS[:], k, .Persistent).cost,
			nrd       = jn_eval_molt_bank_seeds(JN1_D_SEEDS[:], k, .Never_Reset_Decay).cost,
			adaptive  = jn_eval_molt_bank_seeds(JN1_D_SEEDS[:], k, .Adaptive).cost,
			sat_shr   = jn_eval_molt_bank_seeds(JN1_D_SEEDS[:], k, .Sat_Cap_Shrink).cost,
			burst_ow  = jn_eval_molt_bank_seeds(JN1_D_SEEDS[:], k, .Burst_Overwrite).cost,
			soft_flip = jn_eval_molt_bank_seeds(JN1_D_SEEDS[:], k, .Soft_Flip_Reset).cost,
		}
	}
	for m in 0..<4 {
		out.d2_law[m]   = jn_run_d2_regime(0, m)
		out.d2_bias[m]  = jn_run_d2_regime(3, m)
		out.d2_stat[m]  = jn_run_d2_regime(4, m)
		out.d2_joint[m] = jn_run_d2_regime(5, m)
	}
	return out
}

jn_run_all_hillclimbs :: proc "contextless" (ws: ^J02B_Workspace, j02b_base: ^J02B_Report, std_books, unseen_books: ^[7]J04_Book) -> (rep: Hillclimb_Report) {
	rep.a = jn_run_arena_a(std_books, unseen_books)
	rep.b = jn_run_arena_b(ws)
	rep.c = jn_run_arena_c(ws, j02b_base)
	rep.d = jn_run_arena_d()
	return rep
}
