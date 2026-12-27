// Five published ideas about microtubules, on the same tube, each with the thing repaired that made it wobble.
package toobgel

// ---- Memory in several copies ----
// Every copy loses a set bit with `loss` percent and gains one with `gain` percent. A bit is read as set when `need` of n copies have it. Which need is
// best follows from the chances alone. Returned: chances of a wrong bit in units of 1 / (2 * 100^n).
wrong_bit :: proc "contextless" (loss, gain, n, need: int) -> u128 {
	at_least :: proc "contextless" (p, n, need: int) -> (sum: u128) { // out of 100^n
		for mask in 0 ..< 1 << uint(n) {
			c, way := 0, u128(1)
			for i in 0 ..< n { if mask >> uint(i) & 1 != 0 { c += 1; way *= u128(p) } else { way *= u128(100 - p) } }
			if c >= need { sum += way }
		}
		return
	}
	all := u128(1)
	for _ in 0 ..< n { all *= 100 }
	return all - at_least(100 - loss, n, need) + at_least(gain, n, need)
}
best_need :: proc "contextless" (loss, gain, n: int) -> (need: int) {
	need = 1
	for k in 2 ..= n { if wrong_bit(loss, gain, n, k) < wrong_bit(loss, gain, n, need) { need = k } }
	return
}
recall :: proc "contextless" (copies: []u8, need: int) -> (v: u8) {
	for b in 0 ..< uint(8) { c := 0; for x in copies { c += int(x >> b & 1) }; if c >= need { v |= 1 << b } }
	return
}

// ---- The condensate ----
// Eight modes. Whoever is passed on or lost is counted, and the part that is too small to pass on waits in `rest` until it is enough. So nothing is
// rounded away and pumped = still there + lost, at every tick.
Choir :: struct {
	e:            [8]i64,
	rest, leak:   [8]i64,
	pumped, lost: i64,
}
choir :: proc "contextless" () -> Choir { return {e = 16, pumped = 128} }
sing :: proc "contextless" (c: ^Choir, pump: i64) {
	c.e += pump // the same for every mode
	c.pumped += 8 * pump
	for k in 1 ..< 8 {
		c.rest[k] += c.e[0] * c.e[k]
		x := min(c.rest[k] >> 10, c.e[k])
		c.rest[k] = c.rest[k] - x << 10 if x < c.e[k] else 0
		c.e[0] += x
		c.e[k] -= x
	}
	for k in 0 ..< 8 {
		part := uint(3) if k == 0 else 2
		c.leak[k] += c.e[k]
		x := c.leak[k] >> part
		c.leak[k] -= x << part
		c.e[k] -= x
		c.lost += x
	}
}

// ---- Light in sixteen dipoles ----
// Only the sum of all sixteen shines. A pattern with sum nought keeps its light, and there are fifteen of them: a shutter. Turning the sign of the
// dipoles in the right pattern makes exactly that one shine.
glow :: proc "contextless" (pattern, turned: int, hit: u16 = 0) -> (bright, kept: int) { // bright + kept = 256. hit: dipoles that have lost their phase
	sum, n := 0, 0
	for i in 0 ..< 16 {
		if hit >> uint(i) & 1 != 0 { n += 1; continue }
		odd := 0
		for b in 0 ..< uint(4) { odd ~= (i & (pattern ~ turned)) >> b & 1 }
		sum += 1 - 2 * odd
	}
	return sum * sum + n, 256 - sum * sum - n
}

// ---- The state that sits at the seam ----
// A ring with an odd number of sites, any bonds but nought, and a quarter turn at the seam always has a state without energy.
seam_state :: proc "contextless" (bond: []u64, seam: u64, psi: []Number) {
	n := len(bond) + 1
	x := ONE
	psi[0] = x
	for j := 1; j + 1 < n; j += 2 { x = times(x, {mul61(PRIME - bond[j - 1], one_over({bond[j], 0})[0]), 0}); psi[j + 1] = x } // even sites
	// across the seam: bond[0] * psi[1] + (i * seam or its mirror) * psi[n-1] = 0
	x = times(times({0, PRIME - seam}, psi[n - 1]), {PRIME - 1, 0})
	x = times(x, one_over({bond[0], 0}))
	psi[1] = x
	for j := 2; j + 1 < n; j += 2 { x = times(x, {mul61(PRIME - bond[j - 1], one_over({bond[j], 0})[0]), 0}); psi[j + 1] = x }
}
// The energy operator on psi. Nought everywhere for the state above.
apply_ring :: proc "contextless" (bond: []u64, seam: Number, psi, out: []Number) {
	n := len(psi)
	for j in 0 ..< n {
		up := times({bond[j], 0}, psi[j + 1]) if j + 1 < n else times(seam, psi[0])
		down := times({bond[j - 1], 0}, psi[j - 1]) if j > 0 else times(bar(seam), psi[n - 1])
		out[j] = plus(up, down)
	}
}
