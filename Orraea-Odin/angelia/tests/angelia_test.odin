package angelia_test

import an "../src"
import "../cold"
import "core:testing"

QUARTER :: an.Real{1, 0, 2}

@(test)
numbers :: proc(t: ^testing.T) {
	w := an.Num{0, 1, 0, 0}
	p := an.Num{1, 0, 0, 0}
	for _ in 0 ..< 4 {p = an.mul(p, w)}
	testing.expect_value(t, p, an.Num{-1, 0, 0, 0})
	testing.expect_value(t, an.turned({1, 2, 3, 4}), an.mul({1, 2, 3, 4}, w))
	testing.expect_value(t, an.mul({1, 2, 3, 4}, {5, 6, 7, 8}), an.Num{-56, -36, 2, 60})
	testing.expect_value(t, an.mul(w, an.conj(w)), an.Num{1, 0, 0, 0})
	testing.expect_value(t, an.mul({0, 1, 2, 3}, an.conj({0, 1, 2, 3})), an.Num{14, 8, 0, -8}) // 14 + 8 sqrt 2
	testing.expect_value(t, an.real(4, 8, 3), an.Real{1, 2, 1})
	testing.expect_value(t, an.real(4, 0, 1), an.Real{2, 0, 0})
	testing.expect_value(t, an.plus({1, 0, 1}, {1, 1, 2}), an.Real{3, 1, 2})
	testing.expect_value(t, an.times({1, 1, 1}, {1, 1, 0}), an.Real{3, 2, 1})
	testing.expect_value(t, an.scaled({1, 3, 2}, 2), an.Real{1, 3, 1})
	testing.expect(t, an.larger({3, 0, 1}, {0, 1, 0}) && !an.larger({7, 0, 0}, {0, 5, 0}) && an.larger({0, 5, 0}, {7, 0, 0}))
	testing.expect(t, !an.larger({1, 1, 0}, {1, 1, 0}) && an.larger({-7, 5, 0}, {}) && !an.larger({7, -5, 0}, {}) && !an.larger({-1, -1, 0}, {}) && an.larger({0, 0, 0}, {-1, 0, 0}))
	testing.expect(t, !an.larger({}, {1, 0, 0}) && an.larger({1, 0, 0}, {}))
}

// The arrow of known states, a T turned one among them, and what is refused.
@(test)
states :: proc(t: ^testing.T) {
	s: an.State
	O, Z, M := an.Real{1, 0, 0}, an.Real{}, an.Real{-1, 0, 0}
	HALF_ROOT := an.Real{0, 1, 1}
	WANT := [10][3]an.Real{{Z, Z, O}, {Z, Z, M}, {O, Z, Z}, {HALF_ROOT, HALF_ROOT, Z}, {Z, O, Z}, {{0, -1, 1}, HALF_ROOT, Z}, {M, Z, Z}, {{0, -1, 1}, {0, -1, 1}, Z}, {Z, M, Z}, {HALF_ROOT, {0, -1, 1}, Z}}
	for want, i in WANT {
		an.start(&s, 2)
		if i > 0 {an.flip(&s, 1, int(i == 1))}
		if i > 1 {testing.expect(t, an.h(&s, 1) && an.turn(&s, 1, i - 2))}
		testing.expect_value(t, an.arrow(&s, 1), want)
		testing.expect_value(t, an.arrow(&s, 0), [3]an.Real{Z, Z, O})
	}
	an.start(&s, 1)
	an.spell(&s, 0, {1, 0, 0, 0})
	testing.expect_value(t, an.arrow(&s, 0), [3]an.Real{Z, {0, -1, 1}, HALF_ROOT}) // 45 degrees from the pole, towards -y
	testing.expect(t, !an.start(&s, 0) && !an.start(&s, 7) && an.start(&s, 6) && an.start(&s, 3))
	before := s
	testing.expect(t, !an.h(&s, 3) && !an.h(&s, -1) && !an.turn(&s, 3, 1) && !an.cx(&s, 0, 0) && !an.cx(&s, 3, 0) && !an.cx(&s, 0, 3))
	testing.expect(t, !an.cz(&s, 1, 1) && !an.cz(&s, 3, 1) && !an.cz(&s, 1, 3) && !an.flip(&s, 3, 1) && !an.flip(&s, 0, 4) && !an.flip(&s, 0, -1))
	testing.expect(t, !an.share(&s, 0, 0) && !an.share(&s, 0, 3) && !an.ask(&s, 3, 0) && !an.ask(&s, 0, 0))
	testing.expect(t, !an.teleport(&s, 0, 1, 0, 0) && !an.teleport(&s, 0, 1, 3, 0) && !an.teleport(&s, 0, 0, 1, 0) && !an.teleport(&s, 0, 1, 2, 4))
	testing.expect(t, s == before)
	for _ in 0 ..< 60 {testing.expect(t, an.h(&s, 0))}
	testing.expect(t, !an.h(&s, 0) && !an.ask(&s, 0, 1) && an.chance(&s, 7, 0) == O)
}

// CZ is a CNOT seen from the other side of an H, and both qubits play the same part in it.
@(test)
cz_is_a_turned_cx :: proc(t: ^testing.T) {
	s, u, v: an.State
	for seed in u64(0) ..< 20 {
		an.start(&s, 3)
		an.entangle_message(&s, 0, 2, seed)
		u, v = s, s
		testing.expect(t, an.cz(&s, 0, 2) && an.cz(&v, 2, 0) && s == v)
		an.h(&u, 2)
		an.cx(&u, 0, 2)
		an.h(&u, 2)
		an.untangle_message(&s, 0, 2, seed)
		an.untangle_message(&u, 0, 2, seed)
		for mask in 0 ..< 8 {testing.expect(t, an.chance(&s, 7, mask) == an.chance(&u, 7, mask))}
	}
}

// Both classics on one worn pair of each kind, and with unequal weights.
@(test)
classics :: proc(t: ^testing.T) {
	for hit in 0 ..< 4 {
		p: an.Pair
		p[hit] = 1
		for e, kind in an.teleport_errors(p) {testing.expect_value(t, e, an.Real{i64(kind == hit), 0, 0})}
		for message in 0 ..< 4 {
			for e, kind in an.coding_errors(p, message) {testing.expect_value(t, e, an.Real{i64(kind == hit), 0, 0})}
		}
	}
	testing.expect_value(t, an.teleport_errors({9, 4, 2, 1}), [4]an.Real{{9, 0, 0}, {4, 0, 0}, {2, 0, 0}, {1, 0, 0}})
	testing.expect_value(t, an.total({9, 4, 2, 1}), 16)
	testing.expect_value(t, an.teleport_score({9, 4, 2, 1}), an.Real{68, 0, 0}) // 6 * 9 + 2 * 7
	testing.expect_value(t, an.teleport_score({1, 0, 0, 0}, 1), an.Real{4, 0, 0})
	testing.expect_value(t, an.teleport_score({1, 0, 0, 0}, 0), an.Real{3, 0, 0})
	// Unequal faults, by hand: kept are equal X parts, the Z parts add up. Weights 5 nothing, 1 X, 2 Z, 0 XZ.
	testing.expect_value(t, an.merge({5, 1, 2, 0}), [4]an.Real{{29, 0, 0}, {1, 0, 0}, {20, 0, 0}, {0, 0, 0}})
	testing.expect_value(t, an.merge({3, 1, 1, 2}), [4]an.Real{{10, 0, 0}, {5, 0, 0}, {6, 0, 0}, {4, 0, 0}})
}

// Teleporting one qubit of an entangled message, over qubits in another order.
@(test)
order_does_not_matter :: proc(t: ^testing.T) {
	s: an.State
	for seed in u64(0) ..< 50 {
		for note in 0 ..< 4 {
			an.start(&s, 5)
			testing.expect(t, an.entangle_message(&s, 4, 2, seed) && an.share(&s, 3, 0))
			testing.expect(t, an.teleport(&s, 2, 3, 0, note) && an.chance(&s) == QUARTER)
			testing.expect(t, an.untangle_message(&s, 4, 0, seed) && an.chance(&s, 17, 0) == QUARTER)
		}
	}
	// The random messages are different ones and really entangled.
	loose, last := 0, an.Num{}
	for seed in u64(0) ..< 50 {
		an.start(&s, 2)
		an.entangle_message(&s, 0, 1, seed)
		a := an.arrow(&s, 0)
		size: an.Real
		for x in a {size = an.plus(size, an.times(x, x))}
		loose += int(size == {1, 0, 0})
		testing.expect(t, s.amp[0] != last || s.amp[0] == {})
		last = s.amp[0]
	}
	testing.expect(t, loose < 25)
}

@(test)
sealed_file :: proc(t: ^testing.T) {
	records, back: [3]cold.Receipt
	root := cold.CHAIN_SEED
	for &r, i in records {
		r.magic, r.epoch = cold.RECEIPT_MAGIC, u64(i + 1)
		r.root = cold.chain_root(root, &r)
		root = r.root
	}
	data: [cold.HEAD + 3 * cold.RECORD + cold.DIGEST]u8
	testing.expect_value(t, cold.encode(records[:], data[:]), len(data))
	n, fault := cold.decode(data[:], back[:])
	testing.expect(t, n == 3 && fault == .NONE && back == records)
	body := len(data) - cold.DIGEST
	for i in body ..< len(data) {
		data[i] ~= 1
		_, fault = cold.decode(data[:], back[:])
		testing.expect_value(t, fault, cold.Fault.DIGEST)
		data[i] ~= 1
	}
	for i in ([3]int{2, 20, 44}) {
		data[cold.HEAD + i] ~= 1
		cold.digest_of(data[:body], data[body:])
		_, fault = cold.decode(data[:], back[:])
		testing.expect_value(t, fault, cold.Fault.CHAIN)
		data[cold.HEAD + i] ~= 1
	}
	_, fault = cold.decode(data[:body], back[:])
	testing.expect_value(t, fault, cold.Fault.SIZE)
}
