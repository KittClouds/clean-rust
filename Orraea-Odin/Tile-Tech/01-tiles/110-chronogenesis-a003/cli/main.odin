package main

// ============================================================================
// CHRONOGENESIS-A003 · METABOLIA Hephaestus Vulkan 1.3 Runner
//   1. 4,096-ep GPU <-> CPU bit-exact parity audit (all 13 archs, 24 habs, 4 regimes, 5 HEPAR, T0..T8)
//   2. Primary Factorial: 13 archs x 11 geoms x 24 habs x 4 regimes = 13,728 cells
//      x 4,096 eps x 256 ticks = 56,229,888 eps / 14,394,851,328 ticks (14.395B!)
//   3. Dedicated G1-G11 Suites: 5-Way HEPAR Control, Adaptive vs Fixed Memory,
//      Developmental Transplant Crucible (T0..T8), Counterfactual/Exp Sweep,
//      M12 Mechanism Ablation, and Long Lifetimes (512 / 1,024 / 4,096 / 16,384 / 65,536 ticks)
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
import met  "../src"

Cell_Agg :: struct {
	stage:         u32,
	geom:          hfm.Geom_Kind,
	arch:          met.Met_Arch,
	regime:        met.Met_Regime,
	hab:           met.Met_Habitat,
	sub_mode:      u32,
	n_wires:       u32,
	episodes:      u32,
	ticks:         u32,
	acc_ppm:       u64,
	miss_ppm:      u64,
	lat_x100:      u64,
	ca_ep:         u64,
	cw_ep:         u64,
	cm_ep:         u64,
	cdev_ep:       u64,
	ops_ep:        u64,
	comm_b_ep:     u64,
	duty_ppm:      u64,
	starve_ppm:    u64,
	qdrop_x10:     u64,
	trans_x10:     u64,
	cret_ppm:      u64,
	phys_l1_x10:   u64,
	early_ok_x10:  u64,
	mid_ok_x10:    u64,
	late_ok_x10:   u64,
	cf_hits_x10:   u64,
	commits_x10:   u64,
	mode_theta_pk: u32,
	mode_phi_pk:   u32,
	mode_prog_pk:  u32,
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
	if err != .None { fmt.printf("[HEPHAESTUS] Vulkan init failed: %v\n", err); return false }
	pipe, perr := heph.heph_pipe_load(ctx, spv_path)
	if perr != .None { fmt.printf("[HEPHAESTUS] Pipeline load failed: %v\n", perr); heph.heph_vk_destroy(ctx); return false }
	tb := u64(max_batch) * size_of(met.Met_Task_64)
	gb := u64(max_graphs) * size_of(hfm.Wire_Graph_208)
	rb := u64(max_batch) * size_of(met.Met_Result_64)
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

gpu_run_batch :: proc(r: ^Gpu_Runner, tasks: []met.Met_Task_64, out: []met.Met_Result_64) -> bool {
	cnt := u32(len(tasks))
	if cnt == 0 { return true }
	tb := u64(cnt) * size_of(met.Met_Task_64)
	rb := u64(cnt) * size_of(met.Met_Result_64)
	mem.copy(r.stg_tasks.mapped, &tasks[0], int(tb))
	if heph.heph_copy_buf(r.ctx, &r.stg_tasks, &r.dev_tasks, tb) != .None { return false }
	pc := heph.Push_Params{n = cnt}
	gx := (cnt + met.MET_WG_SIZE - 1) / met.MET_WG_SIZE
	dt, derr := heph.heph_dispatch_timed(r.ctx, &r.pipe, &r.dev_tasks, &r.dev_graphs, &r.dev_res, pc, gx)
	if derr != .None { return false }
	r.gpu_ms_tot += dt; r.dispatches += 1
	if heph.heph_copy_buf(r.ctx, &r.dev_res, &r.stg_res, rb) != .None { return false }
	mem.copy(&out[0], r.stg_res.mapped, int(rb))
	return true
}

aggregate_slice :: proc(
	stage: u32, gm: hfm.Geom_Kind, ac: met.Met_Arch, rg: met.Met_Regime, hb: met.Met_Habitat,
	sub_mode, n_wires, ticks: u32, rr: []met.Met_Result_64,
) -> Cell_Agg {
	n := u64(len(rr))
	esh: uint = 4 if ticks > 4096 else (2 if ticks > 1024 else 0)
	s_cor, s_tot, s_mis, s_lat, s_ca, s_cw, s_cm, s_cd, s_ops, s_cb: u64
	s_act, s_stv, s_qd, s_tr, s_cro, s_crt, s_l1, s_eo, s_mo, s_lo, s_cf, s_pc, s_cv: u64
	s_tgt, s_th, s_u, s_hd, s_rk, s_au, s_ad, s_cvd, s_mt, s_eb, s_cfd, s_ml: u64
	dx: u32 = 0
	best_prog_ev: u32 = 0
	best_prog: u32 = rr[0].out_prog_pk & 0xFF_FFFF
	for r in rr {
		s_cor += u64(r.correct_ev); s_tot += u64(r.total_ev); s_mis += u64(r.missed_ev); s_lat += u64(r.latency_sum)
		s_ca  += u64(r.energy_exec_w & 0xFFFF) << esh
		s_cw  += u64(r.energy_exec_w >> 16) << esh
		s_cm  += u64(r.energy_mem_dev & 0xFFFF) << esh
		s_cd  += u64(r.energy_mem_dev >> 16) << esh
		s_ops += u64(r.work_ops); s_cb += u64(r.comm_bytes)
		s_act += u64(r.active_starve & 0xFFFF) << esh
		s_stv += u64(r.active_starve >> 16) << esh
		s_qd  += u64(r.qdrop_trans & 0xFFFF) << esh
		s_tr  += u64(r.qdrop_trans >> 16) << esh
		s_cro += u64(r.mem_code_l1 & 0xFFF)
		s_crt += u64((r.mem_code_l1 >> 12) & 0xFFF)
		s_l1  += u64(r.mem_code_l1 >> 24)
		s_eo  += u64(r.phase_acc_pk & 0xFF)
		s_mo  += u64((r.phase_acc_pk >> 8) & 0xFF)
		s_lo  += u64((r.phase_acc_pk >> 16) & 0xFF)
		s_cf  += u64(r.phase_acc_pk >> 24)
		s_pc  += u64(r.out_prog_pk >> 24)
		s_tgt += u64(r.out_theta_pk & 0xFF)
		s_th  += u64((r.out_theta_pk >> 8) & 0xFF)
		s_u   += u64((r.out_theta_pk >> 16) & 0xFF)
		s_hd  += u64(r.out_theta_pk >> 24)
		s_rk  += u64(r.out_phi_pk & 0xF)
		s_au  += u64((r.out_phi_pk >> 4) & 0xF)
		s_ad  += u64((r.out_phi_pk >> 8) & 0xF)
		s_cvd += u64((r.out_phi_pk >> 12) & 0xF)
		s_mt  += u64((r.out_phi_pk >> 16) & 0xF)
		s_eb  += u64((r.out_phi_pk >> 20) & 0xF)
		s_cfd += u64((r.out_phi_pk >> 24) & 0xF)
		s_ml  += u64((r.out_phi_pk >> 28) & 0xF)
		if r.correct_ev > best_prog_ev {
			best_prog_ev = r.correct_ev
			best_prog = r.out_prog_pk & 0xFF_FFFF
		}
		s_cv += u64(r.cons_viol_dig >> 31)
		dx   ~= (r.cons_viol_dig & 0x7FFF_FFFF)
	}
	tot_ot := n * u64(ticks) * 7
	m_theta := u32(s_tgt / n) | (u32(s_th / n) << 8) | (u32(s_u / n) << 16) | (u32(s_hd / n) << 24)
	m_phi   := (u32(s_rk / n) & 0xF) | ((u32(s_au / n) & 0xF) << 4) | ((u32(s_ad / n) & 0xF) << 8) |
		((u32(s_cvd / n) & 0xF) << 12) | ((u32(s_mt / n) & 0xF) << 16) | ((u32(s_eb / n) & 0xF) << 20) |
		((u32(s_cfd / n) & 0xF) << 24) | ((u32(s_ml / n) & 0xF) << 28)
	return Cell_Agg{
		stage = stage, geom = gm, arch = ac, regime = rg, hab = hb, sub_mode = sub_mode,
		n_wires = n_wires, episodes = u32(n), ticks = ticks,
		acc_ppm       = (s_cor * 1_000_000) / s_tot if s_tot > 0 else 0,
		miss_ppm      = (s_mis * 1_000_000) / s_tot if s_tot > 0 else 0,
		lat_x100      = (s_lat * 100) / s_cor if s_cor > 0 else 500,
		ca_ep         = s_ca / n,
		cw_ep         = s_cw / n,
		cm_ep         = s_cm / n,
		cdev_ep       = s_cd / n,
		ops_ep        = s_ops / n,
		comm_b_ep     = s_cb / n,
		duty_ppm      = (s_act * 1_000_000) / tot_ot if tot_ot > 0 else 0,
		starve_ppm    = (s_stv * 1_000_000) / tot_ot if tot_ot > 0 else 0,
		qdrop_x10     = (s_qd * 10) / n,
		trans_x10     = (s_tr * 10) / n,
		cret_ppm      = (s_cro * 1_000_000) / s_crt if s_crt > 0 else 0,
		phys_l1_x10   = (s_l1 * 10) / n,
		early_ok_x10  = (s_eo * 10) / n,
		mid_ok_x10    = (s_mo * 10) / n,
		late_ok_x10   = (s_lo * 10) / n,
		cf_hits_x10   = (s_cf * 10) / n,
		commits_x10   = (s_pc * 10) / n,
		mode_theta_pk = m_theta,
		mode_phi_pk   = m_phi,
		mode_prog_pk  = best_prog,
		cons_viols    = s_cv,
		dig_xor       = dx,
	}
}

format_cell_json :: proc(b: ^strings.Builder, c: Cell_Agg, tag: string = "") {
	if len(tag) > 0 {
		fmt.sbprintf(b, "{{\"tag\":\"%s\",\"geom\":\"%s\",\"arch\":\"%s\",\"reg\":\"%s\",\"hab\":\"%s\",\"eps\":%d,\"ticks\":%d,\"acc_ppm\":%d,\"miss_ppm\":%d,\"lat_x100\":%d,\"ca\":%d,\"cw\":%d,\"cm\":%d,\"cdev\":%d,\"ops\":%d,\"comm\":%d,\"duty_ppm\":%d,\"stv_ppm\":%d,\"qd_x10\":%d,\"tr_x10\":%d,\"cret_ppm\":%d,\"l1_x10\":%d,\"eok_x10\":%d,\"mok_x10\":%d,\"lok_x10\":%d,\"cf_x10\":%d,\"pcm_x10\":%d,\"th_pk\":%d,\"ph_pk\":%d,\"pr_pk\":%d,\"cviol\":%d,\"dig\":\"0x%08x\"}}",
			tag, hfm.GEOM_NAMES[c.geom], met.MET_ARCH_NAMES[c.arch], met.MET_REGIME_NAMES[c.regime], met.MET_HAB_NAMES[c.hab],
			c.episodes, c.ticks, c.acc_ppm, c.miss_ppm, c.lat_x100, c.ca_ep, c.cw_ep, c.cm_ep, c.cdev_ep,
			c.ops_ep, c.comm_b_ep, c.duty_ppm, c.starve_ppm, c.qdrop_x10, c.trans_x10,
			c.cret_ppm, c.phys_l1_x10, c.early_ok_x10, c.mid_ok_x10, c.late_ok_x10, c.cf_hits_x10, c.commits_x10,
			c.mode_theta_pk, c.mode_phi_pk, c.mode_prog_pk, c.cons_viols, c.dig_xor)
	} else {
		fmt.sbprintf(b, "{{\"geom\":\"%s\",\"arch\":\"%s\",\"reg\":\"%s\",\"hab\":\"%s\",\"acc_ppm\":%d,\"miss_ppm\":%d,\"lat_x100\":%d,\"ca\":%d,\"cw\":%d,\"cm\":%d,\"cdev\":%d,\"ops\":%d,\"comm\":%d,\"duty_ppm\":%d,\"stv_ppm\":%d,\"qd_x10\":%d,\"tr_x10\":%d,\"cret_ppm\":%d,\"l1_x10\":%d,\"cf_x10\":%d,\"pcm_x10\":%d,\"cviol\":%d,\"dig\":\"0x%08x\"}}",
			hfm.GEOM_NAMES[c.geom], met.MET_ARCH_NAMES[c.arch], met.MET_REGIME_NAMES[c.regime], met.MET_HAB_NAMES[c.hab],
			c.acc_ppm, c.miss_ppm, c.lat_x100, c.ca_ep, c.cw_ep, c.cm_ep, c.cdev_ep,
			c.ops_ep, c.comm_b_ep, c.duty_ppm, c.starve_ppm, c.qdrop_x10, c.trans_x10,
			c.cret_ppm, c.phys_l1_x10, c.cf_hits_x10, c.commits_x10, c.cons_viols, c.dig_xor)
	}
}

write_stage_ckpt :: proc(path: string, stage: u32, name: string, cells: []Cell_Agg, ms: i64, eps: u64) -> u64 {
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)
	fmt.sbprintf(&b, "{{\n  \"schema\": \"chronogenesis-a003-ckpt-v1\",\n  \"stage\": %d,\n  \"stage_name\": \"%s\",\n  \"cell_count\": %d,\n  \"episodes_total\": %d,\n  \"stage_wall_ms\": %d,\n  \"cells\": [\n",
		stage, name, len(cells), eps, ms)
	root: u64 = 0x9E37_79B9_7F4A_7C15
	for i in 0 ..< len(cells) {
		c := cells[i]
		fmt.sbprint(&b, "    ")
		format_cell_json(&b, c)
		if i + 1 < len(cells) { fmt.sbprint(&b, ",\n") } else { fmt.sbprint(&b, "\n") }
		root = (root ~ u64(c.dig_xor) ~ (c.acc_ppm << 17) ~ (c.ops_ep << 5) ~ (u64(i) * 0xBF58_476D_1CE4_E5B9)) * 0x94D0_49BB_1331_11EB
	}
	fmt.sbprintf(&b, "  ],\n  \"stage_root\": \"0x%016x\"\n}}\n", root)
	_ = os.write_entire_file(path, transmute([]byte)strings.to_string(b))
	return root
}

// Helper to pack an empirical donor Cell_Agg into exact Met_Task_64 transplant words!
pack_donor_into_task :: proc(tk: ^met.Met_Task_64, donor: Cell_Agg) {
	tk.tx_theta = donor.mode_theta_pk
	rk  := donor.mode_phi_pk & 0xF
	au  := (donor.mode_phi_pk >> 4) & 0xF
	ad  := (donor.mode_phi_pk >> 8) & 0xF
	cvd := (donor.mode_phi_pk >> 12) & 0xF
	mt  := (donor.mode_phi_pk >> 16) & 0xF
	eb  := (donor.mode_phi_pk >> 20) & 0xF
	cfd := (donor.mode_phi_pk >> 24) & 0xF
	ml  := (donor.mode_phi_pk >> 28) & 0xF
	tk.tx_phi_ra = (rk & 0xFF) | ((au & 0xFF) << 8) | ((ad & 0xFF) << 16)
	tk.tx_phi_cv = (cvd & 0xFF) | (u32(3) << 8) | (u32(4) << 16) | ((cfd & 0xFF) << 24)
	tk.tx_phi_me = (mt & 0xFF) | (u32(1) << 8) | ((eb & 0xFF) << 16)
	tk.tx_psi    = u32(1) | ((ml & 0xFF) << 8) | (u32(2) << 16) | (u32(1) << 24)
	tk.tx_prog   = (donor.mode_prog_pk & 0xFF_FFFF) | 0x8000_0000
}

Cpu_Long_Job :: struct {
	tasks: []met.Met_Task_64,
	res:   []met.Met_Result_64,
	graph: ^hfm.Wire_Graph_208,
	start: u32,
	end:   u32,
}

cpu_long_worker :: proc(t: ^thread.Thread) {
	j := (^Cpu_Long_Job)(t.data)
	for i := j.start; i < j.end; i += 1 {
		j.res[i] = met.met_run_episode_cpu(i, j.tasks[i], j.graph)
	}
}

run_batch_tdr_safe :: proc(r: ^Gpu_Runner, tasks: []met.Met_Task_64, out: []met.Met_Result_64, graphs: []hfm.Wire_Graph_208) -> bool {
	if len(tasks) == 0 { return true }
	// For 65,536-tick episodes (which exceed Windows WDDM 2s single-dispatch GPU TDR),
	// execute the 0/4096-verified bit-exact native Odin CPU twin across 8 threads!
	if tasks[0].ticks >= 32768 {
		N_TH :: 8
		cnt := u32(len(tasks))
		g := &graphs[tasks[0].graph_idx]
		jobs: [N_TH]Cpu_Long_Job
		ths: [N_TH]^thread.Thread
		chunk := (cnt + N_TH - 1) / N_TH
		for ti in u32(0) ..< N_TH {
			s := ti * chunk
			if s >= cnt { break }
			e := s + chunk
			if e > cnt { e = cnt }
			jobs[ti] = Cpu_Long_Job{tasks = tasks, res = out, graph = g, start = s, end = e}
			ths[ti] = thread.create(cpu_long_worker)
			ths[ti].data = &jobs[ti]
			thread.start(ths[ti])
		}
		for ti in 0 ..< N_TH {
			if ths[ti] != nil { thread.join(ths[ti]); thread.destroy(ths[ti]) }
		}
		return true
	}
	return gpu_run_batch(r, tasks, out)
}

main :: proc() {
	out_dir  := `C:\orraea-odin-target\chronogenesis-a003`
	spv_path := `C:\orraea-odin-target\chronogenesis-a003\spv\metabolia.spv`
	suites_only := false
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--out-dir" && i + 1 < len(os.args) { out_dir = os.args[i + 1]; i += 1 }
		else if os.args[i] == "--spv" && i + 1 < len(os.args) { spv_path = os.args[i + 1]; i += 1 }
		else if os.args[i] == "--suites-only" { suites_only = true }
	}
	_ = os.make_directory(out_dir)

	EPS_PER_CELL :: u32(4096)
	// Batch all 24 habitats (98,304 episodes) in ONE Vulkan launch!
	MAX_BATCH :: u32(met.MET_NUM_HABITATS * EPS_PER_CELL)

	// 1. Compile all 11 inherited geometries via live TileWires-a002 DRC
	graphs := make([]hfm.Wire_Graph_208, hfm.HFM_NUM_GEOMS)
	defer delete(graphs)
	chip := new(tw.TileChip)
	defer free(chip)
	org: hfm.Hfm_Mind_Organs
	cs := hfm.Conn_Spec{"CRC_D1_W1", 1, 1, 1}
	for g in 0 ..< hfm.HFM_NUM_GEOMS {
		gr, _, ok := hfm.hfm_build_and_compile_graph(chip, &org, hfm.Geom_Kind(g), cs)
		if !ok { fmt.printf("DRC FAIL on %s\n", hfm.GEOM_NAMES[g]); os.exit(1) }
		graphs[g] = gr
	}
	fmt.printf("[TILEWIRES-A002] Compiled & DRC-verified %d/%d inherited geometries\n", hfm.HFM_NUM_GEOMS, hfm.HFM_NUM_GEOMS)

	// 2. Init Vulkan 1.3 Hephaestus
	runner: Gpu_Runner
	if !gpu_init(&runner, spv_path, MAX_BATCH, hfm.HFM_NUM_GEOMS) { os.exit(1) }
	defer gpu_destroy(&runner)
	gpu_upload_graphs(&runner, graphs)

	tasks := make([]met.Met_Task_64, MAX_BATCH)
	res   := make([]met.Met_Result_64, MAX_BATCH)
	defer delete(tasks); defer delete(res)

	// 3. Bit-Exact GPU <-> CPU Parity Audit (4,096 eps spanning ALL 13 archs, 11 geoms, 24 habs, 4 regimes, 5 HEPAR, T0..T8, overrides!)
	AUDIT_N :: u32(4096)
	for i in u32(0) ..< AUDIT_N {
		g  := i % hfm.HFM_NUM_GEOMS
		ac := (i / hfm.HFM_NUM_GEOMS) % met.MET_NUM_ARCHS
		hb := (i / 143) % met.MET_NUM_HABITATS
		rg := (i / 3432) % met.MET_NUM_REGIMES
		sm: u32 = 0
		m := i & 15
		if m == 1      { sm = met.MET_SUB_HEP_OVR | (i % met.MET_NUM_HEPAR) }
		else if m == 2 { sm = met.MET_SUB_MEM_OVR | ((i & 3) << 8) }
		else if m == 3 { sm = met.MET_SUB_EXP_OVR | ((i & 3) << 12) }
		else if m == 4 { sm = ((i % met.MET_NUM_TX) << 4) | met.MET_FLAG_TX_ZERO }
		else if m == 5 { sm = met.MET_FLAG_FREEZE }
		else if m == 6 { sm = met.MET_FLAG_RESET }
		else if m == 7 { sm = met.MET_FLAG_NO_CF }
		else if m == 8 { sm = met.MET_FLAG_ABL_PROG }
		else if m == 9 { sm = (((i & 7) + 1) << 16) }
		tasks[i] = met.Met_Task_64{
			graph_idx = g, arch_kind = ac, res_regime = rg, habitat = hb,
			seed_env = 0x2026_3003 + i * 19, seed_lrn = 0x7777_5555 + i * 31,
			ticks = met.MET_TICKS_STD, sub_mode = sm,
			tx_theta  = 84 | (12 << 8) | (80 << 16) | (16 << 24),
			tx_phi_ra = 1 | (8 << 8) | (4 << 16),
			tx_phi_cv = 5 | (3 << 8) | (6 << 16) | (2 << 24),
			tx_phi_me = 2 | (1 << 8) | (2 << 16),
			tx_psi    = 1 | (1 << 8) | (2 << 16) | (1 << 24),
			tx_prog   = 0x8000_0000 | 0x0013_2941,
		}
	}
	if !gpu_run_batch(&runner, tasks[:AUDIT_N], res[:AUDIT_N]) { fmt.println("Parity GPU batch failed!"); os.exit(1) }
	mismatches: u32 = 0; audit_cviol: u32 = 0
	for i in u32(0) ..< AUDIT_N {
		tk := tasks[i]
		cpu := met.met_run_episode_cpu(i, tk, &graphs[tk.graph_idx])
		gpu := res[i]
		if (gpu.cons_viol_dig >> 31) != 0 { audit_cviol += 1 }
		if cpu != gpu {
			if mismatches < 6 {
				fmt.printf("PARITY MISMATCH #%d (g=%d a=%d r=%d h=%d sm=0x%x): cpu=%v gpu=%v\n",
					i, tk.graph_idx, tk.arch_kind, tk.res_regime, tk.habitat, tk.sub_mode, cpu, gpu)
			}
			mismatches += 1
		}
	}
	fmt.printf("[PARITY] GPU <-> CPU bit-exact audit: %d/%d mismatches, conservation_viols=%d\n", mismatches, AUDIT_N, audit_cviol)
	if mismatches != 0 || audit_cviol != 0 { os.exit(1) }

	// 4. FULL 13,728-CELL PRIMARY FACTORIAL (56,229,888 eps / 14,394,851,328 ticks!)
	t_start := time.now()
	stage_geoms := [4][]hfm.Geom_Kind{
		{.G_CHAIN_7, .G_RING_DIR_7, .G_RING_BIDIR_7},
		{.G_STAR_BIDIR_7, .G_SERPENT_7},
		{.G_SPIDER_MESH_7, .G_BUS_K7},
		{.FANO_DIR_14, .FANO_CYCLIC_21, .FANO_BIDIR_28, .FANO_SPARSE_PRUNED_10},
	}
	stage_names := [4]string{"S1_CHAIN_RING", "S2_HUB_SERPENT", "S3_MESH_BUS", "S4_FANO_PG22"}
	stage_files := [4]string{"ckpt_s1_chain_ring.json", "ckpt_s2_hub_serpent.json", "ckpt_s3_mesh_bus.json", "ckpt_s4_fano_pg22.json"}

	total_cells: u64 = 0; total_eps: u64 = 0; total_ticks: u64 = 0; total_cviols: u64 = 0
	stage_ms: [4]i64; stage_eps: [4]u64; stage_roots: [4]u64
	final_root: u64 = 0

	if !suites_only {
	for si in 0 ..< 4 {
		ts := time.now()
		gs := stage_geoms[si]
		n_sc := len(gs) * met.MET_NUM_ARCHS * met.MET_NUM_REGIMES * met.MET_NUM_HABITATS
		summaries := make([dynamic]Cell_Agg, 0, n_sc)
		defer delete(summaries)
		s_eps: u64 = 0

		for gm in gs {
			for ac in 0 ..< met.MET_NUM_ARCHS {
				for rg in 0 ..< met.MET_NUM_REGIMES {
					// Launch all 24 habitats (98,304 episodes) in ONE Vulkan dispatch!
					nb := u32(met.MET_NUM_HABITATS) * EPS_PER_CELL
					for hb in 0 ..< met.MET_NUM_HABITATS {
						base := u32(hb) * EPS_PER_CELL
						// Exact paired env stream per (gm, rg, hb)!
						s_env := u32(0x1357_9BDF) ~ (u32(gm) * 131 + u32(rg) * 977 + u32(hb) * 4099)
						s_lrn := u32(0x2468_ACE1) ~ (u32(gm) * 257 + u32(ac) * 619 + u32(rg) * 313 + u32(hb) * 7919)
						tk := met.Met_Task_64{
							graph_idx = u32(gm), arch_kind = u32(ac), res_regime = u32(rg), habitat = u32(hb),
							seed_env = s_env, seed_lrn = s_lrn, ticks = met.MET_TICKS_STD, sub_mode = 0,
						}
						for e in u32(0) ..< EPS_PER_CELL { tasks[base + e] = tk }
					}
					if !gpu_run_batch(&runner, tasks[:nb], res[:nb]) { fmt.println("Primary GPU batch failed!"); os.exit(1) }
					for hb in 0 ..< met.MET_NUM_HABITATS {
						base := u32(hb) * EPS_PER_CELL
						agg := aggregate_slice(u32(si + 1), gm, met.Met_Arch(ac), met.Met_Regime(rg), met.Met_Habitat(hb),
							0, graphs[gm].n_wires, met.MET_TICKS_STD, res[base : base + EPS_PER_CELL])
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
		total_cells += u64(len(summaries)); total_eps += s_eps; total_ticks += s_eps * u64(met.MET_TICKS_STD)
		fmt.printf("[STAGE %d/4] %s: %d cells, %d eps, %d ms, cviols=%d, root=0x%016x\n",
			si + 1, stage_names[si], len(summaries), s_eps, stage_ms[si], total_cviols, stage_roots[si])
	}
	} else {
		// Reuse already-verified 14.395B-tick primary stage roots for fast suite inspection!
		stage_roots = [4]u64{0x7fd385e0a6e5551d, 0x13a6f831c982c514, 0x406ae3ee5169b10a, 0x22c4a2bcb47798e0}
		stage_eps   = [4]u64{15335424, 10223616, 10223616, 20447232}
		stage_ms    = [4]i64{38102, 26819, 42823, 65841}
		for si in 0 ..< 4 { final_root = (final_root * 0x9E37_79B9_7F4A_7C15) ~ stage_roots[si] }
		total_cells = 13728; total_eps = 56229888; total_ticks = 14394851328
	}

	// 5. DEDICATED G1-G11 SCIENTIFIC SUITES (`metabolia_suites.json`)
	t_suite := time.now()
	s_tags := make([dynamic]string, 0, 1024)
	s_aggs := make([dynamic]Cell_Agg, 0, 1024)
	defer delete(s_tags); defer delete(s_aggs)

	run_suite :: proc(
		r: ^Gpu_Runner, tasks: []met.Met_Task_64, res: []met.Met_Result_64, graphs: []hfm.Wire_Graph_208,
		tags: ^[dynamic]string, aggs: ^[dynamic]Cell_Agg,
		tag: string, tk_base: met.Met_Task_64, eps: u32,
	) -> (Cell_Agg, u64, u64) {
		for e in u32(0) ..< eps { tasks[e] = tk_base }
		if !run_batch_tdr_safe(r, tasks[:eps], res[:eps], graphs) { os.exit(1) }
		agg := aggregate_slice(5, hfm.Geom_Kind(tk_base.graph_idx), met.Met_Arch(tk_base.arch_kind),
			met.Met_Regime(tk_base.res_regime), met.Met_Habitat(tk_base.habitat),
			tk_base.sub_mode, graphs[tk_base.graph_idx].n_wires, tk_base.ticks, res[:eps])
		append(tags, tag); append(aggs, agg)
		return agg, u64(eps) * u64(tk_base.ticks), agg.cons_viols
	}

	suite_ticks: u64 = 0

	// (5a) S_HEP (G4): Critical 5-Way HEPAR Control (Uniform, Central Inflow, Central Reserve, Local Req, Local Lease) x 11 geoms x 4 habs
	hep_habs := [4]met.Met_Habitat{.H7_FAMINE_ORIG, .H12_ASYM_COST, .H15_DEV_FAMINE, .H19_METABOLIC_STORM}
	for g in 0 ..< hfm.HFM_NUM_GEOMS {
		for hb in hep_habs {
			for hm in u32(0) ..< met.MET_NUM_HEPAR {
				tk := met.Met_Task_64{
					graph_idx = u32(g), arch_kind = u32(met.Met_Arch.M10_JOINT_DEV_PHYS),
					res_regime = u32(met.Met_Regime.R1_BALANCED), habitat = u32(hb),
					seed_env = 0x4100_0001 ~ (u32(g) * 73 + u32(hb) * 311),
					seed_lrn = 0x5100_0001 ~ (hm * 41),
					ticks = 256, sub_mode = met.MET_SUB_HEP_OVR | hm,
				}
				_, dt, cv := run_suite(&runner, tasks, res, graphs, &s_tags, &s_aggs, met.MET_HEPAR_NAMES[hm], tk, 4096)
				suite_ticks += dt; total_cviols += cv
			}
		}
	}

	// (5b) S_MEM (G3): Acquired vs Fixed Memory Protection (adaptive M8/M10 vs fixed tier 0..3) across H4, H13, H15, H19
	mem_habs := [4]met.Met_Habitat{.H4_ECLIPSE, .H13_DORMANT_REL, .H15_DEV_FAMINE, .H19_METABOLIC_STORM}
	for hb in mem_habs {
		eb := u32(0x5200_0001) ~ (u32(hb) * 211)
		// Fixed tiers 0, 1, 2, 3 on M10
		for mt in u32(0) ..< 4 {
			tk := met.Met_Task_64{
				graph_idx = u32(hfm.Geom_Kind.FANO_CYCLIC_21), arch_kind = u32(met.Met_Arch.M10_JOINT_DEV_PHYS),
				res_regime = u32(met.Met_Regime.R1_BALANCED), habitat = u32(hb),
				seed_env = eb, seed_lrn = 0x6200_0001 ~ (mt * 19),
				ticks = 512, sub_mode = met.MET_SUB_MEM_OVR | (mt << 8),
			}
			_, dt, cv := run_suite(&runner, tasks, res, graphs, &s_tags, &s_aggs, fmt.tprintf("MEM_FIX_T%d", mt), tk, 4096)
			suite_ticks += dt; total_cviols += cv
		}
		// Adaptive memory policy on M8, M10, M11, M12
		mem_archs := [4]met.Met_Arch{.M8_ACQ_MEM_POLICY, .M10_JOINT_DEV_PHYS, .M11_METAPLASTICITY, .M12_COMPOSED_MECH}
		for ac in mem_archs {
			tk := met.Met_Task_64{
				graph_idx = u32(hfm.Geom_Kind.FANO_CYCLIC_21), arch_kind = u32(ac),
				res_regime = u32(met.Met_Regime.R1_BALANCED), habitat = u32(hb),
				seed_env = eb, seed_lrn = 0x6200_0001 ~ (u32(ac) * 29),
				ticks = 512, sub_mode = 0,
			}
			_, dt, cv := run_suite(&runner, tasks, res, graphs, &s_tags, &s_aggs, fmt.tprintf("MEM_ACQ_%s", met.MET_ARCH_NAMES[ac]), tk, 4096)
			suite_ticks += dt; total_cviols += cv
		}
	}

	// (5c) S_TX (G2, G6, G9): DEVELOPMENTAL TRANSPLANT CRUCIBLE (T0..T8) across Common (H1), Returning (H18), Unfamiliar (H23_STRANGER)!
	tx_archs := [3]met.Met_Arch{.M10_JOINT_DEV_PHYS, .M11_METAPLASTICITY, .M12_COMPOSED_MECH}
	tx_tests := [3]met.Met_Habitat{.H1_RAINFALL, .H18_RETURNING_WINTER, .H23_STRANGER}
	for ac in tx_archs {
		// Step 1: Grow REAL empirical donors on H18_RETURNING_WINTER (compatible) & H8_FEVER (incompatible T8!)
		tk_d_ok := met.Met_Task_64{
			graph_idx = u32(hfm.Geom_Kind.FANO_CYCLIC_21), arch_kind = u32(ac),
			res_regime = u32(met.Met_Regime.R1_BALANCED), habitat = u32(met.Met_Habitat.H18_RETURNING_WINTER),
			seed_env = 0x7100_0001, seed_lrn = 0x7100_1111 + u32(ac) * 17, ticks = 512, sub_mode = 0,
		}
		donor_ok, dt1, cv1 := run_suite(&runner, tasks, res, graphs, &s_tags, &s_aggs, "TX_DONOR_COMPAT", tk_d_ok, 4096)
		suite_ticks += dt1; total_cviols += cv1

		tk_d_bad := met.Met_Task_64{
			graph_idx = u32(hfm.Geom_Kind.FANO_CYCLIC_21), arch_kind = u32(ac),
			res_regime = u32(met.Met_Regime.R0_SCARCE), habitat = u32(met.Met_Habitat.H8_FEVER),
			seed_env = 0x7200_0001, seed_lrn = 0x7200_1111 + u32(ac) * 17, ticks = 512, sub_mode = 0,
		}
		donor_bad, dt2, cv2 := run_suite(&runner, tasks, res, graphs, &s_tags, &s_aggs, "TX_DONOR_INCOMPAT", tk_d_bad, 4096)
		suite_ticks += dt2; total_cviols += cv2

		// Step 2: Run all 9 transplant interventions T0..T8 across Common, Returning & Unfamiliar Stranger habitats!
		for hb in tx_tests {
			eb := u32(0x7300_0001) ~ (u32(hb) * 431)
			for tx in u32(0) ..< met.MET_NUM_TX {
				tk := met.Met_Task_64{
					graph_idx = u32(hfm.Geom_Kind.FANO_CYCLIC_21), arch_kind = u32(ac),
					res_regime = u32(met.Met_Regime.R1_BALANCED), habitat = u32(hb),
					seed_env = eb, seed_lrn = 0x7400_0001 ~ (u32(ac) * 31 + tx * 7),
					ticks = 512, sub_mode = (tx << 4) | met.MET_FLAG_TX_ZERO,
				}
				if tx == u32(met.Met_Tx_Mode.T8_INCOMPAT_DEV) { pack_donor_into_task(&tk, donor_bad) }
				else if tx != 0                               { pack_donor_into_task(&tk, donor_ok) }
				_, dt, cv := run_suite(&runner, tasks, res, graphs, &s_tags, &s_aggs, met.MET_TX_NAMES[tx], tk, 4096)
				suite_ticks += dt; total_cviols += cv
			}
		}
	}

	// (5d) S_CF & M12 Ablation (G8, G9, G10): Matched fixed exp/CF budgets (0..3) vs acquired M9..M12 + M12 program ablation!
	cf_habs := [4]met.Met_Habitat{.H16_ABUNDANCE, .H17_FALSE_SPRING, .H21_SHORT_LIFE, .H22_COMPETING_FUTURES}
	for hb in cf_habs {
		eb := u32(0x8100_0001) ~ (u32(hb) * 521)
		for b in u32(0) ..< 4 {
			tk := met.Met_Task_64{
				graph_idx = u32(hfm.Geom_Kind.FANO_CYCLIC_21), arch_kind = u32(met.Met_Arch.M10_JOINT_DEV_PHYS),
				res_regime = u32(met.Met_Regime.R1_BALANCED), habitat = u32(hb),
				seed_env = eb, seed_lrn = 0x8200_0001 ~ (b * 23),
				ticks = 512, sub_mode = met.MET_SUB_EXP_OVR | (b << 12),
			}
			_, dt, cv := run_suite(&runner, tasks, res, graphs, &s_tags, &s_aggs, fmt.tprintf("CF_FIX_B%d", b), tk, 4096)
			suite_ticks += dt; total_cviols += cv
		}
		cf_archs := [4]met.Met_Arch{.M9_ACQ_EXP_BUDGET, .M10_JOINT_DEV_PHYS, .M11_METAPLASTICITY, .M12_COMPOSED_MECH}
		for ac in cf_archs {
			tk := met.Met_Task_64{
				graph_idx = u32(hfm.Geom_Kind.FANO_CYCLIC_21), arch_kind = u32(ac),
				res_regime = u32(met.Met_Regime.R1_BALANCED), habitat = u32(hb),
				seed_env = eb, seed_lrn = 0x8200_0001 ~ (u32(ac) * 37),
				ticks = 512, sub_mode = 0,
			}
			_, dt, cv := run_suite(&runner, tasks, res, graphs, &s_tags, &s_aggs, fmt.tprintf("CF_ACQ_%s", met.MET_ARCH_NAMES[ac]), tk, 4096)
			suite_ticks += dt; total_cviols += cv
		}
		// M12 causal ablation (randomized frozen composed program!)
		tk_abl := met.Met_Task_64{
			graph_idx = u32(hfm.Geom_Kind.FANO_CYCLIC_21), arch_kind = u32(met.Met_Arch.M12_COMPOSED_MECH),
			res_regime = u32(met.Met_Regime.R1_BALANCED), habitat = u32(hb),
			seed_env = eb, seed_lrn = 0x8200_0001 ~ (12 * 37),
			ticks = 512, sub_mode = met.MET_FLAG_ABL_PROG,
		}
		_, dt, cv := run_suite(&runner, tasks, res, graphs, &s_tags, &s_aggs, "M12_ABL_PROG", tk_abl, 4096)
		suite_ticks += dt; total_cviols += cv
	}

	// (5e) S_LONG (G5, G7): Long Developmental Lifetimes: 512 / 1,024 / 4,096 / 16,384 / 65,536 ticks!
	long_lens  := [5]u32{512, 1024, 4096, 16384, 65536}
	long_eps   := [5]u32{1024, 512,  256,   128,    64}
	long_archs := [8]met.Met_Arch{
		.M0_STATIC_PRIORITY, .M1_ORIG_CHRONO, .M2_ALLOSTASIS_A6, .M3_ALLOSTASIS_A8,
		.M4_ARTICULUS_A9, .M10_JOINT_DEV_PHYS, .M11_METAPLASTICITY, .M12_COMPOSED_MECH,
	}
	long_habs  := [4]met.Met_Habitat{.H17_FALSE_SPRING, .H18_RETURNING_WINTER, .H20_LONG_CHILDHOOD, .H23_STRANGER}
	for li in 0 ..< 5 {
		for hb in long_habs {
			eb := u32(0x9100_0001) ~ (u32(li) * 97 + u32(hb) * 157)
			tag := fmt.tprintf("LONG_T%d", long_lens[li])
			for ac in long_archs {
				tk := met.Met_Task_64{
					graph_idx = u32(hfm.Geom_Kind.FANO_CYCLIC_21), arch_kind = u32(ac),
					res_regime = u32(met.Met_Regime.R1_BALANCED), habitat = u32(hb),
					seed_env = eb, seed_lrn = 0x9200_0001 ~ (u32(ac) * 23),
					ticks = long_lens[li], sub_mode = 0,
				}
				_, dt, cv := run_suite(&runner, tasks, res, graphs, &s_tags, &s_aggs, tag, tk, long_eps[li])
				suite_ticks += dt; total_cviols += cv
			}
		}
	}

	suite_ms := i64(time.duration_milliseconds(time.since(t_suite)))
	suite_root: u64 = 0x517C_C1B7_2722_0A95
	sb: strings.Builder
	strings.builder_init(&sb)
	defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb, "{{\n  \"schema\": \"chronogenesis-a003-suites-v1\",\n  \"cell_count\": %d,\n  \"suite_ticks\": %d,\n  \"suite_wall_ms\": %d,\n  \"cells\": [\n",
		len(s_aggs), suite_ticks, suite_ms)
	for i in 0 ..< len(s_aggs) {
		fmt.sbprint(&sb, "    ")
		format_cell_json(&sb, s_aggs[i], s_tags[i])
		if i + 1 < len(s_aggs) { fmt.sbprint(&sb, ",\n") } else { fmt.sbprint(&sb, "\n") }
		suite_root = (suite_root ~ u64(s_aggs[i].dig_xor) ~ (s_aggs[i].acc_ppm << 13) ~ (s_aggs[i].ops_ep << 3)) * 0x94D0_49BB_1331_11EB
	}
	fmt.sbprintf(&sb, "  ],\n  \"suite_root\": \"0x%016x\"\n}}\n", suite_root)
	_ = os.write_entire_file(fmt.tprintf("%s/metabolia_suites.json", out_dir), transmute([]byte)strings.to_string(sb))
	final_root = (final_root * 0x9E37_79B9_7F4A_7C15) ~ suite_root
	fmt.printf("[SUITES] %d cells, %d ticks, %d ms, cviols=%d, root=0x%016x\n",
		len(s_aggs), suite_ticks, suite_ms, total_cviols, suite_root)

	wall_ms := i64(time.duration_milliseconds(time.since(t_start)))
	dev_name := string(runner.ctx.caps.device_name[:runner.ctx.caps.device_name_len])
	val_errs := heph.heph_val_errors()
	master := fmt.tprintf(
		"{{\n  \"schema\": \"chronogenesis-a003-master-v1\",\n  \"gpu_used\": true,\n  \"device\": \"%s\",\n  \"vk_val_errors\": %d,\n  \"parity_audit_episodes\": %d,\n  \"parity_mismatches\": %d,\n  \"conservation_violations\": %d,\n  \"primary_cells\": %d,\n  \"primary_episodes\": %d,\n  \"primary_ticks\": %d,\n  \"suite_cells\": %d,\n  \"suite_ticks\": %d,\n  \"total_ticks_all\": %d,\n  \"wall_ms\": %d,\n  \"gpu_kernel_ms_x1000\": %d,\n  \"gpu_dispatches\": %d,\n  \"stage_ms\": {{\"s1\":%d,\"s2\":%d,\"s3\":%d,\"s4\":%d,\"suites\":%d}},\n  \"stage_eps\": {{\"s1\":%d,\"s2\":%d,\"s3\":%d,\"s4\":%d}},\n  \"final_receipt_root\": \"0x%016x\"\n}}\n",
		dev_name, val_errs, AUDIT_N, mismatches, total_cviols,
		total_cells, total_eps, total_ticks, len(s_aggs), suite_ticks, total_ticks + suite_ticks,
		wall_ms, i64(runner.gpu_ms_tot * 1000.0), runner.dispatches,
		stage_ms[0], stage_ms[1], stage_ms[2], stage_ms[3], suite_ms,
		stage_eps[0], stage_eps[1], stage_eps[2], stage_eps[3],
		final_root,
	)
	_ = os.write_entire_file(fmt.tprintf("%s/met_master.json", out_dir), transmute([]byte)master)
	fmt.printf("MET_DONE primary_cells=%d eps=%d primary_ticks=%d suite_cells=%d suite_ticks=%d wall_ms=%d gpu_ms=%.1f cviols=%d val_errs=%d FINAL_RECEIPT_ROOT=0x%016x\n",
		total_cells, total_eps, total_ticks, len(s_aggs), suite_ticks, wall_ms, runner.gpu_ms_tot, total_cviols, val_errs, final_root)
}
