package fano_gw_pw

// ============================================================================
// FANO-GW-PW-A001 · Different Glasswing V3 × Phantomwing V4 Configs on Fano PG(2,2)
//
// Live-imports unmodified:
//   - `glasswing-phoenix-a001/src` (`PHX_Poly_Escalator_V3`)
//   - `phantomwing-a003/src`       (`pw4_build_rm2_basis`, `pw4_solve_rm2`)
//   - `perfect-cell-a001/src`      (`pc_xorshift64`, `pc_popcnt16`, `pc_permille`)
//
// Fano PG(2,2) cyclic lines (7 nodes, 21 directed edges):
//   Line i = { i, (i+1)%7, (i+3)%7 }
//   Incoming edges to node i come from { (i+1)%7, (i+3)%7, (i+6)%7 }.
//
// Zero floats, zero `do`, zero `/` or `%` in `src/*.odin`.
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

import pc  "../../perfect-cell-a001/src"
import phx "../../glasswing-phoenix-a001/src"
import pw  "../../phantomwing-a003/src"

TICKS      :: 1024
EVAL_START :: 256
LATE_START :: 768
SEEDS      :: 6
N_NODES    :: 7

mod7 :: #force_inline proc "contextless" (v: int) -> int {
	x := v
	for x >= 7 { x -= 7 }
	for x < 0  { x += 7 }
	return x
}

World_Kind :: enum u8 {
	W0_MAJ5       = 0, // 5-bit majority over bits 0..4 (Glasswing home turf)
	W1_SKEW_LTF   = 1, // 4*b0 + 2*b1 + b2 + b3 + b4 >= 5 (PHX_Plane home turf)
	W2_QUAD_BENT  = 2, // (b0&b1) ^ (b2&b3) ^ (b4&b5) (Phantomwing RM(2) home turf!)
	W3_3WAY_XOR   = 3, // b0 ^ b1 ^ b2 (blinded PC_NATIVE & GW_POLY_V3 last turn!)
	W4_HYBRID_MIX = 4, // (b0&b1) ^ b2 ^ MAJ3(b3,b4,b5) (needs BOTH minds!)
	W5_NULL_CTRL  = 5, // true independent RNG (~500 pm binary control)
}

Config_Kind :: enum u8 {
	C0_SOLO_GW       = 0, // Control: 1 isolated Glasswing Poly V3 (0 Fano edges)
	C1_SOLO_PW       = 1, // Control: 1 isolated Phantomwing RM(2) (0 Fano edges)
	C2_FANO_ALL_GW   = 2, // 7x Glasswing Poly V3 on Fano PG(2,2)
	C3_FANO_ALL_PW   = 3, // 7x Phantomwing RM(2) on Fano PG(2,2)
	C4_FANO_GW5_PW2  = 4, // 5x GW + 2x PW (nodes 0,3 are PW hubs)
	C5_FANO_GW2_PW5  = 5, // 2x GW + 5x PW (nodes 0,3 are GW hubs)
	C6_FANO_ALT_4_3  = 6, // Alternating 4x GW + 3x PW (nodes 1,3,5 = PW)
	C7_FANO_RELAY_GP = 7, // 4x GW upstream -> 3x PW downstream ingesting live GW outputs!
}

Row :: struct {
	world:       World_Kind,
	cfg:         Config_Kind,
	acc_pm:      u32, // causal Fano authority-weighted vote accuracy (ticks 256..1023)
	late_pm:     u32, // ticks 768..1023
	oracle_best: u32, // ceiling reference: best single node's late acc (just for inspection!)
	gw_wins:     u32, // ticks where GW nodes dominated vote
	pw_wins:     u32, // ticks where PW nodes dominated vote
	pw_exact:    u32, // count of PW nodes hitting exact_unique RM(2) solution
}

step_world :: proc "contextless" (w: World_Kind, rng, null_rng: ^u64) -> (x24: u32, y: u8) {
	// 6 primary signal bits + 18 distractor bits (bits 6..23)
	x24 = u32(pc.pc_xorshift64(rng) & 0x00FF_FFFF)
	b0 := u8((x24 >> 0) & 1)
	b1 := u8((x24 >> 1) & 1)
	b2 := u8((x24 >> 2) & 1)
	b3 := u8((x24 >> 3) & 1)
	b4 := u8((x24 >> 4) & 1)
	b5 := u8((x24 >> 5) & 1)

	switch w {
	case .W0_MAJ5:
		y = 1 if (b0 + b1 + b2 + b3 + b4) >= 3 else 0
	case .W1_SKEW_LTF:
		y = 1 if (4*int(b0) + 2*int(b1) + int(b2) + int(b3) + int(b4)) >= 5 else 0
	case .W2_QUAD_BENT:
		y = (b0 & b1) ~ (b2 & b3) ~ (b4 & b5)
	case .W3_3WAY_XOR:
		y = b0 ~ b1 ~ b2
	case .W4_HYBRID_MIX:
		m3 := u8(1) if (b3 + b4 + b5) >= 2 else 0
		y = (b0 & b1) ~ b2 ~ m3
	case .W5_NULL_CTRL:
		y = u8(pc.pc_xorshift64(null_rng) & 1)
	}
	return x24, y
}

// Per-node Phantomwing RM(2) online truth-table accumulator (6-bit input index -> binary output).
PW_Node :: struct {
	obs_mask: u64, // which of the 64 6-bit inputs have been observed
	obs_y:    u64, // observed bit (most recent)
	rm_tt:    u64, // solved RM(2) truth table
	solved:   bool,
	exact:    bool,
	ticks:    u32,
	last_p:   u8,
}

pw_node_predict :: #force_inline proc "contextless" (n: ^PW_Node, idx6: u8) -> u8 {
	k := uint(idx6 & 63)
	if n.solved {
		return u8((n.rm_tt >> k) & 1)
	}
	if ((n.obs_mask >> k) & 1) != 0 {
		return u8((n.obs_y >> k) & 1)
	}
	return 0
}

pw_node_update :: proc "contextless" (n: ^PW_Node, idx6: u8, y: u8, basis: ^[pw.PW4_RM2_MAX_BAS]u64, k_bas: int) {
	k := uint(idx6 & 63)
	bit := u64(1) << k
	n.obs_mask |= bit
	if (y & 1) != 0 { n.obs_y |= bit } else { n.obs_y &= ~bit }
	n.ticks += 1
	// Re-solve RM(2) periodically once enough distinct truth-table cells are seen!
	if !n.exact && n.ticks >= 48 && (n.ticks & 31) == 0 {
		res := pw.pw4_solve_rm2(n.obs_y, n.obs_mask, basis[:], k_bas)
		if res.inconsistent == 0 && res.obs_count >= 24 {
			n.rm_tt  = res.tt
			n.solved = true
			n.exact  = res.exact_unique
		} else if res.inconsistent <= 2 && res.obs_count >= 32 {
			n.rm_tt  = res.tt
			n.solved = true
		}
	}
}

// Which mind sits on node `i` (0=GW, 1=PW)
node_kind :: proc "contextless" (cfg: Config_Kind, i: int) -> int {
	switch cfg {
	case .C0_SOLO_GW:       return 0
	case .C1_SOLO_PW:       return 1
	case .C2_FANO_ALL_GW:   return 0
	case .C3_FANO_ALL_PW:   return 1
	case .C4_FANO_GW5_PW2:  return 1 if (i == 0 || i == 3) else 0
	case .C5_FANO_GW2_PW5:  return 0 if (i == 0 || i == 3) else 1
	case .C6_FANO_ALT_4_3:  return 1 if (i == 1 || i == 3 || i == 5) else 0
	case .C7_FANO_RELAY_GP: return 0 if i < 4 else 1
	}
	return 0
}

// Each Fano node sees a slightly shifted 6-bit local view of the 8 signal/decoy bits,
// plus in C7_FANO_RELAY_GP the 3 downstream PW nodes ingest the live GW outputs!
node_idx6 :: #force_inline proc "contextless" (cfg: Config_Kind, i: int, x24: u32, prev_preds: ^[N_NODES]u8) -> u8 {
	if cfg == .C7_FANO_RELAY_GP && i >= 4 {
		// Downstream PW node on Fano line fuses 4 live GW predictions + 2 raw parity bits!
		g0 := u8(prev_preds[0] & 1)
		g1 := u8(prev_preds[1] & 1)
		g2 := u8(prev_preds[2] & 1)
		g3 := u8(prev_preds[3] & 1)
		b4 := u8((x24 >> uint(i & 3)) & 1)
		b5 := u8((x24 >> uint((i + 1) & 5)) & 1)
		return g0 | (g1 << 1) | (g2 << 2) | (g3 << 3) | (b4 << 4) | (b5 << 5)
	}
	// Cyclic Fano shift: node 0 gets exact bits 0..5; other nodes get rotated 6-bit slices across bits 0..7!
	if i == 0 {
		return u8(x24 & 63)
	}
	sh := uint(i & 1) // slight diversity across the 7 Fano points while keeping signal bits in window
	return u8((x24 >> sh) & 63)
}

Fano_Scratch :: struct {
	gw: [N_NODES]phx.PHX_Poly_Escalator_V3,
	pw: [N_NODES]PW_Node,
}

run_cell :: proc "contextless" (w: World_Kind, cfg: Config_Kind, sc: ^Fano_Scratch) -> Row {
	row := Row{world = w, cfg = cfg}

	// Build exact 6-variable RM(2) basis once (1 + 6 + 15 = 22 basis columns over 64-row truth table)
	pins: [6]u64
	for p in 0 ..< 6 {
		m: u64 = 0
		for row_i in uint(0) ..< 64 {
			if ((row_i >> uint(p)) & 1) != 0 { m |= (u64(1) << row_i) }
		}
		pins[p] = m
	}
	basis: [pw.PW4_RM2_MAX_BAS]u64
	k_bas := pw.pw4_build_rm2_basis(pins[:], 6, ~u64(0), &basis)

	hits, tot, lhits, ltot: u64
	node_late_hits: [N_NODES]u64

	for seed in u64(0) ..< SEEDS {
		w_rng := 0xFA40_0001 ~ (u64(w) * 0x9E37_79B9_7F4A_7C15) ~ ((seed + 1) * 0xD1B5_4A32_D192_ED03)
		n_rng := 0xFA40_BEEF ~ (u64(w) * 0x2545_F491_4F6C_DD1D) ~ ((seed + 1) * 0x94D0_49BB_1331_11EB)
		if w_rng == 0 { w_rng = 1 }
		if n_rng == 0 { n_rng = 1 }

		active_n := 1 if (cfg == .C0_SOLO_GW || cfg == .C1_SOLO_PW) else N_NODES

		for i in 0 ..< N_NODES {
			phx.phx_pe3_reset(&sc.gw[i], true, 160, 256)
			sc.pw[i] = {}
		}

		// Causal authority score per node (sliding 16-tick hit count + Fano neighbor boost!)
		win_hit: [N_NODES]u16
		auth:    [N_NODES]i32
		for i in 0 ..< N_NODES { auth[i] = 8 }
		prev_preds: [N_NODES]u8

		for t in 0 ..< TICKS {
			x24, y := step_world(w, &w_rng, &n_rng)
			y_pm1 := 1 if y != 0 else -1

			preds: [N_NODES]u8
			// Pass 1: Predict (in C7_FANO_RELAY_GP, upstream GW nodes 0..3 execute FIRST, then feed PW nodes 4..6!)
			for i in 0 ..< active_n {
				if node_kind(cfg, i) == 0 {
					// Staggered Fano rotation of x24 so GW nodes have diverse views
					xv := x24
					if i > 0 { xv = (x24 >> uint(i & 1)) | ((x24 & 1) << 23) }
					p := phx.phx_pe3_predict_pm1(&sc.gw[i], xv)
					preds[i] = 1 if p > 0 else 0
				} else {
					src := preds if (cfg == .C7_FANO_RELAY_GP && i >= 4) else prev_preds
					idx6 := node_idx6(cfg, i, x24, &src)
					preds[i] = pw_node_predict(&sc.pw[i], idx6)
				}
			}

			// Causal Fano authority-weighted vote (each node combines itself + its 3 Fano line neighbors)
			vote0, vote1: i32
			gw_w, pw_w: i32
			for i in 0 ..< active_n {
				wt := auth[i]
				if wt < 0 { wt = 0 }
				if active_n == N_NODES {
					// Add gentle Fano-line coherence bonus when node agrees with at least 1 neighbor
					n1 := preds[mod7(i + 1)]
					n2 := preds[mod7(i + 3)]
					n3 := preds[mod7(i + 6)]
					agree := int(n1 == preds[i]) + int(n2 == preds[i]) + int(n3 == preds[i])
					wt += i32(agree)
				}
				if preds[i] == 1 { vote1 += wt } else { vote0 += wt }
				if node_kind(cfg, i) == 0 { gw_w += wt } else { pw_w += wt }
			}
			final_p: u8 = 1 if vote1 > vote0 else 0

			if t >= EVAL_START {
				tot += 1
				if final_p == y { hits += 1 }
				if gw_w > pw_w { row.gw_wins += 1 } else if pw_w > gw_w { row.pw_wins += 1 }
			}
			if t >= LATE_START {
				ltot += 1
				if final_p == y { lhits += 1 }
				for i in 0 ..< active_n {
					if preds[i] == y { node_late_hits[i] += 1 }
				}
			}

			// Pass 2: Strictly causal post-tick update (ZERO future leakage!)
			for i in 0 ..< active_n {
				hit := (preds[i] == y)
				win_hit[i] = (win_hit[i] << 1) | u16(hit)
				auth[i] = i32(pc.pc_popcnt16(win_hit[i]))

				if node_kind(cfg, i) == 0 {
					xv := x24
					if i > 0 { xv = (x24 >> uint(i & 1)) | ((x24 & 1) << 23) }
					_ = phx.phx_pe3_step(&sc.gw[i], xv, y_pm1)
				} else {
					src := preds if (cfg == .C7_FANO_RELAY_GP && i >= 4) else prev_preds
					idx6 := node_idx6(cfg, i, x24, &src)
					pw_node_update(&sc.pw[i], idx6, y, &basis, k_bas)
				}
			}
			prev_preds = preds
		}

		for i in 0 ..< active_n {
			if node_kind(cfg, i) == 1 && sc.pw[i].exact {
				row.pw_exact += 1
			}
		}
	}

	row.acc_pm  = pc.pc_permille(hits, tot)
	row.late_pm = pc.pc_permille(lhits, ltot)
	best_n: u64 = 0
	for i in 0 ..< N_NODES {
		if node_late_hits[i] > best_n { best_n = node_late_hits[i] }
	}
	row.oracle_best = pc.pc_permille(best_n, ltot)
	return row
}
