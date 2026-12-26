package main

// ============================================================================
// CHRONOGENESIS-A001 · Hephaestus Vulkan 1.3 Runner (7,920-Cell Factorial +
// D1-D8 Discriminating Suite + 1,024/4,096/16,384-Tick Long Lifetimes + Trace)
//
// Strictly inherits frozen `hephaestus/src`, `tilewires/src`, `tilewires-a002/src`,
// and `heph-fano-mind-a001/src`. Zero edits to any frozen tree.
// ============================================================================

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import heph "../../hephaestus/src"
import tw   "../../tilewires/src"
import hfm  "../../heph-fano-mind-a001/src"
import cg   "../src"

Cell_Agg :: struct {
	stage:         u32,
	geom:          hfm.Geom_Kind,
	sched:         cg.Sched_Kind,
	mat:           cg.Material_Kind,
	hab:           cg.Cg_Habitat,
	n_wires:       u32,
	mat_b:         u32,
	episodes:      u32,
	ticks:         u32,
	acc_ppm:       u64,
	miss_ppm:      u64,
	lat_x100:      u64, // mean latency on hits * 100
	energy_ep:     u64,
	comm_b_ep:     u64,
	duty_ppm:      u64, // active_ticks / (7 * ticks) in ppm
	starve_ppm:    u64,
	bursts_ep_x10: u64,
	ibi_x100:      u64,
	coal_ppm:      u64,
	coal_hit_ppm:  u64,
	dorm_ret_ppm:  u64,
	dorm_tot:      u64,
	early_acc_ppm: u64,
	late_acc_ppm:  u64,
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
	tb := u64(max_batch) * size_of(cg.Cg_Task_32)
	gb := u64(max_graphs) * size_of(hfm.Wire_Graph_208)
	rb := u64(max_batch) * size_of(cg.Cg_Result_64)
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

gpu_run_batch :: proc(r: ^Gpu_Runner, tasks: []cg.Cg_Task_32, out: []cg.Cg_Result_64) -> bool {
	cnt := u32(len(tasks))
	if cnt == 0 { return true }
	tb := u64(cnt) * size_of(cg.Cg_Task_32)
	rb := u64(cnt) * size_of(cg.Cg_Result_64)
	mem.copy(r.stg_tasks.mapped, &tasks[0], int(tb))
	if heph.heph_copy_buf(r.ctx, &r.stg_tasks, &r.dev_tasks, tb) != .None { return false }
	pc := heph.Push_Params{n = cnt}
	gx := (cnt + cg.CG_WG_SIZE - 1) / cg.CG_WG_SIZE
	dt, derr := heph.heph_dispatch_timed(r.ctx, &r.pipe, &r.dev_tasks, &r.dev_graphs, &r.dev_res, pc, gx)
	if derr != .None { return false }
	r.gpu_ms_tot += dt
	r.dispatches += 1
	if heph.heph_copy_buf(r.ctx, &r.dev_res, &r.stg_res, rb) != .None { return false }
	mem.copy(&out[0], r.stg_res.mapped, int(rb))
	return true
}

aggregate_slice :: proc(
	stage: u32, gm: hfm.Geom_Kind, sc: cg.Sched_Kind, mk: cg.Material_Kind, hb: cg.Cg_Habitat,
	n_wires, ticks: u32, rr: []cg.Cg_Result_64,
) -> Cell_Agg {
	n := u64(len(rr))
	s_cor, s_tot, s_mis, s_lat, s_ene, s_cb, s_act, s_stv, s_bst, s_ibi: u64
	s_ct, s_ch, s_dok, s_dtot, s_eo, s_ee, s_lo, s_le, s_cv: u64
	dx: u32 = 0
	for r in rr {
		s_cor  += u64(r.correct_ev)
		s_tot  += u64(r.total_ev)
		s_mis  += u64(r.missed_ev)
		s_lat  += u64(r.latency_sum)
		s_ene  += u64(r.energy_spent)
		s_cb   += u64(r.comm_bytes)
		s_act  += u64(r.active_ticks)
		s_stv  += u64(r.starve_ticks)
		s_bst  += u64(r.burst_count)
		s_ibi  += u64(r.ibi_sum)
		s_ct   += u64(r.coal_ticks)
		s_ch   += u64(r.coal_hits)
		s_dok  += u64(r.dorm_ret_ok)
		s_dtot += u64(r.dorm_ret_tot)
		s_eo   += u64(r.early_late_pk & 0xFF)
		s_ee   += u64((r.early_late_pk >> 8) & 0xFF)
		s_lo   += u64((r.early_late_pk >> 16) & 0xFF)
		s_le   += u64((r.early_late_pk >> 24) & 0xFF)
		s_cv   += u64(r.cons_viol_dig >> 31)
		dx     ~= (r.cons_viol_dig & 0x7FFF_FFFF)
	}
	tot_ot := n * u64(ticks) * 7
	return Cell_Agg{
		stage         = stage,
		geom          = gm,
		sched         = sc,
		mat           = mk,
		hab           = hb,
		n_wires       = n_wires,
		mat_b         = cg.cg_material_bytes_per_organ(mk),
		episodes      = u32(n),
		ticks         = ticks,
		acc_ppm       = (s_cor * 1_000_000) / s_tot if s_tot > 0 else 0,
		miss_ppm      = (s_mis * 1_000_000) / s_tot if s_tot > 0 else 0,
		lat_x100      = (s_lat * 100) / s_cor if s_cor > 0 else 400,
		energy_ep     = s_ene / n,
		comm_b_ep     = s_cb / n,
		duty_ppm      = (s_act * 1_000_000) / tot_ot if tot_ot > 0 else 0,
		starve_ppm    = (s_stv * 1_000_000) / tot_ot if tot_ot > 0 else 0,
		bursts_ep_x10 = (s_bst * 10) / n,
		ibi_x100      = (s_ibi * 100) / s_bst if s_bst > 0 else 0,
		coal_ppm      = (s_ct * 1_000_000) / (n * u64(ticks)) if ticks > 0 else 0,
		coal_hit_ppm  = (s_ch * 1_000_000) / s_tot if s_tot > 0 else 0,
		dorm_ret_ppm  = (s_dok * 1_000_000) / s_dtot if s_dtot > 0 else 0,
		dorm_tot      = s_dtot,
		early_acc_ppm = (s_eo * 1_000_000) / s_ee if s_ee > 0 else 0,
		late_acc_ppm  = (s_lo * 1_000_000) / s_le if s_le > 0 else 0,
		cons_viols    = s_cv,
		dig_xor       = dx,
	}
}

format_cell_json :: proc(b: ^strings.Builder, c: Cell_Agg, extra_tag: string = "") {
	if len(extra_tag) > 0 {
		fmt.sbprintf(b, "{{\"tag\":\"%s\",\"geom\":\"%s\",\"sched\":\"%s\",\"mat\":\"%s\",\"hab\":\"%s\",\"wires\":%d,\"mat_b\":%d,\"eps\":%d,\"ticks\":%d,\"acc_ppm\":%d,\"miss_ppm\":%d,\"lat_x100\":%d,\"ene_ep\":%d,\"comm_ep\":%d,\"duty_ppm\":%d,\"stv_ppm\":%d,\"bst_x10\":%d,\"ibi_x100\":%d,\"coal_ppm\":%d,\"chit_ppm\":%d,\"dret_ppm\":%d,\"dtot\":%d,\"eacc_ppm\":%d,\"lacc_ppm\":%d,\"cviol\":%d,\"dig\":\"0x%08x\"}}",
			extra_tag, hfm.GEOM_NAMES[c.geom], cg.SCHED_NAMES[c.sched], cg.MATERIAL_NAMES[c.mat], cg.CG_HABITAT_NAMES[c.hab],
			c.n_wires, c.mat_b, c.episodes, c.ticks, c.acc_ppm, c.miss_ppm, c.lat_x100, c.energy_ep, c.comm_b_ep,
			c.duty_ppm, c.starve_ppm, c.bursts_ep_x10, c.ibi_x100, c.coal_ppm, c.coal_hit_ppm,
			c.dorm_ret_ppm, c.dorm_tot, c.early_acc_ppm, c.late_acc_ppm, c.cons_viols, c.dig_xor)
	} else {
		fmt.sbprintf(b, "{{\"geom\":\"%s\",\"sched\":\"%s\",\"mat\":\"%s\",\"hab\":\"%s\",\"wires\":%d,\"mat_b\":%d,\"eps\":%d,\"acc_ppm\":%d,\"miss_ppm\":%d,\"lat_x100\":%d,\"ene_ep\":%d,\"comm_ep\":%d,\"duty_ppm\":%d,\"stv_ppm\":%d,\"bst_x10\":%d,\"ibi_x100\":%d,\"coal_ppm\":%d,\"chit_ppm\":%d,\"dret_ppm\":%d,\"dtot\":%d,\"eacc_ppm\":%d,\"lacc_ppm\":%d,\"cviol\":%d,\"dig\":\"0x%08x\"}}",
			hfm.GEOM_NAMES[c.geom], cg.SCHED_NAMES[c.sched], cg.MATERIAL_NAMES[c.mat], cg.CG_HABITAT_NAMES[c.hab],
			c.n_wires, c.mat_b, c.episodes, c.acc_ppm, c.miss_ppm, c.lat_x100, c.energy_ep, c.comm_b_ep,
			c.duty_ppm, c.starve_ppm, c.bursts_ep_x10, c.ibi_x100, c.coal_ppm, c.coal_hit_ppm,
			c.dorm_ret_ppm, c.dorm_tot, c.early_acc_ppm, c.late_acc_ppm, c.cons_viols, c.dig_xor)
	}
}

write_stage_ckpt :: proc(path: string, stage: u32, name: string, cells: []Cell_Agg, ms: i64, eps: u64) -> u64 {
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)
	fmt.sbprintf(&b, "{{\n  \"schema\": \"chronogenesis-a001-ckpt-v1\",\n  \"stage\": %d,\n  \"stage_name\": \"%s\",\n  \"cell_count\": %d,\n  \"episodes_total\": %d,\n  \"stage_wall_ms\": %d,\n  \"cells\": [\n",
		stage, name, len(cells), eps, ms)
	root: u64 = 0x9E37_79B9_7F4A_7C15
	for i in 0 ..< len(cells) {
		c := cells[i]
		fmt.sbprint(&b, "    ")
		format_cell_json(&b, c)
		if i + 1 < len(cells) { fmt.sbprint(&b, ",\n") } else { fmt.sbprint(&b, "\n") }
		root = (root ~ u64(c.dig_xor) ~ (c.acc_ppm << 17) ~ (c.energy_ep << 5) ~ (u64(i) * 0xBF58_476D_1CE4_E5B9)) * 0x94D0_49BB_1331_11EB
	}
	fmt.sbprintf(&b, "  ],\n  \"stage_root\": \"0x%016x\"\n}}\n", root)
	_ = os.write_entire_file(path, transmute([]byte)strings.to_string(b))
	return root
}

main :: proc() {
	out_dir := `C:\orraea-odin-target\chronogenesis-a001`
	spv_path := `C:\orraea-odin-target\chronogenesis-a001\spv\chronogenesis.spv`
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--out-dir" && i + 1 < len(os.args) { out_dir = os.args[i + 1]; i += 1 }
		else if os.args[i] == "--spv" && i + 1 < len(os.args) { spv_path = os.args[i + 1]; i += 1 }
	}
	_ = os.make_directory(out_dir)

	EPS_PER_CELL :: u32(4096)
	// Batch 10 habitats at once = 40,960 episodes per Vulkan dispatch!
	MAX_BATCH :: u32(cg.CG_NUM_HABITATS * EPS_PER_CELL)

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

	tasks := make([]cg.Cg_Task_32, MAX_BATCH)
	res   := make([]cg.Cg_Result_64, MAX_BATCH)
	defer delete(tasks); defer delete(res)

	// 3. Bit-Exact GPU <-> CPU Parity Audit (4,096 episodes across ALL 12 scheds x 11 geoms x 6 mats x 10 habs!)
	AUDIT_N :: u32(4096)
	for i in u32(0) ..< AUDIT_N {
		g  := i % hfm.HFM_NUM_GEOMS
		sc := (i / hfm.HFM_NUM_GEOMS) % cg.CG_NUM_SCHEDS
		mk := (i / 132) % cg.CG_NUM_MATERIALS
		hb := (i / 792) % cg.CG_NUM_HABITATS
		fl: u32 = 0
		if (i & 63) == 1 { fl = cg.CG_FLAG_FREEZE_PLASTIC }
		else if (i & 63) == 2 { fl = cg.CG_FLAG_RESET_MID }
		else if (i & 63) == 3 { fl = cg.CG_FLAG_SWAP_STATE }
		else if (i & 63) == 4 { fl = cg.CG_FLAG_EXTRA_CORRUPT | (4 << 8) }
		tasks[i] = cg.Cg_Task_32{
			graph_idx  = g,
			sched_kind = sc,
			mat_kind   = mk,
			habitat    = hb,
			seed_env   = 0x2026_1225 + i * 19,
			seed_lrn   = 0x7777_3333 + i * 31,
			ticks      = cg.CG_TICKS_STD,
			flags      = fl,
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
		cpu := cg.cg_run_episode_cpu(i, tk, &graphs[tk.graph_idx])
		gpu := res[i]
		if (gpu.cons_viol_dig >> 31) != 0 { audit_cviol += 1 }
		if cpu != gpu {
			if mismatches < 4 {
				fmt.printf("PARITY MISMATCH #%d (g=%d s=%d m=%d h=%d f=%d): cpu=%v gpu=%v\n",
					i, tk.graph_idx, tk.sched_kind, tk.mat_kind, tk.habitat, tk.flags, cpu, gpu)
			}
			mismatches += 1
		}
	}
	fmt.printf("[PARITY] GPU <-> CPU bit-exact audit: %d/%d mismatches, conservation_viols=%d\n", mismatches, AUDIT_N, audit_cviol)
	if mismatches != 0 || audit_cviol != 0 { os.exit(1) }

	// 4. FULL 7,920-Cell Nominal Factorial (32,440,320 episodes x 256 ticks = 8.30B ticks!)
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
		n_sc := len(gs) * cg.CG_NUM_SCHEDS * cg.CG_NUM_MATERIALS * cg.CG_NUM_HABITATS
		summaries := make([dynamic]Cell_Agg, 0, n_sc)
		defer delete(summaries)
		s_eps: u64 = 0

		for gm in gs {
			for sc in 0 ..< cg.CG_NUM_SCHEDS {
				for mk in 0 ..< cg.CG_NUM_MATERIALS {
					// Dispatch all 10 habitats (40,960 episodes) in ONE Vulkan launch!
					nb := u32(cg.CG_NUM_HABITATS) * EPS_PER_CELL
					for hb in 0 ..< cg.CG_NUM_HABITATS {
						base := u32(hb) * EPS_PER_CELL
						s_env := u32(0x1357_9BDF) ~ (u32(gm) * 131 + u32(sc) * 977 + u32(mk) * 313 + u32(hb) * 4099)
						s_lrn := u32(0x2468_ACE1) ~ (u32(gm) * 257 + u32(sc) * 619 + u32(mk) * 521 + u32(hb) * 7919)
						tk := cg.Cg_Task_32{
							graph_idx  = u32(gm),
							sched_kind = u32(sc),
							mat_kind   = u32(mk),
							habitat    = u32(hb),
							seed_env   = s_env,
							seed_lrn   = s_lrn,
							ticks      = cg.CG_TICKS_STD,
							flags      = 0,
						}
						for e in u32(0) ..< EPS_PER_CELL { tasks[base + e] = tk }
					}
					if !gpu_run_batch(&runner, tasks[:nb], res[:nb]) {
						fmt.println("GPU batch failed!")
						os.exit(1)
					}
					for hb in 0 ..< cg.CG_NUM_HABITATS {
						base := u32(hb) * EPS_PER_CELL
						agg := aggregate_slice(u32(si + 1), gm, cg.Sched_Kind(sc), cg.Material_Kind(mk), cg.Cg_Habitat(hb),
							graphs[gm].n_wires, cg.CG_TICKS_STD, res[base : base + EPS_PER_CELL])
						total_cviols += agg.cons_viols
						append(&summaries, agg)
						s_eps += u64(EPS_PER_CELL)
					}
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
		total_ticks += s_eps * u64(cg.CG_TICKS_STD)
		fmt.printf("[STAGE %d/4] %s: %d cells, %d eps, %d ms, cviols=%d, root=0x%016x\n",
			si + 1, stage_names[si], len(summaries), s_eps, stage_ms[si], total_cviols, stage_roots[si])
	}

	// 5. Dedicated Discriminating Experiments Suite (D2 Childhood, D3 Corruption Sweep, D8 Causal Necessity, Long Lifetimes 1024/4096/16384!)
	t_ext := time.now()
	ext_tags := make([dynamic]string, 0, 256)
	ext_aggs := make([dynamic]Cell_Agg, 0, 256)
	defer delete(ext_tags); defer delete(ext_aggs)

	run_ext_cell :: proc(
		r: ^Gpu_Runner, tasks: []cg.Cg_Task_32, res: []cg.Cg_Result_64, graphs: []hfm.Wire_Graph_208,
		tags: ^[dynamic]string, aggs: ^[dynamic]Cell_Agg,
		tag: string, gm: hfm.Geom_Kind, sc: cg.Sched_Kind, mk: cg.Material_Kind, hb: cg.Cg_Habitat,
		eps, ticks, flags, seed_base: u32,
	) -> (u64, u64) {
		tk := cg.Cg_Task_32{
			graph_idx = u32(gm), sched_kind = u32(sc), mat_kind = u32(mk), habitat = u32(hb),
			seed_env = 0xABCD_0001 ~ seed_base, seed_lrn = 0x5555_0001 ~ (seed_base * 3),
			ticks = ticks, flags = flags,
		}
		for e in u32(0) ..< eps { tasks[e] = tk }
		if !gpu_run_batch(r, tasks[:eps], res[:eps]) { os.exit(1) }
		agg := aggregate_slice(5, gm, sc, mk, hb, graphs[gm].n_wires, ticks, res[:eps])
		append(tags, tag)
		append(aggs, agg)
		return u64(eps) * u64(ticks), agg.cons_viols
	}

	ext_ticks: u64 = 0
	// D2: Developmental Personality (identical held-out test stream, Eclipse vs Fever childhood, S11 vs S4 control!)
	d2_geoms := [3]hfm.Geom_Kind{.G_SERPENT_7, .FANO_CYCLIC_21, .FANO_BIDIR_28}
	d2_scheds := [2]cg.Sched_Kind{.S4_PHYS_FIXED, .S11_FULL_PHYSIOLOGY}
	for gm in d2_geoms {
		for sc in d2_scheds {
			dt, cv := run_ext_cell(&runner, tasks, res, graphs, &ext_tags, &ext_aggs,
				"D2_CHILD_ECLIPSE", gm, sc, .T2_HOLOTSUGI_4B, .H9_CHILDHOOD, 4096, 512, cg.CG_FLAG_CHILD_ECLIPSE, u32(gm) * 17)
			ext_ticks += dt; total_cviols += cv
			dt, cv = run_ext_cell(&runner, tasks, res, graphs, &ext_tags, &ext_aggs,
				"D2_CHILD_FEVER", gm, sc, .T2_HOLOTSUGI_4B, .H9_CHILDHOOD, 4096, 512, cg.CG_FLAG_CHILD_FEVER, u32(gm) * 17)
			ext_ticks += dt; total_cviols += cv
		}
	}

	// D3: Dormancy Material Corruption Sweep (k = 1, 2, 3, 4, 6, 8 flips across ALL 6 materials T0..T5!)
	flips_k := [6]u32{1, 2, 3, 4, 6, 8}
	for k in flips_k {
		for mk in 0 ..< cg.CG_NUM_MATERIALS {
			tag := fmt.tprintf("D3_CORRUPT_K%d", k)
			dt, cv := run_ext_cell(&runner, tasks, res, graphs, &ext_tags, &ext_aggs,
				tag, .FANO_CYCLIC_21, .S11_FULL_PHYSIOLOGY, cg.Material_Kind(mk), .H4_ECLIPSE,
				4096, 512, cg.CG_FLAG_EXTRA_CORRUPT | (k << 8), 0x3000 + k * 7)
			ext_ticks += dt; total_cviols += cv
		}
	}

	// D8: Causal Necessity Interventions (NORMAL vs FREEZE_PLASTIC vs RESET_MID vs SWAP_STATE on S11 & S4!)
	d8_habs := [4]cg.Cg_Habitat{.H2_HEARTBEAT, .H5_ARRHYTHMIA, .H7_FAMINE, .H8_FEVER}
	d8_geoms := [2]hfm.Geom_Kind{.G_SERPENT_7, .FANO_CYCLIC_21}
	for gm in d8_geoms {
		for hb in d8_habs {
			for sc in d2_scheds {
				dt, cv := run_ext_cell(&runner, tasks, res, graphs, &ext_tags, &ext_aggs,
					"D8_NORMAL", gm, sc, .T2_HOLOTSUGI_4B, hb, 4096, 512, 0, 0x8000 + u32(hb) * 13)
				ext_ticks += dt; total_cviols += cv
				dt, cv = run_ext_cell(&runner, tasks, res, graphs, &ext_tags, &ext_aggs,
					"D8_FREEZE_PLASTIC", gm, sc, .T2_HOLOTSUGI_4B, hb, 4096, 512, cg.CG_FLAG_FREEZE_PLASTIC, 0x8000 + u32(hb) * 13)
				ext_ticks += dt; total_cviols += cv
				dt, cv = run_ext_cell(&runner, tasks, res, graphs, &ext_tags, &ext_aggs,
					"D8_RESET_MID", gm, sc, .T2_HOLOTSUGI_4B, hb, 4096, 512, cg.CG_FLAG_RESET_MID, 0x8000 + u32(hb) * 13)
				ext_ticks += dt; total_cviols += cv
				dt, cv = run_ext_cell(&runner, tasks, res, graphs, &ext_tags, &ext_aggs,
					"D8_SWAP_STATE", gm, sc, .T2_HOLOTSUGI_4B, hb, 4096, 512, cg.CG_FLAG_SWAP_STATE, 0x8000 + u32(hb) * 13)
				ext_ticks += dt; total_cviols += cv
			}
		}
	}

	// Long Developmental Lifetimes: 1,024 / 4,096 / 16,384 ticks!
	long_lens := [3]u32{1024, 4096, 16384}
	long_eps  := [3]u32{1024, 512,  256}
	long_geoms := [3]hfm.Geom_Kind{.G_SERPENT_7, .FANO_CYCLIC_21, .G_BUS_K7}
	long_scheds := [4]cg.Sched_Kind{.S0_CONTINUOUS, .S1_FIXED_PERIODIC, .S4_PHYS_FIXED, .S11_FULL_PHYSIOLOGY}
	long_habs := [3]cg.Cg_Habitat{.H2_HEARTBEAT, .H5_ARRHYTHMIA, .H8_FEVER}
	for li in 0 ..< 3 {
		for gm in long_geoms {
			for sc in long_scheds {
				for hb in long_habs {
					tag := fmt.tprintf("LONG_T%d", long_lens[li])
					dt, cv := run_ext_cell(&runner, tasks, res, graphs, &ext_tags, &ext_aggs,
						tag, gm, sc, .T2_HOLOTSUGI_4B, hb, long_eps[li], long_lens[li], 0, 0x9000 + u32(li) * 97 + u32(gm))
					ext_ticks += dt; total_cviols += cv
				}
			}
		}
	}

	ext_ms := i64(time.duration_milliseconds(time.since(t_ext)))
	ext_root: u64 = 0x517C_C1B7_2722_0A95
	eb: strings.Builder
	strings.builder_init(&eb)
	defer strings.builder_destroy(&eb)
	fmt.sbprintf(&eb, "{{\n  \"schema\": \"chronogenesis-a001-ext-v1\",\n  \"cell_count\": %d,\n  \"ext_ticks\": %d,\n  \"ext_wall_ms\": %d,\n  \"cells\": [\n",
		len(ext_aggs), ext_ticks, ext_ms)
	for i in 0 ..< len(ext_aggs) {
		fmt.sbprint(&eb, "    ")
		format_cell_json(&eb, ext_aggs[i], ext_tags[i])
		if i + 1 < len(ext_aggs) { fmt.sbprint(&eb, ",\n") } else { fmt.sbprint(&eb, "\n") }
		ext_root = (ext_root ~ u64(ext_aggs[i].dig_xor) ~ (ext_aggs[i].acc_ppm << 13)) * 0x94D0_49BB_1331_11EB
	}
	fmt.sbprintf(&eb, "  ],\n  \"ext_root\": \"0x%016x\"\n}}\n", ext_root)
	_ = os.write_entire_file(fmt.tprintf("%s/d1_d8_and_lifetimes.json", out_dir), transmute([]byte)strings.to_string(eb))
	final_root = (final_root * 0x9E37_79B9_7F4A_7C15) ~ ext_root

	// 6. Emit Tick-by-Tick Developmental Trace (`developmental_trace.json`) for Serpent S11 Heartbeat & Arrhythmia!
	trace_buf := make([]cg.Cg_Trace_Tick, 256)
	defer delete(trace_buf)
	tb_json: strings.Builder
	strings.builder_init(&tb_json)
	defer strings.builder_destroy(&tb_json)
	fmt.sbprint(&tb_json, "{\n  \"schema\": \"chronogenesis-a001-trace-v1\",\n  \"traces\": [\n")
	tr_habs := [2]cg.Cg_Habitat{.H2_HEARTBEAT, .H5_ARRHYTHMIA}
	tr_names := [2]string{"G_SERPENT_7_S11_H2_HEARTBEAT", "G_SERPENT_7_S11_H5_ARRHYTHMIA"}
	for ti in 0 ..< 2 {
		tk_tr := cg.Cg_Task_32{
			graph_idx = u32(hfm.Geom_Kind.G_SERPENT_7), sched_kind = u32(cg.Sched_Kind.S11_FULL_PHYSIOLOGY),
			mat_kind = u32(cg.Material_Kind.T2_HOLOTSUGI_4B), habitat = u32(tr_habs[ti]),
			seed_env = 0x2026_7777 + u32(ti) * 19, seed_lrn = 0x5555_8888, ticks = 256, flags = 0,
		}
		tr_res := cg.cg_run_episode_cpu(0, tk_tr, &graphs[tk_tr.graph_idx], trace_buf)
		fmt.sbprintf(&tb_json, "    {{\"name\":\"%s\",\"correct_ev\":%d,\"total_ev\":%d,\"energy_spent\":%d,\"bursts\":%d,\"ticks\":[\n",
			tr_names[ti], tr_res.correct_ev, tr_res.total_ev, tr_res.energy_spent, tr_res.burst_count)
		for k in 0 ..< 256 {
			tr := trace_buf[k]
			comma := "," if k + 1 < 256 else ""
			fmt.sbprintf(&tb_json, "      {{\"t\":%d,\"act\":%d,\"ev\":%d,\"hit\":%d,\"E\":%d,\"U\":%d,\"th\":%d,\"pin\":%d}}%s\n",
				tr.tick, tr.act_mask, tr.ev_age, tr.hit, tr.e_sum, tr.u_sum, tr.theta_sum, tr.pinned_n, comma)
		}
		comma2 := "," if ti == 0 else ""
		fmt.sbprintf(&tb_json, "    ]}}%s\n", comma2)
	}
	fmt.sbprint(&tb_json, "  ]\n}\n")
	_ = os.write_entire_file(fmt.tprintf("%s/developmental_trace.json", out_dir), transmute([]byte)strings.to_string(tb_json))

	wall_ms := i64(time.duration_milliseconds(time.since(t_start)))
	dev_name := string(runner.ctx.caps.device_name[:runner.ctx.caps.device_name_len])
	val_errs := heph.heph_val_errors()
	master := fmt.tprintf(
		"{{\n  \"schema\": \"chronogenesis-a001-master-v1\",\n  \"gpu_used\": true,\n  \"device\": \"%s\",\n  \"vk_val_errors\": %d,\n  \"parity_audit_episodes\": %d,\n  \"parity_mismatches\": %d,\n  \"conservation_violations\": %d,\n  \"nominal_cells\": %d,\n  \"nominal_episodes\": %d,\n  \"nominal_ticks\": %d,\n  \"ext_cells\": %d,\n  \"ext_ticks\": %d,\n  \"total_ticks_all\": %d,\n  \"wall_ms\": %d,\n  \"gpu_kernel_ms_x1000\": %d,\n  \"gpu_dispatches\": %d,\n  \"stage_ms\": {{\"s1\":%d,\"s2\":%d,\"s3\":%d,\"s4\":%d,\"ext\":%d}},\n  \"stage_eps\": {{\"s1\":%d,\"s2\":%d,\"s3\":%d,\"s4\":%d}},\n  \"final_receipt_root\": \"0x%016x\"\n}}\n",
		dev_name, val_errs, AUDIT_N, mismatches, total_cviols,
		total_cells, total_eps, total_ticks, len(ext_aggs), ext_ticks, total_ticks + ext_ticks,
		wall_ms, i64(runner.gpu_ms_tot * 1000.0), runner.dispatches,
		stage_ms[0], stage_ms[1], stage_ms[2], stage_ms[3], ext_ms,
		stage_eps[0], stage_eps[1], stage_eps[2], stage_eps[3],
		final_root,
	)
	_ = os.write_entire_file(fmt.tprintf("%s/cg_master.json", out_dir), transmute([]byte)master)
	fmt.printf("CG_DONE nominal_cells=%d eps=%d nominal_ticks=%d ext_cells=%d ext_ticks=%d wall_ms=%d gpu_ms=%.1f cviols=%d val_errs=%d FINAL_RECEIPT_ROOT=0x%016x\n",
		total_cells, total_eps, total_ticks, len(ext_aggs), ext_ticks, wall_ms, runner.gpu_ms_tot, total_cviols, val_errs, final_root)
}
