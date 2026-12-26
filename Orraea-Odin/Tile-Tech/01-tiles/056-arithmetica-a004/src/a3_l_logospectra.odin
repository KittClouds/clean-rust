package arithmetica_a004

// ============================================================================
// ARITHMETICA-a003 · Chamber L (B5-R): matched-domain LOGOSPECTRA
// Physical object: g(x) = psi(x) - x at integers x in [2, 1601] (Q16, external
// float-derived fixture). Common physical targets and common output unit (Q16 of g).
// Factors kept separate:
//   coordinate: LIN (unit nodes) | LOG (geometric nodes, distinct) | LOG_REP (geometric
//               nodes with repeated integer observations, training only) | LIN2 (stride 2)
//   amplitude normalization: NONE | INVSQRT (y = g / sqrt(x))
//   reconstruction: ZERO, LAG1, DAMPED, AR4 (ridge least squares), GEMINI K2 gated,
//               GEMINI K2 ungated (control)
// Every integer in this file is an exact integer. No division or remainder operators.
// ============================================================================

L_NFOLD  :: 2
L_NCOORD :: 4
L_NNORM  :: 2
L_NMODEL :: 6
L_NSTEPS :: 4

L_C_LIN     :: u8(0)
L_C_LOG     :: u8(1)
L_C_LOGREP  :: u8(2)
L_C_LIN2    :: u8(3)

L_M_ZERO    :: u8(0)
L_M_LAG1    :: u8(1)
L_M_DAMPED  :: u8(2)
L_M_AR4     :: u8(3)
L_M_GEM     :: u8(4)
L_M_GEMUNG  :: u8(5)

L_LOG_SHIFT :: 7
L_STEPS := [L_NSTEPS]int{1, 2, 4, 8}
L_FOLD_TRAIN_HI := [L_NFOLD]u32{800, 1200}
L_FOLD_EVAL_LO  := [L_NFOLD]u32{801, 1201}
L_FOLD_EVAL_HI  := [L_NFOLD]u32{1200, 1600}

L_Task :: struct {
	fold : u8,
	s    : u8,
	x_c  : u32,
	x_t  : u32,
	jc   : u32,
}

L_FitOut :: struct {
	fold, coord, norm : u8,
	sc        : u8,
	n_ser     : u32,
	ar_ok     : bool,
	gem_ok    : bool,
	gate      : [4]bool, // disc, pos, neg, bound
	authorized: bool,
	ar_c      : [4]i64,
	c1, c2    : i64,
}

L_Ctx :: struct {
	base      : A3_Ctx,
	tasks     : []L_Task,
	fits      : [L_NFOLD][L_NCOORD][L_NNORM]L_FitOut,
	nodes     : [L_NCOORD][]u32, // node x values up to 1601 (LIN, LOG, LOGREP, LIN2 share LIN)
	wit       : []A3_Witness,
}

L_TOTAL :: proc(ctx: ^L_Ctx) -> int { return len(ctx.tasks) * L_NCOORD * L_NNORM * L_NMODEL }

l_g :: #force_inline proc "contextless" (fx: ^A3_Wave2_Fixtures, x: u32) -> i64 {
	return i64(fx.psi_lin[int(x) - 2])
}

l_sq16 :: #force_inline proc "contextless" (x: u32) -> i64 {
	return i64(a3_isqrt_u128(u128(x) << 32))
}

l_norm_y :: proc "contextless" (g: i64, x: u32, norm: u8) -> i64 {
	if norm == 0 { return g }
	return i64(a3_div_i128_pos(i128(g) << 16, i128(l_sq16(x))))
}

l_denorm :: proc "contextless" (y: i64, x_t: u32, norm: u8) -> i64 {
	if norm == 0 { return y }
	return (y * l_sq16(x_t) + 32768) >> 16
}

// geometric node generation (distinct integers): x_{j+1} = x_j + max(1, (x_j + 2^(s-1)) >> s)
l_log_nodes :: proc(shift: uint, x_max: u32) -> []u32 {
	out := make([dynamic]u32)
	x: u32 = 2
	for x <= x_max {
		append(&out, x)
		inc := (x + (u32(1) << (shift - 1))) >> shift
		if inc < 1 { inc = 1 }
		x += inc
	}
	return out[:]
}

// geometric nodes with repeats: y_{j+1} = y_j + (y_j >> s) in Q40, x_j = round(y_j)
l_log_nodes_rep :: proc(shift: uint, x_max: u32) -> []u32 {
	out := make([dynamic]u32)
	y: u64 = u64(2) << 40
	for {
		x := u32((y + (u64(1) << 39)) >> 40)
		if x > x_max { break }
		append(&out, x)
		y += y >> shift
	}
	return out[:]
}

l_series :: proc(ctx: ^L_Ctx, coord, norm: u8, hi: u32) -> []i64 {
	out := make([dynamic]i64)
	switch coord {
	case L_C_LIN, L_C_LIN2:
		for x in u32(2) ..= hi { append(&out, l_norm_y(l_g(ctx.base.fx, x), x, norm)) }
	case L_C_LOG:
		for x in ctx.nodes[L_C_LOG] {
			if x > hi { break }
			append(&out, l_norm_y(l_g(ctx.base.fx, x), x, norm))
		}
	case L_C_LOGREP:
		for x in ctx.nodes[L_C_LOGREP] {
			if x > hi { break }
			append(&out, l_norm_y(l_g(ctx.base.fx, x), x, norm))
		}
	}
	return out[:]
}

l_det3 :: proc "contextless" (a: [3][3]i128) -> i128 {
	return a[0][0] * (a[1][1] * a[2][2] - a[1][2] * a[2][1]) -
	       a[0][1] * (a[1][0] * a[2][2] - a[1][2] * a[2][0]) +
	       a[0][2] * (a[1][0] * a[2][1] - a[1][1] * a[2][0])
}

l_det4 :: proc "contextless" (m: [4][4]i128) -> i128 {
	total: i128 = 0
	for c in 0 ..< 4 {
		sub: [3][3]i128
		for r in 1 ..< 4 {
			cc := 0
			for k in 0 ..< 4 {
				if k == c { continue }
				sub[r - 1][cc] = m[r][k]
				cc += 1
			}
		}
		d := m[0][c] * l_det3(sub)
		if (c & 1) == 1 { total -= d } else { total += d }
	}
	return total
}

// truncate-toward-zero of N * 2^24 / D with exact integer long division
l_frac_q24 :: proc "contextless" (n, d: i128) -> i64 {
	if d == 0 { return 0 }
	neg := (n < 0) != (d < 0)
	an := -n if n < 0 else n
	ad := -d if d < 0 else d
	qi := a3_div_i128_pos(an, ad)
	rem := an - qi * ad
	q := qi
	for _ in 0 ..< 24 {
		rem <<= 1
		q <<= 1
		if rem >= ad { rem -= ad; q |= 1 }
	}
	if neg { return -i64(q) }
	return i64(q)
}

l_gate :: proc "contextless" (c1, c2: i64) -> (g: [4]bool, ok: bool) {
	one: i128 = i128(1) << 24
	d := i128(c2) - 2 * one
	c1w := i128(c1)
	g[0] = c1w * c1w - 4 * d * one >= 0
	g[1] = 4 * one + 2 * c1w + d >= 0
	g[2] = 4 * one - 2 * c1w + d >= 0
	g[3] = c1w >= -4 * one && c1w <= 4 * one
	return g, g[0] && g[1] && g[2] && g[3]
}

// Fit AR4 and GEMINI-K2 on a series with lag stride st. Shared scaling: v = y >> sc.
l_fit :: proc "contextless" (y: []i64, st: int, fit: ^L_FitOut) {
	n := len(y)
	fit.n_ser = u32(n)
	maxabs: i64 = 0
	for v in y {
		a := -v if v < 0 else v
		if a > maxabs { maxabs = a }
	}
	sc: u8 = 0
	for (maxabs >> sc) >= 512 { sc += 1 }
	fit.sc = sc
	if n <= 4 * st + 8 { return }
	// AR4 normal equations
	G: [4][4]i128
	r: [4]i128
	// GEM normal equations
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
	for a in 0 ..< 4 { G[a][a] += lam }
	D := l_det4(G)
	if D != 0 {
		for c in 0 ..< 4 {
			mm := G
			for rr in 0 ..< 4 { mm[rr][c] = r[rr] }
			fit.ar_c[c] = l_frac_q24(l_det4(mm), D)
		}
		fit.ar_ok = true
	}
	D2 := suu * sww - suw * suw
	if D2 != 0 {
		n1 := suz * sww - suw * swz
		n2 := suu * swz - suw * suz
		fit.c1 = l_frac_q24(n1, D2)
		fit.c2 = l_frac_q24(n2, D2)
		fit.gem_ok = true
		fit.gate, fit.authorized = l_gate(fit.c1, fit.c2)
	}
}

// One-model rollout on a sub-series with lag 1. hist = last four values, oldest first.
l_rollout :: proc "contextless" (model: u8, fit: ^L_FitOut, hist: [4]i64, steps: int) -> (y: i64, ok: bool) {
	h := hist
	switch model {
	case L_M_ZERO:
		return 0, true
	case L_M_LAG1:
		return h[3], true
	case L_M_DAMPED:
		v := h[3]
		for _ in 0 ..< steps { v = (v * 7) >> 3 }
		return v, true
	case L_M_AR4:
		if !fit.ar_ok { return 0, false }
		for _ in 0 ..< steps {
			acc: i64 = fit.ar_c[0] * h[3] + fit.ar_c[1] * h[2] + fit.ar_c[2] * h[1] + fit.ar_c[3] * h[0]
			nv := (acc + (i64(1) << 23)) >> 24
			h = {h[1], h[2], h[3], nv}
		}
		return h[3], true
	case L_M_GEM, L_M_GEMUNG:
		if !fit.gem_ok { return 0, false }
		if model == L_M_GEM && !fit.authorized { return 0, false }
		for _ in 0 ..< steps {
			acc: i64 = fit.c1 * (h[3] + h[1]) + fit.c2 * h[2]
			nv := -((acc + (i64(1) << 23)) >> 24) - h[0]
			h = {h[1], h[2], h[3], nv}
		}
		return h[3], true
	}
	return 0, false
}

l_build :: proc(ctx: ^L_Ctx) {
	ctx.nodes[L_C_LOG] = l_log_nodes(L_LOG_SHIFT, 1601)
	ctx.nodes[L_C_LOGREP] = l_log_nodes_rep(L_LOG_SHIFT, 1601)
	tasks := make([dynamic]L_Task)
	for f in 0 ..< L_NFOLD {
		lo := L_FOLD_EVAL_LO[f]
		hi := L_FOLD_EVAL_HI[f]
		lg := ctx.nodes[L_C_LOG]
		for j in 0 ..< len(lg) {
			if lg[j] < lo { continue }
			for si in 0 ..< L_NSTEPS {
				jt := j + L_STEPS[si]
				if jt >= len(lg) { continue }
				if lg[jt] > hi { continue }
				append(&tasks, L_Task{fold = u8(f), s = u8(L_STEPS[si]), x_c = lg[j], x_t = lg[jt], jc = u32(j)})
			}
		}
	}
	ctx.tasks = tasks[:]
	for f in 0 ..< L_NFOLD {
		for c in 0 ..< L_NCOORD {
			for nm in 0 ..< L_NNORM {
				ser := l_series(ctx, u8(c), u8(nm), L_FOLD_TRAIN_HI[f])
				fit := &ctx.fits[f][c][nm]
				fit^ = {}
				fit.fold = u8(f); fit.coord = u8(c); fit.norm = u8(nm)
				st := 2 if c == int(L_C_LIN2) else 1
				l_fit(ser, st, fit)
				delete(ser)
			}
		}
	}
}

A3_OP_L_ZERO    :: u16(30)
A3_OP_L_LAG1    :: u16(31)
A3_OP_L_DAMPED  :: u16(32)
A3_OP_L_AR4     :: u16(33)
A3_OP_L_GEM     :: u16(34)
A3_OP_L_GEMUNG  :: u16(35)

l_idiv :: #force_inline proc "contextless" (a, b: int) -> int {
	return int(a3_div_i128_pos(i128(a), i128(b)))
}

l_run_episode :: proc(ctx: ^L_Ctx, idx: int, mother_ok: bool) -> (rec: A3_Episode_Rec_64, wit: A3_Witness) {
	per_task := L_NCOORD * L_NNORM * L_NMODEL
	ti := l_idiv(idx, per_task)
	rem := idx - ti * per_task
	coord := u8(l_idiv(rem, L_NNORM * L_NMODEL))
	rem2 := rem - int(coord) * (L_NNORM * L_NMODEL)
	norm := u8(l_idiv(rem2, L_NMODEL))
	model := u8(rem2 - int(norm) * L_NMODEL)
	task := ctx.tasks[ti]
	fit := &ctx.fits[task.fold][coord][norm]
	fx := ctx.base.fx
	x_c := task.x_c
	x_t := task.x_t
	h := int(x_t - x_c)
	// history (oldest first) and step count in the coordinate's own units
	hist: [4]i64
	steps := 0
	applicable := true
	switch coord {
	case L_C_LIN:
		for a in 0 ..< 4 { x := x_c - u32(3 - a); hist[a] = l_norm_y(l_g(fx, x), x, norm) }
		steps = h
	case L_C_LIN2:
		if (h & 1) == 1 { applicable = false }
		for a in 0 ..< 4 { x := x_c - u32(2 * (3 - a)); hist[a] = l_norm_y(l_g(fx, x), x, norm) }
		steps = h >> 1
	case L_C_LOG, L_C_LOGREP:
		lg := ctx.nodes[L_C_LOG]
		for a in 0 ..< 4 { x := lg[int(task.jc) - (3 - a)]; hist[a] = l_norm_y(l_g(fx, x), x, norm) }
		steps = int(task.s)
	}
	target := l_g(fx, x_t)
	pred: i64 = 0
	ok := false
	if applicable { y, o := l_rollout(model, fit, hist, steps); ok = o; pred = l_denorm(y, x_t, norm) }
	status: u8 = 3
	verdict: u8 = 0
	if applicable {
		status = 1 if ok else 0
		if !ok && (model == L_M_GEM) { verdict = A3_VD_REFUSED_OFF_CIRCLE }
	}
	flags: u16 = 0
	if mother_ok { flags |= A3_FLAG_MOTHER_OK }
	if !ok { flags |= A3_FLAG_UNOBS_REFUSED }
	if model == L_M_GEM || model == L_M_GEMUNG { if fit.authorized { flags |= A3_FLAG_GEMINI_CERT_OK } }
	err: i64 = 0
	if ok { err = pred - target }
	in_dig := a3_mix64(a3_mix64(u64(x_c), u64(x_t)), u64(norm) ~ (u64(coord) << 8) ~ (u64(task.fold) << 16))
	fit_dig := a3_mix64(u64(fit.sc), u64(fit.n_ser))
	for a in 0 ..< 4 { fit_dig = a3_mix64(fit_dig, u64(fit.ar_c[a])) }
	fit_dig = a3_mix64(a3_mix64(fit_dig, u64(fit.c1)), u64(fit.c2))
	out_dig := a3_mix64(u64(pred), u64(ok))
	rec = A3_Episode_Rec_64{
		block_id        = 5,
		world_variant   = task.fold,
		policy_or_mode  = model,
		aux_tag         = coord * 2 + norm,
		status_code     = status,
		verdict_tag     = verdict,
		flags           = flags,
		seed_id         = u32(ti),
		ticks_or_probes = u32(steps),
		billed_evals    = x_c,
		metric_a_i32    = i32(pred),
		metric_b_i32    = i32(target),
		metric_c_i32    = i32(err),
		metric_d_i32    = i32(x_t),
		metric_e_i32    = i32(task.s),
		capsule_digest  = in_dig,
		etho_digest     = out_dig,
		final_state_h   = fit_dig,
	}
	wit = A3_Witness{
		in_digest = in_dig, out_digest = out_dig, inter_digest = fit_dig,
		cnt = {u32(steps), u32(fit.n_ser), u32(fit.sc), 0},
		op_id = A3_OP_L_ZERO + u16(model), executed = 1 if applicable else 0, refused = 0 if ok else 1,
	}
	return rec, wit
}

l_run_range :: proc(out: []A3_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^L_Ctx)(ctx_ptr)
	mw := ctx.base.boot.mother_words
	for idx in lo ..< hi {
		m_check := a3_make_mother()
		m_w := a3_mother_words(&m_check)
		rec, w := l_run_episode(ctx, idx, a3_mother_eq(&m_w, &mw))
		out[idx] = rec
		ctx.wit[idx] = w
	}
}

l_free :: proc(ctx: ^L_Ctx) {
	delete(ctx.tasks)
	delete(ctx.nodes[L_C_LOG])
	delete(ctx.nodes[L_C_LOGREP])
}
