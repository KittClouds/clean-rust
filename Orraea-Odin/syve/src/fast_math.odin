package syve

import "core:math"
import "core:simd"

// Constrained-endpoint odd minimax log2(m) in z = (m - 1) / (m + 1) on m in [1, 2]:
// Exact at endpoints: P(1.0) == 0.0 and P(2.0) == 1.0 in f32; max error ~3.5e-9 (< 2e-6), strictly monotonic.
LOG2_C1 :: f32(2.885390043258667)
LOG2_C3 :: f32(0.9617864489555359)
LOG2_C5 :: f32(0.5776059627532959)
LOG2_C7 :: f32(0.40134209394454956)
LOG2_C9 :: f32(0.4148450791835785)

// Constrained-endpoint minimax 2^f on f in [0, 1]: P(0) == 1.0, P(1) == 2.0 exact in f32; max error ~4.2e-9.
EXP2_P0 :: f32(1.0)
EXP2_P1 :: f32(0.6931469440460205)
EXP2_P2 :: f32(0.24023036658763885)
EXP2_P3 :: f32(0.05548068508505821)
EXP2_P4 :: f32(0.009684322401881218)
EXP2_P5 :: f32(0.0012388863833621144)
EXP2_P6 :: f32(0.00021877505059819669)

// Endpoint-pinned strictly monotonic fast log2(x) for positive finite f32.
fast_log2_f32 :: #force_inline proc "contextless" (x: f32) -> f32 {
	if x <= 0 do return -max(f32)
	bits := transmute(u32)x
	exp_val := i32((bits >> 23) & 0xFF) - 127
	mant_bits := (bits & 0x007F_FFFF) | 0x3F80_0000
	m := transmute(f32)mant_bits

	z := (m - 1.0) / (m + 1.0)
	z2 := z * z
	p := LOG2_C9
	p = LOG2_C7 + z2 * p
	p = LOG2_C5 + z2 * p
	p = LOG2_C3 + z2 * p
	p = LOG2_C1 + z2 * p
	return f32(exp_val) + z * p
}

// Endpoint-pinned monotonic fast 2^x for bounded f32 x in [-126, +127].
fast_exp2_f32 :: #force_inline proc "contextless" (x: f32) -> f32 {
	if x <= -126.0 do return 0.0
	if x >= 127.0 do return math.pow(f32(2.0), x)
	kf := math.floor(x)
	k := i32(kf)
	f := x - kf

	p := EXP2_P6
	p = EXP2_P5 + f * p
	p = EXP2_P4 + f * p
	p = EXP2_P3 + f * p
	p = EXP2_P2 + f * p
	p = EXP2_P1 + f * p
	p = EXP2_P0 + f * p

	scale_bits := u32(k + 127) << 23
	return p * (transmute(f32)scale_bits)
}

// 8-wide SIMD fast_log2 for positive finite #simd[8]f32 lanes.
fast_log2_x8 :: #force_inline proc "contextless" (vx: #simd[8]f32) -> #simd[8]f32 {
	ubits := transmute(#simd[8]u32)vx
	exp_u := simd.shr(ubits, 23) & (#simd[8]u32)(0xFF)
	exp_i := transmute(#simd[8]i32)exp_u - (#simd[8]i32)(127)
	exp_f := cast(#simd[8]f32)exp_i

	mant_bits := (ubits & (#simd[8]u32)(0x007F_FFFF)) | (#simd[8]u32)(0x3F80_0000)
	m := transmute(#simd[8]f32)mant_bits

	ones := (#simd[8]f32)(1.0)
	z := (m - ones) / (m + ones)
	z2 := z * z
	p := (#simd[8]f32)(LOG2_C9)
	p = (#simd[8]f32)(LOG2_C7) + z2 * p
	p = (#simd[8]f32)(LOG2_C5) + z2 * p
	p = (#simd[8]f32)(LOG2_C3) + z2 * p
	p = (#simd[8]f32)(LOG2_C1) + z2 * p
	return exp_f + z * p
}

// 8-wide SIMD fast_exp2 for #simd[8]f32 lanes in [-126, 0].
fast_exp2_x8 :: #force_inline proc "contextless" (vx: #simd[8]f32) -> #simd[8]f32 {
	clamped := simd.clamp(vx, (#simd[8]f32)(-126.0), (#simd[8]f32)(126.0))
	kf := simd.floor(clamped)
	ki := cast(#simd[8]i32)kf
	f := clamped - kf

	p := (#simd[8]f32)(EXP2_P6)
	p = (#simd[8]f32)(EXP2_P5) + f * p
	p = (#simd[8]f32)(EXP2_P4) + f * p
	p = (#simd[8]f32)(EXP2_P3) + f * p
	p = (#simd[8]f32)(EXP2_P2) + f * p
	p = (#simd[8]f32)(EXP2_P1) + f * p
	p = (#simd[8]f32)(EXP2_P0) + f * p

	scale_i := simd.shl(ki + (#simd[8]i32)(127), 23)
	scale_f := transmute(#simd[8]f32)(transmute(#simd[8]u32)scale_i)
	return p * scale_f
}

// Step upward by `ulps` in IEEE-754 float order for conservative bound safety.
next_up_ulps_f32 :: #force_inline proc "contextless" (x: f32, ulps: int = 2) -> f32 {
	v := x
	for _ in 0 ..< ulps {
		v = math.nextafter(v, max(f32))
	}
	return v
}

// Step toward zero (less negative) by `ulps` for conservative negative prior bounds.
next_toward_zero_ulps_f32 :: #force_inline proc "contextless" (x: f32, ulps: int = 2) -> f32 {
	if x >= 0 do return 0.0
	v := x
	for _ in 0 ..< ulps {
		v = math.nextafter(v, f32(0.0))
	}
	if v > 0 do return 0.0
	return v
}
