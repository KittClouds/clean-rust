package ntt_cli

import "core:fmt"
import "core:strings"
import ntt "../src"

// One chain of calls with every input and output written down, for the Python verifier to redo from scratch.

list :: proc(b: ^strings.Builder, name: string, a: []$T) {
	fmt.sbprintf(b, ", \"%s\": [", name)
	for v, i in a { if i > 0 { strings.write_byte(b, ',') }; fmt.sbprint(b, v) }
	strings.write_byte(b, ']')
}

hex :: proc(b: ^strings.Builder, name: string, negative: bool, words: []u64) {
	fmt.sbprintf(b, ", \"%s\": \"%s0x0", name, "-" if negative else "")
	#reverse for w in words { fmt.sbprintf(b, "%016x", w) }
	strings.write_byte(b, '"')
}

Tour :: struct { b: ^strings.Builder, receipts: [dynamic]ntt.Ntt_Receipt_64 }

begin :: proc(t: ^Tour, op: string, r: ntt.Ntt_Receipt_64) {
	fmt.sbprintf(t.b, "%s\n    {{\"op\": \"%s\", \"status\": \"%v\"", "," if len(t.receipts) > 0 else "", op, r.status)
	append(&t.receipts, r)
}
end :: proc(t: ^Tour) { strings.write_byte(t.b, '}') }

tour :: proc(b: ^strings.Builder) -> [dynamic]ntt.Ntt_Receipt_64 {
	t := Tour{b = b, receipts = make([dynamic]ntt.Ntt_Receipt_64)}
	c := must_ctx(13)
	defer ntt.ctx_destroy(&c)
	rng := Rng{0x70}
	x, y, y2: [512]i64
	z: [512]i128

	conv :: proc(t: ^Tour, c: ^ntt.Ctx, z: []i128, x, y: []i64) {
		r := ntt.auto_cyclic_conv_signed(c, z, x, y)
		begin(t, "cyclic", r)
		list(t.b, "x", x)
		list(t.b, "y", y)
		list(t.b, "z", z if ntt.is_ok(r.status) else nil)
		end(t)
	}
	for n in ([6]int{1, 2, 4, 16, 64, 256}) { for shift in ([2]uint{40, 20}) {
		for i in 0 ..< n { x[i], y[i] = i64(next(&rng)) >> shift, i64(next(&rng)) >> shift }
		conv(&t, &c, z[:n], x[:n], y[:n])
	} }
	for i in 0 ..< 256 { x[i], y[i] = i64(max(i32)), i64(max(i32)) - i64(i) }
	conv(&t, &c, z[:256], x[:256], y[:256])
	x, y = {}, {}
	for i in 0 ..< 12 { x[i] = max(i64) }
	x[12], y[0] = 5225398670069192365, -1467925596632776704
	conv(&t, &c, z[:16], x[:16], y[:16]) // exactly on the limit
	y[1] = 1
	conv(&t, &c, z[:16], x[:16], y[:16]) // just over it
	x[0], x[1], y[0], y[1] = min(i64), min(i64), min(i64), min(i64)
	conv(&t, &c, z[:2], x[:2], y[:2]) // over 128 bits
	conv(&t, &c, z[:3], x[:3], y[:3]) // not a power of two

	for shape in ([3][2]int{{1, 1}, {5, 9}, {100, 57}}) {
		for i in 0 ..< 100 { x[i], y[i] = i64(next(&rng)) >> 30, i64(next(&rng)) >> 30 }
		out := z[:shape[0] + shape[1] - 1]
		r := ntt.auto_linear_conv_signed(&c, out, x[:shape[0]], y[:shape[1]])
		begin(&t, "linear", r)
		list(b, "x", x[:shape[0]])
		list(b, "y", y[:shape[1]])
		list(b, "z", out)
		end(&t)
	}
	for n in ([4]int{1, 4, 64, 256}) {
		for i in 0 ..< n { x[i], y[i] = i64(next(&rng)) >> 40, i64(next(&rng)) >> 40 }
		r := ntt.negacyclic_conv_signed(&c, y2[:n], x[:n], y[:n])
		begin(&t, "negacyclic", r)
		list(b, "x", x[:n])
		list(b, "y", y[:n])
		list(b, "z", y2[:n])
		end(&t)
	}
	for k in ([3]int{16, 100, 256}) {
		kernel: [256]i64
		for &v in kernel { v = i64(next(&rng)) >> 40 }
		f, _ := ntt.fir_make(&c, kernel[:k])
		defer ntt.fir_destroy(&f)
		for &v in x { v = i64(next(&rng)) >> 40 }
		for push in 0 ..< 2 {
			r := ntt.fir_push(&c, &f, y[256 * push:][:256], x[256 * push:][:256])
			begin(&t, "fir", r)
			fmt.sbprintf(b, ", \"push\": %d", push)
			list(b, "h", kernel[:k])
			list(b, "x", x[:256 * (push + 1)])
			list(b, "z", y[256 * push:][:256])
			end(&t)
		}
	}
	for tau in ([4]int{0, 17, 32, 63}) {
		for i in 0 ..< 64 { x[i] = i64(next(&rng) % 2001) - 1000 }
		for i in 0 ..< 64 { y[(i + tau) % 64] = x[i] }
		r := ntt.delay_correlation(&c, z[:64], y[:64], x[:64])
		begin(&t, "correlation", r)
		ntt.xor_correlation(y2[:64], y[:64], x[:64])
		fmt.sbprintf(b, ", \"tau\": %d", tau)
		list(b, "x", x[:64])
		list(b, "y", y[:64])
		list(b, "z", z[:64])
		list(b, "xor", y2[:64])
		end(&t)
	}
	for n in ([2]int{5, 64}) {
		for i in 0 ..< 2 * n { x[i], y[i] = i64(next(&rng)) >> 16, i64(next(&rng)) >> 16 }
		r := ntt.hankel_matvec(&c, z[:n], x[:2 * n - 1], y[:n])
		begin(&t, "hankel", r)
		list(b, "h", x[:2 * n - 1])
		list(b, "x", y[:n])
		list(b, "z", z[:n])
		end(&t)
	}

	f, g, q, rem: [512]u64
	inverse :: proc(t: ^Tour, c: ^ntt.Ctx, out, g: []u64) {
		r := ntt.poly_inv_checked(c, out, g)
		begin(t, "poly_inv", r)
		fmt.sbprintf(t.b, ", \"n\": %d", len(out))
		list(t.b, "b", g)
		list(t.b, "z", out if ntt.is_ok(r.status) else nil)
		end(t)
	}
	divmod :: proc(t: ^Tour, c: ^ntt.Ctx, q, rem, f, g: []u64) {
		nq, nr, r := ntt.poly_divmod_checked(c, q, rem, f, g)
		begin(t, "divmod", r)
		list(t.b, "a", f)
		list(t.b, "b", g)
		list(t.b, "q", q[:nq])
		list(t.b, "r", rem[:nr])
		end(t)
	}
	for &v in g { v = next(&rng) } // some are not reduced yet: allowed
	g[3] = max(u64)
	inverse(&t, &c, q[:7], g[:3])
	inverse(&t, &c, q[:100], g[:40])
	inverse(&t, &c, q[:8], []u64{0, 1})
	for _ in 0 ..< 4 {
		for i in 0 ..< 128 { f[i], g[i] = next(&rng) % ntt.P1, next(&rng) % ntt.P1 }
		divmod(&t, &c, q[:], rem[:], f[:128], g[:64])
	}
	divmod(&t, &c, q[:], rem[:], f[:128], g[:5])
	divmod(&t, &c, q[:], rem[:], f[:128], []u64{9})
	divmod(&t, &c, q[:], rem[:], f[:5], g[:64])
	divmod(&t, &c, q[:], rem[:], []u64{0, 0}, g[:3])
	divmod(&t, &c, q[:], rem[:], f[:5], []u64{0, 0})
	for shape in ([4][2]int{{128, 128}, {300, 100}, {20, 128}, {3, 2}}) { // coefficients, points
		for i in 0 ..< 300 { f[i], g[i] = next(&rng) % ntt.P1, next(&rng) % ntt.P1 }
		r := ntt.poly_multipoint_eval(&c, q[:shape[1]], f[:shape[0]], g[:shape[1]])
		begin(&t, "multipoint", r)
		list(b, "f", f[:shape[0]])
		list(b, "x", g[:shape[1]])
		list(b, "z", q[:shape[1]])
		end(&t)
	}

	wide: [1100]u64
	for words in ([5]int{0, 16, 64, 256, 512}) { for kind in 0 ..< 3 {
		for i in 0 ..< words { f[i], g[i] = next(&rng), next(&rng) }
		if kind == 0 { for i in 0 ..< words { f[i], g[i] = max(u64), max(u64) } }
		n2 := words if kind < 2 else words / 3 // the last is lopsided
		p, r := ntt.big_mul(&c, wide[:], {kind == 1, f[:words]}, {kind == 2, g[:n2]})
		begin(&t, "bigint", r)
		hex(b, "x", kind == 1, f[:words])
		hex(b, "y", kind == 2, g[:n2])
		hex(b, "z", p.negative, p.words)
		end(&t)
	} }

	for blocks in ([5]int{4, 4, 4, 16, 1}) {
		message: [16]u64
		for &v in message { v = next(&rng) }
		d: ntt.Swifft_Digest
		r := ntt.swifft_hash(&c, &d, message[:blocks])
		packed := ntt.swifft_pack(d)
		begin(&t, "swifft", r)
		list(b, "m", message[:blocks])
		list(b, "z", d[:])
		list(b, "packed", packed[:])
		end(&t)
	}
	return t.receipts
}

// The bare transforms, so that their output order can be checked against the definition.
kernels :: proc(b: ^strings.Builder) {
	c := must_ctx(6)
	defer ntt.ctx_destroy(&c)
	rng := Rng{0x71}
	a, w: [16]u64
	q: [64]u16
	for &v in a { v = next(&rng) % ntt.P2 }
	fmt.sbprint(b, "  \"kernels\": {\"n\": 16")
	list(b, "input", a[:])
	w = a
	ntt.dif_p1(&c.plan, w[:])
	list(b, "dif_p1", w[:])
	w = a
	ntt.dif_p2(&c.plan, w[:])
	list(b, "dif_p2", w[:])
	w = a
	ntt.negacyclic_forward_p1(&c.plan, w[:])
	list(b, "negacyclic_p1", w[:])
	for &v in q { v = u16(next(&rng) % 49156) }
	list(b, "input_q", q[:])
	_ = ntt.negacyclic_forward_q(&c.q, &q, false)
	list(b, "negacyclic_q", q[:])
	fmt.sbprint(b, "},\n")
}
