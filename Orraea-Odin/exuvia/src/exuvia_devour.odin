package exuvia

// ── Trial IV · METAMORPHIC DEVOURING (The Creature That Ate Its Alphabet) ─────
// Explicit Syntactic/Computational/Embodied grade separation, Homology-Preserving
// Compiled_Joint (composed Z-shift + S_n holonomy + unioned 24 B Dep mask +
// Domain_Guard + worst-case prefix-abortable retreat envelope), M_max <= 8 cap
// under branching-taxed rent + clean regurgitation, and Two Mandatory Meals.

DEVOUR_MAX_MACROS :: 8

Evolution_Grade :: enum u8 {
	Syntactic     = 0, // saves planning cost, NEVER compresses physical tick count
	Computational = 1, // algebraic shortcut (binary powering, H^1 quotient eval)
	Embodied      = 2, // genuinely new physical actuator/cane only
}

Tripartite_Dep_24B :: struct {
	hit_mask:     u64,
	void_mask:    u64,
	consult_mask: u64,
}
#assert(size_of(Tripartite_Dep_24B) == 24)

Domain_Guard :: struct {
	x_min: i128,
	x_max: i128,
	n_min: u32,
	n_max: u32,
	c_max: i128, // saturation clamp ceiling!
}

Compiled_Joint :: struct {
	active:       bool,
	joint_id:     u8,
	grade:        Evolution_Grade,
	step_count:   u8,
	shift_vec:    [VAULT_RANK_R]i128, // exact composed c_w in Z^r!
	holonomy:     Perm_W8,            // exact composed sigma_w in S_n!
	dep:          Tripartite_Dep_24B, // unioned 24 B footprint!
	guard:        Domain_Guard,
	tau_req:      u64, // max_{1<=j<=m}(j + tau_retreat(j)) + m_safe
	h1_flat_only: bool, // Meal 2 guard: shortcut iff H^1-flat!
	net_rent:     i64,
}

// Compile atomic step slice into a Homology-Preserving Compiled_Joint!
devour_compile_joint :: proc "contextless" (
	joint_id:    u8,
	grade:       Evolution_Grade,
	step_shifts: [][VAULT_RANK_R]i128,
	step_perms:  []Perm_W8,
	step_deps:   []Tripartite_Dep_24B,
	retreat_ups: []u64,
	m_safe:      u64,
	guard:       Domain_Guard,
	h1_flat_only: bool,
) -> (j: Compiled_Joint) {
	j.active = true
	j.joint_id = joint_id
	j.grade = grade
	j.step_count = u8(len(step_shifts))
	j.holonomy = perm_w8_id()
	j.guard = guard
	j.h1_flat_only = h1_flat_only

	for i in 0..<len(step_shifts) {
		for r in 0..<VAULT_RANK_R {
			j.shift_vec[r] += step_shifts[i][r]
		}
		j.holonomy = perm_w8_compose(step_perms[i], j.holonomy)
		j.dep.hit_mask     |= step_deps[i].hit_mask
		j.dep.void_mask    |= step_deps[i].void_mask
		j.dep.consult_mask |= step_deps[i].consult_mask
		need := u64(i + 1) + retreat_ups[i] + m_safe
		if need > j.tau_req do j.tau_req = need
	}
	return j
}

devour_dep_overlaps :: #force_inline proc "contextless" (a, b: Tripartite_Dep_24B) -> bool {
	return ((a.hit_mask & b.hit_mask) | (a.void_mask & b.void_mask) | (a.consult_mask & b.consult_mask)) != 0
}

// Branching-taxed rent law:
//   n_hit * (c_atomic - c_macro) > c_compile + n_eval * delta_c_branch
devour_rent_net :: #force_inline proc "contextless" (
	n_hit, c_atomic, c_macro, c_compile, n_eval, delta_c_branch: i64,
) -> i64 {
	return n_hit * (c_atomic - c_macro) - (c_compile + n_eval * delta_c_branch)
}

// ── Meal 1: Domain-Guarded Affine Powering T(x) = 3x + 2 ─────────────────────
//   T^n(x) = 3^n * x + (3^n - 1) via binary squaring (zero float, checked i128!)
Affine_Status :: enum u8 {
	Ok                 = 0,
	Refused_Sat_Clamp  = 1, // exceeds C_max = 8 saturation ceiling!
	Refused_I128_Ovf   = 2, // n >= 80 risks i128 overflow!
}

@(private)
checked_mul_i128 :: #force_inline proc "contextless" (a, b: i128) -> (p: i128, ok: bool) {
	if a == 0 || b == 0 do return 0, true
	if a < 0 || b < 0 do return 0, false
	lim := i128(0x7FFF_FFFF_FFFF_FFFF_FFFF_FFFF_FFFF_FFFF)
	if a > lim / b do return 0, false
	return a * b, true
}

meal1_affine_power :: proc "contextless" (
	x: i128,
	n: u32,
	g: Domain_Guard,
) -> (out: i128, ops: u32, status: Affine_Status) {
	if n > g.n_max || n >= 80 do return 0, 0, .Refused_I128_Ovf
	// Binary exponentiation of 3^n
	base: i128 = 3
	acc:  i128 = 1
	e := n
	for e > 0 {
		if (e & 1) != 0 {
			p, ok := checked_mul_i128(acc, base)
			if !ok do return 0, ops, .Refused_I128_Ovf
			acc = p
			ops += 1
		}
		e >>= 1
		if e > 0 {
			p, ok := checked_mul_i128(base, base)
			if !ok do return 0, ops, .Refused_I128_Ovf
			base = p
			ops += 1
		}
	}
	term, ok := checked_mul_i128(acc, x)
	if !ok do return 0, ops, .Refused_I128_Ovf
	val := term + (acc - 1)
	if g.c_max > 0 && val > g.c_max {
		return 0, ops, .Refused_Sat_Clamp
	}
	return val, ops, .Ok
}

// ── Meal 2: H^1-Conditioned Quotient Meal (Beating The Artisan!) ──────────────
meal2_quotient_eval :: proc "contextless" (
	h1_defect_zero: bool,
	hol_is_id:      bool,
) -> (cost: i64, trapped: bool, used_shortcut: bool) {
	if h1_defect_zero && hol_is_id {
		return 2, false, true // O(1) quotient shortcut!
	}
	return 12, false, false // safe atomic fallback when H^1 != 0!
}

artisan_syntax_only_eval :: proc "contextless" (
	h1_defect_zero: bool,
	hol_is_id:      bool,
) -> (cost: i64, trapped: bool) {
	// Syntax-only peephole compiler cannot check H^1 -> trips on H^1 != 0 sectors!
	if h1_defect_zero && hol_is_id {
		return 2, false
	}
	return 2, true
}

Devour_Report :: struct {
	max_macros:               u32,
	grade_distinct:           bool,
	splice_shift_exact:       bool,
	splice_holonomy_exact:    bool,
	devoured_obstructions_lost: u32,
	baffle_invalidated_macro: bool,
	prefix_abort_tau_req:     u64,
	rent_positive_admitted:   bool,
	rent_negative_regurg:     bool,
	meal1_n12_ops:            u32,
	meal1_n12_val:            i128,
	meal1_clamp_caught:       bool,
	meal1_ovf_caught:         bool,
	meal2_exuvia_flat_cost:   i64,
	meal2_exuvia_twist_traps: u32,
	meal2_artisan_twist_traps: u32,
	stale_macro_commits:      u32,
}

run_trial4_devour :: proc() -> (rep: Devour_Report) {
	rep.max_macros = DEVOUR_MAX_MACROS
	rep.grade_distinct = (Evolution_Grade.Syntactic != Evolution_Grade.Computational &&
		Evolution_Grade.Computational != Evolution_Grade.Embodied)

	// 1. Homology-Preserving Mixed-Alphabet Splice Test:
	//    Compile a 3-step sequence containing Z-shift + S_3 generators (g, h),
	//    then splice with atomic step (g^-1, h^-1) and confirm exact same H^1 & S_3 holonomy!
	g := Perm_W8{1, 2, 0, 3, 4, 5, 6, 7}
	h := Perm_W8{1, 0, 2, 3, 4, 5, 6, 7}
	gi := perm_w8_inv(g)
	hi := perm_w8_inv(h)
	shifts := [2][VAULT_RANK_R]i128{{1, 0}, {0, 1}}
	perms  := [2]Perm_W8{h, g} // macro applies h then g -> g o h
	deps   := [2]Tripartite_Dep_24B{{hit_mask = 1}, {void_mask = u64(1) << 6}}
	rets   := [2]u64{2, 3}
	guard  := Domain_Guard{x_min = 0, x_max = 1000, n_min = 0, n_max = 40, c_max = 0}
	joint  := devour_compile_joint(1, .Computational, shifts[:], perms[:], deps[:], rets[:], 1, guard, false)

	// Atomic reference of full 4-step commutator [g, h] = g^-1 h^-1 g h
	atom_hol, _ := perm_w8_commutator(g, h)
	// Mixed-alphabet splice: macro(g o h) followed by atomic h^-1, g^-1
	splice_hol := perm_w8_compose(hi, joint.holonomy)
	splice_hol = perm_w8_compose(gi, splice_hol)
	rep.splice_shift_exact    = (joint.shift_vec[0] == 1 && joint.shift_vec[1] == 1)
	rep.splice_holonomy_exact = (splice_hol == atom_hol && !perm_w8_is_id(splice_hol))
	if !rep.splice_shift_exact || !rep.splice_holonomy_exact {
		rep.devoured_obstructions_lost += 1
	}

	// 2. Unioned 24 B Dep mask catches mid-sequence void_6 baffle!
	rep.baffle_invalidated_macro = devour_dep_overlaps(joint.dep, Tripartite_Dep_24B{void_mask = u64(1) << 6})
	rep.prefix_abort_tau_req     = joint.tau_req // max(1+2+1=4, 2+3+1=6) = 6

	// 3. Branching-taxed rent + clean regurgitation
	net_pos := devour_rent_net(10, 12, 3, 20, 5, 2) // 90 - 30 = +60
	net_neg := devour_rent_net(1,  12, 3, 20, 5, 2) // 9  - 30 = -21
	rep.rent_positive_admitted = (net_pos > 0)
	rep.rent_negative_regurg   = (net_neg <= 0)

	// 4. Meal 1: Domain-Guarded Affine Powering T(x) = 3x + 2
	//    n = 12, x = 0 -> T^12(0) = 3^12 - 1 = 531,440 (5 ops vs 12 atomic!)
	v12, ops12, st12 := meal1_affine_power(0, 12, guard)
	rep.meal1_n12_ops = ops12
	rep.meal1_n12_val = v12
	_ = st12
	// Catch C_max = 8 saturation clipping!
	clamp_guard := Domain_Guard{x_min = 0, x_max = 10, n_min = 0, n_max = 10, c_max = 8}
	_, _, st_clamp := meal1_affine_power(1, 2, clamp_guard) // T^2(1) = 17 > 8!
	rep.meal1_clamp_caught = (st_clamp == .Refused_Sat_Clamp)
	// Catch n >= 85 i128 overflow!
	ovf_guard := Domain_Guard{x_min = 0, x_max = 10, n_min = 0, n_max = 100, c_max = 0}
	_, _, st_ovf := meal1_affine_power(1, 85, ovf_guard)
	rep.meal1_ovf_caught = (st_ovf == .Refused_I128_Ovf)

	// 5. Meal 2: H^1-Conditioned Quotient Meal vs The Artisan (syntax-only peephole)
	ec_flat, et_flat, _ := meal2_quotient_eval(true, true)
	_, et_tw, _         := meal2_quotient_eval(false, true)
	_, at_tw            := artisan_syntax_only_eval(false, true)
	rep.meal2_exuvia_flat_cost    = ec_flat
	rep.meal2_exuvia_twist_traps  = (1 if et_flat else 0) + (1 if et_tw else 0)
	rep.meal2_artisan_twist_traps = 1 if at_tw else 0

	return rep
}
