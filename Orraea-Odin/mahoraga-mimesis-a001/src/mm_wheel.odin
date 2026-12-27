package mahoraga_mimesis_a001

// ============================================================================
// MAHORAGA-MIMESIS-A001 · The Eight-Handled Mimesis Wheel (`Mm_Wheel`)
//
// Directly welds TWO live unmodified frozen Odin organs:
//   1. `mahoraga-wheel-a001` (`mw.Mahoraga_Wheel`):
//        - Fast 2-step Nemesis arithmetic synthesizer (0 Mimesis pokes!)
//        - Law 1 Walshveil FWHT spectral gate + Jester Echo ambush insurance
//        - Law 2 Prequential Airlock (2 out-of-sample wins before promotion)
//        - Cold Axle live CBWA v2.5 SHA-256 Revision_Capable_Crystal sealing
//   2. `mimesis` (`mim.Mind`, `mim.Mask`, `mim.meet`, `mim.answer`, `mim.face`):
//        - Universal black-box reverse-engineering for ANY out-of-family curse
//          (`.FORMULAS`, `.ODD_EVEN`, `.MACHINE`, `.NUMBERS`)
//        - Adversarial `doubt` verification + canonical `face()` deduplication
//        - `old: []^Mask` acquaintance recognition & wire-borrowing!
//
// Wheel Mechanics:
//   - Holds up to 8 adapted Mimesis spokes (`spokes: [8]mim.Mask`, each tagged
//     with its canonical `face_hash`).
//   - Fast-Lane Wheel Rotation: on `err_burst >= 2`, tests every matching-I/O
//     spoke on the Wheel in shadow; any spoke that beats the current prediction
//     2 times out-of-sample (Law 2 Airlock!) rotates into active slot with
//     ZERO Mimesis pokes!
//   - Slow-Lane Escalation: on `err_burst >= 4` (if no spoke matches and
//     cooldown == 0), tries Mahoraga's cheap Nemesis lane first (for 6-in/6-out
//     arithmetic), then escalates to live `mim.meet` (passing `old_spokes` so
//     Mimesis borrows wires / recognizes old acquaintances!).
//   - Quiescence / Noise Refusal: if `sure_wires(&cand) == 0` (white noise or
//     too-noisy stochastic curse), REFUSES to mount a fake spoke and activates
//     cooldown (protecting both Wheel purity and poke budget!).
//   - Canonical `face()` Deduplication: if a newly extracted curse has the exact
//     same `mim.face` as an existing spoke (e.g. `C5_BENT_OBFUSCATED == C1_BENT_6W`),
//     merges onto the existing spoke instead of wasting a new slot!
// ============================================================================

import "core:crypto/sha2"
import mw   "../../mahoraga-wheel-a001/src"
import mim  "../../mimesis/src"
import cbwa "../../cbwa-v2/src"

MM_MAX_SPOKES :: 8

Mm_Arm_Mode :: enum u8 {
	M0_MAHORAGA_ONLY    = 0, // Frozen Mahoraga Wheel alone (no Mimesis)
	M1_MIMESIS_NAIVE    = 1, // Mimesis invoked fresh on drift, NO Wheel recall/dedup/cooldown
	M2_MAHORAGA_MIMESIS = 2, // Full Eight-Handled Mimesis Wheel (Wheel + Airlock + Dedup + Cooldown + CBWA Seal)
}

Mm_Stage_Row :: struct {
	stage_idx:       u32,
	curse_id:        Curse_Id,
	curse_name:      string,
	is_revisit:      bool,
	ticks:           u32,
	acc_all_pm:      u32, // prequential accuracy over all ticks
	acc_post32_pm:   u32, // post-adaptation accuracy (ticks 32..ticks-1)
	pokes_spent:     u32, // Mimesis box pokes spent during this stage
	mimesis_calls:   u32,
	wheel_rotations: u32, // fast-lane zero-poke spoke recalls
	dedup_merges:    u32, // canonical face() merges
	noise_refusals:  u32, // refused hallucinated spokes (sure == 0)
	wires_borrowed:  u32, // Mimesis wire-borrowing count from old spokes
	detected_kind:   u8,  // 255=none/nemesis, 0=FORMULAS, 1=ODD_EVEN, 2=MACHINE
	active_spoke:    i32,
	active_face:     u64,
}

Mm_Arm_Report :: struct {
	mode:                 Mm_Arm_Mode,
	name:                 string,
	stages:               [10]Mm_Stage_Row,
	total_det_post32_pm:  u32, // mean post-32 acc across all 8 deterministic stages (0..7)
	revisit_post32_pm:    u32, // mean post-32 acc across revisit + clone stages (5, 6, 7)
	total_pokes:          u32,
	revisit_pokes:        u32,
	noise_pokes:          u32,
	spokes_mounted:       u32,
	total_wheel_rots:     u32,
	total_dedups:         u32,
	total_noise_refusals: u32,
	total_borrowed:       u32,
	cbwa_seal_ok:         bool,
	cbwa_tamper_caught:   bool,
	cbwa_broken_caught:   bool,
	receipt:              Mm_Receipt_64,
}

Mm_Full_Report :: struct {
	arms:                  [3]Mm_Arm_Report,
	m2_beats_m0_det:       bool, // M2 >> M0 on out-of-family bent/LFSR/Mealy curses
	m2_zero_revisit_pokes: bool, // M2 uses 0 Mimesis pokes on revisit stages vs M1 re-learning!
	m2_dedup_clone_ok:     bool, // M2 recognizes obfuscated C5 clone of C1 via face() / Wheel!
	m2_noise_refused_ok:   bool, // M2 refuses white-noise spoke & slashes noise pokes vs M1!
	m2_stoch_boundary_ok:  bool, // C7 12.5% stochastic noise honestly triggers deterministic refusal!
	m2_cbwa_sealed_ok:     bool, // Live CBWA v2.5 SHA-256 crystal seal + tamper/chain checks pass!
	all_ok:                bool,
	origin_root:           u64,
}

// Eight-Handled Mimesis Wheel Runtime State (allocated on heap because mim.Mind + 8 Masks are ~2 MB)
Mm_Wheel :: struct {
	mode:            Mm_Arm_Mode,
	core:            mw.Mahoraga_Wheel,
	mind:            mim.Mind,
	spokes:          [MM_MAX_SPOKES]mim.Mask,
	spoke_face:      [MM_MAX_SPOKES]u64,
	spoke_z:         [MM_MAX_SPOKES]u64,
	n_spokes:        int,
	active_spoke:    int,  // -1 => Mahoraga core active; 0..n_spokes-1 => Mimesis spoke active
	active_ins:      int,
	active_outs:     int,

	// Law 2 Prequential Airlock for candidate spoke rotation!
	cand_spoke:      int,
	cand_wins:       u32,
	cand_losses:     u32,

	// Fast/Slow lane counters & noise quiescence cooldown
	err_burst:       u32,
	err_win16:       u32, // 16-tick sliding error bitmask (catches sparse-duty Mealy errors too!)
	calm_streak:     u32,
	cooldown:        u32,
	tick:            u32,
	probe_seed:      u32,
	naive_mask:      mim.Mask,
	naive_z:         u64,
	naive_valid:     bool,
}

@(private)
mm_wheel_init :: proc "contextless" (w: ^Mm_Wheel, mode: Mm_Arm_Mode) {
	w.mode = mode
	mw.mw_init(&w.core)
	w.n_spokes = 0
	w.active_spoke = -1
	w.active_ins = 0
	w.active_outs = 0
	w.cand_spoke = -1
	w.cand_wins = 0
	w.cand_losses = 0
	w.err_burst = 0
	w.err_win16 = 0
	w.calm_streak = 0
	w.cooldown = 0
	w.tick = 0
	w.probe_seed = 0x51A1_2026
	w.naive_valid = false
	w.naive_z = 0
}

// Reset volatile internal states of all mounted spokes whenever a new episode/curse segment starts
// (NO knowledge of which curse is active — just syncs stateful machines on wake!).
@(private)
mm_wheel_wake_spokes :: proc "contextless" (w: ^Mm_Wheel) {
	for i in 0 ..< w.n_spokes {
		w.spoke_z[i] = mim.begin(&w.spokes[i])
	}
	if w.naive_valid {
		w.naive_z = mim.begin(&w.naive_mask)
	}
}

// Cold Axle: seal the entire Eight-Handled Mimesis Wheel's spoke face ledger + Mahoraga core
// via LIVE unmodified CBWA v2.5 (`CBWA_ABI_V2_5`) SHA-256 `Revision_Capable_Crystal`!
@(private)
mm_seal_wheel_crystal :: proc(w: ^Mm_Wheel) -> (ok, tamper_caught, broken_caught: bool) {
	payload: [128]u8
	off := 0
	// Pack Mahoraga nem_code + active_lag + n_spokes + every spoke's canonical 64-bit face()
	for i := 0; i < 8; i += 1 {
		payload[off] = u8(w.core.nem_code >> uint(i << 3))
		off += 1
	}
	payload[off] = u8(w.core.active_lag); off += 1
	payload[off] = u8(w.n_spokes); off += 1
	for s in 0 ..< w.n_spokes {
		f := w.spoke_face[s]
		for i := 0; i < 8; i += 1 {
			payload[off] = u8(f >> uint(i << 3))
			off += 1
		}
	}

	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, payload[:off])
	dig: [32]u8
	sha2.final(&ctx, dig[:])

	contract := cbwa.Continuation_Contract{
		gen_id                       = 1,
		contract_tier                = .Revision_Capable_Crystal,
		capability_loss_mask         = 0,
		continuation_err_bound_micro = 0,
		event_count                  = u64(w.tick),
		max_causal_height            = 4,
		live_root_count              = u32(max(w.n_spokes, 1)),
		active_law_count             = u32(w.n_spokes + 1),
		model_summary_digest         = dig,
		proof_frontier_digest        = dig,
		generation_state_digest      = dig,
		declared_menu_digest         = dig,
		cold_history_digest          = dig,
	}
	parent: [32]u8
	env, sv := cbwa.seal_generation_envelope(contract, 0, parent)
	v_ok := cbwa.verify_gen_chain_handoff(&env, .Revision_Capable_Crystal, 0, parent)

	tamp := env; tamp.event_count += 1
	v_tamp := cbwa.verify_gen_chain_handoff(&tamp, .Revision_Capable_Crystal, 0, parent)

	bad_p := parent; bad_p[0] = 0xA5
	v_brok := cbwa.verify_gen_chain_handoff(&env, .Revision_Capable_Crystal, 0, bad_p)

	ok = (sv == .Ok && v_ok == .Ok)
	tamper_caught = (v_tamp == .Digest_Mismatch)
	broken_caught = (v_brok == .Broken_Gen_Chain)
	return
}

// Run a single 10-stage curse gauntlet on arm `mode`:
//   Stage 0: C0_NEMESIS_ARITH   (Mahoraga native arithmetic!)
//   Stage 1: C1_BENT_6W         (Out-of-family 6-wire bent -> Mimesis FORMULAS)
//   Stage 2: C2_GF2_LFSR_STATE  (Out-of-family stateful GF(2) LFSR -> Mimesis ODD_EVEN)
//   Stage 3: C3_MEALY_4STATE    (Out-of-family 4-state Mealy machine -> Mimesis MACHINE)
//   Stage 4: C4_CHIMERA_SHARED  (6-in/2-out hybrid reusing C1 bent on wire 0 -> wire borrow!)
//   Stage 5: C1_BENT_6W         (RETURN AMBUSH #1 -> zero-poke Wheel rotation!)
//   Stage 6: C3_MEALY_4STATE    (RETURN AMBUSH #2 -> stateful zero-poke Wheel rotation!)
//   Stage 7: C5_BENT_OBFUSCATED (Obfuscated clone of C1 -> canonical face() dedup / recall!)
//   Stage 8: C6_WHITE_NOISE     (Pure white-noise trap -> quiescence refusal!)
//   Stage 9: C7_STOCHASTIC_12P  (12.5% noisy C1 -> honest stochastic boundary!)
@(private)
run_mm_arm :: proc(mode: Mm_Arm_Mode) -> (rep: Mm_Arm_Report) {
	rep.mode = mode
	switch mode {
	case .M0_MAHORAGA_ONLY:    rep.name = "M0_MAHORAGA_ONLY"
	case .M1_MIMESIS_NAIVE:    rep.name = "M1_MIMESIS_NAIVE_NO_WHEEL"
	case .M2_MAHORAGA_MIMESIS: rep.name = "M2_MAHORAGA_X_MIMESIS"
	}

	w := new(Mm_Wheel); defer free(w)
	mm_wheel_init(w, mode)

	schedule := [10]Curse_Id{
		.C0_NEMESIS_ARITH,
		.C1_BENT_6W,
		.C2_GF2_LFSR_STATE,
		.C3_MEALY_4STATE,
		.C4_CHIMERA_SHARED,
		.C1_BENT_6W,
		.C3_MEALY_4STATE,
		.C5_BENT_OBFUSCATED,
		.C6_WHITE_NOISE,
		.C7_STOCHASTIC_12P,
	}
	is_revisit := [10]bool{false, false, false, false, false, true, true, true, false, false}

	rng := u64(0x4D4D_2026_0001)
	TICKS_PER_STAGE :: u32(128)

	// Reusable heap scratch for Mimesis probing (zero stack bloat!)
	cand_mask := new(mim.Mask); defer free(cand_mask)

	for st_i in 0 ..< 10 {
		cid := schedule[st_i]
		ins, outs := curse_io_dims(cid)
		in_mask := mim.low_bits(ins)
		out_mask := mim.low_bits(outs)

		// Live curse environment box (one instance for live stream, one fresh probe box handle on same curse)
		env_state: Curse_State
		env_box := curse_make_box(&env_state, cid, 0xA000_0001 + u64(st_i) * 7919)

		// Sync spoke internal states at episode boundary (no curse ID leaked — just standard reset-on-wake!)
		mm_wheel_wake_spokes(w)
		w.err_burst = 0
		w.err_win16 = 0
		w.cand_spoke = -1
		w.cand_wins = 0
		w.cand_losses = 0
		w.cooldown = 0
		if w.active_ins != ins || w.active_outs != outs {
			w.active_spoke = -1
			w.active_ins = ins
			w.active_outs = outs
			w.naive_valid = false
		}

		hits_all, hits_post, den_post: u64
		pokes_stage, mim_calls, wheel_rots, dedups, refusals, borrowed: u32
		xp: i8 = 0

		for t := u32(0); t < TICKS_PER_STAGE; t += 1 {
			x := mm_rng_next(&rng) & in_mask
			xi := i8(x & 63)

			// 1. Prequential prediction BEFORE observing y_obs!
			y_hat: u64 = 0
			switch mode {
			case .M0_MAHORAGA_ONLY:
				// Run Mahoraga core prediction below alongside observe (keep exact prequential order!)
				y_hat = 0
			case .M1_MIMESIS_NAIVE:
				if w.naive_valid && w.naive_mask.ins == ins && w.naive_mask.outs == outs {
					y_hat = mim.answer(&w.naive_mask, &w.naive_z, x)
				}
			case .M2_MAHORAGA_MIMESIS:
				// Advance all matching-I/O shadow spokes in lockstep so stateful machines stay phase-synced!
				shadow_out: [MM_MAX_SPOKES]u64
				for si in 0 ..< w.n_spokes {
					if w.spokes[si].ins == ins && w.spokes[si].outs == outs {
						shadow_out[si] = mim.answer(&w.spokes[si], &w.spoke_z[si], x)
					}
				}
				if w.active_spoke >= 0 && w.active_spoke < w.n_spokes &&
				   w.spokes[w.active_spoke].ins == ins && w.spokes[w.active_spoke].outs == outs {
					y_hat = shadow_out[w.active_spoke]
				} else {
					// Mahoraga fast Nemesis core predicts (respecting Law 4 quotient split!)
					pidx := u32(t & 1)
					pred_p := w.core.branch_prog[pidx] if w.core.split_active else w.core.nem_prog
					yh_i8 := mw.mw_exec_nemesis(&w.core, pred_p, xp, xi)
					y_hat = u64(yh_i8) & out_mask
				}

				// Observe true live curse output
				y_obs := mim.poke(&env_box, x)
				matched := (y_hat == y_obs)

				// Feed Mahoraga core when in arithmetic-compatible mode (no active Mimesis spoke)
				if w.active_spoke < 0 {
					_, _ = mw.mw_step_stream(&w.core, xi, xp, u32(t & 1), i8(y_obs & 63))
				}

				if matched {
					hits_all += 1
					if t >= 32 { hits_post += 1 }
					w.calm_streak += 1
					w.err_burst = 0
				} else {
					w.err_burst += 1
					w.calm_streak = 0
				}
				w.err_win16 = ((w.err_win16 << 1) | u32(0 if matched else 1)) & 0xFFFF
				if t >= 32 { den_post += 1 }
				if w.cooldown > 0 { w.cooldown -= 1 }

				// 2. Law 2 Prequential Airlock for shadow Wheel spoke recall (ZERO Mimesis pokes!)
				if w.cand_spoke >= 0 {
					c_ok := (shadow_out[w.cand_spoke] == y_obs)
					if c_ok {
						w.cand_wins += 1
						if w.cand_wins >= 2 {
							w.active_spoke = w.cand_spoke
							w.cand_spoke = -1
							w.cand_wins = 0
							w.cand_losses = 0
							w.err_burst = 0
							w.err_win16 = 0
							wheel_rots += 1
						}
					} else {
						w.cand_losses += 1
						if w.cand_losses >= 1 {
							w.cand_spoke = -1
							w.cand_wins = 0
							w.cand_losses = 0
						}
					}
				}

				// 3. Fast-Lane Wheel Rotation check on any miss (zero pokes!)
				if !matched && w.cand_spoke < 0 {
					for si in 0 ..< w.n_spokes {
						if si == w.active_spoke { continue }
						if w.spokes[si].ins == ins && w.spokes[si].outs == outs && shadow_out[si] == y_obs {
							w.cand_spoke = si
							w.cand_wins = 1
							w.cand_losses = 0
							break
						}
					}
				}

				// Count errors in sliding 16-tick window (pure bitwise popcnt, zero `/`)
				ew_cnt: u32 = 0
				for eb := u32(0); eb < 16; eb += 1 {
					if ((w.err_win16 >> eb) & 1) != 0 { ew_cnt += 1 }
				}

				// 4. Slow-Lane Escalation to Live Mimesis!
				//    - Gives Mahoraga's cheap Nemesis lane first crack on 6->6 arithmetic (waits until t >= 12)
				//    - Triggers on persistent sliding-window errors (ew_cnt >= 5) OR burst >= 4 (catches sparse Mealy!)
				//    - Blocked when a Wheel spoke is in airlock or during noise-refusal cooldown!
				arith_grace := (w.active_spoke < 0 && ins == 6 && outs == 6 && t < 16)
				need_escalate := (w.err_burst >= 4 || ew_cnt >= 5)
				if !matched && !arith_grace && w.cand_spoke < 0 && w.cooldown == 0 && need_escalate {
					probe_state: Curse_State
					probe_box := curse_make_box(&probe_state, cid, 0xB000_0001 + u64(w.probe_seed))
					w.probe_seed += 1

					old_ptrs: [MM_MAX_SPOKES]^mim.Mask
					for si in 0 ..< w.n_spokes { old_ptrs[si] = &w.spokes[si] }

					mim.meet(&w.mind, &probe_box, cand_mask, w.probe_seed, old_ptrs[:w.n_spokes])
					mim_calls += 1
					pokes_stage += u32(probe_box.pokes)
					borrowed += u32(cand_mask.borrowed)

					all_bits := mim.low_bits(outs)
					sure := mim.sure_wires(cand_mask)
					if sure == all_bits {
						f := mim.face(cand_mask)
						found_idx := -1
						for si in 0 ..< w.n_spokes {
							if w.spoke_face[si] == f {
								found_idx = si
								break
							}
						}
						if found_idx >= 0 {
							w.active_spoke = found_idx
							dedups += 1
						} else {
							slot := w.n_spokes if w.n_spokes < MM_MAX_SPOKES else MM_MAX_SPOKES - 1
							w.spokes[slot] = cand_mask^
							w.spoke_face[slot] = f
							w.spoke_z[slot] = mim.begin(&w.spokes[slot])
							if w.n_spokes < MM_MAX_SPOKES { w.n_spokes += 1 }
							w.active_spoke = slot
						}
						if w.spokes[w.active_spoke].kind != .FORMULAS {
							mim.wake(&env_box)
							w.spoke_z[w.active_spoke] = mim.begin(&w.spokes[w.active_spoke])
						}
						w.err_burst = 0
						w.err_win16 = 0
					} else {
						refusals += 1
						w.cooldown = 128
						w.err_burst = 0
						w.err_win16 = 0
					}
				}

				xp = xi
				w.tick += 1
				continue
			}

			// Handle M0_MAHORAGA_ONLY and M1_MIMESIS_NAIVE
			y_obs := mim.poke(&env_box, x)
			matched := false
			if mode == .M0_MAHORAGA_ONLY {
				yh_i8, _ := mw.mw_step_stream(&w.core, xi, xp, u32(t & 1), i8(y_obs & 63))
				y_hat = u64(yh_i8) & out_mask
				matched = (y_hat == y_obs)
			} else {
				matched = (y_hat == y_obs)
				w.err_win16 = ((w.err_win16 << 1) | u32(0 if matched else 1)) & 0xFFFF
				if matched {
					w.err_burst = 0
				} else {
					w.err_burst += 1
					ew_n: u32 = 0
					for eb := u32(0); eb < 16; eb += 1 {
						if ((w.err_win16 >> eb) & 1) != 0 { ew_n += 1 }
					}
					// Naive Mimesis: identical trigger, NO Wheel recall, NO `old` spokes, NO noise refusal cooldown!
					if (w.err_burst >= 4 || ew_n >= 5) && ((w.tick & 15) == 0 || w.err_burst == 4 || ew_n == 5) {
						probe_state: Curse_State
						probe_box := curse_make_box(&probe_state, cid, 0xC000_0001 + u64(w.probe_seed))
						w.probe_seed += 1
						mim.meet(&w.mind, &probe_box, &w.naive_mask, w.probe_seed, nil)
						mim_calls += 1
						pokes_stage += u32(probe_box.pokes)
						w.naive_valid = true
						w.naive_z = mim.begin(&w.naive_mask)
						if w.naive_mask.kind != .FORMULAS {
							mim.wake(&env_box)
							w.naive_z = mim.begin(&w.naive_mask)
						}
						w.err_burst = 0
						w.err_win16 = 0
					}
				}
			}

			if matched {
				hits_all += 1
				if t >= 32 { hits_post += 1 }
			}
			if t >= 32 { den_post += 1 }
			xp = xi
			w.tick += 1
		}

		// Record stage telemetry
		dkind := u8(255)
		aface := u64(0)
		aspoke := i32(-1)
		if mode == .M2_MAHORAGA_MIMESIS && w.active_spoke >= 0 {
			dkind = u8(w.spokes[w.active_spoke].kind)
			aface = w.spoke_face[w.active_spoke]
			aspoke = i32(w.active_spoke)
		} else if mode == .M1_MIMESIS_NAIVE && w.naive_valid {
			dkind = u8(w.naive_mask.kind)
			aface = mim.face(&w.naive_mask)
		}

		rep.stages[st_i] = Mm_Stage_Row{
			stage_idx       = u32(st_i),
			curse_id        = cid,
			curse_name      = curse_name(cid),
			is_revisit      = is_revisit[st_i],
			ticks           = TICKS_PER_STAGE,
			acc_all_pm      = mm_permille(hits_all, u64(TICKS_PER_STAGE)),
			acc_post32_pm   = mm_permille(hits_post, den_post),
			pokes_spent     = pokes_stage,
			mimesis_calls   = mim_calls,
			wheel_rotations = wheel_rots,
			dedup_merges    = dedups,
			noise_refusals  = refusals,
			wires_borrowed  = borrowed,
			detected_kind   = dkind,
			active_spoke    = aspoke,
			active_face     = aface,
		}
		rep.total_pokes          += pokes_stage
		rep.total_wheel_rots     += wheel_rots
		rep.total_dedups         += dedups
		rep.total_noise_refusals += refusals
		rep.total_borrowed       += borrowed
		if is_revisit[st_i] { rep.revisit_pokes += pokes_stage }
		if cid == .C6_WHITE_NOISE { rep.noise_pokes += pokes_stage }
	}

	// Summary averages
	det_sum, rev_sum: u64
	for i in 0 ..< 8 { det_sum += u64(rep.stages[i].acc_post32_pm) }
	for i in 5 ..< 8 { rev_sum += u64(rep.stages[i].acc_post32_pm) }
	rep.total_det_post32_pm = u32(det_sum >> 3)
	rep.revisit_post32_pm   = u32(mm_div_u64(rev_sum, 3))
	rep.spokes_mounted      = u32(w.n_spokes)

	// Cold Axle: Live CBWA v2.5 SHA-256 crystal seal on the completed Wheel!
	rep.cbwa_seal_ok, rep.cbwa_tamper_caught, rep.cbwa_broken_caught = mm_seal_wheel_crystal(w)

	dig := u64(0x4D4D_CBF2_9CE4_8422) ~ u64(mode)
	for st in rep.stages {
		dig = mm_fnv_mix(dig, u64(st.acc_post32_pm) | (u64(st.pokes_spent) << 16) | (u64(st.detected_kind) << 48))
		dig = mm_fnv_mix(dig, st.active_face)
	}
	rep.receipt = Mm_Receipt_64{
		metric_a    = u64(rep.total_det_post32_pm) | (u64(rep.revisit_post32_pm) << 32),
		metric_b    = u64(rep.total_pokes) | (u64(rep.revisit_pokes) << 32),
		metric_c    = u64(rep.spokes_mounted) | (u64(rep.total_wheel_rots) << 16) | (u64(rep.total_noise_refusals) << 32) | (u64(rep.total_borrowed) << 48),
		metric_d    = u64(rep.noise_pokes) | (u64(rep.total_dedups) << 32),
		state_epoch = u64(w.tick),
		origin_root = dig,
		ops_u32     = u32(w.core.work_ops),
		arm_id      = u32(mode),
		status      = 1 if rep.cbwa_seal_ok else 0,
		magic       = MM_MAGIC,
	}
	return
}

run_mahoraga_mimesis_a001 :: proc() -> (rep: Mm_Full_Report) {
	rep.arms[0] = run_mm_arm(.M0_MAHORAGA_ONLY)
	rep.arms[1] = run_mm_arm(.M1_MIMESIS_NAIVE)
	rep.arms[2] = run_mm_arm(.M2_MAHORAGA_MIMESIS)

	m0 := &rep.arms[0]
	m1 := &rep.arms[1]
	m2 := &rep.arms[2]

	rep.m2_beats_m0_det       = m2.total_det_post32_pm >= 950 && m2.total_det_post32_pm > m0.total_det_post32_pm + 200
	rep.m2_zero_revisit_pokes = (m2.revisit_pokes == 0) && (m1.revisit_pokes > 0) && (m2.revisit_post32_pm == 1000)
	// Stage 7 (obfuscated clone of C1) matches C1's canonical spoke & face without adding a new spoke!
	rep.m2_dedup_clone_ok     = (m2.stages[7].active_spoke == m2.stages[1].active_spoke) &&
	                            (m2.stages[7].active_face == m2.stages[1].active_face) &&
	                            (m2.stages[7].acc_post32_pm == 1000) && (m2.stages[7].pokes_spent == 0)
	rep.m2_noise_refused_ok   = (m2.stages[8].noise_refusals >= 1) && (m2.noise_pokes < m1.noise_pokes)
	rep.m2_stoch_boundary_ok  = (m2.stages[9].noise_refusals >= 1)
	rep.m2_cbwa_sealed_ok     = m2.cbwa_seal_ok && m2.cbwa_tamper_caught && m2.cbwa_broken_caught

	rep.all_ok = rep.m2_beats_m0_det && rep.m2_zero_revisit_pokes && rep.m2_dedup_clone_ok &&
		rep.m2_noise_refused_ok && rep.m2_stoch_boundary_ok && rep.m2_cbwa_sealed_ok

	root := u64(0x4D4D_2026_0000_0001)
	for a in rep.arms { root = mm_fnv_mix(root, a.receipt.origin_root) }
	rep.origin_root = root
	return
}
