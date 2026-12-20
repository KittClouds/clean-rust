package syve_weave

// Ring 2 Index Builder:
// - Namespace 0x00: 100% pure literal terms (zero df/ctf/tf pollution!)
// - Namespace 0x01: M04.2b protected-ID stems (>=2 distinct surfaces -> merged list; 1 surface -> 0-byte singleton alias!)
// - Namespace 0x02 / 0x03: COMPOUND_V02 whole-identifier sep-norm & fused canonical forms (same singleton aliasing!)
// Builds immutable Ring 1 sy.Syve_Index underneath.

import "core:slice"
import sy "../../syve/src"

weave_index_destroy :: proc(wi: ^Weave_Index) {
	if wi == nil do return
	sy.syve_index_destroy(&wi.core)
	delete(wi.ns_term_map)
	wi^ = {}
}

weave_retune_scorer :: proc(wi: ^Weave_Index, scorer: sy.Scorer_Kind) {
	if wi == nil do return
	sy.syve_retune_scorer(&wi.core, scorer)
}

@(private)
add_tf_sat :: #force_inline proc "contextless" (dst: ^[sy.MAX_FIELDS]u16, f: int, delta: u16) {
	s := u32(dst[f]) + u32(delta)
	dst[f] = u16(min(s, u32(max(u16))))
}

@(private)
merge_tf_sat :: #force_inline proc "contextless" (dst: ^[sy.MAX_FIELDS]u16, src: [sy.MAX_FIELDS]u16) {
	for f in 0 ..< sy.MAX_FIELDS {
		s := u32(dst[f]) + u32(src[f])
		dst[f] = u16(min(s, u32(max(u16))))
	}
}

weave_build_index :: proc(
	docs:    []Weave_Doc_Input,
	weights: [sy.MAX_FIELDS]f32,
	scorer:  sy.Scorer_Kind = .O_LXQ_Plus,
	opts:    Weave_Build_Options = DEFAULT_WEAVE_BUILD_OPTIONS,
) -> Weave_Index {
	n_docs := len(docs)
	wi := Weave_Index{
		opts        = opts,
		ns_term_map = make(map[u64]u32, max(64, n_docs * 16)),
	}
	if n_docs == 0 do return wi

	raw_docs := make([]sy.Raw_Doc, n_docs)
	defer delete(raw_docs)

	// Literal term registry (namespace 0x00)
	lit_hash_to_idx := make(map[u64]u32, max(256, n_docs * 16))
	defer delete(lit_hash_to_idx)
	lit_hashes := make([dynamic]u64, 0, max(256, n_docs * 16))
	defer delete(lit_hashes)
	lit_postings := make([dynamic][dynamic]sy.Raw_Posting, 0, max(256, n_docs * 16))
	defer {
		for &pl in lit_postings do delete(pl)
		delete(lit_postings)
	}

	// Auxiliary namespace grouping: aux_hash -> list of distinct literal indices mapping to it
	// Enables exact singleton aliasing (1 literal -> 0 extra posting bytes) vs merged posting list (>= 2 literals)
	Aux_Group :: struct {
		ns:   u8,
		lits: [dynamic]u32,
	}
	aux_groups := make(map[u64]Aux_Group, max(256, n_docs * 8))
	defer {
		for _, &ag in aux_groups do delete(ag.lits)
		delete(aux_groups)
	}

	register_aux :: proc(groups: ^map[u64]Aux_Group, aux_h: u64, ns: u8, lit_i: u32) {
		ag, ok := &groups^[aux_h]
		if !ok {
			l := make([dynamic]u32, 0, 4)
			append(&l, lit_i)
			groups^[aux_h] = Aux_Group{ns = ns, lits = l}
			return
		}
		for prev in ag.lits {
			if prev == lit_i do return
		}
		append(&ag.lits, lit_i)
	}

	doc_lit_tf := make(map[u32][sy.MAX_FIELDS]u16, 256)
	defer delete(doc_lit_tf)

	low_buf:  [MAX_TOK_LEN]u8
	sep_buf:  [MAX_TOK_LEN]u8
	fus_buf:  [MAX_TOK_LEN]u8
	stem_buf: [MAX_TOK_LEN]u8

	emit_literal :: proc(
		raw:             string,
		field_idx:       int,
		opts:            Weave_Build_Options,
		lit_hash_to_idx: ^map[u64]u32,
		lit_hashes:      ^[dynamic]u64,
		lit_postings:    ^[dynamic][dynamic]sy.Raw_Posting,
		aux_groups:      ^map[u64]Aux_Group,
		doc_lit_tf:      ^map[u32][sy.MAX_FIELDS]u16,
		low_buf:         ^[MAX_TOK_LEN]u8,
		sep_buf:         ^[MAX_TOK_LEN]u8,
		fus_buf:         ^[MAX_TOK_LEN]u8,
		stem_buf:        ^[MAX_TOK_LEN]u8,
	) {
		low_len := write_lowercased(raw, low_buf)
		if low_len == 0 do return
		lit_h := ns_hash64(NS_LITERAL, low_buf[:low_len])
		lit_i, exists := lit_hash_to_idx^[lit_h]
		if !exists {
			lit_i = u32(len(lit_hashes^))
			lit_hash_to_idx^[lit_h] = lit_i
			append(lit_hashes, lit_h)
			append(lit_postings, make([dynamic]sy.Raw_Posting, 0, 4))

			// Register auxiliary mappings strictly once per unique literal surface!
			if opts.enable_compound_v02 && is_compound_identifier(raw) {
				sn_len := write_sep_normalized(raw, sep_buf)
				if sn_len > 0 {
					register_aux(aux_groups, ns_hash64(NS_SEP_NORM, sep_buf[:sn_len]), NS_SEP_NORM, lit_i)
				}
				fu_len := write_fused_canonical(raw, fus_buf)
				if fu_len > 0 {
					register_aux(aux_groups, ns_hash64(NS_FUSED, fus_buf[:fu_len]), NS_FUSED, lit_i)
				}
			} else if opts.enable_stemming {
				if st_len, elig := stem_ascii_inflection(raw, stem_buf); elig {
					register_aux(aux_groups, ns_hash64(NS_STEM, stem_buf[:st_len]), NS_STEM, lit_i)
				}
			}
		}
		cur := doc_lit_tf^[lit_i]
		add_tf_sat(&cur, field_idx, 1)
		doc_lit_tf^[lit_i] = cur
	}

	// 1. Tokenize all documents and populate pure 0x00 literal postings
	for d, di in docs {
		clear(&doc_lit_tf)
		fl: [sy.MAX_FIELDS]u32
		for f in 0 ..< sy.MAX_FIELDS {
			txt := d.fields[f]
			pos := 0
			cnt: u32 = 0
			for {
				sp, ok := next_raw_token(txt, &pos)
				if !ok do break
				raw := txt[sp.start:sp.end]
				emit_literal(raw, f, opts, &lit_hash_to_idx, &lit_hashes, &lit_postings, &aux_groups, &doc_lit_tf, &low_buf, &sep_buf, &fus_buf, &stem_buf)
				cnt += 1

				// Document-side hyphenated token parts:
				// - In pure COMPOUND_V02 mode: index hyphen-split parts of documents (so prose queries like "ND OSG 00 02"
				//   or "operational reconstruction" match hyphenated slugs/paths like "ND-OSG-00-02" / "vcs-0c-operational-reconstruction"),
				//   while identifier queries (e.g. "mesh_relay_z0", "mesh-relay-z0") NEVER look up fragments -> 0% sibling bleed!
				// - In R2-H alpha-hyphen diagnostic mode: also splits pure-alphabetic hyphens on the query side (plan.odin).
				if has_internal_hyphen(raw) {
					p_start := 0
					for pi := 0; pi <= len(raw); pi += 1 {
						if pi == len(raw) || raw[pi] == '-' {
							if pi > p_start {
								part := raw[p_start:pi]
								emit_literal(part, f, opts, &lit_hash_to_idx, &lit_hashes, &lit_postings, &aux_groups, &doc_lit_tf, &low_buf, &sep_buf, &fus_buf, &stem_buf)
							}
							p_start = pi + 1
						}
					}
				}
			}
			fl[f] = cnt
		}
		raw_docs[di] = sy.Raw_Doc{
			ext_doc_id = d.ext_doc_id,
			acl_mask   = d.acl_mask,
			field_len  = fl,
		}
		for lit_i, tf_arr in doc_lit_tf {
			append(&lit_postings[lit_i], sy.Raw_Posting{ext_doc_id = d.ext_doc_id, tf = tf_arr})
		}
	}

	// 2. Assemble final Ring 1 term list: all 0x00 literals first, then multi-surface 0x01/0x02/0x03 merged lists
	n_lit := len(lit_hashes)
	wi.literal_terms = u32(n_lit)

	final_terms := make([dynamic]sy.Raw_Term_Input, 0, n_lit + len(aux_groups))
	defer delete(final_terms)

	for li in 0 ..< n_lit {
		wi.ns_term_map[lit_hashes[li]] = u32(li)
		append(&final_terms, sy.Raw_Term_Input{
			term_hash = lit_hashes[li],
			postings  = lit_postings[li][:],
		})
	}

	// Sort aux keys deterministically for reproducible term IDs and hashes across runs
	aux_keys := make([]u64, len(aux_groups))
	defer delete(aux_keys)
	ak_i := 0
	for k in aux_groups {
		aux_keys[ak_i] = k
		ak_i += 1
	}
	slice.sort(aux_keys)

	merged_lists := make([dynamic][dynamic]sy.Raw_Posting, 0, len(aux_keys) / 2 + 1)
	defer {
		for &ml in merged_lists do delete(ml)
		delete(merged_lists)
	}
	merge_map := make(map[u32][sy.MAX_FIELDS]u16, 256)
	defer delete(merge_map)

	for aux_h in aux_keys {
		ag := aux_groups[aux_h]
		if len(ag.lits) == 1 {
			// Singleton dictionary alias -> 0 extra posting bytes!
			wi.ns_term_map[aux_h] = ag.lits[0]
			if ag.ns == NS_STEM {
				wi.stem_alias_count += 1
			} else {
				wi.compound_aliases += 1
			}
			continue
		}
		// >= 2 distinct surfaces: merge postings per doc (sum TFs cleanly) under separate namespace
		clear(&merge_map)
		for li in ag.lits {
			for p in lit_postings[li] {
				cur := merge_map[p.ext_doc_id]
				merge_tf_sat(&cur, p.tf)
				merge_map[p.ext_doc_id] = cur
			}
		}
		ml := make([dynamic]sy.Raw_Posting, 0, len(merge_map))
		for did, tf_arr in merge_map {
			append(&ml, sy.Raw_Posting{ext_doc_id = did, tf = tf_arr})
		}
		tid := u32(len(final_terms))
		wi.ns_term_map[aux_h] = tid
		append(&merged_lists, ml)
		append(&final_terms, sy.Raw_Term_Input{
			term_hash = aux_h,
			postings  = merged_lists[len(merged_lists) - 1][:],
		})
		if ag.ns == NS_STEM {
			wi.stem_merged_terms += 1
		} else {
			wi.compound_merged += 1
		}
	}

	// 3. Build immutable Ring 1 Syve_Index!
	wi.core = sy.syve_build_index(raw_docs, final_terms[:], weights, scorer, opts.syve_cfg)
	return wi
}
