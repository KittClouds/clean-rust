package syve

import "core:math/bits"

// Minimum bits required to represent v (0..=32; 0 iff v == 0).
bit_width_u32 :: #force_inline proc "contextless" (v: u32) -> u8 {
	if v == 0 do return 0
	return u8(32 - bits.leading_zeros(v))
}

// Compute tightest SIMD-BP128 bit width across doc_id deltas in block.
compute_block_delta_width :: proc "contextless" (docs: []u32) -> u8 {
	if len(docs) <= 1 do return 0
	max_d: u32 = 0
	prev := docs[0]
	for i in 1 ..< len(docs) {
		d := docs[i] - prev
		if d > max_d do max_d = d
		prev = docs[i]
	}
	return bit_width_u32(max_d)
}

// Pack up to 128 sorted internal doc_id deltas (after min_doc_id) + sparse TF lanes into `arena`.
encode_posting_block :: proc(
	arena:      ^[dynamic]u8,
	docs:       []u32,
	tfs:        [][MAX_FIELDS]u16,
	hdr_out:    ^Posting_Block_Header,
) {
	n := len(docs)
	assert(n >= 1 && n <= BLOCK_SIZE)
	assert(len(tfs) == n)

	hdr_out.min_doc_id = docs[0]
	hdr_out.max_doc_id = docs[n - 1]
	hdr_out.doc_count = u8(n)
	hdr_out.payload_offset = u32(len(arena^))

	w := compute_block_delta_width(docs)
	hdr_out.delta_width_bits = w

	// 1. Pack (n - 1) doc_id deltas (docs[i] - docs[i-1]) into ceil((n-1)*w / 8) bytes (padded to u32)
	if w > 0 && n > 1 {
		total_bits := (n - 1) * int(w)
		n_u32 := (total_bits + 31) / 32
		off := len(arena^)
		resize(arena, off + n_u32 * 4)
		words := (([^]u32)(raw_data(arena^[off:])))[:n_u32]
		for wi in 0 ..< n_u32 do words[wi] = 0

		bit_pos := 0
		prev := docs[0]
		mask := (u64(1) << uint(w)) - 1
		for i in 1 ..< n {
			delta := u64(docs[i] - prev) & mask
			prev = docs[i]
			widx := bit_pos >> 5
			sh := uint(bit_pos & 31)
			words[widx] |= u32(delta << sh)
			if sh + uint(w) > 32 {
				words[widx + 1] |= u32(delta >> (32 - sh))
			}
			bit_pos += int(w)
		}
	}

	// 2. Detect active fields & overflow TFs (> 254)
	active_mask: u8 = 0
	has_ov := false
	Overflow_Entry :: struct {
		slot:  u8,
		field: u8,
		val:   u16,
	}
	ov_buf: [MAX_FIELDS * BLOCK_SIZE]Overflow_Entry
	ov_cnt := 0

	for f in 0 ..< MAX_FIELDS {
		any_nz := false
		for i in 0 ..< n {
			if tfs[i][f] > 0 {
				any_nz = true
				break
			}
		}
		if any_nz {
			active_mask |= u8(1) << u8(f)
		}
	}
	hdr_out.active_fields_mask = active_mask

	for f in 0 ..< MAX_FIELDS {
		if (active_mask & (u8(1) << u8(f))) == 0 do continue
		for i in 0 ..< n {
			v := tfs[i][f]
			if v >= 255 {
				append(arena, u8(255))
				has_ov = true
				ov_buf[ov_cnt] = Overflow_Entry{slot = u8(i), field = u8(f), val = v}
				ov_cnt += 1
			} else {
				append(arena, u8(v))
			}
		}
	}

	if has_ov {
		hdr_out.flags = 1
		append(arena, u8(ov_cnt & 0xFF), u8((ov_cnt >> 8) & 0xFF))
		for oi in 0 ..< ov_cnt {
			e := ov_buf[oi]
			append(arena, e.slot, e.field, u8(e.val & 0xFF), u8((e.val >> 8) & 0xFF))
		}
	} else {
		hdr_out.flags = 0
	}
}

// Fast block decode into caller-owned Decode buffers (0 allocations).
decode_posting_block :: proc "contextless" (
	arena:    []u8,
	hdr:      ^Posting_Block_Header,
	out_docs: ^[BLOCK_SIZE]u32,
	out_tfs:  ^[MAX_FIELDS][BLOCK_SIZE]u16,
) -> (n: int) {
	n = int(hdr.doc_count)
	if n <= 0 do return 0

	// 1. Decode internal doc_ids
	cur := hdr.min_doc_id
	out_docs[0] = cur
	off := int(hdr.payload_offset)
	w := int(hdr.delta_width_bits)

	if n > 1 {
		if w == 0 {
			for i in 1 ..< n do out_docs[i] = cur
		} else {
			total_bits := (n - 1) * w
			n_u32 := (total_bits + 31) / 32
			p := arena[off:]
			switch w {
			case 1, 2, 4:
				mask := u32((1 << uint(w)) - 1)
				wi := 0
				sh: uint = 0
				word := u32(p[0]) | (u32(p[1]) << 8) | (u32(p[2]) << 16) | (u32(p[3]) << 24)
				for i in 1 ..< n {
					cur += (word >> sh) & mask
					out_docs[i] = cur
					sh += uint(w)
					if sh >= 32 {
						sh -= 32
						wi += 4
						if wi < n_u32 * 4 {
							word = u32(p[wi]) | (u32(p[wi+1]) << 8) | (u32(p[wi+2]) << 16) | (u32(p[wi+3]) << 24)
						}
					}
				}
			case 8:
				// Packed inside little-endian u32 words -> contiguous bytes!
				for i in 1 ..< n {
					cur += u32(p[i - 1])
					out_docs[i] = cur
				}
			case 16:
				for i in 1 ..< n {
					b_i := (i - 1) * 2
					cur += u32(p[b_i]) | (u32(p[b_i + 1]) << 8)
					out_docs[i] = cur
				}
			case 32:
				for i in 1 ..< n {
					b_i := (i - 1) * 4
					cur += u32(p[b_i]) | (u32(p[b_i+1]) << 8) | (u32(p[b_i+2]) << 16) | (u32(p[b_i+3]) << 24)
					out_docs[i] = cur
				}
			case:
				bit_pos := 0
				mask := (u64(1) << uint(w)) - 1
				for i in 1 ..< n {
					wi := (bit_pos >> 5) * 4
					sh := uint(bit_pos & 31)
					w0 := u64(u32(p[wi]) | (u32(p[wi+1]) << 8) | (u32(p[wi+2]) << 16) | (u32(p[wi+3]) << 24))
					d: u64
					if sh + uint(w) <= 32 {
						d = (w0 >> sh) & mask
					} else {
						w1 := u64(u32(p[wi+4]) | (u32(p[wi+5]) << 8) | (u32(p[wi+6]) << 16) | (u32(p[wi+7]) << 24))
						d = ((w0 >> sh) | (w1 << (32 - sh))) & mask
					}
					cur += u32(d)
					out_docs[i] = cur
					bit_pos += w
				}
			}
			off += n_u32 * 4
		}
	}

	// 2. Decode only active sparse TF lanes
	am := hdr.active_fields_mask
	for f in 0 ..< MAX_FIELDS {
		if (am & (u8(1) << u8(f))) != 0 {
			lane := arena[off : off + n]
			dst := &out_tfs[f]
			for i in 0 ..< n {
				dst[i] = u16(lane[i])
			}
			off += n
		}
	}

	// 3. Patch rare overflow TFs (> 254)
	if (hdr.flags & 1) != 0 {
		ov_cnt := int(u16(arena[off]) | (u16(arena[off + 1]) << 8))
		off += 2
		for _ in 0 ..< ov_cnt {
			slot := int(arena[off])
			fld := int(arena[off + 1])
			val := u16(arena[off + 2]) | (u16(arena[off + 3]) << 8)
			out_tfs[fld][slot] = val
			off += 4
		}
	}
	return n
}

// Lower-bound binary search for `target` inside sorted `docs[lo..<hi]`.
find_doc_in_decoded :: #force_inline proc "contextless" (docs: []u32, lo_in, hi: int, target: u32) -> (idx: int, found: bool) {
	lo := lo_in
	end := hi
	for lo < end {
		mid := int(u32(lo + end) >> 1)
		if docs[mid] < target {
			lo = mid + 1
		} else {
			end = mid
		}
	}
	return lo, (lo < hi && docs[lo] == target)
}
