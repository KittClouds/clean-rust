package reality_sigma

// ============================================================================
// Organ E · Delayed Teaching Queue & Organ F · Historical Interpretation
// Binds delayed feedback strictly to (slot, slot_gen) identity — never raw slot
// alone when enforce_gen_check == 1 — plus explicit stale/duplicate rejection.
// ============================================================================

TEACH_STATUS_NONE    :: u8(0)
TEACH_STATUS_APPLIED :: u8(1)
TEACH_STATUS_STALE   :: u8(2)
TEACH_STATUS_DUP     :: u8(3)

sigma_queue_push :: proc "contextless" (core: ^Sigma_Core_State, slot: u8, label: u8) -> bool {
	if core.q_len >= SIGMA_QUEUE_CAP {
		return false
	}
	core.queue[core.q_tail] = Sigma_Feedback_Entry{
		slot  = slot,
		label = label & 1,
		gen   = core.slot_gen[slot],
	}
	core.q_tail = (core.q_tail + 1) % SIGMA_QUEUE_CAP
	core.q_len += 1
	return true
}

sigma_queue_pop :: proc "contextless" (core: ^Sigma_Core_State) -> (entry: Sigma_Feedback_Entry, ok: bool) {
	if core.q_len == 0 {
		return entry, false
	}
	entry = core.queue[core.q_head]
	core.q_head = (core.q_head + 1) % SIGMA_QUEUE_CAP
	core.q_len -= 1
	return entry, true
}

// Applies a single delayed feedback record if its generation still matches the slot occupant.
sigma_apply_delayed_entry :: proc "contextless" (
	core:     ^Sigma_Core_State,
	entry:    Sigma_Feedback_Entry,
	mode:     Bank_Mode,
	counters: ^Sigma_Counters = nil,
) -> u8 {
	if entry.slot >= SIGMA_BANK_CAP {
		if counters != nil {
			counters.stale_rejected += 1
		}
		core.last_teach_status = TEACH_STATUS_STALE
		return TEACH_STATUS_STALE
	}
	if core.enforce_gen_check != 0 && entry.gen != core.slot_gen[entry.slot] {
		if counters != nil {
			counters.stale_rejected += 1
		}
		core.last_teach_status = TEACH_STATUS_STALE
		core.last_teach_slot = entry.slot
		core.last_teach_label = entry.label
		return TEACH_STATUS_STALE
	}
	_ = sigma_apply_association(core, entry.slot, entry.label, mode, counters)
	core.last_teach_status = TEACH_STATUS_APPLIED
	core.last_teach_slot = entry.slot
	core.last_teach_label = entry.label
	return TEACH_STATUS_APPLIED
}

// Enqueues current experience's delayed feedback and pops/applies the matured entry when q_len > delay.
// Matches experiment.py lines 112-124 exactly when enforce_gen_check == 0 (or 1 when no slot replacements occur).
sigma_feedback_cycle :: proc "contextless" (
	core:     ^Sigma_Core_State,
	slot:     u8,
	label:    u8,
	mode:     Bank_Mode,
	counters: ^Sigma_Counters = nil,
) -> u8 {
	_ = sigma_queue_push(core, slot, label)
	if core.q_len > core.delay {
		entry, ok := sigma_queue_pop(core)
		if ok {
			return sigma_apply_delayed_entry(core, entry, mode, counters)
		}
	}
	core.last_teach_status = TEACH_STATUS_NONE
	return TEACH_STATUS_NONE
}

// Explicit external delayed teaching interface (checks BOTH duplicate seq and generation identity!).
sigma_teach_tagged :: proc "contextless" (
	core:         ^Sigma_Core_State,
	slot:         u8,
	label:        u8,
	expected_gen: u16,
	teach_seq:    u32,
	mode:         Bank_Mode,
	counters:     ^Sigma_Counters = nil,
) -> u8 {
	if teach_seq != 0 && teach_seq <= core.last_teach_seq {
		if counters != nil {
			counters.dup_rejected += 1
		}
		core.last_teach_status = TEACH_STATUS_DUP
		return TEACH_STATUS_DUP
	}
	st := sigma_apply_delayed_entry(core, Sigma_Feedback_Entry{slot = slot, label = label & 1, gen = expected_gen}, mode, counters)
	if teach_seq != 0 && st == TEACH_STATUS_APPLIED {
		core.last_teach_seq = teach_seq
	}
	return st
}
