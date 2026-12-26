package symphonia

// Ω03 ENTRAINMENT: finds unknown rhythms in one pulse stream. Every candidate period keeps one small score per
// phase. A pulse raises the score under the candidate's current phase, silence lowers it, zero is the floor.
// The weights (up < down) make a rhythm seen at half its rate drift down, so half-period aliases die out.
// A score that reaches the bar becomes a countdown predictor. Predictors then explain pulses away, so the bank
// only sees what is still unexplained and can find a second rhythm.
//
// Order per tick: entrain_predict commits the forecast, entrain_observe then shows the pulse.

ENT_LO    :: 4
ENT_HI    :: 64
ENT_CELLS :: 2074 // sum of 4..=64
ENT_PRED  :: 4

Ent_Rule :: struct {
	lo, hi:    u8,
	up, down:  u8,
	bar:       u8,    // score to admit when pulses are rare
	bar_dense: u8,    // extra score per density step
	keep:      u8,    // predictor confidence at admission
	gain, loss: u8,   // confidence change on hit and miss
	drift:     u8,    // same-side near misses before the phase moves by one tick, 0 = off
	sleep_after: u16, // quiet ticks before the bank rests, 0 = never
	cap:       u8,    // confidence ceiling: bounds how long a dead rhythm is still forecast
	grid:      bool,  // before admitting period q, require score in both halves of 2q (see ent_grid)
	prior:     bool,  // a rhythm that is failing or just died needs half the evidence at its old period
}

Ent_Pred :: struct {
	period, down: u8, // down: ticks until the next forecast pulse
	conf:   u8,       // 0 = free slot
	votes:  i8,       // negative = pulses come early
	missed: u8,       // 1 right after a miss
	early:  u8,       // 1 when a pulse came one tick before the forecast
	epoch:  u16,      // changes whenever the forecast's meaning changes
	born:   u16,      // epoch at admission
	hits:   u8,       // right forecasts since admission
	beat:   u8,       // counts beats; its lowest bit picks a half
	half:   [2]u8,    // recent success of even and odd beats, 0..8
}

Ent_Status :: enum u8 { SILENT, UNRESOLVED, RESOLVED, TOO_DENSE }

Entrainment :: struct {
	pred:     [ENT_PRED]Ent_Pred,
	density:  u32, // pulses, exponential average, 16-bit fraction
	odd:      u32, // unexplained pulses, same scale
	work:     u64, // bank cells touched plus predictors stepped
	quiet:    u16,
	epoch:    u16,
	asleep:   u8,
	fired:    u8,  // committed forecast, one bit per predictor
	rejected: u8,  // admissions refused because every slot was taken
	prior:    u8,  // period of the last failing or dead predictor
	phase:    [ENT_HI - ENT_LO + 1]u8,
	pad2:     [1]u8,
	cell:     [ENT_CELLS]u8,
}

@(private)
ent_base :: #force_inline proc "contextless" (p: int) -> int { return (p * (p - 1) - ENT_LO * (ENT_LO - 1)) >> 1 }

entrain_init :: proc "contextless" (e: ^Entrainment, r: Ent_Rule) -> Status {
	if r.lo < ENT_LO || r.hi > ENT_HI || r.lo > r.hi || r.bar == 0 || r.up == 0 || r.keep == 0 || r.keep > r.cap || r.cap > 63 { return .REFUSED_INPUT }
	e^ = {}
	return .OK
}

entrain_predict :: proc "contextless" (e: ^Entrainment) -> u8 {
	e.fired = 0
	for p, k in e.pred { if p.conf > 0 && p.down == 0 { e.fired |= 1 << uint(k) } }
	return e.fired
}

entrain_status :: proc "contextless" (e: ^Entrainment) -> Ent_Status {
	for p in e.pred { if p.conf > 0 { return .RESOLVED } }
	if e.density < 256 { return .SILENT }
	return .TOO_DENSE if e.density > 24576 else .UNRESOLVED
}

// Clears the scores that the new predictor will explain from now on: its own cell and those of its multiples.
@(private)
ent_absorb :: proc "contextless" (e: ^Entrainment, r: Ent_Rule, period, down: int) {
	for q := period; q <= int(r.hi); q += period {
		at := int(e.phase[q - ENT_LO]) + down
		if at >= q { at -= q }
		for _ in 0..<q {
			e.cell[ent_base(q) + at] = 0
			at += period
			if at >= q { at -= q }
			if q == period { break }
		}
	}
}

// Rhythms 2g and 3g together strike two of every three points of the g grid, which looks like a noisy rhythm
// g and would hide both. A true rhythm g fills both halves of 2g; the false one leaves one half nearly
// empty, so each half must hold half the admission score.
@(private)
ent_grid :: proc "contextless" (e: ^Entrainment, r: Ent_Rule, q: int, half: u32) -> bool {
	two := 2 * q
	if two > int(r.hi) { return true }
	now := int(e.phase[two - ENT_LO]) - 1 // phases have already moved to the next tick
	if now < 0 { now += two }
	other := now - q if now >= q else now + q
	return u32(e.cell[ent_base(two) + now]) >= half && u32(e.cell[ent_base(two) + other]) >= half
}

entrain_observe :: proc "contextless" (e: ^Entrainment, r: Ent_Rule, pulse: bool) {
	e.density += ((u32(65536) if pulse else 0) >> 6) - (e.density >> 6)
	explained := false
	for &p, k in e.pred {
		if p.conf == 0 { continue }
		e.work += 1
		hit := (e.fired >> uint(k)) & 1 != 0
		if hit {
			b := p.beat & 1
			p.beat += 1
			p.half[b] = min(p.half[b] + 1, 8) if pulse else p.half[b] - min(p.half[b], 1)
			if r.grid && p.half[b] == 0 && p.half[b ~ 1] >= 4 && 2 * p.period <= r.hi {
				if e.prior == p.period { e.prior = 0 }
				p = {} // only every other beat is real: this is a slower rhythm, or two; learn again
				e.epoch += 1
				continue
			}
			if pulse {
				p.conf = min(p.conf + r.gain, r.cap)
				p.votes, p.missed = 0, 0
				if p.hits < 255 { p.hits += 1 }
				explained = true
			} else if r.drift > 0 && p.early != 0 { p.votes = min(p.votes, 0) - 1 } else {
				p.missed = 1
				if r.prior && p.conf < r.keep { e.prior = p.period }
				if p.conf <= r.loss {
					// lopsided to the end: it was a false grid, not a rhythm that may come back shifted
					if r.grid && max(p.half[0], p.half[1]) >= min(p.half[0], p.half[1]) + 3 { e.prior = 0 }
					p = {}
					e.epoch += 1
					continue
				}
				p.conf -= r.loss
			}
			p.early = 0
			p.down = p.period
		} else if pulse && r.drift > 0 {
			if p.down == 1 { p.early = 1 }
			if p.missed != 0 && p.down == p.period - 1 {
				p.votes = max(p.votes, 0) + 1
				p.conf = min(p.conf + r.loss, r.cap) // the miss was only lateness
				explained = true
			}
		}
		if !hit { p.missed = 0 }
		p.down -= 1
		if r.drift > 0 && (p.votes >= i8(r.drift) || p.votes <= -i8(r.drift)) {
			if p.votes > 0 { p.down = p.down + 1 if p.down + 1 < p.period else 0 } else if p.down > 0 { p.down -= 1 }
			p.votes = 0
			e.epoch += 1
			p.epoch = e.epoch
		}
	}
	odd := pulse && !explained
	e.odd += ((u32(65536) if odd else 0) >> 6) - (e.odd >> 6)
	if r.sleep_after > 0 {
		if odd { e.quiet = 0 } else if e.quiet < 65535 { e.quiet += 1 }
		if e.asleep != 0 {
			if e.odd < 1400 { return } // two odd pulses within about a longest period wake the bank
			e.asleep, e.quiet = 0, 0
			e.cell = {}
			e.phase = {}
		} else if e.quiet >= r.sleep_after { e.asleep = 1; return }
	}

	bar := u32(r.bar)
	if e.density > 6144 { bar += u32(r.bar_dense) }
	if e.density > 12288 { bar += u32(r.bar_dense) }
	if e.density > 18432 { bar += 2 * u32(r.bar_dense) }
	dense := e.density > 24576
	crossed: u64 = 0
	at := ent_base(int(r.lo))
	for q in int(r.lo)..=int(r.hi) {
		ph := &e.phase[q - ENT_LO]
		if !(pulse && explained) {
			c := &e.cell[at + int(ph^)]
			if odd {
				c^ = min(c^ + r.up, 200)
				if !dense && u32(c^) >= (bar >> 1 if q == int(e.prior) else bar) { crossed |= 1 << uint(q - 1) }
			} else { c^ = c^ - r.down if c^ > r.down else 0 }
		}
		at += q
		ph^ = ph^ + 1 if int(ph^) + 1 < q else 0
	}
	e.work += u64(r.hi - r.lo) + 1
	// the shortest period that crossed and passes the grid check
	best := 0
	for crossed != 0 {
		q := int(bit_len64(crossed & (~crossed + 1)))
		crossed &= crossed - 1
		if !r.grid || ent_grid(e, r, q, bar >> 2 if q == int(e.prior) else bar >> 1) { best = q; break }
	}
	if best == 0 { return }
	slot := -1
	for p, k in e.pred { if p.conf == 0 { slot = k; break } }
	if slot < 0 { if e.rejected < 255 { e.rejected += 1 }; return }
	e.epoch += 1
	if u8(best) == e.prior { e.prior = 0 }
	e.pred[slot] = Ent_Pred{period = u8(best), down = u8(best - 1), conf = r.keep, half = 4, epoch = e.epoch, born = e.epoch}
	ent_absorb(e, r, best, best - 1)
}
