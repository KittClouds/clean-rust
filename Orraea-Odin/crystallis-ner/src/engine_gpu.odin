package crystallis_ner

import "core:math"
import "core:slice"
import "core:time"
import kcuda "../../kitsune-cuda/src"

CUdeviceptr  :: kcuda.CUdeviceptr
CUfunction   :: kcuda.CUfunction
CUgraph      :: kcuda.CUgraph
CUgraphExec  :: kcuda.CUgraphExec
CUDA_SUCCESS :: kcuda.CUDA_SUCCESS
CU_STREAM_CAPTURE_MODE_THREAD_LOCAL         :: kcuda.CU_STREAM_CAPTURE_MODE_THREAD_LOCAL
CU_GRAPH_INSTANTIATE_FLAG_AUTO_FREE_ON_LAUNCH :: kcuda.CU_GRAPH_INSTANTIATE_FLAG_AUTO_FREE_ON_LAUNCH

cu_alloc        :: kcuda.cu_alloc
cu_free         :: kcuda.cu_free
pinned_alloc    :: kcuda.pinned_alloc
pinned_free     :: kcuda.pinned_free
dev_alloc_upload :: kcuda.dev_alloc_upload
dev_alloc_track :: kcuda.dev_alloc_track
cu_launch       :: kcuda.cu_launch

NER_PTX_BYTES :: #load("crystallis_ner.ptx")

Ner_Kernels :: struct {
	embed_ln_f16:            CUfunction,
	embed_ln_q8:             CUfunction,
	build_rel_pos:           CUfunction,
	fwht_128_sign_f16:       CUfunction,
	gemm_f16_mma:            CUfunction,
	gemm_q4_mma:             CUfunction,
	gemm_q8_mma:             CUfunction,
	residual_ln_f16:         CUfunction,
	f32_to_f16:              CUfunction,
	f16_to_f32:              CUfunction,
	deberta_rel_proj_scores: CUfunction,
	deberta_attn_softmax:    CUfunction,
	deberta_attn_context:    CUfunction,
	deberta_rel_proj_mma:    CUfunction,
	deberta_qk_scores_mma:   CUfunction,
	deberta_softmax_inplace: CUfunction,
	deberta_pv_mma:          CUfunction,
	linear_f32:              CUfunction,
	ln_f32:                  CUfunction,
	bh_gather_lr:            CUfunction,
	concat_2x128:            CUfunction,
	bh_attn_sdpa:            CUfunction,
	add_masked_f32:          CUfunction,
	swiglu_256:              CUfunction,
	bh_query_scores:         CUfunction,
	bh_pool_builder:         CUfunction,
	bh_val_prefix:           CUfunction,
	bh_cand_features:        CUfunction,
	bh_final_score:          CUfunction,
}

@(private)
load_ner_kernels :: proc(d: ^kcuda.Driver_Ctx, k: ^Ner_Kernels) -> bool {
	ok := true
	ok &= kcuda.load_func(d, &k.embed_ln_f16, "k_embed_ln_f16")
	ok &= kcuda.load_func(d, &k.embed_ln_q8, "k_embed_ln_q8")
	ok &= kcuda.load_func(d, &k.build_rel_pos, "k_build_rel_pos")
	ok &= kcuda.load_func(d, &k.fwht_128_sign_f16, "k_fwht_128_sign_f16")
	ok &= kcuda.load_func(d, &k.gemm_f16_mma, "k_gemm_f16_mma")
	ok &= kcuda.load_func(d, &k.gemm_q4_mma, "k_gemm_q4_mma")
	ok &= kcuda.load_func(d, &k.gemm_q8_mma, "k_gemm_q8_mma")
	ok &= kcuda.load_func(d, &k.residual_ln_f16, "k_residual_ln_f16")
	ok &= kcuda.load_func(d, &k.f32_to_f16, "k_f32_to_f16")
	ok &= kcuda.load_func(d, &k.f16_to_f32, "k_f16_to_f32")
	ok &= kcuda.load_func(d, &k.deberta_rel_proj_scores, "k_deberta_rel_proj_scores")
	ok &= kcuda.load_func(d, &k.deberta_attn_softmax, "k_deberta_attn_softmax")
	ok &= kcuda.load_func(d, &k.deberta_attn_context, "k_deberta_attn_context")
	ok &= kcuda.load_func(d, &k.deberta_rel_proj_mma, "k_deberta_rel_proj_mma")
	ok &= kcuda.load_func(d, &k.deberta_qk_scores_mma, "k_deberta_qk_scores_mma")
	ok &= kcuda.load_func(d, &k.deberta_softmax_inplace, "k_deberta_softmax_inplace")
	ok &= kcuda.load_func(d, &k.deberta_pv_mma, "k_deberta_pv_mma")
	ok &= kcuda.load_func(d, &k.linear_f32, "k_linear_f32")
	ok &= kcuda.load_func(d, &k.ln_f32, "k_ln_f32")
	ok &= kcuda.load_func(d, &k.bh_gather_lr, "k_bh_gather_lr")
	ok &= kcuda.load_func(d, &k.concat_2x128, "k_concat_2x128")
	ok &= kcuda.load_func(d, &k.bh_attn_sdpa, "k_bh_attn_sdpa")
	ok &= kcuda.load_func(d, &k.add_masked_f32, "k_add_masked_f32")
	ok &= kcuda.load_func(d, &k.swiglu_256, "k_swiglu_256")
	ok &= kcuda.load_func(d, &k.bh_query_scores, "k_bh_query_scores")
	ok &= kcuda.load_func(d, &k.bh_pool_builder, "k_bh_pool_builder")
	ok &= kcuda.load_func(d, &k.bh_val_prefix, "k_bh_val_prefix")
	ok &= kcuda.load_func(d, &k.bh_cand_features, "k_bh_cand_features")
	ok &= kcuda.load_func(d, &k.bh_final_score, "k_bh_final_score")
	return ok
}

Q4_Layer_Device :: struct {
	packed:    [6]CUdeviceptr,
	scales:    [6]CUdeviceptr,
	sign_bits: [6]CUdeviceptr,
}

Q8_Layer_Device :: struct {
	w:      [6]CUdeviceptr,
	scales: [6]CUdeviceptr,
}

F16_Layer_Device :: struct {
	w: [6]CUdeviceptr,
}

Layer_Common_Device :: struct {
	attn_ln_w, attn_ln_b: CUdeviceptr,
	ffn_ln_w, ffn_ln_b:   CUdeviceptr,
	biases:               [6]CUdeviceptr, // q, k, v, o, up, down
}

Head_Device :: struct {
	base: CUdeviceptr,
	// Mirrors Head_View slices using base + byte_offset
	bos_state, eos_state: CUdeviceptr,
	left_w, left_b, right_w, right_b, out_w, out_b, ln_w, ln_b: CUdeviceptr,
	attn_nw, attn_nb, attn_qkv_w, attn_qkv_b, attn_out_w, attn_out_b: [2]CUdeviceptr,
	ref_nw, ref_nb, ref_in_w, ref_in_b, ref_out_w, ref_out_b: CUdeviceptr,
	qh_sb_w, qh_sb_b, qh_sq_w, qh_sq_b: CUdeviceptr,
	qh_eb_w, qh_eb_b, qh_eq_w, qh_eq_b: CUdeviceptr,
	qh_it_w, qh_it_b, qh_iq_w, qh_iq_b: CUdeviceptr,
	pb_s_w, pb_s_b, pb_e_w, pb_e_b: CUdeviceptr,
	ps_s_w, ps_s_b, ps_e_w, ps_e_b: CUdeviceptr,
	ps_len_w, ps_len_b, ps_pri_w, ps_pri_b: CUdeviceptr,
	ps_cv_w, ps_cv_b, ps_cln_w, ps_cln_b: CUdeviceptr,
	ps_cp_w, ps_cp_b, ps_cn_w, ps_cn_b: CUdeviceptr,
	ps_q_w, ps_q_b, ps_film_w, ps_film_b: CUdeviceptr,
	ps_fo0_w, ps_fo0_b, ps_fo3_w, ps_fo3_b: CUdeviceptr,
	null_w, null_b: CUdeviceptr,
}

Graph_Key :: struct {
	b, s, w, q: int,
}

Captured_Graph :: struct {
	key:        Graph_Key,
	graph:      CUgraph,
	exec:       CUgraphExec,
	valid:      bool,
}

Gpu_Engine :: struct {
	drv:            kcuda.Driver_Ctx,
	k:              Ner_Kernels,
	crystal:        ^Crystal,
	max_batch:      int,
	max_q:          int,
	is_q4:          bool,
	is_q8:          bool,
	is_v8:          bool,
	vram_weights:   u64,
	vram_scratch:   u64,
	vram_delta:     u64,

	// Off-VRAM vocab (HostPinned optionally or direct from Crystal -> staged via small pinned transfer buffer)
	pinned_vocab:      rawptr, // Optional: full vocab host-pinned if allocated
	use_pinned_vocab:  bool,

	// Device weights
	d_emb_ln_w, d_emb_ln_b: CUdeviceptr,
	d_rel_emb_f16:          CUdeviceptr,
	d_codebook:             CUdeviceptr,
	layers_common:          [NUM_LAYERS]Layer_Common_Device,
	layers_f16:             [NUM_LAYERS]F16_Layer_Device,
	layers_q4:              [NUM_LAYERS]Q4_Layer_Device,
	layers_q8:              [NUM_LAYERS]Q8_Layer_Device,
	head:                   Head_Device,

	// Device scratch / I/O buffers
	d_stage_emb:    CUdeviceptr, // [max_batch*512, 384] f16 or i8
	d_stage_scales: CUdeviceptr, // [max_batch*512] f32
	d_attn_mask:    CUdeviceptr, // [max_batch*512] i32
	d_word_idx:     CUdeviceptr, // [max_batch*512] i32
	d_word_mask:    CUdeviceptr, // [max_batch*512] i32
	d_query_idx:    CUdeviceptr, // [max_batch*max_q] i32
	d_query_mask:   CUdeviceptr, // [max_batch*max_q] i32
	d_num_words:    CUdeviceptr, // [max_batch] i32
	d_c2p_pos:      CUdeviceptr, // [512*512] i32
	d_p2c_pos:      CUdeviceptr, // [512*512] i32

	d_x:            CUdeviceptr, // [max_batch*512, 384] f16
	d_x_rot:        CUdeviceptr, // [max_batch*512, 1536] f16
	d_q, d_k, d_v:  CUdeviceptr, // [max_batch*512, 384] f16
	d_ctx:          CUdeviceptr, // [max_batch*512, 384] f16
	d_rq, d_rk:     CUdeviceptr, // [512, 384] f16
	d_shared_arena: CUdeviceptr, // Pooled scratch shared across Attention / FFN / Boundary Head
	d_c2p_tbl:      CUdeviceptr, // [max_batch*512, 2, 512] f32 (alias in d_shared_arena)
	d_p2c_tbl:      CUdeviceptr, // [max_batch*512, 2, 512] f32 (alias in d_shared_arena)
	d_scores_f32:   CUdeviceptr, // [max_batch, 2, 512, 512] f32 (alias in d_shared_arena)
	d_probs:        CUdeviceptr, // [max_batch, 2, 512, 512] f16 (alias in d_shared_arena)
	d_inter:        CUdeviceptr, // [max_batch*512, 1536] f16 (alias in d_shared_arena)
	d_hidden_f32:   CUdeviceptr, // [max_batch*512, 384] f32

	// Boundary head scratch
	d_bh_word_h:    CUdeviceptr, // [B*W, 384] f32
	d_bh_query_h:   CUdeviceptr, // [B*Q, 384] f32
	d_bh_left_in:   CUdeviceptr, // [B*(W+1), 384] f32
	d_bh_right_in:  CUdeviceptr, // [B*(W+1), 384] f32
	d_bh_lp, d_bh_rp: CUdeviceptr, // [B*(W+1), 128] f32
	d_bh_cat:       CUdeviceptr, // [B*(W+1), 256] f32
	d_bh_b1, d_bh_b2: CUdeviceptr, // [B*(W+1), 128] f32
	d_bh_norm:      CUdeviceptr, // [B*(W+1), 128] f32
	d_bh_qkv:       CUdeviceptr, // [B*(W+1), 384] f32
	d_bh_ctx:       CUdeviceptr, // [B*(W+1), 128] f32
	d_bh_ref512:    CUdeviceptr, // [B*(W+1), 512] f32
	d_bh_ref256:    CUdeviceptr, // [B*(W+1), 256] f32
	d_bh_sb, d_bh_eb: CUdeviceptr, // [B*(W+1), 128] f32
	d_bh_sq, d_bh_eq: CUdeviceptr, // [B*Q, 128] f32
	d_bh_it, d_bh_iq: CUdeviceptr, // [B*W, 128] / [B*Q, 128]
	d_bh_ssc, d_bh_esc: CUdeviceptr, // [B*Q*(W+1)] f32
	d_bh_in_pref:   CUdeviceptr, // [B*Q*(W+1)] f32
	d_bh_in_mean:   CUdeviceptr, // [B*Q] f32
	d_bh_pbs, d_bh_pbe: CUdeviceptr, // [B*(W+1), 128] f32
	d_bh_cand_s:    CUdeviceptr, // [B*192] i32
	d_bh_cand_e:    CUdeviceptr, // [B*192] i32
	d_bh_cand_v:    CUdeviceptr, // [B*192] u8
	d_bh_cand_pri:  CUdeviceptr, // [B*192] f32
	d_bh_scs, d_bh_sce: CUdeviceptr, // [B*(W+1), 128] f32
	d_bh_valc:      CUdeviceptr, // [B*W, 64] f32
	d_bh_val_pref:  CUdeviceptr, // [B*(W+1), 64] f32
	d_bh_cand_raw:  CUdeviceptr, // [B*192, 128] f32
	d_bh_cand_rep:  CUdeviceptr, // [B*192, 128] f32
	d_bh_qrep:      CUdeviceptr, // [B*Q, 128] f32
	d_bh_film:      CUdeviceptr, // [B*Q, 256] f32
	d_bh_pair_logits: CUdeviceptr, // [B*Q*192] f32
	d_bh_null_logits: CUdeviceptr, // [B*Q] f32

	// Pinned host staging & output buffers
	h_stage_emb:    rawptr,
	h_stage_scales: rawptr,
	h_attn_mask:    rawptr,
	h_word_idx:     rawptr,
	h_word_mask:    rawptr,
	h_query_idx:    rawptr,
	h_query_mask:   rawptr,
	h_num_words:    rawptr,
	h_pair_logits:  rawptr,
	h_null_logits:  rawptr,
	h_cand_s:       rawptr,
	h_cand_e:       rawptr,
	h_cand_v:       rawptr,

	graphs:         [64]Captured_Graph,
	graph_count:    int,
	enable_graphs:  bool,
}


@(private)
gpu_upload_crystal_weights :: proc(e: ^Gpu_Engine, c: ^Crystal) -> (w_bytes: u64, ok: bool) {
	mc: Mapped_Crystal
	mapped_tmp := false
	if len(c.dev_bytes) == 0 && len(c.head.raw_f32) == 0 {
		if len(c.source_path) == 0 do return 0, false
		mok: bool
		mc, mok = map_crystal_readonly(c.source_path)
		if !mok do return 0, false
		mapped_tmp = true
		tocs := ([^]Toc_Entry)(&c.raw_bytes[GRBIN01_HEADER_BYTES])[:GRBIN01_TOC_COUNT]
		if !crystal_bind_device_sections(c, tocs, mc.bytes[c.dev_start:], c.dev_start) {
			crystal_clear_device_views(c)
			unmap_crystal_readonly(&mc)
			return 0, false
		}
	}
	defer if mapped_tmp {
		_ = kcuda.stream_sync(&e.drv)
		crystal_clear_device_views(c)
		unmap_crystal_readonly(&mc)
	}

	// Upload encoder weights & norms
	if e.d_emb_ln_w, ok = dev_alloc_upload(&e.drv, c.emb_ln_w, &w_bytes); !ok do return 0, false
	if e.d_emb_ln_b, ok = dev_alloc_upload(&e.drv, c.emb_ln_b, &w_bytes); !ok do return 0, false

	// rel_emb_normed -> upload fp32 temp and convert on GPU to f16 (saves half VRAM)
	d_rel_tmp, rel_ok := cu_alloc(&e.drv, u64(len(c.rel_emb_normed) * 4))
	if !rel_ok do return 0, false
	_ = e.drv.procs.cuMemcpyHtoDAsync_v2(d_rel_tmp, raw_data(c.rel_emb_normed), u64(len(c.rel_emb_normed) * 4), e.drv.stream)
	if e.d_rel_emb_f16, ok = dev_alloc_track(&e.drv, u64(len(c.rel_emb_normed) * 2), &w_bytes); !ok {
		cu_free(&e.drv, &d_rel_tmp); return 0, false
	}
	n_rel := i32(len(c.rel_emb_normed))
	p_rel := [3]rawptr{&d_rel_tmp, &e.d_rel_emb_f16, &n_rel}
	cu_launch(&e.drv, e.k.f32_to_f16, u32((n_rel + 255) / 256), 1, 1, 256, 1, 1, p_rel[:])
	_ = e.drv.procs.cuStreamSynchronize(e.drv.stream)
	cu_free(&e.drv, &d_rel_tmp)

	if e.is_q4 {
		if e.d_codebook, ok = dev_alloc_upload(&e.drv, c.codebook[:], &w_bytes); !ok do return 0, false
	}

	for l := 0; l < NUM_LAYERS; l += 1 {
		lc := &e.layers_common[l]
		ln := &c.layer_norms[l]
		lb := &c.layer_biases[l]
		if lc.attn_ln_w, ok = dev_alloc_upload(&e.drv, ln.attn_ln_w, &w_bytes); !ok do return 0, false
		if lc.attn_ln_b, ok = dev_alloc_upload(&e.drv, ln.attn_ln_b, &w_bytes); !ok do return 0, false
		if lc.ffn_ln_w, ok = dev_alloc_upload(&e.drv, ln.ffn_ln_w, &w_bytes); !ok do return 0, false
		if lc.ffn_ln_b, ok = dev_alloc_upload(&e.drv, ln.ffn_ln_b, &w_bytes); !ok do return 0, false
		bs := [6][]f32{lb.q_b, lb.k_b, lb.v_b, lb.o_b, lb.up_b, lb.down_b}
		for mi := 0; mi < 6; mi += 1 {
			if lc.biases[mi], ok = dev_alloc_upload(&e.drv, bs[mi], &w_bytes); !ok do return 0, false
		}

		if e.is_q4 {
			lq := &e.layers_q4[l]
			for mi := 0; mi < 6; mi += 1 {
				m := &c.layer_weights_q4[l].mats[mi]
				if lq.packed[mi], ok = dev_alloc_upload(&e.drv, m.packed, &w_bytes); !ok do return 0, false
				if lq.scales[mi], ok = dev_alloc_upload(&e.drv, m.scales, &w_bytes); !ok do return 0, false
				if lq.sign_bits[mi], ok = dev_alloc_upload(&e.drv, m.sign_bits, &w_bytes); !ok do return 0, false
			}
		} else if e.is_q8 {
			lq8 := &e.layers_q8[l]
			for mi := 0; mi < 6; mi += 1 {
				m := &c.layer_weights_q8[l].mats[mi]
				if lq8.w[mi], ok = dev_alloc_upload(&e.drv, m.weights, &w_bytes); !ok do return 0, false
				if lq8.scales[mi], ok = dev_alloc_upload(&e.drv, m.scales, &w_bytes); !ok do return 0, false
			}
		} else {
			lf := &e.layers_f16[l]
			fw := [6][]u16{
				c.layer_weights_f16[l].q_w, c.layer_weights_f16[l].k_w, c.layer_weights_f16[l].v_w,
				c.layer_weights_f16[l].o_w, c.layer_weights_f16[l].up_w, c.layer_weights_f16[l].down_w,
			}
			for mi := 0; mi < 6; mi += 1 {
				if lf.w[mi], ok = dev_alloc_upload(&e.drv, fw[mi], &w_bytes); !ok do return 0, false
			}
		}
	}

	// Upload boundary head in ONE contiguous block!
	head_base, h_ok := dev_alloc_upload(&e.drv, c.head.raw_f32, &w_bytes)
	if !h_ok do return 0, false
	e.head.base = head_base
	base_raw := uintptr(raw_data(c.head.raw_f32))
	ptr_of :: #force_inline proc(hb: CUdeviceptr, br: uintptr, s: []f32) -> CUdeviceptr {
		return CUdeviceptr(u64(hb) + u64(uintptr(raw_data(s)) - br))
	}
	hd := &e.head
	ch := &c.head
	hd.bos_state = ptr_of(head_base, base_raw, ch.bos_state); hd.eos_state = ptr_of(head_base, base_raw, ch.eos_state)
	hd.left_w = ptr_of(head_base, base_raw, ch.left_w); hd.left_b = ptr_of(head_base, base_raw, ch.left_b)
	hd.right_w = ptr_of(head_base, base_raw, ch.right_w); hd.right_b = ptr_of(head_base, base_raw, ch.right_b)
	hd.out_w = ptr_of(head_base, base_raw, ch.out_w); hd.out_b = ptr_of(head_base, base_raw, ch.out_b)
	hd.ln_w = ptr_of(head_base, base_raw, ch.ln_w); hd.ln_b = ptr_of(head_base, base_raw, ch.ln_b)
	for blk := 0; blk < 2; blk += 1 {
		hd.attn_nw[blk] = ptr_of(head_base, base_raw, ch.attn_nw[blk]); hd.attn_nb[blk] = ptr_of(head_base, base_raw, ch.attn_nb[blk])
		hd.attn_qkv_w[blk] = ptr_of(head_base, base_raw, ch.attn_qkv_w[blk]); hd.attn_qkv_b[blk] = ptr_of(head_base, base_raw, ch.attn_qkv_b[blk])
		hd.attn_out_w[blk] = ptr_of(head_base, base_raw, ch.attn_out_w[blk]); hd.attn_out_b[blk] = ptr_of(head_base, base_raw, ch.attn_out_b[blk])
	}
	hd.ref_nw = ptr_of(head_base, base_raw, ch.ref_nw); hd.ref_nb = ptr_of(head_base, base_raw, ch.ref_nb)
	hd.ref_in_w = ptr_of(head_base, base_raw, ch.ref_in_w); hd.ref_in_b = ptr_of(head_base, base_raw, ch.ref_in_b)
	hd.ref_out_w = ptr_of(head_base, base_raw, ch.ref_out_w); hd.ref_out_b = ptr_of(head_base, base_raw, ch.ref_out_b)
	hd.qh_sb_w = ptr_of(head_base, base_raw, ch.qh_sb_w); hd.qh_sb_b = ptr_of(head_base, base_raw, ch.qh_sb_b)
	hd.qh_sq_w = ptr_of(head_base, base_raw, ch.qh_sq_w); hd.qh_sq_b = ptr_of(head_base, base_raw, ch.qh_sq_b)
	hd.qh_eb_w = ptr_of(head_base, base_raw, ch.qh_eb_w); hd.qh_eb_b = ptr_of(head_base, base_raw, ch.qh_eb_b)
	hd.qh_eq_w = ptr_of(head_base, base_raw, ch.qh_eq_w); hd.qh_eq_b = ptr_of(head_base, base_raw, ch.qh_eq_b)
	hd.qh_it_w = ptr_of(head_base, base_raw, ch.qh_it_w); hd.qh_it_b = ptr_of(head_base, base_raw, ch.qh_it_b)
	hd.qh_iq_w = ptr_of(head_base, base_raw, ch.qh_iq_w); hd.qh_iq_b = ptr_of(head_base, base_raw, ch.qh_iq_b)
	hd.pb_s_w = ptr_of(head_base, base_raw, ch.pb_s_w); hd.pb_s_b = ptr_of(head_base, base_raw, ch.pb_s_b)
	hd.pb_e_w = ptr_of(head_base, base_raw, ch.pb_e_w); hd.pb_e_b = ptr_of(head_base, base_raw, ch.pb_e_b)
	hd.ps_s_w = ptr_of(head_base, base_raw, ch.ps_s_w); hd.ps_s_b = ptr_of(head_base, base_raw, ch.ps_s_b)
	hd.ps_e_w = ptr_of(head_base, base_raw, ch.ps_e_w); hd.ps_e_b = ptr_of(head_base, base_raw, ch.ps_e_b)
	hd.ps_len_w = ptr_of(head_base, base_raw, ch.ps_len_w); hd.ps_len_b = ptr_of(head_base, base_raw, ch.ps_len_b)
	hd.ps_pri_w = ptr_of(head_base, base_raw, ch.ps_pri_w); hd.ps_pri_b = ptr_of(head_base, base_raw, ch.ps_pri_b)
	hd.ps_cv_w = ptr_of(head_base, base_raw, ch.ps_cv_w); hd.ps_cv_b = ptr_of(head_base, base_raw, ch.ps_cv_b)
	hd.ps_cln_w = ptr_of(head_base, base_raw, ch.ps_cln_w); hd.ps_cln_b = ptr_of(head_base, base_raw, ch.ps_cln_b)
	hd.ps_cp_w = ptr_of(head_base, base_raw, ch.ps_cp_w); hd.ps_cp_b = ptr_of(head_base, base_raw, ch.ps_cp_b)
	hd.ps_cn_w = ptr_of(head_base, base_raw, ch.ps_cn_w); hd.ps_cn_b = ptr_of(head_base, base_raw, ch.ps_cn_b)
	hd.ps_q_w = ptr_of(head_base, base_raw, ch.ps_q_w); hd.ps_q_b = ptr_of(head_base, base_raw, ch.ps_q_b)
	hd.ps_film_w = ptr_of(head_base, base_raw, ch.ps_film_w); hd.ps_film_b = ptr_of(head_base, base_raw, ch.ps_film_b)
	hd.ps_fo0_w = ptr_of(head_base, base_raw, ch.ps_fo0_w); hd.ps_fo0_b = ptr_of(head_base, base_raw, ch.ps_fo0_b)
	hd.ps_fo3_w = ptr_of(head_base, base_raw, ch.ps_fo3_w); hd.ps_fo3_b = ptr_of(head_base, base_raw, ch.ps_fo3_b)
	hd.null_w = ptr_of(head_base, base_raw, ch.null_w); hd.null_b = ptr_of(head_base, base_raw, ch.null_b)
	return w_bytes, true
}

gpu_engine_init :: proc(e: ^Gpu_Engine, c: ^Crystal, max_batch := 1, max_q := 16, enable_graphs := true, pin_full_vocab := false, allocator := context.allocator) -> bool {
	e^ = {}
	e.crystal = c
	e.max_batch = max_batch
	e.max_q = max_q
	e.is_q4 = (c.mode == .Q4_F16Vocab || c.mode == .Q4_Q8Vocab)
	e.is_q8 = (c.mode == .Q8_Q8Vocab)
	e.is_v8 = (c.mode == .Q4_Q8Vocab || c.mode == .Q8_Q8Vocab)
	e.enable_graphs = enable_graphs

	if !kcuda.driver_init(&e.drv, NER_PTX_BYTES, 0, allocator) do return false
	if !load_ner_kernels(&e.drv, &e.k) { gpu_engine_destroy(e, allocator); return false }

	free_before, total_vram: u64
	_ = e.drv.procs.cuMemGetInfo_v2(&free_before, &total_vram)

	w_bytes, up_ok := gpu_upload_crystal_weights(e, c)
	if !up_ok { gpu_engine_destroy(e, allocator); return false }
	e.vram_weights = w_bytes
	ok := true

	// Optional HostPinned full vocab
	if pin_full_vocab {
		vbytes := u64(e.is_v8 ? (len(c.vocab_q8) + len(c.vocab_q8_scales)*4) : len(c.vocab_f16)*2)
		if p, pok := pinned_alloc(&e.drv, vbytes); pok {
			e.pinned_vocab = p
			e.use_pinned_vocab = true
			if e.is_v8 {
				copy(([^]i8)(p)[:len(c.vocab_q8)], c.vocab_q8)
			} else {
				copy(([^]u16)(p)[:len(c.vocab_f16)], c.vocab_f16)
			}
		}
	}

	// Allocate reusable device scratch
	s_bytes: u64 = 0
	bs := u64(max_batch * MAX_SEQ_LEN)
	b_u := u64(max_batch)
	bw := b_u * u64(MAX_SEQ_LEN + 1)
	bq := b_u * u64(max_q)

	stage_elem: u64 = e.is_v8 ? 1 : 2
	if e.d_stage_emb, ok = dev_alloc_track(&e.drv, bs * HIDDEN_SIZE * stage_elem, &s_bytes); !ok { gpu_engine_destroy(e, allocator); return false }
	if e.is_v8 {
		if e.d_stage_scales, ok = dev_alloc_track(&e.drv, bs * 4, &s_bytes); !ok { gpu_engine_destroy(e, allocator); return false }
	}
	if e.d_attn_mask, ok = dev_alloc_track(&e.drv, bs * 4, &s_bytes); !ok { gpu_engine_destroy(e, allocator); return false }
	if e.d_word_idx, ok = dev_alloc_track(&e.drv, bs * 4, &s_bytes); !ok { gpu_engine_destroy(e, allocator); return false }
	if e.d_word_mask, ok = dev_alloc_track(&e.drv, bs * 4, &s_bytes); !ok { gpu_engine_destroy(e, allocator); return false }
	if e.d_query_idx, ok = dev_alloc_track(&e.drv, bq * 4, &s_bytes); !ok { gpu_engine_destroy(e, allocator); return false }
	if e.d_query_mask, ok = dev_alloc_track(&e.drv, bq * 4, &s_bytes); !ok { gpu_engine_destroy(e, allocator); return false }
	if e.d_num_words, ok = dev_alloc_track(&e.drv, b_u * 4, &s_bytes); !ok { gpu_engine_destroy(e, allocator); return false }
	if e.d_c2p_pos, ok = dev_alloc_track(&e.drv, MAX_SEQ_LEN * MAX_SEQ_LEN * 4, &s_bytes); !ok { gpu_engine_destroy(e, allocator); return false }
	if e.d_p2c_pos, ok = dev_alloc_track(&e.drv, MAX_SEQ_LEN * MAX_SEQ_LEN * 4, &s_bytes); !ok { gpu_engine_destroy(e, allocator); return false }

	if e.d_x, ok = dev_alloc_track(&e.drv, bs * HIDDEN_SIZE * 2, &s_bytes); !ok { gpu_engine_destroy(e, allocator); return false }
	if e.d_q, ok = dev_alloc_track(&e.drv, bs * HIDDEN_SIZE * 2, &s_bytes); !ok { gpu_engine_destroy(e, allocator); return false }
	if e.d_k, ok = dev_alloc_track(&e.drv, bs * HIDDEN_SIZE * 2, &s_bytes); !ok { gpu_engine_destroy(e, allocator); return false }
	if e.d_v, ok = dev_alloc_track(&e.drv, bs * HIDDEN_SIZE * 2, &s_bytes); !ok { gpu_engine_destroy(e, allocator); return false }
	if e.d_ctx, ok = dev_alloc_track(&e.drv, bs * HIDDEN_SIZE * 2, &s_bytes); !ok { gpu_engine_destroy(e, allocator); return false }
	if e.d_rq, ok = dev_alloc_track(&e.drv, REL_POS_LEN * HIDDEN_SIZE * 2, &s_bytes); !ok { gpu_engine_destroy(e, allocator); return false }
	if e.d_rk, ok = dev_alloc_track(&e.drv, REL_POS_LEN * HIDDEN_SIZE * 2, &s_bytes); !ok { gpu_engine_destroy(e, allocator); return false }
	if e.d_hidden_f32, ok = dev_alloc_track(&e.drv, bs * HIDDEN_SIZE * 4, &s_bytes); !ok { gpu_engine_destroy(e, allocator); return false }

	// Persistent Boundary Head outputs
	if e.d_bh_cand_s, ok = dev_alloc_track(&e.drv, b_u * POOL_SIZE * 4, &s_bytes); !ok { gpu_engine_destroy(e, allocator); return false }
	if e.d_bh_cand_e, ok = dev_alloc_track(&e.drv, b_u * POOL_SIZE * 4, &s_bytes); !ok { gpu_engine_destroy(e, allocator); return false }
	if e.d_bh_cand_v, ok = dev_alloc_track(&e.drv, b_u * POOL_SIZE, &s_bytes); !ok { gpu_engine_destroy(e, allocator); return false }
	if e.d_bh_pair_logits, ok = dev_alloc_track(&e.drv, bq * POOL_SIZE * 4, &s_bytes); !ok { gpu_engine_destroy(e, allocator); return false }
	if e.d_bh_null_logits, ok = dev_alloc_track(&e.drv, bq * 4, &s_bytes); !ok { gpu_engine_destroy(e, allocator); return false }

	// Pooled non-overlapping sub-arena sizes for Encoder Attention (2 heads/chunk), FFN, and Boundary Head
	align256 :: #force_inline proc "contextless" (v: u64) -> u64 { return (v + 255) & ~u64(255) }
	HEAD_CHUNK :: u64(2)
	attn_off: u64 = 0
	off_c2p   := attn_off; attn_off += align256(bs * HEAD_CHUNK * REL_POS_LEN * 4)
	off_p2c   := attn_off; attn_off += align256(bs * HEAD_CHUNK * REL_POS_LEN * 4)
	off_sc32  := attn_off; attn_off += align256(b_u * HEAD_CHUNK * MAX_SEQ_LEN * MAX_SEQ_LEN * 4)
	off_probs := attn_off; attn_off += align256(b_u * HEAD_CHUNK * MAX_SEQ_LEN * MAX_SEQ_LEN * 2)

	ffn_off: u64 = 0
	off_inter := ffn_off; ffn_off += align256(bs * INTERMEDIATE_SIZE * 2)
	off_xrot  := ffn_off; if e.is_q4 { ffn_off += align256(bs * INTERMEDIATE_SIZE * 2) }

	bh_off: u64 = 0
	take_off :: proc "contextless" (cur: ^u64, bytes: u64) -> u64 {
		o := cur^
		cur^ += (bytes + 255) & ~u64(255)
		return o
	}
	o_word_h    := take_off(&bh_off, bs * HIDDEN_SIZE * 4)
	o_query_h   := take_off(&bh_off, bq * HIDDEN_SIZE * 4)
	o_left_in   := take_off(&bh_off, bw * HIDDEN_SIZE * 4)
	o_right_in  := take_off(&bh_off, bw * HIDDEN_SIZE * 4)
	o_lp        := take_off(&bh_off, bw * 128 * 4)
	o_rp        := take_off(&bh_off, bw * 128 * 4)
	o_cat       := take_off(&bh_off, bw * 256 * 4)
	o_b1        := take_off(&bh_off, bw * 128 * 4)
	o_b2        := take_off(&bh_off, bw * 128 * 4)
	o_norm      := take_off(&bh_off, bw * 128 * 4)
	o_qkv       := take_off(&bh_off, bw * 384 * 4)
	o_ctx       := take_off(&bh_off, bw * 128 * 4)
	o_ref512    := take_off(&bh_off, bw * 512 * 4)
	o_ref256    := take_off(&bh_off, bw * 256 * 4)
	o_sb        := take_off(&bh_off, bw * 128 * 4)
	o_eb        := take_off(&bh_off, bw * 128 * 4)
	o_sq        := take_off(&bh_off, bq * 128 * 4)
	o_eq        := take_off(&bh_off, bq * 128 * 4)
	o_it        := take_off(&bh_off, bs * 128 * 4)
	o_iq        := take_off(&bh_off, bq * 128 * 4)
	o_ssc       := take_off(&bh_off, bq * u64(MAX_SEQ_LEN + 1) * 4)
	o_esc       := take_off(&bh_off, bq * u64(MAX_SEQ_LEN + 1) * 4)
	o_in_pref   := take_off(&bh_off, bq * u64(MAX_SEQ_LEN + 1) * 4)
	o_in_mean   := take_off(&bh_off, bq * 4)
	o_pbs       := take_off(&bh_off, bw * 128 * 4)
	o_pbe       := take_off(&bh_off, bw * 128 * 4)
	o_cand_pri  := take_off(&bh_off, b_u * POOL_SIZE * 4)
	o_scs       := take_off(&bh_off, bw * 128 * 4)
	o_sce       := take_off(&bh_off, bw * 128 * 4)
	o_valc      := take_off(&bh_off, bs * 64 * 4)
	o_val_pref  := take_off(&bh_off, bw * 64 * 4)
	o_cand_raw  := take_off(&bh_off, b_u * POOL_SIZE * 128 * 4)
	o_cand_rep  := take_off(&bh_off, b_u * POOL_SIZE * 128 * 4)
	o_qrep      := take_off(&bh_off, bq * 128 * 4)
	o_film      := take_off(&bh_off, bq * 256 * 4)

	arena_bytes := max(attn_off, max(ffn_off, bh_off))
	if e.d_shared_arena, ok = dev_alloc_track(&e.drv, arena_bytes, &s_bytes); !ok { gpu_engine_destroy(e, allocator); return false }
	base := u64(e.d_shared_arena)
	e.d_c2p_tbl    = CUdeviceptr(base + off_c2p)
	e.d_p2c_tbl    = CUdeviceptr(base + off_p2c)
	e.d_scores_f32 = CUdeviceptr(base + off_sc32)
	e.d_probs      = CUdeviceptr(base + off_probs)
	e.d_inter      = CUdeviceptr(base + off_inter)
	if e.is_q4 { e.d_x_rot = CUdeviceptr(base + off_xrot) }
	e.d_bh_word_h   = CUdeviceptr(base + o_word_h)
	e.d_bh_query_h  = CUdeviceptr(base + o_query_h)
	e.d_bh_left_in  = CUdeviceptr(base + o_left_in)
	e.d_bh_right_in = CUdeviceptr(base + o_right_in)
	e.d_bh_lp       = CUdeviceptr(base + o_lp)
	e.d_bh_rp       = CUdeviceptr(base + o_rp)
	e.d_bh_cat      = CUdeviceptr(base + o_cat)
	e.d_bh_b1       = CUdeviceptr(base + o_b1)
	e.d_bh_b2       = CUdeviceptr(base + o_b2)
	e.d_bh_norm     = CUdeviceptr(base + o_norm)
	e.d_bh_qkv      = CUdeviceptr(base + o_qkv)
	e.d_bh_ctx      = CUdeviceptr(base + o_ctx)
	e.d_bh_ref512   = CUdeviceptr(base + o_ref512)
	e.d_bh_ref256   = CUdeviceptr(base + o_ref256)
	e.d_bh_sb       = CUdeviceptr(base + o_sb)
	e.d_bh_eb       = CUdeviceptr(base + o_eb)
	e.d_bh_sq       = CUdeviceptr(base + o_sq)
	e.d_bh_eq       = CUdeviceptr(base + o_eq)
	e.d_bh_it       = CUdeviceptr(base + o_it)
	e.d_bh_iq       = CUdeviceptr(base + o_iq)
	e.d_bh_ssc      = CUdeviceptr(base + o_ssc)
	e.d_bh_esc      = CUdeviceptr(base + o_esc)
	e.d_bh_in_pref  = CUdeviceptr(base + o_in_pref)
	e.d_bh_in_mean  = CUdeviceptr(base + o_in_mean)
	e.d_bh_pbs      = CUdeviceptr(base + o_pbs)
	e.d_bh_pbe      = CUdeviceptr(base + o_pbe)
	e.d_bh_cand_pri = CUdeviceptr(base + o_cand_pri)
	e.d_bh_scs      = CUdeviceptr(base + o_scs)
	e.d_bh_sce      = CUdeviceptr(base + o_sce)
	e.d_bh_valc     = CUdeviceptr(base + o_valc)
	e.d_bh_val_pref = CUdeviceptr(base + o_val_pref)
	e.d_bh_cand_raw = CUdeviceptr(base + o_cand_raw)
	e.d_bh_cand_rep = CUdeviceptr(base + o_cand_rep)
	e.d_bh_qrep     = CUdeviceptr(base + o_qrep)
	e.d_bh_film     = CUdeviceptr(base + o_film)
	e.vram_scratch = s_bytes

	// Host pinned staging I/O
	if e.h_stage_emb, ok = pinned_alloc(&e.drv, bs * HIDDEN_SIZE * stage_elem); !ok { gpu_engine_destroy(e, allocator); return false }
	if e.is_v8 {
		if e.h_stage_scales, ok = pinned_alloc(&e.drv, bs * 4); !ok { gpu_engine_destroy(e, allocator); return false }
	}
	if e.h_attn_mask, ok = pinned_alloc(&e.drv, bs * 4); !ok { gpu_engine_destroy(e, allocator); return false }
	if e.h_word_idx, ok = pinned_alloc(&e.drv, bs * 4); !ok { gpu_engine_destroy(e, allocator); return false }
	if e.h_word_mask, ok = pinned_alloc(&e.drv, bs * 4); !ok { gpu_engine_destroy(e, allocator); return false }
	if e.h_query_idx, ok = pinned_alloc(&e.drv, bq * 4); !ok { gpu_engine_destroy(e, allocator); return false }
	if e.h_query_mask, ok = pinned_alloc(&e.drv, bq * 4); !ok { gpu_engine_destroy(e, allocator); return false }
	if e.h_num_words, ok = pinned_alloc(&e.drv, b_u * 4); !ok { gpu_engine_destroy(e, allocator); return false }
	if e.h_pair_logits, ok = pinned_alloc(&e.drv, bq * POOL_SIZE * 4); !ok { gpu_engine_destroy(e, allocator); return false }
	if e.h_null_logits, ok = pinned_alloc(&e.drv, bq * 4); !ok { gpu_engine_destroy(e, allocator); return false }
	if e.h_cand_s, ok = pinned_alloc(&e.drv, b_u * POOL_SIZE * 4); !ok { gpu_engine_destroy(e, allocator); return false }
	if e.h_cand_e, ok = pinned_alloc(&e.drv, b_u * POOL_SIZE * 4); !ok { gpu_engine_destroy(e, allocator); return false }
	if e.h_cand_v, ok = pinned_alloc(&e.drv, b_u * POOL_SIZE); !ok { gpu_engine_destroy(e, allocator); return false }

	_ = e.drv.procs.cuStreamSynchronize(e.drv.stream)
	free_after: u64
	_ = e.drv.procs.cuMemGetInfo_v2(&free_after, &total_vram)
	if free_before >= free_after {
		e.vram_delta = free_before - free_after
	}
	return true
}

gpu_engine_destroy :: proc(e: ^Gpu_Engine, allocator := context.allocator) {
	if e.drv.initialized {
		_ = e.drv.procs.cuCtxSetCurrent(e.drv.ctx)
		_ = e.drv.procs.cuStreamSynchronize(e.drv.stream)
		for i := 0; i < e.graph_count; i += 1 {
			if e.graphs[i].valid {
				_ = e.drv.procs.cuGraphExecDestroy(e.graphs[i].exec)
				_ = e.drv.procs.cuGraphDestroy(e.graphs[i].graph)
			}
		}
		cu_free(&e.drv, &e.d_emb_ln_w); cu_free(&e.drv, &e.d_emb_ln_b)
		cu_free(&e.drv, &e.d_rel_emb_f16); cu_free(&e.drv, &e.d_codebook)
		for l := 0; l < NUM_LAYERS; l += 1 {
			cu_free(&e.drv, &e.layers_common[l].attn_ln_w); cu_free(&e.drv, &e.layers_common[l].attn_ln_b)
			cu_free(&e.drv, &e.layers_common[l].ffn_ln_w); cu_free(&e.drv, &e.layers_common[l].ffn_ln_b)
			for mi := 0; mi < 6; mi += 1 {
				cu_free(&e.drv, &e.layers_common[l].biases[mi])
				cu_free(&e.drv, &e.layers_f16[l].w[mi])
				cu_free(&e.drv, &e.layers_q4[l].packed[mi])
				cu_free(&e.drv, &e.layers_q4[l].scales[mi])
				cu_free(&e.drv, &e.layers_q4[l].sign_bits[mi])
				cu_free(&e.drv, &e.layers_q8[l].w[mi])
				cu_free(&e.drv, &e.layers_q8[l].scales[mi])
			}
		}
		cu_free(&e.drv, &e.head.base)
		cu_free(&e.drv, &e.d_stage_emb); cu_free(&e.drv, &e.d_stage_scales)
		cu_free(&e.drv, &e.d_attn_mask); cu_free(&e.drv, &e.d_word_idx); cu_free(&e.drv, &e.d_word_mask)
		cu_free(&e.drv, &e.d_query_idx); cu_free(&e.drv, &e.d_query_mask); cu_free(&e.drv, &e.d_num_words)
		cu_free(&e.drv, &e.d_c2p_pos); cu_free(&e.drv, &e.d_p2c_pos)
		cu_free(&e.drv, &e.d_x)
		cu_free(&e.drv, &e.d_q); cu_free(&e.drv, &e.d_k); cu_free(&e.drv, &e.d_v); cu_free(&e.drv, &e.d_ctx)
		cu_free(&e.drv, &e.d_rq); cu_free(&e.drv, &e.d_rk)
		cu_free(&e.drv, &e.d_hidden_f32)
		cu_free(&e.drv, &e.d_bh_cand_s); cu_free(&e.drv, &e.d_bh_cand_e); cu_free(&e.drv, &e.d_bh_cand_v)
		cu_free(&e.drv, &e.d_bh_pair_logits); cu_free(&e.drv, &e.d_bh_null_logits)
		cu_free(&e.drv, &e.d_shared_arena)

		pinned_free(&e.drv, &e.pinned_vocab)
		pinned_free(&e.drv, &e.h_stage_emb); pinned_free(&e.drv, &e.h_stage_scales)
		pinned_free(&e.drv, &e.h_attn_mask); pinned_free(&e.drv, &e.h_word_idx); pinned_free(&e.drv, &e.h_word_mask)
		pinned_free(&e.drv, &e.h_query_idx); pinned_free(&e.drv, &e.h_query_mask); pinned_free(&e.drv, &e.h_num_words)
		pinned_free(&e.drv, &e.h_pair_logits); pinned_free(&e.drv, &e.h_null_logits)
		pinned_free(&e.drv, &e.h_cand_s); pinned_free(&e.drv, &e.h_cand_e); pinned_free(&e.drv, &e.h_cand_v)
	}
	kcuda.driver_destroy(&e.drv, allocator)
	e^ = {}
}

gpu_telemetry :: proc(e: ^Gpu_Engine) -> Crystal_Telemetry {
	h_voc := e.is_v8 ? u64(len(e.crystal.vocab_q8) + len(e.crystal.vocab_q8_scales) * 4) : u64(len(e.crystal.vocab_f16) * 2)
	return Crystal_Telemetry{
		mode = e.crystal.mode,
		file_bytes = e.crystal.hdr.total_bytes,
		blake3 = e.crystal.computed_blake3,
		verified = e.crystal.verified,
		loaded = true,
		ready = e.drv.initialized,
		vram_weights_bytes = e.vram_weights,
		vram_scratch_bytes = e.vram_scratch,
		vram_total_delta = e.vram_delta,
		host_vocab_bytes = h_voc,
	}
}

@(private)
gpu_enc_linear :: proc(e: ^Gpu_Engine, layer_idx: int, mat_idx: int, X: CUdeviceptr, Y: CUdeviceptr, M, N, K: int, apply_gelu: int) -> bool {
	mi := i32(M); ni := i32(N); ki := i32(K); gi := i32(apply_gelu)
	xp := X; yp := Y
	bias := e.layers_common[layer_idx].biases[mat_idx]
	gx := u32((N + 31) / 32)
	gy := u32((M + 15) / 16)
	if e.is_q4 {
		sg := e.layers_q4[layer_idx].sign_bits[mat_idx]
		pr := [5]rawptr{&xp, &sg, &e.d_x_rot, &mi, &ki}
		if !cu_launch(&e.drv, e.k.fwht_128_sign_f16, u32(M), u32(K / Q4_GROUP), 1, 32, 1, 1, pr[:]) do return false
		pk := e.layers_q4[layer_idx].packed[mat_idx]
		sc := e.layers_q4[layer_idx].scales[mat_idx]
		pq := [10]rawptr{&e.d_x_rot, &pk, &sc, &e.d_codebook, &bias, &yp, &mi, &ni, &ki, &gi}
		return cu_launch(&e.drv, e.k.gemm_q4_mma, gx, gy, 1, 128, 1, 1, pq[:])
	}
	if e.is_q8 {
		qw := e.layers_q8[layer_idx].w[mat_idx]
		sc := e.layers_q8[layer_idx].scales[mat_idx]
		pq8 := [9]rawptr{&xp, &qw, &sc, &bias, &yp, &mi, &ni, &ki, &gi}
		return cu_launch(&e.drv, e.k.gemm_q8_mma, gx, gy, 1, 128, 1, 1, pq8[:])
	}
	w := e.layers_f16[layer_idx].w[mat_idx]
	pf := [8]rawptr{&xp, &w, &bias, &yp, &mi, &ni, &ki, &gi}
	return cu_launch(&e.drv, e.k.gemm_f16_mma, gx, gy, 1, 128, 1, 1, pf[:])
}

@(private)
gpu_f32_linear :: proc(e: ^Gpu_Engine, X, W, B, Y: CUdeviceptr, M, N, K: int) -> bool {
	mi := i32(M); ni := i32(N); ki := i32(K)
	xp := X; wp := W; bp := B; yp := Y
	p := [7]rawptr{&xp, &wp, &bp, &yp, &mi, &ni, &ki}
	return cu_launch(&e.drv, e.k.linear_f32, u32((N + 15) / 16), u32((M + 15) / 16), 1, 16, 16, 1, p[:])
}

@(private)
gpu_f32_ln :: proc(e: ^Gpu_Engine, X, NW, NB, Y: CUdeviceptr, rows, D: int, eps: f32) -> bool {
	ri := i32(rows); di := i32(D); ep := eps
	xp := X; nwp := NW; nbp := NB; yp := Y
	bx := u32(D <= 64 ? 64 : 128)
	p := [7]rawptr{&xp, &nwp, &nbp, &yp, &ri, &di, &ep}
	return cu_launch(&e.drv, e.k.ln_f32, u32(rows), 1, 1, bx, 1, 1, p[:])
}

@(private)
gpu_record_forward_kernels :: proc(e: ^Gpu_Engine, B, S, W, Q: int) -> bool {
	BS := B * S
	BS_i := i32(BS); B_i := i32(B); S_i := i32(S); W_i := i32(W); Q_i := i32(Q); Lb_i := i32(W + 1)
	rel_i := i32(REL_POS_LEN)

	// 1. Embedding LN + Mask
	if e.is_v8 {
		p := [7]rawptr{&e.d_stage_emb, &e.d_stage_scales, &e.d_attn_mask, &e.d_emb_ln_w, &e.d_emb_ln_b, &e.d_x, &BS_i}
		if !cu_launch(&e.drv, e.k.embed_ln_q8, u32(BS), 1, 1, 128, 1, 1, p[:]) do return false
	} else {
		p := [6]rawptr{&e.d_stage_emb, &e.d_attn_mask, &e.d_emb_ln_w, &e.d_emb_ln_b, &e.d_x, &BS_i}
		if !cu_launch(&e.drv, e.k.embed_ln_f16, u32(BS), 1, 1, 128, 1, 1, p[:]) do return false
	}
	// 2. RelPos table [S, S]
	prp := [3]rawptr{&e.d_c2p_pos, &e.d_p2c_pos, &S_i}
	if !cu_launch(&e.drv, e.k.build_rel_pos, u32((S + 15) / 16), u32((S + 15) / 16), 1, 16, 16, 1, prp[:]) do return false

	// 3. 12 DeBERTa Layers
	for l := 0; l < NUM_LAYERS; l += 1 {
		if !gpu_enc_linear(e, l, 0, e.d_x, e.d_q, BS, HIDDEN_SIZE, HIDDEN_SIZE, 0) do return false
		if !gpu_enc_linear(e, l, 1, e.d_x, e.d_k, BS, HIDDEN_SIZE, HIDDEN_SIZE, 0) do return false
		if !gpu_enc_linear(e, l, 2, e.d_x, e.d_v, BS, HIDDEN_SIZE, HIDDEN_SIZE, 0) do return false

		if !gpu_enc_linear(e, l, 0, e.d_rel_emb_f16, e.d_rq, REL_POS_LEN, HIDDEN_SIZE, HIDDEN_SIZE, 0) do return false
		if !gpu_enc_linear(e, l, 1, e.d_rel_emb_f16, e.d_rk, REL_POS_LEN, HIDDEN_SIZE, HIDDEN_SIZE, 0) do return false
		_ = rel_i

		H_sub := i32(2)
		for h_off := i32(0); h_off < NUM_HEADS; h_off += H_sub {
			ho := h_off
			pc2p := [6]rawptr{&e.d_q, &e.d_rk, &e.d_c2p_tbl, &BS_i, &ho, &H_sub}
			if !cu_launch(&e.drv, e.k.deberta_rel_proj_mma, u32(REL_POS_LEN / 32), u32((BS + 15) / 16), u32(H_sub), 128, 1, 1, pc2p[:]) do return false
			pp2c := [6]rawptr{&e.d_k, &e.d_rq, &e.d_p2c_tbl, &BS_i, &ho, &H_sub}
			if !cu_launch(&e.drv, e.k.deberta_rel_proj_mma, u32(REL_POS_LEN / 32), u32((BS + 15) / 16), u32(H_sub), 128, 1, 1, pp2c[:]) do return false

			pqk := [12]rawptr{&e.d_q, &e.d_k, &e.d_c2p_tbl, &e.d_p2c_tbl, &e.d_c2p_pos, &e.d_p2c_pos, &e.d_attn_mask, &e.d_scores_f32, &B_i, &S_i, &ho, &H_sub}
			if !cu_launch(&e.drv, e.k.deberta_qk_scores_mma, u32((S + 31) / 32), u32((S + 15) / 16), u32(B * int(H_sub)), 128, 1, 1, pqk[:]) do return false

			psm := [6]rawptr{&e.d_scores_f32, &e.d_probs, &e.d_attn_mask, &B_i, &S_i, &H_sub}
			if !cu_launch(&e.drv, e.k.deberta_softmax_inplace, u32(S), u32(H_sub), u32(B), 128, 1, 1, psm[:]) do return false

			ppv := [7]rawptr{&e.d_probs, &e.d_v, &e.d_ctx, &B_i, &S_i, &ho, &H_sub}
			if !cu_launch(&e.drv, e.k.deberta_pv_mma, 2, u32((S + 15) / 16), u32(B * int(H_sub)), 128, 1, 1, ppv[:]) do return false
		}

		// Attention Output Proj + Residual LN
		if !gpu_enc_linear(e, l, 3, e.d_ctx, e.d_q, BS, HIDDEN_SIZE, HIDDEN_SIZE, 0) do return false
		lc := &e.layers_common[l]
		plna := [6]rawptr{&e.d_x, &e.d_q, &lc.attn_ln_w, &lc.attn_ln_b, &e.d_x, &BS_i}
		if !cu_launch(&e.drv, e.k.residual_ln_f16, u32(BS), 1, 1, 128, 1, 1, plna[:]) do return false

		// FFN up + GELU -> FFN down + Residual LN
		if !gpu_enc_linear(e, l, 4, e.d_x, e.d_inter, BS, INTERMEDIATE_SIZE, HIDDEN_SIZE, 1) do return false
		if !gpu_enc_linear(e, l, 5, e.d_inter, e.d_q, BS, HIDDEN_SIZE, INTERMEDIATE_SIZE, 0) do return false
		plnf := [6]rawptr{&e.d_x, &e.d_q, &lc.ffn_ln_w, &lc.ffn_ln_b, &e.d_x, &BS_i}
		if !cu_launch(&e.drv, e.k.residual_ln_f16, u32(BS), 1, 1, 128, 1, 1, plnf[:]) do return false
	}

	// Convert encoder hidden_state [BS, 384] f16 -> f32 for FP32 Boundary Head
	n_hid := i32(BS * HIDDEN_SIZE)
	pf2f := [3]rawptr{&e.d_x, &e.d_hidden_f32, &n_hid}
	if !cu_launch(&e.drv, e.k.f16_to_f32, u32((n_hid + 255) / 256), 1, 1, 256, 1, 1, pf2f[:]) do return false

	// 4. Boundary Head (FP32, L = W as i32 argument)
	hd := &e.head
	BLb := B * (W + 1)
	BW  := B * W
	BQ  := B * Q

	pg := [16]rawptr{
		&e.d_hidden_f32, &e.d_word_idx, &e.d_word_mask, &e.d_query_idx, &e.d_query_mask,
		&hd.bos_state, &hd.eos_state, &e.d_num_words,
		&e.d_bh_word_h, &e.d_bh_query_h, &e.d_bh_left_in, &e.d_bh_right_in,
		&B_i, &S_i, &W_i, &Q_i,
	}
	tot_glr := max(BLb * 384, BQ * 384)
	if !cu_launch(&e.drv, e.k.bh_gather_lr, u32((tot_glr + 255) / 256), 1, 1, 256, 1, 1, pg[:]) do return false

	if !gpu_f32_linear(e, e.d_bh_left_in, hd.left_w, hd.left_b, e.d_bh_lp, BLb, 128, 384) do return false
	if !gpu_f32_linear(e, e.d_bh_right_in, hd.right_w, hd.right_b, e.d_bh_rp, BLb, 128, 384) do return false
	BLb_i := i32(BLb)
	pcat := [4]rawptr{&e.d_bh_lp, &e.d_bh_rp, &e.d_bh_cat, &BLb_i}
	if !cu_launch(&e.drv, e.k.concat_2x128, u32((BLb * 256 + 255) / 256), 1, 1, 256, 1, 1, pcat[:]) do return false
	if !gpu_f32_linear(e, e.d_bh_cat, hd.out_w, hd.out_b, e.d_bh_b1, BLb, 128, 256) do return false
	if !gpu_f32_ln(e, e.d_bh_b1, hd.ln_w, hd.ln_b, e.d_bh_b1, BLb, 128, 1e-5) do return false

	d128_i := i32(128)
	// 2 boundary attention blocks
	for blk := 0; blk < 2; blk += 1 {
		if !gpu_f32_ln(e, e.d_bh_b1, hd.attn_nw[blk], hd.attn_nb[blk], e.d_bh_norm, BLb, 128, 1e-5) do return false
		if !gpu_f32_linear(e, e.d_bh_norm, hd.attn_qkv_w[blk], hd.attn_qkv_b[blk], e.d_bh_qkv, BLb, 384, 128) do return false
		psdpa := [5]rawptr{&e.d_bh_qkv, &e.d_num_words, &e.d_bh_ctx, &B_i, &Lb_i}
		if !cu_launch(&e.drv, e.k.bh_attn_sdpa, u32(W + 1), 4, u32(B), 128, 1, 1, psdpa[:]) do return false
		if !gpu_f32_linear(e, e.d_bh_ctx, hd.attn_out_w[blk], hd.attn_out_b[blk], e.d_bh_b2, BLb, 128, 128) do return false
		padd := [7]rawptr{&e.d_bh_b1, &e.d_bh_b2, &e.d_num_words, &e.d_bh_b1, &B_i, &Lb_i, &d128_i}
		if !cu_launch(&e.drv, e.k.add_masked_f32, u32((BLb * 128 + 255) / 256), 1, 1, 256, 1, 1, padd[:]) do return false
	}

	// Refinement block (SwiGLU)
	if !gpu_f32_ln(e, e.d_bh_b1, hd.ref_nw, hd.ref_nb, e.d_bh_norm, BLb, 128, 1e-5) do return false
	if !gpu_f32_linear(e, e.d_bh_norm, hd.ref_in_w, hd.ref_in_b, e.d_bh_ref512, BLb, 512, 128) do return false
	pswi := [3]rawptr{&e.d_bh_ref512, &e.d_bh_ref256, &BLb_i}
	if !cu_launch(&e.drv, e.k.swiglu_256, u32((BLb * 256 + 255) / 256), 1, 1, 256, 1, 1, pswi[:]) do return false
	if !gpu_f32_linear(e, e.d_bh_ref256, hd.ref_out_w, hd.ref_out_b, e.d_bh_b2, BLb, 128, 256) do return false
	padd_r := [7]rawptr{&e.d_bh_b1, &e.d_bh_b2, &e.d_num_words, &e.d_bh_b1, &B_i, &Lb_i, &d128_i}
	if !cu_launch(&e.drv, e.k.add_masked_f32, u32((BLb * 128 + 255) / 256), 1, 1, 256, 1, 1, padd_r[:]) do return false

	// Boundary Query Head projections & scores
	if !gpu_f32_linear(e, e.d_bh_b1, hd.qh_sb_w, hd.qh_sb_b, e.d_bh_sb, BLb, 128, 128) do return false
	if !gpu_f32_linear(e, e.d_bh_query_h, hd.qh_sq_w, hd.qh_sq_b, e.d_bh_sq, BQ, 128, 384) do return false
	if !gpu_f32_linear(e, e.d_bh_b1, hd.qh_eb_w, hd.qh_eb_b, e.d_bh_eb, BLb, 128, 128) do return false
	if !gpu_f32_linear(e, e.d_bh_query_h, hd.qh_eq_w, hd.qh_eq_b, e.d_bh_eq, BQ, 128, 384) do return false
	if !gpu_f32_linear(e, e.d_bh_word_h, hd.qh_it_w, hd.qh_it_b, e.d_bh_it, BW, 128, 384) do return false
	if !gpu_f32_linear(e, e.d_bh_query_h, hd.qh_iq_w, hd.qh_iq_b, e.d_bh_iq, BQ, 128, 384) do return false

	pqs := [16]rawptr{
		&e.d_bh_sb, &e.d_bh_sq, &e.d_bh_eb, &e.d_bh_eq, &e.d_bh_it, &e.d_bh_iq,
		&e.d_word_mask, &e.d_query_mask, &e.d_num_words,
		&e.d_bh_ssc, &e.d_bh_esc, &e.d_bh_in_pref, &e.d_bh_in_mean,
		&B_i, &W_i, &Q_i,
	}
	if !cu_launch(&e.drv, e.k.bh_query_scores, u32(Q), u32(B), 1, 128, 1, 1, pqs[:]) do return false

	// Shared Pool Builder
	if !gpu_f32_linear(e, e.d_bh_b1, hd.pb_s_w, hd.pb_s_b, e.d_bh_pbs, BLb, 128, 128) do return false
	if !gpu_f32_linear(e, e.d_bh_b1, hd.pb_e_w, hd.pb_e_b, e.d_bh_pbe, BLb, 128, 128) do return false
	ppb := [13]rawptr{
		&e.d_bh_ssc, &e.d_bh_esc, &e.d_bh_pbs, &e.d_bh_pbe, &e.d_query_mask, &e.d_num_words,
		&e.d_bh_cand_s, &e.d_bh_cand_e, &e.d_bh_cand_v, &e.d_bh_cand_pri, &B_i, &W_i, &Q_i,
	}
	if !cu_launch(&e.drv, e.k.bh_pool_builder, u32(B), 1, 1, 512, 1, 1, ppb[:]) do return false

	// Shared Pool Scorer
	if !gpu_f32_linear(e, e.d_bh_b1, hd.ps_s_w, hd.ps_s_b, e.d_bh_scs, BLb, 128, 128) do return false
	if !gpu_f32_linear(e, e.d_bh_b1, hd.ps_e_w, hd.ps_e_b, e.d_bh_sce, BLb, 128, 128) do return false
	if !gpu_f32_linear(e, e.d_bh_word_h, hd.ps_cv_w, hd.ps_cv_b, e.d_bh_valc, BW, 64, 384) do return false
	pvp := [5]rawptr{&e.d_bh_valc, &e.d_word_mask, &e.d_bh_val_pref, &B_i, &W_i}
	if !cu_launch(&e.drv, e.k.bh_val_prefix, 64, u32(B), 1, 1, 1, 1, pvp[:]) do return false

	pcf := [19]rawptr{
		&e.d_bh_scs, &e.d_bh_sce, &e.d_bh_val_pref,
		&hd.ps_len_w, &hd.ps_len_b, &hd.ps_pri_w, &hd.ps_pri_b,
		&hd.ps_cln_w, &hd.ps_cln_b, &hd.ps_cp_w, &hd.ps_cp_b,
		&e.d_bh_cand_s, &e.d_bh_cand_e, &e.d_bh_cand_v, &e.d_bh_cand_pri, &e.d_num_words,
		&e.d_bh_cand_raw, &B_i, &W_i,
	}
	if !cu_launch(&e.drv, e.k.bh_cand_features, POOL_SIZE, u32(B), 1, 128, 1, 1, pcf[:]) do return false
	if !gpu_f32_ln(e, e.d_bh_cand_raw, hd.ps_cn_w, hd.ps_cn_b, e.d_bh_cand_rep, B * POOL_SIZE, 128, 1e-5) do return false

	if !gpu_f32_linear(e, e.d_bh_query_h, hd.ps_q_w, hd.ps_q_b, e.d_bh_qrep, BQ, 128, 384) do return false
	if !gpu_f32_linear(e, e.d_bh_qrep, hd.ps_film_w, hd.ps_film_b, e.d_bh_film, BQ, 256, 128) do return false
	if !gpu_f32_linear(e, e.d_bh_query_h, hd.null_w, hd.null_b, e.d_bh_null_logits, BQ, 1, 384) do return false

	pfs := [19]rawptr{
		&e.d_bh_cand_rep, &e.d_bh_qrep, &e.d_bh_film,
		&hd.ps_fo0_w, &hd.ps_fo0_b, &hd.ps_fo3_w, &hd.ps_fo3_b,
		&e.d_bh_ssc, &e.d_bh_esc, &e.d_bh_in_pref, &e.d_bh_in_mean,
		&e.d_bh_cand_s, &e.d_bh_cand_e, &e.d_bh_cand_v, &e.d_query_mask,
		&e.d_bh_pair_logits, &B_i, &W_i, &Q_i,
	}
	if !cu_launch(&e.drv, e.k.bh_final_score, POOL_SIZE, u32(B), 1, 128, 1, 1, pfs[:]) do return false
	return true
}

gpu_profile_stages :: proc(e: ^Gpu_Engine, S, W, Q, nw: int) -> (enc_gemm_ms, enc_attn_ms, enc_ln_ms, head_ms: f64) {
	// Time each stage separately over 50 iterations (already loaded inputs in device buffers)
	sync :: proc(e: ^Gpu_Engine) { _ = e.drv.procs.cuStreamSynchronize(e.drv.stream) }
	_ = e.drv.procs.cuCtxSetCurrent(e.drv.ctx)
	B := 1; BS := S
	BS_i := i32(BS); B_i := i32(B); S_i := i32(S); Lb_i := i32(W + 1)

	sync(e)
	t0 := time.now()
	for _ in 0..<20 {
		for l := 0; l < NUM_LAYERS; l += 1 {
			gpu_enc_linear(e, l, 0, e.d_x, e.d_q, BS, HIDDEN_SIZE, HIDDEN_SIZE, 0)
			gpu_enc_linear(e, l, 1, e.d_x, e.d_k, BS, HIDDEN_SIZE, HIDDEN_SIZE, 0)
			gpu_enc_linear(e, l, 2, e.d_x, e.d_v, BS, HIDDEN_SIZE, HIDDEN_SIZE, 0)
			gpu_enc_linear(e, l, 0, e.d_rel_emb_f16, e.d_rq, REL_POS_LEN, HIDDEN_SIZE, HIDDEN_SIZE, 0)
			gpu_enc_linear(e, l, 1, e.d_rel_emb_f16, e.d_rk, REL_POS_LEN, HIDDEN_SIZE, HIDDEN_SIZE, 0)
			gpu_enc_linear(e, l, 3, e.d_ctx, e.d_q, BS, HIDDEN_SIZE, HIDDEN_SIZE, 0)
			gpu_enc_linear(e, l, 4, e.d_x, e.d_inter, BS, INTERMEDIATE_SIZE, HIDDEN_SIZE, 1)
			gpu_enc_linear(e, l, 5, e.d_inter, e.d_q, BS, HIDDEN_SIZE, INTERMEDIATE_SIZE, 0)
		}
	}
	sync(e)
	enc_gemm_ms = time.duration_milliseconds(time.since(t0)) / 20.0

	t1 := time.now()
	for _ in 0..<20 {
		for l := 0; l < NUM_LAYERS; l += 1 {
			H_sub := i32(2)
			for h_off := i32(0); h_off < NUM_HEADS; h_off += H_sub {
				ho := h_off
				pc2p := [6]rawptr{&e.d_q, &e.d_rk, &e.d_c2p_tbl, &BS_i, &ho, &H_sub}
				cu_launch(&e.drv, e.k.deberta_rel_proj_mma, u32(REL_POS_LEN / 32), u32((BS + 15) / 16), u32(H_sub), 128, 1, 1, pc2p[:])
				pp2c := [6]rawptr{&e.d_k, &e.d_rq, &e.d_p2c_tbl, &BS_i, &ho, &H_sub}
				cu_launch(&e.drv, e.k.deberta_rel_proj_mma, u32(REL_POS_LEN / 32), u32((BS + 15) / 16), u32(H_sub), 128, 1, 1, pp2c[:])
				pqk := [12]rawptr{&e.d_q, &e.d_k, &e.d_c2p_tbl, &e.d_p2c_tbl, &e.d_c2p_pos, &e.d_p2c_pos, &e.d_attn_mask, &e.d_scores_f32, &B_i, &S_i, &ho, &H_sub}
				cu_launch(&e.drv, e.k.deberta_qk_scores_mma, u32((S + 31) / 32), u32((S + 15) / 16), u32(B * int(H_sub)), 128, 1, 1, pqk[:])
				psm := [6]rawptr{&e.d_scores_f32, &e.d_probs, &e.d_attn_mask, &B_i, &S_i, &H_sub}
				cu_launch(&e.drv, e.k.deberta_softmax_inplace, u32(S), u32(H_sub), u32(B), 128, 1, 1, psm[:])
				ppv := [7]rawptr{&e.d_probs, &e.d_v, &e.d_ctx, &B_i, &S_i, &ho, &H_sub}
				cu_launch(&e.drv, e.k.deberta_pv_mma, 2, u32((S + 15) / 16), u32(B * int(H_sub)), 128, 1, 1, ppv[:])
			}
		}
	}
	sync(e)
	enc_attn_ms = time.duration_milliseconds(time.since(t1)) / 20.0

	t2 := time.now()
	for _ in 0..<20 {
		for l := 0; l < NUM_LAYERS; l += 1 {
			lc := &e.layers_common[l]
			plna := [6]rawptr{&e.d_x, &e.d_q, &lc.attn_ln_w, &lc.attn_ln_b, &e.d_x, &BS_i}
			cu_launch(&e.drv, e.k.residual_ln_f16, u32(BS), 1, 1, 128, 1, 1, plna[:])
			plnf := [6]rawptr{&e.d_x, &e.d_q, &lc.ffn_ln_w, &lc.ffn_ln_b, &e.d_x, &BS_i}
			cu_launch(&e.drv, e.k.residual_ln_f16, u32(BS), 1, 1, 128, 1, 1, plnf[:])
		}
	}
	sync(e)
	enc_ln_ms = time.duration_milliseconds(time.since(t2)) / 20.0

	_ = nw; _ = Lb_i
	// Measure bh_pool_builder + full forward minus encoder
	t3 := time.now()
	for _ in 0..<20 {
		gpu_record_forward_kernels(e, 1, S, W, Q)
	}
	sync(e)
	tot_ms := time.duration_milliseconds(time.since(t3)) / 20.0
	head_ms = tot_ms - (enc_gemm_ms + enc_attn_ms + enc_ln_ms)
	return
}

@(private)
find_or_capture_graph :: proc(e: ^Gpu_Engine, key: Graph_Key) -> (^Captured_Graph, bool) {
	for i := 0; i < e.graph_count; i += 1 {
		if e.graphs[i].valid && e.graphs[i].key == key {
			return &e.graphs[i], true
		}
	}
	if e.graph_count >= len(e.graphs) do return nil, false

	if e.drv.procs.cuStreamBeginCapture_v2(e.drv.stream, CU_STREAM_CAPTURE_MODE_THREAD_LOCAL) != CUDA_SUCCESS {
		return nil, false
	}
	ok := gpu_record_forward_kernels(e, key.b, key.s, key.w, key.q)
	gr: CUgraph
	if e.drv.procs.cuStreamEndCapture(e.drv.stream, &gr) != CUDA_SUCCESS || !ok {
		if gr != nil do _ = e.drv.procs.cuGraphDestroy(gr)
		return nil, false
	}
	exec: CUgraphExec
	if e.drv.procs.cuGraphInstantiateWithFlags(&exec, gr, CU_GRAPH_INSTANTIATE_FLAG_AUTO_FREE_ON_LAUNCH) != CUDA_SUCCESS {
		_ = e.drv.procs.cuGraphDestroy(gr)
		return nil, false
	}
	idx := e.graph_count
	e.graph_count += 1
	e.graphs[idx] = Captured_Graph{key = key, graph = gr, exec = exec, valid = true}
	return &e.graphs[idx], true
}

// Run a packed batch. Each tensor is row-major [B, S/W/Q] and host staging is reused.
gpu_engine_forward_batch :: proc(
	e: ^Gpu_Engine,
	B: int,
	S, W, Q: int,
	input_ids: []i32,
	attn_mask: []i32,
	word_idx: []i32,
	word_mask: []i32,
	query_idx: []i32,
	query_mask: []i32,
	num_words: []i32,
	hidden_out: []f32 = nil,
) -> (pair_logits: []f32, null_logits: []f32, cand_s: []i32, cand_e: []i32, cand_v: []u8, ok: bool) {
	_ = e.drv.procs.cuCtxSetCurrent(e.drv.ctx)
	if B <= 0 || B > e.max_batch || S <= 0 || S > MAX_SEQ_LEN || W <= 0 || W > MAX_SEQ_LEN || Q <= 0 || Q > e.max_q {
		return nil, nil, nil, nil, nil, false
	}
	if len(input_ids) != B*S || len(attn_mask) != B*S || len(word_idx) != B*W || len(word_mask) != B*W ||
	   len(query_idx) != B*Q || len(query_mask) != B*Q || len(num_words) != B {
		return nil, nil, nil, nil, nil, false
	}
	BS := B * S
	BW := B * W
	BQ := B * Q

	// Gather each microbatch's active token rows from the off-VRAM vocabulary.
	if e.is_v8 {
		dst_q8 := ([^]i8)(e.h_stage_emb)[:BS * HIDDEN_SIZE]
		dst_sc := ([^]f32)(e.h_stage_scales)[:BS]
		for t := 0; t < BS; t += 1 {
			tid := int(input_ids[t])
			if tid < 0 || tid >= VOCAB_ROWS do tid = 3
			copy(dst_q8[t * HIDDEN_SIZE:(t + 1) * HIDDEN_SIZE], e.crystal.vocab_q8[tid * HIDDEN_SIZE:(tid + 1) * HIDDEN_SIZE])
			dst_sc[t] = e.crystal.vocab_q8_scales[tid]
		}
		_ = e.drv.procs.cuMemcpyHtoDAsync_v2(e.d_stage_emb, e.h_stage_emb, u64(BS * HIDDEN_SIZE), e.drv.stream)
		_ = e.drv.procs.cuMemcpyHtoDAsync_v2(e.d_stage_scales, e.h_stage_scales, u64(BS * 4), e.drv.stream)
	} else {
		dst_f16 := ([^]u16)(e.h_stage_emb)[:BS * HIDDEN_SIZE]
		for t := 0; t < BS; t += 1 {
			tid := int(input_ids[t])
			if tid < 0 || tid >= VOCAB_ROWS do tid = 3
			copy(dst_f16[t * HIDDEN_SIZE:(t + 1) * HIDDEN_SIZE], e.crystal.vocab_f16[tid * HIDDEN_SIZE:(tid + 1) * HIDDEN_SIZE])
		}
		_ = e.drv.procs.cuMemcpyHtoDAsync_v2(e.d_stage_emb, e.h_stage_emb, u64(BS * HIDDEN_SIZE * 2), e.drv.stream)
	}

	copy(([^]i32)(e.h_attn_mask)[:BS], attn_mask)
	copy(([^]i32)(e.h_word_idx)[:BW], word_idx)
	copy(([^]i32)(e.h_word_mask)[:BW], word_mask)
	copy(([^]i32)(e.h_query_idx)[:BQ], query_idx)
	copy(([^]i32)(e.h_query_mask)[:BQ], query_mask)
	copy(([^]i32)(e.h_num_words)[:B], num_words)

	_ = e.drv.procs.cuMemcpyHtoDAsync_v2(e.d_attn_mask, e.h_attn_mask, u64(BS * 4), e.drv.stream)
	_ = e.drv.procs.cuMemcpyHtoDAsync_v2(e.d_word_idx, e.h_word_idx, u64(BW * 4), e.drv.stream)
	_ = e.drv.procs.cuMemcpyHtoDAsync_v2(e.d_word_mask, e.h_word_mask, u64(BW * 4), e.drv.stream)
	_ = e.drv.procs.cuMemcpyHtoDAsync_v2(e.d_query_idx, e.h_query_idx, u64(BQ * 4), e.drv.stream)
	_ = e.drv.procs.cuMemcpyHtoDAsync_v2(e.d_query_mask, e.h_query_mask, u64(BQ * 4), e.drv.stream)
	_ = e.drv.procs.cuMemcpyHtoDAsync_v2(e.d_num_words, e.h_num_words, u64(B * 4), e.drv.stream)

	launched := false
	if e.enable_graphs {
		if cg, gok := find_or_capture_graph(e, Graph_Key{b = B, s = S, w = W, q = Q}); gok {
			if e.drv.procs.cuGraphLaunch(cg.exec, e.drv.stream) == CUDA_SUCCESS {
				launched = true
			}
		}
	}
	if !launched {
		if !gpu_record_forward_kernels(e, B, S, W, Q) {
			return nil, nil, nil, nil, nil, false
		}
	}

	_ = e.drv.procs.cuMemcpyDtoHAsync_v2(e.h_pair_logits, e.d_bh_pair_logits, u64(BQ * POOL_SIZE * 4), e.drv.stream)
	_ = e.drv.procs.cuMemcpyDtoHAsync_v2(e.h_null_logits, e.d_bh_null_logits, u64(BQ * 4), e.drv.stream)
	_ = e.drv.procs.cuMemcpyDtoHAsync_v2(e.h_cand_s, e.d_bh_cand_s, u64(B * POOL_SIZE * 4), e.drv.stream)
	_ = e.drv.procs.cuMemcpyDtoHAsync_v2(e.h_cand_e, e.d_bh_cand_e, u64(B * POOL_SIZE * 4), e.drv.stream)
	_ = e.drv.procs.cuMemcpyDtoHAsync_v2(e.h_cand_v, e.d_bh_cand_v, u64(B * POOL_SIZE), e.drv.stream)
	if len(hidden_out) >= BS * HIDDEN_SIZE {
		_ = e.drv.procs.cuMemcpyDtoHAsync_v2(raw_data(hidden_out), e.d_hidden_f32, u64(BS * HIDDEN_SIZE * 4), e.drv.stream)
	}
	if e.drv.procs.cuStreamSynchronize(e.drv.stream) != CUDA_SUCCESS {
		return nil, nil, nil, nil, nil, false
	}

	return ([^]f32)(e.h_pair_logits)[:BQ * POOL_SIZE],
		([^]f32)(e.h_null_logits)[:BQ],
		([^]i32)(e.h_cand_s)[:B * POOL_SIZE],
		([^]i32)(e.h_cand_e)[:B * POOL_SIZE],
		([^]u8)(e.h_cand_v)[:B * POOL_SIZE],
		true
}

// B=1 compatibility entrypoint. It uses the same generalized launch path as microbatches.
gpu_engine_forward_single :: proc(
	e: ^Gpu_Engine,
	input_ids: []i32,
	attn_mask: []i32,
	word_idx: []i32,
	word_mask: []i32,
	query_idx: []i32,
	query_mask: []i32,
	num_words: int,
	bucket: int,
	hidden_out: []f32 = nil,
) -> (pair_logits: []f32, null_logits: []f32, cand_s: []i32, cand_e: []i32, cand_v: []u8, ok: bool) {
	nw := [1]i32{i32(num_words)}
	return gpu_engine_forward_batch(e, 1, len(input_ids), bucket, len(query_idx), input_ids, attn_mask,
		word_idx, word_mask, query_idx, query_mask, nw[:], hidden_out)
}

// Per-query Weighted Interval Scheduling (exact Flat overlap policy from overlap.rs) + stable global sort.
decode_flat_mentions :: proc(
	text: string,
	labels: []string,
	words: []Word_Token,
	pair_logits: []f32,
	null_logits: []f32,
	cand_s: []i32,
	cand_e: []i32,
	cand_v: []u8,
	threshold: f32,
	use_abstention: bool,
	s: ^Ner_Scratch,
) {
	clear(&s.results)
	nw := len(words)
	Q := len(labels)

	for qi := 0; qi < Q; qi += 1 {
		base := qi * POOL_SIZE
		if use_abstention {
			best := f32(-1e30)
			for ci := 0; ci < POOL_SIZE; ci += 1 {
				if cand_v[ci] != 0 && pair_logits[base + ci] > best {
					best = pair_logits[base + ci]
				}
			}
			if null_logits[qi] > best do continue
		}

		clear(&s.cand_tmp)
		for ci := 0; ci < POOL_SIZE; ci += 1 {
			if cand_v[ci] == 0 do continue
			sw := int(cand_s[ci])
			ew := int(cand_e[ci])
			if ew <= sw || ew > nw do continue
			logit := pair_logits[base + ci]
			score := f32(1.0 / (1.0 + math.exp(-f64(logit))))
			if score < threshold do continue
			sb := words[sw].start_byte
			eb := words[ew - 1].end_byte
			append(&s.cand_tmp, Mention{
				text = text[sb:eb],
				label = labels[qi],
				score = score,
				start_byte = sb,
				end_byte = eb,
				word_start = u16(sw),
				word_end = u16(ew),
				query_id = u16(qi),
			})
		}

		n := len(s.cand_tmp)
		if n == 0 do continue
		if n == 1 {
			append(&s.results, s.cand_tmp[0])
			continue
		}

		// Sort by (end_byte asc, start_byte asc, label asc)
		slice.sort_by(s.cand_tmp[:], proc(a, b: Mention) -> bool {
			if a.end_byte != b.end_byte do return a.end_byte < b.end_byte
			if a.start_byte != b.start_byte do return a.start_byte < b.start_byte
			return a.label < b.label
		})

		resize(&s.wis_p, n)
		resize(&s.wis_dp, n)
		resize(&s.wis_take, n)
		for i := 0; i < n; i += 1 {
			si := s.cand_tmp[i].start_byte
			pi := -1
			for j := i - 1; j >= 0; j -= 1 {
				if s.cand_tmp[j].end_byte <= si {
					pi = j
					break
				}
			}
			s.wis_p[i] = pi
		}
		for i := 0; i < n; i += 1 {
			w := f64(s.cand_tmp[i].score)
			pi := s.wis_p[i]
			inc := w + (pi >= 0 ? s.wis_dp[pi] : 0.0)
			exc := (i > 0) ? s.wis_dp[i - 1] : 0.0
			if inc > exc {
				s.wis_dp[i] = inc
				s.wis_take[i] = true
			} else {
				s.wis_dp[i] = exc
				s.wis_take[i] = false
			}
		}

		idx := n - 1
		for idx >= 0 {
			if s.wis_take[idx] {
				append(&s.results, s.cand_tmp[idx])
				idx = s.wis_p[idx]
			} else {
				idx -= 1
			}
		}
	}

	slice.sort_by(s.results[:], proc(a, b: Mention) -> bool {
		if a.score != b.score do return a.score > b.score
		if a.word_start != b.word_start do return a.word_start < b.word_start
		if a.word_end != b.word_end do return a.word_end < b.word_end
		return a.label < b.label
	})
}

gpu_extract :: proc(
	e: ^Gpu_Engine,
	text: string,
	labels: []string,
	s: ^Ner_Scratch,
	threshold: f32 = 0.5,
	use_abstention := true,
	pad_seq_to: int = 0,
) -> ([]Mention, bool) {
	_, _, num_words, bucket := pack_window(&e.crystal.tok, text, labels, s, pad_seq_to)
	if num_words == 0 {
		clear(&s.results)
		return s.results[:], true
	}
	pl, nl, cs, ce, cv, ok := gpu_engine_forward_single(
		e, s.input_ids[:], s.attn_mask[:], s.word_idx[:], s.word_mask[:],
		s.query_idx[:], s.query_mask[:], num_words, bucket,
	)
	if !ok do return nil, false
	decode_flat_mentions(text, labels, s.words[:], pl, nl, cs, ce, cv, threshold, use_abstention, s)
	return s.results[:], true
}
