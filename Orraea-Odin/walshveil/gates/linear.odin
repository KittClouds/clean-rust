package walshveil_gates

import wv "../src"
import "core:slice"

KS := [11]int{1, 2, 3, 4, 7, 8, 16, 31, 32, 63, 64}
BS := [5]int{1, 4, 8, 16, 32}

Inherited :: struct {
	a1:      []i32,
	x1:      []i64,
	edges:   []Edge,
	x3:      []i64,
	items:   []i64,
	king:    wv.Wv_Graph,
}

inherited_load :: proc() -> (in_: Inherited) {
	raw := #load("../fixtures/inherited/pass2_inputs.i8.bin")
	at := 0
	take :: proc(raw: []u8, at: ^int) -> i64 {
		at^ += 1
		return i64(i8(raw[at^ - 1]))
	}
	in_.a1, in_.x1 = make([]i32, 128 * 128), make([]i64, 128)
	for &v in in_.a1 { v = i32(take(raw, &at)) }
	for &v in in_.x1 { v = take(raw, &at) }
	in_.king = king_graph(8)
	list: [dynamic]Edge
	for u in 0 ..< 64 {
		for step in 0 ..= 64 { // the block itself, then its neighbours in rising order
			v := u if step == 0 else step - 1
			if step != 0 && !wv.set_has(in_.king.adj[u], v) { continue }
			e := Edge{to = u, from = v}
			for &c in e.a { c = take(raw, &at) }
			append(&list, e)
		}
	}
	in_.edges = list[:]
	in_.x3, in_.items = make([]i64, 256), make([]i64, 2048)
	for &v in in_.x3 { v = take(raw, &at) }
	for &v in in_.items { v = take(raw, &at) }
	assert(at == len(raw))
	return
}

block_of :: proc(p: ^wv.Wv_Partition) -> []int {
	b := make([]int, int(p.start[p.k]))
	for i in 0 ..< p.k { for r in p.start[i] ..< p.start[i + 1] { b[r] = i } }
	return b
}

// Channel delta straight from its definition: the matrix entries whose two labels differ by delta.
channel_truth :: proc(a: []i32, p: ^wv.Wv_Partition, s: ^wv.Wv_Label_Schedule, x: []i64, delta: u16, gain: i64) -> []i64 {
	d := len(x)
	owner := block_of(p)
	y := make([]i64, d)
	for r in 0 ..< d {
		for c in 0 ..< d { if s.label[owner[r]] ~ s.label[owner[c]] == delta { y[r] += i64(a[r * d + c]) * x[c] * gain } }
	}
	return y
}

distance :: proc(a, b: []i64) -> (sum: i64) {
	for v, i in a { sum += abs(v - b[i]) }
	return
}

case_pinch :: proc(r: ^Report, o: ^Dense_Op, p: ^wv.Wv_Partition, s: ^wv.Wv_Label_Schedule, x: []i64, rec: ^wv.Wv_Receipt_64, out: []i64) {
	case_open(r, "pinch")
	case_put(r, "operator", int(o.kind))
	case_put(r, "m", int(s.m))
	case_put(r, "family", int(s.family))
	case_list(r, "start", p.start[:p.k + 1])
	case_list(r, "label", s.label[:s.k])
	case_list(r, "a", o.a)
	case_list(r, "x", x)
	case_put(r, "shift", int(rec.shift))
	case_put(r, "status", int(rec.status))
	case_put(r, "calls", int(rec.calls))
	case_list(r, "out", out)
}

gate_labels :: proc(r: ^Report) {
	G :: 2
	for m in uint(0) ..= 6 {
		for a in u32(0) ..< 1 << m { for b in u32(0) ..< 1 << m {
			sum := i64(0)
			for z in u32(0) ..< 1 << m { sum += wv.walsh_sign(a, z) * wv.walsh_sign(b, z) }
			check(r, G, sum == (1 << m if a == b else 0), "orthogonality m=%d a=%d b=%d", m, a, b)
		} }
	}
	s := new(wv.Wv_Label_Schedule)
	for family in wv.Wv_Label_Family {
		if family == .COLORS || family == .CUSTOM { continue }
		limit := 16 if family == .EBCH16 else 64 if family == .EBCH64 else wv.MAX_LOG if family == .INDEPENDENT else wv.MAX_BLOCKS
		for k in 1 ..= limit {
			st := wv.labels_make(s, family, k)
			check(r, G, st == .CERTIFIED_EXACT && s.injective, "%v k=%d is not injective", family, k)
			if family != .STANDARD && family != .EXTENDED_HAMMING { for l in s.label[:k] { check(r, G, l != 0, "%v has a zero label", family) } }
			if k != 3 && k != limit { continue }
			neg: wv.Block_Set
			for z in u32(0) ..< 1 << s.m {
				if z != 0 { wv.negated_step(s, &neg, z) }
				same := neg == wv.negated_blocks(s, z)
				for l, i in s.label[:k] { same &&= wv.set_has(neg, i) == (wv.walsh_sign(u32(l), z) == -1) }
				check(r, G, same, "%v signs at probe %d", family, z)
			}
		}
		check(r, G, wv.labels_make(s, family, limit + 1) == .REFUSED_CAPACITY, "%v accepts too many blocks", family)
		check(r, G, wv.labels_make(s, family, 0) == .REFUSED_CAPACITY, "%v accepts no blocks", family)
	}
	twin := []u16{0, 1, 2, 1}
	check(r, G, wv.labels_from(s, .CUSTOM, twin, 2) == .CERTIFIED_EXACT && !s.injective, "a repeated label goes unnoticed")
	check(r, G, wv.labels_from(s, .CUSTOM, twin, 1) == .REFUSED_CAPACITY, "a label outside the probe space is accepted")
}

gate_linear :: proc(r: ^Report, seed: u64) {
	rng := Rng{seed}
	p, s := new(wv.Wv_Partition), new(wv.Wv_Label_Schedule)
	calls_isolate, calls_walsh, isolation_wins := 0, 0, 0
	for k in KS {
		for b in BS {
			d := k * b
			o := new(Dense_Op)
			o^ = {a = random_matrix(&rng, d, 8), d = d, epoch = 5}
			op := dense_operator(o)
			x := random_vector(&rng, d, 9)
			w := desk(d)
			wv.partition_even(p, k, b)
			wv.labels_make(s, .STANDARD, k)
			truth := make([]i64, d)
			wv.direct_mask(o.a, p, x, truth)
			check(r, 3, slice.equal(truth, channel_truth(o.a, p, s, x, 0, 1)), "masking k=%d b=%d", k, b)
			_, rec := pinch(&op, p, s, x, w)
			check(r, 3, rec.status == .CERTIFIED_EXACT && slice.equal(w.acc, truth) && int(rec.calls) == 1 << s.m && rec.shift == 0, "pinching k=%d b=%d", k, b)
			if d <= 64 {
				case_pinch(r, o, p, s, x, &rec, w.acc)
				case_close(r)
			}
			calls, st := wv.direct_isolate(&op, p, x, w.out, w.sx, w.y)
			check(r, 5, st == .CERTIFIED_EXACT && int(calls) == k && slice.equal(w.out, truth), "isolation k=%d b=%d", k, b)
			calls_isolate += k
			calls_walsh += 1 << s.m
			isolation_wins += int(k < 1 << s.m)
			calls, st = wv.paired_sign(&op, p, x, w.out, w.sx, w.y)
			check(r, 5, st == .CERTIFIED_EXACT && int(calls) == k + 1 && slice.equal(w.out, truth), "paired signs k=%d b=%d", k, b)
			if k <= 8 {
				wv.labels_make(s, .INDEPENDENT, k)
				_, rec = pinch(&op, p, s, x, w)
				check(r, 5, rec.status == .CERTIFIED_EXACT && slice.equal(w.acc, truth) && int(rec.calls) == 1 << uint(k), "averaging over every sign pattern k=%d b=%d", k, b)
			}
		}
	}
	fact(r, 3, "populations", len(KS) * len(BS))
	fact(r, 5, "calls_isolation", calls_isolate)
	fact(r, 5, "calls_walsh", calls_walsh)
	fact(r, 5, "populations_where_isolation_needs_fewer_calls", isolation_wins)

	// Unequal blocks.
	for t in 0 ..< 120 {
		k := 1 + rng_below(&rng, 40)
		widths := make([]int, k)
		for &v in widths { v = 1 + rng_below(&rng, 12) }
		check(r, 4, wv.partition_widths(p, widths) == .CERTIFIED_EXACT, "widths refused")
		d := int(p.start[k])
		o := new(Dense_Op)
		o^ = {a = random_matrix(&rng, d, 8), d = d, epoch = 5}
		op := dense_operator(o)
		x := random_vector(&rng, d, 9) if t % 10 != 0 else make([]i64, d) // some all-zero inputs
		w := desk(d)
		wv.labels_make(s, .STANDARD if t % 2 == 0 else .ODD_PARITY, k)
		_, rec := pinch(&op, p, s, x, w)
		check(r, 4, rec.status == .CERTIFIED_EXACT && slice.equal(w.acc, channel_truth(o.a, p, s, x, 0, 1)), "unequal blocks, trial %d", t)
		if d <= 60 {
			case_pinch(r, o, p, s, x, &rec, w.acc)
			case_close(r)
		}
	}
	fact(r, 4, "unequal_partitions", 120)
	check(r, 4, wv.partition_widths(p, {3, 0, 2}) == .REFUSED_CAPACITY, "an empty block is accepted")
	check(r, 4, wv.partition_widths(p, {}) == .REFUSED_CAPACITY, "no blocks at all are accepted")
	check(r, 4, wv.partition_widths(p, {wv.MAX_DIM, 1}) == .REFUSED_CAPACITY, "too large a partition is accepted")
	wv.partition_even(p, 4, 2)
	check(r, 4, wv.partition_check(p, 7) == .REFUSED_OPERATOR_CONTRACT, "a partition of the wrong length is accepted")
	p.start[2] = p.start[1]
	check(r, 4, wv.partition_check(p, 8) == .REFUSED_OPERATOR_CONTRACT, "boundaries that do not rise are accepted")

	// One-sign inputs forbid zeroed blocks, but not sign changes.
	o := new(Dense_Op)
	o^ = {a = random_matrix(&rng, 48, 8), d = 48, epoch = 5}
	op := dense_operator(o)
	op.contract.domain = .BIPOLAR
	x := make([]i64, 48)
	for &v in x { v = 1 - 2 * i64(rng_below(&rng, 2)) }
	w := desk(48)
	wv.partition_even(p, 6, 8)
	wv.labels_make(s, .STANDARD, 6)
	truth := channel_truth(o.a, p, s, x, 0, 1)
	_, st := wv.direct_isolate(&op, p, x, w.out, w.sx, w.y)
	check(r, 5, st == .REFUSED_OPERATOR_CONTRACT, "isolation runs on a one-sign domain")
	_, rec := pinch(&op, p, s, x, w)
	check(r, 5, rec.status == .CERTIFIED_EXACT && slice.equal(w.acc, truth), "pinching on a one-sign domain")
	x[3] = 0
	check(r, 5, wv.admit(&op, p, x) == .REFUSED_OPERATOR_CONTRACT, "a zero is accepted as one-sign input")
}

gate_gain :: proc(r: ^Report, seed: u64, old: ^Inherited) {
	rng := Rng{seed}
	p, s := new(wv.Wv_Partition), new(wv.Wv_Label_Schedule)

	// The inherited RMSNorm experiment, on its own numbers.
	{
		o := new(Dense_Op)
		o^ = {kind = .RMS, a = old.a1, d = 128, epoch = 5}
		op := dense_operator(o)
		w := desk(128)
		wv.partition_even(p, 16, 8)
		wv.labels_make(s, .STANDARD, 16)
		gain := dense_gain(o, old.x1)
		truth := channel_truth(old.a1, p, s, old.x1, 0, gain)
		op.contract.caps += {.LINEAR} // a false promise, to get past the refusal
		_, st := wv.direct_isolate(&op, p, old.x1, w.out, w.sx, w.y)
		wrong := distance(w.out, truth)
		op.contract.caps -= {.LINEAR}
		check(r, 6, st == .CERTIFIED_EXACT && wrong == 1682890, "inherited isolation error is %d", wrong)
		_, st = wv.direct_isolate(&op, p, old.x1, w.out, w.sx, w.y)
		check(r, 6, st == .REFUSED_OPERATOR_CONTRACT, "isolation runs on a norm-coupled operator")
		keep := make([]i64, 128 * 16)
		stream, rec := pinch(&op, p, s, old.x1, w, keep)
		check(r, 6, rec.status == .CERTIFIED_EXACT && slice.equal(w.acc, truth), "inherited Walsh result")
		view, _, fst := wv.spectral_forward(keep, 128, 4)
		check(r, 8, fst == .CERTIFIED_EXACT, "inherited transform")
		check(r, 11, wv.parseval_holds(&view, stream.energy), "inherited energy balance")
		wv.normalize(view.numerators, 4)
		off := u128(0)
		matched := 0
		for delta in 0 ..< 16 {
			matched += int(slice.equal(wv.channel(&view, delta), channel_truth(old.a1, p, s, old.x1, u16(delta), gain)))
			if delta != 0 { off += wv.energy(wv.channel(&view, delta)) }
		}
		zero := wv.energy(wv.channel(&view, 0))
		check(r, 8, matched == 16, "only %d of 16 inherited channels match", matched)
		check(r, 11, zero == 3150714996 && off == 52431936336, "inherited energies are %d and %d", zero, off)
		fact(r, 6, "inherited_isolation_L1_error", wrong)
		fact(r, 6, "inherited_walsh_L1_error", distance(w.acc, truth))
		fact(r, 8, "inherited_channels_matched", matched)
		fact(r, 11, "inherited_zero_channel_energy", zero)
		fact(r, 11, "inherited_nonzero_channel_energy", off)
		calls: u32
		calls, st = wv.gain_corrected_isolate(&op, p, old.x1, w.out, w.sx, w.y)
		check(r, 7, st == .CERTIFIED_EXACT && calls == 16 && slice.equal(w.out, truth), "gain correction does not rescue the inherited case")
	}

	corrected, refused_zero_gain := 0, 0
	for t in 0 ..< 60 {
		k, b := KS[rng_below(&rng, 9)], 1 + rng_below(&rng, 8)
		d := k * b
		o := new(Dense_Op)
		o^ = {kind = .RMS, a = random_matrix(&rng, d, 8), d = d, epoch = 5}
		op := dense_operator(o)
		// Input sizes run from all zero through every gain step up to a gain of zero.
		sizes := [6]int{0, 1, 3, 40, 600, 5000}
		size := sizes[t % 6]
		x := random_vector(&rng, d, size)
		if t % 6 == 1 {
			for &v in x { v = 1 - 2 * i64(rng_below(&rng, 2)) }
			op.contract.domain = .BIPOLAR
		}
		wv.partition_even(p, k, b)
		wv.labels_make(s, .STANDARD, k)
		w := desk(d)
		gain := dense_gain(o, x)
		truth := channel_truth(o.a, p, s, x, 0, gain)
		check(r, 6, wv.gain_audit(&op, p, s, x, w.sx) == .CERTIFIED_CONDITIONAL, "gain moves with block signs")
		_, rec := pinch(&op, p, s, x, w)
		check(r, 6, rec.status == .CERTIFIED_EXACT && slice.equal(w.acc, truth), "norm-coupled pinching, trial %d", t)
		if d <= 48 {
			case_pinch(r, o, p, s, x, &rec, w.acc)
			case_close(r)
		}
		calls, st := wv.paired_sign(&op, p, x, w.out, w.sx, w.y)
		check(r, 6, st == .CERTIFIED_EXACT && int(calls) == k + 1 && slice.equal(w.out, truth), "paired signs, trial %d", t)
		_, st = wv.gain_corrected_isolate(&op, p, x, w.out, w.sx, w.y)
		#partial switch st {
		case .CERTIFIED_EXACT:
			corrected += 1
			check(r, 7, slice.equal(w.out, truth), "gain-corrected isolation, trial %d", t)
		case .REFUSED_UNSUPPORTED:
			refused_zero_gain += 1 // the isolated block alone has gain 0, so nothing can be rescaled
			check(r, 7, t % 6 == 5, "gain correction refused although the gain is not zero")
		case:
			check(r, 7, t % 6 == 1 && st == .REFUSED_OPERATOR_CONTRACT, "gain correction gave %v", st)
		}
	}
	fact(r, 7, "gain_corrected_exact", corrected)
	fact(r, 7, "gain_corrected_refused_at_zero_gain", refused_zero_gain)
	// Around squares, where the rounded norm and so the gain change.
	for n in 1 ..= 300 {
		o := new(Dense_Op)
		o^ = {kind = .RMS, a = random_matrix(&rng, 4, 8), d = 4, epoch = 5}
		op := dense_operator(o)
		x := random_vector(&rng, 4, n)
		x[0] = i64(n)
		wv.partition_even(p, 4, 1)
		wv.labels_make(s, .STANDARD, 4)
		w := desk(4)
		_, rec := pinch(&op, p, s, x, w)
		check(r, 6, rec.status == .CERTIFIED_EXACT && slice.equal(w.acc, channel_truth(o.a, p, s, x, 0, dense_gain(o, x))), "gain step at %d", n)
	}

	// LayerNorm subtracts a mean, which moves when a block changes sign.
	wrong, admitted_balanced := 0, 0
	for t in 0 ..< 20 {
		o := new(Dense_Op)
		o^ = {kind = .LAYER, a = random_matrix(&rng, 32, 8), d = 32, epoch = 5}
		op := dense_operator(o)
		x := random_vector(&rng, 32, 9)
		for &v in x { v += 5 } // a mean well away from zero
		wv.partition_even(p, 8, 4)
		wv.labels_make(s, .STANDARD, 8)
		w := desk(32)
		_, rec := pinch(&op, p, s, x, w)
		check(r, 7, rec.status != .CERTIFIED_EXACT && rec.status != .CERTIFIED_CONDITIONAL, "LayerNorm was certified")
		op.contract.caps += {.SIGN_INVARIANT_GAIN} // the false promise
		check(r, 7, wv.gain_audit(&op, p, s, x, w.sx) == .REFUSED_OPERATOR_CONTRACT, "the audit misses LayerNorm")
		centred := make([]i64, 32)
		sum := i64(0)
		for v in x { sum += v }
		for v, i in x { centred[i] = v - sum / 32 }
		wrong += int(!slice.equal(w.acc, channel_truth(o.a, p, s, centred, 0, dense_gain(o, x))))

		// If every block sums to zero, the mean is zero under every sign pattern and the promise is true.
		for i in 0 ..< 8 {
			x[i * 4] = 0
			x[i * 4] = -(x[i * 4 + 1] + x[i * 4 + 2] + x[i * 4 + 3])
		}
		op.contract.domain = .BLOCK_BALANCED
		check(r, 7, wv.gain_audit(&op, p, s, x, w.sx) == .CERTIFIED_CONDITIONAL, "balanced LayerNorm fails the audit")
		_, rec = pinch(&op, p, s, x, w)
		exact := rec.status == .CERTIFIED_EXACT && slice.equal(w.acc, channel_truth(o.a, p, s, x, 0, dense_gain(o, x)))
		admitted_balanced += int(exact)
		check(r, 7, exact, "balanced LayerNorm, trial %d", t)
		x[1] += 1
		check(r, 7, wv.admit(&op, p, x) == .REFUSED_OPERATOR_CONTRACT, "an unbalanced block is accepted as balanced")
	}
	check(r, 7, wrong == 20, "LayerNorm came out right in %d of 20 trials", 20 - wrong)
	fact(r, 7, "layernorm_wrong_if_forced_through", wrong)
	fact(r, 7, "balanced_layernorm_exact", admitted_balanced)

	// A gain that looks at the sign of one entry. Standard labels never flip block 0, so they never see it.
	o := new(Dense_Op)
	o^ = {kind = .SIGNED_GAIN, a = random_matrix(&rng, 16, 8), d = 16, epoch = 5}
	op := dense_operator(o)
	op.contract.caps += {.SIGN_INVARIANT_GAIN}
	x := random_vector(&rng, 16, 9)
	x[0] = 4
	w := desk(16)
	wv.partition_even(p, 4, 4)
	wv.labels_make(s, .STANDARD, 4)
	check(r, 7, wv.gain_audit(&op, p, s, x, w.sx) == .CERTIFIED_CONDITIONAL, "standard labels flipped block 0")
	_, rec := pinch(&op, p, s, x, w)
	check(r, 7, rec.status == .CERTIFIED_EXACT && slice.equal(w.acc, channel_truth(o.a, p, s, x, 0, 3)), "the gain was in fact constant on this schedule")
	wv.labels_make(s, .ODD_PARITY, 4)
	check(r, 7, wv.gain_audit(&op, p, s, x, w.sx) == .REFUSED_OPERATOR_CONTRACT, "a sign-dependent gain passes the audit")
}

gate_spectral :: proc(r: ^Report, seed: u64) {
	rng := Rng{seed}
	p, s := new(wv.Wv_Partition), new(wv.Wv_Label_Schedule)
	channels := 0
	for t in 0 ..< 40 {
		k, b := KS[t % 9], 1 + rng_below(&rng, 6)
		d := k * b
		o := new(Dense_Op)
		o^ = {kind = .PLAIN if t % 2 == 0 else .RMS, a = random_matrix(&rng, d, 8), d = d, epoch = 5}
		op := dense_operator(o)
		x := random_vector(&rng, d, 9)
		w := desk(d)
		wv.partition_even(p, k, b)
		wv.labels_make(s, .STANDARD if t % 3 != 0 else .ODD_PARITY, k)
		rows := 1 << s.m
		keep := make([]i64, d * rows)
		stream, _ := pinch(&op, p, s, x, w, keep)
		original := slice.clone(keep)
		view, _, st := wv.spectral_forward(keep, d, s.m)
		check(r, 8, st == .CERTIFIED_EXACT, "transform refused")
		check(r, 11, wv.parseval_holds(&view, stream.energy), "energy balance, trial %d", t)
		gain := dense_gain(o, x)
		for delta in 0 ..< rows {
			channels += 1
			truth := channel_truth(o.a, p, s, x, u16(delta), gain)
			direct := make([]i64, d)
			for z in 0 ..< rows { for j in 0 ..< d { direct[j] += original[z * d + j] * wv.walsh_sign(u32(delta), u32(z)) } }
			ok := true
			for v, j in wv.channel(&view, delta) { ok &&= v == truth[j] << s.m && v == direct[j] }
			check(r, 8, ok, "channel %d, trial %d", delta, t)
		}
		if d <= 40 && rows <= 32 {
			case_open(r, "spectrum")
			case_put(r, "m", int(s.m))
			case_put(r, "dim", d)
			case_list(r, "rows", original)
			case_list(r, "numerators", keep)
			case_put(r, "energy", stream.energy)
			case_close(r)
		}
		// Every way of walking memory gives the same numbers.
		for tile in ([3]int{1, 5, 4096}) {
			a, c := slice.clone(original), slice.clone(original)
			wv.fwht_rows(a, d, s.m, tile)
			wv.fwht_rows4(c, d, s.m, tile)
			check(r, 8, slice.equal(a, keep) && slice.equal(c, keep), "row transforms differ at tile %d", tile)
		}
		turned, back := make([]i64, d * rows), make([]i64, d * rows)
		wv.transpose(original, turned, rows, d)
		for j in 0 ..< d { wv.fwht_column(turned[j * rows:][:rows]) }
		wv.transpose(turned, back, d, rows)
		check(r, 8, slice.equal(back, keep), "the column transform differs")

		if rows > 1 {
			keep[rng_below(&rng, len(keep))] += 1
			check(r, 11, !wv.parseval_holds(&view, stream.energy), "a changed channel keeps the energy")
			check(r, 9, wv.spectral_inverse(&view) == .REFUSED_CORRUPTION, "a changed channel inverts cleanly")
			copy(keep, original)
			view, _, _ = wv.spectral_forward(keep, d, s.m)
		}
		// Weighted channels: weights over 2^3, compared against the definition.
		weights := make([]i64, rows)
		for &v in weights { v = rng_range(&rng, -9, 9) }
		left, fst := wv.spectral_filter(&view, weights, 3, w.out)
		ok := fst == (.CERTIFIED_EXACT if left == 0 else .EXACT_DYADIC)
		for j in 0 ..< d {
			sum := i64(0)
			for v, delta in weights { sum += v * keep[delta * d + j] }
			ok &&= w.out[j] << (s.m + 3 - left) == sum
		}
		check(r, 10, ok, "channel weights, trial %d", t)
		check(r, 9, wv.spectral_inverse(&view) == .CERTIFIED_EXACT && slice.equal(keep, original), "inverse, trial %d", t)
	}
	fact(r, 8, "channels_checked_two_ways", channels)

	// Energy in the zero channel alone proves nothing about the operator.
	o := new(Dense_Op)
	o^ = {a = make([]i32, 16), d = 4, epoch = 5}
	o.a[0 * 4 + 3] = 7 // block 3 reaches block 0, but this input leaves block 3 empty
	o.a[0] = 1
	op := dense_operator(o)
	x := []i64{2, 0, 0, 0}
	w := desk(4)
	keep := make([]i64, 16)
	wv.partition_even(p, 4, 1)
	wv.labels_make(s, .STANDARD, 4)
	stream, _ := pinch(&op, p, s, x, w, keep)
	view, _, _ := wv.spectral_forward(keep, 4, 2)
	off := u128(0)
	for delta in 1 ..< 4 { off += wv.energy(wv.channel(&view, delta)) }
	check(r, 11, wv.parseval_holds(&view, stream.energy) && off == 0, "the unexcited edge shows energy")
	fact(r, 11, "unexcited_interference_energy", off)
}

gate_numbers :: proc(r: ^Report, seed: u64) {
	rng := Rng{seed}
	p, s := new(wv.Wv_Partition), new(wv.Wv_Label_Schedule)
	// floor(A x / 4) is not linear: averages may need a denominator, and none of it may be lost.
	dyadic, whole := 0, 0
	for t in 0 ..< 60 {
		k := 2 + rng_below(&rng, 7)
		o := new(Dense_Op)
		o^ = {kind = .HALVED, a = random_matrix(&rng, k * 2, 5), d = k * 2, epoch = 5}
		op := dense_operator(o)
		x := random_vector(&rng, k * 2, 9)
		w := desk(k * 2)
		wv.partition_even(p, k, 2)
		wv.labels_make(s, .STANDARD, k)
		keep := make([]i64, k * 2 << s.m)
		st, rec := pinch(&op, p, s, x, w, keep)
		ok := rec.status == .PARTIAL_SHIELD
		odd := i64(0)
		for v, j in w.acc {
			sum := i64(0)
			for z in 0 ..< 1 << s.m { sum += keep[z * k * 2 + j] }
			ok &&= v << (s.m - uint(rec.shift)) == sum
			odd |= v
		}
		check(r, 10, ok && (rec.shift == 0 || odd & 1 == 1), "dyadic average, trial %d", t)
		dyadic += int(rec.shift != 0)
		whole += int(rec.shift == 0)
		case_pinch(r, o, p, s, x, &rec, w.acc)
		case_close(r)
		thread: wv.Wv_Thread
		wv.stream_begin(&st, &op, p, s, x, w.acc, w.sx, w.y, nil, 0)
		wv.stream_run(&st, max(u32))
		rec2 := wv.stream_finish(&st, false, &thread)
		check(r, 10, rec2.status == (.PARTIAL_SHIELD if rec.shift == 0 else .REFUSED_UNSUPPORTED), "a consumer of whole numbers was given %v", rec2.status)
		op.contract.caps += {.LINEAR}
		_, rec = pinch(&op, p, s, x, w)
		check(r, 10, rec.shift == 0 || rec.status == .REFUSED_OPERATOR_CONTRACT, "a remainder does not expose a false promise of linearity")
	}
	check(r, 10, dyadic > 0, "no trial needed a denominator")
	fact(r, 10, "averages_with_a_denominator", dyadic)
	fact(r, 10, "averages_without", whole)
	n := []i64{-6, 4, 0, -2}
	check(r, 10, wv.normalize(n, 3) == 2 && slice.equal(n, []i64{-3, 2, 0, -1}), "normalize loses a bit")
	n = []i64{-8, 24}
	check(r, 10, wv.normalize(n, 3) == 0 && slice.equal(n, []i64{-1, 3}), "normalize whole numbers")
	n = []i64{0, 0}
	check(r, 10, wv.normalize(n, 5) == 0, "normalize zero")

	G :: 12
	least := min(i64)
	check(r, G, wv.bits_of(0) == 0 && wv.bits_of(-1) == 1 && wv.bits_of(255) == 8 && wv.bits_of(-256) == 9 && wv.bits_of(least) == 64, "bits_of")
	for _ in 0 ..< 2000 {
		x := [3]i64{}
		most := uint(0)
		for &v in x {
			v = i64(rng_next(&rng)) >> uint(rng_below(&rng, 64))
			if rng_below(&rng, 3) == 0 { v = -(i64(1) << uint(rng_below(&rng, 63))) }
			most = max(most, wv.bits_of(v))
		}
		check(r, G, wv.bits_of_all(x[:]) == most, "bits_of_all(%v)", x)
	}
	check(r, G, wv.bits_of_all({least, 1}) == 64, "the most negative number passes")
	o := new(Dense_Op)
	o^ = {a = []i32{1, 0, 0, 1}, d = 2, epoch = 5}
	op := dense_operator(o)
	op.contract.in_bits = wv.MAX_BITS
	wv.partition_even(p, 2, 1)
	wv.labels_make(s, .STANDARD, 2)
	w := desk(2)
	check(r, G, wv.admit(&op, p, {least, 0}) == .REFUSED_OVERFLOW, "the most negative number is admitted")
	op.contract.in_bits = 64
	check(r, G, wv.admit(&op, p, {1, 0}) == .REFUSED_OVERFLOW, "a 64-bit input range is admitted")
	op.contract.in_bits, op.contract.out_bits = 20, wv.MAX_BITS
	_, rec := pinch(&op, p, s, {1, 2}, w)
	check(r, G, rec.status == .REFUSED_OVERFLOW && rec.calls == 0, "sums past the range are admitted")
	op.contract.out_bits = wv.MAX_BITS - 1
	big := i64(1) << (wv.MAX_BITS - 1) - 1
	op.contract.in_bits = wv.MAX_BITS - 1
	keep := make([]i64, 4)
	st, rec3 := pinch(&op, p, s, {big, -big}, w, keep)
	check(r, G, rec3.status == .CERTIFIED_EXACT && w.acc[0] == big && w.acc[1] == -big, "the largest admitted numbers")
	view, _, vst := wv.spectral_forward(keep, 2, 1)
	check(r, G, vst == .CERTIFIED_EXACT && wv.parseval_holds(&view, st.energy), "energy of the largest admitted numbers")
	op.contract.out_bits = 3
	_, rec = pinch(&op, p, s, {100, 1}, w)
	check(r, G, rec.status == .REFUSED_OVERFLOW && rec.calls == 1, "an answer outside the promised range is used")
	high := []i64{1 << (wv.MAX_BITS - 1), 0, 0, 0}
	_, _, vst = wv.spectral_forward(high, 1, 2)
	check(r, G, vst == .REFUSED_OVERFLOW && high[0] == 1 << (wv.MAX_BITS - 1), "a butterfly may overflow")
	full := make([]i64, wv.MAX_DIM)
	for &v in full { v = i64(1) << wv.MAX_BITS - 1 }
	each := u128(1 << wv.MAX_BITS - 1) * u128(1 << wv.MAX_BITS - 1)
	check(r, G, wv.energy(full) == each * u128(wv.MAX_DIM), "energy at the largest size")
	for &v in full { v = -(1 << 26 - 1) }
	check(r, G, wv.energy(full) == u128(1 << 26 - 1) * u128(1 << 26 - 1) * u128(wv.MAX_DIM), "energy at the edge of the short path")
	for width in uint(1) ..= wv.MAX_BITS { // both ways of squaring, on either side of the switch
		v := random_vector(&rng, 9, 1000)
		want := u128(0)
		for &q in v {
			q = i64(rng_next(&rng) >> (64 - width)) * (1 - 2 * i64(rng_below(&rng, 2)))
			want += u128(i128(q) * i128(q))
		}
		check(r, G, wv.energy(v) == want, "energy of numbers of %d bits", width)
	}
	for _ in 0 ..< 2000 {
		down := rng_range(&rng, 1, 5000)
		up, v := rng_range(&rng, 0, 5000), rng_range(&rng, -90000, 90000)
		q, ok := wv.scale_exact(v, up, down)
		n := v * up
		check(r, G, ok == (n % down == 0) && (!ok || q == n / down), "scale_exact(%d, %d, %d)", v, up, down)
	}
	_, ok := wv.scale_exact(5, 1, 0)
	check(r, G, !ok, "scaling by a gain of zero")
}
