package crystallis_ner

import "core:unicode"
import "core:unicode/utf8"

scratch_init :: proc(s: ^Ner_Scratch, allocator := context.allocator) {
	s.words = make([dynamic]Word_Token, 0, 512, allocator)
	s.lower_buf = make([dynamic]u8, 0, 256, allocator)
	s.input_ids = make([dynamic]i32, 0, 1024, allocator)
	s.attn_mask = make([dynamic]i32, 0, 1024, allocator)
	s.word_idx = make([dynamic]i32, 0, 512, allocator)
	s.word_mask = make([dynamic]i32, 0, 512, allocator)
	s.query_idx = make([dynamic]i32, 0, 32, allocator)
	s.query_mask = make([dynamic]i32, 0, 32, allocator)
	s.viterbi = new(Viterbi_DP, allocator)
	s.cand_tmp = make([dynamic]Mention, 0, 128, allocator)
	s.wis_p = make([dynamic]int, 0, 128, allocator)
	s.wis_dp = make([dynamic]f64, 0, 128, allocator)
	s.wis_take = make([dynamic]bool, 0, 128, allocator)
	s.results = make([dynamic]Mention, 0, 256, allocator)
}

scratch_destroy :: proc(s: ^Ner_Scratch, allocator := context.allocator) {
	delete(s.words)
	delete(s.lower_buf)
	delete(s.input_ids)
	delete(s.attn_mask)
	delete(s.word_idx)
	delete(s.word_mask)
	delete(s.query_idx)
	delete(s.query_mask)
	if s.viterbi != nil do free(s.viterbi, allocator)
	delete(s.cand_tmp)
	delete(s.wis_p)
	delete(s.wis_dp)
	delete(s.wis_take)
	delete(s.results)
	s^ = {}
}

// Rust regex `\w` parity: alphabetic | number | mark (combining) | '_'
@(private)
is_word_char :: #force_inline proc(r: rune) -> bool {
	if (r >= 'a' && r <= 'z') || (r >= 'A' && r <= 'Z') || (r >= '0' && r <= '9') || r == '_' {
		return true
	}
	if r < 128 do return false
	return unicode.is_letter(r) || unicode.is_number(r) || unicode.is_combining(r)
}

// Exact WhitespaceTokenSplitter parity: \w+(?:[-_]\w+)*|\S
split_words :: proc(text: string, out: ^[dynamic]Word_Token) {
	clear(out)
	n := len(text)
	i := 0
	for i < n {
		r, sz := utf8.decode_rune_in_string(text[i:])
		if sz <= 0 {
			i += 1
			continue
		}
		if unicode.is_white_space(r) {
			i += sz
			continue
		}
		start := i
		if is_word_char(r) {
			i += sz
			for i < n {
				nr, nsz := utf8.decode_rune_in_string(text[i:])
				if is_word_char(nr) {
					i += nsz
					continue
				}
				if (nr == '-' || nr == '_') && i + nsz < n {
					mr, _ := utf8.decode_rune_in_string(text[i + nsz:])
					if is_word_char(mr) {
						i += nsz
						continue
					}
				}
				break
			}
			append(out, Word_Token{start_byte = u32(start), end_byte = u32(i), text = text[start:i]})
		} else {
			i += sz
			append(out, Word_Token{start_byte = u32(start), end_byte = u32(i), text = text[start:i]})
		}
	}
}

@(private)
trie_step :: #force_inline proc "contextless" (tok: ^Tok_View, node_idx: u32, bv: u8) -> (u32, bool) #no_bounds_check {
	node := tok.nodes[node_idx]
	lo := int(node.edge_start)
	hi := lo + int(node.edge_count) - 1
	// Binary search sorted edge_bytes[lo..hi]
	for lo <= hi {
		mid := (lo + hi) >> 1
		eb := tok.edge_bytes[mid]
		if eb == bv {
			return tok.edge_targets[mid], true
		} else if eb < bv {
			lo = mid + 1
		} else {
			hi = mid - 1
		}
	}
	return 0, false
}

// Lowercase UTF-8 word into lower_buf with Metaspace prefix `\xe2\x96\x81` (`▁`)
@(private)
build_metaspace_word :: proc(word: string, lower: bool, buf: ^[dynamic]u8) {
	clear(buf)
	append(buf, 0xe2, 0x96, 0x81) // U+2581
	if !lower {
		append(buf, ..transmute([]u8)word)
		return
	}
	i := 0
	for i < len(word) {
		b := word[i]
		if b < 0x80 {
			if b >= 'A' && b <= 'Z' {
				append(buf, b + 32)
			} else {
				append(buf, b)
			}
			i += 1
		} else {
			r, sz := utf8.decode_rune_in_string(word[i:])
			lr := unicode.to_lower(r)
			enc, enc_n := utf8.encode_rune(lr)
			append(buf, ..enc[:enc_n])
			i += sz
		}
	}
}

// Encode one single piece (no spaces) via Unigram Viterbi over TOKBIN01 trie.
@(private)
encode_single_piece :: proc(tok: ^Tok_View, piece: string, lower_word: bool, s: ^Ner_Scratch) #no_bounds_check {
	build_metaspace_word(piece, lower_word, &s.lower_buf)
	bytes := s.lower_buf[:]
	n := len(bytes)
	if n <= 3 || n >= len(s.viterbi.score) {
		append(&s.input_ids, i32(tok.hdr.unk_id))
		return
	}

	dp := s.viterbi
	NEG_INF :: -1e30
	for i := 0; i <= n; i += 1 {
		dp.score[i] = NEG_INF
		dp.len[i] = 0
		dp.id[i] = i32(tok.hdr.unk_id)
	}
	dp.score[0] = 0.0
	unk_score := f64(tok.hdr.unk_score)
	unk_id := i32(tok.hdr.unk_id)

	i := 0
	for i < n {
		if dp.score[i] > -1e29 {
			cp_len := 1
			if (bytes[i] & 0x80) != 0 {
				if (bytes[i] & 0xe0) == 0xc0 { cp_len = 2 }
				else if (bytes[i] & 0xf0) == 0xe0 { cp_len = 3 }
				else if (bytes[i] & 0xf8) == 0xf0 { cp_len = 4 }
			}
			if i + cp_len > n do cp_len = n - i

			has_single := false
			node: u32 = 0
			j := i
			for j < n {
				nxt, ok := trie_step(tok, node, bytes[j])
				if !ok do break
				node = nxt
				j += 1
				tid := tok.nodes[node].token_id
				if tid >= 0 {
					if j - i == cp_len do has_single = true
					cand_sc := dp.score[i] + f64(tok.scores[tid])
					if cand_sc > dp.score[j] {
						dp.score[j] = cand_sc
						dp.len[j] = i32(j - i)
						dp.id[j] = tid
					}
				}
			}
			if !has_single {
				cand_sc := dp.score[i] + unk_score
				if cand_sc > dp.score[i + cp_len] {
					dp.score[i + cp_len] = cand_sc
					dp.len[i + cp_len] = i32(cp_len)
					dp.id[i + cp_len] = unk_id
				}
			}
		}
		i += 1
		for i < n && (bytes[i] & 0xc0) == 0x80 {
			i += 1
		}
	}

	path_n := 0
	pos := n
	for pos > 0 {
		step := int(dp.len[pos])
		if step <= 0 {
			dp.path[path_n] = unk_id
			path_n += 1
			break
		}
		dp.path[path_n] = dp.id[pos]
		path_n += 1
		pos -= step
	}

	prev_was_unk := false
	for k := path_n - 1; k >= 0; k -= 1 {
		tid := dp.path[k]
		if tid == unk_id {
			if prev_was_unk do continue
			prev_was_unk = true
		} else {
			prev_was_unk = false
		}
		append(&s.input_ids, tid)
	}
}

// Encode one slot/word using exact HF Metaspace+Unigram Viterbi (handles multi-word labels like "temporal expression").
encode_token_slot :: proc(tok: ^Tok_View, slot: string, lower_word: bool, s: ^Ner_Scratch) {
	for a in tok.added {
		alen := int(a.len)
		if alen == len(slot) {
			match := true
			for k := 0; k < alen; k += 1 {
				if a.text[k] != slot[k] {
					match = false
					break
				}
			}
			if match {
				append(&s.input_ids, i32(a.id))
				return
			}
		}
	}

	start := 0
	n := len(slot)
	for i := 0; i <= n; i += 1 {
		if i == n || slot[i] == ' ' || slot[i] == '\t' || slot[i] == '\n' || slot[i] == '\r' {
			if i > start {
				encode_single_piece(tok, slot[start:i], lower_word, s)
			}
			start = i + 1
		}
	}
}

pick_length_bucket :: proc(num_words: int) -> int {
	for b in LENGTH_BUCKETS {
		if b >= num_words do return b
	}
	return 512
}

// Pack one window into scratch arrays with exact SchemaTransformer prompt:
// `( [P] entities ( [E] l0 [E] l1 ... ) ) [SEP_TEXT]` + lowercased words.
pack_window :: proc(tok: ^Tok_View, text: string, labels: []string, s: ^Ner_Scratch, pad_seq_to: int = 0) -> (seq_len: int, real_seq_len: int, num_words: int, bucket: int) {
	split_words(text, &s.words)
	clear(&s.input_ids)
	clear(&s.attn_mask)
	clear(&s.word_idx)
	clear(&s.word_mask)
	clear(&s.query_idx)
	clear(&s.query_mask)

	encode_token_slot(tok, "(", false, s)
	encode_token_slot(tok, "[P]", false, s)
	encode_token_slot(tok, "entities", false, s)
	encode_token_slot(tok, "(", false, s)
	for lbl in labels {
		append(&s.query_idx, i32(len(s.input_ids)))
		append(&s.query_mask, 1)
		encode_token_slot(tok, "[E]", false, s)
		encode_token_slot(tok, lbl, false, s)
	}
	encode_token_slot(tok, ")", false, s)
	encode_token_slot(tok, ")", false, s)
	encode_token_slot(tok, "[SEP_TEXT]", false, s)

	for w in s.words {
		if len(s.word_idx) >= MAX_SEQ_LEN do break
		start_pos := len(s.input_ids)
		if start_pos >= MAX_SEQ_LEN - 1 do break
		encode_token_slot(tok, w.text, true, s)
		if len(s.input_ids) > MAX_SEQ_LEN {
			resize(&s.input_ids, MAX_SEQ_LEN)
		}
		if len(s.input_ids) > start_pos {
			append(&s.word_idx, i32(start_pos))
			append(&s.word_mask, 1)
		} else {
			append(&s.word_idx, i32(max(0, start_pos - 1)))
			append(&s.word_mask, 1)
		}
	}

	num_words = len(s.word_idx)
	bucket = pick_length_bucket(num_words)
	for len(s.word_idx) < bucket {
		append(&s.word_idx, 0)
		append(&s.word_mask, 0)
	}

	real_seq_len = len(s.input_ids)
	for _ in 0..<real_seq_len {
		append(&s.attn_mask, 1)
	}

	seq_len = real_seq_len
	if pad_seq_to > real_seq_len {
		seq_len = pad_seq_to
		for len(s.input_ids) < seq_len {
			append(&s.input_ids, 0)
			append(&s.attn_mask, 0)
		}
	}
	return seq_len, real_seq_len, num_words, bucket
}
