package crown_dialectic

// ── Deliverable B · Order-Invariant VINCULUM Narcissus Bitwise Polarity-Join,
//    Holonomy Triangle, Polarity_Fence & Fiber-Invariant Adjudication (CD1-G3) ─

Testimony_Record :: struct {
	lineage_id: u64,
	is_dark:    bool,
	polarity:   u8, // POL_POS = 1, POL_NEG = 2
}

Narcissus_Join_Result :: struct {
	d_testimony:             u32,
	has_dark_anchor:         bool,
	has_same_root_conflict:  bool,
	has_cross_root_conflict: bool,
	belnap_contested:        bool,
	epistemic_tag:           u8,
	physical_allowed:        bool,
}

Polarity_Commit_Int :: struct {
	restrictor_mask:  u32,
	mandatory_mask:   u32,
	optional_mask:    u32,
	clause_count:     u32,
	mdl_milli_bits:   u64,
	generality_score: u64,
}

Polarity_Verdict_Int :: enum u8 {
	Allowed_Preserved,
	Allowed_Upward_Weakening,
	Allowed_MDL_Subsumed,
	Refused_Polarity_Veto,
	Refused_Mandatory_Evasion,
	Refused_MDL_Not_Subsumed,
}

Arbiter_Report :: struct {
	narcissus_perms_checked:  u32,
	narcissus_order_flips:    u32,
	narcissus_d_testimony:    u32,
	narcissus_same_conflict:  bool,
	narcissus_contested:      bool,
	clone100_d_testimony:     u32,
	clone100_echo_phys_wt:    u32,
	clone100_dark_override:   bool,
	clone100_echo_unanchored: bool,
	polarity_vetoes_ok:       u32,
	polarity_vetoes_total:    u32,
	polarity_weak_allowed:    bool,
	polarity_mdl_subsumed_ok: bool,
	fiber_pairs_total:        u32,
	fiber_invariant_01:       u32,
	fiber_align_dep_01:       u32,
	// Hillclimb bonus: exact fiber-invariant counts across broader offset sets!
	fiber_invariant_02:       u32,
	fiber_invariant_04:       u32,
	fiber_invariant_all8:     u32,
}

// Bitwise OR polarity join per distinct lineage (NEVER first-writer-wins!).
narcissus_join :: proc "contextless" (recs: []Testimony_Record) -> (res: Narcissus_Join_Result) {
	MAX_LIN :: 16
	lins:  [MAX_LIN]u64
	pols:  [MAX_LIN]u8
	darks: [MAX_LIN]bool
	cnt := 0
	for r in recs {
		p := r.polarity & (POL_POS | POL_NEG)
		idx := -1
		for i in 0..<cnt {
			if lins[i] == r.lineage_id {
				idx = i
				break
			}
		}
		if idx == -1 {
			if cnt >= MAX_LIN {
				res.epistemic_tag = EPISTEMIC_REFUSED
				return res
			}
			lins[cnt]  = r.lineage_id
			pols[cnt]  = p
			darks[cnt] = r.is_dark
			cnt += 1
		} else {
			pols[idx]  |= p
			darks[idx] = darks[idx] || r.is_dark
		}
	}
	res.d_testimony = u32(cnt)
	any_pos := false
	any_neg := false
	for i in 0..<cnt {
		if darks[i] do res.has_dark_anchor = true
		if pols[i] == (POL_POS | POL_NEG) do res.has_same_root_conflict = true
		if (pols[i] & POL_POS) != 0 do any_pos = true
		if (pols[i] & POL_NEG) != 0 do any_neg = true
	}
	res.has_cross_root_conflict = (!res.has_same_root_conflict) && any_pos && any_neg
	res.belnap_contested = res.has_same_root_conflict || (any_pos && any_neg)
	if res.belnap_contested {
		res.epistemic_tag = EPISTEMIC_CONTESTED
		res.physical_allowed = false
	} else if !res.has_dark_anchor {
		res.epistemic_tag = EPISTEMIC_FLAT_UNANCHORED
		res.physical_allowed = false
	} else {
		res.epistemic_tag = EPISTEMIC_FLAT_ANCHORED
		res.physical_allowed = true
	}
	return res
}

check_polarity_revision_int :: proc "contextless" (old_c, new_c: Polarity_Commit_Int) -> Polarity_Verdict_Int {
	if (old_c.restrictor_mask & ~new_c.restrictor_mask) != 0 do return .Refused_Polarity_Veto
	if (old_c.mandatory_mask  & ~new_c.mandatory_mask)  != 0 do return .Refused_Mandatory_Evasion
	if (old_c.optional_mask   & ~new_c.optional_mask)   != 0 do return .Allowed_Upward_Weakening
	return .Allowed_Preserved
}

check_mdl_subsumption_int :: proc "contextless" (old_c, new_c: Polarity_Commit_Int) -> Polarity_Verdict_Int {
	v := check_polarity_revision_int(old_c, new_c)
	if v == .Refused_Polarity_Veto || v == .Refused_Mandatory_Evasion do return v
	if new_c.generality_score >= old_c.generality_score && new_c.mdl_milli_bits < old_c.mdl_milli_bits {
		return .Allowed_MDL_Subsumed
	}
	return .Refused_MDL_Not_Subsumed
}

@(private)
rotl8 :: #force_inline proc "contextless" (b: u8, d: u8) -> u8 {
	s := d & 7
	if s == 0 do return b
	return (b << s) | (b >> (8 - s))
}

// Fiber-invariant XOR popcount query: returns (score, invariant_ok).
fiber_sync_xor_count :: proc "contextless" (a, b: u8, offset_mask: u8) -> (score: u8, ok: bool) {
	if offset_mask == 0 do return 0, false
	first := true
	ref: u8 = 0
	for d in u8(0)..<8 {
		if (offset_mask & (u8(1) << d)) == 0 do continue
		cur := u8(intrinsics_popcnt8(a ~ rotl8(b, d)))
		if first {
			ref = cur
			first = false
		} else if cur != ref {
			return 0, false
		}
	}
	return ref, true
}

@(private)
intrinsics_popcnt8 :: #force_inline proc "contextless" (v: u8) -> int {
	x := v
	c := 0
	for x != 0 {
		x &= x - 1
		c += 1
	}
	return c
}

// Generate all 24 permutations of 4 indices (Heap / direct factoradic, contextless).
@(private)
perm4_elem :: proc "contextless" (idx: int, out: ^[4]int) {
	pool := [4]int{0, 1, 2, 3}
	rem := idx
	divs := [4]int{6, 2, 1, 1}
	n := 4
	for pos in 0..<4 {
		pick := rem / divs[pos]
		rem %= divs[pos]
		out[pos] = pool[pick]
		for k := pick; k < n - 1; k += 1 {
			pool[k] = pool[k + 1]
		}
		n -= 1
	}
}

run_cd1_g3_arbiter :: proc "contextless" () -> (rep: Arbiter_Report) {
	// 1. 24-Permutation Control on [(L1, POS), (L1, NEG), (L1, POS), (DARK, POS)]
	base := [4]Testimony_Record{
		{lineage_id = 1001, is_dark = false, polarity = POL_POS},
		{lineage_id = 1001, is_dark = false, polarity = POL_NEG},
		{lineage_id = 1001, is_dark = false, polarity = POL_POS},
		{lineage_id = 9999, is_dark = true,  polarity = POL_POS},
	}
	for pi in 0..<24 {
		ord: [4]int
		perm4_elem(pi, &ord)
		perm_recs := [4]Testimony_Record{base[ord[0]], base[ord[1]], base[ord[2]], base[ord[3]]}
		j := narcissus_join(perm_recs[:])
		rep.narcissus_perms_checked += 1
		if pi == 0 {
			rep.narcissus_d_testimony   = j.d_testimony
			rep.narcissus_same_conflict = j.has_same_root_conflict
			rep.narcissus_contested     = j.belnap_contested
		}
		if j.d_testimony != 2 || !j.has_same_root_conflict || !j.belnap_contested || j.physical_allowed {
			rep.narcissus_order_flips += 1
		}
	}

	// 2. 100-Clone Zero-Physical-Evidence Control (+ 1 Dark Eye dissenter)
	clones100: [100]Testimony_Record
	for i in 0..<100 do clones100[i] = {lineage_id = 777, is_dark = false, polarity = POL_POS}
	cj := narcissus_join(clones100[:])
	rep.clone100_d_testimony     = cj.d_testimony
	rep.clone100_echo_unanchored = (cj.epistemic_tag == EPISTEMIC_FLAT_UNANCHORED && !cj.physical_allowed)
	rep.clone100_echo_phys_wt    = 0
	mixed101: [101]Testimony_Record
	for i in 0..<100 do mixed101[i] = clones100[i]
	mixed101[100] = {lineage_id = 4242, is_dark = true, polarity = POL_NEG}
	mj := narcissus_join(mixed101[:])
	rep.clone100_dark_override = (mj.d_testimony == 2 && mj.belnap_contested && !mj.physical_allowed)

	// 3. Polarity_Fence: all 7 restrictors + mandatory obligation + upward weakening + MDL
	old_c := Polarity_Commit_Int{
		restrictor_mask = RESTRICTOR_ALL,
		mandatory_mask  = 0x03,
		optional_mask   = 0x0C,
		clause_count    = 4,
		mdl_milli_bits  = 12000,
		generality_score = 10,
	}
	for bit in u32(0)..<7 {
		rep.polarity_vetoes_total += 1
		drop := old_c
		drop.restrictor_mask &= ~(u32(1) << bit)
		if check_polarity_revision_int(old_c, drop) == .Refused_Polarity_Veto {
			rep.polarity_vetoes_ok += 1
		}
	}
	rep.polarity_vetoes_total += 1
	drop_m := old_c
	drop_m.mandatory_mask &= ~u32(1)
	if check_polarity_revision_int(old_c, drop_m) == .Refused_Mandatory_Evasion {
		rep.polarity_vetoes_ok += 1
	}
	weak := old_c
	weak.optional_mask &= ~u32(0x04)
	rep.polarity_weak_allowed = (check_polarity_revision_int(old_c, weak) == .Allowed_Upward_Weakening)
	sub := old_c
	sub.mdl_milli_bits = 9500
	sub.generality_score = 12
	rep.polarity_mdl_subsumed_ok = (check_mdl_subsumption_int(old_c, sub) == .Allowed_MDL_Subsumed)

	// 4. Exhaustive 65,536 pairs of 8-bit traces (offsets {0,1}, {0,2}, {0,4}, {0..7})
	for a in 0..<256 {
		for b in 0..<256 {
			rep.fiber_pairs_total += 1
			_, ok01 := fiber_sync_xor_count(u8(a), u8(b), (1 << 0) | (1 << 1))
			if ok01 do rep.fiber_invariant_01 += 1
			else    do rep.fiber_align_dep_01 += 1

			_, ok02 := fiber_sync_xor_count(u8(a), u8(b), (1 << 0) | (1 << 2))
			if ok02 do rep.fiber_invariant_02 += 1
			_, ok04 := fiber_sync_xor_count(u8(a), u8(b), (1 << 0) | (1 << 4))
			if ok04 do rep.fiber_invariant_04 += 1
			_, okall := fiber_sync_xor_count(u8(a), u8(b), 0xFF)
			if okall do rep.fiber_invariant_all8 += 1
		}
	}
	return rep
}
