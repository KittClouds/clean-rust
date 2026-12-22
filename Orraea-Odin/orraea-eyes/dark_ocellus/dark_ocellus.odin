package dark_ocellus

import abi "../ocellus_abi"

// ── Thin Read-Only Adapter: Dark_Evidence_64 -> ocellus_abi.Ocellus_Receipt ───
// Six bright shutters stay closed: imports ../ocellus_abi ONLY.
// Zero floating-point logic inside adapter mapping (exact integer bounds |v| <= 2^53).

DARK_FLAG_TACTILE_ANCHOR     :: u8(1 << 0)
DARK_FLAG_BELAY_VETO_ONLY    :: u8(1 << 1)
DARK_FLAG_CORR_NOISE_SUSPECT :: u8(1 << 2)
DARK_FLAG_K_GT_5_CAP         :: u8(1 << 3)

Dark_Verdict_Kind :: enum u8 {
	Dark_Quiet_Certified     = 0,
	Dark_Hole_Confirmed      = 1,
	Dark_Linear_Decoded      = 2,
	Dark_Bilinear_Decoded    = 3,
	Dark_Refused_Fail_Closed = 4,
	Dark_Ambiguous_Bisect    = 5,
}

// Zero-truncation 64-byte cache-line ABI (mirrors exuvia.Dark_Evidence_64 byte-for-byte).
Dark_Evidence_64 :: struct #align(64) {
	witness_num:    i64,               // 0..8
	witness_den:    i64,               // 8..16 (>= 1)
	void_mask:      u64,               // 16..24 (full 64-slot void footprint)
	consult_mask:   u64,               // 24..32 (full 64-slot ConsultsOnly footprint)
	origin_root:    u64,               // 32..40 (anchor root -> Proposition_Contract_Table)
	ebch_syndrome:  u16,               // 40..42
	h1_modulus:     u16,               // 42..44
	h1_residual:    u16,               // 44..46
	decoded_slot_a: u8,                // 46..47 (0..63 or 0xFF)
	decoded_slot_b: u8,                // 47..48 (0..63 or 0xFF)
	probe_cost:     u32,               // 48..52
	reopen_bytes:   u32,               // 52..56
	kind:           Dark_Verdict_Kind, // 56..57
	cause_mask:     u8,                // 57..58
	belnap:         u8,                // 58..59
	flags:          u8,                // 59..60
	gen_epoch:      u32,               // 60..64
}

#assert(size_of(Dark_Evidence_64) == 64)
#assert(align_of(Dark_Evidence_64) == 64)
#assert(offset_of(Dark_Evidence_64, witness_num) == 0)
#assert(offset_of(Dark_Evidence_64, witness_den) == 8)
#assert(offset_of(Dark_Evidence_64, void_mask) == 16)
#assert(offset_of(Dark_Evidence_64, consult_mask) == 24)
#assert(offset_of(Dark_Evidence_64, origin_root) == 32)
#assert(offset_of(Dark_Evidence_64, ebch_syndrome) == 40)
#assert(offset_of(Dark_Evidence_64, h1_modulus) == 42)
#assert(offset_of(Dark_Evidence_64, h1_residual) == 44)
#assert(offset_of(Dark_Evidence_64, decoded_slot_a) == 46)
#assert(offset_of(Dark_Evidence_64, decoded_slot_b) == 47)
#assert(offset_of(Dark_Evidence_64, probe_cost) == 48)
#assert(offset_of(Dark_Evidence_64, reopen_bytes) == 52)
#assert(offset_of(Dark_Evidence_64, kind) == 56)
#assert(offset_of(Dark_Evidence_64, cause_mask) == 57)
#assert(offset_of(Dark_Evidence_64, belnap) == 58)
#assert(offset_of(Dark_Evidence_64, flags) == 59)
#assert(offset_of(Dark_Evidence_64, gen_epoch) == 60)

MAX_EXACT_I64_F64 :: i64(1) << 53 // 9_007_199_254_740_992

// Fold 64-bit consult_mask deterministically into 32-bit Ocellus_Receipt.consult_mask
// strictly for ABI projection while Dark_Evidence_64 keeps full 64-bit untruncated!
@(private)
fold_consult_digest :: #force_inline proc "contextless" (m: u64) -> u32 {
	lo := u32(m)
	hi := u32(m >> 32)
	return lo ~ ((hi << 13) | (hi >> 19))
}

project_dark_to_ocellus :: proc "contextless" (
	ev:              Dark_Evidence_64,
	source_epoch:    u64,
	available_epoch: u64,
) -> (abi.Ocellus_Receipt, bool) {
	action := abi.Probe_Action{
		probe_cost       = ev.probe_cost,
		is_perturbing    = false,
		consult_region_r = fold_consult_digest(ev.consult_mask),
	}
	// Fail-closed checks: witness_den >= 1, |witness_num| <= 2^53, |witness_den| <= 2^53
	if ev.witness_den < 1 || ev.witness_den > MAX_EXACT_I64_F64 {
		return abi.ocellus_refused(.Blind_Scout, u64(ev.decoded_slot_a), u64(ev.decoded_slot_b), available_epoch, action), false
	}
	if ev.witness_num > MAX_EXACT_I64_F64 || ev.witness_num < -MAX_EXACT_I64_F64 {
		return abi.ocellus_refused(.Blind_Scout, u64(ev.decoded_slot_a), u64(ev.decoded_slot_b), available_epoch, action), false
	}
	if ev.kind == .Dark_Refused_Fail_Closed {
		return abi.ocellus_refused(.Blind_Scout, u64(ev.decoded_slot_a), u64(ev.decoded_slot_b), available_epoch, action), false
	}

	// Exact integer projection: when den == 1, [num, num] is exact; otherwise outward integer floor/ceil!
	lo_i: i64 = ev.witness_num / ev.witness_den
	rem := ev.witness_num % ev.witness_den
	hi_i: i64 = lo_i
	if rem > 0 {
		hi_i = lo_i + 1
	} else if rem < 0 {
		lo_i = lo_i - 1
	}

	b_val := abi.Belnap_Val(ev.belnap & 0x03)
	id_st := abi.Identity_Status.Unresolved_Identity
	if ev.origin_root != 0 && (ev.kind == .Dark_Linear_Decoded || ev.kind == .Dark_Bilinear_Decoded || ev.kind == .Dark_Hole_Confirmed) {
		id_st = .Confirmed_Distinct
	}

	extra_flags := abi.OCELLUS_FLAG_IS_DERIVED
	if (ev.flags & DARK_FLAG_CORR_NOISE_SUSPECT) != 0 {
		extra_flags |= abi.OCELLUS_FLAG_SLIP_QUARANTINED
	}
	if (ev.flags & DARK_FLAG_BELAY_VETO_ONLY) != 0 {
		extra_flags |= abi.OCELLUS_FLAG_IS_PROVISIONAL
	}

	// Note: O_veto is strictly kept separate via flags.bit1 / provisional; never silently forged.
	stamp := abi.Causal_Stamp{
		source_epoch    = source_epoch,
		available_epoch = available_epoch,
		origin_root     = ev.origin_root,
	}
	return abi.ocellus_make_receipt(
		.Blind_Scout,
		u64(ev.decoded_slot_a),
		u64(ev.decoded_slot_b),
		f64(lo_i),
		f64(hi_i),
		stamp,
		ev.origin_root,
		b_val,
		id_st,
		.Iron_Exact,
		action,
		extra_flags,
	)
}
