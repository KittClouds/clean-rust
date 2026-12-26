package glossogenesis

// ============================================================================
// PANTHEON · GLOSSOGENESIS-a001 · Expanding Computational Language Types
//
// Recursive expansion of the computational language itself:
//   L_0 (Alchemist)  : 9 raw NEMESIS arithmetic ops {+,-,^,min,max,sar1..4}
//   L_1 (Chemist)    : L_0 U acquired Gen-1 reaction faculties (F0..Fk)
//   L_2 (Biochemist) : L_1 U acquired Gen-2 composed faculties (nesting depth >= 2!)
//
// Every acquired opcode stores:
//   - its exact defining program in the prior language (nesting provenance),
//   - its exact UNROLLED raw L_0 primitive instruction count (`prim_cost`),
//   - its exact AST nesting depth (`nest_depth`),
//   - its exact arity (2 = binary F(x,y), 3 = ternary F(x,y,z)),
//   - its exact 64-bit semantic fingerprint on the 512-point (s,a,b) grid.
//
// Compact 64-bit canonical encoding for 1..3-step programs over up to 32 opcodes
// and 32 operands:
//   bits 60..61 : step count n (1..3)
//   bits 40..59 : step 0 (op:5, a:5, b:5, c:5)
//   bits 20..39 : step 1 (op:5, a:5, b:5, c:5)
//   bits  0..19 : step 2 (op:5, a:5, b:5, c:5)
//
// Zero floats, zero `do`, strict -vet -warnings-as-errors.
// ============================================================================

import "core:crypto/sha2"
import nm   "../../../../nemesis/src"
import cbwa "../../../../cbwa-v2/src"

GG_MAGIC        :: u32(0x474C_4F31) // "GLO1"
GG_BASE_OPS     :: 9                // nm.Op: ADD..SAR4
GG_MAX_OPS      :: 32               // 9 base + up to 23 acquired faculties!
GG_MAX_FAC      :: 23
GG_MAX_STEPS    :: 3                // Program length inside current language L_g
GG_MAX_UNROLLED :: 128              // Safety cap for full L_0 unrolling audit

GG_S_REG        :: u8(0)            // Persistent 8-bit state s_t (starts at 0)
GG_A_REG        :: u8(1)            // Organ A signal a_t
GG_B_REG        :: u8(2)            // Organ B signal b_t
GG_LEAVES       :: 11               // s, a, b + NEMESIS 8 constants {0,1,2,4,8,16,32,64}

GG_TICKS        :: 160
GG_SIDE         :: 32
GG_KEEP         :: 64
GG_TAB_ROWS     :: 16
GG_Table        :: [GG_TAB_ROWS]nm.Row

GG_Arena_Id :: enum u8 {
	// Generation 0 -> 1 Founding Suite (Alchemist)
	A1_WALSH_CAP       = 0,
	A2_QST_JESTER      = 1,
	A3_AXON_DENDRITE   = 2,
	A4_CAP_SYNAPTO     = 3,
	// Generation 1 -> 2 Compound Suite (Chemist)
	C1_JANUS_GLASSWING = 4,
	C2_KINTSUGI_PAL    = 5,
	C3_WALSH_QST_SWAP  = 6,
	// Generation 2 Blind Transfer & Evaluation Suite (Biochemist — NEVER seen during evolution!)
	T0_PURE_NOISE      = 7,
	T1_TRIPLE_THREAT   = 8,
	T2_POISON_DECOY    = 9,
	T3_CHIRAL_SHADOW   = 10,
	T4_COMPOUND_ARBIT  = 11,
}

GG_NUM_ARENAS :: 12

GG_ARENA_NAMES := [GG_NUM_ARENAS]string{
	"A1_WalshVeil_x_CAP",
	"A2_QSTV3_x_JesterV2",
	"A3_Axon_x_Dendrite",
	"A4_CAP_x_Synaptogenesis",
	"C1_Janus_x_Glasswing",
	"C2_Kintsugi_x_Palindromia",
	"C3_Walsh_x_QST_Swapped",
	"T0_Noise_Negative_Control",
	"T1_TripleThreat_W_C_S",
	"T2_PoisonDecoy_A_D_G",
	"T3_ChiralShadow_J_P_JV2",
	"T4_CompoundArbiter_K_P_Q",
}

// One instruction in ANY language L_g (op in 0..8 raw nm.Op; op >= 9 acquired faculty!)
GG_Step :: struct {
	op: u8,
	a:  u8,
	b:  u8,
	c:  u8, // used only for arity-3 opcodes (otherwise 0)
}

GG_Program :: struct {
	steps: [GG_MAX_STEPS]GG_Step,
	n:     int,
}

gg_encode :: #force_inline proc "contextless" (p: GG_Program) -> (code: u64) {
	code = u64(p.n) & 3
	for i in 0 ..< GG_MAX_STEPS {
		s := p.steps[i] if i < p.n else {}
		w := ((u64(s.op) & 31) << 15) | ((u64(s.a) & 31) << 10) | ((u64(s.b) & 31) << 5) | (u64(s.c) & 31)
		code = (code << 20) | w
	}
	return code
}

gg_decode :: #force_inline proc "contextless" (code: u64) -> (p: GG_Program, ok: bool) {
	n := int((code >> 60) & 3)
	if n < 1 || n > GG_MAX_STEPS { return {}, false }
	p.n = n
	for i in 0 ..< GG_MAX_STEPS {
		w := (code >> uint(20 * (GG_MAX_STEPS - 1 - i))) & 0xFFFFF
		if i >= n {
			if w != 0 { return {}, false }
			continue
		}
		p.steps[i] = GG_Step{
			op = u8((w >> 15) & 31),
			a  = u8((w >> 10) & 31),
			b  = u8((w >> 5)  & 31),
			c  = u8(w & 31),
		}
	}
	return p, true
}

// Raw unrolled instruction for exact L_0 primitive execution & independent Python verification!
// Input registers inside an unrolled macro: 0=arg0 (x), 1=arg1 (y), 2=arg2 (z), 3..10=CONSTANTS
GG_Raw_Op :: struct {
	op: nm.Op,
	a:  u8,
	b:  u8,
}

// One acquired faculty opcode stored in the expanding language L_g!
GG_Faculty :: struct {
	active:       bool,
	op_id:        u8,          // 9..31
	arity:        u8,          // 2 = binary F(x, y), 3 = ternary F(x, y, z)
	gen_born:     u8,          // 1 = Gen1 (Alchemist->Chemist), 2 = Gen2 (Chemist->Biochemist), 9 = Random Control
	origin_arena: u8,          // GG_Arena_Id where NEMESIS discovered it
	nest_depth:   u8,          // 1 = built from L_0; 2+ = built using a prior acquired faculty!
	prim_cost:    u16,         // EXACT unrolled raw L_0 arithmetic op count!
	raw_len:      u16,         // Number of raw instructions in `raw` (<= GG_MAX_UNROLLED)
	in_map:       [3]u8,       // Canonical mapping of original (s,a,b) used by this faculty (for arity-2 labeling)
	src_code:     u64,         // Defining GG_Program code in L_{gen_born - 1}
	sem_print:    u64,         // Exact 64-bit semantic fingerprint on 512-point (s,a,b) table
	raw:          [GG_MAX_UNROLLED]GG_Raw_Op, // Fully flattened pure L_0 implementation!
}

// The evolving computational language L_g
GG_Language :: struct {
	gen:      u8,
	n_fac:    int,
	facs:     [GG_MAX_FAC]GG_Faculty,
	name:     string,
}

gg_lang_op_count :: #force_inline proc "contextless" (lang: ^GG_Language) -> int {
	return GG_BASE_OPS + lang.n_fac
}

gg_lang_op_arity :: #force_inline proc "contextless" (lang: ^GG_Language, op: u8) -> u8 {
	if op < GG_BASE_OPS {
		return 1 if nm.Op(op) >= .SAR1 else 2
	}
	return lang.facs[op - GG_BASE_OPS].arity
}

gg_lang_op_prim_cost :: #force_inline proc "contextless" (lang: ^GG_Language, op: u8) -> u16 {
	if op < GG_BASE_OPS { return 1 }
	return lang.facs[op - GG_BASE_OPS].prim_cost
}

// 32-episode arena block (identical layout across all comparators!)
GG_Block :: struct {
	a:       [GG_TICKS]nm.Row,
	b:       [GG_TICKS]nm.Row,
	r0_act:  [GG_TICKS][GG_SIDE]u8,
	gain:    [GG_TICKS][4][GG_SIDE]i16,
	is_quad: bool,
}

// Live Donor Call Ledger (proves all 14 frozen donor trees genuinely executed!)
GG_Donor_Ledger :: struct {
	nemesis_ops:       u64,
	walshveil_fwht:    u64,
	cap_frozen_ops:    u64,
	kintsugi_fano_ops: u64,
	palindromia_ops:   u64,
	qst_v3_steps:      u64,
	jester_v2_probes:  u64,
	synapto_ops:       u64,
	janus_ops:         u64,
	glasswing_cusum:   u64,
	axon_tile_ops:     u64,
	dendrite_axon_ops: u64,
	credit_clamps:     u64,
	cbwa_v2_calls:     u64,
}

// Exact Horizon Classification Result for one champion
GG_Horizon_Tag :: enum u8 {
	IN_L0_DEPTH_3     = 0, // Semantic fingerprint IS reachable in <= 3 steps of raw L_0 (alias/rename!)
	OUTSIDE_L0_DEPTH3 = 1, // Semantic fingerprint NOT in L_0 depth <= 3 (genuine horizon expansion!)
}

// 64-byte zero-padding receipt for one tournament row
GG_Receipt_64 :: struct #align(64) {
	champ_code:       u64, // 0..8
	sem_print:        u64, // 8..16
	se_sum:           i64, // 16..24
	se_sum_sq:        i64, // 24..32
	root:             u64, // 32..40
	final_score:      i32, // 40..44
	final_r0:         i32, // 44..48
	expanded_prims:   u16, // 48..50 exact unrolled L_0 arithmetic ops
	compressed_steps: u8,  // 50..51
	nest_depth:       u8,  // 51..52
	horizon_tag:      GG_Horizon_Tag, // 52..53
	verdict:          nm.Verdict,     // 53..54
	arena:            GG_Arena_Id,    // 54..55
	lang_gen:         u8,             // 55..56
	magic:            u32,            // 56..60
	eval_count_k:     u32,            // 60..64 (candidates evaluated, in units of 1)
}
#assert(size_of(GG_Receipt_64) == 64 && align_of(GG_Receipt_64) == 64)

// Live CbWA Crystal Seal & Reconstitution of the ENTIRE Evolved Multi-Generation Language L_2!
gg_cbwa_seal_language :: proc(lang: ^GG_Language, led: ^GG_Donor_Ledger) -> (ok: bool, ser_bytes: u64, sha_hex: [32]u8) {
	buf := make([]u8, 16384); defer delete(buf)
	off := 0
	put_u16 :: #force_inline proc "contextless" (b: []u8, o: ^int, v: u16) { b[o^] = u8(v); b[o^+1] = u8(v >> 8); o^ += 2 }
	put_u32 :: #force_inline proc "contextless" (b: []u8, o: ^int, v: u32) { for i in 0..<4 { b[o^+i] = u8(v >> uint(i*8)) }; o^ += 4 }
	put_u64 :: #force_inline proc "contextless" (b: []u8, o: ^int, v: u64) { for i in 0..<8 { b[o^+i] = u8(v >> uint(i*8)) }; o^ += 8 }

	put_u32(buf, &off, GG_MAGIC)
	buf[off] = lang.gen; off += 1
	buf[off] = u8(lang.n_fac); off += 1
	for i in 0 ..< lang.n_fac {
		f := &lang.facs[i]
		buf[off] = f.op_id; buf[off+1] = f.arity; buf[off+2] = f.gen_born; buf[off+3] = f.origin_arena; off += 4
		buf[off] = f.nest_depth; off += 1
		put_u16(buf, &off, f.prim_cost)
		put_u16(buf, &off, f.raw_len)
		put_u64(buf, &off, f.src_code)
		put_u64(buf, &off, f.sem_print)
		for k in 0 ..< int(f.raw_len) {
			buf[off] = u8(f.raw[k].op); buf[off+1] = f.raw[k].a; buf[off+2] = f.raw[k].b; off += 3
		}
	}
	ser_bytes = u64(off)
	payload := buf[:off]
	ctx: sha2.Context_256
	sha2.init_256(&ctx); sha2.update(&ctx, payload); sha2.final(&ctx, sha_hex[:])

	contract := cbwa.Continuation_Contract{
		gen_id = 1, contract_tier = .Revision_Capable_Crystal, capability_loss_mask = 0,
		continuation_err_bound_micro = 0, event_count = u64(lang.n_fac), max_causal_height = u32(lang.gen) + 1,
		live_root_count = u32(lang.n_fac), active_law_count = u32(lang.n_fac),
		model_summary_digest = sha_hex, proof_frontier_digest = sha_hex,
		generation_state_digest = sha_hex, declared_menu_digest = sha_hex, cold_history_digest = sha_hex,
	}
	zdig: [32]u8
	sealed, sv := cbwa.seal_generation_envelope(contract, 0, zdig); led.cbwa_v2_calls += 1
	if sv != .Ok { return false, ser_bytes, sha_hex }
	hv := cbwa.verify_gen_chain_handoff(&sealed, .Revision_Capable_Crystal, 0, zdig); led.cbwa_v2_calls += 1
	if hv != .Ok { return false, ser_bytes, sha_hex }
	rec := [1]cbwa.Cold_History_Record{{event_id = 1, causal_height = 1, offset = 0, byte_count = u32(off), digest = sha_hex}}
	cryst := cbwa.Cold_History_Crystal_View{gen_id = 1, archive_digest = sha_hex, bytes = payload, records = rec[:]}
	eids := [1]u64{1}; views: [1]cbwa.History_Record_View
	w, rst := cbwa.reconstitute_from_sealed_generation(&sealed, &cryst, eids[:], views[:]); led.cbwa_v2_calls += 1
	if rst != .Ok || w != 1 || len(views[0].bytes) != off { return false, ser_bytes, sha_hex }
	for i in 0 ..< off { if views[0].bytes[i] != payload[i] { return false, ser_bytes, sha_hex } }
	return true, ser_bytes, sha_hex
}
