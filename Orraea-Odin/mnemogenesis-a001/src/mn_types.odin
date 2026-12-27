package mnemogenesis_a001

// ============================================================================
// MNEMOGENESIS-A001 · Developmental & Generative Memory Core Types & Contracts
//
// Authority: proposed · Scientific Qualification: HOLD · Review: ai_only_self_audit
// Hygiene: ZERO floats, ZERO `do`, ZERO `/` or `%` in `src/*.odin`, ZERO warm heap.
//
// Declared Exact Domains (Sealing Lacey Red Mark #3):
//   D1_GF257   : x in {0..256}   (257 inputs — 100% exhaustive, mod 257)
//   D2_INT128  : x in [-64..63]  (128 inputs — 100% exhaustive, exact i64)
//   D3_BIT6    : x in {0..63}    ( 64 inputs — 100% exhaustive, 6-bit wire/int)
// ============================================================================

MN_MAGIC               :: u32(0x4D4E_454D) // "MNEM"
MN_ABI_VER             :: u32(0x0001_0000)
MN_MAX_RPN_OPS         :: 12
MN_JUVENILE_SLOTS      :: 8
MN_MAX_GENERATORS      :: 8
MN_MAX_TICKETS         :: 72
MN_MAX_PARAMS          :: 3
MN_MAX_SPECULATIVE     :: 4
MN_CORPUS_MAX_WORLDS   :: 64
MN_INCOMP_WORLDS       :: 16

Domain_Id :: enum u8 {
	D1_GF257  = 0, // 257 inputs: 0..256 (mod 257)
	D2_INT128 = 1, // 128 inputs: -64..63 (exact signed integer)
	D3_BIT6   = 2, //  64 inputs: 0..63 (6-bit integer/XOR)
}

// Elementary zero-preset RPN operators for concrete laws & parameterized generators.
// Note: NO division/modulo op; shifts are exact dyadic multiplications on non-negative integers.
Rpn_Op :: enum u8 {
	NOP     = 0,
	VAR_X   = 1, // push x
	CONST   = 2, // push arg (i16 literal)
	PARAM   = 3, // push theta[arg] (parameter hole ?0, ?1, ?2)
	ADD     = 4, // a + b
	SUB     = 5, // a - b
	MUL     = 6, // a * b
	SHL1    = 7, // a << 1 (exact 2*a on non-negative; arithmetic left shift)
	SHL2    = 8, // a << 2 (exact 4*a on non-negative; arithmetic left shift)
	XOR     = 9, // (a & 63) ^ (b & 63)
	ABS     = 10, // |a|
	SQUARE  = 11, // a * a
}

Rpn_Inst :: struct {
	op:  Rpn_Op,
	pad: u8,
	arg: i16,
}
#assert(size_of(Rpn_Inst) == 4)

// Concrete world expression AST (RPN form): exact 56 bytes
Expr_AST :: struct {
	insts:       [MN_MAX_RPN_OPS]Rpn_Inst, // 48 B
	len:         u8,
	domain:      Domain_Id,
	n_params:    u8, // 0 for concrete law; 1..3 for generator template
	flags:       u8, // bit 0: normalized, bit 1: incompressible_lut
	fingerprint: u32, // Dioscuri behavioral fingerprint over declared domain
}
#assert(size_of(Expr_AST) == 56)

// Exact parameter-inference solver families synthesized by M3 Apprentice from consolidated generators
Solver_Kind :: enum u8 {
	SOLVER_NONE         = 0,
	SOLVER_AFFINE_2P    = 1, // a*x + b: 2 probes (0,1) + falsifier (2)
	SOLVER_XOR_SHIFT_7P = 2, // (x ^ k) + b: 7 probes (0, 2^0..2^5) + falsifier (21)
	SOLVER_QUAD_3P      = 3, // a*x^2 + b*x + c: 3 probes (0,1,2) + falsifier (3)
	SOLVER_ABS_AFF_3P   = 4, // a*|x| + b: 3 probes (0,1,-1) + falsifier (2,-2)
	SOLVER_COMPOSE_PEEL = 5, // a*(x ^ k) + b (G_affine o G_xor_shift): 7 probes + 2 falsifiers
}

// Crystallized Generator Schema + Synthesized Parameter Solver (exact 80 bytes, charged transparently)
Generator_Schema :: struct {
	template:       Expr_AST,             // 56 B: parameterized template G(x; ?0, ?1, ?2)
	gen_id:         u16,
	solver:         Solver_Kind,
	tier:           u8,                   // 0=empty, 1=speculative_provisional, 2=crystallized
	compose_inner:  u8,                   // if SOLVER_COMPOSE_PEEL: inner gen slot
	compose_outer:  u8,                   // if SOLVER_COMPOSE_PEEL: outer gen slot
	support_count:  u16,                  // worlds explained by this generator
	rent_balance:   i32,                  // CBWA lifecycle rent balance (saved_ops - cost)
	bytes_charged:  u16,                  // exact billed byte footprint
	tsugi_guard:    [8]u8,                // TwinTsugi_Array_Cell [8,4,4] SEC-DED protected header nibbles!
	pad:            u16,
}
#assert(size_of(Generator_Schema) == 80)

// Lightweight coordinate ticket for regenerating a molted world (exact 16 bytes!)
Coord_Ticket_16 :: struct {
	world_id:    u16,
	gen_slot:    u8,   // index into generators[] (or 255 if archival raw)
	domain:      Domain_Id,
	params:      [MN_MAX_PARAMS]i16, // 6 B: exact theta_k
	active:      u8,
	is_composed: u8,
	fingerprint: u32,  // exact pre-molt behavioral digest
}
#assert(size_of(Coord_Ticket_16) == 16)

// Juvenile Archival Slot (concrete law held before consolidation/molting — exact 64 bytes!)
Juvenile_Slot_64 :: struct {
	expr:       Expr_AST, // 56 B
	world_id:   u16,
	active:     u8,
	incomp:     u8,       // 1 if refused as incompressible
	age_tick:   u32,
}
#assert(size_of(Juvenile_Slot_64) == 64)

// Strict Blind World Box: learners may ONLY call `world_query(box, x, &bill)`!
// Never read `truth_expr` or `truth_lut` inside any learner, solver, or consolidator!
World_Box :: struct {
	world_id:    u16,
	domain:      Domain_Id,
	is_incomp:   bool,
	truth_expr:  Expr_AST,
	truth_lut:   [257]i32, // populated only for incompressible random worlds (A4)
	family_tag:  u8,       // evaluator-only ground-truth tag (NEVER read by organism!)
}

// Complete billed developmental economy ledger (Lacey Red Mark #2)
Lifecycle_Bill :: struct {
	c_acquire_probes: u64, // oracle queries spent acquiring worlds
	c_acquire_ops:    u64, // candidate eval ops during acquisition
	c_consolidate:    u64, // normalization + fingerprinting + anti-unification ops
	c_retain_bytes:   u64, // live charged memory bytes (juvenile + generators + tickets + lut)
	c_regenerate_ops: u64, // ops spent reconstructing molted worlds
	c_execute_ops:    u64, // forward evaluation ops
	c_verify_ops:     u64, // exhaustive pre-molt + falsifier checks
	molt_count:       u32, // juvenile slots reclaimed via EXUVIA
	premolt_fails:    u32, // pre-molt regression gate blocks (must be 0 for accepted molts)
	oof_detections:   u32, // Apprentice OUT_OF_FAMILY honest detections
	oof_silent_miss:  u32, // silent false-accepts on out-of-family worlds (must be 0!)
	incomp_refusals:  u32, // honest REFUSED_INCOMPRESSIBLE verdicts
	fake_gen_promos:  u32, // fake generator promotions on incompressible worlds (must be 0!)
}

Organism_Mode :: enum u8 {
	O0_VIRGIN     = 0, // Nothing survives childhood
	O1_ARCHIVIST  = 1, // M1: Concrete laws only (fixed 8-slot vault)
	O2_SCHOLAR    = 2, // M2: Consolidated generators G (parameter search, no synthesized solvers)
	O3_APPRENTICE = 3, // M3: Generators G + synthesized parameter-inference solvers I_G + falsifier
}

// Core MNEMOGENESIS Organism — strictly stack/value-typed, <= 65,536 B!
Mn_Organism :: struct {
	mode:               Organism_Mode,
	use_semantic_norm:  bool, // false only in A3 Naive_AST_AntiUnify ablation
	juvenile:           [MN_JUVENILE_SLOTS]Juvenile_Slot_64,  //   512 B
	juv_count:          int,
	generators:         [MN_MAX_GENERATORS]Generator_Schema,  //   640 B
	gen_count:          int,
	tickets:            [MN_MAX_TICKETS]Coord_Ticket_16,      // 1,152 B
	ticket_count:       int,
	incomp_archive_cnt: int,                                  // count of incompressible LUTs (billed at 514 B each)
	tick:               u32,
	bill:               Lifecycle_Bill,
}
#assert(size_of(Mn_Organism) <= 65536)

// Deterministic SplitMix64 PRNG (zero division/mod)
Mn_Rng :: struct {
	state: u64,
}

mn_rng_init :: proc "contextless" (seed: u64) -> Mn_Rng {
	return Mn_Rng{state = seed ~ 0x9E37_79B9_7F4A_7C15}
}

mn_rng_next :: #force_inline proc "contextless" (r: ^Mn_Rng) -> u64 {
	r.state += 0x9E37_79B9_7F4A_7C15
	z := r.state
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

mn_mix64 :: #force_inline proc "contextless" (a, b: u64) -> u64 {
	x := a ~ (b + 0x9E37_79B9_7F4A_7C15 + (a << 6) + (a >> 2))
	x = (x ~ (x >> 30)) * 0xBF58_476D_1CE4_E5B9
	x = (x ~ (x >> 27)) * 0x94D0_49BB_1331_11EB
	return x ~ (x >> 31)
}
