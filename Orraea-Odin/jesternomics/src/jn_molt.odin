package jesternomics

// ── Track 4 · J-05 Selective Developmental Molting (3 Seed Banks x 6 Regimes) ──
// Zero floats. Exact scalar cost: reads + checks + updates + 4*cold + 12*wrong + 8*clears.

Molt_Policy :: enum u8 {
	Persistent          = 0,
	Full                = 1,
	Rotated             = 2,
	Hybrid              = 3,
	Selective           = 4,
	Conservative        = 5,
	Never_Reset_Decay   = 6,
	Adaptive            = 7,
	// Arena D1 Hillclimb policies (HC-J05-Causal)
	Sat_Cap_Shrink      = 8,  // shrink sat cap +-6 -> +-2 during multi-channel streaks
	Burst_Overwrite     = 9,  // fast-overwrite +-1 on >=2 active streaks (no cold=4 wipe!)
	Soft_Flip_Reset     = 10, // flip proposal sign +-1 on streak instead of 0
}

MOLT_REGIME_NAMES := [6]string{"law", "price", "gauge", "bias", "stationary", "joint"}

Molt_Score :: struct {
	cost:          u64,
	reads:         u64,
	checks:        u64,
	updates:       u64,
	cold:          u64,
	wrong:         u64,
	clears:        u64,
	beats_persist: int,
}

Molt_Bank_Report :: struct {
	name:       string,
	persistent: [6]Molt_Score,
	full:       [6]Molt_Score,
	rotated:    [6]Molt_Score,
	hybrid:     [6]Molt_Score,
	sel2:       [6]Molt_Score,
	cons2:      [6]Molt_Score,
	nrd:        [6]Molt_Score,
	adaptive:   [6]Molt_Score,
	adap_wins_4_single: bool,
	adap_stat_ovhd_bps: i64, // basis points overhead vs persistent on stationary (< 100 bps = < 1%!)
}

J05_Report :: struct {
	banks: [3]Molt_Bank_Report,
}

@(private)
gen_molt_event :: proc "contextless" (rng: ^u64, w: [4]int) -> (j: int, row: [4]int) {
	j = jn_rng_range(rng, 8)
	x := j & 1
	y := (j >> 1) & 1
	z := (j >> 2) & 1
	row[0] = x ~ (y & (z ~ w[0]))
	row[1] = 1 if (2 + x + 2 * y) > (3 + z - 2 * w[1]) else 0
	row[2] = (x ~ z) if w[2] != 0 else y
	thr := 7 if (w[3] ~ z) != 0 else 1
	row[3] = 1 if jn_rng_range(rng, 8) < thr else 0
	return
}

jn_molt_episode :: proc "contextless" (seed: u64, kind: int, policy: Molt_Policy, limit: int = 2) -> (sc: Molt_Score) {
	rng := jn_mix64(seed)
	w: [4]int
	for i in 0..<4 do w[i] = jn_rng_range(&rng, 2)

	tab: [4][8]int
	streak: [4]int
	// For conservative distinct-context window (len 4)
	rec_j: [4]int
	rec_m: [4]u8
	rec_cnt := 0

	for step in 0..<480 {
		if step > 0 && (step % 96) == 0 {
			if kind == 5 { // joint
				for i in 0..<4 do w[i] = 1 - w[i]
			} else if kind < 4 {
				w[kind] ~= 1
			}
		}
		j, row := gen_molt_event(&rng, w)

		check_mask: u8 = 0
		active_now := 0
		for i in 0..<4 {
			if streak[i] > 0 do active_now += 1
		}
		sat_cap := 2 if (policy == .Sat_Cap_Shrink && active_now > 1) else 6

		for i in 0..<4 {
			t := row[i]
			v := tab[i][j]
			known := (v != 0)
			pred := 1 if v > 0 else 0
			wrong := known && (pred != t)
			sc.reads += 1
			sc.checks += 1
			if !known do sc.cold += 1
			if wrong do sc.wrong += 1
			if known {
				streak[i] = (streak[i] + 1) if wrong else 0
			}
			if streak[i] >= limit do check_mask |= u8(1) << uint(i)

			nv := v + (1 if t != 0 else -1)
			if nv > sat_cap do nv = sat_cap
			if nv < -sat_cap do nv = -sat_cap
			tab[i][j] = nv
			sc.updates += 1
		}

		// Recompute active streak count post-observation for adaptive & burst policies
		active_post := 0
		for i in 0..<4 {
			if streak[i] > 0 do active_post += 1
		}

		switch policy {
		case .Persistent:
			check_mask = 0
		case .Never_Reset_Decay:
			check_mask = 0
			for i in 0..<4 do tab[i][j] = 1 if row[i] != 0 else -1
		case .Full:
			if check_mask != 0 do check_mask = 0b1111
		case .Rotated:
			nm: u8 = 0
			for i in 0..<4 {
				if (check_mask & (u8(1) << uint(i))) != 0 do nm |= u8(1) << uint((i + 1) % 4)
			}
			check_mask = nm
		case .Hybrid:
			if (step % 24) == 23 do check_mask |= u8(1) << uint((step / 24) % 4)
		case .Selective:
			// keep check_mask
		case .Conservative:
			cur_m: u8 = 0
			for i in 0..<4 { if streak[i] > 0 do cur_m |= u8(1) << uint(i) }
			if rec_cnt < 4 {
				rec_j[rec_cnt] = j; rec_m[rec_cnt] = cur_m; rec_cnt += 1
			} else {
				for k in 0..<3 { rec_j[k] = rec_j[k + 1]; rec_m[k] = rec_m[k + 1] }
				rec_j[3] = j; rec_m[3] = cur_m
			}
			nm: u8 = 0
			for i in 0..<4 {
				if (check_mask & (u8(1) << uint(i))) == 0 do continue
				seen_ctx: u8 = 0
				dcnt := 0
				for k in 0..<rec_cnt {
					if (rec_m[k] & (u8(1) << uint(i))) != 0 {
						bit := u8(1) << uint(rec_j[k])
						if (seen_ctx & bit) == 0 { seen_ctx |= bit; dcnt += 1 }
					}
				}
				if dcnt >= 2 do nm |= u8(1) << uint(i)
			}
			check_mask = nm
		case .Adaptive:
			thr := 2 if active_post > 1 else 3
			check_mask = 0
			for i in 0..<4 {
				if streak[i] >= thr do check_mask |= u8(1) << uint(i)
			}
		case .Sat_Cap_Shrink:
			thr := 2 if active_post > 1 else 3
			check_mask = 0
			for i in 0..<4 {
				if streak[i] >= thr do check_mask |= u8(1) << uint(i)
			}
		case .Burst_Overwrite:
			check_mask = 0
			if active_post > 1 {
				// Fast-overwrite contradicted channels to +/-1 (no clear=8, no cold=4!)
				for i in 0..<4 {
					if streak[i] >= 1 {
						tab[i][j] = 1 if row[i] != 0 else -1
						streak[i] = 0
					}
				}
			} else {
				for i in 0..<4 {
					if streak[i] >= 3 do check_mask |= u8(1) << uint(i)
				}
			}
		case .Soft_Flip_Reset:
			thr := 2 if active_post > 1 else 3
			check_mask = 0
			for i in 0..<4 {
				if streak[i] >= thr {
					// Flip proposal sign immediately on current context (avoid cold=4), clear others?
					for jj in 0..<8 do tab[i][jj] = -1 if tab[i][jj] > 0 else (1 if tab[i][jj] < 0 else 0)
					streak[i] = 0
					sc.clears += 1 // still billed 8 for structural table molt!
				}
			}
		}

		for i in 0..<4 {
			if (check_mask & (u8(1) << uint(i))) != 0 {
				for jj in 0..<8 do tab[i][jj] = 0
				streak[i] = 0
				sc.clears += 1
			}
		}
	}
	sc.cost = sc.reads + sc.checks + sc.updates + 4 * sc.cold + 12 * sc.wrong + 8 * sc.clears
	return sc
}

jn_eval_molt_bank_seeds :: proc "contextless" (seeds: []u64, kind: int, policy: Molt_Policy, limit: int = 2, persist_ref: []u64 = nil) -> (tot: Molt_Score) {
	for si in 0..<len(seeds) {
		e := jn_molt_episode(seeds[si], kind, policy, limit)
		tot.cost    += e.cost
		tot.reads   += e.reads
		tot.checks  += e.checks
		tot.updates += e.updates
		tot.cold    += e.cold
		tot.wrong   += e.wrong
		tot.clears  += e.clears
		if persist_ref != nil && e.cost < persist_ref[si] do tot.beats_persist += 1
	}
	return tot
}

jn_run_molt_bank :: proc "contextless" (name: string, start_seed: u64) -> (br: Molt_Bank_Report) {
	br.name = name
	seeds: [32]u64
	for i in 0..<32 do seeds[i] = start_seed + u64(i)

	single_wins := 0
	for k in 0..<6 {
		pref: [32]u64
		ptot: Molt_Score
		for si in 0..<32 {
			e := jn_molt_episode(seeds[si], k, .Persistent, 2)
			pref[si] = e.cost
			ptot.cost += e.cost; ptot.reads += e.reads; ptot.checks += e.checks
			ptot.updates += e.updates; ptot.cold += e.cold; ptot.wrong += e.wrong; ptot.clears += e.clears
		}
		br.persistent[k] = ptot
		br.full[k]     = jn_eval_molt_bank_seeds(seeds[:], k, .Full, 2, pref[:])
		br.rotated[k]  = jn_eval_molt_bank_seeds(seeds[:], k, .Rotated, 2, pref[:])
		br.hybrid[k]   = jn_eval_molt_bank_seeds(seeds[:], k, .Hybrid, 2, pref[:])
		br.sel2[k]     = jn_eval_molt_bank_seeds(seeds[:], k, .Selective, 2, pref[:])
		br.cons2[k]    = jn_eval_molt_bank_seeds(seeds[:], k, .Conservative, 2, pref[:])
		br.nrd[k]      = jn_eval_molt_bank_seeds(seeds[:], k, .Never_Reset_Decay, 2, pref[:])
		br.adaptive[k] = jn_eval_molt_bank_seeds(seeds[:], k, .Adaptive, 2, pref[:])
		if k < 4 {
			ac := br.adaptive[k].cost
			if ac < br.persistent[k].cost && ac < br.full[k].cost && ac < br.hybrid[k].cost &&
				ac < br.rotated[k].cost && ac < br.nrd[k].cost && br.adaptive[k].beats_persist == 32 {
				single_wins += 1
			}
		}
	}
	br.adap_wins_4_single = (single_wins == 4)
	pc := br.persistent[4].cost
	ac := br.adaptive[4].cost
	br.adap_stat_ovhd_bps = ((i64(ac) - i64(pc)) * 10000) / i64(pc)
	return br
}

jn_run_j05_baseline :: proc "contextless" () -> (rep: J05_Report) {
	rep.banks[0] = jn_run_molt_bank("dev_50000", 50000)
	rep.banks[1] = jn_run_molt_bank("fresh_85000", 85000)
	rep.banks[2] = jn_run_molt_bank("replica_96000", 96000)
	return rep
}
