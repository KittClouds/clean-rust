package nullarbor

// ── NB-a04a Option A: Self-Contained Exact 64 B Ocellus_Receipt ABI Harness ───
// ZERO imports from Orraea-Odin/orraea-eyes/ (zero external dependency churn).
// Exact byte-for-byte mirror of Myne's 64-byte cache-line Ocellus_Receipt ABI
// with compile-time assertions on size, alignment, and every single field offset,
// ready to swap in live orraea-eyes producers with zero ABI change in NB-a04b.

Local_Ocellus_Kind :: enum u8 {
	Folded_Motion = 0, // Eye of Motion (EFT + affine_probe)
	Horizon_Scale = 1, // Eye of Scale & Saturation (ObservedSphere)
	Wavefront_Art = 2, // Eye of Light-Cones (Chrysalis-X Slab_64)
	Blind_Scout   = 3, // Eye of Darkness (TwoCell + CBWA #SAT)
	Dialectic     = 4, // Eye of Interrogation (DIALECTICA + Constellation)
	Fiber_Time    = 5, // Eye of Continuation (Mnemosyne fibers + Stability Ball)
	Physical_Page = 6, // Eye of Silicon (Cold Forest + BLAKE3)
}

Local_Belnap_Val :: enum u8 {
	Neither   = 0,
	True      = 1,
	False     = 2,
	Contested = 3,
}

Local_Identity_Status :: enum u8 {
	Unresolved_Identity = 0,
	Confirmed_Distinct  = 1,
	Confirmed_Tie       = 2,
	Refused_Fail_Closed = 3,
}

Local_Ocellus_Gear :: enum u8 {
	Iron_Exact      = 0,
	Razor_Conformal = 1,
}

LOCAL_OCELLUS_FLAG_NONE             :: u32(0)
LOCAL_OCELLUS_FLAG_IS_DERIVED       :: u32(1 << 0)
LOCAL_OCELLUS_FLAG_IS_PROVISIONAL   :: u32(1 << 1)
LOCAL_OCELLUS_FLAG_SLIP_QUARANTINED :: u32(1 << 2)
LOCAL_OCELLUS_FLAG_RETRACTED        :: u32(1 << 3)
LOCAL_OCELLUS_FLAG_TOMBSTONED       :: u32(1 << 4)
LOCAL_OCELLUS_FLAG_PERTURBING_PROBE :: u32(1 << 5)
LOCAL_OCELLUS_FLAG_EXACT_ZERO       :: u32(1 << 6)
LOCAL_OCELLUS_FLAG_RESERVED_MASK    :: u32(0xFFFF_0000)

// Exact 64-byte cache-line ABI (0 heap pointers, swap-compatible with orraea-eyes/ocellus_abi).
Local_Ocellus_Receipt :: struct #align(64) {
	subject_a:          u64,
	subject_b:          u64,
	bound_lo:           f64,
	bound_hi:           f64,
	available_epoch:    u64,
	origin_and_witness: u64,
	probe_cost:         u32,
	consult_mask:       u32,
	ocellus:            Local_Ocellus_Kind,
	belnap:             Local_Belnap_Val,
	identity:           Local_Identity_Status,
	gear:               u8,
	flags:              u32,
}

#assert(size_of(Local_Ocellus_Receipt) == 64)
#assert(align_of(Local_Ocellus_Receipt) == 64)
#assert(offset_of(Local_Ocellus_Receipt, subject_a) == 0)
#assert(offset_of(Local_Ocellus_Receipt, subject_b) == 8)
#assert(offset_of(Local_Ocellus_Receipt, bound_lo) == 16)
#assert(offset_of(Local_Ocellus_Receipt, bound_hi) == 24)
#assert(offset_of(Local_Ocellus_Receipt, available_epoch) == 32)
#assert(offset_of(Local_Ocellus_Receipt, origin_and_witness) == 40)
#assert(offset_of(Local_Ocellus_Receipt, probe_cost) == 48)
#assert(offset_of(Local_Ocellus_Receipt, consult_mask) == 52)
#assert(offset_of(Local_Ocellus_Receipt, ocellus) == 56)
#assert(offset_of(Local_Ocellus_Receipt, belnap) == 57)
#assert(offset_of(Local_Ocellus_Receipt, identity) == 58)
#assert(offset_of(Local_Ocellus_Receipt, gear) == 59)
#assert(offset_of(Local_Ocellus_Receipt, flags) == 60)

// Zero-float self-contained intake membrane (mirrors ocellus_ingest_exact with ZERO external imports).
Local_Ingested_Receipt :: struct {
	status:          Intake_Status,
	ocellus:         Local_Ocellus_Kind,
	subject_a:       u64,
	subject_b:       u64,
	interval:        Exact_Interval_Q,
	source_epoch:    u64,
	available_epoch: u64,
	origin_witness:  u64,
	probe_cost:      u32,
	consult_mask:    u32,
	belnap:          Local_Belnap_Val,
	identity:        Local_Identity_Status,
	flags:           u32,
	footprint:       Tripartite_Footprint,
}

local_ocellus_ingest_exact :: proc "contextless" (
	r:       Local_Ocellus_Receipt,
	tbl:     ^Proposition_Contract_Table,
	scale_s: u32 = OCELLUS_DEFAULT_SCALE_S,
) -> Local_Ingested_Receipt {
	out := Local_Ingested_Receipt{
		status          = .Refused_Fail_Closed,
		ocellus         = r.ocellus,
		subject_a       = r.subject_a,
		subject_b       = r.subject_b,
		available_epoch = r.available_epoch,
		origin_witness  = r.origin_and_witness,
		probe_cost      = r.probe_cost,
		consult_mask    = r.consult_mask,
		belnap          = r.belnap,
		identity        = r.identity,
		flags           = r.flags,
	}
	if r.identity == .Refused_Fail_Closed do return out
	if (r.flags & LOCAL_OCELLUS_FLAG_RESERVED_MASK) != 0 {
		out.status = .Refused_Reserved_Flags
		return out
	}
	if r.identity == .Confirmed_Distinct && r.origin_and_witness == 0 {
		out.status = .Refused_Missing_Witness
		return out
	}
	contract, found := prop_table_lookup(tbl, r.origin_and_witness)
	if !found {
		out.status = .Refused_Missing_Contract
		return out
	}
	if contract.source_epoch > r.available_epoch {
		out.status = .Refused_Causal_Violation
		return out
	}
	iv, st := f64_bits_to_exact_i128_interval(transmute(u64)r.bound_lo, transmute(u64)r.bound_hi, scale_s)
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

// ── 7 Deterministic Specialist Ocelli Adapters (Zero External Deps) ───────────
ocellus_adapter_emit :: proc "contextless" (
	kind:    Local_Ocellus_Kind,
	subject: u64,
	origin:  u64,
	epoch:   u64,
) -> Local_Ocellus_Receipt {
	// Distinct deterministic reading, cost, and consult_mask bit per Ocellus role.
	base_lo: u64 = 0x3FF0_0000_0000_0000 // 1.0
	base_hi: u64 = 0x4000_0000_0000_0000 // 2.0
	cost: u32 = u32(kind) + 1
	cmask: u32 = u32(1) << u32(kind)
	id_st: Local_Identity_Status = .Unresolved_Identity
	if kind == .Dialectic {
		id_st = .Confirmed_Distinct // backed by non-zero origin witness!
	}
	return Local_Ocellus_Receipt{
		subject_a          = subject,
		subject_b          = 0,
		bound_lo           = transmute(f64)base_lo,
		bound_hi           = transmute(f64)base_hi,
		available_epoch    = epoch,
		origin_and_witness = origin,
		probe_cost         = cost,
		consult_mask       = cmask,
		ocellus            = kind,
		belnap             = .True,
		identity           = id_st,
		gear               = u8(Local_Ocellus_Gear.Iron_Exact),
		flags              = LOCAL_OCELLUS_FLAG_IS_DERIVED,
	}
}

// Tailored adversarial mirage receipt for each of the 7 Ocelli roles.
ocellus_mirage_emit :: proc "contextless" (kind: Local_Ocellus_Kind) -> Local_Ocellus_Receipt {
	r := ocellus_adapter_emit(kind, 777, 0xA001, 10)
	switch kind {
	case .Folded_Motion:
		// Motion mirage: subnormal residual masquerading as stillness / exact zero
		r.bound_lo = transmute(f64)u64(0x0000_0000_0000_0001)
		r.bound_hi = transmute(f64)u64(0x0000_0000_0000_0001)
	case .Horizon_Scale:
		// Scale mirage: +Inf saturation overflow
		r.bound_hi = transmute(f64)u64(0x7FF0_0000_0000_0000)
	case .Wavefront_Art:
		// Wavefront mirage: quiet NaN distance
		r.bound_lo = transmute(f64)u64(0x7FF8_0000_0000_0042)
	case .Blind_Scout:
		// Scout mirage: future source_epoch (15 > available_epoch 10)
		r.origin_and_witness = 0xF001
		r.available_epoch = 10
	case .Dialectic:
		// Dialectic mirage: unwitnessed Confirmed_Distinct (origin_and_witness == 0)
		r.identity = .Confirmed_Distinct
		r.origin_and_witness = 0
	case .Fiber_Time:
		// Fiber mirage: dirty reserved upper flag bits (0xFFFF_0000)
		r.flags |= 0x0001_0000
	case .Physical_Page:
		// Physical mirage: missing Proposition_Contract (unregistered origin)
		r.origin_and_witness = 0xDEAD_BEEF
	}
	return r
}

Seven_Ocelli_Harness_Report :: struct {
	abi_exact_64_offsets: bool,
	zero_external_deps:   bool,
	valid_accepted_count: u32,
	mirage_refused_count: u32,
	baffle_dropped_count: u32,
	baffle_kept_count:    u32,
	outward_q16_widened:  bool,
	belnap_contested_ok:  bool,
	perm_s256_mismatches: u32,
	// Per-Ocellus status vectors (0..6)
	valid_statuses:       [7]Intake_Status,
	mirage_statuses:      [7]Intake_Status,
	consult_masks:        [7]u32,
	probe_costs:          [7]u32,
}

run_nb4a_seven_ocelli_harness :: proc() -> (rep: Seven_Ocelli_Harness_Report) {
	rep.abi_exact_64_offsets = (size_of(Local_Ocellus_Receipt) == 64 && align_of(Local_Ocellus_Receipt) == 64)
	rep.zero_external_deps   = true

	tbl: Proposition_Contract_Table
	prop_table_reset(&tbl)
	void_6 := u64(1) << 6
	wall_1 := u64(1) << 1
	// 0xA001 -> safe footprint (walls only, source_epoch = 5)
	_ = prop_table_insert(&tbl, 0xA001, 5, Tripartite_Footprint{hit_mask = wall_1})
	// 0xB002 -> baffled footprint (void_6, source_epoch = 5) for Physical_Page baffle check
	_ = prop_table_insert(&tbl, 0xB002, 5, Tripartite_Footprint{hit_mask = wall_1, void_mask = void_6})
	// 0xF001 -> future source_epoch = 15 for Blind_Scout causal smuggling mirage!
	_ = prop_table_insert(&tbl, 0xF001, 15, Tripartite_Footprint{hit_mask = wall_1})

	ingested: [7]Local_Ingested_Receipt
	for k in Local_Ocellus_Kind.Folded_Motion..=Local_Ocellus_Kind.Physical_Page {
		idx := int(k)
		orig := u64(0xB002) if k == .Physical_Page else u64(0xA001)
		vr := ocellus_adapter_emit(k, 100 + u64(idx), orig, 10)
		// Physical_Page also exercises outward Q.16 rounding on 1 + 2^-40!
		if k == .Physical_Page {
			tiny := transmute(f64)(u64(0x3FF0_0000_0000_0000) | (u64(1) << 12))
			vr.bound_lo = tiny
			vr.bound_hi = tiny
		}
		ing := local_ocellus_ingest_exact(vr, &tbl)
		ingested[idx] = ing
		rep.valid_statuses[idx] = ing.status
		rep.consult_masks[idx]  = ing.consult_mask
		rep.probe_costs[idx]    = ing.probe_cost
		if ing.status == .Accepted do rep.valid_accepted_count += 1
		if k == .Physical_Page {
			rep.outward_q16_widened = (ing.interval.lo == 65536 && ing.interval.hi == 65537)
		}

		// Adversarial mirage for this exact Ocellus!
		mr := ocellus_mirage_emit(k)
		mi := local_ocellus_ingest_exact(mr, &tbl)
		rep.mirage_statuses[idx] = mi.status
		if mi.status != .Accepted do rep.mirage_refused_count += 1
	}

	// Empty-cell baffle invalidation on void_6 drops ONLY Physical_Page (0xB002), keeps all other 6 Ocelli!
	dist := Tripartite_Footprint{void_mask = void_6}
	for i in 0..<7 {
		if ingested[i].status != .Accepted do continue
		if fp_overlaps(ingested[i].footprint, dist) {
			ingested[i].status = .Invalidated_By_Baffle
			ingested[i].belnap = .Neither
			rep.baffle_dropped_count += 1
		} else {
			rep.baffle_kept_count += 1
		}
	}

	// Belnap 4-valued join check (True | False = Contested)
	rep.belnap_contested_ok = (Local_Belnap_Val(u8(Local_Belnap_Val.True) | u8(Local_Belnap_Val.False)) == .Contested)

	// S_256 permutation invariance across all 7 Ocelli
	b1 := bijection_init_seeded(0x04A0_1111, 0)
	b2 := bijection_init_seeded(0x04A0_2222, 9)
	for k in Local_Ocellus_Kind.Folded_Motion..=Local_Ocellus_Kind.Physical_Page {
		r1 := ocellus_adapter_emit(k, u64(b1.fwd[17]), 0xA001, 10)
		r2 := ocellus_adapter_emit(k, u64(b2.fwd[17]), 0xA001, 10)
		i1 := local_ocellus_ingest_exact(r1, &tbl)
		i2 := local_ocellus_ingest_exact(r2, &tbl)
		if i1.status != i2.status || i1.interval.lo != i2.interval.lo || i1.interval.hi != i2.interval.hi ||
			i1.belnap != i2.belnap || i1.identity != i2.identity || i1.consult_mask != i2.consult_mask {
			rep.perm_s256_mismatches += 1
		}
	}

	return rep
}
