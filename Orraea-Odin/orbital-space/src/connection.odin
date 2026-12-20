package orbital_space

import "core:math"

Recruitment_Hit :: struct {
	node: Node_ID,
	fiber_index: u32,
	score: f64,
	hops: u32,
	transported: Quat,
	support_mass: f64,
}
Recruit_State :: struct { node: Node_ID, carried: Quat, hops: u32, support: f64 }
MAX_RECRUIT_STATES :: 4096

bundle_init :: proc(b: ^Orbital_Bundle, id: Bundle_ID, stamp: Three_Cursor_Stamp) {
	b^ = Orbital_Bundle{id=id, stamp=stamp}
}

transport_along_path :: proc "contextless" (bundle: ^Orbital_Bundle, start: Node_ID, path_edges: []u32, z_start: Quat) -> Transport_Result {
	if bundle == nil || !quat_valid_ball(z_start) || u64(start) >= u64(len(bundle.anchors)) do return Transport_Result{quat_zero, {}, .Absent}
	current := start
	z := z_start
	env: Error_Envelope
	for edge_index in path_edges {
		if u64(edge_index) >= u64(len(bundle.edges)) do return Transport_Result{quat_zero, env, .Absent}
		e := bundle.edges[edge_index]
		if e.src != current do return Transport_Result{quat_zero, env, .Invalid_State}
		r, st := checked_unit_rotor(e.rotor)
		if st != .Present do return Transport_Result{quat_zero, env, st}
		z = quat_mul(r, z)
		drift := math_abs(quat_norm(z)-quat_norm(z_start))
		if drift > env.norm_drift_max do env.norm_drift_max = drift
		env.accumulated_bound += 8.0e-16
		current = e.dst
	}
	if !quat_valid_ball(z) do return Transport_Result{quat_zero, env, .Invalid_State}
	return Transport_Result{z, env, .Present}
}

checked_unit_rotor :: proc "contextless" (q: Quat) -> (rotor: Quat, status: Lookup_Status) {
	if !quat_is_finite(q) do return quat_zero, .Invalid_State
	n2 := quat_norm_sq(q)
	if !is_finite_f64(n2) || math_abs(n2-1) > 1.0e-10 do return quat_zero, .Invalid_State
	return quat_scale(q, 1.0/math.sqrt(n2)), .Present
}

// Local gauge g_n uses U'_(u->v)=g_v U g_u^-1 and z'_n=g_n z_n.
// Only gauge_rev advances: this operation changes coordinates, not graph evidence.
apply_local_gauge :: proc(bundle: ^Orbital_Bundle, node: Node_ID, gauge: Quat) -> Lookup_Status {
	if bundle == nil || u64(node) >= u64(len(bundle.anchors)) do return .Absent
	g, st := checked_unit_rotor(gauge)
	if st != .Present do return st
	entity := bundle.anchors[node].entity
	for i in 0 ..< len(bundle.fibers) {
		if bundle.fibers[i].entity == entity {
			bundle.fibers[i].z = quat_mul(g, bundle.fibers[i].z)
		}
	}
	for i in 0 ..< len(bundle.edges) {
		e := &bundle.edges[i]
		left := quat_one
		right := quat_one
		if e.dst == node do left = g
		if e.src == node do right = quat_conj(g)
		e.rotor = quat_mul(quat_mul(left, e.rotor), right)
	}
	bundle.stamp.gauge_rev += 1
	return .Present
}

sheaf_energy :: proc "contextless" (edge: Sheaf_Edge, zu, zv: Quat) -> (energy: f64, status: Lookup_Status) {
	if edge.dim == 0 || edge.dim > 4 || !quat_valid_ball(zu) || !quat_valid_ball(zv) do return 0, .Invalid_State
	u := [4]f64{zu.w, zu.x, zu.y, zu.u}
	v := [4]f64{zv.w, zv.x, zv.y, zv.u}
	for row in 0 ..< edge.dim {
		a, b := 0.0, 0.0
		for col in 0 ..< 4 { a += edge.a[row][col]*u[col]; b += edge.b[row][col]*v[col] }
		d := a-b
		energy += d*d
	}
	if !is_finite_f64(energy) do return 0, .Invalid_State
	return energy, .Present
}

recruit_transported_facets :: proc "contextless" (bundle: ^Orbital_Bundle, seed: Node_ID, z_query: Quat, max_hops: u32, top: []Recruitment_Hit) -> (count: int, status: Lookup_Status) {
	if bundle == nil || u64(seed) >= u64(len(bundle.anchors)) || !quat_valid_ball(z_query) do return 0, .Invalid_State
	if max_hops > 3 || len(top) == 0 do return 0, .Invalid_State
	queue: [MAX_RECRUIT_STATES]Recruit_State
	queue[0] = Recruit_State{seed, z_query, 0, 1}
	queued, cursor := 1, 0
	for cursor < queued {
		state := queue[cursor]
		cursor += 1
		if state.hops > 0 {
			for fi in 0 ..< len(bundle.fibers) {
				f := bundle.fibers[fi]
				if f.entity != bundle.anchors[state.node].entity do continue
				sc := fiber_score(state.carried, f.z)
				if sc.status != .Present do continue
				candidate := Recruitment_Hit{
					node=state.node,
					fiber_index=u32(fi),
					score=sc.score*state.support,
					hops=state.hops,
					transported=state.carried,
					support_mass=state.support,
				}
				insert_recruitment_hit(top, &count, candidate)
			}
		}
		if state.hops >= max_hops do continue
		for ei in 0 ..< len(bundle.edges) {
			e := bundle.edges[ei]
			if e.src != state.node do continue
			if u64(e.dst) >= u64(len(bundle.anchors)) do return count, .Invalid_State
			if queued >= MAX_RECRUIT_STATES do return count, .Invalid_State
			r, rst := checked_unit_rotor(e.rotor)
			if rst != .Present do return count, rst
			queue[queued] = Recruit_State{e.dst, quat_mul(r, state.carried), state.hops+1, state.support*e.strength}
			queued += 1
		}
	}
	return count, .Present
}

@(private = "file")
insert_recruitment_hit :: proc "contextless" (top: []Recruitment_Hit, count: ^int, hit: Recruitment_Hit) {
	pos := count^
	if pos == len(top) && hit.score <= top[pos-1].score do return
	if pos == len(top) { pos -= 1 } else { count^ += 1 }
	for pos > 0 && top[pos-1].score < hit.score {
		top[pos] = top[pos-1]
		pos -= 1
	}
	top[pos] = hit
}

math_abs :: #force_inline proc "contextless" (x: f64) -> f64 { return x < 0 ? -x : x }

