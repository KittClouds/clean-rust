package symphonia

// Ω04 CONDUCTORLESS: nodes that share a resource agree on different time slots with no coordinator.
//
// Three separate claims:
//   convergence: random local slot choice, checked by neighbours, usually settles in a few frames (measured).
//   safety: a node runs only while (1) every current neighbour has granted its slot under its latest proposal,
//     and (2) for every neighbour it holds a bound on their clock difference that is inside the guard. Both
//     hold under lost, late, repeated and reordered messages, because a grant is a promise that only a newer
//     proposal from the same node replaces, and because clock bounds use round trips, not delay assumptions.
//     The bound assumes each hardware clock gains or loses at most 1 tick in 256.
//   liveness: retransmission, and an old request that makes a long-running holder give its slot up.

CD_N     :: 32
CD_QUEUE :: 768
CD_NONE  :: u8(255)

Cd_Rule :: struct {
	slots:      u8, // power of two, 2..16
	slot_bits:  u8, // slot length = 1 << slot_bits ticks
	guard:      u8, // ticks kept free at each end of a slot
	resend:     u8,
	beat:       u8, // ticks between clock checks
	tenure:     u8, // frames a node may keep a slot once a starving neighbour asks
}

Cd_State :: enum u8 { OFF, IDLE, PROPOSING, ACTIVE }
Cd_Kind :: enum u8 { PROPOSE, GRANT, DENY, PING, PONG }

Cd_Msg :: struct {
	seq, stamp, echo, due: u32,
	wave: u32, // newest clock wave of the sender's root
	from, to, slot, prio:  u8,
	kind: Cd_Kind,
	root, ce, echo_ce:     u8,
}

Cd_Node :: struct {
	clock:    u32,
	seq:      u32,
	nbrs:     u32,
	grants:   u32,
	cert:     u32, // neighbours with a live clock bound
	wave:     u32,
	timer:    u16,
	held:     u16, // frames in the current slot
	state:    Cd_State,
	slot, age, root, ce: u8,
	beat_in, slew_in, widen_in: u8,
	nbr_seq:  [CD_N]u32,
	lo, hi:   [CD_N]i16, // neighbour clock minus mine lies in lo..=hi
	nbr_slot: [CD_N]u8,
	nbr_ce:   [CD_N]u8,
}

Cd_Net :: struct {
	rng:   Rng,
	msg:   [CD_QUEUE]Cd_Msg,
	count: u32,
	sent, lost, overflow: u32,
	loss, dup: u8, // chance out of 256
	delay_lo, delay_hi: u8,
	cut:   u32, // nodes on the far side of a partition
}

Conductor :: struct {
	net:  Cd_Net,
	node: [CD_N]Cd_Node,
	rng:  Rng,
	t:    u32,
	pad:  u32,
}

cd_init :: proc "contextless" (c: ^Conductor, r: Cd_Rule, seed: u64) -> Status {
	if r.slots < 2 || r.slots > 16 || r.slots & (r.slots - 1) != 0 || r.slot_bits < 3 || r.slot_bits > 10 { return .REFUSED_INPUT }
	if int(r.guard) * 2 >= 1 << r.slot_bits || r.guard == 0 || r.resend == 0 || r.beat == 0 { return .REFUSED_INPUT }
	c^ = {}
	c.rng = rng_make(seed)
	c.net.rng = rng_make(seed ~ 0x5EED)
	c.net.delay_lo, c.net.delay_hi = 1, 1
	return .OK
}

cd_add :: proc "contextless" (c: ^Conductor, r: Cd_Rule, i: int, clock: u32) -> Status {
	if i < 0 || i >= CD_N { return .REFUSED_CAPACITY }
	n := &c.node[i]
	if n.state != .OFF { return .REFUSED_INPUT }
	seq, ce, wave := n.seq, n.ce, n.wave // survive a restart, so old messages stay old
	n^ = Cd_Node{clock = clock, seq = seq + 1, ce = ce + 1, wave = wave + 1, state = .IDLE, slot = CD_NONE, root = u8(i), slew_in = 128, widen_in = 64}
	n.timer = u16(3 * int(r.beat) >> 1) + u16(rng_below(&c.rng, 32))
	n.beat_in = u8(rng_below(&c.rng, int(r.beat))) + 1
	for j in 0..<CD_N { n.nbr_slot[j] = CD_NONE }
	return .OK
}

@(private)
cd_suspend :: proc "contextless" (n: ^Cd_Node) {
	// keep asking for the same slot; no execution until every neighbour grants again
	if n.state == .ACTIVE || n.state == .PROPOSING { n.state = .PROPOSING; n.seq += 1; n.grants = 0; n.timer = 1 }
}

// Adds a conflict. Both ends stop running at once and must agree again.
cd_connect :: proc "contextless" (c: ^Conductor, i, j: int) -> Status {
	if i == j || i < 0 || j < 0 || i >= CD_N || j >= CD_N { return .REFUSED_INPUT }
	a, b := &c.node[i], &c.node[j]
	if a.state == .OFF || b.state == .OFF { return .REFUSED_INPUT }
	if (a.nbrs >> uint(j)) & 1 != 0 { return .OK }
	a.nbrs |= 1 << uint(j)
	b.nbrs |= 1 << uint(i)
	a.nbr_slot[j], b.nbr_slot[i] = CD_NONE, CD_NONE
	a.cert &= ~(1 << uint(j))
	b.cert &= ~(1 << uint(i))
	cd_suspend(a)
	cd_suspend(b)
	return .OK
}

cd_disconnect :: proc "contextless" (c: ^Conductor, i, j: int) {
	for k in 0..<2 {
		x, y := i if k == 0 else j, j if k == 0 else i
		n := &c.node[x]
		bit := u32(1) << uint(y)
		n.nbrs &= ~bit
		n.grants &= ~bit
		n.cert &= ~bit
		n.nbr_slot[y] = CD_NONE
	}
}

cd_remove :: proc "contextless" (c: ^Conductor, i: int) {
	for j in 0..<CD_N { if (c.node[i].nbrs >> uint(j)) & 1 != 0 { cd_disconnect(c, i, j) } }
	c.node[i].state = .OFF
}

@(private)
cd_post :: proc "contextless" (c: ^Conductor, m: Cd_Msg) {
	x := &c.net
	x.sent += 1
	far := (x.cut >> m.from ~ x.cut >> m.to) & 1 != 0
	if far || int(rng_u64(&x.rng) >> 56) < int(x.loss) { x.lost += 1; return }
	copies := 2 if int(rng_u64(&x.rng) >> 56) < int(x.dup) else 1
	for _ in 0..<copies {
		if x.count >= CD_QUEUE { x.overflow += 1; return }
		x.msg[x.count] = m
		x.msg[x.count].due = c.t + u32(x.delay_lo) + u32(rng_below(&x.rng, int(x.delay_hi - x.delay_lo) + 1))
		x.count += 1
	}
}

@(private)
cd_make :: proc "contextless" (n: ^Cd_Node, i, j: int, kind: Cd_Kind) -> Cd_Msg {
	return Cd_Msg{seq = n.seq, stamp = n.clock, from = u8(i), to = u8(j), slot = n.slot, prio = n.age, kind = kind, root = n.root, ce = n.ce, wave = n.wave}
}

@(private)
cd_clock_news :: proc "contextless" (n: ^Cd_Node, r: Cd_Rule, m: Cd_Msg) {
	j := uint(m.from)
	if n.nbr_ce[j] != m.ce { n.nbr_ce[j] = m.ce; n.cert &= ~(1 << j) }
	if (m.kind != .PONG && m.kind != .GRANT && m.kind != .DENY) || m.echo_ce != n.ce { return }
	// the stamp was taken between my echo time and now
	trip := n.clock - m.echo
	if trip > 8192 { return }
	slack := i32(trip >> 6) + 2
	lo := i32(m.stamp - n.clock) - slack
	hi := i32(m.stamp - m.echo) + slack
	// The lowest node number that can be heard is the root. It numbers clock waves; a node takes its time only
	// from the first neighbour that brings a newer wave, so two seniors that cannot hear each other never pull
	// it back and forth. A jump stops the node; every neighbour must see its new clock number and grant again.
	room := 2 * i32(r.guard) - 1
	mid := lo + (hi - lo) >> 1
	news := m.root < n.root || (m.root == n.root && i32(m.wave - n.wave) > 0)
	apart := lo > room || hi < -room
	if news { n.root, n.wave = m.root, m.wave }
	if news && (apart || (n.state != .ACTIVE && abs(mid) >= 2)) {
		n.clock += u32(mid)
		n.ce += 1
		n.cert, n.grants = 0, 0
		n.seq += 1
		n.state = .IDLE
		n.slot = CD_NONE
		n.beat_in = 1
		n.timer = max(n.timer, 24)
		return
	}
	if lo < -30000 || hi > 30000 { return }
	if (n.cert >> j) & 1 != 0 {
		a, b := max(lo, i32(n.lo[j])), min(hi, i32(n.hi[j]))
		if a <= b { lo, hi = a, b }
	}
	n.lo[j], n.hi[j] = i16(lo), i16(hi)
	n.cert |= 1 << j
}

@(private)
cd_deliver :: proc "contextless" (c: ^Conductor, r: Cd_Rule, m: Cd_Msg) {
	n := &c.node[m.to]
	j := uint(m.from)
	if n.state == .OFF || (n.nbrs >> j) & 1 == 0 { return }
	ce := n.ce
	cd_clock_news(n, r, m)
	if n.ce != ce { return }
	switch m.kind {
	case .PING:
		o := cd_make(n, int(m.to), int(j), .PONG)
		o.echo, o.echo_ce = m.stamp, m.ce
		cd_post(c, o)
	case .PONG:
	case .GRANT:
		if n.state == .PROPOSING && m.seq == n.seq {
			n.grants |= 1 << j
			if n.grants == n.nbrs { n.state = .ACTIVE; n.age = 0; n.held = 0 }
		}
	case .DENY:
		if n.state == .PROPOSING && m.seq == n.seq {
			n.nbr_slot[j] = m.slot // what the neighbour uses or wants
			n.state = .IDLE
			n.seq += 1
			n.grants = 0
			if n.age < 250 { n.age += 1 }
			n.timer = 1 + u16(rng_below(&c.rng, 32))
		}
	case .PROPOSE:
		if i32(m.seq - n.nbr_seq[j]) < 0 && n.nbr_seq[j] != 0 { return }
		n.nbr_seq[j] = m.seq
		n.nbr_slot[j] = CD_NONE // it stopped using its old slot before it asked
		clash := n.slot == m.slot && (n.state == .ACTIVE || n.state == .PROPOSING)
		if clash && n.state == .PROPOSING && (m.prio > n.age || (m.prio == n.age && m.from < m.to)) {
			n.state = .IDLE
			n.seq += 1
			n.grants = 0
			n.slot = CD_NONE
			n.timer = 1 + u16(rng_below(&c.rng, 32))
			clash = false
		}
		o := cd_make(n, int(m.to), int(j), .DENY if clash else .GRANT)
		o.seq, o.echo, o.echo_ce = m.seq, m.stamp, m.ce
		if !clash { n.nbr_slot[j] = m.slot }
		cd_post(c, o)
		if clash && n.state == .ACTIVE && m.prio >= 8 && n.held >= u16(r.tenure) {
			// the asker has been refused many times: give the slot up and wait two frames
			n.state = .IDLE
			n.seq += 1
			n.grants = 0
			n.slot = CD_NONE
			n.timer = u16(r.slots) << (r.slot_bits + 1)
		}
	}
}

cd_frame_mask :: #force_inline proc "contextless" (r: Cd_Rule) -> u32 { return u32(r.slots) << r.slot_bits - 1 }

// One tick for every node. gain[i] is how far hardware clock i moves this tick (1 when it keeps time).
cd_tick :: proc "contextless" (c: ^Conductor, r: Cd_Rule, gain: []u8) {
	c.t += 1
	for i in 0..<CD_N {
		n := &c.node[i]
		if n.state == .OFF { continue }
		n.clock += u32(gain[i])
		n.widen_in -= 1
		if n.widen_in == 0 {
			n.widen_in = 64
			for j in 0..<CD_N { if (n.cert >> uint(j)) & 1 != 0 {
				n.lo[j] -= 1
				n.hi[j] += 1
				if n.hi[j] > 31000 || n.lo[j] < -31000 { n.cert &= ~(1 << uint(j)) }
			}}
		}
		n.slew_in -= 1
		if n.slew_in == 0 {
			// the phase coupling: lean one tick towards the neighbours
			n.slew_in = 128
			pull: i32 = 0
			for j in 0..<CD_N { if (n.cert >> uint(j)) & 1 != 0 { pull += clamp((i32(n.lo[j]) + i32(n.hi[j])) >> 1, -64, 64) } }
			q := i16(1) if pull > 0 else i16(-1) if pull < 0 else 0
			n.clock += u32(i32(q))
			for j in 0..<CD_N { n.lo[j] -= q; n.hi[j] -= q }
		}
		if n.state == .ACTIVE && n.clock & cd_frame_mask(r) == 0 && n.held < 60000 { n.held += 1 }
	}
	x := &c.net
	for k := u32(0); k < x.count; {
		if x.msg[k].due > c.t { k += 1; continue }
		m := x.msg[k]
		x.count -= 1
		x.msg[k] = x.msg[x.count]
		cd_deliver(c, r, m)
	}
	for i in 0..<CD_N {
		n := &c.node[i]
		if n.state == .OFF { continue }
		n.beat_in -= 1
		if n.beat_in == 0 {
			n.beat_in = r.beat
			if int(n.root) == i { n.wave += 1 }
			for j in 0..<CD_N { if (n.nbrs >> uint(j)) & 1 != 0 { cd_post(c, cd_make(n, i, j, .PING)) } }
		}
		if n.timer > 0 { n.timer -= 1 }
		if n.timer > 0 || n.state == .ACTIVE { continue }
		if n.state == .IDLE {
			taken: u32 = 0
			for j in 0..<CD_N { if n.nbr_slot[j] != CD_NONE { taken |= 1 << n.nbr_slot[j] } }
			free := (u32(1) << r.slots - 1) & ~taken
			if free == 0 { free = u32(1) << r.slots - 1; if n.age < 250 { n.age += 1 } } // starving: ask anyway
			pick := rng_below(&c.rng, pop64(u64(free)))
			for _ in 0..<pick { free &= free - 1 }
			n.slot = u8(bit_len(free & (~free + 1)) - 1)
			n.state = .PROPOSING
			n.seq += 1
			n.grants = 0
		}
		if n.nbrs == n.grants { n.state = .ACTIVE; n.age = 0; n.held = 0; continue }
		n.timer = u16(r.resend)
		for j in 0..<CD_N { if ((n.nbrs & ~n.grants) >> uint(j)) & 1 != 0 { cd_post(c, cd_make(n, i, j, .PROPOSE)) } }
	}
}

// The commit check. True only when running now cannot overlap any neighbour.
cd_may_run :: proc "contextless" (c: ^Conductor, r: Cd_Rule, i: int) -> bool {
	n := &c.node[i]
	if n.state != .ACTIVE { return false }
	at := n.clock & (1 << r.slot_bits - 1)
	if (n.clock & cd_frame_mask(r)) >> r.slot_bits != u32(n.slot) { return false }
	if at < u32(r.guard) || at >= 1 << r.slot_bits - u32(r.guard) { return false }
	if n.cert & n.nbrs != n.nbrs || n.grants & n.nbrs != n.nbrs { return false }
	room := 2 * i16(r.guard) - 1
	for j in 0..<CD_N { if (n.nbrs >> uint(j)) & 1 != 0 && (n.lo[j] < -room || n.hi[j] > room) { return false } }
	return true
}
