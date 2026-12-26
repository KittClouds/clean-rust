package tests

import cold "../cold"
import kf "../src"
import "core:testing"

fill :: proc(p: ^kf.Picture, s: ^kf.Sheet, seed: u64) {
	r := seed
	for &c in p { z := kf.rand(&r); c = {u8(z), u8(z >> 8), u8(z >> 16)} }
	kf.draw(p, s)
}

@(test)
notes_by_hand :: proc(t: ^testing.T) {
	p, s := new(kf.Picture), new(kf.Sheet)
	defer free(p)
	defer free(s)
	fill(p, s, 1)
	// Family 0 has its corner in cell 0: red at (26, 22), green at (14, 30), blue at (3, 12).
	red, green, blue := p[22 * 32 + 26][0], p[30 * 32 + 14][1], p[12 * 32 + 3][2]
	testing.expect_value(t, s[10 * 32 + 25].v[3], red ~ green)
	testing.expect_value(t, s[0 * 32 + 24].v[4], green ~ blue)
	testing.expect_value(t, s[20 * 32 + 15].v[5], red ~ green ~ blue)
	testing.expect_value(t, s[2 * 32 + 4].v[6], red ~ blue)
	testing.expect(t, kf.sound(s))
}

@(test)
seats_are_ten_apart :: proc(t: ^testing.T) {
	apart :: proc(a, b: u8) -> int { d := abs(int(a) - int(b)); return min(d, 32 - d) }
	least := 99
	for a, i in kf.SEAT { for b in kf.SEAT[:i] { least = min(least, max(apart(a.x, b.x), apart(a.y, b.y))) } }
	testing.expect_value(t, least, 10)
}

@(test)
votes :: proc(t: ^testing.T) {
	// all zero but member 0
	v := [7]u8{5, 0, 0, 0, 0, 0, 0}
	now, clear := kf.vote(v, 0, 0)
	testing.expect(t, clear && now == 0)
	_, clear = kf.vote(v, 0, 1) // one line says 5, two lines and member 1 itself say 0
	testing.expect(t, !clear)
	now, clear = kf.vote({}, 1 << 2, 2)
	testing.expect(t, clear && now == 0)
	_, clear = kf.vote({}, 0x7F, 2) // nobody left to ask
	testing.expect(t, !clear)
	// member 0 lost; its lines say 1 and 2, the third is lost: not clear
	_, clear = kf.vote({0, 1, 0, 0, 0, 0, 2}, 1 | 1 << 4, 0)
	testing.expect(t, !clear)
}

@(test)
a_lost_member_is_not_a_zero :: proc(t: ^testing.T) {
	p, s := new(kf.Picture), new(kf.Sheet)
	defer free(p)
	defer free(s)
	fill(p, s, 2)
	want := s^
	s[100] = kf.LOST
	testing.expect_value(t, kf.doubt(s, 1), 0) // the others lose a line each and keep two
	testing.expect_value(t, kf.mend(s), 7)
	testing.expect(t, s^ == want)
}

@(test)
a_wrong_cell_gives_up :: proc(t: ^testing.T) {
	p, s := new(kf.Picture), new(kf.Sheet)
	defer free(p)
	defer free(s)
	fill(p, s, 3)
	want := s^
	for &v in s[40].v { v ~= 0x55 }
	testing.expect_value(t, kf.doubt(s, 7), 1)
	testing.expect(t, s[40] == kf.LOST)
	kf.mend(s)
	testing.expect(t, s^ == want)
	// Two of seven numbers wrong: the cell keeps faith in itself and is put right by the vote.
	s[40].v[1] ~= 1
	s[40].v[6] ~= 200
	testing.expect_value(t, kf.doubt(s, 1), 0)
	testing.expect_value(t, kf.mend(s), 2)
	testing.expect(t, s^ == want)
	// Four of seven: denied 4, confirmed 3, so only the last bar is low enough.
	for i in 0 ..< 4 { s[40].v[i] ~= 9 }
	testing.expect_value(t, kf.doubt(s, 3), 0)
	testing.expect_value(t, kf.doubt(s, 1), 1)
}

@(test)
rounds_and_ends :: proc(t: ^testing.T) {
	p, s := new(kf.Picture), new(kf.Sheet)
	defer free(p)
	defer free(s)
	fill(p, s, 4)
	want := s^
	end, rounds := kf.heal(s)
	testing.expect(t, end == .WHOLE && rounds == 0 && s^ == want)
	for &c in s { c = kf.LOST }
	end, rounds = kf.heal(s)
	testing.expect(t, end == .OPEN && rounds == 0)
	s^ = want
	r := u64(9)
	kf.hurt(s, .HOLE, 30, 30, 21, 21, &r) // over the corner
	testing.expect(t, s[0] == kf.LOST && s[31 * 32 + 31] == kf.LOST && s[19 * 32 + 19] == want[19 * 32 + 19])
	end, rounds = kf.heal(s)
	testing.expect(t, end == .WHOLE && rounds >= 1 && rounds <= 2 && s^ == want)
}

@(test)
colour_without_notes_is_damage :: proc(t: ^testing.T) {
	p, s := new(kf.Picture), new(kf.Sheet)
	defer free(p)
	defer free(s)
	fill(p, s, 5)
	want := s^
	s[200].v[0] ~= 77
	kf.heal(s)
	testing.expect(t, s^ == want)
	testing.expect(t, kf.paint(s, 200, {1, 2, 3}))
	end, rounds := kf.heal(s)
	testing.expect(t, end == .WHOLE && rounds == 0 && s[200].v[0] == 1 && s[200].v[1] == 2 && s[200].v[2] == 3)
}

@(test)
files :: proc(t: ^testing.T) {
	p, s, back := new(kf.Picture), new(kf.Sheet), new(kf.Sheet)
	defer free(p)
	defer free(s)
	defer free(back)
	fill(p, s, 6)
	image: [cold.BYTES]u8
	testing.expect(t, cold.encode(s, image[:]))
	testing.expect_value(t, cold.BYTES, 7232)
	testing.expect_value(t, cold.decode(image[:], back), cold.Fault.NONE)
	testing.expect(t, back^ == s^)
	for &b in image[2000:3000] { b = 0 }
	testing.expect_value(t, cold.decode(image[:], back), cold.Fault.MENDED)
	testing.expect(t, back^ == s^)
	// Another whole sheet under the old digest.
	testing.expect(t, cold.encode(s, image[:]))
	kf.paint(s, 0, {1, 1, 1})
	for c, i in s { for v, k in c.v { image[cold.HEAD + 7 * i + k] = v } }
	testing.expect_value(t, cold.decode(image[:], back), cold.Fault.DIGEST)
	// Whole after healing, but not the stored one: half of the sheet from the new picture, and a scratch.
	image[cold.HEAD + 7 * 500] ~= 1
	testing.expect_value(t, cold.decode(image[:], back), cold.Fault.DIGEST)
}

@(test)
a_scribble_spares_no_number :: proc(t: ^testing.T) {
	s := new(kf.Sheet)
	defer free(s)
	r := u64(11)
	kf.hurt(s, .SCRIBBLE, 0, 0, 32, 32, &r)
	for i in 0 ..< kf.MEMBERS {
		zeros := 0
		for c in s { zeros += int(c.v[i] == 0) }
		testing.expect(t, zeros < 20) // about 4 of 1024 are drawn as zero
	}
}

@(test)
a_file_of_another_length_is_refused_for_its_length :: proc(t: ^testing.T) {
	s := new(kf.Sheet)
	defer free(s)
	image: [cold.BYTES + 1]u8
	testing.expect(t, cold.encode(s, image[:cold.BYTES]))
	testing.expect_value(t, cold.decode(image[:], s), cold.Fault.SIZE)
	testing.expect_value(t, cold.decode(image[:cold.BYTES - 1], s), cold.Fault.SIZE)
}

// What beats it: the same change in one number of two partners stays, and a change of four that fits the law cannot be seen.
@(test)
the_smallest_damage_that_stays :: proc(t: ^testing.T) {
	p, s := new(kf.Picture), new(kf.Sheet)
	defer free(p)
	defer free(s)
	fill(p, s, 12)
	want := s^
	a, b := kf.cell_of(300, 1), kf.cell_of(300, 4)
	s[a].v[1] ~= 9
	s[b].v[4] ~= 9
	end, _ := kf.heal(s)
	testing.expect(t, end == .OPEN)
	s^ = want
	s[a].v[1] ~= 9
	s[b].v[4] ~= 8
	end, _ = kf.heal(s)
	testing.expect(t, end == .WHOLE && s^ == want)
	kf.paint(s, 5, {s[5].v[0] ~ 1, s[5].v[1], s[5].v[2]})
	changed := 0
	for c, i in s { changed += int(c != want[i]) }
	testing.expect_value(t, changed, 4)
	testing.expect(t, kf.sound(s))
}
