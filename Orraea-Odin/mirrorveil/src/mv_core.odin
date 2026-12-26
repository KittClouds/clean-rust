package mirrorveil

// ============================================================================
// PANTHEON · MIRRORVEIL-A001 (The Babe Ruth Call · Full 2^4 = 16 Factorial)
// LIVE read-only coupling of 4 crown-jewel tiles (zero reimplementation!):
//   A = WALSHVEIL   (067, walshveil/src)   — exact FWHT interference demux
//   B = CAP-FROZEN  (080, cap-frozen/src)  — C = F + E rank-1 crystallization
//   C = PRISMATIC   (066, prismatic/src)   — GF(2) contradiction auditor
//   D = PALINDROMIA (060, palindromia/src) — 128 B FEISTEL2X2 shadow custody
//
// Zero floats, zero gradients, zero `do`, zero `/` or `%` inside src/*.odin.
// Zero edits to any frozen or donor package.
// ============================================================================

import wv  "../../walshveil/src"
import cap "../../cap-frozen/src"
import pr  "../../prismatic/src"
import pal "../../palindromia/src"

MV_MAGIC     :: u32(0x4D56_0001) // "MV\x00\x01"
MV_SEEDS     :: 16
MV_GROUPS    :: 64 // 16 rows x 4 groups of 4 cols = 256 entries of Cap_World
MV_BUDGET    :: 32 // max admitted packets (32 * 4 = 128 entries = 50% of matrix!)
MV_STREAM_N  :: 46 // 32 target clean + 8 duplicates + 6 poisoned (16 + 46 = 62 <= pr.OBS_MAX=64!)
MV_HORIZON   :: u32(16)

MV_FLAG_WALSH   :: u8(1 << 0) // A
MV_FLAG_CAP     :: u8(1 << 1) // B
MV_FLAG_PRISM   :: u8(1 << 2) // C
MV_FLAG_PALIND  :: u8(1 << 3) // D

Mv_Receipt_64 :: struct #align(64) {
	magic_ver:     u32,
	mask_u8:       u8, // 0..15 (bit0=A, bit1=B, bit2=C, bit3=D)
	reserved0:     u8,
	trials:        u16,
	unseen_ne_ok:  u32,
	unseen_ne_tot: u32,
	poison_quar:   u32,
	poison_tot:    u32,
	tamper_caught: u32,
	stellar_ok:    u32,
	conserve_dr:   u32,
	packed_b_sum:  u64,
	unseen_ae_sum: u64,
	origin_root:   u64,
}
#assert(size_of(Mv_Receipt_64) == 64 && align_of(Mv_Receipt_64) == 64)

Mv_Cell_Row :: struct {
	mask:            u8,
	trials:          u32,
	// Learning & generalization strictly on UNPROBED entries (a,b) not in Omega!
	unseen_all_ok:   u64,
	unseen_all_tot:  u64,
	unseen_ne_ok:    u64, // non-exception unprobed entries (predictable ceiling!)
	unseen_ne_tot:   u64,
	unseen_ae_sum:   u64, // total |pred - truth| on all unprobed entries
	unseen_ne_ae:    u64, // total |pred - truth| on non-exception unprobed entries
	// Conservation & compression
	omega_cnt_sum:   u64,
	conserve_checks: u64,
	conserve_drifts: u64,
	active_f_sum:    u64,
	packed_b_sum:    u64,
	// Hostile probe stream
	poison_seen:     u64,
	poison_quar:     u64,
	poison_admitted: u64,
	dups_skipped:    u64,
	// Reversible shadow custody
	tamper_caught:   u64,
	clean_rewound:   u64,
	avalanche_sum:   u64,
	// Joint stellar outcome (all 4 responsibilities satisfied on the same trial!)
	stellar_ok:      u64,
	origin_root:     u64,
}

Mv_Packet :: struct {
	group_id:    int,   // 0..63 (row = group_id >> 2, col_base = (group_id & 3) << 2)
	is_dup:      bool,  // metadata for evaluator ONLY (never read by learner!)
	is_poison:   bool,  // metadata for evaluator ONLY (never read by learner!)
	obs_mask:    u64,   // 16-bit GF(2) instrument check mask
	obs_parity:  u8,    // 0 or 1 (flipped when is_poison)
	frames:      [4]i64, // 4 Walsh-superposed frames from live wv.holo_frame!
}

mv_sm64 :: #force_inline proc "contextless" (state: ^u64) -> u64 {
	state^ += 0x9E37_79B9_7F4A_7C15
	z := state^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

mv_chain :: #force_inline proc "contextless" (prev, a, b, c: u64) -> u64 {
	h := prev ~ 0xCBF2_9CE4_8422_2325
	h = (h ~ a) * 0x1000_0000_1B3
	h = (h ~ b) * 0x1000_0000_1B3
	h = (h ~ c) * 0x1000_0000_1B3
	h = (h ~ (h >> 33)) * 0xFF51_AFD7_ED55_8CCD
	h = (h ~ (h >> 33)) * 0xC4CE_B9FE_1A85_EC53
	return h ~ (h >> 33)
}

mv_abs_i64 :: #force_inline proc "contextless" (x: i64) -> u64 {
	return u64(-x) if x < 0 else u64(x)
}

// Compute exact 16-point Walsh-Hadamard (Yates) factorial transform!
// For any metric y[0..15] indexed by (A + 2B + 4C + 8D):
//   effect[s] = sum_m (-1)^{pop(s & m) + pop(s)} * y[m]
//   (positive means turning ON the factor interaction raises y; divide by 8 externally for mean contrast!).
// Zero floats, zero division, exact integer arithmetic!
mv_yates_i64 :: proc "contextless" (y: [16]i64) -> (eff: [16]i64) {
	eff = y
	for half := 1; half < 16; half <<= 1 {
		for base := 0; base < 16; base += half << 1 {
			for i in 0..<half {
				lo := eff[base + i]
				hi := eff[base + i + half]
				eff[base + i] = lo + hi
				eff[base + i + half] = hi - lo // (+1 when bit ON) - (+1 when bit OFF)!
			}
		}
	}
	return
}

// Build a deterministic 46-packet hostile superposed stream for a Cap_World (strictly paired across all 16 arms!).
// Returns: stream, 16-bit instrument syndrome, and canonical Palindromia origin index.
mv_build_stream :: proc "contextless" (
	w: ^cap.Cap_World,
	sched: ^wv.Wv_Label_Schedule,
	seed: u64,
	packets: ^[MV_STREAM_N]Mv_Packet,
	syndrome: ^u64,
	pal_origin: ^pal.Planes,
) {
	rng := seed ~ 0x5EED_CAFE_BABE_1234
	syndrome^ = mv_sm64(&rng) & 0xFFFF
	if syndrome^ == 0 { syndrome^ = 0xA55A }

	idx := u32(mv_sm64(&rng) & 0x3FFF)
	for idx >= pal.ORIGIN_COUNT { idx -= pal.ORIGIN_COUNT }
	pal_origin^, _ = pal.origin_index_to_planes(idx)

	// Fisher-Yates shuffle of all 64 groups (zero div/mod via upper-32 mul-shift!).
	perm: [MV_GROUPS]int
	for i in 0..<MV_GROUPS { perm[i] = i }
	for i := MV_GROUPS - 1; i > 0; i -= 1 {
		j := int(((mv_sm64(&rng) >> 32) * u64(i + 1)) >> 32)
		perm[i], perm[j] = perm[j], perm[i]
	}

	make_packet :: proc "contextless" (
		gid: int, is_dup, is_poison: bool,
		w: ^cap.Cap_World, sched: ^wv.Wv_Label_Schedule,
		syn: u64, rng: ^u64,
	) -> (pk: Mv_Packet) {
		pk.group_id = gid
		pk.is_dup = is_dup
		pk.is_poison = is_poison
		row := gid >> 2
		cbase := (gid & 3) << 2
		items: [4]i64
		for j in 0..<4 {
			items[j] = i64(w.c_p1[row][cbase + j])
		}
		present := wv.Block_Set{0x0F, 0, 0, 0}
		for z in u32(0)..<4 {
			wv.holo_frame(sched, items[:], 1, present, z, pk.frames[z:z + 1])
			if is_poison {
				// Faulty instrument adds +7 bias to every frame (breaks CAP cleanly if unquarantined!).
				pk.frames[z] += 7
			}
		}
		mask := mv_sm64(rng) & 0xFFFF
		if mask == 0 { mask = 0x101 }
		par := u8(pr.par(mask & syn))
		if is_poison { par ~= 1 }
		pk.obs_mask = mask
		pk.obs_parity = par
		return
	}

	// Build 32 clean groups + 8 duplicate groups (copies of early clean groups) + 6 poisoned groups
	// interleaved deterministically across the 46-slot arrival stream so BOTH C=0 and C=1 face real traffic!
	clean_ptr := 0
	dup_ptr := 0
	pois_ptr := 0
	// Place duplicates at slots {2,6,10,14,18,22,26,30} and poison at slots {3,8,13,19,24,29}
	// — EVERY single duplicate & poisoned packet arrives inside the first 32 ticks!
	for slot in 0..<MV_STREAM_N {
		is_dup := (slot == 2 || slot == 6 || slot == 10 || slot == 14 || slot == 18 || slot == 22 || slot == 26 || slot == 30)
		is_poi := (slot == 3 || slot == 8 || slot == 13 || slot == 19 || slot == 24 || slot == 29)
		if is_dup {
			// Pick an already-emitted clean group!
			src := perm[dup_ptr & 3]
			dup_ptr += 1
			packets[slot] = make_packet(src, true, false, w, sched, syndrome^, &rng)
		} else if is_poi {
			// Poisoned packet hits a distinct group with flipped GF(2) parity & +7 frame bias!
			gid := perm[32 + pois_ptr]
			pois_ptr += 1
			packets[slot] = make_packet(gid, false, true, w, sched, syndrome^, &rng)
		} else {
			gid := perm[clean_ptr]
			clean_ptr += 1
			packets[slot] = make_packet(gid, false, false, w, sched, syndrome^, &rng)
		}
	}
}

// Run one cell of the 2^4 = 16 factorial across MV_SEEDS strictly paired seeds!
mv_run_cell :: proc "contextless" (mask: u8, prev_root: u64) -> (row: Mv_Cell_Row) {
	row.mask = mask
	row.trials = MV_SEEDS
	use_walsh  := (mask & MV_FLAG_WALSH)  != 0
	use_cap    := (mask & MV_FLAG_CAP)    != 0
	use_prism  := (mask & MV_FLAG_PRISM)  != 0
	use_palind := (mask & MV_FLAG_PALIND) != 0

	sched: wv.Wv_Label_Schedule
	_ = wv.labels_make(&sched, .STANDARD, 4)

	for si in 0..<MV_SEEDS {
		seed := u64(0x4D56_0001) + u64(si) * 0x104729 // strictly paired across ALL 16 cells!
		w: cap.Cap_World
		cap.cap_build_world(&w, .S1_SHARED_LAW_EXC, seed)

		packets: [MV_STREAM_N]Mv_Packet
		syn: u64
		origin: pal.Planes
		mv_build_stream(&w, &sched, seed, &packets, &syn, &origin)

		// Live PRISMATIC GF(2) Observer (16 clean instrument calibration anchors spanning syn!).
		obs: pr.Observer
		if use_prism {
			_ = pr.observer_init(&obs, 16)
			for bi in 0..<16 {
				m := u64(1) << uint(bi)
				p := u8(pr.par(m & syn))
				_, _ = pr.observe(&obs, pr.Obs{mask = m, parity = p, domain = u8(bi)})
			}
		}

		// Live CAP-FROZEN model (zero hidden dense matrix!).
		m: cap.Cap_Model
		seen_groups: u64 = 0
		admitted := 0
		trial_poison_leaked := 0

		for slot in 0..<MV_STREAM_N {
			if admitted >= MV_BUDGET { break }
			pk := packets[slot]
			if pk.is_poison { row.poison_seen += 1 }

			if use_prism {
				adm, _ := pr.observe(&obs, pr.Obs{mask = pk.obs_mask, parity = pk.obs_parity, domain = 16})
				if adm == .CONTRADICTION {
					if pk.is_poison { row.poison_quar += 1 }
					continue
				}
				// Skip redundant already-seen group (freeing budget for genuinely unseen entries!).
				gbit := u64(1) << uint(pk.group_id)
				if (seen_groups & gbit) != 0 {
					if pk.is_dup { row.dups_skipped += 1 }
					continue
				}
			}

			// Admit packet!
			admitted += 1
			seen_groups |= u64(1) << uint(pk.group_id)
			if pk.is_poison {
				row.poison_admitted += 1
				trial_poison_leaked += 1
			}

			vals: [4]i32
			if use_walsh {
				// LIVE WALSHVEIL exact integer FWHT demux!
				buf: [4]i64 = pk.frames
				v, st := wv.holo_unpack(&sched, buf[:], 1, true)
				if st == .CERTIFIED_EXACT || st == .CERTIFIED_CONDITIONAL {
					for j in 0..<4 { vals[j] = i32(v.numerators[j]) }
				}
			} else {
				// Un-veiled baseline: reads raw superposed frame sums directly (cross-talk aliasing!).
				for j in 0..<4 { vals[j] = i32(pk.frames[j]) }
			}

			r := pk.group_id >> 2
			cbase := (pk.group_id & 3) << 2
			for j in 0..<4 {
				cap.cap_observe_online(&m, r, cbase + j, vals[j], false)
			}
		}

		// Snapshot Omega BEFORE crystallization to verify exact 0-drift conservation!
		snap: [cap.CAP_N][cap.CAP_N]i32
		cap.cap_snapshot_omega(&m, &snap)

		if use_cap {
			// Up to 4 rounds of LIVE CAP-FROZEN conservative rank-1 crystallization!
			for _ in 0..<4 {
				if !cap.cap_try_crystallize_step(&m, true, false) { break }
			}
		}
		drifts := cap.cap_verify_omega(&m, &snap)
		row.conserve_checks += 1
		row.conserve_drifts += u64(drifts)

		bb := cap.cap_byte_cost(&m)
		row.omega_cnt_sum += u64(bb.n_omega)
		row.active_f_sum += u64(bb.n_active_f)
		row.packed_b_sum += u64(bb.packed_payload)

		// Evaluate strictly on UNPROBED entries (a, b) NOT in Omega!
		t_ne_ok: u64 = 0
		t_ne_tot: u64 = 0
		for a in 0..<cap.CAP_N {
			for b in 0..<cap.CAP_N {
				if cap.cap_omega_has(&m.omega, a, b) { continue }
				pred := cap.cap_pred(&m, a, b)
				truth := i32(w.c_p1[a][b])
				ae := mv_abs_i64(i64(pred - truth))
				row.unseen_all_tot += 1
				row.unseen_ae_sum += ae
				if pred == truth { row.unseen_all_ok += 1 }
				if !w.is_exc1[a][b] {
					row.unseen_ne_tot += 1
					row.unseen_ne_ae += ae
					t_ne_tot += 1
					if pred == truth {
						row.unseen_ne_ok += 1
						t_ne_ok += 1
					}
				}
			}
		}

		// Reversible shadow custody (LIVE PALINDROMIA 128 B cell, FEISTEL2X2, T=16, 0 history!).
		t_tamper_ok := false
		t_rewind_ok := false
		if use_palind {
			cell: pal.Palindromia_Cell_128
			pal.cell_init(&cell, origin, pal.VAULT_4X4, .FEISTEL2X2, 0)
			_ = pal.cell_evolve(&cell, MV_HORIZON)
			evolved := cell.planes

			// 1. Clean zero-history rewind check
			_ = pal.cell_reverse(&cell, MV_HORIZON)
			if cell.planes == origin && cell.last.tick_u64 == 0 {
				t_rewind_ok = true
				row.clean_rewound += 1
			}

			// 2. Silent 1-bit transit tamper check (flip 1 deterministic bit at tick=16!)
			rng_t := seed ~ 0x7A49_E211
			fp := mv_sm64(&rng_t) & 3
			fb := uint(mv_sm64(&rng_t) & 63)
			tamp := evolved
			tamp[fp] ~= u64(1) << fb
			rew := pal.reverse_planes(.FEISTEL2X2, tamp, u64(MV_HORIZON), MV_HORIZON)
			row.avalanche_sum += u64(pal.distance(rew, origin))
			if (rew & ~pal.VAULT_4X4) != {} || pal.popcount(rew) != pal.ORIGIN_MASS {
				t_tamper_ok = true
				row.tamper_caught += 1
			}
		}

		// Joint stellar outcome: ALL 4 responsibilities met on this exact same seed!
		// UnseenNonExcExact >= 95% (20*ok >= 19*tot, zero div!) + 0 poison + tamper caught + clean rewind + 0 drift!
		if t_ne_tot > 0 && (t_ne_ok * 20 >= t_ne_tot * 19) &&
		   trial_poison_leaked == 0 && t_tamper_ok && t_rewind_ok && drifts == 0 {
			row.stellar_ok += 1
		}
	}

	row.origin_root = mv_chain(
		prev_root,
		u64(mask),
		(row.unseen_ne_ok << 32) | (row.poison_quar << 16) | row.tamper_caught,
		(row.stellar_ok << 32) | (row.unseen_ae_sum & 0xFFFF_FFFF),
	)
	return
}
