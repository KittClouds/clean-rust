package syve_weave

// Ring 2 — Orraea-Odin/syve-weave
// Concept Groups (OP-02), Whole-Identifier Transport (COMPOUND_V02),
// Protected Inflectional Stemming (M04.2b), and Pillar 3 Continuous Information-Mass Coverage
// composed strictly on top of immutable Ring 1 (Orraea-Odin/syve v1.3 a018).

import sy "../../syve/src"

MAX_WEAVE_GROUPS      :: 128 // Fixes legacy Q43 32-group refusal cleanly
MAX_GROUP_EXPANSIONS  :: 4   // Exact(1.00), SepNorm(0.95), Fused(0.85) or Stem(0.80)
MAX_TOTAL_EXPANSIONS  :: MAX_WEAVE_GROUPS * MAX_GROUP_EXPANSIONS
WEAVE_WINDOW          :: sy.WTAAT_MAX_WINDOW // 4,096 docs (L1/L2 resident window)

// Term namespace prefixes (0% literal df/tf pollution)
NS_LITERAL   :: u8(0x00)
NS_STEM      :: u8(0x01)
NS_SEP_NORM  :: u8(0x02)
NS_FUSED     :: u8(0x03)

// Locked OP-02 expansion quality weights (pre-locked prior to Gate R2-K3)
Q_EXACT      :: f32(1.00)
Q_SEP_NORM   :: f32(0.95)
Q_FUSED      :: f32(0.85)
Q_STEM       :: f32(0.80)

Group_Role :: enum u8 {
	Content        = 0,
	Identifier     = 1,
	Structural_Cue = 2, // Preserved with position for Ring 3 (dragonfly-spanner); quieted naturally by I_doc
}

Coverage_Weight_Kind :: enum u8 {
	I_Doc      = 0, // Primary: -log2((df+0.5)/(N+1)) == log2(1 + rho_t) (exact IZ0)
	I_Ctf      = 1, // Control (R2-D): -log2(ctf / |C|) (demonstrates Catch 2 stopword floor leak)
	I_Doc_RIDF = 2, // Ablation (R2-E): I_doc * (1 + 0.25 * max(0, RIDF)) (Church-Gale burstiness tilt)
}

Coverage_Config :: struct {
	weight_kind: Coverage_Weight_Kind,
	gamma:       f32, // Floor multiplier in (0, 1]; gamma == 1.0 disables coverage distortion (R2-A)
	power:       f32, // Exponent p (1.0 linear R2-B, 2.0 quadratic R2-C)
}

COV_DISABLED  :: Coverage_Config{weight_kind = .I_Doc,      gamma = 1.00, power = 1.0} // R2-A
COV_LINEAR    :: Coverage_Config{weight_kind = .I_Doc,      gamma = 0.50, power = 1.0} // R2-B
COV_QUADRATIC :: Coverage_Config{weight_kind = .I_Doc,      gamma = 0.25, power = 2.0} // R2-C
COV_ICTF_CTRL :: Coverage_Config{weight_kind = .I_Ctf,      gamma = 0.25, power = 2.0} // R2-D control
COV_RIDF_LIN  :: Coverage_Config{weight_kind = .I_Doc_RIDF, gamma = 0.50, power = 1.0} // R2-E ablation

Weave_Build_Options :: struct {
	syve_cfg:                  sy.Index_Config,
	enable_stemming:           bool, // M04.2b protected-ID namespaced stemming + singleton aliasing
	enable_compound_v02:       bool, // Whole-identifier transport (0x02 sep-norm, 0x03 fused)
	enable_alpha_hyphen_split: bool, // DIAGNOSTIC_ONLY (R2-H): pure-alphabetic hyphen splitting
}

DEFAULT_WEAVE_BUILD_OPTIONS :: Weave_Build_Options{
	syve_cfg                  = sy.DEFAULT_INDEX_CONFIG_V13,
	enable_stemming           = true,
	enable_compound_v02       = true,
	enable_alpha_hyphen_split = false,
}

Weave_Mode :: enum u8 {
	Group_TAAT     = 0, // Exact group-at-a-time TAAT oracle
	Group_WTAAT    = 1, // L1/L2 windowed group-at-a-time with exact C_max(W) non-linear pruning
	Group_BMM      = 2, // Group-level Block-Max MaxScore with exact C_max non-linear pruning
	Group_Adaptive = 3, // Empirical router
}

Weave_Doc_Input :: struct {
	ext_doc_id: u32,
	acl_mask:   u64,
	fields:     [sy.MAX_FIELDS]string, // 0=title/ident, 1=sig/heading, 2=path/meta, 3=body
}

Group_Expansion :: struct {
	term_id:  u32,
	q_weight: f32, // 1.00 exact, 0.95 sep-norm, 0.85 fused, 0.80 stem
	ns:       u8,
}

Concept_Group :: struct {
	group_id:      u16,
	token_pos:     u32, // Original token ordinal preserved for Ring 3 (dragonfly-spanner)
	role:          Group_Role,
	q_group_mult:  f32, // Multiplicity weight when identical concept repeats in query (default 1.0)
	visible:       bool,
	w_info:        f32, // max_{e in E_g^vis} q_e * I(e)
	exp_count:     u8,
	exps:          [MAX_GROUP_EXPANSIONS]Group_Expansion,
}

Query_Plan :: struct {
	total_groups:       int,
	visible_groups:     int,
	oov_groups:         int,
	structural_cues:    int,
	zero_visible_query: bool,
	total_vis_info:     f32,
	sum_vis_group_mult: f32, // Locked prior_weight = sum_{g in G_vis} q_group_mult (Catch 4: never expansion count!)
	u_oov:              f32, // Shannon OOV mass in [0, 1]
	groups:             [MAX_WEAVE_GROUPS]Concept_Group,
}

Weave_Index :: struct {
	core:        sy.Syve_Index, // Immutable Ring 1 engine
	opts:        Weave_Build_Options,
	// Namespaced hash (FNV-1a of [ns || key_bytes]) -> Ring 1 term_id (includes singleton aliases -> 0 extra posting bytes!)
	ns_term_map: map[u64]u32,
	// Build telemetry
	literal_terms:       u32,
	stem_merged_terms:   u32,
	stem_alias_count:    u32,
	compound_merged:     u32,
	compound_aliases:    u32,
}

Weave_Search_Stats :: struct {
	blocks_total:         u64,
	blocks_acl_skipped:   u64,
	blocks_bound_skipped: u64,
	windows_total:        u64,
	windows_bound_skipped:u64,
	blocks_decoded:       u64,
	docs_scored:          u64,
	mode_used:            Weave_Mode,
	zero_visible_query:   bool,
}

// Reusable zero-alloc Ring 2 workspace: O(1) persistent storage with respect to group count G (ZERO N x G matrix!).
Weave_Workspace :: struct {
	// O(N) flat arrays for Group_TAAT (constant in G: 0 growth from g=8 to g=128!)
	doc_pos:      []f32,
	doc_cov:      []f32,
	doc_stamp:    []u32,
	doc_touched:  [dynamic]u32,
	doc_cur_st:   u32,

	// 1-group scratch for Group_TAAT (reused across every group g -> O(1) in G!)
	grp_gain:     []f32,
	grp_qual:     []f32,
	grp_stamp:    []u32,
	grp_touched:  [dynamic]u32,
	grp_cur_st:   u32,

	// Fixed 65 KiB L1/L2 window accumulators for Group_WTAAT (O(1) in BOTH N and G!)
	win_pos:      [WEAVE_WINDOW]f32,
	win_cov:      [WEAVE_WINDOW]f32,
	win_bits:     [WEAVE_WINDOW / 64]u64,
	grp_win_gain: [WEAVE_WINDOW]f32,
	grp_win_qual: [WEAVE_WINDOW]f32,
	grp_win_bits: [WEAVE_WINDOW / 64]u64,

	// Reusable decode & top-k heap scratch
	decode_docs:  [sy.BLOCK_SIZE]u32,
	decode_tfs:   [sy.MAX_FIELDS][sy.BLOCK_SIZE]u16,
	gains_buf:    [sy.BLOCK_SIZE]f32,
	heap:         [dynamic]sy.Scored_Hit,

	// Reusable cursors for Group_WTAAT & Group_BMM (heap slice allocated ONCE in init -> 0 steady-state allocs, small stack frame)
	cursors:      []sy.BM_Cursor_State,
	grp_cur_off:  [MAX_WEAVE_GROUPS]u16,
	grp_cur_cnt:  [MAX_WEAVE_GROUPS]u8,

	// Group_BMM sorting / suffix-bound scratch
	bmm_order:    [MAX_WEAVE_GROUPS]u16,
	bmm_grp_ub:   [MAX_WEAVE_GROUPS]f32,
	bmm_grp_qmax: [MAX_WEAVE_GROUPS]f32,
	bmm_rem_ub:   [MAX_WEAVE_GROUPS]f32,
	bmm_rem_cov:  [MAX_WEAVE_GROUPS]f32,
	bmm_rem_comb: [MAX_WEAVE_GROUPS]f32,

	// Tracked heap bytes allocated by workspace_init (for Gate R2-K4 memory proof)
	alloc_bytes:  u64,
}
