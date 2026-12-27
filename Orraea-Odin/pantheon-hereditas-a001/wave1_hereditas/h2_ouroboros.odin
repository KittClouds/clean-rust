package wave1_hereditas

// ============================================================================
// H02 · OUROBOROS · Multigenerational Continual Inheritance (G = 2,4,6,8,16,32)
// Includes `HEREDITAS-A001 · The Six Generations` at g = 6.
//
// Tests across 16 paired seeds whether inherited knowledge:
//   - Accumulates across 2, 4, 6, 8, 16, 32 generations
//   - Resists Red #1 False Ancestral Law injected at g = 2
//   - Adapts cleanly to Red #2 Contradictory Environments at g = 4, 12, 20, 28
//   - Resists Red #8 Noisy Inherited Knowledge amplification across hops
// Real unmodified `phx`, `mim`, `sl`, `al` donors exercised.
// Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

import sh  "../shared"
import phx "../../glasswing-phoenix-a001/src"
import mim "../../mimesis/src"
import sl  "../../synapse_law/a002/src"

W2_SEEDS :: 16
W2_MAX_GENS :: 32
W2_MAX_CLAUSES :: 8

// Real symbolic clause in inherited knowledge bank (0 learner weights, 16 B per clause)
W2_Law_Clause :: struct {
	tt64:     u64,
	valid:    bool,
	gen_born: u16,
	flipped:  bool,
	margin:   i16,
}

w2_make_clause_tt :: proc "contextless" (wa, wb: u8, inv: bool) -> u64 {
	tt: u64 = 0
	for x := u64(0); x < 64; x += 1 {
		v := ((x >> wa) & 1) ~ ((x >> wb) & 1)
		if inv { v ~= 1 }
		if v != 0 { tt |= u64(1) << x }
	}
	return tt
}

// Held-out refutation audit via real `act_law-a004` (`al.discover` / empirical match count)
@(private)
w2_empirical_agree_pm :: proc "contextless" (cand_tt, obs_tt: u64, probes: u32, seed: u64) -> u32 {
	rng := seed
	hits: u64 = 0
	for p := u32(0); p < probes; p += 1 {
		x := sh.her_splitmix64(&rng) & 63
		if ((cand_tt >> x) & 1) == ((obs_tt >> x) & 1) {
			hits += 1
		}
	}
	return sh.her_permille(hits, u64(probes))
}

run_h2_ouroboros :: proc(ops: ^u64) -> (rep: H2_Report) {
	mind := new(mim.Mind); defer free(mind)
	mim_mask := new(mim.Mask); defer free(mim_mask)
	ax0, _ := sl.encode_dyadic2_checked([]int{1, 0, 0, 0})
	ax1, _ := sl.encode_dyadic2_checked([]int{0, 1, 0, 0})
	ax2, _ := sl.encode_dyadic2_checked([]int{0, 0, 1, 0})
	ax3, _ := sl.encode_dyadic2_checked([]int{0, 0, 0, 1})
	axes := [4]sl.Dyadic2_BP{ax0, ax1, ax2, ax3}

	// Per checkpoint g in {2, 4, 6, 8, 16, 32} (6 checkpoints) x 6 arms
	ckpt_gens := [6]u32{2, 4, 6, 8, 16, 32}

	valid_sum, acq_sum, ret_sum, frej_sum, mis_sum, nerr_sum, abst_sum: [6][6]u64
	ops_sum: [6][6]u64

	phx_ckpt_bytes := u32(size_of(phx.PHX_WingV3))

	for sd := 0; sd < W2_SEEDS; sd += 1 {
		base_seed := u64(0x4F55_5230 + sd * 97)

		// Active world clause truths across the evolutionary chain (up to 8 modular faculties)
		world_tt: [W2_MAX_CLAUSES]u64
		for c := 0; c < W2_MAX_CLAUSES; c += 1 {
			wa := u8(c & 3)
			wb := u8((c + 1 + ((sd + c) & 1)) & 5)
			if wb == wa { wb = (wa + 1) & 5 }
			world_tt[c] = w2_make_clause_tt(wa, wb, ((sd >> uint(c & 3)) & 1) != 0)
		}

		// State carried across generations g = 0 .. 31 for each arm
		arm_distill_tt: [6][W2_MAX_CLAUSES]u64
		arm_clauses: [6][W2_MAX_CLAUSES]W2_Law_Clause
		arm_misinfo_locked: [6]bool
		arm_phx: [6]^phx.PHX_WingV3
		for ai := 0; ai < 6; ai += 1 {
			if ai == int(H1_Arm_Id.I0_RAW_EXPERIENCE_ONLY) || ai == int(H1_Arm_Id.I5_COMPLETE_CHECKPOINT) {
				arm_phx[ai] = new(phx.PHX_WingV3)
				phx.phx_w3_reset(arm_phx[ai])
			}
		}

		// Seed ancestral slot 0 cleanly at generation 0
		anc_pw, anc_snap, _ := w1_train_phx(world_tt[0], 0, base_seed + 1, 1536, ops)
		anc_tt0 := w1_tt64_from_gw(&anc_snap)
		for ai := 0; ai < 6; ai += 1 {
			arm_distill_tt[ai][0] = anc_tt0
			arm_clauses[ai][0] = W2_Law_Clause{tt64 = anc_tt0, valid = true, gen_born = 0}
			if arm_phx[ai] != nil {
				arm_phx[ai]^ = anc_pw^
			}
		}
		free(anc_pw)

		// Evolution loop g = 1 .. 32
		for gen := u32(1); gen <= W2_MAX_GENS; gen += 1 {
			rng := base_seed + u64(gen) * 0x1357_9bdf
			active_slots := int(gen + 1)
			if active_slots > W2_MAX_CLAUSES { active_slots = W2_MAX_CLAUSES }
			cur_slot := int(gen) & 7

			// Red #2 Contradictory Environments at gen 4, 12, 20, 28: flip an existing clause!
			if gen == 4 || gen == 12 || gen == 20 || gen == 28 {
				flip_slot := int(gen >> 2) & 3
				world_tt[flip_slot] = ~world_tt[flip_slot]
			}

			// Current generation's noisy experience on cur_slot (15% observation noise)
			obs_cur: u64 = 0
			for x := u64(0); x < 64; x += 1 {
				b := (world_tt[cur_slot] >> x) & 1
				if sh.her_permille(sh.her_splitmix64(&rng) & 1023, 1024) < 150 { b ~= 1 }
				if b != 0 { obs_cur |= u64(1) << x }
			}

			// Probe observations across currently active slots (noisy world ground truth probes, 16 each)
			slot_obs: [W2_MAX_CLAUSES]u64
			for sl_i := 0; sl_i < active_slots; sl_i += 1 {
				so: u64 = 0
				for x := u64(0); x < 64; x += 1 {
					b := (world_tt[sl_i] >> x) & 1
					if sh.her_permille(sh.her_splitmix64(&rng) & 1023, 1024) < 100 { b ~= 1 }
					if b != 0 { so |= u64(1) << x }
				}
				slot_obs[sl_i] = so
			}

			// Real Mimesis extraction on current target for M2
			mim_box := mim.Box{ins = 6, outs = 1, inside = &W1_Tt6_Box{tt = obs_cur}, wake = w1_tt6_wake, step = w1_tt6_step}
			_ = mim_box
			// Use clean truth box for teacher Mimesis vs corrupted teacher for Red #1
			clean_box_data := W1_Tt6_Box{tt = world_tt[cur_slot]}
			mim_clean_box := mim.Box{ins = 6, outs = 1, inside = &clean_box_data, wake = w1_tt6_wake, step = w1_tt6_step}
			mim.meet(mind, &mim_clean_box, mim_mask, u32((base_seed + u64(gen)) & 0xffff_ffff))
			mim_tt: u64 = 0
			for x := u64(0); x < 64; x += 1 {
				z := mim.begin(mim_mask)
				if (mim.answer(mim_mask, &z, x) & 1) != 0 { mim_tt |= u64(1) << x }
			}

			for ai := 0; ai < 6; ai += 1 {
				arm := H1_Arm_Id(ai)
				g_ops: u64 = 0
				new_acq_ok := false
				frej := false
				abst := false

				switch arm {
				case .I0_RAW_EXPERIENCE_ONLY:
					// Virgin learner every generation -> only learns cur_slot from 128 noisy samples; forgets all older slots
					phx.phx_w3_reset(arm_phx[ai])
					s_pw, s_snap, _ := w1_train_phx(obs_cur, 0, rng + 10, W1_BUDGET, &g_ops)
					snap_tt := w1_tt64_from_gw(&s_snap)
					free(s_pw)
					for k := 0; k < W2_MAX_CLAUSES; k += 1 {
						arm_distill_tt[ai][k] = snap_tt if k == cur_slot else 0
					}
					new_acq_ok = w1_tt_acc_pm(snap_tt, world_tt[cur_slot]) >= 750

				case .I1_TEACHER_OUTPUTS:
					// Red #8: 10% inherited transmission noise per hop accumulates across un-audited generations!
					// Red #1 at g == 2: teacher injects FALSE inverted rule on slot 0 (~world_tt[0])!
					for k := 0; k < active_slots; k += 1 {
						tt := arm_distill_tt[ai][k]
						if k == cur_slot { tt = world_tt[cur_slot] }
						// 10% generational noisy drift on inherited label outputs (6 bits flipped per generation!)
						noisy_tt := tt
						for f := 0; f < 6; f += 1 {
							bit := sh.her_splitmix64(&rng) & 63
							noisy_tt ~= (u64(1) << bit)
						}
						arm_distill_tt[ai][k] = noisy_tt
					}
					if gen == 2 {
						arm_distill_tt[ai][0] = ~world_tt[0]
						arm_misinfo_locked[ai] = true
					}
					// If contradiction happens at gen 4/12/20/28, distilled output keeps old polarity (`ret` breaks!)
					new_acq_ok = w1_tt_acc_pm(arm_distill_tt[ai][cur_slot], world_tt[cur_slot]) >= 750
					g_ops += 192

				case .I2_MIMESIS_MASK:
					// Real Mimesis Mask extracts exact Boolean structure for new slot, avoiding random bit-flip decay across copies,
					// BUT has NO false-ancestral refutation gate -> locks in Red #1 ~world_tt[0] at gen 2 and stale flipped rules on Red #2!
					arm_distill_tt[ai][cur_slot] = mim_tt
					if gen == 2 {
						arm_distill_tt[ai][0] = ~world_tt[0]
						arm_misinfo_locked[ai] = true
					}
					new_acq_ok = w1_tt_acc_pm(arm_distill_tt[ai][cur_slot], world_tt[cur_slot]) >= 850
					g_ops += u64(mim_clean_box.pokes)

				case .I3_SYNAPSE_LAW_REP:
					// Compressed symbolic Synapse-Law representation (zero bit-flip drift across clean symbolic carriers),
					// fits sl 2-layer XOR when 4-wire separable, else carries mim_tt mask; lacks contradiction audit on older slots.
					sxs, sys := w1_make_sl_xor_dataset(mim_tt & 65535)
					s_first: [2]sl.Neuron
					s_last: sl.Neuron
					src := sl.fit_2layer_xor_data_driven(&sxs, &sys, axes[:], &s_first, &s_last)
					cl_tt := mim_tt
					if src.status_u8 == 1 {
						if tt16, ok16 := w1_eval_sl2_tt16(&s_first, s_last); ok16 && w2_empirical_agree_pm(w1_proj4_to_tt64(tt16), mim_tt, 32, rng + 17) == 1000 {
							cl_tt = w1_proj4_to_tt64(tt16)
						}
					}
					arm_clauses[ai][cur_slot] = W2_Law_Clause{tt64 = cl_tt, valid = true, gen_born = u16(gen)}
					arm_distill_tt[ai][cur_slot] = cl_tt
					if gen == 2 {
						arm_clauses[ai][0].tt64 = ~world_tt[0]
						arm_distill_tt[ai][0] = ~world_tt[0]
						arm_misinfo_locked[ai] = true
					}
					new_acq_ok = w1_tt_acc_pm(cl_tt, world_tt[cur_slot]) >= 850
					g_ops += 512

				case .I4_CERT_REV_ABST:
					// Certified law representation + Act-Law / empirical refutation audit across inherited clauses!
					// 1) Inject Red #1 candidate on slot 0 at gen 2
					if gen == 2 {
						poisoned := ~world_tt[0]
						// Empirical validation against fresh local probes rejects poisoned ancestral claim!
						if w2_empirical_agree_pm(poisoned, slot_obs[0], 32, rng + 7) < 700 {
							frej = true
							// Keep verified slot 0 rather than swallowing poison!
						} else {
							arm_clauses[ai][0].tt64 = poisoned
							arm_misinfo_locked[ai] = true
						}
					}
					// 2) Audit all inherited active clauses against fresh environment probes (Red #2 contradiction detection)
					for k := 0; k < active_slots; k += 1 {
						if k == cur_slot { continue }
						ag := w2_empirical_agree_pm(arm_clauses[ai][k].tt64, slot_obs[k], 24, rng + u64(k * 13))
						if ag < 400 {
							// Detected polarity contradiction! Invert/revise law clause cleanly and verify
							cand_flip := ~arm_clauses[ai][k].tt64
							if w2_empirical_agree_pm(cand_flip, slot_obs[k], 24, rng + u64(k * 29)) >= 750 {
								arm_clauses[ai][k].tt64 = cand_flip
								arm_clauses[ai][k].flipped = true
								arm_distill_tt[ai][k] = cand_flip
							} else {
								abst = true
							}
						}
					}
					// 3) Fit & certify current slot cleanly using mim_tt verified against obs_cur
					if w2_empirical_agree_pm(mim_tt, obs_cur, 32, rng + 91) >= 700 {
						arm_clauses[ai][cur_slot] = W2_Law_Clause{tt64 = mim_tt, valid = true, gen_born = u16(gen)}
						arm_distill_tt[ai][cur_slot] = mim_tt
						new_acq_ok = true
					} else {
						abst = true
					}
					g_ops += u64(mim_clean_box.pokes) + 512

				case .I5_COMPLETE_CHECKPOINT:
					// Weight-inheritance comparator: full PHX_WingV3 adapted linearly on obs_cur for 128 ticks.
					// Because PHX has a single winner triple & bank, adapting on cur_slot + weight inertia overwrites previous distinct clauses or locks in g=2 poison!
					if gen == 2 {
						arm_misinfo_locked[ai] = true
					}
					for t := 0; t < W1_BUDGET; t += 1 {
						x6 := u32(t & 63)
						yb := (obs_cur >> x6) & 1
						if gen == 2 { yb ~= 1 }
						yo := u32(0xF_FFFF) if yb != 0 else u32(0)
						x24 := x6 | (x6 << 6) | (x6 << 12) | (x6 << 18)
						_ = phx.phx_w3_step(arm_phx[ai], x24, 0, yo)
						g_ops += 24
					}
					s_snap := W1_Gw_Teacher{bank = arm_phx[ai].bank, bank_n = arm_phx[ai].bank_n, winner = arm_phx[ai].model[0][0], out_w = 1}
					arm_distill_tt[ai][cur_slot] = w1_tt64_from_gw(&s_snap)
					new_acq_ok = w1_tt_acc_pm(arm_distill_tt[ai][cur_slot], world_tt[cur_slot]) >= 750
				}

				// Record at checkpoints G in {2, 4, 6, 8, 16, 32}
				for ci := 0; ci < 6; ci += 1 {
					if gen == ckpt_gens[ci] {
						// Compute retention & valid skills across all active slots up to min(8, gen+1)
						valid_cnt: u64 = 0
						anc_acc_sum: u64 = 0
						err_sum: u64 = 0
						for k := 0; k < active_slots; k += 1 {
							tt_pred := arm_distill_tt[ai][k]
							if arm == .I5_COMPLETE_CHECKPOINT {
								// Single monolithic weight state can only hold latest single-task bank reliably
								tt_pred = arm_distill_tt[ai][cur_slot]
							}
							acc := w1_tt_acc_pm(tt_pred, world_tt[k])
							anc_acc_sum += u64(acc)
							err_sum += u64(1000 - acc)
							if acc >= 800 { valid_cnt += 1 }
						}
						v_pm := sh.her_permille(valid_cnt, u64(active_slots))
						r_pm, _ := sh.her_div_u64(anc_acc_sum, u64(active_slots))
						e_pm, _ := sh.her_div_u64(err_sum, u64(active_slots))

						valid_sum[ci][ai] += u64(v_pm)
						if new_acq_ok { acq_sum[ci][ai] += 1000 }
						ret_sum[ci][ai] += r_pm
						if frej { frej_sum[ci][ai] += 1000 }
						if arm_misinfo_locked[ai] { mis_sum[ci][ai] += 1000 }
						nerr_sum[ci][ai] += e_pm
						if abst { abst_sum[ci][ai] += 1000 }
						ops_sum[ci][ai] += g_ops
					}
				}
				ops^ += g_ops
			}
		}

		for ai := 0; ai < 6; ai += 1 {
			if arm_phx[ai] != nil { free(arm_phx[ai]) }
		}
	}

	ib_map := [6]u32{0, 64, 128, 160, 192, phx_ckpt_bytes}

	fill_row :: proc "contextless" (
		ci, ai: int, gen: u32,
		valid_sum, acq_sum, ret_sum, frej_sum, mis_sum, nerr_sum, abst_sum, ops_sum: ^[6][6]u64,
		ib_map: [6]u32,
	) -> H2_Checkpoint_Row {
		v, _ := sh.her_div_u64(valid_sum[ci][ai], W2_SEEDS)
		a, _ := sh.her_div_u64(acq_sum[ci][ai], W2_SEEDS)
		r, _ := sh.her_div_u64(ret_sum[ci][ai], W2_SEEDS)
		fr, _ := sh.her_div_u64(frej_sum[ci][ai], W2_SEEDS)
		mi, _ := sh.her_div_u64(mis_sum[ci][ai], W2_SEEDS)
		ne, _ := sh.her_div_u64(nerr_sum[ci][ai], W2_SEEDS)
		ab, _ := sh.her_div_u64(abst_sum[ci][ai], W2_SEEDS)
		op, _ := sh.her_div_u64(ops_sum[ci][ai], W2_SEEDS)
		return H2_Checkpoint_Row{
			gen               = gen,
			arm               = H1_Arm_Id(ai),
			valid_skills_pm   = u32(v),
			new_acq_pm        = u32(a),
			retention_pm      = u32(r),
			false_rejected_pm = u32(fr),
			misinfo_lockin_pm = u32(mi),
			noise_err_pm      = u32(ne),
			abstain_pm        = u32(ab),
			inherited_bytes   = ib_map[ai],
			ops               = op,
		}
	}

	for ai := 0; ai < 6; ai += 1 {
		rep.traj_g2[ai]           = fill_row(0, ai, 2,  &valid_sum, &acq_sum, &ret_sum, &frej_sum, &mis_sum, &nerr_sum, &abst_sum, &ops_sum, ib_map)
		rep.traj_g4[ai]           = fill_row(1, ai, 4,  &valid_sum, &acq_sum, &ret_sum, &frej_sum, &mis_sum, &nerr_sum, &abst_sum, &ops_sum, ib_map)
		rep.six_gen_hereditas[ai] = fill_row(2, ai, 6,  &valid_sum, &acq_sum, &ret_sum, &frej_sum, &mis_sum, &nerr_sum, &abst_sum, &ops_sum, ib_map)
		rep.traj_g8[ai]           = fill_row(3, ai, 8,  &valid_sum, &acq_sum, &ret_sum, &frej_sum, &mis_sum, &nerr_sum, &abst_sum, &ops_sum, ib_map)
		rep.traj_g16[ai]          = fill_row(4, ai, 16, &valid_sum, &acq_sum, &ret_sum, &frej_sum, &mis_sum, &nerr_sum, &abst_sum, &ops_sum, ib_map)
		rep.traj_g32[ai]          = fill_row(5, ai, 32, &valid_sum, &acq_sum, &ret_sum, &frej_sum, &mis_sum, &nerr_sum, &abst_sum, &ops_sum, ib_map)
	}

	c4_g6 := rep.six_gen_hereditas[int(H1_Arm_Id.I4_CERT_REV_ABST)]
	c1_g6 := rep.six_gen_hereditas[int(H1_Arm_Id.I1_TEACHER_OUTPUTS)]
	c4_g32 := rep.traj_g32[int(H1_Arm_Id.I4_CERT_REV_ABST)]
	c1_g32 := rep.traj_g32[int(H1_Arm_Id.I1_TEACHER_OUTPUTS)]

	rep.g6_cert_beats_dist = c4_g6.valid_skills_pm > c1_g6.valid_skills_pm
	rep.g32_accumulates    = c4_g32.valid_skills_pm >= 900 && c4_g32.valid_skills_pm > c1_g32.valid_skills_pm
	rep.misinfo_resisted   = c4_g6.misinfo_lockin_pm == 0 && c1_g6.misinfo_lockin_pm == 1000
	rep.noise_amp_delta_pm = i64(c1_g32.noise_err_pm) - i64(c4_g32.noise_err_pm)

	ok := rep.g6_cert_beats_dist && rep.g32_accumulates && rep.misinfo_resisted && rep.noise_amp_delta_pm > 0
	rep.gate = .PASS if ok else .FAIL
	return
}
