package symphonia

// S08 LYAPUNOV: V(d) is the exact discrete integral of the triangle wave, doubled: V(d+1) - V(d) equals
// tri(d) + tri(d+1) for every d. Energy of a phase vector is the weighted sum of V over the edges.

potential8 :: #force_inline proc "contextless" (d: u8) -> i64 {
	a := i64(d)
	if a > 128 { a = 256 - a }
	if a <= 64 { return a * a }
	return 8192 - (128 - a) * (128 - a)
}

energy_total :: proc "contextless" (g: ^Graph, phase: []u8) -> (e: i64) {
	for x in g.edges { e += i64(x.w) * potential8(phase[x.u] - phase[x.v]) }
	return e
}

// Exact change if node i alone moves to phase p.
energy_delta :: proc "contextless" (g: ^Graph, phase: []u8, i: int, p: u8) -> (d: i64) {
	for a in g.start[i]..<g.start[i + 1] {
		q := phase[g.nbr[a]]
		d += i64(g.w[a]) * (potential8(p - q) - potential8(phase[i] - q))
	}
	return d
}

// Local proposal: step along the coupling force, halving until the energy drops. Returns the phase and its
// exact change; no improving step gives the old phase and 0. evals counts neighbour visits.
energy_propose :: proc "contextless" (g: ^Graph, phase: []u8, i: int, shift: u32, evals: ^i64) -> (p: u8, d: i64) {
	f: i32 = 0
	for a in g.start[i]..<g.start[i + 1] { f += i32(g.w[a]) * tri8(phase[g.nbr[a]] - phase[i]) }
	deg := i64(g.start[i + 1] - g.start[i])
	evals^ += deg
	if f == 0 { return phase[i], 0 }
	step := round_shift(f, shift)
	if step == 0 { step = 1 if f > 0 else -1 }
	step = clamp(step, -64, 64)
	for step != 0 {
		p = phase[i] + u8(step)
		d = energy_delta(g, phase, i, p)
		evals^ += deg
		if d < 0 { return p, d }
		step = i32(abs(step) >> 1) * (1 if step > 0 else -1)
	}
	return phase[i], 0
}

Descent :: struct { energy: i64, commits, sweeps, plateaus, violations: int, evals: i64 }

// Sequential strict descent until a whole sweep changes nothing or the sweep budget ends. plateau > 0 lets that
// many equal-energy unit moves through in total.
energy_descend :: proc "contextless" (g: ^Graph, phase: []u8, shifts: []u8, max_sweeps, plateau: int) -> (r: Descent) {
	r.energy = energy_total(g, phase)
	left := plateau
	for r.sweeps < max_sweeps {
		r.sweeps += 1
		moved := false
		for i in 0..<g.n {
			p, d := energy_propose(g, phase, i, u32(shifts[i]), &r.evals)
			if d == 0 && left > 0 {
				q := phase[i] + 1
				if energy_delta(g, phase, i, q) == 0 { phase[i] = q; left -= 1; r.plateaus += 1; moved = true }
				continue
			}
			if d < 0 { phase[i] = p; r.energy += d; r.commits += 1; moved = true }
		}
		if !moved { break }
	}
	return r
}

// Commits simultaneous moves only when no two moved nodes share an edge; then the total change is exactly the
// sum of the local ones. Checks everything before it writes anything.
energy_commit_batch :: proc "contextless" (g: ^Graph, phase: []u8, nodes: []u16, to: []u8, mark: []bool) -> (d: i64, status: Status) {
	if len(nodes) != len(to) || len(mark) < g.n { return 0, .REFUSED_INPUT }
	for i in nodes { if int(i) >= g.n { return 0, .REFUSED_INPUT } }
	for i in nodes {
		if mark[i] { status = .REFUSED_INPUT }
		mark[i] = true
	}
	if status == .OK {
		outer: for i in nodes {
			for a in g.start[i]..<g.start[int(i) + 1] { if mark[g.nbr[a]] { status = .REFUSED_UNSAFE; break outer } }
		}
	}
	for i in nodes { mark[i] = false }
	if status != .OK { return 0, status }
	for i, k in nodes { d += energy_delta(g, phase, int(i), to[k]) }
	for i, k in nodes { phase[i] = to[k] }
	return d, .OK
}
