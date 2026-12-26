package lacey_a004

// ============================================================================
// PANTHEON-LACEY-a004 · MORPHOGENESIS Developmental, Neoteny, Immunis &
// Allostasis Kernels (Strict zero-float, zero-do, ZERO-DIV `/` `%`!)
// ============================================================================

DUAL_OP_MASKS := [8]u64{
	0x0000_0000_0000_0000, 0x55AA_55AA_55AA_55AA, 0xAA55_AA55_AA55_AA55, 0x33CC_33CC_33CC_33CC,
	0xCC33_CC33_CC33_CC33, 0x5555_5555_5555_5555, 0xAAAA_AAAA_AAAA_AAAA, 0xFFFF_FFFF_FFFF_FFFF,
}

ema_bp :: #force_inline proc "contextless" (ema: i32, bit: bool) -> i32 {
	obs: i32 = 10000 if bit else 0
	return ema + ((obs - ema) >> 5)
}

// E48 ONTOGENESIS + E49 NEOTENY State (bounded fixed arrays, O(1)!)
Dev_State :: struct {
	g_mat:       u8,     // Global maturity [0..63]
	rx_mat:      [4]u8,  // Per-reaction maturity: 0=local, 1=fiber, 2=transport, 3=recall
	loc_mat:     [64]u8, // Localized per-address maturity [0..63]
	reopen_cd:   i32,
	reopen_mask: u64,    // Tracks which addresses are currently neotenized
}

// Compute effective threshold delta from maturity (shift-only, zero-div!)
dev_eff_thresh :: #force_inline proc "contextless" (
	ds:       ^Dev_State,
	mat_mode: Mat_Mode,
	neo_mode: Neo_Mode,
	base_th:  i32,
	addr:     int,
	t:        i64,
	rng:      ^Rng,
) -> (eff_th: i32, reg_ops: i64) {
	if neo_mode == .Permanent_HighPlas { return 1, 1 }
	if mat_mode == .None { return base_th, 0 }
	reg_ops = 3
	m: u8 = 0
	switch mat_mode {
	case .None:          m = 0
	case .Global_Endog:  m = ds.g_mat
	case .Per_Reaction:  m = ds.rx_mat[0]
	case .Localized_64:  m = ds.loc_mat[addr]
	case .Chronological:
		// Wall-clock schedule: matures linearly with (t >> 5), capped at 63!
		ct := t >> 5
		m = u8(63) if ct > 63 else u8(ct)
	case .Random_Mat:
		m = u8(rng_u64(rng) & 63)
	}
	// Maturity maps cleanly into threshold offset: [0..15]->-1 (plastic!), [16..39]->0, [40..63]->+2 (consolidated!)
	if m < 16 { return max(base_th - 1, 1), reg_ops }
	if m >= 40 { return min(base_th + 2, 6), reg_ops }
	if m >= 28 { return min(base_th + 1, 6), reg_ops }
	return base_th, reg_ops
}

// Endogenous maturation step + E49 localized vs global rejuvenation!
dev_step :: #force_inline proc "contextless" (
	ds:       ^Dev_State,
	mat_mode: Mat_Mode,
	neo_mode: Neo_Mode,
	addr:     int,
	err_bit:  bool,
	streak:   i32,
	win_errs: i32,
) -> (reopened: bool, reg_ops: i64) {
	if ds.reopen_cd > 0 { ds.reopen_cd -= 1 }
	if mat_mode == .None || mat_mode == .Chronological || mat_mode == .Random_Mat { return false, 0 }
	reg_ops = 4
	if !err_bit {
		if ds.g_mat < 63 { ds.g_mat += 1 }
		if ds.loc_mat[addr] < 63 { ds.loc_mat[addr] += 1 }
		if ds.rx_mat[0] < 63 { ds.rx_mat[0] += 1 }
		ds.reopen_mask &= ~(u64(1) << uint(addr))
		return false, reg_ops
	}
	// Contradiction observed! Should we trigger E49 NEOTENY rejuvenation?
	if neo_mode == .Localized_Reopen && streak >= 2 && ds.loc_mat[addr] >= 24 {
		// Reopen ONLY this address (and leave the other 63 mature addresses protected!)
		ds.loc_mat[addr] = 0
		ds.reopen_mask |= (u64(1) << uint(addr))
		return true, reg_ops + 2
	}
	if neo_mode == .Global_Rejuvenate && win_errs >= 6 && ds.reopen_cd <= 0 {
		// Global rejuvenation control: wipes maturity across ALL 64 addresses!
		ds.g_mat = 0
		for a in 0 ..< 64 { ds.loc_mat[a] = 0 }
		ds.rx_mat = {0, 0, 0, 0}
		ds.reopen_mask = ~u64(0)
		ds.reopen_cd = 16
		return true, reg_ops + 16
	}
	// Mild endogenous decay on single contradiction
	if ds.g_mat > 0 { ds.g_mat -= 1 }
	if ds.loc_mat[addr] > 0 { ds.loc_mat[addr] -= 1 }
	return false, reg_ops
}

// E52 IMMUNIS · High-Specificity Reversible Probation & Reaction-Specific Suppression
Prob_V4 :: struct {
	active:     bool,
	backup_bel: u64,
	left:       i32,
	errs:       i32,
	oks:        i32,
	recent_rev: i32,
	cool:       i32,
}

imm_veto_local :: #force_inline proc "contextless" (
	imm:      Imm_Mode,
	win_errs: i32,
	n_ea:     i32,
	streak:   i32,
	eff_th:   i32,
	mat_val:  u8,
) -> bool {
	if imm == .None { return false }
	if imm == .Strict_Immunis {
		// High-specificity immune gate targeting >=50% fm reduction vs Shelter!
		// Rejects isolated blips, scattered diffuse noise, AND protects mature addresses unless repeated!
		if streak <= 1 && win_errs <= 5 { return true }
		if n_ea >= 4 && streak <= 2 { return true }
		if mat_val >= 32 && streak < 3 { return true }
		return false
	}
	if imm == .Reaction_Prob || imm == .Combined_A003 {
		if n_ea >= 3 && streak < eff_th && win_errs <= 4 { return true }
		if streak <= 1 && win_errs <= 3 { return true }
	}
	return false
}

// E53 ALLOSTASIS · Predictive Demand-Forecasting Metabolic Allocator (zero-div!)
Allo_State :: struct {
	demand_ema:  i32, // Shift-only EMA of recent energy demand pressure
	demand_prev: i32,
	trend:       i32, // demand_ema - demand_prev (positive = surging volatility!)
	ticks:       i32,
}

allo_update :: #force_inline proc "contextless" (as: ^Allo_State, err_bit: bool) {
	obs: i32 = 10000 if err_bit else 0
	nxt := as.demand_ema + ((obs - as.demand_ema) >> 4)
	as.ticks += 1
	if (as.ticks & 15) == 0 {
		as.trend = nxt - as.demand_prev
		as.demand_prev = nxt
	}
	as.demand_ema = nxt
}

// Kind: 0=local, 1=fiber, 2=transport, 3=recall
allo_admit :: #force_inline proc "contextless" (
	mode:   Allo_Mode,
	as:     ^Allo_State,
	energy: i64,
	cap:    i64,
	cost:   i64,
	kind:   int,
	rng:    ^Rng,
) -> (admit: bool, held: bool, reg_ops: i64) {
	if mode == .Unbounded || cap <= 0 { return true, false, 0 }
	if energy < cost { return false, true, 1 }
	switch mode {
	case .Unbounded, .Hard_Cap_Fixed:
		return true, false, 1
	case .Reserve_A003:
		if energy < (cap >> 3) {
			if kind == 3 || as.demand_ema >= 2500 { return true, false, 2 }
			return false, true, 2
		}
		if energy < (cap >> 2) && kind == 0 && as.demand_ema < 1800 { return false, true, 2 }
		return true, false, 2
	case .Allostatic_Pred:
		// Forecast next-window demand: f = ema + (trend >> 1)
		forecast := as.demand_ema + (as.trend >> 1)
		// Under low cap (<= 125) OR surging demand, conserve expensive unverified writes and prioritize
		// high-leverage recall(3) & transport(2) + genuine high-confidence shifts!
		if cap <= 125 {
			if kind == 0 && energy < (cap >> 1) && forecast < 2200 { return false, true, 4 }
			if kind == 1 && energy < (cap >> 2) && forecast < 1800 { return false, true, 4 }
		} else {
			if energy < (cap >> 2) && kind == 0 && forecast < 1600 { return false, true, 4 }
			if energy < (cap >> 3) && kind != 3 && forecast < 2800 { return false, true, 4 }
		}
		return true, false, 4
	case .Random_Allo:
		if energy < (cap >> 1) && (rng_u64(rng) & 1) == 0 { return false, true, 2 }
		return true, false, 2
	}
	return true, false, 1
}
