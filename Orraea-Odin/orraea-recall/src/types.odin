package orraea_recall

import "core:mem"
import "core:strings"
import om "../../orraea-memory/src"
import bj "../../bionic-jina/src"
import bq "../../bionic-quant/src"
import pg "../../pharos-graph/src"
import pe "../../pharos-eyes/src"
import cn "../../crystallis-ner/src"
import df "../../dragonfly-x/src"

RECALL_REQUEST_CONTRACT :: "orraea.recall.request/v2"
RECALL_PACKET_CONTRACT  :: "orraea.recall.packet/v2"

DEFAULT_TOKENIZER_KIND  :: "heuristic_whitespace_and_chars_estimate_not_model_exact"

Recall_Error :: enum u8 {
	None = 0,
	Invalid_Request,
	Permission_Denied,
	Domain_Not_Found,
	Resource_Not_Found,
	Revision_Not_Found,
	Memory_Failure,
	Plug_Error,
	Organ_Error,
	Generation_Mismatch,
	Incompatible_Backend,
}

Access_Policy :: enum u8 {
	Current_Only = 0,
	Allow_Historical = 1,
}

Output_Profile :: enum u8 {
	Agent_Context = 0,
	Library_Evidence,
	Notebook_Continuity,
	Foxglove_Perspective,
	Lifeboat_Resume,
	Structured_Environment,
	Inspection,
}

output_profile_str :: proc "contextless" (p: Output_Profile) -> string {
	switch p {
	case .Agent_Context:          return "agent_context"
	case .Library_Evidence:       return "library_evidence"
	case .Notebook_Continuity:    return "notebook_continuity"
	case .Foxglove_Perspective:   return "foxglove_perspective"
	case .Lifeboat_Resume:        return "lifeboat_resume"
	case .Structured_Environment: return "structured_environment"
	case .Inspection:             return "inspection"
	}
	return "agent_context"
}

Acquisition_Organ :: enum u8 {
	Direct_Record = 0,
	Contextual_Lexical,
	Raw_Source_Fallback,
	Numerical_Plug,
	Pharos_Exact,
	Pharos_Reverse,
	Pharos_Structural,
	Pharos_Approximate,
	Reality_Graph,
	Registered_Graph,
	Temporal_Index,
	Lifeboat_Capsule,
}

organ_str :: proc "contextless" (o: Acquisition_Organ) -> string {
	switch o {
	case .Direct_Record:       return "direct_record"
	case .Contextual_Lexical:  return "contextual_lexical"
	case .Raw_Source_Fallback: return "raw_source_fallback"
	case .Numerical_Plug:      return "numerical_plug"
	case .Pharos_Exact:        return "pharos_exact"
	case .Pharos_Reverse:      return "pharos_reverse"
	case .Pharos_Structural:   return "pharos_structural"
	case .Pharos_Approximate:  return "pharos_approximate"
	case .Reality_Graph:       return "reality_graph"
	case .Registered_Graph:    return "registered_graph"
	case .Temporal_Index:      return "temporal_index"
	case .Lifeboat_Capsule:    return "lifeboat_capsule"
	}
	return "direct_record"
}

Resolution_Kind :: enum u8 {
	Record = 0,
	Session,
	Sentence_Observation,
	Occurrence,
	Relationship,
	Paragraph_Message,
	Chapter_Region,
}

resolution_kind_str :: proc "contextless" (r: Resolution_Kind) -> string {
	switch r {
	case .Record:               return "record"
	case .Session:              return "session"
	case .Sentence_Observation: return "sentence_observation"
	case .Occurrence:           return "occurrence"
	case .Relationship:         return "relationship"
	case .Paragraph_Message:    return "paragraph_message"
	case .Chapter_Region:       return "chapter_region"
	}
	return "record"
}

default_resolution_for_family :: proc "contextless" (f: om.Family) -> Resolution_Kind {
	#partial switch f {
	case .Source:      return .Session
	case .Observation: return .Sentence_Observation
	case .Identity:    return .Occurrence
	case .Evidential:  return .Relationship
	case:              return .Record
	}
}

Organ_Execution_Status :: enum u8 {
	Executed = 0,
	Skipped_Fast_Path,
	Unavailable,
	Fallback_Raw,
	Degraded_Stale,
}

Recall_Completeness :: enum u8 {
	Complete = 0,
	Partial_Budget_Exhausted,
	Partial_Organ_Unavailable,
	Partial_Stale_Fallback,
	Empty_Authorized_Population,
}

Temporal_Filter :: struct {
	as_of_event_unix_ms:     i64,
	has_as_of_event:         bool,
	as_of_recorded_unix_ms:  i64,
	has_as_of_recorded:      bool,
	as_of_knowledge_unix_ms: i64,
	has_as_of_knowledge:     bool,
	valid_start_unix_ms:     i64,
	has_valid_start:         bool,
	valid_end_unix_ms:       i64,
	has_valid_end:           bool,
	max_disclosure_ordinal:  u64,
	has_max_disclosure:      bool,
	holder_id:               string,
	has_holder_id:           bool,
	include_world_truth:     bool,
	reference_time_unix_ms:  i64,
	has_reference_time:      bool,
	calendar_id:             string,
}

DEFAULT_TEMPORAL_FILTER :: proc "contextless" () -> Temporal_Filter {
	return Temporal_Filter{
		calendar_id = "gregorian",
	}
}

Acquisition_Obligation :: struct {
	obligation_id:       string,
	description:         string,
	required_families:   []om.Family,
	required_identities: []string,
	require_temporal:    bool,
	min_witnesses:       int,
}

Recall_Budgets :: struct {
	max_candidates_per_organ: int,
	max_total_candidates:     int,
	max_graph_hops:           int,
	shortlist_depth:          int,
	enable_lexical:           bool,
	enable_numerical:         bool,
	enable_temporal:          bool,
	enable_graph:             bool,
	enable_pharos_organ:      bool,
	allow_raw_fallback:       bool,
}

DEFAULT_RECALL_BUDGETS :: proc "contextless" () -> Recall_Budgets {
	return Recall_Budgets{
		max_candidates_per_organ = 64,
		max_total_candidates     = 128,
		max_graph_hops           = 2,
		shortlist_depth          = 64,
		enable_lexical           = true,
		enable_numerical         = true,
		enable_temporal          = true,
		enable_graph             = true,
		enable_pharos_organ      = false,
		allow_raw_fallback       = true,
	}
}

Output_Budget :: struct {
	max_items:            int,
	max_bytes:            int,
	has_max_tokens:       bool,
	max_estimated_tokens: int,
	per_source_limit:     int,
	has_per_family_limit: bool,
	per_family_limit:     int,
}

DEFAULT_OUTPUT_BUDGET :: proc "contextless" () -> Output_Budget {
	return Output_Budget{
		max_items        = 24,
		max_bytes        = 32_768,
		per_source_limit = 4,
	}
}

Continuation_Token :: struct {
	cursor_offset:           int,
	domain_id:               string,
	request_digest:          string,
	lexical_generation_id:   string,
	has_lexical_gen:         bool,
	numerical_generation_id: string,
	has_numerical_gen:       bool,
}

Recall_Request :: struct {
	contract_version: string,
	domain_id:        string,
	project_id:       string,
	has_project_id:   bool,
	query_text:       string,
	has_query_text:   bool,
	exact_refs:       []om.Record_Ref,
	exact_keys:       []om.Record_Key,
	families:         []om.Family,
	identities:       []string,
	branch_id:        string,
	has_branch_id:    bool,
	temporal:         Temporal_Filter,
	obligations:      []Acquisition_Obligation,
	access_policy:    Access_Policy,
	budgets:          Recall_Budgets,
	output_budget:    Output_Budget,
	profile:          Output_Profile,
	capsule_ref:      om.Record_Ref, // Used when profile == .Lifeboat_Resume
	rrf_k:            f64,
	continuation:     Continuation_Token,
	has_continuation: bool,
}

simple_recall_request :: proc "contextless" (domain_id: string, query: string) -> Recall_Request {
	return Recall_Request{
		contract_version = RECALL_REQUEST_CONTRACT,
		domain_id        = domain_id,
		query_text       = query,
		has_query_text   = len(query) > 0,
		temporal         = DEFAULT_TEMPORAL_FILTER(),
		access_policy    = .Current_Only,
		budgets          = DEFAULT_RECALL_BUDGETS(),
		output_budget    = DEFAULT_OUTPUT_BUDGET(),
		profile          = .Agent_Context,
		rrf_k            = 60.0,
	}
}

Organ_Contribution :: struct {
	organ:         Acquisition_Organ,
	raw_score:     f64,
	raw_rank:      int,
	generation_id: string,
	has_gen_id:    bool,
	note:          string,
}

Byte_Span :: struct {
	start: u64,
	end:   u64,
}

Recall_Candidate :: struct {
	key:                 om.Record_Key,
	revision_id:         string,
	is_current:          bool,
	branch_id:           string,
	has_branch_id:       bool,
	family:              om.Family,
	lifecycle:           om.Lifecycle,
	resolution:          Resolution_Kind,
	span:                Byte_Span,
	has_span:            bool,
	observation_id:      string,
	has_observation_id:  bool,
	organ:               Acquisition_Organ,
	raw_score:           f64,
	raw_rank:            int,
	fused_rrf_score:     f64,
	generation_id:       string,
	has_gen_id:          bool,
	title:               string,
	speaker_or_author:   string,
	has_speaker:         bool,
	temporal_min:        i64,
	has_temporal_min:    bool,
	temporal_max:        i64,
	has_temporal_max:    bool,
	relationships:       []string,
	contributing_organs: []Organ_Contribution,
}

Query_Hint :: struct {
	kind:          string,
	value:         string,
	inferred:      bool,
	ambiguity:     string,
	has_ambiguity: bool,
}

Prepared_Query :: struct {
	original_query:      string,
	explicit_families:   []om.Family,
	explicit_identities: []string,
	explicit_temporal:   Temporal_Filter,
	hints:               []Query_Hint,
	expanded_terms:      []string,
	parsed_date_lo:      i64,
	parsed_date_hi:      i64,
	has_date_bounds:     bool,
	direct_fast_path:    bool,
}

Organ_Trace_Entry :: struct {
	organ:           Acquisition_Organ,
	status:          Organ_Execution_Status,
	candidate_count: int,
	elapsed_micros:  u64,
	detail:          string,
}

Context_Block :: struct {
	key:                        om.Record_Key,
	revision_id:                string,
	title:                      string,
	family:                     om.Family,
	lifecycle:                  om.Lifecycle,
	is_current:                 bool,
	resolution:                 Resolution_Kind,
	intervals:                  []Byte_Span,
	speaker_or_author:          string,
	has_speaker:                bool,
	temporal_label:             string,
	has_temporal_label:         bool,
	negation_or_correction_flags: []string,
	derived_context_keys:       []string,
	source_excerpt:             string,
	provenance_organs:          []Acquisition_Organ,
	fused_score:                f64,
}

Source_Handle :: struct {
	handle_id:       string,
	reference:       om.Record_Ref,
	byte_ranges:     []Byte_Span,
	total_bytes:     u64,
	has_total_bytes: bool,
}

Acquired_Relationship :: struct {
	relation_id: string,
	kind:        string,
	from:        om.Record_Ref,
	to:          om.Record_Ref,
	rationale:   string,
}

Obligation_Coverage :: struct {
	obligation_id:   string,
	description:     string,
	satisfied:       bool,
	witness_count:   int,
	supporting_refs: []om.Record_Ref,
}

Stage_Loss_Metrics :: struct {
	discovered:                  int,
	exposed_after_eligibility:   int,
	ranked_after_fusion_dedup:   int,
	context_constructed:         int,
	context_fit_before_budget:   int,
	final_delivered:             int,
}

Recall_Packet :: struct {
	contract:           string,
	profile:            Output_Profile,
	prepared_query:     Prepared_Query,
	has_prepared_query: bool,
	ranked_candidates:  []Recall_Candidate,
	context_blocks:     []Context_Block,
	source_handles:     []Source_Handle,
	structured_records: []om.Stored_Record,
	capsule_resume:     om.Stored_Capsule,
	has_capsule_resume: bool,
	relationships:      []Acquired_Relationship,
	obligations:        []Obligation_Coverage,
	stage_metrics:      Stage_Loss_Metrics,
	acquisition_trace:  []Organ_Trace_Entry,
	warnings:           []string,
	rendered_bytes:     int,
	estimated_tokens:   int,
	tokenizer_kind:     string,
	completeness:       Recall_Completeness,
	continuation:       Continuation_Token,
	has_continuation:   bool,
}

// ── Pluggable Lexical Organ VTable + Domain Representation Types ─────────────

Lexical_Doc_Input :: struct {
	ext_doc_id:         u32,
	key:                om.Record_Key,
	revision_id:        string,
	is_current:         bool,
	family:             om.Family,
	lifecycle:          om.Lifecycle,
	access_tier:        om.Access_Tier,
	owner_principal_id: string,
	branch_id:          string,
	has_branch_id:      bool,
	holder_id:          string,
	has_holder_id:      bool,
	is_world_truth:     bool,
	disclosure_ordinal: u64,
	has_disclosure_ord: bool,
	temporal_min:       i64,
	has_temporal_min:   bool,
	temporal_max:       i64,
	has_temporal_max:   bool,
	resolution:         Resolution_Kind,
	span:               Byte_Span,
	title:              string,
	sig_heading:        string,
	contextual_keys:    string,
	body_text:          string,
	speaker_or_author:  string,
	has_speaker:        bool,
	acl_u64:            u64,
}

Lexical_Query :: struct {
	query_text:     string,
	acl_u64:        u64,
	limit:          int,
	require_all_ok: bool,
}

Lexical_Hit :: struct {
	ext_doc_id:  u32,
	key:         om.Record_Key,
	revision_id: string,
	is_current:  bool,
	branch_id:   string,
	has_branch_id: bool,
	family:      om.Family,
	lifecycle:   om.Lifecycle,
	resolution:  Resolution_Kind,
	span:        Byte_Span,
	title:       string,
	speaker:     string,
	has_speaker: bool,
	temporal_min: i64,
	has_tmin:    bool,
	temporal_max: i64,
	has_tmax:    bool,
	score:       f64,
	rank:        int,
}

Lexical_Organ_VTable :: struct {
	name:            proc(ctx: rawptr) -> string,
	generation_id:   proc(ctx: rawptr) -> string,
	apply_delta:     proc(ctx: rawptr, upserts: []Lexical_Doc_Input, deletes: []u64) -> Recall_Error,
	query:           proc(ctx: rawptr, ws: rawptr, q: Lexical_Query, acl_mask: []u64, out: ^[dynamic]Lexical_Hit) -> Recall_Error,
	reset_workspace: proc(ctx: rawptr),
}

// ── Engine, Domain State & Identity Cache ────────────────────────────────────

Identity_Pattern_Entry :: struct {
	canonical_label: string,
	canonical_lower: string,
	alias_raw:       string,
	alias_lower:     string,
	access_tier:     om.Access_Tier,
	owner_id:        string,
	branch_id:       string,
	has_branch_id:   bool,
	record_idx:      int,
}

Identity_Cache :: struct {
	domain_id:          string,
	branch_key:         string,
	commit_watermark:   i64,
	has_automaton:      bool,
	automaton:          df.Automaton,
	entries:            [dynamic]Identity_Pattern_Entry,
	df_scratch:         df.Scratch,
	has_scratch:        bool,
	sqlite_reads_total: u64,
	rebuilds_total:     u64,
}

Indexed_Entry_Meta :: struct {
	ext_doc_id:         u32,
	phys_rev_key:       string,
	domain_id:          string,
	local_id:           string,
	revision_id:        string,
	content_sha256:     string,
	is_current:         bool,
	family:             om.Family,
	lifecycle:          om.Lifecycle,
	access_tier:        om.Access_Tier,
	owner_principal_id: string,
	branch_id:          string,
	has_branch_id:      bool,
	holder_id:          string,
	has_holder_id:      bool,
	is_world_truth:     bool,
	disclosure_ordinal: u64,
	has_disclosure_ord: bool,
	temporal_min:       i64,
	has_temporal_min:   bool,
	temporal_max:       i64,
	has_temporal_max:   bool,
	resolution:         Resolution_Kind,
	span:               Byte_Span,
	title:              string,
	contextual_keys:    string,
	speaker_or_author:  string,
	has_speaker:        bool,
	acl_u64:            u64,
	deleted:            bool,
}

Domain_Recall_State :: struct {
	domain_id:           string,
	identity_cache:      Identity_Cache,
	owner_acl_slots:     map[string]u8, // principal_id -> bit 2..62 (63 shared overflow)
	next_owner_slot:     u8,

	// Indexed lexical entries & pluggable vtable
	lex_docs:            [dynamic]Indexed_Entry_Meta,
	phys_to_lex_ids:     map[string][dynamic]u32,
	next_ext_doc_id:     u32,
	lex_ctx:             rawptr,
	lex_vtable:          Lexical_Organ_VTable,
	has_custom_lex:      bool,
	lex_profile:         string, // "syve-forge-syvf02" (default) or "syve-weave-a020" (fallback)
	syve_adapter_owned:  rawptr, // Owned ^Syve_Forge_Adapter or ^Syve_Weave_Adapter when default is active
	syve_adapter_is_forge: bool,
	active_lex_gen_id:   string,

	// Numerical Cow_Directory + symbol->doc metadata mapping
	has_num_dir:         bool,
	num_dir:             bq.Cow_Directory,
	num_scratch:         bq.Search_Scratch,
	phys_to_file_id:     map[string]u32,
	next_file_id:        u32,
	sym_to_meta_idx:     map[u64]u32,
	active_num_gen_id:   string,
	active_num_space_id: string,
	active_num_producer: string,
	active_num_dim:      u32,

	// Pharos Graph + Eyes (in-process)
	has_graph:           bool,
	graph:               pg.Pharos_Graph,
	graph_scratch:       pg.Traversal_Scratch,
	has_eyes_gen:        bool,
	eyes_gen:            pe.Compiled_Generation,
	eyes_reg:            pe.Authority_Registry,
	eyes_scratch:        pe.Eyes_Scratch,

	// Watermark for sync_domain_deltas
	last_synced_rowid:   i64,
	last_synced_gen_seq: u64,
	allocator:           mem.Allocator,
}

Numerical_Plug_Provider :: struct {
	available:     bool,
	space_id_hex:  string,
	producer_id:   string,
	dimension:     u32,
	config_sha256: string,
	// In-process Odin bionic-jina backends (zero named pipes)
	crystal:       ^bj.Crystal,
	bpe:           ^bj.Bpe_Tokenizer,
	bpe_scratch:   bj.Bpe_Scratch,
	gpu:           ^bj.Gpu_Engine,
	cpu:           ^bj.Cpu_Engine,
	has_gpu:       bool,
	has_cpu:       bool,
	// Optional deterministic/custom callback (used when testing mock spaces/compat)
	embed_proc:    proc(user_data: rawptr, text: string, out_vec: []f32) -> bool,
	user_data:     rawptr,
}

Recall_Engine :: struct {
	store:          ^om.Memory_Store,
	registry:       Backend_Registry,
	policy:         Compatibility_Policy,
	domains:        map[string]^Domain_Recall_State,
	plug:           ^Numerical_Plug_Provider,
	ner_crystal:    ^cn.Crystal,
	ner_gpu:        ^cn.Gpu_Engine,
	ner_cpu:        ^cn.Cpu_Engine,
	ner_scratch:    cn.Ner_Scratch,
	has_ner_gpu:    bool,
	has_ner_cpu:    bool,
	// Telemetry counters
	delta_sync_runs:   u64,
	full_rebuild_runs: u64,
	delta_docs_synced: u64,
	allocator:         mem.Allocator,
}

// ── Ownership Destruction Helpers ────────────────────────────────────────────

destroy_prepared_query :: proc(pq: ^Prepared_Query, allocator := context.allocator) {
	if pq == nil do return
	delete(pq.original_query, allocator)
	delete(pq.explicit_families, allocator)
	for s in pq.explicit_identities do delete(s, allocator)
	delete(pq.explicit_identities, allocator)
	delete(pq.explicit_temporal.holder_id, allocator)
	delete(pq.explicit_temporal.calendar_id, allocator)
	for &h in pq.hints {
		delete(h.kind, allocator)
		delete(h.value, allocator)
		if h.has_ambiguity do delete(h.ambiguity, allocator)
	}
	delete(pq.hints, allocator)
	for s in pq.expanded_terms do delete(s, allocator)
	delete(pq.expanded_terms, allocator)
	pq^ = {}
}

destroy_recall_candidate :: proc(c: ^Recall_Candidate, allocator := context.allocator) {
	if c == nil do return
	om.record_key_destroy(&c.key, allocator)
	delete(c.revision_id, allocator)
	if c.has_branch_id do delete(c.branch_id, allocator)
	if c.has_observation_id do delete(c.observation_id, allocator)
	if c.has_gen_id do delete(c.generation_id, allocator)
	delete(c.title, allocator)
	if c.has_speaker do delete(c.speaker_or_author, allocator)
	for r in c.relationships do delete(r, allocator)
	delete(c.relationships, allocator)
	for &o in c.contributing_organs {
		if o.has_gen_id do delete(o.generation_id, allocator)
		delete(o.note, allocator)
	}
	delete(c.contributing_organs, allocator)
	c^ = {}
}

destroy_recall_packet :: proc(p: ^Recall_Packet, allocator := context.allocator) {
	if p == nil do return
	delete(p.contract, allocator)
	if p.has_prepared_query do destroy_prepared_query(&p.prepared_query, allocator)
	for &c in p.ranked_candidates do destroy_recall_candidate(&c, allocator)
	delete(p.ranked_candidates, allocator)
	for &b in p.context_blocks {
		om.record_key_destroy(&b.key, allocator)
		delete(b.revision_id, allocator)
		delete(b.title, allocator)
		delete(b.intervals, allocator)
		if b.has_speaker do delete(b.speaker_or_author, allocator)
		if b.has_temporal_label do delete(b.temporal_label, allocator)
		for f in b.negation_or_correction_flags do delete(f, allocator)
		delete(b.negation_or_correction_flags, allocator)
		for k in b.derived_context_keys do delete(k, allocator)
		delete(b.derived_context_keys, allocator)
		delete(b.source_excerpt, allocator)
		delete(b.provenance_organs, allocator)
	}
	delete(p.context_blocks, allocator)
	for &h in p.source_handles {
		delete(h.handle_id, allocator)
		om.record_ref_destroy(&h.reference, allocator)
		delete(h.byte_ranges, allocator)
	}
	delete(p.source_handles, allocator)
	for &sr in p.structured_records do om.stored_record_destroy(&sr, allocator)
	delete(p.structured_records, allocator)
	if p.has_capsule_resume do om.stored_capsule_destroy(&p.capsule_resume, allocator)
	for &rel in p.relationships {
		delete(rel.relation_id, allocator)
		delete(rel.kind, allocator)
		om.record_ref_destroy(&rel.from, allocator)
		om.record_ref_destroy(&rel.to, allocator)
		delete(rel.rationale, allocator)
	}
	delete(p.relationships, allocator)
	for &ob in p.obligations {
		delete(ob.obligation_id, allocator)
		delete(ob.description, allocator)
		for &rr in ob.supporting_refs do om.record_ref_destroy(&rr, allocator)
		delete(ob.supporting_refs, allocator)
	}
	delete(p.obligations, allocator)
	for &tr in p.acquisition_trace do delete(tr.detail, allocator)
	delete(p.acquisition_trace, allocator)
	for w in p.warnings do delete(w, allocator)
	delete(p.warnings, allocator)
	delete(p.tokenizer_kind, allocator)
	if p.has_continuation {
		delete(p.continuation.domain_id, allocator)
		delete(p.continuation.request_digest, allocator)
		if p.continuation.has_lexical_gen do delete(p.continuation.lexical_generation_id, allocator)
		if p.continuation.has_numerical_gen do delete(p.continuation.numerical_generation_id, allocator)
	}
	p^ = {}
}

@(private)
clone_optional_str :: #force_inline proc(has: bool, s: string, allocator := context.allocator) -> string {
	return strings.clone(s, allocator) if has else ""
}
