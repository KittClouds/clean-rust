package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import heph "../../hephaestus/src"
import sf4  "../src"

BATCH_CELLS :: u32(32)
MAX_BATCH   :: BATCH_CELLS * sf4.SF4_EPISODES_CELL

Gpu_Runner :: struct {
	ctx: ^heph.Heph_Vk_Ctx, pipe: heph.Heph_Pipeline, has_gpu: bool,
	stg_t, dev_t, dev_d, dev_r, stg_r: heph.Heph_Buffer,
	gpu_ms: f64, dispatches: u64,
}

Cell_Sum :: struct {
	o, g, f, e, h: u32,
	ca, cp, sw, wv, ops, hops, bs, dig: u64,
}

gpu_init :: proc(r: ^Gpu_Runner, spv: string) -> bool {
	ctx, err := heph.heph_vk_init(true); if err != .None { return false }
	pipe, perr := heph.heph_pipe_load(ctx, spv); if perr != .None { heph.heph_vk_destroy(ctx); return false }
	tb := u64(MAX_BATCH) * size_of(sf4.Sf4_Task_32); rb := u64(MAX_BATCH) * size_of(sf4.Sf4_Result_32)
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

gpu_run :: proc(r: ^Gpu_Runner, tasks: []sf4.Sf4_Task_32, out: []sf4.Sf4_Result_32) -> bool {
	cnt := u32(len(tasks)); if cnt == 0 { return true }
	tb := u64(cnt) * size_of(sf4.Sf4_Task_32); rb := u64(cnt) * size_of(sf4.Sf4_Result_32)
	mem.copy(r.stg_t.mapped, &tasks[0], int(tb))
	if heph.heph_copy_buf(r.ctx, &r.stg_t, &r.dev_t, tb) != .None { return false }
	dt, derr := heph.heph_dispatch_timed(r.ctx, &r.pipe, &r.dev_t, &r.dev_d, &r.dev_r, heph.Push_Params{n = cnt}, (cnt + sf4.SF4_WG_SIZE - 1) / sf4.SF4_WG_SIZE)
	if derr != .None { return false }
	r.gpu_ms += dt; r.dispatches += 1
	if heph.heph_copy_buf(r.ctx, &r.dev_r, &r.stg_r, rb) != .None { return false }
	mem.copy(&out[0], r.stg_r.mapped, int(rb))
	return true
}

run_sweep :: proc(r: ^Gpu_Runner, tasks: []sf4.Sf4_Task_32, out: []sf4.Sf4_Result_32, sums: []Cell_Sum) -> (root: u64, ok: bool) {
	ci := 0
	for ci < sf4.SF4_NUM_CELLS {
		bn := min(int(BATCH_CELLS), sf4.SF4_NUM_CELLS - ci)
		tc := bn * int(sf4.SF4_EPISODES_CELL)
		for b := 0; b < bn; b += 1 {
			c := ci + b; rem := c
			h := u32(rem % sf4.SF4_NUM_H); rem /= sf4.SF4_NUM_H
			e := u32(rem % sf4.SF4_NUM_E); rem /= sf4.SF4_NUM_E
			f := u32(rem % sf4.SF4_NUM_F); rem /= sf4.SF4_NUM_F
			g := u32(rem % sf4.SF4_NUM_G); rem /= sf4.SF4_NUM_G
			o := u32(rem % sf4.SF4_NUM_O)
			base := b * int(sf4.SF4_EPISODES_CELL)
			for ep := u32(0); ep < sf4.SF4_EPISODES_CELL; ep += 1 {
				tasks[base + int(ep)] = sf4.Sf4_Task_32{order_id = o, geom_id = g, fix_id = f, noise_id = e, habitat = h, seed = u32(0x4400_0000 + ep * 7919 + h * 104729 + e * 17), ticks = sf4.SF4_TICKS}
			}
		}
		if !gpu_run(r, tasks[:tc], out[:tc]) { return 0, false }
		for b := 0; b < bn; b += 1 {
			c := ci + b; base := b * int(sf4.SF4_EPISODES_CELL); t0 := tasks[base]
			cs := Cell_Sum{o = t0.order_id, g = t0.geom_id, f = t0.fix_id, e = t0.noise_id, h = t0.habitat}
			for ep := 0; ep < int(sf4.SF4_EPISODES_CELL); ep += 1 {
				res := out[base + ep]
				cs.ca += u64(res.correct_all); cs.cp += u64(res.correct_post); cs.sw += u64(res.switches)
				cs.wv += u64(res.wv_vetoes); cs.ops += u64(res.work_ops); cs.hops += u64(res.msg_hops); cs.bs += u64(res.branch_saves)
				cs.dig ~= u64(res.state_digest) * 0x9E37_79B9_7F4A_7C15
			}
			sums[c] = cs
			root = (root ~ cs.dig ~ (cs.ca << 11) ~ cs.ops) * 0xBF58_476D_1CE4_E5B9
			root ~= root >> 31
		}
		ci += bn
	}
	return root, true
}

main :: proc() {
	out_dir := "C:\\orraea-odin-target\\heph-spaghetti-fano-a004"
	spv := "C:\\orraea-odin-target\\heph-spaghetti-fano-a004\\spv\\spaghetti_fano_a004.spv"
	for i := 1; i + 1 < len(os.args); i += 1 {
		if os.args[i] == "--out-dir" { out_dir = os.args[i + 1] }
		if os.args[i] == "--spv" { spv = os.args[i + 1] }
	}
	r: Gpu_Runner
	if !gpu_init(&r, spv) { os.exit(1) }
	defer gpu_destroy(&r)

	tasks := make([]sf4.Sf4_Task_32, MAX_BATCH); out := make([]sf4.Sf4_Result_32, MAX_BATCH)
	sums := make([]Cell_Sum, sf4.SF4_NUM_CELLS)
	defer { delete(tasks); delete(out); delete(sums) }

	PARITY_N :: 4096
	for i := 0; i < PARITY_N; i += 1 {
		c := i % sf4.SF4_NUM_CELLS; rem := c
		h := u32(rem % sf4.SF4_NUM_H); rem /= sf4.SF4_NUM_H
		e := u32(rem % sf4.SF4_NUM_E); rem /= sf4.SF4_NUM_E
		f := u32(rem % sf4.SF4_NUM_F); rem /= sf4.SF4_NUM_F
		g := u32(rem % sf4.SF4_NUM_G); rem /= sf4.SF4_NUM_G
		o := u32(rem % sf4.SF4_NUM_O)
		tasks[i] = sf4.Sf4_Task_32{order_id = o, geom_id = g, fix_id = f, noise_id = e, habitat = h, seed = u32(0xBBFF_0001 + i * 3571), ticks = sf4.SF4_TICKS}
	}
	if !gpu_run(&r, tasks[:PARITY_N], out[:PARITY_N]) { os.exit(1) }
	mm := 0
	for i := 0; i < PARITY_N; i += 1 {
		cr := sf4.sf4_run_episode_cpu(tasks[i])
		if cr != out[i] {
			if mm < 5 { fmt.printf("  MM[%d] cpu=%v gpu=%v\n", i, cr, out[i]) }
			mm += 1
		}
	}
	fmt.printf("[PARITY] GPU <-> CPU bit-exact audit: %d / %d mismatches\n", mm, PARITY_N)
	if mm != 0 { os.exit(2) }

	t0 := time.now()
	root1, ok1 := run_sweep(&r, tasks, out, sums)
	wall_ms := time.duration_milliseconds(time.since(t0))
	if !ok1 { os.exit(1) }
	sums2 := make([]Cell_Sum, sf4.SF4_NUM_CELLS); defer delete(sums2)
	root2, ok2 := run_sweep(&r, tasks, out, sums2)
	if !ok2 || root1 != root2 { os.exit(3) }

	fmt.printf("[SNAKE-A004] Dual-run bit-exact root=0x%016x | Run1 wall=%.1f ms | GPU=%.1f ms\n", root1, wall_ms, r.gpu_ms)

	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{")
	fmt.sbprintf(&b, "  \"num_cells\": %d, \"total_episodes\": %d, \"parity_mm\": %d, \"final_root\": \"0x%016x\", \"wall_ms\": %d,\n",
		sf4.SF4_NUM_CELLS, u64(sf4.SF4_NUM_CELLS) * u64(sf4.SF4_EPISODES_CELL), mm, root1, i64(wall_ms))
	fmt.sbprintln(&b, `  "cells": [`)
	for s, idx in sums {
		comma := "," if idx < len(sums) - 1 else ""
		fmt.sbprintf(&b, "    {{\"o\":%d,\"g\":%d,\"f\":%d,\"e\":%d,\"h\":%d,\"ca\":%d,\"cp\":%d,\"sw\":%d,\"wv\":%d,\"ops\":%d,\"hops\":%d,\"bs\":%d}}%s\n",
			s.o, s.g, s.f, s.e, s.h, s.ca, s.cp, s.sw, s.wv, s.ops, s.hops, s.bs, comma)
	}
	fmt.sbprintln(&b, "  ]")
	fmt.sbprintln(&b, "}")
	if err := os.write_entire_file(fmt.tprintf("%s\\sf4_results.json", out_dir), transmute([]u8)strings.to_string(b)); err != nil { os.exit(1) }
}
