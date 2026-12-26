package reality_sigma

// ============================================================================
// Organ C · Plastic Representation Bank & Organ D · Association Memory
// Zero-float, 16-slot 32-bit binary prototypes with unsupervised saturating
// bit plasticity [-7, +7] and separate signed bounded classification votes.
// Preserves exact deterministic lowest-index tie-breaking and slot_gen IDs.
// ============================================================================

sigma_bank_observe :: proc "contextless" (
	core:     ^Sigma_Core_State,
	z:        u32,
	mode:     Bank_Mode,
	counters: ^Sigma_Counters = nil,
) -> (slot: u8, recruited: bool) {
	if mode == .Static {
		k := u8(z & 15)
		if core.n_slots == 0 {
			for i in 0 ..< SIGMA_BANK_CAP {
				core.keys[i] = u32(i)
				core.votes[i] = 0
				core.slot_gen[i] = u16(i + 1)
			}
			core.n_slots = SIGMA_BANK_CAP
			core.next_gen = SIGMA_BANK_CAP + 1
		}
		return k, false
	}

	// Find minimum Hamming distance; deterministic lowest-slot index breaks ties!
	best_d := 33
	best_k := 0
	n := int(core.n_slots)
	for i in 0 ..< n {
		d := sigma_pop32(core.keys[i] ~ z)
		if counters != nil {
			counters.popcount_ops += 1
		}
		if d < best_d {
			best_d = d
			best_k = i
		}
	}

	recruit_thresh := 12 if (mode == .Wide || mode == .Mirror) else 8
	if best_d > recruit_thresh && n < SIGMA_BANK_CAP {
		best_k = n
		core.keys[best_k] = z
		core.votes[best_k] = 0
		for i in 0 ..< SIGMA_WIRES {
			core.traces[best_k][i] = 0
		}
		if core.next_gen == 0 {
			core.next_gen = 1
		}
		core.slot_gen[best_k] = core.next_gen
		core.next_gen += 1
		core.n_slots = u8(n + 1)
		recruited = true
		if counters != nil {
			counters.recruits += 1
		}
	}

	if mode != .Freeze {
		q := core.keys[best_k]
		for i in 0 ..< SIGMA_WIRES {
			bit := int((z >> uint(i)) & 1)
			v := sigma_sat_i8_7(int(core.traces[best_k][i]) + 2 * bit - 1)
			core.traces[best_k][i] = v
			if v != 0 {
				m := u32(1) << uint(i)
				q = (q | m) if (v > 0) else (q & ~m)
			}
		}
		core.keys[best_k] = q
		if counters != nil {
			counters.plast_writes += SIGMA_WIRES
		}
	}
	return u8(best_k), recruited
}

// Association memory readout (logically separate from unsupervised representation updates!).
sigma_predict_slot :: #force_inline proc "contextless" (core: ^Sigma_Core_State, slot: u8) -> u8 {
	raw := u8(1) if core.votes[slot] > 0 else u8(0)
	return raw ~ core.sign
}

// Direct supervised association update on slot k with optional global mirror control.
sigma_apply_association :: proc "contextless" (
	core:     ^Sigma_Core_State,
	slot:     u8,
	label:    u8,
	mode:     Bank_Mode,
	counters: ^Sigma_Counters = nil,
) -> bool {
	v := label & 1
	if mode == .Mirror {
		if sigma_iabs_i8(core.votes[slot]) >= 3 {
			pred := u8(1) if core.votes[slot] > 0 else u8(0)
			wrong := (pred ~ core.sign) ~ v
			if wrong != 0 {
				core.mirror_cnt = core.mirror_cnt + 1
			} else {
				core.mirror_cnt = 0 if core.mirror_cnt <= 2 else (core.mirror_cnt - 2)
			}
			if core.mirror_cnt >= 4 {
				core.sign ~= 1
				core.mirror_cnt = 0
			} else if wrong != 0 {
				return false // Suppressed contradictory write (exact experiment.py parity!)
			}
		}
		v ~= core.sign
	}
	core.votes[slot] = sigma_sat_i8_7(int(core.votes[slot]) + 2 * int(v) - 1)
	if counters != nil {
		counters.teach_updates += 1
	}
	return true
}

// Replace a slot with a brand-new representation identity (increments slot_gen so delayed
// feedback targeting the old occupant MUST be rejected!).
sigma_bank_replace_slot :: proc "contextless" (
	core:     ^Sigma_Core_State,
	slot:     u8,
	z:        u32,
	counters: ^Sigma_Counters = nil,
) {
	k := int(slot)
	core.keys[k] = z
	core.votes[k] = 0
	for i in 0 ..< SIGMA_WIRES {
		core.traces[k][i] = 0
	}
	if core.next_gen == 0 {
		core.next_gen = 1
	}
	core.slot_gen[k] = core.next_gen
	core.next_gen += 1
	if counters != nil {
		counters.replacements += 1
	}
}
