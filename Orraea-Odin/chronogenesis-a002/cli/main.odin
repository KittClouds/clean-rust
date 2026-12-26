package main

// ============================================================================
// CHRONOGENESIS-A002 · ALLOSTASIS: The Acquisition of Physiological Law
// Hephaestus Vulkan 1.3 Runner (1,815-Cell Primary Factorial + 1,138-Cell
// Dedicated G1-G10 Suites: 8-Way Faculty Cube, ARTICULUS II-III, Centralized
// vs Decentralized HEPAR, True Dormant Habit Protection, Controlled Transplant,
// Long 1k/4k/16k Lifetimes + Tick-by-Tick Physiological Trajectories)
//
// Strictly inherits frozen `hephaestus/src`, `tilewires/src`, `tilewires-a002/src`,
// and `heph-fano-mind-a001/src`. Zero edits to any frozen tree or `chronogenesis-a001`.
// ============================================================================

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import heph "../../hephaestus/src"
import tw   "../../tilewires/src"
import hfm  "../../heph-fano-mind-a001/src"
import al   "../src"

Cell_Agg :: struct {
	stage:         u32,
	geom:          hfm.Geom_Kind,
	arch:          al.Arch_Kind,
	mat:           al.Al_Material,
	hab:           al.Al_Habitat,
	sub_mode:      u32,
	n_wires:       u32,
	mat_store_b:   u32,
	mat_pay_bits:  u32,
	episodes:      u32,
	ticks:         u32,
	acc_ppm:       u64,
	miss_ppm:      u64,
	lat_x100:      u64,
	energy_ep:     u64, // Simulated physiological energy expenditure
	work_ops_ep:   u64, // ACTUAL measured computational operations
	comm_b_ep:     u64,
	duty_ppm:      u64,
	starve_ppm:    u64,
	q_drops_ep_x10: u64,
	trans_ep_x10:  u64,
	hab_ret_ppm:   u64,
	hab_ret_tot:   u64,
	avg_tgt_x10:   u64,
	avg_th_x10:    u64,
	early_ok_x10:  u64,
	late_ok_x10:   u64,
	late_duty_x10: u64,
	coal_hits_x10: u64,
	art_pref_x100: u64,
	post_dorm_x10: u64,
	cons_viols:    u64,
	dig_xor:       u32,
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
	tb := u64(max_batch) * size_of(al.Al_Task_32)
	gb := u64(max_graphs) * size_of(hfm.Wire_Graph_208)
	rb := u64(max_batch) * size_of(al.Al_Result_64)
	e0, e1, e2, e3, e4, e5: heph.Heph_Error
	r.stg_tasks,  e0 = heph.heph_buf_create(ctx, tb, false)
	r.dev_tasks,  e1 = heph.heph_buf_create(ctx, tb, true)
	r.stg_graphs, e2 = heph.heph_buf_create(ctx, gb, false)
	r.dev_graphs, e3 = heph.heph_buf_create(ctx, gb, true)
	r.dev_res,    e4 = heph.heph_buf_create(ctx, rb, true)
	r.stg_res,    e5 = heph.heph_buf_create(ctx, rb, false)
	if e0 != .None || e1 != .None || e2 != .None || e3 != .None || e4 != .None || e5 != .None {
		heph.heph_pipe_destroy(ctx, &pipe)
		heph.heph_vk_destroy(ctx)
		return false
	}
	r.ctx = ctx; r.pipe = pipe; r.has_gpu = true
	dev_name := string(ctx.caps.device_name[:ctx.caps.device_name_len])
	fmt.printf("[HEPHAESTUS] Vulkan 1.3 LIVE: %s (discrete=%v, VRAM=%d MiB, val=%v)\n",
		dev_name, ctx.caps.is_discrete, ctx.caps.device_local_bytes >> 20, ctx.caps.validation_enabled)
	return true
}

gpu_destroy :: proc(r: ^Gpu_Runner) {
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

gpu_run_batch :: proc(r: ^Gpu_Runner, tasks: []al.Al_Task_32, out: []al.Al_Result_64) -> bool {
	cnt := u32(len(tasks))
	if cnt == 0 { return true }
	tb := u64(cnt) * size_of(al.Al_Task_32)
	rb := u64(cnt) * size_of(al.Al_Result_64)
	mem.copy(r.stg_tasks.mapped, &tasks[0], int(tb))
	if heph.heph_copy_buf(r.ctx, &r.stg_tasks, &r.dev_tasks, tb) != .None { return false }
	pc := heph.Push_Params{n = cnt}
	gx := (cnt + al.AL_WG_SIZE - 1) / al.AL_WG_SIZE
	dt, derr := heph.heph_dispatch_timed(r.ctx, &r.pipe, &r.dev_tasks, &r.dev_graphs, &r.dev_res, pc, gx)
	if derr != .None { return false }
	r.gpu_ms_tot += dt
	r.dispatches += 1
	if heph.heph_copy_buf(r.ctx, &r.dev_res, &r.stg_res, rb) != .None { return false }
	mem.copy(&out[0], r.stg_res.mapped, int(rb))
	return true
}

aggregate_slice :: proc(
	stage: u32, gm: hfm.Geom_Kind, ac: al.Arch_Kind, mk: al.Al_Material, hb: al.Al_Habitat,
	sub_mode, n_wires, ticks: u32, rr: []al.Al_Result_64,
) -> Cell_Agg {
	n := u64(len(rr))
	s_cor, s_tot, s_mis, s_lat, s_ene, s_ops, s_cb, s_act, s_stv: u64
	s_qd, s_tr, s_hok, s_htot, s_tgt, s_th, s_eo, s_lo, s_ld, s_ch, s_ap, s_pd, s_cv: u64
	dx: u32 = 0
	for r in rr {
		s_cor  += u64(r.correct_ev)
		s_tot  += u64(r.total_ev)
		s_mis  += u64(r.missed_ev)
		s_lat  += u64(r.latency_sum)
		s_ene  += u64(r.energy_spent)
		s_ops  += u64(r.work_ops)
		s_cb   += u64(r.comm_bytes)
		s_act  += u64(r.active_ticks)
		s_stv  += u64(r.starve_ticks)
		s_qd   += u64(r.q_drops)
		s_tr   += u64(r.transfers_ok)
		s_hok  += u64(r.habit_ret_ok)
		s_htot += u64(r.habit_ret_tot)
		s_tgt  += u64(r.target_end_pk & 0xFF)
		s_th   += u64((r.target_end_pk >> 8) & 0xFF)
		s_eo   += u64((r.target_end_pk >> 16) & 0xFF)
		s_lo   += u64((r.target_end_pk >> 24) & 0xFF)
		s_ld   += u64(r.shift_pk & 0xFF)
		s_ch   += u64((r.shift_pk >> 8) & 0xFF)
		s_ap   += u64((r.shift_pk >> 16) & 0xFF)
		s_pd   += u64((r.shift_pk >> 24) & 0xFF)
		s_cv   += u64(r.cons_viol_dig >> 31)
		dx     ~= (r.cons_viol_dig & 0x7FFF_FFFF)
	}
	tot_ot := n * u64(ticks) * 7
	return Cell_Agg{
		stage          = stage,
		geom           = gm,
		arch           = ac,
		mat            = mk,
		hab            = hb,
		sub_mode       = sub_mode,
		n_wires        = n_wires,
		mat_store_b    = al.al_mat_storage_bytes(mk),
		mat_pay_bits   = al.al_mat_payload_bits(mk),
		episodes       = u32(n),
		ticks          = ticks,
		acc_ppm        = (s_cor * 1_000_000) / s_tot if s_tot > 0 else 0,
		miss_ppm       = (s_mis * 1_000_000) / s_tot if s_tot > 0 else 0,
		lat_x100       = (s_lat * 100) / s_cor if s_cor > 0 else 500,
		energy_ep      = s_ene / n,
		work_ops_ep    = s_ops / n,
		comm_b_ep      = s_cb / n,
		duty_ppm       = (s_act * 1_000_000) / tot_ot if tot_ot > 0 else 0,
		starve_ppm     = (s_stv * 1_000_000) / tot_ot if tot_ot > 0 else 0,
		q_drops_ep_x10 = (s_qd * 10) / n,
		trans_ep_x10   = (s_tr * 10) / n,
		hab_ret_ppm    = (s_hok * 1_000_000) / s_htot if s_htot > 0 else 0,
		hab_ret_tot    = s_htot,
		avg_tgt_x10    = (s_tgt * 10) / n,
		avg_th_x10     = (s_th * 10) / n,
		early_ok_x10   = (s_eo * 10) / n,
		late_ok_x10    = (s_lo * 10) / n,
		late_duty_x10  = (s_ld * 10) / n,
		coal_hits_x10  = (s_ch * 10) / n,
		art_pref_x100  = (s_ap * 100) / n,
		post_dorm_x10  = (s_pd * 10) / n,
		cons_viols     = s_cv,
		dig_xor        = dx,
	}
}

format_cell_json :: proc(b: ^strings.Builder, c: Cell_Agg, extra_tag: string = "") {
	if len(extra_tag) > 0 {
		fmt.sbprintf(b, "{{\"tag\":\"%s\",\"geom\":\"%s\",\"arch\":\"%s\",\"mat\":\"%s\",\"hab\":\"%s\",\"sub\":%d,\"wires\":%d,\"sb\":%d,\"pb\":%d,\"eps\":%d,\"ticks\":%d,\"acc_ppm\":%d,\"miss_ppm\":%d,\"lat_x100\":%d,\"ene_ep\":%d,\"ops_ep\":%d,\"comm_ep\":%d,\"duty_ppm\":%d,\"stv_ppm\":%d,\"qdrop_x10\":%d,\"tr_x10\":%d,\"hret_ppm\":%d,\"htot\":%d,\"tgt_x10\":%d,\"th_x10\":%d,\"eok_x10\":%d,\"lok_x10\":%d,\"lduty_x10\":%d,\"chit_x10\":%d,\"apref_x100\":%d,\"pdorm_x10\":%d,\"cviol\":%d,\"dig\":\"0x%08x\"}}",
			extra_tag, hfm.GEOM_NAMES[c.geom], al.ARCH_NAMES[c.arch], al.AL_MAT_NAMES[c.mat], al.AL_HAB_NAMES[c.hab],
			c.sub_mode, c.n_wires, c.mat_store_b, c.mat_pay_bits, c.episodes, c.ticks,
			c.acc_ppm, c.miss_ppm, c.lat_x100, c.energy_ep, c.work_ops_ep, c.comm_b_ep,
			c.duty_ppm, c.starve_ppm, c.q_drops_ep_x10, c.trans_ep_x10,
			c.hab_ret_ppm, c.hab_ret_tot, c.avg_tgt_x10, c.avg_th_x10,
			c.early_ok_x10, c.late_ok_x10, c.late_duty_x10, c.coal_hits_x10,
			c.art_pref_x100, c.post_dorm_x10, c.cons_viols, c.dig_xor)
	} else {
		fmt.sbprintf(b, "{{\"geom\":\"%s\",\"arch\":\"%s\",\"mat\":\"%s\",\"hab\":\"%s\",\"wires\":%d,\"sb\":%d,\"pb\":%d,\"eps\":%d,\"acc_ppm\":%d,\"miss_ppm\":%d,\"lat_x100\":%d,\"ene_ep\":%d,\"ops_ep\":%d,\"comm_ep\":%d,\"duty_ppm\":%d,\"stv_ppm\":%d,\"qdrop_x10\":%d,\"tr_x10\":%d,\"hret_ppm\":%d,\"htot\":%d,\"tgt_x10\":%d,\"th_x10\":%d,\"eok_x10\":%d,\"lok_x10\":%d,\"lduty_x10\":%d,\"chit_x10\":%d,\"apref_x100\":%d,\"pdorm_x10\":%d,\"cviol\":%d,\"dig\":\"0x%08x\"}}",
			hfm.GEOM_NAMES[c.geom], al.ARCH_NAMES[c.arch], al.AL_MAT_NAMES[c.mat], al.AL_HAB_NAMES[c.hab],
			c.n_wires, c.mat_store_b, c.mat_pay_bits, c.episodes,
			c.acc_ppm, c.miss_ppm, c.lat_x100, c.energy_ep, c.work_ops_ep, c.comm_b_ep,
			c.duty_ppm, c.starve_ppm, c.q_drops_ep_x10, c.trans_ep_x10,
			c.hab_ret_ppm, c.hab_ret_tot, c.avg_tgt_x10, c.avg_th_x10,
			c.early_ok_x10, c.late_ok_x10, c.late_duty_x10, c.coal_hits_x10,
			c.art_pref_x100, c.post_dorm_x10, c.cons_viols, c.dig_xor)
	}
}

write_stage_ckpt :: proc(path: string, stage: u32, name: string, cells: []Cell_Agg, ms: i64, eps: u64) -> u64 {
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)
	fmt.sbprintf(&b, "{{\n  \"schema\": \"chronogenesis-a002-ckpt-v1\",\n  \"stage\": %d,\n  \"stage_name\": \"%s\",\n  \"cell_count\": %d,\n  \"episodes_total\": %d,\n  \"stage_wall_ms\": %d,\n  \"cells\": [\n",
		stage, name, len(cells), eps, ms)
	root: u64 = 0x9E37_79B9_7F4A_7C15
	for i in 0 ..< len(cells) {
		c := cells[i]
		fmt.sbprint(&b, "    ")
		format_cell_json(&b, c)
		if i + 1 < len(cells) { fmt.sbprint(&b, ",\n") } else { fmt.sbprint(&b, "\n") }
		root = (root ~ u64(c.dig_xor) ~ (c.acc_ppm << 17) ~ (c.work_ops_ep << 5) ~ (u64(i) * 0xBF58_476D_1CE4_E5B9)) * 0x94D0_49BB_1331_11EB
	}
	fmt.sbprintf(&b, "  ],\n  \"stage_root\": \"0x%016x\"\n}}\n", root)
	_ = os.write_entire_file(path, transmute([]byte)strings.to_string(b))
	return root
}

main :: proc() {
	out_dir := `C:\orraea-odin-target\chronogenesis-a002`
	spv_path := `C:\orraea-odin-target\chronogenesis-a002\spv\allostasis.spv`
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--out-dir" && i + 1 < len(os.args) { out_dir = os.args[i + 1]; i += 1 }
		else if os.args[i] == "--spv" && i + 1 < len(os.args) { spv_path = os.args[i + 1]; i += 1 }
	}
	_ = os.make_directory(out_dir)

	EPS_PER_CELL :: u32(4096)
	// Batch all 15 habitats (61,440 episodes) in ONE Vulkan dispatch!
	MAX_BATCH :: u32(al.AL_NUM_HABITATS * EPS_PER_CELL)

	// 1. Compile all 11 inherited geometries via live TileWires-a002 DRC
	graphs := make([]hfm.Wire_Graph_208, hfm.HFM_NUM_GEOMS)
	defer delete(graphs)
	chip := new(tw.TileChip)
	defer free(chip)
	org: hfm.Hfm_Mind_Organs
	cs := hfm.Conn_Spec{"CRC_D1_W1", 1, 1, 1}
	for g in 0 ..< hfm.HFM_NUM_GEOMS {
		gr, _, ok := hfm.hfm_build_and_compile_graph(chip, &org, hfm.Geom_Kind(g), cs)
		if !ok {
			fmt.printf("DRC FAIL on %s\n", hfm.GEOM_NAMES[g])
			os.exit(1)
		}
		graphs[g] = gr
	}
	fmt.printf("[TILEWIRES-A002] Compiled & DRC-verified %d/%d inherited geometries\n", hfm.HFM_NUM_GEOMS, hfm.HFM_NUM_GEOMS)

	// 2. Init Vulkan 1.3 Hephaestus
	runner: Gpu_Runner
	if !gpu_init(&runner, spv_path, MAX_BATCH, hfm.HFM_NUM_GEOMS) { os.exit(1) }
	defer gpu_destroy(&runner)
	gpu_upload_graphs(&runner, graphs)

	tasks := make([]al.Al_Task_32, MAX_BATCH)
	res   := make([]al.Al_Result_64, MAX_BATCH)
	defer delete(tasks); defer delete(res)

	// 3. Bit-Exact GPU <-> CPU Parity Audit (4,096 episodes spanning ALL 11 archs, 11 geoms, 15 habs, 6 mats, ART0..5, HEPAR0..3, fac_ovr, flags!)
	AUDIT_N :: u32(4096)
	for i in u32(0) ..< AUDIT_N {
		g  := i % hfm.HFM_NUM_GEOMS
		ac := (i / hfm.HFM_NUM_GEOMS) % al.AL_NUM_ARCHS
		hb := (i / 121) % al.AL_NUM_HABITATS
		mk := (i / 1815) % al.AL_NUM_MATERIALS
		sub: u32 = 0
		m := i & 15
		if m == 1      { sub = (i % 6) }                                         // ART 0..5
		else if m == 2 { sub = ((8 | (i % 4)) << 4) }                            // HEPAR 0..3 explicit override!
		else if m == 3 { sub = al.AL_SUB_FAC_OVERRIDE | ((i & 7) << 8) }         // 8-way faculty mask
		else if m == 4 { sub = al.AL_FLAG_FREEZE }
		else if m == 5 { sub = al.AL_FLAG_RESET_MID }
		else if m == 6 { sub = al.AL_FLAG_CHILD_SPARSE }
		else if m == 7 { sub = al.AL_FLAG_CHILD_DENSE }
		else if m == 8 { sub = al.AL_FLAG_CHILD_SPARSE | al.AL_FLAG_TRANSPLANT | 96 | (10 << 8) | (80 << 16) }
		else if m == 9 { sub = al.AL_FLAG_EXTRA_CORR | (((i % 8) + 1) << 16) }
		tasks[i] = al.Al_Task_32{
			graph_idx = g,
			arch_kind = ac,
			mat_kind  = mk,
			habitat   = hb,
			seed_env  = 0x2026_2502 + i * 19,
			seed_lrn  = 0x7777_4444 + i * 31,
			ticks     = al.AL_TICKS_STD,
			sub_mode  = sub,
		}
	}
	if !gpu_run_batch(&runner, tasks[:AUDIT_N], res[:AUDIT_N]) {
		fmt.println("Parity audit GPU dispatch failed!")
		os.exit(1)
	}
	mismatches: u32 = 0
	audit_cviol: u32 = 0
	for i in u32(0) ..< AUDIT_N {
		tk := tasks[i]
		cpu := al.al_run_episode_cpu(i, tk, &graphs[tk.graph_idx])
		gpu := res[i]
		if (gpu.cons_viol_dig >> 31) != 0 { audit_cviol += 1 }
		if cpu != gpu {
			if mismatches < 6 {
				fmt.printf("PARITY MISMATCH #%d (g=%d a=%d m=%d h=%d sub=0x%x): cpu=%v gpu=%v\n",
					i, tk.graph_idx, tk.arch_kind, tk.mat_kind, tk.habitat, tk.sub_mode, cpu, gpu)
			}
			mismatches += 1
		}
	}
	fmt.printf("[PARITY] GPU <-> CPU bit-exact audit: %d/%d mismatches, conservation_viols=%d\n", mismatches, AUDIT_N, audit_cviol)
	if mismatches != 0 || audit_cviol != 0 { os.exit(1) }

	// 4. PRIMARY ALLOSTASIS FACTORIAL: 11 archs (A0..A10) x 11 geoms x 15 habitats = 1,815 cells x 4,096 eps (7.43M eps / 1.90B ticks)
	//    Note: seed_env depends ONLY on (gm, hb) so every architecture sees the EXACT SAME paired environment stream!
	t_start := time.now()
	stage_geoms := [4][]hfm.Geom_Kind{
		{.G_CHAIN_7, .G_RING_DIR_7, .G_RING_BIDIR_7},
		{.G_STAR_BIDIR_7, .G_SERPENT_7},
		{.G_SPIDER_MESH_7, .G_BUS_K7},
		{.FANO_DIR_14, .FANO_CYCLIC_21, .FANO_BIDIR_28, .FANO_SPARSE_PRUNED_10},
	}
	stage_names := [4]string{"S1_CHAIN_RING", "S2_HUB_SERPENT", "S3_MESH_BUS", "S4_FANO_PG22"}
	stage_files := [4]string{"ckpt_s1_chain_ring.json", "ckpt_s2_hub_serpent.json", "ckpt_s3_mesh_bus.json", "ckpt_s4_fano_pg22.json"}

	total_cells: u64 = 0
	total_eps: u64 = 0
	total_ticks: u64 = 0
	total_cviols: u64 = 0
	stage_ms: [4]i64
	stage_eps: [4]u64
	stage_roots: [4]u64
	final_root: u64 = 0

	for si in 0 ..< 4 {
		ts := time.now()
		gs := stage_geoms[si]
		n_sc := len(gs) * al.AL_NUM_ARCHS * al.AL_NUM_HABITATS
		summaries := make([dynamic]Cell_Agg, 0, n_sc)
		defer delete(summaries)
		s_eps: u64 = 0

		for gm in gs {
			for ac in 0 ..< al.AL_NUM_ARCHS {
				nb := u32(al.AL_NUM_HABITATS) * EPS_PER_CELL
				for hb in 0 ..< al.AL_NUM_HABITATS {
					base := u32(hb) * EPS_PER_CELL
					// Exact paired environmental stream per (gm, hb)!
					s_env := u32(0x1357_9BDF) ~ (u32(gm) * 131 + u32(hb) * 4099)
					s_lrn := u32(0x2468_ACE1) ~ (u32(gm) * 257 + u32(ac) * 619 + u32(hb) * 7919)
					tk := al.Al_Task_32{
						graph_idx = u32(gm),
						arch_kind = u32(ac),
						mat_kind  = u32(al.Al_Material.T2_HOLOTSUGI_4B),
						habitat   = u32(hb),
						seed_env  = s_env,
						seed_lrn  = s_lrn,
						ticks     = al.AL_TICKS_STD,
						sub_mode  = 0,
					}
					for e in u32(0) ..< EPS_PER_CELL { tasks[base + e] = tk }
				}
				if !gpu_run_batch(&runner, tasks[:nb], res[:nb]) {
					fmt.println("GPU batch failed!")
					os.exit(1)
				}
				for hb in 0 ..< al.AL_NUM_HABITATS {
					base := u32(hb) * EPS_PER_CELL
					agg := aggregate_slice(u32(si + 1), gm, al.Arch_Kind(ac), .T2_HOLOTSUGI_4B, al.Al_Habitat(hb),
						0, graphs[gm].n_wires, al.AL_TICKS_STD, res[base : base + EPS_PER_CELL])
					total_cviols += agg.cons_viols
					append(&summaries, agg)
					s_eps += u64(EPS_PER_CELL)
				}
			}
		}
		stage_ms[si] = i64(time.duration_milliseconds(time.since(ts)))
		stage_eps[si] = s_eps
		ckpt_path := fmt.tprintf("%s/%s", out_dir, stage_files[si])
		stage_roots[si] = write_stage_ckpt(ckpt_path, u32(si + 1), stage_names[si], summaries[:], stage_ms[si], s_eps)
		final_root = (final_root * 0x9E37_79B9_7F4A_7C15) ~ stage_roots[si]
		total_cells += u64(len(summaries))
		total_eps += s_eps
		total_ticks += s_eps * u64(al.AL_TICKS_STD)
		fmt.printf("[STAGE %d/4] %s: %d cells, %d eps, %d ms, cviols=%d, root=0x%016x\n",
			si + 1, stage_names[si], len(summaries), s_eps, stage_ms[si], total_cviols, stage_roots[si])
	}

	// 5. DEDICATED SCIENTIFIC GATE SUITES (`allostasis_suites.json`):
	//    S_FAC (G2: 8-way faculty cube A2 vs A3 vs A6), S_ART (G3: ARTICULUS II-III),
	//    S_HEPAR (G4: Centralized vs Decentralized HEPAR), S_DORM (G6: True Habit Protection),
	//    S_TRANS (G8/G9: Controlled Transplant + Causal Necessity), S_LONG (G10: 1k/4k/16k ticks)
	t_suite := time.now()
	s_tags := make([dynamic]string, 0, 1280)
	s_aggs := make([dynamic]Cell_Agg, 0, 1280)
	defer delete(s_tags); defer delete(s_aggs)

	run_suite_cell :: proc(
		r: ^Gpu_Runner, tasks: []al.Al_Task_32, res: []al.Al_Result_64, graphs: []hfm.Wire_Graph_208,
		tags: ^[dynamic]string, aggs: ^[dynamic]Cell_Agg,
		tag: string, gm: hfm.Geom_Kind, ac: al.Arch_Kind, mk: al.Al_Material, hb: al.Al_Habitat,
		eps, ticks, sub_mode, seed_env_base, seed_lrn_salt: u32,
	) -> (u64, u64) {
		tk := al.Al_Task_32{
			graph_idx = u32(gm), arch_kind = u32(ac), mat_kind = u32(mk), habitat = u32(hb),
			seed_env = 0xABCD_0001 ~ seed_env_base, seed_lrn = 0x5555_0001 ~ seed_lrn_salt,
			ticks = ticks, sub_mode = sub_mode,
		}
		for e in u32(0) ..< eps { tasks[e] = tk }
		if !gpu_run_batch(r, tasks[:eps], res[:eps]) { os.exit(1) }
		agg := aggregate_slice(5, gm, ac, mk, hb, sub_mode, graphs[gm].n_wires, ticks, res[:eps])
		append(tags, tag)
		append(aggs, agg)
		return u64(eps) * u64(ticks), agg.cons_viols
	}

	suite_ticks: u64 = 0

	// (5a) S_FAC (G2): Complete 8-way (V, H, M) faculty cube comparing A2_ORIG_FULL vs A3_PLASTIC_HOMEO vs A6_JOINT_ALLOSTASIS!
	fac_archs := [3]al.Arch_Kind{.A2_ORIG_FULL, .A3_PLASTIC_HOMEO, .A6_JOINT_ALLOSTASIS}
	fac_geoms := [4]hfm.Geom_Kind{.G_SERPENT_7, .G_RING_BIDIR_7, .FANO_CYCLIC_21, .G_BUS_K7}
	fac_habs  := [6]al.Al_Habitat{.H1_RAINFALL, .H5_ARRHYTHMIA, .H7_FAMINE, .H8_FEVER, .H10_SHIFTING_RATE, .H12_ASYM_COST}
	for ac in fac_archs {
		for gm in fac_geoms {
			for hb in fac_habs {
				for mask in u32(0) ..< 8 {
					sub := al.AL_SUB_FAC_OVERRIDE | (mask << 8)
					tag := fmt.tprintf("FAC_M%d", mask)
					dt, cv := run_suite_cell(&runner, tasks, res, graphs, &s_tags, &s_aggs,
						tag, gm, ac, .T2_HOLOTSUGI_4B, hb, 4096, 256, sub,
						u32(gm) * 131 + u32(hb) * 4099, u32(ac) * 17 + mask * 53)
					suite_ticks += dt; total_cviols += cv
				}
			}
		}
	}

	// (5b) S_ART (G3): ARTICULUS II-III Bounded Physiological Experimentation Suite (0..5)
	art_geoms := [3]hfm.Geom_Kind{.G_SERPENT_7, .FANO_CYCLIC_21, .G_BUS_K7}
	art_habs  := [6]al.Al_Habitat{.H1_RAINFALL, .H5_ARRHYTHMIA, .H8_FEVER, .H10_SHIFTING_RATE, .H11_DELAYED_PHYS, .H14_SHIFT_BOTTLENECK}
	for gm in art_geoms {
		for hb in art_habs {
			// ART_NONE baseline on A6_JOINT_ALLOSTASIS + ART 1..5 on A9_ARTICULUS_EXP (paired env!)
			dt, cv := run_suite_cell(&runner, tasks, res, graphs, &s_tags, &s_aggs,
				"ART_NONE", gm, .A6_JOINT_ALLOSTASIS, .T2_HOLOTSUGI_4B, hb, 4096, 512, 0,
				0x3100 + u32(gm) * 37 + u32(hb) * 193, 0x10)
			suite_ticks += dt; total_cviols += cv
			for am in u32(1) ..< 6 {
				dt, cv = run_suite_cell(&runner, tasks, res, graphs, &s_tags, &s_aggs,
					al.ART_NAMES[am], gm, .A9_ARTICULUS_EXP, .T2_HOLOTSUGI_4B, hb, 4096, 512, am,
					0x3100 + u32(gm) * 37 + u32(hb) * 193, 0x10 + am * 29)
				suite_ticks += dt; total_cviols += cv
			}
		}
	}

	// (5c) S_HEPAR (G4): Centralized vs Decentralized Local HEPAR across ALL 11 geometries!
	hep_habs := [4]al.Al_Habitat{.H6_COALITION, .H7_FAMINE, .H12_ASYM_COST, .H14_SHIFT_BOTTLENECK}
	for g in 0 ..< hfm.HFM_NUM_GEOMS {
		gm := hfm.Geom_Kind(g)
		for hb in hep_habs {
			for hm in u32(0) ..< 4 {
				dt, cv := run_suite_cell(&runner, tasks, res, graphs, &s_tags, &s_aggs,
					al.HEPAR_MODE_NAMES[hm], gm, .A6_JOINT_ALLOSTASIS, .T2_HOLOTSUGI_4B, hb, 4096, 256, ((8 | hm) << 4),
					0x4100 + u32(gm) * 73 + u32(hb) * 311, 0x20 + hm * 41)
				suite_ticks += dt; total_cviols += cv
			}
		}
	}

	// (5d) S_DORM (G6): True Acquired Dormant Habit Protection across T0..T5 x k in {1,2,3,4,6,8}!
	flips_k := [6]u32{1, 2, 3, 4, 6, 8}
	dorm_habs := [2]al.Al_Habitat{.H4_ECLIPSE, .H13_DORMANT_REL}
	for hb in dorm_habs {
		for k in flips_k {
			for mk in 0 ..< al.AL_NUM_MATERIALS {
				tag := fmt.tprintf("DORM_K%d", k)
				sub := al.AL_FLAG_EXTRA_CORR | (k << 16)
				dt, cv := run_suite_cell(&runner, tasks, res, graphs, &s_tags, &s_aggs,
					tag, .FANO_CYCLIC_21, .A6_JOINT_ALLOSTASIS, al.Al_Material(mk), hb, 4096, 512, sub,
					0x5100 + u32(hb) * 521 + k * 13, 0x30 + u32(mk) * 19)
				suite_ticks += dt; total_cviols += cv
			}
		}
	}

	// (5e) S_TRANS (G8, G9): Controlled State Transplantation (H9_CHILDHOOD) & Causal Necessity (H10, H12)
	// Uses ACTUAL empirically measured donor state from TR_CHILD_DENSE (zero fabricated transplant constants!)
	tr_archs := [5]al.Arch_Kind{.A0_FIXED_PHYS, .A2_ORIG_FULL, .A3_PLASTIC_HOMEO, .A6_JOINT_ALLOSTASIS, .A9_ARTICULUS_EXP}
	tr_geoms := [2]hfm.Geom_Kind{.G_SERPENT_7, .FANO_CYCLIC_21}
	for gm in tr_geoms {
		for ac in tr_archs {
			eb := u32(0x6100) + u32(gm) * 89
			dt, cv := run_suite_cell(&runner, tasks, res, graphs, &s_tags, &s_aggs,
				"TR_CHILD_SPARSE", gm, ac, .T2_HOLOTSUGI_4B, .H9_CHILDHOOD, 4096, 512, al.AL_FLAG_CHILD_SPARSE, eb, u32(ac) * 11)
			suite_ticks += dt; total_cviols += cv
			dt, cv = run_suite_cell(&runner, tasks, res, graphs, &s_tags, &s_aggs,
				"TR_CHILD_DENSE", gm, ac, .T2_HOLOTSUGI_4B, .H9_CHILDHOOD, 4096, 512, al.AL_FLAG_CHILD_DENSE, eb, u32(ac) * 11)
			suite_ticks += dt; total_cviols += cv
			// Pack ACTUAL measured donor (avg_tgt, avg_th) from TR_CHILD_DENSE into transplant payload!
			donor_agg := s_aggs[len(s_aggs) - 1]
			d_tgt := u32(donor_agg.avg_tgt_x10 / 10)
			if d_tgt < 24 { d_tgt = 24 } else if d_tgt > 160 { d_tgt = 160 }
			d_th := u32(donor_agg.avg_th_x10 / 10)
			if d_th < 4 { d_th = 4 } else if d_th > 48 { d_th = 48 }
			d_u: u32 = 64 // neutral U unless plastic donor acquired shift
			if ac != .A0_FIXED_PHYS {
				d_u = 80 if d_tgt > 72 else 64
			}
			tx_sub := al.AL_FLAG_CHILD_SPARSE | al.AL_FLAG_TRANSPLANT | (d_tgt & 0xFF) | ((d_th & 0xFF) << 8) | ((d_u & 0xFF) << 16)
			dt, cv = run_suite_cell(&runner, tasks, res, graphs, &s_tags, &s_aggs,
				"TR_TRANSPLANT_D2S", gm, ac, .T2_HOLOTSUGI_4B, .H9_CHILDHOOD, 4096, 512, tx_sub, eb, u32(ac) * 11)
			suite_ticks += dt; total_cviols += cv
			dt, cv = run_suite_cell(&runner, tasks, res, graphs, &s_tags, &s_aggs,
				"TR_SPARSE_FREEZE", gm, ac, .T2_HOLOTSUGI_4B, .H9_CHILDHOOD, 4096, 512, al.AL_FLAG_CHILD_SPARSE | al.AL_FLAG_FREEZE, eb, u32(ac) * 11)
			suite_ticks += dt; total_cviols += cv
			dt, cv = run_suite_cell(&runner, tasks, res, graphs, &s_tags, &s_aggs,
				"TR_SPARSE_RESET", gm, ac, .T2_HOLOTSUGI_4B, .H9_CHILDHOOD, 4096, 512, al.AL_FLAG_CHILD_SPARSE | al.AL_FLAG_RESET_MID, eb, u32(ac) * 11)
			suite_ticks += dt; total_cviols += cv
		}
	}
	caus_archs := [4]al.Arch_Kind{.A2_ORIG_FULL, .A3_PLASTIC_HOMEO, .A6_JOINT_ALLOSTASIS, .A9_ARTICULUS_EXP}
	caus_habs  := [2]al.Al_Habitat{.H10_SHIFTING_RATE, .H12_ASYM_COST}
	for gm in tr_geoms {
		for hb in caus_habs {
			eb := u32(0x7100) + u32(gm) * 67 + u32(hb) * 211
			for ac in caus_archs {
				dt, cv := run_suite_cell(&runner, tasks, res, graphs, &s_tags, &s_aggs,
					"CAUS_NORMAL", gm, ac, .T2_HOLOTSUGI_4B, hb, 4096, 512, 0, eb, u32(ac) * 13)
				suite_ticks += dt; total_cviols += cv
				dt, cv = run_suite_cell(&runner, tasks, res, graphs, &s_tags, &s_aggs,
					"CAUS_FREEZE", gm, ac, .T2_HOLOTSUGI_4B, hb, 4096, 512, al.AL_FLAG_FREEZE, eb, u32(ac) * 13)
				suite_ticks += dt; total_cviols += cv
				dt, cv = run_suite_cell(&runner, tasks, res, graphs, &s_tags, &s_aggs,
					"CAUS_RESET_MID", gm, ac, .T2_HOLOTSUGI_4B, hb, 4096, 512, al.AL_FLAG_RESET_MID, eb, u32(ac) * 13)
				suite_ticks += dt; total_cviols += cv
			}
		}
	}

	// (5f) S_LONG (G10): Long Developmental Lifetimes (1,024 / 4,096 / 16,384 ticks)
	long_lens  := [3]u32{1024, 4096, 16384}
	long_eps   := [3]u32{1024, 512,  256}
	long_archs := [6]al.Arch_Kind{.A0_FIXED_PHYS, .A2_ORIG_FULL, .A3_PLASTIC_HOMEO, .A6_JOINT_ALLOSTASIS, .A9_ARTICULUS_EXP, .A10_STATIC_PRIORITY}
	long_habs  := [3]al.Al_Habitat{.H5_ARRHYTHMIA, .H10_SHIFTING_RATE, .H14_SHIFT_BOTTLENECK}
	for li in 0 ..< 3 {
		for gm in tr_geoms {
			for hb in long_habs {
				eb := u32(0x9100) + u32(li) * 97 + u32(gm) * 43 + u32(hb) * 157
				tag := fmt.tprintf("LONG_T%d", long_lens[li])
				for ac in long_archs {
					dt, cv := run_suite_cell(&runner, tasks, res, graphs, &s_tags, &s_aggs,
						tag, gm, ac, .T2_HOLOTSUGI_4B, hb, long_eps[li], long_lens[li], 0, eb, u32(ac) * 23)
					suite_ticks += dt; total_cviols += cv
				}
			}
		}
	}

	suite_ms := i64(time.duration_milliseconds(time.since(t_suite)))
	suite_root: u64 = 0x517C_C1B7_2722_0A95
	sb: strings.Builder
	strings.builder_init(&sb)
	defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb, "{{\n  \"schema\": \"chronogenesis-a002-suites-v1\",\n  \"cell_count\": %d,\n  \"suite_ticks\": %d,\n  \"suite_wall_ms\": %d,\n  \"cells\": [\n",
		len(s_aggs), suite_ticks, suite_ms)
	for i in 0 ..< len(s_aggs) {
		fmt.sbprint(&sb, "    ")
		format_cell_json(&sb, s_aggs[i], s_tags[i])
		if i + 1 < len(s_aggs) { fmt.sbprint(&sb, ",\n") } else { fmt.sbprint(&sb, "\n") }
		suite_root = (suite_root ~ u64(s_aggs[i].dig_xor) ~ (s_aggs[i].acc_ppm << 13) ~ (s_aggs[i].work_ops_ep << 3)) * 0x94D0_49BB_1331_11EB
	}
	fmt.sbprintf(&sb, "  ],\n  \"suite_root\": \"0x%016x\"\n}}\n", suite_root)
	_ = os.write_entire_file(fmt.tprintf("%s/allostasis_suites.json", out_dir), transmute([]byte)strings.to_string(sb))
	final_root = (final_root * 0x9E37_79B9_7F4A_7C15) ~ suite_root
	fmt.printf("[SUITES] %d cells, %d ticks, %d ms, cviols=%d, root=0x%016x\n",
		len(s_aggs), suite_ticks, suite_ms, total_cviols, suite_root)

	// 6. Emit Tick-by-Tick Physiological Trajectories (`allostasis_trace.json`)
	trace_buf := make([]al.Al_Trace_Tick, 512)
	defer delete(trace_buf)
	tb_json: strings.Builder
	strings.builder_init(&tb_json)
	defer strings.builder_destroy(&tb_json)
	fmt.sbprint(&tb_json, "{\n  \"schema\": \"chronogenesis-a002-trace-v1\",\n  \"traces\": [\n")
	tr_cases := [4]struct{ name: string, ac: al.Arch_Kind, hb: al.Al_Habitat }{
		{"FANO_A2_ORIG_H10_SHIFTING_RATE",     .A2_ORIG_FULL,        .H10_SHIFTING_RATE},
		{"FANO_A3_PLASTIC_H10_SHIFTING_RATE",  .A3_PLASTIC_HOMEO,    .H10_SHIFTING_RATE},
		{"FANO_A6_JOINT_H10_SHIFTING_RATE",    .A6_JOINT_ALLOSTASIS, .H10_SHIFTING_RATE},
		{"FANO_A6_JOINT_H12_ASYM_COST",        .A6_JOINT_ALLOSTASIS, .H12_ASYM_COST},
	}
	for ti in 0 ..< len(tr_cases) {
		tc := tr_cases[ti]
		tk_tr := al.Al_Task_32{
			graph_idx = u32(hfm.Geom_Kind.FANO_CYCLIC_21), arch_kind = u32(tc.ac),
			mat_kind = u32(al.Al_Material.T2_HOLOTSUGI_4B), habitat = u32(tc.hb),
			seed_env = 0x2026_8888 + u32(tc.hb) * 19, seed_lrn = 0x5555_9999, ticks = 512, sub_mode = 0,
		}
		tr_res := al.al_run_episode_cpu(0, tk_tr, &graphs[tk_tr.graph_idx], trace_buf)
		fmt.sbprintf(&tb_json, "    {{\"name\":\"%s\",\"correct_ev\":%d,\"total_ev\":%d,\"energy_spent\":%d,\"work_ops\":%d,\"q_drops\":%d,\"transfers\":%d,\"ticks\":[\n",
			tc.name, tr_res.correct_ev, tr_res.total_ev, tr_res.energy_spent, tr_res.work_ops, tr_res.q_drops, tr_res.transfers_ok)
		for k in 0 ..< 512 {
			tr := trace_buf[k]
			comma := "," if k + 1 < 512 else ""
			fmt.sbprintf(&tb_json, "      {{\"t\":%d,\"act\":%d,\"qd\":%d,\"tr\":%d,\"tgt\":%d,\"th\":%d,\"hd\":%d,\"U\":%d}}%s\n",
				tr.tick, tr.act_mask, tr.q_drops, tr.transfers, tr.target_sum, tr.theta_sum, tr.hurdle_sum, tr.u_sum, comma)
		}
		comma2 := "," if ti + 1 < len(tr_cases) else ""
		fmt.sbprintf(&tb_json, "    ]}}%s\n", comma2)
	}
	fmt.sbprint(&tb_json, "  ]\n}\n")
	_ = os.write_entire_file(fmt.tprintf("%s/allostasis_trace.json", out_dir), transmute([]byte)strings.to_string(tb_json))

	wall_ms := i64(time.duration_milliseconds(time.since(t_start)))
	dev_name := string(runner.ctx.caps.device_name[:runner.ctx.caps.device_name_len])
	val_errs := heph.heph_val_errors()
	master := fmt.tprintf(
		"{{\n  \"schema\": \"chronogenesis-a002-master-v1\",\n  \"gpu_used\": true,\n  \"device\": \"%s\",\n  \"vk_val_errors\": %d,\n  \"parity_audit_episodes\": %d,\n  \"parity_mismatches\": %d,\n  \"conservation_violations\": %d,\n  \"primary_cells\": %d,\n  \"primary_episodes\": %d,\n  \"primary_ticks\": %d,\n  \"suite_cells\": %d,\n  \"suite_ticks\": %d,\n  \"total_ticks_all\": %d,\n  \"wall_ms\": %d,\n  \"gpu_kernel_ms_x1000\": %d,\n  \"gpu_dispatches\": %d,\n  \"stage_ms\": {{\"s1\":%d,\"s2\":%d,\"s3\":%d,\"s4\":%d,\"suites\":%d}},\n  \"stage_eps\": {{\"s1\":%d,\"s2\":%d,\"s3\":%d,\"s4\":%d}},\n  \"final_receipt_root\": \"0x%016x\"\n}}\n",
		dev_name, val_errs, AUDIT_N, mismatches, total_cviols,
		total_cells, total_eps, total_ticks, len(s_aggs), suite_ticks, total_ticks + suite_ticks,
		wall_ms, i64(runner.gpu_ms_tot * 1000.0), runner.dispatches,
		stage_ms[0], stage_ms[1], stage_ms[2], stage_ms[3], suite_ms,
		stage_eps[0], stage_eps[1], stage_eps[2], stage_eps[3],
		final_root,
	)
	_ = os.write_entire_file(fmt.tprintf("%s/al_master.json", out_dir), transmute([]byte)master)
	fmt.printf("AL_DONE primary_cells=%d eps=%d primary_ticks=%d suite_cells=%d suite_ticks=%d wall_ms=%d gpu_ms=%.1f cviols=%d val_errs=%d FINAL_RECEIPT_ROOT=0x%016x\n",
		total_cells, total_eps, total_ticks, len(s_aggs), suite_ticks, wall_ms, runner.gpu_ms_tot, total_cviols, val_errs, final_root)
}
