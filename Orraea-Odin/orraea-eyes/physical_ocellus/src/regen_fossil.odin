package physical_ocellus

// ============================================================================
// Blade 6 · [Regenerative Break-Even Forge]
// 1. Exact i128 Lifetime Break-Even Gate (preserves negative update savings!).
// 2. 3-Stratum <= 64 KiB Fossil Bed (36,992 B exact):
//      - Contractual Pinned Anchors (ref-counted, explicit overflow refusal)
//      - Stratified Vitter Reservoir (unbiased Algorithm R)
//      - Developmental Obstruction Buffer (high-score surprise fossils)
// 3. Rent-Gated Q8 EWMA + Dormant Layout Archive (zero thrashing on flicker,
//    O(1) reactivation on returning regime A -> B -> A).
// ============================================================================

break_even_eval :: proc "contextless" (
	n_read, d_read:   i128,
	n_update, d_upd:  i128,
	d_build, d_reloc, d_maint: i128,
) -> Break_Even_Decision {
	// Strictly charge negative d_upd (never clamp to 0!).
	saving := n_read * d_read + n_update * d_upd
	cost := d_build + d_reloc + d_maint
	return Break_Even_Decision{
		admit        = saving > cost,
		total_saving = saving,
		total_cost   = cost,
		net_margin   = saving - cost,
	}
}

// ============================================================================
// 3-Stratum Fixed-Byte Fossil Bed (36,992 B <= 65,536 B)
// ============================================================================

fossil_rng_u64 :: proc "contextless" (bed: ^Fossil_Bed) -> u64 {
	x := bed.rng_state
	if x == 0 { x = 0x9E37_79B9_7F4A_7C15 }
	x ~= x >> 12
	x ~= x << 25
	x ~= x >> 27
	bed.rng_state = x
	return x * 0x2545_F491_4F6C_DD1D
}

fossil_bed_init :: proc "contextless" (bed: ^Fossil_Bed, seed: u64) {
	bed^ = Fossil_Bed{
		rng_state = seed if seed != 0 else 0x1234_5678_9ABC_DEF0,
	}
}

// Stratum 0: Contractual Pinned Anchor (ref-counted; explicit capacity refusal, NEVER overwrites!).
fossil_pin_add :: proc "contextless" (bed: ^Fossil_Bed, fossil_id, layout_hash, epoch: u64, score: i64) -> bool {
	// Increment ref_count if already pinned.
	for i := 0; i < FOSSIL_PIN_CAP; i += 1 {
		if bed.pinned[i].valid && bed.pinned[i].fossil_id == fossil_id {
			bed.pinned[i].ref_count += 1
			return true
		}
	}
	for i := 0; i < FOSSIL_PIN_CAP; i += 1 {
		if !bed.pinned[i].valid {
			bed.pinned[i] = Fossil_Entry{
				fossil_id   = fossil_id,
				layout_hash = layout_hash,
				score       = score,
				epoch       = epoch,
				ref_count   = 1,
				stratum     = 0,
				valid       = true,
			}
			bed.pinned_used += 1
			return true
		}
	}
	bed.pinned_refused_cnt += 1
	return false
}

// Stratum 1: Unbiased Vitter Algorithm R Reservoir.
fossil_reservoir_offer :: proc "contextless" (bed: ^Fossil_Bed, fossil_id, layout_hash, epoch: u64, score: i64) {
	bed.vitter_seen += 1
	n := bed.vitter_seen
	if bed.reservoir_used < FOSSIL_RES_CAP {
		idx := bed.reservoir_used
		bed.reservoir[idx] = Fossil_Entry{
			fossil_id   = fossil_id,
			layout_hash = layout_hash,
			score       = score,
			epoch       = epoch,
			ref_count   = 1,
			stratum     = 1,
			valid       = true,
		}
		bed.reservoir_used += 1
		return
	}
	j := fossil_rng_u64(bed) % n
	if j < FOSSIL_RES_CAP {
		bed.reservoir[j] = Fossil_Entry{
			fossil_id   = fossil_id,
			layout_hash = layout_hash,
			score       = score,
			epoch       = epoch,
			ref_count   = 1,
			stratum     = 1,
			valid       = true,
		}
	}
}

// Stratum 2: Developmental Obstruction Buffer (retains highest surprise scores).
fossil_obstruction_offer :: proc "contextless" (bed: ^Fossil_Bed, fossil_id, layout_hash, epoch: u64, score: i64) -> bool {
	if bed.obstruction_used < FOSSIL_OBS_CAP {
		idx := bed.obstruction_used
		bed.obstruction[idx] = Fossil_Entry{
			fossil_id   = fossil_id,
			layout_hash = layout_hash,
			score       = score,
			epoch       = epoch,
			ref_count   = 1,
			stratum     = 2,
			valid       = true,
		}
		bed.obstruction_used += 1
		return true
	}
	min_i := 0
	min_s := bed.obstruction[0].score
	for i := 1; i < FOSSIL_OBS_CAP; i += 1 {
		if bed.obstruction[i].score < min_s {
			min_s = bed.obstruction[i].score
			min_i = i
		}
	}
	if score > min_s {
		bed.obstruction[min_i] = Fossil_Entry{
			fossil_id   = fossil_id,
			layout_hash = layout_hash,
			score       = score,
			epoch       = epoch,
			ref_count   = 1,
			stratum     = 2,
			valid       = true,
		}
		return true
	}
	return false
}

// ============================================================================
// Rent-Gated Q8 EWMA + Dormant Layout Archive
// ============================================================================

rent_tracker_init :: proc "contextless" (rt: ^Rent_EWMA_Tracker, alpha_q8, promote_t, evict_t: i64, min_dwell: u32) {
	rt^ = Rent_EWMA_Tracker{
		alpha_q8       = clamp(alpha_q8, 1, 256),
		promote_thresh = promote_t,
		evict_thresh   = evict_t,
		min_dwell      = min_dwell,
		state          = .Cold_Inactive,
	}
}

rent_save_dormant :: proc "contextless" (rt: ^Rent_EWMA_Tracker, regime_id, layout_hash: u64) {
	for i := 0; i < 4; i += 1 {
		if rt.dormant[i].valid && rt.dormant[i].regime_id == regime_id {
			rt.dormant[i].layout_hash = layout_hash
			return
		}
	}
	for i := 0; i < 4; i += 1 {
		if !rt.dormant[i].valid {
			rt.dormant[i] = Dormant_Slot{regime_id = regime_id, layout_hash = layout_hash, valid = true}
			return
		}
	}
	rt.dormant[0] = Dormant_Slot{regime_id = regime_id, layout_hash = layout_hash, valid = true}
}

rent_lookup_dormant :: proc "contextless" (rt: ^Rent_EWMA_Tracker, regime_id: u64) -> (u64, bool) {
	for i := 0; i < 4; i += 1 {
		if rt.dormant[i].valid && rt.dormant[i].regime_id == regime_id {
			return rt.dormant[i].layout_hash, true
		}
	}
	return 0, false
}

// Advances one regime tick; returns true iff layout switch/rebuild occurred.
rent_tracker_step :: proc "contextless" (rt: ^Rent_EWMA_Tracker, regime_id, layout_hash: u64, util_sample_q8: i64) -> (switched: bool, reactivated: bool) {
	// Integer Q8 EWMA: ewma = (alpha * sample + (256 - alpha) * ewma) >> 8
	rt.ewma_q8 = (rt.alpha_q8 * util_sample_q8 + (256 - rt.alpha_q8) * rt.ewma_q8) >> 8
	rt.dwell_ticks += 1

	switch rt.state {
	case .Cold_Inactive, .Dormant_Saved:
		if rt.ewma_q8 >= rt.promote_thresh && rt.dwell_ticks >= rt.min_dwell {
			_, hit := rent_lookup_dormant(rt, regime_id)
			rt.active_regime = regime_id
			rt.active_layout = layout_hash
			rt.state = .Warm_Active
			rt.dwell_ticks = 0
			if hit {
				rt.react_count += 1
				return true, true
			}
			rt.switch_count += 1
			return true, false
		}
		if rt.active_regime != regime_id {
			rt.thrash_blocked += 1
		}
		return false, false
	case .Warm_Active:
		if regime_id == rt.active_regime {
			return false, false
		}
		// Only transition away once dwell + hysteresis threshold permit (blocks flicker thrashing!).
		if rt.dwell_ticks < rt.min_dwell || rt.ewma_q8 > rt.evict_thresh {
			rt.thrash_blocked += 1
			return false, false
		}
		rent_save_dormant(rt, rt.active_regime, rt.active_layout)
		_, hit := rent_lookup_dormant(rt, regime_id)
		rt.active_regime = regime_id
		rt.active_layout = layout_hash
		rt.dwell_ticks = 0
		if hit {
			rt.react_count += 1
			return true, true
		}
		rt.switch_count += 1
		return true, false
	}
	return false, false
}
