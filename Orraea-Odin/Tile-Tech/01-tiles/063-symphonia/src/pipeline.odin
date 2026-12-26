package symphonia

// §7: events -> ENTRAINMENT -> COUNTERPOINT -> TEMPOLOGOS -> PHASEBUS -> CONDUCTORLESS -> admitted execution.
// The caller gives feature activity, wire noise and clock gains, tick by tick. Nothing else enters: periods,
// memberships and offsets are never supplied.

SY_TASKS :: 8

// "Run on `node`, `delay` ticks after feature a (and feature b, unless NO_FEATURE) is due."
Sy_Rule :: struct { a, b, node: u8, authority: b8, delay: u16 }
NO_FEATURE :: u8(255)

Sy_Config :: struct {
	ent:   Ent_Rule,
	cp:    Cp_Rule,
	bus:   Bus_Rule,
	cd:    Cd_Rule,
	quorum: u8,     // features active together that count as a pulse
	lease:  u16,    // ticks a worker trusts an order without hearing it again
	window: u16,    // ticks a due task may wait for its slot
	proof:  u8,     // right forecasts a rhythm needs before work may depend on it
	odd_max: u32,   // a feature with more unexplained activity than this (24-bit fraction) is not trusted
	rule:   [SY_TASKS]Sy_Rule,
	rules:  u8,
}

Sy_Why :: enum u8 { NO_EVIDENCE, AMBIGUOUS, INCOMPATIBLE, TOO_LONG, READY }

Sy_Task :: struct { period, down: u32, epoch, revoke_left: u8, why: Sy_Why, pad: u8 }

Sy_Worker :: struct { period, down, lease, wait: u16, epoch, flags, due_epoch, pad: u8 }

Sy_Counts :: struct { ran, late, stale, unauthorised, orders, revokes, bad_frames, epochs: u32 }

Symphonia :: struct {
	t:       u64,
	ent:     Entrainment,
	born:    [ENT_PRED]u16,
	known:   [CP_F]u8,  // rhythms each feature followed at the last look
	odd:     [CP_F]u32, // unexplained activity per feature, average over about 1000 ticks
	cp:      Counterpoint,
	task:    [SY_TASKS]Sy_Task,
	worker:  [SY_TASKS]Sy_Worker,
	tx:      Bus_Tx,
	rx:      Bus_Rx,
	join:    Bus_Join,
	pack:    [6]u8,
	pack_at: u8,
	turn:    u8,
	busy:    u8,
	pad:     [7]u8,
	count:   Sy_Counts,
	cd:      Conductor,
}

Sy_Out :: struct { forecast: u32, rhythm: u8, ran: u8 }

sy_init :: proc "contextless" (s: ^Symphonia, c: ^Sy_Config, seed: u64) -> (st: Status) {
	if int(c.rules) > SY_TASKS || !bus_rule_ok(c.bus) || c.lease == 0 || c.window == 0 { return .REFUSED_INPUT }
	s^ = {}
	entrain_init(&s.ent, c.ent) or_return
	cd_init(&s.cd, c.cd, seed) or_return
	for &x in s.odd { x = 5 * c.odd_max >> 2 } // suspicious until shown otherwise
	return .OK
}

// Which single rhythm does feature f follow? Several is AMBIGUOUS, none is NO_EVIDENCE.
@(private)
sy_feature_atom :: proc "contextless" (s: ^Symphonia, c: ^Sy_Config, f: int) -> (a: Atom, why: Sy_Why) {
	found := 0
	proven := true
	for p, ch in s.ent.pred {
		if p.conf == 0 { continue }
		row := &s.cp.table[0].row[f]
		for score, k in row.score[ch] {
			if score < c.cp.bar { continue }
			found += 1
			if p.hits < c.proof { proven = false }
			at := u32(p.down) + u32(row.phase[ch][k])
			a = Atom{u64(p.period), u64(at - u32(p.period) if at >= u32(p.period) else at)}
		}
	}
	// a feature that just lost a rhythm may still follow it: suspicious again
	if found < int(s.known[f]) { s.odd[f] = max(s.odd[f], 5 * c.odd_max >> 2) }
	s.known[f] = u8(found)
	if found == 0 { return a, .NO_EVIDENCE }
	if found > 1 || s.odd[f] > c.odd_max { return a, .AMBIGUOUS }
	return a, .READY if proven else .NO_EVIDENCE
}

// Works out every obligation as "period, ticks until next due", counted from the next tick.
@(private)
sy_resolve :: proc "contextless" (s: ^Symphonia, c: ^Sy_Config) {
	frame3 := u64(BUS_PACK * bus_frame_len(c.bus))
	for r, k in c.rule[:c.rules] {
		t := &s.task[k]
		a, why := sy_feature_atom(s, c, int(r.a))
		if why == .READY && r.b != NO_FEATURE {
			b: Atom
			b, why = sy_feature_atom(s, c, int(r.b))
			if why == .READY {
				st: Status
				a, st = atom_and(a, b)
				if st == .REFUSED_INCOMPATIBLE { why = .INCOMPATIBLE } else if st != .OK { why = .TOO_LONG }
			}
		}
		if why == .READY {
			a = atom_shift(a, u64(r.delay))
			if a.period + frame3 >= 4096 { why = .TOO_LONG }
		}
		if why == .READY {
			if t.why != .READY || u64(t.period) != a.period || u64(t.down) != a.offset {
				t.epoch += 1
				s.count.epochs += 1
				t.period, t.down = u32(a.period), u32(a.offset)
				t.revoke_left = 0
			}
		} else if t.why == .READY { t.epoch += 1; t.revoke_left = 3; t.period, t.down = 0, 0 }
		t.why = why
	}
}

@(private)
sy_bus_load :: proc "contextless" (s: ^Symphonia, c: ^Sy_Config) {
	if s.pack_at == 0 {
		s.busy = 0
		for _ in 0..<int(c.rules) {
			k := int(s.turn)
			s.turn = s.turn + 1 if s.turn + 1 < c.rules else 0
			t := &s.task[k]
			o := Bus_Order{task = u8(k), epoch = t.epoch}
			if t.why == .READY {
				due := t.down
				for due < u32(BUS_PACK * bus_frame_len(c.bus)) { due += t.period }
				o.period, o.due = u16(t.period), u16(due)
				if c.rule[k].authority { o.flags |= ORDER_AUTHORITY }
			} else if t.revoke_left > 0 { t.revoke_left -= 1; o.flags = ORDER_REVOKE } else { continue }
			st: Status
			s.pack, st = order_pack(o)
			if st == .OK { s.busy = 1; break }
		}
	}
	if s.busy != 0 { bus_load_frame(&s.tx, s.pack, int(s.pack_at)) } else { s.tx.sym = BUS_M }
	s.pack_at = s.pack_at + 1 if s.busy != 0 && s.pack_at + 1 < BUS_PACK else 0
}

@(private)
sy_take_order :: proc "contextless" (s: ^Symphonia, c: ^Sy_Config, o: Bus_Order) {
	if o.task >= c.rules { return }
	w := &s.worker[o.task]
	if w.lease > 0 && i8(o.epoch - w.epoch) < 0 { return }
	if o.flags & ORDER_REVOKE != 0 {
		w.period, w.lease, w.epoch = 0, 0, o.epoch
		s.count.revokes += 1
		return
	}
	span := u16(BUS_PACK * bus_frame_len(c.bus))
	if o.period == 0 || o.due < span { return }
	w.period, w.down, w.lease, w.epoch, w.flags = o.period, o.due - span, c.lease, o.epoch, o.flags
	s.count.orders += 1
}

// One tick. The forecast is committed before `seen` is read by any learner.
sy_tick :: proc "contextless" (s: ^Symphonia, c: ^Sy_Config, seen: u32, wire: u8, gain: []u8) -> (out: Sy_Out) {
	out.rhythm = entrain_predict(&s.ent)
	for p, ch in s.ent.pred {
		s.cp.period[ch] = p.period
		s.cp.phase[ch] = 0 if p.down == 0 else p.period - p.down
		if p.conf == 0 || p.born != s.born[ch] {
			s.born[ch] = p.born
			for f in 0..<CP_F { s.cp.table[0].row[f].phase[ch], s.cp.table[0].row[f].score[ch] = {}, {} }
		}
	}
	out.forecast = cp_predict(&s.cp, c.cp, 0)

	for &x, f in s.odd { x += (1 << 14 if (seen & ~out.forecast) >> uint(f) & 1 != 0 else 0) - x >> 10 }

	entrain_observe(&s.ent, c.ent, pop64(u64(seen)) >= int(c.quorum))
	cp_observe(&s.cp, c.cp, seen)

	// workers: due tasks wait for their node's slot; every check is made at the moment of running
	cd_tick(&s.cd, c.cd, gain)
	for r, k in c.rule[:c.rules] {
		w := &s.worker[k]
		if w.lease > 0 {
			w.lease -= 1
			if w.down == 0 { w.down = w.period; w.wait = c.window; w.due_epoch = w.epoch }
			w.down -= 1
		}
		if w.wait == 0 { continue }
		w.wait -= 1
		switch {
		case w.lease == 0 || w.due_epoch != w.epoch: s.count.stale += 1; w.wait = 0
		case w.flags & ORDER_AUTHORITY == 0: s.count.unauthorised += 1; w.wait = 0
		case cd_may_run(&s.cd, c.cd, int(r.node)): out.ran |= 1 << uint(k); s.count.ran += 1; w.wait = 0
		case w.wait == 0: s.count.late += 1
		}
	}

	if s.tx.at == 0 { sy_bus_load(s, c) }
	line := bus_send(&s.tx, c.bus) ~ wire
	if done, frame := bus_receive(&s.rx, c.bus, line); done {
		if order, ok := bus_join(&s.join, frame); ok { sy_take_order(s, c, order) } else if frame.verdict[0] != .OK { s.count.bad_frames += 1 }
	}

	for &t in s.task[:c.rules] { if t.why == .READY { t.down = t.period - 1 if t.down == 0 else t.down - 1 } }
	s.t += 1
	if s.t & 31 == 0 { sy_resolve(s, c) }
	return out
}
