package main

import "core:crypto/sha2"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import heph "../../hephaestus/src"
import cbwa "../../cbwa-v2/src"
import mh3  "../src"

BATCH_CELLS :: u32(32)
MAX_BATCH   :: BATCH_CELLS * mh3.MH3_EPISODES_CELL

Gpu_Runner :: struct {
	ctx:        ^heph.Heph_Vk_Ctx,
	pipe:       heph.Heph_Pipeline,
	has_gpu:    bool,
	stg_tasks:  heph.Heph_Buffer,
	dev_tasks:  heph.Heph_Buffer,
	dev_dummy:  heph.Heph_Buffer,
	dev_res:    heph.Heph_Buffer,
	stg_res:    heph.Heph_Buffer,
	gpu_ms_tot: f64,
	dispatches: u64,
}

Cell_Summary :: struct {
	law_mask:        u32,
	core_id:         u32,
	noise_id:        u32,
	habitat:         u32,
	corr_all:        u64,
	corr_post:       u64,
	switches:        u64,
	airlock_rejects: u64,
	work_ops:        u64,
	ctx_splits:      u64,
	ctx_fusions:     u64,
	fork_events:     u64,
	digest_xor:      u64,
}

gpu_init :: proc(r: ^Gpu_Runner, spv_path: string) -> bool {
	ctx, err := heph.heph_vk_init(true)
	if err != .None { return false }
	pipe, perr := heph.heph_pipe_load(ctx, spv_path)
	if perr != .None { heph.heph_vk_destroy(ctx); return false }
	task_b := u64(MAX_BATCH) * size_of(mh3.Mh3_Task_32)
	res_b  := u64(MAX_BATCH) * size_of(mh3.Mh3_Result_32)
	e0, e1, e2, e3, e4: heph.Heph_Error
	r.stg_tasks, e0 = heph.heph_buf_create(ctx, task_b, false)
	r.dev_tasks, e1 = heph.heph_buf_create(ctx, task_b, true)
	r.dev_dummy, e2 = heph.heph_buf_create(ctx, 256,    true)
	r.dev_res,   e3 = heph.heph_buf_create(ctx, res_b,  true)
	r.stg_res,   e4 = heph.heph_buf_create(ctx, res_b,  false)
	if e0 != .None || e1 != .None || e2 != .None || e3 != .None || e4 != .None {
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
	heph.heph_buf_destroy(r.ctx, &r.dev_dummy); heph.heph_buf_destroy(r.ctx, &r.dev_res)
	heph.heph_buf_destroy(r.ctx, &r.stg_res);   heph.heph_pipe_destroy(r.ctx, &r.pipe)
	heph.heph_vk_destroy(r.ctx); r.has_gpu = false
}

gpu_dispatch :: proc(r: ^Gpu_Runner, tasks: []mh3.Mh3_Task_32, out: []mh3.Mh3_Result_32) -> bool {
	cnt := u32(len(tasks))
	if cnt == 0 { return true }
	task_b := u64(cnt) * size_of(mh3.Mh3_Task_32)
	res_b  := u64(cnt) * size_of(mh3.Mh3_Result_32)
	mem.copy(r.stg_tasks.mapped, &tasks[0], int(task_b))
	if heph.heph_copy_buf(r.ctx, &r.stg_tasks, &r.dev_tasks, task_b) != .None { return false }
	pc := heph.Push_Params{n = cnt}
	gx := (cnt + mh3.MH3_WG_SIZE - 1) / mh3.MH3_WG_SIZE
	dt, derr := heph.heph_dispatch_timed(r.ctx, &r.pipe, &r.dev_tasks, &r.dev_dummy, &r.dev_res, pc, gx)
	if derr != .None { return false }
	r.gpu_ms_tot += dt; r.dispatches += 1
	if heph.heph_copy_buf(r.ctx, &r.dev_res, &r.stg_res, res_b) != .None { return false }
	mem.copy(&out[0], r.stg_res.mapped, int(res_b))
	return true
}

run_sweep :: proc(r: ^Gpu_Runner, tasks: []mh3.Mh3_Task_32, out: []mh3.Mh3_Result_32, sums: []Cell_Summary) -> (root: u64, ok: bool) {
	ci := 0
	for ci < mh3.MH3_NUM_CELLS {
		bn := min(int(BATCH_CELLS), mh3.MH3_NUM_CELLS - ci)
		tc := bn * int(mh3.MH3_EPISODES_CELL)
		for b := 0; b < bn; b += 1 {
			c := ci + b
			rem := c
			h := u32(rem % mh3.MH3_NUM_HABS); rem /= mh3.MH3_NUM_HABS
			n := u32(rem % mh3.MH3_NUM_NOISE); rem /= mh3.MH3_NUM_NOISE
			cr := u32(rem % mh3.MH3_NUM_CORES); rem /= mh3.MH3_NUM_CORES
			lm := u32(rem % mh3.MH3_NUM_LAWS)
			base := b * int(mh3.MH3_EPISODES_CELL)
			for ep := u32(0); ep < mh3.MH3_EPISODES_CELL; ep += 1 {
				tasks[base + int(ep)] = mh3.Mh3_Task_32{
					law_mask = lm, core_id = cr, noise_id = n, habitat = h,
					seed = u32(0x3000_0000 + ep * 7919 + h * 104729 + n * 17),
					ticks = mh3.MH3_TICKS,
				}
			}
		}
		if !gpu_dispatch(r, tasks[:tc], out[:tc]) { return 0, false }
		for b := 0; b < bn; b += 1 {
			c := ci + b; base := b * int(mh3.MH3_EPISODES_CELL); t0 := tasks[base]
			cs := Cell_Summary{law_mask = t0.law_mask, core_id = t0.core_id, noise_id = t0.noise_id, habitat = t0.habitat}
			for ep := 0; ep < int(mh3.MH3_EPISODES_CELL); ep += 1 {
				res := out[base + ep]
				cs.corr_all += u64(res.correct_all); cs.corr_post += u64(res.correct_post)
				cs.switches += u64(res.switches); cs.airlock_rejects += u64(res.airlock_rejects)
				cs.work_ops += u64(res.work_ops); cs.ctx_splits += u64(res.splits_fusions & 0xFFFF)
				cs.ctx_fusions += u64(res.splits_fusions >> 16); cs.fork_events += u64(res.fork_events)
				cs.digest_xor ~= u64(res.state_digest) * 0x9E37_79B9_7F4A_7C15
			}
			sums[c] = cs
			root = (root ~ cs.digest_xor ~ (cs.corr_all << 11) ~ cs.work_ops) * 0xBF58_476D_1CE4_E5B9
			root ~= root >> 31
		}
		ci += bn
	}
	return root, true
}

run_cbwa_gate :: proc(root: u64) -> (ok: bool, hex_out: string) {
	buf: [12]u8
	for i := 0; i < 8; i += 1 { buf[i] = u8(root >> uint(i * 8)) }
	buf[8] = 'M'; buf[9] = 'H'; buf[10] = '0'; buf[11] = '3'
	ctx: sha2.Context_256; sha2.init_256(&ctx); sha2.update(&ctx, buf[:])
	dig: [32]u8; sha2.final(&ctx, dig[:])
	contract := cbwa.Continuation_Contract{
		gen_id = 1, contract_tier = .Revision_Capable_Crystal, event_count = mh3.MH3_NUM_CELLS,
		max_causal_height = 4, live_root_count = 1, active_law_count = 4,
		model_summary_digest = dig, proof_frontier_digest = dig, generation_state_digest = dig,
		declared_menu_digest = dig, cold_history_digest = dig,
	}
	parent: [32]u8
	env, vs := cbwa.seal_generation_envelope(contract, 0, parent)
	vo := cbwa.verify_gen_chain_handoff(&env, .Revision_Capable_Crystal, 0, parent)
	tamp := env; tamp.event_count += 1
	vt := cbwa.verify_gen_chain_handoff(&tamp, .Revision_Capable_Crystal, 0, parent)
	ok = (cbwa.CBWA_ABI_V2_5 == 0x00020500 && vs == .Ok && vo == .Ok && vt == .Digest_Mismatch)
	sb: strings.Builder; strings.builder_init(&sb)
	for b in env.envelope_digest { fmt.sbprintf(&sb, "%02x", b) }
	hex_out = strings.to_string(sb)
	return
}

main :: proc() {
	out_dir := "C:\\orraea-odin-target\\heph-mahoraga-a003"
	spv_path := "C:\\orraea-odin-target\\heph-mahoraga-a003\\spv\\mahoraga_a003.spv"
	for i := 1; i + 1 < len(os.args); i += 1 {
		if os.args[i] == "--out-dir" { out_dir = os.args[i + 1] }
		if os.args[i] == "--spv"     { spv_path = os.args[i + 1] }
	}
	runner: Gpu_Runner
	if !gpu_init(&runner, spv_path) { os.exit(1) }
	defer gpu_destroy(&runner)

	tasks := make([]mh3.Mh3_Task_32, MAX_BATCH)
	out   := make([]mh3.Mh3_Result_32, MAX_BATCH)
	sums  := make([]Cell_Summary, mh3.MH3_NUM_CELLS)
	defer { delete(tasks); delete(out); delete(sums) }

	// 4,096-episode GPU <-> CPU parity audit (covers all 512 cells 8x!)
	PARITY_N :: 4096
	for i := 0; i < PARITY_N; i += 1 {
		c := i % mh3.MH3_NUM_CELLS; rem := c
		h := u32(rem % mh3.MH3_NUM_HABS); rem /= mh3.MH3_NUM_HABS
		n := u32(rem % mh3.MH3_NUM_NOISE); rem /= mh3.MH3_NUM_NOISE
		cr := u32(rem % mh3.MH3_NUM_CORES); rem /= mh3.MH3_NUM_CORES
		lm := u32(rem % mh3.MH3_NUM_LAWS)
		tasks[i] = mh3.Mh3_Task_32{law_mask = lm, core_id = cr, noise_id = n, habitat = h, seed = u32(0x77CC_0001 + i * 3571), ticks = mh3.MH3_TICKS}
	}
	if !gpu_dispatch(&runner, tasks[:PARITY_N], out[:PARITY_N]) { os.exit(1) }
	mm := 0
	for i := 0; i < PARITY_N; i += 1 {
		cr := mh3.mh3_run_episode_cpu(tasks[i])
		if cr != out[i] {
			if mm < 5 { fmt.eprintf("PARITY MM idx=%d task=%v cpu=%v gpu=%v\n", i, tasks[i], cr, out[i]) }
			mm += 1
		}
	}
	fmt.printf("[PARITY] GPU <-> CPU bit-exact audit: %d / %d mismatches\n", mm, PARITY_N)
	if mm != 0 { os.exit(2) }

	t0 := time.now()
	root1, ok1 := run_sweep(&runner, tasks, out, sums)
	wall_ms := time.duration_milliseconds(time.since(t0))
	if !ok1 { os.exit(1) }
	sums2 := make([]Cell_Summary, mh3.MH3_NUM_CELLS); defer delete(sums2)
	root2, ok2 := run_sweep(&runner, tasks, out, sums2)
	if !ok2 || root1 != root2 { os.exit(3) }

	cbwa_ok, cbwa_hex := run_cbwa_gate(root1); defer delete(cbwa_hex)
	if !cbwa_ok { os.exit(4) }
	fmt.printf("[HEPHAESTUS] Dual-run bit-exact root=0x%016x | Run1 wall=%.1f ms | GPU=%.1f ms | CBWA v2.5=%v\n",
		root1, wall_ms, runner.gpu_ms_tot, cbwa_ok)

	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	dev_name := string(runner.ctx.caps.device_name[:runner.ctx.caps.device_name_len])
	fmt.sbprintln(&b, "{")
	fmt.sbprintln(&b, `  "experiment": "heph-mahoraga-a003",`)
	fmt.sbprintln(&b, `  "tile_index": 106,`)
	fmt.sbprintf(&b,  "  \"device\": \"%s\",\n", dev_name)
	fmt.sbprintf(&b,  "  \"num_cells\": %d,\n", mh3.MH3_NUM_CELLS)
	fmt.sbprintf(&b,  "  \"episodes_per_cell\": %d,\n", mh3.MH3_EPISODES_CELL)
	fmt.sbprintf(&b,  "  \"total_episodes\": %d,\n", u64(mh3.MH3_NUM_CELLS) * u64(mh3.MH3_EPISODES_CELL))
	fmt.sbprintf(&b,  "  \"parity_mismatches\": %d,\n", mm)
	fmt.sbprintf(&b,  "  \"dual_run_exact\": true,\n")
	fmt.sbprintf(&b,  "  \"final_receipt_root\": \"0x%016x\",\n", root1)
	fmt.sbprintf(&b,  "  \"cbwa_v25_verified\": %v,\n", cbwa_ok)
	fmt.sbprintf(&b,  "  \"cbwa_v25_envelope_digest\": \"%s\",\n", cbwa_hex)
	fmt.sbprintf(&b,  "  \"run1_wall_ms\": %d,\n", i64(wall_ms))
	fmt.sbprintln(&b, `  "cells": [`)
	for s, idx in sums {
		comma := "," if idx < len(sums) - 1 else ""
		fmt.sbprintf(&b,
			"    {{\"lm\":%d,\"core\":%d,\"noise\":%d,\"h\":%d,\"corr_all\":%d,\"corr_post\":%d,\"switches\":%d,\"airlock_rej\":%d,\"work_ops\":%d,\"splits\":%d,\"fusions\":%d,\"forks\":%d,\"dig\":\"0x%016x\"}}%s\n",
			s.law_mask, s.core_id, s.noise_id, s.habitat, s.corr_all, s.corr_post, s.switches, s.airlock_rejects, s.work_ops, s.ctx_splits, s.ctx_fusions, s.fork_events, s.digest_xor, comma)
	}
	fmt.sbprintln(&b, "  ]")
	fmt.sbprintln(&b, "}")

	jpath := fmt.tprintf("%s\\mahoraga_a003_results.json", out_dir)
	if err := os.write_entire_file(jpath, transmute([]u8)strings.to_string(b)); err != nil { os.exit(1) }
	fmt.println("[HEPHAESTUS] Wrote:", jpath)
}
