package syve

MAX_FIELDS      :: 4   // 0=ident/title, 1=sig/heading, 2=path/meta, 3=body
BLOCK_SIZE      :: 128 // 16 x 8-wide AVX2 lanes
MAX_QUERY_TERMS :: 64
MAX_GROUPS      :: 64  // Reserved zero-cost seam #3 (future OP-02 alias max-pooling)

// Frozen default model constants (Zero BM25; locked prior to Gate K3).
IB_C_F          :: f64(1.0)
IB_DELTA_F      :: f64(0.5)
SLGD_ALPHA_0    :: f64(0.25)
BSPL_ALPHA_0    :: f64(0.50)
BURST_GAMMA     :: f64(0.25)
MLM_GAMMA_DIR   :: f64(1.5)
FUSION_ETA      :: f32(0.5)
BSPL_TAYLOR_EPS :: f32(1.0e-4)
MLM_SAT_ALPHA     :: f32(0.25) // Per-field bounded saturation of MLM normalized TF (cap = 1 + 1/alpha avg-length units)
WTAAT_MAX_WINDOW  :: 4096      // 4096 docs x 4 B = 16 KiB accumulator window (L1 resident)
ZFSPL_K0          :: f32(1.2)  // v1.2 default hyperbola constant (overridden via Index_Config.zfspl_k0)
ZFSPL_BURST_ALPHA :: f64(0.15) // Burstiness-only alpha coefficient (0.0 when ctf == df)
ZFSPL_Y_SPLICE    :: f32(0.5)  // Splice boundary between exp2 and cancellation-free Horner series
ZFSPL_E_SPLICE    :: f32(1.0e-3)
LOG2_E            :: f32(1.44269504088896340736)

Index_Config :: struct {
	ib_delta:      f32, // v1.2: 0.50 | v1.3 primary: 0.10
	ib_c:          f32, // 1.0
	zfspl_k0:      f32, // v1.2: 1.2  | v1.3 primary: 1.0
	mlm_gamma_dir: f32, // 1.5 (preserves MLM Spam_Dominance_Ceiling through lambda <= 0.222)
}

DEFAULT_INDEX_CONFIG_V12 :: Index_Config{ib_delta = 0.50, ib_c = 1.0, zfspl_k0 = 1.2, mlm_gamma_dir = 1.5}
DEFAULT_INDEX_CONFIG_V13 :: Index_Config{ib_delta = 0.10, ib_c = 1.0, zfspl_k0 = 1.0, mlm_gamma_dir = 1.5}

Scorer_Kind :: enum u8 {
	SLGD_F_Plus   = 0,  // A3: Bounded Bursty LGD-F+ (additive bits)
	BSPL_F_Plus   = 1,  // A4: Bounded Bursty Smoothed Power-Law (multiplicative bits)
	LGD_F_DF      = 2,  // A1: Unbounded LGD-F+ (lambda = df/N)
	LGD_F_CTF     = 3,  // A2: Unbounded LGD-F+ (lambda = ctf/N)
	DPH_F         = 4,  // B:  Laplace-guarded per-field hypergeometric DFR
	MLM_QLD_Bits  = 5,  // C:  Fielded Mixture Dirichlet LM in bits
	LXQ_Plus      = 6,  // D1: Register-fused SLGD-F+ + MLM-QLD (bits)
	BXQ_Plus      = 7,  // D2: Register-fused BSPL-F+ + MLM-QLD (bits)
	O_SLGD_F_Plus = 8,  // v1.2: Odds-parameterized Bounded Bursty LGD-F+ (zero-info floor closed)
	ZF_SPL_F_Plus = 9,  // v1.2: Zero-Floor Single-Hyperbola Smoothed Power-Law
	O_ZFX         = 10, // v1.2: Register-fused O-SLGD-F+ + ZF-SPL-F+ (zero negative prior)
	O_LXQ_Plus    = 11, // v1.2: Register-fused O-SLGD-F+ + saturated MLM-QLD
	ZF_BXQ_Plus   = 12, // v1.2: Register-fused ZF-SPL-F+ + saturated MLM-QLD
}

Traversal_Mode :: enum u8 {
	Exhaustive_TAAT    = 0, // Bit-exact oracle
	Block_Max_WAND     = 1, // Ding & Suel with negative-prior skip horizon
	Block_Max_MaxScore = 2, // Mallia et al. SIGIR 2019 with exact single-doc prior
	Adaptive           = 3, // Conservative dense SIMD TAAT default; alternatives remain explicit
	Windowed_TAAT      = 4, // L1-windowed SIMD block-TAAT with exact window-level MaxScore skipping
}

// 32-byte cache-aligned block header (2 headers per 64B cache line, 0 wasted bytes).
Posting_Block_Header :: struct #align(32) {
	min_doc_id:         u32, // First internal doc_id in block (delta base + BMW interval check)
	max_doc_id:         u32, // Last internal doc_id in block
	block_max_gain:     f32, // Conservative (+2 ULP) max term gain in block (>= 0)
	bmax_neg_prior:     f32, // Max log2(beta(d)) over block docs (<= 0; 0 if priorless)
	block_acl_mask_or:  u64, // Bitwise OR of doc acl_masks -> 1-op unauthorized block skip
	payload_offset:     u32, // Byte offset into packed posting arena
	doc_count:          u8,  // 1..=128
	active_fields_mask: u8,  // Bit f set iff any posting in block has tf[f] > 0 (sparse TF lanes)
	delta_width_bits:   u8,  // SIMD-BP128 bitpacking width for doc_id deltas (0..32)
	flags:              u8,  // bit 0: has_tf_overflow_255
}
#assert(size_of(Posting_Block_Header) == 32)

// 48-byte zero-hole hot per-doc metadata indexed by reordered internal doc_id.
Doc_Hot :: struct {
	acl_mask:   u64,    // 64-bit principal visibility mask
	ext_doc_id: u32,    // Caller/external document ID
	log2_beta:  f32,    // log2(beta(d)) <= 0 for MLM-QLD / LXQ+ / BXQ+ document prior
	ib_mul:     [4]f32, // Precomputed w_f * (delta_f + log2(1 + c_f * avg_dl_f / dl_f))
	mlm_mul:    [4]f32, // Precomputed alpha_f / ((dl_f + mu_f) * beta(d))
}
#assert(size_of(Doc_Hot) == 48)

// Separate cold per-doc lengths (touched only by DPH-F and harness comparators).
Doc_Cold :: struct {
	field_len: [4]u32,
	total_len: u32,
	_reserved: u32,
}
#assert(size_of(Doc_Cold) == 24)

Term_Meta :: struct {
	term_hash:            u64,
	ctf:                  u64,
	df:                   u32,
	first_block:          u32,
	block_count:          u32,
	max_impact:           f32, // Reserved seam #1: corpus-derived global max gain (+2 ULP)
	inv_lambda_df:        f32, // (N + 1) / (df + 0.5)
	inv_lambda_ctf:       f32, // (N + 1) / (ctf + 0.5)
	log2_lambda_df:       f32, // log2((df + 0.5) / (N + 1)) for BSPL-F+
	eps_one_minus_lambda: f32, // (N - df + 0.5) / (N + 1) cancellation-free 1 - lambda
	alpha_burst_slgd:     f32, // 0.25 * (1 + 0.25 * ln(ctf / df))
	alpha_burst_bspl:     f32, // 0.50 * (1 + 0.25 * ln(ctf / df))
	inv_prob_c:           f32, // |C| / ctf(t) for MLM-QLD
	rho_odds:             f32, // (N - df + 0.5) / (df + 0.5) > 0
	ln_1p_rho:            f32, // ln(1 + rho)
	log2_1p_rho:          f32, // log2(1 + rho)
	c_spl_excess:         f32, // rho / ln(1 + rho) - 1.0 (cancellation-free f64 precompute)
	alpha_burst_zfspl:    f32, // 0.15 * ln(max(1, ctf / df))
}

Query_Term :: struct {
	term_id:  u32,
	q_weight: f32, // Reserved seam #2: default 1.0 (future weighted RM3 Pass 2)
	group_id: u8,  // Reserved seam #3: future OP-02 concept-group max-pooling
}

Scored_Hit :: struct {
	doc_id:    u32, // External doc ID
	score:     f32,
	order_key: u32, // score_order_key(score) for total-order tie-breaking
}

// Reusable zero-alloc workspace (0 steady-state heap allocations across warm sweeps).
Scorer_Workspace :: struct {
	acc_score:    []f32,
	acc_stamp:    []u32,
	acc_touched:  [dynamic]u32,
	cur_stamp:    u32,
	group_max:    [MAX_GROUPS]f32, // Reserved seam #3 (unused in v1, 0 hot-path cost)
	group_stamp:  [MAX_GROUPS]u32,
	decode_docs:  [BLOCK_SIZE]u32,
	decode_tfs:   [MAX_FIELDS][BLOCK_SIZE]u16,
	heap:         [dynamic]Scored_Hit,

	// Windowed TAAT accumulator + touched bitset (L1 resident, no stamp array)
	win_acc:      [WTAAT_MAX_WINDOW]f32,
	win_bits:     [WTAAT_MAX_WINDOW / 64]u64,

	// Reusable traversal cursors/scratch (0 steady-state allocs during BMW / BMM)
	bm_cursors:   [MAX_QUERY_TERMS]BM_Cursor_State,
	bm_order:     [MAX_QUERY_TERMS]u8,
	bmm_ess:      [MAX_QUERY_TERMS]u8,
	bmm_non_ess:  [MAX_QUERY_TERMS]u8,
	bmm_rem_ub:   [MAX_QUERY_TERMS]f32,
}

BM_Cursor_State :: struct {
	term_idx:        int,
	q_weight:        f32,
	meta:            Term_Meta,
	cur_blk:         u32,
	end_blk:         u32,
	blk_decoded:     bool,
	doc_pos:         int,
	doc_cnt:         int,
	cur_doc:         u32,
	exhausted:       bool,
	docs:            [BLOCK_SIZE]u32,
	tfs:             [MAX_FIELDS][BLOCK_SIZE]u16,
}

// Build input descriptors
Raw_Doc :: struct {
	ext_doc_id: u32,
	acl_mask:   u64,
	field_len:  [MAX_FIELDS]u32,
}

Raw_Posting :: struct {
	ext_doc_id: u32,
	tf:         [MAX_FIELDS]u16,
}

Raw_Term_Input :: struct {
	term_hash: u64,
	postings:  []Raw_Posting,
}

Search_Stats :: struct {
	blocks_total:          u64,
	blocks_acl_skipped:    u64,
	blocks_bound_skipped:  u64,
	blocks_decoded:        u64,
	docs_scored:           u64,
	docs_acl_rejected:     u64,
	mode_used:             Traversal_Mode,
}

Adaptive_Config :: struct {
	wtaat_window: int, // Window width in docs (multiple of 64, <= WTAAT_MAX_WINDOW)
}

DEFAULT_ADAPTIVE_CONFIG :: Adaptive_Config{
	wtaat_window = WTAAT_MAX_WINDOW,
}

Syve_Index :: struct {
	num_docs:       u32,
	total_tokens:   u64,
	weights:        [MAX_FIELDS]f32,
	avg_dl:         [MAX_FIELDS]f64,
	alpha_dir:      [MAX_FIELDS]f64,
	mu_dir:         [MAX_FIELDS]f64,
	kappa_lxq:          f32,
	kappa_bxq:          f32,
	kappa_oz:           f32,
	kappa_olxq:         f32,
	kappa_zfbxq:        f32,
	universal_acl_mask: u64, // Bitwise AND of all doc acl_masks (detects public-bit masks in 1 op)
	mlm_ref:        [MAX_FIELDS]f32, // Per-field MLM multiplier of an average-length doc
	mlm_inv_ref:    [MAX_FIELDS]f32,
	active_scorer:      Scorer_Kind,
	cfg:                Index_Config,
	zfspl_k0:           f32,
	adaptive_cfg:       Adaptive_Config,

	docs_hot:       []Doc_Hot,
	docs_cold:      []Doc_Cold,
	ext_to_int:     map[u32]u32,
	terms:          []Term_Meta,
	term_hash_map:  map[u64]u32,
	blocks:         []Posting_Block_Header,
	arena:          []u8,
}

// Branchless canonical IEEE-754 total-order key:
// Normalizes -0.0 -> +0.0, flips sign bit (and all lower bits for negatives) so higher u32 always wins.
score_order_key :: #force_inline proc "contextless" (s: f32) -> u32 {
	v := f32(0) if s == 0 else s
	bits := transmute(u32)v
	mask := u32(-i32(bits >> 31)) | 0x8000_0000
	return bits ~ mask
}

hit_beats :: #force_inline proc "contextless" (a, b: Scored_Hit) -> bool {
	if a.order_key != b.order_key do return a.order_key > b.order_key
	return a.doc_id < b.doc_id
}
