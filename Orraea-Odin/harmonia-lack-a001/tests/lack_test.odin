package lack_test

import bx "../../harmonia/boxes"
import ha "../../harmonia/src"
import la "../src"
import "core:testing"

// A toy with 64 words by lot on 32 wires, that always hears the nearest word.
friend :: proc(t: ^bx.Toy) -> (n: ha.Neighbour) {
	for seed in u32(0) ..< 100_000 {
		d := ha.dice_from(seed)
		n = bx.toy(t, &d)
		if t.kind == 0 && n.words == 64 && n.wires >= 24 && t.voice[0] != 0 { return } // sums and repeated bits have a silent word
	}
	panic("no such toy")
}
send :: proc(s: ^la.Stream, n: ^ha.Neighbour, w: ha.Weather, seed: u32, harm: la.Glasses = {}) {
	sky := ha.sky_start(w, n, seed)
	for &x in s.x { x, _ = ha.blow(&sky, n) }
	s.n = la.LISTEN
	g := harm
	la.wear(&g, s, n.wires, 0)
}
one :: proc(p: la.Piece) -> la.Glasses { return {{p, {}}, 1} }
CALM :: ha.Weather{"", 5, 20, 0, 0, false, 1}

@(test)
she_can_tell_the_three_apart :: proc(t: ^testing.T) {
	a := new(bx.Toy); s := new(la.Stream); bed := new(la.Bed)
	defer { free(a); free(s); free(bed) }
	n := friend(a)
	send(s, &n, CALM, 1)
	f := la.look(s, &n, bed, 1)
	testing.expect_value(t, f.verdict, la.Verdict.NOTHING_MISSING)
	testing.expect(t, f.understood > 700 && f.understood < 1100)
	send(s, &n, {"", 50, 20, 0, 0, false, 1}, 1)
	testing.expect_value(t, la.look(s, &n, bed, 1).verdict, la.Verdict.CANNOT_TELL)
	send(s, &n, CALM, 1, one({kind = .OTHER_END}))
	f = la.look(s, &n, bed, 1)
	testing.expect_value(t, f.verdict, la.Verdict.SOMETHING_MISSING)
	testing.expect(t, f.understood < 500)
}

@(test)
she_finds_the_cure_and_reality_agrees :: proc(t: ^testing.T) {
	a := new(bx.Toy); s := new(la.Stream); bed := new(la.Bed)
	defer { free(a); free(s); free(bed) }
	n := friend(a)
	for harm in ([]la.Piece{{kind = .OTHER_END}, {.SWAP, 1, 0, 0}, {.OVER_THEN, 3, 2, 0}, {.ALONG, 0, 0, 0}}) {
		send(s, &n, CALM, 2, one(harm))
		_, g := la.invent(s, ha.REST, &n, bed)
		testing.expect(t, g.glasses.n > 0)
		send(s, &n, CALM, 3, one(harm)) // other words, the same damage
		testing.expect(t, la.fresh_ticks_agree(s, 0, ha.REST, &g, &n, bed))
		wrong := la.Guess{glasses = one({.SWAP, 2, 0, 0}), shape = ha.REST}
		testing.expect(t, !la.fresh_ticks_agree(s, 0, ha.REST, &wrong, &n, bed))
	}
}

@(test)
pieces_do_what_they_say :: proc(t: ^testing.T) {
	s, o := new(la.Stream), new(la.Stream)
	defer { free(s); free(o) }
	d := ha.dice_from(5)
	for wires in ([]int{6, 16, 30, 64}) {
		for &x in o.x { x = (u64(ha.roll(&d)) << 32 | u64(ha.roll(&d))) & ha.low_wires(wires) }
		o.n = la.LISTEN
		count := 0
		for i := 0;; i += 1 {
			p := la.all_pieces(wires, i) or_break
			count += 1
			s^ = o^
			la.through(p, s, wires, 7)
			for x in s.x { testing.expect(t, x &~ ha.low_wires(wires) == 0) }
			back := p
			#partial switch p.kind {
			case .WAIT: continue
			case .APART: back.kind = .ALONG
			case .ALONG: back.kind = .APART
			}
			testing.expect(t, s^ != o^)
			la.through(back, s, wires, 7)
			testing.expect(t, s^ == o^)
		}
		testing.expect(t, count > 40 && count <= 74)
	}
	s^ = o^
	la.through({.WAIT, 3, 0, 0}, s, 64, 0)
	for t_ in 3 ..< la.LISTEN {
		testing.expect(t, s.x[t_] & 0xAAAA_AAAA_AAAA_AAAA == o.x[t_ - 3] & 0xAAAA_AAAA_AAAA_AAAA && s.x[t_] & 0x5555_5555_5555_5555 == o.x[t_] & 0x5555_5555_5555_5555)
	}
}

@(test)
seeing_the_world_late_is_no_gain :: proc(t: ^testing.T) { // everything held back: understood as well as before, but later
	a := new(bx.Toy); s := new(la.Stream); bed := new(la.Bed)
	defer { free(a); free(s); free(bed) }
	n := friend(a)
	send(s, &n, {"", 5, 5, 0, 0, false, 1}, 4)
	late := la.Guess{glasses = {{{.WAIT, 4, 0, 0}, {.WAIT, 4, 0, 1}}, 2}, shape = ha.REST}
	testing.expect_value(t, la.delay_of(late.glasses), 8)
	testing.expect(t, !la.fresh_ticks_agree(s, 0, ha.REST, &late, &n, bed))
}

@(test)
whole_roots :: proc(t: ^testing.T) { for v in i64(0) ..< 5000 { r := la.root(v); testing.expect(t, r * r <= v && (r + 1) * (r + 1) > v) } }
