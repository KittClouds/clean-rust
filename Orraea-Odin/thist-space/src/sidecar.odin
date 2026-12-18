package thist_space

import "core:math"
import "core:mem"
import "core:os"
import ph "../../pharos-substrate/src"

// Compact Lorentz sidecar: [9]f16 per item at m = 8, exactly 18 bytes, rows contiguous.
// Inner products accumulate in f64; lorentz_distance_f64 is the reference mode.
//
// THSP01 pack (standard file I/O only):
//   header (64 B): magic "THSP01\0\0" | schema u16 | m u16 | row_bytes u32 | k f64 | rows u64 | BLAKE3-256
//   stamp  (64 B): evidence_baseline_rev u64 | bound_transport_rev u64 | query_cert_rev u64 |
//                  dependency_digest [32]u8 | score_contract_id u32 | reserved u32 (zero)
//   rows   (rows * 18 B)
// The digest is BLAKE3-256 of the whole file with the digest field read as zeros, so every
// header, stamp and row byte is covered. The 64-byte header cannot also hold the 60-byte stamp
// next to the digest; the stamp therefore sits in its own 64-byte block directly after it.
// sidecar_open_verified checks length, magic, schema, dimension, row size, curvature, reserved
// bytes and the digest before any row is exposed, and fails closed otherwise.

SIDECAR_M         :: 8
THSP_SCHEMA       :: u16(1)
THSP_HEADER_BYTES :: 64
THSP_STAMP_BYTES  :: 64
THSP_PREFIX_BYTES :: THSP_HEADER_BYTES + THSP_STAMP_BYTES
THSP_DIGEST_OFF   :: 32
THSP_MAGIC        :: [8]u8{'T', 'H', 'S', 'P', '0', '1', 0, 0}

Lorentz_Sidecar_F16 :: [SIDECAR_M + 1]f16
SIDECAR_ROW_BYTES :: size_of(Lorentz_Sidecar_F16)
#assert(SIDECAR_ROW_BYTES == 18)

Sidecar_Error :: enum u8 {
	None,
	IO,
	Truncated,
	Bad_Magic,
	Bad_Schema,
	Bad_Dimension,
	Bad_Row_Bytes,
	Bad_Curvature,
	Length_Mismatch,
	Bad_Reserved,
	Digest_Mismatch,
	Non_Finite,
}

Sidecar_View :: struct {
	data:      []u8,
	rows:      []Lorentz_Sidecar_F16,
	k:         f64,
	m:         int,
	stamp:     Three_Cursor_Stamp,
	digest:    [32]u8,
	allocator: mem.Allocator,
}

sidecar_encode :: proc "contextless" (v: ^Vec) -> (r: Lorentz_Sidecar_F16) {
	for i in 0 ..< SIDECAR_M + 1 do r[i] = f16(f32(v[i]))
	return r
}

// <q, x>_L with an f64 query and an f16 row, accumulated in f64.
lorentz_inner_f16 :: #force_inline proc "contextless" (q: ^Vec, x: ^Lorentz_Sidecar_F16) -> f64 {
	s := -q[0] * f64(x[0])
	for i in 1 ..< SIDECAR_M + 1 do s += q[i] * f64(x[i])
	return s
}

sidecar_dot :: lorentz_inner_f16

lorentz_inner_f16_pair :: #force_inline proc "contextless" (a, b: ^Lorentz_Sidecar_F16) -> f64 {
	s := -f64(a[0]) * f64(b[0])
	for i in 1 ..< SIDECAR_M + 1 do s += f64(a[i]) * f64(b[i])
	return s
}

lorentz_distance_f16 :: proc "contextless" (q: ^Vec, x: ^Lorentz_Sidecar_F16, k: f64) -> f64 {
	return math.acosh(max(1.0, -lorentz_inner_f16(q, x))) / k
}

lorentz_distance_f64 :: proc "contextless" (a, b: ^Vec, k: f64) -> f64 {
	return math.acosh(max(1.0, -lorentz_inner(a, b, SIDECAR_M + 1))) / k
}

@(private)
put_u16 :: #force_inline proc "contextless" (b: []u8, off: int, v: u16) {
	b[off] = u8(v)
	b[off + 1] = u8(v >> 8)
}
@(private)
put_u32 :: #force_inline proc "contextless" (b: []u8, off: int, v: u32) {
	for i in 0 ..< 4 do b[off + i] = u8(v >> uint(8 * i))
}
@(private)
put_u64 :: #force_inline proc "contextless" (b: []u8, off: int, v: u64) {
	for i in 0 ..< 8 do b[off + i] = u8(v >> uint(8 * i))
}
@(private)
get_u16 :: #force_inline proc "contextless" (b: []u8, off: int) -> u16 {
	return u16(b[off]) | u16(b[off + 1]) << 8
}
@(private)
get_u32 :: #force_inline proc "contextless" (b: []u8, off: int) -> (v: u32) {
	for i in 0 ..< 4 do v |= u32(b[off + i]) << uint(8 * i)
	return v
}
@(private)
get_u64 :: #force_inline proc "contextless" (b: []u8, off: int) -> (v: u64) {
	for i in 0 ..< 8 do v |= u64(b[off + i]) << uint(8 * i)
	return v
}

@(private)
thsp_digest :: proc "contextless" (b: []u8) -> [32]u8 {
	saved: [32]u8
	for i in 0 ..< 32 {
		saved[i] = b[THSP_DIGEST_OFF + i]
		b[THSP_DIGEST_OFF + i] = 0
	}
	d := ph.blake3_hash(b)
	for i in 0 ..< 32 do b[THSP_DIGEST_OFF + i] = saved[i]
	return d
}

// Serialize rows into a THSP01 image (allocated with `allocator`).
sidecar_pack :: proc(rows: []Lorentz_Sidecar_F16, k: f64, stamp: Three_Cursor_Stamp, allocator := context.allocator) -> ([]u8, Sidecar_Error) {
	if !(k > 0) || !is_finite_f64(k) do return nil, .Bad_Curvature
	total := THSP_PREFIX_BYTES + len(rows) * SIDECAR_ROW_BYTES
	b := make([]u8, total, allocator)
	magic := THSP_MAGIC
	for i in 0 ..< 8 do b[i] = magic[i]
	put_u16(b, 8, THSP_SCHEMA)
	put_u16(b, 10, SIDECAR_M)
	put_u32(b, 12, SIDECAR_ROW_BYTES)
	put_u64(b, 16, transmute(u64)k)
	put_u64(b, 24, u64(len(rows)))
	s := THSP_HEADER_BYTES
	put_u64(b, s + 0, stamp.evidence_baseline_rev)
	put_u64(b, s + 8, stamp.bound_transport_rev)
	put_u64(b, s + 16, stamp.query_cert_rev)
	for i in 0 ..< 32 do b[s + 24 + i] = stamp.dependency_digest[i]
	put_u32(b, s + 56, stamp.score_contract_id)
	put_u32(b, s + 60, 0)
	if len(rows) > 0 {
		src := mem.slice_to_bytes(rows)
		copy(b[THSP_PREFIX_BYTES:], src)
	}
	d := thsp_digest(b)
	for i in 0 ..< 32 do b[THSP_DIGEST_OFF + i] = d[i]
	return b, .None
}

// Validate an image in place. On success `view` aliases `b` (ownership passes to the view).
sidecar_validate_bytes :: proc(b: []u8, view: ^Sidecar_View) -> Sidecar_Error {
	view^ = {}
	if len(b) < THSP_PREFIX_BYTES do return .Truncated
	magic := THSP_MAGIC
	for i in 0 ..< 8 do if b[i] != magic[i] do return .Bad_Magic
	if get_u16(b, 8) != THSP_SCHEMA do return .Bad_Schema
	if get_u16(b, 10) != SIDECAR_M do return .Bad_Dimension
	if get_u32(b, 12) != SIDECAR_ROW_BYTES do return .Bad_Row_Bytes
	k := transmute(f64)get_u64(b, 16)
	if !(k > 0) || !is_finite_f64(k) do return .Bad_Curvature
	rows := get_u64(b, 24)
	payload := u64(len(b) - THSP_PREFIX_BYTES)
	if rows > payload / SIDECAR_ROW_BYTES do return .Truncated
	if rows * SIDECAR_ROW_BYTES != payload do return .Length_Mismatch
	s := THSP_HEADER_BYTES
	if get_u32(b, s + 60) != 0 do return .Bad_Reserved
	want: [32]u8
	for i in 0 ..< 32 do want[i] = b[THSP_DIGEST_OFF + i]
	if thsp_digest(b) != want do return .Digest_Mismatch
	view.data = b
	view.k = k
	view.m = SIDECAR_M
	view.digest = want
	view.stamp.evidence_baseline_rev = get_u64(b, s + 0)
	view.stamp.bound_transport_rev = get_u64(b, s + 8)
	view.stamp.query_cert_rev = get_u64(b, s + 16)
	for i in 0 ..< 32 do view.stamp.dependency_digest[i] = b[s + 24 + i]
	view.stamp.score_contract_id = get_u32(b, s + 56)
	if rows > 0 {
		view.rows = ([^]Lorentz_Sidecar_F16)(&b[THSP_PREFIX_BYTES])[:int(rows)]
	}
	return .None
}

sidecar_write :: proc(path: string, image: []u8) -> Sidecar_Error {
	if os.write_entire_file(path, image) != nil do return .IO
	return .None
}

// Standard file I/O; nothing is exposed before every check has passed.
sidecar_open_verified :: proc(path: string, view: ^Sidecar_View, allocator := context.allocator) -> Sidecar_Error {
	view^ = {}
	data, err := os.read_entire_file(path, allocator)
	if err != nil do return .IO
	e := sidecar_validate_bytes(data, view)
	if e != .None {
		delete(data, allocator)
		view^ = {}
		return e
	}
	view.allocator = allocator
	return .None
}

sidecar_close :: proc(view: ^Sidecar_View) {
	if view.data != nil do delete(view.data, view.allocator)
	view^ = {}
}

// ================================================================ Sprint 2 (Lock 1): THSP02
//
// Spatial-only [8]f16 rows (16 B/item), direct single-round binary64 -> binary16 encoding,
// on-manifold time reconstruction x0 = sqrt(1 + |x_sp|^2) in f64, and the tangent-cancelled
// asymmetric enclosure (e = x_sp - x~, |e_j| <= delta_j = ulp16(x~_j)/2, r_j = q0 x~_j/x^0 - q_j):
//   Q^ - sum |r_j| delta_j  <=  Q  <=  Q^ + sum |r_j| delta_j + q0 |delta|^2 / (2 max(1, x^0 - |delta|))
// with Q^ - 1 = ((|q_sp - x~|^2 - ((|q_sp|^2 - |x~|^2)/(q0 + x^0))^2) / 2, widened by eta_f64.
// THSP01 ([9]f16) above is kept only so THSP02 readers can be shown to refuse it.

THSP02_SCHEMA     :: u16(2)
THSP02_MAGIC      :: [8]u8{'T', 'H', 'S', 'P', '0', '2', 0, 0}
Sidecar_Row16     :: [SIDECAR_M]u16
SIDECAR16_ROW_BYTES :: size_of(Sidecar_Row16)
#assert(SIDECAR16_ROW_BYTES == 16)
F16_MAX :: 65504.0

// Direct round-to-nearest-even binary64 -> binary16 from the bit fields. Signed zero is kept.
f64_to_f16_rne :: proc "contextless" (x: f64) -> (u16, Sidecar_Error) {
	b := transmute(u64)x
	sign := u16((b >> 63) << 15)
	er := int((b >> 52) & 0x7ff)
	frac := b & ((u64(1) << 52) - 1)
	if er == 0x7ff do return 0, .Non_Finite
	if er == 0 && frac == 0 do return sign, .None
	if abs(x) > F16_MAX do return 0, .Non_Finite
	M: u64
	E: int // |x| = M * 2^(E - 52), M in [2^52, 2^53) for normal inputs
	if er == 0 {
		// binary64 subnormal: far below half the smallest binary16 subnormal
		return sign, .None
	}
	M = frac | (u64(1) << 52)
	E = er - 1023
	if E >= -14 {
		shift := u64(42)
		q := M >> shift
		rem := M & ((u64(1) << shift) - 1)
		half := u64(1) << (shift - 1)
		if rem > half || (rem == half && (q & 1) == 1) do q += 1
		if q == (u64(1) << 11) {
			q >>= 1
			E += 1
		}
		if E > 15 do return 0, .Non_Finite
		return sign | u16(E + 15) << 10 | u16(q & 0x3ff), .None
	}
	shift := u64(28 - E) // value in units of 2^-24 is M * 2^-(shift)
	if shift >= 64 do return sign, .None
	q := M >> shift
	rem := M & ((u64(1) << shift) - 1)
	half := u64(1) << (shift - 1)
	if rem > half || (rem == half && (q & 1) == 1) do q += 1
	return sign | u16(q), .None // q == 1024 becomes the smallest normal, as the format requires
}

// Exact binary16 -> binary64 decode (finite inputs only; callers store finite values).
f16_bits_to_f64 :: #force_inline proc "contextless" (h: u16) -> f64 {
	e := int((h >> 10) & 0x1f)
	f := f64(h & 0x3ff)
	v: f64
	if e == 0 {
		v = f * (1.0 / 16777216.0) // 2^-24
	} else {
		v = (1024.0 + f) * pow2_f64(e - 25)
	}
	return (h >> 15) != 0 ? -v : v
}

// Half ulp of an encoded finite value: 2^-25 for subnormals, 2^(e-26) for exponent field e in 1..30.
f16_half_ulp :: #force_inline proc "contextless" (h: u16) -> f64 {
	e := int((h >> 10) & 0x1f)
	return e == 0 ? (1.0 / 33554432.0) : pow2_f64(e - 26)
}

sidecar16_encode :: proc "contextless" (x: ^Vec) -> (r: Sidecar_Row16, err: Sidecar_Error) {
	for j in 0 ..< SIDECAR_M {
		r[j] = f64_to_f16_rne(x[1 + j]) or_return
	}
	return r, .None
}

// Cancellation-free Q - 1 for two on-manifold points given by spatial coordinates.
@(private)
qm1_spatial :: #force_inline proc "contextless" (qs: ^[SIDECAR_M]f64, q0: f64, xs: ^[SIDECAR_M]f64, x0: f64) -> (qm1: f64, A: f64, B: f64) {
	nq, nx, dd := 0.0, 0.0, 0.0
	for j in 0 ..< SIDECAR_M {
		nq += qs[j] * qs[j]
		nx += xs[j] * xs[j]
		d := qs[j] - xs[j]
		dd += d * d
	}
	t := (nq - nx) / (q0 + x0)
	return 0.5 * (dd - t * t), dd, (nq + nx) / (q0 + x0) * ((nq + nx) / (q0 + x0))
}

Sidecar_Query :: struct {
	sp: [SIDECAR_M]f64,
	q0: f64,
}

sidecar_query_from :: proc "contextless" (v: ^Vec) -> (q: Sidecar_Query) {
	n := 0.0
	for j in 0 ..< SIDECAR_M {
		q.sp[j] = v[1 + j]
		n += q.sp[j] * q.sp[j]
	}
	q.q0 = math.sqrt(1 + n)
	return q
}

ETA_TERMS :: 4 * SIDECAR_M + 16

// Interval [lo, hi] containing the exact Q = -<q, x>_L of the original point x whose spatial
// coordinates round to `row`, plus the point estimate Q^.
sidecar_interval_dot :: proc "contextless" (q: ^Sidecar_Query, row: ^Sidecar_Row16) -> (Qhat, lo, hi: f64) {
	xs: [SIDECAR_M]f64
	dl: [SIDECAR_M]f64
	nx, nd := 0.0, 0.0
	for j in 0 ..< SIDECAR_M {
		xs[j] = f16_bits_to_f64(row[j])
		dl[j] = f16_half_ulp(row[j])
		nx += xs[j] * xs[j]
		nd += dl[j] * dl[j]
	}
	x0 := math.sqrt(1 + nx)
	qm1, A, B := qm1_spatial(&q.sp, q.q0, &xs, x0)
	L1 := 0.0
	for j in 0 ..< SIDECAR_M {
		r := q.q0 * xs[j] / x0 - q.sp[j]
		L1 += abs(r) * dl[j]
	}
	xlo := max(1.0, x0 - math.sqrt(nd))
	R2 := q.q0 * nd / (2 * xlo)
	g := gamma_n(ETA_TERMS)
	eta := g * (A + B + L1 + R2 + abs(qm1)) + 4 * U64_ROUNDOFF
	Qhat = 1 + qm1
	lo = max(1.0, Qhat - L1 - eta)
	hi = Qhat + L1 + R2 + eta
	return Qhat, lo, hi
}

// Reference Q in f64 against the original coordinates (cancellation-free form).
sidecar_reference_q :: proc "contextless" (q: ^Sidecar_Query, x: ^Vec) -> f64 {
	xs: [SIDECAR_M]f64
	nx := 0.0
	for j in 0 ..< SIDECAR_M {
		xs[j] = x[1 + j]
		nx += xs[j] * xs[j]
	}
	qm1, _, _ := qm1_spatial(&q.sp, q.q0, &xs, math.sqrt(1 + nx))
	return 1 + qm1
}

MAX_TOPK :: 16

Topk_Result :: struct {
	k:            int,
	ids:          [MAX_TOPK]i32,
	q:            [MAX_TOPK]f64,
	rerank_count: int,
	violations:   int, // reference Q outside [lo, hi] (counted when check_enclosure is set)
}

// Two-stage certified exact top-k. Stage 1 brackets every row and keeps the k-th smallest upper
// bound; stage 2 re-ranks only rows with lo <= that bound in f64 (ties by smaller row id).
// `scratch` must hold len(rows) entries; nothing is allocated.
sidecar_search_certified_topk :: proc "contextless" (q: ^Sidecar_Query, rows: []Sidecar_Row16, exact: []Vec, k: int, scratch: []f64, check_enclosure: bool) -> (res: Topk_Result) {
	kk := min(k, MAX_TOPK, len(rows))
	res.k = kk
	if kk <= 0 do return res
	his: [MAX_TOPK]f64
	nh := 0
	for i in 0 ..< len(rows) {
		_, lo, hi := sidecar_interval_dot(q, &rows[i])
		scratch[i] = lo
		if check_enclosure {
			qr := sidecar_reference_q(q, &exact[i])
			if !(qr >= lo && qr <= hi) do res.violations += 1
		}
		// keep the kk smallest upper bounds (insertion into a sorted fixed array)
		if nh < kk || hi < his[nh - 1] {
			p := nh < kk ? nh : kk - 1
			for p > 0 && his[p - 1] > hi {
				his[p] = his[p - 1]
				p -= 1
			}
			his[p] = hi
			if nh < kk do nh += 1
		}
	}
	T := his[kk - 1]
	n := 0
	for i in 0 ..< len(rows) {
		if scratch[i] > T do continue
		n += 1
		qr := sidecar_reference_q(q, &exact[i])
		id := i32(i)
		// insert into the running exact top-kk
		cnt := min(n - 1, kk)
		if cnt == kk && !(qr < res.q[kk - 1] || (qr == res.q[kk - 1] && id < res.ids[kk - 1])) do continue
		p := cnt < kk ? cnt : kk - 1
		for p > 0 && (res.q[p - 1] > qr || (res.q[p - 1] == qr && res.ids[p - 1] > id)) {
			res.q[p] = res.q[p - 1]
			res.ids[p] = res.ids[p - 1]
			p -= 1
		}
		res.q[p] = qr
		res.ids[p] = id
	}
	res.rerank_count = n
	return res
}

// Serialize THSP02: 64 B header + 64 B stamp block + rows ([8]u16), digest over the file with the
// digest field zeroed.
sidecar16_pack :: proc(rows: []Sidecar_Row16, k: f64, stamp: Three_Cursor_Stamp, allocator := context.allocator) -> ([]u8, Sidecar_Error) {
	if !(k > 0) || !is_finite_f64(k) do return nil, .Bad_Curvature
	total := THSP_PREFIX_BYTES + len(rows) * SIDECAR16_ROW_BYTES
	b := make([]u8, total, allocator)
	magic := THSP02_MAGIC
	for i in 0 ..< 8 do b[i] = magic[i]
	put_u16(b, 8, THSP02_SCHEMA)
	put_u16(b, 10, SIDECAR_M)
	put_u32(b, 12, SIDECAR16_ROW_BYTES)
	put_u64(b, 16, transmute(u64)k)
	put_u64(b, 24, u64(len(rows)))
	s := THSP_HEADER_BYTES
	put_u64(b, s + 0, stamp.evidence_baseline_rev)
	put_u64(b, s + 8, stamp.bound_transport_rev)
	put_u64(b, s + 16, stamp.query_cert_rev)
	for i in 0 ..< 32 do b[s + 24 + i] = stamp.dependency_digest[i]
	put_u32(b, s + 56, stamp.score_contract_id)
	put_u32(b, s + 60, 0)
	if len(rows) > 0 do copy(b[THSP_PREFIX_BYTES:], mem.slice_to_bytes(rows))
	d := thsp_digest(b)
	for i in 0 ..< 32 do b[THSP_DIGEST_OFF + i] = d[i]
	return b, .None
}

Sidecar16_View :: struct {
	data:      []u8,
	rows:      []Sidecar_Row16,
	k:         f64,
	stamp:     Three_Cursor_Stamp,
	digest:    [32]u8,
	allocator: mem.Allocator,
}

sidecar16_validate_bytes :: proc(b: []u8, view: ^Sidecar16_View) -> Sidecar_Error {
	view^ = {}
	if len(b) < THSP_PREFIX_BYTES do return .Truncated
	magic := THSP02_MAGIC
	for i in 0 ..< 8 do if b[i] != magic[i] do return .Bad_Magic
	if get_u16(b, 8) != THSP02_SCHEMA do return .Bad_Schema
	if get_u16(b, 10) != SIDECAR_M do return .Bad_Dimension
	if get_u32(b, 12) != SIDECAR16_ROW_BYTES do return .Bad_Row_Bytes
	k := transmute(f64)get_u64(b, 16)
	if !(k > 0) || !is_finite_f64(k) do return .Bad_Curvature
	rows := get_u64(b, 24)
	payload := u64(len(b) - THSP_PREFIX_BYTES)
	if rows > payload / SIDECAR16_ROW_BYTES do return .Truncated
	if rows * SIDECAR16_ROW_BYTES != payload do return .Length_Mismatch
	s := THSP_HEADER_BYTES
	if get_u32(b, s + 60) != 0 do return .Bad_Reserved
	want: [32]u8
	for i in 0 ..< 32 do want[i] = b[THSP_DIGEST_OFF + i]
	if thsp_digest(b) != want do return .Digest_Mismatch
	// every stored half must be finite (no Inf/NaN patterns)
	for off := THSP_PREFIX_BYTES; off < len(b); off += 2 {
		if (get_u16(b, off) >> 10) & 0x1f == 0x1f do return .Non_Finite
	}
	view.data = b
	view.k = k
	view.digest = want
	view.stamp.evidence_baseline_rev = get_u64(b, s + 0)
	view.stamp.bound_transport_rev = get_u64(b, s + 8)
	view.stamp.query_cert_rev = get_u64(b, s + 16)
	for i in 0 ..< 32 do view.stamp.dependency_digest[i] = b[s + 24 + i]
	view.stamp.score_contract_id = get_u32(b, s + 56)
	if rows > 0 do view.rows = ([^]Sidecar_Row16)(&b[THSP_PREFIX_BYTES])[:int(rows)]
	return .None
}

sidecar16_open_verified :: proc(path: string, view: ^Sidecar16_View, allocator := context.allocator) -> Sidecar_Error {
	view^ = {}
	data, err := os.read_entire_file(path, allocator)
	if err != nil do return .IO
	e := sidecar16_validate_bytes(data, view)
	if e != .None {
		delete(data, allocator)
		view^ = {}
		return e
	}
	view.allocator = allocator
	return .None
}

sidecar16_close :: proc(view: ^Sidecar16_View) {
	if view.data != nil do delete(view.data, view.allocator)
	view^ = {}
}
