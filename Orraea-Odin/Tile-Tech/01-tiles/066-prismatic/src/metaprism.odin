package prismatic

// O09 METAPRISM. Deterministic machines with outputs, compared through their product.

M_STATES :: 64
M_INPUTS :: 8
UNSET    :: u8(255)

Machine :: struct {
	states, inputs: u8,
	pad:  [6]u8,
	next: [M_INPUTS][M_STATES]u8,
	out:  [M_INPUTS][M_STATES]u8, // outputs below 255
	toll: [M_INPUTS][M_STATES]u8, // resource used
}

machine_valid :: proc "contextless" (m: ^Machine) -> bool {
	if m.states == 0 || m.states > M_STATES || m.inputs == 0 || m.inputs > M_INPUTS { return false }
	for u in 0..<m.inputs { for s in 0..<m.states { if m.next[u][s] >= m.states { return false } } }
	return true
}

Compare :: struct {
	seen:  [M_STATES]u64,  // visited pairs: the certificate when the machines agree
	from:  [M_STATES * M_STATES]u16,
	by:    [M_STATES * M_STATES]u8,
	queue: [M_STATES * M_STATES]u16,
	dist:  [M_STATES * M_STATES]u32,
	place: [M_STATES * M_STATES]u16, // heap position + 1
	path:  [M_STATES * M_STATES]u8,
}

Separation :: struct {
	outcome: Outcome, // RESOLVED: proven equivalent; AMBIGUOUS: told apart by path[:length]; BUDGET_EXHAUSTED: unknown
	a, b:    u8,      // the start pair the path works on
	length:  int,
	cost:    int,
	work:    int,
}

@(private)
trace_back :: proc "contextless" (c: ^Compare, last: int, u: int, r: ^Separation) {
	n := 1
	for v := last; int(c.from[v]) != v; v = int(c.from[v]) { n += 1 }
	r.length = n
	c.path[n - 1] = u8(u)
	v := last
	for k := n - 2; k >= 0; k -= 1 { c.path[k] = c.by[v]; v = int(c.from[v]) }
	r.a, r.b = u8(v >> 6), u8(v & 63)
}

// Any start in ia against any start in ib, fewest steps first. Reaching a missing table entry counts as a
// difference, because nothing is known beyond it.
separate :: proc "contextless" (x, y: ^Machine, ia, ib: u64, c: ^Compare, budget: int) -> (r: Separation) {
	if x.inputs != y.inputs || ia & ~ones(int(x.states)) != 0 || ib & ~ones(int(y.states)) != 0 { r.outcome = .UNSUPPORTED; return }
	if ia == 0 || ib == 0 { r.outcome = .INCONSISTENT; return }
	for &w in c.seen { w = 0 }
	head, tail := 0, 0
	for p := ia; p != 0; p &= p - 1 { for q := ib; q != 0; q &= q - 1 {
		v := low(p) << 6 | low(q)
		c.seen[v >> 6] |= bit(v & 63)
		c.from[v] = u16(v)
		c.queue[tail] = u16(v)
		tail += 1
	} }
	for head < tail {
		v := int(c.queue[head])
		head += 1
		for u in 0..<int(x.inputs) {
			r.work += 1
			s, t := v >> 6, v & 63
			if x.out[u][s] != y.out[u][t] || x.next[u][s] == UNSET || y.next[u][t] == UNSET { r.outcome = .AMBIGUOUS; trace_back(c, v, u, &r); r.cost = r.length; return }
			z := int(x.next[u][s]) << 6 | int(y.next[u][t])
			if (c.seen[z >> 6] >> uint(z & 63)) & 1 != 0 { continue }
			c.seen[z >> 6] |= bit(z & 63)
			c.from[z], c.by[z] = u16(v), u8(u)
			c.queue[tail] = u16(z)
			tail += 1
		}
		if r.work > budget { r.outcome = .BUDGET_EXHAUSTED; return }
	}
	return
}

// Rechecks an equivalence certificate: starts inside, outputs equal, no way out.
separate_verify :: proc "contextless" (x, y: ^Machine, ia, ib: u64, seen: ^[M_STATES]u64) -> bool {
	for p := ia; p != 0; p &= p - 1 { if seen[low(p)] & ib != ib { return false } }
	for s in 0..<int(x.states) { for q := seen[s]; q != 0; q &= q - 1 { t := low(q); for u in 0..<x.inputs {
		if x.out[u][s] != y.out[u][t] || x.next[u][s] == UNSET || y.next[u][t] == UNSET || (seen[x.next[u][s]] >> y.next[u][t]) & 1 == 0 { return false }
	} } }
	return true
}

// Cheapest separating input sequence when inputs have prices.
separate_weighted :: proc "contextless" (x, y: ^Machine, ia, ib: u64, price: []u32, c: ^Compare, budget: int) -> (r: Separation) {
	if x.inputs != y.inputs || len(price) < int(x.inputs) || ia & ~ones(int(x.states)) != 0 || ib & ~ones(int(y.states)) != 0 { r.outcome = .UNSUPPORTED; return }
	if ia == 0 || ib == 0 { r.outcome = .INCONSISTENT; return }
	for &w in c.seen { w = 0 }
	for i in 0..<M_STATES * M_STATES { c.dist[i] = FAR; c.place[i] = 0 }
	n := 0
	up :: #force_inline proc "contextless" (c: ^Compare, from: int) {
		i := from
		v := c.queue[i]
		for i > 0 { j := (i - 1) >> 1; if c.dist[c.queue[j]] <= c.dist[v] { break }; c.queue[i] = c.queue[j]; c.place[c.queue[i]] = u16(i + 1); i = j }
		c.queue[i] = v
		c.place[v] = u16(i + 1)
	}
	for p := ia; p != 0; p &= p - 1 { for q := ib; q != 0; q &= q - 1 { v := low(p) << 6 | low(q); c.dist[v] = 0; c.from[v] = u16(v); c.queue[n] = u16(v); n += 1; up(c, n - 1) } }
	best, last, by := FAR, 0, 0
	for n > 0 {
		v := int(c.queue[0])
		if c.dist[v] >= best { break }
		c.seen[v >> 6] |= bit(v & 63)
		n -= 1
		if n > 0 { // sift the last one down
			w := c.queue[n]
			i := 0
			for { j := 2 * i + 1; if j >= n { break }; if j + 1 < n && c.dist[c.queue[j + 1]] < c.dist[c.queue[j]] { j += 1 }; if c.dist[c.queue[j]] >= c.dist[w] { break }; c.queue[i] = c.queue[j]; c.place[c.queue[i]] = u16(i + 1); i = j }
			c.queue[i] = w
			c.place[w] = u16(i + 1)
		}
		for u in 0..<int(x.inputs) {
			r.work += 1
			s, t := v >> 6, v & 63
			d := c.dist[v] + min(price[u], 1 << 16)
			if x.out[u][s] != y.out[u][t] || x.next[u][s] == UNSET || y.next[u][t] == UNSET { if d < best { best, last, by = d, v, u }; continue }
			z := int(x.next[u][s]) << 6 | int(y.next[u][t])
			if (c.seen[z >> 6] >> uint(z & 63)) & 1 != 0 || c.dist[z] <= d { continue }
			fresh := c.dist[z] == FAR
			c.dist[z], c.from[z], c.by[z] = d, u16(v), u8(u)
			if fresh { c.queue[n] = u16(z); n += 1; up(c, n - 1) } else { up(c, int(c.place[z]) - 1) }
		}
		if r.work > budget { r.outcome = .BUDGET_EXHAUSTED; return }
	}
	if best == FAR { return }
	r.outcome = .AMBIGUOUS
	trace_back(c, last, by, &r)
	r.cost = int(best)
	return
}

// Behaviour classes of both machines together: x's states first, then y's. Equal class = equivalent for good.
Classes :: struct { of: [2 * M_STATES]u8, count: int, rounds: int, work: int }

@(private)
side :: #force_inline proc "contextless" (x, y: ^Machine, c: ^Classes, nx, u, i: int) -> (out, class: u8) {
	if i < nx { return x.out[u][i], c.of[x.next[u][i]] }
	return y.out[u][i - nx], c.of[nx + int(y.next[u][i - nx])]
}

refine :: proc "contextless" (x, y: ^Machine, c: ^Classes) -> bool {
	if x.inputs != y.inputs || !machine_valid(x) || !machine_valid(y) { return false }
	nx, n := int(x.states), int(x.states) + int(y.states)
	c^ = {count = 1}
	for {
		c.rounds += 1
		next: [2 * M_STATES]u8
		lead: [2 * M_STATES]u8
		k := 0
		for i in 0..<n {
			found := -1
			for j in 0..<k {
				l := int(lead[j])
				c.work += 1
				if c.of[l] != c.of[i] { continue }
				same := true
				for u in 0..<x.inputs {
					oi, ti := side(x, y, c, nx, int(u), i)
					ol, tl := side(x, y, c, nx, int(u), l)
					if oi != ol || ti != tl { same = false; break }
				}
				if same { found = j; break }
			}
			if found < 0 { found = k; lead[k] = u8(i); k += 1 }
			next[i] = u8(found)
		}
		done := k == c.count
		c.of, c.count = next, k
		if done { return true }
	}
}

// Every input word up to `depth`, shortest first. Finding nothing proves nothing unless depth >= |x| + |y| - 1.
separate_words :: proc "contextless" (x, y: ^Machine, a, b: u8, depth: int, path: []u8, budget: int) -> (r: Separation) {
	if x.inputs != y.inputs || depth > len(path) || !machine_valid(x) || !machine_valid(y) { r.outcome = .UNSUPPORTED; return }
	r.a, r.b = a, b
	for n in 1..=depth {
		for &p in path[:n] { p = 0 }
		for {
			s, t := a, b
			for u in path[:n] {
				r.work += 1
				if x.out[u][s] != y.out[u][t] { r.outcome, r.length, r.cost = .AMBIGUOUS, n, n; return }
				s, t = x.next[u][s], y.next[u][t]
			}
			if r.work > budget { r.outcome = .BUDGET_EXHAUSTED; return }
			i := n - 1
			for i >= 0 { path[i] += 1; if path[i] < x.inputs { break }; path[i] = 0; i -= 1 }
			if i < 0 { break }
		}
	}
	r.outcome = .RESOLVED if depth >= int(x.states) + int(y.states) - 1 else .BUDGET_EXHAUSTED
	return
}

machine_replay :: proc "contextless" (x, y: ^Machine, a, b: u8, path: []u8) -> bool { // true when the last output differs
	s, t := a, b
	for u, i in path {
		if x.out[u][s] != y.out[u][t] { return i == len(path) - 1 }
		if x.next[u][s] == UNSET || y.next[u][t] == UNSET { return i == len(path) - 1 }
		s, t = x.next[u][s], y.next[u][t]
	}
	return false
}
