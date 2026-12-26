package main

import cold "../cold"
import cb "../src"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"

GATES :: 7

GATE_NAMES := [GATES]string {
	"CB-G0 hygiene and determinism", "CB-G1 cat against coin and fragility", "CB-G2 Heisenberg and corrected sensing", "CB-G3 Wigner's friend",
	"CB-G4 Leggett-Garg", "CB-G5 biased noise and revival", "CB-G6 receipts and snapshot",
}

Report :: struct {
	checks, failures: [GATES]int,
	first:            [GATES]string,
	lines:            strings.Builder, // receipts
	facts:            strings.Builder,
	chain:            cb.Chain,
	receipts, count:  int,
}

check :: proc(r: ^Report, g: int, ok: bool, what: string) {
	r.checks[g] += 1
	if ok { return }
	r.failures[g] += 1
	if r.first[g] == "" { r.first[g] = what }
}

fact :: proc(r: ^Report, name: string, values: ..i64) {
	fmt.sbprintf(&r.facts, "%s\n  \"%s\": [", "," if r.count != 0 else "", name)
	for v, i in values { fmt.sbprintf(&r.facts, ", %d" if i != 0 else "%d", v) }
	strings.write_string(&r.facts, "]")
	r.count += 1
}

// Runs one request on the report's chain and writes the whole receipt down for the independent checker.
run :: proc(r: ^Report, q: cb.Request) -> cb.Catbox_Receipt_64 {
	c := cb.run(&r.chain, q)
	fmt.sbprintf(&r.lines, "%s\n  [%d, %d, %d, %d, %d, %d, %d, %d, %d, %d]", "," if r.receipts != 0 else "", c.aux_u64, c.result_u64, c.val_u_i64, c.val_v_i64, c.den_shift_i32, c.ops_u32, u8(c.organ), u8(c.status), c.state_epoch, c.origin_root)
	r.receipts += 1
	return c
}

// The value exactly as written, numerators and denominator.
shows :: proc(c: cb.Catbox_Receipt_64, u, v: i64, shift: i32, status: cb.Catbox_Status) -> bool {
	return c.val_u_i64 == u && c.val_v_i64 == v && c.den_shift_i32 == shift && c.status == status
}

run_gates :: proc(dir: string, track: ^mem.Tracking_Allocator) -> int {
	r: Report
	strings.builder_init(&r.facts)
	strings.builder_init(&r.lines)
	defer strings.builder_destroy(&r.facts)
	defer strings.builder_destroy(&r.lines)
	gate_1(&r)
	gate_2(&r)
	gate_3(&r)
	gate_4(&r)
	gate_5(&r)
	gate_6(&r)
	gate_0(&r, track)

	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "{\n \"gates\": [")
	bad, total := 0, 0
	for name, g in GATE_NAMES {
		fmt.sbprintf(&b, "%s\n  {{\"gate\": \"%s\", \"checks\": %d, \"failures\": %d, \"first_failure\": %q}}", "," if g != 0 else "", name, r.checks[g], r.failures[g], r.first[g])
		if r.failures[g] != 0 { fmt.printfln("%s: %d of %d checks failed, first: %s", name, r.failures[g], r.checks[g], r.first[g]) }
		bad += int(r.failures[g] != 0 || r.checks[g] == 0)
		total += r.checks[g]
	}
	strings.write_string(&b, "\n ],\n \"receipt_fields\": [\"aux\", \"result\", \"u\", \"v\", \"shift\", \"ops\", \"organ\", \"status\", \"epoch\", \"root\"],")
	fmt.sbprintf(&b, "\n \"receipts\": [%s\n ],\n \"facts\": {{%s\n }}\n}}\n", strings.to_string(r.lines), strings.to_string(r.facts))
	if os.write_entire_file(fmt.tprintf("%s/catbox_run_raw.json", dir), b.buf[:]) != nil { return 2 }
	fmt.printfln("GATES_FAILED=%d CHECKS=%d RECEIPTS=%d FACTS=%d", bad, total, r.receipts, r.count)
	return 0 if bad == 0 else 1
}

random_state :: proc(rng: ^u64, n: uint, gates: int) -> (s: cb.State) {
	cb.state_zero(&s, n)
	for _ in 0 ..< gates {
		rng^ = cb.chain_mix(rng^, 1)
		w := rng^ >> 8
		q, t := uint(w >> 8) % n, uint(w >> 16) % n
		switch w & 3 {
		case 0:
			cb.apply_H(&s, q)
		case 1:
			cb.apply_Rz_octant(&s, q, u32(w >> 24))
		case 2:
			if q != t { cb.apply_CNOT(&s, q, t) }
		case:
			if q != t { cb.apply_CRz(&s, q, t, u32(w >> 24)) }
		}
	}
	return
}

gate_0 :: proc(r: ^Report, track: ^mem.Tracking_Allocator) {
	check(r, 0, size_of(cb.Catbox_Receipt_64) == 64 && align_of(cb.Catbox_Receipt_64) == 64, "receipt layout")
	c: cb.Chain
	before, bytes := track.total_allocation_count, track.total_memory_allocated
	for i in 0 ..< 10_000 { cb.run(&c, SAMPLE[i % len(SAMPLE)]) }
	check(r, 0, track.total_allocation_count == before && track.total_memory_allocated == bytes, "a hot call allocated")
	check(r, 0, c.epoch == 10_000, "a receipt went missing")
	fact(r, "hot_calls", 10_000, i64(track.total_allocation_count - before))

	// The arithmetic itself: gates undo each other on random states, and every state stays admissible.
	rng := u64(5)
	for i in 0 ..< 3000 {
		n := uint(1 + i % 6)
		s := random_state(&rng, n, 30)
		check(r, 0, cb.check_state_admissible(&s) == .OK_COHERENT, "random circuit")
		t := s
		q := uint(i / 6) % n
		cb.apply_H(&t, q)
		cb.apply_H(&t, q)
		cb.apply_Rz_octant(&t, q, 3)
		cb.apply_Rz_octant(&t, q, 5)
		cb.apply_X(&t, q)
		cb.apply_X(&t, q)
		cb.apply_rot_x(&t, q, 3)
		cb.apply_rot_x(&t, q, 5)
		if n > 1 {
			p := (q + 1) % n
			cb.apply_CNOT(&t, q, p)
			cb.apply_CNOT(&t, q, p)
			cb.apply_CRz(&t, q, p, 7)
			cb.apply_CRz(&t, q, p, 1)
		}
		check(r, 0, t.amp == s.amp && t.sde == s.sde, "gates undo each other")
		x, y := s.amp[i % (1 << n)], s.amp[(i * 7) % (1 << n)]
		nx, ny, nxy := cb.oct_norm_sq(x), cb.oct_norm_sq(y), cb.oct_norm_sq(cb.oct_mul(x, y))
		check(r, 0, nxy == {nx.u * ny.u + 2 * nx.v * ny.v, nx.u * ny.v + nx.v * ny.u}, "norm of a product")
		check(r, 0, cb.oct_mul(x, cb.oct_conj(x)) == {nx.u, nx.v, 0, -nx.v}, "x times its conjugate")
		two := cb.oct_mul_sqrt2(x)
		check(r, 0, cb.oct_is_div_sqrt2(two) && cb.oct_div_sqrt2(two) == x, "square root of two")
		for k in u32(0) ..< 8 {
			z := x
			for _ in 0 ..< k { z = cb.oct_mul_z(z) }
			check(r, 0, z == cb.oct_mul_z_pow(x, k), "powers of z")
		}
	}

	// The largest admitted coefficients still compare exactly; one gate too deep refuses and changes nothing.
	M :: cb.SAFE_M_I128
	big := cb.oct_norm_sq({M, M, M, -M}) // u = 4 M^2
	near := cb.Zsqrt2{big.u - 1, big.v}
	check(r, 0, cb.cmp_zsqrt2(big, near) == 1 && cb.cmp_zsqrt2(near, big) == -1 && cb.cmp_zsqrt2(big, big) == 0, "largest comparison")
	check(r, 0, cb.cmp_zsqrt2({1393, -985}, {0, 0}) == -1 && cb.cmp_zsqrt2({3363, -2378}, {0, 0}) == 1, "close calls") // 1393/985 < sqrt 2 < 3363/2378
	s: cb.State
	cb.state_zero(&s, 1)
	depth := 0
	kept := s
	for depth < 1000 {
		kept = s
		cb.apply_H(&s, 0)
		if s.status == .REFUSED_OVERFLOW { break }
		cb.apply_Rz_octant(&s, 0, 1)
		depth += 1
	}
	check(r, 0, s.amp == kept.amp && s.sde == 61 && cb.check_state_admissible(&kept) == .OK_COHERENT, "refusal at the ceiling")
	fact(r, "depth_until_refusal", i64(depth))
	kept.amp[0][0] += 1
	check(r, 0, cb.check_state_admissible(&kept) == .REFUSED_NON_UNITARY, "a broken norm")
	kept.amp[0][0] = M + 1
	check(r, 0, cb.check_state_admissible(&kept) == .REFUSED_OVERFLOW, "a coefficient too large")
}

gate_1 :: proc(r: ^Report) {
	COS := [8][3]i64{{8, 0, 3}, {0, 16, 5}, {0, 0, 4}, {0, -16, 5}, {-8, 0, 3}, {0, -16, 5}, {0, 0, 4}, {0, 16, 5}}
	for w, phase in COS {
		c := run(r, {op = .CAT_PARITY, a = u8(phase)})
		check(r, 1, shows(c, w[0], w[1], i32(w[2]), .OK_COHERENT) && c.result_u64 == 1 | 1 << 16 | 1 << 32, "eight octants")
	}
	for dead in u8(0) ..< 2 {
		c := run(r, {op = .COIN_PARITY, a = dead})
		check(r, 1, shows(c, 0, 0, 4, .OK_DECOHERED) && c.result_u64 == (1 << 16 if dead == 1 else 1), "coin")
	}
	for k in i64(1) ..= 6 {
		c := run(r, {op = .DAMP, a = u8(k)})
		check(r, 1, shows(c, 1 << uint(k) + 1, 0, i32(k + 1), .OK_DECOHERED) && c.result_u64 == u64(k + 2), "damping")
		if k <= 3 {
			full := cb.damp_in_full(uint(k)).value
			check(r, 1, full.v == 0 && full.u << uint(c.den_shift_i32) == c.val_u_i64 << uint(full.shift), "damping with the environment kept")
		}
	}
	check(r, 1, shows(run(r, {op = .PHOTON_PEEK}), 16, 0, 4, .OK_COHERENT), "five qubits unseen")
	for q in u8(0) ..< 5 { check(r, 1, shows(run(r, {op = .PHOTON_PEEK, a = 1, b = q}), 0, 0, 6, .OK_DECOHERED), "one photon") }
}

gate_2 :: proc(r: ^Report) {
	WANT := [6][3]i64{{0, 2, 2}, {0, 0, 2}, {0, -8, 4}, {-8, 0, 3}, {0, -32, 6}, {0, 0, 6}}
	for w, k in WANT { check(r, 2, shows(run(r, {op = .HEISENBERG, a = u8(k + 1)}), w[0], w[1], i32(w[2]), .OK_COHERENT), "phase grows with the cat") }
	SYNDROME := [4]u64{1, 3, 6, 4}
	for syndrome, q in SYNDROME {
		c := run(r, {op = .ECC_SENSE, a = u8(q)})
		check(r, 2, shows(c, 0, 0, 4, .OK_COHERENT) && c.result_u64 == syndrome, "fault left alone")
		c = run(r, {op = .ECC_SENSE, a = u8(q), b = 1})
		check(r, 2, shows(c, -8, 0, 3, .OK_REPAIRED) && c.result_u64 == syndrome, "fault repaired")
	}
	for repair in u8(0) ..< 2 { check(r, 2, shows(run(r, {op = .ECC_SENSE, a = u8(cb.NO_FAULT), b = repair}), -8, 0, 3, .OK_COHERENT), "no fault") }
}

gate_3 :: proc(r: ^Report) {
	c := run(r, {op = .FRIEND_SEALED})
	check(r, 3, shows(c, 4, 0, 2, .OK_COHERENT) && c.result_u64 == 2 | 1 << 32, "sealed friend")
	c = run(r, {op = .FRIEND_SEALED, a = 1})
	check(r, 3, shows(c, 0, 0, 4, .OK_DECOHERED) && c.result_u64 == 2 | 1 << 32, "friend who sent a text")
	c = run(r, {op = .FRIEND_REVERSED})
	check(r, 3, shows(c, 1, 0, 0, .OK_REVERSED) && c.result_u64 == 1, "box runs backwards")
	c = run(r, {op = .FRIEND_REVERSED, a = 1})
	check(r, 3, shows(c, 2, 0, 2, .OK_DECOHERED) && c.result_u64 == 0, "leaked box does not")
	RECORDS :: u64(2 | 2 << 16 | 1 << 32)
	c = run(r, {op = .CHSH_UNDO_ALL})
	check(r, 3, shows(c, 0, 16, 3, .OK_VIOLATION_EXACT) && c.result_u64 == RECORDS, "both friends undone")
	c = run(r, {op = .CHSH_UNDO_ALL, a = 1})
	check(r, 3, shows(c, 0, 0, 3, .OK_BOUND_HELD) && c.result_u64 == RECORDS, "both undone after a leak")
	check(r, 3, shows(run(r, {op = .CHSH_ASK_FRIEND}), 0, 16, 3, .OK_VIOLATION_EXACT), "friends asked in one setting")
	check(r, 3, shows(run(r, {op = .CHSH_ASK_FRIEND, a = 1}), 0, 16, 4, .OK_BOUND_HELD), "friends asked after a leak")

	// One third. A chance here is (u + v sqrt 2) / 2^k, and 3 (u + v sqrt 2) = 2^k needs v = 0 and 3 u = 2^k, which no
	// whole u solves. What is left is how near a single qubit gets: both its chances must be squared magnitudes of
	// Octava numbers. All of those up to 2^6 have coefficients within 8.
	exact := 0
	for k in uint(0) ..= 61 { exact += int((i64(1) << k) % 3 == 0) }
	check(r, 3, exact == 0, "one third is out of reach")
	reach: [65][93]bool // [u][v + 46], |v| <= 64 / sqrt 2
	for a in i64(-8) ..= 8 {
		for b in i64(-8) ..= 8 {
			for c in i64(-8) ..= 8 {
				for d in i64(-8) ..= 8 {
					m := cb.oct_norm_sq({a, b, c, d})
					if m.u <= 64 { reach[m.u][m.v + 46] = true }
				}
			}
		}
	}
	distance :: proc(p: cb.Zsqrt2) -> cb.Zsqrt2 { // |3 p - 64|, three times 64 times the error
		d := cb.Zsqrt2{3 * p.u - 64, 3 * p.v}
		return d if cb.cmp_zsqrt2(d, {0, 0}) >= 0 else {-d.u, -d.v}
	}
	best := cb.Zsqrt2{0, 0}
	for u in i64(0) ..= 64 {
		for v in i64(-46) ..= 46 {
			if reach[u][v + 46] && reach[64 - u][46 - v] && cb.cmp_zsqrt2(distance({u, v}), distance(best)) < 0 { best = {u, v} }
		}
	}
	fact(r, "nearest_to_one_third_over_64", best.u, best.v)
	check(r, 3, best == {41, -14}, "nearest single qubit at depth 6")

	// More qubits share a chance among several amplitudes. Then a chance, its complement, and both with the sign of
	// sqrt 2 turned only have to be at least zero, and depth 6 gets thirteen times nearer. The state below shows it.
	near := cb.Zsqrt2{0, 0}
	for u in i64(0) ..= 64 {
		for v in i64(-46) ..= 46 {
			p, rest := cb.Zsqrt2{u, v}, cb.Zsqrt2{64 - u, -v}
			fits := cb.cmp_zsqrt2(p, {0, 0}) >= 0 && cb.cmp_zsqrt2({u, -v}, {0, 0}) >= 0 && cb.cmp_zsqrt2(rest, {0, 0}) >= 0 && cb.cmp_zsqrt2({rest.u, -rest.v}, {0, 0}) >= 0
			if fits && cb.cmp_zsqrt2(distance(p), distance(near)) < 0 { near = p }
		}
	}
	fact(r, "nearest_with_more_qubits_over_64", near.u, near.v)
	check(r, 3, near == {27, -4}, "nearest with more qubits at depth 6")
	s: cb.State
	cb.state_zero(&s, 4)
	s.sde = 6
	s.amp[0] = {5, 0, 1, 1} // squared magnitude 27 - 4 sqrt 2
	s.amp[8] = {5, 0, 0, 0}
	s.amp[9] = {2, 0, 0, 0}
	for i in 10 ..< 14 { s.amp[i] = {1, 1, 0, 0} }
	check(r, 3, cb.check_state_admissible(&s) == .OK_COHERENT, "a four-qubit state that gets there")
	check(r, 3, cb.probability(&s, 3, 0) == {near, 6}, "and its chance")
}

gate_4 :: proc(r: ^Report) {
	k3, k4 := cb.macrorealist_bounds()
	check(r, 4, k3 == 1 && k4 == 2, "all definite histories")
	fact(r, "macrorealist_bounds", k3, k4)
	s: cb.State
	C := [4][3]i64{{1, 0, 0}, {0, 2, 2}, {0, 0, 1}, {0, -2, 2}}
	for w, t in C {
		e := cb.two_time(&s, uint(t), false)
		check(r, 4, e == {{w[0], w[1]}, i32(w[2])}, "correlators in time")
	}
	check(r, 4, shows(run(r, {op = .LEGGETT_GARG, a = 3}), 0, 4, 2, .OK_VIOLATION_EXACT), "K3 is the square root of 2")
	check(r, 4, shows(run(r, {op = .LEGGETT_GARG, a = 4}), 0, 8, 2, .OK_VIOLATION_EXACT), "K4 is twice the square root of 2")
	c := run(r, {op = .LEGGETT_GARG, a = 3, b = 1})
	check(r, 4, shows(c, -4, 8, 3, .OK_BOUND_HELD), "K3 with a peek is (2 sqrt 2 - 1) / 2")
	check(r, 4, cb.exact_cmp({{c.val_u_i64, c.val_v_i64}, c.den_shift_i32}, 1) < 0, "strictly below 1")
	c = run(r, {op = .LEGGETT_GARG, a = 4, b = 1})
	check(r, 4, shows(c, 0, 40, 5, .OK_BOUND_HELD), "K4 with a peek is 5 sqrt 2 / 4")
	check(r, 4, cb.exact_cmp({{c.val_u_i64, c.val_v_i64}, c.den_shift_i32}, 2) < 0, "strictly below 2")
}

RATES := [?][3]u16{{10, 64, 64}, {10, 128, 1}, {10, 1, 128}, {10, 0, 0}, {10, 512, 512}, {4, 1, 1}, {8, 60, 3}, {12, 700, 1}, {12, 4096, 0}, {12, 1365, 1365}}

gate_5 :: proc(r: ^Report) {
	check(r, 5, shows(run(r, {op = .CAT3_FAULT}), 4, 0, 2, .OK_COHERENT), "healthy code")
	SYNDROME := [3]u64{1, 3, 2}
	for syndrome, q in SYNDROME {
		c := run(r, {op = .CAT3_FAULT, a = u8(q + 1)})
		check(r, 5, shows(c, 4, 0, 2, .OK_REPAIRED) && c.result_u64 == syndrome, "bit flips repaired")
		c = run(r, {op = .CAT3_FAULT, a = u8(q + 4)})
		check(r, 5, shows(c, -4, 0, 2, .OK_COHERENT) && c.result_u64 == 0, "phase flips escape")
	}
	fail: [len(RATES)][cb.Code]i64
	for rate, i in RATES {
		for &f, code in fail[i] {
			c := run(r, {.BIASED_POLY, u8(code), u8(rate[0]), rate[1], rate[2]})
			f = c.val_u_i64
			check(r, 5, c.status == .OK_DECOHERED && c.den_shift_i32 == 5 * i32(rate[0]) && f >= 0 && f <= 1 << uint(c.den_shift_i32), "a chance")
		}
		f := fail[i]
		check(r, 5, f[.CAT3_COUNTED] <= f[.CAT3] && f[.CAT5_COUNTED] <= f[.CAT5] && f[.PERFECT5_COUNTED] <= f[.PERFECT5] && f[.PERFECT5_AWARE] <= f[.PERFECT5_COUNTED], "the polynomials are upper bounds")
	}
	// Hundredths of a hundredth of a percent, rounded, as in the inherited table.
	share :: proc(fail: i64) -> i64 { return i64((i128(fail) * 2_000_000 + 1 << 50) >> 51) }
	WANT := [2][4]i64{{125000, 186523, 277740, 120728}, {125977, 45850, 20891, 122367}}
	COUNTED := [2][4]i64{{175537, 245492, 116646, 90677}, {45847, 20881, 122233, 20887}}
	for i in 0 ..< 2 {
		for w, k in WANT[i] { check(r, 5, share(fail[i][cb.Code(k)]) == w, "inherited rates") }
		for w, k in COUNTED[i] { check(r, 5, share(fail[i][cb.Code(k + 4)]) == w, "counted rates") }
	}
	iso, biased := fail[0], fail[1]
	check(r, 5, iso[.PERFECT5] < iso[.CAT5] && biased[.CAT5] < biased[.PERFECT5], "the order turns with the bias")
	ratio := (biased[.PERFECT5] * 200 + biased[.CAT5]) / (2 * biased[.CAT5])
	fact(r, "cat5_gain_hundredths", ratio)
	check(r, 5, ratio == 586, "5.86 times")
	// With a decoder that knows the bias, the perfect code draws level: within 1 part in 1000.
	gap := abs(biased[.PERFECT5_AWARE] - biased[.CAT5_COUNTED])
	check(r, 5, gap * 1000 < biased[.CAT5_COUNTED], "level once the decoder knows the bias")

	CYCLE := [5][2]i64{{8, 3}, {8, 4}, {0, 3}, {8, 4}, {8, 3}}
	for t in 0 ..= 8 {
		w := CYCLE[t & 3]
		check(r, 5, shows(run(r, {op = .POINCARE, a = u8(t)}), w[0], 0, i32(w[1]), .OK_REVERSED if t & 3 == 0 else .OK_COHERENT), "revival")
	}
	for t in 0 ..= cb.MAX_BATH_TICKS {
		c := run(r, {op = .OPEN_BATH, a = u8(t)})
		check(r, 5, shows(c, 1, 0, i32(t), .OK_DECOHERED if t != 0 else .OK_COHERENT), "open bath halves")
		if t <= 2 {
			full := cb.open_bath_in_full(uint(t)).value
			check(r, 5, full.v == 0 && full.u << uint(t) == 1 << uint(full.shift), "open bath with its qubits kept")
		}
	}
}

gate_6 :: proc(r: ^Report) {
	// Requests outside the range refuse.
	BAD := [?]cb.Request {
		{op = .DAMP}, {op = .DAMP, a = 7}, {op = .HEISENBERG}, {op = .HEISENBERG, a = 7}, {op = .PHOTON_PEEK, a = 1, b = 5}, {op = .ECC_SENSE, a = 4},
		{op = .LEGGETT_GARG, a = 5}, {op = .CAT3_FAULT, a = 7}, {.BIASED_POLY, 8, 10, 1, 1}, {.BIASED_POLY, 0, 13, 1, 1}, {op = .OPEN_BATH, a = 13},
	}
	for q in BAD {
		c := run(r, q)
		check(r, 6, c.status == .REFUSED_OVERFLOW && c.val_u_i64 == 0 && c.val_v_i64 == 0, "a request out of range")
	}
	check(r, 6, run(r, {.BIASED_POLY, 2, 10, 1000, 25}).status == .REFUSED_NON_UNITARY, "chances above one")
	for op in cb.Op {
		q := cb.Request{op, 200, 3, 60000, 1}
		back, ok := cb.request_from_word(cb.request_word(q))
		check(r, 6, ok && back == q, "request word")
	}
	_, ok := cb.request_from_word(1 << 24)
	_, ok2 := cb.request_from_word(u64(max(cb.Op)) + 1)
	check(r, 6, !ok && !ok2, "request words that mean nothing")

	// Changing any bit of any field changes the root.
	c := cb.Chain{root = 9}
	q := cb.run(&c, SAMPLE[0])
	check(r, 6, cb.receipt_root(&q, 9) == q.origin_root && cb.receipt_root(&q, 8) != q.origin_root, "root")
	raw := transmute([64]u8)q
	for bit in 0 ..< 512 {
		if bit / 64 == 5 { continue } // the root itself
		copy := raw
		copy[bit / 8] ~= 1 << uint(bit % 8)
		changed := transmute(cb.Catbox_Receipt_64)copy
		check(r, 6, cb.receipt_root(&changed, 9) != q.origin_root, "a changed field keeps the root")
	}
	chain, image := sample()
	defer delete(image)
	back, fault := cold.decode(image)
	check(r, 6, fault == .NONE && back == chain, "snapshot comes back")
	sum := u64(0)
	for x in image { sum = cb.chain_mix(sum, u64(x)) }
	fact(r, "snapshot", i64(len(image)), i64(sum))
}
