package pharos_substrate

import "core:math/bits"

// ── Static Trigger Lexicon + Flat L1-Cached Aho-Corasick DFA (Zero scirs2_text) ─

AC_ALPHA_SIZE :: 28 // 0..25='a'..'z', 26=' ', 27=other

Trigger_Def :: struct {
	text:       string,
	lens_mask:  u8,  // Bitmask of Lens_Kind
	flags:      u16, // Sub-role flags (boundary/causal/etc.)
}

TFLAG_TEMPORAL_BOUNDARY :: u16(1 << 0)
TFLAG_CAUSAL_EFFECT_LD  :: u16(1 << 1)
TFLAG_CAUSAL_CAUSE_LD   :: u16(1 << 2)
TFLAG_YEAR_ANCHOR       :: u16(1 << 3)
TFLAG_CITATION          :: u16(1 << 4)

LBIT_ENTITY        :: u8(1 << u8(Lens_Kind.Entity))
LBIT_RELATIONSHIP  :: u8(1 << u8(Lens_Kind.Relationship))
LBIT_EVENT         :: u8(1 << u8(Lens_Kind.Event))
LBIT_TEMPORAL      :: u8(1 << u8(Lens_Kind.Temporal))
LBIT_CAUSAL        :: u8(1 << u8(Lens_Kind.Causal))
LBIT_ATTRIBUTE     :: u8(1 << u8(Lens_Kind.Attribute))
LBIT_WORLDBUILDING :: u8(1 << u8(Lens_Kind.Worldbuilding))
LBIT_EVIDENCE      :: u8(1 << u8(Lens_Kind.Evidence))

STATIC_TRIGGERS := [?]Trigger_Def{
	// Relationship (0..14)
	{" trusts ", LBIT_RELATIONSHIP, 0},
	{" trusted ", LBIT_RELATIONSHIP, 0},
	{" attacks ", LBIT_RELATIONSHIP, 0},
	{" attacked ", LBIT_RELATIONSHIP | LBIT_EVENT, 0},
	{" owns ", LBIT_RELATIONSHIP | LBIT_ATTRIBUTE, 0},
	{" owned ", LBIT_RELATIONSHIP, 0},
	{" is daughter of ", LBIT_RELATIONSHIP, 0},
	{" daughter of ", LBIT_RELATIONSHIP, 0},
	{" commands ", LBIT_RELATIONSHIP, 0},
	{" commanded ", LBIT_RELATIONSHIP, 0},
	{" lies to ", LBIT_RELATIONSHIP, 0},
	{" lied to ", LBIT_RELATIONSHIP, 0},
	{" allies with ", LBIT_RELATIONSHIP, 0},
	{" serves ", LBIT_RELATIONSHIP | LBIT_ATTRIBUTE, 0},
	{" serves under ", LBIT_RELATIONSHIP, 0},
	// Event
	{" arrived", LBIT_EVENT, 0},
	{" crossed", LBIT_EVENT, 0},
	{" failed", LBIT_EVENT, 0},
	{" sealed", LBIT_EVENT, 0},
	{" opened", LBIT_EVENT, 0},
	{" closed", LBIT_EVENT, 0},
	{" rescued", LBIT_EVENT, 0},
	{" betrayed", LBIT_EVENT, 0},
	{" battle", LBIT_EVENT, 0},
	{" ceremony", LBIT_EVENT, 0},
	{" meeting", LBIT_EVENT, 0},
	{" truce", LBIT_EVENT, 0},
	{" trial", LBIT_EVENT, 0},
	{" festival", LBIT_EVENT, 0},
	// Temporal
	{" before ", LBIT_TEMPORAL, 0},
	{" after ", LBIT_TEMPORAL, 0},
	{" during ", LBIT_TEMPORAL, 0},
	{" days later", LBIT_TEMPORAL, TFLAG_TEMPORAL_BOUNDARY},
	{" day later", LBIT_TEMPORAL, TFLAG_TEMPORAL_BOUNDARY},
	{" weeks later", LBIT_TEMPORAL, TFLAG_TEMPORAL_BOUNDARY},
	{" months later", LBIT_TEMPORAL, TFLAG_TEMPORAL_BOUNDARY},
	{" years later", LBIT_TEMPORAL, TFLAG_TEMPORAL_BOUNDARY},
	{" at dawn", LBIT_TEMPORAL, 0},
	{" at dusk", LBIT_TEMPORAL, 0},
	{" at noon", LBIT_TEMPORAL, 0},
	{" at midnight", LBIT_TEMPORAL, 0},
	{" the next winter", LBIT_TEMPORAL, TFLAG_TEMPORAL_BOUNDARY},
	{" next winter", LBIT_TEMPORAL, TFLAG_TEMPORAL_BOUNDARY},
	{" previously", LBIT_TEMPORAL, TFLAG_TEMPORAL_BOUNDARY},
	{" meanwhile", LBIT_TEMPORAL, TFLAG_TEMPORAL_BOUNDARY},
	{" flashback", LBIT_TEMPORAL, TFLAG_TEMPORAL_BOUNDARY},
	{" yesterday", LBIT_TEMPORAL, 0},
	{" today", LBIT_TEMPORAL, 0},
	{" tomorrow", LBIT_TEMPORAL, 0},
	{" last week", LBIT_TEMPORAL, 0},
	{" next week", LBIT_TEMPORAL, TFLAG_TEMPORAL_BOUNDARY},
	// Causal
	{" because ", LBIT_CAUSAL, TFLAG_CAUSAL_CAUSE_LD},
	{" therefore ", LBIT_CAUSAL, TFLAG_CAUSAL_EFFECT_LD},
	{" so ", LBIT_CAUSAL, TFLAG_CAUSAL_EFFECT_LD},
	{" caused ", LBIT_CAUSAL, TFLAG_CAUSAL_CAUSE_LD},
	{" forced ", LBIT_CAUSAL, TFLAG_CAUSAL_CAUSE_LD},
	{" led to ", LBIT_CAUSAL, TFLAG_CAUSAL_CAUSE_LD},
	{" resulted in ", LBIT_CAUSAL, TFLAG_CAUSAL_CAUSE_LD},
	{" due to ", LBIT_CAUSAL, TFLAG_CAUSAL_CAUSE_LD},
	{" as a consequence ", LBIT_CAUSAL, TFLAG_CAUSAL_EFFECT_LD},
	// Attribute
	{" is ", LBIT_ATTRIBUTE, 0},
	{" was ", LBIT_ATTRIBUTE, 0},
	{" became ", LBIT_ATTRIBUTE, 0},
	{" turned ", LBIT_ATTRIBUTE, 0},
	{" grew ", LBIT_ATTRIBUTE, 0},
	{" wears ", LBIT_ATTRIBUTE, 0},
	{" wore ", LBIT_ATTRIBUTE, 0},
	{" carries ", LBIT_ATTRIBUTE, 0},
	{" carried ", LBIT_ATTRIBUTE, 0},
	{" holds ", LBIT_ATTRIBUTE, 0},
	{" inventory ", LBIT_ATTRIBUTE, 0},
	{" trait ", LBIT_ATTRIBUTE, 0},
	{" role ", LBIT_ATTRIBUTE, 0},
	{" affiliated with ", LBIT_ATTRIBUTE, 0},
	{" member of ", LBIT_ATTRIBUTE, 0},
	{" works for ", LBIT_ATTRIBUTE, 0},
	{" power ", LBIT_ATTRIBUTE, 0},
	{" powers ", LBIT_ATTRIBUTE, 0},
	{" ability ", LBIT_ATTRIBUTE, 0},
	{" abilities ", LBIT_ATTRIBUTE, 0},
	{" can ", LBIT_ATTRIBUTE, 0},
	{" wounded ", LBIT_ATTRIBUTE, 0},
	{" injured ", LBIT_ATTRIBUTE, 0},
	{" dead ", LBIT_ATTRIBUTE, 0},
	// Worldbuilding
	{" faction ", LBIT_WORLDBUILDING, 0},
	{" factions ", LBIT_WORLDBUILDING, 0},
	{" guild ", LBIT_WORLDBUILDING, 0},
	{" corporation ", LBIT_WORLDBUILDING, 0},
	{" company ", LBIT_WORLDBUILDING, 0},
	{" city ", LBIT_WORLDBUILDING, 0},
	{" district ", LBIT_WORLDBUILDING, 0},
	{" kingdom ", LBIT_WORLDBUILDING, 0},
	{" empire ", LBIT_WORLDBUILDING, 0},
	{" location ", LBIT_WORLDBUILDING, 0},
	{" lore ", LBIT_WORLDBUILDING, 0},
	{" myth ", LBIT_WORLDBUILDING, 0},
	{" treaty ", LBIT_WORLDBUILDING, 0},
	{" compact ", LBIT_WORLDBUILDING, 0},
	{" law ", LBIT_WORLDBUILDING, 0},
	{" rule ", LBIT_WORLDBUILDING, 0},
	{" rules ", LBIT_WORLDBUILDING, 0},
	{" system ", LBIT_WORLDBUILDING, 0},
	{" systems ", LBIT_WORLDBUILDING, 0},
	{" magic ", LBIT_WORLDBUILDING, 0},
	{" science ", LBIT_WORLDBUILDING, 0},
	{" elixir ", LBIT_WORLDBUILDING, 0},
	{" genome ", LBIT_WORLDBUILDING, 0},
	{" genius ", LBIT_WORLDBUILDING, 0},
	{" cultural ", LBIT_WORLDBUILDING, 0},
	{" culture ", LBIT_WORLDBUILDING, 0},
	{" tradition ", LBIT_WORLDBUILDING, 0},
	{" oath ", LBIT_WORLDBUILDING, 0},
	{" religion ", LBIT_WORLDBUILDING, 0},
	// Evidence
	{" claims ", LBIT_EVIDENCE, 0},
	{" claimed ", LBIT_EVIDENCE, 0},
	{" according to ", LBIT_EVIDENCE, 0},
	{" evidence ", LBIT_EVIDENCE, 0},
	{" support ", LBIT_EVIDENCE, 0},
	{" supports ", LBIT_EVIDENCE, 0},
	{" supported by ", LBIT_EVIDENCE, 0},
	{" contradicts ", LBIT_EVIDENCE, 0},
	{" contradiction ", LBIT_EVIDENCE, 0},
	{" however ", LBIT_EVIDENCE, 0},
	{" although ", LBIT_EVIDENCE, 0},
	{" but ", LBIT_EVIDENCE, 0},
	{" reported ", LBIT_EVIDENCE, 0},
	{" stated ", LBIT_EVIDENCE, 0},
	{" provenance ", LBIT_EVIDENCE, 0},
	{" citation ", LBIT_EVIDENCE, 0},
	{" cited ", LBIT_EVIDENCE, 0},
	{" source ", LBIT_EVIDENCE, 0},
	// Chapter anchor also supports evidence lens per lens.rs:1218
	{"chapter ", LBIT_EVIDENCE, TFLAG_CITATION},
}

// Up to 128 triggers fit cleanly in u128! Check count == 128 max:
// 15+14+22+9+24+29+18+1 = 132 -> let's handle triggers with two u64/u128 masks [2]u128 or keep state out_list slice!
// Actually keeping per-state compact output bucket (start_idx, len into compiled out_ids) + precomputed out_lens_mask: u8 & out_flags: u16 supports ANY trigger count!

Lens_Automaton :: struct {
	state_count:   int,
	trans:         []u16,    // [state_count * AC_ALPHA_SIZE] flattened DFA
	out_lens:      []u8,     // precomputed bitmask of Lens_Kind per DFA state
	out_flags:     []u16,    // precomputed TFLAG_* per DFA state
	out_trig_bits: [][3]u64, // precomputed static trigger bitset per DFA state (<= 192 triggers)
	lens_trig_mask:[LENS_COUNT][3]u64, // static trigger ID mask per Lens_Kind
}

@(private)
ac_char_class :: #force_inline proc "contextless" (b: u8) -> u32 {
	if b >= 'a' && b <= 'z' do return u32(b - 'a')
	if b >= 'A' && b <= 'Z' do return u32(b - 'A')
	if b == ' ' || b == '\t' || b == '\n' || b == '\r' do return 26
	return 27
}

lens_automaton_init :: proc() -> Lens_Automaton {
	temp := context.temp_allocator

	Node :: struct {
		next:   [AC_ALPHA_SIZE]i32,
		fail:   i32,
		lens_m: u8,
		flags:  u16,
		bits:   [3]u64,
	}
	nodes := make([dynamic]Node, 0, 1024, temp)

	root := Node{}
	for k in 0 ..< AC_ALPHA_SIZE do root.next[k] = -1
	append(&nodes, root)

	lens_masks: [LENS_COUNT][3]u64
	for t, t_id in STATIC_TRIGGERS {
		w_idx := t_id / 64
		w_bit := u64(1) << u32(t_id % 64)
		for l in 0 ..< LENS_COUNT {
			if (t.lens_mask & (u8(1) << u32(l))) != 0 {
				lens_masks[l][w_idx] |= w_bit
			}
		}

		cur := i32(0)
		bs := transmute([]u8)t.text
		for b in bs {
			c := ac_char_class(b)
			nxt := nodes[cur].next[c]
			if nxt == -1 {
				nn := Node{}
				for k in 0 ..< AC_ALPHA_SIZE do nn.next[k] = -1
				nxt = i32(len(nodes))
				append(&nodes, nn)
				nodes[cur].next[c] = nxt
			}
			cur = nxt
		}
		nodes[cur].lens_m |= t.lens_mask
		nodes[cur].flags |= t.flags
		nodes[cur].bits[w_idx] |= w_bit
	}

	queue := make([dynamic]i32, 0, len(nodes), temp)
	for c in 0 ..< AC_ALPHA_SIZE {
		child := nodes[0].next[c]
		if child != -1 {
			nodes[child].fail = 0
			append(&queue, child)
		} else {
			nodes[0].next[c] = 0
		}
	}

	qhead := 0
	for qhead < len(queue) {
		u := queue[qhead]
		qhead += 1
		f := nodes[u].fail
		nodes[u].lens_m |= nodes[f].lens_m
		nodes[u].flags |= nodes[f].flags
		nodes[u].bits[0] |= nodes[f].bits[0]
		nodes[u].bits[1] |= nodes[f].bits[1]
		nodes[u].bits[2] |= nodes[f].bits[2]
		for c in 0 ..< AC_ALPHA_SIZE {
			v := nodes[u].next[c]
			if v != -1 {
				nodes[v].fail = nodes[f].next[c]
				append(&queue, v)
			} else {
				nodes[u].next[c] = nodes[f].next[c]
			}
		}
	}

	n_states := len(nodes)
	trans := make([]u16, n_states * AC_ALPHA_SIZE)
	out_lens := make([]u8, n_states)
	out_flags := make([]u16, n_states)
	out_trig_bits := make([][3]u64, n_states)

	for s in 0 ..< n_states {
		out_lens[s] = nodes[s].lens_m
		out_flags[s] = nodes[s].flags
		out_trig_bits[s] = nodes[s].bits
		base := s * AC_ALPHA_SIZE
		for c in 0 ..< AC_ALPHA_SIZE {
			trans[base + c] = u16(nodes[s].next[c])
		}
	}

	return Lens_Automaton{
		state_count    = n_states,
		trans          = trans,
		out_lens       = out_lens,
		out_flags      = out_flags,
		out_trig_bits  = out_trig_bits,
		lens_trig_mask = lens_masks,
	}
}

lens_automaton_destroy :: proc(a: ^Lens_Automaton) {
	delete(a.trans)
	delete(a.out_lens)
	delete(a.out_flags)
	delete(a.out_trig_bits)
	a^ = {}
}

// ── Lens Result Memory Lifecycle ─────────────────────────────────────────────

lens_result_init :: proc() -> Lens_Result {
	return Lens_Result{
		chunks        = make(#soa[dynamic]Lens_Chunk, 0, 256),
		trigger_pool  = make([dynamic]u16, 0, 512),
		mention_pool  = make([dynamic]u64, 0, 512),
		ext_cue_pool  = make([dynamic]u32, 0, 256),
		ext_hint_pool = make([dynamic]u32, 0, 256),
	}
}

lens_result_clear :: proc(r: ^Lens_Result) {
	clear(&r.chunks)
	clear(&r.trigger_pool)
	clear(&r.mention_pool)
	clear(&r.ext_cue_pool)
	clear(&r.ext_hint_pool)
	r.counts_by_lens = {}
}

lens_result_destroy :: proc(r: ^Lens_Result) {
	delete(r.chunks)
	delete(r.trigger_pool)
	delete(r.mention_pool)
	delete(r.ext_cue_pool)
	delete(r.ext_hint_pool)
	r^ = {}
}

// ── Sentence Index Lookup Helpers ────────────────────────────────────────────

@(private)
sentence_index_for_offset :: proc "contextless" (sub: ^Structural_Substrate, offset: u32) -> u32 {
	n := u32(len(sub.sentences))
	if n == 0 do return 0
	lo: u32 = 0
	hi := n
	for lo < hi {
		mid := lo + (hi - lo) / 2
		h := sub.sentences[mid].handle
		if offset < h.start_byte {
			hi = mid
		} else if offset > h.end_byte {
			lo = mid + 1
		} else {
			return mid
		}
	}
	return n - 1
}

@(private)
sentence_span_for_range :: proc "contextless" (sub: ^Structural_Substrate, s_byte, e_byte: u32) -> (u32, u32) {
	n := u32(len(sub.sentences))
	if n == 0 || s_byte >= e_byte do return 0, 0
	s := sentence_index_for_offset(sub, s_byte)
	e := sentence_index_for_offset(sub, e_byte - 1)
	return s, min(n, e + 1)
}

@(private)
base_chunk_window_for_range :: proc "contextless" (sub: ^Structural_Substrate, s_byte, e_byte: u32) -> (u32, u32) {
	n := u32(len(sub.base_chunks))
	if n == 0 || s_byte >= e_byte do return 0, 0

	lo: u32 = 0
	hi := n
	for lo < hi {
		mid := lo + (hi - lo) / 2
		if sub.base_chunks[mid].handle.end_byte <= s_byte {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	start := lo

	lo = 0
	hi = n
	for lo < hi {
		mid := lo + (hi - lo) / 2
		if sub.base_chunks[mid].handle.start_byte < e_byte {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	end := lo
	if start >= end do return 0, 0
	return start, end
}

// ── Single-Pass DFA Sentence Cue Scanner ─────────────────────────────────────

@(private)
scan_sentence_triggers :: proc(
	dfa: ^Lens_Automaton,
	bytes: []u8,
	sub: ^Structural_Substrate,
	sc: ^Substrate_Scratch,
) {
	n_sent := len(sub.sentences)
	resize(&sc.sent_cues, n_sent)

	for s_idx in 0 ..< n_sent {
		sh := sub.sentences[s_idx].handle
		slice_b := bytes[sh.start_byte : sh.end_byte]

		cue := Sentence_Cue_Mask{}
		state := dfa.trans[26] // padded leading space ' '
		cue.lens_bits |= dfa.out_lens[state]
		cue.flags |= dfa.out_flags[state]
		tb := dfa.out_trig_bits[state]
		cue.trigger_bits[0] |= tb[0]
		cue.trigger_bits[1] |= tb[1]
		cue.trigger_bits[2] |= tb[2]

		digits_in_row: u8 = 0
		first_digit: u8 = 0
		brk_state: u8 = 0

		for b in slice_b {
			c := ac_char_class(b)
			state = dfa.trans[int(state) * AC_ALPHA_SIZE + int(c)]
			lb := dfa.out_lens[state]
			if lb != 0 {
				cue.lens_bits |= lb
				cue.flags |= dfa.out_flags[state]
				stb := dfa.out_trig_bits[state]
				cue.trigger_bits[0] |= stb[0]
				cue.trigger_bits[1] |= stb[1]
				cue.trigger_bits[2] |= stb[2]
			}

			if b >= '0' && b <= '9' {
				if digits_in_row == 0 do first_digit = b
				digits_in_row += 1
				if digits_in_row == 4 && (first_digit == '1' || first_digit == '2') {
					cue.lens_bits |= LBIT_TEMPORAL
					cue.flags |= TFLAG_YEAR_ANCHOR
				}
				if brk_state == 1 || brk_state == 2 {
					brk_state = 2
				}
			} else {
				digits_in_row = 0
				if b == ']' && brk_state == 2 {
					cue.lens_bits |= LBIT_EVIDENCE
					cue.flags |= TFLAG_CITATION
				}
				brk_state = 1 if b == '[' else 0
			}
		}

		state = dfa.trans[int(state) * AC_ALPHA_SIZE + 26]
		lb := dfa.out_lens[state]
		if lb != 0 {
			cue.lens_bits |= lb
			cue.flags |= dfa.out_flags[state]
			stb := dfa.out_trig_bits[state]
			cue.trigger_bits[0] |= stb[0]
			cue.trigger_bits[1] |= stb[1]
			cue.trigger_bits[2] |= stb[2]
		}

		sc.sent_cues[s_idx] = cue
	}
}

@(private)
index_externals_by_sentence :: proc(
	sub: ^Structural_Substrate,
	mentions: []External_Mention,
	ext_cues: []External_Cue,
	ext_hints: []External_Hint,
	sc: ^Substrate_Scratch,
) {
	n_sent := u32(len(sub.sentences))
	if n_sent == 0 do return

	// Pass 1: count entries per sentence
	total_m := 0
	for m in mentions {
		s, e := sentence_span_for_range(sub, m.start_byte, m.end_byte)
		for idx in s ..< e {
			sc.sent_cues[idx].mention_len += 1
			total_m += 1
		}
	}
	total_c := 0
	for c in ext_cues {
		s, e := sentence_span_for_range(sub, c.start_byte, c.end_byte)
		for idx in s ..< e {
			sc.sent_cues[idx].cue_len += 1
			total_c += 1
			switch c.kind {
			case .Entity_Alias:  sc.sent_cues[idx].lens_bits |= LBIT_ENTITY
			case .Relation_Cue:  sc.sent_cues[idx].lens_bits |= LBIT_RELATIONSHIP
			case .Event_Cue:     sc.sent_cues[idx].lens_bits |= LBIT_EVENT
			case .Temporal_Cue:  sc.sent_cues[idx].lens_bits |= LBIT_TEMPORAL | LBIT_EVENT
			case .Causal_Cue:    sc.sent_cues[idx].lens_bits |= LBIT_CAUSAL | LBIT_EVENT
			case .Evidence_Cue:  sc.sent_cues[idx].lens_bits |= LBIT_EVIDENCE
			case .Structure_Cue, .Guard_Cue:
			}
		}
	}
	total_h := 0
	for h in ext_hints {
		s, e := sentence_span_for_range(sub, h.start_byte, h.end_byte)
		for idx in s ..< e {
			sc.sent_cues[idx].hint_len += 1
			total_h += 1
			switch h.kind {
			case .Named_Event:
				sc.sent_cues[idx].lens_bits |= LBIT_EVENT
			case .Adjudication, .Relationship:
				sc.sent_cues[idx].lens_bits |= LBIT_EVIDENCE | LBIT_RELATIONSHIP
			case .Entity_Pair, .Dialogue_Speaker:
				sc.sent_cues[idx].lens_bits |= LBIT_RELATIONSHIP
			case .Entity_Dense_Region, .Role_Title_Appos, .Alias_Identity:
			}
		}
	}

	// Compute prefix offsets & reset lens as write cursors
	moff, coff, hoff: u32 = 0, 0, 0
	for &scue in sc.sent_cues {
		scue.mention_off = moff; moff += u32(scue.mention_len); scue.mention_len = 0
		scue.cue_off     = coff; coff += u32(scue.cue_len);     scue.cue_len = 0
		scue.hint_off    = hoff; hoff += u32(scue.hint_len);    scue.hint_len = 0
	}

	resize(&sc.sent_mentions, total_m)
	resize(&sc.sent_ext_cues, total_c)
	resize(&sc.sent_ext_hints, total_h)

	for m, mi in mentions {
		s, e := sentence_span_for_range(sub, m.start_byte, m.end_byte)
		for idx in s ..< e {
			scue := &sc.sent_cues[idx]
			sc.sent_mentions[scue.mention_off + u32(scue.mention_len)] = u32(mi)
			scue.mention_len += 1
		}
	}
	for c, ci in ext_cues {
		s, e := sentence_span_for_range(sub, c.start_byte, c.end_byte)
		for idx in s ..< e {
			scue := &sc.sent_cues[idx]
			sc.sent_ext_cues[scue.cue_off + u32(scue.cue_len)] = u32(ci)
			scue.cue_len += 1
		}
	}
	for h, hi in ext_hints {
		s, e := sentence_span_for_range(sub, h.start_byte, h.end_byte)
		for idx in s ..< e {
			scue := &sc.sent_cues[idx]
			sc.sent_ext_hints[scue.hint_off + u32(scue.hint_len)] = u32(hi)
			scue.hint_len += 1
		}
	}
}

// ── External Inputs Indexing & Draft Emission ────────────────────────────────

@(private)
cue_supports_lens :: #force_inline proc "contextless" (k: Lens_Cue_Kind, lens: Lens_Kind) -> bool {
	switch lens {
	case .Relationship:  return k == .Relation_Cue
	case .Event:         return k == .Event_Cue || k == .Temporal_Cue || k == .Causal_Cue
	case .Temporal:      return k == .Temporal_Cue
	case .Causal:        return k == .Causal_Cue
	case .Evidence:      return k == .Evidence_Cue
	case .Entity:        return k == .Entity_Alias
	case .Attribute, .Worldbuilding: return false
	}
	return false
}

@(private)
emit_lens_chunk :: proc(
	dfa: ^Lens_Automaton,
	st: ^Source_Table,
	bytes: []u8,
	sub: ^Structural_Substrate,
	cfg: Lens_Chunker_Config,
	sc: ^Substrate_Scratch,
	out: ^Lens_Result,
	lens: Lens_Kind,
	r_start: u32,
	r_end: u32,
	sent_s: u32,
	sent_e: u32,
	mentions: []External_Mention,
	ext_cues: []External_Cue,
	ext_hints: []External_Hint,
) {
	rs := snap_utf8_fwd(bytes, min(r_start, u32(len(bytes))))
	re := snap_utf8_back(bytes, min(r_end, u32(len(bytes))))
	if rs >= re do return
	if re - rs > cfg.max_chunk_bytes {
		re = snap_utf8_back(bytes, rs + cfg.max_chunk_bytes)
		if rs >= re do return
	}

	slice_b := bytes[rs:re]
	n_sent := u32(len(sub.sentences))
	s_lo := min(sent_s, n_sent)
	s_hi := min(sent_e, n_sent)

	// Collect static triggers via O(1) bitset OR across [s_lo .. s_hi) sentences (NO DFA rescan!)
	clear(&sc.tmp_triggers)
	clear(&sc.tmp_mentions)
	clear(&sc.tmp_cues)
	clear(&sc.tmp_hints)

	tb_sum: [3]u64
	lmask := dfa.lens_trig_mask[lens]
	for s_idx in s_lo ..< s_hi {
		scue := sc.sent_cues[s_idx]
		tb_sum[0] |= scue.trigger_bits[0] & lmask[0]
		tb_sum[1] |= scue.trigger_bits[1] & lmask[1]
		tb_sum[2] |= scue.trigger_bits[2] & lmask[2]

		// O(1) local mentions
		if len(mentions) > 0 && scue.mention_len > 0 {
			for mi in sc.sent_mentions[scue.mention_off : scue.mention_off + u32(scue.mention_len)] {
				m := mentions[mi]
				if m.start_byte < re && rs < m.end_byte {
					dup := false
					for em in sc.tmp_mentions { if em == m.mention_id { dup = true; break } }
					if !dup do append(&sc.tmp_mentions, m.mention_id)
				}
			}
		}
		// O(1) local cues
		if len(ext_cues) > 0 && scue.cue_len > 0 {
			for ci in sc.sent_ext_cues[scue.cue_off : scue.cue_off + u32(scue.cue_len)] {
				c := ext_cues[ci]
				if cue_supports_lens(c.kind, lens) && c.start_byte < re && rs < c.end_byte {
					dup := false
					for ec in sc.tmp_cues { if ec == c.cue_id { dup = true; break } }
					if !dup do append(&sc.tmp_cues, c.cue_id)
				}
			}
		}
		// O(1) local hints
		if len(ext_hints) > 0 && scue.hint_len > 0 {
			for hi in sc.sent_ext_hints[scue.hint_off : scue.hint_off + u32(scue.hint_len)] {
				eh := ext_hints[hi]
				if eh.start_byte < re && rs < eh.end_byte {
					dup := false
					for existing in sc.tmp_hints { if existing == eh.hint_id { dup = true; break } }
					if !dup do append(&sc.tmp_hints, eh.hint_id)
				}
			}
		}
	}

	for w in u32(0) ..< 3 {
		word := tb_sum[w]
		for word != 0 {
			b := u32(bits.trailing_zeros(word))
			word &= word - 1
			append(&sc.tmp_triggers, u16(w * 64 + b))
		}
	}

	// Deterministic structural hash for exact deduplication
	h: u64 = 0xcbf29ce484222325
	h ~= u64(lens) * 0x9e3779b97f4a7c15
	h ~= (u64(rs) << 32) | u64(re)
	h *= 0x0100000001b3
	for tid in sc.tmp_triggers {
		h ~= u64(tid); h *= 0x0100000001b3
	}
	for cid in sc.tmp_cues {
		h ~= u64(cid); h *= 0x0100000001b3
	}

	dk := Draft_Key{lens = u8(lens), start = rs, end = re, hash = h}
	prev_s, seen := sc.seen_drafts[dk]
	if seen && prev_s == sc.seen_stamp do return
	sc.seen_drafts[dk] = sc.seen_stamp

	bw_s, bw_e := base_chunk_window_for_range(sub, rs, re)

	t_off := u32(len(out.trigger_pool))
	for tid in sc.tmp_triggers do append(&out.trigger_pool, tid)
	m_off := u32(len(out.mention_pool))
	for mid in sc.tmp_mentions do append(&out.mention_pool, mid)
	c_off := u32(len(out.ext_cue_pool))
	for cid in sc.tmp_cues do append(&out.ext_cue_pool, cid)
	h_off := u32(len(out.ext_hint_pool))
	for hid in sc.tmp_hints do append(&out.ext_hint_pool, hid)

	_ = st
	append(&out.chunks, Lens_Chunk{
		id_hash          = h,
		lens             = lens,
		handle           = Text_Handle{rev_id = sub.rev_id, start_byte = rs, end_byte = re},
		base_chunk_start = bw_s,
		base_chunk_end   = bw_e,
		sentence_start   = min(sent_s, n_sent),
		sentence_end     = min(sent_e, n_sent),
		trigger_off      = t_off,
		trigger_len      = u16(len(sc.tmp_triggers)),
		mention_off      = m_off,
		mention_len      = u16(len(sc.tmp_mentions)),
		ext_cue_off      = c_off,
		ext_cue_len      = u16(len(sc.tmp_cues)),
		ext_hint_off     = h_off,
		ext_hint_len     = u16(len(sc.tmp_hints)),
		content_hash     = fnv1a_64(slice_b),
	})
	out.counts_by_lens[lens] += 1
}

// ── Public Dynamic Lens Chunker Entrypoint ───────────────────────────────────

@(private)
DESC_STARTERS := [?][]u8{
	{'s','h','e',' '}, {'h','e',' '}, {'t','h','e','y',' '},
	{'h','e','r',' '}, {'h','i','s',' '}, {'t','h','e','i','r',' '},
	{'t','h','e',' '}, {'a',' '}, {'a','n',' '},
}

@(private)
starts_with_desc_starter :: proc(slice_b: []u8) -> bool {
	s, e := trim_byte_range(slice_b, 0, u32(len(slice_b)))
	if s >= e do return false
	sub := slice_b[s:e]
	for ds in DESC_STARTERS {
		if len(sub) < len(ds) do continue
		ok := true
		for i in 0 ..< len(ds) {
			if ascii_lower(sub[i]) != ds[i] { ok = false; break }
		}
		if ok do return true
	}
	return false
}

@(private)
sent_window_bounds :: #force_inline proc "contextless" (
	sub: ^Structural_Substrate,
	center: u32,
	pad: u32,
) -> (s_idx, e_idx, b_start, b_end: u32) {
	n := u32(len(sub.sentences))
	if n == 0 do return 0, 0, 0, 0
	s_idx = center - min(center, pad)
	e_idx = min(n, center + pad + 1)
	b_start = sub.sentences[s_idx].handle.start_byte
	b_end = sub.sentences[e_idx - 1].handle.end_byte
	return
}

build_lens_chunks :: proc(
	dfa: ^Lens_Automaton,
	st: ^Source_Table,
	sub: ^Structural_Substrate,
	mentions: []External_Mention = nil,
	ext_cues: []External_Cue = nil,
	ext_hints: []External_Hint = nil,
	ext_edges: []External_Mention_Edge = nil,
	cfg: Lens_Chunker_Config = DEFAULT_LENS_CONFIG,
	sc: ^Substrate_Scratch,
	out: ^Lens_Result,
) -> Resolve_Status {
	lens_result_clear(out)
	if len(sub.sentences) == 0 do return .Ok

	bytes, ok := source_get_bytes(st, sub.rev_id)
	if !ok do return .Unbound

	sc.seen_stamp += 1
	if sc.seen_stamp == 0 {
		clear(&sc.seen_drafts)
		sc.seen_stamp = 1
	}

	// Single-pass static cue DFA scan + flat O(1) prefix-bucket external indexing
	scan_sentence_triggers(dfa, bytes, sub, sc)
	index_externals_by_sentence(sub, mentions, ext_cues, ext_hints, sc)

	n_sent := u32(len(sub.sentences))

	// 1. Entity Lens
	if (cfg.enabled_mask & LBIT_ENTITY) != 0 {
		pad := u32(cfg.ctx_sentences[Lens_Kind.Entity])
		for m in mentions {
			if m.kind == 2 do continue // skip bare Pronoun centers matching lens.rs:537
			center := sentence_index_for_offset(sub, (m.start_byte + m.end_byte) / 2)
			s_idx, e_idx, rs, re := sent_window_bounds(sub, center, pad)
			if e_idx < n_sent {
				nh := sub.sentences[e_idx].handle
				if starts_with_desc_starter(bytes[nh.start_byte:nh.end_byte]) {
					re = max(re, nh.end_byte)
					e_idx += 1
				}
			}
			rs = min(rs, m.start_byte)
			re = max(re, m.end_byte)
			emit_lens_chunk(dfa, st, bytes, sub, cfg, sc, out, .Entity, rs, re, s_idx, e_idx, mentions, ext_cues, ext_hints)
		}
	}

	// 2. Relationship Lens (from external hints, mention graph edges, + >=2 mention sentences with relation cues)
	if (cfg.enabled_mask & LBIT_RELATIONSHIP) != 0 {
		pad := u32(cfg.ctx_sentences[Lens_Kind.Relationship])
		for h in ext_hints {
			if h.kind == .Entity_Pair || h.kind == .Relationship || h.kind == .Dialogue_Speaker {
				center := sentence_index_for_offset(sub, (h.start_byte + h.end_byte) / 2)
				s_idx, e_idx, rs, re := sent_window_bounds(sub, center, pad)
				rs = min(rs, h.start_byte)
				re = max(re, h.end_byte)
				emit_lens_chunk(dfa, st, bytes, sub, cfg, sc, out, .Relationship, rs, re, s_idx, e_idx, mentions, ext_cues, ext_hints)
			}
		}
		for edge in ext_edges {
			if edge.kind == .Known_Alias_Match || edge.kind == .Pronoun_Candidate ||
			   edge.kind == .Dependency_Core_Arg || edge.kind == .Speaker_Continuity {
				if int(edge.left_idx) < len(mentions) && int(edge.right_idx) < len(mentions) {
					ml := mentions[edge.left_idx]
					mr := mentions[edge.right_idx]
					ms := min(ml.start_byte, mr.start_byte)
					me := max(ml.end_byte, mr.end_byte)
					center := sentence_index_for_offset(sub, (ms + me) / 2)
					s_idx, e_idx, rs, re := sent_window_bounds(sub, center, pad)
					rs = min(rs, ms)
					re = max(re, me)
					emit_lens_chunk(dfa, st, bytes, sub, cfg, sc, out, .Relationship, rs, re, s_idx, e_idx, mentions, ext_cues, ext_hints)
				}
			}
		}
	}

	// 3..8 Single Linear Pass over Sentences for Event / Temporal / Causal / Attribute / Worldbuilding / Evidence
	for idx in u32(0) ..< n_sent {
		cue := sc.sent_cues[idx]
		if cue.lens_bits == 0 do continue

		if (cfg.enabled_mask & cue.lens_bits & LBIT_RELATIONSHIP) != 0 {
			if cue.mention_len >= 2 {
				s_idx, e_idx, rs, re := sent_window_bounds(sub, idx, u32(cfg.ctx_sentences[Lens_Kind.Relationship]))
				emit_lens_chunk(dfa, st, bytes, sub, cfg, sc, out, .Relationship, rs, re, s_idx, e_idx, mentions, ext_cues, ext_hints)
			}
		}
		if (cfg.enabled_mask & cue.lens_bits & LBIT_EVENT) != 0 {
			s_idx, e_idx, rs, re := sent_window_bounds(sub, idx, u32(cfg.ctx_sentences[Lens_Kind.Event]))
			emit_lens_chunk(dfa, st, bytes, sub, cfg, sc, out, .Event, rs, re, s_idx, e_idx, mentions, ext_cues, ext_hints)
		}
		if (cfg.enabled_mask & cue.lens_bits & LBIT_TEMPORAL) != 0 {
			pad := u32(cfg.ctx_sentences[Lens_Kind.Temporal])
			if (cue.flags & TFLAG_TEMPORAL_BOUNDARY) != 0 && pad < 1 do pad = 1
			s_idx, e_idx, rs, re := sent_window_bounds(sub, idx, pad)
			emit_lens_chunk(dfa, st, bytes, sub, cfg, sc, out, .Temporal, rs, re, s_idx, e_idx, mentions, ext_cues, ext_hints)
		}
		if (cfg.enabled_mask & cue.lens_bits & LBIT_CAUSAL) != 0 {
			pad := u32(cfg.ctx_sentences[Lens_Kind.Causal])
			s_idx, e_idx, _, _ := sent_window_bounds(sub, idx, pad)
			if (cue.flags & TFLAG_CAUSAL_EFFECT_LD) != 0 && idx > 0 {
				s_idx = min(s_idx, idx - 1)
			}
			if (cue.flags & TFLAG_CAUSAL_CAUSE_LD) != 0 {
				e_idx = max(e_idx, min(n_sent, idx + 2))
			}
			rs := sub.sentences[s_idx].handle.start_byte
			re := sub.sentences[e_idx - 1].handle.end_byte
			emit_lens_chunk(dfa, st, bytes, sub, cfg, sc, out, .Causal, rs, re, s_idx, e_idx, mentions, ext_cues, ext_hints)
		}
		if (cfg.enabled_mask & cue.lens_bits & LBIT_ATTRIBUTE) != 0 {
			s_idx, e_idx, rs, re := sent_window_bounds(sub, idx, u32(cfg.ctx_sentences[Lens_Kind.Attribute]))
			emit_lens_chunk(dfa, st, bytes, sub, cfg, sc, out, .Attribute, rs, re, s_idx, e_idx, mentions, ext_cues, ext_hints)
		}
		if (cfg.enabled_mask & cue.lens_bits & LBIT_WORLDBUILDING) != 0 {
			s_idx, e_idx, rs, re := sent_window_bounds(sub, idx, u32(cfg.ctx_sentences[Lens_Kind.Worldbuilding]))
			emit_lens_chunk(dfa, st, bytes, sub, cfg, sc, out, .Worldbuilding, rs, re, s_idx, e_idx, mentions, ext_cues, ext_hints)
		}
		if (cfg.enabled_mask & cue.lens_bits & LBIT_EVIDENCE) != 0 {
			s_idx, e_idx, rs, re := sent_window_bounds(sub, idx, u32(cfg.ctx_sentences[Lens_Kind.Evidence]))
			emit_lens_chunk(dfa, st, bytes, sub, cfg, sc, out, .Evidence, rs, re, s_idx, e_idx, mentions, ext_cues, ext_hints)
		}
	}

	return .Ok
}
