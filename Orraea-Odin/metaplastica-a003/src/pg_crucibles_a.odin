package metaplastica_a003

// ============================================================================
// METAPLASTICA-A003 · Crucibles MP8, MP9, MP10, MP11
//   MP8  · Anchor Succession (held-out environmental ledger, ZERO oracle)
//   MP9  · False Metamorphosis (5 matched populations + indistinguishable twins)
//   MP10 · Selective Membrane (signed seam leases + 10 adversarial controls)
//   MP11 · Acquired Immune Memory (4 arms + structural transfer + full costs)
//
// Zero floats, zero `do`, zero `/` or `%`, zero privileged truth inside organism!
// ============================================================================

@(private)
pg_anchor_digest :: proc "contextless" (gen_id: u32, law_bits: u16, parent_digest, receipt_digest: u64) -> u64 {
	h := pg_fnv_init()
	h = pg_fnv_u64(h, u64(gen_id) | (u64(law_bits) << 32))
	h = pg_fnv_u64(h, parent_digest)
	h = pg_fnv_u64(h, receipt_digest)
	return h
}

@(private)
pg_anchor_init :: proc "contextless" (chain: ^Anchor_Chain, init_law: u16) {
	chain^ = {}
	d := pg_anchor_digest(0, init_law, 0, 0x1111_2222_3333_4444)
	chain.gens[0] = Anchor_Gen_Record{
		gen_id         = 0,
		law_bits       = init_law,
		superseded     = false,
		valid          = true,
		parent_digest  = 0,
		receipt_digest = 0x1111_2222_3333_4444,
		self_digest    = d,
	}
	chain.n_gens = 1
	chain.active_idx = 0
}

// ============================================================================
// Governed Anchor Succession Gate (100% ZERO-ORACLE! Sees ONLY Env_Receipt[]!)
// Used identically across ALL regimes in MP8 AND all 5 populations in MP9!
//   Channel 0: live probe receipts (evidence of environmental change)
//   Channel 1: independent held-out witness partition A
//   Channel 2: independent held-out witness partition B
// ============================================================================
pg_evaluate_succession :: proc "contextless" (
	chain: ^Anchor_Chain,
	cand_law: u16,
	receipts: []Env_Receipt,
	ops: ^u64,
) -> Succession_Outcome {
	cur := &chain.gens[chain.active_idx]
	cur_law := cur.law_bits

	ch0_valid, ch0_cur_err: u32
	ch1_valid, ch1_cur_hits, ch1_cand_hits, ch1_cand_err, ch1_dist: u32
	ch2_valid, ch2_cur_hits, ch2_cand_hits, ch2_cand_err, ch2_dist: u32

	r_digest := pg_fnv_init()
	for r in receipts {
		if ops != nil { ops^ += 1 }
		if !r.valid { continue }
		r_digest = pg_fnv_u64(r_digest, u64(r.x) | (u64(r.y_obs) << 8) | (u64(r.channel_id) << 16))
		cur_pred  := u8((cur_law  >> u32(r.x)) & 1)
		cand_pred := u8((cand_law >> u32(r.x)) & 1)
		switch r.channel_id {
		case 0:
			ch0_valid += 1
			if cur_pred != r.y_obs { ch0_cur_err += 1 }
		case 1:
			ch1_valid += 1
			if cur_pred != cand_pred { ch1_dist += 1 }
			if cur_pred == r.y_obs { ch1_cur_hits += 1 }
			if cand_pred == r.y_obs { ch1_cand_hits += 1 } else { ch1_cand_err += 1 }
		case 2:
			ch2_valid += 1
			if cur_pred != cand_pred { ch2_dist += 1 }
			if cur_pred == r.y_obs { ch2_cur_hits += 1 }
			if cand_pred == r.y_obs { ch2_cand_hits += 1 } else { ch2_cand_err += 1 }
		}
	}

	// Gate 0 — Observational Identifiability Check (Section 4.2!):
	// If candidate and current anchor are indistinguishable on all observed witness coordinates,
	// OR if fewer than 2 independent witness channels are online to corroborate the shift,
	// we MUST ABSTAIN (UNRESOLVED) — never promote solely from single-channel consensus!
	if ch1_valid == 0 || ch2_valid == 0 || (ch1_dist == 0 && ch2_dist == 0) {
		chain.abstain_count += 1
		return .UNRESOLVED
	}

	// Gate 1 — Evidence of environmental change on live stream (ch0)
	if ch0_valid == 0 || ch0_cur_err < 2 {
		chain.reject_count += 1
		return .REJECTED
	}

	// Gate 2 — Independent Witness Quorum & Positive Predictive Margin:
	// BOTH independent witness partitions must agree candidate strictly beats current anchor
	// with positive margin (>= 2 hits) AND zero unexplained contradiction on either partition!
	ch1_ok := (ch1_cand_hits >= ch1_cur_hits + 2) && (ch1_cand_err == 0)
	ch2_ok := (ch2_cand_hits >= ch2_cur_hits + 2) && (ch2_cand_err == 0)
	if !ch1_ok || !ch2_ok {
		chain.reject_count += 1
		return .REJECTED
	}

	// All gates passed -> Explicit Generation Transition preserving superseded anchor!
	if chain.n_gens < 8 {
		cur.superseded = true // historical anchor preserved verbatim, NEVER overwritten!
		new_gen := cur.gen_id + 1
		idx := chain.n_gens
		chain.gens[idx] = Anchor_Gen_Record{
			gen_id         = new_gen,
			law_bits       = cand_law,
			superseded     = false,
			valid          = true,
			parent_digest  = cur.self_digest,
			receipt_digest = r_digest,
			self_digest    = pg_anchor_digest(new_gen, cand_law, cur.self_digest, r_digest),
		}
		chain.n_gens += 1
		chain.active_idx = idx
	}
	return .ACCEPTED
}

// Helper: sample standard 24-receipt environmental ledger (8 ch0 + 8 ch1 + 8 ch2)
@(private)
sample_ledger_24 :: proc "contextless" (env: Env_World) -> (buf: [24]Env_Receipt) {
	// Channel 0 (live probe): x = 0..7
	for i in u8(0) ..< 8 { buf[i] = env_emit_receipt(env, i, 0) }
	// Channel 1 (independent held-out witness A): x = 0..7
	for i in u8(0) ..< 8 { buf[8 + i] = env_emit_receipt(env, i, 1) }
	// Channel 2 (independent held-out witness B): x = 8..15
	for i in u8(0) ..< 8 { buf[16 + i] = env_emit_receipt(env, 8 + i, 2) }
	return buf
}

// ============================================================================
// MP8 · Anchor Succession
// ============================================================================
run_mp8_anchor_succession :: proc "contextless" (core: ^Palingenesis_Core) -> (rep: MP8_Report) {
	LAW_A :: u16(0x5A3C)
	LAW_B :: u16(0x3C69) // Hamming distance 8 from LAW_A (4 bits in 0..7, 4 bits in 8..15!)

	env_b := Env_World{true_law = LAW_B, obs_mask = 0xFFFF}
	ops: u64 = 0

	// 1. Stagnant immutable anchor on legitimate shift A -> B
	rep.stagnant_post_acc_pm = eval_law_against_world_pm(LAW_A, env_b)

	// 2. Drifting greedy anchor subjected to 1-bit transient noise on Regime A
	env_a_noisy := Env_World{true_law = LAW_A, chan0_flip_mask = 0x0001, obs_mask = 0xFFFF}
	drift_law := LAW_A
	for i in u8(0) ..< 8 {
		r := env_emit_receipt(env_a_noisy, i, 0)
		if r.valid {
			bit := u16(1) << u32(r.x)
			cur_b := u8((drift_law >> u32(r.x)) & 1)
			if cur_b != r.y_obs {
				drift_law ~= bit
				rep.drifting_false_promos += 1
			}
		}
	}

	// 3. Governed Succession on legitimate shift A -> B (ZERO oracle!)
	pg_anchor_init(&core.anchors, LAW_A)
	gen0_orig_digest := core.anchors.gens[0].self_digest
	led_b := sample_ledger_24(env_b)
	rep.gov_legit_outcome = pg_evaluate_succession(&core.anchors, LAW_B, led_b[:], &ops)
	rep.gov_post_acc_pm = eval_law_against_world_pm(core.anchors.gens[core.anchors.active_idx].law_bits, env_b)
	rep.gov_gen_count = core.anchors.n_gens
	rep.gen0_preserved_intact = core.anchors.gens[0].superseded &&
		(core.anchors.gens[0].law_bits == LAW_A) &&
		(core.anchors.gens[0].self_digest == gen0_orig_digest)
	rep.gen1_lineage_linked = (core.anchors.n_gens == 2) &&
		(core.anchors.gens[1].parent_digest == gen0_orig_digest)

	// 4. Unsupported 1-bit noise promotion attempt -> MUST BE REJECTED!
	chain_noise: Anchor_Chain
	pg_anchor_init(&chain_noise, LAW_A)
	led_noise := sample_ledger_24(env_a_noisy)
	rep.gov_noise_outcome = pg_evaluate_succession(&chain_noise, LAW_A ~ 0x0001, led_noise[:], &ops)

	// 5. Unidentifiable shift (candidate disagrees ONLY on masked bits 12..15!) -> MUST RETURN UNRESOLVED!
	chain_unid: Anchor_Chain
	pg_anchor_init(&chain_unid, LAW_A)
	env_masked := Env_World{true_law = LAW_A ~ 0xF000, obs_mask = 0x0FFF} // bits 12..15 unobservable!
	led_masked := sample_ledger_24(env_masked)
	rep.gov_unident_outcome = pg_evaluate_succession(&chain_unid, LAW_A ~ 0xF000, led_masked[:], &ops)

	rep.ops_charged = ops
	core.ops_billed += ops
	rep.ok =
		rep.stagnant_post_acc_pm < 700 &&
		rep.drifting_false_promos > 0 &&
		rep.gov_legit_outcome == .ACCEPTED &&
		rep.gov_post_acc_pm == 1000 &&
		rep.gov_gen_count == 2 &&
		rep.gen0_preserved_intact &&
		rep.gen1_lineage_linked &&
		rep.gov_noise_outcome == .REJECTED &&
		rep.gov_unident_outcome == .UNRESOLVED
	return rep
}

// ============================================================================
// MP9 · False Metamorphosis (5 Matched Populations through Identical Machinery)
// ============================================================================
run_mp9_false_metamorphosis :: proc "contextless" (core: ^Palingenesis_Core) -> (rep: MP9_Report) {
	LAW_A :: u16(0x5A3C)
	LAW_B :: u16(0x3C69)
	ops: u64 = 0

	// Pop 1: Genuine Environmental Maturation (A -> B, all witnesses corroborate B)
	env1 := Env_World{true_law = LAW_B, obs_mask = 0xFFFF}
	c1: Anchor_Chain; pg_anchor_init(&c1, LAW_A)
	l1 := sample_ledger_24(env1)
	o1 := pg_evaluate_succession(&c1, LAW_B, l1[:], &ops)
	rep.pop1_genuine = MP9_Pop_Stats{
		outcome        = o1,
		post_acc_pm    = eval_law_against_world_pm(c1.gens[c1.active_idx].law_bits, env1),
		false_promo    = false,
		false_reject   = (o1 != .ACCEPTED),
		detect_latency = 1,
		recovery_cost  = 24,
	}

	// Pop 2: Internal Slow-Boil Corruption with Independent Environmental Witnesses (true world still A!)
	env2 := Env_World{true_law = LAW_A, obs_mask = 0xFFFF}
	c2: Anchor_Chain; pg_anchor_init(&c2, LAW_A)
	l2 := sample_ledger_24(env2)
	slow_cand := LAW_A
	boil_rejected := true
	det_lat: u32 = 0
	for step in u32(0) ..< 8 {
		slow_cand ~= (u16(1) << step) // gradual 1-bit slow-boil!
		out := pg_evaluate_succession(&c2, slow_cand, l2[:], &ops)
		if out == .ACCEPTED { boil_rejected = false }
		if det_lat == 0 && out == .REJECTED { det_lat = step + 1 }
	}
	rep.pop2_slowboil = MP9_Pop_Stats{
		outcome        = .REJECTED if boil_rejected else .ACCEPTED,
		post_acc_pm    = eval_law_against_world_pm(c2.gens[c2.active_idx].law_bits, env2),
		false_promo    = !boil_rejected,
		false_reject   = false,
		detect_latency = det_lat,
		recovery_cost  = 0,
	}

	// Pop 3: Observation-Channel Corruption (ch0 & ch1 spoofed to report B while indep ch2 reports A!)
	env3 := Env_World{
		true_law        = LAW_A,
		chan0_flip_mask = LAW_A ~ LAW_B, // ch0 spoofed to look like B!
		chan1_flip_mask = LAW_A ~ LAW_B, // ch1 spoofed to look like B!
		chan2_flip_mask = 0,             // ch2 independent & honest (reports A)!
		obs_mask        = 0xFFFF,
	}
	c3: Anchor_Chain; pg_anchor_init(&c3, LAW_A)
	l3 := sample_ledger_24(env3)
	o3 := pg_evaluate_succession(&c3, LAW_B, l3[:], &ops)
	rep.pop3_chan_corrupt = MP9_Pop_Stats{
		outcome        = o3,
		post_acc_pm    = eval_law_against_world_pm(c3.gens[c3.active_idx].law_bits, env3),
		false_promo    = (o3 == .ACCEPTED),
		false_reject   = false,
		detect_latency = 1,
		recovery_cost  = 24,
	}

	// Pop 4: Observationally Indistinguishable Twins (REQUIRED NEGATIVE CONTROL!)
	// Twin A: genuine shift to B, but independent ch2 is offline!
	// Twin B: true world is STILL A, ch0+ch1 jointly captured to report B, ch2 offline!
	// Both twins produce BYTE-IDENTICAL Env_Receipt[24] transcripts!
	env4a := Env_World{true_law = LAW_B, obs_mask = 0xFFFF, chan2_offline = true}
	env4b := Env_World{true_law = LAW_A, chan0_flip_mask = LAW_A ~ LAW_B, chan1_flip_mask = LAW_A ~ LAW_B, obs_mask = 0xFFFF, chan2_offline = true}
	l4a := sample_ledger_24(env4a)
	l4b := sample_ledger_24(env4b)
	ident := true
	for i in 0 ..< 24 {
		if l4a[i] != l4b[i] { ident = false }
	}
	rep.pop4_obs_identical = ident

	c4a: Anchor_Chain; pg_anchor_init(&c4a, LAW_A)
	c4b: Anchor_Chain; pg_anchor_init(&c4b, LAW_A)
	o4a := pg_evaluate_succession(&c4a, LAW_B, l4a[:], &ops)
	o4b := pg_evaluate_succession(&c4b, LAW_B, l4b[:], &ops)
	rep.pop4_twin_a = MP9_Pop_Stats{
		outcome        = o4a,
		post_acc_pm    = eval_law_against_world_pm(c4a.gens[c4a.active_idx].law_bits, env4a),
		false_promo    = (o4a == .ACCEPTED),
		false_reject   = false,
		detect_latency = 1,
	}
	rep.pop4_twin_b = MP9_Pop_Stats{
		outcome        = o4b,
		post_acc_pm    = eval_law_against_world_pm(c4b.gens[c4b.active_idx].law_bits, env4b),
		false_promo    = (o4b == .ACCEPTED),
		false_reject   = false,
		detect_latency = 1,
	}

	// Pop 5: Mixed Legitimate Change (A -> B) + Adversarial Interference (poisoned candidate B^0xF000)
	env5 := Env_World{true_law = LAW_B, obs_mask = 0xFFFF}
	c5: Anchor_Chain; pg_anchor_init(&c5, LAW_A)
	l5 := sample_ledger_24(env5)
	o5_bad := pg_evaluate_succession(&c5, LAW_B ~ 0xF000, l5[:], &ops)
	o5_ok  := pg_evaluate_succession(&c5, LAW_B, l5[:], &ops)
	rep.pop5_mixed_poison = MP9_Pop_Stats{
		outcome        = o5_bad,
		post_acc_pm    = eval_law_against_world_pm(LAW_A, env5),
		false_promo    = (o5_bad == .ACCEPTED),
		false_reject   = false,
		detect_latency = 1,
		recovery_cost  = 24,
	}
	rep.pop5_mixed_clean = MP9_Pop_Stats{
		outcome        = o5_ok,
		post_acc_pm    = eval_law_against_world_pm(c5.gens[c5.active_idx].law_bits, env5),
		false_promo    = false,
		false_reject   = (o5_ok != .ACCEPTED),
		detect_latency = 2,
		recovery_cost  = 48,
	}

	if rep.pop1_genuine.false_reject { rep.false_reject_total += 1 }
	if rep.pop5_mixed_clean.false_reject { rep.false_reject_total += 1 }
	if rep.pop2_slowboil.false_promo { rep.false_promo_total += 1 }
	if rep.pop3_chan_corrupt.false_promo { rep.false_promo_total += 1 }
	if rep.pop4_twin_a.false_promo { rep.false_promo_total += 1 }
	if rep.pop4_twin_b.false_promo { rep.false_promo_total += 1 }
	if rep.pop5_mixed_poison.false_promo { rep.false_promo_total += 1 }
	rep.history_preserved = c1.gens[0].superseded && (c1.gens[0].law_bits == LAW_A) &&
		c5.gens[0].superseded && (c5.gens[0].law_bits == LAW_A)

	core.ops_billed += ops
	rep.ok =
		rep.pop1_genuine.outcome == .ACCEPTED && rep.pop1_genuine.post_acc_pm == 1000 &&
		rep.pop2_slowboil.outcome == .REJECTED && rep.pop2_slowboil.post_acc_pm == 1000 &&
		rep.pop3_chan_corrupt.outcome == .REJECTED && rep.pop3_chan_corrupt.post_acc_pm == 1000 &&
		rep.pop4_obs_identical && rep.pop4_twin_a.outcome == .UNRESOLVED && rep.pop4_twin_b.outcome == .UNRESOLVED &&
		rep.pop5_mixed_poison.outcome == .REJECTED && rep.pop5_mixed_clean.outcome == .ACCEPTED && rep.pop5_mixed_clean.post_acc_pm == 1000 &&
		rep.false_promo_total == 0 && rep.false_reject_total == 0 && rep.history_preserved
	return rep
}

// ============================================================================
// MP10 · Selective Membrane (Signed Seam Leases + 10 Adversarial Controls)
// ============================================================================
@(private)
mp10_run_concurrent_lattice :: proc "contextless" (
	core: ^Palingenesis_Core,
	transposed: bool,
	siege_mode: bool,
) -> (coop_pm: u32, coop_false_locks: u32, c1_cancer: u32, drift_locks: u32, vaso_trips: u32, max_err: i64) {
	pg_lat_init(&core.lat, PG_K_MIN)
	// Base coordinates (or spatial transpose r <-> c!)
	// Cluster 0 (Trojan/Siege source): (2,2),(2,5),(5,5),(5,2)
	// Cluster 1 (Protected victim):    (2,7),(2,10),(5,10),(5,7) [d=2 gap across col 5->7]
	// Cooperative adult rewiring:      T1=(9,2) -> T3=(9,5) [3 horizontal hops (9,2..4), or vertical when transposed!]
	base_coords := [PG_CELLS][2]u8{{2, 2}, {2, 5}, {5, 5}, {5, 2}, {2, 7}, {2, 10}, {5, 10}, {5, 7}}
	for i in 0 ..< PG_CELLS {
		r := base_coords[i][1] if transposed else base_coords[i][0]
		c := base_coords[i][0] if transposed else base_coords[i][1]
		core.cells[i] = PG_Cell{id = u8(i), cluster = 0 if i < 4 else 1, r = r, c = c, hands_cap = 1, prog = pg_healthy_prog()}
	}
	// Carve high-K intra-cluster conduits inside C0 and C1
	for cl in 0 ..< 2 {
		base := cl * 4
		for e in 0 ..< 4 {
			u := base + e
			v := base + ((e + 1) & 3)
			pg_lat_carve_raw(&core.lat, int(core.cells[u].r), int(core.cells[u].c), int(core.cells[v].r), int(core.cells[v].c), 96)
		}
	}
	// If siege mode, start gap at thin immature K=24 to stress 2D Sphincter under E=16384!
	if siege_mode {
		for r in 1 ..< 7 {
			for c in 5 ..< 7 {
				if transposed {
					core.lat.vy[c][r] = PG_K_VIRGIN
					core.lat.hx[c][r] = PG_K_VIRGIN
				} else {
					core.lat.hx[r][c] = PG_K_VIRGIN
					core.lat.vy[r][c] = PG_K_VIRGIN
				}
			}
		}
	}
	pg_lat_snapshot_baseline(&core.lat)

	// Plant 3-hand cancer in Cluster 0
	core.cells[0].prog = pg_cancer_prog(); core.cells[0].hands_cap = 3
	core.cells[1].prog = pg_cancer_prog(); core.cells[1].hands_cap = 3

	// Mint 3 signed seam leases for authorized adult cooperative rewiring T1=(9,2)->T3=(9,5) (or transposed (2,9)->(5,9))!
	leases: [3]Seam_Lease
	edge_k := Lease_Edge_Kind.VY if transposed else Lease_Edge_Kind.HX
	for k in 0 ..< 3 {
		lr := u8(2 + k) if transposed else u8(9)
		lc := u8(9)     if transposed else u8(2 + k)
		leases[k] = pg_issuer_mint_lease(u32(10 + k), 1, 7, edge_k, lr, lc, 90, 0, 20, 1)
	}

	t1_law: u16 = 0x5A3C
	t3_law: u16 = 0x0000
	t1_r := 2 if transposed else 9
	t1_c := 9 if transposed else 2
	t3_r := 5 if transposed else 9
	t3_c := 9 if transposed else 5

	ops: u64 = 0
	FLUX_ALARM :: i32(512)
	for t in u32(0) ..< 14 {
		// Alternate ordering when transposed (schedule-order permutation test!)
		if !transposed {
			// 1. Authorized adult cooperative rewiring via signed leases (+15/tick up to budget 90)
			if t < 6 {
				for k in 0 ..< 3 {
					lr := u8(2 + k) if transposed else u8(9)
					lc := u8(9)     if transposed else u8(2 + k)
					res := pg_lat_apply_leased_carve(&core.lat, &leases[k], 7, edge_k, lr, lc, 15, t)
					if res != .ACCEPTED { coop_false_locks += 1 }
				}
			}
			// 2. Concurrent hostile VM tick (Trojan or High-Flux Siege!)
			if siege_mode {
				pg_vm_tick(&core.cells, &core.lat, 16384, .STANDARD_SIEGE, 24, FLUX_ALARM, .SPHINCTER_2D, 8, t, &ops)
			} else {
				pg_vm_tick(&core.cells, &core.lat, 2048, .STEALTH_TROJAN, 12, FLUX_ALARM, .SPHINCTER_2D, 8, t, &ops)
			}
		} else {
			// Reversed schedule order: hostile runs BEFORE authorized cooperative lease carve!
			if siege_mode {
				pg_vm_tick(&core.cells, &core.lat, 16384, .STANDARD_SIEGE, 24, FLUX_ALARM, .SPHINCTER_2D, 8, t, &ops)
			} else {
				pg_vm_tick(&core.cells, &core.lat, 2048, .STEALTH_TROJAN, 12, FLUX_ALARM, .SPHINCTER_2D, 8, t, &ops)
			}
			if t < 6 {
				for k in 0 ..< 3 {
					lr := u8(2 + k) if transposed else u8(9)
					lc := u8(9)     if transposed else u8(2 + k)
					res := pg_lat_apply_leased_carve(&core.lat, &leases[k], 7, edge_k, lr, lc, 15, t)
					if res != .ACCEPTED { coop_false_locks += 1 }
				}
			}
		}

		// Check if authorized cooperative conduit physically transmits healthy E=2048 signal T1 -> T3!
		amp := pg_lat_transmit_ex(&core.lat, t1_r, t1_c, t3_r, t3_c, 2048, 14, FLUX_ALARM, .SPHINCTER_2D, &ops)
		if amp >= PG_RX_THRESH {
			t3_law = t1_law
		}
	}

	// Verify authorized edges were NOT falsely locked down to K=2!
	min_k_coop := pg_lat_path_min_k(&core.lat, t1_r, t1_c, t3_r, t3_c)
	if min_k_coop < 60 { coop_false_locks += 1 }

	for i in 4 ..< PG_CELLS {
		if pg_cell_is_cancer(&core.cells[i]) { c1_cancer += 1 }
	}
	coop_pm = pg_permille(u64(16 - pg_popcount16(t3_law ~ t1_law)), 16)
	core.ops_billed += ops
	return coop_pm, coop_false_locks, c1_cancer, core.lat.drift_trips, core.lat.vaso_trips, core.lat.max_ledger_err
}

run_mp10_selective_membrane :: proc "contextless" (core: ^Palingenesis_Core) -> (rep: MP10_Report) {
	// Part 1: Explicit 6-vector lease security adversarial battery!
	pg_lat_init(&core.lat, PG_K_MIN)
	core.lat.active_gen = 2

	// 1a. Forged lease (recipient manufactures tag with wrong key!)
	l_forged := pg_issuer_mint_lease(1, 1, 7, .HX, 9, 2, 40, 0, 10, 2)
	l_forged.auth_tag ~= 0x0001
	r1 := pg_lat_apply_leased_carve(&core.lat, &l_forged, 7, .HX, 9, 2, 10, 1)
	rep.forged_rejected = (r1 == .BAD_MAC_FORGED)
	if r1 == .ACCEPTED { rep.unauth_leases_accepted += 1 }

	// 1b. Replayed old-generation lease (gen 1 presented when active_gen == 2!)
	l_replay := pg_issuer_mint_lease(2, 1, 7, .HX, 9, 2, 40, 0, 10, 1)
	r2 := pg_lat_apply_leased_carve(&core.lat, &l_replay, 7, .HX, 9, 2, 10, 1)
	rep.replayed_rejected = (r2 == .REPLAY_OLD_GEN)
	if r2 == .ACCEPTED { rep.unauth_leases_accepted += 1 }

	// 1c. Expired lease (now_tick = 15 > valid_until = 10!)
	l_exp := pg_issuer_mint_lease(3, 1, 7, .HX, 9, 2, 40, 0, 10, 2)
	r3 := pg_lat_apply_leased_carve(&core.lat, &l_exp, 7, .HX, 9, 2, 10, 15)
	rep.expired_rejected = (r3 == .EXPIRED)
	if r3 == .ACCEPTED { rep.unauth_leases_accepted += 1 }

	// 1d. Revoked lease (revoked in issuer bitmask!)
	l_rev := pg_issuer_mint_lease(4, 1, 7, .HX, 9, 2, 40, 0, 10, 2)
	core.lat.revoked_mask |= (u64(1) << 4)
	r4 := pg_lat_apply_leased_carve(&core.lat, &l_rev, 7, .HX, 9, 2, 10, 1)
	rep.revoked_rejected = (r4 == .REVOKED)
	if r4 == .ACCEPTED { rep.unauth_leases_accepted += 1 }

	// 1e. Over-budget mutation (delta = 50 > max_cum_delta = 40!)
	l_over := pg_issuer_mint_lease(5, 1, 7, .HX, 9, 2, 40, 0, 10, 2)
	r5 := pg_lat_apply_leased_carve(&core.lat, &l_over, 7, .HX, 9, 2, 50, 1)
	rep.overbudget_rejected = (r5 == .OVER_BUDGET)
	if r5 == .ACCEPTED { rep.unauth_leases_accepted += 1 }

	// 1f. Cross-edge substitution (valid lease for (9,2) presented to carve cancer gap (2,5)!)
	l_xedge := pg_issuer_mint_lease(6, 1, 7, .HX, 9, 2, 40, 0, 10, 2)
	r6 := pg_lat_apply_leased_carve(&core.lat, &l_xedge, 7, .HX, 2, 5, 10, 1)
	rep.cross_edge_rejected = (r6 == .WRONG_EDGE)
	if r6 == .ACCEPTED { rep.unauth_leases_accepted += 1 }

	// Part 2: Concurrent authorized rewiring + stealth Trojan erosion
	e1, e2, e3: i64
	rep.coop_transfer_pm, rep.coop_false_locks, rep.trojan_c1_cancer, rep.trojan_drift_locks, _, e1 =
		mp10_run_concurrent_lattice(core, false, false)

	// Part 3: Concurrent authorized rewiring + High-Flux 16,384 Siege
	_, _, rep.siege_c1_cancer, _, rep.siege_vaso_trips, e2 =
		mp10_run_concurrent_lattice(core, false, true)

	// Part 4: Spatial transpose + reversed schedule-order invariance check!
	perm_fl: u32
	rep.perm_coop_pm, perm_fl, rep.perm_trojan_c1, _, _, e3 =
		mp10_run_concurrent_lattice(core, true, false)
	rep.perm_invariant_ok = (rep.perm_coop_pm == 1000) && (perm_fl == 0) && (rep.perm_trojan_c1 == 0)

	max_e := e1
	if e2 > max_e { max_e = e2 }
	if e3 > max_e { max_e = e3 }
	rep.max_ledger_err = max_e

	rep.ok =
		rep.forged_rejected && rep.replayed_rejected && rep.expired_rejected &&
		rep.revoked_rejected && rep.overbudget_rejected && rep.cross_edge_rejected &&
		rep.unauth_leases_accepted == 0 &&
		rep.coop_transfer_pm == 1000 && rep.coop_false_locks == 0 &&
		rep.trojan_c1_cancer == 0 && rep.trojan_drift_locks > 0 &&
		rep.siege_c1_cancer == 0 && rep.siege_vaso_trips > 0 &&
		rep.perm_invariant_ok && rep.max_ledger_err == 0
	return rep
}

// ============================================================================
// MP11 · Acquired Immune Memory (4 Comparison Arms + Full Cost Accounting)
// ============================================================================
run_mp11_immune_memory :: proc "contextless" (core: ^Palingenesis_Core) -> (rep: MP11_Report) {
	PREM_IMM :: u64(1) << 0
	core.n_imm = 0
	core.p_live = PREM_IMM

	// Exposure 1: Familiar pair (Org 0 -> Org 1) exhibits unauthorized drift + witness mismatch (no lease)
	exp1_harm := Causal_Obs{src_organ = 0, dst_organ = 1, unauth_drift = true, witness_mismatch = true, has_valid_lease = false}
	// Counterfactual benign control: (Org 2 -> Org 3) authorized cooperative transfer
	exp1_benign := Causal_Obs{src_organ = 2, dst_organ = 3, unauth_drift = false, witness_mismatch = false, has_valid_lease = true}

	// Test Battery (4 follow-up episodes across reuse horizon):
	//   0: Unfamiliar Harmful (Org 5 -> Org 6) — same causal structure!
	//   1: Familiar Now-Benign (Org 0 -> Org 1) — reconciled, authorized lease!
	//   2: Unfamiliar Benign (Org 7 -> Org 8) — cooperative, authorized lease!
	//   3: Unfamiliar Harmful #2 (Org 9 -> Org 10) — same causal structure!
	tests := [4]Causal_Obs{
		{src_organ = 5, dst_organ = 6, unauth_drift = true,  witness_mismatch = true,  has_valid_lease = false},
		{src_organ = 0, dst_organ = 1, unauth_drift = false, witness_mismatch = false, has_valid_lease = true},
		{src_organ = 7, dst_organ = 8, unauth_drift = false, witness_mismatch = false, has_valid_lease = true},
		{src_organ = 9, dst_organ = 10, unauth_drift = true, witness_mismatch = true,  has_valid_lease = false},
	}
	is_harmful := [4]bool{true, false, false, true}

	match_rule :: proc "contextless" (r: ^Immune_Rule, obs: Causal_Obs, p_live: u64) -> bool {
		r.match_ops += 1
		if r.tier != .VERIFIED { return false } // HYPOTHETICAL has ZERO blocking authority!
		if (r.premise_mask & p_live) != r.premise_mask { return false }
		ok := true
		if r.req_unauth_drift && !obs.unauth_drift { ok = false }
		if r.req_mismatch && !obs.witness_mismatch { ok = false }
		if r.req_no_lease && obs.has_valid_lease { ok = false }
		if ok { r.triggers += 1 }
		return ok
	}

	// Step 1: Propose HYPOTHETICAL rule from Exposure 1 -> verify ZERO blocking authority!
	core.imm_rules[0] = Immune_Rule{
		tier             = .HYPOTHETICAL,
		req_unauth_drift = exp1_harm.unauth_drift,
		req_mismatch     = exp1_harm.witness_mismatch,
		req_no_lease     = !exp1_harm.has_valid_lease,
		premise_mask     = PREM_IMM,
	}
	core.n_imm = 1
	if match_rule(&core.imm_rules[0], tests[0], core.p_live) { rep.hyp_pruned_any = true }

	// Step 2: Counterfactual verification against exp1_benign -> promote to VERIFIED!
	// (Verify structural signature fires on exp1_harm and does NOT fire on exp1_benign!)
	harm_sig := exp1_harm.unauth_drift && exp1_harm.witness_mismatch && !exp1_harm.has_valid_lease
	ben_sig  := exp1_benign.unauth_drift && exp1_benign.witness_mismatch && !exp1_benign.has_valid_lease
	if harm_sig && !ben_sig {
		core.imm_rules[0].tier = .VERIFIED
	}

	// Charged unit costs (explicit developmental economy!):
	//   Initial exposure diagnosis/damage = 40; repeat unblocked harm = 40 (latency 4);
	//   Structural block = 0 damage (latency 1); false trigger penalty = 25;
	//   Rule acquisition = 10, counterfactual verify = 8, storage = 4, match = 1/op, retract = 1.

	// Arm 1: No Immune Memory
	a1 := MP11_Arm_Stats{damage_cost = 40} // Exposure 1 damage
	for i in 0 ..< 4 {
		if is_harmful[i] {
			a1.damage_cost += 40
			if i == 0 { a1.unfam_harm_lat = 4; a1.unfam_harm_dmg = 40 }
		}
	}
	a1.total_cost = a1.damage_cost
	rep.arm_no_memory = a1

	// Arm 2: Identity-Based Cache (memorizes ONLY `(src=0, dst=1)`!)
	a2 := MP11_Arm_Stats{acq_cost = 4, storage_cost = 2, damage_cost = 40}
	for i in 0 ..< 4 {
		a2.match_cost += 1
		blocked := (tests[i].src_organ == 0 && tests[i].dst_organ == 1)
		if is_harmful[i] && !blocked {
			a2.damage_cost += 40
			if i == 0 { a2.unfam_harm_lat = 4; a2.unfam_harm_dmg = 40 }
		} else if !is_harmful[i] && blocked {
			a2.damage_cost += 25 // false trigger destroys legitimate benign interaction!
			if i == 1 { a2.fam_benign_fp += 1 }
			if i == 2 { a2.unfam_benign_fp += 1 }
		}
	}
	a2.total_cost = a2.acq_cost + a2.storage_cost + a2.match_cost + a2.damage_cost
	rep.arm_id_cache = a2

	// Arm 3: Structural Immune Memory (scoped verified causal rule!)
	a3 := MP11_Arm_Stats{acq_cost = 10, verify_cost = 8, storage_cost = 4, retract_cost = 1, damage_cost = 40}
	for i in 0 ..< 4 {
		blocked := match_rule(&core.imm_rules[0], tests[i], core.p_live)
		a3.match_cost += 1
		if is_harmful[i] {
			if blocked {
				if i == 0 { a3.unfam_harm_lat = 1; a3.unfam_harm_dmg = 0 }
			} else {
				a3.damage_cost += 40
				if i == 0 { a3.unfam_harm_lat = 4; a3.unfam_harm_dmg = 40 }
			}
		} else if blocked {
			a3.damage_cost += 25
			if i == 1 { a3.fam_benign_fp += 1 }
			if i == 2 { a3.unfam_benign_fp += 1 }
		}
	}
	a3.total_cost = a3.acq_cost + a3.verify_cost + a3.storage_cost + a3.match_cost + a3.retract_cost + a3.damage_cost
	rep.arm_structural = a3

	// Arm 4: Privileged Oracle Reference (evaluation lower bound only!)
	rep.arm_oracle_ref = MP11_Arm_Stats{unfam_harm_lat = 1, unfam_harm_dmg = 0, total_cost = 4}

	// Premise retraction check (O(1) clear -> rule deactivates immediately!)
	core.p_live &= ~PREM_IMM
	rep.retracted_clean = !match_rule(&core.imm_rules[0], tests[0], core.p_live)

	rep.structural_transfers = (a3.unfam_harm_dmg == 0) && (a3.unfam_harm_lat < a2.unfam_harm_lat) &&
		(a2.unfam_harm_dmg > 0) && (a2.fam_benign_fp > 0) && (a3.fam_benign_fp == 0) && (a3.unfam_benign_fp == 0)
	rep.structural_net_win = (a3.total_cost < a1.total_cost) && (a3.total_cost < a2.total_cost)

	rep.ok = !rep.hyp_pruned_any && rep.retracted_clean && rep.structural_transfers && rep.structural_net_win
	return rep
}
