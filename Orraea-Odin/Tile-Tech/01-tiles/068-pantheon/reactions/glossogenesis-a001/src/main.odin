package glossogenesis

// ============================================================================
// PANTHEON · GLOSSOGENESIS-a001 · Multi-Generation Language Evolution Runner
//
// Executes the complete 4-stage scientific protocol:
//   Stage 0 (Alchemist -> Chemist):  Search L_0 (exact 238k census) on A1..A4;
//                                    promote winning distinct laws into L_1!
//   Stage 1 (Chemist -> Biochemist): Search L_1 (L_0 U Gen-1 faculties) on C1..C3;
//                                    promote winning depth-2 composed laws into L_2!
//   Stage 2 (Blind Transfer Suite):  Compare 5 searchers head-to-head on UNSEEN T0..T4:
//                                      1) L0_Flat3     (exact 3-step raw arithmetic)
//                                      2) L0_Deep_Flat (matched-budget 4..8-step raw flat!)
//                                      3) L_Rand_Macro (random macros of SAME count & cost!)
//                                      4) L1_Acquired  (Chemist language)
//                                      5) L2_Acquired  (Biochemist language)
//                                    Every verdict uses exact 3-SE (`nm.clearly_better`)!
//   Stage 3 (Leave-One-Faculty-Out): Lesion EVERY acquired opcode from L_2 on blind
//                                    FINAL to quantify its exact causal contribution!
//   + Live cbwa-v2 crystal seal of entire evolved language L_2!
//   + JSON replay fixture export with FULL unrolled L_0 raw ASTs for Python oracle!
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strings"
import "core:sync"
import "core:time"
import nm "../../../../nemesis/src"

vname :: proc(v: nm.Verdict) -> string {
	switch v {
	case .DEFEATED:      return "DEFEATED"
	case .UNDEFEATED:    return "UNDEFEATED"
	case .NOT_CONFIRMED: return "NOT_CONFIRMED"
	case .REFUSED:       return "REFUSED"
	}
	return "UNKNOWN"
}

hname :: proc(h: GG_Horizon_Tag) -> string {
	return "OUTSIDE_L0_DEPTH3" if h == .OUTSIDE_L0_DEPTH3 else "IN_L0_DEPTH3"
}

// Search deep flat raw L_0 random/guided programs (4..8 raw ops) — matched-budget control!
run_deep_flat_hunt :: proc(
	arena: GG_Arena_Id,
	seqs: [][]GG_Raw_Op,
	search_b, choice_b, final_b: []GG_Block,
	led: ^GG_Donor_Ledger,
) -> (best_final: i32, best_len: int, best_expr: string, verdict: nm.Verdict, best_raw: []GG_Raw_Op) {
	Job :: struct {
		seqs:   [][]GG_Raw_Op,
		blocks: []GG_Block,
		next:   int,
		top_sc: [GG_KEEP]i64,
		top_id: [GG_KEEP]int,
		m:      sync.Mutex,
	}
	j := Job{seqs = seqs, blocks = search_b}
	for i in 0 ..< GG_KEEP { j.top_sc[i] = min(i64) / 2; j.top_id[i] = -1 }
	run_workers(&j, proc(j: ^Job) {
		own_sc: [GG_KEEP]i64; own_id: [GG_KEEP]int
		for i in 0 ..< GG_KEEP { own_sc[i] = min(i64) / 2; own_id[i] = -1 }
		better_idx :: #force_inline proc "contextless" (sa: i64, ia: int, sb: i64, ib: int) -> bool {
			return sa > sb || (sa == sb && (ib < 0 || ia < ib))
		}
		for {
			u := sync.atomic_add(&j.next, 256)
			if u >= len(j.seqs) { break }
			for idx in u ..< min(u + 256, len(j.seqs)) {
				sc := gg_play_raw(j.seqs[idx], j.blocks)
				if better_idx(sc, idx, own_sc[GG_KEEP - 1], own_id[GG_KEEP - 1]) {
					k := GG_KEEP - 1
					for ; k > 0 && better_idx(sc, idx, own_sc[k - 1], own_id[k - 1]); k -= 1 { own_sc[k] = own_sc[k - 1]; own_id[k] = own_id[k - 1] }
					own_sc[k] = sc; own_id[k] = idx
				}
			}
		}
		sync.lock(&j.m)
		for i in 0 ..< GG_KEEP {
			if own_id[i] < 0 { break }
			sc := own_sc[i]; id := own_id[i]
			if better_idx(sc, id, j.top_sc[GG_KEEP - 1], j.top_id[GG_KEEP - 1]) {
				dup := false
				for z in 0 ..< GG_KEEP { if j.top_id[z] == id { dup = true; break } }
				if !dup {
					k := GG_KEEP - 1
					for ; k > 0 && better_idx(sc, id, j.top_sc[k - 1], j.top_id[k - 1]); k -= 1 { j.top_sc[k] = j.top_sc[k - 1]; j.top_id[k] = j.top_id[k - 1] }
					j.top_sc[k] = sc; j.top_id[k] = id
				}
			}
		}
		sync.unlock(&j.m)
	})
	led.nemesis_ops += u64(len(seqs)) * u64(len(search_b)) * GG_TICKS
	_ = arena
	r0_s := gg_play_r0(search_b)
	best_c: i64 = min(i64) / 2; best_idx := j.top_id[0]
	for i in 0 ..< GG_KEEP {
		id := j.top_id[i]
		if id < 0 { break }
		sc := gg_play_raw(seqs[id], choice_b)
		if sc > best_c { best_c = sc; best_idx = id }
	}
	n_eps := len(final_b) * GG_SIDE
	ep_r0 := make([]i32, n_eps); defer delete(ep_r0)
	ep_ch := make([]i32, n_eps); defer delete(ep_ch)
	_ = gg_play_r0(final_b, ep_r0)
	fs := gg_play_raw(seqs[best_idx], final_b, ep_ch)
	v: nm.Verdict = .UNDEFEATED if j.top_sc[0] < r0_s else (.DEFEATED if nm.clearly_better(ep_ch, ep_r0) else .NOT_CONFIRMED)
	return i32(fs), len(seqs[best_idx]), gg_format_raw(seqs[best_idx]), v, seqs[best_idx]
}

main :: proc() {
	out_dir := "C:/orraea-odin-target/pantheon/runs/glossogenesis-a001/run1"
	n_search := 2
	n_choice := 4
	n_final  := 12 // 384 blind FINAL episodes per arena (61,440 ticks)
	extra_3s := 32000 // extra 3-step compositional candidates per expanded language
	deep_cnt := 48000 // matched-eval flat 4..8-step raw L_0 control candidates!

	for arg in os.args[1:] {
		if strings.has_prefix(arg, "--out=") { out_dir = arg[len("--out="):] }
		else if strings.has_prefix(arg, "--finals=") {
			// parse quick decimal
			v := 0
			for ch in arg[len("--finals="):] { if ch >= '0' && ch <= '9' { v = v * 10 + int(ch - '0') } }
			if v >= 1 { n_final = v }
		}
	}

	t0 := time.now()
	led: GG_Donor_Ledger
	fmt.printf("==========================================================================\n")
	fmt.printf("PANTHEON · GLOSSOGENESIS-a001 (Expanding Language L_0 -> L_1 -> L_2)\n")
	fmt.printf("==========================================================================\n")

	// 1. Exact L_0 Depth-3 Census (Alchemist base language + Horizon Oracle!)
	tc0 := time.now()
	l0_cen := gg_build_l0_census()
	defer delete(l0_cen.codes); defer delete(l0_cen.prints)
	l0 := GG_Language{gen = 0, name = "L0_Alchemist_Raw"}
	fmt.printf("[L0 CENSUS] %d ms | walked=%d/%d/%d | unique=%d/%d/%d (total=%d)\n",
		i64(time.duration_milliseconds(time.since(tc0))),
		l0_cen.walked[1], l0_cen.walked[2], l0_cen.walked[3],
		l0_cen.unique[1], l0_cen.unique[2], l0_cen.unique[3], len(l0_cen.codes))

	chain_root := u64(0x474C_524F_4F54_0001)

	// 2. STAGE 0 (Alchemist -> Chemist): Discover & Promote Foundational Gen-1 Faculties on A1..A4!
	fmt.printf("\n[STAGE 0 · ALCHEMIST -> CHEMIST] Evolving L_1 on A1..A4...\n")
	l1 := l0; l1.gen = 1; l1.name = "L1_Chemist_Acquired"
	found_recs: [4]GG_Receipt_64
	found_exprs: [4]string
	for ai in 0 ..< 4 {
		ar := GG_Arena_Id(ai)
		sb := gg_build_blocks(ar, .SEARCH, n_search, &led); defer delete(sb)
		cb := gg_build_blocks(ar, .CHOICE, n_choice, &led); defer delete(cb)
		fb := gg_build_blocks(ar, .FINAL,  n_final,  &led); defer delete(fb)
		rec := gg_run_hunt(ar, &l0, l0_cen.codes, &l0_cen, sb, cb, fb, chain_root, &led)
		chain_root = rec.root
		found_recs[ai] = rec
		cp, _ := gg_decode(rec.champ_code)
		found_exprs[ai] = gg_format_prog(&l0, cp)
		prom, oid := false, u8(0)
		if rec.verdict == .DEFEATED {
			prom, oid = gg_promote_faculty(&l1, cp, 1, u8(ar))
		}
		fmt.printf("  %-26s | R0=%7d | L0=%7d (%-13s) | prom=%v (op=%d) | %s\n",
			GG_ARENA_NAMES[ai], rec.final_r0, rec.final_score, vname(rec.verdict), prom, oid, found_exprs[ai])
	}
	// Also test L_0 champion of C1..C3 baseline & promote Gen-2 composed faculties!
	cands_l1 := gg_generate_lang_candidates(&l1, 0x1111_2222_3333_0001, extra_3s)
	defer delete(cands_l1)
	// Measure L_1 semantic horizon expansion (how many unique functions in L_1 are OUTSIDE L_0 depth 3!)
	l1_total_sem, l1_new_sem := 0, 0
	{
		seen := make(map[u64]bool); defer delete(seen)
		for code in cands_l1 {
			p, ok := gg_decode(code); if !ok { continue }
			sp, _, _, sok := gg_program_signature(&l1, p); if !sok { continue }
			if !seen[sp] {
				seen[sp] = true; l1_total_sem += 1
				if !gg_in_l0_depth3(&l0_cen, sp) { l1_new_sem += 1 }
			}
		}
	}
	fmt.printf("[L1 LANGUAGE] %d acquired faculties | %d compositional candidates | %d unique semantics (%d OUTSIDE L0 depth 3!)\n",
		l1.n_fac, len(cands_l1), l1_total_sem, l1_new_sem)

	// 3. STAGE 1 (Chemist -> Biochemist): Attack C1..C3 with L_1 AND promote winning composed faculties into L_2!
	fmt.printf("\n[STAGE 1 · CHEMIST -> BIOCHEMIST] Evolving L_2 on C1..C3 (L_1 vs L_0)...\n")
	l2 := l1; l2.gen = 2; l2.name = "L2_Biochemist_Acquired"
	chem_recs_l0: [3]GG_Receipt_64
	chem_recs_l1: [3]GG_Receipt_64
	chem_exprs_l1: [3]string
	for ci in 0 ..< 3 {
		ar := GG_Arena_Id(4 + ci)
		sb := gg_build_blocks(ar, .SEARCH, n_search, &led); defer delete(sb)
		cb := gg_build_blocks(ar, .CHOICE, n_choice, &led); defer delete(cb)
		fb := gg_build_blocks(ar, .FINAL,  n_final,  &led); defer delete(fb)
		r_l0 := gg_run_hunt(ar, &l0, l0_cen.codes, &l0_cen, sb, cb, fb, chain_root, &led); chain_root = r_l0.root
		r_l1 := gg_run_hunt(ar, &l1, cands_l1, &l0_cen, sb, cb, fb, chain_root, &led); chain_root = r_l1.root
		chem_recs_l0[ci] = r_l0; chem_recs_l1[ci] = r_l1
		cp, _ := gg_decode(r_l1.champ_code)
		chem_exprs_l1[ci] = gg_format_prog(&l1, cp)
		prom, oid := false, u8(0)
		// Promote if L_1 defeated R0 (and beats or expands beyond L_0!)
		if r_l1.verdict == .DEFEATED && r_l1.final_score >= r_l0.final_score {
			prom, oid = gg_promote_faculty(&l2, cp, 2, u8(ar))
		}
		fmt.printf("  %-26s | R0=%7d | L0=%7d | L1=%7d (prims=%2d, nest=%d, %s) | prom=%v(op=%d) | %s\n",
			GG_ARENA_NAMES[4 + ci], r_l1.final_r0, r_l0.final_score, r_l1.final_score,
			r_l1.expanded_prims, r_l1.nest_depth, hname(r_l1.horizon_tag), prom, oid, chem_exprs_l1[ci])
	}

	cands_l2 := gg_generate_lang_candidates(&l2, 0x2222_3333_4444_0002, extra_3s)
	defer delete(cands_l2)
	l2_total_sem, l2_new_sem := 0, 0
	{
		seen := make(map[u64]bool); defer delete(seen)
		for code in cands_l2 {
			p, ok := gg_decode(code); if !ok { continue }
			sp, _, _, sok := gg_program_signature(&l2, p); if !sok { continue }
			if !seen[sp] {
				seen[sp] = true; l2_total_sem += 1
				if !gg_in_l0_depth3(&l0_cen, sp) { l2_new_sem += 1 }
			}
		}
	}
	fmt.printf("[L2 LANGUAGE] %d acquired faculties | %d compositional candidates | %d unique semantics (%d OUTSIDE L0 depth 3!)\n",
		l2.n_fac, len(cands_l2), l2_total_sem, l2_new_sem)

	// Build MATCHED Random-Macro Negative Control Language (same count of opcodes, random from L_0!)
	l_rand := gg_build_random_macro_lang(&l2, &l0_cen, 0xDEAD_BEEF_9999_0001)
	cands_rand := gg_generate_lang_candidates(&l_rand, 0x3333_4444_5555_0003, extra_3s)
	defer delete(cands_rand)
	// Build matched-eval deep flat raw L_0 control (4..8 raw ops!)
	deep_flat := gg_generate_deep_flat_l0(0x4444_5555_6666_0004, deep_cnt)
	defer { for s in deep_flat { delete(s) }; delete(deep_flat) }

	// 4. STAGE 2 (Blind Transfer Suite T0..T4): Comp-Only AND True Monotonic Superset (L_0 ∪ L_g_Comp)!
	fmt.printf("\n[STAGE 2 · BLIND TRANSFER SUITE] Comp-only vs True Monotonic Superset (L_0 u L_g)...\n")
	Transfer_Row :: struct {
		arena:         GG_Arena_Id,
		r0_final:      i32,
		l0:            GG_Receipt_64,
		l0_expr:       string,
		deep_final:    i32,
		deep_prims:    int,
		deep_v:        nm.Verdict,
		deep_expr:     string,
		rm:            GG_Receipt_64,
		rm_full:       GG_Receipt_64,
		l1:            GG_Receipt_64,
		l2:            GG_Receipt_64,
		l2_full:       GG_Receipt_64,
		l2_full_comp:  bool,
		l2_expr:       string,
		l2_raw_expr:   string,
		l2_f_expr:     string,
		l2_f_raw_expr: string,
		l2_beats_l0:   bool,
		l2_beats_df:   bool,
		l2_beats_rm:   bool,
		l2f_beats_l0:  bool,
		l2f_beats_rmf: bool,
	}
	trows: [5]Transfer_Row
	for ti in 0 ..< 5 {
		ar := GG_Arena_Id(7 + ti)
		sb := gg_build_blocks(ar, .SEARCH, n_search, &led); defer delete(sb)
		cb := gg_build_blocks(ar, .CHOICE, n_choice, &led); defer delete(cb)
		fb := gg_build_blocks(ar, .FINAL,  n_final,  &led); defer delete(fb)

		r_l0 := gg_run_hunt(ar, &l0, l0_cen.codes, &l0_cen, sb, cb, fb, chain_root, &led); chain_root = r_l0.root
		df_sc, df_len, df_ex, df_v, df_raw := run_deep_flat_hunt(ar, deep_flat, sb, cb, fb, &led)
		r_rm := gg_run_hunt(ar, &l_rand, cands_rand, &l0_cen, sb, cb, fb, chain_root, &led); chain_root = r_rm.root
		r_rmf, _ := gg_run_union_hunt(ar, &l_rand, l0_cen.codes, cands_rand, &l0_cen, sb, cb, fb, chain_root, &led); chain_root = r_rmf.root
		r_l1 := gg_run_hunt(ar, &l1, cands_l1, &l0_cen, sb, cb, fb, chain_root, &led); chain_root = r_l1.root
		r_l2 := gg_run_hunt(ar, &l2, cands_l2, &l0_cen, sb, cb, fb, chain_root, &led); chain_root = r_l2.root
		r_l2f, l2f_from_c := gg_run_union_hunt(ar, &l2, l0_cen.codes, cands_l2, &l0_cen, sb, cb, fb, chain_root, &led); chain_root = r_l2f.root

		// Exact 3-SE paired head-to-head tests!
		n_eps := n_final * GG_SIDE
		ep_l0 := make([]i32, n_eps); defer delete(ep_l0)
		ep_df := make([]i32, n_eps); defer delete(ep_df)
		ep_rm := make([]i32, n_eps); defer delete(ep_rm)
		ep_rmf := make([]i32, n_eps); defer delete(ep_rmf)
		ep_l2 := make([]i32, n_eps); defer delete(ep_l2)
		ep_l2f := make([]i32, n_eps); defer delete(ep_l2f)
		p0, _ := gg_decode(r_l0.champ_code); _ = gg_play_prog(&l0, p0, fb, ep_l0)
		_ = gg_play_raw(df_raw, fb, ep_df)
		pm, _ := gg_decode(r_rm.champ_code); _ = gg_play_prog(&l_rand, pm, fb, ep_rm)
		pmf, _ := gg_decode(r_rmf.champ_code); _ = gg_play_prog(&l_rand, pmf, fb, ep_rmf)
		p2, _ := gg_decode(r_l2.champ_code); _ = gg_play_prog(&l2, p2, fb, ep_l2)
		p2f, _ := gg_decode(r_l2f.champ_code)
		eval_l2f := &l2 if l2f_from_c else &l0
		_ = gg_play_prog(eval_l2f, p2f, fb, ep_l2f)
		raw2: [GG_MAX_UNROLLED]GG_Raw_Op
		rl2, _, _ := gg_unroll_program(&l2, p2, &raw2)
		raw2f: [GG_MAX_UNROLLED]GG_Raw_Op
		rl2f, _, _ := gg_unroll_program(eval_l2f, p2f, &raw2f)

		trows[ti] = Transfer_Row{
			arena = ar, r0_final = r_l2.final_r0, l0 = r_l0, l0_expr = gg_format_prog(&l0, p0),
			deep_final = df_sc, deep_prims = df_len, deep_v = df_v, deep_expr = df_ex,
			rm = r_rm, rm_full = r_rmf, l1 = r_l1, l2 = r_l2, l2_full = r_l2f, l2_full_comp = l2f_from_c,
			l2_expr = gg_format_prog(&l2, p2), l2_raw_expr = gg_format_raw(raw2[:rl2]),
			l2_f_expr = gg_format_prog(eval_l2f, p2f), l2_f_raw_expr = gg_format_raw(raw2f[:rl2f]),
			l2_beats_l0 = nm.clearly_better(ep_l2, ep_l0),
			l2_beats_df = nm.clearly_better(ep_l2, ep_df),
			l2_beats_rm = nm.clearly_better(ep_l2, ep_rm),
			l2f_beats_l0 = nm.clearly_better(ep_l2f, ep_l0),
			l2f_beats_rmf = nm.clearly_better(ep_l2f, ep_rmf),
		}
		fmt.printf("  %-26s | R0=%7d | L0=%7d | Deep=%7d | RandM=%7d | L2c=%7d | L2f=%7d (%s/%s, p=%2d, n=%d, %s)\n",
			GG_ARENA_NAMES[7 + ti], r_l2.final_r0, r_l0.final_score, df_sc, r_rm.final_score, r_l2.final_score, r_l2f.final_score,
			vname(r_l2f.verdict), "COMP" if l2f_from_c else "L0", r_l2f.expanded_prims, r_l2f.nest_depth, hname(r_l2f.horizon_tag))
		fmt.printf("      L0* = %s | L2c* = %s (3SE: >DF=%v >RM=%v) | L2f* = %s (3SE: >L0=%v >RMf=%v)\n",
			trows[ti].l0_expr, trows[ti].l2_expr, trows[ti].l2_beats_df, trows[ti].l2_beats_rm,
			trows[ti].l2_f_expr, trows[ti].l2f_beats_l0, trows[ti].l2f_beats_rmf)
	}

	// 5. STAGE 3 (Leave-One-Faculty-Out Causal Lesion on Blind T1..T4!)
	fmt.printf("\n[STAGE 3 · CAUSAL LESION] Leave-One-Faculty-Out drop across T1..T4...\n")
	lesion_deltas := make([]i64, l2.n_fac); defer delete(lesion_deltas)
	full_t_sum: i64 = 0
	for ti in 1 ..< 5 { full_t_sum += i64(trows[ti].l2.final_score) }
	for fi in 0 ..< l2.n_fac {
		// Copy L_2 with faculty `fi` skipped cleanly in candidate list!
		skip_op := u8(GG_BASE_OPS + fi)
		filt := make([dynamic]u64); defer delete(filt)
		for code in cands_l2 {
			p, ok := gg_decode(code); if !ok { continue }
			uses := false
			for s in p.steps[:p.n] { if s.op == skip_op { uses = true; break } }
			if !uses { append(&filt, code) }
		}
		l_sum: i64 = 0
		for ti in 1 ..< 5 {
			ar := GG_Arena_Id(7 + ti)
			sb := gg_build_blocks(ar, .SEARCH, n_search, &led); defer delete(sb)
			cb := gg_build_blocks(ar, .CHOICE, n_choice, &led); defer delete(cb)
			fb := gg_build_blocks(ar, .FINAL,  n_final,  &led); defer delete(fb)
			lr := gg_run_hunt(ar, &l2, filt[:], &l0_cen, sb, cb, fb, chain_root, &led)
			l_sum += i64(lr.final_score)
		}
		lesion_deltas[fi] = full_t_sum - l_sum // >0 means removing F_{fi} HURT blind transfer!
		f := &l2.facs[fi]
		fmt.printf("  Lesion F%d (op=%d, gen=%d, arity=%d, prims=%d, nest=%d, origin=%s): delta_T1..T4 = %+d\n",
			fi, f.op_id, f.gen_born, f.arity, f.prim_cost, f.nest_depth, GG_ARENA_NAMES[f.origin_arena], lesion_deltas[fi])
	}

	// 6. Live CbWA Crystal Seal & Reconstitution of ENTIRE Evolved Language L_2!
	cbwa_ok, cbwa_bytes, cbwa_sha := gg_cbwa_seal_language(&l2, &led)
	total_ms := i64(time.duration_milliseconds(time.since(t0)))
	fmt.printf("\n[CBWA-V2] Sealed & verified L_2 language crystal: ok=%v bytes=%d | TOTAL=%d ms | ROOT=%016x\n",
		cbwa_ok, cbwa_bytes, total_ms, chain_root)

	// 7. Write JSON results + full unrolled AST fixtures for independent Python oracle!
	{
		sb: strings.Builder; strings.builder_init(&sb); defer strings.builder_destroy(&sb)
		fmt.sbprintf(&sb, "{{\n  \"campaign\": \"pantheon-glossogenesis-a001\",\n  \"total_ms\": %d,\n  \"final_chain_root\": \"%016x\",\n  \"episodes_search\": %d,\n  \"episodes_choice\": %d,\n  \"episodes_final\": %d,\n  \"l0_unique_total\": %d,\n  \"l1_fac_count\": %d,\n  \"l1_cands\": %d,\n  \"l1_unique_sem\": %d,\n  \"l1_outside_l0_d3\": %d,\n  \"l2_fac_count\": %d,\n  \"l2_cands\": %d,\n  \"l2_unique_sem\": %d,\n  \"l2_outside_l0_d3\": %d,\n  \"deep_flat_cands\": %d,\n  \"cbwa_ok\": %v,\n  \"cbwa_bytes\": %d,\n  \"cbwa_sha256\": \"",
			total_ms, chain_root, n_search*GG_SIDE, n_choice*GG_SIDE, n_final*GG_SIDE,
			len(l0_cen.codes), l1.n_fac, len(cands_l1), l1_total_sem, l1_new_sem,
			l2.n_fac, len(cands_l2), l2_total_sem, l2_new_sem, deep_cnt, cbwa_ok, cbwa_bytes)
		for b in cbwa_sha { fmt.sbprintf(&sb, "%02x", b) }
		strings.write_string(&sb, "\",\n")
		fmt.sbprintf(&sb, "  \"donor_calls\": {{\"nemesis_ops\": %d, \"walshveil_fwht\": %d, \"cap_frozen_ops\": %d, \"kintsugi_fano_ops\": %d, \"palindromia_ops\": %d, \"qst_v3_steps\": %d, \"jester_v2_probes\": %d, \"synapto_ops\": %d, \"janus_ops\": %d, \"glasswing_cusum\": %d, \"axon_tile_ops\": %d, \"dendrite_axon_ops\": %d, \"credit_clamps\": %d, \"cbwa_v2_calls\": %d}},\n",
			led.nemesis_ops, led.walshveil_fwht, led.cap_frozen_ops, led.kintsugi_fano_ops,
			led.palindromia_ops, led.qst_v3_steps, led.jester_v2_probes, led.synapto_ops,
			led.janus_ops, led.glasswing_cusum, led.axon_tile_ops, led.dendrite_axon_ops,
			led.credit_clamps, led.cbwa_v2_calls)

		strings.write_string(&sb, "  \"acquired_faculties\": [\n")
		for fi in 0 ..< l2.n_fac {
			f := &l2.facs[fi]
			fmt.sbprintf(&sb, "    {{\"idx\": %d, \"op_id\": %d, \"arity\": %d, \"gen_born\": %d, \"origin\": \"%s\", \"nest_depth\": %d, \"prim_cost\": %d, \"sem_print\": \"%016x\", \"lesion_delta\": %d, \"raw_expr\": \"%s\"}}%s\n",
				fi, f.op_id, f.arity, f.gen_born, GG_ARENA_NAMES[f.origin_arena], f.nest_depth,
				f.prim_cost, f.sem_print, lesion_deltas[fi], gg_format_raw(f.raw[:f.raw_len]),
				"," if fi < l2.n_fac - 1 else "")
		}
		strings.write_string(&sb, "  ],\n  \"founding_stage0\": [\n")
		for i in 0 ..< 4 {
			r := &found_recs[i]
			fmt.sbprintf(&sb, "    {{\"arena\": \"%s\", \"r0\": %d, \"l0\": %d, \"verdict\": \"%s\", \"expr\": \"%s\"}}%s\n",
				GG_ARENA_NAMES[i], r.final_r0, r.final_score, vname(r.verdict), found_exprs[i], "," if i < 3 else "")
		}
		strings.write_string(&sb, "  ],\n  \"chemist_stage1\": [\n")
		for i in 0 ..< 3 {
			r0 := &chem_recs_l0[i]; r1 := &chem_recs_l1[i]
			fmt.sbprintf(&sb, "    {{\"arena\": \"%s\", \"r0\": %d, \"l0\": %d, \"l1\": %d, \"l1_verdict\": \"%s\", \"l1_prims\": %d, \"l1_nest\": %d, \"l1_horizon\": \"%s\", \"l1_expr\": \"%s\"}}%s\n",
				GG_ARENA_NAMES[4+i], r1.final_r0, r0.final_score, r1.final_score, vname(r1.verdict),
				r1.expanded_prims, r1.nest_depth, hname(r1.horizon_tag), chem_exprs_l1[i], "," if i < 2 else "")
		}
		strings.write_string(&sb, "  ],\n  \"transfer_stage2\": [\n")
		for i in 0 ..< 5 {
			tr := &trows[i]
			fmt.sbprintf(&sb, "    {{\"arena\": \"%s\", \"r0\": %d, \"l0\": %d, \"l0_v\": \"%s\", \"l0_expr\": \"%s\", \"deep_flat\": %d, \"deep_prims\": %d, \"deep_v\": \"%s\", \"rand_macro\": %d, \"rand_v\": \"%s\", \"rand_full\": %d, \"rand_full_v\": \"%s\", \"l1\": %d, \"l1_v\": \"%s\", \"l2\": %d, \"l2_v\": \"%s\", \"l2_steps\": %d, \"l2_prims\": %d, \"l2_nest\": %d, \"l2_horizon\": \"%s\", \"l2_se_sum\": %d, \"l2_se_sq\": %d, \"l2_beats_l0_3se\": %v, \"l2_beats_deep_3se\": %v, \"l2_beats_rand_3se\": %v, \"l2_expr\": \"%s\", \"l2_raw_expr\": \"%s\", \"l2_full\": %d, \"l2_full_v\": \"%s\", \"l2_full_origin\": \"%s\", \"l2_full_prims\": %d, \"l2_full_nest\": %d, \"l2_full_horizon\": \"%s\", \"l2_full_beats_l0_3se\": %v, \"l2_full_beats_rand_full_3se\": %v, \"l2_full_expr\": \"%s\", \"l2_full_raw_expr\": \"%s\"}}%s\n",
				GG_ARENA_NAMES[7+i], tr.r0_final, tr.l0.final_score, vname(tr.l0.verdict), tr.l0_expr,
				tr.deep_final, tr.deep_prims, vname(tr.deep_v),
				tr.rm.final_score, vname(tr.rm.verdict),
				tr.rm_full.final_score, vname(tr.rm_full.verdict),
				tr.l1.final_score, vname(tr.l1.verdict),
				tr.l2.final_score, vname(tr.l2.verdict),
				tr.l2.compressed_steps, tr.l2.expanded_prims, tr.l2.nest_depth, hname(tr.l2.horizon_tag),
				tr.l2.se_sum, tr.l2.se_sum_sq,
				tr.l2_beats_l0, tr.l2_beats_df, tr.l2_beats_rm,
				tr.l2_expr, tr.l2_raw_expr,
				tr.l2_full.final_score, vname(tr.l2_full.verdict),
				"COMP_ONLY" if tr.l2_full_comp else "L0_RAW",
				tr.l2_full.expanded_prims, tr.l2_full.nest_depth, hname(tr.l2_full.horizon_tag),
				tr.l2f_beats_l0, tr.l2f_beats_rmf,
				tr.l2_f_expr, tr.l2_f_raw_expr, "," if i < 4 else "")
		}
		strings.write_string(&sb, "  ]\n}\n")
		_ = os.write_entire_file(fmt.tprintf("%s/glossogenesis_results.json", out_dir), transmute([]u8)strings.to_string(sb))
	}

	// 8. Export step-by-step unrolled AST replay fixtures for independent Python oracle!
	{
		sb: strings.Builder; strings.builder_init(&sb); defer strings.builder_destroy(&sb)
		strings.write_string(&sb, "{\n  \"campaign\": \"pantheon-glossogenesis-a001\",\n  \"replays\": [\n")
		dummy: GG_Donor_Ledger
		for ti in 0 ..< 5 {
			ar := GG_Arena_Id(7 + ti)
			tr := &trows[ti]
			fb := gg_build_blocks(ar, .FINAL, 1, &dummy); defer delete(fb)
			p2, _ := gg_decode(tr.l2.champ_code)
			raw: [GG_MAX_UNROLLED]GG_Raw_Op
			rl, mn, _ := gg_unroll_program(&l2, p2, &raw)
			s_cur: i8 = 0; ep0_sc: i64 = 0
			fmt.sbprintf(&sb, "    {{\"arena\": \"%s\", \"is_quad\": %v, \"compressed_steps\": %d, \"expanded_prims\": %d, \"nest_depth\": %d, \"verdict\": \"%s\", \"se_sum\": %d, \"se_sum_sq\": %d, \"raw\": [",
				GG_ARENA_NAMES[7+ti], fb[0].is_quad, p2.n, rl, mn, vname(tr.l2.verdict), tr.l2.se_sum, tr.l2.se_sum_sq)
			for k in 0 ..< rl {
				fmt.sbprintf(&sb, "[%d,%d,%d]%s", int(raw[k].op), raw[k].a, raw[k].b, "," if k < rl-1 else "")
			}
			strings.write_string(&sb, "], \"a\": [")
			for t in 0 ..< GG_TICKS { aa := transmute([GG_SIDE]i8)fb[0].a[t]; fmt.sbprintf(&sb, "%d%s", aa[0], "," if t < GG_TICKS-1 else "") }
			strings.write_string(&sb, "], \"b\": [")
			for t in 0 ..< GG_TICKS { bb := transmute([GG_SIDE]i8)fb[0].b[t]; fmt.sbprintf(&sb, "%d%s", bb[0], "," if t < GG_TICKS-1 else "") }
			strings.write_string(&sb, "], \"s_trace\": [")
			for t in 0 ..< GG_TICKS {
				aa := transmute([GG_SIDE]i8)fb[0].a[t]; bb := transmute([GG_SIDE]i8)fb[0].b[t]
				s_cur = gg_eval_raw_scalar(raw[:rl], s_cur, aa[0], bb[0])
				act := gg_action_of(s_cur, fb[0].is_quad)
				ep0_sc += i64(fb[0].gain[t][act][0])
				fmt.sbprintf(&sb, "%d%s", s_cur, "," if t < GG_TICKS-1 else "")
			}
			fmt.sbprintf(&sb, "], \"ep0_score\": %d, \"g0\": [", ep0_sc)
			for t in 0 ..< GG_TICKS { fmt.sbprintf(&sb, "%d%s", fb[0].gain[t][0][0], "," if t < GG_TICKS-1 else "") }
			strings.write_string(&sb, "], \"g1\": [")
			for t in 0 ..< GG_TICKS { fmt.sbprintf(&sb, "%d%s", fb[0].gain[t][1][0], "," if t < GG_TICKS-1 else "") }
			strings.write_string(&sb, "], \"g2\": [")
			for t in 0 ..< GG_TICKS { fmt.sbprintf(&sb, "%d%s", fb[0].gain[t][2][0], "," if t < GG_TICKS-1 else "") }
			strings.write_string(&sb, "], \"g3\": [")
			for t in 0 ..< GG_TICKS { fmt.sbprintf(&sb, "%d%s", fb[0].gain[t][3][0], "," if t < GG_TICKS-1 else "") }
			fmt.sbprintf(&sb, "]}}%s\n", "," if ti < 4 else "")
		}
		strings.write_string(&sb, "  ]\n}\n")
		_ = os.write_entire_file(fmt.tprintf("%s/glossogenesis_fixtures.json", out_dir), transmute([]u8)strings.to_string(sb))
	}
}
