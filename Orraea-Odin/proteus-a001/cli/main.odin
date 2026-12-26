package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import heph "../../hephaestus/src"
import pr   "../src"

BATCH_CELLS :: u32(32)
MAX_BATCH   :: BATCH_CELLS * pr.PR_EPISODES_CELL

Gpu_Runner :: struct {
	ctx: ^heph.Heph_Vk_Ctx, pipe: heph.Heph_Pipeline, has_gpu: bool,
	stg_t, dev_t, dev_d, dev_r, stg_r: heph.Heph_Buffer,
	gpu_ms: f64, dispatches: u64,
}

Cell_Sum :: struct {
	a, e, h: u32,
	ca, cp, ef, dm, dv, mm, ops, dig: u64,
}

gpu_init :: proc(r: ^Gpu_Runner, spv: string) -> bool {
	ctx, err := heph.heph_vk_init(true); if err != .None { return false }
	pipe, perr := heph.heph_pipe_load(ctx, spv); if perr != .None { heph.heph_vk_destroy(ctx); return false }
	tb := u64(MAX_BATCH) * size_of(pr.Pr_Task_32); rb := u64(MAX_BATCH) * size_of(pr.Pr_Result_32)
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

gpu_run :: proc(r: ^Gpu_Runner, tasks: []pr.Pr_Task_32, out: []pr.Pr_Result_32) -> bool {
	cnt := u32(len(tasks)); if cnt == 0 { return true }
	tb := u64(cnt) * size_of(pr.Pr_Task_32); rb := u64(cnt) * size_of(pr.Pr_Result_32)
	mem.copy(r.stg_t.mapped, &tasks[0], int(tb))
	if heph.heph_copy_buf(r.ctx, &r.stg_t, &r.dev_t, tb) != .None { return false }
	dt, derr := heph.heph_dispatch_timed(r.ctx, &r.pipe, &r.dev_t, &r.dev_d, &r.dev_r, heph.Push_Params{n = cnt}, (cnt + pr.PR_WG_SIZE - 1) / pr.PR_WG_SIZE)
	if derr != .None { return false }
	r.gpu_ms += dt; r.dispatches += 1
	if heph.heph_copy_buf(r.ctx, &r.dev_r, &r.stg_r, rb) != .None { return false }
	mem.copy(&out[0], r.stg_r.mapped, int(rb))
	return true
}

run_sweep :: proc(r: ^Gpu_Runner, tasks: []pr.Pr_Task_32, out: []pr.Pr_Result_32, sums: []Cell_Sum) -> (root: u64, ok: bool) {
	ci := 0
	for ci < pr.PR_NUM_CELLS {
		bn := min(int(BATCH_CELLS), pr.PR_NUM_CELLS - ci)
		tc := bn * int(pr.PR_EPISODES_CELL)
		for b := 0; b < bn; b += 1 {
			c := ci + b; rem := c
			h := u32(rem % int(pr.PR_NUM_H)); rem /= int(pr.PR_NUM_H)
			e := u32(rem % int(pr.PR_NUM_E)); rem /= int(pr.PR_NUM_E)
			a := u32(rem % int(pr.PR_NUM_A))
			base := b * int(pr.PR_EPISODES_CELL)
			for ep := u32(0); ep < pr.PR_EPISODES_CELL; ep += 1 {
				tasks[base + int(ep)] = pr.Pr_Task_32{
					arena_id = a, noise_id = e, habitat = h,
					seed     = u32(0x9801_0000 + ep * 7919 + h * 104729 + e * 17),
					ticks    = pr.PR_TICKS,
				}
			}
		}
		if !gpu_run(r, tasks[:tc], out[:tc]) { return 0, false }
		for b := 0; b < bn; b += 1 {
			c := ci + b; base := b * int(pr.PR_EPISODES_CELL); t0 := tasks[base]
			cs := Cell_Sum{a = t0.arena_id, e = t0.noise_id, h = t0.habitat}
			for ep := 0; ep < int(pr.PR_EPISODES_CELL); ep += 1 {
				res := out[base + ep]
				cs.ca += u64(res.correct_all); cs.cp += u64(res.correct_post)
				cs.ef += u64(res.echo_frozen); cs.dm += u64(res.docks_made); cs.dv += u64(res.docks_vetoed)
				cs.mm += u64(res.morphs_made); cs.ops += u64(res.work_ops)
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
	spv_path := "C:\\orraea-odin-target\\proteus-a001\\spv\\proteus_a001.spv"
	out_path := "C:\\orraea-odin-target\\proteus-a001\\proteus_a001_results.json"
	if len(os.args) > 1 { spv_path = os.args[1] }
	if len(os.args) > 2 { out_path = os.args[2] }

	t_all := time.now()

	// ========================================================================
	// CRUCIBLE 2: FANG'S FOREIGN-LEARNER INTEGER DESCENT (Zero Floats, Zero Gradients)
	// ========================================================================
	t_f := time.now()
	fang := pr.run_crucible2_fang_descent()
	fang_ms := time.duration_milliseconds(time.since(t_f))
	fmt.printf("=== CRUCIBLE 2: FANG FOREIGN-LEARNER DESCENT (64 coupled 4D valleys, 160 queries, %.2f ms) ===\n", fang_ms)
	fmt.printf("  %-26s | mean_loss=%8.1f -> %8.1f | solved(<=4)=%2d/64 | queries=%3.0f | docks=%4d | morphs=%4d | chimeras=%4d\n",
		"EXT_FD_GRADIENT_YARDSTICK", f64(fang.arenas[0].init_loss_sum)/64.0, f64(fang.fd_ref_loss)/64.0, fang.fd_ref_ok, f64(fang.fd_ref_q)/64.0, 0, 0, 0)
	for a in fang.arenas {
		fmt.printf("  %-26s | mean_loss=%8.1f -> %8.1f | solved(<=4)=%2d/64 | queries=%3.0f | docks=%4d | morphs=%4d | chimeras=%4d\n",
			a.name, f64(a.init_loss_sum)/64.0, f64(a.final_loss_sum)/64.0, a.solved_exact, f64(a.queries_sum)/64.0, a.docks_made, a.morphs_made, a.chimeras_used)
	}

	// ========================================================================
	// CRUCIBLE 1: 8-SLAB MORPHOGENIC ECHO ARENA ON RTX 3080 (393,216 eps/pass)
	// ========================================================================
	runner: Gpu_Runner
	if !gpu_init(&runner, spv_path) { fmt.eprintln("GPU init failed!"); os.exit(1) }
	defer gpu_destroy(&runner)

	p_tasks := make([]pr.Pr_Task_32, 4096); defer delete(p_tasks)
	p_gpu   := make([]pr.Pr_Result_32, 4096); defer delete(p_gpu)
	for i in 0 ..< 4096 {
		p_tasks[i] = pr.Pr_Task_32{
			arena_id = u32(i % int(pr.PR_NUM_A)),
			noise_id = u32((i / 6) % 2),
			habitat  = u32((i / 12) % 8),
			seed     = u32(0x98A0_0001 + i * 7919),
			ticks    = pr.PR_TICKS,
		}
	}
	if !gpu_run(&runner, p_tasks, p_gpu) { fmt.eprintln("Parity GPU run failed!"); os.exit(1) }
	parity_mismatches := 0
	for i in 0 ..< 4096 {
		if pr.pr_run_episode_cpu(p_tasks[i]) != p_gpu[i] { parity_mismatches += 1 }
	}
	fmt.printf("\n=== CRUCIBLE 1: GPU<->CPU PARITY: %d / 4096 mismatches ===\n", parity_mismatches)

	tasks := make([]pr.Pr_Task_32, MAX_BATCH); defer delete(tasks)
	out   := make([]pr.Pr_Result_32, MAX_BATCH); defer delete(out)
	sums1 := make([]Cell_Sum, pr.PR_NUM_CELLS); defer delete(sums1)
	sums2 := make([]Cell_Sum, pr.PR_NUM_CELLS); defer delete(sums2)

	t_gpu := time.now()
	root1, ok1 := run_sweep(&runner, tasks, out, sums1)
	root2, ok2 := run_sweep(&runner, tasks, out, sums2)
	gpu_wall_ms := time.duration_milliseconds(time.since(t_gpu))
	if !ok1 || !ok2 { fmt.eprintln("GPU sweep failed!"); os.exit(1) }
	det_ok := (root1 == root2)
	fmt.printf("=== DUAL-PASS DETERMINISM: ok=%v root=0x%016x | GPU=%.1f ms | wall=%.1f ms ===\n", det_ok, root1, runner.gpu_ms, gpu_wall_ms)

	fmt.println("\n=== CRUCIBLE 1: 8-SLAB 5-LEVEL DEVELOPMENTAL LADDER (393,216 eps/pass, 50.3M ticks) ===")
	for a in u32(0) ..< pr.PR_NUM_A {
		c7_ca: u64 = 0; n20_ca: u64 = 0; tot_ops: u64 = 0; h5_morphs: u64 = 0
		tot_ef: u64 = 0; tot_dm: u64 = 0; tot_dv: u64 = 0; tot_mm: u64 = 0
		h0_c: u64 = 0; h3_c: u64 = 0; h4_c: u64 = 0; h6_c: u64 = 0; h7_n: u64 = 0
		for cs in sums1 {
			if cs.a != a { continue }
			tot_ops += cs.ops; tot_ef += cs.ef; tot_dm += cs.dm; tot_dv += cs.dv; tot_mm += cs.mm
			if cs.h == 5 && cs.e == 0 { h5_morphs = cs.mm }
			if cs.h != 5 {
				if cs.e == 0 { c7_ca += cs.ca } else { n20_ca += cs.ca }
			}
			if cs.h == 0 && cs.e == 0 { h0_c = cs.ca }
			if cs.h == 3 && cs.e == 0 { h3_c = cs.ca }
			if cs.h == 4 && cs.e == 0 { h4_c = cs.ca }
			if cs.h == 6 && cs.e == 0 { h6_c = cs.ca }
			if cs.h == 7 && cs.e == 1 { h7_n = cs.ca }
		}
		den7 := f64(7 * pr.PR_EPISODES_CELL * pr.PR_TICKS)
		den1 := f64(pr.PR_EPISODES_CELL * pr.PR_TICKS)
		c7 := 100.0 * f64(c7_ca) / den7; n20 := 100.0 * f64(n20_ca) / den7
		fmt.printf("  %-24s | All14=%5.2f%% | c7=%5.2f%% n20=%5.2f%% | H0=%4.1f%% H3=%4.1f%% H4=%4.1f%% H6=%4.1f%% H7n=%4.1f%% | dock=%.1f vet=%.1f mrph=%.1f | H5m=%.2f | ops=%5d\n",
			pr.PR_ARENA_NAMES[a], 0.5*(c7+n20), c7, n20,
			100.0*f64(h0_c)/den1, 100.0*f64(h3_c)/den1, 100.0*f64(h4_c)/den1, 100.0*f64(h6_c)/den1, 100.0*f64(h7_n)/den1,
			f64(tot_dm)/f64(16*pr.PR_EPISODES_CELL), f64(tot_dv)/f64(16*pr.PR_EPISODES_CELL), f64(tot_mm)/f64(16*pr.PR_EPISODES_CELL),
			f64(h5_morphs)/f64(pr.PR_EPISODES_CELL), tot_ops/u64(16*pr.PR_EPISODES_CELL))
	}

	// Emit full JSON
	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{")
	fmt.sbprintln(&b, `  "experiment": "proteus-a001",`)
	fmt.sbprintln(&b, `  "authority": "proposed",`)
	fmt.sbprintln(&b, `  "qualification": "HOLD",`)
	fmt.sbprintf(&b, "  \"parity_mismatches\": %d,\n", parity_mismatches)
	fmt.sbprintf(&b, "  \"determinism_ok\": %v,\n", det_ok)
	fmt.sbprintf(&b, "  \"determinism_root\": \"0x%016x\",\n", root1)

	fmt.sbprintln(&b, `  "crucible2_fang": {`)
	fmt.sbprintf(&b, "    \"fd_yardstick\": {{\"final_loss_sum\":%d,\"solved\":%d,\"queries_sum\":%d}},\n", fang.fd_ref_loss, fang.fd_ref_ok, fang.fd_ref_q)
	fmt.sbprintln(&b, `    "arenas": [`)
	for a, idx in fang.arenas {
		c := "," if idx + 1 < len(fang.arenas) else ""
		fmt.sbprintf(&b, "      {{\"name\":\"%s\",\"init_loss\":%d,\"final_loss\":%d,\"solved\":%d,\"queries\":%d,\"docks\":%d,\"morphs\":%d,\"chimeras\":%d}}%s\n",
			a.name, a.init_loss_sum, a.final_loss_sum, a.solved_exact, a.queries_sum, a.docks_made, a.morphs_made, a.chimeras_used, c)
	}
	fmt.sbprintln(&b, "    ]")
	fmt.sbprintln(&b, "  },")

	fmt.sbprintln(&b, `  "crucible1_arenas": [`)
	for cs, idx in sums1 {
		c := "," if idx + 1 < len(sums1) else ""
		fmt.sbprintf(&b, "    {{\"a\":%d,\"name\":\"%s\",\"e\":%d,\"h\":%d,\"ca\":%d,\"cp\":%d,\"ef\":%d,\"dm\":%d,\"dv\":%d,\"mm\":%d,\"ops\":%d,\"dig\":\"0x%016x\"}}%s\n",
			cs.a, pr.PR_ARENA_NAMES[cs.a], cs.e, cs.h, cs.ca, cs.cp, cs.ef, cs.dm, cs.dv, cs.mm, cs.ops, cs.dig, c)
	}
	fmt.sbprintln(&b, "  ],")
	fmt.sbprintf(&b, "  \"timing_ms\": {{\"fang_ms\":%.2f,\"gpu_ms\":%.2f,\"gpu_wall_ms\":%.2f,\"total_ms\":%.2f}}\n",
		fang_ms, runner.gpu_ms, gpu_wall_ms, time.duration_milliseconds(time.since(t_all)))
	fmt.sbprintln(&b, "}")

	_ = os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
}
