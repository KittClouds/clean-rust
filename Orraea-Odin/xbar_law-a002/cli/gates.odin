// Gates XB-G1 to XB-G6 and the memory part of XB-G0. Everything measured goes into the result file under a name, so that
// the checker can work out every number again from the observations alone.
package main

import xl "../src"
import "../cold"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"

Report :: struct {
	b:       strings.Builder,
	failed:  int,
	checks:  int,
	records: [cold.MAX_RECORDS]xl.Xbar_Law_Receipt_64,
	n:       int,
	ledger:  xl.Ledger,
}

put :: proc(r: ^Report, name: string, v: i64) {fmt.sbprintf(&r.b, ",\n  \"%s\": %d", name, v)}
check :: proc(r: ^Report, ok: bool, what: string) {
	r.checks += 1
	if !ok {
		r.failed += 1
		fmt.printfln("  FAILED %s", what)
	}
}
keep :: proc(r: ^Report, receipt: xl.Xbar_Law_Receipt_64) {
	r.records[r.n] = receipt
	r.n += 1
}
gate :: proc(r: ^Report, name: string, was: int, text: string) {
	fmt.printfln("%s %s  %s", name, "PASS" if r.failed == was else "FAIL", text)
}

put_composition :: proc(r: ^Report, name: string, c: xl.Composition) {
	put(r, fmt.tprintf("%s.kind", name), i64(c.kind))
	put(r, fmt.tprintf("%s.f", name), i64(c.f))
	put(r, fmt.tprintf("%s.g", name), i64(c.g))
	put(r, fmt.tprintf("%s.h", name), i64(c.h))
	put(r, fmt.tprintf("%s.cost", name), i64(c.cost))
	put(r, fmt.tprintf("%s.resid_l1", name), c.resid_l1)
	put(r, fmt.tprintf("%s.drift", name), i64(c.drift))
	put(r, fmt.tprintf("%s.shape", name), i64(c.has_shape))
}
put_sub :: proc(r: ^Report, name: string, s: xl.Local_Sub, silent, off_sample: int) {
	put(r, fmt.tprintf("%s.grammar", name), i64(s.bnd.grammar))
	put(r, fmt.tprintf("%s.p0", name), i64(s.bnd.p0))
	put(r, fmt.tprintf("%s.p1", name), i64(s.bnd.p1))
	put(r, fmt.tprintf("%s.theta", name), i64(s.bnd.theta))
	put(r, fmt.tprintf("%s.covered", name), i64(s.covered))
	put(r, fmt.tprintf("%s.silent_errors", name), i64(silent))
	put(r, fmt.tprintf("%s.off_sample_errors", name), i64(off_sample))
}

// Compiles y, counts the observations where the description and the residual do not give y back, and keeps a receipt.
compile_checked :: proc(r: ^Report, p: ^xl.Shared_Pool, y: [N]i32, budget: u8, drift: ^int) -> xl.Composition {
	ys := y
	h := halves()
	resid: [N]i32
	c := xl.compile_from_pool(p, ys[:], h.a[:], h.b[:], budget, 0, resid[:])
	for i in 0 ..< N {
		g := xl.eval_wiring(c.wiring, p.laws[:p.n_laws], p.bnds[:p.n_bnds], i64(XS0[i]), i64(XS1[i]), CTXS[i])
		drift^ += int(g + i64(resid[i]) != i64(y[i]))
	}
	keep(r, xl.composition_receipt(&r.ledger, p, c))
	return c
}

run_g1 :: proc(r: ^Report) {
	was := r.failed
	small, wide := DOM, xl.Interval_16{0, 100}
	laws := [?]xl.Law_Atom{
		0 = BANK[F3], // [0, 20]
		1 = BANK[G3], // [0, 32] behind 0
		2 = BANK[H3], // [0, 17] behind 1
		3 = c1(4, 21, 14), // [0, 14] behind 0
		4 = c0(0, 2, 0), // [0, 16]
		5 = c0(20, 1, 0), // needs 20 or more
		6 = c0(40, 1, 0), // needs 40 or more
		7 = c0(-128, 127, 127), // large
	}
	Case :: struct {
		name: string,
		path: [3]int,
		n:    int,
		dom:  xl.Interval_16,
		want: xl.Drc_Status,
		last: xl.Interval_16,
	}
	cases := [?]Case{
		{"live2", {0, 3, 0}, 2, small, .DRC_OK, {0, 14}},
		{"live3", {0, 1, 2}, 3, small, .DRC_OK, {0, 17}},
		{"cycle2", {0, 0, 0}, 2, small, .DRC_REFUSED_CYCLE, {}},
		{"cycle3", {0, 1, 0}, 3, small, .DRC_REFUSED_CYCLE, {}},
		{"live_wide", {7, 0, 0}, 2, wide, .DRC_OK, {258, 25658}},
		{"overflow2", {0, 7, 0}, 2, {0, 8192}, .DRC_REFUSED_OVERFLOW, {}},
		{"overflow3_middle", {4, 7, 2}, 3, {0, 8192}, .DRC_REFUSED_OVERFLOW, {}},
		{"overflow3_end", {4, 0, 7}, 3, {0, 8192}, .DRC_REFUSED_OVERFLOW, {}},
		{"dead_early", {4, 5, 0}, 2, small, .DRC_REFUSED_DEAD_WIRE, {}},
		{"dead_early3", {4, 5, 2}, 3, small, .DRC_REFUSED_DEAD_WIRE, {}},
		{"dead_late", {0, 1, 6}, 3, small, .DRC_REFUSED_DEAD_WIRE, {}},
	}
	for c in cases {
		path := c.path
		got := xl.drc_check(laws[:], path[:c.n], c.dom, c.dom)
		put(r, fmt.tprintf("g1.%s.status", c.name), i64(got.status))
		put(r, fmt.tprintf("g1.%s.stages", c.name), i64(got.stages))
		for s in 0 ..< got.stages {
			put(r, fmt.tprintf("g1.%s.lo%d", c.name, s), got.range[s].lo)
			put(r, fmt.tprintf("g1.%s.hi%d", c.name, s), got.range[s].hi)
		}
		check(r, got.status == c.want, c.name)
		if c.want == .DRC_OK {check(r, got.range[c.n - 1] == c.last, c.name)}
		keep(r, xl.drc_receipt(&r.ledger, got, .COMP_CHAIN2 if c.n == 2 else .COMP_CHAIN3))
	}
	live2 := xl.drc_check_chain2(laws[:], 0, 3, small, small)
	live3 := xl.drc_check_chain3(laws[:], 0, 1, 2, small, small)
	early := xl.drc_check_chain2(laws[:], 4, 5, small, small)
	late := xl.drc_check_chain3(laws[:], 0, 1, 6, small, small)
	check(r, live2.range[0] == {0, 20} && live3.range == {{0, 20}, {0, 32}, {0, 17}}, "live ranges")
	check(r, early.range[0] == {0, 16} && late.range[1] == {0, 32}, "ranges before a dead wire")
	gate(r, "XB-G1", was, fmt.tprintf("%d static checks", len(cases)))
}

run_g2 :: proc(r: ^Report, p: ^xl.Shared_Pool) {
	was, drift := r.failed, 0
	shift3, shift5, shift7 := c0(-128, 1, 3), c0(-128, 1, 5), c0(-128, 1, -7)
	same2, ok2 := xl.commutator_defect(shift3, shift5, XS0[:], XS1[:], CTXS[:])
	same3 := xl.perm3_commutator_audit(shift3, shift5, shift7, XS0[:], XS1[:], CTXS[:])
	far2, far_ok := xl.commutator_defect(BANK[F3], BANK[G3], XS0[:], XS1[:], CTXS[:])
	far3 := xl.perm3_commutator_audit(BANK[F3], BANK[G3], BANK[H3], XS0[:], XS1[:], CTXS[:])
	put(r, "g2.commuting2", same2)
	put(r, "g2.commuting3", same3.max_defect)
	put(r, "g2.directed2", far2)
	put(r, "g2.directed3", far3.max_defect)
	least, false_tags := max(i64), 0
	for d, k in far3.defect {
		put(r, fmt.tprintf("g2.order%d.defect", k), d)
		put(r, fmt.tprintf("g2.order%d.tag", k), i64(far3.tag[k]))
		if k > 0 {least = min(least, d)}
		false_tags += int(far3.tag[k] == xl.BELNAP_FALSE)
	}
	check(r, ok2 && same2 == 0 && same3.ok && same3.max_defect == 0, "commuting laws")
	check(r, far_ok && far2 > 200 && far3.ok && far3.max_defect > 300, "directed laws")
	check(r, false_tags == 5 && far3.tag[0] == xl.BELNAP_TRUE && least > 0, "every other order fails")
	keep(r, xl.commutator_receipt(&r.ledger, same2, ok2, 2, N))
	keep(r, xl.commutator_receipt(&r.ledger, same3.max_defect, same3.ok, 6, N))
	keep(r, xl.commutator_receipt(&r.ledger, far2, far_ok, 2, N))
	keep(r, xl.commutator_receipt(&r.ledger, far3.max_defect, far3.ok, 6, N))
	two := compile_checked(r, p, values({.COMP_CHAIN2, F3, G3, -1}), 6, &drift)
	three := compile_checked(r, p, values({.COMP_CHAIN3, F3, G3, H3}), 6, &drift)
	put_composition(r, "g2.chain2", two)
	put_composition(r, "g2.chain3", three)
	check(r, two.wiring == {.COMP_CHAIN2, F3, G3, -1} && two.resid_l1 == 0, "chain of two")
	check(r, three.wiring == {.COMP_CHAIN3, F3, G3, H3} && three.resid_l1 == 0, "chain of three")
	check(r, drift == 0, "conservation")
	gate(r, "XB-G2", was, fmt.tprintf("defects %d %d | %d %d, nearest other order %d", same2, same3.max_defect, far2, far3.max_defect, least))
}

run_g3 :: proc(r: ^Report, p: ^xl.Shared_Pool) {
	was, drift := r.failed, 0
	sum := compile_checked(r, p, values({.COMP_ADD, F3, PAR, -1}), 6, &drift)
	gated := compile_checked(r, p, values({.COMP_MODULATE, PAR, BIL, -1}), 6, &drift)
	tug_bank := [6]xl.Law_Atom{BANK[F3], BANK[G3], BANK[H3], BANK[PAR], BANK[POS], BANK[NEG]}
	tug := new(xl.Shared_Pool)
	defer free(tug)
	check(r, world_pool(tug, tug_bank[:]), "tug-of-war pool")
	pull := xl.additive_interference_audit(tug.base[4][:N], tug.base[5][:N])
	split := compile_checked(r, tug, values({.COMP_SWITCH, NEG, POS, 0}), 6, &drift)
	// The price of the rule: a true sum of two laws that nearly cancel is not offered as a sum.
	near := tug_bank
	near[5].b = -1
	check(r, world_pool(tug, near[:]), "near-cancelling pool")
	lost_y: [N]i32
	for i in 0 ..< N {lost_y[i] = tug.base[4][i] + tug.base[5][i]}
	lost := compile_checked(r, tug, lost_y, 6, &drift)
	put_composition(r, "g3.add", sum)
	put_composition(r, "g3.modulate", gated)
	put_composition(r, "g3.switch", split)
	put_composition(r, "g3.true_cancelling_sum", lost)
	put(r, "g3.tug.abs", pull.abs_sum)
	put(r, "g3.tug.net", pull.net_sum)
	put(r, "g3.tug.overlap", i64(pull.overlap))
	put(r, "g3.tug.downgrade", i64(pull.downgrade_to_switch))
	keep(r, xl.interference_receipt(&r.ledger, pull, N))
	check(r, sum.wiring == {.COMP_ADD, F3, PAR, -1} && sum.resid_l1 == 0, "cooperative sum")
	check(r, gated.wiring == {.COMP_MODULATE, PAR, BIL, -1} && gated.resid_l1 == 0, "modulation")
	check(r, pull.downgrade_to_switch && pull.abs_sum > 2 * pull.net_sum, "tug of war seen")
	check(r, split.kind == .COMP_SWITCH && split.resid_l1 == 0 && split.status == .OK_DOWNGRADED && split.drc == .DRC_DOWNGRADE_SWITCH, "tug of war switched")
	check(r, drift == 0, "conservation")
	gate(r, "XB-G3", was, fmt.tprintf("tug %d against %d", pull.abs_sum, pull.net_sum))
}

// The dear and the cheap law of each case, as rules over the whole plane, so that inputs nobody observed can be tried too.
Sub_Case :: enum {HALF, BAND, POCKET, DENTED}
SUB_NAMES := [Sub_Case]string{.HALF = "half", .BAND = "band", .POCKET = "pocket", .DENTED = "dented"}
dear_and_cheap :: proc "contextless" (k: Sub_Case, x0, x1: i64) -> (dear, cheap: i32) {
	d := (x0 - 1) * (x0 - 1) + (x1 + 1) * (x1 + 1)
	base := xl.eval_law(BANK[F3] if k <= .BAND else BANK[BIL], x0, x1, 0)
	extra := i64(0)
	switch k {
	case .HALF: extra = xl.eval_law(BANK[H3], x0, x1, 0) // from x0 = 4
	case .BAND: extra = xl.eval_law(BANK[H3], x0, x1, 0) + (9 if x0 == -5 else 0)
	case .POCKET: extra = 9 if d > 20 else 0
	case .DENTED: extra = 9 if d > 20 || (d >= 9 && d <= 13) else 0
	}
	return i32(base + extra), i32(base)
}

run_g4 :: proc(r: ^Report) {
	was := r.failed
	subs: [Sub_Case]xl.Local_Sub
	for k in Sub_Case {
		dear, cheap: [N]i32
		for i in 0 ..< N {dear[i], cheap[i] = dear_and_cheap(k, i64(XS0[i]), i64(XS1[i]))}
		s: xl.Local_Sub
		if k <= .BAND {s = xl.certify_localized_substitution(dear[:], cheap[:], XS0[:], XS1[:], 0, 0)} else {s = xl.certify_localized_sub_2d(dear[:], cheap[:], XS0[:], XS1[:], 0)}
		subs[k] = s
		silent, off_sample := 0, 0
		for i in 0 ..< N {silent += int(xl.eval_bnd(s.bnd, i64(XS0[i]), i64(XS1[i])) && dear[i] != cheap[i])}
		for x0 in DOM.lo ..= DOM.hi {
			for x1 in DOM.lo ..= DOM.hi {
				d, c := dear_and_cheap(k, x0, x1)
				off_sample += int(xl.eval_bnd(s.bnd, x0, x1) && d != c)
			}
		}
		put_sub(r, fmt.tprintf("g4.%s", SUB_NAMES[k]), s, silent, off_sample)
		check(r, s.ok && silent == 0, SUB_NAMES[k])
		keep(r, xl.local_sub_receipt(&r.ledger, s, N))
	}
	check(r, subs[.HALF].covered >= 80 && subs[.HALF].bnd == {xl.BND_B2_OUT_BAND, 0, 12, -8}, "x0 < 4")
	check(r, subs[.BAND].bnd == {xl.BND_B2_OUT_BAND, 0, 8, -4}, "band [-4, 4)")
	check(r, subs[.POCKET].covered >= 30 && subs[.POCKET].bnd.grammar == xl.BND_B5_OUT_CIRC, "circle")
	check(r, subs[.DENTED].bnd.grammar == xl.BND_B5_OUT_CIRC && subs[.DENTED].bnd.theta < subs[.POCKET].bnd.theta && subs[.DENTED].covered < subs[.POCKET].covered, "smaller circle")
	gate(r, "XB-G4", was, fmt.tprintf("covered %d, then %d; circle %d (r_sq %d), then %d (r_sq %d)", subs[.HALF].covered, subs[.BAND].covered, subs[.POCKET].covered, subs[.POCKET].bnd.theta, subs[.DENTED].covered, subs[.DENTED].bnd.theta))
}

run_g5 :: proc(r: ^Report, p: ^xl.Shared_Pool) {
	was, drift := r.failed, 0
	h := halves()
	Consumer :: struct {
		y:      [N]i32,
		budget: u8,
	}
	three := values({.COMP_CHAIN3, F3, G3, H3})
	consumers := [8]Consumer{
		{values({.COMP_SINGLE, F3, -1, -1}), 6},
		{values({.COMP_ADD, F3, PAR, -1}), 6},
		{values({.COMP_CHAIN2, F3, G3, -1}), 6},
		{values({.COMP_MODULATE, PAR, BIL, -1}), 6},
		{values({.COMP_SWITCH, PAR, POS, 0}), 6},
		{three, 6},
		{three, 4},
		{noise_of(.WIDE, 5005), 6},
	}
	alone := new(xl.Shared_Pool)
	defer free(alone)
	base, chain, drc, mismatches := 0, 0, 0, 0
	kinds: [8]xl.Comp_Kind
	first: xl.Composition
	for c, k in consumers {
		y := c.y
		shared := compile_checked(r, p, y, c.budget, &drift)
		check(r, world_pool(alone, BANK[:6]), "a pool of its own")
		base, chain, drc = base + alone.base_evals, chain + alone.chain_evals, drc + alone.drc_checks
		again, once: [N]i32
		apart := xl.compile_from_pool(alone, y[:], h.a[:], h.b[:], c.budget, 0, again[:])
		_ = xl.compile_from_pool(p, y[:], h.a[:], h.b[:], c.budget, 0, once[:])
		mismatches += int(apart != shared || again != once)
		put_composition(r, fmt.tprintf("g5.consumer%d", k), shared)
		kinds[k] = shared.kind
		if k == 0 {first = shared}
	}
	put(r, "g5.mismatches", i64(mismatches))
	put(r, "g5.base_shared", i64(p.base_evals))
	put(r, "g5.base_alone", i64(base))
	put(r, "g5.drc_shared", i64(p.drc_checks))
	put(r, "g5.drc_alone", i64(drc))
	put(r, "g5.chain_shared", i64(p.chain_evals))
	put(r, "g5.chain_alone", i64(chain))
	keep(r, xl.pool_receipt(&r.ledger, p, 8))
	check(r, mismatches == 0, "shared and alone agree")
	check(r, p.base_evals == 768 && base == 6144 && p.drc_checks == 30 && drc == 240, "eight times less work")
	check(r, kinds == {.COMP_SINGLE, .COMP_ADD, .COMP_CHAIN2, .COMP_MODULATE, .COMP_SWITCH, .COMP_CHAIN3, .COMP_ABSTAIN, .COMP_ABSTAIN}, "kinds")
	check(r, first.cost == 1 && first.resid_l1 == 0, "cheapest of equals")
	check(r, drift == 0, "conservation")
	gate(r, "XB-G5", was, fmt.tprintf("%d mismatches, evaluations %d against %d, checks %d against %d", mismatches, p.base_evals, base, p.drc_checks, drc))
}

Tally :: struct {
	false_comps, chain2, chain2_as_sum, modulate, noise_shape: int,
}
trial_block :: proc(p: ^xl.Shared_Pool, kind: Noise, seed0: u64, trials: int, drift: ^int) -> (t: Tally) {
	h := halves()
	chain, gated := values({.COMP_CHAIN2, F3, G3, -1}), values({.COMP_MODULATE, PAR, BIL, -1})
	compile :: proc(p: ^xl.Shared_Pool, h: ^Halves, base, noise: ^[N]i32, drift: ^int) -> xl.Composition {
		y, resid: [N]i32
		for i in 0 ..< N {y[i] = base[i] + noise[i]}
		c := xl.compile_from_pool(p, y[:], h.a[:], h.b[:], 5, 0, resid[:])
		for i in 0 ..< N {
			g := xl.eval_wiring(c.wiring, p.laws[:p.n_laws], p.bnds[:p.n_bnds], i64(XS0[i]), i64(XS1[i]), CTXS[i])
			drift^ += int(g + i64(resid[i]) != i64(y[i]))
		}
		return c
	}
	nothing: [N]i32
	for s in 0 ..< trials {
		noise := noise_of(kind, seed0 + u64(s))
		t.noise_shape += int(xl.residual_has_shape_a004(noise[:], XS0[:], XS1[:], CTXS[:]))
		t.false_comps += int(compile(p, &h, &nothing, &noise, drift).kind != .COMP_ABSTAIN)
		c := compile(p, &h, &chain, &noise, drift)
		t.chain2 += int(c.wiring == {.COMP_CHAIN2, F3, G3, -1})
		t.chain2_as_sum += int(c.wiring == {.COMP_ADD, F3, G3, -1})
		t.modulate += int(compile(p, &h, &gated, &noise, drift).wiring == {.COMP_MODULATE, PAR, BIL, -1})
	}
	return
}

GATE_TRIALS :: 10
WIDER_TRIALS :: 100

run_g6 :: proc(r: ^Report, p: ^xl.Shared_Pool) {
	was, drift := r.failed, 0
	names := [Noise]string{.TINY = "TINY", .RARE = "RARE", .BURST = "BURST", .OFTEN = "OFTEN", .GROWS = "GROWS", .BELL = "BELL", .WIDE = "WIDE", .ONE_SIDE = "ONE_SIDE"}
	got, wider: [Noise]Tally
	false_comps, false_wider := 0, 0
	for k in Noise {
		got[k] = trial_block(p, k, 31000 + u64(k) * 100, GATE_TRIALS, &drift)
		wider[k] = trial_block(p, k, 500000 + u64(k) * 1000, WIDER_TRIALS, &drift)
		false_comps += got[k].false_comps
		false_wider += wider[k].false_comps
		for t, set in ([2]Tally{got[k], wider[k]}) {
			at := "g6" if set == 0 else "g6.wider"
			put(r, fmt.tprintf("%s.%s.false_comps", at, names[k]), i64(t.false_comps))
			put(r, fmt.tprintf("%s.%s.chain2", at, names[k]), i64(t.chain2))
			put(r, fmt.tprintf("%s.%s.chain2_as_sum", at, names[k]), i64(t.chain2_as_sum))
			put(r, fmt.tprintf("%s.%s.modulate", at, names[k]), i64(t.modulate))
			put(r, fmt.tprintf("%s.%s.noise_shape", at, names[k]), i64(t.noise_shape))
		}
		keep(r, xl.noise_receipt(&r.ledger, int(k), GATE_TRIALS, got[k].false_comps, got[k].chain2 + got[k].modulate))
		keep(r, xl.noise_receipt(&r.ledger, int(k), WIDER_TRIALS, wider[k].false_comps, wider[k].chain2 + wider[k].modulate))
		fmt.printfln("  %-8s false %d/10 chain %2d/10 modulate %2d/10 | false %d/100 chain %3d (as a sum %3d) modulate %3d", names[k], got[k].false_comps, got[k].chain2, got[k].modulate, wider[k].false_comps, wider[k].chain2, wider[k].chain2_as_sum, wider[k].modulate)
	}
	check(r, false_comps == 0, "no composition out of noise")
	check(r, got[.BURST].noise_shape == 0, "no shape in a burst")
	check(r, got[.TINY].chain2 == 10 && got[.RARE].chain2 >= 8, "chains under noise")
	check(r, got[.TINY].modulate >= 9 && got[.RARE].modulate >= 9 && got[.GROWS].modulate >= 9 && got[.BELL].modulate >= 9, "modulations under noise")

	// Which of the exact targets the shape test sees when they are the whole of the leftovers.
	seen: [4]bool
	for w, k in ([4]xl.Wiring{{.COMP_SINGLE, POS, -1, -1}, {.COMP_SINGLE, PAR, -1, -1}, {.COMP_CHAIN2, F3, G3, -1}, {.COMP_MODULATE, PAR, BIL, -1}}) {
		y := values(w)
		seen[k] = xl.residual_has_shape_a004(y[:], XS0[:], XS1[:], CTXS[:])
		put(r, fmt.tprintf("g6.shape%d", k), i64(seen[k]))
	}
	check(r, seen[0], "a law on every value has a shape")

	// Two targets no composition of the bank reaches: a bit pattern of squares, and a hash.
	bits, hash: [N]i32
	for i in 0 ..< N {
		x0, x1, c := XS0[i], XS1[i], i32(CTXS[i])
		bits[i] = ((x0 * x0) ~ (3 * x1 * x1) ~ (37 * c)) & 31 - 16
		hash[i] = i32(xl.mix64(u64(u8(x0)) | u64(u8(x1)) << 8 | u64(c) << 16) & 31) - 16
	}
	unreached := compile_checked(r, p, bits, 6, &drift)
	hashed := compile_checked(r, p, hash, 6, &drift)
	put_composition(r, "g6.bits", unreached)
	put_composition(r, "g6.hash", hashed)
	check(r, unreached.kind == .COMP_ABSTAIN && unreached.resid_l1 == unreached.y_l1 && hashed.kind == .COMP_ABSTAIN && hashed.resid_l1 == hashed.y_l1, "abstains, all of it left in the residual")
	check(r, drift == 0, "conservation")
	put(r, "g6.drift", i64(drift))
	gate(r, "XB-G6", was, fmt.tprintf("false compositions %d/80 and %d/800, drift %d", false_comps, false_wider, drift))
}

// The hot calls, 10,000 rounds. Nothing in the library takes an allocator; the counters show that nothing slips in.
run_g0 :: proc(r: ^Report, p: ^xl.Shared_Pool, track, temp: ^mem.Tracking_Allocator) {
	was := r.failed
	h := halves()
	y := values({.COMP_CHAIN2, F3, G3, -1})
	resid: [N]i32
	before := track.total_allocation_count + temp.total_allocation_count
	sum := i64(0)
	for i in 0 ..< 10_000 {
		y[i & (N - 1)] ~= 1
		sum += xl.compile_from_pool(p, y[:], h.a[:], h.b[:], u8(i & 7), 0, resid[:]).resid_l1
		sum += i64(xl.drc_check_chain3(BANK[:6], i & 3, 4, 5, DOM, DOM).status)
		sum += i64(xl.certify_localized_sub_2d(y[:], resid[:], XS0[:], XS1[:], 0).covered) if i & 15 == 0 else 0
		sum += xl.eval_wiring({.COMP_CHAIN2, F3, G3, -1}, BANK[:], BNDS[:], i64(i & 7), 0, 0)
	}
	allocs := track.total_allocation_count + temp.total_allocation_count - before
	put(r, "g0.warm_allocs", i64(allocs))
	put(r, "g0.receipt_bytes", size_of(xl.Xbar_Law_Receipt_64))
	put(r, "g0.interval_bytes", size_of(xl.Interval_16))
	check(r, allocs == 0, "no allocation in 10,000 warm rounds")
	check(r, sum != 0, "the warm rounds did something")
	gate(r, "XB-G0", was, fmt.tprintf("allocations in 10,000 warm rounds: %d", allocs))
}

run_gates :: proc(dir: string, track, temp: ^mem.Tracking_Allocator) -> int {
	r := new(Report)
	defer free(r)
	r.b = strings.builder_make()
	defer strings.builder_destroy(&r.b)
	r.ledger.root = xl.CHAIN_SEED
	p := new(xl.Shared_Pool)
	defer free(p)
	check(r, world_pool(p, BANK[:6]), "pool")
	run_g0(r, p, track, temp)
	run_g1(r)
	run_g2(r, p)
	run_g3(r, p)
	run_g4(r)
	run_g5(r, p)
	run_g6(r, p)

	text := fmt.tprintf("{{\n  \"package\": \"xbar-law-a002\",\n  \"authority\": \"proposed\",\n  \"qualification\": \"HOLD\",\n  \"gates_failed\": %d,\n  \"checks\": %d,\n  \"records\": %d,\n  \"chain_head\": \"%016x\"%s\n}}\n", r.failed, r.checks, r.n, r.ledger.root, strings.to_string(r.b))
	if os.write_entire_file(fmt.tprintf("%s/xbar_law_run_raw.json", dir), transmute([]u8)text) != nil {return 2}
	file: [cold.HEAD + cold.MAX_RECORDS * cold.RECORD + cold.DIGEST]u8
	size := cold.encode(r.records[:r.n], file[:])
	if size == 0 || os.write_entire_file(fmt.tprintf("%s/%s", dir, SNAPSHOT), file[:size]) != nil {return 2}
	fmt.printfln("CHECKS=%d FAILED=%d RECORDS=%d CHAIN_HEAD=%016x", r.checks, r.failed, r.n, r.ledger.root)
	return 0 if r.failed == 0 else 1
}
