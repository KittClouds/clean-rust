package symphonia

// S03 DISCORD: repulsive phases, then the best half-turn split, then an optional one-flip polish. The answer is
// the best cut seen and is always approximate. work counts arc visits, the same unit the greedy control pays.

DISCORD_N :: 1024

Discord_Config :: struct {
	ticks:  int, // oscillator ticks per restart
	base:   u32, // CADENCE head-room
	pin:    i32, // S05 second-harmonic pin at the end of the ramp
	polish: bool,
}

Discord_Scratch :: struct {
	phase: [DISCORD_N]u8,
	freq, res, force: [DISCORD_N]i32,
	shift: [DISCORD_N]u8,
	side, best: [DISCORD_N]bool,
	order: [DISCORD_N]u16,
	gain: [DISCORD_N]i32,
}

Discord_Result :: struct { cut, work: i64, restarts: int, status: Status }

cut_value :: proc "contextless" (g: ^Graph, side: []bool) -> (c: i64) {
	for e in g.edges { if side[e.u] != side[e.v] { c += i64(e.w) } }
	return c
}

// Flips while a flip helps. Each scan pays its degree; stops at a local optimum or when work reaches budget.
cut_polish :: proc "contextless" (g: ^Graph, side: []bool, work: ^i64, budget: i64) -> (gained: i64) {
	idle := 0
	for i := 0; idle < g.n && work^ < budget; i = i + 1 if i + 1 < g.n else 0 {
		d: i32 = 0
		for a in g.start[i]..<g.start[i + 1] { d += i32(g.w[a]) if side[g.nbr[a]] == side[i] else -i32(g.w[a]) }
		work^ += i64(g.start[i + 1] - g.start[i])
		if d > 0 { side[i] = !side[i]; gained += i64(d); idle = 0 } else { idle += 1 }
	}
	return gained
}

// Tries every half-turn cut line through the phases: 2m arc visits for the crossings, m for the first cut.
@(private)
best_rotation :: proc "contextless" (g: ^Graph, s: ^Discord_Scratch, work: ^i64) -> (best: i64) {
	n := g.n
	count: [257]u32
	for p in s.phase[:n] { count[int(p & 127) + 1] += 1 }
	for i in 0..<128 { count[i + 1] += count[i] }
	for i in 0..<n { k := s.phase[i] & 127; s.order[count[k]] = u16(i); count[k] += 1 }
	for i in 0..<n { s.side[i] = s.phase[i] >= 128 }
	cut := cut_value(g, s.side[:n])
	work^ += i64(g.m)
	best = cut
	at := 0
	for idx in 0..<n {
		i := int(s.order[idx])
		for a in g.start[i]..<g.start[i + 1] { cut += i64(g.w[a]) if s.side[g.nbr[a]] == s.side[i] else -i64(g.w[a]) }
		s.side[i] = !s.side[i]
		if cut > best { best = cut; at = idx + 1 }
	}
	work^ += 2 * i64(g.m)
	for idx := n - 1; idx >= at; idx -= 1 { i := s.order[idx]; s.side[i] = !s.side[i] }
	return best
}

discord_solve :: proc "contextless" (g: ^Graph, c: Discord_Config, budget: i64, seed: u64, s: ^Discord_Scratch) -> (r: Discord_Result) {
	if g.n > DISCORD_N { r.status = .REFUSED_CAPACITY; return r }
	n := g.n
	rng := rng_make(seed)
	o := Osc(u8){phase = s.phase[:n], freq = s.freq[:n], res = s.res[:n], force = s.force[:n], shift = s.shift[:n], pin_m = 2, pin_k = c.pin}
	for i in 0..<n { s.freq[i] = 0; s.res[i] = 0; s.shift[i] = 0 }
	r.status = cadence_set(&o, g, .LOCAL_DEGREE, c.base)
	if r.status != .OK { return r }
	one := i64(2 * g.m) * i64(c.ticks) + 3 * i64(g.m)
	r.cut = min(i64)
	for r.restarts == 0 || r.work + one <= budget {
		if r.work + one > budget { r.status = .REFUSED_BUDGET; return r }
		for i in 0..<n { s.phase[i] = u8(rng_u64(&rng)); s.res[i] = 0 }
		// the pin ramps up in four equal stages so the split forms before it freezes
		stage := (c.ticks + 3) >> 2
		left, level := stage, u32(3)
		for _ in 0..<c.ticks {
			o.pin_k = c.pin >> level
			osc_sweep(&o, g, -1)
			left -= 1
			if left == 0 && level > 0 { level -= 1; left = stage }
		}
		r.work += i64(2 * g.m) * i64(c.ticks)
		cut := best_rotation(g, s, &r.work)
		if c.polish { cut += cut_polish(g, s.side[:n], &r.work, budget) }
		r.restarts += 1
		if cut > r.cut { r.cut = cut; copy(s.best[:n], s.side[:n]) }
	}
	return r
}
