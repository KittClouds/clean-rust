package dialectic_ocellus

// ============================================================================
// Blade 6a · Polarity-Preserving Commitment Fence
// - Allows upward-assertive optional weakening when all downward-monotone
//   restrictors and mandatory obligations are preserved.
// - Hard veto (Refused_Polarity_Veto) on dropping ANY restrictor:
//   NOT, NEVER, ONLY, UNLESS, EXCEPT, BEFORE, AFTER.
// - Hard veto (Refused_Mandatory_Evasion) on dropping any mandatory obligation.
// - Generality-Weighted MDL strict subsumption check.
// ============================================================================

Polarity_Verdict :: enum u8 {
	Allowed_Preserved,
	Allowed_Upward_Weakening,
	Allowed_MDL_Subsumed,
	Refused_Polarity_Veto,
	Refused_Mandatory_Evasion,
	Refused_MDL_Not_Subsumed,
}

check_polarity_revision :: proc "contextless" (old_c, new_c: Polarity_Commit) -> (Polarity_Verdict, Dialectic_Error) {
	// Hard veto: every downward-monotone restrictor present in old_c MUST remain in new_c.
	if (old_c.restrictor_mask & ~new_c.restrictor_mask) != 0 {
		return .Refused_Polarity_Veto, .Refused_Polarity_Veto
	}
	// Hard veto: every mandatory obligation present in old_c MUST remain in new_c.
	if (old_c.mandatory_mask & ~new_c.mandatory_mask) != 0 {
		return .Refused_Mandatory_Evasion, .Refused_Mandatory_Evasion
	}
	// Upward-assertive optional weakening is allowed when restrictors & mandatory obligations hold.
	if (old_c.optional_mask & ~new_c.optional_mask) != 0 {
		return .Allowed_Upward_Weakening, .None
	}
	return .Allowed_Preserved, .None
}

// Generality-Weighted MDL strict subsumption:
// Requires all restrictors & mandatory obligations preserved, generality non-decreasing,
// and strictly lower MDL bit cost (weighted by generality factor when > 0).
check_mdl_strict_subsumption :: proc "contextless" (old_c, new_c: Polarity_Commit) -> (Polarity_Verdict, Dialectic_Error) {
	pv, perr := check_polarity_revision(old_c, new_c)
	if perr != .None {
		return pv, perr
	}
	if new_c.generality_score >= old_c.generality_score && new_c.mdl_bits < old_c.mdl_bits {
		return .Allowed_MDL_Subsumed, .None
	}
	return .Refused_MDL_Not_Subsumed, .Invalid_Parameter
}
