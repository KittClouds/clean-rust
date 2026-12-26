// Two laws at once. A law fitted while a second one acts on the same observations comes out bent, and refitting one at a
// time does not get out of that. So: look where the second would be silent, fit the first there, then the second to the rest.
package act_law

MAX_STARTS :: 64

Start :: struct {
	atom:         Law_Atom,
	left, before: i64, // residual L1 inside the scope it was found in, after and before the law
}

Starts :: struct {
	list: [MAX_STARTS]Start,
	n:    int,
}

// What the active laws leave, from the observations.
rebuild :: proc "contextless" (c: ^Ecology) {
	for i in 0 ..< c.n {
		c.e[i] = c.obs[i].y
		for k in 0 ..< c.n_active {
			g, _ := eval_law(c.active[k], c.obs[i])
			c.e[i] -= g
		}
	}
}

put_on :: proc "contextless" (c: ^Ecology, a: Law_Atom) {
	c.active[c.n_active] = a
	c.n_active += 1
	apply_law_transaction(c, a, 1)
}

take_off :: proc "contextless" (c: ^Ecology, k: int) {
	a := c.active[k]
	drop(&c.active, &c.n_active, k)
	apply_law_transaction(c, a, -1)
}

cleaner :: proc "contextless" (a, b: Start) -> bool {return a.left * b.before < b.left * a.before}

// The best law inside one scope, and what it leaves there.
best_in_scope :: proc "contextless" (c: ^Ecology, scope: Scope) -> (st: Start, found: bool) {
	set_scope(c, scope)
	b := propose_analytic(c)
	if !b.found {return}
	st.atom = b.atom
	for h in 0 ..< 2 {
		for i in c.ord[0][h][:c.n_ord[h]] {
			g, _ := eval_law(b.atom, c.obs[i])
			st.before += i64(abs32(c.e[i]))
			st.left += i64(abs32(c.e[i] - g))
		}
	}
	return st, true
}

// The list is kept by the share a law leaves in its scope, smallest first, each law once.
add_start :: proc "contextless" (s: ^Starts, st: Start) {
	for k in 0 ..< s.n {
		if s.list[k].atom != st.atom {continue}
		if !cleaner(st, s.list[k]) {return}
		for j in k ..< s.n - 1 {s.list[j] = s.list[j + 1]}
		s.n -= 1
		break
	}
	if s.n == MAX_STARTS {
		if !cleaner(st, s.list[s.n - 1]) {return}
		s.n -= 1
	}
	j := s.n
	for j > 0 && cleaner(st, s.list[j - 1]) {
		s.list[j] = s.list[j - 1]
		j -= 1
	}
	s.list[j] = st
	s.n += 1
}

// Scopes: everywhere, each side of each threshold of each variable, each half of each context parity.
N_SCOPES :: 1 + 2 * 2 * 29 + 15 * 2

scope_at :: proc "contextless" (i: int) -> Scope {
	if i == 0 {return EVERYWHERE}
	if i <= 116 {
		q, v, dir := i - 1, 0, 0
		if q >= 58 {q, v = q - 58, 1}
		if q >= 29 {q, dir = q - 29, 1}
		return {law = {code = law_code(v, dir), lo = i8(q - 14)}}
	}
	q := i - 117
	return {law = {grammar = .C2_PARITY, code = law_code(0, q & 1), mask = u8(q >> 1) + 1}}
}

find_starts :: proc "contextless" (c: ^Ecology, s: ^Starts) {
	s.n = 0
	for i in 0 ..< N_SCOPES {
		if st, found := best_in_scope(c, scope_at(i)); found {add_start(s, st)}
	}
	set_scope(c, EVERYWHERE)
}

HIDDEN_SHARE :: 128
LUCK :: 8

// Taking shape g off the leftovers e saves something at some observations and costs at others. The savings are too large
// and too even for luck when their sum squared is at least LUCK times the sum of their squares. That needs no knowledge
// of how strong the noise is or how it is spread: signs that fall either way give about 1, the best of 160 lines about 3.
not_luck :: proc "contextless" (saved, squares, whole: i64) -> bool {
	return saved * HIDDEN_SHARE >= whole && saved * saved >= LUCK * squares
}

// A law can be missing in so few places that no scope finds it. Then the leftovers at one value of x0, x1 or the context
// have a shape: one constant, or one multiple of x0 x1.
line_hides :: proc "contextless" (c: ^Ecology, whole: i64) -> bool {
	y: [CAP]i32
	for k in 0 ..< 3 {
		for v in 0 ..< (256 if k < 2 else 16) {
			n := 0
			for o, i in c.obs[:c.n] {
				at := int(o.x[k]) + 128 if k < 2 else int(o.ctx)
				if at != v {continue}
				c.sx[n], c.sy[n], y[n] = o.x[0] * o.x[1], c.e[i], c.e[i]
				n += 1
			}
			if n < LUCK {continue} // so few can never pass
			m, sh := fit_l1_bilinear_scale_zero_div(c.sx[:n], y[:n])
			b := median_int_sorted(c.sy[:n])
			by_product, by_value: [2]i64
			for j in 0 ..< n {
				p := i64(abs32(y[j]) - abs32(y[j] - ((m * c.sx[j]) >> u32(sh))))
				q := i64(abs32(y[j]) - abs32(y[j] - b))
				by_product += {p, p * p}
				by_value += {q, q * q}
			}
			if not_luck(by_product[0], by_product[1], whole) || not_luck(by_value[0], by_value[1], whole) {return true}
		}
	}
	return false
}

// Two laws taken for one can leave nothing but a rounding: here and there a 1, always on the same side.
// So does a law missing at one observation. Noise falls on both sides.
one_sided :: proc "contextless" (c: ^Ecology) -> bool {
	above, below := false, false
	for e in c.e[:c.n] {
		above |= e > 0
		below |= e < 0
	}
	return above != below
}

// Whether what is left looks like noise: it falls on both sides, and no line and no scope hides a law.
looks_settled :: proc "contextless" (c: ^Ecology) -> bool {
	whole := resid_l1(c)
	if whole == 0 {return true}
	if one_sided(c) || line_hides(c, whole) {return false}
	hidden := false
	for i in 0 ..< N_SCOPES {
		st := best_in_scope(c, scope_at(i)) or_continue
		if (st.before - st.left) * HIDDEN_SHARE >= whole {
			hidden = true
			break
		}
	}
	set_scope(c, EVERYWHERE)
	return !hidden
}

// Every active law would be let in again on the held-out half if it were not there.
all_earn :: proc "contextless" (c: ^Ecology) -> bool {
	for k in 0 ..< c.n_active {
		if law_should_shelter(c, k) {return false}
	}
	return true
}

FIRST_STARTS :: 12
SECOND_STARTS :: 6

PATIENCE :: 4 // first starts in a row that bring nothing better before the search ends

// What a set of laws costs: the residual, and for each law another 24th of it. An exact set costs nothing.
// Among 512 observations a law with no truth in it can still take a few percent off the residual by selection alone.
LAW_PRICE :: 24
price :: proc "contextless" (l1: i64, n: int) -> i64 {return l1 * i64(LAW_PRICE + n)}

// Lower by more than a 512th, which is the mean residual of one observation when all 512 are there.
clearly_lower :: proc "contextless" (now, was: i64) -> bool {return now + (now >> 9) < was}

Found :: struct {
	laws: [MAX_LAWS]Law_Atom,
	n:    int,
	l1:   i64,
	done: bool, // nothing is left, or what is left looks like noise
}

// One law can sit there as two. Tries to do without each law, with the others refitted, while that is worth the price.
shorten :: proc "contextless" (c: ^Ecology) -> (changed: bool) {
	for again := true; again && c.n_active > 1 && resid_l1(c) > 0; {
		again = false
		old, n, now := c.active, c.n_active, price(resid_l1(c), c.n_active)
		for k in 0 ..< n {
			take_off(c, k)
			settle(c)
			nudge(c)
			if clearly_lower(price(resid_l1(c), c.n_active), now) && all_earn(c) {
				again, changed = true, true
				break
			}
			c.active, c.n_active = old, n
			rebuild(c)
		}
	}
	return
}

// Takes off laws that do not pay their price, then compares. Changes the ecology; the caller puts it back.
keep_better :: proc "contextless" (c: ^Ecology, best: ^Found) -> bool {
	for c.n_active > 1 {
		cheapest, at := price(resid_l1(c), c.n_active), -1
		for k in 0 ..< c.n_active {
			apply_law_transaction(c, c.active[k], -1)
			without := price(resid_l1(c), c.n_active - 1)
			apply_law_transaction(c, c.active[k], 1)
			if without <= cheapest {cheapest, at = without, k}
		}
		if at < 0 {break}
		take_off(c, at)
	}
	if !clearly_lower(price(resid_l1(c), c.n_active), price(best.l1, best.n)) || !all_earn(c) {return false}
	nudge(c)
	shorten(c)
	best^ = {c.active, c.n_active, resid_l1(c), false}
	return true
}

// Adds laws to the ones present: a first from the silent scopes, a second the same way against what the first leaves,
// then whatever else passes one at a time, and settles them. Greedy completion of the first goes before the second search,
// because it is often enough; if it is not, the second search does not hear of it, or it would give up sooner. Leaves the ecology as it was; the result is in best.
search_pair :: proc "contextless" (c: ^Ecology, second: bool, best: ^Found) {
	base, idle, held := c.n_active, 0, c.active
	starts: Starts
	find_starts(c, &starts)
	for k in 0 ..< min(starts.n, SECOND_STARTS if second else FIRST_STARTS) {
		was := price(best.l1, best.n)
		put_on(c, starts.list[k].atom)
		first, quick := c.active, best^
		learn(c)
		settle(c)
		if keep_better(c, &quick) {quick.done = looks_settled(c)}
		if !second && !quick.done && base + 1 < MAX_LAWS {
			c.active, c.n_active = first, base + 1
			rebuild(c)
			search_pair(c, true, best)
		}
		if quick.done || clearly_lower(price(quick.l1, quick.n), price(best.l1, best.n)) {best^ = quick}
		c.active, c.n_active = held, base
		rebuild(c)
		idle = 0 if price(best.l1, best.n) < was else idle + 1
		if best.done || idle == PATIENCE {return}
	}
}

// Nudges and shortens what is there. If that does not settle it, drops all laws, searches again two at a time, and keeps
// the result only at a strictly smaller price. True if anything changed; otherwise laws, order and residual are what they
// were. The shelter is not consulted and not changed.
refit_pairs :: proc "contextless" (c: ^Ecology) -> bool {
	// The search recomputes the residual, which would hide a residual that is already wrong. That one is refused.
	if verify_conservation(c) != 0 {return false}
	if resid_l1(c) == 0 {return false}
	n_shelter := c.n_shelter
	c.n_shelter = 0
	defer c.n_shelter = n_shelter
	changed := nudge(c)
	changed |= shorten(c)
	if looks_settled(c) {return changed}
	start := Found{laws = c.active, n = c.n_active, l1 = resid_l1(c)}
	best := start
	c.n_active = 0
	rebuild(c)
	search_pair(c, false, &best)
	// Then each law of the best set in turn stays, and the rest is searched again around it.
	for again := true; again && !best.done && best.n > 1; {
		again = false
		from := best
		for k in 0 ..< from.n {
			c.n_active = 0
			rebuild(c)
			put_on(c, from.laws[k])
			search_pair(c, true, &best)
			again = price(best.l1, best.n) < price(from.l1, from.n)
			if again || best.done {break}
		}
	}
	c.active, c.n_active = best.laws, best.n
	rebuild(c)
	return changed || price(best.l1, best.n) < price(start.l1, start.n)
}

FLAG_PAIRS :: u16(1)

// refine, then the pair search if something is left.
refine_pairs :: proc "contextless" (c: ^Ecology, l: ^Ledger) -> Act_Law_Receipt_64 {
	before, ops := resid_l1(c), c.ops
	changed := re_equilibrate_laws(c) > 0
	shelter_failed(c)
	pairs := refit_pairs(c)
	status: Status = .OK_REFINED if changed || pairs else .OK_REFUSED_NOISE if c.n_active == 0 else .OK_PROMOTED
	if resid_l1(c) == 0 {status = .OK_EXACT}
	return receipt(c, l, .REEQUILIBRATE, status, before, ops, FLAG_PAIRS if pairs else 0)
}
