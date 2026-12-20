package chrysalis_x

import "core:testing"
import "core:time"

DP_Oracle :: proc(q, t: []rune, policy: Policy) -> int {
	m := len(q)
	n := len(t)
	stride := n + 1
	d := make([]int, (m + 1) * stride)
	defer delete(d)
	for i in 0..=m { d[i * stride + 0] = i }
	for j in 0..=n { d[0 * stride + j] = j }
	for i in 1..=m {
		for j in 1..=n {
			cost := 0 if q[i - 1] == t[j - 1] else 1
			best := min(d[(i - 1) * stride + j] + 1, min(d[i * stride + (j - 1)] + 1, d[(i - 1) * stride + (j - 1)] + cost))
			if policy == .Osa && i >= 2 && j >= 2 && q[i - 1] == t[j - 2] && q[i - 2] == t[j - 1] {
				best = min(best, d[(i - 2) * stride + (j - 2)] + 1)
			}
			d[i * stride + j] = best
		}
	}
	return d[m * stride + n]
}

KRng :: struct { s: u64 }
krng_next :: proc(r: ^KRng) -> u64 {
	x := r.s
	x ~= x << 13
	x ~= x >> 7
	x ~= x << 17
	r.s = x
	return x
}

@(test)
test_exact_osa_vs_levenshtein_and_empty_query :: proc(t: ^testing.T) {
	run_pair :: proc(q, cand: []rune, policy: Policy) -> u64 {
		qc, ok := query_compile(q, 2, policy)
		assert(ok)
		st := hyyro_init(qc.len)
		for r in cand { hyyro_step(&st, &qc, r) }
		return st.score
	}
	// Restricted OSA vs Levenshtein exact controls from plan:
	testing.expect(t, run_pair([]rune{'c', 'a'}, []rune{'a', 'b', 'c'}, .Osa) == 3)
	testing.expect(t, run_pair([]rune{'c', 'a'}, []rune{'a', 'c'}, .Osa) == 1)
	testing.expect(t, run_pair([]rune{'c', 'a'}, []rune{'a', 'c'}, .Levenshtein) == 2)
	testing.expect(t, run_pair(nil, []rune{'a', 'b'}, .Osa) == 2)
	testing.expect(t, run_pair(nil, []rune{'a', 'b'}, .Levenshtein) == 2)
	testing.expect(t, run_pair([]rune{'a', 'b'}, []rune{'b', 'a'}, .Osa) == 1)
	testing.expect(t, run_pair([]rune{'a', 'b'}, []rune{'x', 'b', 'a'}, .Osa) == 2)
	testing.expect(t, run_pair([]rune{'c', 'a', 'b'}, []rune{'b', 'a'}, .Osa) == 2)
}

@(test)
test_100000_pair_differential_dp_fuzz_and_prefilter :: proc(t: ^testing.T) {
	rng := KRng{s = 0x9e37_79b9_7f4a_7c15}
	tiers := []Scalar_Width{.U8, .U16, .U32}
	policies := []Policy{.Levenshtein, .Osa}

	q_buf := make([dynamic]rune, 0, 32)
	c_buf := make([dynamic]rune, 0, 32)
	matches := make([dynamic]Slab_Match, 0, 64)
	defer { delete(q_buf); delete(c_buf); delete(matches) }

	// 100,000+ query/candidate pairs packed into batches of 64 keys per Slab_64
	// Testing prefilter + batch4 + tail scalar across all 3 Scalar_Width tiers & 2 policies
	arena := make([]u8, 64 * 32 * 4)
	defer delete(arena)

	pair_total := 0
	for pair_total < 100_000 {
		tier := tiers[(pair_total / 64) % 3]
		policy := policies[(pair_total / 192) % 2]
		radius := u8((pair_total / 384) % 3)

		clear(&q_buf)
		ql := int(krng_next(&rng) % 25) // exercises 0..=24 including q_len == 0
		for _ in 0..<ql {
			r: rune
			switch tier {
			case .U8:  r = rune('a' + (krng_next(&rng) % 8))
			case .U16: r = rune(0x03b1 + (krng_next(&rng) % 10))
			case .U32: r = rune(0x1f600 + (krng_next(&rng) % 10))
			}
			append(&q_buf, r)
		}
		qc, ok_q := query_compile(q_buf[:], radius, policy)
		testing.expect(t, ok_q)

		slab: Slab_64
		slab.scalars = arena
		slab.width = tier
		expected_hits := make(map[u8]u8)
		defer delete(expected_hits)

		scalar_cursor := u32(0)
		for slot in 0..<SLAB_CAP {
			clear(&c_buf)
			// Generate near matches & random lengths around q_len
			if (krng_next(&rng) & 1) == 0 && ql > 0 {
				append(&c_buf, ..q_buf[:])
				edits := int(krng_next(&rng) % 4)
				for _ in 0..<edits {
					mode := krng_next(&rng) % 4
					if mode == 0 && len(c_buf) > 0 {
						idx := int(krng_next(&rng) % u64(len(c_buf)))
						ordered_remove(&c_buf, idx)
					} else if mode == 1 && len(c_buf) < 30 {
						idx := int(krng_next(&rng) % u64(len(c_buf) + 1))
						ins_r := q_buf[int(krng_next(&rng) % u64(ql))]
						inject_at(&c_buf, idx, ins_r)
					} else if mode == 2 && len(c_buf) >= 2 {
						idx := int(krng_next(&rng) % u64(len(c_buf) - 1))
						c_buf[idx], c_buf[idx + 1] = c_buf[idx + 1], c_buf[idx]
					} else if len(c_buf) > 0 {
						idx := int(krng_next(&rng) % u64(len(c_buf)))
						c_buf[idx] = rune('x') if tier == .U8 else rune(0x03c9 if tier == .U16 else 0x1f640)
					}
				}
			} else {
				cl := int(krng_next(&rng) % 28)
				for _ in 0..<cl {
					r: rune
					switch tier {
					case .U8:  r = rune('a' + (krng_next(&rng) % 8))
					case .U16: r = rune(0x03b1 + (krng_next(&rng) % 10))
					case .U32: r = rune(0x1f600 + (krng_next(&rng) % 10))
					}
					append(&c_buf, r)
				}
			}

			slab.offsets[slot] = scalar_cursor
			slab.lens[slot] = u16(len(c_buf))
			slab.values[slot] = u64(slot * 13 + 7)
			slab_write_scalars(slab.scalars, tier, scalar_cursor, c_buf[:])
			scalar_cursor += u32(len(c_buf))
			slab_set_slot_plane(&slab, u8(slot), compute_runes_mask(c_buf[:]))

			exact_d := DP_Oracle(q_buf[:], c_buf[:], policy)
			if exact_d <= int(radius) {
				expected_hits[u8(slot)] = u8(exact_d)
			}
			pair_total += 1
		}
		slab.count = SLAB_CAP
		slab.used_scalars = scalar_cursor
		slab_recompute_summary(&slab)

		clear(&matches)
		slab_eval_matches(&slab, &qc, hyyro_init(qc.len), &matches)
		testing.expectf(t, len(matches) == len(expected_hits), "hit count mismatch at total=%d: got %d vs oracle %d", pair_total, len(matches), len(expected_hits))
		for m in matches {
			exp_d, ok_m := expected_hits[m.slot]
			testing.expect(t, ok_m && m.dist == exp_d && m.value == u64(int(m.slot) * 13 + 7))
		}
	}
}

@(test)
test_prefix_resume_equivalence_and_col_min :: proc(t: ^testing.T) {
	rng := KRng{s = 0x517c_c1b7_2722_0a95}
	for policy in ([]Policy{.Levenshtein, .Osa}) {
		for width in ([]Scalar_Width{.U8, .U16, .U32}) {
			for trial in 0..<200 {
				ql := int(krng_next(&rng) % 20)
				kl := int(krng_next(&rng) % 20)
				q := make([]rune, ql)
				key := make([]rune, kl)
				for i in 0..<ql { q[i] = rune('a' + (krng_next(&rng) % 6)) }
				for i in 0..<kl { key[i] = rune('a' + (krng_next(&rng) % 6)) }
				defer { delete(q); delete(key) }

				qc, _ := query_compile(q, 2, policy)
				oracle := DP_Oracle(q, key, policy)

				// Test splitting key at EVERY possible depth d in 0..=kl
				for d in 0..=kl {
					st := hyyro_init(qc.len)
					for p in 0..<d {
						hyyro_step(&st, &qc, key[p])
					}
					cmin := int(hyyro_col_min(st, u16(d), qc.len))
					testing.expectf(t, cmin <= oracle, "trial=%d policy=%v depth=%d col_min=%d > oracle=%d", trial, policy, d, cmin, oracle)

					// Scalar resume
					st_sc := st
					for p in d..<kl {
						hyyro_step(&st_sc, &qc, key[p])
					}
					testing.expect(t, int(st_sc.score) == oracle)

					// Batch4 SIMD resume on suffix
					suf_len := kl - d
					stride := max(1, suf_len)
					buf := make([]u8, 4 * stride * 4)
					defer delete(buf)
					slab_write_scalars(buf, width, 0, key[d:])
					offs := [4]u32{0, 0, 0, 0}
					scores: [4]u8
					switch width {
					case .U8:  scores = hyyro_batch4_u8(&qc, st, buf, offs, suf_len)
					case .U16: scores = hyyro_batch4_u16(&qc, st, buf, offs, suf_len)
					case .U32: scores = hyyro_batch4_u32(&qc, st, buf, offs, suf_len)
					}
					testing.expect(t, int(scores[0]) == oracle)
				}
			}
		}
	}
}

@(test)
test_swap_remove_and_plane_integrity_10000_ops :: proc(t: ^testing.T) {
	rng := KRng{s = 0xfeed_dead_c0de_4321}
	arena := make([]u8, 64 * 16)
	defer delete(arena)

	slab: Slab_64
	slab.scalars = arena
	slab.width = .U8

	for step in 0..<10_000 {
		if slab.count == 0 || (slab.count < SLAB_CAP && (krng_next(&rng) % 2) == 0) {
			slot := slab.count
			kl := 1 + int(krng_next(&rng) % 12)
			rs := make([]rune, kl)
			for i in 0..<kl { rs[i] = rune('a' + (krng_next(&rng) % 26)) }
			slab.offsets[slot] = u32(int(slot) * 16)
			slab.lens[slot] = u16(kl)
			slab.values[slot] = u64(step)
			slab_write_scalars(slab.scalars, .U8, slab.offsets[slot], rs)
			slab_set_slot_plane(&slab, slot, compute_runes_mask(rs))
			slab.count += 1
			slab_recompute_summary(&slab)
			delete(rs)
		} else {
			idx := u8(krng_next(&rng) % u64(slab.count))
			slab_swap_remove_planes(&slab, idx)
		}

		// Assert planes is an exact transpose of row_masks & char_mask_or is exact
		expected_or := u64(0)
		for i in 0..<int(slab.count) {
			expected_or |= slab.row_masks[i]
		}
		testing.expect(t, slab.char_mask_or == expected_or)
		for b in 0..<64 {
			expected_plane := u64(0)
			for i in 0..<int(slab.count) {
				if (slab.row_masks[i] & (u64(1) << uint(b))) != 0 {
					expected_plane |= u64(1) << uint(i)
				}
			}
			testing.expect(t, slab.planes[b] == expected_plane)
		}
	}
	_ = time.tick_now() // available for microbenchmarks
}
