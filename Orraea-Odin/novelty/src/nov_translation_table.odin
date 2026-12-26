package novelty

// ============================================================================
// Separately Billed Immutable Translation Table (Section 1 Work Order)
// Matching 64-byte frame sizes NEVER establishes semantic compatibility!
// Every cross-domain / cross-scale frame handoff must match an immutable rule
// here and is billed separately to Vitalis (even when refused!).
// Zero floats, zero `do`.
// ============================================================================

NOV_FRAME_VER_V1 :: u8(1)

Translation_Rule :: struct {
	frame_ver:  u8,
	src_domain: Frame_Domain,
	src_scale:  Frame_Scale,
	dst_domain: Frame_Domain,
	dst_scale:  Frame_Scale,
	shift_left: i8,   // >0 left-shift, <0 symmetric right-shift, 0 identity
	cost_vita:  u16,  // separately billed translation fee
}

// Immutable @(rodata) translation rules — explicit allowlist only; everything else fails closed!
@(rodata)
NOV_TRANSLATION_RULES := [22]Translation_Rule{
	// Raw cue -> Ocelli exact integer sense
	{NOV_FRAME_VER_V1, .Raw_Cue,           .Q0_Int,    .Ocelli_Int_Exact,  .Q0_Int,    0, 1},
	// Ocelli exact integer -> direct Ocelli children
	{NOV_FRAME_VER_V1, .Ocelli_Int_Exact,  .Q0_Int,    .Warp_Frame,        .Q0_Int,    0, 1},
	{NOV_FRAME_VER_V1, .Ocelli_Int_Exact,  .Q0_Int,    .Boundary_Symbol,   .Q12_Fixed, 12, 2},
	{NOV_FRAME_VER_V1, .Ocelli_Int_Exact,  .Q0_Int,    .Context_Arith,     .Q8_Fixed,  8, 1},
	{NOV_FRAME_VER_V1, .Ocelli_Int_Exact,  .Q0_Int,    .Rule_Proposal,     .Q0_Int,    0, 1},
	{NOV_FRAME_VER_V1, .Ocelli_Int_Exact,  .Q0_Int,    .Lag_Hypothesis,    .Q0_Int,    0, 1},
	{NOV_FRAME_VER_V1, .Ocelli_Int_Exact,  .Q0_Int,    .Uncertainty_Mark,  .Q0_Int,    0, 1},
	{NOV_FRAME_VER_V1, .Ocelli_Int_Exact,  .Q0_Int,    .Credit_Delta,      .Q4_Fixed,  4, 1},
	{NOV_FRAME_VER_V1, .Ocelli_Int_Exact,  .Q0_Int,    .Memory_Recall,     .Q0_Int,    0, 1},
	{NOV_FRAME_VER_V1, .Ocelli_Int_Exact,  .Q0_Int,    .Imagine_Eval,      .Q8_Fixed,  8, 2},
	{NOV_FRAME_VER_V1, .Ocelli_Int_Exact,  .Q0_Int,    .Intervention_Plan, .Q0_Int,    0, 2},
	{NOV_FRAME_VER_V1, .Ocelli_Int_Exact,  .Q0_Int,    .Route_Regulate,    .Q8_Fixed,  8, 1},
	{NOV_FRAME_VER_V1, .Ocelli_Int_Exact,  .Q0_Int,    .Hepar_Advisory,    .Q0_Int,    0, 1},
	// True DAG parent -> child hops (zero silent bypasses!)
	{NOV_FRAME_VER_V1, .Context_Arith,     .Q8_Fixed,  .Context_Arith,     .Q12_Fixed, 4, 1}, // Synapse -> ACT
	{NOV_FRAME_VER_V1, .Context_Arith,     .Q12_Fixed, .Context_Arith,     .Q16_Fixed, 4, 1}, // ACT -> Attention
	{NOV_FRAME_VER_V1, .Context_Arith,     .Q8_Fixed,  .Context_Arith,     .Q8_Fixed,  0, 1}, // Synapse -> Chronocyte
	{NOV_FRAME_VER_V1, .Boundary_Symbol,   .Q12_Fixed, .Memory_Recall,     .Q8_Fixed, -4, 2}, // Boundary -> HOLO
	{NOV_FRAME_VER_V1, .Rule_Proposal,     .Q0_Int,    .Imagine_Eval,      .Q0_Int,    0, 1}, // Glasswing -> Phantomwing
	{NOV_FRAME_VER_V1, .Intervention_Plan, .Q0_Int,    .Intervention_Plan, .Q8_Fixed,  8, 1}, // DO-CALC -> FORAGE
	{NOV_FRAME_VER_V1, .Route_Regulate,    .Q8_Fixed,  .Route_Regulate,    .Q8_Fixed,  0, 1}, // Crossbar -> Homeostasis
	// Shadow read-only observers (billed to separate observer meter!)
	{NOV_FRAME_VER_V1, .Ocelli_Int_Exact,  .Q0_Int,    .Prism_Shadow,      .Q0_Int,    0, 1},
	{NOV_FRAME_VER_V1, .Ocelli_Int_Exact,  .Q0_Int,    .Bolmo_Shadow,      .Q14_Fixed, 14, 2},
}

Translation_Status :: enum u8 {
	Ok                     = 0,
	Refused_Version        = 1,
	Refused_Domain_Or_Scale= 2,
	Refused_F64_Implicit   = 3,
	Refused_Budget         = 4,
}

@(private)
nov_rshift_sym :: #force_inline proc "contextless" (v: i64, sh: uint) -> i64 {
	if sh == 0 { return v }
	h := i64(1) << (sh - 1)
	if v >= 0 { return (v + h) >> sh }
	return -((-v + h) >> sh)
}

nov_translation_table_digest :: proc "contextless" () -> u64 {
	h := NOV_TRACE_HASH_SEED
	for r in NOV_TRANSLATION_RULES {
		word := u64(r.frame_ver) | (u64(r.src_domain) << 8) | (u64(r.src_scale) << 16) |
			(u64(r.dst_domain) << 24) | (u64(r.dst_scale) << 32) | (u64(u8(r.shift_left)) << 40) | (u64(r.cost_vita) << 48)
		h = nov_mix64(h, word)
	}
	return h
}

// Separately billed translation: NEVER silently converts IEEE f64 bits into integer domain or mismatched versions!
nov_translate_frame :: proc "contextless" (
	ledger:     ^Nov_Ledger,
	src:        Nov_Frame_64,
	dst_domain: Frame_Domain,
	dst_scale:  Frame_Scale,
	is_shadow:  bool,
) -> (dst: Nov_Frame_64, status: Translation_Status) {
	if src.frame_ver != NOV_FRAME_VER_V1 {
		if is_shadow {
			ledger.observer_spent += 1
		} else {
			ledger.live_spent += 1
			ledger.live_refused_charges += 1
			ledger.translation_charges += 1
		}
		return dst, .Refused_Version
	}
	if src.bound_kind == .Float64_Interval && dst_scale != .IEEE_F64 {
		if is_shadow {
			ledger.observer_spent += 1
		} else {
			ledger.live_spent += 1
			ledger.live_refused_charges += 1
			ledger.translation_charges += 1
		}
		return dst, .Refused_F64_Implicit
	}
	for r in NOV_TRANSLATION_RULES {
		if r.frame_ver == src.frame_ver && r.src_domain == src.domain && r.src_scale == src.scale &&
		   r.dst_domain == dst_domain && r.dst_scale == dst_scale {
			cost := u64(r.cost_vita)
			if is_shadow {
				if ledger.observer_spent + cost > ledger.observer_budget_cap {
					return dst, .Refused_Budget
				}
				ledger.observer_spent += cost
				ledger.observer_bytes_moved += size_of(Nov_Frame_64)
			} else {
				if ledger.live_spent + cost > ledger.live_budget_cap {
					ledger.live_refused_charges += 1
					return dst, .Refused_Budget
				}
				ledger.live_spent += cost
				ledger.translation_charges += cost
				ledger.live_bytes_moved += size_of(Nov_Frame_64)
			}
			dst = src
			dst.domain = dst_domain
			dst.scale = dst_scale
			for i in 0 ..< 4 {
				if r.shift_left > 0 {
					dst.payload[i] = src.payload[i] << uint(r.shift_left)
				} else if r.shift_left < 0 {
					dst.payload[i] = nov_rshift_sym(src.payload[i], uint(-r.shift_left))
				}
			}
			return dst, .Ok
		}
	}
	if is_shadow {
		ledger.observer_spent += 1
	} else {
		ledger.live_spent += 1
		ledger.live_refused_charges += 1
		ledger.translation_charges += 1
	}
	return dst, .Refused_Domain_Or_Scale
}
