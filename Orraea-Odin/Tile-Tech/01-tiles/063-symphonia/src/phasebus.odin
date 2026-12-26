package symphonia

// Ω01 PHASEBUS: a symbol is the position of one pulse inside a frame. Channel 0 opens each frame with two
// adjacent pulses; data pulses are never adjacent, so that pair marks the frame. The receiver has its own
// clock: it finds the frame by where the pair keeps landing, follows one-tick drift, and drops lock when the
// pair goes missing. A frame gives one verdict per channel; anything unclear is refused, not guessed.

BUS_CH    :: 5
BUS_M     :: 16
BUS_FRAME :: 136 // longest frame: 4 + 16*4*2 + 4

Bus_Rule :: struct {
	gap:     u8,   // ticks between symbol positions, 1..4
	echo:    bool, // repeat each pulse mirrored in a second half
	lock_at: u8,   // score that locks
	lose_at: u8,   // frames without the marker before lock is dropped
}

bus_frame_len :: #force_inline proc "contextless" (r: Bus_Rule) -> int { return 8 + int(r.gap) * (BUS_M * 2 if r.echo else BUS_M) }

bus_rule_ok :: proc "contextless" (r: Bus_Rule) -> bool { return r.gap >= 1 && r.gap <= 4 && r.lock_at > 0 && r.lose_at > 0 }

Bus_Tx :: struct { at: u16, sym: [BUS_CH]u8, pad: u8 }

// One tick of line levels, bit per channel. Set sym[] while at == 0.
bus_send :: proc "contextless" (x: ^Bus_Tx, r: Bus_Rule) -> (line: u8) {
	at := int(x.at)
	if at < 2 { line = 1 }
	for s, ch in x.sym {
		if s >= BUS_M { continue } // idle channel
		a := 4 + int(s) * int(r.gap)
		b := 4 + (2 * BUS_M - 1 - int(s)) * int(r.gap)
		if at == a || (r.echo && at == b) { line |= 1 << uint(ch) }
	}
	x.at = x.at + 1 if at + 1 < bus_frame_len(r) else 0
	return line
}

Bus_Verdict :: enum u8 { ERASED, OK, AMBIGUOUS, MISMATCH }

Bus_Out :: struct { sym: [BUS_CH]u8, verdict: [BUS_CH]Bus_Verdict }

Bus_Rx :: struct {
	at:     u16,
	slips:  u16, // times lock was lost
	locked, prev, miss, skip: u8,
	mark:   u8,  // 1 early, 2 on time, 4 late
	sub:    u8,  // tick inside the current symbol slot
	slot:   u8,
	votes:  i8,
	count:  [BUS_CH][2]u8,
	where_: [BUS_CH][2]u8,
	hist:   [BUS_FRAME]u8,
}

bus_receive :: proc "contextless" (x: ^Bus_Rx, r: Bus_Rule, line: u8) -> (done: bool, out: Bus_Out) {
	frame := bus_frame_len(r)
	pair := line & x.prev & 1 != 0
	x.prev = line
	at := int(x.at)
	if x.locked == 0 {
		h := &x.hist[at]
		if pair { h^ = min(h^ + 3, 200) } else { h^ = h^ - 5 if h^ > 5 else 0 }
		x.at = x.at + 1 if at + 1 < frame else 0
		if pair && h^ >= r.lock_at {
			slips := x.slips
			x^ = {}
			x.slips, x.prev = slips, line
			x.locked, x.at, x.mark = 1, 2, 2
		}
		return false, out
	}
	if pair && at <= 2 { x.mark |= 1 << uint(at) }
	next := at + 1
	if at == 3 && x.skip == 0 {
		switch {
		case x.mark & 2 != 0: x.miss, x.votes = 0, 0
		case x.mark & 1 != 0: x.miss = 0; x.votes = min(x.votes, 0) - 1
		case x.mark & 4 != 0: x.miss = 0; x.votes = max(x.votes, 0) + 1
		case: x.miss += 1
		}
		x.mark = 0
		if x.miss >= r.lose_at { slips := x.slips + 1; x^ = {}; x.slips = slips; return false, out }
		if x.votes <= -2 { next = 5; x.votes = 0 } else if x.votes >= 2 { next = 3; x.skip = 1; x.votes = 0 }
	} else if at == 3 { x.skip = 0 }

	half := (int(r.gap) - 1) >> 1
	if at == 4 - half || (at == 4 && half == 1 && x.slot == 0 && x.sub == 0) { x.slot, x.sub = 0, 0 }
	if at >= 4 - half && next != at {
		slots := BUS_M * 2 if r.echo else BUS_M
		if int(x.slot) < slots {
			region := 1 if x.slot >= BUS_M else 0
			for ch in 0..<BUS_CH {
				if (line >> uint(ch)) & 1 == 0 { continue }
				// a pulse outside the tolerance around a position is counted twice, which makes it ambiguous
				x.count[ch][region] = min(x.count[ch][region] + (1 if int(x.sub) <= 2 * half else 2), 9)
				x.where_[ch][region] = x.slot & (BUS_M - 1)
			}
			x.sub += u8(next - at)
			if x.sub >= r.gap { x.sub -= r.gap; x.slot += 1 }
		}
	}
	x.at = u16(next)
	if next < frame { return false, out }
	x.at = 0
	for ch in 0..<BUS_CH {
		a, b := x.count[ch][0], x.count[ch][1]
		s := x.where_[ch][0]
		out.sym[ch] = s
		switch {
		case a == 0 || (r.echo && b == 0): out.verdict[ch] = .ERASED
		case a > 1 || (r.echo && b > 1): out.verdict[ch] = .AMBIGUOUS
		case r.echo && x.where_[ch][1] != BUS_M - 1 - s: out.verdict[ch] = .MISMATCH
		case: out.verdict[ch] = .OK
		}
	}
	x.count, x.where_, x.slot, x.sub = {}, {}, 0, 0
	return true, out
}

// --- obligation packets: three frames, four data channels, 48 bits, CRC-8 ---

BUS_PACK :: 3

Bus_Order :: struct { period, due: u16, task, flags, epoch: u8, pad: u8 }

ORDER_REVOKE    :: u8(1)
ORDER_AUTHORITY :: u8(2)

order_pack :: proc "contextless" (o: Bus_Order) -> (b: [6]u8, s: Status) {
	if o.period >= 4096 || o.due >= 4096 || o.task >= 16 || o.flags >= 16 { return b, .REFUSED_CAPACITY }
	b = {u8(o.period), u8(o.period >> 8) | u8(o.due >> 8) << 4, u8(o.due), o.task | o.flags << 4, o.epoch, 0}
	b[5] = crc8(b[:5])
	return b, .OK
}

order_unpack :: proc "contextless" (b: [6]u8) -> (o: Bus_Order, ok: bool) {
	d := b
	if crc8(d[:5]) != d[5] { return o, false }
	o = Bus_Order{period = u16(d[0]) | u16(d[1] & 15) << 8, due = u16(d[2]) | u16(d[1] >> 4) << 8, task = d[3] & 15, flags = d[3] >> 4, epoch = d[4]}
	return o, true
}

bus_load_frame :: proc "contextless" (x: ^Bus_Tx, b: [6]u8, idx: int) {
	x.sym[0] = u8(idx)
	x.sym[1], x.sym[2] = b[idx * 2] & 15, b[idx * 2] >> 4
	x.sym[3], x.sym[4] = b[idx * 2 + 1] & 15, b[idx * 2 + 1] >> 4
}

Bus_Join :: struct { b: [6]u8, want: u8, bad: u8 }

// Feeds one received frame; ok only for three clean frames in order with a matching check byte.
bus_join :: proc "contextless" (j: ^Bus_Join, f: Bus_Out) -> (o: Bus_Order, ok: bool) {
	clean := true
	for v in f.verdict { if v != .OK { clean = false } }
	idx := int(f.sym[0])
	if !clean || (idx != int(j.want) && idx != 0) || idx >= BUS_PACK { j.want = 0; return o, false }
	j.b[idx * 2] = f.sym[1] | f.sym[2] << 4
	j.b[idx * 2 + 1] = f.sym[3] | f.sym[4] << 4
	j.want = u8(idx + 1)
	if idx + 1 < BUS_PACK { return o, false }
	j.want = 0
	o, ok = order_unpack(j.b)
	if !ok && j.bad < 255 { j.bad += 1 }
	return o, ok
}
