package ocellus_abi_v2

import "core:math"

// ============================================================================
// Spider-Eye Shared Boundary ABI v2 (The Ocelli Contract - Wave 2)
// Additive successor to ocellus_abi (Wave 1 remains frozen and untouched).
// Identical 64-byte #align(64) layout (all 13 field offsets preserved),
// built-in +/-Inf rejection in ocellus_make_receipt and
// ocellus_compare_pair_epistemic, plus Wave 2 Ocellus_Kind slots 7..10.
// ============================================================================

Ocellus_Kind :: enum u8 {
	Folded_Motion      = 0,  // Wave 1 Eye I:   Eye of Motion
	Horizon_Scale      = 1,  // Wave 1 Eye II:  Eye of Scale & Saturation
	Wavefront_Art      = 2,  // Wave 1 Eye III: Eye of Light-Cones
	Blind_Scout        = 3,  // Wave 1 Eye IV:  Eye of Darkness
	Dialectic          = 4,  // Wave 1 Eye V:   Eye of Interrogation
	Fiber_Time         = 5,  // Wave 1 Eye VI:  Eye of Continuation
	Physical_Page      = 6,  // Wave 1 Eye VII: Eye of Silicon
	Bionic_Chronos     = 7,  // Wave 2: Bronze Chronos Eye
	Bionic_Penumbra    = 8,  // Wave 2: Silver Penumbra Eye
	Bionic_Metasurface = 9,  // Wave 2: Gold Metasurface Eye
	Quantum_Mind       = 10, // Wave 2: The Thinking Quantum Mind's Eye
}

Belnap_Val :: enum u8 {
	Neither   = 0, // No evidence / unresolved (never coerced to 0.0 / False)
	True      = 1, // Certified support
	False     = 2, // Certified exclusion / split
	Contested = 3, // Direct contradiction (never averaged into a tie!)
}

Identity_Status :: enum u8 {
	Unresolved_Identity = 0, // Quotient_Cell default
	Confirmed_Distinct  = 1, // Backed by explicit split_witness_hash
	Confirmed_Tie       = 2, // Permutation-invariant tie (no raw-handle tiebreak)
	Refused_Fail_Closed = 3, // Score-only anchor, cycle, stale epoch, Inf/NaN, or fence trip
}

Ocellus_Gear :: enum u8 {
	Iron_Exact      = 0,
	Razor_Conformal = 1,
}

// Proposed bit alignment with MARTYRIA witness plane columns 48..63.
OCELLUS_FLAG_NONE             :: u32(0)
OCELLUS_FLAG_IS_DERIVED       :: u32(1 << 0) // col 48: derived conclusion
OCELLUS_FLAG_IS_PROVISIONAL   :: u32(1 << 1) // col 49: provisional / pending verification
OCELLUS_FLAG_SLIP_QUARANTINED :: u32(1 << 2) // col 50: quarantined after slip/defect
OCELLUS_FLAG_RETRACTED        :: u32(1 << 3) // col 51: retracted receipt/witness
OCELLUS_FLAG_TOMBSTONED       :: u32(1 << 4) // col 52: retired / tombstoned identity
OCELLUS_FLAG_PERTURBING_PROBE :: u32(1 << 5) // col 53: probe perturbed world (vs passive)
OCELLUS_FLAG_EXACT_ZERO       :: u32(1 << 6) // col 54: certified numeric zero (not missing)
OCELLUS_FLAG_RESERVED_MASK    :: u32(0xFFFF_0000)

// 64 bytes exact (1 cache line). Zero heap pointers. Permutation-invariant.
Ocellus_Receipt :: struct #align(64) {
	subject_a:          u64,
	subject_b:          u64,
	bound_lo:           f64,
	bound_hi:           f64,
	available_epoch:    u64,
	origin_and_witness: u64,
	probe_cost:         u32,
	consult_mask:       u32,
	ocellus:            Ocellus_Kind,
	belnap:             Belnap_Val,
	identity:           Identity_Status,
	gear:               u8,
	flags:              u32,
}

#assert(size_of(Ocellus_Receipt) == 64)
#assert(align_of(Ocellus_Receipt) == 64)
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

belnap_join :: proc "contextless" (a, b: Belnap_Val) -> Belnap_Val {
	return Belnap_Val(u8(a) | u8(b))
}

Probe_Action :: struct {
	probe_cost:       u32,
	is_perturbing:    bool,
	consult_region_r: u32,
}

Causal_Stamp :: struct {
	source_epoch:    u64,
	available_epoch: u64,
	origin_root:     u64,
}

@(private)
is_finite_f64 :: #force_inline proc "contextless" (x: f64) -> bool {
	return !math.is_nan(x) && !math.is_inf(x, 0)
}

ocellus_refused :: proc "contextless" (
	ocellus:         Ocellus_Kind,
	subject_a:       u64,
	subject_b:       u64,
	available_epoch: u64,
	action:          Probe_Action,
	extra_flags:     u32 = OCELLUS_FLAG_NONE,
) -> Ocellus_Receipt {
	flags := (extra_flags & ~OCELLUS_FLAG_RESERVED_MASK) | OCELLUS_FLAG_SLIP_QUARANTINED
	if action.is_perturbing {
		flags |= OCELLUS_FLAG_PERTURBING_PROBE
	}
	return Ocellus_Receipt{
		subject_a          = subject_a,
		subject_b          = subject_b,
		bound_lo           = 0.0,
		bound_hi           = 0.0,
		available_epoch    = available_epoch,
		origin_and_witness = 0,
		probe_cost         = action.probe_cost,
		consult_mask       = action.consult_region_r,
		ocellus            = ocellus,
		belnap             = .Neither,
		identity           = .Refused_Fail_Closed,
		gear               = u8(Ocellus_Gear.Iron_Exact),
		flags              = flags,
	}
}

// ABI v2 adds strict +/-Inf rejection (alongside NaN and inverted interval),
// causal availability firewall, and mandatory Split_Witness for Confirmed_Distinct.
ocellus_make_receipt :: proc "contextless" (
	ocellus:            Ocellus_Kind,
	subject_a:          u64,
	subject_b:          u64,
	bound_lo:           f64,
	bound_hi:           f64,
	causal:             Causal_Stamp,
	split_witness_hash: u64,
	belnap:             Belnap_Val,
	identity:           Identity_Status,
	gear:               Ocellus_Gear,
	action:             Probe_Action,
	extra_flags:        u32 = OCELLUS_FLAG_NONE,
) -> (Ocellus_Receipt, bool) {
	if causal.source_epoch > causal.available_epoch {
		return ocellus_refused(ocellus, subject_a, subject_b, causal.available_epoch, action, extra_flags), false
	}
	if !is_finite_f64(bound_lo) || !is_finite_f64(bound_hi) || bound_lo > bound_hi {
		return ocellus_refused(ocellus, subject_a, subject_b, causal.available_epoch, action, extra_flags), false
	}
	if identity == .Confirmed_Distinct && split_witness_hash == 0 {
		return ocellus_refused(ocellus, subject_a, subject_b, causal.available_epoch, action, extra_flags), false
	}
	flags := extra_flags & ~OCELLUS_FLAG_RESERVED_MASK
	if action.is_perturbing {
		flags |= OCELLUS_FLAG_PERTURBING_PROBE
	}
	if belnap != .Neither && bound_lo == 0.0 && bound_hi == 0.0 {
		flags |= OCELLUS_FLAG_EXACT_ZERO
	}
	origin_witness := causal.origin_root ~ split_witness_hash
	if identity == .Confirmed_Distinct && origin_witness == 0 {
		origin_witness = split_witness_hash
	}
	return Ocellus_Receipt{
		subject_a          = subject_a,
		subject_b          = subject_b,
		bound_lo           = bound_lo,
		bound_hi           = bound_hi,
		available_epoch    = causal.available_epoch,
		origin_and_witness = origin_witness,
		probe_cost         = action.probe_cost,
		consult_mask       = action.consult_region_r,
		ocellus            = ocellus,
		belnap             = belnap,
		identity           = identity,
		gear               = u8(gear),
		flags              = flags,
	}, true
}

ocellus_compare_pair_epistemic :: proc "contextless" (
	ocellus:            Ocellus_Kind,
	subject_a:          u64,
	lo_a, hi_a:         f64,
	subject_b:          u64,
	lo_b, hi_b:         f64,
	causal:             Causal_Stamp,
	split_witness_hash: u64,
	action:             Probe_Action,
) -> (Ocellus_Receipt, bool) {
	if !is_finite_f64(lo_a) || !is_finite_f64(hi_a) || !is_finite_f64(lo_b) || !is_finite_f64(hi_b) ||
		lo_a > hi_a || lo_b > hi_b {
		return ocellus_refused(ocellus, subject_a, subject_b, causal.available_epoch, action), false
	}
	diff_lo := lo_a - hi_b
	diff_hi := hi_a - lo_b
	if !is_finite_f64(diff_lo) || !is_finite_f64(diff_hi) {
		return ocellus_refused(ocellus, subject_a, subject_b, causal.available_epoch, action), false
	}
	if hi_a < lo_b || hi_b < lo_a {
		if split_witness_hash == 0 {
			return ocellus_make_receipt(
				ocellus, subject_a, subject_b,
				diff_lo, diff_hi, causal, 0,
				.Neither, .Unresolved_Identity, .Iron_Exact, action,
			)
		}
		return ocellus_make_receipt(
			ocellus, subject_a, subject_b,
			diff_lo, diff_hi, causal, split_witness_hash,
			.False, .Confirmed_Distinct, .Iron_Exact, action,
		)
	}
	if lo_a == hi_a && lo_b == hi_b && lo_a == lo_b {
		return ocellus_make_receipt(
			ocellus, subject_a, subject_b,
			0.0, 0.0, causal, 0,
			.True, .Confirmed_Tie, .Iron_Exact, action,
			OCELLUS_FLAG_EXACT_ZERO,
		)
	}
	return ocellus_make_receipt(
		ocellus, subject_a, subject_b,
		diff_lo, diff_hi, causal, 0,
		.Neither, .Unresolved_Identity, .Iron_Exact, action,
	)
}

ocellus_epistemic_equal :: proc "contextless" (a, b: Ocellus_Receipt) -> bool {
	return a.bound_lo == b.bound_lo &&
		a.bound_hi == b.bound_hi &&
		a.available_epoch == b.available_epoch &&
		a.origin_and_witness == b.origin_and_witness &&
		a.probe_cost == b.probe_cost &&
		a.consult_mask == b.consult_mask &&
		a.ocellus == b.ocellus &&
		a.belnap == b.belnap &&
		a.identity == b.identity &&
		a.gear == b.gear &&
		a.flags == b.flags
}

Delivery_Tie_Policy :: enum u8 {
	Refuse_Ambiguous   = 0,
	Lower_Handle_First = 1,
}

delivery_break_tie :: proc "contextless" (
	receipt: Ocellus_Receipt,
	policy:  Delivery_Tie_Policy,
) -> (winner: u64, resolved: bool) {
	if receipt.identity != .Confirmed_Tie {
		return 0, false
	}
	switch policy {
	case .Refuse_Ambiguous:
		return 0, false
	case .Lower_Handle_First:
		if receipt.subject_a <= receipt.subject_b {
			return receipt.subject_a, true
		}
		return receipt.subject_b, true
	}
	return 0, false
}
