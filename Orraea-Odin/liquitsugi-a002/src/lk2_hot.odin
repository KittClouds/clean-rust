package liquitsugi_a002

import "core:math/bits"
import qk1 "../../quantsugi-a001/src"
import qk2 "../../quantsugi-a002/src"
import lk1 "../../liquitsugi-a001/src"
import lst "../../liquid_transducer-a003/src"

// LIQUITSUGI-A002 (Tile #101):
//   1. Hot / Cold Separation: Lk2_Hot_Canvas drops the 410 KiB embedded snapshot journal,
//      shrinking hot canvas state from 470,016 B -> ~44 KiB (>10x leaner, L2-resident!)
//      while accepting an optional cold ^Lk2_Cold_Journal sink for durable LKJ2 storage.
//   2. Non-Broad Viscosity Adaptation: Fixes a001's open limit where quiet==(slow==0) froze
//      mu_q8 at 16 under abrupt 15-25% noise jumps. When slow > 0 AND damage is confirmed
//      non-broad (broad_consistent < LK_BROAD && streak_cnt < LK_BROAD), mu_q16 adapts upward
//      cleanly so melt_bar thickens (4 -> 5 -> 6 -> 7), protecting crystals even under
//      consistent stuck-colour flicker!

Lk2_Hot_Canvas :: struct {
	// Spatial [7, 3, 5] Cauchy GF(16) MDS self-healing tissue (8 KiB)
	sheet:          qk1.Qk_Fano_Sheet,
	work_rgb:       qk1.Qk_Fano_Picture,
	known:          [lk1.WORDS]u64,

	// Per-cell phase, log-likelihood suspicion, and liquid candidate evidence
	cell_phase:     [lk1.CELLS]lk1.Lk_Cell_Phase,
	susp:           [lk1.CELLS]u8,
	cand_rgb:       [lk1.CELLS][lk1.COLOURS]u8,
	cand_votes:     [lk1.CELLS]u8,
	quarantine:     [lk1.WORDS]u64,

	// Sheet-level temporal phase, dual CUSUM, non-broad noise viscosity
	sheet_phase:    lk1.Lk_Sheet_Phase,
	errors_win:     u64,
	window_len:     u8,
	fast:           i32,
	slow:           i32,
	mu_q16:         i32,
	streak_mask:    [lk1.WORDS]u64,
	streak_cnt:     u16,
	visc_state:     i32,
	visc_res:       i32,

	// 8-Slot Vernalis Shelter Bank + Live PALADIN E_8(16) Latches (hot metadata + 26 KiB bank)
	shelter:        [lk1.LK_SLOTS]lk1.Lk_Shelter_Slot,
	shelter_len:    u8,
	active_shelter: u8,
	probe_ticks:    u16,
	rearm_ticks:    u16,
	probe_bad:      [lk1.WORDS]u64,
	latch:          [8]i16,
	latch_held:     u8,

	// Clock, chain head (64-bit root only — NO embedded cold journal!), & telemetry
	tick:           u64,
	journal_root:   u64,
	journal_count:  u32,
	last:           lk1.Lk_Receipt_64,
	metrics:        lk1.Lk_Metrics,
}

#assert(size_of(Lk2_Hot_Canvas) < 52000) // strictly < 52 KiB (>9x leaner than a001's 470,016 B!)

lk2_hot_init :: proc "contextless" (c: ^Lk2_Hot_Canvas) {
	c^ = {}
	c.sheet_phase = .LIQUID
	c.active_shelter = lk1.LK_NO_SLOT
	c.probe_ticks = lk1.LK_PROBE_TICKS
	c.mu_q16 = lk1.LK_MU_START << 8
	c.visc_res = 1
}

lk2_effective_melt_bar :: #force_inline proc "contextless" (c: ^Lk2_Hot_Canvas) -> u8 {
	mu := c.mu_q16 >> 8
	if mu > 52 {
		return 7
	}
	if mu > 34 {
		return 6
	}
	if mu > 18 {
		return 5
	}
	return lk1.LK_SUSPECT_BASE
}

@(private)
lk2_viscosity_k :: #force_inline proc "contextless" (p: lk1.Lk_Sheet_Phase) -> u8 {
	switch p {
	case .LIQUID:  return 1
	case .VISCOUS: return 3
	case .CRYSTAL: return 5
	}
	return 5
}

lk2_phase_counts :: proc "contextless" (c: ^Lk2_Hot_Canvas) -> (crystal, liquid, gold, quar: int) {
	for p in c.cell_phase {
		switch p {
		case .CRYSTAL:     crystal += 1
		case .LIQUID:      liquid += 1
		case .GOLD_SEAM:   gold += 1
		case .QUARANTINED: quar += 1
		}
	}
	return
}

@(private)
lk2_cells_in_doubt :: proc "contextless" (c: ^Lk2_Hot_Canvas, evidence: u8) -> (cnt: int, mask: [lk1.WORDS]u64) {
	for i in 0 ..< lk1.CELLS {
		if c.cell_phase[i] == .LIQUID || c.cell_phase[i] == .QUARANTINED || c.susp[i] >= evidence {
			cnt += 1
			lk1.lk_mask_set(&mask, i)
		}
	}
	return
}

// Seals a 64 B receipt and optionally streams it to the separated cold journal sink `journal`.
@(private)
lk2_record_event :: proc "contextless" (
	c: ^Lk2_Hot_Canvas,
	journal: ^Lk2_Cold_Journal,
	ev: lk1.Lk_Event,
	st: lk1.Lk_Status,
	cell_idx: int,
	flags: u8,
	probe_cost: u32,
	attach_snapshot: bool,
	snap_slot: u8,
) {
	_, liq, gold, quar := lk2_phase_counts(c)
	r := lk1.Lk_Receipt_64{
		tick            = c.tick,
		canvas_digest   = lk1.lk_picture_digest(&c.work_rgb),
		cusum_fast      = c.fast,
		cusum_slow      = c.slow,
		mu_q8           = c.mu_q16 >> 8,
		cell_idx        = u16(cell_idx & (lk1.CELLS - 1)),
		gold_seam_count = u16(gold),
		liquid_count    = u16(liq),
		quarantine_cnt  = u16(quar),
		shelter_len     = c.shelter_len,
		active_shelter  = c.active_shelter,
		sheet_phase     = c.sheet_phase,
		event           = ev,
		status          = st,
		flags           = flags,
		melt_bar        = lk2_effective_melt_bar(c),
		viscosity_k     = lk2_viscosity_k(c.sheet_phase),
		probe_cost      = probe_cost,
	}
	lk1.lk_receipt_seal(&r, c.journal_root)
	c.last = r
	if ev != .NONE {
		c.journal_root = r.origin_root
		c.journal_count += 1
		if journal != nil {
			entry := lk1.Lk_Journal_Entry{
				receipt       = r,
				has_snapshot  = attach_snapshot,
				snapshot_slot = snap_slot,
			}
			if attach_snapshot {
				entry.snapshot_rgb = c.work_rgb
				if snap_slot < c.shelter_len {
					entry.snapshot_known = c.shelter[snap_slot].known
				} else {
					entry.snapshot_known = c.known
				}
			}
			lk2_journal_append(journal, entry)
		}
	}
}

lk2_hot_load_crystal :: proc "contextless" (
	c: ^Lk2_Hot_Canvas,
	code: ^qk1.Gf16_Code,
	pic: ^qk1.Qk_Fano_Picture,
	journal: ^Lk2_Cold_Journal = nil,
) {
	c.work_rgb = pic^
	qk1.qk_fano_draw(code, pic, &c.sheet)
	lk1.lk_mask_all(&c.known)
	c.cell_phase = {}
	c.susp = {}
	c.cand_votes = {}
	c.quarantine = {}
	c.sheet_phase = .CRYSTAL
	c.active_shelter = lk1.LK_NO_SLOT
	c.fast, c.slow = 0, 0
	c.streak_mask = {}
	c.streak_cnt = 0
	c.window_len = 0
	c.errors_win = 0
	c.probe_ticks = lk1.LK_PROBE_TICKS
	c.rearm_ticks = 0
	lk2_record_event(c, journal, .CRYSTALLIZED, .PHASE_CHANGED, 0, 0, 0, true, lk1.LK_NO_SLOT)
}

// Upgraded dual CUSUM + Non-Broad Viscosity Adaptation:
//   - Standard quiet update when slow == 0 && trusted (identical to lst-a003).
//   - When slow > 0 AND errors are verified non-broad (neither an unbroken streak nor broad
//     consistent cell doubt), allow mu_q16 to adapt slowly toward the observed error rate
//     (>> 7 when clamped at slow alarm) so melt_bar thickens dynamically (4 -> 5 -> 6 -> 7)
//     under abrupt 15-25% noise jumps!
@(private)
lk2_watch_cusum :: proc "contextless" (c: ^Lk2_Hot_Canvas, wrong, trusted, non_broad: bool) -> lk1.Lk_Event {
	c.fast = max(0, c.fast + (lk1.LK_FAST_ERROR if wrong else -lk1.LK_FAST_CALM))
	e := i32(256 if wrong else 0)
	quiet := c.slow == 0
	mu := c.mu_q16 >> 8
	c.slow = max(0, c.slow + e - mu - (mu >> 1) - lk1.LK_SLOW_SLACK)
	if trusted && (quiet || (non_broad && c.slow >= (lk1.LK_SLOW_ALARM >> 1))) {
		delta := ((e << 8) - c.mu_q16) >> 8
		if !quiet && delta > 0 {
			// Gentle upward adaptation when sustained non-broad background noise exceeds mu
			delta = max(delta, i32(16))
		}
		c.mu_q16 = lst.lst_clamp(c.mu_q16 + delta, lk1.LK_MU_FLOOR << 8, 96 << 8)
	}
	k := u32(lk2_viscosity_k(c.sheet_phase))
	c.visc_state, c.visc_res = lst.lst_decay(c.visc_state + (16 if wrong else 0), c.visc_res, k)
	c.visc_state = lst.lst_clamp(c.visc_state, 0, 511)
	if c.fast >= lk1.LK_FAST_ALARM {
		return .MELTED_ABRUPT
	}
	return .MELTED_GRADUAL if c.slow >= lk1.LK_SLOW_ALARM else .NONE
}

@(private)
lk2_keep_ancestor :: proc "contextless" (c: ^Lk2_Hot_Canvas) -> bool {
	if c.active_shelter != lk1.LK_NO_SLOT {
		return true
	}
	slot, kept := lk1.lk_shelter_add(&c.shelter, &c.shelter_len, &c.latch, &c.latch_held, &c.work_rgb, &c.known, c.tick)
	if !kept {
		c.metrics.shelter_full_hits += 1
		return false
	}
	c.active_shelter = slot
	return true
}

@(private)
lk2_arm_probe :: proc "contextless" (c: ^Lk2_Hot_Canvas) {
	c.probe_ticks = 0
	c.rearm_ticks = 0
	c.probe_bad = {}
	for i in 0 ..< int(c.shelter_len) {
		c.shelter[i].miss = 0
	}
}

@(private)
lk2_melt_whole_sheet :: proc "contextless" (c: ^Lk2_Hot_Canvas, journal: ^Lk2_Cold_Journal, ev: lk1.Lk_Event, cell_idx: int) -> (kept: bool) {
	doubt_cnt, doubt_mask := lk2_cells_in_doubt(c, lk1.LK_DOUBT)
	qmask: [lk1.WORDS]u64
	if doubt_cnt > 0 && doubt_cnt < lk1.LK_BROAD {
		qmask = doubt_mask
	}
	slot, ok := lk1.lk_shelter_add(&c.shelter, &c.shelter_len, &c.latch, &c.latch_held, &c.work_rgb, &c.known, c.tick)
	kept = ok
	if !ok {
		c.metrics.shelter_full_hits += 1
	}

	c.sheet_phase = .LIQUID
	for i in 0 ..< lk1.CELLS {
		c.cell_phase[i] = .LIQUID
		c.susp[i] = 0
		c.cand_votes[i] = 0
	}
	c.known = {}
	c.quarantine = qmask
	c.fast, c.slow = 0, 0
	c.streak_mask = {}
	c.streak_cnt = 0
	c.window_len = 0
	c.errors_win = 0
	c.active_shelter = lk1.LK_NO_SLOT
	c.metrics.whole_melts += 1
	lk2_arm_probe(c)

	flags := u8(0) if kept else lk1.LK_FLAG_SHELTER_FULL
	lk2_record_event(c, journal, ev, .PHASE_CHANGED, cell_idx, flags, 0, kept, slot)
	return
}

@(private)
lk2_adopt_shelter :: proc "contextless" (
	c: ^Lk2_Hot_Canvas,
	code: ^qk1.Gf16_Code,
	slot_idx: u8,
	extra_quarantine: ^[lk1.WORDS]u64,
) {
	s := &c.shelter[slot_idx]
	s.wakes += 1
	s.woke_tick = c.tick

	combined_q: [lk1.WORDS]u64
	for w in 0 ..< lk1.WORDS {
		combined_q[w] = c.quarantine[w] | (extra_quarantine[w] if extra_quarantine != nil else 0)
	}

	c.work_rgb = s.rgb
	c.known = s.known
	qk1.qk_fano_draw(code, &c.work_rgb, &c.sheet)
	c.sheet_phase = .CRYSTAL
	c.active_shelter = slot_idx
	c.fast, c.slow = 0, 0
	c.streak_mask = {}
	c.streak_cnt = 0
	c.window_len = 0
	c.errors_win = 0
	c.probe_ticks = lk1.LK_PROBE_TICKS
	c.rearm_ticks = 0

	for i in 0 ..< lk1.CELLS {
		c.susp[i] = 0
		if lk1.lk_mask_get(&combined_q, i) {
			c.cell_phase[i] = .QUARANTINED
			c.cand_votes[i] = 1
		} else {
			c.cell_phase[i] = .CRYSTAL
			c.cand_votes[i] = 0
		}
	}
	c.quarantine = {}
	c.metrics.vernalis_wakes += 1
}

@(private)
lk2_probe_shelter :: proc "contextless" (
	c: ^Lk2_Hot_Canvas,
	code: ^qk1.Gf16_Code,
	journal: ^Lk2_Cold_Journal,
	cell: int,
	obs_rgb: [lk1.COLOURS]u8,
) -> (woke: bool, cost: u32) {
	n := int(c.shelter_len)
	if n == 0 {
		return false, 0
	}
	if c.probe_ticks >= lk1.LK_PROBE_TICKS {
		if c.sheet_phase != .LIQUID {
			return false, 0
		}
		c.rearm_ticks += 1
		if c.rearm_ticks < lk1.LK_REARM_TICKS {
			return false, 0
		}
		lk2_arm_probe(c)
	}
	c.probe_ticks += 1
	best := 0
	for i in 0 ..< n {
		if !lk1.lk_mask_get(&c.shelter[i].known, cell) || c.shelter[i].rgb[cell] != obs_rgb {
			c.shelter[i].miss += 1
		}
		if c.shelter[i].miss < c.shelter[best].miss {
			best = i
		}
	}
	if c.shelter[best].rgb[cell] != obs_rgb {
		lk1.lk_mask_set(&c.probe_bad, cell)
		c.cand_rgb[cell] = obs_rgb
	}
	cost = u32(n)
	if c.probe_ticks < lk1.LK_PROBE_TICKS || c.shelter[best].miss > lk1.LK_PROBE_MISSES {
		return false, cost
	}
	lk2_adopt_shelter(c, code, u8(best), &c.probe_bad)
	lk2_record_event(c, journal, .VERNALIS_WAKE, .PHASE_CHANGED, cell, 0, cost, false, u8(best))
	return true, cost
}

lk2_observe_cell :: proc "contextless" (
	c: ^Lk2_Hot_Canvas,
	code: ^qk1.Gf16_Code,
	cell: int,
	obs_rgb: [lk1.COLOURS]u8,
	journal: ^Lk2_Cold_Journal = nil,
) -> (status: lk1.Lk_Status, event: lk1.Lk_Event) {
	idx := cell & (lk1.CELLS - 1)
	c.tick += 1
	c.metrics.ticks += 1

	cur_rgb := c.work_rgb[idx]
	wrong := (cur_rgb != obs_rgb)
	c.errors_win = (c.errors_win << 1) | u64(1 if wrong else 0)
	if c.window_len < 64 {
		c.window_len += 1
	}

	flags := u8(0)
	if wrong {
		flags |= lk1.LK_FLAG_MISMATCH
	}
	if !lk1.lk_mask_get(&c.known, idx) {
		flags |= lk1.LK_FLAG_UNWITNESSED
	}
	if lk2_effective_melt_bar(c) > lk1.LK_SUSPECT_BASE {
		flags |= lk1.LK_FLAG_NOISE_THICK
	}

	if c.sheet_phase == .CRYSTAL {
		cp := c.cell_phase[idx]
		if cp == .LIQUID || cp == .QUARANTINED {
			if c.cand_rgb[idx] == obs_rgb {
				if c.cand_votes[idx] < 15 {
					c.cand_votes[idx] += 1
				}
			} else {
				c.cand_rgb[idx] = obs_rgb
				c.cand_votes[idx] = 1
			}
			if c.cand_votes[idx] >= lk1.LK_REFREEZE {
				c.work_rgb[idx] = obs_rgb
				lk1.lk_mask_set(&c.known, idx)
				lk1.lk_paint_mds_cell(code, &c.sheet, idx, obs_rgb)
				c.cell_phase[idx] = .GOLD_SEAM
				c.susp[idx] = 0
				c.cand_votes[idx] = 0
				c.metrics.gold_seams_welded += 1
				flags |= lk1.LK_FLAG_GOLD_SEAM
				lk2_record_event(c, journal, .GOLD_SEAM_WELDED, .PHASE_CHANGED, idx, flags, 1, false, c.active_shelter)
				return .PHASE_CHANGED, .GOLD_SEAM_WELDED
			}
			c.last.status = .PLASTIC_UPDATED
			c.last.event = .NONE
			return .PLASTIC_UPDATED, .NONE
		}

		trusted := (c.susp[idx] == 0)
		if wrong {
			if !lk1.lk_mask_get(&c.streak_mask, idx) {
				lk1.lk_mask_set(&c.streak_mask, idx)
				c.streak_cnt += 1
			}
			if c.cand_rgb[idx] == obs_rgb {
				if c.susp[idx] < 7 {
					c.susp[idx] += 1
				}
			} else {
				c.cand_rgb[idx] = obs_rgb
				c.susp[idx] = 1
			}
		} else {
			if c.streak_cnt > 0 {
				c.streak_mask = {}
				c.streak_cnt = 0
			}
			if c.susp[idx] > 0 {
				c.susp[idx] -= 1
			}
		}

		broad_consistent, _ := lk2_cells_in_doubt(c, lk1.LK_DOUBT)
		non_broad := (int(c.streak_cnt) < lk1.LK_BROAD && broad_consistent < lk1.LK_BROAD)
		cusum_ev := lk2_watch_cusum(c, wrong, trusted, non_broad)
		melt_bar := lk2_effective_melt_bar(c)

		if c.susp[idx] >= melt_bar {
			kept := lk2_keep_ancestor(c)
			c.cell_phase[idx] = .LIQUID
			c.susp[idx] = 0
			c.cand_votes[idx] = 1
			c.fast, c.slow = 0, 0
			c.streak_mask = {}
			c.streak_cnt = 0
			c.metrics.local_melts += 1

			doubt_cnt, _ := lk2_cells_in_doubt(c, melt_bar)
			if doubt_cnt >= lk1.LK_BROAD {
				lk2_melt_whole_sheet(c, journal, .MELTED_GRADUAL, idx)
				return .PHASE_CHANGED, .MELTED_GRADUAL
			}
			if !kept {
				flags |= lk1.LK_FLAG_SHELTER_FULL
			}
			lk2_record_event(c, journal, .LOCAL_MELT, .PHASE_CHANGED, idx, flags, 1, false, c.active_shelter)
			return .PHASE_CHANGED, .LOCAL_MELT
		}

		if cusum_ev != .NONE {
			abrupt_ok := (cusum_ev == .MELTED_ABRUPT && int(c.streak_cnt) >= lk1.LK_BROAD)
			gradual_ok := (broad_consistent >= lk1.LK_BROAD)
			if abrupt_ok || gradual_ok {
				lk2_melt_whole_sheet(c, journal, cusum_ev, idx)
				return .PHASE_CHANGED, cusum_ev
			}
			c.fast = min(c.fast, lk1.LK_FAST_ALARM - 1)
			c.slow = min(c.slow, lk1.LK_SLOW_ALARM - 1)
		}

		c.last.status = .CLEAN_CRYSTAL
		c.last.event = .NONE
		return .CLEAN_CRYSTAL, .NONE
	}

	woke, _ := lk2_probe_shelter(c, code, journal, idx, obs_rgb)
	if woke {
		return .PHASE_CHANGED, .VERNALIS_WAKE
	}

	if c.cand_rgb[idx] == obs_rgb {
		if c.cand_votes[idx] < 15 {
			c.cand_votes[idx] += 1
		}
	} else {
		c.cand_rgb[idx] = obs_rgb
		c.cand_votes[idx] = 1
	}
	need := u8(2 if c.sheet_phase == .LIQUID else 3)
	if c.cand_votes[idx] >= need {
		c.work_rgb[idx] = obs_rgb
		lk1.lk_mask_set(&c.known, idx)
	}

	if c.window_len >= 64 {
		newer := int(bits.count_ones(c.errors_win & 0xFFFF_FFFF))
		older := int(bits.count_ones(c.errors_win >> 32))
		total := newer + older
		if c.sheet_phase == .LIQUID {
			if total <= lk1.LK_THICKEN_ERR {
				c.sheet_phase = .VISCOUS
				lk2_record_event(c, journal, .THICKENED, .PHASE_CHANGED, idx, flags, 0, false, lk1.LK_NO_SLOT)
				return .PHASE_CHANGED, .THICKENED
			}
		} else if c.sheet_phase == .VISCOUS {
			if total <= lk1.LK_FREEZE_ERR && newer <= older + 1 && lk1.lk_mask_popcount(&c.known) == lk1.CELLS {
				qk1.qk_fano_draw(code, &c.work_rgb, &c.sheet)
				for i in 0 ..< lk1.CELLS {
					c.cell_phase[i] = .CRYSTAL
					c.susp[i] = 0
					c.cand_votes[i] = 0
				}
				c.sheet_phase = .CRYSTAL
				c.quarantine = {}
				c.fast, c.slow = 0, 0
				c.streak_mask = {}
				c.streak_cnt = 0
				c.mu_q16 = max(i32(total << 2), lk1.LK_MU_FLOOR) << 8
				c.metrics.crystallizations += 1
				lk2_record_event(c, journal, .CRYSTALLIZED, .PHASE_CHANGED, idx, flags, 0, true, lk1.LK_NO_SLOT)
				return .PHASE_CHANGED, .CRYSTALLIZED
			}
			if total >= lk1.LK_SOFTEN_ERR {
				c.sheet_phase = .LIQUID
				lk2_arm_probe(c)
				lk2_record_event(c, journal, .SOFTENED, .PHASE_CHANGED, idx, flags, 0, false, lk1.LK_NO_SLOT)
				return .PHASE_CHANGED, .SOFTENED
			}
		}
	}

	c.last.status = .PLASTIC_UPDATED
	c.last.event = .NONE
	return .PLASTIC_UPDATED, .NONE
}

lk2_heal_physical_damage :: proc "contextless" (
	c: ^Lk2_Hot_Canvas,
	code: ^qk1.Gf16_Code,
	sched: ^qk2.Fano_Chromatic_Schedule,
) -> (end: qk1.Q_Fano_End, rounds: int) {
	m2: qk2.Qk2_Metrics
	end, rounds = qk2.qk2_fano_heal(code, sched, &c.sheet, qk2.QK2_FANO_DEFAULT, &m2)
	c.metrics.mds_heals += 1
	if end == .WHOLE {
		lk1.lk_extract_picture(&c.sheet, &c.work_rgb)
	}
	return
}

// Restores hot Shelter Bank strictly from a separated cold journal (and verifies chain integrity).
lk2_hot_restore_from_cold :: proc "contextless" (
	c: ^Lk2_Hot_Canvas,
	j: ^Lk2_Cold_Journal,
) -> (verified_ok: bool, restored_slots: int, dropped: int) {
	lk2_hot_init(c)
	prev_root := u64(0)
	for i in 0 ..< j.len {
		e := &j.entries[i]
		if !lk1.lk_receipt_verify(e.receipt, prev_root) {
			return false, restored_slots, dropped
		}
		prev_root = e.receipt.origin_root
		if e.has_snapshot {
			if lk1.lk_picture_digest(&e.snapshot_rgb) != e.receipt.canvas_digest {
				return false, restored_slots, dropped
			}
			_, kept := lk1.lk_shelter_add(&c.shelter, &c.shelter_len, &c.latch, &c.latch_held, &e.snapshot_rgb, &e.snapshot_known, e.receipt.tick)
			if kept {
				restored_slots = int(c.shelter_len)
			} else {
				dropped += 1
			}
		}
	}
	c.journal_root = prev_root
	c.journal_count = u32(j.len)
	lk2_arm_probe(c)
	return true, restored_slots, dropped
}
