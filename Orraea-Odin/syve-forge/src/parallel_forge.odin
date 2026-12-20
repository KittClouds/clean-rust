package syve_forge

import "core:mem"
import "core:os"
import "core:slice"
import "core:thread"
import "core:time"
import sy "../../syve/src"
import sw "../../syve-weave/src"

MAX_FORGE_WORKERS :: 8

Count_Fields_Task :: struct {
	docs:       []sw.Weave_Doc_Input,
	field_lens: [][sy.MAX_FIELDS]u32,
	start_i:    int,
	end_i:      int,
}

count_fields_worker :: proc(t: ^Count_Fields_Task) {
	for i in t.start_i ..< t.end_i {
		t.field_lens[i] = count_doc_fields_fast(t.docs[i])
	}
}

Lex_Shard_Task :: struct {
	docs:       []sw.Weave_Doc_Input,
	order:      []Sort_Doc_Item,
	opts:       sw.Weave_Build_Options,
	d_start:    int,
	d_end:      int,
	est_bytes:  int,
	vt:         Vocab_Table,
	sa:         Slab_Arena,
}

lex_shard_worker :: proc(t: ^Lex_Shard_Task) {
	n_slice := t.d_end - t.d_start
	vocab_init(&t.vt, max(512, n_slice * 2))
	slab_arena_init(&t.sa, max(16384, t.est_bytes / 2), max(512, n_slice * 2))

	dt: Doc_TF_Table
	doc_tf_init(&dt, 2048)
	defer doc_tf_destroy(&dt)

	low_buf: [sw.MAX_TOK_LEN]u8

	emit_lit :: proc(
		raw: string, f: int,
		src_i, win_s, win_e, tok_seq: u32,
		vt: ^Vocab_Table, dt: ^Doc_TF_Table, sa: ^Slab_Arena,
		low_buf: ^[sw.MAX_TOK_LEN]u8,
	) {
		lit_h, low_len := hash_lowered_and_write(raw, low_buf)
		if low_len == 0 do return
		order_k := (u64(src_i) << 32) | u64(tok_seq)
		lit_i, is_new := vocab_get_or_insert(vt, lit_h, sw.NS_LITERAL, low_buf[:low_len], order_k, src_i, u8(f), win_s, win_e)
		if is_new {
			slab_ensure_terms(sa, int(lit_i) + 1)
		}
		doc_tf_add(dt, lit_i, f)
	}

	for int_i in t.d_start ..< t.d_end {
		src_i := t.order[int_i].src_i
		d := &t.docs[src_i]
		doc_tf_begin(&dt, len(t.vt.terms) + 64)
		tok_seq: u32 = 0
		for f in 0 ..< sy.MAX_FIELDS {
			txt := d.fields[f]
			pos := 0
			for {
				sp_s, sp_e, has_hy, _, _, _, ok := next_token_lut(txt, &pos)
				if !ok do break
				raw := txt[sp_s:sp_e]
				emit_lit(raw, f, src_i, u32(sp_s), u32(sp_e), tok_seq, &t.vt, &dt, &t.sa, &low_buf)
				tok_seq += 1
				if has_hy {
					p_start := 0
					for pi := 0; pi <= len(raw); pi += 1 {
						if pi == len(raw) || raw[pi] == '-' {
							if pi > p_start {
								emit_lit(raw[p_start:pi], f, src_i, u32(sp_s + p_start), u32(sp_s + pi), tok_seq, &t.vt, &dt, &t.sa, &low_buf)
								tok_seq += 1
							}
							p_start = pi + 1
						}
					}
				}
			}
		}
		did := u32(int_i)
		for e in dt.entries {
			slab_push_posting(&t.sa, e.term_id, did, e.tf)
		}
	}
}

// Track which shards contain each global literal (sorted shard 0..P-1)
Global_Lit_Meta :: struct {
	hash64:      u64,
	df:          u32,
	ctf:         u64,
	shard_heads: [MAX_FORGE_WORKERS]u32, // local Slab_Term head_off per shard, or INVALID_OFFSET
}

Multi_Aux_Global :: struct {
	h:        u64,
	bi:       u32,
	tid:      u32,
	est_df:   u64,
}

Pack_Term_Task :: struct {
	core:            ^sy.Syve_Index,
	scorer:          sy.Scorer_Kind,
	n_lit:           int,
	shards:          []^Lex_Shard_Task,
	lit_metas:       []Global_Lit_Meta,
	multi_aux:       []Multi_Aux_Global,
	aux_buckets:     []Aux_Bucket_B2,
	aux_nodes:       []Aux_Node,
	t_start:         int,
	t_end:           int,
	// Shared disjoint output arrays indexed by ti
	m_slgd:          []f32,
	m_bspl:          []f32,
	m_qld:           []f32,
	m_olxq:          []f32,
	m_zfb:           []f32,
	// Worker-local packed outputs
	w_blocks:        [dynamic]sy.Posting_Block_Header,
	w_arena:         [dynamic]u8,
	w_hints:         [dynamic]Tracked_Block_Hint,
	boundary_repacks: u32,
	block_base:      u32,
	arena_base:      u32,
}

pack_terms_worker :: proc(t: ^Pack_Term_Task) {
	est_post := 0
	for ti in t.t_start ..< t.t_end {
		if ti < t.n_lit {
			est_post += int(t.lit_metas[ti].df)
		} else {
			est_post += int(t.multi_aux[ti - t.n_lit].est_df)
		}
	}
	n_local_terms := max(1, t.t_end - t.t_start)
	t.w_blocks = make([dynamic]sy.Posting_Block_Header, 0, max(16, est_post / 64 + n_local_terms))
	t.w_arena = make([dynamic]u8, 0, max(1024, est_post * 2))
	t.w_hints = make([dynamic]Tracked_Block_Hint, 0, max(16, est_post / 64 + n_local_terms))

	p_count := len(t.shards)
	cursors: [MAX_FORGE_WORKERS]Slab_Cursor
	k_cursors := make([dynamic]Slab_Cursor, 0, 16)
	defer delete(k_cursors)
	merge_scratch := make([dynamic]B1_Posting, 0, 1024)
	defer delete(merge_scratch)
	blk_docs:    [sy.BLOCK_SIZE]u32
	blk_tfs_enc: [sy.BLOCK_SIZE][sy.MAX_FIELDS]u16

	for ti in t.t_start ..< t.t_end {
		if ti < t.n_lit {
			lm := &t.lit_metas[ti]
			tm := make_term_meta(lm.hash64, lm.df, lm.ctf, u32(len(t.w_blocks)), t.core.num_docs, t.core.total_tokens)
			cn := 0
			for si in 0 ..< p_count {
				ho := lm.shard_heads[si]
				if ho != INVALID_OFFSET {
					cursors[cn] = slab_cursor_init(&t.shards[si].sa, ho)
					cn += 1
				}
			}
			max_t_ib, max_t_mlm, rep := pack_blocks_from_cursors(t.core, cursors[:cn], &tm, &t.w_blocks, &t.w_arena, &t.w_hints, t.scorer)
			t.boundary_repacks += rep
			tm.block_count = u32(len(t.w_blocks)) - tm.first_block
			t.core.terms[ti] = tm

			t.m_slgd[ti] = sy.score_slgd_from_t(max_t_ib, &tm)
			t.m_bspl[ti] = sy.score_bspl_from_t(max_t_ib, &tm)
			t.m_qld[ti]  = sy.fast_log2_f32(1.0 + max_t_mlm * tm.inv_prob_c) if max_t_mlm > 0 else f32(0.0)
			if t.m_qld[ti] < 0 do t.m_qld[ti] = 0.0
			t.m_olxq[ti] = sy.score_oslgd_from_t(max_t_ib, &tm)
			t.m_zfb[ti]  = sy.score_zfspl_from_t(max_t_ib, &tm, t.core.zfspl_k0)
		} else {
			ma := &t.multi_aux[ti - t.n_lit]
			b := &t.aux_buckets[ma.bi]
			clear(&k_cursors)
			p := b.head
			for p != INVALID_TERM_ID {
				lit_i := t.aux_nodes[p].shard_or_lit
				lm := &t.lit_metas[lit_i]
				// Collect each shard cursor of this literal (or we can merge across all shards directly since shards are disjoint in doc_id, OR pack per-shard? Notice: within each lit_i, only 1 shard has a given doc_id, AND cursors from shard s1 vs s2 for different literals are STILL strictly disjoint/sorted if chained or read per-lit! Easiest exact k-way: chain shard cursors? Better: concatenate shards for lit_i? Actually each shard for lit_i is a sorted stream too — pushing all (lit_i, shard_s) cursors into k_cursors STILL satisfies monotonically increasing doc_id per cursor! Wait: MAX 8 shards * surfaces, k_cursors stays tiny!)
				for si in 0 ..< p_count {
					ho := lm.shard_heads[si]
					if ho != INVALID_OFFSET {
						append(&k_cursors, slab_cursor_init(&t.shards[si].sa, ho))
					}
				}
				p = t.aux_nodes[p].next
			}
			df_u32, ctf_u64 := kway_merge_into_scratch(k_cursors[:], &merge_scratch)
			tm := make_term_meta(ma.h, df_u32, ctf_u64, u32(len(t.w_blocks)), t.core.num_docs, t.core.total_tokens)

			max_t_ib, max_t_mlm: f32 = 0.0, 0.0
			mp := merge_scratch[:]
			pos := 0
			for pos < len(mp) {
				cnt := min(sy.BLOCK_SIZE, len(mp) - pos)
				bmax_neg := f32(-1.0e30)
				acl_or: u64 = 0
				active_mask: u8 = 0
				for s in 0 ..< cnt {
					mp_s := mp[pos + s]
					blk_docs[s] = mp_s.doc_id
					blk_tfs_enc[s] = mp_s.tf
					for f in 0 ..< sy.MAX_FIELDS do if mp_s.tf[f] != 0 do active_mask |= (u8(1) << u8(f))
					dh := &t.core.docs_hot[mp_s.doc_id]
					acl_or |= dh.acl_mask
					if dh.log2_beta > bmax_neg do bmax_neg = dh.log2_beta
				}
				if bmax_neg < -1.0e20 do bmax_neg = 0.0
				hdr: sy.Posting_Block_Header
				sy.encode_posting_block(&t.w_arena, blk_docs[:cnt], blk_tfs_enc[:cnt], &hdr)
				hdr.bmax_neg_prior = bmax_neg
				hdr.block_acl_mask_or = acl_or

				hint: Tracked_Block_Hint
				blk_max_tib: f32 = -1.0
				blk_max_tmlm: f32 = -1.0
				for s in 0 ..< cnt {
					dh := &t.core.docs_hot[blk_docs[s]]
					t_ib := compute_t_ib_tfs(dh, blk_tfs_enc[s], active_mask)
					t_mlm := compute_t_mlm_tfs(t.core, dh, blk_tfs_enc[s], active_mask)
					if t_ib > max_t_ib do max_t_ib = t_ib
					if t_mlm > max_t_mlm do max_t_mlm = t_mlm
					if t_ib > blk_max_tib { blk_max_tib = t_ib; hint.slot_gib = u8(s) }
					if t_mlm > blk_max_tmlm { blk_max_tmlm = t_mlm; hint.slot_glm = u8(s) }
				}
				if hint.slot_gib != hint.slot_glm {
					hint.needs_rescan = true
				} else {
					gib := eval_ib_component(blk_max_tib, &tm, t.scorer, t.core.zfspl_k0)
					glm := sy.fast_log2_f32(1.0 + blk_max_tmlm * tm.inv_prob_c) if blk_max_tmlm > 0 else f32(0.0)
					if glm < 0 do glm = 0.0
					hint.g_ib_max = gib
					hint.g_lm_max = glm
				}
				append(&t.w_blocks, hdr)
				append(&t.w_hints, hint)
				pos += cnt
			}
			tm.block_count = u32(len(t.w_blocks)) - tm.first_block
			t.core.terms[ti] = tm
			t.m_slgd[ti] = sy.score_slgd_from_t(max_t_ib, &tm)
			t.m_bspl[ti] = sy.score_bspl_from_t(max_t_ib, &tm)
			t.m_qld[ti]  = sy.fast_log2_f32(1.0 + max_t_mlm * tm.inv_prob_c) if max_t_mlm > 0 else f32(0.0)
			if t.m_qld[ti] < 0 do t.m_qld[ti] = 0.0
			t.m_olxq[ti] = sy.score_oslgd_from_t(max_t_ib, &tm)
			t.m_zfb[ti]  = sy.score_zfspl_from_t(max_t_ib, &tm, t.core.zfspl_k0)
		}
	}
}

finalize_worker :: proc(t: ^Pack_Term_Task) {
	core := t.core
	// Copy worker arena bytes into exact global slice
	if len(t.w_arena) > 0 {
		mem.copy(&core.arena[t.arena_base], &t.w_arena[0], len(t.w_arena))
	}

	is_fused := t.scorer == .LXQ_Plus || t.scorer == .BXQ_Plus || t.scorer == .O_LXQ_Plus || t.scorer == .ZF_BXQ_Plus
	k_scale: f32 = 0.0
	#partial switch t.scorer {
	case .LXQ_Plus:    k_scale = core.kappa_lxq
	case .BXQ_Plus:    k_scale = core.kappa_bxq
	case .O_LXQ_Plus:  k_scale = core.kappa_olxq
	case .ZF_BXQ_Plus: k_scale = core.kappa_zfbxq
	}
	need_full_fallback := t.scorer == .DPH_F || t.scorer == .O_ZFX

	blk_docs: [sy.BLOCK_SIZE]u32
	blk_tfs:  [sy.MAX_FIELDS][sy.BLOCK_SIZE]u16

	for ti in t.t_start ..< t.t_end {
		tm := &core.terms[ti]
		local_first := tm.first_block
		global_first := t.block_base + local_first
		tm.first_block = global_first
		term_max: f32 = 0.0

		for bi in 0 ..< tm.block_count {
			lbi := local_first + bi
			gbi := global_first + bi
			hdr := t.w_blocks[lbi]
			hdr.payload_offset += t.arena_base
			h := &t.w_hints[lbi]
			blk_max: f32 = 0.0
			if need_full_fallback || (is_fused && h.needs_rescan) {
				n := sy.decode_posting_block(core.arena, &hdr, &blk_docs, &blk_tfs)
				for slot in 0 ..< n {
					g := sy.score_posting(core, blk_docs[slot], &blk_tfs, slot, hdr.active_fields_mask, tm, t.scorer)
					if g > blk_max do blk_max = g
				}
			} else if t.scorer == .MLM_QLD_Bits {
				blk_max = h.g_lm_max if h.g_lm_max > 0 else 0.0
			} else if is_fused {
				g := (1.0 - sy.FUSION_ETA) * h.g_ib_max + sy.FUSION_ETA * k_scale * h.g_lm_max
				blk_max = g if g > 0 else 0.0
			} else {
				blk_max = h.g_ib_max if h.g_ib_max > 0 else 0.0
			}
			hdr.block_max_gain = sy.next_up_ulps_f32(blk_max, 2)
			if hdr.block_max_gain > term_max do term_max = hdr.block_max_gain
			core.blocks[gbi] = hdr
		}
		tm.max_impact = sy.next_up_ulps_f32(term_max, 2)
	}
}

make_worker_ctx :: #force_inline proc() -> (c: type_of(context)) {
	c = context
	c.temp_allocator = mem.panic_allocator()
	return c
}

resolve_worker_count :: proc(requested: int, n_docs: int) -> int {
	if n_docs <= 1 do return 1
	p := requested
	if p <= 0 {
		p = min(MAX_FORGE_WORKERS, max(1, os.get_processor_core_count()))
	}
	return max(1, min(p, min(MAX_FORGE_WORKERS, n_docs)))
}

// ── B3 / B4 Unified Parallel Cold Builder ─────────────────────────────────────
// Produces byte-identical results across P = 1, 2, 4, 8!
// When compat_map == true (B3_Parallel_Compat), populates wi.ns_term_map so it can drop into syve-weave directly.
// When compat_map == false (B4_Parallel_ZeroParse), skips ns_term_map allocation completely and exposes Flat_Term_Table.

b3_build_index_core :: proc(
	docs:       []sw.Weave_Doc_Input,
	weights:    [sy.MAX_FIELDS]f32,
	scorer:     sy.Scorer_Kind,
	opts:       sw.Weave_Build_Options,
	workers_in: int,
	compat_map: bool,
) -> (fi: Forge_Index, stats: Forge_Stats) {
	t_total := time.now()
	n_docs := len(docs)
	if n_docs == 0 {
		fi.wi = sw.weave_build_index(docs, weights, scorer, opts)
		fi.is_compat = compat_map
		return fi, stats
	}

	p_cnt := resolve_worker_count(workers_in, n_docs)
	stats.workers_used = p_cnt
	stats.shard_count = p_cnt
	wctx := make_worker_ctx()

	// ── Stage 1: Parallel field token counting & deterministic pre-sort ─────────
	t0 := time.now()
	field_lens := make([][sy.MAX_FIELDS]u32, n_docs)
	defer delete(field_lens)

	if p_cnt == 1 {
		for i in 0 ..< n_docs do field_lens[i] = count_doc_fields_fast(docs[i])
	} else {
		cf_tasks := make([]Count_Fields_Task, p_cnt)
		defer delete(cf_tasks)
		threads := make([]^thread.Thread, p_cnt)
		defer delete(threads)
		step := (n_docs + p_cnt - 1) / p_cnt
		spawned := 0
		for wi in 0 ..< p_cnt {
			s := wi * step
			if s >= n_docs do break
			e := min(n_docs, s + step)
			cf_tasks[wi] = Count_Fields_Task{docs = docs, field_lens = field_lens, start_i = s, end_i = e}
			threads[spawned] = thread.create_and_start_with_poly_data(&cf_tasks[wi], count_fields_worker, wctx)
			spawned += 1
		}
		thread.join_multiple(..threads[:spawned])
		for ti in 0 ..< spawned do thread.destroy(threads[ti])
	}

	core, order := presort_and_init_docs(docs, field_lens, weights, scorer, opts.syve_cfg)
	defer delete(order)
	stats.t_presort_ms = time.duration_milliseconds(time.since(t0))

	// ── Stage 2: Balanced contiguous-doc_id sharded parallel lexing -> Slab_Arena ──
	t1 := time.now()
	// Balance shard doc spans by cumulative token count so worker threads finish evenly!
	doc_bytes := make([]int, n_docs)
	defer delete(doc_bytes)
	tot_doc_bytes: int = 0
	for int_i in 0 ..< n_docs {
		d := &docs[order[int_i].src_i]
		b := 0
		for f in 0 ..< sy.MAX_FIELDS do b += len(d.fields[f])
		doc_bytes[int_i] = max(1, b)
		tot_doc_bytes += doc_bytes[int_i]
	}

	shard_tasks := make([]Lex_Shard_Task, p_cnt)
	shard_ptrs  := make([]^Lex_Shard_Task, p_cnt)
	defer {
		for wi in 0 ..< p_cnt {
			vocab_destroy(&shard_tasks[wi].vt)
			slab_arena_destroy(&shard_tasks[wi].sa)
		}
		delete(shard_tasks)
		delete(shard_ptrs)
	}

	{
		cur_d := 0
		target_per := max(1, (tot_doc_bytes + p_cnt - 1) / p_cnt)
		for wi in 0 ..< p_cnt {
			s := cur_d
			w_bytes := 0
			if wi == p_cnt - 1 {
				cur_d = n_docs
				for k in s ..< cur_d do w_bytes += doc_bytes[k]
			} else {
				rem_workers := p_cnt - wi - 1
				for cur_d < n_docs - rem_workers && w_bytes < target_per {
					w_bytes += doc_bytes[cur_d]
					cur_d += 1
				}
				if cur_d == s && cur_d < n_docs {
					w_bytes += doc_bytes[cur_d]
					cur_d += 1
				}
			}
			shard_tasks[wi] = Lex_Shard_Task{
				docs      = docs,
				order     = order,
				opts      = opts,
				d_start   = s,
				d_end     = cur_d,
				est_bytes = w_bytes,
			}
			shard_ptrs[wi] = &shard_tasks[wi]
		}
	}

	if p_cnt == 1 {
		lex_shard_worker(&shard_tasks[0])
	} else {
		threads := make([]^thread.Thread, p_cnt)
		defer delete(threads)
		for wi in 0 ..< p_cnt {
			threads[wi] = thread.create_and_start_with_poly_data(&shard_tasks[wi], lex_shard_worker, wctx)
		}
		thread.join_multiple(..threads[:])
		for ti in 0 ..< p_cnt do thread.destroy(threads[ti])
	}
	for wi in 0 ..< p_cnt do stats.slab_bytes_peak += u64(len(shard_tasks[wi].sa.buf))
	stats.t_shard_lex_ms = time.duration_milliseconds(time.since(t1))

	// ── Stage 3: Deterministic Global Literal Merge (Shard 0 .. P-1) ─────────────
	t2 := time.now()
	sum_shard_lits := 0
	for wi in 0 ..< p_cnt {
		sum_shard_lits += len(shard_tasks[wi].vt.terms)
	}

	g_vt: Vocab_Table
	vocab_init(&g_vt, max(4096, sum_shard_lits * 2))
	defer vocab_destroy(&g_vt)

	lit_metas := make([dynamic]Global_Lit_Meta, 0, max(256, sum_shard_lits))
	defer delete(lit_metas)

	for wi in 0 ..< p_cnt {
		sh := &shard_tasks[wi]
		for sterm, li in sh.vt.terms {
			kslice := sh.vt.arena.data[sterm.key_off : sterm.key_off + u32(sterm.key_len)]
			gid, is_new := vocab_get_or_insert(&g_vt, sterm.hash64, sw.NS_LITERAL, kslice, sterm.first_order, sterm.win_src_i, sterm.win_field, sterm.win_start, sterm.win_end)
			if is_new {
				gm := Global_Lit_Meta{hash64 = sterm.hash64}
				for s in 0 ..< MAX_FORGE_WORKERS do gm.shard_heads[s] = INVALID_OFFSET
				append(&lit_metas, gm)
			}
			slab_t := &sh.sa.terms[li]
			gm := &lit_metas[gid]
			gm.df += slab_t.df
			gm.ctf += slab_t.ctf
			gm.shard_heads[wi] = slab_t.head_off
		}
	}
	stats.t_vocab_merge_ms = time.duration_milliseconds(time.since(t2))

	// ── Stage 4: Deferred Vocabulary-Level M04.2b + COMPOUND_V02 Aux Bucketing ──
	t3 := time.now()
	n_lit := len(g_vt.terms)
	weave_idx := sw.Weave_Index{
		literal_terms = u32(n_lit),
		opts          = opts,
	}
	if compat_map {
		weave_idx.ns_term_map = make(map[u64]u32, max(16, n_lit * 2))
		for term, li in g_vt.terms {
			weave_idx.ns_term_map[term.hash64] = u32(li)
		}
	}

	aux_cap := 64
	need_aux := (n_lit * 2 + 16) * 2
	for aux_cap < need_aux do aux_cap <<= 1
	aux_map_slot := make([]u32, aux_cap)
	for &s in aux_map_slot do s = INVALID_TERM_ID
	defer delete(aux_map_slot)
	aux_mask := u64(aux_cap - 1)

	aux_buckets := make([dynamic]Aux_Bucket_B2, 0, max(64, n_lit / 2))
	defer delete(aux_buckets)
	aux_nodes := make([dynamic]Aux_Node, 0, max(64, n_lit))
	defer delete(aux_nodes)

	add_aux_g :: proc(
		aux_map_slot: []u32, aux_mask: u64,
		aux_buckets: ^[dynamic]Aux_Bucket_B2, aux_nodes: ^[dynamic]Aux_Node,
		h: u64, ns: u8, koff: u32, klen: u16, lit_i: u32,
	) {
		idx := h & aux_mask
		bi := INVALID_TERM_ID
		for {
			cur := aux_map_slot[idx]
			if cur == INVALID_TERM_ID {
				bi = u32(len(aux_buckets^))
				aux_map_slot[idx] = bi
				append(aux_buckets, Aux_Bucket_B2{h = h, ns = ns, key_off = koff, key_len = klen, head = INVALID_TERM_ID})
				break
			}
			if aux_buckets[cur].h == h { bi = cur; break }
			idx = (idx + 1) & aux_mask
		}
		b := &aux_buckets[bi]
		p := b.head
		for p != INVALID_TERM_ID {
			if aux_nodes[p].shard_or_lit == lit_i do return
			p = aux_nodes[p].next
		}
		ni := u32(len(aux_nodes^))
		append(aux_nodes, Aux_Node{shard_or_lit = lit_i, next = b.head})
		b.head = ni
		b.count += 1
	}

	sep_buf:  [sw.MAX_TOK_LEN]u8
	fus_buf:  [sw.MAX_TOK_LEN]u8
	stem_buf: [sw.MAX_TOK_LEN]u8
	for term, li in g_vt.terms {
		raw := docs[term.win_src_i].fields[term.win_field][term.win_start : term.win_end]
		if opts.enable_compound_v02 && sw.is_compound_identifier(raw) {
			sn_len := sw.write_sep_normalized(raw, &sep_buf)
			if sn_len > 0 {
				add_aux_g(aux_map_slot, aux_mask, &aux_buckets, &aux_nodes, sw.ns_hash64(sw.NS_SEP_NORM, sep_buf[:sn_len]), sw.NS_SEP_NORM, term.key_off, term.key_len, u32(li))
			}
			fu_len := sw.write_fused_canonical(raw, &fus_buf)
			if fu_len > 0 {
				add_aux_g(aux_map_slot, aux_mask, &aux_buckets, &aux_nodes, sw.ns_hash64(sw.NS_FUSED, fus_buf[:fu_len]), sw.NS_FUSED, term.key_off, term.key_len, u32(li))
			}
		} else if opts.enable_stemming {
			if st_len, elig := sw.stem_ascii_inflection(raw, &stem_buf); elig {
				add_aux_g(aux_map_slot, aux_mask, &aux_buckets, &aux_nodes, sw.ns_hash64(sw.NS_STEM, stem_buf[:st_len]), sw.NS_STEM, term.key_off, term.key_len, u32(li))
			}
		}
	}

	Aux_Key_Pair :: struct { h: u64, bi: u32 }
	aux_pairs := make([]Aux_Key_Pair, len(aux_buckets))
	defer delete(aux_pairs)
	for i in 0 ..< len(aux_buckets) do aux_pairs[i] = Aux_Key_Pair{h = aux_buckets[i].h, bi = u32(i)}
	slice.sort_by(aux_pairs, proc(a, b: Aux_Key_Pair) -> bool { return a.h < b.h })

	multi_aux := make([dynamic]Multi_Aux_Global, 0, len(aux_pairs) / 2 + 1)
	defer delete(multi_aux)
	flat_aux := make([dynamic]struct { h: u64, ns: u8, key_off: u32, key_len: u16, tid: u32 }, 0, len(aux_pairs))
	defer delete(flat_aux)

	for ap in aux_pairs {
		b := &aux_buckets[ap.bi]
		if b.count == 1 {
			lit0 := aux_nodes[b.head].shard_or_lit
			if compat_map do weave_idx.ns_term_map[b.h] = lit0
			append(&flat_aux, struct { h: u64, ns: u8, key_off: u32, key_len: u16, tid: u32 }{b.h, b.ns, b.key_off, b.key_len, lit0})
			if b.ns == sw.NS_STEM do weave_idx.stem_alias_count += 1
			else do weave_idx.compound_aliases += 1
			continue
		}
		tid := u32(n_lit + len(multi_aux))
		if compat_map do weave_idx.ns_term_map[b.h] = tid
		est_df: u64 = 0
		p := b.head
		for p != INVALID_TERM_ID {
			est_df += u64(lit_metas[aux_nodes[p].shard_or_lit].df)
			p = aux_nodes[p].next
		}
		append(&multi_aux, Multi_Aux_Global{h = b.h, bi = ap.bi, tid = tid, est_df = est_df})
		append(&flat_aux, struct { h: u64, ns: u8, key_off: u32, key_len: u16, tid: u32 }{b.h, b.ns, b.key_off, b.key_len, tid})
		if b.ns == sw.NS_STEM do weave_idx.stem_merged_terms += 1
		else do weave_idx.compound_merged += 1
	}
	stats.singleton_aliases = weave_idx.stem_alias_count + weave_idx.compound_aliases
	stats.merged_aux_terms = weave_idx.stem_merged_terms + weave_idx.compound_merged
	stats.t_stem_merge_ms = time.duration_milliseconds(time.since(t3))

	// ── Stage 5: Parallel Balanced 128-Doc Block Pack + Kappas ───────────────────
	t4 := time.now()
	n_terms := n_lit + len(multi_aux)
	core.terms = make([]sy.Term_Meta, n_terms)
	m_slgd := make([]f32, n_terms); defer delete(m_slgd)
	m_bspl := make([]f32, n_terms); defer delete(m_bspl)
	m_qld  := make([]f32, n_terms); defer delete(m_qld)
	m_olxq := make([]f32, n_terms); defer delete(m_olxq)
	m_zfb  := make([]f32, n_terms); defer delete(m_zfb)

	p_term_cnt := min(p_cnt, max(1, n_terms))
	pack_tasks := make([]Pack_Term_Task, p_term_cnt)
	defer {
		for wi in 0 ..< p_term_cnt {
			delete(pack_tasks[wi].w_blocks)
			delete(pack_tasks[wi].w_arena)
			delete(pack_tasks[wi].w_hints)
		}
		delete(pack_tasks)
	}

	if n_terms > 0 {
		tot_df: u64 = 0
		for ti in 0 ..< n_terms {
			w := u64(lit_metas[ti].df) if ti < n_lit else multi_aux[ti - n_lit].est_df
			tot_df += max(u64(1), w)
		}
		cur_t := 0
		target_w := max(u64(1), (tot_df + u64(p_term_cnt) - 1) / u64(p_term_cnt))
		for wi in 0 ..< p_term_cnt {
			s := cur_t
			acc: u64 = 0
			if wi == p_term_cnt - 1 {
				cur_t = n_terms
			} else {
				rem_w := p_term_cnt - wi - 1
				for cur_t < n_terms - rem_w && acc < target_w {
					w := u64(lit_metas[cur_t].df) if cur_t < n_lit else multi_aux[cur_t - n_lit].est_df
					acc += max(u64(1), w)
					cur_t += 1
				}
				if cur_t == s && cur_t < n_terms do cur_t += 1
			}
			pack_tasks[wi] = Pack_Term_Task{
				core        = &core,
				scorer      = scorer,
				n_lit       = n_lit,
				shards      = shard_ptrs,
				lit_metas   = lit_metas[:],
				multi_aux   = multi_aux[:],
				aux_buckets = aux_buckets[:],
				aux_nodes   = aux_nodes[:],
				t_start     = s,
				t_end       = cur_t,
				m_slgd      = m_slgd,
				m_bspl      = m_bspl,
				m_qld       = m_qld,
				m_olxq      = m_olxq,
				m_zfb       = m_zfb,
			}
		}

		if p_term_cnt == 1 {
			pack_terms_worker(&pack_tasks[0])
		} else {
			threads := make([]^thread.Thread, p_term_cnt)
			defer delete(threads)
			for wi in 0 ..< p_term_cnt do threads[wi] = thread.create_and_start_with_poly_data(&pack_tasks[wi], pack_terms_worker, wctx)
			thread.join_multiple(..threads[:])
			for ti in 0 ..< p_term_cnt do thread.destroy(threads[ti])
		}
	}

	// Compute global medians for kappa_* (deterministic over value multiset)
	m_s_dyn := make([dynamic]f32, n_terms); copy(m_s_dyn[:], m_slgd); defer delete(m_s_dyn)
	m_b_dyn := make([dynamic]f32, n_terms); copy(m_b_dyn[:], m_bspl); defer delete(m_b_dyn)
	m_q_dyn := make([dynamic]f32, n_terms); copy(m_q_dyn[:], m_qld);  defer delete(m_q_dyn)
	m_o_dyn := make([dynamic]f32, n_terms); copy(m_o_dyn[:], m_olxq); defer delete(m_o_dyn)
	m_z_dyn := make([dynamic]f32, n_terms); copy(m_z_dyn[:], m_zfb);  defer delete(m_z_dyn)

	ms := median_f32_positive(&m_s_dyn)
	mb := median_f32_positive(&m_b_dyn)
	mq := median_f32_positive(&m_q_dyn)
	mo := median_f32_positive(&m_o_dyn)
	mz := median_f32_positive(&m_z_dyn)
	core.kappa_lxq   = ms / mq
	core.kappa_bxq   = mb / mq
	core.kappa_oz    = mo / mz
	core.kappa_olxq  = mo / mq
	core.kappa_zfbxq = mz / mq
	stats.t_slab_pack_ms = time.duration_milliseconds(time.since(t4))

	// ── Stage 6: Parallel Contiguous Assembly + Exact Finalize + Flat Vocab ─────
	t5 := time.now()
	total_blocks: u32 = 0
	total_arena:  u32 = 0
	for wi in 0 ..< p_term_cnt {
		pack_tasks[wi].block_base = total_blocks
		pack_tasks[wi].arena_base = total_arena
		total_blocks += u32(len(pack_tasks[wi].w_blocks))
		total_arena += u32(len(pack_tasks[wi].w_arena))
		stats.boundary_blocks_repacked += pack_tasks[wi].boundary_repacks
	}
	core.blocks = make([]sy.Posting_Block_Header, total_blocks)
	core.arena  = make([]u8, total_arena)

	if p_term_cnt == 1 {
		finalize_worker(&pack_tasks[0])
	} else {
		threads := make([]^thread.Thread, p_term_cnt)
		defer delete(threads)
		for wi in 0 ..< p_term_cnt do threads[wi] = thread.create_and_start_with_poly_data(&pack_tasks[wi], finalize_worker, wctx)
		thread.join_multiple(..threads[:])
		for ti in 0 ..< p_term_cnt do thread.destroy(threads[ti])
	}

	weave_idx.core = core
	fi.wi = weave_idx
	fi.flat_vocab = build_flat_vocab_from_table(&g_vt, flat_aux[:])
	fi.is_compat = compat_map
	stats.flat_vocab_bytes = u64(len(fi.flat_vocab.slots) * size_of(Flat_Term_Entry) + len(fi.flat_vocab.key_bytes))
	stats.arena_bytes = u64(len(core.arena))
	stats.t_finalize_ms = time.duration_milliseconds(time.since(t5))
	stats.t_total_ms = time.duration_milliseconds(time.since(t_total))
	fi.stats = stats
	return fi, stats
}
