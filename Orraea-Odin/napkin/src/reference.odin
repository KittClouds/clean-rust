package napkin

import "core:math/bits"

Tally :: struct {
	good:      u32, // solved, healed, or for the liar: the tracker is wrong
	covered:   u32,
	uncovered: u32, // solved although nothing covers it
	digest:    u32,
	worlds:    u32,
}

fmix :: #force_inline proc "contextless" (v: u64) -> u64 {
	z := v
	z = (z ~ (z >> 30)) * 0xBF58476D1CE4E5B9
	z = (z ~ (z >> 27)) * 0x94D049BB133111EB
	return z ~ (z >> 31)
}

SALT :: u64(0x4E41504B494E3031) // "NAPKIN01"

@(private)
next :: #force_inline proc "contextless" (s: ^u64) -> u64 { s^ += 0x9E3779B97F4A7C15; return fmix(s^) }
@(private)
below :: #force_inline proc "contextless" (s: ^u64, n: u32) -> u32 { return u32((next(s) >> 32) * u64(n) >> 32) }
@(private)
other :: proc "contextless" (s: ^u64, n: u32, taken: u32) -> u32 { for { l := below(s, n); if taken >> l & 1 == 0 { return l } } }
@(private)
noise :: proc "contextless" (s: ^u64, level: u32) -> u64 {
	switch level {
	case 1:
		a := next(s); b := next(s); c := next(s)
		return a & b & c
	case 2:
		a := next(s); b := next(s)
		return a & b
	case 3:
		a := next(s); b := next(s); c := next(s)
		return a & (b | c)
	}
	return 0
}

// One world of a cell. `id` is the number of the cell in the whole sweep.
play :: proc "contextless" (c: Cell, id, world: u32, t: ^Tally) {
	s := fmix((u64(id) << 32 | u64(world)) + SALT)
	good, covered: bool
	extra: u32
	switch c.game {
	case .WIRING:
		good, covered, extra = wiring(c, &s)
	case .ECHO:
		good, covered, extra = echo(c, &s)
	case .HEAL:
		good, extra = mend(c, &s)
	case .LIAR:
		good, extra = liar(c, &s)
	}
	t.good += u32(good)
	t.covered += u32(covered)
	t.uncovered += u32(good && !covered && (c.game == .WIRING || c.game == .ECHO))
	t.digest += u32(fmix(u64(world) << 32 | u64(extra << 1 | u32(good))))
	t.worlds += 1
}

@(private)
wiring :: proc "contextless" (c: Cell, s: ^u64) -> (solved, covered: bool, extra: u32) {
	size, m := c.f[0], c.f[2] + 2
	v, k, n := LANES[size], SEES[size], SAMPLE_WORDS[c.f[5]]
	units := wire(size, c.f[1])
	if c.f[1] == 2 { for u in 0 ..< UNITS[size] { for _ in 0 ..< k { units[u] |= 1 << other(s, v, units[u]) } } }
	lanes, want: u32
	for _ in 0 ..< m { lanes |= 1 << other(s, v, lanes) }
	for l in 0 ..< v { if lanes >> l & 1 != 0 { want |= 1 << (2 * l + below(s, 2)) } }
	x: [26][8]u64
	y: [8]u64
	for w in 0 ..< n {
		both, either := ~u64(0), u64(0)
		for ch in 0 ..< 2 * v { x[ch][w] = next(s); if want >> ch & 1 != 0 { both &= x[ch][w]; either ~= x[ch][w] } }
		y[w] = (both if c.f[3] == 1 else either) ~ noise(s, c.f[4])
	}
	right := u32(0x96 if m == 3 else 0x6) if c.f[3] == 0 else u32(0x80 if m == 3 else 0x8)
	best, chosen, table: u32
	for unit in units[:UNITS[size]] {
		covered ||= unit & lanes == lanes
		for sub in u32(1) ..< 1 << v { // lanes of this group; in the order of their numbers
			if sub & ~unit != 0 || bits.count_ones(sub) != m { continue }
			for code in 0 ..< u32(1) << m {
				ch: [3]u32
				i := u32(0)
				for l in 0 ..< v { if sub >> l & 1 != 0 { ch[i] = 2 * l + (code >> i & 1); i += 1 } }
				score, tab: u32
				for cell in 0 ..< u32(1) << m {
					all, ones: u32
					for w in 0 ..< n {
						a := ~u64(0)
						for j in 0 ..< m { a &= x[ch[j]][w] if cell >> j & 1 != 0 else ~x[ch[j]][w] }
						all += u32(bits.count_ones(a))
						ones += u32(bits.count_ones(a & y[w]))
					}
					score += max(ones, all - ones)
					tab |= u32(2 * ones > all) << cell
				}
				if score > best { best = score; table = tab; chosen = 0; for j in 0 ..< m { chosen |= 1 << ch[j] } }
			}
		}
	}
	return chosen == want && table == right, covered, best << 8 ~ chosen
}

@(private)
echo :: proc "contextless" (c: Cell, s: ^u64) -> (solved, covered: bool, extra: u32) {
	v, n := CYCLE[c.f[0]], SAMPLE_WORDS[c.f[4]]
	lag := 1 + below(s, v - 1)
	agree: [21]u32
	for _ in 0 ..< n {
		x: [21]u64
		for &w in x[:v] { w = next(s) }
		y := x[0] ~ x[lag] ~ noise(s, c.f[3])
		for l in 1 ..< v { agree[l] += u32(64 - bits.count_ones(x[0] ~ x[l] ~ y)) }
	}
	best, found: u32
	for i in 0 ..< STEPS[c.f[0]] {
		for j in 0 ..< STEPS[c.f[0]] {
			a, b := i, j
			if c.f[1] == 0 { a, b = RULER[c.f[0]][i], RULER[c.f[0]][j] }
			if a == b || (c.f[2] == 1 && b < a) { continue }
			l := (b + v - a) % v
			covered ||= l == lag
			if agree[l] > best { best = agree[l]; found = l }
		}
	}
	return found == lag, covered, best << 8 ~ found
}

GONE :: ~u32(0)

@(private)
mend :: proc "contextless" (c: Cell, s: ^u64) -> (whole: bool, steps: u32) {
	POINT := [7]u32{1, 2, 4, 3, 6, 7, 5} // place i, i + 1 and i + 3 add up to nothing
	size := u32(1) << BITS[c.f[1]]
	m: [3]u32
	for &x in m { x = u32(next(s)) & (size - 1) }
	true_, now: [7]u32
	for i in 0 ..< 7 { if c.f[0] == 0 { for x, b in m { if POINT[i] >> uint(b) & 1 != 0 { true_[i] ~= x } } } else { true_[i] = m[i % 3] } }
	now = true_
	hurt: u32
	for _ in 0 ..< c.f[2] { p := other(s, 7, hurt); hurt |= 1 << p; now[p] = GONE }
	for _ in 0 ..< min(c.f[3], 7 - c.f[2]) { p := other(s, 7, hurt); hurt |= 1 << p; now[p] ~= 1 + below(s, size - 1) }
	for steps < 12 {
		was := now
		for i in 0 ..< 7 {
			vote: [4]u32
			n := 0
			if was[i] != GONE { vote[0] = was[i]; n = 1 }
			if c.f[0] == 0 {
				for off in ([3][2]int{{1, 3}, {6, 2}, {4, 5}}) { // the lines through i that start at i, i - 1 and i - 3
					a, b := was[(i + off[0]) % 7], was[(i + off[1]) % 7]
					if a != GONE && b != GONE { vote[n] = a ~ b; n += 1 }
				}
			} else {
				for j in 0 ..< 7 { if j != i && j % 3 == i % 3 && was[j] != GONE { vote[n] = was[j]; n += 1 } }
			}
			most, first, own: int
			for a, p in vote[:n] { k := 0; for b in vote[:n] { k += int(a == b) }; if p == 0 { own = k }; if k > most { most = k; first = p } }
			tie := false
			for a in vote[:n] { k := 0; for b in vote[:n] { k += int(a == b) }; tie ||= k == most && a != vote[first] }
			if n > 0 && !tie && !(was[i] != GONE && own == most) { now[i] = vote[first] }
		}
		if now == was { break }
		steps += 1
	}
	return now == true_, steps
}

@(private)
liar :: proc "contextless" (c: Cell, s: ^u64) -> (wrong: bool, extra: u32) {
	Signs :: [4]u32
	size := u32(8) << c.f[0]
	walsh :: proc "contextless" (k, size: u32) -> (w: Signs) {
		for i in 0 ..< size { w[i >> 5] |= u32(bits.count_ones(i & k) & 1) << (i & 31) }
		return
	}
	a, b := below(s, size), 1 + below(s, size - 1)
	d := b
	for d == b { d = 1 + below(s, size - 1) }
	seen := walsh(a, size)
	key := a
	if c.f[1] == 0 {
		x, y := walsh(b, size), walsh(d, size)
		for &w, i in seen { w ~= x[i] & y[i] }
		switch below(s, 3 + (1 - c.f[2])) {
		case 1:
			key = a ~ b
		case 2:
			key = a ~ d
		case 3:
			key = a ~ b ~ d // sent with all signs turned
		}
	} else {
		if c.f[2] == 0 && below(s, 2) == 1 { for i in 0 ..< size { seen[i >> 5] ~= 1 << (i & 31) } }
		done: Signs
		for _ in 0 ..< size / 4 {
			for {
				p := below(s, size)
				if done[p >> 5] >> (p & 31) & 1 != 0 { continue }
				done[p >> 5] |= 1 << (p & 31)
				seen[p >> 5] ~= 1 << (p & 31)
				break
			}
		}
	}
	best, found, ties := ~u32(0), u32(0), u32(0)
	for k in 0 ..< size {
		w := walsh(k, size)
		far: u32
		for x, i in w { far += u32(bits.count_ones(x ~ seen[i])) }
		for turned in u32(0) ..< 2 - c.f[2] {
			f := far if turned == 0 else size - far
			if f < best { best = f; found = k; ties = 1 } else if f == best { ties += 1; if below(s, ties) == 0 { found = k } }
		}
	}
	return found != key, best << 8 ~ found
}
