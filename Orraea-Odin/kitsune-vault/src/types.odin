package kitsune_vault

import "core:sync"
import "core:sys/windows"
import ps "../../pharos-substrate/src"

// ── Binary Format Constants ──────────────────────────────────────────────────

KFRM_MAGIC :: [4]u8{'K', 'F', 'R', 'M'}
KRCP_MAGIC :: [4]u8{'K', 'R', 'C', 'P'}
KBAO_MAGIC :: [4]u8{'K', 'B', 'A', 'O'}
KSEAL_TAG  :: [8]u8{'K', 'P', 'A', 'K', 'S', 'E', 'A', 'L'}
DERIVED_MAGIC :: [4]u8{'K', 'D', 'R', 'V'}

FRAME_ALIGN         :: u64(64)
FRAME_HEADER_SIZE   :: u64(64)
BAO_LEAF_SIZE       :: u64(1024)
BAO_NODE_SIZE       :: u64(64)
BAO_FILE_HEADER_SIZE :: u64(16)
DEFAULT_CDC_THRESHOLD :: u64(64 * 1024)
DEFAULT_PACK_TARGET   :: u64(128 * 1024 * 1024)

// Frame flags
FRAME_FLAG_NONE        :: u32(0)
FRAME_FLAG_RECIPE      :: u32(1 << 0)
FRAME_FLAG_CHUNK       :: u32(1 << 1)
FRAME_FLAG_SHA256_AUTH :: u32(1 << 2)
FRAME_FLAG_SEAL_FOOTER :: u32(1 << 3)

// ── Core Enums & Error Codes ─────────────────────────────────────────────────

Digest_Alg :: enum u8 {
	Blake3 = 0,
	Sha256 = 1,
}

Storage_Kind :: enum u8 {
	Raw_Frame      = 0,
	FastCDC_Recipe = 1,
}

Sync_Mode :: enum u8 {
	Normal = 0,
	Full   = 1,
}

Vault_Error :: enum u8 {
	None = 0,
	Invalid_Argument,
	Io_Open_Failed,
	Io_Read_Failed,
	Io_Write_Failed,
	Io_Seek_Failed,
	Io_Truncate_Failed,
	Io_Flush_Failed,
	Io_Attr_Failed,
	Sqlite_Open_Failed,
	Sqlite_Exec_Failed,
	Sqlite_Step_Failed,
	Sqlite_Constraint_Failed,
	Corrupt_Frame_Magic,
	Corrupt_Frame_Padding,
	Corrupt_Seal_Footer,
	Corrupt_Recipe,
	Corrupt_Bao_Tree,
	Digest_Mismatch,
	Pack_Overflow,
	Crash_Injected,
	Not_Found,
}

// ── On-Disk Binary Headers (64-byte aligned, little-endian) ──────────────────

// Exact 64-byte .kpak frame header:
// [magic "KFRM" (4B) | flags (4B) | byte_len (8B) | blake3_32 (32B) | commit_seq (8B) | reserved (8B)]
Pack_Frame_Header :: struct #packed {
	magic:      [4]u8,
	flags:      u32,
	byte_len:   u64,
	blake3_32:  [32]u8,
	commit_seq: u64,
	reserved:   u64,
}
#assert(size_of(Pack_Frame_Header) == 64)

// 64-byte payload of a FRAME_FLAG_SEAL_FOOTER frame.
Pack_Seal_Payload :: struct #packed {
	seal_tag:          [8]u8,
	pack_id:           u32,
	frame_count:       u32,
	data_end_offset:   u64,
	commit_seq_max:    u64,
	cumulative_blake3: [32]u8,
}
#assert(size_of(Pack_Seal_Payload) == 64)

// 64-byte FastCDC recipe header inside a FRAME_FLAG_RECIPE frame.
Recipe_Header :: struct #packed {
	magic:          [4]u8,
	version:        u32,
	chunk_count:    u32,
	flags:          u32,
	total_byte_len: u64,
	blake3_root:    [32]u8,
	reserved:       u64,
}
#assert(size_of(Recipe_Header) == 64)

// 64-byte entry per FastCDC chunk inside a recipe frame.
Recipe_Chunk_Entry :: struct #packed {
	blake3_32:      [32]u8,
	logical_offset: u64,
	byte_len:       u32,
	pack_id:        u32,
	pack_offset:    u64,
	frame_length:   u64,
}
#assert(size_of(Recipe_Chunk_Entry) == 64)

// 16-byte header for each entry in authority/bao/bao-XXXXXX.kbao
Bao_Entry_Header :: struct #packed {
	magic:       [4]u8,
	flags:       u32,
	byte_length: u64,
}
#assert(size_of(Bao_Entry_Header) == 16)

// ── Derived Cache Header Binding (for pharos-graph.phgx / *.cxar / *.dfx) ─────

Derived_Cache_Kind :: enum u32 {
	Pharos_Graph_Phgx = 1,
	Chrysalis_Cxar    = 2,
	Dragonfly_Dfx     = 3,
	Bionic_Quant      = 4,
}

Derived_Cache_Header :: struct #packed {
	magic:          [4]u8,
	schema_version: u32,
	kind:           u32,
	reserved:       u32,
	bc1_commit_id:  i64,
	vault_epoch:    i64,
	payload_blake3: [32]u8,
}
#assert(size_of(Derived_Cache_Header) == 64)

Derived_Cache_Binding :: struct {
	bc1_commit_id: i64,
	vault_epoch:   i64,
}

// ── Configuration & Records ──────────────────────────────────────────────────

Vault_Config :: struct {
	store_root:          string,
	pack_target_bytes:   u64,       // Default 128 MiB; e.g. 1 MiB for seal rotation tests
	cdc_threshold_bytes: u64,       // Default 64 KiB
	sync_mode:           Sync_Mode, // .Normal or .Full
	read_only_sealed:    bool,      // Mark sealed .kpak read-only on Windows
}

DEFAULT_VAULT_CONFIG :: proc(store_root: string) -> Vault_Config {
	return Vault_Config{
		store_root          = store_root,
		pack_target_bytes   = DEFAULT_PACK_TARGET,
		cdc_threshold_bytes = DEFAULT_CDC_THRESHOLD,
		sync_mode           = .Full,
		read_only_sealed    = true,
	}
}

Payload_Locator :: struct {
	payload_id:   i64,
	digest_alg:   Digest_Alg,
	digest:       [32]u8,
	blake3_root:  [32]u8,
	byte_length:  u64,
	storage_kind: Storage_Kind,
	pack_id:      u32,
	pack_offset:  u64,
	frame_length: u64,
	bao_id:       u32,
	bao_offset:   u64,
}

Vault_State :: struct {
	active_pack_id:   u32,
	hwm_offset:       u64,
	vault_epoch:      i64,
	latest_commit_id: i64,
	active_bao_id:    u32,
	bao_hwm_offset:   u64,
	next_commit_seq:  u64,
}

Commit_Input :: struct {
	resource_key:     string,
	vault_id:         string,
	kind:             string,
	title:            string,
	bytes:            []u8,
	digest_alg:       Digest_Alg,
	acl_mask:         u64,
	temporal_start:   i64,
	temporal_end:     i64,
	valid_from_ns:    i64,
	valid_to_ns:      i64,
	epistemic_state:  string,
	authority_status: string,
	review_kind:      string,
	notebook_type:    string,
	metadata_json:    string,
	is_utf8_text:     bool,
}

Relation_Input :: struct {
	src_resource_key: string,
	dst_resource_key: string,
	relation_kind:    string,
	src_revision_id:  i64, // 0 = resolve latest/current in TX if needed
	dst_revision_id:  i64,
	weight:           f64,
	acl_mask:         u64,
	temporal_start:   i64,
	temporal_end:     i64,
	epistemic_state:  string,
	metadata_json:    string,
}

Dependency_Edge_Input :: struct {
	src_kind:      string,
	src_id:        string,
	dst_kind:      string,
	dst_id:        string,
	edge_kind:     string,
	metadata_json: string,
}

Commit_Receipt :: struct {
	commit_id:           i64,
	vault_epoch:         i64,
	commit_seq:          u64,
	resource_ids:        []i64,
	revision_ids:        []i64,
	payload_ids:         []i64,
	dedup_hits:          u32,
	chunk_dedup_hits:    u32,
	chunk_writes:        u32,
	bytes_logical:       u64,
	bytes_written_pack:  u64,
	bytes_written_bao:   u64,
	packs_sealed:        u32,
	active_pack_id:      u32,
	hwm_offset:          u64,
}

Scan_Frame_Info :: struct {
	offset:       u64,
	frame_length: u64,
	byte_len:     u64,
	flags:        u32,
	blake3_32:    [32]u8,
	commit_seq:   u64,
}

Scan_Report :: struct {
	pack_id:           u32,
	frames:            [dynamic]Scan_Frame_Info,
	sealed:            bool,
	data_end_offset:   u64,
	seal_commit_max:   u64,
	cumulative_blake3: [32]u8,
	err:               Vault_Error,
}

Pack_Reader_Handle :: struct {
	pack_id: u32,
	handle:  windows.HANDLE,
	sealed:  bool,
}

Read_Session :: struct {
	event: windows.HANDLE,
}

Vault :: struct {
	cfg:                        Vault_Config,
	root_dir:                   string,
	authority_dir:              string,
	packs_dir:                  string,
	bao_dir:                    string,
	derived_dir:                string,
	db_path:                    string,
	db:                         ^SQLite3_DB,
	state:                      Vault_State,

	// Active writable handles (BC0)
	active_pack_handle:         windows.HANDLE,
	active_pack_alloc_bytes:    u64,
	active_pack_frame_count:    u32,
	active_pack_cum_hash:       [32]u8,
	active_bao_handle:          windows.HANDLE,

	// Cached read-only OVERLAPPED handles by pack_id / bao_id
	pack_readers:               map[u32]Pack_Reader_Handle,
	bao_readers:                map[u32]windows.HANDLE,

	// Concurrency guard for metadata + BC0 append
	rw_lock:                    sync.RW_Mutex,
	reader_lock:                sync.Mutex,

	// Test hook for deterministic torn-write crash simulation after Step 2 flush before Step 3 TX commit
	inject_crash_before_commit: bool,
	recovery_truncated_pack_bytes: u64,
	recovery_truncated_bao_bytes:  u64,
}

// Re-export pharos-substrate types for convenience
Text_Handle    :: ps.Text_Handle
Read_Policy    :: ps.Read_Policy
Resolve_Status :: ps.Resolve_Status

// ── Alignment & Helpers ──────────────────────────────────────────────────────

align_up_64 :: #force_inline proc "contextless" (v: u64) -> u64 {
	return (v + 63) & ~u64(63)
}

pad_len_64 :: #force_inline proc "contextless" (v: u64) -> u64 {
	rem := v & 63
	if rem == 0 do return 0
	return 64 - rem
}

digest_alg_to_str :: proc "contextless" (alg: Digest_Alg) -> string {
	switch alg {
	case .Blake3: return "blake3"
	case .Sha256: return "sha256"
	}
	return "blake3"
}

digest_alg_from_str :: proc "contextless" (s: string) -> (Digest_Alg, bool) {
	if s == "blake3" do return .Blake3, true
	if s == "sha256" do return .Sha256, true
	return .Blake3, false
}

// ── Derived Cache Compatibility Helper ───────────────────────────────────────

derived_header_make :: proc "contextless" (
	kind: Derived_Cache_Kind,
	schema_version: u32,
	binding: Derived_Cache_Binding,
	payload_blake3: [32]u8,
) -> Derived_Cache_Header {
	return Derived_Cache_Header{
		magic          = DERIVED_MAGIC,
		schema_version = schema_version,
		kind           = u32(kind),
		reserved       = 0,
		bc1_commit_id  = binding.bc1_commit_id,
		vault_epoch    = binding.vault_epoch,
		payload_blake3 = payload_blake3,
	}
}

derived_header_is_fresh :: proc "contextless" (
	hdr: Derived_Cache_Header,
	expected_kind: Derived_Cache_Kind,
	expected_schema: u32,
	binding: Derived_Cache_Binding,
) -> bool {
	if hdr.magic != DERIVED_MAGIC do return false
	if hdr.kind != u32(expected_kind) do return false
	if hdr.schema_version != expected_schema do return false
	if hdr.bc1_commit_id != binding.bc1_commit_id do return false
	if hdr.vault_epoch != binding.vault_epoch do return false
	return true
}
