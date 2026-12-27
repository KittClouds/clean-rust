package dioscuri_test

import mi "../../mimesis/src"
import di "../src"
import "core:testing"

OWN :: di.OWN
Row :: di.Row

fn :: proc(run: di.Run, args: []di.Arg, outs: []u8) -> (f: di.Fn) {
	f.run, f.n, f.m, f.safe = run, len(args), len(outs), 1 << uint(OWN)
	copy(f.args[:], args)
	copy(f.outs[:], outs)
	return
}
U64, U32, U8, I32, BIT :: di.Arg{64, false, false}, di.Arg{32, false, false}, di.Arg{8, false, false}, di.Arg{32, true, false}, di.Arg{1, false, false}

minus :: proc "contextless" (a, r: ^[8]u64) {r[0] = a[0] - a[1]}
minus_turned :: proc "contextless" (a, r: ^[8]u64) {r[0] = a[1] - a[0]}
mostly_minus :: proc "contextless" (a, r: ^[8]u64) {r[0] = a[0] - a[1] + u64(a[0] == 0x0123_4567_89AB_CDEF)}
clamp :: proc "contextless" (a, r: ^[8]u64) {r[0] = min(max(a[0], a[1]), a[2])}
first_of :: proc "contextless" (a, r: ^[8]u64) {r[0] = a[0]}
seven :: proc "contextless" (a, r: ^[8]u64) {r[0] = 7}
count8 :: proc "contextless" (a, r: ^[8]u64) {
	for x := a[0]; x != 0; x &= x - 1 {r[0] += 1}
}
turn :: proc "contextless" (x: u64) -> u64 {return x ~ x >> 7 ~ x << 9}
turn_one :: proc "contextless" (a, r: ^[8]u64) {r[0] = turn(a[0])}
turn_two :: proc "contextless" (a, r: ^[8]u64) {
	y := turn(a[0] | a[1] << 32)
	r[0], r[1] = y & 0xFFFF_FFFF, y >> 32
}
low_sign :: proc "contextless" (a, r: ^[8]u64) {r[0] = 0 - (a[0] & 1)}
bump :: proc "contextless" (a, r: ^[8]u64) {r[0], r[1] = a[0] * 5, a[0] + 1}

rows_at :: proc(level: int, seed: u32, n := 512) -> []Row {
	rows := make([]Row, n, context.temp_allocator)
	di.rows_of(level, seed, rows)
	return rows
}

@(test)
orders_are_all_different :: proc(t: ^testing.T) {
	seen: [24][8]u8
	for k in 0 ..< 24 {
		seen[k] = di.order_of(4, k)
		sum := 0
		for v in seen[k][:4] {sum |= 1 << v}
		testing.expect_value(t, sum, 15)
		for j in 0 ..< k {testing.expect(t, seen[j] != seen[k])}
	}
	testing.expect_value(t, di.order_of(4, 0), [8]u8{0, 1, 2, 3, 4, 5, 6, 7})
	testing.expect_value(t, di.order_of(6, 0), [8]u8{0, 1, 2, 3, 4, 5, 6, 7})
	testing.expect_value(t, [4]int{di.orders(1), di.orders(3), di.orders(4), di.orders(5)}, [4]int{1, 6, 24, 1})
}

@(test)
numbers_are_cut_to_size :: proc(t: ^testing.T) {
	testing.expect_value(t, di.cut(0xFFF, U8, OWN), 0xFF)
	testing.expect_value(t, di.cut(0x8000_0001, I32, OWN), 0xFFFF_FFFF_8000_0001)
	testing.expect_value(t, di.cut(6, BIT, OWN), 0)
	testing.expect_value(t, di.cut(0xFFF, U64, 7), 0xFF) // 8 bits
	testing.expect_value(t, di.cut(0x80, U64, 8), 0xFFFF_FFFF_FFFF_FF80) // 8 bits signed
	testing.expect_value(t, di.LEVELS[7], di.Level{8, false})
	testing.expect_value(t, di.LEVELS[8], di.Level{8, true})
}

@(test)
levels_that_an_argument_can_hold :: proc(t: ^testing.T) {
	f := fn(minus, {U8, U64}, {64})
	testing.expect(t, di.holds(&f, 7) && !di.holds(&f, 8) && !di.holds(&f, 9) && di.holds(&f, OWN))
	g := fn(minus, {I32, BIT}, {64})
	testing.expect(t, di.holds(&g, 12) && !di.holds(&g, 13) && di.holds(&g, 14) && !di.holds(&g, 15))
	only_bits := fn(minus, {BIT, BIT}, {64})
	testing.expect(t, !di.holds(&only_bits, 0) && di.holds(&only_bits, OWN))
}

@(test)
pokes_are_of_every_kind :: proc(t: ^testing.T) {
	rows := rows_at(OWN, 3, 4096)
	small, sparse, none, all, top, near, wide: int
	for row in rows {
		for v, c in row {
			ones := 0
			for x := v; x != 0; x &= x - 1 {ones += 1}
			small += int(v < 16)
			sparse += int(ones <= 2)
			none += int(v == 0)
			all += int(v == max(u64))
			top += int(v == 1 << 63)
			near += int(c > 0 && v - row[c - 1] < 4)
			wide += int(ones > 20 && ones < 44)
		}
	}
	testing.expect(t, small > 3000 && sparse > 5000 && none > 300 && all > 100 && top > 20 && near > 3000 && wide > 14000)
	testing.expect(t, rows[0] != rows_at(OWN, 4)[0] && rows[0] != rows_at(OWN - 1, 3)[0])
}

@(test)
every_word_is_tried_everywhere :: proc(t: ^testing.T) {
	words := [2]u64{1000, 1 << 40}
	rows: [2 * di.WORD_POKES + 5]Row
	di.words_of(OWN, 9, words[:], rows[:])
	for w in words {
		for d in u64(0) ..< 3 {
			for c in 0 ..< 8 {
				found := false
				for row in rows {found ||= row[c] == w + d - 1}
				testing.expectf(t, found, "%d in column %d", w + d - 1, c)
			}
		}
	}
	plain := rows_at(OWN, 9, len(rows))
	testing.expect(t, rows[len(rows) - 1] == plain[len(rows) - 1])
}

@(test)
few_bits_means_every_input :: proc(t: ^testing.T) {
	f := fn(minus, {U8, BIT, {5, false, false}}, {64})
	testing.expect_value(t, di.few_bits(&f), 14)
	seen: [1 << 14]bool
	o := di.order_of(3, 3)
	for j in u64(0) ..< 1 << 14 {
		row := di.every(&f, o, j)
		at := di.cut(row[o[0]], f.args[0], OWN) | di.cut(row[o[1]], f.args[1], OWN) << 8 | di.cut(row[o[2]], f.args[2], OWN) << 9
		testing.expect(t, !seen[at])
		seen[at] = true
	}
	g := fn(minus, {U8, U8, BIT}, {64})
	testing.expect_value(t, di.few_bits(&g), 0)
}

@(test)
order_of_arguments_does_not_matter :: proc(t: ^testing.T) {
	rows, more := rows_at(OWN, 1), rows_at(OWN, 2)
	a, b := fn(minus, {U64, U64}, {64}), fn(minus_turned, {U64, U64}, {64})
	p, q := di.print_of(&a, OWN, rows), di.print_of(&b, OWN, rows)
	testing.expect(t, p.hash == q.hash && p.order != q.order && p.tried)
	testing.expect_value(t, di.second_of(&a, OWN, p.order, more), di.second_of(&b, OWN, q.order, more))
	testing.expect(t, di.second_of(&a, OWN, 0, more) != di.second_of(&b, OWN, 0, more))
	differ, _ := di.duel(&a, &b, OWN, p.order, q.order, more)
	testing.expect_value(t, differ, 0)
	differ, _ = di.duel(&a, &b, OWN, 0, 0, more)
	testing.expect(t, differ > 300)
	// mixed types: the shapes follow the arguments
	c, d := fn(minus, {U64, U32}, {64}), fn(minus_turned, {U32, U64}, {64})
	testing.expect_value(t, di.print_of(&c, OWN, rows).hash, di.print_of(&d, OWN, rows).hash)
	e := fn(minus, {U32, U64}, {64})
	testing.expect(t, di.print_of(&c, OWN, rows).hash != di.print_of(&e, OWN, rows).hash)
}

@(test)
other_types_have_other_prints :: proc(t: ^testing.T) {
	rows := rows_at(OWN, 1)
	a, b, c := fn(first_of, {U8}, {64}), fn(first_of, {{8, true, false}}, {64}), fn(first_of, {{8, false, true}}, {64})
	x := [3]u64{di.shape_of(&a, OWN, di.order_of(1, 0)), di.shape_of(&b, OWN, di.order_of(1, 0)), di.shape_of(&c, OWN, di.order_of(1, 0))}
	testing.expect(t, x[0] != x[1] && x[0] != x[2] && x[1] != x[2])
	// below OWN only bools and cells count
	d := fn(first_of, {U64}, {64})
	testing.expect_value(t, di.print_of(&a, 5, rows).hash, di.print_of(&d, 5, rows).hash)
	two := fn(first_of, {U8}, {64, 64})
	testing.expect(t, di.print_of(&two, OWN, rows).hash != di.print_of(&a, OWN, rows).hash)
}

@(test)
a_rare_exception_is_found :: proc(t: ^testing.T) {
	a, b := fn(minus, {U64, U64}, {64}), fn(mostly_minus, {U64, U64}, {64})
	rows := rows_at(OWN, 1)
	p, q := di.print_of(&a, OWN, rows), di.print_of(&b, OWN, rows)
	testing.expect_value(t, p.hash, q.hash) // pokes alone do not see it
	words := [1]u64{0x0123_4567_89AB_CDEF}
	second: [64]Row
	di.words_of(OWN, 2, words[:], second[:])
	testing.expect(t, di.second_of(&a, OWN, p.order, second[:]) != di.second_of(&b, OWN, q.order, second[:]))
	differ, at := di.duel(&a, &b, OWN, p.order, q.order, second[:])
	testing.expect(t, differ > 0)
	testing.expect_value(t, at[di.order_of(2, p.order)[0]], words[0])
}

@(test)
who_has_something_to_say :: proc(t: ^testing.T) {
	rows := rows_at(OWN, 1)
	a, b, c, d := fn(seven, {U64}, {64}), fn(first_of, {U64, U64}, {64}), fn(clamp, {U64, U64, U64}, {64}), fn(minus, {U64, U64}, {64})
	testing.expect_value(t, di.print_of(&a, OWN, rows).speaks, 0)
	testing.expect_value(t, di.print_of(&b, OWN, rows).speaks, 0)
	testing.expect(t, di.print_of(&c, OWN, rows).speaks > di.ENOUGH) // always one of its arguments, but not always the same
	testing.expect(t, di.print_of(&d, OWN, rows).speaks > 300)
}

@(test)
where_two_functions_meet :: proc(t: ^testing.T) {
	a, b, c := fn(minus, {U64, U32}, {64}), fn(minus, {U32, U64}, {64}), fn(minus, {U32, U32}, {64})
	for f in ([3]^di.Fn{&a, &b, &c}) {
		f.safe = 0
		for level in 0 ..< len(di.LEVELS) {f.safe |= u32(di.holds(f, level)) << uint(level)}
	}
	testing.expect_value(t, di.meet_at(&a, &b), OWN)
	testing.expect_value(t, di.meet_at(&a, &c), 13) // 32 bits
	c.safe &= 0xFF
	testing.expect_value(t, di.meet_at(&a, &c), 7)
	b.safe &~= 1 << uint(OWN)
	testing.expect_value(t, di.meet_at(&a, &b), 13)
	c.m = 2
	testing.expect_value(t, di.meet_at(&a, &c), -1)
	testing.expect(t, !di.same_types(&a, &c))
	twice := fn(minus, {U64, U64}, {64})
	testing.expect(t, !di.same_types(&twice, &a) && di.same_types(&twice, &twice)) // each argument needs its own partner
}

@(test)
near_is_counted_where_it_matters :: proc(t: ^testing.T) {
	a, b := [8]u64{0, 0, 0, 5, 6, 7, 0, 0}, [8]u64{0, 0, 0, 5, 6, 8, 0, 1}
	x, y := [8]bool{3 = true, 4 = true, 5 = true}, [8]bool{3 = true, 4 = true, 5 = true}
	testing.expect_value(t, di.near_of(a[:], b[:], x[:], y[:]), di.Near{told = 4, agree = 2, differ = 2})
	c: di.Common
	for v in ([6]u64{9, 4, 4, 9, 4, 4}) {di.vote(&c, v)}
	testing.expect_value(t, c.held, 4)
	f := fn(minus, {U64, U64}, {64})
	row, r := Row{9, 5, 0, 0, 0, 0, 0, 0}, [8]u64{0 = 4}
	testing.expect(t, di.says_something(&f, &row, OWN, &r, 0) && !di.says_something(&f, &row, OWN, &r, 4))
	r[0] = 5
	testing.expect(t, !di.says_something(&f, &row, OWN, &r, 0)) // an argument handed back
	two := [8]u64{1, 2, 0, 0, 0, 0, 0, 0}
	other := [8]u64{1, 3, 0, 0, 0, 0, 0, 0}
	testing.expect(t, di.digest(&two, 2) != di.digest(&other, 2) && di.digest(&two, 1) == 1)
}

face_of :: proc(f: ^di.Fn, level: int) -> (u64, int, mi.Kind, bool) {
	rows := [2][]Row{rows_at(level, 1, 2048), rows_at(level, 2, 2048)}
	in_: di.Inside
	b := di.box_of(f, level, 0, rows, &in_)
	mind, mask := new(mi.Mind), new(mi.Mask)
	defer free(mind)
	defer free(mask)
	mi.meet(mind, &b, mask, 5)
	return mi.fold(mi.face(mask), in_.sign), mask.outs, mask.kind, mi.sure_wires(mask) == mi.low_bits(mask.outs)
}

@(test)
mimesis_sees_through_the_packing :: proc(t: ^testing.T) {
	one, two := fn(turn_one, {U64}, {64}), fn(turn_two, {U32, U32}, {32, 32})
	testing.expect_value(t, di.meet_at(&one, &two), -1)
	x, wx, _, sx := face_of(&one, OWN)
	y, wy, _, sy := face_of(&two, OWN)
	testing.expect(t, x == y && wx == 64 && wy == 64 && sx && sy)
	narrow, wide := fn(count8, {U8}, {8}), fn(count8, {U8}, {64})
	p, wp, _, _ := face_of(&narrow, OWN)
	q, wq, _, _ := face_of(&wide, OWN)
	testing.expect(t, p == q && wp == 4 && wq == 4)
	signed, plain := fn(low_sign, {U8}, {64}), fn(count8, {BIT}, {64})
	_, ws, _, _ := face_of(&signed, OWN)
	_, wq, _, _ = face_of(&plain, OWN)
	testing.expect(t, ws == 1 && wq == 1)
	// the same single wire, once a sign and once a one
	in_, in_2: di.Inside
	rows := [2][]Row{rows_at(OWN, 1), rows_at(OWN, 2)}
	di.box_of(&signed, OWN, 0, rows, &in_)
	di.box_of(&plain, OWN, 0, rows, &in_2)
	testing.expect(t, in_.sign == 1 && in_2.sign == 0)
	b := di.box_of(&two, OWN, 1, rows, &in_) // the second number first
	testing.expect_value(t, b.step(b.inside, 3 << 32 | 1), turn(1 << 32 | 3) & 0xFFFF_FFFF | turn(1 << 32 | 3) >> 32 << 32)
}

@(test)
what_fits_into_a_box :: proc(t: ^testing.T) {
	all := ~u32(0)
	f := fn(minus, {U64, U64}, {64})
	f.safe = all
	testing.expect_value(t, di.box_level(&f), 14) // twice 32 wires
	g := fn(turn_two, {U32, U32}, {32, 32})
	g.safe = all
	testing.expect_value(t, di.box_level(&g), OWN)
	h := fn(bump, {{64, false, true}}, {64, 64})
	h.safe = all
	testing.expect_value(t, di.box_level(&h), -1) // 128 wires out
}
