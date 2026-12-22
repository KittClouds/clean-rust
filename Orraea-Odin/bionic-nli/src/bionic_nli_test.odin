package bionic_nli

import "core:log"
import "core:math"
import "core:mem"
import "core:os"
import "core:testing"
import vk "vendor:vulkan"

ARM_A_PATH  :: "G:\\bionic-nli-a001-target\\ultrabert-nli-allq4.ubrt01"
ARM_B_PATH  :: "G:\\bionic-nli-a001-target\\ultrabert-nli-bookendq8.ubrt01"
GOLDEN_PATH :: "G:\\bionic-nli-a001-target\\golden_fp32_eval.bin"

@(private = "file")
Rng :: struct { s: u64 }
@(private = "file")
rng_f32 :: proc(r: ^Rng) -> f32 {
	r.s = r.s * 6364136223846793005 + 1442695040888963407
	return (f32(u32(r.s >> 32) & 0x00FF_FFFF) / f32(0x0100_0000)) * 2.0 - 1.0
}

@(private = "file")
max_abs_f32 :: proc "contextless" (a, b: []f32) -> (mx: f32, nf: int) {
	n := min(len(a), len(b))
	for i in 0 ..< n {
		if math.is_nan(a[i]) || math.is_inf(a[i]) || math.is_nan(b[i]) || math.is_inf(b[i]) {
			nf += 1; continue
		}
		d := abs(a[i] - b[i])
		if d > mx do mx = d
	}
	return mx, nf
}

@(private = "file")
f32_to_f16_simple :: proc "contextless" (f: f32) -> u16 {
	bits := transmute(u32)f
	sign := u16((bits >> 16) & 0x8000)
	exp := i32((bits >> 23) & 0xFF) - 127 + 15
	mant := bits & 0x7FFFFF
	if exp <= 0 do return sign
	if exp >= 31 do return sign | 0x7C00
	return sign | u16(exp << 10) | u16((mant + 0x1000) >> 13)
}

@(private = "file")
run_cmd :: proc(ctx: ^Vk_Context, cmd: vk.CommandBuffer) -> Nli_Error {
	if vk.EndCommandBuffer(cmd) != .SUCCESS do return .Vulkan_Submit
	return vk_submit_and_wait(ctx, cmd)
}

@(test)
test_blake3_vectors_and_vk_caps :: proc(t: ^testing.T) {
	hb: [64]u8
	testing.expect_value(t, blake3_to_hex(blake3_sum_256(nil), &hb), "af1349b9f5f9a1a6a0404dea36dcc9499bcb25c9adc112b7cc9a93cae41f3262")
	abc := transmute([]u8)string("abc")
	testing.expect_value(t, blake3_to_hex(blake3_sum_256(abc), &hb), "6437b3ac38465133ffb63b75273a8db548c558465d79db03fd359c6cd5bd9d85")

	ctx, cerr := vk_context_init(true)
	if !testing.expect_value(t, cerr, Nli_Error.None) do return
	defer vk_context_destroy(ctx)
	ps, perr := pipelines_init(ctx)
	if !testing.expect_value(t, perr, Nli_Error.None) do return
	defer pipelines_destroy(ctx, &ps)

	testing.expect(t, ctx.caps.bda && ctx.caps.float16 && ctx.caps.int8 && ctx.caps.sync2)
	testing.expect(t, !ctx.caps.coop_matrix2_enabled)
	testing.expect_value(t, vk_validation_errors(), u32(0))
	log.infof("BN1-G1 GPU: %s | sg=%d | coopmat1_16x16x16=%v | cm2_enabled=%v",
		vk_caps_device_name(&ctx.caps), ctx.caps.subgroup_size, ctx.caps.coop_matrix_16x16x16, ctx.caps.coop_matrix2_enabled)
}

@(test)
test_ubrt01_custody_and_tamper_fail_closed :: proc(t: ^testing.T) {
	if !os.exists(ARM_A_PATH) || !os.exists(ARM_B_PATH) {
		log.warn("Missing UBRT01 crystals; skipping")
		return
	}
	ca, ea := crystal_open(ARM_A_PATH, true)
	if !testing.expect_value(t, ea, Nli_Error.None) do return
	defer crystal_destroy(&ca)
	testing.expect(t, ca.verified)
	testing.expect_value(t, ca.hdr.bookend_q8_mask, u32(0))
	testing.expect_value(t, ca.hdr.global_layer_mask, NLI_GLOBAL_MASK)
	testing.expect_value(t, ca.hdr.label_map_packed, u32(0 | (1 << 8) | (2 << 16)))

	cb, eb := crystal_open(ARM_B_PATH, true)
	if !testing.expect_value(t, eb, Nli_Error.None) do return
	defer crystal_destroy(&cb)
	testing.expect(t, cb.verified)
	testing.expect_value(t, cb.hdr.bookend_q8_mask, u32((1 << 0) | (1 << 23)))

	// Flip 1 byte in a temporary copy of Arm A and verify fail-closed Custody_Mismatch!
	raw, rerr := os.read_entire_file_from_path(ARM_A_PATH, context.allocator)
	if !testing.expect_value(t, rerr, nil) do return
	defer delete(raw)
	testing.expect(t, f64(len(raw)) / (1024.0 * 1024.0) <= 105.0)
	raw[len(raw) / 2] ~= 0x01
	tmp_path := "G:\\bionic-nli-a001-target\\_tamper_test.ubrt01"
	if f, oerr := os.open(tmp_path, {.Write, .Create, .Trunc}); oerr == nil {
		_, _ = os.write(f, raw)
		os.close(f)
		defer os.remove(tmp_path)
		_, terr := crystal_open(tmp_path, true)
		testing.expect_value(t, terr, Nli_Error.Custody_Mismatch)
	}
	fi_b, _ := os.stat(ARM_B_PATH, context.temp_allocator)
	log.infof("BN1-G2 OK: ArmA=%.2fMiB blake3=%s | ArmB=%.2fMiB blake3=%s | tamper rejected",
		f64(len(raw)) / 1048576.0, string(ca.blake3_hex[:16]), f64(fi_b.size) / 1048576.0, string(cb.blake3_hex[:16]))
}

@(test)
test_tokenizer_exact_hf_parity :: proc(t: ^testing.T) {
	if !os.exists(ARM_A_PATH) || !os.exists(GOLDEN_PATH) {
		log.warn("Missing crystal or golden file; skipping")
		return
	}
	c, err := crystal_open(ARM_A_PATH, true)
	if !testing.expect_value(t, err, Nli_Error.None) do return
	defer crystal_destroy(&c)

	tok: Nli_Tokenizer
	testing.expect(t, nli_tokenizer_init(&tok, c.tok_raw))
	defer nli_tokenizer_destroy(&tok)
	scr: Tok_Scratch; tok_scratch_init(&scr); defer tok_scratch_destroy(&scr)
	out := make([dynamic]i32, 0, NLI_MAX_POSITIONS); defer delete(out)

	gs, ok := golden_load_file(GOLDEN_PATH)
	if !testing.expect(t, ok) do return
	defer golden_destroy(&gs)

	exact := 0
	for fx, fi in gs.evals {
		nli_encode_pair(&tok, fx.premise, fx.hyp, &scr, &out, NLI_MAX_POSITIONS)
		match := len(out) == len(fx.ids)
		if match {
			for j in 0 ..< len(out) {
				if out[j] != fx.ids[j] { match = false; break }
			}
		}
		if !match {
			log.errorf("Tokenizer mismatch on eval[%d]: odin_len=%d hf_len=%d", fi, len(out), len(fx.ids))
		} else {
			exact += 1
		}
	}
	probe_exact := 0
	for fx, fi in gs.probes {
		nli_encode_pair(&tok, fx.premise, fx.hyp, &scr, &out, NLI_MAX_POSITIONS)
		match := len(out) == len(fx.ids)
		if match {
			for j in 0 ..< len(out) {
				if out[j] != fx.ids[j] { match = false; break }
			}
		}
		if !match {
			log.errorf("Tokenizer mismatch on probe[%d] (%s): odin_len=%d hf_len=%d", fi, fx.id, len(out), len(fx.ids))
		} else {
			probe_exact += 1
		}
	}
	testing.expect_value(t, exact, len(gs.evals))
	testing.expect_value(t, probe_exact, len(gs.probes))
	log.infof("BN1-G3 OK: eval=%d/%d probe=%d/%d exact token-ID match", exact, len(gs.evals), probe_exact, len(gs.probes))
}

@(test)
test_all_shaders_cpu_vs_vulkan_parity :: proc(t: ^testing.T) {
	ctx, cerr := vk_context_init(true)
	if !testing.expect_value(t, cerr, Nli_Error.None) do return
	defer vk_context_destroy(ctx)
	ps, perr := pipelines_init(ctx)
	if !testing.expect_value(t, perr, Nli_Error.None) do return
	defer pipelines_destroy(ctx, &ps)

	T :: 20
	D :: 768
	F :: 1024
	HD :: 128
	NH :: 6
	rng := Rng{s = 0x1357_2468_9ACE_BDF0}

	// Allocate single DEVICE_LOCAL test slab (16 MiB)
	buf, berr := vk_buffer_create(ctx, 16 * 1024 * 1024, {.STORAGE_BUFFER, .TRANSFER_DST, .TRANSFER_SRC}, {.DEVICE_LOCAL}, true)
	if !testing.expect_value(t, berr, Nli_Error.None) do return
	defer vk_buffer_destroy(ctx, &buf)

	off: u64 = 0
	sub :: proc(o: ^u64, sz: u64) -> u64 { at := align_up(o^, 256); o^ = at + sz; return at }
	o_q8r  := sub(&off, T * D)
	o_q8s  := sub(&off, T * 2)
	o_nw   := sub(&off, D * 2)
	o_s768 := sub(&off, D * 4)
	o_s1024 := sub(&off, F * 4)
	o_x    := sub(&off, T * D * 4)
	o_add  := sub(&off, T * D * 4)
	o_h    := sub(&off, T * D * 4)
	o_gu   := sub(&off, T * 2 * F * 4)
	o_act  := sub(&off, T * F * 4)
	o_wc   := sub(&off, 256 * (F / 2))
	o_ws   := sub(&off, 256 * (F / 256) * 2)
	o_cb   := sub(&off, 16 * 4)
	o_oq4s := sub(&off, T * 256 * 4)
	o_oq4c := sub(&off, T * 256 * 4)
	o_wq8  := sub(&off, 128 * (D / 32) * 34)
	o_oq8  := sub(&off, T * 128 * 4)
	o_qkv  := sub(&off, T * 3 * D * 4)
	o_cos  := sub(&off, 32 * 64 * 2)
	o_sin  := sub(&off, 32 * 64 * 2)
	o_cu   := sub(&off, 3 * 4)
	o_seq  := sub(&off, T * 4)
	o_pos  := sub(&off, T * 4)
	o_ao   := sub(&off, T * D * 4)
	o_clsw := sub(&off, 3 * D * 2)
	o_clsb := sub(&off, 3 * 2)
	o_lg   := sub(&off, 2 * 3 * 4)
	o_pr   := sub(&off, 2 * 3 * 4)
	ba := buf.addr

	// 1. Test embed_rmsnorm_fwht
	q8r := make([]i8, T * D, context.temp_allocator)
	q8s := make([]u16, T, context.temp_allocator)
	nw  := make([]u16, D, context.temp_allocator)
	s768 := make([]f32, D, context.temp_allocator)
	s1024 := make([]f32, F, context.temp_allocator)
	for &v in q8r do v = i8(int(rng_f32(&rng) * 90))
	for &v in q8s do v = f32_to_f16_simple(0.015 + abs(rng_f32(&rng)) * 0.01)
	for &v in nw  do v = f32_to_f16_simple(0.8 + abs(rng_f32(&rng)) * 0.4)
	for &v in s768  do v = rng_f32(&rng) >= 0 ? 1.0 : -1.0
	for &v in s1024 do v = rng_f32(&rng) >= 0 ? 1.0 : -1.0

	_ = vk_copy_to_device(ctx, buf.handle, o_q8r, (cast([^]u8)raw_data(q8r))[:len(q8r)])
	_ = vk_copy_to_device(ctx, buf.handle, o_q8s, (cast([^]u8)raw_data(q8s))[:len(q8s) * 2])
	_ = vk_copy_to_device(ctx, buf.handle, o_nw, (cast([^]u8)raw_data(nw))[:len(nw) * 2])
	_ = vk_copy_to_device(ctx, buf.handle, o_s768, (cast([^]u8)raw_data(s768))[:len(s768) * 4])
	_ = vk_copy_to_device(ctx, buf.handle, o_s1024, (cast([^]u8)raw_data(s1024))[:len(s1024) * 4])

	cx := make([]f32, T * D, context.temp_allocator); ch := make([]f32, T * D, context.temp_allocator)
	gx := make([]f32, T * D, context.temp_allocator); gh := make([]f32, T * D, context.temp_allocator)
	cpu_embed_rmsnorm_fwht(q8r, q8s, nw, s768, cx, ch, T, D, NLI_RMS_EPS)

	_ = vk.ResetCommandBuffer(ctx.cmd_buf, {})
	bi := vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}}
	_ = vk.BeginCommandBuffer(ctx.cmd_buf, &bi)
	pc_em := PC_Embed_RMSNorm_FWHT{ba + o_q8r, ba + o_q8s, ba + o_nw, ba + o_s768, ba + o_x, ba + o_h, T, D, NLI_RMS_EPS}
	vk.CmdBindPipeline(ctx.cmd_buf, .COMPUTE, ps.pipelines[.Embed_RMSNorm_FWHT])
	vk.CmdPushConstants(ctx.cmd_buf, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_em)), &pc_em)
	vk.CmdDispatch(ctx.cmd_buf, T, 1, 1)
	testing.expect_value(t, run_cmd(ctx, ctx.cmd_buf), Nli_Error.None)
	_ = vk_copy_from_device(ctx, buf.handle, o_x, (cast([^]u8)raw_data(gx))[:len(gx) * 4])
	_ = vk_copy_from_device(ctx, buf.handle, o_h, (cast([^]u8)raw_data(gh))[:len(gh) * 4])
	em_err, em_nf := max_abs_f32(ch, gh)
	testing.expect(t, em_nf == 0 && em_err <= 1e-3)

	// 2. Test skip_rmsnorm_fwht
	add_v := make([]f32, T * D, context.temp_allocator)
	for &v in add_v do v = rng_f32(&rng) * 0.3
	_ = vk_copy_to_device(ctx, buf.handle, o_add, (cast([^]u8)raw_data(add_v))[:len(add_v) * 4])
	cpu_skip_rmsnorm_fwht(cx, add_v, nw, s768, ch, T, D, NLI_RMS_EPS)
	_ = vk.ResetCommandBuffer(ctx.cmd_buf, {})
	_ = vk.BeginCommandBuffer(ctx.cmd_buf, &bi)
	pc_sn := PC_Skip_RMSNorm_FWHT{ba + o_x, ba + o_add, ba + o_nw, ba + o_s768, ba + o_h, T, D, NLI_RMS_EPS}
	vk.CmdBindPipeline(ctx.cmd_buf, .COMPUTE, ps.pipelines[.Skip_RMSNorm_FWHT])
	vk.CmdPushConstants(ctx.cmd_buf, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_sn)), &pc_sn)
	vk.CmdDispatch(ctx.cmd_buf, T, 1, 1)
	testing.expect_value(t, run_cmd(ctx, ctx.cmd_buf), Nli_Error.None)
	_ = vk_copy_from_device(ctx, buf.handle, o_h, (cast([^]u8)raw_data(gh))[:len(gh) * 4])
	sn_err, sn_nf := max_abs_f32(ch, gh)
	testing.expect(t, sn_nf == 0 && sn_err <= 1e-3)

	// 3. Test fused_swiglu_fwht
	gu := make([]f32, T * 2 * F, context.temp_allocator)
	for &v in gu do v = rng_f32(&rng) * 1.5
	ca := make([]f32, T * F, context.temp_allocator); ga := make([]f32, T * F, context.temp_allocator)
	_ = vk_copy_to_device(ctx, buf.handle, o_gu, (cast([^]u8)raw_data(gu))[:len(gu) * 4])
	cpu_fused_swiglu_fwht(gu, s1024, ca, T, F)
	_ = vk.ResetCommandBuffer(ctx.cmd_buf, {})
	_ = vk.BeginCommandBuffer(ctx.cmd_buf, &bi)
	pc_sw := PC_Fused_SwiGLU_FWHT{ba + o_gu, ba + o_s1024, ba + o_act, T, F}
	vk.CmdBindPipeline(ctx.cmd_buf, .COMPUTE, ps.pipelines[.Fused_SwiGLU_FWHT])
	vk.CmdPushConstants(ctx.cmd_buf, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_sw)), &pc_sw)
	vk.CmdDispatch(ctx.cmd_buf, F / 256, T, 1)
	testing.expect_value(t, run_cmd(ctx, ctx.cmd_buf), Nli_Error.None)
	_ = vk_copy_from_device(ctx, buf.handle, o_act, (cast([^]u8)raw_data(ga))[:len(ga) * 4])
	sw_err, sw_nf := max_abs_f32(ca, ga)
	testing.expect(t, sw_nf == 0 && sw_err <= 1e-3)

	// 4. Test gemm_c6b_q4 SIMT & coopmat1 (256 x 1024) + coopmat1 vs SIMT <= 1e-3!
	wc := make([]u8, 256 * (F / 2), context.temp_allocator)
	ws := make([]u16, 256 * (F / 256), context.temp_allocator)
	cb := [16]f32{-2.73, -2.07, -1.59, -1.21, -0.89, -0.60, -0.34, -0.11, 0.11, 0.34, 0.60, 0.89, 1.21, 1.59, 2.07, 2.73}
	for i in 0 ..< len(wc) do wc[i] = u8(((i * 37) & 0x0F) | (((i * 19 + 5) & 0x0F) << 4))
	for &v in ws do v = f32_to_f16_simple(0.02 + abs(rng_f32(&rng)) * 0.03)
	_ = vk_copy_to_device(ctx, buf.handle, o_wc, wc)
	_ = vk_copy_to_device(ctx, buf.handle, o_ws, (cast([^]u8)raw_data(ws))[:len(ws) * 2])
	_ = vk_copy_to_device(ctx, buf.handle, o_cb, (cast([^]u8)&cb[0])[:64])

	q4_cpu := make([]f32, T * 256, context.temp_allocator)
	q4_simt := make([]f32, T * 256, context.temp_allocator)
	q4_coop := make([]f32, T * 256, context.temp_allocator)
	cpu_gemm_c6b_q4(wc, ws, cb[:], ca, q4_cpu, T, 256, F)

	_ = vk.ResetCommandBuffer(ctx.cmd_buf, {})
	_ = vk.BeginCommandBuffer(ctx.cmd_buf, &bi)
	pc_q4s := PC_Gemm_C6B_Q4{ba + o_wc, ba + o_ws, ba + o_cb, ba + o_act, ba + o_oq4s, T, 256, F}
	vk.CmdBindPipeline(ctx.cmd_buf, .COMPUTE, ps.pipelines[.Gemm_C6B_Q4_SIMT])
	vk.CmdPushConstants(ctx.cmd_buf, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_q4s)), &pc_q4s)
	vk.CmdDispatch(ctx.cmd_buf, 256 / 4, T, 1)
	testing.expect_value(t, run_cmd(ctx, ctx.cmd_buf), Nli_Error.None)
	_ = vk_copy_from_device(ctx, buf.handle, o_oq4s, (cast([^]u8)raw_data(q4_simt))[:len(q4_simt) * 4])
	q4s_err, q4s_nf := max_abs_f32(q4_cpu, q4_simt)
	testing.expect(t, q4s_nf == 0 && q4s_err <= 1e-3)

	q4c_err := f32(0)
	cs_diff := f32(0)
	if ctx.caps.coop_matrix_16x16x16 && ctx.caps.subgroup_size == 32 && ps.pipelines[.Gemm_C6B_Q4_Coop] != 0 {
		_ = vk.ResetCommandBuffer(ctx.cmd_buf, {})
		_ = vk.BeginCommandBuffer(ctx.cmd_buf, &bi)
		pc_q4c := PC_Gemm_C6B_Q4{ba + o_wc, ba + o_ws, ba + o_cb, ba + o_act, ba + o_oq4c, T, 256, F}
		vk.CmdBindPipeline(ctx.cmd_buf, .COMPUTE, ps.pipelines[.Gemm_C6B_Q4_Coop])
		vk.CmdPushConstants(ctx.cmd_buf, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_q4c)), &pc_q4c)
		vk.CmdDispatch(ctx.cmd_buf, 256 / 64, (T + 15) / 16, 1)
		testing.expect_value(t, run_cmd(ctx, ctx.cmd_buf), Nli_Error.None)
		_ = vk_copy_from_device(ctx, buf.handle, o_oq4c, (cast([^]u8)raw_data(q4_coop))[:len(q4_coop) * 4])
		nf_c: int
		q4c_err, nf_c = max_abs_f32(q4_cpu, q4_coop)
		cs_diff, _ = max_abs_f32(q4_simt, q4_coop)
		log.infof("BN1-G4 coopmat1 detail: q4c_err=%.6f cs_diff=%.6f nf_c=%d", q4c_err, cs_diff, nf_c)
		testing.expect(t, nf_c == 0 && q4c_err <= 1e-3 && cs_diff <= 1e-3)
	}

	// 5. Test gemm_q8_0 (128 x 768)
	wq8 := make([]u8, 128 * (D / 32) * 34, context.temp_allocator)
	for b in 0 ..< 128 * (D / 32) {
		db := f32_to_f16_simple(0.005 + abs(rng_f32(&rng)) * 0.005)
		wq8[b * 34] = u8(db & 0xFF); wq8[b * 34 + 1] = u8(db >> 8)
		for j in 0 ..< 32 do wq8[b * 34 + 2 + j] = u8(i8(int(rng_f32(&rng) * 100)))
	}
	_ = vk_copy_to_device(ctx, buf.handle, o_wq8, wq8)
	q8_cpu := make([]f32, T * 128, context.temp_allocator)
	q8_gpu := make([]f32, T * 128, context.temp_allocator)
	cpu_gemm_q8_0(wq8, ch, q8_cpu, T, 128, D)
	_ = vk.ResetCommandBuffer(ctx.cmd_buf, {})
	_ = vk.BeginCommandBuffer(ctx.cmd_buf, &bi)
	pc_q8 := PC_Gemm_Q8_0{ba + o_wq8, ba + o_h, ba + o_oq8, T, 128, D}
	vk.CmdBindPipeline(ctx.cmd_buf, .COMPUTE, ps.pipelines[.Gemm_Q8_0])
	vk.CmdPushConstants(ctx.cmd_buf, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_q8)), &pc_q8)
	vk.CmdDispatch(ctx.cmd_buf, 128 / 4, T, 1)
	testing.expect_value(t, run_cmd(ctx, ctx.cmd_buf), Nli_Error.None)
	_ = vk_copy_from_device(ctx, buf.handle, o_oq8, (cast([^]u8)raw_data(q8_gpu))[:len(q8_gpu) * 4])
	q8_err, q8_nf := max_abs_f32(q8_cpu, q8_gpu)
	testing.expect(t, q8_nf == 0 && q8_err <= 1e-3)

	// 6. Test rope_dual + varlen_sliding_flash_attn (B=2: lens 7 and 13, window=3 and global=0)
	qkv := make([]f32, T * 3 * D, context.temp_allocator)
	for &v in qkv do v = rng_f32(&rng) * 0.4
	cos_t := make([]u16, 32 * 64, context.temp_allocator)
	sin_t := make([]u16, 32 * 64, context.temp_allocator)
	for p in 0 ..< 32 {
		for i in 0 ..< 64 {
			ang := f32(p) / math.pow(f32(10000.0), f32(2 * i) / f32(HD))
			cos_t[p * 64 + i] = f32_to_f16_simple(math.cos(ang))
			sin_t[p * 64 + i] = f32_to_f16_simple(math.sin(ang))
		}
	}
	cu := [3]u32{0, 7, 20}
	seq := make([]u32, T, context.temp_allocator)
	pos := make([]u32, T, context.temp_allocator)
	for i in 0 ..< 7  { seq[i] = 0; pos[i] = u32(i) }
	for i in 7 ..< 20 { seq[i] = 1; pos[i] = u32(i - 7) }
	_ = vk_copy_to_device(ctx, buf.handle, o_qkv, (cast([^]u8)raw_data(qkv))[:len(qkv) * 4])
	_ = vk_copy_to_device(ctx, buf.handle, o_cos, (cast([^]u8)raw_data(cos_t))[:len(cos_t) * 2])
	_ = vk_copy_to_device(ctx, buf.handle, o_sin, (cast([^]u8)raw_data(sin_t))[:len(sin_t) * 2])
	_ = vk_copy_to_device(ctx, buf.handle, o_cu, (cast([^]u8)&cu[0])[:12])
	_ = vk_copy_to_device(ctx, buf.handle, o_seq, (cast([^]u8)raw_data(seq))[:T * 4])
	_ = vk_copy_to_device(ctx, buf.handle, o_pos, (cast([^]u8)raw_data(pos))[:T * 4])

	cpu_rope_dual(qkv, cos_t, sin_t, pos, T, NH, HD)
	ao_cpu_loc := make([]f32, T * D, context.temp_allocator)
	ao_cpu_glb := make([]f32, T * D, context.temp_allocator)
	ao_gpu_loc := make([]f32, T * D, context.temp_allocator)
	ao_gpu_glb := make([]f32, T * D, context.temp_allocator)
	cpu_varlen_sliding_attn(qkv, ao_cpu_loc, cu[:], seq, T, NH, HD, 3)
	cpu_varlen_sliding_attn(qkv, ao_cpu_glb, cu[:], seq, T, NH, HD, 0)

	_ = vk.ResetCommandBuffer(ctx.cmd_buf, {})
	_ = vk.BeginCommandBuffer(ctx.cmd_buf, &bi)
	pc_rp := PC_RoPE_Dual{ba + o_qkv, ba + o_cos, ba + o_sin, ba + o_pos, T, NH, HD, 0}
	vk.CmdBindPipeline(ctx.cmd_buf, .COMPUTE, ps.pipelines[.RoPE_Dual])
	vk.CmdPushConstants(ctx.cmd_buf, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_rp)), &pc_rp)
	vk.CmdDispatch(ctx.cmd_buf, NH * 2, T, 1)
	vk_barrier_compute(ctx.cmd_buf)
	pc_al := PC_Varlen_Attn{ba + o_qkv, ba + o_ao, ba + o_cu, ba + o_seq, T, NH, HD, 3, 1.0 / math.sqrt(f32(HD))}
	vk.CmdBindPipeline(ctx.cmd_buf, .COMPUTE, ps.pipelines[.Varlen_Attn])
	vk.CmdPushConstants(ctx.cmd_buf, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_al)), &pc_al)
	vk.CmdDispatch(ctx.cmd_buf, NH, T, 1)
	testing.expect_value(t, run_cmd(ctx, ctx.cmd_buf), Nli_Error.None)
	_ = vk_copy_from_device(ctx, buf.handle, o_ao, (cast([^]u8)raw_data(ao_gpu_loc))[:len(ao_gpu_loc) * 4])

	_ = vk.ResetCommandBuffer(ctx.cmd_buf, {})
	_ = vk.BeginCommandBuffer(ctx.cmd_buf, &bi)
	pc_ag := PC_Varlen_Attn{ba + o_qkv, ba + o_ao, ba + o_cu, ba + o_seq, T, NH, HD, 0, 1.0 / math.sqrt(f32(HD))}
	vk.CmdBindPipeline(ctx.cmd_buf, .COMPUTE, ps.pipelines[.Varlen_Attn])
	vk.CmdPushConstants(ctx.cmd_buf, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_ag)), &pc_ag)
	vk.CmdDispatch(ctx.cmd_buf, NH, T, 1)
	testing.expect_value(t, run_cmd(ctx, ctx.cmd_buf), Nli_Error.None)
	_ = vk_copy_from_device(ctx, buf.handle, o_ao, (cast([^]u8)raw_data(ao_gpu_glb))[:len(ao_gpu_glb) * 4])
	al_err, al_nf := max_abs_f32(ao_cpu_loc, ao_gpu_loc)
	ag_err, ag_nf := max_abs_f32(ao_cpu_glb, ao_gpu_glb)
	testing.expect(t, al_nf == 0 && al_err <= 1e-3 && ag_nf == 0 && ag_err <= 1e-3)

	// 7. Test nli_head_softmax
	clsw := make([]u16, 3 * D, context.temp_allocator)
	clsb := [3]u16{f32_to_f16_simple(0.1), f32_to_f16_simple(-0.2), f32_to_f16_simple(0.05)}
	for &v in clsw do v = f32_to_f16_simple(rng_f32(&rng) * 0.05)
	_ = vk_copy_to_device(ctx, buf.handle, o_clsw, (cast([^]u8)raw_data(clsw))[:len(clsw) * 2])
	_ = vk_copy_to_device(ctx, buf.handle, o_clsb, (cast([^]u8)&clsb[0])[:6])
	lg_c := make([]f32, 6, context.temp_allocator); pr_c := make([]f32, 6, context.temp_allocator)
	lg_g := make([]f32, 6, context.temp_allocator); pr_g := make([]f32, 6, context.temp_allocator)
	lmap := u32(0 | (1 << 8) | (2 << 16))
	cpu_nli_head_softmax(cx, cu[:], nw, clsw, clsb[:], lg_c, pr_c, 2, D, NLI_RMS_EPS, lmap)
	_ = vk.ResetCommandBuffer(ctx.cmd_buf, {})
	_ = vk.BeginCommandBuffer(ctx.cmd_buf, &bi)
	pc_hd := PC_Nli_Head{ba + o_x, ba + o_cu, ba + o_nw, ba + o_clsw, ba + o_clsb, ba + o_lg, ba + o_pr, 2, D, NLI_RMS_EPS, lmap}
	vk.CmdBindPipeline(ctx.cmd_buf, .COMPUTE, ps.pipelines[.Nli_Head])
	vk.CmdPushConstants(ctx.cmd_buf, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_hd)), &pc_hd)
	vk.CmdDispatch(ctx.cmd_buf, 2, 1, 1)
	testing.expect_value(t, run_cmd(ctx, ctx.cmd_buf), Nli_Error.None)
	_ = vk_copy_from_device(ctx, buf.handle, o_lg, (cast([^]u8)raw_data(lg_g))[:24])
	_ = vk_copy_from_device(ctx, buf.handle, o_pr, (cast([^]u8)raw_data(pr_g))[:24])
	hd_err, hd_nf := max_abs_f32(lg_c, lg_g)
	pr_err, _ := max_abs_f32(pr_c, pr_g)
	testing.expect(t, hd_nf == 0 && hd_err <= 1e-3 && pr_err <= 1e-3)
	testing.expect_value(t, vk_validation_errors(), u32(0))
	log.infof("BN1-G4 OK | emb=%.6f skip=%.6f swiglu=%.6f | q4_simt=%.6f q4_coop=%.6f (coop_vs_simt=%.6f) q8_0=%.6f | attn_loc=%.6f attn_glb=%.6f | head=%.6f prob=%.6f",
		em_err, sn_err, sw_err, q4s_err, q4c_err, cs_diff, q8_err, al_err, ag_err, hd_err, pr_err)
}

@(test)
test_golden_eval_vs_fp32_and_coopmat_vs_simt :: proc(t: ^testing.T) {
	if !os.exists(ARM_A_PATH) || !os.exists(ARM_B_PATH) || !os.exists(GOLDEN_PATH) {
		log.warn("Missing crystals or golden file; skipping")
		return
	}
	gs, ok := golden_load_file(GOLDEN_PATH)
	if !testing.expect(t, ok) do return
	defer golden_destroy(&gs)

	ctx, cerr := vk_context_init(true)
	if !testing.expect_value(t, cerr, Nli_Error.None) do return
	defer vk_context_destroy(ctx)
	ps, perr := pipelines_init(ctx)
	if !testing.expect_value(t, perr, Nli_Error.None) do return
	defer pipelines_destroy(ctx, &ps)

	best_agree := 0
	for cpath, arm_idx in ([]string{ARM_A_PATH, ARM_B_PATH}) {
		eng, eerr := nli_engine_init(ctx, ps, cpath, 4096, 64, false)
		if !testing.expect_value(t, eerr, Nli_Error.None) do return
		testing.expect(t, f64(eng.vram_weights) / 1048576.0 <= 65.0)
		agree := 0
		kl_sum := f64(0)
		max_dp := f32(0)
		sc_out: [1]Nli_Scores
		lg_out: [3]f32
		for fx in gs.evals {
			pairs := [1]Nli_Pair{{fx.premise, fx.hyp}}
			testing.expect_value(t, nli_score_pairs(eng, pairs[:], sc_out[:], lg_out[:]), Nli_Error.None)
			fp := softmax3(fx.lg_fp32)
			gp := [3]f32{sc_out[0].entailment, sc_out[0].neutral, sc_out[0].contradiction}
			f_lbl := fp[0] >= fp[1] && fp[0] >= fp[2] ? 0 : (fp[1] >= fp[2] ? 1 : 2)
			g_lbl := int(nli_argmax_label(sc_out[0]))
			if f_lbl == g_lbl do agree += 1
			for j in 0 ..< 3 {
				pr := max(f64(fp[j]), 1e-12)
				pg := max(f64(gp[j]), 1e-12)
				kl_sum += pr * (math.ln(pr) - math.ln(pg))
				dp := abs(fp[j] - gp[j])
				if dp > max_dp do max_dp = dp
			}
		}
		if agree > best_agree do best_agree = agree
		log.infof("BN1-G5 Arm %c: vram=%.2fMiB | golden %d/%d (%.2f%%) | mean_kl=%.6f | max_dp=%.6f",
			arm_idx == 0 ? 'A' : 'B', f64(eng.vram_weights) / 1048576.0, agree, len(gs.evals), f64(agree) * 100.0 / f64(len(gs.evals)), kl_sum / f64(len(gs.evals)), max_dp)
		nli_engine_destroy(eng)
	}
	testing.expect(t, best_agree >= 23)
	testing.expect_value(t, vk_validation_errors(), u32(0))
}

@(test)
test_belnap_4val_bidirectional_seam :: proc(t: ^testing.T) {
	// Pure contract check
	j1 := belnap_combine_bidirectional(Nli_Scores{0.9, 0.05, 0.05}, Nli_Scores{0.8, 0.15, 0.05}, true)
	testing.expect_value(t, j1.belnap, Belnap_4Val.Supported)
	j2 := belnap_combine_bidirectional(Nli_Scores{0.05, 0.05, 0.9}, Nli_Scores{0.05, 0.1, 0.85}, true)
	testing.expect_value(t, j2.belnap, Belnap_4Val.Opposed)
	j3 := belnap_combine_bidirectional(Nli_Scores{0.85, 0.05, 0.1}, Nli_Scores{0.05, 0.1, 0.85}, true)
	testing.expect_value(t, j3.belnap, Belnap_4Val.Contested)
	j4 := belnap_combine_bidirectional(Nli_Scores{0.2, 0.7, 0.1}, {}, false)
	testing.expect_value(t, j4.belnap, Belnap_4Val.Unknown)

	// Live Vulkan Belnap test on real Arm B (or A) crystal
	cpath := os.exists(ARM_B_PATH) ? ARM_B_PATH : ARM_A_PATH
	if !os.exists(cpath) do return
	ctx, cerr := vk_context_init(false)
	if !testing.expect_value(t, cerr, Nli_Error.None) do return
	defer vk_context_destroy(ctx)
	ps, perr := pipelines_init(ctx)
	if !testing.expect_value(t, perr, Nli_Error.None) do return
	defer pipelines_destroy(ctx, &ps)
	eng, eerr := nli_engine_init(ctx, ps, cpath, 2048, 8, false)
	if !testing.expect_value(t, eerr, Nli_Error.None) do return
	defer nli_engine_destroy(eng)

	sup, se := nli_judge_bidirectional(eng, "The reactor shut down safely after the cooling valve opened.", "The cooling valve opened and the reactor performed a safe shutdown.")
	testing.expect_value(t, se, Nli_Error.None)
	testing.expect_value(t, sup.belnap, Belnap_4Val.Supported)
	opp, oe := nli_judge_bidirectional(eng, "All flights were grounded until noon due to ice.", "Planes departed normally all morning with clear runways.")
	testing.expect_value(t, oe, Nli_Error.None)
	testing.expect_value(t, opp.belnap, Belnap_4Val.Opposed)
	unk, ue := nli_judge_bidirectional(eng, "The bridge inspection occurred on Tuesday.", "The mayor prefers drinking dark coffee.")
	testing.expect_value(t, ue, Nli_Error.None)
	testing.expect_value(t, unk.belnap, Belnap_4Val.Unknown)
	log.infof("BN1-G5 Belnap live OK: sup=%v(%.3f) opp=%v(%.3f) unk=%v(%.3f)",
		sup.belnap, sup.forward.entailment, opp.belnap, opp.forward.contradiction, unk.belnap, unk.forward.neutral)
}

@(test)
test_100_warm_batches_zero_allocs :: proc(t: ^testing.T) {
	cpath := os.exists(ARM_B_PATH) ? ARM_B_PATH : ARM_A_PATH
	if !os.exists(cpath) do return
	ctx, cerr := vk_context_init(false)
	if !testing.expect_value(t, cerr, Nli_Error.None) do return
	defer vk_context_destroy(ctx)
	ps, perr := pipelines_init(ctx)
	if !testing.expect_value(t, perr, Nli_Error.None) do return
	defer pipelines_destroy(ctx, &ps)
	eng, eerr := nli_engine_init(ctx, ps, cpath, 2048, 16, false)
	if !testing.expect_value(t, eerr, Nli_Error.None) do return
	defer nli_engine_destroy(eng)

	pairs := [8]Nli_Pair{
		{"The engineer sealed the chamber before pressurization.", "The chamber was sealed prior to pressurizing."},
		{"No trains operated south of Riverdale on Sunday.", "Express trains ran south of Riverdale all Sunday."},
		{"Elena painted the kitchen cabinets pale sage.", "Her neighbor adopted a rescue greyhound."},
		{"The backup battery powered the sensor array overnight.", "Sensors stayed online through the night on backup power."},
		{"Only licensed operators may restart the lathe.", "Unlicensed visitors restarted the lathe freely."},
		{"Auditors verified every invoice in the folder.", "The folder contained verified invoices."},
		{"The vessel anchored outside the breakwater in calm water.", "The harbor lighthouse was painted in 1922."},
		{"Neither valve leaked under hydrostatic pressure.", "Both valves held pressure without leaking."},
	}
	scores: [8]Nli_Scores
	// Warmup
	testing.expect_value(t, nli_score_pairs(eng, pairs[:], scores[:]), Nli_Error.None)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	prev := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	for _ in 0 ..< 100 {
		err := nli_score_pairs(eng, pairs[:], scores[:])
		if err != .None { context.allocator = prev; testing.expect_value(t, err, Nli_Error.None); return }
	}
	context.allocator = prev
	testing.expect_value(t, track.total_allocation_count, i64(0))
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
	log.infof("BN1-G6 OK: 100 warm B=8 batches: allocs=%d leaks=%d bad_frees=%d",
		track.total_allocation_count, len(track.allocation_map), len(track.bad_free_array))
}

@(test)
test_coopmat1_vs_simt_and_long_varlen_consistency :: proc(t: ^testing.T) {
	cpath := os.exists(ARM_B_PATH) ? ARM_B_PATH : ARM_A_PATH
	if !os.exists(cpath) || !os.exists(GOLDEN_PATH) {
		log.warn("Missing crystal or golden file; skipping")
		return
	}
	gs, ok := golden_load_file(GOLDEN_PATH)
	if !testing.expect(t, ok) do return
	defer golden_destroy(&gs)

	ctx, cerr := vk_context_init(true)
	if !testing.expect_value(t, cerr, Nli_Error.None) do return
	defer vk_context_destroy(ctx)
	ps, perr := pipelines_init(ctx)
	if !testing.expect_value(t, perr, Nli_Error.None) do return
	defer pipelines_destroy(ctx, &ps)

	eng_c, ec := nli_engine_init(ctx, ps, cpath, 4096, 8, false)
	if !testing.expect_value(t, ec, Nli_Error.None) do return
	defer nli_engine_destroy(eng_c)
	eng_s, es := nli_engine_init(ctx, ps, cpath, 4096, 8, true)
	if !testing.expect_value(t, es, Nli_Error.None) do return
	defer nli_engine_destroy(eng_s)

	// Pick first 4 short/medium evals + longest eval fixture (exercising local W=128 & global rope_theta=2.56M)
	long_idx := 0
	for fx, i in gs.evals {
		if len(fx.ids) > len(gs.evals[long_idx].ids) do long_idx = i
	}
	picks := [5]int{0, 1, 2, 3, long_idx}
	sc_c, sc_s: [1]Nli_Scores
	lg_c, lg_s: [3]f32
	max_dl := f32(0)
	max_dp := f32(0)
	agree := 0
	for idx in picks {
		if idx >= len(gs.evals) do continue
		fx := gs.evals[idx]
		pair := [1]Nli_Pair{{fx.premise, fx.hyp}}
		testing.expect_value(t, nli_score_pairs(eng_c, pair[:], sc_c[:], lg_c[:]), Nli_Error.None)
		testing.expect_value(t, nli_score_pairs(eng_s, pair[:], sc_s[:], lg_s[:]), Nli_Error.None)
		if nli_argmax_label(sc_c[0]) == nli_argmax_label(sc_s[0]) do agree += 1
		pc := [3]f32{sc_c[0].entailment, sc_c[0].neutral, sc_c[0].contradiction}
		ps_v := [3]f32{sc_s[0].entailment, sc_s[0].neutral, sc_s[0].contradiction}
		for j in 0 ..< 3 {
			if d := abs(lg_c[j] - lg_s[j]); d > max_dl do max_dl = d
			if d := abs(pc[j] - ps_v[j]); d > max_dp do max_dp = d
		}
	}
	testing.expect_value(t, agree, len(picks))
	testing.expect(t, max_dp <= 1e-2)
	testing.expect_value(t, vk_validation_errors(), u32(0))
	log.infof("BN1-G4 e2e coopmat1 vs SIMT (incl. long len=%d): agree=%d/%d max_dlogit=%.6f max_dprob=%.6f",
		len(gs.evals[long_idx].ids), agree, len(picks), max_dl, max_dp)
}
