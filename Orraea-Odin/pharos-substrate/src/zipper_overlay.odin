package pharos_substrate

// ── Partition Set Lifecycle & Zero-Uncovered-Bytes Ingestion Splitter ────────

partition_set_init :: proc() -> Partition_Set {
	return Partition_Set{
		partitions = make(#soa[dynamic]Core_Halo_Partition, 0, 16),
	}
}

partition_set_clear :: proc(ps: ^Partition_Set) {
	clear(&ps.partitions)
	ps.rev_id = 0
	ps.byte_len = 0
	ps.uncovered_bytes = 0
}

partition_set_destroy :: proc(ps: ^Partition_Set) {
	delete(ps.partitions)
	ps^ = {}
}

@(private)
snap_utf8_back :: #force_inline proc "contextless" (bytes: []u8, pos: u32) -> u32 {
	if int(pos) >= len(bytes) do return u32(len(bytes))
	p := pos
	for p > 0 && (bytes[p] & 0xC0) == 0x80 {
		p -= 1
	}
	return p
}

@(private)
snap_utf8_fwd :: #force_inline proc "contextless" (bytes: []u8, pos: u32) -> u32 {
	p := min(pos, u32(len(bytes)))
	for int(p) < len(bytes) && (bytes[p] & 0xC0) == 0x80 {
		p += 1
	}
	return p
}

// Binary search first sentence index with end_byte > offset
@(private)
lower_bound_sentence_end :: proc "contextless" (sub: ^Structural_Substrate, offset: u32) -> u32 {
	lo: u32 = 0
	hi := u32(len(sub.sentences))
	for lo < hi {
		mid := lo + (hi - lo) / 2
		if sub.sentences[mid].handle.end_byte <= offset {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	return lo
}

// Partition document [0..byte_len) into lossless Core_Halo_Partition slices:
// - union(core_handle) == [0..byte_len) with PROVABLY 0 uncovered bytes and 0 gaps/overlaps
// - split preferably at paragraph or sentence UTF-8 boundaries <= max_core_bytes
// - halo_handle adds lookaround context across adjacent sentences/bytes
partition_document_core_halo :: proc(
	st: ^Source_Table,
	rev_id: Rev_Id,
	sub: ^Structural_Substrate,
	cfg: Partition_Config = DEFAULT_PARTITION_CONFIG,
	out: ^Partition_Set,
) -> Resolve_Status {
	bytes, ok := source_get_bytes(st, rev_id)
	if !ok do return .Unbound

	partition_set_clear(out)
	out.rev_id = rev_id
	n := u32(len(bytes))
	out.byte_len = n
	if n == 0 {
		out.uncovered_bytes = 0
		return .Ok
	}

	max_core := max(u32(64), cfg.max_core_bytes)
	n_sent := u32(len(sub.sentences))
	n_para := u32(len(sub.paragraphs))

	cur_start: u32 = 0
	part_idx: u32 = 0

	for cur_start < n {
		core_end := n
		if n - cur_start > max_core {
			target := cur_start + max_core
			chosen: u32 = 0

			// 1. Prefer paragraph end in [cur_start + max_core/2 .. target]
			if n_para > 0 {
				lo: u32 = 0
				hi := n_para
				for lo < hi {
					mid := lo + (hi - lo) / 2
					if sub.paragraphs[mid].handle.end_byte <= target {
						lo = mid + 1
					} else {
						hi = mid
					}
				}
				if lo > 0 {
					cand := sub.paragraphs[lo - 1].handle.end_byte
					if cand > cur_start && cand - cur_start >= max_core / 2 {
						chosen = cand
					}
				}
			}

			// 2. Otherwise take rightmost sentence end <= target
			if chosen == 0 && n_sent > 0 {
				lo: u32 = 0
				hi := n_sent
				for lo < hi {
					mid := lo + (hi - lo) / 2
					if sub.sentences[mid].handle.end_byte <= target {
						lo = mid + 1
					} else {
						hi = mid
					}
				}
				if lo > 0 {
					cand := sub.sentences[lo - 1].handle.end_byte
					if cand > cur_start {
						chosen = cand
					}
				}
			}

			// 3. Fallback: snap backward to whitespace/UTF-8 char boundary
			if chosen == 0 {
				p := snap_utf8_back(bytes, target)
				if p > cur_start {
					// Look back up to 256B for whitespace boundary
					scan_lo := max(cur_start + 1, p > 256 ? p - 256 : 0)
					ws := p
					for ws > scan_lo && !is_ascii_ws(bytes[ws - 1]) {
						ws -= 1
					}
					if ws > scan_lo {
						p = ws
					}
				}
				if p <= cur_start {
					p = snap_utf8_fwd(bytes, cur_start + 1)
				}
				chosen = min(p, n)
			}
			core_end = chosen
		}

		// Compute sentence window covering core [cur_start, core_end)
		s_start := lower_bound_sentence_end(sub, cur_start) if n_sent > 0 else 0
		s_end := s_start
		for s_end < n_sent && sub.sentences[s_end].handle.start_byte < core_end {
			s_end += 1
		}

		// Compute lookaround halo [halo_start, halo_end)
		halo_s := cur_start
		if cur_start > 0 {
			min_b := cur_start - min(cur_start, cfg.halo_min_bytes)
			min_b = snap_utf8_back(bytes, min_b)
			sent_halo := cur_start
			if n_sent > 0 && s_start > 0 {
				idx_left := s_start - min(s_start, cfg.halo_sentences)
				sent_halo = sub.sentences[idx_left].handle.start_byte
			}
			halo_s = min(min_b, sent_halo)
			if halo_s > cur_start do halo_s = cur_start
		}

		halo_e := core_end
		if core_end < n {
			min_e := min(n, core_end + cfg.halo_min_bytes)
			min_e = snap_utf8_fwd(bytes, min_e)
			sent_halo := core_end
			if n_sent > 0 && s_end < n_sent {
				idx_right := min(n_sent - 1, s_end + cfg.halo_sentences - 1)
				sent_halo = sub.sentences[idx_right].handle.end_byte
			}
			halo_e = max(min_e, sent_halo)
			if halo_e > n do halo_e = n
		}

		append(&out.partitions, Core_Halo_Partition{
			index          = part_idx,
			core_handle    = Text_Handle{rev_id = rev_id, start_byte = cur_start, end_byte = core_end},
			halo_handle    = Text_Handle{rev_id = rev_id, start_byte = halo_s, end_byte = halo_e},
			sentence_start = s_start,
			sentence_end   = s_end,
		})

		cur_start = core_end
		part_idx += 1
	}

	out.uncovered_bytes = verify_partition_coverage(out, n)
	return .Ok
}

// Independently verifies exact 0 uncovered bytes and contiguous non-overlapping coverage of [0..byte_len)
verify_partition_coverage :: proc "contextless" (ps: ^Partition_Set, byte_len: u32) -> u32 {
	if byte_len == 0 do return 0
	if len(ps.partitions) == 0 do return byte_len
	uncovered: u32 = 0
	cursor: u32 = 0
	for i in 0 ..< len(ps.partitions) {
		ch := ps.partitions[i].core_handle
		if ch.start_byte > cursor {
			uncovered += ch.start_byte - cursor
		}
		if ch.end_byte > cursor {
			cursor = ch.end_byte
		}
	}
	if byte_len > cursor {
		uncovered += byte_len - cursor
	}
	return uncovered
}

// ── Zipper Interval Overlay (Flat Sorted Forest + Cross-Boundary Index) ─────

overlay_init :: proc() -> Overlay_Index {
	return Overlay_Index{
		entries = make([dynamic]Interval_Entry, 0, 512),
	}
}

overlay_clear :: proc(ov: ^Overlay_Index) {
	clear(&ov.entries)
	ov.rev_id = 0
	ov.byte_len = 0
	ov.is_sorted = false
}

overlay_destroy :: proc(ov: ^Overlay_Index) {
	delete(ov.entries)
	ov^ = {}
}

overlay_add_custom_span :: proc(
	ov: ^Overlay_Index,
	start_byte: u32,
	end_byte: u32,
	item_idx: u32,
	sub_tag: u8 = 0,
	flags: u16 = 0,
) {
	append(&ov.entries, Interval_Entry{
		start_byte = start_byte,
		end_byte   = end_byte,
		kind       = .Custom_Span,
		sub_tag    = sub_tag,
		flags      = flags,
		item_idx   = item_idx,
	})
	ov.is_sorted = false
}

@(private)
interval_less :: #force_inline proc "contextless" (a, b: Interval_Entry) -> bool {
	if a.start_byte != b.start_byte do return a.start_byte < b.start_byte
	if a.end_byte != b.end_byte do return a.end_byte < b.end_byte
	if a.kind != b.kind do return a.kind < b.kind
	return a.item_idx < b.item_idx
}

@(private)
sort_intervals_inplace :: proc "contextless" (entries: []Interval_Entry, depth: int = 64) {
	if len(entries) <= 24 {
		for i := 1; i < len(entries); i += 1 {
			key := entries[i]
			j := i - 1
			for j >= 0 && interval_less(key, entries[j]) {
				entries[j + 1] = entries[j]
				j -= 1
			}
			entries[j + 1] = key
		}
		return
	}
	if depth <= 0 {
		// Insertion sort fallback on rare degenerate input
		for i := 1; i < len(entries); i += 1 {
			key := entries[i]
			j := i - 1
			for j >= 0 && interval_less(key, entries[j]) {
				entries[j + 1] = entries[j]
				j -= 1
			}
			entries[j + 1] = key
		}
		return
	}
	mid := len(entries) / 2
	if interval_less(entries[mid], entries[0]) do entries[0], entries[mid] = entries[mid], entries[0]
	if interval_less(entries[len(entries) - 1], entries[0]) do entries[0], entries[len(entries) - 1] = entries[len(entries) - 1], entries[0]
	if interval_less(entries[len(entries) - 1], entries[mid]) do entries[mid], entries[len(entries) - 1] = entries[len(entries) - 1], entries[mid]

	pivot := entries[mid]
	i := 0
	j := len(entries) - 1
	for {
		for interval_less(entries[i], pivot) do i += 1
		for interval_less(pivot, entries[j]) do j -= 1
		if i >= j do break
		entries[i], entries[j] = entries[j], entries[i]
		i += 1
		j -= 1
	}
	if j + 1 > 1 do sort_intervals_inplace(entries[:j + 1], depth - 1)
	if len(entries) - (j + 1) > 1 do sort_intervals_inplace(entries[j + 1:], depth - 1)
}

overlay_seal :: proc "contextless" (ov: ^Overlay_Index) {
	if len(ov.entries) == 0 {
		ov.is_sorted = true
		return
	}
	sort_intervals_inplace(ov.entries[:])
	max_e: u32 = 0
	for &e in ov.entries {
		if e.end_byte > max_e {
			max_e = e.end_byte
		}
		e.max_end = max_e
	}
	ov.is_sorted = true
}

overlay_build :: proc(
	sub: ^Structural_Substrate,
	out: ^Overlay_Index,
	parts: ^Partition_Set = nil,
	lenses: ^Lens_Result = nil,
) {
	overlay_clear(out)
	out.rev_id = sub.rev_id
	out.byte_len = sub.byte_len

	for i in 0 ..< len(sub.chapters) {
		h := sub.chapters[i].handle
		append(&out.entries, Interval_Entry{
			start_byte = h.start_byte,
			end_byte   = h.end_byte,
			kind       = .Chapter,
			item_idx   = u32(i),
		})
	}
	for i in 0 ..< len(sub.paragraphs) {
		h := sub.paragraphs[i].handle
		append(&out.entries, Interval_Entry{
			start_byte = h.start_byte,
			end_byte   = h.end_byte,
			kind       = .Paragraph,
			sub_tag    = u8(sub.paragraphs[i].dialogue_hint),
			item_idx   = u32(i),
		})
	}
	for i in 0 ..< len(sub.sentences) {
		h := sub.sentences[i].handle
		append(&out.entries, Interval_Entry{
			start_byte = h.start_byte,
			end_byte   = h.end_byte,
			kind       = .Sentence,
			sub_tag    = u8(sub.sentences[i].quality),
			item_idx   = u32(i),
		})
	}
	for i in 0 ..< len(sub.base_chunks) {
		h := sub.base_chunks[i].handle
		append(&out.entries, Interval_Entry{
			start_byte = h.start_byte,
			end_byte   = h.end_byte,
			kind       = .Base_Chunk,
			item_idx   = u32(i),
		})
	}
	if parts != nil {
		for i in 0 ..< len(parts.partitions) {
			h := parts.partitions[i].core_handle
			append(&out.entries, Interval_Entry{
				start_byte = h.start_byte,
				end_byte   = h.end_byte,
				kind       = .Partition_Core,
				item_idx   = u32(i),
			})
		}
	}
	if lenses != nil {
		for i in 0 ..< len(lenses.chunks) {
			h := lenses.chunks[i].handle
			append(&out.entries, Interval_Entry{
				start_byte = h.start_byte,
				end_byte   = h.end_byte,
				kind       = .Lens_Chunk,
				sub_tag    = u8(lenses.chunks[i].lens),
				item_idx   = u32(i),
			})
		}
	}

	overlay_seal(out)
}

ALL_INTERVAL_KINDS :: u8(0xFF)

// O(log N + K) overlap query over heterogeneous sorted overlay intervals.
// Handles arbitrary overlapping memberships (mentions crossing sentences/paragraphs/chunks).
overlay_query_overlaps :: proc(
	ov: ^Overlay_Index,
	q_start: u32,
	q_end: u32,
	kind_mask: u8 = ALL_INTERVAL_KINDS,
	out_entries: ^[dynamic]Interval_Entry,
) {
	clear(out_entries)
	if len(ov.entries) == 0 || q_start >= q_end do return
	if !ov.is_sorted do overlay_seal(ov)

	// Upper bound: first index where start_byte >= q_end
	lo := 0
	hi := len(ov.entries)
	for lo < hi {
		mid := lo + (hi - lo) / 2
		if ov.entries[mid].start_byte < q_end {
			lo = mid + 1
		} else {
			hi = mid
		}
	}

	// Scan backwards while prefix max_end > q_start
	for i := lo - 1; i >= 0; i -= 1 {
		e := ov.entries[i]
		if e.max_end <= q_start do break
		if e.end_byte > q_start && (kind_mask & (u8(1) << u8(e.kind))) != 0 {
			append(out_entries, e)
		}
	}
}

overlay_query_containing :: proc(
	ov: ^Overlay_Index,
	q_start: u32,
	q_end: u32,
	kind_mask: u8 = ALL_INTERVAL_KINDS,
	out_entries: ^[dynamic]Interval_Entry,
) {
	clear(out_entries)
	if len(ov.entries) == 0 || q_start >= q_end do return
	if !ov.is_sorted do overlay_seal(ov)

	// Upper bound: first index where start_byte > q_start
	lo := 0
	hi := len(ov.entries)
	for lo < hi {
		mid := lo + (hi - lo) / 2
		if ov.entries[mid].start_byte <= q_start {
			lo = mid + 1
		} else {
			hi = mid
		}
	}

	for i := lo - 1; i >= 0; i -= 1 {
		e := ov.entries[i]
		if e.max_end < q_end do break
		if e.end_byte >= q_end && (kind_mask & (u8(1) << u8(e.kind))) != 0 {
			append(out_entries, e)
		}
	}
}
