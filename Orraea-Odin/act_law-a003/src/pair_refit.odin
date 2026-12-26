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

// Noise does not choose places. Whether some value of x0, x1 or the context holds far more large residuals than its share:
// five standard deviations. Large is more than twice what three quarters of the observations stay within.
clumped :: proc "contextless" (c: ^Ecology) -> bool {
	for i in 0 ..< c.n {c.sx[i] = abs32(c.e[i])}
	median_int_sorted(c.sx[:c.n]) // sorts
	large := 2 * c.sx[(3 * c.n) >> 2] + 1
	all, far: [3][256]i64
	n_far := i64(0)
	for o, i in c.obs[:c.n] {
		is_far := i64(abs32(c.e[i]) > large)
		n_far += is_far
		for place, k in ([3]i32{o.x[0] + 128, o.x[1] + 128, i32(o.ctx)}) {
			all[k][place & 255] += 1
			far[k][place & 255] += is_far
		}
	}
	for k in 0 ..< 3 {
		for v in 0 ..< 256 {
			share := n_far * all[k][v]
			over := far[k][v] * i64(c.n) - share
			if over > 0 && over * over >= 25 * share * i64(c.n) {return true}
		}
	}
	return false
}

// Whether what is left looks like noise: it does not clump, and no law in any scope would take a 128th off it. Where more than half of the
// observations are exact there is no noise everywhere, and what is left is not taken for noise.
looks_settled :: proc "contextless" (c: ^Ecology) -> bool {
	exact := 0
	for i in 0 ..< c.n {exact += int(c.e[i] == 0)}
	if exact << 1 > c.n {return resid_l1(c) == 0}
	if clumped(c) {return false}
	whole := resid_l1(c)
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
// then whatever else passes one at a time, and settles them. Leaves the ecology as it was; the result is in best.
search_pair :: proc "contextless" (c: ^Ecology, second: bool, best: ^Found) {
	base, idle, held := c.n_active, 0, c.active
	starts: Starts
	find_starts(c, &starts)
	for k in 0 ..< min(starts.n, SECOND_STARTS if second else FIRST_STARTS) {
		was := price(best.l1, best.n)
		put_on(c, starts.list[k].atom)
		if !second && c.n_active < MAX_LAWS {search_pair(c, true, best)}
		learn(c)
		settle(c)
		if keep_better(c, best) {best.done = looks_settled(c)}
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
