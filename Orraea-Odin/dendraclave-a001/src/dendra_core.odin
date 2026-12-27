package dendraclave

// DENDRACLAVE-A001 · Native three-memory architecture (Chronicle, Grammar, Court).
// Strict separation of immutable Chronicle provenance, revisable Grammar epochs,
// and continuously conditioned Court hypotheses. Zero globals, zero heap allocations.

// Deterministic FNV-1a 32-bit hash for epoch archive integrity verification.
fnv32_step :: proc(h: u32, b: u8) -> u32 {
	x := h ~ u32(b)
	return x * 16777619
}

// Deterministic FNV-1a 64-bit hash for origin root commitment.
fnv64_step :: proc(h: u64, b: u8) -> u64 {
	x := h ~ u64(b)
	return x * 1099511628211
}

fnv64_u64 :: proc(h: u64, v: u64) -> u64 {
	cur := h
	for sh: u64 = 0; sh < 64; sh += 8 {
		cur = fnv64_step(cur, u8((v >> sh) & 0xFF))
	}
	return cur
}

// Compute checksum over an entire Grammar_Epoch to verify immutable preservation.
epoch_compute_checksum :: proc(ep: ^Grammar_Epoch) -> u32 {
	h: u32 = 2166136261
	h = fnv32_step(h, ep.dim)
	h = fnv32_step(h, ep.gen_count)
	h = fnv32_step(h, ep.epoch_id)
	for i: u8 = 0; i < ep.gen_count; i += 1 {
		g := &ep.gens[i]
		for r: u8 = 0; r < ep.dim; r += 1 {
			h = fnv32_step(h, g.rows[r])
			h = fnv32_step(h, g.inv_rows[r])
		}
		h = fnv32_step(h, g.bias)
		h = fnv32_step(h, g.inv_bias)
		h = fnv32_step(h, g.rank)
		h = fnv32_step(h, g.invertible)
	}
	return h
}

// Initialize Dendraclave_Core inside caller-owned memory (zero heap allocation).
core_init :: proc(c: ^Dendraclave_Core, dim: u8, stationary_mode: bool) {
	c^ = {}
	c.dim = dim
	c.stationary_mode = stationary_mode ? 1 : 0
	c.court.refute_threshold = DEFAULT_REFUTE_CERT
	c.epoch_count = 1
	c.active_epoch = 0
	c.epochs[0].dim = dim
	c.epochs[0].epoch_id = 0
	c.epochs[0].created_event = 0
}

// Append an admitted observation to the immutable Chronicle (append-only).
chronicle_append :: proc(
	c: ^Dendraclave_Core,
	branch_id: u16,
	epoch_id: u8,
	gen_hint: u8,
	x: u8,
	y: u8,
	kernel_bits: u8,
	kernel_bit_count: u8,
	flags: u8,
	link_group: u8,
) -> u32 {
	ev_id := c.next_event_id
	c.next_event_id += 1
	if c.chronicle_count < MAX_CHRONICLE {
		idx := c.chronicle_count
		c.chronicle[idx] = Chronicle_Entry{
			event_id         = ev_id,
			branch_id        = branch_id,
			epoch_id         = epoch_id,
			gen_hint         = gen_hint,
			x                = x,
			y                = y,
			kernel_bits      = kernel_bits,
			kernel_bit_count = kernel_bit_count,
			flags            = flags,
			link_group       = link_group,
		}
		c.chronicle_count += 1
	}
	return ev_id
}

// Add an acquired generator to an epoch in Grammar memory.
epoch_add_gen :: proc(c: ^Dendraclave_Core, epoch_id: u8, g: Affine_Gen) -> u8 {
	ep := &c.epochs[epoch_id]
	if ep.gen_count >= MAX_GENS_PER_EPOCH {
		return 255
	}
	idx := ep.gen_count
	gg := g
	gg.gen_id = idx
	gg.epoch_id = epoch_id
	ep.gens[idx] = gg
	ep.gen_count += 1
	return idx
}

// Seal an epoch immutably and lock its checksum.
epoch_seal :: proc(c: ^Dendraclave_Core, epoch_id: u8) {
	ep := &c.epochs[epoch_id]
	ep.sealed = 1
	ep.checksum = epoch_compute_checksum(ep)
}

// Check if an epoch explains a transition (x -> y) via any of its generators.
epoch_matches_obs :: proc(ep: ^Grammar_Epoch, x: u8, y: u8, ops: ^u64) -> (bool, u8) {
	for i: u8 = 0; i < ep.gen_count; i += 1 {
		if ep.gens[i].valid != 0 {
			pred := affine_apply(&ep.gens[i], x, ops)
			if pred == y {
				return true, i
			}
		}
	}
	return false, 255
}

// Create a hypothetical composite branch R_{seq[len-1]} o ... o R_{seq[0]} in Court memory.
// Strictly separate from Chronicle: marked is_hypothesis = 1, verified_count = 0.
court_add_hypothesis_branch :: proc(
	c: ^Dendraclave_Core,
	epoch_id: u8,
	gen_seq: []u8,
	ops: ^u64,
) -> u16 {
	if c.branch_count >= MAX_BRANCHES || len(gen_seq) == 0 || len(gen_seq) > 4 {
		return 65535
	}
	ep := &c.epochs[epoch_id]
	comp := ep.gens[gen_seq[0]]
	for i := 1; i < len(gen_seq); i += 1 {
		outer := &ep.gens[gen_seq[i]]
		comp = affine_compose(outer, &comp, ops)
	}
	bid := c.branch_count
	bh := Branch_Hypothesis{
		composed       = comp,
		branch_id      = bid,
		verified_count = 0,
		epoch_id       = epoch_id,
		seq_len        = u8(len(gen_seq)),
		is_hypothesis  = 1,
	}
	for i := 0; i < len(gen_seq); i += 1 {
		bh.gen_seq[i] = gen_seq[i]
	}
	c.branches[bid] = bh
	c.branch_count += 1
	return bid
}

// Create a hypothetical composite branch by extending an existing parent branch by one generator:
// child = outer_gen o parent_branch (Yggdrasil-style branching causal tree, 1 composition step).
court_extend_hypothesis_branch :: proc(
	c: ^Dendraclave_Core,
	parent_branch_id: u16,
	outer_gen_id: u8,
	ops: ^u64,
) -> u16 {
	if c.branch_count >= MAX_BRANCHES || parent_branch_id >= c.branch_count {
		return 65535
	}
	par := &c.branches[parent_branch_id]
	if par.seq_len >= 4 {
		return 65535
	}
	ep := &c.epochs[par.epoch_id]
	outer := &ep.gens[outer_gen_id]
	comp := affine_compose(outer, &par.composed, ops)
	bid := c.branch_count
	bh := Branch_Hypothesis{
		composed       = comp,
		branch_id      = bid,
		verified_count = 0,
		epoch_id       = par.epoch_id,
		seq_len        = par.seq_len + 1,
		is_hypothesis  = 1,
	}
	for i: u8 = 0; i < par.seq_len; i += 1 {
		bh.gen_seq[i] = par.gen_seq[i]
	}
	bh.gen_seq[par.seq_len] = outer_gen_id
	c.branches[bid] = bh
	c.branch_count += 1
	return bid
}

// Verify a real observation against a hypothetical branch; appends ONLY the verified event
// to the immutable Chronicle without polluting Chronicle with untested predictions.
court_verify_branch_obs :: proc(c: ^Dendraclave_Core, branch_id: u16, x: u8, y: u8, ops: ^u64) -> bool {
	if branch_id >= c.branch_count {
		return false
	}
	bh := &c.branches[branch_id]
	pred := affine_apply(&bh.composed, x, ops)
	if pred == y {
		bh.verified_count += 1
		chronicle_append(c, branch_id, bh.epoch_id, 255, x, y, 0, 0, FLAG_OBSERVED | FLAG_VERIFIED_HYP, LINK_NONE)
		return true
	}
	return false
}

// Enumerate all 24 invertible affine maps in AGL(2, 2) canonically inside Court_State.
court_init_agl2 :: proc(c: ^Dendraclave_Core) {
	if c.court.agl2_ready != 0 {
		return
	}
	cnt: u8 = 0
	for r0: u8 = 1; r0 < 4; r0 += 1 {
		for r1: u8 = 1; r1 < 4; r1 += 1 {
			if r0 == r1 {
				continue
			}
			// Rows r0, r1 are distinct nonzero vectors in GF(2)^2 -> invertible (rank 2)
			for b: u8 = 0; b < 4; b += 1 {
				rows: [MAX_DIM]u8
				rows[0] = r0
				rows[1] = r1
				g := affine_make(2, rows, b, cnt, 0, nil)
				c.court.all_agl2[cnt] = g
				cnt += 1
			}
		}
	}
	c.court.agl2_ready = 1
}

// Exact small-world exhaustive solver for d = 2, k = 2 distinct invertible affine generators
// modulo global label permutation (all C(24, 2) = 276 unordered pairs).
// Enforces public link_group constraints without ever supplying generator IDs.
// Respects stationary fail-closed lock: zero silent regime creation on contradiction.
court_solve_d2_k2 :: proc(
	c: ^Dendraclave_Core,
	obs: []Obs_Pair,
	require_nonempty: bool,
	ops: ^u64,
) -> (surviving: u16, verdict: u8, forced_bit_mask: u8, false_singletons: u32) {
	court_init_agl2(c)
	c.court.surviving_count = 0

	// Identify active link groups (0..7)
	group_present: [8]u8
	num_groups: u32 = 0
	num_unlinked: u32 = 0
	for i := 0; i < len(obs); i += 1 {
		lg := obs[i].link_group
		if lg == LINK_NONE {
			num_unlinked += 1
		} else if lg < 8 {
			if group_present[lg] == 0 {
				group_present[lg] = 1
				num_groups += 1
			}
		}
	}
	total_units := num_unlinked + num_groups

	// Pre-evaluate every AGL(2,2) map on all 4 inputs for exact billing
	eval_tbl: [AGL2_COUNT][4]u8
	for m: u8 = 0; m < AGL2_COUNT; m += 1 {
		for x: u8 = 0; x < 4; x += 1 {
			eval_tbl[m][x] = affine_apply(&c.court.all_agl2[m], x, ops)
		}
	}

	// Exhaustively test all 276 distinct unordered pairs {i, j}
	for i: u8 = 0; i < AGL2_COUNT; i += 1 {
		for j := i + 1; j < AGL2_COUNT; j += 1 {
			group_allow: [8]u8
			for g: u8 = 0; g < 8; g += 1 {
				group_allow[g] = 0b11
			}

			ok := true
			only_0: u32 = 0
			only_1: u32 = 0
			both_u: u32 = 0

			for e := 0; e < len(obs); e += 1 {
				x := obs[e].x & 3
				y := obs[e].y & 3
				m0: u8 = (eval_tbl[i][x] == y) ? 1 : 0
				m1: u8 = (eval_tbl[j][x] == y) ? 2 : 0
				allow := m0 | m1
				if ops != nil {
					ops^ += 1
				}
				if allow == 0 {
					ok = false
					break
				}
				lg := obs[e].link_group
				if lg == LINK_NONE {
					if allow == 1 {
						only_0 += 1
					} else if allow == 2 {
						only_1 += 1
					} else {
						both_u += 1
					}
				} else if lg < 8 {
					group_allow[lg] &= allow
					if group_allow[lg] == 0 {
						ok = false
						break
					}
				}
			}

			if !ok {
				continue
			}

			// Tally active link groups into only_0 / only_1 / both_u
			for g: u8 = 0; g < 8; g += 1 {
				if group_present[g] != 0 {
					ga := group_allow[g]
					if ga == 1 {
						only_0 += 1
					} else if ga == 2 {
						only_1 += 1
					} else {
						both_u += 1
					}
				}
			}

			if require_nonempty {
				if total_units < 2 || (only_0 + both_u) == 0 || (only_1 + both_u) == 0 {
					continue
				}
			}

			idx := c.court.surviving_count
			c.court.surviving_pairs[idx] = [2]u8{i, j}
			c.court.surviving_count += 1
		}
	}

	surviving = c.court.surviving_count
	if surviving == 0 {
		verdict = VERDICT_CONTRADICTION
		// Stationary fail-closed lock: never silently create a new regime
		c.court.verdict = verdict
		return 0, verdict, 0, 0
	} else if surviving == 1 {
		verdict = VERDICT_IDENTIFIED
	} else {
		verdict = VERDICT_AMBIGUOUS
	}
	c.court.verdict = verdict

	// Compute forced common predictions across ALL surviving families
	// For each input x in 0..3, collect bitmask of all reachable outputs in {0..3}.
	forced_bit_mask = 0b11
	for x: u8 = 0; x < 4; x += 1 {
		out_set: u8 = 0
		for s: u16 = 0; s < surviving; s += 1 {
			pi := c.court.surviving_pairs[s][0]
			pj := c.court.surviving_pairs[s][1]
			yi := eval_tbl[pi][x]
			yj := eval_tbl[pj][x]
			out_set |= (u8(1) << yi) | (u8(1) << yj)
		}
		// Check whether bit 0 (a_out) is constant across out_set
		has_a0 := (out_set & 0b0101) != 0
		has_a1 := (out_set & 0b1010) != 0
		if has_a0 && has_a1 {
			forced_bit_mask &= ~u8(0b01)
		}
		// Check whether bit 1 (b_out) is constant across out_set
		has_b0 := (out_set & 0b0011) != 0
		has_b1 := (out_set & 0b1100) != 0
		if has_b0 && has_b1 {
			forced_bit_mask &= ~u8(0b10)
		}
	}

	// Because we emit singleton identification strictly when surviving == 1,
	// ambiguous cases (surviving > 1) emit zero singleton family claims.
	false_singletons = 0
	return surviving, verdict, forced_bit_mask, false_singletons
}

// Check if a specific unordered pair of Affine_Gen matches the sole surviving Court pair.
court_sole_survivor_equals :: proc(c: ^Dendraclave_Core, target0: ^Affine_Gen, target1: ^Affine_Gen) -> bool {
	if c.court.surviving_count != 1 {
		return false
	}
	p0 := &c.court.all_agl2[c.court.surviving_pairs[0][0]]
	p1 := &c.court.all_agl2[c.court.surviving_pairs[0][1]]
	direct := affine_equal(p0, target0) && affine_equal(p1, target1)
	swapped := affine_equal(p0, target1) && affine_equal(p1, target0)
	return direct || swapped
}

// Certified online epoch plasticity step (Approved Lock #1):
//   - Requires >= refute_threshold (3) independent refuted transitions before forking.
//   - Single-tick glitches are quarantined with zero spurious forks.
//   - Before creating a new epoch, checks immutable Epoch Archive for exact match;
//     resurrects archived epoch with ZERO re-learning ops if all refutation witnesses match.
//   - Returns: (matched_active, forked_new, resurrected_old, quarantined)
Online_Step_Result :: struct {
	matched_active:  bool,
	forked_new:      bool,
	resurrected_old: bool,
	quarantined:     bool,
	matched_gen_id:  u8,
	active_epoch:    u8,
}

core_online_step :: proc(
	c: ^Dendraclave_Core,
	x: u8,
	y: u8,
	clean_streak: ^u8,
	ops: ^u64,
) -> Online_Step_Result {
	res: Online_Step_Result
	ep := &c.epochs[c.active_epoch]
	matched, gid := epoch_matches_obs(ep, x, y, ops)
	if matched {
		chronicle_append(c, 0, c.active_epoch, gid, x, y, 0, 0, FLAG_OBSERVED, LINK_NONE)
		clean_streak^ += 1
		// After 2 consecutive clean active-epoch transitions, clear isolated single-tick quarantine
		if clean_streak^ >= 2 && c.court.refute_count > 0 {
			c.court.refute_count = 0
		}
		res.matched_active = true
		res.matched_gen_id = gid
		res.active_epoch = c.active_epoch
		return res
	}

	// Refutation against active epoch
	clean_streak^ = 0
	if c.stationary_mode != 0 {
		// Stationary fail-closed: record contradiction, zero silent regimes
		c.court.verdict = VERDICT_CONTRADICTION
		chronicle_append(c, 0, c.active_epoch, 255, x, y, 0, 0, FLAG_OBSERVED | FLAG_QUARANTINED, LINK_NONE)
		res.quarantined = true
		res.active_epoch = c.active_epoch
		return res
	}

	if c.court.refute_count < REFUTE_BUF_CAP {
		c.court.refute_buf[c.court.refute_count] = Obs_Pair{x = x, y = y, link_group = LINK_NONE}
		c.court.refute_count += 1
	}

	if c.court.refute_count < c.court.refute_threshold {
		// Quarantine below refutation certificate threshold: ZERO spurious forks
		c.court.quarantined_noise += 1
		chronicle_append(c, 0, c.active_epoch, 255, x, y, 0, 0, FLAG_OBSERVED | FLAG_QUARANTINED, LINK_NONE)
		res.quarantined = true
		res.active_epoch = c.active_epoch
		return res
	}

	// Certified refutation reached (>= refute_threshold independent transitions)!
	// Step 1: Check immutable Epoch Archive for resurrection (ZERO re-learning ops!)
	for eid: u8 = 0; eid < c.epoch_count; eid += 1 {
		if eid == c.active_epoch {
			continue
		}
		cand := &c.epochs[eid]
		if cand.sealed == 0 || cand.gen_count == 0 {
			continue
		}
		all_match := true
		for k: u8 = 0; k < c.court.refute_count; k += 1 {
			bx := c.court.refute_buf[k].x
			by := c.court.refute_buf[k].y
			ok_m, _ := epoch_matches_obs(cand, bx, by, ops)
			if !ok_m {
				all_match = false
				break
			}
		}
		if all_match {
			// Seal current epoch before switching back
			if c.epochs[c.active_epoch].sealed == 0 {
				epoch_seal(c, c.active_epoch)
			}
			c.active_epoch = eid
			cand.resurrect_count += 1
			c.court.resurrections += 1
			// Back-adjust quarantined count for the buffered witnesses that actually belonged to this shift
			shift_buf_cnt := u16(c.court.refute_count - 1)
			if c.court.quarantined_noise >= shift_buf_cnt {
				c.court.quarantined_noise -= shift_buf_cnt
			}
			c.court.refute_count = 0
			chronicle_append(c, 0, eid, 255, x, y, 0, 0, FLAG_OBSERVED, LINK_NONE)
			res.resurrected_old = true
			res.active_epoch = eid
			return res
		}
	}

	// Step 2: Genuine novel causal epoch -> archive current epoch immutably and fork
	if c.epochs[c.active_epoch].sealed == 0 {
		epoch_seal(c, c.active_epoch)
	}
	if c.epoch_count < MAX_EPOCHS {
		new_id := c.epoch_count
		c.epoch_count += 1
		c.epochs[new_id].dim = c.dim
		c.epochs[new_id].epoch_id = new_id
		c.epochs[new_id].created_event = c.next_event_id
		c.active_epoch = new_id
		c.court.certified_forks += 1
		shift_buf_cnt := u16(c.court.refute_count - 1)
		if c.court.quarantined_noise >= shift_buf_cnt {
			c.court.quarantined_noise -= shift_buf_cnt
		}
		c.court.refute_count = 0
		chronicle_append(c, 0, new_id, 255, x, y, 0, 0, FLAG_OBSERVED, LINK_NONE)
		res.forked_new = true
		res.active_epoch = new_id
		return res
	}

	res.active_epoch = c.active_epoch
	return res
}

// Explicit Chronicle lookup fallback for incompressible / non-affine regimes (D06).
chronicle_lookup :: proc(c: ^Dendraclave_Core, x: u8) -> (y: u8, found: bool) {
	for i := int(c.chronicle_count) - 1; i >= 0; i -= 1 {
		e := &c.chronicle[i]
		if (e.flags & FLAG_CHRONICLE_ONLY) != 0 && e.x == x {
			return e.y, true
		}
	}
	return 0, false
}
