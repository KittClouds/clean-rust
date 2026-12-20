package orbital_space

import "core:math"

loop_holonomy :: proc "contextless" (bundle: ^Orbital_Bundle, start: Node_ID, cycle_edges: []u32) -> Holonomy_Result {
	bad := Holonomy_Result{status=.Invalid_Cycle, lookup=.Invalid_State}
	if bundle == nil || len(cycle_edges) == 0 || u64(start) >= u64(len(bundle.anchors)) do return bad
	current := start
	h := quat_one
	for ix in cycle_edges {
		if u64(ix) >= u64(len(bundle.edges)) do return bad
		e := bundle.edges[ix]
		if e.src != current || u64(e.dst) >= u64(len(bundle.anchors)) do return bad
		r, st := checked_unit_rotor(e.rotor)
		if st != .Present do return bad
		h = quat_mul(r, h)
		current = e.dst
	}
	if current != start do return bad
	hunit, st := quat_unit(h)
	if st != .Present do return bad
	twist := 2*math.acos(clamp_f64(hunit.w, -1, 1))
	return Holonomy_Result{hunit, twist, .Valid_Tension, .Present, u32(len(cycle_edges)), 0, bundle.stamp}
}

holonomy_check_graph :: proc "contextless" (bundle: ^Orbital_Bundle, start: Node_ID, cycle_edges: []u32, parent: []u32) -> (result: Holonomy_Result, beta1: int) {
	if bundle == nil do return Holonomy_Result{lookup=.Invalid_State, status=.Invalid_Cycle}, -1
	beta1 = graph_cycle_rank(bundle, parent)
	if beta1 < 0 do return Holonomy_Result{lookup=.Invalid_State, status=.Invalid_Cycle}, beta1
	if beta1 == 0 {
		return Holonomy_Result{h=quat_one, status=.Tree_No_Holonomy_Authority, lookup=.Present, stamp=bundle.stamp}, beta1
	}
	return loop_holonomy(bundle, start, cycle_edges), beta1
}

holonomy_tension_signal :: proc "contextless" (result: Holonomy_Result, commutator: f64) -> Holonomy_Tension_Signal {
	return Holonomy_Tension_Signal{result.cycle_len, result.twist_rad, commutator, result.status, result.stamp}
}

gauge_invariant_commutator :: proc "contextless" (h1, h2: Quat) -> (score: f64, status: Lookup_Status) {
	a, sa := checked_unit_rotor(h1)
	b, sb := checked_unit_rotor(h2)
	if sa != .Present || sb != .Present do return 0, .Invalid_State
	c := quat_mul(quat_mul(quat_mul(a, b), quat_conj(a)), quat_conj(b))
	return clamp_f64(c.w, -1, 1), .Present
}

complex_inner_spinor :: proc "contextless" (a, b: Quat) -> (value: Complex, status: Lookup_Status) {
	// Quat stores a two-component C^2 spinor ((w+ix),(y+iu)). This Hilbert
	// product has nontrivial Bargmann phase; scalar C^1 states would telescope to real.
	if !quat_valid_ball(a) || !quat_valid_ball(b) do return Complex{}, .Invalid_State
	return Complex{
		a.w*b.w+a.x*b.x+a.y*b.y+a.u*b.u,
		a.w*b.x-a.x*b.w+a.y*b.u-a.u*b.y,
	}, .Present
}

bargmann_cycle_u1 :: proc "contextless" (states: []Quat) -> (value: Complex, status: Lookup_Status) {
	if len(states) < 3 do return Complex{}, .Invalid_State
	value = Complex{1, 0}
	for i in 0 ..< len(states) {
		next := (i+1)%len(states)
		d, st := complex_inner_spinor(states[i], states[next])
		if st != .Present do return Complex{}, st
		value = Complex{value.re*d.re-value.im*d.im, value.re*d.im+value.im*d.re}
	}
	return value, .Present
}

graph_cycle_rank :: proc "contextless" (bundle: ^Orbital_Bundle, parent: []u32) -> int {
	if bundle == nil do return -1
	n := len(bundle.anchors)
	if len(parent) < n do return -1
	for i in 0 ..< n do parent[i] = u32(i)
	components, unique_edges := n, 0
	for edge_i in 0 ..< len(bundle.edges) {
		e := bundle.edges[edge_i]
		u, v := int(e.src), int(e.dst)
		if u >= n || v >= n do return -1
		duplicate := false
		for prior_i in 0 ..< edge_i {
			prior := bundle.edges[prior_i]
			if (prior.src == e.src && prior.dst == e.dst) || (prior.src == e.dst && prior.dst == e.src) { duplicate = true; break }
		}
		if duplicate do continue
		unique_edges += 1
		ru, rv := dsu_find(parent[:n], u32(u)), dsu_find(parent[:n], u32(v))
		if ru != rv { parent[ru] = rv; components -= 1 }
	}
	return unique_edges - n + components
}

@(private = "file")
dsu_find :: proc "contextless" (parent: []u32, node: u32) -> u32 {
	r := node
	for parent[r] != r do r = parent[r]
	cur := node
	for parent[cur] != cur { next := parent[cur]; parent[cur] = r; cur = next }
	return r
}

clamp_f64 :: #force_inline proc "contextless" (x, lo, hi: f64) -> f64 {
	return x < lo ? lo : (x > hi ? hi : x)
}

