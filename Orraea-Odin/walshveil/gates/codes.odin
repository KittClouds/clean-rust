package walshveil_gates

import wv "../src"
import "core:slice"

count_supports :: proc(s: ^wv.Wv_Label_Schedule, index: []i16) -> (n: [7]u64) {
	for w in 1 ..= 6 { n[w], _, _ = wv.supports_vanishing(s, w, index) }
	return
}

gate_codes :: proc(r: ^Report) {
	s := new(wv.Wv_Label_Schedule)
	index := make([]i16, 1 << wv.MAX_LOG)
	expect := [3][7]u64{{0, 1, 0, 35, 140, 273, 448}, {0, 0, 0, 0, 140, 0, 448}, {0, 0, 0, 0, 140, 0, 448}}
	for family, f in ([3]wv.Wv_Label_Family{.STANDARD, .ODD_PARITY, .EXTENDED_HAMMING}) {
		wv.labels_make(s, family, 16)
		n := count_supports(s, index)
		check(r, 17, n == expect[f], "%v: %v", family, n)
	}
	fact(r, 17, "standard_16_weights_1_to_6", "[1, 0, 35, 140, 273, 448]")
	fact(r, 17, "odd_16_weights_1_to_6", "[0, 0, 0, 140, 0, 448]")
	for family in wv.Wv_Label_Family {
		if family == .COLORS || family == .CUSTOM { continue }
		for k in ([6]int{3, 7, 11, 12, 16, 24}) {
			if wv.labels_make(s, family, k) != .CERTIFIED_EXACT { continue }
			n := count_supports(s, index)
			if family == .ODD_PARITY || family == .EXTENDED_HAMMING { check(r, 17, n[1] + n[2] + n[3] + n[5] == 0, "%v k=%d has an odd or short cancelling set", family, k) }
			if family == .NONZERO { check(r, 17, n[1] + n[2] == 0, "NONZERO k=%d", k) }
			if family == .EBCH16 { check(r, 18, n[1] + n[2] + n[3] + n[4] + n[5] == 0, "shortened EBCH16 k=%d", k) }
			case_open(r, "labels")
			case_put(r, "family", int(family))
			case_put(r, "m", int(s.m))
			case_list(r, "label", s.label[:k])
			case_list(r, "vanishing", n[1:])
			case_close(r)
		}
	}
	twin := []u16{3, 5, 3, 6, 5}
	wv.labels_from(s, .CUSTOM, twin, 3)
	n := count_supports(s, index)
	check(r, 17, n == {0, 0, 2, 4, 1, 0, 0}, "repeated labels: %v", n) // 33 and 55; 356 in four ways; 3355
	fact(r, 17, "repeated_labels_3_5_3_6_5", n)

	wv.labels_make(s, .EBCH16, 16)
	n = count_supports(s, index)
	check(r, 18, n == {0, 0, 0, 0, 0, 0, 48}, "EBCH16: %v", n)
	check(r, 18, wv.labels_rank(s) == 9 && wv.shield_radius(s, 8, index) == 5, "EBCH16 rank or radius")
	fact(r, 18, "weights_1_to_6", "[0, 0, 0, 0, 0, 48]")
	fact(r, 18, "rank", wv.labels_rank(s))

	wv.labels_make(s, .EBCH64, 64)
	n = count_supports(s, index)
	check(r, 19, n[1] + n[2] + n[3] + n[4] + n[5] == 0 && n[6] != 0, "EBCH64: %v", n)
	check(r, 19, wv.labels_rank(s) == 13, "EBCH64 rank %d", wv.labels_rank(s))
	// The table must be (alpha^j, alpha^3j, 1) over GF(64) with x^6 + x + 1, and (0, 0, 1) last, up to a reordering of bits.
	a, cube := u16(1), u16(1)
	times :: proc(v: u16) -> u16 { return v << 1 ~ (0x43 if v & 32 != 0 else 0) }
	for j in 0 ..< 63 {
		check(r, 19, s.label[j] & 63 == a && s.label[j] >> 6 & 63 == cube && s.label[j] >> 12 == 1, "EBCH64 column %d is %x", j, s.label[j])
		a = times(a)
		cube = times(times(times(cube)))
	}
	check(r, 19, s.label[63] == 1 << 12, "EBCH64 extension column")
	fact(r, 19, "weights_1_to_6", n[1:])
	fact(r, 19, "supports_of_weight_5_or_less_checked", 1 * 64 + 2016 + 41664 + 635376 + 7624512)
	fact(r, 19, "probes", 8192)
	case_open(r, "labels")
	case_put(r, "family", int(s.family))
	case_put(r, "m", int(s.m))
	case_list(r, "label", s.label[:64])
	case_list(r, "vanishing", n[1:])
	case_close(r)

	// The cheapest shield offered must really shield.
	for k in 1 ..= 64 {
		for radius in 1 ..= 5 {
			family, m, ok := wv.shield_family(k, radius)
			if !ok { continue }
			if k > 24 && k != 64 && k != 33 { continue }
			made := wv.labels_for_shield(s, k, radius) == .CERTIFIED_EXACT && s.m == m && s.family == family
			check(r, 20, made && wv.shield_radius(s, min(radius, k), index) == min(radius, k), "shield of %d for %d blocks", radius, k)
		}
	}

	// Sharpness: a product over a vanishing set of six passes untouched, and any five of the six are removed.
	p := new(wv.Wv_Partition)
	for family in ([2]wv.Wv_Label_Family{.EBCH16, .EBCH64}) {
		k := 16 if family == .EBCH16 else 64
		wv.labels_make(s, family, k)
		_, witness, _ := wv.supports_vanishing(s, 6, index)
		blocks: [dynamic]u16
		for i in 0 ..< k { if wv.set_has(witness, i) { append(&blocks, u16(i)) } }
		check(r, 20, len(blocks) == 6 && wv.set_character(s, witness) == 0, "%v witness", family)
		wv.partition_even(p, k, 1)
		x := make([]i64, k)
		for &v, i in x { v = 1 + i64(i % 3) }
		w := desk(k)
		for skip in 0 ..= 6 {
			term := Term{coefficient = 3, m = {out = -1}}
			for b, i in blocks {
				if i == skip { continue }
				term.m.block[term.m.n], term.m.times[term.m.n] = b, 1
				term.m.n += 1
			}
			o := Poly_Op{terms = {term}, k = k}
			op := poly_operator(&o)
			rec := average(&op, p, s, x, w, .SCALAR, nil)
			want := term_value(&term, x) if skip == 6 else 0
			check(r, 20, rec.status == .PARTIAL_SHIELD && rec.shift == 0 && w.acc[0] == want, "%v: factor %d left out gives %d, not %d", family, skip, w.acc[0], want)
			check(r, 20, int(rec.calls) == 1 << s.m, "%v calls", family)
		}
		fact(r, 20, "ebch16_witness" if k == 16 else "ebch64_witness", blocks[:])
	}

	// Labels for a known list of unwanted terms can be far smaller than a full shield.
	rng := Rng{77}
	unwanted := make([]wv.Block_Set, 30)
	for &u in unwanted { for popped := 0; popped < 5; { b := rng_below(&rng, 48); if !wv.set_has(u, b) { wv.set_put(&u, b); popped += 1 } } }
	found := uint(0)
	for m in uint(1) ..= wv.MAX_LOG {
		if wv.labels_for_terms(s, 48, m, unwanted) == .CERTIFIED_EXACT { found = m; break }
	}
	for u in unwanted { check(r, 20, found != 0 && wv.set_character(s, u) != 0, "a listed term is not shielded") }
	fact(r, 20, "probes_for_30_listed_quintic_terms_on_48_blocks", 1 << found)
}

// Averages an operator the way the mode says. keep may be nil.
average :: proc(op: ^wv.Wv_Operator, p: ^wv.Wv_Partition, s: ^wv.Wv_Label_Schedule, x: []i64, w: Desk, mode: wv.Averaging, keep: []i64) -> wv.Wv_Receipt_64 {
	st: wv.Wv_Stream
	thread: wv.Wv_Thread
	wv.stream_begin(&st, op, p, s, x, w.acc, w.sx, w.y, keep, 0)
	st.bare = mode != .OUTPUT_CONJUGATED
	wv.stream_run(&st, max(u32))
	return wv.stream_finish(&st, true, &thread)
}

gate_polynomials :: proc(r: ^Report, seed: u64) {
	rng := Rng{seed}
	p, s := new(wv.Wv_Partition), new(wv.Wv_Label_Schedule)
	kept, removed, repeated := 0, 0, 0
	for t in 0 ..< 160 {
		mode := wv.Averaging(t % 3)
		families := [5]wv.Wv_Label_Family{.STANDARD, .NONZERO, .ODD_PARITY, .EXTENDED_HAMMING, .EBCH16}
		family := families[t % 5]
		k := 3 + rng_below(&rng, 12)
		wv.labels_make(s, family, k)
		wv.partition_even(p, k, 1)
		terms := make([]Term, 1 + rng_below(&rng, 10))
		gate := 21 if t % 2 == 0 else 22 // odd trials repeat factors
		for &q in terms {
			q.coefficient = rng_range(&rng, 1, 9) * (1 - 2 * i64(rng_below(&rng, 2)))
			q.m.n = 1 + rng_below(&rng, min(k, 7))
			used: wv.Block_Set
			for i in 0 ..< q.m.n {
				b := rng_below(&rng, k)
				for wv.set_has(used, b) { b = rng_below(&rng, k) }
				wv.set_put(&used, b)
				q.m.block[i] = u16(b)
				q.m.times[i] = u8(1 + rng_below(&rng, 3)) if gate == 22 else 1
				repeated += int(q.m.times[i] > 1)
			}
			q.m.out = -1 if mode == .SCALAR else rng_below(&rng, k)
		}
		o := Poly_Op{terms = terms, k = k}
		op := poly_operator(&o)
		x := random_vector(&rng, k, 2)
		for &v in x { if v == 0 { v = 1 } }
		w := desk(k)
		keep := make([]i64, k << s.m)
		rec := average(&op, p, s, x, w, mode, keep)
		view, _, _ := wv.spectral_forward(keep, k, s.m)
		wv.normalize(view.numerators, s.m)
		// Every channel holds exactly the terms whose character it is.
		for delta in 0 ..< 1 << s.m {
			want := make([]i64, k)
			for &q in terms { if int(wv.effective_character(s, &q.m, mode)) == delta { want[max(q.m.out, 0)] += term_value(&q, x) } }
			check(r, gate, slice.equal(want, wv.channel(&view, delta)), "channel %d, trial %d, %v %v", delta, t, mode, family)
			if delta == 0 { check(r, gate, slice.equal(want, w.acc) && rec.status == .PARTIAL_SHIELD, "zero channel, trial %d gave %v", t, rec.status) }
		}
		for &q in terms { if wv.effective_character(s, &q.m, mode) == 0 { kept += 1 } else { removed += 1 } }
		case_open(r, "polynomial")
		case_put(r, "mode", int(mode))
		case_put(r, "m", int(s.m))
		case_list(r, "label", s.label[:k])
		case_list(r, "x", x)
		flat: [dynamic]i64
		for &q in terms {
			append(&flat, q.coefficient, i64(q.m.out), i64(q.m.n))
			for i in 0 ..< q.m.n { append(&flat, i64(q.m.block[i]), i64(q.m.times[i])) }
		}
		case_list(r, "terms", flat[:])
		case_list(r, "average", w.acc)
		case_close(r)
	}
	fact(r, 21, "terms_kept", kept)
	fact(r, 21, "terms_removed", removed)
	fact(r, 22, "repeated_factors", repeated)

	// x_1^2 x_2 has degree three and an effective support of one: labels that shield three distinct blocks shield it
	// too, but x_1^2 x_2^2 has none and always stays.
	wv.labels_make(s, .EBCH16, 16)
	wv.partition_even(p, 16, 1)
	x := make([]i64, 16)
	for &v in x { v = 2 }
	w := desk(16)
	square := Term{coefficient = 1, m = {n = 2, out = -1}}
	square.m.block[0], square.m.block[1] = 3, 9
	square.m.times[0], square.m.times[1] = 2, 2
	o := Poly_Op{terms = {square}, k = 16}
	op := poly_operator(&o)
	average(&op, p, s, x, w, .SCALAR, nil)
	check(r, 22, w.acc[0] == 16, "x3^2 x9^2 does not survive the strongest shield")
	// With the output sign applied, a term that feeds the block it came from is an invariant and stays.
	own := Term{coefficient = 5, m = {n = 1, out = 4}}
	own.m.block[0], own.m.times[0] = 4, 1
	o.terms = {own}
	average(&op, p, s, x, w, .OUTPUT_CONJUGATED, nil)
	check(r, 22, w.acc[4] == 10, "a wanted term is lost")
	average(&op, p, s, x, w, .INPUT_ONLY, nil)
	check(r, 22, w.acc[4] == 0, "without output signs the term should vanish")
	// Output sign and input sign together: a five-factor term into a sixth block of a witness leaks.
	index := make([]i16, 1 << s.m)
	_, witness, _ := wv.supports_vanishing(s, 6, index)
	five := Term{coefficient = 7, m = {out = -1}}
	for i in 0 ..< 16 {
		if !wv.set_has(witness, i) { continue }
		if five.m.out < 0 { five.m.out = i; continue }
		five.m.block[five.m.n], five.m.times[five.m.n] = u16(i), 1
		five.m.n += 1
	}
	o.terms = {five}
	average(&op, p, s, x, w, .OUTPUT_CONJUGATED, nil)
	check(r, 22, w.acc[five.m.out] == 7 * 32, "a degree-five term into the sixth block should leak")
	average(&op, p, s, x, w, .INPUT_ONLY, nil)
	check(r, 22, w.acc[five.m.out] == 0, "the same term should vanish without output signs")
	fact(r, 22, "degree_five_term_that_leaks_through_ebch16", 7 * 32)
}
