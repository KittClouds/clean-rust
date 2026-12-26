package sft_a001

// ============================================================================
// ACT I & ACT II · Champion Serpent Permutations + N=7 Living Tissue Crucible
//   Live donors: spider-vs-serpent-a001/src (7 organs), dendrite_axon/src (Axon_Live_Bus),
//                axon_tile/src (Axon_Event_64 CRC32), tubulina/src + tubulina-v2/src,
//                cap-frozen/src, credit/src.
// Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

import svs "../../spider-vs-serpent-a001/src"
import da  "../../dendrite_axon/src"
import axt "../../axon_tile/src"
import tb  "../../tubulina/src"
import tb2 "../../tubulina-v2/src"
import cap "../../cap-frozen/src"
import crd "../../credit/src"

// ---- ACT I: Settle the #1 CAP+WAL+YGG+HOL & #2 CAP+WAL+HOL+CRD 4!=24 Serpent mystery! ----
sft_perm_idx_to_order :: proc "contextless" (q: [4]svs.Svs_Organ_Kind, pi: int) -> [4]svs.Svs_Organ_Kind {
	ps := svs.svs_all_perms4(q)
	return ps[pi]
}

sft_run_act1_pair :: proc "contextless" (
	hb: ^svs.Svs_Holo_Basis,
	q: [4]svs.Svs_Organ_Kind,
	n_seeds: int,
	salt: u64,
) -> (sp_ae: u64, sp_inv_ok: bool, best_pi: int, best_ae: u64, worst_pi: int, worst_ae: u64, sr_beats: int, tot: u64) {
	ps := svs.svs_all_perms4(q)
	habs := [5]svs.Svs_Habitat{.H1_CHIMERA_SIM, .H2_NOISY_SHIFT, .H3_COMP_RESIDUAL, .H4_DEEP_CASCADE, .H5_LOCAL_DRIFT}
	sp0: u64 = 0; sp23: u64 = 0
	for hi in 0 ..< 5 {
		m0 := svs.svs_eval_creature(hb, .SPIDER, ps[0], habs[hi], n_seeds, salt)
		m23 := svs.svs_eval_creature(hb, .SPIDER, ps[23], habs[hi], n_seeds, salt)
		sp0 += m0.abs_err_sum
		sp23 += m23.abs_err_sum
		tot += m0.total
	}
	sp_ae = sp0
	sp_inv_ok = (sp0 == sp23)
	best_ae = max(u64)
	worst_ae = 0
	for pi in 0 ..< 24 {
		ae: u64 = 0
		for hi in 0 ..< 5 {
			mr := svs.svs_eval_creature(hb, .SERPENT, ps[pi], habs[hi], n_seeds, salt)
			ae += mr.abs_err_sum
		}
		if ae < best_ae { best_ae = ae; best_pi = pi }
		if ae > worst_ae { worst_ae = ae; worst_pi = pi }
		if ae < sp0 { sr_beats += 1 }
	}
	return
}

// ---- ACT II: N=7 Living Tissue (Symbiogenesis + Fano PG(2,2) + Live Axon/Dendrite/Tubulina) ----
Sft_Tissue7 :: struct {
	topo:          Sft_Topo7,
	organs:        [7]svs.Svs_Organ,
	w_q8:          [7]i32,
	bus:           da.Axon_Live_Bus,
	// Live Tubulina-v2 microtubule spine for G5_PLASTIC_AX_TUB!
	tub_lat:       tb.Lattice,
	tub_log:       tb2.Log,
	tub_repairs:   u32,
	// Online pairwise synergy score (for G5 plastic grafting/detaching!)
	syn:           [7][7]i32,
	outer_ctx:     i32,
	d_err_ewma:    i32,
	seq_ctr:       u32,
	crc_caught:    u64,
	wire_corrupt:  u64,
	msgs_sent:     u64,
}

// Send an integer message from `src` to `dst` across LIVE da.Axon_Live_Bus + CRC32-sealed axt.Axon_Event_64!
// If `wire_storm` is true, 12.5% of packets suffer an in-transit payload bit-flip!
// Shielded topologies (`use_crc == true`) verify CRC32 via axt.axt_verify_event and drop corrupted packets!
sft_send_axon :: proc "contextless" (
	t: ^Sft_Tissue7,
	src, dst: int,
	val: i32,
	wire_storm: bool,
	use_crc: bool,
	rng: ^u64,
) -> (recv_val: i32, ok: bool) {
	ev := axt.Axon_Event_64{
		seq    = t.seq_ctr,
		src_id = u16(src),
		dst_id = u16(dst),
		op     = .Data,
		payload = {i64(val), i64(src) << 8 | i64(dst)},
	}
	t.seq_ctr += 1
	axt.axt_seal_event(&ev)
	// Also record live byte accounting & window sequencing on da.Axon_Live_Bus!
	acc, _ := da.da_bus_send(&t.bus, src, dst, u8(val & 0xFF), false, 0, false, 0)
	t.msgs_sent += 1
	if !acc { return 0, false }

	if wire_storm && (sft_sm64(rng) & 7) == 0 {
		// Corrupt payload bits in transit!
		ev.payload[0] ~= i64(1) << uint(sft_sm64(rng) & 3)
		ev.payload[0] += 6 if (sft_sm64(rng) & 1) == 0 else -6
		t.wire_corrupt += 1
		if use_crc {
			if !axt.axt_verify_event(&ev) {
				t.crc_caught += 1
				return 0, false // CRC caught & dropped poisoned axonal packet!
			}
		}
	}
	return crd.crd_clamp(i32(ev.payload[0]), -12, 12), true
}

sft_tissue7_init :: proc "contextless" (t: ^Sft_Tissue7, topo: Sft_Topo7) {
	t^ = {}
	t.topo = topo
	// Canonical causal organ assignment for all topologies except G2_SERPENT_ANTI!
	// Causal order learned from spider-vs-serpent-a001: WAL -> QST -> YGG -> CRD -> HOL -> HOM -> CAP!
	causal := [7]svs.Svs_Organ_Kind{.WALSH, .QST, .YGG, .CREDIT, .HOLO, .HOMEOS, .CAP}
	anti   := [7]svs.Svs_Organ_Kind{.CAP, .HOMEOS, .HOLO, .CREDIT, .YGG, .QST, .WALSH}
	kinds  := anti if topo == .G2_SERPENT_ANTI else causal

	da.da_bus_reset(&t.bus)
	for i in 0 ..< 7 {
		svs.svs_organ_init(&t.organs[i], kinds[i])
		t.w_q8[i] = 112
	}
	t.d_err_ewma = 64

	// Wire initial live edges on da.Axon_Live_Bus!
	switch topo {
	case .G0_SPARSE_RING, .G5_PLASTIC_AX_TUB:
		for i in 0 ..< 7 {
			nxt := i + 1; if nxt == 7 { nxt = 0 }
			_ = da.da_bus_graft(&t.bus, i, nxt)
		}
	case .G1_SERPENT_CAUSAL, .G2_SERPENT_ANTI:
		for i in 0 ..< 6 { _ = da.da_bus_graft(&t.bus, i, i + 1) }
		_ = da.da_bus_graft(&t.bus, 2, 1) // inner feedback 1
		_ = da.da_bus_graft(&t.bus, 4, 3) // inner feedback 2
		_ = da.da_bus_graft(&t.bus, 6, 0) // outer global feedback
	case .G3_FANO_PG22:
		lines := FANO_LINES
		for li in 0 ..< 7 {
			l := lines[li]
			_ = da.da_bus_graft(&t.bus, l[0], l[1])
			_ = da.da_bus_graft(&t.bus, l[1], l[2])
			_ = da.da_bus_graft(&t.bus, l[2], l[0])
		}
	case .G4_SPIDER_K7:
		for i in 0 ..< 7 {
			for j in 0 ..< 7 {
				if i != j { _ = da.da_bus_graft(&t.bus, i, j) }
			}
		}
	}

	// Initialize LIVE Tubulina-v2 microtubule lattice & syndrome log for G5!
	if topo == .G5_PLASTIC_AX_TUB {
		t.tub_lat[0] = 0x0000_0055_00AA_0033
		t.tub_lat[6] = 0x00FF_0000_0F0F_0001
		t.tub_log = tb2.log_init(&t.tub_lat)
	}
}

sft_tissue7_step :: proc "contextless" (
	t: ^Sft_Tissue7,
	hb: ^svs.Svs_Holo_Basis,
	a, b: int,
	y_obs: i32,
	wire_storm: bool,
	tick: int,
	rng: ^u64,
) -> (y_hat: i32) {
	// G3_FANO_PG22 and G5_PLASTIC_AX_TUB enable CRC32 verification on Axon_Event_64;
	// G0/G1/G2/G4 run unshielded raw wire transport to expose wire-storm vulnerability!
	use_crc := (t.topo == .G3_FANO_PG22 || t.topo == .G5_PLASTIC_AX_TUB)

	p1: [7]i32
	c1: [7]i32
	ctx: [7]i32

	switch t.topo {
	case .G1_SERPENT_CAUSAL, .G2_SERPENT_ANTI:
		// Sequential pipeline 0->1->2->3->4->5->6 + inner loops (2->1, 4->3) + outer (6->0)
		acc: i32 = 0
		for i in 0 ..< 7 {
			in_c := t.outer_ctx if i == 0 else acc
			p1[i], _ = svs.svs_organ_predict(&t.organs[i], hb, a, b, in_c)
			c1[i] = (t.w_q8[i] * p1[i]) >> 8
			if i < 6 {
				mv, ok := sft_send_axon(t, i, i + 1, c1[i], wire_storm, use_crc, rng)
				acc = crd.crd_clamp(acc + (mv if ok else 0), -12, 12)
			}
			ctx[i] = in_c
		}
		// Two inner feedback pulses (2->1, 4->3) + 1 outer (6->0)
		if mv2, ok2 := sft_send_axon(t, 2, 1, p1[2], wire_storm, use_crc, rng); ok2 {
			p1[1], _ = svs.svs_organ_predict(&t.organs[1], hb, a, b, ctx[1] + mv2)
			c1[1] = (t.w_q8[1] * p1[1]) >> 8
		}
		if mv4, ok4 := sft_send_axon(t, 4, 3, p1[4], wire_storm, use_crc, rng); ok4 {
			p1[3], _ = svs.svs_organ_predict(&t.organs[3], hb, a, b, ctx[3] + mv4)
			c1[3] = (t.w_q8[3] * p1[3]) >> 8
		}
		mv6, ok6 := sft_send_axon(t, 6, 0, p1[6], wire_storm, use_crc, rng)
		t.outer_ctx = mv6 if ok6 else 0

	case .G0_SPARSE_RING:
		for i in 0 ..< 7 { p1[i], _ = svs.svs_organ_predict(&t.organs[i], hb, a, b, 0); c1[i] = (t.w_q8[i] * p1[i]) >> 8 }
		for i in 0 ..< 7 {
			nxt := i + 1; if nxt == 7 { nxt = 0 }
			if mv, ok := sft_send_axon(t, i, nxt, c1[i], wire_storm, use_crc, rng); ok { ctx[nxt] = mv }
		}
		for i in 0 ..< 7 {
			p1[i], _ = svs.svs_organ_predict(&t.organs[i], hb, a, b, ctx[i])
			c1[i] = (t.w_q8[i] * p1[i]) >> 8
		}

	case .G3_FANO_PG22:
		// FANO PG(2,2) / STS(7): 7 triadic projective lines!
		// Every node receives CRC-verified triadic peer context from its 3 projective lines!
		for i in 0 ..< 7 { p1[i], _ = svs.svs_organ_predict(&t.organs[i], hb, a, b, 0); c1[i] = (t.w_q8[i] * p1[i]) >> 8 }
		lines := FANO_LINES
		for li in 0 ..< 7 {
			l := lines[li]
			// 2 directed triadic consensus hops per line = 14 total msgs/tick (3x sparser than K_7's 42!)
			m01, ok01 := sft_send_axon(t, l[0], l[1], c1[l[0]], wire_storm, use_crc, rng)
			m12, ok12 := sft_send_axon(t, l[1], l[2], c1[l[1]], wire_storm, use_crc, rng)
			if ok01 { ctx[l[1]] += m01 }
			if ok12 { ctx[l[2]] += m12; ctx[l[0]] += m12 }
		}
		for i in 0 ..< 7 {
			ctx[i] = crd.crd_clamp(ctx[i] >> 1, -12, 12)
			p1[i], _ = svs.svs_organ_predict(&t.organs[i], hb, a, b, ctx[i])
			c1[i] = (t.w_q8[i] * p1[i]) >> 8
		}

	case .G4_SPIDER_K7:
		for i in 0 ..< 7 { p1[i], _ = svs.svs_organ_predict(&t.organs[i], hb, a, b, 0); c1[i] = (t.w_q8[i] * p1[i]) >> 8 }
		// All 42 directed peer edges across K_7!
		for i in 0 ..< 7 {
			for j in 0 ..< 7 {
				if i == j { continue }
				if mv, ok := sft_send_axon(t, i, j, c1[i], wire_storm, use_crc, rng); ok { ctx[j] += mv }
			}
		}
		for i in 0 ..< 7 {
			ctx[i] = crd.crd_clamp(ctx[i] >> 1, -12, 12)
			p1[i], _ = svs.svs_organ_predict(&t.organs[i], hb, a, b, ctx[i])
			c1[i] = (t.w_q8[i] * p1[i]) >> 8
		}

	case .G5_PLASTIC_AX_TUB:
		// Live plastic da.Axon_Live_Bus + live tb2 microtubule syndrome tracking & time-rewind repair!
		if t.tub_log.ticks < tb2.MAX_LOG {
			_ = tb2.log_step(&t.tub_log, &t.tub_lat)
			if wire_storm && (sft_sm64(rng) & 15) == 0 {
				// Inject hidden microtubule dimer flip & repair via live tb2.log_repair!
				fp := sft_sm64(rng) & 7
				fz := uint(sft_sm64(rng) & 63)
				t.tub_lat[fp] ~= u64(1) << fz
				rep := tb2.log_repair(&t.tub_log, &t.tub_lat)
				if rep.ok { t.tub_repairs += u32(rep.count) }
			}
		}
		for i in 0 ..< 7 { p1[i], _ = svs.svs_organ_predict(&t.organs[i], hb, a, b, 0); c1[i] = (t.w_q8[i] * p1[i]) >> 8 }
		// Route strictly over currently grafted live edges in t.bus.edges!
		for i in 0 ..< 7 {
			mask := t.bus.edges[i]
			for j in 0 ..< 7 {
				if (mask & (u8(1) << uint(j))) == 0 { continue }
				if mv, ok := sft_send_axon(t, i, j, c1[i], wire_storm, use_crc, rng); ok { ctx[j] += mv }
			}
		}
		for i in 0 ..< 7 {
			ctx[i] = crd.crd_clamp(ctx[i], -12, 12)
			p1[i], _ = svs.svs_organ_predict(&t.organs[i], hb, a, b, ctx[i])
			c1[i] = (t.w_q8[i] * p1[i]) >> 8
		}
	}

	sum_c: i32 = 0
	for i in 0 ..< 7 { sum_c += c1[i] }
	y_hat = crd.crd_clamp(sum_c, -12, 12)

	// Online update (strictly after y_hat!)
	full_err := sft_abs(y_obs - y_hat)
	t.d_err_ewma = t.d_err_ewma - (t.d_err_ewma >> 4) + (min(full_err, 12) << 1)

	next_w: [7]i32
	for i in 0 ..< 7 {
		wo := crd.crd_clamp(sum_c - c1[i], -12, 12)
		eno := sft_abs(y_obs - wo)
		dw: i32 = 8 if full_err < eno else (-6 if full_err > eno else 0)
		if sft_abs(y_obs - p1[i]) <= 1 { dw += 4 }
		next_w[i] = crd.crd_clamp(t.w_q8[i] + dw, 16, 256)
	}

	if t.topo == .G1_SERPENT_CAUSAL || t.topo == .G2_SERPENT_ANTI {
		// Staged residual peeling along spine 0..6
		run_c: i32 = 0
		for i in 0 ..< 7 {
			r_i := crd.crd_clamp(y_obs - run_c, -12, 12)
			gate: i32 = (256 if t.d_err_ewma >= 40 else 112) if i == 0 else 224
			svs.svs_organ_update(&t.organs[i], hb, a, b, r_i, ctx[i], gate)
			run_c = crd.crd_clamp(run_c + c1[i], -12, 12)
			t.w_q8[i] = next_w[i]
		}
	} else {
		// Parallel lateral residual update
		for i in 0 ..< 7 {
			lat_r := crd.crd_clamp(y_obs - (sum_c - c1[i]), -12, 12)
			svs.svs_organ_update(&t.organs[i], hb, a, b, lat_r, ctx[i], 224)
			t.w_q8[i] = next_w[i]
		}
	}

	// Plastic axon grafting / detaching for G5_PLASTIC_AX_TUB every 32 ticks!
	if t.topo == .G5_PLASTIC_AX_TUB {
		for i in 0 ..< 7 {
			for j in 0 ..< 7 {
				if i == j { continue }
				// Reward complementary synergy: pair (i, j) together reduces error vs i alone!
				e_i := sft_abs(y_obs - c1[i])
				e_ij := sft_abs(y_obs - crd.crd_clamp(c1[i] + c1[j], -12, 12))
				ds: i32 = 4 if e_ij < e_i else -2
				t.syn[i][j] = crd.crd_clamp(t.syn[i][j] + ds, -64, 128)
			}
		}
		if tick > 0 && (tick & 31) == 0 {
			// Graft best ungrafted synergistic edge, detach worst negative-synergy edge (keeping >=7 edges)!
			bi := -1; bj := -1; bs: i32 = 24
			wi := -1; wj := -1; ws: i32 = -16
			edge_cnt := 0
			for i in 0 ..< 7 {
				for j in 0 ..< 7 {
					if i == j { continue }
					has := (t.bus.edges[i] & (u8(1) << uint(j))) != 0
					if has {
						edge_cnt += 1
						if t.syn[i][j] < ws { ws = t.syn[i][j]; wi = i; wj = j }
					} else if t.syn[i][j] > bs {
						bs = t.syn[i][j]; bi = i; bj = j
					}
				}
			}
			if bi >= 0 && edge_cnt < 18 { _ = da.da_bus_graft(&t.bus, bi, bj) }
			if wi >= 0 && edge_cnt > 7  { _ = da.da_bus_detach(&t.bus, wi, wj) }
		}
	}
	return y_hat
}

sft_run_act2_row :: proc "contextless" (
	hb: ^svs.Svs_Holo_Basis,
	topo: Sft_Topo7,
	hab: Sft_Hab7,
	n_seeds: int,
	salt: u64,
) -> (row: Sft_Act2_Row) {
	row.topo = topo
	row.hab = hab
	TICKS :: 256
	for si in 0 ..< n_seeds {
		rng := salt + u64(hab) * 0x100000 + u64(si) * 0x9E37_79B9
		ev := svs.svs_build_env(&rng)
		ti: Sft_Tissue7
		sft_tissue7_init(&ti, topo)
		storm := (hab == .T_H4_WIRE_STORM)

		for t in 0 ..< TICKS {
			a := int(sft_sm64(&rng) & 15)
			b := int(sft_sm64(&rng) & 15)
			r1 := cap.cap_factor_eval(&ev.r1_fac, a, b)
			xo := i32(ev.xor_lut[(a ~ b) & 15])
			yg := i32(ev.ygg_lut[svs.svs_ygg_depth(a, b)])

			y_clean: i32 = 0
			switch hab {
			case .T_H1_CHIMERA:
				y_clean = r1 if ((a ~ b) & 1) == 0 else xo
			case .T_H2_COMP_3B, .T_H4_WIRE_STORM:
				y_clean = crd.crd_clamp(r1 + xo + yg, -12, 12)
			case .T_H3_CASCADE:
				y_clean = xo if r1 >= 0 else crd.crd_clamp(-xo + yg, -12, 12)
			}

			y_hat := sft_tissue7_step(&ti, hb, a, b, y_clean, storm, t, &rng)
			ae := sft_abs(y_hat - y_clean)
			row.abs_err_sum += u64(ae)
			if ae <= 1 { row.near_ok += 1 }
			row.total += 1
		}
		row.wire_bytes += ti.bus.data_bytes + ti.bus.ctrl_bytes
		row.msgs_sent += ti.msgs_sent
		row.crc_caught += ti.crc_caught
		row.wire_corrupted += ti.wire_corrupt
		row.grafts += ti.bus.grafts
		row.detaches += ti.bus.detaches
		row.tub_repairs += ti.tub_repairs
	}
	return
}
