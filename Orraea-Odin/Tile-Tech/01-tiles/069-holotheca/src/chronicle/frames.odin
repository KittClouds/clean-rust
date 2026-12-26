package holotheca_chronicle

import "base:runtime"
import "core:crypto/sha2"
import "core:mem"
import crystal "../crystal"

Alloc_Error :: runtime.Allocator_Error
Digest :: [32]u8

FORMAT :: u32(1)

@(private)
Sha :: sha2.Context_256

sha256 :: proc(parts: ..[]u8) -> (sum: Digest) {
	h: Sha
	sha2.init_256(&h)
	for p in parts { sha2.update(&h, p) }
	sha2.final(&h, sum[:])
	return
}

// ---- the journal: one header, then one frame for each commit
//
// file header, 96 bytes:  "HOLOJN01" format:u32 0:u32 base_revision:u64 0:u64 chain:32 digest:32 (SHA-256 of the 64 bytes before it)
// frame header, 96 bytes: "HOLOFR01" format:u32 operations:u32 revision:u64 issued:u32 0:u32 payload_len:u64 records:u64 triples:u64
//                         check:u64 (first 8 bytes of SHA-256 of the 56 bytes before it) digest:32
// frame digest = SHA-256(digest of the frame before, or the header's chain; the 64 bytes before the digest; payload)

JOURNAL_MAGIC :: "HOLOJN01"
FRAME_MAGIC :: "HOLOFR01"
JOURNAL_HEADER :: 96
FRAME_HEADER :: 96

GENESIS :: "HOLOTHECA L00 empty database"

Frame :: struct {
	revision:         u64,
	operations:       u32,
	issued:           u32,
	records, triples: u64,
	payload:          []u8,
	digest:           Digest,
}

Tail :: enum u8 {
	None,    // the bytes end exactly after a frame
	Frame,   // one more good frame
	Torn,    // the file stops inside a frame: a commit that never finished
	Damaged, // the bytes are there, but wrong
}

journal_header :: proc(base: u64, chain: Digest) -> (h: [JOURNAL_HEADER]u8) {
	copy(h[:], JOURNAL_MAGIC)
	crystal.put32(h[:], 8, FORMAT)
	crystal.put64(h[:], 16, base)
	c := chain
	copy(h[32:], c[:])
	d := sha256(h[:64])
	copy(h[64:], d[:])
	return
}

journal_open_bytes :: proc(data: []u8) -> (base: u64, chain: Digest, status: Status) {
	if len(data) < JOURNAL_HEADER { return 0, {}, .Damaged_Journal }
	d := sha256(data[:64])
	if string(data[:8]) != JOURNAL_MAGIC || mem.compare(d[:], data[64:96]) != 0 { return 0, {}, .Damaged_Journal }
	if crystal.get32(data, 8) != FORMAT { return 0, {}, .Unsupported_Format }
	if crystal.get32(data, 12) != 0 || crystal.get64(data, 24) != 0 { return 0, {}, .Damaged_Journal }
	copy(chain[:], data[32:64])
	return crystal.get64(data, 16), chain, .Ok
}

frame_header :: proc(f: ^Frame, before: Digest) -> (h: [FRAME_HEADER]u8) {
	copy(h[:], FRAME_MAGIC)
	crystal.put32(h[:], 8, FORMAT)
	crystal.put32(h[:], 12, f.operations)
	crystal.put64(h[:], 16, f.revision)
	crystal.put32(h[:], 24, f.issued)
	crystal.put64(h[:], 32, u64(len(f.payload)))
	crystal.put64(h[:], 40, f.records)
	crystal.put64(h[:], 48, f.triples)
	d := sha256(h[:56])
	copy(h[56:64], d[:8])
	b := before
	f.digest = sha256(b[:], h[:64], f.payload)
	copy(h[64:], f.digest[:])
	return
}

// Reads the frame at the front of data. An interrupted append leaves the beginning of a good frame, so its header, if it is
// all there, is right. Anything else is damage, and damage is never taken for an interrupted append.
frame_read :: proc(data: []u8, before: Digest) -> (f: Frame, size: int, tail: Tail) {
	if len(data) == 0 { return {}, 0, .None }
	magic := FRAME_MAGIC
	n := min(len(data), len(magic))
	if string(data[:n]) != magic[:n] { return {}, 0, .Damaged }
	if len(data) < FRAME_HEADER { return {}, 0, len(data) >= 64 && !header_ok(data) ? .Damaged : .Torn }
	if !header_ok(data) { return {}, 0, .Damaged }
	payload := crystal.get64(data, 32)
	if payload > u64(len(data) - FRAME_HEADER) { return {}, 0, .Torn }
	f = {
		revision = crystal.get64(data, 16), operations = crystal.get32(data, 12), issued = crystal.get32(data, 24),
		records = crystal.get64(data, 40), triples = crystal.get64(data, 48), payload = data[FRAME_HEADER:][:payload],
	}
	b := before
	f.digest = sha256(b[:], data[:64], f.payload)
	if mem.compare(f.digest[:], data[64:96]) != 0 { return {}, 0, .Damaged }
	return f, FRAME_HEADER + int(payload), .Frame
}

@(private)
header_ok :: proc(data: []u8) -> bool {
	d := sha256(data[:56])
	return mem.compare(d[:8], data[56:64]) == 0 && crystal.get32(data, 8) == FORMAT && crystal.get32(data, 28) == 0
}

// ---- the snapshot, in Cold-H framing (the byte layout of MNEMOSYNE BC-01)
//
// file header, 144 bytes: magic, format:u32, chunk_cap:u32, 0:u32, records:u32, chunks:u32, flags:u32 = 0, index_offset:u64, total_bytes:u64,
//                         chunk_root:32, seal_digest:32, header_digest:32 (SHA-256 of all 144 bytes with this field zero)
// seal, 160 bytes:        "HOLOSEAL" format:u32 issued:u32 revision:u64 records:u64 triples:u64 body_len:u64 state_digest:32 chain:32 0:48
//                         It stands where Cold-H keeps its generation envelope.
// each chunk:             64-byte header (magic, chunk:u32, 0:u32, payload_len:u32, 0:u32, digest:32, 0:8), then up to 64 KiB of the canonical state
//                         chunk digest = SHA-256(the first 24 header bytes, payload)
// index at the end:       64-byte header (magic, chunks:u32, table_len:u32, chunk_root:32, 0:16), then every chunk digest
//                         chunk_root = SHA-256(the table)

SNAPSHOT_MAGIC :: "HOLOH001"
SEAL_MAGIC :: "HOLOSEAL"
CHUNK_MAGIC :: "HOLOCH01"
INDEX_MAGIC :: "HOLOIX01"
FILE_HEADER :: 144
SEAL :: 160
CHUNK_HEADER :: 64
INDEX_HEADER :: 64
CHUNK_CAP :: 1 << 16
CHUNK_SHIFT :: 16

Seal :: struct {
	revision:         u64,
	issued:           u32,
	records, triples: u64,
	body_len:         u64,
	state:            Digest,
	chain:            Digest, // digest of the last journal frame this snapshot covers
}

@(private)
Snapshot_Writer :: struct {
	file:    File,
	ok:      bool,
	body:    Sha,
	table:   [dynamic]u8,
	written: u64,
	used:    int,
	chunk:   [CHUNK_HEADER + CHUNK_CAP]u8,
}

@(private)
chunk_flush :: proc(w: ^Snapshot_Writer) {
	if w.used == 0 || !w.ok { return }
	h := w.chunk[:CHUNK_HEADER]
	mem.zero_slice(h)
	copy(h, CHUNK_MAGIC)
	crystal.put32(h, 8, u32(len(w.table) >> 5))
	crystal.put32(h, 16, u32(w.used))
	d := sha256(h[:24], w.chunk[CHUNK_HEADER:][:w.used])
	copy(h[24:], d[:])
	_, err := append(&w.table, ..d[:])
	w.ok = err == nil && file_write(w.file, w.chunk[:CHUNK_HEADER + w.used])
	w.written += u64(CHUNK_HEADER + w.used)
	w.used = 0
}

snapshot_write :: proc(file: File, s: ^crystal.Store, st: ^crystal.State, chain: Digest) -> (seal: Seal, ok: bool) {
	w, err := new(Snapshot_Writer)
	if err != nil { return }
	defer free(w)
	defer delete(w.table)
	w.file, w.ok = file, true
	sha2.init_256(&w.body)
	head: [FILE_HEADER + SEAL]u8
	file_write(file, head[:]) or_return // filled in at the end; until then the file cannot be mistaken for a snapshot
	crystal.canonical_write(s, st, proc(user: rawptr, bytes: []u8) -> bool {
		w := (^Snapshot_Writer)(user)
		sha2.update(&w.body, bytes)
		rest := bytes
		for len(rest) > 0 {
			n := copy(w.chunk[CHUNK_HEADER + w.used:], rest)
			w.used += n
			rest = rest[n:]
			if w.used == CHUNK_CAP { chunk_flush(w) }
		}
		return w.ok
	}, w)
	chunk_flush(w)
	if !w.ok { return }
	seal = {revision = st.revision, issued = st.issued, records = st.records, triples = st.triples, body_len = crystal.canonical_size(st), chain = chain}
	sha2.final(&w.body, seal.state[:])

	index: [INDEX_HEADER]u8
	copy(index[:], INDEX_MAGIC)
	crystal.put32(index[:], 8, u32(len(w.table) >> 5))
	crystal.put32(index[:], 12, u32(len(w.table)))
	root := sha256(w.table[:])
	copy(index[16:], root[:])
	if !file_write(file, index[:]) || !file_write(file, w.table[:]) { return }

	e := head[FILE_HEADER:]
	copy(e, SEAL_MAGIC)
	crystal.put32(e, 8, FORMAT)
	crystal.put32(e, 12, seal.issued)
	crystal.put64(e, 16, seal.revision)
	crystal.put64(e, 24, seal.records)
	crystal.put64(e, 32, seal.triples)
	crystal.put64(e, 40, seal.body_len)
	copy(e[48:], seal.state[:])
	copy(e[80:], seal.chain[:])
	copy(head[:], SNAPSHOT_MAGIC)
	crystal.put32(head[:], 8, FORMAT)
	crystal.put32(head[:], 12, CHUNK_CAP)
	crystal.put32(head[:], 20, u32(seal.records))
	crystal.put32(head[:], 24, u32(len(w.table) >> 5))
	crystal.put64(head[:], 32, FILE_HEADER + SEAL + w.written)
	crystal.put64(head[:], 40, FILE_HEADER + SEAL + w.written + INDEX_HEADER + u64(len(w.table)))
	copy(head[48:], root[:])
	d := sha256(e)
	copy(head[80:], d[:])
	d = sha256(head[:FILE_HEADER])
	copy(head[112:], d[:])
	return seal, file_seek(file, 0) && file_write(file, head[:])
}

@(private)
zero :: proc(b: []u8) -> bool { return mem.check_zero(b) }

// Checks every byte of a snapshot. With a body given, also joins the chunks there; it must hold seal.body_len bytes.
snapshot_check :: proc(data: []u8) -> (seal: Seal, status: Status) {
	if len(data) < FILE_HEADER + SEAL + INDEX_HEADER { return {}, .Damaged_Snapshot }
	head: [FILE_HEADER]u8
	copy(head[:], data)
	mem.zero_slice(head[112:])
	d := sha256(head[:])
	if string(data[:8]) != SNAPSHOT_MAGIC || mem.compare(d[:], data[112:144]) != 0 { return {}, .Damaged_Snapshot }
	if crystal.get32(data, 8) != FORMAT { return {}, .Unsupported_Format }
	e := data[FILE_HEADER:][:SEAL]
	d = sha256(e)
	if string(e[:8]) != SEAL_MAGIC || mem.compare(d[:], data[80:112]) != 0 { return {}, .Damaged_Snapshot }
	if crystal.get32(e, 8) != FORMAT { return {}, .Unsupported_Format }
	seal = {
		revision = crystal.get64(e, 16), issued = crystal.get32(e, 12), records = crystal.get64(e, 24), triples = crystal.get64(e, 32), body_len = crystal.get64(e, 40),
	}
	copy(seal.state[:], e[48:80])
	copy(seal.chain[:], e[80:112])
	chunks, index_at := u64(crystal.get32(data, 24)), crystal.get64(data, 32)
	body_at := u64(FILE_HEADER + SEAL)
	bad := crystal.get32(data, 12) != CHUNK_CAP || crystal.get32(data, 16) != 0 || crystal.get32(data, 28) != 0 || u64(crystal.get32(data, 20)) != seal.records || !zero(e[112:])
	bad |= seal.body_len > u64(len(data)) || chunks != (seal.body_len + CHUNK_CAP - 1) >> CHUNK_SHIFT || index_at != body_at + chunks * CHUNK_HEADER + seal.body_len
	bad |= crystal.get64(data, 40) != u64(len(data)) || u64(len(data)) != index_at + INDEX_HEADER + chunks << 5
	if bad { return {}, .Damaged_Snapshot }
	index := data[index_at:][:INDEX_HEADER]
	table := data[index_at + INDEX_HEADER:]
	root := sha256(table)
	if string(index[:8]) != INDEX_MAGIC || u64(crystal.get32(index, 8)) != chunks || int(crystal.get32(index, 12)) != len(table) || !zero(index[48:]) ||
	   mem.compare(root[:], index[16:48]) != 0 || mem.compare(root[:], data[48:80]) != 0 {
		return {}, .Damaged_Snapshot
	}
	body: Sha
	sha2.init_256(&body)
	for i in 0 ..< chunks {
		h, payload := chunk(data, seal.body_len, i)
		sum := sha256(h[:24], payload)
		if string(h[:8]) != CHUNK_MAGIC || crystal.get32(h, 8) != u32(i) || crystal.get32(h, 12) != 0 || int(crystal.get32(h, 16)) != len(payload) || !zero(h[20:24]) || !zero(h[56:]) ||
		   mem.compare(sum[:], h[24:56]) != 0 || mem.compare(sum[:], table[i << 5:][:32]) != 0 {
			return {}, .Damaged_Snapshot
		}
		sha2.update(&body, payload)
	}
	sha2.final(&body, d[:])
	return seal, d == seal.state ? .Ok : .Damaged_Snapshot
}

@(private)
chunk :: proc(data: []u8, body_len, i: u64) -> (header, payload: []u8) {
	at := FILE_HEADER + SEAL + i * (CHUNK_HEADER + CHUNK_CAP)
	return data[at:][:CHUNK_HEADER], data[at + CHUNK_HEADER:][:min(CHUNK_CAP, body_len - i << CHUNK_SHIFT)]
}

// Closes the gaps between the chunks of a checked snapshot, inside data itself, and returns the canonical state.
@(private)
snapshot_body :: proc(data: []u8, seal: Seal) -> []u8 {
	to := 0
	for i := u64(0); i << CHUNK_SHIFT < seal.body_len; i += 1 {
		_, payload := chunk(data, seal.body_len, i)
		copy(data[to:], payload) // copy allows overlap, and `to` is always behind the source
		to += len(payload)
	}
	return data[:to]
}
