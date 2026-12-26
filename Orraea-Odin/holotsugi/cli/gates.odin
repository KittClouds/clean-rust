package main

import "core:fmt"
import "core:math/bits"
import "core:mem"
import "core:strings"
import ht "../src"

Gate :: struct { name: string, checks, failed: int }

check :: proc(g: ^Gate, ok: bool, what: string) {
	g.checks += 1
	if ok { return }
	g.failed += 1
	if g.failed <= 3 { fmt.eprintln(g.name, "FAILED:", what) }
}

next :: proc(s: ^u64) -> u64 {
	s^ += 0x9e37_79b9_7f4a_7c15
	z := s^
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

some :: proc(s: ^u64, n: int, not: u64 = 0) -> (w: u64) { // n different cells
	for int(bits.count_ones(w)) < n { w |= 1 << (next(s) & 63) &~ not }
	return
}

// The rival: the byte written eight times, one copy to a row. Lost cells do not vote; a tie is lost.
copies :: proc(value: u8, wrong, lost: u64) -> bool {
	for x in uint(0)..<8 {
		right, all := 0, 0
		for y in uint(0)..<8 {
			if lost >> (x + 8 * y) & 1 == 1 { continue }
			all += 1
			right += int(wrong >> (x + 8 * y) & 1 == 0)
		}
		if 2 * right <= all { return false }
	}
	return true
}

gates :: proc(b: ^strings.Builder, track: ^mem.Tracking_Allocator) -> bool {
	g := [?]Gate{{name = "law"}, {name = "lost"}, {name = "wrong"}, {name = "both"}, {name = "records"}, {name = "eight"}, {name = "memory"}}
	fmt.sbprint(b, "{\"tile\":\"holotsugi-a001\"")
	law(b, &g[0])
	lost(b, &g[1])
	wrong(b, &g[2])
	both(b, &g[3])
	records(b, &g[4])
	eight(b, &g[5])
	memory(b, &g[6], track)
	fmt.sbprint(b, ",\n\"gates\":{")
	good := true
	for x, i in g {
		fmt.sbprintf(b, "%s\"%s\":{{\"checks\":%d,\"failed\":%d}}", "," if i > 0 else "", x.name, x.checks, x.failed)
		fmt.println("PASS" if x.failed == 0 else "FAIL", x.name, x.checks, "checks")
		good &= x.failed == 0
	}
	fmt.sbprint(b, "}}\n")
	return good
}

law :: proc(b: ^strings.Builder, g: ^Gate) {
	weight: [65]int
	fmt.sbprint(b, ",\n\"sheets\":[")
	for v in 0..<256 {
		s := ht.sow(u8(v))
		weight[bits.count_ones(u64(s))] += 1
		got, sound := ht.read(s)
		check(g, sound && int(got) == v, "a fresh sheet reads as its byte")
		for i in uint(0)..<64 { // the law written out, cell by cell
			x, y := i & 7, i >> 3
			n := s >> i & 1 + s >> ((x + 1) & 7 + 8 * y) & 1 + s >> ((x + 7) & 7 + 8 * y) & 1 + s >> (x + 8 * ((y + 1) & 7)) & 1
			check(g, n & 1 == 0, "every T is even")
		}
		check(g, u64(s) >> 32 == u64(s) & 0xFFFF_FFFF, "the lower half repeats the upper one")
		fmt.sbprintf(b, "%s%d", "," if v > 0 else "", u64(s))
	}
	fmt.sbprint(b, "],\n\"weights\":[")
	first := true
	for n, i in weight {
		if n == 0 { continue }
		check(g, i == 0 || i > ht.SAFE, "two sheets differ in more than 23 cells")
		fmt.sbprintf(b, "%s[%d,%d]", "" if first else ",", i, n)
		first = false
	}
	fmt.sbprint(b, "]")
}

MOST :: 30_000_000

// Looks for a set of lost cells that cannot regrow: every T misses none or at least two. Each T that misses one must get another.
stuck :: proc(set, barred: u64, limit: int, looked: ^int) -> u64 {
	looked^ += 1
	if looked^ > MOST { return ~u64(0) } // a sound law needs 18,072,522 looks
	alone := lonely(set)
	if alone == 0 { return set }
	if int(bits.count_ones(set)) + (int(bits.count_ones(alone)) + 3) >> 2 > limit { return 0 } // a cell helps four Ts at most
	best, room := u64(0), 9
	for x := alone; x != 0; x &= x - 1 {
		m := x & -x
		free := (m | ht.left(m) | ht.right(m) | ht.above(m)) &~ (set | barred)
		n := int(bits.count_ones(free))
		if n < room { best, room = free, n }
	}
	ban := barred
	for x := best; x != 0; x &= x - 1 {
		if got := stuck(set | x & -x, ban, limit, looked); got != 0 { return got }
		ban |= x & -x
	}
	return 0
}

lonely :: proc(w: u64) -> (out: u64) {
	a, b, c, d := w, ht.right(w), ht.left(w), ht.below(w)
	return (a &~ b &~ c &~ d) | (b &~ a &~ c &~ d) | (c &~ a &~ b &~ d) | (d &~ a &~ b &~ c)
}

lost :: proc(b: ^strings.Builder, g: ^Gate) {
	looked, more := 0, 0
	check(g, stuck(1, 0, ht.SAFE, &looked) == 0, "every loss of 23 cells must regrow")
	found := stuck(1, 0, ht.SAFE + 1, &more)
	check(g, bits.count_ones(found) == 24, "some loss of 24 cells must not regrow")
	_, still, _ := ht.regrow(ht.sow(77), ht.Cells(found))
	check(g, u64(still) == found, "nothing of it regrows")
	fmt.sbprintf(b, ",\n\"stuck\":{{\"looked\":%d,\"up_to\":%d,\"example_of_24\":%d}},\n\"holes\":[", looked, ht.SAFE, found)
	for h in 1..=8 {
		for w in 1..=8 {
			most := 0
			for p in 0..<64 {
				hole: u64
				for y in 0..<h { for x in 0..<w { hole |= 1 << uint((p + x) & 7 + 8 * ((p >> 3 + y) & 7)) } }
				s := ht.sow(u8(37 * p + 11 * w + h))
				back, left, beats := ht.regrow(s ~ ht.Sheet(hole), ht.Cells(hole))
				if w == 8 && h == 8 || w >= 7 && h == 8 { check(g, left != 0, "too large a hole cannot close"); beats = -1 } else { check(g, left == 0 && back == s, "a hole must close") }
				most = beats if p == 0 else max(most, beats)
			}
			fmt.sbprintf(b, "%s%d", "," if h + w > 2 else "", most)
		}
	}
	fmt.sbprint(b, "],\n\"lost\":[")
	for n, i in LOST {
		s := u64(0x4854_0001 + i << 32)
		healed, possible, rival := 0, 0, 0
		for _ in 0..<TRIALS {
			v := u8(next(&s))
			gone := some(&s, n)
			start := ht.sow(v)
			back, left, _ := ht.regrow(start ~ ht.Sheet(next(&s) & gone), ht.Cells(gone))
			healed += int(left == 0)
			if left == 0 { check(g, back == start, "what regrows must be right") }
			_, _, clear := ht.recognise(start, ht.Cells(gone))
			possible += int(clear)
			rival += int(copies(v, 0, gone))
		}
		check(g, n > ht.SAFE || healed == TRIALS, "up to 23 lost cells always regrow")
		fmt.sbprintf(b, "%s[%d,%d,%d,%d]", "," if i > 0 else "", n, healed, possible, rival)
	}
	fmt.sbprint(b, "]")
}

TRIALS :: 10_000
LOST :: [12]int{7, 8, 12, 16, 23, 32, 40, 44, 48, 52, 56, 60}
WRONG :: [14]int{1, 2, 3, 4, 5, 6, 8, 10, 11, 12, 14, 16, 18, 20}

wrong :: proc(b: ^strings.Builder, g: ^Gate) {
	// All ways to have one, two or three wrong cells. The law is the same everywhere and for every byte, so cell 0 can be one of them.
	all, healed, false_: [4]int
	try :: proc(g: ^Gate, n: int, w: u64, all, healed, false_: ^[4]int) {
		all[n] += 1
		s := ht.sow(u8(w * 0x9E37_79B9_7F4A_7C15 >> 56))
		m, sound := ht.doubt(s ~ ht.Sheet(w))
		healed[n] += int(sound && m == s)
		false_[n] += int(sound && m != s)
		v, k, clear := ht.recognise(s ~ ht.Sheet(w))
		check(g, clear && k == n && ht.sow(v) == s, "up to three wrong cells are recognised")
	}
	try(g, 1, 1, &all, &healed, &false_)
	for p in uint(1)..<64 {
		try(g, 2, 1 | 1 << p, &all, &healed, &false_)
		for q in p + 1..<64 { try(g, 3, 1 | 1 << p | 1 << q, &all, &healed, &false_) }
	}
	check(g, healed[1] == all[1] && healed[2] == all[2] && false_ == {}, "neighbours must mend one and two wrong cells")
	fmt.sbprintf(b, ",\n\"all_wrong\":[[1,%d,%d],[2,%d,%d],[3,%d,%d]],\n\"wrong\":[", all[1], healed[1], all[2], healed[2], all[3], healed[3])
	for n, i in WRONG {
		s := u64(0x4854_0002 + i << 32)
		by_neighbours, misled, by_sight, mistaken, rival := 0, 0, 0, 0, 0
		for _ in 0..<TRIALS {
			v := u8(next(&s))
			w := some(&s, n)
			start := ht.sow(v)
			hurt := start ~ ht.Sheet(w)
			_, sound_now := ht.read(hurt)
			check(g, n > ht.SAFE || ht.broken(hurt) != 0 && !sound_now, "damage must be noticed")
			m, sound := ht.doubt(hurt)
			by_neighbours += int(sound && m == start)
			misled += int(sound && m != start)
			got, _, clear := ht.recognise(hurt)
			by_sight += int(clear && got == v)
			mistaken += int(clear && got != v)
			rival += int(copies(v, w, 0))
		}
		check(g, n > 11 || by_sight == TRIALS, "up to 11 wrong cells are always recognised")
		fmt.sbprintf(b, "%s[%d,%d,%d,%d,%d,%d]", "," if i > 0 else "", n, by_neighbours, misled, by_sight, mistaken, rival)
	}
	fmt.sbprint(b, "]")
}

both :: proc(b: ^strings.Builder, g: ^Gate) {
	fmt.sbprint(b, ",\n\"both\":[")
	for bad in 0..=11 {
		s := u64(0x4854_0003 + bad << 32)
		gone := ht.SAFE - 2 * bad
		good, rival := 0, 0
		for _ in 0..<2000 {
			v := u8(next(&s))
			l := some(&s, gone)
			w := some(&s, bad, l)
			got, n, clear := ht.recognise(ht.sow(v) ~ ht.Sheet(w | l & next(&s)), ht.Cells(l))
			good += int(clear && got == v && n == bad)
			rival += int(copies(v, w, l))
		}
		check(g, good == 2000, "2 x wrong + lost up to 23 must be recognised")
		fmt.sbprintf(b, "%s[%d,%d,%d,%d]", "," if bad > 0 else "", bad, gone, good, rival)
	}
	// Twelve wrong cells can lie halfway between two sheets. Then the answer must be: not clear.
	other := u64(ht.sow(1))
	for v in 2..<256 { if x := u64(ht.sow(u8(v))); bits.count_ones(x) == 24 { other = x; break } }
	half: u64
	for x := other; x != 0 && bits.count_ones(half) < 12; x &= x - 1 { half |= x & -x }
	_, n, clear := ht.recognise(ht.Sheet(half))
	check(g, !clear && n == 12, "a tie must be refused")
	_, _, clear = ht.recognise(ht.sow(5), ~ht.Cells(0))
	check(g, !clear, "nothing can be read from nothing")
	_, left, beats := ht.regrow(ht.sow(5), ~ht.Cells(0))
	check(g, left == ~ht.Cells(0) && beats == 0, "nothing regrows from nothing")
	fmt.sbprintf(b, "],\n\"tie_of_12\":%d", half)
}

records :: proc(b: ^strings.Builder, g: ^Gate) {
	s := u64(0x4854_0004)
	for _ in 0..<2000 {
		record: [16]u8
		for &r in record { r = u8(next(&s)) }
		sheet, sum := ht.Sheet(0), u8(0)
		for r in record { sheet = ht.add(sheet, r); sum ~= r }
		v, sound := ht.read(sheet)
		check(g, sound && v == sum, "a pile of records is a sheet")
		hurt := sheet ~ ht.Sheet(some(&s, 11)) // damage first, then change what is stored
		hurt = ht.add(hurt, record[3])
		got, n, clear := ht.recognise(hurt)
		check(g, clear && n == 11 && got == sum ~ record[3], "a record can be taken out of a damaged sheet")
	}
	least := 64
	for i in uint(0)..<8 { least = min(least, int(bits.count_ones(u64(ht.sow(1 << i))))) }
	check(g, least >= 24, "every bit of the byte lies in at least 24 cells")
	fmt.sbprintf(b, ",\n\"cells_that_carry_a_bit\":%d", least)
}

eight :: proc(b: ^strings.Builder, g: ^Gate) {
	s := u64(0x4854_0005)
	text := [8]u8{'K', 'I', 'N', 'T', 'S', 'U', 'G', 'I'}
	e := ht.sow_eight(text)
	fmt.sbprint(b, ",\n\"eight\":[")
	for v, i in e { fmt.sbprintf(b, "%s%d", "," if i > 0 else "", u64(v)) }
	for _ in 0..<2000 {
		l := some(&s, 23)
		x := e
		for &v in x { v ~= ht.Sheet(next(&s) & l) }
		whole, left := ht.regrow_eight(x, ht.Cells(l))
		check(g, left == 0 && whole == e, "eight sheets regrow together")
		w := some(&s, 11)
		x = e
		for &v in x { v ~= ht.Sheet(next(&s) & w) }
		got, clear := ht.recognise_eight(x)
		check(g, clear && got == text, "eight sheets are recognised together")
	}
	_, clear := ht.recognise_eight(e, ~ht.Cells(0))
	check(g, !clear, "eight lost sheets are not clear")
	half := ht.sow(1) // of its 24 or more lit cells keep half: as near to sheet 0 as to sheet 1
	for int(bits.count_ones(u64(half))) * 2 > int(bits.count_ones(u64(ht.sow(1)))) { half &= half - 1 }
	e[0] = half
	_, clear = ht.recognise_eight(e)
	check(g, !clear, "one unclear sheet of eight is enough")
	fmt.sbprint(b, "]")
}

memory :: proc(b: ^strings.Builder, g: ^Gate, track: ^mem.Tracking_Allocator) {
	context.temp_allocator = context.allocator
	before := track.total_allocation_count
	x := u64(1)
	for i in 0..<10_000 {
		s := ht.add(ht.sow(u8(i)), u8(x))
		w, _, _ := ht.regrow(s, ht.Cells(x))
		m, _ := ht.doubt(w ~ ht.Sheet(x & 0xF0F))
		v, _, _ := ht.recognise(m)
		e, _ := ht.regrow_eight(ht.sow_eight({v, 1, 2, 3, 4, 5, 6, 7}), 0xFF)
		x = x * 6364136223846793005 + u64(e[0]) + 1
	}
	check(g, track.total_allocation_count == before, "a call used the heap")
	check(g, size_of(ht.Sheet) == 8 && size_of(ht.Eight) == 64, "sizes")
	fmt.sbprintf(b, ",\n\"memory\":{{\"bytes\":%d,\"bytes_of_eight\":%d,\"rounds\":10000,\"heap_calls\":%d,\"sink\":%d}}", size_of(ht.Sheet), size_of(ht.Eight), track.total_allocation_count - before, x)
}
