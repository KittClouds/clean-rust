package mnemosyne_bc01

import "core:math"

MAX_CURV_DIM  :: 64
MAX_CURV_RANK :: 16
MAX_CURV_ITEMS :: 4096
CURV_EPSILON :: 2.220446049250313e-16

Curv_Error :: enum u8 {
	None,
	Invalid_Dimension,
	Invalid_Rank,
	Invalid_Input,
	Not_SPD,
	No_Item_Capacity,
	Unknown_Item,
	Already_Retracted,
	Numeric_Failure,
}

Curv_Query_Status :: enum u8 {
	Bounded,
	Reconstitute_From_H,
	Invalid_Model,
}

Curv_Event :: struct {
	seq:    u64,
	active: bool,
	weight: f64,
	x:      [MAX_CURV_DIM]f64,
	y:      f64,
}

Curvature_Fiber :: struct {
	dim:                 u32,
	rank:                u32,
	item_count:          u32,
	item_capacity:       u32,
	refactor_after:      f64,
	lambda_floor:        f64,
	mu:                  f64,
	residual_frob_bound: f64,
	eta_total:           f64,
	eigenvalues:         [MAX_CURV_RANK]f64,
	eigenvectors:        [MAX_CURV_DIM][MAX_CURV_RANK]f64,
	a:                   [MAX_CURV_DIM][MAX_CURV_DIM]f64,
	b:                   [MAX_CURV_DIM]f64,
	events:              []Curv_Event,
}

Curv_Gain_Result :: struct {
	status:        Curv_Query_Status,
	bound:         f64,
	eta:           f64,
	projected_tail:f64,
	quadratic:     f64,
	vector:        [MAX_CURV_DIM]f64,
}

curv_init :: proc(model: ^Curvature_Fiber, dim, rank, item_capacity: int, allocator := context.allocator) -> Curv_Error {
	if model == nil || dim < 2 || dim > MAX_CURV_DIM do return .Invalid_Dimension
	if rank < 0 || rank > MAX_CURV_RANK || rank >= dim do return .Invalid_Rank
	if item_capacity < 1 || item_capacity > MAX_CURV_ITEMS do return .No_Item_Capacity
	model^ = {}
	model.dim = u32(dim)
	model.rank = u32(rank)
	model.item_capacity = u32(item_capacity)
	model.refactor_after = 0.75
	model.lambda_floor = 1e-12
	model.mu = 1.0
	model.events = make([]Curv_Event, item_capacity, allocator)
	for i in 0..<dim do model.a[i][i] = 1.0
	return .None
}

curv_destroy :: proc(model: ^Curvature_Fiber, allocator := context.allocator) {
	if model == nil do return
	if len(model.events) > 0 do delete(model.events, allocator)
	model^ = {}
}

curv_reset :: proc(model: ^Curvature_Fiber) -> Curv_Error {
	if model == nil || model.dim < 2 || model.dim > MAX_CURV_DIM || len(model.events) != int(model.item_capacity) do return .Invalid_Dimension
	d, r := int(model.dim), int(model.rank)
	for i in 0..<d {
		model.b[i] = 0
		for j in 0..<d do model.a[i][j] = 0
		model.a[i][i] = 1
	}
	for i in 0..<int(model.item_count) do model.events[i] = {}
	for i in 0..<r {
		model.eigenvalues[i] = 0
		for row in 0..<d do model.eigenvectors[row][i] = 0
	}
	model.item_count=0
	model.mu=1
	model.residual_frob_bound=0
	model.eta_total=0
	return .None
}

@(private)
curv_vector_norm2 :: proc(x: []f64) -> f64 {
	s: f64 = 0
	for v in x do s += v*v
	return s
}

// Deterministic cyclic Jacobi eigensolver. Sorting ties retain the lower source index.
curv_refactor :: proc(model: ^Curvature_Fiber) -> Curv_Error {
	if model == nil || model.dim < 2 || model.dim > MAX_CURV_DIM do return .Invalid_Dimension
	d := int(model.dim)
	work: [MAX_CURV_DIM][MAX_CURV_DIM]f64
	vectors: [MAX_CURV_DIM][MAX_CURV_DIM]f64
	scale: f64 = 0
	for i in 0..<d {
		vectors[i][i] = 1
		for j in 0..<d {
			if math.is_nan(model.a[i][j]) || math.is_inf(model.a[i][j]) do return .Invalid_Input
			if math.abs(model.a[i][j]-model.a[j][i]) > 1e-10*max(1.0, math.abs(model.a[i][j])) do return .Invalid_Input
			work[i][j] = (model.a[i][j]+model.a[j][i])*0.5
			scale = max(scale, math.abs(work[i][j]))
		}
	}
	if scale == 0 do return .Not_SPD
	for sweep in 0..<80 {
		max_off: f64 = 0
		for p in 0..<d {
			for q in p+1..<d {
				apq := work[p][q]
				max_off = max(max_off, math.abs(apq))
				if math.abs(apq) <= 1e-15*scale do continue
				app, aqq := work[p][p], work[q][q]
				tau := (aqq-app)/(2.0*apq)
			t := 1.0
				if tau < 0 do t = -1.0
			t = t/(math.abs(tau)+math.sqrt(1.0+tau*tau))
				c := 1.0/math.sqrt(1.0+t*t)
			s := t*c
				for k in 0..<d {
					if k == p || k == q do continue
					akp, akq := work[k][p], work[k][q]
					work[k][p] = c*akp-s*akq
					work[p][k] = work[k][p]
					work[k][q] = s*akp+c*akq
					work[q][k] = work[k][q]
				}
				work[p][p] = app-t*apq
				work[q][q] = aqq+t*apq
				work[p][q], work[q][p] = 0, 0
				for k in 0..<d {
					vkp, vkq := vectors[k][p], vectors[k][q]
					vectors[k][p] = c*vkp-s*vkq
					vectors[k][q] = s*vkp+c*vkq
				}
			}
		}
		if max_off <= 1e-14*scale do break
		if sweep == 79 do return .Numeric_Failure
	}
	// Stable descending eigenvalue selection.
	order: [MAX_CURV_DIM]int
	for i in 0..<d do order[i] = i
	for i in 0..<d {
		best := i
		for j in i+1..<d {
			if work[order[j]][order[j]] > work[order[best]][order[best]] do best = j
		}
		order[i], order[best] = order[best], order[i]
	}
	min_eigen := work[order[d-1]][order[d-1]]
	if math.is_nan(min_eigen) || math.is_inf(min_eigen) || min_eigen <= model.lambda_floor do return .Not_SPD
	r := int(model.rank)
	mu := (work[order[r]][order[r]]+min_eigen)*0.5
	if math.is_nan(mu) || math.is_inf(mu) || mu <= model.lambda_floor do return .Not_SPD
	model.mu = mu
	for c in 0..<r {
		idx := order[c]
		model.eigenvalues[c] = work[idx][idx]
		for row in 0..<d do model.eigenvectors[row][c] = vectors[row][idx]
	}
	// Explicit residual plus a conservative floating-point accumulation envelope.
	res_sq: f64 = 0
	for i in 0..<d {
		for j in 0..<d {
			mij := 0.0
			if i == j do mij = mu
			for c in 0..<r {
				mij += (model.eigenvalues[c]-mu)*model.eigenvectors[i][c]*model.eigenvectors[j][c]
			}
			delta := model.a[i][j]-mij
			res_sq += delta*delta
		}
	}
	residual := math.sqrt(res_sq)
	model.residual_frob_bound = residual+256.0*CURV_EPSILON*f64(d)*max(1.0, scale)
	model.eta_total = model.residual_frob_bound/model.mu
	if math.is_nan(model.eta_total) || math.is_inf(model.eta_total) do return .Numeric_Failure
	return .None
}

curv_add :: proc(model: ^Curvature_Fiber, seq: u64, x: []f64, y: f64) -> Curv_Error {
	if model == nil || len(x) != int(model.dim) || math.is_nan(y) || math.is_inf(y) do return .Invalid_Input
	if model.item_count >= model.item_capacity do return .No_Item_Capacity
	for value in x do if math.is_nan(value) || math.is_inf(value) do return .Invalid_Input
	for i in 0..<int(model.dim) {
		model.b[i] += x[i]*y
		for j in 0..<int(model.dim) do model.a[i][j] += x[i]*x[j]
	}
	event := &model.events[model.item_count]
	event.seq, event.active, event.weight, event.y = seq, true, 1.0, y
	for i in 0..<int(model.dim) do event.x[i] = x[i]
	model.item_count += 1
	if model.mu > 0 {
		model.residual_frob_bound += curv_vector_norm2(x)
		model.eta_total = model.residual_frob_bound/model.mu
	}
	if model.eta_total >= model.refactor_after do return curv_refactor(model)
	return .None
}

curv_retract :: proc(model: ^Curvature_Fiber, seq: u64) -> Curv_Error {
	if model == nil do return .Invalid_Input
	for i in 0..<int(model.item_count) {
		event := &model.events[i]
		if event.seq != seq do continue
		if !event.active do return .Already_Retracted
		for row in 0..<int(model.dim) {
			model.b[row] -= event.weight*event.x[row]*event.y
			for col in 0..<int(model.dim) do model.a[row][col] -= event.weight*event.x[row]*event.x[col]
		}
		event.active = false
		model.residual_frob_bound += event.weight*curv_vector_norm2(event.x[:])
		model.eta_total = model.residual_frob_bound/max(model.mu, model.lambda_floor)
		if model.eta_total >= model.refactor_after do return curv_refactor(model)
		return .None
	}
	return .Unknown_Item
}

curv_decay :: proc(model: ^Curvature_Fiber, gamma: f64) -> Curv_Error {
	if model == nil || math.is_nan(gamma) || math.is_inf(gamma) || gamma < 0 || gamma > 1 do return .Invalid_Input
	for i in 0..<int(model.dim) {
		model.b[i] *= gamma
		for j in 0..<int(model.dim) do model.a[i][j] *= gamma
	}
	for i in 0..<int(model.item_count) do model.events[i].weight *= gamma
	model.mu *= gamma
	model.residual_frob_bound *= gamma
	model.eta_total = model.residual_frob_bound/max(model.mu, model.lambda_floor)
	if model.mu <= model.lambda_floor do return .Not_SPD
	return .None
}

curv_gain_bound :: proc(model: ^Curvature_Fiber, x: []f64, tolerance: f64, ood_tail_ratio := 0.75) -> Curv_Gain_Result {
	result := Curv_Gain_Result{status=.Invalid_Model}
	if model == nil || len(x) != int(model.dim) || model.mu <= 0 || tolerance < 0 do return result
	d, r := int(model.dim), int(model.rank)
	for v in x do if math.is_nan(v) || math.is_inf(v) { return result }
	proj: [MAX_CURV_RANK]f64
	for c in 0..<r {
		for i in 0..<d do proj[c] += model.eigenvectors[i][c]*x[i]
	}
	m_inv_x: [MAX_CURV_DIM]f64
	for i in 0..<d do m_inv_x[i] = x[i]/model.mu
	for c in 0..<r {
		delta := (1.0/model.eigenvalues[c])-(1.0/model.mu)
		for i in 0..<d do m_inv_x[i] += model.eigenvectors[i][c]*delta*proj[c]
	}
	z2: f64 = 0
	for i in 0..<d do z2 += x[i]*m_inv_x[i]
	if z2 < 0 || math.is_nan(z2) || math.is_inf(z2) do return result
	perp2 := curv_vector_norm2(x)
	for c in 0..<r do perp2 -= proj[c]*proj[c]
	perp2 = max(0.0, perp2)
	result.quadratic, result.eta = z2, model.eta_total
	result.projected_tail = perp2/max(curv_vector_norm2(x), 1e-300)
	if model.eta_total >= 1.0 || result.projected_tail >= ood_tail_ratio {
		result.status = .Reconstitute_From_H
		result.bound = max(f64)
		return result
	}
	eta := model.eta_total
	c := eta/(1.0-eta)
	m_inv_half := 1.0/math.sqrt(model.mu)
	delta_px := m_inv_half*c*math.sqrt(z2)
	quad_b := c*z2
	denom_lower := 1.0+z2/(1.0+eta)
	khat_norm2: f64 = 0
	for i in 0..<d {
		result.vector[i] = m_inv_x[i]/(1.0+z2)
		khat_norm2 += result.vector[i]*result.vector[i]
	}
	result.bound = (delta_px+math.sqrt(khat_norm2)*quad_b)/denom_lower
	if math.is_nan(result.bound) || math.is_inf(result.bound) || result.bound > tolerance {
		result.status = .Reconstitute_From_H
	} else {
		result.status = .Bounded
	}
	return result
}

@(private)
curv_exact_solve :: proc(mat_ptr: ^[MAX_CURV_DIM][MAX_CURV_DIM]f64, dim: int, x: []f64, out: ^[MAX_CURV_DIM]f64) -> bool {
	a := mat_ptr^
	for col in 0..<dim {
		pivot := col
		for row in col+1..<dim { if math.abs(a[row][col]) > math.abs(a[pivot][col]) do pivot = row }
		if math.abs(a[pivot][col]) < 1e-14 do return false
		for j in col..<dim do a[col][j], a[pivot][j] = a[pivot][j], a[col][j]
		x[col], x[pivot] = x[pivot], x[col]
		divisor := a[col][col]
		for j in col..<dim do a[col][j] /= divisor
		x[col] /= divisor
		for row in 0..<dim {
			if row == col do continue
			factor := a[row][col]
			for j in col..<dim do a[row][j] -= factor*a[col][j]
			x[row] -= factor*x[col]
		}
	}
	for i in 0..<dim do out[i] = x[i]
	return true
}
