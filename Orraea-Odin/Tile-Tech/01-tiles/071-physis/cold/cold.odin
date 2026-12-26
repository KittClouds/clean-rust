package physis_cold

// ============================================================================
// PHYSIS a001 · Tamper-Evident Binary Persistence (Zero External Dependencies)
// Stores header (64 B) + N x Physis_Receipt_64 + SHA-256 digest (32 B).
// Replays bijective origin_root hash chain and verifies byte-exact integrity.
// Zero floats, zero `do`.
// ============================================================================

import "core:crypto/sha2"
import "core:mem"
import "core:os"
import ph "../src"

COLD_MAGIC :: u32(0x5048_4331) // "PHC1"

Cold_Header_64 :: struct #align(64) {
	magic:        u32,    // 0..4
	version:      u32,    // 4..8
	record_count: u32,    // 8..12
	reserved_u32: u32,    // 12..16
	seed_root:    u64,    // 16..24
	final_root:   u64,    // 24..32
	reserved:     [32]u8, // 32..64
}
#assert(size_of(Cold_Header_64) == 64 && align_of(Cold_Header_64) == 64)

cold_sha256 :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 { sha2.update(&ctx, data) }
	sha2.final(&ctx, out[:])
	return out
}

cold_write_snapshot :: proc(
	path: string,
	seed_root: u64,
	receipts: []ph.Physis_Receipt_64,
) -> (ok: bool, digest: [32]u8, total_bytes: int) {
	hdr_bytes := size_of(Cold_Header_64)
	rec_bytes := len(receipts) * size_of(ph.Physis_Receipt_64)
	body_bytes := hdr_bytes + rec_bytes
	total_bytes = body_bytes + 32

	buf := make([]u8, total_bytes)
	defer delete(buf)

	final_root := seed_root
	if len(receipts) > 0 {
		final_root = receipts[len(receipts) - 1].origin_root
	}
	hdr := Cold_Header_64{
		magic        = COLD_MAGIC,
		version      = 1,
		record_count = u32(len(receipts)),
		seed_root    = seed_root,
		final_root   = final_root,
	}
	mem.copy(&buf[0], &hdr, hdr_bytes)
	if rec_bytes > 0 {
		mem.copy(&buf[hdr_bytes], raw_data(receipts), rec_bytes)
	}
	digest = cold_sha256(buf[:body_bytes])
	copy(buf[body_bytes:], digest[:])

	if os.write_entire_file(path, buf) != nil {
		return false, digest, 0
	}
	return true, digest, total_bytes
}

Cold_Verify_Result :: struct {
	ok:           bool,
	record_count: u32,
	final_root:   u64,
	sha_ok:       bool,
	chain_ok:     bool,
	digest:       [32]u8,
}

cold_verify_snapshot :: proc(path: string, expected_seed: u64) -> (res: Cold_Verify_Result) {
	data, err := os.read_entire_file(path, context.allocator)
	if err != nil { return res }
	defer delete(data)

	hdr_bytes := size_of(Cold_Header_64)
	if len(data) < hdr_bytes + 32 { return res }

	body_bytes := len(data) - 32
	got_dig := cold_sha256(data[:body_bytes])
	res.digest = got_dig
	res.sha_ok = true
	for i in 0..<32 {
		if data[body_bytes + i] != got_dig[i] {
			res.sha_ok = false
			break
		}
	}
	if !res.sha_ok { return res }

	hdr: Cold_Header_64
	mem.copy(&hdr, &data[0], hdr_bytes)
	if hdr.magic != COLD_MAGIC || hdr.version != 1 || hdr.seed_root != expected_seed {
		return res
	}
	expected_rec_bytes := int(hdr.record_count) * size_of(ph.Physis_Receipt_64)
	if body_bytes != hdr_bytes + expected_rec_bytes { return res }

	// Replay the entire receipt hash chain deterministically
	ch := ph.ph_chain_init(hdr.seed_root)
	res.chain_ok = true
	for i in 0..<int(hdr.record_count) {
		rec: ph.Physis_Receipt_64
		mem.copy(&rec, &data[hdr_bytes + i * size_of(ph.Physis_Receipt_64)], size_of(ph.Physis_Receipt_64))
		if rec.magic != ph.PHYSIS_MAGIC { res.chain_ok = false; break }
		replayed := ph.ph_receipt_emit(
			&ch, rec.module, rec.status,
			rec.result_u64, rec.aux_u64,
			rec.norm_u_i64, rec.norm_v_i64,
			rec.sde_i32, rec.ops_u32, rec.flags,
		)
		if replayed != rec {
			res.chain_ok = false
			break
		}
	}
	res.record_count = hdr.record_count
	res.final_root = ch.root
	if hdr.final_root != ch.root { res.chain_ok = false }
	res.ok = res.sha_ok && res.chain_ok
	return res
}
