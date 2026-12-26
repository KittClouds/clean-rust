package lacey_a006

// ============================================================================
// REALITY Σ · PANTHEON-LACEY-a006 · MORPHOSIS Core Mechanisms
//   M01 DIAGNOSIS (C00..C07 on paired-cause worlds)
//   M02 EQUIVALENTIA (reaction-class vs causal-id minimax + safety counterexample)
//   M03 STRUCTURA (exact 6-var SWAR ANF + Boolean derivatives, ZETA-a001 witnesses)
//   M04 CONTRAFACTUM (4-slot reversible delta queue + Palindromia + Anamnesis key)
// Zero floats, zero do, ZERO-DIV `/` `%`, zero bright-eye dependencies.
// ============================================================================

// Exact 6-variable Algebraic Normal Form (Mobius transform over GF(2)) on a 64-bit truth table!
anf_u64 :: #force_inline proc "contextless" (f: u64) -> u64 {
	a := f
	a ~= (a & 0x5555_5555_5555_5555) << 1
	a ~= (a & 0x3333_3333_3333_3333) << 2
	a ~= (a & 0x0F0F_0F0F_0F0F_0F0F) << 4
	a ~= (a & 0x00FF_00FF_00FF_00FF) << 8
	a ~= (a & 0x0000_FFFF_0000_FFFF) << 16
	a ~= (a & 0x0000_0000_FFFF_FFFF) << 32
	return a
}

// Boolean derivative df / dx_k for k in [0..5]; returns nonzero iff variable x_k affects f.
bool_deriv_u64 :: #force_inline proc "contextless" (f: u64, k: int) -> u64 {
	masks := [6]u64{
		0x5555_5555_5555_5555,
		0x3333_3333_3333_3333,
		0x0F0F_0F0F_0F0F_0F0F,
		0x00FF_00FF_00FF_00FF,
		0x0000_FFFF_0000_FFFF,
		0x0000_0000_FFFF_FFFF,
	}
	sh := uint(1) << uint(k)
	m := masks[k]
	lo := f & m
	hi := (f >> sh) & m
	return lo ~ hi
}

// Structural summary of a delta truth table (zero-alloc, exact).
Anf_Summary :: struct {
	coord_sens:    u8,  // bit k == 1 iff d(delta)/dx_k != 0
	const_changed: bool,
	added_terms:   i32,
	removed_terms: i32,
	low_deg_chg:   i32, // deg <= 1
	pair_deg_chg:  i32, // deg == 2
	high_deg_chg:  i32, // deg >= 3
	max_deg_chg:   i32,
}

azoth_inspired_anf_diff :: proc "contextless" (f_old, f_new: u64) -> Anf_Summary {
	ao := anf_u64(f_old)
	an := anf_u64(f_new)
	diff_anf := ao ~ an
	delta := f_old ~ f_new
	s: Anf_Summary
	for k in 0 ..< 6 {
		if bool_deriv_u64(delta, k) != 0 {
			s.coord_sens |= (u8(1) << uint(k))
		}
	}
	s.const_changed = (diff_anf & 1) != 0
	m := diff_anf
	for m != 0 {
		// Extract lowest set bit index without clz dependency
		bit := m & (~m + 1)
		idx := 0
		tmp := bit
		for tmp > 1 {
			tmp >>= 1
			idx += 1
		}
		deg := i32(pop64(u64(idx)))
		if (an & bit) != 0 { s.added_terms += 1 } else { s.removed_terms += 1 }
		if deg <= 1 { s.low_deg_chg += 1 }
		else if deg == 2 { s.pair_deg_chg += 1 }
		else { s.high_deg_chg += 1 }
		if deg > s.max_deg_chg { s.max_deg_chg = deg }
		m &= m - 1
	}
	return s
}

// Convert 8x8 table into 4D row-popcount summary for ZETA-a001 wedge2 novelty witness!
tbl_to_z4 :: #force_inline proc "contextless" (tbl: u64) -> [4]i128 {
	out: [4]i128
	for i in 0 ..< 4 {
		r0 := u8((tbl >> uint(i * 16)) & 0xFF)
		r1 := u8((tbl >> uint(i * 16 + 8)) & 0xFF)
		out[i] = i128(pop64(u64(r0)) + pop64(u64(r1)))
	}
	return out
}

// ── M04 · Multi-Slot Reversible Delta Queue (directly attacks MEMBRANA 96.8% discard!) ──
MAX_Q_SLOTS :: 4

Contra_Slot :: struct {
	active:     bool,
	delta_mask: u64, // For XOR, inverse == delta_mask (exact self-inverse!)
	rope_key:   u64, // Compact reconstructive key for Anamnesis_Recon
	kind:       u8,  // 0=local, 1=fiber, 2=transport, 3=recall
	ttl:        i32,
	agree:      i32,
	disagree:   i32,
	need_agree: i32,
	allow_dis:  i32,
	rev_bytes:  i64,
}

Contra_Queue :: struct {
	slots: [MAX_Q_SLOTS]Contra_Slot,
	cap:   int,
}

cq_init :: proc "contextless" (cq: ^Contra_Queue, cap: int) {
	cq^ = {}
	c := cap
	if c < 1 { c = 1 }
	if c > MAX_Q_SLOTS { c = MAX_Q_SLOTS }
	cq.cap = c
}

// Propose candidate without mutating authoritative belief!
cq_propose :: proc "contextless" (
	cq: ^Contra_Queue,
	cm: Contra_Mode,
	delta: u64,
	kind: u8,
	ttl, need, allow_dis: i32,
) -> (queued: bool, contention_drop: bool, rev_b: i64) {
	// Dedup identical pending delta mask (prevents self-contention!)
	for i in 0 ..< cq.cap {
		if cq.slots[i].active && cq.slots[i].delta_mask == delta {
			return false, false, 0
		}
	}
	slot_i := -1
	for i in 0 ..< cq.cap {
		if !cq.slots[i].active { slot_i = i; break }
	}
	if slot_i < 0 {
		return false, true, 0
	}
	rb: i64 = 8 // Sparse XOR delta or inverse mask
	switch cm {
	case .Direct_Auth, .Write_Rollback: rb = 8
	case .Membrana_1Slot: rb = 16
	case .Full_State_Copy: rb = 64
	case .Sparse_Rev_Delta: rb = 8
	case .Palindromia_Rev: rb = 32 // 4x u64 planes checksummed
	case .Anamnesis_Recon: rb = 8  // Compact rope key
	case .Bounded_Counterfact: rb = 16
	}
	cq.slots[slot_i] = Contra_Slot{
		active     = true,
		delta_mask = delta,
		rope_key   = (delta * 0x9E37_79B9_7F4A_7C15) ~ u64(kind),
		kind       = kind,
		ttl        = ttl if ttl > 0 else 16,
		agree      = 0,
		disagree   = 0,
		need_agree = need if need > 0 else 2,
		allow_dis  = allow_dis if allow_dis > 0 else 2,
		rev_bytes  = rb,
	}
	return true, false, rb
}

// Evaluate ALL active queue slots on incoming observation (addr, obs_bit).
// Returns at most one ready commit per tick to avoid double-flipping.
cq_observe :: proc "contextless" (
	cq: ^Contra_Queue,
	cm: Contra_Mode,
	auth_bel: u64,
	addr: int,
	obs_bit: u8,
) -> (has_commit: bool, commit_delta: u64, commit_kind: u8, discards: i64) {
	bm := u64(1) << uint(addr)
	for i in 0 ..< cq.cap {
		sl := &cq.slots[i]
		if !sl.active { continue }
		sl.ttl -= 1
		if (sl.delta_mask & bm) != 0 {
			cand_bit := u8(((auth_bel ~ sl.delta_mask) >> uint(addr)) & 1)
			if cand_bit == obs_bit { sl.agree += 1 } else { sl.disagree += 1 }
		}
		// Reject rule (Membrana_1Slot uses strict instant-kill dis >= 1; others use allow_dis!)
		kill_lim: i32 = 1 if cm == .Membrana_1Slot else sl.allow_dis
		if sl.disagree >= kill_lim && sl.disagree >= sl.agree {
			sl.active = false
			discards += 1
			continue
		}
		if !has_commit && sl.agree >= sl.need_agree && sl.agree > sl.disagree {
			has_commit = true
			commit_delta = sl.delta_mask
			commit_kind = sl.kind
			sl.active = false
			continue
		}
		if sl.ttl <= 0 {
			sl.active = false
			discards += 1
		}
	}
	return
}

// ── M01 · Strictly Causal Diagnostic Classifier (C00..C07) ──
// Policies C00..C06 NEVER see true_cause! Only C07 (evaluator oracle ref) reads it.
Diag_Obs :: struct {
	err_mag:        i32, // Popcount of initial error burst
	repeat_hits:    i32, // Same-addr error repeats
	distinct_addrs: i32, // Distinct errored addresses in window
	win_errs:       i32, // Total errors in window
	forage_alarm:   u8,  // 0=calm, 2=slow drift, 3=fast shock
	perm_cost:      i32, // Ferryman LAPJV min mismatch cost
	aether_hit:     bool,// Matches archived context
	pal_ok:         bool,// Palindromia integrity check
	anf_max_deg:    i32, // Max Boolean ANF degree delta
	anf_high_terms: i32, // deg >= 3 terms changed
	zeta_novel:     bool,// wedge2_d4 != 0
	gradual_slope:  i32, // Slow error ramp indicator
	multi_cause:    bool,// Both gauge + local residual nonzero
	unseen_sig:     bool,// Out-of-library high-deg + non-perm + non-recall
}

diagnose_cause :: proc "contextless" (pol: Diag_Policy, o: Diag_Obs, true_cause: Cause_Id) -> (pred: Cause_Id, obs_cost: i64) {
	switch pol {
	case .C07_Oracle_Ref:
		return true_cause, 0 // Evaluator-only upper bound!
	case .C00_Error_Mag:
		if o.err_mag <= 1 { return .Transient_Noise, 1 }
		if o.err_mag <= 4 { return .Abrupt_Circuit, 1 }
		return .Persistent_Shift, 1
	case .C01_Temporal_Accum:
		if o.win_errs <= 1 { return .Transient_Noise, 2 }
		if o.gradual_slope >= 1 { return .Gradual_Circuit, 2 }
		if o.repeat_hits >= 2 { return .Persistent_Shift, 2 }
		return .Abrupt_Circuit, 2
	case .C02_Surprise_Credit:
		if o.forage_alarm == 2 { return .Gradual_Circuit, 4 }
		if o.forage_alarm == 3 && o.distinct_addrs >= 4 { return .Persistent_Shift, 4 }
		if o.repeat_hits >= 2 { return .Abrupt_Circuit, 4 }
		return .Transient_Noise, 4
	case .C03_Glasswing_Local:
		if o.repeat_hits >= 3 && o.distinct_addrs <= 2 { return .Abrupt_Circuit, 5 }
		if o.forage_alarm == 2 { return .Gradual_Circuit, 5 }
		if o.err_mag >= 4 && o.distinct_addrs >= 4 { return .Competing_Interf, 5 }
		return .Transient_Noise, 5
	case .C04_Struct_Witness:
		if !o.pal_ok { return .State_Corruption, 10 }
		if o.aether_hit { return .Recurring_Struct, 10 }
		if o.perm_cost <= 1 && o.distinct_addrs >= 4 { return .Gauge_Transform, 10 }
		if o.anf_high_terms >= 2 && o.zeta_novel { return .Structural_Novelty, 10 }
		if o.multi_cause { return .Simult_Compound, 10 }
		return .Abrupt_Circuit, 10
	case .C05_Compat_Fiber:
		// Uses hypothesis fiber compatibility counts (refuses when ambiguous!)
		if o.unseen_sig { return .Unknown_Unseen, 12 }
		if !o.pal_ok { return .State_Corruption, 12 }
		if o.aether_hit { return .Recurring_Struct, 12 }
		if o.multi_cause { return .Simult_Compound, 12 }
		if o.perm_cost == 0 && o.distinct_addrs >= 4 { return .Gauge_Transform, 12 }
		if o.anf_high_terms >= 2 { return .Structural_Novelty, 12 }
		if o.distinct_addrs >= 4 && o.forage_alarm >= 2 { return .Competing_Interf, 12 }
		if o.gradual_slope >= 1 { return .Gradual_Circuit, 12 }
		if o.repeat_hits >= 2 { return .Persistent_Shift, 12 }
		return .Transient_Noise, 12
	case .C06_Combined_Evidence:
		// Full temporal + structural + integrity fusion with explicit Unknown_Unseen handling!
		if !o.pal_ok { return .State_Corruption, 14 }
		if o.unseen_sig { return .Unknown_Unseen, 14 }
		if o.multi_cause { return .Simult_Compound, 14 }
		if o.aether_hit { return .Recurring_Struct, 14 }
		if o.perm_cost == 0 && o.distinct_addrs >= 4 { return .Gauge_Transform, 14 }
		if o.anf_high_terms >= 2 && o.zeta_novel { return .Structural_Novelty, 14 }
		if o.distinct_addrs >= 4 && o.win_errs >= 5 && o.repeat_hits <= 1 { return .Competing_Interf, 14 }
		if o.gradual_slope >= 1 && o.forage_alarm == 2 { return .Gradual_Circuit, 14 }
		if o.win_errs <= 1 && o.repeat_hits == 0 { return .Transient_Noise, 14 }
		if o.distinct_addrs <= 2 && o.repeat_hits >= 2 { return .Abrupt_Circuit, 14 }
		return .Persistent_Shift, 14
	}
	return .Unknown_Unseen, 0
}

// ── M02 · Map Cause -> Safe Reaction Class (explicit action + safety footprint!) ──
cause_to_rx :: proc "contextless" (c: Cause_Id) -> Rx_Class {
	switch c {
	case .Transient_Noise:    return .Rx_Ignore_Wait
	case .Persistent_Shift:   return .Rx_Fiber_Row_Flip
	case .Abrupt_Circuit:     return .Rx_Local_Bit_Fix
	case .Gradual_Circuit:    return .Rx_Fiber_Row_Flip
	case .Gauge_Transform:    return .Rx_Gauge_Transport
	case .Structural_Novelty: return .Rx_Fiber_Row_Flip
	case .Recurring_Struct:   return .Rx_Recall_Context
	case .Competing_Interf:   return .Rx_Escalate_Unknown
	case .State_Corruption:   return .Rx_Repair_Corrupt
	case .Simult_Compound:    return .Rx_Escalate_Unknown
	case .Unknown_Unseen:     return .Rx_Escalate_Unknown
	}
	return .Rx_Escalate_Unknown
}
