package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strings"
import "core:time"
import heph "../../hephaestus/src"
import pr2  "../src"

MAX_BATCH :: u32(65536)

Gpu_Runner :: struct {
	ctx: ^heph.Heph_Vk_Ctx, pipe: heph.Heph_Pipeline, has_gpu: bool,
	stg_t, dev_t, dev_d, dev_r, stg_r: heph.Heph_Buffer,
	gpu_ms: f64, dispatches: u64,
}

Cand_Spec :: struct {
	name:        string,
	genome_bits: u32,
	mode_flags:  u32,
}

Cand_Eval :: struct {
	spec:         Cand_Spec,
	all14_ca:     u64,
	post_cp:      u64,
	c7_ca:        u64,
	n20_ca:       u64,
	h_ca:         [8]u64,
	h5_morphs:    u64,
	docks_made:   u64,
	docks_vetoed: u64,
	morphs_made:  u64,
	echo_frozen:  u64,
	work_ops:     u64,
	eps_per_cell: u32,
	ticks:        u32,
	fitness:      f64,
	all14_pct:    f64,
	post_pct:     f64,
	c7_pct:       f64,
	n20_pct:      f64,
	h5m_ep:       f64,
	ops_ep:       f64,
	dig:          u64,
}

gpu_init :: proc(r: ^Gpu_Runner, spv: string) -> bool {
	ctx, err := heph.heph_vk_init(true); if err != .None { return false }
	pipe, perr := heph.heph_pipe_load(ctx, spv); if perr != .None { heph.heph_vk_destroy(ctx); return false }
	tb := u64(MAX_BATCH) * size_of(pr2.Pr2_Task_32); rb := u64(MAX_BATCH) * size_of(pr2.Pr2_Result_32)
	e0, e1, e2, e3, e4: heph.Heph_Error
	r.stg_t, e0 = heph.heph_buf_create(ctx, tb, false)
	r.dev_t, e1 = heph.heph_buf_create(ctx, tb, true)
	r.dev_d, e2 = heph.heph_buf_create(ctx, 256, true)
	r.dev_r, e3 = heph.heph_buf_create(ctx, rb, true)
	r.stg_r, e4 = heph.heph_buf_create(ctx, rb, false)
	if e0 != .None || e1 != .None || e2 != .None || e3 != .None || e4 != .None {
		heph.heph_pipe_destroy(ctx, &pipe); heph.heph_vk_destroy(ctx); return false
	}
	r.ctx = ctx; r.pipe = pipe; r.has_gpu = true
	return true
}

gpu_destroy :: proc(r: ^Gpu_Runner) {
	if !r.has_gpu { return }
	heph.heph_buf_destroy(r.ctx, &r.stg_t); heph.heph_buf_destroy(r.ctx, &r.dev_t)
	heph.heph_buf_destroy(r.ctx, &r.dev_d); heph.heph_buf_destroy(r.ctx, &r.dev_r)
	heph.heph_buf_destroy(r.ctx, &r.stg_r); heph.heph_pipe_destroy(r.ctx, &r.pipe)
	heph.heph_vk_destroy(r.ctx); r.has_gpu = false
}

gpu_run_chunk :: proc(r: ^Gpu_Runner, tasks: []pr2.Pr2_Task_32, out: []pr2.Pr2_Result_32) -> bool {
	cnt := u32(len(tasks)); if cnt == 0 { return true }
	tb := u64(cnt) * size_of(pr2.Pr2_Task_32); rb := u64(cnt) * size_of(pr2.Pr2_Result_32)
	mem.copy(r.stg_t.mapped, &tasks[0], int(tb))
	if heph.heph_copy_buf(r.ctx, &r.stg_t, &r.dev_t, tb) != .None { return false }
	dt, derr := heph.heph_dispatch_timed(r.ctx, &r.pipe, &r.dev_t, &r.dev_d, &r.dev_r, heph.Push_Params{n = cnt}, (cnt + pr2.PR2_WG_SIZE - 1) / pr2.PR2_WG_SIZE)
	if derr != .None { return false }
	r.gpu_ms += dt; r.dispatches += 1
	if heph.heph_copy_buf(r.ctx, &r.dev_r, &r.stg_r, rb) != .None { return false }
	mem.copy(&out[0], r.stg_r.mapped, int(rb))
	return true
}

host_lcg :: proc(s: ^u64) -> u32 {
	s^ = s^ * 6364136223846793005 + 1442695040888963407
	return u32(s^ >> 32)
}

rand_genome :: proc(s: ^u64, lock_brick0: bool) -> u32 {
	g := pr2.Pr2_Genome{
		topo     = host_lcg(s) % 5,
		court    = host_lcg(s) % 4,
		airlock  = host_lcg(s) % 3,
		hyst     = host_lcg(s) % 4,
		walsh    = host_lcg(s) % 4,
		dock     = host_lcg(s) % 4,
		prior    = host_lcg(s) % 3,
		brick    = 0 if lock_brick0 else (host_lcg(s) % 3),
		echo_win = host_lcg(s) % 3,
		scope    = host_lcg(s) % 3,
	}
	return pr2.pr2_pack_genome(g)
}

mutate_genome :: proc(s: ^u64, bits: u32, n_mut: int, lock_brick0: bool) -> u32 {
	g := pr2.pr2_unpack_genome(bits)
	for _ in 0 ..< n_mut {
		gene := host_lcg(s) % 10
		switch gene {
		case 0: g.topo     = host_lcg(s) % 5
		case 1: g.court    = host_lcg(s) % 4
		case 2: g.airlock  = host_lcg(s) % 3
		case 3: g.hyst     = host_lcg(s) % 4
		case 4: g.walsh    = host_lcg(s) % 4
		case 5: g.dock     = host_lcg(s) % 4
		case 6: g.prior    = host_lcg(s) % 3
		case 7: g.brick    = 0 if lock_brick0 else (host_lcg(s) % 3)
		case 8: g.echo_win = host_lcg(s) % 3
		case 9: g.scope    = host_lcg(s) % 3
		}
	}
	if lock_brick0 { g.brick = 0 }
	return pr2.pr2_pack_genome(g)
}

cross_genome :: proc(s: ^u64, a_bits, b_bits: u32, lock_brick0: bool) -> u32 {
	a := pr2.pr2_unpack_genome(a_bits)
	b := pr2.pr2_unpack_genome(b_bits)
	m := host_lcg(s)
	g := pr2.Pr2_Genome{
		topo     = a.topo     if (m & 1) == 0 else b.topo,
		court    = a.court    if (m & 2) == 0 else b.court,
		airlock  = a.airlock  if (m & 4) == 0 else b.airlock,
		hyst     = a.hyst     if (m & 8) == 0 else b.hyst,
		walsh    = a.walsh    if (m & 16) == 0 else b.walsh,
		dock     = a.dock     if (m & 32) == 0 else b.dock,
		prior    = a.prior    if (m & 64) == 0 else b.prior,
		brick    = 0 if lock_brick0 else (a.brick if (m & 128) == 0 else b.brick),
		echo_win = a.echo_win if (m & 256) == 0 else b.echo_win,
		scope    = a.scope    if (m & 512) == 0 else b.scope,
	}
	return pr2.pr2_pack_genome(g)
}

genome_desc :: proc(bits: u32) -> string {
	g := pr2.pr2_unpack_genome(bits)
	return fmt.tprintf("%s|%s|%s|%s|%s|%s|%s|%s|%s|%s",
		pr2.PR2_TOPO_NAMES[g.topo], pr2.PR2_COURT_NAMES[g.court], pr2.PR2_AIRLOCK_NAMES[g.airlock],
		pr2.PR2_HYST_NAMES[g.hyst], pr2.PR2_WALSH_NAMES[g.walsh], pr2.PR2_DOCK_NAMES[g.dock],
		pr2.PR2_PRIOR_NAMES[g.prior], pr2.PR2_BRICK_NAMES[g.brick], pr2.PR2_ECHO_NAMES[g.echo_win],
		pr2.PR2_SCOPE_NAMES[g.scope])
}

eval_candidates :: proc(
	r: ^Gpu_Runner,
	tasks: []pr2.Pr2_Task_32,
	out: []pr2.Pr2_Result_32,
	specs: []Cand_Spec,
	eps_per_cell: u32,
	ticks: u32,
	seed_base: u32,
	results: []Cand_Eval,
) -> (root: u64, ok: bool) {
	// Evaluate each candidate across all 16 (2 noise x 8 habitats) x eps_per_cell densely!
	t_buf_cap := int(MAX_BATCH)
	for ci := 0; ci < len(specs); ci += 1 {
		ev := Cand_Eval{spec = specs[ci], eps_per_cell = eps_per_cell, ticks = ticks}
		// Build tasks in chunks of <= MAX_BATCH
		total_ep := int(pr2.PR2_CELLS_PER_G) * int(eps_per_cell)
		offset := 0
		for offset < total_ep {
			cnt := min(t_buf_cap, total_ep - offset)
			for j := 0; j < cnt; j += 1 {
				idx := offset + j
				ep := u32(idx % int(eps_per_cell))
				cell := idx / int(eps_per_cell)
				h := u32(cell % 8)
				e := u32(cell / 8)
				tasks[j] = pr2.Pr2_Task_32{
					genome_bits = specs[ci].genome_bits,
					mode_flags  = specs[ci].mode_flags,
					noise_id    = e,
					habitat     = h,
					seed        = u32(seed_base + ep * 7919 + h * 104729 + e * 17),
					ticks       = ticks,
				}
			}
			if !gpu_run_chunk(r, tasks[:cnt], out[:cnt]) { return 0, false }
			for j := 0; j < cnt; j += 1 {
				res := out[j]
				t0 := tasks[j]
				ev.h_ca[t0.habitat] += u64(res.correct_all)
				if t0.habitat == 5 {
					ev.h5_morphs += u64(res.morphs_made)
				} else {
					ev.all14_ca += u64(res.correct_all)
					ev.post_cp  += u64(res.correct_post)
					if t0.noise_id == 0 { ev.c7_ca += u64(res.correct_all) } else { ev.n20_ca += u64(res.correct_all) }
					ev.docks_made   += u64(res.docks_made)
					ev.docks_vetoed += u64(res.docks_vetoed)
					ev.morphs_made  += u64(res.morphs_made)
					ev.echo_frozen  += u64(res.echo_frozen)
					ev.work_ops     += u64(res.work_ops)
				}
				ev.dig ~= u64(res.state_digest) * 0x9E37_79B9_7F4A_7C15
			}
			offset += cnt
		}
		den14 := f64(14 * u64(eps_per_cell) * u64(ticks))
		den7  := f64(7 * u64(eps_per_cell) * u64(ticks))
		den_p := f64(14 * u64(eps_per_cell) * u64(ticks - 48))
		ev.all14_pct = 100.0 * f64(ev.all14_ca) / den14
		ev.post_pct  = 100.0 * f64(ev.post_cp) / den_p
		ev.c7_pct    = 100.0 * f64(ev.c7_ca) / den7
		ev.n20_pct   = 100.0 * f64(ev.n20_ca) / den7
		ev.h5m_ep    = f64(ev.h5_morphs) / f64(2 * u64(eps_per_cell))
		ev.ops_ep    = f64(ev.work_ops) / f64(14 * u64(eps_per_cell))
		// Multi-objective honest training fitness: structured accuracy + post-switch recovery - H5 thrashing penalty
		ev.fitness = ev.all14_pct + 0.15 * ev.post_pct - 0.04 * ev.h5m_ep
		results[ci] = ev
		root ~= ev.dig ~ (u64(ci + 1) * 0xBF58_476D_1CE4_E5B9)
	}
	return root, true
}

run_hill_climb :: proc(
	r: ^Gpu_Runner,
	tasks: []pr2.Pr2_Task_32,
	out: []pr2.Pr2_Result_32,
	track_name: string,
	lock_brick0: bool,
	seed_init: u64,
	init_seeds: []u32,
) -> (top5: [5]Cand_Eval, total_unique: int, best_per_gen: [7]f64, ok: bool) {
	rng := seed_init
	seen := make(map[u32]bool)
	defer delete(seen)

	archive := make([dynamic]Cand_Eval)
	defer delete(archive)

	// Generation 0: Spaghetti Throw (128 random + initial seeds)
	gen_specs := make([dynamic]Cand_Spec); defer delete(gen_specs)
	for sb in init_seeds {
		g := pr2.pr2_unpack_genome(sb)
		if lock_brick0 { g.brick = 0 }
		b := pr2.pr2_pack_genome(g)
		if !seen[b] {
			seen[b] = true
			append(&gen_specs, Cand_Spec{name = track_name, genome_bits = b, mode_flags = 0})
		}
	}
	for len(gen_specs) < 144 {
		b := rand_genome(&rng, lock_brick0)
		if !seen[b] {
			seen[b] = true
			append(&gen_specs, Cand_Spec{name = track_name, genome_bits = b, mode_flags = 0})
		}
	}

	gen_res := make([]Cand_Eval, len(gen_specs))
	_, eok := eval_candidates(r, tasks, out, gen_specs[:], 128, pr2.PR2_TICKS_SHORT, 0x2000_0000, gen_res)
	if !eok { delete(gen_res); return top5, 0, best_per_gen, false }
	for ev in gen_res { append(&archive, ev) }
	delete(gen_res)

	slice.sort_by(archive[:], proc(a, b: Cand_Eval) -> bool { return a.fitness > b.fitness })
	best_per_gen[0] = archive[0].all14_pct
	fmt.printf("  [%s] Gen 0 (Spaghetti %3d): best All14=%5.2f%% (post=%5.2f%% H5m=%4.2f fit=%6.2f) %s\n",
		track_name, len(archive), archive[0].all14_pct, archive[0].post_pct, archive[0].h5m_ep, archive[0].fitness, genome_desc(archive[0].spec.genome_bits))

	// Generations 1..6: Evolutionary Hill-Climb (crossover + 1-gene + 2-gene + fresh spaghetti!)
	for gen := 1; gen <= 6; gen += 1 {
		clear(&gen_specs)
		elites := min(10, len(archive))
		// 20 crossover + 1-gene mutation
		tries := 0
		for len(gen_specs) < 20 && tries < 500 {
			tries += 1
			pa := archive[host_lcg(&rng) % u32(elites)].spec.genome_bits
			pb := archive[host_lcg(&rng) % u32(elites)].spec.genome_bits
			child := cross_genome(&rng, pa, pb, lock_brick0)
			child = mutate_genome(&rng, child, 1, lock_brick0)
			if !seen[child] {
				seen[child] = true
				append(&gen_specs, Cand_Spec{name = track_name, genome_bits = child, mode_flags = 0})
			}
		}
		// 16 targeted 1-gene local hill-climb neighbors of top-3 elites!
		tries = 0
		for len(gen_specs) < 36 && tries < 500 {
			tries += 1
			pa := archive[host_lcg(&rng) % u32(min(3, elites))].spec.genome_bits
			child := mutate_genome(&rng, pa, 1, lock_brick0)
			if !seen[child] {
				seen[child] = true
				append(&gen_specs, Cand_Spec{name = track_name, genome_bits = child, mode_flags = 0})
			}
		}
		// 12 fresh wild spaghetti + 2-gene jumps (avoid local traps!)
		tries = 0
		for len(gen_specs) < 48 && tries < 500 {
			tries += 1
			child: u32
			if (tries & 1) == 0 {
				pa := archive[host_lcg(&rng) % u32(elites)].spec.genome_bits
				child = mutate_genome(&rng, pa, 2, lock_brick0)
			} else {
				child = rand_genome(&rng, lock_brick0)
			}
			if !seen[child] {
				seen[child] = true
				append(&gen_specs, Cand_Spec{name = track_name, genome_bits = child, mode_flags = 0})
			}
		}
		if len(gen_specs) == 0 { break }
		gr := make([]Cand_Eval, len(gen_specs))
		_, gok := eval_candidates(r, tasks, out, gen_specs[:], 128, pr2.PR2_TICKS_SHORT, 0x2000_0000, gr)
		if !gok { delete(gr); return top5, 0, best_per_gen, false }
		for ev in gr { append(&archive, ev) }
		delete(gr)
		slice.sort_by(archive[:], proc(a, b: Cand_Eval) -> bool { return a.fitness > b.fitness })
		best_per_gen[gen] = archive[0].all14_pct
		fmt.printf("  [%s] Gen %d (Total %3d): best All14=%5.2f%% (post=%5.2f%% H5m=%4.2f fit=%6.2f) %s\n",
			track_name, gen, len(archive), archive[0].all14_pct, archive[0].post_pct, archive[0].h5m_ep, archive[0].fitness, genome_desc(archive[0].spec.genome_bits))
	}

	for k := 0; k < 5 && k < len(archive); k += 1 { top5[k] = archive[k] }
	return top5, len(archive), best_per_gen, true
}

main :: proc() {
	spv_path := "C:\\orraea-odin-target\\proteus-a002\\spv\\proteus_a002.spv"
	out_path := "C:\\orraea-odin-target\\proteus-a002\\proteus_a002_results.json"
	if len(os.args) > 1 { spv_path = os.args[1] }
	if len(os.args) > 2 { out_path = os.args[2] }

	t_all := time.now()
	runner: Gpu_Runner
	if !gpu_init(&runner, spv_path) { fmt.eprintln("GPU init failed!"); os.exit(1) }
	defer gpu_destroy(&runner)

	tasks := make([]pr2.Pr2_Task_32, MAX_BATCH); defer delete(tasks)
	out   := make([]pr2.Pr2_Result_32, MAX_BATCH); defer delete(out)

	// ========================================================================
	// STAGE 0: DIRECT CONJECTURE & LAW ABLATIONS (Train Seeds 0x1000_0000+)
	// ========================================================================
	base_a4 := pr2.Pr2_Genome{topo=0, court=0, airlock=0, hyst=0, walsh=0, dock=1, prior=0, brick=0, echo_win=0, scope=0}
	mk := proc(g: pr2.Pr2_Genome) -> u32 { return pr2.pr2_pack_genome(g) }

	g_star := base_a4; g_star.topo = 1
	g_oy   := base_a4; g_oy.topo = 2
	g_mito := base_a4; g_mito.topo = 3
	g_fano := base_a4; g_fano.topo = 4
	g_qst  := base_a4; g_qst.court = 1
	g_scq  := base_a4; g_scq.court = 2
	g_sca  := base_a4; g_sca.court = 3
	g_air2 := base_a4; g_air2.airlock = 2
	g_bm   := base_a4; g_bm.hyst = 1
	g_mu   := base_a4; g_mu.hyst = 2
	g_c3   := base_a4; g_c3.hyst = 1; g_c3.airlock = 2; g_c3.walsh = 2
	g_frug := base_a4; g_frug.prior = 1
	g_theo := pr2.Pr2_Genome{topo=3, court=2, airlock=2, hyst=2, walsh=2, dock=2, prior=1, brick=0, echo_win=2, scope=1}

	s0_specs := [16]Cand_Spec{
		{"A001_EXACT_A4",        mk(base_a4), pr2.PR2_MODE_A001_A4},
		{"A1_CHEAP_RIVAL",       mk(base_a4), pr2.PR2_MODE_A1},
		{"A5_RANDOM_RIVAL",      mk(base_a4), pr2.PR2_MODE_A5},
		{"CONJ1_STATIC_STAR",    mk(g_star),  0},
		{"CONJ1_OUROBOROS_Y",    mk(g_oy),    0},
		{"CONJ1_MITOSIS_STAR_Y", mk(g_mito),  0},
		{"LAW2_FANO_CYCLIC_21",  mk(g_fano),  0},
		{"LAW8_QST_SIGNED",      mk(g_qst),   0},
		{"CONJ8_SOFT_COURT_Q",   mk(g_scq),   0},
		{"CONJ8_SOFT_COURT_A",   mk(g_sca),   0},
		{"CONJ3_AIRLOCK_2T",     mk(g_air2),  0},
		{"CONJ3_BOYER_MOORE",    mk(g_bm),    0},
		{"CONJ3_ADAPT_MU",       mk(g_mu),    0},
		{"CONJ3_TRIAD_BM_AIR_W", mk(g_c3),    0},
		{"LAW9_FRUGAL_PRIOR",    mk(g_frug),  0},
		{"DAEDALUS_THEORY_PRIOR",mk(g_theo),  0},
	}
	s0_res := make([]Cand_Eval, len(s0_specs)); defer delete(s0_res)
	_, ok0 := eval_candidates(&runner, tasks, out, s0_specs[:], 256, pr2.PR2_TICKS_SHORT, 0x1000_0000, s0_res)
	if !ok0 { fmt.eprintln("Stage 0 failed!"); os.exit(1) }

	fmt.println("=== STAGE 0: DIRECT CONJECTURE & LAW ABLATIONS (256 eps/cell, Train Seeds) ===")
	for ev in s0_res {
		fmt.printf("  %-22s | All14=%5.2f%% (c7=%5.2f%% n20=%5.2f%%) post=%5.2f%% | H5m=%5.2f | ops=%6.0f\n",
			ev.spec.name, ev.all14_pct, ev.c7_pct, ev.n20_pct, ev.post_pct, ev.h5m_ep, ev.ops_ep)
	}

	// ========================================================================
	// STAGE 1 & 2: DUAL-TRACK EVOLUTIONARY SPAGHETTI HILL-CLIMB (Train Seeds)
	// ========================================================================
	seed_bits := [13]u32{
		mk(base_a4), mk(g_star), mk(g_oy), mk(g_mito), mk(g_fano),
		mk(g_qst), mk(g_scq), mk(g_sca), mk(g_air2), mk(g_bm), mk(g_mu), mk(g_c3), mk(g_theo),
	}
	fmt.println("\n=== STAGE 1-2A: TRACK A · MATCHED-BRICK HILL-CLIMB (brick=0 strictly fixed!) ===")
	topA, nA, progA, okA := run_hill_climb(&runner, tasks, out, "TRK_A_BRK0", true, 0xC0DE_A002_1111, seed_bits[:])
	if !okA { fmt.eprintln("Track A failed!"); os.exit(1) }

	fmt.println("\n=== STAGE 1-2B: TRACK B · FULL SPAGHETTI HILL-CLIMB (brick in 0..2 unlocked!) ===")
	topB, nB, progB, okB := run_hill_climb(&runner, tasks, out, "TRK_B_FULL", false, 0xC0DE_B002_2222, seed_bits[:])
	if !okB { fmt.eprintln("Track B failed!"); os.exit(1) }

	// ========================================================================
	// STAGE 3: UNSEEN HELD-OUT CONFIRMATION (SHORT T=128 + LONG T=1024 + PARITY!)
	// ========================================================================
	finalists := [20]Cand_Spec{
		s0_specs[0],  // A001_EXACT_A4
		s0_specs[1],  // A1_CHEAP_RIVAL
		s0_specs[2],  // A5_RANDOM_RIVAL
		s0_specs[3],  // CONJ1_STATIC_STAR
		s0_specs[4],  // CONJ1_OUROBOROS_Y
		s0_specs[5],  // CONJ1_MITOSIS_STAR_Y
		s0_specs[6],  // LAW2_FANO_CYCLIC_21
		s0_specs[13], // CONJ3_TRIAD_BM_AIR_W
		s0_specs[8],  // CONJ8_SOFT_COURT_Q
		s0_specs[15], // DAEDALUS_THEORY_PRIOR
		{"CHAMP_A1_BRK0", topA[0].spec.genome_bits, 0},
		{"CHAMP_A2_BRK0", topA[1].spec.genome_bits, 0},
		{"CHAMP_A3_BRK0", topA[2].spec.genome_bits, 0},
		{"CHAMP_A4_BRK0", topA[3].spec.genome_bits, 0},
		{"CHAMP_A5_BRK0", topA[4].spec.genome_bits, 0},
		{"CHAMP_B1_FULL", topB[0].spec.genome_bits, 0},
		{"CHAMP_B2_FULL", topB[1].spec.genome_bits, 0},
		{"CHAMP_B3_FULL", topB[2].spec.genome_bits, 0},
		{"CHAMP_B4_FULL", topB[3].spec.genome_bits, 0},
		{"CHAMP_B5_FULL", topB[4].spec.genome_bits, 0},
	}

	// 3A. Exact Bit-for-Bit GPU<->CPU Parity across ALL 20 Finalists (both Short T=128 & Long T=1024!)
	p_cnt :: 5120 // 20 * 16 * 16
	p_tasks := make([]pr2.Pr2_Task_32, p_cnt); defer delete(p_tasks)
	p_gpu   := make([]pr2.Pr2_Result_32, p_cnt); defer delete(p_gpu)
	for i := 0; i < p_cnt; i += 1 {
		fi := i % 20
		rem := i / 20
		h := u32(rem % 8)
		e := u32((rem / 8) % 2)
		ep := u32(rem / 16)
		t_len := pr2.PR2_TICKS_SHORT if (ep & 1) == 0 else pr2.PR2_TICKS_LONG
		p_tasks[i] = pr2.Pr2_Task_32{
			genome_bits = finalists[fi].genome_bits,
			mode_flags  = finalists[fi].mode_flags,
			noise_id    = e,
			habitat     = h,
			seed        = u32(0xA055_0001 + i * 7919),
			ticks       = t_len,
		}
	}
	if !gpu_run_chunk(&runner, p_tasks, p_gpu) { fmt.eprintln("Parity GPU run failed!"); os.exit(1) }
	parity_mismatches := 0
	for i := 0; i < p_cnt; i += 1 {
		if pr2.pr2_run_episode_cpu(p_tasks[i]) != p_gpu[i] { parity_mismatches += 1 }
	}
	fmt.printf("\n=== STAGE 3A: EXACT GPU<->CPU PARITY (T=128 & T=1024): %d / %d mismatches ===\n", parity_mismatches, p_cnt)

	// 3B. Held-Out Short Horizon (T=128, 4,096 eps/cell -> 1,310,720 episodes = 167.8M ticks!) + Dual-Pass Determinism!
	short1 := make([]Cand_Eval, 20); defer delete(short1)
	short2 := make([]Cand_Eval, 20); defer delete(short2)
	long1  := make([]Cand_Eval, 20); defer delete(long1)

	t_conf := time.now()
	root_s1, oks1 := eval_candidates(&runner, tasks, out, finalists[:], 4096, pr2.PR2_TICKS_SHORT, 0xA000_0000, short1)
	root_s2, oks2 := eval_candidates(&runner, tasks, out, finalists[:], 4096, pr2.PR2_TICKS_SHORT, 0xA000_0000, short2)
	root_l1, okl1 := eval_candidates(&runner, tasks, out, finalists[:], 512,  pr2.PR2_TICKS_LONG,  0xB000_0000, long1)
	conf_wall_ms := time.duration_milliseconds(time.since(t_conf))
	if !oks1 || !oks2 || !okl1 { fmt.eprintln("Confirmation sweep failed!"); os.exit(1) }
	det_ok := (root_s1 == root_s2)

	fmt.printf("=== DUAL-PASS DETERMINISM: ok=%v short_root=0x%016x long_root=0x%016x | GPU=%.1f ms | conf_wall=%.1f ms ===\n",
		det_ok, root_s1, root_l1, runner.gpu_ms, conf_wall_ms)

	fmt.println("\n=== STAGE 3B & 3C: HELD-OUT CONFIRMATION (SHORT T=128 vs LONG T=1024 · LAW 5 HORIZON AUDIT!) ===")
	for i := 0; i < 20; i += 1 {
		s := short1[i]; l := long1[i]
		den_h_s := f64(2 * 4096 * 128)
		fmt.printf("  %-21s | S128=%5.2f%% (c7=%5.2f n20=%5.2f H3=%4.1f H4=%4.1f H7=%4.1f H5m=%4.2f) | L1024=%5.2f%% (H5m=%5.2f) | dL=%+5.2f | ops=%6.0f | %s\n",
			s.spec.name, s.all14_pct, s.c7_pct, s.n20_pct,
			100.0*f64(s.h_ca[3])/den_h_s, 100.0*f64(s.h_ca[4])/den_h_s, 100.0*f64(s.h_ca[7])/den_h_s,
			s.h5m_ep, l.all14_pct, l.h5m_ep, l.all14_pct - s.all14_pct, s.ops_ep, genome_desc(s.spec.genome_bits))
	}

	// Emit complete JSON receipt
	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{")
	fmt.sbprintln(&b, `  "experiment": "proteus-a002",`)
	fmt.sbprintln(&b, `  "authority": "proposed",`)
	fmt.sbprintln(&b, `  "qualification": "HOLD",`)
	fmt.sbprintf(&b, "  \"parity_checked\": %d,\n", p_cnt)
	fmt.sbprintf(&b, "  \"parity_mismatches\": %d,\n", parity_mismatches)
	fmt.sbprintf(&b, "  \"determinism_ok\": %v,\n", det_ok)
	fmt.sbprintf(&b, "  \"short_root\": \"0x%016x\",\n", root_s1)
	fmt.sbprintf(&b, "  \"long_root\": \"0x%016x\",\n", root_l1)
	fmt.sbprintf(&b, "  \"explored_unique\": {{\"stage0\":16,\"track_a_brk0\":%d,\"track_b_full\":%d}},\n", nA, nB)
	fmt.sbprintf(&b, "  \"track_a_gen_best\": [%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f],\n",
		progA[0], progA[1], progA[2], progA[3], progA[4], progA[5], progA[6])
	fmt.sbprintf(&b, "  \"track_b_gen_best\": [%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f],\n",
		progB[0], progB[1], progB[2], progB[3], progB[4], progB[5], progB[6])

	write_arr :: proc(b: ^strings.Builder, key: string, arr: []Cand_Eval, comma_end: bool) {
		fmt.sbprintf(b, "  \"%s\": [\n", key)
		for ev, idx in arr {
			c := "," if idx + 1 < len(arr) else ""
			fmt.sbprintf(b, "    {{\"name\":\"%s\",\"genome_hex\":\"0x%06x\",\"genome_desc\":\"%s\",\"mode\":%d,\"eps_cell\":%d,\"ticks\":%d,\"all14_ca\":%d,\"post_cp\":%d,\"c7_ca\":%d,\"n20_ca\":%d,\"h_ca\":[%d,%d,%d,%d,%d,%d,%d,%d],\"h5_morphs\":%d,\"docks\":%d,\"vetoes\":%d,\"morphs\":%d,\"ops\":%d,\"dig\":\"0x%016x\"}}%s\n",
				ev.spec.name, ev.spec.genome_bits, genome_desc(ev.spec.genome_bits), ev.spec.mode_flags,
				ev.eps_per_cell, ev.ticks, ev.all14_ca, ev.post_cp, ev.c7_ca, ev.n20_ca,
				ev.h_ca[0], ev.h_ca[1], ev.h_ca[2], ev.h_ca[3], ev.h_ca[4], ev.h_ca[5], ev.h_ca[6], ev.h_ca[7],
				ev.h5_morphs, ev.docks_made, ev.docks_vetoed, ev.morphs_made, ev.work_ops, ev.dig, c)
		}
		fmt.sbprintf(b, "  ]%s\n", "," if comma_end else "")
	}

	write_arr(&b, "stage0_ablations", s0_res, true)
	write_arr(&b, "heldout_short_128", short1, true)
	write_arr(&b, "heldout_long_1024", long1, true)
	fmt.sbprintf(&b, "  \"timing_ms\": {{\"gpu_ms\":%.2f,\"conf_wall_ms\":%.2f,\"total_ms\":%.2f,\"dispatches\":%d}}\n",
		runner.gpu_ms, conf_wall_ms, time.duration_milliseconds(time.since(t_all)), runner.dispatches)
	fmt.sbprintln(&b, "}")

	_ = os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
}
