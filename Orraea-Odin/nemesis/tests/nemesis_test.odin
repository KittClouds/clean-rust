package nemesis_test

import cold "../cold"
import nm "../src"
import "core:testing"

FADE :: 0x3_001_700_1AB_000 // a = r + x; b = r >> 3; r = a - b

@(test)
programs_have_one_name :: proc(t: ^testing.T) {
	p, ok := nm.decode(FADE)
	testing.expect(t, ok && p.n == 3 && p.steps[0] == {.ADD, nm.R, nm.X} && p.steps[1] == {.SAR3, nm.R, 0} && p.steps[2] == {.SUB, 10, 11})
	testing.expect_value(t, nm.encode(p), u64(FADE))
	BAD := [?]u64{0, 0x5_001_001_001_001, 0x1_001_001_000_000, 0x1_0A1_000_000_000, 0x2_001_0B1_000_000, 0x1_911_000_000_000, 0x1_701_000_000_000}
	for code in BAD {
		_, fine := nm.decode(code)
		testing.expect(t, !fine)
	}
}

@(test)
tables_follow_the_program :: proc(t: ^testing.T) {
	w := new(nm.Work)
	defer free(w)
	nm.work_start(w, nm.domain_of(.SIGNED), nil)
	p, _ := nm.decode(FADE)
	table := cast(^[17][256]i8)nm.program_table(w, p)
	for x in -8 ..= 8 {
		for r in -128 ..< 128 {
			testing.expect_value(t, int(table[x + 8][r + 128]), clamp(clamp(r + x, -128, 127) - (r >> 3), -128, 127))
		}
	}
}

@(test)
machines_forget_names_but_not_order :: proc(t: ^testing.T) {
	w := new(nm.Work)
	defer free(w)
	nm.work_start(w, nm.domain_of(.ONE_HOT), nil)
	print_of :: proc(w: ^nm.Work, code: u64) -> (u64, int) {
		p, _ := nm.decode(code)
		return nm.machine_print(nm.program_table(w, p), &w.d)
	}
	same, n := print_of(w, 0x1_001_000_000_000) // r + x
	testing.expect_value(t, n, 17) // 0, 8 .. 120, 127
	half, m := print_of(w, 0x2_410_0A0_000_000) // a = max(x, r); r = r + a: other steps, other states
	testing.expect(t, half != same || m != n)
	last, k := print_of(w, 0x1_011_000_000_000) // x + x
	zero, _ := print_of(w, 0x2_612_00A_000_000) // the input halved twice over: same order, other numbers
	testing.expect(t, k == 2 && last != same && zero != same)
	a, _ := print_of(w, 0x1_510_000_000_000) // x >> 1
	b, _ := print_of(w, 0x1_610_000_000_000) // x >> 2
	c, _ := print_of(w, 0x1_810_000_000_000) // x >> 4, always zero
	testing.expect(t, a == last && b == last && c != last)
	up, _ := print_of(w, 0x1_206_000_000_000) // r ^ 8 goes 0, 8, 0; r ^ (0 - 8) goes 0, -8, 0
	down, _ := print_of(w, 0x2_126_20A_000_000)
	testing.expect(t, up != down)
}

@(test)
census_keeps_the_smallest :: proc(t: ^testing.T) {
	slots: [4]nm.Slot
	testing.expect(t, nm.census_add(slots[:], 5, 90) && nm.census_add(slots[:], 5, 30) && nm.census_add(slots[:], 5, 60))
	testing.expect_value(t, nm.census_find(slots[:], 5), u64(30))
	testing.expect_value(t, nm.census_find(slots[:], 7), u64(0))
	testing.expect(t, nm.census_add(slots[:], 7, 1) && nm.census_add(slots[:], 9, 2) && nm.census_add(slots[:], 11, 3))
	testing.expect(t, !nm.census_add(slots[:], 13, 4) && nm.census_add(slots[:], 11, 2)) // full, but known ones still count
	testing.expect_value(t, nm.census_find(slots[:], 11), u64(2))
}

@(test)
ties_are_no_answer :: proc(t: ^testing.T) {
	b, blocks := new(nm.Bench), make([]nm.Block, 1)
	defer free(b)
	defer delete(blocks)
	nm.bench_start(b)
	nm.fill_part(blocks, {.ONE_HOT, .LAST_SEEN, 0, 50, 1, 1, 1, 0}, .SEARCH)
	level, _ := nm.decode(0x1_022_000_000_000) // always zero
	testing.expect_value(t, nm.play(b, level, blocks, 0), 0)
	shown, _ := nm.decode(0x1_011_000_000_000)
	testing.expect_value(t, nm.play(b, shown, blocks, 0), 6400)
	testing.expect_value(t, nm.play(b, shown, blocks, 6400), 6400)
	testing.expect_value(t, nm.play(b, level, blocks, 1), -1)
}

@(test)
parts_share_no_stream :: proc(t: ^testing.T) {
	blocks := make([]nm.Block, 20)
	defer delete(blocks)
	q := nm.Request{.PARITY, .QST_V2, nm.ALL_LEVELS, 50, 4, 1, 1, 0}
	nm.fill_part(blocks[:10], q, .SEARCH)
	nm.fill_part(blocks[10:], q, .FINAL)
	for &a, i in blocks {
		for &b in blocks[:i] { testing.expect(t, a.key != b.key) }
	}
	for lane_values, t_ in blocks[0].x { // without noise the key's correlation is full
		x := transmute([16][32]i8)lane_values
		for e in 0 ..< 32 { testing.expect_value(t, x[blocks[0].key[t_][e]][e], 8) }
	}
}

@(test)
paired_test_in_whole_numbers :: proc(t: ^testing.T) {
	zero: [16]i32
	a := [16]i32{0 ..< 16 = 1}
	testing.expect(t, nm.clearly_better(a[:], zero[:]) && !nm.clearly_better(zero[:], a[:]) && !nm.clearly_better(a[:], a[:]))
	nine := [16]i32{0 ..< 9 = 1} // 9^2 = 9 * 9 is three standard errors, not more
	ten := [16]i32{0 ..< 10 = 1}
	testing.expect(t, !nm.clearly_better(nine[:], zero[:]) && nm.clearly_better(ten[:], zero[:]))
}

@(test)
requests_that_make_no_sense :: proc(t: ^testing.T) {
	good := nm.Request{.PARITY, .QST_V2, 30, 50, 4, 3, 32, 0}
	testing.expect(t, nm.request_valid(good))
	for i in 0 ..< 8 {
		q := good
		switch i {
		case 0:
			q.target = .LAST_SEEN
		case 1:
			q.game = .ONE_HOT
		case 2:
			q.noise = 101
		case 3:
			q.dwell = 0
		case 4:
			q.steps = 5
		case 5:
			q.search = 0
		case 6:
			q.finals = 0
		case 7:
			q.reserved = 1
		}
		testing.expect(t, !nm.request_valid(q))
	}
}

@(test)
empty_snapshot_and_bad_sizes :: proc(t: ^testing.T) {
	image: [64]u8
	testing.expect(t, cold.encode(4, cold.start(4), {}, image[:]))
	chain, fault := cold.decode(image[:])
	testing.expect(t, fault == .NONE && chain == cold.start(4))
	_, fault = cold.decode(image[:63])
	testing.expect_value(t, fault, cold.Fault.SIZE)
	image[16] ~= 1
	_, fault = cold.decode(image[:])
	testing.expect_value(t, fault, cold.Fault.DIGEST)
	cold.digest(image[:], image[32:])
	_, fault = cold.decode(image[:])
	testing.expect_value(t, fault, cold.Fault.HEADER)
}
