package phantomwing

// ============================================================================
// Experiment 1: Shadow Challenger Compiler & Bounded Intermediate Library
// Zero floats, zero `do`, zero heap allocations (stack open-addressing dedup).
// Preserves active law strictly intact while constructing a rival circuit from
// pins, AND, OR, XOR (raw + conditional residuals).
// ============================================================================

PW_Cand_Table :: struct {
	keys:  [PW_SEEN_CAP]u32,
	used:  [PW_SEEN_CAP]u8,
	errs:  [PW_MAX_CANDS]u8,
	vals:  [PW_MAX_CANDS]u32,
	count: int,
}

@(private)
pw_hash_tt :: #force_inline proc "contextless" (v: u32) -> int {
	x := v * 0x9e37_79b1
	x = x ~ (x >> 16)
	return int(x & u32(PW_SEEN_MASK))
}

@(private)
pw_table_reset :: #force_inline proc "contextless" (t: ^PW_Cand_Table) {
	t.used = {}
	t.count = 0
}

@(private)
pw_table_insert :: proc "contextless" (
	t: ^PW_Cand_Table,
	v: u32,
	err: u8,
	dedup_ops: ^u64,
	dedup_hits: ^u32,
) {
	idx := pw_hash_tt(v)
	for step in 0 ..< PW_SEEN_CAP {
		slot := (idx + step) & PW_SEEN_MASK
		dedup_ops^ += 1
		if t.used[slot] == 0 {
			if t.count < PW_MAX_CANDS {
				t.used[slot] = 1
				t.keys[slot] = v
				t.vals[t.count] = v
				t.errs[t.count] = err
				t.count += 1
			}
			return
		}
		if t.keys[slot] == v {
			dedup_hits^ += 1
			return
		}
	}
}

// Deterministic insertion sort by (err, val) on small slices (no allocs).
@(private)
pw_sort_cands :: proc "contextless" (vals: []u32, errs: []u8, n: int) {
	for i in 1 ..< n {
		kv := vals[i]
		ke := errs[i]
		j := i - 1
		for j >= 0 && (errs[j] > ke || (errs[j] == ke && vals[j] > kv)) {
			vals[j + 1] = vals[j]
			errs[j + 1] = errs[j]
			j -= 1
		}
		vals[j + 1] = kv
		errs[j + 1] = ke
	}
}

PW_Compile_Result :: struct {
	tt:         u32,
	guard_pin:  u8,
	guard_op:   u8,
	depth:      u8,
	err:        u8,
	interm_n:   u8,
	interm:     [PW_MAX_INTERM]PW_Interm_16,
	dedup_hits: u32,
	ledger:     PW_Cost_Ledger,
}

// Ordinary beam / greedy / diverse search (exact match to sigma5.py solve()).
// Always enforces label isolation: only reads y_obs & mask.
pw_compile_beam :: proc "contextless" (
	y_obs: u32,
	mask: u32,
	width: int,
	diverse: bool,
	follow_mode: int, // 0=none, 1=coverage (v&pin), 2=subset (mask&pin)
	tbl: ^PW_Cand_Table,
) -> (res: PW_Compile_Result) {
	y := y_obs & mask
	w := width
	if w > 16 { w = 16 }
	if w < 1 { w = 1 }

	current: [16]u32
	cur_n := PW_PINS_COUNT
	for i in 0 ..< PW_PINS_COUNT {
		current[i] = PW_PINS[i]
	}

	best := PW_PINS[0]
	best_err := pw_err32(best, y, mask)
	for i in 1 ..< PW_PINS_COUNT {
		e := pw_err32(PW_PINS[i], y, mask)
		if e < best_err {
			best = PW_PINS[i]
			best_err = e
		}
	}

	res.guard_pin = 255
	res.guard_op = PW_GUARD_RAW
	res.depth = 3
	res.ledger.memory_peak_bytes = u64(size_of(PW_Cand_Table))

	for d in 0 ..< 3 {
		pw_table_reset(tbl)
		for ai in 0 ..< cur_n {
			a := current[ai]
			for bi in 0 ..< (PW_PINS_COUNT + cur_n) {
				b: u32
				if bi < PW_PINS_COUNT {
					b = PW_PINS[bi]
				} else {
					b = current[bi - PW_PINS_COUNT]
				}
				outs := [3]u32{a & b, a ~ b, a | b}
				for k in 0 ..< 3 {
					v := outs[k]
					res.ledger.candidate_eval_ops += 1
					res.ledger.total_gate_bill += 1
					e := u8(pw_err32(v, y, mask))
					pw_table_insert(tbl, v, e, &res.ledger.dedup_ops, &res.dedup_hits)
				}
			}
		}

		pw_sort_cands(tbl.vals[:], tbl.errs[:], tbl.count)
		if tbl.count > 0 && int(tbl.errs[0]) < best_err {
			best = tbl.vals[0]
			best_err = int(tbl.errs[0])
		}

		if d == 0 && follow_mode != 0 && w == 8 && tbl.count > 0 {
			kept: [16]u32
			kn := 0
			top_k := min(3, tbl.count)
			for i in 0 ..< top_k {
				kept[kn] = tbl.vals[i]
				kn += 1
			}
			for pi in 0 ..< PW_PINS_COUNT {
				pin := PW_PINS[pi]
				best_p := tbl.vals[0]
				best_pe := 999
				best_se := 999
				for ci in 0 ..< tbl.count {
					v := tbl.vals[ci]
					se := int(tbl.errs[ci])
					pe: int
					if follow_mode == 1 {
						pe = pw_err32(v & pin, y, mask)
					} else {
						pe = pw_err32(v, y, mask & pin)
					}
					res.ledger.rank_aux_ops += 1
					if pe < best_pe || (pe == best_pe && (se < best_se || (se == best_se && v < best_p))) {
						best_pe = pe
						best_se = se
						best_p = v
					}
				}
				found := false
				for ki in 0 ..< kn {
					if kept[ki] == best_p { found = true; break }
				}
				if !found && kn < w {
					kept[kn] = best_p
					kn += 1
				}
			}
			for ci in 0 ..< tbl.count {
				if kn >= w { break }
				v := tbl.vals[ci]
				found := false
				for ki in 0 ..< kn {
					if kept[ki] == v { found = true; break }
				}
				if !found {
					kept[kn] = v
					kn += 1
				}
			}
			cur_n = kn
			for i in 0 ..< kn { current[i] = kept[i] }
		} else if diverse && tbl.count > 0 {
			cur_n = 1
			current[0] = tbl.vals[0]
			res_n := min(32, tbl.count)
			used_r: [32]u8
			used_r[0] = 1
			for cur_n < w {
				best_idx := -1
				best_score := -100000
				for ci in 1 ..< res_n {
					if used_r[ci] != 0 { continue }
					v := tbl.vals[ci]
					min_d := 33
					for ui in 0 ..< cur_n {
						dd := pw_pop32((v ~ current[ui]) & mask)
						if dd < min_d { min_d = dd }
					}
					res.ledger.rank_aux_ops += u64(cur_n)
					sc := min_d - 2 * int(tbl.errs[ci])
					if sc > best_score {
						best_score = sc
						best_idx = ci
					}
				}
				if best_idx < 0 { break }
				used_r[best_idx] = 1
				current[cur_n] = tbl.vals[best_idx]
				cur_n += 1
			}
		} else {
			cur_n = min(w, tbl.count)
			for i in 0 ..< cur_n {
				current[i] = tbl.vals[i]
			}
		}
	}

	// Preserve up to PW_MAX_INTERM surviving intermediates.
	save_n := min(PW_MAX_INTERM, cur_n)
	res.interm_n = u8(save_n)
	for i in 0 ..< save_n {
		res.interm[i] = PW_Interm_16{
			truth_table = current[i],
			scope_mask  = mask,
			cost_gates  = u16(res.ledger.total_gate_bill),
			train_err   = u8(pw_err32(current[i], y, mask)),
			depth       = 3,
			guard_pin   = 255,
			guard_op    = PW_GUARD_RAW,
		}
	}
	res.tt = best
	res.err = u8(best_err)
	return res
}

// Conditional residual beam (necessary AND guard, exact sigma5 conditional()).
pw_compile_conditional_hard :: proc "contextless" (
	y_obs: u32,
	mask: u32,
	tbl: ^PW_Cand_Table,
) -> (res: PW_Compile_Result) {
	y := y_obs & mask
	guard_cnt := 0
	guard_idx := -1
	for pi in 0 ..< PW_PINS_COUNT {
		res.ledger.guard_gen_ops += 1
		if y != 0 && (y & ~PW_PINS[pi]) == 0 {
			guard_cnt += 1
			guard_idx = pi
		}
	}
	if guard_cnt != 1 {
		r := pw_compile_beam(y, mask, PW_BEAM_WIDTH, false, 0, tbl)
		r.ledger.guard_gen_ops += res.ledger.guard_gen_ops
		return r
	}
	p := PW_PINS[guard_idx]
	scope := mask & p
	wires: [4]u32
	wn := 0
	for pi in 0 ..< PW_PINS_COUNT {
		if pi != guard_idx {
			wires[wn] = PW_PINS[pi]
			wn += 1
		}
	}
	active: [8]u32
	an := 4
	for i in 0 ..< 4 { active[i] = wires[i] }
	best := wires[0]
	best_err := pw_err32(best, y, scope)
	for i in 1 ..< 4 {
		e := pw_err32(wires[i], y, scope)
		if e < best_err { best = wires[i]; best_err = e }
	}
	for _ in 0 ..< 2 {
		pw_table_reset(tbl)
		for ai in 0 ..< an {
			a := active[ai]
			for bi in 0 ..< (4 + an) {
				b := wires[bi] if bi < 4 else active[bi - 4]
				outs := [3]u32{a & b, a ~ b, a | b}
				for k in 0 ..< 3 {
					v := outs[k]
					res.ledger.candidate_eval_ops += 1
					res.ledger.total_gate_bill += 1
					pw_table_insert(tbl, v, u8(pw_err32(v, y, scope)), &res.ledger.dedup_ops, &res.dedup_hits)
				}
			}
		}
		pw_sort_cands(tbl.vals[:], tbl.errs[:], tbl.count)
		if tbl.count > 0 && int(tbl.errs[0]) < best_err {
			best = tbl.vals[0]
			best_err = int(tbl.errs[0])
		}
		an = min(8, tbl.count)
		for i in 0 ..< an { active[i] = tbl.vals[i] }
	}
	res.ledger.total_gate_bill += 1 // final AND gate
	res.tt = best & p
	res.err = u8(pw_err32(res.tt, y, mask))
	res.guard_pin = u8(guard_idx)
	res.guard_op = PW_GUARD_AND
	res.depth = 3
	res.ledger.memory_peak_bytes = u64(size_of(PW_Cand_Table))
	return res
}

// Compact residual solver shared by compact_hard, soft, and shadow_pw.
@(private)
pw_solve_leaf_pair_residual :: proc "contextless" (
	y: u32,
	mask: u32,
	guard_idx: int,
	op: u8, // PW_GUARD_AND, PW_GUARD_OR, or PW_GUARD_XOR
	res: ^PW_Compile_Result,
) -> (final_tt: u32) {
	p := PW_PINS[guard_idx]
	scope: u32
	target_y: u32
	if op == PW_GUARD_OR {
		scope = mask & ~p
		target_y = y
	} else if op == PW_GUARD_AND {
		scope = mask & p
		target_y = y
	} else {
		// XOR peel: solve y ^ p on full mask!
		scope = mask
		target_y = (y ~ p) & mask
	}
	wires: [4]u32
	wn := 0
	for pi in 0 ..< PW_PINS_COUNT {
		if pi != guard_idx {
			wires[wn] = PW_PINS[pi]
			wn += 1
		}
	}
	// C(4,2)*3 = 18 depth-1 leaves
	leaves: [18]u32
	ln := 0
	best := wires[0]
	best_err := pw_err32(best, target_y, scope)
	for i in 0 ..< 4 {
		for j in (i + 1) ..< 4 {
			outs := [3]u32{wires[i] & wires[j], wires[i] ~ wires[j], wires[i] | wires[j]}
			for k in 0 ..< 3 {
				v := outs[k]
				leaves[ln] = v
				ln += 1
				res.ledger.candidate_eval_ops += 1
				res.ledger.total_gate_bill += 1
				e := pw_err32(v, target_y, scope)
				if e < best_err {
					best = v
					best_err = e
				}
			}
		}
	}
	// C(18,2)*3 = 459 depth-2 combinations (exact parity with sigma5 compact/soft!)
	for i in 0 ..< ln {
		for j in (i + 1) ..< ln {
			outs := [3]u32{leaves[i] & leaves[j], leaves[i] ~ leaves[j], leaves[i] | leaves[j]}
			for k in 0 ..< 3 {
				v := outs[k]
				res.ledger.candidate_eval_ops += 1
				res.ledger.total_gate_bill += 1
				e := pw_err32(v, target_y, scope)
				if e < best_err {
					best = v
					best_err = e
				}
			}
		}
	}
	// Preserve top 8 distinct leaves as reusable intermediates (bounded!).
	save_n := min(PW_MAX_INTERM, ln)
	res.interm_n = u8(save_n)
	for i in 0 ..< save_n {
		res.interm[i] = PW_Interm_16{
			truth_table = leaves[i],
			scope_mask  = scope,
			cost_gates  = u16(i + 1),
			train_err   = u8(pw_err32(leaves[i], target_y, scope)),
			depth       = 1,
			guard_pin   = u8(guard_idx),
			guard_op    = op,
		}
	}
	res.ledger.total_gate_bill += 1 // final guard gate
	if op == PW_GUARD_OR {
		return best | p
	} else if op == PW_GUARD_AND {
		return best & p
	}
	return best ~ p
}

// Compact hard necessary AND / sufficient OR (exact match to sigma5 compact()).
pw_compile_compact_hard :: proc "contextless" (
	y_obs: u32,
	mask: u32,
	tbl: ^PW_Cand_Table,
) -> (res: PW_Compile_Result) {
	y := y_obs & mask
	opt_cnt := 0
	opt_pin := -1
	opt_op := PW_GUARD_RAW
	for pi in 0 ..< PW_PINS_COUNT {
		res.ledger.guard_gen_ops += 2
		p := PW_PINS[pi]
		if y != 0 && (y & ~p) == 0 {
			opt_cnt += 1; opt_pin = pi; opt_op = PW_GUARD_AND
		}
		if (mask ~ y) != 0 && ((mask ~ y) & p) == 0 {
			opt_cnt += 1; opt_pin = pi; opt_op = PW_GUARD_OR
		}
	}
	if opt_cnt != 1 {
		r := pw_compile_beam(y, mask, PW_BEAM_WIDTH, false, 0, tbl)
		r.ledger.guard_gen_ops += res.ledger.guard_gen_ops
		return r
	}
	res.tt = pw_solve_leaf_pair_residual(y, mask, opt_pin, opt_op, &res)
	res.err = u8(pw_err32(res.tt, y, mask))
	res.guard_pin = u8(opt_pin)
	res.guard_op = opt_op
	res.depth = 3
	res.ledger.memory_peak_bytes = u64(size_of(PW_Interm_16) * PW_MAX_INTERM)
	return res
}

// Soft necessary AND / sufficient OR tolerating <= 1 exception (exact match to sigma5 soft()).
pw_compile_soft :: proc "contextless" (
	y_obs: u32,
	mask: u32,
	tbl: ^PW_Cand_Table,
) -> (res: PW_Compile_Result) {
	y := y_obs & mask
	best0 := 999
	best1 := 999
	best_pin := -1
	best_op := PW_GUARD_RAW
	for pi in 0 ..< PW_PINS_COUNT {
		p := PW_PINS[pi]
		res.ledger.guard_gen_ops += 2
		e_and := pw_pop32(y & ~p)
		if e_and < best0 {
			best1 = best0; best0 = e_and; best_pin = pi; best_op = PW_GUARD_AND
		} else if e_and < best1 {
			best1 = e_and
		}
		e_or := pw_pop32((mask ~ y) & p)
		if e_or < best0 {
			best1 = best0; best0 = e_or; best_pin = pi; best_op = PW_GUARD_OR
		} else if e_or < best1 {
			best1 = e_or
		}
	}
	if best0 > 1 || best0 == best1 {
		r := pw_compile_beam(y, mask, PW_BEAM_WIDTH, false, 0, tbl)
		r.ledger.guard_gen_ops += res.ledger.guard_gen_ops
		return r
	}
	res.tt = pw_solve_leaf_pair_residual(y, mask, best_pin, best_op, &res)
	res.err = u8(pw_err32(res.tt, y, mask))
	res.guard_pin = u8(best_pin)
	res.guard_op = best_op
	res.depth = 3
	res.ledger.memory_peak_bytes = u64(size_of(PW_Interm_16) * PW_MAX_INTERM)
	return res
}

// Phantomwing Σ5 Shadow Challenger Compiler:
//   - Keeps active_tt intact (passed in by caller, never mutated).
//   - Evaluates AND, OR (<=1 soft guard), AND checks XOR-peel residual when
//     no unique AND/OR guard fires (closing sealed_neg_parity cleanly!).
//   - Emits PW_Shadow_Proposal_64 with input_scope, provenance, disagreement_mask,
//     full cost ledger, and bounded <=8 intermediates.
pw_compile_shadow_proposal :: proc "contextless" (
	active_res: ^PW_Compile_Result,
	y_obs: u32,
	mask: u32,
	epoch: u32,
	tbl: ^PW_Cand_Table,
) -> (prop: PW_Shadow_Proposal_64, chal: PW_Compile_Result) {
	y := y_obs & mask
	// Step 1: check soft AND/OR guards (10 tests).
	best0 := 999
	best1 := 999
	best_pin := -1
	best_op := PW_GUARD_RAW
	for pi in 0 ..< PW_PINS_COUNT {
		p := PW_PINS[pi]
		chal.ledger.guard_gen_ops += 2
		e_and := pw_pop32(y & ~p)
		if e_and < best0 {
			best1 = best0; best0 = e_and; best_pin = pi; best_op = PW_GUARD_AND
		} else if e_and < best1 {
			best1 = e_and
		}
		e_or := pw_pop32((mask ~ y) & p)
		if e_or < best0 {
			best1 = best0; best0 = e_or; best_pin = pi; best_op = PW_GUARD_OR
		} else if e_or < best1 {
			best1 = e_or
		}
	}

	if best0 <= 1 && best0 < best1 {
		chal.tt = pw_solve_leaf_pair_residual(y, mask, best_pin, best_op, &chal)
		chal.err = u8(pw_err32(chal.tt, y, mask))
		chal.guard_pin = u8(best_pin)
		chal.guard_op = best_op
		chal.depth = 3
		chal.ledger.memory_peak_bytes = u64(size_of(PW_Interm_16) * PW_MAX_INTERM)
	} else {
		// Step 2: test single-pin XOR-peel residual (5 tests) ONLY if active has error > 0!
		if active_res.err > 0 {
			xor_best_tt := active_res.tt
			xor_best_err := int(active_res.err)
			xor_best_pin := -1
			for pi in 0 ..< PW_PINS_COUNT {
				chal.ledger.guard_gen_ops += 1
				// Screen by 1-pin Walsh correlation with residual on mask!
				p := PW_PINS[pi]
				rem := (y ~ p) & mask
				// Try compact leaf-pair search only if XOR-peel increases pin structure (avoid wasted bills on random).
				ones := pw_pop32(rem)
				if ones == 0 {
					xor_best_tt = p
					xor_best_err = 0
					xor_best_pin = pi
					break
				}
				// Fast 1-pin correlation screen against remaining 4 pins (4 ops each).
				max_bias := 0
				half := pw_pop32(mask)
				for qi in 0 ..< PW_PINS_COUNT {
					if qi == pi { continue }
					chal.ledger.rank_aux_ops += 1
					match_q := pw_pop32(((rem ~ PW_PINS[qi]) & mask))
					bias := match_q * 2 - half
					if bias < 0 { bias = -bias }
					if bias > max_bias { max_bias = bias }
				}
				if max_bias >= 6 {
					cand := pw_solve_leaf_pair_residual(y, mask, pi, PW_GUARD_XOR, &chal)
					ce := pw_err32(cand, y, mask)
					if ce < xor_best_err {
						xor_best_tt = cand
						xor_best_err = ce
						xor_best_pin = pi
					}
					if ce == 0 { break }
				}
			}
			if xor_best_pin >= 0 {
				chal.tt = xor_best_tt
				chal.err = u8(xor_best_err)
				chal.guard_pin = u8(xor_best_pin)
				chal.guard_op = PW_GUARD_XOR
				chal.depth = 3
			} else {
				// Reuse active deterministic fallback (zero duplicate gate bill).
				chal.tt = active_res.tt
				chal.err = active_res.err
				chal.guard_pin = 255
				chal.guard_op = PW_GUARD_RAW
				chal.depth = active_res.depth
				chal.interm = active_res.interm
				chal.interm_n = active_res.interm_n
			}
		} else {
			chal.tt = active_res.tt
			chal.err = active_res.err
			chal.guard_pin = 255
			chal.guard_op = PW_GUARD_RAW
			chal.depth = active_res.depth
		}
	}
	_ = tbl

	dis := (active_res.tt ~ chal.tt) & ~mask
	prov := pw_fnv1a_init()
	prov = pw_fnv1a_u64(prov, u64(PW_COMP_SHADOW_PW))
	prov = pw_fnv1a_u64(prov, u64(chal.guard_pin) | (u64(chal.guard_op) << 8) | (u64(epoch) << 16))
	prov = pw_fnv1a_u64(prov, u64(active_res.tt) | (u64(chal.tt) << 32))

	bel := PW_BELNAP_NEITHER
	auth := PW_AUTH_HOLD_ACTIVE
	if chal.tt != active_res.tt {
		if chal.err < active_res.err {
			bel = PW_BELNAP_TRUE
			auth = PW_AUTH_PROPOSED
		} else if chal.err == active_res.err {
			bel = PW_BELNAP_CONTESTED
			auth = PW_AUTH_PROPOSED
		} else {
			bel = PW_BELNAP_FALSE
			auth = PW_AUTH_HOLD_ACTIVE
		}
	}

	prop = PW_Shadow_Proposal_64{
		active_tt         = active_res.tt,
		challenger_tt     = chal.tt,
		input_scope_mask  = mask,
		disagreement_mask = dis,
		epoch             = epoch,
		compile_gates     = u32(chal.ledger.total_gate_bill),
		aux_ops           = u32(chal.ledger.guard_gen_ops + chal.ledger.rank_aux_ops + chal.ledger.dedup_ops),
		dedup_hits        = chal.dedup_hits,
		guard_pin         = chal.guard_pin,
		guard_op          = chal.guard_op,
		err_active        = active_res.err,
		err_challenger    = chal.err,
		belnap            = bel,
		auth_status       = auth,
		witness_channel   = PW_WIT_CLOSED,
		interm_count      = interm_count_clamp(&chal),
		compiler_id       = PW_COMP_SHADOW_PW,
		provenance_tag    = prov,
	}
	prop.proposal_digest64 = pw_proposal_digest(&prop)
	return prop, chal
}

// Helper avoiding field name typo:
@(private)
interm_count_clamp :: #force_inline proc "contextless" (c: ^PW_Compile_Result) -> u8 {
	return c.interm_n if c.interm_n <= PW_MAX_INTERM else PW_MAX_INTERM
}
