package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import heph "../../hephaestus/src"
import o1   "../src"

BATCH_CELLS :: u32(32)
MAX_BATCH   :: BATCH_CELLS * o1.O3_EPISODES_CELL

Gpu_Runner :: struct {
	ctx: ^heph.Heph_Vk_Ctx, pipe: heph.Heph_Pipeline, has_gpu: bool,
	stg_t, dev_t, dev_d, dev_r, stg_r: heph.Heph_Buffer,
	gpu_ms: f64, dispatches: u64,
}

Cell_Sum :: struct {
	k, e, h: u32,
	ca, cp, sw, rot, ops, hops, ps, dig: u64,
}

gpu_init :: proc(r: ^Gpu_Runner, spv: string) -> bool {
	ctx, err := heph.heph_vk_init(true); if err != .None { return false }
	pipe, perr := heph.heph_pipe_load(ctx, spv); if perr != .None { heph.heph_vk_destroy(ctx); return false }
	tb := u64(MAX_BATCH) * size_of(o1.O3_Task_32); rb := u64(MAX_BATCH) * size_of(o1.O3_Result_32)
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

gpu_run :: proc(r: ^Gpu_Runner, tasks: []o1.O3_Task_32, out: []o1.O3_Result_32) -> bool {
	cnt := u32(len(tasks)); if cnt == 0 { return true }
	tb := u64(cnt) * size_of(o1.O3_Task_32); rb := u64(cnt) * size_of(o1.O3_Result_32)
	mem.copy(r.stg_t.mapped, &tasks[0], int(tb))
	if heph.heph_copy_buf(r.ctx, &r.stg_t, &r.dev_t, tb) != .None { return false }
	dt, derr := heph.heph_dispatch_timed(r.ctx, &r.pipe, &r.dev_t, &r.dev_d, &r.dev_r, heph.Push_Params{n = cnt}, (cnt + o1.O3_WG_SIZE - 1) / o1.O3_WG_SIZE)
	if derr != .None { return false }
	r.gpu_ms += dt; r.dispatches += 1
	if heph.heph_copy_buf(r.ctx, &r.dev_r, &r.stg_r, rb) != .None { return false }
	mem.copy(&out[0], r.stg_r.mapped, int(rb))
	return true
}

run_sweep :: proc(r: ^Gpu_Runner, tasks: []o1.O3_Task_32, out: []o1.O3_Result_32, sums: []Cell_Sum) -> (root: u64, ok: bool) {
	ci := 0
	for ci < o1.O3_NUM_CELLS {
		bn := min(int(BATCH_CELLS), o1.O3_NUM_CELLS - ci)
		tc := bn * int(o1.O3_EPISODES_CELL)
		for b := 0; b < bn; b += 1 {
			c := ci + b; rem := c
			h := u32(rem % int(o1.O3_NUM_H)); rem /= int(o1.O3_NUM_H)
			e := u32(rem % int(o1.O3_NUM_E)); rem /= int(o1.O3_NUM_E)
			k := u32(rem % int(o1.O3_NUM_T))
			base := b * int(o1.O3_EPISODES_CELL)
			for ep := u32(0); ep < o1.O3_EPISODES_CELL; ep += 1 {
				tasks[base + int(ep)] = o1.O3_Task_32{
					cfg_id   = k,
					noise_id = e,
					habitat  = h,
					seed     = u32(0x0870_0000 + ep * 7919 + h * 104729 + e * 17),
					ticks    = o1.O3_TICKS,
				}
			}
		}
		if !gpu_run(r, tasks[:tc], out[:tc]) { return 0, false }
		for b := 0; b < bn; b += 1 {
			c := ci + b; base := b * int(o1.O3_EPISODES_CELL); t0 := tasks[base]
			cs := Cell_Sum{k = t0.cfg_id, e = t0.noise_id, h = t0.habitat}
			for ep := 0; ep < int(o1.O3_EPISODES_CELL); ep += 1 {
				res := out[base + ep]
				cs.ca += u64(res.correct_all); cs.cp += u64(res.correct_post); cs.sw += u64(res.switches)
				cs.rot += u64(res.rotations); cs.ops += u64(res.work_ops); cs.hops += u64(res.msg_hops); cs.ps += u64(res.perp_syncs)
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
	spv_path := "C:\\orraea-odin-target\\orthogonia-a001\\spv\\orthogonia_a001.spv"
	out_path := "C:\\orraea-odin-target\\orthogonia-a001\\orthogonia_a001_results.json"
	if len(os.args) > 1 { spv_path = os.args[1] }
	if len(os.args) > 2 { out_path = os.args[2] }

	t_all := time.now()

	// ========================================================================
	// BRANCH O1: APORIA Complementary Sight (E0..E4) & Noncommutative Perception
	// ========================================================================
	t1 := time.now()
	o1_rep := o1.run_branch_o1_complementary_sight()
	o1_ms := time.duration_milliseconds(time.since(t1))
	fmt.printf("=== BRANCH O1: APORIA COMPLEMENTARY SIGHT (F_2^16, 128 trials, %.2f ms) ===\n", o1_ms)
	for ek in 0 ..< 5 {
		e := o1_rep.eyes[ek]
		fmt.printf("  %-24s | mean_rank=%5.2f/16 | Delta(B|A)=%4.2f | wt(B)=%4.1f | clean=%3d/128 | noisy=%3d/128 | col2=%3d/128 | NC(stat=%d, A->B=%3d, B->A=%3d)\n",
			o1.O1_EYE_NAMES[ek], f64(e.joint_rank_sum)/128.0, f64(e.delta_ba_sum)/128.0, f64(e.weight_b_sum)/128.0,
			e.clean_exact_rec, e.noisy_acc_hits, e.col2_caught, e.nc_static_diff, e.nc_disturb_ab_ok, e.nc_disturb_ba_ok)
	}

	// ========================================================================
	// BRANCH O2 & O4-A: Conjugation C'_E, Omega(A,B), Unmarked Cross-Plane, Self-Rotate
	// ========================================================================
	t2 := time.now()
	o2_rep := o1.run_branches_o2_o4()
	defer free(o2_rep)
	o2_ms := time.duration_milliseconds(time.since(t2))

	fmt.printf("\n=== BRANCH O2-A: CONJUGATED CORRUPTION C'_E = F^-1 o C_E o F (16x16 patch, 24 trials, %.1f ms) ===\n", o2_ms)
	for k in 0 ..< o1.O2_BIJECTIONS {
		c := o2_rep.conj[k]
		fmt.printf("  %-20s | raw_bits=%5.0f -> conj_bits=%5.0f | raw_B=%4.0f -> conj_B=%4.0f | MDS_above_F=%2d/24 | F_above_MDS=%2d/24\n",
			o1.O2_BIJ_NAMES[k], f64(c.raw_bits_flipped_sum)/24.0, f64(c.conj_bits_flipped_sum)/24.0,
			f64(c.raw_max_burden_sum)/24.0, f64(c.conj_max_burden_sum)/24.0, c.mds_rec_before_f, c.mds_rec_after_f)
	}

	fmt.println("\n=== BRANCH O2-B: FAILURE-SET OVERLAP MATRIX Omega(A,B) (72 diverse attacks) & EXACT MEMORY ===")
	for i in 0 ..< o1.O2_ORGANS {
		fmt.printf("  %-20s (%5d B, fail=%2d/72) |", o1.O2_ORGAN_NAMES[i], o1.O2_ORGAN_BYTES[i], o2_rep.fail_count[i])
		for j in 0 ..< o1.O2_ORGANS {
			u := o2_rep.fail_union[i][j]
			om := f64(o2_rep.fail_inter[i][j]) / f64(u) if u > 0 else 0.0
			fmt.printf(" %4.2f", om)
		}
		fmt.println("")
	}

	fmt.println("\n=== BRANCH O2-C: UNMARKED 20..23 SCRIBBLE CROSS-PLANE RGB DISAGREEMENT vs CORRELATED ATTACK ===")
	for row in o2_rep.unmarked {
		fmt.printf("  side=%2dx%2d | single_0deg=%d/8 | PERP_cross_disagree=%d/8 | CORRELATED_same_RGB=%d/8\n",
			row.side, row.side, row.single_0deg_ok, row.perp_cross_ok, row.corr_same_pix_ok)
	}

	fmt.println("\n=== BRANCH O4-A: SELF-ROTATING METACURIOSITY (5 unknown hidden attack classes x 8 = 40 trials) ===")
	for sr in o2_rep.self_rot {
		fmt.printf("  %-28s | rec=%2d/40 | [1f=%d 56b=%d 20x20=%d 23x23=%d wt5=%d] | switches=%3d | work=%3d\n",
			sr.name, sr.total_recovered, sr.by_attack[0], sr.by_attack[1], sr.by_attack[2], sr.by_attack[3], sr.by_attack[4],
			sr.orient_switches, sr.work_units)
	}

	// ========================================================================
	// BRANCH O3 & O4-B: RTX 3080 Vulkan Matched-Hop Transport & Self-Rotating OPHIDIAN
	// ========================================================================
	runner: Gpu_Runner
	if !gpu_init(&runner, spv_path) { fmt.eprintln("GPU init failed!"); os.exit(1) }
	defer gpu_destroy(&runner)

	p_tasks := make([]o1.O3_Task_32, 4096); defer delete(p_tasks)
	p_gpu   := make([]o1.O3_Result_32, 4096); defer delete(p_gpu)
	for i in 0 ..< 4096 {
		p_tasks[i] = o1.O3_Task_32{
			cfg_id   = u32(i % int(o1.O3_NUM_T)),
			noise_id = u32((i / 8) % 2),
			habitat  = u32((i / 16) % 8),
			seed     = u32(0x08A0_0001 + i * 7919),
			ticks    = o1.O3_TICKS,
		}
	}
	if !gpu_run(&runner, p_tasks, p_gpu) { fmt.eprintln("Parity GPU run failed!"); os.exit(1) }
	parity_mismatches := 0
	for i in 0 ..< 4096 {
		if o1.o3_run_episode_cpu(p_tasks[i]) != p_gpu[i] { parity_mismatches += 1 }
	}
	fmt.printf("\n=== BRANCH O3/O4-B: GPU<->CPU PARITY: %d / 4096 mismatches ===\n", parity_mismatches)

	tasks := make([]o1.O3_Task_32, MAX_BATCH); defer delete(tasks)
	out   := make([]o1.O3_Result_32, MAX_BATCH); defer delete(out)
	sums1 := make([]Cell_Sum, o1.O3_NUM_CELLS); defer delete(sums1)
	sums2 := make([]Cell_Sum, o1.O3_NUM_CELLS); defer delete(sums2)

	t_gpu := time.now()
	root1, ok1 := run_sweep(&runner, tasks, out, sums1)
	root2, ok2 := run_sweep(&runner, tasks, out, sums2)
	gpu_wall_ms := time.duration_milliseconds(time.since(t_gpu))
	if !ok1 || !ok2 { fmt.eprintln("GPU sweep failed!"); os.exit(1) }
	det_ok := (root1 == root2)
	fmt.printf("=== DUAL-PASS DETERMINISM: ok=%v root=0x%016x | GPU=%.1f ms | wall=%.1f ms ===\n", det_ok, root1, runner.gpu_ms, gpu_wall_ms)

	fmt.println("\n=== BRANCH O3/O4-B MATCHED-HOP LEADERBOARD (524,288 eps/pass, 67.1M ticks) ===")
	for k in u32(0) ..< o1.O3_NUM_T {
		c7_ca: u64 = 0; n20_ca: u64 = 0; h5_ops: u64 = 0; tot_hops: u64 = 0; tot_rot: u64 = 0
		h4_c: u64 = 0; h6_c: u64 = 0; h7_n: u64 = 0
		for cs in sums1 {
			if cs.k != k { continue }
			tot_hops += cs.hops; tot_rot += cs.rot
			if cs.h == 5 && cs.e == 0 { h5_ops = cs.ops }
			if cs.h != 5 {
				if cs.e == 0 { c7_ca += cs.ca } else { n20_ca += cs.ca }
			}
			if cs.h == 4 && cs.e == 0 { h4_c = cs.ca }
			if cs.h == 6 && cs.e == 0 { h6_c = cs.ca }
			if cs.h == 7 && cs.e == 1 { h7_n = cs.ca }
		}
		den7 := f64(7 * o1.O3_EPISODES_CELL * o1.O3_TICKS)
		den1 := f64(o1.O3_EPISODES_CELL * o1.O3_TICKS)
		c7 := 100.0 * f64(c7_ca) / den7
		n20 := 100.0 * f64(n20_ca) / den7
		fmt.printf("  %-36s | All14=%5.2f%% | Clean7=%5.2f%% | Noisy20=%5.2f%% | H4c=%4.1f%% H6c=%4.1f%% H7n=%4.1f%% | H5ops=%5d | hops=%4d | rots=%.2f\n",
			o1.O3_CFG_NAMES[k], 0.5*(c7+n20), c7, n20, 100.0*f64(h4_c)/den1, 100.0*f64(h6_c)/den1, 100.0*f64(h7_n)/den1,
			h5_ops / u64(o1.O3_EPISODES_CELL), tot_hops / u64(16 * o1.O3_EPISODES_CELL), f64(tot_rot)/f64(16 * o1.O3_EPISODES_CELL))
	}

	// Emit full JSON
	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{")
	fmt.sbprintln(&b, `  "experiment": "orthogonia-a001",`)
	fmt.sbprintln(&b, `  "authority": "proposed",`)
	fmt.sbprintln(&b, `  "qualification": "HOLD",`)
	fmt.sbprintf(&b, "  \"parity_mismatches\": %d,\n", parity_mismatches)
	fmt.sbprintf(&b, "  \"determinism_ok\": %v,\n", det_ok)
	fmt.sbprintf(&b, "  \"determinism_root\": \"0x%016x\",\n", root1)

	fmt.sbprintln(&b, `  "branch_o1_aporia": [`)
	for ek in 0 ..< 5 {
		e := o1_rep.eyes[ek]
		comma := "," if ek < 4 else ""
		fmt.sbprintf(&b, "    {{\"name\":\"%s\",\"rank_a_sum\":%d,\"joint_rank_sum\":%d,\"delta_ba_sum\":%d,\"weight_b_sum\":%d,\"clean_ok\":%d,\"noisy_ok\":%d,\"col2_ok\":%d,\"nc_static_diff\":%d,\"nc_ab_ok\":%d,\"nc_ba_ok\":%d}}%s\n",
			o1.O1_EYE_NAMES[ek], e.rank_a_sum, e.joint_rank_sum, e.delta_ba_sum, e.weight_b_sum,
			e.clean_exact_rec, e.noisy_acc_hits, e.col2_caught, e.nc_static_diff, e.nc_disturb_ab_ok, e.nc_disturb_ba_ok, comma)
	}
	fmt.sbprintln(&b, "  ],")

	fmt.sbprintln(&b, `  "branch_o2_conjugation": [`)
	for k in 0 ..< o1.O2_BIJECTIONS {
		c := o2_rep.conj[k]
		comma := "," if k + 1 < o1.O2_BIJECTIONS else ""
		fmt.sbprintf(&b, "    {{\"name\":\"%s\",\"raw_bits\":%d,\"conj_bits\":%d,\"raw_B\":%d,\"conj_B\":%d,\"mds_before_f\":%d,\"mds_after_f\":%d}}%s\n",
			o1.O2_BIJ_NAMES[k], c.raw_bits_flipped_sum, c.conj_bits_flipped_sum, c.raw_max_burden_sum, c.conj_max_burden_sum, c.mds_rec_before_f, c.mds_rec_after_f, comma)
	}
	fmt.sbprintln(&b, "  ],")

	fmt.sbprintln(&b, `  "branch_o2_omega": [`)
	for i in 0 ..< o1.O2_ORGANS {
		fmt.sbprintf(&b, "    {{\"name\":\"%s\",\"bytes\":%d,\"fails\":%d,\"inter\":[", o1.O2_ORGAN_NAMES[i], o1.O2_ORGAN_BYTES[i], o2_rep.fail_count[i])
		for j in 0 ..< o1.O2_ORGANS {
			c1 := "," if j + 1 < o1.O2_ORGANS else ""
			fmt.sbprintf(&b, "%d%s", o2_rep.fail_inter[i][j], c1)
		}
		fmt.sbprint(&b, `],"union":[`)
		for j in 0 ..< o1.O2_ORGANS {
			c1 := "," if j + 1 < o1.O2_ORGANS else ""
			fmt.sbprintf(&b, "%d%s", o2_rep.fail_union[i][j], c1)
		}
		c2 := "," if i + 1 < o1.O2_ORGANS else ""
		fmt.sbprintf(&b, "]}}%s\n", c2)
	}
	fmt.sbprintln(&b, "  ],")

	fmt.sbprintln(&b, `  "branch_o2_unmarked": [`)
	for row, idx in o2_rep.unmarked {
		comma := "," if idx + 1 < len(o2_rep.unmarked) else ""
		fmt.sbprintf(&b, "    {{\"side\":%d,\"single_0deg\":%d,\"perp_cross\":%d,\"corr_same_rgb\":%d}}%s\n",
			row.side, row.single_0deg_ok, row.perp_cross_ok, row.corr_same_pix_ok, comma)
	}
	fmt.sbprintln(&b, "  ],")

	fmt.sbprintln(&b, `  "branch_o4a_self_rotate": [`)
	for sr, idx in o2_rep.self_rot {
		comma := "," if idx + 1 < len(o2_rep.self_rot) else ""
		fmt.sbprintf(&b, "    {{\"name\":\"%s\",\"rec\":%d,\"by_atk\":[%d,%d,%d,%d,%d],\"switches\":%d,\"work\":%d}}%s\n",
			sr.name, sr.total_recovered, sr.by_attack[0], sr.by_attack[1], sr.by_attack[2], sr.by_attack[3], sr.by_attack[4],
			sr.orient_switches, sr.work_units, comma)
	}
	fmt.sbprintln(&b, "  ],")

	fmt.sbprintln(&b, `  "branch_o3_transport": [`)
	for cs, idx in sums1 {
		comma := "," if idx + 1 < len(sums1) else ""
		fmt.sbprintf(&b, "    {{\"k\":%d,\"name\":\"%s\",\"e\":%d,\"h\":%d,\"ca\":%d,\"cp\":%d,\"sw\":%d,\"rot\":%d,\"ops\":%d,\"hops\":%d,\"ps\":%d,\"dig\":\"0x%016x\"}}%s\n",
			cs.k, o1.O3_CFG_NAMES[cs.k], cs.e, cs.h, cs.ca, cs.cp, cs.sw, cs.rot, cs.ops, cs.hops, cs.ps, cs.dig, comma)
	}
	fmt.sbprintln(&b, "  ],")
	fmt.sbprintf(&b, "  \"timing_ms\": {{\"o1_ms\":%.2f,\"o2_o4a_ms\":%.2f,\"gpu_ms\":%.2f,\"gpu_wall_ms\":%.2f,\"total_ms\":%.2f}}\n",
		o1_ms, o2_ms, runner.gpu_ms, gpu_wall_ms, time.duration_milliseconds(time.since(t_all)))
	fmt.sbprintln(&b, "}")

	_ = os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
}
