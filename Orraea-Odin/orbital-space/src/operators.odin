package orbital_space

import "core:math"

Local_Ortho_Map :: struct {
	dim, rank: u32,
	basis: [64][8]f64,
	local: [8][8]f64,
}

Fiber_Operator :: struct {
	relation: Relation_ID,
	rotor: Quat,
	base_map: Local_Ortho_Map,
	has_base_map: bool,
}

local_ortho_apply :: proc "contextless" (m: Local_Ortho_Map, input: [64]f64) -> (output: [64]f64, status: Lookup_Status) {
	if m.dim == 0 || m.dim > 64 || m.rank > 8 || m.rank > m.dim do return output, .Invalid_State
	for i in 0 ..< m.dim {
		if !is_finite_f64(input[i]) do return output, .Invalid_State
		output[i] = input[i]
	}
	if m.rank == 0 do return output, .Present
	coords: [8]f64
	for k in 0 ..< m.rank {
		for i in 0 ..< m.dim do coords[k] += m.basis[i][k] * input[i]
	}
	delta: [8]f64
	for k in 0 ..< m.rank {
		v := 0.0
		for j in 0 ..< m.rank do v += m.local[k][j] * coords[j]
		delta[k] = v - coords[k]
	}
	for i in 0 ..< m.dim {
		for k in 0 ..< m.rank do output[i] += m.basis[i][k] * delta[k]
	}
	for i in 0 ..< m.dim {
		if !is_finite_f64(output[i]) do return [64]f64{}, .Invalid_State
	}
	return output, .Present
}

@(private = "file")
input_projection :: proc "contextless" (m: Local_Ortho_Map, input: [64]f64, k: int) -> f64 {
	v := 0.0
	for i in 0 ..< m.dim do v += m.basis[i][k] * input[i]
	return v
}

local_ortho_inverse :: proc "contextless" (m: Local_Ortho_Map) -> Local_Ortho_Map {
	out := m
	for i in 0 ..< m.rank {
		for j in 0 ..< m.rank do out.local[i][j] = m.local[j][i]
	}
	return out
}

local_ortho_is_orthonormal :: proc "contextless" (m: Local_Ortho_Map, tol: f64) -> bool {
	if m.dim == 0 || m.dim > 64 || m.rank > 8 || m.rank > m.dim || tol < 0 do return false
	for a in 0 ..< m.rank {
		for b in 0 ..< m.rank {
			v := 0.0
			for i in 0 ..< m.dim do v += m.basis[i][a] * m.basis[i][b]
			want := a == b ? 1.0 : 0.0
			if math.abs(v-want) > tol do return false
			v = 0
			for j in 0 ..< m.rank do v += m.local[j][a] * m.local[j][b]
			if math.abs(v-want) > tol do return false
		}
	}
	return true
}

apply_fiber_operator :: proc "contextless" (anchor: Hopf_Anchor, z: Quat, op: Fiber_Operator) -> (next_anchor: Hopf_Anchor, next_z: Quat, status: Lookup_Status) {
	if anchor.dim == 0 || anchor.dim > 64 || !quat_valid_ball(z) do return anchor, quat_zero, .Invalid_State
	rotor, st := quat_unit(op.rotor)
	if st != .Present do return anchor, quat_zero, st
	next_anchor = anchor
	if op.has_base_map {
		mapped, mst := local_ortho_apply(op.base_map, anchor.base)
		if mst != .Present do return anchor, quat_zero, mst
		next_anchor.base = mapped
	}
	seed := z
	if quat_norm_sq(z) == 0 do seed = quat_one
	next_z = quat_mul(rotor, seed)
	return next_anchor, next_z, .Present
}

fiber_operator_inverse :: proc "contextless" (op: Fiber_Operator) -> (inverse: Fiber_Operator, status: Lookup_Status) {
	r, st := quat_unit(op.rotor)
	if st != .Present do return inverse, st
	inverse = op
	inverse.rotor = quat_conj(r)
	if op.has_base_map do inverse.base_map = local_ortho_inverse(op.base_map)
	return inverse, .Present
}

compose_operators :: proc "contextless" (after, before: Fiber_Operator) -> (combined: Fiber_Operator, status: Lookup_Status) {
	a, sa := quat_unit(after.rotor)
	b, sb := quat_unit(before.rotor)
	if sa != .Present || sb != .Present do return combined, .Invalid_State
	combined.relation = after.relation
	combined.rotor = quat_mul(a, b)
	combined.has_base_map = after.has_base_map || before.has_base_map
	if !combined.has_base_map do return combined, .Present
	// A compact low-rank composition is exact only for a shared registered basis.
	if after.has_base_map && before.has_base_map {
		m, n := after.base_map, before.base_map
		if m.dim != n.dim || m.rank != n.rank do return Fiber_Operator{}, .Incompatible_Bundle
		for i in 0 ..< m.dim { for k in 0 ..< m.rank {
			if m.basis[i][k] != n.basis[i][k] do return Fiber_Operator{}, .Incompatible_Bundle
		} }
		combined.base_map = m
		for i in 0 ..< m.rank { for j in 0 ..< m.rank {
			v := 0.0
			for k in 0 ..< m.rank do v += m.local[i][k] * n.local[k][j]
			combined.base_map.local[i][j] = v
		} }
	} else if after.has_base_map {
		combined.base_map = after.base_map
	} else { combined.base_map = before.base_map }
	return combined, .Present
}

