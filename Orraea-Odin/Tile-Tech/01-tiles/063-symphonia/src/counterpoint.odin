package symphonia

// Ω02 COUNTERPOINT: which features follow which rhythm channels, several at once. Channel periods come from
// ENTRAINMENT. Two stores: FULL keeps one score per phase of each channel; COMPACT keeps two (phase, score)
// records per feature and channel. A pulse that one established record explains is not credited to rivals.

CP_F     :: 32
CP_C     :: 4
CP_CTX   :: 3
CP_FULL  :: 64

Cp_Rule :: struct { up, down, cap, bar: i8, explain: bool }

// One feature: two (phase, score) records per channel, phases and scores apart so that all eight phases can be
// compared with the channels' current phases in one 64-bit step. score 0 = free record.
Cp_Row :: struct { phase: [CP_C][2]u8, score: [CP_C][2]i8 }
Cp_Table :: struct { row: [CP_F]Cp_Row }

// Current phases, each repeated for its two records.
@(private)
cp_now :: #force_inline proc "contextless" (c: ^Counterpoint) -> (p: u64) {
	for ph, ch in c.phase { p |= (u64(ph) if c.period[ch] != 0 else 255) * 0x0101 << uint(ch * 16) }
	return p
}

// 0x80 in every byte where a record's phase is the current one.
@(private)
cp_match :: #force_inline proc "contextless" (x: ^Cp_Row, now: u64) -> u64 {
	LOW :: u64(0x7F7F_7F7F_7F7F_7F7F)
	d := transmute(u64)x.phase ~ now
	return ~(((d & LOW) + LOW) | d | LOW)
}

Cp_Full :: struct { score: [CP_F][CP_C][CP_FULL]i8 }

Counterpoint :: struct {
	period, phase: [CP_C]u8, // period 0 = unused channel
	live:  u8,
	pad:   [3]u8,
	score: [CP_CTX]i32, // running fit of each stored context while recalling
	table: [CP_CTX]Cp_Table,
}

cp_set_channel :: proc "contextless" (c: ^Counterpoint, ch: int, period, phase: u8) -> Status {
	if ch < 0 || ch >= CP_C || period < 2 || int(period) > CP_FULL || phase >= period { return .REFUSED_CAPACITY }
	c.period[ch], c.phase[ch] = period, phase
	return .OK
}

cp_member :: proc "contextless" (c: ^Counterpoint, r: Cp_Rule, f, ch: int) -> bool {
	x := c.table[c.live].row[f].score[ch]
	return max(x[0], x[1]) >= r.bar
}

// Forecast for this tick, one bit per feature, from context ctx.
cp_predict :: proc "contextless" (c: ^Counterpoint, r: Cp_Rule, ctx: int) -> (mask: u32) {
	now := cp_now(c)
	for &x, f in c.table[ctx].row {
		m := cp_match(&x, now)
		if m == 0 { continue }
		score := transmute([8]i8)x.score
		for k in 0..<uint(8) { if (m >> (k * 8 + 7)) & 1 != 0 && score[k] >= r.bar { mask |= 1 << uint(f) } }
	}
	return mask
}

cp_tick_channels :: proc "contextless" (period: [CP_C]u8, phase: ^[CP_C]u8) {
	for p, ch in period { if p != 0 { phase[ch] = phase[ch] + 1 if phase[ch] + 1 < p else 0 } }
}

cp_observe :: proc "contextless" (c: ^Counterpoint, r: Cp_Rule, seen: u32) {
	now := cp_now(c)
	for &x, f in c.table[c.live].row {
		on := (seen >> uint(f)) & 1 != 0
		m := cp_match(&x, now)
		if !on && m == 0 { continue }
		known := false
		if on && r.explain { for ch in 0..<CP_C { for k in 0..<2 { if (m >> uint(ch * 16 + k * 8 + 7)) & 1 != 0 && x.score[ch][k] >= r.bar { known = true } } } }
		for ch in 0..<CP_C {
			if c.period[ch] == 0 { continue }
			s := &x.score[ch]
			here := (m >> uint(ch * 16)) & 0x8080
			k := 0 if here & 0x80 != 0 && s[0] > 0 else 1 if here & 0x8000 != 0 && s[1] > 0 else -1
			if !on {
				if k >= 0 { s[k] = max(s[k] - r.down, 0) }
				continue
			}
			if k >= 0 {
				if !known || s[k] >= r.bar { s[k] = min(s[k] + r.up, r.cap) }
				continue
			}
			if known { continue }
			w := 0 if s[0] <= s[1] else 1
			if s[w] == 0 { s[w] = r.up; x.phase[ch][w] = c.phase[ch] } else if s[w] < r.bar { s[w] -= 1 }
		}
	}
	cp_tick_channels(c.period, &c.phase)
}

// Recall with learning off: every stored context forecasts, right pulses score +2, wrong ones -1, and the best
// one becomes live. Needs a lead of `lead` over the runner-up, else UNRESOLVED.
cp_recall_reset :: proc "contextless" (c: ^Counterpoint) { c.score = {} }

cp_recall_observe :: proc "contextless" (c: ^Counterpoint, r: Cp_Rule, seen: u32, lead: i32) -> Status {
	top, second := -1, -1
	for ctx in 0..<CP_CTX {
		guess := cp_predict(c, r, ctx)
		c.score[ctx] += 2 * i32(pop64(u64(guess & seen))) - i32(pop64(u64(guess ~ seen)))
		if top < 0 || c.score[ctx] > c.score[top] { second = top; top = ctx } else if second < 0 || c.score[ctx] > c.score[second] { second = ctx }
	}
	cp_tick_channels(c.period, &c.phase)
	if c.score[top] - c.score[second] < lead { return .UNRESOLVED }
	c.live = u8(top)
	return .OK
}

cp_full_observe :: proc "contextless" (h: ^Cp_Full, r: Cp_Rule, phase: [CP_C]u8, period: [CP_C]u8, seen: u32) {
	for f in 0..<CP_F {
		on := (seen >> uint(f)) & 1 != 0
		known := false
		if on && r.explain { for ch in 0..<CP_C { if period[ch] != 0 && h.score[f][ch][phase[ch]] >= r.bar { known = true } } }
		for ch in 0..<CP_C {
			if period[ch] == 0 { continue }
			x := &h.score[f][ch][phase[ch]]
			if on { if !known || x^ >= r.bar { x^ = min(x^ + r.up, r.cap) } } else { x^ = max(x^ - r.down, 0) }
		}
	}
}
