package reactogenesis

// ============================================================================
// PANTHEON · REACTOGENESIS-a001 · Core Types & Live CbWA Crystal Serialization
//
// Evolutionary pressure on the executable reaction laws R_theta BETWEEN
// frozen competent organs A and B:
//     (m_{t+1}, s_{t+1}) = R_theta(s_t, a_t, b_t)
//
// Consumes 14 LIVE frozen donors (zero modifications, 90 files custody-locked):
//   nemesis, walshveil, cap-frozen, kintsugi-fano, palindromia, qst-v3,
//   jester_v2, synaptogenesis-frozen, janus, glasswing-tempest-a002,
//   axon_tile, dendrite_axon, credit, cbwa-v2.
//
// Zero floats, zero `do`, strict -vet -warnings-as-errors.
// ============================================================================

import "core:crypto/sha2"
import nm   "../../../../nemesis/src"
import cbwa "../../../../cbwa-v2/src"

RG_MAGIC       :: u32(0x5247_3031) // "RG01"
RG_MAX_STEPS   :: 3                // 1..3-step 2-organ stateful reaction programs (exact census!)
RG_S_REG       :: u8(0)            // Persistent 8-bit reaction state s_t (starts at 0)
RG_A_REG       :: u8(1)            // Frozen Organ A signal a_t in [-128..127]
RG_B_REG       :: u8(2)            // Frozen Organ B feedback b_t in [-128..127]
RG_LEAVES      :: 11               // S, A, B + NEMESIS's 8 constants {0,1,2,4,8,16,32,64}

RG_TICKS       :: 160              // Ticks per episode (4 regimes x 40 ticks -> tests drift + noise + bursts)
RG_SIDE        :: 32               // SIMD batch width (#simd[32]i8, matching nemesis/src.SIDE!)
RG_KEEP        :: 64               // Top-64 kept from SEARCH -> CHOICE (matching nemesis!)

RG_Reaction_Id :: enum u8 {
	RX0_NOISE_CONTROL        = 0, // Negative control: pure unpredictable noise (must NOT falsely DEFEAT!)
	RX1_WALSHVEIL_CAP        = 1, // WALSHVEIL x CAP: spectral evidence -> law promotion/sheltering
	RX2_KINTSUGI_PALINDROMIA = 2, // KINTSUGI-FANO x PALINDROMIA: spatial heal vs temporal rewind vs hybrid
	RX3_QSTV3_JESTERV2       = 3, // QST-V3 x JESTER-V2: uncertainty -> active ACULEUS interrogation
	RX4_CAP_SYNAPTOGENESIS   = 4, // CAP x SYNAPTOGENESIS: acquired knowledge -> Cryostasis permanent anatomy
	RX5_JANUS_GLASSWING      = 5, // JANUS x GLASSWING: bidirectional shadow Delta_t -> local CUSUM plasticity
	RX6_AXON_DENDRITE        = 6, // AXON x DENDRITE: stateful credit-routing, suppression & poison gating
	RX7_RECURSIVE_ORGAN      = 7, // RECURSIVE ORGANOGENESIS: Organ(WALSHVEIL -R1*-> CAP) -R2-> SYNAPTOGENESIS
}

RG_NUM_REACTIONS :: 8

RG_REACTION_NAMES := [RG_NUM_REACTIONS]string{
	"RX0_Noise_Negative_Control",
	"RX1_WalshVeil_x_CAP",
	"RX2_KintsugiFano_x_Palindromia",
	"RX3_QSTV3_x_JesterV2",
	"RX4_CAP_x_Synaptogenesis",
	"RX5_Janus_x_Glasswing",
	"RX6_Axon_x_Dendrite",
	"RX7_Recursive_Organ_WC_x_Synapto",
}

// One step in a stateful 2-organ reaction program (uses LIVE nm.Op!)
React_Step :: struct {
	op:   nm.Op,
	a, b: u8,
}

React_Program :: struct {
	steps: [RG_MAX_STEPS]React_Step,
	n:     int,
}

// Compact 48-bit canonical encoding: length in bits 36..39, each step 12 bits (4-bit op, 4-bit a, 4-bit b).
// Shorter programs strictly have smaller u64 codes -> tie-breaking favors parsimony identically to NEMESIS!
rg_encode :: proc "contextless" (p: React_Program) -> (code: u64) {
	code = u64(p.n)
	for i in 0 ..< RG_MAX_STEPS {
		s := p.steps[i] if i < p.n else {}
		code = (code << 12) | (u64(s.op) << 8) | (u64(s.a) << 4) | u64(s.b)
	}
	return code
}

rg_decode :: proc "contextless" (code: u64) -> (p: React_Program, ok: bool) {
	n := code >> (12 * RG_MAX_STEPS)
	if n < 1 || n > RG_MAX_STEPS { return {}, false }
	p.n = int(n)
	for i in 0 ..< RG_MAX_STEPS {
		w := (code >> uint(12 * (RG_MAX_STEPS - 1 - i))) & 0xFFF
		if i >= p.n {
			if w != 0 { return {}, false }
			continue
		}
		op := w >> 8
		a  := u8((w >> 4) & 15)
		b  := u8(w & 15)
		if op > u64(max(nm.Op)) || int(a) >= RG_LEAVES + i || int(b) >= RG_LEAVES + i { return {}, false }
		if nm.Op(op) >= .SAR1 && b != 0 { return {}, false }
		p.steps[i] = {nm.Op(op), a, b}
	}
	return p, true
}

// 32 parallel episodes of a frozen (Organ A x Organ B) interaction arena!
// Pre-computed strictly from ACTUAL live donor organ runs (zero oracle peeks by NEMESIS!).
// Action semantics:
//   Binary reactions (RX0, RX1, RX3, RX4, RX5, RX6, RX7):
//     action = 1 if s_{t+1} > 0 else 0 -> score += act_gain[1] (if 1) else act_gain[0] (if 0)
//   4-Action reaction (RX2 Kintsugi x Palindromia):
//     action = 0 (s<=0: hold), 1 (1..8: Fano heal), 2 (9..24: Palindromia rewind), 3 (>24: hybrid)
React_Block :: struct {
	a:        [RG_TICKS]nm.Row,      // Organ A signal a_t (32 episodes packed in #simd[32]i8!)
	b:        [RG_TICKS]nm.Row,      // Organ B feedback b_t (32 episodes packed in #simd[32]i8!)
	diff:     [RG_TICKS]nm.Row,      // 1D differential signal sat_sub(a, b) for unmodified 1D NEMESIS!
	r0_act:   [RG_TICKS][RG_SIDE]u8, // Hand-crafted baseline reaction R0's action (0..3)
	gain:     [RG_TICKS][4][RG_SIDE]i16, // Exact integer reward of each lawful action on real frozen organs!
	is_quad:  bool,                  // true for 4-way RX2; false for binary reactions
}

// Live Donor Call Accounting (proves all 14 frozen donor packages actually executed!)
Donor_Call_Ledger :: struct {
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

// 64-byte cache-line-aligned zero-padding receipt for one REACTOGENESIS hunt!
RG_Receipt_64 :: struct #align(64) {
	champ_code:     u64,            // 0..8   Winning 2-organ stateful React_Program code
	champ_1d_code:  u64,            // 8..16  Winning unmodified 1D nm.Program code
	se_sum:         i64,            // 16..24 Paired episode sum(d_i) on FINAL
	se_sum_sq:      i64,            // 24..32 Paired episode sum(d_i^2) on FINAL
	root:           u64,            // 32..40 Receipt chain root
	final_r0:       i32,            // 40..44 Hand-crafted champion R0 score on blind FINAL
	final_1d:       i32,            // 44..48 Unmodified 1D NEMESIS champion score on FINAL
	final_2d:       i32,            // 48..52 Full 2-organ stateful Reaction NEMESIS score on FINAL
	machines_2d:    u32,            // 52..56 Distinct collapsed 2-organ reaction machines searched
	magic:          u32,            // 56..60 RG_MAGIC
	reaction:       RG_Reaction_Id, // 60..61
	verdict:        nm.Verdict,     // 61..62 DEFEATED / UNDEFEATED / NOT_CONFIRMED (3-SE exact!)
	verdict_1d:     nm.Verdict,     // 62..63
	rivals_beating: u8,             // 63..64
}
#assert(size_of(RG_Receipt_64) == 64 && align_of(RG_Receipt_64) == 64)

rg_receipt_hash :: proc "contextless" (r: ^RG_Receipt_64, prev: u64) -> u64 {
	h := nm.mix(prev, r.champ_code)
	h = nm.mix(h, r.champ_1d_code)
	h = nm.mix(h, u64(r.reaction) | (u64(r.verdict) << 8) | (u64(r.verdict_1d) << 16) | (u64(r.magic) << 32))
	h = nm.mix(h, u64(u32(r.final_r0)) | (u64(u32(r.final_2d)) << 32))
	h = nm.mix(h, u64(r.se_sum) ~ u64(r.se_sum_sq))
	return h
}

// Live CbWA Crystal Serialization of the entire crystallized Reaction Organ Table!
RG_Crystal_Table :: struct {
	magic:    u32,
	count:    u32,
	codes:    [RG_NUM_REACTIONS]u64,
	verdicts: [RG_NUM_REACTIONS]u8,
	finals:   [RG_NUM_REACTIONS]i32,
	r0_vals:  [RG_NUM_REACTIONS]i32,
}

rg_cbwa_seal_and_verify :: proc(tbl: ^RG_Crystal_Table, ledger: ^Donor_Call_Ledger) -> (ok: bool, restored: RG_Crystal_Table, ser_bytes: u64) {
	// Explicit little-endian serialization (zero struct padding!)
	buf: [256]u8
	off := 0
	put_u32 :: #force_inline proc "contextless" (b: []u8, o: ^int, v: u32) {
		for i in 0 ..< 4 { b[o^ + i] = u8(v >> uint(i * 8)) }; o^ += 4
	}
	put_u64 :: #force_inline proc "contextless" (b: []u8, o: ^int, v: u64) {
		for i in 0 ..< 8 { b[o^ + i] = u8(v >> uint(i * 8)) }; o^ += 8
	}
	get_u32 :: #force_inline proc "contextless" (b: []u8, o: ^int) -> (v: u32) {
		for i in 0 ..< 4 { v |= u32(b[o^ + i]) << uint(i * 8) }; o^ += 4; return
	}
	get_u64 :: #force_inline proc "contextless" (b: []u8, o: ^int) -> (v: u64) {
		for i in 0 ..< 8 { v |= u64(b[o^ + i]) << uint(i * 8) }; o^ += 8; return
	}

	put_u32(buf[:], &off, tbl.magic)
	put_u32(buf[:], &off, tbl.count)
	for i in 0 ..< RG_NUM_REACTIONS {
		put_u64(buf[:], &off, tbl.codes[i])
		buf[off] = tbl.verdicts[i]; off += 1
		put_u32(buf[:], &off, u32(tbl.finals[i]))
		put_u32(buf[:], &off, u32(tbl.r0_vals[i]))
	}
	ser_bytes = u64(off)
	payload := buf[:off]

	dig: [32]u8
	ctx: sha2.Context_256
	sha2.init_256(&ctx); sha2.update(&ctx, payload); sha2.final(&ctx, dig[:])

	contract := cbwa.Continuation_Contract{
		gen_id = 1, contract_tier = .Revision_Capable_Crystal, capability_loss_mask = 0,
		continuation_err_bound_micro = 0, event_count = u64(tbl.count), max_causal_height = tbl.count,
		live_root_count = tbl.count, active_law_count = tbl.count,
		model_summary_digest = dig, proof_frontier_digest = dig,
		generation_state_digest = dig, declared_menu_digest = dig, cold_history_digest = dig,
	}
	zdig: [32]u8
	sealed, sv := cbwa.seal_generation_envelope(contract, 0, zdig); ledger.cbwa_v2_calls += 1
	if sv != .Ok { return false, {}, ser_bytes }
	hv := cbwa.verify_gen_chain_handoff(&sealed, .Revision_Capable_Crystal, 0, zdig); ledger.cbwa_v2_calls += 1
	if hv != .Ok { return false, {}, ser_bytes }

	rec := [1]cbwa.Cold_History_Record{{event_id = 1, causal_height = 1, offset = 0, byte_count = u32(off), digest = dig}}
	cryst := cbwa.Cold_History_Crystal_View{gen_id = 1, archive_digest = dig, bytes = payload, records = rec[:]}
	eids := [1]u64{1}; views: [1]cbwa.History_Record_View
	w, rst := cbwa.reconstitute_from_sealed_generation(&sealed, &cryst, eids[:], views[:]); ledger.cbwa_v2_calls += 1
	if rst != .Ok || w != 1 || len(views[0].bytes) != off { return false, {}, ser_bytes }

	ro := 0
	rb := views[0].bytes
	restored.magic = get_u32(rb, &ro)
	restored.count = get_u32(rb, &ro)
	for i in 0 ..< RG_NUM_REACTIONS {
		restored.codes[i] = get_u64(rb, &ro)
		restored.verdicts[i] = rb[ro]; ro += 1
		restored.finals[i] = i32(get_u32(rb, &ro))
		restored.r0_vals[i] = i32(get_u32(rb, &ro))
	}
	ok = (restored == tbl^)
	return ok, restored, ser_bytes
}
