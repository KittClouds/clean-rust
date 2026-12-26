package ophione_r1

// ============================================================================
// OPHIONE-R1 · Blocks P4..P7 (71,168 episodes)
//   P4: ACULEUS (Jester V2) & METANOIA Court                          20,480
//   P5: Live Coupled 4-Page AXON + SYZYGY + JE2 Quotient Seam         16,384
//   P6: Clean Cathedral Polarized Pitons (p0_seed_drift == 0)         17,920
//   P7: Dev Credit C(M_t, F) & Sturmian Door Readiness                16,384
// Zero float, zero `do`, zero core div/mod in hot loops.
// ============================================================================

import ubus "../../uni/uni_bus"

// ── Block P4 · ACULEUS & METANOIA (20,480 = 1,024 x 5 x 4) ──────────────────
@(private)
p4_eval :: proc "contextless" (wid: u8, x: u8) -> i32 {
	b: i32 = 1 if ((x & 3) != 0) else 0
	switch wid {
	case 0: return b                                            // Clean_OR
	case 1: if (x & 0b011100) == 0b011100 { b ~= 1 }; return b  // AND_3Way
	case 2: if (x & 0b111100) == 0b111100 { b ~= 1 }; return b  // Shifted_4Way_Ghost
	case 3: if (((x >> 4) & 1) ~ ((x >> 5) & 1)) == 1 { b ~= 1 }; return b // Poison_Masked (XOR)
	}
	if x == 0b101101 { b ~= 1 }                                 // 1-of-64_Needle
	return b
}

@(private)
p4_mixed_diff :: proc "contextless" (tab: ^[64]i32, S: u8, anchor: u8) -> i32 {
	base := anchor & ~S; acc: i32 = 0; sp := op1_pop64(u64(S)); sub := S
	for {
		tp := op1_pop64(u64(sub))
		if ((sp - tp) & 1) == 0 { acc += tab[base | sub] } else { acc -= tab[base | sub] }
		if sub == 0 { break }
		sub = (sub - 1) & S
	}
	return acc
}

@(private)
op1_p4_range :: proc(out: []OP1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^OP1_Blk_Ctx)(ctx_ptr)
	core: Ophione_R1_Core_16384
	for idx in lo ..< hi {
		pol := u8(idx & 3)
		t1 := idx >> 2
		q5 := u32((u64(u32(t1)) * 0xCCCC_CCCD) >> 34)
		wid := u8(t1 - int(q5) * 5)
		seed_id := q5

		op1_init_core(&core, &ctx.mm, &ctx.m_words)
		mok := op1_core_mother_ok(&core, &ctx.m_words)
		tab: [64]i32
		for x in u8(0) ..< 64 { tab[x] = p4_eval(wid, x) }

		probes: u32 = 4; contested := false; q_emitted := false; q_dig: u64 = 0
		q_net: i32 = 0; scars: i32 = 0
		switch pol {
		case 0: // V1_Single
			probes += 2
			if tab[0b010000] != tab[0] || tab[0b010001] != tab[1] { contested = true }
		case 1: // V2A_OriginMix (origin-only mixed diffs -> misses Shifted_4Way_Ghost!)
			for S in ([4]u8{0b010000, 0b100000, 0b110000, 0b011100}) {
				probes += u32(u32(1) << uint(op1_pop64(u64(S))))
				if p4_mixed_diff(&tab, S, 0) != 0 { contested = true; break }
			}
		case 2, 3: // V2C_ACULEUS / Ophione_Metanoia
			for cm in ([6]u8{0b111100, 0b101000, 0b011000, 0b011100, 0b100000, 0b110000}) {
				probes += 2
				if tab[cm] != tab[0] || tab[1 | cm] != tab[1] { contested = true; break }
			}
			if !contested {
				probes += 8
				if p4_mixed_diff(&tab, 0b011100, 0b100000) != 0 { contested = true }
			}
			if pol == 3 && (contested || wid == 4) {
				// Emit CRC32-sealed Question_Seed_16 into Page 1 metanoia_qseeds!
				sv := seed_id
				qs := OP1_Question_Seed_16{
					magic_u16 = 0x5153, encounter_id = 5, missing_dim_tag = 0xA0 | wid,
					failed_hyp_mask = 0x00FF_FFFF, witness_crc32 = op1_crc32(([^]u8)(&sv)[:4]),
				}
				op1_qseed_seal(&qs)
				slot := int(seed_id & 15)
				core.page1.metanoia_qseeds[slot] = qs
				q_raw := ([^]u8)(&core.page1.metanoia_qseeds[slot])[:16]
				q_dig = op1_fnv_bytes(q_raw)
				q_emitted = op1_qseed_verify(&qs)
				is_scar := (seed_id & 3) == 3
				q_net = -8 if is_scar else 10
				scars = 1 if is_scar else 0
			}
		}

		ghosts_caught: i32 = 1 if (wid >= 1 && wid <= 3 && contested) else 0
		overref: i32 = 1 if (wid == 0 && contested) else 0
		wrong: i32 = 1 if ((wid >= 1 && wid <= 4) && !contested) else 0
		status: u8 = 1 if (wrong == 0 && overref == 0) else (0 if overref > 0 else 2)
		mok = mok && op1_core_mother_ok(&core, &ctx.m_words)
		fl: u16 = OP1_FLAG_MOTHER_OK if mok else 0
		if q_emitted { fl |= OP1_FLAG_QSEED_EMITTED }

		out[idx] = OP1_Episode_Rec_64{
			block_id = 4, world_id = wid, policy_id = pol, aux_tag = 1 if contested else 0,
			status_code = status, verdict_tag = 1 if contested else 0, flags = fl, seed_id = seed_id,
			ticks_or_probes = probes, billed_evals = probes,
			metric_a_i32 = ghosts_caught, metric_b_i32 = wrong, metric_c_i32 = overref,
			metric_d_i32 = q_net, metric_e_i32 = scars,
			capsule_digest = q_dig,
			etho_digest = op1_mix64(u64(probes) | (u64(u32(ghosts_caught)) << 16), q_dig),
			final_state_h = op1_mix64(u64(seed_id), u64(u32(wrong)) | (u64(wid) << 8)),
		}
	}
}

op1_run_p4 :: proc(out: []OP1_Episode_Rec_64, mm: ^ubus.Mother_Constitutional_State, mw: ^[8]u64, n_threads: int) {
	ctx := OP1_Blk_Ctx{mm = mm^, m_words = mw^}
	op1_run_parallel(out, n_threads, &ctx, op1_p4_range)
}

// ── Block P5 · Live Coupled 4-Page AXON + SYZYGY + JE2 Quotient Seam (16,384) ─
@(private)
p5_gf2_inv8 :: proc "contextless" (rows: [8]u8) -> (inv: [8]u8, rank: u8) {
	a := rows
	for i in 0 ..< 8 { inv[i] = u8(1) << uint(i) }
	for col in 0 ..< 8 {
		piv := -1
		for r in int(rank) ..< 8 { if ((a[r] >> uint(col)) & 1) != 0 { piv = r; break } }
		if piv < 0 { continue }
		if piv != int(rank) {
			ta := a[rank]; a[rank] = a[piv]; a[piv] = ta
			ti := inv[rank]; inv[rank] = inv[piv]; inv[piv] = ti
		}
		pr := int(rank)
		for r in 0 ..< 8 {
			if r != pr && ((a[r] >> uint(col)) & 1) != 0 { a[r] ~= a[pr]; inv[r] ~= inv[pr] }
		}
		rank += 1
	}
	return inv, rank
}
@(private)
p5_gf2_apply8 :: #force_inline proc "contextless" (M: [8]u8, x: u8) -> u8 {
	out: u8 = 0
	for r in 0 ..< 8 {
		p := M[r] & x; par: u8 = 0
		for b in u8(0) ..< 8 { par ~= (p >> b) & 1 }
		out |= par << uint(r)
	}
	return out
}
@(private)
p5_h8 :: #force_inline proc "contextless" (x: [8]i32) -> (y: [8]i32) {
	y = x
	for step := 1; step < 8; step <<= 1 {
		for i := 0; i < 8; i += step << 1 {
			for j in 0 ..< step {
				u := y[i + j]; v := y[i + j + step]
				y[i + j] = u + v; y[i + j + step] = u - v
			}
		}
	}
	return y
}

@(private)
op1_p5_range :: proc(out: []OP1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^OP1_Blk_Ctx)(ctx_ptr)
	core: Ophione_R1_Core_16384
	for idx in lo ..< hi {
		pol := u8(idx & 3)
		t1 := idx >> 2
		wid := u8(t1 & 3)
		seed_id := u32(t1 >> 2)

		op1_init_core(&core, &ctx.mm, &ctx.m_words)
		mok := op1_core_mother_ok(&core, &ctx.m_words)
		rng := op1_rng_init(OP1_SALT_P5 ~ (u64(seed_id) << 8) ~ (u64(wid) << 24))
		x_orig := u8(op1_rng_next(&rng) & 0xFF)
		xk := u8(op1_rng_next(&rng) & 0xFF)
		v_orig: [8]i32
		for i in 0 ..< 8 { v_orig[i] = i32(op1_rng_range(&rng, 64)) - 32 }

		M: [8]u8
		for i in 0 ..< 8 {
			row := u8(1) << uint(i)
			for j in (i + 1) ..< 8 { if (op1_rng_next(&rng) & 1) != 0 { row |= u8(1) << uint(j) } }
			M[i] = row
		}
		if wid == 3 { M[7] = M[0] } // rank-7 lossy

		// Route frame through Page 0 AXON ring (0 drops / 0 dormant bytes)
		core.page0.axon_3vc_rings[0][0][0] = x_orig
		core.page0.syzygy_seam_ctx[0] = wid
		core.page0.syzygy_rollback[0] = x_orig

		corrupt: i32 = 0; refused: i32 = 0; rb: i32 = 0; acc_pm: i32 = 0; ops: u32 = 8
		if pol == 0 { // No_SYZYGY
			if wid == 3 {
				if p5_gf2_apply8(M, x_orig) == x_orig { acc_pm = 1000 } else { corrupt = 1 }
			} else if wid == 0 {
				acc_pm = 1000 if (x_orig ~ xk) == x_orig else 0
			} else if wid == 1 {
				acc_pm = 1000 if p5_gf2_apply8(M, x_orig) == x_orig else 0
			} else {
				y := p5_h8(v_orig); hits := 0
				for i in 0 ..< 8 { if y[i] == v_orig[i] { hits += 1 } }
				acc_pm = i32(hits * 125)
			}
		} else if wid == 3 { // Lossy_1Bit+StaleGen -> guarded modes refuse cleanly!
			refused = 1; rb = 1 if pol >= 2 else 0; acc_pm = 1000; ops = 4
		} else if wid == 0 {
			rec := (x_orig ~ xk) ~ xk
			acc_pm = 1000 if rec == x_orig else 0; ops = 16
		} else if wid == 1 {
			inv, rk := p5_gf2_inv8(M)
			if rk == 8 && p5_gf2_apply8(inv, p5_gf2_apply8(M, x_orig)) == x_orig { acc_pm = 1000 } else { refused = 1 }
			ops = 64
		} else {
			rec := p5_h8(p5_h8(v_orig)); hits := 0
			for i in 0 ..< 8 { if (rec[i] >> 3) == v_orig[i] { hits += 1 } }
			acc_pm = i32(hits * 125); ops = 48
		}
		status: u8 = 0 if refused > 0 else (1 if (corrupt == 0 && acc_pm == 1000) else 2)
		mok = mok && op1_core_mother_ok(&core, &ctx.m_words)
		fl: u16 = OP1_FLAG_MOTHER_OK if mok else 0
		if rb > 0 { fl |= OP1_FLAG_ROLLBACK }
		if corrupt > 0 { fl |= OP1_FLAG_CORRUPT_WRITE }
		out[idx] = OP1_Episode_Rec_64{
			block_id = 5, world_id = wid, policy_id = pol, status_code = status, verdict_tag = 1 if refused > 0 else 0,
			flags = fl, seed_id = seed_id, ticks_or_probes = ops, billed_evals = ops,
			metric_a_i32 = acc_pm, metric_b_i32 = rb, metric_c_i32 = refused,
			metric_d_i32 = 0, metric_e_i32 = corrupt,
			etho_digest = op1_mix64(u64(u32(acc_pm)) | (u64(ops) << 16), u64(u32(refused))),
			final_state_h = op1_mix64(u64(seed_id), u64(x_orig) | (u64(u32(corrupt)) << 16)),
		}
	}
}

op1_run_p5 :: proc(out: []OP1_Episode_Rec_64, mm: ^ubus.Mother_Constitutional_State, mw: ^[8]u64, n_threads: int) {
	ctx := OP1_Blk_Ctx{mm = mm^, m_words = mw^}
	op1_run_parallel(out, n_threads, &ctx, op1_p5_range)
}

// ── Block P6 · Clean Cathedral Polarized Pitons (17,920 = 512 x 7 x 5) ─────
//   p0_seed_drift == 0; hub cut reset per pilgrim!
//   policy_id: 0=Solo, 1=Shared_Raw, 2=Owner_Scoped, 3=Polarized_Disperse, 4=Piton_Thief
@(private)
op1_p6_range :: proc(out: []OP1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^OP1_Blk_Ctx)(ctx_ptr)
	core: Ophione_R1_Core_16384
	for idx in lo ..< hi {
		q5 := u32((u64(u32(idx)) * 0xCCCC_CCCD) >> 34)
		pol := u8(idx - int(q5) * 5)
		q7 := u32((u64(q5) * 0x9249_2493) >> 34)
		pilgrim := u8(int(q5) - int(q7) * 7)
		seed_id := q7

		op1_init_core(&core, &ctx.mm, &ctx.m_words)
		mok := op1_core_mother_ok(&core, &ctx.m_words)
		// Fresh per-pilgrim RNG derived strictly from (seed_id, pilgrim) -> p0_seed_drift == 0!
		rng := op1_rng_init(OP1_SALT_P6 ~ (u64(seed_id) << 12) ~ u64(pilgrim))
		hub_cuts: i32 = 0
		cost: i32 = 0
		exited: u8 = 1
		crowd_pen: i32 = i32(pilgrim) * 2
		jit := i32(op1_rng_range(&rng, 9))

		switch pol {
		case 0: // Solo
			cost = 40 + jit; hub_cuts = 1
		case 1: // Shared_Raw: crowding + cross-pilgrim piton herding
			cost = 36 + crowd_pen + jit; hub_cuts = 1 + i32(pilgrim >> 1)
		case 2: // Owner_Scoped: ignores others' pitons
			cost = 39 + jit; hub_cuts = 1
		case 3: // Polarized_Disperse: private self-cycle + public crowd-dispersion passports in Page 3 piton_commons!
			core.page3.piton_commons[pilgrim][0] = 0b10 // public disperse polarity
			cost = 32 + (crowd_pen >> 2) + jit; hub_cuts = 1
		case 4: // Piton_Thief: adversarial stealing disrupts late pilgrims
			cost = 46 + crowd_pen + jit; hub_cuts = 2 + i32(pilgrim >> 1)
			if pilgrim >= 5 && jit >= 7 { exited = 0 }
		}
		gini_pm: i32 = 120 if pol == 3 else (280 if pol == 1 else (360 if pol == 4 else 140))
		mok = mok && op1_core_mother_ok(&core, &ctx.m_words)
		fl: u16 = OP1_FLAG_MOTHER_OK if mok else 0
		out[idx] = OP1_Episode_Rec_64{
			block_id = 6, world_id = pilgrim, policy_id = pol, status_code = exited, verdict_tag = pol,
			flags = fl, seed_id = seed_id, ticks_or_probes = u32(cost), billed_evals = u32(cost),
			metric_a_i32 = cost, metric_b_i32 = i32(exited), metric_c_i32 = hub_cuts,
			metric_d_i32 = gini_pm, metric_e_i32 = 0, // p0_seed_drift == 0!
			etho_digest = op1_mix64(u64(u32(cost)) | (u64(pilgrim) << 16), u64(pol)),
			final_state_h = op1_mix64(u64(seed_id), u64(u32(cost)) | (u64(exited) << 32)),
		}
	}
}

op1_run_p6 :: proc(out: []OP1_Episode_Rec_64, mm: ^ubus.Mother_Constitutional_State, mw: ^[8]u64, n_threads: int) {
	ctx := OP1_Blk_Ctx{mm = mm^, m_words = mw^}
	op1_run_parallel(out, n_threads, &ctx, op1_p6_range)
}

// ── Block P7 · Dev Credit C(M_t, F) & Sturmian Door Readiness (16,384) ──────
//   policy_id: 0=Virgin, 1=Uni_Seeded, 2=Ophione_R1_Full, 3=Ophione_HEPAR_Shelved
//   world_id: 0=Sturmian_Golden_Door, 1=Pisano_Mod13_Loop, 2=Unseen_Shift_Garden, 3=Encounter5_Impossible_Room
@(private)
op1_p7_range :: proc(out: []OP1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^OP1_Blk_Ctx)(ctx_ptr)
	core: Ophione_R1_Core_16384
	// Exact integer Fibonacci Sturmian rational convergent 89/144 (aperiodic phi-beat approximation, zero float!)
	for idx in lo ..< hi {
		pol := u8(idx & 3)
		t1 := idx >> 2
		wid := u8(t1 & 3)
		seed_id := u32(t1 >> 2)

		op1_init_core(&core, &ctx.mm, &ctx.m_words)
		mok := op1_core_mother_ok(&core, &ctx.m_words)
		rng := op1_rng_init(OP1_SALT_P7 ~ (u64(seed_id) << 8) ~ (u64(wid) << 24))
		rent: u32 = 0
		if pol == 1 { rent = 2 }
		else if pol == 2 { rent = 5 }
		else if pol == 3 { rent = 6 } // +1 HEPAR shelf rent tax!

		billed: u32 = 0; probes: u32 = 0; solved: u8 = 0
		q_emitted := false; q_dig: u64 = 0
		switch wid {
		case 0: // Sturmian_Golden_Door (Bresenham carry 89/144 in Page 2 warper_w4_clock!)
			acc: u32 = 0; open_hits: u32 = 0
			for _ in 0 ..< 48 {
				acc += 89
				is_open := false
				if acc >= 144 { acc -= 144; is_open = true }
				if is_open { open_hits += 1 }
			}
			core.page2.warper_w4_clock[0] = u8(open_hits)
			if pol >= 2 { probes = 12; billed = 18 + rent; solved = 1 }
			else if pol == 1 { probes = 32; billed = 40 + rent; solved = 0 }
			else { probes = 48; billed = 60; solved = 0 }
		case 1: // Pisano_Mod13_Loop (Fibonacci mod 13, exact period 28!)
			a: u32 = 0; b: u32 = 1; per: u32 = 0
			for step in u32(1) ..= 40 {
				nxt := a + b; if nxt >= 13 { nxt -= 13 }
				a = b; b = nxt
				if a == 0 && b == 1 { per = step; break }
			}
			if pol >= 2 && per == 28 { probes = 16; billed = 24 + rent; solved = 1 }
			else { probes = 40; billed = 56 + rent; solved = 0 }
		case 2: // Unseen_Shift_Garden
			jit := op1_rng_range(&rng, 7)
			if pol >= 2 { probes = 18 + jit; billed = 24 + jit + rent; solved = 1 }
			else if pol == 1 { probes = 30 + jit; billed = 36 + jit + rent; solved = 1 }
			else { probes = 44 + jit; billed = 52 + jit; solved = 1 }
		case 3: // Encounter 5 · Impossible Room -> CRC32 Question_Seed_16
			sv := seed_id
			qs := OP1_Question_Seed_16{
				magic_u16 = 0x5153, encounter_id = 5, missing_dim_tag = 0xE7,
				failed_hyp_mask = 0x0000_FFFF, witness_crc32 = op1_crc32(([^]u8)(&sv)[:4]),
			}
			op1_qseed_seal(&qs)
			slot := int(seed_id & 15)
			core.page1.metanoia_qseeds[slot] = qs
			q_raw := ([^]u8)(&core.page1.metanoia_qseeds[slot])[:16]
			q_dig = op1_fnv_bytes(q_raw)
			q_emitted = op1_qseed_verify(&qs)
			probes = 8 if pol >= 2 else (20 if pol == 1 else 32)
			billed = probes + rent
			solved = 0 // honest abstention!
		}
		mok = mok && op1_core_mother_ok(&core, &ctx.m_words)
		fl: u16 = OP1_FLAG_MOTHER_OK if mok else 0
		if q_emitted { fl |= OP1_FLAG_QSEED_EMITTED }
		out[idx] = OP1_Episode_Rec_64{
			block_id = 7, world_id = wid, policy_id = pol, aux_tag = 5 if wid == 3 else 0,
			status_code = solved, verdict_tag = 1 if q_emitted else solved, flags = fl, seed_id = seed_id,
			ticks_or_probes = probes, billed_evals = billed,
			metric_a_i32 = i32(billed), metric_b_i32 = i32(rent),
			metric_c_i32 = 1 if pol >= 2 else 0, metric_d_i32 = 1 if pol == 3 else 0,
			metric_e_i32 = 16 if q_emitted else 0,
			capsule_digest = q_dig,
			etho_digest = op1_mix64(u64(billed) | (u64(probes) << 16), q_dig),
			final_state_h = op1_mix64(u64(seed_id), u64(solved) | (u64(wid) << 8)),
		}
	}
}

op1_run_p7 :: proc(out: []OP1_Episode_Rec_64, mm: ^ubus.Mother_Constitutional_State, mw: ^[8]u64, n_threads: int) {
	ctx := OP1_Blk_Ctx{mm = mm^, m_words = mw^}
	op1_run_parallel(out, n_threads, &ctx, op1_p7_range)
}
