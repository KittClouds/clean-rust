package paladin_cold

import "core:crypto/sha2"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:slice"
import paladin "../src"
import mn "../../mnemosyne-bc01/src"

// Keeps sealed receipts in the Mnemosyne cold format (read-only dependency): SHA-256 over every chunk and
// over the manifest. On top of that, loading replays the receipt chain, so a receipt that was changed, dropped
// or reordered before it was stored is refused as well.
//
// The format leaves 24 bytes near the end of the image unchecked. Both files follow from the receipts alone, so
// loading builds them again and compares every byte.

IMAGE_NAME    :: "gen_0000.cold_H.bin"
MANIFEST_NAME :: "MANIFEST.active"

@(private)
put :: proc(dst: []u8, v: u64) {
	for i in 0..<len(dst) { dst[i] = u8(v >> u32(i * 8)) }
}

@(private)
get :: proc(src: []u8) -> (v: u64) {
	for b, i in src { v |= u64(b) << u32(i * 8) }
	return v
}

@(private)
sha256 :: proc(data: []u8) -> (d: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, data)
	sha2.final(&ctx, d[:])
	return d
}

Files :: struct {
	image, manifest: []u8,
}

@(private)
files_destroy :: proc(f: Files) {
	delete(f.image)
	delete(f.manifest)
}

store :: proc(dir: string, receipts: []paladin.Paladin_Receipt_64) -> bool {
	if !os.exists(dir) && os.make_directory_all(dir) != nil { return false }
	f, ok := build(receipts)
	defer files_destroy(f)
	return ok &&
	       os.write_entire_file(fmt.tprintf("%s/%s", dir, IMAGE_NAME), f.image) == nil &&
	       os.write_entire_file(fmt.tprintf("%s/%s", dir, MANIFEST_NAME), f.manifest) == nil
}

@(private)
build :: proc(receipts: []paladin.Paladin_Receipt_64) -> (f: Files, ok: bool) {
	records := make([]mn.A006_V2_Record, len(receipts))
	defer delete(records)
	for r, i in receipts {
		raw := transmute([64]u8)r
		rec := &records[i]
		rec.seq, rec.kind = u64(i), mn.A006_V2_KIND_CURVATURE
		rec.stratum_id, rec.cluster_id = u16(i + 1), u16(i + 1)
		put(rec.body[0:2], 16) // sixteen 32-bit words follow, each in an 8-byte slot
		put(rec.body[8:16], 64)
		for w in 0..<16 { copy(rec.body[16 + w * 8:][:4], raw[w * 4:][:4]) }
		rec.body_len = 16 + 16 * 8
	}

	// The first image gives the chunk layout; the second carries the digest of that layout.
	zero: [32]u8
	draft := mn.a006_v2_build_cold_image(records, 1, 0, zero, zero, 4096, context.allocator)
	defer delete(draft.bytes)
	if draft.status != .Ok { return f, false }
	chunks := make([]mn.A007_Chunk_Meta, int(get(draft.bytes[24:28])))
	defer delete(chunks)
	summary := make([]u8, len(chunks) * mn.A007_MANIFEST_CHUNK_BYTES)
	defer delete(summary)
	pos, seen := mn.FILE_HEADER_BYTES + mn.ENVELOPE_BYTES, u64(0)
	for &ch, i in chunks {
		head := draft.bytes[pos:][:mn.CHUNK_HEADER_BYTES]
		ch.chunk_index, ch.first_seq, ch.offset = u32(i), seen, u64(pos)
		ch.record_count, ch.payload_len = u32(get(head[12:16])), u32(get(head[16:20]))
		copy(ch.digest[:], head[24:56])
		payload := draft.bytes[pos + mn.CHUNK_HEADER_BYTES:][:int(ch.payload_len)]
		for at := 0; at < len(payload); {
			rec, n, status := mn.a006_v2_decode_record(payload[at:])
			if status != .Ok || n <= 0 { return f, false }
			x := u32(rec.stratum_id) * 0x9e3779b1 ~ u32(rec.cluster_id) * 0x85ebca6b
			ch.cluster_bloom |= u64(1) << ((x ~ (x >> 16)) & 63)
			at += n
		}
		seen += u64(ch.record_count)
		pos += mn.CHUNK_HEADER_BYTES + int(ch.payload_len)
		row := summary[i * mn.A007_MANIFEST_CHUNK_BYTES:][:mn.A007_MANIFEST_CHUNK_BYTES]
		put(row[0:4], u64(ch.gen_index))
		put(row[4:8], u64(ch.chunk_index))
		put(row[8:16], ch.first_seq)
		put(row[16:20], u64(ch.record_count))
		put(row[20:24], u64(ch.payload_len))
		put(row[24:32], ch.cluster_bloom)
	}
	image := mn.a006_v2_build_cold_image(records, 1, 0, zero, sha256(summary), 4096, context.allocator)
	f.image = image.bytes
	if image.status != .Ok { return f, false }
	gens := [1]mn.A007_Gen_Meta{{
		gen_id = 1, record_count = u32(len(records)), chunk_count = u32(len(chunks)),
		file_bytes = u64(len(image.bytes)), _envelope_digest = image.envelope.envelope_digest,
	}}
	err: mn.A007_Paged_Error
	f.manifest, err = mn.a007_manifest_build(gens[:], chunks, u64(len(records)), context.allocator)
	return f, err == .None
}

@(private)
same_file :: proc(dir, name: string, want: []u8) -> bool {
	got, err := os.read_entire_file(fmt.tprintf("%s/%s", dir, name), context.allocator)
	defer delete(got)
	return err == nil && slice.equal(got, want)
}

// Reads every receipt back and replays the chain. Anything unexpected refuses the whole store.
load :: proc(dir: string, expected: int, allocator := context.allocator) -> (receipts: []paladin.Paladin_Receipt_64, ok: bool) {
	reader: mn.A007_Paged_Reader
	if mn.a007_paged_open(&reader, dir, 4) != .None { return nil, false }
	defer mn.a007_paged_close(&reader)
	list := make([dynamic]paladin.Paladin_Receipt_64, allocator)
	defer if !ok { delete(list) }
	root: u64 = 0
	for g in 0..<reader.gen_count {
		for c in 0..<reader.gens[g].chunk_count {
			payload, err := mn.a007_paged_read_chunk(&reader, g, c)
			if err != .None { return nil, false }
			for at := 0; at < len(payload); {
				rec, n, status := mn.a006_v2_decode_record(payload[at:])
				if status != .Ok || n <= 0 || rec.body_len != 16 + 16 * 8 || get(rec.body[8:16]) != 64 { return nil, false }
				raw: [64]u8
				for w in 0..<16 { copy(raw[w * 4:][:4], rec.body[16 + w * 8:][:4]) }
				r: paladin.Paladin_Receipt_64
				mem.copy(&r, &raw, 64)
				if !paladin.receipt_verify(r, u64(len(list) + 1), root) { return nil, false }
				root = r.origin_root
				append(&list, r)
				at += n
			}
		}
	}
	f, built := build(list[:])
	defer files_destroy(f)
	if len(list) != expected || !built || !same_file(dir, IMAGE_NAME, f.image) || !same_file(dir, MANIFEST_NAME, f.manifest) { return nil, false }
	return list[:], true
}
