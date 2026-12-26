package novelty

import "core:crypto/hash"

// ============================================================================
// Enthusiastic Seeker of Novelty — NOVELTY-CHASSIS-a001 Core Types
// Zero floats, zero `do`, zero heap pointers in 64 B ABI structs.
// Socket IDs 0..21 are local planning ordinals from body.json (NEVER new Ocellus slots!).
// ============================================================================

NOV_MAGIC               :: u32(0x4E4F_5631) // "NOV1"
NOV_ABI_VERSION         :: u32(0x0002_0500)
NOV_SCHEMA_VERSION      :: u32(1)
NOV_NUM_FIXED           :: 4
NOV_NUM_SOCKETS         :: 22
NOV_NUM_EYES            :: 11
NOV_PENDING_CAP         :: 16
NOV_INTENT_RING_CAP     :: 64
NOV_TRACE_HASH_SEED     :: u64(0xCBF2_9CE4_8422_2325)

// Local planning ordinals matching body.json exactly (NOT Ocellus_Kind slots!)
Sock_Id :: enum u8 {
	Ocelli        = 0,
	Phase_Warper  = 1,
	Boundary      = 2,
	Synapse       = 3,
	ACT           = 4,
	Attention     = 5,
	Chronocyte    = 6,
	Glasswing     = 7,
	Chronospindle = 8,
	Reality_Sigma = 9,
	CREDIT        = 10,
	Aether        = 11,
	HOLO          = 12,
	Phantomwing   = 13,
	SPECTRE       = 14,
	DO_CALC       = 15,
	FORAGE        = 16,
	Crossbar      = 17,
	Homeostasis   = 18,
	HEPAR         = 19,
	PRISM         = 20,
	BOLMO_ZF      = 21,
}

Fixed_Id :: enum u8 {
	Dendrite_Axon = 0,
	Vitalis       = 1,
	Mnemosyne     = 2,
	CbWA          = 3,
}

// Granular per-organ native authority bits (bench off/shadow/live are presets only!)
AUTH_NONE       :: u8(0)
AUTH_READ       :: u8(1 << 0) // Observe in private scratch; zero persistent writes or live action
AUTH_PROPOSE    :: u8(1 << 1) // Emit live proposals to Phase B resolver
AUTH_LEARN      :: u8(1 << 2) // Commit witnessed learning updates in Phase B
AUTH_STRUCTURAL :: u8(1 << 3) // Graph/topology edits (DISABLED in canonical a001!)

AUTH_PRESET_OFF    :: AUTH_NONE
AUTH_PRESET_SHADOW :: AUTH_READ
AUTH_PRESET_LIVE   :: AUTH_READ | AUTH_PROPOSE | AUTH_LEARN

// Explicit numeric bound kind — prevents conflating exact integer vs f64 intervals!
Bound_Kind :: enum u8 {
	Integer_Exact    = 0,
	Float64_Interval = 1,
	Refused_Closed   = 2,
}

// Frame domains & scales for separately billed immutable translation table
Frame_Domain :: enum u8 {
	Invalid           = 0,
	Raw_Cue           = 1,
	Ocelli_Int_Exact  = 2,
	Ocelli_F64_Bits   = 3,
	Warp_Frame        = 4,
	Boundary_Symbol   = 5,
	Context_Arith     = 6,
	Rule_Proposal     = 7,
	Lag_Hypothesis    = 8,
	Uncertainty_Mark  = 9,
	Credit_Delta      = 10,
	Memory_Recall     = 11,
	Imagine_Eval      = 12,
	Intervention_Plan = 13,
	Route_Regulate    = 14,
	Hepar_Advisory    = 15,
	Prism_Shadow      = 16,
	Bolmo_Shadow      = 17,
}

Frame_Scale :: enum u8 {
	Q0_Int    = 0,
	Q4_Fixed  = 1,
	Q8_Fixed  = 2,
	Q12_Fixed = 3,
	Q14_Fixed = 4,
	Q16_Fixed = 5,
	IEEE_F64  = 6,
}

// Feedback source classification (ONLY .World may mint an independent learning root!)
Feedback_Source :: enum u8 {
	World   = 0,
	Dream   = 1,
	Replay  = 2,
	Echo    = 3,
	Forged  = 4,
}

// Exact 64 B Genesis Manifest header (sealed once bindings + custody pass)
Nov_Genesis_64 :: struct #align(64) {
	magic:              u32,
	abi_version:        u32,
	schema_version:     u32,
	ocellus_slots_added:u32, // MUST remain 0!
	identity_hash:      u64, // fixture or canonical identity digest
	designation_hash:   u64, // FNV-1a of "Enthusiastic Seeker of Novelty"
	code_abi_digest:    u64, // constitutional code + ABI digest
	initial_seed:       u64,
	budget_policy_cap:  u32,
	observer_cap:       u32,
	parent_count:       u16, // 0 at genesis
	is_canonical:       u8,  // 0 for disposable fixtures!
	structural_enabled: u8,  // 0 through a001!
	experiment_id:      u32, // nonzero on forks
}
#assert(size_of(Nov_Genesis_64) == 64)
#assert(align_of(Nov_Genesis_64) == 64)

// Exact 64 B Drained Boundary Snapshot Envelope
Nov_Envelope_64 :: struct #align(64) {
	authority_epoch: u64,
	tick:            u64,
	warp_gen:        u32,
	incarnation:     u32,
	read_mask:       u32,
	propose_mask:    u32,
	learn_mask:      u32,
	structural_mask: u32,
	lineage_root:    u64,
	state_ver_hash:  u64,
	pending_count:   u32,
	flags:           u32,
}
#assert(size_of(Nov_Envelope_64) == 64)

// Exact 64 B Typed Bus Frame (matching frame size NEVER implies semantic equivalence!)
Nov_Frame_64 :: struct #align(64) {
	epoch:        u64,
	tick:         u64,
	lineage_root: u64,
	socket_id:    u8,
	auth_bits:    u8,
	frame_ver:    u8,
	domain:       Frame_Domain,
	scale:        Frame_Scale,
	bound_kind:   Bound_Kind,
	belnap:       u8,
	flags:        u8,
	payload:      [4]i64,
}
#assert(size_of(Nov_Frame_64) == 64)

// Exact 64 B Top-Level Verification Receipt
Nov_Receipt_64 :: struct #align(64) {
	magic:              u32,
	abi_version:        u32,
	bindings_verified:  u16, // target: 36 (4 fixed + 21 non-ocelli + 11 eyes)
	bindings_total:     u16,
	gates_passed:       u16,
	gates_total:        u16,
	dev_exits_sum:      u32,
	holdout_exits_sum:  u32,
	dev_abstain_ok:     u32,
	holdout_abstain_ok: u32,
	dormant_bytes:      u32, // MUST be 0
	unauthorized_muts:  u32, // MUST be 0
	dream_roots_minted: u32, // MUST be 0
	double_commits:     u32, // MUST be 0
	ledger_violations:  u32, // MUST be 0
	warm_allocs:        u32, // MUST be 0
	checksum_crc32:     u32,
	reserved0:          u32,
}
#assert(size_of(Nov_Receipt_64) == 64)

// Exact 64 B Wave-2 Eyes C-ABI Bridge Output (shared by novelty_wave2_eyes.dll and host)
W2_Eye_Output_64 :: struct #align(64) {
	ocellus_kind: u8,
	belnap:       u8,
	identity:     u8,
	bound_kind:   u8, // Bound_Kind
	accepted:     u8,
	refused_ok:   u8,
	verdict_code: u8,
	flags:        u8,
	observed_b:   u32,
	probe_cost:   u32,
	witness_hash: u64,
	bound_lo_bits:u64, // raw i64 or IEEE f64 bits depending on bound_kind
	bound_hi_bits:u64,
	metric_a:     i64,
	metric_b:     i64,
	metric_c:     i64,
}
#assert(size_of(W2_Eye_Output_64) == 64)

// Single Eye Gateway Result (maps all 11 eyes uniformly while preserving Bound_Kind!)
Eye_Gateway_Result :: struct {
	ocellus_kind: u8,
	belnap:       u8,
	identity:     u8,
	bound_kind:   Bound_Kind,
	accepted:     bool,
	observed_b:   u32,
	probe_cost:   u32,
	witness_hash: u64,
	bound_lo_bits:u64,
	bound_hi_bits:u64,
	metric_a:     i64,
	metric_b:     i64,
	metric_c:     i64,
}

// Organ descriptor instantiated before any experimental wake
Nov_Organ_Desc :: struct {
	id:              Sock_Id,
	name:            string,
	group:           string,
	requires_mask:   u32,
	ceiling_auth:    u8,
	default_domain:  Frame_Domain,
	default_scale:   Frame_Scale,
	bound:           bool,
	active_impl:     u8, // 0 = primary, 1 = challenger
	challenger_avail:bool,
	static_bytes:    u32,
	active_bytes:    u32,
	scratch_bytes:   u32,
}

// 5-way binding verification record (required for every organ & every eye!)
Nov_Binding_Check :: struct {
	name:              string,
	category:          string, // "fixed", "socket", "eye"
	slot_or_id:        u8,
	bound_kind:        Bound_Kind,
	nontrivial_ok:     bool,
	paired_changed_ok: bool,
	reproducible_ok:   bool,
	corruption_ref_ok: bool,
	observed_bytes:    u32,
	out_a_hash:        u64,
	out_b_hash:        u64,
	all_ok:            bool,
}

// Bounded pending-outcome queue (stale/ambiguous updates with expiry & visible refusal!)
Nov_Pending_Item :: struct {
	valid:        bool,
	epoch:        u64,
	origin_tick:  u64,
	deadline_tick:u64,
	warp_gen:     u32,
	context_key:  u8,
	action_taken: u8,
	lineage_root: u64,
}

Nov_Pending_Queue :: struct {
	items:          [NOV_PENDING_CAP]Nov_Pending_Item,
	count:          u32,
	expired_count:  u32,
	overflow_refuse:u32,
}

// Action intent + idempotency key (recorded BEFORE simulated execution!)
Nov_Action_Intent :: struct {
	valid:           bool,
	applied:         bool,
	tick:            u64,
	epoch:           u64,
	idempotency_key: u64,
	action_id:       u8,
	paid_probe:      bool,
}

// Vitalis dual-meter accounting (live vs separate observer allowance!)
Nov_Ledger :: struct {
	live_budget_cap:      u64,
	live_reserved:        u64,
	live_spent:           u64,
	live_refused_charges: u64,
	live_aborted_charges: u64,
	translation_charges:  u64,
	observer_budget_cap:  u64,
	observer_spent:       u64,
	live_bytes_moved:     u64,
	observer_bytes_moved: u64,
	dormant_bytes_moved:  u64, // MUST remain 0!
	ledger_violations:    u32, // MUST remain 0!
}

// Separate memory & resource footprint report (no invented 100 KiB ceiling!)
Nov_Memory_Report :: struct {
	static_bytes:  u64,
	active_bytes:  u64,
	sleeping_bytes:u64,
	scratch_bytes: u64,
	stack_bytes:   u64,
	queue_bytes:   u64,
	archive_bytes: u64,
}

// Full Organism State (drained-checkpointable into Cold-H 0x00020500, zero heap pointers!)
Nov_Organism :: struct {
	genesis:              Nov_Genesis_64,
	env:                  Nov_Envelope_64,
	auth:                 [NOV_NUM_SOCKETS]u8,
	active_impl:          [NOV_NUM_SOCKETS]u8, // substitution switch (0=primary, 1=challenger)
	can_commit:           bool,
	external_actions:     bool,
	in_transaction:       bool,

	// Fixed-service state
	ledger:               Nov_Ledger,
	pending:              Nov_Pending_Queue,
	intent_ring:          [NOV_INTENT_RING_CAP]Nov_Action_Intent,
	intent_head:          u32,
	seen_roots:           [64]u64,
	seen_root_head:       u32,
	rng_state:            u64,

	// Private organ learned/working banks (persisted across wake stages; never silently reset!)
	gw_table:             [32]i16,    // Glasswing rule counters (keyed by cue+lag+frame context)
	gw_alt_table:         [32]i16,    // Phantomwing compiled rival table
	cs_last_cue:          u8,         // Chronospindle lagged state (invalidated on mode change)
	cs_has_lag:           bool,
	cs_prev2_cue:         u8,
	warp_certified_gen:   u32,        // Last warp_gen certified by Phase Warper / Reality Sigma
	warp_perm_map:        [4]u8,      // Phase Warper cue permutation transport table
	sigma_dispute_score:  i32,        // Reality Sigma drift/uncertainty score
	sigma_uncertain:      bool,
	credit_trace:         [32]i16,    // CREDIT local eligibility/surprise trace
	aether_bank_key:      [16]u64,    // Aether provenance-tagged operator recall keys
	aether_bank_val:      [16]i16,
	aether_bank_frame:    [16]u32,
	holo_factors:         [16]i16,    // HOLO bound factor memory (explicit abstention on collision)
	context_state:        [8]i32,     // Synapse/ACT/Attention/Chronocyte integer context state
	crossbar_route_cost:  [4]u16,     // Crossbar route proposals
	homeo_gain_q8:        i32,        // Homeostasis activity limiter
	hepar_advisory_flags: u32,        // HEPAR advisory-only shelf/retire flags
	docalc_probe_ev:      [4]i32,     // DO-CALC intervention expected value
	forage_cooldown:      u16,        // FORAGE paid-probe cooldown
	spectre_alt_score:    i32,        // SPECTRE coherent alternative bound

	// Shadow-only observer counters (PRISM + BOLMO-ZF — strictly off write path!)
	prism_obs_count:      u64,
	prism_access_hash:    u64,
	bolmo_obs_count:      u64,
	bolmo_utf8_state:     u8,

	// Current in-flight transaction staging (copied to commit ONLY on Phase B pass!)
	staged_action:        u8,
	staged_context_key:   u8,
	staged_paid_probe:    bool,
	staged_probe_cost:    u64,
	staged_phase_a_frames:u32,
	staged_intent_key:    u64,
	staged_abstain:       bool,

	// Cumulative counters for verification
	actions_committed:    u64,
	abstentions_committed:u64,
	stale_refusals:       u32,
	dup_root_refusals:    u32,
	dream_root_refusals:  u32,
	frame_refusals:       u32,
	double_apply_blocked: u32,
	translation_refusals: u32,
	translation_ok:       u32,
	state_digest:         u64,
}

nov_fnv1a_bytes :: proc "contextless" (data: []u8) -> u64 {
	h := NOV_TRACE_HASH_SEED
	for b in data {
		h = (h ~ u64(b)) * 0x100_0000_01B3
	}
	return h
}

nov_mix64 :: #force_inline proc "contextless" (h, v: u64) -> u64 {
	x := (h ~ v) + 0x9E37_79B9_7F4A_7C15
	x = (x ~ (x >> 30)) * 0xBF58_476D_1CE4_E5B9
	x = (x ~ (x >> 27)) * 0x94D0_49BB_1331_11EB
	return x ~ (x >> 31)
}

nov_sm64 :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	s^ += 0x9E37_79B9_7F4A_7C15
	z := s^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

nov_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
	crc := u32(0xFFFF_FFFF)
	for b in data {
		crc ~= u32(b)
		for _ in 0 ..< 8 {
			m := -(crc & 1)
			crc = (crc >> 1) ~ (0xEDB8_8320 & m)
		}
	}
	return ~crc
}

nov_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

nov_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

nov_sock_bit :: #force_inline proc "contextless" (id: Sock_Id) -> u32 {
	return u32(1) << uint(id)
}

// Static body.json organ catalog (exact requires graph & ceiling policy)
nov_default_catalog :: proc "contextless" () -> (cat: [NOV_NUM_SOCKETS]Nov_Organ_Desc) {
	B :: nov_sock_bit
	cat[0]  = {.Ocelli,        "Ocelli",        "Sense",    0,                            AUTH_PRESET_LIVE,   .Ocelli_Int_Exact,  .Q0_Int,    false, 0, false, 4096, 1024, 256}
	cat[1]  = {.Phase_Warper,  "Phase Warper",  "Sense",    B(.Ocelli),                   AUTH_PRESET_LIVE,   .Warp_Frame,        .Q0_Int,    false, 0, false, 3584,  512, 128}
	cat[2]  = {.Boundary,      "Boundary",      "Sense",    B(.Ocelli),                   AUTH_PRESET_LIVE,   .Boundary_Symbol,   .Q12_Fixed, false, 0, true,  2048,  384, 128}
	cat[3]  = {.Synapse,       "Synapse",       "Context",  B(.Ocelli),                   AUTH_PRESET_LIVE,   .Context_Arith,     .Q8_Fixed,  false, 0, true,  1024,  256, 128}
	cat[4]  = {.ACT,           "ACT",           "Context",  B(.Synapse),                  AUTH_PRESET_LIVE,   .Context_Arith,     .Q12_Fixed, false, 0, false, 1024,  192,  64}
	cat[5]  = {.Attention,     "Attention",     "Context",  B(.ACT),                      AUTH_PRESET_LIVE,   .Context_Arith,     .Q16_Fixed, false, 0, true,  2048,  512, 256}
	cat[6]  = {.Chronocyte,    "Chronocyte",    "Context",  B(.Synapse),                  AUTH_PRESET_LIVE,   .Context_Arith,     .Q8_Fixed,  false, 0, false, 1024,  256, 128}
	cat[7]  = {.Glasswing,     "Glasswing",     "Learn",    B(.Ocelli),                   AUTH_PRESET_LIVE,   .Rule_Proposal,     .Q0_Int,    false, 0, true,  2048,  512, 128}
	cat[8]  = {.Chronospindle, "Chronospindle", "Learn",    B(.Ocelli),                   AUTH_PRESET_LIVE,   .Lag_Hypothesis,    .Q0_Int,    false, 0, false, 2048,  384, 128}
	cat[9]  = {.Reality_Sigma, "Reality Sigma", "Learn",    B(.Ocelli),                   AUTH_PRESET_LIVE,   .Uncertainty_Mark,  .Q0_Int,    false, 0, false, 1536,  384, 128}
	cat[10] = {.CREDIT,        "CREDIT",        "Learn",    B(.Ocelli),                   AUTH_PRESET_LIVE,   .Credit_Delta,      .Q4_Fixed,  false, 0, false, 1024,  256,  64}
	cat[11] = {.Aether,        "Aether",        "Memory",   B(.Ocelli),                   AUTH_PRESET_LIVE,   .Memory_Recall,     .Q0_Int,    false, 0, false, 2048,  512, 128}
	cat[12] = {.HOLO,          "HOLO",          "Memory",   B(.Boundary),                 AUTH_PRESET_LIVE,   .Memory_Recall,     .Q8_Fixed,  false, 0, true,  2048,  512, 256}
	cat[13] = {.Phantomwing,   "Phantomwing",   "Imagine",  B(.Glasswing),                AUTH_PRESET_LIVE,   .Imagine_Eval,      .Q0_Int,    false, 0, false, 1536,  384, 128}
	cat[14] = {.SPECTRE,       "SPECTRE",       "Imagine",  B(.Ocelli),                   AUTH_PRESET_LIVE,   .Imagine_Eval,      .Q8_Fixed,  false, 0, false, 1024,  256, 128}
	cat[15] = {.DO_CALC,       "DO-CALC",       "Imagine",  B(.Ocelli),                   AUTH_PRESET_LIVE,   .Intervention_Plan, .Q0_Int,    false, 0, false, 1024,  256, 128}
	cat[16] = {.FORAGE,        "FORAGE",        "Imagine",  B(.DO_CALC),                  AUTH_PRESET_LIVE,   .Intervention_Plan, .Q8_Fixed,  false, 0, false, 1024,  256, 128}
	cat[17] = {.Crossbar,      "Crossbar",      "Regulate", B(.Ocelli),                   AUTH_PRESET_LIVE,   .Route_Regulate,    .Q8_Fixed,  false, 0, false, 1024,  256,  64}
	cat[18] = {.Homeostasis,   "Homeostasis",   "Regulate", B(.Crossbar),                 AUTH_PRESET_LIVE,   .Route_Regulate,    .Q8_Fixed,  false, 0, false, 1024,  192,  64}
	cat[19] = {.HEPAR,         "HEPAR",         "Regulate", B(.Ocelli),                   AUTH_PRESET_LIVE,   .Hepar_Advisory,    .Q0_Int,    false, 0, false, 1024,  256, 128}
	cat[20] = {.PRISM,         "PRISM",         "Observe",  0,                            AUTH_PRESET_SHADOW, .Prism_Shadow,      .Q0_Int,    false, 0, false, 1024,  128, 256}
	cat[21] = {.BOLMO_ZF,      "BOLMO-ZF",      "External", 0,                            AUTH_PRESET_SHADOW, .Bolmo_Shadow,      .Q14_Fixed, false, 0, false, 6288,  128, 256}
	return cat
}
