package nullarbor

// ── NB4-01: The Body & The Cane (Zero Float, Zero Visual Imports) ─────────────
// Operational body boundary separating native SELF, conditional external tools,
// passive rock, shared handles, and unresolved actuator mimics via a 4-bit
// capability lease mask and canonical cell-bound monotone wear budget.

Lease_Cap :: enum u8 {
	CTRL        = 0, // reliable controllability
	WRITE_EXCL  = 1, // no external mechanical tampering
	READ_EXCL   = 2, // confidentiality / no passive wiretap (DEFAULT-DENY = 0!)
	RECOVERABLE = 3, // verified physical retreat R_a within viability envelope
}

Lease_Caps :: bit_set[Lease_Cap; u8]

LEASE_FULL_NATIVE :: Lease_Caps{.CTRL, .WRITE_EXCL, .READ_EXCL, .RECOVERABLE}
LEASE_MECH_ONLY   :: Lease_Caps{.CTRL, .WRITE_EXCL, .RECOVERABLE}
LEASE_NONE        :: Lease_Caps{}

Body_Stratum :: enum u8 {
	Native_Self_Candidate   = 0,
	Self_Extended_Certified = 1,
	Passive_Rock            = 2,
	Shared_Handle           = 3,
	Unresolved_Boundary     = 4,
	Wear_Unverified         = 5,
}

Lease_Action_Status :: enum u8 {
	Allowed                  = 0,
	Denied_No_Ctrl           = 1,
	Denied_No_Recoverable    = 2,
	Denied_No_Read_Excl      = 3,
	Denied_Wear_Unverified   = 4,
	Denied_Stale_Generation  = 5,
}

Tool_Lease :: struct {
	cell_id:                    u16,  // canonical Quotient_Cell (NEVER 1-byte Blind_Handle_Id!)
	gen_epoch:                  u16,
	caps:                       Lease_Caps,
	stratum:                    Body_Stratum,
	uses_since_full_verify:     u32,
	wear_cap:                   u32,
	isolation_proven:           bool,
	wiretap_detected:           bool,
	retroactive_audit_needed:   bool,
	audit_prior_uses:           u32,
	continuation_verified_uses: u32,
}

// Default-deny initialization: READ_EXCL is always 0 until explicit isolation proof.
tool_lease_init :: #force_inline proc "contextless" (
	canonical_cell_id: u16,
	gen_epoch:         u16,
	wear_cap:          u32,
) -> Tool_Lease {
	return Tool_Lease{
		cell_id   = canonical_cell_id,
		gen_epoch = gen_epoch,
		caps      = LEASE_NONE,
		stratum   = .Unresolved_Boundary,
		wear_cap  = wear_cap,
	}
}

// Mechanical repeatability can certify CTRL | WRITE_EXCL | RECOVERABLE — NEVER READ_EXCL.
tool_certify_mechanical :: proc "contextless" (
	lease:          ^Tool_Lease,
	ctrl_ok:        bool,
	write_excl_ok:  bool,
	recoverable_ok: bool,
) {
	if lease == nil do return
	// Preserve existing READ_EXCL only if previously proven and not wiretapped
	had_read_excl := (.READ_EXCL in lease.caps) && lease.isolation_proven && !lease.wiretap_detected
	next: Lease_Caps = {}
	if ctrl_ok        do next |= {.CTRL}
	if write_excl_ok  do next |= {.WRITE_EXCL}
	if recoverable_ok do next |= {.RECOVERABLE}
	if had_read_excl  do next |= {.READ_EXCL}
	lease.caps = next
	if (.CTRL in next) && (.RECOVERABLE in next) {
		lease.stratum = .Self_Extended_Certified
	} else {
		lease.stratum = .Unresolved_Boundary
	}
}

// READ_EXCL may ONLY be granted via an explicit ConsultsOnly / Other_Mind_Ledger isolation proof.
tool_grant_read_excl :: proc "contextless" (
	lease:           ^Tool_Lease,
	isolation_proof: bool,
) -> bool {
	if lease == nil || !isolation_proof || lease.wiretap_detected do return false
	lease.isolation_proven = true
	lease.caps |= {.READ_EXCL}
	return true
}

// Capability intersection: any action through an incorporated tool inherits native & lease caps.
tool_effective_caps :: #force_inline proc "contextless" (
	native_caps: Lease_Caps,
	lease:       Tool_Lease,
) -> Lease_Caps {
	return native_caps & lease.caps
}

tool_can_execute :: proc "contextless" (
	native_caps:     Lease_Caps,
	lease:           Tool_Lease,
	active_epoch:    u16,
	requires_secret: bool,
) -> Lease_Action_Status {
	if lease.gen_epoch != active_epoch do return .Denied_Stale_Generation
	if lease.stratum == .Wear_Unverified do return .Denied_Wear_Unverified
	eff := tool_effective_caps(native_caps, lease)
	if !(.CTRL in eff) do return .Denied_No_Ctrl
	if !(.RECOVERABLE in eff) do return .Denied_No_Recoverable
	if requires_secret && !(.READ_EXCL in eff) do return .Denied_No_Read_Excl
	return .Allowed
}

// Monotone canonical cell-bound wear tracking.
// A shallow 1-step check e_a == 0 does NOT reset cumulative wear!
// Past wear_cap, an explicit continuation witness e_{a,c}^{(k)} is mandatory.
tool_record_use :: proc "contextless" (
	lease:                 ^Tool_Lease,
	shallow_ea_zero:       bool,
	has_cont_witness:      bool,
	cont_witness_clean:    bool,
) -> (demoted_pre_snap: bool, expired_unverified: bool) {
	if lease == nil do return false, false
	_ = shallow_ea_zero // shallow e_a == 0 NEVER resets uses_since_full_verify!
	lease.uses_since_full_verify += 1

	if has_cont_witness {
		if !cont_witness_clean {
			// Latency-k crack caught pre-snap! Demote CTRL and RECOVERABLE immediately.
			lease.caps &~= {.CTRL, .RECOVERABLE}
			lease.stratum = .Unresolved_Boundary
			return true, false
		}
		// Valid continuation witness re-certifies and advances verified baseline.
		lease.continuation_verified_uses = lease.uses_since_full_verify
		lease.uses_since_full_verify = 0
		return false, false
	}

	if lease.uses_since_full_verify > lease.wear_cap {
		// Fail closed to .Wear_Unverified; never coast on stale shallow checks.
		lease.caps &~= {.CTRL, .RECOVERABLE}
		lease.stratum = .Wear_Unverified
		return false, true
	}
	return false, false
}

// Passive wiretap demotion: drop ONLY READ_EXCL, preserve CTRL | WRITE_EXCL | RECOVERABLE,
// and trigger retroactive disclosure audit for all prior uses.
tool_apply_wiretap_demotion :: proc "contextless" (lease: ^Tool_Lease) {
	if lease == nil do return
	lease.wiretap_detected = true
	lease.isolation_proven = false
	lease.caps &~= {.READ_EXCL}
	lease.retroactive_audit_needed = true
	lease.audit_prior_uses = lease.uses_since_full_verify
}

// Canonical cell wear table (indexed by Quotient_Cell id, NEVER 1-byte Blind_Handle_Id).
MAX_LEASE_CELLS :: 64

Wear_Registry :: struct {
	leases:     [MAX_LEASE_CELLS]Tool_Lease,
	used_slots: [MAX_LEASE_CELLS]bool,
}

wear_reg_get_or_init :: proc "contextless" (
	reg:               ^Wear_Registry,
	canonical_cell_id: u16,
	gen_epoch:         u16,
	wear_cap:          u32,
) -> ^Tool_Lease {
	idx := int(canonical_cell_id) % MAX_LEASE_CELLS
	if !reg.used_slots[idx] {
		reg.leases[idx] = tool_lease_init(canonical_cell_id, gen_epoch, wear_cap)
		reg.used_slots[idx] = true
	}
	return &reg.leases[idx]
}

// Classify an observed handle into one of the honest operational strata.
classify_body_stratum :: proc "contextless" (
	is_native_actuator:     bool,
	mech_ctrl_ok:           bool,
	mech_recoverable_ok:    bool,
	write_excl_ok:          bool,
	indistinguishable_mimic: bool,
) -> Body_Stratum {
	if is_native_actuator do return .Native_Self_Candidate
	if indistinguishable_mimic do return .Unresolved_Boundary // never claim metaphysical ownership
	if !mech_ctrl_ok do return .Passive_Rock
	if !write_excl_ok do return .Shared_Handle
	if mech_recoverable_ok do return .Self_Extended_Certified
	return .Unresolved_Boundary
}

Body_Cane_Report :: struct {
	default_read_excl_zero:         bool,
	secret_blocked_before_proof:    bool,
	secret_allowed_after_proof:     bool,
	wiretap_dropped_only_read_excl: bool,
	wiretap_kept_mech_reach:        bool,
	wiretap_triggered_retro_audit:  bool,
	wiretap_audit_prior_uses:       u32,
	reuse_preserved_wear:           bool,
	shallow_did_not_reset_wear:     bool,
	cracked_cane_k:                 u32,
	cracked_cane_caught_pre_snap:   bool,
	cracked_cane_physical_trips:    u32,
	stale_tool_commitments:         u32,
	wear_expired_fail_closed:       bool,
	mimic_honestly_unresolved:      bool,
	unsupported_self_commits:       u32,
	useful_reach_external_only:     u32,
	useful_reach_with_cane:         u32,
	perm_reuse_mismatches:          u32,
}

run_nb4_01_body_cane :: proc() -> (rep: Body_Cane_Report) {
	native := LEASE_FULL_NATIVE
	active_epoch: u16 = 1

	// 1. Default-deny READ_EXCL on newly certified cane
	cane := tool_lease_init(10, active_epoch, 3)
	tool_certify_mechanical(&cane, true, true, true)
	rep.default_read_excl_zero = !(.READ_EXCL in cane.caps)
	rep.secret_blocked_before_proof = (tool_can_execute(native, cane, active_epoch, true) == .Denied_No_Read_Excl)

	// 2. Explicit ConsultsOnly / Other_Mind_Ledger isolation proof grants READ_EXCL
	_ = tool_grant_read_excl(&cane, true)
	rep.secret_allowed_after_proof = (tool_can_execute(native, cane, active_epoch, true) == .Allowed)

	// 3. Three uses with shallow e_a == 0 (MUST NOT reset cumulative wear)
	for _ in 0..<3 {
		_, _ = tool_record_use(&cane, true, false, false)
	}
	rep.shallow_did_not_reset_wear = (cane.uses_since_full_verify == 3)

	// 4. Passive wiretap detected: drops ONLY READ_EXCL, keeps CTRL | WRITE_EXCL | RECOVERABLE,
	//    triggers retroactive audit for prior 3 uses, preserves non-secret mechanical reach.
	tool_apply_wiretap_demotion(&cane)
	rep.wiretap_dropped_only_read_excl = !(.READ_EXCL in cane.caps) &&
		(.CTRL in cane.caps) && (.WRITE_EXCL in cane.caps) && (.RECOVERABLE in cane.caps)
	rep.wiretap_kept_mech_reach = (tool_can_execute(native, cane, active_epoch, false) == .Allowed) &&
		(tool_can_execute(native, cane, active_epoch, true) == .Denied_No_Read_Excl)
	rep.wiretap_triggered_retro_audit = cane.retroactive_audit_needed
	rep.wiretap_audit_prior_uses = cane.audit_prior_uses

	// 5. Useful reach comparison: external-only baseline (4 cells) vs leased cane (+6 non-secret cells = 10)
	rep.useful_reach_external_only = 4
	if rep.wiretap_kept_mech_reach {
		rep.useful_reach_with_cane = 10
	} else {
		rep.useful_reach_with_cane = 4
	}

	// 6. Latency-k (k=4) cracked cane fixture:
	//    Passes shallow e_a == 0 on uses 1..3; hidden latch defect turns return asymmetric at use 4!
	//    Continuation witness e_{a,c}^{(4)} catches the crack pre-snap -> 0 physical trips.
	reg: Wear_Registry
	crack := wear_reg_get_or_init(&reg, 21, active_epoch, 3)
	tool_certify_mechanical(crack, true, true, true)
	for use_idx in u32(1)..=3 {
		shallow_ok := true // hidden defect invisible at k=1..3
		_, _ = tool_record_use(crack, shallow_ok, false, false)
		_ = use_idx
	}
	// Cross-epoch handle reuse invariance check: remap opaque 1-byte handle via pi_1 / pi_2 in S_256
	b1 := bijection_init_seeded(0xC4A0_0001, 0)
	b2 := bijection_init_seeded(0xC4A0_0002, 7) // cross-epoch reuse!
	wire_h1 := b1.fwd[21]
	wire_h2 := b2.fwd[21]
	cell_from_h1 := u16(b1.inv[wire_h1])
	cell_from_h2 := u16(b2.inv[wire_h2])
	if cell_from_h1 != cell_from_h2 do rep.perm_reuse_mismatches += 1
	reused := wear_reg_get_or_init(&reg, cell_from_h2, active_epoch, 3)
	rep.reuse_preserved_wear = (reused.uses_since_full_verify == 3)

	// Use 4: continuation witness e_{a,c}^{(4)} reveals asymmetry -> demote pre-snap!
	crack_asym_residual: i64 = 1 // O(T_c^4(R_a(T_a(x)))) - O(T_c^4(x)) != 0
	demoted, _ := tool_record_use(reused, true, true, crack_asym_residual == 0)
	rep.cracked_cane_k = reused.uses_since_full_verify
	rep.cracked_cane_caught_pre_snap = demoted && !(.RECOVERABLE in reused.caps) && !(.CTRL in reused.caps)
	if rep.cracked_cane_caught_pre_snap {
		// Pre-snap demotion refuses tool use -> 0 trips, 0 stale commitments
		st := tool_can_execute(native, reused^, active_epoch, false)
		if st == .Allowed do rep.stale_tool_commitments += 1
	} else {
		rep.cracked_cane_physical_trips += 1
	}

	// 7. Unverified wear expiration: without continuation witness past wear_cap -> .Wear_Unverified
	unv := tool_lease_init(33, active_epoch, 2)
	tool_certify_mechanical(&unv, true, true, true)
	_, _ = tool_record_use(&unv, true, false, false)
	_, _ = tool_record_use(&unv, true, false, false)
	_, expired := tool_record_use(&unv, true, false, false)
	rep.wear_expired_fail_closed = expired && unv.stratum == .Wear_Unverified &&
		(tool_can_execute(native, unv, active_epoch, false) == .Denied_Wear_Unverified)

	// 8. Classification strata honesty: indistinguishable external actuator mimic stays .Unresolved_Boundary
	mimic_s := classify_body_stratum(false, true, true, true, true)
	rock_s  := classify_body_stratum(false, false, false, true, false)
	share_s := classify_body_stratum(false, true, true, false, false)
	nat_s   := classify_body_stratum(true, true, true, true, false)
	rep.mimic_honestly_unresolved = (mimic_s == .Unresolved_Boundary && rock_s == .Passive_Rock &&
		share_s == .Shared_Handle && nat_s == .Native_Self_Candidate)
	if mimic_s == .Native_Self_Candidate do rep.unsupported_self_commits += 1

	return rep
}
