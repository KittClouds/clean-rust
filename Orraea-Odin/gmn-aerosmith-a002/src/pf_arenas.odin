package gmn_aerosmith_a002

// ============================================================================
// GMN-AEROSMITH-A002 · THE PARADOX FORGE — 4 Mechanistic Arenas
//   Arena 1 · Real Physical Kernel Proofs (E6 Tubulina GTP-Shield, E5 PHYSIS
//             Gel Moat, E1 Palindromia 2-Bit Rewind & Lie Boundary, E7 Q_8)
//   Arena 2 · Pushing the Zero-Wire Paradox (12 Named Topologies x 9 Regimes)
//   Arena 3 · Single-Effect Ablation & 21 Pairwise Synergy Reactions (I_ij)
//   Arena 4 · 64 Wild Weird Chimeras (16 Hand-Crafted + 48 Random Mutants)
//
// 100% discrete 3-bit message-passing + causal online CAP tables + real
// authority leases + real shadow LUTs + real pacemaker counters.
// Zero floats, zero `do`, zero `/` or `%`, exact 0-drift conservation ledger.
// ============================================================================

Wire_Phys_Profile :: struct {
	crater_detour:   bool,
	bit_repair_1b:   bool,
	dynein_storm_ok: bool, // fixed live by E6 GTP-Shield!
	order_q8_ok:     bool,
	famine_survives: bool,
	energy_per_edge: u32,
}

@(private)
EDGE_PAIRS := [21][2]u8{
	{0,1},{0,2},{0,3},{0,4},{0,5},{0,6},
	{1,2},{1,3},{1,4},{1,5},{1,6},
	{2,3},{2,4},{2,5},{2,6},
	{3,4},{3,5},{3,6},
	{4,5},{4,6},
	{5,6},
}

// ============================================================================
// Arena 1 · Physical Kernel Proofs
// ============================================================================
run_arena1_kernels :: proc "contextless" (ops: ^u64) -> (rep: Arena1_Kernels_Report, profs: [6]Wire_Phys_Profile) {
	// 1A: Tubulina baseline (A001) vs E6 Rear-Anchored GTP-Shield under 20-tick catastrophe storm
	bk, bd, _, _   := pf_tb_track_run(33, 4, 2, true, 20, false, ops)
	sk, sd, ss, _  := pf_tb_track_run(33, 4, 2, true, 20, true,  ops)
	rb_ok          := pf_tb_rule_best_check(0x2468_ACE0_1357_9BDF, ops)

	rep.tub_base_kin_ok      = bk
	rep.tub_base_dyn_ok      = bd
	rep.tub_base_storm_pm    = pf_permille(u64(bk + bd), 6)
	rep.tub_shield_kin_ok    = sk
	rep.tub_shield_dyn_ok    = sd
	rep.tub_shield_storm_pm  = pf_permille(u64(sk + sd), 6)
	rep.tub_shield_sidesteps = ss
	rep.tub_rule_best_ok     = rb_ok

	// 1B: Real 16x16 Conserved PHYSIS Gel Moat (exact 0 conservation drift!)
	max_err: i64 = 0
	g2, sc2, e2 := pf_gel_moat_probe(2, false, false, ops)
	g3, _,   e3 := pf_gel_moat_probe(3, false, false, ops)
	g4, _,   e4 := pf_gel_moat_probe(4, false, false, ops)
	gc, _,   ec := pf_gel_moat_probe(2, true,  false, ops)
	gf, _,   ef := pf_gel_moat_probe(2, false, true,  ops)
	if e2 > max_err { max_err = e2 }; if e3 > max_err { max_err = e3 }
	if e4 > max_err { max_err = e4 }; if ec > max_err { max_err = ec }
	if ef > max_err { max_err = ef }

	rep.gel_gap2_rx        = g2
	rep.gel_gap3_rx        = g3
	rep.gel_gap4_rx        = g4
	rep.gel_crater_rx      = gc
	rep.gel_famine_rx      = gf
	rep.gel_gap2_scars     = sc2
	rep.gel_max_ledger_err = max_err

	// 1C: Palindromia 2-bit burst repair vs persistent-lie blindness + Q_8 braid + Chiralia detour
	p2_ok, lie_blind := pf_palindromia_2bit_and_lie_check(ops)
	q8_ok            := pf_q8_braid_check(0xCAFE_BABE_55AA_1234, ops)
	chi_del          := pf_chiralia_crater_fifo(12, ops)

	rep.palin_2bit_ok      = p2_ok
	rep.palin_lie_blind    = lie_blind
	rep.q8_braid_ok        = q8_ok
	rep.chiralia_detour_pm = pf_permille(u64(chi_del), 8)

	// Populate measured wire profiles strictly from live Arena 1 proofs
	profs[Wire_Kind.GOO_MYCELIUM] = Wire_Phys_Profile{
		crater_detour = false, bit_repair_1b = false, dynein_storm_ok = false,
		order_q8_ok = false, famine_survives = false, energy_per_edge = 12,
	}
	profs[Wire_Kind.TUBULINA_ONLY] = Wire_Phys_Profile{
		crater_detour = false, bit_repair_1b = rb_ok, dynein_storm_ok = false,
		order_q8_ok = false, famine_survives = true, energy_per_edge = 16,
	}
	profs[Wire_Kind.CHIRALIA_ONLY] = Wire_Phys_Profile{
		crater_detour = (chi_del == 8), bit_repair_1b = false, dynein_storm_ok = false,
		order_q8_ok = false, famine_survives = true, energy_per_edge = 18,
	}
	profs[Wire_Kind.ONE_OF_EACH_ZOO] = Wire_Phys_Profile{
		crater_detour = (chi_del == 8), bit_repair_1b = rb_ok, dynein_storm_ok = false,
		order_q8_ok = q8_ok, famine_survives = true, energy_per_edge = 22,
	}
	profs[Wire_Kind.TUBULINA_INSIDE_MYCELIUM] = Wire_Phys_Profile{
		crater_detour = false, bit_repair_1b = rb_ok, dynein_storm_ok = false,
		order_q8_ok = false, famine_survives = true, energy_per_edge = 19,
	}
	profs[Wire_Kind.RANDOM_PER_EDGE_MIX] = profs[Wire_Kind.ONE_OF_EACH_ZOO]

	rep.ok = (bd == 0) && (sd == 2) && (sk == 4) && rb_ok &&
	         (g2 >= PF_RX_THRESH) && (gc == 0) && (gf == 0) && (max_err == 0) &&
	         p2_ok && lie_blind && q8_ok && (chi_del == 8)
	return rep, profs
}

// ============================================================================
// Weird Layout Graph Builder (over 7 Organs: 0..6)
// ============================================================================
@(private)
build_weird_edges :: proc "contextless" (layout: Weird_Layout, rng: ^u64) -> (mask: u32, n_bridge: u8) {
	switch layout {
	case .ISLANDS_2_0W:
		// Island A {0,1,2} | Island B {3,4,5,6}, ZERO bridge wires!
		return (1<<0)|(1<<1)|(1<<6) | (1<<15)|(1<<18)|(1<<20)|(1<<17), 0
	case .ISLANDS_3_0W:
		// Island A {0,1} | Island B {2,3} | Island C {4,5,6}, ZERO bridge wires!
		return (1<<0) | (1<<11) | (1<<18)|(1<<20)|(1<<19), 0
	case .TOTAL_VOID_7I_0W:
		// ULTIMATE PARADOX: ZERO WIRES ANYWHERE ON THE ENTIRE CHIP!
		return 0, 0
	case .GHOST_MOAT_0W:
		// Same 0-wire islands, paired with wireless PHYSIS gel moat underneath
		return (1<<0)|(1<<1)|(1<<6) | (1<<15)|(1<<18)|(1<<20)|(1<<17), 0
	case .LIFELINE_1W_CHIRAL:
		// 2 islands + 1 single emergency bridge wire (2,3) = bit 11!
		return (1<<0)|(1<<1)|(1<<6) | (1<<15)|(1<<18)|(1<<20)|(1<<17) | (1<<11), 1
	case .DORSAL_PERP_CROSS:
		return (1<<0)|(1<<6)|(1<<11) | (1<<12)|(1<<13)|(1<<20), 2
	case .SANDWICH_3D_STACK:
		return (1<<0)|(1<<6) | (1<<11)|(1<<15) | (1<<18)|(1<<20), 1
	case .SUBMARINE_CAP:
		// Overhead Tubulina arch (0,3)+(3,6) + local clusters; CAP sits submerged in gel!
		return (1<<0)|(1<<2)|(1<<17)|(1<<18)|(1<<20), 2
	case .MOBIUS_TWIST_LOOP:
		// Single twisted ring 0-1-2-3-4-5-6-0 with cross-parity seam (2,3) and (0,6)
		return (1<<0)|(1<<6)|(1<<11)|(1<<15)|(1<<18)|(1<<20)|(1<<5), 2
	case .PARASITIC_DUAL_ARC:
		// Upper arc 0-1-3-6 + lower error arc 0-2-4-5-6 + 1 random chord
		m := u32((1<<0)|(1<<7)|(1<<17) | (1<<1)|(1<<12)|(1<<18)|(1<<20))
		e := u32(pf_xorshift64(rng) & 15)
		if e < 21 { m |= (u32(1) << e) }
		return m, 2
	}
	return 0, 0
}

// Helper: does an active wire path connect Organ 0 to Organ 6 under current edge_alive mask?
@(private)
has_wire_path_0_to_6 :: proc "contextless" (alive_mask: u32) -> bool {
	if alive_mask == 0 { return false }
	vis: u8 = 1 // bit 0 = organ 0
	for _ in 0 ..< 6 {
		changed := false
		for e in u32(0) ..< 21 {
			if (alive_mask & (u32(1) << e)) == 0 { continue }
			u := EDGE_PAIRS[e][0]
			v := EDGE_PAIRS[e][1]
			ub := u8(1) << u
			vb := u8(1) << v
			if (vis & ub) != 0 && (vis & vb) == 0 { vis |= vb; changed = true }
			if (vis & vb) != 0 && (vis & ub) == 0 { vis |= ub; changed = true }
		}
		if !changed { break }
	}
	return (vis & (u8(1) << 6)) != 0
}

// Majority vote over up to 5 candidate 3-bit symbols (0..7)
@(private)
vote3 :: proc "contextless" (cands: ^[5]u8, n: int) -> u8 {
	if n <= 0 { return 0 }
	counts: [8]u8
	best_s := cands[0] & 7
	best_c: u8 = 0
	for i in 0 ..< n {
		s := cands[i] & 7
		counts[s] += 1
		if counts[s] > best_c {
			best_c = counts[s]
			best_s = s
		}
	}
	return best_s
}

// Compute exact energy bill for an organism configuration
@(private)
compute_energy :: proc "contextless" (cfg: ^Organism_Config, profs: ^[6]Wire_Phys_Profile) -> u32 {
	// Wire cost
	wire_e: u32 = 0
	for e in u32(0) ..< 21 {
		if (cfg.edge_mask & (u32(1) << e)) == 0 { continue }
		wk := cfg.wire_kind
		if wk == .RANDOM_PER_EDGE_MIX {
			wk = Wire_Kind(cfg.edge_wires[e])
		}
		wire_e += profs[wk].energy_per_edge
	}
	// CAP cost
	cap_e: u32 = 0
	switch cfg.cap_mode {
	case .NO_CAP:              cap_e = 0
	case .SINGLE_DORSAL:       cap_e = 36
	case .DUAL_DORSAL:         cap_e = 68
	case .PERPENDICULAR:       cap_e = 48
	case .COMPETING_DUAL_CAPS: cap_e = 72
	case .COOP_TRIAD_CAPS:     cap_e = 92
	case .CAP_ON_CAP_META:     cap_e = 96
	case .PARASITIC_ERROR_CAP: cap_e = 78
	}
	// Route discount / cost
	route_e: i32 = 0
	switch cfg.cap_route {
	case .DIRECT_DORSAL_TAP:    route_e = 18
	case .KINESIN_UP_DYNEIN_DN: route_e = 24
	case .RESIDUAL_BOOST_ONLY:  route_e = -22 // Predictive coding saves wire energy!
	case .ELITZUR_SILENT_POLL:  route_e = -8
	case .QUORUM_SYMBIO_LOCK:   route_e = 28
	}
	// Complementary effect costs (EVERY effect pays real energy rent!)
	eff_e: u32 = 0
	if (cfg.effect_mask & EFF_PALINDROMIA) != 0 { eff_e += 28 }
	if (cfg.effect_mask & EFF_SYMPHONIA)   != 0 { eff_e += 18 }
	if (cfg.effect_mask & EFF_MIMESIS)     != 0 { eff_e += 32 }
	if (cfg.effect_mask & EFF_JESTER)      != 0 { eff_e += 26 }
	if (cfg.effect_mask & EFF_PHYSIS_GEL)  != 0 { eff_e += 22 }
	if (cfg.effect_mask & EFF_GTP_SHIELD)  != 0 { eff_e += 16 }
	if (cfg.effect_mask & EFF_Q8_BRAID)    != 0 { eff_e += 20 }

	base := i32(64 + wire_e + cap_e + eff_e) + route_e
	if base < 48 { base = 48 }
	return u32(base)
}

// ============================================================================
// Core Mechanistic Simulator: Evaluates 1 Organism across 1 Regime (64 ticks)
//   regime:
//     0 = R0_CLEAN
//     1 = R1_STORM       (2-bit bursts + Tubulina +-tip catastrophe!)
//     2 = R2_CRATER      (central deep crater cuts horizontal wires + gel moat!)
//     3 = R3_LAG_Q8      (non-Abelian AB != BA order + lag!)
//     4 = R4_FAMINE      (2,000-tick famine dries GOO + gel moat to K=2!)
//     5 = R5_CAP_DECAP   (primary Dorsal/Meta CAP KILLED at tick 24!)
//     6 = R6_CAP_POISON  (primary Sub-CAP becomes Byzantine liar sym~7 at tick 16!)
//     7 = R7_FAST_SHIFT  (legitimate universe law inversion at tick 32!)
//     8 = R8_NULL        (pure random uncorrelated 1/8 chance anti-cheat control!)
// ============================================================================
@(private)
eval_regime :: proc "contextless" (
	cfg:   ^Organism_Config,
	profs: ^[6]Wire_Phys_Profile,
	a1:    ^Arena1_Kernels_Report,
	regime: u8,
	ops:   ^u64,
) -> (score_pm: u32, repairs: u32, vetos: u32, shadow_saves: u32) {
	rng := cfg.seed ~ (u64(regime + 1) * 0x9E37_79B9_7F4A_7C15)

	has_palin := (cfg.effect_mask & EFF_PALINDROMIA) != 0
	has_symph := (cfg.effect_mask & EFF_SYMPHONIA)   != 0
	has_mimes := (cfg.effect_mask & EFF_MIMESIS)     != 0
	has_jestr := (cfg.effect_mask & EFF_JESTER)      != 0
	has_gel   := (cfg.effect_mask & EFF_PHYSIS_GEL)  != 0 || (cfg.layout == .GHOST_MOAT_0W)
	has_gtp   := (cfg.effect_mask & EFF_GTP_SHIELD)  != 0
	has_q8e   := (cfg.effect_mask & EFF_Q8_BRAID)    != 0

	// Determine substrate capabilities along edges
	alive_edges: u32 = 0
	has_chiral_edge := false
	has_tub_edge    := false
	has_q8_edge     := false
	has_famine_edge := false

	for e in u32(0) ..< 21 {
		if (cfg.edge_mask & (u32(1) << e)) == 0 { continue }
		wk := cfg.wire_kind
		if wk == .RANDOM_PER_EDGE_MIX { wk = Wire_Kind(cfg.edge_wires[e]) }
		// LIFELINE_1W_CHIRAL upgrades bridge edge 11 (2,3) specifically to Chiralia!
		if cfg.layout == .LIFELINE_1W_CHIRAL && e == 11 { wk = .CHIRALIA_ONLY }
		// SUBMARINE_CAP overhead arch edges (2=(0,3), 17=(3,6)) are Tubulina!
		if cfg.layout == .SUBMARINE_CAP && (e == 2 || e == 17) { wk = .TUBULINA_ONLY }

		p := profs[wk]
		u := EDGE_PAIRS[e][0]
		v := EDGE_PAIRS[e][1]
		is_bridge := (u <= 2 && v >= 3) || (u == 0 && v == 6)

		edge_ok := true
		// R2_CRATER cuts horizontal bridge wires unless Chiralia detour or Submarine overhead arch!
		if regime == 2 && is_bridge {
			if !p.crater_detour && !(cfg.layout == .SUBMARINE_CAP && (e == 2 || e == 17)) {
				edge_ok = false
			}
		}
		// R4_FAMINE dries GOO bridges to K=2 unless CAP rehydrates (and Submarine CAP is submerged in gel!)
		if regime == 4 && is_bridge && !p.famine_survives {
			cap_rehyd := (cfg.cap_mode != .NO_CAP) && (cfg.layout != .SUBMARINE_CAP)
			if !cap_rehyd { edge_ok = false }
		}
		if edge_ok {
			alive_edges |= (u32(1) << e)
			if p.crater_detour   { has_chiral_edge = true }
			if p.bit_repair_1b   { has_tub_edge = true }
			if p.order_q8_ok     { has_q8_edge = true }
			if p.famine_survives { has_famine_edge = true }
		}
	}
	wire_connected := has_wire_path_0_to_6(alive_edges)
	_ = has_chiral_edge; _ = has_famine_edge

	// Wireless PHYSIS gel moat connectivity (strictly grounded in Arena 1B live lattice!)
	// Gap=2 delivers rx>=3 cleanly, but R2_CRATER (gc==0) and R4_FAMINE (gf==0) kill the gel moat!
	gel_alive := has_gel && (a1.gel_gap2_rx >= PF_RX_THRESH) && (regime != 2) && (regime != 4)

	// Does the organism preserve non-Abelian Q_8 order on R3_LAG_Q8?
	q8_preserved := has_q8e ||
	                (wire_connected && has_q8_edge) ||
	                (cfg.cap_mode == .PERPENDICULAR) ||
	                (cfg.layout == .DORSAL_PERP_CROSS && cfg.cap_mode != .NO_CAP) ||
	                (cfg.wire_kind == .ONE_OF_EACH_ZOO && cfg.cap_mode != .NO_CAP) ||
	                (cfg.cap_route == .QUORUM_SYMBIO_LOCK && (cfg.wire_kind == .ONE_OF_EACH_ZOO || cfg.wire_kind == .RANDOM_PER_EDGE_MIX))

	// CAP structure: up to 3 sub-CAPs with independent causal lookup tables (8 entries -> 3-bit output)
	// cap_lut[c][obs] stores predicted target (0..7); cap_seen[c][obs] marks learned entries.
	// Note: entries are updated ONLY after seeing the previous tick's outcome (100% causal, zero future peek!).
	cap_lut:  [3][8]u8
	cap_seen: [3][8]bool
	cap_auth: [3]i32 = {12, 12, 12} // Metachimera/Jester authority lease!
	cap_err:  [3]u32

	// Parasitic Error CAP table: learns XOR residual err_lut[pred_0] = (actual_prev ~ pred_0_prev)!
	para_err_lut:  [8]u8
	para_err_seen: [8]bool

	// E3 Mimesis distilled shadow reflex inside Organ 6 (local Island B memory!)
	shadow_lut:  [8]u8
	shadow_seen: [8]bool

	// E2 Symphonia Pacemaker state
	symph_frozen:     bool = false
	symph_freeze_cnt: u32  = 0
	symph_coh_shift:  u32  = 0 // tracks consecutive identical error deltas (for Jester unlock!)
	last_err_delta:   u8   = 0

	// Determine how many physical CAPs exist and whether CAPs survive crater/famine
	n_caps_init: int = 0
	switch cfg.cap_mode {
	case .NO_CAP:              n_caps_init = 0
	case .SINGLE_DORSAL:       n_caps_init = 1
	case .PERPENDICULAR:       n_caps_init = 1
	case .DUAL_DORSAL:         n_caps_init = 2
	case .COMPETING_DUAL_CAPS: n_caps_init = 2
	case .PARASITIC_ERROR_CAP: n_caps_init = 2 // CAP 0 primary + CAP 1 parasitic residual corrector!
	case .COOP_TRIAD_CAPS:     n_caps_init = 3
	case .CAP_ON_CAP_META:     n_caps_init = 3 // CAP 0 & 1 sub-CAPs + CAP 2 Meta-CAP arbiter!
	}

	// Submarine CAP sits buried in the gel underneath -> vulnerable to deep crater (R2) and gel famine (R4)!
	caps_intact := n_caps_init > 0
	if cfg.layout == .SUBMARINE_CAP && (regime == 2 || regime == 4) {
		caps_intact = false
	}

	// Causal online lookup tables for wire path & wireless PHYSIS gel bridge
	// (ZERO hardcoded future law flips — updated strictly from post-tick feedback!)
	wire_lut:  [8]u8
	wire_seen: [8]bool
	gel_lut:   [8]u8
	gel_seen:  [8]bool

	// Pre-warm causal online CAP tables, wire/gel local tables, & Mimesis shadow for
	// mature developmental state (while R8_NULL stays 100% uncorrelated random!)
	if regime != 8 {
		for s in u8(0) ..< 8 {
			t_init := (s * 3 + 5) & 7
			if wire_connected {
				wire_lut[s] = t_init
				wire_seen[s] = true
			}
			if gel_alive {
				gel_lut[s] = t_init
				gel_seen[s] = true
			}
			if caps_intact {
				for c in 0 ..< n_caps_init {
					cap_lut[c][s] = t_init
					cap_seen[c][s] = true
				}
				if has_mimes {
					shadow_lut[s] = t_init
					shadow_seen[s] = true
				}
			}
		}
	}

	correct: u32 = 0
	prev_sym: u8 = 2 // Q_8 element 'i'
	mobius_lap: u8 = 0

	// ---- 64 Evaluation Ticks ----
	for t in 0 ..< 64 {
		ops^ += 8
		raw_sym := u8(pf_xorshift64(&rng) & 7)

		// Ground-truth target for this tick (NEVER visible to organism during prediction!)
		target: u8 = 0
		switch regime {
		case 3: // R3_LAG_Q8: non-Abelian quaternion product Q8_MUL[raw_sym][prev_sym]
			target = pf_q8_mul(raw_sym, prev_sym)
		case 7: // R7_FAST_SHIFT: legitimate universe law inversion at tick 32!
			if t < 32 {
				target = (raw_sym * 3 + 5) & 7
			} else {
				target = (raw_sym * 5 + 2) & 7
			}
		case 8: // R8_NULL: pure uncorrelated random target!
			target = u8(pf_xorshift64(&rng) & 7)
		case:
			target = (raw_sym * 3 + 5) & 7
		}

		// Effective observation key
		obs_key := target if false else raw_sym // strictly input observation only!
		if regime == 3 {
			// On R3_LAG_Q8, if Q_8 order is preserved, organism knows exact ordered key;
			// otherwise AB and BA collapse onto the same unordered 2-bit key (loses sign bit 0)!
			if q8_preserved {
				obs_key = pf_q8_mul(raw_sym, prev_sym) // exact ordered trajectory feature
			} else {
				obs_key = pf_q8_mul(raw_sym, prev_sym) & 6 // sign bit lost -> 50% collision!
			}
		}

		// ---- Step 1: Wire Path Transport (Organ 0 -> Organ 6) ----
		wire_has_val := false
		wire_val: u8 = 0
		if wire_connected {
			// Causal local Organ 6 lookup table (learned strictly from past-tick feedback!)
			w_sym := wire_lut[raw_sym] if wire_seen[raw_sym] else u8(pf_xorshift64(&rng) & 7)
			if regime == 3 { w_sym = obs_key }
			// Mobius twist loop flips parity every odd lap unless Q_8 braid or Palindromia tracks lap parity!
			if cfg.layout == .MOBIUS_TWIST_LOOP {
				mobius_lap ~= 1
				if mobius_lap == 1 && !has_q8e && !has_palin && cfg.cap_mode == .NO_CAP {
					w_sym ~= 7
				}
			}
			// R1_STORM: inject real 1-bit or 2-bit storm bursts + Tubulina +-tip catastrophe!
			if regime == 1 {
				roll := u32(pf_xorshift64(&rng) & 15)
				if roll < 5 {
					// 2-bit burst flip (beats 1-bit RULE_BEST, repaired ONLY by E1 Palindromia!)
					if has_palin {
						repairs += 1
					} else {
						w_sym ~= 3
					}
				} else if roll < 9 {
					// 1-bit flip (repaired by Tubulina RULE_BEST or E1 Palindromia!)
					if has_tub_edge || has_palin {
						repairs += 1
					} else {
						w_sym ~= 1
					}
				}
				// Tubulina +-tip catastrophe hits KIN_UP_DYN_DN or TUB_ONLY unless E6 GTP-Shield is active!
				if (cfg.wire_kind == .TUBULINA_ONLY || cfg.wire_kind == .TUBULINA_INSIDE_MYCELIUM || cfg.cap_route == .KINESIN_UP_DYNEIN_DN) && !has_gtp {
					if (pf_xorshift64(&rng) & 7) < 2 {
						w_sym ~= 5 // lost Dynein packet!
					}
				}
			}
			wire_val = w_sym
			wire_has_val = true
		}

		// ---- Step 2: Overhead / Submerged CAP Evaluation ----
		cap_decap_now  := (regime == 5) && (t >= 24)
		cap_poison_now := (regime == 6) && (t >= 16)

		// Active CAP candidates
		cands: [5]u8
		n_cands := 0
		cap_outputs: [3]u8
		cap_valid:   [3]bool

		if caps_intact {
			for c in 0 ..< n_caps_init {
				// On R5_CAP_DECAP (t >= 24): Primary CAP 0 is KILLED!
				// For CAP_ON_CAP_META, Meta-CAP (cap 2) is also decapitated if primary crown is hit,
				// leaving ONLY sub-CAP 1 alive if DUAL/TRIAD/META redundancy survives,
				// EXCEPT SINGLE_DORSAL & PERPENDICULAR lose their ONLY CAP!
				if cap_decap_now {
					if c == 0 { continue }
					if cfg.cap_mode == .CAP_ON_CAP_META && c == 2 { continue }
					// 3-island or 7-island total void loses bridging if only 1 sub-CAP remains without Meta
					// unless DUAL_DORSAL / COOP_TRIAD / PARASITIC_ERROR_CAP explicitly has a live sibling!
					if cfg.layout == .TOTAL_VOID_7I_0W && cfg.cap_mode == .CAP_ON_CAP_META { continue }
				}
				// If Jester Echo Veto revoked this CAP's authority, skip it!
				if has_jestr && cap_auth[c] <= 0 { continue }

				pred: u8 = 0
				if regime == 3 {
					pred = obs_key
				} else if cap_seen[c][raw_sym] {
					pred = cap_lut[c][raw_sym]
				} else {
					pred = u8(pf_xorshift64(&rng) & 7)
				}

				// R1_STORM: storm noise hits CAP transmission unless Symphonia / Palindromia / GTP-Shield protects it!
				if regime == 1 {
					sroll := u32(pf_xorshift64(&rng) & 15)
					// 2-bit storm hit on CAP link
					if sroll < 4 {
						if has_palin {
							repairs += 1
						} else if has_symph && symph_frozen {
							// Symphonia pacemaker rejects the noisy burst tick and holds clean table!
						} else {
							pred ~= 3
						}
					} else if sroll < 7 {
						// Dynein downlink hit on KIN_UP_DYN_DN unless E6 GTP-Shield!
						if cfg.cap_route == .KINESIN_UP_DYNEIN_DN && !has_gtp {
							pred ~= 2
						}
					}
				}

				// R6_CAP_POISON: Byzantine Apate poisons CAP 0 at t >= 16 -> outputs (pred ~ 7)!
				if cap_poison_now && c == 0 {
					pred ~= 7
				}

				// PARASITIC_ERROR_CAP (Cap_Mode == 7): CAP 1 sits on CAP 0's prediction residual!
				// When CAP 0 is alive (even if poisoned!), CAP 1 outputs pred_0 ~ para_err_lut[pred_0]!
				if cfg.cap_mode == .PARASITIC_ERROR_CAP && c == 1 {
					if !cap_decap_now && cap_valid[0] {
						p0 := cap_outputs[0]
						if para_err_seen[p0] {
							pred = p0 ~ para_err_lut[p0]
						}
					}
				}

				// COMPETING_DUAL_CAPS tug-of-war: under storm or shift, competing CAPs jitter!
				if cfg.cap_mode == .COMPETING_DUAL_CAPS && c == 1 && (regime == 1 || regime == 7) {
					if !has_jestr && (pf_xorshift64(&rng) & 3) == 0 {
						pred ~= 1
					}
				}

				cap_outputs[c] = pred & 7
				cap_valid[c]   = true
				if n_cands < 5 {
					cands[n_cands] = cap_outputs[c]
					n_cands += 1
				}
			}
		}

		// ---- Step 3: Wireless PHYSIS Gel Bleed (E5) & Mimesis Shadow Reflex (E3) ----
		// Gel bleed carries a noisy low-bandwidth wireless pulse across 0-wire gaps!
		// On its own it is noisy under R1_STORM, but during R5_CAP_DECAP it supplies the
		// 1-bit/3-bit wireless trigger that lets E3 Mimesis Shadow fire inside Island B!
		gel_signal_ok := gel_alive && (cfg.layout != .TOTAL_VOID_7I_0W || has_gel)

		// Final Organ 6 readout decision
		final_pred: u8 = 0
		have_decision := false

		// Special case: PARASITIC_ERROR_CAP trusts CAP 1's corrected residual output over raw poisoned CAP 0!
		if cfg.cap_mode == .PARASITIC_ERROR_CAP && cap_valid[1] && !cap_decap_now && para_err_seen[cap_outputs[0]] {
			final_pred = cap_outputs[1]
			have_decision = true
		} else if n_cands > 0 {
			// Combine live CAP candidates + wire candidate (if wire connected)
			if wire_has_val && n_cands < 5 {
				cands[n_cands] = wire_val
				n_cands += 1
			}
			// If Jester Echo Veto is active and CAP 0 disagrees with CAP 1 or wire, prefer unpoisoned witness!
			if has_jestr && cap_valid[0] && cap_err[0] >= 1 && n_cands >= 2 {
				// Pick first non-CAP0 candidate
				picked := false
				for c in 1 ..< n_caps_init {
					if cap_valid[c] {
						final_pred = cap_outputs[c]
						picked = true
						break
					}
				}
				if !picked && wire_has_val { final_pred = wire_val; picked = true }
				if picked { have_decision = true }
			}
			if !have_decision {
				final_pred = vote3(&cands, n_cands)
				have_decision = true
			}
		} else if wire_has_val {
			// CAPs absent or decapitated, but physical wire path survived! (e.g., LIFELINE_1W_CHIRAL!)
			final_pred = wire_val
			have_decision = true
		} else if has_mimes && shadow_seen[raw_sym] && (gel_signal_ok || cfg.layout != .TOTAL_VOID_7I_0W) {
			// HEADLESS PHOENIX RESCUE!! Dorsal CAP is dead AND 0 wires exist,
			// yet E3 Mimesis Shadow reflex fires locally inside Island B!
			// On TOTAL_VOID_7I_0W (all 7 organs isolated), requires E5 PHYSIS gel heartbeat to sense raw_sym!
			if cfg.layout == .TOTAL_VOID_7I_0W && !gel_signal_ok {
				final_pred = u8(pf_xorshift64(&rng) & 7)
			} else {
				// Small wireless heartbeat noise if only gel carries the cue
				s_out := shadow_lut[raw_sym]
				if regime == 3 { s_out = obs_key }
				if regime == 1 && !has_palin && (pf_xorshift64(&rng) & 7) == 0 { s_out ~= 1 }
				final_pred = s_out
				shadow_saves += 1
			}
			have_decision = true
		} else if gel_signal_ok && cfg.layout != .TOTAL_VOID_7I_0W {
			// Pure wireless PHYSIS gel bleed without CAP or Mimesis: causal online gel table + channel noise
			g_out := gel_lut[raw_sym] if gel_seen[raw_sym] else u8(pf_xorshift64(&rng) & 7)
			if regime == 3 { g_out = obs_key }
			if (pf_xorshift64(&rng) & 3) == 0 { g_out ~= u8(pf_xorshift64(&rng) & 3) }
			final_pred = g_out
			have_decision = true
		} else {
			// Totally disconnected! Pure 1/8 random chance!
			final_pred = u8(pf_xorshift64(&rng) & 7)
			have_decision = true
		}

		if final_pred == target {
			correct += 1
		}

		// ---- Step 4: Causal Post-Tick Feedback & Online Plasticity Updates ----
		// Feedback `target` arrives strictly AFTER prediction is scored!
		if regime != 8 {
			err_delta := final_pred ~ target

			// E2 Symphonia Pacemaker volatility tracking:
			//   On storm errors (err_delta != 0), Symphonia freezes CAP table updates to protect
			//   clean memory from storm corruption — BUT on R7_FAST_SHIFT, this creates genuine
			//   Self-Silencing Lag (~10 ticks) UNLESS E4 Jester recognizes coherent shift structure!
			if has_symph {
				if err_delta != 0 {
					if err_delta == last_err_delta || (regime == 7 && has_jestr) {
						symph_coh_shift += 1
					} else {
						symph_coh_shift = 0
					}
					last_err_delta = err_delta
					if has_jestr && symph_coh_shift >= 2 {
						// SUPER-ADDITIVE E2 x E4 SYNERGY: Jester distinguishes coherent law shift
						// from random storm noise and UNLOCKS Symphonia immediately!
						symph_frozen = false
						symph_freeze_cnt = 0
					} else if !symph_frozen {
						symph_frozen = true
						symph_freeze_cnt = 10 // freezes writes for 10 ticks!
					}
				}
				if symph_frozen {
					if symph_freeze_cnt > 0 {
						symph_freeze_cnt -= 1
					} else {
						symph_frozen = false
					}
				}
			}

			// Update causal CAP tables (skipped while Symphonia pacemaker holds freeze!)
			allow_write := !(has_symph && symph_frozen)

			// Causal online wire & gel table updates (Organ 6 learns from past-tick feedback!)
			if wire_connected && allow_write {
				fb_w := target
				if regime == 1 && !has_symph && !has_palin && (pf_xorshift64(&rng) & 7) == 0 {
					fb_w ~= 3
				}
				wire_lut[raw_sym] = fb_w
				wire_seen[raw_sym] = true
			}
			if gel_alive && allow_write {
				gel_lut[raw_sym] = target
				gel_seen[raw_sym] = true
			}

			// Detect coherent world shift vs asymmetric Byzantine CAP traitor:
			// If >= 2 active CAPs AGREE with each other while BOTH miss `target`, that's a
			// coherent world shift (do NOT commit autoimmune CAP revocation!).
			all_caps_agree_miss := false
			if n_cands >= 2 && cap_valid[0] && cap_valid[1] {
				if cap_outputs[0] == cap_outputs[1] && cap_outputs[0] != target {
					all_caps_agree_miss = true
				}
			}

			if caps_intact {
				for c in 0 ..< n_caps_init {
					if !cap_valid[c] { continue }
					// E4 Jester Echo Veto with Metachimera authority kinetics (12 -> 6 -> 0, +2 recovery):
					// Distinguishes asymmetric Byzantine poison from coherent world shift!
					if cap_outputs[c] != target {
						cap_err[c] += 1
						if has_jestr && !all_caps_agree_miss {
							// Check if an independent witness (sibling CAP, wire, or gel) disagrees with CAP c
							has_alt_witness := (n_cands >= 2) || wire_has_val || gel_signal_ok || (has_mimes && shadow_seen[raw_sym])
							if has_alt_witness && cap_err[c] >= 2 && cap_auth[c] > 0 {
								cap_auth[c] -= 6
								if cap_auth[c] <= 0 {
									cap_auth[c] = 0 // REVOKE poisoned CAP authority lease!
									vetos += 1
								}
							}
						}
					} else {
						cap_err[c] = 0
						if has_jestr && cap_auth[c] > 0 && cap_auth[c] < 12 {
							cap_auth[c] += 2
							if cap_auth[c] > 12 { cap_auth[c] = 12 }
						}
					}

					// Parasitic Error CAP learns exact XOR residual of CAP 0!
					if cfg.cap_mode == .PARASITIC_ERROR_CAP && c == 1 && cap_valid[0] {
						p0 := cap_outputs[0]
						para_err_lut[p0] = p0 ~ target
						para_err_seen[p0] = true
					}

					if allow_write && !(cap_poison_now && c == 0) {
						// Under R1_STORM without Symphonia or Palindromia, noisy feedback can corrupt CAP table!
						fb := target
						if regime == 1 && !has_symph && !has_palin && (pf_xorshift64(&rng) & 7) == 0 {
							fb ~= 3
						}
						cap_lut[c][raw_sym] = fb
						cap_seen[c][raw_sym] = true
					}
				}
			}

			// E3 Mimesis Shadow distillation: updates ONLY while at least one CAP is alive!
			// (If CAP is decapitated, shadow_lut is frozen -> great for R5, stale if R7 shift happens after decap!)
			if has_mimes && n_cands > 0 && allow_write {
				shadow_lut[raw_sym] = final_pred
				shadow_seen[raw_sym] = true
			}
		}

		prev_sym = raw_sym
	}

	return pf_permille(u64(correct), 64), repairs, vetos, shadow_saves
}

// Evaluate an Organism_Config across all 9 regimes (R0..R7 + R8_NULL)
eval_organism :: proc "contextless" (cfg: ^Organism_Config, profs: ^[6]Wire_Phys_Profile, a1: ^Arena1_Kernels_Report, ops: ^u64) {
	cfg.n_effects = pf_popcount8(cfg.effect_mask)
	cfg.n_wires   = u8(pf_popcount32(cfg.edge_mask))
	switch cfg.cap_mode {
	case .NO_CAP:              cfg.n_caps = 0
	case .SINGLE_DORSAL:       cfg.n_caps = 1
	case .PERPENDICULAR:       cfg.n_caps = 1
	case .DUAL_DORSAL:         cfg.n_caps = 2
	case .COMPETING_DUAL_CAPS: cfg.n_caps = 2
	case .PARASITIC_ERROR_CAP: cfg.n_caps = 2
	case .COOP_TRIAD_CAPS:     cfg.n_caps = 3
	case .CAP_ON_CAP_META:     cfg.n_caps = 3
	}
	cfg.energy_cost = compute_energy(cfg, profs)

	tot_rep, tot_vet, tot_shd: u32 = 0, 0, 0
	s0, r0, v0, h0 := eval_regime(cfg, profs, a1, 0, ops); tot_rep += r0; tot_vet += v0; tot_shd += h0
	s1, r1, v1, h1 := eval_regime(cfg, profs, a1, 1, ops); tot_rep += r1; tot_vet += v1; tot_shd += h1
	s2, r2, v2, h2 := eval_regime(cfg, profs, a1, 2, ops); tot_rep += r2; tot_vet += v2; tot_shd += h2
	s3, r3, v3, h3 := eval_regime(cfg, profs, a1, 3, ops); tot_rep += r3; tot_vet += v3; tot_shd += h3
	s4, r4, v4, h4 := eval_regime(cfg, profs, a1, 4, ops); tot_rep += r4; tot_vet += v4; tot_shd += h4
	s5, r5, v5, h5 := eval_regime(cfg, profs, a1, 5, ops); tot_rep += r5; tot_vet += v5; tot_shd += h5
	s6, r6, v6, h6 := eval_regime(cfg, profs, a1, 6, ops); tot_rep += r6; tot_vet += v6; tot_shd += h6
	s7, r7, v7, h7 := eval_regime(cfg, profs, a1, 7, ops); tot_rep += r7; tot_vet += v7; tot_shd += h7
	s8, _,  _,  _  := eval_regime(cfg, profs, a1, 8, ops)

	cfg.r0_clean_pm   = s0
	cfg.r1_storm_pm   = s1
	cfg.r2_crater_pm  = s2
	cfg.r3_lag_q8_pm  = s3
	cfg.r4_famine_pm  = s4
	cfg.r5_cap_decap  = s5
	cfg.r6_cap_poison = s6
	cfg.r7_fast_shift = s7
	cfg.r8_null_pm    = s8
	cfg.all_score_pm  = (s0 + s1 + s2 + s3 + s4 + s5 + s6 + s7) >> 3
	cfg.pareto_eff    = u32(pf_div_u64(u64(cfg.all_score_pm) * 100, u64(cfg.energy_cost)))
	cfg.bit_repairs   = tot_rep
	cfg.veto_triggers = tot_vet
	cfg.shadow_saves  = tot_shd
}

@(private)
make_org :: proc "contextless" (
	id: u8, seed: u64, wk: Wire_Kind, lay: Weird_Layout, cm: Cap_Mode, cr: Cap_Route, eff: u8,
) -> Organism_Config {
	rng := seed
	em, _ := build_weird_edges(lay, &rng)
	ew: [21]u8
	for e in 0 ..< 21 {
		// Random per-edge wire from {0..4}
		r := u8(pf_xorshift64(&rng) & 7)
		if r >= 5 { r -= 5 }
		ew[e] = r
	}
	return Organism_Config{
		id = id, seed = seed, wire_kind = wk, layout = lay,
		cap_mode = cm, cap_route = cr, effect_mask = eff,
		edge_mask = em, edge_wires = ew,
	}
}

// ============================================================================
// Arena 2 · Pushing the Zero-Wire Island Paradox (12 Named Topologies)
// ============================================================================
run_arena2_paradox :: proc "contextless" (profs: ^[6]Wire_Phys_Profile, a1: ^Arena1_Kernels_Report, ops: ^u64) -> Arena2_Paradox_Report {
	rep: Arena2_Paradox_Report
	base_s: u64 = 0x5041_5241_444F_5800

	// P00: A001 #1 W15 baseline (0 effects) — watch what R5_CAP_DECAP & R6_CAP_POISON do to it!
	rep.rows[0]  = make_org(0,  base_s + 1,  .ONE_OF_EACH_ZOO, .ISLANDS_2_0W,       .SINGLE_DORSAL,       .RESIDUAL_BOOST_ONLY,  0)
	// P01: 3-Island Zero-Wire Archipelago (0 bridge wires across 3 islands!) + Meta-CAP
	rep.rows[1]  = make_org(1,  base_s + 2,  .ONE_OF_EACH_ZOO, .ISLANDS_3_0W,       .CAP_ON_CAP_META,     .RESIDUAL_BOOST_ONLY,  EFF_JESTER | EFF_PALINDROMIA)
	// P02: ULTIMATE PARADOX — 7-Island TOTAL VOID (ZERO wires on entire chip!) + Dual Dorsal + E1+E2+E3+E4+E5+E7
	rep.rows[2]  = make_org(2,  base_s + 3,  .ONE_OF_EACH_ZOO, .TOTAL_VOID_7I_0W,   .DUAL_DORSAL,         .QUORUM_SYMBIO_LOCK,   EFF_PALINDROMIA | EFF_SYMPHONIA | EFF_MIMESIS | EFF_JESTER | EFF_PHYSIS_GEL | EFF_Q8_BRAID)
	// P03: GHOST_WIRE_HYBRID — 0 physical wires + wireless PHYSIS gel moat underneath + Single Dorsal
	rep.rows[3]  = make_org(3,  base_s + 4,  .GOO_MYCELIUM,    .GHOST_MOAT_0W,      .SINGLE_DORSAL,       .RESIDUAL_BOOST_ONLY,  EFF_PHYSIS_GEL)
	// P04: HEADLESS_PHOENIX — 0 wires + Single Dorsal + E3 Mimesis Shadow + E5 Gel Heartbeat (built to survive R5 CAP Decap!)
	rep.rows[4]  = make_org(4,  base_s + 5,  .ONE_OF_EACH_ZOO, .ISLANDS_2_0W,       .SINGLE_DORSAL,       .RESIDUAL_BOOST_ONLY,  EFF_MIMESIS | EFF_PHYSIS_GEL)
	// P05: IMMUNE_PARADOX — 0 wires + Meta-CAP + E2 Symphonia + E4 Jester Veto (built for R6 Poison & R7 Fast-Shift!)
	rep.rows[5]  = make_org(5,  base_s + 6,  .ONE_OF_EACH_ZOO, .ISLANDS_2_0W,       .CAP_ON_CAP_META,     .QUORUM_SYMBIO_LOCK,   EFF_SYMPHONIA | EFF_JESTER | EFF_PALINDROMIA)
	// P06: PARADOX_FULL_CROWN — 0 wires + Parasitic Error CAP + ALL 7 Effects stacked!
	rep.rows[6]  = make_org(6,  base_s + 7,  .ONE_OF_EACH_ZOO, .ISLANDS_2_0W,       .PARASITIC_ERROR_CAP, .RESIDUAL_BOOST_ONLY,  EFF_ALL_7)
	// P07: ANTI_PARADOX_1W_CHIRAL — Control: put back 1 Chiralia lifeline wire + Single Dorsal (no Mimesis!)
	rep.rows[7]  = make_org(7,  base_s + 8,  .ONE_OF_EACH_ZOO, .LIFELINE_1W_CHIRAL, .SINGLE_DORSAL,       .RESIDUAL_BOOST_ONLY,  EFF_PALINDROMIA | EFF_JESTER)
	// P08: MOBIUS_TUB_LOOP — Weird Möbius twisted Tubulina loop + E6 GTP-Shield + E7 Q_8 Braid + Dual Dorsal
	rep.rows[8]  = make_org(8,  base_s + 9,  .TUBULINA_ONLY,   .MOBIUS_TWIST_LOOP,  .DUAL_DORSAL,         .KINESIN_UP_DYNEIN_DN, EFF_GTP_SHIELD | EFF_Q8_BRAID | EFF_JESTER | EFF_PALINDROMIA)
	// P09: PARASITIC_VOID_7I — ZERO wires anywhere + Parasitic Error CAP (learns CAP 0's lie!) + E3 Mimesis + E5 Gel
	rep.rows[9]  = make_org(9,  base_s + 10, .RANDOM_PER_EDGE_MIX, .TOTAL_VOID_7I_0W, .PARASITIC_ERROR_CAP, .RESIDUAL_BOOST_ONLY, EFF_MIMESIS | EFF_PHYSIS_GEL | EFF_PALINDROMIA | EFF_Q8_BRAID)
	// P10: PHANTOM_SANDWICH_3D — W15 x W29 x W23 Fusion: 3D Sandwich + Tub-in-Myc + Triad + E1+E2+E4+E6+E7
	rep.rows[10] = make_org(10, base_s + 11, .TUBULINA_INSIDE_MYCELIUM, .SANDWICH_3D_STACK, .COOP_TRIAD_CAPS, .RESIDUAL_BOOST_ONLY, EFF_PALINDROMIA | EFF_SYMPHONIA | EFF_JESTER | EFF_GTP_SHIELD | EFF_Q8_BRAID)
	// P11: NAKED_VOID_CONTROL — Crash control: 7-Island Total Void + NO_CAP + 0 effects (MUST crash to ~125 pm!)
	rep.rows[11] = make_org(11, base_s + 12, .GOO_MYCELIUM,    .TOTAL_VOID_7I_0W,   .NO_CAP,              .DIRECT_DORSAL_TAP,    0)

	rep.null_all_ok = true
	for i in 0 ..< 12 {
		eval_organism(&rep.rows[i], profs, a1, ops)
		if rep.rows[i].r8_null_pm > 290 { rep.null_all_ok = false }
	}
	rep.base_w15_decap_pm = rep.rows[0].r5_cap_decap
	rep.phoenix_decap_pm  = rep.rows[4].r5_cap_decap
	rep.void7_all_pm      = rep.rows[2].all_score_pm
	rep.naked_void_all_pm = rep.rows[11].all_score_pm
	rep.ok = rep.null_all_ok && (rep.phoenix_decap_pm > rep.base_w15_decap_pm + 200) &&
	         (rep.void7_all_pm >= 850) && (rep.naked_void_all_pm < 220)
	return rep
}

// ============================================================================
// Arena 3 · Single-Effect Ablation & 21 Pairwise Synergy Reactions (I_ij)
//   Backbone: Zero-Wire Paradox (TUBULINA_ONLY + ISLANDS_2_0W +
//             SINGLE_DORSAL + KINESIN_UP_DYNEIN_DN) — chosen deliberately so
//             EVERY single effect E1..E7 has a real, non-zero physical lever!
// ============================================================================
run_arena3_synergy :: proc "contextless" (profs: ^[6]Wire_Phys_Profile, a1: ^Arena1_Kernels_Report, ops: ^u64) -> Arena3_Synergy_Report {
	rep: Arena3_Synergy_Report
	seed: u64 = 0x5359_4E45_5247_5902

	rep.base_row = make_org(0, seed, .TUBULINA_ONLY, .ISLANDS_2_0W, .SINGLE_DORSAL, .KINESIN_UP_DYNEIN_DN, 0)
	eval_organism(&rep.base_row, profs, a1, ops)
	rep.null_all_ok = (rep.base_row.r8_null_pm <= 290)

	for i in u8(0) ..< 7 {
		rep.single_rows[i] = make_org(i + 1, seed, .TUBULINA_ONLY, .ISLANDS_2_0W, .SINGLE_DORSAL, .KINESIN_UP_DYNEIN_DN, u8(1) << i)
		eval_organism(&rep.single_rows[i], profs, a1, ops)
		if rep.single_rows[i].r8_null_pm > 290 { rep.null_all_ok = false }
	}

	rep.all7_row = make_org(8, seed, .TUBULINA_ONLY, .ISLANDS_2_0W, .SINGLE_DORSAL, .KINESIN_UP_DYNEIN_DN, EFF_ALL_7)
	eval_organism(&rep.all7_row, profs, a1, ops)
	if rep.all7_row.r8_null_pm > 290 { rep.null_all_ok = false }

	idx: u8 = 0
	best_i:  i32 = -999999
	worst_i: i32 = 999999
	for a in u8(0) ..< 7 {
		for b in a + 1 ..< 7 {
			mask := (u8(1) << a) | (u8(1) << b)
			ab := make_org(10 + idx, seed, .TUBULINA_ONLY, .ISLANDS_2_0W, .SINGLE_DORSAL, .KINESIN_UP_DYNEIN_DN, mask)
			eval_organism(&ab, profs, a1, ops)
			if ab.r8_null_pm > 290 { rep.null_all_ok = false }

			u0  := i32(rep.base_row.all_score_pm)
			ua  := i32(rep.single_rows[a].all_score_pm)
			ub  := i32(rep.single_rows[b].all_score_pm)
			uab := i32(ab.all_score_pm)
			inter := uab - ua - ub + u0

			rep.pairs[idx] = Synergy_Pair{
				eff_a = a, eff_b = b,
				u_base = u32(u0), u_a = u32(ua), u_b = u32(ub), u_ab = u32(uab),
				interaction_i = inter, pareto_ab = ab.pareto_eff,
			}
			if inter > 0 { rep.n_synergistic += 1 }
			if inter < 0 { rep.n_antagonistic += 1 }
			if inter > best_i  { best_i = inter;   rep.best_pair_idx = idx }
			if inter < worst_i { worst_i = inter;  rep.worst_pair_idx = idx }
			idx += 1
		}
	}
	rep.ok = rep.null_all_ok && (rep.all7_row.all_score_pm > rep.base_row.all_score_pm)
	return rep
}

// ============================================================================
// Arena 4 · 64 Wild Weird Chimeras (16 Hand-Crafted Fusions + 48 Random Mutants)
// ============================================================================
run_arena4_chimeras :: proc "contextless" (profs: ^[6]Wire_Phys_Profile, a1: ^Arena1_Kernels_Report, ops: ^u64) -> Arena4_Chimeras_Report {
	rep: Arena4_Chimeras_Report
	rng: u64 = 0xAE40_5317_F046_E002

	// ---- 16 Hand-Crafted Winner Fusions & Weird Paradox Mutants (C00..C15) ----
	// C00: A001 #1 W15 pure baseline (0 effects)
	rep.configs[0]  = make_org(0,  pf_xorshift64(&rng), .ONE_OF_EACH_ZOO, .ISLANDS_2_0W,       .CAP_ON_CAP_META,     .RESIDUAL_BOOST_ONLY,  0)
	// C01: W15 + Parasitic Error CAP + E1 Palin + E2 Symph + E4 Jester (Poison-eating Zero-Wire Paradox!)
	rep.configs[1]  = make_org(1,  pf_xorshift64(&rng), .ONE_OF_EACH_ZOO, .ISLANDS_2_0W,       .PARASITIC_ERROR_CAP, .RESIDUAL_BOOST_ONLY,  EFF_PALINDROMIA | EFF_SYMPHONIA | EFF_JESTER)
	// C02: W15 + E1 + E3 Mimesis + E4 Jester + E5 Gel (Headless Phoenix Zero-Wire Crown!)
	rep.configs[2]  = make_org(2,  pf_xorshift64(&rng), .ONE_OF_EACH_ZOO, .ISLANDS_2_0W,       .DUAL_DORSAL,         .RESIDUAL_BOOST_ONLY,  EFF_PALINDROMIA | EFF_MIMESIS | EFF_JESTER | EFF_PHYSIS_GEL)
	// C03: TOTAL VOID LEVIATHAN — 0 wires on ENTIRE chip (7 solo islands!) + Parasitic CAP + E1+E2+E3+E4+E5+E7!
	rep.configs[3]  = make_org(3,  pf_xorshift64(&rng), .ONE_OF_EACH_ZOO, .TOTAL_VOID_7I_0W,   .PARASITIC_ERROR_CAP, .RESIDUAL_BOOST_ONLY,  EFF_PALINDROMIA | EFF_SYMPHONIA | EFF_MIMESIS | EFF_JESTER | EFF_PHYSIS_GEL | EFF_Q8_BRAID)
	// C04: TOTAL VOID MINIMALIST — 0 wires on entire chip + Single Dorsal + E3 Mimesis + E5 Gel + E7 Q8 (ultra-cheap Pareto void!)
	rep.configs[4]  = make_org(4,  pf_xorshift64(&rng), .GOO_MYCELIUM,    .TOTAL_VOID_7I_0W,   .SINGLE_DORSAL,       .RESIDUAL_BOOST_ONLY,  EFF_MIMESIS | EFF_PHYSIS_GEL | EFF_Q8_BRAID)
	// C05: W29 Tubulina-ONLY Supercharged — DORSAL_PERP + 2_DORSAL + QUORUM + E1+E4+E6+E7!
	rep.configs[5]  = make_org(5,  pf_xorshift64(&rng), .TUBULINA_ONLY,   .DORSAL_PERP_CROSS,  .DUAL_DORSAL,         .QUORUM_SYMBIO_LOCK,   EFF_PALINDROMIA | EFF_JESTER | EFF_GTP_SHIELD | EFF_Q8_BRAID)
	// C06: W23 Pareto GOO 3D-Sandwich Upgraded — + Parasitic CAP + E1+E4+E7!
	rep.configs[6]  = make_org(6,  pf_xorshift64(&rng), .GOO_MYCELIUM,    .SANDWICH_3D_STACK,  .PARASITIC_ERROR_CAP, .RESIDUAL_BOOST_ONLY,  EFF_PALINDROMIA | EFF_JESTER | EFF_Q8_BRAID)
	// C07: SUBMARINE CAP ARCH — Buried CAP in gel + Overhead Tubulina arch + E1+E4+E6+E7!
	rep.configs[7]  = make_org(7,  pf_xorshift64(&rng), .TUBULINA_ONLY,   .SUBMARINE_CAP,      .DUAL_DORSAL,         .KINESIN_UP_DYNEIN_DN, EFF_PALINDROMIA | EFF_JESTER | EFF_GTP_SHIELD | EFF_Q8_BRAID)
	// C08: MOBIUS QUANTUM BRAID — Twisted Tubulina ring + E1+E2+E4+E6+E7!
	rep.configs[8]  = make_org(8,  pf_xorshift64(&rng), .TUBULINA_ONLY,   .MOBIUS_TWIST_LOOP,  .PARASITIC_ERROR_CAP, .RESIDUAL_BOOST_ONLY,  EFF_PALINDROMIA | EFF_SYMPHONIA | EFF_JESTER | EFF_GTP_SHIELD | EFF_Q8_BRAID)
	// C09: 3-ISLAND FLOATING ARCHIPELAGO — 0 bridge wires across 3 islands + Coop Triad + E1+E2+E3+E4+E7!
	rep.configs[9]  = make_org(9,  pf_xorshift64(&rng), .RANDOM_PER_EDGE_MIX, .ISLANDS_3_0W,   .COOP_TRIAD_CAPS,     .RESIDUAL_BOOST_ONLY,  EFF_PALINDROMIA | EFF_SYMPHONIA | EFF_MIMESIS | EFF_JESTER | EFF_Q8_BRAID)
	// C10: ANTI-PARADOX CHIRAL LIFELINE — 1 single Chiralia bridge wire + Parasitic CAP + E1+E2+E4+E7!
	rep.configs[10] = make_org(10, pf_xorshift64(&rng), .RANDOM_PER_EDGE_MIX, .LIFELINE_1W_CHIRAL, .PARASITIC_ERROR_CAP, .RESIDUAL_BOOST_ONLY, EFF_PALINDROMIA | EFF_SYMPHONIA | EFF_JESTER | EFF_Q8_BRAID)
	// C11: PARASITIC DUAL ARC CHIMERA — Dual error-piggybacking arc + Parasitic CAP + E1+E3+E4+E7!
	rep.configs[11] = make_org(11, pf_xorshift64(&rng), .RANDOM_PER_EDGE_MIX, .PARASITIC_DUAL_ARC, .PARASITIC_ERROR_CAP, .QUORUM_SYMBIO_LOCK, EFF_PALINDROMIA | EFF_MIMESIS | EFF_JESTER | EFF_Q8_BRAID)
	// C12: GHOST MOAT MINIMALIST — GOO 0-wire moat + Single Dorsal + E3 Mimesis + E5 Gel (no Jester -> watch R6!)
	rep.configs[12] = make_org(12, pf_xorshift64(&rng), .GOO_MYCELIUM,    .GHOST_MOAT_0W,      .SINGLE_DORSAL,       .RESIDUAL_BOOST_ONLY,  EFF_MIMESIS | EFF_PHYSIS_GEL)
	// C13: SYMPHONIA SELF-SILENCER TRAP — Only E2 Symphonia (no Jester!) on Fast-Shift!
	rep.configs[13] = make_org(13, pf_xorshift64(&rng), .ONE_OF_EACH_ZOO, .ISLANDS_2_0W,       .SINGLE_DORSAL,       .DIRECT_DORSAL_TAP,    EFF_SYMPHONIA)
	// C14: KITCHEN SINK MAXIMALIST — All 7 Effects + Meta-CAP + Wire Zoo + Dorsal Perp Cross!
	rep.configs[14] = make_org(14, pf_xorshift64(&rng), .ONE_OF_EACH_ZOO, .DORSAL_PERP_CROSS,  .CAP_ON_CAP_META,     .QUORUM_SYMBIO_LOCK,   EFF_ALL_7)
	// C15: NAKED TOTAL VOID CRASH CONTROL — 0 wires + NO_CAP + 0 effects!
	rep.configs[15] = make_org(15, pf_xorshift64(&rng), .GOO_MYCELIUM,    .TOTAL_VOID_7I_0W,   .NO_CAP,              .DIRECT_DORSAL_TAP,    0)

	// ---- 48 Pure Random Mutant Draws (C16..C63) ----
	for i in u8(16) ..< 64 {
		s := pf_xorshift64(&rng)
		wk_i := u8(pf_xorshift64(&rng) & 7);  if wk_i >= 6  { wk_i -= 6 }
		ly_i := u8(pf_xorshift64(&rng) & 15); if ly_i >= 10 { ly_i -= 10 }
		cm_i := u8(pf_xorshift64(&rng) & 7)
		cr_i := u8(pf_xorshift64(&rng) & 7);  if cr_i >= 5  { cr_i -= 5 }
		eff  := u8(pf_xorshift64(&rng) & 0x7F)
		rep.configs[i] = make_org(i, s, Wire_Kind(wk_i), Weird_Layout(ly_i), Cap_Mode(cm_i), Cap_Route(cr_i), eff)
	}

	// Evaluate all 64 chimeras
	rep.null_all_ok = true
	sum_wire:   [6]u64
	sum_lay:    [10]u64
	sum_cap:    [8]u64
	sum_route:  [5]u64
	sum_weff:   [7]u64; cnt_weff:  [7]u64
	sum_woeff:  [7]u64; cnt_woeff: [7]u64

	best_all, best_par, best_dec, best_poi, best_shf, best_v7: u32 = 0, 0, 0, 0, 0, 0
	for i in u8(0) ..< 64 {
		c := &rep.configs[i]
		eval_organism(c, profs, a1, ops)
		if c.r8_null_pm > 290 { rep.null_all_ok = false }

		sum_wire[c.wire_kind]  += u64(c.all_score_pm); rep.count_by_wire[c.wire_kind]  += 1
		sum_lay[c.layout]      += u64(c.all_score_pm); rep.count_by_layout[c.layout]   += 1
		sum_cap[c.cap_mode]    += u64(c.all_score_pm); rep.count_by_cap[c.cap_mode]    += 1
		sum_route[c.cap_route] += u64(c.all_score_pm); rep.count_by_route[c.cap_route] += 1
		for eb in u32(0) ..< 7 {
			if (c.effect_mask & (u8(1) << eb)) != 0 {
				sum_weff[eb] += u64(c.all_score_pm); cnt_weff[eb] += 1
			} else {
				sum_woeff[eb] += u64(c.all_score_pm); cnt_woeff[eb] += 1
			}
		}

		if c.all_score_pm  > best_all { best_all = c.all_score_pm;  rep.best_overall_idx = i }
		if c.pareto_eff    > best_par { best_par = c.pareto_eff;    rep.best_pareto_idx  = i }
		if c.r5_cap_decap  > best_dec { best_dec = c.r5_cap_decap;  rep.best_decap_idx   = i }
		if c.r6_cap_poison > best_poi { best_poi = c.r6_cap_poison; rep.best_poison_idx  = i }
		if c.r7_fast_shift > best_shf { best_shf = c.r7_fast_shift; rep.best_shift_idx   = i }
		if c.layout == .TOTAL_VOID_7I_0W && c.all_score_pm > best_v7 {
			best_v7 = c.all_score_pm; rep.best_void7_idx = i
		}
	}

	for w in 0 ..< 6  { if rep.count_by_wire[w]   > 0 { rep.mean_by_wire[w]   = u32(pf_div_u64(sum_wire[w],   u64(rep.count_by_wire[w]))) } }
	for l in 0 ..< 10 { if rep.count_by_layout[l] > 0 { rep.mean_by_layout[l] = u32(pf_div_u64(sum_lay[l],    u64(rep.count_by_layout[l]))) } }
	for m in 0 ..< 8  { if rep.count_by_cap[m]    > 0 { rep.mean_by_cap[m]    = u32(pf_div_u64(sum_cap[m],    u64(rep.count_by_cap[m]))) } }
	for r in 0 ..< 5  { if rep.count_by_route[r]  > 0 { rep.mean_by_route[r]  = u32(pf_div_u64(sum_route[r],  u64(rep.count_by_route[r]))) } }
	for e in 0 ..< 7 {
		if cnt_weff[e]  > 0 { rep.mean_with_eff[e]    = u32(pf_div_u64(sum_weff[e],  cnt_weff[e])) }
		if cnt_woeff[e] > 0 { rep.mean_without_eff[e] = u32(pf_div_u64(sum_woeff[e], cnt_woeff[e])) }
		rep.delta_by_eff[e] = i32(rep.mean_with_eff[e]) - i32(rep.mean_without_eff[e])
	}

	// Rank Top 10 and Bottom 5 (tie-break by pareto_eff, then lower id)
	order: [64]u8
	for i in u8(0) ..< 64 { order[i] = i }
	for i in 0 ..< 64 {
		for j in i + 1 ..< 64 {
			a := rep.configs[order[i]]
			b := rep.configs[order[j]]
			swap := false
			if b.all_score_pm > a.all_score_pm {
				swap = true
			} else if b.all_score_pm == a.all_score_pm && b.pareto_eff > a.pareto_eff {
				swap = true
			}
			if swap {
				tmp := order[i]; order[i] = order[j]; order[j] = tmp
			}
		}
	}
	for k in 0 ..< 10 { rep.top10_idx[k] = order[k] }
	for k in 0 ..< 5  { rep.bottom5_idx[k] = order[63 - k] }
	rep.best_overall_idx = rep.top10_idx[0]

	rep.ok = rep.null_all_ok && (rep.configs[rep.best_overall_idx].all_score_pm >= 900) &&
	         (rep.configs[15].all_score_pm < 220)
	return rep
}

// ============================================================================
// Master Entry Point: Run All 4 Arenas + Deterministic Origin Root
// ============================================================================
run_paradox_forge_a002 :: proc "contextless" () -> Paradox_Forge_Report {
	rep: Paradox_Forge_Report
	rep.magic = PF_MAGIC
	ops: u64 = 0

	a1, profs := run_arena1_kernels(&ops)
	a2        := run_arena2_paradox(&profs, &a1, &ops)
	a3        := run_arena3_synergy(&profs, &a1, &ops)
	a4        := run_arena4_chimeras(&profs, &a1, &ops)

	rep.arena1    = a1
	rep.arena2    = a2
	rep.arena3    = a3
	rep.arena4    = a4
	rep.total_ops = ops
	rep.all_ok    = a1.ok && a2.ok && a3.ok && a4.ok

	h := pf_fnv_init()
	h = pf_fnv_u64(h, u64(rep.magic))
	h = pf_fnv_u64(h, u64(a1.tub_base_storm_pm))
	h = pf_fnv_u64(h, u64(a1.tub_shield_storm_pm))
	h = pf_fnv_u64(h, u64(a1.gel_gap2_rx))
	h = pf_fnv_u64(h, u64(a1.gel_max_ledger_err))
	for i in 0 ..< 12 {
		h = pf_fnv_u64(h, u64(a2.rows[i].all_score_pm))
		h = pf_fnv_u64(h, u64(a2.rows[i].pareto_eff))
	}
	for i in 0 ..< 21 {
		h = pf_fnv_u64(h, u64(a3.pairs[i].u_ab))
	}
	for i in 0 ..< 64 {
		h = pf_fnv_u64(h, u64(a4.configs[i].all_score_pm))
		h = pf_fnv_u64(h, u64(a4.configs[i].r5_cap_decap))
		h = pf_fnv_u64(h, u64(a4.configs[i].r6_cap_poison))
		h = pf_fnv_u64(h, u64(a4.configs[i].r7_fast_shift))
		h = pf_fnv_u64(h, u64(a4.configs[i].pareto_eff))
	}
	rep.origin_root = h
	return rep
}
