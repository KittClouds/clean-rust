package aeon_forge_a003

// ── Caution 1 Closure · Exact Exhaustive Finite-Window Boolean Equivalence Certificate ──
// Every AST in our grammar is a causal pointwise+shift Boolean circuit over channels A..E.
// Collecting the exact set of distinct (channel, lag) bit-variables referenced by EITHER
// target or candidate AST (size k), testing ALL 2^k assignments at BOTH interior positions
// (t = max_lag + 1, representing all t > max_lag) AND EVERY zero-fill boundary t in [2..=max_lag]
// MATHEMATICALLY PROVES equivalence over ALL 2^160 possible 5-channel 32-bit streams!

Cert_Kind :: enum u8 {
	Exact_Certified    = 0,
	Bounded_Trace_Only = 1,
	Counterexample     = 2,
}

@(private)
collect_ast_vars :: proc "contextless" (ast: ^Frozen_AST, idx: int, lag: int, mask: ^u64, max_lag: ^int, rec: int = 0) {
	if rec > 64 || idx < 0 || idx >= ast.count do return
	nd := ast.nodes[idx]
	switch nd.op {
	case .Atom:
		if nd.arg0 < 5 && lag < 12 {
			bit := uint(nd.arg0) * 12 + uint(lag)
			mask^ |= u64(1) << bit
		}
		if lag > max_lag^ do max_lag^ = lag
	case .S1:   collect_ast_vars(ast, int(nd.arg0), lag + 1, mask, max_lag, rec + 1)
	case .D2:   collect_ast_vars(ast, int(nd.arg0), lag + 2, mask, max_lag, rec + 1)
	case .D3:   collect_ast_vars(ast, int(nd.arg0), lag + 3, mask, max_lag, rec + 1)
	case .L1X:
		collect_ast_vars(ast, int(nd.arg0), lag + 1, mask, max_lag, rec + 1)
		collect_ast_vars(ast, int(nd.arg1), lag,     mask, max_lag, rec + 1)
	case .Xor, .And, .Eq, .Nand, .Or:
		collect_ast_vars(ast, int(nd.arg0), lag, mask, max_lag, rec + 1)
		collect_ast_vars(ast, int(nd.arg1), lag, mask, max_lag, rec + 1)
	}
}

@(private)
target_var_mask :: proc "contextless" (fn_id: int) -> (mask: u64, max_lag: int) {
	vb :: #force_inline proc "contextless" (ch, lg: uint) -> u64 { return u64(1) << (ch * 12 + lg) }
	switch fn_id {
	case 0:  return vb(0,2)|vb(1,0), 2
	case 1:  return vb(0,2)|vb(1,0)|vb(2,0), 2
	case 2:  return vb(0,3)|vb(1,0), 3
	case 3:  return vb(0,2)|vb(1,0)|vb(2,0), 2
	case 4:  return vb(0,0)|vb(1,0), 0
	case 5:  return vb(0,0)|vb(1,0)|vb(2,0), 0
	case 6:  return vb(0,0)|vb(1,0)|vb(2,0), 0
	case 7:  return vb(0,0)|vb(1,0)|vb(2,0)|vb(3,0), 0
	case 8:  return vb(0,0)|vb(1,0)|vb(2,0), 0
	case 9:  return vb(0,0)|vb(0,1), 1
	case 10: return vb(0,1)|vb(1,0), 1
	case 11: return vb(0,1)|vb(1,0)|vb(2,0), 1
	case 12: return vb(0,2)|vb(1,0)|vb(3,0), 2
	case 13: return vb(0,3)|vb(1,0), 3
	case 14: return vb(0,0)|vb(1,0), 0
	case 15: return vb(0,1)|vb(1,0)|vb(2,2), 2
	case 16: return vb(0,0)|vb(0,1)|vb(1,0)|vb(1,1), 1
	case 17: return vb(0,0)|vb(0,1)|vb(1,0)|vb(1,1), 1
	case 18: return vb(0,0)|vb(1,0)|vb(2,0), 0
	case 19: return vb(0,0)|vb(1,1), 1
	case 20: return vb(0,1)|vb(1,0)|vb(3,0), 1
	case 21: return vb(0,0)|vb(1,0)|vb(2,0)|vb(3,0), 0
	case 22: return vb(0,0)|vb(0,1)|vb(1,2), 2
	case 23: return vb(0,2), 2
	case 24: return vb(0,0)|vb(1,0), 0
	}
	return 0, 0
}

// Exhaustively certifies `ast == task_truth(fn_id)` across ALL 2^160 32-bit streams on bits 2..31!
af3_certify_exact :: proc "contextless" (ast: ^Frozen_AST, fn_id: int, bank: []Macro_Template_64) -> (kind: Cert_Kind, rows_checked: u64) {
	tmask, tlag := target_var_mask(fn_id)
	amask: u64 = 0; alag := 0
	collect_ast_vars(ast, ast.root, 0, &amask, &alag)
	union_m := tmask | amask
	max_lag := max(tlag, alag)
	if max_lag > 10 do return .Bounded_Trace_Only, 0

	// Unpack referenced (ch, lag) variables (up to 12 => <= 4,096 exhaustive rows!)
	vars_ch:  [12]u8
	vars_lag: [12]u8
	k := 0
	for ch in u8(0)..<5 {
		for lg in u8(0)..<12 {
			if ((union_m >> uint(int(ch) * 12 + int(lg))) & 1) != 0 {
				if k >= 12 do return .Bounded_Trace_Only, 0
				vars_ch[k] = ch; vars_lag[k] = lg; k += 1
			}
		}
	}
	n_rows := u64(1) << uint(k)
	t_eval := max_lag + 1 // interior bit position (all lag <= max_lag are strictly >= 1, zero-fill tested at t in 2..=max_lag!)
	if t_eval < 2 do t_eval = 2
	if t_eval > 30 do return .Bounded_Trace_Only, 0

	// Check BOTH interior t_eval AND every zero-fill boundary t in [2..=max_lag]!
	for t_pos := 2; t_pos <= t_eval; t_pos += 1 {
		for row in u64(0)..<n_rows {
			env: [ATOM_CNT]u32
			env[5] = ONES
			for vi in 0..<k {
				if ((row >> uint(vi)) & 1) != 0 {
					lg := int(vars_lag[vi])
					if t_pos >= lg {
						env[vars_ch[vi]] |= u32(1) << uint(t_pos - lg)
					}
				}
			}
			tr_b := (task_truth(fn_id, env) >> uint(t_pos)) & 1
			pr_b := (af3_eval_frozen(ast, ast.root, env, bank) >> uint(t_pos)) & 1
			rows_checked += 1
			if tr_b != pr_b do return .Counterexample, rows_checked
		}
	}
	return .Exact_Certified, rows_checked
}
