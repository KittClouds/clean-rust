package eye_arith

import "core:math/bits"
import "core:simd"
import "core:strings"
import "core:fmt"

BIG_LIMBS :: 10
MAX_DOT_DIM :: 768

Arithmetic_Error :: enum u8 {
	None,
	Non_Finite_Input,
	Width_Overflow,
	Length_Mismatch,
	Dimension_Too_Large,
}

// Exact score on the 2^-298 binary32 product grid, signed two's-complement.
Fixed_640 :: struct #align(64) {
	limbs: [BIG_LIMBS]u64,
}

// Positive and negative products accumulate independently, then one subtraction closes the sum.
Carry_Save_640 :: struct #align(64) {
	pos: [BIG_LIMBS]u64,
	neg: [BIG_LIMBS]u64,
}

F32_Dyadic :: struct {
	mantissa: u64,
	shift:    u32,
	negative: bool,
}

decode_f32_bits :: proc "contextless" (raw: u32) -> (F32_Dyadic, Arithmetic_Error) {
	exponent := (raw >> 23) & 0xff
	fraction := raw & 0x007f_ffff
	if exponent == 0xff {
		return {}, .Non_Finite_Input
	}
	if exponent == 0 {
		return F32_Dyadic{mantissa = u64(fraction), shift = 0, negative = (raw >> 31) != 0}, .None
	}
	return F32_Dyadic{
		mantissa = u64(0x0080_0000 | fraction),
		shift = exponent - 1,
		negative = (raw >> 31) != 0,
	}, .None
}

add_word :: proc "contextless" (dst: ^[BIG_LIMBS]u64, at: int, value: u64) -> bool {
	if value == 0 {
		return true
	}
	if at < 0 || at >= BIG_LIMBS {
		return false
	}
	sum, carry := bits.add_u64(dst[at], value, 0)
	dst[at] = sum
	i := at + 1
	for carry != 0 && i < BIG_LIMBS {
		sum, carry = bits.add_u64(dst[i], 0, carry)
		dst[i] = sum
		i += 1
	}
	return carry == 0
}

add_product_to :: proc "contextless" (dst: ^[BIG_LIMBS]u64, product: u64, shift: u32) -> bool {
	if product == 0 {
		return true
	}
	word := int(shift / 64)
	bit := shift % 64
	if word >= BIG_LIMBS {
		return false
	}
	lo := product << bit
	hi := u64(0)
	if bit != 0 {
		hi = product >> (64 - bit)
	}
	sum, carry := bits.add_u64(dst[word], lo, 0)
	dst[word] = sum
	if word + 1 >= BIG_LIMBS {
		return hi == 0 && carry == 0
	}
	sum, carry = bits.add_u64(dst[word + 1], hi, carry)
	dst[word + 1] = sum
	i := word + 2
	for carry != 0 && i < BIG_LIMBS {
		sum, carry = bits.add_u64(dst[i], 0, carry)
		dst[i] = sum
		i += 1
	}
	return carry == 0
}

accumulate_f32_product :: proc "contextless" (acc: ^Carry_Save_640, a_bits, b_bits: u32) -> Arithmetic_Error {
	a, ea := decode_f32_bits(a_bits)
	if ea != .None {
		return ea
	}
	b, eb := decode_f32_bits(b_bits)
	if eb != .None {
		return eb
	}
	product := a.mantissa * b.mantissa
	if product == 0 {
		return .None
	}
	shift := a.shift + b.shift
	dst := &acc.pos
	if a.negative != b.negative {
		dst = &acc.neg
	}
	if !add_product_to(dst, product, shift) {
		return .Width_Overflow
	}
	return .None
}

cmp_unsigned_640 :: proc "contextless" (a, b: [BIG_LIMBS]u64) -> int {
	for i := BIG_LIMBS - 1; i >= 0; i -= 1 {
		if a[i] < b[i] {
			return -1
		}
		if a[i] > b[i] {
			return 1
		}
	}
	return 0
}

subtract_unsigned_640 :: proc "contextless" (a, b: [BIG_LIMBS]u64) -> [BIG_LIMBS]u64 {
	out: [BIG_LIMBS]u64
	borrow := u64(0)
	for i := 0; i < BIG_LIMBS; i += 1 {
		out[i], borrow = bits.sub_u64(a[i], b[i], borrow)
	}
	return out
}

twos_complement_640 :: proc "contextless" (a: [BIG_LIMBS]u64) -> [BIG_LIMBS]u64 {
	out: [BIG_LIMBS]u64
	carry := u64(1)
	for i := 0; i < BIG_LIMBS; i += 1 {
		out[i], carry = bits.add_u64(~a[i], 0, carry)
	}
	return out
}

finalize :: proc "contextless" (acc: Carry_Save_640) -> (Fixed_640, Arithmetic_Error) {
	order := cmp_unsigned_640(acc.pos, acc.neg)
	if order == 0 {
		return Fixed_640{}, .None
	}
	if order > 0 {
		return Fixed_640{limbs = subtract_unsigned_640(acc.pos, acc.neg)}, .None
	}
	mag := subtract_unsigned_640(acc.neg, acc.pos)
	return Fixed_640{limbs = twos_complement_640(mag)}, .None
}

dot_f32_bits :: proc "contextless" (a, b: []u32) -> (Fixed_640, Arithmetic_Error) {
	if len(a) != len(b) {
		return {}, .Length_Mismatch
	}
	if len(a) > MAX_DOT_DIM {
		return {}, .Dimension_Too_Large
	}
	acc: Carry_Save_640
	for i := 0; i < len(a); i += 1 {
		err := accumulate_f32_product(&acc, a[i], b[i])
		if err != .None {
			return {}, err
		}
	}
	return finalize(acc)
}

fixed_is_negative :: proc "contextless" (x: Fixed_640) -> bool {
	return (x.limbs[BIG_LIMBS - 1] >> 63) != 0
}

fixed_is_zero :: proc "contextless" (x: Fixed_640) -> bool {
	for limb in x.limbs {
		if limb != 0 {
			return false
		}
	}
	return true
}

highest_bit_640 :: proc "contextless" (mag: [BIG_LIMBS]u64) -> int {
	for i := BIG_LIMBS - 1; i >= 0; i -= 1 {
		if mag[i] != 0 {
			return i*64 + 63 - int(bits.leading_zeros(mag[i]))
		}
	}
	return -1
}

low_bits_nonzero :: proc "contextless" (mag: [BIG_LIMBS]u64, count: int) -> bool {
	if count <= 0 {
		return false
	}
	full := min(count / 64, BIG_LIMBS)
	for i := 0; i < full; i += 1 {
		if mag[i] != 0 {
			return true
		}
	}
	rem := count % 64
	if rem > 0 && full < BIG_LIMBS {
		mask := (u64(1) << u64(rem)) - 1
		return (mag[full] & mask) != 0
	}
	return false
}

bit_at_640 :: proc "contextless" (mag: [BIG_LIMBS]u64, bit: int) -> bool {
	if bit < 0 || bit >= BIG_LIMBS*64 {
		return false
	}
	return ((mag[bit / 64] >> u64(bit % 64)) & 1) != 0
}

round_shift_640 :: proc "contextless" (mag: [BIG_LIMBS]u64, shift: int) -> u64 {
	if shift >= BIG_LIMBS*64 {
		return 0
	}
	word := shift / 64
	bit := shift % 64
	out := mag[word] >> u64(bit)
	if bit != 0 && word + 1 < BIG_LIMBS {
		out |= mag[word + 1] << u64(64 - bit)
	}
	if shift > 0 {
		guard := bit_at_640(mag, shift - 1)
		sticky := low_bits_nonzero(mag, shift - 1)
		if guard && (sticky || (out & 1) != 0) {
			out += 1
		}
	}
	return out
}

round_to_f32_bits :: proc "contextless" (x: Fixed_640) -> u32 {
	negative := fixed_is_negative(x)
	mag := x.limbs
	if negative {
		mag = twos_complement_640(mag)
	}
	h := highest_bit_640(mag)
	if h < 0 {
		return 0
	}
	sign := u32(0)
	if negative {
		sign = 0x8000_0000
	}
	if h < 172 {
		sig := round_shift_640(mag, 149)
		if sig >= 0x0080_0000 {
			return sign | 0x0080_0000
		}
		return sign | u32(sig)
	}
	sig := round_shift_640(mag, h-23)
	exponent := h - 171
	if sig >= 0x0100_0000 {
		sig >>= 1
		exponent += 1
	}
	if exponent >= 255 {
		return sign | 0x7f80_0000
	}
	return sign | (u32(exponent) << 23) | (u32(sig) & 0x007f_ffff)
}

fixed_hex :: proc (x: Fixed_640) -> string {
	b: strings.Builder
	strings.builder_init(&b)
	for i := BIG_LIMBS - 1; i >= 0; i -= 1 {
		fmt.sbprintf(&b, "%016x", x.limbs[i])
	}
	return strings.to_string(b)
}

f64_is_finite_bits :: proc "contextless" (x: f64) -> bool {
	return ((transmute(u64)x >> 52) & 0x7ff) != 0x7ff
}

f64_next_up :: proc "contextless" (x: f64) -> f64 {
	if !f64_is_finite_bits(x) {
		return x
	}
	if x == 0.0 {
		return transmute(f64)u64(1)
	}
	u := transmute(u64)x
	if (u >> 63) == 0 {
		return transmute(f64)(u + 1)
	}
	return transmute(f64)(u - 1)
}

f64_next_down :: proc "contextless" (x: f64) -> f64 {
	if !f64_is_finite_bits(x) {
		return x
	}
	if x == 0.0 {
		return transmute(f64)u64(0x8000_0000_0000_0001)
	}
	u := transmute(u64)x
	if (u >> 63) == 0 {
		return transmute(f64)(u - 1)
	}
	return transmute(f64)(u + 1)
}

Interval_F64 :: struct {
	lo: f64,
	hi: f64,
}

interval_valid :: proc "contextless" (x: Interval_F64) -> bool {
	return f64_is_finite_bits(x.lo) && f64_is_finite_bits(x.hi) && x.lo <= x.hi
}

interval_add :: proc "contextless" (a, b: Interval_F64) -> Interval_F64 {
	if !interval_valid(a) || !interval_valid(b) {
		nan := transmute(f64)u64(0x7ff8_0000_0000_0000)
		return Interval_F64{lo = nan, hi = nan}
	}
	if a.lo == 0 && a.hi == 0 {
		return b
	}
	if b.lo == 0 && b.hi == 0 {
		return a
	}
	return Interval_F64{lo = f64_next_down(a.lo + b.lo), hi = f64_next_up(a.hi + b.hi)}
}

interval_sub :: proc "contextless" (a, b: Interval_F64) -> Interval_F64 {
	if !interval_valid(a) || !interval_valid(b) {
		nan := transmute(f64)u64(0x7ff8_0000_0000_0000)
		return Interval_F64{lo = nan, hi = nan}
	}
	if a.lo == a.hi && b.lo == b.hi && a.lo == b.lo {
		return Interval_F64{}
	}
	return Interval_F64{lo = f64_next_down(a.lo - b.hi), hi = f64_next_up(a.hi - b.lo)}
}

// Error-free product residual uses the compiler's fused SIMD operation; one outward step
// around the reconstruction encloses the exact product without changing MXCSR.
product_interval :: proc "contextless" (a, b: f64) -> Interval_F64 {
	if a == 0 || b == 0 {
		return Interval_F64{}
	}
	if !f64_is_finite_bits(a) || !f64_is_finite_bits(b) {
		nan := transmute(f64)u64(0x7ff8_0000_0000_0000)
		return Interval_F64{lo = nan, hi = nan}
	}
	p := a * b
	if !f64_is_finite_bits(p) {
		nan := transmute(f64)u64(0x7ff8_0000_0000_0000)
		return Interval_F64{lo = nan, hi = nan}
	}
	va := simd.f64x4(a)
	vb := simd.f64x4(b)
	vc := simd.f64x4(-p)
	err := simd.extract(simd.fused_mul_add(va, vb, vc), 0)
	if !f64_is_finite_bits(err) {
		nan := transmute(f64)u64(0x7ff8_0000_0000_0000)
		return Interval_F64{lo = nan, hi = nan}
	}
	r := p + err
	if !f64_is_finite_bits(r) {
		nan := transmute(f64)u64(0x7ff8_0000_0000_0000)
		return Interval_F64{lo = nan, hi = nan}
	}
	return Interval_F64{lo = f64_next_down(r), hi = f64_next_up(r)}
}

interval_mul :: proc "contextless" (a, b: Interval_F64) -> Interval_F64 {
	if !interval_valid(a) || !interval_valid(b) {
		nan := transmute(f64)u64(0x7ff8_0000_0000_0000)
		return Interval_F64{lo = nan, hi = nan}
	}
	if (a.lo == 0 && a.hi == 0) || (b.lo == 0 && b.hi == 0) {
		return Interval_F64{}
	}
	p0 := product_interval(a.lo, b.lo)
	p1 := product_interval(a.lo, b.hi)
	p2 := product_interval(a.hi, b.lo)
	p3 := product_interval(a.hi, b.hi)
	if !interval_valid(p0) || !interval_valid(p1) || !interval_valid(p2) || !interval_valid(p3) {
		nan := transmute(f64)u64(0x7ff8_0000_0000_0000)
		return Interval_F64{lo = nan, hi = nan}
	}
	lo := min(p0.lo, p1.lo, p2.lo, p3.lo)
	hi := max(p0.hi, p1.hi, p2.hi, p3.hi)
	return Interval_F64{lo = lo, hi = hi}
}

// A strict order is accepted only when the outward intervals clear one binary32 ULP.
strict_rn32_order_guard :: proc "contextless" (a, b: Interval_F64) -> bool {
	if !interval_valid(a) || !interval_valid(b) {
		return false
	}
	max_abs := max(abs(a.lo), abs(a.hi), abs(b.lo), abs(b.hi))
	max_f32 := f64(transmute(f32)u32(0x7f7f_ffff))
	if max_abs >= max_f32 {
		return false
	}
	rounded := f32(max_abs)
	bits32 := transmute(u32)rounded
	exponent := (bits32 >> 23) & 0xff
	ulp_exp := u64(874)
	if exponent > 0 {
		ulp_exp = u64(exponent + 873)
	}
	ulp := transmute(f64)(ulp_exp << 52)
	return (a.lo - b.hi) > ulp
}

// Fused four-lane dot is used for ordinary interval estimates; certified exact decisions
// still fall back to Fixed_640 when the one-ULP separation test is inconclusive.
simd_dot4_f64 :: proc "contextless" (a, b: [4]f64) -> f64 {
	va := simd.f64x4{a[0], a[1], a[2], a[3]}
	vb := simd.f64x4{b[0], b[1], b[2], b[3]}
	prod := simd.fused_mul_add(va, vb, simd.f64x4(0.0))
	return (simd.extract(prod, 0) + simd.extract(prod, 1)) + (simd.extract(prod, 2) + simd.extract(prod, 3))
}

Gear_Mode :: enum u8 {
	Iron_Exact = 0,
	Razor_Conformal = 1,
}

Razor_Stamp :: struct {
	calibration_id: u64,
	threshold_bits: u64,
}

Exact_Zero :: struct {}
Log_Score :: struct {lo, hi: f64}
Unresolved :: struct {reason: u8}
Inapplicable :: struct {reason: u8}
Distance_Obs :: union #no_nil {
	Exact_Zero,
	Interval_F64,
	Log_Score,
	Fixed_640,
	Unresolved,
	Inapplicable,
}

