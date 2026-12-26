package pantheon_synkrasis_a003

// ============================================================================
// PANTHEON-SYNKRASIS-a003:
//   - R06/R07: General graph coloring, local repair & EDGE RETIREMENT (SYMPHONIA)
//   - R08: Real KODI candidate-fiber elimination (Bank_Miss / Unique / Ambiguous)
//   - R09: Real ECHOMANTIA row-topology acquisition
//   - R04: Observable-only earned conditional dispatcher
//   - R18: Canonical event-by-event replay hash
// Zero floats, zero do.
// ============================================================================

Syn3_Kodi_Status :: enum u8 {
	Bank_Miss,
	Unique_Candidate,
	Ambiguous_Multi,
}

Syn3_Action :: enum u8 {
	Reuse_Baseline,
	Accept_Certified,
	Direct_O1_Total,
	Walsh_Full_FWHT,
	Kodi_Discriminate,
	Echo_Topology_Scan,
	Local_Color_Repair,
	Abstain_Ambiguous,
}

Syn3_State :: struct {
	n           : int,
	adj         : [MAX_N]u32, // General undirected adjacency matrix (bit j set => edge (i,j))
	colors      : [MAX_N]u8,
	b_vec       : [MAX_N]i64,
	v_hat       : [MAX_N]i64,
	op_gen      : u32,
	obs_gen     : u32,
	topo_gen    : u32,
	cert_gen    : u32,
	kodi_mask   : u32,
	rng_state   : u64,
	replay_hash : u64,
	bill        : Syn3_Bill,
}

syn3_event_fold :: #force_inline proc "contextless" (st: ^Syn3_State, step: u32, action: Syn3_Action, val: i64) {
	h := st.replay_hash
	h = syn3_mix64(h, u64(step))
	h = syn3_mix64(h, u64(action))
	h = syn3_mix64(h, u64(st.op_gen) | (u64(st.topo_gen) << 32))
	h = syn3_mix64(h, u64(val))
	h = syn3_mix64(h, st.bill.op_calls)
	st.replay_hash = h
}

// R06: Verify proper coloring over general acquired graph adj[0..n-1]
syn3_coloring_valid :: proc "contextless" (st: ^Syn3_State) -> bool {
	for i in 0 ..< st.n {
		mask := st.adj[i]
		for j := i + 1; j < st.n; j += 1 {
			if (mask & (u32(1) << uint(j))) != 0 {
				st.bill.color_checks += 1
				if st.colors[i] == st.colors[j] { return false }
			}
		}
	}
	return true
}

// R06 & R07: Add or retire edge (u, v) and run incremental local conflict repair!
syn3_update_edge :: proc "contextless" (st: ^Syn3_State, u, v: int, active: bool) {
	if u == v || u < 0 || v < 0 || u >= st.n || v >= st.n { return }
	bu := u32(1) << uint(u)
	bv := u32(1) << uint(v)
	had := (st.adj[u] & bv) != 0
	if active && !had {
		st.adj[u] |= bv
		st.adj[v] |= bu
		st.bill.edge_adds += 1
		st.topo_gen += 1
		// Incremental local repair ONLY on vertex v (if conflicted)
		if st.colors[v] == st.colors[u] {
			used: u32 = 0
			for nb in 0 ..< st.n {
				if (st.adj[v] & (u32(1) << uint(nb))) != 0 {
					used |= (u32(1) << uint(st.colors[nb]))
					st.bill.color_checks += 1
				}
			}
			for c in u8(0) ..< 32 {
				if (used & (u32(1) << uint(c))) == 0 {
					st.colors[v] = c
					st.bill.color_repairs += 1
					break
				}
			}
		}
	} else if !active && had {
		st.adj[u] &= ~bv
		st.adj[v] &= ~bu
		st.bill.edge_retires += 1
		st.topo_gen += 1
	}
}

// R08: Actual KODI candidate-fiber elimination against observed total interference!
syn3_kodi_discriminate :: proc "contextless" (
	st          : ^Syn3_State,
	cand_totals : []i64, // admitted prior bank of candidate total-interference signatures
	observed_b  : i64,
) -> (status: Syn3_Kodi_Status, surviving_mask: u32) {
	cnt := 0
	for i in 0 ..< len(cand_totals) {
		st.bill.kodi_evals += 1
		if cand_totals[i] == observed_b {
			surviving_mask |= (u32(1) << uint(i))
			cnt += 1
		}
	}
	st.kodi_mask = surviving_mask
	if cnt == 0 { return .Bank_Miss, 0 }
	if cnt == 1 { return .Unique_Candidate, surviving_mask }
	return .Ambiguous_Multi, surviving_mask
}

// R09: Actual ECHOMANTIA topology acquisition over black-box operator for row target
syn3_echo_scan_row :: proc "contextless" (
	env    : ^Syn3_Env,
	target : int,
	x      : []i64,
	st     : ^Syn3_State,
) -> bool {
	for j in 0 ..< env.n {
		if j == target { continue }
		probe: [MAX_N]i64
		probe[j] = x[j]
		y: [MAX_N]i64
		if !syn3_eval(env, probe[:env.n], y[:env.n], &st.bill) { return false }
		st.bill.echo_probes += 1
		st.v_hat[j] = y[target]
		syn3_update_edge(st, target, j, y[target] != 0)
	}
	return true
}

// R04: Real observable-only earned conditional dispatcher!
//   Objective O1 (total interference): 1 sign-conjugated probe (negate target only!)
//   Objective O3 (full source vector): shared-baseline Walsh + live FWHT
syn3_earned_dispatch_step :: proc "contextless" (
	env       : ^Syn3_Env,
	x         : []i64,
	target    : int,
	need_full : bool,
	cache     : ^Syn3_Baseline_Cache,
	st        : ^Syn3_State,
	step_idx  : u32,
) -> (action: Syn3_Action, val: i64, ok: bool) {
	// If certificate is fresh for current operator epoch AND not forced full, reuse!
	if !need_full && st.cert_gen == env.op_gen && st.op_gen == env.op_gen {
		action = .Accept_Certified
		val = st.b_vec[0]
		syn3_event_fold(st, step_idx, action, val)
		return action, val, true
	}
	// If operator changed, invalidate stale cert and cache!
	if st.op_gen != env.op_gen {
		st.op_gen = env.op_gen
		cache.valid = false
	}
	if !need_full {
		// Objective O1: cheapest exact total interference = 1 sign-conjugated probe isolating target!
		// Negate ONLY target block: (F(x)_t - F(D_t x)_t)/2 = sum_{j!=t} A_{tj} x_j!
		y_base: [MAX_N]i64
		if cache.valid && cache.op_gen == env.op_gen {
			for i in 0 ..< env.n { y_base[i] = cache.y[i] }
			st.bill.cache_hits += 1
		} else {
			if !syn3_eval(env, x, y_base[:env.n], &st.bill) { return .Abstain_Ambiguous, 0, false }
			cache.valid = true; cache.op_gen = env.op_gen
			for i in 0 ..< env.n { cache.x[i] = x[i]; cache.y[i] = y_base[i] }
		}
		dx: [MAX_N]i64
		for j in 0 ..< env.n { dx[j] = x[j] }
		dx[target] = -x[target]
		st.bill.sign_flips += 1
		y_m: [MAX_N]i64
		if !syn3_eval(env, dx[:env.n], y_m[:env.n], &st.bill) { return .Abstain_Ambiguous, 0, false }
		diff, okd := syn3_checked_add(y_base[target], y_m[target], &st.bill) // Wait: y_base = self + q; y_m = -self + q => sum = 2*q!
		if !okd || (diff & 1) != 0 { return .Abstain_Ambiguous, 0, false }
		val = diff >> 1
		st.b_vec[0] = val
		st.obs_gen += 1
		st.cert_gen = env.op_gen
		action = .Direct_O1_Total
		syn3_event_fold(st, step_idx, action, val)
		return action, val, true
	}
	// Objective O3: full source vector via shared-baseline Walsh + live walshveil FWHT!
	if !syn3_acquire_full_b(env, x, target, cache, st.b_vec[:env.n], &st.bill) {
		return .Abstain_Ambiguous, 0, false
	}
	if !syn3_reconstruct_live_fwht(st.b_vec[:env.n], env.n, st.v_hat[:env.n], &st.bill) {
		return .Abstain_Ambiguous, 0, false
	}
	for r in 1 ..< env.n {
		syn3_update_edge(st, target, r, st.v_hat[r] != 0)
	}
	st.obs_gen += 1
	st.cert_gen = env.op_gen
	action = .Walsh_Full_FWHT
	syn3_event_fold(st, step_idx, action, st.v_hat[1])
	return action, st.v_hat[1], true
}
