package attn_law

// ============================================================================
// ATTENTION-GEN2 · attn-law-a001
// Conservative Pair-Sparse QK-Law Attention (Pass III Minted Native Core)
// Zero floats, zero `do`, zero division/modulo operators in `src/`.
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

import "core:crypto/sha2"
import cbwa "../../cbwa-v2/src"

AL_MAGIC     :: u32(0x414C_0001) // "AL" v1
AL_FMT_VER   :: u16(1)
AL_CHAIN_SEED :: u64(0xA774_1A01_0000_0001)

AL_SAFE_FOLD_CEIL :: i64(1 << 20)
AL_BANK_SIZE      :: 512
AL_NUM_HEADS      :: 16
AL_HEAD_DIM       :: 8
AL_TOP_K          :: 16
AL_CAND_MAX       :: 32
AL_NUM_SEGS       :: 8
AL_SEG_SIZE       :: 64
AL_NUM_QUERIES    :: 4
AL_OBS_MAX        :: 128

// Grammars (aligned bit-for-bit with act_law & Pass III crucible)
GRAM_C0_HALFSPACE :: u8(0)
GRAM_C1_INTERVAL  :: u8(1)
GRAM_C2_PARITY    :: u8(2)
GRAM_C3_BILINEAR  :: u8(3)

// 4-valued Belnap epistemic states
BELNAP_UNKNOWN   :: u8(0)
BELNAP_TRUE      :: u8(1)
BELNAP_FALSE     :: u8(2)
BELNAP_CONTESTED :: u8(3)

// Conflict split axes
SPLIT_NONE      :: u8(0)
SPLIT_TEMPORAL  :: u8(1)
SPLIT_X0_SIGN   :: u8(2)
SPLIT_CTX_PAR   :: u8(3)
SPLIT_QUARTER_4 :: u8(4)
SPLIT_UNALIGNED :: u8(5)

// Governance statuses
ST_GOVERNED_EXACT      :: u8(0)
ST_CONTESTED_SPLIT     :: u8(1)
ST_CONTESTED_MULTI     :: u8(2)
ST_CONTESTED_UNALIGNED :: u8(3)
ST_NO_GOVERNOR         :: u8(4)
ST_REFUSED_OVERFLOW    :: u8(5)
ST_REFUSED_VETOED      :: u8(6)

// Organ IDs for 64-byte receipt ledger
AL_Organ :: enum u8 {
	SILENCE_CAP     = 0,
	SCONV_INDUCTION = 1,
	NESTED_BRACKETS = 2,
	CONTESTED_AUDIT = 3,
	DOSA_512_SCREEN = 4,
	CRYO_STREAM     = 5,
	BAND_POTENCY    = 6,
	CBWA_SEAL       = 7,
}

// 8-byte Law Atom (matches act_law Law_Atom layout)
Law_Atom_8 :: struct {
	grammar: u8,  // 0
	var_idx: u8,  // 1 (0=x0, 1=x1)
	flag:    u8,  // 2 (C0: dir_lt, C2: parity, C3: shift)
	mask:    u8,  // 3 (C2: context bitmask)
	lo:      i8,  // 4 (C0/C3: theta, C1: lo)
	hi:      i8,  // 5 (C1: hi exclusive)
	m:       i8,  // 6 (slope / bilinear scale)
	b:       i8,  // 7 (bias / interval constant)
}
#assert(size_of(Law_Atom_8) == 8)

// 64-byte Zero-Padding Receipt (largest-to-smallest ordered, #align(64))
Attn_Law_Receipt_64 :: struct #align(64) {
	result_u64:   u64, // 0..8
	aux_u64:      u64, // 8..16
	delta_l1_i64: i64, // 16..24
	resid_l1_i64: i64, // 24..32
	state_epoch:  u64, // 32..40
	origin_root:  u64, // 40..48 (chained hash excluding self)
	ops_u32:      u32, // 48..52
	magic:        u32, // 52..56
	flags_u16:    u16, // 56..58
	fmt_ver:      u16, // 58..60
	organ:        AL_Organ, // 60
	status:       u8,  // 61
	split_axis:   u8,  // 62
	reserved_u8:  u8,  // 63
}
#assert(size_of(Attn_Law_Receipt_64) == 64 && align_of(Attn_Law_Receipt_64) == 64)
#assert(offset_of(Attn_Law_Receipt_64, result_u64) == 0)
#assert(offset_of(Attn_Law_Receipt_64, aux_u64) == 8)
#assert(offset_of(Attn_Law_Receipt_64, delta_l1_i64) == 16)
#assert(offset_of(Attn_Law_Receipt_64, resid_l1_i64) == 24)
#assert(offset_of(Attn_Law_Receipt_64, state_epoch) == 32)
#assert(offset_of(Attn_Law_Receipt_64, origin_root) == 40)
#assert(offset_of(Attn_Law_Receipt_64, ops_u32) == 48)
#assert(offset_of(Attn_Law_Receipt_64, magic) == 52)
#assert(offset_of(Attn_Law_Receipt_64, flags_u16) == 56)
#assert(offset_of(Attn_Law_Receipt_64, fmt_ver) == 58)
#assert(offset_of(Attn_Law_Receipt_64, organ) == 60)
#assert(offset_of(Attn_Law_Receipt_64, status) == 61)
#assert(offset_of(Attn_Law_Receipt_64, split_axis) == 62)

// 64-byte Zero-Padding Cryostasis Latch State (persisted in Cold-H crystal!)
Attn_Law_Cryo_State_64 :: struct #align(64) {
	active_mask:    u64, // 0..8
	epoch_id:       u64, // 8..16
	resid_sum:      i64, // 16..24
	state_hash:     u64, // 24..32
	ticks_seen:     u32, // 32..36
	scans_used:     u32, // 36..40
	glitch_hits:    u32, // 40..44
	drift_count:    u32, // 44..48
	locked_law_id:  i32, // 48..52
	frozen:         u8,  // 52
	suspicion_u4:   u8,  // 53
	confirm_streak: u8,  // 54
	thaw_thresh:    u8,  // 55
	freeze_streak:  u8,  // 56
	last_status:    u8,  // 57
	last_split:     u8,  // 58
	reserved_u8:    u8,  // 59
	magic:          u32, // 60..64
}
#assert(size_of(Attn_Law_Cryo_State_64) == 64 && align_of(Attn_Law_Cryo_State_64) == 64)
#assert(offset_of(Attn_Law_Cryo_State_64, locked_law_id) == 48)
#assert(offset_of(Attn_Law_Cryo_State_64, magic) == 60)

// Pure integer helpers (zero division, zero floats)
iabs32 :: #force_inline proc "contextless" (x: i32) -> i32 {
	return -x if x < 0 else x
}

iabs64 :: #force_inline proc "contextless" (x: i64) -> i64 {
	return -x if x < 0 else x
}

mix64 :: #force_inline proc "contextless" (v: u64) -> u64 {
	z := v
	z = (z ~ (z >> 30)) * 0xbf58476d1ce4e5b9
	z = (z ~ (z >> 27)) * 0x94d049bb133111eb
	return z ~ (z >> 31)
}

chain_root :: proc "contextless" (prev: u64, r: ^Attn_Law_Receipt_64) -> u64 {
	words := transmute([8]u64)r^
	h := prev
	for w, i in words {
		if i == 5 { continue } // exclude origin_root itself
		h = mix64(h ~ w)
	}
	return h
}

Ledger :: struct {
	root:  u64,
	epoch: u64,
}

seal_receipt :: proc "contextless" (l: ^Ledger, r: ^Attn_Law_Receipt_64) {
	l.epoch += 1
	r.state_epoch = l.epoch
	r.magic = AL_MAGIC
	r.fmt_ver = AL_FMT_VER
	r.origin_root = chain_root(l.root, r)
	l.root = r.origin_root
}

verify_receipt_chain :: proc "contextless" (seed: u64, recs: []Attn_Law_Receipt_64) -> (ok: bool, final_root: u64) {
	h := seed
	for i in 0 ..< len(recs) {
		r := recs[i]
		if r.magic != AL_MAGIC || r.fmt_ver != AL_FMT_VER || r.state_epoch != u64(i + 1) {
			return false, h
		}
		exp := chain_root(h, &r)
		if r.origin_root != exp { return false, h }
		h = exp
	}
	return true, h
}

// Division-free PRNG (counter -> SplitMix64)
Rng :: struct { s: u64 }

rng_next :: #force_inline proc "contextless" (r: ^Rng) -> u64 {
	r.s += 0x9e3779b97f4a7c15
	return mix64(r.s)
}

rng_below :: #force_inline proc "contextless" (r: ^Rng, n: int) -> int {
	return int((rng_next(r) >> 32) * u64(n) >> 32)
}

rng_range :: #force_inline proc "contextless" (r: ^Rng, lo, hi: i32) -> i32 {
	return lo + i32(rng_below(r, int(hi - lo) + 1))
}

// Live cbwa-v2 crystal seal & byte-exact reconstitution of Cryostasis state + receipts!
al_cbwa_seal_state :: proc(
	cryo: ^Attn_Law_Cryo_State_64,
	recs: []Attn_Law_Receipt_64,
) -> (ok: bool, ser_bytes: u64, sha_out: [32]u8) {
	total := 64 + len(recs) * 64
	buf := make([]u8, total)
	defer delete(buf)
	cb := transmute([64]u8)cryo^
	for i in 0 ..< 64 { buf[i] = cb[i] }
	for ri in 0 ..< len(recs) {
		rb := transmute([64]u8)recs[ri]
		base := 64 + ri * 64
		for i in 0 ..< 64 { buf[base + i] = rb[i] }
	}
	ser_bytes = u64(total)
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, buf)
	sha2.final(&ctx, sha_out[:])

	contract := cbwa.Continuation_Contract{
		gen_id = 1,
		contract_tier = .Revision_Capable_Crystal,
		capability_loss_mask = 0,
		continuation_err_bound_micro = 0,
		event_count = u64(len(recs)),
		max_causal_height = 1,
		live_root_count = 1,
		active_law_count = 1,
		model_summary_digest = sha_out,
		proof_frontier_digest = sha_out,
		generation_state_digest = sha_out,
		declared_menu_digest = sha_out,
		cold_history_digest = sha_out,
	}
	zdig: [32]u8
	sealed, sv := cbwa.seal_generation_envelope(contract, 0, zdig)
	if sv != .Ok { return false, ser_bytes, sha_out }
	hv := cbwa.verify_gen_chain_handoff(&sealed, .Revision_Capable_Crystal, 0, zdig)
	if hv != .Ok { return false, ser_bytes, sha_out }
	rec_meta := [1]cbwa.Cold_History_Record{{
		event_id = 1,
		causal_height = 1,
		offset = 0,
		byte_count = u32(total),
		digest = sha_out,
	}}
	cryst := cbwa.Cold_History_Crystal_View{
		gen_id = 1,
		archive_digest = sha_out,
		bytes = buf,
		records = rec_meta[:],
	}
	eids := [1]u64{1}
	views: [1]cbwa.History_Record_View
	w, rst := cbwa.reconstitute_from_sealed_generation(&sealed, &cryst, eids[:], views[:])
	if rst != .Ok || w != 1 || len(views[0].bytes) != total { return false, ser_bytes, sha_out }
	for i in 0 ..< total {
		if views[0].bytes[i] != buf[i] { return false, ser_bytes, sha_out }
	}
	return true, ser_bytes, sha_out
}
