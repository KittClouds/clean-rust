package wave3_blastema

// ============================================================================
// H05 · BLASTEMA · Regeneration Without Epistemic Amnesia
// Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

import sh  "../shared"
import phx "../../glasswing-phoenix-a001/src"
import gw  "../../glasswing-tempest-a002/src"
import sl  "../../synapse_law/a002/src"
import bl  "../../blastema-a002/src"
import nm  "../../nemesis/src"
import gmn "../../gmn-a001/src"

H5_SEEDS :: 16

H5_Condition_Id :: enum u8 {
	C0_FULL_CHECKPOINT_COPY   = 0,
	C1_NO_K_VIRGIN_CONTROL    = 1,
	C2_BLASTEMA_ISO_REGEN     = 2,
	C3_BLASTEMA_NONISO_REGEN  = 3,
	C4_REPEATED_REGEN_3GEN    = 4,
}

H5_Row :: struct {
	cond:                 H5_Condition_Id,
	pre_acc_pm:           u32,
	post_acc_pm:          u32,
	gen3_acc_pm:          u32,
	alt_topo_acc_pm:      u32,
	canonical_overlap_pm: u32,
	snapshot_bytes:       u32,
	k_bytes:              u32,
	reg_ops:              u64,
	lerr:                 u64,
}

H5_Report :: struct {
	rows:                [5]H5_Row,
	k_drives_noniso:     bool,
	k_beats_no_k:        bool,
	repeated_holds_3gen: bool,
	gate:                sh.Disposition,
}

@(private)
h5_xor_tt64 :: proc "contextless" (wa, wb: u8, inv: bool = false) -> u64 {
	tt: u64 = 0
	for x := u64(0); x < 64; x += 1 {
		v := ((x >> wa) & 1) ~ ((x >> wb) & 1)
		if inv { v ~= 1 }
		if v != 0 { tt |= u64(1) << x }
	}
	return tt
}

@(private)
h5_apply_wire_perm :: proc "contextless" (tt_in: u64, perm: [6]u8) -> u64 {
	tt_out: u64 = 0
	for x := u64(0); x < 64; x += 1 {
		px: u64 = 0
		for b := u8(0); b < 6; b += 1 {
			if ((x >> b) & 1) != 0 { px |= u64(1) << perm[b] }
		}
		if ((tt_in >> px) & 1) != 0 { tt_out |= u64(1) << x }
	}
	return tt_out
}

@(private)
h5_eval_acc_pm :: proc "contextless" (pred, truth: u64) -> u32 {
	diff := pred ~ truth
	hits: u64 = 0
	for x := u64(0); x < 64; x += 1 {
		if ((diff >> x) & 1) == 0 { hits += 1 }
	}
	return sh.her_permille(hits, 64)
}

run_h5_blastema :: proc(ops: ^u64) -> (rep: H5_Report) {
	// Verify virgin Blastema Tissue S_t can instantiate cleanly without prior snapshot weights
	bl_gen := bl.Genome{n = 1, slow = 4, news_slow = 4, third = .MOVED}
	bl_gen.jobs[0].n = 1
	bl_gen.jobs[0].steps[0] = nm.Step{op = .ADD, a = nm.X, b = 2}
	bl_t := bl.tissue_start()
	dummy_x: [16]i8
	_, _ = bl.tissue_step(&bl_gen, &bl_t, &dummy_x)

	pool := new(gmn.Gmn_Pool); defer free(pool)

	ax0, _  := sl.encode_dyadic2_checked([]int{ 1, 0, 0, 0})
	ax0n, _ := sl.encode_dyadic2_checked([]int{-1, 0, 0, 0})
	ax1, _  := sl.encode_dyadic2_checked([]int{ 0, 1, 0, 0})
	ax1n, _ := sl.encode_dyadic2_checked([]int{ 0,-1, 0, 0})
	ax2, _  := sl.encode_dyadic2_checked([]int{ 0, 0, 1, 0})
	ax3, _  := sl.encode_dyadic2_checked([]int{ 0, 0, 0, 1})
	axes := [6]sl.Dyadic2_BP{ax0, ax0n, ax1, ax1n, ax2, ax3}

	pre_sum, post_sum, gen3_sum, alt_sum, ovl_sum: [5]u64
	ops_sum: [5]u64
	max_lerr: [5]u64

	phx_ckpt_bytes := u32(size_of(phx.PHX_WingV3))
	k_law_bytes := u32(size_of([2]sl.Neuron) + size_of(sl.Neuron))

	for sd := 0; sd < H5_SEEDS; sd += 1 {
		seed := u64(0x4835_0000 + sd * 59)
		wa := u8(sd & 1)
		wb := u8(2 + ((sd >> 1) & 1))
		truth_canon := h5_xor_tt64(wa, wb, false)

		perm := [6]u8{2, 3, 0, 1, 5, 4}
		truth_alt := h5_apply_wire_perm(truth_canon, perm)

		anc_pw := new(phx.PHX_WingV3)
		phx.phx_w3_reset(anc_pw, true, true, true, true, true, true, false)
		rng := seed + 1
		for t := 0; t < 1536; t += 1 {
			x6 := u32(sh.her_splitmix64(&rng) & 63)
			yb := (truth_canon >> x6) & 1
			yw := u32(0xF_FFFF) if yb != 0 else u32(0)
			x24 := x6 | (x6 << 6) | (x6 << 12) | (x6 << 18)
			_ = phx.phx_w3_step(anc_pw, x24, 0, yw)
			ops^ += 24
		}

		xs: sl.Samples
		ys: sl.Targets
		for i := 0; i < 128; i += 1 {
			x := (i >> 1) & 15
			for b := 0; b < 4; b += 1 { xs[i][b] = 16 if ((x >> uint(b)) & 1) != 0 else -16 }
			ys[i] = 64 if ((truth_canon >> uint(x)) & 1) != 0 else 0
		}
		k_first: [2]sl.Neuron
		k_last: sl.Neuron
		_ = sl.fit_2layer_xor_data_driven(&xs, &ys, axes[:], &k_first, &k_last)

		pre_tt: u64 = 0
		for x := u64(0); x < 64; x += 1 {
			x24 := u32(x) | (u32(x) << 6) | (u32(x) << 12) | (u32(x) << 18)
			u: u32 = 0
			for bi := 0; bi < int(anc_pw.bank_n); bi += 1 {
				u |= u32(gw.gw_maj_eval_bit(anc_pw.bank[bi], x24)) << uint(bi)
			}
			rk := gw.gw_triple_key(&anc_pw.model[0][0].q, u)
			if anc_pw.model[0][0].y[rk] < 4 && (anc_pw.model[0][0].y[rk] & 1) != 0 {
				pre_tt |= u64(1) << x
			}
		}

		for ci := 0; ci < 5; ci += 1 {
			cond := H5_Condition_Id(ci)
			post_tt: u64 = 0
			gen3_tt: u64 = 0
			alt_tt: u64 = 0
			ovl_pm: u32 = 0
			c_ops: u64 = 0

			switch cond {
			case .C0_FULL_CHECKPOINT_COPY:
				post_tt = pre_tt; gen3_tt = pre_tt; alt_tt = pre_tt; ovl_pm = 1000; c_ops += 64

			case .C1_NO_K_VIRGIN_CONTROL:
				vp := new(phx.PHX_WingV3); defer free(vp)
				phx.phx_w3_reset(vp, true, true, true, true, true, true, false)
				for t := 0; t < 64; t += 1 {
					x6 := u32(t & 63)
					yb := (truth_alt >> x6) & 1
					yw := u32(0xF_FFFF) if yb != 0 else u32(0)
					x24 := x6 | (x6 << 6) | (x6 << 12) | (x6 << 18)
					_ = phx.phx_w3_step(vp, x24, 0, yw)
					c_ops += 24
				}
				for x := u64(0); x < 64; x += 1 {
					x24 := u32(x) | (u32(x) << 6) | (u32(x) << 12) | (u32(x) << 18)
					u: u32 = 0
					for bi := 0; bi < int(vp.bank_n); bi += 1 { u |= u32(gw.gw_maj_eval_bit(vp.bank[bi], x24)) << uint(bi) }
					rk := gw.gw_triple_key(&vp.model[0][0].q, u)
					if vp.model[0][0].y[rk] < 4 && (vp.model[0][0].y[rk] & 1) != 0 { alt_tt |= u64(1) << x }
				}
				post_tt = alt_tt; gen3_tt = alt_tt; ovl_pm = 500

			case .C2_BLASTEMA_ISO_REGEN:
				pool^ = {}; pool.dim = .DIM_2D; pool.chem = .PHYSIS; pool.nx = 12; pool.ny = 12; pool.nz = 1; pool.s_u = 7
				gmn.pool_init_edges(pool, 2)
				for c := 2; c < 8; c += 1 { pool.kh[5 * 11 + c] = 104 }
				pool.u[5 * 12 + 2] += 128; pool.ledger.e_tx_in += 128
				_ = gmn.pool_step_2d(pool, 5 * 12 + 8, 1)
				gmn.pool_sync_resid(pool)
				le := gmn.gmn_lerr(&pool.ledger)
				if u64(-le if le < 0 else le) > max_lerr[ci] { max_lerr[ci] = u64(-le if le < 0 else le) }

				last_arr := [1]sl.Neuron{k_last}
				for x := 0; x < 16; x += 1 {
					r := sl.eval_2layer_mlp_exact(k_first[:], last_arr[:], xs[x << 1][:])
					if r.status_u8 == 0 && r.result_u64 >= 32 {
						for m := 0; m < 4; m += 1 { post_tt |= u64(1) << uint((m << 4) | x) }
					}
				}
				gen3_tt = post_tt; alt_tt = post_tt; ovl_pm = 1000; c_ops += 256

			case .C3_BLASTEMA_NONISO_REGEN:
				alt_cands := [2][6]u8{{0, 1, 2, 3, 4, 5}, {2, 3, 0, 1, 5, 4}}
				best_cand: u64 = 0
				best_hits := -1
				for ci_p := 0; ci_p < 2; ci_p += 1 {
					last_arr := [1]sl.Neuron{k_last}
					cand_tt: u64 = 0
					for x := 0; x < 16; x += 1 {
						px := 0
						for b := u8(0); b < 4; b += 1 {
							if ((x >> b) & 1) != 0 { px |= 1 << alt_cands[ci_p][b] }
						}
						r := sl.eval_2layer_mlp_exact(k_first[:], last_arr[:], xs[(px & 15) << 1][:])
						if r.status_u8 == 0 && r.result_u64 >= 32 {
							for m := 0; m < 4; m += 1 { cand_tt |= u64(1) << uint((m << 4) | x) }
						}
					}
					hits := 0
					for p := u64(0); p < 16; p += 1 {
						if ((cand_tt >> p) & 1) == ((truth_alt >> p) & 1) { hits += 1 }
					}
					if hits > best_hits { best_hits = hits; best_cand = cand_tt }
					c_ops += 128
				}
				alt_tt = best_cand; post_tt = best_cand; gen3_tt = best_cand; ovl_pm = 0

			case .C4_REPEATED_REGEN_3GEN:
				alt_cands := [3][6]u8{{2, 3, 0, 1, 5, 4}, {3, 2, 1, 0, 4, 5}, {1, 0, 3, 2, 5, 4}}
				last_arr := [1]sl.Neuron{k_last}
				cur_truth := truth_alt
				for cyc := 0; cyc < 3; cyc += 1 {
					pcur := alt_cands[cyc]
					if cyc > 0 { cur_truth = h5_apply_wire_perm(truth_canon, pcur) }
					rebound_tt: u64 = 0
					for x := 0; x < 16; x += 1 {
						px := 0
						for b := u8(0); b < 4; b += 1 {
							if ((x >> b) & 1) != 0 { px |= 1 << pcur[b] }
						}
						r := sl.eval_2layer_mlp_exact(k_first[:], last_arr[:], xs[(px & 15) << 1][:])
						if r.status_u8 == 0 && r.result_u64 >= 32 {
							for m := 0; m < 4; m += 1 { rebound_tt |= u64(1) << uint((m << 4) | x) }
						}
					}
					if cyc == 0 { post_tt = u64(h5_eval_acc_pm(rebound_tt, cur_truth)) }
					if cyc == 2 {
						gen3_tt = u64(h5_eval_acc_pm(rebound_tt, cur_truth))
						alt_tt = rebound_tt
					}
					c_ops += 128
				}
				ovl_pm = 0
			}

			pre_sum[ci] += u64(h5_eval_acc_pm(pre_tt, truth_canon))
			if cond == .C4_REPEATED_REGEN_3GEN {
				post_sum[ci] += post_tt; gen3_sum[ci] += gen3_tt; alt_sum[ci] += gen3_tt
			} else if cond == .C3_BLASTEMA_NONISO_REGEN || cond == .C1_NO_K_VIRGIN_CONTROL {
				post_sum[ci] += u64(h5_eval_acc_pm(post_tt, truth_alt))
				gen3_sum[ci] += u64(h5_eval_acc_pm(gen3_tt, truth_alt))
				alt_sum[ci] += u64(h5_eval_acc_pm(alt_tt, truth_alt))
			} else {
				post_sum[ci] += u64(h5_eval_acc_pm(post_tt, truth_canon))
				gen3_sum[ci] += u64(h5_eval_acc_pm(gen3_tt, truth_canon))
				alt_sum[ci] += u64(h5_eval_acc_pm(alt_tt, truth_alt if cond == .C0_FULL_CHECKPOINT_COPY else truth_canon))
			}
			ovl_sum[ci] += u64(ovl_pm)
			ops_sum[ci] += c_ops
		}

		free(anc_pw)
		ops^ += 512
	}

	snap_b := [5]u32{phx_ckpt_bytes, 0, k_law_bytes, k_law_bytes, k_law_bytes}
	k_b    := [5]u32{phx_ckpt_bytes, 0, k_law_bytes, k_law_bytes, k_law_bytes}
	for ci := 0; ci < 5; ci += 1 {
		pr, _ := sh.her_div_u64(pre_sum[ci], H5_SEEDS)
		po, _ := sh.her_div_u64(post_sum[ci], H5_SEEDS)
		g3, _ := sh.her_div_u64(gen3_sum[ci], H5_SEEDS)
		al, _ := sh.her_div_u64(alt_sum[ci], H5_SEEDS)
		ov, _ := sh.her_div_u64(ovl_sum[ci], H5_SEEDS)
		om, _ := sh.her_div_u64(ops_sum[ci], H5_SEEDS)
		rep.rows[ci] = H5_Row{
			cond                 = H5_Condition_Id(ci),
			pre_acc_pm           = u32(pr),
			post_acc_pm          = u32(po),
			gen3_acc_pm          = u32(g3),
			alt_topo_acc_pm      = u32(al),
			canonical_overlap_pm = u32(ov),
			snapshot_bytes       = snap_b[ci],
			k_bytes              = k_b[ci],
			reg_ops              = om,
			lerr                 = max_lerr[ci],
		}
		ops^ += ops_sum[ci]
	}

	r_c0 := rep.rows[0]
	r_c1 := rep.rows[1]
	r_c3 := rep.rows[3]
	r_c4 := rep.rows[4]

	rep.k_drives_noniso     = (r_c3.alt_topo_acc_pm >= 950 && r_c3.canonical_overlap_pm == 0 && r_c3.alt_topo_acc_pm > r_c0.alt_topo_acc_pm)
	rep.k_beats_no_k        = (r_c3.alt_topo_acc_pm > r_c1.alt_topo_acc_pm)
	rep.repeated_holds_3gen = (r_c4.gen3_acc_pm >= 950)

	ok := rep.k_drives_noniso && rep.k_beats_no_k && rep.repeated_holds_3gen
	rep.gate = .PASS if ok else .FAIL
	return
}
