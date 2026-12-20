package thist_space

// Organ 6 - distinction observers (Sprint 2, Lock 3).
//
// Score sign lock: s_i(h) = -D_PF,i(h) (larger is better); total key K_i = (s_i, -ID_i), so equal
// scores are decided by the smaller Entity_ID. A world h carries an exact rational score for every
// ID of the universe and an eligibility set A(h). top-k(h) = the first min(k, |A(h)|) eligible IDs
// in decreasing K; |A(h)| < k is genuine underfill (everything eligible is delivered).
//
// Layer A is exact: Rat over i128 with GCD reduction, components bounded by 2^62 so products fit,
// overflow and zero denominators fail closed. Observers, from coarsest to exact, for candidate w,
// competitor group G = U \ {w} and "x may beat w":
//   Rectangular : marginal score boxes and marginal eligibility: max_h s_x vs min_h s_w.
//   Relational  : joint pairwise difference over all worlds, marginal eligibility: max_h (s_x - s_w).
//   Conditional : joint pairwise difference over the worlds where x is eligible.
//   Collective  : joint count per world, max_h |{x in G n A(h) : K_x > K_w}| (k = 1: the margin
//                 B_G(w) = max_h max_{x in G n A(h)} (s_x - s_w), -inf if empty, < 0 excludes,
//                 == 0 decided by ID).
// All certify delivery of w iff w is eligible in every world and the beater count is < k. Each
// "may beat" set contains the next one, so certification power is monotone:
//   Rect <= Rel <= Cond <= Coll == Oracle.
//
// Layer B turns f64 brackets into exact dyadic rationals by outward rounding (grid 2^-40) and
// feeds them to the collective eye. CHIASMA Pass I-B is exact 2D rational geometry for affine
// pullback receipts over unions of convex components (max over nonempty components, never a hull).

DS_MAX_U :: 8
DS_MAX_H :: 64
RAT_LIMIT :: i128(1) << 62

Distinction_Error :: enum u8 {
	None,
	Zero_Denominator,
	Overflow,
	Universe_Size,
	Duplicate_ID,
	Alias_ID,
	Omitted_ID,
	Unknown_ID,
	Empty_World_Set,
	Bad_K,
	Too_Many_Worlds,
	Non_Finite,
	Bad_Slot,
	Capacity,
}

// ---------------------------------------------------------------- exact rationals

Rat :: struct {
	num: i128,
	den: i128, // > 0 for every valid value
}

@(private)
gcd_i128 :: proc "contextless" (a, b: i128) -> i128 {
	x := a < 0 ? -a : a
	y := b < 0 ? -b : b
	for y != 0 {
		x, y = y, x % y
	}
	return x
}

rat_make :: proc "contextless" (n, d: i128) -> (Rat, Distinction_Error) {
	if d == 0 do return {}, .Zero_Denominator
	nn, dd := n, d
	if dd < 0 {
		nn, dd = -nn, -dd
	}
	g := gcd_i128(nn, dd)
	if g > 1 {
		nn /= g
		dd /= g
	}
	if nn >= RAT_LIMIT || nn <= -RAT_LIMIT || dd >= RAT_LIMIT do return {}, .Overflow
	return Rat{nn, dd}, .None
}

rat_int :: #force_inline proc "contextless" (n: i64) -> Rat {
	return Rat{i128(n), 1}
}

rat_valid :: #force_inline proc "contextless" (a: Rat) -> bool {
	return a.den > 0 && a.den < RAT_LIMIT && a.num < RAT_LIMIT && a.num > -RAT_LIMIT
}

// Sticky-error arithmetic: once *bad is set the results are meaningless and callers fail closed.
radd :: proc "contextless" (bad: ^bool, a, b: Rat) -> Rat {
	if bad^ do return Rat{0, 1}
	r, e := rat_make(a.num * b.den + b.num * a.den, a.den * b.den)
	if e != .None {
		bad^ = true
		return Rat{0, 1}
	}
	return r
}

rneg :: #force_inline proc "contextless" (a: Rat) -> Rat {
	return Rat{-a.num, a.den}
}

rsub :: proc "contextless" (bad: ^bool, a, b: Rat) -> Rat {
	return radd(bad, a, rneg(b))
}

rmul :: proc "contextless" (bad: ^bool, a, b: Rat) -> Rat {
	if bad^ do return Rat{0, 1}
	r, e := rat_make(a.num * b.num, a.den * b.den)
	if e != .None {
		bad^ = true
		return Rat{0, 1}
	}
	return r
}

rdiv :: proc "contextless" (bad: ^bool, a, b: Rat) -> Rat {
	if bad^ do return Rat{0, 1}
	r, e := rat_make(a.num * b.den, a.den * b.num)
	if e != .None {
		bad^ = true
		return Rat{0, 1}
	}
	return r
}

rcmp :: #force_inline proc "contextless" (a, b: Rat) -> int {
	l := a.num * b.den
	r := b.num * a.den
	return l < r ? -1 : (l > r ? 1 : 0)
}

rsign :: #force_inline proc "contextless" (a: Rat) -> int {
	return a.num < 0 ? -1 : (a.num > 0 ? 1 : 0)
}

// Dyadic outward conversion of a binary64 value to the grid 2^-P (P <= 60): the largest grid point
// <= x (up = false) or the smallest >= x (up = true). |x| must be below 2^20.
rat_from_f64_outward :: proc "contextless" (x: f64, P: int, up: bool) -> (Rat, Distinction_Error) {
	if !is_finite_f64(x) do return {}, .Non_Finite
	if abs(x) >= 1048576.0 do return {}, .Overflow
	if x == 0 do return Rat{0, 1}, .None
	b := transmute(u64)x
	neg := (b >> 63) != 0
	er := int((b >> 52) & 0x7ff)
	M := i128(b & ((u64(1) << 52) - 1))
	e: int
	if er == 0 {
		e = -1074
	} else {
		M |= i128(1) << 52
		e = er - 1075
	}
	// |x| = M * 2^e; grid value = |x| * 2^P = M * 2^(e + P)
	s := e + P
	q: i128
	inexact := false
	if s >= 0 {
		q = M << uint(s)
	} else if -s >= 127 {
		q = 0
		inexact = true
	} else {
		q = M >> uint(-s)
		inexact = (q << uint(-s)) != M
	}
	n := neg ? -q : q
	if inexact {
		// truncation went toward zero; move outward where the direction requires it
		if up && !neg do n += 1
		if !up && neg do n -= 1
	}
	return rat_make(n, i128(1) << uint(P))
}

// ---------------------------------------------------------------- universe and worlds

Universe :: struct {
	ids: [DS_MAX_U]u64,
	n:   int,
}

universe_init :: proc "contextless" (u: ^Universe, ids: []u64) -> Distinction_Error {
	u^ = {}
	if len(ids) < 4 || len(ids) > DS_MAX_U do return .Universe_Size
	for i in 0 ..< len(ids) {
		for j in 0 ..< i do if ids[j] == ids[i] do return .Duplicate_ID
		u.ids[i] = ids[i]
	}
	u.n = len(ids)
	return .None
}

World_Entry :: struct {
	id:       u64,
	score:    Rat,
	eligible: bool,
}

World_Table :: struct {
	u:    Universe,
	n:    int,
	s:    [DS_MAX_H][DS_MAX_U]Rat,
	elig: [DS_MAX_H]u8,
	tag:  [DS_MAX_H]i64,
}

world_table_init :: proc "contextless" (wt: ^World_Table, u: ^Universe) {
	wt^ = {}
	wt.u = u^
}

universe_slot :: proc "contextless" (u: ^Universe, id: u64) -> int {
	for i in 0 ..< u.n do if u.ids[i] == id do return i
	return -1
}

// One world: exactly one entry per universe ID (unknown, repeated or missing IDs are refused).
world_add :: proc "contextless" (wt: ^World_Table, entries: []World_Entry, tag: i64) -> Distinction_Error {
	if wt.n >= DS_MAX_H do return .Too_Many_Worlds
	seen: u8
	row: [DS_MAX_U]Rat
	el: u8
	for e in entries {
		sl := universe_slot(&wt.u, e.id)
		if sl < 0 do return .Unknown_ID
		if seen & (u8(1) << uint(sl)) != 0 do return .Alias_ID
		if e.score.den == 0 do return .Zero_Denominator
		if !rat_valid(e.score) do return .Overflow
		seen |= u8(1) << uint(sl)
		row[sl] = e.score
		if e.eligible do el |= u8(1) << uint(sl)
	}
	full := u8((u16(1) << uint(wt.u.n)) - 1)
	if seen != full do return .Omitted_ID
	wt.s[wt.n] = row
	wt.elig[wt.n] = el
	wt.tag[wt.n] = tag
	wt.n += 1
	return .None
}

// K_x > K_w
key_gt :: #force_inline proc "contextless" (sx: Rat, idx: u64, sw: Rat, idw: u64) -> bool {
	c := rcmp(sx, sw)
	return c > 0 || (c == 0 && idx < idw)
}

// Eligible slots of world h in decreasing key order; returns the count.
@(private)
world_order :: proc "contextless" (wt: ^World_Table, h: int, order: ^[DS_MAX_U]int) -> int {
	n := 0
	for i in 0 ..< wt.u.n {
		if wt.elig[h] & (u8(1) << uint(i)) == 0 do continue
		p := n
		for p > 0 && key_gt(wt.s[h][i], wt.u.ids[i], wt.s[h][order[p - 1]], wt.u.ids[order[p - 1]]) {
			order[p] = order[p - 1]
			p -= 1
		}
		order[p] = i
		n += 1
	}
	return n
}

// ---------------------------------------------------------------- exhaustive oracle

Oracle_Report :: struct {
	status:             Distinction_Error,
	k:                  int,
	delivered_certain:  u8, // slot masks
	delivered_possible: u8,
	score_certain:      u8,
	ordered_certain:    bool,
	set_certain:        bool,
	underfill_possible: bool,
	underfill_certain:  bool,
	tie_worlds:         u64, // worlds where an equal-score pair sits inside the first k+1 positions
	underfill_worlds:   u64,
}

oracle_run :: proc "contextless" (wt: ^World_Table, k: int) -> (r: Oracle_Report) {
	r.k = k
	if wt.n == 0 {
		r.status = .Empty_World_Set
		return r
	}
	if k < 1 || k > wt.u.n {
		r.status = .Bad_K
		return r
	}
	r.delivered_certain = u8((u16(1) << uint(wt.u.n)) - 1)
	r.score_certain = r.delivered_certain
	r.ordered_certain = true
	r.set_certain = true
	r.underfill_certain = true
	first: [DS_MAX_U]int
	nfirst := 0
	set0: u8
	for h in 0 ..< wt.n {
		order: [DS_MAX_U]int
		n := world_order(wt, h, &order)
		take := min(k, n)
		set: u8
		for i in 0 ..< take do set |= u8(1) << uint(order[i])
		r.delivered_certain &= set
		r.delivered_possible |= set
		if n < k {
			r.underfill_possible = true
			r.underfill_worlds |= u64(1) << uint(h)
		} else {
			r.underfill_certain = false
		}
		for i in 0 ..< min(k + 1, n) - 1 {
			if rcmp(wt.s[h][order[i]], wt.s[h][order[i + 1]]) == 0 {
				r.tie_worlds |= u64(1) << uint(h)
				break
			}
		}
		if h == 0 {
			first = order
			nfirst = take
			set0 = set
		} else {
			if set != set0 do r.set_certain = false
			if take != nfirst {
				r.ordered_certain = false
			} else {
				for i in 0 ..< take do if order[i] != first[i] do r.ordered_certain = false
			}
			for i in 0 ..< wt.u.n {
				if rcmp(wt.s[h][i], wt.s[0][i]) != 0 do r.score_certain &~= u8(1) << uint(i)
			}
		}
	}
	return r
}

// ---------------------------------------------------------------- observers

Observer_Kind :: enum u8 {
	Rectangular,
	Relational,
	Conditional,
	Collective,
}

Observer_Report :: struct {
	status:       Distinction_Error,
	certified:    bool,
	w_always:     bool, // w eligible in every world
	beaters:      int, // pairwise: # competitors that may beat w; collective: max per-world count
	excluded:     int, // competitors this observer proves never beat w
	deficit:      int, // survival deficit: max(0, beaters - k + 1), +1 if w can be ineligible
	margin:       Rat, // collective k = 1: B_G(w)
	margin_empty: bool, // B_G(w) = -inf
	id_tie:       bool, // collective k = 1: B_G(w) == 0 decided by IDs
}

observe :: proc "contextless" (wt: ^World_Table, kind: Observer_Kind, w: int, k: int) -> (r: Observer_Report) {
	if wt.n == 0 {
		r.status = .Empty_World_Set
		return r
	}
	if k < 1 || k > wt.u.n {
		r.status = .Bad_K
		return r
	}
	if w < 0 || w >= wt.u.n {
		r.status = .Bad_Slot
		return r
	}
	bw := u8(1) << uint(w)
	idw := wt.u.ids[w]
	r.w_always = true
	for h in 0 ..< wt.n do if wt.elig[h] & bw == 0 do r.w_always = false
	comp := wt.u.n - 1
	switch kind {
	case .Rectangular, .Relational, .Conditional:
		wmin := wt.s[0][w]
		for h in 1 ..< wt.n do if rcmp(wt.s[h][w], wmin) < 0 do wmin = wt.s[h][w]
		for x in 0 ..< wt.u.n {
			if x == w do continue
			bx := u8(1) << uint(x)
			may := false
			poss := false
			for h in 0 ..< wt.n do if wt.elig[h] & bx != 0 do poss = true
			if poss {
				switch kind {
				case .Rectangular:
					xmax := wt.s[0][x]
					for h in 1 ..< wt.n do if rcmp(wt.s[h][x], xmax) > 0 do xmax = wt.s[h][x]
					may = key_gt(xmax, wt.u.ids[x], wmin, idw)
				case .Relational:
					for h in 0 ..< wt.n do if key_gt(wt.s[h][x], wt.u.ids[x], wt.s[h][w], idw) do may = true
				case .Conditional:
					for h in 0 ..< wt.n {
						if wt.elig[h] & bx == 0 do continue
						if key_gt(wt.s[h][x], wt.u.ids[x], wt.s[h][w], idw) do may = true
					}
				case .Collective:
				}
			}
			if may do r.beaters += 1
		}
		r.excluded = comp - r.beaters
	case .Collective:
		never: u8
		r.margin_empty = true
		bad := false
		for h in 0 ..< wt.n {
			cnt := 0
			for x in 0 ..< wt.u.n {
				if x == w do continue
				bx := u8(1) << uint(x)
				if wt.elig[h] & bx == 0 do continue
				if key_gt(wt.s[h][x], wt.u.ids[x], wt.s[h][w], idw) {
					cnt += 1
					never |= bx
				}
				d := rsub(&bad, wt.s[h][x], wt.s[h][w])
				if r.margin_empty || rcmp(d, r.margin) > 0 {
					r.margin = d
					r.margin_empty = false
				}
			}
			r.beaters = max(r.beaters, cnt)
		}
		if bad {
			r.status = .Overflow
			return r
		}
		nb := 0
		for x in 0 ..< wt.u.n do if x != w && never & (u8(1) << uint(x)) != 0 do nb += 1
		r.excluded = comp - nb
		r.id_tie = !r.margin_empty && rsign(r.margin) == 0
	}
	r.certified = r.w_always && r.beaters < k
	r.deficit = max(0, r.beaters - k + 1) + (r.w_always ? 0 : 1)
	return r
}

// k = 1 collective decision from the margin alone (cross-check of the count path).
collective_margin_decides :: proc "contextless" (wt: ^World_Table, w: int, r: ^Observer_Report) -> bool {
	if !r.w_always do return false
	if r.margin_empty do return true
	sg := rsign(r.margin)
	if sg < 0 do return true
	if sg > 0 do return false
	// zero margin: every zero-margin competitor must lose the ID tie
	bw := wt.u.ids[w]
	for h in 0 ..< wt.n {
		for x in 0 ..< wt.u.n {
			if x == w || wt.elig[h] & (u8(1) << uint(x)) == 0 do continue
			if rcmp(wt.s[h][x], wt.s[h][w]) == 0 && wt.u.ids[x] < bw do return false
		}
	}
	return true
}

// ---------------------------------------------------------------- continuation probes

Probe_Kind :: enum u8 {
	Change_K,
	Query_Shift,
	Predicate_Tighten,
	Admit_Candidate,
	Exact_Score_Request,
}

Probe :: struct {
	kind:         Probe_Kind,
	k:            int, // Change_K: the new k
	slot:         int, // Predicate_Tighten / Exact_Score_Request
	shift:        [DS_MAX_U]Rat, // Query_Shift: added to each slot's score in every world
	world_mask:   u64, // Predicate_Tighten: worlds where `slot` becomes ineligible
	admit_id:     u64,
	admit_scores: [DS_MAX_H]Rat,
	admit_elig:   u64,
	exact:        Rat,
}

Probe_Report :: struct {
	status:         Distinction_Error,
	before:         Observer_Report,
	after:          Observer_Report,
	oracle_after:   Oracle_Report,
	deficit_before: int,
	deficit_after:  int,
}

// Apply a probe to a copy of `wt` in `out` and re-run the collective eye and the oracle.
probe_run :: proc "contextless" (wt: ^World_Table, w: int, k: int, p: ^Probe, out: ^World_Table) -> (r: Probe_Report) {
	r.before = observe(wt, .Collective, w, k)
	if r.before.status != .None {
		r.status = r.before.status
		return r
	}
	r.deficit_before = r.before.deficit
	out^ = wt^
	k2 := k
	bad := false
	switch p.kind {
	case .Change_K:
		k2 = p.k
	case .Query_Shift:
		for h in 0 ..< out.n do for i in 0 ..< out.u.n {
			if p.shift[i].den != 0 do out.s[h][i] = radd(&bad, out.s[h][i], p.shift[i])
		}
	case .Predicate_Tighten:
		if p.slot < 0 || p.slot >= out.u.n {
			r.status = .Bad_Slot
			return r
		}
		for h in 0 ..< out.n do if p.world_mask & (u64(1) << uint(h)) != 0 do out.elig[h] &~= u8(1) << uint(p.slot)
	case .Admit_Candidate:
		if out.u.n >= DS_MAX_U {
			r.status = .Capacity
			return r
		}
		if universe_slot(&out.u, p.admit_id) >= 0 {
			r.status = .Duplicate_ID
			return r
		}
		sl := out.u.n
		out.u.ids[sl] = p.admit_id
		out.u.n += 1
		for h in 0 ..< out.n {
			if p.admit_scores[h].den == 0 {
				r.status = .Omitted_ID
				return r
			}
			out.s[h][sl] = p.admit_scores[h]
			if p.admit_elig & (u64(1) << uint(h)) != 0 do out.elig[h] |= u8(1) << uint(sl)
		}
	case .Exact_Score_Request:
		if p.slot < 0 || p.slot >= out.u.n {
			r.status = .Bad_Slot
			return r
		}
		n := 0
		for h in 0 ..< wt.n {
			if rcmp(wt.s[h][p.slot], p.exact) != 0 do continue
			out.s[n] = wt.s[h]
			out.elig[n] = wt.elig[h]
			out.tag[n] = wt.tag[h]
			n += 1
		}
		out.n = n
	}
	if bad {
		r.status = .Overflow
		return r
	}
	if out.n == 0 {
		r.status = .Empty_World_Set
		return r
	}
	r.after = observe(out, .Collective, w, k2)
	r.oracle_after = oracle_run(out, k2)
	r.status = r.after.status
	r.deficit_after = r.after.deficit
	return r
}

// ---------------------------------------------------------------- Layer B: brackets -> exact

Bracket_Table :: struct {
	u:    Universe,
	n:    int,
	lo:   [DS_MAX_H][DS_MAX_U]Rat,
	hi:   [DS_MAX_H][DS_MAX_U]Rat,
	elig: [DS_MAX_H]u8,
}

LAYER_B_GRID :: 40

// Store one f64 bracket [lo, hi] for (world h, slot i), converted outward to exact dyadics.
bracket_set :: proc "contextless" (bt: ^Bracket_Table, h, i: int, lo, hi: f64) -> Distinction_Error {
	if h < 0 || h >= DS_MAX_H || i < 0 || i >= bt.u.n do return .Bad_Slot
	if !(lo <= hi) do return .Non_Finite
	a := rat_from_f64_outward(lo, LAYER_B_GRID, false) or_return
	b := rat_from_f64_outward(hi, LAYER_B_GRID, true) or_return
	bt.lo[h][i] = a
	bt.hi[h][i] = b
	return .None
}

// Collective eye over brackets: x may beat w in world h iff hi_x > lo_w, or hi_x == lo_w and x has
// the smaller ID. Sound for every score vector inside the brackets.
collective_eye_brackets :: proc "contextless" (bt: ^Bracket_Table, w, k: int) -> (certified: bool, beaters: int, err: Distinction_Error) {
	if bt.n == 0 do return false, 0, .Empty_World_Set
	if k < 1 || k > bt.u.n do return false, 0, .Bad_K
	if w < 0 || w >= bt.u.n do return false, 0, .Bad_Slot
	always := true
	for h in 0 ..< bt.n {
		if bt.elig[h] & (u8(1) << uint(w)) == 0 do always = false
		cnt := 0
		for x in 0 ..< bt.u.n {
			if x == w || bt.elig[h] & (u8(1) << uint(x)) == 0 do continue
			if key_gt(bt.hi[h][x], bt.u.ids[x], bt.lo[h][w], bt.u.ids[w]) do cnt += 1
		}
		beaters = max(beaters, cnt)
	}
	return always && beaters < k, beaters, .None
}

// ---------------------------------------------------------------- CHIASMA Pass I-B (exact 2D)

Pt :: struct {
	x, y: Rat,
}

// a x + b y <= c
Half :: struct {
	a, b, c: Rat,
}

CH_MAX_V :: 32

Poly :: struct {
	n: int,
	p: [CH_MAX_V]Pt,
}

@(private)
pt_eq :: #force_inline proc "contextless" (a, b: Pt) -> bool {
	return rcmp(a.x, b.x) == 0 && rcmp(a.y, b.y) == 0
}

@(private)
pt_less :: #force_inline proc "contextless" (a, b: Pt) -> bool {
	c := rcmp(a.x, b.x)
	return c < 0 || (c == 0 && rcmp(a.y, b.y) < 0)
}

@(private)
half_eval :: #force_inline proc "contextless" (bad: ^bool, h: Half, p: Pt) -> Rat {
	return rsub(bad, radd(bad, rmul(bad, h.a, p.x), rmul(bad, h.b, p.y)), h.c)
}

@(private)
cross3 :: #force_inline proc "contextless" (bad: ^bool, o, a, b: Pt) -> Rat {
	return rsub(bad, rmul(bad, rsub(bad, a.x, o.x), rsub(bad, b.y, o.y)), rmul(bad, rsub(bad, a.y, o.y), rsub(bad, b.x, o.x)))
}

// Convex hull (Andrew's monotone chain, collinear points dropped), counter-clockwise.
hull_rat :: proc "contextless" (pts: []Pt, out: ^Poly, bad: ^bool) {
	out.n = 0
	s: [CH_MAX_V]Pt
	n := 0
	for p in pts {
		dup := false
		for i in 0 ..< n do if pt_eq(s[i], p) do dup = true
		if dup do continue
		if n >= CH_MAX_V {
			bad^ = true
			return
		}
		q := n
		for q > 0 && pt_less(p, s[q - 1]) {
			s[q] = s[q - 1]
			q -= 1
		}
		s[q] = p
		n += 1
	}
	if n <= 1 {
		for i in 0 ..< n do out.p[i] = s[i]
		out.n = n
		return
	}
	h: [2 * CH_MAX_V]Pt
	m := 0
	for i in 0 ..< n {
		for m >= 2 && rsign(cross3(bad, h[m - 2], h[m - 1], s[i])) <= 0 do m -= 1
		h[m] = s[i]
		m += 1
	}
	lower := m + 1
	for i := n - 2; i >= 0; i -= 1 {
		for m >= lower && rsign(cross3(bad, h[m - 2], h[m - 1], s[i])) <= 0 do m -= 1
		h[m] = s[i]
		m += 1
	}
	m -= 1
	if m > CH_MAX_V {
		bad^ = true
		return
	}
	for i in 0 ..< m do out.p[i] = h[i]
	out.n = m
}

// Sutherland-Hodgman clip of a convex polygon by one halfspace, then hull (as the reference does).
clip_poly_rat :: proc "contextless" (poly: ^Poly, h: Half, out: ^Poly, bad: ^bool) {
	tmp: [CH_MAX_V + 4]Pt
	n := 0
	for i in 0 ..< poly.n {
		a := poly.p[i]
		b := poly.p[(i + 1) % poly.n]
		da := half_eval(bad, h, a)
		db := half_eval(bad, h, b)
		if rsign(da) <= 0 {
			if n >= len(tmp) {
				bad^ = true
				return
			}
			tmp[n] = a
			n += 1
		}
		if rsign(da) * rsign(db) < 0 {
			t := rdiv(bad, da, rsub(bad, da, db))
			if n >= len(tmp) {
				bad^ = true
				return
			}
			tmp[n] = Pt{radd(bad, a.x, rmul(bad, t, rsub(bad, b.x, a.x))), radd(bad, a.y, rmul(bad, t, rsub(bad, b.y, a.y)))}
			n += 1
		}
	}
	if n > CH_MAX_V {
		bad^ = true
		return
	}
	hull_rat(tmp[:n], out, bad)
}

// All vertices of {p : every halfspace holds}: feasible pairwise line intersections.
enum_verts_rat :: proc "contextless" (hs: []Half, out: ^Poly, bad: ^bool) {
	out.n = 0
	for i in 0 ..< len(hs) {
		for j in i + 1 ..< len(hs) {
			A := hs[i]
			B := hs[j]
			det := rsub(bad, rmul(bad, A.a, B.b), rmul(bad, A.b, B.a))
			if rsign(det) == 0 do continue
			p := Pt{
				rdiv(bad, rsub(bad, rmul(bad, A.c, B.b), rmul(bad, A.b, B.c)), det),
				rdiv(bad, rsub(bad, rmul(bad, A.a, B.c), rmul(bad, A.c, B.a)), det),
			}
			ok := true
			for h in hs do if rsign(half_eval(bad, h, p)) > 0 {
				ok = false
				break
			}
			if !ok do continue
			dup := false
			for q in 0 ..< out.n do if pt_eq(out.p[q], p) do dup = true
			if dup do continue
			if out.n >= CH_MAX_V {
				bad^ = true
				return
			}
			out.p[out.n] = p
			out.n += 1
		}
	}
}

Mat2R :: [2][2]Rat

// Pull the receipt r . z <= c on z = M p + d back to p-space: (r^T M) p <= c - r . d. The formula
// holds for every rank of M; at rank 0 it degenerates to the constant test 0 <= c - r . d.
pullback_halfspace :: proc "contextless" (M: Mat2R, d: [2]Rat, r: Half, bad: ^bool) -> Half {
	return Half{
		radd(bad, rmul(bad, r.a, M[0][0]), rmul(bad, r.b, M[1][0])),
		radd(bad, rmul(bad, r.a, M[0][1]), rmul(bad, r.b, M[1][1])),
		rsub(bad, r.c, radd(bad, rmul(bad, r.a, d[0]), rmul(bad, r.b, d[1]))),
	}
}

Chiasma_Result :: struct {
	status: Distinction_Error,
	empty:  bool,
	value:  Rat,
}

CH_MAX_HS :: 16

// max u . z over z in (M P + d) n receipts, through the pullback receipts: vertices of P n pullbacks,
// objective v = M^T u, offset u . d.
chiasma_component_max :: proc "contextless" (hs: []Half, M: Mat2R, d: [2]Rat, receipts: []Half, u: [2]Rat) -> (res: Chiasma_Result) {
	bad := false
	E: [CH_MAX_HS]Half
	n := 0
	if len(hs) + len(receipts) > CH_MAX_HS {
		res.status = .Capacity
		return res
	}
	for h in hs {
		E[n] = h
		n += 1
	}
	for r in receipts {
		E[n] = pullback_halfspace(M, d, r, &bad)
		n += 1
	}
	// a degenerate (zero-normal) halfspace is a constant test; it can also be infeasible
	for i in 0 ..< n {
		if rsign(E[i].a) == 0 && rsign(E[i].b) == 0 && rsign(E[i].c) < 0 {
			res.empty = true
			return res
		}
	}
	V: Poly
	enum_verts_rat(E[:n], &V, &bad)
	v0 := radd(&bad, rmul(&bad, u[0], M[0][0]), rmul(&bad, u[1], M[1][0]))
	v1 := radd(&bad, rmul(&bad, u[0], M[0][1]), rmul(&bad, u[1], M[1][1]))
	c := radd(&bad, rmul(&bad, u[0], d[0]), rmul(&bad, u[1], d[1]))
	res.empty = V.n == 0
	for i in 0 ..< V.n {
		val := radd(&bad, radd(&bad, rmul(&bad, v0, V.p[i].x), rmul(&bad, v1, V.p[i].y)), c)
		if i == 0 || rcmp(val, res.value) > 0 do res.value = val
	}
	if bad do res = Chiasma_Result{status = .Overflow}
	return res
}

// Union: max over the nonempty components (never the hull of the union).
chiasma_union_max :: proc "contextless" (comps: [][]Half, M: Mat2R, d: [2]Rat, receipts: []Half, u: [2]Rat) -> (res: Chiasma_Result) {
	res.empty = true
	for c in comps {
		r := chiasma_component_max(c, M, d, receipts, u)
		if r.status != .None do return r
		if r.empty do continue
		if res.empty || rcmp(r.value, res.value) > 0 do res.value = r.value
		res.empty = false
	}
	return res
}

// Independent reference: clip the square [-1,1]^2 by the component's extra halfspaces (hs[4:],
// the first four being the box), map the vertices, take the image hull, clip it by each receipt
// in z-space and maximise u . z over the result.
chiasma_reference_component :: proc "contextless" (hs: []Half, M: Mat2R, d: [2]Rat, receipts: []Half, u: [2]Rat) -> (res: Chiasma_Result) {
	bad := false
	P: Poly
	P.n = 4
	P.p[0] = Pt{rat_int(-1), rat_int(-1)}
	P.p[1] = Pt{rat_int(1), rat_int(-1)}
	P.p[2] = Pt{rat_int(1), rat_int(1)}
	P.p[3] = Pt{rat_int(-1), rat_int(1)}
	for i in 4 ..< len(hs) {
		Q: Poly
		clip_poly_rat(&P, hs[i], &Q, &bad)
		P = Q
	}
	img: [CH_MAX_V]Pt
	for i in 0 ..< P.n {
		p := P.p[i]
		img[i] = Pt{
			radd(&bad, radd(&bad, rmul(&bad, M[0][0], p.x), rmul(&bad, M[0][1], p.y)), d[0]),
			radd(&bad, radd(&bad, rmul(&bad, M[1][0], p.x), rmul(&bad, M[1][1], p.y)), d[1]),
		}
	}
	I: Poly
	hull_rat(img[:P.n], &I, &bad)
	for r in receipts {
		J: Poly
		if I.n == 1 {
			// a single point survives iff it satisfies the receipt
			J = I
			if rsign(half_eval(&bad, r, I.p[0])) > 0 do J.n = 0
		} else if I.n == 2 {
			// a segment: clip both ends explicitly
			a, b := I.p[0], I.p[1]
			da, db := half_eval(&bad, r, a), half_eval(&bad, r, b)
			pts: [3]Pt
			m := 0
			if rsign(da) <= 0 {
				pts[m] = a
				m += 1
			}
			if rsign(db) <= 0 {
				pts[m] = b
				m += 1
			}
			if rsign(da) * rsign(db) < 0 {
				t := rdiv(&bad, da, rsub(&bad, da, db))
				pts[m] = Pt{radd(&bad, a.x, rmul(&bad, t, rsub(&bad, b.x, a.x))), radd(&bad, a.y, rmul(&bad, t, rsub(&bad, b.y, a.y)))}
				m += 1
			}
			hull_rat(pts[:m], &J, &bad)
		} else {
			clip_poly_rat(&I, r, &J, &bad)
		}
		I = J
	}
	res.empty = I.n == 0
	for i in 0 ..< I.n {
		val := radd(&bad, rmul(&bad, u[0], I.p[i].x), rmul(&bad, u[1], I.p[i].y))
		if i == 0 || rcmp(val, res.value) > 0 do res.value = val
	}
	if bad do res = Chiasma_Result{status = .Overflow}
	return res
}

chiasma_reference_union :: proc "contextless" (comps: [][]Half, M: Mat2R, d: [2]Rat, receipts: []Half, u: [2]Rat) -> (res: Chiasma_Result) {
	res.empty = true
	for c in comps {
		r := chiasma_reference_component(c, M, d, receipts, u)
		if r.status != .None do return r
		if r.empty do continue
		if res.empty || rcmp(r.value, res.value) > 0 do res.value = r.value
		res.empty = false
	}
	return res
}

// Receipt checker: a claimed union result is accepted only if it equals the exact recomputation.
chiasma_claim_check :: proc "contextless" (comps: [][]Half, M: Mat2R, d: [2]Rat, receipts: []Half, u: [2]Rat, claim_empty: bool, claim_value: Rat) -> bool {
	r := chiasma_union_max(comps, M, d, receipts, u)
	if r.status != .None do return false
	if r.empty != claim_empty do return false
	return r.empty || rcmp(r.value, claim_value) == 0
}
