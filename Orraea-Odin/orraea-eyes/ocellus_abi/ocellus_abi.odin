package ocellus_abi

import "core:math"

// ============================================================================
// Spider–Eye Shared Boundary ABI (The Ocelli Contract)
// Standalone, zero-allocation, zero-heap-pointer boundary type for future
// integration between Orraea-Odin/orraea-eyes and Project Nullarbor.
// ============================================================================

Ocellus_Kind :: enum u8 {
	Folded_Motion = 0, // Eye of Motion (F01/F02, EFT + affine_probe + [10]u64)
	Horizon_Scale = 1, // Eye of Scale & Saturation (ObservedSphere)
	Wavefront_Art = 2, // Eye of Light-Cones (Chrysalis-X Slab_64 + flight_moments)
	Blind_Scout   = 3, // Eye of Darkness (TwoCell + 3-chain + CBWA #SAT)
	Dialectic     = 4, // Eye of Interrogation (DIALECTICA + CoverageLaw + Constellation)
	Fiber_Time    = 5, // Eye of Continuation (Mnemosyne fibers + Stability Ball)
	Physical_Page = 6, // Eye of Silicon (Cold Forest + BLAKE3 + gB <= lambda)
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
	Refused_Fail_Closed = 3, // Score-only anchor, cycle, stale epoch, or fence trip
}

Ocellus_Gear :: enum u8 {
	Iron_Exact      = 0,
	Razor_Conformal = 1,
}

// Proposed bit alignment with MARTYRIA witness plane columns 48..63.
// Stored in the low 16 bits of Ocellus_Receipt.flags; high 16 bits reserved (0).
OCELLUS_FLAG_NONE             :: u32(0)
OCELLUS_FLAG_IS_DERIVED       :: u32(1 << 0)  // col 48: derived conclusion
OCELLUS_FLAG_IS_PROVISIONAL   :: u32(1 << 1)  // col 49: provisional / pending verification
OCELLUS_FLAG_SLIP_QUARANTINED :: u32(1 << 2)  // col 50: quarantined after slip/defect
OCELLUS_FLAG_RETRACTED        :: u32(1 << 3)  // col 51: retracted receipt/witness
OCELLUS_FLAG_TOMBSTONED       :: u32(1 << 4)  // col 52: retired / tombstoned identity
OCELLUS_FLAG_PERTURBING_PROBE :: u32(1 << 5)  // col 53: probe perturbed world (vs passive)
OCELLUS_FLAG_EXACT_ZERO       :: u32(1 << 6)  // col 54: certified numeric zero (not missing)
OCELLUS_FLAG_RESERVED_MASK    :: u32(0xFFFF_0000)

// 64 bytes exact (1 cache line). Zero heap pointers. Permutation-invariant.
Ocellus_Receipt :: struct #align(64) {
	// 16 B: Permutation-invariant target pair / subject (never raw tie-break order)
	subject_a:          u64, // Canonical or epoch-scoped handle A
	subject_b:          u64, // Subject B (0 for unary readings)

	// 16 B: Certified quantitative reading (lo <= true <= hi; exact_zero vs underflow distinct)
	bound_lo:           f64,
	bound_hi:           f64,

	// 16 B: Causal availability, provenance & explicit Split_Witness digest
	available_epoch:    u64, // Lawful availability clock (N0.5 + cbwa-v2)
	origin_and_witness: u64, // VINCULUM root tag / truncated Split_Witness ID

	// 16 B: Epistemic status, physical cost, and MARTYRIA-aligned flags
	probe_cost:         u32, // Billed physical cost (never free / never simulator-undone)
	consult_mask:       u32, // ConsultsOnly region / Lens_Fence digest
	ocellus:            Ocellus_Kind,
	belnap:             Belnap_Val,
	identity:           Identity_Status,
	gear:               u8,  // 0 = Iron_Exact, 1 = Razor_Conformal
	flags:              u32, // Bit-aligned with MARTYRIA cols 48..63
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

// Law 1: Belnap 4-valued knowledge join (bitwise OR over {Neither=00, True=01, False=10, Contested=11}).
// Contradiction (True ⊔ False = Contested) is absorbing and NEVER averaged into a tie.
belnap_join :: proc "contextless" (a, b: Belnap_Val) -> Belnap_Val {
	return Belnap_Val(u8(a) | u8(b))
}

// Explicit physical action metadata required by Law 3 (no fake simulator undo).
Probe_Action :: struct {
	probe_cost:        u32,
	is_perturbing:     bool,
	consult_region_r:  u32,
}

// Causal availability metadata required by Law 4 (N0.5 + cbwa-v2 firewall).
Causal_Stamp :: struct {
	source_epoch:    u64,
	available_epoch: u64,
	origin_root:     u64,
}

// Returns a fail-closed refusal receipt when invariants are violated.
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

// Constructs a validated Ocellus_Receipt obeying Laws 1–4 and 6:
// - Rejects NaN bounds or inverted intervals (bound_lo > bound_hi) fail-closed.
// - Rejects causal violations (source_epoch > available_epoch) fail-closed.
// - Rejects Confirmed_Distinct without a non-zero Split_Witness hash.
// - Strips reserved upper flag bits.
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
	// Law 4: Causal availability firewall (no future/uncertified state smuggling).
	if causal.source_epoch > causal.available_epoch {
		return ocellus_refused(ocellus, subject_a, subject_b, causal.available_epoch, action, extra_flags), false
	}
	// Quantitative enclosure validity (no NaN, no inverted interval).
	if math.is_nan(bound_lo) || math.is_nan(bound_hi) || bound_lo > bound_hi {
		return ocellus_refused(ocellus, subject_a, subject_b, causal.available_epoch, action, extra_flags), false
	}
	// Law 1: Confirmed_Distinct strictly requires an explicit Split_Witness digest.
	if identity == .Confirmed_Distinct && split_witness_hash == 0 {
		return ocellus_refused(ocellus, subject_a, subject_b, causal.available_epoch, action, extra_flags), false
	}
	// Mask reserved bits in MARTYRIA-aligned flags.
	flags := extra_flags & ~OCELLUS_FLAG_RESERVED_MASK
	if action.is_perturbing {
		flags |= OCELLUS_FLAG_PERTURBING_PROBE
	}
	// Distinguish certified numeric zero from missingness (Neither).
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

// Law 2 (NB2-G1): Epistemic comparison of two interval readings WITHOUT raw-handle tie-breaking.
// Strictly separated enclosures yield .Confirmed_Distinct; overlapping or equal enclosures
// yield .Confirmed_Tie (exact equality) or .Unresolved_Identity (overlap).
// Raw subject handles are NEVER inspected to break a tie inside the Eye.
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
	if math.is_nan(lo_a) || math.is_nan(hi_a) || math.is_nan(lo_b) || math.is_nan(hi_b) ||
	   lo_a > hi_a || lo_b > hi_b {
		return ocellus_refused(ocellus, subject_a, subject_b, causal.available_epoch, action), false
	}
	// Exact interval difference enclosure: (lo_a - hi_b) <= (a - b) <= (hi_a - lo_b)
	diff_lo := lo_a - hi_b
	diff_hi := hi_a - lo_b
	if hi_a < lo_b || hi_b < lo_a {
		// Strictly separated intervals: distinct iff explicit Split_Witness is provided.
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

// Epistemic equality check (ignores raw subject handles for NB2-G1 permutation invariance).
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

// Explicit Delivery Layer tie-breaker (OUTSIDE the Eye's epistemic verdict).
// Only called by a caller/delivery policy AFTER an Eye reports Confirmed_Tie.
Delivery_Tie_Policy :: enum u8 {
	Refuse_Ambiguous = 0,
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
