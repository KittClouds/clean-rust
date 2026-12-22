package bionic_llm

import "core:math"
import vk "vendor:vulkan"

// Unified Vulkan 1.3 decoder engine (Llama-3, Qwen2, Qwen3 with QK-Norm, MiniCPM5, Mistral).
// One command buffer per token decode using BDA push constants and Synchronization2 barriers.
// Preallocates all activation/KV/readback buffers once at init: 0 warm host allocations per token.

Engine :: struct {
	ctx:         ^Vk_Context,
	pipes:       Pipeline_Set,
	model:       ^Gguf_Model,
	max_seq:     u32,
	pos:         u32,

	// Activation & KV buffers (DEVICE_LOCAL, BDA)
	act_buf:     Vk_Buffer,
	k_cache:     Vk_Buffer,
	v_cache:     Vk_Buffer,
	// Host-visible 4-byte readback for greedy argmax token ID
	tok_readback: Vk_Buffer,

	// Sub-offsets (BDA) inside act_buf
	x_addr:      u64, // [dim] f32
	xb_addr:     u64, // [max(dim, ffn_dim)] f32
	xb2_addr:    u64, // [max(dim, ffn_dim)] f32
	q_addr:      u64, // [n_heads * head_dim] f32
	k_addr:      u64, // [n_kv_heads * head_dim] f32
	v_addr:      u64, // [n_kv_heads * head_dim] f32
	att_addr:    u64, // [n_heads * head_dim] f32
	gate_addr:   u64, // [ffn_dim] f32
	up_addr:     u64, // [ffn_dim] f32
	xq_addr:     u64, // [max(dim, ffn_dim)/32 * 36] Q8_1
	logits_addr: u64, // [vocab_size] f32
	next_tok_addr: u64, // [1] i32
	kv_layer_stride: u64,
}

engine_init :: proc(ctx: ^Vk_Context, pipes: Pipeline_Set, m: ^Gguf_Model, max_seq: u32 = 2048) -> (e: Engine, err: Llm_Error) {
	if !m.uploaded do return {}, .Bad_Gguf
	e.ctx = ctx
	e.pipes = pipes
	e.model = m
	e.max_seq = max_seq
	cfg := &m.config

	q_dim := u64(cfg.n_heads) * u64(cfg.head_dim)
	kv_dim := u64(cfg.n_kv_heads) * u64(cfg.head_dim)
	max_d := max(u64(cfg.dim), u64(cfg.ffn_dim))

	off := u64(0)
	alloc_sub :: proc(off: ^u64, bytes: u64) -> u64 {
		at := align_up(off^, 256)
		off^ = at + bytes
		return at
	}

	x_off       := alloc_sub(&off, u64(cfg.dim) * 4)
	xb_off      := alloc_sub(&off, max_d * 4)
	xb2_off     := alloc_sub(&off, max_d * 4)
	q_off       := alloc_sub(&off, q_dim * 4)
	k_off       := alloc_sub(&off, kv_dim * 4)
	v_off       := alloc_sub(&off, kv_dim * 4)
	att_off     := alloc_sub(&off, q_dim * 4)
	gate_off    := alloc_sub(&off, u64(cfg.ffn_dim) * 4)
	up_off      := alloc_sub(&off, u64(cfg.ffn_dim) * 4)
	xq_off      := alloc_sub(&off, (max_d / 32) * 36)
	logits_off  := alloc_sub(&off, u64(cfg.vocab_size) * 4)
	next_off    := alloc_sub(&off, 16)

	act_buf, aerr := vk_buffer_create(ctx, off, {.STORAGE_BUFFER, .TRANSFER_SRC, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
	if aerr != .None do return {}, aerr
	e.act_buf = act_buf
	defer if err != .None do engine_destroy(&e)

	e.kv_layer_stride = u64(max_seq) * kv_dim * 4
	kv_total := e.kv_layer_stride * u64(cfg.n_layers)
	k_cache, kerr := vk_buffer_create(ctx, kv_total, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
	if kerr != .None do return {}, kerr
	e.k_cache = k_cache
	v_cache, verr := vk_buffer_create(ctx, kv_total, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
	if verr != .None do return {}, verr
	e.v_cache = v_cache

	rb, rerr := vk_buffer_create(ctx, 256, {.TRANSFER_DST}, {.HOST_VISIBLE, .HOST_COHERENT}, false)
	if rerr != .None do return {}, rerr
	mapped: rawptr
	if vk.MapMemory(ctx.device, rb.memory, 0, 256, {}, &mapped) != .SUCCESS {
		vk_buffer_destroy(ctx, &rb)
		return {}, .Vulkan_Alloc
	}
	rb.mapped = cast([^]u8)mapped
	e.tok_readback = rb

	base := e.act_buf.addr
	e.x_addr        = base + x_off
	e.xb_addr       = base + xb_off
	e.xb2_addr      = base + xb2_off
	e.q_addr        = base + q_off
	e.k_addr        = base + k_off
	e.v_addr        = base + v_off
	e.att_addr      = base + att_off
	e.gate_addr     = base + gate_off
	e.up_addr       = base + up_off
	e.xq_addr       = base + xq_off
	e.logits_addr   = base + logits_off
	e.next_tok_addr = base + next_off
	return e, .None
}

engine_destroy :: proc(e: ^Engine) {
	if e.ctx != nil && e.ctx.device != nil {
		_ = vk.DeviceWaitIdle(e.ctx.device)
		vk_buffer_destroy(e.ctx, &e.tok_readback)
		vk_buffer_destroy(e.ctx, &e.v_cache)
		vk_buffer_destroy(e.ctx, &e.k_cache)
		vk_buffer_destroy(e.ctx, &e.act_buf)
	}
	e^ = {}
}

engine_reset_kv :: proc(e: ^Engine) {
	e.pos = 0
}

@(private = "file")
dispatch_matvec :: #force_inline proc(cmd: vk.CommandBuffer, ps: ^Pipeline_Set, w: Tensor_Ref, x_f32_or_q8_1: u64, out_addr: u64, sg_size: u32, add_out := false) -> bool {
	kind: Shader_Kind
	#partial switch w.qtype {
	case .F32:  kind = .MatVec_F32
	case .F16:  kind = .MatVec_F16
	case .Q8_0: kind = .MatVec_Q8_0
	case .Q4_0: kind = .MatVec_Q4_0
	case .Q4_K: kind = .MatVec_Q4_K
	case .Q6_K: kind = .MatVec_Q6_K
	case:       return false
	}
	cols := u32(w.dims[0])
	rows := u32(w.dims[1])
	rows_per_wg := max(u32(128) / max(sg_size, 1), 1)
	groups := (rows + rows_per_wg - 1) / rows_per_wg
	pc := PC_MatVec{
		w_addr   = w.gpu_addr,
		x_addr   = x_f32_or_q8_1,
		out_addr = out_addr,
		cols     = cols,
		rows     = rows,
		add_out  = add_out ? 1 : 0,
	}
	vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[kind])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
	vk.CmdDispatch(cmd, groups, 1, 1)
	return true
}

@(private = "file")
emit_rmsnorm_q8_1 :: #force_inline proc(cmd: vk.CommandBuffer, ps: ^Pipeline_Set, x_addr, w_addr, out_f32_addr, out_q8_addr: u64, n: u32, eps: f32) {
	pc := PC_RMSNorm_Q8_1{x_addr = x_addr, w_addr = w_addr, out_f32_addr = out_f32_addr, out_q8_addr = out_q8_addr, n = n, eps = eps}
	vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.RMSNorm_Q8_1])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
	vk.CmdDispatch(cmd, 1, 1, 1)
}

@(private = "file")
is_quant_q8_1_type :: #force_inline proc "contextless" (t: Ggml_Type) -> bool {
	return t == .Q8_0 || t == .Q4_0 || t == .Q4_K || t == .Q6_K
}

@(private = "file")
emit_quant_q8_1 :: #force_inline proc(cmd: vk.CommandBuffer, ps: ^Pipeline_Set, x_addr, out_addr: u64, n: u32) {
	pc := PC_Quant_Q8_1{x_addr = x_addr, out_addr = out_addr, n = n}
	vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.Quant_Q8_1])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
	n_blks := n >> 5
	vk.CmdDispatch(cmd, (n_blks + 3) / 4, 1, 1)
}

@(private = "file")
stamp_ts :: #force_inline proc(ctx: ^Vk_Context, cmd: vk.CommandBuffer, idx: u32, prof: ^Decode_Profile) {
	if prof != nil && ctx.query_pool != 0 && idx < ctx.query_cap {
		vk.CmdWriteTimestamp(cmd, {.BOTTOM_OF_PIPE}, ctx.query_pool, idx)
	}
}

// Runs one full forward token step in a single Vulkan command buffer submission.
// Zero host heap allocations. If `prof != nil`, records per-stage hardware GPU timestamps.
engine_step_token :: proc(e: ^Engine, token_id: i32, prof: ^Decode_Profile = nil) -> (next_tok: i32, err: Llm_Error) {
	if e.pos >= e.max_seq do return -1, .Context_Full
	ctx := e.ctx
	cfg := &e.model.config
	ps := &e.pipes
	cmd := ctx.cmd_buf

	_ = vk.ResetCommandBuffer(cmd, {})
	bi := vk.CommandBufferBeginInfo{
		sType = .COMMAND_BUFFER_BEGIN_INFO,
		flags = {.ONE_TIME_SUBMIT},
	}
	if vk.BeginCommandBuffer(cmd, &bi) != .SUCCESS do return -1, .Vulkan_Submit

	q_idx := u32(0)
	// Store query slot pairs per layer only up to query_cap
	TS_MAX_LAYERS :: 64
	track_prof := prof != nil && ctx.query_pool != 0
	if track_prof {
		vk.CmdResetQueryPool(cmd, ctx.query_pool, 0, ctx.query_cap)
		vk.CmdWriteTimestamp(cmd, {.TOP_OF_PIPE}, ctx.query_pool, 0)
		q_idx = 1
	}

	// 1. Token embedding lookup
	pc_emb := PC_Embed{
		table_addr = e.model.tok_embd.gpu_addr,
		out_addr   = e.x_addr,
		token_addr = 0,
		token_id   = u32(token_id),
		dim        = cfg.dim,
		qtype      = u32(e.model.tok_embd.qtype),
	}
	vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.Embed])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_emb)), &pc_emb)
	vk.CmdDispatch(cmd, (cfg.dim + 255) / 256, 1, 1)
	vk_barrier_compute(cmd)

	ts_after_emb := q_idx
	if track_prof { stamp_ts(ctx, cmd, q_idx, prof); q_idx += 1 }

	// 2. Transformer layers (recorded straight into the same command buffer)
	q_dim := cfg.n_heads * cfg.head_dim
	sg := ctx.caps.subgroup_size
	attn_scale := 1.0 / math.sqrt(f32(cfg.head_dim))

	// When profiling all 42 layers with 512 timestamps, use 11 timestamps/layer -> 462 <= 512!
	// Layout: t0=start, t1=after_embed, per layer (10 stamps each = 420):
	//   [0]=attn_norm, [1]=qkv, [2]=qknorm, [3]=rope, [4]=attn, [5]=oproj_add, [6]=ffn_norm, [7]=ffn_gu_swi, [8]=ffn_down_add
	//   Wait: 9 stamps/layer * 42 = 378 + 5 = 383 <= 512! Fits effortlessly!
	layer_ts: [TS_MAX_LAYERS][9]u32
	n_prof_layers := min(int(cfg.n_layers), TS_MAX_LAYERS)

	for li in 0 ..< int(cfg.n_layers) {
		lw := e.model.layers[li]
		kc_layer := e.k_cache.addr + u64(li) * e.kv_layer_stride
		vc_layer := e.v_cache.addr + u64(li) * e.kv_layer_stride
		lp := track_prof && li < n_prof_layers && (q_idx + 9 < ctx.query_cap)

		// Attention RMSNorm (fused with Q8_1 quant when QKV uses dp4a)
		qkv_all_q8 := is_quant_q8_1_type(lw.attn_q.qtype) && is_quant_q8_1_type(lw.attn_k.qtype) && is_quant_q8_1_type(lw.attn_v.qtype)
		qkv_any_q8 := is_quant_q8_1_type(lw.attn_q.qtype) || is_quant_q8_1_type(lw.attn_k.qtype) || is_quant_q8_1_type(lw.attn_v.qtype)
		if qkv_any_q8 {
			emit_rmsnorm_q8_1(cmd, ps, e.x_addr, lw.attn_norm.gpu_addr, qkv_all_q8 ? 0 : e.xb_addr, e.xq_addr, cfg.dim, cfg.rms_eps)
		} else {
			pc_rn := PC_RMSNorm{x_addr = e.x_addr, w_addr = lw.attn_norm.gpu_addr, out_addr = e.xb_addr, n = cfg.dim, num_vecs = 1, eps = cfg.rms_eps}
			vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.RMSNorm])
			vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_rn)), &pc_rn)
			vk.CmdDispatch(cmd, 1, 1, 1)
		}
		vk_barrier_compute(cmd)
		if lp { layer_ts[li][0] = q_idx; stamp_ts(ctx, cmd, q_idx, prof); q_idx += 1 }

		// Q, K, V projections in parallel (no barrier needed between independent writes)
		qx_in := is_quant_q8_1_type(lw.attn_q.qtype) ? e.xq_addr : e.xb_addr
		kx_in := is_quant_q8_1_type(lw.attn_k.qtype) ? e.xq_addr : e.xb_addr
		vx_in := is_quant_q8_1_type(lw.attn_v.qtype) ? e.xq_addr : e.xb_addr
		if !dispatch_matvec(cmd, ps, lw.attn_q, qx_in, e.q_addr, sg) do return -1, .Unsupported_Quant
		if !dispatch_matvec(cmd, ps, lw.attn_k, kx_in, e.k_addr, sg) do return -1, .Unsupported_Quant
		if !dispatch_matvec(cmd, ps, lw.attn_v, vx_in, e.v_addr, sg) do return -1, .Unsupported_Quant
		vk_barrier_compute(cmd)
		if lp { layer_ts[li][1] = q_idx; stamp_ts(ctx, cmd, q_idx, prof); q_idx += 1 }

		// Optional QK-Norm (Qwen3)
		if lw.has_qk_norm {
			pc_qn := PC_RMSNorm{x_addr = e.q_addr, w_addr = lw.attn_q_norm.gpu_addr, out_addr = e.q_addr, n = cfg.head_dim, num_vecs = cfg.n_heads, eps = cfg.rms_eps}
			vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.RMSNorm])
			vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_qn)), &pc_qn)
			vk.CmdDispatch(cmd, cfg.n_heads, 1, 1)

			pc_kn := PC_RMSNorm{x_addr = e.k_addr, w_addr = lw.attn_k_norm.gpu_addr, out_addr = e.k_addr, n = cfg.head_dim, num_vecs = cfg.n_kv_heads, eps = cfg.rms_eps}
			vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_kn)), &pc_kn)
			vk.CmdDispatch(cmd, cfg.n_kv_heads, 1, 1)
			vk_barrier_compute(cmd)
		}
		if lp { layer_ts[li][2] = q_idx; stamp_ts(ctx, cmd, q_idx, prof); q_idx += 1 }

		// RoPE + KV Cache append
		pc_rope := PC_RoPE_KV{
			q_addr       = e.q_addr,
			k_addr       = e.k_addr,
			v_addr       = e.v_addr,
			k_cache_addr = kc_layer,
			v_cache_addr = vc_layer,
			n_heads      = cfg.n_heads,
			n_kv_heads   = cfg.n_kv_heads,
			head_dim     = cfg.head_dim,
			rope_dim     = cfg.rope_dim,
			pos          = e.pos,
			mode         = u32(cfg.rope_mode),
			freq_base    = cfg.rope_freq_base,
			freq_scale   = cfg.rope_freq_scale,
		}
		vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.RoPE_KV])
		vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_rope)), &pc_rope)
		vk.CmdDispatch(cmd, cfg.n_heads + cfg.n_kv_heads, 1, 1)
		vk_barrier_compute(cmd)
		if lp { layer_ts[li][3] = q_idx; stamp_ts(ctx, cmd, q_idx, prof); q_idx += 1 }

		// Flash-Decode GQA attention -> att
		pc_att := PC_Flash_Decode{
			q_addr       = e.q_addr,
			k_cache_addr = kc_layer,
			v_cache_addr = vc_layer,
			out_addr     = e.att_addr,
			n_heads      = cfg.n_heads,
			n_kv_heads   = cfg.n_kv_heads,
			head_dim     = cfg.head_dim,
			seq_len      = e.pos + 1,
			scale        = attn_scale,
		}
		vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.Flash_Decode])
		vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_att)), &pc_att)
		vk.CmdDispatch(cmd, cfg.n_heads, 1, 1)
		vk_barrier_compute(cmd)
		if lp { layer_ts[li][4] = q_idx; stamp_ts(ctx, cmd, q_idx, prof); q_idx += 1 }

		// O-Proj (fused residual x += o_proj(att) for Q8_0)
		ox_in := e.att_addr
		if is_quant_q8_1_type(lw.attn_output.qtype) {
			emit_quant_q8_1(cmd, ps, e.att_addr, e.xq_addr, q_dim)
			vk_barrier_compute(cmd)
			ox_in = e.xq_addr
		}
		if lw.attn_output.qtype == .Q8_0 {
			if !dispatch_matvec(cmd, ps, lw.attn_output, ox_in, e.x_addr, sg, true) do return -1, .Unsupported_Quant
		} else {
			if !dispatch_matvec(cmd, ps, lw.attn_output, ox_in, e.xb_addr, sg) do return -1, .Unsupported_Quant
			vk_barrier_compute(cmd)
			pc_add := PC_Elem_Add{out_addr = e.x_addr, a_addr = e.xb_addr, n = cfg.dim}
			vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.Elem_Add])
			vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_add)), &pc_add)
			vk.CmdDispatch(cmd, (cfg.dim + 255) / 256, 1, 1)
		}
		vk_barrier_compute(cmd)
		if lp { layer_ts[li][5] = q_idx; stamp_ts(ctx, cmd, q_idx, prof); q_idx += 1 }

		// FFN RMSNorm (fused with Q8_1 quant when Gate/Up use dp4a)
		gu_all_q8 := is_quant_q8_1_type(lw.ffn_gate.qtype) && is_quant_q8_1_type(lw.ffn_up.qtype)
		gu_any_q8 := is_quant_q8_1_type(lw.ffn_gate.qtype) || is_quant_q8_1_type(lw.ffn_up.qtype)
		if gu_any_q8 {
			emit_rmsnorm_q8_1(cmd, ps, e.x_addr, lw.ffn_norm.gpu_addr, gu_all_q8 ? 0 : e.xb_addr, e.xq_addr, cfg.dim, cfg.rms_eps)
		} else {
			pc_frn := PC_RMSNorm{x_addr = e.x_addr, w_addr = lw.ffn_norm.gpu_addr, out_addr = e.xb_addr, n = cfg.dim, num_vecs = 1, eps = cfg.rms_eps}
			vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.RMSNorm])
			vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_frn)), &pc_frn)
			vk.CmdDispatch(cmd, 1, 1, 1)
		}
		vk_barrier_compute(cmd)
		if lp { layer_ts[li][6] = q_idx; stamp_ts(ctx, cmd, q_idx, prof); q_idx += 1 }

		// Gate & Up projections in parallel -> SwiGLU -> xb2
		gx_in := is_quant_q8_1_type(lw.ffn_gate.qtype) ? e.xq_addr : e.xb_addr
		ux_in := is_quant_q8_1_type(lw.ffn_up.qtype) ? e.xq_addr : e.xb_addr
		if !dispatch_matvec(cmd, ps, lw.ffn_gate, gx_in, e.gate_addr, sg) do return -1, .Unsupported_Quant
		if !dispatch_matvec(cmd, ps, lw.ffn_up, ux_in, e.up_addr, sg) do return -1, .Unsupported_Quant
		vk_barrier_compute(cmd)

		pc_swi := PC_SwiGLU{gate_addr = e.gate_addr, up_addr = e.up_addr, out_addr = e.xb2_addr, n = cfg.ffn_dim}
		vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.SwiGLU])
		vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_swi)), &pc_swi)
		vk.CmdDispatch(cmd, (cfg.ffn_dim + 255) / 256, 1, 1)
		vk_barrier_compute(cmd)
		if lp { layer_ts[li][7] = q_idx; stamp_ts(ctx, cmd, q_idx, prof); q_idx += 1 }

		// Down projection (fused residual x += ffn_down(act) for Q8_0)
		dx_in := e.xb2_addr
		if is_quant_q8_1_type(lw.ffn_down.qtype) {
			emit_quant_q8_1(cmd, ps, e.xb2_addr, e.xq_addr, cfg.ffn_dim)
			vk_barrier_compute(cmd)
			dx_in = e.xq_addr
		}
		if lw.ffn_down.qtype == .Q8_0 {
			if !dispatch_matvec(cmd, ps, lw.ffn_down, dx_in, e.x_addr, sg, true) do return -1, .Unsupported_Quant
		} else {
			if !dispatch_matvec(cmd, ps, lw.ffn_down, dx_in, e.xb_addr, sg) do return -1, .Unsupported_Quant
			vk_barrier_compute(cmd)
			pc_add := PC_Elem_Add{out_addr = e.x_addr, a_addr = e.xb_addr, n = cfg.dim}
			vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.Elem_Add])
			vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_add)), &pc_add)
			vk.CmdDispatch(cmd, (cfg.dim + 255) / 256, 1, 1)
		}
		vk_barrier_compute(cmd)
		if lp { layer_ts[li][8] = q_idx; stamp_ts(ctx, cmd, q_idx, prof); q_idx += 1 }
	}

	// 3. Final RMSNorm (fused with Q8_1 quant when lm_head uses dp4a)
	lm_in := e.xb_addr
	if is_quant_q8_1_type(e.model.output_weight.qtype) {
		emit_rmsnorm_q8_1(cmd, ps, e.x_addr, e.model.output_norm.gpu_addr, 0, e.xq_addr, cfg.dim, cfg.rms_eps)
		lm_in = e.xq_addr
	} else {
		pc_fn := PC_RMSNorm{x_addr = e.x_addr, w_addr = e.model.output_norm.gpu_addr, out_addr = e.xb_addr, n = cfg.dim, num_vecs = 1, eps = cfg.rms_eps}
		vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.RMSNorm])
		vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_fn)), &pc_fn)
		vk.CmdDispatch(cmd, 1, 1, 1)
	}
	vk_barrier_compute(cmd)
	ts_final_norm := q_idx
	if track_prof { stamp_ts(ctx, cmd, q_idx, prof); q_idx += 1 }

	// 4. LM Head
	if !dispatch_matvec(cmd, ps, e.model.output_weight, lm_in, e.logits_addr, sg) do return -1, .Unsupported_Quant
	vk_barrier_compute(cmd)
	ts_lm_head := q_idx
	if track_prof { stamp_ts(ctx, cmd, q_idx, prof); q_idx += 1 }

	// 5. Argmax -> next_tok_addr
	pc_am := PC_Argmax{logits_addr = e.logits_addr, out_idx_addr = e.next_tok_addr, n = cfg.vocab_size}
	vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.Argmax])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_am)), &pc_am)
	vk.CmdDispatch(cmd, 1, 1, 1)

	ts_argmax := q_idx
	if track_prof { stamp_ts(ctx, cmd, q_idx, prof); q_idx += 1 }

	// Copy 4-byte token ID to host-visible readback buffer
	mb_xfer := vk.MemoryBarrier2{
		sType         = .MEMORY_BARRIER_2,
		srcStageMask  = {.COMPUTE_SHADER},
		srcAccessMask = {.SHADER_WRITE},
		dstStageMask  = {.COPY},
		dstAccessMask = {.TRANSFER_READ},
	}
	dep_xfer := vk.DependencyInfo{
		sType              = .DEPENDENCY_INFO,
		memoryBarrierCount = 1,
		pMemoryBarriers    = &mb_xfer,
	}
	vk.CmdPipelineBarrier2(cmd, &dep_xfer)
	reg := vk.BufferCopy{
		srcOffset = vk.DeviceSize(e.next_tok_addr - e.act_buf.addr),
		dstOffset = 0,
		size      = 4,
	}
	vk.CmdCopyBuffer(cmd, e.act_buf.handle, e.tok_readback.handle, 1, &reg)

	if vk.EndCommandBuffer(cmd) != .SUCCESS do return -1, .Vulkan_Submit
	if err = vk_submit_and_wait(ctx, cmd); err != .None do return -1, err

	next_tok = (cast(^i32)e.tok_readback.mapped)^
	e.pos += 1

	if track_prof && q_idx <= ctx.query_cap {
		ts_vals: [512]u64
		if vk.GetQueryPoolResults(ctx.device, ctx.query_pool, 0, q_idx, int(q_idx) * 8, &ts_vals[0], 8, {._64, .WAIT}) == .SUCCESS {
			to_ms := f64(ctx.caps.timestamp_period_ns) / 1e6
			prof^ = {}
			prof.stage_ms[.Embed] = f64(ts_vals[ts_after_emb] - ts_vals[0]) * to_ms
			prev := ts_after_emb
			for li in 0 ..< n_prof_layers {
				if layer_ts[li][0] == 0 do break
				prof.stage_ms[.Attn_Norm]          += f64(ts_vals[layer_ts[li][0]] - ts_vals[prev]) * to_ms
				prof.stage_ms[.QKV_Proj]           += f64(ts_vals[layer_ts[li][1]] - ts_vals[layer_ts[li][0]]) * to_ms
				prof.stage_ms[.QK_Norm]            += f64(ts_vals[layer_ts[li][2]] - ts_vals[layer_ts[li][1]]) * to_ms
				prof.stage_ms[.RoPE_KV]            += f64(ts_vals[layer_ts[li][3]] - ts_vals[layer_ts[li][2]]) * to_ms
				prof.stage_ms[.Attention]          += f64(ts_vals[layer_ts[li][4]] - ts_vals[layer_ts[li][3]]) * to_ms
				prof.stage_ms[.O_Proj_Add]         += f64(ts_vals[layer_ts[li][5]] - ts_vals[layer_ts[li][4]]) * to_ms
				prof.stage_ms[.FFN_Norm]           += f64(ts_vals[layer_ts[li][6]] - ts_vals[layer_ts[li][5]]) * to_ms
				prof.stage_ms[.FFN_Gate_Up_SwiGLU] += f64(ts_vals[layer_ts[li][7]] - ts_vals[layer_ts[li][6]]) * to_ms
				prof.stage_ms[.FFN_Down_Add]       += f64(ts_vals[layer_ts[li][8]] - ts_vals[layer_ts[li][7]]) * to_ms
				prev = layer_ts[li][8]
			}
			prof.stage_ms[.Final_Norm] = f64(ts_vals[ts_final_norm] - ts_vals[prev]) * to_ms
			prof.stage_ms[.LM_Head]    = f64(ts_vals[ts_lm_head] - ts_vals[ts_final_norm]) * to_ms
			prof.stage_ms[.Argmax]     = f64(ts_vals[ts_argmax] - ts_vals[ts_lm_head]) * to_ms
			prof.total_gpu_ms          = f64(ts_vals[ts_argmax] - ts_vals[0]) * to_ms
		}
	}
	return next_tok, .None
}

// Helper for reading current logits to CPU (oracle verification / tests).
engine_read_logits :: proc(e: ^Engine, dst: []f32) -> Llm_Error {
	n := min(len(dst), int(e.model.config.vocab_size))
	bytes := (cast([^]u8)raw_data(dst))[:n * 4]
	return vk_copy_from_device(e.ctx, e.act_buf.handle, e.logits_addr - e.act_buf.addr, bytes)
}
