package main

// ============================================================================
// HEPH-MAHORAGA-A002 · Repaired Mahoraga Wheel Hephaestus Vulkan 1.3 Runner
//   + Live CBWA v2.5 (`CBWA_ABI_V2_5`) Cryptographic Sealing & Tamper Gate!
//
// Executes all 480 architectures x 6 habitats = 2,880 cells x 4,096 episodes
// = 11,796,480 episodes (1,509,949,440 ticks) on RTX 3080, plus a 4,096-episode
// GPU<->CPU bit-exact parity audit and dual-run determinism check!
// ============================================================================

import "core:crypto/sha2"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import heph "../../hephaestus/src"
import cbwa "../../cbwa-v2/src"
import mh2  "../src"

BATCH_CELLS :: u32(32)
MAX_BATCH   :: BATCH_CELLS * mh2.MH2_EPISODES_CELL // 131,072 episodes/dispatch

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
	a_core:      u32,
	b_temp:      u32,
	c_shield:    u32,
	d_mem:       u32,
	e_noise:     u32,
	habitat:     u32,
	corr_all:    u64,
	corr_post:   u64,
	switches:    u64,
	ambush_surv: u64,
	work_ops:    u64,
	ctx_splits:  u64,
	ctx_fusions: u64,
	synth_hits:  u64,
	digest_xor:  u64,
}

gpu_init :: proc(r: ^Gpu_Runner, spv_path: string) -> bool {
	ctx, err := heph.heph_vk_init(true)
	if err != .None {
		fmt.eprintf("[HEPHAESTUS] Vulkan init failed: %v\n", err)
		return false
	}
	pipe, perr := heph.heph_pipe_load(ctx, spv_path)
	if perr != .None {
		fmt.eprintf("[HEPHAESTUS] Pipeline load failed: %v\n", perr)
		heph.heph_vk_destroy(ctx)
		return false
	}
	task_b := u64(MAX_BATCH) * size_of(mh2.Mh2_Task_32)
	res_b  := u64(MAX_BATCH) * size_of(mh2.Mh2_Result_32)
	e0, e1, e2, e3, e4: heph.Heph_Error
	r.stg_tasks, e0 = heph.heph_buf_create(ctx, task_b, false)
	r.dev_tasks, e1 = heph.heph_buf_create(ctx, task_b, true)
	r.dev_dummy, e2 = heph.heph_buf_create(ctx, 256,    true)
	r.dev_res,   e3 = heph.heph_buf_create(ctx, res_b,  true)
	r.stg_res,   e4 = heph.heph_buf_create(ctx, res_b,  false)
	if e0 != .None || e1 != .None || e2 != .None || e3 != .None || e4 != .None {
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

gpu_destroy :: proc(r: ^Gpu_Runner) {
	if !r.has_gpu { return }
	heph.heph_buf_destroy(r.ctx, &r.stg_tasks)
	heph.heph_buf_destroy(r.ctx, &r.dev_tasks)
	heph.heph_buf_destroy(r.ctx, &r.dev_dummy)
	heph.heph_buf_destroy(r.ctx, &r.dev_res)
	heph.heph_buf_destroy(r.ctx, &r.stg_res)
	heph.heph_pipe_destroy(r.ctx, &r.pipe)
	heph.heph_vk_destroy(r.ctx)
	r.has_gpu = false
}

gpu_dispatch :: proc(r: ^Gpu_Runner, tasks: []mh2.Mh2_Task_32, out: []mh2.Mh2_Result_32) -> bool {
	cnt := u32(len(tasks))
	if cnt == 0 { return true }
	task_b := u64(cnt) * size_of(mh2.Mh2_Task_32)
	res_b  := u64(cnt) * size_of(mh2.Mh2_Result_32)
	mem.copy(r.stg_tasks.mapped, &tasks[0], int(task_b))
	if heph.heph_copy_buf(r.ctx, &r.stg_tasks, &r.dev_tasks, task_b) != .None { return false }

	pc := heph.Push_Params{n = cnt}
	gx := (cnt + mh2.MH2_WG_SIZE - 1) / mh2.MH2_WG_SIZE
	dt, derr := heph.heph_dispatch_timed(r.ctx, &r.pipe, &r.dev_tasks, &r.dev_dummy, &r.dev_res, pc, gx)
	if derr != .None { return false }
	r.gpu_ms_tot += dt
	r.dispatches += 1

	if heph.heph_copy_buf(r.ctx, &r.dev_res, &r.stg_res, res_b) != .None { return false }
	mem.copy(&out[0], r.stg_res.mapped, int(res_b))
	return true
}

run_full_sweep :: proc(
	r: ^Gpu_Runner,
	tasks: []mh2.Mh2_Task_32,
	out: []mh2.Mh2_Result_32,
	summaries: []Cell_Summary,
) -> (root: u64, ok: bool) {
	cell_idx := 0
	for cell_idx < mh2.MH2_NUM_CELLS {
		batch_n := min(int(BATCH_CELLS), mh2.MH2_NUM_CELLS - cell_idx)
		t_count := batch_n * int(mh2.MH2_EPISODES_CELL)

		for b := 0; b < batch_n; b += 1 {
			c := cell_idx + b
			rem := c
			h := u32(rem % mh2.MH2_NUM_H); rem /= mh2.MH2_NUM_H
			e := u32(rem % mh2.MH2_NUM_E); rem /= mh2.MH2_NUM_E
			d := u32(rem % mh2.MH2_NUM_D); rem /= mh2.MH2_NUM_D
			cs := u32(rem % mh2.MH2_NUM_C); rem /= mh2.MH2_NUM_C
			bt := u32(rem % mh2.MH2_NUM_B); rem /= mh2.MH2_NUM_B
			ac := u32(rem % mh2.MH2_NUM_A)

			base := b * int(mh2.MH2_EPISODES_CELL)
			for ep := u32(0); ep < mh2.MH2_EPISODES_CELL; ep += 1 {
				tasks[base + int(ep)] = mh2.Mh2_Task_32{
					a_core = ac, b_temp = bt, c_shield = cs, d_mem = d, e_noise = e,
					habitat = h,
					seed = u32(0x2000_0000 + ep * 7919 + h * 104729 + e * 17),
					ticks = mh2.MH2_TICKS,
				}
			}
		}

		if !gpu_dispatch(r, tasks[:t_count], out[:t_count]) { return 0, false }

		for b := 0; b < batch_n; b += 1 {
			c := cell_idx + b
			base := b * int(mh2.MH2_EPISODES_CELL)
			t0 := tasks[base]
			csum := Cell_Summary{
				a_core = t0.a_core, b_temp = t0.b_temp, c_shield = t0.c_shield,
				d_mem = t0.d_mem, e_noise = t0.e_noise, habitat = t0.habitat,
			}
			for ep := 0; ep < int(mh2.MH2_EPISODES_CELL); ep += 1 {
				res := out[base + ep]
				csum.corr_all    += u64(res.correct_all)
				csum.corr_post   += u64(res.correct_post)
				csum.switches    += u64(res.switches)
				csum.ambush_surv += u64(res.ambush_survived)
				csum.work_ops    += u64(res.work_ops)
				csum.ctx_splits  += u64(res.splits_fusions & 0xFFFF)
				csum.ctx_fusions += u64(res.splits_fusions >> 16)
				csum.synth_hits  += u64(res.synth_hits)
				csum.digest_xor  ~= u64(res.state_digest) * 0x9E37_79B9_7F4A_7C15
			}
			summaries[c] = csum
			root = (root ~ csum.digest_xor ~ (csum.corr_all << 11) ~ csum.work_ops) * 0xBF58_476D_1CE4_E5B9
			root ~= root >> 31
		}
		cell_idx += batch_n
	}
	return root, true
}

// Live CBWA v2.5 (`CBWA_ABI_V2_5`) cryptographic sealing & tamper-refusal gate!
run_cbwa_v25_seal_gate :: proc(root: u64, num_cells: u32) -> (ok_all: bool, env_hex: string) {
	payload: [16]u8
	for i := 0; i < 8; i += 1 {
		payload[i] = u8(root >> uint(i * 8))
	}
	for i := 0; i < 4; i += 1 {
		payload[8 + i] = u8(num_cells >> uint(i * 8))
	}
	payload[12] = 'M'; payload[13] = 'H'; payload[14] = '0'; payload[15] = '2'

	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, payload[:])
	dig: [32]u8
	sha2.final(&ctx, dig[:])

	contract := cbwa.Continuation_Contract{
		gen_id                       = 1,
		contract_tier                = .Revision_Capable_Crystal,
		capability_loss_mask         = 0,
		continuation_err_bound_micro = 0,
		event_count                  = u64(num_cells),
		max_causal_height            = 4,
		live_root_count              = 1,
		active_law_count             = 4,
		model_summary_digest         = dig,
		proof_frontier_digest        = dig,
		generation_state_digest      = dig,
		declared_menu_digest         = dig,
		cold_history_digest          = dig,
	}
	parent_dig: [32]u8
	env, v_seal := cbwa.seal_generation_envelope(contract, 0, parent_dig)
	v_ok := cbwa.verify_gen_chain_handoff(&env, .Revision_Capable_Crystal, 0, parent_dig)

	tamp := env
	tamp.event_count += 1
	v_tamp := cbwa.verify_gen_chain_handoff(&tamp, .Revision_Capable_Crystal, 0, parent_dig)

	bad_p := parent_dig
	bad_p[0] = 0xA5
	v_broken := cbwa.verify_gen_chain_handoff(&env, .Revision_Capable_Crystal, 0, bad_p)

	ok_all = (cbwa.CBWA_ABI_V2_5 == 0x00020500 &&
		v_seal == .Ok &&
		v_ok == .Ok &&
		v_tamp == .Digest_Mismatch &&
		v_broken == .Broken_Gen_Chain)

	sb: strings.Builder
	strings.builder_init(&sb)
	for b in env.envelope_digest {
		fmt.sbprintf(&sb, "%02x", b)
	}
	env_hex = strings.to_string(sb)
	return
}

main :: proc() {
	out_dir := "C:\\orraea-odin-target\\heph-mahoraga-a002"
	spv_path := "C:\\orraea-odin-target\\heph-mahoraga-a002\\spv\\mahoraga_a002.spv"
	for i := 1; i + 1 < len(os.args); i += 1 {
		if os.args[i] == "--out-dir" { out_dir = os.args[i + 1] }
		if os.args[i] == "--spv"     { spv_path = os.args[i + 1] }
	}

	runner: Gpu_Runner
	if !gpu_init(&runner, spv_path) { os.exit(1) }
	defer gpu_destroy(&runner)

	tasks := make([]mh2.Mh2_Task_32, MAX_BATCH)
	out   := make([]mh2.Mh2_Result_32, MAX_BATCH)
	summaries := make([]Cell_Summary, mh2.MH2_NUM_CELLS)
	defer { delete(tasks); delete(out); delete(summaries) }

	// --- 1. 4,096-Episode GPU <-> CPU Bit-Exact Parity Audit (covers ALL 2,880 cells!) ---
	PARITY_N :: 4096
	for i := 0; i < PARITY_N; i += 1 {
		c := i % mh2.MH2_NUM_CELLS
		rem := c
		h := u32(rem % mh2.MH2_NUM_H); rem /= mh2.MH2_NUM_H
		e := u32(rem % mh2.MH2_NUM_E); rem /= mh2.MH2_NUM_E
		d := u32(rem % mh2.MH2_NUM_D); rem /= mh2.MH2_NUM_D
		cs := u32(rem % mh2.MH2_NUM_C); rem /= mh2.MH2_NUM_C
		bt := u32(rem % mh2.MH2_NUM_B); rem /= mh2.MH2_NUM_B
		ac := u32(rem % mh2.MH2_NUM_A)
		tasks[i] = mh2.Mh2_Task_32{
			a_core = ac, b_temp = bt, c_shield = cs, d_mem = d, e_noise = e,
			habitat = h, seed = u32(0x66BB_0001 + i * 3571), ticks = mh2.MH2_TICKS,
		}
	}
	if !gpu_dispatch(&runner, tasks[:PARITY_N], out[:PARITY_N]) {
		fmt.eprintln("Parity GPU dispatch failed")
		os.exit(1)
	}
	parity_mm := 0
	for i := 0; i < PARITY_N; i += 1 {
		cpu_r := mh2.mh2_run_episode_cpu(tasks[i])
		if cpu_r != out[i] {
			if parity_mm < 5 {
				fmt.eprintf("PARITY MISMATCH idx=%d task=%v cpu=%v gpu=%v\n", i, tasks[i], cpu_r, out[i])
			}
			parity_mm += 1
		}
	}
	fmt.printf("[PARITY] GPU <-> CPU bit-exact audit: %d / %d mismatches\n", parity_mm, PARITY_N)
	if parity_mm != 0 { os.exit(2) }

	// --- 2. Full 11,796,480-Episode Dual-Run Hephaestus Factorial ---
	t0 := time.now()
	root1, ok1 := run_full_sweep(&runner, tasks, out, summaries)
	wall_ms := time.duration_milliseconds(time.since(t0))
	if !ok1 { os.exit(1) }

	summaries2 := make([]Cell_Summary, mh2.MH2_NUM_CELLS)
	defer delete(summaries2)
	root2, ok2 := run_full_sweep(&runner, tasks, out, summaries2)
	if !ok2 || root1 != root2 {
		fmt.eprintf("DUAL-RUN DETERMINISM MISMATCH: root1=0x%016x root2=0x%016x\n", root1, root2)
		os.exit(3)
	}

	// --- 3. Live CBWA v2.5 Cryptographic Sealing Gate ---
	cbwa_ok, cbwa_env_hex := run_cbwa_v25_seal_gate(root1, mh2.MH2_NUM_CELLS)
	defer delete(cbwa_env_hex)
	fmt.printf("[CBWA v2.5] ABI=0x%08x verified=%v env=%s\n", cbwa.CBWA_ABI_V2_5, cbwa_ok, cbwa_env_hex[:16])
	if !cbwa_ok { os.exit(4) }

	fmt.printf("[HEPHAESTUS] Dual-run bit-exact root=0x%016x | Run1 wall=%.1f ms | GPU=%.1f ms | dispatches=%d\n",
		root1, wall_ms, runner.gpu_ms_tot, runner.dispatches)

	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	dev_name := string(runner.ctx.caps.device_name[:runner.ctx.caps.device_name_len])
	fmt.sbprintln(&b, "{")
	fmt.sbprintln(&b, `  "experiment": "heph-mahoraga-a002",`)
	fmt.sbprintln(&b, `  "tile_index": 105,`)
	fmt.sbprintln(&b, `  "predecessor": "heph-mahoraga-a001",`)
	fmt.sbprintln(&b, `  "authority": "proposed",`)
	fmt.sbprintln(&b, `  "qualification": "HOLD",`)
	fmt.sbprintf(&b,  "  \"device\": \"%s\",\n", dev_name)
	fmt.sbprintf(&b,  "  \"validation_enabled\": %v,\n", runner.ctx.caps.validation_enabled)
	fmt.sbprintf(&b,  "  \"num_archs\": %d,\n", mh2.MH2_NUM_ARCHS)
	fmt.sbprintf(&b,  "  \"num_habitats\": %d,\n", mh2.MH2_NUM_H)
	fmt.sbprintf(&b,  "  \"num_cells\": %d,\n", mh2.MH2_NUM_CELLS)
	fmt.sbprintf(&b,  "  \"episodes_per_cell\": %d,\n", mh2.MH2_EPISODES_CELL)
	fmt.sbprintf(&b,  "  \"ticks_per_episode\": %d,\n", mh2.MH2_TICKS)
	fmt.sbprintf(&b,  "  \"total_episodes\": %d,\n", u64(mh2.MH2_NUM_CELLS) * u64(mh2.MH2_EPISODES_CELL))
	fmt.sbprintf(&b,  "  \"total_ticks\": %d,\n", u64(mh2.MH2_NUM_CELLS) * u64(mh2.MH2_EPISODES_CELL) * u64(mh2.MH2_TICKS))
	fmt.sbprintf(&b,  "  \"parity_tested\": %d,\n", PARITY_N)
	fmt.sbprintf(&b,  "  \"parity_mismatches\": %d,\n", parity_mm)
	fmt.sbprintf(&b,  "  \"dual_run_exact\": true,\n")
	fmt.sbprintf(&b,  "  \"final_receipt_root\": \"0x%016x\",\n", root1)
	fmt.sbprintf(&b,  "  \"cbwa_v25_abi\": \"0x%08x\",\n", cbwa.CBWA_ABI_V2_5)
	fmt.sbprintf(&b,  "  \"cbwa_v25_verified\": %v,\n", cbwa_ok)
	fmt.sbprintf(&b,  "  \"cbwa_v25_envelope_digest\": \"%s\",\n", cbwa_env_hex)
	fmt.sbprintf(&b,  "  \"run1_wall_ms\": %d,\n", i64(wall_ms))
	fmt.sbprintf(&b,  "  \"gpu_kernel_ms_total_2runs\": %d,\n", i64(runner.gpu_ms_tot))
	fmt.sbprintf(&b,  "  \"dispatches_total_2runs\": %d,\n", runner.dispatches)
	fmt.sbprintln(&b, `  "cells": [`)

	for s, idx in summaries {
		comma := "," if idx < len(summaries) - 1 else ""
		fmt.sbprintf(
			&b,
			"    {{\"a\":%d,\"b\":%d,\"c\":%d,\"d\":%d,\"e\":%d,\"h\":%d,\"corr_all\":%d,\"corr_post\":%d,\"switches\":%d,\"ambush_surv\":%d,\"work_ops\":%d,\"ctx_splits\":%d,\"ctx_fusions\":%d,\"synth_hits\":%d,\"dig\":\"0x%016x\"}}%s\n",
			s.a_core, s.b_temp, s.c_shield, s.d_mem, s.e_noise, s.habitat,
			s.corr_all, s.corr_post, s.switches, s.ambush_surv, s.work_ops, s.ctx_splits, s.ctx_fusions, s.synth_hits, s.digest_xor,
			comma,
		)
	}
	fmt.sbprintln(&b, "  ]")
	fmt.sbprintln(&b, "}")

	json_path := fmt.tprintf("%s\\mahoraga_a002_results.json", out_dir)
	if err := os.write_entire_file(json_path, transmute([]u8)strings.to_string(b)); err != nil {
		fmt.eprintln("Failed writing JSON:", err)
		os.exit(1)
	}
	fmt.println("[HEPHAESTUS] Wrote:", json_path)
}
