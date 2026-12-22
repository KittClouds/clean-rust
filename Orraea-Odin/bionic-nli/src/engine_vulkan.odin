package bionic_nli

import "base:runtime"
import "core:math"
import "core:time"
import vk "vendor:vulkan"

// Native pure-Odin raw vendor:vulkan 1.3 runtime for UltraBERT-150M-nli (UBRT01).
// - Zero CUDA DLLs, zero ONNX Runtime, zero mmap.
// - VOCAB_Q8 stays strictly off-VRAM on host; only active batch token rows upload.
// - Entire 24L unpadded varlen batch executes in ONE command buffer submit.
// - Uses VK_KHR_cooperative_matrix (coopmat1 16x16x16) with clean SIMT fallback.
// - Preallocated scratch & host buffers -> 0 warm host heap allocations per batch!

Gpu_Slab_Addr :: struct {
	is_q8:       bool,
	out_dim:     u32,
	in_dim:      u32,
	codes_addr:  u64,
	scales_addr: u64,
}

Nli_Engine :: struct {
	ctx:              ^Vk_Context,
	ps:               Pipeline_Set,
	crystal:          Crystal,
	tok:              Nli_Tokenizer,
	tok_scr:          Tok_Scratch,

	max_tokens:       int,
	max_pairs:        int,
	force_simt:       bool,

	// Single DEVICE_LOCAL weight slab (<= 64 MiB!)
	weight_buf:       Vk_Buffer,
	vram_weights:     u64,
	cos_local_addr:   u64,
	sin_local_addr:   u64,
	cos_global_addr:  u64,
	sin_global_addr:  u64,
	in_norm_addr:     [NLI_NUM_LAYERS]u64,
	post_norm_addr:   [NLI_NUM_LAYERS]u64,
	final_norm_addr:  u64,
	codebk_addr:      u64,
	signs_768_addr:   u64,
	signs_1024_addr:  u64,
	slabs:            [NLI_NUM_LAYERS][4]Gpu_Slab_Addr,
	cls_w_addr:       u64,
	cls_b_addr:       u64,

	// Preallocated DEVICE_LOCAL activation scratch
	act_buf:          Vk_Buffer,
	buf_q8_rows:      u64,
	buf_q8_scales:    u64,
	buf_cu:           u64,
	buf_seq_of_tok:   u64,
	buf_pos_ids:      u64,
	buf_x:            u64,
	buf_h:            u64,
	buf_qkv:          u64,
	buf_ao:           u64,
	buf_gu:           u64,
	buf_act:          u64,
	buf_logits:       u64,
	buf_probs:        u64,

	// Pre-mapped host-visible upload/readback buffers
	in_host:          Vk_Buffer,
	h_off_q8_rows:    u64,
	h_off_q8_sc:      u64,
	h_off_cu:         u64,
	h_off_seq:        u64,
	h_off_pos:        u64,
	out_host:         Vk_Buffer,
	o_off_logits:     u64,
	o_off_probs:      u64,

	// Preallocated CPU packing scratch (0 warm allocs per batch!)
	tok_ids_tmp:      [dynamic]i32,
	batch_ids:        [dynamic]i32,
	cu_tmp:           []u32,
	seq_tmp:          []u32,
	pos_tmp:          []u32,
}

align_up :: #force_inline proc "contextless" (v, a: u64) -> u64 {
	return (v + a - 1) & ~(a - 1)
}

nli_engine_init :: proc(
	ctx: ^Vk_Context,
	ps: Pipeline_Set,
	crystal_path: string,
	max_tokens := 4096,
	max_pairs := 64,
	force_simt := false,
) -> (eng: ^Nli_Engine, err: Nli_Error) {
	if max_tokens < 64 || max_pairs < 1 do return nil, .Invalid_Arg
	eng = new(Nli_Engine)
	eng.ctx = ctx
	eng.ps = ps
	eng.max_tokens = max_tokens
	eng.max_pairs = max_pairs
	eng.force_simt = force_simt
	defer if err != .None { nli_engine_destroy(eng); eng = nil }

	if eng.crystal, err = crystal_open(crystal_path, true); err != .None do return eng, err
	if !nli_tokenizer_init(&eng.tok, eng.crystal.tok_raw) do return eng, .Bad_Tokenizer
	tok_scratch_init(&eng.tok_scr)

	// Calculate single <= 64 MiB DEVICE_LOCAL weight slab layout
	alloc_sub :: proc(off: ^u64, sz: u64) -> u64 {
		at := align_up(off^, 256)
		off^ = at + sz
		return at
	}
	c := &eng.crystal
	rope_sz   := u64(len(c.rope_raw))
	norms_sz  := u64(len(c.norms_raw))
	cb_sz     := u64(len(c.codebk_raw))
	signs_sz  := u64(len(c.signs_raw))
	trunk_sz  := u64(len(c.trunk_raw))
	head_sz   := u64(len(c.head_raw))

	w_off: u64 = 0
	o_rope  := alloc_sub(&w_off, rope_sz)
	o_norms := alloc_sub(&w_off, norms_sz)
	o_cb    := alloc_sub(&w_off, cb_sz)
	o_signs := alloc_sub(&w_off, signs_sz)
	o_trunk := alloc_sub(&w_off, trunk_sz)
	o_head  := alloc_sub(&w_off, head_sz)

	if eng.weight_buf, err = vk_buffer_create(ctx, w_off, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true); err != .None do return eng, err
	eng.vram_weights = rope_sz + norms_sz + cb_sz + signs_sz + trunk_sz + head_sz

	if err = vk_copy_to_device(ctx, eng.weight_buf.handle, o_rope, c.rope_raw); err != .None do return eng, err
	if err = vk_copy_to_device(ctx, eng.weight_buf.handle, o_norms, c.norms_raw); err != .None do return eng, err
	if err = vk_copy_to_device(ctx, eng.weight_buf.handle, o_cb, c.codebk_raw); err != .None do return eng, err
	if err = vk_copy_to_device(ctx, eng.weight_buf.handle, o_signs, c.signs_raw); err != .None do return eng, err
	if err = vk_copy_to_device(ctx, eng.weight_buf.handle, o_trunk, c.trunk_raw); err != .None do return eng, err
	if err = vk_copy_to_device(ctx, eng.weight_buf.handle, o_head, c.head_raw); err != .None do return eng, err

	wb := eng.weight_buf.addr
	half_rope_tbl := u64(NLI_MAX_POSITIONS * NLI_HALF_HEAD_DIM * 2)
	eng.cos_local_addr  = wb + o_rope
	eng.sin_local_addr  = wb + o_rope + half_rope_tbl
	eng.cos_global_addr = wb + o_rope + half_rope_tbl * 2
	eng.sin_global_addr = wb + o_rope + half_rope_tbl * 3

	norm_vec_bytes := u64(NLI_HIDDEN_SIZE * 2)
	for l in 0 ..< NLI_NUM_LAYERS {
		eng.in_norm_addr[l]   = wb + o_norms + u64(l * 2) * norm_vec_bytes
		eng.post_norm_addr[l] = wb + o_norms + u64(l * 2 + 1) * norm_vec_bytes
	}
	eng.final_norm_addr = wb + o_norms + u64(NLI_NUM_LAYERS * 2) * norm_vec_bytes
	eng.codebk_addr     = wb + o_cb
	eng.signs_768_addr  = wb + o_signs
	eng.signs_1024_addr = wb + o_signs + u64(NLI_HIDDEN_SIZE * 4)

	for l in 0 ..< NLI_NUM_LAYERS {
		for si in 0 ..< 4 {
			sr := c.slabs[l][si]
			eng.slabs[l][si] = Gpu_Slab_Addr{
				is_q8       = sr.is_q8,
				out_dim     = sr.out_dim,
				in_dim      = sr.in_dim,
				codes_addr  = wb + o_trunk + sr.rel_off,
				scales_addr = sr.is_q8 ? 0 : (wb + o_trunk + sr.scales_off),
			}
		}
	}
	eng.cls_w_addr = wb + o_head
	eng.cls_b_addr = wb + o_head + u64(3 * NLI_HIDDEN_SIZE * 2)

	// Immediately free host staging copies of GPU-resident sections!
	crystal_release_gpu_staging(&eng.crystal)

	// Preallocate DEVICE_LOCAL activation scratch
	mt := u64(max_tokens)
	mp := u64(max_pairs)
	a_off: u64 = 0
	oq8r  := alloc_sub(&a_off, mt * NLI_HIDDEN_SIZE)
	oq8s  := alloc_sub(&a_off, mt * 2)
	ocu   := alloc_sub(&a_off, (mp + 1) * 4)
	oseq  := alloc_sub(&a_off, mt * 4)
	opos  := alloc_sub(&a_off, mt * 4)
	ox    := alloc_sub(&a_off, mt * NLI_HIDDEN_SIZE * 4)
	oh    := alloc_sub(&a_off, mt * NLI_HIDDEN_SIZE * 4)
	oqkv  := alloc_sub(&a_off, mt * 3 * NLI_HIDDEN_SIZE * 4)
	oao   := alloc_sub(&a_off, mt * NLI_HIDDEN_SIZE * 4)
	ogu   := alloc_sub(&a_off, mt * 2 * NLI_INTER_SIZE * 4)
	oact  := alloc_sub(&a_off, mt * NLI_INTER_SIZE * 4)
	olg   := alloc_sub(&a_off, mp * 3 * 4)
	opr   := alloc_sub(&a_off, mp * 3 * 4)

	if eng.act_buf, err = vk_buffer_create(ctx, a_off, {.STORAGE_BUFFER, .TRANSFER_DST, .TRANSFER_SRC}, {.DEVICE_LOCAL}, true); err != .None do return eng, err
	ab := eng.act_buf.addr
	eng.buf_q8_rows    = ab + oq8r
	eng.buf_q8_scales  = ab + oq8s
	eng.buf_cu         = ab + ocu
	eng.buf_seq_of_tok = ab + oseq
	eng.buf_pos_ids    = ab + opos
	eng.buf_x          = ab + ox
	eng.buf_h          = ab + oh
	eng.buf_qkv        = ab + oqkv
	eng.buf_ao         = ab + oao
	eng.buf_gu         = ab + ogu
	eng.buf_act        = ab + oact
	eng.buf_logits     = ab + olg
	eng.buf_probs      = ab + opr

	// Pre-mapped host-visible I/O buffers
	hi_off: u64 = 0
	eng.h_off_q8_rows = alloc_sub(&hi_off, mt * NLI_HIDDEN_SIZE)
	eng.h_off_q8_sc   = alloc_sub(&hi_off, mt * 2)
	eng.h_off_cu      = alloc_sub(&hi_off, (mp + 1) * 4)
	eng.h_off_seq     = alloc_sub(&hi_off, mt * 4)
	eng.h_off_pos     = alloc_sub(&hi_off, mt * 4)
	if eng.in_host, err = vk_buffer_create(ctx, hi_off, {.TRANSFER_SRC}, {.HOST_VISIBLE, .HOST_COHERENT}, false); err != .None do return eng, err
	mp_in: rawptr
	if vk.MapMemory(ctx.device, eng.in_host.memory, 0, vk.DeviceSize(eng.in_host.size), {}, &mp_in) != .SUCCESS do return eng, .Vulkan_Alloc
	eng.in_host.mapped = cast([^]u8)mp_in

	ho_off: u64 = 0
	eng.o_off_logits = alloc_sub(&ho_off, mp * 3 * 4)
	eng.o_off_probs  = alloc_sub(&ho_off, mp * 3 * 4)
	if eng.out_host, err = vk_buffer_create(ctx, ho_off, {.TRANSFER_DST}, {.HOST_VISIBLE, .HOST_COHERENT}, false); err != .None do return eng, err
	mp_out: rawptr
	if vk.MapMemory(ctx.device, eng.out_host.memory, 0, vk.DeviceSize(eng.out_host.size), {}, &mp_out) != .SUCCESS do return eng, .Vulkan_Alloc
	eng.out_host.mapped = cast([^]u8)mp_out

	eng.tok_ids_tmp = make([dynamic]i32, 0, NLI_MAX_POSITIONS)
	eng.batch_ids   = make([dynamic]i32, 0, max_tokens)
	eng.cu_tmp      = make([]u32, max_pairs + 1)
	eng.seq_tmp     = make([]u32, max_tokens)
	eng.pos_tmp     = make([]u32, max_tokens)
	return eng, .None
}

nli_engine_destroy :: proc(eng: ^Nli_Engine) {
	if eng == nil do return
	ctx := eng.ctx
	if ctx != nil && ctx.device != nil {
		_ = vk.DeviceWaitIdle(ctx.device)
		vk_buffer_destroy(ctx, &eng.out_host)
		vk_buffer_destroy(ctx, &eng.in_host)
		vk_buffer_destroy(ctx, &eng.act_buf)
		vk_buffer_destroy(ctx, &eng.weight_buf)
	}
	delete(eng.tok_ids_tmp)
	delete(eng.batch_ids)
	if len(eng.cu_tmp) > 0  do delete(eng.cu_tmp)
	if len(eng.seq_tmp) > 0 do delete(eng.seq_tmp)
	if len(eng.pos_tmp) > 0 do delete(eng.pos_tmp)
	tok_scratch_destroy(&eng.tok_scr)
	nli_tokenizer_destroy(&eng.tok)
	crystal_destroy(&eng.crystal)
	free(eng)
}

@(private = "file")
emit_gemm :: #force_inline proc(cmd: vk.CommandBuffer, eng: ^Nli_Engine, sl: Gpu_Slab_Addr, x_addr, out_addr: u64, m_rows: u32) {
	sg := eng.ctx.caps.subgroup_size
	if sl.is_q8 {
		n_sg := max(u32(128) / max(sg, 1), 1)
		pc := PC_Gemm_Q8_0{w_q8_addr = sl.codes_addr, x_addr = x_addr, out_addr = out_addr, m_rows = m_rows, n_cols = sl.out_dim, k_dim = sl.in_dim}
		vk.CmdBindPipeline(cmd, .COMPUTE, eng.ps.pipelines[.Gemm_Q8_0])
		vk.CmdPushConstants(cmd, eng.ps.layout, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
		vk.CmdDispatch(cmd, (sl.out_dim + n_sg - 1) / n_sg, m_rows, 1)
		return
	}
	pc := PC_Gemm_C6B_Q4{
		w_codes_addr = sl.codes_addr, w_scales_addr = sl.scales_addr, codebk_addr = eng.codebk_addr,
		x_addr = x_addr, out_addr = out_addr, m_rows = m_rows, n_cols = sl.out_dim, k_dim = sl.in_dim,
	}
	use_coop := !eng.force_simt && eng.ctx.caps.coop_matrix_16x16x16 && sg == 32 && eng.ps.pipelines[.Gemm_C6B_Q4_Coop] != 0
	if use_coop {
		vk.CmdBindPipeline(cmd, .COMPUTE, eng.ps.pipelines[.Gemm_C6B_Q4_Coop])
		vk.CmdPushConstants(cmd, eng.ps.layout, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
		vk.CmdDispatch(cmd, (sl.out_dim + 63) / 64, (m_rows + 15) / 16, 1)
	} else {
		n_sg := max(u32(128) / max(sg, 1), 1)
		vk.CmdBindPipeline(cmd, .COMPUTE, eng.ps.pipelines[.Gemm_C6B_Q4_SIMT])
		vk.CmdPushConstants(cmd, eng.ps.layout, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
		vk.CmdDispatch(cmd, (sl.out_dim + n_sg - 1) / n_sg, m_rows, 1)
	}
}

@(private = "file")
read_ts_ms :: proc(ctx: ^Vk_Context, s0, s1: u32) -> f64 {
	if ctx.query_pool == 0 || s0 >= ctx.query_cap || s1 >= ctx.query_cap do return 0
	t0, t1: u64
	if vk.GetQueryPoolResults(ctx.device, ctx.query_pool, s0, 1, size_of(t0), &t0, 8, {.WAIT, ._64}) != .SUCCESS do return 0
	if vk.GetQueryPoolResults(ctx.device, ctx.query_pool, s1, 1, size_of(t1), &t1, 8, {.WAIT, ._64}) != .SUCCESS do return 0
	if t1 < t0 do return 0
	return f64(t1 - t0) * f64(ctx.caps.timestamp_period_ns) * 1e-6
}

// Runs a pre-tokenized packed varlen batch in ONE command buffer submit (0 warm host allocs!).
nli_score_token_batch :: proc(
	eng: ^Nli_Engine,
	token_ids: []i32,
	cu_seqlens: []u32, // len == batch_size + 1
	scores_out: []Nli_Scores,
	logits_out: []f32 = nil,
	timing_out: ^Nli_Timing = nil,
) -> Nli_Error {
	b := len(cu_seqlens) - 1
	t_tot := len(token_ids)
	if b <= 0 || b > eng.max_pairs || t_tot <= 0 || t_tot > eng.max_tokens || len(scores_out) < b {
		return .Invalid_Arg
	}
	t_wall0 := time.tick_now()

	// Gather active VOCAB_Q8 rows strictly off-VRAM into pre-mapped host upload buffer
	q8_dst := (cast([^]i8)&eng.in_host.mapped[eng.h_off_q8_rows])[:t_tot * NLI_HIDDEN_SIZE]
	sc_dst := (cast([^]u16)&eng.in_host.mapped[eng.h_off_q8_sc])[:t_tot]
	cu_dst := (cast([^]u32)&eng.in_host.mapped[eng.h_off_cu])[:b + 1]
	sq_dst := (cast([^]u32)&eng.in_host.mapped[eng.h_off_seq])[:t_tot]
	ps_dst := (cast([^]u32)&eng.in_host.mapped[eng.h_off_pos])[:t_tot]

	v_i8 := eng.crystal.vocab_q8_i8
	v_sc := eng.crystal.vocab_q8_sc
	v_cnt := len(v_sc)
	for seq in 0 ..< b {
		s0 := int(cu_seqlens[seq])
		s1 := int(cu_seqlens[seq + 1])
		cu_dst[seq] = u32(s0)
		for t in s0 ..< s1 {
			tid := int(token_ids[t])
			if tid < 0 || tid >= v_cnt do return .Invalid_Arg
			runtime.mem_copy(&q8_dst[t * NLI_HIDDEN_SIZE], &v_i8[tid * NLI_HIDDEN_SIZE], NLI_HIDDEN_SIZE)
			sc_dst[t] = v_sc[tid]
			sq_dst[t] = u32(seq)
			ps_dst[t] = u32(t - s0)
		}
	}
	cu_dst[b] = u32(t_tot)
	t_h2d := time.duration_milliseconds(time.tick_since(t_wall0))

	ctx := eng.ctx
	cmd := ctx.cmd_buf
	_ = vk.ResetCommandBuffer(cmd, {})
	bi := vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}}
	if vk.BeginCommandBuffer(cmd, &bi) != .SUCCESS do return .Vulkan_Submit

	if ctx.query_pool != 0 {
		vk.CmdResetQueryPool(cmd, ctx.query_pool, 0, 8)
		vk.CmdWriteTimestamp(cmd, {.BOTTOM_OF_PIPE}, ctx.query_pool, 0)
	}

	// Upload active batch metadata & gathered Q8_Row token embeddings
	copies := [5]vk.BufferCopy{
		{srcOffset = vk.DeviceSize(eng.h_off_q8_rows), dstOffset = vk.DeviceSize(eng.buf_q8_rows - eng.act_buf.addr), size = vk.DeviceSize(t_tot * NLI_HIDDEN_SIZE)},
		{srcOffset = vk.DeviceSize(eng.h_off_q8_sc),   dstOffset = vk.DeviceSize(eng.buf_q8_scales - eng.act_buf.addr), size = vk.DeviceSize(t_tot * 2)},
		{srcOffset = vk.DeviceSize(eng.h_off_cu),      dstOffset = vk.DeviceSize(eng.buf_cu - eng.act_buf.addr), size = vk.DeviceSize((b + 1) * 4)},
		{srcOffset = vk.DeviceSize(eng.h_off_seq),     dstOffset = vk.DeviceSize(eng.buf_seq_of_tok - eng.act_buf.addr), size = vk.DeviceSize(t_tot * 4)},
		{srcOffset = vk.DeviceSize(eng.h_off_pos),     dstOffset = vk.DeviceSize(eng.buf_pos_ids - eng.act_buf.addr), size = vk.DeviceSize(t_tot * 4)},
	}
	vk.CmdCopyBuffer(cmd, eng.in_host.handle, eng.act_buf.handle, 5, &copies[0])
	vk_barrier_compute(cmd)

	// Layer 0 entry: Q8_Row dequant + Pre-RMSNorm + SignedBlockHadamard(256)
	pc_em := PC_Embed_RMSNorm_FWHT{
		q8_rows_addr = eng.buf_q8_rows, q8_scales_addr = eng.buf_q8_scales,
		norm_w_addr = eng.in_norm_addr[0], signs_addr = eng.signs_768_addr,
		x_out_addr = eng.buf_x, h_rot_addr = eng.buf_h,
		t_tokens = u32(t_tot), dim = NLI_HIDDEN_SIZE, eps = NLI_RMS_EPS,
	}
	vk.CmdBindPipeline(cmd, .COMPUTE, eng.ps.pipelines[.Embed_RMSNorm_FWHT])
	vk.CmdPushConstants(cmd, eng.ps.layout, {.COMPUTE}, 0, u32(size_of(pc_em)), &pc_em)
	vk.CmdDispatch(cmd, u32(t_tot), 1, 1)
	vk_barrier_compute(cmd)
	if ctx.query_pool != 0 do vk.CmdWriteTimestamp(cmd, {.BOTTOM_OF_PIPE}, ctx.query_pool, 1)

	attn_scale := 1.0 / math.sqrt(f32(NLI_HEAD_DIM))
	gmask := eng.crystal.hdr.global_layer_mask
	for l in 0 ..< NLI_NUM_LAYERS {
		if l > 0 {
			pc_sn := PC_Skip_RMSNorm_FWHT{
				x_addr = eng.buf_x, add_addr = eng.buf_ao,
				norm_w_addr = eng.in_norm_addr[l], signs_addr = eng.signs_768_addr,
				h_rot_addr = eng.buf_h, t_tokens = u32(t_tot), dim = NLI_HIDDEN_SIZE, eps = NLI_RMS_EPS,
			}
			vk.CmdBindPipeline(cmd, .COMPUTE, eng.ps.pipelines[.Skip_RMSNorm_FWHT])
			vk.CmdPushConstants(cmd, eng.ps.layout, {.COMPUTE}, 0, u32(size_of(pc_sn)), &pc_sn)
			vk.CmdDispatch(cmd, u32(t_tot), 1, 1)
			vk_barrier_compute(cmd)
		}

		// QKV
		emit_gemm(cmd, eng, eng.slabs[l][0], eng.buf_h, eng.buf_qkv, u32(t_tot))
		vk_barrier_compute(cmd)

		// Dual RoPE (local theta=10K vs global theta=2.56M)
		is_glob := ((gmask >> u32(l)) & 1) != 0
		pc_rp := PC_RoPE_Dual{
			qkv_addr = eng.buf_qkv,
			cos_addr = is_glob ? eng.cos_global_addr : eng.cos_local_addr,
			sin_addr = is_glob ? eng.sin_global_addr : eng.sin_local_addr,
			pos_ids_addr = eng.buf_pos_ids,
			t_tokens = u32(t_tot), n_heads = NLI_NUM_HEADS, head_dim = NLI_HEAD_DIM,
		}
		vk.CmdBindPipeline(cmd, .COMPUTE, eng.ps.pipelines[.RoPE_Dual])
		vk.CmdPushConstants(cmd, eng.ps.layout, {.COMPUTE}, 0, u32(size_of(pc_rp)), &pc_rp)
		vk.CmdDispatch(cmd, NLI_NUM_HEADS * 2, u32(t_tot), 1)
		vk_barrier_compute(cmd)

		// Varlen bidirectional FlashAttention (exact |q-k| <= 128 on local layers, full on global)
		pc_at := PC_Varlen_Attn{
			qkv_addr = eng.buf_qkv, out_addr = eng.buf_ao,
			cu_seqlens_addr = eng.buf_cu, seq_of_tok_addr = eng.buf_seq_of_tok,
			t_tokens = u32(t_tot), n_heads = NLI_NUM_HEADS, head_dim = NLI_HEAD_DIM,
			sliding_window = is_glob ? 0 : NLI_SLIDING_WINDOW, scale = attn_scale,
		}
		vk.CmdBindPipeline(cmd, .COMPUTE, eng.ps.pipelines[.Varlen_Attn])
		vk.CmdPushConstants(cmd, eng.ps.layout, {.COMPUTE}, 0, u32(size_of(pc_at)), &pc_at)
		vk.CmdDispatch(cmd, NLI_NUM_HEADS, u32(t_tot), 1)
		vk_barrier_compute(cmd)

		// SignedBlockHadamard(256) on attn_out -> O projection
		pc_fw := PC_FWHT_256{in_addr = eng.buf_ao, signs_addr = eng.signs_768_addr, out_addr = eng.buf_h, t_tokens = u32(t_tot), dim = NLI_HIDDEN_SIZE}
		vk.CmdBindPipeline(cmd, .COMPUTE, eng.ps.pipelines[.FWHT_256])
		vk.CmdPushConstants(cmd, eng.ps.layout, {.COMPUTE}, 0, u32(size_of(pc_fw)), &pc_fw)
		vk.CmdDispatch(cmd, NLI_HIDDEN_SIZE / 256, u32(t_tot), 1)
		vk_barrier_compute(cmd)

		emit_gemm(cmd, eng, eng.slabs[l][1], eng.buf_h, eng.buf_ao, u32(t_tot))
		vk_barrier_compute(cmd)

		// Skip + post_attention_layernorm + FWHT -> Gate_Up
		pc_pn := PC_Skip_RMSNorm_FWHT{
			x_addr = eng.buf_x, add_addr = eng.buf_ao,
			norm_w_addr = eng.post_norm_addr[l], signs_addr = eng.signs_768_addr,
			h_rot_addr = eng.buf_h, t_tokens = u32(t_tot), dim = NLI_HIDDEN_SIZE, eps = NLI_RMS_EPS,
		}
		vk.CmdBindPipeline(cmd, .COMPUTE, eng.ps.pipelines[.Skip_RMSNorm_FWHT])
		vk.CmdPushConstants(cmd, eng.ps.layout, {.COMPUTE}, 0, u32(size_of(pc_pn)), &pc_pn)
		vk.CmdDispatch(cmd, u32(t_tot), 1, 1)
		vk_barrier_compute(cmd)

		emit_gemm(cmd, eng, eng.slabs[l][2], eng.buf_h, eng.buf_gu, u32(t_tot))
		vk_barrier_compute(cmd)

		// Fused SwiGLU + SignedBlockHadamard(256) (signs_1024) -> Down
		pc_sw := PC_Fused_SwiGLU_FWHT{
			gate_up_addr = eng.buf_gu, signs_addr = eng.signs_1024_addr, out_addr = eng.buf_act,
			t_tokens = u32(t_tot), f_dim = NLI_INTER_SIZE,
		}
		vk.CmdBindPipeline(cmd, .COMPUTE, eng.ps.pipelines[.Fused_SwiGLU_FWHT])
		vk.CmdPushConstants(cmd, eng.ps.layout, {.COMPUTE}, 0, u32(size_of(pc_sw)), &pc_sw)
		vk.CmdDispatch(cmd, NLI_INTER_SIZE / 256, u32(t_tot), 1)
		vk_barrier_compute(cmd)

		emit_gemm(cmd, eng, eng.slabs[l][3], eng.buf_act, eng.buf_ao, u32(t_tot))
		vk_barrier_compute(cmd)
	}

	// Final residual add into buf_x (reuses Skip_RMSNorm_FWHT updating buf_x in-place)
	pc_fa := PC_Skip_RMSNorm_FWHT{
		x_addr = eng.buf_x, add_addr = eng.buf_ao,
		norm_w_addr = eng.final_norm_addr, signs_addr = eng.signs_768_addr,
		h_rot_addr = eng.buf_h, t_tokens = u32(t_tot), dim = NLI_HIDDEN_SIZE, eps = NLI_RMS_EPS,
	}
	vk.CmdBindPipeline(cmd, .COMPUTE, eng.ps.pipelines[.Skip_RMSNorm_FWHT])
	vk.CmdPushConstants(cmd, eng.ps.layout, {.COMPUTE}, 0, u32(size_of(pc_fa)), &pc_fa)
	vk.CmdDispatch(cmd, u32(t_tot), 1, 1)
	vk_barrier_compute(cmd)
	if ctx.query_pool != 0 do vk.CmdWriteTimestamp(cmd, {.BOTTOM_OF_PIPE}, ctx.query_pool, 2)

	// Token-0 pooling + final RMSNorm + FP16 classifier head + canonical softmax
	pc_hd := PC_Nli_Head{
		x_addr = eng.buf_x, cu_seqlens_addr = eng.buf_cu,
		norm_w_addr = eng.final_norm_addr, cls_w_addr = eng.cls_w_addr, cls_b_addr = eng.cls_b_addr,
		logits_out_addr = eng.buf_logits, probs_out_addr = eng.buf_probs,
		batch_size = u32(b), dim = NLI_HIDDEN_SIZE, eps = NLI_RMS_EPS, label_map = eng.crystal.hdr.label_map_packed,
	}
	vk.CmdBindPipeline(cmd, .COMPUTE, eng.ps.pipelines[.Nli_Head])
	vk.CmdPushConstants(cmd, eng.ps.layout, {.COMPUTE}, 0, u32(size_of(pc_hd)), &pc_hd)
	vk.CmdDispatch(cmd, u32(b), 1, 1)
	vk_barrier_compute(cmd)

	outs := [2]vk.BufferCopy{
		{srcOffset = vk.DeviceSize(eng.buf_logits - eng.act_buf.addr), dstOffset = vk.DeviceSize(eng.o_off_logits), size = vk.DeviceSize(b * 3 * 4)},
		{srcOffset = vk.DeviceSize(eng.buf_probs - eng.act_buf.addr),  dstOffset = vk.DeviceSize(eng.o_off_probs),  size = vk.DeviceSize(b * 3 * 4)},
	}
	vk.CmdCopyBuffer(cmd, eng.act_buf.handle, eng.out_host.handle, 2, &outs[0])
	if ctx.query_pool != 0 do vk.CmdWriteTimestamp(cmd, {.BOTTOM_OF_PIPE}, ctx.query_pool, 3)

	if vk.EndCommandBuffer(cmd) != .SUCCESS do return .Vulkan_Submit
	if err := vk_submit_and_wait(ctx, cmd); err != .None do return err

	pr_src := (cast([^]f32)&eng.out_host.mapped[eng.o_off_probs])[:b * 3]
	for i in 0 ..< b {
		scores_out[i] = Nli_Scores{
			entailment    = pr_src[i * 3 + 0],
			neutral       = pr_src[i * 3 + 1],
			contradiction = pr_src[i * 3 + 2],
		}
	}
	if len(logits_out) >= b * 3 {
		lg_src := (cast([^]f32)&eng.out_host.mapped[eng.o_off_logits])[:b * 3]
		copy(logits_out[:b * 3], lg_src)
	}
	if timing_out != nil {
		emb := read_ts_ms(ctx, 0, 1)
		trk := read_ts_ms(ctx, 1, 2)
		hd  := read_ts_ms(ctx, 2, 3)
		tot := read_ts_ms(ctx, 0, 3)
		timing_out^ = Nli_Timing{
			h2d_ms           = t_h2d,
			embed_norm_ms    = emb,
			trunk_gpu_ms     = trk,
			head_gpu_ms      = hd,
			total_gpu_ms     = tot,
			total_wall_ms    = time.duration_milliseconds(time.tick_since(t_wall0)),
			tokens_processed = t_tot,
		}
	}
	return .None
}

// High-level unpadded varlen batch scoring from UTF-8 (premise, hypothesis) pairs.
// Zero warm heap allocations once tok_ids_tmp / batch_ids capacities are warmed!
nli_score_pairs :: proc(
	eng: ^Nli_Engine,
	pairs: []Nli_Pair,
	scores_out: []Nli_Scores,
	logits_out: []f32 = nil,
	timing_out: ^Nli_Timing = nil,
) -> Nli_Error {
	b := len(pairs)
	if b <= 0 || b > eng.max_pairs || len(scores_out) < b do return .Invalid_Arg
	clear(&eng.batch_ids)
	eng.cu_tmp[0] = 0
	for p, i in pairs {
		nli_encode_pair(&eng.tok, p.premise, p.hypothesis, &eng.tok_scr, &eng.tok_ids_tmp, NLI_MAX_POSITIONS)
		if len(eng.batch_ids) + len(eng.tok_ids_tmp) > eng.max_tokens do return .Invalid_Arg
		append(&eng.batch_ids, ..eng.tok_ids_tmp[:])
		eng.cu_tmp[i + 1] = u32(len(eng.batch_ids))
	}
	return nli_score_token_batch(eng, eng.batch_ids[:], eng.cu_tmp[:b + 1], scores_out, logits_out, timing_out)
}
