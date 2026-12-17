package syve_forge

// syve-forge: High-throughput, low-RAM parallel cold builder & zero-parse SYVF02 format
// preserving 100% bit-exact doc_id + IEEE-754 f32 score parity with syve (a018) and syve-weave (a020).
//
// Causal Optimization Levers:
//   B1: Pre-sort docs + zero-alloc LUT lexer + epoch-reset doc TF table + contiguous String_Arena & Vocab_Table
//   B2: Deferred vocabulary-level M04.2b stemming (singleton aliases + >=2 merge) + streaming compressed chunked slabs
//   B3: Lock-free contiguous-doc_id sharded parallel build (P = 1..8) + boundary-only block repack
//   B4: SYVF02 zero-parse Flat_Term_Table + tightly packed arena + parallel BLAKE3 verification

import sy "../../syve/src"
import sw "../../syve-weave/src"

FORGE_MAGIC   :: [8]u8{'S', 'Y', 'V', 'F', '0', '2', 0, 0}
FORGE_VERSION :: u32(2)
FORGE_MAX_BYTES :: u64(16) << 30

INVALID_TERM_ID :: max(u32)
INVALID_OFFSET  :: max(u32)

Forge_Build_Mode :: enum u8 {
	B1_Arena_Single      = 1,
	B2_Deferred_Slabs    = 2,
	B3_Parallel_Compat   = 3,
	B4_Parallel_ZeroParse = 4,
}

Forge_Options :: struct {
	weave_opts: sw.Weave_Build_Options,
	workers:    int, // 0 => auto (capped at 8); explicit 1, 2, 4, 8 deterministic
	mode:       Forge_Build_Mode,
}

DEFAULT_FORGE_OPTIONS :: Forge_Options{
	weave_opts = sw.DEFAULT_WEAVE_BUILD_OPTIONS,
	workers    = 0,
	mode       = .B4_Parallel_ZeroParse,
}

Forge_Stats :: struct {
	t_presort_ms:          f64,
	t_shard_lex_ms:        f64,
	t_vocab_merge_ms:      f64,
	t_stem_merge_ms:       f64,
	t_slab_pack_ms:        f64,
	t_finalize_ms:         f64,
	t_total_ms:            f64,
	workers_used:          int,
	shard_count:           int,
	singleton_aliases:     u32,
	merged_aux_terms:      u32,
	boundary_blocks_repacked: u32,
	slab_bytes_peak:       u64,
	flat_vocab_bytes:      u64,
	arena_bytes:           u64,
}

// ── Contiguous String Arena & Flat Open-Addressed Vocab Table ─────────────────

String_Arena :: struct {
	data: [dynamic]u8,
}

Vocab_Slot :: struct {
	hash64:  u64,
	key_off: u32,
	key_len: u16,
	ns:      u8,
	_pad:    u8,
	term_id: u32,
}

Vocab_Term :: struct {
	hash64:      u64,
	key_off:     u32,
	key_len:     u16,
	ns:          u8,
	win_field:   u8,
	win_src_i:   u32,
	win_start:   u32,
	win_end:     u32,
	first_order: u64,
}

Vocab_Table :: struct {
	slots:    []Vocab_Slot, // power-of-2 capacity, load <= 0.65
	mask:     u64,
	count:    u32,
	arena:    String_Arena,
	terms:    [dynamic]Vocab_Term,
}

// ── Zero-Parse Runtime Term Table (B4 / SYVF02) ───────────────────────────────
// 24-byte power-of-2 slot (<= 0.65 load) serialized flat in SYVF02 so warm open
// needs ZERO hash-map allocations or rebuilding.

Flat_Term_Entry :: struct {
	hash64:  u64, // ns_hash64(ns, key_bytes)
	term_id: u32, // index into core.terms[]
	key_off: u32, // byte offset into Flat_Term_Table.key_bytes
	key_len: u16, // 0 => empty slot; >= 1 => occupied
	ns:      u8,  // NS_LITERAL / NS_STEM / NS_SEP_NORM / NS_FUSED
	_pad:    u8,
	_pad2:   u32,
}
#assert(size_of(Flat_Term_Entry) == 24)

Flat_Term_Table :: struct {
	slots:     []Flat_Term_Entry,
	key_bytes: []u8,
	mask:      u64,
	count:     u32,
	owns_mem:  bool, // false when backed by Forge_Index.backing_buf
}

// ── Compiled Forge Index ──────────────────────────────────────────────────────

Forge_Index :: struct {
	wi:          sw.Weave_Index, // holds core: sy.Syve_Index; wi.ns_term_map is nil on B4 zero-parse open
	flat_vocab:  Flat_Term_Table,
	backing_buf: []u8,           // 64-byte aligned buffer when opened via syvf02_open
	is_compat:   bool,           // true when wi.ns_term_map is populated
	stats:       Forge_Stats,
}

// ── Epoch-Reset Per-Doc TF Accumulator ────────────────────────────────────────
// Zero-alloc across documents: stores active literal term_id -> dense index into doc_tfs.

Doc_TF_Entry :: struct {
	term_id: u32,
	tf:      [sy.MAX_FIELDS]u16,
}

Doc_TF_Table :: struct {
	stamp:     []u32,
	idx_slot:  []u32,
	epoch:     u32,
	entries:   [dynamic]Doc_TF_Entry,
}
