package bionic_quant

import "core:math/bits"
import "core:mem"

slab_tombstone :: proc(slab: ^Slab_32, lane: int) -> bool {
	if slab == nil || lane < 0 || lane >= int(slab.header.row_count) do return false
	mask := u32(1) << u32(lane)
	if (slab.header.live_mask & mask) == 0 do return false
	slab.header.live_mask &= ~mask
	return true
}

// Compact only slabs from one file partition. Live rows are copied in producer
// order; no row IDs or symbol identities are rewritten.
slab_compact_file :: proc(source: []Slab_32, output: []Slab_32) -> (slab_count, row_count: int, err: Compact_Error) {
	if len(source) == 0 do return 0, 0, .None
	file_id := source[0].header.file_id
	for slab in source {
		if slab.header.file_id != file_id do return 0, 0, .Mixed_File_Partitions
	}
	for i in 0..<len(output) { output[i] = {} }
	for &old in source {
		for lane in 0..<int(old.header.row_count) {
			if (old.header.live_mask & (u32(1) << u32(lane))) == 0 do continue
			if slab_count == len(output) do return slab_count, row_count, .Output_Too_Small
			if output[slab_count].header.row_count == 0 {
				output[slab_count].header.file_id = file_id
				output[slab_count].header.generation = old.header.generation
			} else {
				output[slab_count].header.generation = max(output[slab_count].header.generation, old.header.generation)
			}
			quantized: Quantized_Vector
			quantized.norm = old.metadata[lane].norm
			for pair in 0..<PACKED_BYTES {
				quantized.codes[pair] = old.codes[pair*SLAB_ROWS+lane]
			}
			if !slab_append(&output[slab_count], quantized, old.metadata[lane]) do return slab_count, row_count, .Output_Too_Small
			row_count += 1
			if output[slab_count].header.row_count == SLAB_ROWS do slab_count += 1
		}
	}
	if slab_count < len(output) && output[slab_count].header.row_count > 0 do slab_count += 1
	return slab_count, row_count, .None
}

sign_plane_build :: proc(slab: ^Slab_32, output: ^Sign_Plane_32) -> bool {
	if slab == nil || output == nil do return false
	output^ = {}
	for lane in 0..<int(slab.header.row_count) {
		for dim in 0..<DIMENSION {
			packed := slab.codes[(dim >> 1)*SLAB_ROWS+lane]
			code := packed & 0x0f if (dim & 1) == 0 else packed >> 4
			if code >= 8 {
				output.bits[lane][dim >> 3] |= u8(1) << u32(dim & 7)
			}
		}
	}
	return true
}

sign_query_build :: proc(rotated_query: []f32, output: []u8) -> bool {
	if len(rotated_query) != DIMENSION || len(output) < SIGN_PLANE_BYTES do return false
	for i in 0..<SIGN_PLANE_BYTES { output[i] = 0 }
	for dim in 0..<DIMENSION {
		if rotated_query[dim] >= 0 {
			output[dim >> 3] |= u8(1) << u32(dim & 7)
		}
	}
	return true
}

sign_plane_hamming :: proc(query_bits: []u8, plane: ^Sign_Plane_32, output: ^[SLAB_ROWS]u16) -> bool {
	if len(query_bits) < SIGN_PLANE_BYTES || plane == nil || output == nil do return false
	qw: [SIGN_PLANE_BYTES / 8]u64
	mem.copy(&qw[0], raw_data(query_bits), SIGN_PLANE_BYTES)
	#no_bounds_check for lane in 0..<SLAB_ROWS {
		output[lane] = sign_row_hamming(qw, &plane.bits[lane])
	}
	return true
}

sign_row_hamming :: #force_inline proc "contextless" (qw: [SIGN_PLANE_BYTES / 8]u64, row_bits: ^[SIGN_PLANE_BYTES]u8) -> u16 {
	#no_bounds_check {
		rw := (^[SIGN_PLANE_BYTES / 8]u64)(&row_bits[0])^
		c0 := bits.count_ones(qw[0] ~ rw[0]) + bits.count_ones(qw[1] ~ rw[1]) +
		      bits.count_ones(qw[2] ~ rw[2]) + bits.count_ones(qw[3] ~ rw[3])
		c1 := bits.count_ones(qw[4] ~ rw[4]) + bits.count_ones(qw[5] ~ rw[5]) +
		      bits.count_ones(qw[6] ~ rw[6]) + bits.count_ones(qw[7] ~ rw[7])
		c2 := bits.count_ones(qw[8] ~ rw[8]) + bits.count_ones(qw[9] ~ rw[9]) +
		      bits.count_ones(qw[10] ~ rw[10]) + bits.count_ones(qw[11] ~ rw[11])
		return u16(c0 + c1 + c2)
	}
}
