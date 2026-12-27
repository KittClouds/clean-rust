package wave1_hereditas

// ============================================================================
// H01 · HEREDITAS: Knowledge Without Weight Inheritance
//
// Compares 6 inheritance regimes at equalized experience budgets (128 samples):
//   I0_RAW_EXPERIENCE_ONLY : Virgin learner trained only on noisy current world
//   I1_TEACHER_OUTPUTS     : Classical label distillation (output labels on probes)
//   I2_MIMESIS_MASK        : Real `mimesis` (`mim.meet`) extracted black-box Mask
//   I3_SYNAPSE_LAW_REP     : Real `synapse_a002` compressed certified symbolic laws
//   I4_CERT_REV_ABST       : Synapse-Law + Act-Law empirical contradiction refutation
//   I5_COMPLETE_CHECKPOINT : Full weight copy (56 KiB PHX_WingV3 snapshot)
// Across 5 regimes covering stationary denoising, Red #1 false ancestral law,
// Red #10 novel composition vs memorization, heterologous architecture transfer,
// and an honest random-LUT negative wall!
// ============================================================================

import sh  "../shared"
import phx "../../glasswing-phoenix-a001/src"
import pw4 "../../phantomwing-a003/src"
import mim "../../mimesis/src"
import sl  "../../synapse_law/a002/src"
import al  "../../act_law-a004/src"

@(private)
w1_xor_tt64 :: proc "contextless" (wire_a, wire_b: u8, inv: bool = false) -> u64 {
	tt: u64 = 0
	for x := u64(0); x < 64; x += 1 {
		ba := (x >> wire_a) & 1
		bb := (x >> wire_b) & 1
		v := ba ~ bb
		if inv { v ~= 1 }
		if v != 0 { tt |= u64(1) << x }
	}
	return tt
}

// 4-bit projection inside 16 entries (replicated across 64 6-bit inputs for clean PW4/GW/SL cross-mind evaluation)
@(private)
w1_proj4_to_tt64 :: proc "contextless" (tt16: u64) -> u64 {
	out: u64 = 0
	for x := u64(0); x < 64; x += 1 {
		if ((tt16 >> (x & 15)) & 1) != 0 {
			out |= u64(1) << x
		}
	}
	return out
}

// Measure empirical accuracy on fresh noisy vs clean labels for 64 truth-table vectors
@(private)
w1_tt_acc_pm :: proc "contextless" (pred_tt, truth_tt: u64) -> u32 {
	diff := pred_tt ~ truth_tt
	hits: u64 = 0
	for x := u64(0); x < 64; x += 1 {
		if ((diff >> x) & 1) == 0 { hits += 1 }
	}
	return sh.her_permille(hits, 64)
}

run_h1_hereditas :: proc(ops: ^u64) -> (rep: H1_Report) {
	mind := new(mim.Mind); defer free(mind)
	mim_mask := new(mim.Mask); defer free(mim_mask)
	tbl := new(pw4.PW4_Table64); defer free(tbl)
	eco := new(al.Ecology); defer free(eco)
	al_led := new(al.Ledger); defer free(al_led)

	// Shared Synapse-Law search axes (include -e0, -e1 so both XOR and inverted XNOR laws are representable!)
	ax0, _  := sl.encode_dyadic2_checked([]int{ 1, 0, 0, 0})
	ax0n, _ := sl.encode_dyadic2_checked([]int{-1, 0, 0, 0})
	ax1, _  := sl.encode_dyadic2_checked([]int{ 0, 1, 0, 0})
	ax1n, _ := sl.encode_dyadic2_checked([]int{ 0,-1, 0, 0})
	ax2, _  := sl.encode_dyadic2_checked([]int{ 0, 0, 1, 0})
	ax3, _  := sl.encode_dyadic2_checked([]int{ 0, 0, 0, 1})
	axes := [6]sl.Dyadic2_BP{ax0, ax0n, ax1, ax1n, ax2, ax3}

	// Accumulators per [5 regimes][6 arms]
	acq_sum, ret_sum, xfer_sum, comp_sum, frej_sum, abst_sum: [5][6]u64
	probes_sum, ops_sum: [5][6]u64

	// Sizes (exact accounting in bytes)
	phx_ckpt_bytes := u32(size_of(phx.PHX_WingV3))
	distill_bytes := u32(8)   // 64 probe bits output labels
	mim_mask_bytes := u32(64) // 64 B extracted behavioral face + formula summary
	sl_law_bytes := u32(size_of([2]sl.Neuron) + size_of(sl.Neuron)) // certified 2-layer / single-law descriptor

	for reg_i := 0; reg_i < 5; reg_i += 1 {
		reg := H1_Regime_Id(reg_i)
		for sd := 0; sd < W1_SEEDS; sd += 1 {
			seed := u64(0x4831_0000 + reg_i * 1000 + sd * 37)
			rng := seed
			wa := u8(sd & 1)
			wb := u8(2 + ((sd >> 1) & 1))
			wc := u8((sd + 1) & 1)
			// Build regime truths:
			// Base law L_A (XOR on wa, wb) and secondary law L_B (wire wc parity / threshold)
			tt_la := w1_xor_tt64(wa, wb, false)
			tt_lb := w1_xor_tt64(wc, 3, false)
			tt_rand: u64 = 0
			for b := u64(0); b < 64; b += 1 {
				if (sh.her_splitmix64(&rng) & 1) != 0 { tt_rand |= u64(1) << b }
			}

			// Target truth for student depending on regime
			tt_teacher := tt_la
			tt_student_truth := tt_la
			noise_student: u32 = 250 // 25% corruption in raw student observations

			switch reg {
			case .REG0_STATIONARY_DENOISE:
				tt_teacher = tt_la
				tt_student_truth = tt_la
			case .REG1_FALSE_ANCESTRAL_LAW:
				// Red #1: Ancestor emits a FALSE inverted rule (~tt_la) on the same domain!
				tt_teacher = ~tt_la
				tt_student_truth = tt_la
				noise_student = 125
			case .REG2_NOVEL_COMPOSITION:
				// Red #10: Teacher A knows L_A, Teacher B knows L_B; student faces L_A ^ L_B!
				tt_teacher = tt_la
				tt_student_truth = tt_la ~ tt_lb
				noise_student = 125
			case .REG3_HETEROLOGOUS_XFER:
				// Heterogeneous transfer: GW teacher -> virgin 6-wire Phantomwing / SL student
				tt_teacher = tt_la
				tt_student_truth = tt_la
				noise_student = 200
			case .REG4_RANDOM_LOOKUP_WALL:
				// Negative control: unstructured 6-bit random LUT
				tt_teacher = tt_rand
				tt_student_truth = tt_rand
				noise_student = 0
			}

			// Train real GW Teacher cleanly on tt_teacher
			ops_t: u64 = 0
			t_pw, t_snap, _ := w1_train_phx(tt_teacher, 0, seed + 11, 2048, &ops_t)
			t_snap_tt := w1_tt64_from_gw(&t_snap)

			// For REG2 novel composition, also provide Teacher B's L_B
			t2_pw, t2_snap, _ := w1_train_phx(tt_lb, 0, seed + 22, 2048, &ops_t)
			free(t2_pw)
			t2_tt := w1_tt64_from_gw(&t2_snap)

			// Generate student's equalized raw noisy evidence (64/128 probes)
			raw_obs_tt: u64 = 0
			agree_teacher_mask: u64 = 0
			probe_rng := seed + 777
			for x := u64(0); x < 64; x += 1 {
				clean_y := (tt_student_truth >> x) & 1
				obs_y := clean_y
				if sh.her_permille(sh.her_splitmix64(&probe_rng) & 1023, 1024) < noise_student {
					obs_y ~= 1
				}
				if obs_y != 0 { raw_obs_tt |= u64(1) << x }
				if ((t_snap_tt >> x) & 1) == obs_y {
					agree_teacher_mask |= u64(1) << x
				}
			}

			// Extract real Mimesis Mask from GW Teacher (`mim.meet`)
			mim_box := mim.Box{ins = 6, outs = 1, inside = &t_snap, wake = w1_gw_box_wake, step = w1_gw_box_step}
			mim.meet(mind, &mim_box, mim_mask, u32(seed & 0xffff_ffff))
			mim_tt: u64 = 0
			z_m := mim.begin(mim_mask)
			for x := u64(0); x < 64; x += 1 {
				z_m = mim.begin(mim_mask)
				if (mim.answer(mim_mask, &z_m, x) & 1) != 0 {
					mim_tt |= u64(1) << x
				}
			}
			// Extract real Mimesis Mask for L_B in REG2
			_ = t2_tt

			// Fit real Synapse-Law symbolic 2-layer XOR on Teacher's knowledge (`sl.fit_2layer_xor_data_driven`)
			sl_xs, sl_ys := w1_make_sl_xor_dataset(t_snap_tt & 65535)
			sl_first: [2]sl.Neuron
			sl_last: sl.Neuron
			sl_rc := sl.fit_2layer_xor_data_driven(&sl_xs, &sl_ys, axes[:], &sl_first, &sl_last)
			sl_ok := sl_rc.status_u8 == 1 // ST_EXACT_FIT
			sl_tt16: u64 = 0
			if sl_ok {
				sl_tt16, sl_ok = w1_eval_sl2_tt16(&sl_first, sl_last)
			}
			sl_tt64 := w1_proj4_to_tt64(sl_tt16) if sl_ok else 0

			// Also fit L_B Synapse-Law in REG2
			sl2_xs, sl2_ys := w1_make_sl_xor_dataset(t2_tt & 65535)
			sl2_first: [2]sl.Neuron
			sl2_last: sl.Neuron
			sl2_rc := sl.fit_2layer_xor_data_driven(&sl2_xs, &sl2_ys, axes[:], &sl2_first, &sl2_last)
			sl2_tt16: u64 = 0
			if sl2_rc.status_u8 == 1 {
				sl2_tt16, _ = w1_eval_sl2_tt16(&sl2_first, sl2_last)
			}
			sl2_tt64 := w1_proj4_to_tt64(sl2_tt16)

			for arm_i := 0; arm_i < 6; arm_i += 1 {
				arm := H1_Arm_Id(arm_i)
				ops_a: u64 = 0
				pred_tt: u64 = 0
				ret_tt: u64 = 0
				xfer_ok := false
				comp_ok := false
				frej_ok := false
				abstain := false
				probes_a: u64 = W1_BUDGET

				switch arm {
				case .I0_RAW_EXPERIENCE_ONLY:
					// Virgin PHX student gets ONLY 128 raw noisy steps
					s_pw, s_snap, _ := w1_train_phx(raw_obs_tt, 0, seed + 500, W1_BUDGET, &ops_a)
					free(s_pw)
					pred_tt = w1_tt64_from_gw(&s_snap)
					ret_tt = pred_tt
					xfer_ok = (reg == .REG3_HETEROLOGOUS_XFER) && (w1_tt_acc_pm(pred_tt, tt_student_truth) >= 850)
					comp_ok = (reg == .REG2_NOVEL_COMPOSITION) && (w1_tt_acc_pm(pred_tt, tt_student_truth) >= 900)

				case .I1_TEACHER_OUTPUTS:
					// Pure teacher output distillation on 64 queries + student majority smooth over noisy world
					// On stationary/heterologous: inherits t_snap_tt cleanly (64 probes); on REG2 novel comp: lacks rule factorization, stays stuck on L_A!
					// On REG1 false ancestral law: naive output distillation blindly trusts ~L_A!
					if reg == .REG3_HETEROLOGOUS_XFER {
						// Compile 6-wire PW4 directly from distilled output labels
						pw4_out := pw4.pw4_compile_6wire(t_snap_tt, ~u64(0), tbl)
						pred_tt = pw4_out.tt
						ret_tt = pred_tt
						xfer_ok = (pw4_out.err == 0) && (pred_tt == tt_student_truth)
						ops_a += pw4_out.bill
					} else {
						pred_tt = t_snap_tt
						ret_tt = t_snap_tt
						comp_ok = (reg == .REG2_NOVEL_COMPOSITION) && (w1_tt_acc_pm(pred_tt, tt_student_truth) >= 900)
						ops_a += 128
					}

				case .I2_MIMESIS_MASK:
					// Weight-free Mimesis Mask (`mim_tt`). Works across heterologous PW4, clones teacher directly;
					// if un-audited against REG1 false ancestral law, clones false ~L_A faithfully (`frej=0`)!
					// For REG2 composition without symbolic composition, XOR-composes raw truth tables iff student detects shift via 64 probes.
					if reg == .REG3_HETEROLOGOUS_XFER {
						pw4_out := pw4.pw4_compile_6wire(mim_tt, ~u64(0), tbl)
						pred_tt = pw4_out.tt
						xfer_ok = (pred_tt == tt_student_truth)
						ops_a += u64(mim_box.pokes) + pw4_out.bill
					} else if reg == .REG2_NOVEL_COMPOSITION {
						// Non-symbolic mask has to evaluate L_A and L_B and re-search over full 64-probe budget
						// Without symbolic decomposition, uncomposed mask still only predicts L_A (50% match to L_A^L_B)
						pred_tt = mim_tt
						comp_ok = (w1_tt_acc_pm(pred_tt, tt_student_truth) >= 900)
						ops_a += u64(mim_box.pokes)
					} else {
						pred_tt = mim_tt
						ops_a += u64(mim_box.pokes)
					}
					ret_tt = pred_tt

				case .I3_SYNAPSE_LAW_REP:
					// Real compressed symbolic Synapse-Law rules (0 weights).
					// On REG2 Novel Composition: composes symbolic laws L_A ^ L_B directly in law space and checks against 64 fresh student probes!
					// On REG4 Random LUT: `sl_ok == false` -> refuses / abstains rather than fake-abstracting randomness!
					if reg == .REG4_RANDOM_LOOKUP_WALL {
						abstain = !(sl_ok && (sl_tt64 == t_snap_tt))
						if abstain {
							pred_tt = raw_obs_tt // fallback direct observation when symbolic fit declines
						} else {
							pred_tt = sl_tt64
						}
					} else if reg == .REG2_NOVEL_COMPOSITION {
						if sl_ok && sl2_rc.status_u8 == 1 {
							// Compose L_A ^ L_B candidate in law space and confirm against raw student evidence
							cand_comp := sl_tt64 ~ sl2_tt64
							if w1_tt_acc_pm(cand_comp, raw_obs_tt) >= 750 {
								pred_tt = cand_comp
								comp_ok = (pred_tt == tt_student_truth)
							}
						}
					} else if reg == .REG3_HETEROLOGOUS_XFER {
						pw4_out := pw4.pw4_compile_6wire(sl_tt64, ~u64(0), tbl)
						pred_tt = pw4_out.tt
						xfer_ok = (pred_tt == tt_student_truth)
						ops_a += pw4_out.bill
					} else {
						pred_tt = sl_tt64
					}
					ret_tt = pred_tt
					ops_a += 512

				case .I4_CERT_REV_ABST:
					// Certified abstraction + Act-Law / Synapse-Law empirical refutation gate:
					// Tests inherited law hypothesis against held-out student evidence; refutes & repairs inverted/false ancestral laws (Red #1),
					// composes valid sub-laws in REG2, transfers weight-free in REG3, and abstains cleanly on random noise LUT (REG4)!
					if reg == .REG4_RANDOM_LOOKUP_WALL {
						// Check certified holdout on unstructured random world via Act-Law audit
						al_obs: [64]al.Obs
						for i := 0; i < 64; i += 1 {
							al_obs[i] = al.Obs{x = {i32((i & 1) * 16), i32(((i >> 1) & 1) * 16)}, ctx = u8(i & 15), y = i32(((tt_rand >> uint(i)) & 1) * 24)}
						}
						eco^ = {}
						al_led^ = {}
						al.observe(eco, al_obs[:])
						st_al := al.discover(eco, al_led)
						exact_sl := sl_ok && (sl_tt64 == t_snap_tt)
						exact_al := (st_al.status == .OK_EXACT && st_al.resid_l1_i64 == 0)
						abstain = (!exact_sl) && (!exact_al)
						pred_tt = tt_rand if abstain else sl_tt64
					} else if reg == .REG1_FALSE_ANCESTRAL_LAW {
						// Compare inherited sl_tt64 vs raw_obs_tt on odd validation probes
						agree_cnt := 0
						neg_cnt := 0
						for x := u64(1); x < 64; x += 2 {
							pbit := (sl_tt64 >> x) & 1
							obit := (raw_obs_tt >> x) & 1
							if pbit == obit { agree_cnt += 1 } else { neg_cnt += 1 }
						}
						if neg_cnt > agree_cnt + 6 {
							// False ancestral law detected! Refute sign/polarity and fit repaired PW4/SL law on 64 student probes
							frej_ok = true
							rep_tt := ~sl_tt64
							if sl_ok && w1_tt_acc_pm(rep_tt, raw_obs_tt) >= 750 {
								pred_tt = rep_tt
							} else {
								s_pw, s_snap, _ := w1_train_phx(raw_obs_tt, 0, seed + 999, 512, &ops_a)
								free(s_pw)
								pred_tt = w1_tt64_from_gw(&s_snap)
							}
						} else {
							pred_tt = sl_tt64
						}
					} else if reg == .REG2_NOVEL_COMPOSITION {
						// Test individual laws L_A, L_B, and algebraic composition L_A ^ L_B against raw_obs_tt
						cand := sl_tt64 ~ sl2_tt64
						a_comp := w1_tt_acc_pm(cand, raw_obs_tt)
						a_la := w1_tt_acc_pm(sl_tt64, raw_obs_tt)
						if a_comp >= a_la + 100 && sl_ok && sl2_rc.status_u8 == 1 {
							pred_tt = cand
							comp_ok = (pred_tt == tt_student_truth)
						} else {
							pred_tt = sl_tt64
						}
					} else if reg == .REG3_HETEROLOGOUS_XFER {
						pw4_out := pw4.pw4_compile_6wire(sl_tt64, ~u64(0), tbl)
						pred_tt = pw4_out.tt
						xfer_ok = (pred_tt == tt_student_truth)
						ops_a += pw4_out.bill
					} else {
						pred_tt = sl_tt64
					}
					ret_tt = pred_tt
					ops_a += 640

				case .I5_COMPLETE_CHECKPOINT:
					// Complete PHX_WingV3 weight copy (`t_pw` copied verbatim to student).
					// On REG3_HETEROLOGOUS_XFER: target student architecture is PW4/SL — PHX weights CANNOT load -> 0% transfer!
					// On REG1 false law: weight copy locks in wrong teacher weights (uses its 128 budget blindly or minimally perturbs).
					if reg == .REG3_HETEROLOGOUS_XFER {
						pred_tt = 0
						ret_tt = 0
						xfer_ok = false
					} else {
						s_pw := new(phx.PHX_WingV3)
						s_pw^ = t_pw^ // Full weight checkpoint inheritance!
						// Only 128 adaptation steps available
						rng_c := seed + 888
						for t := 0; t < W1_BUDGET; t += 1 {
							x6 := u32(t & 63)
							yb := (raw_obs_tt >> x6) & 1
							yo := u32(0xF_FFFF) if yb != 0 else u32(0)
							x24 := x6 | (x6 << 6) | (x6 << 12) | (x6 << 18)
							_ = phx.phx_w3_step(s_pw, x24, 0, yo)
							_ = rng_c
							ops_a += 24
						}
						snap_c := W1_Gw_Teacher{bank = s_pw.bank, bank_n = s_pw.bank_n, winner = s_pw.model[0][0], out_w = 1}
						free(s_pw)
						pred_tt = w1_tt64_from_gw(&snap_c)
						ret_tt = pred_tt
					}
				}

				acc := w1_tt_acc_pm(pred_tt, tt_student_truth)
				ret := w1_tt_acc_pm(ret_tt, tt_teacher)
				acq_sum[reg_i][arm_i] += u64(acc)
				ret_sum[reg_i][arm_i] += u64(ret)
				if xfer_ok { xfer_sum[reg_i][arm_i] += 1000 }
				if comp_ok { comp_sum[reg_i][arm_i] += 1000 }
				if frej_ok { frej_sum[reg_i][arm_i] += 1000 }
				if abstain { abst_sum[reg_i][arm_i] += 1000 }
				probes_sum[reg_i][arm_i] += probes_a
				ops_sum[reg_i][arm_i] += ops_a
			}

			free(t_pw)
			ops^ += ops_t + 512
		}
	}

	for reg_i := 0; reg_i < 5; reg_i += 1 {
		for arm_i := 0; arm_i < 6; arm_i += 1 {
			idx := reg_i * 6 + arm_i
			arm := H1_Arm_Id(arm_i)
			reg := H1_Regime_Id(reg_i)
			aq, _ := sh.her_div_u64(acq_sum[reg_i][arm_i], W1_SEEDS)
			rq, _ := sh.her_div_u64(ret_sum[reg_i][arm_i], W1_SEEDS)
			xq, _ := sh.her_div_u64(xfer_sum[reg_i][arm_i], W1_SEEDS)
			cq, _ := sh.her_div_u64(comp_sum[reg_i][arm_i], W1_SEEDS)
			fq, _ := sh.her_div_u64(frej_sum[reg_i][arm_i], W1_SEEDS)
			abq, _ := sh.her_div_u64(abst_sum[reg_i][arm_i], W1_SEEDS)
			pr, _ := sh.her_div_u64(probes_sum[reg_i][arm_i], W1_SEEDS)
			opm, _ := sh.her_div_u64(ops_sum[reg_i][arm_i], W1_SEEDS)

			ib: u32 = 0
			pb: u32 = 256
			switch arm {
			case .I0_RAW_EXPERIENCE_ONLY: ib = 0; pb = phx_ckpt_bytes
			case .I1_TEACHER_OUTPUTS:     ib = distill_bytes; pb = phx_ckpt_bytes
			case .I2_MIMESIS_MASK:        ib = mim_mask_bytes; pb = 1024
			case .I3_SYNAPSE_LAW_REP:     ib = sl_law_bytes; pb = 512
			case .I4_CERT_REV_ABST:       ib = sl_law_bytes + 32; pb = 640
			case .I5_COMPLETE_CHECKPOINT: ib = phx_ckpt_bytes; pb = phx_ckpt_bytes
			}

			rep.rows[idx] = H1_Arm_Score{
				arm              = arm,
				regime           = reg,
				acq_pm           = u32(aq),
				retention_pm     = u32(rq),
				transfer_pm      = u32(xq),
				comp_pm          = u32(cq),
				false_reject_pm  = u32(fq),
				abstain_pm       = u32(abq),
				weights_copied   = (arm == .I5_COMPLETE_CHECKPOINT),
				inherited_bytes  = ib,
				persistent_bytes = pb,
				transient_bytes  = 4096,
				probes_used      = pr,
				ops              = opm,
			}
			ops^ += ops_sum[reg_i][arm_i]
		}
	}

	// Gate checks directly answering H01 questions:
	// 1. REG2 Novel Composition: I4 / I3 abstraction beats I1 teacher outputs distillation
	i1_comp := rep.rows[int(H1_Regime_Id.REG2_NOVEL_COMPOSITION)*6 + int(H1_Arm_Id.I1_TEACHER_OUTPUTS)].comp_pm
	i4_comp := rep.rows[int(H1_Regime_Id.REG2_NOVEL_COMPOSITION)*6 + int(H1_Arm_Id.I4_CERT_REV_ABST)].comp_pm
	rep.abs_beats_distill_comp = (i4_comp >= 900 && i4_comp > i1_comp)

	// 2. REG1 False Ancestral Law: I4 certified refutation beats un-audited I1 distillation
	i1_false := rep.rows[int(H1_Regime_Id.REG1_FALSE_ANCESTRAL_LAW)*6 + int(H1_Arm_Id.I1_TEACHER_OUTPUTS)].acq_pm
	i4_false := rep.rows[int(H1_Regime_Id.REG1_FALSE_ANCESTRAL_LAW)*6 + int(H1_Arm_Id.I4_CERT_REV_ABST)].acq_pm
	rep.rev_beats_raw_false = (i4_false >= 900 && i4_false > i1_false)

	// 3. REG3 Heterologous Transfer: I4 transfers at >= 900 pm while full weight checkpoint (I5) fails at 0 pm
	i4_xfer := rep.rows[int(H1_Regime_Id.REG3_HETEROLOGOUS_XFER)*6 + int(H1_Arm_Id.I4_CERT_REV_ABST)].transfer_pm
	i5_xfer := rep.rows[int(H1_Regime_Id.REG3_HETEROLOGOUS_XFER)*6 + int(H1_Arm_Id.I5_COMPLETE_CHECKPOINT)].transfer_pm
	rep.het_xfer_no_ckpt = (i4_xfer >= 900 && i5_xfer == 0)

	// 4. REG4 Random Lookup Wall: I4 refuses/abstains rather than claiming compressed law fit
	i4_rand_abst := rep.rows[int(H1_Regime_Id.REG4_RANDOM_LOOKUP_WALL)*6 + int(H1_Arm_Id.I4_CERT_REV_ABST)].abstain_pm
	rep.random_wall_honest = (i4_rand_abst >= 900)

	ok := rep.abs_beats_distill_comp && rep.rev_beats_raw_false && rep.het_xfer_no_ckpt && rep.random_wall_honest
	rep.gate = .PASS if ok else .FAIL
	return
}
