package synapse

// ============================================================================
// S02 + S07 · Adaptive Weight Representation, Serialization & Malformed Rejection
//   1. DUAL_BITPLANE: 2.00 bpw payload + 20 B header
//   2. BITCOS_SPARSE: 1-bit nz mask + compact sign bits (ideal 2 - z bpw) + row offsets + 20 B header
//   3. PACKED_TRIT:   5 trits/byte base-3 (ideal 1.60 bpw; valid byte < 243) + 20 B header
// Every wire buffer carries: magic(4) | ver(2) | repr(1) | pad(1) | rows(4) | cols(4) | crc32(4) = 20 B.
// ============================================================================

SYN_WIRE_HDR_BYTES :: 20

@(private)
put_u16_le :: #force_inline proc "contextless" (dst: []u8, off: int, v: u16) {
	dst[off] = u8(v); dst[off + 1] = u8(v >> 8)
}

@(private)
put_u32_le :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	dst[off] = u8(v); dst[off + 1] = u8(v >> 8); dst[off + 2] = u8(v >> 16); dst[off + 3] = u8(v >> 24)
}

@(private)
get_u16_le :: #force_inline proc "contextless" (src: []u8, off: int) -> u16 {
	return u16(src[off]) | (u16(src[off + 1]) << 8)
}

@(private)
get_u32_le :: #force_inline proc "contextless" (src: []u8, off: int) -> u32 {
	return u32(src[off]) | (u32(src[off + 1]) << 8) | (u32(src[off + 2]) << 16) | (u32(src[off + 3]) << 24)
}

syn_measure_repr_bytes :: proc "contextless" (rows, cols, total_nz: int) -> (dual_b, bitcos_b, trit_b: int, dual_meta, bitcos_meta, trit_meta: int) {
	n := rows * cols
	words := (cols + 63) / 64
	dual_b = rows * words * 16
	dual_meta = SYN_WIRE_HDR_BYTES

	nz_mask_bytes := rows * ((cols + 7) / 8)
	sign_bytes := (total_nz + 7) / 8
	bitcos_b = nz_mask_bytes + sign_bytes
	bitcos_meta = SYN_WIRE_HDR_BYTES + 4 // stores total_nz

	trit_b = (n + 4) / 5
	trit_meta = SYN_WIRE_HDR_BYTES
	return
}

// Deterministic selector based on ACTUAL serialized bytes (payload + metadata)!
syn_select_repr :: proc "contextless" (rows, cols, total_nz: int) -> Synapse_Repr {
	db, bb, tb, dm, bm, tm := syn_measure_repr_bytes(rows, cols, total_nz)
	dt := db + dm
	bt := bb + bm
	tt := tb + tm
	if bt <= tt && bt <= dt { return .BITCOS_SPARSE }
	if tt <= dt { return .PACKED_TRIT }
	return .DUAL_BITPLANE
}

// ---- Encode / Decode ----

syn_encode_repr :: proc(repr: Synapse_Repr, rows, cols: int, w: []i8, alloc := context.allocator) -> (buf: []u8, payload_b, meta_b: int, ok: bool) {
	n := rows * cols
	if len(w) != n || rows <= 0 || cols <= 0 { return nil, 0, 0, false }
	nz := 0
	for v in w {
		if v < -1 || v > 1 { return nil, 0, 0, false }
		if v != 0 { nz += 1 }
	}
	db, bb, tb, dm, bm, tm := syn_measure_repr_bytes(rows, cols, nz)
	switch repr {
	case .DUAL_BITPLANE:
		payload_b = db; meta_b = dm
		buf = make([]u8, meta_b + payload_b, alloc)
		words := (cols + 63) / 64
		off := SYN_WIRE_HDR_BYTES
		for r in 0 ..< rows {
			wp_tmp := make([]u64, words, context.temp_allocator)
			wn_tmp := make([]u64, words, context.temp_allocator)
			syn_dual_encode_row(w[r * cols : (r + 1) * cols], wp_tmp, wn_tmp)
			for wd in 0 ..< words {
				v := wp_tmp[wd]
				for b in 0 ..< 8 { buf[off + b] = u8(v >> uint(b * 8)) }
				off += 8
			}
			for wd in 0 ..< words {
				v := wn_tmp[wd]
				for b in 0 ..< 8 { buf[off + b] = u8(v >> uint(b * 8)) }
				off += 8
			}
		}
	case .BITCOS_SPARSE:
		payload_b = bb; meta_b = bm
		buf = make([]u8, meta_b + payload_b, alloc)
		put_u32_le(buf, SYN_WIRE_HDR_BYTES, u32(nz))
		row_m_bytes := (cols + 7) / 8
		mask_off := SYN_WIRE_HDR_BYTES + 4
		sign_off := mask_off + rows * row_m_bytes
		s_idx := 0
		for r in 0 ..< rows {
			rm := mask_off + r * row_m_bytes
			for c in 0 ..< cols {
				val := w[r * cols + c]
				if val != 0 {
					buf[rm + (c >> 3)] |= u8(1) << uint(c & 7)
					if val > 0 {
						buf[sign_off + (s_idx >> 3)] |= u8(1) << uint(s_idx & 7)
					}
					s_idx += 1
				}
			}
		}
	case .PACKED_TRIT:
		payload_b = tb; meta_b = tm
		buf = make([]u8, meta_b + payload_b, alloc)
		off := SYN_WIRE_HDR_BYTES
		i := 0
		for i < n {
			packed: u8 = 0
			pow3: u8 = 1
			for t in 0 ..< 5 {
				d: u8 = 1 // maps -1->0, 0->1, +1->2
				if i + t < n {
					v := w[i + t]
					d = 0 if v < 0 else (2 if v > 0 else 1)
				}
				packed += d * pow3
				pow3 *= 3
			}
			buf[off] = packed
			off += 1
			i += 5
		}
	}
	put_u32_le(buf, 0, SYN_MAGIC)
	put_u16_le(buf, 4, SYN_FMT_VER)
	buf[6] = u8(repr)
	buf[7] = 0
	put_u32_le(buf, 8, u32(rows))
	put_u32_le(buf, 12, u32(cols))
	crc := syn_crc32_bytes(buf[SYN_WIRE_HDR_BYTES:])
	put_u32_le(buf, 16, crc)
	return buf, payload_b, meta_b, true
}

Syn_Decode_Err :: enum u8 {
	Ok = 0,
	Truncated,
	Bad_Magic,
	Bad_Version,
	Bad_Repr,
	Bad_Dims,
	Bad_CRC,
	Overlap_Bitplane,
	Bad_Trit_Byte,
	Bad_Bitcos_NZ,
}

syn_decode_repr :: proc(buf: []u8, alloc := context.allocator) -> (repr: Synapse_Repr, rows, cols: int, w: []i8, err: Syn_Decode_Err) {
	if len(buf) < SYN_WIRE_HDR_BYTES { return .DUAL_BITPLANE, 0, 0, nil, .Truncated }
	if get_u32_le(buf, 0) != SYN_MAGIC { return .DUAL_BITPLANE, 0, 0, nil, .Bad_Magic }
	if get_u16_le(buf, 4) != SYN_FMT_VER { return .DUAL_BITPLANE, 0, 0, nil, .Bad_Version }
	if buf[6] > 2 { return .DUAL_BITPLANE, 0, 0, nil, .Bad_Repr }
	repr = Synapse_Repr(buf[6])
	rows = int(get_u32_le(buf, 8))
	cols = int(get_u32_le(buf, 12))
	if rows <= 0 || cols <= 0 || rows > 65536 || cols > 65536 { return repr, 0, 0, nil, .Bad_Dims }
	if get_u32_le(buf, 16) != syn_crc32_bytes(buf[SYN_WIRE_HDR_BYTES:]) { return repr, 0, 0, nil, .Bad_CRC }

	n := rows * cols
	switch repr {
	case .DUAL_BITPLANE:
		words := (cols + 63) / 64
		need := SYN_WIRE_HDR_BYTES + rows * words * 16
		if len(buf) != need { return repr, 0, 0, nil, .Truncated }
		w = make([]i8, n, alloc)
		off := SYN_WIRE_HDR_BYTES
		for r in 0 ..< rows {
			wp_tmp := make([]u64, words, context.temp_allocator)
			wn_tmp := make([]u64, words, context.temp_allocator)
			for wd in 0 ..< words {
				v: u64 = 0
				for b in 0 ..< 8 { v |= u64(buf[off + b]) << uint(b * 8) }
				wp_tmp[wd] = v
				off += 8
			}
			for wd in 0 ..< words {
				v: u64 = 0
				for b in 0 ..< 8 { v |= u64(buf[off + b]) << uint(b * 8) }
				wn_tmp[wd] = v
				off += 8
			}
			if !syn_dual_decode_row(wp_tmp, wn_tmp, w[r * cols : (r + 1) * cols]) {
				delete(w, alloc)
				return repr, 0, 0, nil, .Overlap_Bitplane
			}
		}
	case .BITCOS_SPARSE:
		if len(buf) < SYN_WIRE_HDR_BYTES + 4 { return repr, 0, 0, nil, .Truncated }
		nz := int(get_u32_le(buf, SYN_WIRE_HDR_BYTES))
		row_m_bytes := (cols + 7) / 8
		mask_bytes := rows * row_m_bytes
		sign_bytes := (nz + 7) / 8
		if nz < 0 || nz > n || len(buf) != SYN_WIRE_HDR_BYTES + 4 + mask_bytes + sign_bytes {
			return repr, 0, 0, nil, .Bad_Bitcos_NZ
		}
		mask_off := SYN_WIRE_HDR_BYTES + 4
		sign_off := mask_off + mask_bytes
		// Verify popcount of mask == nz
		cnt := 0
		for r in 0 ..< rows {
			rm := mask_off + r * row_m_bytes
			for c in 0 ..< cols {
				if ((buf[rm + (c >> 3)] >> uint(c & 7)) & 1) != 0 { cnt += 1 }
			}
		}
		if cnt != nz { return repr, 0, 0, nil, .Bad_Bitcos_NZ }
		w = make([]i8, n, alloc)
		s_idx := 0
		for r in 0 ..< rows {
			rm := mask_off + r * row_m_bytes
			for c in 0 ..< cols {
				if ((buf[rm + (c >> 3)] >> uint(c & 7)) & 1) != 0 {
					pos := ((buf[sign_off + (s_idx >> 3)] >> uint(s_idx & 7)) & 1) != 0
					w[r * cols + c] = 1 if pos else -1
					s_idx += 1
				}
			}
		}
	case .PACKED_TRIT:
		need := SYN_WIRE_HDR_BYTES + (n + 4) / 5
		if len(buf) != need { return repr, 0, 0, nil, .Truncated }
		w = make([]i8, n, alloc)
		off := SYN_WIRE_HDR_BYTES
		i := 0
		for i < n {
			packed := buf[off]
			if packed >= 243 {
				delete(w, alloc)
				return repr, 0, 0, nil, .Bad_Trit_Byte
			}
			v := int(packed)
			for t in 0 ..< 5 {
				d := v % 3
				v /= 3
				if i + t < n {
					w[i + t] = i8(d - 1)
				}
			}
			off += 1
			i += 5
		}
	}
	return repr, rows, cols, w, .Ok
}
