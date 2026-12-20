package syve_forge

import "core:math/bits"
import "core:slice"
import "core:time"
import sy "../../syve/src"
import sw "../../syve-weave/src"

// ── Streaming Compressed Chunked Posting Slabs (Zero Per-Term Heap Chunks) ───
//
// Posting encoding inside slab payload:
//   tag: u8
//     bits 0..3: active_mask (0x01..0x0F; or 0x00 if df posting somehow has all 0 tf, handled cleanly)
//     bits 4..5: delta_cls (0 => delta==0 [gap=0], 1 => u8, 2 => u16, 3 => u32)
//     bit 6:     all_tf_one (1 => every bit in active_mask has tf == 1 -> 0 tf bytes!)
//   Followed by delta bytes (0, 1, 2, or 4 B little-endian; note for first posting in term, prev_doc_id == -1 so delta = doc_id)
//   Followed by varint u16 TF for each bit set in active_mask (unless all_tf_one == 1):
//     tf < 128 -> 1 byte (v); else 2 bytes ((v & 0x7F)|0x80, v >> 7) since tf is u16 <= 65535 (max 3 bytes if >= 16384: 7+7+2).

SLAB_HDR_SIZE :: 8
SLAB_INIT_CAP :: 24   // total chunk = 32 B
SLAB_MAX_CAP  :: 24576

Slab_Chunk_Hdr :: struct {
	next_off: u32,
	used_len: u16,
	cap_len:  u16,
}
#assert(size_of(Slab_Chunk_Hdr) == SLAB_HDR_SIZE)

Slab_Term :: struct {
	head_off:    u32,
	tail_off:    u32,
	df:          u32,
	ctf:         u64,
	last_doc_id: u32, // INVALID_TERM_ID if no posting yet
}

Slab_Arena :: struct {
	buf:   [dynamic]u8,
	terms: [dynamic]Slab_Term,
}

slab_arena_init :: proc(sa: ^Slab_Arena, init_buf_bytes: int = 65536, init_terms: int = 4096) {
	sa.buf = make([dynamic]u8, 0, max(4096, init_buf_bytes))
	sa.terms = make([dynamic]Slab_Term, 0, max(256, init_terms))
}

slab_arena_destroy :: proc(sa: ^Slab_Arena) {
	delete(sa.buf)
	delete(sa.terms)
	sa^ = {}
}

slab_alloc_chunk :: #force_inline proc(sa: ^Slab_Arena, cap_len: u16) -> u32 {
	off := u32(len(sa.buf))
	new_len := int(off) + SLAB_HDR_SIZE + int(cap_len)
	if new_len > cap(sa.buf) {
		reserve(&sa.buf, max(new_len, cap(sa.buf) * 2))
	}
	resize(&sa.buf, new_len)
	hdr := (^Slab_Chunk_Hdr)(&sa.buf[off])
	hdr^ = Slab_Chunk_Hdr{
		next_off = INVALID_OFFSET,
		used_len = 0,
		cap_len  = cap_len,
	}
	return off
}

slab_new_term :: #force_inline proc(sa: ^Slab_Arena) -> u32 {
	tid := u32(len(sa.terms))
	append(&sa.terms, Slab_Term{
		head_off    = INVALID_OFFSET,
		tail_off    = INVALID_OFFSET,
		last_doc_id = INVALID_TERM_ID,
	})
	return tid
}

slab_ensure_terms :: #force_inline proc(sa: ^Slab_Arena, target_count: int) {
	for len(sa.terms) < target_count {
		slab_new_term(sa)
	}
}

slab_push_posting :: #force_inline proc(
	sa:     ^Slab_Arena,
	tid:    u32,
	doc_id: u32,
	tf:     [sy.MAX_FIELDS]u16,
) {
	// Ensure scratch encoded posting fits cleanly (max 1 + 4 + 4*3 = 17 bytes)
	enc: [20]u8
	st := &sa.terms[tid]
	delta: u32 = doc_id if st.last_doc_id == INVALID_TERM_ID else (doc_id - st.last_doc_id - 1)
	st.last_doc_id = doc_id
	st.df += 1

	// Common ultra-fast path: body-only (f=3) or single field, delta <= 255, tf[3] < 128
	active_mask: u8 = 0
	all_one := true
	if tf[0] != 0 { active_mask |= 0x01; if tf[0] != 1 do all_one = false }
	if tf[1] != 0 { active_mask |= 0x02; if tf[1] != 1 do all_one = false }
	if tf[2] != 0 { active_mask |= 0x04; if tf[2] != 1 do all_one = false }
	if tf[3] != 0 { active_mask |= 0x08; if tf[3] != 1 do all_one = false }

	d_cls: u8 = 0
	if delta == 0 {
		d_cls = 0
	} else if delta <= 0xFF {
		d_cls = 1
	} else if delta <= 0xFFFF {
		d_cls = 2
	} else {
		d_cls = 3
	}

	tag := active_mask | (d_cls << 4)
	if all_one do tag |= 0x40
	enc[0] = tag
	w := 1
	switch d_cls {
	case 0:
	case 1:
		enc[1] = u8(delta)
		w = 2
	case 2:
		enc[1] = u8(delta)
		enc[2] = u8(delta >> 8)
		w = 3
	case 3:
		enc[1] = u8(delta)
		enc[2] = u8(delta >> 8)
		enc[3] = u8(delta >> 16)
		enc[4] = u8(delta >> 24)
		w = 5
	}

	if all_one {
		st.ctf += u64(bits.count_ones(active_mask))
	} else {
		if (active_mask & 0x01) != 0 {
			v := tf[0]; st.ctf += u64(v)
			if v < 0x80 { enc[w] = u8(v); w += 1 }
			else if v < 0x4000 { enc[w] = u8(v & 0x7F) | 0x80; enc[w + 1] = u8(v >> 7); w += 2 }
			else { enc[w] = u8(v & 0x7F) | 0x80; enc[w + 1] = u8((v >> 7) & 0x7F) | 0x80; enc[w + 2] = u8(v >> 14); w += 3 }
		}
		if (active_mask & 0x02) != 0 {
			v := tf[1]; st.ctf += u64(v)
			if v < 0x80 { enc[w] = u8(v); w += 1 }
			else if v < 0x4000 { enc[w] = u8(v & 0x7F) | 0x80; enc[w + 1] = u8(v >> 7); w += 2 }
			else { enc[w] = u8(v & 0x7F) | 0x80; enc[w + 1] = u8((v >> 7) & 0x7F) | 0x80; enc[w + 2] = u8(v >> 14); w += 3 }
		}
		if (active_mask & 0x04) != 0 {
			v := tf[2]; st.ctf += u64(v)
			if v < 0x80 { enc[w] = u8(v); w += 1 }
			else if v < 0x4000 { enc[w] = u8(v & 0x7F) | 0x80; enc[w + 1] = u8(v >> 7); w += 2 }
			else { enc[w] = u8(v & 0x7F) | 0x80; enc[w + 1] = u8((v >> 7) & 0x7F) | 0x80; enc[w + 2] = u8(v >> 14); w += 3 }
		}
		if (active_mask & 0x08) != 0 {
			v := tf[3]; st.ctf += u64(v)
			if v < 0x80 { enc[w] = u8(v); w += 1 }
			else if v < 0x4000 { enc[w] = u8(v & 0x7F) | 0x80; enc[w + 1] = u8(v >> 7); w += 2 }
			else { enc[w] = u8(v & 0x7F) | 0x80; enc[w + 1] = u8((v >> 7) & 0x7F) | 0x80; enc[w + 2] = u8(v >> 14); w += 3 }
		}
	}

	if st.head_off == INVALID_OFFSET {
		co := slab_alloc_chunk(sa, SLAB_INIT_CAP)
		st = &sa.terms[tid]
		st.head_off = co
		st.tail_off = co
	} else {
		tail_hdr := (^Slab_Chunk_Hdr)(&sa.buf[st.tail_off])
		if int(tail_hdr.used_len) + w > int(tail_hdr.cap_len) {
			next_cap := u16(min(int(SLAB_MAX_CAP), int(tail_hdr.cap_len) * 4))
			if int(next_cap) < w do next_cap = u16(w)
			prev_off := st.tail_off
			new_off := slab_alloc_chunk(sa, next_cap)
			((^Slab_Chunk_Hdr)(&sa.buf[prev_off])).next_off = new_off
			st = &sa.terms[tid]
			st.tail_off = new_off
		}
	}
	tail_hdr := (^Slab_Chunk_Hdr)(&sa.buf[st.tail_off])
	dst_start := int(st.tail_off) + SLAB_HDR_SIZE + int(tail_hdr.used_len)
	for i in 0 ..< w do sa.buf[dst_start + i] = enc[i]
	tail_hdr.used_len += u16(w)
}

// ── Streaming Slab Reader (Zero Heap Allocations) ─────────────────────────────

Slab_Cursor :: struct {
	sa:          ^Slab_Arena,
	chunk_off:   u32,
	pos_in_blk:  u16,
	blk_used:    u16,
	prev_doc_id: u32,
	first_done:  bool,
	// Current peeked element (valid when has_elem == true)
	has_elem:    bool,
	cur_doc_id:  u32,
	cur_tf:      [sy.MAX_FIELDS]u16,
}

slab_cursor_init :: #force_inline proc "contextless" (sa: ^Slab_Arena, head_off: u32) -> (sc: Slab_Cursor) {
	sc.sa = sa
	sc.chunk_off = head_off
	if head_off != INVALID_OFFSET {
		hdr := (^Slab_Chunk_Hdr)(&sa.buf[head_off])
		sc.blk_used = hdr.used_len
		slab_cursor_advance(&sc)
	}
	return sc
}

slab_cursor_advance :: #force_inline proc "contextless" (sc: ^Slab_Cursor) -> bool {
	sa := sc.sa
	for sc.pos_in_blk >= sc.blk_used {
		if sc.chunk_off == INVALID_OFFSET {
			sc.has_elem = false
			return false
		}
		hdr := (^Slab_Chunk_Hdr)(&sa.buf[sc.chunk_off])
		next_off := hdr.next_off
		sc.chunk_off = next_off
		sc.pos_in_blk = 0
		if next_off == INVALID_OFFSET {
			sc.blk_used = 0
			sc.has_elem = false
			return false
		}
		nhdr := (^Slab_Chunk_Hdr)(&sa.buf[next_off])
		sc.blk_used = nhdr.used_len
	}

	base := int(sc.chunk_off) + SLAB_HDR_SIZE + int(sc.pos_in_blk)
	buf := sa.buf[:]
	tag := buf[base]
	p := base + 1

	active_mask := tag & 0x0F
	d_cls := (tag >> 4) & 0x03
	all_one := (tag & 0x40) != 0

	delta: u32 = 0
	switch d_cls {
	case 0:
		delta = 0
	case 1:
		delta = u32(buf[p])
		p += 1
	case 2:
		delta = u32(buf[p]) | (u32(buf[p + 1]) << 8)
		p += 2
	case 3:
		delta = u32(buf[p]) | (u32(buf[p + 1]) << 8) | (u32(buf[p + 2]) << 16) | (u32(buf[p + 3]) << 24)
		p += 4
	}

	if !sc.first_done {
		sc.first_done = true
		sc.cur_doc_id = delta
	} else {
		sc.cur_doc_id = sc.prev_doc_id + delta + 1
	}
	sc.prev_doc_id = sc.cur_doc_id

	tf: [sy.MAX_FIELDS]u16
	if all_one {
		if (active_mask & 0x01) != 0 do tf[0] = 1
		if (active_mask & 0x02) != 0 do tf[1] = 1
		if (active_mask & 0x04) != 0 do tf[2] = 1
		if (active_mask & 0x08) != 0 do tf[3] = 1
	} else {
		if (active_mask & 0x01) != 0 {
			b0 := buf[p]; p += 1
			if b0 < 0x80 { tf[0] = u16(b0) }
			else { b1 := buf[p]; p += 1; if b1 < 0x80 { tf[0] = u16(b0 & 0x7F) | (u16(b1) << 7) } else { b2 := buf[p]; p += 1; tf[0] = u16(b0 & 0x7F) | (u16(b1 & 0x7F) << 7) | (u16(b2) << 14) } }
		}
		if (active_mask & 0x02) != 0 {
			b0 := buf[p]; p += 1
			if b0 < 0x80 { tf[1] = u16(b0) }
			else { b1 := buf[p]; p += 1; if b1 < 0x80 { tf[1] = u16(b0 & 0x7F) | (u16(b1) << 7) } else { b2 := buf[p]; p += 1; tf[1] = u16(b0 & 0x7F) | (u16(b1 & 0x7F) << 7) | (u16(b2) << 14) } }
		}
		if (active_mask & 0x04) != 0 {
			b0 := buf[p]; p += 1
			if b0 < 0x80 { tf[2] = u16(b0) }
			else { b1 := buf[p]; p += 1; if b1 < 0x80 { tf[2] = u16(b0 & 0x7F) | (u16(b1) << 7) } else { b2 := buf[p]; p += 1; tf[2] = u16(b0 & 0x7F) | (u16(b1 & 0x7F) << 7) | (u16(b2) << 14) } }
		}
		if (active_mask & 0x08) != 0 {
			b0 := buf[p]; p += 1
			if b0 < 0x80 { tf[3] = u16(b0) }
			else { b1 := buf[p]; p += 1; if b1 < 0x80 { tf[3] = u16(b0 & 0x7F) | (u16(b1) << 7) } else { b2 := buf[p]; p += 1; tf[3] = u16(b0 & 0x7F) | (u16(b1 & 0x7F) << 7) | (u16(b2) << 14) } }
		}
	}
	sc.cur_tf = tf
	sc.pos_in_blk = u16(p - (int(sc.chunk_off) + SLAB_HDR_SIZE))
	sc.has_elem = true
	return true
}

// ── Multi-Way Sorted Streaming Merge Across >= 2 Literal Slab Chains ──────────
// Streams postings directly into 128-doc encoded blocks WITHOUT materializing a merged slice!

Aux_Bucket_B2 :: struct {
	h:       u64,
	ns:      u8,
	key_off: u32,
	key_len: u16,
	head:    u32, // head index into aux_nodes linked list (0 = none -> 1-based i+1 or INVALID)
	count:   u32,
}

Aux_Node :: struct {
	shard_or_lit: u32,
	next:         u32,
}

// Emit 128-doc blocks from a single Slab_Cursor chain (or concatenated shard Slab_Cursor chains).
pack_blocks_from_cursors :: proc(
	core:      ^sy.Syve_Index,
	cursors:   []Slab_Cursor, // ordered shard 0 .. P-1; or length 1 for single shard
	tm:        ^sy.Term_Meta,
	blocks:    ^[dynamic]sy.Posting_Block_Header,
	arena:     ^[dynamic]u8,
	hints:     ^[dynamic]Tracked_Block_Hint,
	scorer:    sy.Scorer_Kind,
) -> (max_t_ib: f32, max_t_mlm: f32, boundary_repacks: u32) {
	blk_docs:    [sy.BLOCK_SIZE]u32
	blk_tfs_enc: [sy.BLOCK_SIZE][sy.MAX_FIELDS]u16

	cnt := 0
	bmax_neg := f32(-1.0e30)
	acl_or: u64 = 0
	active_mask: u8 = 0
	cross_shard := false

	flush_block :: proc(
		core: ^sy.Syve_Index, tm: ^sy.Term_Meta, scorer: sy.Scorer_Kind,
		blk_docs: []u32, blk_tfs_enc: [][sy.MAX_FIELDS]u16,
		bmax_neg_in: f32, acl_or: u64, active_mask: u8,
		blocks: ^[dynamic]sy.Posting_Block_Header, arena: ^[dynamic]u8, hints: ^[dynamic]Tracked_Block_Hint,
		max_t_ib, max_t_mlm: ^f32,
	) {
		cnt := len(blk_docs)
		bmax_neg := bmax_neg_in
		if bmax_neg < -1.0e20 do bmax_neg = 0.0
		hdr: sy.Posting_Block_Header
		sy.encode_posting_block(arena, blk_docs, blk_tfs_enc, &hdr)
		hdr.bmax_neg_prior = bmax_neg
		hdr.block_acl_mask_or = acl_or

		hint: Tracked_Block_Hint
		blk_max_tib: f32 = -1.0
		blk_max_tmlm: f32 = -1.0
		for s in 0 ..< cnt {
			dh := &core.docs_hot[blk_docs[s]]
			t_ib := compute_t_ib_tfs(dh, blk_tfs_enc[s], active_mask)
			t_mlm := compute_t_mlm_tfs(core, dh, blk_tfs_enc[s], active_mask)
			if t_ib > max_t_ib^ do max_t_ib^ = t_ib
			if t_mlm > max_t_mlm^ do max_t_mlm^ = t_mlm
			if t_ib > blk_max_tib { blk_max_tib = t_ib; hint.slot_gib = u8(s) }
			if t_mlm > blk_max_tmlm { blk_max_tmlm = t_mlm; hint.slot_glm = u8(s) }
		}
		if hint.slot_gib != hint.slot_glm {
			hint.needs_rescan = true
		} else {
			gib := eval_ib_component(blk_max_tib, tm, scorer, core.zfspl_k0)
			glm := sy.fast_log2_f32(1.0 + blk_max_tmlm * tm.inv_prob_c) if blk_max_tmlm > 0 else f32(0.0)
			if glm < 0 do glm = 0.0
			hint.g_ib_max = gib
			hint.g_lm_max = glm
		}
		append(blocks, hdr)
		append(hints, hint)
	}

	started_shard := false
	for ci in 0 ..< len(cursors) {
		c := &cursors[ci]
		if !c.has_elem do continue
		if started_shard && cnt > 0 do cross_shard = true
		started_shard = true
		for c.has_elem {
			doc_id := c.cur_doc_id
			tf := c.cur_tf
			blk_docs[cnt] = doc_id
			blk_tfs_enc[cnt] = tf
			for f in 0 ..< sy.MAX_FIELDS {
				if tf[f] != 0 do active_mask |= (u8(1) << u8(f))
			}
			dh := &core.docs_hot[doc_id]
			acl_or |= dh.acl_mask
			if dh.log2_beta > bmax_neg do bmax_neg = dh.log2_beta
			cnt += 1
			slab_cursor_advance(c)
			if cnt == sy.BLOCK_SIZE {
				if cross_shard {
					boundary_repacks += 1
					cross_shard = false
				}
				flush_block(core, tm, scorer, blk_docs[:cnt], blk_tfs_enc[:cnt], bmax_neg, acl_or, active_mask, blocks, arena, hints, &max_t_ib, &max_t_mlm)
				cnt = 0
				bmax_neg = f32(-1.0e30)
				acl_or = 0
				active_mask = 0
			}
		}
	}
	if cnt > 0 {
		if cross_shard do boundary_repacks += 1
		flush_block(core, tm, scorer, blk_docs[:cnt], blk_tfs_enc[:cnt], bmax_neg, acl_or, active_mask, blocks, arena, hints, &max_t_ib, &max_t_mlm)
	}
	return
}

// K-way streaming merge across `cursors` (each ascending in doc_id), packing exact 128-doc blocks
// AND computing df / ctf cleanly in 1 streaming pass!
// Note: Because Term_Meta fields (rho, inv_lambda_df, etc.) depend on `df` and `ctf`,
// we run a 2-step approach for merged aux terms ONLY (which are few relative to literals):
// Either compute (df, ctf) directly into Term_Meta first OR stream merged postings into a scratch slice / slab!
// Even simpler & faster: stream k-way merge ONCE into `scratch_postings: [dynamic]B1_Posting` (reused per worker!),
// giving exact (df, ctf) AND single-pass pack! Memory = only 1 term's postings at a time (~<= few KiB)!
kway_merge_into_scratch :: proc(
	cursors: []Slab_Cursor,
	out:     ^[dynamic]B1_Posting,
) -> (df: u32, ctf: u64) {
	clear(out)
	for {
		min_doc := INVALID_TERM_ID
		for i in 0 ..< len(cursors) {
			if cursors[i].has_elem && cursors[i].cur_doc_id < min_doc {
				min_doc = cursors[i].cur_doc_id
			}
		}
		if min_doc == INVALID_TERM_ID do break
		tf_sum: [sy.MAX_FIELDS]u16
		for i in 0 ..< len(cursors) {
			if cursors[i].has_elem && cursors[i].cur_doc_id == min_doc {
				for f in 0 ..< sy.MAX_FIELDS {
					s := u32(tf_sum[f]) + u32(cursors[i].cur_tf[f])
					tf_sum[f] = u16(min(s, u32(max(u16))))
				}
				slab_cursor_advance(&cursors[i])
			}
		}
		for f in 0 ..< sy.MAX_FIELDS do ctf += u64(tf_sum[f])
		df += 1
		append(out, B1_Posting{doc_id = min_doc, tf = tf_sum})
	}
	return
}

// ── B2: Deferred Vocabulary-Level Stemming + Streaming Compressed Chunked Slabs ──

b2_build_index :: proc(
	docs:    []sw.Weave_Doc_Input,
	weights: [sy.MAX_FIELDS]f32,
	scorer:  sy.Scorer_Kind,
	opts:    sw.Weave_Build_Options = sw.DEFAULT_WEAVE_BUILD_OPTIONS,
) -> (fi: Forge_Index, stats: Forge_Stats) {
	t_total := time.now()
	n_docs := len(docs)
	if n_docs == 0 {
		fi.wi = sw.weave_build_index(docs, weights, scorer, opts)
		fi.is_compat = true
		return fi, stats
	}

	// Stage 1: Count fields & pre-sort
	t0 := time.now()
	field_lens := make([][sy.MAX_FIELDS]u32, n_docs)
	defer delete(field_lens)
	for i in 0 ..< n_docs {
		field_lens[i] = count_doc_fields_fast(docs[i])
	}
	core, order := presort_and_init_docs(docs, field_lens, weights, scorer, opts.syve_cfg)
	defer delete(order)
	stats.t_presort_ms = time.duration_milliseconds(time.since(t0))

	// Stage 2: Lex directly into Vocab_Table + Slab_Arena (NO stemming during token loop!)
	t1 := time.now()
	vt: Vocab_Table
	vocab_init(&vt, max(4096, n_docs * 2))
	defer vocab_destroy(&vt)

	dt: Doc_TF_Table
	doc_tf_init(&dt, 4096)
	defer doc_tf_destroy(&dt)

	sa: Slab_Arena
	slab_arena_init(&sa, max(65536, int(core.total_tokens) * 2), max(4096, n_docs * 2))
	defer slab_arena_destroy(&sa)

	low_buf: [sw.MAX_TOK_LEN]u8
	sep_buf: [sw.MAX_TOK_LEN]u8
	fus_buf: [sw.MAX_TOK_LEN]u8

	emit_lit_b2 :: proc(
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

	for int_i in 0 ..< n_docs {
		src_i := order[int_i].src_i
		d := &docs[src_i]
		doc_tf_begin(&dt, len(vt.terms) + 64)
		tok_seq: u32 = 0
		for f in 0 ..< sy.MAX_FIELDS {
			txt := d.fields[f]
			pos := 0
			for {
				sp_s, sp_e, has_hy, _, _, _, ok := next_token_lut(txt, &pos)
				if !ok do break
				raw := txt[sp_s:sp_e]
				emit_lit_b2(raw, f, src_i, u32(sp_s), u32(sp_e), tok_seq, &vt, &dt, &sa, &low_buf)
				tok_seq += 1
				if has_hy {
					p_start := 0
					for pi := 0; pi <= len(raw); pi += 1 {
						if pi == len(raw) || raw[pi] == '-' {
							if pi > p_start {
								emit_lit_b2(raw[p_start:pi], f, src_i, u32(sp_s + p_start), u32(sp_s + pi), tok_seq, &vt, &dt, &sa, &low_buf)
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
			slab_push_posting(&sa, e.term_id, did, e.tf)
		}
	}
	stats.slab_bytes_peak = u64(len(sa.buf))
	stats.t_shard_lex_ms = time.duration_milliseconds(time.since(t1))

	// Stage 3: Deferred Vocabulary-Level M04.2b Stemming + COMPOUND_V02 Aux Bucketing (strictly once per unique literal!)
	t2 := time.now()
	n_lit := len(vt.terms)
	wi := sw.Weave_Index{
		literal_terms = u32(n_lit),
		opts          = opts,
		ns_term_map   = make(map[u64]u32, max(16, n_lit * 2)),
	}
	for term, li in vt.terms {
		wi.ns_term_map[term.hash64] = u32(li)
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

	add_aux_lit :: proc(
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
			if aux_buckets[cur].h == h {
				bi = cur
				break
			}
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

	stem_buf: [sw.MAX_TOK_LEN]u8
	for term, li in vt.terms {
		raw := docs[term.win_src_i].fields[term.win_field][term.win_start : term.win_end]
		if opts.enable_compound_v02 && sw.is_compound_identifier(raw) {
			sn_len := sw.write_sep_normalized(raw, &sep_buf)
			if sn_len > 0 {
				add_aux_lit(aux_map_slot, aux_mask, &aux_buckets, &aux_nodes, sw.ns_hash64(sw.NS_SEP_NORM, sep_buf[:sn_len]), sw.NS_SEP_NORM, term.key_off, term.key_len, u32(li))
			}
			fu_len := sw.write_fused_canonical(raw, &fus_buf)
			if fu_len > 0 {
				add_aux_lit(aux_map_slot, aux_mask, &aux_buckets, &aux_nodes, sw.ns_hash64(sw.NS_FUSED, fus_buf[:fu_len]), sw.NS_FUSED, term.key_off, term.key_len, u32(li))
			}
		} else if opts.enable_stemming {
			if st_len, elig := sw.stem_ascii_inflection(raw, &stem_buf); elig {
				add_aux_lit(aux_map_slot, aux_mask, &aux_buckets, &aux_nodes, sw.ns_hash64(sw.NS_STEM, stem_buf[:st_len]), sw.NS_STEM, term.key_off, term.key_len, u32(li))
			}
		}
	}

	// Sort aux bucket indices deterministically by hash64 (exact parity with B0 aux_keys sort!)
	aux_order := make([]u32, len(aux_buckets))
	defer delete(aux_order)
	for i in 0 ..< len(aux_buckets) do aux_order[i] = u32(i)
	Aux_Sort_Ctx :: struct { buckets: []Aux_Bucket_B2 }
	// Use simple slice of (hash64, bucket_idx) for clean contextless sort
	Aux_Key_Pair :: struct { h: u64, bi: u32 }
	aux_pairs := make([]Aux_Key_Pair, len(aux_buckets))
	defer delete(aux_pairs)
	for i in 0 ..< len(aux_buckets) do aux_pairs[i] = Aux_Key_Pair{h = aux_buckets[i].h, bi = u32(i)}
	slice.sort_by(aux_pairs, proc(a, b: Aux_Key_Pair) -> bool { return a.h < b.h })

	// Partition singletons (0 bytes) vs multi-surface merges (>= 2 literals)
	Multi_Aux :: struct { bi: u32, tid: u32 }
	multi_aux := make([dynamic]Multi_Aux, 0, len(aux_pairs) / 2 + 1)
	defer delete(multi_aux)
	flat_aux := make([dynamic]struct { h: u64, ns: u8, key_off: u32, key_len: u16, tid: u32 }, 0, len(aux_pairs))
	defer delete(flat_aux)

	for ap in aux_pairs {
		b := &aux_buckets[ap.bi]
		if b.count == 1 {
			lit0 := aux_nodes[b.head].shard_or_lit
			wi.ns_term_map[b.h] = lit0
			append(&flat_aux, struct { h: u64, ns: u8, key_off: u32, key_len: u16, tid: u32 }{b.h, b.ns, b.key_off, b.key_len, lit0})
			if b.ns == sw.NS_STEM do wi.stem_alias_count += 1
			else do wi.compound_aliases += 1
			continue
		}
		tid := u32(n_lit + len(multi_aux))
		wi.ns_term_map[b.h] = tid
		append(&multi_aux, Multi_Aux{bi = ap.bi, tid = tid})
		append(&flat_aux, struct { h: u64, ns: u8, key_off: u32, key_len: u16, tid: u32 }{b.h, b.ns, b.key_off, b.key_len, tid})
		if b.ns == sw.NS_STEM do wi.stem_merged_terms += 1
		else do wi.compound_merged += 1
	}
	stats.singleton_aliases = wi.stem_alias_count + wi.compound_aliases
	stats.merged_aux_terms = wi.stem_merged_terms + wi.compound_merged
	stats.t_stem_merge_ms = time.duration_milliseconds(time.since(t2))

	// Stage 4: Stream compressed Slab_Arena -> 128-doc blocks + O(terms) kappa
	t3 := time.now()
	n_terms := n_lit + len(multi_aux)
	core.terms = make([]sy.Term_Meta, n_terms)
	blocks_dyn := make([dynamic]sy.Posting_Block_Header, 0, max(16, n_terms * 2))
	arena_dyn := make([dynamic]u8, 0, max(1024, len(sa.buf)))
	hints := make([dynamic]Tracked_Block_Hint, 0, max(16, n_terms * 2))
	defer delete(hints)

	m_slgd := make([dynamic]f32, n_terms); defer delete(m_slgd)
	m_bspl := make([dynamic]f32, n_terms); defer delete(m_bspl)
	m_qld  := make([dynamic]f32, n_terms); defer delete(m_qld)
	m_olxq := make([dynamic]f32, n_terms); defer delete(m_olxq)
	m_zfb  := make([dynamic]f32, n_terms); defer delete(m_zfb)

	one_cur: [1]Slab_Cursor
	for ti in 0 ..< n_lit {
		st := &sa.terms[ti]
		tm := make_term_meta(vt.terms[ti].hash64, st.df, st.ctf, u32(len(blocks_dyn)), u32(n_docs), core.total_tokens)
		one_cur[0] = slab_cursor_init(&sa, st.head_off)
		max_t_ib, max_t_mlm, _ := pack_blocks_from_cursors(&core, one_cur[:], &tm, &blocks_dyn, &arena_dyn, &hints, scorer)
		tm.block_count = u32(len(blocks_dyn)) - tm.first_block
		core.terms[ti] = tm
		m_slgd[ti] = sy.score_slgd_from_t(max_t_ib, &tm)
		m_bspl[ti] = sy.score_bspl_from_t(max_t_ib, &tm)
		m_qld[ti]  = sy.fast_log2_f32(1.0 + max_t_mlm * tm.inv_prob_c) if max_t_mlm > 0 else f32(0.0)
		if m_qld[ti] < 0 do m_qld[ti] = 0.0
		m_olxq[ti] = sy.score_oslgd_from_t(max_t_ib, &tm)
		m_zfb[ti]  = sy.score_zfspl_from_t(max_t_ib, &tm, core.zfspl_k0)
	}

	k_cursors := make([dynamic]Slab_Cursor, 0, 16); defer delete(k_cursors)
	merge_scratch := make([dynamic]B1_Posting, 0, 1024); defer delete(merge_scratch)
	blk_docs:    [sy.BLOCK_SIZE]u32
	blk_tfs_enc: [sy.BLOCK_SIZE][sy.MAX_FIELDS]u16
	blk_tfs:     [sy.MAX_FIELDS][sy.BLOCK_SIZE]u16

	for ma in multi_aux {
		b := &aux_buckets[ma.bi]
		clear(&k_cursors)
		p := b.head
		for p != INVALID_TERM_ID {
			lit_i := aux_nodes[p].shard_or_lit
			append(&k_cursors, slab_cursor_init(&sa, sa.terms[lit_i].head_off))
			p = aux_nodes[p].next
		}
		df_u32, ctf_u64 := kway_merge_into_scratch(k_cursors[:], &merge_scratch)
		ti := ma.tid
		tm := make_term_meta(b.h, df_u32, ctf_u64, u32(len(blocks_dyn)), u32(n_docs), core.total_tokens)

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
				dh := &core.docs_hot[mp_s.doc_id]
				acl_or |= dh.acl_mask
				if dh.log2_beta > bmax_neg do bmax_neg = dh.log2_beta
			}
			if bmax_neg < -1.0e20 do bmax_neg = 0.0
			hdr: sy.Posting_Block_Header
			sy.encode_posting_block(&arena_dyn, blk_docs[:cnt], blk_tfs_enc[:cnt], &hdr)
			hdr.bmax_neg_prior = bmax_neg
			hdr.block_acl_mask_or = acl_or

			hint: Tracked_Block_Hint
			blk_max_tib: f32 = -1.0
			blk_max_tmlm: f32 = -1.0
			for s in 0 ..< cnt {
				dh := &core.docs_hot[blk_docs[s]]
				t_ib := compute_t_ib_tfs(dh, blk_tfs_enc[s], active_mask)
				t_mlm := compute_t_mlm_tfs(&core, dh, blk_tfs_enc[s], active_mask)
				if t_ib > max_t_ib do max_t_ib = t_ib
				if t_mlm > max_t_mlm do max_t_mlm = t_mlm
				if t_ib > blk_max_tib { blk_max_tib = t_ib; hint.slot_gib = u8(s) }
				if t_mlm > blk_max_tmlm { blk_max_tmlm = t_mlm; hint.slot_glm = u8(s) }
			}
			if hint.slot_gib != hint.slot_glm {
				hint.needs_rescan = true
			} else {
				gib := eval_ib_component(blk_max_tib, &tm, scorer, core.zfspl_k0)
				glm := sy.fast_log2_f32(1.0 + blk_max_tmlm * tm.inv_prob_c) if blk_max_tmlm > 0 else f32(0.0)
				if glm < 0 do glm = 0.0
				hint.g_ib_max = gib
				hint.g_lm_max = glm
			}
			append(&blocks_dyn, hdr)
			append(&hints, hint)
			pos += cnt
		}
		tm.block_count = u32(len(blocks_dyn)) - tm.first_block
		core.terms[ti] = tm
		m_slgd[ti] = sy.score_slgd_from_t(max_t_ib, &tm)
		m_bspl[ti] = sy.score_bspl_from_t(max_t_ib, &tm)
		m_qld[ti]  = sy.fast_log2_f32(1.0 + max_t_mlm * tm.inv_prob_c) if max_t_mlm > 0 else f32(0.0)
		if m_qld[ti] < 0 do m_qld[ti] = 0.0
		m_olxq[ti] = sy.score_oslgd_from_t(max_t_ib, &tm)
		m_zfb[ti]  = sy.score_zfspl_from_t(max_t_ib, &tm, core.zfspl_k0)
	}

	core.blocks = blocks_dyn[:]
	core.arena = arena_dyn[:]
	ms := median_f32_positive(&m_slgd)
	mb := median_f32_positive(&m_bspl)
	mq := median_f32_positive(&m_qld)
	mo := median_f32_positive(&m_olxq)
	mz := median_f32_positive(&m_zfb)
	core.kappa_lxq   = ms / mq
	core.kappa_bxq   = mb / mq
	core.kappa_oz    = mo / mz
	core.kappa_olxq  = mo / mq
	core.kappa_zfbxq = mz / mq
	stats.t_slab_pack_ms = time.duration_milliseconds(time.since(t3))

	// Stage 5: Finalize
	t4 := time.now()
	finalize_block_maxima(&core, hints[:], scorer, &blk_docs, &blk_tfs)
	wi.core = core
	fi.wi = wi
	fi.flat_vocab = build_flat_vocab_from_table(&vt, flat_aux[:])
	fi.is_compat = true
	stats.flat_vocab_bytes = u64(len(fi.flat_vocab.slots) * size_of(Flat_Term_Entry) + len(fi.flat_vocab.key_bytes))
	stats.arena_bytes = u64(len(core.arena))
	stats.t_finalize_ms = time.duration_milliseconds(time.since(t4))
	stats.t_total_ms = time.duration_milliseconds(time.since(t_total))
	stats.workers_used = 1
	stats.shard_count = 1
	fi.stats = stats
	return fi, stats
}
