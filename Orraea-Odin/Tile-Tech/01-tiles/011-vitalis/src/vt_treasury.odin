package vitalis

// ============================================================================
// VT-G2 · V0 + V6 Bounded 3-Currency Conservation Treasury & u128 Sliding Dedup
// Strict invariant across EVERY call (zero unfunded overrides, zero clamps):
//   avail[c] >= 0  &&  issued[c] == avail[c] + reserved[c] + consumed[c]
// Bounded 16 B u128 sliding duplicate-rejection bitmap (win_mask_lo/hi + win_base).
// ============================================================================

vt_check_conservation :: #force_inline proc "contextless" (tr: ^Vitalis_Treasury_64) -> bool {
	for c in 0 ..< 3 {
		if tr.avail[c] < 0 || tr.reserved[c] < 0 || tr.consumed[c] < 0 { return false }
		if tr.issued[c] != tr.avail[c] + tr.reserved[c] + tr.consumed[c] { return false }
	}
	return true
}

vt_mint :: #force_inline proc "contextless" (tr: ^Vitalis_Treasury_64, cur: u8, amount: i32) {
	if amount <= 0 || cur > 2 { return }
	tr.avail[cur] += amount
	tr.issued[cur] += amount
}

vt_retire_excess :: #force_inline proc "contextless" (tr: ^Vitalis_Treasury_64, cur: u8, cap: i32) {
	if cur > 2 { return }
	if tr.avail[cur] > cap {
		ex := tr.avail[cur] - cap
		tr.avail[cur] -= ex
		tr.consumed[cur] += ex
	}
}

// 128-bit sliding duplicate-rejection window helper (uses zero heap memory!)
vt_win_seen_or_mark :: proc "contextless" (tr: ^Vitalis_Treasury_64, reg: ^Vitalis_Regulator_64, op_id: u32) -> (is_dup: bool) {
	if op_id == 0 { return true }
	base := reg.win_base
	if base == 0 {
		reg.win_base = op_id
		tr.win_mask_lo = 1
		tr.win_mask_hi = 0
		return false
	}
	if op_id < base {
		// Older than bounded 128-op horizon -> fail-closed duplicate/stale reject!
		return true
	}
	delta := op_id - base
	if delta >= 128 {
		shift := delta - 127
		if shift >= 128 {
			tr.win_mask_lo = 0
			tr.win_mask_hi = 0
		} else if shift >= 64 {
			s := shift - 64
			tr.win_mask_lo = tr.win_mask_hi >> s
			tr.win_mask_hi = 0
		} else {
			tr.win_mask_lo = (tr.win_mask_lo >> shift) | (tr.win_mask_hi << (64 - shift))
			tr.win_mask_hi >>= shift
		}
		reg.win_base = op_id - 127
		delta = 127
	}
	if delta < 64 {
		bit := u64(1) << delta
		if (tr.win_mask_lo & bit) != 0 { return true }
		tr.win_mask_lo |= bit
	} else {
		bit := u64(1) << (delta - 64)
		if (tr.win_mask_hi & bit) != 0 { return true }
		tr.win_mask_hi |= bit
	}
	return false
}

vt_win_contains :: proc "contextless" (tr: ^Vitalis_Treasury_64, reg: ^Vitalis_Regulator_64, op_id: u32) -> bool {
	if op_id == 0 || reg.win_base == 0 { return false }
	if op_id < reg.win_base { return true }
	delta := op_id - reg.win_base
	if delta >= 128 { return false }
	if delta < 64 { return (tr.win_mask_lo & (u64(1) << delta)) != 0 }
	return (tr.win_mask_hi & (u64(1) << (delta - 64))) != 0
}

vt_reserve_op :: proc "contextless" (
	core: ^Vitalis_Core,
	op_id, parent_id: u32,
	fac_mask: u16,
	cur: u8,
	cost: u16,
	tick: u32,
) -> (ok: bool, slot: u32, rej_dup: bool) {
	if cur > 2 { return false, 0, false }
	if vt_win_contains(&core.treasury, &core.regulator, op_id) {
		core.dup_rejected += 1
		return false, 0, true
	}
	c := i32(cost)
	if core.treasury.avail[cur] < c {
		core.abstained_budget += 1
		return false, 0, false
	}
	_ = vt_win_seen_or_mark(&core.treasury, &core.regulator, op_id)
	core.treasury.avail[cur] -= c
	core.treasury.reserved[cur] += c

	idx := core.receipt_head & 63
	rec := Vitalis_Receipt_32{
		op_id         = op_id,
		parent_id     = parent_id,
		faculty_mask  = fac_mask,
		currency_id   = cur,
		outcome       = VT_OUT_RESERVED,
		generation    = u16(core.generation & 0xFFFF),
		reserved_cost = cost,
		consumed_cost = 0,
		credit_share  = 0,
		issue_tick    = tick,
		complete_tick = 0,
	}
	rec.receipt_crc = vt_receipt_crc(&rec)
	core.receipts[idx] = rec
	core.receipt_head += 1
	if !vt_check_conservation(&core.treasury) {
		core.conserv_viols += 1
		core.regulator.total_viols += 1
	}
	return true, idx, false
}

// Settle partial execution or cancellation: consumes `actual` (<= reserved) and reclaims delta!
vt_settle_op :: proc "contextless" (
	core: ^Vitalis_Core,
	slot: u32,
	actual: u16,
	outcome: u8,
	credit: i16,
	tick: u32,
) -> (reclaimed: u16, ok: bool) {
	idx := slot & 63
	r := &core.receipts[idx]
	if r.outcome != VT_OUT_RESERVED { return 0, false }
	act := actual
	if act > r.reserved_cost { act = r.reserved_cost }
	recl := r.reserved_cost - act
	cur := r.currency_id
	core.treasury.reserved[cur] -= i32(r.reserved_cost)
	core.treasury.consumed[cur] += i32(act)
	core.treasury.avail[cur] += i32(recl)
	core.regulator.total_reclaimed += u32(recl)

	r.consumed_cost = act
	r.outcome = outcome
	r.credit_share = credit
	r.complete_tick = tick
	r.receipt_crc = vt_receipt_crc(r)

	if !vt_check_conservation(&core.treasury) {
		core.conserv_viols += 1
		core.regulator.total_viols += 1
		return recl, false
	}
	return recl, true
}

VT_Endurance_Result :: struct {
	ticks:             u64,
	commits:           u64,
	partial_reclaims:  u64,
	cancellations:     u64,
	dup_rejected:      u64,
	budget_abstains:   u64,
	drought_lux_ops:   u64,
	total_reclaimed:   u64,
	conserv_viols:     u64,
	neg_balance_viols: u64,
	final_issued:      [3]i32,
	final_avail:       [3]i32,
	final_reserved:    [3]i32,
	final_consumed:    [3]i32,
}

// 1,000,000-tick native Odin conservation & drought endurance (ZERO warm allocs!)
vt_run_endurance_1m :: proc "contextless" (core: ^Vitalis_Core) -> (res: VT_Endurance_Result) {
	vt_core_init(core)
	rng := vt_rng_seed(990001)
	TICKS :: u64(1_000_000)
	res.ticks = TICKS
	last_op_id: u32 = 0
	for t in u64(0) ..< TICKS {
		in_drought := (t >= 250_000 && t < 500_000) || (t >= 750_000 && t < 850_000)
		inflow := i32(4) if in_drought else i32(16)
		// Protected Lux developmental floor even in 4x Vita drought!
		g_lux := i32(2) if in_drought else (inflow * i32(core.regulator.ratio_lux_q8)) >> 8
		g_mem := i32(1) if in_drought else (inflow * i32(core.regulator.ratio_mem_q8)) >> 8
		g_vita := inflow - g_lux - g_mem
		vt_mint(&core.treasury, VT_CUR_VITA, g_vita)
		vt_mint(&core.treasury, VT_CUR_LUX, g_lux)
		vt_mint(&core.treasury, VT_CUR_MEMORIA, g_mem)
		vt_retire_excess(&core.treasury, VT_CUR_VITA, 256)
		vt_retire_excess(&core.treasury, VT_CUR_LUX, 128)
		vt_retire_excess(&core.treasury, VT_CUR_MEMORIA, 128)
		core.regulator.metabolic_state = VT_ST_DROUGHT if in_drought else VT_ST_ROUTINE

		// Every 16th tick: inject deliberate duplicate op_id replay check (MUST reject!)
		if (t & 15) == 0 && last_op_id > 0 {
			ok_d, _, dup := vt_reserve_op(core, last_op_id, 0, 1, VT_CUR_VITA, 2, u32(t))
			if !ok_d && dup { res.dup_rejected += 1 }
		}

		// During drought, periodically fund developmental Lux op!
		cur := VT_CUR_LUX if (in_drought && (t & 7) == 0) else (VT_CUR_MEMORIA if (t & 31) == 0 else VT_CUR_VITA)
		cost := u16(1 + (vt_rng_u64(&rng) % 6))
		if in_drought && cur == VT_CUR_VITA {
			// Deliberately probe expensive unaffordable op sometimes to verify honest abstention!
			if (t & 31) == 3 { cost = 200 }
		}
		op_id := core.next_op_id
		core.next_op_id += 1
		ok, slot, _ := vt_reserve_op(core, op_id, last_op_id, u16(1 << (t & 3)), cur, cost, u32(t))
		if !ok {
			res.budget_abstains += 1
		} else {
			last_op_id = op_id
			if in_drought && cur == VT_CUR_LUX { res.drought_lux_ops += 1 }
			mode := vt_rng_u64(&rng) & 7
			if mode == 0 {
				// Cancellation: 0 consumed, 100% reclaimed!
				recl, _ := vt_settle_op(core, slot, 0, VT_OUT_CANCELLED, 0, u32(t))
				res.cancellations += 1
				res.total_reclaimed += u64(recl)
			} else if mode == 1 && cost > 1 {
				// Partial execution: reclaim unused tail!
				act := cost >> 1
				recl, _ := vt_settle_op(core, slot, act, VT_OUT_COMMIT, 1, u32(t))
				res.partial_reclaims += 1
				res.total_reclaimed += u64(recl)
			} else {
				_, _ = vt_settle_op(core, slot, cost, VT_OUT_COMMIT, 1, u32(t))
				res.commits += 1
			}
		}

		for c in 0 ..< 3 {
			if core.treasury.avail[c] < 0 { res.neg_balance_viols += 1 }
		}
		if !vt_check_conservation(&core.treasury) {
			res.conserv_viols += 1
		}
		core.regulator.tick_t = t + 1
	}
	res.final_issued = core.treasury.issued
	res.final_avail = core.treasury.avail
	res.final_reserved = core.treasury.reserved
	res.final_consumed = core.treasury.consumed
	return res
}
