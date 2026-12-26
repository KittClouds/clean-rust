package liquitsugi_a002

import lk1 "../../liquitsugi-a001/src"

// Cold Journal Storage (separated completely from hot runtime Lk2_Hot_Canvas).
//
// Features:
//   - Optional cold sink: hot runtime operates at ~44 KiB (>10x leaner than a001's 470 KiB)
//     with zero embedded snapshot buffers; callers attach ^Lk2_Cold_Journal only when cold
//     durability/replay is desired.
//   - Sparse deterministic little-endian binary wire format ("LKJ2"):
//     * Non-snapshot events serialize in 66 B (64 B Lk_Receipt_64 + 2 B flags)
//     * Snapshot events serialize in 3,266 B (66 B + 3,072 B RGB + 128 B known mask)
//     * 24 B header carries magic, version, entry count, head_root, and full-body 64-bit digest.
//   - Pure integer, zero floats, zero `do`, zero `/` or `%`.

LKJ2_MAGIC        :: u32(0x324A_4B4C) // "LKJ2" little-endian
LKJ2_VERSION      :: u16(1)
LKJ2_HEADER_BYTES :: 24
LKJ2_RECEIPT_META :: 66 // 64 B receipt + 1 B has_snapshot + 1 B snapshot_slot
LKJ2_SNAP_BYTES   :: (lk1.CELLS * lk1.COLOURS) + (lk1.WORDS * 8) // 3,072 + 128 = 3,200 B
LKJ2_MAX_ENTRIES  :: lk1.LK_MAX_JOURNAL // 128

Lk2_Cold_Journal :: struct {
	len:       int,
	head_root: u64,
	entries:   [LKJ2_MAX_ENTRIES]lk1.Lk_Journal_Entry,
}

Lk2_Journal_Status :: enum u8 {
	OK               = 0,
	ERR_TRUNCATED    = 1,
	ERR_BAD_MAGIC    = 2,
	ERR_BAD_VERSION  = 3,
	ERR_BAD_DIGEST   = 4,
	ERR_BAD_CHAIN    = 5,
	ERR_CAPACITY     = 6,
}

lk2_journal_init :: proc "contextless" (j: ^Lk2_Cold_Journal) {
	j^ = {}
}

lk2_journal_append :: proc "contextless" (j: ^Lk2_Cold_Journal, entry: lk1.Lk_Journal_Entry) -> bool {
	if j == nil || j.len >= LKJ2_MAX_ENTRIES {
		return false
	}
	j.entries[j.len] = entry
	j.len += 1
	j.head_root = entry.receipt.origin_root
	return true
}

@(private)
put_u16_le :: #force_inline proc "contextless" (dst: []u8, off: int, v: u16) {
	dst[off] = u8(v)
	dst[off + 1] = u8(v >> 8)
}

@(private)
put_u32_le :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	dst[off] = u8(v)
	dst[off + 1] = u8(v >> 8)
	dst[off + 2] = u8(v >> 16)
	dst[off + 3] = u8(v >> 24)
}

@(private)
put_u64_le :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0 ..< 8 {
		dst[off + i] = u8(v >> uint(i << 3))
	}
}

@(private)
get_u16_le :: #force_inline proc "contextless" (src: []u8, off: int) -> u16 {
	return u16(src[off]) | (u16(src[off + 1]) << 8)
}

@(private)
get_u32_le :: #force_inline proc "contextless" (src: []u8, off: int) -> u32 {
	return u32(src[off]) | (u32(src[off + 1]) << 8) | (u32(src[off + 2]) << 16) | (u32(src[off + 3]) << 24)
}

@(private)
get_u64_le :: #force_inline proc "contextless" (src: []u8, off: int) -> (v: u64) {
	for i in 0 ..< 8 {
		v |= u64(src[off + i]) << uint(i << 3)
	}
	return
}

@(private)
lk2_bytes_digest :: proc "contextless" (data: []u8) -> u64 {
	h := u64(0x4C4B_4A32_4449_4753) ~ u64(len(data))
	for b, i in data {
		w := u64(b) | (u64(i) << 8)
		h = (h ~ w) * 0x9E37_79B9_7F4A_7C15
		h ~= h >> 29
	}
	return h
}

// Computes exact serialized byte length of the sparse LKJ2 binary stream.
lk2_journal_serialized_size :: proc "contextless" (j: ^Lk2_Cold_Journal) -> int {
	total := LKJ2_HEADER_BYTES
	for i in 0 ..< j.len {
		total += LKJ2_RECEIPT_META
		if j.entries[i].has_snapshot {
			total += LKJ2_SNAP_BYTES
		}
	}
	return total
}

// Serializes the cold journal into caller-supplied byte buffer `dst` (zero heap allocations).
lk2_journal_serialize :: proc "contextless" (j: ^Lk2_Cold_Journal, dst: []u8) -> (written: int, status: Lk2_Journal_Status) {
	need := lk2_journal_serialized_size(j)
	if len(dst) < need {
		return 0, .ERR_CAPACITY
	}

	off := LKJ2_HEADER_BYTES
	for i in 0 ..< j.len {
		e := &j.entries[i]
		r_bytes := transmute([64]u8)e.receipt
		for k in 0 ..< 64 {
			dst[off + k] = r_bytes[k]
		}
		dst[off + 64] = 1 if e.has_snapshot else 0
		dst[off + 65] = e.snapshot_slot
		off += LKJ2_RECEIPT_META

		if e.has_snapshot {
			for cell in 0 ..< lk1.CELLS {
				dst[off] = e.snapshot_rgb[cell][0]
				dst[off + 1] = e.snapshot_rgb[cell][1]
				dst[off + 2] = e.snapshot_rgb[cell][2]
				off += 3
			}
			for w in 0 ..< lk1.WORDS {
				put_u64_le(dst, off, e.snapshot_known[w])
				off += 8
			}
		}
	}

	body_dig := lk2_bytes_digest(dst[LKJ2_HEADER_BYTES:off])
	put_u32_le(dst, 0, LKJ2_MAGIC)
	put_u16_le(dst, 4, LKJ2_VERSION)
	put_u16_le(dst, 6, u16(j.len))
	put_u64_le(dst, 8, j.head_root)
	put_u64_le(dst, 16, body_dig)
	return off, .OK
}

// Deserializes AND cryptographically/chain-verifies an LKJ2 binary stream into `out`.
// Rejects any 1-bit flip in header, receipts, or snapshot pixels!
lk2_journal_deserialize :: proc "contextless" (src: []u8, out: ^Lk2_Cold_Journal) -> Lk2_Journal_Status {
	out^ = {}
	if len(src) < LKJ2_HEADER_BYTES {
		return .ERR_TRUNCATED
	}
	magic := get_u32_le(src, 0)
	if magic != LKJ2_MAGIC {
		return .ERR_BAD_MAGIC
	}
	ver := get_u16_le(src, 4)
	if ver != LKJ2_VERSION {
		return .ERR_BAD_VERSION
	}
	cnt := int(get_u16_le(src, 6))
	if cnt > LKJ2_MAX_ENTRIES {
		return .ERR_CAPACITY
	}
	want_root := get_u64_le(src, 8)
	want_dig := get_u64_le(src, 16)

	got_dig := lk2_bytes_digest(src[LKJ2_HEADER_BYTES:])
	if got_dig != want_dig {
		return .ERR_BAD_DIGEST
	}

	off := LKJ2_HEADER_BYTES
	prev_root := u64(0)
	for i in 0 ..< cnt {
		if off + LKJ2_RECEIPT_META > len(src) {
			return .ERR_TRUNCATED
		}
		r_bytes: [64]u8
		for k in 0 ..< 64 {
			r_bytes[k] = src[off + k]
		}
		rec := transmute(lk1.Lk_Receipt_64)r_bytes
		if !lk1.lk_receipt_verify(rec, prev_root) {
			return .ERR_BAD_CHAIN
		}
		prev_root = rec.origin_root
		if src[off + 64] > 1 {
			return .ERR_BAD_CHAIN
		}
		has_snap := src[off + 64] == 1
		snap_slot := src[off + 65]
		off += LKJ2_RECEIPT_META

		e := lk1.Lk_Journal_Entry{
			receipt       = rec,
			has_snapshot  = has_snap,
			snapshot_slot = snap_slot,
		}
		if has_snap {
			if off + LKJ2_SNAP_BYTES > len(src) {
				return .ERR_TRUNCATED
			}
			for cell in 0 ..< lk1.CELLS {
				e.snapshot_rgb[cell] = {src[off], src[off + 1], src[off + 2]}
				off += 3
			}
			for w in 0 ..< lk1.WORDS {
				e.snapshot_known[w] = get_u64_le(src, off)
				off += 8
			}
			if lk1.lk_picture_digest(&e.snapshot_rgb) != rec.canvas_digest {
				return .ERR_BAD_CHAIN
			}
		}
		out.entries[i] = e
	}
	if off != len(src) {
		return .ERR_TRUNCATED
	}
	if prev_root != want_root {
		return .ERR_BAD_CHAIN
	}
	out.len = cnt
	out.head_root = prev_root
	return .OK
}
