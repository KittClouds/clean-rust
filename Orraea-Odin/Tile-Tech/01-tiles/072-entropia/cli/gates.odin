package main

// The gates that run inside the program, and the raw numbers behind them for the independent check.

import "core:fmt"
import "core:mem"
import "core:strings"
import en "../src"
import cold "../cold"

Gate :: struct {
	id:             string,
	checks, failed: int,
	first:          string,
}

check :: proc(g: ^Gate, ok: bool, what: string) {
	g.checks += 1
	if ok { return }
	if g.failed == 0 { g.first = what }
	g.failed += 1
}

Rng :: struct { s: u64 }

draw :: proc(r: ^Rng, below: int) -> int {
	r.s += 0x9e37_79b9_7f4a_7c15
	return int(u128(en.mix(r.s, 0)) * u128(below) >> 64)
}

put_oct :: proc(b: ^strings.Builder, x: en.Octava) {
	fmt.sbprintf(b, "[%d,%d,%d,%d]", x[0], x[1], x[2], x[3])
}

put_rho :: proc(b: ^strings.Builder, r: ^en.Rho) {
	fmt.sbprintf(b, "{{\"status\":\"%v\",\"sde\":%d,\"r00\":[%d,%d],\"r11\":[%d,%d],\"r01\":", r.status, r.sde, r.u00, r.v00, r.u11, r.v11)
	put_oct(b, r.r01)
	fmt.sbprintf(b, ",\"coherence\":[%d,%d],\"purity\":[%d,%d],\"leak\":[%d,%d]}}", r.coh_u, r.coh_v, r.pur_u, r.pur_v, r.leak_u, r.leak_v)
}

put_rhos :: proc(b: ^strings.Builder, rs: []en.Rho) {
	fmt.sbprint(b, "[")
	for &r, i in rs {
		if i > 0 { fmt.sbprint(b, ",\n  ") }
		put_rho(b, &r)
	}
	fmt.sbprint(b, "]")
}

gates_run :: proc(b: ^strings.Builder, receipts: ^[dynamic]en.Entropia_Receipt_64, track: ^mem.Tracking_Allocator, snapshot: string) -> int {
	g := [7]Gate{{id = "EN-G0"}, {id = "EN-G1"}, {id = "EN-G2"}, {id = "EN-G3"}, {id = "EN-G4"}, {id = "EN-G5"}, {id = "EN-G6"}}
	ch := en.chain_init()
	fmt.sbprintf(b, "{{\n\"package\":\"entropia-a001\",\"authority\":\"proposed\",\"decision\":\"HOLD\",\n\"scope\":\"exact classical integer computation; no quantum hardware and no speedup claim\",\n")
	g1_collision(b, &g[1], &ch, receipts)
	g2_darwin(b, &g[2], &ch, receipts)
	g3_dfs(b, &g[3], &ch, receipts)
	g4_kraus(b, &g[4], &ch, receipts)
	circuits(b, &g[1], &g[4])
	g5_guards(b, &g[5], &ch, receipts)
	arithmetic(b, &g[5])
	g6_snapshot(&g[6], receipts[:], snapshot)
	fmt.sbprint(b, "\"receipts\":[")
	for r, i in receipts {
		fmt.sbprintf(b, "%s\n  [%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d]", "," if i > 0 else "", r.result_u64, r.aux_u64, r.purity_u_i64, r.purity_v_i64,
			r.state_epoch, r.origin_root, r.sde_i32, r.ops_u32, u8(r.organ), u8(r.status), r.flags, r.magic)
	}
	fmt.sbprintf(b, "],\n\"seed\":%d,\n", en.SEED)
	g0_memory(b, &g[0], track)
	fmt.sbprint(b, "\"gates\":[")
	bad := 0
	for x, i in g {
		fmt.sbprintf(b, "%s\n  {{\"gate\":\"%s\",\"in_program\":\"%s\",\"checks\":%d,\"failed\":%d,\"first_failure\":\"%s\"}}", "," if i > 0 else "", x.id, "PASS" if x.failed == 0 else "FAIL", x.checks, x.failed, x.first)
		fmt.printfln("%s %s %d checks, %d failed %s", x.id, "PASS" if x.failed == 0 else "FAIL", x.checks, x.failed, x.first)
		bad += x.failed
	}
	fmt.sbprint(b, "]\n}\n")
	return bad
}

g1_collision :: proc(b: ^strings.Builder, g: ^Gate, ch: ^en.Chain, out: ^[dynamic]en.Entropia_Receipt_64) {
	rep := en.collision_run()
	check(g, rep.status == .OK_EXACT, "collision run refused")
	for &r, k in rep.curve {
		check(g, rep.law_holds[k], "purity or coherence off the 2^-k law")
		check(g, en.rho_is_pure(&r) == (k == 0), "only the start may be pure")
		append(out, en.op_collision(ch, k, false))
		append(out, en.op_collision(ch, k, true))
		f, u := out[len(out) - 2], out[len(out) - 1]
		check(g, f.status == (.OK_EXACT if k == 0 else .OK_DECOHERED) && i128(f.purity_u_i64) == r.pur_u, "forward receipt")
		check(g, u.status == (.OK_EXACT if k == 0 else .OK_RECOHERED), "reversal receipt")
	}
	check(g, rep.reversed_ok, "reversal did not restore all amplitudes and the exponent")
	fmt.sbprint(b, "\"collision\":{\"curve\":")
	put_rhos(b, rep.curve[:])
	fmt.sbprintf(b, ",\n \"reversed_exactly\":%v}},\n", rep.reversed_ok)
}

g2_darwin :: proc(b: ^strings.Builder, g: ^Gate, ch: ^en.Chain, out: ^[dynamic]en.Entropia_Receipt_64) {
	fmt.sbprint(b, "\"darwinism\":{")
	for mode in en.Darwin_Mode {
		rep := en.darwin_run(mode)
		check(g, rep.status == .OK_EXACT, "darwinism run refused")
		half := en.rho_purity_is(&rep.rho, 1, 1)
		full, none := 0, 0
		for k in rep.knowledge {
			full += int(k == .FULL)
			none += int(k == .NONE)
		}
		switch mode {
		case .BRANCHED:   check(g, rep.certain == 6 && half && full == 6, "branched: six certain copies, purity one half")
		case .LOST_ONE:   check(g, half && rep.certain == 1 && rep.knowledge[5] == .FULL && none == 5, "one copy left must keep purity at one half")
		case .UNCOMPUTED: check(g, en.rho_is_pure(&rep.rho) && none == 6, "all copies undone must restore purity one")
		case .SCRAMBLED:
			check(g, rep.coin_flip == 6 && half, "scrambled: every fragment at one half")
			check(g, full == 6, "local H only moves the record: another basis still reads S")
		case .PARITY:     check(g, rep.coin_flip == 6 && half && none == 6, "parity: no fragment knows S in any basis")
		}
		append(out, en.op_darwinism(ch, mode))
		check(g, out[len(out) - 1].status == (.OK_RECOHERED if mode == .UNCOMPUTED else .OK_DECOHERED), "darwinism receipt")
		fmt.sbprintf(b, "%s\n \"%v\":{{\"rho\":", "," if mode != .BRANCHED else "", mode)
		put_rho(b, &rep.rho)
		fmt.sbprint(b, ",\"agreement\":[")
		for i in 0..<en.FRAGMENTS {
			fmt.sbprintf(b, "%s[%d,%d]", "," if i > 0 else "", rep.agree_u[i], rep.agree_v[i])
		}
		fmt.sbprint(b, "],\"any_basis\":[")
		for k, i in rep.knowledge {
			fmt.sbprintf(b, "%s\"%v\"", "," if i > 0 else "", k)
		}
		fmt.sbprint(b, "]}")
	}
	fmt.sbprint(b, "},\n")
}

g3_dfs :: proc(b: ^strings.Builder, g: ^Gate, ch: ^en.Chain, out: ^[dynamic]en.Entropia_Receipt_64) {
	want := [en.Dfs_Mode]en.Status{.COLLECTIVE = .OK_DFS_PROTECTED, .UNENCODED = .OK_DECOHERED, .INDEPENDENT = .OK_DFS_BROKEN}
	fmt.sbprint(b, "\"dfs\":{")
	for mode in en.Dfs_Mode {
		rhos: [8]en.Rho
		for &r, k in rhos {
			r = en.dfs_run(mode, k)
			if mode == .COLLECTIVE {
				check(g, en.rho_is_pure(&r), "encoded qubit under collective noise must stay pure")
			} else {
				check(g, en.rho_purity_is(&r, 1, 1), "unencoded, or independent noise: purity must drop to one half")
			}
			check(g, r.leak_u == 0 && r.leak_v == 0, "weight left the encoded pair")
			append(out, en.op_dfs(ch, mode, k))
			check(g, out[len(out) - 1].status == want[mode], "dfs receipt")
		}
		fmt.sbprintf(b, "%s\n \"%v\":", "," if mode != .COLLECTIVE else "", mode)
		put_rhos(b, rhos[:])
	}
	fmt.sbprint(b, "},\n")
}

g4_kraus :: proc(b: ^strings.Builder, g: ^Gate, ch: ^en.Chain, out: ^[dynamic]en.Entropia_Receipt_64) {
	k, s: [8]en.Rho
	wrong := 0
	for r in 0..<8 {
		same: bool
		same, k[r], s[r] = en.kraus_compare_octant(r)
		wrong += int(!same)
		check(g, same, "Kraus and Stinespring forms differ")
		check(g, en.rho_purity_is(&k[r], 3, 2), "one channel step on an equal superposition has purity three quarters")
		st: en.State
		_, _, _ = en.state_init(&st, 1), en.apply_H(&st, 0), en.apply_phase(&st, 0, r)
		rho := en.reduced_rho_qubit0(&st)
		append(out, en.op_kraus(ch, &rho))
		check(g, out[len(out) - 1].status == .OK_DECOHERED, "kraus receipt")
	}
	p := [2]en.Rho{en.kraus_pointer_state(0), en.kraus_pointer_state(1)}
	for &r, bit in p {
		check(g, en.rho_is_pure(&r) && (r.u11 if bit == 1 else r.u00) == 1 << uint(r.sde), "a pointer state changed")
	}
	fmt.sbprintf(b, "\"kraus\":{{\"octant_mismatches\":%d,\"kraus\":", wrong)
	put_rhos(b, k[:])
	fmt.sbprint(b, ",\n \"stinespring\":")
	put_rhos(b, s[:])
	fmt.sbprint(b, ",\n \"pointer\":")
	put_rhos(b, p[:])
	fmt.sbprint(b, "},\n")
}

// Random circuits for the Python replay, and the channel comparison on their reduced states.
circuits :: proc(b: ^strings.Builder, g1, g4: ^Gate) {
	r := Rng{0xE47_0001}
	fmt.sbprint(b, "\"circuits\":[")
	for c in 0..<160 {
		n := 1 + c & 7 if c & 7 < 7 else 7
		st: en.State
		first := draw(&r, 1 << uint(n))
		_ = en.state_init(&st, n, first)
		fmt.sbprintf(b, "%s\n {{\"n\":%d,\"start\":%d,\"gates\":[", "," if c > 0 else "", n, first)
		count := 4 + draw(&r, 24)
		for i in 0..<count {
			kind := draw(&r, 5 if n > 1 else 3)
			q := draw(&r, n)
			t := (q + 1 + draw(&r, n - 1)) if n > 1 else 0
			if t >= n { t -= n }
			e: en.Status
			switch kind {
			case 0: e = en.apply_H(&st, q)
			case 1: t = 1 + draw(&r, 7); e = en.apply_phase(&st, q, t)
			case 2: e = en.apply_X(&st, q)
			case 3: e = en.apply_CNOT(&st, q, t)
			case 4: e = en.apply_CH(&st, q, t)
			}
			check(g1, e == .OK_EXACT, "a gate refused a good state")
			fmt.sbprintf(b, "%s[%d,%d,%d]", "," if i > 0 else "", kind, q, t)
		}
		check(g1, en.check_state_admissible(&st) == .OK_EXACT, "a circuit lost its norm")
		fmt.sbprintf(b, "],\"sde\":%d,\"amps\":[", st.sde)
		for i in 0..<1 << uint(n) {
			if i > 0 { fmt.sbprint(b, ",") }
			put_oct(b, st.amp[i])
		}
		fmt.sbprint(b, "],\n  \"rho\":")
		rho := en.reduced_rho_qubit0(&st)
		put_rho(b, &rho)
		low, _ := en.cmp_zsqrt2(i64(rho.pur_u) << 1, i64(rho.pur_v) << 1, 1 << uint(rho.sde << 1), 0)
		high, _ := en.cmp_zsqrt2(i64(rho.pur_u), i64(rho.pur_v), 1 << uint(rho.sde << 1), 0)
		check(g1, low >= 0 && high <= 0, "purity outside one half to one")
		if n > 1 {
			fmt.sbprint(b, ",\"dfs\":")
			d := en.reduced_rho_dfs_logical(&st)
			put_rho(b, &d)
			fmt.sbprint(b, ",\"fragments\":[")
			for m in 1..<n {
				u, v, _ := en.fragment_agreement_prob(&st, m)
				k, _ := en.fragment_knowledge(&st, m)
				fmt.sbprintf(b, "%s[%d,%d,\"%v\"]", "," if m > 1 else "", u, v, k)
			}
			fmt.sbprint(b, "]")
		}
		if n < 7 {
			wide := st
			wide.n += 1
			kr := en.kraus_ch_dephase_rho(&rho)
			ss := en.stinespring_ch_dephase(&wide, n)
			check(g4, en.rho_equal(&kr, &ss), "Kraus and Stinespring forms differ on a random mixed state")
		}
		fmt.sbprint(b, "}")
	}
	fmt.sbprint(b, "],\n")
}

g5_guards :: proc(b: ^strings.Builder, g: ^Gate, ch: ^en.Chain, out: ^[dynamic]en.Entropia_Receipt_64) {
	st, copy_: en.State
	_, _ = en.collision_start(&st), en.collision_forward(&st, 6)
	for sde in ([4]i32{62, 63, -1, max(i32)}) {
		x := st
		x.sde = sde
		append(out, en.op_reduced_rho(ch, &x))
		check(g, out[len(out) - 1].status == .REFUSED_OVERFLOW, "exponent out of range accepted")
	}
	// Largest exponent: 2 * (2^30)^2 = 2^61. The engine is exact; the receipt has no room for 2^122 and says so.
	top := en.State{n = 1, sde = 61}
	top.amp[0], top.amp[1] = {1 << 30, 0, 0, 0}, {1 << 30, 0, 0, 0}
	rho := en.reduced_rho_qubit0(&top)
	check(g, en.rho_is_pure(&rho) && rho.pur_u == 1 << 122, "exponent 61 must still be exact")
	append(out, en.op_reduced_rho(ch, &top))
	check(g, out[len(out) - 1].status == .REFUSED_OVERFLOW && out[len(out) - 1].purity_u_i64 == 0, "a purity of 2^122 cannot be in a receipt")
	// One more CH would need exponent 62: refused, and the state is untouched.
	top.n = 2
	top.amp[0], top.amp[1] = {(1 << 30) + 1, 0, 0, 0}, {(1 << 30) - 1, 0, 0, 0}
	copy_ = top
	check(g, en.apply_CH(&top, 0, 1) == .REFUSED_OVERFLOW && top == copy_, "a refused CH changed the state")
	top.amp[0], top.amp[1] = {(1 << 30) + 1, 0, 0, 0}, {1 << 30, 0, 0, 0}
	copy_ = top
	check(g, en.apply_H(&top, 0) == .REFUSED_OVERFLOW && top == copy_, "a refused H changed the state")
	// Coefficients one past the limit, and the smallest i64, whose absolute value does not exist.
	for big in ([3]i64{en.SAFE_M_I128 + 1, -en.SAFE_M_I128 - 1, min(i64)}) {
		x := st
		x.amp[77][2] = big
		append(out, en.op_reduced_rho(ch, &x))
		check(g, out[len(out) - 1].status == .REFUSED_OVERFLOW, "coefficient out of range accepted")
		copy_ = x
		check(g, en.apply_H(&x, 0) == .REFUSED_OVERFLOW && x == copy_, "a gate took a coefficient out of range")
	}
	// Every coefficient of every amplitude, changed by one either way.
	caught := 0
	for i in 0..<128 {
		for k in 0..<4 {
			for d in ([2]i64{1, -1}) {
				x := st
				x.amp[i][k] += d
				r := en.reduced_rho_qubit0(&x)
				caught += int(r.status == .REFUSED_NON_UNITARY && r.pur_u == 0)
			}
		}
	}
	check(g, caught == 1024, "a changed coefficient was accepted")
	x := st
	x.sde -= 1
	append(out, en.op_reduced_rho(ch, &x))
	check(g, out[len(out) - 1].status == .REFUSED_NON_UNITARY, "wrong exponent accepted")
	// |1 + zeta|^2 = 2 + sqrt(2): the whole-number part alone looks like a good state of exponent 1.
	odd := en.State{n = 1, sde = 1}
	odd.amp[0] = {1, 1, 0, 0}
	append(out, en.op_reduced_rho(ch, &odd))
	check(g, out[len(out) - 1].status == .REFUSED_NON_UNITARY, "a norm of 2 + sqrt(2) over 2 accepted")
	_, _, direct := en.fragment_agreement_prob(&{n = 2, sde = 1, amp = odd.amp}, 1) // here only the norm check stands guard
	check(g, en.check_state_admissible(&odd) == .REFUSED_NON_UNITARY && direct == .REFUSED_NON_UNITARY, "the norm check overlooks the sqrt(2) part")
	// Known blind spot: the norm cannot see a sign.
	x = st
	x.amp[1] = -x.amp[1]
	blind := en.check_state_admissible(&x) == .OK_EXACT
	check(g, blind, "a sign error was expected to pass the norm check")
	// Arguments
	y := st
	check(g, en.apply_CNOT(&y, 2, 2) == .REFUSED_NON_UNITARY && en.apply_CH(&y, 0, 0) == .REFUSED_NON_UNITARY, "control equal to target accepted")
	check(g, en.apply_H(&y, 7) == .REFUSED_OVERFLOW && en.apply_X(&y, -1) == .REFUSED_OVERFLOW && en.apply_CNOT(&y, 7, 0) == .REFUSED_OVERFLOW && en.apply_CNOT(&y, 0, 7) == .REFUSED_OVERFLOW && en.apply_phase(&y, 9, 1) == .REFUSED_OVERFLOW, "qubit out of range accepted")
	check(g, y == st, "a refused gate changed the state")
	check(g, en.state_init(&y, 8) == .REFUSED_OVERFLOW && en.state_init(&y, 2, 4) == .REFUSED_OVERFLOW, "bad size accepted")
	append(out, en.op_collision(ch, 7, false))
	check(g, out[len(out) - 1].status == .REFUSED_OVERFLOW, "seven collisions accepted")
	// A matrix that is no density matrix
	fake := en.Rho{u00 = 1, u11 = 1, r01 = {2, 0, 0, 0}, sde = 1}
	append(out, en.op_kraus(ch, &fake))
	check(g, out[len(out) - 1].status == .REFUSED_NON_UNITARY, "impossible coherence accepted")
	fake = {u00 = 3, u11 = -1, sde = 1}
	append(out, en.op_kraus(ch, &fake))
	check(g, out[len(out) - 1].status == .REFUSED_NON_UNITARY, "negative probability accepted")
	busy := st
	ss := en.stinespring_ch_dephase(&busy, 1)
	check(g, ss.status == .REFUSED_NON_UNITARY, "a partner that is not in |0> accepted")
	fmt.sbprintf(b, "\"guards\":{{\"single_changes_tried\":1024,\"caught\":%d,\"sign_error_passes_norm_check\":%v}},\n", caught, blind)
}

// Comparator and ring products on values up to the stated limits, for the Python check.
arithmetic :: proc(b: ^strings.Builder, g: ^Gate) {
	r := Rng{0xE47_0002}
	fmt.sbprint(b, "\"comparisons\":[")
	pu, pv := i64(1), i64(1) // best approximations of sqrt(2): pu over pv, the hardest cases
	for i in 0..<400 {
		c: [4]i64
		if i < 80 {
			if i & 1 == 0 && i > 0 && pu < 1 << 61 { pu, pv = pu + pv << 1, pu + pv }
			c = {pu, 0, 0, pv} if i & 1 == 0 else {0, pv, pu, 0}
		} else {
			lim := uint(4 + draw(&r, 60))
			for &x in c { x = i64(en.mix(r.s, u64(draw(&r, 1 << 30)))) >> (64 - lim) }
			if i & 7 == 0 { c[2], c[3] = c[0], c[1] }
		}
		s, ok := en.cmp_zsqrt2(c[0], c[1], c[2], c[3])
		back, ok2 := en.cmp_zsqrt2(c[2], c[3], c[0], c[1])
		check(g, ok == ok2 && s == -back, "comparison is not antisymmetric")
		fmt.sbprintf(b, "%s\n  [%d,%d,%d,%d,%d,%v]", "," if i > 0 else "", c[0], c[1], c[2], c[3], s, ok)
	}
	fmt.sbprint(b, "],\n\"wide_signs\":[")
	hu, hv := i128(1), i128(1)
	for i in 0..<240 {
		u, v: i128
		if i < 160 {
			if i & 1 == 0 && i > 0 && hu < 1 << 124 { hu, hv = hu + hv << 1, hu + hv }
			u, v = hu, -hv
			if i & 1 != 0 { u, v = -hu, hv }
		} else {
			lim := uint(2 + draw(&r, 124))
			u = i128(u128(en.mix(r.s, 1)) << 64 | u128(en.mix(r.s, 2))) >> (128 - lim)
			v = i128(u128(en.mix(r.s, 3)) << 64 | u128(en.mix(r.s, 4))) >> (128 - lim)
		}
		neg := en.negative_wide(u, v)
		check(g, u == 0 && v == 0 || neg != en.negative_wide(-u, -v), "wide sign is not odd")
		fmt.sbprintf(b, "%s\n  [%d,%d,%v]", "," if i > 0 else "", u, v, neg)
	}
	fmt.sbprint(b, "],\n\"products\":[")
	for i in 0..<200 {
		x, y: en.Octava
		for k in 0..<4 {
			lim := en.SAFE_M_I128 if i < 100 else 9
			x[k] = i64(draw(&r, int(lim) * 2 + 1)) - lim
			y[k] = i64(draw(&r, int(lim) * 2 + 1)) - lim
			if i < 16 { x[k], y[k] = lim if i >> uint(k) & 1 == 0 else -lim, lim }
		}
		p, s := en.oct_mul(x, y), en.oct_mul_sqrt2(x)
		u, v := en.oct_norm_sq(x)
		check(g, en.oct_is_div_sqrt2(s) && en.oct_div_sqrt2(s) == x, "division does not undo the product with sqrt(2)")
		check(g, en.oct_mul_z(en.oct_mul_z(en.oct_mul_z(en.oct_mul_z(x)))) == -x, "zeta^4 is not -1")
		fmt.sbprintf(b, "%s\n  [", "," if i > 0 else "")
		for o, k in ([5]en.Octava{x, y, p, s, en.oct_conj(x)}) {
			if k > 0 { fmt.sbprint(b, ",") }
			put_oct(b, o)
		}
		fmt.sbprintf(b, ",[%d,%d],%v]", u, v, en.oct_is_div_sqrt2(x))
	}
	fmt.sbprint(b, "],\n")
}

g6_snapshot :: proc(g: ^Gate, receipts: []en.Entropia_Receipt_64, path: string) {
	check(g, cold.save(path, en.SEED, receipts), "cannot save the snapshot")
	back := make([]en.Entropia_Receipt_64, len(receipts))
	defer delete(back)
	n, v := cold.load(path, en.SEED, back)
	check(g, v == .OK && n == len(receipts), "the snapshot does not load")
	same := true
	for r, i in receipts { same &= r == back[i] }
	check(g, same, "a reloaded receipt differs")
	_, other := cold.load(path, en.SEED + 1)
	check(g, other == .HEADER, "a foreign seed was accepted")
}

g0_memory :: proc(b: ^strings.Builder, g: ^Gate, track: ^mem.Tracking_Allocator) {
	check(g, size_of(en.Entropia_Receipt_64) == 64 && align_of(en.Entropia_Receipt_64) == 64, "receipt layout")
	st: en.State
	_, _ = en.collision_start(&st), en.collision_forward(&st, 6)
	rho := en.reduced_rho_qubit0(&st)
	ch := en.chain_init()
	x: u64
	context.temp_allocator = context.allocator // a hidden temporary would count too
	before := track.total_allocation_count
	for i in 0..<10_000 {
		r: en.Entropia_Receipt_64
		switch i & 7 {
		case 0, 5: r = en.op_reduced_rho(&ch, &st)
		case 1: r = en.op_collision(&ch, 6, true)
		case 2: r = en.op_darwinism(&ch, .BRANCHED)
		case 3: r = en.op_dfs(&ch, .COLLECTIVE, i >> 3)
		case 4, 6: r = en.op_kraus(&ch, &rho)
		case 7: r = en.op_darwinism(&ch, .PARITY)
		}
		check(g, !en.refused(r.status), "a hot call was refused")
		x ~= r.origin_root
	}
	allocs := track.total_allocation_count - before
	check(g, allocs == 0, "a hot call allocated")
	check(g, len(track.allocation_map) == 0, "memory leaked")
	check(g, len(track.bad_free_array) == 0, "bad free")
	check(g, track.total_allocation_count > 0, "the tracking allocator saw nothing at all")
	fmt.sbprintf(b, "\"memory\":{{\"receipt_bytes\":%d,\"hot_calls\":10000,\"hot_allocations\":%d,\"leaks\":%d,\"bad_frees\":%d,\"hot_chain\":%d}},\n",
		size_of(en.Entropia_Receipt_64), allocs, len(track.allocation_map), len(track.bad_free_array), x)
}
