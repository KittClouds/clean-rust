package mnemogenesis_a001

// ============================================================================
// MNEMOGENESIS-A001 · Pure Integer Evaluator, Semantic Normalizer (Red Mark #1),
//                     & Dioscuri Behavioral Fingerprinting
//
// ZERO floats, ZERO `do`, ZERO `/` or `%` anywhere in this file.
// Exact mod-257 reduction uses the identity 256 == -1 (mod 257):
//   v = (v & 255) - (v >> 8)  (exact for all signed two's-complement i64!).
// ============================================================================

@(private)
iabs64 :: #force_inline proc "contextless" (v: i64) -> i64 {
	return -v if v < 0 else v
}

// Exact division-free modulo 257 reduction for any signed i64 with |v| < 2^30.
fp257_reduce :: #force_inline proc "contextless" (v: i64) -> i64 {
	r := v
	r = (r & 255) - (r >> 8)
	r = (r & 255) - (r >> 8)
	r = (r & 255) - (r >> 8)
	for r < 0 {
		r += 257
	}
	for r >= 257 {
		r -= 257
	}
	return r
}

domain_size :: #force_inline proc "contextless" (d: Domain_Id) -> int {
	switch d {
	case .D1_GF257:  return 257
	case .D2_INT128: return 128
	case .D3_BIT6:   return 64
	}
	return 64
}

domain_point :: #force_inline proc "contextless" (d: Domain_Id, idx: int) -> i64 {
	switch d {
	case .D1_GF257:  return i64(idx)
	case .D2_INT128: return i64(idx) - 64
	case .D3_BIT6:   return i64(idx)
	}
	return i64(idx)
}

domain_index :: #force_inline proc "contextless" (d: Domain_Id, x: i64) -> int {
	switch d {
	case .D1_GF257:  return int(fp257_reduce(x))
	case .D2_INT128: return int(x + 64)
	case .D3_BIT6:   return int(x & 63)
	}
	return int(x & 63)
}

// Pure integer RPN evaluation (zero floats, zero div/mod, zero heap)
expr_eval :: proc "contextless" (e: ^Expr_AST, x: i64, params: []i16 = nil) -> i64 {
	stack: [MN_MAX_RPN_OPS + 2]i64
	sp := 0
	for i := 0; i < int(e.len); i += 1 {
		ins := e.insts[i]
		switch ins.op {
		case .NOP:
		case .VAR_X:
			stack[sp] = x
			sp += 1
		case .CONST:
			stack[sp] = i64(ins.arg)
			sp += 1
		case .PARAM:
			val: i64 = 0
			if params != nil && int(ins.arg) >= 0 && int(ins.arg) < len(params) {
				val = i64(params[ins.arg])
			}
			stack[sp] = val
			sp += 1
		case .ADD:
			if sp >= 2 {
				sp -= 1
				stack[sp - 1] = stack[sp - 1] + stack[sp]
			}
		case .SUB:
			if sp >= 2 {
				sp -= 1
				stack[sp - 1] = stack[sp - 1] - stack[sp]
			}
		case .MUL:
			if sp >= 2 {
				sp -= 1
				stack[sp - 1] = stack[sp - 1] * stack[sp]
			}
		case .SHL1:
			if sp >= 1 {
				stack[sp - 1] = stack[sp - 1] << 1
			}
		case .SHL2:
			if sp >= 1 {
				stack[sp - 1] = stack[sp - 1] << 2
			}
		case .XOR:
			if sp >= 2 {
				sp -= 1
				stack[sp - 1] = (stack[sp - 1] & 63) ~ (stack[sp] & 63)
			}
		case .ABS:
			if sp >= 1 {
				stack[sp - 1] = iabs64(stack[sp - 1])
			}
		case .SQUARE:
			if sp >= 1 {
				v := stack[sp - 1]
				stack[sp - 1] = v * v
			}
		}
	}
	res := stack[0] if sp > 0 else 0
	if e.domain == .D1_GF257 {
		return fp257_reduce(res)
	}
	return res
}

// Blind World Query: ONLY legal observation channel for all learners/solvers!
world_query :: proc "contextless" (box: ^World_Box, x: i64, bill: ^Lifecycle_Bill) -> i64 {
	if bill != nil {
		bill.c_acquire_probes += 1
	}
	if box.is_incomp {
		idx := domain_index(box.domain, x)
		if idx < 0 { idx = 0 }
		if idx >= 257 { idx = 256 }
		return i64(box.truth_lut[idx])
	}
	return expr_eval(&box.truth_expr, x, nil)
}

// Exhaustive behavioral evaluation over declared domain (Dioscuri fingerprint)
expr_fingerprint :: proc "contextless" (e: ^Expr_AST, params: []i16 = nil) -> u32 {
	n := domain_size(e.domain)
	h: u32 = 2166136261
	for i := 0; i < n; i += 1 {
		x := domain_point(e.domain, i)
		y := expr_eval(e, x, params)
		v := u32(y & 0xFFFF_FFFF)
		h = (h ~ v) * 16777619
	}
	return h
}

// Exhaustive behavioral equivalence check on declared domain (0 sampling error!)
expr_equiv_exhaustive :: proc "contextless" (a: ^Expr_AST, pa: []i16, b: ^Expr_AST, pb: []i16, bill: ^Lifecycle_Bill = nil) -> bool {
	if a.domain != b.domain {
		return false
	}
	n := domain_size(a.domain)
	for i := 0; i < n; i += 1 {
		x := domain_point(a.domain, i)
		ya := expr_eval(a, x, pa)
		yb := expr_eval(b, x, pb)
		if bill != nil {
			bill.c_verify_ops += 2
		}
		if ya != yb {
			return false
		}
	}
	return true
}

// Exhaustive ground-truth verification (strictly post-hoc evaluator — NEVER called by learner during acquisition!)
eval_matches_box_exhaustive :: proc "contextless" (e: ^Expr_AST, params: []i16, box: ^World_Box) -> (exact: bool, errs: int) {
	if e.domain != box.domain {
		return false, domain_size(box.domain)
	}
	n := domain_size(box.domain)
	for i := 0; i < n; i += 1 {
		x := domain_point(box.domain, i)
		yp := expr_eval(e, x, params)
		yt := i64(box.truth_lut[i]) if box.is_incomp else expr_eval(&box.truth_expr, x, nil)
		if yp != yt {
			errs += 1
		}
	}
	return errs == 0, errs
}

// ============================================================================
// Canonical Expression Constructors
// ============================================================================

make_affine_expr :: proc "contextless" (d: Domain_Id, a, b: i16) -> Expr_AST {
	e := Expr_AST{domain = d, len = 5}
	e.insts[0] = {op = .VAR_X}
	e.insts[1] = {op = .CONST, arg = a}
	e.insts[2] = {op = .MUL}
	e.insts[3] = {op = .CONST, arg = b}
	e.insts[4] = {op = .ADD}
	e.fingerprint = expr_fingerprint(&e)
	return e
}

make_quad_expr :: proc "contextless" (d: Domain_Id, a, b, c: i16) -> Expr_AST {
	e := Expr_AST{domain = d, len = 10}
	e.insts[0] = {op = .VAR_X}
	e.insts[1] = {op = .SQUARE}
	e.insts[2] = {op = .CONST, arg = a}
	e.insts[3] = {op = .MUL}
	e.insts[4] = {op = .VAR_X}
	e.insts[5] = {op = .CONST, arg = b}
	e.insts[6] = {op = .MUL}
	e.insts[7] = {op = .ADD}
	e.insts[8] = {op = .CONST, arg = c}
	e.insts[9] = {op = .ADD}
	e.fingerprint = expr_fingerprint(&e)
	return e
}

make_xor_shift_expr :: proc "contextless" (d: Domain_Id, k, b: i16) -> Expr_AST {
	e := Expr_AST{domain = d, len = 5}
	e.insts[0] = {op = .VAR_X}
	e.insts[1] = {op = .CONST, arg = k}
	e.insts[2] = {op = .XOR}
	e.insts[3] = {op = .CONST, arg = b}
	e.insts[4] = {op = .ADD}
	e.fingerprint = expr_fingerprint(&e)
	return e
}

make_abs_affine_expr :: proc "contextless" (d: Domain_Id, a, b: i16) -> Expr_AST {
	e := Expr_AST{domain = d, len = 6}
	e.insts[0] = {op = .VAR_X}
	e.insts[1] = {op = .ABS}
	e.insts[2] = {op = .CONST, arg = a}
	e.insts[3] = {op = .MUL}
	e.insts[4] = {op = .CONST, arg = b}
	e.insts[5] = {op = .ADD}
	e.fingerprint = expr_fingerprint(&e)
	return e
}

make_compose_xor_affine_expr :: proc "contextless" (d: Domain_Id, a, k, b: i16) -> Expr_AST {
	e := Expr_AST{domain = d, len = 7}
	e.insts[0] = {op = .VAR_X}
	e.insts[1] = {op = .CONST, arg = k}
	e.insts[2] = {op = .XOR}
	e.insts[3] = {op = .CONST, arg = a}
	e.insts[4] = {op = .MUL}
	e.insts[5] = {op = .CONST, arg = b}
	e.insts[6] = {op = .ADD}
	e.fingerprint = expr_fingerprint(&e)
	return e
}

// ============================================================================
// Semantic Normalizer (Sealing Lacey Red Mark #1!)
//
// Converts syntactically disguised expressions such as:
//   - `x + x`        -> canonical `2*x + 0`
//   - `x << 1`       -> canonical `2*x + 0`
//   - `x << 2`       -> canonical `4*x + 0`
//   - `2*x + x`      -> canonical `3*x + 0`
//   - `(x + 3) + 4`  -> canonical `1*x + 7`
//   - `(x ^ 5) ^ 5`  -> canonical `1*x + 0`
//   - `3*x`          -> canonical `3*x + 0`
//
// Crucially: uses symbolic polynomial/RPN evaluation + EXHAUSTIVE verification
// on the declared domain so NO unsound rewrite can EVER be admitted!
// ============================================================================

@(private)
Sym_Poly :: struct {
	c0:      i64, // constant term
	c1:      i64, // x term
	c2:      i64, // x^2 term
	is_poly: bool,
}

// Attempt exact symbolic algebraic reduction to polynomial normal form (degree <= 2)
@(private)
expr_try_sym_poly :: proc "contextless" (e: ^Expr_AST) -> Sym_Poly {
	st: [MN_MAX_RPN_OPS + 2]Sym_Poly
	sp := 0
	for i := 0; i < int(e.len); i += 1 {
		ins := e.insts[i]
		switch ins.op {
		case .NOP:
		case .VAR_X:
			st[sp] = {c0 = 0, c1 = 1, c2 = 0, is_poly = true}
			sp += 1
		case .CONST:
			st[sp] = {c0 = i64(ins.arg), c1 = 0, c2 = 0, is_poly = true}
			sp += 1
		case .PARAM:
			return {is_poly = false}
		case .ADD:
			if sp < 2 { return {is_poly = false} }
			sp -= 1
			a, b := st[sp - 1], st[sp]
			if !a.is_poly || !b.is_poly { return {is_poly = false} }
			st[sp - 1] = {c0 = a.c0 + b.c0, c1 = a.c1 + b.c1, c2 = a.c2 + b.c2, is_poly = true}
		case .SUB:
			if sp < 2 { return {is_poly = false} }
			sp -= 1
			a, b := st[sp - 1], st[sp]
			if !a.is_poly || !b.is_poly { return {is_poly = false} }
			st[sp - 1] = {c0 = a.c0 - b.c0, c1 = a.c1 - b.c1, c2 = a.c2 - b.c2, is_poly = true}
		case .MUL:
			if sp < 2 { return {is_poly = false} }
			sp -= 1
			a, b := st[sp - 1], st[sp]
			if !a.is_poly || !b.is_poly { return {is_poly = false} }
			// Degree must remain <= 2
			if (a.c2 != 0 && (b.c1 != 0 || b.c2 != 0)) || (b.c2 != 0 && (a.c1 != 0 || a.c2 != 0)) {
				return {is_poly = false}
			}
			st[sp - 1] = {
				c0 = a.c0 * b.c0,
				c1 = a.c0 * b.c1 + a.c1 * b.c0,
				c2 = a.c0 * b.c2 + a.c1 * b.c1 + a.c2 * b.c0,
				is_poly = true,
			}
		case .SHL1:
			if sp < 1 || !st[sp - 1].is_poly { return {is_poly = false} }
			st[sp - 1].c0 <<= 1
			st[sp - 1].c1 <<= 1
			st[sp - 1].c2 <<= 1
		case .SHL2:
			if sp < 1 || !st[sp - 1].is_poly { return {is_poly = false} }
			st[sp - 1].c0 <<= 2
			st[sp - 1].c1 <<= 2
			st[sp - 1].c2 <<= 2
		case .SQUARE:
			if sp < 1 || !st[sp - 1].is_poly || st[sp - 1].c2 != 0 { return {is_poly = false} }
			a := st[sp - 1]
			st[sp - 1] = {
				c0 = a.c0 * a.c0,
				c1 = 2 * a.c0 * a.c1,
				c2 = a.c1 * a.c1,
				is_poly = true,
			}
		case .XOR, .ABS:
			return {is_poly = false}
		}
	}
	if sp != 1 {
		return {is_poly = false}
	}
	return st[0]
}

// Peephole XOR involution rewrite: (x ^ k) ^ k -> x; x ^ 0 -> x; (x ^ a) ^ b -> x ^ (a ^ b)
@(private)
expr_peephole_xor :: proc "contextless" (e: ^Expr_AST) -> Expr_AST {
	out := e^
	// Match `[VAR_X, CONST(a), XOR, CONST(b), XOR, ...]`
	if out.len >= 5 &&
		out.insts[0].op == .VAR_X &&
		out.insts[1].op == .CONST &&
		out.insts[2].op == .XOR &&
		out.insts[3].op == .CONST &&
		out.insts[4].op == .XOR {
		k := (out.insts[1].arg & 63) ~ (out.insts[3].arg & 63)
		if k == 0 {
			// Exact involution: replace first 5 instructions with [VAR_X]
			res := Expr_AST{domain = out.domain}
			res.insts[0] = {op = .VAR_X}
			res.len = 1
			for i := 5; i < int(out.len); i += 1 {
				res.insts[res.len] = out.insts[i]
				res.len += 1
			}
			return res
		}
		res := Expr_AST{domain = out.domain}
		res.insts[0] = {op = .VAR_X}
		res.insts[1] = {op = .CONST, arg = k}
		res.insts[2] = {op = .XOR}
		res.len = 3
		for i := 5; i < int(out.len); i += 1 {
			res.insts[res.len] = out.insts[i]
			res.len += 1
		}
		return res
	}
	return out
}

// Canonical Semantic Normalizer + Exhaustive Domain Soundness Check!
expr_normalize :: proc "contextless" (raw: ^Expr_AST, bill: ^Lifecycle_Bill = nil) -> Expr_AST {
	if bill != nil {
		bill.c_consolidate += 8
	}
	// Step 1: XOR peephole (turns `(x ^ 5) ^ 5` into `x` so poly reduction catches it!)
	step1 := expr_peephole_xor(raw)

	// Step 2: Symbolic polynomial normalization (catches `x+x`, `x<<1`, `x<<2`, `2*x+x`, `(x+3)+4`, etc.)
	sp := expr_try_sym_poly(&step1)
	if sp.is_poly {
		cand: Expr_AST
		if sp.c2 == 0 {
			a := sp.c1
			b := sp.c0
			if raw.domain == .D1_GF257 {
				a = fp257_reduce(a)
				b = fp257_reduce(b)
			}
			if a >= -32000 && a <= 32000 && b >= -32000 && b <= 32000 {
				cand = make_affine_expr(raw.domain, i16(a), i16(b))
				cand.flags |= 1
				if expr_equiv_exhaustive(&cand, nil, raw, nil, bill) {
					return cand
				}
			}
		} else {
			a, b, c := sp.c2, sp.c1, sp.c0
			if raw.domain == .D1_GF257 {
				a = fp257_reduce(a)
				b = fp257_reduce(b)
				c = fp257_reduce(c)
			}
			if a >= -32000 && a <= 32000 && b >= -32000 && b <= 32000 && c >= -32000 && c <= 32000 {
				cand = make_quad_expr(raw.domain, i16(a), i16(b), i16(c))
				cand.flags |= 1
				if expr_equiv_exhaustive(&cand, nil, raw, nil, bill) {
					return cand
				}
			}
		}
	}

	// Step 3: Canonicalize `(x ^ k)` without `+ b` -> `(x ^ k) + 0`
	if step1.len == 3 && step1.insts[0].op == .VAR_X && step1.insts[1].op == .CONST && step1.insts[2].op == .XOR {
		cand := make_xor_shift_expr(raw.domain, step1.insts[1].arg, 0)
		cand.flags |= 1
		if expr_equiv_exhaustive(&cand, nil, raw, nil, bill) {
			return cand
		}
	}

	// Step 4: Canonicalize `|x| * a` -> `|x| * a + 0`
	if step1.len == 4 && step1.insts[0].op == .VAR_X && step1.insts[1].op == .ABS && step1.insts[2].op == .CONST && step1.insts[3].op == .MUL {
		cand := make_abs_affine_expr(raw.domain, step1.insts[2].arg, 0)
		cand.flags |= 1
		if expr_equiv_exhaustive(&cand, nil, raw, nil, bill) {
			return cand
		}
	}

	// Preserve peephole rewrite if sound, else original
	step1.fingerprint = expr_fingerprint(&step1)
	if expr_equiv_exhaustive(&step1, nil, raw, nil, bill) {
		step1.flags |= 1
		return step1
	}
	res := raw^
	res.fingerprint = expr_fingerprint(&res)
	return res
}

// Structural equality of two normalized/raw ASTs (ignoring fingerprint/flags)
expr_struct_eq :: proc "contextless" (a, b: ^Expr_AST) -> bool {
	if a.len != b.len || a.domain != b.domain {
		return false
	}
	for i := 0; i < int(a.len); i += 1 {
		if a.insts[i].op != b.insts[i].op || a.insts[i].arg != b.insts[i].arg {
			return false
		}
	}
	return true
}
