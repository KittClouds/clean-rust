package nullarbor

import abi "../../orraea-eyes/ocellus_abi"

// ── NB-a04 Lead Tightening #1: Bit-Exact Outward f64 -> Q Intake Gate ─────────
// Imports Myne's frozen 64-byte cache-line Ocellus_Receipt ABI strictly
// read-only (zero edits to orraea-eyes/). Zero floating-point logic is executed
// anywhere in this file: bounds are inspected strictly via transmute(u64)f64
// and converted via outward-rounded exact integer scaling into checked i128
// intervals [floor(lo * 2^s), ceil(hi * 2^s)].

#assert(size_of(abi.Ocellus_Receipt) == 64)
#assert(align_of(abi.Ocellus_Receipt) == 64)

OCELLUS_DEFAULT_SCALE_S :: u32(16) // Q.16 fixed-point default

Intake_Status :: enum u8 {
	Accepted                 = 0,
	Refused_Fail_Closed      = 1, // NaN, +/-Inf, subnormal, inverted, or upstream refusal
	Refused_Reserved_Flags   = 2,
	Refused_Overflow         = 3,
	Refused_Missing_Contract = 4,
	Refused_Causal_Violation = 5, // source_epoch > available_epoch
	Refused_Missing_Witness  = 6, // Confirmed_Distinct with origin_and_witness == 0
	Invalidated_By_Baffle    = 7, // Camp 3 Tripartite_Footprint dirty-cone overlap
}

Exact_Interval_Q :: struct {
	lo:      i128,
	hi:      i128,
	scale_s: u32,
}

Ingested_Visual_Reading :: struct {
	status:          Intake_Status,
	subject_a:       u64,
	subject_b:       u64,
	interval:        Exact_Interval_Q,
	source_epoch:    u64,
	available_epoch: u64,
	origin_witness:  u64,
	probe_cost:      u32,
	consult_mask:    u32,
	ocellus:         abi.Ocellus_Kind,
	belnap:          abi.Belnap_Val,
	identity:        abi.Identity_Status,
	flags:           u32,
	footprint:       Tripartite_Footprint, // 24 B Camp 3 footprint for baffle invalidation!
}

// ── Bounded Fixed-Stack Proposition_Contract_Table ────────────────────────────
MAX_PROP_CONTRACTS :: 64

Proposition_Contract :: struct {
	origin_and_witness: u64,
	source_epoch:       u64,
	footprint:          Tripartite_Footprint,
	active:             bool,
}

Proposition_Contract_Table :: struct {
	entries: [MAX_PROP_CONTRACTS]Proposition_Contract,
	count:   int,
}

prop_table_reset :: #force_inline proc "contextless" (tbl: ^Proposition_Contract_Table) {
	if tbl == nil do return
	tbl.count = 0
}

prop_table_insert :: proc "contextless" (
	tbl:                ^Proposition_Contract_Table,
	origin_and_witness: u64,
	source_epoch:       u64,
	footprint:          Tripartite_Footprint,
) -> bool {
	if tbl == nil || origin_and_witness == 0 || tbl.count >= MAX_PROP_CONTRACTS do return false
	tbl.entries[tbl.count] = Proposition_Contract{
		origin_and_witness = origin_and_witness,
		source_epoch       = source_epoch,
		footprint          = footprint,
		active             = true,
	}
	tbl.count += 1
	return true
}

prop_table_lookup :: proc "contextless" (
	tbl:                ^Proposition_Contract_Table,
	origin_and_witness: u64,
) -> (c: Proposition_Contract, found: bool) {
	if tbl == nil || origin_and_witness == 0 do return {}, false
	for i in 0..<tbl.count {
		e := tbl.entries[i]
		if e.active && e.origin_and_witness == origin_and_witness {
			return e, true
		}
	}
	return {}, false
}

// ── Raw IEEE-754 Bit Inspection & Outward-Rounded Conversion (ZERO FLOAT OPS) ─
F64_SIGN_MASK :: u64(0x8000_0000_0000_0000)
F64_EXP_MASK  :: u64(0x7FF0_0000_0000_0000)
F64_FRAC_MASK :: u64(0x000F_FFFF_FFFF_FFFF)
F64_IMPLICIT  :: u64(1) << 52
I128_MAX_MAG  :: u128(0x7FFF_FFFF_FFFF_FFFF_FFFF_FFFF_FFFF_FFFF)

// Converts one IEEE-754 f64 raw bit pattern to an outward-rounded i128 at scale 2^scale_s.
// Rejects NaN, +/-Inf, and subnormals strictly fail-closed.
f64_bits_round_scaled_i128 :: proc "contextless" (
	bits:      u64,
	scale_s:   u32,
	round_up:  bool, // false = floor (-inf), true = ceil (+inf)
) -> (val: i128, status: Intake_Status) {
	exp  := (bits & F64_EXP_MASK) >> 52
	frac := bits & F64_FRAC_MASK
	neg  := (bits & F64_SIGN_MASK) != 0

	// Reject NaN and +/-Inf fail-closed.
	if exp == 0x7FF {
		return 0, .Refused_Fail_Closed
	}
	// Reject subnormals strictly fail-closed (exp == 0 && frac != 0).
	if exp == 0 && frac != 0 {
		return 0, .Refused_Fail_Closed
	}
	// Exact +0.0 or -0.0.
	if exp == 0 && frac == 0 {
		return 0, .Accepted
	}

	// Normal finite f64: value = (-1)^neg * (2^52 + frac) * 2^(exp - 1023 - 52)
	sig := u128(F64_IMPLICIT | frac)
	sh  := (i64(exp) - 1023 - 52) + i64(scale_s)

	if sh >= 0 {
		if sh >= 127 do return 0, .Refused_Overflow
		ush := u32(sh)
		if sig > (I128_MAX_MAG >> ush) do return 0, .Refused_Overflow
		mag := sig << ush
		if neg do return -i128(mag), .Accepted
		return i128(mag), .Accepted
	}

	rsh := u32(-sh)
	if rsh >= 128 {
		// 0 < |val| < 1 ulp at scale 2^scale_s: outward round to (-1, 0) or (0, +1)!
		if neg {
			return (-1 if !round_up else 0), .Accepted
		}
		return (1 if round_up else 0), .Accepted
	}

	q := sig >> rsh
	rem_mask := (u128(1) << rsh) - 1
	has_rem := (sig & rem_mask) != 0

	if !neg {
		if round_up && has_rem {
			if q >= I128_MAX_MAG do return 0, .Refused_Overflow
			q += 1
		}
		return i128(q), .Accepted
	}
	// Negative: floor rounds AWAY from zero toward -inf; ceil truncates toward +inf!
	if !round_up && has_rem {
		if q >= I128_MAX_MAG do return 0, .Refused_Overflow
		q += 1
	}
	return -i128(q), .Accepted
}

// Converts raw (lo_bits, hi_bits) interval strictly outward into [floor(lo*2^s), ceil(hi*2^s)].
f64_bits_to_exact_i128_interval :: proc "contextless" (
	lo_bits: u64,
	hi_bits: u64,
	scale_s: u32,
) -> (iv: Exact_Interval_Q, status: Intake_Status) {
	q_lo, st_lo := f64_bits_round_scaled_i128(lo_bits, scale_s, false)
	if st_lo != .Accepted do return {}, st_lo
	q_hi, st_hi := f64_bits_round_scaled_i128(hi_bits, scale_s, true)
	if st_hi != .Accepted do return {}, st_hi
	if q_lo > q_hi do return {}, .Refused_Fail_Closed
	return Exact_Interval_Q{lo = q_lo, hi = q_hi, scale_s = scale_s}, .Accepted
}

// ── Nullarbor Intake Membrane for Frozen 64 B Ocellus_Receipt ─────────────────
ocellus_ingest_exact :: proc "contextless" (
	r:       abi.Ocellus_Receipt,
	tbl:     ^Proposition_Contract_Table,
	scale_s: u32 = OCELLUS_DEFAULT_SCALE_S,
) -> Ingested_Visual_Reading {
	out := Ingested_Visual_Reading{
		status          = .Refused_Fail_Closed,
		subject_a       = r.subject_a,
		subject_b       = r.subject_b,
		available_epoch = r.available_epoch,
		origin_witness  = r.origin_and_witness,
		probe_cost      = r.probe_cost,
		consult_mask    = r.consult_mask,
		ocellus         = r.ocellus,
		belnap          = r.belnap,
		identity        = r.identity,
		flags           = r.flags,
	}
	if r.identity == .Refused_Fail_Closed {
		out.status = .Refused_Fail_Closed
		return out
	}
	if (r.flags & abi.OCELLUS_FLAG_RESERVED_MASK) != 0 {
		out.status = .Refused_Reserved_Flags
		return out
	}
	if r.identity == .Confirmed_Distinct && r.origin_and_witness == 0 {
		out.status = .Refused_Missing_Witness
		return out
	}

	// Resolve origin_and_witness against bounded fixed-stack Proposition_Contract_Table
	contract, found := prop_table_lookup(tbl, r.origin_and_witness)
	if !found {
		out.status = .Refused_Missing_Contract
		return out
	}
	// Enforce causal ordering: source_epoch <= available_epoch
	if contract.source_epoch > r.available_epoch {
		out.status = .Refused_Causal_Violation
		return out
	}

	// Zero-float bit-exact outward conversion of raw IEEE-754 bounds
	lo_bits := transmute(u64)r.bound_lo
	hi_bits := transmute(u64)r.bound_hi
	iv, st := f64_bits_to_exact_i128_interval(lo_bits, hi_bits, scale_s)
	if st != .Accepted {
		out.status = st
		return out
	}

	out.status       = .Accepted
	out.interval     = iv
	out.source_epoch = contract.source_epoch
	out.footprint    = contract.footprint
	return out
}

// Camp 3 dirty-cone invalidation over ingested visual receipts (catches empty-cell baffles!).
ocellus_invalidate_visual_cone :: proc "contextless" (
	readings:  []Ingested_Visual_Reading,
	disturbed: Tripartite_Footprint,
) -> (dropped: u32) {
	for i in 0..<len(readings) {
		if readings[i].status != .Accepted do continue
		if fp_overlaps(readings[i].footprint, disturbed) {
			readings[i].status = .Invalidated_By_Baffle
			readings[i].belnap = .Neither
			dropped += 1
		}
	}
	return dropped
}

// Exact integer separation check over ingested Q intervals (NEVER invents separation!).
ocellus_intervals_strictly_separated :: #force_inline proc "contextless" (a, b: Exact_Interval_Q) -> bool {
	if a.scale_s != b.scale_s do return false
	return a.hi < b.lo || b.hi < a.lo
}

Ocellus_Intake_Report :: struct {
	abi_size_64:             bool,
	nan_refused:             bool,
	pos_inf_refused:         bool,
	neg_inf_refused:         bool,
	subnormal_refused:       bool,
	inverted_refused:        bool,
	reserved_flag_refused:   bool,
	missing_contract_refuse: bool,
	causal_violation_refuse: bool,
	missing_witness_refuse:  bool,
	outward_widened_exact:   bool,
	no_invented_separation:  bool,
	folded_motion_accepted:  bool,
	horizon_scale_accepted:  bool,
	wavefront_art_accepted:  bool,
	baffle_dropped_visual:   bool,
	baffle_kept_unrelated:   bool,
	belnap_contested_ok:     bool,
	perm_s256_mismatches:    u32,
}

run_nb5_01_ocellus_intake :: proc() -> (rep: Ocellus_Intake_Report) {
	rep.abi_size_64 = (size_of(abi.Ocellus_Receipt) == 64 && align_of(abi.Ocellus_Receipt) == 64)

	tbl: Proposition_Contract_Table
	prop_table_reset(&tbl)
	void_6 := u64(1) << 6
	wall_1 := u64(1) << 1
	wall_3 := u64(1) << 3

	fp_baffled := Tripartite_Footprint{hit_mask = wall_3, void_mask = void_6}
	fp_safe    := Tripartite_Footprint{hit_mask = wall_1}
	_ = prop_table_insert(&tbl, 0x1111, 5, fp_baffled) // source_epoch = 5
	_ = prop_table_insert(&tbl, 0x2222, 5, fp_safe)
	_ = prop_table_insert(&tbl, 0x3333, 12, fp_safe)   // future source_epoch = 12 (for causal test!)

	base_ok := abi.Ocellus_Receipt{
		subject_a          = 100,
		subject_b          = 0,
		bound_lo           = 1.0,
		bound_hi           = 2.0,
		available_epoch    = 10,
		origin_and_witness = 0x1111,
		probe_cost         = 2,
		consult_mask       = 0x01,
		ocellus            = .Folded_Motion,
		belnap             = .True,
		identity           = .Unresolved_Identity,
		gear               = u8(abi.Ocellus_Gear.Iron_Exact),
		flags              = abi.OCELLUS_FLAG_IS_DERIVED,
	}

	// 1. Fail-closed bit-pattern rejections (NaN, +Inf, -Inf, subnormal, inverted, reserved flags)
	r_nan := base_ok; r_nan.bound_lo = transmute(f64)u64(0x7FF8_0000_0000_0001)
	rep.nan_refused = (ocellus_ingest_exact(r_nan, &tbl).status == .Refused_Fail_Closed)

	r_pinf := base_ok; r_pinf.bound_hi = transmute(f64)u64(0x7FF0_0000_0000_0000)
	rep.pos_inf_refused = (ocellus_ingest_exact(r_pinf, &tbl).status == .Refused_Fail_Closed)

	r_ninf := base_ok; r_ninf.bound_lo = transmute(f64)u64(0xFFF0_0000_0000_0000)
	rep.neg_inf_refused = (ocellus_ingest_exact(r_ninf, &tbl).status == .Refused_Fail_Closed)

	r_sub := base_ok; r_sub.bound_lo = transmute(f64)u64(0x0000_0000_0000_0001) // smallest subnormal!
	rep.subnormal_refused = (ocellus_ingest_exact(r_sub, &tbl).status == .Refused_Fail_Closed)

	r_inv := base_ok; r_inv.bound_lo = 3.0; r_inv.bound_hi = 1.0
	rep.inverted_refused = (ocellus_ingest_exact(r_inv, &tbl).status == .Refused_Fail_Closed)

	r_res := base_ok; r_res.flags |= 0x0001_0000
	rep.reserved_flag_refused = (ocellus_ingest_exact(r_res, &tbl).status == .Refused_Reserved_Flags)

	// 2. Contract table & causal ordering rejections
	r_noc := base_ok; r_noc.origin_and_witness = 0x9999
	rep.missing_contract_refuse = (ocellus_ingest_exact(r_noc, &tbl).status == .Refused_Missing_Contract)

	r_cau := base_ok; r_cau.origin_and_witness = 0x3333; r_cau.available_epoch = 10 // 12 > 10!
	rep.causal_violation_refuse = (ocellus_ingest_exact(r_cau, &tbl).status == .Refused_Causal_Violation)

	r_wit := base_ok; r_wit.identity = .Confirmed_Distinct; r_wit.origin_and_witness = 0
	rep.missing_witness_refuse = (ocellus_ingest_exact(r_wit, &tbl).status == .Refused_Missing_Witness)

	// 3. Outward-rounding guarantee: take tiny fraction (1 + 2^-40) in Q.16 -> MUST widen to [65536, 65537],
	//    NEVER collapsing into [65536, 65536] and NEVER inventing separation from adjacent [65537, 65538]!
	tiny_bits := u64(0x3FF0_0000_0000_0000) | (u64(1) << 12) // 1.0 + 2^-40
	iv_out, iv_st := f64_bits_to_exact_i128_interval(tiny_bits, tiny_bits, 16)
	rep.outward_widened_exact = (iv_st == .Accepted && iv_out.lo == 65536 && iv_out.hi == 65537)
	iv_adj := Exact_Interval_Q{lo = 65537, hi = 65538, scale_s = 16}
	rep.no_invented_separation = !ocellus_intervals_strictly_separated(iv_out, iv_adj)

	// 4. Ingest all 3 real Ocelli kinds + Camp 3 dirty-cone empty-cell baffle invalidation
	r_fold := base_ok; r_fold.ocellus = .Folded_Motion; r_fold.origin_and_witness = 0x1111
	r_hor  := base_ok; r_hor.ocellus  = .Horizon_Scale; r_hor.origin_and_witness  = 0x2222
	r_wav  := base_ok; r_wav.ocellus  = .Wavefront_Art; r_wav.origin_and_witness  = 0x2222

	ing := [3]Ingested_Visual_Reading{
		ocellus_ingest_exact(r_fold, &tbl),
		ocellus_ingest_exact(r_hor,  &tbl),
		ocellus_ingest_exact(r_wav,  &tbl),
	}
	rep.folded_motion_accepted = (ing[0].status == .Accepted)
	rep.horizon_scale_accepted = (ing[1].status == .Accepted)
	rep.wavefront_art_accepted = (ing[2].status == .Accepted)

	// Empty-cell baffle insertion on void_6 drops Folded_Motion visual receipt while Horizon & Wavefront survive!
	_ = ocellus_invalidate_visual_cone(ing[:], Tripartite_Footprint{void_mask = void_6})
	rep.baffle_dropped_visual = (ing[0].status == .Invalidated_By_Baffle)
	rep.baffle_kept_unrelated = (ing[1].status == .Accepted && ing[2].status == .Accepted)

	// 5. Belnap contradiction join (True | False = Contested, never averaged!)
	rep.belnap_contested_ok = (abi.belnap_join(.True, .False) == .Contested)

	// 6. S_256 handle permutation invariance on ingested exact intervals
	b1 := bijection_init_seeded(0xC5A0_1111, 0)
	b2 := bijection_init_seeded(0xC5A0_2222, 5)
	rp1 := base_ok; rp1.subject_a = u64(b1.fwd[42]); rp1.origin_and_witness = 0x2222
	rp2 := base_ok; rp2.subject_a = u64(b2.fwd[42]); rp2.origin_and_witness = 0x2222
	i1 := ocellus_ingest_exact(rp1, &tbl)
	i2 := ocellus_ingest_exact(rp2, &tbl)
	if i1.status != i2.status || i1.interval.lo != i2.interval.lo || i1.interval.hi != i2.interval.hi ||
		i1.belnap != i2.belnap || i1.identity != i2.identity {
		rep.perm_s256_mismatches += 1
	}

	return rep
}
