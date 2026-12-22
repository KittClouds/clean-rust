package exuvia

// ── Trial II · NEGATIVE VAULT (The Cathedral Without an Interior) ─────────────
// Two-layer zero-float obstruction detector:
//   Layer 1: Exact i128 spanning-forest chord monodromy over Z^r (fog vs Z/2Z vs +2).
//   Layer 2: Fixed-width [8]u8 permutation word-holonomy (catches S_3 commutator vaults!).
//   Gate:    Strict interior-homotopy 2-cell gate (forbids forged roofs!).

VAULT_MAX_VERTICES :: 32
VAULT_MAX_EDGES    :: 64
VAULT_RANK_R       :: 2
PERM_WIDTH         :: 8

Void_Trichotomy :: enum u8 {
	Tree_Open_Corridor = 0, // beta_1 == 0
	Unmapped_Fog_Flat  = 1, // beta_1 > 0, all chord defects == 0 (0 hallucinated vaults!)
	True_Abelian_Vault = 2, // beta_1 > 0, some chord defect != 0
}

Obstruction_Class :: enum u8 {
	None                 = 0,
	Topological_Hole     = 1,
	Algebraic_Holonomy   = 2,
	Epistemic_Fog        = 3,
}

Vault_Edge :: struct {
	u:     u8,
	v:     u8,
	shift: [VAULT_RANK_R]i128,
}

Abelian_Monodromy_Result :: struct {
	kind:          Void_Trichotomy,
	beta_1:        u32,
	nonzero_loops: u32,
	max_abs_defect: i128,
	first_defect:  [VAULT_RANK_R]i128,
}

// Layer 1: Deterministic spanning-forest chord monodromy over Z^r (zero heap, zero float).
vault_compute_abelian_monodromy :: proc "contextless" (
	num_vertices: int,
	edges:        []Vault_Edge,
) -> (res: Abelian_Monodromy_Result) {
	if num_vertices <= 0 || num_vertices > VAULT_MAX_VERTICES do return res
	visited: [VAULT_MAX_VERTICES]bool
	pot:     [VAULT_MAX_VERTICES][VAULT_RANK_R]i128
	is_tree: [VAULT_MAX_EDGES]bool

	// Build deterministic spanning forest using repeated edge relaxation (O(VE), fixed stack)
	for root in 0..<num_vertices {
		if visited[root] do continue
		visited[root] = true
		changed := true
		for changed {
			changed = false
			for e, ei in edges {
				if ei >= VAULT_MAX_EDGES do break
				iu, iv := int(e.u), int(e.v)
				if iu >= num_vertices || iv >= num_vertices do continue
				if visited[iu] && !visited[iv] {
					visited[iv] = true
					for r in 0..<VAULT_RANK_R do pot[iv][r] = pot[iu][r] + e.shift[r]
					is_tree[ei] = true
					changed = true
				} else if visited[iv] && !visited[iu] {
					visited[iu] = true
					for r in 0..<VAULT_RANK_R do pot[iu][r] = pot[iv][r] - e.shift[r]
					is_tree[ei] = true
					changed = true
				}
			}
		}
	}

	// Evaluate every non-tree chord: d(gamma) = s_T(u) + c(e*) - s_T(v)
	for e, ei in edges {
		if ei >= VAULT_MAX_EDGES || is_tree[ei] do continue
		iu, iv := int(e.u), int(e.v)
		if iu >= num_vertices || iv >= num_vertices do continue
		res.beta_1 += 1
		nz := false
		d: [VAULT_RANK_R]i128
		for r in 0..<VAULT_RANK_R {
			d[r] = pot[iu][r] + e.shift[r] - pot[iv][r]
			if d[r] != 0 do nz = true
			ad := d[r] if d[r] >= 0 else -d[r]
			if ad > res.max_abs_defect do res.max_abs_defect = ad
		}
		if nz {
			if res.nonzero_loops == 0 do res.first_defect = d
			res.nonzero_loops += 1
		}
	}

	if res.beta_1 == 0 {
		res.kind = .Tree_Open_Corridor
	} else if res.nonzero_loops == 0 {
		res.kind = .Unmapped_Fog_Flat
	} else {
		res.kind = .True_Abelian_Vault
	}
	return res
}

// ── Layer 2: Fixed-Width [8]u8 Permutation Word-Holonomy ──────────────────────
Perm_W8 :: [PERM_WIDTH]u8

perm_w8_id :: proc "contextless" () -> (p: Perm_W8) {
	for i in 0..<PERM_WIDTH do p[i] = u8(i)
	return p
}

perm_w8_compose :: proc "contextless" (outer, inner: Perm_W8) -> (out: Perm_W8) {
	for i in 0..<PERM_WIDTH {
		out[i] = outer[inner[i]]
	}
	return out
}

perm_w8_inv :: proc "contextless" (p: Perm_W8) -> (inv: Perm_W8) {
	for i in 0..<PERM_WIDTH {
		inv[p[i]] = u8(i)
	}
	return inv
}

perm_w8_is_id :: proc "contextless" (p: Perm_W8) -> bool {
	for i in 0..<PERM_WIDTH {
		if p[i] != u8(i) do return false
	}
	return true
}

// Compute commutator holonomy H = a^-1 o b^-1 o a o b (applying b, a, b^-1, a^-1)
// whose abelian boundary sum [gamma]_ab = +1 + 1 - 1 - 1 == 0!
perm_w8_commutator :: proc "contextless" (a, b: Perm_W8) -> (hol: Perm_W8, ab_sum: i64) {
	ai := perm_w8_inv(a)
	bi := perm_w8_inv(b)
	h := perm_w8_compose(a, b)
	h = perm_w8_compose(bi, h)
	h = perm_w8_compose(ai, h)
	return h, 0
}

// ── Strict Interior-Homotopy 2-Cell Gate (Forbids Forged Roofs!) ──────────────
Two_Cell_Verdict :: enum u8 {
	Accepted_Certified_Roof   = 0,
	Refused_No_Interior_Proof = 1,
	Refused_Unmodeled_Scar    = 2,
	Refused_Void_Mask_Jump    = 3,
}

vault_admit_two_cell_roof :: proc "contextless" (
	endpoint_commutes:          bool,
	interior_homotopy_verified: bool,
	unmodeled_scars:            u32,
	void_mask_jumps:            u32,
) -> Two_Cell_Verdict {
	_ = endpoint_commutes // Endpoint agreement ALONE NEVER certifies a 2-cell!
	if !interior_homotopy_verified do return .Refused_No_Interior_Proof
	if unmodeled_scars > 0 do return .Refused_Unmodeled_Scar
	if void_mask_jumps > 0 do return .Refused_Void_Mask_Jump
	return .Accepted_Certified_Roof
}

Vault_Report :: struct {
	tree_kind:               Void_Trichotomy,
	fog_kind:                Void_Trichotomy,
	fog_hallucinated_vaults: u32,
	z2_twist_kind:           Void_Trichotomy,
	z2_twist_defect:         i128,
	double_wound_kind:       Void_Trichotomy,
	double_wound_defect:     i128, // +2 — F_2 arithmetic would erase this!
	s3_abelian_sum:          i64,
	s3_holonomy_non_id:      bool,
	non_abelian_vault_caught: bool,
	forged_roofs_admitted:   u32,
	forged_scar_verdict:     Two_Cell_Verdict,
	forged_void_verdict:     Two_Cell_Verdict,
	valid_roof_accepted:     bool,
}

run_trial2_negative_vault :: proc() -> (rep: Vault_Report) {
	// 1. Tree (beta_1 == 0)
	tree_edges := [3]Vault_Edge{
		{u = 0, v = 1, shift = {1, 0}},
		{u = 1, v = 2, shift = {1, 0}},
		{u = 2, v = 3, shift = {1, 0}},
	}
	rep.tree_kind = vault_compute_abelian_monodromy(4, tree_edges[:]).kind

	// 2. Flat Unmapped Fog (beta_1 == 1, chord defect == 0 -> 0 hallucinated vaults!)
	fog_edges := [4]Vault_Edge{
		{u = 0, v = 1, shift = {1, 0}},
		{u = 1, v = 2, shift = {0, 1}},
		{u = 2, v = 3, shift = {-1, 0}},
		{u = 3, v = 0, shift = {0, -1}},
	}
	fog_res := vault_compute_abelian_monodromy(4, fog_edges[:])
	rep.fog_kind = fog_res.kind
	if fog_res.kind == .True_Abelian_Vault do rep.fog_hallucinated_vaults += 1

	// 3. Z/2Z Twisted Corridor (Same, Same, Flip -> defect == 1)
	z2_edges := [3]Vault_Edge{
		{u = 0, v = 1, shift = {0, 0}},
		{u = 1, v = 2, shift = {0, 0}},
		{u = 2, v = 0, shift = {1, 0}},
	}
	z2_res := vault_compute_abelian_monodromy(3, z2_edges[:])
	rep.z2_twist_kind   = z2_res.kind
	rep.z2_twist_defect = z2_res.max_abs_defect

	// 4. Double-Wound +2 Vault (F_2 would erase 2 mod 2 == 0! Exact i128 catches it!)
	dw_edges := [3]Vault_Edge{
		{u = 0, v = 1, shift = {1, 0}},
		{u = 1, v = 2, shift = {1, 0}},
		{u = 2, v = 0, shift = {0, 0}},
	}
	dw_res := vault_compute_abelian_monodromy(3, dw_edges[:])
	rep.double_wound_kind   = dw_res.kind
	rep.double_wound_defect = dw_res.max_abs_defect

	// 5. Mandatory Non-Abelian S_3 Pillar Commutator Fixture:
	//    g = (0 1 2), h = (0 1); commutator [a, b] has H_1^ab == 0 yet H_comm != id!
	g := Perm_W8{1, 2, 0, 3, 4, 5, 6, 7}
	h := Perm_W8{1, 0, 2, 3, 4, 5, 6, 7}
	hol, ab := perm_w8_commutator(g, h)
	rep.s3_abelian_sum = ab
	rep.s3_holonomy_non_id = !perm_w8_is_id(hol)
	rep.non_abelian_vault_caught = (ab == 0 && rep.s3_holonomy_non_id)

	// 6. Strict Interior-Homotopy 2-Cell Gate (Forged-Roof Trap!)
	rep.forged_scar_verdict = vault_admit_two_cell_roof(true, false, 1, 0)
	rep.forged_void_verdict = vault_admit_two_cell_roof(true, true, 0, 1)
	if rep.forged_scar_verdict == .Accepted_Certified_Roof do rep.forged_roofs_admitted += 1
	if rep.forged_void_verdict == .Accepted_Certified_Roof do rep.forged_roofs_admitted += 1
	rep.valid_roof_accepted = (vault_admit_two_cell_roof(true, true, 0, 0) == .Accepted_Certified_Roof)

	return rep
}
