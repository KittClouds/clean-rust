package wavefront_ocellus_cli

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:time"
import abi "../../ocellus_abi"
import wo "../src"

Cli_Rng :: struct {
	s: u64,
}

crng_next :: proc(r: ^Cli_Rng) -> u64 {
	r.s += 0x9E37_79B9_7F4A_7C15
	z := r.s
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

write_rune_array_json :: proc(b: ^strings.Builder, rs: []rune) {
	strings.write_byte(b, '[')
	for r, i in rs {
		if i > 0 { strings.write_byte(b, ',') }
		fmt.sbprintf(b, "%d", u32(r))
	}
	strings.write_byte(b, ']')
}

write_u64_array_json :: proc(b: ^strings.Builder, vals: []u64) {
	strings.write_byte(b, '[')
	for v, i in vals {
		if i > 0 { strings.write_byte(b, ',') }
		fmt.sbprintf(b, "%d", v)
	}
	strings.write_byte(b, ']')
}

run_functional :: proc(out_path: string) {
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	// Zero timestamps or timings anywhere in functional receipt (byte-identical double run!).
	strings.write_string(&b, "{\n")
	strings.write_string(&b, "  \"schema\": \"WAVEFRONT-OCELLUS-A001-FUNCTIONAL-RECEIPT-V01\",\n")
	strings.write_string(&b, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	strings.write_string(&b, "  \"attempt\": \"wavefront-ocellus-a001\",\n")
	strings.write_string(&b, "  \"authority\": \"proposed\",\n")
	strings.write_string(&b, "  \"qualification\": \"HOLD\",\n")
	fmt.sbprintf(&b, "  \"hyyro_state_bytes\": %d,\n", size_of(wo.Hyyro_State))
	fmt.sbprintf(&b, "  \"slab_64_bytes\": %d,\n", size_of(wo.Slab_64))
	fmt.sbprintf(&b, "  \"slab_64_align\": %d,\n", align_of(wo.Slab_64))
	fmt.sbprintf(&b, "  \"query_compiled_bytes\": %d,\n", size_of(wo.Query_Compiled))
	fmt.sbprintf(&b, "  \"ocellus_receipt_bytes\": %d,\n", size_of(abi.Ocellus_Receipt))

	// 1. Canonical + deterministic U8/U16/U32 restricted-OSA samples for clean-room Python DP oracle.
	rng := Cli_Rng{s = 0x7700_F001_2026_1220}
	strings.write_string(&b, "  \"osa_samples\": [\n")
	first := true
	emit_osa :: proc(b: ^strings.Builder, first: ^bool, q, k: []rune, w: string, rad: u8, check_split: int) {
		qc, _ := wo.query_compile(q, rad, .Osa)
		st := wo.hyyro_init(qc.len)
		lb_at := u16(0)
		for d in 0 ..< len(k) {
			if d == check_split { lb_at = wo.hyyro_col_min(st, u16(d), qc.len) }
			wo.hyyro_osa_step(&st, &qc, k[d])
		}
		if check_split == len(k) {
			lb_at = wo.hyyro_col_min(st, u16(len(k)), qc.len)
		}
		// Verify 4-way SIMD batch4 matches scalar.
		w_enum: wo.Scalar_Width = .U8
		if w == "U16" { w_enum = .U16 } else if w == "U32" { w_enum = .U32 }
		bbuf: [4 * 32 * 4]u8
		offs := [4]u32{0, 32, 64, 96}
		for lane in 0 ..< 4 { wo.slab_write_scalars(bbuf[:], w_enum, offs[lane], k) }
		bs := wo.hyyro_osa_batch4(&qc, wo.hyyro_init(qc.len), w_enum, bbuf[:], offs, len(k))
		for lane in 0 ..< 4 {
			if bs[lane] != u8(min(st.score, 255)) { os.exit(1) }
		}
		if !first^ { strings.write_string(b, ",\n") }
		first^ = false
		strings.write_string(b, "    ")
		strings.write_byte(b, '{')
		strings.write_string(b, "\"width\":\""); strings.write_string(b, w); strings.write_string(b, "\",\"q\":")
		write_rune_array_json(b, q)
		strings.write_string(b, ",\"k\":")
		write_rune_array_json(b, k)
		fmt.sbprintf(b, ",\"dist\":%d,\"split\":%d,\"lb_at_split\":%d,\"batch4_ok\":true", st.score, check_split, lb_at)
		strings.write_byte(b, '}')
	}

	ca := []rune{'c', 'a'}
	abc := []rune{'a', 'b', 'c'}
	ac := []rune{'a', 'c'}
	emit_osa(&b, &first, ca, abc, "U8", 2, 1)
	emit_osa(&b, &first, ca, ac, "U8", 2, 1)
	emit_osa(&b, &first, []rune{'a', 'b', 'c', 'd'}, []rune{'b', 'a', 'd', 'c'}, "U8", 2, 2)
	emit_osa(&b, &first, []rune{}, []rune{'x', 'y'}, "U8", 2, 0)
	emit_osa(&b, &first, []rune{'x', 'y'}, []rune{}, "U8", 2, 0)
	emit_osa(&b, &first, []rune{0x03B1, 0x03B2, 0x03B3}, []rune{0x03B1, 0x03B3, 0x03B2}, "U16", 2, 1)
	emit_osa(&b, &first, []rune{0x1F980, 0x1F680, 'a'}, []rune{0x1F680, 0x1F980, 'a'}, "U32", 2, 1)

	u8_a := [6]rune{'a', 'b', 'c', 'd', 'e', 'f'}
	u16_a := [6]rune{'a', 'b', 0x03B1, 0x03B2, 0x4E2D, 0x00E9}
	u32_a := [6]rune{'a', 'b', 0x03B1, 0x1F980, 0x1F680, 0x1F525}
	qbuf: [32]rune
	kbuf: [32]rune
	for i in 0 ..< 300 {
		qlen := int(crng_next(&rng) % 21)
		klen := int(crng_next(&rng) % 21)
		w_name := "U8"
		al := u8_a
		if i % 3 == 1 { w_name = "U16"; al = u16_a } else if i % 3 == 2 { w_name = "U32"; al = u32_a }
		for j in 0 ..< qlen { qbuf[j] = al[crng_next(&rng) % 6] }
		for j in 0 ..< klen { kbuf[j] = al[crng_next(&rng) % 6] }
		sp := int(crng_next(&rng) % u64(klen + 1))
		emit_osa(&b, &first, qbuf[:qlen], kbuf[:klen], w_name, u8(i % 3), sp)
	}
	strings.write_string(&b, "\n  ],\n")

	// 2. Dictionary + wavefront queries (incl. work_limit & result_limit truncations) for Python oracle.
	dict_words := []string{
		"", "a", "ab", "abc", "abcd", "abce", "abdc", "ac", "ca", "bac", "cab",
		"dragon", "dragonfly", "drgaonfly", "dragonfy", "dragnofly",
		"alpha", "alphe", "alphi", "alpa", "alpah", "bravo", "charlie", "delta",
		"a1", "a2", "a3", "aa", "ab1", "ba", "bb", "bca", "bcd", "bce",
	}
	tree := wo.art_init()
	defer wo.art_destroy(&tree)
	tx := wo.art_txn_begin(&tree)
	strings.write_string(&b, "  \"dictionary\": [\n")
	for w, i in dict_words {
		rs := make([dynamic]rune, 0, len(w))
		for r in w { append(&rs, r) }
		val := u64(i + 1)
		wo.art_txn_insert(&tx, rs[:], val)
		if i > 0 { strings.write_string(&b, ",\n") }
		strings.write_string(&b, "    ")
		strings.write_byte(&b, '{')
		fmt.sbprintf(&b, "\"id\":%d,\"runes\":", val)
		write_rune_array_json(&b, rs[:])
		strings.write_byte(&b, '}')
		delete(rs)
	}
	wo.art_txn_commit(&tx)
	strings.write_string(&b, "\n  ],\n")

	scratch := wo.wavefront_scratch_create(2048, 2048, wo.SLAB_CAP, 32)
	defer wo.wavefront_scratch_destroy(&scratch)

	queries := []struct {
		q: string, r: u8, wlim: u32, rlim: u32,
	}{
		{"ca", 2, 0, 0},
		{"abc", 2, 0, 0},
		{"abc", 1, 0, 0},
		{"abc", 0, 0, 0},
		{"dragonfly", 2, 0, 0},
		{"dragonfly", 2, 0, 2},
		{"alpha", 2, 0, 3},
		{"alpha", 2, 2, 0},
		{"", 2, 0, 0},
	}
	strings.write_string(&b, "  \"wavefront_queries\": [\n")
	it: wo.Wavefront_Iter
	for qi, idx in queries {
		qrs := make([dynamic]rune, 0, len(qi.q))
		for r in qi.q { append(&qrs, r) }
		qc, _ := wo.query_compile(qrs[:], qi.r, .Osa)
		wo.wavefront_reset(&it, &scratch, tree.root, qc, qi.wlim, qi.rlim)
		if idx > 0 { strings.write_string(&b, ",\n") }
		strings.write_string(&b, "    ")
		strings.write_byte(&b, '{')
		strings.write_string(&b, "\"q\":"); write_rune_array_json(&b, qrs[:])
		fmt.sbprintf(&b, ",\"radius\":%d,\"work_limit\":%d,\"result_limit\":%d,\"matches\":[", qi.r, qi.wlim, qi.rlim)
		mf := true
		for {
			m, has := wo.wavefront_next(&it)
			if !has { break }
			if !mf { strings.write_byte(&b, ',') }
			mf = false
			strings.write_byte(&b, '{')
			fmt.sbprintf(&b, "\"id\":%d,\"dist\":%d", m.value, m.dist)
			strings.write_byte(&b, '}')
		}
		fmt.sbprintf(&b, "],\"status\":\"%v\",\"probe_cost\":%d,\"nodes_popped\":%d,\"slabs_verified\":%d",
			it.status, wo.wavefront_probe_cost(&it), it.nodes_popped, it.slabs_verified)
		strings.write_byte(&b, '}')
		delete(qrs)
	}
	strings.write_string(&b, "\n  ],\n")

	// 3. Structural Diff_Iter sample for clean-room replay check.
	snap_a := wo.snapshot_acquire(&tree, 0)
	tx2 := wo.art_txn_begin(&tree)
	wo.art_txn_insert(&tx2, []rune{'a', 'b', 'c'}, 999)
	wo.art_txn_insert(&tx2, []rune{'n', 'e', 'w'}, 1001)
	_ = wo.art_txn_delete(&tx2, []rune{'b', 'r', 'a', 'v', 'o'})
	wo.art_txn_commit(&tx2)
	snap_b := wo.snapshot_acquire(&tree, 1)
	skipped := 0
	diffs := wo.art_diff(snap_a.root, snap_b.root, &skipped)
	strings.write_string(&b, "  \"diff_sample\": ")
	strings.write_byte(&b, '{')
	fmt.sbprintf(&b, "\"skipped_subtrees\":%d,\"ops\":[", skipped)
	for d, i in diffs {
		if i > 0 { strings.write_byte(&b, ',') }
		strings.write_byte(&b, '{')
		fmt.sbprintf(&b, "\"op\":\"%v\",\"old_val\":%d,\"new_val\":%d,\"key\":", d.op, d.old_val, d.new_val)
		write_rune_array_json(&b, d.key)
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "]}")
	strings.write_string(&b, ",\n")
	wo.diff_destroy(diffs)
	wo.snapshot_release(&tree, snap_a)
	wo.snapshot_release(&tree, snap_b)

	// 4. flight_moments (Blowup #5) deterministic checks.
	fm_tree := wo.art_init(); defer wo.art_destroy(&fm_tree)
	ftx0 := wo.art_txn_begin(&fm_tree)
	wo.art_txn_insert(&ftx0, []rune{'a'}, 1)
	wo.art_txn_insert(&ftx0, []rune{'a', 'b'}, 2)
	wo.art_txn_insert(&ftx0, []rune{'a', 'b', 'c'}, 3)
	wo.art_txn_insert(&ftx0, []rune{'a', 'b', 'c', 'd', 'e', 'f'}, 6)
	wo.art_txn_commit(&ftx0)
	fs_pre := wo.snapshot_acquire(&fm_tree, 0)
	fse := sync.atomic_load_explicit(&fm_tree.global_stat_ep, .Acquire)
	pend := wo.Pending_Mutation{active = true, hop_depth_d = 5}
	fg := wo.Flight_Guard{pinned_stat_epoch = fse, current_stat_epoch = fse, pending = pend}
	fq, _ := wo.query_compile([]rune{'a', 'b'}, 2, .Osa)
	fout_pre: [16]wo.Wavefront_Match
	fout_post: [16]wo.Wavefront_Match
	fr_ok := wo.flight_moments_read_bounded(&fm_tree, fs_pre, fg, fq, 3, []rune{'a'}, &scratch, fout_pre[:])
	fr_d := wo.flight_moments_read_bounded(&fm_tree, fs_pre, fg, fq, 5, []rune{'a'}, &scratch, fout_pre[:])
	ftx1 := wo.art_txn_begin(&fm_tree)
	wo.art_txn_insert(&ftx1, []rune{'a', 'b', 'c', 'd', 'e', 'g'}, 7)
	wo.art_txn_commit(&ftx1, false)
	fs_post := wo.snapshot_acquire(&fm_tree, 1)
	fg_done := wo.Flight_Guard{pinned_stat_epoch = fse, current_stat_epoch = fse}
	fr_post := wo.flight_moments_read_bounded(&fm_tree, fs_post, fg_done, fq, 3, []rune{'a'}, &scratch, fout_post[:])
	fm_eq := fr_ok.allowed && fr_post.allowed && fr_ok.matches_emitted == fr_post.matches_emitted
	if fm_eq {
		for i in 0 ..< int(fr_ok.matches_emitted) {
			if fout_pre[i] != fout_post[i] { fm_eq = false; break }
		}
	}
	ftx2 := wo.art_txn_begin(&fm_tree)
	wo.art_txn_insert(&ftx2, []rune{'a', 'x'}, 9)
	wo.art_txn_commit(&ftx2, true)
	fr_drift := wo.flight_moments_read_bounded(&fm_tree, fs_post, fg, fq, 2, []rune{'a'}, &scratch, fout_pre[:])
	wo.snapshot_release(&fm_tree, fs_pre)
	wo.snapshot_release(&fm_tree, fs_post)

	strings.write_string(&b, "  \"flight_moments\": ")
	strings.write_byte(&b, '{')
	fmt.sbprintf(&b, "\"allowed_k3_lt_d5\":%v,\"bit_identical_pre_post\":%v,\"refused_k5_ge_d5\":%v,\"refused_stat_drift\":%v",
		fr_ok.allowed, fm_eq, !fr_d.allowed && fr_d.reason == .Refused_Depth_At_Or_Beyond_D, !fr_drift.allowed && fr_drift.reason == .Refused_Global_Stat_Drift)
	strings.write_string(&b, "},\n")

	// 5. TwoCell ACL (Blowup #2) negative control.
	w0 := wo.art_init(); defer wo.art_destroy(&w0)
	w1 := wo.art_init(); defer wo.art_destroy(&w1)
	txw0 := wo.art_txn_begin(&w0)
	txw1 := wo.art_txn_begin(&w1)
	for s in ([]string{"alpha", "alphe", "alphi", "bravo"}) {
		rs := make([dynamic]rune, 0, len(s)); for r in s { append(&rs, r) }
		wo.art_txn_insert_region(&txw0, rs[:], 1, 0x1)
		wo.art_txn_insert_region(&txw1, rs[:], 1, 0x1)
		delete(rs)
	}
	wo.art_txn_insert_region(&txw1, []rune{'v', 'w', 'x', 'y', 'z', '1', '2', '3'}, 999, 0x2)
	wo.art_txn_commit(&txw0); wo.art_txn_commit(&txw1)
	tc_q, _ := wo.query_compile([]rune{'v', 'w', 'x', 'y', 'z', '1', '2'}, 2, .Osa)
	ti0, ti1: wo.Wavefront_Iter
	wo.wavefront_reset(&ti0, &scratch, w0.root, tc_q)
	for { _, has := wo.wavefront_next(&ti0); if !has { break } }
	w0_slabs := ti0.slabs_verified
	wo.wavefront_reset(&ti1, &scratch, w1.root, tc_q)
	for { _, has := wo.wavefront_next(&ti1); if !has { break } }
	w1_slabs := ti1.slabs_verified
	v_ok := wo.TwoCell_View{permitted_view_p = 0x1, consult_region_r = 0x1, hidden_cells = 0x2, strict_acl = true}
	wo.wavefront_reset(&ti1, &scratch, w1.root, tc_q, 0, 0, &v_ok)
	blocked_cost := wo.wavefront_probe_cost(&ti1)
	blocked_ok := ti1.status == .Refused_Acl && ti1.acl_blocked_nodes == 1 && blocked_cost == 0
	strings.write_string(&b, "  \"twocell_acl\": ")
	strings.write_byte(&b, '{')
	fmt.sbprintf(&b, "\"unguarded_w0_slabs\":%d,\"unguarded_w1_slabs\":%d,\"leak_demonstrated\":%v,\"guarded_blocked_fail_closed\":%v",
		w0_slabs, w1_slabs, w0_slabs != w1_slabs, blocked_ok)
	strings.write_string(&b, "},\n")

	// 6. NB2-G1 S_256 + epoch_offset=4096 invariance check.
	c0 := abi.Causal_Stamp{source_epoch = 10, available_epoch = 12, origin_root = 0xAA55}
	cs := abi.Causal_Stamp{source_epoch = 4106, available_epoch = 4108, origin_root = 0xAA55}
	nb2_ok := true
	for i in 0 ..< 256 {
		pi := u64((i * 197 + 73) & 255) + 10_000
		pj := u64(((i + 1) * 197 + 73) & 255) + 10_000
		ra, oka := wo.wavefront_compare_matches_epistemic(u64(i + 1), 1.0, 1.0, u64(((i + 1) & 255) + 1), 1.0, 1.0, c0, 0, 5, 0x1)
		rb, okb := wo.wavefront_compare_matches_epistemic(pi, 1.0, 1.0, pj, 1.0, 1.0, cs, 0, 5, 0x1)
		if !oka || !okb || ra.identity != .Confirmed_Tie || rb.identity != .Confirmed_Tie || rb.available_epoch != ra.available_epoch + 4096 {
			nb2_ok = false
			break
		}
		rb.available_epoch -= 4096
		if !abi.ocellus_epistemic_equal(ra, rb) { nb2_ok = false; break }
	}
	fmt.sbprintf(&b, "  \"nb2_g1_s256_epoch4096_ok\": %v\n", nb2_ok)
	strings.write_string(&b, "}\n")

	if os.write_entire_file_from_bytes(out_path, transmute([]u8)strings.to_string(b)) != nil {
		os.exit(1)
	}
}

build_synthetic_keys :: proc(n_keys: int) -> [][]rune {
	rng := Cli_Rng{s = 0xCAFE_BEEF_2026_1220}
	keys := make([][]rune, n_keys)
	for i in 0 ..< n_keys {
		// Deterministic unique 12-scalar ASCII identifiers grouped into natural prefix clusters.
		k := make([]rune, 12)
		x := i
		for p in 0 ..< 6 {
			k[p] = rune('a' + (x % 26))
			x /= 26
		}
		for p in 6 ..< 12 {
			k[p] = rune('a' + (crng_next(&rng) % 26))
		}
		keys[i] = k
	}
	return keys
}

run_bench :: proc(mode: string, n_keys: int, radius: int, iters: int) {
	if n_keys <= 0 || radius < 0 || radius > 2 || iters <= 0 { os.exit(2) }
	keys := build_synthetic_keys(n_keys)
	defer { for k in keys { delete(k) }; delete(keys) }

	// Pick 16 deterministic query keys (mix of exact hits + 1-edit/2-edit perturbations).
	queries: [16][12]rune
	for qi in 0 ..< 16 {
		src := keys[(qi * (n_keys / 16)) % n_keys]
		for j in 0 ..< 12 { queries[qi][j] = src[j] }
		if qi % 2 == 1 {
			// Adjacent transposition (OSA = 1!)
			queries[qi][7], queries[qi][8] = queries[qi][8], queries[qi][7]
		}
	}

	samples := make([]f64, iters); defer delete(samples)
	sink := u64(0)
	matches_total := u64(0)
	probe_cost_total := u64(0)
	skipped_total := u64(0)

	switch mode {
	case "flat_slab":
		flat := wo.flat_slab_init(); defer wo.flat_slab_destroy(&flat)
		for k, i in keys { wo.flat_slab_insert(&flat, k, u64(i + 1)) }
		sbuf: [wo.SLAB_CAP]wo.Slab_Match
		// Warmup
		qc0, _ := wo.query_compile(queries[0][:], u8(radius), .Osa)
		mc, _, _, ck := wo.flat_slab_query_count(&flat, &qc0, sbuf[:])
		sink ~= ck + u64(mc)
		for it in 0 ..< iters {
			qc, _ := wo.query_compile(queries[it & 15][:], u8(radius), .Osa)
			t0 := time.tick_now()
			cnt, surv, _, cks := wo.flat_slab_query_count(&flat, &qc, sbuf[:])
			dur := time.tick_since(t0)
			samples[it] = f64(time.duration_nanoseconds(dur)) / 1000.0
			matches_total += u64(cnt)
			probe_cost_total += u64(len(flat.slabs) + int(surv))
			sink ~= cks
		}

	case "wavefront_art":
		tree := wo.art_init(); defer wo.art_destroy(&tree)
		tx := wo.art_txn_begin(&tree)
		for k, i in keys { wo.art_txn_insert(&tx, k, u64(i + 1)) }
		wo.art_txn_commit(&tx)
		scratch := wo.wavefront_scratch_create(32768, 32768, wo.SLAB_CAP, 0)
		defer wo.wavefront_scratch_destroy(&scratch)
		it_w: wo.Wavefront_Iter
		// Warmup
		qc0, _ := wo.query_compile(queries[0][:], u8(radius), .Osa)
		wo.wavefront_reset(&it_w, &scratch, tree.root, qc0)
		for { m, has := wo.wavefront_next(&it_w); if !has { break }; sink ~= m.value }
		for it in 0 ..< iters {
			qc, _ := wo.query_compile(queries[it & 15][:], u8(radius), .Osa)
			t0 := time.tick_now()
			wo.wavefront_reset(&it_w, &scratch, tree.root, qc)
			cnt := u64(0)
			for {
				m, has := wo.wavefront_next(&it_w)
				if !has { break }
				cnt += 1
				sink ~= m.value + u64(m.dist) * 0x9e37
			}
			dur := time.tick_since(t0)
			samples[it] = f64(time.duration_nanoseconds(dur)) / 1000.0
			matches_total += cnt
			probe_cost_total += u64(wo.wavefront_probe_cost(&it_w))
		}

	case "prefix":
		tree := wo.art_init(); defer wo.art_destroy(&tree)
		tx := wo.art_txn_begin(&tree)
		for k, i in keys { wo.art_txn_insert(&tx, k, u64(i + 1)) }
		wo.art_txn_commit(&tx)
		for it in 0 ..< iters {
			pfx := queries[it & 15][:4]
			t0 := time.tick_now()
			cnt, ck := wo.art_prefix_scan(tree.root, pfx, 0)
			dur := time.tick_since(t0)
			samples[it] = f64(time.duration_nanoseconds(dur)) / 1000.0
			matches_total += u64(cnt)
			sink ~= ck
		}

	case "range":
		tree := wo.art_init(); defer wo.art_destroy(&tree)
		tx := wo.art_txn_begin(&tree)
		for k, i in keys { wo.art_txn_insert(&tx, k, u64(i + 1)) }
		wo.art_txn_commit(&tx)
		lo_k := [4]rune{'a', 'a', 'a', 'a'}
		hi_k := [4]rune{'d', 'z', 'z', 'z'}
		for it in 0 ..< iters {
			t0 := time.tick_now()
			cnt, ck := wo.art_range_scan(tree.root, lo_k[:], hi_k[:], 256)
			dur := time.tick_since(t0)
			samples[it] = f64(time.duration_nanoseconds(dur)) / 1000.0
			matches_total += u64(cnt)
			sink ~= ck
		}

	case "diff":
		tree := wo.art_init(); defer wo.art_destroy(&tree)
		tx := wo.art_txn_begin(&tree)
		for k, i in keys { wo.art_txn_insert(&tx, k, u64(i + 1)) }
		wo.art_txn_commit(&tx)
		snap_a := wo.snapshot_acquire(&tree, 0)
		defer wo.snapshot_release(&tree, snap_a)
		tx2 := wo.art_txn_begin(&tree)
		for j in 0 ..< 16 {
			wo.art_txn_insert(&tx2, keys[(j * 17) % n_keys], u64(9_000_000 + j))
		}
		wo.art_txn_commit(&tx2)
		snap_b := wo.snapshot_acquire(&tree, 1)
		defer wo.snapshot_release(&tree, snap_b)
		for it in 0 ..< iters {
			sk := 0
			t0 := time.tick_now()
			diffs := wo.art_diff(snap_a.root, snap_b.root, &sk)
			dur := time.tick_since(t0)
			samples[it] = f64(time.duration_nanoseconds(dur)) / 1000.0
			matches_total += u64(len(diffs))
			skipped_total += u64(sk)
			sink ~= u64(len(diffs) + sk)
			wo.diff_destroy(diffs)
		}

	case:
		os.exit(2)
	}

	slice.sort(samples)
	fmt.print("{")
	fmt.printf(
		"\"mode\":\"%s\",\"n_keys\":%d,\"radius\":%d,\"iters\":%d,\"p50_us\":%.3f,\"p95_us\":%.3f,\"p99_us\":%.3f,\"matches_mean\":%.3f,\"probe_cost_mean\":%.3f,\"skipped_subtrees_mean\":%.3f,\"sink\":%d",
		mode, n_keys, radius, iters,
		samples[len(samples) / 2],
		samples[(len(samples) * 95) / 100],
		samples[(len(samples) * 99) / 100],
		f64(matches_total) / f64(iters),
		f64(probe_cost_total) / f64(iters),
		f64(skipped_total) / f64(iters),
		sink,
	)
	fmt.println("}")
}

main :: proc() {
	args := os.args
	if len(args) >= 3 && args[1] == "--functional" {
		run_functional(args[2])
		return
	}
	if len(args) >= 6 && args[1] == "--bench" {
		n_keys, _ := strconv.parse_int(args[3])
		radius, _ := strconv.parse_int(args[4])
		iters, _ := strconv.parse_int(args[5])
		run_bench(args[2], n_keys, radius, iters)
		return
	}
	os.exit(2)
}
