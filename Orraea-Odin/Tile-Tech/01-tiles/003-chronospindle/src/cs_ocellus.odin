package chronospindle

// ============================================================================
// Chronospindle Shared Boundary ABI (The Ocelli Contract - Integer-Exact)
// Mirrors orraea-eyes/ocellus_abi_v2/ocellus_abi_v2.odin EXACTLY:
//   - 64 B exact, #align(64), all 13 field offsets identical (0..60).
//   - Wave 1 (0..6), Wave 2 (7..10), Glasswing (11..14) preserved verbatim.
//   - Additive Chronospindle sibling slots 15..18.
//   - Includes self-contained F2 dual contradiction witness (w^T M=0, w^T b=1)
//     for the quantum_mind 3-liar seam (w = 0b111).
// Pure integer, zero floats.
// ============================================================================

import "core:math/bits"

Ocellus_Kind :: enum u8 {
	Folded_Motion        = 0,  // Wave 1 Eye I
	Horizon_Scale        = 1,  // Wave 1 Eye II
	Wavefront_Art        = 2,  // Wave 1 Eye III
	Blind_Scout          = 3,  // Wave 1 Eye IV
	Dialectic            = 4,  // Wave 1 Eye V
	Fiber_Time           = 5,  // Wave 1 Eye VI
	Physical_Page        = 6,  // Wave 1 Eye VII
	Bionic_Chronos       = 7,  // Wave 2
	Bionic_Penumbra      = 8,  // Wave 2
	Bionic_Metasurface   = 9,  // Wave 2
	Quantum_Mind         = 10, // Wave 2
	Glasswing_Moment     = 11, // Glasswing
	Glasswing_Shortlist  = 12, // Glasswing
	Glasswing_Shelter    = 13, // Glasswing
	Glasswing_Meta       = 14, // Glasswing
	Chrono_Echo          = 15, // Chronospindle Wing I: lag tau*, anti-sticky rho < 0
	Chrono_Veil          = 16, // Chronospindle Wing II: asymmetric K / Ray Scan / OTP parity
	Chrono_Chrysalis     = 17, // Chronospindle Wing III: multi-state discovery / time-arrow / hinge
	Chrono_Continuance   = 18, // Chronospindle Wing IV: Two-Tier Rent / SEAM-02 / Vernalis / W8 drift
}

Belnap_Val :: enum u8 {
	Neither   = 0,
	True      = 1,
	False     = 2,
	Contested = 3,
}

Identity_Status :: enum u8 {
	Unresolved_Identity = 0,
	Confirmed_Distinct  = 1,
	Confirmed_Tie       = 2,
	Refused_Fail_Closed = 3,
}

Ocellus_Gear :: enum u8 {
	Iron_Exact      = 0,
	Razor_Conformal = 1,
}

OCELLUS_FLAG_NONE             :: u32(0)
OCELLUS_FLAG_IS_DERIVED       :: u32(1 << 0)
OCELLUS_FLAG_IS_PROVISIONAL   :: u32(1 << 1)
OCELLUS_FLAG_SLIP_QUARANTINED :: u32(1 << 2)
OCELLUS_FLAG_RETRACTED        :: u32(1 << 3)
OCELLUS_FLAG_TOMBSTONED       :: u32(1 << 4)
OCELLUS_FLAG_PERTURBING_PROBE :: u32(1 << 5)
OCELLUS_FLAG_EXACT_ZERO       :: u32(1 << 6)
OCELLUS_FLAG_RESERVED_MASK    :: u32(0xFFFF_0000)

Ocellus_Receipt :: struct #align(64) {
	subject_a:          u64,             // 0..8
	subject_b:          u64,             // 8..16
	bound_lo:           i64,             // 16..24
	bound_hi:           i64,             // 24..32
	available_epoch:    u64,             // 32..40
	origin_and_witness: u64,             // 40..48
	probe_cost:         u32,             // 48..52
	consult_mask:       u32,             // 52..56
	ocellus:            Ocellus_Kind,    // 56
	belnap:             Belnap_Val,      // 57
	identity:           Identity_Status, // 58
	gear:               u8,              // 59
	flags:              u32,             // 60..64
}
#assert(size_of(Ocellus_Receipt) == 64 && align_of(Ocellus_Receipt) == 64)
#assert(offset_of(Ocellus_Receipt, subject_a) == 0)
#assert(offset_of(Ocellus_Receipt, subject_b) == 8)
#assert(offset_of(Ocellus_Receipt, bound_lo) == 16)
#assert(offset_of(Ocellus_Receipt, bound_hi) == 24)
#assert(offset_of(Ocellus_Receipt, available_epoch) == 32)
#assert(offset_of(Ocellus_Receipt, origin_and_witness) == 40)
#assert(offset_of(Ocellus_Receipt, probe_cost) == 48)
#assert(offset_of(Ocellus_Receipt, consult_mask) == 52)
#assert(offset_of(Ocellus_Receipt, ocellus) == 56)
#assert(offset_of(Ocellus_Receipt, belnap) == 57)
#assert(offset_of(Ocellus_Receipt, identity) == 58)
#assert(offset_of(Ocellus_Receipt, gear) == 59)
#assert(offset_of(Ocellus_Receipt, flags) == 60)

CS_Probe_Action :: struct {
	probe_cost:       u32,
	is_perturbing:    bool,
	consult_region_r: u32,
}

CS_Causal_Stamp :: struct {
	source_epoch:    u64,
	available_epoch: u64,
	origin_root:     u64,
}

cs_belnap_join :: #force_inline proc "contextless" (a, b: Belnap_Val) -> Belnap_Val {
	return Belnap_Val(u8(a) | u8(b))
}

cs_ocellus_refused :: proc "contextless" (
	ocellus:         Ocellus_Kind,
	subject_a:       u64,
	subject_b:       u64,
	available_epoch: u64,
	action:          CS_Probe_Action,
	extra_flags:     u32 = OCELLUS_FLAG_NONE,
) -> Ocellus_Receipt {
	flags := (extra_flags & ~OCELLUS_FLAG_RESERVED_MASK) | OCELLUS_FLAG_SLIP_QUARANTINED
	if action.is_perturbing { flags |= OCELLUS_FLAG_PERTURBING_PROBE }
	return Ocellus_Receipt{
		subject_a       = subject_a,
		subject_b       = subject_b,
		available_epoch = available_epoch,
		probe_cost      = action.probe_cost,
		consult_mask    = action.consult_region_r,
		ocellus         = ocellus,
		belnap          = .Neither,
		identity        = .Refused_Fail_Closed,
		gear            = u8(Ocellus_Gear.Iron_Exact),
		flags           = flags,
	}
}

cs_ocellus_make_receipt :: proc "contextless" (
	ocellus:            Ocellus_Kind,
	subject_a:          u64,
	subject_b:          u64,
	bound_lo:           i64,
	bound_hi:           i64,
	causal:             CS_Causal_Stamp,
	split_witness_hash: u64,
	belnap:             Belnap_Val,
	identity:           Identity_Status,
	gear:               Ocellus_Gear,
	action:             CS_Probe_Action,
	extra_flags:        u32 = OCELLUS_FLAG_NONE,
) -> (Ocellus_Receipt, bool) {
	if causal.source_epoch > causal.available_epoch {
		return cs_ocellus_refused(ocellus, subject_a, subject_b, causal.available_epoch, action, extra_flags), false
	}
	if bound_lo > bound_hi {
		return cs_ocellus_refused(ocellus, subject_a, subject_b, causal.available_epoch, action, extra_flags), false
	}
	if identity == .Confirmed_Distinct && split_witness_hash == 0 {
		return cs_ocellus_refused(ocellus, subject_a, subject_b, causal.available_epoch, action, extra_flags), false
	}
	flags := extra_flags & ~OCELLUS_FLAG_RESERVED_MASK
	if action.is_perturbing { flags |= OCELLUS_FLAG_PERTURBING_PROBE }
	if belnap != .Neither && bound_lo == 0 && bound_hi == 0 {
		flags |= OCELLUS_FLAG_EXACT_ZERO
	}
	ow := causal.origin_root ~ split_witness_hash
	if identity == .Confirmed_Distinct && ow == 0 {
		ow = split_witness_hash
	}
	return Ocellus_Receipt{
		subject_a          = subject_a,
		subject_b          = subject_b,
		bound_lo           = bound_lo,
		bound_hi           = bound_hi,
		available_epoch    = causal.available_epoch,
		origin_and_witness = ow,
		probe_cost         = action.probe_cost,
		consult_mask       = action.consult_region_r,
		ocellus            = ocellus,
		belnap             = belnap,
		identity           = identity,
		gear               = u8(gear),
		flags              = flags,
	}, true
}

// Self-contained F2 dual solver & witness verifier (quantum_mind 3-liar seam).
// Checks w^T M = 0 (mod 2) and w^T b = 1 (mod 2).
cs_f2_verify_dual :: proc "contextless" (rows: []u64, rhs: []u8, dual_mask: u64) -> bool {
	if dual_mask == 0 || len(rows) > 64 || len(rhs) < len(rows) { return false }
	if len(rows) < 64 && (dual_mask >> uint(len(rows))) != 0 { return false }
	chk_a: u64 = 0
	chk_b: u8 = 0
	for i in 0..<len(rows) {
		if ((dual_mask >> uint(i)) & 1) != 0 {
			chk_a ~= rows[i]
			chk_b ~= rhs[i] & 1
		}
	}
	return chk_a == 0 && chk_b == 1
}

cs_f2_solve_or_dual :: proc "contextless" (rows: []u64, rhs: []u8) -> (sat: bool, dual_mask: u64, valid_cert: bool) {
	if len(rows) > 64 || len(rhs) < len(rows) { return false, 0, false }
	piv_a: [64]u64
	piv_b: [64]u8
	piv_comb: [64]u64
	piv_used: [64]bool
	for i in 0..<len(rows) {
		a := rows[i]
		b := rhs[i] & 1
		comb := u64(1) << uint(i)
		for a != 0 {
			p := 63 - int(bits.count_leading_zeros(a))
			if piv_used[p] {
				a ~= piv_a[p]
				b ~= piv_b[p]
				comb ~= piv_comb[p]
			} else {
				piv_a[p] = a
				piv_b[p] = b
				piv_comb[p] = comb
				piv_used[p] = true
				break
			}
		}
		if a == 0 && b == 1 {
			return false, comb, cs_f2_verify_dual(rows, rhs, comb)
		}
	}
	return true, 0, true
}

// Emit a Chrono_Continuance receipt verifying the W8 Ambiguous hold on 1st trigger.
cs_ocellus_emit_drift_check :: proc "contextless" (
	subject: u64,
	ambiguous: bool,
	kind: u8,
	epoch: u64,
) -> (Ocellus_Receipt, bool) {
	causal := CS_Causal_Stamp{source_epoch = epoch, available_epoch = epoch, origin_root = 0x4353_0008}
	act := CS_Probe_Action{probe_cost = 1, is_perturbing = false, consult_region_r = 0x10}
	if ambiguous {
		return cs_ocellus_make_receipt(
			.Chrono_Continuance, subject, 0, 0, 1, causal, 0,
			.Neither, .Unresolved_Identity, .Iron_Exact, act, OCELLUS_FLAG_IS_PROVISIONAL,
		)
	}
	wit := cs_mix64(0x4353_D81F, subject ~ u64(kind))
	return cs_ocellus_make_receipt(
		.Chrono_Continuance, subject, u64(kind), i64(kind), i64(kind), causal, wit,
		.True, .Confirmed_Distinct, .Iron_Exact, act, OCELLUS_FLAG_IS_DERIVED,
	)
}
