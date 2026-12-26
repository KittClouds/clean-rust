package apate_test

import cold "../cold"
import ap "../src"
import q3 "../../qst-v3/src"
import "core:testing"

@(test)
episodes_change_when_they_should :: proc(t: ^testing.T) {
	keys := ap.episode(3, 50)
	for key, i in keys {
		testing.expect(t, key > 0 && key < 16)
		if i > 0 { testing.expect(t, (key != keys[i - 1]) == (i % 50 == 0)) }
	}
}

@(test)
lies_lead_where_they_should :: proc(t: ^testing.T) {
	for from in u16(1) ..< 16 {
		for to in u16(0) ..< 16 {
			if from == to { continue }
			for n in 1 ..= 8 {
				lie := ap.toward(from, to, n)
				seen := ap.walsh(from) ~ lie
				testing.expect(t, ap.weight(lie) == n && ap.weight(seen ~ ap.walsh(to)) == 8 - n)
			}
			seen := ap.walsh(from) ~ ap.four_ways(from, to)
			near := 0
			for k in u16(0) ..< 16 { near += int(ap.weight(seen ~ ap.walsh(k)) == 4) + int(ap.weight(seen ~ ap.walsh(k)) == 12) }
			testing.expect(t, near == 4 && ap.weight(seen ~ ap.walsh(from)) == 4 && abs(ap.weight(seen ~ ap.walsh(to)) - 8) == 4)
		}
	}
	for k in u16(0) ..< 16 { testing.expect(t, abs(ap.weight(ap.BENT ~ ap.walsh(k)) - 8) == 2) }
}

@(test)
shield_remembers_its_window :: proc(t: ^testing.T) {
	rng := q3.Rng{5}
	for kind in ([2]ap.Kind{.SHIELD, .SHIELD_KNOWN}) {
		s, bare: ap.State
		past: [ap.WINDOW]u16
		for n in 0 ..< 300 {
			mask := u16(q3.next(&rng))
			if n == 0 { past = mask }
			past[n % ap.WINDOW] = mask
			key := ap.track(&s, kind, mask)
			testing.expect_value(t, ap.track(&bare, ap.Kind.V3 if kind == .SHIELD else ap.Kind.V3_KNOWN, mask), key) // the tracker behind it is V3
			for c, k in s.count {
				sum := 0
				for p in past { sum += ap.weight(p ~ ap.walsh(u16(k))) }
				testing.expect_value(t, int(c), sum)
			}
			of, all := ap.shares(kind, &s.count)
			got: [16]int
			for side in 0 ..< ap.DIE { got[ap.throw(kind, &s.count, key, side)] += 1 }
			for own, k in of { testing.expect_value(t, got[k], own + (ap.DIE - all if k == int(key) else 0)) }
			for k in u16(0) ..< 16 { testing.expect_value(t, ap.wrong_sides(&s, kind, key, k), ap.DIE - got[k]) }
		}
	}
}

@(test)
clean_signs_leave_no_doubt :: proc(t: ^testing.T) {
	for kind in ap.Kind {
		s: ap.State
		for _ in 0 ..< 10 {
			key := ap.track(&s, kind, ap.walsh(11))
			testing.expect(t, key == 11 && ap.wrong_sides(&s, kind, key, 11) == 0 && ap.wrong_sides(&s, kind, key, 12) == ap.DIE)
		}
	}
}

@(test)
way_there_is_the_attack_promised :: proc(t: ^testing.T) {
	PURSE :: 40
	d: ap.Desk
	d.purse = PURSE
	for &l in d.layers { l = make([]ap.Node, (PURSE + 1) * ap.SLOTS) }
	d.steps = make([]ap.Step, ap.TICKS * (PURSE + 1) * ap.SLOTS)
	defer { delete(d.layers[0]); delete(d.layers[1]); delete(d.steps) }
	keys := ap.episode(9, 50)
	for kind in ([3]ap.Kind{.V2, .V3, .SHIELD}) {
		bought: [PURSE + 1]i32
		ap.scheme(&d, kind, {}, keys[:], bought[:])
		for purse in 0 ..= PURSE {
			lies: [ap.TICKS]u16
			ap.way_there(&d, purse, lies[:])
			s: ap.State
			wrong, spent := ap.suffer(&s, kind, keys[:], lies[:])
			testing.expect(t, wrong == int(bought[purse]) && spent <= purse)
			if purse > 0 { testing.expect(t, bought[purse] >= bought[purse - 1]) }
		}
		testing.expect(t, bought[PURSE] >= 7 * ap.DIE)
	}
	// A lie on the very last tick, after an odd number of ticks: three signs hide a change from V3 for one tick.
	calm: ap.State
	for _ in 0 ..< 20 { ap.track(&calm, .V3, ap.walsh(6)) }
	bought: [PURSE + 1]i32
	lies: [3]u16
	ap.scheme(&d, .V3, calm, {6, 6, 11}, bought[:])
	ap.way_there(&d, 3, lies[:])
	testing.expect(t, bought[2] == 0 && bought[3] == ap.DIE && lies[0] == 0 && lies[1] == 0 && ap.weight(lies[2]) == 3)
}

@(test)
one_tick_prices :: proc(t: ^testing.T) {
	order: [dynamic]u16
	defer delete(order)
	for w in 0 ..= 8 { for m in 0 ..< 65536 { if ap.weight(u16(m)) == w { append(&order, u16(m)) } } }
	wants := [ap.Kind]int{.NEAREST = 4, .CLIPPED = 9, .V2 = 7, .V2_SIGNED = 7, .V3 = 6, .V3_KNOWN = 6, .SHIELD = 6, .SHIELD_KNOWN = 6}
	for want, kind in wants {
		s: ap.State
		for _ in 0 ..< 20 { ap.track(&s, kind, ap.walsh(6)) }
		most: [9]i32
		ap.exhaust(&s, kind, {6}, 0, 0, order[:], most[:])
		first := 9
		#reverse for v, i in most { if v > 0 { first = i } }
		testing.expect_value(t, first, want)
	}
}

@(test)
only_real_attacks_are_sealed :: proc(t: ^testing.T) {
	a: ap.Attack
	a.receipt = {seed = 4, purse = 10, kind = .V3, dwell = 50, wrong = 100_000, spent = 99} // claims are ignored
	a.lies[7] = 0x00FF
	chain := cold.start()
	good := a
	testing.expect(t, ap.seal(&good, &chain) && good.receipt.spent == 8 && good.receipt.epoch == 1 && good.receipt.wrong == ap.DIE)
	image := make([]u8, cold.snapshot_bytes(1))
	defer delete(image)
	testing.expect(t, cold.encode(chain, {good}, image))
	back, fault := cold.decode(image)
	testing.expect(t, fault == .NONE && back == chain)
	was := chain
	for i in 0 ..< 4 {
		bad := a
		switch i {
		case 0:
			bad.receipt.purse = 7
		case 1:
			bad.receipt.dwell = 0
		case 2:
			bad.unused[23] = 1
		case 3:
			bad.receipt.kind = ap.Kind(8)
		}
		testing.expect(t, !ap.seal(&bad, &chain) && chain == was)
	}
}
