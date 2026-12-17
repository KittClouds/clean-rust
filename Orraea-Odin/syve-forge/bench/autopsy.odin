package syve_forge_autopsy

// Step 0 (B0) Autopsy: Exact sub-stage timing, allocation count, peak live bytes,
// and OS PeakWorkingSetSize for Ring 2 (syve_weave.weave_build_index) at 1K, 10K, 50K.
// Strictly read-only imports; syve and syve-weave are untouched.

import "core:fmt"
import "core:math"
import "core:math/bits"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:sys/windows"
import "core:time"

import sy "../../syve/src"
import sw "../../syve-weave/src"

WEIGHTS :: [sy.MAX_FIELDS]f32{4.0, 2.0, 1.5, 1.0}

// ── Tracking Allocator (fast, zero-mutex single-thread autopsy) ───────────────

Autopsy_Alloc_State :: struct {
	backing:          mem.Allocator,
	total_allocs:     u64,
	total_reallocs:   u64,
	total_frees:      u64,
	current_live:     i64,
	peak_live:        i64,
	total_alloc_bytes: u64,
	hdr_map:          map[rawptr]int, // fallback size lookup if old_size==0
}

autopsy_allocator_proc :: proc(
	allocator_data: rawptr,
	mode: mem.Allocator_Mode,
	size, alignment: int,
	old_memory: rawptr,
	old_size: int,
	location := #caller_location,
) -> ([]u8, mem.Allocator_Error) {
	st := (^Autopsy_Alloc_State)(allocator_data)
	switch mode {
	case .Alloc, .Alloc_Non_Zeroed:
		res, err := st.backing.procedure(st.backing.data, mode, size, alignment, nil, 0, location)
		if err == nil {
			st.total_allocs += 1
			st.total_alloc_bytes += u64(size)
			st.current_live += i64(size)
			if st.current_live > st.peak_live do st.peak_live = st.current_live
		}
		return res, err
	case .Resize, .Resize_Non_Zeroed:
		res, err := st.backing.procedure(st.backing.data, mode, size, alignment, old_memory, old_size, location)
		if err == nil {
			if old_memory == nil do st.total_allocs += 1
			else do st.total_reallocs += 1
			if size > old_size do st.total_alloc_bytes += u64(size - old_size)
			st.current_live += i64(size) - i64(old_size)
			if st.current_live > st.peak_live do st.peak_live = st.current_live
		}
		return res, err
	case .Free:
		if old_memory != nil {
			st.total_frees += 1
			st.current_live -= i64(old_size)
			if st.current_live < 0 do st.current_live = 0
		}
		return st.backing.procedure(st.backing.data, mode, size, alignment, old_memory, old_size, location)
	case .Free_All, .Query_Features, .Query_Info:
		return st.backing.procedure(st.backing.data, mode, size, alignment, old_memory, old_size, location)
	}
	return nil, .Mode_Not_Implemented
}

autopsy_allocator :: proc(st: ^Autopsy_Alloc_State) -> mem.Allocator {
	return mem.Allocator{procedure = autopsy_allocator_proc, data = st}
}

reset_alloc_stats :: proc(st: ^Autopsy_Alloc_State) {
	st.total_allocs = 0
	st.total_reallocs = 0
	st.total_frees = 0
	st.current_live = 0
	st.peak_live = 0
	st.total_alloc_bytes = 0
}

// ── Exact syve-bridge Corpus Generator ────────────────────────────────────────

Lcg :: struct { s: u64 }

lcg_next :: proc(r: ^Lcg) -> u64 {
	r.s = r.s * 6364136223846793005 + 1442695040888963407
	return r.s >> 33
}

make_word :: proc(i: int) -> string {
	buf: [3]u8
	buf[0] = 'q'
	buf[1] = u8('a' + (i / 26) % 26)
	buf[2] = u8('a' + i % 26)
	return strings.clone(string(buf[:]))
}

make_body :: proc(rng: ^Lcg, vocab: []string, target: int) -> string {
	sb := strings.builder_make()
	for strings.builder_len(sb) < target {
		strings.write_string(&sb, vocab[lcg_next(rng) % u64(len(vocab))])
		switch lcg_next(rng) % 9 {
		case 0: strings.write_string(&sb, "(x) { ")
		case 1: strings.write_string(&sb, "; ")
		case 2: strings.write_string(&sb, "\n")
		case:   strings.write_byte(&sb, ' ')
		}
	}
	return strings.to_string(sb)
}

build_bridge_corpus :: proc(n: int) -> (docs: []sw.Weave_Doc_Input, texts: []string, total_bytes: u64) {
	vocab := make([]string, 2000)
	defer { for w in vocab do delete(w); delete(vocab) }
	for i in 0 ..< len(vocab) do vocab[i] = make_word(i)

	docs = make([]sw.Weave_Doc_Input, n)
	texts = make([]string, n)
	rng := Lcg{s = 0x5EED_0002}
	for i in 0 ..< n {
		size := 1024 + int(lcg_next(&rng) % 3073)
		texts[i] = make_body(&rng, vocab, size)
		total_bytes += u64(len(texts[i]))
		acl: u64 = 0x01 if lcg_next(&rng) % 4 == 0 else 0xFF
		var_fields: [sy.MAX_FIELDS]string
		var_fields[sy.MAX_FIELDS - 1] = texts[i]
		docs[i] = sw.Weave_Doc_Input{
			ext_doc_id = u32(i),
			acl_mask   = acl,
			fields     = var_fields,
		}
	}
	return
}

peak_ws_bytes :: proc() -> u64 {
	pmc: windows.PROCESS_MEMORY_COUNTERS
	pmc.cb = size_of(windows.PROCESS_MEMORY_COUNTERS)
	if !windows.GetProcessMemoryInfo(windows.GetCurrentProcess(), &pmc, pmc.cb) do return 0
	return u64(pmc.PeakWorkingSetSize)
}

// ── Replicated Ring 2+1 Instrumenting Sub-Stage Pass ───────────────────────────

Stage_Metrics :: struct {
	b0_e2e_ms:                    f64,
	b0_e2e_allocs:                u64,
	b0_e2e_reallocs:              u64,
	b0_e2e_peak_live_bytes:       i64,
	b0_e2e_total_alloc_bytes:     u64,
	t_lex_stem_compound_ms:       f64,
	t_doc_input_handoff_ms:       f64,
	t_posting_accum_and_sort_ms:  f64,
	t_block_pack_and_stats_ms:    f64,
	t_vocab_map_build_ms:         f64,
	a_lex_allocs:                 u64,
	b_handoff_allocs:             u64,
	c_accum_sort_allocs:          u64,
	d_pack_stats_allocs:          u64,
	e_vocab_map_allocs:           u64,
	num_docs:                     u32,
	num_terms:                    u32,
	num_blocks:                   u32,
	arena_bytes:                  u64,
	peak_working_set_bytes:       u64,
}

Aux_Group :: struct {
	ns:   u8,
	lits: [dynamic]u32,
}

Mapped_Posting :: struct {
	doc_id: u32,
	tf:     [sy.MAX_FIELDS]u16,
}

to_lower_ascii :: #force_inline proc "contextless" (b: u8) -> u8 {
	return b + 32 if (b >= 'A' && b <= 'Z') else b
}

write_lowercased_local :: proc "contextless" (raw: string, buf: ^[sw.MAX_TOK_LEN]u8) -> int {
	lim := min(len(raw), sw.MAX_TOK_LEN)
	for i in 0 ..< lim do buf[i] = to_lower_ascii(raw[i])
	return lim
}

has_hyphen_local :: proc "contextless" (raw: string) -> bool {
	for i in 0 ..< len(raw) { if raw[i] == '-' do return true }
	return false
}

add_tf_sat :: #force_inline proc "contextless" (dst: ^[sy.MAX_FIELDS]u16, field_idx: int, delta: u32) {
	s := u32(dst[field_idx]) + delta
	dst[field_idx] = u16(min(s, u32(max(u16))))
}

merge_tf_sat :: #force_inline proc "contextless" (dst: ^[sy.MAX_FIELDS]u16, src: [sy.MAX_FIELDS]u16) {
	for f in 0 ..< sy.MAX_FIELDS {
		s := u32(dst[f]) + u32(src[f])
		dst[f] = u16(min(s, u32(max(u16))))
	}
}

doc_len_bucket_local :: #force_inline proc "contextless" (total_len: u32) -> u32 {
	if total_len == 0 do return 0
	return u32(32 - bits.leading_zeros(total_len))
}

median_f32_positive :: proc(vals: ^[dynamic]f32) -> f32 {
	w := 0
	for v in vals^ {
		if v > 0 { vals^[w] = v; w += 1 }
	}
	resize(vals, w)
	if w == 0 do return 1.0
	slice.sort(vals^[:])
	if (w & 1) == 1 do return vals^[w / 2]
	return 0.5 * (vals^[w / 2 - 1] + vals^[w / 2])
}

run_autopsy :: proc(n: int) {
	docs, texts, total_bytes := build_bridge_corpus(n)
	defer {
		for s in texts do delete(s)
		delete(texts)
		delete(docs)
	}

	st := Autopsy_Alloc_State{backing = context.allocator}
	a := autopsy_allocator(&st)

	weights := WEIGHTS
	m: Stage_Metrics
	// 1. Direct End-to-End B0
	{
		reset_alloc_stats(&st)
		context.allocator = a
		t0 := time.now()
		wi := sw.weave_build_index(docs, WEIGHTS, .ZF_BXQ_Plus)
		m.b0_e2e_ms = time.duration_milliseconds(time.since(t0))
		m.b0_e2e_allocs = st.total_allocs
		m.b0_e2e_reallocs = st.total_reallocs
		m.b0_e2e_peak_live_bytes = st.peak_live
		m.b0_e2e_total_alloc_bytes = st.total_alloc_bytes
		m.num_docs = wi.core.num_docs
		m.num_terms = u32(len(wi.core.terms))
		m.num_blocks = u32(len(wi.core.blocks))
		m.arena_bytes = u64(len(wi.core.arena))
		sw.weave_index_destroy(&wi)
		context.allocator = st.backing
	}

	// 2. Instrumented 5-stage Sub-Stage Autopsy (matching sw.weave_build_index + sy.syve_build_index 1:1)
	context.allocator = a
	defer { context.allocator = st.backing }

	opts := sw.DEFAULT_WEAVE_BUILD_OPTIONS
	cfg := opts.syve_cfg

	// Stage A: Lex + Stem + Compound extraction & doc posting accumulation into per-term dynamic lists
	reset_alloc_stats(&st)
	tA := time.now()

	raw_docs := make([]sy.Raw_Doc, len(docs))
	defer delete(raw_docs)
	lit_hash_to_idx := make(map[u64]u32, 4096)
	defer delete(lit_hash_to_idx)
	lit_hashes := make([dynamic]u64, 0, 4096)
	defer delete(lit_hashes)
	lit_postings := make([dynamic][dynamic]sy.Raw_Posting, 0, 4096)
	defer {
		for &lp in lit_postings do delete(lp)
		delete(lit_postings)
	}
	aux_groups := make(map[u64]Aux_Group, 2048)
	defer {
		for _, &ag in aux_groups do delete(ag.lits)
		delete(aux_groups)
	}
	doc_lit_tf := make(map[u32][sy.MAX_FIELDS]u16, 128)
	defer delete(doc_lit_tf)

	low_buf:  [sw.MAX_TOK_LEN]u8
	sep_buf:  [sw.MAX_TOK_LEN]u8
	fus_buf:  [sw.MAX_TOK_LEN]u8
	stem_buf: [sw.MAX_TOK_LEN]u8

	register_aux :: proc(aux_groups: ^map[u64]Aux_Group, h: u64, ns: u8, lit_i: u32) {
		ag, ok := &aux_groups^[h]
		if !ok {
			aux_groups^[h] = Aux_Group{ns = ns, lits = make([dynamic]u32, 0, 2)}
			ag = &aux_groups^[h]
		}
		for existing in ag.lits {
			if existing == lit_i do return
		}
		append(&ag.lits, lit_i)
	}

	emit_literal :: proc(
		raw: string, field_idx: int, opts: sw.Weave_Build_Options,
		lit_hash_to_idx: ^map[u64]u32, lit_hashes: ^[dynamic]u64, lit_postings: ^[dynamic][dynamic]sy.Raw_Posting,
		aux_groups: ^map[u64]Aux_Group, doc_lit_tf: ^map[u32][sy.MAX_FIELDS]u16,
		low_buf, sep_buf, fus_buf, stem_buf: ^[sw.MAX_TOK_LEN]u8,
	) {
		low_len := write_lowercased_local(raw, low_buf)
		if low_len == 0 do return
		lit_h := sw.ns_hash64(sw.NS_LITERAL, low_buf[:low_len])
		lit_i, exists := lit_hash_to_idx^[lit_h]
		if !exists {
			lit_i = u32(len(lit_hashes^))
			lit_hash_to_idx^[lit_h] = lit_i
			append(lit_hashes, lit_h)
			append(lit_postings, make([dynamic]sy.Raw_Posting, 0, 4))
			if opts.enable_compound_v02 && sw.is_compound_identifier(raw) {
				sn_len := sw.write_sep_normalized(raw, sep_buf)
				if sn_len > 0 do register_aux(aux_groups, sw.ns_hash64(sw.NS_SEP_NORM, sep_buf[:sn_len]), sw.NS_SEP_NORM, lit_i)
				fu_len := sw.write_fused_canonical(raw, fus_buf)
				if fu_len > 0 do register_aux(aux_groups, sw.ns_hash64(sw.NS_FUSED, fus_buf[:fu_len]), sw.NS_FUSED, lit_i)
			} else if opts.enable_stemming {
				if st_len, elig := sw.stem_ascii_inflection(raw, stem_buf); elig {
					register_aux(aux_groups, sw.ns_hash64(sw.NS_STEM, stem_buf[:st_len]), sw.NS_STEM, lit_i)
				}
			}
		}
		cur := doc_lit_tf^[lit_i]
		add_tf_sat(&cur, field_idx, 1)
		doc_lit_tf^[lit_i] = cur
	}

	for d, di in docs {
		clear(&doc_lit_tf)
		fl: [sy.MAX_FIELDS]u32
		for f in 0 ..< sy.MAX_FIELDS {
			txt := d.fields[f]
			pos := 0
			cnt: u32 = 0
			for {
				sp, ok := sw.next_raw_token(txt, &pos)
				if !ok do break
				raw := txt[sp.start:sp.end]
				emit_literal(raw, f, opts, &lit_hash_to_idx, &lit_hashes, &lit_postings, &aux_groups, &doc_lit_tf, &low_buf, &sep_buf, &fus_buf, &stem_buf)
				cnt += 1
				if has_hyphen_local(raw) {
					p_start := 0
					for pi := 0; pi <= len(raw); pi += 1 {
						if pi == len(raw) || raw[pi] == '-' {
							if pi > p_start {
								emit_literal(raw[p_start:pi], f, opts, &lit_hash_to_idx, &lit_hashes, &lit_postings, &aux_groups, &doc_lit_tf, &low_buf, &sep_buf, &fus_buf, &stem_buf)
							}
							p_start = pi + 1
						}
					}
				}
			}
			fl[f] = cnt
		}
		raw_docs[di] = sy.Raw_Doc{ext_doc_id = d.ext_doc_id, acl_mask = d.acl_mask, field_len = fl}
		for lit_i, tf_arr in doc_lit_tf {
			append(&lit_postings[lit_i], sy.Raw_Posting{ext_doc_id = d.ext_doc_id, tf = tf_arr})
		}
	}
	m.t_lex_stem_compound_ms = time.duration_milliseconds(time.since(tA))
	m.a_lex_allocs = st.total_allocs + st.total_reallocs

	// Stage B: Doc-input / aux-term merge handoff into syve
	reset_alloc_stats(&st)
	tB := time.now()
	n_lit := len(lit_hashes)
	final_terms := make([dynamic]sy.Raw_Term_Input, 0, n_lit + len(aux_groups))
	defer delete(final_terms)
	for li in 0 ..< n_lit {
		append(&final_terms, sy.Raw_Term_Input{term_hash = lit_hashes[li], postings = lit_postings[li][:]})
	}
	aux_keys := make([]u64, len(aux_groups))
	defer delete(aux_keys)
	ak_i := 0
	for k in aux_groups { aux_keys[ak_i] = k; ak_i += 1 }
	slice.sort(aux_keys)

	merged_lists := make([dynamic][dynamic]sy.Raw_Posting, 0, len(aux_keys) / 2 + 1)
	defer { for &ml in merged_lists do delete(ml); delete(merged_lists) }
	merge_map := make(map[u32][sy.MAX_FIELDS]u16, 256)
	defer delete(merge_map)

	for aux_h in aux_keys {
		ag := aux_groups[aux_h]
		if len(ag.lits) == 1 do continue
		clear(&merge_map)
		for li in ag.lits {
			for p in lit_postings[li] {
				cur := merge_map[p.ext_doc_id]
				merge_tf_sat(&cur, p.tf)
				merge_map[p.ext_doc_id] = cur
			}
		}
		ml := make([dynamic]sy.Raw_Posting, 0, len(merge_map))
		for did, tf_arr in merge_map do append(&ml, sy.Raw_Posting{ext_doc_id = did, tf = tf_arr})
		append(&merged_lists, ml)
		append(&final_terms, sy.Raw_Term_Input{term_hash = aux_h, postings = merged_lists[len(merged_lists) - 1][:]})
	}
	m.t_doc_input_handoff_ms = time.duration_milliseconds(time.since(tB))
	m.b_handoff_allocs = st.total_allocs + st.total_reallocs

	// Stage E1 + C setup: measure Vocab Maps vs Doc Sort + Posting Accumulation & Sort
	// Build syve maps separately to isolate t_vocab_map_build_ms cleanly.
	reset_alloc_stats(&st)
	tE := time.now()
	ns_term_map := make(map[u64]u32, max(16, len(raw_docs) * 4))
	defer delete(ns_term_map)
	for li in 0 ..< n_lit do ns_term_map[lit_hashes[li]] = u32(li)
	tid_seq := u32(n_lit)
	for aux_h in aux_keys {
		ag := aux_groups[aux_h]
		if len(ag.lits) == 1 {
			ns_term_map[aux_h] = ag.lits[0]
		} else {
			ns_term_map[aux_h] = tid_seq
			tid_seq += 1
		}
	}
	ext_to_int := make(map[u32]u32, max(16, len(raw_docs) * 2))
	defer delete(ext_to_int)
	term_hash_map := make(map[u64]u32, max(16, len(final_terms) * 2))
	defer delete(term_hash_map)
	// Populate placeholder keys to count real map insert cost
	for rd, ri in raw_docs do ext_to_int[rd.ext_doc_id] = u32(ri)
	for rt, ti in final_terms do term_hash_map[rt.term_hash] = u32(ti)
	m.t_vocab_map_build_ms = time.duration_milliseconds(time.since(tE))
	m.e_vocab_map_allocs = st.total_allocs + st.total_reallocs

	// Stage C: Doc sorting + Docs_Hot/Cold + Per-term posting remap + Sort
	reset_alloc_stats(&st)
	tC := time.now()
	idx := sy.Syve_Index{
		num_docs      = u32(len(raw_docs)),
		weights       = WEIGHTS,
		active_scorer = .ZF_BXQ_Plus,
		cfg           = cfg,
		zfspl_k0      = cfg.zfspl_k0,
		adaptive_cfg  = sy.DEFAULT_ADAPTIVE_CONFIG,
	}
	Sort_Doc_Item :: struct { acl: u64, bucket: u32, ext_id: u32, src_i: int }
	order := make([]Sort_Doc_Item, len(raw_docs))
	defer delete(order)
	field_sum: [sy.MAX_FIELDS]u64
	field_cnt: [sy.MAX_FIELDS]u64
	total_toks: u64 = 0
	univ_acl: u64 = max(u64)
	for d, i in raw_docs {
		univ_acl &= d.acl_mask
		tot: u32 = 0
		for f in 0 ..< sy.MAX_FIELDS {
			fl := d.field_len[f]
			tot += fl
			if fl > 0 { field_sum[f] += u64(fl); field_cnt[f] += 1 }
		}
		total_toks += u64(tot)
		order[i] = Sort_Doc_Item{acl = d.acl_mask, bucket = doc_len_bucket_local(tot), ext_id = d.ext_doc_id, src_i = i}
	}
	idx.total_tokens = max(u64(1), total_toks)
	idx.universal_acl_mask = univ_acl
	slice.sort_by(order, proc(a, b: Sort_Doc_Item) -> bool {
		if a.acl != b.acl do return a.acl < b.acl
		if a.bucket != b.bucket do return a.bucket < b.bucket
		return a.ext_id < b.ext_id
	})
	// Update ext_to_int cleanly as syve does
	for it, int_i in order do ext_to_int[raw_docs[it.src_i].ext_doc_id] = u32(int_i)

	gamma_dir_f64 := f64(cfg.mlm_gamma_dir)
	ib_delta_f64  := f64(cfg.ib_delta)
	ib_c_f64      := f64(cfg.ib_c)
	w_active_sum: f64 = 0.0
	for f in 0 ..< sy.MAX_FIELDS {
		if field_cnt[f] > 0 && weights[f] > 0 {
			idx.avg_dl[f] = f64(field_sum[f]) / f64(field_cnt[f])
			idx.mu_dir[f] = gamma_dir_f64 * idx.avg_dl[f]
			w_active_sum += f64(weights[f])
		}
	}
	if w_active_sum > 0 {
		for f in 0 ..< sy.MAX_FIELDS {
			if idx.avg_dl[f] > 0 && weights[f] > 0 do idx.alpha_dir[f] = f64(weights[f]) / w_active_sum
		}
	}
	beta_avg: f64 = 0.0
	for f in 0 ..< sy.MAX_FIELDS {
		if idx.avg_dl[f] > 0 && idx.alpha_dir[f] > 0 do beta_avg += idx.alpha_dir[f] * idx.mu_dir[f] / (idx.avg_dl[f] + idx.mu_dir[f])
	}
	if beta_avg <= 0 do beta_avg = 1.0
	for f in 0 ..< sy.MAX_FIELDS {
		if idx.avg_dl[f] > 0 && idx.alpha_dir[f] > 0 {
			r := idx.alpha_dir[f] / ((idx.avg_dl[f] + idx.mu_dir[f]) * beta_avg)
			idx.mlm_ref[f] = f32(r); idx.mlm_inv_ref[f] = f32(1.0 / r)
		}
	}
	idx.docs_hot = make([]sy.Doc_Hot, len(raw_docs))
	idx.docs_cold = make([]sy.Doc_Cold, len(raw_docs))
	defer { delete(idx.docs_hot); delete(idx.docs_cold) }
	for it, int_i in order {
		rd := raw_docs[it.src_i]
		tot: u32 = 0
		beta_d: f64 = 0.0
		for f in 0 ..< sy.MAX_FIELDS {
			fl := rd.field_len[f]; tot += fl; idx.docs_cold[int_i].field_len[f] = fl
			if idx.avg_dl[f] > 0 && idx.alpha_dir[f] > 0 do beta_d += idx.alpha_dir[f] * (idx.mu_dir[f] / (f64(fl) + idx.mu_dir[f]))
		}
		if beta_d <= 0 do beta_d = 1.0
		if beta_d > 1.0 do beta_d = 1.0
		idx.docs_cold[int_i].total_len = tot
		dh := sy.Doc_Hot{acl_mask = rd.acl_mask, ext_doc_id = rd.ext_doc_id, log2_beta = math.log2(f32(beta_d))}
		if dh.log2_beta > 0 do dh.log2_beta = 0.0
		for f in 0 ..< sy.MAX_FIELDS {
			fl := rd.field_len[f]
			if fl > 0 && idx.avg_dl[f] > 0 do dh.ib_mul[f] = f32(f64(weights[f]) * (ib_delta_f64 + math.log2(1.0 + ib_c_f64 * (idx.avg_dl[f] / f64(fl)))))
			if idx.avg_dl[f] > 0 && idx.alpha_dir[f] > 0 do dh.mlm_mul[f] = f32(idx.alpha_dir[f] / ((f64(fl) + idx.mu_dir[f]) * beta_d))
		}
		idx.docs_hot[int_i] = dh
	}

	// Remap & sort postings per term into reusable scratch (plus track allocation just like syve)
	all_mapped := make([][]Mapped_Posting, len(final_terms))
	defer { for am in all_mapped do delete(am); delete(all_mapped) }
	for rt, ti in final_terms {
		mapped := make([dynamic]Mapped_Posting, 0, len(rt.postings))
		for p in rt.postings {
			if did, ok := ext_to_int[p.ext_doc_id]; ok {
				append(&mapped, Mapped_Posting{doc_id = did, tf = p.tf})
			}
		}
		slice.sort_by(mapped[:], proc(a, b: Mapped_Posting) -> bool { return a.doc_id < b.doc_id })
		w := 0
		for p in mapped {
			if w > 0 && mapped[w - 1].doc_id == p.doc_id {
				for f in 0 ..< sy.MAX_FIELDS {
					s := u32(mapped[w - 1].tf[f]) + u32(p.tf[f])
					mapped[w - 1].tf[f] = u16(min(s, u32(max(u16))))
				}
			} else {
				mapped[w] = p; w += 1
			}
		}
		all_mapped[ti] = mapped[:w]
	}
	m.t_posting_accum_and_sort_ms = time.duration_milliseconds(time.since(tC))
	m.c_accum_sort_allocs = st.total_allocs + st.total_reallocs

	// Stage D: Pack 128-doc blocks + stats + syve_retune_scorer
	reset_alloc_stats(&st)
	tD := time.now()
	idx.terms = make([]sy.Term_Meta, len(final_terms))
	blocks_dyn := make([dynamic]sy.Posting_Block_Header, 0, max(16, len(final_terms)))
	arena_dyn := make([dynamic]u8, 0, max(1024, len(final_terms) * 32))
	defer { delete(idx.terms); delete(blocks_dyn); delete(arena_dyn) }

	m_slgd := make([dynamic]f32, 0, len(final_terms)); defer delete(m_slgd)
	m_bspl := make([dynamic]f32, 0, len(final_terms)); defer delete(m_bspl)
	m_qld  := make([dynamic]f32, 0, len(final_terms)); defer delete(m_qld)
	m_olxq := make([dynamic]f32, 0, len(final_terms)); defer delete(m_olxq)
	m_zfb  := make([dynamic]f32, 0, len(final_terms)); defer delete(m_zfb)

	n_f64 := f64(len(raw_docs))
	c_f64 := f64(idx.total_tokens)
	blk_docs:    [sy.BLOCK_SIZE]u32
	blk_tfs:     [sy.MAX_FIELDS][sy.BLOCK_SIZE]u16
	blk_tfs_enc: [sy.BLOCK_SIZE][sy.MAX_FIELDS]u16

	for rt, ti in final_terms {
		mp := all_mapped[ti]
		df_u32 := u32(len(mp))
		ctf_u64: u64 = 0
		for p in mp { for f in 0 ..< sy.MAX_FIELDS do ctf_u64 += u64(p.tf[f]) }
		if ctf_u64 == 0 do ctf_u64 = u64(df_u32)
		lam_df := (f64(df_u32) + 0.5) / (n_f64 + 1.0)
		lam_ctf := (f64(ctf_u64) + 0.5) / (n_f64 + 1.0)
		df_f64 := max(f64(1.0), f64(df_u32))
		ctf_f64 := max(df_f64, f64(ctf_u64))
		burst := ctf_f64 / df_f64
		eps_1m := max(f64(0.0), 1.0 - lam_df)
		rho_f64 := max(f64(1.0e-12), (n_f64 - f64(df_u32) + 0.5) / (f64(df_u32) + 0.5))
		ln1p_rho := math.ln(1.0 + rho_f64)
		log21p_rho := ln1p_rho * f64(1.44269504088896340736)
		c_exc := rho_f64 / ln1p_rho - 1.0
		if c_exc < 0 do c_exc = 0

		tm := sy.Term_Meta{
			term_hash            = rt.term_hash,
			ctf                  = ctf_u64,
			df                   = df_u32,
			first_block          = u32(len(blocks_dyn)),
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
		max_s, max_b, max_q, max_o, max_z: f32 = 0, 0, 0, 0, 0
		pos := 0
		for pos < len(mp) {
			cnt := min(sy.BLOCK_SIZE, len(mp) - pos)
			bmax_neg := f32(-1.0e30)
			acl_or: u64 = 0
			for f in 0 ..< sy.MAX_FIELDS {
				for s in 0 ..< cnt do blk_tfs[f][s] = 0
			}
			for s in 0 ..< cnt {
				p := mp[pos + s]
				blk_docs[s] = p.doc_id
				blk_tfs_enc[s] = p.tf
				for f in 0 ..< sy.MAX_FIELDS do blk_tfs[f][s] = p.tf[f]
				dh := &idx.docs_hot[p.doc_id]
				acl_or |= dh.acl_mask
				if dh.log2_beta > bmax_neg do bmax_neg = dh.log2_beta
			}
			if bmax_neg < -1.0e20 do bmax_neg = 0.0
			hdr: sy.Posting_Block_Header
			sy.encode_posting_block(&arena_dyn, blk_docs[:cnt], blk_tfs_enc[:cnt], &hdr)
			hdr.bmax_neg_prior = bmax_neg
			hdr.block_acl_mask_or = acl_or
			for s in 0 ..< cnt {
				gs := sy.score_posting(&idx, blk_docs[s], &blk_tfs, s, hdr.active_fields_mask, &tm, .SLGD_F_Plus)
				gb := sy.score_posting(&idx, blk_docs[s], &blk_tfs, s, hdr.active_fields_mask, &tm, .BSPL_F_Plus)
				gq := sy.score_posting(&idx, blk_docs[s], &blk_tfs, s, hdr.active_fields_mask, &tm, .MLM_QLD_Bits)
				go_ := sy.score_posting(&idx, blk_docs[s], &blk_tfs, s, hdr.active_fields_mask, &tm, .O_SLGD_F_Plus)
				gz := sy.score_posting(&idx, blk_docs[s], &blk_tfs, s, hdr.active_fields_mask, &tm, .ZF_SPL_F_Plus)
				if gs > max_s do max_s = gs
				if gb > max_b do max_b = gb
				if gq > max_q do max_q = gq
				if go_ > max_o do max_o = go_
				if gz > max_z do max_z = gz
			}
			append(&blocks_dyn, hdr)
			pos += cnt
		}
		tm.block_count = u32(len(blocks_dyn)) - tm.first_block
		idx.terms[ti] = tm
		append(&m_slgd, max_s); append(&m_bspl, max_b); append(&m_qld, max_q)
		append(&m_olxq, max_o); append(&m_zfb, max_z)
	}
	idx.blocks = blocks_dyn[:]
	idx.arena = arena_dyn[:]
	ms := median_f32_positive(&m_slgd)
	mb := median_f32_positive(&m_bspl)
	mq := median_f32_positive(&m_qld)
	mo := median_f32_positive(&m_olxq)
	mz := median_f32_positive(&m_zfb)
	idx.kappa_lxq = ms / mq
	idx.kappa_bxq = mb / mq
	idx.kappa_oz = mo / mz
	idx.kappa_olxq = mo / mq
	idx.kappa_zfbxq = mz / mq
	sy.syve_retune_scorer(&idx, .ZF_BXQ_Plus)
	m.t_block_pack_and_stats_ms = time.duration_milliseconds(time.since(tD))
	m.d_pack_stats_allocs = st.total_allocs + st.total_reallocs

	// Note: arena_dyn & blocks_dyn need clearing before slice aliases go out of scope; defer deletes them
	idx.blocks = nil
	idx.arena = nil
	m.peak_working_set_bytes = peak_ws_bytes()

	sub_sum := m.t_lex_stem_compound_ms + m.t_doc_input_handoff_ms + m.t_posting_accum_and_sort_ms + m.t_block_pack_and_stats_ms + m.t_vocab_map_build_ms
	fmt.printf("=== B0 AUTOPSY n=%d (raw_bytes=%d) ===\n", n, total_bytes)
	fmt.printf("  b0_e2e_ms                   = %.3f ms  (allocs=%d reallocs=%d peak_live=%.2f MiB total_alloc=%.2f MiB)\n",
		m.b0_e2e_ms, m.b0_e2e_allocs, m.b0_e2e_reallocs, f64(m.b0_e2e_peak_live_bytes)/f64(1<<20), f64(m.b0_e2e_total_alloc_bytes)/f64(1<<20))
	fmt.printf("  t_lex_stem_compound_ms      = %.3f ms  (allocs+reallocs=%d)\n", m.t_lex_stem_compound_ms, m.a_lex_allocs)
	fmt.printf("  t_doc_input_handoff_ms      = %.3f ms  (allocs+reallocs=%d)\n", m.t_doc_input_handoff_ms, m.b_handoff_allocs)
	fmt.printf("  t_posting_accum_and_sort_ms = %.3f ms  (allocs+reallocs=%d)\n", m.t_posting_accum_and_sort_ms, m.c_accum_sort_allocs)
	fmt.printf("  t_block_pack_and_stats_ms   = %.3f ms  (allocs+reallocs=%d)\n", m.t_block_pack_and_stats_ms, m.d_pack_stats_allocs)
	fmt.printf("  t_vocab_map_build_ms        = %.3f ms  (allocs+reallocs=%d)\n", m.t_vocab_map_build_ms, m.e_vocab_map_allocs)
	fmt.printf("  sub_stage_sum_ms            = %.3f ms  | terms=%d blocks=%d arena=%.2f MiB | peak_ws=%.2f MiB\n",
		sub_sum, m.num_terms, m.num_blocks, f64(m.arena_bytes)/f64(1<<20), f64(m.peak_working_set_bytes)/f64(1<<20))
}

main :: proc() {
	n := 1000
	if len(os.args) > 1 {
		if v, ok := strconv.parse_int(os.args[1]); ok && v > 0 do n = v
	}
	run_autopsy(n)
}
