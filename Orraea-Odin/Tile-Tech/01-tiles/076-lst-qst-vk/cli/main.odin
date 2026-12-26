package main

// ============================================================================
// LST-QST-VK CLI · Bit-Exact Vulkan 1.3 Parity Audit & Crossover Benchmark
// Reuses frozen hephaestus/src, liquid_transducer-a003/src, qst/src read-only.
// Zero `do`. Reports real Khronos validation errors, byte-exact parity counts,
// hardware GPU timestamps vs Odin CPU timings, and deterministic receipt roots.
// ============================================================================

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import heph "../../hephaestus/src"
import lst "../../liquid_transducer-a003/src"
import qst "../../qst/src"
import lk "../src"

Uvec2 :: [2]u32

first_diff :: proc(a, b: []u8) -> int {
	for k in 0..<len(a) {
		if a[k] != b[k] { return k }
	}
	return -1
}

copy_to_buf :: proc(ctx: ^heph.Heph_Vk_Ctx, dst: ^heph.Heph_Buffer, data: []u8) -> bool {
	if dst.mapped == nil { return false }
	mem.copy(dst.mapped, raw_data(data), len(data))
	return true
}

read_from_buf :: proc(ctx: ^heph.Heph_Vk_Ctx, src: ^heph.Heph_Buffer, dst: []u8) -> bool {
	if src.mapped == nil { return false }
	mem.copy(raw_data(dst), src.mapped, len(dst))
	return true
}

run_lst_parity :: proc(ctx: ^heph.Heph_Vk_Ctx, pipe: ^heph.Heph_Pipeline) -> (mismatches: u64, cell_mm: u64, rec_mm: u64, ok: bool) {
	N :: 1024
	TICKS :: 160 // covers liquid -> viscous -> crystal -> local melt -> refreeze -> broad melt -> shelter wake + OOD + NONE!
	cells_cpu := make([]lst.Lst_Cell_640, N)
	defer delete(cells_cpu)
	cells_gpu := make([]lst.Lst_Cell_640, N)
	defer delete(cells_gpu)
	recs_gpu := make([]lst.Lst_Receipt_64, N)
	defer delete(recs_gpu)
	inps := make([]Uvec2, N)
	defer delete(inps)

	rng := u64(0x1570_A003_BEEF)
	for i in 0..<N {
		pl: lst.Lst_Plasticity = .SELECTIVE
		switch i % 3 {
		case 0: pl = .SELECTIVE
		case 1: pl = .RELEARN
		case:   pl = .OFF
		}
		lst.lst_cell_init(&cells_cpu[i], pl)
		if (i & 3) == 0 {
			// Seed half the cells directly as crystals to stress selective plasticity immediately!
			lst.lst_load_crystal(&cells_cpu[i], 0x6996_9669_9669_6996, 0xFFFF_FFFF_FFFF_FFFF)
		}
		cells_gpu[i] = cells_cpu[i]
		// Give each cell a unique seed when running multi-tick mode
		s := lk.lk_sm64_next(&rng)
		inps[i] = Uvec2{u32(s & 0xFFFF_FFFF), u32(s >> 32)}
	}

	// Single-tick exact sequence test (exercises OOD, label=NONE, and 1-step exactness)
	sz_cells := u64(N * size_of(lst.Lst_Cell_640))
	sz_inp   := u64(N * size_of(Uvec2))
	sz_rec   := u64(N * size_of(lst.Lst_Receipt_64))
	b_cells, e0 := heph.heph_buf_create(ctx, sz_cells, false)
	b_inp,   e1 := heph.heph_buf_create(ctx, sz_inp, false)
	b_rec,   e2 := heph.heph_buf_create(ctx, sz_rec, false)
	if e0 != .None || e1 != .None || e2 != .None { return 0, 0, 0, false }
	defer { heph.heph_buf_destroy(ctx, &b_cells); heph.heph_buf_destroy(ctx, &b_inp); heph.heph_buf_destroy(ctx, &b_rec) }

	// Phase A: 160-tick multi-tick parity using PRNG stream (p1=1)
	_ = copy_to_buf(ctx, &b_cells, mem.slice_to_bytes(cells_gpu))
	_ = copy_to_buf(ctx, &b_inp, mem.slice_to_bytes(inps))
	pc := heph.Push_Params{n = N, p0 = TICKS, p1 = 1}
	_, derr := heph.heph_dispatch_timed(ctx, pipe, &b_cells, &b_inp, &b_rec, pc, (N + 127) / 128)
	if derr != .None { return 0, 0, 0, false }
	_ = read_from_buf(ctx, &b_cells, mem.slice_to_bytes(cells_gpu))
	_ = read_from_buf(ctx, &b_rec, mem.slice_to_bytes(recs_gpu))

	for i in 0..<N {
		rstate := u64(inps[i][0]) | (u64(inps[i][1]) << 32)
		for t in 0..<TICKS {
			r := lk.lk_sm64_next(&rstate)
			addr := u8(r & 63)
			tmask := u64(0x6996_9669_9669_6996) if t < (TICKS / 2) else u64(0x9669_6996_6996_9669)
			want := (tmask >> addr) & 1
			lbl: lst.Lst_Label = .ONE if want == 1 else .ZERO
			_, _ = lst.lst_tick(&cells_cpu[i], addr, lbl)
		}
		cb := mem.ptr_to_bytes(&cells_cpu[i])
		gb := mem.ptr_to_bytes(&cells_gpu[i])
		if mem.compare_byte_ptrs(raw_data(cb), raw_data(gb), len(cb)) != 0 {
			cell_mm += 1
			if cell_mm == 1 {
				k := first_diff(cb, gb)
				if k >= 0 {
					fmt.printf("LST_FIRST_CELL_DIFF i=%d byte=%d cpu=0x%02x gpu=0x%02x | cpu_lut=0x%016x gpu_lut=0x%016x cpu_sh0_lut=0x%016x gpu_sh0_lut=0x%016x cpu_sh0_kn=0x%016x gpu_sh0_kn=0x%016x cpu_pt=%d gpu_pt=%d cpu_rt=%d gpu_rt=%d cpu_shlen=%d gpu_shlen=%d\n",
						i, k, cb[k], gb[k], cells_cpu[i].lut, cells_gpu[i].lut,
						cells_cpu[i].shelter[0].lut, cells_gpu[i].shelter[0].lut,
						cells_cpu[i].shelter[0].known, cells_gpu[i].shelter[0].known,
						int(cells_cpu[i].probe_ticks), int(cells_gpu[i].probe_ticks),
						int(cells_cpu[i].rearm_ticks), int(cells_gpu[i].rearm_ticks),
						int(cells_cpu[i].shelter_len), int(cells_gpu[i].shelter_len))
				}
			}
		}
		rb := mem.ptr_to_bytes(&cells_cpu[i].last)
		grb := mem.ptr_to_bytes(&recs_gpu[i])
		if mem.compare_byte_ptrs(raw_data(rb), raw_data(grb), len(rb)) != 0 {
			rec_mm += 1
		}
	}

	// Phase B: Single-tick explicit edge cases (OOD addr=200, label=NONE, addr=63)
	for i in 0..<N {
		addr := u32(200) if (i % 5 == 0) else u32(i & 63)
		lbl  := u32(0) if (i % 3 == 0) else u32(1 + (i & 1))
		inps[i] = Uvec2{addr | (lbl << 8), 0}
	}
	_ = copy_to_buf(ctx, &b_inp, mem.slice_to_bytes(inps))
	pc2 := heph.Push_Params{n = N, p0 = 1, p1 = 0}
	_, derr2 := heph.heph_dispatch_timed(ctx, pipe, &b_cells, &b_inp, &b_rec, pc2, (N + 127) / 128)
	if derr2 != .None { return 0, 0, 0, false }
	_ = read_from_buf(ctx, &b_cells, mem.slice_to_bytes(cells_gpu))
	_ = read_from_buf(ctx, &b_rec, mem.slice_to_bytes(recs_gpu))
	for i in 0..<N {
		addr := u8(inps[i][0] & 0xFF)
		lbl  := lst.Lst_Label((inps[i][0] >> 8) & 0xFF)
		_, _ = lst.lst_tick(&cells_cpu[i], addr, lbl)
		cb := mem.ptr_to_bytes(&cells_cpu[i])
		gb := mem.ptr_to_bytes(&cells_gpu[i])
		if mem.compare_byte_ptrs(raw_data(cb), raw_data(gb), len(cb)) != 0 { cell_mm += 1 }
		rb := mem.ptr_to_bytes(&cells_cpu[i].last)
		grb := mem.ptr_to_bytes(&recs_gpu[i])
		if mem.compare_byte_ptrs(raw_data(rb), raw_data(grb), len(rb)) != 0 { rec_mm += 1 }
	}
	mismatches = cell_mm + rec_mm
	return mismatches, cell_mm, rec_mm, true
}

run_qst_parity :: proc(ctx: ^heph.Heph_Vk_Ctx, pipe: ^heph.Heph_Pipeline) -> (mismatches: u64, slot_mm: u64, rec_mm: u64, ok: bool) {
	N :: 1024
	TICKS :: 24
	cpu_s := make([]qst.Qst_State, N)
	defer delete(cpu_s)
	cpu_c := make([]qst.Qst_Chain, N)
	defer delete(cpu_c)
	cpu_r := make([]qst.Qst_Receipt_64, N)
	defer delete(cpu_r)
	gpu_sl := make([]lk.Qst_Vk_Slot_320, N)
	defer delete(gpu_sl)
	gpu_r := make([]qst.Qst_Receipt_64, N)
	defer delete(gpu_r)
	inps := make([]Uvec2, N)
	defer delete(inps)

	for i in 0..<N {
		cpu_s[i] = qst.state_uniform()
		cpu_c[i] = qst.Qst_Chain{root = u64(0x9570_0001 + i), epoch = 0}
		gpu_sl[i] = lk.qst_pack_slot(&cpu_s[i], &cpu_c[i])
		mode := u32(i % 2) // 0=GROVER_CRYO, 1=PARITY_CRYO
		mean_d := u32(1) if (i & 1) == 1 else u32(0)
		inps[i] = Uvec2{mode << 24, 2 | (3 << 8) | (4 << 16) | (mean_d << 24)}
	}

	b_sl,  e0 := heph.heph_buf_create(ctx, u64(N * size_of(lk.Qst_Vk_Slot_320)), false)
	b_inp, e1 := heph.heph_buf_create(ctx, u64(N * size_of(Uvec2)), false)
	b_rec, e2 := heph.heph_buf_create(ctx, u64(N * size_of(qst.Qst_Receipt_64)), false)
	if e0 != .None || e1 != .None || e2 != .None { return 0, 0, 0, false }
	defer { heph.heph_buf_destroy(ctx, &b_sl); heph.heph_buf_destroy(ctx, &b_inp); heph.heph_buf_destroy(ctx, &b_rec) }

	// Phase A: Multi-tick GROVER_CRYO (WHT + mean_diffusion) and PARITY_CRYO
	_ = copy_to_buf(ctx, &b_sl, mem.slice_to_bytes(gpu_sl))
	_ = copy_to_buf(ctx, &b_inp, mem.slice_to_bytes(inps))
	pc := heph.Push_Params{n = N, p0 = TICKS, p1 = 1}
	_, derr := heph.heph_dispatch_timed(ctx, pipe, &b_sl, &b_inp, &b_rec, pc, (N + 127) / 128)
	if derr != .None { return 0, 0, 0, false }
	_ = read_from_buf(ctx, &b_sl, mem.slice_to_bytes(gpu_sl))
	_ = read_from_buf(ctx, &b_rec, mem.slice_to_bytes(gpu_r))

	for i in 0..<N {
		mode := (inps[i][0] >> 24) & 0xFF
		mean_d := ((inps[i][1] >> 24) & 1) != 0
		cfg := qst.Cryo_Config{freeze_streak = 2, thaw_suspicion = 3, max_epoch_ticks = 4, mean_diffusion = mean_d}
		rng := u64(i) ~ 0x9E37_79B9_7F4A_7C15
		for t in 0..<TICKS {
			r := lk.lk_sm64_next(&rng)
			target := u8(i & 15) if t < (TICKS / 2) else u8((i + 5) & 15)
			if mode == 1 {
				m := qst.parity_code(target)
				if (r & 15) == 0 { m ~= u16(1) << uint((r >> 4) & 15) }
				cpu_r[i] = qst.qst_parity_cryo_step(&cpu_s[i], &cpu_c[i], cfg, m)
			} else {
				m := u16(1) << uint(target)
				cpu_r[i] = qst.qst_grover_cryo_step(&cpu_s[i], &cpu_c[i], cfg, m)
			}
		}
		exp_sl := lk.qst_pack_slot(&cpu_s[i], &cpu_c[i])
		cb := mem.ptr_to_bytes(&exp_sl)
		gb := mem.ptr_to_bytes(&gpu_sl[i])
		if mem.compare_byte_ptrs(raw_data(cb), raw_data(gb), len(cb)) != 0 {
			slot_mm += 1
			if slot_mm == 1 {
				k := first_diff(cb, gb)
				if k >= 0 {
					fmt.printf("QST_FIRST_SLOT_DIFF i=%d mode=%d byte=%d cpu=0x%02x gpu=0x%02x | cpu_fz=%d gpu_fz=%d cpu_sym=%d gpu_sym=%d cpu_susp=%d gpu_susp=%d cpu_ws=%d gpu_ws=%d\n",
						i, mode, k, cb[k], gb[k],
						exp_sl.packed0 & 0xFF, gpu_sl[i].packed0 & 0xFF,
						(exp_sl.packed0 >> 8) & 0xFF, (gpu_sl[i].packed0 >> 8) & 0xFF,
						(exp_sl.packed0 >> 16) & 0xFF, (gpu_sl[i].packed0 >> 16) & 0xFF,
						(exp_sl.packed0 >> 24) & 0xFF, (gpu_sl[i].packed0 >> 24) & 0xFF)
				}
			}
		}
		rb := mem.ptr_to_bytes(&cpu_r[i])
		grb := mem.ptr_to_bytes(&gpu_r[i])
		if mem.compare_byte_ptrs(raw_data(rb), raw_data(grb), len(rb)) != 0 {
			rec_mm += 1
			if rec_mm == 1 {
				fmt.printf("QST_FIRST_REC_DIFF i=%d mode=%d\n", i, mode)
			}
		}
	}

	// Phase B: FEISTEL_MIX fwd + inv roundtrip & overflow guard parity!
	for i in 0..<N {
		cpu_s[i] = qst.state_uniform()
		cpu_c[i] = qst.Qst_Chain{root = u64(0xFEE5_0001 + i), epoch = 0}
		if (i % 17) == 0 { cpu_s[i].re[0] = qst.SAFE_AMP_CEIL } // trigger overflow refusal!
		gpu_sl[i] = lk.qst_pack_slot(&cpu_s[i], &cpu_c[i])
		mask := u32((i * 131 + 7) & 0xFFFF)
		qt   := u32(i & 3)
		inv  := u32(1) if (i & 1) == 1 else u32(0)
		inps[i] = Uvec2{mask | (qt << 16) | (2 << 24), inv << 25}
	}
	_ = copy_to_buf(ctx, &b_sl, mem.slice_to_bytes(gpu_sl))
	_ = copy_to_buf(ctx, &b_inp, mem.slice_to_bytes(inps))
	pc2 := heph.Push_Params{n = N, p0 = 1, p1 = 0}
	_, derr2 := heph.heph_dispatch_timed(ctx, pipe, &b_sl, &b_inp, &b_rec, pc2, (N + 127) / 128)
	if derr2 != .None { return 0, 0, 0, false }
	_ = read_from_buf(ctx, &b_sl, mem.slice_to_bytes(gpu_sl))
	_ = read_from_buf(ctx, &b_rec, mem.slice_to_bytes(gpu_r))
	for i in 0..<N {
		mask := u16(inps[i][0] & 0xFFFF)
		qt   := (inps[i][0] >> 16) & 3
		inv  := ((inps[i][1] >> 25) & 1) != 0
		if inv {
			cpu_r[i] = qst.feistel_qst_unstep(&cpu_s[i].re, &cpu_s[i].im, &cpu_c[i], mask, qt)
		} else {
			cpu_r[i] = qst.feistel_qst_step(&cpu_s[i].re, &cpu_s[i].im, &cpu_c[i], mask, qt)
		}
		exp_sl := lk.qst_pack_slot(&cpu_s[i], &cpu_c[i])
		cb := mem.ptr_to_bytes(&exp_sl)
		gb := mem.ptr_to_bytes(&gpu_sl[i])
		if mem.compare_byte_ptrs(raw_data(cb), raw_data(gb), len(cb)) != 0 { slot_mm += 1 }
		rb := mem.ptr_to_bytes(&cpu_r[i])
		grb := mem.ptr_to_bytes(&gpu_r[i])
		if mem.compare_byte_ptrs(raw_data(rb), raw_data(grb), len(rb)) != 0 { rec_mm += 1 }
	}

	mismatches = slot_mm + rec_mm
	return mismatches, slot_mm, rec_mm, true
}

bench_lst :: proc(ctx: ^heph.Heph_Vk_Ctx, pipe: ^heph.Heph_Pipeline, n: u32, ticks: u32) -> (cpu_ns, gpu_ns: u64, ok: bool) {
	cells := make([]lst.Lst_Cell_640, n)
	defer delete(cells)
	inps := make([]Uvec2, n)
	defer delete(inps)
	rng := u64(0xB34C_1570 + u64(n))
	for i in 0..<n {
		lst.lst_cell_init(&cells[i], .SELECTIVE)
		s := lk.lk_sm64_next(&rng)
		inps[i] = Uvec2{u32(s & 0xFFFF_FFFF), u32(s >> 32)}
	}
	b_c, e0 := heph.heph_buf_create(ctx, u64(n) * size_of(lst.Lst_Cell_640), true)
	b_i, e1 := heph.heph_buf_create(ctx, u64(n) * size_of(Uvec2), false)
	b_r, e2 := heph.heph_buf_create(ctx, u64(n) * size_of(lst.Lst_Receipt_64), true)
	b_st, e3 := heph.heph_buf_create(ctx, u64(n) * size_of(lst.Lst_Cell_640), false)
	if e0 != .None || e1 != .None || e2 != .None || e3 != .None { return 0, 0, false }
	defer { heph.heph_buf_destroy(ctx, &b_c); heph.heph_buf_destroy(ctx, &b_i); heph.heph_buf_destroy(ctx, &b_r); heph.heph_buf_destroy(ctx, &b_st) }

	_ = copy_to_buf(ctx, &b_st, mem.slice_to_bytes(cells))
	_ = copy_to_buf(ctx, &b_i, mem.slice_to_bytes(inps))
	_ = heph.heph_copy_buf(ctx, &b_st, &b_c, b_c.size)

	// Warmup + timed GPU dispatch (device-local cells)
	pc := heph.Push_Params{n = n, p0 = ticks, p1 = 1}
	_, _ = heph.heph_dispatch_timed(ctx, pipe, &b_c, &b_i, &b_r, pc, (n + 127) / 128)
	gpu_ms, derr := heph.heph_dispatch_timed(ctx, pipe, &b_c, &b_i, &b_r, pc, (n + 127) / 128)
	if derr != .None { return 0, 0, false }
	gpu_ns = u64(gpu_ms * 1_000_000.0)

	// CPU single-threaded reference
	t0 := time.now()
	for i in 0..<n {
		lst.lst_cell_init(&cells[i], .SELECTIVE)
		rs := u64(inps[i][0]) | (u64(inps[i][1]) << 32)
		for t in 0..<ticks {
			r := lk.lk_sm64_next(&rs)
			addr := u8(r & 63)
			tmask := u64(0x6996_9669_9669_6996) if t < (ticks / 2) else u64(0x9669_6996_6996_6996)
			lbl: lst.Lst_Label = .ONE if ((tmask >> addr) & 1) == 1 else .ZERO
			_, _ = lst.lst_tick(&cells[i], addr, lbl)
		}
	}
	cpu_ns = u64(time.duration_nanoseconds(time.since(t0)))
	return cpu_ns, gpu_ns, true
}

bench_qst :: proc(ctx: ^heph.Heph_Vk_Ctx, pipe: ^heph.Heph_Pipeline, n: u32, ticks: u32) -> (cpu_ns, gpu_ns: u64, ok: bool) {
	slots := make([]lk.Qst_Vk_Slot_320, n)
	defer delete(slots)
	inps := make([]Uvec2, n)
	defer delete(inps)
	for i in 0..<n {
		s := qst.state_uniform()
		c := qst.Qst_Chain{root = u64(0x4570 + i)}
		slots[i] = lk.qst_pack_slot(&s, &c)
		inps[i] = Uvec2{0, 2 | (3 << 8) | (4 << 16)} // GROVER_CRYO WHT
	}
	b_s, e0 := heph.heph_buf_create(ctx, u64(n) * size_of(lk.Qst_Vk_Slot_320), true)
	b_i, e1 := heph.heph_buf_create(ctx, u64(n) * size_of(Uvec2), false)
	b_r, e2 := heph.heph_buf_create(ctx, u64(n) * size_of(qst.Qst_Receipt_64), true)
	b_st, e3 := heph.heph_buf_create(ctx, u64(n) * size_of(lk.Qst_Vk_Slot_320), false)
	if e0 != .None || e1 != .None || e2 != .None || e3 != .None { return 0, 0, false }
	defer { heph.heph_buf_destroy(ctx, &b_s); heph.heph_buf_destroy(ctx, &b_i); heph.heph_buf_destroy(ctx, &b_r); heph.heph_buf_destroy(ctx, &b_st) }

	_ = copy_to_buf(ctx, &b_st, mem.slice_to_bytes(slots))
	_ = copy_to_buf(ctx, &b_i, mem.slice_to_bytes(inps))
	_ = heph.heph_copy_buf(ctx, &b_st, &b_s, b_s.size)

	pc := heph.Push_Params{n = n, p0 = ticks, p1 = 1}
	_, _ = heph.heph_dispatch_timed(ctx, pipe, &b_s, &b_i, &b_r, pc, (n + 127) / 128)
	gpu_ms, derr := heph.heph_dispatch_timed(ctx, pipe, &b_s, &b_i, &b_r, pc, (n + 127) / 128)
	if derr != .None { return 0, 0, false }
	gpu_ns = u64(gpu_ms * 1_000_000.0)

	t0 := time.now()
	cfg := qst.Cryo_Config{freeze_streak = 2, thaw_suspicion = 3, max_epoch_ticks = 4}
	for i in 0..<n {
		s := qst.state_uniform()
		c := qst.Qst_Chain{root = u64(0x4570 + i)}
		rng := u64(i) ~ 0x9E37_79B9_7F4A_7C15
		for t in 0..<ticks {
			_ = lk.lk_sm64_next(&rng)
			target := u8(i & 15) if t < (ticks / 2) else u8((i + 5) & 15)
			_ = qst.qst_grover_cryo_step(&s, &c, cfg, u16(1) << uint(target))
		}
	}
	cpu_ns = u64(time.duration_nanoseconds(time.since(t0)))
	return cpu_ns, gpu_ns, true
}

main :: proc() {
	spv_dir := `C:\orraea-odin-target\lst-qst-vk\spv`
	out_json := `C:\orraea-odin-target\lst-qst-vk\parity_and_bench.json`
	for i := 1; i < len(os.args); i += 1 {
		a := os.args[i]
		if a == "--spv-dir" && i + 1 < len(os.args) { i += 1; spv_dir = os.args[i] }
		else if a == "--out" && i + 1 < len(os.args) { i += 1; out_json = os.args[i] }
	}

	ctx, err := heph.heph_vk_init(true)
	if err != .None {
		fmt.eprintln("VK_INIT_FAIL:", err)
		os.exit(1)
	}
	defer heph.heph_vk_destroy(ctx)

	dev_name := string(ctx.caps.device_name[:ctx.caps.device_name_len])
	fmt.printf("VK_DEVICE=\"%s\" int64=%v int16=%v sync2=%v ts=%v val=%v\n",
		dev_name, ctx.caps.has_int64, ctx.caps.has_int16, ctx.caps.has_sync2, ctx.caps.timestamps_supported, ctx.caps.validation_enabled)

	p_lst, e_l := heph.heph_pipe_load(ctx, fmt.tprintf("%s\\lst_a003_batch.spv", spv_dir))
	p_qst, e_q := heph.heph_pipe_load(ctx, fmt.tprintf("%s\\qst_batch.spv", spv_dir))
	if e_l != .None || e_q != .None {
		fmt.eprintln("PIPE_LOAD_FAIL:", e_l, e_q)
		os.exit(1)
	}
	defer { heph.heph_pipe_destroy(ctx, &p_lst); heph.heph_pipe_destroy(ctx, &p_qst) }

	// 1. Strict Bit-Exact Parity Audits
	lst_mm, lst_cmm, lst_rmm, lst_ok := run_lst_parity(ctx, &p_lst)
	qst_mm, qst_smm, qst_rmm, qst_ok := run_qst_parity(ctx, &p_qst)
	fmt.printf("PARITY_LST ok=%v mismatches=%d (cell=%d rec=%d)\n", lst_ok, lst_mm, lst_cmm, lst_rmm)
	fmt.printf("PARITY_QST ok=%v mismatches=%d (slot=%d rec=%d)\n", qst_ok, qst_mm, qst_smm, qst_rmm)

	// 2. Crossover Benchmarks (device-local steady state, single GPU dispatch vs 1T Odin CPU)
	ns := [3]u32{4096, 16384, 65536}
	lst_ticks :: u32(32)
	qst_ticks :: u32(32)

	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	fmt.sbprint(&b, "{\n")
	fmt.sbprint(&b, "  \"schema\": \"lst-qst-vk-a001-v1\",\n")
	fmt.sbprintf(&b, "  \"device\": \"%s\",\n", dev_name)
	fmt.sbprintf(&b, "  \"validation_enabled\": %v,\n", ctx.caps.validation_enabled)
	fmt.sbprintf(&b, "  \"lst_cell_bytes\": %d,\n", size_of(lst.Lst_Cell_640))
	fmt.sbprintf(&b, "  \"qst_slot_bytes\": %d,\n", size_of(lk.Qst_Vk_Slot_320))
	fmt.sbprintf(&b, "  \"lk_receipt_bytes\": %d,\n", size_of(lk.Lk_Receipt_64))
	fmt.sbprintf(&b, "  \"lst_parity_ok\": %v,\n  \"lst_parity_mismatches\": %d,\n", lst_ok && lst_mm == 0, lst_mm)
	fmt.sbprintf(&b, "  \"qst_parity_ok\": %v,\n  \"qst_parity_mismatches\": %d,\n", qst_ok && qst_mm == 0, qst_mm)
	fmt.sbprint(&b, "  \"benchmarks_lst\": [\n")
	for n, idx in ns {
		cns, gns, bok := bench_lst(ctx, &p_lst, n, lst_ticks)
		spd := (f64(cns) / f64(gns)) if (bok && gns > 0) else 0.0
		fmt.printf("BENCH_LST N=%d ticks=%d cpu_ms=%.3f gpu_ms=%.3f speedup=%.2fx\n", n, lst_ticks, f64(cns)/1e6, f64(gns)/1e6, spd)
		comma := "," if idx + 1 < len(ns) else ""
		fmt.sbprintf(&b, "    {\"n\": %d, \"ticks\": %d, \"cpu_ns\": %d, \"gpu_ns\": %d}%s\n", n, lst_ticks, cns, gns, comma)
	}
	fmt.sbprint(&b, "  ],\n  \"benchmarks_qst\": [\n")
	for n, idx in ns {
		cns, gns, bok := bench_qst(ctx, &p_qst, n, qst_ticks)
		spd := (f64(cns) / f64(gns)) if (bok && gns > 0) else 0.0
		fmt.printf("BENCH_QST N=%d ticks=%d cpu_ms=%.3f gpu_ms=%.3f speedup=%.2fx\n", n, qst_ticks, f64(cns)/1e6, f64(gns)/1e6, spd)
		comma := "," if idx + 1 < len(ns) else ""
		fmt.sbprintf(&b, "    {\"n\": %d, \"ticks\": %d, \"cpu_ns\": %d, \"gpu_ns\": %d}%s\n", n, qst_ticks, cns, gns, comma)
	}

	val_errs := heph.heph_val_errors()
	val_warns := heph.heph_val_warnings()
	ch := lk.Lk_Chain{}
	r_lst := lk.lk_receipt_emit(&ch, .LST_A003_BATCH, .PARITY_BOTH, .OK_EXACT if lst_mm == 0 else .REFUSED_MISMATCH, 1024, 161, lst_mm, 0, 0, val_errs)
	r_qst := lk.lk_receipt_emit(&ch, .QST_A001_BATCH, .PARITY_BOTH, .OK_EXACT if qst_mm == 0 else .REFUSED_MISMATCH, 1024, 25, qst_mm, 0, 0, val_errs)
	_ = r_lst; _ = r_qst

	fmt.sbprint(&b, "  ],\n")
	fmt.sbprintf(&b, "  \"vk_val_errors\": %d,\n  \"vk_val_warnings\": %d,\n", val_errs, val_warns)
	fmt.sbprintf(&b, "  \"receipt_root\": \"0x%016x\",\n", ch.root)
	fmt.sbprintf(&b, "  \"all_exact\": %v\n", lst_ok && qst_ok && lst_mm == 0 && qst_mm == 0 && val_errs == 0)
	fmt.sbprint(&b, "}\n")

	_ = os.write_entire_file(out_json, transmute([]u8)strings.to_string(b))
	fmt.printf("LK_SUMMARY val_errors=%d val_warnings=%d receipt_root=0x%016x all_exact=%v\n",
		val_errs, val_warns, ch.root, lst_ok && qst_ok && lst_mm == 0 && qst_mm == 0 && val_errs == 0)
	if !lst_ok || !qst_ok || lst_mm != 0 || qst_mm != 0 || val_errs != 0 { os.exit(1) }
}
