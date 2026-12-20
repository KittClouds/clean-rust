package bionic_quant

import "core:mem"
import ps "../../pharos-substrate/src"

FBTQ_MAGIC :: [8]u8{'F', 'B', 'T', 'Q', '0', '1', 0, 0}
WIRE_ALIGNMENT :: 64
#assert(WIRE_HEADER_BYTES % WIRE_ALIGNMENT == 0)
#assert(size_of(Slab_32) % WIRE_ALIGNMENT == 0)

wire_required_bytes :: proc(slab_count, row_count: int) -> int {
	if slab_count < 0 || row_count < 0 do return 0
	remaining := max(int) - WIRE_HEADER_BYTES
	if slab_count > remaining / size_of(Slab_32) do return 0
	remaining -= slab_count * size_of(Slab_32)
	if row_count > remaining / size_of(Exact_Locator) do return 0
	return WIRE_HEADER_BYTES + slab_count * size_of(Slab_32) + row_count * size_of(Exact_Locator)
}

wire_encode :: proc(index: Index_View, binding: Wire_Binding, output: []u8) -> (written: int, err: Wire_Error) {
	if u64(index.row_count) > u64(len(index.slabs)) * u64(SLAB_ROWS) do return 0, .Bad_Length
	if len(index.exact_locators) != int(index.row_count) do return 0, .Bad_Length
	if !wire_index_contents_valid(index.slabs, index.exact_locators, index.row_count) do return 0, .Bad_Length
	slab_bytes := len(index.slabs) * size_of(Slab_32)
	locator_bytes := len(index.exact_locators) * size_of(Exact_Locator)
	body_bytes := slab_bytes + locator_bytes
	if len(output) < WIRE_HEADER_BYTES + body_bytes do return 0, .Buffer_Too_Small
	if !mem.is_aligned(raw_data(output), WIRE_ALIGNMENT) do return 0, .Buffer_Not_Aligned
	body := output[WIRE_HEADER_BYTES:WIRE_HEADER_BYTES+body_bytes]
	if slab_bytes > 0 {
		mem.copy(raw_data(body), raw_data(index.slabs), slab_bytes)
	}
	if locator_bytes > 0 {
		mem.copy(raw_data(body[slab_bytes:]), raw_data(index.exact_locators), locator_bytes)
	}
	header := Wire_Header{
		magic = FBTQ_MAGIC,
		version = WIRE_VERSION,
		header_bytes = u32(WIRE_HEADER_BYTES),
		dimension = DIMENSION,
		slab_rows = SLAB_ROWS,
		row_count = u64(index.row_count),
		slab_count = u64(len(index.slabs)),
		body_bytes = u64(body_bytes),
		bc1_commit_id = binding.bc1_commit_id,
		vault_epoch = binding.vault_epoch,
		payload_blake3 = ps.blake3_hash(body),
		space_id = binding.space_id,
		config_sha256 = binding.config_sha256,
		generation = binding.generation,
	}
	mem.copy(raw_data(output), &header, WIRE_HEADER_BYTES)
	return WIRE_HEADER_BYTES + body_bytes, .None
}

wire_validate :: proc(data: []u8, expected: Wire_Binding) -> (header: Wire_Header, err: Wire_Error) {
	if len(data) < WIRE_HEADER_BYTES do return {}, .Bad_Length
	if !mem.is_aligned(raw_data(data), WIRE_ALIGNMENT) do return {}, .Buffer_Not_Aligned
	mem.copy(&header, raw_data(data), WIRE_HEADER_BYTES)
	if header.magic != FBTQ_MAGIC do return {}, .Bad_Magic
	if header.version != WIRE_VERSION || header.header_bytes != u32(WIRE_HEADER_BYTES) do return {}, .Bad_Version
	if header.dimension != DIMENSION || header.slab_rows != SLAB_ROWS do return {}, .Bad_Version
	if header.row_count > u64(max(u32)) do return {}, .Bad_Length
	if header.row_count > header.slab_count * SLAB_ROWS do return {}, .Bad_Length
	if header.slab_count > u64(max(int)) / u64(size_of(Slab_32)) ||
		header.row_count > u64(max(int)) / u64(size_of(Exact_Locator)) {
		return {}, .Bad_Length
	}
	want_body := header.slab_count * u64(size_of(Slab_32)) + header.row_count * u64(size_of(Exact_Locator))
	if header.body_bytes != want_body || header.body_bytes > u64(max(int)) do return {}, .Bad_Length
	if u64(len(data)) != u64(WIRE_HEADER_BYTES) + header.body_bytes do return {}, .Bad_Length
	if header.bc1_commit_id != expected.bc1_commit_id || header.vault_epoch != expected.vault_epoch ||
		header.space_id != expected.space_id || header.config_sha256 != expected.config_sha256 ||
		header.generation != expected.generation {
		return {}, .Binding_Mismatch
	}
	body := data[WIRE_HEADER_BYTES:]
	if ps.blake3_hash(body) != header.payload_blake3 do return {}, .Digest_Mismatch
	slab_bytes := int(header.slab_count) * size_of(Slab_32)
	slabs := ([^]Slab_32)(uintptr(raw_data(body)))[:int(header.slab_count)]
	locators := ([^]Exact_Locator)(uintptr(raw_data(body)) + uintptr(slab_bytes))[:int(header.row_count)]
	if !wire_index_contents_valid(slabs, locators, u32(header.row_count)) do return {}, .Bad_Length
	return header, .None
}

wire_index_contents_valid :: proc(slabs: []Slab_32, locators: []Exact_Locator, row_count: u32) -> bool {
	if len(locators) != int(row_count) || u64(row_count) > u64(len(slabs))*u64(SLAB_ROWS) do return false
	seen := make([]u8, (int(row_count)+7)/8)
	defer delete(seen)
	for &slab in slabs {
		count := int(slab.header.row_count)
		if count == 0 || count > SLAB_ROWS do return false
	valid_mask := max(u32)
	if count < SLAB_ROWS do valid_mask = (u32(1) << u32(count)) - 1
		if (slab.header.live_mask &~ valid_mask) != 0 do return false
		acl_or: u64
		for lane in 0..<count {
			if (slab.header.live_mask & (u32(1) << u32(lane))) == 0 do continue
			metadata := slab.metadata[lane]
			if metadata.row_id >= row_count || metadata.norm <= 0 || metadata.norm != metadata.norm || metadata.norm > 3.0e38 do return false
			seen_byte := int(metadata.row_id >> 3)
			seen_bit := u8(1) << u32(metadata.row_id & 7)
			if (seen[seen_byte] & seen_bit) != 0 do return false
			seen[seen_byte] |= seen_bit
			acl_or |= metadata.acl_mask
		}
		if (acl_or &~ slab.header.acl_mask_or) != 0 do return false
	}
	for locator in locators {
		if locator.revision_id <= 0 || locator.byte_length != EXACT_VECTOR_BYTES do return false
	}
	return true
}

// wire_open returns borrowed, zero-copy views into an immutable aligned FBTQ01
// buffer. The caller owns the byte buffer and must keep it alive for the whole
// lifetime of the returned Index_View. wire_validate checks the binding and
// payload digest before any typed views are formed.
wire_open :: proc(data: []u8, expected: Wire_Binding) -> (index: Index_View, err: Wire_Error) {
	header, validate_err := wire_validate(data, expected)
	if validate_err != .None do return {}, validate_err
	slab_count := int(header.slab_count)
	row_count := int(header.row_count)
	body_addr := uintptr(raw_data(data)) + uintptr(WIRE_HEADER_BYTES)
	slab_ptr := ([^]Slab_32)(body_addr)
	locator_addr := body_addr + uintptr(slab_count*size_of(Slab_32))
	locator_ptr := ([^]Exact_Locator)(locator_addr)
	return Index_View{
		slabs = slab_ptr[:slab_count],
		exact_locators = locator_ptr[:row_count],
		row_count = u32(row_count),
		space_id = header.space_id,
		generation = header.generation,
	}, .None
}
