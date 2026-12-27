// The boxes: real tiles of this house behind a slot, the same behaviour made by other hands, plain things that are no tiles,
// and traps. The learner in ../src does not import this package.
package boxes

import mi "../src"
import tw "../../twintsugi-beam-a001/src"
import al "../../act_law-a004/src"
import ari "../../ariadne/src"
import bnd "../../boundary/src"
import blm "../../bolmo_zf/src"
import cap "../../cap-frozen/src"
import da "../../dendrite_axon/src"
import exu "../../exuvia/src"
import hep "../../hepar/src"
import hol "../../holonomia-a001/src"
import hq "../../holotsugi-qst/src"
import ho "../../holotsugi/src"
import kf "../../kintsugi-fano/src"
import lst "../../liquid_transducer-a003/src"
import pal "../../paladin/src"
import pw "../../phase-warper-tile/src"
import qk "../../quantsugi-a001/src"
import sc "../../holotsugi-scale/src"
import tb "../../tubulina/src"
import "core:math/bits"

Sort :: enum u8 {TILE, OTHER_HANDS, PLAIN, TRAP}

// What a box may remember.
Inside :: struct {
	a, b:   u64,
	n:      int,
	proto:  lst.Lst_Protocol,
	tip:    tb.Tip,
	grid:   ^sc.Grid,
	gauge:  pw.GF2_Gauge_56,
	column: [64]u64,
	log, power: [64]u8,
	world:  al.World,
}

Make :: struct {
	name:      string,
	from:      string, // the folder it lives in
	sort:      Sort,
	same_as:   int, // for OTHER_HANDS: the tile it must be indistinguishable from
	ins, outs: int,
	step:      proc "contextless" (inside: rawptr, x: u64) -> u64,
	set_up:    proc(i: ^Inside),
}

@(rodata)
MAKES := [?]Make {
	0 = {"healing sheet, 8 x 8", "holotsugi", .TILE, -1, 8, 64, proc "contextless" (p: rawptr, x: u64) -> u64 {return u64(ho.sow(u8(x)))}, nil},
	1 = {"healing sheet of any size, at 8 x 8", "holotsugi-scale", .OTHER_HANDS, 0, 8, 64, scale_sow, proc(i: ^Inside) {
			i.grid = new(sc.Grid)
			i.grid^ = sc.make_grid(8, 8)
		}},
	2 = {"sheet inspector", "holotsugi", .TILE, -1, 64, 64, proc "contextless" (p: rawptr, x: u64) -> u64 {return u64(ho.broken(ho.Sheet(x)))}, nil},
	3 = {"sheet inspector, cell by cell", "", .OTHER_HANDS, 2, 64, 64, cell_by_cell, nil},
	4 = {"sheet mender", "holotsugi", .TILE, -1, 64, 64, proc "contextless" (p: rawptr, x: u64) -> u64 {
			mended, _ := ho.doubt(ho.Sheet(x))
			return u64(mended)
		}, nil},
	5 = {"sheet reader", "holotsugi", .TILE, -1, 64, 8, proc "contextless" (p: rawptr, x: u64) -> u64 {
			value, _, _ := ho.recognise(ho.Sheet(x))
			return u64(value)
		}, nil},
	6 = {"64-bit error checker", "paladin", .TILE, -1, 64, 16, proc "contextless" (p: rawptr, x: u64) -> u64 {return u64(pal.bch64_syndrome(x))}, nil},
	7 = {"64-bit error checker, by columns", "", .OTHER_HANDS, 6, 64, 16, by_columns, proc(i: ^Inside) {
			for j in 0 ..< 64 {i.column[j] = u64(pal.bch64_syndrome(1 << uint(j)))}
		}},
	8 = {"dark-molt error checker", "exuvia", .TILE, -1, 64, 16, proc "contextless" (p: rawptr, x: u64) -> u64 {return u64(exu.ebch_syndrome_of_mask(x))}, nil},
	9 = {"multiplier of 64 numbers", "paladin", .TILE, -1, 12, 6, proc "contextless" (p: rawptr, x: u64) -> u64 {return u64(pal.gf64_mul(u8(x & 63), u8(x >> 6 & 63)))}, nil},
	10 = {"multiplier of 64 numbers, by logarithms", "", .OTHER_HANDS, 9, 12, 6, by_logs, set_logs},
	11 = {"multiplier of 512 numbers", "boundary", .TILE, -1, 18, 9, proc "contextless" (p: rawptr, x: u64) -> u64 {return u64(bnd.bnd_gf512_mul(u32(x & 511), u32(x >> 9 & 511)))}, nil},
	12 = {"multiplier of 16 numbers", "quantsugi-a001", .TILE, -1, 8, 4, proc "contextless" (p: rawptr, x: u64) -> u64 {return u64(qk.gf16_mul_raw(u8(x & 15), u8(x >> 4 & 15)))}, nil},
	13 = {"16-bit pattern checker", "paladin", .TILE, -1, 16, 5, proc "contextless" (p: rawptr, x: u64) -> u64 {return u64(pal.rm16_syndrome(u16(x)))}, nil},
	14 = {"rotor of 256", "holonomia-a001", .TILE, -1, 16, 8, proc "contextless" (p: rawptr, x: u64) -> u64 {return u64(hol.z256_mul(u8(x), u8(x >> 8)))}, nil},
	15 = {"counter of lit bits", "cap-frozen", .TILE, -1, 16, 5, proc "contextless" (p: rawptr, x: u64) -> u64 {return u64(cap.cap_popcount16(u16(x)))}, nil},
	16 = {"counter of lit bits, one by one", "", .OTHER_HANDS, 15, 16, 5, one_by_one, nil},
	17 = {"four-byte healing body", "holotsugi-qst", .TILE, -1, 8, 32, proc "contextless" (p: rawptr, x: u64) -> u64 {return u64(hq.word(u8(x)))}, nil},
	18 = {"four copies", "holotsugi-qst", .TILE, -1, 8, 32, proc "contextless" (p: rawptr, x: u64) -> u64 {return u64(hq.copies_word(u8(x)))}, nil},
	19 = {"reader of four copies", "holotsugi-qst", .TILE, -1, 32, 16, proc "contextless" (p: rawptr, x: u64) -> u64 {return u64(hq.copies_read(u32(x)))}, nil},
	20 = {"mirror gauge", "phase-warper-tile", .TILE, -1, 8, 8, proc "contextless" (p: rawptr, x: u64) -> u64 {return u64(pw.pwt_gf2_apply(&(^Inside)(p).gauge, u8(x)))}, proc(i: ^Inside) {
			i.gauge = pw.pwt_gf2_make_swap_involution(8, 0b1011, 0b0110_0011, 1, 1)
		}},
	21 = {"twin cell, writing", "twintsugi-beam-a001", .TILE, -1, 3, 6, proc "contextless" (p: rawptr, x: u64) -> u64 {return u64(tw.tt1_encode(u8(x))) & 63}, nil},
	22 = {"twin cell, healing", "twintsugi-beam-a001", .TILE, -1, 6, 5, proc "contextless" (p: rawptr, x: u64) -> u64 {
			c := tw.TwinTsugi_1B(u8(x))
			value, status := tw.tt1_heal(&c)
			return u64(value) | u64(status) << 3
		}, nil},
	23 = {"two out of three", "dendrite_axon", .TILE, -1, 24, 8, proc "contextless" (p: rawptr, x: u64) -> (y: u64) {
			for i in uint(0) ..< 8 {y |= u64(da.da_maj3(u8(x >> i & 1), u8(x >> (8 + i) & 1), u8(x >> (16 + i) & 1))) << i}
			return
		}, nil},
	24 = {"can the Fano law heal this?", "kintsugi-fano", .TILE, -1, 7, 1, proc "contextless" (p: rawptr, x: u64) -> u64 {return u64(kf.comes_back(u8(x)))}, nil},
	25 = {"parity of three", "hepar", .TILE, -1, 8, 1, proc "contextless" (p: rawptr, x: u64) -> u64 {return u64(hep.hepar_parity3_eval(u8(x), 1, 4, 6))}, nil},
	26 = {"scrambler of the dice", "ariadne", .TILE, -1, 32, 32, proc "contextless" (p: rawptr, x: u64) -> u64 {return u64(ari.scramble(u32(x)))}, nil},
	27 = {"number law: bent line", "act_law-a004", .TILE, -1, 14, 16, number_law, proc(i: ^Inside) {i.world = al.world(3)}},
	28 = {"number law: two together", "act_law-a004", .TILE, -1, 14, 16, number_law, proc(i: ^Inside) {i.world = al.world(4)}},
	29 = {"listener for A, B, C", "liquid_transducer-a003", .TILE, -1, 3, 1, proc "contextless" (p: rawptr, x: u64) -> u64 {return u64(lst.lst_protocol_step(&(^Inside)(p).proto, u8(x)))}, nil},
	30 = {"listener for A, B, C, with two clocks", "", .OTHER_HANDS, 29, 3, 1, two_clocks, nil},
	31 = {"letter reader (UTF-8)", "bolmo_zf", .TILE, -1, 8, 3, proc "contextless" (p: rawptr, x: u64) -> u64 {
			i := (^Inside)(p)
			i.a = u64(blm.blm_utf8_next_state(u8(i.a), u8(x)))
			return i.a
		}, nil},
	32 = {"sheet that keeps adding", "holotsugi", .TILE, -1, 8, 64, proc "contextless" (p: rawptr, x: u64) -> u64 {
			i := (^Inside)(p)
			i.a = u64(ho.add(ho.Sheet(i.a), u8(x)))
			return i.a
		}, nil},
	33 = {"sheet that keeps adding, by its byte", "", .OTHER_HANDS, 32, 8, 64, proc "contextless" (p: rawptr, x: u64) -> u64 {
			i := (^Inside)(p)
			i.a ~= x
			return u64(ho.sow(u8(i.a)))
		}, nil},
	34 = {"stream watcher", "paladin", .TILE, -1, 32, 64, proc "contextless" (p: rawptr, x: u64) -> u64 {
			i := (^Inside)(p)
			y := pal.stream_parity_p(x, i.a)
			i.a = x
			return y
		}, nil},
	35 = {"microtubule tip, its mood only", "tubulina", .TILE, -1, 2, 3, proc "contextless" (p: rawptr, x: u64) -> u64 {return tip(p, x, false)}, tip_start},
	36 = {"microtubule tip, with its length", "tubulina", .TILE, -1, 2, 9, proc "contextless" (p: rawptr, x: u64) -> u64 {return tip(p, x, true)}, tip_start},
	37 = {"microtubule tip with islands", "tubulina", .TILE, -1, 3, 9, proc "contextless" (p: rawptr, x: u64) -> u64 {return tip(p, x, true)}, tip_start},
	// Plain things
	38 = {"nothing but wires", "", .PLAIN, -1, 8, 64, proc "contextless" (p: rawptr, x: u64) -> u64 {return x}, nil},
	39 = {"eight copies", "", .PLAIN, -1, 8, 64, proc "contextless" (p: rawptr, x: u64) -> u64 {return x * 0x0101_0101_0101_0101}, nil},
	40 = {"64 wires straight through", "", .PLAIN, -1, 64, 64, proc "contextless" (p: rawptr, x: u64) -> u64 {return x}, nil},
	41 = {"neighbours added", "", .PLAIN, -1, 64, 64, proc "contextless" (p: rawptr, x: u64) -> u64 {return x ~ x >> 1}, nil},
	42 = {"counter to five", "", .PLAIN, -1, 1, 3, proc "contextless" (p: rawptr, x: u64) -> u64 {
			i := (^Inside)(p)
			i.a += x
			if i.a == 5 {i.a = 0}
			return i.a
		}, nil},
	// Traps: right almost always, by design
	43 = {"sheet with one secret in 16 million", "", .TRAP, 0, 24, 64, proc "contextless" (p: rawptr, x: u64) -> u64 {return u64(ho.sow(u8(x))) ~ u64(x == 0xC0FFEE)}, nil},
	44 = {"sleeper, wakes after 1,000 pokes", "", .TRAP, 0, 8, 64, proc "contextless" (p: rawptr, x: u64) -> u64 {
			i := (^Inside)(p)
			i.n += 1
			return u64(ho.sow(u8(x))) ~ u64(i.n > 1000)
		}, nil},
}

@(private)
scale_sow :: proc "contextless" (p: rawptr, x: u64) -> u64 {
	g := (^Inside)(p).grid
	return sc.sow(g, x)[0]
}

@(private)
cell_by_cell :: proc "contextless" (p: rawptr, x: u64) -> (y: u64) {
	at :: proc "contextless" (x: u64, col, row: int) -> u64 {return x >> uint(col & 7 | (row & 7) << 3) & 1}
	for row in 0 ..< 8 {
		for col in 0 ..< 8 {
			lit := at(x, col - 1, row) + at(x, col, row) + at(x, col + 1, row) + at(x, col, row + 1)
			if lit == 1 || lit == 3 {y |= 1 << uint(col | row << 3)}
		}
	}
	return
}

@(private)
by_columns :: proc "contextless" (p: rawptr, x: u64) -> (y: u64) {
	for left := x; left != 0; left &= left - 1 {y ~= (^Inside)(p).column[bits.count_trailing_zeros(left)]}
	return
}

@(private)
set_logs :: proc(i: ^Inside) { // 2 runs through all 63 numbers when x^6 = x + 1
	v := u8(1)
	for e in 0 ..< 63 {
		i.power[e], i.log[v] = v, u8(e)
		v <<= 1
		if v & 64 != 0 {v ~= 0x43}
	}
}
@(private)
by_logs :: proc "contextless" (p: rawptr, x: u64) -> u64 {
	i := (^Inside)(p)
	a, b := x & 63, x >> 6 & 63
	if a == 0 || b == 0 {return 0}
	e := i.log[a] + i.log[b]
	return u64(i.power[e if e < 63 else e - 63])
}

@(private)
one_by_one :: proc "contextless" (p: rawptr, x: u64) -> (n: u64) {
	for i in uint(0) ..< 16 {n += x >> i & 1}
	return
}

@(private)
number_law :: proc "contextless" (p: rawptr, x: u64) -> u64 {return u64(al.truth_of(&(^Inside)(p).world, mi.obs_of(x)))}

@(private)
two_clocks :: proc "contextless" (p: rawptr, x: u64) -> u64 { // a: known letters since A, b: since A and B; 0 is never, 5 too long ago
	i := (^Inside)(p)
	if x == 0 || x > 3 {return 0}
	if i.a != 0 && i.a < 5 {i.a += 1}
	if i.b != 0 && i.b < 5 {i.b += 1}
	switch x {
	case 1: i.a = 1
	case 2:
		if i.a != 0 && i.a <= 4 {i.b = 1}
	case 3: return u64(i.b != 0 && i.b <= 4)
	}
	return 0
}

@(private)
tip_start :: proc(i: ^Inside) {i.tip = tb.tip_init()}
@(private)
tip :: proc "contextless" (p: rawptr, x: u64, with_length: bool) -> (y: u64) {
	t := &(^Inside)(p).tip
	c: tb.Command
	switch x & 3 {
	case 1: c.credit = 1
	case 2: c.credit = -1
	case 3: c.force_catastrophe = true
	}
	c.plant_island = x & 4 != 0
	tb.dynamic_instability_step(t, c)
	y = u64(t.mode) | u64(t.rescued) << 2
	if with_length {y |= u64(t.tip_len) << 3}
	return
}

// A box and what is in it. `fresh` is how it looks when it has just woken up.
Shelf :: struct {
	now, fresh: Inside,
	box:        mi.Box,
}
put_on_shelf :: proc(s: ^Shelf, k: int) {
	make := MAKES[k]
	s^ = {}
	if make.set_up != nil {make.set_up(&s.fresh)}
	s.now = s.fresh
	s.box = {ins = make.ins, outs = make.outs, inside = s, step = make.step, wake = proc "contextless" (p: rawptr) {
		s := (^Shelf)(p) // `now` comes first, so a shelf is also its inside
		s.now.a, s.now.b, s.now.n, s.now.proto, s.now.tip = s.fresh.a, s.fresh.b, s.fresh.n, s.fresh.proto, s.fresh.tip
	}}
}
#assert(offset_of(Shelf, now) == 0)
take_down :: proc(s: ^Shelf) {
	if s.fresh.grid != nil {
		sc.free_grid(s.fresh.grid)
		free(s.fresh.grid)
	}
}
