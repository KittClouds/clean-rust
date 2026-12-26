package chronocyte

// ============================================================================
// STRICT ZERO-FLOAT, ZERO-MUL, ZERO-DIV, ZERO-MOD BIT-SLICED CORE!
// Static hygiene enforced by build-a001.ps1:
//   0 floats, 0 `do`, 0 bright-eye, 0 `*`, 0 `/`, 0 `%` in this file!
// Covers C01 (bit-sliced substrate), C02 (PINS6 7-pin + ROBDD compiler),
// C03 (committed clock & VdC aliasing), C04 (2s-comp conserved residual decay),
// C05 (certified transactional ROTATE_LIFT O(a^4) & ROTATE_C4),
// C06 (multifaculty automaton), C07 (trapezoidal coupling), C08 (RCA/BK/KS).
// ============================================================================

CHR_VAR_MASK := [6]u64{
	0xAAAA_AAAA_AAAA_AAAA, // x0
	0xCCCC_CCCC_CCCC_CCCC, // x1
	0xF0F0_F0F0_F0F0_F0F0, // x2
	0xFF00_FF00_FF00_FF00, // x3
	0xFFFF_0000_FFFF_0000, // x4
	0xFFFF_FFFF_0000_0000, // x5
}

chr_splat_const :: proc "contextless" (val: u32, out: []u64) {
	for b in 0 ..< len(out) {
		out[b] = CHR_MASK64 if ((val >> uint(b)) & 1) != 0 else 0
	}
}

chr_mux_planes :: #force_inline proc "contextless" (a, b: []u64, sel: u64, out: []u64) {
	for i in 0 ..< len(out) {
		out[i] = a[i] ~ ((a[i] ~ b[i]) & sel)
	}
}

// ---- C08 · Three Carry-Network Adders: Ripple-Carry, Brent-Kung, Kogge-Stone ----

chr_add_rca :: #force_inline proc "contextless" (a, b: []u64, cin: u64, out: []u64) -> u64 {
	c := cin
	for i in 0 ..< len(out) {
		p := a[i] ~ b[i]
		out[i] = p ~ c
		c = (a[i] & b[i]) | (p & c)
	}
	return c
}

// Brent-Kung parallel prefix adder (up-sweep + down-sweep, zero carry-in variant; width <= 16)
chr_add_bk :: proc "contextless" (a, b: []u64, out: []u64) -> u64 {
	n := len(out)
	p: [16]u64
	g: [16]u64
	p0: [16]u64
	for i in 0 ..< n {
		pi := a[i] ~ b[i]
		p[i] = pi
		p0[i] = pi
		g[i] = a[i] & b[i]
	}
	// Up-sweep
	step := 1
	for (step << 1) <= n {
		stride := step << 1
		for i := stride - 1; i < n; i += stride {
			j := i - step
			g[i] = g[i] | (p[i] & g[j])
			p[i] = p[i] & p[j]
		}
		step <<= 1
	}
	// Down-sweep
	step >>= 1
	for step >= 1 {
		stride := step << 1
		for i := stride + step - 1; i < n; i += stride {
			j := i - step
			g[i] = g[i] | (p[i] & g[j])
		}
		step >>= 1
	}
	out[0] = p0[0]
	for i in 1 ..< n {
		out[i] = p0[i] ~ g[i - 1]
	}
	return g[n - 1]
}

// Kogge-Stone parallel prefix adder (width <= 16)
chr_add_ks :: proc "contextless" (a, b: []u64, out: []u64) -> u64 {
	n := len(out)
	p: [16]u64; g: [16]u64; p0: [16]u64
	np: [16]u64; ng: [16]u64
	for i in 0 ..< n {
		pi := a[i] ~ b[i]
		p[i] = pi; p0[i] = pi; g[i] = a[i] & b[i]
	}
	d := 1
	for d < n {
		for i in 0 ..< n {
			if i < d {
				ng[i] = g[i]; np[i] = p[i]
			} else {
				j := i - d
				ng[i] = g[i] | (p[i] & g[j])
				np[i] = p[i] & p[j]
			}
		}
		for i in 0 ..< n { g[i] = ng[i]; p[i] = np[i] }
		d <<= 1
	}
	out[0] = p0[0]
	for i in 1 ..< n { out[i] = p0[i] ~ g[i - 1] }
	return g[n - 1]
}

chr_sub_raw :: #force_inline proc "contextless" (a, b: []u64, out: []u64) -> u64 {
	c := CHR_MASK64
	for i in 0 ..< len(out) {
		nb := ~b[i]
		p := a[i] ~ nb
		out[i] = p ~ c
		c = (a[i] & nb) | (p & c)
	}
	return c
}

chr_neg_raw :: #force_inline proc "contextless" (a: []u64, out: []u64) {
	c := CHR_MASK64
	for i in 0 ..< len(out) {
		na := ~a[i]
		out[i] = na ~ c
		c = na & c
	}
}

chr_sext :: #force_inline proc "contextless" (src: []u64, dst: []u64) {
	sn := len(src)
	sgn := src[sn - 1]
	for i in 0 ..< len(dst) {
		dst[i] = src[i] if i < sn else sgn
	}
}

chr_zext :: #force_inline proc "contextless" (src: []u64, dst: []u64) {
	sn := len(src)
	for i in 0 ..< len(dst) {
		dst[i] = src[i] if i < sn else 0
	}
}

// Symmetric clamp of widened signed register to [-L, +L], L = 2^(k-1) - 1 (forbids -2^(k-1)!)
chr_clamp_sym :: proc "contextless" (wide: []u64, k: int, out: []u64) -> u64 {
	w := len(wide)
	sgn := wide[w - 1]
	hi_or: u64 = 0
	hi_and := CHR_MASK64
	for b in (k - 1) ..< (w - 1) {
		hi_or |= wide[b]
		hi_and &= wide[b]
	}
	low_or: u64 = 0
	for b in 0 ..< (k - 1) { low_or |= wide[b] }
	pos_ovf := (~sgn) & hi_or
	neg_min := sgn & hi_and & (~low_or)
	neg_ovf := (sgn & (~hi_and)) | neg_min
	ovf := pos_ovf | neg_ovf
	for b in 0 ..< k {
		sat_b: u64
		if b == k - 1 { sat_b = sgn }
		else if b == 0 { sat_b = CHR_MASK64 }
		else { sat_b = ~sgn }
		out[b] = wide[b] ~ ((wide[b] ~ sat_b) & ovf)
	}
	return ovf
}

chr_add_sat_10 :: proc "contextless" (a, b: [CHR_K]u64) -> [CHR_K]u64 {
	la := a; lb := b
	aw: [CHR_K + 1]u64; bw: [CHR_K + 1]u64; sw: [CHR_K + 1]u64
	chr_sext(la[:], aw[:]); chr_sext(lb[:], bw[:])
	_ = chr_add_rca(aw[:], bw[:], 0, sw[:])
	out: [CHR_K]u64
	_ = chr_clamp_sym(sw[:], CHR_K, out[:])
	return out
}

chr_abs :: #force_inline proc "contextless" (a: []u64, out: []u64) {
	sgn := a[len(a) - 1]
	c := sgn
	for i in 0 ..< len(out) {
		ax := a[i] ~ sgn
		out[i] = ax ~ c
		c = ax & c
	}
}

chr_ge_unsigned :: #force_inline proc "contextless" (a, b: []u64) -> u64 {
	tmp: [16]u64
	return chr_sub_raw(a, b, tmp[:len(a)])
}

// ---- C02 · Complete 7-Pin State Predicate Bank ----

Chr_Preds :: struct {
	sign:   u64,
	zero:   u64,
	pos:    u64, // strictly positive!
	neg:    u64,
	active: u64,
	phase:  u64, // upper half-plane (Im >= 0)
	cross:  u64, // rising active edge
}

chr_state_preds :: proc "contextless" (re, im: [CHR_K]u64, prev_active: u64, thresh: [CHR_K]u64) -> Chr_Preds {
	lre := re; lth := thresh
	sgn := lre[CHR_K - 1]
	any_re: u64 = 0
	for p in lre { any_re |= p }
	zero := ~any_re
	pos := (~sgn) & any_re
	abs_re: [CHR_K]u64
	chr_abs(lre[:], abs_re[:])
	act := chr_ge_unsigned(abs_re[:], lth[:])
	ph := ~im[CHR_K - 1]
	cr := act & (~prev_active)
	return Chr_Preds{sign = sgn, zero = zero, pos = pos, neg = sgn, active = act, phase = ph, cross = cr}
}

// ---- C02 · PINS6 ROBDD + Gate-Synthesis Compiler (Canonical CSE!) ----

Chr_Op_Kind :: enum u8 {
	NOT  = 0,
	AND  = 1,
	ANDN = 2,
	OR   = 3,
	ORN  = 4,
	XOR  = 5,
	MUX  = 6,
}

Chr_Gate_Ins :: struct {
	op: u8,
	a:  i16,
	b:  i16,
	c:  i16,
}

Chr_Pins6_Prog :: struct {
	ins:       [64]Chr_Gate_Ins,
	n_ins:     int,
	root:      i16,
	basic_ops: int,
}

@(private)
chr_cofactor :: #force_inline proc "contextless" (tt: u64, v: int, val: int) -> u64 {
	m := CHR_VAR_MASK[v]
	sh := uint(1) << uint(v)
	if val == 1 {
		hi := tt & m
		return hi | (hi >> sh)
	}
	lo := tt & (~m)
	return lo | (lo << sh)
}

chr_robdd_compile :: proc "contextless" (lut: u64, order: [6]u8) -> (prog: Chr_Pins6_Prog) {
	memo_tt: [72]u64
	memo_id: [72]i16
	n_memo := 0
	memo_tt[n_memo] = 0;          memo_id[n_memo] = -1; n_memo += 1
	memo_tt[n_memo] = CHR_MASK64; memo_id[n_memo] = -2; n_memo += 1
	for v in 0 ..< 6 {
		memo_tt[n_memo] = CHR_VAR_MASK[v]; memo_id[n_memo] = i16(v); n_memo += 1
	}

	lookup :: proc "contextless" (tt: u64, mtt: ^[72]u64, mid: ^[72]i16, nm: int) -> (i16, bool) {
		for i in 0 ..< nm {
			if mtt[i] == tt { return mid[i], true }
		}
		return 0, false
	}

	emit :: proc "contextless" (pr: ^Chr_Pins6_Prog, mtt: ^[72]u64, mid: ^[72]i16, nm: ^int, op: Chr_Op_Kind, a, b, c: i16, tt: u64) -> i16 {
		if id, ok := lookup(tt, mtt, mid, nm^); ok { return id }
		nid := i16(6 + pr.n_ins)
		pr.ins[pr.n_ins] = Chr_Gate_Ins{op = u8(op), a = a, b = b, c = c}
		pr.n_ins += 1
		switch op {
		case .NOT, .AND, .OR, .XOR: pr.basic_ops += 1
		case .ANDN, .ORN:           pr.basic_ops += 2
		case .MUX:                  pr.basic_ops += 3
		}
		if nm^ < 72 { mtt[nm^] = tt; mid[nm^] = nid; nm^ += 1 }
		return nid
	}

	build :: proc "contextless" (tt: u64, depth: int, order: [6]u8, pr: ^Chr_Pins6_Prog, mtt: ^[72]u64, mid: ^[72]i16, nm: ^int) -> i16 {
		if id, ok := lookup(tt, mtt, mid, nm^); ok { return id }
		if id, ok := lookup(~tt, mtt, mid, nm^); ok {
			return emit(pr, mtt, mid, nm, .NOT, id, 0, 0, tt)
		}
		d := depth
		v := 0; lo: u64 = 0; hi: u64 = 0
		for d < 6 {
			v = int(order[d])
			lo = chr_cofactor(tt, v, 0)
			hi = chr_cofactor(tt, v, 1)
			if lo != hi { break }
			d += 1
		}
		if lo == 0 {
			rh := build(hi, d + 1, order, pr, mtt, mid, nm)
			return emit(pr, mtt, mid, nm, .AND, rh, i16(v), 0, tt)
		}
		if hi == 0 {
			rl := build(lo, d + 1, order, pr, mtt, mid, nm)
			return emit(pr, mtt, mid, nm, .ANDN, rl, i16(v), 0, tt)
		}
		if hi == CHR_MASK64 {
			rl := build(lo, d + 1, order, pr, mtt, mid, nm)
			return emit(pr, mtt, mid, nm, .OR, rl, i16(v), 0, tt)
		}
		if lo == CHR_MASK64 {
			rh := build(hi, d + 1, order, pr, mtt, mid, nm)
			return emit(pr, mtt, mid, nm, .ORN, rh, i16(v), 0, tt)
		}
		if hi == ~lo {
			rl := build(lo, d + 1, order, pr, mtt, mid, nm)
			return emit(pr, mtt, mid, nm, .XOR, rl, i16(v), 0, tt)
		}
		rl := build(lo, d + 1, order, pr, mtt, mid, nm)
		rh := build(hi, d + 1, order, pr, mtt, mid, nm)
		return emit(pr, mtt, mid, nm, .MUX, i16(v), rl, rh, tt)
	}

	prog.root = build(lut, 0, order, &prog, &memo_tt, &memo_id, &n_memo)
	return prog
}

chr_robdd_compile_hillclimb :: proc "contextless" (lut: u64) -> Chr_Pins6_Prog {
	order := [6]u8{0, 1, 2, 3, 4, 5}
	best := chr_robdd_compile(lut, order)
	improved := true
	for improved {
		improved = false
		for i in 0 ..< 5 {
			tmp := order[i]; order[i] = order[i + 1]; order[i + 1] = tmp
			cand := chr_robdd_compile(lut, order)
			if cand.basic_ops < best.basic_ops {
				best = cand
				improved = true
			} else {
				tmp = order[i]; order[i] = order[i + 1]; order[i + 1] = tmp
			}
		}
	}
	return best
}

chr_eval_pins6 :: proc "contextless" (pr: ^Chr_Pins6_Prog, pins: [6]u64) -> u64 {
	vals: [70]u64
	// offset +2 so -2 -> 0 (FULL), -1 -> 1 (ZERO), 0..5 -> 2..7 (pins), 6+ -> 8+
	vals[0] = CHR_MASK64
	vals[1] = 0
	for i in 0 ..< 6 { vals[i + 2] = pins[i] }
	for idx in 0 ..< pr.n_ins {
		ins := pr.ins[idx]
		dst := idx + 8
		switch Chr_Op_Kind(ins.op) {
		case .NOT:  vals[dst] = ~vals[int(ins.a) + 2]
		case .AND:  vals[dst] = vals[int(ins.a) + 2] & vals[int(ins.b) + 2]
		case .ANDN: vals[dst] = vals[int(ins.a) + 2] & (~vals[int(ins.b) + 2])
		case .OR:   vals[dst] = vals[int(ins.a) + 2] | vals[int(ins.b) + 2]
		case .ORN:  vals[dst] = vals[int(ins.a) + 2] | (~vals[int(ins.b) + 2])
		case .XOR:  vals[dst] = vals[int(ins.a) + 2] ~ vals[int(ins.b) + 2]
		case .MUX:
			s := vals[int(ins.a) + 2]
			a := vals[int(ins.b) + 2]
			b := vals[int(ins.c) + 2]
			vals[dst] = a ~ ((a ~ b) & s)
		}
	}
	return vals[int(pr.root) + 2]
}

// ---- C03 · Van der Corput Bit-Reversal (for Global VdC negative control vs Committed!) ----
chr_vdc_bits :: proc "contextless" (t: u64, k: int) -> u64 {
	r: u64 = 0
	for i in 0 ..< k {
		if ((t >> uint(i)) & 1) != 0 {
			r |= u64(1) << uint(k - 1 - i)
		}
	}
	return r
}

// ---- C04 · Pure Bit-Sliced Two's-Complement Conserved Residual Decay ----
//   delta = R - S  (W = 12 bits)
//   R_next = delta[0..10],  q = delta[10..12] sign-extended,  S_next = S + q
chr_decay_conserved_2s :: proc "contextless" (s: [CHR_K]u64, r: [CHR_RES_K]u64, gate: u64) -> (s_out: [CHR_K]u64, r_out: [CHR_RES_K]u64) {
	ls := s; lr := r
	W :: CHR_K + 2
	sw: [W]u64; rw: [W]u64; dw: [W]u64
	chr_sext(ls[:], sw[:])
	chr_zext(lr[:], rw[:])
	_ = chr_sub_raw(rw[:], sw[:], dw[:])
	r_cand: [CHR_RES_K]u64
	for i in 0 ..< CHR_RES_K { r_cand[i] = dw[i] }
	q_raw := [2]u64{dw[CHR_RES_K], dw[CHR_RES_K + 1]}
	q_k: [CHR_K]u64
	chr_sext(q_raw[:], q_k[:])
	s_cand: [CHR_K]u64
	_ = chr_add_rca(ls[:], q_k[:], 0, s_cand[:])
	chr_mux_planes(ls[:], s_cand[:], gate, s_out[:])
	chr_mux_planes(lr[:], r_cand[:], gate, r_out[:])
	return
}

// ---- C05 · Certified Transactional Reversible Lifting (0 muls, 0 divs, 0 DC drift!) ----

chr_rshift_sym_nearest :: proc "contextless" (a: []u64, shift: int, out: []u64) {
	w := len(a)
	if shift <= 0 {
		for i in 0 ..< w { out[i] = a[i] }
		return
	}
	sgn := a[w - 1]
	aw: [16]u64; mag: [16]u64; half: [16]u64; mr: [16]u64; shv: [16]u64; neg_sh: [16]u64
	chr_sext(a, aw[:w + 1])
	chr_abs(aw[:w + 1], mag[:w + 1])
	chr_splat_const(u32(1) << uint(shift - 1), half[:w + 1])
	_ = chr_add_rca(mag[:w + 1], half[:w + 1], 0, mr[:w + 1])
	for i in 0 ..< w {
		src_i := i + shift
		shv[i] = mr[src_i] if src_i < w + 1 else 0
	}
	chr_neg_raw(shv[:w], neg_sh[:w])
	chr_mux_planes(shv[:w], neg_sh[:w], sgn, out)
}

chr_rotate_c4 :: proc "contextless" (re, im: [CHR_K]u64, gate: u64, ccw: bool) -> (re_out, im_out: [CHR_K]u64) {
	lre := re; lim := im
	nr: [CHR_K]u64; ni: [CHR_K]u64
	if ccw {
		chr_neg_raw(lim[:], nr[:])
		ni = lre
	} else {
		nr = lim
		chr_neg_raw(lre[:], ni[:])
	}
	chr_mux_planes(lre[:], nr[:], gate, re_out[:])
	chr_mux_planes(lim[:], ni[:], gate, im_out[:])
	return
}

// Transactional 3-shear reversible lifting in widened K+2 = 12 scratch planes!
// order_a_pow: 2 -> b=2a, 4 -> b=2a-2a^3 (O(a^4)), 6 -> b=2a-2a^3+2a^5 (O(a^6) V2!)
chr_rotate_lift_tx :: proc "contextless" (
	re, im: [CHR_K]u64,
	p: int,
	gate: u64,
	inverse: bool,
	order_a_pow: int,
) -> (re_out, im_out: [CHR_K]u64, ovf_mask: u64) {
	lre := re; lim := im
	W :: CHR_K + 2
	x: [W]u64; y: [W]u64; s1: [W]u64; s2: [W]u64; sc: [W]u64; tmp: [W]u64
	chr_sext(lre[:], x[:])
	chr_sext(lim[:], y[:])
	p3 := p + p + p - 1
	p5 := p + p + p + p + p - 1

	eval_g :: proc "contextless" (xv: ^[W]u64, p, p3, p5, ord: int, out_s2, sc_b, tmp_b: ^[W]u64) {
		chr_rshift_sym_nearest(xv[:], p - 1, out_s2[:])
		if ord >= 4 && p3 < W {
			chr_rshift_sym_nearest(xv[:], p3, sc_b[:])
			_ = chr_sub_raw(out_s2[:], sc_b[:], tmp_b[:])
			out_s2^ = tmp_b^
		}
		if ord >= 6 && p5 < W {
			chr_rshift_sym_nearest(xv[:], p5, sc_b[:])
			_ = chr_add_rca(out_s2[:], sc_b[:], 0, tmp_b[:])
			out_s2^ = tmp_b^
		}
	}

	if !inverse {
		chr_rshift_sym_nearest(y[:], p, s1[:]); _ = chr_sub_raw(x[:], s1[:], tmp[:]); x = tmp
		eval_g(&x, p, p3, p5, order_a_pow, &s2, &sc, &tmp); _ = chr_add_rca(y[:], s2[:], 0, tmp[:]); y = tmp
		chr_rshift_sym_nearest(y[:], p, s1[:]); _ = chr_sub_raw(x[:], s1[:], tmp[:]); x = tmp
	} else {
		chr_rshift_sym_nearest(y[:], p, s1[:]); _ = chr_add_rca(x[:], s1[:], 0, tmp[:]); x = tmp
		eval_g(&x, p, p3, p5, order_a_pow, &s2, &sc, &tmp); _ = chr_sub_raw(y[:], s2[:], tmp[:]); y = tmp
		chr_rshift_sym_nearest(y[:], p, s1[:]); _ = chr_add_rca(x[:], s1[:], 0, tmp[:]); x = tmp
	}

	rc: [CHR_K]u64; ic: [CHR_K]u64
	ovf_r := chr_clamp_sym(x[:], CHR_K, rc[:])
	ovf_i := chr_clamp_sym(y[:], CHR_K, ic[:])
	ovf_mask = (ovf_r | ovf_i) & gate
	commit := gate & (~ovf_mask)
	chr_mux_planes(lre[:], rc[:], commit, re_out[:])
	chr_mux_planes(lim[:], ic[:], commit, im_out[:])
	return
}

// ---- C07 · Multibit Trapezoidal Input Coupling (U_curr + U_prev) >> 1 ----
chr_trap_avg :: proc "contextless" (u_curr, u_prev: [CHR_K]u64) -> (out: [CHR_K]u64) {
	luc := u_curr; lup := u_prev
	W :: CHR_K + 1
	uc: [W]u64; up: [W]u64; s: [W]u64
	chr_sext(luc[:], uc[:]); chr_sext(lup[:], up[:])
	_ = chr_add_rca(uc[:], up[:], 0, s[:])
	for i in 0 ..< CHR_K { out[i] = s[i + 1] }
	return out
}
