package looking_glass_db

import "core:math"
import "core:mem"
import bq "../../bionic-quant/src"

SEMANTIC_DIM :: 768
RESIDUAL_RANK :: 32
ATLAS_MAX_CELLS :: 64
ATLAS_TOP_K :: 10
ATLAS_EPS :: 1.0e-5

Precision_Gear :: enum u8 {
	Exact_Certified,
	Fast_Empirical,
}

Semantic_Bridge_Status :: enum u8 {
	Ok,
	Invalid_Input,
	Allocation_Failure,
	Quantization_Failure,
	Snapshot_Failure,
	Capacity,
}

Residual_Atlas_Cell :: struct {
	z_min:             [RESIDUAL_RANK]f64,
	z_max:             [RESIDUAL_RANK]f64,
	max_residual_norm: f64,
	cap_center:        [SEMANTIC_DIM]f64,
	cap_radius:        f64,
	structural_group:  u32,
	member_start:      u32,
	count:             u32,
	ready:             bool,
}

Bridge_Envelope_Snapshot :: struct {
	cell_id:      u32,
	causal_clock: u64,
	prior:        Residual_Atlas_Cell,
}

Semantic_Cow_Bridge :: struct {
	directory:        ^bq.Cow_Directory,
	allocator:        mem.Allocator,
	row_count:        u32,
	cow_generation:   u64,
	entity_ids:       []u64,
	structural_group: []u32,
	row_ids:          []u32,
	q8_codes:         []i8,
	q8_scales:        []f32,
	row_residual_norm: []f64,
	mean:             []f64,
	basis:            []f64,
	coordinates:      []f64,
	row_residuals:    []f64,
	cell_of:          []u32,
	cells:            []Residual_Atlas_Cell,
	cell_members:     []u32,
	cell_count:       u32,
	envelope_log:     [dynamic]Bridge_Envelope_Snapshot,
}

Bridge_Search_Workspace :: struct {
	query:       [SEMANTIC_DIM]f64,
	query_u:     [RESIDUAL_RANK]f64,
	cell_bounds: [ATLAS_MAX_CELLS]f64,
	cell_used:   [ATLAS_MAX_CELLS]bool,
	top_ids:     [ATLAS_TOP_K]u64,
	top_scores:  [ATLAS_TOP_K]f64,
	top_count:   int,
}

Bridge_Search_Result :: struct {
	ids:               [ATLAS_TOP_K]u64,
	scores:            [ATLAS_TOP_K]f64,
	count:             int,
	groups_skipped:    u32,
	items_skipped:     u32,
	items_considered:  u32,
	exact_refinements: u32,
	certified:         bool,
	status:            Semantic_Bridge_Status,
}

// Builds a 768D semantic store backed by the real bionic-quant CoW directory.
// bionic-quant's public 768D row codec is its Hadamard 4-bit codec; the Q8 lane
// here is a scalar int8 sidecar with an explicit reconstruction residual bound.
semantic_cow_bridge_build :: proc(
	bridge: ^Semantic_Cow_Bridge,
	vectors: []f32,
	entity_ids: []u64,
	structural_groups: []u32,
	requested_cells: int,
	allocator := context.allocator,
) -> Semantic_Bridge_Status {
	n := len(entity_ids)
	if bridge == nil || n == 0 || len(vectors) != n*SEMANTIC_DIM || len(structural_groups) != n ||
		requested_cells < 1 || requested_cells > ATLAS_MAX_CELLS {
		return .Invalid_Input
	}
	bridge^ = {}
	bridge.allocator = allocator
	bridge.row_count = u32(n)
	bridge.cell_count = u32(min(requested_cells, n))
	bridge.entity_ids = make([]u64, n, allocator)
	bridge.structural_group = make([]u32, n, allocator)
	bridge.row_ids = make([]u32, n, allocator)
	bridge.q8_codes = make([]i8, n*SEMANTIC_DIM, allocator)
	bridge.q8_scales = make([]f32, n, allocator)
	bridge.row_residual_norm = make([]f64, n, allocator)
	bridge.mean = make([]f64, SEMANTIC_DIM, allocator)
	bridge.basis = make([]f64, RESIDUAL_RANK*SEMANTIC_DIM, allocator)
	bridge.coordinates = make([]f64, n*RESIDUAL_RANK, allocator)
	bridge.row_residuals = make([]f64, n, allocator)
	bridge.cell_of = make([]u32, n, allocator)
	bridge.cells = make([]Residual_Atlas_Cell, int(bridge.cell_count), allocator)
	bridge.cell_members = make([]u32, n, allocator)
	bridge.envelope_log = make([dynamic]Bridge_Envelope_Snapshot, 0, 16, allocator)
	if bridge.entity_ids == nil || bridge.structural_group == nil || bridge.row_ids == nil ||
		bridge.q8_codes == nil || bridge.q8_scales == nil || bridge.row_residual_norm == nil ||
		bridge.mean == nil || bridge.basis == nil ||
		bridge.coordinates == nil || bridge.row_residuals == nil || bridge.cell_of == nil ||
		bridge.cells == nil || bridge.cell_members == nil {
		semantic_cow_bridge_destroy(bridge)
		return .Allocation_Failure
	}
	copy(bridge.entity_ids, entity_ids)
	copy(bridge.structural_group, structural_groups)

	// Normalize and publish one row at a time. This keeps peak construction
	// scratch bounded independently of corpus size.
	row_vector := make([]f32, SEMANTIC_DIM, allocator)
	defer delete(row_vector, allocator)
	bridge.directory = new(bq.Cow_Directory, allocator)
	if bridge.directory == nil { semantic_cow_bridge_destroy(bridge); return .Allocation_Failure }
	bridge.directory^ = bq.cow_directory_init({}, true, 20, allocator)
	for row in 0..<n {
		sum := 0.0
		for d in 0..<SEMANTIC_DIM {
			v := f64(vectors[row*SEMANTIC_DIM+d])
			if math.is_nan(v) || math.is_inf(v) {
				semantic_cow_bridge_destroy(bridge)
				return .Invalid_Input
			}
			sum += v*v
		}
		norm := math.sqrt(sum)
		if !(norm > 1.0e-20) || math.is_nan(norm) || math.is_inf(norm) {
			semantic_cow_bridge_destroy(bridge)
			return .Invalid_Input
		}
		for d in 0..<SEMANTIC_DIM do row_vector[d] = f32(f64(vectors[row*SEMANTIC_DIM+d])/norm)
		input := bq.Directory_Row_Input{symbol_id = entity_ids[row], acl_mask = max(u64), vector = row_vector[: ]}
		before := len(bridge.directory.symbol_ids)
		single := [1]bq.Directory_Row_Input{input}
		_, ok := bq.cow_upsert_file(bridge.directory, u32(row+1), single[:], false)
		if !ok { semantic_cow_bridge_destroy(bridge); return .Quantization_Failure }
		bridge.row_ids[row] = u32(before)
	}
	if !bq.cow_publish(bridge.directory) { semantic_cow_bridge_destroy(bridge); return .Snapshot_Failure }
	bridge.cow_generation = bridge.directory.generation_seq
	view := bridge.directory.active_gen.view

	for row in 0..<n {
		q8_start := row*SEMANTIC_DIM
		exact_start := int(bridge.row_ids[row])*SEMANTIC_DIM
		max_abs := 0.0
		for d in 0..<SEMANTIC_DIM do max_abs = max(max_abs, abs(f64(view.exact_rows[exact_start+d])))
		scale := f32(max_abs/127.0)
		if scale <= 0 do scale = 1.0
		bridge.q8_scales[row] = scale
		residual_sq := 0.0
		for d in 0..<SEMANTIC_DIM {
			code := i8(clamp(i32(math.round(f64(view.exact_rows[exact_start+d])/f64(scale))), -127, 127))
			bridge.q8_codes[q8_start+d] = code
			delta := f64(view.exact_rows[exact_start+d]) - f64(code)*f64(scale)
			residual_sq += delta*delta
		}
		residual := math.sqrt(residual_sq)
		bridge.row_residual_norm[row] = residual + 1.0e-12
		bridge.row_residuals[row] = residual
	}
	if !bridge_fit_residual_atlas(bridge, view.exact_rows) {
		semantic_cow_bridge_destroy(bridge)
		return .Invalid_Input
	}
	return .Ok
}

semantic_cow_bridge_destroy :: proc(bridge: ^Semantic_Cow_Bridge) {
	if bridge == nil do return
	alloc := bridge.allocator
	if bridge.directory != nil {
		if bridge.directory.active_gen != nil do _ = bq.cow_directory_destroy(bridge.directory)
		free(bridge.directory, alloc)
	}
	if bridge.entity_ids != nil do delete(bridge.entity_ids, alloc)
	if bridge.structural_group != nil do delete(bridge.structural_group, alloc)
	if bridge.row_ids != nil do delete(bridge.row_ids, alloc)
	if bridge.q8_codes != nil do delete(bridge.q8_codes, alloc)
	if bridge.q8_scales != nil do delete(bridge.q8_scales, alloc)
	if bridge.row_residual_norm != nil do delete(bridge.row_residual_norm, alloc)
	if bridge.mean != nil do delete(bridge.mean, alloc)
	if bridge.basis != nil do delete(bridge.basis, alloc)
	if bridge.coordinates != nil do delete(bridge.coordinates, alloc)
	if bridge.row_residuals != nil do delete(bridge.row_residuals, alloc)
	if bridge.cell_of != nil do delete(bridge.cell_of, alloc)
	if bridge.cells != nil do delete(bridge.cells, alloc)
	if bridge.cell_members != nil do delete(bridge.cell_members, alloc)
	if cap(bridge.envelope_log) > 0 do delete(bridge.envelope_log)
	bridge^ = {}
}

@(private)
bridge_fit_residual_atlas :: proc(bridge: ^Semantic_Cow_Bridge, vectors: []f32) -> bool {
	n := int(bridge.row_count)
	for row in 0..<n do for d in 0..<SEMANTIC_DIM do bridge.mean[d] += f64(vectors[row*SEMANTIC_DIM+d])/f64(n)
	found := 0
	for row in 0..<n {
		if found == RESIDUAL_RANK do break
		candidate: [SEMANTIC_DIM]f64
		for d in 0..<SEMANTIC_DIM do candidate[d] = f64(vectors[row*SEMANTIC_DIM+d])-bridge.mean[d]
		// Two complete MGS passes keep the installed basis orthogonal.
		for _ in 0..<2 {
			for j in 0..<found {
				dot := 0.0
				for d in 0..<SEMANTIC_DIM do dot += candidate[d]*bridge.basis[j*SEMANTIC_DIM+d]
				for d in 0..<SEMANTIC_DIM do candidate[d] -= dot*bridge.basis[j*SEMANTIC_DIM+d]
			}
		}
		norm_sq := 0.0
		for d in 0..<SEMANTIC_DIM do norm_sq += candidate[d]*candidate[d]
		if norm_sq <= 1.0e-18 do continue
		inv := 1.0/math.sqrt(norm_sq)
		for d in 0..<SEMANTIC_DIM do bridge.basis[found*SEMANTIC_DIM+d] = candidate[d]*inv
		found += 1
	}
	// A low-rank corpus still receives a full orthonormal basis. Deterministic
	// coordinate axes complete the rank without making the residual unsafe.
	for axis in 0..<SEMANTIC_DIM {
		if found == RESIDUAL_RANK do break
		candidate: [SEMANTIC_DIM]f64
		candidate[axis] = 1
		for _ in 0..<2 {
			for j in 0..<found {
				dot := 0.0
				for d in 0..<SEMANTIC_DIM do dot += candidate[d]*bridge.basis[j*SEMANTIC_DIM+d]
				for d in 0..<SEMANTIC_DIM do candidate[d] -= dot*bridge.basis[j*SEMANTIC_DIM+d]
			}
		}
		norm_sq := 0.0
		for d in 0..<SEMANTIC_DIM do norm_sq += candidate[d]*candidate[d]
		if norm_sq <= 1.0e-18 do continue
		inv := 1.0/math.sqrt(norm_sq)
		for d in 0..<SEMANTIC_DIM do bridge.basis[found*SEMANTIC_DIM+d] = candidate[d]*inv
		found += 1
	}
	if found != RESIDUAL_RANK do return false

	for row in 0..<n {
		residual_sq := 0.0
		for d in 0..<SEMANTIC_DIM { delta := f64(vectors[row*SEMANTIC_DIM+d])-bridge.mean[d]; residual_sq += delta*delta }
		for j in 0..<RESIDUAL_RANK {
			z := 0.0
			for d in 0..<SEMANTIC_DIM do z += bridge.basis[j*SEMANTIC_DIM+d]*(f64(vectors[row*SEMANTIC_DIM+d])-bridge.mean[d])
			bridge.coordinates[row*RESIDUAL_RANK+j] = z
			residual_sq -= z*z
		}
		bridge.row_residuals[row] = math.sqrt(max(0.0,residual_sq)) + 1.0e-10
	}

	k := int(bridge.cell_count)
	centers := make([]f64, ATLAS_MAX_CELLS*RESIDUAL_RANK, context.temp_allocator)
	defer delete(centers, context.temp_allocator)
	center_groups: [ATLAS_MAX_CELLS]u32
	labels := make([]u32, n, context.temp_allocator)
	counts: [ATLAS_MAX_CELLS]int
	for c in 0..<k {
		seed := 0
		if c > 0 {
			farthest, farthest_dist := 0, -1.0
			for row in 0..<n {
				nearest := math.inf_f64(1)
				for prev in 0..<c {
					d2 := 0.0
					for j in 0..<RESIDUAL_RANK { d := bridge.coordinates[row*RESIDUAL_RANK+j]-centers[prev*RESIDUAL_RANK+j]; d2 += d*d }
					if bridge.structural_group[row] != center_groups[prev] do d2 += 0.25
					nearest = min(nearest,d2)
				}
				if nearest > farthest_dist { farthest, farthest_dist = row, nearest }
			}
			seed = farthest
		}
		copy(centers[c*RESIDUAL_RANK:(c+1)*RESIDUAL_RANK], bridge.coordinates[seed*RESIDUAL_RANK:(seed+1)*RESIDUAL_RANK])
		center_groups[c] = bridge.structural_group[seed]
	}
	for _ in 0..<5 {
		centroid_sums := make([]f64, ATLAS_MAX_CELLS*RESIDUAL_RANK, context.temp_allocator)
		if centroid_sums == nil do return false
		for c in 0..<k do counts[c] = 0
		for row in 0..<n {
			best, best_d := 0, math.inf_f64(1)
			for c in 0..<k {
				d2 := 0.0
				for j in 0..<RESIDUAL_RANK { d := bridge.coordinates[row*RESIDUAL_RANK+j]-centers[c*RESIDUAL_RANK+j]; d2 += d*d }
				if bridge.structural_group[row] != center_groups[c] do d2 += 0.25
				if d2 < best_d { best,best_d = c,d2 }
			}
			labels[row] = u32(best)
			counts[best] += 1
			for j in 0..<RESIDUAL_RANK do centroid_sums[best*RESIDUAL_RANK+j] += bridge.coordinates[row*RESIDUAL_RANK+j]
		}
		for c in 0..<k {
			if counts[c] == 0 do continue
			for j in 0..<RESIDUAL_RANK do centers[c*RESIDUAL_RANK+j] = centroid_sums[c*RESIDUAL_RANK+j]/f64(counts[c])
		}
		delete(centroid_sums, context.temp_allocator)
	}
	for c in 0..<k { bridge.cells[c] = Residual_Atlas_Cell{structural_group = center_groups[c]}; for j in 0..<RESIDUAL_RANK { bridge.cells[c].z_min[j] = math.inf_f64(1); bridge.cells[c].z_max[j] = -math.inf_f64(1) } }
	for row in 0..<n {
		c := int(labels[row])
		bridge.cell_of[row] = u32(c)
		bridge.cells[c].count += 1
	}
	offset := 0
	for c in 0..<k { bridge.cells[c].member_start = u32(offset); offset += int(bridge.cells[c].count); bridge.cells[c].count = 0 }
	for row in 0..<n {
		c := int(bridge.cell_of[row])
		at := int(bridge.cells[c].member_start)+int(bridge.cells[c].count)
		bridge.cell_members[at] = u32(row)
		bridge.cells[c].count += 1
	}
	view := bridge.directory.active_gen.view
	for c in 0..<k {
		cell := &bridge.cells[c]
		for mi in 0..<int(cell.count) {
			row := int(bridge.cell_members[int(cell.member_start)+mi])
			for j in 0..<RESIDUAL_RANK { z := bridge.coordinates[row*RESIDUAL_RANK+j]; cell.z_min[j] = min(cell.z_min[j],z); cell.z_max[j] = max(cell.z_max[j],z) }
			cell.max_residual_norm = max(cell.max_residual_norm,bridge.row_residuals[row])
			exact_row := int(bridge.row_ids[row])*SEMANTIC_DIM
			for d in 0..<SEMANTIC_DIM do cell.cap_center[d] += f64(view.exact_rows[exact_row+d])
		}
		norm_sq := 0.0
		for d in 0..<SEMANTIC_DIM do norm_sq += cell.cap_center[d]*cell.cap_center[d]
		if norm_sq <= 1.0e-24 do return false
		inv := 1.0/math.sqrt(norm_sq)
		for d in 0..<SEMANTIC_DIM do cell.cap_center[d] *= inv
		for mi in 0..<int(cell.count) {
			row := int(bridge.cell_members[int(cell.member_start)+mi])
			exact_row := int(bridge.row_ids[row])*SEMANTIC_DIM
			dot := 0.0
			for d in 0..<SEMANTIC_DIM do dot += cell.cap_center[d]*f64(view.exact_rows[exact_row+d])
			cell.cap_radius = max(cell.cap_radius,math.acos(clamp(dot,-1.0,1.0)))
		}
		cell.cap_radius += 1.0e-6
		cell.ready = true
	}
	return true
}

// Computes the certified cosine top-k using outward cell bounds, scalar Q8
// row-error intervals, and exact CoW f32 vectors only for unresolved rows.
semantic_cow_bridge_search :: proc(bridge: ^Semantic_Cow_Bridge, query: []f32, gear: Precision_Gear, workspace: ^Bridge_Search_Workspace) -> Bridge_Search_Result {
	result := Bridge_Search_Result{status = .Invalid_Input, certified = gear == .Exact_Certified}
	if bridge == nil || workspace == nil || len(query) != SEMANTIC_DIM || bridge.row_count == 0 do return result
	handle, ok := bq.cow_acquire(bridge.directory,0)
	if !ok || handle.root == nil { result.status = .Snapshot_Failure; return result }
	defer bq.cow_release(bridge.directory,handle)
	if gear == .Fast_Empirical {
		scratch: bq.Search_Scratch
		stats, coarse_ok := bq.search_coarse_top64(handle.root.view,query,bq.Search_Options{query_acl = 0,result_k = 10,bq1_shortlist = 64},&scratch)
		if !coarse_ok { result.status = .Quantization_Failure; return result }
		result.count = min(10,scratch.heap_len)
		for i in 0..<result.count { result.ids[i] = scratch.heap[i].symbol_id }
		result.items_considered = u32(stats.rows_scored)
		result.status = .Ok
		result.certified = false
		return result
	}
	q_norm_sq := 0.0
	for d in 0..<SEMANTIC_DIM { workspace.query[d] = f64(query[d]); q_norm_sq += f64(query[d])*f64(query[d]) }
	if q_norm_sq <= 1.0e-24 do return result
	q_norm := math.sqrt(q_norm_sq)
	for d in 0..<SEMANTIC_DIM do workspace.query[d] /= q_norm
	for j in 0..<RESIDUAL_RANK { workspace.query_u[j] = 0; for d in 0..<SEMANTIC_DIM do workspace.query_u[j] += bridge.basis[j*SEMANTIC_DIM+d]*workspace.query[d] }
	q_perp_sq := max(0.0,1.0-sum_sq_f64(workspace.query_u[:]))
	c0 := dot_f64(workspace.query[:],bridge.mean[:])
	for c in 0..<int(bridge.cell_count) {
		cell := &bridge.cells[c]
		ra := c0
		for j in 0..<RESIDUAL_RANK { a := workspace.query_u[j]*cell.z_min[j]; b := workspace.query_u[j]*cell.z_max[j]; ra += max(a,b) }
		ra += math.sqrt(q_perp_sq)*cell.max_residual_norm + ATLAS_EPS
		dot := dot_f64(workspace.query[:],cell.cap_center[:])
		theta := math.acos(clamp(dot,-1.0,1.0))
		cap := math.cos(max(0.0,theta-cell.cap_radius))+ATLAS_EPS
		workspace.cell_bounds[c] = min(ra,cap)+ATLAS_EPS
		workspace.cell_used[c] = false
	}
	workspace.top_count = 0
	for {
		best_cell, best_bound := -1, -math.inf_f64(1)
		for c in 0..<int(bridge.cell_count) { if !workspace.cell_used[c] && workspace.cell_bounds[c] > best_bound { best_cell,best_bound = c,workspace.cell_bounds[c] } }
		if best_cell < 0 do break
		if workspace.top_count == ATLAS_TOP_K && best_bound < workspace.top_scores[workspace.top_count-1] {
			for c in 0..<int(bridge.cell_count) { if !workspace.cell_used[c] { result.groups_skipped += 1; result.items_skipped += bridge.cells[c].count } }
			break
		}
		workspace.cell_used[best_cell] = true
		cell := &bridge.cells[best_cell]
		for mi in 0..<int(cell.count) {
			row := int(bridge.cell_members[int(cell.member_start)+mi])
			result.items_considered += 1
			approx := 0.0
			q8_start := row*SEMANTIC_DIM
			for d in 0..<SEMANTIC_DIM do approx += workspace.query[d]*f64(bridge.q8_codes[q8_start+d])*f64(bridge.q8_scales[row])
			epsilon := q_norm*bridge.row_residual_norm[row]+ATLAS_EPS
			row_upper := approx+epsilon
			if workspace.top_count == ATLAS_TOP_K && row_upper < workspace.top_scores[workspace.top_count-1] { result.items_skipped += 1; continue }
			row_id := int(bridge.row_ids[row])*SEMANTIC_DIM
			exact_score := dot_f32_as_f64(workspace.query[:],handle.root.view.exact_rows[row_id:row_id+SEMANTIC_DIM])
			result.exact_refinements += 1
			bridge_offer_top(workspace,bridge.entity_ids[row],exact_score)
		}
	}
	result.count = workspace.top_count
	copy(result.ids[:],workspace.top_ids[:])
	copy(result.scores[:],workspace.top_scores[:])
	result.status = .Ok
	return result
}

// Outward semantic angle lower bound for a single residual-atlas cell. This
// is shared with Lawvere grouped search so its path metric can prune with the
// same certified base-space envelope as the cosine search.
bridge_cell_angle_lower :: proc(bridge: ^Semantic_Cow_Bridge, query: []f32, cell_id: int) -> f64 {
	if bridge == nil || len(query) != SEMANTIC_DIM || cell_id < 0 || cell_id >= int(bridge.cell_count) do return 0
	q: [SEMANTIC_DIM]f64
	norm_sq := 0.0
	for d in 0..<SEMANTIC_DIM { q[d] = f64(query[d]); norm_sq += q[d]*q[d] }
	if norm_sq <= 1.0e-24 do return 0
	inv := 1.0/math.sqrt(norm_sq)
	for d in 0..<SEMANTIC_DIM do q[d] *= inv
	q_u: [RESIDUAL_RANK]f64
	for j in 0..<RESIDUAL_RANK do for d in 0..<SEMANTIC_DIM do q_u[j] += bridge.basis[j*SEMANTIC_DIM+d]*q[d]
	q_perp := math.sqrt(max(0.0,1.0-sum_sq_f64(q_u[:])) )
	cell := bridge.cells[cell_id]
	ra := dot_f64(q[:],bridge.mean[:])
	for j in 0..<RESIDUAL_RANK do ra += max(q_u[j]*cell.z_min[j],q_u[j]*cell.z_max[j])
	ra += q_perp*cell.max_residual_norm+ATLAS_EPS
	cap_cos := dot_f64(q[:],cell.cap_center[:])
	cap_theta := math.acos(clamp(cap_cos,-1.0,1.0))
	cap_upper := math.cos(max(0.0,cap_theta-cell.cap_radius))+ATLAS_EPS
	upper := min(ra,cap_upper)
	return max(0.0,math.acos(clamp(upper,-1.0,1.0))-1.0e-6)
}

bridge_update_vector_cow :: proc(bridge: ^Semantic_Cow_Bridge, entity_id: u64, new_vector: []f32, structural_group: u32, causal_clock: u64) -> Semantic_Bridge_Status {
	if bridge == nil || len(new_vector) != SEMANTIC_DIM do return .Invalid_Input
	row := -1
	for i in 0..<len(bridge.entity_ids) { if bridge.entity_ids[i] == entity_id { row = i; break } }
	if row < 0 do return .Invalid_Input
	norm_sq := 0.0
	for v in new_vector {
		if math.is_nan(f64(v)) || math.is_inf(f64(v)) do return .Invalid_Input
		norm_sq += f64(v)*f64(v)
	}
	if norm_sq <= 1.0e-24 do return .Invalid_Input
	norm := math.sqrt(norm_sq)
	unit := make([]f32,SEMANTIC_DIM,bridge.allocator)
	defer delete(unit,bridge.allocator)
	input := bq.Directory_Row_Input{symbol_id = entity_id,acl_mask = max(u64),vector = unit[:]}
	for d in 0..<SEMANTIC_DIM do unit[d] = f32(f64(new_vector[d])/norm)
	new_row_id := u32(len(bridge.directory.symbol_ids))
	row_input := [1]bq.Directory_Row_Input{input}
	_, ok := bq.cow_upsert_file(bridge.directory,u32(row+1),row_input[:])
	if !ok do return .Quantization_Failure
	bridge.row_ids[row] = new_row_id
	bridge.cow_generation = bridge.directory.generation_seq
	bridge.structural_group[row] = structural_group
	q8_start := row*SEMANTIC_DIM
	max_abs := 0.0
	for d in 0..<SEMANTIC_DIM do max_abs = max(max_abs,abs(f64(unit[d])))
	scale := f32(max_abs/127.0)
	if scale <= 0 do scale = 1
	bridge.q8_scales[row] = scale
	residual_sq := 0.0
	for d in 0..<SEMANTIC_DIM {
		code := i8(clamp(i32(math.round(f64(unit[d])/f64(scale))),-127,127))
		bridge.q8_codes[q8_start+d] = code
		delta := f64(unit[d])-f64(code)*f64(scale)
		residual_sq += delta*delta
	}
	bridge.row_residual_norm[row] = math.sqrt(residual_sq)+1.0e-12
	cell_id := int(bridge.cell_of[row])
	cell := &bridge.cells[cell_id]
	for j in 0..<RESIDUAL_RANK {
		z := 0.0
		for d in 0..<SEMANTIC_DIM do z += bridge.basis[j*SEMANTIC_DIM+d]*(f64(unit[d])-bridge.mean[d])
		bridge.coordinates[row*RESIDUAL_RANK+j] = z
		cell.z_min[j] = min(cell.z_min[j],z)
		cell.z_max[j] = max(cell.z_max[j],z)
	}
	residual_sq2 := 0.0
	for d in 0..<SEMANTIC_DIM {
		r := f64(unit[d])-bridge.mean[d]
		for j in 0..<RESIDUAL_RANK do r -= bridge.basis[j*SEMANTIC_DIM+d]*bridge.coordinates[row*RESIDUAL_RANK+j]
		residual_sq2 += r*r
	}
	bridge.row_residuals[row] = math.sqrt(residual_sq2)+1.0e-10
	cell.max_residual_norm = max(cell.max_residual_norm,bridge.row_residuals[row])
	dot := 0.0
	for d in 0..<SEMANTIC_DIM do dot += cell.cap_center[d]*f64(unit[d])
	cell.cap_radius = max(cell.cap_radius,math.acos(clamp(dot,-1.0,1.0))+1.0e-6)
	return .Ok
}

bridge_compact_cell :: proc(bridge: ^Semantic_Cow_Bridge, cell_id: u32, causal_clock: u64) -> bool {
	if bridge == nil || cell_id >= bridge.cell_count do return false
	// Compaction is a safe tighter rebuild from current rows. Preserve the old
	// envelope first so a historical vantage query can restore it exactly.
	cell := bridge.cells[int(cell_id)]
	if !cell.ready do return false
	append(&bridge.envelope_log,Bridge_Envelope_Snapshot{cell_id,causal_clock,cell})
	cell.ready = false
	for j in 0..<RESIDUAL_RANK { cell.z_min[j] = math.inf_f64(1); cell.z_max[j] = -math.inf_f64(1) }
	cell.max_residual_norm = 0
	cell.cap_radius = 0
	cell.cap_center = {}
	handle, ok := bq.cow_acquire(bridge.directory,0)
	if !ok || handle.root == nil { cell.ready = true; return false }
	defer bq.cow_release(bridge.directory,handle)
	for mi in 0..<int(cell.count) {
		row := int(bridge.cell_members[int(cell.member_start)+mi])
		for j in 0..<RESIDUAL_RANK { z := bridge.coordinates[row*RESIDUAL_RANK+j]; cell.z_min[j] = min(cell.z_min[j],z); cell.z_max[j] = max(cell.z_max[j],z) }
		cell.max_residual_norm = max(cell.max_residual_norm,bridge.row_residuals[row])
		exact_row := int(bridge.row_ids[row])*SEMANTIC_DIM
		for d in 0..<SEMANTIC_DIM do cell.cap_center[d] += f64(handle.root.view.exact_rows[exact_row+d])
	}
	norm_sq := 0.0
	for d in 0..<SEMANTIC_DIM do norm_sq += cell.cap_center[d]*cell.cap_center[d]
	if norm_sq <= 1.0e-24 { cell.ready = true; return false }
	inv := 1.0/math.sqrt(norm_sq)
	for d in 0..<SEMANTIC_DIM do cell.cap_center[d] *= inv
	for mi in 0..<int(cell.count) {
		row := int(bridge.cell_members[int(cell.member_start)+mi]); exact_row := int(bridge.row_ids[row])*SEMANTIC_DIM
		dot := 0.0
		for d in 0..<SEMANTIC_DIM do dot += cell.cap_center[d]*f64(handle.root.view.exact_rows[exact_row+d])
		cell.cap_radius = max(cell.cap_radius,math.acos(clamp(dot,-1.0,1.0)))
	}
	cell.cap_radius += 1.0e-6
	cell.ready = true
	bridge.cells[int(cell_id)] = cell
	return true
}

bridge_restore_envelopes_at_vantage :: proc(bridge: ^Semantic_Cow_Bridge, vantage_clock: u64, output: []Residual_Atlas_Cell) -> bool {
	if bridge == nil || len(output) < int(bridge.cell_count) do return false
	copy(output[:int(bridge.cell_count)],bridge.cells[:])
	for i := len(bridge.envelope_log)-1; i >= 0; i -= 1 {
		entry := bridge.envelope_log[i]
		if entry.causal_clock > vantage_clock && entry.cell_id < bridge.cell_count do output[int(entry.cell_id)] = entry.prior
	}
	return true
}

@(private)
bridge_offer_top :: proc(workspace: ^Bridge_Search_Workspace, id: u64, score: f64) {
	pos := workspace.top_count
	if pos == ATLAS_TOP_K && !(score > workspace.top_scores[pos-1] || (score == workspace.top_scores[pos-1] && id < workspace.top_ids[pos-1])) do return
	if pos >= ATLAS_TOP_K { pos = ATLAS_TOP_K-1 } else { workspace.top_count += 1 }
	for pos > 0 && (workspace.top_scores[pos-1] < score || (workspace.top_scores[pos-1] == score && workspace.top_ids[pos-1] > id)) {
		if pos < ATLAS_TOP_K { workspace.top_scores[pos] = workspace.top_scores[pos-1]; workspace.top_ids[pos] = workspace.top_ids[pos-1] }
		pos -= 1
	}
	workspace.top_scores[pos] = score
	workspace.top_ids[pos] = id
}

@(private)
dot_f64 :: #force_inline proc(a, b: []f64) -> f64 {
	s := 0.0
	for i in 0..<min(len(a),len(b)) do s += a[i]*b[i]
	return s
}

@(private)
dot_f32_as_f64 :: #force_inline proc(a: []f64, b: []f32) -> f64 {
	s := 0.0
	for i in 0..<min(len(a),len(b)) do s += a[i]*f64(b[i])
	return s
}

// The Q8 lane is a sidecar over bionic-quant's authoritative CoW exact rows.
// Its reconstruction residual gives a deterministic outward dot-product
// interval, used only to decide whether a cell/item may be refined.
bridge_q8_dot_interval :: proc(bridge: ^Semantic_Cow_Bridge, row: int, query: []f32, query_norm: f64) -> (lower, upper: f64) {
	if bridge == nil || row < 0 || row >= int(bridge.row_count) || len(query) != SEMANTIC_DIM do return -math.inf_f64(1), math.inf_f64(1)
	start := row*SEMANTIC_DIM
	approx := 0.0
	for d in 0..<SEMANTIC_DIM do approx += f64(query[d])*f64(bridge.q8_codes[start+d])*f64(bridge.q8_scales[row])
	epsilon := abs(query_norm)*bridge.row_residual_norm[row]+ATLAS_EPS
	return approx-epsilon,approx+epsilon
}

@(private)
sum_sq_f64 :: #force_inline proc(a: []f64) -> f64 {
	s := 0.0
	for v in a do s += v*v
	return s
}
