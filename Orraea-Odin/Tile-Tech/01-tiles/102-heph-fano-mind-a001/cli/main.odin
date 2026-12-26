package main

// ============================================================================
// HEPH-FANO-MIND-A001 · Large Staged Hephaestus Vulkan 1.3 Geometry -> Fano Factorial
//
// Strictly inherits frozen `hephaestus/src` (Vulkan 1.3 runtime), `tilewires/src`,
// and `tilewires-a002/src`. Zero floats in computation.
//
// 4 Checkpointed Stages:
//   Stage 1 (ckpt_s1_chain_ring.json):  G_CHAIN_7, G_RING_DIR_7, G_RING_BIDIR_7
//   Stage 2 (ckpt_s2_hub_serpent.json): G_STAR_BIDIR_7, G_SERPENT_7
//   Stage 3 (ckpt_s3_mesh_dense.json):  G_SPIDER_MESH_7, G_BUS_K7
//   Stage 4 (ckpt_s4_fano_factorial.json): FANO_DIR_14, FANO_CYCLIC_21,
//                                          FANO_BIDIR_28, FANO_SPARSE_PRUNED_10
//     x 5 Latent/Hidden/Masked states x 8 Connection specs x 6 Habitats
//     + Stage 4B Live TileWires-a002 Ablations + GPU<->CPU Bit-Exact Parity Audit!
// ============================================================================

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import heph "../../hephaestus/src"
import tw   "../../tilewires/src"
import tw2  "../../tilewires-a002/src"
import hfm  "../src"

// 4 core connection configs for Stages 1..3
STAGE13_CONNS := [4]hfm.Conn_Spec{
	{"CRC_D1_W1", 1, 1, 1},
	{"3VC_D1_W2", 2, 1, 2},
	{"CRD_D2_W1", 3, 2, 1},
	{"TUB_D1_W1", 4, 1, 1},
}

// 8 full connection factorial configs for Stage 4 (Fano Factorial: 4 wire kinds x 2 timing/width profiles!)
STAGE4_FANO_CONNS := [8]hfm.Conn_Spec{
	{"CRC_D1_W1", 1, 1, 1},
	{"CRC_D2_W2", 1, 2, 2},
	{"3VC_D1_W1", 2, 1, 1},
	{"3VC_D2_W2", 2, 2, 2},
	{"CRD_D1_W1", 3, 1, 1},
	{"CRD_D3_W2", 3, 3, 2},
	{"TUB_D1_W1", 4, 1, 1},
	{"TUB_D2_W2", 4, 2, 2},
}

Gpu_Runner :: struct {
	ctx:         ^heph.Heph_Vk_Ctx,
	pipe:        heph.Heph_Pipeline,
	has_gpu:     bool,
	max_batch:   u32,
	// Reusable host + device buffers (zero per-dispatch churn!)
	stg_tasks:   heph.Heph_Buffer,
	dev_tasks:   heph.Heph_Buffer,
	stg_graphs:  heph.Heph_Buffer,
	dev_graphs:  heph.Heph_Buffer,
	dev_res:     heph.Heph_Buffer,
	stg_res:     heph.Heph_Buffer,
	gpu_ms_tot:  f64,
	dispatches:  u64,
}

gpu_runner_init :: proc(r: ^Gpu_Runner, spv_path: string, max_batch: u32, max_graphs: u32) -> bool {
	r.max_batch = max_batch
	ctx, err := heph.heph_vk_init(true)
	if err != .None {
		fmt.printf("[HEPHAESTUS] Vulkan init fallback to CPU: %v\n", err)
		return false
	}
	pipe, perr := heph.heph_pipe_load(ctx, spv_path)
	if perr != .None {
		fmt.printf("[HEPHAESTUS] Pipeline load failed (%v) -> fallback CPU\n", perr)
		heph.heph_vk_destroy(ctx)
		return false
	}
	task_b  := u64(max_batch) * size_of(hfm.Task_Spec_32)
	graph_b := u64(max_graphs) * size_of(hfm.Wire_Graph_208)
	res_b   := u64(max_batch) * size_of(hfm.Cell_Result_32)

	e0, e1, e2, e3, e4, e5: heph.Heph_Error
	r.stg_tasks,  e0 = heph.heph_buf_create(ctx, task_b,  false)
	r.dev_tasks,  e1 = heph.heph_buf_create(ctx, task_b,  true)
	r.stg_graphs, e2 = heph.heph_buf_create(ctx, graph_b, false)
	r.dev_graphs, e3 = heph.heph_buf_create(ctx, graph_b, true)
	r.dev_res,    e4 = heph.heph_buf_create(ctx, res_b,   true)
	r.stg_res,    e5 = heph.heph_buf_create(ctx, res_b,   false)
	if e0 != .None || e1 != .None || e2 != .None || e3 != .None || e4 != .None || e5 != .None {
		fmt.println("[HEPHAESTUS] Buffer alloc failed -> fallback CPU")
		heph.heph_pipe_destroy(ctx, &pipe)
		heph.heph_vk_destroy(ctx)
		return false
	}
	r.ctx = ctx
	r.pipe = pipe
	r.has_gpu = true
	dev_name := string(ctx.caps.device_name[:ctx.caps.device_name_len])
	fmt.printf("[HEPHAESTUS] Vulkan 1.3 LIVE: %s (discrete=%v, VRAM=%d MiB, wg_max=%d, val=%v)\n",
		dev_name, ctx.caps.is_discrete, ctx.caps.device_local_bytes >> 20, ctx.caps.max_wg_invocations, ctx.caps.validation_enabled)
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
	if !r.has_gpu || len(graphs) == 0 { return }
	sz := u64(len(graphs)) * size_of(hfm.Wire_Graph_208)
	mem.copy(r.stg_graphs.mapped, &graphs[0], int(sz))
	_ = heph.heph_copy_buf(r.ctx, &r.stg_graphs, &r.dev_graphs, sz)
}

run_tasks :: proc(r: ^Gpu_Runner, tasks: []hfm.Task_Spec_32, graphs: []hfm.Wire_Graph_208, out: []hfm.Cell_Result_32) {
	n := u32(len(tasks))
	if n == 0 { return }
	if !r.has_gpu {
		hfm.hfm_run_batch_cpu(tasks, graphs, out)
		return
	}
	tsz := u64(n) * size_of(hfm.Task_Spec_32)
	rsz := u64(n) * size_of(hfm.Cell_Result_32)
	mem.copy(r.stg_tasks.mapped, &tasks[0], int(tsz))
	_ = heph.heph_copy_buf(r.ctx, &r.stg_tasks, &r.dev_tasks, tsz)
	groups := (n + hfm.HFM_WG_SIZE - 1) / hfm.HFM_WG_SIZE
	pc := heph.Push_Params{n = n}
	ms, err := heph.heph_dispatch_timed(r.ctx, &r.pipe, &r.dev_tasks, &r.dev_graphs, &r.dev_res, pc, groups)
	if err != .None {
		fmt.eprintf("[HEPHAESTUS] Dispatch error %v -> CPU fallback\n", err)
		hfm.hfm_run_batch_cpu(tasks, graphs, out)
		return
	}
	_ = heph.heph_copy_buf(r.ctx, &r.dev_res, &r.stg_res, rsz)
	mem.copy(&out[0], r.stg_res.mapped, int(rsz))
	r.gpu_ms_tot += ms
	r.dispatches += 1
}

write_stage_checkpoint :: proc(path: string, stage: u32, stage_name: string, cells: []hfm.Cell_Summary, wall_ms: i64, episodes_tot: u64) {
	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprint(&b, "{\n")
	fmt.sbprintf(&b, "  \"schema\": \"heph-fano-mind-ckpt-v1\",\n  \"stage\": %d,\n  \"stage_name\": \"%s\",\n  \"cell_count\": %d,\n  \"episodes_total\": %d,\n  \"stage_wall_ms\": %d,\n  \"cells\": [\n",
		stage, stage_name, len(cells), episodes_tot, wall_ms)
	for c, i in cells {
		if i > 0 { fmt.sbprint(&b, ",\n") }
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b, "\"geom\":\"%s\",\"latent\":\"%s\",\"conn\":\"%s\",\"wk\":%d,\"d\":%d,\"w\":%d,\"hab\":\"%s\",\"wires\":%d,\"anat_b\":%d,\"org_b\":%d,\"eps\":%d,\"acc_ppm\":%d,\"ret_ppm\":%d,\"abs_ppm\":%d,\"msgs_ep\":%d,\"rep_ep\":%d,\"drc\":%v,\"dig\":\"0x%08x\"",
			hfm.GEOM_NAMES[c.geom], hfm.LATENT_NAMES[c.latent], c.conn_name, c.wire_kind, c.delay, c.width,
			hfm.HABITAT_NAMES[c.habitat], c.n_wires, c.anatomy_bytes, c.organ_bytes, c.episodes,
			c.acc_ppm, c.ret_ppm, c.abstain_ppm, c.msgs_per_ep, c.repairs_per_ep, c.drc_ok, c.digest_xor)
		fmt.sbprint(&b, "}")
	}
	fmt.sbprint(&b, "\n  ]\n}\n")
	if err := os.write_entire_file(path, transmute([]u8)strings.to_string(b)); err != nil {
		fmt.eprintf("checkpoint write failed (%s): %v\n", path, err)
		os.exit(1)
	}
}

run_stage :: proc(
	r: ^Gpu_Runner,
	chip: ^tw.TileChip,
	org: ^hfm.Hfm_Mind_Organs,
	stage: u32,
	stage_name: string,
	geoms: []hfm.Geom_Kind,
	conns: []hfm.Conn_Spec,
	seeds_per_cell: u32,
	ckpt_path: string,
	tasks_buf: []hfm.Task_Spec_32,
	res_buf: []hfm.Cell_Result_32,
	all_cells: ^[dynamic]hfm.Cell_Summary,
) -> (stage_eps: u64, stage_ms: i64) {
	t0 := time.now()
	fmt.printf("\n==================== STAGE %d: %s (%d geoms x %d latents x %d conns x %d habs x %d seeds) ====================\n",
		stage, stage_name, len(geoms), hfm.HFM_NUM_LATENTS, len(conns), hfm.HFM_NUM_HABITATS, seeds_per_cell)

	// Compile all (geom x conn) graphs via LIVE TileWires-a002 DRC!
	graphs := make([dynamic]hfm.Wire_Graph_208, 0, len(geoms) * len(conns)); defer delete(graphs)
	drc_flags := make([dynamic]bool, 0, len(geoms) * len(conns)); defer delete(drc_flags)
	for g in geoms {
		for cn in conns {
			wg, _, ok := hfm.hfm_build_and_compile_graph(chip, org, g, cn)
			append(&graphs, wg)
			append(&drc_flags, ok)
		}
	}
	gpu_upload_graphs(r, graphs[:])

	stage_cells := make([dynamic]hfm.Cell_Summary, 0, len(geoms) * len(conns) * hfm.HFM_NUM_LATENTS * hfm.HFM_NUM_HABITATS)
	defer delete(stage_cells)

	// Batch multiple cells per GPU dispatch up to `r.max_batch` for peak Hephaestus occupancy!
	Pending_Cell :: struct {
		geom: hfm.Geom_Kind, latent: hfm.Latent_Kind, conn: hfm.Conn_Spec,
		hab: hfm.Habitat_Kind, n_wires: u32, drc_ok: bool, start: u32, count: u32,
	}
	pending := make([dynamic]Pending_Cell, 0, 64); defer delete(pending)
	cur_n: u32 = 0

	flush_batch := proc(
		r: ^Gpu_Runner, graphs: []hfm.Wire_Graph_208,
		tasks_buf: []hfm.Task_Spec_32, res_buf: []hfm.Cell_Result_32,
		pending: ^[dynamic]Pending_Cell, cur_n: ^u32, stage: u32,
		stage_cells: ^[dynamic]hfm.Cell_Summary, all_cells: ^[dynamic]hfm.Cell_Summary,
	) {
		if cur_n^ == 0 { return }
		run_tasks(r, tasks_buf[:cur_n^], graphs, res_buf[:cur_n^])
		for pc in pending {
			sum_ca, sum_ea, sum_cr, sum_er, sum_m, sum_rep, sum_ab: u64
			dx: u32 = 0
			for k in pc.start ..< (pc.start + pc.count) {
				rv := res_buf[k]
				sum_ca  += u64(rv.correct_all)
				sum_ea  += u64(rv.eval_all)
				sum_cr  += u64(rv.correct_ret_a)
				sum_er  += u64(rv.eval_ret_a)
				sum_m   += u64(rv.msgs_sent)
				sum_rep += u64(rv.crc_or_rep)
				sum_ab  += u64(rv.abstains)
				dx      ~= rv.state_digest
			}
			acc_ppm := (sum_ca * 1_000_000) / sum_ea if sum_ea > 0 else 0
			ret_ppm := (sum_cr * 1_000_000) / sum_er if sum_er > 0 else 0
			abs_ppm := (sum_ab * 1_000_000) / sum_ea if sum_ea > 0 else 0
			cs := hfm.Cell_Summary{
				stage          = stage,
				geom           = pc.geom,
				latent         = pc.latent,
				conn_name      = pc.conn.name,
				wire_kind      = pc.conn.wire_kind,
				delay          = pc.conn.delay,
				width          = pc.conn.width,
				habitat        = pc.hab,
				n_wires        = pc.n_wires,
				anatomy_bytes  = size_of(tw2.Tw2_Anatomy),
				organ_bytes    = hfm.hfm_organ_bytes_total(pc.latent),
				episodes       = pc.count,
				acc_ppm        = acc_ppm,
				ret_ppm        = ret_ppm,
				abstain_ppm    = abs_ppm,
				msgs_per_ep    = sum_m / u64(pc.count),
				repairs_per_ep = sum_rep / u64(pc.count),
				digest_xor     = dx,
				drc_ok         = pc.drc_ok,
			}
			append(stage_cells, cs)
			append(all_cells, cs)
		}
		clear(pending)
		cur_n^ = 0
	}

	g_idx: u32 = 0
	for g in geoms {
		for cn in conns {
			wg := graphs[g_idx]
			dok := drc_flags[g_idx]
			for li in 0 ..< hfm.HFM_NUM_LATENTS {
				lm := hfm.Latent_Kind(li)
				for hi in 0 ..< hfm.HFM_NUM_HABITATS {
					hb := hfm.Habitat_Kind(hi)
					if cur_n + seeds_per_cell > r.max_batch {
						flush_batch(r, graphs[:], tasks_buf, res_buf, &pending, &cur_n, stage, &stage_cells, all_cells)
					}
					start := cur_n
					cf := cn.wire_kind | (cn.delay << 8) | (cn.width << 16)
					seed_base := u32(stage * 1_000_003 + g_idx * 4099 + u32(li) * 257 + u32(hi) * 17)
					for s in u32(0) ..< seeds_per_cell {
						tasks_buf[cur_n] = hfm.Task_Spec_32{
							graph_idx   = g_idx,
							latent_kind = u32(lm),
							habitat     = u32(hb),
							seed        = seed_base ~ (s * 2654435761),
							conn_flags  = cf,
							ticks       = hfm.HFM_TICKS,
						}
						cur_n += 1
					}
					append(&pending, Pending_Cell{g, lm, cn, hb, wg.n_wires, dok, start, seeds_per_cell})
					stage_eps += u64(seeds_per_cell)
				}
			}
			g_idx += 1
		}
	}
	flush_batch(r, graphs[:], tasks_buf, res_buf, &pending, &cur_n, stage, &stage_cells, all_cells)

	stage_ms = i64(time.duration_milliseconds(time.since(t0)))
	write_stage_checkpoint(ckpt_path, stage, stage_name, stage_cells[:], stage_ms, stage_eps)
	fmt.printf("[CHECKPOINT] %s written: %d cells, %d episodes in %d ms\n", ckpt_path, len(stage_cells), stage_eps, stage_ms)
	return stage_eps, stage_ms
}

main :: proc() {
	out_dir := `C:\orraea-odin-target\heph-fano-mind-a001`
	spv_path := `C:\orraea-odin-target\heph-fano-mind-a001\spv\fano_mind_factorial.spv`
	seeds_s13: u32 = 16384
	seeds_s4:  u32 = 65536
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--out-dir" && i + 1 < len(os.args) { out_dir = os.args[i + 1]; i += 1 }
		else if os.args[i] == "--spv" && i + 1 < len(os.args) { spv_path = os.args[i + 1]; i += 1 }
		else if os.args[i] == "--seeds-s13" && i + 1 < len(os.args) {
			// simple parse
			v: u32 = 0
			for ch in os.args[i + 1] { if ch >= '0' && ch <= '9' { v = v * 10 + u32(ch - '0') } }
			if v > 0 { seeds_s13 = v }
			i += 1
		} else if os.args[i] == "--seeds-s4" && i + 1 < len(os.args) {
			v: u32 = 0
			for ch in os.args[i + 1] { if ch >= '0' && ch <= '9' { v = v * 10 + u32(ch - '0') } }
			if v > 0 { seeds_s4 = v }
			i += 1
		}
	}

	wall_start := time.now()
	MAX_BATCH :: u32(262144) // 256K parallel mind episodes per Hephaestus dispatch!
	runner: Gpu_Runner
	_ = gpu_runner_init(&runner, spv_path, MAX_BATCH, 64)
	defer gpu_runner_destroy(&runner)

	tasks_buf := make([]hfm.Task_Spec_32, MAX_BATCH); defer delete(tasks_buf)
	res_buf   := make([]hfm.Cell_Result_32, MAX_BATCH); defer delete(res_buf)
	chip := new(tw.TileChip); defer free(chip)
	org  := new(hfm.Hfm_Mind_Organs); defer free(org)

	// ---- Step 0: Bit-Exact GPU <-> CPU Parity Audit (4,096 mixed Fano + Chain episodes!) ----
	audit_mismatches: u64 = 0
	AUDIT_N :: u32(4096)
	{
		ag: [2]hfm.Wire_Graph_208
		ag[0], _, _ = hfm.hfm_build_and_compile_graph(chip, org, .FANO_DIR_14, hfm.Conn_Spec{"TUB_D1_W1", 4, 1, 1})
		ag[1], _, _ = hfm.hfm_build_and_compile_graph(chip, org, .G_CHAIN_7,   hfm.Conn_Spec{"CRC_D2_W2", 1, 2, 2})
		gpu_upload_graphs(&runner, ag[:])
		for i in u32(0) ..< AUDIT_N {
			tasks_buf[i] = hfm.Task_Spec_32{
				graph_idx   = i & 1,
				latent_kind = (i >> 1) % hfm.HFM_NUM_LATENTS,
				habitat     = (i >> 4) % hfm.HFM_NUM_HABITATS,
				seed        = 0xABCD_0001 ~ (i * 2654435761),
				conn_flags  = 0,
				ticks       = hfm.HFM_TICKS,
			}
		}
		run_tasks(&runner, tasks_buf[:AUDIT_N], ag[:], res_buf[:AUDIT_N])
		cpu_res := make([]hfm.Cell_Result_32, AUDIT_N); defer delete(cpu_res)
		hfm.hfm_run_batch_cpu(tasks_buf[:AUDIT_N], ag[:], cpu_res)
		for i in u32(0) ..< AUDIT_N {
			if res_buf[i] != cpu_res[i] { audit_mismatches += 1 }
		}
		fmt.printf("[PARITY AUDIT] GPU vs CPU across %d mixed episodes: mismatches=%d (val_errors=%d)\n",
			AUDIT_N, audit_mismatches, heph.heph_val_errors())
		if audit_mismatches != 0 {
			fmt.eprintln("FATAL: GPU <-> CPU parity mismatch!")
			os.exit(2)
		}
	}

	all_cells := make([dynamic]hfm.Cell_Summary, 0, 2048); defer delete(all_cells)
	total_eps: u64 = 0

	// Stage 1: 1D Chain & Ring
	s1_geoms := [3]hfm.Geom_Kind{.G_CHAIN_7, .G_RING_DIR_7, .G_RING_BIDIR_7}
	e1, m1 := run_stage(&runner, chip, org, 1, "S1_1D_CHAIN_RING", s1_geoms[:], STAGE13_CONNS[:], seeds_s13,
		fmt.tprintf("%s\\ckpt_s1_chain_ring.json", out_dir), tasks_buf, res_buf, &all_cells)
	total_eps += e1

	// Adaptive 5-minute budget guard: if GPU is super fast, scale Stage 4 up to fill meaningful sweep; if CPU fallback, cap cleanly!
	if !runner.has_gpu && m1 > 40000 {
		seeds_s13 = 1024; seeds_s4 = 1024
		fmt.println("[BUDGET] CPU fallback active -> capping seeds cleanly within 5-min envelope.")
	} else if runner.has_gpu && m1 < 15000 && seeds_s4 == 65536 {
		// RTX 3080 blazing fast! Scale Stage 4 Fano Factorial up to 131,072 seeds/cell (~125.8M Fano episodes, ~16 BILLION ticks!) cleanly inside 5-min budget!
		seeds_s4 = 131072
		fmt.printf("[BUDGET] Hephaestus GPU fast (Stage 1 = %d ms) -> scaling Stage 4 Fano Factorial to %d seeds/cell!\n", m1, seeds_s4)
	}

	// Stage 2: Hub & Serpent
	s2_geoms := [2]hfm.Geom_Kind{.G_STAR_BIDIR_7, .G_SERPENT_7}
	e2, m2 := run_stage(&runner, chip, org, 2, "S2_HUB_SERPENT", s2_geoms[:], STAGE13_CONNS[:], seeds_s13,
		fmt.tprintf("%s\\ckpt_s2_hub_serpent.json", out_dir), tasks_buf, res_buf, &all_cells)
	total_eps += e2

	// Stage 3: Spatial Mesh & Dense K_7 Bus
	s3_geoms := [2]hfm.Geom_Kind{.G_SPIDER_MESH_7, .G_BUS_K7}
	e3, m3 := run_stage(&runner, chip, org, 3, "S3_MESH_DENSE", s3_geoms[:], STAGE13_CONNS[:], seeds_s13,
		fmt.tprintf("%s\\ckpt_s3_mesh_dense.json", out_dir), tasks_buf, res_buf, &all_cells)
	total_eps += e3

	// Stage 4: THE FANO PG(2,2) FACTORIAL (4 Fano topologies x 5 latents x 8 connections x 6 habitats!)
	s4_geoms := [4]hfm.Geom_Kind{.FANO_DIR_14, .FANO_CYCLIC_21, .FANO_BIDIR_28, .FANO_SPARSE_PRUNED_10}
	e4, m4 := run_stage(&runner, chip, org, 4, "S4_FANO_FACTORIAL", s4_geoms[:], STAGE4_FANO_CONNS[:], seeds_s4,
		fmt.tprintf("%s\\ckpt_s4_fano_factorial.json", out_dir), tasks_buf, res_buf, &all_cells)
	total_eps += e4

	// ---- Stage 4B: Native Ablations on FANO_DIR_14 (Freeze Plasticity, Disable Repair, Sever 2 Lines, Delay 1->4) ----
	Abl_Row :: struct {
		name: string, latent: hfm.Latent_Kind, hab: hfm.Habitat_Kind,
		base_ppm: u64, abl_ppm: u64, delta_ppm: i64,
	}
	abls := make([dynamic]Abl_Row, 0, 16); defer delete(abls)
	{
		g_base, _, _ := hfm.hfm_build_and_compile_graph(chip, org, .FANO_DIR_14,           hfm.Conn_Spec{"TUB_D1_W1", 4, 1, 1})
		g_sev,  _, _ := hfm.hfm_build_and_compile_graph(chip, org, .FANO_SPARSE_PRUNED_10, hfm.Conn_Spec{"TUB_D1_W1", 4, 1, 1})
		g_del4, _, _ := hfm.hfm_build_and_compile_graph(chip, org, .FANO_DIR_14,           hfm.Conn_Spec{"TUB_D4_W1", 4, 4, 1})
		ag := [3]hfm.Wire_Graph_208{g_base, g_sev, g_del4}
		gpu_upload_graphs(&runner, ag[:])

		ABL_S :: u32(4096)
		eval_one := proc(r: ^Gpu_Runner, ag: []hfm.Wire_Graph_208, gi: u32, lm: hfm.Latent_Kind, hb: hfm.Habitat_Kind, ab_flags: u32, tb: []hfm.Task_Spec_32, rb: []hfm.Cell_Result_32) -> u64 {
			for s in u32(0) ..< ABL_S {
				tb[s] = hfm.Task_Spec_32{gi, u32(lm), u32(hb), 0x7777_0001 ~ (s * 2654435761), ab_flags << 24, hfm.HFM_TICKS, 0, 0}
			}
			run_tasks(r, tb[:ABL_S], ag, rb[:ABL_S])
			ca, ea: u64
			for s in u32(0) ..< ABL_S { ca += u64(rb[s].correct_all); ea += u64(rb[s].eval_all) }
			return (ca * 1_000_000) / ea if ea > 0 else 0
		}

		Probe :: struct { name: string, lm: hfm.Latent_Kind, hb: hfm.Habitat_Kind, gi: u32, abf: u32 }
		probes := [6]Probe{
			{"FREEZE_PLASTIC_EPIMASK_H2",  .L2_EPIMASK_GATE,     .H2_ABA_FORGET,     0, 1},
			{"DISABLE_REPAIR_SHADOW_H4",   .L1_SHADOW_REV,       .H4_SCRIBBLE_BURST, 0, 2},
			{"DISABLE_REPAIR_HOLOVEIL_H4", .L3_HOLO_VEIL,        .H4_SCRIBBLE_BURST, 0, 2},
			{"DISABLE_REPAIR_TUBWIRE_H1",  .L3_HOLO_VEIL,        .H1_NOISY_25,       0, 2},
			{"SEVER_2_FANO_LINES_H0",      .L0_VISIBLE,          .H0_CLEAN_SYNC,     1, 0},
			{"DELAY_1_TO_4_PHASE_H5",      .L4_QUANT_PHASE_VEIL, .H5_PHASE_INTERF,   2, 0},
		}
		for pr in probes {
			bp := eval_one(&runner, ag[:], 0, pr.lm, pr.hb, 0, tasks_buf, res_buf)
			ap := eval_one(&runner, ag[:], pr.gi, pr.lm, pr.hb, pr.abf, tasks_buf, res_buf)
			append(&abls, Abl_Row{pr.name, pr.lm, pr.hb, bp, ap, i64(ap) - i64(bp)})
			total_eps += u64(ABL_S * 2)
		}
	}

	wall_tot_ms := i64(time.duration_milliseconds(time.since(wall_start)))
	// Master manifest & summary JSON
	root: u64 = 0x4846_4D01_0001
	for c in all_cells {
		root = tw.tw_hash_chain(root, c.acc_ppm, c.ret_ppm, u64(c.digest_xor))
	}

	mb: strings.Builder; strings.builder_init(&mb); defer strings.builder_destroy(&mb)
	dev_s := string(runner.ctx.caps.device_name[:runner.ctx.caps.device_name_len]) if runner.has_gpu else "CPU_FALLBACK"
	fmt.sbprint(&mb, "{\n")
	fmt.sbprintf(&mb, "  \"schema\": \"heph-fano-mind-master-v1\",\n  \"gpu_used\": %v,\n  \"device\": \"%s\",\n  \"vk_val_errors\": %d,\n  \"parity_audit_episodes\": %d,\n  \"parity_mismatches\": %d,\n",
		runner.has_gpu, dev_s, heph.heph_val_errors(), AUDIT_N, audit_mismatches)
	fmt.sbprintf(&mb, "  \"total_cells\": %d,\n  \"total_episodes\": %d,\n  \"total_ticks\": %d,\n  \"wall_ms\": %d,\n  \"gpu_kernel_ms_x1000\": %d,\n  \"gpu_dispatches\": %d,\n",
		len(all_cells), total_eps, total_eps * u64(hfm.HFM_TICKS), wall_tot_ms, i64(runner.gpu_ms_tot * 1000.0), runner.dispatches)
	fmt.sbprint(&mb, "  \"stage_ms\": {")
	fmt.sbprintf(&mb, "\"s1\":%d,\"s2\":%d,\"s3\":%d,\"s4\":%d", m1, m2, m3, m4)
	fmt.sbprint(&mb, "},\n  \"stage_eps\": {")
	fmt.sbprintf(&mb, "\"s1\":%d,\"s2\":%d,\"s3\":%d,\"s4\":%d", e1, e2, e3, e4)
	fmt.sbprint(&mb, "},\n  \"ablations\": [\n")
	for a, i in abls {
		if i > 0 { fmt.sbprint(&mb, ",\n") }
		fmt.sbprint(&mb, "    {")
		fmt.sbprintf(&mb, "\"name\":\"%s\",\"latent\":\"%s\",\"hab\":\"%s\",\"base_ppm\":%d,\"abl_ppm\":%d,\"delta_ppm\":%d",
			a.name, hfm.LATENT_NAMES[a.latent], hfm.HABITAT_NAMES[a.hab], a.base_ppm, a.abl_ppm, a.delta_ppm)
		fmt.sbprint(&mb, "}")
	}
	fmt.sbprintf(&mb, "\n  ],\n  \"final_receipt_root\": \"0x%016x\"\n}\n", root)

	master_path := fmt.tprintf("%s\\hfm_master.json", out_dir)
	if err := os.write_entire_file(master_path, transmute([]u8)strings.to_string(mb)); err != nil {
		fmt.eprintf("master write failed: %v\n", err); os.exit(1)
	}

	fmt.println("\n================================================================================================")
	fmt.printf("  HEPH-FANO-MIND-A001 DONE | gpu=%v (%s) | cells=%d | episodes=%d | wall=%d ms | gpu_kern=%.1f ms\n",
		runner.has_gpu, dev_s, len(all_cells), total_eps, wall_tot_ms, runner.gpu_ms_tot)
	fmt.printf("  PARITY mismatches=%d/%d | vk_val_errors=%d | FINAL_RECEIPT_ROOT=0x%016x\n",
		audit_mismatches, AUDIT_N, heph.heph_val_errors(), root)
	fmt.println("================================================================================================")
	for a in abls {
		fmt.printf("  ABLATION %-28s | base=%6.2f%% -> abl=%6.2f%% | delta=%+6.2f pp\n",
			a.name, f64(a.base_ppm)/10000.0, f64(a.abl_ppm)/10000.0, f64(a.delta_ppm)/10000.0)
	}
}
