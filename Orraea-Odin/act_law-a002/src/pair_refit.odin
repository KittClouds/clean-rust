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

// The best law inside one scope. The list is kept by the share it leaves there, smallest first, each law once.
try_scope :: proc "contextless" (c: ^Ecology, scope: Scope, s: ^Starts) {
	set_scope(c, scope)
	b := propose_analytic(c)
	if !b.found {return}
	st := Start{atom = b.atom}
	for h in 0 ..< 2 {
		for i in c.ord[0][h][:c.n_ord[h]] {
			g, _ := eval_law(b.atom, c.obs[i])
			st.before += i64(abs32(c.e[i]))
			st.left += i64(abs32(c.e[i] - g))
		}
	}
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
find_starts :: proc "contextless" (c: ^Ecology, s: ^Starts) {
	s.n = 0
	try_scope(c, EVERYWHERE, s)
	for v in 0 ..< 2 {
		for dir in 0 ..< 2 {
			for t in i32(-14) ..= 14 {try_scope(c, {law = {code = law_code(v, dir), lo = i8(t)}}, s)}
		}
	}
	for mask in 1 ..< 16 {
		for par in 0 ..< 2 {try_scope(c, {law = {grammar = .C2_PARITY, code = law_code(0, par), mask = u8(mask)}}, s)}
	}
	set_scope(c, EVERYWHERE)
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

Found :: struct {
	laws: [MAX_LAWS]Law_Atom,
	n:    int,
	l1:   i64,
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
	l := resid_l1(c)
	if l >= best.l1 || price(l, c.n_active) >= price(best.l1, best.n) || !all_earn(c) {return false}
	best^ = {c.active, c.n_active, l}
	return true
}

// Adds laws to the ones present: a first from the silent scopes, a second the same way against what the first leaves,
// then whatever else passes one at a time, and settles them. Leaves the ecology as it was; the result is in best.
search_pair :: proc "contextless" (c: ^Ecology, second: bool, best: ^Found) {
	base, idle, held := c.n_active, 0, c.active
	starts: Starts
	find_starts(c, &starts)
	for k in 0 ..< min(starts.n, SECOND_STARTS if second else FIRST_STARTS) {
		was := best.l1
		put_on(c, starts.list[k].atom)
		if !second && c.n_active < MAX_LAWS {search_pair(c, true, best)}
		learn(c)
		settle(c)
		keep_better(c, best)
		c.active, c.n_active = held, base
		rebuild(c)
		idle = 0 if best.l1 < was else idle + 1
		if best.l1 == 0 || idle == PATIENCE {return}
	}
}

// Drops all laws, searches again two at a time, and keeps the result only if the residual L1 gets strictly smaller.
// Otherwise laws, order and residual are what they were. The shelter is not consulted and not changed.
refit_pairs :: proc "contextless" (c: ^Ecology) -> bool {
	// The search recomputes the residual, which would hide a residual that is already wrong. That one is refused.
	if verify_conservation(c) != 0 {return false}
	before := resid_l1(c)
	if before == 0 {return false}
	old, n_old, n_shelter := c.active, c.n_active, c.n_shelter
	c.n_active, c.n_shelter = 0, 0
	rebuild(c)
	best := Found{n = n_old, l1 = before}
	search_pair(c, false, &best)
	// Then each law of the best set in turn stays, and the rest is searched again around it.
	for again := true; again && best.l1 > 0 && best.n > 1; {
		again = false
		from := best
		for k in 0 ..< from.n {
			c.n_active = 0
			rebuild(c)
			put_on(c, from.laws[k])
			search_pair(c, true, &best)
			again |= best.l1 < from.l1
			if again {break}
		}
	}
	c.n_shelter = n_shelter
	if best.l1 < before {
		c.active, c.n_active = best.laws, best.n
	} else {
		c.active, c.n_active = old, n_old
	}
	rebuild(c)
	return best.l1 < before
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
