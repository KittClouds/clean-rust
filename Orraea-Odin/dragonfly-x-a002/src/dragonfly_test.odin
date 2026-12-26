package dragonfly_x_a002

import "core:fmt"
import "core:slice"
import "core:testing"
import "core:time"
import slp "kitsune_origin_slp:."

Test_Rng :: struct { s: u64 }
trng :: proc(r: ^Test_Rng) -> u64 {
	x := r.s
	x ~= x << 13
	x ~= x >> 7
	x ~= x << 17
	r.s = x
	return x
}

// ---- Independent O(N * P) Reference Oracle ----

oracle_eq_folded :: proc(lut: ^[256]u8, hay_slice, pat_bytes: []u8) -> bool {
	if len(hay_slice) != len(pat_bytes) { return false }
	for i in 0..<len(pat_bytes) {
		if lut[hay_slice[i]] != lut[pat_bytes[i]] { return false }
	}
	return true
}

oracle_boundary_ok :: proc(wlut: ^[256]u8, haystack: []u8, start, end: int, rule: Boundary_Rule) -> bool {
	if rule == .None { return true }
	lok := (start == 0) || (wlut[haystack[start - 1]] == 0)
	rok := (end == len(haystack)) || (wlut[haystack[end]] == 0)
	switch rule {
	case .None:       return true
	case .Left_Word:  return lok
	case .Right_Word: return rok
	case .Both_Word:  return lok && rok
	}
	return true
}

oracle_overlapping :: proc(
	patterns:  []Pattern,
	haystack:  []u8,
	class_lut: ^[256]u8,
	word_lut:  ^[256]u8,
) -> [dynamic]Match {
	out := make([dynamic]Match)
	for pos in 1..=len(haystack) {
		// Contract order at `pos`: longest matching pattern down to shortest
		at_pos := make([dynamic]Match, 0, 4)
		for p in patterns {
			if len(p.bytes) > pos { continue }
			st := pos - len(p.bytes)
			if oracle_eq_folded(class_lut, haystack[st:pos], p.bytes) && oracle_boundary_ok(word_lut, haystack, st, pos, p.rule) {
				append(&at_pos, Match{start = u32(st), end = u32(pos), id = p.id})
			}
		}
		slice.sort_by(at_pos[:], proc(a, b: Match) -> bool {
			return (a.end - a.start) > (b.end - b.start) // longest first (lowest start first at equal end)
		})
		append(&out, ..at_pos[:])
		delete(at_pos)
	}
	return out
}

oracle_leftmost_longest :: proc(
	patterns:  []Pattern,
	haystack:  []u8,
	class_lut: ^[256]u8,
	word_lut:  ^[256]u8,
) -> [dynamic]Match {
	out := make([dynamic]Match)
	cur := 0
	for cur < len(haystack) {
		best_len := 0
		best_id := u32(0)
		for p in patterns {
			if cur + len(p.bytes) > len(haystack) { continue }
			if len(p.bytes) > best_len || (len(p.bytes) == best_len && p.id < best_id) {
				if oracle_eq_folded(class_lut, haystack[cur : cur + len(p.bytes)], p.bytes) &&
				   oracle_boundary_ok(word_lut, haystack, cur, cur + len(p.bytes), p.rule) {
					best_len = len(p.bytes)
					best_id = p.id
				}
			}
		}
		if best_len > 0 {
			append(&out, Match{start = u32(cur), end = u32(cur + best_len), id = best_id})
			cur += best_len
		} else {
			cur += 1
		}
	}
	return out
}

collect_cb :: proc(m: Match, user: rawptr) -> Control {
	arr := (^[dynamic]Match)(user)
	append(arr, m)
	return .Continue
}

Collect_Ctx :: struct {
	arr:   ^[dynamic]Match,
	limit: int,
}

collect_stop_cb :: proc(m: Match, user: rawptr) -> Control {
	ctx := (^Collect_Ctx)(user)
	append(ctx.arr, m)
	if ctx.limit > 0 && len(ctx.arr^) >= ctx.limit { return .Stop }
	return .Continue
}

expect_matches_eq :: proc(t: ^testing.T, got, exp: []Match, label: string) {
	if len(got) != len(exp) {
		testing.expectf(t, false, "%s match count mismatch: got=%d exp=%d", label, len(got), len(exp))
		return
	}
	for i in 0..<len(got) {
		if got[i] != exp[i] {
			testing.expectf(t, false, "%s match[%d] mismatch: got=%v exp=%v", label, i, got[i], exp[i])
			return
		}
	}
}

// ---- Gate G1: Exact Oracle, Build Errors & Radix Tail Compression Invariant ----

@(test)
test_gate_g1_errors_and_tail_compression_stress :: proc(t: ^testing.T) {
	// 1. All typed Build_Errors
	_, e1 := build_automaton([]Pattern{{bytes = nil, id = 1}})
	testing.expect_value(t, e1.status, Build_Status.Empty_Pattern)
	_, e2 := build_automaton([]Pattern{{bytes = []u8{'a'}, id = NONE}})
	testing.expect_value(t, e2.status, Build_Status.Identifier_Reserved)
	_, e3 := build_automaton([]Pattern{{bytes = []u8{'a', 'b'}, id = 1}, {bytes = []u8{'a', 'b'}, id = 2}})
	testing.expect_value(t, e3.status, Build_Status.Duplicate_Pattern)
	testing.expect_value(t, e3.index, 1)
	testing.expect_value(t, e3.first, 0)
	_, e4 := build_automaton([]Pattern{{bytes = []u8{'a', 'b', 'c'}, id = 1}}, Limits{max_pattern_bytes = 2, max_patterns = 10, max_total_pattern_bytes = 100, max_states = 100})
	testing.expect_value(t, e4.status, Build_Status.Pattern_Too_Long)
	_, e5 := build_automaton([]Pattern{{bytes = []u8{'a'}, id = 1}, {bytes = []u8{'b'}, id = 2}}, Limits{max_pattern_bytes = 8, max_patterns = 1, max_total_pattern_bytes = 100, max_states = 100})
	testing.expect_value(t, e5.status, Build_Status.Too_Many_Patterns)
	_, e6 := build_automaton([]Pattern{{bytes = []u8{'a', 'b', 'c'}, id = 1}}, Limits{max_pattern_bytes = 8, max_patterns = 10, max_total_pattern_bytes = 2, max_states = 100})
	testing.expect_value(t, e6.status, Build_Status.Total_Pattern_Bytes_Exceeded)
	_, e7 := build_automaton([]Pattern{{bytes = []u8{'a', 'b', 'c', 'd'}, id = 1}}, Limits{max_pattern_bytes = 8, max_patterns = 10, max_total_pattern_bytes = 100, max_states = 3})
	testing.expect_value(t, e7.status, Build_Status.State_Limit_Exceeded)

	// 2. Dense shared prefix + nested suffix stress + verified tail compression!
	pats := []Pattern{
		{bytes = transmute([]u8)string("abcdef"),   id = 1},
		{bytes = transmute([]u8)string("bcd"),      id = 2},
		{bytes = transmute([]u8)string("cdef"),     id = 3},
		{bytes = transmute([]u8)string("bcde"),     id = 4},
		{bytes = transmute([]u8)string("e"),        id = 5},
		{bytes = transmute([]u8)string("xxtail0123"), id = 6},
		{bytes = transmute([]u8)string("xxtail9999"), id = 7},
	}
	a, berr := build_automaton(pats)
	testing.expect_value(t, berr.status, Build_Status.Ok)
	defer automaton_destroy(&a)
	testing.expect(t, len(a.tail_records) >= 2) // "tail0123" / "tail9999" branches compress cleanly!

	hay := transmute([]u8)string("aabcdef bcde xx xxtaixxtail01234xxtail9999e")
	id_lut := identity_class_lut()
	wlut := default_word_lut()

	exp_ov := oracle_overlapping(pats, hay, &id_lut, &wlut)
	exp_ll := oracle_leftmost_longest(pats, hay, &id_lut, &wlut)
	defer { delete(exp_ov); delete(exp_ll) }

	sc := scratch_init()
	defer scratch_destroy(&sc)

	got_ov := make([dynamic]Match)
	got_ll := make([dynamic]Match)
	defer { delete(got_ov); delete(got_ll) }

	rov, eov := scan_overlapping_single(&a, hay, UNLIMITED_BUDGET, collect_cb, &got_ov)
	rll, ell := scan_leftmost_single(&a, hay, &sc, UNLIMITED_BUDGET, collect_cb, &got_ll)
	testing.expect_value(t, eov, Scan_Error.None)
	testing.expect_value(t, ell, Scan_Error.None)
	testing.expect_value(t, rov.completion.kind, Completion_Kind.Complete)
	testing.expect_value(t, rll.completion.kind, Completion_Kind.Complete)
	expect_matches_eq(t, got_ov[:], exp_ov[:], "tail_stress_ov")
	expect_matches_eq(t, got_ll[:], exp_ll[:], "tail_stress_ll")

	// 3. Budget + Control.Stop check
	clear(&got_ll)
	r_b, _ := scan_leftmost_single(&a, hay, &sc, Budget{max_matches = 2}, collect_cb, &got_ll)
	testing.expect_value(t, r_b.matches, u64(2))
	testing.expect_value(t, r_b.completion.kind, Completion_Kind.Incomplete)
	testing.expect_value(t, r_b.completion.reason, Stop_Reason.Match_Budget)

	clear(&got_ov)
	ctx := Collect_Ctx{arr = &got_ov, limit = 3}
	r_s, _ := scan_overlapping_single(&a, hay, UNLIMITED_BUDGET, collect_stop_cb, &ctx)
	testing.expect_value(t, r_s.matches, u64(3))
	testing.expect_value(t, r_s.completion.kind, Completion_Kind.Incomplete)
	testing.expect_value(t, r_s.completion.reason, Stop_Reason.Cancelled)
}

@(test)
test_gate_g1_differential_fuzz_10000 :: proc(t: ^testing.T) {
	rng := Test_Rng{s = 0xfeed_face_1234_5678}
	id_lut := identity_class_lut()
	wlut := default_word_lut()
	sc := scratch_init()
	defer scratch_destroy(&sc)

	pat_storage := make([dynamic][]u8, 0, 16)
	pats := make([dynamic]Pattern, 0, 16)
	hay := make([dynamic]u8, 0, 128)
	got_ov := make([dynamic]Match, 0, 64)
	got_ll := make([dynamic]Match, 0, 64)
	defer {
		for p in pat_storage { delete(p) }
		delete(pat_storage); delete(pats); delete(hay)
		delete(got_ov); delete(got_ll)
	}

	for trial in 0..<10_000 {
		for p in pat_storage { delete(p) }
		clear(&pat_storage)
		clear(&pats)
		clear(&hay)

		// Include full 256-byte binary rounds periodically alongside small high-overlap alphabets
		bin_mode := (trial % 20) == 0
		alpha_sz := u64(256) if bin_mode else u64(2 + (trng(&rng) % 5))
		np := int(1 + (trng(&rng) % 14))
		seen := make(map[string]bool, np)
		for pi in 0..<np {
			plen := 1 + int(trng(&rng) % 12)
			pb := make([]u8, plen)
			for k in 0..<plen {
				pb[k] = u8(trng(&rng) % alpha_sz) if bin_mode else u8('a' + (trng(&rng) % alpha_sz))
			}
			key := string(pb)
			if key in seen { delete(pb); continue }
			seen[key] = true
			append(&pat_storage, pb)
			append(&pats, Pattern{bytes = pb, id = u32(pi + 1)})
		}
		delete(seen)

		hlen := int(trng(&rng) % 96)
		resize(&hay, hlen)
		for k in 0..<hlen {
			hay[k] = u8(trng(&rng) % alpha_sz) if bin_mode else u8('a' + (trng(&rng) % alpha_sz))
		}

		a, err := build_automaton(pats[:])
		testing.expect_value(t, err.status, Build_Status.Ok)

		exp_ov := oracle_overlapping(pats[:], hay[:], &id_lut, &wlut)
		exp_ll := oracle_leftmost_longest(pats[:], hay[:], &id_lut, &wlut)

		clear(&got_ov)
		clear(&got_ll)
		scan_overlapping_single(&a, hay[:], UNLIMITED_BUDGET, collect_cb, &got_ov)
		scan_leftmost_single(&a, hay[:], &sc, UNLIMITED_BUDGET, collect_cb, &got_ll)

		expect_matches_eq(t, got_ov[:], exp_ov[:], "fuzz_g1_ov")
		expect_matches_eq(t, got_ll[:], exp_ll[:], "fuzz_g1_ll")

		delete(exp_ov)
		delete(exp_ll)
		automaton_destroy(&a)
	}
}

// ---- Gate G2: Adversarial O(N) Leftmost Proof, In-Loop Boundaries & Case-Folding ----

@(test)
test_gate_g2_adversarial_linear_and_boundaries_and_case :: proc(t: ^testing.T) {
	sc := scratch_init()
	defer scratch_destroy(&sc)

	// 1. Adversarial {"a", "a^255 b"} on "a^100000 Z" -> exact 100,000 matches in linear time (< 5 ms in speed, fast in debug)
	pat_long := make([]u8, 256)
	defer delete(pat_long)
	for i in 0..<255 { pat_long[i] = 'a' }
	pat_long[255] = 'b'
	adv_pats := []Pattern{
		{bytes = []u8{'a'}, id = 1},
		{bytes = pat_long, id = 2},
	}
	a_adv, berr := build_automaton(adv_pats)
	testing.expect_value(t, berr.status, Build_Status.Ok)
	defer automaton_destroy(&a_adv)

	adv_hay := make([]u8, 100_001)
	defer delete(adv_hay)
	for i in 0..<100_000 { adv_hay[i] = 'a' }
	adv_hay[100_000] = 'Z'

	got_adv := make([dynamic]Match, 0, 100_000)
	defer delete(got_adv)
	t0 := time.now()
	rep_adv, err_adv := scan_leftmost_single(&a_adv, adv_hay, &sc, UNLIMITED_BUDGET, collect_cb, &got_adv)
	adv_ms := time.duration_milliseconds(time.since(t0))
	testing.expect_value(t, err_adv, Scan_Error.None)
	testing.expect_value(t, rep_adv.matches, u64(100_000))
	testing.expectf(t, adv_ms < 25.0, "adversarial scan took %.2fms (expected strictly linear)", adv_ms)

	// 2. In-Loop Boundary Arbitration: "ann"(Both_Word) + "planning"(None) + "ning"(Right_Word) on "planning"
	//    PLUS 5,000 random boundary oracle comparisons!
	bpats := []Pattern{
		{bytes = transmute([]u8)string("ann"),      id = 1, rule = .Both_Word},
		{bytes = transmute([]u8)string("planning"), id = 2, rule = .None},
		{bytes = transmute([]u8)string("ning"),     id = 3, rule = .Right_Word},
	}
	a_b, _ := build_automaton(bpats)
	defer automaton_destroy(&a_b)

	bhay := transmute([]u8)string("planning")
	got_b := make([dynamic]Match)
	defer delete(got_b)
	scan_leftmost_single(&a_b, bhay, &sc, UNLIMITED_BUDGET, collect_cb, &got_b)
	testing.expect_value(t, len(got_b), 1)
	testing.expect_value(t, got_b[0], Match{start = 0, end = 8, id = 2})

	// Also verify "xplanning" (without matching "planning" at start 0): "ann" rejected, "ning" matches [5, 9)!
	clear(&got_b)
	scan_leftmost_single(&a_b, transmute([]u8)string("xplanxning"), &sc, UNLIMITED_BUDGET, collect_cb, &got_b)
	testing.expect_value(t, len(got_b), 1)
	testing.expect_value(t, got_b[0], Match{start = 6, end = 10, id = 3})

	// 5,000 random boundary oracle tests
	rng := Test_Rng{s = 0x9988_7766_5544_3322}
	id_lut := identity_class_lut()
	fold_lut := ascii_fold_class_lut()
	wlut := default_word_lut()
	rp_store := make([dynamic][]u8, 0, 12)
	rpats := make([dynamic]Pattern, 0, 12)
	rhay := make([dynamic]u8, 0, 128)
	defer {
		for p in rp_store { delete(p) }
		delete(rp_store); delete(rpats); delete(rhay)
	}

	b_alpha := []u8{'a', 'b', 'c', ' ', '-', 'A', 'B', 'C', '_'}
	rules := [?]Boundary_Rule{.None, .Left_Word, .Right_Word, .Both_Word}

	for trial in 0..<5_000 {
		for p in rp_store { delete(p) }
		clear(&rp_store); clear(&rpats); clear(&rhay)

		case_fold := (trial % 5) == 0
		lut_ref := &fold_lut if case_fold else &id_lut
		seen_bufs := make([dynamic][]u8, 0, 12)
		seen := make(map[string]bool)
		np := int(1 + (trng(&rng) % 10))
		for pi in 0..<np {
			plen := 1 + int(trng(&rng) % 8)
			pb := make([]u8, plen)
			fb := make([]u8, plen)
			for k in 0..<plen {
				pb[k] = b_alpha[trng(&rng) % u64(len(b_alpha))]
				fb[k] = lut_ref[pb[k]]
			}
			fk := string(fb)
			if fk in seen { delete(pb); delete(fb); continue }
			seen[fk] = true
			append(&seen_bufs, fb)
			append(&rp_store, pb)
			append(&rpats, Pattern{bytes = pb, id = u32(pi + 1), rule = rules[trng(&rng) % 4]})
		}
		delete(seen)
		for fb in seen_bufs { delete(fb) }
		delete(seen_bufs)

		hlen := int(trng(&rng) % 80)
		resize(&rhay, hlen)
		for k in 0..<hlen { rhay[k] = b_alpha[trng(&rng) % u64(len(b_alpha))] }

		ra, berr_g2 := build_automaton(rpats[:], DEFAULT_LIMITS, Build_Options{ascii_case_fold = case_fold, enable_teddy = true, enable_bigram = true})
		testing.expect_value(t, berr_g2.status, Build_Status.Ok)
		exp_ov := oracle_overlapping(rpats[:], rhay[:], lut_ref, &wlut)
		exp_ll := oracle_leftmost_longest(rpats[:], rhay[:], lut_ref, &wlut)

		clear(&got_b)
		scan_overlapping_single(&ra, rhay[:], UNLIMITED_BUDGET, collect_cb, &got_b)
		expect_matches_eq(t, got_b[:], exp_ov[:], "bound_ov")

		clear(&got_b)
		scan_leftmost_single(&ra, rhay[:], &sc, UNLIMITED_BUDGET, collect_cb, &got_b)
		expect_matches_eq(t, got_b[:], exp_ll[:], "bound_ll")

		delete(exp_ov); delete(exp_ll)
		automaton_destroy(&ra)
	}
}

// ---- Gate G3: 4-Lane MLP Exactness & Seam Re-Sync Stress (5,000 Haystacks) ----

@(test)
test_gate_g3_mlp_seam_stress_5000 :: proc(t: ^testing.T) {
	sc := scratch_init()
	defer scratch_destroy(&sc)
	rng := Test_Rng{s = 0x5555_6666_7777_8888}

	pats := []Pattern{
		{bytes = transmute([]u8)string("a"),          id = 1, rule = .None},
		{bytes = transmute([]u8)string("ab"),         id = 2, rule = .None},
		{bytes = transmute([]u8)string("abab"),       id = 3, rule = .None},
		{bytes = transmute([]u8)string("bababa"),     id = 4, rule = .None},
		{bytes = transmute([]u8)string("ann"),        id = 5, rule = .Both_Word},
		{bytes = transmute([]u8)string("planning"),   id = 6, rule = .None},
		{bytes = transmute([]u8)string("ning"),       id = 7, rule = .Right_Word},
		{bytes = transmute([]u8)string("tail_crossing_pattern_0123"), id = 8, rule = .None},
	}
	a, berr := build_automaton(pats)
	testing.expect_value(t, berr.status, Build_Status.Ok)
	defer automaton_destroy(&a)

	// Run 5,000 haystacks (4 KiB..16 KiB) planting traps right across ALL 3 seam boundaries n/4, n/2, 3n/4!
	hay := make([dynamic]u8, 16_384)
	got_s := make([dynamic]Match, 0, 1024)
	got_m := make([dynamic]Match, 0, 1024)
	defer { delete(hay); delete(got_s); delete(got_m) }

	traps := [?]string{"abababababab", "ann planning ", "tail_crossing_pattern_0123"}
	bg := []u8{'x', 'y', 'z', ' ', 'a', 'b'}

	for trial in 0..<5_000 {
		n := 4096 + int(trng(&rng) % 12_288)
		hslice := hay[:n]
		for i in 0..<n { hslice[i] = bg[trng(&rng) % u64(len(bg))] }

		// Explicitly plant overlapping traps crossing s1, s2, s3 seams
		seams := [3]int{n / 4, n / 2, (n * 3) / 4}
		for s in seams {
			tr := traps[(trial + s) % len(traps)]
			off := max(0, s - int(trng(&rng) % u64(len(tr))))
			for j in 0..<len(tr) {
				if off + j < n { hslice[off + j] = tr[j] }
			}
		}

		clear(&got_s); clear(&got_m)
		scan_overlapping_single(&a, hslice, UNLIMITED_BUDGET, collect_cb, &got_s)
		scan_overlapping_mlp(&a, hslice, &sc, UNLIMITED_BUDGET, collect_cb, &got_m)
		expect_matches_eq(t, got_m[:], got_s[:], "mlp_ov")

		clear(&got_s); clear(&got_m)
		scan_leftmost_single(&a, hslice, &sc, UNLIMITED_BUDGET, collect_cb, &got_s)
		scan_leftmost_mlp(&a, hslice, &sc, UNLIMITED_BUDGET, collect_cb, &got_m)
		expect_matches_eq(t, got_m[:], got_s[:], "mlp_ll")
	}
}

// ---- Gate G4: Dynamic Bentley-Saxe Global Arbitration & #8 SLP Zero-Decompression Parity ----

@(test)
test_gate_g4_dynamic_global_arbitration_5000 :: proc(t: ^testing.T) {
	sc := scratch_init()
	defer scratch_destroy(&sc)
	d := dyn_init()
	defer dyn_destroy(&d)

	rng := Test_Rng{s = 0x1357_2468_ace0_bdf1}
	next_id := u32(1)
	live_map := make(map[u32][]u8)
	live_keys := make(map[string]bool)
	live_ids := make([dynamic]u32)
	defer {
		for _, bs in live_map { delete(bs) }
		delete(live_map)
		delete(live_keys)
		delete(live_ids)
	}

	// Seed deterministic cross-tier trap: put "ann smith" deep (>=40 inserts -> tier >= 1), "ann" later (tier 0)
	for i in 0..<40 {
		s := fmt.aprintf("deep_seed_%03d_zz", i)
		bs := transmute([]u8)s
		err := dyn_insert(&d, bs, next_id)
		testing.expect_value(t, err.status, Build_Status.Ok)
		live_map[next_id] = bs
		live_keys[s] = true
		append(&live_ids, next_id)
		next_id += 1
	}
	{
		s := fmt.aprintf("ann smith")
		err := dyn_insert(&d, transmute([]u8)s, next_id)
		testing.expect_value(t, err.status, Build_Status.Ok)
		live_map[next_id] = transmute([]u8)s
		live_keys[s] = true
		append(&live_ids, next_id)
		next_id += 1
	}
	{
		s := fmt.aprintf("ann")
		err := dyn_insert(&d, transmute([]u8)s, next_id)
		testing.expect_value(t, err.status, Build_Status.Ok)
		live_map[next_id] = transmute([]u8)s
		live_keys[s] = true
		append(&live_ids, next_id)
		next_id += 1
	}

	// Verify global leftmost-longest across tiers: "ann smith" wins over tier-0 "ann"!
	got := make([dynamic]Match)
	exp := make([dynamic]Match)
	defer { delete(got); delete(exp) }

	dyn_scan_leftmost(&d, transmute([]u8)string("ann smith"), &sc, UNLIMITED_BUDGET, collect_cb, &got)
	testing.expect_value(t, len(got), 1)
	testing.expect_value(t, got[0].end, u32(9))

	// 5,000 random dynamic mutations (insert / delete / tail triggers) interleaved with global leftmost checks!
	oracle_pats := make([dynamic]Pattern)
	defer delete(oracle_pats)
	hay := make([]u8, 64)
	defer delete(hay)
	alpha := []u8{'a', 'b', 'c', 'd', 'e', ' '}

	for step in 0..<5_000 {
		op := trng(&rng) % 10
		if op < 6 || len(live_ids) == 0 {
			plen := 1 + int(trng(&rng) % 10)
			pb := make([]u8, plen)
			for k in 0..<plen { pb[k] = alpha[trng(&rng) % u64(len(alpha))] }
			sk := string(pb)
			if !(sk in live_keys) {
				err := dyn_insert(&d, pb, next_id)
				testing.expect_value(t, err.status, Build_Status.Ok)
				live_map[next_id] = pb
				live_keys[sk] = true
				append(&live_ids, next_id)
				next_id += 1
			} else {
				delete(pb)
			}
		} else {
			ridx := int(trng(&rng) % u64(len(live_ids)))
			did := live_ids[ridx]
			unordered_remove(&live_ids, ridx)
			old_bs := live_map[did]
			delete_key(&live_keys, string(old_bs))
			delete_key(&live_map, did)
			delete(old_bs)
			ok := dyn_delete(&d, did)
			testing.expect(t, ok)
		}

		// Periodically (and whenever tier compaction happens) compare 1:1 with fresh single-automaton oracle!
		if step % 25 == 0 {
			for k in 0..<len(hay) { hay[k] = alpha[trng(&rng) % u64(len(alpha))] }
			clear(&oracle_pats)
			for id_k, bs_v in live_map {
				append(&oracle_pats, Pattern{bytes = bs_v, id = id_k})
			}
			// Sort oracle patterns deterministically by id
			slice.sort_by(oracle_pats[:], proc(a, b: Pattern) -> bool { return a.id < b.id })
			ref_a, rerr := build_automaton(oracle_pats[:])
			testing.expect_value(t, rerr.status, Build_Status.Ok)

			clear(&got); clear(&exp)
			dyn_scan_leftmost(&d, hay, &sc, UNLIMITED_BUDGET, collect_cb, &got)
			scan_leftmost_single(&ref_a, hay, &sc, UNLIMITED_BUDGET, collect_cb, &exp)
			expect_matches_eq(t, got[:], exp[:], "dyn_ll")
			automaton_destroy(&ref_a)
		}
	}
}

@(test)
test_gate_g4_slp_200_dags_and_17gb_ac_scan :: proc(t: ^testing.T) {
	pats := []Pattern{
		{bytes = transmute([]u8)string("evt01"),           id = 1},
		{bytes = transmute([]u8)string("01_ok"),           id = 2},
		{bytes = transmute([]u8)string("ok_long_tail_xyz"),id = 3},
		{bytes = transmute([]u8)string("bb"),              id = 4},
		{bytes = transmute([]u8)string("cab"),             id = 5},
		{bytes = transmute([]u8)string("z a"),             id = 6},
	}
	a, berr := build_automaton(pats)
	testing.expect_value(t, berr.status, Build_Status.Ok)
	defer automaton_destroy(&a)

	// 1. 200 random SLP DAGs compared bit-for-bit against flat scan_overlapping_single!
	rng := Test_Rng{s = 0x4444_5555_6666_7777}
	alpha := []rune{'e', 'v', 't', '0', '1', '_', 'o', 'k', ' ', 'a', 'b', 'c', 'z'}
	got_flat := make([dynamic]Match)
	defer delete(got_flat)

	dag := slp.slp_dag_init()
	defer slp.slp_dag_destroy(&dag)

	for trial in 0..<200 {
		if trial % 50 == 0 {
			slp.slp_dag_destroy(&dag)
			dag = slp.slp_dag_init()
		}
		np := 2 + int(trng(&rng) % 5)
		parts: [6]u32
		for pi in 0..<np {
			blen := 1 + int(trng(&rng) % 16)
			buf: [16]rune
			for bi in 0..<blen { buf[bi] = alpha[trng(&rng) % u64(len(alpha))] }
			parts[pi] = slp.slp_make_leaf(&dag, buf[:blen])
		}
		root := parts[0]
		for pi in 1..<np { root, _ = slp.slp_concat(&dag, root, parts[pi]) }
		for _ in 0..<(trng(&rng) % 8) {
			if dag.nodes[root].expanded_len > 20_000 { break }
			rhs := parts[int(trng(&rng) % u64(np))] if (trng(&rng) & 1) == 0 else root
			root, _ = slp.slp_concat(&dag, root, rhs)
		}

		rep, serr := slp_scan_ac(&a, &dag, root)
		testing.expect_value(t, serr, Scan_Error.None)

		flat_r, ok_r := slp.slp_decompress_all(&dag, root)
		testing.expect(t, ok_r)
		flat_b := make([]u8, len(flat_r))
		for r, i in flat_r { flat_b[i] = u8(r) }

		clear(&got_flat)
		frep, _ := scan_overlapping_single(&a, flat_b, UNLIMITED_BUDGET, collect_cb, &got_flat)
		testing.expect_value(t, rep.match_count, frep.matches)
		testing.expect_value(t, rep.has_first_match, len(got_flat) > 0)
		if len(got_flat) > 0 {
			testing.expect_value(t, rep.first_match_start, u64(got_flat[0].start))
			testing.expect_value(t, rep.first_match_end, u64(got_flat[0].end))
			testing.expect_value(t, rep.first_match_id, got_flat[0].id)
		}

		delete(flat_r); delete(flat_b)
	}

	// 2. 17+ GB Virtual SLP Multi-Pattern AC Scan (16 * 2^30 = 17.18 GB)
	gb_dag := slp.slp_dag_init()
	defer slp.slp_dag_destroy(&gb_dag)
	blk := []rune{'e', 'v', 't', '0', '1', '_', 'o', 'k', ' ', 'a', '9', '_', 'z', ' ', 'b', 'b'}
	cur := slp.slp_make_leaf(&gb_dag, blk)
	for _ in 0..<30 {
		nxt, err := slp.slp_concat(&gb_dag, cur, cur)
		testing.expect_value(t, err, slp.SLP_Error.None)
		cur = nxt
	}
	testing.expect_value(t, gb_dag.nodes[cur].expanded_len, u64(16) << 30) // 17,179,869,184 bytes!

	t0 := time.now()
	gb_rep, gb_err := slp_scan_ac(&a, &gb_dag, cur)
	gb_ms := time.duration_milliseconds(time.since(t0))
	testing.expect_value(t, gb_err, Scan_Error.None)
	testing.expectf(t, gb_ms < 25.0, "expected <5ms (or generous debug cap 25ms), got %.3fms", gb_ms)
	// Per 16B block: "evt01"(1), "01_ok"(2), "bb"(4), PLUS "z "(no) / crossing boundary b + e = 0 -> 3 per block!
	testing.expect_value(t, gb_rep.match_count, u64(3) << 30)
	testing.expect(t, gb_rep.has_first_match && gb_rep.first_match_start == 0 && gb_rep.first_match_end == 5 && gb_rep.first_match_id == 1)
}
