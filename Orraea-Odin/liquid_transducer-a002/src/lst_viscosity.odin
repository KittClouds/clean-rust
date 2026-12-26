package liquid_transducer

import "core:math/bits"
import chr "../../chronocyte/src"

LST_FAST_ERROR     :: 4  // three errors in a row reach 12, so a two-tick glitch next to one stray error is safe
LST_FAST_CALM      :: 2
LST_FAST_ALARM     :: 14
LST_SLOW_SLACK     :: 2  // on top of half the normal error rate
LST_SLOW_ALARM     :: 1600
LST_MU_START       :: 16 // error rates are out of 256
LST_MU_FLOOR       :: 12
LST_PROBE_TICKS    :: 24
LST_PROBE_MISSES   :: 3  // most mismatches in 24 ticks that still count as the same rule
LST_REARM_TICKS    :: 64
LST_ENVELOPE_LEAD  :: 12 // fewer errors out of 64 than the rule before the envelope may answer
LST_THICKEN_ERRORS :: 10 // out of the last 64
LST_FREEZE_ERRORS  :: 6
LST_SOFTEN_ERRORS  :: 24
LST_FIRM           :: 3
LST_FREEZE_WAIT    :: 128

lst_cell_init :: proc "contextless" (c: ^Lst_Cell_640) {
	c^ = {}
	c.active_shelter = LST_NO_SLOT
	c.probe_ticks = LST_PROBE_TICKS
	c.mu_q16 = LST_MU_START << 8
	for i in 0..<8 { c.res_re[i], c.res_im[i] = 1, 1 }
}

// Starts from a rule that is already known, as a crystal. Addresses outside known are answered 0 and flagged.
lst_load_crystal :: proc "contextless" (c: ^Lst_Cell_640, lut, known: u64) {
	lst_adopt(c, lut & known, known)
	c.active_shelter = LST_NO_SLOT
}

// Keeps a rule for later. Returns false when all eight slots hold other rules: nothing is ever overwritten.
lst_shelter_add :: proc "contextless" (c: ^Lst_Cell_640, lut, known, tick: u64) -> bool {
	if known == 0 { return true }
	for &s in c.shelter[:c.shelter_len] {
		if (s.lut ~ lut) & s.known & known != 0 { continue }
		if known & ~s.known == 0 { return true } // already covered
		if s.known & ~known == 0 {
			s.lut, s.known = lut & known, known
			return true
		}
	}
	if c.shelter_len == LST_SLOTS { return false }
	c.shelter[c.shelter_len] = {lut = lut & known, known = known, born_tick = tick}
	c.shelter_len += 1
	return true
}

// One tick: answer, compare with the label if there is one, then learn, freeze, melt or wake.
lst_tick :: proc "contextless" (c: ^Lst_Cell_640, addr: u8, label: Lst_Label) -> (out: u8, status: Lst_Status) {
	c.clock.external_t += 1
	if addr > 63 {
		c.clock.rejected_t += 1
		c.last = lst_snapshot(c, .INPUT_HELD, .NONE, 0, 0, 0)
		return 0, .INPUT_HELD
	}
	c.clock.eligible_t += 1
	bit := u64(1) << addr
	ruled := u8((c.lut >> addr) & 1)
	out = ruled
	flags := LST_FLAG_UNWITNESSED if c.known & bit == 0 else 0
	lst_liquid_step(c, 1 if addr & 1 == 1 else -1)
	sum: i32 = 0
	if c.phase != .CRYSTAL {
		sum = lst_read_envelope(c)
		if c.window_len == 64 && bits.count_ones(c.env_errors) + LST_ENVELOPE_LEAD <= bits.count_ones(c.errors) {
			out = u8(sum >= 0)
			flags |= LST_FLAG_ENVELOPE
		}
	}
	if label == .NONE {
		status = .CLEAN_CRYSTAL if c.phase == .CRYSTAL else .PREDICTED_ONLY
		c.last = lst_snapshot(c, status, .NONE, out, flags, 0)
		return out, status
	}

	c.clock.committed_t += 1
	want := u8(label == .ONE)
	wrong := ruled != want // the rule is always judged on its own answer
	if out != want { flags |= LST_FLAG_MISMATCH }
	c.errors = (c.errors << 1) | u64(wrong)
	c.window_len = min(c.window_len + 1, 64)

	event := Lst_Event.NONE
	cost: u32 = 0
	if c.phase == .CRYSTAL {
		event = lst_watch(c, wrong)
		if event != .NONE && !lst_melt(c) { flags |= LST_FLAG_SHELTER_FULL }
	} else {
		c.env_errors = (c.env_errors << 1) | u64(u8(sum >= 0) != want)
		lst_train_envelope(c, sum, want)
		event, cost = lst_probe(c, addr, want)
		if event == .NONE {
			lst_learn(c, addr, ruled, want)
			cost += 1
			event = lst_settle(c)
		}
	}
	status = .PHASE_CHANGED if event != .NONE else (.CLEAN_CRYSTAL if c.phase == .CRYSTAL else .PLASTIC_UPDATED)
	c.last = lst_snapshot(c, status, event, out, flags, cost)
	if event != .NONE { lst_journal(c) }
	return out, status
}

// Error monitor for a frozen rule. The fast sum catches many errors close together. The slow one catches a rate that
// has roughly doubled, measured against the rate that is normal for this rule. That normal rate is updated, by right
// and wrong answers alike, only on ticks that start with an empty slow sum: a fault that is building up is not
// learned as normal.
@(private)
lst_watch :: #force_inline proc "contextless" (c: ^Lst_Cell_640, wrong: bool) -> Lst_Event {
	c.fast = max(0, c.fast + (LST_FAST_ERROR if wrong else -LST_FAST_CALM))
	e := i32(256 if wrong else 0)
	quiet, mu := c.slow == 0, c.mu_q16 >> 8
	c.slow = max(0, c.slow + e - mu - (mu >> 1) - LST_SLOW_SLACK)
	if quiet { c.mu_q16 = max(LST_MU_FLOOR << 8, c.mu_q16 + (((e << 8) - c.mu_q16) >> 8)) }
	if c.fast >= LST_FAST_ALARM { return .MELTED_ABRUPT }
	return .MELTED_GRADUAL if c.slow >= LST_SLOW_ALARM else .NONE
}

@(private)
lst_melt :: proc "contextless" (c: ^Lst_Cell_640) -> (kept: bool) {
	kept = lst_shelter_add(c, c.lut, c.known, c.clock.external_t)
	lst_forget(c)
	return kept
}

// Back to LIQUID. The old answers stay in force until they are contradicted, but count as guesses.
@(private)
lst_forget :: proc "contextless" (c: ^Lst_Cell_640) {
	lst_set_phase(c, .LIQUID)
	c.conf = {}
	c.known = 0
	c.fast, c.slow = 0, 0
	c.window_len = 0
	c.freeze_wait = 0
	c.active_shelter = LST_NO_SLOT
	lst_arm_probe(c)
}

@(private)
lst_arm_probe :: proc "contextless" (c: ^Lst_Cell_640) {
	c.probe_ticks, c.rearm_ticks = 0, 0
	for &s in c.shelter { s.miss = 0 }
}

@(private)
lst_adopt :: proc "contextless" (c: ^Lst_Cell_640, lut, known: u64) {
	c.lut, c.known = lut, known
	for i in u8(0)..<64 {
		v := i32(0)
		if (known >> i) & 1 == 1 { v = 7 if (lut >> i) & 1 == 1 else -7 }
		lst_conf_set(&c.conf, i, v)
	}
	lst_set_phase(c, .CRYSTAL)
	c.fast, c.slow = 0, 0
	c.mu_q16 = max(c.mu_q16, LST_MU_FLOOR << 8) // noise belongs to the labels, so the estimate carries over
	c.window_len = 0
	c.probe_ticks = LST_PROBE_TICKS
}

// Scores every sheltered rule for 24 ticks after a melt, and again after every 64 ticks that pass in LIQUID, in case
// an old rule returned after the first look. An address the rule never saw counts against it.
@(private)
lst_probe :: proc "contextless" (c: ^Lst_Cell_640, addr, want: u8) -> (Lst_Event, u32) {
	if c.shelter_len == 0 { return .NONE, 0 }
	if c.probe_ticks >= LST_PROBE_TICKS {
		if c.phase != .LIQUID { return .NONE, 0 }
		c.rearm_ticks += 1
		if c.rearm_ticks < LST_REARM_TICKS { return .NONE, 0 }
		lst_arm_probe(c)
	}
	c.probe_ticks += 1
	best := 0
	for &s, i in c.shelter[:c.shelter_len] {
		if (s.known >> addr) & 1 == 0 || u8((s.lut >> addr) & 1) != want { s.miss += 1 }
		if s.miss < c.shelter[best].miss { best = i }
	}
	cost := u32(c.shelter_len)
	s := &c.shelter[best]
	if c.probe_ticks < LST_PROBE_TICKS || s.miss > LST_PROBE_MISSES { return .NONE, cost }
	s.wakes += 1
	s.woke_tick = c.clock.external_t
	lst_adopt(c, s.lut, s.known)
	c.active_shelter = u8(best)
	return .VERNALIS_WAKE, cost
}

@(private)
lst_learn :: #force_inline proc "contextless" (c: ^Lst_Cell_640, addr, out, want: u8) {
	step, need := i32(1), i32(3)
	if c.phase == .LIQUID { step, need = 2, 2 }
	v := lst_clamp(lst_conf_get(&c.conf, addr) + (step if want == 1 else -step), -7, 7)
	lst_conf_set(&c.conf, addr, v)
	bit := u64(1) << addr
	c.known |= bit
	if out == 0 && v >= need { c.lut |= bit }
	if out == 1 && v <= -need { c.lut &= ~bit }
}

// Trained addresses whose counter clearly backs the current answer. One label is not enough: it may be noise.
@(private)
lst_firm :: proc "contextless" (c: ^Lst_Cell_640) -> (mask: u64) {
	for i in u8(0)..<64 {
		v := lst_conf_get(&c.conf, i)
		if (c.lut >> i) & 1 == 0 { v = -v }
		if v >= LST_FIRM { mask |= u64(1) << i }
	}
	return mask & c.known
}

// Freezes only on a full window of few errors that are not on the rise, so a rule is not frozen mid-change. It then
// waits, up to a limit, for every answer to be backed by more than one label. Answers that are still weak at the
// limit are frozen as guesses: they are marked unwitnessed.
@(private)
lst_settle :: #force_inline proc "contextless" (c: ^Lst_Cell_640) -> Lst_Event {
	if c.window_len < 64 { return .NONE }
	newer, older := i32(bits.count_ones(c.errors & 0xFFFF_FFFF)), i32(bits.count_ones(c.errors >> 32))
	total := newer + older
	if c.phase == .LIQUID {
		if total > LST_THICKEN_ERRORS { return .NONE }
		lst_set_phase(c, .VISCOUS)
		return .THICKENED
	}
	if total <= LST_FREEZE_ERRORS && newer <= older + 1 {
		firm := lst_firm(c)
		if firm != c.known && c.freeze_wait < LST_FREEZE_WAIT {
			c.freeze_wait += 1
			return .NONE
		}
		c.known = firm
		lst_set_phase(c, .CRYSTAL)
		c.fast, c.slow, c.mu_q16 = 0, 0, max(total << 2, LST_MU_FLOOR) << 8
		return .CRYSTALLIZED
	}
	if total >= LST_SOFTEN_ERRORS {
		lst_forget(c)
		return .SOFTENED
	}
	return .NONE
}

@(private)
lst_snapshot :: #force_inline proc "contextless" (c: ^Lst_Cell_640, status: Lst_Status, event: Lst_Event, out, flags: u8, cost: u32) -> (r: Lst_Receipt_64) {
	r.active_lut64, r.crystal_known = c.lut, c.known
	#no_bounds_check for i in 0..<8 {
		x, y := c.re[i], c.im[i]
		b := u16(1) << u32(i)
		if x < 0 { r.liquid_signs |= b }
		if y < 0 { r.liquid_signs |= b << 8 }
		if x >= 32 || x <= -32 { r.liquid_active |= b }
		if y >= 32 || y <= -32 { r.liquid_active |= b << 8 }
		if c.latch[i] < 0 { r.latch_signs |= u8(b) }
	}
	r.latch_held, r.status, r.flags = c.latch_held, status, flags
	r.tick_committed = c.clock.committed_t
	r.cusum_fast, r.cusum_slow, r.mu_q8, r.probe_cost = c.fast, c.slow, c.mu_q16 >> 8, cost
	r.phase, r.event, r.active_shelter = c.phase, event, c.active_shelter
	r.viscosity_k, r.in_gain, r.out_symbol = LST_K[c.phase], LST_GAIN[c.phase], u16(out)
	return r
}

// Seals the last receipt into the chain. Only phase changes and latch repairs or refusals are journalled.
@(private)
lst_journal :: proc "contextless" (c: ^Lst_Cell_640) {
	lst_receipt_seal(&c.last, c.journal_root)
	c.journal_root = c.last.origin_root
	c.journal_len += 1
}

// Cold start: every rule that was ever frozen, taken from a verified journal, goes back into the shelter, and
// the first 24 labelled ticks look for one that fits. Returns how many did not fit in the eight slots.
lst_restore :: proc "contextless" (c: ^Lst_Cell_640, journal: []Lst_Receipt_64) -> (dropped: int) {
	lst_cell_init(c)
	for r in journal {
		if r.event == .CRYSTALLIZED && !lst_shelter_add(c, r.active_lut64, r.crystal_known, 0) { dropped += 1 }
	}
	c.probe_ticks = 0
	return dropped
}

// Compiles a frozen rule to a small gate program that answers 64 addresses at once.
// pins[i] carries bit i of the 64 addresses.
lst_compile_crystal :: proc "contextless" (c: ^Lst_Cell_640) -> (prog: chr.Chr_Pins6_Prog, ok: bool) {
	if c.phase != .CRYSTAL { return prog, false }
	return chr.chr_robdd_compile_hillclimb(c.lut), true
}
