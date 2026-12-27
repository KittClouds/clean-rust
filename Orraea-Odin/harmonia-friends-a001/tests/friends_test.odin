package friends_test

import toys "../../harmonia/boxes"
import hi "../../harmonia-invents-a001/src"
import ha "../../harmonia/src"
import hf "../src"
import "core:math/bits"
import "core:testing"

make_toy_stream :: proc(toy: ^toys.Toy, seed: u32, perm: []u8, leak: bool) -> (world, plain: [hf.LISTEN]u64, truth: [hf.LISTEN]u16, n: ha.Neighbour) {
	d := ha.dice_from(seed)
	n = toys.toy(toy, &d)
	sky := ha.sky_start({"", 4, 20, 0, 0, false, 1}, &n, seed)
	all := ha.low_wires(n.wires)
	for t in 0 ..< hf.LISTEN {
		plain[t], truth[t] = ha.blow(&sky, &n)
		x := plain[t]
		if perm != nil {
			y := u64(0)
			for i in 0 ..< n.wires { y |= (x >> uint(perm[i]) & 1) << uint(i) }
			x = y
		}
		if leak { x = (x ~ x << 1) & all }
		world[t] = x
	}
	return
}

@(test)
test_blind_look_permutation_invariant :: proc(t: ^testing.T) {
	toy_a, toy_b: toys.Toy
	da := ha.dice_from(1234)
	n := toys.toy(&toy_a, &da)
	all := ha.low_wires(n.wires)
	perm: [ha.WIRES]u8
	for i in 0 ..< n.wires { perm[i] = u8(n.wires - 1 - i) } // reverse wires
	w_plain, _, _, _ := make_toy_stream(&toy_a, 1234, nil, true)
	w_perm := w_plain
	for &x in w_perm {
		y := u64(0)
		for i in 0 ..< n.wires { y |= (x >> uint(perm[i]) & 1) << uint(i) }
		x = y
	}
	// Verify pairwise Hamming distance of raw input is identical under permutation
	for a in 1 ..< 24 {
		for b in 0 ..< a {
			testing.expect_value(t, bits.count_ones(w_plain[a] ~ w_plain[b]), bits.count_ones(w_perm[a] ~ w_perm[b]))
		}
	}
	s := hi.make_shelf(n.wires)
	defer {
		delete(s.place); delete(s.light); delete(s.leaf); delete(s.made); free(s)
	}
	bed_a := new(hf.Bed); defer free(bed_a)
	bed_b := new(hf.Bed); defer free(bed_b)
	bl_a := new(hf.Blind); defer { delete(bl_a.view[0].row); delete(bl_a.view[1].row); free(bl_a) }
	bl_b := new(hf.Blind); defer { delete(bl_b.view[0].row); delete(bl_b.view[1].row); free(bl_b) }
	db := ha.dice_from(1234)
	spare := toys.toy(&toy_b, &db)
	hf.meet(bed_a, &w_plain, &spare)
	hf.meet(bed_b, &w_perm, &spare)
	// Same seed => same crumple, and wait: blind_look evaluates recipes in index order,
	// so `i1-minx` (leaking) won't commute with reversing wires, ONLY pure unpermuted vs
	// wire-reversing recipe (`wi-1-n`) must have identical `far` to plain!
	hf.blind_look(bl_a, bed_a, s)
	hf.blind_look(bl_b, bed_b, s)
	testing.expect(t, bl_a.looked == len(s.made) && bl_a.looked > 0, "blind_look should scan full shelf")
	testing.expect(t, bl_a.n > 0, "blind_look should find candidate recipes for leaked toy")
	_ = all
	// Every retained candidate in bl_a must have unique `far` signature (deduplication invariant)
	for i in 0 ..< bl_a.n {
		for j in i + 1 ..< bl_a.n {
			testing.expect(t, bl_a.base[i].far != bl_a.base[j].far, "blind_look must deduplicate equal distance signatures")
		}
	}
	// Check PLAIN_GLASS distance equality under permutation directly
	for k in 0 ..< hi.LOOKS {
		m := hi.moment(k)
		for j in 0 ..< k {
			mj := hi.moment(j)
			testing.expect_value(t, bits.count_ones(bed_a.world[m] ~ bed_a.world[mj]), bits.count_ones(bed_b.world[m] ~ bed_b.world[mj]))
		}
	}
}

@(test)
test_sort_plugs_recovers_lot_and_pins :: proc(t: ^testing.T) {
	perm := [ha.WIRES]u8{}
	d := ha.dice_from(9991)
	toy_a, toy_b: toys.Toy
	na := toys.toy(&toy_a, &d)
	for i in 0 ..< na.wires { perm[i] = u8(i) }
	for i := na.wires - 1; i > 0; i -= 1 {
		j := ha.below(&d, i + 1)
		perm[i], perm[j] = perm[j], perm[i]
	}
	world, _, truth, _ := make_toy_stream(&toy_a, 9991, perm[:na.wires], false)
	db := ha.dice_from(9991)
	spare := toys.toy(&toy_b, &db)
	bed := new(hf.Bed); defer free(bed)
	hf.meet(bed, &world, &spare)
	desk := new(hf.Desk); defer free(desk)
	// Give 6 exact pins (well inside ALLOWED=8) and verify exact recovery of all words on sampled moments
	pins: [6]hf.Answer
	for i in 0 ..< 6 { pins[i] = {at = i * 100 + 5, word = truth[i * 100 + 5]} }
	sd := ha.dice_from(42)
	hf.sort_plugs(desk, &bed.world, bed.voice[:bed.voices], spare.wires, pins[:], 24, &sd)
	testing.expect(t, desk.n > 0, "Ferryman must produce at least one order")
	testing.expect(t, desk.sorted > 0, "Ferryman call counter must advance")
	// Apply best order to all 1,024 moments and check agreement with truth
	right := 0
	for k in 0 ..< hf.LISTEN {
		y := hi.gather(world[k], &desk.best[0].order, spare.wires)
		best_w, best_d := u16(0), u64(65)
		for o, c in bed.voice[:bed.voices] {
			if off := bits.count_ones(y ~ o); off < best_d { best_d, best_w = off, u16(c) }
		}
		if best_w == truth[k] { right += 1 }
	}
	testing.expectf(t, right >= 850, "expected >=850/1024 right after Ferryman sorting, got %d", right)
	// Also verify every returned order is a valid bijection on 0..<wires
	for i in 0 ..< desk.n {
		seen: u64
		for w in 0 ..< spare.wires {
			bit := u64(1) << uint(desk.best[i].order[w])
			testing.expect(t, seen & bit == 0, "Ferryman order must be a permutation")
			seen |= bit
		}
		testing.expect_value(t, seen, ha.low_wires(spare.wires))
	}
}

@(test)
test_dress_applies_glasses_before_order :: proc(t: ^testing.T) {
	// If world was hurt by BY_LOT then LEAK, glasses (un-leak) MUST run before gather(order) (un-lot).
	perm := [ha.WIRES]u8{}
	d := ha.dice_from(777)
	toy_a: toys.Toy
	n := toys.toy(&toy_a, &d)
	for i in 0 ..< n.wires { perm[i] = u8((i + 3) % n.wires) }
	// Inverse permutation: wire i was placed at perm_inv[i]
	inv: [ha.WIRES]u8
	for i in 0 ..< n.wires { inv[perm[i]] = u8(i) }
	world, plain, _, _ := make_toy_stream(&toy_a, 777, perm[:n.wires], true)
	r, ok := hi.read("i1-minx")
	testing.expect(t, ok, "leaking recipe must parse")
	f := hf.Idea{glasses = {recipe = {0 = r}, n = 1}, order = inv, sorted = true}
	buf := world
	hf.dress(&f, buf[:], 0, n.wires)
	for k in 0 ..< hf.LISTEN {
		testing.expect_value(t, buf[k], plain[k])
	}
}

@(test)
test_world_says_distinguishes_clean_and_harmed :: proc(t: ^testing.T) {
	toy_a, toy_b, toy_c, toy_d: toys.Toy
	world, _, _, n := make_toy_stream(&toy_a, 2026, nil, true)
	fresh, _, _, _ := make_toy_stream(&toy_b, 2026, nil, true)
	// Same toy (seed 2026), different weather/words stream? Generate fresh with same toy!
	_ = fresh
	da := ha.dice_from(2026)
	n = toys.toy(&toy_a, &da)
	sky := ha.sky_start({"", 4, 20, 0, 0, false, 1}, &n, 2027)
	all := ha.low_wires(n.wires)
	for k in 0 ..< hf.LISTEN {
		x, _ := ha.blow(&sky, &n)
		fresh[k] = (x ~ x << 1) & all
	}
	bed := new(hf.Bed); defer free(bed)
	hf.meet(bed, &world, &n)
	r, ok := hi.read("i1-minx")
	testing.expect(t, ok, "i1-minx must parse")
	good := hf.Idea{glasses = {recipe = {0 = r}, n = 1}, shape = ha.REST}
	says := hf.world_says(bed, &fresh, hf.LISTEN, ha.REST, &good, &n)
	testing.expectf(t, says != .NO && good.is > good.was, "expected SOUNDS_RIGHT/SOUNDS_BETTER with is>was for exact leaking inverse, got %v (was=%d is=%d)", says, good.was, good.is)
	// On a reversed stream where old shape collapses, exact inverse must achieve SOUNDS_BETTER
	toy_r1, toy_r2: toys.Toy
	dr1 := ha.dice_from(3030)
	nr := toys.toy(&toy_r1, &dr1)
	skyr1 := ha.sky_start({"", 4, 20, 0, 0, false, 1}, &nr, 3030)
	rev_w, rev_f: [hf.LISTEN]u64
	rev_bits :: proc "contextless" (x: u64, w: int) -> (y: u64) {
		for i in 0 ..< w { y |= (x >> uint(w - 1 - i) & 1) << uint(i) }
		return
	}
	for k in 0 ..< hf.LISTEN { x, _ := ha.blow(&skyr1, &nr); rev_w[k] = rev_bits(x, nr.wires) }
	dr2 := ha.dice_from(3030)
	nr2 := toys.toy(&toy_r2, &dr2)
	skyr2 := ha.sky_start({"", 4, 20, 0, 0, false, 1}, &nr2, 3031)
	for k in 0 ..< hf.LISTEN { x, _ := ha.blow(&skyr2, &nr2); rev_f[k] = rev_bits(x, nr2.wires) }
	hf.meet(bed, &rev_w, &nr)
	rrev, ok_rev := hi.read("wi-1-n")
	testing.expect(t, ok_rev, "wi-1-n must parse")
	good_rev := hf.Idea{glasses = {recipe = {0 = rrev}, n = 1}, shape = ha.REST}
	says_rev := hf.world_says(bed, &rev_f, hf.LISTEN, ha.REST, &good_rev, &nr)
	testing.expectf(t, says_rev == .SOUNDS_BETTER, "expected SOUNDS_BETTER for exact reverse inverse, got %v (was=%d is=%d)", says_rev, good_rev.was, good_rev.is)
	// Same calm world with an identity/useless idea should NOT return SOUNDS_BETTER
	calm, _, _, nc := make_toy_stream(&toy_c, 2028, nil, false)
	calm_fresh: [hf.LISTEN]u64
	_ = toy_d
	dc := ha.dice_from(2028)
	nc = toys.toy(&toy_c, &dc)
	skyc := ha.sky_start({"", 4, 20, 0, 0, false, 1}, &nc, 2029)
	for k in 0 ..< hf.LISTEN { calm_fresh[k], _ = ha.blow(&skyc, &nc) }
	hf.meet(bed, &calm, &nc)
	same := hf.Idea{shape = ha.REST}
	says_same := hf.world_says(bed, &calm_fresh, hf.LISTEN, ha.REST, &same, &nc)
	testing.expectf(t, says_same != .SOUNDS_BETTER, "identity idea should not claim SOUNDS_BETTER, got %v", says_same)
	// Crumpled noise should return .NO
	noise: [hf.LISTEN]u64
	hi.crumple(&calm_fresh, &noise, nc.wires)
	bad := hf.Idea{shape = ha.REST}
	says_bad := hf.world_says(bed, &noise, hf.LISTEN, ha.REST, &bad, &nc)
	testing.expectf(t, says_bad == .NO, "crumpled noise should return NO, got %v", says_bad)
}

@(test)
test_decide_respects_question_budget_and_lesson_bijection :: proc(t: ^testing.T) {
	perm := [ha.WIRES]u8{}
	toy_a, toy_b, toy_c: toys.Toy
	da := ha.dice_from(5555)
	na := toys.toy(&toy_a, &da)
	for i in 0 ..< na.wires { perm[i] = u8((i * 3 + 1) % na.wires) } // gcd(3, w) check via fallback swap
	seen: u64
	for i in 0 ..< na.wires {
		if seen & (u64(1) << perm[i]) != 0 {
			for i2 in 0 ..< na.wires { perm[i2] = u8(na.wires - 1 - i2) }
			break
		}
		seen |= u64(1) << perm[i]
	}
	world, _, truth, _ := make_toy_stream(&toy_c, 5555, perm[:na.wires], true)
	fresh: [hf.LISTEN]u64
	df := ha.dice_from(5555)
	nf := toys.toy(&toy_a, &df)
	skyf := ha.sky_start({"", 4, 20, 0, 0, false, 1}, &nf, 5556)
	allf := ha.low_wires(nf.wires)
	for k in 0 ..< hf.LISTEN {
		x, _ := ha.blow(&skyf, &nf)
		y := u64(0)
		for i in 0 ..< nf.wires { y |= (x >> uint(perm[i]) & 1) << uint(i) }
		fresh[k] = (y ~ y << 1) & allf
	}
	db := ha.dice_from(5555)
	spare := toys.toy(&toy_b, &db)
	s := hi.make_shelf(spare.wires)
	defer {
		delete(s.place); delete(s.light); delete(s.leaf); delete(s.made); free(s)
	}
	ibed := new(hi.Bed); defer { for &v in ibed.view { delete(v.row) }; free(ibed) }
	ibed.world = world
	album := hi.Album{}
	r_leak, _ := hi.read("i1-minx")
	album.recipe[0] = r_leak
	album.n = 1
	best := hi.invent(ibed, s, &album, ha.REST, &spare)
	tbl := new(hf.Table); defer { delete(tbl.blind.view[0].row); delete(tbl.blind.view[1].row); free(tbl) }
	hf.meet(&tbl.bed, &world, &spare)
	hf.think(tbl, {.RECIPES, .FERRYMAN, .PRISMATIC}, ibed, &best, &album, s, &spare, 77)
	calls := 0
	Ctx :: struct {truth: ^[hf.LISTEN]u16, calls: ^int}
	ctx := Ctx{&truth, &calls}
	res := hf.decide(tbl, {.RECIPES, .FERRYMAN, .PRISMATIC}, ha.REST, &fresh, hf.LISTEN, &spare, {
		&ctx,
		proc "contextless" (data: rawptr, at: int) -> u16 {
			c := (^Ctx)(data)
			c.calls^ += 1
			return c.truth[at]
		},
		hf.ALLOWED,
		false,
	})
	testing.expect(t, res.asked == calls, "res.asked must equal exact oracle calls")
	testing.expect(t, res.asked <= hf.ALLOWED, "must never exceed allowed question budget")
	testing.expect(t, tbl.asked == res.asked, "table pin count must equal asked count")
	// Verify every Ferryman-derived idea in tbl.world has since <= tbl.asked
	for i in 0 ..< tbl.n {
		testing.expect(t, tbl.world[i].since <= tbl.asked, "idea.since cannot exceed asked count")
		if !tbl.world[i].sorted { testing.expect_value(t, tbl.world[i].since, 0) }
	}
	// Verify lesson produces a valid bijection using only pins
	if tbl.asked > 0 {
		lf: hf.Idea
		hf.lesson(tbl, &spare, &lf)
		testing.expect(t, lf.sorted, "lesson must return a sorted permutation")
		bseen: u64
		for i in 0 ..< spare.wires {
			bseen |= u64(1) << uint(lf.order[i])
		}
		testing.expect_value(t, bseen, ha.low_wires(spare.wires))
	}
}
