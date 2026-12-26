package main

// ============================================================================
// HEPH-M3-CREDIT-A001 · Checkpointed Hephaestus Vulkan 1.3 M3 Credit Factorial
//
// Crosses:
//   - 8 Credit Mechanisms (C0..C7)
//   - ALL 11 Inherited Geometries (incl. losing chains, rings, serpent!)
//   - ALL 5 Latent Materials (L0..L4)
//   = 440 nominal conditions
//   x 5 Habitats (H0..H4)
//   x 2 Wire Profiles (CRC_D1_W1 classical, TUB_D1_W1 phase-preserving)
//   = 4,400 cells x 4,096 episodes/cell = 18,022,400 full 128-tick mind episodes!
//
// Checkpoints by geometry stage (S1..S4) + 4,096-episode GPU<->CPU bit-exact audit!
// ============================================================================

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import heph "../../hephaestus/src"
import tw   "../../tilewires/src"
import hfm  "../../heph-fano-mind-a001/src"
import m3   "../src"

M3_CONNS := [2]hfm.Conn_Spec{
	{"CRC_D1_W1", 1, 1, 1},
	{"TUB_D1_W1", 4, 1, 1},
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

gpu_runner_init :: proc(r: ^Gpu_Runner, spv_path: string, max_batch: u32, max_graphs: u32) -> bool {
	r.max_batch = max_batch
	ctx, err := heph.heph_vk_init(true)
	if err != .None {
		fmt.printf("[HEPHAESTUS] Vulkan init failed: %v\n", err)
		return false
	}
	pipe, perr := heph.heph_pipe_load(ctx, spv_path)
	if perr != .None {
		fmt.printf("[HEPHAESTUS] Pipeline load failed: %v\n", perr)
		heph.heph_vk_destroy(ctx)
		return false
	}
	task_b  := u64(max_batch) * size_of(m3.M3_Task_32)
	graph_b := u64(max_graphs) * size_of(hfm.Wire_Graph_208)
	res_b   := u64(max_batch) * size_of(m3.M3_Result_32)
	e0, e1, e2, e3, e4, e5: heph.Heph_Error
	r.stg_tasks,  e0 = heph.heph_buf_create(ctx, task_b,  false)
	r.dev_tasks,  e1 = heph.heph_buf_create(ctx, task_b,  true)
	r.stg_graphs, e2 = heph.heph_buf_create(ctx, graph_b, false)
	r.dev_graphs, e3 = heph.heph_buf_create(ctx, graph_b, true)
	r.dev_res,    e4 = heph.heph_buf_create(ctx, res_b,   true)
	r.stg_res,    e5 = heph.heph_buf_create(ctx, res_b,   false)
	if e0 != .None || e1 != .None || e2 != .None || e3 != .None || e4 != .None || e5 != .None {
		heph.heph_pipe_destroy(ctx, &pipe)
		heph.heph_vk_destroy(ctx)
		return false
	}
	r.ctx = ctx
	r.pipe = pipe
	r.has_gpu = true
	dev_name := string(ctx.caps.device_name[:ctx.caps.device_name_len])
	fmt.printf("[HEPHAESTUS] Vulkan 1.3 LIVE: %s (discrete=%v, VRAM=%d MiB, val=%v)\n",
		dev_name, ctx.caps.is_discrete, ctx.caps.device_local_bytes >> 20, ctx.caps.validation_enabled)
	return true
}

gpu_runner_destroy :: proc(r: ^Gpu_Runner) {
	if !r.has_gpu { return }
	heph.heph_buf_destroy(r.ctx, &r.stg_tasks)
	heph.heph_buf_destroy(r.ctx, &r.dev_tasks)
	heph.heph_buf_destroy(r.ctx, &r.stg_graphs)
	heph.heph_buf_destroy(r.ctx, &r.dev_graphs)
	heph.heph_buf_destroy(r.ctx, &r.dev_res)
	heph.heph_buf_destroy(r.ctx, &r.stg_res)
	heph.heph_pipe_destroy(r.ctx, &r.pipe)
	heph.heph_vk_destroy(r.ctx)
	r.has_gpu = false
}

gpu_upload_graphs :: proc(r: ^Gpu_Runner, graphs: []hfm.Wire_Graph_208) {
	sz := u64(len(graphs)) * size_of(hfm.Wire_Graph_208)
	mem.copy(r.stg_graphs.mapped, &graphs[0], int(sz))
	_ = heph.heph_copy_buf(r.ctx, &r.stg_graphs, &r.dev_graphs, sz)
}

gpu_run_batch :: proc(r: ^Gpu_Runner, tasks: []m3.M3_Task_32, out: []m3.M3_Result_32) -> bool {
	cnt := u32(len(tasks))
	if cnt == 0 { return true }
	task_b := u64(cnt) * size_of(m3.M3_Task_32)
	res_b  := u64(cnt) * size_of(m3.M3_Result_32)
	mem.copy(r.stg_tasks.mapped, &tasks[0], int(task_b))
	if heph.heph_copy_buf(r.ctx, &r.stg_tasks, &r.dev_tasks, task_b) != .None { return false }

	pc := heph.Push_Params{n = cnt}
	gx := (cnt + m3.M3_WG_SIZE - 1) / m3.M3_WG_SIZE
	dt, derr := heph.heph_dispatch_timed(r.ctx, &r.pipe, &r.dev_tasks, &r.dev_graphs, &r.dev_res, pc, gx)
	if derr != .None { return false }
	r.gpu_ms_tot += dt
	r.dispatches += 1

	if heph.heph_copy_buf(r.ctx, &r.dev_res, &r.stg_res, res_b) != .None { return false }
	mem.copy(&out[0], r.stg_res.mapped, int(res_b))
	return true
}

write_stage_ckpt :: proc(path: string, stage: u32, stage_name: string, cells: []m3.M3_Cell_Summary, stage_ms: i64, total_eps: u64) -> u64 {
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)
	fmt.sbprintf(&b, "{{\n  \"schema\": \"heph-m3-credit-ckpt-v1\",\n  \"stage\": %d,\n  \"stage_name\": \"%s\",\n  \"cell_count\": %d,\n  \"episodes_total\": %d,\n  \"stage_wall_ms\": %d,\n  \"cells\": [\n",
		stage, stage_name, len(cells), total_eps, stage_ms)
	root: u64 = 0x9E37_79B9_7F4A_7C15
	for i in 0 ..< len(cells) {
		c := cells[i]
		comma := "," if i + 1 < len(cells) else ""
		fmt.sbprintf(&b, "    {{\"geom\":\"%s\",\"latent\":\"%s\",\"credit\":\"%s\",\"hab\":\"%s\",\"conn\":\"%s\",\"wk\":%d,\"wires\":%d,\"org_b\":%d,\"cred_b\":%d,\"eps\":%d,\"acc_ppm\":%d,\"post_ppm\":%d,\"ra\":%d,\"rb\":%d,\"rc\":%d,\"coop\":%d,\"msgs_ep\":%d,\"cops_ep\":%d,\"drc\":%v,\"dig\":\"0x%08x\"}}%s\n",
			hfm.GEOM_NAMES[c.geom], hfm.LATENT_NAMES[c.latent], m3.CREDIT_NAMES[c.credit], m3.M3_HABITAT_NAMES[c.habitat],
			c.conn_name, c.wire_kind, c.n_wires, c.organ_bytes, c.credit_bytes, c.episodes,
			c.acc_ppm, c.post_ppm, c.resp_a_reg_a, c.resp_a_reg_b, c.resp_a_ret_a, c.coop_score,
			c.msgs_per_ep, c.cred_ops_ep, c.drc_ok, c.digest_xor, comma)
		root = (root ~ u64(c.digest_xor) ~ (c.acc_ppm << 17) ~ (u64(i) * 0xBF58_476D_1CE4_E5B9)) * 0x94D0_49BB_1331_11EB
	}
	fmt.sbprintf(&b, "  ],\n  \"stage_root\": \"0x%016x\"\n}}\n", root)
	_ = os.write_entire_file(path, transmute([]byte)strings.to_string(b))
	return root
}

main :: proc() {
	out_dir := `C:\orraea-odin-target\heph-m3-credit-a001`
	spv_path := `C:\orraea-odin-target\heph-m3-credit-a001\spv\m3_credit_factorial.spv`
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--out-dir" && i + 1 < len(os.args) { out_dir = os.args[i + 1]; i += 1 }
		else if os.args[i] == "--spv" && i + 1 < len(os.args) { spv_path = os.args[i + 1]; i += 1 }
	}
	_ = os.make_directory(out_dir)

	EPS_PER_CELL :: u32(4096)
	MAX_GRAPHS :: u32(hfm.HFM_NUM_GEOMS * 2) // 22 compiled Wire_Graph_208
	MAX_BATCH :: u32(32768)

	// 1. Compile ALL 11 geometries x 2 wires through LIVE TileWires-a002 DRC!
	graphs := make([]hfm.Wire_Graph_208, MAX_GRAPHS)
	drc_ok := make([]bool, MAX_GRAPHS)
	defer delete(graphs); defer delete(drc_ok)
	chip := new(tw.TileChip)
	defer free(chip)
	org: hfm.Hfm_Mind_Organs
	for g in 0 ..< hfm.HFM_NUM_GEOMS {
		for ci in 0 ..< 2 {
			gi := g * 2 + ci
			gr, _, ok := hfm.hfm_build_and_compile_graph(chip, &org, hfm.Geom_Kind(g), M3_CONNS[ci])
			graphs[gi] = gr
			drc_ok[gi] = ok
			if !ok {
				fmt.printf("DRC FAIL on %s | %s\n", hfm.GEOM_NAMES[g], M3_CONNS[ci].name)
				os.exit(1)
			}
		}
	}
	fmt.printf("[TILEWIRES-A002] Compiled & DRC-verified %d/%d graphs (11 geometries x 2 wire profiles)\n", MAX_GRAPHS, MAX_GRAPHS)

	// 2. Init Hephaestus Vulkan 1.3
	runner: Gpu_Runner
	if !gpu_runner_init(&runner, spv_path, MAX_BATCH, MAX_GRAPHS) {
		fmt.println("GPU required for M3 factorial; aborting.")
		os.exit(1)
	}
	defer gpu_runner_destroy(&runner)
	gpu_upload_graphs(&runner, graphs)

	tasks := make([]m3.M3_Task_32, MAX_BATCH)
	res   := make([]m3.M3_Result_32, MAX_BATCH)
	defer delete(tasks); defer delete(res)

	// 3. Bit-Exact GPU <-> CPU Parity Audit (4,096 episodes across ALL credits, geoms, latents, habitats, wires!)
	AUDIT_N :: u32(4096)
	for i in u32(0) ..< AUDIT_N {
		g := i % hfm.HFM_NUM_GEOMS
		ci := (i / hfm.HFM_NUM_GEOMS) & 1
		ck := (i / 22) % m3.M3_NUM_CREDITS
		lm := (i / 176) % hfm.HFM_NUM_LATENTS
		hb := (i / 880) % m3.M3_NUM_HABITATS
		cs := M3_CONNS[ci]
		tasks[i] = m3.M3_Task_32{
			graph_idx   = g * 2 + ci,
			latent_kind = lm,
			credit_kind = ck,
			habitat     = hb,
			seed        = 0xA3C5_9E37 + i * 17,
			conn_flags  = cs.wire_kind | (cs.delay << 8) | (cs.width << 16),
			ticks       = m3.M3_TICKS,
		}
	}
	if !gpu_run_batch(&runner, tasks[:AUDIT_N], res[:AUDIT_N]) {
		fmt.println("Parity audit GPU dispatch failed!")
		os.exit(1)
	}
	mismatches: u32 = 0
	for i in u32(0) ..< AUDIT_N {
		tk := tasks[i]
		cpu := m3.m3_run_episode_cpu(i, tk, &graphs[tk.graph_idx])
		gpu := res[i]
		if cpu != gpu {
			if mismatches < 4 {
				fmt.printf("PARITY MISMATCH #%d (g=%d l=%d c=%d h=%d): cpu=%v gpu=%v\n",
					i, tk.graph_idx, tk.latent_kind, tk.credit_kind, tk.habitat, cpu, gpu)
			}
			mismatches += 1
		}
	}
	fmt.printf("[PARITY] GPU <-> CPU bit-exact audit: %d/%d mismatches\n", mismatches, AUDIT_N)
	if mismatches != 0 { os.exit(1) }

	// 4. Execute ALL 4 Checkpointed Stages (4,400 cells x 4,096 eps = 18,022,400 episodes!)
	t_start := time.now()
	stage_geoms := [4][]hfm.Geom_Kind{
		{.G_CHAIN_7, .G_RING_DIR_7, .G_RING_BIDIR_7},
		{.G_STAR_BIDIR_7, .G_SERPENT_7},
		{.G_SPIDER_MESH_7, .G_BUS_K7},
		{.FANO_DIR_14, .FANO_CYCLIC_21, .FANO_BIDIR_28, .FANO_SPARSE_PRUNED_10},
	}
	stage_names := [4]string{
		"S1_CHAIN_RING", "S2_HUB_SERPENT", "S3_MESH_BUS", "S4_FANO_PG22",
	}
	stage_files := [4]string{
		"ckpt_s1_chain_ring.json", "ckpt_s2_hub_serpent.json", "ckpt_s3_mesh_bus.json", "ckpt_s4_fano_pg22.json",
	}

	total_cells: u64 = 0
	total_eps: u64 = 0
	stage_ms: [4]i64
	stage_eps: [4]u64
	stage_roots: [4]u64
	final_root: u64 = 0

	// 8 cells batched per dispatch = 8 * 4,096 = 32,768 threads per launch (fast & clean!)
	CELLS_PER_BATCH :: u32(8)
	for si in 0 ..< 4 {
		ts := time.now()
		gs := stage_geoms[si]
		n_stage_cells := len(gs) * 2 * m3.M3_NUM_CREDITS * hfm.HFM_NUM_LATENTS * m3.M3_NUM_HABITATS
		summaries := make([dynamic]m3.M3_Cell_Summary, 0, n_stage_cells)
		defer delete(summaries)
		s_eps: u64 = 0

		for gm in gs {
			for ci in 0 ..< 2 {
				gi := u32(gm) * 2 + u32(ci)
				cs := M3_CONNS[ci]
				for lm in 0 ..< hfm.HFM_NUM_LATENTS {
					for ck in 0 ..< m3.M3_NUM_CREDITS {
						// Batch all 5 habitats (5 * 4,096 = 20,480 episodes) into ONE Vulkan dispatch!
						nb := u32(m3.M3_NUM_HABITATS) * EPS_PER_CELL
						for hb in 0 ..< m3.M3_NUM_HABITATS {
							base := u32(hb) * EPS_PER_CELL
							seed_cell := u32(0x5A17_0001) ~ (u32(gm) * 131 + u32(ci) * 17 + u32(lm) * 313 + u32(ck) * 977 + u32(hb) * 4099)
							tk := m3.M3_Task_32{
								graph_idx   = gi,
								latent_kind = u32(lm),
								credit_kind = u32(ck),
								habitat     = u32(hb),
								seed        = seed_cell,
								conn_flags  = cs.wire_kind | (cs.delay << 8) | (cs.width << 16),
								ticks       = m3.M3_TICKS,
							}
							for e in u32(0) ..< EPS_PER_CELL {
								tasks[base + e] = tk
							}
						}
						if !gpu_run_batch(&runner, tasks[:nb], res[:nb]) {
							fmt.println("GPU batch dispatch failed!")
							os.exit(1)
						}
						for hb in 0 ..< m3.M3_NUM_HABITATS {
							base := u32(hb) * EPS_PER_CELL
							sc, se, pc, pe, sm, scop: u64
							sra, srb, src, sco: u64
							dx: u32 = 0
							for e in u32(0) ..< EPS_PER_CELL {
								rr := res[base + e]
								sc += u64(rr.correct_all)
								se += u64(rr.eval_all)
								pc += u64(rr.correct_post)
								pe += u64(rr.eval_post)
								sm += u64(rr.msgs_sent)
								scop += u64(rr.cred_ops)
								sra += u64(rr.resp_a_b_pack & 0xFF)
								srb += u64((rr.resp_a_b_pack >> 8) & 0xFF)
								src += u64((rr.resp_a_b_pack >> 16) & 0xFF)
								sco += u64((rr.resp_a_b_pack >> 24) & 0xFF)
								dx ~= rr.state_digest
							}
							append(&summaries, m3.M3_Cell_Summary{
								stage        = u32(si + 1),
								geom         = gm,
								latent       = hfm.Latent_Kind(lm),
								credit       = m3.Credit_Kind(ck),
								habitat      = m3.M3_Habitat_Kind(hb),
								conn_name    = cs.name,
								wire_kind    = cs.wire_kind,
								n_wires      = graphs[gi].n_wires,
								organ_bytes  = hfm.hfm_organ_bytes_total(hfm.Latent_Kind(lm)),
								credit_bytes = m3.m3_credit_bytes_total(m3.Credit_Kind(ck)),
								episodes     = EPS_PER_CELL,
								acc_ppm      = (sc * 1_000_000) / se if se > 0 else 0,
								post_ppm     = (pc * 1_000_000) / pe if pe > 0 else 0,
								resp_a_reg_a = u32(sra / u64(EPS_PER_CELL)),
								resp_a_reg_b = u32(srb / u64(EPS_PER_CELL)),
								resp_a_ret_a = u32(src / u64(EPS_PER_CELL)),
								coop_score   = u32(sco / u64(EPS_PER_CELL)),
								msgs_per_ep  = sm / u64(EPS_PER_CELL),
								cred_ops_ep  = scop / u64(EPS_PER_CELL),
								digest_xor   = dx,
								drc_ok       = drc_ok[gi],
							})
							s_eps += u64(EPS_PER_CELL)
						}
					}
				}
			}
		}
		_ = CELLS_PER_BATCH
		stage_ms[si] = i64(time.duration_milliseconds(time.since(ts)))
		stage_eps[si] = s_eps
		ckpt_path := fmt.tprintf("%s/%s", out_dir, stage_files[si])
		stage_roots[si] = write_stage_ckpt(ckpt_path, u32(si + 1), stage_names[si], summaries[:], stage_ms[si], s_eps)
		final_root = (final_root * 0x9E37_79B9_7F4A_7C15) ~ stage_roots[si]
		total_cells += u64(len(summaries))
		total_eps += s_eps
		fmt.printf("[STAGE %d/4] %s: %d cells, %d eps, %d ms, root=0x%016x\n",
			si + 1, stage_names[si], len(summaries), s_eps, stage_ms[si], stage_roots[si])
	}

	wall_ms := i64(time.duration_milliseconds(time.since(t_start)))
	dev_name := string(runner.ctx.caps.device_name[:runner.ctx.caps.device_name_len])
	val_errs := heph.heph_val_errors()
	master := fmt.tprintf(
		"{{\n  \"schema\": \"heph-m3-credit-master-v1\",\n  \"gpu_used\": true,\n  \"device\": \"%s\",\n  \"vk_val_errors\": %d,\n  \"parity_audit_episodes\": %d,\n  \"parity_mismatches\": %d,\n  \"nominal_conditions\": 440,\n  \"total_cells\": %d,\n  \"total_episodes\": %d,\n  \"total_ticks\": %d,\n  \"wall_ms\": %d,\n  \"gpu_kernel_ms_x1000\": %d,\n  \"gpu_dispatches\": %d,\n  \"stage_ms\": {{\"s1\":%d,\"s2\":%d,\"s3\":%d,\"s4\":%d}},\n  \"stage_eps\": {{\"s1\":%d,\"s2\":%d,\"s3\":%d,\"s4\":%d}},\n  \"final_receipt_root\": \"0x%016x\"\n}}\n",
		dev_name, val_errs, AUDIT_N, mismatches,
		total_cells, total_eps, total_eps * u64(m3.M3_TICKS),
		wall_ms, i64(runner.gpu_ms_tot * 1000.0), runner.dispatches,
		stage_ms[0], stage_ms[1], stage_ms[2], stage_ms[3],
		stage_eps[0], stage_eps[1], stage_eps[2], stage_eps[3],
		final_root,
	)
	_ = os.write_entire_file(fmt.tprintf("%s/m3_master.json", out_dir), transmute([]byte)master)
	fmt.printf("M3_DONE cells=%d eps=%d ticks=%d wall_ms=%d gpu_ms=%.1f dispatches=%d val_errs=%d FINAL_RECEIPT_ROOT=0x%016x\n",
		total_cells, total_eps, total_eps * u64(m3.M3_TICKS), wall_ms, runner.gpu_ms_tot, runner.dispatches, val_errs, final_root)
}
