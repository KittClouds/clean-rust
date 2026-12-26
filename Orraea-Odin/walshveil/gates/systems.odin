package walshveil_gates

import cold "../cold"
import wv "../src"
import "core:fmt"
import "core:mem"
import "core:slice"

everyone :: proc(k: int) -> (all: wv.Block_Set) {
	for i in 0 ..< k { wv.set_put(&all, i) }
	return
}

holo_frames :: proc(s: ^wv.Wv_Label_Schedule, items: []i64, dim: int, present: wv.Block_Set) -> []i64 {
	f := make([]i64, dim << s.m)
	for z in 0 ..< 1 << s.m { wv.holo_frame(s, items, dim, present, u32(z), f[z * dim:][:dim]) }
	return f
}

gate_holo :: proc(r: ^Report, seed: u64, old: ^Inherited) {
	rng := Rng{seed}
	s := new(wv.Wv_Label_Schedule)
	// Inherited: 16 one-sign items of 128.
	wv.labels_make(s, .STANDARD, 16)
	frames := holo_frames(s, old.items, 128, everyone(16))
	view, st := wv.holo_unpack(s, frames, 128, true)
	wrong, bundle_wrong := 0, 0
	for v, i in old.items { wrong += int(view.numerators[i] != v) }
	for j in 0 ..< 128 {
		sum := i64(0)
		for i in 0 ..< 16 { sum += old.items[i * 128 + j] }
		for i in 0 ..< 16 { bundle_wrong += int((1 if sum >= 0 else -1) != old.items[i * 128 + j]) }
	}
	check(r, 23, st == .CERTIFIED_EXACT && wrong == 0 && bundle_wrong == 822, "inherited: %d and %d wrong bits", wrong, bundle_wrong)
	fact(r, 23, "inherited_wrong_bits_of_2048", wrong)
	fact(r, 23, "inherited_uncoded_bundle_wrong_bits", bundle_wrong)

	for t in 0 ..< 100 {
		k, d := KS[t % 11], 1 + rng_below(&rng, 24)
		families := [3]wv.Wv_Label_Family{.STANDARD, .NONZERO, .ODD_PARITY}
		wv.labels_make(s, families[t % 3], k)
		amplitudes := [4]int{1, 7, 1000, 1 << 30}
		items := make([]i64, k * d)
		for i in 0 ..< k { for &v in items[i * d:][:d] { v = rng_range(&rng, -amplitudes[(i + t) % 4], amplitudes[(i + t) % 4]) } }
		present := everyone(k)
		if t % 4 == 1 { for i in 0 ..< k { if rng_below(&rng, 3) != 0 { present[i >> 6] &= ~(u64(1) << uint(i & 63)) } } }
		if t % 20 == 3 { present = {} }
		check(r, 23, wv.holo_admit(s, items, d, 32) == .CERTIFIED_EXACT, "admission, trial %d", t)
		frames = holo_frames(s, items, d, present)
		sent := slice.clone(frames)
		out := make([]i64, d)
		ok := true
		for i in 0 ..< k {
			left, pst := wv.holo_pick(s, frames, d, i, true, out)
			ok &&= left == 0 && pst == .CERTIFIED_EXACT
			for v, j in out { ok &&= v == (items[i * d + j] if wv.set_has(present, i) else 0) }
		}
		check(r, 23, ok, "single items, trial %d", t)
		view, st = wv.holo_unpack(s, frames, d, t % 2 == 0)
		ok = st == (.CERTIFIED_EXACT if t % 2 == 0 else .CERTIFIED_CONDITIONAL)
		for i in 0 ..< k { for v, j in wv.channel(&view, int(s.label[i])) { ok &&= v == (items[i * d + j] if wv.set_has(present, i) else 0) } }
		check(r, 23, ok, "all items, trial %d", t)
		if t < 22 && k <= 16 {
			case_open(r, "holo")
			case_put(r, "m", int(s.m))
			case_put(r, "dim", d)
			case_list(r, "label", s.label[:k])
			shown := slice.clone(items)
			for i in 0 ..< k { if !wv.set_has(present, i) { for &v in shown[i * d:][:d] { v = 0 } } }
			case_list(r, "items", shown)
			case_list(r, "frames", sent)
			case_close(r)
		}
		// One wrong number in one frame: caught when a row belongs to nobody, or when it no longer divides evenly.
		copy(frames, sent)
		frames[rng_below(&rng, len(frames))] += 1
		if s.m > 0 {
			_, st = wv.holo_unpack(s, frames, d, false)
			check(r, 23, st == .REFUSED_CORRUPTION, "a changed frame unpacks cleanly, trial %d", t)
		}
	}

	// Damage that still divides evenly shows only in the rows that belong to nobody.
	wv.labels_make(s, .STANDARD, 5)
	spare := make([]i64, 5 * 6)
	for &v in spare { v = rng_range(&rng, -9, 9) }
	frames = holo_frames(s, spare, 6, everyone(5))
	frames[8] += 8
	_, st = wv.holo_unpack(s, frames, 6, false)
	check(r, 23, st == .REFUSED_CORRUPTION, "a change by 2^m passes although three rows are spare")

	G :: 24
	twin := []u16{0, 1, 1, 2}
	wv.labels_from(s, .CUSTOM, twin, 2)
	items := []i64{5, 7, 9, 11}
	check(r, G, wv.holo_admit(s, items, 1, 8) == .UNRESOLVED_ALIAS, "repeated labels are admitted")
	out := make([]i64, 1)
	frames = holo_frames(s, items, 1, everyone(4))
	wv.holo_pick(s, frames, 1, 1, false, out)
	check(r, G, out[0] == 16, "two items on one label give %d, not their sum", out[0])
	wv.labels_make(s, .STANDARD, 4)
	check(r, G, wv.holo_admit(s, items, 1, 3) == .REFUSED_OVERFLOW, "items larger than promised are admitted")

	// A clipped or coarsened frame. Any damage that is a multiple of 2^m everywhere passes when all rows are in use.
	k, d := 16, 64
	wv.labels_make(s, .STANDARD, k)
	big := make([]i64, k * d)
	for &v in big { v = 1 - 2 * i64(rng_below(&rng, 2)) }
	noticed_clip, noticed_coarse, silent := 0, 0, 0
	for t in 0 ..< 40 {
		for &v in big { v = 1 - 2 * i64(rng_below(&rng, 2)) }
		clean := holo_frames(s, big, d, everyone(k))
		clip, coarse := slice.clone(clean), slice.clone(clean)
		for &v in clip { v = clamp(v, -7, 7) }
		for &v in coarse { v = v >> 2 << 2 }
		for damaged, which in ([2][]i64{clip, coarse}) {
			changed := !slice.equal(damaged, clean)
			view, st = wv.holo_unpack(s, damaged, d, false)
			ok := true
			if st == .CERTIFIED_CONDITIONAL { for v, i in big { ok &&= view.numerators[i] == v } } else {
				if which == 0 { noticed_clip += 1 } else { noticed_coarse += 1 }
			}
			silent += int(changed && st == .CERTIFIED_CONDITIONAL && !ok)
			check(r, G, st != .CERTIFIED_EXACT, "damaged frames are certified exact")
		}
		_ = t
	}
	fact(r, G, "clipped_noticed_of_40", noticed_clip)
	fact(r, G, "coarsened_noticed_of_40", noticed_coarse)
	fact(r, G, "damage_unnoticed_and_only_conditional", silent)
	check(r, G, noticed_clip + noticed_coarse > 0, "neither clipping nor coarsening is ever noticed")
	clean := holo_frames(s, big, d, everyone(k))
	clean[3] += 16 // every one of the 16 rows moves by a whole number
	view, st = wv.holo_unpack(s, clean, d, false)
	check(r, G, st == .CERTIFIED_CONDITIONAL && view.numerators[3] == big[3] + 1, "a change of 16 in a full code should pass unnoticed")

	// Storage in bits for k one-sign items of length d: coding never saves space.
	costs := make([dynamic]int)
	for n in KS {
		m := int(wv.next_log(n))
		raw, coded, slots := n * d, (d << uint(m)) * (int(wv.next_log(n + 1)) + 1), n * d
		append(&costs, n, raw, coded, slots)
		check(r, G, coded > raw, "coded frames for %d items take less room than the items", n)
	}
	fact(r, G, "bits_k_raw_coded_timeslots", costs[:])

	// Few live items: solving for the live ones needs no more frames than there are labels, and no fewer here.
	wv.labels_make(s, .STANDARD, 64)
	fact(r, G, "frames_for_64_labels_even_with_one_live_item", 1 << s.m)
}

gate_select :: proc(r: ^Report, seed: u64) {
	G :: 25
	rng := Rng{seed}
	p, s := new(wv.Wv_Partition), new(wv.Wv_Label_Schedule)
	for t in 0 ..< 40 {
		k, b := KS[2 + t % 7], 1 + rng_below(&rng, 5)
		d := k * b
		o := new(Dense_Op)
		o^ = {a = random_matrix(&rng, d, 8), d = d, epoch = 5}
		op := dense_operator(o)
		x := random_vector(&rng, d, 9)
		w := desk(d)
		wv.partition_even(p, k, b)
		wv.labels_make(s, .STANDARD, k)
		keep := make([]i64, d << s.m)
		pinch(&op, p, s, x, w, keep)
		view, _, _ := wv.spectral_forward(keep, d, s.m)
		n := 1 + rng_below(&rng, 5)
		deltas := make([]u16, n)
		for &v in deltas { v = u16(rng_below(&rng, 1 << s.m)) }
		out := make([]i64, d * n)
		st: wv.Wv_Stream
		wv.stream_begin(&st, &op, p, s, x, w.acc, w.sx, w.y, nil, 0)
		check(r, G, wv.prism_select(&st, deltas, w.row, out) == .UNSET, "selected channels refused")
		ok := true
		for delta, i in deltas { ok &&= slice.equal(out[i * d:][:d], wv.channel(&view, int(delta))) }
		check(r, G, ok && slice.equal(w.acc, wv.channel(&view, 0)), "selected channels, trial %d", t)
		low := uint(rng_below(&rng, int(s.m) + 1))
		out = make([]i64, d << low)
		wv.stream_begin(&st, &op, p, s, x, w.acc, w.sx, w.y, nil, 0)
		part, status := wv.prism_fold(&st, low, w.row, out)
		check(r, G, status == .UNSET && slice.equal(part.numerators, view.numerators[:d << low]), "first 2^%d channels, trial %d", low, t)
		if low != s.m { check(r, G, wv.spectral_inverse(&part) == .REFUSED_UNSUPPORTED, "an incomplete spectrum is inverted") }
	}
	// Channels an interference graph can reach: the rest must be empty.
	g := king_graph(4)
	o := new(Sparse_Op)
	o^ = {edges = graph_edges(&rng, &g, 2), width = 2, d = 32, epoch = 5}
	op := sparse_operator(o)
	wv.partition_even(p, 16, 2)
	wv.labels_make(s, .STANDARD, 16)
	reach := make([]u16, 16)
	n, ok := wv.support_channels(&g, s, reach)
	w := desk(32)
	keep := make([]i64, 32 * 16)
	pinch(&op, p, s, random_vector(&rng, 32, 9), w, keep)
	view, _, _ := wv.spectral_forward(keep, 32, 4)
	for delta in 0 ..< 16 {
		live := slice.contains(reach[:n], u16(delta))
		check(r, G, ok && (live || wv.energy(wv.channel(&view, delta)) == 0), "channel %d should be empty", delta)
	}
	fact(r, G, "channels_reached_by_4x4_kings_graph_of_16", n)
	fact(r, G, "rows_held_zero_channel_select3_full16", "[1, 4, 16]")
}

gate_frames :: proc(r: ^Report, seed: u64) {
	G :: 26
	rng := Rng{seed}
	d, m := 6, uint(4)
	rows := random_vector(&rng, d << m, 500)
	id := wv.Wv_Epoch_Slot{op_epoch = 9, input_digest = 11, sched_digest = 13, contract_digest = 17, arithmetic = wv.ARITH_I64}
	store := make([]i64, d << m)
	set := wv.Frame_Set{want = 16}
	order := [16]int{}
	for &v, i in order { v = i }
	for i := 15; i > 0; i -= 1 { j := rng_below(&rng, i + 1); order[i], order[j] = order[j], order[i] }
	for z, at in order {
		row := rows[z * d:][:d]
		f := wv.frame_seal(&id, u32(z), row)
		if at == 7 { // the eighth is lost at first
			first, n := wv.frame_missing(&set)
			check(r, G, n == 9 && first < 16, "missing frames are counted as %d", n)
			continue
		}
		check(r, G, wv.frame_accept(&set, &id, &f, row, store) == .CERTIFIED_EXACT, "frame %d refused", z)
		check(r, G, wv.frame_accept(&set, &id, &f, row, store) == .CERTIFIED_EXACT, "the same frame again is refused")
		// every byte of the identity and the payload is covered
		for b in 0 ..< 56 {
			bad := f
			(cast([^]u8)&bad)[b] ~= 0x10
			check(r, G, wv.frame_accept(&set, &id, &bad, row, store) == .REFUSED_CORRUPTION, "identity byte %d", b)
		}
		hurt := slice.clone(row)
		hurt[rng_below(&rng, d)] ~= 1
		check(r, G, wv.frame_accept(&set, &id, &f, hurt, store) == .REFUSED_CORRUPTION, "a changed payload is accepted")
		conflict := wv.frame_seal(&id, u32(z), hurt)
		check(r, G, wv.frame_accept(&set, &id, &conflict, hurt, store) == .REFUSED_CORRUPTION, "a conflicting copy is accepted")
	}
	first, n := wv.frame_missing(&set)
	check(r, G, n == 1 && int(first) == order[7] && set.duplicates == 30, "one frame should be missing")
	row := rows[int(first) * d:][:d]
	f := wv.frame_seal(&id, first, row)
	wv.frame_accept(&set, &id, &f, row, store) // sent once more
	_, n = wv.frame_missing(&set)
	check(r, G, n == 0 && slice.equal(store, rows), "sending the missing frame again")
	old_id := id
	old_id.op_epoch -= 1
	f = wv.frame_seal(&old_id, 3, row)
	check(r, G, wv.frame_accept(&set, &id, &f, row, store) == .REFUSED_EPOCH_MISMATCH, "a frame of an older epoch is accepted")
	f = wv.frame_seal(&id, 16, row)
	check(r, G, wv.frame_accept(&set, &id, &f, row, store) == .REFUSED_CAPACITY, "a probe outside the schedule is accepted")

	// Repair needs channels known to be empty. Odd labels on 8 items leave 8 of 16 rows empty.
	s := new(wv.Wv_Label_Schedule)
	wv.labels_make(s, .ODD_PARITY, 8)
	items := random_vector(&rng, 8 * d, 90)
	good := holo_frames(s, items, d, everyone(8))
	empty: [dynamic]u16
	for e in 0 ..< 16 { if !slice.contains(s.label[:8], u16(e)) { append(&empty, u16(e)) } }
	repaired, ambiguous := 0, 0
	for z in 0 ..< 16 {
		test := slice.clone(good)
		for &v in test[z * d:][:d] { v = 999 }
		check(r, G, wv.recover_lost_row(test, d, m, u32(z), empty[:]) == .CERTIFIED_EXACT && slice.equal(test, good), "lost row %d", z)
		copy(test, good)
		check(r, G, wv.recover_lost_row(test, d, m, u32(z), empty[:1]) == .CERTIFIED_CONDITIONAL && slice.equal(test, good), "lost row %d with one spare channel", z)
		check(r, G, wv.recover_lost_row(test, d, m, u32(z), nil) == .REFUSED_UNSUPPORTED, "recovery without spare channels")
		copy(test, good)
		test[z * d + 2] += 77
		row_found, st := wv.repair_one_row(test, d, m, empty[:])
		// The empty labels here differ by even-weight labels only, so row z and its partner look alike.
		if st == .CERTIFIED_CONDITIONAL { repaired += int(row_found == z && slice.equal(test, good)) }
		ambiguous += int(st == .UNRESOLVED_ALIAS)
		check(r, G, st == .UNRESOLVED_ALIAS || (row_found == z && slice.equal(test, good)), "repair of row %d gave %v", z, st)
	}
	fact(r, G, "odd_labels_8_items_repaired", repaired)
	fact(r, G, "odd_labels_8_items_ambiguous", ambiguous)
	// Standard labels for 5 items leave rows 5, 6 and 7 empty plus, with one more bit, 8 to 15.
	five := []u16{0, 1, 2, 3, 4}
	wv.labels_from(s, .CUSTOM, five, 4)
	good = holo_frames(s, items[:5 * d], d, everyone(5))
	clear(&empty)
	for e in 5 ..< 16 { append(&empty, u16(e)) }
	repaired = 0
	for z in 0 ..< 16 {
		test := slice.clone(good)
		test[z * d + 1] -= 5
		test[z * d + 4] += 12
		row_found, st := wv.repair_one_row(test, d, m, empty[:])
		repaired += int(st == .CERTIFIED_CONDITIONAL && row_found == z && slice.equal(test, good))
	}
	check(r, G, repaired == 16, "spare labels repair %d of 16 rows", repaired)
	fact(r, G, "spare_labels_5_items_repaired_of_16", repaired)
	row_found, st := wv.repair_one_row(good, d, m, empty[:])
	check(r, G, row_found == -1 && st == .CERTIFIED_EXACT, "undamaged rows are changed")

	// What these checks cannot see: a forger who adds a whole coded item, or who seals the changed frame again.
	forged := slice.clone(good)
	for z in 0 ..< 16 { forged[z * d] += 3 * wv.walsh_sign(2, u32(z)) }
	row_found, st = wv.repair_one_row(forged, d, m, empty[:])
	check(r, G, row_found == -1 && st == .CERTIFIED_EXACT, "an added coded item should look clean")
	fresh := wv.Frame_Set{want = 16}
	f = wv.frame_seal(&id, 0, forged[:d])
	check(r, G, wv.frame_accept(&fresh, &id, &f, forged[:d], store) == .CERTIFIED_EXACT, "a resealed forgery should pass: the digest has no key")
	fact(r, G, "forgeries_that_pass_by_design", 2)
}

gate_epoch :: proc(r: ^Report, seed: u64) {
	G :: 27
	rng := Rng{seed}
	p, s := new(wv.Wv_Partition), new(wv.Wv_Label_Schedule)
	wv.partition_even(p, 8, 2)
	wv.labels_make(s, .STANDARD, 8)
	x := random_vector(&rng, 16, 9)
	x[0] = 3
	w := desk(16)
	thread: wv.Wv_Thread
	st: wv.Wv_Stream
	silent_caught, silent_certified := 0, 0
	for at in 1 ..= 8 {
		o := new(Dense_Op)
		o^ = {a = random_matrix(&rng, 16, 8), d = 16, epoch = 5, change_at = at}
		o.a[0] = 8
		op := dense_operator(o)
		_, rec := pinch(&op, p, s, x, w)
		check(r, G, rec.status == .REFUSED_EPOCH_MISMATCH && int(rec.calls) == at, "a change at call %d gave %v", at, rec.status)

		// A change the operator keeps quiet about. Asking probe 0 again exposes it, unless it came before the first answer.
		o.calls, o.epoch, o.silent = 0, 5, true
		o.change_at = at
		wv.stream_begin(&st, &op, p, s, x, w.acc, w.sx, w.y, nil, 0)
		wv.stream_run(&st, max(u32))
		wv.stream_reprobe(&st)
		rec = wv.stream_finish(&st, true, &thread)
		if at == 1 {
			check(r, G, rec.status == .CERTIFIED_EXACT, "a change before the first answer changes nothing")
		} else {
			silent_caught += int(rec.status == .REFUSED_EPOCH_MISMATCH)
		}
		o.calls, o.change_at = 0, at
		_, rec = pinch(&op, p, s, x, w)
		silent_certified += int(at > 1 && rec.status == .CERTIFIED_EXACT)
	}
	check(r, G, silent_caught == 7, "asking again caught %d of 7 silent changes", silent_caught)
	fact(r, G, "silent_changes_caught_by_asking_again_of_7", silent_caught)
	fact(r, G, "silent_changes_certified_without_asking_again_of_7", silent_certified)

	o := new(Dense_Op)
	o^ = {a = random_matrix(&rng, 16, 8), d = 16, epoch = 5, stateful = true}
	op := dense_operator(o)
	want := make([]i64, 16)
	wv.direct_mask(o.a, p, x, want)
	_, rec := pinch(&op, p, s, x, w)
	check(r, G, rec.status == .CERTIFIED_EXACT && slice.equal(w.acc, want), "a counter that is reset before every call gave %v", rec.status)
	op.contract.caps -= {.RESETTABLE}
	_, rec = pinch(&op, p, s, x, w)
	check(r, G, rec.status == .REFUSED_OPERATOR_CONTRACT && rec.calls == 0, "a stateful operator is admitted")
	op.contract.caps += {.STATELESS} // the false promise: the counter now drifts from call to call
	wv.stream_begin(&st, &op, p, s, x, w.acc, w.sx, w.y, nil, 0)
	wv.stream_run(&st, max(u32))
	wv.stream_reprobe(&st)
	check(r, G, st.status == .REFUSED_EPOCH_MISMATCH, "a drifting counter survives asking again")

	// Unfinished work is never certified, and a stopped schedule can go on.
	o.stateful = false
	wv.stream_begin(&st, &op, p, s, x, w.acc, w.sx, w.y, nil, 0)
	wv.stream_run(&st, 5)
	rec = wv.stream_finish(&st, true, &thread)
	check(r, G, rec.status == .UNRESOLVED_AUDIT && rec.flags & wv.FLAG_COMPLETE == 0, "an unfinished schedule gave %v", rec.status)
	wv.stream_run(&st, max(u32))
	rec = wv.stream_finish(&st, true, &thread)
	check(r, G, rec.status == .CERTIFIED_EXACT && slice.equal(w.acc, want), "the continued schedule gave %v", rec.status)
	check(r, G, wv.stream_begin(&st, &op, p, s, x, w.acc, w.sx, w.y, nil, 7) == .REFUSED_BUDGET, "a schedule larger than its budget starts")

	// Receipts chain: changing any word of any receipt breaks the chain.
	chain: [3]wv.Wv_Receipt_64
	thread = {}
	for &c in chain { c = wv.Wv_Receipt_64{status = .CERTIFIED_EXACT, calls = 4}; wv.receipt_seal(&thread, &c) }
	for word in 0 ..< 64 {
		bad := chain[1]
		(cast([^]u8)&bad)[word] ~= 1
		check(r, G, wv.receipt_root(chain[0].root, &bad) != bad.root, "receipt byte %d is not covered", word)
	}
	check(r, G, wv.receipt_root(chain[1].root, &chain[2]) == chain[2].root, "the chain does not verify")
	blank: wv.Wv_Receipt_64
	check(r, G, blank.status == .UNSET, "an empty receipt says something")
	for c in chain {
		words := transmute([8]u64)c
		case_open(r, "receipt")
		case_list(r, "words_signed", (transmute([]i64)words[:])[:8])
		case_close(r)
	}
}

random_request :: proc(rng: ^Rng) -> (q: wv.Wv_Request) {
	caps := [6]wv.Wv_Caps{{.LINEAR, .STATELESS, .ZEROED_BLOCKS_OK}, {.LINEAR, .STATELESS}, {.SIGN_INVARIANT_GAIN, .STATELESS}, {.SIGN_INVARIANT_GAIN, .STATELESS, .GAIN_READABLE, .ZEROED_BLOCKS_OK}, {.STATELESS, .POLYNOMIAL}, {.LINEAR}}
	costs := [4]u64{0, 100_000, 10_000_000, 1_000_000_000}
	q.contract = {dim = u32(1 + rng_below(rng, 2048)), caps = caps[rng_below(rng, 6)], call_cost_ps = costs[rng_below(rng, 4)], domain = wv.Wv_Domain(rng_below(rng, 3)), in_bits = 20, out_bits = u8(30 + rng_below(rng, 27))}
	q.blocks = 1 + rng_below(rng, 256)
	q.colors = rng_below(rng, 9)
	q.channels = 1 if rng_below(rng, 2) == 0 else 1 + rng_below(rng, 64)
	q.spectrum_log = wv.next_log(q.blocks)
	q.shield = rng_below(rng, 7) if rng_below(rng, 4) == 0 else 0
	q.coded_items = rng_below(rng, 8) == 0
	q.matrix_known = rng_below(rng, 3) == 0
	q.want_audit = rng_below(rng, 2) == 0
	q.memory_bytes = u64(1) << uint(14 + rng_below(rng, 14))
	q.max_calls = u64(1) << uint(rng_below(rng, 15))
	q.epoch_stable = rng_below(rng, 8) != 0
	q.reprobe = rng_below(rng, 2) == 0
	return
}

workspace :: proc(d, k: int) -> ^wv.Wv_Workspace {
	w := new(wv.Wv_Workspace)
	w.out, w.sx, w.y, w.shadow = make([]i64, d), make([]i64, d), make([]i64, d), make([]i64, d)
	w.rows = make([]i64, d * int(wv.next_log(k)))
	return w
}

gate_rent :: proc(r: ^Report, seed: u64) {
	G :: 28
	rng := Rng{seed}
	rent := wv.RENT_DEFAULT
	chosen: [wv.Wv_Route]int
	for t in 0 ..< 4000 {
		q := random_request(&rng)
		tried: bit_set[wv.Wv_Route]
		for step := 0; ; step += 1 {
			c := wv.rent_choose(&rent, &q, tried)
			if step == 0 {
				chosen[c.route] += 1
				if t < 600 {
					case_open(r, "rent")
					case_list(r, "q", []u64{u64(q.contract.dim), u64(transmute(u8)q.contract.caps), u64(q.contract.domain), q.contract.call_cost_ps, u64(q.contract.out_bits), u64(q.blocks), u64(q.colors), u64(q.channels), u64(q.spectrum_log), u64(q.shield), u64(q.coded_items), u64(q.matrix_known), u64(q.want_audit), q.memory_bytes, q.max_calls, u64(q.epoch_stable), u64(q.reprobe)})
					case_put(r, "route", int(c.route))
					case_put(r, "cost", c.cost)
					case_put(r, "calls", c.calls)
					case_close(r)
				}
			}
			if c.route == .REFUSE {
				check(r, G, c.why != .CERTIFIED_EXACT && c.why != .UNSET && step < len(wv.Wv_Route), "a refusal without a reason, trial %d", t)
				break
			}
			check(r, G, c.route not_in tried && c.calls <= q.max_calls && c.memory <= q.memory_bytes, "an illegal choice %v, trial %d", c.route, t)
			linear := .LINEAR in q.contract.caps || .SIGN_INVARIANT_GAIN in q.contract.caps
			#partial switch c.route {
			case .DIRECT_ISOLATE:
				check(r, G, .LINEAR in q.contract.caps && q.contract.domain != .BIPOLAR, "isolation where it is not allowed")
			case .CODING_SHIELD, .HOLO_DEMUX:
			case:
				check(r, G, linear && q.shield == 0, "%v for an operator with no block projection", c.route)
			}
			tried += {c.route}
		}
	}
	for n, route in chosen { fact(r, G, fmt.tprint(route), n) }
	for n, route in chosen { check(r, G, n != 0 || route == .PAIRED_SIGN, "%v is never the cheapest", route) }

	// Carried out: every route that can win gives the same exact answer, and refusals leave zeros.
	p, thread := new(wv.Wv_Partition), new(wv.Wv_Thread)
	g := king_graph(8)
	c, s := new(wv.Wv_Coloring), new(wv.Wv_Label_Schedule)
	wv.graph_color(&g, .DSATUR, c)
	wv.schedule_from_coloring(&g, c, s)
	wv.partition_even(p, 64, 4)
	x := random_vector(&rng, 256, 9)
	for &v in x { if v == 0 { v = 2 } }
	o := new(Sparse_Op)
	o^ = {edges = graph_edges(&rng, &g, 4), width = 4, d = 256, epoch = 5}
	op := sparse_operator(o)
	op.contract.call_cost_ps = 2_000_000
	w := workspace(256, 64)
	truth := diagonal_truth(o.edges, 4, 256, x)
	q := wv.Wv_Request{channels = 1, memory_bytes = 1 << 20, max_calls = 1000, epoch_stable = true}
	expect :: proc(r: ^Report, w: ^wv.Wv_Workspace, rec: wv.Wv_Receipt_64, truth: []i64, route: wv.Wv_Route, status: wv.Wv_Status, calls: u32, what: string) {
		check(r, G, rec.route == route && rec.status == status && rec.calls == calls && slice.equal(w.out, truth), "%s: %v %v with %d calls", what, rec.route, rec.status, rec.calls)
	}
	zeros := make([]i64, 256)
	expect(r, w, wv.project_blocks(&rent, &q, &op, p, nil, s, x, w, thread), truth, .CHROMATIC, .CERTIFIED_CONDITIONAL, 4, "coloured")
	q.reprobe = true
	expect(r, w, wv.project_blocks(&rent, &q, &op, p, nil, s, x, w, thread), truth, .CHROMATIC, .CERTIFIED_CONDITIONAL, 5, "coloured, asked again")
	q.reprobe = false
	expect(r, w, wv.project_blocks(&rent, &q, &op, p, nil, nil, x, w, thread), truth, .DIRECT_ISOLATE, .CERTIFIED_EXACT, 64, "no graph")
	op.contract.caps -= {.ZEROED_BLOCKS_OK}
	expect(r, w, wv.project_blocks(&rent, &q, &op, p, nil, nil, x, w, thread), truth, .STREAM_PINCH, .CERTIFIED_EXACT, 64, "zeroed blocks not allowed")
	q.want_audit = true
	expect(r, w, wv.project_blocks(&rent, &q, &op, p, nil, s, x, w, thread), truth, .AUDITED_CHROMATIC, .CERTIFIED_CONDITIONAL, 28, "audited")
	i, j := same_color_pair(&rng, s)
	o.extra = {random_block(&rng, i, j, 4, 6)}
	expect(r, w, wv.project_blocks(&rent, &q, &op, p, nil, s, x, w, thread), truth, .STREAM_PINCH, .CERTIFIED_EXACT, 28 + 64, "undeclared edge found, injective fallback")
	fact(r, G, "calls_when_the_audit_fails_and_falls_back", 92)
	q.max_calls = 80
	expect(r, w, wv.project_blocks(&rent, &q, &op, p, nil, s, x, w, thread), zeros, .REFUSE, .REFUSED_BUDGET, 28, "undeclared edge found, no budget left")
	q.max_calls = 3
	expect(r, w, wv.project_blocks(&rent, &q, &op, p, nil, s, x, w, thread), zeros, .REFUSE, .REFUSED_BUDGET, 0, "no budget at all")
	q.max_calls = 1000
	x[0] = i64(1) << 40
	expect(r, w, wv.project_blocks(&rent, &q, &op, p, nil, s, x, w, thread), zeros, .REFUSE, .REFUSED_OVERFLOW, 0, "input out of range")

	d := 48
	dense := new(Dense_Op)
	dense^ = {kind = .RMS, a = random_matrix(&rng, d, 8), d = d, epoch = 5}
	dop := dense_operator(dense)
	wv.partition_even(p, 6, 8)
	xs := random_vector(&rng, d, 9)
	dw := workspace(d, 6)
	six := new(wv.Wv_Label_Schedule)
	wv.labels_make(six, .STANDARD, 6)
	want := channel_truth(dense.a, p, six, xs, 0, dense_gain(dense, xs))
	dq := wv.Wv_Request{channels = 1, memory_bytes = 1 << 20, max_calls = 100, epoch_stable = true}
	dop.contract.call_cost_ps = 5_000_000
	expect(r, dw, wv.project_blocks(&rent, &dq, &dop, p, nil, nil, xs, dw, thread), want, .GAIN_CORRECTED_ISOLATE, .CERTIFIED_EXACT, 6, "gain can be read")
	dop.contract.caps -= {.GAIN_READABLE}
	expect(r, dw, wv.project_blocks(&rent, &dq, &dop, p, nil, nil, xs, dw, thread), want, .PAIRED_SIGN, .CERTIFIED_EXACT, 7, "gain cannot be read")
	dense.kind = .PLAIN
	dop = dense_operator(dense)
	wv.direct_mask(dense.a, p, xs, want)
	expect(r, dw, wv.project_blocks(&rent, &dq, &dop, p, dense.a, nil, xs, dw, thread), want, .DIRECT_MASK, .CERTIFIED_EXACT, 0, "the matrix is at hand")
	dense.change_at, dense.calls = 3, 0
	expect(r, dw, wv.project_blocks(&rent, &dq, &dop, p, nil, nil, xs, dw, thread), make([]i64, d), .REFUSE, .REFUSED_EPOCH_MISMATCH, 3, "the operator changes on the way")
	fact(r, G, "decisions", 4000)
}

// The whole organ once, step by step, then with an undeclared edge, then with one that this input cannot show.
gate_integrated :: proc(r: ^Report, seed: u64) {
	G :: 29
	rng := Rng{seed}
	d := 256
	x := random_vector(&rng, d, 9)
	for &v in x { if v == 0 { v = 1 } }
	p, s, full := new(wv.Wv_Partition), new(wv.Wv_Label_Schedule), new(wv.Wv_Label_Schedule)
	g := king_graph(8)
	o := new(Sparse_Op)
	o^ = {edges = graph_edges(&rng, &g, 4), width = 4, d = d, epoch = 5}
	op := sparse_operator(o)
	truth := diagonal_truth(o.edges, 4, d, x)
	thread: wv.Wv_Thread

	wv.partition_even(p, 64, 4) // 2. partition
	check(r, G, wv.admit(&op, p, x) == .CERTIFIED_EXACT, "1. admission")
	wv.labels_make(full, .STANDARD, 64) // 3. schedules
	c := new(wv.Wv_Coloring)
	wv.graph_color(&g, .DSATUR, c)
	check(r, G, wv.schedule_from_coloring(&g, c, s) == .CERTIFIED_EXACT && s.m == 2, "4. coloured schedule")
	w := desk(d)
	keep := make([]i64, d * 4)
	st: wv.Wv_Stream
	wv.stream_begin(&st, &op, p, s, x, w.acc, w.sx, w.y, keep, 0)
	wv.stream_run(&st, max(u32)) // 5, 6. modulate and evaluate
	check(r, G, wv.stream_reprobe(&st) == .UNSET, "7. epoch")
	base := slice.clone(w.acc)
	view, _, _ := wv.spectral_forward(keep, d, 2) // 8. extraction
	check(r, G, slice.equal(wv.channel(&view, 0), base), "8. the two zero channels differ")
	rec := wv.stream_finish(&st, false, &thread) // 9. normalization
	check(r, G, rec.status == .CERTIFIED_CONDITIONAL && slice.equal(w.acc, truth), "9. projection: %v", rec.status)
	check(r, G, wv.parseval_holds(&view, st.energy), "10. energy")
	a: wv.Wv_Audit_State
	shadow, rows := make([]i64, d), make([]i64, d * 6)
	audit := wv.audit_shared_labels(&op, p, s, x, base, shadow, w.sx, w.y, rows, 5, 100, &a)
	check(r, G, audit == .CERTIFIED_CONDITIONAL, "11. audit: %v", audit)
	left, fst := wv.spectral_filter(&view, {0, 1, 0, 3}, 0, w.out) // 12. only two channels
	check(r, G, fst == .CERTIFIED_EXACT && left == 0, "12. channel filter")
	rent := wv.RENT_DEFAULT
	q := wv.Wv_Request{channels = 1, memory_bytes = 1 << 20, max_calls = 200, epoch_stable = true, want_audit = true, reprobe = true}
	ws := workspace(d, 64)
	op.contract.call_cost_ps = 1_000_000
	rec = wv.project_blocks(&rent, &q, &op, p, nil, s, x, ws, &thread)
	check(r, G, rec.route == .AUDITED_CHROMATIC && slice.equal(ws.out, truth), "13. dispatch: %v %v", rec.route, rec.status)
	fact(r, G, "calls_audited_and_asked_again", rec.calls)
	// 14. stop after two probes, store, load, go on
	held := new(cold.Custody)
	wv.stream_begin(&st, &op, p, s, x, w.acc, w.sx, w.y, nil, 0)
	wv.stream_run(&st, 2)
	cold.hold(held, &st, &rent, &thread)
	image := make([]u8, cold.state_bytes(held))
	back := new(cold.Custody)
	check(r, G, cold.encode(held, image) && cold.restore(image, back) == .NONE, "14. storage")
	for &v in w.acc { v = 0 }
	check(r, G, cold.resume(back, &st, &op, x, w.acc, w.sx, w.y) == .UNSET, "14. continuation refused")
	wv.stream_run(&st, max(u32))
	rec = wv.stream_finish(&st, false, &thread)
	check(r, G, rec.calls == 4 && slice.equal(w.acc, truth), "14. continuation differs")

	// An undeclared edge inside one colour: the coloured result is wrong and does not know it; distinct labels show it.
	i, j := same_color_pair(&rng, s)
	rogue := Edge{to = i, from = j}
	for &v in rogue.a { v = 5 }
	x[j * 4] += i64(int(x[j * 4] + x[j * 4 + 1] + x[j * 4 + 2] + x[j * 4 + 3] == 0)) // make sure it is felt
	truth = diagonal_truth(o.edges, 4, d, x)
	o.extra = {rogue}
	_, rec = pinch(&op, p, s, x, w)
	check(r, G, !slice.equal(w.acc, truth) && rec.status == .CERTIFIED_CONDITIONAL, "the undeclared edge does not leak")
	_, rec = pinch(&op, p, full, x, w)
	check(r, G, slice.equal(w.acc, truth) && rec.status == .CERTIFIED_EXACT, "distinct labels do not separate it")
	rec = wv.project_blocks(&rent, &q, &op, p, nil, s, x, ws, &thread)
	check(r, G, rec.route == .DIRECT_ISOLATE || rec.route == .STREAM_PINCH, "dispatch keeps %v", rec.route)
	check(r, G, rec.status == .CERTIFIED_EXACT && slice.equal(ws.out, truth), "dispatch gives %v", rec.status)
	fact(r, G, "calls_with_undeclared_edge", rec.calls)

	// The same edge, silent at this input: the answer is right, and the receipt says what was not tested.
	for &v in x[j * 4:][:4] { v = 0 }
	truth = diagonal_truth(o.edges, 4, d, x)
	rec = wv.project_blocks(&rent, &q, &op, p, nil, s, x, ws, &thread)
	check(r, G, rec.status == .UNRESOLVED_AUDIT && rec.coverage < 255 && slice.equal(ws.out, truth), "a silent edge gives %v", rec.status)
	fact(r, G, "coverage_of_255_when_silent", rec.coverage)
}

gate_cold :: proc(r: ^Report, seed: u64) {
	rng := Rng{seed}
	p, s := new(wv.Wv_Partition), new(wv.Wv_Label_Schedule)
	d := 84
	wv.partition_even(p, 42, 2)
	wv.labels_make(s, .STANDARD, 42)
	o := new(Dense_Op)
	o^ = {a = random_matrix(&rng, d, 8), d = d, epoch = 5}
	op := dense_operator(o)
	x := random_vector(&rng, d, 9)
	w := desk(d)
	straight, whole := pinch(&op, p, s, x, w)
	want := slice.clone(w.acc)
	rent := wv.RENT_DEFAULT

	held, back := new(cold.Custody), new(cold.Custody)
	st: wv.Wv_Stream
	image: []u8
	for horizon in ([3]u32{0, 1, 32}) { // probes run after each reopening
		for start in ([4]u32{0, 1, 31, 63}) {
			thread := wv.Wv_Thread{}
			wv.stream_begin(&st, &op, p, s, x, w.acc, w.sx, w.y, nil, 0)
			wv.stream_run(&st, start)
			for reopen := 0; reopen == 0 || (horizon != 0 && st.next < 64); reopen += 1 {
				held^ = {}
				cold.hold(held, &st, &rent, &thread)
				image = make([]u8, cold.state_bytes(held))
				ok := cold.encode(held, image) && cold.restore(image, back) == .NONE
				again := make([]u8, len(image))
				ok &&= cold.encode(back, again) && slice.equal(again, image)
				for &v in w.acc { v = -7 }
				st = {}
				ok &&= cold.resume(back, &st, &op, x, w.acc, w.sx, w.y) == .UNSET
				check(r, 30, ok, "reopening at probe %d, horizon %d", start, horizon)
				wv.stream_run(&st, horizon)
			}
			wv.stream_run(&st, max(u32))
			rec := wv.stream_finish(&st, true, &thread)
			check(r, 30, slice.equal(w.acc, want) && st.energy == straight.energy && rec.root == whole.root, "horizon %d from probe %d differs", horizon, start)
		}
	}
	fact(r, 30, "state_bytes_k42_d84", len(image))

	wv.stream_begin(&st, &op, p, s, x, w.acc, w.sx, w.y, nil, 0)
	wv.stream_run(&st, 20)
	thread := wv.Wv_Thread{}
	held^ = {}
	cold.hold(held, &st, &rent, &thread)
	image = make([]u8, cold.state_bytes(held))
	cold.encode(held, image)
	// Other operator, other input, other epoch.
	cold.restore(image, back)
	x[1] += 1
	check(r, 31, cold.resume(back, &st, &op, x, w.acc, w.sx, w.y) == .REFUSED_EPOCH_MISMATCH, "another input goes on")
	x[1] -= 1
	o.epoch = 6
	check(r, 31, cold.resume(back, &st, &op, x, w.acc, w.sx, w.y) == .REFUSED_EPOCH_MISMATCH, "another epoch goes on")
	o.epoch = 5
	seen: [8]u64
	for &v, i in seen {
		k := op.contract
		switch i {
		case 1:
			k.revision += 1
		case 2:
			k.dim += 1
		case 3:
			k.caps += {.POLYNOMIAL}
		case 4:
			k.domain = .BLOCK_BALANCED
		case 5:
			k.in_bits += 1
		case 6:
			k.out_bits += 1
		case 7:
			k.domain = .BIPOLAR
		}
		v = wv.contract_digest(k)
		check(r, 31, !slice.contains(seen[:i], v), "contract digest ignores change %d", i)
	}
	op.contract.revision = 2
	check(r, 31, cold.resume(back, &st, &op, x, w.acc, w.sx, w.y) == .REFUSED_EPOCH_MISMATCH, "another revision goes on")

	// Every byte, damaged; a refusal must leave the target as it was.
	mark := new(cold.Custody)
	mark.next = 77
	target := new(cold.Custody)
	target^ = mark^
	missed, kinds := 0, [cold.Cold_Error]int{}
	for &b in image {
		b ~= 0x40
		e := cold.restore(image, target)
		missed += int(e == .NONE)
		kinds[e] += 1
		b ~= 0x40
	}
	for n := 0; n < len(image); n += 7 { missed += int(cold.restore(image[:n], target) == .NONE) }
	check(r, 31, missed == 0, "%d damaged images are accepted", missed)
	check(r, 31, mem.compare_ptrs(target, mark, size_of(cold.Custody)) == 0, "a refusal changed the target")
	check(r, 31, kinds[.ABI] == 8 && kinds[.CAPACITY] == 4, "ABI and capacity bytes are refused under other names")
	fact(r, 31, "bytes_damaged_one_at_a_time", len(image))
	fact(r, 31, "missed", missed)
	// A wrong meaning under a right digest.
	for change in 0 ..< 5 {
		cold.restore(image, held)
		switch change {
		case 0:
			held.part.start[3] = held.part.start[2]
		case 1:
			held.sched.label[4] = 9
		case 2:
			held.contract.out_bits = 11
		case 3:
			held.next = 65
		case 4:
			held.calls = 3
		}
		bad := make([]u8, cold.state_bytes(held))
		cold.encode(held, bad)
		check(r, 31, cold.restore(bad, target) == .MEANING, "a senseless state is accepted, change %d", change)
	}
}

// Ten thousand library calls between two readings of the allocator.
gate_allocations :: proc(r: ^Report, seed: u64, readings: proc() -> (count, bytes: int)) {
	G :: 1
	rng := Rng{seed}
	p, s, apart := new(wv.Wv_Partition), new(wv.Wv_Label_Schedule), new(wv.Wv_Label_Schedule)
	o := new(Dense_Op)
	o^ = {a = random_matrix(&rng, 32, 8), d = 32, epoch = 5}
	op := dense_operator(o)
	x := random_vector(&rng, 32, 9)
	w := desk(32)
	keep := make([]i64, 32 * 8)
	ws := workspace(32, 8)
	g := king_graph(8)
	c := new(wv.Wv_Coloring)
	index := make([]i16, 1 << wv.MAX_LOG)
	thread: wv.Wv_Thread
	rent := wv.RENT_DEFAULT
	q := wv.Wv_Request{channels = 1, memory_bytes = 1 << 20, max_calls = 200, epoch_stable = true}
	wv.partition_even(p, 8, 4)
	count, bytes := readings()
	operations := 0
	for _ in 0 ..< 400 {
		wv.labels_make(s, .STANDARD, 8)
		st, _ := pinch(&op, p, s, x, w, keep)
		view, _, _ := wv.spectral_forward(keep, 32, 3)
		wv.parseval_holds(&view, st.energy)
		wv.spectral_filter(&view, {1, 2, 3}, 1, w.out)
		wv.spectral_inverse(&view)
		wv.project_blocks(&rent, &q, &op, p, nil, nil, x, ws, &thread)
		wv.paired_sign(&op, p, x, w.out, w.sx, w.y)
		wv.gain_audit(&op, p, s, x, w.sx)
		wv.relabel_apart(s, 3, apart)
		wv.holo_frame(s, keep, 32, {1, 0, 0, 0}, 5, w.out)
		wv.frame_seal(&st.slot, 1, w.out)
		wv.supports_vanishing(s, 4, index)
		wv.shield_family(40, 5)
		operations += 8 * 3 + 14
	}
	for _ in 0 ..< 20 {
		wv.graph_color(&g, .DSATUR, c)
		wv.color_recolor(&g, c)
		operations += 2
	}
	count2, bytes2 := readings()
	check(r, G, count == count2 && bytes == bytes2, "%d allocations in the kernels", count2 - count)
	check(r, G, operations >= 10_000, "only %d operations", operations)
	fact(r, G, "kernel_operations", operations)
	fact(r, G, "allocations_during_them", count2 - count)
}

// The deterministic gates. FINAL seeds; tuning uses others.
SEED_FINAL :: u64(0x5741_4c53_4856_4c02)

run_all :: proc(r: ^Report, seed: u64, readings: proc() -> (count, bytes: int)) {
	old := inherited_load()
	for g in ([5]int{0, 32, 33, 34, 1}) { r.gate[g].external = g != 1 }
	gate_allocations(r, seed + 1, readings)
	gate_labels(r)
	gate_linear(r, seed + 2)
	gate_gain(r, seed + 3, &old)
	gate_spectral(r, seed + 4)
	gate_numbers(r, seed + 5)
	gate_chromatic(r, seed + 6, &old)
	gate_audit(r, seed + 7)
	gate_codes(r)
	gate_polynomials(r, seed + 8)
	gate_holo(r, seed + 9, &old)
	gate_select(r, seed + 10)
	gate_frames(r, seed + 11)
	gate_epoch(r, seed + 12)
	gate_rent(r, seed + 13)
	gate_integrated(r, seed + 14)
	gate_cold(r, seed + 15)
}
