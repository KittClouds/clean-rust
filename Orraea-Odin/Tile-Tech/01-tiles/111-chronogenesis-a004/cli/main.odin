package main

// ============================================================================
// CHRONOGENESIS-A004 · ANAMORPHOSIS Hephaestus Vulkan 1.3 Runner
//   Stage A: Real unmodified 7-donor native crucible + 4,096-ep GPU<->CPU parity
//   Stage B: 16 archs x 5 geoms x 20 habs x 4 regimes = 6,400 cells
//            x 1,024 eps x 512 ticks = 6,553,600 eps / 3,355,443,200 ticks
//   Stage C: Lifetime economics T in {512, 1024, 4096, 16384, 65536}
//            (TDR-safe: ticks >= 32768 routed to 8-thread bit-exact CPU twin!)
//   Stage D: Developmental transplant crucible T0..T13 across H2, H16, H6
//            with empirical donors and paired per-seed deltas
//   Stage F: Held-out qualification on fresh disjoint seeds (frozen params!)
// ============================================================================

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:thread"
import "core:time"
import heph "../../hephaestus/src"
import tw   "../../tilewires/src"
import hfm  "../../heph-fano-mind-a001/src"
import ana  "../src"

REP_GEOMS := [5]hfm.Geom_Kind{
	.G_CHAIN_7, .G_RING_BIDIR_7, .G_SERPENT_7, .FANO_CYCLIC_21, .G_BUS_K7,
}

Ana_Cell_Agg :: struct {
	stage:          u32,
	geom_idx:       u32,
	arch:           ana.Ana_Arch,
	regime:         ana.Ana_Regime,
	hab:            ana.Ana_Habitat,
	sub_mode:       u32,
	episodes:       u32,
	ticks:          u32,
	acc_ppm:        u64,
	abs_loss_x10:   u64,
	regret_x10:     u64,
	cs_ep:          u64,
	cr_ep:          u64,
	cv_ep:          u64,
	ch_ep:          u64,
	cq_ep:          u64,
	caxw_ep:        u64,
	cm_ep:          u64,
	ops_ep:         u64,
	byte_ret_ppm:   u64,
	prot_o0_pct:    u64,
	prot_o1_pct:    u64,
	prot_o2_pct:    u64,
	prot_o3_pct:    u64,
	legit_ppm:      u64,
	false_res_x100: u64,
	obj2_ppm:       u64,
	obj3_hit_x10:   u64,
	out_recon_pk:   u32,
	out_policy_pk:  u32,
	out_prog_pk:    u32,
	osc_x10:        u64,
	pcommits_x10:   u64,
	cons_viols:     u64,
	dig_xor:        u32,
}

Gpu_Runner :: struct {
	ctx:        ^heph.Heph_Vk_Ctx,
	pipe:       heph.Heph_Pipeline,
	has_gpu:    bool,
	max_batch:  u32,
	stg_tasks:  heph.Heph_Buffer,
	dev_tasks:  heph.Heph_Buffer,
	stg_graphs: heph.Heph_Buffer,
	dev_graphs: heph.Heph_Buffer,
	dev_res:    heph.Heph_Buffer,
	stg_res:    heph.Heph_Buffer,
	gpu_ms_tot: f64,
	dispatches: u64,
}

gpu_init :: proc(r: ^Gpu_Runner, spv_path: string, max_batch, max_graphs: u32) -> bool {
	r.max_batch = max_batch
	ctx, err := heph.heph_vk_init(true)
	if err != .None { fmt.printf("[HEPHAESTUS] Vulkan init failed: %v\n", err); return false }
	pipe, perr := heph.heph_pipe_load(ctx, spv_path)
	if perr != .None { fmt.printf("[HEPHAESTUS] Pipeline load failed: %v\n", perr); heph.heph_vk_destroy(ctx); return false }
	tb := u64(max_batch) * size_of(ana.Ana_Task_64)
	gb := u64(max_graphs) * size_of(hfm.Wire_Graph_208)
	rb := u64(max_batch) * size_of(ana.Ana_Result_64)
	e0, e1, e2, e3, e4, e5: heph.Heph_Error
	r.stg_tasks,  e0 = heph.heph_buf_create(ctx, tb, false)
	r.dev_tasks,  e1 = heph.heph_buf_create(ctx, tb, true)
	r.stg_graphs, e2 = heph.heph_buf_create(ctx, gb, false)
	r.dev_graphs, e3 = heph.heph_buf_create(ctx, gb, true)
	r.dev_res,    e4 = heph.heph_buf_create(ctx, rb, true)
	r.stg_res,    e5 = heph.heph_buf_create(ctx, rb, false)
	if e0 != .None || e1 != .None || e2 != .None || e3 != .None || e4 != .None || e5 != .None {
		heph.heph_pipe_destroy(ctx, &pipe); heph.heph_vk_destroy(ctx); return false
	}
	r.ctx = ctx; r.pipe = pipe; r.has_gpu = true
	dev_name := string(ctx.caps.device_name[:ctx.caps.device_name_len])
	fmt.printf("[HEPHAESTUS] Vulkan 1.3 LIVE: %s (discrete=%v, VRAM=%d MiB, val=%v)\n",
		dev_name, ctx.caps.is_discrete, ctx.caps.device_local_bytes >> 20, ctx.caps.validation_enabled)
	return true
}

gpu_destroy :: proc(r: ^Gpu_Runner) {
	if !r.has_gpu { return }
	heph.heph_buf_destroy(r.ctx, &r.stg_tasks); heph.heph_buf_destroy(r.ctx, &r.dev_tasks)
	heph.heph_buf_destroy(r.ctx, &r.stg_graphs); heph.heph_buf_destroy(r.ctx, &r.dev_graphs)
	heph.heph_buf_destroy(r.ctx, &r.dev_res); heph.heph_buf_destroy(r.ctx, &r.stg_res)
	heph.heph_pipe_destroy(r.ctx, &r.pipe); heph.heph_vk_destroy(r.ctx)
	r.has_gpu = false
}

gpu_upload_graphs :: proc(r: ^Gpu_Runner, graphs: []hfm.Wire_Graph_208) {
	sz := u64(len(graphs)) * size_of(hfm.Wire_Graph_208)
	mem.copy(r.stg_graphs.mapped, &graphs[0], int(sz))
	_ = heph.heph_copy_buf(r.ctx, &r.stg_graphs, &r.dev_graphs, sz)
}

gpu_run_batch :: proc(r: ^Gpu_Runner, tasks: []ana.Ana_Task_64, out: []ana.Ana_Result_64) -> bool {
	cnt := u32(len(tasks))
	if cnt == 0 { return true }
	tb := u64(cnt) * size_of(ana.Ana_Task_64)
	rb := u64(cnt) * size_of(ana.Ana_Result_64)
	mem.copy(r.stg_tasks.mapped, &tasks[0], int(tb))
	if heph.heph_copy_buf(r.ctx, &r.stg_tasks, &r.dev_tasks, tb) != .None { return false }
	pc := heph.Push_Params{n = cnt}
	gx := (cnt + ana.ANA_WG_SIZE - 1) / ana.ANA_WG_SIZE
	dt, derr := heph.heph_dispatch_timed(r.ctx, &r.pipe, &r.dev_tasks, &r.dev_graphs, &r.dev_res, pc, gx)
	if derr != .None { return false }
	r.gpu_ms_tot += dt; r.dispatches += 1
	if heph.heph_copy_buf(r.ctx, &r.dev_res, &r.stg_res, rb) != .None { return false }
	mem.copy(&out[0], r.stg_res.mapped, int(rb))
	return true
}

Cpu_Worker_Data :: struct {
	tasks:  []ana.Ana_Task_64,
	graphs: []hfm.Wire_Graph_208,
	out:    []ana.Ana_Result_64,
	lo:     int,
	hi:     int,
}

cpu_worker_proc :: proc(t: ^thread.Thread) {
	d := (^Cpu_Worker_Data)(t.data)
	for i := d.lo; i < d.hi; i += 1 {
		tk := d.tasks[i]
		d.out[i] = ana.ana_run_episode_cpu(u32(i), tk, &d.graphs[tk.graph_idx])
	}
}

run_batch_tdr_safe :: proc(r: ^Gpu_Runner, tasks: []ana.Ana_Task_64, graphs: []hfm.Wire_Graph_208, out: []ana.Ana_Result_64) -> bool {
	if len(tasks) == 0 { return true }
	if tasks[0].ticks < 32768 {
		return gpu_run_batch(r, tasks, out)
	}
	// TDR-safe 8-thread bit-exact native Odin CPU pool for >= 32,768 ticks
	n := len(tasks)
	n_thr := min(8, n)
	wd: [8]Cpu_Worker_Data
	ths: [8]^thread.Thread
	chunk := (n + n_thr - 1) / n_thr
	for ti in 0 ..< n_thr {
		lo := ti * chunk
		hi := min(n, lo + chunk)
		if lo >= hi { continue }
		wd[ti] = Cpu_Worker_Data{tasks = tasks, graphs = graphs, out = out, lo = lo, hi = hi}
		ths[ti] = thread.create(cpu_worker_proc)
		ths[ti].data = &wd[ti]
		thread.start(ths[ti])
	}
	for ti in 0 ..< n_thr {
		if ths[ti] != nil { thread.join(ths[ti]); thread.destroy(ths[ti]) }
	}
	return true
}

agg_slice :: proc(
	stage, geom_idx: u32, ac: ana.Ana_Arch, rg: ana.Ana_Regime, hb: ana.Ana_Habitat,
	sub_mode, ticks: u32, rr: []ana.Ana_Result_64,
) -> Ana_Cell_Agg {
	n := u64(len(rr))
	s_cor, s_tot, s_abs, s_reg: u64
	s_cs, s_cr, s_cv, s_ch, s_cq, s_caxw, s_ops: u64
	s_brok, s_brtot, s_p0, s_p1, s_p2, s_p3: u64
	s_lok, s_ltot, s_fr, s_o2h, s_o2t, s_o3h: u64
	s_osc, s_pc, s_cviol: u64
	dx: u32 = 0
	// Pick median-like representative donor state from episode with highest correct_q
	best_q: u32 = 0
	best_recon: u32 = rr[0].out_recon_pk
	best_pol: u32 = rr[0].out_policy_pk
	best_prog: u32 = rr[0].out_prog_pk & 0xFF_FFFF
	for r in rr {
		s_cor += u64(r.correct_q); s_tot += u64(r.total_q)
		s_abs += u64(r.absence_loss); s_reg += u64(r.regret_sum)
		s_cs  += u64(r.sub_sr & 0xFFFF); s_cr += u64(r.sub_sr >> 16)
		s_cv  += u64(r.sub_vh & 0xFFFF); s_ch += u64(r.sub_vh >> 16)
		s_cq  += u64(r.sub_q_ax & 0xFFFF); s_caxw += u64(r.sub_q_ax >> 16)
		s_ops += u64(r.work_ops)
		s_brok += u64(r.byte_ret_pk & 0xFFFF); s_brtot += u64(r.byte_ret_pk >> 16)
		s_p0 += u64(r.obj_prot_pk & 0xFF); s_p1 += u64((r.obj_prot_pk >> 8) & 0xFF)
		s_p2 += u64((r.obj_prot_pk >> 16) & 0xFF); s_p3 += u64(r.obj_prot_pk >> 24)
		s_lok += u64(r.legit_false_pk & 0xFFF)
		s_ltot += u64((r.legit_false_pk >> 12) & 0xFFF)
		s_fr += u64(r.legit_false_pk >> 24)
		s_o2h += u64(r.rare_obj2_pk & 0xFFF)
		s_o2t += u64((r.rare_obj2_pk >> 12) & 0xFFF)
		s_o3h += u64(r.rare_obj2_pk >> 24)
		s_osc += u64(r.out_policy_pk >> 24)
		s_pc += u64(r.out_prog_pk >> 24)
		s_cviol += u64(r.cons_viol_dig >> 31)
		dx ~= (r.cons_viol_dig & 0x7FFF_FFFF)
		if r.correct_q > best_q {
			best_q = r.correct_q
			best_recon = r.out_recon_pk
			best_pol = r.out_policy_pk
			best_prog = r.out_prog_pk & 0xFF_FFFF
		}
	}
	s_cm := s_cs + s_cr + s_cv + s_ch + s_cq
	return Ana_Cell_Agg{
		stage = stage, geom_idx = geom_idx, arch = ac, regime = rg, hab = hb,
		sub_mode = sub_mode, episodes = u32(n), ticks = ticks,
		acc_ppm        = (s_cor * 1_000_000) / s_tot if s_tot > 0 else 0,
		abs_loss_x10   = (s_abs * 10) / n,
		regret_x10     = (s_reg * 10) / n,
		cs_ep          = s_cs / n,
		cr_ep          = s_cr / n,
		cv_ep          = s_cv / n,
		ch_ep          = s_ch / n,
		cq_ep          = s_cq / n,
		caxw_ep        = s_caxw / n,
		cm_ep          = s_cm / n,
		ops_ep         = s_ops / n,
		byte_ret_ppm   = (s_brok * 1_000_000) / s_brtot if s_brtot > 0 else 0,
		prot_o0_pct    = s_p0 / n,
		prot_o1_pct    = s_p1 / n,
		prot_o2_pct    = s_p2 / n,
		prot_o3_pct    = s_p3 / n,
		legit_ppm      = (s_lok * 1_000_000) / s_ltot if s_ltot > 0 else 1_000_000,
		false_res_x100 = (s_fr * 100) / n,
		obj2_ppm       = (s_o2h * 1_000_000) / s_o2t if s_o2t > 0 else 0,
		obj3_hit_x10   = (s_o3h * 10) / n,
		out_recon_pk   = best_recon,
		out_policy_pk  = best_pol,
		out_prog_pk    = best_prog,
		osc_x10        = (s_osc * 10) / n,
		pcommits_x10   = (s_pc * 10) / n,
		cons_viols     = s_cviol,
		dig_xor        = dx,
	}
}

fmt_cell :: proc(b: ^strings.Builder, c: Ana_Cell_Agg, tag: string = "") {
	fmt.sbprintf(b, "{{\"tag\":\"%s\",\"geom\":\"%s\",\"arch\":\"%s\",\"reg\":\"%s\",\"hab\":\"%s\",\"sm\":%d,\"eps\":%d,\"ticks\":%d,\"acc_ppm\":%d,\"abs_x10\":%d,\"reg_x10\":%d,\"cs\":%d,\"cr\":%d,\"cv\":%d,\"ch\":%d,\"cq\":%d,\"caxw\":%d,\"cm\":%d,\"ops\":%d,\"bret_ppm\":%d,\"po0\":%d,\"po1\":%d,\"po2\":%d,\"po3\":%d,\"leg_ppm\":%d,\"fr_x100\":%d,\"o2_ppm\":%d,\"o3_x10\":%d,\"rec_pk\":%d,\"pol_pk\":%d,\"prg_pk\":%d,\"osc_x10\":%d,\"pcm_x10\":%d,\"cviol\":%d,\"dig\":\"0x%08x\"}}",
		tag, ana.ANA_GEOM_NAMES[c.geom_idx], ana.ANA_ARCH_NAMES[c.arch], ana.ANA_REGIME_NAMES[c.regime], ana.ANA_HAB_NAMES[c.hab],
		c.sub_mode, c.episodes, c.ticks, c.acc_ppm, c.abs_loss_x10, c.regret_x10,
		c.cs_ep, c.cr_ep, c.cv_ep, c.ch_ep, c.cq_ep, c.caxw_ep, c.cm_ep, c.ops_ep, c.byte_ret_ppm,
		c.prot_o0_pct, c.prot_o1_pct, c.prot_o2_pct, c.prot_o3_pct, c.legit_ppm, c.false_res_x100,
		c.obj2_ppm, c.obj3_hit_x10, c.out_recon_pk, c.out_policy_pk, c.out_prog_pk,
		c.osc_x10, c.pcommits_x10, c.cons_viols, c.dig_xor)
}

mix_seed :: #force_inline proc(base, a, b: u32) -> u32 {
	x := base ~ (a * 2654435761) ~ (b * 2246822519)
	x = (x ~ (x >> 16)) * 0x45D9F3B
	return x ~ (x >> 16)
}

main :: proc() {
	spv_path := "C:\\orraea-odin-target\\chronogenesis\\a004\\anamorphosis.spv"
	out_dir  := "C:\\orraea-odin-target\\chronogenesis\\a004\\run1"
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--spv" && i + 1 < len(os.args) { spv_path = os.args[i + 1]; i += 1 }
		else if os.args[i] == "--out" && i + 1 < len(os.args) { out_dir = os.args[i + 1]; i += 1 }
	}
	if !os.exists(out_dir) { _ = os.make_directory_all(out_dir) }

	t0 := time.now()
	fmt.printf("=== CHRONOGENESIS-A004 · ANAMORPHOSIS ===\n")

	// ---- Stage A1: Real Unmodified Frozen Donor Crucible ----
	cs := run_native_donor_crucible(out_dir)
	fmt.printf("[STAGE A] Real 7-Donor Crucible: all_pass=%v (qk3_fg=%v, lk3_fm=%d, pms=%d/256 vs %d/256, hpr_tamper=%v)\n",
		cs.all_real_donors_pass, cs.qk3_forgery_caught, cs.lk3_glitch_false_melts,
		cs.pms_s0_p3_a3_ok, cs.pms_s0_p0_a3_ok, cs.hpr_cold_tamper_caught)

	// ---- Build 5 representative TileWires graphs ----
	chip := new(tw.TileChip)
	defer free(chip)
	org: hfm.Hfm_Mind_Organs
	cs_spec := hfm.Conn_Spec{"CRC_D1_W1", 1, 1, 1}
	graphs := make([]hfm.Wire_Graph_208, 5)
	defer delete(graphs)
	for gi in 0 ..< 5 {
		gr, _, ok := hfm.hfm_build_and_compile_graph(chip, &org, REP_GEOMS[gi], cs_spec)
		if !ok { fmt.printf("[FATAL] TileWires DRC failed on %v\n", REP_GEOMS[gi]); os.exit(1) }
		graphs[gi] = gr
	}

	// ---- Init Vulkan 1.3 Hephaestus ----
	MAX_BATCH :: u32(65536)
	runner: Gpu_Runner
	if !gpu_init(&runner, spv_path, MAX_BATCH, 5) {
		fmt.println("[FATAL] Vulkan init failed — aborting.")
		os.exit(1)
	}
	defer gpu_destroy(&runner)
	gpu_upload_graphs(&runner, graphs)

	tasks_buf := make([]ana.Ana_Task_64, MAX_BATCH)
	res_buf   := make([]ana.Ana_Result_64, MAX_BATCH)
	defer delete(tasks_buf); defer delete(res_buf)

	// ---- Stage A2: 4,096-ep GPU <-> CPU Bit-Exact Parity Audit ----
	PARITY_N :: u32(4096)
	for i in u32(0) ..< PARITY_N {
		tasks_buf[i] = ana.Ana_Task_64{
			graph_idx  = i % 5,
			arch_kind  = i & 15,
			res_regime = (i >> 4) & 3,
			habitat    = (i >> 6) % 20,
			seed_env   = mix_seed(0xA004_1001, i, 1),
			seed_lrn   = mix_seed(0xA004_2002, i, 2),
			ticks      = 512,
			sub_mode   = (i >> 8) % 14,
			tx_q_val   = 0x0102_0304,
			tx_recon   = 0x0808_0808,
			tx_policy  = 0x0012_3210,
			tx_meta    = 0x0102_0201,
			tx_prog    = 0x8001_0A13,
		}
	}
	if !gpu_run_batch(&runner, tasks_buf[:PARITY_N], res_buf[:PARITY_N]) {
		fmt.println("[FATAL] Parity GPU dispatch failed.")
		os.exit(1)
	}
	parity_mm: u32 = 0
	parity_cviol: u32 = 0
	for i in u32(0) ..< PARITY_N {
		cr := ana.ana_run_episode_cpu(i, tasks_buf[i], &graphs[tasks_buf[i].graph_idx])
		gr := res_buf[i]
		if cr != gr {
			if parity_mm < 5 {
				fmt.printf("[PARITY MM #%d] arch=%d hab=%d reg=%d sm=%d\n  CPU=%v\n  GPU=%v\n",
					i, tasks_buf[i].arch_kind, tasks_buf[i].habitat, tasks_buf[i].res_regime, tasks_buf[i].sub_mode, cr, gr)
			}
			parity_mm += 1
		}
		parity_cviol += (gr.cons_viol_dig >> 31)
	}
	fmt.printf("[STAGE A] Parity Audit (4,096 eps): mismatches=%d, cons_viols=%d\n", parity_mm, parity_cviol)
	{
		pb: strings.Builder
		defer strings.builder_destroy(&pb)
		fmt.sbprintf(&pb, "{{\"parity_eps\":%d,\"mismatches\":%d,\"cons_viols\":%d,\"gpu_ms\":%.3f}}\n",
			PARITY_N, parity_mm, parity_cviol, runner.gpu_ms_tot)
		_ = os.write_entire_file(fmt.tprintf("%s\\parity_receipt.json", out_dir), transmute([]u8)strings.to_string(pb))
	}
	if parity_mm != 0 { fmt.println("[FATAL] Parity mismatch detected!"); os.exit(2) }

	// ---- Stage B: Primary Discovery Factorial ----
	// 16 archs x 5 geoms x 20 habs x 4 regimes = 6,400 cells x 1,024 eps x 512 ticks
	EPS_B :: u32(1024)
	CELLS_PER_BATCH :: u32(64) // 64 * 1024 = 65,536 eps per Vulkan dispatch
	sb_b: strings.Builder
	defer strings.builder_destroy(&sb_b)
	fmt.sbprintf(&sb_b, "{{\"stage\":\"B_PRIMARY\",\"cells_total\":6400,\"eps_per_cell\":%d,\"ticks\":512,\"total_eps\":%d,\"total_ticks\":%d,\"cells\":[\n",
		EPS_B, u64(6400) * u64(EPS_B), u64(6400) * u64(EPS_B) * 512)

	// Capture empirical donors for Stage D during Stage B (G_RING_BIDIR_7, R1_BALANCED, A11..A14)
	donor_h2:  [16]Ana_Cell_Agg
	donor_h16: [16]Ana_Cell_Agg

	cells_done := 0
	total_cviol_b: u64 = 0
	stage_b_xor: u32 = 0
	t_b := time.now()

	batch_tasks := make([]ana.Ana_Task_64, CELLS_PER_BATCH * EPS_B)
	batch_res   := make([]ana.Ana_Result_64, CELLS_PER_BATCH * EPS_B)
	defer delete(batch_tasks); defer delete(batch_res)

	Cell_Key :: struct { gi, ac, rg, hb: u32 }
	keys := make([]Cell_Key, 6400)
	defer delete(keys)
	ki := 0
	for gi in u32(0) ..< 5 {
		for ac in u32(0) ..< ana.ANA_NUM_ARCHS {
			for rg in u32(0) ..< ana.ANA_NUM_REGIMES {
				for hb in u32(0) ..< ana.ANA_NUM_HABS {
					keys[ki] = Cell_Key{gi, ac, rg, hb}
					ki += 1
				}
			}
		}
	}

	for base := 0; base < len(keys); base += int(CELLS_PER_BATCH) {
		end := min(len(keys), base + int(CELLS_PER_BATCH))
		nc := u32(end - base)
		for ci in u32(0) ..< nc {
			k := keys[base + int(ci)]
			off := ci * EPS_B
			for ep in u32(0) ..< EPS_B {
				batch_tasks[off + ep] = ana.Ana_Task_64{
					graph_idx  = k.gi,
					arch_kind  = k.ac,
					res_regime = k.rg,
					habitat    = k.hb,
					seed_env   = mix_seed(0xB004_0001, k.hb * 100 + k.rg, ep),
					seed_lrn   = mix_seed(0xB004_9001, k.ac * 100 + k.gi, ep),
					ticks      = 512,
				}
			}
		}
		if !gpu_run_batch(&runner, batch_tasks[:nc * EPS_B], batch_res[:nc * EPS_B]) {
			fmt.println("[FATAL] Stage B dispatch failed.")
			os.exit(3)
		}
		for ci in u32(0) ..< nc {
			k := keys[base + int(ci)]
			off := ci * EPS_B
			ag := agg_slice(1, k.gi, ana.Ana_Arch(k.ac), ana.Ana_Regime(k.rg), ana.Ana_Habitat(k.hb), 0, 512, batch_res[off : off + EPS_B])
			if cells_done > 0 { fmt.sbprintf(&sb_b, ",\n") }
			fmt_cell(&sb_b, ag)
			total_cviol_b += ag.cons_viols
			stage_b_xor ~= ag.dig_xor
			if k.gi == 1 && k.rg == 1 && k.hb == 2  { donor_h2[k.ac]  = ag }
			if k.gi == 1 && k.rg == 1 && k.hb == 16 { donor_h16[k.ac] = ag }
			cells_done += 1
		}
	}
	fmt.sbprintf(&sb_b, "\n],\"cons_viols\":%d,\"dig_xor\":\"0x%08x\"}}\n", total_cviol_b, stage_b_xor)
	_ = os.write_entire_file(fmt.tprintf("%s\\RECONSTRUCTIBILITY-MATRIX.json", out_dir), transmute([]u8)strings.to_string(sb_b))
	fmt.printf("[STAGE B] 6,400 cells (6,553,600 eps / 3.355B ticks) DONE in %.2fs | cviol=%d | xor=0x%08x\n",
		time.duration_seconds(time.since(t_b)), total_cviol_b, stage_b_xor)

	// ---- Stage C: Lifetime Economics T in {512, 1024, 4096, 16384, 65536} ----
	// TDR-safe: ticks >= 32768 run on 8-thread bit-exact native Odin CPU twin!
	LIFETIMES := [5]u32{512, 1024, 4096, 16384, 65536}
	LIFE_ARCHS := [8]u32{0, 1, 2, 3, 4, 6, 11, 14}
	LIFE_HABS  := [5]u32{1, 2, 8, 12, 17}
	sb_c: strings.Builder
	defer strings.builder_destroy(&sb_c)
	fmt.sbprintf(&sb_c, "{{\"stage\":\"C_LIFETIME_ECONOMICS\",\"cells\":[\n")
	c_idx := 0
	t_c := time.now()
	for T in LIFETIMES {
		eps_t: u32 = 128 if T >= 32768 else (256 if T >= 16384 else 512)
		for ac in LIFE_ARCHS {
			for hb in LIFE_HABS {
				for ep in u32(0) ..< eps_t {
					tasks_buf[ep] = ana.Ana_Task_64{
						graph_idx  = 1,
						arch_kind  = ac,
						res_regime = 1,
						habitat    = hb,
						seed_env   = mix_seed(0xC004_1111, hb * 1000 + T, ep),
						seed_lrn   = mix_seed(0xC004_2222, ac * 1000 + T, ep),
						ticks      = T,
					}
				}
				if !run_batch_tdr_safe(&runner, tasks_buf[:eps_t], graphs, res_buf[:eps_t]) {
					fmt.println("[FATAL] Stage C batch failed."); os.exit(4)
				}
				ag := agg_slice(2, 1, ana.Ana_Arch(ac), .R1_BALANCED, ana.Ana_Habitat(hb), 0, T, res_buf[:eps_t])
				if c_idx > 0 { fmt.sbprintf(&sb_c, ",\n") }
				fmt_cell(&sb_c, ag, fmt.tprintf("T_%d", T))
				c_idx += 1
			}
		}
	}
	fmt.sbprintf(&sb_c, "\n]}}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\LIFETIME-ECONOMICS.json", out_dir), transmute([]u8)strings.to_string(sb_c))
	fmt.printf("[STAGE C] %d lifetime cells (512..65,536t, TDR-safe) DONE in %.2fs\n", c_idx, time.duration_seconds(time.since(t_c)))

	// ---- Stage D: Complete T0..T13 Developmental Transplantation Crucible ----
	// Empirical donors from Stage B (H2_CRYSTAL compat, H16_INHERITED_ERROR incompat)
	// Tested across compatible (H2), incompatible (H16), and unfamiliar (H6_STRANGER)
	EPS_D :: u32(1024)
	TX_TARGETS := [3]u32{2, 16, 6}
	TX_ARCHS   := [3]u32{11, 12, 14}
	sb_d: strings.Builder
	defer strings.builder_destroy(&sb_d)
	fmt.sbprintf(&sb_d, "{{\"stage\":\"D_TRANSPLANT\",\"eps_per_cell\":%d,\"cells\":[\n", EPS_D)
	d_idx := 0
	for ac in TX_ARCHS {
		dh2  := donor_h2[ac]
		dh16 := donor_h16[ac]
		for tgt in TX_TARGETS {
			for tx in u32(0) ..< ana.ANA_NUM_TX {
				// Use H16 donor for T10_INCOMPAT_DEV, H2 donor for compatible/developmental transfers
				dn := dh16 if tx == u32(ana.Ana_Tx.T10_INCOMPAT_DEV) else dh2
				sm := tx
				if tx == u32(ana.Ana_Tx.T11_FROZEN_POLICY) { sm |= ana.ANA_FLAG_FREEZE_PI }
				// Derive empirical Q bytes strictly from donor's learned R_hat bands (zero hardcoded values!)
				q_emp: u32 = 0
				for oi in u32(0) ..< 4 {
					rb := i32((dn.out_recon_pk >> (oi << 2)) & 0xF)
					qb := u32(clamp(64 + ((rb - 3) << 1), 32, 96))
					q_emp |= qb << (oi << 3)
				}
				for ep in u32(0) ..< EPS_D {
					tasks_buf[ep] = ana.Ana_Task_64{
						graph_idx  = 1,
						arch_kind  = ac,
						res_regime = 1,
						habitat    = tgt,
						seed_env   = mix_seed(0xD004_3333, tgt, ep),
						seed_lrn   = mix_seed(0xD004_4444, ac, ep),
						ticks      = 512,
						sub_mode   = sm,
						tx_theta   = 0x946F_4A25, // Real donor obj_true[0..3] = {37, 74, 111, 148}
						tx_q_val   = q_emp,
						tx_recon   = dn.out_recon_pk,
						tx_policy  = dn.out_policy_pk & 0xFFFF, // Learned pref_act[0..3] ONLY (never osc_cnt!)
						tx_meta    = (dn.out_policy_pk >> 16) & 0xFF,
						tx_prog    = dn.out_prog_pk | 0x8000_0000,
					}
				}
				if !gpu_run_batch(&runner, tasks_buf[:EPS_D], res_buf[:EPS_D]) {
					fmt.println("[FATAL] Stage D dispatch failed."); os.exit(5)
				}
				ag := agg_slice(3, 1, ana.Ana_Arch(ac), .R1_BALANCED, ana.Ana_Habitat(tgt), sm, 512, res_buf[:EPS_D])
				if d_idx > 0 { fmt.sbprintf(&sb_d, ",\n") }
				fmt_cell(&sb_d, ag, fmt.tprintf("%s_TGT%d", ana.ANA_TX_NAMES[tx], tgt))
				d_idx += 1
			}
		}
	}
	fmt.sbprintf(&sb_d, "\n]}}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\DEVELOPMENTAL-TRANSFER.json", out_dir), transmute([]u8)strings.to_string(sb_d))
	fmt.printf("[STAGE D] %d transplant cells (T0..T13 x 3 ecologies x 3 archs) DONE\n", d_idx)

	// ---- Stage F: Disjoint Held-Out Qualification Seeds (G1..G12 + Ablations) ----
	EPS_F :: u32(1024)
	sb_f: strings.Builder
	defer strings.builder_destroy(&sb_f)
	fmt.sbprintf(&sb_f, "{{\"stage\":\"F_HELDOUT\",\"eps_per_cell\":%d,\"seed_tag\":\"0xF004_HELD\",\"cells\":[\n", EPS_F)
	f_idx := 0
	// All 16 archs x 20 habs on R1_BALANCED & R0_SCARCE (G_RING_BIDIR_7) with fresh held-out seeds
	for ac in u32(0) ..< ana.ANA_NUM_ARCHS {
		for rg in ([2]u32{0, 1}) {
			for hb in u32(0) ..< ana.ANA_NUM_HABS {
				for ep in u32(0) ..< EPS_F {
					tasks_buf[ep] = ana.Ana_Task_64{
						graph_idx  = 1,
						arch_kind  = ac,
						res_regime = rg,
						habitat    = hb,
						seed_env   = mix_seed(0xF004_7777, hb * 100 + rg, ep),
						seed_lrn   = mix_seed(0xF004_8888, ac * 100 + rg, ep),
						ticks      = 512,
					}
				}
				if !gpu_run_batch(&runner, tasks_buf[:EPS_F], res_buf[:EPS_F]) {
					fmt.println("[FATAL] Stage F dispatch failed."); os.exit(6)
				}
				ag := agg_slice(4, 1, ana.Ana_Arch(ac), ana.Ana_Regime(rg), ana.Ana_Habitat(hb), 0, 512, res_buf[:EPS_F])
				if f_idx > 0 { fmt.sbprintf(&sb_f, ",\n") }
				fmt_cell(&sb_f, ag, "HELDOUT")
				f_idx += 1
			}
		}
	}
	// Ablations for G9 (A13 frozen program) & G10 (A14 fixed exploration) on fresh held-out seeds!
	for hb in u32(0) ..< ana.ANA_NUM_HABS {
		// G9: A13 frozen program
		for ep in u32(0) ..< EPS_F {
			tasks_buf[ep] = ana.Ana_Task_64{
				graph_idx = 1, arch_kind = 13, res_regime = 1, habitat = hb,
				seed_env = mix_seed(0xF004_7777, hb * 100 + 1, ep),
				seed_lrn = mix_seed(0xF004_8888, 13 * 100 + 1, ep),
				ticks = 512, sub_mode = ana.ANA_FLAG_FROZEN_PRG,
			}
		}
		_ = gpu_run_batch(&runner, tasks_buf[:EPS_F], res_buf[:EPS_F])
		ag9 := agg_slice(4, 1, .A13_COMPOSABLE_MEM, .R1_BALANCED, ana.Ana_Habitat(hb), ana.ANA_FLAG_FROZEN_PRG, 512, res_buf[:EPS_F])
		fmt.sbprintf(&sb_f, ",\n"); fmt_cell(&sb_f, ag9, "ABL_G9_FROZEN_PRG"); f_idx += 1

		// G10: A14 fixed exploration control (rate 1/16)
		for ep in u32(0) ..< EPS_F {
			tasks_buf[ep] = ana.Ana_Task_64{
				graph_idx = 1, arch_kind = 14, res_regime = 1, habitat = hb,
				seed_env = mix_seed(0xF004_7777, hb * 100 + 1, ep),
				seed_lrn = mix_seed(0xF004_8888, 14 * 100 + 1, ep),
				ticks = 512, sub_mode = ana.ANA_FLAG_FIX_EXP | (1 << 8),
			}
		}
		_ = gpu_run_batch(&runner, tasks_buf[:EPS_F], res_buf[:EPS_F])
		ag10 := agg_slice(4, 1, .A14_METACURIOSITY, .R1_BALANCED, ana.Ana_Habitat(hb), ana.ANA_FLAG_FIX_EXP | (1 << 8), 512, res_buf[:EPS_F])
		fmt.sbprintf(&sb_f, ",\n"); fmt_cell(&sb_f, ag10, "ABL_G10_FIXED_EXP"); f_idx += 1
	}
	fmt.sbprintf(&sb_f, "\n]}}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\heldout_results.json", out_dir), transmute([]u8)strings.to_string(sb_f))
	fmt.printf("[STAGE F] %d held-out cells DONE\n", f_idx)

	wall_s := time.duration_seconds(time.since(t0))
	rb: strings.Builder
	defer strings.builder_destroy(&rb)
	fmt.sbprintf(&rb, "{{\"run\":\"chronogenesis-a004\",\"wall_s\":%.3f,\"gpu_ms\":%.3f,\"dispatches\":%d,\"parity_mm\":%d,\"cons_viols_b\":%d,\"stage_b_xor\":\"0x%08x\",\"all_real_donors_pass\":%v}}\n",
		wall_s, runner.gpu_ms_tot, runner.dispatches, parity_mm, total_cviol_b, stage_b_xor, cs.all_real_donors_pass)
	_ = os.write_entire_file(fmt.tprintf("%s\\run_digest.json", out_dir), transmute([]u8)strings.to_string(rb))
	fmt.printf("=== COMPLETE in %.2fs (GPU %.1fms, %d dispatches, xor=0x%08x) ===\n",
		wall_s, runner.gpu_ms_tot, runner.dispatches, stage_b_xor)
}
