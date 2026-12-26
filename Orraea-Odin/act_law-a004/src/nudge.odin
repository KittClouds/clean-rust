// Small moves of two laws together. Under noise two laws often settle a step apart from the truth, one up and one down:
// moving either alone makes the rest larger, so refitting one at a time stays there.
package act_law

MAX_VARIANTS :: 75

// The law and its near neighbours: edges up to two steps, slope and value one step. A new slope turns about the middle
// of the observations the law is on.
variants :: proc "contextless" (c: ^Ecology, a: Law_Atom, out: ^[MAX_VARIANTS]Law_Atom) -> (n: int) {
	lo_reach, hi_reach, m_reach, b_reach := i32(0), i32(0), i32(1), i32(1)
	switch a.grammar {
	case .C0_HALFSPACE: lo_reach = 2
	case .C1_INTERVAL: lo_reach, hi_reach, m_reach = 2, 2, 0
	case .C2_PARITY:
	case .C3_BILINEAR: lo_reach, b_reach = 2, 0
	}
	middle := i32(0)
	if a.grammar == .C0_HALFSPACE || a.grammar == .C2_PARITY {
		on := 0
		v := law_var(a)
		for i in c.ord[v][0][:c.n_ord[0]] {
			if _, yes := eval_law(a, c.obs[i]); yes {
				c.sx[on] = c.obs[i].x[v]
				on += 1
			}
		}
		if on > 0 {middle = c.sx[on >> 1]}
	}
	for dlo in -lo_reach ..= lo_reach {
		for dhi in -hi_reach ..= hi_reach {
			for dm in -m_reach ..= m_reach {
				for db in -b_reach ..= b_reach {
					lo, hi, m, b := i32(a.lo) + dlo, i32(a.hi) + dhi, i32(a.m) + dm, i32(a.b) + db - dm * middle
					if a.grammar == .C3_BILINEAR {b = i32(a.b)}
					if abs32(lo) > 127 || abs32(hi) > 127 || abs32(m) > (16 if a.grammar == .C3_BILINEAR else 32) || abs32(b) > 32000 {continue}
					if a.grammar == .C1_INTERVAL && lo >= hi {continue}
					v := a
					v.lo, v.hi, v.m, v.b = i8(lo), i8(hi), i8(m), i16(b)
					out[n] = v
					n += 1
				}
			}
		}
	}
	return
}

// The best move of one law alone, if it makes the residual smaller. A fit sees one half of the observations, this sees all.
nudge_one :: proc "contextless" (c: ^Ecology, k: int) -> bool {
	list: [MAX_VARIANTS]Law_Atom
	n := variants(c, c.active[k], &list)
	least, at := resid_l1(c), -1
	for v in 0 ..< n {
		sum := i64(0)
		for i in 0 ..< c.n {
			g, _ := eval_law(c.active[k], c.obs[i])
			h, _ := eval_law(list[v], c.obs[i])
			sum += i64(abs32(c.e[i] + g - h))
		}
		if sum < least {least, at = sum, v}
	}
	if at < 0 {return false}
	apply_law_transaction(c, c.active[k], -1)
	c.active[k] = list[at]
	apply_law_transaction(c, c.active[k], 1)
	return true
}

// The best move of laws j and k together, if it makes the residual smaller.
nudge_two :: proc "contextless" (c: ^Ecology, j, k: int) -> bool {
	va, vb: [MAX_VARIANTS]Law_Atom
	na, nb := variants(c, c.active[j], &va), variants(c, c.active[k], &vb)
	gb: [MAX_VARIANTS][CAP]i32
	for v in 0 ..< nb {
		for i in 0 ..< c.n {gb[v][i], _ = eval_law(vb[v], c.obs[i])}
	}
	rest: [CAP]i32
	for i in 0 ..< c.n {
		p, _ := eval_law(c.active[j], c.obs[i])
		q, _ := eval_law(c.active[k], c.obs[i])
		rest[i] = c.e[i] + p + q
	}
	least, bj, bk := resid_l1(c), -1, -1
	for u in 0 ..< na {
		part: [CAP]i32
		for i in 0 ..< c.n {
			g, _ := eval_law(va[u], c.obs[i])
			part[i] = rest[i] - g
		}
		for v in 0 ..< nb {
			sum := i32(0)
			for i in 0 ..< c.n {sum += abs(part[i] - gb[v][i])}
			if i64(sum) < least {least, bj, bk = i64(sum), u, v}
		}
	}
	if bj < 0 {return false}
	apply_law_transaction(c, c.active[j], -1)
	apply_law_transaction(c, c.active[k], -1)
	c.active[j], c.active[k] = va[bj], vb[bk]
	apply_law_transaction(c, c.active[j], 1)
	apply_law_transaction(c, c.active[k], 1)
	return true
}

NUDGE_ROUNDS :: 16

// Nudges until nothing moves. Under noise a neighbour of the truth often leaves a few units less than the truth, so all
// the moves together must save more than the mean residual of one observation. Otherwise nothing changes.
nudge :: proc "contextless" (c: ^Ecology) -> (changed: bool) {
	old, before := c.active, resid_l1(c)
	for _ in 0 ..< NUDGE_ROUNDS {
		moved := false
		if c.n_active == 1 {moved = nudge_one(c, 0)}
		for j in 0 ..< c.n_active {
			for k in j + 1 ..< c.n_active {moved |= nudge_two(c, j, k)}
		}
		if !moved {break}
		changed = true
	}
	if changed && ((before - resid_l1(c)) * i64(c.n) <= before || !all_earn(c)) {
		c.active = old
		rebuild(c)
		return false
	}
	return
}
