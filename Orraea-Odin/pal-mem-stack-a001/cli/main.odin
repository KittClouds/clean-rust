package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import heph "../../hephaestus/src"
import pms  "../src"

BATCH_CELLS :: u32(64)
MAX_BATCH   :: BATCH_CELLS * pms.PMS_EPISODES_CELL

Gpu_Runner :: struct {
	ctx: ^heph.Heph_Vk_Ctx, pipe: heph.Heph_Pipeline, has_gpu: bool,
	stg_t, dev_t, dev_d, dev_r, stg_r: heph.Heph_Buffer,
	gpu_ms: f64, dispatches: u64,
}

Cell_Sum :: struct {
	s, p, a: u32,
	ex, ca, sw, fm, ops, bo, dig: u64,
}

gpu_init :: proc(r: ^Gpu_Runner, spv: string) -> bool {
	ctx, err := heph.heph_vk_init(true); if err != .None { return false }
	pipe, perr := heph.heph_pipe_load(ctx, spv); if perr != .None { heph.heph_vk_destroy(ctx); return false }
	tb := u64(MAX_BATCH) * size_of(pms.Pms_Task_32); rb := u64(MAX_BATCH) * size_of(pms.Pms_Result_32)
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

gpu_run :: proc(r: ^Gpu_Runner, tasks: []pms.Pms_Task_32, out: []pms.Pms_Result_32) -> bool {
	cnt := u32(len(tasks)); if cnt == 0 { return true }
	tb := u64(cnt) * size_of(pms.Pms_Task_32); rb := u64(cnt) * size_of(pms.Pms_Result_32)
	mem.copy(r.stg_t.mapped, &tasks[0], int(tb))
	if heph.heph_copy_buf(r.ctx, &r.stg_t, &r.dev_t, tb) != .None { return false }
	dt, derr := heph.heph_dispatch_timed(r.ctx, &r.pipe, &r.dev_t, &r.dev_d, &r.dev_r, heph.Push_Params{n = cnt}, (cnt + pms.PMS_WG_SIZE - 1) / pms.PMS_WG_SIZE)
	if derr != .None { return false }
	r.gpu_ms += dt; r.dispatches += 1
	if heph.heph_copy_buf(r.ctx, &r.dev_r, &r.stg_r, rb) != .None { return false }
	mem.copy(&out[0], r.stg_r.mapped, int(rb))
	return true
}

run_sweep :: proc(r: ^Gpu_Runner, tasks: []pms.Pms_Task_32, out: []pms.Pms_Result_32, sums: []Cell_Sum) -> (root: u64, ok: bool) {
	tc := int(BATCH_CELLS) * int(pms.PMS_EPISODES_CELL)
	for c := 0; c < pms.PMS_NUM_CELLS; c += 1 {
		rem := c
		a := u32(rem % pms.PMS_NUM_A); rem /= pms.PMS_NUM_A
		p := u32(rem % pms.PMS_NUM_P); rem /= pms.PMS_NUM_P
		s := u32(rem % pms.PMS_NUM_S)
		base := c * int(pms.PMS_EPISODES_CELL)
		for ep := u32(0); ep < pms.PMS_EPISODES_CELL; ep += 1 {
			tasks[base + int(ep)] = pms.Pms_Task_32{sub_id = s, pal_id = p, attack_id = a, seed = u32(0x9A00_0000 + ep * 7919 + u32(c) * 104729)}
		}
	}
	if !gpu_run(r, tasks[:tc], out[:tc]) { return 0, false }
	for c := 0; c < pms.PMS_NUM_CELLS; c += 1 {
		base := c * int(pms.PMS_EPISODES_CELL); t0 := tasks[base]
		cs := Cell_Sum{s = t0.sub_id, p = t0.pal_id, a = t0.attack_id}
		for ep := 0; ep < int(pms.PMS_EPISODES_CELL); ep += 1 {
			res := out[base + ep]
			cs.ex += u64(res.exact_ok); cs.ca += u64(res.caught); cs.sw += u64(res.silent_wrong)
			cs.fm += u64(res.false_melt); cs.ops += u64(res.work_ops); cs.bo += u64(res.bytes_oh)
			cs.dig ~= u64(res.state_digest) * 0x9E37_79B9_7F4A_7C15
		}
		sums[c] = cs
		root = (root ~ cs.dig ~ (cs.ex << 11) ~ cs.ops) * 0xBF58_476D_1CE4_E5B9
		root ~= root >> 31
	}
	return root, true
}

main :: proc() {
	out_dir := "C:\\orraea-odin-target\\pal-mem-stack-a001"
	spv := "C:\\orraea-odin-target\\pal-mem-stack-a001\\spv\\pal_mem_stack_a001.spv"
	for i := 1; i + 1 < len(os.args); i += 1 {
		if os.args[i] == "--out-dir" { out_dir = os.args[i + 1] }
		if os.args[i] == "--spv" { spv = os.args[i + 1] }
	}
	r: Gpu_Runner
	if !gpu_init(&r, spv) { os.exit(1) }
	defer gpu_destroy(&r)

	tasks := make([]pms.Pms_Task_32, MAX_BATCH); out := make([]pms.Pms_Result_32, MAX_BATCH)
	sums := make([]Cell_Sum, pms.PMS_NUM_CELLS)
	defer { delete(tasks); delete(out); delete(sums) }

	PARITY_N :: 4096
	for i := 0; i < PARITY_N; i += 1 {
		c := i % pms.PMS_NUM_CELLS; rem := c
		a := u32(rem % pms.PMS_NUM_A); rem /= pms.PMS_NUM_A
		p := u32(rem % pms.PMS_NUM_P); rem /= pms.PMS_NUM_P
		s := u32(rem % pms.PMS_NUM_S)
		tasks[i] = pms.Pms_Task_32{sub_id = s, pal_id = p, attack_id = a, seed = u32(0xAA11_0001 + i * 3571)}
	}
	if !gpu_run(&r, tasks[:PARITY_N], out[:PARITY_N]) { os.exit(1) }
	mm := 0
	for i := 0; i < PARITY_N; i += 1 {
		cr := pms.pms_run_episode_cpu(tasks[i])
		if cr != out[i] { mm += 1 }
	}
	fmt.printf("[PARITY] GPU <-> CPU bit-exact audit: %d / %d mismatches\n", mm, PARITY_N)
	if mm != 0 { os.exit(2) }

	t0 := time.now()
	root1, ok1 := run_sweep(&r, tasks, out, sums)
	wall_ms := time.duration_milliseconds(time.since(t0))
	if !ok1 { os.exit(1) }
	sums2 := make([]Cell_Sum, pms.PMS_NUM_CELLS); defer delete(sums2)
	root2, ok2 := run_sweep(&r, tasks, out, sums2)
	if !ok2 || root1 != root2 { os.exit(3) }

	fmt.printf("[PAL-MEM-STACK-A001] Dual-run bit-exact root=0x%016x | Run1 wall=%.1f ms | GPU=%.1f ms\n", root1, wall_ms, r.gpu_ms)

	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{")
	fmt.sbprintf(&b, "  \"num_cells\": %d, \"total_episodes\": %d, \"parity_mm\": %d, \"final_root\": \"0x%016x\", \"wall_ms\": %d,\n",
		pms.PMS_NUM_CELLS, u64(pms.PMS_NUM_CELLS) * u64(pms.PMS_EPISODES_CELL), mm, root1, i64(wall_ms))
	fmt.sbprintln(&b, `  "cells": [`)
	for s, idx in sums {
		comma := "," if idx < len(sums) - 1 else ""
		fmt.sbprintf(&b, "    {{\"s\":%d,\"p\":%d,\"a\":%d,\"ex\":%d,\"ca\":%d,\"sw\":%d,\"fm\":%d,\"ops\":%d,\"bo\":%d}}%s\n",
			s.s, s.p, s.a, s.ex, s.ca, s.sw, s.fm, s.ops, s.bo, comma)
	}
	fmt.sbprintln(&b, "  ]")
	fmt.sbprintln(&b, "}")
	if err := os.write_entire_file(fmt.tprintf("%s\\pms_results.json", out_dir), transmute([]u8)strings.to_string(b)); err != nil { os.exit(1) }
}
