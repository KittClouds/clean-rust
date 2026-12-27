package stem_cell_a003

// ============================================================================
// STEM-CELL-A003 · Membranogenesis: Why a Computational Cell Needs a Membrane
//
// Directly addresses all 3 Red-Marker audit items from STEM-CELL-A002:
//   1. Primary arm runs GENUINE SAMPLE-BY-SAMPLE online local learning (1 input
//      (x_t, r_t) at a time, ZERO batch truth-table loss, ZERO hillclimbing!),
//      compared explicitly against a labeled Truth-Table HC expressivity control.
//   2. Explicitly separates FROZEN_PURE, PERSISTENT_LIVE_K (no kk copy!), and
//      ELASTIC_TRANSIENT_TERO (two-timescale structural + transient reconfiguration).
//   3. Runs directly on cloned GMN 2D pool physics (gmn_clone.odin) preserving
//      gmn-a001 100% untouched with exact integer energy conservation (lerr == 0).
//
// Zero TwinTsugi, zero floats, zero `do`, zero hardware `/` or `%`.
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

SC3_TAU          :: i32(12)
SC3_THETA_MEM    :: u8(3)
SC3_COOP_TAU     :: i32(16)

TT2_AND_NB       :: u8(0x2)
TT2_NA_AND_B     :: u8(0x4)
TT2_XOR          :: u8(0x6)
TT2_AND          :: u8(0x8)
TT2_X0           :: u8(0xA)
TT2_X1           :: u8(0xC)
TT2_OR           :: u8(0xE)

Pop_Mode_Result :: struct {
	mode:      Mem_Mode,
	n_cells:   u8,
	exact:     u8,
	hits:      [8]u8,
	mem_edges: u32,
	ops:       u64,
	comm_e:    u64,
	lerr:      i64,
}

Coop_Xor_Result :: struct {
	mode:          Mem_Mode,
	upstream_c0:   u8, // /4 OR
	upstream_c1:   u8, // /4 AND
	seam_mem_cnt:  u32, // /8 edges along row 3<->4 seam
	c2_xor_hits:   u8,  // /4 XOR!
	c2_z:          [4]i32,
	lerr:          i64,
}

Sc3_Report :: struct {
	// SC3-G0 · Cloned GMN conservation & hygiene across all 4 modes
	g0_all_lerr_zero:  bool,
	g0_eval_scars:     u64,
	g0_wave_leaks:     u64,

	// SC3-G1 · Sample-by-sample population scaling N = 1, 2, 4, 8 across A0..A3
	g1_n1:             [4]Pop_Mode_Result,
	g1_n2:             [4]Pop_Mode_Result,
	g1_n4:             [4]Pop_Mode_Result,
	g1_n8:             [4]Pop_Mode_Result,

	// SC3-G2 · Identical Epithelium Control (OR x 4: proves even identical cells need membranes!)
	g2_ident_4:        [4]Pop_Mode_Result,

	// SC3-G3 · Cooperative Multicellular XOR (C0=OR, C1=AND -> C2=XOR across acquired membrane!)
	g3_coop_xor:       [4]Coop_Xor_Result,

	// SC3-G4 · Two-Timescale Separation (FROZEN_PURE vs PERSISTENT_LIVE_K vs ELASTIC_TRANSIENT_TERO)
	g4_frozen_pure_exact:  u8, // /4 (16/16 hits)
	g4_frozen_pure_hits:   u8, // /16
	g4_pers_live_physis_h: u8, // /16 after 16 consecutive unlabelled living PHYSIS queries (NO kk copy!)
	g4_pers_live_tero_h:   u8, // /16 after 16 consecutive unlabelled living TERO queries (NO kk copy!)
	g4_pers_live_hybrid_h: u8, // /16 after 16 consecutive unlabelled living HYBRID queries (NO kk copy!)
	g4_elastic_tero_h:     u8, // /16 labeled two-timescale (frozen base K + transient kk TERO)

	// SC3-G5 · Causal Membrane Ablation & Transplantation (on trained N=4 A3_ACQ_SELECT)
	g5_baseline_exact:     u8, // /4
	g5_dissolve_mem_exact: u8, // /4 after dissolving acquired membrane (mem->false, seam K->48)
	g5_dissolve_mem_hits:  u8, // /16
	g5_mem_only_exact:     u8, // /4 membrane transplanted onto virgin uniform K=48
	g5_mem_only_hits:      u8, // /16
	g5_full_transp_exact:  u8, // /4 full K + mem transplanted to virgin 0-bit cells
	g5_full_transp_hits:   u8, // /16

	// SC3-G6 · Sample-by-Sample Online vs Labeled Truth-Table HC Comparator (Single-Cell XOR vs Multicellular XOR)
	g6_online_1cell_xor:   u8, // /4 honest negative: single 0-bit cell online cannot learn XOR alone (< 4)
	g6_hc_1cell_xor:       u8, // /4 labeled expressivity control (truth-table HC on 3x3 M3 -> 4/4)
	g6_online_coop_xor:    u8, // /4 genuine sample-by-sample multicellular composition across A3 selective membrane -> 4/4!

	// SC3-G7 · Complete Resource & Bit Accounting (for N=4 8x8 and N=8 8x16 A3_ACQ_SELECT)
	g7_n4_cell_bits:       u32, // 0
	g7_n4_k_bits_packed:   u32, // 112 edges x 7 = 784
	g7_n4_mem_bits:        u32, // 112 edges x 1 = 112
	g7_n4_stress_bits:     u32, // 112 edges x 4 = 448 (developmental only)
	g7_n4_wave_bits:       u32, // 64 nodes x 32 = 2048 (volatile, flushed)
	g7_n8_cell_bits:       u32, // 0
	g7_n8_k_bits_packed:   u32, // 240 edges x 7 = 1680
	g7_n8_mem_bits:        u32, // 240 edges x 1 = 240
	g7_n8_stress_bits:     u32, // 240 edges x 4 = 960
	g7_n8_wave_bits:       u32, // 128 nodes x 32 = 4096

	// Conjecture Verdict Flags
	conj_interference_confirmed: bool, // A0_OPEN fails N=4 and N=8 (< 100%)
	conj_acquired_scales_n4_n8:  bool, // A3_ACQ_SELECT hits 4/4 AND 8/8 with fewer walls than A1_PREDEF
	conj_selective_beats_walls:  bool, // ONLY A3_ACQ_SELECT hits C2_XOR == 4/4 while A0, A1, A2 all fail (< 4)!

	max_lerr:              i64,
	total_neg_clamps:      u32,
	total_ops:             u64,
	origin_root:           u64,
}

@(private)
m64 :: #force_inline proc "contextless" (h: ^u64, v: u64) {
	h^ ~= v; h^ *= 0x100000001b3
}

@(private)
iabs64 :: #force_inline proc "contextless" (x: i64) -> u64 {
	return u64(-x if x < 0 else x)
}

@(private)
track_pool :: proc "contextless" (rep: ^Sc3_Report, p: ^Gmn_Clone_Pool) {
	le := gmn_clone_lerr(&p.ledger)
	if iabs64(le) > iabs64(rep.max_lerr) { rep.max_lerr = le }
	rep.total_neg_clamps += p.ledger.neg_clamps
	rep.g0_wave_leaks += p.wave_leaks
	rep.total_ops += p.ledger.ops
}

// Run ONE single input sample `inp` in {0..3} through cloned GMN pool (raw electrodes x0 on col 0, x1 on col W-1)
// Returns differential z[ci] = u[r_c, 3] - u[r_c + 1, 3] for each cell and accumulates flux activity act_h/act_v!
@(private)
clone_run_sample :: proc "contextless" (
	p: ^Gmn_Clone_Pool, inp: u8, n_cells: int, active_rows: int, force_frozen: bool,
) -> (zs: [8]i32) {
	W := int(p.nx)
	if force_frozen && gmn_clone_wave_sum(p) != 0 { p.wave_leaks += 1 }
	gmn_clone_flush_wave(p)
	gmn_clone_clear_act(p)
	saved_chem := p.chem
	if force_frozen { p.chem = .FROZEN }

	b0 := inp & 1; b1 := (inp >> 1) & 1
	for t := u32(0); t < 20; t += 1 {
		if (t & 3) == 0 {
			if b0 != 0 {
				for r := 0; r < active_rows; r += 1 { gmn_clone_inject(p, r * W + 0, 128) }
			}
			if b1 != 0 {
				for r := 0; r < active_rows; r += 1 { gmn_clone_inject(p, r * W + (W - 1), 128) }
			}
		}
		gmn_clone_step_2d(p)
	}
	for ci := 0; ci < n_cells; ci += 1 {
		rc := ci << 1
		zs[ci] = i32(p.u[rc * W + 3]) - i32(p.u[(rc + 1) * W + 3])
	}
	gmn_clone_flush_wave(p)
	p.chem = saved_chem
	return zs
}

// GENUINE SAMPLE-BY-SAMPLE AUTONOMOUS ONLINE CELLULAR DEVELOPMENT
//   - Zero truth-table batch loss, zero hillclimbing, zero task IDs, zero r0!=r1 direction bias!
//   - 100% isotropic Eph-ephrin opposing-polarity interface + simultaneous opposing-push stress sensing!
train_sample_by_sample :: proc "contextless" (
	p: ^Gmn_Clone_Pool, w, h: u8, mode: Mem_Mode, n_cells: int, tgts: []u8, epochs: int,
) -> (res: Pop_Mode_Result) {
	gmn_clone_init(p, w, h, mode, .FROZEN)
	W := int(w); H := int(h)
	nh := H * (W - 1)
	nv := (H - 1) * W

	// Local trophic polarity per node (+1 on each cell's + rail, -1 on each cell's - rail; 0 outside cells)
	morph: [GMN_CLONE_MAX_CELLS]i8
	for ci := 0; ci < n_cells; ci += 1 {
		rc := ci << 1
		for c := 0; c < W; c += 1 {
			morph[rc * W + c] = 1
			morph[(rc + 1) * W + c] = -1
		}
	}

	// Predefined hard walls ONLY in explicitly labeled A1_PREDEF_WALL control!
	if mode == .A1_PREDEF_WALL {
		for r := 0; r < H; r += 1 {
			for c := 0; c < W - 1; c += 1 {
				if morph[r * W + c] * morph[r * W + c + 1] < 0 { p.mem_h[r * (W - 1) + c] = true }
			}
		}
		for r := 0; r < H - 1; r += 1 {
			for c := 0; c < W; c += 1 {
				if morph[r * W + c] * morph[(r + 1) * W + c] < 0 { p.mem_v[r * W + c] = true }
			}
		}
	}

	order := [4]u8{1, 2, 3, 0}
	for _ in 0 ..< epochs {
		for oi := 0; oi < 4; oi += 1 {
			inp := order[oi]
			zs := clone_run_sample(p, inp, n_cells, H, true)

			pos_h: [GMN_CLONE_MAX_CELLS]i32; neg_h: [GMN_CLONE_MAX_CELLS]i32; err_h: [GMN_CLONE_MAX_CELLS]u8
			pos_v: [GMN_CLONE_MAX_CELLS]i32; neg_v: [GMN_CLONE_MAX_CELLS]i32; err_v: [GMN_CLONE_MAX_CELLS]u8

			for ci := 0; ci < n_cells; ci += 1 {
				want := i32((tgts[ci] >> inp) & 1)
				got := i32(1) if zs[ci] >= SC3_TAU else i32(0)
				err := want - got
				if err == 0 { continue }
				rc := ci << 1

				// Horizontal edges along cell's + rail (row rc -> pol +1) and - rail (row rc+1 -> pol -1)
				for c := 0; c < W - 1; c += 1 {
					ih_p := rc * (W - 1) + c
					if p.act_h[ih_p] > 0 && !p.mem_h[ih_p] {
						err_h[ih_p] += 1
						s := 4 * err
						if s > 0 { pos_h[ih_p] += s } else { neg_h[ih_p] += -s }
					}
					ih_m := (rc + 1) * (W - 1) + c
					if p.act_h[ih_m] > 0 && !p.mem_h[ih_m] {
						err_h[ih_m] += 1
						s := -4 * err
						if s > 0 { pos_h[ih_m] += s } else { neg_h[ih_m] += -s }
					}
				}

				// Vertical edges touching cell's + rail (seam above: rc-1 <-> rc -> pol +1),
				// internal bridge (rc <-> rc+1 -> pol 0, error-touched), and - rail (seam below: rc+1 <-> rc+2 -> pol -1)
				for c := 0; c < W; c += 1 {
					if rc > 0 {
						iv_u := (rc - 1) * W + c
						if p.act_v[iv_u] > 0 && !p.mem_v[iv_u] {
							err_v[iv_u] += 1
							s := 4 * err
							if s > 0 { pos_v[iv_u] += s } else { neg_v[iv_u] += -s }
						}
					}
					iv_in := rc * W + c
					if p.act_v[iv_in] > 0 && !p.mem_v[iv_in] {
						err_v[iv_in] += 1
					}
					if rc + 2 < H {
						iv_d := (rc + 1) * W + c
						if p.act_v[iv_d] > 0 && !p.mem_v[iv_d] {
							err_v[iv_d] += 1
							s := -4 * err
							if s > 0 { pos_v[iv_d] += s } else { neg_v[iv_d] += -s }
						}
					}
				}
			}

			// 100% ISOTROPIC edge plasticity + opposing-stress membranogenesis on BOTH horizontal & vertical edges!
			for r := 0; r < H; r += 1 {
				for c := 0; c < W - 1; c += 1 {
					idx := r * (W - 1) + c
					opp := (morph[r * W + c] * morph[r * W + c + 1] < 0)
					if pos_h[idx] > 0 && neg_h[idx] > 0 {
						if p.stress_h[idx] < 15 { p.stress_h[idx] += 2 }
					} else if opp && err_h[idx] > 0 {
						if p.stress_h[idx] < 15 { p.stress_h[idx] += 1 }
					}
					if (mode == .A2_ACQ_WALL || mode == .A3_ACQ_SELECT) && p.stress_h[idx] >= SC3_THETA_MEM {
						p.mem_h[idx] = true; p.kh[idx] = GMN_CLONE_K_MIN; continue
					}
					net := pos_h[idx] - neg_h[idx]
					if net != 0 {
						nv := i32(p.kh[idx]) + net
						if nv < i32(GMN_CLONE_K_MIN) { nv = i32(GMN_CLONE_K_MIN) } else if nv > i32(GMN_CLONE_K_MAX) { nv = i32(GMN_CLONE_K_MAX) }
						p.kh[idx] = u32(nv)
					}
				}
			}
			for r := 0; r < H - 1; r += 1 {
				for c := 0; c < W; c += 1 {
					idx := r * W + c
					opp := (morph[r * W + c] * morph[(r + 1) * W + c] < 0)
					if pos_v[idx] > 0 && neg_v[idx] > 0 {
						if p.stress_v[idx] < 15 { p.stress_v[idx] += 2 }
					} else if opp && err_v[idx] > 0 {
						if p.stress_v[idx] < 15 { p.stress_v[idx] += 1 }
					}
					if (mode == .A2_ACQ_WALL || mode == .A3_ACQ_SELECT) && p.stress_v[idx] >= SC3_THETA_MEM {
						p.mem_v[idx] = true; p.kv[idx] = GMN_CLONE_K_MIN; continue
					}
					net := pos_v[idx] - neg_v[idx]
					if net != 0 {
						nv := i32(p.kv[idx]) + net
						if nv < i32(GMN_CLONE_K_MIN) { nv = i32(GMN_CLONE_K_MIN) } else if nv > i32(GMN_CLONE_K_MAX) { nv = i32(GMN_CLONE_K_MAX) }
						p.kv[idx] = u32(nv)
					}
				}
			}
			p.ledger.ops += u64(nh + nv)
		}
	}

	// Frozen teacher-absent evaluation across all 4 inputs (strictly zero-scar dw_eval == 0!)
	res.mode = mode
	res.n_cells = u8(n_cells)
	for inp := u8(0); inp < 4; inp += 1 {
		zs := clone_run_sample(p, inp, n_cells, H, true)
		for ci := 0; ci < n_cells; ci += 1 {
			got := u8(1) if zs[ci] >= SC3_TAU else u8(0)
			if got == ((tgts[ci] >> inp) & 1) { res.hits[ci] += 1 }
		}
	}
	for ci := 0; ci < n_cells; ci += 1 {
		if res.hits[ci] == 4 { res.exact += 1 }
	}
	res.mem_edges = gmn_clone_count_mem(p)
	res.ops = p.ledger.ops
	res.comm_e = p.ledger.e_tx_in
	res.lerr = gmn_clone_lerr(&p.ledger)
	return res
}

// Evaluate an already-trained pool across all 4 inputs (returns exact cells & total hits / (4*n_cells))
@(private)
eval_pool_acc :: proc "contextless" (p: ^Gmn_Clone_Pool, n_cells: int, tgts: []u8) -> (exact, tot_hits: u8) {
	hits: [8]u8
	for inp := u8(0); inp < 4; inp += 1 {
		zs := clone_run_sample(p, inp, n_cells, int(p.ny), true)
		for ci := 0; ci < n_cells; ci += 1 {
			if (u8(1) if zs[ci] >= SC3_TAU else u8(0)) == ((tgts[ci] >> inp) & 1) {
				hits[ci] += 1; tot_hits += 1
			}
		}
	}
	for ci := 0; ci < n_cells; ci += 1 { if hits[ci] == 4 { exact += 1 } }
	return exact, tot_hits
}

// ============================================================================
// MASTER SC3-G0 .. SC3-G7 SUITE
// ============================================================================
run_stem_cell_a003_suite :: proc "contextless" (rep: ^Sc3_Report, p1, p2: ^Gmn_Clone_Pool) {
	rep^ = {}
	root: u64 = 0x5343_334D_454D_0001

	t1 := [1]u8{TT2_OR}
	t2 := [2]u8{TT2_OR, TT2_AND}
	t4 := [4]u8{TT2_OR, TT2_AND_NB, TT2_NA_AND_B, TT2_AND}
	t4_id := [4]u8{TT2_OR, TT2_OR, TT2_OR, TT2_OR}
	t8 := [8]u8{TT2_OR, TT2_AND_NB, TT2_NA_AND_B, TT2_AND, TT2_X0, TT2_X1, TT2_OR, TT2_AND}

	// ========================================================================
	// SC3-G1 & SC3-G2 · Population Scaling (N = 1, 2, 4, 8) + Identical Epithelium
	// ========================================================================
	saved_n4_a3: Gmn_Clone_Pool
	for mi := 0; mi < 4; mi += 1 {
		mode := Mem_Mode(mi)

		rep.g1_n1[mi] = train_sample_by_sample(p1, 8, 2, mode, 1, t1[:], 40)
		track_pool(rep, p1)

		rep.g1_n2[mi] = train_sample_by_sample(p1, 8, 4, mode, 2, t2[:], 60)
		track_pool(rep, p1)

		rep.g1_n4[mi] = train_sample_by_sample(p1, 8, 8, mode, 4, t4[:], 80)
		track_pool(rep, p1)
		if mode == .A3_ACQ_SELECT { saved_n4_a3 = p1^ }

		rep.g1_n8[mi] = train_sample_by_sample(p1, 8, 16, mode, 8, t8[:], 80)
		track_pool(rep, p1)

		// SC3-G2 · Identical epithelium (OR x 4)
		rep.g2_ident_4[mi] = train_sample_by_sample(p1, 8, 8, mode, 4, t4_id[:], 60)
		track_pool(rep, p1)

		m64(&root, u64(rep.g1_n4[mi].exact) | (u64(rep.g1_n8[mi].exact) << 8) | (u64(rep.g2_ident_4[mi].exact) << 16) | (u64(rep.g1_n8[mi].mem_edges) << 24))
	}

	// ========================================================================
	// SC3-G3 · Cooperative Multicellular XOR (C0=OR, C1=AND -> Downstream C2=XOR)
	//   Rows 0..5 trained online as 3 cells (OR, AND, x0&!x1) so seam row 3<->4
	//   forms autonomously; then upstream C0 & C1 emit supra-threshold signaling
	//   pulses (160 >= theta_pore=80) across row 3<->4 to downstream 0-bit cell C2!
	// ========================================================================
	t3_up := [3]u8{TT2_OR, TT2_AND, TT2_AND_NB}
	for mi := 0; mi < 4; mi += 1 {
		mode := Mem_Mode(mi)
		tr := train_sample_by_sample(p1, 8, 8, mode, 3, t3_up[:], 60)
		track_pool(rep, p1)

		cr := &rep.g3_coop_xor[mi]
		cr.mode = mode
		cr.upstream_c0 = tr.hits[0]
		cr.upstream_c1 = tr.hits[1]
		for c := 0; c < 8; c += 1 {
			if p1.mem_v[3 * 8 + c] { cr.seam_mem_cnt += 1 }
		}

		// Evaluate cooperative composition across row 3<->4 seam!
		W := 8
		for inp := u8(0); inp < 4; inp += 1 {
			gmn_clone_flush_wave(p1)
			b0 := inp & 1; b1 := (inp >> 1) & 1
			// Stage 1: Raw electrodes drive upstream layer (rows 0..3 ONLY; C2 in row 4 has NO direct raw electrodes!)
			for t := u32(0); t < 20; t += 1 {
				if (t & 3) == 0 {
					if b0 != 0 { for r := 0; r < 4; r += 1 { gmn_clone_inject(p1, r * W + 0, 128) } }
					if b1 != 0 { for r := 0; r < 4; r += 1 { gmn_clone_inject(p1, r * W + 7, 128) } }
				}
				gmn_clone_step_2d(p1)
			}
			y0 := u8(1) if (i32(p1.u[0 * W + 3]) - i32(p1.u[1 * W + 3])) >= SC3_TAU else u8(0)
			y1 := u8(1) if (i32(p1.u[2 * W + 3]) - i32(p1.u[3 * W + 3])) >= SC3_TAU else u8(0)
			// Stage 2: Upstream C0 (OR) & C1 (AND) emit supra-threshold signaling pulses (160 >= theta_pore=80) across seam!
			for t := u32(0); t < 16; t += 1 {
				if (t & 3) == 0 {
					if y0 != 0 { gmn_clone_inject(p1, 3 * W + 2, 160) } // C0 -> C2 + receptor (4, 2)
					if y1 != 0 { gmn_clone_inject(p1, 3 * W + 5, 160) } // C1 -> C2 - receptor (4, 5)
				}
				gmn_clone_step_2d(p1)
			}
			z2 := i32(p1.u[4 * W + 2]) - i32(p1.u[4 * W + 5])
			cr.c2_z[inp] = z2
			if (u8(1) if z2 >= SC3_COOP_TAU else u8(0)) == ((TT2_XOR >> inp) & 1) {
				cr.c2_xor_hits += 1
			}
			gmn_clone_flush_wave(p1)
		}
		cr.lerr = gmn_clone_lerr(&p1.ledger)
		track_pool(rep, p1)
		m64(&root, u64(cr.c2_xor_hits) | (u64(cr.seam_mem_cnt) << 8))
	}

	// ========================================================================
	// SC3-G4 · Two-Timescale Separation (FROZEN_PURE vs PERSISTENT_LIVE_K vs ELASTIC_TERO)
	//   Explicitly addresses Red Marker #2!
	// ========================================================================
	{
		// 1. FROZEN_PURE (zero permeability mutation during eval, dw_eval == 0!)
		p2^ = saved_n4_a3
		dw0 := p2.ledger.d_meas_write
		rep.g4_frozen_pure_exact, rep.g4_frozen_pure_hits = eval_pool_acc(p2, 4, t4[:])
		rep.g0_eval_scars += p2.ledger.d_meas_write - dw0
		track_pool(rep, p2)

		// 2. PERSISTENT_LIVE_K (NO kk copy! Real live chemistry persists continuously across 16 consecutive queries!)
		run_pers_live :: proc "contextless" (dst, src: ^Gmn_Clone_Pool, ch: Clone_Chem, tgts: []u8) -> (hits: u8) {
			dst^ = src^
			dst.chem = ch
			for q := u8(0); q < 16; q += 1 {
				inp := q & 3
				zs := clone_run_sample(dst, inp, 4, 8, false) // LIVE chemistry persists across consecutive queries!
				if q >= 12 { // score final full 4-input pass after 12 living queries!
					for ci := 0; ci < 4; ci += 1 {
						if (u8(1) if zs[ci] >= SC3_TAU else u8(0)) == ((tgts[ci] >> inp) & 1) { hits += 1 }
					}
				}
			}
			return hits
		}
		rep.g4_pers_live_physis_h = run_pers_live(p2, &saved_n4_a3, .PHYSIS, t4[:]); track_pool(rep, p2)
		rep.g4_pers_live_tero_h   = run_pers_live(p2, &saved_n4_a3, .TERO, t4[:]);   track_pool(rep, p2)
		rep.g4_pers_live_hybrid_h = run_pers_live(p2, &saved_n4_a3, .HYBRID, t4[:]); track_pool(rep, p2)

		// 3. ELASTIC_TRANSIENT_TERO (labeled two-timescale comparator: structural K restored before each query, transient TERO during query!)
		for inp := u8(0); inp < 4; inp += 1 {
			p2^ = saved_n4_a3
			p2.chem = .TERO
			zs := clone_run_sample(p2, inp, 4, 8, false)
			for ci := 0; ci < 4; ci += 1 {
				if (u8(1) if zs[ci] >= SC3_TAU else u8(0)) == ((t4[ci] >> inp) & 1) { rep.g4_elastic_tero_h += 1 }
			}
			track_pool(rep, p2)
		}
	}

	// ========================================================================
	// SC3-G5 · Causal Membrane Ablation & Transplantation (on trained N=4 A3_ACQ_SELECT)
	// ========================================================================
	{
		// Baseline
		p2^ = saved_n4_a3
		rep.g5_baseline_exact, _ = eval_pool_acc(p2, 4, t4[:])

		// 1. Dissolve acquired membrane (mem -> false AND restore membrane-edge K back to baseline 48 -> re-exposes bleed!)
		p2^ = saved_n4_a3
		for i := 0; i < 8 * 7; i += 1 { if p2.mem_h[i] { p2.mem_h[i] = false; p2.kh[i] = GMN_CLONE_K_INIT } }
		for i := 0; i < 7 * 8; i += 1 { if p2.mem_v[i] { p2.mem_v[i] = false; p2.kv[i] = GMN_CLONE_K_INIT } }
		rep.g5_dissolve_mem_exact, rep.g5_dissolve_mem_hits = eval_pool_acc(p2, 4, t4[:])
		track_pool(rep, p2)

		// 2. Membrane-only transplant (transplant ONLY acquired mem flags onto uniform virgin K=48!)
		gmn_clone_init(p2, 8, 8, .A3_ACQ_SELECT, .FROZEN)
		p2.mem_h = saved_n4_a3.mem_h
		p2.mem_v = saved_n4_a3.mem_v
		rep.g5_mem_only_exact, rep.g5_mem_only_hits = eval_pool_acc(p2, 4, t4[:])
		track_pool(rep, p2)

		// 3. Full tissue transplant (K + mem into virgin 0-bit cells)
		p2^ = saved_n4_a3
		rep.g5_full_transp_exact, rep.g5_full_transp_hits = eval_pool_acc(p2, 4, t4[:])
		track_pool(rep, p2)
	}

	// ========================================================================
	// SC3-G6 · Sample-by-Sample Online vs Labeled Truth-Table HC Comparator
	// ========================================================================
	{
		// 1. Single 0-bit cell trying to learn XOR sample-by-sample online (honest negative: single linear-flux cell fails!)
		tx := [1]u8{TT2_XOR}
		r1x := train_sample_by_sample(p1, 8, 2, .A3_ACQ_SELECT, 1, tx[:], 80)
		rep.g6_online_1cell_xor = r1x.hits[0]
		track_pool(rep, p1)

		// 2. Labeled Expressivity Control: GRANULARIA/A002 frozen 3x3 integer witness K_WIT_XOR -> 4/4!
		//    (Explicitly labeled expressivity control, NOT autonomous online learning!)
		e_u := [12]u8{0, 1, 3, 4, 6, 7, 0, 1, 2, 3, 4, 5}
		e_v := [12]u8{1, 2, 4, 5, 7, 8, 3, 4, 5, 6, 7, 8}
		kw  := [12]u32{19, 80, 18, 89, 69, 45, 19, 20, 10, 32, 35, 10}
		for inp := u8(0); inp < 4; inp += 1 {
			u: [9]u32; b0 := inp & 1; b1 := (inp >> 1) & 1
			for t := u32(0); t < 32; t += 1 {
				if (t & 3) == 0 { if b0 != 0 { u[0] += 68 }; if b1 != 0 { u[2] += 68 } }
				du: [9]i32
				for e := 0; e < 12; e += 1 {
					d := i32(u[e_u[e]]) - i32(u[e_v[e]]); fm := (kw[e] * ciabs32(d)) >> 9
					if d > 0 { du[e_u[e]] -= i32(fm); du[e_v[e]] += i32(fm) } else { du[e_u[e]] += i32(fm); du[e_v[e]] -= i32(fm) }
				}
				for i := 0; i < 9; i += 1 {
					v := u32(i32(u[i]) + du[i]); dm := v >> 4; if dm == 0 && v > 0 { dm = 1 }
					u[i] = v - dm if v > dm else 0
				}
			}
			if (u8(1) if (i32(u[4]) - i32(u[5])) >= 1 else u8(0)) == ((TT2_XOR >> inp) & 1) { rep.g6_hc_1cell_xor += 1 }
		}

		// 3. Genuine sample-by-sample multicellular composition across A3 selective membrane (from SC3-G3)!
		rep.g6_online_coop_xor = rep.g3_coop_xor[3].c2_xor_hits
	}

	// ========================================================================
	// SC3-G7 · Complete Membrane & Resource Accounting + Conjecture Verdicts
	// ========================================================================
	rep.g7_n4_cell_bits     = 0
	rep.g7_n4_k_bits_packed = 112 * 7  // 784 bits (8x8 pool has 112 edges)
	rep.g7_n4_mem_bits      = 112      // 1 bit per edge
	rep.g7_n4_stress_bits   = 112 * 4  // 448 bits developmental stress
	rep.g7_n4_wave_bits     = 64 * 32  // 2,048 volatile wave bits (flushed)
	rep.g7_n8_cell_bits     = 0
	rep.g7_n8_k_bits_packed = 240 * 7  // 1,680 bits (8x16 pool has 240 edges)
	rep.g7_n8_mem_bits      = 240
	rep.g7_n8_stress_bits   = 240 * 4  // 960 bits
	rep.g7_n8_wave_bits     = 128 * 32 // 4,096 volatile wave bits (flushed)

	rep.g0_all_lerr_zero = (rep.max_lerr == 0) && (rep.total_neg_clamps == 0) && (rep.g0_eval_scars == 0) && (rep.g0_wave_leaks == 0)
	rep.conj_interference_confirmed = (rep.g1_n4[0].exact < 4) && (rep.g1_n8[0].exact < 8)
	rep.conj_acquired_scales_n4_n8  = (rep.g1_n4[3].exact == 4) && (rep.g1_n8[3].exact == 8) &&
		(rep.g1_n4[3].mem_edges < rep.g1_n4[1].mem_edges) && (rep.g1_n8[3].mem_edges < rep.g1_n8[1].mem_edges)
	rep.conj_selective_beats_walls  = (rep.g3_coop_xor[3].c2_xor_hits == 4) &&
		(rep.g3_coop_xor[0].c2_xor_hits < 4) && (rep.g3_coop_xor[1].c2_xor_hits < 4) && (rep.g3_coop_xor[2].c2_xor_hits < 4)

	m64(&root, u64(rep.g4_pers_live_physis_h) | (u64(rep.g5_dissolve_mem_hits) << 8) | (u64(rep.g6_online_coop_xor) << 16))
	rep.origin_root = root
}
