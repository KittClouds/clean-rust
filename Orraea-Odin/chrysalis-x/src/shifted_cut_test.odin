package chrysalis_x

import "core:fmt"
import "core:strings"
import "core:testing"

sc_to_runes :: proc(s: string) -> [dynamic]rune {
	rs := make([dynamic]rune, 0, len(s))
	for r in s {
		append(&rs, r)
	}
	return rs
}

@(test)
test_shifted_cut_counterexamples_and_boundaries :: proc(t: ^testing.T) {
	idx: Shifted_Cut_Index
	sc_init(&idx)
	defer sc_destroy(&idx)

	keys := []string{
		"",
		"a",
		"ab",
		"abcd",
		"Xabce",
		"ebcdY",
		"abcdef",
		"abcdefg",
		"abdcefg",
		"Xbdcefg",
		"abdcefX",
		"bacdefX",
		"abcdefgh",
		"Xabcdefg",
		"bcdefghY",
		"1234abcd",
		"123abcd",
		"1234abcde",
		"αβγδεζηθ",
		"αβδγεζηθ",
		"αβγδεζ🚀",
	}

	key_runes := make([][dynamic]rune, len(keys))
	defer {
		for &kr in key_runes { delete(kr) }
		delete(key_runes)
	}
	for ks, i in keys {
		key_runes[i] = sc_to_runes(ks)
		prev, replaced := sc_insert(&idx, key_runes[i][:], u64(1000 + i))
		testing.expect(t, !replaced && prev == 0, "fresh insert expected")
	}

	// Overwrite check
	prev, replaced := sc_insert(&idx, key_runes[7][:], 7777)
	testing.expect(t, replaced && prev == 1007, "overwrite should return previous value")
	got_v, ok_v := sc_get(&idx, key_runes[7][:])
	testing.expect(t, ok_v && got_v == 7777, "get should reflect overwritten value")

	// Queries specifically targeting boundaries, shifts, crossing swaps, quarter swaps, empty q, Unicode
	queries := []string{
		"",
		"abcd",
		"Xabce",
		"ebcdY",
		"abcdefg",
		"abdcefg",
		"Xbdcefg",
		"abdcefX",
		"bacdefX",
		"abcdefgh",
		"Xabcdefg",
		"bcdefghY",
		"X234acbd",
		"234acbd",
		"XX234acbd",
		"X23acbd",
		"X234acbde",
		"αβδγεζηθ",
		"αβγδεζ🚀",
	}

	matches := make([dynamic]SC_Match)
	defer delete(matches)
	seen_vals := make(map[u64]u8)
	defer delete(seen_vals)

	for qs in queries {
		q := sc_to_runes(qs)
		defer delete(q)

		for pol in ([]Policy{.Levenshtein, .Osa}) {
			for r in u8(0)..=u8(2) {
				ok := sc_query(&idx, q[:], r, pol, &matches)
				testing.expect(t, ok, "sc_query should succeed")

				clear(&seen_vals)
				for m in matches {
					prev_seen, dup := seen_vals[m.value]
					testing.expect(t, !dup, fmt.tprintf("duplicate match value %d for q=%q", m.value, qs))
					_ = prev_seen
					seen_vals[m.value] = m.dist
				}

				for i in 0..<len(keys) {
					expected_val := u64(1000 + i)
					if i == 7 { expected_val = 7777 }
					d := DP_Oracle(q[:], key_runes[i][:], pol)
					got_dist, found := seen_vals[expected_val]
					if d <= int(r) {
						testing.expect(t, found, fmt.tprintf("false negative: q=%q key=%q r=%d pol=%v d=%d", qs, keys[i], r, pol, d))
						if found {
							testing.expect_value(t, int(got_dist), d)
						}
					} else {
						testing.expect(t, !found, fmt.tprintf("false positive: q=%q key=%q r=%d pol=%v d=%d got=%d", qs, keys[i], r, pol, d, got_dist))
					}
				}
			}
		}
	}

	// Delete & swap-remove integrity
	del_v, del_ok := sc_delete(&idx, key_runes[7][:])
	testing.expect(t, del_ok && del_v == 7777, "delete should return stored value")
	_, still_there := sc_get(&idx, key_runes[7][:])
	testing.expect(t, !still_there, "deleted key must vanish from exact lookup")

	// Remaining L=7 keys must remain queryable
	q_check := sc_to_runes("abdcefg")
	defer delete(q_check)
	testing.expect(t, sc_query(&idx, q_check[:], 2, .Osa, &matches), "query after delete")
	found_8 := false
	found_7 := false
	for m in matches {
		if m.value == 7777 { found_7 = true }
		if m.value == 1008 { found_8 = true }
	}
	testing.expect(t, !found_7 && found_8, "deleted entry must not appear, sibling must remain")
}

@(test)
test_shifted_cut_100k_random_fuzz_parity :: proc(t: ^testing.T) {
	N_100K :: 100_000
	rng := KRng{s = 0xCAFE_F00D_2026_1217}

	// Step A: 10k ultra-dense corpus (alphabet size 4, lengths 1..14) directly against full DP_Oracle
	{
		N_DENSE :: 10_000
		idx: Shifted_Cut_Index
		sc_init(&idx, N_DENSE)
		defer sc_destroy(&idx)

		corpus := make([][]rune, N_DENSE)
		all_runes := make([dynamic]rune, 0, N_DENSE * 10)
		defer {
			delete(all_runes)
			delete(corpus)
		}

		lens_tmp := make([]int, N_DENSE)
		defer delete(lens_tmp)
		for i in 0..<N_DENSE {
			L := 1 + int(krng_next(&rng) % 14)
			lens_tmp[i] = L
			for _ in 0..<L {
				append(&all_runes, rune('a' + (krng_next(&rng) % 4)))
			}
		}
		off := 0
		unique_map := make(map[u64]u64) // expected live values by index
		defer delete(unique_map)
		_ = unique_map

		// Insert unique strings only so oracle map value -> key slice is 1:1
		seen_str := make(map[string]int, N_DENSE)
		defer {
			for k in seen_str { delete(k) }
			delete(seen_str)
		}
		buf := make([dynamic]u8, 0, 16)
		defer delete(buf)

		unique_keys := make([dynamic][]rune, 0, N_DENSE)
		defer delete(unique_keys)
		for i in 0..<N_DENSE {
			L := lens_tmp[i]
			kr := all_runes[off:off + L]
			off += L
			clear(&buf)
			for r in kr { append(&buf, u8(r)) }
			ks := string(buf[:])
			if _, dup := seen_str[ks]; dup { continue }
			owned := strings.clone(ks)
			key_id := len(unique_keys)
			seen_str[owned] = key_id
			append(&unique_keys, kr)
			sc_insert(&idx, kr, u64(key_id))
		}

		matches := make([dynamic]SC_Match)
		defer delete(matches)
		got_map := make(map[u64]u8)
		defer delete(got_map)

		for qi in 0..<30 {
			q_len := int(krng_next(&rng) % 14) // includes 0..13
			q := make([]rune, q_len)
			for j in 0..<q_len {
				q[j] = rune('a' + (krng_next(&rng) % 4))
			}
			pol := Policy.Levenshtein if (qi % 2 == 0) else Policy.Osa
			r := u8(qi % 3)

			testing.expect(t, sc_query(&idx, q, r, pol, &matches), "dense sc_query")
			clear(&got_map)
			for m in matches {
				_, dup := got_map[m.value]
				testing.expect(t, !dup, "duplicate value in sc_query output")
				got_map[m.value] = m.dist
			}

			for kr, id in unique_keys {
				d := DP_Oracle(q, kr, pol)
				gd, found := got_map[u64(id)]
				if d <= int(r) {
					testing.expect(t, found, fmt.tprintf("dense DP miss qi=%d id=%d r=%d pol=%v d=%d", qi, id, r, pol, d))
					if found { testing.expect_value(t, int(gd), d) }
				} else {
					testing.expect(t, !found, fmt.tprintf("dense DP false pos qi=%d id=%d r=%d d=%d", qi, id, r, d))
				}
			}
			delete(q)
		}
	}

	// Step B: Full 100,000-key corpus (lengths 1..18, alphabet 'a'..'j') verified against #1 Slab_64 baseline
	{
		idx: Shifted_Cut_Index
		sc_init(&idx, N_100K)
		defer sc_destroy(&idx)

		// Parallel ground-truth #1 flat Slab_64 pool
		oracle_slabs := make([dynamic]^Slab_64, 0, N_100K / SLAB_CAP + 1)
		defer {
			for s in oracle_slabs {
				if s.scalars != nil { delete(s.scalars) }
				free(s)
			}
			delete(oracle_slabs)
		}

		// First generate 100,000 keys (some natural mutations/duplicates allowed, overwrite handles exact dups cleanly!)
		key_buf := make([]rune, 20)
		defer delete(key_buf)

		oracle_seen := make(map[string]u64, N_100K)
		defer {
			for k in oracle_seen { delete(k) }
			delete(oracle_seen)
		}
		str_buf := make([dynamic]u8, 0, 20)
		defer delete(str_buf)

		unique_count := 0
		for i in 0..<N_100K {
			L := 1 + int(krng_next(&rng) % 18)
			for j in 0..<L {
				key_buf[j] = rune('a' + (krng_next(&rng) % 10))
			}
			kr := key_buf[:L]
			val := u64(i + 1)
			sc_insert(&idx, kr, val)

			clear(&str_buf)
			for r in kr { append(&str_buf, u8(r)) }
			ks := string(str_buf[:])
			if ks in oracle_seen {
				oracle_seen[ks] = val
			} else {
				oracle_seen[strings.clone(ks)] = val
				unique_count += 1
			}
		}
		testing.expect_value(t, idx.live_count, unique_count)

		// Populate flat #1 Slab_64 ground-truth slabs from unique set
		cur_slab: ^Slab_64
		for ks, val in oracle_seen {
			if cur_slab == nil || cur_slab.count == SLAB_CAP {
				cur_slab = new(Slab_64)
				cur_slab.width = .U8
				cur_slab.scalars = make([]u8, SLAB_CAP * 18)
				append(&oracle_slabs, cur_slab)
			}
			sl := cur_slab.count
			for c, ci in ks {
				key_buf[ci] = rune(c)
			}
			kr := key_buf[:len(ks)]
			mask := compute_runes_mask(kr)
			off := cur_slab.used_scalars
			slab_write_scalars(cur_slab.scalars, .U8, off, kr)
			cur_slab.used_scalars += u32(len(kr))
			cur_slab.offsets[sl] = off
			cur_slab.lens[sl] = u16(len(kr))
			cur_slab.values[sl] = val
			slab_set_slot_plane(cur_slab, sl, mask)
			cur_slab.count += 1
		}
		for s in oracle_slabs {
			slab_recompute_summary(s)
		}

		// Fuzz 60 random queries across k=0,1,2 and both policies (mix random + mutated corpus keys!)
		sc_matches := make([dynamic]SC_Match)
		defer delete(sc_matches)
		slab_out := make([dynamic]Slab_Match)
		defer delete(slab_out)

		sc_map := make(map[u64]u8)
		defer delete(sc_map)
		oracle_map := make(map[u64]u8)
		defer delete(oracle_map)

		for qi in 0..<60 {
			q_len := 1 + int(krng_next(&rng) % 18)
			q := make([]rune, q_len)
			for j in 0..<q_len {
				q[j] = rune('a' + (krng_next(&rng) % 10))
			}
			pol := Policy.Levenshtein if (qi % 2 == 0) else Policy.Osa
			r := u8(qi % 3)

			testing.expect(t, sc_query(&idx, q, r, pol, &sc_matches), "100k sc_query")
			clear(&sc_map)
			for m in sc_matches {
				_, dup := sc_map[m.value]
				testing.expect(t, !dup, "duplicate hit in 100k sc_query")
				sc_map[m.value] = m.dist
			}

			qc, ok_c := query_compile(q, r, pol)
			testing.expect(t, ok_c, "query_compile")
			init_st := hyyro_init(qc.len)
			clear(&oracle_map)
			for s in oracle_slabs {
				clear(&slab_out)
				slab_eval_matches(s, &qc, init_st, &slab_out)
				for sm in slab_out {
					oracle_map[sm.value] = sm.dist
				}
			}

			testing.expect_value(t, len(sc_map), len(oracle_map))
			for val, edist in oracle_map {
				sdist, ok_s := sc_map[val]
				testing.expect(t, ok_s, fmt.tprintf("100k miss val=%d qi=%d r=%d pol=%v", val, qi, r, pol))
				if ok_s {
					testing.expect_value(t, sdist, edist)
				}
			}
			delete(q)
		}
	}
}
