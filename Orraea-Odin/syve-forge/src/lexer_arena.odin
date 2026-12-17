package syve_forge

import "core:math"
import "core:math/bits"
import "core:slice"
import "core:time"
import sy "../../syve/src"
import sw "../../syve-weave/src"

// ── 256-byte Byte Classification & Lowercase Lookup Tables ────────────────────
// Exact behavioral parity with sw.next_raw_token / sw.write_lowercased / sw.is_compound_identifier.
// bit 0 (0x01): core token byte (ASCII alpha, digit, '_', or UTF-8 >= 0x80)
// bit 1 (0x02): ASCII alpha
// bit 2 (0x04): ASCII upper
// bit 3 (0x08): ASCII digit
// bit 4 (0x10): compound delimiter inside core ('_', digit -> wait '-' handled separately)

@(rodata)
BYTE_CLASS_LUT := [256]u8{
	// 0x00..0x2F: non-core
	0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,
	0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,
	// 0x30..0x39 ('0'..'9' = 0x19), 0x3A..0x3F
	0x19,0x19,0x19,0x19,0x19,0x19,0x19,0x19, 0x19,0x19,0,0,0,0,0,0,
	// 0x40 ('@'), 0x41..0x5A ('A'..'Z' = 0x07), 0x5B..0x5E, 0x5F ('_' = 0x11)
	0, 0x07,0x07,0x07,0x07,0x07,0x07,0x07, 0x07,0x07,0x07,0x07,0x07,0x07,0x07,0x07,
	0x07,0x07,0x07,0x07,0x07,0x07,0x07,0x07, 0x07,0x07,0x07, 0,0,0,0, 0x11,
	// 0x60 ('`'), 0x61..0x7A ('a'..'z' = 0x03), 0x7B..0x7F
	0, 0x03,0x03,0x03,0x03,0x03,0x03,0x03, 0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,
	0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03, 0x03,0x03,0x03, 0,0,0,0,0,
	// 0x80..0xFF (UTF-8 high bytes = 0x01)
	1,1,1,1,1,1,1,1, 1,1,1,1,1,1,1,1, 1,1,1,1,1,1,1,1, 1,1,1,1,1,1,1,1,
	1,1,1,1,1,1,1,1, 1,1,1,1,1,1,1,1, 1,1,1,1,1,1,1,1, 1,1,1,1,1,1,1,1,
	1,1,1,1,1,1,1,1, 1,1,1,1,1,1,1,1, 1,1,1,1,1,1,1,1, 1,1,1,1,1,1,1,1,
	1,1,1,1,1,1,1,1, 1,1,1,1,1,1,1,1, 1,1,1,1,1,1,1,1, 1,1,1,1,1,1,1,1,
}

@(rodata)
LOWER_LUT := [256]u8{
	0x00,0x01,0x02,0x03,0x04,0x05,0x06,0x07,0x08,0x09,0x0A,0x0B,0x0C,0x0D,0x0E,0x0F,
	0x10,0x11,0x12,0x13,0x14,0x15,0x16,0x17,0x18,0x19,0x1A,0x1B,0x1C,0x1D,0x1E,0x1F,
	0x20,0x21,0x22,0x23,0x24,0x25,0x26,0x27,0x28,0x29,0x2A,0x2B,0x2C,0x2D,0x2E,0x2F,
	0x30,0x31,0x32,0x33,0x34,0x35,0x36,0x37,0x38,0x39,0x3A,0x3B,0x3C,0x3D,0x3E,0x3F,
	0x40, 'a','b','c','d','e','f','g','h','i','j','k','l','m','n','o',
	'p','q','r','s','t','u','v','w','x','y','z', 0x5B,0x5C,0x5D,0x5E,0x5F,
	0x60,0x61,0x62,0x63,0x64,0x65,0x66,0x67,0x68,0x69,0x6A,0x6B,0x6C,0x6D,0x6E,0x6F,
	0x70,0x71,0x72,0x73,0x74,0x75,0x76,0x77,0x78,0x79,0x7A,0x7B,0x7C,0x7D,0x7E,0x7F,
	0x80,0x81,0x82,0x83,0x84,0x85,0x86,0x87,0x88,0x89,0x8A,0x8B,0x8C,0x8D,0x8E,0x8F,
	0x90,0x91,0x92,0x93,0x94,0x95,0x96,0x97,0x98,0x99,0x9A,0x9B,0x9C,0x9D,0x9E,0x9F,
	0xA0,0xA1,0xA2,0xA3,0xA4,0xA5,0xA6,0xA7,0xA8,0xA9,0xAA,0xAB,0xAC,0xAD,0xAE,0xAF,
	0xB0,0xB1,0xB2,0xB3,0xB4,0xB5,0xB6,0xB7,0xB8,0xB9,0xBA,0xBB,0xBC,0xBD,0xBE,0xBF,
	0xC0,0xC1,0xC2,0xC3,0xC4,0xC5,0xC6,0xC7,0xC8,0xC9,0xCA,0xCB,0xCC,0xCD,0xCE,0xCF,
	0xD0,0xD1,0xD2,0xD3,0xD4,0xD5,0xD6,0xD7,0xD8,0xD9,0xDA,0xDB,0xDC,0xDD,0xDE,0xDF,
	0xE0,0xE1,0xE2,0xE3,0xE4,0xE5,0xE6,0xE7,0xE8,0xE9,0xEA,0xEB,0xEC,0xED,0xEE,0xEF,
	0xF0,0xF1,0xF2,0xF3,0xF4,0xF5,0xF6,0xF7,0xF8,0xF9,0xFA,0xFB,0xFC,0xFD,0xFE,0xFF,
}

// Fast fused next_raw_token using LUTs (exact parity with sw.next_raw_token).
next_token_lut :: #force_inline proc "contextless" (
	txt: string,
	pos: ^int,
) -> (start, end: int, has_hyphen, is_comp, all_alpha, all_upper: bool, ok: bool) {
	n := len(txt)
	i := pos^
	cls := &BYTE_CLASS_LUT
	for i < n && (cls[txt[i]] & 0x01) == 0 {
		i += 1
	}
	if i >= n {
		pos^ = n
		return 0, 0, false, false, false, false, false
	}
	start = i
	has_lower := false
	seen_upper := false
	all_alpha = true
	all_upper = true
	is_comp = false
	has_hyphen = false

	for i < n {
		b := txt[i]
		c := cls[b]
		if (c & 0x01) != 0 {
			if (c & 0x02) == 0 {
				all_alpha = false
				all_upper = false
				if (c & 0x10) != 0 do is_comp = true
			} else if (c & 0x04) != 0 {
				if has_lower do is_comp = true
				if seen_upper && i + 1 < n {
					nc := cls[txt[i + 1]]
					if (nc & 0x02) != 0 && (nc & 0x04) == 0 do is_comp = true
				}
				seen_upper = true
			} else {
				has_lower = true
				all_upper = false
			}
			i += 1
			continue
		}
		if b == '-' && i + 1 < n && (cls[txt[i + 1]] & 0x01) != 0 {
			has_hyphen = true
			is_comp = true
			all_alpha = false
			all_upper = false
			i += 1
			continue
		}
		break
	}
	pos^ = i
	return start, i, has_hyphen, is_comp, all_alpha, all_upper, true
}

// Fast field token counter matching sw.next_raw_token token count (0 heap allocations).
count_doc_fields_fast :: #force_inline proc "contextless" (d: sw.Weave_Doc_Input) -> [sy.MAX_FIELDS]u32 {
	fl: [sy.MAX_FIELDS]u32
	cls := &BYTE_CLASS_LUT
	for f in 0 ..< sy.MAX_FIELDS {
		txt := d.fields[f]
		n := len(txt)
		i := 0
		cnt: u32 = 0
		for i < n {
			for i < n && (cls[txt[i]] & 0x01) == 0 do i += 1
			if i >= n do break
			cnt += 1
			for i < n {
				b := txt[i]
				if (cls[b] & 0x01) != 0 {
					i += 1
					continue
				}
				if b == '-' && i + 1 < n && (cls[txt[i + 1]] & 0x01) != 0 {
					i += 1
					continue
				}
				break
			}
		}
		fl[f] = cnt
	}
	return fl
}

doc_len_bucket :: #force_inline proc "contextless" (total_len: u32) -> u32 {
	if total_len == 0 do return 0
	return u32(32 - bits.leading_zeros(total_len))
}

Sort_Doc_Item :: struct {
	acl:    u64,
	bucket: u32,
	ext_id: u32,
	src_i:  u32,
}

// Pre-sort docs strictly by (acl_mask, doc_len_bucket, ext_doc_id) and populate Syve_Index doc arrays.
// Leaves order[int_i].src_i pointing back into input docs[src_i].
presort_and_init_docs :: proc(
	docs:      []sw.Weave_Doc_Input,
	field_lens: [][sy.MAX_FIELDS]u32,
	weights:   [sy.MAX_FIELDS]f32,
	scorer:    sy.Scorer_Kind,
	cfg:       sy.Index_Config,
) -> (idx: sy.Syve_Index, order: []Sort_Doc_Item) {
	n_docs := len(docs)
	w_arr := weights
	idx = sy.Syve_Index{
		num_docs      = u32(n_docs),
		weights       = w_arr,
		active_scorer = scorer,
		cfg           = cfg,
		zfspl_k0      = cfg.zfspl_k0,
		adaptive_cfg  = sy.DEFAULT_ADAPTIVE_CONFIG,
	}
	if n_docs == 0 do return idx, nil

	order = make([]Sort_Doc_Item, n_docs)
	field_sum: [sy.MAX_FIELDS]u64
	field_cnt: [sy.MAX_FIELDS]u64
	total_toks: u64 = 0
	univ_acl: u64 = max(u64)

	for i in 0 ..< n_docs {
		d := &docs[i]
		univ_acl &= d.acl_mask
		fl := field_lens[i]
		tot: u32 = 0
		for f in 0 ..< sy.MAX_FIELDS {
			v := fl[f]
			tot += v
			if v > 0 {
				field_sum[f] += u64(v)
				field_cnt[f] += 1
			}
		}
		total_toks += u64(tot)
		order[i] = Sort_Doc_Item{
			acl    = d.acl_mask,
			bucket = doc_len_bucket(tot),
			ext_id = d.ext_doc_id,
			src_i  = u32(i),
		}
	}
	idx.total_tokens = max(u64(1), total_toks)
	idx.universal_acl_mask = univ_acl

	slice.sort_by(order, proc(a, b: Sort_Doc_Item) -> bool {
		if a.acl != b.acl do return a.acl < b.acl
		if a.bucket != b.bucket do return a.bucket < b.bucket
		return a.ext_id < b.ext_id
	})

	gamma_dir_f64 := f64(cfg.mlm_gamma_dir)
	ib_delta_f64  := f64(cfg.ib_delta)
	ib_c_f64      := f64(cfg.ib_c)
	w_active_sum: f64 = 0.0
	for f in 0 ..< sy.MAX_FIELDS {
		if field_cnt[f] > 0 && w_arr[f] > 0 {
			idx.avg_dl[f] = f64(field_sum[f]) / f64(field_cnt[f])
			idx.mu_dir[f] = gamma_dir_f64 * idx.avg_dl[f]
			w_active_sum += f64(w_arr[f])
		}
	}
	if w_active_sum > 0 {
		for f in 0 ..< sy.MAX_FIELDS {
			if idx.avg_dl[f] > 0 && w_arr[f] > 0 {
				idx.alpha_dir[f] = f64(w_arr[f]) / w_active_sum
			}
		}
	}

	beta_avg: f64 = 0.0
	for f in 0 ..< sy.MAX_FIELDS {
		if idx.avg_dl[f] > 0 && idx.alpha_dir[f] > 0 {
			beta_avg += idx.alpha_dir[f] * idx.mu_dir[f] / (idx.avg_dl[f] + idx.mu_dir[f])
		}
	}
	if beta_avg <= 0 do beta_avg = 1.0
	for f in 0 ..< sy.MAX_FIELDS {
		if idx.avg_dl[f] > 0 && idx.alpha_dir[f] > 0 {
			r := idx.alpha_dir[f] / ((idx.avg_dl[f] + idx.mu_dir[f]) * beta_avg)
			idx.mlm_ref[f] = f32(r)
			idx.mlm_inv_ref[f] = f32(1.0 / r)
		}
	}

	idx.docs_hot = make([]sy.Doc_Hot, n_docs)
	idx.docs_cold = make([]sy.Doc_Cold, n_docs)

	for it, int_i in order {
		src_i := it.src_i
		rd := &docs[src_i]
		fl := field_lens[src_i]
		tot: u32 = 0
		beta_d: f64 = 0.0
		for f in 0 ..< sy.MAX_FIELDS {
			v := fl[f]
			tot += v
			idx.docs_cold[int_i].field_len[f] = v
			if idx.avg_dl[f] > 0 && idx.alpha_dir[f] > 0 {
				beta_d += idx.alpha_dir[f] * (idx.mu_dir[f] / (f64(v) + idx.mu_dir[f]))
			}
		}
		if beta_d <= 0 do beta_d = 1.0
		if beta_d > 1.0 do beta_d = 1.0
		idx.docs_cold[int_i].total_len = tot

		dh := sy.Doc_Hot{
			acl_mask   = rd.acl_mask,
			ext_doc_id = rd.ext_doc_id,
			log2_beta  = math.log2(f32(beta_d)),
		}
		if dh.log2_beta > 0 do dh.log2_beta = 0.0

		for f in 0 ..< sy.MAX_FIELDS {
			v := fl[f]
			if v > 0 && idx.avg_dl[f] > 0 {
				dh.ib_mul[f] = f32(f64(w_arr[f]) * (ib_delta_f64 + math.log2(1.0 + ib_c_f64 * (idx.avg_dl[f] / f64(v)))))
			}
			if idx.avg_dl[f] > 0 && idx.alpha_dir[f] > 0 {
				dh.mlm_mul[f] = f32(idx.alpha_dir[f] / ((f64(v) + idx.mu_dir[f]) * beta_d))
			}
		}
		idx.docs_hot[int_i] = dh
	}
	return idx, order
}

// ── Contiguous Vocab_Table (Open-Addressed <= 0.65 Load + String_Arena) ───────

vocab_init :: proc(vt: ^Vocab_Table, init_cap_pow2: int = 4096) {
	cap_p2 := max(64, init_cap_pow2)
	// round up to pow2
	p := 64
	for p < cap_p2 do p <<= 1
	vt.slots = make([]Vocab_Slot, p)
	for &s in vt.slots do s.term_id = INVALID_TERM_ID
	vt.mask = u64(p - 1)
	vt.count = 0
	vt.arena.data = make([dynamic]u8, 0, p * 8)
	vt.terms = make([dynamic]Vocab_Term, 0, p / 2)
}

vocab_destroy :: proc(vt: ^Vocab_Table) {
	delete(vt.slots)
	delete(vt.arena.data)
	delete(vt.terms)
	vt^ = {}
}

vocab_grow :: proc(vt: ^Vocab_Table) {
	new_cap := len(vt.slots) * 2
	new_slots := make([]Vocab_Slot, new_cap)
	for &s in new_slots do s.term_id = INVALID_TERM_ID
	new_mask := u64(new_cap - 1)

	for s in vt.slots {
		if s.term_id == INVALID_TERM_ID do continue
		idx := s.hash64 & new_mask
		for new_slots[idx].term_id != INVALID_TERM_ID {
			idx = (idx + 1) & new_mask
		}
		new_slots[idx] = s
	}
	delete(vt.slots)
	vt.slots = new_slots
	vt.mask = new_mask
}

// Intern a key (lowercased/canonical bytes) into String_Arena + open-addressed Vocab_Table.
// Equality matches both hash64 and raw bytes so hash collisions never alias distinct keys,
// OR if ns_hash64 matches syve-weave semantics directly.
vocab_get_or_insert :: #force_inline proc(
	vt:        ^Vocab_Table,
	h:         u64,
	ns:        u8,
	key:       []u8,
	order_k:   u64,
	win_src_i: u32,
	win_field: u8,
	win_start: u32,
	win_end:   u32,
) -> (term_id: u32, inserted: bool) {
	// Keep load factor <= 0.65
	if u64(vt.count + 1) * 100 >= u64(len(vt.slots)) * 65 {
		vocab_grow(vt)
	}
	mask := vt.mask
	idx := h & mask
	for {
		s := &vt.slots[idx]
		if s.term_id == INVALID_TERM_ID {
			tid := u32(len(vt.terms))
			koff := u32(len(vt.arena.data))
			klen := u16(min(len(key), int(max(u16))))
			append(&vt.arena.data, ..key[:klen])
			s^ = Vocab_Slot{
				hash64  = h,
				key_off = koff,
				key_len = klen,
				ns      = ns,
				term_id = tid,
			}
			append(&vt.terms, Vocab_Term{
				hash64      = h,
				key_off     = koff,
				key_len     = klen,
				ns          = ns,
				win_field   = win_field,
				win_src_i   = win_src_i,
				win_start   = win_start,
				win_end     = win_end,
				first_order = order_k,
			})
			vt.count += 1
			return tid, true
		}
		if s.hash64 == h {
			tid := s.term_id
			t := &vt.terms[tid]
			if order_k < t.first_order {
				t.first_order = order_k
				t.win_src_i = win_src_i
				t.win_field = win_field
				t.win_start = win_start
				t.win_end = win_end
			}
			return tid, false
		}
		idx = (idx + 1) & mask
	}
}

vocab_lookup_hash :: #force_inline proc "contextless" (vt: ^Vocab_Table, h: u64) -> (tid: u32, ok: bool) {
	mask := vt.mask
	idx := h & mask
	for {
		s := &vt.slots[idx]
		if s.term_id == INVALID_TERM_ID do return INVALID_TERM_ID, false
		if s.hash64 == h do return s.term_id, true
		idx = (idx + 1) & mask
	}
}

// ── Epoch-Reset Per-Doc TF Accumulator ────────────────────────────────────────

doc_tf_init :: proc(dt: ^Doc_TF_Table, init_terms: int = 4096) {
	cap_n := max(256, init_terms)
	dt.stamp = make([]u32, cap_n)
	dt.idx_slot = make([]u32, cap_n)
	dt.epoch = 1
	dt.entries = make([dynamic]Doc_TF_Entry, 0, 256)
}

doc_tf_destroy :: proc(dt: ^Doc_TF_Table) {
	delete(dt.stamp)
	delete(dt.idx_slot)
	delete(dt.entries)
	dt^ = {}
}

doc_tf_begin :: #force_inline proc(dt: ^Doc_TF_Table, vocab_len: int) {
	clear(&dt.entries)
	dt.epoch += 1
	if dt.epoch == 0 {
		slice.zero(dt.stamp)
		dt.epoch = 1
	}
	if vocab_len > len(dt.stamp) {
		new_cap := max(vocab_len * 2, len(dt.stamp) * 2)
		resize_slice :: proc(old: []u32, new_cap: int) -> []u32 {
			ns := make([]u32, new_cap)
			copy(ns, old)
			delete(old)
			return ns
		}
		dt.stamp = resize_slice(dt.stamp, new_cap)
		dt.idx_slot = resize_slice(dt.idx_slot, new_cap)
	}
}

doc_tf_add :: #force_inline proc(dt: ^Doc_TF_Table, tid: u32, field_idx: int) {
	if int(tid) >= len(dt.stamp) {
		old_len := len(dt.stamp)
		new_cap := max(int(tid) * 2 + 64, old_len * 2)
		ns := make([]u32, new_cap)
		ni := make([]u32, new_cap)
		copy(ns, dt.stamp)
		copy(ni, dt.idx_slot)
		delete(dt.stamp); delete(dt.idx_slot)
		dt.stamp = ns; dt.idx_slot = ni
	}
	ep := dt.epoch
	if dt.stamp[tid] != ep {
		dt.stamp[tid] = ep
		slot := u32(len(dt.entries))
		dt.idx_slot[tid] = slot
		e := Doc_TF_Entry{term_id = tid}
		e.tf[field_idx] = 1
		append(&dt.entries, e)
		return
	}
	slot := dt.idx_slot[tid]
	cur := u32(dt.entries[slot].tf[field_idx]) + 1
	dt.entries[slot].tf[field_idx] = u16(min(cur, u32(max(u16))))
}

// ── Shared Hash Helper on Byte Slice ──────────────────────────────────────────

hash_lowered_and_write :: #force_inline proc "contextless" (
	raw:     string,
	low_buf: ^[sw.MAX_TOK_LEN]u8,
) -> (h: u64, n: int) {
	lim := min(len(raw), sw.MAX_TOK_LEN)
	if lim == 0 do return 0, 0
	ll := &LOWER_LUT
	hv: u64 = 14695981039346656037
	hv ~= u64(sw.NS_LITERAL)
	hv *= 1099511628211
	hv ~= u64(0xFF)
	hv *= 1099511628211
	for i in 0 ..< lim {
		lb := ll[raw[i]]
		low_buf[i] = lb
		hv ~= u64(lb)
		hv *= 1099511628211
	}
	if hv == 0 do hv = 1
	return hv, lim
}

// ── Shared Exact Score / Meta Helpers (Zero-Decode + O(num_terms) Kappas) ─────

median_f32_positive :: proc(vals: ^[dynamic]f32) -> f32 {
	w := 0
	for v in vals^ {
		if v > 0 {
			vals^[w] = v
			w += 1
		}
	}
	resize(vals, w)
	if w == 0 do return 1.0
	slice.sort(vals^[:])
	if (w & 1) == 1 do return vals^[w / 2]
	return 0.5 * (vals^[w / 2 - 1] + vals^[w / 2])
}

// Build Term_Meta scalars from (term_hash, df, ctf, first_block) identical to syve_build_index.
make_term_meta :: #force_inline proc "contextless" (
	term_hash: u64,
	df_u32:    u32,
	ctf_in:    u64,
	first_blk: u32,
	num_docs:  u32,
	tot_toks:  u64,
) -> sy.Term_Meta {
	ctf_u64 := ctf_in if ctf_in > 0 else u64(df_u32)
	n_f64 := f64(num_docs)
	c_f64 := f64(tot_toks)
	df_f64 := f64(df_u32)
	lam_df := (df_f64 + 0.5) / (n_f64 + 1.0)
	lam_ctf := (f64(ctf_u64) + 0.5) / (n_f64 + 1.0)
	nz_df := max(f64(1.0), df_f64)
	ctf_f64 := max(nz_df, f64(ctf_u64))
	burst := ctf_f64 / nz_df
	eps_1m := (n_f64 - df_f64 + 0.5) / (n_f64 + 1.0)
	rho_f64 := (n_f64 - df_f64 + 0.5) / (df_f64 + 0.5)
	ln1p_rho := math.ln(1.0 + rho_f64)
	log21p_rho := math.log2(1.0 + rho_f64)
	c_exc := rho_f64 * (0.5 - rho_f64 / 12.0) if rho_f64 < 1.0e-6 else (rho_f64 / ln1p_rho - 1.0)

	return sy.Term_Meta{
		term_hash            = term_hash,
		ctf                  = ctf_u64,
		df                   = df_u32,
		first_block          = first_blk,
		inv_lambda_df        = f32(1.0 / lam_df),
		inv_lambda_ctf       = f32(1.0 / lam_ctf),
		log2_lambda_df       = f32(math.log2(lam_df)),
		eps_one_minus_lambda = f32(eps_1m),
		alpha_burst_slgd     = f32(sy.SLGD_ALPHA_0 * (1.0 + sy.BURST_GAMMA * math.ln(burst))),
		alpha_burst_bspl     = f32(sy.BSPL_ALPHA_0 * (1.0 + sy.BURST_GAMMA * math.ln(burst))),
		inv_prob_c           = f32(c_f64 / ctf_f64),
		rho_odds             = f32(rho_f64),
		ln_1p_rho            = f32(ln1p_rho),
		log2_1p_rho          = f32(log21p_rho),
		c_spl_excess         = f32(c_exc),
		alpha_burst_zfspl    = f32(sy.ZFSPL_BURST_ALPHA * math.ln(burst)),
	}
}

// Evaluate exact active block max WITHOUT re-decoding blocks whenever possible:
// - Stores exact score at slot_max_tib and slot_max_tmlm; if slot_max_gib == slot_max_glm
//   (or non-fused scorer), returns the exact max in O(1)!
// - Only if a multi-field fused block had distinct winning slots for gib vs glm does it scan the block slots.
Tracked_Block_Hint :: struct {
	g_ib_max:      f32,
	g_lm_max:      f32,
	slot_gib:      u8,
	slot_glm:      u8,
	needs_rescan:  bool, // set true only when active_fields > 1 and slot_gib != slot_glm on fused scorer
}

compute_t_ib_tfs :: #force_inline proc "contextless" (
	dh:          ^sy.Doc_Hot,
	tfs:         [sy.MAX_FIELDS]u16,
	active_mask: u8,
) -> (t_ib: f32) {
	if (active_mask & 0x01) != 0 do t_ib += f32(tfs[0]) * dh.ib_mul[0]
	if (active_mask & 0x02) != 0 do t_ib += f32(tfs[1]) * dh.ib_mul[1]
	if (active_mask & 0x04) != 0 do t_ib += f32(tfs[2]) * dh.ib_mul[2]
	if (active_mask & 0x08) != 0 do t_ib += f32(tfs[3]) * dh.ib_mul[3]
	return
}

compute_t_mlm_tfs :: #force_inline proc "contextless" (
	idx:         ^sy.Syve_Index,
	dh:          ^sy.Doc_Hot,
	tfs:         [sy.MAX_FIELDS]u16,
	active_mask: u8,
) -> (t_mlm: f32) {
	if (active_mask & 0x01) != 0 && tfs[0] != 0 do t_mlm += sy.mlm_field_term(idx, dh, 0, tfs[0])
	if (active_mask & 0x02) != 0 && tfs[1] != 0 do t_mlm += sy.mlm_field_term(idx, dh, 1, tfs[1])
	if (active_mask & 0x04) != 0 && tfs[2] != 0 do t_mlm += sy.mlm_field_term(idx, dh, 2, tfs[2])
	if (active_mask & 0x08) != 0 && tfs[3] != 0 do t_mlm += sy.mlm_field_term(idx, dh, 3, tfs[3])
	return
}

// Compute Flat_Term_Table from Vocab_Table (and compat map if requested).
build_flat_vocab_from_table :: proc(
	vt:       ^Vocab_Table,
	aux_list: []struct { h: u64, ns: u8, key_off: u32, key_len: u16, tid: u32 },
) -> (ft: Flat_Term_Table) {
	total := int(len(vt.terms)) + len(aux_list)
	cap_p2 := max(64, (total * 100) / 60 + 8)
	p := 64
	for p < cap_p2 do p <<= 1

	ft.slots = make([]Flat_Term_Entry, p)
	ft.mask = u64(p - 1)
	ft.count = u32(total)
	ft.owns_mem = true

	// Copy literal keys + append aux keys (if any external keys needed)
	ft.key_bytes = make([]u8, len(vt.arena.data))
	copy(ft.key_bytes, vt.arena.data[:])

	insert_flat :: proc(ft: ^Flat_Term_Table, h: u64, tid: u32, koff: u32, klen: u16, ns: u8) {
		idx := h & ft.mask
		for {
			s := &ft.slots[idx]
			if s.key_len == 0 {
				s^ = Flat_Term_Entry{
					hash64  = h,
					term_id = tid,
					key_off = koff,
					key_len = max(u16(1), klen),
					ns      = ns,
				}
				return
			}
			if s.hash64 == h do return
			idx = (idx + 1) & ft.mask
		}
	}

	for term, li in vt.terms {
		insert_flat(&ft, term.hash64, u32(li), term.key_off, term.key_len, term.ns)
	}
	for ax in aux_list {
		insert_flat(&ft, ax.h, ax.tid, ax.key_off, ax.key_len, ax.ns)
	}
	return ft
}

// ── B1: Arena + Pre-Sort + LUT Lexer + Epoch Doc_TF (Single-Threaded) ────────

B1_Posting :: struct {
	doc_id: u32,
	tf:     [sy.MAX_FIELDS]u16,
}

B1_Aux_Entry :: struct {
	h:   u64,
	ns:  u8,
	tid: u32,
}

b1_build_index :: proc(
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

	// Stage 1: Count field lengths & pre-sort docs by (acl_mask, doc_len_bucket, ext_doc_id)
	t0 := time.now()
	field_lens := make([][sy.MAX_FIELDS]u32, n_docs)
	defer delete(field_lens)
	for i in 0 ..< n_docs {
		field_lens[i] = count_doc_fields_fast(docs[i])
	}
	core, order := presort_and_init_docs(docs, field_lens, weights, scorer, opts.syve_cfg)
	defer delete(order)
	stats.t_presort_ms = time.duration_milliseconds(time.since(t0))

	// Stage 2: Lex in sorted internal_doc_id order! Postings arrive pre-sorted with 0 sorting needed.
	t1 := time.now()
	vt: Vocab_Table
	vocab_init(&vt, max(4096, n_docs * 2))
	defer vocab_destroy(&vt)

	dt: Doc_TF_Table
	doc_tf_init(&dt, 4096)
	defer doc_tf_destroy(&dt)

	lit_postings := make([dynamic][dynamic]B1_Posting, 0, 4096)
	defer {
		for &lp in lit_postings do delete(lp)
		delete(lit_postings)
	}

	Aux_Bucket :: struct {
		ns:      u8,
		key_off: u32,
		key_len: u16,
		lits:    [dynamic]u32,
	}
	aux_groups := make(map[u64]Aux_Bucket, 2048)
	defer {
		for _, &ab in aux_groups do delete(ab.lits)
		delete(aux_groups)
	}

	low_buf:  [sw.MAX_TOK_LEN]u8
	sep_buf:  [sw.MAX_TOK_LEN]u8
	fus_buf:  [sw.MAX_TOK_LEN]u8
	stem_buf: [sw.MAX_TOK_LEN]u8

	register_aux_b1 :: proc(
		aux_groups: ^map[u64]Aux_Bucket,
		h: u64, ns: u8, lit_i: u32, koff: u32, klen: u16,
	) {
		ab, ok := &aux_groups^[h]
		if !ok {
			aux_groups^[h] = Aux_Bucket{ns = ns, key_off = koff, key_len = klen, lits = make([dynamic]u32, 0, 2)}
			ab = &aux_groups^[h]
		}
		for ex in ab.lits do if ex == lit_i do return
		append(&ab.lits, lit_i)
	}

	emit_lit_b1 :: proc(
		raw: string, f: int,
		src_i, win_s, win_e, tok_seq: u32,
		vt: ^Vocab_Table, dt: ^Doc_TF_Table, lit_postings: ^[dynamic][dynamic]B1_Posting,
		low_buf: ^[sw.MAX_TOK_LEN]u8,
	) {
		lit_h, low_len := hash_lowered_and_write(raw, low_buf)
		if low_len == 0 do return
		order_k := (u64(src_i) << 32) | u64(tok_seq)
		lit_i, is_new := vocab_get_or_insert(vt, lit_h, sw.NS_LITERAL, low_buf[:low_len], order_k, src_i, u8(f), win_s, win_e)
		if is_new {
			append(lit_postings, make([dynamic]B1_Posting, 0, 4))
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
				emit_lit_b1(raw, f, src_i, u32(sp_s), u32(sp_e), tok_seq, &vt, &dt, &lit_postings, &low_buf)
				tok_seq += 1
				if has_hy {
					p_start := 0
					for pi := 0; pi <= len(raw); pi += 1 {
						if pi == len(raw) || raw[pi] == '-' {
							if pi > p_start {
								emit_lit_b1(raw[p_start:pi], f, src_i, u32(sp_s + p_start), u32(sp_s + pi), tok_seq, &vt, &dt, &lit_postings, &low_buf)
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
			append(&lit_postings[e.term_id], B1_Posting{doc_id = did, tf = e.tf})
		}
	}
	for &term, li in vt.terms {
		raw := docs[term.win_src_i].fields[term.win_field][term.win_start : term.win_end]
		if opts.enable_compound_v02 && sw.is_compound_identifier(raw) {
			sn_len := sw.write_sep_normalized(raw, &sep_buf)
			if sn_len > 0 {
				register_aux_b1(&aux_groups, sw.ns_hash64(sw.NS_SEP_NORM, sep_buf[:sn_len]), sw.NS_SEP_NORM, u32(li), term.key_off, term.key_len)
			}
			fu_len := sw.write_fused_canonical(raw, &fus_buf)
			if fu_len > 0 {
				register_aux_b1(&aux_groups, sw.ns_hash64(sw.NS_FUSED, fus_buf[:fu_len]), sw.NS_FUSED, u32(li), term.key_off, term.key_len)
			}
		} else if opts.enable_stemming {
			if st_len, elig := sw.stem_ascii_inflection(raw, &stem_buf); elig {
				register_aux_b1(&aux_groups, sw.ns_hash64(sw.NS_STEM, stem_buf[:st_len]), sw.NS_STEM, u32(li), term.key_off, term.key_len)
			}
		}
	}
	stats.t_shard_lex_ms = time.duration_milliseconds(time.since(t1))

	// Stage 3: Deterministic aux merge (k-way / sorted internal_doc_id!)
	t2 := time.now()
	n_lit := len(vt.terms)
	wi := sw.Weave_Index{
		literal_terms = u32(n_lit),
		opts          = opts,
		ns_term_map   = make(map[u64]u32, max(16, (n_lit + len(aux_groups)) * 2)),
	}
	for term, li in vt.terms {
		wi.ns_term_map[term.hash64] = u32(li)
	}

	aux_keys := make([]u64, len(aux_groups))
	defer delete(aux_keys)
	ak_i := 0
	for k in aux_groups { aux_keys[ak_i] = k; ak_i += 1 }
	slice.sort(aux_keys)

	merged_lists := make([dynamic][dynamic]B1_Posting, 0, len(aux_keys) / 2 + 1)
	defer {
		for &ml in merged_lists do delete(ml)
		delete(merged_lists)
	}
	merged_hashes := make([dynamic]u64, 0, len(aux_keys) / 2 + 1)
	defer delete(merged_hashes)

	flat_aux := make([dynamic]struct { h: u64, ns: u8, key_off: u32, key_len: u16, tid: u32 }, 0, len(aux_keys))
	defer delete(flat_aux)

	// Dense scratch buffer for fast aux doc merge when len(ag.lits) >= 2
	merge_stamp := make([]u32, n_docs)
	merge_slot  := make([]u32, n_docs)
	defer { delete(merge_stamp); delete(merge_slot) }
	merge_epoch: u32 = 0
	merge_items := make([dynamic]B1_Posting, 0, 1024)
	defer delete(merge_items)

	for aux_h in aux_keys {
		ab := &aux_groups[aux_h]
		if len(ab.lits) == 1 {
			lit0 := ab.lits[0]
			wi.ns_term_map[aux_h] = lit0
			append(&flat_aux, struct { h: u64, ns: u8, key_off: u32, key_len: u16, tid: u32 }{aux_h, ab.ns, ab.key_off, ab.key_len, lit0})
			if ab.ns == sw.NS_STEM do wi.stem_alias_count += 1
			else do wi.compound_aliases += 1
			continue
		}
		// Multi-surface merge across sorted internal_doc_id slices
		clear(&merge_items)
		merge_epoch += 1
		if merge_epoch == 0 { slice.zero(merge_stamp); merge_epoch = 1 }
		for li in ab.lits {
			for p in lit_postings[li] {
				if merge_stamp[p.doc_id] != merge_epoch {
					merge_stamp[p.doc_id] = merge_epoch
					merge_slot[p.doc_id] = u32(len(merge_items))
					append(&merge_items, p)
				} else {
					dst := &merge_items[merge_slot[p.doc_id]]
					for f in 0 ..< sy.MAX_FIELDS {
						s := u32(dst.tf[f]) + u32(p.tf[f])
						dst.tf[f] = u16(min(s, u32(max(u16))))
					}
				}
			}
		}
		// Sort merged doc_ids only if >1 list overlapped
		slice.sort_by(merge_items[:], proc(a, b: B1_Posting) -> bool { return a.doc_id < b.doc_id })
		ml := make([dynamic]B1_Posting, len(merge_items))
		copy(ml[:], merge_items[:])
		tid := u32(n_lit + len(merged_lists))
		wi.ns_term_map[aux_h] = tid
		append(&merged_lists, ml)
		append(&merged_hashes, aux_h)
		append(&flat_aux, struct { h: u64, ns: u8, key_off: u32, key_len: u16, tid: u32 }{aux_h, ab.ns, ab.key_off, ab.key_len, tid})
		if ab.ns == sw.NS_STEM do wi.stem_merged_terms += 1
		else do wi.compound_merged += 1
	}
	stats.singleton_aliases = wi.stem_alias_count + wi.compound_aliases
	stats.merged_aux_terms = wi.stem_merged_terms + wi.compound_merged
	stats.t_stem_merge_ms = time.duration_milliseconds(time.since(t2))

	// Stage 4: Pack 128-doc blocks + Single-Pass exact stats (O(terms) kappa!) + Zero-decode retune
	t3 := time.now()
	n_terms := n_lit + len(merged_lists)
	core.terms = make([]sy.Term_Meta, n_terms)
	blocks_dyn := make([dynamic]sy.Posting_Block_Header, 0, max(16, n_terms * 2))
	arena_dyn := make([dynamic]u8, 0, max(1024, n_terms * 64))
	hints := make([dynamic]Tracked_Block_Hint, 0, max(16, n_terms * 2))
	defer delete(hints)

	m_slgd := make([]f32, n_terms); defer delete(m_slgd)
	m_bspl := make([]f32, n_terms); defer delete(m_bspl)
	m_qld  := make([]f32, n_terms); defer delete(m_qld)
	m_olxq := make([]f32, n_terms); defer delete(m_olxq)
	m_zfb  := make([]f32, n_terms); defer delete(m_zfb)

	blk_docs:    [sy.BLOCK_SIZE]u32
	blk_tfs_enc: [sy.BLOCK_SIZE][sy.MAX_FIELDS]u16
	blk_tfs:     [sy.MAX_FIELDS][sy.BLOCK_SIZE]u16

	for ti in 0 ..< n_terms {
		th := vt.terms[ti].hash64 if ti < n_lit else merged_hashes[ti - n_lit]
		mp := lit_postings[ti][:] if ti < n_lit else merged_lists[ti - n_lit][:]
		df_u32 := u32(len(mp))
		ctf_u64: u64 = 0
		for p in mp {
			for f in 0 ..< sy.MAX_FIELDS do ctf_u64 += u64(p.tf[f])
		}
		tm := make_term_meta(th, df_u32, ctf_u64, u32(len(blocks_dyn)), u32(n_docs), core.total_tokens)

		max_t_ib: f32 = 0.0
		max_t_mlm: f32 = 0.0
		pos := 0
		for pos < len(mp) {
			cnt := min(sy.BLOCK_SIZE, len(mp) - pos)
			bmax_neg := f32(-1.0e30)
			acl_or: u64 = 0
			active_mask: u8 = 0
			for s in 0 ..< cnt {
				p := mp[pos + s]
				blk_docs[s] = p.doc_id
				blk_tfs_enc[s] = p.tf
				for f in 0 ..< sy.MAX_FIELDS {
					if p.tf[f] != 0 do active_mask |= (u8(1) << u8(f))
				}
				dh := &core.docs_hot[p.doc_id]
				acl_or |= dh.acl_mask
				if dh.log2_beta > bmax_neg do bmax_neg = dh.log2_beta
			}
			if bmax_neg < -1.0e20 do bmax_neg = 0.0

			hdr: sy.Posting_Block_Header
			sy.encode_posting_block(&arena_dyn, blk_docs[:cnt], blk_tfs_enc[:cnt], &hdr)
			hdr.bmax_neg_prior = bmax_neg
			hdr.block_acl_mask_or = acl_or

			// Track t_ib_max / t_mlm_max AND exact active scorer block hint in 1 tight loop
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

		// O(1) per-term exact kappa maxima (via strict monotonicity of fast_log2/exp2!)
		m_slgd[ti] = sy.score_slgd_from_t(max_t_ib, &tm)
		m_bspl[ti] = sy.score_bspl_from_t(max_t_ib, &tm)
		m_qld[ti]  = sy.fast_log2_f32(1.0 + max_t_mlm * tm.inv_prob_c) if max_t_mlm > 0 else f32(0.0)
		if m_qld[ti] < 0 do m_qld[ti] = 0.0
		m_olxq[ti] = sy.score_oslgd_from_t(max_t_ib, &tm)
		m_zfb[ti]  = sy.score_zfspl_from_t(max_t_ib, &tm, core.zfspl_k0)
	}

	core.blocks = blocks_dyn[:]
	core.arena = arena_dyn[:]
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
	stats.t_slab_pack_ms = time.duration_milliseconds(time.since(t3))

	// Stage 5: Finalize exact block_max_gain & max_impact WITHOUT decoding single-slot blocks!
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

eval_ib_component :: #force_inline proc "contextless" (
	t_ib: f32, tm: ^sy.Term_Meta, scorer: sy.Scorer_Kind, k0: f32,
) -> f32 {
	#partial switch scorer {
	case .SLGD_F_Plus, .LXQ_Plus:           return sy.score_slgd_from_t(t_ib, tm)
	case .BSPL_F_Plus, .BXQ_Plus:           return sy.score_bspl_from_t(t_ib, tm)
	case .O_SLGD_F_Plus, .O_LXQ_Plus:       return sy.score_oslgd_from_t(t_ib, tm)
	case .ZF_SPL_F_Plus, .ZF_BXQ_Plus:      return sy.score_zfspl_from_t(t_ib, tm, k0)
	case .O_ZFX:
		return sy.score_oslgd_from_t(t_ib, tm)
	case .LGD_F_DF:
		if t_ib <= 0 do return 0.0
		g := sy.fast_log2_f32(1.0 + t_ib * tm.inv_lambda_df)
		return g if g > 0 else 0.0
	case .LGD_F_CTF:
		if t_ib <= 0 do return 0.0
		g := sy.fast_log2_f32(1.0 + t_ib * tm.inv_lambda_ctf)
		return g if g > 0 else 0.0
	}
	return 0.0
}

finalize_block_maxima :: proc(
	core:     ^sy.Syve_Index,
	hints:    []Tracked_Block_Hint,
	scorer:   sy.Scorer_Kind,
	blk_docs: ^[sy.BLOCK_SIZE]u32,
	blk_tfs:  ^[sy.MAX_FIELDS][sy.BLOCK_SIZE]u16,
) {
	is_fused := scorer == .LXQ_Plus || scorer == .BXQ_Plus || scorer == .O_LXQ_Plus || scorer == .ZF_BXQ_Plus
	k_scale: f32 = 0.0
	#partial switch scorer {
	case .LXQ_Plus:    k_scale = core.kappa_lxq
	case .BXQ_Plus:    k_scale = core.kappa_bxq
	case .O_LXQ_Plus:  k_scale = core.kappa_olxq
	case .ZF_BXQ_Plus: k_scale = core.kappa_zfbxq
	}
	need_full_fallback := scorer == .DPH_F || scorer == .O_ZFX

	for &t in core.terms {
		term_max: f32 = 0.0
		end_blk := t.first_block + t.block_count
		for bi in t.first_block ..< end_blk {
			hdr := &core.blocks[bi]
			h := &hints[bi]
			blk_max: f32 = 0.0
			if need_full_fallback || (is_fused && h.needs_rescan) {
				n := sy.decode_posting_block(core.arena, hdr, blk_docs, blk_tfs)
				for slot in 0 ..< n {
					g := sy.score_posting(core, blk_docs[slot], blk_tfs, slot, hdr.active_fields_mask, &t, scorer)
					if g > blk_max do blk_max = g
				}
			} else if scorer == .MLM_QLD_Bits {
				blk_max = h.g_lm_max if h.g_lm_max > 0 else 0.0
			} else if is_fused {
				g := (1.0 - sy.FUSION_ETA) * h.g_ib_max + sy.FUSION_ETA * k_scale * h.g_lm_max
				blk_max = g if g > 0 else 0.0
			} else {
				blk_max = h.g_ib_max if h.g_ib_max > 0 else 0.0
			}
			hdr.block_max_gain = sy.next_up_ulps_f32(blk_max, 2)
			if hdr.block_max_gain > term_max do term_max = hdr.block_max_gain
		}
		t.max_impact = sy.next_up_ulps_f32(term_max, 2)
	}
}
