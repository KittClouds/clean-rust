package bionic_llm

import "core:log"
import "core:math"
import "core:mem"
import "core:os"
import "core:testing"
import vk "vendor:vulkan"

MINICPM5_PATH :: "D:\\phoenix-models\\candidates\\minicpm5-2b\\2079a22f3beaa4e306449978533478fe0522f4b3\\MiniCPM5-2B-Q8_0.gguf"

@(private = "file")
Rng :: struct { s: u64 }

@(private = "file")
rng_u32 :: proc(r: ^Rng) -> u32 {
	r.s = r.s * 6364136223846793005 + 1442695040888963407
	return u32(r.s >> 32)
}

@(private = "file")
rng_f32 :: proc(r: ^Rng) -> f32 {
	return (f32(rng_u32(r) & 0x00FF_FFFF) / f32(0x0100_0000)) * 2.0 - 1.0
}

// Exact CPU mirror of quantize_q8_1.comp + dot-product for parity checks without Q8_1 rounding slack.
@(private = "file")
quantize_q8_1_cpu :: proc(x: []f32, out: []u8) {
	nb := len(x) / 32
	for b in 0 ..< nb {
		amax: f32 = 0
		for j in 0 ..< 32 do amax = max(amax, abs(x[b * 32 + j]))
		d := amax / 127.0
		id := d != 0 ? (1.0 / d) : 0
		d_f16 := f32_to_f16(d)
		sum_q: i32 = 0
		base := b * 36
		for j in 0 ..< 32 {
			q := clamp(i32(math.round(x[b * 32 + j] * id)), -127, 127)
			out[base + 4 + j] = u8(i8(q))
			sum_q += q
		}
		store_u16_le(out, base, d_f16)
		store_u16_le(out, base + 2, f32_to_f16(d * f32(sum_q)))
	}
}

@(private = "file")
dequant_q8_1_cpu :: proc(q8: []u8, out: []f32) {
	nb := len(out) / 32
	for b in 0 ..< nb {
		base := b * 36
		d := f16_to_f32(load_u16_le(q8, base))
		for j in 0 ..< 32 {
			out[b * 32 + j] = d * f32(i8(q8[base + 4 + j]))
		}
	}
}

@(private = "file")
run_single_cb :: proc(ctx: ^Vk_Context, record: proc(cmd: vk.CommandBuffer, userdata: rawptr), userdata: rawptr) -> Llm_Error {
	_ = vk.ResetCommandBuffer(ctx.cmd_buf, {})
	bi := vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}}
	if vk.BeginCommandBuffer(ctx.cmd_buf, &bi) != .SUCCESS do return .Vulkan_Submit
	record(ctx.cmd_buf, userdata)
	if vk.EndCommandBuffer(ctx.cmd_buf) != .SUCCESS do return .Vulkan_Submit
	return vk_submit_and_wait(ctx, ctx.cmd_buf)
}

@(test)
test_vulkan_context_and_caps :: proc(t: ^testing.T) {
	ctx, err := vk_context_init(true)
	testing.expect_value(t, err, Llm_Error.None)
	if err != .None do return
	defer vk_context_destroy(&ctx)

	log.infof("GPU: %s (VRAM=%.2f GiB, sg=%d [%d..%d], ts=%.2f ns, BDA=%v, f16=%v, i8=%v, dp4a=%v, coopmat=%v, val=%v)",
		vk_caps_device_name(&ctx.caps),
		f64(ctx.caps.vram_bytes) / (1024.0 * 1024.0 * 1024.0),
		ctx.caps.subgroup_size, ctx.caps.min_subgroup_size, ctx.caps.max_subgroup_size,
		ctx.caps.timestamp_period_ns,
		ctx.caps.bda, ctx.caps.float16, ctx.caps.int8, ctx.caps.dp4a, ctx.caps.coop_matrix,
		ctx.caps.validation_enabled)

	testing.expect(t, ctx.caps.bda)
	testing.expect(t, ctx.caps.float16)
	testing.expect(t, ctx.caps.int8)
	testing.expect(t, ctx.caps.dp4a)

	pipes, perr := pipelines_init(&ctx)
	testing.expect_value(t, perr, Llm_Error.None)
	defer pipelines_destroy(&ctx, &pipes)
	testing.expect_value(t, vk_validation_errors(), u32(0))
}

// Exact CPU mirror of Q4_0 / Q4_K dot-product using Q8_1's stored f16 (d, s) fields.
@(private = "file")
matvec_q8_1_exact_cpu :: proc(qtype: Ggml_Type, w_raw: []u8, q8_raw: []u8, cols, rows: int, out: []f32) -> bool {
	row_bytes, ok := ggml_tensor_bytes(qtype, u64(cols))
	if !ok do return false
	#partial switch qtype {
	case .Q4_0:
		nb := cols / 32
		for r in 0 ..< rows {
			rb := w_raw[r * int(row_bytes) : (r + 1) * int(row_bytes)]
			acc: f32 = 0
			for b in 0 ..< nb {
				wb := rb[b * 18 : (b + 1) * 18]
				xb := q8_raw[b * 36 : (b + 1) * 36]
				dw := f16_to_f32(load_u16_le(wb, 0))
				dx := f16_to_f32(load_u16_le(xb, 0))
				sx := f16_to_f32(load_u16_le(xb, 2))
				sum_i: i32 = 0
				for j in 0 ..< 16 {
					bv := wb[2 + j]
					q_lo := i32(bv & 0x0F)
					q_hi := i32(bv >> 4)
					sum_i += q_lo * i32(i8(xb[4 + j]))
					sum_i += q_hi * i32(i8(xb[4 + 16 + j]))
				}
				acc += dw * (dx * f32(sum_i) - 8.0 * sx)
			}
			out[r] = acc
		}
		return true
	case .Q4_K:
		nb := cols / 256
		for r in 0 ..< rows {
			rb := w_raw[r * int(row_bytes) : (r + 1) * int(row_bytes)]
			acc: f32 = 0
			for b in 0 ..< nb {
				wb := rb[b * 144 : (b + 1) * 144]
				d := f16_to_f32(load_u16_le(wb, 0))
				dmin := f16_to_f32(load_u16_le(wb, 2))
				scales := wb[4:16]
				qs := wb[16:144]
				blk_acc: f32 = 0
				for is in 0 ..< 4 {
					sc0, m0 := get_scale_min_k4_cpu(is * 2, scales)
					sc1, m1 := get_scale_min_k4_cpu(is * 2 + 1, scales)
					x0 := q8_raw[(b * 8 + is * 2) * 36 : (b * 8 + is * 2 + 1) * 36]
					x1 := q8_raw[(b * 8 + is * 2 + 1) * 36 : (b * 8 + is * 2 + 2) * 36]
					dx0 := f16_to_f32(load_u16_le(x0, 0))
					sx0 := f16_to_f32(load_u16_le(x0, 2))
					dx1 := f16_to_f32(load_u16_le(x1, 0))
					sx1 := f16_to_f32(load_u16_le(x1, 2))
					sum0, sum1: i32 = 0, 0
					for l in 0 ..< 32 {
						bv := qs[is * 32 + l]
						sum0 += i32(bv & 0x0F) * i32(i8(x0[4 + l]))
						sum1 += i32(bv >> 4) * i32(i8(x1[4 + l]))
					}
					blk_acc += d * (f32(sc0) * dx0 * f32(sum0) + f32(sc1) * dx1 * f32(sum1)) - dmin * (f32(m0) * sx0 + f32(m1) * sx1)
				}
				acc += blk_acc
			}
			out[r] = acc
		}
		return true
	}
	return false
}

@(test)
test_quant_matvec_and_embed_parity_all_6_types :: proc(t: ^testing.T) {
	ctx, err := vk_context_init(true)
	if !testing.expect_value(t, err, Llm_Error.None) do return
	defer vk_context_destroy(&ctx)
	pipes, perr := pipelines_init(&ctx)
	if !testing.expect_value(t, perr, Llm_Error.None) do return
	defer pipelines_destroy(&ctx, &pipes)

	ROWS :: 128
	COLS :: 512 // 2 super-blocks of 256, 16 blocks of 32
	rng := Rng{0xB10C_1111_2026}

	x_f32 := make([]f32, COLS, context.temp_allocator)
	for i in 0 ..< COLS do x_f32[i] = rng_f32(&rng) * 2.0
	x_q8_bytes := make([]u8, (COLS / 32) * 36, context.temp_allocator)
	quantize_q8_1_cpu(x_f32, x_q8_bytes)
	x_deq := make([]f32, COLS, context.temp_allocator)
	dequant_q8_1_cpu(x_q8_bytes, x_deq)

	x_buf, _ := vk_buffer_create(&ctx, COLS * 4, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
	defer vk_buffer_destroy(&ctx, &x_buf)
	xq_buf, _ := vk_buffer_create(&ctx, u64(len(x_q8_bytes)), {.STORAGE_BUFFER, .TRANSFER_DST, .TRANSFER_SRC}, {.DEVICE_LOCAL}, true)
	defer vk_buffer_destroy(&ctx, &xq_buf)
	out_buf, _ := vk_buffer_create(&ctx, ROWS * 4, {.STORAGE_BUFFER, .TRANSFER_SRC}, {.DEVICE_LOCAL}, true)
	defer vk_buffer_destroy(&ctx, &out_buf)
	emb_buf, _ := vk_buffer_create(&ctx, COLS * 4, {.STORAGE_BUFFER, .TRANSFER_SRC}, {.DEVICE_LOCAL}, true)
	defer vk_buffer_destroy(&ctx, &emb_buf)

	testing.expect_value(t, vk_copy_to_device(&ctx, x_buf.handle, 0, mem.slice_to_bytes(x_f32)), Llm_Error.None)

	// Run GPU quantize_q8_1 and verify exact byte parity vs CPU
	Q8_Job :: struct { p: vk.Pipeline, l: vk.PipelineLayout, xa, oa: u64, n: u32 }
	qjob := Q8_Job{pipes.pipelines[.Quant_Q8_1], pipes.layout, x_buf.addr, xq_buf.addr, COLS}
	testing.expect_value(t, run_single_cb(&ctx, proc(cmd: vk.CommandBuffer, ud: rawptr) {
		j := (^Q8_Job)(ud)
		pc := PC_Quant_Q8_1{x_addr = j.xa, out_addr = j.oa, n = j.n}
		vk.CmdBindPipeline(cmd, .COMPUTE, j.p)
		vk.CmdPushConstants(cmd, j.l, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
		vk.CmdDispatch(cmd, (j.n / 32 + 3) / 4, 1, 1)
	}, &qjob), Llm_Error.None)

	got_q8 := make([]u8, len(x_q8_bytes), context.temp_allocator)
	testing.expect_value(t, vk_copy_from_device(&ctx, xq_buf.handle, 0, got_q8), Llm_Error.None)
	got_q8_deq := make([]f32, COLS, context.temp_allocator)
	dequant_q8_1_cpu(got_q8, got_q8_deq)
	max_q8_err: f32 = 0
	for i in 0 ..< COLS do max_q8_err = max(max_q8_err, abs(got_q8_deq[i] - x_deq[i]))
	log.infof("quantize_q8_1 max_err vs cpu = %g", max_q8_err)
	testing.expectf(t, max_q8_err < 1e-3, "q8_1 err %g", max_q8_err)

	types := [6]Ggml_Type{.F32, .F16, .Q8_0, .Q4_0, .Q4_K, .Q6_K}
	shaders := [6]Shader_Kind{.MatVec_F32, .MatVec_F16, .MatVec_Q8_0, .MatVec_Q4_0, .MatVec_Q4_K, .MatVec_Q6_K}

	for qt, ti in types {
		row_bytes, _ := ggml_tensor_bytes(qt, COLS)
		raw := make([]u8, int(row_bytes) * ROWS, context.temp_allocator)
		// Fill with well-behaved random encoded blocks matching each format
		#partial switch qt {
		case .F32:
			f32s := (cast([^]f32)raw_data(raw))[:ROWS * COLS]
			for &v in f32s do v = rng_f32(&rng) * 0.25
		case .F16:
			for i in 0 ..< ROWS * COLS do store_u16_le(raw, i * 2, f32_to_f16(rng_f32(&rng) * 0.25))
		case .Q8_0:
			for b in 0 ..< (len(raw) / 34) {
				store_u16_le(raw, b * 34, f32_to_f16(0.01 + abs(rng_f32(&rng)) * 0.05))
				for j in 0 ..< 32 do raw[b * 34 + 2 + j] = u8(i8(i32(rng_u32(&rng) % 255) - 127))
			}
		case .Q4_0:
			for b in 0 ..< (len(raw) / 18) {
				store_u16_le(raw, b * 18, f32_to_f16(0.02 + abs(rng_f32(&rng)) * 0.08))
				for j in 0 ..< 16 do raw[b * 18 + 2 + j] = u8(rng_u32(&rng) & 0xFF)
			}
		case .Q4_K:
			for b in 0 ..< (len(raw) / 144) {
				base := b * 144
				store_u16_le(raw, base, f32_to_f16(0.002 + abs(rng_f32(&rng)) * 0.01))
				store_u16_le(raw, base + 2, f32_to_f16(0.001 + abs(rng_f32(&rng)) * 0.008))
				for j in 0 ..< 12 do raw[base + 4 + j] = u8(rng_u32(&rng) & 0xFF)
				for j in 0 ..< 128 do raw[base + 16 + j] = u8(rng_u32(&rng) & 0xFF)
			}
		case .Q6_K:
			for b in 0 ..< (len(raw) / 210) {
				base := b * 210
				for j in 0 ..< 128 do raw[base + j] = u8(rng_u32(&rng) & 0xFF)
				for j in 0 ..< 64 do raw[base + 128 + j] = u8(rng_u32(&rng) & 0xFF)
				for j in 0 ..< 16 do raw[base + 192 + j] = u8(i8(i32(rng_u32(&rng) % 63) - 31))
				store_u16_le(raw, base + 208, f32_to_f16(0.002 + abs(rng_f32(&rng)) * 0.01))
			}
		}

		w_buf, _ := vk_buffer_create(&ctx, u64(len(raw)), {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
		testing.expect_value(t, vk_copy_to_device(&ctx, w_buf.handle, 0, raw), Llm_Error.None)

		// 1. Test MatVec vs CPU reference (using exact Q8_1 dequant input for integer dot types)
		is_q := qt != .F32 && qt != .F16
		Mv_Job :: struct { p: vk.Pipeline, l: vk.PipelineLayout, wa, xa, oa: u64, cols, rows, sg: u32 }
		job := Mv_Job{pipes.pipelines[shaders[ti]], pipes.layout, w_buf.addr, is_q ? xq_buf.addr : x_buf.addr, out_buf.addr, COLS, ROWS, ctx.caps.subgroup_size}
		testing.expect_value(t, run_single_cb(&ctx, proc(cmd: vk.CommandBuffer, ud: rawptr) {
			j := (^Mv_Job)(ud)
			pc := PC_MatVec{w_addr = j.wa, x_addr = j.xa, out_addr = j.oa, cols = j.cols, rows = j.rows}
			vk.CmdBindPipeline(cmd, .COMPUTE, j.p)
			vk.CmdPushConstants(cmd, j.l, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
			rpw := max(u32(128) / max(j.sg, 1), 1)
			vk.CmdDispatch(cmd, (j.rows + rpw - 1) / rpw, 1, 1)
		}, &job), Llm_Error.None)

		got_out := make([]f32, ROWS, context.temp_allocator)
		testing.expect_value(t, vk_copy_from_device(&ctx, out_buf.handle, 0, mem.slice_to_bytes(got_out)), Llm_Error.None)

		ref_exact := make([]f32, ROWS, context.temp_allocator)
		ref_f32 := make([]f32, ROWS, context.temp_allocator)
		if qt == .Q4_0 || qt == .Q4_K {
			testing.expect(t, matvec_q8_1_exact_cpu(qt, raw, got_q8, COLS, ROWS, ref_exact))
		} else {
			testing.expect(t, matvec_ref_cpu(qt, raw, is_q ? got_q8_deq : x_f32, ROWS, ref_exact))
		}
		testing.expect(t, matvec_ref_cpu(qt, raw, x_f32, ROWS, ref_f32))

		max_abs: f32 = 0
		dot_ff, n_a, n_b: f64 = 0, 0, 0
		for r in 0 ..< ROWS {
			max_abs = max(max_abs, abs(got_out[r] - ref_exact[r]))
			dot_ff += f64(got_out[r]) * f64(ref_f32[r])
			n_a += f64(got_out[r]) * f64(got_out[r])
			n_b += f64(ref_f32[r]) * f64(ref_f32[r])
		}
		cos := dot_ff / math.sqrt(max(n_a * n_b, 1e-30))
		log.infof("matvec %-4s: max |vk - cpu_exact| = %.6f (cos vs f32 = %.6f)", ggml_type_name(qt), max_abs, cos)
		testing.expectf(t, max_abs < 1e-3, "%s matvec parity failed: %g", ggml_type_name(qt), max_abs)
		testing.expectf(t, cos > 0.999, "%s cosine too low: %g", ggml_type_name(qt), cos)

		// 2. Test embed_lookup on row 17 vs dequant_row_cpu
		Emb_Job :: struct { p: vk.Pipeline, l: vk.PipelineLayout, ta, oa: u64, tok, dim, qt: u32 }
		ej := Emb_Job{pipes.pipelines[.Embed], pipes.layout, w_buf.addr, emb_buf.addr, 17, COLS, u32(qt)}
		testing.expect_value(t, run_single_cb(&ctx, proc(cmd: vk.CommandBuffer, ud: rawptr) {
			j := (^Emb_Job)(ud)
			pc := PC_Embed{table_addr = j.ta, out_addr = j.oa, token_id = j.tok, dim = j.dim, qtype = j.qt}
			vk.CmdBindPipeline(cmd, .COMPUTE, j.p)
			vk.CmdPushConstants(cmd, j.l, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
			vk.CmdDispatch(cmd, (j.dim + 255) / 256, 1, 1)
		}, &ej), Llm_Error.None)
		got_emb := make([]f32, COLS, context.temp_allocator)
		ref_emb := make([]f32, COLS, context.temp_allocator)
		testing.expect_value(t, vk_copy_from_device(&ctx, emb_buf.handle, 0, mem.slice_to_bytes(got_emb)), Llm_Error.None)
		testing.expect(t, dequant_row_cpu(qt, raw[17 * int(row_bytes) : 18 * int(row_bytes)], ref_emb))
		max_e: f32 = 0
		for c in 0 ..< COLS do max_e = max(max_e, abs(got_emb[c] - ref_emb[c]))
		testing.expectf(t, max_e < 1e-5, "%s embed parity failed: %g", ggml_type_name(qt), max_e)

		vk_buffer_destroy(&ctx, &w_buf)
	}
	testing.expect_value(t, vk_validation_errors(), u32(0))
}

@(test)
test_decoder_element_ops_parity :: proc(t: ^testing.T) {
	ctx, err := vk_context_init(true)
	if !testing.expect_value(t, err, Llm_Error.None) do return
	defer vk_context_destroy(&ctx)
	pipes, perr := pipelines_init(&ctx)
	if !testing.expect_value(t, perr, Llm_Error.None) do return
	defer pipelines_destroy(&ctx, &pipes)

	N :: 512
	rng := Rng{0xA11CE_0001}
	a := make([]f32, N, context.temp_allocator)
	b := make([]f32, N, context.temp_allocator)
	for i in 0 ..< N {
		a[i] = rng_f32(&rng) * 3.0
		b[i] = rng_f32(&rng) * 1.5
	}
	ba, _ := vk_buffer_create(&ctx, N * 4, {.STORAGE_BUFFER, .TRANSFER_DST, .TRANSFER_SRC}, {.DEVICE_LOCAL}, true)
	bb, _ := vk_buffer_create(&ctx, N * 4, {.STORAGE_BUFFER, .TRANSFER_DST, .TRANSFER_SRC}, {.DEVICE_LOCAL}, true)
	bo, _ := vk_buffer_create(&ctx, N * 4, {.STORAGE_BUFFER, .TRANSFER_DST, .TRANSFER_SRC}, {.DEVICE_LOCAL}, true)
	bidx, _ := vk_buffer_create(&ctx, 16, {.STORAGE_BUFFER, .TRANSFER_SRC}, {.DEVICE_LOCAL}, true)
	defer {
		vk_buffer_destroy(&ctx, &ba)
		vk_buffer_destroy(&ctx, &bb)
		vk_buffer_destroy(&ctx, &bo)
		vk_buffer_destroy(&ctx, &bidx)
	}
	_ = vk_copy_to_device(&ctx, ba.handle, 0, mem.slice_to_bytes(a))
	_ = vk_copy_to_device(&ctx, bb.handle, 0, mem.slice_to_bytes(b))

	// RMSNorm
	Rn_Job :: struct { p: vk.Pipeline, l: vk.PipelineLayout, xa, wa, oa: u64 }
	rnj := Rn_Job{pipes.pipelines[.RMSNorm], pipes.layout, ba.addr, bb.addr, bo.addr}
	_ = run_single_cb(&ctx, proc(cmd: vk.CommandBuffer, ud: rawptr) {
		j := (^Rn_Job)(ud)
		pc := PC_RMSNorm{x_addr = j.xa, w_addr = j.wa, out_addr = j.oa, n = N, num_vecs = 1, eps = 1e-6}
		vk.CmdBindPipeline(cmd, .COMPUTE, j.p)
		vk.CmdPushConstants(cmd, j.l, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
		vk.CmdDispatch(cmd, 1, 1, 1)
	}, &rnj)
	got := make([]f32, N, context.temp_allocator)
	ref := make([]f32, N, context.temp_allocator)
	_ = vk_copy_from_device(&ctx, bo.handle, 0, mem.slice_to_bytes(got))
	rmsnorm_cpu(a, b, ref, 1e-6)
	max_rn: f32 = 0
	for i in 0 ..< N do max_rn = max(max_rn, abs(got[i] - ref[i]))
	testing.expectf(t, max_rn < 1e-4, "rmsnorm max_err=%g", max_rn)

	// SwiGLU
	Sw_Job :: struct { p: vk.Pipeline, l: vk.PipelineLayout, ga, ua, oa: u64 }
	swj := Sw_Job{pipes.pipelines[.SwiGLU], pipes.layout, ba.addr, bb.addr, bo.addr}
	_ = run_single_cb(&ctx, proc(cmd: vk.CommandBuffer, ud: rawptr) {
		j := (^Sw_Job)(ud)
		pc := PC_SwiGLU{gate_addr = j.ga, up_addr = j.ua, out_addr = j.oa, n = N}
		vk.CmdBindPipeline(cmd, .COMPUTE, j.p)
		vk.CmdPushConstants(cmd, j.l, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
		vk.CmdDispatch(cmd, (N + 255) / 256, 1, 1)
	}, &swj)
	_ = vk_copy_from_device(&ctx, bo.handle, 0, mem.slice_to_bytes(got))
	max_sw: f32 = 0
	for i in 0 ..< N {
		want := (a[i] / (1.0 + math.exp(-a[i]))) * b[i]
		max_sw = max(max_sw, abs(got[i] - want))
	}
	testing.expectf(t, max_sw < 1e-4, "swiglu max_err=%g", max_sw)

	// Argmax
	Am_Job :: struct { p: vk.Pipeline, l: vk.PipelineLayout, la, oa: u64 }
	amj := Am_Job{pipes.pipelines[.Argmax], pipes.layout, ba.addr, bidx.addr}
	_ = run_single_cb(&ctx, proc(cmd: vk.CommandBuffer, ud: rawptr) {
		j := (^Am_Job)(ud)
		pc := PC_Argmax{logits_addr = j.la, out_idx_addr = j.oa, n = N}
		vk.CmdBindPipeline(cmd, .COMPUTE, j.p)
		vk.CmdPushConstants(cmd, j.l, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
		vk.CmdDispatch(cmd, 1, 1, 1)
	}, &amj)
	got_idx: i32
	_ = vk_copy_from_device(&ctx, bidx.handle, 0, mem.ptr_to_bytes(&got_idx))
	want_idx := 0
	for i in 1 ..< N do if a[i] > a[want_idx] do want_idx = i
	testing.expect_value(t, got_idx, i32(want_idx))
	testing.expect_value(t, vk_validation_errors(), u32(0))
}

@(test)
test_flash_decode_gqa_and_rope_parity :: proc(t: ^testing.T) {
	ctx, err := vk_context_init(true)
	if !testing.expect_value(t, err, Llm_Error.None) do return
	defer vk_context_destroy(&ctx)
	pipes, perr := pipelines_init(&ctx)
	if !testing.expect_value(t, perr, Llm_Error.None) do return
	defer pipelines_destroy(&ctx, &pipes)

	N_HEADS    :: 4
	N_KV_HEADS :: 2
	HEAD_DIM   :: 64
	ROPE_DIM   :: 48 // exercise partial unrotated K tail
	SEQ_LEN    :: 160 // > 128 tile boundary to verify online softmax rescaling
	POS        :: 159
	FREQ_BASE  :: f32(10000.0)
	FREQ_SCALE :: f32(1.0)
	Q_DIM      :: N_HEADS * HEAD_DIM
	KV_DIM     :: N_KV_HEADS * HEAD_DIM

	rng := Rng{0xF1A5_4DEC_0DE0}
	q_init := make([]f32, Q_DIM, context.temp_allocator)
	k_init := make([]f32, KV_DIM, context.temp_allocator)
	v_init := make([]f32, KV_DIM, context.temp_allocator)
	k_cache := make([]f32, SEQ_LEN * KV_DIM, context.temp_allocator)
	v_cache := make([]f32, SEQ_LEN * KV_DIM, context.temp_allocator)
	for &x in q_init do x = rng_f32(&rng) * 1.5
	for &x in k_init do x = rng_f32(&rng) * 1.5
	for &x in v_init do x = rng_f32(&rng) * 1.5
	for &x in k_cache do x = rng_f32(&rng) * 1.2
	for &x in v_cache do x = rng_f32(&rng) * 1.2

	q_buf, _  := vk_buffer_create(&ctx, Q_DIM * 4, {.STORAGE_BUFFER, .TRANSFER_DST, .TRANSFER_SRC}, {.DEVICE_LOCAL}, true)
	k_buf, _  := vk_buffer_create(&ctx, KV_DIM * 4, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
	v_buf, _  := vk_buffer_create(&ctx, KV_DIM * 4, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
	kc_buf, _ := vk_buffer_create(&ctx, u64(len(k_cache)) * 4, {.STORAGE_BUFFER, .TRANSFER_DST, .TRANSFER_SRC}, {.DEVICE_LOCAL}, true)
	vc_buf, _ := vk_buffer_create(&ctx, u64(len(v_cache)) * 4, {.STORAGE_BUFFER, .TRANSFER_DST, .TRANSFER_SRC}, {.DEVICE_LOCAL}, true)
	o_buf, _  := vk_buffer_create(&ctx, Q_DIM * 4, {.STORAGE_BUFFER, .TRANSFER_SRC}, {.DEVICE_LOCAL}, true)
	defer {
		vk_buffer_destroy(&ctx, &q_buf)
		vk_buffer_destroy(&ctx, &k_buf)
		vk_buffer_destroy(&ctx, &v_buf)
		vk_buffer_destroy(&ctx, &kc_buf)
		vk_buffer_destroy(&ctx, &vc_buf)
		vk_buffer_destroy(&ctx, &o_buf)
	}

	_ = vk_copy_to_device(&ctx, k_buf.handle, 0, mem.slice_to_bytes(k_init))
	_ = vk_copy_to_device(&ctx, v_buf.handle, 0, mem.slice_to_bytes(v_init))

	for mode in u32(0) ..= 1 {
		q_ref := make([]f32, Q_DIM, context.temp_allocator)
		kc_ref := make([]f32, SEQ_LEN * KV_DIM, context.temp_allocator)
		vc_ref := make([]f32, SEQ_LEN * KV_DIM, context.temp_allocator)
		copy(q_ref, q_init)
		copy(kc_ref, k_cache)
		copy(vc_ref, v_cache)

		_ = vk_copy_to_device(&ctx, q_buf.handle, 0, mem.slice_to_bytes(q_init))
		_ = vk_copy_to_device(&ctx, kc_buf.handle, 0, mem.slice_to_bytes(k_cache))
		_ = vk_copy_to_device(&ctx, vc_buf.handle, 0, mem.slice_to_bytes(v_cache))

		// CPU reference RoPE + KV append
		half_rd := ROPE_DIM / 2
		for h in 0 ..< N_HEADS {
			base := h * HEAD_DIM
			for i in 0 ..< half_rd {
				freq := math.pow(f64(FREQ_BASE), -f64(2 * i) / f64(ROPE_DIM))
				ang := f64(POS) * f64(FREQ_SCALE) * freq
				c := f32(math.cos(ang))
				s := f32(math.sin(ang))
				i0 := mode == 0 ? (base + i) : (base + 2 * i)
				i1 := mode == 0 ? (base + i + half_rd) : (base + 2 * i + 1)
				x0 := q_ref[i0]
				x1 := q_ref[i1]
				q_ref[i0] = x0 * c - x1 * s
				q_ref[i1] = x0 * s + x1 * c
			}
		}
		for kvh in 0 ..< N_KV_HEADS {
			src := kvh * HEAD_DIM
			dst := POS * KV_DIM + src
			for i in 0 ..< half_rd {
				freq := math.pow(f64(FREQ_BASE), -f64(2 * i) / f64(ROPE_DIM))
				ang := f64(POS) * f64(FREQ_SCALE) * freq
				c := f32(math.cos(ang))
				s := f32(math.sin(ang))
				l0 := mode == 0 ? i : (2 * i)
				l1 := mode == 0 ? (i + half_rd) : (2 * i + 1)
				x0 := k_init[src + l0]
				x1 := k_init[src + l1]
				kc_ref[dst + l0] = x0 * c - x1 * s
				kc_ref[dst + l1] = x0 * s + x1 * c
			}
			for i in ROPE_DIM ..< HEAD_DIM do kc_ref[dst + i] = k_init[src + i]
			for i in 0 ..< HEAD_DIM do vc_ref[dst + i] = v_init[src + i]
		}

		// Run RoPE + Flash-Decode GQA on GPU
		Attn_Job :: struct {
			p_rope, p_att: vk.Pipeline,
			layout:        vk.PipelineLayout,
			qa, ka, va, kca, vca, oa: u64,
			mode:          u32,
		}
		job := Attn_Job{
			p_rope = pipes.pipelines[.RoPE_KV],
			p_att  = pipes.pipelines[.Flash_Decode],
			layout = pipes.layout,
			qa = q_buf.addr, ka = k_buf.addr, va = v_buf.addr,
			kca = kc_buf.addr, vca = vc_buf.addr, oa = o_buf.addr,
			mode = mode,
		}
		testing.expect_value(t, run_single_cb(&ctx, proc(cmd: vk.CommandBuffer, ud: rawptr) {
			j := (^Attn_Job)(ud)
			pc_r := PC_RoPE_KV{
				q_addr = j.qa, k_addr = j.ka, v_addr = j.va,
				k_cache_addr = j.kca, v_cache_addr = j.vca,
				n_heads = N_HEADS, n_kv_heads = N_KV_HEADS, head_dim = HEAD_DIM, rope_dim = ROPE_DIM,
				pos = POS, mode = j.mode, freq_base = FREQ_BASE, freq_scale = FREQ_SCALE,
			}
			vk.CmdBindPipeline(cmd, .COMPUTE, j.p_rope)
			vk.CmdPushConstants(cmd, j.layout, {.COMPUTE}, 0, u32(size_of(pc_r)), &pc_r)
			vk.CmdDispatch(cmd, N_HEADS + N_KV_HEADS, 1, 1)
			vk_barrier_compute(cmd)
			pc_a := PC_Flash_Decode{
				q_addr = j.qa, k_cache_addr = j.kca, v_cache_addr = j.vca, out_addr = j.oa,
				n_heads = N_HEADS, n_kv_heads = N_KV_HEADS, head_dim = HEAD_DIM, seq_len = SEQ_LEN,
				scale = 1.0 / math.sqrt(f32(HEAD_DIM)),
			}
			vk.CmdBindPipeline(cmd, .COMPUTE, j.p_att)
			vk.CmdPushConstants(cmd, j.layout, {.COMPUTE}, 0, u32(size_of(pc_a)), &pc_a)
			vk.CmdDispatch(cmd, N_HEADS, 1, 1)
		}, &job), Llm_Error.None)

		q_got := make([]f32, Q_DIM, context.temp_allocator)
		kc_got := make([]f32, SEQ_LEN * KV_DIM, context.temp_allocator)
		vc_got := make([]f32, SEQ_LEN * KV_DIM, context.temp_allocator)
		o_got := make([]f32, Q_DIM, context.temp_allocator)
		_ = vk_copy_from_device(&ctx, q_buf.handle, 0, mem.slice_to_bytes(q_got))
		_ = vk_copy_from_device(&ctx, kc_buf.handle, 0, mem.slice_to_bytes(kc_got))
		_ = vk_copy_from_device(&ctx, vc_buf.handle, 0, mem.slice_to_bytes(vc_got))
		_ = vk_copy_from_device(&ctx, o_buf.handle, 0, mem.slice_to_bytes(o_got))

		max_rope: f32 = 0
		for i in 0 ..< Q_DIM do max_rope = max(max_rope, abs(q_got[i] - q_ref[i]))
		for i in 0 ..< KV_DIM {
			idx := POS * KV_DIM + i
			max_rope = max(max_rope, abs(kc_got[idx] - kc_ref[idx]))
			max_rope = max(max_rope, abs(vc_got[idx] - vc_ref[idx]))
		}

		// CPU reference GQA attention (f64 softmax)
		scale := f64(1.0 / math.sqrt(f32(HEAD_DIM)))
		gqa := N_HEADS / N_KV_HEADS
		max_att: f32 = 0
		scores := make([]f64, SEQ_LEN, context.temp_allocator)
		for qh in 0 ..< N_HEADS {
			kvh := qh / gqa
			m_val: f64 = -1.0e30
			for p in 0 ..< SEQ_LEN {
				dot: f64 = 0.0
				for d in 0 ..< HEAD_DIM {
					dot += f64(q_ref[qh * HEAD_DIM + d]) * f64(kc_ref[p * KV_DIM + kvh * HEAD_DIM + d])
				}
				sc := dot * scale
				scores[p] = sc
				if sc > m_val do m_val = sc
			}
			l_val: f64 = 0.0
			for p in 0 ..< SEQ_LEN {
				w := math.exp_f64(scores[p] - m_val)
				scores[p] = w
				l_val += w
			}
			for d in 0 ..< HEAD_DIM {
				acc := 0.0
				for p in 0 ..< SEQ_LEN do acc += scores[p] * f64(vc_ref[p * KV_DIM + kvh * HEAD_DIM + d])
				want := f32(acc / l_val)
				max_att = max(max_att, abs(o_got[qh * HEAD_DIM + d] - want))
			}
		}

		log.infof("rope+flash_decode mode=%d (seq=%d, rope_dim=%d): max_rope_err=%.6f max_att_err=%.6f",
			mode, SEQ_LEN, ROPE_DIM, max_rope, max_att)
		testing.expectf(t, max_rope < 1e-4, "mode=%d rope err=%g", mode, max_rope)
		testing.expectf(t, max_att < 1e-4, "mode=%d flash_decode err=%g", mode, max_att)
	}
	testing.expect_value(t, vk_validation_errors(), u32(0))
}

@(test)
test_minicpm5_header_tokenizer_and_zero_alloc_decode :: proc(t: ^testing.T) {
	if !os.exists(MINICPM5_PATH) {
		log.warn("MiniCPM5 GGUF not present; skipping live model test")
		return
	}
	ctx, err := vk_context_init(true)
	if !testing.expect_value(t, err, Llm_Error.None) do return
	defer vk_context_destroy(&ctx)
	pipes, perr := pipelines_init(&ctx)
	if !testing.expect_value(t, perr, Llm_Error.None) do return
	defer pipelines_destroy(&ctx, &pipes)

	m, merr := gguf_open_header(MINICPM5_PATH, true)
	if !testing.expect_value(t, merr, Llm_Error.None) do return
	defer gguf_model_destroy(&ctx, &m)

	testing.expect_value(t, m.config.arch, "llama")
	testing.expect_value(t, m.config.n_layers, u32(42))
	testing.expect_value(t, m.config.dim, u32(2048))
	testing.expect_value(t, m.config.vocab_size, u32(130560))

	tok, tok_ok := bpe_tokenizer_from_gguf(&m)
	if !testing.expect(t, tok_ok) do return
	defer bpe_tokenizer_destroy(&tok)
	scratch: Bpe_Scratch
	bpe_scratch_init(&scratch)
	defer bpe_scratch_destroy(&scratch)
	ids := bpe_encode(&tok, "The capital of France is", &scratch, false)
	testing.expect(t, len(ids) >= 4)
	decoded := make([dynamic]u8, 0, 64, context.temp_allocator)
	for id in ids do bpe_decode_token(&tok, id, &decoded)
	testing.expect_value(t, string(decoded[:]), "The capital of France is")

	testing.expect_value(t, gguf_upload_to_gpu(&ctx, &m), Llm_Error.None)
	testing.expect(t, len(m.slabs) >= 2)
	eng, eerr := engine_init(&ctx, pipes, &m, 128)
	if !testing.expect_value(t, eerr, Llm_Error.None) do return
	defer engine_destroy(&eng)

	// Warmup prefill of prompt tokens
	last: i32 = 0
	for id in ids {
		nt, serr := engine_step_token(&eng, id)
		testing.expect_value(t, serr, Llm_Error.None)
		last = nt
	}

	// Verify 0 host heap allocations per generated token using Tracking_Allocator
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	prev_alloc := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	prof: Decode_Profile
	for _ in 0 ..< 8 {
		nt, serr := engine_step_token(&eng, last, &prof)
		if serr != .None {
			context.allocator = prev_alloc
			testing.expect_value(t, serr, Llm_Error.None)
			return
		}
		last = nt
	}
	context.allocator = prev_alloc
	testing.expect_value(t, track.total_allocation_count, 0)
	testing.expect_value(t, vk_validation_errors(), u32(0))
	log.infof("MiniCPM5 decode: 0 allocs/token, 1 token GPU total=%.3f ms (%.1f tok/s), val_errs=%d",
		prof.total_gpu_ms, prof.total_gpu_ms > 0 ? 1000.0 / prof.total_gpu_ms : 0, vk_validation_errors())
}
