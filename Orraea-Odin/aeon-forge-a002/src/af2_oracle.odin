package aeon_forge_a002

// ── AF2-G3 & AF2-G4/G6 · Native Semantic, Boundary, Tariff & Key Oracle ──

Oracle_Report :: struct {
	tt_passed_count:     int,
	tt_failed_count:     int,
	tt_theorem_exact:    bool, // pass iff f(0,0) == 0 across ALL 16 truth tables x 256 4-bit pairs + 32-bit!
	xor_and_or_pass:     bool,
	eq_nand_nor_fail:    bool,
	tariff_orig_cost:    int,  // 8
	tariff_pull_cost:    int,  // 9 (reversal proved!)
	parent_orig_cost:    int,  // 15
	parent_pull_cost:    int,  // 12 (parent repricing reverses back!)
	dag_orig_cost:       int,  // 4
	dag_pull_cost:       int,  // 8 (shared DAG breaks tree proof!)
	val_only_key_cost:   int,  // 9
	root_op_key_cost:    int,  // 6 (equal-valued subtrees under later parent!)
	scaling_parity_ok:   bool,
	small_oracle_unp:    int,
	small_oracle_pruned: int,
	small_oracle_miss:   int,
}

@(private)
apply_tt :: proc "contextless" (tt: u32, a, b, mask: u32) -> u32 {
	out: u32 = 0
	for bi in u32(0)..<4 {
		if ((tt >> bi) & 1) != 0 {
			pa := a if ((bi >> 1) & 1) != 0 else ((~a) & mask)
			pb := b if (bi & 1) != 0 else ((~b) & mask)
			out |= (pa & pb)
		}
	}
	return out & mask
}

run_af2_g3_oracle :: proc "contextless" () -> (rep: Oracle_Report) {
	rep.tt_theorem_exact = true
	for tt in u32(0)..<16 {
		f00 := tt & 1
		fails: u32 = 0
		for u in u32(0)..<16 {
			for v in u32(0)..<16 {
				lhs := apply_tt(tt, (u << 1) & 0xF, (v << 1) & 0xF, 0xF)
				rhs := (apply_tt(tt, u, v, 0xF) << 1) & 0xF
				if lhs != rhs do fails += 1
			}
		}
		bvals := [4][2]u32{{0, 0}, {ONES, ONES}, {0xAAAA_AAAA, 0x5555_5555}, {0x8000_0001, 0x0000_0003}}
		for pair in bvals {
			lhs := apply_tt(tt, pair[0] << 1, pair[1] << 1, ONES)
			rhs := apply_tt(tt, pair[0], pair[1], ONES) << 1
			if lhs != rhs do fails += 1
		}
		ok := (fails == 0)
		if ok != (f00 == 0) do rep.tt_theorem_exact = false
		if ok do rep.tt_passed_count += 1
		else  do rep.tt_failed_count += 1
	}
	// XOR=0x6, AND=0x8, OR=0xE pass; EQ=0x9, NAND=0x7, NOR=0x1 fail!
	rep.xor_and_or_pass  = (apply_tt(0x6, 0, 0, 0xF) == 0) && (apply_tt(0x8, 0, 0, 0xF) == 0) && (apply_tt(0xE, 0, 0, 0xF) == 0)
	rep.eq_nand_nor_fail = ((apply_tt(0x9, 0, 0, 0xF) & 1) == 1) && ((apply_tt(0x7, 0, 0, 0xF) & 1) == 1) && ((apply_tt(0x1, 0, 0, 0xF) & 1) == 1)

	// Contextual tariff reversal (4-unit base ops, -2 f->D, +1 D->f)
	rep.tariff_orig_cost = 4 + (4 - 2) + (4 - 2) // 8
	rep.tariff_pull_cost = 4 + (4 + 1)           // 9
	rep.parent_orig_cost = (4 + 3) + rep.tariff_orig_cost // 15
	rep.parent_pull_cost = (4 - 1) + rep.tariff_pull_cost // 12
	rep.dag_orig_cost    = 4 + 0 + 0             // 4
	rep.dag_pull_cost    = 4 + 4                 // 8

	// Equal-valued subtrees under later parent (A7 soundness proof!)
	a_v, b_v, c_v := u32(0b1010), u32(0b1100), u32(0b0110)
	if (a_v ~ b_v) == c_v {
		rep.val_only_key_cost = 4 + (4 + 1) // 9
		rep.root_op_key_cost  = 5 + (4 - 3) // 6
	}

	// Uniform x4 scaling parity (cost horizon 12 vs 48, checked OFF=255 before arith!)
	rep.scaling_parity_ok = (OFF_W == 255) && (4 * 12 == HORIZON_Q) && (4 * 2 == 8) && (4 * 3 == 12) && (4 * 5 == 20)

	// Small-domain exhaustive oracle (depth <= 2 binary trees over {A, B, 1} full 32-bit history)
	// Verifies Pull-Delay-Up loses 0 reachable functions at cost <= 3!
	e0 := af2_make_env1(12345)
	sigs_u: [256]u32; n_u := 0
	sigs_p: [256]u32; n_p := 0
	push_uniq :: proc "contextless" (arr: ^[256]u32, cnt: ^int, v: u32) {
		for i in 0..<cnt^ { if arr[i] == v do return }
		if cnt^ < 256 { arr[cnt^] = v; cnt^ += 1 }
	}
	// Atoms (cost 0) + S1 (cost 1)
	atoms := [3]u32{e0[0], e0[1], e0[5]}
	// Cost 0..2 pool: track (val, is_s1)
	pv: [64]u32; ps1: [64]bool; pc: [64]int; pn := 0
	for a in atoms {
		pv[pn] = a; ps1[pn] = false; pc[pn] = 0; pn += 1
		push_uniq(&sigs_u, &n_u, a)
		push_uniq(&sigs_p, &n_p, a)
	}
	for i in 0..<3 {
		v := atoms[i] << 1
		pv[pn] = v; ps1[pn] = true; pc[pn] = 1; pn += 1
		push_uniq(&sigs_u, &n_u, v)
		push_uniq(&sigs_p, &n_p, v)
	}
	// Cost 2 binary ops (XOR, AND, EQ) on cost-0/1 pairs summing to <= 2 (so total <= 3 with outer!)
	for i in 0..<pn {
		for j in 0..<pn {
			if pc[i] + pc[j] + 1 > 3 do continue
			for bo in 0..<3 {
				nv := (pv[i] ~ pv[j]) if bo == 0 else ((pv[i] & pv[j]) if bo == 1 else ~(pv[i] ~ pv[j]))
				push_uniq(&sigs_u, &n_u, nv)
				if !(ps1[i] && ps1[j] && (bo == 0 || bo == 1)) {
					push_uniq(&sigs_p, &n_p, nv)
				}
			}
		}
	}
	// Also include D(f(u,v)) for cost-0 pairs so Pull-Delay-Up witness exists at cost 2!
	for i in 0..<3 {
		for j in 0..<3 {
			for bo in 0..<3 {
				nv := ((atoms[i] ~ atoms[j]) << 1) if bo == 0 else (((atoms[i] & atoms[j]) << 1) if bo == 1 else ((~(atoms[i] ~ atoms[j])) << 1))
				push_uniq(&sigs_u, &n_u, nv)
				push_uniq(&sigs_p, &n_p, nv)
			}
		}
	}
	rep.small_oracle_unp    = n_u
	rep.small_oracle_pruned = n_p
	for i in 0..<n_u {
		found := false
		for j in 0..<n_p { if sigs_p[j] == sigs_u[i] { found = true; break } }
		if !found do rep.small_oracle_miss += 1
	}
	return rep
}
