package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import heph "../../hephaestus/src"
import ph2  "../src"

MAX_BATCH :: u32(65536)

Gpu_Runner :: struct {
	ctx: ^heph.Heph_Vk_Ctx, pipe: heph.Heph_Pipeline, has_gpu: bool,
	stg_t, dev_t, dev_d, dev_r, stg_r: heph.Heph_Buffer,
	gpu_ms: f64, dispatches: u64,
}

Arm_Sum :: struct {
	arm_id:       u32,
	eps_per_cell: u32,
	ticks:        u32,
	all14_ca:     u64,
	post_cp:      u64,
	c7_ca:        u64,
	n20_ca:       u64,
	h_ca:         [8]u64,
	h5_morphs:    u64,
	h5_gel_blk:   u64,
	h5_perm_sum:  u64,
	s_gel_blk:    u64,
	s_perm_sum:   u64,
	docks_made:   u64,
	morphs_made:  u64,
	work_ops:     u64,
	dig:          u64,
}

gpu_init :: proc(r: ^Gpu_Runner, spv: string) -> bool {
	ctx, err := heph.heph_vk_init(true); if err != .None { return false }
	pipe, perr := heph.heph_pipe_load(ctx, spv); if perr != .None { heph.heph_vk_destroy(ctx); return false }
	tb := u64(MAX_BATCH) * size_of(ph2.Ph2_Task_32); rb := u64(MAX_BATCH) * size_of(ph2.Ph2_Result_32)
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

gpu_run_chunk :: proc(r: ^Gpu_Runner, tasks: []ph2.Ph2_Task_32, out: []ph2.Ph2_Result_32) -> bool {
	cnt := u32(len(tasks)); if cnt == 0 { return true }
	tb := u64(cnt) * size_of(ph2.Ph2_Task_32); rb := u64(cnt) * size_of(ph2.Ph2_Result_32)
	mem.copy(r.stg_t.mapped, &tasks[0], int(tb))
	if heph.heph_copy_buf(r.ctx, &r.stg_t, &r.dev_t, tb) != .None { return false }
	dt, derr := heph.heph_dispatch_timed(r.ctx, &r.pipe, &r.dev_t, &r.dev_d, &r.dev_r, heph.Push_Params{n = cnt}, (cnt + ph2.PH2_WG_SIZE - 1) / ph2.PH2_WG_SIZE)
	if derr != .None { return false }
	r.gpu_ms += dt; r.dispatches += 1
	if heph.heph_copy_buf(r.ctx, &r.dev_r, &r.stg_r, rb) != .None { return false }
	mem.copy(&out[0], r.stg_r.mapped, int(rb))
	return true
}

run_arms :: proc(
	r: ^Gpu_Runner,
	tasks: []ph2.Ph2_Task_32,
	out: []ph2.Ph2_Result_32,
	eps_per_cell: u32,
	ticks: u32,
	seed_base: u32,
	sums: []Arm_Sum,
) -> (root: u64, ok: bool) {
	for a := u32(0); a < ph2.PH2_NUM_ARM; a += 1 {
		as := Arm_Sum{arm_id = a, eps_per_cell = eps_per_cell, ticks = ticks}
		total_ep := 16 * int(eps_per_cell)
		offset := 0
		for offset < total_ep {
			cnt := min(int(MAX_BATCH), total_ep - offset)
			for j := 0; j < cnt; j += 1 {
				idx := offset + j
				ep := u32(idx % int(eps_per_cell))
				cell := idx / int(eps_per_cell)
				h := u32(cell % 8)
				e := u32(cell / 8)
				tasks[j] = ph2.Ph2_Task_32{
					arm_id   = a,
					noise_id = e,
					habitat  = h,
					seed     = u32(seed_base + ep * 7919 + h * 104729 + e * 17),
					ticks    = ticks,
				}
			}
			if !gpu_run_chunk(r, tasks[:cnt], out[:cnt]) { return 0, false }
			for j := 0; j < cnt; j += 1 {
				res := out[j]; t0 := tasks[j]
				as.h_ca[t0.habitat] += u64(res.correct_all)
				if t0.habitat == 5 {
					as.h5_morphs   += u64(res.morphs_made)
					as.h5_gel_blk  += u64(res.gel_blocks)
					as.h5_perm_sum += u64(res.mean_perm_q8)
				} else {
					as.all14_ca    += u64(res.correct_all)
					as.post_cp     += u64(res.correct_post)
					if t0.noise_id == 0 { as.c7_ca += u64(res.correct_all) } else { as.n20_ca += u64(res.correct_all) }
					as.s_gel_blk   += u64(res.gel_blocks)
					as.s_perm_sum  += u64(res.mean_perm_q8)
					as.docks_made  += u64(res.docks_made)
					as.morphs_made += u64(res.morphs_made)
					as.work_ops    += u64(res.work_ops)
				}
				as.dig ~= u64(res.state_digest) * 0x9E37_79B9_7F4A_7C15
			}
			offset += cnt
		}
		sums[a] = as
		root ~= as.dig ~ (u64(a + 1) * 0xBF58_476D_1CE4_E5B9)
	}
	return root, true
}

main :: proc() {
	spv_path := "C:\\orraea-odin-target\\physis-a002\\spv\\physis_a002.spv"
	out_path := "C:\\orraea-odin-target\\physis-a002\\physis_a002_results.json"
	if len(os.args) > 1 { spv_path = os.args[1] }
	if len(os.args) > 2 { out_path = os.args[2] }

	t_all := time.now()

	// ========================================================================
	// CRUCIBLE 1: PURE DEVELOPMENTAL GEL PHYSICS (Standalone CPU, Zero Truth)
	// ========================================================================
	t_c1 := time.now()
	c1 := ph2.run_crucible1_gel_physics()
	c1_ms := time.duration_milliseconds(time.since(t_c1))
	fmt.printf("=== CRUCIBLE 1: PURE DEVELOPMENTAL GEL PHYSICS (%.2f ms, zero truth/error) ===\n", c1_ms)
	fmt.printf("  [G1] Sub-Threshold Channel Carving (1D-16, A0=128): single_pulse_reach=%d | frozen_64_reach=%d | living_gel reach@[1,2,4,8,16,32,64]=%v\n",
		c1.g1.single_pulse_reach, c1.g1.frozen_64_reach, c1.g1.carved_reach_at_p)
	n_froz, n_carv, n_run := 0, 0, 0
	for pt in c1.g2 {
		if pt.phase_code == 0 { n_froz += 1 } else if pt.phase_code == 1 { n_carv += 1 } else { n_run += 1 }
	}
	fmt.printf("  [G2] 36-Point Phase Diagram (theta x s_u x s_relax): FROZEN=%d | SELF_CARVING=%d | RUNAWAY_MELT=%d\n", n_froz, n_carv, n_run)
	fmt.printf("  [G3] Matched-Energy (%d) Coherent vs White-Noise: 2D_8x8 maxK=%d vs %d (d3_peak=%d vs %d) | Fano21 maxK=%d vs %d (hits=%d vs %d)\n",
		c1.g3.total_energy_matched,
		c1.g3.grid_coherent_max_k, c1.g3.grid_noise_max_k, c1.g3.grid_coherent_d3_peak, c1.g3.grid_noise_d3_peak,
		c1.g3.fano_coherent_max_k, c1.g3.fano_noise_max_k, c1.g3.fano_coherent_hits, c1.g3.fano_noise_hits)
	fmt.printf("  [G4] Structural Facilitation (after wave u==0): first_carve=%d pulses | rest=%d ticks (wave_sum=%d) | re-carve=%d pulses | ortho_cold=%d pulses\n",
		c1.g4.pulses_first_carve, c1.g4.rest_ticks, c1.g4.wave_sum_after_rest, c1.g4.pulses_second_carve, c1.g4.pulses_ortho_path)

	// ========================================================================
	// CRUCIBLE 2: TRUTH-BLIND PHYSIS GEL UNDERNEATH PROTEUS-A002 (RTX 3080)
	// ========================================================================
	runner: Gpu_Runner
	if !gpu_init(&runner, spv_path) { fmt.eprintln("GPU init failed!"); os.exit(1) }
	defer gpu_destroy(&runner)

	// 2A. Exact Bit-for-Bit GPU<->CPU Parity across ALL 8 Arms (both T=128 & T=1024!)
	p_cnt :: 2560 // 8 arms * 16 cells * 20 eps
	p_tasks := make([]ph2.Ph2_Task_32, p_cnt); defer delete(p_tasks)
	p_gpu   := make([]ph2.Ph2_Result_32, p_cnt); defer delete(p_gpu)
	for i := 0; i < p_cnt; i += 1 {
		a := u32(i % 8)
		rem := i / 8
		h := u32(rem % 8)
		e := u32((rem / 8) % 2)
		ep := u32(rem / 16)
		t_len := ph2.PH2_TICKS_SHORT if (ep & 1) == 0 else ph2.PH2_TICKS_LONG
		p_tasks[i] = ph2.Ph2_Task_32{arm_id = a, noise_id = e, habitat = h, seed = u32(0xC055_0001 + i * 7919), ticks = t_len}
	}
	if !gpu_run_chunk(&runner, p_tasks, p_gpu) { fmt.eprintln("Parity GPU run failed!"); os.exit(1) }
	parity_mismatches := 0
	for i := 0; i < p_cnt; i += 1 {
		if ph2.ph2_run_episode_cpu(p_tasks[i]) != p_gpu[i] { parity_mismatches += 1 }
	}
	fmt.printf("\n=== CRUCIBLE 2A: EXACT GPU<->CPU PARITY (T=128 & T=1024): %d / %d mismatches ===\n", parity_mismatches, p_cnt)

	tasks  := make([]ph2.Ph2_Task_32, MAX_BATCH); defer delete(tasks)
	out    := make([]ph2.Ph2_Result_32, MAX_BATCH); defer delete(out)
	short1 := make([]Arm_Sum, 8); defer delete(short1)
	short2 := make([]Arm_Sum, 8); defer delete(short2)
	long1  := make([]Arm_Sum, 8); defer delete(long1)

	t_gpu := time.now()
	root_s1, oks1 := run_arms(&runner, tasks, out, 4096, ph2.PH2_TICKS_SHORT, 0xA000_0000, short1)
	root_s2, oks2 := run_arms(&runner, tasks, out, 4096, ph2.PH2_TICKS_SHORT, 0xA000_0000, short2)
	root_l1, okl1 := run_arms(&runner, tasks, out, 512,  ph2.PH2_TICKS_LONG,  0xB000_0000, long1)
	gpu_wall_ms := time.duration_milliseconds(time.since(t_gpu))
	if !oks1 || !oks2 || !okl1 { fmt.eprintln("Crucible 2 GPU run failed!"); os.exit(1) }
	det_ok := (root_s1 == root_s2)

	fmt.printf("=== DUAL-PASS DETERMINISM: ok=%v short_root=0x%016x long_root=0x%016x | GPU=%.1f ms | wall=%.1f ms ===\n",
		det_ok, root_s1, root_l1, runner.gpu_ms, gpu_wall_ms)

	fmt.println("\n=== CRUCIBLE 2B: TRUTH-BLIND PHYSIS GEL UNDER PROTEUS-A002 (HELD-OUT S128 vs L1024) ===")
	for a := 0; a < 8; a += 1 {
		s := short1[a]; l := long1[a]
		s14 := 100.0 * f64(s.all14_ca) / f64(14 * 4096 * 128)
		sc7 := 100.0 * f64(s.c7_ca) / f64(7 * 4096 * 128)
		sn2 := 100.0 * f64(s.n20_ca) / f64(7 * 4096 * 128)
		l14 := 100.0 * f64(l.all14_ca) / f64(14 * 512 * 1024)
		h5ms := f64(s.h5_morphs) / f64(2 * 4096)
		h5ml := f64(l.h5_morphs) / f64(2 * 512)
		ps_s := f64(s.s_perm_sum) / f64(14 * 4096)
		ps_5 := f64(s.h5_perm_sum) / f64(2 * 4096)
		ops  := f64(s.work_ops) / f64(14 * 4096)
		fmt.printf("  %-23s | S128=%5.2f%% (c7=%5.2f n20=%5.2f) | L1024=%5.2f%% | H5m=%5.2f/%6.2f | K(str/H5)=%5.1f/%5.1f | blk=%5.1f | ops=%6.0f\n",
			ph2.PH2_ARM_NAMES[a], s14, sc7, sn2, l14, h5ms, h5ml, ps_s, ps_5, f64(s.h5_gel_blk)/f64(2*4096), ops)
	}

	// Emit full JSON
	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{")
	fmt.sbprintln(&b, `  "experiment": "physis-a002",`)
	fmt.sbprintln(&b, `  "authority": "proposed",`)
	fmt.sbprintln(&b, `  "qualification": "HOLD",`)
	fmt.sbprintf(&b, "  \"parity_checked\": %d,\n", p_cnt)
	fmt.sbprintf(&b, "  \"parity_mismatches\": %d,\n", parity_mismatches)
	fmt.sbprintf(&b, "  \"determinism_ok\": %v,\n", det_ok)
	fmt.sbprintf(&b, "  \"short_root\": \"0x%016x\",\n", root_s1)
	fmt.sbprintf(&b, "  \"long_root\": \"0x%016x\",\n", root_l1)

	fmt.sbprintln(&b, `  "crucible1_physics": {`)
	fmt.sbprintf(&b, "    \"g1\": {{\"single_pulse_reach\":%d,\"frozen_64_reach\":%d,\"carved_reach_at_p\":[%d,%d,%d,%d,%d,%d,%d],\"final_mean_k\":%d,\"ops\":%d}},\n",
		c1.g1.single_pulse_reach, c1.g1.frozen_64_reach,
		c1.g1.carved_reach_at_p[0], c1.g1.carved_reach_at_p[1], c1.g1.carved_reach_at_p[2],
		c1.g1.carved_reach_at_p[3], c1.g1.carved_reach_at_p[4], c1.g1.carved_reach_at_p[5],
		c1.g1.carved_reach_at_p[6], c1.g1.final_mean_k, c1.g1.ops)
	fmt.sbprintf(&b, "    \"g2_counts\": {{\"frozen\":%d,\"self_carving\":%d,\"runaway_melt\":%d}},\n", n_froz, n_carv, n_run)
	fmt.sbprintf(&b, "    \"g3\": {{\"total_energy\":%d,\"grid_coh_max_k\":%d,\"grid_coh_d3\":%d,\"grid_noi_max_k\":%d,\"grid_noi_d3\":%d,\"fano_coh_max_k\":%d,\"fano_coh_hits\":%d,\"fano_noi_max_k\":%d,\"fano_noi_hits\":%d}},\n",
		c1.g3.total_energy_matched, c1.g3.grid_coherent_max_k, c1.g3.grid_coherent_d3_peak,
		c1.g3.grid_noise_max_k, c1.g3.grid_noise_d3_peak, c1.g3.fano_coherent_max_k,
		c1.g3.fano_coherent_hits, c1.g3.fano_noise_max_k, c1.g3.fano_noise_hits)
	fmt.sbprintf(&b, "    \"g4\": {{\"first_carve\":%d,\"rest_ticks\":%d,\"wave_sum_after_rest\":%d,\"mean_k_after_rest\":%d,\"second_carve\":%d,\"ortho_cold\":%d}}\n",
		c1.g4.pulses_first_carve, c1.g4.rest_ticks, c1.g4.wave_sum_after_rest,
		c1.g4.mean_k_after_rest, c1.g4.pulses_second_carve, c1.g4.pulses_ortho_path)
	fmt.sbprintln(&b, "  },")

	write_arms :: proc(b: ^strings.Builder, key: string, arr: []Arm_Sum, comma: bool) {
		fmt.sbprintf(b, "  \"%s\": [\n", key)
		for as, idx in arr {
			c := "," if idx + 1 < len(arr) else ""
			fmt.sbprintf(b, "    {{\"arm\":%d,\"name\":\"%s\",\"eps_cell\":%d,\"ticks\":%d,\"all14_ca\":%d,\"post_cp\":%d,\"c7_ca\":%d,\"n20_ca\":%d,\"h_ca\":[%d,%d,%d,%d,%d,%d,%d,%d],\"h5_morphs\":%d,\"h5_gel_blk\":%d,\"h5_perm_sum\":%d,\"s_gel_blk\":%d,\"s_perm_sum\":%d,\"docks\":%d,\"morphs\":%d,\"ops\":%d,\"dig\":\"0x%016x\"}}%s\n",
				as.arm_id, ph2.PH2_ARM_NAMES[as.arm_id], as.eps_per_cell, as.ticks,
				as.all14_ca, as.post_cp, as.c7_ca, as.n20_ca,
				as.h_ca[0], as.h_ca[1], as.h_ca[2], as.h_ca[3], as.h_ca[4], as.h_ca[5], as.h_ca[6], as.h_ca[7],
				as.h5_morphs, as.h5_gel_blk, as.h5_perm_sum, as.s_gel_blk, as.s_perm_sum,
				as.docks_made, as.morphs_made, as.work_ops, as.dig, c)
		}
		fmt.sbprintf(b, "  ]%s\n", "," if comma else "")
	}

	write_arms(&b, "crucible2_short_128", short1, true)
	write_arms(&b, "crucible2_long_1024", long1, true)
	fmt.sbprintf(&b, "  \"timing_ms\": {{\"c1_ms\":%.2f,\"gpu_ms\":%.2f,\"gpu_wall_ms\":%.2f,\"total_ms\":%.2f}}\n",
		c1_ms, runner.gpu_ms, gpu_wall_ms, time.duration_milliseconds(time.since(t_all)))
	fmt.sbprintln(&b, "}")

	_ = os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
}
