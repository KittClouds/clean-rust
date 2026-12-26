package dragonfly_x_a002

import "core:fmt"
import "core:slice"
import "core:testing"
import "core:unicode/utf8"
import slp "kitsune_origin_slp:."

// Regression tests for the defects fixed in a002.

@(private = "file")
dyn_matches :: proc(d: ^Dynamic_Dragonfly, hay: string, sc: ^Scratch, out: ^[dynamic]Match) -> Scan_Error {
	clear(out)
	_, err := dyn_scan_leftmost(d, transmute([]u8)hay, sc, UNLIMITED_BUDGET, proc(m: Match, user: rawptr) -> Control {
		append((^[dynamic]Match)(user), m)
		return .Continue
	}, out)
	return err
}

@(test)
test_a002_reused_id :: proc(t: ^testing.T) {
	d := dyn_init()
	defer dyn_destroy(&d)
	sc := scratch_init()
	defer scratch_destroy(&sc)
	got: [dynamic]Match
	defer delete(got)
	put :: proc(d: ^Dynamic_Dragonfly, text: string, id: u32) -> Build_Status { return dyn_insert(d, transmute([]u8)text, id).status }

	put(&d, "abc", 1)
	testing.expect_value(t, dyn_matches(&d, "abc xyz", &sc, &got), Scan_Error.None)
	testing.expect(t, dyn_delete(&d, 1))
	testing.expect(t, !dyn_delete(&d, 1))
	testing.expect_value(t, put(&d, "xyz", 1), Build_Status.Ok)
	testing.expect_value(t, dyn_matches(&d, "abc xyz", &sc, &got), Scan_Error.None)
	testing.expect(t, slice.equal(got[:], []Match{{start = 4, end = 7, id = 1}}))

	// same bytes, same id
	dyn_delete(&d, 1)
	testing.expect_value(t, put(&d, "xyz", 1), Build_Status.Ok)
	testing.expect_value(t, dyn_matches(&d, "abc xyz", &sc, &got), Scan_Error.None)
	testing.expect(t, slice.equal(got[:], []Match{{start = 4, end = 7, id = 1}}))

	// an id that is still live is refused and changes nothing
	testing.expect_value(t, put(&d, "abc", 1), Build_Status.Duplicate_Pattern)
	testing.expect_value(t, dyn_matches(&d, "abc xyz", &sc, &got), Scan_Error.None)
	testing.expect_value(t, len(got), 1)
	testing.expect_value(t, d.live_cnt, u32(1))

	// slots are recycled, so endless updates do not grow memory
	for i in 0 ..< 20_000 {
		dyn_delete(&d, 1)
		put(&d, "abc" if i % 2 == 0 else "xyz", 1)
	}
	testing.expectf(t, len(d.slots) < 100, "slots grew to %d", len(d.slots))
}

@(test)
test_a002_dynamic_updates_vs_oracle :: proc(t: ^testing.T) {
	rng := Test_Rng{s = 0xa002_0011_dead_beef}
	sc := scratch_init()
	defer scratch_destroy(&sc)
	got: [dynamic]Match
	defer delete(got)
	class_lut, word_lut := identity_class_lut(), default_word_lut()
	reused, scans, deep := 0, 0, 0
	pools := [4]u32{6, 40, 100, 220}
	letters := [5]u8{'a', 'b', 'c', 'd', ' '}
	for ci in 0 ..< 60 {
		d := dyn_init()
		defer dyn_destroy(&d)
		pool := pools[ci % 4]
		live := make(map[u32]Pattern)
		used := make(map[string]bool)
		defer {
			for _, p in live { delete(p.bytes) }
			delete(live)
			delete(used)
		}
		seen := make(map[u32]bool)
		defer delete(seen)
		for _ in 0 ..< 300 + int(pool) * 3 {
			id := 1 + u32(trng(&rng) % u64(pool))
			if old, ok := live[id]; ok {
				testing.expect(t, dyn_delete(&d, id))
				delete_key(&used, string(old.bytes))
				delete_key(&live, id)
				delete(old.bytes)
			}
			if trng(&rng) % 4 != 0 {
				n := 1 + int(trng(&rng) % 7)
				buf: [7]u8
				for &b in buf[:n] { b = letters[trng(&rng) % 5] }
				if !used[string(buf[:n])] {
					p := Pattern{bytes = slice.clone(buf[:n]), id = id, rule = Boundary_Rule(trng(&rng) % 4) if ci % 2 == 0 else .None}
					testing.expect_value(t, dyn_insert(&d, p.bytes, id, p.rule).status, Build_Status.Ok)
					live[id] = p
					used[string(p.bytes)] = true
					reused += 1 if seen[id] else 0
					seen[id] = true
				}
			}
			if trng(&rng) % 12 != 0 { continue }
			hay: [120]u8
			for &b in hay { b = letters[trng(&rng) % 5] }
			pats := make([dynamic]Pattern, context.temp_allocator)
			for _, p in live { append(&pats, p) }
			want := oracle_leftmost_longest(pats[:], hay[:], &class_lut, &word_lut)
			err := dyn_matches(&d, string(hay[:]), &sc, &got)
			testing.expectf(t, err == .None && slice.equal(got[:], want[:]), "case %d: err=%v got %d matches, want %d", ci, err, len(got), len(want))
			delete(want)
			scans += 1
			if t.error_count > 0 { return }
		}
		testing.expect_value(t, int(d.live_cnt), len(live))
		for tier in d.tiers[2:] { deep += 1 if tier.active else 0 }
		free_all(context.temp_allocator)
	}
	testing.expectf(t, reused > 5000 && scans > 1500 && deep > 5, "weak test: reused=%d scans=%d deep=%d", reused, scans, deep)
}

@(private = "file")
Text :: struct {
	root:  u32,
	bytes: []u8,
}

@(private = "file")
random_text :: proc(rng: ^Test_Rng, dag: ^slp.SLP_DAG, alphabet: []rune, joins: int) -> Text {
	parts := make([dynamic]Text, context.temp_allocator)
	for _ in 0 ..< 3 {
		rs: [30]rune
		n := 1 + int(trng(rng) % 30)
		buf := make([dynamic]u8, context.temp_allocator)
		for &r in rs[:n] {
			r = alphabet[trng(rng) % u64(len(alphabet))]
			enc, w := utf8.encode_rune(r)
			append(&buf, ..enc[:w])
		}
		root, _ := slp.slp_from_runes(dag, rs[:n])
		append(&parts, Text{root, buf[:]})
	}
	for _ in 0 ..< joins {
		l, r := parts[trng(rng) % u64(len(parts))], parts[len(parts) - 1]
		if trng(rng) % 2 == 0 { l, r = r, l }
		if len(l.bytes) + len(r.bytes) > 1500 { continue }
		root, _ := slp.slp_concat(dag, l.root, r.root)
		append(&parts, Text{root, slice.concatenate([][]u8{l.bytes, r.bytes}, context.temp_allocator)})
	}
	return parts[len(parts) - 1]
}

@(test)
test_a002_compressed_boundaries_vs_oracle :: proc(t: ^testing.T) {
	rng := Test_Rng{s = 0xa002_0012_dead_beef}
	alphabet := []rune{'a', 'b', 'A', ' ', '-', 0xE9}
	total, blocked, long_cases, expanded := u64(0), 0, 0, 0
	for ci in 0 ..< 4000 {
		defer free_all(context.temp_allocator)
		dag := slp.slp_dag_init()
		defer slp.slp_dag_destroy(&dag)
		text := random_text(&rng, &dag, alphabet, 1 + int(trng(&rng) % 9))

		opts := DEFAULT_BUILD_OPTIONS
		opts.ascii_case_fold = ci % 3 == 0
		class_lut := ascii_fold_class_lut() if opts.ascii_case_fold else identity_class_lut()
		word_lut := default_word_lut()
		if ci % 4 == 0 { // word classes that do not follow the case folding
			word_lut['A'] = 0
			word_lut['-'] = 1
			opts.custom_word_lut = &word_lut
		}
		limits := DEFAULT_LIMITS
		max_len := 6
		if ci % 5 == 0 { max_len = 70 + ci % 57 } // up to 127 bytes
		if ci % 25 == 0 { max_len = 200 }
		pats := make([dynamic]Pattern, context.temp_allocator)
		for _ in 0 ..< 1 + trng(&rng) % 10 {
			n := 1 + int(trng(&rng) % 5)
			if max_len > 6 && len(pats) < 2 { n = max_len - int(trng(&rng) % 4) }
			if n > len(text.bytes) { continue }
			at := int(trng(&rng) % u64(len(text.bytes) - n + 1))
			body := text.bytes[at:][:n]
			dup := false
			for p in pats { dup |= oracle_eq_folded(&class_lut, p.bytes, body) }
			if !dup { append(&pats, Pattern{bytes = body, id = u32(len(pats) + 1), rule = Boundary_Rule(trng(&rng) % 4)}) }
		}
		if len(pats) == 0 { continue }
		a, berr := build_automaton(pats[:], limits, opts)
		testing.expect_value(t, berr.status, Build_Status.Ok)
		defer automaton_destroy(&a)

		want := oracle_overlapping(pats[:], text.bytes, &class_lut, &word_lut)
		defer delete(want)
		rep, err := slp_scan_ac(&a, &dag, text.root)
		ok := err == .None && rep.match_count == u64(len(want)) && rep.expanded_bytes == u64(len(text.bytes)) && rep.has_first_match == (len(want) > 0)
		if ok && len(want) > 0 {
			ok = Match{start = u32(rep.first_match_start), end = u32(rep.first_match_end), id = rep.first_match_id} == want[0]
		}
		testing.expectf(t, ok, "case %d: got %v, want %d matches", ci, rep, len(want))
		if t.error_count > 0 { return }
		total += rep.match_count
		blocked += 1 if a.has_boundaries else 0
		long_cases += 1 if a.has_boundaries && a.max_pattern_len > 64 && a.max_pattern_len <= SLP_WORD_MAX_PATTERN else 0
		expanded += 1 if a.has_boundaries && a.max_pattern_len > SLP_WORD_MAX_PATTERN else 0
	}
	testing.expectf(t, total > 20_000 && blocked > 2000 && long_cases > 200 && expanded > 50, "weak test: %s", fmt.tprint(total, blocked, long_cases, expanded))
}

// 8 GiB of text in about 40 nodes: the scan must stay proportional to the nodes, not to the text.
@(test)
test_a002_compressed_boundaries_stay_compressed :: proc(t: ^testing.T) {
	dag := slp.slp_dag_init()
	defer slp.slp_dag_destroy(&dag)
	cur, _ := slp.slp_from_runes(&dag, []rune{'a', 'n', 'n', ' ', 'a', 'n', 'n', 'a'})
	for _ in 0 ..< 30 { cur, _ = slp.slp_concat(&dag, cur, cur) }
	text := "ann"
	a, _ := build_automaton([]Pattern{{bytes = transmute([]u8)text, id = 1, rule = .Both_Word}})
	defer automaton_destroy(&a)
	rep, err := slp_scan_ac(&a, &dag, cur)
	testing.expect_value(t, err, Scan_Error.None)
	testing.expect_value(t, rep.expanded_bytes, u64(8) << 30)
	testing.expect_value(t, rep.match_count, u64(1)) // "ann annaann annaann ...": only the first one stands alone
	testing.expect_value(t, rep.first_match_start, u64(0))
	testing.expectf(t, rep.memo_miss < 300, "%d nodes evaluated", rep.memo_miss)
}
