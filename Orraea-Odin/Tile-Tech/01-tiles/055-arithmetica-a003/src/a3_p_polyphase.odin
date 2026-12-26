package arithmetica_a003

// ============================================================================
// ARITHMETICA-a003 · Chamber P (B2-R): genuine POLYPHASE BM-LCM
// For each candidate multiplicity m and alignment a: partition the training
// prefix into m synchronized fibers, run Berlekamp-Massey over GF(257) on each
// fiber, take the polynomial LCM of the fiber characteristic polynomials, build
// the interleaved annihilator P(x^m), continue autonomously over 48 held-out
// positions. The interval eye (Stern-Brocot) is a SEPARATE operator.
// No division or remainder operators in this file (hot file).
// ============================================================================

P_SEEDS    :: 512
P_N_WORLDS :: 7
P_N_ARMS   :: 9
P_TOTAL    :: P_SEEDS * P_N_WORLDS * P_N_ARMS
P_HELD     :: 48
P_MAXN     :: 80

P_W_PH2_DIFF    :: u8(0)
P_W_PH3_DIFF    :: u8(1)
P_W_PH3_SHARED  :: u8(2)
P_W_PH4_MIXED   :: u8(3)
P_W_STURM       :: u8(4)
P_W_RANDOMSEQ   :: u8(5)
P_W_COUNTERFEIT :: u8(6)

P_A_RAW_BM      :: u8(0)
P_A_INTERVAL    :: u8(1)
P_A_POLY_KNOWN  :: u8(2)
P_A_POLY_UNK    :: u8(3)
P_A_WRONG_M     :: u8(4)
P_A_RAND_PART   :: u8(5)
P_A_BM_OFF      :: u8(6)
P_A_LCM_OFF     :: u8(7)
P_A_FIBERREC    :: u8(8)

// refusal / verdict codes used in verdict_tag (chamber P)
P_VD_CLAIMED          :: u8(0)
P_VD_FIBER_UNRESOLVED :: u8(1) // some fiber has 2L+1 > fiber length
P_VD_INSUFF_HISTORY   :: u8(2) // LCM degree exceeds shortest fiber
P_VD_TRAIN_CHECK_FAIL :: u8(3) // annihilator fails on training positions
P_VD_NO_CHECK_ROOM    :: u8(4) // no training position beyond M to verify the annihilator
P_VD_INCOMPATIBLE     :: u8(5) // input domain not accepted by operator (eye needs bits)
P_VD_NO_PHASE_KNOWN   :: u8(6) // known-phase arm on a world with no phase structure
P_VD_NO_CANDIDATE     :: u8(7) // unknown-alignment search found no resolved candidate
P_VD_EYE_EMPTY        :: u8(8) // Stern-Brocot interval empty

P_FibRec :: struct {
	deg  : u8,
	pad  : u8,
	c    : [4]u16,
	init : [4]u16,
	c2   : [4]u16,
}

P_InstRec :: struct {
	world  : u8,
	pad    : u8,
	seed   : u16,
	T      : u8,
	N      : u8,
	true_m : u8,
	nfib   : u8,
	fibs   : [4]P_FibRec,
	seq    : [80]u16,
}
#assert(size_of(P_InstRec) == 272)

P_Cand :: struct {
	m, a     : int,
	resolved : bool,
	cost     : int,
	code     : u8,
}

P_Result :: struct {
	resolved   : bool,
	code       : u8,
	m, a       : int,
	mode       : int,
	nfib       : int,
	fib_len    : [6]int,
	fib_L      : [6]int,
	fib_C      : [6][32]u16,
	fib_ok     : [6]bool,
	fib_poly   : [6]A3_Poly,
	lcm_gcd    : [6]A3_Poly,
	lcm_poly   : [6]A3_Poly,
	D          : int,
	M          : int,
	P          : A3_Poly,
	n_checks   : int,
	pred       : [48]u16,
	n_pred     : int,
	bm_steps   : u32,
	poly_ops   : u32,
	ann_checks : u32,
	cost       : int,
	cands      : [21]P_Cand,
	n_cands    : int,
	eye_p, eye_q : u32,
}

P_MODE_NORMAL   :: 0
P_MODE_BM_OFF   :: 1
P_MODE_LCM_OFF  :: 2
P_MODE_RANDPART :: 3
P_MODE_FIBERREC :: 4

@(private)
p_mod_small :: #force_inline proc "contextless" (x, m: int) -> int {
	r := x
	for r >= m { r -= m }
	return r
}

// Berlekamp-Massey over GF(257) with step counting (same algorithm as the a002 operator).
a3_bm_counted :: proc "contextless" (s: []u16, lut: ^[257]u16, steps: ^u32) -> (L: int, C: [32]u16) {
	n := len(s)
	if n > 64 { n = 64 }
	B: [32]u16
	T: [32]u16
	C[0] = 1
	B[0] = 1
	L = 0
	m := 1
	b: u16 = 1
	for i in 0 ..< n {
		d: u16 = s[i]
		lim := L
		if lim > 31 { lim = 31 }
		for j in 1 ..= lim {
			if i >= j {
				d = a3_gf257_add(d, a3_gf257_mul(C[j], s[i - j]))
				steps^ += 1
			}
		}
		if d == 0 {
			m += 1
		} else {
			T = C
			coef := a3_gf257_mul(d, lut[b])
			for j in 0 ..< 32 {
				if B[j] != 0 && j + m < 32 {
					C[j + m] = a3_gf257_sub(C[j + m], a3_gf257_mul(coef, B[j]))
					steps^ += 1
				}
			}
			if (L << 1) <= i {
				L = i + 1 - L
				B = T
				b = d
				m = 1
			} else {
				m += 1
			}
		}
	}
	return L, C
}

// ── Instance generation ─────────────────────────────────────────────────────
p_make_instance :: proc "contextless" (world: u8, seed: u32) -> (inst: P_InstRec) {
	inst.world = world
	inst.seed = u16(seed)
	rng := a3_rng_init(A3_SALT_P ~ (u64(world) << 32) ~ u64(seed))
	T, m, nf: int
	degs := [4]int{0, 0, 0, 0}
	shared := false
	counterfeit := false
	switch world {
	case P_W_PH2_DIFF:    T = 10; m = 2; nf = 2; degs = {2, 1, 0, 0}
	case P_W_PH3_DIFF:    T = 18; m = 3; nf = 3; degs = {2, 1, 2, 0}
	case P_W_PH3_SHARED:  T = 18; m = 3; nf = 3; degs = {2, 2, 2, 0}; shared = true
	case P_W_PH4_MIXED:   T = 32; m = 4; nf = 4; degs = {1, 1, 2, 2}
	case P_W_STURM:       T = 24; m = 0; nf = 0
	case P_W_RANDOMSEQ:   T = 24; m = 0; nf = 0
	case P_W_COUNTERFEIT: T = 10; m = 2; nf = 2; degs = {2, 1, 0, 0}; counterfeit = true
	}
	N := T + P_HELD
	inst.T = u8(T)
	inst.N = u8(N)
	inst.true_m = u8(m)
	inst.nfib = u8(nf)

	if world == P_W_STURM {
		c := u64(1 + (seed & 31))
		inst.fibs[0].init[0] = u16(c)
		D := c * c + 4
		prev: u64 = 0
		for n in 0 ..< N {
			nn := u64(n + 1)
			x := a3_isqrt_u128(u128(nn * nn * D))
			f := (u64(x) - nn * c) >> 1
			inst.seq[n] = u16(f - prev)
			prev = f
		}
		return inst
	}
	if world == P_W_RANDOMSEQ {
		for n in 0 ..< N { inst.seq[n] = u16(a3_rng_range(&rng, 257)) }
		return inst
	}

	// polynomial worlds: draw parameters
	for f in 0 ..< nf {
		inst.fibs[f].deg = u8(degs[f])
		for j in 0 ..< degs[f] {
			inst.fibs[f].c[j]    = u16(1 + a3_rng_range(&rng, 256))
			inst.fibs[f].init[j] = u16(1 + a3_rng_range(&rng, 256))
			inst.fibs[f].c2[j]   = u16(1 + a3_rng_range(&rng, 256))
		}
	}
	if shared {
		for f in 1 ..< nf {
			inst.fibs[f].c = inst.fibs[0].c
		}
	}
	// position-wise generation
	r := 0
	k := 0
	for n in 0 ..< N {
		fb := inst.fibs[r]
		d := int(fb.deg)
		if k < d {
			inst.seq[n] = fb.init[k]
		} else {
			acc: u16 = 0
			use2 := counterfeit && n >= T + 4
			for j in 0 ..< d {
				cj := fb.c2[j] if use2 else fb.c[j]
				acc = a3_gf257_add(acc, a3_gf257_mul(cj, inst.seq[n - m * (d - j)]))
			}
			inst.seq[n] = 0 if acc == 0 else (257 - acc)
		}
		r += 1
		if r == m { r = 0; k += 1 }
	}
	return inst
}

// ── Polyphase fit (training data only) ──────────────────────────────────────
@(private)
p_fiber_of :: #force_inline proc "contextless" (i, a, m: int) -> int {
	return p_mod_small(i + a, m)
}

p_fit :: proc "contextless" (seq: []u16, T, m, a, mode: int, shifts: ^[32]u8, lut: ^[257]u16, res: ^P_Result) {
	res^ = {}
	res.m = m; res.a = a; res.mode = mode
	for i in 0 ..< T { if seq[i] >= 257 { res.code = P_VD_INCOMPATIBLE; return } }
	if m < 1 || m > 6 { res.code = P_VD_FIBER_UNRESOLVED; return }
	res.nfib = m
	fseq: [6][32]u16
	// partition
	blk := 0
	pos_in_blk := 0
	for i in 0 ..< T {
		f: int
		if mode == P_MODE_RANDPART {
			f = p_mod_small(i + a + int(shifts[blk]), m)
		} else {
			f = p_fiber_of(i, a, m)
		}
		fseq[f][res.fib_len[f]] = seq[i]
		res.fib_len[f] += 1
		pos_in_blk += 1
		if pos_in_blk == m { pos_in_blk = 0; blk += 1 }
	}
	all_ok := true
	min_len := 1000
	for f in 0 ..< m {
		ln := res.fib_len[f]
		if ln < min_len { min_len = ln }
		if mode == P_MODE_BM_OFF {
			// BM disabled: fixed order-1 geometric guess from the last two fiber terms
			res.fib_L[f] = 1
			res.fib_C[f][0] = 1
			c1: u16 = 0
			if ln >= 2 && fseq[f][ln - 2] != 0 {
				ratio := a3_gf257_mul(fseq[f][ln - 1], lut[fseq[f][ln - 2]])
				c1 = 0 if ratio == 0 else (257 - ratio)
			}
			res.fib_C[f][1] = c1
		} else {
			L, C := a3_bm_counted(fseq[f][0:ln], lut, &res.bm_steps)
			res.fib_L[f] = L
			res.fib_C[f] = C
		}
		L := res.fib_L[f]
		res.fib_ok[f] = (2 * L + 1) <= ln
		if !res.fib_ok[f] { all_ok = false }
		cc := res.fib_C[f]
		res.fib_poly[f] = a3_bm_to_char_poly(L, &cc)
	}
	if !all_ok { res.code = P_VD_FIBER_UNRESOLVED; return }
	// polynomial LCM across fibers (in fiber order), recording intermediates
	acc := res.fib_poly[0]
	res.lcm_gcd[0] = A3_Poly{deg = 0}
	res.lcm_gcd[0].c[0] = 1
	res.lcm_poly[0] = acc
	if mode == P_MODE_LCM_OFF {
		for f in 1 ..< m { res.lcm_poly[f] = acc; res.lcm_gcd[f] = res.lcm_gcd[0] }
	} else {
		for f in 1 ..< m {
			g := a3_poly_gcd(acc, res.fib_poly[f], lut)
			acc = a3_poly_lcm(acc, res.fib_poly[f], lut)
			res.poly_ops += 1
			res.lcm_gcd[f] = g
			res.lcm_poly[f] = acc
		}
	}
	res.P = acc
	res.D = acc.deg
	res.M = m * res.D
	if mode == P_MODE_FIBERREC {
		res.resolved = true
		return
	}
	if res.D > min_len { res.code = P_VD_INSUFF_HISTORY; return }
	// verify the interleaved annihilator on training positions n in [M, T)
	for n in res.M ..< T {
		acc2: u16 = 0
		for k in 0 ..= res.D {
			acc2 = a3_gf257_add(acc2, a3_gf257_mul(res.P.c[k], seq[n - m * (res.D - k)]))
		}
		res.ann_checks += 1
		res.n_checks += 1
		if acc2 != 0 { res.code = P_VD_TRAIN_CHECK_FAIL; return }
	}
	if res.n_checks < 1 { res.code = P_VD_NO_CHECK_ROOM; return }
	res.resolved = true
}

p_cost :: proc "contextless" (res: ^P_Result) -> int {
	c := res.m
	for f in 0 ..< res.m { c += 2 * res.fib_L[f] }
	return c
}

// autonomous continuation over held-out positions
p_continue :: proc "contextless" (seq: []u16, T: int, res: ^P_Result) {
	h: [80]u16
	for i in 0 ..< T { h[i] = seq[i] }
	m := res.m
	a := res.a
	for k in 0 ..< P_HELD {
		n := T + k
		v: u16 = 0
		if res.mode == P_MODE_FIBERREC {
			f := p_fiber_of(n, a, m)
			L := res.fib_L[f]
			acc: u16 = 0
			for j in 1 ..= L {
				acc = a3_gf257_add(acc, a3_gf257_mul(res.fib_C[f][j], h[n - j * m]))
			}
			v = 0 if acc == 0 else (257 - acc)
		} else {
			acc: u16 = 0
			for kk in 0 ..< res.D {
				acc = a3_gf257_add(acc, a3_gf257_mul(res.P.c[kk], h[n - m * (res.D - kk)]))
			}
			v = 0 if acc == 0 else (257 - acc)
		}
		h[n] = v
		res.pred[k] = v
	}
	res.n_pred = P_HELD
}

// ── Stern-Brocot interval eye (separate operator; binary characteristic words) ─
p_eye :: proc "contextless" (seq: []u16, T: int, res: ^P_Result) -> bool {
	res^ = {}
	res.m = 0
	for i in 0 ..< T {
		if seq[i] > 1 { res.code = P_VD_INCOMPATIBLE; return false }
	}
	// constraints S_n <= n*alpha < S_n + 1 for n = 1..T ; track lo = max S_n/n, hi = min (S_n+1)/n
	lo_p, lo_q: u64 = 0, 1
	hi_p, hi_q: u64 = 1, 1
	s: u64 = 0
	for n in 1 ..= T {
		s += u64(seq[n - 1])
		nn := u64(n)
		// lo candidate s/n ; replace if s*lo_q > lo_p*nn
		if s * lo_q > lo_p * nn { lo_p = s; lo_q = nn }
		// hi candidate (s+1)/n ; replace if (s+1)*hi_q < hi_p*nn
		if (s + 1) * hi_q < hi_p * nn { hi_p = s + 1; hi_q = nn }
	}
	if lo_p * hi_q >= hi_p * lo_q { res.code = P_VD_EYE_EMPTY; return false }
	// simplest fraction p/q with lo <= p/q < hi : smallest q first
	found := false
	fp, fq: u64
	for q in u64(1) ..= 4096 {
		// p = ceil(lo_p*q / lo_q)
		num := lo_p * q
		p := u64(a3_div_i128_pos(i128(num), i128(lo_q)))
		if p * lo_q < num { p += 1 }
		if p * hi_q < hi_p * q {
			fp = p; fq = q; found = true
			break
		}
	}
	if !found { res.code = P_VD_EYE_EMPTY; return false }
	res.eye_p = u32(fp); res.eye_q = u32(fq)
	// continuation b_n = floor((n+1) p / q) - floor(n p / q)
	for k in 0 ..< P_HELD {
		n := u64(T + k)
		f1 := a3_div_i128_pos(i128((n + 1) * fp), i128(fq))
		f0 := a3_div_i128_pos(i128(n * fp), i128(fq))
		res.pred[k] = u16(f1 - f0)
	}
	res.n_pred = P_HELD
	res.resolved = true
	res.bm_steps = u32(T)
	return true
}

// ── Candidate search with unknown multiplicity and alignment ────────────────
p_search_unknown :: proc "contextless" (seq: []u16, T: int, lut: ^[257]u16, res: ^P_Result) {
	best: P_Result
	best_cost := 1 << 30
	have := false
	cands: [21]P_Cand
	nc := 0
	shifts: [32]u8
	tot_bm: u32 = 0
	tot_ops: u32 = 0
	tot_chk: u32 = 0
	for m in 1 ..= 6 {
		for a in 0 ..< m {
			r: P_Result
			p_fit(seq, T, m, a, P_MODE_NORMAL, &shifts, lut, &r)
			tot_bm += r.bm_steps; tot_ops += r.poly_ops; tot_chk += r.ann_checks
			c := 1 << 30
			if r.resolved { c = p_cost(&r) }
			cands[nc] = P_Cand{m = m, a = a, resolved = r.resolved, cost = c if r.resolved else 0, code = r.code}
			nc += 1
			if r.resolved && c < best_cost {
				best_cost = c; best = r; have = true
			}
		}
	}
	if !have {
		res^ = {}
		res.code = P_VD_NO_CANDIDATE
		res.cands = cands; res.n_cands = nc
		res.bm_steps = tot_bm; res.poly_ops = tot_ops; res.ann_checks = tot_chk
		return
	}
	res^ = best
	res.cands = cands; res.n_cands = nc
	res.bm_steps = tot_bm; res.poly_ops = tot_ops; res.ann_checks = tot_chk
	res.cost = best_cost
}

p_raw_bm :: proc "contextless" (seq: []u16, T: int, lut: ^[257]u16, res: ^P_Result) {
	shifts: [32]u8
	p_fit(seq, T, 1, 0, P_MODE_NORMAL, &shifts, lut, res)
}

// ── Digests for the witness ledger ──────────────────────────────────────────
p_digest_u16s :: proc "contextless" (v: []u16) -> u64 {
	h: u64 = 0xCBF2_9CE4_8422_2325
	for x in v {
		h = (h ~ u64(x & 0xFF)) * 0x0000_0100_0000_01B3
		h = (h ~ u64(x >> 8)) * 0x0000_0100_0000_01B3
	}
	return h
}

p_digest_state :: proc "contextless" (res: ^P_Result) -> u64 {
	h: u64 = 0xCBF2_9CE4_8422_2325
	mixb :: #force_inline proc "contextless" (h: u64, x: u64) -> u64 { return (h ~ (x & 0xFF)) * 0x0000_0100_0000_01B3 }
	h = mixb(h, u64(res.m)); h = mixb(h, u64(res.a)); h = mixb(h, u64(res.D)); h = mixb(h, u64(res.M))
	for f in 0 ..< res.nfib {
		h = mixb(h, u64(res.fib_len[f])); h = mixb(h, u64(res.fib_L[f]))
		for j in 0 ..< 32 {
			h = mixb(h, u64(res.fib_C[f][j] & 0xFF)); h = mixb(h, u64(res.fib_C[f][j] >> 8))
		}
	}
	for k in 0 ..= res.P.deg {
		h = mixb(h, u64(res.P.c[k] & 0xFF)); h = mixb(h, u64(res.P.c[k] >> 8))
	}
	return h
}

// Operator identities for the witness ledger
A3_OP_P_RAW_BM     :: u16(1)
A3_OP_P_EYE        :: u16(2)
A3_OP_P_POLY       :: u16(3)
A3_OP_P_POLY_UNK   :: u16(4)
A3_OP_P_BM_OFF     :: u16(5)
A3_OP_P_LCM_OFF    :: u16(6)
A3_OP_P_FIBERREC   :: u16(7)
A3_OP_P_RANDPART   :: u16(8)
A3_OP_P_WRONGM     :: u16(9)

P_Episode_Out :: struct {
	rec : A3_Episode_Rec_64,
	wit : A3_Witness,
	res : P_Result,
}

p_run_episode :: proc "contextless" (world, arm: u8, seed: u32, lut: ^[257]u16, mother_ok: bool) -> (o: P_Episode_Out) {
	inst := p_make_instance(world, seed)
	T := int(inst.T)
	true_m := int(inst.true_m)
	seq := inst.seq[0:int(inst.N)]
	rng := a3_rng_init(A3_SALT_P ~ 0x5A5A_0000_0000 ~ (u64(world) << 32) ~ (u64(arm) << 24) ~ u64(seed))
	assumed_m := true_m if true_m > 0 else 2
	op_id: u16 = 0
	res: P_Result
	shifts: [32]u8
	switch arm {
	case P_A_RAW_BM:
		op_id = A3_OP_P_RAW_BM
		p_raw_bm(seq, T, lut, &res)
	case P_A_INTERVAL:
		op_id = A3_OP_P_EYE
		p_eye(seq, T, &res)
	case P_A_POLY_KNOWN:
		op_id = A3_OP_P_POLY
		if true_m == 0 {
			res.code = P_VD_NO_PHASE_KNOWN
		} else {
			p_fit(seq, T, true_m, 0, P_MODE_NORMAL, &shifts, lut, &res)
		}
	case P_A_POLY_UNK:
		op_id = A3_OP_P_POLY_UNK
		p_search_unknown(seq, T, lut, &res)
	case P_A_WRONG_M:
		op_id = A3_OP_P_WRONGM
		wm := true_m + 1 if true_m > 0 else 3
		p_fit(seq, T, wm, 0, P_MODE_NORMAL, &shifts, lut, &res)
	case P_A_RAND_PART:
		op_id = A3_OP_P_RANDPART
		for i in 0 ..< 32 { shifts[i] = u8(a3_rng_range(&rng, u32(assumed_m))) }
		p_fit(seq, T, assumed_m, 0, P_MODE_RANDPART, &shifts, lut, &res)
	case P_A_BM_OFF:
		op_id = A3_OP_P_BM_OFF
		p_fit(seq, T, assumed_m, 0, P_MODE_BM_OFF, &shifts, lut, &res)
	case P_A_LCM_OFF:
		op_id = A3_OP_P_LCM_OFF
		p_fit(seq, T, assumed_m, 0, P_MODE_LCM_OFF, &shifts, lut, &res)
	case P_A_FIBERREC:
		op_id = A3_OP_P_FIBERREC
		p_fit(seq, T, assumed_m, 0, P_MODE_FIBERREC, &shifts, lut, &res)
	}
	if arm != P_A_INTERVAL && res.resolved {
		p_continue(seq, T, &res)
	}
	correct: i32 = 0
	status: u8 = 0
	if res.resolved {
		for k in 0 ..< P_HELD {
			if res.pred[k] == seq[T + k] { correct += 1 }
		}
		status = 1 if correct == P_HELD else 2
	}
	flags: u16 = 0
	if mother_ok { flags |= A3_FLAG_MOTHER_OK }
	if !res.resolved { flags |= A3_FLAG_UNOBS_REFUSED }
	in_dig := p_digest_u16s(seq[0:T])
	out_dig: u64 = 0
	if res.resolved { out_dig = p_digest_u16s(res.pred[0:P_HELD]) }
	st_dig := p_digest_state(&res)
	sumL: i32 = 0
	for f in 0 ..< res.nfib { sumL += i32(res.fib_L[f]) }
	o.res = res
	o.rec = A3_Episode_Rec_64{
		block_id        = 2,
		world_variant   = world,
		policy_or_mode  = arm,
		aux_tag         = u8(res.m),
		status_code     = status,
		verdict_tag     = res.code,
		flags           = flags,
		seed_id         = seed,
		ticks_or_probes = u32(T),
		billed_evals    = res.bm_steps + res.poly_ops + res.ann_checks,
		metric_a_i32    = correct,
		metric_b_i32    = P_HELD if res.resolved else 0,
		metric_c_i32    = i32(res.M) if arm != P_A_INTERVAL else i32(res.eye_q),
		metric_d_i32    = sumL,
		metric_e_i32    = i32(res.D),
		capsule_digest  = in_dig,
		etho_digest     = out_dig,
		final_state_h   = st_dig,
	}
	o.wit = A3_Witness{
		in_digest    = in_dig,
		out_digest   = out_dig,
		inter_digest = st_dig,
		cnt          = {res.bm_steps, res.poly_ops, res.ann_checks, u32(res.n_cands)},
		op_id        = op_id,
		executed     = 1,
		refused      = 0 if res.resolved else 1,
	}
	return o
}

P_Ctx :: struct {
	base : A3_Ctx,
	wit  : []A3_Witness,
}

p_index_decode :: proc "contextless" (idx: int) -> (world, arm: u8, seed: u32) {
	seed = u32(idx & 511)
	rest := idx >> 9
	w: u8 = 0
	for rest >= P_N_ARMS { rest -= P_N_ARMS; w += 1 }
	return w, u8(rest), seed
}

p_run_range :: proc(out: []A3_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^P_Ctx)(ctx_ptr)
	mw := ctx.base.boot.mother_words
	lut := &ctx.base.fx.gf257_inv
	for idx in lo ..< hi {
		world, arm, seed := p_index_decode(idx)
		m_check := a3_make_mother()
		m_w := a3_mother_words(&m_check)
		eo := p_run_episode(world, arm, seed, lut, a3_mother_eq(&m_w, &mw))
		out[idx] = eo.rec
		ctx.wit[idx] = eo.wit
	}
}
