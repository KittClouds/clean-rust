package chiasma_core

FARKAS_MAX_CONSTRAINTS :: 32
FARKAS_MAX_DIMENSIONS :: 4

Farkas_Kind :: enum u8 {
	Empty,
	Support,
}

Farkas_Error :: enum u8 {
	None,
	Bad_Shape,
	Negative_Multiplier,
	Not_Empty,
	Support_Mismatch,
	Bound_Too_Low,
}

Linear_Polytope :: struct {
	dimension:   u8,
	constraints: u8,
	a:           [FARKAS_MAX_CONSTRAINTS][FARKAS_MAX_DIMENSIONS]i64,
	b:           [FARKAS_MAX_CONSTRAINTS]i64,
}

Farkas_Cert :: struct {
	kind:        Farkas_Kind,
	constraint_count: u8,
	dimension:   u8,
	multipliers: [FARKAS_MAX_CONSTRAINTS]i64,
	objective:   [FARKAS_MAX_DIMENSIONS]i64,
	bound:       i64,
}

farkas_verify :: proc "contextless" (poly: Linear_Polytope, cert: Farkas_Cert) -> Farkas_Error {
	dim := int(poly.dimension)
	count := int(poly.constraints)
	if dim <= 0 || dim > FARKAS_MAX_DIMENSIONS || count <= 0 || count > FARKAS_MAX_CONSTRAINTS ||
	   int(cert.dimension) != dim || int(cert.constraint_count) != count {
		return .Bad_Shape
	}
	for i := 0; i < count; i += 1 {
		if cert.multipliers[i] < 0 {
			return .Negative_Multiplier
		}
	}
	acc: [FARKAS_MAX_DIMENSIONS]i64
	rhs := i64(0)
	for i := 0; i < count; i += 1 {
		lambda := cert.multipliers[i]
		if lambda == 0 {
			continue
		}
		rhs += lambda * poly.b[i]
		for j := 0; j < dim; j += 1 {
			acc[j] += lambda * poly.a[i][j]
		}
	}
	if cert.kind == .Empty {
		for j := 0; j < dim; j += 1 {
			if acc[j] != 0 {
				return .Not_Empty
			}
		}
		if rhs >= 0 {
			return .Not_Empty
		}
		return .None
	}
	for j := 0; j < dim; j += 1 {
		if acc[j] != cert.objective[j] {
			return .Support_Mismatch
		}
	}
	if rhs > cert.bound {
		return .Bound_Too_Low
	}
	return .None
}

box_polytope :: proc "contextless" (lo, hi: [FARKAS_MAX_DIMENSIONS]i64, dimension: int) -> Linear_Polytope {
	poly := Linear_Polytope{dimension = u8(dimension), constraints = u8(2*dimension)}
	for j := 0; j < dimension; j += 1 {
		poly.a[2*j][j] = 1
		poly.b[2*j] = hi[j]
		poly.a[2*j+1][j] = -1
		poly.b[2*j+1] = -lo[j]
	}
	return poly
}

box_support_certificate :: proc "contextless" (poly: Linear_Polytope, objective: [FARKAS_MAX_DIMENSIONS]i64) -> Farkas_Cert {
	dim := int(poly.dimension)
	cert := Farkas_Cert{kind = .Support, dimension = poly.dimension, constraint_count = poly.constraints, objective = objective}
	for j := 0; j < dim; j += 1 {
		c := objective[j]
		if c >= 0 {
			cert.multipliers[2*j] = c
		} else {
			cert.multipliers[2*j+1] = -c
		}
	}
	for i := 0; i < int(poly.constraints); i += 1 {
		cert.bound += cert.multipliers[i] * poly.b[i]
	}
	return cert
}

// Adds the query cube -1 <= x_j <= 1 to a component box; the returned dual proves
// the intersection empty when the component lies wholly outside the cube on axis zero.
box_cube_empty_certificate :: proc "contextless" (lo, hi: [FARKAS_MAX_DIMENSIONS]i64, dimension: int) -> (Linear_Polytope, Farkas_Cert) {
	component := box_polytope(lo, hi, dimension)
	poly := Linear_Polytope{dimension = u8(dimension), constraints = u8(4*dimension)}
	for j := 0; j < dimension; j += 1 {
		poly.a[2*j][j] = 1
		poly.b[2*j] = hi[j]
		poly.a[2*j+1][j] = -1
		poly.b[2*j+1] = -lo[j]
		poly.a[2*dimension + 2*j][j] = 1
		poly.b[2*dimension + 2*j] = 1
		poly.a[2*dimension + 2*j + 1][j] = -1
		poly.b[2*dimension + 2*j + 1] = 1
	}
	cert := Farkas_Cert{kind = .Empty, dimension = u8(dimension), constraint_count = u8(4*dimension)}
	if lo[0] > 1 {
		// -x_0 <= -lo_0, x_0 <= 1 => 0 <= 1-lo_0 < 0.
		cert.multipliers[1] = 1
		cert.multipliers[2*dimension] = 1
	} else {
		// x_0 <= hi_0, -x_0 <= 1 => 0 <= hi_0+1 < 0.
		cert.multipliers[0] = 1
		cert.multipliers[2*dimension+1] = 1
	}
	_ = component
	return poly, cert
}

