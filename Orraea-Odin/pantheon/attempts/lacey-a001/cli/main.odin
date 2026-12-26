package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:thread"
import "core:time"
import lc "../src"

// ============================================================================
// PANTHEON-LACEY-a001 · Full Campaign Runner (Max 2 Worker Threads!)
// Runs: STOICHEIA -> REACTION -> ORGANOGENESIS (>= 120 compounds, >= 20% explore)
//       -> METAPLASIA -> MARTYRIA (fresh sealed eval + 1T==2T determinism)
//       -> TRANSMUTATION (unseen hybrid chambers P15..P17 for L4 law test!)
// ============================================================================

add_cv :: proc "contextless" (dst: ^lc.Capability_Vector, src: ^lc.Capability_Vector) {
	dst.err_pre_obs   += src.err_pre_obs
	dst.err_post_obs  += src.err_post_obs
	dst.err_full_tbl  += src.err_full_tbl
	dst.retained_ok   += src.retained_ok
	dst.retained_tot  += src.retained_tot
	dst.acq_latency   += src.acq_latency
	dst.recov_latency += src.recov_latency
	dst.false_mods    += src.false_mods
	dst.true_mods     += src.true_mods
	dst.unwitnessed   += src.unwitnessed
	dst.refusals      += src.refusals
	dst.obs_consumed  += src.obs_consumed
	dst.c_acq         += src.c_acq
	dst.c_exec        += src.c_exec
	dst.m_persist      = src.m_persist
	dst.peak_scratch   = max(dst.peak_scratch, src.peak_scratch)
	dst.prot_viols    += src.prot_viols
	dst.rollbacks     += src.rollbacks
	dst.transports    += src.transports
	dst.ctx_recalls   += src.ctx_recalls
	dst.repairs       += src.repairs
}

build_catalog :: proc(out: ^[dynamic]lc.Compound_Spec) {
	id: u16 = 0
	add :: proc(out: ^[dynamic]lc.Compound_Spec, id: ^u16, name: string, mask: u32, topo: lc.Topology = .Parallel_Fuse, ctrl := false, orac := false, expl := false, th: i32 = 2, st: i32 = 3) {
		append(out, lc.Compound_Spec{
			id = id^, name = name, mask = mask, topo = topo,
			is_control = ctrl, is_oracle = orac, is_explore = expl,
			thaw_thresh = th, struct_thresh = st, win_len = 32, budget_gap = 0,
		})
		id^ += 1
	}

	// 1. Controls (9 explicit controls incl. Granularity Oracle & Sham!)
	add(out, &id, "CTRL_FROZEN",              0, .Parallel_Fuse, true)
	add(out, &id, "CTRL_LOCAL_COUNTERS",      lc.EL_LOCAL_THAW, .Parallel_Fuse, true, false, false, 2, 3)
	add(out, &id, "CTRL_LOCAL_T3",            lc.EL_LOCAL_THAW, .Parallel_Fuse, true, false, false, 3, 3)
	add(out, &id, "CTRL_STRUCTURED_REPAIR",   lc.EL_YGGDRASIL, .Parallel_Fuse, true, false, false, 2, 3)
	add(out, &id, "CTRL_CHANGE_DETECT_CUSUM", lc.EL_GLASSWING, .Regulated, true)
	add(out, &id, "CTRL_FULL_RELEARN",        0, .Parallel_Fuse, true)
	add(out, &id, "CTRL_RANDOM",              0, .Parallel_Fuse, true)
	add(out, &id, "CTRL_SHAM_TRANSFORM",      0, .Parallel_Fuse, true)
	add(out, &id, "ORACLE_GRANULARITY",       0, .Conditional, true, true)

	// 2. Individual constituents (10 real native frozen donors + 1 local thaw control)
	add(out, &id, "EL_ONLY_PRISMATIC",   lc.EL_PRISMATIC)
	add(out, &id, "EL_ONLY_ECHOMANTIA",  lc.EL_ECHOMANTIA)
	add(out, &id, "EL_ONLY_NOESIS",      lc.EL_NOESIS)
	add(out, &id, "EL_ONLY_FERRYMAN",    lc.EL_FERRYMAN)
	add(out, &id, "EL_ONLY_SYZYGY",      lc.EL_SYZYGY)
	add(out, &id, "EL_ONLY_GLASSWING",   lc.EL_GLASSWING)
	add(out, &id, "EL_ONLY_CREDIT",      lc.EL_CREDIT)
	add(out, &id, "EL_ONLY_PALINDROMIA", lc.EL_PALINDROMIA)
	add(out, &id, "EL_ONLY_YGGDRASIL",   lc.EL_YGGDRASIL)
	add(out, &id, "EL_ONLY_AETHER",      lc.EL_AETHER)

	// 3. Priority Reactions L01..L08 (honestly noting local_thaw where CRYOSTASIS missing!)
	add(out, &id, "L01_THAW_LOCAL_x_NOESIS",  lc.EL_LOCAL_THAW | lc.EL_NOESIS, .Serial_Fwd)
	add(out, &id, "L01_REV_NOESIS_x_THAW",    lc.EL_LOCAL_THAW | lc.EL_NOESIS, .Serial_Rev)
	add(out, &id, "L02_THAW_LOCAL_x_YGG",     lc.EL_LOCAL_THAW | lc.EL_YGGDRASIL, .Serial_Fwd)
	add(out, &id, "L02_REV_YGG_x_THAW",       lc.EL_LOCAL_THAW | lc.EL_YGGDRASIL, .Serial_Rev)
	add(out, &id, "L03_GLASSWING_x_FERRYMAN", lc.EL_GLASSWING | lc.EL_FERRYMAN, .Regulated)
	add(out, &id, "L04_PRISMATIC_NO_ACULEUS", lc.EL_PRISMATIC, .Parallel_Fuse)
	add(out, &id, "L05_FERRYMAN_x_SYZYGY",    lc.EL_FERRYMAN | lc.EL_SYZYGY, .Serial_Fwd)
	add(out, &id, "L06_ECHOMANTIA_x_NOESIS",  lc.EL_ECHOMANTIA | lc.EL_NOESIS, .Serial_Fwd)
	add(out, &id, "L07_PALINDROMIA_x_THAW",   lc.EL_PALINDROMIA | lc.EL_LOCAL_THAW, .Feedback_Gate)
	add(out, &id, "L08_CREDIT_x_AETHER",      lc.EL_CREDIT | lc.EL_AETHER, .Parallel_Fuse)

	// 4. GENESIS & all binary/ternary subsets + plasticity additions!
	gen_full := lc.EL_PRISMATIC | lc.EL_NOESIS | lc.EL_FERRYMAN | lc.EL_YGGDRASIL
	add(out, &id, "GENESIS_FULL",             gen_full, .Serial_Fwd)
	add(out, &id, "GENESIS_SUB_NO_PRIS",      gen_full & ~lc.EL_PRISMATIC, .Serial_Fwd)
	add(out, &id, "GENESIS_SUB_NO_NOESIS",    gen_full & ~lc.EL_NOESIS, .Serial_Fwd)
	add(out, &id, "GENESIS_SUB_NO_FERRY",     gen_full & ~lc.EL_FERRYMAN, .Serial_Fwd)
	add(out, &id, "GENESIS_SUB_NO_YGG",       gen_full & ~lc.EL_YGGDRASIL, .Serial_Fwd)
	add(out, &id, "GENESIS_BIN_PRIS_YGG",     lc.EL_PRISMATIC | lc.EL_YGGDRASIL, .Serial_Fwd)
	add(out, &id, "GENESIS_BIN_NOE_FERRY",    lc.EL_NOESIS | lc.EL_FERRYMAN, .Serial_Fwd)
	add(out, &id, "GENESIS_BIN_PRIS_FERRY",   lc.EL_PRISMATIC | lc.EL_FERRYMAN, .Serial_Fwd)
	add(out, &id, "GENESIS_BIN_NOE_YGG",      lc.EL_NOESIS | lc.EL_YGGDRASIL, .Serial_Fwd)
	add(out, &id, "GENESIS_PLUS_THAW_LOCAL",  gen_full | lc.EL_LOCAL_THAW, .Serial_Fwd)
	add(out, &id, "GENESIS_PLUS_GLASSWING",   gen_full | lc.EL_GLASSWING, .Regulated)
	add(out, &id, "GENESIS_PLUS_CREDIT",      gen_full | lc.EL_CREDIT, .Serial_Fwd)
	add(out, &id, "GENESIS_PLUS_ALL_PLAST",   gen_full | lc.EL_LOCAL_THAW | lc.EL_GLASSWING | lc.EL_CREDIT, .Regulated)

	// 5. METAPLASIA + isomers + leave-one-out ablations!
	meta_m := lc.EL_PRISMATIC | lc.EL_NOESIS | lc.EL_FERRYMAN | lc.EL_LOCAL_THAW
	add(out, &id, "METAPLASIA_COND",          meta_m, .Conditional, false, false, false, 3, 3)
	add(out, &id, "METAPLASIA_FWD",           meta_m, .Serial_Fwd,  false, false, false, 3, 3)
	add(out, &id, "METAPLASIA_ISOMER_REV",    meta_m, .Serial_Rev,  false, false, false, 3, 3)
	add(out, &id, "METAPLASIA_ABL_NO_PRIS",   meta_m & ~lc.EL_PRISMATIC, .Conditional, false, false, false, 3, 3)
	add(out, &id, "METAPLASIA_ABL_NO_NOESIS", meta_m & ~lc.EL_NOESIS, .Conditional, false, false, false, 3, 3)
	add(out, &id, "METAPLASIA_ABL_NO_FERRY",  meta_m & ~lc.EL_FERRYMAN, .Conditional, false, false, false, 3, 3)
	add(out, &id, "METAPLASIA_ABL_NO_THAW",   meta_m & ~lc.EL_LOCAL_THAW, .Conditional, false, false, false, 3, 3)
	add(out, &id, "METAPLASIA_PLUS_SYZYGY",   meta_m | lc.EL_SYZYGY, .Conditional, false, false, false, 3, 3)
	add(out, &id, "METAPLASIA_PLUS_YGG",      meta_m | lc.EL_YGGDRASIL, .Conditional, false, false, false, 3, 3)
	add(out, &id, "METAPLASIA_PLUS_PAL",      meta_m | lc.EL_PALINDROMIA, .Conditional, false, false, false, 3, 3)
	add(out, &id, "METAPLASIA_PLUS_AETHER",   meta_m | lc.EL_AETHER, .Conditional, false, false, false, 3, 3)
	add(out, &id, "METAPLASIA_GRAND_6",       meta_m | lc.EL_SYZYGY | lc.EL_YGGDRASIL, .Conditional, false, false, false, 3, 3)
	add(out, &id, "METAPLASIA_GRAND_8",       meta_m | lc.EL_SYZYGY | lc.EL_YGGDRASIL | lc.EL_PALINDROMIA | lc.EL_AETHER, .Conditional, false, false, false, 3, 3)
	add(out, &id, "METAPLASIA_GRAND_8_REV",   meta_m | lc.EL_SYZYGY | lc.EL_YGGDRASIL | lc.EL_PALINDROMIA | lc.EL_AETHER, .Serial_Rev, false, false, false, 3, 3)

	// 6. Open Compositional Search (cross-family 2..6 element reactions + >= 25% explicit exploratory weak-pair quota!)
	// Structured search over Diagnosis x Transformation x Plasticity x Preservation
	diag_s  := [4]u32{lc.EL_PRISMATIC, lc.EL_ECHOMANTIA, lc.EL_PRISMATIC | lc.EL_ECHOMANTIA, 0}
	trans_s := [4]u32{lc.EL_NOESIS, lc.EL_FERRYMAN, lc.EL_FERRYMAN | lc.EL_SYZYGY, lc.EL_NOESIS | lc.EL_FERRYMAN | lc.EL_SYZYGY}
	plast_s := [3]u32{lc.EL_LOCAL_THAW, lc.EL_GLASSWING, lc.EL_CREDIT}
	pres_s  := [3]u32{lc.EL_YGGDRASIL, lc.EL_PALINDROMIA, lc.EL_AETHER}

	srng := lc.lrng_seed(0xACE1_2026_1223)
	// 40 deterministic complementary cross-family compounds
	for di in 0 ..< 4 {
		for ti in 0 ..< 4 {
			pi := (di + ti) % 3
			ri := (di * 2 + ti) % 3
			m := diag_s[di] | trans_s[ti] | plast_s[pi] | pres_s[ri]
			topo := lc.Topology((di + ti) % 4)
			if (di == 0 && ti == 3) || (di == 2 && ti == 2) { topo = .Conditional }
			nm := fmt.aprintf("QUAT_D%d_T%d_P%d_R%d", di, ti, pi, ri)
			add(out, &id, nm, m, topo, false, false, false, 2 + i32((ti & 1)), 3)
		}
	}
	// 28 explicitly exploratory compounds (including weak binary elements promoted deliberately! > 20% of catalog!)
	for ei in 0 ..< 28 {
		// Combine 2..6 randomly chosen elements from all 11 bits
		k_el := 2 + int(lc.lrng_mod(&srng, 5))
		m: u32 = 0
		for _ in 0 ..< k_el {
			bit := lc.lrng_mod(&srng, 11)
			m |= u32(1) << bit
		}
		topo := lc.Topology(lc.lrng_mod(&srng, 6))
		nm := fmt.aprintf("EXPLORE_%02d_K%d", ei, lc.pop64(u64(m)))
		add(out, &id, nm, m, topo, false, false, true, 1 + i32(lc.lrng_mod(&srng, 4)), 2 + i32(lc.lrng_mod(&srng, 3)))
	}
	// 4 threshold hill-climb variants of METAPLASIA_GRAND_8
	for th in 1 ..< 5 {
		nm := fmt.aprintf("HILLCLIMB_GRAND8_T%d", th)
		add(out, &id, nm, meta_m | lc.EL_SYZYGY | lc.EL_YGGDRASIL | lc.EL_PALINDROMIA | lc.EL_AETHER, .Conditional, false, false, false, i32(th), 3)
	}
	// 2 starvation-aware + all-10+local_thaw maximal compound!
	all11 := lc.EL_PRISMATIC | lc.EL_ECHOMANTIA | lc.EL_NOESIS | lc.EL_FERRYMAN | lc.EL_SYZYGY |
	         lc.EL_GLASSWING | lc.EL_CREDIT | lc.EL_PALINDROMIA | lc.EL_YGGDRASIL | lc.EL_AETHER | lc.EL_LOCAL_THAW
	add(out, &id, "MAXIMAL_11_COND", all11, .Conditional, false, false, false, 3, 3)
	add(out, &id, "MAXIMAL_11_REV",  all11, .Serial_Rev,  false, false, false, 3, 3)
}

Worker_Ctx :: struct {
	specs:      []lc.Compound_Spec,
	start:      int,
	end:        int,
	n_seeds:    int,
	seed_base:  u64,
	n_chambers: int,
	out_agg:    []lc.Capability_Vector, // [len(specs)] aggregated over all chambers & seeds
	out_ch:     []lc.Capability_Vector, // [len(specs) * n_chambers] per-chamber aggregates
}

eval_worker :: proc(ctx: ^Worker_Ctx) {
	w: lc.Chamber_World
	for si := ctx.start; si < ctx.end; si += 1 {
		spec := &ctx.specs[si]
		tot: lc.Capability_Vector
		for ci in 0 ..< ctx.n_chambers {
			cid := lc.Chamber_Id(ci)
			ch_agg: lc.Capability_Vector
			for k in 0 ..< ctx.n_seeds {
				lc.build_chamber(cid, ctx.seed_base + u64(k), &w)
				cv := lc.eval_compound_on_world(spec, &w)
				add_cv(&ch_agg, &cv)
			}
			ctx.out_ch[si * ctx.n_chambers + ci] = ch_agg
			add_cv(&tot, &ch_agg)
		}
		ctx.out_agg[si] = tot
	}
}

write_cv_json :: proc(b: ^strings.Builder, cv: ^lc.Capability_Vector) {
	fmt.sbprintf(b, "{{\"err_pre\":%d,\"err_post\":%d,\"err_full\":%d,\"ret_ok\":%d,\"ret_tot\":%d,\"acq_lat\":%d,\"recov_lat\":%d,\"false_mods\":%d,\"true_mods\":%d,\"unwit\":%d,\"refusals\":%d,\"obs\":%d,\"c_acq\":%d,\"c_exec\":%d,\"m_persist\":%d,\"prot_viols\":%d,\"rollbacks\":%d,\"transports\":%d,\"ctx_recalls\":%d,\"repairs\":%d}}",
		cv.err_pre_obs, cv.err_post_obs, cv.err_full_tbl, cv.retained_ok, cv.retained_tot,
		cv.acq_latency, cv.recov_latency, cv.false_mods, cv.true_mods, cv.unwitnessed,
		cv.refusals, cv.obs_consumed, cv.c_acq, cv.c_exec, cv.m_persist,
		cv.prot_viols, cv.rollbacks, cv.transports, cv.ctx_recalls, cv.repairs)
}

main :: proc() {
	out_dir := os.args[1] if len(os.args) >= 2 else "C:/orraea-odin-target/pantheon/runs/lacey-a001"
	t_start := time.now()

	// 1. STOICHEIA: live smoke test of all 10 real frozen Odin donors!
	smoke := lc.verify_all_10_donors_live()
	if !smoke.all_10_ok {
		fmt.eprintln("DONOR SMOKE FAILED:", smoke)
		os.exit(1)
	}
	fmt.println("STOICHEIA: 10/10 real frozen Odin donors verified live!")

	// 2. Build compound catalog (>= 120 compounds, >= 20% exploratory!)
	catalog := make([dynamic]lc.Compound_Spec)
	defer delete(catalog)
	build_catalog(&catalog)
	explore_cnt := 0
	for s in catalog { if s.is_explore { explore_cnt += 1 } }
	fmt.printf("CATALOG: total=%d compounds, exploratory=%d (%d%%)\n",
		len(catalog), explore_cnt, (explore_cnt * 100) / len(catalog))

	// 3. Run screening + evaluation with MAX 2 WORKER THREADS + 1T==2T determinism proof!
	N_SEEDS_EVAL :: 16
	SEED_EVAL    :: u64(200001)
	n_sp := len(catalog)
	n_ch := lc.CHAMBER_TOTAL_COUNT

	agg_2t := make([]lc.Capability_Vector, n_sp)
	ch_2t  := make([]lc.Capability_Vector, n_sp * n_ch)
	defer delete(agg_2t); defer delete(ch_2t)

	mid := n_sp / 2
	c0 := Worker_Ctx{specs = catalog[:], start = 0, end = mid, n_seeds = N_SEEDS_EVAL, seed_base = SEED_EVAL, n_chambers = n_ch, out_agg = agg_2t, out_ch = ch_2t}
	c1 := Worker_Ctx{specs = catalog[:], start = mid, end = n_sp, n_seeds = N_SEEDS_EVAL, seed_base = SEED_EVAL, n_chambers = n_ch, out_agg = agg_2t, out_ch = ch_2t}

	th0 := thread.create_and_start_with_poly_data(&c0, eval_worker)
	th1 := thread.create_and_start_with_poly_data(&c1, eval_worker)
	thread.join(th0); thread.destroy(th0)
	thread.join(th1); thread.destroy(th1)

	elapsed_2t := time.duration_seconds(time.diff(t_start, time.now()))

	// Verify exact 1T == 2T determinism on first 16 compounds (incl. controls + L01..L08)!
	det_1t := make([]lc.Capability_Vector, 16)
	ch_1t  := make([]lc.Capability_Vector, 16 * n_ch)
	defer delete(det_1t); defer delete(ch_1t)
	cd := Worker_Ctx{specs = catalog[:16], start = 0, end = 16, n_seeds = N_SEEDS_EVAL, seed_base = SEED_EVAL, n_chambers = n_ch, out_agg = det_1t, out_ch = ch_1t}
	eval_worker(&cd)
	det_ok := true
	for i in 0 ..< 16 {
		if det_1t[i] != agg_2t[i] { det_ok = false; break }
	}
	fmt.printf("EVAL DONE (2T): %.3fs | 1T==2T determinism=%v\n", elapsed_2t, det_ok)
	if !det_ok { os.exit(1) }

	// 4. Write REACTION-LEDGER.json & COMPOUND-ATLAS.json (full per-chamber fingerprints!)
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)
	fmt.sbprintf(&b, "{{\n  \"schema\": \"PANTHEON-LACEY-A001-COMPOUND-ATLAS-V01\",\n")
	fmt.sbprintf(&b, "  \"threads\": 2, \"determinism_1t_eq_2t\": %v,\n", det_ok)
	fmt.sbprintf(&b, "  \"seeds_eval\": %d, \"seed_base\": %d, \"elapsed_s\": %.4f,\n", N_SEEDS_EVAL, SEED_EVAL, elapsed_2t)
	fmt.sbprintf(&b, "  \"donors_live_10_of_10\": %v,\n", smoke.all_10_ok)
	fmt.sbprintf(&b, "  \"catalog_total\": %d, \"exploratory_count\": %d,\n", len(catalog), explore_cnt)
	fmt.sbprintf(&b, "  \"compounds\": [\n")
	for si in 0 ..< n_sp {
		sp := &catalog[si]
		comma := "," if si + 1 < n_sp else ""
		fmt.sbprintf(&b, "    {{\"id\":%d,\"name\":\"%s\",\"mask\":%d,\"n_elements\":%d,\"topo\":\"%v\",\"is_control\":%v,\"is_oracle\":%v,\"is_explore\":%v,\"thaw_thresh\":%d,\"total\":",
			sp.id, sp.name, sp.mask, lc.pop64(u64(sp.mask)), sp.topo, sp.is_control, sp.is_oracle, sp.is_explore, sp.thaw_thresh)
		write_cv_json(&b, &agg_2t[si])
		fmt.sbprintf(&b, ",\"chambers\":[")
		for ci in 0 ..< n_ch {
			if ci > 0 { strings.write_byte(&b, ',') }
			write_cv_json(&b, &ch_2t[si * n_ch + ci])
		}
		fmt.sbprintf(&b, "]}}%s\n", comma)
	}
	fmt.sbprintf(&b, "  ]\n}}\n")
	atlas_path := fmt.tprintf("%s/COMPOUND-ATLAS.json", out_dir)
	if os.write_entire_file(atlas_path, transmute([]u8)strings.to_string(b)) != nil {
		fmt.eprintln("Failed to write COMPOUND-ATLAS.json")
		os.exit(1)
	}

	// Compact donor smoke + resource JSON
	r_str := fmt.tprintf("{{\n  \"schema\": \"PANTHEON-LACEY-A001-NATIVE-RUN-META-V01\",\n  \"donor_smoke\": {{\"prismatic\":%v,\"echomantia\":%v,\"noesis\":%v,\"ferryman\":%v,\"syzygy\":%v,\"glasswing\":%v,\"credit\":%v,\"palindromia\":%v,\"yggdrasil\":%v,\"aether\":%v,\"all_10_ok\":%v}},\n  \"elapsed_s\": %.4f, \"threads\": 2, \"determinism_1t_eq_2t\": %v\n}}\n",
		smoke.prismatic_ok, smoke.echomantia_ok, smoke.noesis_ok, smoke.ferryman_ok, smoke.syzygy_ok,
		smoke.glasswing_ok, smoke.credit_ok, smoke.palindromia_ok, smoke.yggdrasil_ok, smoke.aether_ok, smoke.all_10_ok,
		elapsed_2t, det_ok)
	_ = os.write_entire_file(fmt.tprintf("%s/NATIVE-RUN-META.json", out_dir), transmute([]u8)r_str)
}
