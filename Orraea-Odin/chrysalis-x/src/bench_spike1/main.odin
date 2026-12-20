package main

import "core:fmt"
import "core:time"
import cx ".."

main :: proc() {
	TOTAL :: 500_000
	KLEN :: 10
	NUM_SLABS :: (TOTAL + cx.SLAB_CAP - 1) / cx.SLAB_CAP

	arena := make([]u8, TOTAL * KLEN)
	defer delete(arena)
	slabs := make([]cx.Slab_64, NUM_SLABS)
	defer delete(slabs)

	// Deterministic 500k identifier keys (0..499_999 base-36 / ascii letters)
	rs: [KLEN]rune
	rs[0] = 'k'; rs[1] = 'e'; rs[2] = 'y'
	for id in 0..<TOTAL {
		sidx := id / cx.SLAB_CAP
		slot := id % cx.SLAB_CAP
		v := id
		for j := KLEN - 1; j >= 3; j -= 1 {
			rs[j] = rune('a' + (v % 26))
			v /= 26
		}
		slab := &slabs[sidx]
		if slot == 0 {
			slab.scalars = arena[sidx * cx.SLAB_CAP * KLEN : min(TOTAL, (sidx + 1) * cx.SLAB_CAP) * KLEN]
			slab.width = .U8
		}
		slab.offsets[slot] = u32(slot * KLEN)
		slab.lens[slot] = KLEN
		slab.values[slot] = u64(id)
		cx.slab_write_scalars(slab.scalars, .U8, slab.offsets[slot], rs[:])
		cx.slab_set_slot_plane(slab, u8(slot), cx.compute_runes_mask(rs[:]))
		slab.count += 1
	}
	for &slab in slabs {
		cx.slab_recompute_summary(&slab)
	}

	q := []rune{'k', 'e', 'y', 'a', 'a', 'a', 'd', 'b', 'c', 'a'} // near matches around middle
	qc, ok := cx.query_compile(q, 2, .Osa)
	assert(ok)
	init := cx.hyyro_init(qc.len)
	matches := make([dynamic]cx.Slab_Match, 0, 256)
	defer delete(matches)

	// Warm + 5 reps
	for _ in 0..<2 {
		clear(&matches)
		for &slab in slabs { cx.slab_eval_matches(&slab, &qc, init, &matches) }
	}
	best_ns := i64(1 << 62)
	last_hits := 0
	for _ in 0..<5 {
		clear(&matches)
		t0 := time.tick_now()
		for &slab in slabs {
			cx.slab_eval_matches(&slab, &qc, init, &matches)
		}
		dt := i64(time.tick_since(t0))
		if dt < best_ns { best_ns = dt }
		last_hits = len(matches)
	}
	fmt.printf("spike1_500k_osa2 best_ms=%.3f hits=%d\n", f64(best_ns) / 1e6, last_hits)
}
