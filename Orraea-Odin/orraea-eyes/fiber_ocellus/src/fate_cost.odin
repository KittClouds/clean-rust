package fiber_ocellus

// ============================================================================
// Blade 4 · [Fate-Cost Toll Ledger]
// Explicitly decouples Survival_Quotient (viability equivalence) from
// Directed_Cost_Quotient (stamped [valid_from_tick, next_change_lo)).
// Exact overflow-free i128 multi-route interval-rate breakpoint computation,
// NB2-G1 tie-safe (Confirmed_Tie at t0; zero raw-handle tie-breaking).
// ============================================================================

Survival_Class :: struct {
	class_id:   u32,
	is_viable:  bool,
	cost_at_t0: i64,
	rate:       i64,
}

// Proves strongly lumpable survival classes (both viable) diverge on directed escape cost.
survival_vs_cost_split_check :: proc "contextless" (a, b: Survival_Class) -> (same_survival: bool, cost_split: bool) {
	same_survival = (a.class_id == b.class_id) && (a.is_viable == b.is_viable)
	cost_split = (a.cost_at_t0 != b.cost_at_t0) || (a.rate != b.rate)
	return same_survival, cost_split
}

// Exact overflow-free i128 multi-route interval-rate validity window [t0, next_change_lo).
// Against adversary choosing r_hi[opt] for the winner and r_lo[k] for each rival k:
//   dt_k = floor((c_k - c_opt - 1) / (r_hi[opt] - r_lo[k])) + 1 when delta_r > 0.
fate_cost_window :: proc "contextless" (costs, r_lo, r_hi: []i64, t0: u64) -> Fate_Cost_Window {
	m := len(costs)
	if m == 0 || len(r_lo) != m || len(r_hi) != m {
		return Fate_Cost_Window{status = .Refused_Invalid_Interval, winner_idx = -1}
	}
	for k := 0; k < m; k += 1 {
		if r_lo[k] > r_hi[k] {
			return Fate_Cost_Window{status = .Refused_Invalid_Interval, winner_idx = -1}
		}
	}
	min_c := costs[0]
	for k := 1; k < m; k += 1 {
		if costs[k] < min_c {
			min_c = costs[k]
		}
	}
	opt := -1
	ties := u32(0)
	for k := 0; k < m; k += 1 {
		if costs[k] == min_c {
			if opt == -1 {
				opt = k
			}
			ties += 1
		}
	}
	// NB2-G1: never break a tie on raw route handle/index!
	if ties > 1 {
		return Fate_Cost_Window{
			valid_from_tick = t0,
			next_change_lo  = t0,
			winner_idx      = -1,
			tie_count       = ties,
			status          = .Confirmed_Tie,
		}
	}

	next_change := max(u64)
	for k := 0; k < m; k += 1 {
		if k == opt {
			continue
		}
		diff_c := i128(costs[k]) - i128(costs[opt]) // strictly > 0
		diff_r := i128(r_hi[opt]) - i128(r_lo[k])   // worst-case adversary gap
		if diff_r > 0 {
			dt := (diff_c - 1) / diff_r + 1
			// Safe u128 addition against u64 overflow.
			cand := u128(t0) + u128(dt)
			if cand < u128(next_change) {
				next_change = u64(cand)
			}
		}
	}
	return Fate_Cost_Window{
		valid_from_tick = t0,
		next_change_lo  = next_change,
		winner_idx      = i32(opt),
		tie_count       = 1,
		status          = .Valid_Window,
	}
}

// Fail-closed tick validity query for Directed_Cost_Quotient.
fate_cost_eval_at :: proc "contextless" (win: Fate_Cost_Window, now_tick: u64) -> Fate_Status {
	if win.status != .Valid_Window {
		return win.status
	}
	if now_tick < win.valid_from_tick || now_tick >= win.next_change_lo {
		return .Cost_Quotient_Tick_Stale
	}
	return .Valid_Window
}
