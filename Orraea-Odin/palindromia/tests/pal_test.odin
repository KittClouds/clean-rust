package palindromia_tests

import "core:crypto/hash"
import "core:slice"
import "core:testing"
import pal "../src"

Rng :: struct { state: u64 }
next :: proc(r: ^Rng) -> u64 { r.state += 0x9E37_79B9_7F4A_7C15; return pal.mix64(r.state) }
below :: proc(r: ^Rng, n: int) -> int { return int(next(r) % u64(n)) }
world :: proc(r: ^Rng) -> pal.Planes { return {next(r), next(r), next(r), next(r)} }

@(test)
local_rules_are_bijections_with_the_stated_contracts :: proc(t: ^testing.T) {
	for mode in pal.Rule_Mode {
		seen: bit_set[0 ..< 16; u16]
		involution, mass, negates, parity := true, true, true, true
		for v in 0 ..< 16 {
			s := [4]u8{u8(v & 1), u8(v >> 1 & 1), u8(v >> 2 & 1), u8(v >> 3)}
			f := pal.scalar_block(mode, s)
			seen += {int(f[0] | f[1] << 1 | f[2] << 2 | f[3] << 3)}
			testing.expect(t, pal.scalar_block_inverse(mode, f) == s)
			n, m := s[0] + s[1] + s[2] + s[3], f[0] + f[1] + f[2] + f[3]
			involution &&= pal.scalar_block(mode, f) == s
			mass &&= n == m
			negates &&= n + m == 4
			parity &&= (s[0] + s[3] + f[0] + f[3]) & 1 == 0
		}
		testing.expect_value(t, card(seen), 16)
		c := pal.RULE_CONTRACT[mode]
		testing.expect_value(t, c & pal.CONTRACT_INVOLUTION != 0, involution)
		testing.expect_value(t, c & pal.CONTRACT_MASS_STEP != 0, mass)
		testing.expect_value(t, c & pal.CONTRACT_MASS_EVEN_T != 0, negates)
		// CRITTERS also keeps parity although its contract does not claim it
		testing.expect(t, c & pal.CONTRACT_EVEN_PARITY == 0 || parity)
	}
}

@(test)
packed_engine_equals_scalar_reference :: proc(t: ^testing.T) {
	rng := Rng{1}
	for mode in pal.Rule_Mode { for _ in 0 ..< 20 {
		start := world(&rng)
		g, p := pal.grid_from_planes(start), start
		testing.expect(t, pal.grid_to_planes(g) == start)
		for tick in 0 ..< 32 {
			g = pal.scalar_step(mode, g, tick & 1, false)
			p = pal.evolve_planes(mode, p, u64(tick), 1)
			testing.expect(t, pal.grid_to_planes(g) == p)
		}
		testing.expect(t, pal.evolve_planes(mode, start, 0, 32) == p)
		for tick := 31; tick >= 0; tick -= 1 {
			g = pal.scalar_step(mode, g, tick & 1, true)
			p = pal.reverse_planes(mode, p, u64(tick + 1), 1)
			testing.expect(t, pal.grid_to_planes(g) == p)
		}
		testing.expect(t, p == start)
	} }
}

@(test)
any_start_tick_and_length_reverses :: proc(t: ^testing.T) {
	rng := Rng{2}
	for mode in pal.Rule_Mode { for t0 in u64(0) ..< 3 { for steps in u32(0) ..< 9 {
		start := world(&rng)
		p := start
		for i in 0 ..< u64(steps) { p = pal.evolve_planes(mode, p, t0 + i, 1) }
		testing.expect(t, pal.evolve_planes(mode, start, t0, steps) == p)
		testing.expect(t, pal.reverse_planes(mode, p, t0 + u64(steps), steps) == start)
	} } }
}

@(test)
fifty_worlds_thousand_steps_and_back :: proc(t: ^testing.T) {
	rng := Rng{3}
	for mode in pal.Rule_Mode { for _ in 0 ..< 50 {
		start := world(&rng)
		testing.expect(t, pal.reverse_planes(mode, pal.evolve_planes(mode, start, 0, 1000), 1000, 1000) == start)
	} }
}

@(test)
hpp_momentum_matches_the_scalar_grid_and_never_changes :: proc(t: ^testing.T) {
	rng := Rng{4}
	for _ in 0 ..< 50 {
		p := world(&rng)
		px, py := pal.momentum(p, 0)
		for tick in u64(0) ..< 200 {
			x, y := pal.momentum(p, u8(tick & 1))
			testing.expect(t, x == px && y == py)
			g := pal.grid_from_planes(p)
			sx, sy := 0, 0
			for r in 0 ..< 16 { for c in 0 ..< 16 { if g[r][c] == 1 {
				sx += 1 if (c + int(tick)) & 1 == 0 else -1
				sy += 1 if (r + int(tick)) & 1 == 0 else -1
			} } }
			testing.expect(t, sx == x && sy == y)
			p = pal.evolve_planes(.HPP, p, tick, 1)
		}
	}
}

@(test)
gate_and_mirror :: proc(t: ^testing.T) {
	for a in ([2]bool{false, true}) { for b in ([2]bool{false, true}) {
		g := pal.bbm_gate(a, b)
		testing.expect_value(t, g.a_not_b, a && !b)
		testing.expect_value(t, g.not_a_b, !a && b)
		testing.expect_value(t, g.a_and_b, a && b)
		testing.expect(t, g.clean && g.reversed)
		testing.expect_value(t, g.phase_slip_fails, a || b)
	} }
	testing.expect_value(t, pal.bbm_mirror(), pal.Mirror_Result{true, true, true, true, true})
}

@(test)
origin_numbering_is_lexicographic_and_invertible :: proc(t: ^testing.T) {
	index: u32 = 0
	unused := u32(pal.FIRST_UNUSED)
	previous: u32 = 0
	for {
		p, ok := pal.origin_index_to_planes(index)
		testing.expect(t, ok && p == pal.unused_to_planes(u16(unused)))
		back, valid := pal.planes_to_origin_index(p)
		testing.expect(t, valid && back == index && pal.popcount(p) == 8 && p & ~pal.VAULT_4X4 == {} && unused > previous)
		index += 1
		previous = unused
		if unused == 0xFF00 { break }
		unused = pal.next_same_weight(unused)
	}
	testing.expect_value(t, index, pal.ORIGIN_COUNT)
	_, ok := pal.origin_index_to_planes(pal.ORIGIN_COUNT)
	testing.expect(t, !ok)
	first, _ := pal.origin_index_to_planes(0) // slots 0..7: all of the top row pair
	testing.expect_value(t, first, pal.Planes{0x0303, 0x0303, 0, 0})
	_, ok = pal.planes_to_origin_index({0x0303, 0x0303, 4, 0})
	testing.expect(t, !ok)
	_, ok = pal.planes_to_origin_index({0x0303, 0x0301, 0, 0})
	testing.expect(t, !ok)
}

@(test)
decoder_verdicts :: proc(t: ^testing.T) {
	book := make([]pal.Planes, pal.ORIGIN_COUNT)
	defer delete(book)
	testing.expect(t, pal.build_codebook(book, .FEISTEL2X2, 16))
	testing.expect(t, !pal.build_codebook(book[1:], .FEISTEL2X2, 16))
	for i := u32(0); i < pal.ORIGIN_COUNT; i += 97 {
		w, _ := pal.encode_origin(i, .FEISTEL2X2, 16)
		testing.expect(t, book[i] == w)
	}
	a, b := book[6043], book[7045]
	testing.expect_value(t, pal.distance(a, b), 82)
	want := [?]struct{ k: int, status: pal.Palindromia_Status, index: u32 } {
		{0, .OK_ORIGIN_VALID, 6043}, {40, .REPAIRED_WITHIN_RADIUS, 6043}, {41, .REFUSED_AMBIGUOUS_TIE, pal.NO_INDEX},
		{42, .REPAIRED_WITHIN_RADIUS, 7045}, {82, .OK_ORIGIN_VALID, 7045},
	}
	for w in want {
		y := flip_towards(a, b, w.k)
		for cached in ([2]bool{false, true}) {
			origin, r := pal.pal_decode_bounded(y, .FEISTEL2X2, 16, pal.FEISTEL_T16_RADIUS, book if cached else nil)
			testing.expect_value(t, r.status, w.status)
			testing.expect_value(t, r.origin_index, w.index)
			testing.expect(t, pal.receipt_verify(r, 0))
			expected, _ := pal.origin_index_to_planes(w.index)
			testing.expect(t, origin == expected)
			testing.expect_value(t, r.eval_cost, 16 if cached || w.k == 0 || w.k == 82 else 205_936)
			// the shortcut for undamaged words must agree with the full search
			n := pal.nearest_in_book(book, y)
			testing.expect(t, n.dist == int(r.decode_dist) && n.ties == int(r.fiber_count))
		}
	}
	_, r := pal.pal_decode_bounded(a, .FEISTEL2X2, 16, 40, book[1:])
	testing.expect_value(t, r.status, pal.Palindromia_Status.UNSET)
	_, r = pal.pal_decode_bounded({}, .FEISTEL2X2, 16, 40, book)
	testing.expect_value(t, r.status, pal.Palindromia_Status.REFUSED_OUTSIDE_RADIUS)
}

flip_towards :: proc(from, to: pal.Planes, k: int) -> pal.Planes {
	y, left := from, k
	for i in 0 ..< 256 {
		q := pal.query_mask(u16(i))
		if left > 0 && (from ~ to) & q != {} { y ~= q; left -= 1 }
	}
	return y
}

@(test)
origin_check_accepts_and_refuses :: proc(t: ^testing.T) {
	w, _ := pal.encode_origin(1234, .FEISTEL2X2, 16)
	r := pal.pal_verify_origin(w, pal.VAULT_4X4, 8, .FEISTEL2X2, 16)
	testing.expect(t, r.status == .OK_ORIGIN_VALID && r.origin_index == 1234 && r.vault_leak == 0)
	for i in 0 ..< 256 {
		r = pal.pal_verify_origin(w ~ pal.query_mask(u16(i)), pal.VAULT_4X4, 8, .FEISTEL2X2, 16)
		testing.expect_value(t, r.status, pal.Palindromia_Status.REFUSED_CORRUPTED)
	}
}

@(test)
linear_codes_have_their_measured_distance :: proc(t: ^testing.T) {
	d, n := pal.pal_linear_baseline(.RANDOM_SYSTEMATIC)
	testing.expect(t, d == 96 && n == 1)
	d, n = pal.pal_linear_baseline(.EXTENDED_BCH)
	testing.expect(t, d == 112 && n == 576)
	rng := Rng{5}
	for code in pal.Linear_Code {
		m := u32(below(&rng, 1 << 14))
		y := pal.linear_codeword(code, m)
		for _ in 0 ..< 40 { y ~= pal.query_mask(u16(below(&rng, 256))) }
		near := pal.linear_nearest(code, y)
		testing.expect(t, near.index == m && near.ties == 1)
	}
}

// Every fiber is compared with a plain search over all completions, for every rule.
@(test)
retrodiction_equals_brute_force :: proc(t: ^testing.T) {
	rng := Rng{6}
	for mode in pal.Rule_Mode { for steps in u32(11) ..= 12 { for _ in 0 ..< 6 {
		origin := world(&rng) & world(&rng) & pal.VAULT_8X8
		mass := pal.popcount(origin)
		y := pal.evolve_planes(mode, origin, 0, steps)
		erased: pal.Planes
		m := below(&rng, 11)
		for pal.popcount(erased) < m { erased |= pal.query_mask(u16(below(&rng, 256))) }
		fiber: [1024]u16
		got := pal.pal_retrodict(y, erased, pal.VAULT_8X8, u16(mass), mode, steps, fiber[:])
		n := 0
		found := false
		for a in u32(0) ..< 1 << uint(m) {
			full := pal.complete(y & ~erased, &got.positions, m, a)
			g := pal.grid_from_planes(full)
			for tick := int(steps) - 1; tick >= 0; tick -= 1 { g = pal.scalar_step(mode, g, tick & 1, true) }
			p := pal.grid_to_planes(g)
			if p & ~pal.VAULT_8X8 != {} || pal.popcount(p) != mass { continue }
			testing.expect(t, slice.contains(fiber[:got.receipt.fiber_count], u16(a)))
			n += 1
			found ||= p == origin
		}
		testing.expect(t, found && int(got.receipt.fiber_count) == n)
		testing.expect(t, pal.receipt_verify(got.receipt, 0))
		if n == 1 {
			testing.expect(t, got.receipt.status == .OK_REVERSED && got.origin == origin && got.receipt.best_query_bit == pal.NO_QUERY)
		} else {
			testing.expect(t, got.receipt.status == .REFUSED_FIBER_OPEN && got.origin == {} && erased & pal.query_mask(got.receipt.best_query_bit) != {})
			small: [1]u16
			same := pal.pal_retrodict(y, erased, pal.VAULT_8X8, u16(mass), mode, steps, small[:])
			testing.expect(t, same.receipt == got.receipt && small[0] == fiber[0])
		}
	} } }
}

@(test)
retrodiction_refuses_what_it_cannot_answer :: proc(t: ^testing.T) {
	origin := pal.cell_mask(2, 3) | pal.cell_mask(5, 5)
	y := pal.evolve_planes(.BBM, origin, 0, 12)
	got := pal.pal_retrodict(y, {0x7FFF, 0, 0, 0}, pal.VAULT_8X8, 2, .BBM, 12)
	testing.expect(t, got.receipt.status == .REFUSED_FIBER_OPEN && got.receipt.flags & pal.FLAG_NOT_ENUMERATED != 0)
	got = pal.pal_retrodict(y, {}, pal.VAULT_8X8, 3, .BBM, 12)
	testing.expect(t, got.receipt.status == .REFUSED_CORRUPTED && got.receipt.fiber_count == 0)
	got = pal.pal_retrodict(y, {}, pal.VAULT_8X8, 1, .BBM, 12)
	testing.expect_value(t, got.receipt.status, pal.Palindromia_Status.REFUSED_CORRUPTED)
	got = pal.pal_retrodict(y, {}, pal.VAULT_8X8, 2, .BBM, 12)
	testing.expect(t, got.receipt.status == .OK_REVERSED && got.origin == origin)
}

@(test)
cell_refuses_nonsense_and_receipts_catch_edits :: proc(t: ^testing.T) {
	cell: pal.Palindromia_Cell_128
	testing.expect(t, !pal.receipt_verify({}, 0))
	testing.expect_value(t, pal.cell_evolve(&cell, 4).status, pal.Palindromia_Status.UNSET)
	pal.cell_init(&cell, pal.VAULT_4X4, pal.VAULT_4X4, .HPP)
	start := cell
	testing.expect_value(t, pal.cell_reverse(&cell, 1).status, pal.Palindromia_Status.UNSET)
	testing.expect(t, cell == start)
	r := pal.cell_evolve(&cell, 7)
	testing.expect(t, r.status == .OK_EVOLVED && r.tick_u64 == 7 && r.phase == 1 && r.mass_n == 16 && pal.receipt_verify(r, start.last.origin_root))
	testing.expect(t, !pal.receipt_verify(r, 1))
	raw := transmute([64]u8)r
	for i in 0 ..< 512 {
		bad := raw
		bad[i >> 3] ~= 1 << uint(i & 7)
		testing.expect(t, !pal.receipt_verify(transmute(pal.Palindromia_Receipt_64)bad, start.last.origin_root))
	}
	r = pal.cell_reverse(&cell, 7)
	testing.expect(t, r.status == .OK_REVERSED && cell.planes == start.planes && r.vault_leak == 0)
	pal.cell_init(&cell, {}, {}, .HPP, max(u64))
	testing.expect_value(t, pal.cell_evolve(&cell, 1).status, pal.Palindromia_Status.UNSET)
}

@(test)
sha256_matches_the_standard_library :: proc(t: ^testing.T) {
	data: [300]u8
	rng := Rng{7}
	for &b in data { b = u8(next(&rng)) }
	for n in 0 ..= len(data) {
		want: [32]u8
		hash.hash_bytes_to_buffer(.SHA256, data[:n], want[:])
		testing.expect(t, pal.sha256(data[:n]) == want)
	}
}

@(test)
store_round_trip_damage_and_forgery :: proc(t: ^testing.T) {
	cell: pal.Palindromia_Cell_128
	journal, back: [5]pal.Palindromia_Receipt_64
	pal.cell_init(&cell, pal.VAULT_4X4, pal.VAULT_4X4, .CRITTERS, 3)
	journal[0] = cell.last
	journal[1] = pal.cell_evolve(&cell, 9)
	journal[2] = pal.cell_reverse(&cell, 4)
	journal[3] = pal.cell_evolve(&cell, 0)
	journal[4] = pal.cell_evolve(&cell, 5)
	buf: [1024]u8
	testing.expect_value(t, pal.pal_store_write(buf[:100], &cell, journal[:]), 0)
	testing.expect_value(t, pal.pal_store_write(buf[:], &cell, journal[:4]), 0)
	n := pal.pal_store_write(buf[:], &cell, journal[:])
	testing.expect_value(t, n, pal.store_size(5))
	loaded, count, err := pal.pal_store_read(buf[:n], back[:])
	testing.expect(t, err == .None && count == 5 && loaded == cell && back == journal)
	testing.expect(t, pal.journal_replay(&loaded, back[:]))
	for i in 0 ..< n { for bit in 0 ..< 8 {
		buf[i] ~= 1 << uint(bit)
		_, _, err = pal.pal_store_read(buf[:n], back[:])
		testing.expect(t, err != .None)
		buf[i] ~= 1 << uint(bit)
	} }
	for cut in 0 ..< n {
		_, _, err = pal.pal_store_read(buf[:cut], back[:])
		testing.expect(t, err != .None)
	}
	// A forger who recomputes the checksum still has to get past the receipts, and must not crash the reader.
	for i in 0 ..< n - 32 {
		forged := buf
		forged[i] ~= 0xFF
		sum := pal.sha256(forged[:n - 32])
		copy(forged[n - 32:n], sum[:])
		_, _, err = pal.pal_store_read(forged[:n], back[:])
		testing.expect(t, err != .None)
	}
	// A forger who also reseals the chain is caught by replaying it.
	lie := journal
	lie[1].mass_n += 1
	root := lie[0].origin_root
	for &r in lie[1:] { pal.receipt_seal(&r, root); root = r.origin_root }
	liar := cell
	liar.last = lie[4]
	testing.expect(t, pal.pal_store_write(buf[:], &liar, lie[:]) == n)
	testing.expect(t, !pal.journal_replay(&liar, lie[:]))
}

// At the normal radius a tie is also out of range, so the tie rule needs a wider radius to be tested alone.
@(test)
a_tie_is_refused_even_inside_the_radius :: proc(t: ^testing.T) {
	a, _ := pal.encode_origin(6043, .FEISTEL2X2, 16)
	b, _ := pal.encode_origin(7045, .FEISTEL2X2, 16)
	y := flip_towards(a, b, 41)
	testing.expect(t, pal.distance(y, a) == 41 && pal.distance(y, b) == 41)
	_, r := pal.pal_decode_bounded(y, .FEISTEL2X2, 16, 41)
	testing.expect_value(t, r.status, pal.Palindromia_Status.REFUSED_AMBIGUOUS_TIE)
	testing.expect(t, r.fiber_count == 2 && r.origin_index == pal.NO_INDEX)
}

// Some entries are never read by the origin numbering, so check the whole table.
@(test)
choose_table_follows_pascals_rule :: proc(t: ^testing.T) {
	table := pal.CHOOSE
	for n in 0 ..< 16 { for k in 0 ..< 9 {
		want := u16(1)
		if k > 0 { want = 0 if n == 0 else table[n - 1][k - 1] + table[n - 1][k] }
		testing.expect_value(t, table[n][k], want)
	} }
}
