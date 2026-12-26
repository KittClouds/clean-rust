// Tamper-evident binary snapshot persistence for bnd-law-a001.
// Stores sealed 64-byte Bnd_Law_Receipt_64 records + SHA-256 digest and replays the full chain.
// Zero floats, zero `do`.
package bnd_cold

import "core:crypto/sha2"
import "core:os"
import bl "../src"

SNAP_MAGIC :: u32(0x424C_5331) // "BLS1"
SNAP_VER   :: u32(1)
HDR_BYTES  :: 16 // [4B magic][4B ver][4B n_recs][4B reserved]
DIG_BYTES  :: 32

put_u32_le :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	dst[off] = u8(v)
	dst[off + 1] = u8(v >> 8)
	dst[off + 2] = u8(v >> 16)
	dst[off + 3] = u8(v >> 24)
}

get_u32_le :: #force_inline proc "contextless" (src: []u8, off: int) -> u32 {
	return u32(src[off]) | (u32(src[off + 1]) << 8) | (u32(src[off + 2]) << 16) | (u32(src[off + 3]) << 24)
}

encode_snapshot :: proc(recs: []bl.Bnd_Law_Receipt_64, allocator := context.allocator) -> []u8 {
	body_len := HDR_BYTES + len(recs) * 64
	buf := make([]u8, body_len + DIG_BYTES, allocator)
	put_u32_le(buf, 0, SNAP_MAGIC)
	put_u32_le(buf, 4, SNAP_VER)
	put_u32_le(buf, 8, u32(len(recs)))
	put_u32_le(buf, 12, 0)
	for ri in 0 ..< len(recs) {
		rb := transmute([64]u8)recs[ri]
		off := HDR_BYTES + ri * 64
		for i in 0 ..< 64 { buf[off + i] = rb[i] }
	}
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, buf[:body_len])
	sha2.final(&ctx, buf[body_len:])
	return buf
}

write_snapshot :: proc(path: string, recs: []bl.Bnd_Law_Receipt_64) -> bool {
	buf := encode_snapshot(recs)
	defer delete(buf)
	return os.write_entire_file(path, buf) == nil
}

verify_snapshot_bytes :: proc(data: []u8) -> (ok: bool, n_recs: int, final_root: u64) {
	if len(data) < HDR_BYTES + DIG_BYTES { return false, 0, 0 }
	magic := get_u32_le(data, 0)
	ver := get_u32_le(data, 4)
	nr := get_u32_le(data, 8)
	resv := get_u32_le(data, 12)
	if magic != SNAP_MAGIC || ver != SNAP_VER || resv != 0 { return false, 0, 0 }
	if nr == 0 || nr > 4096 { return false, 0, 0 }
	body_len := HDR_BYTES + int(nr) * 64
	if len(data) != body_len + DIG_BYTES { return false, 0, 0 }
	dig: [DIG_BYTES]u8
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, data[:body_len])
	sha2.final(&ctx, dig[:])
	for i in 0 ..< DIG_BYTES {
		if dig[i] != data[body_len + i] { return false, 0, 0 }
	}
	// Replay full receipt chain
	h := bl.CHAIN_SEED
	for ri in 0 ..< int(nr) {
		rb: [64]u8
		off := HDR_BYTES + ri * 64
		for i in 0 ..< 64 { rb[i] = data[off + i] }
		r := transmute(bl.Bnd_Law_Receipt_64)rb
		if r.magic != bl.BND_MAGIC || r.state_epoch != u64(ri + 1) { return false, 0, 0 }
		exp := bl.chain_root(h, &r)
		if r.origin_root != exp { return false, 0, 0 }
		h = exp
	}
	return true, int(nr), h
}

verify_snapshot_file :: proc(path: string) -> (ok: bool, n_recs: int, final_root: u64) {
	data, err := os.read_entire_file(path, context.allocator)
	if err != nil { return false, 0, 0 }
	defer delete(data)
	return verify_snapshot_bytes(data)
}

// Recompute SHA-256 tail (used by --tamper-sweep to test chain defense even if digest is forged!)
recompute_digest :: proc(data: []u8) {
	if len(data) < HDR_BYTES + DIG_BYTES { return }
	body_len := len(data) - DIG_BYTES
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, data[:body_len])
	sha2.final(&ctx, data[body_len:])
}
