package main

import "core:fmt"
import "core:os"
import win "core:sys/windows"
import "core:time"
import slp "kitsune_origin_slp:."
import df "dragonfly_x:."

Bench_Rng :: struct { s: u64 }
brng :: proc(r: ^Bench_Rng) -> u64 {
	x := r.s
	x ~= x << 13
	x ~= x >> 7
	x ~= x << 17
	r.s = x
	return x
}

get_peak_rss_mib :: proc() -> f64 {
	pmc: win.PROCESS_MEMORY_COUNTERS
	pmc.cb = size_of(pmc)
	if win.GetProcessMemoryInfo(win.GetCurrentProcess(), &pmc, pmc.cb) {
		return f64(pmc.PeakWorkingSetSize) / (1024.0 * 1024.0)
	}
	return 0.0
}

fold_hash :: #force_inline proc "contextless" (acc: ^u64, s, e, id: u32) {
	v := (u64(s) << 32) ~ (u64(e) << 16) ~ u64(id)
	acc^ += v * 0x9e37_79b9_7f4a_7c15
}

cb_hash :: proc(m: df.Match, user: rawptr) -> df.Control {
	acc := (^u64)(user)
	fold_hash(acc, m.start, m.end, m.id)
	return .Continue
}

gen_200k_patterns :: proc() -> ([]df.Pattern, []u8) {
	rng := Bench_Rng{s = 0x2026_1217_beef_cafe}
	mods := [?][]u8{
		transmute([]u8)string("authority"),
		transmute([]u8)string("catalog"),
		transmute([]u8)string("retrieval"),
		transmute([]u8)string("graph"),
		transmute([]u8)string("storage"),
		transmute([]u8)string("runtime"),
		transmute([]u8)string("transport"),
		transmute([]u8)string("kernel"),
	}
	syms := [?][]u8{
		transmute([]u8)string("FastBoundaryEngine"),
		transmute([]u8)string("FoundryAuthorityResolver"),
		transmute([]u8)string("PharosGraphBuilder"),
		transmute([]u8)string("GenesisPostingScanner"),
		transmute([]u8)string("ChrysalisSlabCatalog"),
		transmute([]u8)string("DragonflyWavefront"),
		transmute([]u8)string("OrraeaVaultSnapshot"),
		transmute([]u8)string("KitsuneTraceReader"),
	}

	buf := make([dynamic]u8, 0, 200_000 * 44)
	offs := make([]int, 200_000)
	lens := make([]int, 200_000)
	defer { delete(offs); delete(lens) }

	tmp: [128]u8
	for i in 0..<200_000 {
		m := string(mods[(i / 7) % len(mods)])
		s := string(syms[(i * 3) % len(syms)])
		tnum := brng(&rng) % 100_000
		line := fmt.bprintf(tmp[:], "ns_%03d::%s::%s_%06d_%05d", i % 256, m, s, i, tnum)
		offs[i] = len(buf)
		lens[i] = len(line)
		append(&buf, ..transmute([]u8)line)
	}
	pats := make([]df.Pattern, 200_000)
	for i in 0..<200_000 {
		pats[i] = df.Pattern{bytes = buf[offs[i] : offs[i] + lens[i]], id = u32(i + 1)}
	}
	return pats, buf[:]
}

gen_64_patterns :: proc() -> ([]df.Pattern, []u8) {
	buf := make([dynamic]u8, 0, 64 * 32)
	offs := make([]int, 64)
	lens := make([]int, 64)
	defer { delete(offs); delete(lens) }
	tmp: [64]u8
	for i in 0..<64 {
		line := fmt.bprintf(tmp[:], "fast_pat_%02d_sentinel_%02d", i, (i * 7) % 100)
		offs[i] = len(buf)
		lens[i] = len(line)
		append(&buf, ..transmute([]u8)line)
	}
	pats := make([]df.Pattern, 64)
	for i in 0..<64 {
		pats[i] = df.Pattern{bytes = buf[offs[i] : offs[i] + lens[i]], id = u32(i + 1)}
	}
	return pats, buf[:]
}

gen_haystack_64mb :: proc(pats: []df.Pattern, seed: u64) -> []u8 {
	N :: 64 * 1024 * 1024
	rng := Bench_Rng{s = seed}
	buf := make([]u8, N)
	fillers := transmute([]u8)string("abcdefghijklmnopqrstuvwxyz_ 0123456789 \n")
	tmpl: [8192]u8
	for i in 0..<8192 {
		tmpl[i] = fillers[int(brng(&rng) % u64(len(fillers)))]
	}
	for off := 0; off < N; off += 8192 {
		copy(buf[off : off + 8192], tmpl[:])
	}
	stride := N / 40_000
	for i in 0..<40_000 {
		pos := i * stride + int(brng(&rng) % 512)
		p := pats[int(brng(&rng) % u64(len(pats)))].bytes
		if pos + len(p) <= N {
			copy(buf[pos : pos + len(p)], p)
		}
	}
	return buf
}

run_17gb_slp :: proc() {
	pats := []df.Pattern{
		{bytes = transmute([]u8)string("evt01"),            id = 1},
		{bytes = transmute([]u8)string("01_ok"),            id = 2},
		{bytes = transmute([]u8)string("ok_long_tail_xyz"), id = 3},
		{bytes = transmute([]u8)string("bb"),               id = 4},
		{bytes = transmute([]u8)string("cab"),              id = 5},
		{bytes = transmute([]u8)string("z a"),              id = 6},
	}
	a, berr := df.build_automaton(pats)
	assert(berr.status == .Ok)
	defer df.automaton_destroy(&a)

	dag := slp.slp_dag_init()
	defer slp.slp_dag_destroy(&dag)
	blk := []rune{'e', 'v', 't', '0', '1', '_', 'o', 'k', ' ', 'a', '9', '_', 'z', ' ', 'b', 'b'}
	cur := slp.slp_make_leaf(&dag, blk)
	for _ in 0..<30 {
		nxt, err := slp.slp_concat(&dag, cur, cur)
		assert(err == .None)
		cur = nxt
	}

	t0 := time.now()
	rep, serr := df.slp_scan_ac(&a, &dag, cur)
	ms := time.duration_milliseconds(time.since(t0))
	assert(serr == .None && rep.match_count == (u64(3) << 30))

	fmt.printf(
		`{{"mode":"17gb","expanded_bytes":%d,"match_count":%d,"first_start":%d,"first_end":%d,"first_id":%d,"scan_ms":%.4f,"peak_rss_mib":%.2f}}` + "\n",
		rep.expanded_bytes, rep.match_count, rep.first_match_start, rep.first_match_end, rep.first_match_id, ms, get_peak_rss_mib(),
	)
}

run_main_bench :: proc() {
	pats_200k, buf_200k := gen_200k_patterns()
	defer { delete(pats_200k); delete(buf_200k) }
	pats_64, buf_64 := gen_64_patterns()
	defer { delete(pats_64); delete(buf_64) }

	hay_200k := gen_haystack_64mb(pats_200k, 0xaaaa_bbbb_cccc_dddd)
	defer delete(hay_200k)
	hay_64 := gen_haystack_64mb(pats_64, 0x1111_2222_3333_4444)
	defer delete(hay_64)

	sc := df.scratch_init()
	defer df.scratch_destroy(&sc)

	// 1. Build 200k
	tb0 := time.now()
	dx_200k, berr := df.build_automaton(pats_200k)
	dx_build_ms := time.duration_milliseconds(time.since(tb0))
	assert(berr.status == .Ok)
	defer df.automaton_destroy(&dx_200k)
	dx_st := df.automaton_stats(&dx_200k)

	// 2. Scan 64 MiB (200k patterns): 1-lane & 4-lane MLP (overlapping + leftmost_longest)
	h_s_ov: u64 = 0
	t1 := time.now()
	r_s_ov, _ := df.scan_overlapping_single(&dx_200k, hay_200k, df.UNLIMITED_BUDGET, cb_hash, &h_s_ov)
	s_ov_ms := time.duration_milliseconds(time.since(t1))

	h_m_ov: u64 = 0
	t2 := time.now()
	r_m_ov, _ := df.scan_overlapping_mlp(&dx_200k, hay_200k, &sc, df.UNLIMITED_BUDGET, cb_hash, &h_m_ov)
	m_ov_ms := time.duration_milliseconds(time.since(t2))
	assert(r_s_ov.matches == r_m_ov.matches && h_s_ov == h_m_ov)

	h_s_ll: u64 = 0
	t3 := time.now()
	r_s_ll, _ := df.scan_leftmost_single(&dx_200k, hay_200k, &sc, df.UNLIMITED_BUDGET, cb_hash, &h_s_ll)
	s_ll_ms := time.duration_milliseconds(time.since(t3))

	h_m_ll: u64 = 0
	t4 := time.now()
	r_m_ll, _ := df.scan_leftmost_mlp(&dx_200k, hay_200k, &sc, df.UNLIMITED_BUDGET, cb_hash, &h_m_ll)
	m_ll_ms := time.duration_milliseconds(time.since(t4))
	assert(r_s_ll.matches == r_m_ll.matches && h_s_ll == h_m_ll)

	// 3. Scan 64 MiB (64 patterns, AVX2 Teddy active): 1-lane & 4-lane
	dx_64, b64 := df.build_automaton(pats_64)
	assert(b64.status == .Ok && dx_64.teddy.active)
	defer df.automaton_destroy(&dx_64)

	h_sm1: u64 = 0
	t5 := time.now()
	r_sm1, _ := df.scan_overlapping_single(&dx_64, hay_64, df.UNLIMITED_BUDGET, cb_hash, &h_sm1)
	sm_1_ms := time.duration_milliseconds(time.since(t5))

	h_sm4: u64 = 0
	t6 := time.now()
	r_sm4, _ := df.scan_overlapping_mlp(&dx_64, hay_64, &sc, df.UNLIMITED_BUDGET, cb_hash, &h_sm4)
	sm_4_ms := time.duration_milliseconds(time.since(t6))
	assert(r_sm1.matches == r_sm4.matches && h_sm1 == h_sm4)

	// 4. Adversarial leftmost_longest: {"a", "a^255 b"} on "a^100000 Z"
	p_long := make([]u8, 256); defer delete(p_long)
	for i in 0..<255 { p_long[i] = 'a' }
	p_long[255] = 'b'
	dx_adv, badv := df.build_automaton([]df.Pattern{{bytes = []u8{'a'}, id = 1}, {bytes = p_long, id = 2}})
	assert(badv.status == .Ok)
	defer df.automaton_destroy(&dx_adv)
	adv_hay := make([]u8, 100_001); defer delete(adv_hay)
	for i in 0..<100_000 { adv_hay[i] = 'a' }
	adv_hay[100_000] = 'Z'

	h_adv: u64 = 0
	t7 := time.now()
	r_adv, _ := df.scan_leftmost_single(&dx_adv, adv_hay, &sc, df.UNLIMITED_BUDGET, cb_hash, &h_adv)
	adv_ms := time.duration_milliseconds(time.since(t7))
	assert(r_adv.matches == 100_000)

	// 5. Dynamic 10,000 live updates interleaved with global leftmost_longest queries
	dyn := df.dyn_init()
	defer df.dyn_destroy(&dyn)
	qbuf := make([]u8, 2048); defer delete(qbuf)
	copy(qbuf, hay_200k[:2048])

	dyn_ops_cnt := 0
	dyn_queries := 0
	dyn_rng := Bench_Rng{s = 0x5555_aaaa_1111_9999}
	t8 := time.now()
	live_id := u32(1)
	for step in 0..<10_000 {
		if step % 5 != 4 || live_id <= 10 {
			pat_i := int(brng(&dyn_rng) % 10_000)
			_ = df.dyn_insert(&dyn, pats_200k[pat_i].bytes, live_id)
			live_id += 1
		} else {
			del_id := 1 + u32(brng(&dyn_rng) % u64(live_id - 1))
			_ = df.dyn_delete(&dyn, del_id)
		}
		dyn_ops_cnt += 1
		if step % 50 == 49 {
			dh: u64 = 0
			_, _ = df.dyn_scan_leftmost(&dyn, qbuf, &sc, df.UNLIMITED_BUDGET, cb_hash, &dh)
			dyn_queries += 1
		}
	}
	dyn_10k_ms := time.duration_milliseconds(time.since(t8))

	fmt.printf(
		`{{"mode":"bench","dx_build_ms":%.3f,"dx_slots":%d,"dx_tails":%d,"dx_tail_pool_bytes":%d,"dx_bytes":%d,` +
		`"dx_sparse_ov1_ms":%.3f,"dx_sparse_ov4_ms":%.3f,"dx_sparse_ll1_ms":%.3f,"dx_sparse_ll4_ms":%.3f,` +
		`"sparse_ov_matches":%d,"sparse_ov_hash":%d,"sparse_ll_matches":%d,"sparse_ll_hash":%d,` +
		`"dx_small_ov1_ms":%.3f,"dx_small_ov4_ms":%.3f,"small_matches":%d,"small_hash":%d,` +
		`"dx_adv_ms":%.3f,"adv_hash":%d,"dyn_10k_ms":%.3f,"dyn_ops":%d,"dyn_queries":%d}}` + "\n",
		dx_build_ms, dx_st.dw_slots, dx_st.tail_records, dx_st.tail_pool_bytes, dx_st.retained_bytes,
		s_ov_ms, m_ov_ms, s_ll_ms, m_ll_ms,
		r_s_ov.matches, h_s_ov, r_s_ll.matches, h_s_ll,
		sm_1_ms, sm_4_ms, r_sm1.matches, h_sm1,
		adv_ms, h_adv, dyn_10k_ms, dyn_ops_cnt, dyn_queries,
	)
}

main :: proc() {
	is_17gb := false
	for a in os.args {
		if a == "--mode=17gb" { is_17gb = true }
	}
	if is_17gb {
		run_17gb_slp()
	} else {
		run_main_bench()
	}
}
