package syve_resolve

// Ring 4 — Orraea-Odin/syve-resolve (a022)
// Resolution layer composed strictly on top of immutable Ring 1 (syve v1.3),
// incumbent Ring 2 (syve-weave v0.1) and parked Ring 3 (syve-span, opt-in read-only).
//
// Five strictly isolated arms:
//   R4-0    : no-op (frozen Ring 2 Pass 1 passes through unchanged)
//   R4-D    : 5-coordinate dimensionless RetrievalDiagnosticVector + 3-state router
//   R4-R    : clarity-gated, passage-anchored Info-RM3 (Route E), PARTIAL_GAP only
//   R4-A    : complementary evidence assembly under item/byte/token budgets
//   R4-Full : Pass 1 -> R4-D -> R4-R (PARTIAL_GAP) -> tie-triggered Ring 3 3B -> R4-A
//
// Zero LLMs, zero neural inference, zero BM25. Runtime-observable inputs only:
// text, title, text_bytes, attachment_bytes, Ring 1/2 scores, max_impact, df, U_OOV,
// q_g(d), w_info(g). Gold fields never enter this package's API.

import sy "../../syve/src"
import sw "../../syve-weave/src"
import sp "../../syve-span/src"
import ph "../../pharos-substrate/src"

// ── Frozen constants (locked before R4-K3; no per-corpus retuning) ──────────

R4_EPS          :: f32(1.0e-6)
R4_K_P          :: 64    // Pass-1 pool depth
R4_T_FRAC       :: f32(0.10) // T_q = max(eps, 0.10 * M_vis(q))
R4_RARE_DF_FRAC :: f32(0.15) // G_rare: min_e df(e)/N <= 0.15
R4_CLARITY_TOPN :: 10

// Router thresholds (R4-D)
R4_INS_CFULL  :: f32(0.20)
R4_INS_SVIS   :: f32(0.15)
R4_INS_UOOV   :: f32(0.60)
R4_INS_URARE  :: f32(0.70)
R4_SUF_CFULL  :: f32(0.65)
R4_SUF_URARE  :: f32(0.25)
R4_SUF_DELTA  :: f32(0.15)
R4_SUF_CLAR   :: f32(0.45)

// Info-RM3 (R4-R)
R4_RM3_FB_DOCS     :: 5
R4_RM3_MAX_TERMS   :: 8
R4_RM3_MIN_DF      :: u32(2)
R4_RM3_MAX_DF_FRAC :: f32(0.25)
R4_RM3_ANCHOR      :: f32(0.70) // S_Pass2 = 0.70 * S_R2 + 0.30 * kappa * S_exp
R4_RM3_EXP_SCORER  :: sy.Scorer_Kind.ZF_SPL_F_Plus // V13 pure-IB positive scorer, prior_scale == 0.0
R4_RM3_TABLE       :: 8192  // open-addressed candidate-term table (power of two)
R4_RM3_LONG_Q      :: 3     // Q_d >= 3 -> passage-anchored via Ring 3 Substage 3A winners

// Assembly (R4-A)
R4_KM_MAX        :: 32
R4_SKETCH_K      :: 32
R4_PAIR_GROUPS   :: 12  // top P <= 12 by w_info -> <= 66 pairs
R4_PAIR_MAX      :: R4_PAIR_GROUPS * (R4_PAIR_GROUPS - 1) / 2
R4_W_RANK        :: f32(0.35)
R4_W_D1          :: f32(0.40)
R4_W_D2          :: f32(0.25)
R4_NOVELTY_FLOOR :: f32(0.25)
R4_COST_FLOOR    :: u32(64)
R4_ADAPTIVE_STOP :: f32(0.10) // adaptive-stop R4-A: stop once best U_marg < 0.10 (frozen pre-K3)

// Tie trigger (R4-Full)
R4_TIE_REL     :: f32(1.0e-4)
R4_TIE_MAX     :: 8
R4_TIE_WINDOW  :: 10

R4_MAX_GROUPS :: sw.MAX_WEAVE_GROUPS

Router_State :: enum u8 {
	Insufficient = 0,
	Sufficient   = 1,
	Partial_Gap  = 2,
}

// Frozen Ring 2 composition profile used for Pass 1.
Resolve_Profile :: struct {
	scorer:  sy.Scorer_Kind,
	cov_cfg: sw.Coverage_Config,
	mode:    sw.Weave_Mode,
}

PROFILE_R2_E_ZFBXQ_RIDF :: Resolve_Profile{scorer = .ZF_BXQ_Plus, cov_cfg = sw.COV_RIDF_LIN, mode = .Group_Adaptive}
PROFILE_R2_B_OLXQ       :: Resolve_Profile{scorer = .O_LXQ_Plus, cov_cfg = sw.COV_LINEAR, mode = .Group_Adaptive}

// Fault injections for Gate R4-K2 (all false in production; each must be caught loudly).
Resolve_Faults :: struct {
	f1_omit_uoov_from_cfull:   bool, // c_full = C_info(d1) (drops (1 - U_OOV))
	f2_rm3_into_prior_weight:  bool, // Pass 2 inflates prior_weight by the m RM3 terms
	f3_query_terms_in_sketch:  bool, // R4-A shingles keep G_orig tokens
}

Assembly_Budget :: struct {
	item_budget:    int,
	byte_budget:    u64,
	token_budget:   u64,
	atomic_objects: bool,
	adaptive_stop:  bool,
}

DEFAULT_ASSEMBLY_BUDGET :: Assembly_Budget{item_budget = 24, byte_budget = 32768, token_budget = 1500, atomic_objects = true}

// Runtime-observable per-document metadata (indexed by dense ext_doc_id).
Resolve_Doc_Meta :: struct {
	text_bytes:       u32,
	attachment_bytes: u32,
	text_tokens:      u32,
}

// Caller-owned read-only resolution context. `weave` is the frozen Ring 2 index;
// the Ring 3 pieces are optional opt-in imports (nil => every doc treated as Q_d <= 2
// and the tie trigger records zero 3B evaluations).
Resolve_Context :: struct {
	weave:     ^sw.Weave_Index,
	meta:      []Resolve_Doc_Meta,  // by ext_doc_id
	body_text: []string,            // excerpt text (body field) by ext_doc_id
	sidecar:   ^sp.Quantum_Sidecar, // Ring 3 Substage 3A long-doc quanta (optional)
	span_ctx:  ^sp.Span_Search_Context, // Ring 3 Substage 3B sources + bindings (optional)
	span_ws:   ^sp.Span_Workspace,      // Ring 3 spanner workspace for 3B (optional)
	sources:   ^ph.Source_Table,
}

Diagnostic_Vector :: struct {
	s_vis_hat:    f32,
	c_full:       f32,
	u_rare:       f32,
	delta_12:     f32,
	clarity_1:    f32,
	top2_c_full:  f32, // descriptive only
	u_oov:        f32,
	m_vis:        f32,
	t_q:          f32,
	c_info_1:     f32,
	s_pos_1:      f32,
	hits:         int,
	g_rare:       int,
	zero_visible: bool,
	state:        Router_State,
}

Rm3_Term :: struct {
	term_id:   u32,
	term_hash: u64,
	raw:       f64,
	q_weight:  f32,
}

Rm3_Stats :: struct {
	ran:             bool,
	fb_docs:         int,
	anchored_docs:   int, // Q_d >= 3 harvested from 3A winning quanta
	excerpt_docs:    int,
	terms:           int,
	kappa:           f32,
	new_candidates:  int, // Pass-2 candidates absent from Pass-1 pool
	table_overflow:  int,
}

Resolve_Candidate :: struct {
	ext_id:   u32,
	int_id:   u32,
	s_r2:     f32,
	s_pos:    f32,
	s_exp:    f32,
	c_info:   f32,
	in_pass1: bool,
	score:    f32,
}

Menu_Item :: struct {
	ext_id:     u32,
	rank:       int,
	score:      f32,
	cost_bytes: u64, // real bytes used for budget fit
	tokens:     u64,
	cost_norm:  f32,
	selected:   bool,
	sketch_n:   int,
}

Assembly_Result :: struct {
	count:       int,
	ids:         [R4_KM_MAX]u32,
	u_marg:      [R4_KM_MAX]f32,
	bytes:       u64,
	tokens:      u64,
	stopped_adaptive: bool,
}

Resolve_Stats :: struct {
	diag:                           Diagnostic_Vector,
	rm3:                            Rm3_Stats,
	pass2_used:                     bool,
	abstained:                      bool,
	tie_clusters:                   int, // near-tie clusters (size 2..8) that fired the trigger
	tie_structural_contrast:        bool,
	tie_3b_invocations:             int,
	tie_trigger_suppressed_plateau: bool,
	tie_reordered:                  int,
}

Resolve_Workspace :: struct {
	ring2:    sw.Weave_Workspace,
	r1:       sy.Scorer_Workspace,
	pass1:    [dynamic]sy.Scored_Hit,
	pass2:    [dynamic]sy.Scored_Hit,
	cands:    [dynamic]Resolve_Candidate,
	ranked:   [dynamic]sy.Scored_Hit, // final ranking of the last resolve call

	// Posting-membership probe scratch (zero-alloc)
	probe_docs: [sy.BLOCK_SIZE]u32,
	probe_tfs:  [sy.MAX_FIELDS][sy.BLOCK_SIZE]u16,

	// RM3 open-addressed term table
	rm3_key:     []u32,  // term_id + 1 (0 = empty)
	rm3_acc:     []f64,
	rm3_tf:      []u32,
	rm3_touched: [dynamic]u32, // slots touched this query
	rm3_doc:     [dynamic]u32, // slots touched in the current feedback doc
	rm3_terms:   [R4_RM3_MAX_TERMS]Rm3_Term,
	rm3_m:       int,
	rm3_qt:      [R4_RM3_MAX_TERMS]sy.Query_Term,
	orig_tids:   [R4_MAX_GROUPS * sw.MAX_GROUP_EXPANSIONS]u32,
	orig_n:      int,

	// Assembly scratch
	menu:      [R4_KM_MAX]Menu_Item,
	menu_n:    int,
	qg:        [R4_KM_MAX][R4_MAX_GROUPS]f32,
	sketch:    [R4_KM_MAX][R4_SKETCH_K]u64,
	c1:        [R4_MAX_GROUPS]f32,
	c2:        [R4_PAIR_MAX]f32,
	pair_i:    [R4_PAIR_MAX]u8,
	pair_j:    [R4_PAIR_MAX]u8,
	pair_w:    [R4_PAIR_MAX]f32,
	pair_n:    int,
	q_lit:     [R4_MAX_GROUPS]u64, // query-token literal hashes (G_orig surface)
	q_stem:    [R4_MAX_GROUPS]u64,
	q_lit_n:   int,

	// Tie trigger scratch
	tie_phi:   [R4_TIE_MAX]f32,

	faults:    Resolve_Faults,
	alloc_bytes: u64,
}
