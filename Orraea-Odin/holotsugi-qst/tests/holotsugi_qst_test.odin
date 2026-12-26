package holotsugi_qst_tests

import cold "../cold"
import hq "../src"
import "core:math/bits"
import "core:testing"

// Everything here is worked out a second way: cell by cell, straight from the definition.

LAWS_13 := [4][4][2]int {
	{{-1, 0}, {0, 0}, {1, 0}, {0, 1}},
	{{-3, 0}, {-1, 2}, {0, 0}, {0, 1}},
	{{-3, 1}, {0, 0}, {0, 3}, {3, 1}},
	{{-4, 2}, {-2, 3}, {0, 0}, {2, 1}},
}

cell_at :: proc(w: u32, x, y: int) -> int { return int(w >> uint((x + 16) % 8 + (y + 16) % 4 * 8) & 1) }

broken_around :: proc(w: u32, x, y, shapes: int) -> (n: int) {
	for sh, k in LAWS_13 {
		if k >= shapes { break }
		places: [32]bool // the laws of this shape in which the cell takes part, by where they lie, each counted once
		for seat in sh {
			ox, oy := x - seat.x, y - seat.y
			sum, id := 0, u32(0)
			for c in sh {
				sum ~= cell_at(w, ox + c.x, oy + c.y)
				id |= 1 << uint((ox + c.x + 16) % 8 + (oy + c.y + 16) % 4 * 8)
			}
			first := bits.count_trailing_zeros(id)
			if k == 3 && places[first] { continue }
			places[first] = k == 3
			n += sum
		}
	}
	return
}

plain_see :: proc(body, sighting: u32, near: bool) -> (out: u32) {
	out = body
	for y in 0 ..< 4 { for x in 0 ..< 8 {
		mine, seen := cell_at(body, x, y), cell_at(sighting, x, y)
		if mine == seen { continue }
		p, q := broken_around(body, x, y, 1 if near else 4), broken_around(sighting, x, y, 1 if near else 4)
		follow := q <= max(p, 4 - p)
		if near { follow = q == 0 || p >= 2 && q <= p }
		if follow { out ~= 1 << uint(x + 8 * y) }
	} }
	return
}

plain_rest :: proc(body: u32, near: bool) -> (out: u32) {
	out = body
	for y in 0 ..< 4 { for x in 0 ..< 8 {
		if 2 * broken_around(body, x, y, 1 if near else 4) > (4 if near else 13) { out ~= 1 << uint(x + 8 * y) }
	} }
	return
}

@(test)
law_is_the_t :: proc(t: ^testing.T) {
	for i in 0 ..< 256 {
		w := hq.word(u8(i))
		testing.expect(t, w & 255 == u32(i))
		for y in 0 ..< 4 { for x in 0 ..< 8 {
			testing.expect(t, cell_at(w, x - 1, y) ~ cell_at(w, x, y) ~ cell_at(w, x + 1, y) ~ cell_at(w, x, y + 1) == 0)
		} }
		for j in 0 ..< i { testing.expect(t, bits.count_ones(w ~ hq.word(u8(j))) >= hq.LEAST_APART) }
	}
}

@(test)
rule_cell_by_cell :: proc(t: ^testing.T) {
	rng := hq.Rng{11}
	for n in 0 ..< 3000 {
		w := hq.word(u8(hq.next(&rng)))
		body, sighting := w ~ hq.noise(&rng, u32(n % 50)), w ~ hq.noise(&rng, u32(n % 37))
		for family in hq.Family {
			near := family == .NEAR
			testing.expect_value(t, u32(hq.see(hq.Body(body), sighting, family)), plain_see(body, sighting, near))
			testing.expect_value(t, u32(hq.rest(hq.Body(body), family)), plain_rest(body, near))
			counts := hq.tally(body, family)
			for c in 0 ..< 32 { testing.expect_value(t, hq.at(counts, uint(c)), broken_around(body, c % 8, c / 8, 1 if near else 4)) }
		}
	}
}

@(test)
any_three_wrong_cells_heal :: proc(t: ^testing.T) {
	w := hq.word(0x5C)
	for a in uint(0) ..< 32 { for b in a ..< 32 { for c in b ..< 32 {
		body := hq.Body(w ~ (1 << a | 1 << b | 1 << c))
		for _ in 0 ..< 6 { body = hq.rest(body) }
		testing.expect(t, u32(body) == w)
	} } }
}

@(test)
one_row_is_enough :: proc(t: ^testing.T) {
	for i in 0 ..< 256 { for row in uint(0) ..< 4 {
		body, still, _ := hq.regrow(hq.Body(hq.word(u8(i))), ~(u32(255) << (8 * row)))
		testing.expect(t, still == 0 && u32(body) == hq.word(u8(i)))
	} }
	_, still, beats := hq.regrow(0, max(u32))
	testing.expect(t, still == max(u32) && beats == 0)
	body, left, _ := hq.regrow(hq.Body(hq.word(255)), 0xFFFF_FFFE) // one cell says nothing about the others
	testing.expect(t, left == 0xFFFF_FFFE && u32(body) == 1)
}

// Around a damaged sheet the laws of a lost cell can disagree; the first one is believed, shape by shape, seat by seat.
@(test)
regrow_cell_by_cell :: proc(t: ^testing.T) {
	rng := hq.Rng{14}
	disagreed := 0
	for n in 0 ..< 3000 {
		sheet, lost := hq.word(u8(hq.next(&rng))) ~ hq.noise(&rng, 10), hq.noise(&rng, u32(20 + n % 60))
		for family in hq.Family {
			w, still, beats := sheet &~ lost, lost, 0
			for {
				grown, value := u32(0), u32(0)
				for c in 0 ..< 32 {
					if still >> uint(c) & 1 == 0 { continue }
					votes: [2]int
					first := -1
					for sh, k in LAWS_13 {
						if family == .NEAR && k > 0 { break }
						for seat in sh {
							sum, holes := 0, 0
							for cell in sh {
								x, y := c % 8 + cell.x - seat.x, c / 8 + cell.y - seat.y
								sum ~= cell_at(w, x, y)
								holes += cell_at(still, x, y)
							}
							if holes != 1 { continue }
							votes[sum] += 1
							if first < 0 { first = sum }
						}
					}
					if first < 0 { continue }
					grown |= 1 << uint(c)
					value |= u32(first) << uint(c)
					disagreed += int(votes[0] > 0 && votes[1] > 0)
				}
				if grown == 0 { break }
				w |= value
				still &~= grown
				beats += 1
			}
			body, left, took := hq.regrow(hq.Body(sheet), lost, family)
			testing.expect(t, u32(body) == w && left == still && took == beats)
		}
	}
	testing.expect(t, disagreed > 1000)
}

@(test)
reading_walks_over_all_bytes :: proc(t: ^testing.T) {
	rng := hq.Rng{12}
	for _ in 0 ..< 2000 {
		sheet := u32(hq.next(&rng))
		best, many, who, low := 33, 0, 0, 0
		for i in 0 ..< 256 {
			n := int(bits.count_ones(sheet ~ hq.word(u8(i))))
			if n < best { best, many, who = n, 1, i } else if n == best { many += 1 }
		}
		byte, misses := hq.read(sheet)
		testing.expect(t, misses == best && int(byte) == (who if many == 1 else 256))
		low = int(hq.nearest_low(sheet))
		testing.expect(t, int(bits.count_ones(sheet ~ hq.word(u8(low)))) == best)
	}
}

@(test)
follows_and_holds :: proc(t: ^testing.T) {
	rng := hq.Rng{13}
	body := hq.Body(hq.word(3))
	for i in 0 ..< 256 { // clean sightings are followed at once, from any clean body
		body = hq.see(body, hq.word(u8(i)))
		testing.expect(t, u32(body) == hq.word(u8(i)))
	}
	held := 0
	for _ in 0 ..< 2000 {
		body = hq.see(body, hq.word(255) ~ hq.noise(&rng, 10))
		byte, _ := hq.read(u32(body))
		held += int(byte == 255)
	}
	testing.expect(t, held > 1980)
}

@(test)
copies_and_their_majority :: proc(t: ^testing.T) {
	testing.expect(t, hq.copies_read(hq.copies_word(0x3C)) == 0x3C)
	testing.expect(t, hq.copies_read(hq.copies_word(0x3C) ~ 0x0000_0101) == hq.NOBODY)
	testing.expect(t, hq.copies_read(hq.copies_word(0x3C) ~ 0x0000_0201) == 0x3C)
	testing.expect(t, hq.copies_see(hq.copies_word(1), hq.copies_word(9)) == hq.copies_word(9))
	testing.expect(t, hq.copies_see(hq.copies_word(1), hq.copies_word(1) ~ 4) == hq.copies_word(1))
}

@(test)
programs_change_their_mind :: proc(t: ^testing.T) {
	p := hq.packed_start(hq.word(7))
	all := new(hq.All)
	defer free(all)
	hq.all_start(all, hq.word(7))
	firm := hq.Firm{hq.Body(hq.word(7)), 0}
	for _ in 0 ..< 5 { hq.packed_step(&p, hq.word(7) ~ 9); hq.all_step(all, hq.word(7) ~ 9); hq.firm_see(&firm, hq.word(7) ~ 9) }
	testing.expect(t, p.answer == 7 && all.answer == 7 && u32(firm.body) == hq.word(7) && firm.sure != 0)
	for _ in 0 ..< 3 { hq.packed_step(&p, hq.word(90) ~ 3); hq.all_step(all, hq.word(90) ~ 3); hq.firm_see(&firm, hq.word(90)) }
	testing.expect(t, p.answer == 90 && all.answer == 90 && u32(firm.body) == hq.word(90))
}

@(test)
acts_and_receipts :: proc(t: ^testing.T) {
	body: hq.Body
	chain := cold.start()
	r := hq.act(&body, &chain, .START, u64(hq.word(5) ~ 1))
	testing.expect(t, r.status == .OK && r.answer == 5 && r.misses == 1 && r.epoch == 1)
	r = hq.act(&body, &chain, .REST, 0)
	testing.expect(t, r.misses == 0 && r.turned == 1)
	r = hq.act(&body, &chain, .ADD, 6)
	testing.expect(t, r.answer == 3 && u32(body) == hq.word(3))
	r = hq.act(&body, &chain, .REGROW, 0xFFFF_FF00)
	testing.expect(t, r.status == .OK && r.turned == 0)
	r = hq.act(&body, &chain, .REGROW, u64(max(u32)))
	testing.expect(t, r.status == .PART && r.still == max(u32) && body == 0)
	for bad in ([4]struct { a: hq.Act, x: u64 }{{.SEE, 1 << 32}, {.ADD, 256}, {.REST, 1}, {.REGROW, 1 << 40}}) {
		old := body
		r = hq.act(&body, &chain, bad.a, bad.x)
		testing.expect(t, r.status == .REFUSED && body == old)
	}
	testing.expect(t, chain.epoch == 9)
}

@(test)
snapshot_refuses_what_it_did_not_live :: proc(t: ^testing.T) {
	body: hq.Body
	chain := cold.start()
	receipts: [3]hq.Receipt_64
	for &r, i in receipts { r = hq.act(&body, &chain, hq.Act(i), 0 if i == 2 else u64(hq.word(u8(i + 4)))) }
	image := make([]u8, cold.snapshot_bytes(3))
	defer delete(image)
	testing.expect(t, cold.encode(chain, receipts[:], image))
	got, again, fault := cold.decode(image)
	testing.expect(t, fault == .NONE && got == body && again == chain)
	image[cold.HEAD + 8] ~= 1 // the body in the first receipt
	_, _, fault = cold.decode(image)
	testing.expect(t, fault == .DIGEST)
	cold.digest(image, image[len(image) - cold.DIGEST:])
	_, _, fault = cold.decode(image)
	testing.expect(t, fault == .REPLAY)
	unknown := [1]hq.Receipt_64{} // an act that does not exist, otherwise in perfect order
	body, chain = 0, cold.start()
	unknown[0] = hq.act(&body, &chain, hq.Act(7), 0)
	short := image[:cold.snapshot_bytes(1)]
	testing.expect(t, cold.encode(chain, unknown[:], short))
	_, _, fault = cold.decode(short)
	testing.expect(t, fault == .REPLAY)
	testing.expect(t, !cold.encode(chain, receipts[:2], image[:cold.snapshot_bytes(2)]))
}

@(test)
clearly_better_needs_three_errors :: proc(t: ^testing.T) {
	a, b: hq.Score
	testing.expect(t, !hq.clearly_better(&a, &b))
	for i in 0 ..< 9 { a[i] = 1 }
	testing.expect(t, !hq.clearly_better(&a, &b))
	a[9] = 1
	testing.expect(t, hq.clearly_better(&a, &b) && !hq.clearly_better(&b, &a))
}
