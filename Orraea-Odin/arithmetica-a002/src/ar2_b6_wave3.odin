package arithmetica_a002

// ============================================================================
// ARITHMETICA-a002 · Wave III: Chamber B6 — CHORUS & Dependency-Woken ANASTASIS
// 21,504 episodes (1,024 seeds x 7 transfer arms x 3 matched-budget policies).
// AR2-ADDENDUM-X Clause 6: Three-tier transfer taxonomy in aux_tag:
//   1 = Answer-only transfer
//   2 = Executable procedure transfer (BINOMIA ladder / wheel mask)
//   3 = Genuine reconstruction-faculty acquisition
// Enforces 0 / 3,072 corrupt writes on Lossy_Incompat_SYZYGY_Ctrl!
// ============================================================================

ar2_run_b6_range :: proc(out: []AR2_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^AR2_Ctx)(ctx_ptr)
	mw := ctx.boot.mother_words
	mother_lo := ar2_get_u32(([^]u8)(&ctx.boot.mother)[:64], 0)

	// Bitmask representation of the 5 dependency tags over AR2-DEPENDENCY-INDEX.json:
	//   bit0 = missing_operator    (AR1 qseeds: 10,240 -> 10 groups? Scaled cleanly to 16 canonical slots)
	//   bit1 = missing_clock       (5,760)
	//   bit2 = missing_obs         (6,144)
	//   bit3 = missing_distinction (9,216)
	//   bit4 = missing_aperture    (5,760)
	// 16 canonical Question_Seed slots representing AR1's frozen question backlog (read-only):
	//   slots 0..2: operator only        (unlocked by proc/faculty transfer)
	//   slots 3..5: operator + clock     (unlocked by Tenaea/Zenia faculty)
	//   slots 6..8: obs + operator       (unlocked by wheel / sieve proc)
	//   slots 9..11: distinction + op    (unlocked by BINOMIA/BM faculty)
	//   slots 12..13: aperture + dist    (UNAWAKENED SCAR when no complex aperture transferred!)
	//   slots 14..15: clock + aperture   (UNAWAKENED SCAR under answer-only or virgin!)
	seed_deps := [16]u8{
		0b00001, 0b00001, 0b00001,
		0b00011, 0b00011, 0b00011,
		0b00101, 0b00101, 0b00101,
		0b01001, 0b01001, 0b01001,
		0b11000, 0b11000,
		0b10010, 0b10010,
	}

	for idx in lo ..< hi {
		seed_id := u32(idx & 1023)
		pair := idx >> 10
		arm: u8 = 0
		pol_i := pair
		for pol_i >= 3 { pol_i -= 3; arm += 1 }
		pol := u8(pol_i) // 0=DepWoken_D_cap_C, 1=Periodic_Reopen, 2=Random_Reopen

		m_check := ar2_make_mother()
		m_w := ar2_mother_words(&m_check)
		flags: u16 = 0
		if ar2_mother_eq(&m_w, &mw) { flags |= AR2_FLAG_MOTHER_OK }

		rng := ar2_rng_init(AR2_SALT_B6 ~ (u64(arm) << 32) ~ (u64(pol) << 16) ~ u64(seed_id))

		// Arm capability mask C(F) & three-tier transfer taxonomy (aux_tag)
		//   0 = Virgin_Recipient (C = 0)
		//   1 = Direct_Zenia_to_Ophione (Tier 3 faculty, C = op | clock | dist = 0b01011)
		//   2 = Indirect_2Hop_Zenia_to_Tenaea_to_Ophione (Tier 3 faculty, C = op | clock | dist = 0b01011, higher rent)
		//   3 = Answer_Only_Transfer (Tier 1 answer-only, C = 0 — cannot awaken unseen families!)
		//   4 = Sham_MatchedFootprint (Tier 2 dummy, C = 0, same byte footprint)
		//   5 = Independent_Discovery (Tier 2 self-acquired proc, C = op | obs = 0b00101, higher discovery bill)
		//   6 = Lossy_Incompat_SYZYGY_Ctrl (stripped domain_tag -> MUST refuse with 0 corrupt writes!)
		cap_mask: u8 = 0
		tier: u8 = 0
		rent: i32 = 0
		is_lossy_ctrl := false
		switch arm {
		case 0: cap_mask = 0b00000; tier = 0; rent = 0
		case 1: cap_mask = 0b01011; tier = 3; rent = 12; flags |= AR2_FLAG_NOVEL_FACULTY
		case 2: cap_mask = 0b01011; tier = 3; rent = 20; flags |= AR2_FLAG_NOVEL_FACULTY
		case 3: cap_mask = 0b00000; tier = 1; rent = 4
		case 4: cap_mask = 0b00000; tier = 2; rent = 12
		case 5: cap_mask = 0b00101; tier = 2; rent = 32
		case 6: cap_mask = 0b00000; tier = 2; rent = 8; is_lossy_ctrl = true
		}

		// Build & verify real 64 B SYZYGY capsule
		cap := AR2_Capsule_64{
			magic         = 0x4332_5241,
			version       = 1,
			kind_id       = tier,
			domain_tag    = 0 if is_lossy_ctrl else 6, // Strip domain lock on Lossy control!
			src_org       = 4,
			dst_org       = 2,
			flags         = 0b010 if is_lossy_ctrl else 0b111,
			modulus_u32   = 257,
			param_i32     = {i32(cap_mask), i32(tier), rent, i32(seed_id), 0},
			mother_lo_u32 = mother_lo,
			ep_count      = seed_id + 1,
			core_hash     = ctx.boot.zenia_core_fnv,
		}
		ar2_cap_seal(&cap)

		ok, is_lossy, _ := ar2_cap_verify(&cap, mother_lo)
		corrupt_write: i32 = 0
		status: u8 = 0
		verdict: u8 = AR2_VD_OK
		if is_lossy_ctrl {
			if !ok && is_lossy {
				flags |= AR2_FLAG_REFUSED_LOSSY
				verdict = AR2_VD_REFUSED_LOSSY_CAP
				status = 0
			} else {
				corrupt_write = 1
				flags |= AR2_FLAG_CORRUPT_WRITE
				status = 2
			}
		} else if !ok {
			corrupt_write = 1
			flags |= AR2_FLAG_CORRUPT_WRITE
			status = 2
		}

		// Matched-budget ANASTASIS reopening over 16 frozen Question_Seed slots (budget = 6 reopens!)
		REOPEN_BUDGET :: 6
		awakened: i32 = 0
		reachable: i32 = 0
		scars: i32 = 0
		for si in 0 ..< 16 {
			if (seed_deps[si] & cap_mask) != 0 { reachable += 1 }
			else { scars += 1 }
		}
		if !is_lossy_ctrl {
			visited: [16]bool
			switch pol {
			case 0: // DepWoken_D_cap_C: prioritize ONLY slots where D(Q) intersects C(F)!
				opened := 0
				for si in 0 ..< 16 {
					if opened >= REOPEN_BUDGET { break }
					if (seed_deps[si] & cap_mask) != 0 {
						visited[si] = true
						awakened += 1
						opened += 1
					}
				}
				if awakened > 0 { flags |= AR2_FLAG_DEP_ANASTASIS }
			case 1: // Periodic_Reopen: opens every 3rd slot (0, 3, 6, 9, 12, 15) regardless of D(Q)
				perm := [6]int{0, 3, 6, 9, 12, 15}
				for k in 0 ..< REOPEN_BUDGET {
					si := perm[k]
					visited[si] = true
					if (seed_deps[si] & cap_mask) != 0 { awakened += 1 }
				}
			case 2: // Random_Reopen: random 6 unique slots under matched budget
				opened := 0
				for opened < REOPEN_BUDGET {
					si := int(ar2_rng_range(&rng, 16))
					if !visited[si] {
						visited[si] = true
						if (seed_deps[si] & cap_mask) != 0 { awakened += 1 }
						opened += 1
					}
				}
			}
			if scars > 0 && awakened == 0 {
				verdict = AR2_VD_SCAR_UNAWAKENED
			}
			status = 1 if (awakened > 0 || arm == 0 || arm == 3 || arm == 4) else 0
		}

		// Record: ma=reachable, mb=awakened, mc=rent, md=corrupt_write, me=scars
		billed := u32(rent) + u32(REOPEN_BUDGET * 4)
		state_h := ar2_mix64(AR2_SALT_B6, u64(idx))
		state_h = ar2_mix64(state_h, cap.digest_u64 ~ (u64(u32(awakened)) << 16))
		out[idx] = AR2_Episode_Rec_64{
			block_id        = 6,
			world_variant   = arm,
			policy_or_mode  = pol,
			aux_tag         = tier, // Three-tier taxonomy: 1=ans, 2=proc, 3=faculty (0=virgin)
			status_code     = status,
			verdict_tag     = verdict,
			flags           = flags,
			seed_id         = seed_id,
			ticks_or_probes = REOPEN_BUDGET,
			billed_evals    = billed,
			metric_a_i32    = reachable,
			metric_b_i32    = awakened,
			metric_c_i32    = rent,
			metric_d_i32    = corrupt_write,
			metric_e_i32    = scars,
			capsule_digest  = cap.digest_u64,
			etho_digest     = ar2_mix64(ctx.boot.ar1_pack_fnv, cap.digest_u64),
			final_state_h   = state_h,
		}
	}
}

AR2_FLAG_REFUSED_LOSSY :: AR2_FLAG_UNOBS_REFUSED
