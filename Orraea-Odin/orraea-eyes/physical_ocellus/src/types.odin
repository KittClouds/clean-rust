package physical_ocellus

// ============================================================================
// Project Ocelli Dojutsu — Eye VII: physical_ocellus (.Physical_Page = 6)
// Fixed-size, cache-aligned, zero-heap-pointer types (#assert-enforced).
// Completes all 7 Ocelli on the frozen 64-byte ocellus_abi spine.
// ============================================================================

PAGE_ROWS       :: 64
MERKLE_HEIGHT   :: 8
MERKLE_LEAVES   :: 1 << MERKLE_HEIGHT // 256 leaves
DIGEST_LEN      :: 32
CACHE_SLOTS     :: 64
MAX_COALESCE_K  :: 16
MAX_PLANS       :: 16

FOSSIL_PIN_CAP  :: 64
FOSSIL_RES_CAP  :: 256
FOSSIL_OBS_CAP  :: 256
FOSSIL_MAX_BYTES :: 65536

Tier_Policy :: enum u8 {
	WARM_L3_FLAT      = 0, // Dense per-cell subspace cap disabled (Transit T07)
	COLD_ARCHIVE_PAGE = 1, // Rank-4 local subspace cap enabled w/ outward rounding
}

// 64 B exact (1 cache line) hot directory header for SIMD batch screening.
Cell_Header :: struct #align(64) {
	mask_or:          u64,         //  8 B
	val_lo:           i64,         //  8 B
	val_hi:           i64,         //  8 B
	min_len:          u16,         //  2 B
	max_len:          u16,         //  2 B
	min_l_cnt:        u8,          //  1 B: exact boundary multiplicity
	max_l_cnt:        u8,          //  1 B
	v_lo_cnt:         u8,          //  1 B
	v_hi_cnt:         u8,          //  1 B
	tier:             Tier_Policy, //  1 B
	flags:            u8,          //  1 B
	row_count:        u16,         //  2 B
	epoch:            u32,         //  4 B
	gen_id:           u32,         //  4 B
	subspace_cap_q16: u32,         //  4 B: outward Q16 cap in [0, 65536]
	_pad:             [16]u8,      // 16 B -> exact 64 B
}

#assert(size_of(Cell_Header) == 64)
#assert(align_of(Cell_Header) == 64)

// Fixed-size 64-row Galois-relaxed crystal shell page (zero heap pointers).
Galois_Page :: struct #align(64) {
	header:    Cell_Header,       //  64 B (1 cache line)
	bit_cnt:   [PAGE_ROWS]u8,     //  64 B (1 cache line) — exact O(popcnt) mask_or maintenance!
	rows_mask: [PAGE_ROWS]u64,    // 512 B
	rows_val:  [PAGE_ROWS]i64,    // 512 B
	rows_len:  [PAGE_ROWS]u16,    // 128 B
}

#assert(size_of(Galois_Page) == 1280)
#assert(align_of(Galois_Page) == 64)

// Multiproof frame (stack-bounded, zero heap).
// Compact wire header: magic(4) + leaf_count(2) + sib_count(2) + mask_256(32) = 40 B + sib_count*32 B.
MULTIPROOF_WIRE_MAGIC :: u32(0x4D50_4F37) // "MPO7"
MULTIPROOF_WIRE_HDR   :: 40
MULTIPROOF_WIRE_MAX   :: MULTIPROOF_WIRE_HDR + MERKLE_LEAVES * DIGEST_LEN

Merkle_Tree_256 :: struct #align(64) {
	nodes:  [2 * MERKLE_LEAVES][DIGEST_LEN]u8, // 1-indexed binary heap; leaves at [256..511]
	gen_id: u32,
	_pad:   [60]u8,
}

Merkle_Multiproof :: struct {
	mask:          [4]u64,
	leaf_count:    u16,
	sib_count:     u16,
	internal_hash: u16,
	_pad:          u16,
	siblings:      [MERKLE_LEAVES][DIGEST_LEN]u8,
}

Cache_Slot :: struct #align(64) {
	digest:   [DIGEST_LEN]u8, // 32 B
	gen_id:   u32,            //  4 B
	page_id:  u32,            //  4 B
	last_use: u64,            //  8 B
	valid:    bool,           //  1 B
	_pad:     [15]u8,         // 15 B -> 64 B
}

#assert(size_of(Cache_Slot) == 64)

Verified_Chunk_Cache :: struct #align(64) {
	slots:     [CACHE_SLOTS]Cache_Slot,
	clock:     u64,
	capacity:  u32, // 0 == Cold Audit Mode (forces full leaf-to-root verify on EVERY read!)
	hits:      u64,
	misses:    u64,
	rehashes:  u64,
	_pad:      [28]u8,
}

// Authority-aware coalesced read run.
Coalesce_Run :: struct {
	start_block: u16,
	end_block:   u16, // inclusive
	gap_blocks:  u16,
	_pad:        u16,
}

#assert(size_of(Coalesce_Run) == 8)

// Portable 4D cost vector: (bytes, runs, cpu, hashes).
Cost_Vec4 :: [4]u64

// 64 B single fossil record inside the 3-stratum Fossil Bed.
Fossil_Entry :: struct #align(64) {
	fossil_id:    u64,    //  8 B
	layout_hash:  u64,    //  8 B
	score:        i64,    //  8 B (read-amp or error-floor surprise score)
	epoch:        u64,    //  8 B
	ref_count:    u32,    //  4 B
	stratum:      u8,     //  1 B (0=pinned, 1=reservoir, 2=obstruction)
	valid:        bool,   //  1 B
	_pad:         [26]u8, // 26 B -> exact 64 B
}

#assert(size_of(Fossil_Entry) == 64)
#assert(align_of(Fossil_Entry) == 64)

// Hard <= 64 KiB 3-Stratum Fossil Bed (36,992 B exact!).
Fossil_Bed :: struct #align(64) {
	pinned:             [FOSSIL_PIN_CAP]Fossil_Entry, //  4,096 B
	reservoir:          [FOSSIL_RES_CAP]Fossil_Entry, // 16,384 B
	obstruction:        [FOSSIL_OBS_CAP]Fossil_Entry, // 16,384 B
	rng_state:          u64,                          //      8 B
	vitter_seen:        u64,                          //      8 B
	pinned_used:        u32,                          //      4 B
	reservoir_used:     u32,                          //      4 B
	obstruction_used:   u32,                          //      4 B
	pinned_refused_cnt: u32,                          //      4 B
	_pad:               [32]u8,                       //     32 B
}

#assert(size_of(Fossil_Bed) <= FOSSIL_MAX_BYTES)
#assert(align_of(Fossil_Bed) == 64)

Break_Even_Decision :: struct {
	admit:         bool,
	_pad:          [7]u8,
	total_saving:  i128,
	total_cost:    i128,
	net_margin:    i128,
}

Phenotype_State :: enum u8 {
	Cold_Inactive = 0,
	Warm_Active   = 1,
	Dormant_Saved = 2,
}

Dormant_Slot :: struct {
	regime_id:   u64,
	layout_hash: u64,
	valid:       bool,
	_pad:        [7]u8,
}

Rent_EWMA_Tracker :: struct {
	ewma_q8:        i64, // Q8 integer EWMA utility signal
	alpha_q8:       i64, // in [1, 256]
	promote_thresh: i64,
	evict_thresh:   i64,
	min_dwell:      u32,
	dwell_ticks:    u32,
	active_regime:  u64,
	active_layout:  u64,
	state:          Phenotype_State,
	_pad:           [7]u8,
	dormant:        [4]Dormant_Slot,
	switch_count:   u64,
	react_count:    u64,
	thrash_blocked: u64,
}
