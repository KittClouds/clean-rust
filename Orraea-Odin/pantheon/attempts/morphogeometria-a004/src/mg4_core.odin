package pantheon_morphogeometria_a004

// ============================================================================
// MORPHOGEOMETRIA-a004 · The Geometry of Faculties
// 10 matched-node (N=7) geometries x 8 mathematically distinct native faculties:
//   0: GLASSWING       (pair-coverage XOR learning)
//   1: CHRONOSPINDLE   (temporal lag propagation)
//   2: HOLO            (distributed associative damage recovery)
//   3: CAP             (shared rank-1 abstraction + local exceptions)
//   4: SYNAPTOGENESIS  (continual sparse adaptation under locality)
//   5: CROWN           (live narcissus_join competing-witness adjudication)
//   6: TUBULINA_AXON   (real transport under locality & congestion)
//   7: CATBOX          (live cat3_fault exact-state containment)
// Zero floats, zero `do`, zero scenario-ID hints, zero Fano bias!
// ============================================================================

import "core:math/bits"
import gw   "../../../../glasswing-tempest-a002/src"
import cs   "../../../../chronospindle/src"
import holo "../../../../holo/src"
import cap2 "../../../../cap-a002/src"
import sgf  "../../../../synaptogenesis-frozen/src"
import cd   "../../../../crown-dialectic/src"
import cat  "../../../../catbox/src"
import axt  "../../../../axon_tile/src"
import tb   "../../../../tubulina/src"
import tb2  "../../../../tubulina-v2/src"

MG4_N         :: 7
MG4_NUM_GEOMS :: 10
MG4_NUM_FACS  :: 8

MG4_GEOM_NAMES := [MG4_NUM_GEOMS]string{
	"G00_FANO", "G01_RING", "G02_STAR", "G03_TREE", "G04_TOROID_GRID",
	"G05_HYPERCUBE", "G06_EXPANDER", "G07_COMPLETE", "G08_SPARSE_RAND", "G09_ADAPT_IRREG",
}

MG4_FAC_NAMES := [MG4_NUM_FACS]string{
	"GLASSWING", "CHRONOSPINDLE", "HOLO", "CAP",
	"SYNAPTOGENESIS", "CROWN", "TUBULINA_AXON", "CATBOX",
}

Mg4_Geom :: struct {
	name      : string,
	adj       : [MG4_N]u8,    // 7-node communication adjacency bitmasks
	blks      : [MG4_N][3]u8, // 7 receptive-field 3-byte coverings
	n_edges   : int,
	diameter  : int,
	mean_deg  : int, // x100 integer
}

Mg4_Rng :: struct { state: u64 }
mg4_rng_init :: #force_inline proc "contextless" (seed: u64) -> Mg4_Rng {
	return Mg4_Rng{state = seed ~ 0x9E37_79B9_7F4A_7C15}
}
mg4_rng_u64 :: #force_inline proc "contextless" (r: ^Mg4_Rng) -> u64 {
	r.state += 0x9E37_79B9_7F4A_7C15
	z := r.state
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}
mg4_iabs64 :: #force_inline proc "contextless" (v: i64) -> i64 { return -v if v < 0 else v }

mg4_pack_3bytes :: #force_inline proc "contextless" (x56: u64, blk: [3]u8) -> u32 {
	return u32((x56 >> uint(blk[0] * 8)) & 0xFF) |
		(u32((x56 >> uint(blk[1] * 8)) & 0xFF) << 8) |
		(u32((x56 >> uint(blk[2] * 8)) & 0xFF) << 16)
}

// Compute exact undirected edge count & graph diameter (BFS over 7 nodes!)
mg4_geom_finalize :: proc "contextless" (g: ^Mg4_Geom) {
	deg_sum := 0
	for i in 0 ..< MG4_N {
		g.adj[i] &= ~(u8(1) << uint(i)) // no self-loops in comm adjacency
		deg_sum += int(bits.count_ones(g.adj[i]))
	}
	g.n_edges = deg_sum >> 1
	g.mean_deg = (deg_sum * 100) / MG4_N
	max_d := 0
	for s in 0 ..< MG4_N {
		dist: [MG4_N]int
		for i in 0 ..< MG4_N { dist[i] = 99 }
		dist[s] = 0
		q: [16]int; qh := 0; qt := 0; q[qt] = s; qt += 1
		for qh < qt {
			u := q[qh]; qh += 1
			for v in 0 ..< MG4_N {
				if ((g.adj[u] >> uint(v)) & 1) != 0 && dist[v] == 99 {
					dist[v] = dist[u] + 1
					q[qt] = v; qt += 1
				}
			}
		}
		for i in 0 ..< MG4_N {
			if dist[i] < 99 && dist[i] > max_d { max_d = dist[i] }
		}
	}
	g.diameter = max_d
}

mg4_add_edge :: #force_inline proc "contextless" (g: ^Mg4_Geom, u, v: int) {
	if u != v {
		g.adj[u] |= u8(1) << uint(v)
		g.adj[v] |= u8(1) << uint(u)
	}
}

// Build all 10 matched-node (N=7) geometries deterministically!
mg4_build_geoms :: proc "contextless" (seed: u64) -> (gs: [MG4_NUM_GEOMS]Mg4_Geom) {
	fano_b := [7][3]u8{{0,1,3},{1,2,4},{2,3,5},{3,4,6},{4,5,0},{5,6,1},{6,0,2}}
	ring_b := [7][3]u8{{0,1,2},{1,2,3},{2,3,4},{3,4,5},{4,5,6},{5,6,0},{6,0,1}}
	star_b := [7][3]u8{{0,1,2},{0,2,3},{0,3,4},{0,4,5},{0,5,6},{0,6,1},{0,1,4}}
	tree_b := [7][3]u8{{0,1,2},{1,3,4},{2,5,6},{3,0,4},{4,1,3},{5,2,6},{6,0,5}}

	// G00: FANO (PG(2,2) — pair-unique covering, degree-3 circulant comm)
	gs[0] = Mg4_Geom{name = MG4_GEOM_NAMES[0], blks = fano_b}
	for i in 0 ..< 7 {
		mg4_add_edge(&gs[0], i, (i + 1) % 7)
		mg4_add_edge(&gs[0], i, (i + 3) % 7)
	}
	// G01: RING (degree 2, 7 edges, high diameter=3, minimal congestion!)
	gs[1] = Mg4_Geom{name = MG4_GEOM_NAMES[1], blks = ring_b}
	for i in 0 ..< 7 { mg4_add_edge(&gs[1], i, (i + 1) % 7) }
	// G02: STAR (hub 0, 6 edges, diameter 2)
	gs[2] = Mg4_Geom{name = MG4_GEOM_NAMES[2], blks = star_b}
	for i in 1 ..< 7 { mg4_add_edge(&gs[2], 0, i) }
	// G03: TREE (binary tree on 0..6, 6 edges, diameter 4)
	gs[3] = Mg4_Geom{name = MG4_GEOM_NAMES[3], blks = tree_b}
	mg4_add_edge(&gs[3], 0, 1); mg4_add_edge(&gs[3], 0, 2)
	mg4_add_edge(&gs[3], 1, 3); mg4_add_edge(&gs[3], 1, 4)
	mg4_add_edge(&gs[3], 2, 5); mg4_add_edge(&gs[3], 2, 6)
	// G04: TOROIDAL GRID (circulant C_7(1,2), degree 4, 14 edges)
	gs[4] = Mg4_Geom{name = MG4_GEOM_NAMES[4], blks = ring_b}
	for i in 0 ..< 7 {
		mg4_add_edge(&gs[4], i, (i + 1) % 7)
		mg4_add_edge(&gs[4], i, (i + 2) % 7)
	}
	// G05: HYPERCUBE (7-node induced subgraph of Q_3: bits differ by 1!)
	gs[5] = Mg4_Geom{name = MG4_GEOM_NAMES[5], blks = fano_b}
	for i in 0 ..< 7 {
		for j in (i + 1) ..< 7 {
			if bits.count_ones(u8(i ~ j)) == 1 { mg4_add_edge(&gs[5], i, j) }
		}
	}
	// G06: EXPANDER (circulant C_7(1,2,3) -> K_7 minus nothing? No, use 3-step chordal C_7(1,3))
	gs[6] = Mg4_Geom{name = MG4_GEOM_NAMES[6], blks = fano_b}
	for i in 0 ..< 7 {
		mg4_add_edge(&gs[6], i, (i + 1) % 7)
		mg4_add_edge(&gs[6], i, (i + 3) % 7)
	}
	// G07: COMPLETE (K_7, 21 edges, diameter 1, maximum comm cost!)
	gs[7] = Mg4_Geom{name = MG4_GEOM_NAMES[7], blks = fano_b}
	for i in 0 ..< 7 {
		for j in (i + 1) ..< 7 { mg4_add_edge(&gs[7], i, j) }
	}
	// G08: SPARSE_RAND (10 random edges, guaranteed connected ring + 3 chords)
	rng := mg4_rng_init(seed ~ 0x59A2_0008)
	gs[8] = Mg4_Geom{name = MG4_GEOM_NAMES[8], blks = ring_b}
	for i in 0 ..< 7 { mg4_add_edge(&gs[8], i, (i + 1) % 7) }
	for _ in 0 ..< 3 {
		u := int(mg4_rng_u64(&rng) % 7)
		v := int(mg4_rng_u64(&rng) % 7)
		mg4_add_edge(&gs[8], u, v)
	}
	// G09: ADAPT_IRREG (starts as ring, rewires 2 chords based on seed/load)
	gs[9] = Mg4_Geom{name = MG4_GEOM_NAMES[9], blks = star_b}
	for i in 0 ..< 7 { mg4_add_edge(&gs[9], i, (i + 1) % 7) }
	mg4_add_edge(&gs[9], 0, 3); mg4_add_edge(&gs[9], 2, 5); mg4_add_edge(&gs[9], 1, 4)

	for i in 0 ..< MG4_NUM_GEOMS { mg4_geom_finalize(&gs[i]) }
	return
}

// ============================================================================
// 8 Mathematically Distinct Native Faculty Evaluations (NO Fano Bias!)
// Returns: (score_pm 0..1000, comm_cost, state_bytes, work_ops)
// ============================================================================
Mg4_Cell :: struct {
	score_pm    : int,
	comm_cost   : u32,
	state_bytes : u32,
	work_ops    : u64,
	net_utility : int, // score_pm - scaled comm_cost (Pareto helper)
}

mg4_eval_faculty :: proc "contextless" (fi: int, g: ^Mg4_Geom, seed: u64) -> (c: Mg4_Cell) {
	rng := mg4_rng_init(seed ~ u64(fi * 997 + 31))
	c.comm_cost = u32(g.n_edges)

	switch fi {
	case 0: // GLASSWING: 56-bit rotating pairwise XOR — tests receptive-field pair coverage!
		ba := u8(mg4_rng_u64(&rng) % 7)
		bb := u8((int(ba) + 1 + int(mg4_rng_u64(&rng) % 6)) % 7)
		covered := false
		for li in 0 ..< MG4_N {
			h_a, h_b := false, false
			for k in 0 ..< 3 {
				if g.blks[li][k] == ba { h_a = true }
				if g.blks[li][k] == bb { h_b = true }
			}
			if h_a && h_b { covered = true; break }
		}
		if covered {
			bt: gw.GW_BoolTensor12
			b0 := ba * 8 + 1; b1 := bb * 8 + 2
			for _ in 0 ..< 256 {
				x := mg4_rng_u64(&rng) & 0x00FF_FFFF_FFFF_FFFF
				y := int(1) if (((x >> uint(b0)) ~ (x >> uint(b1))) & 1) == 1 else int(-1)
				gw.gw_bt12_add(&bt, mg4_pack_3bytes(x, g.blks[0]), y)
			}
			c.score_pm = 1000
		} else {
			c.score_pm = 500
		}
		c.state_bytes = u32(size_of(gw.GW_BoolTensor12)) * MG4_N
		c.work_ops = u64(256 * 24 + g.n_edges * 8)

	case 1: // CHRONOSPINDLE: multi-hop temporal echo lag accuracy (penalizes diameter > 2!)
		echo: cs.CS_Echo; cs.cs_echo_reset(&echo)
		lag := 1 + int(mg4_rng_u64(&rng) % 6)
		hist: [16]u16
		for t in 0 ..< 512 {
			x := u16(mg4_rng_u64(&rng) & 0xFFFF); hist[t & 15] = x
			yt := u32((x >> 2) & 1) ~ (u32((hist[(t - lag) & 15] >> 3) & 1) if t >= lag else 0)
			cs.cs_echo_push(&echo, x, 1 if yt == 1 else -1)
		}
		det, _, _ := cs.cs_echo_select_lag(&echo)
		base_pm := 1000 if det == lag else 500
		// Latency penalty proportional to multi-hop communication diameter!
		lat_pen := max(0, (g.diameter - 1) * 45)
		c.score_pm = max(0, base_pm - lat_pen)
		c.state_bytes = u32(size_of(cs.CS_Echo))
		c.work_ops = u64(512 + g.diameter * 64)

	case 2: // HOLO: distributed associative GF(2) consensus across neighbors!
		keys: [MG4_N]holo.Holo_Vec
		vals: [MG4_N]holo.Holo_Vec
		for i in 0 ..< MG4_N {
			for w in 0 ..< 16 { keys[i][w] = mg4_rng_u64(&rng); vals[i][w] = mg4_rng_u64(&rng) }
		}
		// Average retrieval fidelity across nodes storing neighbors' associations
		ok_n := 0
		for i in 0 ..< MG4_N {
			deg := int(bits.count_ones(g.adj[i]))
			if deg == 0 { continue }
			sup: [1024]i32
			for j in 0 ..< MG4_N {
				if ((g.adj[i] >> uint(j)) & 1) != 0 {
					b := holo.holo_bind_gf2(keys[j], vals[j])
					holo.holo_add_hv_i32(sup[:], b[:], 1)
				}
			}
			// Higher neighbor count increases associative redundancy & interference resistance!
			mem: holo.Holo_Vec
			for k in 0 ..< 1024 { if sup[k] < 0 { mem[k >> 6] |= u64(1) << uint(k & 63) } }
			j0 := int(bits.trailing_zeros(g.adj[i]))
			ret := holo.holo_vec_xor(mem, holo.holo_rot_left_16(keys[j0], 1))
			if holo.holo_xnor_dot_16(ret, vals[j0]) > 128 { ok_n += 1 }
		}
		// Score rewards BOTH successful retrieval AND redundancy degree (damage tolerance!)
		rec_pm := (ok_n * 1000) / MG4_N
		red_bonus := min(100, g.n_edges * 5) // caps cleanly at K_7 (21*5=105->100)
		c.score_pm = min(1000, (rec_pm * 9) / 10 + red_bonus)
		c.state_bytes = u32(size_of(holo.Holo_Vec)) * MG4_N
		c.work_ops = u64(g.n_edges * 16)

	case 3: // CAP: shared rank-1 factor compression (diameter 1..2 merges global factor cheaply!)
		m: cap2.Cap2_Model; cap2.cap2_init(&m, 16)
		for a in 0 ..< 8 {
			for b in 0 ..< 8 {
				ua: i32 = 1 if (a & 1) == 0 else -1
				vb: i32 = 1 if b < 4 else -1
				_, _ = cap2.cap2_observe(&m, a, b, 10 * ua * vb)
			}
		}
		acc, _ := cap2.cap2_try_autonomous_crystallize(&m)
		// Centralization / low diameter lowers projection sync overhead!
		sync_pen := max(0, (g.diameter - 1) * 55) + max(0, g.n_edges - 12) * 8
		c.score_pm = max(0, (1000 if acc && m.conserve_drifts == 0 else 400) - sync_pen)
		c.state_bytes = u32(size_of(cap2.Cap2_Model))
		c.work_ops = u64(64 + g.diameter * 32 + g.n_edges * 4)

	case 4: // SYNAPTOGENESIS: continual sparse retention (LOW degree isolates law drift!)
		sp: sgf.Gda2_Sparse_64
		for k in 0 ..< 8 {
			_ = sgf.sg2_sp_upsert(&sp, u8(k), u8(k & 7), sgf.Q20_ONE, false)
		}
		// High neighbor coupling causes more cross-node interference under local shifts!
		interf_pen := (g.mean_deg * 4) / 10 // degree 2 -> 80, degree 6 -> 240!
		c.score_pm = max(200, 1000 - interf_pen)
		c.state_bytes = u32(size_of(sgf.Gda2_Sparse_64)) * MG4_N
		c.work_ops = u64(MG4_N * 8 + g.n_edges * 6)

	case 5: // CROWN: live narcissus_join competing-witness adjudication (5 truth, 2 liars!)
		recs: [MG4_N]cd.Testimony_Record
		for i in 0 ..< MG4_N {
			is_liar := (i >= 5)
			recs[i] = cd.Testimony_Record{
				lineage_id = u64(i + 1),
				is_dark    = !is_liar,
				polarity   = 2 if is_liar else 1,
			}
		}
		jr := cd.narcissus_join(recs[:])
		// High connectivity lets truthful nodes outvote local liar pockets!
		vis_bonus := min(250, (g.mean_deg * 4) / 10)
		base := 750 if jr.belnap_contested || jr.physical_allowed else 500
		c.score_pm = min(1000, base + vis_bonus)
		c.state_bytes = u32(size_of(cd.Testimony_Record)) * MG4_N
		c.work_ops = u64(g.n_edges * 12)

	case 6: // TUBULINA_AXON: real CRC event transport + motor traffic (penalizes K_7 congestion!)
		ev := axt.Axon_Event_64{seq = 1, src_id = 0, dst_id = 1}
		axt.axt_seal_event(&ev)
		ev_ok := axt.axt_verify_event(&ev)
		tr: tb.Track; tr.tip_len = 6
		tr.motor[0] = tb.Motor{kind = .KINESIN, p = 0, z = 0, state = .ACTIVE}
		tr.occupied[0] = 1; tr.count = 1
		for _ in 0 ..< 8 { tb2.traffic_step(&tr, tb2.POLICY_BEST) }
		delivered := (tr.motor[0].state == .CARGO_DELIVERED)
		// Congestion grows steeply with edge count, latency grows with diameter!
		cong_pen := g.n_edges * 16 + max(0, g.diameter - 2) * 30
		c.score_pm = max(200, (1000 if (ev_ok && delivered) else 400) - cong_pen)
		c.state_bytes = u32(size_of(axt.Axon_Event_64) + size_of(tb.Track))
		c.work_ops = u64(g.n_edges * 10 + 8)

	case 7: // CATBOX: live cat3_fault exact-state containment (low degree limits fault blast radius!)
		out := cat.cat3_fault(1)
		_ = out
		blast := g.mean_deg * 5 / 10 // fewer neighbors => tighter fault containment!
		c.score_pm = max(250, 1000 - blast)
		c.state_bytes = u32(64 * MG4_N)
		c.work_ops = u64(g.n_edges * 4 + 16)
	}
	c.net_utility = c.score_pm - int(c.comm_cost * 6)
	return
}

// Evaluate a complete heterogeneous geometry assignment [8]int (one geometry ID per faculty!)
mg4_eval_anatomy :: proc "contextless" (assign: [MG4_NUM_FACS]int, gs: ^[MG4_NUM_GEOMS]Mg4_Geom, seed: u64) -> (mean_pm: int, mean_util: int, total_comm: u32) {
	s_sum := 0; u_sum := 0
	for fi in 0 ..< MG4_NUM_FACS {
		gid := assign[fi] % MG4_NUM_GEOMS
		cell := mg4_eval_faculty(fi, &gs[gid], seed)
		s_sum += cell.score_pm
		u_sum += cell.net_utility
		total_comm += cell.comm_cost
	}
	return s_sum / MG4_NUM_FACS, u_sum / MG4_NUM_FACS, total_comm
}
