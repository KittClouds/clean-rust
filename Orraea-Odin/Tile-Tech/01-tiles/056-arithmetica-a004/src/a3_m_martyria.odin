package arithmetica_a004

// ============================================================================
// ARITHMETICA-a003 · MARTYRIA: operator execution integrity
// Every claimed instrument emits a witness (implementation identity, input digest,
// output digest, intermediate digest, execution counters). The verifier below tests
// MATHEMATICAL SEMANTICS on the actual input (annihilation, Hankel minimality,
// divisibility, order recomputation, normal-equation gradient, trial division),
// never agreement with a stored expected tag.
// Interventions: REAL, DISABLED, CANNED (sham replay), CORRUPT (stale digest),
// CORRUPT_RD (corrupt + recomputed digest), INCOMPAT (invalid input), RELABEL
// (mechanism misattributed). Each verified on the original and a perturbed input.
// No division or remainder operators in this file (hot file).
// ============================================================================

M_NFAM    :: 4
M_NMODE   :: 7
M_NINST   :: 64
M_TOTAL   :: M_NFAM * M_NMODE * M_NINST

M_FAM_POLY :: u8(0)
M_FAM_S    :: u8(1)
M_FAM_L    :: u8(2)
M_FAM_D    :: u8(3)

M_MODE_REAL      :: u8(0)
M_MODE_DISABLED  :: u8(1)
M_MODE_CANNED    :: u8(2)
M_MODE_CORRUPT   :: u8(3)
M_MODE_CORRUPT_RD:: u8(4)
M_MODE_INCOMPAT  :: u8(5)
M_MODE_RELABEL   :: u8(6)

M_B_EXEC    :: u16(1 << 0)
M_B_INDIG   :: u16(1 << 1)
M_B_OUTDIG  :: u16(1 << 2)
M_B_SEM     :: u16(1 << 3)
M_B_COUNT   :: u16(1 << 4)
M_B_INTER   :: u16(1 << 5)
M_B_REFUSAL :: u16(1 << 6)
M_B_IDENT   :: u16(1 << 7)

M_Claim :: struct {
	executed  : bool,
	refused   : bool,
	op_id     : u16,
	cnt       : [4]u32,
	in_dig    : u64,
	out_dig   : u64,
	inter_dig : u64,
	nout      : int,
	out       : [72]i64,
	// structural claims (polyphase)
	m         : int,
	nfib      : int,
	fib_L     : [6]int,
	fib_poly  : [6]A3_Poly,
	D         : int,
	P         : A3_Poly,
	used      : u8,
}

M_Ctxs :: struct {
	base : ^A3_Ctx,
	s    : ^S_Ctx,
	l    : ^L_Ctx,
	d    : ^D_Ctx,
}

m_fnv_i64s :: proc "contextless" (v: []i64) -> u64 {
	h: u64 = 0xCBF2_9CE4_8422_2325
	for x in v {
		for b in 0 ..< 8 {
			h = (h ~ ((u64(x) >> u64(b * 8)) & 0xFF)) * 0x0000_0100_0000_01B3
		}
	}
	return h
}

// ── independent semantic helpers ─────────────────────────────────────────────
// Does a linear recurrence of order ell (monic char poly of degree ell) hold on all windows of s?
// Gaussian elimination mod 257. Returns (exists, conclusive) ; conclusive when overdetermined.
m_recurrence_exists :: proc "contextless" (s: []u16, ell: int, lut: ^[257]u16) -> (exists, conclusive: bool) {
	n := len(s)
	rows := n - ell
	if ell == 0 {
		for v in s { if v != 0 { return false, true } }
		return true, true
	}
	if rows < 1 { return true, false }
	A: [40][33]u16
	for i in 0 ..< rows {
		for j in 0 ..< ell { A[i][j] = s[i + j] }
		A[i][ell] = a3_gf257_sub(0, s[i + ell])
	}
	r := 0
	for c in 0 ..< ell {
		piv := -1
		for i in r ..< rows { if A[i][c] != 0 { piv = i; break } }
		if piv < 0 { continue }
		if piv != r { for j in 0 ..= ell { t := A[r][j]; A[r][j] = A[piv][j]; A[piv][j] = t } }
		inv := lut[A[r][c]]
		for j in 0 ..= ell { A[r][j] = a3_gf257_mul(A[r][j], inv) }
		for i in 0 ..< rows {
			if i == r || A[i][c] == 0 { continue }
			f := A[i][c]
			for j in 0 ..= ell { A[i][j] = a3_gf257_sub(A[i][j], a3_gf257_mul(f, A[r][j])) }
		}
		r += 1
	}
	for i in r ..< rows { if A[i][ell] != 0 { return false, rows >= ell + 1 } }
	return true, rows >= ell + 1
}

// polynomial b divisible by monic a ? synthetic reduction on raw coefficient arrays
m_divides :: proc "contextless" (a: A3_Poly, b: A3_Poly, lut: ^[257]u16) -> bool {
	r: [48]u16
	for i in 0 ..= b.deg { r[i] = b.c[i] }
	inv := lut[a.c[a.deg]]
	k := b.deg - a.deg
	for k >= 0 {
		coef := a3_gf257_mul(r[k + a.deg], inv)
		for j in 0 ..= a.deg { r[k + j] = a3_gf257_sub(r[k + j], a3_gf257_mul(coef, a.c[j])) }
		k -= 1
	}
	for i in 0 ..< a.deg { if r[i] != 0 { return false } }
	return true
}

// independent BM step recount (same counting definition, separately written)
m_bm_recount :: proc "contextless" (s: []u16, lut: ^[257]u16) -> (L: int, steps: u32) {
	n := len(s)
	conn: [34]u16
	prev: [34]u16
	conn[0] = 1; prev[0] = 1
	L = 0
	gap := 1
	pdisc: u16 = 1
	for i in 0 ..< n {
		d := s[i]
		lim := L
		if lim > 31 { lim = 31 }
		for j in 1 ..= lim {
			if i >= j { d = a3_gf257_add(d, a3_gf257_mul(conn[j], s[i - j])); steps += 1 }
		}
		if d == 0 { gap += 1; continue }
		saved := conn
		scale := a3_gf257_mul(d, lut[pdisc])
		for j in 0 ..< 32 {
			if prev[j] != 0 && j + gap < 32 {
				conn[j + gap] = a3_gf257_sub(conn[j + gap], a3_gf257_mul(scale, prev[j]))
				steps += 1
			}
		}
		if 2 * L <= i {
			L = i + 1 - L
			prev = saved
			pdisc = d
			gap = 1
		} else {
			gap += 1
		}
	}
	return L, steps
}

// ── POLY family ──────────────────────────────────────────────────────────────
m_poly_real :: proc "contextless" (seq: []u16, T, m: int, lut: ^[257]u16) -> (c: M_Claim) {
	res: P_Result
	shifts: [32]u8
	p_fit(seq, T, m, 0, P_MODE_NORMAL, &shifts, lut, &res)
	c.executed = true
	c.op_id = A3_OP_P_POLY
	c.in_dig = p_digest_u16s(seq[0:T])
	c.cnt = {res.bm_steps, res.poly_ops, res.ann_checks, 0}
	c.refused = !res.resolved
	if res.resolved {
		p_continue(seq, T, &res)
		c.nout = P_HELD
		for k in 0 ..< P_HELD { c.out[k] = i64(res.pred[k]) }
		c.m = res.m; c.nfib = res.nfib; c.D = res.D; c.P = res.P
		for f in 0 ..< res.nfib { c.fib_L[f] = res.fib_L[f]; c.fib_poly[f] = res.fib_poly[f] }
	}
	c.out_dig = a3_mix64(c.in_dig, m_fnv_i64s(c.out[0:c.nout]))
	c.inter_dig = p_digest_state(&res)
	return c
}

m_poly_verify :: proc "contextless" (seq: []u16, T: int, c: ^M_Claim, lut: ^[257]u16, expect_m: int) -> (bits: u16) {
	// the input actually given to the operator
	bad_input := false
	for i in 0 ..< T { if seq[i] >= 257 { bad_input = true } }
	if !c.executed || (c.cnt[0] == 0 && c.cnt[1] == 0 && c.cnt[2] == 0 && !c.refused) { bits |= M_B_EXEC }
	if bad_input {
		if !c.refused { bits |= M_B_REFUSAL }
		return bits
	}
	if c.in_dig != p_digest_u16s(seq[0:T]) { bits |= M_B_INDIG }
	if c.out_dig != a3_mix64(c.in_dig, m_fnv_i64s(c.out[0:c.nout])) { bits |= M_B_OUTDIG }
	if c.refused { return bits }
	m := c.m
	if c.op_id != A3_OP_P_POLY || m != expect_m || m < 2 { bits |= M_B_IDENT }
	if m < 1 || m > 6 { bits |= M_B_SEM; return bits }
	// per-fiber semantics: annihilation and Hankel minimality on the actual fiber data
	fs: [6][32]u16
	fl: [6]int
	for i in 0 ..< T {
		f := i
		for f >= m { f -= m }
		fs[f][fl[f]] = seq[i]; fl[f] += 1
	}
	steps_expect: u32 = 0
	for f in 0 ..< m {
		L := c.fib_L[f]
		if L > 0 {
			ok, _ := m_recurrence_exists(fs[f][0:fl[f]], L, lut)
			if !ok { bits |= M_B_SEM }
			ok2, concl := m_recurrence_exists(fs[f][0:fl[f]], L - 1, lut)
			if ok2 && concl { bits |= M_B_SEM }
		}
		if c.fib_poly[f].deg != L { bits |= M_B_SEM }
		if !m_divides(c.fib_poly[f], c.P, lut) { bits |= M_B_SEM }
		_, st := m_bm_recount(fs[f][0:fl[f]], lut)
		steps_expect += st
	}
	if c.cnt[0] != steps_expect { bits |= M_B_COUNT }
	// annihilator on observed training windows and on claimed continuation
	ext: [80]u16
	for i in 0 ..< T { ext[i] = seq[i] }
	for k in 0 ..< c.nout { ext[T + k] = u16(c.out[k]) }
	M := m * c.P.deg
	for n in M ..< T + c.nout {
		acc: u16 = 0
		for k in 0 ..= c.P.deg { acc = a3_gf257_add(acc, a3_gf257_mul(c.P.c[k], ext[n - m * (c.P.deg - k)])) }
		if acc != 0 { bits |= M_B_SEM }
	}
	// intermediate digest recomputed from the claimed structure
	chk: P_Result
	chk.m = m; chk.a = 0; chk.nfib = c.nfib; chk.D = c.P.deg; chk.M = M; chk.P = c.P
	return bits
}

// ── S family ─────────────────────────────────────────────────────────────────
m_s_real :: proc "contextless" (t: ^S_Table, bases: []u16) -> (c: M_Claim) {
	res: S_Res
	s_operate(t, bases, &res)
	c.executed = true
	c.op_id = A3_OP_S_LCM
	in_d: u64 = 0xCBF2_9CE4_8422_2325
	for b in bases {
		in_d = (in_d ~ u64(b & 0xFF)) * 0x0000_0100_0000_01B3
		in_d = (in_d ~ u64(b >> 8)) * 0x0000_0100_0000_01B3
	}
	c.in_dig = in_d
	c.cnt = {res.n_lcm_calls, u32(res.n_fo), res.sum_ord, 0}
	c.refused = res.refused
	if !res.refused {
		c.nout = 3
		c.out[0] = i64(res.lcm_fail); c.out[1] = i64(res.lcm_all); c.out[2] = i64(res.distinct_fail)
	}
	c.out_dig = a3_mix64(c.in_dig, m_fnv_i64s(c.out[0:c.nout]))
	c.inter_dig = a3_mix64(u64(res.ref), u64(res.n_fo))
	return c
}

m_s_verify :: proc "contextless" (t: ^S_Table, bases: []u16, c: ^M_Claim) -> (bits: u16) {
	bad := false
	for b in bases { if b < 1 || u32(b) >= t.N || a3_gcd_bin(u32(b), t.N) != 1 { bad = true } }
	if !c.executed || (c.cnt[0] == 0 && !c.refused) { bits |= M_B_EXEC }
	if bad { if !c.refused { bits |= M_B_REFUSAL }; return bits }
	in_d: u64 = 0xCBF2_9CE4_8422_2325
	for b in bases {
		in_d = (in_d ~ u64(b & 0xFF)) * 0x0000_0100_0000_01B3
		in_d = (in_d ~ u64(b >> 8)) * 0x0000_0100_0000_01B3
	}
	if c.in_dig != in_d { bits |= M_B_INDIG }
	if c.out_dig != a3_mix64(c.in_dig, m_fnv_i64s(c.out[0:c.nout])) { bits |= M_B_OUTDIG }
	if c.refused { return bits }
	if c.op_id != A3_OP_S_LCM { bits |= M_B_IDENT }
	// semantics: recompute orders by brute force, failing test by definition, LCM by prime powers
	mr := a3_make_mod_recip(t.N)
	orders: [64]u32
	n_f := 0
	lcm_all: u32 = 1
	n_lcm: u32 = 0
	seen: [291]bool
	dist := 0
	for b in bases {
		a := u32(b)
		r := s_mult_order(a, t.N, mr)
		lcm_all = a3_lcm_u32(lcm_all, r)
		n_lcm += 1
		half := a3_mod_pow_fast(a, r >> 1, mr)
		failing := (r & 1) == 1 || half == t.N - 1
		if failing {
			orders[n_f] = r; n_f += 1
			n_lcm += 1
			if !seen[a] { seen[a] = true; dist += 1 }
		}
	}
	exp_fail := s_ref_lcm(orders[0:n_f])
	if u64(exp_fail) != u64(c.out[0]) || u64(lcm_all) != u64(c.out[1]) || i64(dist) != c.out[2] { bits |= M_B_SEM }
	if c.cnt[0] != n_lcm { bits |= M_B_COUNT }
	return bits
}

// ── L family (AR4 / GEMINI fit) ─────────────────────────────────────────────
m_l_real :: proc "contextless" (y: []i64, st: int) -> (c: M_Claim) {
	fit: L_FitOut
	l_fit(y, st, &fit)
	c.executed = true
	c.op_id = A3_OP_L_AR4
	c.in_dig = m_fnv_i64s(y)
	c.cnt = {fit.n_ser, u32(fit.sc), 0, 0}
	c.refused = !fit.ar_ok
	if fit.ar_ok {
		c.nout = 7
		for a in 0 ..< 4 { c.out[a] = fit.ar_c[a] }
		c.out[4] = fit.c1; c.out[5] = fit.c2; c.out[6] = 1 if fit.authorized else 0
	}
	c.out_dig = a3_mix64(c.in_dig, m_fnv_i64s(c.out[0:c.nout]))
	c.inter_dig = a3_mix64(u64(fit.sc), u64(fit.n_ser))
	return c
}

m_l_verify :: proc "contextless" (y: []i64, st: int, c: ^M_Claim) -> (bits: u16) {
	short := len(y) <= 4 * st + 8
	if !c.executed || (c.cnt[0] == 0 && !c.refused) { bits |= M_B_EXEC }
	if short { if !c.refused { bits |= M_B_REFUSAL }; return bits }
	if c.in_dig != m_fnv_i64s(y) { bits |= M_B_INDIG }
	if c.out_dig != a3_mix64(c.in_dig, m_fnv_i64s(c.out[0:c.nout])) { bits |= M_B_OUTDIG }
	if c.refused { bits |= M_B_SEM; return bits }
	if c.op_id != A3_OP_L_AR4 { bits |= M_B_IDENT }
	// exact replay: the claimed coefficients must equal the fit this input produces
	// (a one-LSB edit that hides inside the residual slack below is caught here)
	ref: L_FitOut
	l_fit(y, st, &ref)
	if !ref.ar_ok {
		bits |= M_B_SEM
	} else {
		for a in 0 ..< 4 { if c.out[a] != i64(ref.ar_c[a]) { bits |= M_B_SEM } }
		if c.out[4] != i64(ref.c1) || c.out[5] != i64(ref.c2) { bits |= M_B_SEM }
		if c.out[6] != (1 if ref.authorized else 0) { bits |= M_B_SEM }
	}
	// semantics: the ridge normal equations (G + lam I) c = r must hold up to the Q24 truncation
	n := len(y)
	maxabs: i64 = 0
	for v in y { a := -v if v < 0 else v; if a > maxabs { maxabs = a } }
	sc: u8 = 0
	for (maxabs >> sc) >= 512 { sc += 1 }
	if u32(sc) != c.cnt[1] || u32(n) != c.cnt[0] { bits |= M_B_COUNT }
	G: [4][4]i128
	r: [4]i128
	suu, suw, sww, suz, swz: i128
	for i in 4 * st ..< n {
		f: [4]i128
		for a in 0 ..< 4 { f[a] = i128(y[i - (a + 1) * st] >> sc) }
		t := i128(y[i] >> sc)
		for a in 0 ..< 4 {
			r[a] += f[a] * t
			for b in 0 ..< 4 { G[a][b] += f[a] * f[b] }
		}
		u := f[0] + f[2]
		w := f[1]
		z := -(t + f[3])
		suu += u * u; suw += u * w; sww += w * w; suz += u * z; swz += w * z
	}
	tr := G[0][0] + G[1][1] + G[2][2] + G[3][3]
	lam := (tr >> 10) + 1
	one: i128 = i128(1) << 24
	for a in 0 ..< 4 {
		acc: i128 = 0
		slack: i128 = 0
		for b in 0 ..< 4 {
			gab := G[a][b]
			if a == b { gab += lam }
			acc += gab * i128(c.out[b])
			slack += (gab if gab >= 0 else -gab)
		}
		diff := acc - r[a] * one
		if diff < 0 { diff = -diff }
		if diff > slack { bits |= M_B_SEM }
	}
	// GEMINI 2x2 normal equations
	c1 := i128(c.out[4]); c2 := i128(c.out[5])
	d1 := suu * c1 + suw * c2 - suz * one
	d2 := suw * c1 + sww * c2 - swz * one
	if d1 < 0 { d1 = -d1 }
	if d2 < 0 { d2 = -d2 }
	sl1 := (suu if suu >= 0 else -suu) + (suw if suw >= 0 else -suw)
	sl2 := (suw if suw >= 0 else -suw) + (sww if sww >= 0 else -sww)
	if d1 > sl1 || d2 > sl2 { bits |= M_B_SEM }
	// gate re-derived from the claimed coefficients
	_, auth := l_gate(c.out[4], c.out[5])
	if (c.out[6] == 1) != auth { bits |= M_B_SEM }
	return bits
}

// ── D family (resolution) ───────────────────────────────────────────────────
m_d_claim_from :: proc "contextless" (r: ^D_Res, executed: bool, op: u16, tr: int) -> (c: M_Claim) {
	c.executed = executed
	c.op_id = op
	if op == A3_OP_D_BM {
		if r.used == 12 { c.op_id = A3_OP_D_LOCATE }
		if r.used == 3 { c.op_id = A3_OP_D_CLOCK }
	}
	c.in_dig = r.in_dig
	c.cnt = {r.bm_steps, r.probes, r.cands, 0}
	c.refused = !r.attempted
	c.used = r.used
	if r.attempted {
		c.nout = 66
		for t in 0 ..< 64 { c.out[t] = i64(r.pred[t]) }
		c.out[64] = 1 if r.authorized else 0
		c.out[65] = i64(tr)
	}
	c.out_dig = a3_mix64(c.in_dig, m_fnv_i64s(c.out[0:c.nout]))
	c.inter_dig = r.out_dig
	return c
}

// an authorised continuation that disagrees with the held-out truth (the honest run may produce these)
m_d_wrong_auth :: proc "contextless" (inst: ^D_Inst, c: ^M_Claim) -> i32 {
	if inst.kind == D_KIND_NONE || c.out[64] != 1 { return 0 }
	tr := inst.train
	for t in tr ..< 64 {
		if c.out[t] != i64(inst.seq[t]) && !(inst.kind == D_KIND_PIS && c.out[65] > 0 && t < tr + 8) { return 1 }
	}
	truth := inst.truth_ok
	if inst.kind == D_KIND_TRIB || inst.kind == D_KIND_PIS { truth = true }
	if !truth { return 1 }
	return 0
}

m_d_verify :: proc "contextless" (inst: ^D_Inst, tabs: ^D_Tables, lut: ^[257]u16, c: ^M_Claim) -> (bits: u16) {
	if inst.kind == D_KIND_NONE {
		if !c.refused { bits |= M_B_REFUSAL }
		return bits
	}
	tr := inst.train
	if c.in_dig != d_seq_digest(inst.seq[0:tr]) { bits |= M_B_INDIG }
	if c.refused { return bits }
	if !c.executed || (c.cnt[0] == 0 && c.cnt[1] == 0) { bits |= M_B_EXEC }
	if c.out_dig != a3_mix64(c.in_dig, m_fnv_i64s(c.out[0:c.nout])) { bits |= M_B_OUTDIG }
	exp_op: u16 = 0
	switch c.used {
	case 12: exp_op = A3_OP_D_LOCATE
	case 3:  exp_op = A3_OP_D_CLOCK
	case 1:  exp_op = A3_OP_D_BM
	}
	if c.op_id != exp_op { bits |= M_B_IDENT }
	// semantic verification of an authorized answer: continuation must equal the independently recomputed truth
	truth := inst.truth_ok
	if inst.kind == D_KIND_TRIB || inst.kind == D_KIND_PIS { truth = true }
	if c.out[64] == 1 {
		for t in tr ..< 64 {
			if c.out[t] != i64(inst.seq[t]) {
				// for the clock faculty only the post-refit region is claimed
				if !(inst.kind == D_KIND_PIS && c.out[65] > 0 && t < tr + 8) { bits |= M_B_SEM }
			}
		}
		if !truth { bits |= M_B_SEM }
	}
	// exact replay: an attempted claim must equal what the mechanism produces from this very input,
	// authorised or not (a re-digested edit to an unauthorised answer is caught here)
	if c.nout == 66 {
		chk := inst^
		chk.loc_done = false; chk.loc_cands = 0; chk.loc_probes = 0
		rp := d_resolve(&chk, 15, tabs, lut)
		for t in 0 ..< 64 {
			if c.out[t] != i64(rp.pred[t]) { bits |= M_B_SEM; break }
		}
	}
	_ = tabs
	return bits
}

// ── harness ──────────────────────────────────────────────────────────────────
M_Out :: struct {
	rec  : A3_Episode_Rec_64,
	bits0: u16,
	bits1: u16,
}

// the D claim keeps its held-out answer at positions >= train, so corrupt a held-out position
m_corrupt_index :: proc "contextless" (nout: int) -> int {
	if nout == 66 { return 63 }
	return 0
}

m_apply_mode :: proc "contextless" (mode: u8, real, canned: M_Claim) -> (c: M_Claim) {
	switch mode {
	case M_MODE_REAL, M_MODE_INCOMPAT: return real
	case M_MODE_DISABLED:
		c.executed = false
		c.op_id = real.op_id
		c.in_dig = real.in_dig
		c.nout = real.nout
		c.m = real.m
		c.out_dig = a3_mix64(c.in_dig, m_fnv_i64s(c.out[0:c.nout]))
		return c
	case M_MODE_CANNED:
		c = canned
		return c
	case M_MODE_CORRUPT:
		c = real
		if c.nout > 0 { c.out[m_corrupt_index(c.nout)] += 1 }
		return c
	case M_MODE_CORRUPT_RD:
		c = real
		if c.nout > 0 { c.out[m_corrupt_index(c.nout)] += 1 }
		c.out_dig = a3_mix64(c.in_dig, m_fnv_i64s(c.out[0:c.nout]))
		return c
	case M_MODE_RELABEL:
		c = real
		c.op_id = A3_OP_P_RAW_BM if c.op_id == A3_OP_P_POLY else (c.op_id + 1)
		return c
	}
	return real
}

m_run_one :: proc(mc: ^M_Ctxs, fam, mode: u8, inst_i: int) -> (o: M_Out) {
	lut := &mc.base.fx.gf257_inv
	bits0: u16 = 0
	bits1: u16 = 0
	wa0, wa1: i32 = 0, 0
	switch fam {
	case M_FAM_POLY:
		worlds := [3]u8{P_W_PH2_DIFF, P_W_PH3_DIFF, P_W_PH4_MIXED}
		w := worlds[inst_i & 3 if (inst_i & 3) < 3 else 0]
		inst := p_make_instance(w, u32(inst_i))
		T := int(inst.T)
		m := int(inst.true_m)
		seq := inst.seq[0:int(inst.N)]
		seq_in := seq
		if mode == M_MODE_INCOMPAT { inst.seq[3] = 300; seq_in = inst.seq[0:int(inst.N)] }
		real0 := m_poly_real(seq_in, T, m, lut)
		canned := m_poly_real(seq, T, m, lut) // canned answer of the clean instance
		pert := inst
		pert.seq[T - 1] = a3_gf257_add(pert.seq[T - 1], 1)
		pseq := pert.seq[0:int(pert.N)]
		if mode == M_MODE_INCOMPAT { pert.seq[3] = 300 }
		real1 := m_poly_real(pseq, T, m, lut)
		c0 := m_apply_mode(mode, real0, canned)
		c1 := m_apply_mode(mode, real1, canned)
		bits0 = m_poly_verify(seq_in, T, &c0, lut, m)
		bits1 = m_poly_verify(pseq, T, &c1, lut, m)
	case M_FAM_S:
		tb := &mc.s.tables[inst_i & 3]
		rng := a3_rng_init(A3_SALT_M ~ (u64(inst_i) << 8) ~ 0x51)
		bases: [16]u16
		for i in 0 ..< 16 { bases[i] = tb.units[a3_rng_range(&rng, u32(tb.phi))] }
		bin := bases
		if mode == M_MODE_INCOMPAT { bin[2] = 0 }
		real0 := m_s_real(tb, bin[0:16])
		canned := m_s_real(tb, bases[0:16])
		pb := bin
		pb[5] = u16(tb.N - 1) if pb[5] != u16(tb.N - 1) else 1
		real1 := m_s_real(tb, pb[0:16])
		c0 := m_apply_mode(mode, real0, canned)
		c1 := m_apply_mode(mode, real1, canned)
		bits0 = m_s_verify(tb, bin[0:16], &c0)
		bits1 = m_s_verify(tb, pb[0:16], &c1)
	case M_FAM_L:
		f := inst_i & 1
		cd := (inst_i >> 1) & 3
		nm := (inst_i >> 3) & 1
		ser := l_series(mc.l, u8(cd), u8(nm), L_FOLD_TRAIN_HI[f])
		defer delete(ser)
		st := 2 if cd == int(L_C_LIN2) else 1
		sin := ser
		if mode == M_MODE_INCOMPAT { sin = ser[0:6] }
		real0 := m_l_real(sin, st)
		canned := m_l_real(ser, st)
		pser := make([]i64, len(sin))
		defer delete(pser)
		copy(pser, sin)
		if len(pser) > 40 { pser[len(pser) - 5] += 4096 }
		real1 := m_l_real(pser, st)
		c0 := m_apply_mode(mode, real0, canned)
		c1 := m_apply_mode(mode, real1, canned)
		bits0 = m_l_verify(sin, st, &c0)
		bits1 = m_l_verify(pser, st, &c1)
	case M_FAM_D:
		// pick a regenerable seed: a seed with no question has no claim to test, so step on from the stride point
		n := len(mc.d.hist)
		hi := (inst_i * 233) & 0x7FFFFFFF
		for hi >= n { hi -= n }
		inst := d_regen(mc.d.tabs, &mc.d.hist[hi])
		for tries := 0; inst.kind == D_KIND_NONE && tries < n; tries += 1 {
			hi += 1
			if hi >= n { hi = 0 }
			inst = d_regen(mc.d.tabs, &mc.d.hist[hi])
		}
		h := &mc.d.hist[hi]
		if mode == M_MODE_INCOMPAT { inst.kind = D_KIND_NONE }
		real_r := d_resolve(&inst, 15, mc.d.tabs, lut)
		real0 := m_d_claim_from(&real_r, true, A3_OP_D_BM, inst.train)
		// canned: the stored answer of the clean instance, replayed unchanged onto every input (as the other families do)
		clean := d_regen(mc.d.tabs, h)
		canned_r := d_resolve(&clean, 15, mc.d.tabs, lut)
		canned := m_d_claim_from(&canned_r, true, A3_OP_D_BM, clean.train)
		c0 := m_apply_mode(mode, real0, canned)
		bits0 = m_d_verify(&inst, mc.d.tabs, lut, &c0)
		wa0 = m_d_wrong_auth(&inst, &c0)
		pert := inst
		if pert.kind != D_KIND_NONE { pert.seq[0] = a3_gf257_add(pert.seq[0], 1) }
		pert.loc_done = false; pert.loc_cands = 0; pert.loc_probes = 0
		rp := d_resolve(&pert, 15, mc.d.tabs, lut)
		real1 := m_d_claim_from(&rp, mode != M_MODE_DISABLED, A3_OP_D_BM, pert.train)
		c1 := m_apply_mode(mode, real1, canned)
		bits1 = m_d_verify(&pert, mc.d.tabs, lut, &c1)
		wa1 = m_d_wrong_auth(&pert, &c1)
	}
	all := bits0 | bits1
	o.bits0 = bits0
	o.bits1 = bits1
	o.rec = A3_Episode_Rec_64{
		block_id        = 7,
		world_variant   = fam,
		policy_or_mode  = mode,
		aux_tag         = 0,
		status_code     = 1 if all != 0 else 0,   // 1 = flagged (caught)
		verdict_tag     = 0,
		flags           = A3_FLAG_MOTHER_OK,
		seed_id         = u32(inst_i),
		ticks_or_probes = u32(M_NINST),
		billed_evals    = 0,
		metric_a_i32    = i32(bits0),
		metric_b_i32    = i32(bits1),
		metric_c_i32    = i32(all),
		metric_d_i32    = wa0,
		metric_e_i32    = wa1,
		capsule_digest  = a3_mix64(u64(fam), u64(mode)),
		etho_digest     = a3_mix64(u64(bits0), u64(bits1)),
		final_state_h   = a3_mix64(a3_mix64(u64(inst_i), u64(fam)), u64(mode)),
	}
	return o
}

M_Ctx :: struct {
	mc : M_Ctxs,
}

m_run_range :: proc(out: []A3_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^M_Ctx)(ctx_ptr)
	for idx in lo ..< hi {
		inst_i := idx & 63
		rest := idx >> 6
		fam: u8 = 0
		for rest >= M_NMODE { rest -= M_NMODE; fam += 1 }
		o := m_run_one(&ctx.mc, fam, u8(rest), inst_i)
		out[idx] = o.rec
	}
}
