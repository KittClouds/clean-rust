package orraea_memory

import "core:sync"
import kv "../../kitsune-vault/src"

CAPSULE_SCHEMA_ID :: "orraea/capsule-v1"
CAPSULE_FORMAT_ID :: "application/vnd.orraea.capsule+json"
SCHEMA_VERSION    :: i64(5)
MAX_ID_BYTES      :: 512
MAX_LABEL_BYTES   :: 256

// ── Errors ────────────────────────────────────────────────────────────────────

Memory_Error :: enum u8 {
	None = 0,
	Invalid_Input,
	Resource_Already_Exists,
	Resource_Not_Found,
	Revision_Not_Found,
	Revision_Already_Exists,
	Invalid_Expected_Revision_Owner,
	Stale_Revision,
	Idempotency_Conflict,
	Payload_Digest_Collision,
	Relation_Already_Exists,
	Duplicate_Relation,
	Range_Out_Of_Bounds,
	Not_Utf8_Text,
	Invalid_Utf8_Boundary,
	Invalid_Stored_Utf8,
	Unsupported_Schema_Version,
	Clock_Before_Epoch,
	Permission_Denied,
	Typed_Record_Not_Found,
	Typed_Record_Integrity,
	Justification_Cycle,
	Stale_Conflict,
	Capability_Unavailable,
	Vault_Failure,
	Sqlite_Failure,
}

// ── Core Foundation & Governance Enums ────────────────────────────────────────

Domain_Kind :: enum u8 {
	Scientific_Library,
	Scientist_Notebook,
	Foxglove,
	Agent_Memory,
	Generic,
}

Isolation_Mode :: enum u8 {
	Shared_Database,
	Dedicated_Database,
}

Principal_Kind :: enum u8 {
	Human,
	Agent,
	Service,
	Custodian,
}

Member_Role :: enum u8 {
	Owner,
	Custodian,
	Editor,
	Reader,
	Agent,
}

Access_Tier :: enum u8 {
	Private,
	Domain_Shared,
	Sealed,
}

Lifecycle :: enum u8 {
	Working,
	Proposed,
	Verified,
	Governing,
	Withdrawn,
	Superseded,
	Rejected,
}

Family :: enum u8 {
	Governance,
	Source,
	Identity,
	Observation,
	Epistemic,
	Evidential,
	Temporal,
	Experiential,
	Functional,
	Organizational,
	Computational,
	Operational,
	Scientific,
	Collaborative,
	Narrative,
	Spatial,
	Custodial,
	Continuity,
}

ALL_FAMILIES := [18]Family{
	.Governance, .Source, .Identity, .Observation, .Epistemic, .Evidential,
	.Temporal, .Experiential, .Functional, .Organizational, .Computational, .Operational,
	.Scientific, .Collaborative, .Narrative, .Spatial, .Custodial, .Continuity,
}

Temporal_Axis :: enum u8 {
	Event_Valid,
	Observation,
	Recorded,
	Disclosure,
}

Temporal_Precision :: enum u8 {
	Unknown,
	Year,
	Month,
	Day,
	Second,
	Millisecond,
	Chapter,
	Ordinal,
	Interval,
	Custom,
}

Source_Coordinate_Kind :: enum u8 {
	Binary_Bytes,
	Utf8_Bytes,
}

Cross_Domain_Permission :: enum u8 {
	Read_Reference,
	Read_Content,
	Write_Reference,
}

External_Reference_State :: enum u8 {
	Authorized,
	Unresolved,
	Unavailable,
	Revoked,
}

Payload_Storage_Mode :: enum u8 {
	Inline      = 0,
	BC0_Raw     = 1,
	BC0_FastCDC = 2,
}

// ── 18 Typed Families & Family Payloads ───────────────────────────────────────

Governance_Kind    :: enum u8 { Domain, Principal, Scope, Policy, Authority, Grant }
Source_Kind        :: enum u8 { Document, Session, Message, Attachment, Revision }
Identity_Kind      :: enum u8 { Actor, Entity, Alias, Occurrence, Binding }
Observation_Kind   :: enum u8 { Witness, Measurement, Event, Episode }
Epistemic_Kind     :: enum u8 { Claim, Hypothesis, Conflict, Uncertainty, Belief }
Evidence_Kind      :: enum u8 { Evidence_Binding, Justification, Dependency }
Temporal_Kind      :: enum u8 { Valid_Interval, Recorded_Time, Supersession, Calendar }
Experience_Kind    :: enum u8 { Action, Tool_Invocation, Outcome, Feedback }
Functional_Kind    :: enum u8 { Capability, Procedure, Operation_Contract }
Organizational_Kind:: enum u8 { Knowledge_View, Maintained_Page, Collection }
Computational_Kind :: enum u8 { Index_Generation, Graph_Generation, Derived_Artifact }
Operational_Kind   :: enum u8 { Maintenance_Job, Watermark, Checkpoint, Receipt }
Scientific_Kind    :: enum u8 { Campaign, Experiment, Run, Attempt, Qualification, Negative_Result }
Collaborative_Kind :: enum u8 { Notebook_Entry, Annotation, Proposal, Review, Obligation }
Narrative_Kind     :: enum u8 { World, Branch, Canon, Manuscript, Scene, Character_Perspective }
Spatial_Kind       :: enum u8 { Place, Geometry, Containment, Route, Coordinate_System }
Custodial_Kind     :: enum u8 { Authorization, Signature, Promotion, Revocation, Audit_Record }
Continuity_Kind    :: enum u8 {
	Chat_Capsule, Persona_Profile, Working_Identity, Continuity_Item,
	Session_Binding, Checkpoint, Resume_Package, Handoff,
	Capsule_Fork, Capsule_Merge, Retention_Policy,
}

Record_Key :: struct {
	domain_id: string,
	local_id:  string,
}

Record_Ref :: struct {
	key:         Record_Key,
	revision_id: string,
}

Request_Actor :: struct {
	principal_id: string,
	domain_id:    string,
}

Domain_Definition :: struct {
	domain_id:          string,
	kind:               Domain_Kind,
	display_name:       string,
	isolation:          Isolation_Mode,
	policy_version:     u32,
	owner_principal_id: string,
	owner_kind:         Principal_Kind,
	idempotency_key:    string,
	commit_id:          string,
}

Membership_Change :: struct {
	event_id:        string,
	domain_id:       string,
	principal_id:    string,
	principal_kind:  Principal_Kind,
	role:            Member_Role,
	scopes:          []string,
	active:          bool,
	idempotency_key: string,
	commit_id:       string,
}

Cross_Domain_Grant_Change :: struct {
	grant_id:         string,
	source_domain_id: string,
	target_domain_id: string,
	principal_id:     string,
	permission:       Cross_Domain_Permission,
	active:           bool,
	event_id:         string,
}

Family_Data :: struct {
	family:                Family,
	kind_label:            string,

	// Generic / shared fields used across the 18 families (canonical JSON round-trip)
	subject_id:            string,
	has_subject_id:        bool,
	policy_id:             string,
	has_policy_id:         bool,
	scope:                 string,
	has_scope:             bool,
	permissions:           []string,
	rationale:             string,

	media_type:            string,
	external_key:          string,
	has_external_key:      bool,
	source_uri:            string,
	has_source_uri:        bool,
	source_digest:         string,
	has_source_digest:     bool,
	parent_ref:            Record_Ref,
	has_parent_ref:        bool,

	canonical_label:       string,
	namespace:             string,
	aliases:               []string,
	target_ref:            Record_Ref,
	has_target_ref:        bool,
	occurrence_id:         string,
	has_occurrence_id:     bool,

	witness_ref:           Record_Ref,
	has_witness_ref:       bool,
	value:                 string,
	has_value:             bool,
	unit:                  string,
	has_unit:              bool,
	measurement_method:    string,
	has_measurement_method: bool,

	proposition:           string,
	polarity:              string,
	layer:                 string,
	holder:                string,
	has_holder:            bool,
	confidence_millionths: u32,
	has_confidence:        bool,
	disclosure_ordinal:    u64,
	has_disclosure_ord:    bool,

	evidence_ref:          Record_Ref,
	has_evidence_ref:      bool,
	role:                  string,

	axis:                  string,
	calendar_id:           string,
	precision:             string,
	label:                 string,
	has_label:             bool,
	unknown_reason:        string,
	has_unknown_reason:    bool,
	branch_id:             string,
	has_branch_id:         bool,

	actor:                 string,
	action_id:             string,
	has_action_id:         bool,
	tool:                  string,
	has_tool:              bool,
	outcome:               string,
	has_outcome:           bool,
	feedback_ref:          Record_Ref,
	has_feedback_ref:      bool,

	operation_id:          string,
	implementation_id:     string,
	version:               string,
	input_contract:        string,
	output_contract:       string,
	dependencies:          []string,
	authorization_policy:  string,
	resource_requirements: string,

	collection_id:         string,
	has_collection_id:     bool,
	title:                 string,
	view_contract:         string,
	has_view_contract:     bool,
	members:               []Record_Ref,
	maintained_by:         string,
	has_maintained_by:     bool,

	generation_id:         string,
	producer_id:           string,
	configuration_digest:  string,
	supported_operations:  []string,
	input_revisions:       []Record_Ref,

	job_id:                string,
	state:                 string,
	watermark:             string,
	has_watermark:         bool,
	checkpoint_id:         string,
	has_checkpoint_id:     bool,
	receipt_ref:           Record_Ref,
	has_receipt_ref:       bool,
	cursor:                string,
	has_cursor:            bool,

	canonical_key:         string,
	has_canonical_key:     bool,
	program_id:            string,
	has_program_id:        bool,
	campaign_id:           string,
	has_campaign_id:       bool,
	experiment_id:         string,
	has_experiment_id:     bool,
	attempt_id:            string,
	has_attempt_id:        bool,
	status:                string,
	source_manifest_digest: string,
	has_source_manifest:   bool,
	result_digest:         string,
	has_result_digest:     bool,
	negative_reason:       string,
	has_negative_reason:   bool,

	author_id:             string,
	review_state:          string,
	has_review_state:      bool,
	obligation_state:      string,
	has_obligation_state:  bool,
	due_coordinate:        string,
	has_due_coordinate:    bool,

	world_id:              string,
	epistemic_layer:       string,
	story_coordinate:      string,
	has_story_coordinate:  bool,

	coordinate_system:     string,
	geometry_format:       string,
	has_geometry_format:   bool,
	geometry_bytes:        []u8,
	route_from:            Record_Ref,
	has_route_from:        bool,
	route_to:              Record_Ref,
	has_route_to:          bool,

	authority_reference:   string,
	effective_from:        i64,
	has_effective_from:    bool,
	effective_until:       i64,
	has_effective_until:   bool,
	revokes:               string,
	has_revokes:           bool,

	project_id:            string,
	capsule_id:            string,
	curator_principal_id:  string,
	session_id:            string,
	has_session_id:        bool,
	summary:               string,
}

Record_Envelope :: struct {
	schema_version:         u32,
	lifecycle:              Lifecycle,
	access_tier:            Access_Tier,
	owner_principal_id:     string,
	branch_id:              string,
	has_branch_id:          bool,
	title:                  string,
	family_data:            Family_Data,
	authority_evidence:     Record_Ref,
	has_authority_evidence: bool,
	authority_rationale:    string,
	has_authority_rationale: bool,
}

Temporal_Coordinate :: struct {
	coordinate_id:         string,
	axis:                  Temporal_Axis,
	calendar_id:           string,
	precision:             Temporal_Precision,
	lower_bound:           i64,
	has_lower_bound:       bool,
	upper_bound:           i64,
	has_upper_bound:       bool,
	value_label:           string,
	has_value_label:       bool,
	unknown_reason:        string,
	has_unknown_reason:    bool,
	branch_id:             string,
	has_branch_id:         bool,
	disclosure_ordinal:    u64,
	has_disclosure_ord:    bool,
}

Source_Binding :: struct {
	binding_id:      string,
	occurrence_id:   string,
	source:          Record_Ref,
	byte_start:      u64,
	byte_end:        u64,
	coordinate_kind: Source_Coordinate_Kind,
	evidence_role:   string,
}

Memory_Relation_Input :: struct {
	relation_id:   string,
	relation_kind: string,
	from:          Record_Ref,
	to:            Record_Ref,
	rationale:     string,
}

Stored_Memory_Relation :: struct {
	relation_id:       string,
	relation_kind:     string,
	from:              Record_Ref,
	to:                Record_Ref,
	rationale:         string,
	created_commit_id: string,
}

External_Reference_Input :: struct {
	reference_id:          string,
	event_id:              string,
	from:                  Record_Ref,
	target:                Record_Ref,
	permission:            Cross_Domain_Permission,
	authorization_receipt: Record_Ref,
	authorization_digest:  string,
	resolver_id:           string,
	state:                 External_Reference_State,
}

Stored_External_Reference :: struct {
	reference_id:          string,
	event_id:              string,
	target:                Record_Ref,
	permission:            Cross_Domain_Permission,
	authorization_receipt: Record_Ref,
	authorization_digest:  string,
	resolver_id:           string,
	state:                 External_Reference_State,
}

Legacy_Mapping :: struct {
	source_system: string,
	source_key:    string,
	target:        Record_Key,
	status:        string,
	rationale:     string,
}

Record_Mutation :: struct {
	key:                          Record_Key,
	revision_id:                  string,
	expected_current_revision_id: string,
	has_expected_current:         bool,
	format_id:                    string,
	schema_id:                    string,
	payload:                      []u8,
	envelope:                     Record_Envelope,
	source_bindings:              []Source_Binding,
	temporal_coordinates:         []Temporal_Coordinate,
}

Typed_Change_Set :: struct {
	commit_id:           string,
	idempotency_key:     string,
	records:             []Record_Mutation,
	relations:           []Memory_Relation_Input,
	cross_domain_grants: []Cross_Domain_Grant_Change,
	external_references: []External_Reference_Input,
	legacy_mappings:     []Legacy_Mapping,
}

Commit_Receipt :: struct {
	commit_id:         string,
	idempotency_key:   string,
	committed_unix_ms: u64,
	resources_changed: int,
	revisions_created: int,
	relations_created: int,
	replayed:          bool,
}

Stored_Record :: struct {
	key:                  Record_Key,
	revision_id:          string,
	payload_digest:       string,
	payload:              []u8,
	format_id:            string,
	schema_id:            string,
	envelope:             Record_Envelope,
	created_commit_id:    string,
	created_unix_ms:      u64,
	temporal_coordinates: []Temporal_Coordinate,
	source_bindings:      []Source_Binding,
	external_references:  []Stored_External_Reference,
}

Record_Summary :: struct {
	key:           Record_Key,
	revision_id:   string,
	family:        Family,
	lifecycle:     Lifecycle,
	access_tier:   Access_Tier,
	title:         string,
	branch_id:     string,
	has_branch_id: bool,
}

Authority_Event :: struct {
	event_id:           string,
	revision_id:        string,
	prior_state:        string,
	has_prior_state:    bool,
	next_state:         string,
	actor_principal_id: string,
	evidence:           Record_Ref,
	has_evidence:       bool,
	rationale:          string,
	created_commit_id:  string,
}

Record_Inspection :: struct {
	key:                      Record_Key,
	revision_id:              string,
	current_revision_id:      string,
	is_current:               bool,
	family:                   Family,
	record_kind:              string,
	lifecycle:                Lifecycle,
	access_tier:              Access_Tier,
	owner_principal_id:       string,
	branch_id:                string,
	has_branch_id:            bool,
	title:                    string,
	payload_digest:           string,
	payload_length:           u64,
	created_commit_id:        string,
	created_unix_ms:          u64,
	temporal_coordinates:     []Temporal_Coordinate,
	authority_history:        []Authority_Event,
	outgoing_relation_count:  int,
	external_reference_count: int,
}

Revision_Diff :: struct {
	from_ref:            Record_Ref,
	to_ref:              Record_Ref,
	same_payload:        bool,
	from_len:            u64,
	to_len:              u64,
	from_digest:         string,
	to_digest:           string,
	from_lifecycle:      Lifecycle,
	to_lifecycle:        Lifecycle,
	common_prefix_bytes: int,
}

Foxglove_Perspective_Query :: struct {
	domain_id:           string,
	branch_id:           string,
	holder_id:           string,
	has_holder_id:       bool,
	include_world_truth: bool,
	max_chapter:         u64,
	has_max_chapter:     bool,
	limit:               int,
}

Database_Counts :: struct {
	resources: u64,
	revisions: u64,
	payloads:  u64,
	relations: u64,
	commits:   u64,
}

Integrity_Report :: struct {
	sqlite_ok:                  bool,
	foreign_key_violations:     int,
	payload_digest_mismatches:  int,
	invalid_resource_heads:     int,
	schema_version:             i64,
}

// ── Derived Representation Gen Tracking ───────────────────────────────────────

Representation_Kind :: enum u8 {
	Lexical_Context,
	Numerical_TQ4,
	Structural_Region,
	Graph_Projection,
}

Representation_Status :: enum u8 {
	Active,
	Stale,
	Retired,
	Failed,
}

Representation_Generation :: struct {
	generation_id:         string,
	domain_id:             string,
	producer_id:           string,
	representation_kind:   Representation_Kind,
	configuration_digest:  string,
	model_identity_json:   string,
	status:                Representation_Status,
	source_count:          u64,
	entry_count:           u64,
	byte_size:             u64,
	failure_reason:        string,
	has_failure_reason:    bool,
	created_commit_id:     string,
	last_verified_unix_ms: u64,
}

// ── Lifeboats / Continuity Contracts ──────────────────────────────────────────

Capsule_Status :: enum u8 {
	Active,
	Forked,
	Merged,
	Archived,
}

Continuity_Item_Category :: enum u8 {
	Accumulated_Knowledge,
	Active_Hypothesis,
	Disagreement,
	Decision,
	Negative_Result,
	Open_Question,
	Obligation,
	Execution_State,
	Next_Action,
	Collaboration_History,
	Source_Reference,
}

Continuity_Epistemic_Status :: enum u8 {
	Observed_Fact,
	Hypothesis,
	Speculation,
	Personal_Interpretation,
}

Retention_Class :: enum u8 {
	Core,
	Active,
	Reference,
	Transient,
}

Session_Binding_State :: enum u8 {
	Active,
	Detached,
	Abruptly_Terminated,
}

Persona_Profile :: struct {
	communication_style:       string,
	intellectual_dispositions: []string,
	agent_role:                string,
	responsibilities:          []string,
	working_identity:          string,
}

Execution_State :: struct {
	current_focus:        string,
	active_branch:        string,
	has_active_branch:    bool,
	open_questions:       []string,
	next_actions:         []string,
	latest_checkpoint_id: string,
	has_latest_checkpoint: bool,
}

Capsule_Session :: struct {
	session_id:         string,
	principal_id:       string,
	conversation_label: string,
	state:              Session_Binding_State,
}

Capsule_Lineage_Ref :: struct {
	capsule:       Record_Ref,
	relation_kind: string,
	rationale:     string,
}

Continuity_Item :: struct {
	item_id:                string,
	category:               Continuity_Item_Category,
	epistemic_status:       Continuity_Epistemic_Status,
	retention_class:        Retention_Class,
	summary:                string,
	detail:                 string,
	has_detail:             bool,
	rationale:              string,
	has_rationale:          bool,
	protected:              bool,
	retired:                bool,
	retirement_rationale:   string,
	has_retirement_rationale: bool,
	inherited_from:         Record_Ref,
	has_inherited_from:     bool,
	references:             []Record_Ref,
	external_reference_ids: []string,
	supersedes_item_id:     string,
	has_supersedes_item_id: bool,
}

Capsule_Checkpoint_Record :: struct {
	checkpoint_id:      string,
	revision_id:        string,
	commit_id:          string,
	label:              string,
	summary:            string,
	session_id:         string,
	has_session_id:     bool,
	unsaved_state_note: string,
	has_unsaved_note:   bool,
}

Capsule_Retention_Policy :: struct {
	protect_unresolved_obligations: bool,
	protect_core_items:             bool,
	default_resume_budget_bytes:    int,
	has_default_resume_budget:      bool,
}

Capsule_Document :: struct {
	schema_version:          u32,
	capsule_id:              string,
	project_id:              string,
	curator_principal_id:    string,
	collaborator_principals: []string,
	status:                  Capsule_Status,
	archive_rationale:       string,
	has_archive_rationale:   bool,
	persona_profile:         Persona_Profile,
	project_orientation:     string,
	execution_state:         Execution_State,
	attached_sessions:       []Capsule_Session,
	forked_from:             Capsule_Lineage_Ref,
	has_forked_from:         bool,
	merged_from:             []Capsule_Lineage_Ref,
	retention_policy:        Capsule_Retention_Policy,
	items:                   []Continuity_Item,
	checkpoints:             []Capsule_Checkpoint_Record,
}

Capsule_Create_Request :: struct {
	key:                 Record_Key,
	revision_id:         string,
	access_tier:         Access_Tier,
	title:               string,
	document:            Capsule_Document,
	initial_session:     Capsule_Session,
	has_initial_session: bool,
	commit_id:           string,
	idempotency_key:     string,
}

Capsule_List_Request :: struct {
	domain_id:      string,
	project_id:     string,
	has_project_id: bool,
	status:         Capsule_Status,
	has_status:     bool,
	limit:          int,
}

Capsule_Summary :: struct {
	key:                  Record_Key,
	revision_id:          string,
	project_id:           string,
	curator_principal_id: string,
	status:               Capsule_Status,
	access_tier:          Access_Tier,
	title:                string,
	item_count:           int,
	checkpoint_count:     int,
}

Stored_Capsule :: struct {
	key:               Record_Key,
	revision_id:       string,
	lifecycle:         Lifecycle,
	access_tier:       Access_Tier,
	title:             string,
	document:          Capsule_Document,
	created_commit_id: string,
	created_unix_ms:   u64,
	payload_digest:    string,
}

Capsule_Write_Receipt :: struct {
	key:              Record_Key,
	revision_id:      string,
	commit_id:        string,
	replayed:         bool,
	item_count:       int,
	checkpoint_count: int,
}

Capsule_Update_Request :: struct {
	key:                          Record_Key,
	expected_current_revision_id: string,
	revision_id:                  string,
	title:                        string,
	has_title:                    bool,
	access_tier:                  Access_Tier,
	has_access_tier:              bool,
	persona_profile:              Persona_Profile,
	has_persona_profile:          bool,
	project_orientation:          string,
	has_project_orientation:      bool,
	execution_state:              Execution_State,
	has_execution_state:          bool,
	add_collaborators:            []string,
	remove_collaborators:         []string,
	upsert_items:                 []Continuity_Item,
	session_updates:              []Capsule_Session,
	commit_id:                    string,
	idempotency_key:              string,
}

Capsule_Checkpoint_Request :: struct {
	key:                          Record_Key,
	expected_current_revision_id: string,
	revision_id:                  string,
	checkpoint_id:                string,
	label:                        string,
	summary:                      string,
	session:                      Capsule_Session,
	has_session:                  bool,
	execution_state:              Execution_State,
	has_execution_state:          bool,
	unsaved_state_note:           string,
	has_unsaved_state_note:       bool,
	commit_id:                    string,
	idempotency_key:              string,
}

Condense_Rule :: struct {
	item_id:             string,
	condensed_summary:   string,
	preserve_references: []Record_Ref,
	rationale:           string,
}

Retire_Item_Rule :: struct {
	item_id:   string,
	rationale: string,
}

Capsule_Prune_Request :: struct {
	key:                          Record_Key,
	expected_current_revision_id: string,
	revision_id:                  string,
	condense_items:               []Condense_Rule,
	retire_items:                 []Retire_Item_Rule,
	drop_transient_ids:           []string,
	commit_id:                    string,
	idempotency_key:              string,
}

Capsule_Resume_Request :: struct {
	capsule:                 Record_Ref,
	max_bytes:               int,
	has_max_bytes:           bool,
	expand_item_ids:         []string,
	expand_references:       bool,
	reference_excerpt_bytes: int,
}

Resolved_Ref_Status :: enum u8 {
	Current_Authorized,
	Stale_Revision,
	Superseded_Or_Withdrawn,
	Unavailable,
}

Resolved_Ref_View :: struct {
	referenced:              Record_Ref,
	status:                  Resolved_Ref_Status,
	current_revision_id:     string,
	has_current_revision_id: bool,
	title:                   string,
	has_title:               bool,
	lifecycle:               Lifecycle,
	has_lifecycle:           bool,
	expanded_excerpt:        string,
	has_expanded_excerpt:    bool,
}

Resume_Item_View :: struct {
	item_id:                  string,
	category:                 Continuity_Item_Category,
	epistemic_status:         Continuity_Epistemic_Status,
	retention_class:          Retention_Class,
	summary:                  string,
	detail_included:          string,
	has_detail_included:      bool,
	detail_omitted:           bool,
	rationale:                string,
	has_rationale:            bool,
	protected:                bool,
	retired:                  bool,
	retirement_rationale:     string,
	has_retirement_rationale: bool,
	inherited_from:           Record_Ref,
	has_inherited_from:       bool,
	references:               []Resolved_Ref_View,
	external_reference_ids:   []string,
}

Omitted_Continuity_Item :: struct {
	item_id:          string,
	category:         Continuity_Item_Category,
	retention_class:  Retention_Class,
	epistemic_status: Continuity_Epistemic_Status,
	reason:           string,
}

Resume_Package :: struct {
	capsule:                            Record_Ref,
	project_id:                         string,
	curator_principal_id:               string,
	status:                             Capsule_Status,
	persona_profile:                    Persona_Profile,
	project_orientation:                string,
	execution_state:                    Execution_State,
	latest_checkpoint:                  Capsule_Checkpoint_Record,
	has_latest_checkpoint:              bool,
	attached_sessions:                  []Capsule_Session,
	items:                              []Resume_Item_View,
	omitted_items:                      []Omitted_Continuity_Item,
	warnings:                           []string,
	estimated_bytes:                    int,
	max_bytes:                          int,
	has_max_bytes:                      bool,
	budget_respected:                   bool,
	authority_disposition:              string,
	model_instance_continuity_asserted: bool,
	can_grant_permissions:              bool,
	can_override_host_instructions:     bool,
}

Capsule_Fork_Request :: struct {
	source:                   Record_Ref,
	target_key:               Record_Key,
	target_revision_id:       string,
	title:                    string,
	has_title:                bool,
	curator_principal_id:     string,
	has_curator_principal_id: bool,
	rationale:                string,
	initial_session:          Capsule_Session,
	has_initial_session:      bool,
	commit_id:                string,
	idempotency_key:          string,
}

Merge_Resolution_Choice :: enum u8 {
	Keep_Target,
	Take_Source,
}

Merge_Conflict_Resolution :: struct {
	item_id: string,
	choice:  Merge_Resolution_Choice,
}

Capsule_Merge_Request :: struct {
	target_key:                  Record_Key,
	expected_target_revision_id: string,
	new_target_revision_id:      string,
	source_capsule:              Record_Ref,
	include_item_ids:            []string,
	has_include_item_ids:        bool,
	conflict_resolutions:        []Merge_Conflict_Resolution,
	rationale:                   string,
	commit_id:                   string,
	idempotency_key:             string,
}

Capsule_Archive_Request :: struct {
	key:                          Record_Key,
	expected_current_revision_id: string,
	revision_id:                  string,
	rationale:                    string,
	commit_id:                    string,
	idempotency_key:              string,
}

// ── Living Mind Types ─────────────────────────────────────────────────────────

Dependency_Role :: enum u8 {
	Consumed,
	Cited,
	Retrieved,
	Presented,
	Required,
	Optional,
	Alternative,
	Negative_Absence,
}

Pin_Mode :: enum u8 {
	Immutable_Revision,
	Current_Head,
	Scope_Population,
}

Dependency_Edge_Record :: struct {
	edge_id:                string,
	domain_id:              string,
	dependent_kind:         string,
	dependent_key:          Record_Key,
	dependent_revision_id:  string,
	dep_role:               Dependency_Role,
	pin_mode:               Pin_Mode,
	target_key:             Record_Key,
	has_target_key:         bool,
	target_revision_id:     string,
	has_target_revision_id: bool,
	target_domain_scope:    string,
	has_target_domain_scope: bool,
	target_family:          Family,
	has_target_family:      bool,
	negative_predicate:     string,
	has_negative_predicate: bool,
	expected_absence_count: i64,
	has_expected_absence:   bool,
	policy_version:         i64,
	active:                 bool,
	created_commit_id:      string,
}

Maintenance_State :: enum u8 {
	Current,
	Stale,
	Revalidation_Required,
	Unavailable,
	Withdrawn,
	Historical,
	Invalid,
}

Evidential_State :: enum u8 {
	Supported,
	Refuted,
	Both_Supported_And_Refuted,
	Unknown,
}

Maintained_Artifact_Record :: struct {
	artifact_key:          string,
	domain_id:             string,
	key:                   Record_Key,
	revision_id:           string,
	artifact_kind:         string,
	maintenance_state:     Maintenance_State,
	evidential_state:      Evidential_State,
	has_evidential_state:  bool,
	stale_reason:          string,
	has_stale_reason:      bool,
	input_digest:          string,
	access_tier:           Access_Tier,
	owner_principal_id:    string,
	branch_id:             string,
	has_branch_id:         bool,
	holder_id:             string,
	has_holder_id:         bool,
	disclosure_ordinal:    u64,
	has_disclosure_ord:    bool,
	updated_unix_ms:       u64,
	commit_id:             string,
}

Maintenance_Job_Status :: enum u8 {
	Pending,
	Running,
	Completed,
	Failed,
	Cancelled,
	Uncertain_Side_Effect,
}

Maintenance_Job_Record :: struct {
	job_id:                  string,
	domain_id:               string,
	operation_kind:          string,
	trigger_key:             Record_Key,
	has_trigger_key:         bool,
	trigger_revision_id:     string,
	has_trigger_revision_id: bool,
	input_bindings_json:     string,
	scope_json:              string,
	status:                  Maintenance_Job_Status,
	attempt_count:           u32,
	idempotency_key:         string,
	watermark_unix_ms:       u64,
	receipt_json:            string,
	has_receipt_json:        bool,
	error_detail:            string,
	has_error_detail:        bool,
	created_unix_ms:         u64,
	updated_unix_ms:         u64,
}

Side_Effect_Class :: enum u8 {
	Pure_Read_Only,
	Derived_Domain_Write,
	External_Uncertain,
}

Functional_Exec_Status :: enum u8 {
	Succeeded,
	Reused,
	Failed,
	Denied,
	Unavailable,
	Incompatible,
	Uncertain,
}

Functional_Execution_Record :: struct {
	execution_id:      string,
	domain_id:         string,
	capability_id:     string,
	capability_version: string,
	implementation_id: string,
	input_digest:      string,
	dependency_digest: string,
	reusable:          bool,
	side_effect_class: Side_Effect_Class,
	status:            Functional_Exec_Status,
	output_ref:        Record_Ref,
	has_output_ref:    bool,
	receipt_json:      string,
	created_unix_ms:   u64,
}

Reusable_Execution_Query :: struct {
	domain_id:          string,
	capability_id:      string,
	capability_version: string,
	implementation_id:  string,
	input_digest:       string,
	dependency_digest:  string,
}

// Consolidation types
Assertion_Polarity :: enum u8 { Positive, Explicit_Denial }
Assertion_Modality :: enum u8 { Established, Hypothetical, Quoted }
Consolidation_Intent :: enum u8 {
	Auto_Correspondence,
	Explicit_Correction,
	Explicit_Supersession,
	Explicit_Refinement,
	Explicit_Withdrawal,
	Force_Unresolved,
}
Consolidation_Outcome :: enum u8 {
	Duplicate,
	Restatement,
	Additional_Witness,
	New_Observation,
	Refinement,
	Supersession,
	Conflict,
	Withdrawal,
	Unresolved,
	Unavailable,
}

Observation_Correspondence_Key :: struct {
	scope:              string,
	identity_label:     string,
	role:               string,
	predicate:          string,
	value:              string,
	polarity:           Assertion_Polarity,
	modality:           Assertion_Modality,
	branch_id:          string,
	has_branch_id:      bool,
	holder_id:          string,
	has_holder_id:      bool,
	disclosure_ordinal: u64,
	has_disclosure_ord: bool,
}

Observation_Input :: struct {
	local_id:               string,
	title:                  string,
	statement_text:         string,
	correspondence:         Observation_Correspondence_Key,
	access_tier:            Access_Tier,
	source_ref:             Record_Ref,
	has_source_ref:         bool,
	source_span_start:      u64,
	source_span_end:        u64,
	has_source_span:        bool,
	witness_origin_id:      string,
	event_valid_start_ms:   i64,
	has_event_valid_start:  bool,
	event_valid_end_ms:     i64,
	has_event_valid_end:    bool,
	observed_unix_ms:       i64,
	recorded_unix_ms:       i64,
	intent:                 Consolidation_Intent,
	target_ref:             Record_Ref,
	has_target_ref:         bool,
	authority_evidence:     Record_Ref,
	has_authority_evidence: bool,
	rationale:              string,
	idempotency_key:        string,
}

Consolidation_Receipt :: struct {
	receipt_id:                string,
	domain_id:                 string,
	outcome:                   Consolidation_Outcome,
	resulting_ref:             Record_Ref,
	has_resulting_ref:         bool,
	matched_existing_refs:     []Record_Ref,
	preserved_historical_refs: []Record_Ref,
	conflict_refs:             []Record_Ref,
	detail:                    string,
	elapsed_micros:            u64,
}

// Epistemic & Justification types
Justification_Polarity :: enum u8 { Supports, Opposes }

Premise_Binding_Input :: struct {
	target:   Record_Ref,
	role:     Dependency_Role,
	pin_mode: Pin_Mode,
}

Negative_Dependency_Spec :: struct {
	scope_tag:       string,
	target_family:   Family,
	has_target_family: bool,
	predicate:       string,
	excluded_marker: string,
	expected_count:  i64,
	policy_version:  i64,
}

Justification_Group_Input :: struct {
	justification_local_id: string,
	polarity:               Justification_Polarity,
	access_tier:            Access_Tier,
	title:                  string,
	premises:               []Premise_Binding_Input,
	cited_claims:           []Record_Ref,
	negative_deps:          []Negative_Dependency_Spec,
	rationale:              string,
}

Negative_Absence_State :: enum u8 {
	Verified_Absent,
	Invalidated_By_Record,
	Incomplete_Or_Unavailable,
	Permission_Denied,
}

Negative_Check_Result :: struct {
	predicate: string,
	state:     Negative_Absence_State,
}

Justification_Evaluation :: struct {
	justification_ref:            Record_Ref,
	polarity:                     Justification_Polarity,
	active:                       bool,
	active_premises:              int,
	missing_or_withdrawn_premises: []Record_Ref,
	negative_checks:              []Negative_Check_Result,
}

Claim_Evaluation_Report :: struct {
	claim_ref:                 Record_Ref,
	evidential_state:          Evidential_State,
	maintenance_state:         Maintenance_State,
	lifecycle:                 Lifecycle,
	justification_groups:      []Justification_Evaluation,
	affected_dependents_count: int,
	input_digest:              string,
}

Revalidation_Receipt :: struct {
	trigger_key:            Record_Key,
	dirty_keys:             []Record_Key,
	recomputed_claims:      []Claim_Evaluation_Report,
	stale_marked_artifacts: []string,
	oracle_agreement:       bool,
	elapsed_micros:         u64,
}

// Views
View_Template_Kind :: enum u8 {
	Scientific_Library_Campaign,
	Scientist_Notebook_Workspace,
	Foxglove_Perspective_View,
	Agent_Memory_Profile,
	Lifeboat_Project_View,
}

View_Domain_Template :: struct {
	kind:                   View_Template_Kind,
	campaign_id:            string,
	has_campaign_id:        bool,
	author_filter:          string,
	has_author_filter:      bool,
	branch_id:              string,
	holder_id:              string,
	has_holder_id:          bool,
	max_disclosure_ordinal: u64,
	has_max_disclosure:     bool,
	include_world_truth:    bool,
	include_historical:     bool,
	project_id:             string,
}

View_Definition :: struct {
	view_local_id:               string,
	title:                       string,
	template:                    View_Domain_Template,
	audience_access_tier:        Access_Tier,
	families:                    []Family,
	max_items:                   int,
	include_supporting_evidence: bool,
}

View_Entry_Item :: struct {
	reference:          Record_Ref,
	family:             Family,
	lifecycle:          Lifecycle,
	title:              string,
	owner_principal_id: string,
	is_current:         bool,
	summary_snippet:    string,
	relation_count:     int,
}

Lifecycle_Count :: struct {
	lifecycle: string,
	count:     int,
}

Materialized_View_Payload :: struct {
	view_id:                        string,
	domain_id:                      string,
	definition:                     View_Definition,
	construction_implementation_id: string,
	input_digest:                   string,
	item_count:                     int,
	counts_by_lifecycle:            []Lifecycle_Count,
	items:                          []View_Entry_Item,
	rendered_text:                  string,
}

View_Read_Result :: struct {
	view_ref:          Record_Ref,
	maintenance_state: Maintenance_State,
	current_ready:     bool,
	payload:           Materialized_View_Payload,
	elapsed_micros:    u64,
}

// Capabilities & Procedures
Native_Operation_Kind :: enum u8 {
	Manifest_Integrity_Verify,
	Derived_Report_Build,
	Claim_Revalidation_Op,
	View_Refresh_Op,
}

Capability_Registration :: struct {
	local_id:              string,
	revision_id:           string,
	operation_id:          string,
	implementation_id:     string,
	version:               string,
	native_op:             Native_Operation_Kind,
	access_tier:           Access_Tier,
	allowed_domain_scopes: []string,
	side_effect_class:     Side_Effect_Class,
	reusable:              bool,
	input_schema_tag:      string,
	output_schema_tag:     string,
	known_limitations:     []string,
}

Capability_Invocation_Input :: struct {
	capability_ref:      Record_Ref,
	expected_schema_tag: string,
	input_refs:          []Record_Ref,
	output_local_id:     string,
	has_output_local_id: bool,
	idempotency_key:     string,
	allow_reuse:         bool,
}

Capability_Check_Outcome :: enum u8 {
	Applicable_And_Authorized,
	Incompatible,
	Unauthorized,
	Unavailable,
}

Capability_Check_Report :: struct {
	capability_ref: Record_Ref,
	outcome:        Capability_Check_Outcome,
	reason:         string,
}

Execution_Disposition :: enum u8 {
	Executed_Fresh,
	Reused_Cached,
	Denied_Or_Incompatible,
}

Verified_Artifact_Hash :: struct {
	local_id: string,
	digest:   string,
	bytes:    int,
}

Capability_Invocation_Outcome :: struct {
	execution_id:      string,
	disposition:       Execution_Disposition,
	status:            Functional_Exec_Status,
	output_ref:        Record_Ref,
	has_output_ref:    bool,
	input_digest:      string,
	dependency_digest: string,
	verified_hashes:   []Verified_Artifact_Hash,
	elapsed_micros:    u64,
	detail:            string,
}

Procedure_Step :: struct {
	step_id:             string,
	capability_ref:      Record_Ref,
	expected_schema_tag: string,
	halt_on_failure:     bool,
}

Procedure_Spec :: struct {
	procedure_id: string,
	title:        string,
	version:      string,
	steps:        []Procedure_Step,
}

// Experiences, Tasks & Maintenance
Experience_Outcome_Class :: enum u8 { Succeeded, Partial, Failed, Denied, Abandoned }

Experience_Input :: struct {
	local_id:                string,
	revision_id:             string,
	kind:                    Experience_Kind,
	title:                   string,
	action_id:               string,
	has_action_id:           bool,
	tool:                    string,
	has_tool:                bool,
	outcome_class:           Experience_Outcome_Class,
	outcome_summary:         string,
	failure_or_warning_note: string,
	has_failure_note:        bool,
	raw_trace_refs:          []Record_Ref,
	task_ref:                Record_Ref,
	has_task_ref:            bool,
	related_refs:            []Record_Ref,
	access_tier:             Access_Tier,
	metadata_tags:           []string,
}

Experience_Stored_Payload :: struct {
	kind:                    Experience_Kind,
	actor_principal_id:      string,
	action_id:               string,
	has_action_id:           bool,
	tool:                    string,
	has_tool:                bool,
	outcome_class:           Experience_Outcome_Class,
	outcome_summary:         string,
	failure_or_warning_note: string,
	has_failure_note:        bool,
	raw_trace_refs:          []Record_Ref,
	task_ref:                Record_Ref,
	has_task_ref:            bool,
	related_refs:            []Record_Ref,
	metadata_tags:           []string,
	recorded_unix_ms:        u64,
}

Experience_Inspect_View :: struct {
	reference:   Record_Ref,
	lifecycle:   Lifecycle,
	access_tier: Access_Tier,
	title:       string,
	payload:     Experience_Stored_Payload,
}

Task_Status :: enum u8 {
	Pending,
	Active,
	Blocked,
	Suspended,
	Completed,
	Failed,
	Cancelled,
}

Task_Blocker :: struct {
	blocker_id:          string,
	reason:              string,
	target_ref:          Record_Ref,
	has_target_ref:      bool,
	resolved:            bool,
	resolution_note:     string,
	has_resolution_note: bool,
}

Task_Checkpoint :: struct {
	checkpoint_id:   string,
	summary:         string,
	cursor:          string,
	has_cursor:      bool,
	updated_unix_ms: u64,
}

Task_Dependency_Spec :: struct {
	target_ref: Record_Ref,
	role:       Dependency_Role,
	pin_mode:   Pin_Mode,
}

Task_State_Payload :: struct {
	task_id:                        string,
	title:                          string,
	objective:                      string,
	owner_principal_id:             string,
	project_id:                     string,
	has_project_id:                 bool,
	status:                         Task_Status,
	blockers:                       []Task_Blocker,
	dependencies:                   []Task_Dependency_Spec,
	checkpoints:                    []Task_Checkpoint,
	completion_evidence:            []Record_Ref,
	cancellation_or_failure_reason: string,
	has_reason:                     bool,
	due_coordinate:                 string,
	has_due_coordinate:             bool,
	access_tier:                    Access_Tier,
	updated_unix_ms:                u64,
}

Task_Create_Input :: struct {
	local_id:           string,
	revision_id:        string,
	title:              string,
	objective:          string,
	project_id:         string,
	has_project_id:     bool,
	due_coordinate:     string,
	has_due_coordinate: bool,
	access_tier:        Access_Tier,
	dependencies:       []Task_Dependency_Spec,
}

Task_Resume_Report :: struct {
	task_ref:           Record_Ref,
	state:              Task_State_Payload,
	stale_dependencies: []string,
	active_blockers:    []Task_Blocker,
	can_proceed:        bool,
}

Task_History_Entry :: struct {
	revision_id:     string,
	status:          Task_Status,
	checkpoints:     int,
	blockers:        int,
	reason:          string,
	has_reason:      bool,
	updated_unix_ms: u64,
}

Lifeboat_Recruitment_Report :: struct {
	resume_package:           Resume_Package,
	persona_preserved:        bool,
	active_tasks:             []Task_State_Payload,
	stale_views:              []Maintained_Artifact_Record,
	pending_maintenance_jobs: int,
	warnings:                 []string,
	elapsed_micros:           u64,
}

Maintenance_Op_Kind :: enum u8 {
	Claim_Revalidation,
	View_Refresh,
	Source_Ingestion_Reconcile,
	Capability_Receipt_Verify,
}

Maintenance_Operation :: struct {
	kind:                    Maintenance_Op_Kind,
	target_key:              Record_Key,
	view_local_id:           string,
	expected_prior_rev:      string,
	has_expected_prior_rev:  bool,
	scope_tag:               string,
	execution_id:            string,
}

Maintenance_Tick_Options :: struct {
	max_jobs:                        int,
	expected_watermark_unix_ms:      u64,
	has_expected_watermark:          bool,
	simulate_crash_before_commit_id: string,
	has_simulate_crash_id:           bool,
}

Maintenance_Tick_Report :: struct {
	processed:               int,
	completed:               int,
	failed:                  int,
	uncertain_side_effects:  int,
	skipped_budget:          int,
	prior_watermark_unix_ms: u64,
	new_watermark_unix_ms:   u64,
	job_ids:                 []string,
	elapsed_micros:          u64,
}

// ── Store Configuration, Prepared-Statement Cache & In-Memory Reverse Adjacency ─

Memory_Config :: struct {
	store_root:            string,
	pack_target_bytes:     u64,
	cdc_threshold_bytes:   u64,
	inline_threshold_bytes: u64, // Default 0 -> evict ALL non-empty payloads to BC0 .kpak!
	sync_mode:             kv.Sync_Mode,
	read_only_sealed:      bool,
}

DEFAULT_MEMORY_CONFIG :: proc(store_root: string) -> Memory_Config {
	return Memory_Config{
		store_root             = store_root,
		pack_target_bytes      = kv.DEFAULT_PACK_TARGET,
		cdc_threshold_bytes    = kv.DEFAULT_CDC_THRESHOLD,
		inline_threshold_bytes = 0,
		sync_mode              = .Full,
		read_only_sealed       = true,
	}
}

Stmt_Cache :: struct {
	check_idempotency:     ^kv.SQLite3_Stmt,
	insert_commit_log:     ^kv.SQLite3_Stmt,
	get_resource_head:     ^kv.SQLite3_Stmt,
	lookup_payload_sha256: ^kv.SQLite3_Stmt,
	insert_payload_meta:   ^kv.SQLite3_Stmt,
	read_typed_meta:       ^kv.SQLite3_Stmt,
	read_typed_access:     ^kv.SQLite3_Stmt,
	read_rev_payload_meta: ^kv.SQLite3_Stmt,
	active_member_role:    ^kv.SQLite3_Stmt,
	domain_kind_mode:      ^kv.SQLite3_Stmt,
	cross_domain_grant:    ^kv.SQLite3_Stmt,
	read_maintained:       ^kv.SQLite3_Stmt,
}

Cached_Dep_Edge :: struct {
	edge_id:                 string,
	domain_id:               string,
	dependent_kind:          string,
	dependent_phys:          string,
	dependent_domain:        string,
	dependent_local:         string,
	dependent_revision_id:   string,
	dep_role:                Dependency_Role,
	pin_mode:                Pin_Mode,
	target_phys:             string,
	has_target_key:          bool,
	target_domain:           string,
	target_local:            string,
	target_revision_id:      string,
	has_target_revision_id:  bool,
	target_domain_scope:     string,
	has_target_domain_scope: bool,
	target_family:           Family,
	has_target_family:       bool,
	negative_predicate:      string,
	has_negative_predicate:  bool,
	expected_absence_count:  i64,
	has_expected_absence:    bool,
	policy_version:          i64,
	active:                  bool,
	created_commit_id:       string,
}

Reverse_Dep_Index :: struct {
	edges:          [dynamic]Cached_Dep_Edge,
	edge_id_to_idx: map[string]int,
	by_target_phys: map[string][dynamic]int,
	by_dep_phys:    map[string][dynamic]int,
	neg_by_scope:   map[string][dynamic]int,
}

Memory_Store :: struct {
	cfg:          Memory_Config,
	db_path:      string,
	db:           ^kv.SQLite3_DB,
	vault:        ^kv.Vault,
	read_sess:    kv.Read_Session,
	stmts:        Stmt_Cache,
	rev_adj:      Reverse_Dep_Index,
	rw_lock:      sync.RW_Mutex,
	scratch_buf:  [dynamic]u8,
	alloc_mode_initialized: bool,
}

// ── String/Enum Conversion Helpers ────────────────────────────────────────────

domain_kind_str :: proc "contextless" (k: Domain_Kind) -> string {
	switch k {
	case .Scientific_Library: return "scientific_library"
	case .Scientist_Notebook: return "scientist_notebook"
	case .Foxglove:           return "foxglove"
	case .Agent_Memory:       return "agent_memory"
	case .Generic:            return "generic"
	}
	return "generic"
}

domain_kind_parse :: proc "contextless" (s: string) -> (Domain_Kind, bool) {
	switch s {
	case "scientific_library": return .Scientific_Library, true
	case "scientist_notebook": return .Scientist_Notebook, true
	case "foxglove":           return .Foxglove, true
	case "agent_memory":       return .Agent_Memory, true
	case "generic":            return .Generic, true
	}
	return .Generic, false
}

isolation_mode_str :: proc "contextless" (m: Isolation_Mode) -> string {
	switch m {
	case .Shared_Database:    return "shared_database"
	case .Dedicated_Database: return "dedicated_database"
	}
	return "shared_database"
}

isolation_mode_parse :: proc "contextless" (s: string) -> (Isolation_Mode, bool) {
	switch s {
	case "shared_database":    return .Shared_Database, true
	case "dedicated_database": return .Dedicated_Database, true
	}
	return .Shared_Database, false
}

principal_kind_str :: proc "contextless" (k: Principal_Kind) -> string {
	switch k {
	case .Human:     return "human"
	case .Agent:     return "agent"
	case .Service:   return "service"
	case .Custodian: return "custodian"
	}
	return "agent"
}

principal_kind_parse :: proc "contextless" (s: string) -> (Principal_Kind, bool) {
	switch s {
	case "human":     return .Human, true
	case "agent":     return .Agent, true
	case "service":   return .Service, true
	case "custodian": return .Custodian, true
	}
	return .Agent, false
}

member_role_str :: proc "contextless" (r: Member_Role) -> string {
	switch r {
	case .Owner:     return "owner"
	case .Custodian: return "custodian"
	case .Editor:    return "editor"
	case .Reader:    return "reader"
	case .Agent:     return "agent"
	}
	return "reader"
}

member_role_parse :: proc "contextless" (s: string) -> (Member_Role, bool) {
	switch s {
	case "owner":     return .Owner, true
	case "custodian": return .Custodian, true
	case "editor":    return .Editor, true
	case "reader":    return .Reader, true
	case "agent":     return .Agent, true
	}
	return .Reader, false
}

access_tier_str :: proc "contextless" (t: Access_Tier) -> string {
	switch t {
	case .Private:       return "private"
	case .Domain_Shared: return "domain_shared"
	case .Sealed:        return "sealed"
	}
	return "private"
}

access_tier_parse :: proc "contextless" (s: string) -> (Access_Tier, bool) {
	switch s {
	case "private":       return .Private, true
	case "domain_shared": return .Domain_Shared, true
	case "sealed":        return .Sealed, true
	}
	return .Private, false
}

lifecycle_str :: proc "contextless" (l: Lifecycle) -> string {
	switch l {
	case .Working:    return "working"
	case .Proposed:   return "proposed"
	case .Verified:   return "verified"
	case .Governing:  return "governing"
	case .Withdrawn:  return "withdrawn"
	case .Superseded: return "superseded"
	case .Rejected:   return "rejected"
	}
	return "proposed"
}

lifecycle_parse :: proc "contextless" (s: string) -> (Lifecycle, bool) {
	switch s {
	case "working":    return .Working, true
	case "proposed":   return .Proposed, true
	case "verified":   return .Verified, true
	case "governing":  return .Governing, true
	case "withdrawn":  return .Withdrawn, true
	case "superseded": return .Superseded, true
	case "rejected":   return .Rejected, true
	}
	return .Proposed, false
}

family_str :: proc "contextless" (f: Family) -> string {
	switch f {
	case .Governance:     return "governance"
	case .Source:         return "source"
	case .Identity:       return "identity"
	case .Observation:    return "observation"
	case .Epistemic:      return "epistemic"
	case .Evidential:     return "evidential"
	case .Temporal:       return "temporal"
	case .Experiential:   return "experiential"
	case .Functional:     return "functional"
	case .Organizational: return "organizational"
	case .Computational:  return "computational"
	case .Operational:    return "operational"
	case .Scientific:     return "scientific"
	case .Collaborative:  return "collaborative"
	case .Narrative:      return "narrative"
	case .Spatial:        return "spatial"
	case .Custodial:      return "custodial"
	case .Continuity:     return "continuity"
	}
	return "source"
}

family_parse :: proc "contextless" (s: string) -> (Family, bool) {
	switch s {
	case "governance":     return .Governance, true
	case "source":         return .Source, true
	case "identity":       return .Identity, true
	case "observation":    return .Observation, true
	case "epistemic":      return .Epistemic, true
	case "evidential":     return .Evidential, true
	case "temporal":       return .Temporal, true
	case "experiential":   return .Experiential, true
	case "functional":     return .Functional, true
	case "organizational": return .Organizational, true
	case "computational":  return .Computational, true
	case "operational":    return .Operational, true
	case "scientific":     return .Scientific, true
	case "collaborative":  return .Collaborative, true
	case "narrative":      return .Narrative, true
	case "spatial":        return .Spatial, true
	case "custodial":      return .Custodial, true
	case "continuity":     return .Continuity, true
	}
	return .Source, false
}

temporal_axis_str :: proc "contextless" (a: Temporal_Axis) -> string {
	switch a {
	case .Event_Valid: return "event_valid"
	case .Observation: return "observation"
	case .Recorded:    return "recorded"
	case .Disclosure:  return "disclosure"
	}
	return "recorded"
}

temporal_axis_parse :: proc "contextless" (s: string) -> (Temporal_Axis, bool) {
	switch s {
	case "event_valid": return .Event_Valid, true
	case "observation": return .Observation, true
	case "recorded":    return .Recorded, true
	case "disclosure":  return .Disclosure, true
	}
	return .Recorded, false
}

temporal_precision_str :: proc "contextless" (p: Temporal_Precision) -> string {
	switch p {
	case .Unknown:     return "unknown"
	case .Year:        return "year"
	case .Month:       return "month"
	case .Day:         return "day"
	case .Second:      return "second"
	case .Millisecond: return "millisecond"
	case .Chapter:     return "chapter"
	case .Ordinal:     return "ordinal"
	case .Interval:    return "interval"
	case .Custom:      return "custom"
	}
	return "unknown"
}

temporal_precision_parse :: proc "contextless" (s: string) -> (Temporal_Precision, bool) {
	switch s {
	case "unknown":     return .Unknown, true
	case "year":        return .Year, true
	case "month":       return .Month, true
	case "day":         return .Day, true
	case "second":      return .Second, true
	case "millisecond": return .Millisecond, true
	case "chapter":     return .Chapter, true
	case "ordinal":     return .Ordinal, true
	case "interval":    return .Interval, true
	case "custom":      return .Custom, true
	}
	return .Unknown, false
}

cross_domain_perm_str :: proc "contextless" (p: Cross_Domain_Permission) -> string {
	switch p {
	case .Read_Reference:  return "read_reference"
	case .Read_Content:    return "read_content"
	case .Write_Reference: return "write_reference"
	}
	return "read_reference"
}

cross_domain_perm_parse :: proc "contextless" (s: string) -> (Cross_Domain_Permission, bool) {
	switch s {
	case "read_reference":  return .Read_Reference, true
	case "read_content":    return .Read_Content, true
	case "write_reference": return .Write_Reference, true
	}
	return .Read_Reference, false
}

ext_ref_state_str :: proc "contextless" (st: External_Reference_State) -> string {
	switch st {
	case .Authorized:  return "authorized"
	case .Unresolved:  return "unresolved"
	case .Unavailable: return "unavailable"
	case .Revoked:     return "revoked"
	}
	return "unresolved"
}

ext_ref_state_parse :: proc "contextless" (s: string) -> (External_Reference_State, bool) {
	switch s {
	case "authorized":  return .Authorized, true
	case "unresolved":  return .Unresolved, true
	case "unavailable": return .Unavailable, true
	case "revoked":     return .Revoked, true
	}
	return .Unresolved, false
}

capsule_status_str :: proc "contextless" (s: Capsule_Status) -> string {
	switch s {
	case .Active:   return "active"
	case .Forked:   return "forked"
	case .Merged:   return "merged"
	case .Archived: return "archived"
	}
	return "active"
}

capsule_status_parse :: proc "contextless" (s: string) -> (Capsule_Status, bool) {
	switch s {
	case "active":   return .Active, true
	case "forked":   return .Forked, true
	case "merged":   return .Merged, true
	case "archived": return .Archived, true
	}
	return .Active, false
}

session_state_str :: proc "contextless" (s: Session_Binding_State) -> string {
	switch s {
	case .Active:              return "active"
	case .Detached:            return "detached"
	case .Abruptly_Terminated: return "abruptly_terminated"
	}
	return "active"
}

session_state_parse :: proc "contextless" (s: string) -> (Session_Binding_State, bool) {
	switch s {
	case "active":              return .Active, true
	case "detached":            return .Detached, true
	case "abruptly_terminated": return .Abruptly_Terminated, true
	}
	return .Active, false
}

continuity_category_str :: proc "contextless" (c: Continuity_Item_Category) -> string {
	switch c {
	case .Accumulated_Knowledge: return "accumulated_knowledge"
	case .Active_Hypothesis:     return "active_hypothesis"
	case .Disagreement:          return "disagreement"
	case .Decision:              return "decision"
	case .Negative_Result:       return "negative_result"
	case .Open_Question:         return "open_question"
	case .Obligation:            return "obligation"
	case .Execution_State:       return "execution_state"
	case .Next_Action:           return "next_action"
	case .Collaboration_History: return "collaboration_history"
	case .Source_Reference:      return "source_reference"
	}
	return "accumulated_knowledge"
}

continuity_category_parse :: proc "contextless" (s: string) -> (Continuity_Item_Category, bool) {
	switch s {
	case "accumulated_knowledge": return .Accumulated_Knowledge, true
	case "active_hypothesis":     return .Active_Hypothesis, true
	case "disagreement":          return .Disagreement, true
	case "decision":              return .Decision, true
	case "negative_result":       return .Negative_Result, true
	case "open_question":         return .Open_Question, true
	case "obligation":            return .Obligation, true
	case "execution_state":       return .Execution_State, true
	case "next_action":           return .Next_Action, true
	case "collaboration_history": return .Collaboration_History, true
	case "source_reference":      return .Source_Reference, true
	}
	return .Accumulated_Knowledge, false
}

continuity_epistemic_str :: proc "contextless" (e: Continuity_Epistemic_Status) -> string {
	switch e {
	case .Observed_Fact:           return "observed_fact"
	case .Hypothesis:              return "hypothesis"
	case .Speculation:             return "speculation"
	case .Personal_Interpretation: return "personal_interpretation"
	}
	return "observed_fact"
}

continuity_epistemic_parse :: proc "contextless" (s: string) -> (Continuity_Epistemic_Status, bool) {
	switch s {
	case "observed_fact":           return .Observed_Fact, true
	case "hypothesis":              return .Hypothesis, true
	case "speculation":             return .Speculation, true
	case "personal_interpretation": return .Personal_Interpretation, true
	}
	return .Observed_Fact, false
}

retention_class_str :: proc "contextless" (r: Retention_Class) -> string {
	switch r {
	case .Core:      return "core"
	case .Active:    return "active"
	case .Reference: return "reference"
	case .Transient: return "transient"
	}
	return "active"
}

retention_class_parse :: proc "contextless" (s: string) -> (Retention_Class, bool) {
	switch s {
	case "core":      return .Core, true
	case "active":    return .Active, true
	case "reference": return .Reference, true
	case "transient": return .Transient, true
	}
	return .Active, false
}

dep_role_str :: proc "contextless" (r: Dependency_Role) -> string {
	switch r {
	case .Consumed:         return "consumed"
	case .Cited:            return "cited"
	case .Retrieved:        return "retrieved"
	case .Presented:        return "presented"
	case .Required:         return "required"
	case .Optional:         return "optional"
	case .Alternative:      return "alternative"
	case .Negative_Absence: return "negative_absence"
	}
	return "consumed"
}

dep_role_parse :: proc "contextless" (s: string) -> (Dependency_Role, bool) {
	switch s {
	case "consumed":         return .Consumed, true
	case "cited":            return .Cited, true
	case "retrieved":        return .Retrieved, true
	case "presented":        return .Presented, true
	case "required":         return .Required, true
	case "optional":         return .Optional, true
	case "alternative":      return .Alternative, true
	case "negative_absence": return .Negative_Absence, true
	}
	return .Consumed, false
}

pin_mode_str :: proc "contextless" (p: Pin_Mode) -> string {
	switch p {
	case .Immutable_Revision: return "immutable_revision"
	case .Current_Head:       return "current_head"
	case .Scope_Population:   return "scope_population"
	}
	return "current_head"
}

pin_mode_parse :: proc "contextless" (s: string) -> (Pin_Mode, bool) {
	switch s {
	case "immutable_revision": return .Immutable_Revision, true
	case "current_head":       return .Current_Head, true
	case "scope_population":   return .Scope_Population, true
	}
	return .Current_Head, false
}

maintenance_state_str :: proc "contextless" (m: Maintenance_State) -> string {
	switch m {
	case .Current:               return "current"
	case .Stale:                 return "stale"
	case .Revalidation_Required: return "revalidation_required"
	case .Unavailable:           return "unavailable"
	case .Withdrawn:             return "withdrawn"
	case .Historical:            return "historical"
	case .Invalid:               return "invalid"
	}
	return "stale"
}

maintenance_state_parse :: proc "contextless" (s: string) -> (Maintenance_State, bool) {
	switch s {
	case "current":               return .Current, true
	case "stale":                 return .Stale, true
	case "revalidation_required": return .Revalidation_Required, true
	case "unavailable":           return .Unavailable, true
	case "withdrawn":             return .Withdrawn, true
	case "historical":            return .Historical, true
	case "invalid":               return .Invalid, true
	}
	return .Stale, false
}

evidential_state_str :: proc "contextless" (e: Evidential_State) -> string {
	switch e {
	case .Supported:                  return "supported"
	case .Refuted:                    return "refuted"
	case .Both_Supported_And_Refuted: return "both_supported_and_refuted"
	case .Unknown:                    return "unknown"
	}
	return "unknown"
}

evidential_state_parse :: proc "contextless" (s: string) -> (Evidential_State, bool) {
	switch s {
	case "supported":                  return .Supported, true
	case "refuted":                    return .Refuted, true
	case "both_supported_and_refuted": return .Both_Supported_And_Refuted, true
	case "unknown":                    return .Unknown, true
	}
	return .Unknown, false
}

job_status_str :: proc "contextless" (j: Maintenance_Job_Status) -> string {
	switch j {
	case .Pending:               return "pending"
	case .Running:               return "running"
	case .Completed:             return "completed"
	case .Failed:                return "failed"
	case .Cancelled:             return "cancelled"
	case .Uncertain_Side_Effect: return "uncertain_side_effect"
	}
	return "pending"
}

job_status_parse :: proc "contextless" (s: string) -> (Maintenance_Job_Status, bool) {
	switch s {
	case "pending":               return .Pending, true
	case "running":               return .Running, true
	case "completed":             return .Completed, true
	case "failed":                return .Failed, true
	case "cancelled":             return .Cancelled, true
	case "uncertain_side_effect": return .Uncertain_Side_Effect, true
	}
	return .Pending, false
}

side_effect_str :: proc "contextless" (c: Side_Effect_Class) -> string {
	switch c {
	case .Pure_Read_Only:       return "pure_read_only"
	case .Derived_Domain_Write: return "derived_domain_write"
	case .External_Uncertain:   return "external_uncertain"
	}
	return "pure_read_only"
}

side_effect_parse :: proc "contextless" (s: string) -> (Side_Effect_Class, bool) {
	switch s {
	case "pure_read_only":       return .Pure_Read_Only, true
	case "derived_domain_write": return .Derived_Domain_Write, true
	case "external_uncertain":   return .External_Uncertain, true
	}
	return .Pure_Read_Only, false
}

exec_status_str :: proc "contextless" (st: Functional_Exec_Status) -> string {
	switch st {
	case .Succeeded:    return "succeeded"
	case .Reused:       return "reused"
	case .Failed:       return "failed"
	case .Denied:       return "denied"
	case .Unavailable:  return "unavailable"
	case .Incompatible: return "incompatible"
	case .Uncertain:    return "uncertain"
	}
	return "failed"
}

exec_status_parse :: proc "contextless" (s: string) -> (Functional_Exec_Status, bool) {
	switch s {
	case "succeeded":    return .Succeeded, true
	case "reused":       return .Reused, true
	case "failed":       return .Failed, true
	case "denied":       return .Denied, true
	case "unavailable":  return .Unavailable, true
	case "incompatible": return .Incompatible, true
	case "uncertain":    return .Uncertain, true
	}
	return .Failed, false
}

task_status_str :: proc "contextless" (t: Task_Status) -> string {
	switch t {
	case .Pending:   return "pending"
	case .Active:    return "active"
	case .Blocked:   return "blocked"
	case .Suspended: return "suspended"
	case .Completed: return "completed"
	case .Failed:    return "failed"
	case .Cancelled: return "cancelled"
	}
	return "pending"
}

task_status_parse :: proc "contextless" (s: string) -> (Task_Status, bool) {
	switch s {
	case "pending":   return .Pending, true
	case "active":    return .Active, true
	case "blocked":   return .Blocked, true
	case "suspended": return .Suspended, true
	case "completed": return .Completed, true
	case "failed":    return .Failed, true
	case "cancelled": return .Cancelled, true
	}
	return .Pending, false
}

task_status_is_terminal :: proc "contextless" (t: Task_Status) -> bool {
	return t == .Completed || t == .Failed || t == .Cancelled
}

item_is_protected_from_drop :: proc "contextless" (item: Continuity_Item) -> bool {
	return item.protected || item.retention_class == .Core || (item.category == .Obligation && !item.retired)
}
