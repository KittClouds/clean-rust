package prism

// ============================================================================
// PRISM Shared Boundary ABI (The Ocelli Contract - Integer-Exact Variant)
// Mirrors orraea-eyes/ocellus_abi_v2/ocellus_abi_v2.odin EXACTLY:
//   - 64 B exact, #align(64), all 13 field offsets identical (0..60).
//   - Wave 1 (0..6), Wave 2 (7..10), Glasswing (11..14), Chronospindle (15..18)
//     preserved verbatim; additive PRISM sibling slots 19..22.
// Zero floats, zero `do`.
// ============================================================================

Ocellus_Kind :: enum u8 {
	Folded_Motion        = 0,
	Horizon_Scale        = 1,
	Wavefront_Art        = 2,
	Blind_Scout          = 3,
	Dialectic            = 4,
	Fiber_Time           = 5,
	Physical_Page        = 6,
	Bionic_Chronos       = 7,
	Bionic_Penumbra      = 8,
	Bionic_Metasurface   = 9,
	Quantum_Mind         = 10,
	Glasswing_Moment     = 11,
	Glasswing_Shortlist  = 12,
	Glasswing_Shelter    = 13,
	Glasswing_Meta       = 14,
	Chrono_Echo          = 15,
	Chrono_Veil          = 16,
	Chrono_Chrysalis     = 17,
	Chrono_Continuance   = 18,
	Prism_Volume         = 19, // P0..P2 accessibility volume & charged-rent crossover
	Prism_Regret         = 20, // P3 exact rational decoupling & policy regret
	Prism_Horizon        = 21, // P4 3-tier Mealy transduction horizon
	Prism_Thermo         = 22, // P5..P6 tax, non-closure, renewal, hysteresis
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

PR_Probe_Action :: struct {
	probe_cost:       u32,
	is_perturbing:    bool,
	consult_region_r: u32,
}

PR_Causal_Stamp :: struct {
	source_epoch:    u64,
	available_epoch: u64,
	origin_root:     u64,
}

pr_belnap_join :: #force_inline proc "contextless" (a, b: Belnap_Val) -> Belnap_Val {
	return Belnap_Val(u8(a) | u8(b))
}

pr_ocellus_refused :: proc "contextless" (
	ocellus:         Ocellus_Kind,
	subject_a:       u64,
	subject_b:       u64,
	available_epoch: u64,
	action:          PR_Probe_Action,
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

pr_ocellus_make_receipt :: proc "contextless" (
	ocellus:            Ocellus_Kind,
	subject_a:          u64,
	subject_b:          u64,
	bound_lo:           i64,
	bound_hi:           i64,
	causal:             PR_Causal_Stamp,
	split_witness_hash: u64,
	belnap:             Belnap_Val,
	identity:           Identity_Status,
	gear:               Ocellus_Gear,
	action:             PR_Probe_Action,
	extra_flags:        u32 = OCELLUS_FLAG_NONE,
) -> (Ocellus_Receipt, bool) {
	if causal.source_epoch > causal.available_epoch || bound_lo > bound_hi {
		return pr_ocellus_refused(ocellus, subject_a, subject_b, causal.available_epoch, action, extra_flags), false
	}
	if identity == .Confirmed_Distinct && split_witness_hash == 0 {
		return pr_ocellus_refused(ocellus, subject_a, subject_b, causal.available_epoch, action, extra_flags), false
	}
	flags := extra_flags & ~OCELLUS_FLAG_RESERVED_MASK
	if action.is_perturbing { flags |= OCELLUS_FLAG_PERTURBING_PROBE }
	if belnap != .Neither && bound_lo == 0 && bound_hi == 0 { flags |= OCELLUS_FLAG_EXACT_ZERO }
	ow := causal.origin_root ~ split_witness_hash
	if identity == .Confirmed_Distinct && ow == 0 { ow = split_witness_hash }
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
