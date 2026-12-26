package prismatic_cold

import "core:crypto/sha2"
import "core:fmt"
import "core:os"
import "core:slice"
import mn "../../mnemosyne-bc01/src"

// Puts a state image into the Mnemosyne cold format (read-only dependency): SHA-256 over every chunk and over
// the manifest. The format leaves 24 padding bytes unchecked, so loading rebuilds both files from the payload
// and compares every byte. Follows paladin/cold/cold.odin and symphonia/cold/cold.odin.

IMAGE_NAME    :: "gen_0000.cold_H.bin"
MANIFEST_NAME :: "MANIFEST.active"
PIECE         :: 64 // state bytes per record: sixteen 32-bit words, each in an 8-byte slot

@(private)
put :: proc(dst: []u8, v: u64) { for i in 0..<len(dst) { dst[i] = u8(v >> uint(i * 8)) } }

@(private)
get :: proc(src: []u8) -> (v: u64) { for b, i in src { v |= u64(b) << uint(i * 8) }; return v }

@(private)
sha256 :: proc(data: []u8) -> (d: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, data)
	sha2.final(&ctx, d[:])
	return d
}

@(private)
build :: proc(state: []u8) -> (image, manifest: []u8, ok: bool) {
	records := make([]mn.A006_V2_Record, (len(state) + PIECE - 1) / PIECE)
	defer delete(records)
	for &rec, i in records {
		part := state[i * PIECE:min(len(state), (i + 1) * PIECE)]
		rec.seq, rec.kind = u64(i), mn.A006_V2_KIND_CURVATURE
		rec.stratum_id, rec.cluster_id = 1, u16(i + 1)
		put(rec.body[0:2], 16)
		put(rec.body[8:16], u64(len(part)))
		for b, k in part { rec.body[16 + (k >> 2) * 8 + k & 3] = b }
		rec.body_len = 16 + 16 * 8
	}
	zero: [32]u8
	draft := mn.a006_v2_build_cold_image(records, 1, 0, zero, zero, 4096, context.allocator)
	defer delete(draft.bytes)
	if draft.status != .Ok { return }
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
			if status != .Ok || n <= 0 { return }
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
	full := mn.a006_v2_build_cold_image(records, 1, 0, zero, sha256(summary), 4096, context.allocator)
	image = full.bytes
	if full.status != .Ok { return }
	gens := [1]mn.A007_Gen_Meta{{gen_id = 1, record_count = u32(len(records)), chunk_count = u32(len(chunks)), file_bytes = u64(len(image)), _envelope_digest = full.envelope.envelope_digest}}
	err: mn.A007_Paged_Error
	manifest, err = mn.a007_manifest_build(gens[:], chunks, u64(len(records)), context.allocator)
	return image, manifest, err == .None
}

// Both files go to temporary names first and are renamed only when complete.
store :: proc(dir: string, state: []u8) -> bool {
	if !os.exists(dir) && os.make_directory_all(dir) != nil { return false }
	image, manifest, ok := build(state)
	defer { delete(image); delete(manifest) }
	if !ok { return false }
	a, b := fmt.tprintf("%s/%s", dir, IMAGE_NAME), fmt.tprintf("%s/%s", dir, MANIFEST_NAME)
	ta, tb := fmt.tprintf("%s.tmp", a), fmt.tprintf("%s.tmp", b)
	return os.write_entire_file(ta, image) == nil && os.write_entire_file(tb, manifest) == nil && os.rename(ta, a) == nil && os.rename(tb, b) == nil
}

@(private)
same_file :: proc(path: string, want: []u8) -> bool {
	got, err := os.read_entire_file(path, context.allocator)
	defer delete(got)
	return err == nil && slice.equal(got, want)
}

load :: proc(dir: string, want_bytes: int) -> (state: []u8, ok: bool) {
	reader: mn.A007_Paged_Reader
	if mn.a007_paged_open(&reader, dir, 4) != .None { return nil, false }
	closed := false
	defer if !closed { mn.a007_paged_close(&reader) }
	out := make([dynamic]u8, 0, want_bytes)
	defer if !ok { delete(out) }
	for g in 0..<reader.gen_count { for c in 0..<reader.gens[g].chunk_count {
		payload, err := mn.a007_paged_read_chunk(&reader, g, c)
		if err != .None { return nil, false }
		for at := 0; at < len(payload); {
			rec, n, status := mn.a006_v2_decode_record(payload[at:])
			size := int(get(rec.body[8:16]))
			if status != .Ok || n <= 0 || rec.body_len != 16 + 16 * 8 || size > PIECE || len(out) + size > want_bytes { return nil, false }
			for k in 0..<size { append(&out, rec.body[16 + (k >> 2) * 8 + k & 3]) }
			at += n
		}
	}}
	mn.a007_paged_close(&reader)
	closed = true
	if len(out) != want_bytes { return nil, false }
	image, manifest, built := build(out[:])
	defer { delete(image); delete(manifest) }
	if !built || !same_file(fmt.tprintf("%s/%s", dir, IMAGE_NAME), image) || !same_file(fmt.tprintf("%s/%s", dir, MANIFEST_NAME), manifest) { return nil, false }
	return out[:], true
}

read :: proc(path: string) -> []u8 { d, err := os.read_entire_file(path, context.allocator); return d if err == nil else nil }
write :: proc(path: string, data: []u8) -> bool { return os.write_entire_file(path, data) == nil }
