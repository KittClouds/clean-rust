// Where a cheap law may stand in for an expensive one: a band of one variable or a circle, with no violation among the
// observations. An input nobody observed is not covered by the certificate, even inside the region.
package xbar_law

Local_Sub :: struct {
	ok:      bool,
	bnd:     Sub_Bnd_Atom, // inside it the cheap law is used
	covered: int, // observations inside
}

Keyed :: struct {
	key:   i64,
	value: i64,
}
sort_keyed :: proc "contextless" (a: []Keyed) {
	for i in 1 ..< len(a) {
		cur := a[i]
		j := i - 1
		for j >= 0 && (a[j].key > cur.key || (a[j].key == cur.key && a[j].value > cur.value)) {
			a[j + 1] = a[j]
			j -= 1
		}
		a[j + 1] = cur
	}
}

violates :: #force_inline proc "contextless" (exp, cheap: i32, eps_tol: i64) -> bool {return diff32(exp, cheap) > eps_tol}

// Counts the observations inside, and refuses the region if one of them is a violation.
recheck :: proc "contextless" (b: Sub_Bnd_Atom, f_exp, g_cheap, xs0, xs1: []i32, eps_tol: i64) -> (covered: int, ok: bool) {
	for x, i in xs0 {
		if !eval_bnd(b, i64(x), i64(xs1[i])) {continue}
		if violates(f_exp[i], g_cheap[i], eps_tol) {return 0, false}
		covered += 1
	}
	return covered, covered > 0
}

MAX_WIDTH :: i64(max(i16))

// The band [lo, hi) of one variable that covers the most observations. It ends at a violation, or at the last observed value.
certify_localized_substitution :: proc "contextless" (f_exp, g_cheap, xs0, xs1: []i32, axis: int, eps_tol: i64) -> (best: Local_Sub) {
	n := len(f_exp)
	if n == 0 || n > MAX_N || len(g_cheap) != n || len(xs0) != n || len(xs1) != n {return}
	pts: [MAX_N]Keyed
	for i in 0 ..< n {pts[i] = {i64(xs0[i] if axis == 0 else xs1[i]), 1 if violates(f_exp[i], g_cheap[i], eps_tol) else 0}}
	sort_keyed(pts[:n])
	consider :: proc "contextless" (best: ^Local_Sub, lo, hi: i64, f_exp, g_cheap, xs0, xs1: []i32, axis: int, eps_tol: i64) {
		if hi <= lo || lo < i64(min(i32)) || lo > i64(max(i32)) {return}
		b := Sub_Bnd_Atom{grammar = BND_B2_OUT_BAND, p0 = i8(axis), p1 = i16(min(hi - lo, MAX_WIDTH)), theta = i32(lo)}
		covered, ok := recheck(b, f_exp, g_cheap, xs0, xs1, eps_tol)
		if ok && covered > best.covered {best^ = {true, b, covered}}
	}
	lo := pts[0].key
	for p in pts[:n] {
		if p.value == 0 {continue}
		consider(&best, lo, p.key, f_exp, g_cheap, xs0, xs1, axis, eps_tol)
		lo = p.key + 1
	}
	consider(&best, lo, pts[n - 1].key + 1, f_exp, g_cheap, xs0, xs1, axis, eps_tol)
	return
}

// The best band of either variable against the best circle. A band wins a tie: it is cheaper to test.
certify_localized_sub_2d :: proc "contextless" (f_exp, g_cheap, xs0, xs1: []i32, eps_tol: i64) -> (best: Local_Sub) {
	best = certify_localized_substitution(f_exp, g_cheap, xs0, xs1, 0, eps_tol)
	other := certify_localized_substitution(f_exp, g_cheap, xs0, xs1, 1, eps_tol)
	if other.covered > best.covered {best = other}
	n := len(f_exp)
	if n == 0 || n > MAX_N || len(g_cheap) != n || len(xs0) != n || len(xs1) != n {return}
	for c0 in i64(-2) ..= 2 {
		for c1 in i64(-2) ..= 2 {
			nearest, farthest := max(i64), i64(0)
			for i in 0 ..< n {
				d0, d1 := i64(xs0[i]) - c0, i64(xs1[i]) - c1
				if abs64(d0) > i64(max(i32)) || abs64(d1) > i64(max(i32)) {return}
				d := d0 * d0 + d1 * d1
				farthest = max(farthest, d)
				if violates(f_exp[i], g_cheap[i], eps_tol) {nearest = min(nearest, d)}
			}
			r_sq := min(nearest - 1, farthest, i64(max(i32)))
			if r_sq < 0 {continue}
			b := Sub_Bnd_Atom{grammar = BND_B5_OUT_CIRC, p0 = i8(c0), p1 = i16(c1), theta = i32(r_sq)}
			covered, ok := recheck(b, f_exp, g_cheap, xs0, xs1, eps_tol)
			if ok && covered > best.covered {best = {true, b, covered}}
		}
	}
	return
}

local_sub_receipt :: proc "contextless" (l: ^Ledger, s: Local_Sub, n: int) -> Xbar_Law_Receipt_64 {
	kind := Comp_Kind.COMP_LOCAL_SUB if s.ok else .COMP_ABSTAIN
	return seal(l, {
		result_u64 = u64(s.covered), aux_u64 = transmute(u64)s.bnd, comp_kind_u8 = kind, cost_u8 = COST_OF[kind],
		organ = .LOCAL_SUB, status = .OK_LOCAL_SUB if s.ok else .OK_ABSTAIN, ops_u32 = u32(n),
	})
}
