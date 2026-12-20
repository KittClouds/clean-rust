package bionic_quant

DIMENSION      :: 768
BLOCK_DIM      :: 256
BLOCK_COUNT    :: 3
CODE_COUNT     :: 16
PACKED_BYTES   :: DIMENSION / 2
SIGN_PLANE_BYTES :: DIMENSION / 8
SLAB_ROWS        :: 32
TOP_CANDIDATES   :: 64
RERANK_RESULTS   :: 10
BQ1_SHORTLIST    :: 512

Space_ID :: [32]u8

Hadamard_Plan :: struct {
	space_id:  Space_ID,
	sign_bits: [BLOCK_COUNT][BLOCK_DIM/8]u8,
	signs:     [DIMENSION]f32,
}

Quantized_Vector :: struct {
	codes: [PACKED_BYTES]u8,
	norm:  f32,
}

Row_Metadata :: struct {
	symbol_id: u64,
	acl_mask:  u64,
	row_id:    u32,
	norm:      f32,
}

Slab_Header :: struct #align(64) {
	acl_mask_or:  u64,
	file_id:      u32,
	live_mask:    u32,
	row_count:    u16,
	flags:        u16,
	reserved_0:   u32,
	generation:   u64,
	reserved:     [32]u8,
}
#assert(size_of(Slab_Header) == 64)

// Codes are transposed by dimension pair: codes[pair * 32 + lane] packs two
// adjacent 4-bit centroid IDs for one candidate. The hot payload is contiguous.
Slab_32 :: struct #align(64) {
	header:   Slab_Header,
	metadata: [SLAB_ROWS]Row_Metadata,
	codes:    [PACKED_BYTES * SLAB_ROWS]u8,
}
#assert(size_of(Row_Metadata) == 24)
#assert(size_of(Slab_32) == 13_120)

Candidate :: struct {
	row_id:    u32,
	score:     i32,
	symbol_id: u64,
	norm:      f32,
}

Search_Result :: struct {
	row_id:    u32,
	symbol_id: u64,
	score:     f32,
}

Search_Scratch :: struct #align(64) {
	query:           [DIMENSION]f32,
	query_lut:       [DIMENSION / 2][2][32]u8,
	accumulators:    [SLAB_ROWS]i32,
	heap:            [TOP_CANDIDATES]Candidate,
	heap_len:        int,
	results:         [RERANK_RESULTS]Search_Result,
	result_len:      int,
	cached_plan:     Hadamard_Plan,
	has_cached_plan: bool,
	query_sign_bits: [SIGN_PLANE_BYTES]u8,
}

Index_View :: struct {
	slabs:          []Slab_32,
	sign_planes:    []Sign_Plane_32,
	exact_rows:     []f32,
	exact_norms:    []f32,
	symbol_ids:     []u64,
	exact_locators: []Exact_Locator,
	row_count:      u32,
	space_id:       Space_ID,
	generation:     [32]u8,
}

Exact_Locator :: struct {
	revision_id: i64,
	pack_id:     u32,
	storage_kind: u8,
	digest_alg:  u8,
	reserved:    u16,
	pack_offset: u64,
	byte_length: u64,
	digest:      [32]u8,
	blake3_root: [32]u8,
}
#assert(size_of(Exact_Locator) == 96)

Search_Options :: struct {
	query_acl:     u64,
	result_k:      int,
	bq1_shortlist: int,
}

Search_Stats :: struct {
	slabs_seen:      u32,
	slabs_acl_skipped: u32,
	rows_scored:     u64,
	rows_acl_skipped: u64,
	candidates_kept: u32,
}

Search_Error :: enum u8 {
	None,
	Invalid_Query,
	Incomplete_Exact_Map,
	Exact_Read_Failed,
	Invalid_Vector_Norm,
}

Sign_Plane_32 :: struct #align(64) {
	// Optional BQ1 plane; 96 bytes per candidate, stored independently of TQ4.
	bits: [SLAB_ROWS][SIGN_PLANE_BYTES]u8,
}

Compact_Error :: enum u8 {
	None,
	Output_Too_Small,
	Mixed_File_Partitions,
}

Wire_Binding :: struct {
	bc1_commit_id: i64,
	vault_epoch:   i64,
	space_id:      Space_ID,
	config_sha256: [32]u8,
	generation:    [32]u8,
}

Wire_Header :: struct #packed {
	magic:          [8]u8,
	version:        u32,
	header_bytes:   u32,
	dimension:      u32,
	slab_rows:      u32,
	row_count:      u64,
	slab_count:     u64,
	body_bytes:     u64,
	bc1_commit_id:  i64,
	vault_epoch:    i64,
	payload_blake3: [32]u8,
	space_id:       Space_ID,
	config_sha256:  [32]u8,
	generation:     [32]u8,
}
#assert(size_of(Wire_Header) == 192)

WIRE_VERSION      :: u32(1)
WIRE_HEADER_BYTES :: size_of(Wire_Header)

Wire_Error :: enum u8 {
	None,
	Buffer_Too_Small,
	Buffer_Not_Aligned,
	Bad_Magic,
	Bad_Version,
	Bad_Length,
	Digest_Mismatch,
	Binding_Mismatch,
}
