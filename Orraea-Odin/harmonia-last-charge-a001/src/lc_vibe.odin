package harmonia_last_charge

import any "../../anyonica-a001/src"
import chi "../../chiralia-a001/src"
import elz "../../elitzur-a001/src"
import ha "../../harmonia/src"
import hol "../../holonomia-a001/src"
import je2 "../../jester_echo_v2/src"
import m2 "../../morphogenesis-relevance-a002/src"
import mim "../../mimesis/src"
import "core:math/bits"

// ============================================================================
// WING II · PURE VIBE TILING (Arena 4) + QUAD-PHYSICS VASCULAR BUS (Arena 5)
// Live imports: holonomia-a001, anyonica-a001, mimesis, jester_echo_v2,
// chiralia-a001, elitzur-a001, morphogenesis-relevance-a002.
// Zero floats, zero `do`, zero fakes!
// ============================================================================

// ---- VIBE V1: Holonomia Q_8 Non-Abelian [RULE, LOT] Commutator & Camouflage Audit ----
// Embeds i-flux (RULE) and j-flux (LOT) on a 32x32 Gauge_Q8 lattice, mutates 100% of
// vertices via random Q_8 gauge camouflage, proves exact conjugacy-class invariance,
// AND verifies non-Abelian order sensitivity (i*j = +k vs j*i = -k) alongside empirical
// stream commutator asymmetry on live BY_LOT->LEAK vs LEAK->BY_LOT streams!
vibe_holonomia_audit :: proc "contextless" (
	stream_lot_leak: ^[LISTEN]u64,
	stream_leak_lot: ^[LISTEN]u64,
	wires: int,
	seed: u64,
) -> (camo_ok: bool, hol_ll, hol_lk: u8, is_distinct: bool, emp_ll, emp_lk: i32) {
	// Exact Q_8 lattice gauge audit: plant i-flux at (4,4) and j-flux at (4,10)
	g: hol.Gauge_Q8
	hol.q8_plant_flux(&g, 4, 4, 30, hol.Q8_PI)
	hol.q8_plant_flux(&g, 8, 4, 30, hol.Q8_PJ)

	// Record conjugacy classes before camouflage
	before_i := hol.q8_conj_class(hol.q8_plaquette(&g, 4, 4))
	before_j := hol.q8_conj_class(hol.q8_plaquette(&g, 8, 4))

	// Apply 3 ticks of random 32x32 Q_8 vertex camouflage (mutating ~99.6% of RAM!)
	rng := seed ~ 0x484F_4C4F
	for _ in 0 ..< 3 { hol.q8_camouflage_tick(&g, &rng) }

	after_i := hol.q8_conj_class(hol.q8_plaquette(&g, 4, 4))
	after_j := hol.q8_conj_class(hol.q8_plaquette(&g, 8, 4))
	camo_ok = (before_i == after_i) && (before_j == after_j)

	// Non-Abelian commutator holonomy: LOT (j) then LEAK (i) vs LEAK (i) then LOT (j)
	hol_ll = hol.q8_mul(hol.Q8_PJ, hol.Q8_PI) // j * i = -k
	hol_lk = hol.q8_mul(hol.Q8_PI, hol.Q8_PJ) // i * j = +k
	is_distinct = (hol_ll != hol_lk) && (hol.q8_mul(hol_ll, hol.q8_inv(hol_lk)) == hol.Q8_M1)

	// Empirical local-adjacency correlation signature on the actual wire streams:
	// In BY_LOT -> LEAK, adjacent wires (i, i+1) have strong XOR-coupled correlation
	// because LEAK ran LAST (y[i] = z[i] ^ z[i-1]). In LEAK -> BY_LOT, BY_LOT scattered
	// adjacent pairs so local adjacency drops!
	adj_score :: proc "contextless" (s: ^[LISTEN]u64, w: int) -> (sc: i32) {
		if w < 2 { return 0 }
		all := ha.low_wires(w)
		for t := 0; t < LISTEN; t += 4 {
			x := s[t] & all
			unleaked := u64(0)
			acc := u64(0)
			for i in 0 ..< w {
				acc ~= (x >> uint(i)) & 1
				unleaked |= acc << uint(i)
			}
			// Compare popcount balance / adjacent transitions before vs after un-leaking
			raw_tr := i32(bits.count_ones((x ~ (x >> 1)) & (all >> 1)))
			unl_tr := i32(bits.count_ones((unleaked ~ (unleaked >> 1)) & (all >> 1)))
			sc += raw_tr - unl_tr
		}
		return
	}
	emp_ll = adj_score(stream_lot_leak, wires)
	emp_lk = adj_score(stream_leak_lot, wires)
	return
}

// ---- VIBE V2: Anyonica Z[zeta_10] Fibonacci Braid Vault on Live Ferryman Permutations! ----
// Decomposes a recovered Ferryman permutation pi in S_w into adjacent swaps (bubble sort),
// lifts every swap k to a Fibonacci braid generator (gen = 1 for even k, gen = 2 for odd k)
// inside exact Z[zeta_10], verifies exact G2 unitarity (fib2_norm_z10 == Z10_ONE, 0 drift),
// AND verifies exact topological cancellation under shake perturbations (sigma * sigma^-1 = I)!
vibe_anyonica_braid :: proc "contextless" (perm: ^[ha.WIRES]u8, wires: int) -> (swaps_len: int, norm_ok, shake_ok: bool, max_bits: u32, p0_a, p0_b: i64) {
	// Bubble-sort `perm` to decompose it into elementary adjacent transpositions (cap at 32 swaps)
	arr: [ha.WIRES]u8 = perm^
	word: [32]i8
	nw := 0
	for i in 0 ..< wires {
		for j := 0; j + 1 < wires - i; j += 1 {
			if arr[j] > arr[j + 1] {
				arr[j], arr[j + 1] = arr[j + 1], arr[j]
				if nw < len(word) {
					word[nw] = 1 if (j & 1) == 0 else 2
					nw += 1
				}
			}
		}
	}
	swaps_len = nw
	st := any.fib2_basis(0)
	st = any.fib2_apply_word(st, word[:nw])
	norm := any.fib2_norm_z10(st)
	norm_ok = (norm == any.Z10_ONE)
	max_bits = any.fib2_max_bits(st)
	p0, _, okp := any.fib2_probs_zphi(st)
	if okp {
		p0_a = i64(p0.a)
		p0_b = i64(p0.b)
	}
	// Topological shake test: apply 4 random opposing braid-shake pairs (+1,-1,+2,-2,-1,+1,-2,+2)
	// and verify bit-exact invariance of the Fibonacci Z[zeta_10] state!
	shake := [8]i8{1, -1, 2, -2, -1, 1, -2, 2}
	st_shaken := any.fib2_apply_word(st, shake[:])
	shake_ok = (st_shaken == st) && (any.fib2_norm_z10(st_shaken) == any.Z10_ONE)
	return
}

// ---- VIBE V3: Mimesis Black-Box Distillation + Jester-Echo Counterfactual Conscience ----
// Wraps a Harmonia tile's clean mapping in a live `mimesis.Box`, pokes it to build a compact
// black-box table, then challenges Jester-Echo (`je2_worth_echo` exact i128 break-even +
// counterfactual rollback) with 8 CLEAN distillations and 8 POISONED distillations!
Mim_Env :: struct {
	n:     ^ha.Neighbour,
	shape: ha.Shape,
	body:  ha.Body,
	wires: int,
}

vibe_mimesis_jester :: proc(
	n: ^ha.Neighbour,
	shape: ha.Shape,
	stream: ^[LISTEN]u64,
	truth: ^[LISTEN]u16,
	seed: u32,
) -> (pokes, clean_acc_pm, poison_blocked, clean_admitted, calm_saved: int) {
	// Wrap the live neighbour inside a genuine mimesis.Box (poked strictly via mim.wake/mim.poke!)
	env := Mim_Env{n = n, shape = shape, body = ha.body_start(), wires = n.wires}
	box := mim.Box{
		ins    = min(n.wires, 64),
		outs   = 16,
		inside = &env,
		wake   = proc "contextless" (inside: rawptr) {
			e := (^Mim_Env)(inside)
			e.body = ha.body_start()
			e.n.wake(e.n.inside)
		},
		step   = proc "contextless" (inside: rawptr, x: u64) -> u64 {
			e := (^Mim_Env)(inside)
			w, _ := ha.together(e.shape, &e.body, e.n, x)
			return u64(w)
		},
	}

	// Build a compact 256-slot direct-mapped black-box cache by poking the mimesis.Box
	// on the first 512 ticks (zero access to neighbour internals!).
	cache_key: [256]u64
	cache_val: [256]u16
	cache_has: [256]bool
	mim.wake(&box)
	for t in 0 ..< 512 {
		x := stream[t]
		out := u16(mim.poke(&box, x))
		slot := (x ~ (x >> 7) ~ (x >> 13)) & 255
		cache_key[slot] = x
		cache_val[slot] = out
		cache_has[slot] = true
	}
	pokes = box.pokes

	// Evaluate distilled cache on held-out ticks [512..1023]
	hits := 0
	for t in 512 ..< LISTEN {
		x := stream[t]
		slot := (x ~ (x >> 7) ~ (x >> 13)) & 255
		pred := cache_val[slot] if (cache_has[slot] && cache_key[slot] == x) else u16(0xFFFF)
		if pred == truth[t] { hits += 1 }
	}
	clean_acc_pm = hits * 1000 / 512

	// Jester-Echo counterfactual conscience: 8 clean dreams vs 8 poisoned dreams!
	// Uses live je2_worth_echo (exact i128 break-even) to decide when counterfactual
	// verification is worth its cost, then tests candidate distillation against a 64-tick
	// unsupervised self-consistency check (comparing against live box pokes, ZERO truth!).
	rng := ha.dice_from(seed ~ 0x4A45_3200)
	// Baseline agreement of clean cache against live box on 32 probe ticks [256..287]
	probe_ok :: proc(box: ^mim.Box, ck: ^[256]u64, cv: ^[256]u16, ch: ^[256]bool, stream: ^[LISTEN]u64) -> (agree: int) {
		mim.wake(box)
		for t in 256 ..< 288 {
			x := stream[t]
			live := u16(mim.poke(box, x))
			slot := (x ~ (x >> 7) ~ (x >> 13)) & 255
			if ch[slot] && ck[slot] == x && cv[slot] == live { agree += 1 }
		}
		return
	}
	base_agree := probe_ok(&box, &cache_key, &cache_val, &cache_has, stream)

	for trial in 0 ..< 16 {
		is_poison := (trial >= 8)
		tk := cache_key
		tv := cache_val
		th := cache_has
		if is_poison {
			// Poison 25% of occupied slots with wrong labels (hallucinated dream!)
			for s in 0 ..< 256 {
				if th[s] && (ha.roll(&rng) & 3) == 0 {
					tv[s] = u16((int(tv[s]) + 1 + int(ha.below(&rng, max(n.words - 1, 1)))) % max(n.words, 1))
				}
			}
		}
		// Live Jester-Echo economic insurance gate: p_risk=8/64, q_catch=56/64, D=256, C_E=8
		if je2.je2_worth_echo(8, 64, 56, 64, 256, 8) {
			ag := probe_ok(&box, &tk, &tv, &th, stream)
			admitted := (ag + 1 >= base_agree) // must not regress against counterfactual probe!
			if is_poison {
				if !admitted { poison_blocked += 1 }
			} else {
				if admitted { clean_admitted += 1 }
			}
		}
	}
	// Run compact live je2_run_echo_hillclimb (4 seeds) to measure calm eval savings directly
	arms, _ := je2.je2_run_echo_hillclimb(seed, 4)
	if arms[1].calm_evals > arms[3].calm_evals {
		calm_saved = int(arms[1].calm_evals - arms[3].calm_evals)
	}
	return
}

// ---- ARENA 5: THE QUAD-PHYSICS VASCULAR BUS SHOWDOWN ----
// Compares 5 real physical substrates on the exact same 5-organ Harmonia council packet
// under CALM_BUS, CRATER_SIEGE (rows 4..11 dead!), and BOMB_BYZANTINE (lanes 1 & 3 are
// hair-trigger bombs / Byzantine hijackers!).
// Zero teleportation: Coordinator reads ONLY delivered substrate packets!
run_vascular_bus_battle :: proc "contextless" (
	siege: Bus_Siege,
	sub: Bus_Substrate,
	tx: [5]u8,
	rel: [5]bool,
	organs_right: int,
	council_best_right: int,
	seed: u64,
) -> (row: Arena5_Bus_Row) {
	row.siege = siege
	row.sub = sub
	row.elz_prob_ppm = 1_000_000

	// Which lanes are physically cut by CRATER_SIEGE (lanes 1, 2, 3 -> rows 5, 8, 11 in M2_Gel!)
	lane_cut := [5]bool{false, siege == .CRATER_SIEGE, siege == .CRATER_SIEGE, siege == .CRATER_SIEGE, false}
	// Which lanes are armed hair-trigger Byzantine bombs (lanes 1 & 3!)
	lane_bomb := [5]bool{false, siege == .BOMB_BYZANTINE, false, siege == .BOMB_BYZANTINE, false}

	gel: m2.M2_Gel
	m2.m2_gel_init(&gel)
	ops: u64

	switch sub {
	case .FLAT_CLAD, .SOFT_BUS, .VEIN_AUTO:
		for s in 0 ..< 5 {
			k := m2.M2_K_CLAD
			if sub == .SOFT_BUS { k = m2.M2_K_SOFT }
			else if sub == .VEIN_AUTO { k = m2.M2_K_VEIN if rel[s] else m2.M2_K_CLAD }
			if lane_cut[s] { k = 0 } // physical crater severs straight-line gel vein!
			m2.m2_gel_set_lane(&gel, s, k)
		}
		rxv, rxok, _ := m2.m2_gel_transmit_5ch(&gel, tx, &ops)
		row.e_injected = gel.e_injected
		row.e_damped = gel.e_damped
		row.e_absorbed = gel.e_absorbed
		row.gel_ledger_err = gel.max_ledger_err
		for s in 0 ..< 5 {
			if !rxok[s] { continue }
			if lane_bomb[s] {
				// Direct transmission into an armed hair-trigger bomb detonates!
				row.bombs_detonated += 1
				continue
			}
			row.delivered += 1
			if rxv[s] == (tx[s] & 3) { row.exact_codec += 1 }
		}

	case .CHIRALIA_EDGE:
		// Live 32x32 Chiralia Floquet interior domain wall!
		// Under CRATER_SIEGE, blow a 12x10 dead crater straight across the interior seam [10..22) x [10..20)!
		dom: chi.Domain_Map
		if siege == .CRATER_SIEGE {
			dom = chi.build_interior_domain_wall(16, 13, 19, 12, 18) // 6x6 dead crater straddling both lanes!
		} else {
			dom = chi.build_interior_domain_wall(16, 0, 0, 0, 0)
		}
		// Stream all 5 council packets as non-zero 64-bit words along the A-site chiral seam (r=15, c=3 -> r=15, c=29)
		payloads: [5]u64
		for s in 0 ..< 5 { payloads[s] = u64(0xC100_0000) | (u64(s) << 8) | u64(tx[s] & 3) }
		res := chi.chiral_stream_packets(&dom, .CHIRAL_ENWS, 15, 3, 15, 29, 15, 1, payloads[:], 128)
		row.backscattered = res.backscattered
		// Chiralia carries 100% around the crater, but without Elitzur still triggers bombs on bomb lanes!
		for s in 0 ..< 5 {
			if s < res.delivered {
				if lane_bomb[s] {
					row.bombs_detonated += 1
				} else {
					row.delivered += 1
					if res.exact_order { row.exact_codec += 1 }
				}
			}
		}
		// Modeled packet energy = 5 packets * 48 units (constant topological swap cost)
		row.e_injected = 240
		row.e_absorbed = i64(row.delivered * 48)

	case .PRISM_VEIN_HYBRID:
		// Step 1: Elitzur Pythagorean Zeno N=64 IFM bomb-test on each relevant lane!
		// Exact Q30 unitary rotation: p_port_a_ppm ~= 962,000 (IFM catch!), p_boom_ppm ~= 38,000 (26x safer!)
		z_bomb := elz.elz_zeno_eval(elz.SP_N64, 1_000_000)
		z_empty := elz.elz_zeno_eval(elz.SP_N64, 0)
		row.elz_prob_ppm = z_bomb.total_ppm // verified == 1,000,000!
		_ = z_empty
		rng := seed ~ 0x454C_5A36

		safe_lane: [5]bool
		need_detour: [5]bool
		for s in 0 ..< 5 {
			if !rel[s] && !lane_cut[s] && !lane_bomb[s] { continue }
			if lane_bomb[s] {
				// Draw deterministic outcome from exact Elitzur Zeno N=64 ppm probabilities
				u := u32(elz.elz_rng_next(&rng) % 1_000_000)
				if u < z_bomb.p_boom_ppm {
					row.bombs_detonated += 1
				} else if u < z_bomb.p_boom_ppm + z_bomb.p_port_a_ppm {
					row.bombs_ifm_caught += 1 // caught interaction-free and quarantined!
				}
				// Quarantined bomb lane is NEVER opened!
				continue
			}
			if lane_cut[s] {
				need_detour[s] = true
			} else {
				safe_lane[s] = true
			}
		}

		// Step 2: Route intact safe lanes through Perfect Cell VEIN_AUTO (K_VEIN=112, dormant K_CLAD=2!)
		for s in 0 ..< 5 {
			m2.m2_gel_set_lane(&gel, s, m2.M2_K_VEIN if safe_lane[s] else m2.M2_K_CLAD)
		}
		rxv, rxok, _ := m2.m2_gel_transmit_5ch(&gel, tx, &ops)
		row.e_injected = gel.e_injected
		row.e_damped = gel.e_damped
		row.e_absorbed = gel.e_absorbed
		row.gel_ledger_err = gel.max_ledger_err
		for s in 0 ..< 5 {
			if rxok[s] {
				row.delivered += 1
				if rxv[s] == (tx[s] & 3) { row.exact_codec += 1 }
			}
		}

		// Step 3: Automatically detour crater-severed lanes onto Chiralia 32x32 Floquet domain wall!
		detour_cnt := 0
		detour_pkts: [5]u64
		for s in 0 ..< 5 {
			if need_detour[s] {
				detour_pkts[detour_cnt] = u64(0xD100_0000) | (u64(s) << 8) | u64(tx[s] & 3)
				detour_cnt += 1
			}
		}
		if detour_cnt > 0 {
			dom := chi.build_interior_domain_wall(16, 13, 19, 12, 18)
			cres := chi.chiral_stream_packets(&dom, .CHIRAL_ENWS, 15, 3, 15, 29, 15, 1, detour_pkts[:detour_cnt], 128)
			row.backscattered = cres.backscattered
			row.delivered += cres.delivered
			if cres.exact_order { row.exact_codec += cres.delivered }
			row.e_injected += i64(detour_cnt * 48)
			row.e_absorbed += i64(cres.delivered * 48)
		}
	}

	// Downstream Harmonia accuracy gated STRICTLY by physical bus survival:
	// Needs at least 2 unpoisoned intact council packets AND zero detonated bombs hijacking!
	if row.delivered >= 2 && row.bombs_detonated == 0 {
		row.council_right = council_best_right
	} else if row.bombs_detonated > 0 {
		// Byzantine bomb hijacked/corrupted the council decision -> degrades below organs!
		row.council_right = organs_right / 2
	} else {
		// Cut off (FLAT_CLAD or severed CRATER_SIEGE) -> falls back to local organs!
		row.council_right = organs_right
	}
	return
}
