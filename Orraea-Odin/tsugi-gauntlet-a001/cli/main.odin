package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import heph "../../hephaestus/src"
import tg   "../src"

BATCH_CELLS :: u32(32)
MAX_BATCH   :: BATCH_CELLS * tg.TG_EPISODES_CELL

Gpu_Runner :: struct {
	ctx: ^heph.Heph_Vk_Ctx, pipe: heph.Heph_Pipeline, has_gpu: bool,
	stg_t, dev_t, dev_d, dev_r, stg_r: heph.Heph_Buffer,
	gpu_ms: f64, dispatches: u64,
}

Cell_Sum :: struct {
	k, e, h: u32,
	ca, cp, sw, wv, ops, hops, ps, dig: u64,
}

gpu_init :: proc(r: ^Gpu_Runner, spv: string) -> bool {
	ctx, err := heph.heph_vk_init(true); if err != .None { return false }
	pipe, perr := heph.heph_pipe_load(ctx, spv); if perr != .None { heph.heph_vk_destroy(ctx); return false }
	tb := u64(MAX_BATCH) * size_of(tg.Tg_Task_32); rb := u64(MAX_BATCH) * size_of(tg.Tg_Result_32)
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

gpu_run :: proc(r: ^Gpu_Runner, tasks: []tg.Tg_Task_32, out: []tg.Tg_Result_32) -> bool {
	cnt := u32(len(tasks)); if cnt == 0 { return true }
	tb := u64(cnt) * size_of(tg.Tg_Task_32); rb := u64(cnt) * size_of(tg.Tg_Result_32)
	mem.copy(r.stg_t.mapped, &tasks[0], int(tb))
	if heph.heph_copy_buf(r.ctx, &r.stg_t, &r.dev_t, tb) != .None { return false }
	dt, derr := heph.heph_dispatch_timed(r.ctx, &r.pipe, &r.dev_t, &r.dev_d, &r.dev_r, heph.Push_Params{n = cnt}, (cnt + tg.TG_WG_SIZE - 1) / tg.TG_WG_SIZE)
	if derr != .None { return false }
	r.gpu_ms += dt; r.dispatches += 1
	if heph.heph_copy_buf(r.ctx, &r.dev_r, &r.stg_r, rb) != .None { return false }
	mem.copy(&out[0], r.stg_r.mapped, int(rb))
	return true
}

run_sweep :: proc(r: ^Gpu_Runner, tasks: []tg.Tg_Task_32, out: []tg.Tg_Result_32, sums: []Cell_Sum) -> (root: u64, ok: bool) {
	ci := 0
	for ci < tg.TG_NUM_CELLS {
		bn := min(int(BATCH_CELLS), tg.TG_NUM_CELLS - ci)
		tc := bn * int(tg.TG_EPISODES_CELL)
		for b := 0; b < bn; b += 1 {
			c := ci + b; rem := c
			h := u32(rem % int(tg.TG_NUM_H)); rem /= int(tg.TG_NUM_H)
			e := u32(rem % int(tg.TG_NUM_E)); rem /= int(tg.TG_NUM_E)
			k := u32(rem % int(tg.TG_NUM_K))
			base := b * int(tg.TG_EPISODES_CELL)
			for ep := u32(0); ep < tg.TG_EPISODES_CELL; ep += 1 {
				tasks[base + int(ep)] = tg.Tg_Task_32{
					cfg_id   = k,
					noise_id = e,
					habitat  = h,
					seed     = u32(0x7600_0000 + ep * 7919 + h * 104729 + e * 17),
					ticks    = tg.TG_TICKS,
				}
			}
		}
		if !gpu_run(r, tasks[:tc], out[:tc]) { return 0, false }
		for b := 0; b < bn; b += 1 {
			c := ci + b; base := b * int(tg.TG_EPISODES_CELL); t0 := tasks[base]
			cs := Cell_Sum{k = t0.cfg_id, e = t0.noise_id, h = t0.habitat}
			for ep := 0; ep < int(tg.TG_EPISODES_CELL); ep += 1 {
				res := out[base + ep]
				cs.ca += u64(res.correct_all); cs.cp += u64(res.correct_post); cs.sw += u64(res.switches)
				cs.wv += u64(res.wv_vetoes); cs.ops += u64(res.work_ops); cs.hops += u64(res.msg_hops); cs.ps += u64(res.perp_syncs)
				cs.dig ~= u64(res.state_digest) * 0x9E37_79B9_7F4A_7C15
			}
			sums[c] = cs
			root ~= cs.dig ~ (u64(c + 1) * 0xBF58_476D_1CE4_E5B9)
		}
		ci += bn
	}
	return root, true
}

main :: proc() {
	spv_path := "C:\\orraea-odin-target\\tsugi-gauntlet-a001\\spv\\tsugi_gauntlet_a001.spv"
	out_path := "C:\\orraea-odin-target\\tsugi-gauntlet-a001\\tg1_results.json"
	if len(os.args) > 1 { spv_path = os.args[1] }
	if len(os.args) > 2 { out_path = os.args[2] }

	t_all := time.now()

	// ========================================================================
	// PART A: Live-Donor Native Odin Memory & Armor Gauntlet (17 x 8 x 8)
	// ========================================================================
	t_a := time.now()
	armor_rep := tg.run_armor_gauntlet()
	defer free(armor_rep)
	armor_ms := time.duration_milliseconds(time.since(t_a))

	fmt.printf("=== PART A: LIVE-DONOR ARMOR GAUNTLET (17 configs x 8 regimes, %.1f ms) ===\n", armor_ms)
	for c in 0 ..< tg.ARMOR_CONFIGS {
		tot_rec := 0; tot_sb := 0
		for r in 0 ..< tg.ARMOR_REGIMES {
			tot_rec += armor_rep.cells[c][r].recovered
			tot_sb += armor_rep.cells[c][r].silent_bad
		}
		fmt.printf("  %-26s | rec=%2d/64 | R1=%d R2=%d R3=%d R4=%d R5(23x23)=%d R6(wt5)=%d R7(apoc)=%d (weld=%2d/32 fm=%d) | sb=%d\n",
			tg.ARMOR_CONFIG_NAMES[c], tot_rec,
			armor_rep.cells[c][1].recovered, armor_rep.cells[c][2].recovered, armor_rep.cells[c][3].recovered,
			armor_rep.cells[c][4].recovered, armor_rep.cells[c][5].recovered, armor_rep.cells[c][6].recovered,
			armor_rep.cells[c][7].recovered, armor_rep.cells[c][7].edit_welded, armor_rep.cells[c][7].false_melts, tot_sb)
	}

	// ========================================================================
	// PART B: Hephaestus RTX 3080 Vulkan Compute Creature & Transport Gauntlet
	// ========================================================================
	runner: Gpu_Runner
	if !gpu_init(&runner, spv_path) {
		fmt.eprintln("GPU init failed!")
		os.exit(1)
	}
	defer gpu_destroy(&runner)

	// 1. Bit-exact GPU <-> CPU parity over 4,096 mixed tasks across ALL 12 configs x 2 noise x 8 habitats!
	p_tasks := make([]tg.Tg_Task_32, 4096); defer delete(p_tasks)
	p_gpu   := make([]tg.Tg_Result_32, 4096); defer delete(p_gpu)
	for i in 0 ..< 4096 {
		p_tasks[i] = tg.Tg_Task_32{
			cfg_id   = u32(i % int(tg.TG_NUM_K)),
			noise_id = u32((i / 12) % 2),
			habitat  = u32((i / 24) % 8),
			seed     = u32(0x7A7A_0001 + i * 7919),
			ticks    = tg.TG_TICKS,
		}
	}
	if !gpu_run(&runner, p_tasks, p_gpu) { fmt.eprintln("Parity GPU run failed!"); os.exit(1) }
	parity_mismatches := 0
	for i in 0 ..< 4096 {
		cpu_r := tg.tg_run_episode_cpu(p_tasks[i])
		if cpu_r != p_gpu[i] { parity_mismatches += 1 }
	}
	fmt.printf("\n=== PART B: GPU<->CPU PARITY: %d / 4096 mismatches ===\n", parity_mismatches)

	// 2. Dual-pass full sweep (192 cells x 4,096 episodes = 786,432 episodes per pass!)
	tasks := make([]tg.Tg_Task_32, MAX_BATCH); defer delete(tasks)
	out   := make([]tg.Tg_Result_32, MAX_BATCH); defer delete(out)
	sums1 := make([]Cell_Sum, tg.TG_NUM_CELLS); defer delete(sums1)
	sums2 := make([]Cell_Sum, tg.TG_NUM_CELLS); defer delete(sums2)

	t_gpu_wall := time.now()
	root1, ok1 := run_sweep(&runner, tasks, out, sums1)
	root2, ok2 := run_sweep(&runner, tasks, out, sums2)
	gpu_wall_ms := time.duration_milliseconds(time.since(t_gpu_wall))
	if !ok1 || !ok2 { fmt.eprintln("GPU sweep failed!"); os.exit(1) }
	det_ok := (root1 == root2)
	fmt.printf("=== PART B: DUAL-PASS DETERMINISM: ok=%v root=0x%016x | GPU=%.1f ms | wall=%.1f ms ===\n",
		det_ok, root1, runner.gpu_ms, gpu_wall_ms)

	// Print creature leaderboard (All-14, Clean-7, Noisy-20, mean ops, mean hops)
	fmt.println("\n=== PART B CREATURE LEADERBOARD (786,432 eps/pass, 100.6M ticks) ===")
	for k in u32(0) ..< tg.TG_NUM_K {
		c7_ca: u64 = 0; n20_ca: u64 = 0; h5_ops: u64 = 0; tot_ops: u64 = 0; tot_hops: u64 = 0
		h0_c: u64 = 0; h1_n: u64 = 0; h4_c: u64 = 0; h6_c: u64 = 0; h7_n: u64 = 0
		for cs in sums1 {
			if cs.k != k { continue }
			tot_ops += cs.ops; tot_hops += cs.hops
			if cs.h == 5 && cs.e == 0 { h5_ops = cs.ops }
			if cs.h != 5 {
				if cs.e == 0 { c7_ca += cs.ca } else { n20_ca += cs.ca }
			}
			if cs.h == 0 && cs.e == 0 { h0_c = cs.ca }
			if cs.h == 1 && cs.e == 1 { h1_n = cs.ca }
			if cs.h == 4 && cs.e == 0 { h4_c = cs.ca }
			if cs.h == 6 && cs.e == 0 { h6_c = cs.ca }
			if cs.h == 7 && cs.e == 1 { h7_n = cs.ca }
		}
		den7 := f64(7 * tg.TG_EPISODES_CELL * tg.TG_TICKS)
		den1 := f64(tg.TG_EPISODES_CELL * tg.TG_TICKS)
		c7_pct := 100.0 * f64(c7_ca) / den7
		n20_pct := 100.0 * f64(n20_ca) / den7
		all14 := 0.5 * (c7_pct + n20_pct)
		fmt.printf("  %-28s | All14=%5.2f%% | Clean7=%5.2f%% | Noisy20=%5.2f%% | H0c=%4.1f%% H1n=%4.1f%% H4c=%4.1f%% H6c=%4.1f%% H7n=%4.1f%% | H5ops=%5d | hops=%4d\n",
			tg.TG_CFG_NAMES[k], all14, c7_pct, n20_pct,
			100.0*f64(h0_c)/den1, 100.0*f64(h1_n)/den1, 100.0*f64(h4_c)/den1, 100.0*f64(h6_c)/den1, 100.0*f64(h7_n)/den1,
			h5_ops / u64(tg.TG_EPISODES_CELL), tot_hops / u64(16 * tg.TG_EPISODES_CELL))
	}

	// Emit full JSON receipt
	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{")
	fmt.sbprintln(&b, `  "experiment": "tsugi-gauntlet-a001",`)
	fmt.sbprintln(&b, `  "authority": "proposed",`)
	fmt.sbprintln(&b, `  "qualification": "HOLD",`)
	fmt.sbprintf(&b, "  \"parity_mismatches\": %d,\n", parity_mismatches)
	fmt.sbprintf(&b, "  \"determinism_ok\": %v,\n", det_ok)
	fmt.sbprintf(&b, "  \"determinism_root\": \"0x%016x\",\n", root1)
	fmt.sbprintln(&b, `  "part_a_armor": [`)
	for c in 0 ..< tg.ARMOR_CONFIGS {
		fmt.sbprintf(&b, "    {{\"id\":%d,\"name\":\"%s\",\"regimes\":[", c, tg.ARMOR_CONFIG_NAMES[c])
		for r in 0 ..< tg.ARMOR_REGIMES {
			cr := armor_rep.cells[c][r]
			comma := "," if r + 1 < tg.ARMOR_REGIMES else ""
			fmt.sbprintf(&b, "{{\"r\":%d,\"rec\":%d,\"det\":%d,\"sb\":%d,\"weld\":%d,\"fm\":%d}}%s",
				r, cr.recovered, cr.detected, cr.silent_bad, cr.edit_welded, cr.false_melts, comma)
		}
		comma_c := "," if c + 1 < tg.ARMOR_CONFIGS else ""
		fmt.sbprintf(&b, "]}}%s\n", comma_c)
	}
	fmt.sbprintln(&b, "  ],")
	fmt.sbprintln(&b, `  "part_b_creatures": [`)
	for cs, idx in sums1 {
		comma := "," if idx + 1 < len(sums1) else ""
		fmt.sbprintf(&b, "    {{\"k\":%d,\"name\":\"%s\",\"e\":%d,\"h\":%d,\"ca\":%d,\"cp\":%d,\"sw\":%d,\"wv\":%d,\"ops\":%d,\"hops\":%d,\"ps\":%d,\"dig\":\"0x%016x\"}}%s\n",
			cs.k, tg.TG_CFG_NAMES[cs.k], cs.e, cs.h, cs.ca, cs.cp, cs.sw, cs.wv, cs.ops, cs.hops, cs.ps, cs.dig, comma)
	}
	fmt.sbprintln(&b, "  ],")
	fmt.sbprintf(&b, "  \"timing_ms\": {{\"armor_ms\":%.2f,\"gpu_ms\":%.2f,\"gpu_wall_ms\":%.2f,\"total_ms\":%.2f}}\n",
		armor_ms, runner.gpu_ms, gpu_wall_ms, time.duration_milliseconds(time.since(t_all)))
	fmt.sbprintln(&b, "}")

	_ = os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
}
