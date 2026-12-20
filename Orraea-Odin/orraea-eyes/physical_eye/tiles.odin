package physical_eye

import "core:math"
import ar "../eye_arith"

MAX_PRODUCT_BINS :: 16
MAX_PRODUCT_KEYS :: MAX_PRODUCT_BINS*MAX_PRODUCT_BINS
PCA_DIMENSIONS :: 16
PCA_RANK :: 4

Product_Entry :: struct {
	entity_id:      u64,
	structural_bin: u8,
	semantic_bin:   u8,
	payload_index:  u32,
	page_id:        u16,
}

Tile_Error :: enum u8 {
	None,
	Bad_Dimensions,
	Bad_Bin,
	Bad_Count,
	Short_Output,
}

Tile_Result :: struct {
	err:        Tile_Error,
	count:      int,
	page_count: int,
}

product_tile_directory :: proc "contextless" (
	input: []Product_Entry,
	output: []Product_Entry,
	structural_bins, semantic_bins: int,
	structural_tile, semantic_tile: int,
) -> Tile_Result {
	result: Tile_Result
	if structural_bins <= 0 || semantic_bins <= 0 || structural_bins > MAX_PRODUCT_BINS || semantic_bins > MAX_PRODUCT_BINS ||
	   structural_tile <= 0 || semantic_tile <= 0 {
		result.err = .Bad_Dimensions
		return result
	}
	if len(input) == 0 || len(input) > MAX_PRODUCT_KEYS { result.err = .Bad_Count; return result }
	if len(output) < len(input) { result.err = .Short_Output; return result }
	tile_sem_count := (semantic_bins+semantic_tile-1)/semantic_tile
	counts: [MAX_PRODUCT_KEYS]int
	offsets: [MAX_PRODUCT_KEYS]int
	for item in input {
		if int(item.structural_bin) >= structural_bins || int(item.semantic_bin) >= semantic_bins || item.entity_id == 0 {
			result.err = .Bad_Bin
			return result
		}
		tile_s := int(item.structural_bin)/structural_tile
		tile_m := int(item.semantic_bin)/semantic_tile
		key := tile_s*tile_sem_count+tile_m
		counts[key] += 1
	}
	for key in 0 ..< MAX_PRODUCT_KEYS {
		if counts[key] > 0 { result.page_count += 1 }
		if key > 0 { offsets[key] = offsets[key-1]+counts[key-1] }
	}
	write_offsets := offsets
	for item in input {
		tile_s := int(item.structural_bin)/structural_tile
		tile_m := int(item.semantic_bin)/semantic_tile
		key := tile_s*tile_sem_count+tile_m
		copy := item
		copy.page_id = u16(key)
		output[write_offsets[key]] = copy
		write_offsets[key] += 1
	}
	result.count = len(input)
	return result
}

Physical_Tier :: enum u8 {
	Warm,
	Small,
	Cold,
	Archive,
}

Local_PCA_Cap :: struct {
	center:           [PCA_DIMENSIONS]f64,
	basis:            [PCA_RANK][PCA_DIMENSIONS]f64,
	subspace_radius:  f64,
	residual_radius:  f64,
	valid:            bool,
}

PCA_Cap_Result :: struct {
	enabled:   bool,
	upper:     f64,
	projection_norms: [PCA_RANK]f64,
}

rank4_subspace_upper :: proc "contextless" (cap: Local_PCA_Cap, query: [PCA_DIMENSIONS]f64, tier: Physical_Tier) -> PCA_Cap_Result {
	result: PCA_Cap_Result
	if tier != .Cold && tier != .Archive { return result }
	if !cap.valid || !finite(cap.subspace_radius) || cap.subspace_radius < 0 ||
	   !finite(cap.residual_radius) || cap.residual_radius < 0 { return result }
	dot_center := ar.Interval_F64{}
	query_norm2 := ar.Interval_F64{}
	for d in 0 ..< PCA_DIMENSIONS {
		if !finite(query[d]) || !finite(cap.center[d]) { return result }
		dot_center = ar.interval_add(dot_center, ar.product_interval(query[d], cap.center[d]))
		query_norm2 = ar.interval_add(query_norm2, ar.product_interval(query[d], query[d]))
	}
	projection_norm2 := ar.Interval_F64{}
	for rank in 0 ..< PCA_RANK {
		dot := ar.Interval_F64{}
		for d in 0 ..< PCA_DIMENSIONS {
			if !finite(cap.basis[rank][d]) { return result }
			dot = ar.interval_add(dot, ar.product_interval(query[d], cap.basis[rank][d]))
		}
		abs_upper := max(abs(dot.lo),abs(dot.hi))
		result.projection_norms[rank] = abs_upper
		projection_norm2 = ar.interval_add(projection_norm2, ar.product_interval(abs_upper,abs_upper))
	}
	if !ar.interval_valid(dot_center) || !ar.interval_valid(query_norm2) || !ar.interval_valid(projection_norm2) { return result }
	query_norm := ar.f64_next_up(math.sqrt(max(0.0,query_norm2.hi)))
	projection_norm := ar.f64_next_up(math.sqrt(max(0.0,projection_norm2.hi)))
	projected_support := ar.product_interval(projection_norm,cap.subspace_radius)
	residual_support := ar.product_interval(query_norm,cap.residual_radius)
	upper := ar.interval_add(dot_center, projected_support)
	upper = ar.interval_add(upper,residual_support)
	if !ar.interval_valid(upper) { return result }
	result.enabled = true
	result.upper = upper.hi
	return result
}

finite :: proc "contextless" (value: f64) -> bool {
	return value == value && abs(value) < 1.0e300
}
