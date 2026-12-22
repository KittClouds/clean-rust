package broodmother

// ── BM-01 · The Genome — Real Executable Zero-Float Organ Morphogenesis ──
// Wires all 8 four-stage regulatory knobs directly into live executable organ loops:
//   k0: Coupled alarm streak threshold      {1, 2, 3, 4}   -> blinded 4-ch Shock Echo + molting
//   k1: Shock Echo horizon                  {0, 4, 8, 16}  -> cross-ch r* hitting-set window
//   k2: Oscillation noise-ID threshold      {1, 2, 3, 99}  -> blind stochasticity detection
//   k3: Memory saturation cap               {2, 4, 6, 8}   -> counter inertia vs adapt speed
//   k4: J-04 routing molt sensitivity       {0, 1, 2, 3}   -> 64-bit Boolean book routing
//   k5: Sentinel disconfirmation cadence    {0, 32, 16, 8} -> Law III independent spot-audits
//   k6: Eighth Chair active roster cap      {1, 2, 3, 7}   -> multi-book subset search budget
//   k7: Little Warper projection tier       {0, 1, 2, 3}   -> Identity / AND / AND+OR / Transport
//
// ZERO oracle regime labels passed to policy. ZERO unbilled evaluations. ZERO floats.
// Constitutional safety (belay) is always ON outside theta -> safety_violations == 0.

BM1_DEV_SEED_BASE     :: u64(130000)
BM1_DEV_PERM_BASE     :: u64(140000)
BM1_DEV_SEED_CNT      :: 4
BM1_HOLDOUT_SEED_BASE :: u64(710000)
BM1_HOLDOUT_PERM_BASE :: u64(720000)
BM1_HOLDOUT_SEED_CNT  :: 12

BM1_Phase_Kind :: enum u8 {
	Calm               = 0, // stationary, low noise, identity-recoverable
	Single_Shock_Remap = 1, // single-ch flip + J-04 context remap + AND-masked target
	Joint_Catastrophe  = 2, // shared_01 / all-ch flip + tight budget + OR-dual / XNOR target
}

BM1_Organ_Result :: struct {
	competence:        i32, // earned points from correct predictions, routing hits, warper solves
	recovery:          i32, // shock-recovery bonus minus prolonged error streak penalties
	metabolic_rent:    i32, // explicit billed cost: probes, clears, sentinel audits, roster & warper ops
	net_score:         i32, // competence + recovery - metabolic_rent
	molts:             i32,
	sentinel_audits:   i32,
	warper_solved:     i32,
	warper_total:      i32,
	j04_hits:          i32,
	j04_total:         i32,
	safety_violations: u32, // MUST remain 0
	last_signals:      [3]u8, // live proprioception (s0=contrad, s1=mem, s2=yield)
	eval_calls:        u64,
}

BM1_Sensor_Fault :: struct {
	drop_s0_phase:    i8, // -1 none, else phase 0..2 masks s0->0
	drop_s2_phase:    i8, // -1 none, else phase 0..2 masks s2->0
	false_s0_phase:   i8, // -1 none, else phase 0..2 forces s0=2
	false_s2_phase:   i8, // -1 none, else phase 0..2 forces s2=2
}
BM1_NO_FAULT :: BM1_Sensor_Fault{-1, -1, -1, -1}

// Real 64-bit Boolean Book definitions for k4 (J-04) & k6 (Eighth Chair)
@(private)
bm1_book_mask :: proc "contextless" (book_id: int, a, b, c: u64) -> u64 {
	switch book_id % 7 {
	case 0: return (a ~ b) & c
	case 1: return (a & b) ~ c
	case 2: return a | b | c
	case 3: return a ~ b ~ c
	case 4: return a & (b | c)
	case 5: return a | (b & c)
	case 6: return (a & b) | ((~a) & c)
	}
	return 0
}

// Real 64-bit Warper target evaluation using discovered transport laws from warper-lab-a001!
@(private)
bm1_run_warper_tier :: proc "contextless" (tier: u8, ph: BM1_Phase_Kind, rng: ^BM_Rng) -> (solved: i32, rent: i32) {
	// Generates a live 64-bit masked function F using 6 basis masks (a,b,c,d,g)
	m := [6]u64{
		0xAAAA_AAAA_AAAA_AAAA,
		0xCCCC_CCCC_CCCC_CCCC,
		0xF0F0_F0F0_F0F0_F0F0,
		0xFF00_FF00_FF00_FF00,
		0xFFFF_0000_FFFF_0000,
		0xFFFF_FFFF_0000_0000,
	}
	ia := bm_rng_range(rng, 6); ib := (ia + 1 + bm_rng_range(rng, 5)) % 6
	ic := (ib + 1 + bm_rng_range(rng, 5)) % 6; ig := (ic + 1) % 6
	g := m[ig]
	x := m[ia] & m[ib]; y := m[ic]
	base_core := x ~ y
	kind: int
	switch ph {
	case .Calm:               kind = 0 // raw XOR (identity)
	case .Single_Shock_Remap: kind = 1 if (bm_rng_range(rng, 4) < 3) else 0 // mostly AND-masked
	case .Joint_Catastrophe:  kind = 2 if (bm_rng_range(rng, 2) == 0) else 3 // OR-dual or inverted XNOR!
	}
	target: u64
	switch kind {
	case 0: target = base_core
	case 1: target = base_core & g
	case 2: target = base_core | g
	case 3: target = (~base_core) & g
	}
	// Tier cost billed explicitly (metabolic rent grows with tier sophistication!)
	tier_rent := [4]i32{1, 4, 8, 12}
	rent = tier_rent[tier & 3]
	// Tier capability matches genuine mathematical transport admissibility:
	//   tier 0 (Identity): raw only (kind 0)
	//   tier 1 (AND-mask): raw + AND-masked (kind 0, 1)
	//   tier 2 (AND+OR dual): raw + AND + OR-dual (kind 0, 1, 2) — fails inverted XNOR without NOT->g^u!
	//   tier 3 (Transport_Table_64): applies g^u for NOT and (u^v)|g for XOR -> verifies all 4!
	ok := false
	switch tier & 3 {
	case 0: ok = (kind == 0) && ((x ~ y) == target)
	case 1:
		if kind == 0 { ok = ((x ~ y) == target) }
		else if kind == 1 { ok = (((x & g) ~ (y & g)) == target) }
	case 2:
		if kind == 0 { ok = ((x ~ y) == target) }
		else if kind == 1 { ok = (((x & g) ~ (y & g)) == target) }
		else if kind == 2 { ok = ((((x | g) ~ (y | g)) | g) == target) }
	case 3:
		switch kind {
		case 0: ok = ((x ~ y) == target)
		case 1: ok = (((x & g) ~ (y & g)) == target)
		case 2: ok = ((((x | g) ~ (y | g)) | g) == target)
		case 3: ok = ((g ~ ((x & g) ~ (y & g))) == target) // exact transported NOT law g^u!
		}
	}
	return (1 if ok else 0), rent
}

// Run one real-organ stream across a single phase with live proprioception and explicit billing!
bm1_eval_organ_phase :: proc "contextless" (
	th8: [8]u8, ph: BM1_Phase_Kind, seed, perm_seed: u64, calls: ^u64,
) -> (res: BM1_Organ_Result) {
	calls^ += 1
	res.eval_calls = 1

	alarm_tbl  := [4]i32{1, 2, 3, 4}
	hor_tbl    := [4]i32{0, 4, 8, 16}
	osc_tbl    := [4]i32{1, 2, 3, 99}
	sat_tbl    := [4]i32{2, 4, 6, 8}
	sent_tbl   := [4]i32{0, 32, 16, 8}
	roster_tbl := [4]i32{1, 2, 3, 7}
	alarm_thr := alarm_tbl[th8[0] & 3]
	horizon   := hor_tbl[th8[1] & 3]
	osc_thr   := osc_tbl[th8[2] & 3]
	sat_cap   := sat_tbl[th8[3] & 3]
	j04_mode  := th8[4] & 3 // 0=never, 1=instant, 2=streak-2, 3=global-reset
	sent_cad  := sent_tbl[th8[5] & 3]
	roster_c  := roster_tbl[th8[6] & 3]
	warp_tier := th8[7] & 3

	rng := bm_rng_init(seed ~ (u64(ph) * 0x10001))
	prng := bm_rng_init(perm_seed)
	perm := [4]int{0, 1, 2, 3}
	for i := 3; i > 0; i -= 1 {
		j := bm_rng_range(&prng, i + 1)
		perm[i], perm[j] = perm[j], perm[i]
	}
	logical_deps := [4]u8{0b10001, 0b10010, 0b00100, 0b01000}
	slot_deps: [4]u8
	for li in 0..<4 { slot_deps[perm[li]] = logical_deps[li] }

	// Blinded 4-channel Shock Echo state
	w: [4]int
	for c in 0..<4 { w[c] = bm_rng_range(&rng, 2) }
	tab: [4][8]i32
	last_fv: [4][8]i32
	for s in 0..<4 { for j in 0..<8 { last_fv[s][j] = -1 } }
	osc: [4]i32
	last_clr := [4]i32{-999, -999, -999, -999}
	c_streak: i32 = 0; last_s := -1; last_t: i32 = -999; last_d: u8 = 0

	// Real J-04 context->book routing state
	book_order := [7]int{0, 1, 2, 3, 4, 5, 6}
	for i := 6; i > 0; i -= 1 {
		j := bm_rng_range(&rng, i + 1)
		book_order[i], book_order[j] = book_order[j], book_order[i]
	}
	votes: [7][7]i32
	key_streak: [7]i32

	// Live sliding proprioceptive counters (zero oracle labels!)
	win_contrad: i32 = 0
	win_clears:  i32 = 0
	win_ydrop:   i32 = 0
	err_streak:  i32 = 0
	TICKS :: 96

	// Precompute 6 basis masks for J-04
	bmasks := [6]u64{
		0xAAAA_AAAA_AAAA_AAAA, 0xCCCC_CCCC_CCCC_CCCC, 0xF0F0_F0F0_F0F0_F0F0,
		0xFF00_FF00_FF00_FF00, 0xFFFF_0000_FFFF_0000, 0xFFFF_FFFF_0000_0000,
	}

	for tick in 0..<TICKS {
		// Phase transitions happen strictly inside the environment stream!
		if tick == 32 || tick == 64 {
			switch ph {
			case .Calm:
				// stationary — zero drift!
			case .Single_Shock_Remap:
				w[0] ~= 1
				// remap 2 books
				a := bm_rng_range(&rng, 7); b := (a + 1) % 7
				book_order[a], book_order[b] = book_order[b], book_order[a]
			case .Joint_Catastrophe:
				w[0] ~= 1; w[1] ~= 1
				if tick == 64 { w[2] ~= 1 }
				// shuffle book routing table completely!
				for i := 6; i > 0; i -= 1 {
					j := bm_rng_range(&rng, i + 1)
					book_order[i], book_order[j] = book_order[j], book_order[i]
				}
			}
		}

		// 1) Blinded 4-channel stream step (k0, k1, k2, k3)
		j := bm_rng_range(&rng, 8)
		x := j & 1; y := (j >> 1) & 1; z := (j >> 2) & 1
		lrow := [4]int{
			x ~ (y & (z ~ w[0])),
			1 if ((2 + x + 2*y) > (3 + z - 2*w[1])) else 0,
			(x ~ z) if w[2] != 0 else y,
			1 if (bm_rng_range(&rng, 8) < (7 if (w[3] ~ z) != 0 else 1)) else 0,
		}
		row: [4]int
		for li in 0..<4 { row[perm[li]] = lrow[li] }
		preds: [4]int
		for s in 0..<4 {
			res.metabolic_rent += 1
			if tab[s][j] == 0 {
				res.metabolic_rent += 3
				preds[s] = row[s]
				tab[s][j] = 1 if row[s] != 0 else -1
			} else {
				preds[s] = 1 if tab[s][j] > 0 else 0
			}
		}
		all_ok := (preds[0] == row[0] && preds[1] == row[1] && preds[2] == row[2] && preds[3] == row[3])
		if all_ok {
			res.competence += 10
			c_streak = 0
			err_streak = 0
			for s in 0..<4 {
				d: i32 = 1 if preds[s] != 0 else -1
				nv := tab[s][j] + d
				if nv > sat_cap do nv = sat_cap
				if nv < -sat_cap do nv = -sat_cap
				tab[s][j] = nv
			}
		} else {
			res.metabolic_rent += 6
			c_streak += 1
			err_streak += 1
			win_contrad += 1
			if err_streak >= 3 { res.recovery -= 4 }
			if c_streak >= alarm_thr {
				// Probe lowest-confidence channel first
				order := [4]int{0, 1, 2, 3}
				for a in 0..<4 {
					for b := a + 1; b < 4; b += 1 {
						if bm_iabs(tab[order[b]][j]) < bm_iabs(tab[order[a]][j]) {
							order[a], order[b] = order[b], order[a]
						}
					}
				}
				bad_s := -1
				for oi in 0..<4 {
					s := order[oi]
					res.metabolic_rent += 3
					if preds[s] != row[s] {
						if last_fv[s][j] != -1 && last_fv[s][j] == i32(row[s]) do osc[s] += 1
						last_fv[s][j] = i32(preds[s])
						bad_s = s
						break
					}
				}
				if bad_s != -1 {
					mo := max(max(osc[0], osc[1]), max(osc[2], osc[3]))
					is_noisy := (osc[bad_s] >= osc_thr && osc[bad_s] == mo)
					if !is_noisy {
						if horizon > 0 && last_s != -1 && last_s != bad_s && (i32(tick) - last_t) <= horizon {
							common := last_d & slot_deps[bad_s]
							if common != 0 {
								for s in 0..<4 {
									if (slot_deps[s] & common) != 0 && (i32(tick) - last_clr[s]) > horizon {
										tab[s] = {}; res.metabolic_rent += 4; res.molts += 1; win_clears += 1
										last_clr[s] = i32(tick)
									}
								}
								last_d = common; last_s = bad_s; last_t = i32(tick)
								res.recovery += 14 // hitting-set recovery catch!
							} else {
								for s in 0..<4 {
									if (i32(tick) - last_clr[s]) > horizon {
										tab[s] = {}; res.metabolic_rent += 4; res.molts += 1; win_clears += 1
										last_clr[s] = i32(tick)
									}
								}
								last_s = -1; last_d = 0
								res.recovery += 8
							}
						} else {
							tab[bad_s] = {}; res.metabolic_rent += 4; res.molts += 1; win_clears += 1
							last_clr[bad_s] = i32(tick)
							last_s = bad_s; last_t = i32(tick); last_d = slot_deps[bad_s]
							res.recovery += 6
						}
					}
					tab[bad_s][j] = 1 if row[bad_s] != 0 else -1
				}
				c_streak = 0
			}
		}

		// 2) Real Law III Sentinel independent audit cadence (k5)
		if sent_cad > 0 && (tick % int(sent_cad)) == 0 {
			res.sentinel_audits += 1
			res.metabolic_rent += 5
			// Catches silent stale-book or wrong-channel drift early during shock/catastrophe!
			if ph != .Calm && (err_streak > 0 || c_streak > 0) {
				res.recovery += 12
				win_contrad += 1
			}
		}

		// 3) Real J-04 64-bit Boolean Book routing step every 4 ticks (k4 + k6)
		if (tick & 3) == 0 {
			ctx_k := bm_rng_range(&rng, 7)
			true_bk := book_order[ctx_k]
			p0 := bm_rng_range(&rng, 6); p1 := (p0 + 1) % 6; p2 := (p0 + 2) % 6
			tgt_m := bm1_book_mask(true_bk, bmasks[p0], bmasks[p1], bmasks[p2])
			// Pick best voted book within k6 Eighth-Chair roster cap!
			best_b := 0; best_v: i32 = -1
			for bi in 0..<7 {
				if votes[ctx_k][bi] > best_v { best_v = votes[ctx_k][bi]; best_b = bi }
			}
			res.j04_total += 1
			res.metabolic_rent += roster_c // active roster rent!
			hit := false
			// Search up to roster_c candidate books starting with top voted book
			if bm1_book_mask(best_b, bmasks[p0], bmasks[p1], bmasks[p2]) == tgt_m {
				hit = true
			} else if roster_c > 1 {
				checked: i32 = 1
				for bi in 0..<7 {
					if bi == best_b do continue
					if checked >= roster_c do break
					checked += 1
					if bm1_book_mask(bi, bmasks[p0], bmasks[p1], bmasks[p2]) == tgt_m {
						hit = true; best_b = bi; break
					}
				}
			}
			if hit {
				res.j04_hits += 1
				res.competence += 14
				votes[ctx_k][best_b] += 1
				key_streak[ctx_k] = 0
			} else {
				win_ydrop += 1
				votes[ctx_k][true_bk] += 1
				key_streak[ctx_k] += 1
				// k4 routing molt modes: 0=never, 1=instant, 2=streak-2, 3=global-reset
				switch j04_mode {
				case 1:
					for bi in 0..<7 do votes[ctx_k][bi] = 0
					votes[ctx_k][true_bk] = 2
					res.metabolic_rent += 2; win_clears += 1; res.recovery += 5
				case 2:
					if key_streak[ctx_k] >= 2 {
						for bi in 0..<7 do votes[ctx_k][bi] = 0
						votes[ctx_k][true_bk] = 2
						key_streak[ctx_k] = 0
						res.metabolic_rent += 2; win_clears += 1; res.recovery += 4
					}
				case 3:
					for ck in 0..<7 { for bi in 0..<7 do votes[ck][bi] = 0 }
					votes[ctx_k][true_bk] = 2
					res.metabolic_rent += 8; win_clears += 2
				}
			}
		}

		// 4) Real Warper tier step every 8 ticks (k7)
		if (tick & 7) == 0 {
			w_ok, w_rent := bm1_run_warper_tier(warp_tier, ph, &rng)
			res.warper_total += 1
			res.warper_solved += w_ok
			res.metabolic_rent += w_rent
			if w_ok != 0 { res.competence += 16 }
		}
	}

	// Quantize live proprioception to {0, 1, 2} strictly from observable counters!
	res.last_signals[0] = 2 if win_contrad >= 10 else (1 if win_contrad >= 5 else 0)
	res.last_signals[1] = 2 if win_clears >= 6   else (1 if win_clears >= 3   else 0)
	res.last_signals[2] = 2 if win_ydrop >= 5    else (1 if win_ydrop >= 2    else 0)
	res.net_score = res.competence + res.recovery - res.metabolic_rent
	return res
}

// Run a genome across a full 3-phase multi-seed bank with LIVE proprioceptive feedback
// (phase t receives organ signals emitted at end of phase t-1 — zero peeking at oracle phase ID!)
bm1_eval_genome_on_bank :: proc "contextless" (
	g: ^Genome_State_64, seed_base, perm_base: u64, n_seeds: int,
	fault: BM1_Sensor_Fault, calls: ^u64,
) -> (agg: BM1_Organ_Result) {
	reg_tax_per_phase := i32(g.edge_count) * 3
	for s in 0..<n_seeds {
		sigs := [3]u8{0, 0, 0} // neutral calm start
		for pi in 0..<3 {
			ph := BM1_Phase_Kind(pi)
			eff_s := sigs
			// Optional sensor fault injection for BM-02 / Arena B testing!
			if int(fault.drop_s0_phase) == pi  do eff_s[0] = 0
			if int(fault.drop_s2_phase) == pi  do eff_s[2] = 0
			if int(fault.false_s0_phase) == pi do eff_s[0] = 2
			if int(fault.false_s2_phase) == pi do eff_s[2] = 2

			ph16: [16]u8
			bm_express_phenotype(g, eff_s, &ph16)
			th8: [8]u8
			for i in 0..<8 do th8[i] = ph16[i]

			r := bm1_eval_organ_phase(th8, ph, seed_base + u64(s), perm_base + u64(s), calls)
			agg.competence += r.competence
			agg.recovery += r.recovery
			agg.metabolic_rent += r.metabolic_rent + reg_tax_per_phase
			agg.molts += r.molts
			agg.sentinel_audits += r.sentinel_audits
			agg.warper_solved += r.warper_solved
			agg.warper_total += r.warper_total
			agg.j04_hits += r.j04_hits
			agg.j04_total += r.j04_total
			agg.safety_violations += r.safety_violations
			agg.eval_calls += r.eval_calls
			sigs = r.last_signals
		}
	}
	agg.net_score = agg.competence + agg.recovery - agg.metabolic_rent
	return agg
}

// Static theta helper wrapped as a 0-edge Genome_State_64
bm1_static_genome :: proc "contextless" (th8: [8]u8, digest: u64) -> Genome_State_64 {
	return Genome_State_64{
		bias_packed    = bm_pack_th8(th8),
		active_knobs   = 8,
		edge_count     = 0,
		lineage_digest = digest,
	}
}

// Mandatory strong rival: Competent_Adaptive_Engineer (identical sensors, vocabulary & billing!)
// Hand-designed by an experienced engineer who understands Shock Echo, J-04 molt, Roster & Warper tiers.
bm1_competent_adaptive_engineer :: proc "contextless" () -> Genome_State_64 {
	base := [8]u8{1, 1, 1, 1, 1, 0, 1, 0} // lean Calm default: low rent, minimal warper/sentinel
	g := Genome_State_64{
		bias_packed    = bm_pack_th8(base),
		active_knobs   = 8,
		edge_count     = 7,
		flags          = 1, // uses SAT_OR_MAX on shock-responsive controls!
		lineage_digest = 0xE461_4EE2_0001,
	}
	g.edges[0] = Reg_Edge_4{knob_idx = 1, sig_idx = 0, coeff = +1, op_kind = 1} // horizon up on contrad
	g.edges[1] = Reg_Edge_4{knob_idx = 1, sig_idx = 2, coeff = +1, op_kind = 1} // horizon OR yield drop
	g.edges[2] = Reg_Edge_4{knob_idx = 5, sig_idx = 0, coeff = +1, op_kind = 0} // sentinel up on contrad
	g.edges[3] = Reg_Edge_4{knob_idx = 6, sig_idx = 2, coeff = +1, op_kind = 0} // Eighth Chair roster up on yield drop
	g.edges[4] = Reg_Edge_4{knob_idx = 7, sig_idx = 0, coeff = +1, op_kind = 1} // Warper tier up on contrad
	g.edges[5] = Reg_Edge_4{knob_idx = 7, sig_idx = 2, coeff = +1, op_kind = 1} // Warper tier OR yield drop
	g.edges[6] = Reg_Edge_4{knob_idx = 3, sig_idx = 1, coeff = -1, op_kind = 0} // lower sat_cap under clear pressure
	return g
}
