package bionic_quant

import "core:mem"
import kit "../../kitsune-vault/src"
import ps "../../pharos-substrate/src"

EXACT_VECTOR_MAGIC :: [8]u8{'B', 'Q', 'E', 'X', '0', '1', 0, 0}
EXACT_VECTOR_HEADER_BYTES :: 16
EXACT_VECTOR_BYTES :: EXACT_VECTOR_HEADER_BYTES + DIMENSION * size_of(f32)
EXACT_COMMIT_MAX_ROWS :: 256
VECTOR_KEY_PREFIX :: "bionic-quant/vector/"
PREPROC_VERSION :: "foundry-struct-chunk-v1"
#assert(EXACT_VECTOR_BYTES == 3_088)

Exact_Vector_Header :: struct #packed {
	magic:     [8]u8,
	dimension: u32,
	reserved:  u32,
}
#assert(size_of(Exact_Vector_Header) == EXACT_VECTOR_HEADER_BYTES)

Exact_Commit_Receipt :: struct {
	commit_id:   i64,
	vault_epoch: i64,
	revision_ids: []i64,
}

// This reproduces First Breath's existing BLAKE3 passport byte-for-byte:
// BLAKE3(text) || NUL || config || NUL || space || NUL || dim_le || NUL ||
// preprocessing-version || NUL || arm || NUL || role.
vector_cache_key :: proc(
	input_text: string,
	config_sha256: string,
	space_id_hex: string,
	dimension: u32,
	arm: string,
	role: string,
) -> [32]u8 {
	input_digest := ps.blake3_hash(transmute([]u8)input_text)
	dim_bytes := [4]u8{
		u8(dimension), u8(dimension >> 8), u8(dimension >> 16), u8(dimension >> 24),
	}
	joined_len := 32 + 1 + len(config_sha256) + 1 + len(space_id_hex) + 1 + 4 + 1 +
		len(PREPROC_VERSION) + 1 + len(arm) + 1 + len(role)
	joined := make([]u8, joined_len)
	defer delete(joined)
	pos := 0
	copy(joined[pos:pos+32], input_digest[:]); pos += 32
	joined[pos] = 0; pos += 1
	copy(joined[pos:pos+len(config_sha256)], transmute([]u8)config_sha256); pos += len(config_sha256)
	joined[pos] = 0; pos += 1
	copy(joined[pos:pos+len(space_id_hex)], transmute([]u8)space_id_hex); pos += len(space_id_hex)
	joined[pos] = 0; pos += 1
	copy(joined[pos:pos+4], dim_bytes[:]); pos += 4
	joined[pos] = 0; pos += 1
	preproc := string(PREPROC_VERSION)
	copy(joined[pos:pos+len(preproc)], transmute([]u8)preproc); pos += len(preproc)
	joined[pos] = 0; pos += 1
	copy(joined[pos:pos+len(arm)], transmute([]u8)arm); pos += len(arm)
	joined[pos] = 0; pos += 1
	copy(joined[pos:pos+len(role)], transmute([]u8)role)
	return ps.blake3_hash(joined)
}

exact_key_resource_name :: proc(key: [32]u8, output: []u8) -> bool {
	need := len(VECTOR_KEY_PREFIX) + 64
	if len(output) < need do return false
	prefix := string(VECTOR_KEY_PREFIX)
	copy(output[:len(prefix)], transmute([]u8)prefix)
	hexdigits := "0123456789abcdef"
	for i in 0..<32 {
		b := key[i]
		output[len(VECTOR_KEY_PREFIX)+i*2] = hexdigits[b >> 4]
		output[len(VECTOR_KEY_PREFIX)+i*2+1] = hexdigits[b & 0x0f]
	}
	return true
}

// Commits one bounded batch of exact f32 rows as independent BC0 raw frames.
// Caller-supplied keys must be First Breath vector_cache_key passports.
vault_commit_exact_batch :: proc(
	v: ^kit.Vault,
	keys: [][32]u8,
	vectors: []f32,
	operation_id: string,
) -> (receipt: Exact_Commit_Receipt, err: kit.Vault_Error) {
	if v == nil || len(keys) == 0 || len(keys) > EXACT_COMMIT_MAX_ROWS do return {}, .Invalid_Argument
	if len(vectors) != len(keys) * DIMENSION || len(operation_id) == 0 do return {}, .Invalid_Argument

	payloads := make([]u8, len(keys) * EXACT_VECTOR_BYTES)
	defer delete(payloads)
	key_texts := make([]u8, len(keys) * (len(VECTOR_KEY_PREFIX) + 64))
	defer delete(key_texts)
	inputs := make([]kit.Commit_Input, len(keys))
	defer delete(inputs)

	for row in 0..<len(keys) {
		payload_start := row * EXACT_VECTOR_BYTES
		payload := payloads[payload_start:payload_start+EXACT_VECTOR_BYTES]
		vector_start := row * DIMENSION
		if !exact_payload_encode(vectors[vector_start:vector_start+DIMENSION], payload) do return {}, .Invalid_Argument

		key_start := row * (len(VECTOR_KEY_PREFIX) + 64)
		key_text := key_texts[key_start:key_start+len(VECTOR_KEY_PREFIX)+64]
		if !exact_key_resource_name(keys[row], key_text) do return {}, .Invalid_Argument
		inputs[row] = kit.Commit_Input{
			resource_key = string(key_text),
			vault_id = "first-breath-tq",
			kind = "exact-f32-768",
			title = "First Breath exact embedding vector",
			bytes = payload,
			digest_alg = .Blake3,
			epistemic_state = "observed",
			authority_status = "proposed",
			review_kind = "none",
			notebook_type = "vector",
			metadata_json = "{\"schema\":\"BQEX01\",\"dimension\":768}",
			is_utf8_text = false,
		}
	}

	commit, commit_err := kit.vault_commit(v, inputs, nil, nil, "bionic-quant", operation_id, "exact f32 vector batch")
	if commit_err != .None do return {}, commit_err
	defer kit.commit_receipt_destroy(&commit)
	revisions := make([]i64, len(commit.revision_ids))
	copy(revisions, commit.revision_ids)
	return Exact_Commit_Receipt{
		commit_id = commit.commit_id,
		vault_epoch = commit.vault_epoch,
		revision_ids = revisions,
	}, .None
}

exact_commit_receipt_destroy :: proc(receipt: ^Exact_Commit_Receipt) {
	if receipt == nil do return
	delete(receipt.revision_ids)
	receipt^ = {}
}

// Resolve a bounded locator table at index-build time. The resulting records
// are serialized into FBTQ01 and used directly during query-time BC0 reads.
vault_build_exact_locator_table :: proc(
	v: ^kit.Vault,
	revision_ids: []i64,
	output: []Exact_Locator,
) -> (written: int, status: ps.Resolve_Status) {
	if v == nil || len(output) < len(revision_ids) do return 0, .Out_Of_Bounds
	for i in 0..<len(revision_ids) {
		payload_locator, byte_length, lookup_status := kit.vault_raw_locator_for_revision(v, revision_ids[i], .Require_Current)
		if lookup_status != .Ok do return i, lookup_status
		if byte_length != EXACT_VECTOR_BYTES do return i, .Digest_Mismatch
		output[i] = Exact_Locator{
			revision_id = revision_ids[i],
			pack_id = payload_locator.pack_id,
			storage_kind = u8(payload_locator.storage_kind),
			digest_alg = u8(payload_locator.digest_alg),
			pack_offset = payload_locator.pack_offset,
			byte_length = byte_length,
			digest = payload_locator.digest,
			blake3_root = payload_locator.blake3_root,
		}
	}
	return len(revision_ids), .Ok
}

vault_read_exact_locator_into :: proc(
	v: ^kit.Vault,
	locator: Exact_Locator,
	output: []f32,
	session: ^kit.Read_Session = nil,
) -> ps.Resolve_Status {
	if len(output) < DIMENSION do return .Out_Of_Bounds
	if locator.byte_length != EXACT_VECTOR_BYTES do return .Digest_Mismatch
	payload_locator := kit.Payload_Locator{
		digest_alg = kit.Digest_Alg(locator.digest_alg),
		digest = locator.digest,
		blake3_root = locator.blake3_root,
		byte_length = locator.byte_length,
		storage_kind = kit.Storage_Kind(locator.storage_kind),
		pack_id = locator.pack_id,
		pack_offset = locator.pack_offset,
	}
	payload: [EXACT_VECTOR_BYTES]u8
	read_bytes, status := kit.vault_read_raw_locator_into(v, payload_locator, locator.byte_length, payload[:], true, session)
	if status != .Ok do return status
	if read_bytes != EXACT_VECTOR_BYTES || !exact_payload_decode(payload[:], output) do return .Digest_Mismatch
	return .Ok
}

vault_read_exact_vector_into :: proc(
	v: ^kit.Vault,
	revision_id: i64,
	output: []f32,
	session: ^kit.Read_Session = nil,
) -> ps.Resolve_Status {
	if len(output) < DIMENSION do return .Out_Of_Bounds
	payload: [EXACT_VECTOR_BYTES]u8
	read_bytes, status := kit.vault_read_raw_frame_into(v, revision_id, payload[:], .Require_Current, true, session)
	if status != .Ok do return status
	if read_bytes != EXACT_VECTOR_BYTES do return .Digest_Mismatch
	if !exact_payload_decode(payload[:], output) do return .Digest_Mismatch
	return .Ok
}

exact_payload_encode :: proc(vector: []f32, output: []u8) -> bool {
	if len(vector) != DIMENSION || len(output) < EXACT_VECTOR_BYTES do return false
	header := Exact_Vector_Header{magic = EXACT_VECTOR_MAGIC, dimension = DIMENSION}
	mem.copy(raw_data(output), &header, EXACT_VECTOR_HEADER_BYTES)
	for dim in 0..<DIMENSION {
		bits := transmute(u32)vector[dim]
		byte_off := EXACT_VECTOR_HEADER_BYTES + dim*4
		output[byte_off+0] = u8(bits)
		output[byte_off+1] = u8(bits >> 8)
		output[byte_off+2] = u8(bits >> 16)
		output[byte_off+3] = u8(bits >> 24)
	}
	return true
}

exact_payload_decode :: proc(payload: []u8, output: []f32) -> bool {
	if len(payload) != EXACT_VECTOR_BYTES || len(output) < DIMENSION do return false
	header: Exact_Vector_Header
	mem.copy(&header, raw_data(payload), EXACT_VECTOR_HEADER_BYTES)
	if header.magic != EXACT_VECTOR_MAGIC || header.dimension != DIMENSION do return false
	for dim in 0..<DIMENSION {
		byte_off := EXACT_VECTOR_HEADER_BYTES + dim*4
		bits := u32(payload[byte_off+0]) | (u32(payload[byte_off+1]) << 8) |
			(u32(payload[byte_off+2]) << 16) | (u32(payload[byte_off+3]) << 24)
		output[dim] = transmute(f32)bits
	}
	return true
}
