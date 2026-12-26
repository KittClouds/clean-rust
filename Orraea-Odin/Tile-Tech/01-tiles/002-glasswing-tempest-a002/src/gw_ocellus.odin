package glasswing_tempest_a002

// ============================================================================
// Glasswing Shared Boundary ABI (The Ocelli Contract - Integer-Exact Variant)
// Mirrors orraea-eyes/ocellus_abi_v2/ocellus_abi_v2.odin EXACTLY:
//   - 64 bytes exact, #align(64), zero heap pointers, all 13 field offsets identical (0..60).
//   - Wave 1 slots 0..6 and Wave 2 slots 7..10 preserved verbatim; additive Glasswing slots 11..14.
//   - Uses i64 bound_lo / bound_hi (exact integer / basis-points [0..10000]) so
//     glasswing_tempest maintains float_hits == 0 (Seeker Jingleton / MALLABOR-a002 hygiene).
//   - Cross-verified against frozen ocellus_abi_v2 via the sibling ocellus_bridge package.
// ============================================================================

Ocellus_Kind :: enum u8 {
	Folded_Motion      = 0,  // Wave 1 Eye I
	Horizon_Scale      = 1,  // Wave 1 Eye II
	Wavefront_Art      = 2,  // Wave 1 Eye III
	Blind_Scout        = 3,  // Wave 1 Eye IV
	Dialectic          = 4,  // Wave 1 Eye V
	Fiber_Time         = 5,  // Wave 1 Eye VI
	Physical_Page      = 6,  // Wave 1 Eye VII
	Bionic_Chronos     = 7,  // Wave 2
	Bionic_Penumbra    = 8,  // Wave 2
	Bionic_Metasurface = 9,  // Wave 2
	Quantum_Mind       = 10, // Wave 2
	Glasswing_Moment   = 11, // Glasswing: M1/C2/C3/C4 tensor discovery & matched-filter width
	Glasswing_Shortlist = 12, // Glasswing: MiniHist elimination, balance prior & missing-hyp
	Glasswing_Shelter  = 13, // Glasswing: decoupled A_i(t) authority vs R_i(t) retention
	Glasswing_Meta     = 14, // Glasswing: Smith's-Rule operator selection & drift alarm
}

Belnap_Val :: enum u8 {
	Neither   = 0, // No evidence / dormant / unresolved (never coerced to 0 / False)
	True      = 1, // Certified support
	False     = 2, // Certified exclusion / split
	Contested = 3, // Direct contradiction (absorbing, never averaged into a tie!)
}

Identity_Status :: enum u8 {
	Unresolved_Identity = 0, // Quotient_Cell default
	Confirmed_Distinct  = 1, // Backed by explicit non-zero split_witness_hash
	Confirmed_Tie       = 2, // Permutation-invariant tie (e.g. (1,3) gauge equivalence)
	Refused_Fail_Closed = 3, // Missing witness, causal violation, inverted bounds, or missing-hyp
}

Ocellus_Gear :: enum u8 {
	Iron_Exact      = 0,
	Razor_Conformal = 1,
}

// Bit alignment with MARTYRIA witness plane columns 48..63.
OCELLUS_FLAG_NONE             :: u32(0)
OCELLUS_FLAG_IS_DERIVED       :: u32(1 << 0) // col 48
OCELLUS_FLAG_IS_PROVISIONAL   :: u32(1 << 1) // col 49
OCELLUS_FLAG_SLIP_QUARANTINED :: u32(1 << 2) // col 50
OCELLUS_FLAG_RETRACTED        :: u32(1 << 3) // col 51
OCELLUS_FLAG_TOMBSTONED       :: u32(1 << 4) // col 52
OCELLUS_FLAG_PERTURBING_PROBE :: u32(1 << 5) // col 53
OCELLUS_FLAG_EXACT_ZERO       :: u32(1 << 6) // col 54
OCELLUS_FLAG_RESERVED_MASK    :: u32(0xFFFF_0000)

// Glasswing exact-integer 64-byte Ocellus Receipt (byte-offset identical to ocellus_abi_v2.Ocellus_Receipt).
Ocellus_Receipt :: struct #align(64) {
	subject_a:          u64,             // 0..8
	subject_b:          u64,             // 8..16
	bound_lo:           i64,             // 16..24 (exact integer or bps [0..10000])
	bound_hi:           i64,             // 24..32 (exact integer or bps [0..10000])
	available_epoch:    u64,             // 32..40
	origin_and_witness: u64,             // 40..48
	probe_cost:         u32,             // 48..52 (billed discovery/audit cost, never free!)
	consult_mask:       u32,             // 52..56 (context/output/consult region mask)
	ocellus:            Ocellus_Kind,    // 56
	belnap:             Belnap_Val,      // 57
	identity:           Identity_Status, // 58
	gear:               u8,              // 59
	flags:              u32,             // 60..64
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

Delivery_Tie_Policy :: enum u8 {
	Refuse_Ambiguous   = 0,
	Lower_Handle_First = 1,
}

belnap_join :: #force_inline proc "contextless" (a, b: Belnap_Val) -> Belnap_Val {
	return Belnap_Val(u8(a) | u8(b))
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
		bound_lo           = 0,
		bound_hi           = 0,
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

// Strict Laws 1-4 and 6 in exact integer arithmetic (safe against i64 overflow via wide bounds check).
ocellus_make_receipt :: proc "contextless" (
	ocellus:            Ocellus_Kind,
	subject_a:          u64,
	subject_b:          u64,
	bound_lo:           i64,
	bound_hi:           i64,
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
	if bound_lo > bound_hi {
		return ocellus_refused(ocellus, subject_a, subject_b, causal.available_epoch, action, extra_flags), false
	}
	if identity == .Confirmed_Distinct && split_witness_hash == 0 {
		return ocellus_refused(ocellus, subject_a, subject_b, causal.available_epoch, action, extra_flags), false
	}
	flags := extra_flags & ~OCELLUS_FLAG_RESERVED_MASK
	if action.is_perturbing {
		flags |= OCELLUS_FLAG_PERTURBING_PROBE
	}
	if belnap != .Neither && bound_lo == 0 && bound_hi == 0 {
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

// Overflow-checked exact integer subtraction (lo - hi) <= a - b <= (hi - lo).
@(private)
i64_sub_checked :: #force_inline proc "contextless" (a, b: i64) -> (i64, bool) {
	if (b > 0 && a < min(i64) + b) || (b < 0 && a > max(i64) + b) {
		return 0, false
	}
	return a - b, true
}

ocellus_compare_pair_epistemic :: proc "contextless" (
	ocellus:            Ocellus_Kind,
	subject_a:          u64,
	lo_a, hi_a:         i64,
	subject_b:          u64,
	lo_b, hi_b:         i64,
	causal:             Causal_Stamp,
	split_witness_hash: u64,
	action:             Probe_Action,
) -> (Ocellus_Receipt, bool) {
	if lo_a > hi_a || lo_b > hi_b {
		return ocellus_refused(ocellus, subject_a, subject_b, causal.available_epoch, action), false
	}
	diff_lo, ok1 := i64_sub_checked(lo_a, hi_b)
	diff_hi, ok2 := i64_sub_checked(hi_a, lo_b)
	if !ok1 || !ok2 {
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
			0, 0, causal, 0,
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

// ── Glasswing Domain Emitters (built strictly on top of the Ocelli Contract) ──

// 1. Tensor discovery receipt (M1 / C2 / C3 / C4 / SupportLut6).
gw_ocellus_emit_discovery :: proc "contextless" (
	subject_a:          u64,
	acc_lo_bps:         i64,
	acc_hi_bps:         i64,
	causal:             Causal_Stamp,
	split_witness_hash: u64,
	probe_cost:         u32,
	consult_mask:       u32,
	verified_exact:     bool,
) -> (Ocellus_Receipt, bool) {
	action := Probe_Action{probe_cost = probe_cost, is_perturbing = false, consult_region_r = consult_mask}
	flags := OCELLUS_FLAG_IS_DERIVED
	if !verified_exact {
		flags |= OCELLUS_FLAG_IS_PROVISIONAL
	}
	id: Identity_Status = .Confirmed_Distinct if (verified_exact && split_witness_hash != 0) else .Unresolved_Identity
	bval: Belnap_Val = .True if verified_exact else .Neither
	return ocellus_make_receipt(
		.Glasswing_Moment, subject_a, 0,
		acc_lo_bps, acc_hi_bps, causal, split_witness_hash,
		bval, id, .Iron_Exact, action, flags,
	)
}

// 2. Shortlist candidate-elimination receipt: missing hypothesis or refuted balance prior
//    ALWAYS quarantines and emits .Contested (never false-agreed certainty!).
gw_ocellus_emit_shortlist :: proc "contextless" (
	subject_a:        u64,
	output_idx:       u32,
	min_loss:         i64,
	agreed:           bool,
	balance_refuted:  bool,
	missing_hyp:      bool,
	causal:           Causal_Stamp,
	checks_cost:      u32,
) -> (Ocellus_Receipt, bool) {
	action := Probe_Action{probe_cost = checks_cost, is_perturbing = false, consult_region_r = u32(1) << uint(output_idx & 31)}
	if balance_refuted || missing_hyp {
		r := ocellus_refused(.Glasswing_Shortlist, subject_a, 0, causal.available_epoch, action, OCELLUS_FLAG_IS_DERIVED)
		r.belnap = .Contested
		r.bound_lo = min_loss
		r.bound_hi = min_loss
		return r, false
	}
	bval: Belnap_Val = .True if (agreed && min_loss == 0) else .Neither
	flags := OCELLUS_FLAG_IS_DERIVED
	if !agreed {
		flags |= OCELLUS_FLAG_IS_PROVISIONAL
	}
	return ocellus_make_receipt(
		.Glasswing_Shortlist, subject_a, 0,
		min_loss, min_loss, causal, 0,
		bval, .Unresolved_Identity, .Iron_Exact, action, flags,
	)
}

// 3. Shelter memory-policy receipt: explicitly separates A_i(t) authority from R_i(t) retention!
//    State A_i(t)=0, R_i(t)>0 (dormant preserved skill) emits .Neither / .Unresolved_Identity (provisional),
//    NEVER .Tombstoned; destroyed skills explicitly mark OCELLUS_FLAG_TOMBSTONED.
gw_ocellus_emit_shelter :: proc "contextless" (
	skill_id:     u64,
	auth_active:  bool, // A_i(t) > 0
	retained:     bool, // R_i(t) > 0
	causal:       Causal_Stamp,
	eval_cost:    u32,
) -> (Ocellus_Receipt, bool) {
	action := Probe_Action{probe_cost = eval_cost, is_perturbing = false, consult_region_r = 0}
	if !retained {
		return ocellus_make_receipt(
			.Glasswing_Shelter, skill_id, 0,
			0, 0, causal, 0,
			.False, .Unresolved_Identity, .Iron_Exact, action,
			OCELLUS_FLAG_IS_DERIVED | OCELLUS_FLAG_TOMBSTONED,
		)
	}
	if !auth_active {
		// Dormant preserved skill: A_i(t)=0, R_i(t)>0!
		return ocellus_make_receipt(
			.Glasswing_Shelter, skill_id, 0,
			0, 1, causal, 0,
			.Neither, .Unresolved_Identity, .Iron_Exact, action,
			OCELLUS_FLAG_IS_DERIVED | OCELLUS_FLAG_IS_PROVISIONAL,
		)
	}
	return ocellus_make_receipt(
		.Glasswing_Shelter, skill_id, 0,
		1, 1, causal, 0,
		.True, .Unresolved_Identity, .Iron_Exact, action,
		OCELLUS_FLAG_IS_DERIVED,
	)
}

// 4. Smith's-Rule meta-plasticity dispatch receipt (always charges real operator compute cost!).
gw_ocellus_emit_meta :: proc "contextless" (
	op_id:           u64,
	sig_energy:      i64,
	operator_cost:   u32,
	causal:          Causal_Stamp,
	is_drift_alarm:  bool,
	verified_gain:   bool,
) -> (Ocellus_Receipt, bool) {
	action := Probe_Action{probe_cost = operator_cost, is_perturbing = is_drift_alarm, consult_region_r = u32(op_id & 0xFFFF_FFFF)}
	bval: Belnap_Val = .True if verified_gain else .Neither
	flags := OCELLUS_FLAG_IS_DERIVED
	if !verified_gain {
		flags |= OCELLUS_FLAG_IS_PROVISIONAL
	}
	return ocellus_make_receipt(
		.Glasswing_Meta, op_id, 0,
		sig_energy, sig_energy, causal, 0,
		bval, .Unresolved_Identity, .Iron_Exact, action, flags,
	)
}

// 5. Gauge-equivalence epistemic comparison (e.g. (1,3) 3-way symmetry or P' = P o G^-1, h' = G o h).
//    Equal observable accuracy produces .Confirmed_Tie WITHOUT raw-handle tie-breaking!
gw_ocellus_compare_gauge_pair :: proc "contextless" (
	handle_a:           u64,
	acc_lo_a, acc_hi_a: i64,
	handle_b:           u64,
	acc_lo_b, acc_hi_b: i64,
	causal:             Causal_Stamp,
	split_witness_hash: u64,
	probe_cost:         u32,
) -> (Ocellus_Receipt, bool) {
	action := Probe_Action{probe_cost = probe_cost, is_perturbing = false, consult_region_r = 0}
	return ocellus_compare_pair_epistemic(
		.Glasswing_Moment,
		handle_a, acc_lo_a, acc_hi_a,
		handle_b, acc_lo_b, acc_hi_b,
		causal, split_witness_hash, action,
	)
}

// 6. V5 CUSUM settling receipt: explicitly marks mid-ramp .Plastic_Settling as
//    .Unresolved_Identity + .Neither + OCELLUS_FLAG_IS_PROVISIONAL (never seals early!).
gw_ocellus_emit_cusum_settling :: proc "contextless" (
	gate_id:      u64,
	cusum_q8:     i64,
	thresh_q8:    i64,
	causal:       Causal_Stamp,
	eval_cost:    u32,
	is_settling:  bool,
) -> (Ocellus_Receipt, bool) {
	action := Probe_Action{probe_cost = eval_cost, is_perturbing = is_settling, consult_region_r = u32(gate_id & 0xFFFF_FFFF)}
	if is_settling {
		return ocellus_make_receipt(
			.Glasswing_Meta, gate_id, 0,
			cusum_q8, thresh_q8, causal, 0,
			.Neither, .Unresolved_Identity, .Iron_Exact, action,
			OCELLUS_FLAG_IS_DERIVED | OCELLUS_FLAG_IS_PROVISIONAL,
		)
	}
	return ocellus_make_receipt(
		.Glasswing_Meta, gate_id, 0,
		cusum_q8, thresh_q8, causal, 0,
		.True, .Unresolved_Identity, .Iron_Exact, action,
		OCELLUS_FLAG_IS_DERIVED,
	)
}

// 7. V5 SupportLut6 escalation witness: records exact residual disagreement count err_256
//    and confirms upgrade only when backed by a nonzero support witness hash.
gw_ocellus_emit_lut6_escalated :: proc "contextless" (
	slot_id:            u64,
	err_256:            i64,
	support_witness:    u64,
	causal:             Causal_Stamp,
	lut_cost:           u32,
	escalated:          bool,
) -> (Ocellus_Receipt, bool) {
	action := Probe_Action{probe_cost = lut_cost, is_perturbing = false, consult_region_r = u32(slot_id & 0xFFFF_FFFF)}
	if escalated {
		id: Identity_Status = .Confirmed_Distinct if support_witness != 0 else .Unresolved_Identity
		return ocellus_make_receipt(
			.Glasswing_Shortlist, slot_id, 0,
			err_256, 256, causal, support_witness,
			.True, id, .Iron_Exact, action,
			OCELLUS_FLAG_IS_DERIVED,
		)
	}
	return ocellus_make_receipt(
		.Glasswing_Shortlist, slot_id, 0,
		0, err_256, causal, 0,
		.True, .Unresolved_Identity, .Iron_Exact, action,
		OCELLUS_FLAG_IS_DERIVED,
	)
}
