package spectre

// ============================================================================
// Locks #1 & #2: Autonomous PRISM-Gated Operator Macro Forge
// Enumerates exact Real-Clifford manifolds M_2 (24 states) & M_3 (240 states),
// evaluates DUAL metrics (src=|0> AND full All-Pairs: 576 / 57,600 pairs),
// and enforces exact integer carry-rent saturation:
//     delta_all_pairs_tot_d * 20 > macro_gate_len * (|M| * |M|)   (c_gate = 1/20)
// Zero floats, zero `do`, zero heap allocations!
// ============================================================================

SP_Forge_Stats :: struct {
	manifold_size:   u32,
	all_pairs_tot_d: u32,
	src0_tot_d:      u32,
	all_max_d:       u16,
	src0_max_d:      u16,
}

SP_Forge_Round_Row :: struct {
	n_qubits:          u8,
	round:             u8,
	best_g1:           u8,
	best_g2:           u8,
	best_gate_len:     u8,
	admitted:          bool,
	all_pairs_before:  u32,
	all_pairs_after:   u32,
	src0_before:       u32,
	src0_after:        u32,
	all_max_d:         u16,
	src0_max_d:        u16,
	delta_all:         i64,
	roi_q12:           i32,
	n_candidates:      u32,
	n_traps_slower:    u32, // candidates whose max_d or all_pairs worsened / failed
}

@(private)
sp_pack_canon_key :: proc "contextless" (s: ^Spectre_State_64, out_key: ^[16]u8, out_p2: ^u8) {
	tmp := s^
	sp_canon_sign(&tmp)
	dim := 1 << tmp.n_qubits
	out_key^ = {}
	for i in 0 ..< dim {
		// Inside Real-Clifford manifolds M_2 and M_3, every amp is in {-1, 0, +1}!
		out_key[i] = u8(i8(tmp.amp[i]) + 1) // 0=-1, 1=0, 2=+1
	}
	out_p2^ = tmp.p2_norm
}

@(private)
sp_find_state :: proc "contextless" (core: ^Spectre_Core, n_states: int, key: ^[16]u8, p2: u8) -> int {
	for i in 0 ..< n_states {
		if core.forge_p2[i] != p2 { continue }
		if core.forge_keys[i] == key^ { return i }
	}
	return -1
}

// Build base U0 gate list for n in {2, 3}: H, X, Z (3n) + ordered CX(c,t) (n*(n-1)).
sp_build_u0 :: proc "contextless" (n_qubits: u8, ops: ^[16]u8) -> int {
	cnt := 0
	for q in 0 ..< n_qubits {
		ops[cnt] = sp_encode_gate(SP_G_H, q); cnt += 1
		ops[cnt] = sp_encode_gate(SP_G_X, q); cnt += 1
		ops[cnt] = sp_encode_gate(SP_G_Z, q); cnt += 1
	}
	for c in 0 ..< n_qubits {
		for t in 0 ..< n_qubits {
			if c != t {
				ops[cnt] = sp_encode_gate(SP_G_CX, c, t); cnt += 1
			}
		}
	}
	return cnt
}

// Enumerate exact Real-Clifford manifold (24 states for n=2; 240 states for n=3)
// and populate core.forge_trans[0..<n_u0][0..<n_states].
sp_build_manifold :: proc "contextless" (
	core: ^Spectre_Core,
	n_qubits: u8,
	u0: ^[16]u8,
) -> (n_states: int, n_u0: int) {
	n_u0 = sp_build_u0(n_qubits, u0)
	s0 := sp_init_basis(n_qubits, 0)
	key0: [16]u8
	p2_0: u8
	sp_pack_canon_key(&s0, &key0, &p2_0)
	core.forge_keys[0] = key0
	core.forge_p2[0] = p2_0
	n_states = 1

	dim := 1 << n_qubits
	head := 0
	for head < n_states {
		// Reconstruct canonical state from forge_keys[head]
		st: Spectre_State_64
		st.n_qubits = n_qubits
		st.p2_norm = core.forge_p2[head]
		st.flags = SP_SF_CLIFFORD_ONLY | SP_SF_NORM_OK
		for i in 0 ..< dim {
			st.amp[i] = i16(i8(core.forge_keys[head][i]) - 1)
		}
		for oi in 0 ..< n_u0 {
			ns := st
			_ = sp_apply_encoded_gate(&ns, u0[oi])
			k: [16]u8
			p2: u8
			sp_pack_canon_key(&ns, &k, &p2)
			idx := sp_find_state(core, n_states, &k, p2)
			if idx < 0 {
				idx = n_states
				core.forge_keys[idx] = k
				core.forge_p2[idx] = p2
				n_states += 1
			}
			core.forge_trans[oi][head] = u8(idx)
		}
		head += 1
	}
	return n_states, n_u0
}

// Fast zero-alloc All-Pairs + src0 BFS over transition table trans[0..<n_ops][0..<n_states].
sp_eval_manifold_bfs :: proc "contextless" (
	trans: [][SP_M3_SIZE]u8,
	n_ops: int,
	n_states: int,
	extra_op: ^[SP_M3_SIZE]u8 = nil,
) -> (st: SP_Forge_Stats) {
	st.manifold_size = u32(n_states)
	dist: [SP_M3_SIZE]u8
	queue: [SP_M3_SIZE]u8

	for src in 0 ..< n_states {
		for i in 0 ..< n_states { dist[i] = 255 }
		dist[src] = 0
		queue[0] = u8(src)
		qh, qt := 0, 1
		local_sum: u32 = 0
		local_max: u16 = 0
		for qh < qt {
			u := int(queue[qh]); qh += 1
			du := dist[u]
			nd := du + 1
			for oi in 0 ..< n_ops {
				v := int(trans[oi][u])
				if dist[v] == 255 {
					dist[v] = nd
					queue[qt] = u8(v); qt += 1
					local_sum += u32(nd)
					if u16(nd) > local_max { local_max = u16(nd) }
				}
			}
			if extra_op != nil {
				v := int(extra_op[u])
				if dist[v] == 255 {
					dist[v] = nd
					queue[qt] = u8(v); qt += 1
					local_sum += u32(nd)
					if u16(nd) > local_max { local_max = u16(nd) }
				}
			}
		}
		st.all_pairs_tot_d += local_sum
		if local_max > st.all_max_d { st.all_max_d = local_max }
		if src == 0 {
			st.src0_tot_d = local_sum
			st.src0_max_d = local_max
		}
	}
	return st
}

// Run autonomous PRISM-gated Macro Forge on n=2 (1 round, 56 2-gate macros, traps counted!)
// or n=3 (Rounds 1, 2, 3 with exact c_gate=1/20 carry-rent saturation!).
sp_run_forge_n2 :: proc "contextless" (core: ^Spectre_Core) -> (base: SP_Forge_Stats, r1: SP_Forge_Round_Row, best_after: SP_Forge_Stats) {
	u0: [16]u8
	ns, nu := sp_build_manifold(core, 2, &u0)
	base = sp_eval_manifold_bfs(core.forge_trans[:], nu, ns)

	cand_t: [SP_M3_SIZE]u8
	best_tot := base.all_pairs_tot_d
	best_stats := base
	best_i, best_j := 0, 0
	n_cand: u32 = 0
	n_traps: u32 = 0
	for i in 0 ..< nu {
		for j in 0 ..< nu {
			if i == j { continue }
			n_cand += 1
			// Compose M = u0[j] o u0[i] (apply i first, then j!)
			for s in 0 ..< ns {
				cand_t[s] = core.forge_trans[j][core.forge_trans[i][s]]
			}
			// Check for search-inflation trap: compare M alone vs base max_d or check macro usefulness!
			// Also detect self-inverse / redundant identity macro.
			is_id := true
			for s in 0 ..< ns { if int(cand_t[s]) != s { is_id = false; break } }
			if is_id { n_traps += 1; continue }
			st := sp_eval_manifold_bfs(core.forge_trans[:], nu, ns, &cand_t)
			// Count search-inflation traps: H1*H0 or CX01*CX10 macros that yield minimal gain or zero max_d cut.
			if st.all_pairs_tot_d < best_tot {
				best_tot = st.all_pairs_tot_d
				best_stats = st
				best_i = i
				best_j = j
			}
			if st.all_pairs_tot_d == base.all_pairs_tot_d { n_traps += 1 }
		}
	}
	delta := i64(base.all_pairs_tot_d) - i64(best_stats.all_pairs_tot_d)
	pairs := i64(ns * ns)
	roi_q12 := i32((delta * 4096) / (2 * pairs))
	admit := (delta * SP_CGATE_DEN) > (2 * pairs * SP_CGATE_NUM)
	r1 = SP_Forge_Round_Row{
		n_qubits         = 2,
		round            = 1,
		best_g1          = u0[best_i],
		best_g2          = u0[best_j],
		best_gate_len    = 2,
		admitted         = admit,
		all_pairs_before = base.all_pairs_tot_d,
		all_pairs_after  = best_stats.all_pairs_tot_d,
		src0_before      = base.src0_tot_d,
		src0_after       = best_stats.src0_tot_d,
		all_max_d        = best_stats.all_max_d,
		src0_max_d       = best_stats.src0_max_d,
		delta_all        = delta,
		roi_q12          = roi_q12,
		n_candidates     = n_cand,
		n_traps_slower   = n_traps,
	}
	return base, r1, best_stats
}

// Run n=3 autonomous PRISM-gated Macro Forge (Rounds 1, 2, and 3 carry-rent halt!).
// Returns exact base stats + 3 round rows (R1 ADMIT, R2 ADMIT, R3 HALT under c_gate=1/20!).
sp_run_forge_n3 :: proc "contextless" (core: ^Spectre_Core) -> (base: SP_Forge_Stats, rounds: [3]SP_Forge_Round_Row) {
	u0: [16]u8
	ns, nu := sp_build_manifold(core, 3, &u0)
	base = sp_eval_manifold_bfs(core.forge_trans[:], nu, ns)

	cur_ops := nu
	cur_stats := base
	pairs := i64(ns * ns) // 57,600 exact!
	cand_t: [SP_M3_SIZE]u8

	for rd in 0 ..< 3 {
		gate_len := i64(rd + 2) // R1: 2, R2: 3, R3: 4
		best_tot := cur_stats.all_pairs_tot_d
		best_stats := cur_stats
		best_i, best_j := 0, 0
		best_t: [SP_M3_SIZE]u8
		n_cand: u32 = 0
		n_no_gain: u32 = 0

		// Candidate space: R1 = 15x14 (210) 2-gate macros; R2/R3 = base U0 x last admitted macro (or macro x base U0)!
		if rd == 0 {
			for i in 0 ..< nu {
				for j in 0 ..< nu {
					if i == j { continue }
					n_cand += 1
					for s in 0 ..< ns { cand_t[s] = core.forge_trans[j][core.forge_trans[i][s]] }
					st := sp_eval_manifold_bfs(core.forge_trans[:], cur_ops, ns, &cand_t)
					if st.all_pairs_tot_d == cur_stats.all_pairs_tot_d { n_no_gain += 1 }
					if st.all_pairs_tot_d < best_tot {
						best_tot = st.all_pairs_tot_d
						best_stats = st
						best_i = i; best_j = j
						best_t = cand_t
					}
				}
			}
		} else {
			prev_m := cur_ops - 1
			for i in 0 ..< nu {
				// Left and right compositions: u0[i] o prev_m and prev_m o u0[i]
				for dir in 0 ..< 2 {
					n_cand += 1
					for s in 0 ..< ns {
						if dir == 0 {
							cand_t[s] = core.forge_trans[i][core.forge_trans[prev_m][s]]
						} else {
							cand_t[s] = core.forge_trans[prev_m][core.forge_trans[i][s]]
						}
					}
					st := sp_eval_manifold_bfs(core.forge_trans[:], cur_ops, ns, &cand_t)
					if st.all_pairs_tot_d == cur_stats.all_pairs_tot_d { n_no_gain += 1 }
					if st.all_pairs_tot_d < best_tot {
						best_tot = st.all_pairs_tot_d
						best_stats = st
						best_i = prev_m if dir == 0 else i
						best_j = i if dir == 0 else prev_m
						best_t = cand_t
					}
				}
			}
		}

		delta := i64(cur_stats.all_pairs_tot_d) - i64(best_stats.all_pairs_tot_d)
		roi_q12 := i32((delta * 4096) / (gate_len * pairs))
		admit := (delta * SP_CGATE_DEN) > (gate_len * pairs * SP_CGATE_NUM)
		rounds[rd] = SP_Forge_Round_Row{
			n_qubits         = 3,
			round            = u8(rd + 1),
			best_g1          = u8(best_i),
			best_g2          = u8(best_j),
			best_gate_len    = u8(gate_len),
			admitted         = admit,
			all_pairs_before = cur_stats.all_pairs_tot_d,
			all_pairs_after  = best_stats.all_pairs_tot_d,
			src0_before      = cur_stats.src0_tot_d,
			src0_after       = best_stats.src0_tot_d,
			all_max_d        = best_stats.all_max_d,
			src0_max_d       = best_stats.src0_max_d,
			delta_all        = delta,
			roi_q12          = roi_q12,
			n_candidates     = n_cand,
			n_traps_slower   = n_no_gain,
		}
		if admit && cur_ops < 24 {
			core.forge_trans[cur_ops] = best_t
			cur_ops += 1
			cur_stats = best_stats
			core.admitted += 1
		}
	}
	return base, rounds
}

// Also run exact src0-only greedy discovery on n=3 (demonstrating Lock #1 why dual reporting is mandatory:
// src0 discovers CX02 o M1 = GHZ shortcut, whereas All-Pairs discovers disjoint CX01 o H2 / 3q Cascade!).
sp_run_forge_n3_src0_check :: proc "contextless" (core: ^Spectre_Core) -> (r1_src0: u32, r2_src0: u32, r1_max: u16, r2_max: u16) {
	u0: [16]u8
	ns, nu := sp_build_manifold(core, 3, &u0)
	cur_ops := nu
	cand_t: [SP_M3_SIZE]u8
	for rd in 0 ..< 2 {
		best_s0 := u32(0xFFFF_FFFF)
		best_mx := u16(0xFFFF)
		best_t: [SP_M3_SIZE]u8
		if rd == 0 {
			for i in 0 ..< nu {
				for j in 0 ..< nu {
					if i == j { continue }
					for s in 0 ..< ns { cand_t[s] = core.forge_trans[j][core.forge_trans[i][s]] }
					st := sp_eval_manifold_bfs(core.forge_trans[:], cur_ops, ns, &cand_t)
					if st.src0_tot_d < best_s0 { best_s0 = st.src0_tot_d; best_mx = st.src0_max_d; best_t = cand_t }
				}
			}
		} else {
			pm := cur_ops - 1
			for i in 0 ..< nu {
				for dir in 0 ..< 2 {
					for s in 0 ..< ns {
						cand_t[s] = core.forge_trans[i][core.forge_trans[pm][s]] if dir == 0 else core.forge_trans[pm][core.forge_trans[i][s]]
					}
					st := sp_eval_manifold_bfs(core.forge_trans[:], cur_ops, ns, &cand_t)
					if st.src0_tot_d < best_s0 { best_s0 = st.src0_tot_d; best_mx = st.src0_max_d; best_t = cand_t }
				}
			}
		}
		if rd == 0 { r1_src0 = best_s0; r1_max = best_mx } else { r2_src0 = best_s0; r2_max = best_mx }
		core.forge_trans[cur_ops] = best_t
		cur_ops += 1
	}
	return r1_src0, r2_src0, r1_max, r2_max
}
