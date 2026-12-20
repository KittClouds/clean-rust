package bionic_jina

import "core:fmt"
import "core:mem"
import "core:slice"
import "core:time"
import bq "../../bionic-quant/src"
import kcuda "../../kitsune-cuda/src"

JINA_PTX_BYTES :: #load("bionic_jina.ptx")

Jina_Kernels :: struct {
	embed_rmsnorm_fwht_f16:   kcuda.CUfunction,
	embed_rmsnorm_fwht_q8:    kcuda.CUfunction,
	skip_rmsnorm_fwht:        kcuda.CUfunction,
	fwht_256_inplace:         kcuda.CUfunction,
	fused_swiglu_fwht:        kcuda.CUfunction,
	gemm_c6b_q4_mma_sm:       kcuda.CUfunction,
	gemm_c6b_q4_mma_lg:       kcuda.CUfunction,
	rope_qk_inplace:          kcuda.CUfunction,
	varlen_flash_attn_v2:     kcuda.CUfunction,
	final_pool_mrl_l2norm:    kcuda.CUfunction,
	final_pool_mrl_and_tq4:   kcuda.CUfunction,
}

Gpu_Slab_Ptrs :: struct {
	w_frag:  kcuda.CUdeviceptr,
	scales:  kcuda.CUdeviceptr,
	out_dim: int,
	in_dim:  int,
}

Gpu_Layer_Ptrs :: struct {
	in_norm:   kcuda.CUdeviceptr,
	post_norm: kcuda.CUdeviceptr,
	slabs:     [4]Gpu_Slab_Ptrs,
}

Gpu_Graph_Key :: struct {
	t_exec:     int,
	batch_len:  int,
	target_dim: int,
	fuse_tq4:   bool,
}

Gpu_Engine :: struct {
	drv:            kcuda.Driver_Ctx,
	kern:           Jina_Kernels,
	allocator:      mem.Allocator,
	enable_graphs:  bool,
	max_tokens:     int,
	max_seqs:       int,
	vocab_format:   Vocab_Format,

	// Static model device buffers (tracked for clean evict/destroy)
	dev_allocs:     [dynamic]kcuda.CUdeviceptr,
	d_cos_cache:    kcuda.CUdeviceptr,
	d_sin_cache:    kcuda.CUdeviceptr,
	d_final_norm:   kcuda.CUdeviceptr,
	d_codebook_h:   kcuda.CUdeviceptr,
	d_signs_768:    kcuda.CUdeviceptr,
	d_signs_3072:   kcuda.CUdeviceptr,
	d_bq_signs_768: kcuda.CUdeviceptr,
	has_bq_signs:   bool,
	layers:         [NUM_LAYERS]Gpu_Layer_Ptrs,

	// Workspace device buffers + single shared arena overlay
	d_pos_ids:      kcuda.CUdeviceptr,
	d_seq_of_tok:   kcuda.CUdeviceptr,
	d_cu_seqlens:   kcuda.CUdeviceptr,
	d_emb_scales:   kcuda.CUdeviceptr, // [max_tokens] u16 for Q8_Row vocab
	d_residual:     kcuda.CUdeviceptr, // [max_tokens, 768] f16
	d_normed_rot:   kcuda.CUdeviceptr, // [max_tokens, 768] f16
	d_shared_arena: kcuda.CUdeviceptr, // overlaid: d_qkv (9M) + d_attn (3M), or d_gate_up (24M) + d_mlp_mid (12M), or d_emb_q8 (1.5M)
	d_qkv:          kcuda.CUdeviceptr, // offset 0 of arena (2048 * 2304 * 2 = 9 MiB)
	d_attn_out:     kcuda.CUdeviceptr, // offset 9 MiB of arena (2048 * 768 * 2 = 3 MiB)
	d_gate_up:      kcuda.CUdeviceptr, // offset 0 of arena (2048 * 6144 * 2 = 24 MiB)
	d_mlp_mid:      kcuda.CUdeviceptr, // offset 24 MiB of arena (2048 * 3072 * 2 = 12 MiB)
	d_emb_q8:       kcuda.CUdeviceptr, // offset 0 of arena (2048 * 768 = 1.5 MiB)
	d_out_f32:      kcuda.CUdeviceptr, // [max_seqs, 768] f32
	d_out_tq4:      kcuda.CUdeviceptr, // [max_seqs, 384] u8
	d_out_bq1:      kcuda.CUdeviceptr, // [max_seqs, 96] u8

	// Pinned host staging buffers (0 steady-state host allocs)
	pinned_allocs:  [dynamic]rawptr,
	h_pos_ids:      [^]i32,
	h_seq_of_tok:   [^]i32,
	h_cu_seqlens:   [^]i32,
	h_emb_f16:      [^]u16,
	h_emb_q8:       [^]i8,
	h_emb_scales:   [^]u16,
	h_out_f32:      [^]f32,
	h_out_tq4:      [^]u8,
	h_out_bq1:      [^]u8,

	// Captured CUDA Graphs
	graphs:         map[Gpu_Graph_Key]kcuda.CUgraphExec,

	// Lifecycle & telemetry
	telemetry:      Engine_Telemetry,
}

@(private)
load_jina_kernels :: proc(e: ^Gpu_Engine) -> bool {
	d := &e.drv
	ok := true
	ok &= kcuda.load_func(d, &e.kern.embed_rmsnorm_fwht_f16, "k_embed_rmsnorm_fwht_f16")
	ok &= kcuda.load_func(d, &e.kern.embed_rmsnorm_fwht_q8, "k_embed_rmsnorm_fwht_q8")
	ok &= kcuda.load_func(d, &e.kern.skip_rmsnorm_fwht, "k_skip_rmsnorm_fwht")
	ok &= kcuda.load_func(d, &e.kern.fwht_256_inplace, "k_fwht_256_inplace")
	ok &= kcuda.load_func(d, &e.kern.fused_swiglu_fwht, "k_fused_swiglu_fwht")
	ok &= kcuda.load_func(d, &e.kern.gemm_c6b_q4_mma_sm, "k_gemm_c6b_q4_mma_sm")
	ok &= kcuda.load_func(d, &e.kern.gemm_c6b_q4_mma_lg, "k_gemm_c6b_q4_mma_lg")
	ok &= kcuda.load_func(d, &e.kern.rope_qk_inplace, "k_rope_qk_inplace")
	ok &= kcuda.load_func(d, &e.kern.varlen_flash_attn_v2, "k_varlen_flash_attn_v2")
	ok &= kcuda.load_func(d, &e.kern.final_pool_mrl_l2norm, "k_final_pool_mrl_l2norm")
	ok &= kcuda.load_func(d, &e.kern.final_pool_mrl_and_tq4, "k_final_pool_mrl_and_tq4")
	return ok
}

@(private)
gpu_upload_crystal_weights :: proc(e: ^Gpu_Engine, c: ^Crystal) -> (bytes_uploaded: u64, ok: bool) {
	mapped: Mapped_Crystal_RO
	using_temp_map := false
	if len(c.dev_bytes) == 0 && len(c.cos_cache) == 0 {
		m, m_ok := map_crystal_readonly(c.source_path)
		if !m_ok do return 0, false
		if !crystal_bind_device_sections(c, m.bytes[c.dev_start:], c.dev_start) {
			unmap_crystal_readonly(&m)
			crystal_clear_device_views(c)
			return 0, false
		}
		mapped = m
		using_temp_map = true
	}
	defer if using_temp_map {
		crystal_clear_device_views(c)
		unmap_crystal_readonly(&mapped)
	}

	upload_track :: proc(e: ^Gpu_Engine, s: []$T) -> (kcuda.CUdeviceptr, u64, bool) {
		b := u64(len(s) * size_of(T))
		ptr, alloc_ok := kcuda.cu_alloc(&e.drv, b)
		if !alloc_ok do return 0, 0, false
		append(&e.dev_allocs, ptr)
		if b > 0 {
			if rc := e.drv.procs.cuMemcpyHtoDAsync_v2(ptr, raw_data(s), b, e.drv.stream); rc != kcuda.CUDA_SUCCESS {
				return 0, 0, false
			}
		}
		return ptr, b, true
	}

	total := u64(0)
	b: u64
	up_ok: bool

	e.d_cos_cache, b, up_ok = upload_track(e, c.cos_cache); if !up_ok do return 0, false; total += b
	e.d_sin_cache, b, up_ok = upload_track(e, c.sin_cache); if !up_ok do return 0, false; total += b
	e.d_final_norm, b, up_ok = upload_track(e, c.final_norm); if !up_ok do return 0, false; total += b
	e.d_codebook_h, b, up_ok = upload_track(e, c.centroids_f16[:]); if !up_ok do return 0, false; total += b
	e.d_signs_768, b, up_ok = upload_track(e, c.signs_768); if !up_ok do return 0, false; total += b
	e.d_signs_3072, b, up_ok = upload_track(e, c.signs_3072); if !up_ok do return 0, false; total += b

	for l in 0..<NUM_LAYERS {
		e.layers[l].in_norm, b, up_ok = upload_track(e, c.in_norms[l]); if !up_ok do return 0, false; total += b
		e.layers[l].post_norm, b, up_ok = upload_track(e, c.post_norms[l]); if !up_ok do return 0, false; total += b
		for si in 0..<4 {
			sv := c.c6b_slabs[l][si]
			e.layers[l].slabs[si].out_dim = sv.out_dim
			e.layers[l].slabs[si].in_dim = sv.in_dim
			e.layers[l].slabs[si].w_frag, b, up_ok = upload_track(e, sv.frag_bytes); if !up_ok do return 0, false; total += b
			e.layers[l].slabs[si].scales, b, up_ok = upload_track(e, sv.scales_f16); if !up_ok do return 0, false; total += b
		}
	}

	if !kcuda.stream_sync(&e.drv) do return 0, false
	return total, true
}

gpu_engine_set_bq_space :: proc(e: ^Gpu_Engine, space_id: bq.Space_ID) -> bool {
	if !e.drv.initialized do return false
	plan := bq.hadamard_plan_init(space_id)
	b := u64(HIDDEN_SIZE * size_of(f32))
	if !e.has_bq_signs {
		ptr, ok := kcuda.cu_alloc(&e.drv, b)
		if !ok do return false
		append(&e.dev_allocs, ptr)
		e.d_bq_signs_768 = ptr
		e.has_bq_signs = true
	}
	if rc := e.drv.procs.cuMemcpyHtoDAsync_v2(e.d_bq_signs_768, raw_data(plan.signs[:]), b, e.drv.stream); rc != kcuda.CUDA_SUCCESS {
		return false
	}
	return kcuda.stream_sync(&e.drv)
}

gpu_engine_init :: proc(
	e: ^Gpu_Engine,
	c: ^Crystal,
	max_seqs := CUDA_GRAPH_MAX_SEQS,
	max_tokens := DEFAULT_GPU_MICROBATCH_TOKENS,
	enable_graphs := true,
	allocator := context.allocator,
) -> bool {
	t0 := time.tick_now()
	prev_loads := e.telemetry.load_count
	prev_evicts := e.telemetry.evict_count

	e^ = Gpu_Engine{
		allocator     = allocator,
		enable_graphs = enable_graphs,
		max_seqs      = max_seqs,
		max_tokens    = max_tokens,
		vocab_format  = c.vocab_format,
		dev_allocs    = make([dynamic]kcuda.CUdeviceptr, 0, 128, allocator),
		pinned_allocs = make([dynamic]rawptr, 0, 16, allocator),
		graphs        = make(map[Gpu_Graph_Key]kcuda.CUgraphExec, 32, allocator),
	}

	if !kcuda.driver_init(&e.drv, JINA_PTX_BYTES, 0, allocator) {
		gpu_engine_destroy(e)
		return false
	}
	if !load_jina_kernels(e) {
		gpu_engine_destroy(e)
		return false
	}

	free_before, _ := u64(0), u64(0)
	_ = e.drv.procs.cuMemGetInfo_v2(&free_before, nil)

	weight_bytes, w_ok := gpu_upload_crystal_weights(e, c)
	if !w_ok {
		gpu_engine_destroy(e)
		return false
	}

	alloc_d :: proc(e: ^Gpu_Engine, bytes: u64, counter: ^u64) -> (kcuda.CUdeviceptr, bool) {
		p, ok := kcuda.cu_alloc(&e.drv, bytes)
		if !ok do return 0, false
		append(&e.dev_allocs, p)
		counter^ += bytes
		return p, true
	}

	scratch := u64(0)
	ok := true
	mt := u64(max_tokens)
	ms := u64(max_seqs)

	e.d_pos_ids, ok = alloc_d(e, mt * 4, &scratch); if !ok { gpu_engine_destroy(e); return false }
	e.d_seq_of_tok, ok = alloc_d(e, mt * 4, &scratch); if !ok { gpu_engine_destroy(e); return false }
	e.d_cu_seqlens, ok = alloc_d(e, (ms + 1) * 4, &scratch); if !ok { gpu_engine_destroy(e); return false }
	if c.vocab_format == .Q8_Row {
		e.d_emb_scales, ok = alloc_d(e, mt * 2, &scratch); if !ok { gpu_engine_destroy(e); return false }
	}
	e.d_residual, ok = alloc_d(e, mt * HIDDEN_SIZE * 2, &scratch); if !ok { gpu_engine_destroy(e); return false }
	e.d_normed_rot, ok = alloc_d(e, mt * HIDDEN_SIZE * 2, &scratch); if !ok { gpu_engine_destroy(e); return false }

	// Overlay non-overlapping buffers into d_shared_arena:
	// max need: d_gate_up (24M @ T=2048) + d_mlp_mid (12M @ T=2048) = mt * 9216 * 2 B
	arena_bytes := mt * u64(INTERMEDIATE_SIZE * 3) * 2
	e.d_shared_arena, ok = alloc_d(e, arena_bytes, &scratch); if !ok { gpu_engine_destroy(e); return false }
	e.d_qkv      = e.d_shared_arena
	e.d_attn_out = kcuda.CUdeviceptr(u64(e.d_shared_arena) + mt * HIDDEN_SIZE * 3 * 2)
	e.d_gate_up  = e.d_shared_arena
	e.d_mlp_mid  = kcuda.CUdeviceptr(u64(e.d_shared_arena) + mt * u64(INTERMEDIATE_SIZE * 2) * 2)
	e.d_emb_q8   = e.d_shared_arena

	e.d_out_f32, ok = alloc_d(e, ms * HIDDEN_SIZE * 4, &scratch); if !ok { gpu_engine_destroy(e); return false }
	e.d_out_tq4, ok = alloc_d(e, ms * (HIDDEN_SIZE / 2), &scratch); if !ok { gpu_engine_destroy(e); return false }
	e.d_out_bq1, ok = alloc_d(e, ms * (HIDDEN_SIZE / 8), &scratch); if !ok { gpu_engine_destroy(e); return false }

	// Default zeroed Space_ID for fused TQ4 unless overridden via gpu_engine_set_bq_space
	default_space := bq.Space_ID{}
	if !gpu_engine_set_bq_space(e, default_space) {
		gpu_engine_destroy(e)
		return false
	}

	// Pinned host staging
	alloc_p :: proc(e: ^Gpu_Engine, bytes: u64) -> (rawptr, bool) {
		p, p_ok := kcuda.pinned_alloc(&e.drv, bytes)
		if !p_ok do return nil, false
		append(&e.pinned_allocs, p)
		return p, true
	}
	p: rawptr
	p, ok = alloc_p(e, mt * 4); if !ok { gpu_engine_destroy(e); return false }; e.h_pos_ids = ([^]i32)(p)
	p, ok = alloc_p(e, mt * 4); if !ok { gpu_engine_destroy(e); return false }; e.h_seq_of_tok = ([^]i32)(p)
	p, ok = alloc_p(e, (ms + 1) * 4); if !ok { gpu_engine_destroy(e); return false }; e.h_cu_seqlens = ([^]i32)(p)
	if c.vocab_format == .Q8_Row {
		p, ok = alloc_p(e, mt * HIDDEN_SIZE); if !ok { gpu_engine_destroy(e); return false }; e.h_emb_q8 = ([^]i8)(p)
		p, ok = alloc_p(e, mt * 2); if !ok { gpu_engine_destroy(e); return false }; e.h_emb_scales = ([^]u16)(p)
	} else {
		p, ok = alloc_p(e, mt * HIDDEN_SIZE * 2); if !ok { gpu_engine_destroy(e); return false }; e.h_emb_f16 = ([^]u16)(p)
	}
	p, ok = alloc_p(e, ms * HIDDEN_SIZE * 4); if !ok { gpu_engine_destroy(e); return false }; e.h_out_f32 = ([^]f32)(p)
	p, ok = alloc_p(e, ms * (HIDDEN_SIZE / 2)); if !ok { gpu_engine_destroy(e); return false }; e.h_out_tq4 = ([^]u8)(p)
	p, ok = alloc_p(e, ms * (HIDDEN_SIZE / 8)); if !ok { gpu_engine_destroy(e); return false }; e.h_out_bq1 = ([^]u8)(p)

	free_after, _ := u64(0), u64(0)
	_ = e.drv.procs.cuMemGetInfo_v2(&free_after, nil)

	host_voc_bytes := u64(len(c.vocab_q8) + len(c.vocab_q8_scales) * 2) if c.vocab_format == .Q8_Row else u64(len(c.vocab_f16) * 2)
	e.telemetry = Engine_Telemetry{
		profile            = .G5_Compact_Host,
		vocab_format       = c.vocab_format,
		lifecycle          = .Warm,
		load_count         = prev_loads + 1,
		evict_count        = prev_evicts,
		last_load_ms       = time.duration_milliseconds(time.tick_since(t0)),
		vram_before_bytes  = free_before,
		vram_after_bytes   = free_after,
		vram_delta_bytes   = free_before - free_after if free_before > free_after else 0,
		vram_weights_bytes = weight_bytes,
		vram_scratch_bytes = scratch,
		host_vocab_bytes   = host_voc_bytes,
		captured_graphs    = 0,
	}
	return true
}

gpu_evict :: proc(e: ^Gpu_Engine) {
	if e.telemetry.lifecycle != .Warm do return
	if e.drv.initialized {
		_ = kcuda.stream_sync(&e.drv)
		for _, gexec in e.graphs {
			if gexec != nil do _ = e.drv.procs.cuGraphExecDestroy(gexec)
		}
		clear(&e.graphs)
		for &ptr in e.dev_allocs {
			kcuda.cu_free(&e.drv, &ptr)
		}
		clear(&e.dev_allocs)
		for &p in e.pinned_allocs {
			kcuda.pinned_free(&e.drv, &p)
		}
		clear(&e.pinned_allocs)
	}
	e.has_bq_signs = false
	e.d_cos_cache = 0; e.d_sin_cache = 0; e.d_final_norm = 0
	e.d_codebook_h = 0; e.d_signs_768 = 0; e.d_signs_3072 = 0
	e.d_bq_signs_768 = 0
	e.d_pos_ids = 0; e.d_seq_of_tok = 0; e.d_cu_seqlens = 0; e.d_emb_scales = 0
	e.d_residual = 0; e.d_normed_rot = 0; e.d_shared_arena = 0
	e.d_out_f32 = 0; e.d_out_tq4 = 0; e.d_out_bq1 = 0
	e.telemetry.lifecycle = .Evicted
	e.telemetry.evict_count += 1
	e.telemetry.captured_graphs = 0
	e.telemetry.vram_weights_bytes = 0
	e.telemetry.vram_scratch_bytes = 0
}

gpu_ensure_warm :: proc(e: ^Gpu_Engine, c: ^Crystal) -> bool {
	if e.telemetry.lifecycle == .Warm && e.drv.initialized do return true
	prev_loads := e.telemetry.load_count
	prev_evicts := e.telemetry.evict_count
	alloc := e.allocator if e.allocator.procedure != nil else context.allocator
	if e.drv.initialized {
		gpu_engine_destroy(e)
	}
	ok := gpu_engine_init(e, c, CUDA_GRAPH_MAX_SEQS, DEFAULT_GPU_MICROBATCH_TOKENS, true, alloc)
	if ok {
		e.telemetry.load_count = prev_loads + 1
		e.telemetry.evict_count = prev_evicts
	}
	return ok
}

gpu_engine_destroy :: proc(e: ^Gpu_Engine) {
	a := e.allocator
	if e.drv.initialized {
		_ = kcuda.stream_sync(&e.drv)
		for _, gexec in e.graphs {
			if gexec != nil do _ = e.drv.procs.cuGraphExecDestroy(gexec)
		}
		for &ptr in e.dev_allocs {
			kcuda.cu_free(&e.drv, &ptr)
		}
		for &p in e.pinned_allocs {
			kcuda.pinned_free(&e.drv, &p)
		}
		kcuda.driver_destroy(&e.drv, a)
	}
	delete(e.graphs)
	delete(e.dev_allocs)
	delete(e.pinned_allocs)
	e^ = {}
}

@(private)
bucket_tokens :: proc "contextless" (total_tokens: int) -> int {
	buckets := [11]int{16, 32, 64, 128, 256, 384, 512, 768, 1024, 1536, 2048}
	for b in buckets {
		if total_tokens <= b do return b
	}
	return total_tokens
}

@(private)
record_forward_pass :: proc(
	e: ^Gpu_Engine,
	t_exec: int,
	batch_len: int,
	target_dim: int,
	fuse_tq4: bool,
) -> bool {
	s := e.drv.stream
	mt_u64 := u64(t_exec)
	mb_u64 := u64(batch_len + 1)

	if rc := e.drv.procs.cuMemcpyHtoDAsync_v2(e.d_pos_ids, e.h_pos_ids, mt_u64 * 4, s); rc != kcuda.CUDA_SUCCESS do return false
	if rc := e.drv.procs.cuMemcpyHtoDAsync_v2(e.d_seq_of_tok, e.h_seq_of_tok, mt_u64 * 4, s); rc != kcuda.CUDA_SUCCESS do return false
	if rc := e.drv.procs.cuMemcpyHtoDAsync_v2(e.d_cu_seqlens, e.h_cu_seqlens, mb_u64 * 4, s); rc != kcuda.CUDA_SUCCESS do return false

	t_i := i32(t_exec)
	b_i := i32(batch_len)
	td_i := i32(target_dim)
	eps := RMS_EPS
	scale := ATTN_SCALE
	dim768_i := i32(HIDDEN_SIZE)

	p_in_n0 := e.layers[0].in_norm
	p_s768 := e.d_signs_768
	p_s3072 := e.d_signs_3072
	p_res := e.d_residual
	p_nrm := e.d_normed_rot

	if e.vocab_format == .Q8_Row {
		if rc := e.drv.procs.cuMemcpyHtoDAsync_v2(e.d_emb_q8, e.h_emb_q8, mt_u64 * HIDDEN_SIZE, s); rc != kcuda.CUDA_SUCCESS do return false
		if rc := e.drv.procs.cuMemcpyHtoDAsync_v2(e.d_emb_scales, e.h_emb_scales, mt_u64 * 2, s); rc != kcuda.CUDA_SUCCESS do return false
		p_eq := e.d_emb_q8
		p_es := e.d_emb_scales
		args := [?]rawptr{&p_eq, &p_es, &p_in_n0, &p_s768, &p_res, &p_nrm, &t_i, &eps}
		if !kcuda.cu_launch(&e.drv, e.kern.embed_rmsnorm_fwht_q8, u32(t_exec), 1, 1, 256, 1, 1, args[:]) do return false
	} else {
		if rc := e.drv.procs.cuMemcpyHtoDAsync_v2(e.d_residual, e.h_emb_f16, mt_u64 * HIDDEN_SIZE * 2, s); rc != kcuda.CUDA_SUCCESS do return false
		args := [?]rawptr{&p_res, &p_in_n0, &p_s768, &p_nrm, &t_i, &eps}
		if !kcuda.cu_launch(&e.drv, e.kern.embed_rmsnorm_fwht_f16, u32(t_exec), 1, 1, 256, 1, 1, args[:]) do return false
	}

	p_pos := e.d_pos_ids
	p_cos := e.d_cos_cache
	p_sin := e.d_sin_cache
	p_sot := e.d_seq_of_tok
	p_cu := e.d_cu_seqlens
	p_qkv := e.d_qkv
	p_attn := e.d_attn_out
	p_gu := e.d_gate_up
	p_mid := e.d_mlp_mid
	p_cb := e.d_codebook_h

	launch_q4 :: proc(e: ^Gpu_Engine, slab: Gpu_Slab_Ptrs, x_ptr, y_ptr: kcuda.CUdeviceptr, m: int) -> bool {
		pw := slab.w_frag
		psc := slab.scales
		pcb := e.d_codebook_h
		px := x_ptr
		py := y_ptr
		mi := i32(m)
		ni := i32(slab.out_dim)
		ki := i32(slab.in_dim)
		args := [?]rawptr{&pw, &psc, &pcb, &px, &py, &mi, &ni, &ki}
		if m <= 32 {
			gx := u32((slab.out_dim + 31) / 32)
			gy := u32((m + 15) / 16)
			return kcuda.cu_launch(&e.drv, e.kern.gemm_c6b_q4_mma_sm, gx, gy, 1, 128, 1, 1, args[:])
		}
		gx := u32((slab.out_dim + 63) / 64)
		gy := u32((m + 31) / 32)
		return kcuda.cu_launch(&e.drv, e.kern.gemm_c6b_q4_mma_lg, gx, gy, 1, 128, 1, 1, args[:])
	}
	_ = p_cb

	attn_gx := u32((t_exec + 15) / 16)
	for l in 0..<NUM_LAYERS {
		lw := e.layers[l]
		// 1. QKV
		if !launch_q4(e, lw.slabs[0], p_nrm, p_qkv, t_exec) do return false
		// 2. RoPE inplace
		args_rope := [?]rawptr{&p_qkv, &p_pos, &p_cos, &p_sin, &t_i}
		if !kcuda.cu_launch(&e.drv, e.kern.rope_qk_inplace, u32(t_exec), NUM_HEADS, 1, 64, 1, 1, args_rope[:]) do return false
		// 3. Tiled varlen FA2
		args_attn := [?]rawptr{&p_qkv, &p_sot, &p_cu, &p_attn, &t_i, &scale}
		if !kcuda.cu_launch(&e.drv, e.kern.varlen_flash_attn_v2, attn_gx, NUM_HEADS, 1, 256, 1, 1, args_attn[:]) do return false
		// 4. FWHT-256 on attn_out -> normed_rot
		args_fw := [?]rawptr{&p_attn, &p_s768, &p_nrm, &dim768_i}
		if !kcuda.cu_launch(&e.drv, e.kern.fwht_256_inplace, u32(t_exec), 3, 1, 128, 1, 1, args_fw[:]) do return false
		// 5. O proj -> d_qkv[:3M]
		if !launch_q4(e, lw.slabs[1], p_nrm, p_qkv, t_exec) do return false
		// 6. Skip + post_norm + FWHT -> normed_rot
		p_post := lw.post_norm
		args_skip := [?]rawptr{&p_res, &p_qkv, &p_post, &p_s768, &p_nrm, &t_i, &eps}
		if !kcuda.cu_launch(&e.drv, e.kern.skip_rmsnorm_fwht, u32(t_exec), 1, 1, 256, 1, 1, args_skip[:]) do return false
		// 7. GateUp -> d_gate_up
		if !launch_q4(e, lw.slabs[2], p_nrm, p_gu, t_exec) do return false
		// 8. Fused SwiGLU + FWHT-256 -> d_mlp_mid
		args_sg := [?]rawptr{&p_gu, &p_s3072, &p_mid, &t_i}
		if !kcuda.cu_launch(&e.drv, e.kern.fused_swiglu_fwht, u32(t_exec), 12, 1, 128, 1, 1, args_sg[:]) do return false
		// 9. Down -> d_qkv[:3M]
		if !launch_q4(e, lw.slabs[3], p_mid, p_qkv, t_exec) do return false

		if l + 1 < NUM_LAYERS {
			p_next := e.layers[l + 1].in_norm
			args_next := [?]rawptr{&p_res, &p_qkv, &p_next, &p_s768, &p_nrm, &t_i, &eps}
			if !kcuda.cu_launch(&e.drv, e.kern.skip_rmsnorm_fwht, u32(t_exec), 1, 1, 256, 1, 1, args_next[:]) do return false
		} else {
			p_fn := e.d_final_norm
			p_of := e.d_out_f32
			if fuse_tq4 {
				p_bs := e.d_bq_signs_768
				p_ot := e.d_out_tq4
				p_ob := e.d_out_bq1
				args_ft := [?]rawptr{&p_res, &p_qkv, &p_fn, &p_cu, &p_bs, &p_of, &p_ot, &p_ob, &b_i, &eps}
				if !kcuda.cu_launch(&e.drv, e.kern.final_pool_mrl_and_tq4, u32(batch_len), 1, 1, 256, 1, 1, args_ft[:]) do return false
				if rc := e.drv.procs.cuMemcpyDtoHAsync_v2(e.h_out_f32, e.d_out_f32, u64(batch_len * HIDDEN_SIZE) * 4, s); rc != kcuda.CUDA_SUCCESS do return false
				if rc := e.drv.procs.cuMemcpyDtoHAsync_v2(e.h_out_tq4, e.d_out_tq4, u64(batch_len * (HIDDEN_SIZE / 2)), s); rc != kcuda.CUDA_SUCCESS do return false
				if rc := e.drv.procs.cuMemcpyDtoHAsync_v2(e.h_out_bq1, e.d_out_bq1, u64(batch_len * (HIDDEN_SIZE / 8)), s); rc != kcuda.CUDA_SUCCESS do return false
			} else {
				args_fin := [?]rawptr{&p_res, &p_qkv, &p_fn, &p_cu, &p_of, &b_i, &td_i, &eps}
				if !kcuda.cu_launch(&e.drv, e.kern.final_pool_mrl_l2norm, u32(batch_len), 1, 1, 256, 1, 1, args_fin[:]) do return false
				if rc := e.drv.procs.cuMemcpyDtoHAsync_v2(e.h_out_f32, e.d_out_f32, u64(batch_len * target_dim) * 4, s); rc != kcuda.CUDA_SUCCESS do return false
			}
		}
	}
	return true
}

@(private)
stage_host_batch :: proc(e: ^Gpu_Engine, c: ^Crystal, seqs: [][]i32) -> (batch_len, t_exec: int, can_graph: bool, ok: bool) {
	batch_len = len(seqs)
	if batch_len == 0 || batch_len > e.max_seqs do return 0, 0, false, false
	total_tokens := 0
	for s in seqs {
		total_tokens += max(1, len(s))
	}
	if total_tokens > e.max_tokens do return 0, 0, false, false

	t_exec = bucket_tokens(total_tokens) if e.enable_graphs else total_tokens
	if t_exec > e.max_tokens do t_exec = total_tokens
	can_graph = e.enable_graphs && (t_exec <= CUDA_GRAPH_MAX_TOKENS) && (batch_len <= CUDA_GRAPH_MAX_SEQS)

	cursor := 0
	e.h_cu_seqlens[0] = 0
	#no_bounds_check for s, b in seqs {
		slen := max(1, len(s))
		for pos in 0..<slen {
			tok := s[pos] if len(s) > 0 else EOS_TOKEN_ID
			if tok < 0 || int(tok) >= VOCAB_SIZE do tok = 0
			e.h_pos_ids[cursor] = i32(pos)
			e.h_seq_of_tok[cursor] = i32(b)
			if c.vocab_format == .Q8_Row {
				row_off := int(tok) * HIDDEN_SIZE
				dst_off := cursor * HIDDEN_SIZE
				mem.copy(&e.h_emb_q8[dst_off], &c.vocab_q8[row_off], HIDDEN_SIZE)
				e.h_emb_scales[cursor] = c.vocab_q8_scales[tok]
			} else {
				row_off := int(tok) * HIDDEN_SIZE
				dst_off := cursor * HIDDEN_SIZE
				mem.copy(&e.h_emb_f16[dst_off], &c.vocab_f16[row_off], HIDDEN_SIZE * 2)
			}
			cursor += 1
		}
		e.h_cu_seqlens[b + 1] = i32(cursor)
	}
	#no_bounds_check for p := cursor; p < t_exec; p += 1 {
		e.h_pos_ids[p] = 0
		e.h_seq_of_tok[p] = -1
		if c.vocab_format == .Q8_Row {
			mem.zero(&e.h_emb_q8[p * HIDDEN_SIZE], HIDDEN_SIZE)
			e.h_emb_scales[p] = 0
		} else {
			mem.zero(&e.h_emb_f16[p * HIDDEN_SIZE], HIDDEN_SIZE * 2)
		}
	}
	return batch_len, t_exec, can_graph, true
}

@(private)
execute_staged_graph_or_eager :: proc(
	e: ^Gpu_Engine,
	t_exec, batch_len, target_dim: int,
	fuse_tq4, can_graph: bool,
) -> bool {
	if can_graph {
		key := Gpu_Graph_Key{t_exec = t_exec, batch_len = batch_len, target_dim = target_dim, fuse_tq4 = fuse_tq4}
		gexec, found := e.graphs[key]
		if !found {
			if rc := e.drv.procs.cuStreamBeginCapture_v2(e.drv.stream, kcuda.CU_STREAM_CAPTURE_MODE_THREAD_LOCAL); rc != kcuda.CUDA_SUCCESS {
				return false
			}
			rec_ok := record_forward_pass(e, t_exec, batch_len, target_dim, fuse_tq4)
			graph: kcuda.CUgraph
			end_rc := e.drv.procs.cuStreamEndCapture(e.drv.stream, &graph)
			if !rec_ok || end_rc != kcuda.CUDA_SUCCESS || graph == nil {
				if graph != nil do _ = e.drv.procs.cuGraphDestroy(graph)
				return false
			}
			inst_rc := e.drv.procs.cuGraphInstantiateWithFlags(&gexec, graph, 0)
			_ = e.drv.procs.cuGraphDestroy(graph)
			if inst_rc != kcuda.CUDA_SUCCESS {
				return false
			}
			e.graphs[key] = gexec
			e.telemetry.captured_graphs = len(e.graphs)
		}
		if rc := e.drv.procs.cuGraphLaunch(gexec, e.drv.stream); rc != kcuda.CUDA_SUCCESS do return false
	} else {
		if !record_forward_pass(e, t_exec, batch_len, target_dim, fuse_tq4) do return false
	}
	return kcuda.stream_sync(&e.drv)
}

// Runs GPU microbatch into caller-provided `out_f32` (`len >= len(seqs) * target_dim`), 0 heap allocs when warm.
gpu_embed_tokens :: proc(
	e: ^Gpu_Engine,
	c: ^Crystal,
	seqs: [][]i32,
	target_dim := HIDDEN_SIZE,
	out_f32: []f32 = nil,
) -> bool {
	if e.telemetry.lifecycle != .Warm do return false
	if target_dim <= 0 || target_dim > HIDDEN_SIZE do return false
	if len(out_f32) < len(seqs) * target_dim do return false

	batch_len, t_exec, can_graph, s_ok := stage_host_batch(e, c, seqs)
	if !s_ok do return false
	if !execute_staged_graph_or_eager(e, t_exec, batch_len, target_dim, false, can_graph) do return false
	copy(out_f32[:batch_len * target_dim], e.h_out_f32[:batch_len * target_dim])
	return true
}

// Runs GPU microbatch with fused bionic-quant TQ4 + BQ1 epilogue (target_dim = 768), 0 warm heap allocs.
gpu_embed_tokens_and_tq4 :: proc(
	e: ^Gpu_Engine,
	c: ^Crystal,
	seqs: [][]i32,
	out_f32: []f32 = nil,
	out_tq4: []u8 = nil,
	out_bq1: []u8 = nil,
) -> bool {
	if e.telemetry.lifecycle != .Warm do return false
	b := len(seqs)
	if len(out_tq4) < b * (HIDDEN_SIZE / 2) do return false
	if len(out_f32) > 0 && len(out_f32) < b * HIDDEN_SIZE do return false
	if len(out_bq1) > 0 && len(out_bq1) < b * (HIDDEN_SIZE / 8) do return false

	batch_len, t_exec, can_graph, s_ok := stage_host_batch(e, c, seqs)
	if !s_ok do return false
	if !execute_staged_graph_or_eager(e, t_exec, batch_len, HIDDEN_SIZE, true, can_graph) do return false

	if len(out_f32) >= batch_len * HIDDEN_SIZE {
		copy(out_f32[:batch_len * HIDDEN_SIZE], e.h_out_f32[:batch_len * HIDDEN_SIZE])
	}
	copy(out_tq4[:batch_len * (HIDDEN_SIZE / 2)], e.h_out_tq4[:batch_len * (HIDDEN_SIZE / 2)])
	if len(out_bq1) >= batch_len * (HIDDEN_SIZE / 8) {
		copy(out_bq1[:batch_len * (HIDDEN_SIZE / 8)], e.h_out_bq1[:batch_len * (HIDDEN_SIZE / 8)])
	}
	return true
}
