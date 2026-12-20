package syve_resolve

// Gates R4-K1 and R4-K2.

import "core:encoding/json"
import "core:fmt"
import "core:math"
import "core:mem"
import vmem "core:mem/virtual"
import "core:os"
import "core:strings"
import "core:testing"
import sy "../../syve/src"
import sw "../../syve-weave/src"

// ── helpers ──────────────────────────────────────────────────────────────────

Str_Pool :: struct {
	items: [dynamic]string,
}

pool_add :: proc(p: ^Str_Pool, s: string) -> string {
	append(&p.items, s)
	return s
}

pool_fmt :: proc(p: ^Str_Pool, format: string, args: ..any) -> string {
	return pool_add(p, fmt.aprintf(format, ..args))
}

pool_destroy :: proc(p: ^Str_Pool) {
	for s in p.items do delete(s)
	delete(p.items)
}

pool_join :: proc(p: ^Str_Pool, words: []string, sep := " ", suffix := ".") -> string {
	b := strings.builder_make()
	for w, i in words {
		if i > 0 do strings.write_string(&b, sep)
		strings.write_string(&b, w)
	}
	strings.write_string(&b, suffix)
	return pool_add(p, strings.to_string(b))
}

xorshift :: proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x ~= x << 13
	x ~= x >> 7
	x ~= x << 17
	s^ = x
	return x
}

// Stem-safe synthetic word: prefix + two letters + 'k'
syn_word :: proc(p: ^Str_Pool, prefix: string, i: int) -> string {
	return pool_fmt(p, "%s%c%ck", prefix, rune('a' + (i / 26) % 26), rune('a' + i % 26))
}

body_doc :: proc(body: string, acl: u64 = max(u64)) -> Resolve_Corpus_Input {
	d := Resolve_Corpus_Input{acl_mask = acl}
	d.fields[sy.MAX_FIELDS - 1] = body
	return d
}

in01 :: proc "contextless" (x: f32) -> bool {
	return !math.is_nan(x) && x >= 0 && x <= 1
}

new_ws :: proc(n: int) -> ^Resolve_Workspace {
	ws := new(Resolve_Workspace)
	resolve_workspace_init(ws, u32(n))
	return ws
}

free_ws :: proc(ws: ^Resolve_Workspace) {
	resolve_workspace_destroy(ws)
	free(ws)
}

// ── R4-K1 ────────────────────────────────────────────────────────────────────

@(test)
test_k1_coordinates_bounded_and_ring2_parity :: proc(t: ^testing.T) {
	pool: Str_Pool
	defer pool_destroy(&pool)
	vocab := make([]string, 160)
	defer delete(vocab)
	for i in 0 ..< len(vocab) do vocab[i] = syn_word(&pool, "vo", i)
	rng: u64 = 0x5EED_2026_A022
	docs := make([]Resolve_Corpus_Input, 300)
	defer delete(docs)
	words := make([dynamic]string, 0, 64)
	defer delete(words)
	for i in 0 ..< len(docs) {
		clear(&words)
		n := 5 + int(xorshift(&rng) % 36)
		for _ in 0 ..< n do append(&words, vocab[int(xorshift(&rng) % 160)])
		docs[i] = body_doc(pool_join(&pool, words[:]))
		docs[i].fields[0] = vocab[int(xorshift(&rng) % 160)]
	}
	queries := make([]string, 200)
	defer delete(queries)
	for qi in 0 ..< len(queries) {
		clear(&words)
		n := 1 + int(xorshift(&rng) % 12)
		for _ in 0 ..< n {
			if xorshift(&rng) % 5 == 0 {
				append(&words, syn_word(&pool, "zq", int(xorshift(&rng) % 300)))
			} else {
				append(&words, vocab[int(xorshift(&rng) % 160)])
			}
		}
		queries[qi] = pool_join(&pool, words[:], " ", "")
	}
	profiles := [2]Resolve_Profile{PROFILE_R2_E_ZFBXQ_RIDF, PROFILE_R2_B_OLXQ}
	c := new(Resolve_Corpus)
	defer free(c)
	testing.expect(t, resolve_corpus_build(c, docs, .ZF_BXQ_Plus, false), "corpus build")
	defer resolve_corpus_destroy(c)
	ws := new_ws(len(docs))
	defer free_ws(ws)
	bad := 0
	parity_bad := 0
	states: [3]int
	for prof, pi in profiles {
		resolve_corpus_retune(c, prof.scorer)
		for q in queries {
			plan := sw.weave_compile_query(c.ctx.weave, q, prof.cov_cfg)
			st: Resolve_Stats
			_ = resolve_query(&c.ctx, ws, &plan, q, prof, max(u64), .R4_D, &st)
			v := st.diag
			if !(in01(v.s_vis_hat) && in01(v.c_full) && in01(v.u_rare) && in01(v.delta_12) && in01(v.clarity_1) && in01(v.top2_c_full) && in01(v.u_oov)) do bad += 1
			states[int(v.state)] += 1
			// Exact Ring 2 replica: probe evaluation reproduces Pass-1 score bits.
			for h in ws.pass1[:min(len(ws.pass1), 16)] {
				d := c.ctx.weave.core.ext_to_int[h.doc_id]
				ev := eval_doc_ring2(c.ctx.weave, ws, &plan, prof, d)
				if transmute(u32)ev.s_r2 != transmute(u32)h.score do parity_bad += 1
			}
			_ = pi
		}
	}
	fmt.printfln("[R4-K1] coordinates: %d queries x 2 profiles, out-of-range=%d, ring2 parity mismatches=%d, states INS/SUF/PG=%v", len(queries), bad, parity_bad, states)
	testing.expect(t, bad == 0, "all five coordinates and descriptive top2_c_full lie in [0,1]")
	testing.expect(t, parity_bad == 0, "probe evaluation reproduces Ring 2 score bits exactly")
}

@(test)
test_k1_shift_invariance_under_negative_priors :: proc(t: ^testing.T) {
	base := [5]f32{9.5, 9.25, 8.0, 7.75, 2.0}
	s_pos: f32 = 6.0
	t_q: f32 = 0.5
	d0, c0 := diag_delta_clarity(base[:], s_pos, t_q)
	shifts := [5]f32{-1.0, -8.0, -32.5, -100.25, -1024.0}
	exact := 0
	for sh in shifts {
		sc: [5]f32
		for v, i in base do sc[i] = v + sh
		d1, c1 := diag_delta_clarity(sc[:], s_pos, t_q)
		if transmute(u32)d1 == transmute(u32)d0 && transmute(u32)c1 == transmute(u32)c0 do exact += 1
	}
	testing.expect(t, exact == len(shifts), "delta_12 and clarity_1 are bit-exactly invariant under a common negative prior shift")
	testing.expect(t, in01(d0) && in01(c0), "bounded")
	// Single-hit / zero-hit conventions
	one := [1]f32{-3.0}
	d, cl := diag_delta_clarity(one[:], 0, 1)
	testing.expect(t, d == 1 && cl == 1, "hits==1 -> delta_12 = 1, clarity_1 = 1")
	d, cl = diag_delta_clarity(nil, 0, 1)
	testing.expect(t, d == 0 && cl == 0, "hits==0 -> 0, 0")

	// Real MLM-QLD (ZF_BXQ) priors are negative: s_vis_hat uses the prior-free positive part.
	pool: Str_Pool
	defer pool_destroy(&pool)
	docs := make([]Resolve_Corpus_Input, 12)
	defer delete(docs)
	for i in 0 ..< len(docs) {
		words := make([dynamic]string, 0, 32, context.temp_allocator)
		append(&words, "pivotk")
		for j in 0 ..< 3 + 2 * i do append(&words, syn_word(&pool, "fl", j))
		docs[i] = body_doc(pool_join(&pool, words[:]))
	}
	c := new(Resolve_Corpus)
	defer free(c)
	testing.expect(t, resolve_corpus_build(c, docs, .ZF_BXQ_Plus, false), "build")
	defer resolve_corpus_destroy(c)
	ws := new_ws(len(docs))
	defer free_ws(ws)
	plan := sw.weave_compile_query(c.ctx.weave, "pivotk", PROFILE_R2_E_ZFBXQ_RIDF.cov_cfg)
	st: Resolve_Stats
	_ = resolve_query(&c.ctx, ws, &plan, "pivotk", PROFILE_R2_E_ZFBXQ_RIDF, max(u64), .R4_D, &st)
	testing.expect(t, len(ws.pass1) > 1 && ws.pass1[0].score < st.diag.s_pos_1, "MLM-QLD prior is negative: S_R2(d1) < S_R2+(d1)")
	testing.expect(t, in01(st.diag.s_vis_hat) && st.diag.s_vis_hat > 0, "s_vis_hat from the positive part")
	free_all(context.temp_allocator)
}

// F1 detector: a query with one corpus-absent entity must never route SUFFICIENT.
check_corpus_absent_never_sufficient :: proc(faults: Resolve_Faults) -> (ok: bool, state: Router_State, v: Diagnostic_Vector) {
	pool: Str_Pool
	defer pool_destroy(&pool)
	n := 64
	docs := make([]Resolve_Corpus_Input, n)
	defer delete(docs)
	rare := [5]string{"raraok", "rarbok", "rarcok", "rardok", "rarfok"}
	comm := [4]string{"commak", "commbk", "commck", "commdk"}
	for i in 0 ..< n {
		words := make([dynamic]string, 0, 32, context.temp_allocator)
		if i == 0 do for r in rare do append(&words, r)
		if i >= 1 && i <= 11 do for cw in comm do append(&words, cw)
		for j in 0 ..< 4 + i % 5 do append(&words, syn_word(&pool, "fl", (i * 7 + j) % 300))
		docs[i] = body_doc(pool_join(&pool, words[:]))
	}
	c := new(Resolve_Corpus)
	defer free(c)
	if !resolve_corpus_build(c, docs, .O_LXQ_Plus, false) do return false, .Insufficient, {}
	defer resolve_corpus_destroy(c)
	ws := new_ws(n)
	defer free_ws(ws)
	ws.faults = faults
	q := "raraok rarbok rarcok rardok rarfok commak commbk commck commdk zzabsentk"
	plan := sw.weave_compile_query(c.ctx.weave, q, PROFILE_R2_B_OLXQ.cov_cfg)
	st: Resolve_Stats
	_ = resolve_query(&c.ctx, ws, &plan, q, PROFILE_R2_B_OLXQ, max(u64), .R4_D, &st)
	free_all(context.temp_allocator)
	return st.diag.state != .Sufficient, st.diag.state, st.diag
}

@(test)
test_k1_uoov_drives_corpus_absent_to_insufficient :: proc(t: ^testing.T) {
	pool: Str_Pool
	defer pool_destroy(&pool)
	docs := make([]Resolve_Corpus_Input, 40)
	defer delete(docs)
	for i in 0 ..< len(docs) {
		words := make([dynamic]string, 0, 16, context.temp_allocator)
		append(&words, "reportk")
		for j in 0 ..< 5 do append(&words, syn_word(&pool, "fl", (i * 5 + j) % 200))
		docs[i] = body_doc(pool_join(&pool, words[:]))
	}
	c := new(Resolve_Corpus)
	defer free(c)
	testing.expect(t, resolve_corpus_build(c, docs, .ZF_BXQ_Plus, false), "build")
	defer resolve_corpus_destroy(c)
	ws := new_ws(len(docs))
	defer free_ws(ws)
	absent := [4]string{"zorblaxk quuxifierk frobnicatk reportk", "anchorzk precheckzk verdictzk certzk", "zzonek", "reportk zzonek zztwok zzthreek zzfourk"}
	ins := 0
	for q in absent {
		plan := sw.weave_compile_query(c.ctx.weave, q, PROFILE_R2_E_ZFBXQ_RIDF.cov_cfg)
		st: Resolve_Stats
		_ = resolve_query(&c.ctx, ws, &plan, q, PROFILE_R2_E_ZFBXQ_RIDF, max(u64), .R4_Full, &st)
		if st.diag.state == .Insufficient && st.abstained do ins += 1
		fmt.printfln("[R4-K1] corpus-absent %q -> %v u_oov=%.3f u_rare=%.3f c_full=%.3f", q, st.diag.state, st.diag.u_oov, st.diag.u_rare, st.diag.c_full)
	}
	testing.expect(t, ins == len(absent), "U_OOV drives corpus-absent queries to INSUFFICIENT (abstain, RM3 skipped)")
	ok, state, v := check_corpus_absent_never_sufficient({})
	fmt.printfln("[R4-K1] one-entity-absent control -> %v (c_full=%.4f u_rare=%.4f u_oov=%.4f delta=%.3f)", state, v.c_full, v.u_rare, v.u_oov, v.delta_12)
	testing.expect(t, ok, "one corpus-absent entity never routes SUFFICIENT")
	free_all(context.temp_allocator)
}

// RM3 fixture: query terms alphq/betaq, ineligible uniqk (df=1) and commz (df/N = 0.5),
// eligible goodxk/goodyk, ACL-hidden hidexk carrier doc.
Rm3_Fixture :: struct {
	pool: Str_Pool,
	docs: []Resolve_Corpus_Input,
	c:    Resolve_Corpus,
}

rm3_fixture_build :: proc(f: ^Rm3_Fixture) -> bool {
	n := 40
	f.docs = make([]Resolve_Corpus_Input, n)
	for i in 0 ..< n {
		words := make([dynamic]string, 0, 64, context.temp_allocator)
		if i < 5 {
			for _ in 0 ..< 5 - i do append(&words, "alphqk")
			append(&words, "betaqk")
		}
		if i == 0 do append(&words, "uniqk")
		if i % 2 == 0 do append(&words, "commzk")
		if i == 0 || i == 1 || i == 10 || i == 11 {
			append(&words, "goodxk")
			append(&words, "goodyk")
		}
		if i == 0 do append(&words, "hidexk")
		if i == 20 do for _ in 0 ..< 6 do append(&words, "hidexk")
		for j in 0 ..< 3 + i % 4 do append(&words, syn_word(&f.pool, "fl", (i * 3 + j) % 120))
		acl: u64 = 1 if i != 20 else 2
		f.docs[i] = body_doc(pool_join(&f.pool, words[:]), acl)
	}
	free_all(context.temp_allocator)
	return resolve_corpus_build(&f.c, f.docs, .ZF_BXQ_Plus, false)
}

rm3_fixture_destroy :: proc(f: ^Rm3_Fixture) {
	resolve_corpus_destroy(&f.c)
	delete(f.docs)
	pool_destroy(&f.pool)
}

// F2 detector: Pass 2 must leave every Pass-1 candidate's S_R2 bits, C_info and prior_weight unchanged.
check_pass2_prior_invariance :: proc(faults: Resolve_Faults) -> (ok: bool, m: int) {
	f := new(Rm3_Fixture)
	defer free(f)
	if !rm3_fixture_build(f) do return false, 0
	defer rm3_fixture_destroy(f)
	ws := new_ws(len(f.docs))
	defer free_ws(ws)
	ws.faults = faults
	prof := PROFILE_R2_E_ZFBXQ_RIDF
	q := "alphqk betaqk"
	plan := sw.weave_compile_query(f.c.ctx.weave, q, prof.cov_cfg)
	_ = resolve_pass1(&f.c.ctx, ws, &plan, prof, 1)
	diag := resolve_diagnose(&f.c.ctx, ws, &plan, prof, ws.pass1[:])
	before: [R4_K_P]Doc_Eval
	for h, i in ws.pass1 do before[i] = eval_doc_ring2(f.c.ctx.weave, ws, &plan, prof, f.c.ctx.weave.core.ext_to_int[h.doc_id])
	pw_before := plan.sum_vis_group_mult
	stats: Rm3_Stats
	m = rm3_select_terms(&f.c.ctx, ws, &plan, diag.t_q, false, &stats)
	if m == 0 || !rm3_pass2(&f.c.ctx, ws, &plan, prof, 1, &stats) do return false, m
	ok = plan.sum_vis_group_mult == pw_before
	for c in ws.cands {
		if !c.in_pass1 do continue
		for h, i in ws.pass1 {
			if h.doc_id != c.ext_id do continue
			delta_c := c.c_info - before[i].c_info
			if delta_c != 0.0 do ok = false
			if transmute(u32)c.s_r2 != transmute(u32)h.score do ok = false
		}
	}
	return ok, m
}

@(test)
test_k1_info_rm3_rules_acl_and_dual_channel :: proc(t: ^testing.T) {
	f := new(Rm3_Fixture)
	defer free(f)
	testing.expect(t, rm3_fixture_build(f), "fixture")
	defer rm3_fixture_destroy(f)
	ws := new_ws(len(f.docs))
	defer free_ws(ws)
	prof := PROFILE_R2_E_ZFBXQ_RIDF
	q := "alphqk betaqk"
	plan := sw.weave_compile_query(f.c.ctx.weave, q, prof.cov_cfg)
	st: Resolve_Stats
	ranked := resolve_query(&f.c.ctx, ws, &plan, q, prof, 1, .R4_R_Always, &st)
	idx := &f.c.ctx.weave.core
	testing.expect(t, st.pass2_used && ws.rm3_m > 0, "RM3 Pass 2 ran")
	n_f := f32(idx.num_docs)
	rules_ok := true
	saw_good := false
	for i in 0 ..< ws.rm3_m {
		tm := &idx.terms[ws.rm3_terms[i].term_id]
		if tm.df < 2 || f32(tm.df) / n_f > 0.25 do rules_ok = false
		if rm3_is_orig(ws, ws.rm3_terms[i].term_id) do rules_ok = false
		if tm.term_hash == idx.terms[f.c.ctx.weave.ns_term_map[sw.ns_hash64(sw.NS_LITERAL, transmute([]u8)string("goodxk"))]].term_hash do saw_good = true
	}
	sum: f32 = 0
	for i in 0 ..< ws.rm3_m do sum += ws.rm3_terms[i].q_weight
	testing.expect(t, rules_ok, "every RM3 term has df >= 2, df/N <= 0.25 and is outside G_orig")
	testing.expect(t, saw_good, "eligible co-occurring term selected")
	testing.expect(t, abs(sum - 1) < 1e-5, "q_t normalised")
	hidden_seen := false
	for h in ranked do if h.doc_id == 20 do hidden_seen = true
	for h in ws.pass2 do if h.doc_id == 20 do hidden_seen = true
	testing.expect(t, !hidden_seen, "Pass 2 enforces ACLs: the ACL-hidden carrier doc never appears")
	ok, _ := check_pass2_prior_invariance({})
	testing.expect(t, ok, "Pass 2 changes Pass-1 C_info and prior_weight by exactly 0.0 and preserves S_R2 bits")
	fmt.printfln("[R4-K1] RM3 m=%d kappa=%.4f new_candidates=%d", ws.rm3_m, st.rm3.kappa, st.rm3.new_candidates)
}

RB_NEAR_A :: "The quarterly harbor survey recorded silt depth along the northern channel and found that dredging crews had cleared the inner basin before the spring tide while the outer breakwater still showed minor cracking near the lighthouse footing."
RB_NEAR_B :: "The quarterly harbor survey recorded silt depth along the northern channel and found that dredging crews had cleared the inner basin before the spring tide while the outer breakwater still showed minor cracking near the lighthouse foundation."
RB_BRIDGE_Q :: "kestrel relay station alpha"
RB_BRIDGE_A :: "The kestrel relay station alpha uplink is owned by dana."
RB_BRIDGE_B :: "The kestrel relay station alpha uplink was launched in march."

check_bridging_entity_low_redundancy :: proc(faults: Resolve_Faults) -> (ok: bool, red: f32) {
	ws := new(Resolve_Workspace)
	defer free(ws)
	ws.faults = faults
	prepare_query_surface(ws, RB_BRIDGE_Q)
	red = red_body_pair(ws, RB_BRIDGE_A, RB_BRIDGE_B)
	return red < 0.15, red
}

@(test)
test_k1_red_body_near_duplicates_and_bridging_entities :: proc(t: ^testing.T) {
	ws := new(Resolve_Workspace)
	defer free(ws)
	prepare_query_surface(ws, "harbor survey")
	near := red_body_pair(ws, RB_NEAR_A, RB_NEAR_B)
	testing.expectf(t, near > 0.80, "near-duplicate red_body %.3f > 0.80", near)
	ok, red := check_bridging_entity_low_redundancy({})
	testing.expectf(t, ok, "distinct witnesses sharing only the bridging entity: red_body %.3f < 0.15", red)
	fmt.printfln("[R4-K1] red_body near-dup=%.3f bridging=%.3f", near, red)
}

// ── Tie trigger: 16 active + 16 passive exact minimal pairs ─────────────────

@(test)
test_k1_tie_trigger_minimal_pairs_distinct_and_plateau :: proc(t: ^testing.T) {
	pool: Str_Pool
	defer pool_destroy(&pool)
	docs := make([dynamic]Resolve_Corpus_Input, 0, 128)
	defer delete(docs)
	queries := make([dynamic]string, 0, 64)
	defer delete(queries)
	gold := make([dynamic]u32, 0, 64)
	defer delete(gold)
	for i in 0 ..< 32 {
		a := syn_word(&pool, "ag", i)
		v := syn_word(&pool, "vb", i)
		p := syn_word(&pool, "pt", i)
		passive := i >= 16
		right, wrong: string
		if !passive {
			right = pool_fmt(&pool, "%s %s %s.", a, v, p)
			wrong = pool_fmt(&pool, "%s %s %s.", p, v, a)
			append(&queries, pool_fmt(&pool, "%s %s %s", a, v, p))
		} else {
			right = pool_fmt(&pool, "%s was %s by %s.", p, v, a)
			wrong = pool_fmt(&pool, "%s was %s by %s.", a, v, p)
			append(&queries, pool_fmt(&pool, "%s was %s by %s", p, v, a))
		}
		// Correct doc placed second (higher ext id) for odd i so a real reorder is needed.
		base := u32(len(docs))
		if i % 2 == 0 {
			append(&docs, body_doc(right)); append(&docs, body_doc(wrong))
			append(&gold, base)
		} else {
			append(&docs, body_doc(wrong)); append(&docs, body_doc(right))
			append(&gold, base + 1)
		}
	}
	// Distinct-score controls: same terms, different lengths.
	distinct_q := make([dynamic]string, 0, 32)
	defer delete(distinct_q)
	for i in 0 ..< 32 {
		a := syn_word(&pool, "da", i)
		b := syn_word(&pool, "db", i)
		append(&docs, body_doc(pool_fmt(&pool, "%s %s.", a, b)))
		append(&docs, body_doc(pool_fmt(&pool, "%s %s %s %s %s.", a, b, syn_word(&pool, "fl", i), syn_word(&pool, "fm", i), syn_word(&pool, "fn", i))))
		append(&distinct_q, pool_fmt(&pool, "%s %s", a, b))
	}
	// Plateau: 10 identical documents.
	for _ in 0 ..< 10 do append(&docs, body_doc("plateauk ridgek summitk."))

	c := new(Resolve_Corpus)
	defer free(c)
	testing.expect(t, resolve_corpus_build(c, docs[:], .ZF_BXQ_Plus, true), "build with Ring 3")
	defer resolve_corpus_destroy(c)
	ws := new_ws(len(docs))
	defer free_ws(ws)
	prof := PROFILE_R2_E_ZFBXQ_RIDF

	fired, resolved, invocations := 0, 0, 0
	for q, i in queries {
		plan := sw.weave_compile_query(c.ctx.weave, q, prof.cov_cfg)
		st: Resolve_Stats
		ranked := resolve_query(&c.ctx, ws, &plan, q, prof, max(u64), .R4_Full, &st)
		exact_tie := len(ws.pass1) >= 2 && transmute(u32)ws.pass1[0].score == transmute(u32)ws.pass1[1].score
		if exact_tie && st.tie_clusters == 1 && st.tie_3b_invocations == 2 do fired += 1
		invocations += st.tie_3b_invocations
		if len(ranked) > 0 && ranked[0].doc_id == gold[i] do resolved += 1
	}
	distinct_inv := 0
	for q in distinct_q {
		plan := sw.weave_compile_query(c.ctx.weave, q, prof.cov_cfg)
		st: Resolve_Stats
		_ = resolve_query(&c.ctx, ws, &plan, q, prof, max(u64), .R4_Full, &st)
		distinct_inv += st.tie_3b_invocations + st.tie_clusters
	}
	plan := sw.weave_compile_query(c.ctx.weave, "plateauk ridgek summitk", prof.cov_cfg)
	pst: Resolve_Stats
	_ = resolve_query(&c.ctx, ws, &plan, "plateauk ridgek summitk", prof, max(u64), .R4_Full, &pst)
	fmt.printfln("[R4-K1] tie trigger: fired %d/32 (3B invocations %d), 3B resolved %d/32; distinct invocations=%d; plateau suppressed=%v invocations=%d", fired, invocations, resolved, distinct_inv, pst.tie_trigger_suppressed_plateau, pst.tie_3b_invocations)
	testing.expect(t, fired == 32, "tie trigger fires on all 32 exact minimal pairs (16 active + 16 passive)")
	testing.expect(t, distinct_inv == 0, "0 invocations on distinct scores")
	testing.expect(t, pst.tie_trigger_suppressed_plateau && pst.tie_3b_invocations == 0, "plateau > 8 suppressed")
}

// ── Gold-leakage mutation over diagnostic_ge_v02 (144 queries) ──────────────

GEN00_DIAG_GE_V02 :: "C:\\code land\\clean-rust\\experiments\\genesis-gen-00\\data\\gen00-t1-diagnostic-ge-v02.json"

Gen00_Witness :: struct {
	passage_id:          u32,
	start_byte:          u32,
	end_byte:            u32,
	requires_attachment: bool,
}
Gen00_Foil :: struct {
	passage_id:  u32,
	foil_reason: string,
}
Gen00_Passage :: struct {
	id:               u32,
	title:            string,
	text:             string,
	attachment_bytes: u32,
}
Gen00_Query :: struct {
	query_id:             string,
	cell_id:              string,
	text:                 string,
	witness_alternatives: [][]Gen00_Witness,
	semantic_foils:       []Gen00_Foil,
}
Gen00_Packet :: struct {
	item_budget:  int,
	byte_budget:  u64,
	token_budget: u64,
	passages:     []Gen00_Passage,
	queries:      []Gen00_Query,
}

// Loader takes the full packet (gold included) but forwards only runtime-observable fields.
gen00_inputs :: proc(p: ^Gen00_Packet) -> []Resolve_Corpus_Input {
	out := make([]Resolve_Corpus_Input, len(p.passages))
	for ps, i in p.passages {
		out[i] = body_doc(ps.text)
		out[i].fields[0] = ps.title
		out[i].attachment_bytes = ps.attachment_bytes
	}
	return out
}

Leak_Fingerprint :: struct {
	h: u64,
}

fp_mix :: proc "contextless" (h: ^u64, v: u64) {
	h^ = (h^ ~ v) * 1099511628211
}

run_gen00_fingerprints :: proc(p: ^Gen00_Packet, out: []u64) -> bool {
	inputs := gen00_inputs(p)
	defer delete(inputs)
	c := new(Resolve_Corpus)
	defer free(c)
	if !resolve_corpus_build(c, inputs, .ZF_BXQ_Plus, true) do return false
	defer resolve_corpus_destroy(c)
	ws := new_ws(len(inputs))
	defer free_ws(ws)
	prof := PROFILE_R2_E_ZFBXQ_RIDF
	budget := Assembly_Budget{item_budget = p.item_budget, byte_budget = p.byte_budget, token_budget = p.token_budget, atomic_objects = true}
	for q, qi in p.queries {
		h: u64 = 14695981039346656037
		for arm in Resolve_Arm {
			plan := sw.weave_compile_query(c.ctx.weave, q.text, prof.cov_cfg)
			st: Resolve_Stats
			ranked := resolve_query(&c.ctx, ws, &plan, q.text, prof, max(u64), arm, &st)
			for hit in ranked {
				fp_mix(&h, u64(hit.doc_id))
				fp_mix(&h, u64(transmute(u32)hit.score))
			}
			v := st.diag
			for x in ([7]f32{v.s_vis_hat, v.c_full, v.u_rare, v.delta_12, v.clarity_1, v.top2_c_full, v.u_oov}) do fp_mix(&h, u64(transmute(u32)x))
			fp_mix(&h, u64(v.state))
			if arm == .R4_Full || arm == .R4_0 {
				for atomic in ([2]bool{true, false}) {
					b := budget
					b.atomic_objects = atomic
					res := resolve_assemble(&c.ctx, ws, &plan, q.text, prof, ranked, b)
					for k in 0 ..< res.count {
						fp_mix(&h, u64(res.ids[k]))
						fp_mix(&h, u64(transmute(u32)res.u_marg[k]))
					}
				}
			}
		}
		out[qi] = h
	}
	return true
}

@(test)
test_k1_gold_leakage_mutation_invariance :: proc(t: ^testing.T) {
	arena: vmem.Arena
	testing.expect(t, vmem.arena_init_growing(&arena) == nil, "arena")
	defer vmem.arena_destroy(&arena)
	aa := vmem.arena_allocator(&arena)
	raw, err := os.read_entire_file(GEN00_DIAG_GE_V02, aa)
	if err != nil {
		testing.fail_now(t, "diagnostic_ge_v02 packet unreadable")
	}
	p: Gen00_Packet
	testing.expect(t, json.unmarshal(raw, &p, allocator = aa) == nil, "packet parsed")
	testing.expect(t, len(p.queries) == 144, "144 queries")
	base := make([]u64, len(p.queries))
	defer delete(base)
	mut := make([]u64, len(p.queries))
	defer delete(mut)
	testing.expect(t, run_gen00_fingerprints(&p, base), "baseline run")
	// Mutate every gold field: requires_attachment, witness spans/ids, foils, cell labels.
	for &q in p.queries {
		for alt in q.witness_alternatives {
			for &w in alt {
				w.requires_attachment = !w.requires_attachment
				w.passage_id = w.passage_id ~ 0x5A5A
				w.start_byte, w.end_byte = w.end_byte, w.start_byte + 7
			}
		}
		q.semantic_foils = nil
		q.cell_id = "MUTATED"
	}
	testing.expect(t, run_gen00_fingerprints(&p, mut), "mutated run")
	same := 0
	for i in 0 ..< len(base) do if base[i] == mut[i] do same += 1
	fmt.printfln("[R4-K1] gold-leakage mutation: %d/%d queries bit-exact across all six arms + R4-A", same, len(base))
	testing.expect(t, same == 144, "gold mutation leaves outputs bit-exact on all 144 diagnostic_ge_v02 queries")
}

// ── R4-K2 ────────────────────────────────────────────────────────────────────

Count_Alloc :: struct {
	base:     mem.Allocator,
	allocs:   int,
	reallocs: int,
	bytes:    int,
}

count_alloc_proc :: proc(data: rawptr, mode: mem.Allocator_Mode, size, alignment: int, old: rawptr, oldsize: int, loc := #caller_location) -> ([]byte, mem.Allocator_Error) {
	c := (^Count_Alloc)(data)
	if mode == .Alloc || mode == .Alloc_Non_Zeroed {
		c.allocs += 1
		c.bytes += size
	}
	if mode == .Resize || mode == .Resize_Non_Zeroed {
		c.reallocs += 1
		c.bytes += size
	}
	return c.base.procedure(c.base.data, mode, size, alignment, old, oldsize, loc)
}

@(test)
test_k2_zero_warm_allocations_on_sufficient_fast_path :: proc(t: ^testing.T) {
	pool: Str_Pool
	defer pool_destroy(&pool)
	n := 64
	docs := make([]Resolve_Corpus_Input, n)
	defer delete(docs)
	queries := make([]string, 50)
	defer delete(queries)
	for i in 0 ..< n {
		words := make([dynamic]string, 0, 96, context.temp_allocator)
		a := syn_word(&pool, "ua", i)
		b := syn_word(&pool, "ub", i)
		cc := syn_word(&pool, "uc", i)
		append(&words, a, b, cc, "sharedk")
		for j in 0 ..< 2 + i do append(&words, syn_word(&pool, "fl", (i + j) % 400))
		docs[i] = body_doc(pool_join(&pool, words[:]))
		if i < 50 do queries[i] = pool_fmt(&pool, "%s %s %s sharedk", a, b, cc)
	}
	free_all(context.temp_allocator)
	c := new(Resolve_Corpus)
	defer free(c)
	testing.expect(t, resolve_corpus_build(c, docs, .ZF_BXQ_Plus, true), "build")
	defer resolve_corpus_destroy(c)
	ws := new_ws(n)
	defer free_ws(ws)
	prof := PROFILE_R2_E_ZFBXQ_RIDF
	plans := make([]sw.Query_Plan, len(queries))
	defer delete(plans)
	for q, i in queries do plans[i] = sw.weave_compile_query(c.ctx.weave, q, prof.cov_cfg)
	suff := 0
	for &plan, i in plans {
		st: Resolve_Stats
		_ = resolve_query(&c.ctx, ws, &plan, queries[i], prof, max(u64), .R4_Full, &st)
		if st.diag.state == .Sufficient do suff += 1
		_ = resolve_assemble(&c.ctx, ws, &plan, queries[i], prof, ws.ranked[:], DEFAULT_ASSEMBLY_BUDGET)
	}
	cnt := Count_Alloc{base = context.allocator}
	saved := context.allocator
	context.allocator = mem.Allocator{procedure = count_alloc_proc, data = &cnt}
	for &plan, i in plans {
		st: Resolve_Stats
		_ = resolve_query(&c.ctx, ws, &plan, queries[i], prof, max(u64), .R4_Full, &st)
	}
	fast := cnt
	for &plan, i in plans {
		st: Resolve_Stats
		_ = resolve_query(&c.ctx, ws, &plan, queries[i], prof, max(u64), .R4_Full, &st)
		_ = resolve_assemble(&c.ctx, ws, &plan, queries[i], prof, ws.ranked[:], DEFAULT_ASSEMBLY_BUDGET)
	}
	context.allocator = saved
	fmt.printfln("[R4-K2] SUFFICIENT %d/50; fast path allocs=%d reallocs=%d bytes=%d; +R4-A cumulative allocs=%d reallocs=%d bytes=%d", suff, fast.allocs, fast.reallocs, fast.bytes, cnt.allocs, cnt.reallocs, cnt.bytes)
	testing.expect(t, suff == 50, "all 50 warm queries route SUFFICIENT")
	testing.expect(t, fast.allocs == 0 && fast.reallocs == 0 && fast.bytes == 0, "0 warm allocations on the SUFFICIENT fast path")
	testing.expect(t, cnt.allocs == 0 && cnt.reallocs == 0 && cnt.bytes == 0, "R4-A adds 0 warm allocations")
}

@(test)
test_k2_zero_leaks_partial_gap_rm3_assembly_full :: proc(t: ^testing.T) {
	// Leak accounting is enforced by the test runner's tracking allocator.
	pool: Str_Pool
	defer pool_destroy(&pool)
	vocab := make([]string, 90)
	defer delete(vocab)
	for i in 0 ..< len(vocab) do vocab[i] = syn_word(&pool, "lk", i)
	rng: u64 = 0xA022_0000_1EAC
	docs := make([]Resolve_Corpus_Input, 160)
	defer delete(docs)
	words := make([dynamic]string, 0, 128)
	defer delete(words)
	for i in 0 ..< len(docs) {
		clear(&words)
		long := i % 20 == 0
		n := 8 + int(xorshift(&rng) % 30)
		reps := 90 if long else 1
		for r in 0 ..< reps {
			for _ in 0 ..< n do append(&words, vocab[int(xorshift(&rng) % 90)])
			append(&words, "endk.")
			_ = r
		}
		docs[i] = body_doc(pool_join(&pool, words[:]))
		docs[i].attachment_bytes = u32(2048 if i % 7 == 0 else 0)
	}
	c := new(Resolve_Corpus)
	defer free(c)
	testing.expect(t, resolve_corpus_build(c, docs, .ZF_BXQ_Plus, true), "build")
	defer resolve_corpus_destroy(c)
	ws := new_ws(len(docs))
	defer free_ws(ws)
	prof := PROFILE_R2_E_ZFBXQ_RIDF
	pg, p2, asm_n := 0, 0, 0
	for qi in 0 ..< 120 {
		clear(&words)
		n := 2 + qi % 9
		for _ in 0 ..< n do append(&words, vocab[int(xorshift(&rng) % 90)])
		q := pool_join(&pool, words[:], " ", "")
		plan := sw.weave_compile_query(c.ctx.weave, q, prof.cov_cfg)
		for arm in ([3]Resolve_Arm{.R4_R, .R4_R_Always, .R4_Full}) {
			st: Resolve_Stats
			ranked := resolve_query(&c.ctx, ws, &plan, q, prof, max(u64), arm, &st)
			if st.diag.state == .Partial_Gap do pg += 1
			if st.pass2_used do p2 += 1
			b := DEFAULT_ASSEMBLY_BUDGET
			b.adaptive_stop = qi % 2 == 0
			b.atomic_objects = qi % 3 != 0
			res := resolve_assemble(&c.ctx, ws, &plan, q, prof, ranked, b)
			asm_n += res.count
		}
	}
	fmt.printfln("[R4-K2] leak sweep: PARTIAL_GAP routes=%d, Pass-2 runs=%d, assembled items=%d, long docs=%d", pg, p2, asm_n, len(c.span_idx.quantum.long_docs))
	testing.expect(t, p2 > 0 && asm_n > 0, "sweep exercised Pass 2 and R4-A")
}

// ── R4-K2 fault injections (each must be caught loudly) ──────────────────────

@(test)
test_k2_fault_f1_omit_uoov_caught :: proc(t: ^testing.T) {
	ok_clean, s_clean, _ := check_corpus_absent_never_sufficient({})
	ok_fault, s_fault, v := check_corpus_absent_never_sufficient({f1_omit_uoov_from_cfull = true})
	fmt.printfln("[R4-K2] (F1) clean=%v fault=%v (c_full=%.4f) -> %s", s_clean, s_fault, v.c_full, "CAUGHT" if !ok_fault else "MISSED")
	testing.expect(t, ok_clean, "(F1) detector passes on clean build")
	testing.expect(t, !ok_fault, "(F1) omitting U_OOV from c_full is caught by the corpus-absent sufficiency test")
}

@(test)
test_k2_fault_f2_rm3_into_prior_caught :: proc(t: ^testing.T) {
	ok_clean, m := check_pass2_prior_invariance({})
	ok_fault, _ := check_pass2_prior_invariance({f2_rm3_into_prior_weight = true})
	fmt.printfln("[R4-K2] (F2) clean=%v fault=%v (m=%d) -> %s", ok_clean, ok_fault, m, "CAUGHT" if !ok_fault else "MISSED")
	testing.expect(t, ok_clean, "(F2) detector passes on clean build")
	testing.expect(t, !ok_fault, "(F2) feeding RM3 terms into prior_weight is caught by the Pass-2 prior-invariance test")
}

@(test)
test_k2_fault_f3_query_terms_in_sketch_caught :: proc(t: ^testing.T) {
	ok_clean, r_clean := check_bridging_entity_low_redundancy({})
	ok_fault, r_fault := check_bridging_entity_low_redundancy({f3_query_terms_in_sketch = true})
	fmt.printfln("[R4-K2] (F3) clean red=%.3f fault red=%.3f -> %s", r_clean, r_fault, "CAUGHT" if !ok_fault else "MISSED")
	testing.expect(t, ok_clean, "(F3) detector passes on clean build")
	testing.expect(t, !ok_fault, "(F3) query terms in the R4-A sketch are caught by the bridging-entity test")
}
