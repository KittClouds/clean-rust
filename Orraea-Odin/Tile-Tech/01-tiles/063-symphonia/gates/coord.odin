package symphonia_gates

import sy "../src"

Cd_World :: struct {
	n: int,
	adj: [32]u32,
	loss, dup: u8,
	delay_lo, delay_hi: u8,
	offset: int,       // clocks start within 0..offset
	drift: bool,       // each clock gains or loses one tick in 256..1023
	cut_from, cut_to: int,
	churn: bool,       // edges and nodes come and go
}

Cd_Run :: struct {
	converged: int,  // first tick at which every node was active and stayed so for a frame, -1 never
	collisions: int, // node pairs running together
	ran: [32]int,
	msgs, lost, overflow: int,
	waits: int,      // longest gap between two runs of one node after convergence
	cut_runs, cut_collisions: int,
	recovered: int,  // ticks from reconnection until all may run again
	active_end: int,
	blind: int, // collisions there would have been without the clock-bound check
}

cd_world :: proc(n, num_, den: int, seed: u64) -> (w: Cd_World) {
	r := sy.rng_make(seed * 499 + 1)
	w.n = n
	for i in 0..<n { for j in 0..<i { if sy.rng_below(&r, den) < num_ { w.adj[i] |= 1 << uint(j); w.adj[j] |= 1 << uint(i) } } }
	w.delay_lo, w.delay_hi = 1, 3
	return w
}

cd_run :: proc(rule: sy.Cd_Rule, w: Cd_World, seed: u64, ticks: int) -> (o: Cd_Run) {
	w := w
	c := new(sy.Conductor, context.temp_allocator)
	assert(sy.cd_init(c, rule, seed) == .OK)
	r := sy.rng_make(seed * 13 + 101)
	c.net.loss, c.net.dup, c.net.delay_lo, c.net.delay_hi = w.loss, w.dup, w.delay_lo, w.delay_hi
	every: [32]int
	for i in 0..<w.n {
		assert(sy.cd_add(c, rule, i, u32(1_000_000 + sy.rng_below(&r, w.offset + 1))) == .OK)
		every[i] = (256 + sy.rng_below(&r, 768)) * (1 if sy.rng_below(&r, 2) == 0 else -1)
	}
	for i in 0..<w.n { for j in 0..<i { if (w.adj[i] >> uint(j)) & 1 != 0 { sy.cd_connect(c, i, j) } } }
	o.converged, o.recovered = -1, -1
	last: [32]int
	stable := 0
	gain: [32]u8
	frame := int(sy.cd_frame_mask(rule)) + 1
	recent: [32]int
	for t in 1..=ticks {
		for i in 0..<w.n { gain[i] = 1; if w.drift && t % abs(every[i]) == 0 { gain[i] = 2 if every[i] > 0 else 0 } }
		c.net.cut = 0x0000_FFFF >> 8 if t >= w.cut_from && t < w.cut_to else 0
		if w.churn && t % 1500 == 0 {
			i := sy.rng_below(&r, w.n)
			j := (i + 1 + sy.rng_below(&r, w.n - 1)) % w.n
			switch sy.rng_below(&r, 3) {
			case 0: if sy.cd_connect(c, i, j) == .OK { w.adj[i] |= 1 << uint(j); w.adj[j] |= 1 << uint(i) }
			case 1: sy.cd_disconnect(c, i, j); w.adj[i] &= ~(1 << uint(j)); w.adj[j] &= ~(1 << uint(i))
			case 2: // crash and restart with an unrelated clock
				sy.cd_remove(c, i)
				sy.cd_add(c, rule, i, u32(2_000_000 + sy.rng_below(&r, w.offset + 1)))
				for k in 0..<w.n { if (w.adj[i] >> uint(k)) & 1 != 0 { sy.cd_connect(c, i, k) } }
			}
		}
		sy.cd_tick(c, rule, gain[:])
		run, loose: u32 = 0, 0
		active := 0
		for i in 0..<w.n {
			if c.node[i].state == .ACTIVE { active += 1 }
			in_slot := c.node[i].clock & (1 << rule.slot_bits - 1)
			if c.node[i].state == .ACTIVE && (c.node[i].clock & sy.cd_frame_mask(rule)) >> rule.slot_bits == u32(c.node[i].slot) && in_slot >= u32(rule.guard) && in_slot < 1 << rule.slot_bits - u32(rule.guard) { loose |= 1 << uint(i) }
			if !sy.cd_may_run(c, rule, i) { continue }
			run |= 1 << uint(i)
			o.ran[i] += 1
			if o.converged >= 0 { o.waits = max(o.waits, t - max(last[i], o.converged)) }
			last[i] = t
		}
		hits := 0
		for i in 0..<w.n { if (run >> uint(i)) & 1 != 0 { hits += sy.pop64(u64(run & w.adj[i])) } }
		o.collisions += hits / 2
		for i in 0..<w.n { if (loose >> uint(i)) & 1 != 0 { o.blind += sy.pop64(u64(loose & w.adj[i] & (1 << uint(i) - 1))) } }
		if c.net.cut != 0 { o.cut_runs += sy.pop64(u64(run)); o.cut_collisions += hits / 2 }
		stable = stable + 1 if active == w.n else 0
		if stable == frame && o.converged < 0 { o.converged = t }
		for i in 0..<w.n { if (run >> uint(i)) & 1 != 0 { recent[i] = t } }
		if w.cut_to > 0 && t > w.cut_to && o.recovered < 0 {
			all := true
			for i in 0..<w.n { if recent[i] <= w.cut_to { all = false } }
			if all { o.recovered = t - w.cut_to }
		}
		o.active_end = active
	}
	o.msgs, o.lost, o.overflow = int(c.net.sent), int(c.net.lost), int(c.net.overflow)
	free_all(context.temp_allocator)
	return o
}

// Fairness in thousandths: smallest share over largest share.
fairness :: proc(ran: []int) -> int {
	lo, hi := max(int), 0
	for v in ran { lo = min(lo, v); hi = max(hi, v) }
	return 1000 * lo / hi if hi > 0 else 0
}

Control :: enum { GLOBAL_LOCK, TOKEN_RING, FIXED_SLOTS, CENTRAL_GREEDY, QUEUE_SERVER, UNCHECKED_COLOURING }

Control_Run :: struct { run_ticks, msgs, collisions: int, fair: int }

// Simple faithful models on perfect links with a one-way delay of 2 ticks. A run lasts as long as the guarded
// part of one of our slots.
control_run :: proc(k: Control, rule: sy.Cd_Rule, w: Cd_World, seed: u64, ticks: int) -> (o: Control_Run) {
	hold := 1 << rule.slot_bits - 2 * int(rule.guard)
	slot := 1 << rule.slot_bits
	ran: [32]int
	r := sy.rng_make(seed * 77 + 7)
	n := w.n
	D :: 2
	switch k {
	case .GLOBAL_LOCK, .TOKEN_RING:
		// the lock costs request, grant and release; the ring costs one hop
		gap := 2 * D if k == .GLOBAL_LOCK else D
		per := 3 if k == .GLOBAL_LOCK else 1
		i := 0
		for t := 0; t + hold <= ticks; t += hold + gap { ran[i] += hold; o.msgs += per; i = (i + 1) % n }
	case .FIXED_SLOTS:
		for t := 0; t + slot <= ticks; t += slot { ran[(t / slot) % n] += hold }
	case .CENTRAL_GREEDY:
		col: [32]int
		most := 0
		for i in 0..<n {
			used: u32 = 0
			for j in 0..<i { if (w.adj[i] >> uint(j)) & 1 != 0 { used |= 1 << uint(col[j]) } }
			for (used >> uint(col[i])) & 1 != 0 { col[i] += 1 }
			most = max(most, col[i] + 1)
		}
		o.msgs = 2 * n
		for t := 0; t + slot <= ticks; t += slot { for i in 0..<n { if col[i] == (t / slot) % most { ran[i] += hold } } }
	case .QUEUE_SERVER:
		// a server starts every waiting node that clashes with no running one, longest wait first
		until, since: [32]int
		for t in 0..<ticks {
			busy: u32 = 0
			for i in 0..<n { if until[i] > t { busy |= 1 << uint(i); ran[i] += 1 } }
			for {
				best := -1
				for i in 0..<n {
					if until[i] + 2 * D > t && until[i] > 0 || until[i] > t || w.adj[i] & busy != 0 { continue }
					if best < 0 || since[i] < since[best] { best = i }
				}
				if best < 0 { break }
				until[best] = t + 1 + hold
				since[best] = t
				busy |= 1 << uint(best)
				o.msgs += 3
			}
		}
	case .UNCHECKED_COLOURING:
		// the inherited rule: clashing nodes redraw at random; nothing stops a node running before it settles
		S := int(rule.slots)
		c: [32]int
		for i in 0..<n { c[i] = sy.rng_below(&r, S) }
		for t := 0; t + slot * S <= ticks; t += slot * S {
			next := c
			for i in 0..<n {
				bad, used := false, u32(0)
				for j in 0..<n { if (w.adj[i] >> uint(j)) & 1 != 0 { o.msgs += 1; used |= 1 << uint(c[j]); if c[j] == c[i] { bad = true; if j < i { o.collisions += hold } } } }
				ran[i] += hold
				free := ~used & (1 << uint(S) - 1)
				if bad && free != 0 && sy.rng_below(&r, 4) == 0 {
					for { x := sy.rng_below(&r, S); if (free >> uint(x)) & 1 != 0 { next[i] = x; break } }
				}
			}
			c = next
		}
	}
	for v in ran[:n] { o.run_ticks += v }
	o.fair = fairness(ran[:n])
	return o
}

tune_coord :: proc() -> (best: sy.Cd_Rule, rows: [dynamic][7]int) {
	top := min(int)
	for guard in ([?]u8{3, 4, 5, 6, 8}) { for resend in ([?]u8{12, 24}) { for beat in ([?]u8{16, 32, 64}) {
		r := sy.Cd_Rule{slots = 8, slot_bits = 5, guard = guard, resend = resend, beat = beat, tenure = 4}
		ran, hit, msgs := 0, 0, 0
		for s in 0..<6 {
			w := cd_world(24, 1, 8, TUNE_SEED + u64(s))
			w.offset, w.drift, w.loss, w.delay_hi = 16, true, 24, 5
			x := cd_run(r, w, TUNE_SEED + u64(s), 12000)
			for v in x.ran { ran += v }
			hit += x.collisions
			msgs += x.msgs
		}
		score := ran - msgs // one tick of running is worth one message
		append(&rows, [7]int{int(guard), int(resend), int(beat), ran, hit, msgs, score})
		if hit == 0 && score > top { top = score; best = r }
	}}}
	return best, rows
}
