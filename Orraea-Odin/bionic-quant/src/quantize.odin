package bionic_quant

import "core:math"
import "core:mem"
import "core:simd"
import ps "../../pharos-substrate/src"

// Lloyd-Max centroids and decision thresholds for a standard normal source,
// scaled by 1/sqrt(768) for unit-length 768-D inputs after the signed FWHT.
// They are fixed model constants: no corpus fitting or training is performed.
GAUSSIAN_CENTROIDS :: [16]f32{
	-0.0985877179059, -0.0746410219070, -0.0583676435818, -0.0453128321606,
	-0.0339886358980, -0.0236870706339, -0.0139951181218, -0.00463053904146,
	 0.00463053904146, 0.0139951181218, 0.0236870706339, 0.0339886358980,
	 0.0453128321606, 0.0583676435818, 0.0746410219070, 0.0985877179059,
}

GAUSSIAN_THRESHOLDS :: [15]f32{
	-0.086614369906, -0.066504332744, -0.051840132872,
	-0.039650743029, -0.028837853266, -0.018841094378,
	-0.009312828582, 0,
	0.009312828582, 0.018841094378, 0.028837853266,
	0.039650743029, 0.051840132872, 0.066504332744,
	0.086614369906,
}

// Construct once per vector space, then reuse during bulk ingestion. This
// keeps the hot per-vector quantization path free of repeated BLAKE3 work.
hadamard_plan_init :: proc(space_id: Space_ID) -> Hadamard_Plan {
	plan := Hadamard_Plan{space_id = space_id}
	sid := space_id
	for block in 0..<BLOCK_COUNT {
		seed: [33]u8
		copy(seed[:32], sid[:])
		seed[32] = u8(block)
		digest := ps.blake3_hash(seed[:])
		copy(plan.sign_bits[block][:], digest[:])
		base := block * BLOCK_DIM
		for i in 0..<BLOCK_DIM {
			plan.signs[base+i] = 1 if (digest[i>>3] & (u8(1) << u32(i&7))) != 0 else -1
		}
	}
	return plan
}

// transform_unit_vector applies one independently seeded randomized Hadamard
// transform to each 256-value block. The sign mask is applied before H: H*D
// mixes a sparse coordinate before quantization. A post-transform sign alone
// would preserve norms but would not randomize coordinate magnitudes.
// Input is normalized here; the original L2 norm is returned for callers that
// need dot-product rather than cosine semantics.
transform_unit_vector :: proc(
	input: []f32,
	space_id: Space_ID,
	output: []f32,
) -> (original_norm: f32, ok: bool) {
	plan := hadamard_plan_init(space_id)
	return transform_unit_vector_with_plan(input, plan, output)
}

@(private)
load_f32x8 :: #force_inline proc "contextless" (p: ^f32) -> #simd[8]f32 {
	val: #simd[8]f32
	mem.copy(&val, p, 32)
	return val
}

@(private)
store_f32x8 :: #force_inline proc "contextless" (p: ^f32, val: #simd[8]f32) {
	v := val
	mem.copy(p, &v, 32)
}

@(private)
load_f32x4 :: #force_inline proc "contextless" (p: ^f32) -> #simd[4]f32 {
	val: #simd[4]f32
	mem.copy(&val, p, 16)
	return val
}

@(private)
dot_sum_sq_f64 :: #force_inline proc "contextless" (values: []f32) -> f64 {
	#no_bounds_check {
		acc := (#simd[4]f64)(0)
		n := len(values)
		i := 0
		for i + 4 <= n {
			v := cast(#simd[4]f64)load_f32x4(&values[i])
			acc += v * v
			i += 4
		}
		sum := simd.reduce_add_ordered(acc)
		for i < n {
			val := f64(values[i])
			sum += val * val
			i += 1
		}
		return sum
	}
}

transform_unit_vector_with_plan :: proc(
	input: []f32,
	plan: Hadamard_Plan,
	output: []f32,
) -> (original_norm: f32, ok: bool) {
	if len(input) != DIMENSION || len(output) < DIMENSION do return 0, false

	sum_sq := dot_sum_sq_f64(input)
	norm := f32(math.sqrt(sum_sq))
	if norm <= 0 || norm != norm || norm > 3.0e38 do return 0, false

	inv_norm_v := (#simd[8]f32)(1.0 / norm)
	p := plan
	#no_bounds_check for block in 0..<BLOCK_COUNT {
		start := block * BLOCK_DIM
		for i := 0; i < BLOCK_DIM; i += 8 {
			v := load_f32x8(&input[start+i])
			s := load_f32x8(&p.signs[start+i])
			store_f32x8(&output[start+i], v * inv_norm_v * s)
		}
		fwht_256(output[start:start+BLOCK_DIM])
	}
	return norm, true
}

inverse_unit_transform :: proc(
	rotated: []f32,
	space_id: Space_ID,
	output: []f32,
) -> bool {
	plan := hadamard_plan_init(space_id)
	return inverse_unit_transform_with_plan(rotated, plan, output)
}

inverse_unit_transform_with_plan :: proc(
	rotated: []f32,
	plan: Hadamard_Plan,
	output: []f32,
) -> bool {
	if len(rotated) != DIMENSION || len(output) < DIMENSION do return false
	p := plan
	#no_bounds_check for block in 0..<BLOCK_COUNT {
		start := block * BLOCK_DIM
		copy(output[start:start+BLOCK_DIM], rotated[start:start+BLOCK_DIM])
		fwht_256(output[start:start+BLOCK_DIM])
		for i := 0; i < BLOCK_DIM; i += 8 {
			v := load_f32x8(&output[start+i])
			s := load_f32x8(&p.signs[start+i])
			store_f32x8(&output[start+i], v * s)
		}
	}
	return true
}

quantize_vector :: proc(
	input: []f32,
	space_id: Space_ID,
	output: ^Quantized_Vector,
	transform_scratch: []f32,
) -> bool {
	plan := hadamard_plan_init(space_id)
	return quantize_vector_with_plan(input, plan, output, transform_scratch)
}

quantize_vector_with_plan :: proc(
	input: []f32,
	plan: Hadamard_Plan,
	output: ^Quantized_Vector,
	transform_scratch: []f32,
) -> bool {
	if output == nil || len(transform_scratch) < DIMENSION do return false
	norm, ok := transform_unit_vector_with_plan(input, plan, transform_scratch[:DIMENSION])
	if !ok do return false
	output.norm = norm
	thresholds := GAUSSIAN_THRESHOLDS
	#no_bounds_check for i := 0; i < DIMENSION; i += 8 {
		v := load_f32x8(&transform_scratch[i])
		cnt := (#simd[8]i32)(0)
		for t in thresholds {
			mask := transmute(#simd[8]i32)simd.lanes_ge(v, (#simd[8]f32)(t))
			cnt -= mask
		}
		lanes: [8]i32
		mem.copy(&lanes, &cnt, 32)
		base := i >> 1
		output.codes[base+0] = u8(lanes[0]) | (u8(lanes[1]) << 4)
		output.codes[base+1] = u8(lanes[2]) | (u8(lanes[3]) << 4)
		output.codes[base+2] = u8(lanes[4]) | (u8(lanes[5]) << 4)
		output.codes[base+3] = u8(lanes[6]) | (u8(lanes[7]) << 4)
	}
	return true
}

decode_vector :: proc(
	quantized: Quantized_Vector,
	space_id: Space_ID,
	output: []f32,
	transform_scratch: []f32,
) -> bool {
	plan := hadamard_plan_init(space_id)
	return decode_vector_with_plan(quantized, plan, output, transform_scratch)
}

decode_vector_with_plan :: proc(
	quantized: Quantized_Vector,
	plan: Hadamard_Plan,
	output: []f32,
	transform_scratch: []f32,
) -> bool {
	if len(output) < DIMENSION || len(transform_scratch) < DIMENSION do return false
	for i in 0..<DIMENSION {
		packed := quantized.codes[i >> 1]
		code := packed & 0x0f if (i & 1) == 0 else packed >> 4
		centroids := GAUSSIAN_CENTROIDS
		transform_scratch[i] = centroids[code]
	}
	if !inverse_unit_transform_with_plan(transform_scratch[:DIMENSION], plan, output[:DIMENSION]) do return false
	for i in 0..<DIMENSION {
		output[i] *= quantized.norm
	}
	return true
}

centroid_index :: #force_inline proc(value: f32) -> u8 {
	thresholds := GAUSSIAN_THRESHOLDS
	lo := 0
	hi := len(thresholds)
	for lo < hi {
		mid := (lo + hi) >> 1
		if value < thresholds[mid] {
			hi = mid
		} else {
			lo = mid + 1
		}
	}
	return u8(lo)
}

fwht_256 :: #force_inline proc(values: []f32) {
	assert(len(values) == BLOCK_DIM)
	VEC_COUNT :: BLOCK_DIM / 8
	v: [VEC_COUNT]#simd[8]f32
	s1 := (#simd[8]f32){1, -1, 1, -1, 1, -1, 1, -1}
	s2 := (#simd[8]f32){1, 1, -1, -1, 1, 1, -1, -1}
	s4 := (#simd[8]f32){1, 1, 1, 1, -1, -1, -1, -1}

	#no_bounds_check {
		for k in 0..<VEC_COUNT {
			x := load_f32x8(&values[k*8])
			x = x * s1 + simd.swizzle(x, 1, 0, 3, 2, 5, 4, 7, 6)
			x = x * s2 + simd.swizzle(x, 2, 3, 0, 1, 6, 7, 4, 5)
			x = x * s4 + simd.swizzle(x, 4, 5, 6, 7, 0, 1, 2, 3)
			v[k] = x
		}
		vstride := 1
		for vstride < VEC_COUNT {
			span := vstride << 1
			for base := 0; base < VEC_COUNT; base += span {
				for off in 0..<vstride {
					i := base + off
					j := i + vstride
					a := v[i]
					b := v[j]
					v[i] = a + b
					v[j] = a - b
				}
			}
			vstride = span
		}
		inv_sqrt_n := (#simd[8]f32)(0.0625)
		for k in 0..<VEC_COUNT {
			store_f32x8(&values[k*8], v[k] * inv_sqrt_n)
		}
	}
}

