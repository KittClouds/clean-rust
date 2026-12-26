package act_law

Ecology :: struct {
	obs:       [CAP]Obs,
	e:         [CAP]i32, // residual: what no law explains
	hold:      [CAP]bool, // true: kept out of fitting, used by the gate
	n:         int,
	active:    [MAX_LAWS]Law_Atom,
	n_active:  int,
	shelter:   [MAX_LAWS]Law_Atom,
	n_shelter: int,
	ops:       u64, // candidates judged
	// The observations in scope, per variable and half (0 fit, 1 held out), in the order of that variable.
	ord:       [2][2][CAP]u16,
	n_ord:     [2]int,
	pre:       [2][2][CAP + 1]i64, // running sums of the residual size along ord
	// Scratch of the fitters; holds nothing between calls.
	sx, sy, sc, sr, sz: [CAP]i32,
}

eval_law :: #force_inline proc "contextless" (a: Law_Atom, o: Obs) -> (g: i32, on: bool) {
	x := o.x[law_var(a)]
	switch a.grammar {
	case .C0_HALFSPACE:
		on = x < i32(a.lo) if law_flag(a) == 1 else x >= i32(a.lo)
		if on {g = i32(a.m) * x + i32(a.b)}
	case .C1_INTERVAL:
		on = x >= i32(a.lo) && x < i32(a.hi)
		if on {g = i32(a.b)}
	case .C2_PARITY:
		on = popcount4(o.ctx & a.mask) & 1 == law_flag(a)
		if on {g = i32(a.m) * x + i32(a.b)}
	case .C3_BILINEAR:
		on = o.x[0] >= i32(a.lo)
		if on {g = (i32(a.m) * o.x[0] * o.x[1]) >> law_flag(a)}
	}
	return
}

// Takes observations in: the residual is what the active laws leave. One index bit chooses the held-out half.
observe :: proc "contextless" (c: ^Ecology, obs: []Obs) {
	c.n = min(len(obs), CAP)
	for i in 0 ..< c.n {
		c.obs[i] = obs[i]
		c.hold[i] = mix64(u64(i) + 1) & 1 == 1
		c.e[i] = obs[i].y
		for k in 0 ..< c.n_active {
			g, _ := eval_law(c.active[k], obs[i])
			c.e[i] -= g
		}
	}
	set_scope(c, EVERYWHERE)
}

// Part of the input space the search is confined to: where a law with this support would be silent.
Scope :: struct {
	law: Law_Atom,
	all: bool,
}
EVERYWHERE :: Scope{all = true}

set_scope :: proc "contextless" (c: ^Ecology, s: Scope) {
	c.n_ord = {}
	for i in 0 ..< c.n {
		if !s.all {
			if _, on := eval_law(s.law, c.obs[i]); on {continue}
		}
		h := int(c.hold[i])
		n := c.n_ord[h]
		for v in 0 ..< 2 {
			// Insertion by x; equal x keep the order of observation.
			o := &c.ord[v][h]
			j := n
			for j > 0 && c.obs[o[j - 1]].x[v] > c.obs[i].x[v] {
				o[j] = o[j - 1]
				j -= 1
			}
			o[j] = u16(i)
		}
		c.n_ord[h] += 1
	}
}

// First position in the order of variable v with x >= t.
position :: proc "contextless" (c: ^Ecology, v, h: int, t: i32) -> int {
	lo, hi := 0, c.n_ord[h]
	for lo < hi {
		mid := (lo + hi) >> 1
		if c.obs[c.ord[v][h][mid]].x[v] >= t {hi = mid} else {lo = mid + 1}
	}
	return lo
}

// The observations of one half on which the law can be on. Half-spaces and intervals are a run in the order of x.
points :: proc "contextless" (c: ^Ecology, a: Law_Atom, held: bool) -> []u16 {
	v, from, to := run_of(c, a, int(held))
	return c.ord[v][int(held)][from:to]
}

run_of :: proc "contextless" (c: ^Ecology, a: Law_Atom, h: int) -> (v, from, to: int) {
	v = law_var(a)
	from, to = 0, c.n_ord[h]
	switch a.grammar {
	case .C0_HALFSPACE:
		at := position(c, v, h, i32(a.lo))
		if law_flag(a) == 1 {to = at} else {from = at}
	case .C1_INTERVAL:
		from, to = position(c, v, h, i32(a.lo)), position(c, v, h, i32(a.hi))
	case .C2_PARITY:
	case .C3_BILINEAR:
		v = 0
		from = position(c, 0, h, i32(a.lo))
	}
	return
}

sum_residual :: proc "contextless" (c: ^Ecology) {
	for v in 0 ..< 2 {
		for h in 0 ..< 2 {
			for i, j in c.ord[v][h][:c.n_ord[h]] {c.pre[v][h][j + 1] = c.pre[v][h][j] + i64(abs32(c.e[i]))}
		}
	}
}

// A law cannot remove more than the residual where it can be on. False when even that would not beat the best so far.
could_win :: proc "contextless" (c: ^Ecology, a: Law_Atom, best: ^Best) -> bool {
	if !best.found {return true}
	most := i64(0)
	for h in 0 ..< 2 {
		v, from, to := run_of(c, a, h)
		most += c.pre[v][h][to] - c.pre[v][h][from]
	}
	return (most << 3) - (MDL_BITS[a.grammar] << 1) > best.score
}

// sigma +1 takes the law's share out of the residual, -1 gives it back.
apply_law_transaction :: proc "contextless" (c: ^Ecology, a: Law_Atom, sigma: i32) {
	for i in 0 ..< c.n {
		g, _ := eval_law(a, c.obs[i])
		c.e[i] -= sigma * g
	}
}

// Observations on which laws + residual differ from what was seen.
verify_conservation :: proc "contextless" (c: ^Ecology) -> (bad: int) {
	for i in 0 ..< c.n {
		sum := c.e[i]
		for k in 0 ..< c.n_active {
			g, _ := eval_law(c.active[k], c.obs[i])
			sum += g
		}
		bad += int(sum != c.obs[i].y)
	}
	return
}

resid_l1 :: proc "contextless" (c: ^Ecology) -> (s: i64) {
	for i in 0 ..< c.n {s += i64(abs32(c.e[i]))}
	return
}

// ---- fitting without division ----

// Sorts in place (shell sort) and returns v[n >> 1].
median_int_sorted :: proc "contextless" (v: []i32) -> i32 {
	n := len(v)
	if n == 0 {return 0}
	gaps := [7]int{301, 132, 57, 23, 10, 4, 1}
	for gap in gaps {
		for i in gap ..< n {
			x := v[i]
			j := i
			for j >= gap && v[j - gap] > x {
				v[j] = v[j - gap]
				j -= gap
			}
			v[j] = x
		}
	}
	return v[n >> 1]
}

l1_slope :: proc "contextless" (x, y: []i32, m: i32) -> (s: i64) {
	for v, i in x {s += i64(abs32(y[i] - m * v))}
	return
}

// Smallest L1 over m in [-32, 32]. The sum is convex in m, so the first m whose next step does not help is a minimum.
fit_l1_slope_zero_div :: proc "contextless" (x, y: []i32) -> i32 {
	lo, hi := i32(-32), i32(32)
	for lo < hi {
		mid := (lo + hi) >> 1
		if l1_slope(x, y, mid + 1) - l1_slope(x, y, mid) >= 0 {hi = mid} else {lo = mid + 1}
	}
	return lo
}

// The smallest L1 any bias gives with slope m, and that bias. Convex in m.
l1_at_slope :: proc "contextless" (x, y, r: []i32, m: i32) -> (s: i64, b: i32) {
	for v, i in x {r[i] = y[i] - m * v}
	b = median_int_sorted(r[:len(x)])
	for v, i in x {s += i64(abs32(y[i] - m * v - b))}
	return
}

// y ~ m x + b: alternating descent around the median of x, then a walk down the slope. The descent alone can stop
// in a valley where neither slope nor bias helps on its own; the walk ends at the exact minimum for m in [-32, 32].
// xc, r: scratch of the same length.
fit_l1_affine_zero_div :: proc "contextless" (x, y, xc, r: []i32) -> (m, b: i32) {
	n := len(x)
	if n == 0 {return 0, 0}
	copy(r, x)
	xm := median_int_sorted(r[:n])
	for v, i in x {xc[i] = v - xm}
	copy(r, y)
	bc := median_int_sorted(r[:n])
	for _ in 0 ..< 8 {
		for v, i in y {r[i] = v - bc}
		next_m := fit_l1_slope_zero_div(xc[:n], r[:n])
		for v, i in y {r[i] = v - next_m * xc[i]}
		next_b := median_int_sorted(r[:n])
		same := next_m == m && next_b == bc
		m, bc = next_m, next_b
		if same {break}
	}
	best, b0 := l1_at_slope(xc[:n], y, r, m)
	bc = b0
	for step in ([2]i32{1, -1}) {
		for abs(m + step) <= 32 {
			l, at := l1_at_slope(xc[:n], y, r, m + step)
			if l >= best {break}
			best, bc, m = l, at, m + step
		}
	}
	return m, bc - m * xm
}

l1_bilinear :: proc "contextless" (p, y: []i32, m: i32, sh: u32) -> (s: i64) {
	for v, i in p {s += i64(abs32(y[i] - ((m * v) >> sh)))}
	return
}

// Scale m in [-16, 16] and shift 0..3 for y ~ (m p) >> sh. The floor of the shift makes the sum only nearly convex.
fit_l1_bilinear_scale_zero_div :: proc "contextless" (p, y: []i32) -> (m: i32, sh: u32) {
	best := max(i64)
	for s in u32(0) ..< 4 {
		lo, hi := i32(-16), i32(16)
		for lo < hi {
			mid := (lo + hi) >> 1
			if l1_bilinear(p, y, mid + 1, s) - l1_bilinear(p, y, mid, s) >= 0 {hi = mid} else {lo = mid + 1}
		}
		l := l1_bilinear(p, y, lo, s)
		if l < best {best, m, sh = l, lo, s}
	}
	return
}

// Walsh-Hadamard transform of the residual energy per context; the three strongest context masks.
wht16_int :: proc "contextless" (bin: [16]i64) -> (top: [3]u8) {
	w := bin
	for step := 1; step < 16; step <<= 1 {
		for i in 0 ..< 16 {
			if i & step != 0 {continue}
			a, b := w[i], w[i | step]
			w[i], w[i | step] = a + b, a - b
		}
	}
	taken: [16]bool
	for k in 0 ..< 3 {
		best, at := i64(-1), 1
		for m in 1 ..< 16 {
			v := abs(w[m])
			if !taken[m] && v > best {best, at = v, m}
		}
		taken[at] = true
		top[k] = u8(at)
	}
	return
}

// ---- the gate ----

Judgement :: struct {
	delta, dmg, g_l1:       i64, // net L1 removed, L1 added where it hurt, L1 of the law itself
	n_act, agree, disagree: i64,
}

judge :: proc "contextless" (c: ^Ecology, a: Law_Atom, held: bool) -> (j: Judgement) {
	for i in points(c, a, held) {
		g, _ := eval_law(a, c.obs[i])
		if g == 0 {continue}
		before, after := i64(abs32(c.e[i])), i64(abs32(c.e[i] - g))
		j.n_act += 1
		j.g_l1 += i64(abs32(g))
		j.delta += before - after
		if after < before {j.agree += 1}
		if after > before {
			j.disagree += 1
			j.dmg += after - before
		}
	}
	return
}

// On observations the fit never saw: either a clear surplus of agreement, or a small support explained exactly.
coherence_gate_holdout :: proc "contextless" (j: Judgement) -> bool {
	d := j.agree - j.disagree
	stat := j.n_act >= 8 && (j.delta << 2) >= j.g_l1 && d > 0 && d * d >= 20 * j.n_act
	pure_tail := j.n_act >= 10 && j.disagree == 0 && j.agree == j.n_act && j.delta == j.g_l1
	return stat || pure_tail
}

mdl_of :: proc "contextless" (a: Law_Atom) -> i64 {
	cost := MDL_BITS[a.grammar]
	if (a.grammar == .C0_HALFSPACE || a.grammar == .C2_PARITY) && a.m != 0 && a.b != 0 {cost += MDL_AFFINE}
	return cost
}

Best :: struct {
	found: bool,
	woke:  int, // index among the sheltered, or -1
	atom:  Law_Atom,
	score: i64,
}

consider :: proc "contextless" (c: ^Ecology, a: Law_Atom, woke: int, best: ^Best) {
	c.ops += 1
	held := judge(c, a, true)
	if !coherence_gate_holdout(held) {return}
	seen := judge(c, a, false)
	score := ((seen.delta + held.delta - seen.dmg - held.dmg) << 3) - (mdl_of(a) << 1) + (8 if woke >= 0 else 0)
	if score <= 0 {return}
	if !best.found || score > best.score {best^ = {true, woke, a, score}}
}

fits :: proc "contextless" (m, b: i32) -> bool {return m >= -128 && m <= 127 && b >= -32768 && b <= 32767}

// Copies the fitting half selected by `on` into the scratch. p: what the slope multiplies.
collect :: proc "contextless" (c: ^Ecology, a: Law_Atom, product: bool) -> (n: int) {
	for i in points(c, a, false) {
		if _, on := eval_law(a, c.obs[i]); !on {continue}
		c.sx[n] = c.obs[i].x[0] * c.obs[i].x[1] if product else c.obs[i].x[law_var(a)]
		c.sy[n] = c.e[i]
		n += 1
	}
	return
}

affine_candidate :: proc "contextless" (c: ^Ecology, a: Law_Atom, best: ^Best) {
	if !could_win(c, a, best) {return}
	n := collect(c, a, false)
	if n < 4 {return}
	m, b := fit_l1_affine_zero_div(c.sx[:n], c.sy[:n], c.sc[:n], c.sr[:n])
	if !fits(m, b) {return}
	atom := a
	atom.m, atom.b = i8(m), i16(b)
	consider(c, atom, -1, best)
}

// The best law of the four grammars, or of the sheltered ones, that passes the gate against the present residual.
propose_analytic :: proc "contextless" (c: ^Ecology) -> (best: Best) {
	best.woke = -1
	sum_residual(c)
	for k in 0 ..< c.n_shelter {consider(c, c.shelter[k], k, &best)}
	lo, hi := [2]i32{127, 127}, [2]i32{-128, -128}
	for i in 0 ..< c.n {
		for v in 0 ..< 2 {
			lo[v] = min(lo[v], c.obs[i].x[v])
			hi[v] = max(hi[v], c.obs[i].x[v])
		}
	}
	for v in 0 ..< 2 {
		if lo[v] == hi[v] {continue}
		lo[v] = max(lo[v], -127)
		hi[v] = min(hi[v], 126)
		// C0
		for dir in 0 ..< 2 {
			for t := lo[v]; t <= hi[v] + 1; t += 1 {
				affine_candidate(c, {grammar = .C0_HALFSPACE, code = law_code(v, dir), lo = i8(t)}, &best)
			}
		}
		// C1
		for a := lo[v]; a <= hi[v]; a += 1 {
			for z := a + 1; z <= hi[v] + 1; z += 1 {
				atom := Law_Atom{grammar = .C1_INTERVAL, code = law_code(v, 0), lo = i8(a), hi = i8(z)}
				if !could_win(c, atom, &best) {continue}
				n := collect(c, atom, false)
				if n < 4 {continue}
				med := median_int_sorted(c.sy[:n])
				if med == 0 || !fits(0, med) {continue}
				atom.b = i16(med)
				consider(c, atom, -1, &best)
			}
		}
	}
	// C2
	bin: [16]i64
	for i in c.ord[0][0][:c.n_ord[0]] {bin[c.obs[i].ctx & 15] += i64(abs32(c.e[i]))}
	for mask in wht16_int(bin) {
		for par in 0 ..< 2 {
			for v in 0 ..< 2 {
				affine_candidate(c, {grammar = .C2_PARITY, code = law_code(v, par), mask = mask}, &best)
			}
		}
	}
	// C3
	if lo[0] != hi[0] && lo[1] != hi[1] {
		for t := lo[0]; t <= hi[0]; t += 1 {
			atom := Law_Atom{grammar = .C3_BILINEAR, lo = i8(t)}
			if !could_win(c, atom, &best) {continue}
			n := collect(c, atom, true)
			if n < 4 {continue}
			m, sh := fit_l1_bilinear_scale_zero_div(c.sx[:n], c.sy[:n])
			if m == 0 {continue}
			atom.m, atom.code = i8(m), law_code(0, int(sh))
			consider(c, atom, -1, &best)
		}
	}
	return
}

// ---- the ecology ----

drop :: proc "contextless" (list: ^[MAX_LAWS]Law_Atom, n: ^int, k: int) {
	for i in k ..< n^ - 1 {list[i] = list[i + 1]}
	n^ -= 1
}

// Adds passing laws until none passes. Returns how many were new and how many woke from shelter.
learn :: proc "contextless" (c: ^Ecology, limit := MAX_LAWS) -> (born, woken: int) {
	for c.n_active < min(limit, MAX_LAWS) {
		b := propose_analytic(c)
		if !b.found {break}
		if b.woke >= 0 {
			drop(&c.shelter, &c.n_shelter, b.woke)
			woken += 1
		} else {
			born += 1
		}
		c.active[c.n_active] = b.atom
		c.n_active += 1
		apply_law_transaction(c, b.atom, 1)
	}
	return
}

// Would the law be let in again if it were not there? The residual is restored before returning.
law_should_shelter :: proc "contextless" (c: ^Ecology, k: int) -> bool {
	a := c.active[k]
	apply_law_transaction(c, a, -1)
	held := judge(c, a, true)
	apply_law_transaction(c, a, 1)
	return !coherence_gate_holdout(held) || held.delta <= (held.dmg << 1)
}

// Moves every law that no longer earns its place to the shelter. When the shelter is full the oldest leaves it.
shelter_failed :: proc "contextless" (c: ^Ecology) -> (moved: int) {
	for k := 0; k < c.n_active; {
		if !law_should_shelter(c, k) {
			k += 1
			continue
		}
		apply_law_transaction(c, c.active[k], -1)
		if c.n_shelter == MAX_LAWS {drop(&c.shelter, &c.n_shelter, 0)}
		c.shelter[c.n_shelter] = c.active[k]
		c.n_shelter += 1
		drop(&c.active, &c.n_active, k)
		moved += 1
	}
	return
}

// Back-fitting: refit each law against what its siblings leave. Kept only if the whole residual L1 gets smaller.
settle :: proc "contextless" (c: ^Ecology, passes := 4) -> (changed: int) {
	for _ in 0 ..< passes {
		moved := 0
		for k in 0 ..< c.n_active {
			before := resid_l1(c)
			old := c.active[k]
			apply_law_transaction(c, old, -1)
			b := propose_analytic(c)
			if b.found {
				apply_law_transaction(c, b.atom, 1)
				if resid_l1(c) < before {
					c.active[k] = b.atom
					moved += 1
					continue
				}
				apply_law_transaction(c, b.atom, -1)
			}
			apply_law_transaction(c, old, 1)
		}
		changed += moved
		if moved == 0 {break}
	}
	return
}

// The same without offering the sheltered laws.
re_equilibrate_laws :: proc "contextless" (c: ^Ecology, passes := 4) -> (changed: int) {
	saved := c.n_shelter
	c.n_shelter = 0
	changed = settle(c, passes)
	c.n_shelter = saved
	return
}

// ---- public operations: each returns a sealed receipt ----

laws_hash :: proc "contextless" (c: ^Ecology) -> u64 {
	h := u64(c.n_active)
	for k in 0 ..< c.n_active {h = mix64(h ~ transmute(u64)c.active[k])}
	return h
}

grammar_bits :: proc "contextless" (c: ^Ecology) -> (g: u8) {
	for k in 0 ..< c.n_active {g |= 1 << u8(c.active[k].grammar)}
	return
}

receipt :: proc "contextless" (c: ^Ecology, l: ^Ledger, organ: Organ, status: Status, before: i64, ops_before: u64, flags := u16(0)) -> (r: Act_Law_Receipt_64) {
	r.flags_u16 = flags
	r.organ = organ
	r.status = status if verify_conservation(c) == 0 else .REFUSED_CONSERVATION
	r.result_u64 = laws_hash(c)
	r.aux_u64 = u64(c.n)
	r.resid_l1_i64 = resid_l1(c)
	r.delta_l1_i64 = before - r.resid_l1_i64
	r.active_laws_u8 = u8(c.n_active)
	r.sheltered_laws_u8 = u8(c.n_shelter)
	r.grammar_u8 = grammar_bits(c)
	r.ops_u32 = u32(c.ops - ops_before)
	seal(l, &r)
	return
}

discover :: proc "contextless" (c: ^Ecology, l: ^Ledger) -> Act_Law_Receipt_64 {
	before, ops := resid_l1(c), c.ops
	born, woken := learn(c)
	status := Status.OK_REFUSED_NOISE
	if born + woken > 0 {status = .OK_PROMOTED}
	if resid_l1(c) == 0 {status = .OK_EXACT}
	return receipt(c, l, .LAW_DISCOVERY, status, before, ops)
}

// A new batch: keep what still holds, shelter what does not, wake and learn.
step_regime :: proc "contextless" (c: ^Ecology, l: ^Ledger, obs: []Obs) -> (r: Act_Law_Receipt_64, sheltered, born, woken: int) {
	observe(c, obs)
	before, ops := resid_l1(c), c.ops
	sheltered = shelter_failed(c)
	born, woken = learn(c)
	status: Status = .OK_REFUSED_NOISE
	if sheltered > 0 {status = .OK_SHELTERED}
	if born > 0 {status = .OK_PROMOTED}
	if woken > 0 {status = .OK_WOKEN}
	r = receipt(c, l, .SHELTER_WAKE, status, before, ops)
	return
}

refine :: proc "contextless" (c: ^Ecology, l: ^Ledger) -> Act_Law_Receipt_64 {
	before, ops := resid_l1(c), c.ops
	changed := re_equilibrate_laws(c)
	shelter_failed(c)
	status: Status = .OK_REFINED if changed > 0 else .OK_PROMOTED
	if resid_l1(c) == 0 {status = .OK_EXACT}
	return receipt(c, l, .REEQUILIBRATE, status, before, ops)
}

TABLE :: 64 // entries; x = index - 32

table_obs :: proc "contextless" (table: ^[TABLE]i16) -> (obs: [TABLE]Obs) {
	for v, i in table {obs[i] = {x = {i32(i) - 32, 0}, y = i32(v)}}
	return
}

// A dense table becomes at most two laws that give it back exactly, or nothing changes.
transmute_table :: proc "contextless" (c: ^Ecology, l: ^Ledger, table: ^[TABLE]i16) -> (r: Act_Law_Receipt_64, ok: bool, tried: int) {
	obs := table_obs(table)
	c.n_active, c.n_shelter = 0, 0
	observe(c, obs[:])
	before, ops := resid_l1(c), c.ops
	saved: [TABLE]i32
	copy(saved[:], c.e[:TABLE])
	learn(c, 2)
	tried = c.n_active
	ok = resid_l1(c) == 0 && c.n_active > 0 && verify_conservation(c) == 0
	if !ok {
		c.n_active = 0
		copy(c.e[:TABLE], saved[:])
	}
	status: Status = .OK_EXACT if ok else .OK_REFUSED_NOISE
	r = receipt(c, l, .TRANSMUTE, status, before, ops)
	return
}

// Learns on observations that may hold nothing the grammars can say, and records what was left.
boundary_audit :: proc "contextless" (c: ^Ecology, l: ^Ledger) -> Act_Law_Receipt_64 {
	before, ops := resid_l1(c), c.ops
	born, _ := learn(c)
	status: Status = .OK_REFUSED_NOISE if born == 0 else .OK_PROMOTED
	if resid_l1(c) == 0 {status = .OK_EXACT}
	return receipt(c, l, .BOUNDARY_AUDIT, status, before, ops)
}
