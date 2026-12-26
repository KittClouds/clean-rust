package liquid_transducer

import pal "../../paladin/src"

LST_K    := [Lst_Phase]u8{.LIQUID = 1, .VISCOUS = 3, .CRYSTAL = 5}
LST_GAIN := [Lst_Phase]u16{.LIQUID = 128, .VISCOUS = 64, .CRYSTAL = 32}

// Added to the phase's leak, so that lanes which turn alike differ in how long they remember. Within each half every
// lane has its own speed: with one shared leak, five of the eight pairs were copies of another.
LST_LANE_K := [8]u32{0, 1, 2, 3, 0, 1, 2, 3}

LST_READ_MARGIN :: 1 << 16
LST_READ_MAX    :: 2047

lst_clamp :: #force_inline proc "contextless" (v, lo, hi: i32) -> i32 {
	return lo if v < lo else (hi if v > hi else v)
}

// Rounds to nearest, and the same way for v and -v
lst_rshift_sym :: #force_inline proc "contextless" (v: i32, sh: u32) -> i32 {
	h := (i32(1) << sh) >> 1
	return (v + h) >> sh if v >= 0 else -((h - v) >> sh)
}

// Leak of 1 part in 2^k. What the shift would drop is carried in r (0 <= r < 2^k), so small values still reach
// zero, and (s << k) + r falls by exactly s each step.
lst_decay :: #force_inline proc "contextless" (s, r: i32, k: u32) -> (s_out, r_out: i32) {
	d := r - s
	return s + (d >> k), d & ((i32(1) << k) - 1)
}

// Sixteen real lanes, each coupled to two neighbours through a clamp. The coupling gain is half the leak, so two
// different starts driven by the same input run together.
lst_htanh_step :: proc "contextless" (h, r: ^[16]i32, k: [16]u32, u: [16]i32) {
	old := h^
	for i in 0..<16 {
		d: i32
		d, r[i] = lst_decay(old[i], r[i], k[i])
		a, b := lst_clamp(old[(i - 1) & 15], -128, 128), lst_clamp(old[(i + 3) & 15], -128, 128)
		h[i] = lst_clamp(d + lst_rshift_sym(a - b, k[i] + 2) + u[i], -511, 511)
	}
}

// Eight damped complex pairs: 0..3 turn by a quarter, 4..7 by a small angle made of three shears
lst_liquid_step :: proc "contextless" (c: ^Lst_Cell_640, u: i32) {
	gain := i32(LST_GAIN[c.phase])
	#no_bounds_check for i in 0..<8 {
		k := u32(LST_K[c.phase]) + LST_LANE_K[i]
		x, rx := lst_decay(i32(c.re[i]), i32(c.res_re[i]), k)
		y, ry := lst_decay(i32(c.im[i]), i32(c.res_im[i]), k)
		if i < 4 {
			x, y = -y, x
		} else {
			p := u32(2 if i < 6 else 3)
			x -= lst_rshift_sym(y, p)
			y += lst_rshift_sym(x, p - 1)
			x -= lst_rshift_sym(y, p)
		}
		x += u * gain if i < 4 else -u * gain
		c.re[i], c.im[i] = i16(lst_clamp(x, -511, 511)), i16(lst_clamp(y, -511, 511))
		c.res_re[i], c.res_im[i] = i16(rx), i16(ry)
	}
}

// The residual is a fraction out of 2^k, so it has to be rescaled when the leak changes. Left alone, a residual
// of 31 carried from k = 5 to k = 1 would push up to 15 units into a lane that received no input. A lane's own offset
// is in both leaks, so it cancels out of the ratio.
@(private)
lst_set_phase :: proc "contextless" (c: ^Lst_Cell_640, phase: Lst_Phase) {
	from, to := u32(LST_K[c.phase]), u32(LST_K[phase])
	for i in 0..<8 {
		c.res_re[i] = i16((i32(c.res_re[i]) << to) >> from)
		c.res_im[i] = i16((i32(c.res_im[i]) << to) >> from)
	}
	c.phase = phase
}

// The readout: one integer weighted sum of the sixteen lane values. Its sign is the answer.
lst_read_envelope :: #force_inline proc "contextless" (c: ^Lst_Cell_640) -> (sum: i32) {
	#no_bounds_check for i in 0..<8 { sum += i32(c.re[i]) * i32(c.env_w[i]) + i32(c.im[i]) * i32(c.env_w[i + 8]) }
	return sum
}

// Moves the weights towards the label whenever the sum was wrong or not clearly right
@(private)
lst_train_envelope :: #force_inline proc "contextless" (c: ^Lst_Cell_640, sum: i32, want: u8) {
	sign := i32(1 if want == 1 else -1)
	if sum * sign > LST_READ_MARGIN { return }
	#no_bounds_check for i in 0..<8 {
		c.env_w[i] = i16(lst_clamp(i32(c.env_w[i]) + sign * (i32(c.re[i]) >> 4), -LST_READ_MAX, LST_READ_MAX))
		c.env_w[i + 8] = i16(lst_clamp(i32(c.env_w[i + 8]) + sign * (i32(c.im[i]) >> 4), -LST_READ_MAX, LST_READ_MAX))
	}
}

// Writes a latch. Nothing else does: ticks of any kind leave latches alone.
lst_latch_write :: proc "contextless" (c: ^Lst_Cell_640, lane: u8, positive: bool) -> bool {
	if lane > 7 { return false }
	c.latch[lane] = i16(LST_LATCH_ON if positive else -LST_LATCH_ON)
	c.latch_held |= u8(1) << lane
	return true
}

lst_latch_clear :: proc "contextless" (c: ^Lst_Cell_640, lane: u8) -> bool {
	if lane > 7 { return false }
	c.latch[lane] = 0
	c.latch_held &= ~(u8(1) << lane)
	return true
}

// -1, +1, or 0 when nothing is held
lst_latch_read :: proc "contextless" (c: ^Lst_Cell_640, lane: u8) -> i32 {
	if lane > 7 || c.latch_held & (u8(1) << lane) == 0 { return 0 }
	return 1 if c.latch[lane] > 0 else -1
}

// PALADIN's E_8(16) repair, with its statuses mapped one to one
lst_armor :: proc "contextless" (x: [8]i32) -> (out: [8]i32, status: Lst_Status) {
	rc: pal.Paladin_Receipt_64
	out, rc = pal.lattice_stabilize_8d(x, .E8_L2, 3)
	#partial switch rc.status {
	case .CERTIFIED_CLEAN:       status = .LATTICE_CLEAN
	case .REPAIRED_WITHIN_RADIUS: status = .LATTICE_REPAIRED
	case:                        status = .LATTICE_REJECTED
	}
	return out, status
}

// Repairs the latches, and seals the result into the journal unless there was nothing to do. The nearest lattice
// point is only accepted if it is a pattern that could have been written: damage of (16, 16) lands exactly on
// another lattice point and would otherwise pass as clean.
lst_armor_latches :: proc "contextless" (c: ^Lst_Cell_640) -> Lst_Status {
	x: [8]i32
	for v, i in c.latch { x[i] = i32(v) }
	fixed, status := lst_armor(x)
	if status != .LATTICE_REJECTED {
		for v, i in fixed {
			held := c.latch_held & (u8(1) << u32(i)) != 0
			if v != 0 if !held else (v != LST_LATCH_ON && v != -LST_LATCH_ON) { status = .LATTICE_REJECTED }
		}
	}
	if status == .LATTICE_REPAIRED {
		for v, i in fixed { c.latch[i] = i16(v) }
	}
	c.last = lst_snapshot(c, status, .NONE, 0, 0, 0)
	if status != .LATTICE_CLEAN { lst_journal(c) }
	return status
}

// Recognises A, then B, then C (tokens 1, 2, 3). Each may follow the one before after at most two other known
// tokens. Token 0 and anything above 3 is out of vocabulary and holds the state, however many arrive.
Lst_Protocol :: struct {
	a, res_a, ab, res_ab: i32,
}

LST_PROTOCOL_THRESHOLD :: 48 // 128 decays 96, 72, 54, 41

lst_protocol_step :: proc "contextless" (p: ^Lst_Protocol, token: u8) -> bool {
	if token == 0 || token > 3 { return false }
	p.a, p.res_a = lst_decay(p.a, p.res_a, 2)
	p.ab, p.res_ab = lst_decay(p.ab, p.res_ab, 2)
	switch token {
	case 1:
		p.a, p.res_a = 128, 2
	case 2:
		if p.a >= LST_PROTOCOL_THRESHOLD { p.ab, p.res_ab = 128, 2 }
	case 3:
		return p.ab >= LST_PROTOCOL_THRESHOLD
	}
	return false
}
