package liquitsugi

import "core:math/bits"
import qk1 "../../quantsugi-a001/src"
import qk2 "../../quantsugi-a002/src"
import lst "../../liquid_transducer-a003/src"

// Living Canvas Engine (LIQUITSUGI-A001 / L-KINTSUGI):
//   - Transient scratches & physical RAM corruptions -> CRYSTAL stays frozen, heals via live qk2!
//   - Persistent localized edits (e.g., 4x4 handle) -> Shelters intact ancestor FIRST, melts ONLY
//     contradicted cells, refreezes into GOLD_SEAM, updates MDS notes in O(1), and heals future
//     damage to the NEW edited shape!
//   - Whole-canvas morphs (A -> B -> C -> A -> A') -> Dual CUSUM + broad-doubt melts whole sheet,
//     shelters outgoing shape, runs Vernalis shelter probe, wakes remembered shape in 32 ticks,
//     and QUARANTINES locally contradicted cells so returning A' keeps its new local edit!
//   - Adaptive noise viscosity (mu_q16 updated ONLY when slow==0 && trusted via lst.lst_decay):
//     thickens melt_bar under 10-20% flickering noise so noise doesn't trigger false melts.

Lk_Canvas :: struct {
	// Spatial [7, 3, 5] Cauchy GF(16) MDS self-healing tissue (8 KiB)
	sheet:          qk1.Qk_Fano_Sheet,
	work_rgb:       qk1.Qk_Fano_Picture, // current active RGB (crystal or liquid working state)
	known:          [WORDS]u64,

	// Per-cell phase, log-likelihood suspicion, and liquid candidate evidence
	cell_phase:     [CELLS]Lk_Cell_Phase,
	susp:           [CELLS]u8,
	cand_rgb:       [CELLS][COLOURS]u8,
	cand_votes:     [CELLS]u8,
	quarantine:     [WORDS]u64,

	// Sheet-level temporal phase, dual fast/slow CUSUM, adaptive noise viscosity
	sheet_phase:    Lk_Sheet_Phase,
	errors_win:     u64, // rolling last 64 observation errors
	window_len:     u8,
	fast:           i32,
	slow:           i32,
	mu_q16:         i32,
	streak_mask:    [WORDS]u64, // distinct cells contradicted in the current unbroken mismatch streak
	streak_cnt:     u16,        // popcount(streak_mask): <=16 for a 4x4 edit, >=32 for a whole-world switch!
	// Exact lst-a003 damped residual carry for viscosity decay (zero float drift)
	visc_state:     i32,
	visc_res:       i32,

	// Shelter Bank + Vernalis Probe + Live PALADIN E_8(16) Latches
	shelter:        [LK_SLOTS]Lk_Shelter_Slot,
	shelter_len:    u8,
	active_shelter: u8,
	probe_ticks:    u16,
	rearm_ticks:    u16,
	probe_bad:      [WORDS]u64, // cells that disagreed with the waking slot during probe!
	latch:          [8]i16,
	latch_held:     u8,

	// Clock, sealed hash-chained journal & telemetry
	tick:           u64,
	journal_root:   u64,
	journal_len:    int,
	journal:        [LK_MAX_JOURNAL]Lk_Journal_Entry,
	last:           Lk_Receipt_64,
	metrics:        Lk_Metrics,
}

lk_canvas_init :: proc "contextless" (c: ^Lk_Canvas) {
	c^ = {}
	c.sheet_phase = .LIQUID
	c.active_shelter = LK_NO_SLOT
	c.probe_ticks = LK_PROBE_TICKS
	c.mu_q16 = LK_MU_START << 8
	c.visc_res = 1
}

// Loads a known initial picture as an intact .CRYSTAL (encoding full [7, 3, 5] MDS sheet).
lk_canvas_load_crystal :: proc "contextless" (c: ^Lk_Canvas, code: ^qk1.Gf16_Code, pic: ^qk1.Qk_Fano_Picture) {
	c.work_rgb = pic^
	qk1.qk_fano_draw(code, pic, &c.sheet)
	lk_mask_all(&c.known)
	c.cell_phase = {}
	c.susp = {}
	c.cand_votes = {}
	c.quarantine = {}
	c.sheet_phase = .CRYSTAL
	c.active_shelter = LK_NO_SLOT
	c.fast, c.slow = 0, 0
	c.streak_mask = {}
	c.streak_cnt = 0
	c.window_len = 0
	c.errors_win = 0
	c.probe_ticks = LK_PROBE_TICKS
	c.rearm_ticks = 0
	lk_record_event(c, .CRYSTALLIZED, .PHASE_CHANGED, 0, 0, 0, true, LK_NO_SLOT)
}

// Adaptive melt threshold from estimated background noise mu_q8 (0..255):
//   - Clean (mu_q8 <= 18, ~7%): melt_bar = 4 (LST_SUSPECT_BASE)
//   - Moderate noise (19..34, ~7-13%): melt_bar = 5
//   - Heavy noise (35..52, ~14-20%): melt_bar = 6
//   - Severe noise (> 52): melt_bar = 7
lk_effective_melt_bar :: #force_inline proc "contextless" (c: ^Lk_Canvas) -> u8 {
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
	return LK_SUSPECT_BASE
}

lk_viscosity_k :: #force_inline proc "contextless" (p: Lk_Sheet_Phase) -> u8 {
	switch p {
	case .LIQUID:  return 1
	case .VISCOUS: return 3
	case .CRYSTAL: return 5
	}
	return 5
}

lk_phase_counts :: proc "contextless" (c: ^Lk_Canvas) -> (crystal, liquid, gold, quar: int) {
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

// Counts distinct cells currently melted OR under suspicion >= evidence.
@(private)
lk_cells_in_doubt :: proc "contextless" (c: ^Lk_Canvas, evidence: u8) -> (cnt: int, mask: [WORDS]u64) {
	for i in 0 ..< CELLS {
		in_d := (c.cell_phase[i] == .LIQUID || c.cell_phase[i] == .QUARANTINED || c.susp[i] >= evidence)
		if in_d {
			cnt += 1
			lk_mask_set(&mask, i)
		}
	}
	return
}

// Exact lst-a003 dual fast/slow CUSUM monitor with live lst.lst_decay noise viscosity update.
@(private)
lk_watch_cusum :: proc "contextless" (c: ^Lk_Canvas, wrong, trusted: bool) -> Lk_Event {
	c.fast = max(0, c.fast + (LK_FAST_ERROR if wrong else -LK_FAST_CALM))
	e := i32(256 if wrong else 0)
	quiet := c.slow == 0
	mu := c.mu_q16 >> 8
	c.slow = max(0, c.slow + e - mu - (mu >> 1) - LK_SLOW_SLACK)
	if quiet && trusted {
		c.mu_q16 = max(LK_MU_FLOOR << 8, c.mu_q16 + (((e << 8) - c.mu_q16) >> 8))
	}
	// Drive live lst.lst_decay viscosity accumulator (exact fractional carry, zero float drift).
	k := u32(lk_viscosity_k(c.sheet_phase))
	c.visc_state, c.visc_res = lst.lst_decay(c.visc_state + (16 if wrong else 0), c.visc_res, k)
	c.visc_state = lst.lst_clamp(c.visc_state, 0, 511)
	if c.fast >= LK_FAST_ALARM {
		return .MELTED_ABRUPT
	}
	return .MELTED_GRADUAL if c.slow >= LK_SLOW_ALARM else .NONE
}

// Before the first local melt on a crystal, shelters the intact ancestor immutably!
@(private)
lk_keep_ancestor :: proc "contextless" (c: ^Lk_Canvas) -> bool {
	if c.active_shelter != LK_NO_SLOT {
		return true
	}
	slot, kept := lk_shelter_add(&c.shelter, &c.shelter_len, &c.latch, &c.latch_held, &c.work_rgb, &c.known, c.tick)
	if !kept {
		c.metrics.shelter_full_hits += 1
		return false
	}
	c.active_shelter = slot
	return true
}

@(private)
lk_arm_probe :: proc "contextless" (c: ^Lk_Canvas) {
	c.probe_ticks = 0
	c.rearm_ticks = 0
	c.probe_bad = {}
	for i in 0 ..< int(c.shelter_len) {
		c.shelter[i].miss = 0
	}
}

@(private)
lk_melt_whole_sheet :: proc "contextless" (c: ^Lk_Canvas, ev: Lk_Event, cell_idx: int) -> (kept: bool) {
	// Capture localized quarantine ONLY when fewer than LK_BROAD cells are in doubt
	// (if >= LK_BROAD, the entire world changed, not a few localized cells).
	doubt_cnt, doubt_mask := lk_cells_in_doubt(c, LK_DOUBT)
	qmask: [WORDS]u64
	if doubt_cnt > 0 && doubt_cnt < LK_BROAD {
		qmask = doubt_mask
	}
	slot, ok := lk_shelter_add(&c.shelter, &c.shelter_len, &c.latch, &c.latch_held, &c.work_rgb, &c.known, c.tick)
	kept = ok
	if !ok {
		c.metrics.shelter_full_hits += 1
	}

	c.sheet_phase = .LIQUID
	for i in 0 ..< CELLS {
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
	c.active_shelter = LK_NO_SLOT
	c.metrics.whole_melts += 1
	lk_arm_probe(c)

	flags := u8(0) if kept else LK_FLAG_SHELTER_FULL
	lk_record_event(c, ev, .PHASE_CHANGED, cell_idx, flags, 0, kept, slot)
	return
}

// Adopts a sheltered canvas on VERNALIS_WAKE while quarantining any locally contradicted cells!
@(private)
lk_adopt_shelter :: proc "contextless" (
	c: ^Lk_Canvas,
	code: ^qk1.Gf16_Code,
	slot_idx: u8,
	extra_quarantine: ^[WORDS]u64,
) {
	s := &c.shelter[slot_idx]
	s.wakes += 1
	s.woke_tick = c.tick

	// Combine pre-melt quarantine and any cells that disagreed with slot_idx during the probe!
	combined_q: [WORDS]u64
	for w in 0 ..< WORDS {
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
	c.probe_ticks = LK_PROBE_TICKS
	c.rearm_ticks = 0

	for i in 0 ..< CELLS {
		c.susp[i] = 0
		if lk_mask_get(&combined_q, i) {
			// Quarantined cell stays plastic (.QUARANTINED) so waking memory never stomps a new local edit!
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

// Scores sheltered canvases over LK_PROBE_TICKS observations; triggers VERNALIS_WAKE on match!
@(private)
lk_probe_shelter :: proc "contextless" (
	c: ^Lk_Canvas,
	code: ^qk1.Gf16_Code,
	cell: int,
	obs_rgb: [COLOURS]u8,
) -> (woke: bool, cost: u32) {
	n := int(c.shelter_len)
	if n == 0 {
		return false, 0
	}
	if c.probe_ticks >= LK_PROBE_TICKS {
		if c.sheet_phase != .LIQUID {
			return false, 0
		}
		c.rearm_ticks += 1
		if c.rearm_ticks < LK_REARM_TICKS {
			return false, 0
		}
		lk_arm_probe(c)
	}
	c.probe_ticks += 1
	best := 0
	for i in 0 ..< n {
		if !lk_mask_get(&c.shelter[i].known, cell) || c.shelter[i].rgb[cell] != obs_rgb {
			c.shelter[i].miss += 1
		}
		if c.shelter[i].miss < c.shelter[best].miss {
			best = i
		}
	}
	// Remember candidate RGB at this cell in case it disagreed with the waking slot (quarantine seed!)
	if c.shelter[best].rgb[cell] != obs_rgb {
		lk_mask_set(&c.probe_bad, cell)
		c.cand_rgb[cell] = obs_rgb
	}
	cost = u32(n)
	if c.probe_ticks < LK_PROBE_TICKS || c.shelter[best].miss > LK_PROBE_MISSES {
		return false, cost
	}
	// Re-verify probe_bad strictly against the winning slot `best` (and preserve cand_rgb for mismatches).
	// Note: probe_bad already captured cells where best disagreed on recent ticks; keep it exact.
	lk_adopt_shelter(c, code, u8(best), &c.probe_bad)
	lk_record_event(c, .VERNALIS_WAKE, .PHASE_CHANGED, cell, 0, cost, false, u8(best))
	return true, cost
}

// Seals a 64 B receipt into the hash-chained journal (plus snapshot when crystallizing/sheltering).
@(private)
lk_record_event :: proc "contextless" (
	c: ^Lk_Canvas,
	ev: Lk_Event,
	st: Lk_Status,
	cell_idx: int,
	flags: u8,
	probe_cost: u32,
	attach_snapshot: bool,
	snap_slot: u8,
) {
	_, liq, gold, quar := lk_phase_counts(c)
	r := Lk_Receipt_64{
		tick            = c.tick,
		canvas_digest   = lk_picture_digest(&c.work_rgb),
		cusum_fast      = c.fast,
		cusum_slow      = c.slow,
		mu_q8           = c.mu_q16 >> 8,
		cell_idx        = u16(cell_idx & (CELLS - 1)),
		gold_seam_count = u16(gold),
		liquid_count    = u16(liq),
		quarantine_cnt  = u16(quar),
		shelter_len     = c.shelter_len,
		active_shelter  = c.active_shelter,
		sheet_phase     = c.sheet_phase,
		event           = ev,
		status          = st,
		flags           = flags,
		melt_bar        = lk_effective_melt_bar(c),
		viscosity_k     = lk_viscosity_k(c.sheet_phase),
		probe_cost      = probe_cost,
	}
	lk_receipt_seal(&r, c.journal_root)
	c.last = r
	if ev != .NONE {
		c.journal_root = r.origin_root
		if c.journal_len < LK_MAX_JOURNAL {
			entry := Lk_Journal_Entry{
				receipt       = r,
				has_snapshot  = attach_snapshot,
				snapshot_slot = snap_slot,
			}
			if attach_snapshot {
				entry.snapshot_rgb = c.work_rgb
				entry.snapshot_known = c.known
			}
			c.journal[c.journal_len] = entry
			c.journal_len += 1
		}
	}
}

// Main temporal tick: observe `obs_rgb` at `cell` on the 32x32 living canvas.
// Decides automatically between:
//   - Transient glitch (ignored, CRYSTAL intact)
//   - Persistent localized edit (selective cell melt -> ancestor sheltered -> GOLD_SEAM welded in O(1))
//   - Global world change (whole-sheet melt -> VERNALIS_WAKE or fresh crystallization + quarantine)
lk_observe_cell :: proc "contextless" (
	c: ^Lk_Canvas,
	code: ^qk1.Gf16_Code,
	cell: int,
	obs_rgb: [COLOURS]u8,
) -> (status: Lk_Status, event: Lk_Event) {
	idx := cell & (CELLS - 1)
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
		flags |= LK_FLAG_MISMATCH
	}
	if !lk_mask_get(&c.known, idx) {
		flags |= LK_FLAG_UNWITNESSED
	}
	if lk_effective_melt_bar(c) > LK_SUSPECT_BASE {
		flags |= LK_FLAG_NOISE_THICK
	}

	// =========================================================================
	// Mode 1: Sheet is CRYSTAL (with possible localized LIQUID / QUARANTINED / GOLD_SEAM cells)
	// =========================================================================
	if c.sheet_phase == .CRYSTAL {
		cp := c.cell_phase[idx]
		if cp == .LIQUID || cp == .QUARANTINED {
			// Locally plastic cell: accumulate consistent fresh votes until LK_REFREEZE -> weld GOLD_SEAM!
			if c.cand_rgb[idx] == obs_rgb {
				if c.cand_votes[idx] < 15 {
					c.cand_votes[idx] += 1
				}
			} else {
				c.cand_rgb[idx] = obs_rgb
				c.cand_votes[idx] = 1
			}
			if c.cand_votes[idx] >= LK_REFREEZE {
				c.work_rgb[idx] = obs_rgb
				lk_mask_set(&c.known, idx)
				lk_paint_mds_cell(code, &c.sheet, idx, obs_rgb)
				c.cell_phase[idx] = .GOLD_SEAM
				c.susp[idx] = 0
				c.cand_votes[idx] = 0
				c.metrics.gold_seams_welded += 1
				flags |= LK_FLAG_GOLD_SEAM
				lk_record_event(c, .GOLD_SEAM_WELDED, .PHASE_CHANGED, idx, flags, 1, false, c.active_shelter)
				return .PHASE_CHANGED, .GOLD_SEAM_WELDED
			}
			c.last.status = .PLASTIC_UPDATED
			c.last.event = .NONE
			return .PLASTIC_UPDATED, .NONE
		}

		// Frozen cell (.CRYSTAL or .GOLD_SEAM)
		trusted := (c.susp[idx] == 0)
		if wrong {
			if !lk_mask_get(&c.streak_mask, idx) {
				lk_mask_set(&c.streak_mask, idx)
				c.streak_cnt += 1
			}
			if c.cand_rgb[idx] == obs_rgb {
				if c.susp[idx] < 7 {
					c.susp[idx] += 1
				}
			} else {
				// Different inconsistent scratch colour resets local suspicion to 1 (transient glitch guard!)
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

		cusum_ev := lk_watch_cusum(c, wrong, trusted)
		melt_bar := lk_effective_melt_bar(c)

		if c.susp[idx] >= melt_bar {
			kept := lk_keep_ancestor(c)
			c.cell_phase[idx] = .LIQUID
			c.susp[idx] = 0
			c.cand_votes[idx] = 1
			// Reset CUSUM because local melt explains these contradictions (lst_watch_address rule).
			c.fast, c.slow = 0, 0
			c.streak_mask = {}
			c.streak_cnt = 0
			c.metrics.local_melts += 1

			doubt_cnt, _ := lk_cells_in_doubt(c, melt_bar)
			if doubt_cnt >= LK_BROAD {
				lk_melt_whole_sheet(c, .MELTED_GRADUAL, idx)
				return .PHASE_CHANGED, .MELTED_GRADUAL
			}
			if !kept {
				flags |= LK_FLAG_SHELTER_FULL
			}
			lk_record_event(c, .LOCAL_MELT, .PHASE_CHANGED, idx, flags, 1, false, c.active_shelter)
			return .PHASE_CHANGED, .LOCAL_MELT
		}

		// Whole-sheet melt guard:
		//   - Abrupt world switch: fast CUSUM alarmed AND >= LK_BROAD (32) DISTINCT cells
		//     contradicted in the current unbroken mismatch streak (immune to 4x4 edits & random noise!).
		//   - Gradual world switch: slow CUSUM alarmed AND >= LK_BROAD distinct cells each showed
		//     repeated consistent contradictions (susp >= LK_DOUBT = 2), filtering out 1-tick random noise!
		if cusum_ev != .NONE {
			broad_consistent, _ := lk_cells_in_doubt(c, LK_DOUBT)
			abrupt_ok := (cusum_ev == .MELTED_ABRUPT && int(c.streak_cnt) >= LK_BROAD)
			gradual_ok := (broad_consistent >= LK_BROAD)
			if abrupt_ok || gradual_ok {
				lk_melt_whole_sheet(c, cusum_ev, idx)
				return .PHASE_CHANGED, cusum_ev
			}
			// Too few distinct/consistent cells involved: clamp CUSUM just below alarm (exact lst law!).
			c.fast = min(c.fast, LK_FAST_ALARM - 1)
			c.slow = min(c.slow, LK_SLOW_ALARM - 1)
		}

		c.last.status = .CLEAN_CRYSTAL
		c.last.event = .NONE
		return .CLEAN_CRYSTAL, .NONE
	}

	// =========================================================================
	// Mode 2: Sheet is LIQUID or VISCOUS (Whole-Sheet Adaptation & Vernalis Probe)
	// =========================================================================
	woke, _ := lk_probe_shelter(c, code, idx, obs_rgb)
	if woke {
		return .PHASE_CHANGED, .VERNALIS_WAKE
	}

	// Learn observation into liquid working canvas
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
		lk_mask_set(&c.known, idx)
	}

	// Phase consolidation check (LIQUID -> VISCOUS -> CRYSTAL) once rolling 64-tick window is full.
	if c.window_len >= 64 {
		newer := int(bits.count_ones(c.errors_win & 0xFFFF_FFFF))
		older := int(bits.count_ones(c.errors_win >> 32))
		total := newer + older
		if c.sheet_phase == .LIQUID {
			if total <= LK_THICKEN_ERR {
				c.sheet_phase = .VISCOUS
				lk_record_event(c, .THICKENED, .PHASE_CHANGED, idx, flags, 0, false, LK_NO_SLOT)
				return .PHASE_CHANGED, .THICKENED
			}
		} else if c.sheet_phase == .VISCOUS {
			if total <= LK_FREEZE_ERR && newer <= older + 1 && lk_mask_popcount(&c.known) == CELLS {
				qk1.qk_fano_draw(code, &c.work_rgb, &c.sheet)
				for i in 0 ..< CELLS {
					c.cell_phase[i] = .CRYSTAL
					c.susp[i] = 0
					c.cand_votes[i] = 0
				}
				c.sheet_phase = .CRYSTAL
				c.quarantine = {}
				c.fast, c.slow = 0, 0
				c.mu_q16 = max(i32(total << 2), LK_MU_FLOOR) << 8
				c.metrics.crystallizations += 1
				lk_record_event(c, .CRYSTALLIZED, .PHASE_CHANGED, idx, flags, 0, true, LK_NO_SLOT)
				return .PHASE_CHANGED, .CRYSTALLIZED
			}
			if total >= LK_SOFTEN_ERR {
				c.sheet_phase = .LIQUID
				lk_arm_probe(c)
				lk_record_event(c, .SOFTENED, .PHASE_CHANGED, idx, flags, 0, false, LK_NO_SLOT)
				return .PHASE_CHANGED, .SOFTENED
			}
		}
	}

	c.last.status = .PLASTIC_UPDATED
	c.last.event = .NONE
	return .PLASTIC_UPDATED, .NONE
}

// Invokes live quantsugi-a002 (GF(16) Cauchy MDS + walshveil CHROMATIC + member-level doubt)
// to heal physical RAM corruption on the canvas — restoring BOTH .CRYSTAL and .GOLD_SEAM cells!
lk_heal_physical_damage :: proc "contextless" (
	c: ^Lk_Canvas,
	code: ^qk1.Gf16_Code,
	sched: ^qk2.Fano_Chromatic_Schedule,
) -> (end: qk1.Q_Fano_End, rounds: int) {
	m2: qk2.Qk2_Metrics
	end, rounds = qk2.qk2_fano_heal(code, sched, &c.sheet, qk2.QK2_FANO_DEFAULT, &m2)
	c.metrics.mds_heals += 1
	if end == .WHOLE {
		lk_extract_picture(&c.sheet, &c.work_rgb)
	}
	return
}

// Verifies the sealed hash-chained journal and restores the Shelter Bank from cold start!
// Rejects tampered journals (returns verified_ok = false on the first broken origin_root).
lk_restore_from_journal :: proc "contextless" (
	c: ^Lk_Canvas,
	journal: []Lk_Journal_Entry,
) -> (verified_ok: bool, restored_slots: int, dropped: int) {
	lk_canvas_init(c)
	prev_root := u64(0)
	for &e in journal {
		if !lk_receipt_verify(e.receipt, prev_root) {
			return false, restored_slots, dropped
		}
		prev_root = e.receipt.origin_root
		if e.has_snapshot {
			_, kept := lk_shelter_add(&c.shelter, &c.shelter_len, &c.latch, &c.latch_held, &e.snapshot_rgb, &e.snapshot_known, e.receipt.tick)
			if kept {
				restored_slots = int(c.shelter_len)
			} else {
				dropped += 1
			}
		}
	}
	c.journal_root = prev_root
	lk_arm_probe(c)
	return true, restored_slots, dropped
}
