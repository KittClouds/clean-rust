package syve_span

// Ring 3 keeps its logical and physical additions outside the frozen Ring 2
// index. The four lower-ring packages are dependencies, not copied kernels.

import sy  "../../syve/src"
import sw  "../../syve-weave/src"
import ph  "../../pharos-substrate/src"
import df  "../../dragonfly-spanner/src"

MAX_SPAN_GROUPS :: sw.MAX_WEAVE_GROUPS
MAX_SPAN_EXPS   :: sw.MAX_GROUP_EXPANSIONS
MAX_QUANTA      :: 64
BODY_FIELD      :: sy.MAX_FIELDS - 1
R3_POOL_DEPTH   :: 128
R3_BETA_QUANTUM :: f32(0.20)
R3_BETA_SPANNER :: f32(0.20)

Span_Doc_Input :: struct {
	index_doc: sw.Weave_Doc_Input,
	fields:    [sy.MAX_FIELDS]ph.Text_Handle,
}

Quantum_Mask :: struct {
	term_id: u32,
	mask:    u64,
}

Quantum_Span :: struct {
	handle:  ph.Text_Handle,
	quantum: u8,
	field:   u8,
}

Quantum_Doc :: struct {
	ext_doc_id:   u32,
	quantum_count:u8,
	body_quanta:  u8,
	masks:        [dynamic]Quantum_Mask,
	spans:        [dynamic]Quantum_Span,
}

Quantum_Sidecar :: struct {
	long_docs:  [dynamic]Quantum_Doc,
	long_by_id: map[u32]u32,
	logical_bytes: u64,
	capacity_bytes: u64,
}

Quantum_Build_Status :: enum u8 {
	Ok = 0,
	Invalid_Source,
	Structural_Parse_Failed,
	Duplicate_Document,
}

Span_Init_Status :: enum u8 {
	Ok = 0,
	Invalid_Capacity,
	Spanner_Compile_Failed,
}

Span_Source_Binding :: struct {
	ext_doc_id: u32,
	fields:     [sy.MAX_FIELDS]ph.Text_Handle,
	// Caller-owned Pharos structures, one per source field. Keeping these
	// outside the Ring 3 sidecar avoids retaining duplicate structure for short
	// documents. The body-only pointer is a compatibility fallback for older
	// callers; new bindings should populate field_structures.
	field_structures: [sy.MAX_FIELDS]^ph.Structural_Substrate,
	structure: ^ph.Structural_Substrate,
}

Span_Index :: struct {
	weave:   sw.Weave_Index,
	quantum: Quantum_Sidecar,
}

Quantum_Score :: struct {
	phi:          f32,
	conc1p:       f32,
	conc2p:       f32,
	q_sdm:        f32,
	winner_first: u8,
	winner_second:u8,
	matched_groups:u16,
}

Certificate_Scope :: enum u8 {
	Invalid = 0,
	Pool_Exact = 2,
	Corpus_Exact = 1,
}

Scalar_Search_Certificate :: struct {
	scope:                 Certificate_Scope,
	pool_depth:            u16,
	spanner_evals_done:    u16,
	remaining_corpus_ub:   f32,
	kth_score:             f32,
	query_universe_docs:   u32,
}

Span_Candidate :: struct {
	hit:       sy.Scored_Hit,
	positive:  f32,
	prior:     f32,
	winners: Quantum_Score,
	phi_q:     f32,
	phi_s:     f32,
	upper_3b:  f32,
	spanner_done: bool,
}

Span_Query_Term :: struct {
	term_id:  u32,
	group_id: u8,
}

Span_Group_Set :: struct {
	lo: u64,
	hi: u64,
}

Span_Token_Groups :: struct {
	lo: u64,
	hi: u64,
}

Span_Structural_Score :: struct {
	span_tightness: f32,
	role_order:     f32,
	exact_phrase:   f32,
	passive_found:  bool,
	matched_groups: u16,
}

Span_Workspace :: struct {
	ring2:      sw.Weave_Workspace,
	candidates: [dynamic]Span_Candidate,
	output:     [dynamic]sy.Scored_Hit,
	alloc_bytes:u64,
	spanner:    df.Program,
	spanner_arena: df.Pattern_Arena,
	spanner_scratch: df.Scratch,
	spanner_matches: df.Matches,
	tokens:     [dynamic]df.Token,
	regions:    [dynamic]df.Region,
	token_groups: [dynamic]Span_Token_Groups,
	group_sets: [dynamic]Span_Group_Set,
	query_terms:[MAX_SPAN_GROUPS * MAX_SPAN_EXPS]Span_Query_Term,
	query_term_count:u16,
	query_order:[MAX_SPAN_GROUPS]u8,
	query_order_count:u16,
	negated: Span_Token_Groups,
	agent_group:u8,
	patient_group:u8,
	query_is_passive:bool,
	spanner_compile_count:u32,
}

Span_Search_Context :: struct {
	diagnostic: ^Quantum_Sidecar,
	sources:      ^ph.Source_Table,
	bindings:     []Span_Source_Binding,
	structures:   []ph.Structural_Substrate,
}

Span_Search_Stats :: struct {
	ring2:              sw.Weave_Search_Stats,
	candidate_pool:     u16,
	quantum_evaluated:  u16,
	spanner_evaluated:  u16,
	pool_truncated:     bool,
	corpus_exact:       bool,
	structural_load_failures:u16,
	unsupported_ablation: bool,
	certificate: Scalar_Search_Certificate,
}

Span_Ablation :: enum u8 {
	R3_0 = 0,
	R3_A = 1,
	R3_B = 2,
	R3_C = 3,
	R3_D = 4,
	R3_P = 5,
}

