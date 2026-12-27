package trio_test

import hi "../../harmonia-invents-a001/src"
import toys "../../harmonia/boxes"
import ha "../../harmonia/src"
import hf "../src"
import "core:math/bits"
import "core:testing"

Stage :: struct { // a speaker, a mix-up, a table for three
	toy, other:  toys.Toy,
	n, spare:    ha.Neighbour,
	z:           hf.Table,
	own:         hi.Bed,
	x:           [2][hf.LISTEN]u64,
	truth:       [2][hf.LISTEN]u16,
	order:       [ha.WIRES]u8, // wire i arrives at place order[i]
	shelf:       ^hi.Shelf,
	asked:       int,
}

// Toys with 8 to 20 wires, plugged in by lot, then leaking if wanted.
set_up :: proc(seed: u32, lot, leak: bool, noise := u32(4)) -> ^Stage {
	s := new(Stage)
	for k := seed;; k += 1000 {
		d, e := ha.dice_from(k), ha.dice_from(k)
		s.n, s.spare = toys.toy(&s.toy, &d), toys.toy(&s.other, &e)
		if s.n.wires >= 12 && s.n.wires <= 20 && s.n.words >= 8 { break }
	}
	w := s.n.wires
	d := ha.dice_from(~seed)
	for i in 0 ..< w { s.order[i] = u8(i) }
	if lot { for i := w - 1; i > 0; i -= 1 { j := ha.below(&d, i + 1); s.order[i], s.order[j] = s.order[j], s.order[i] } }
	sky := ha.sky_start({"", noise, 20, 0, 0, false, 1}, &s.n, seed)
	for part in 0 ..< 2 { for t in 0 ..< hf.LISTEN {
		plain: u64
		plain, s.truth[part][t] = ha.blow(&sky, &s.n)
		y := u64(0)
		for i in 0 ..< w { y |= plain >> uint(i) & 1 << s.order[i] }
		if leak { y = (y ~ y << 1) & ha.low_wires(w) }
		s.x[part][t] = y
	} }
	s.z.dice = ha.dice_from(seed)
	hf.meet(&s.z.bed, &s.x[0], &s.spare)
	return s
}
take_down :: proc(s: ^Stage) {
	if s.shelf != nil { for v in ([]^hi.View{&s.z.blind.view[0], &s.z.blind.view[1], &s.own.view[0], &s.own.view[1]}) { delete(v.row) }; hi.free_shelf(s.shelf) }
	free(s)
}
answer :: proc "contextless" (data: rawptr, at: int) -> u16 { s := (^Stage)(data); s.asked += 1; return s.truth[0][at] }

together :: proc(s: ^Stage, who: hf.Company, allowed := hf.ALLOWED) -> hf.Result {
	if s.shelf == nil { s.shelf = hi.make_shelf(s.n.wires) }
	album: hi.Album
	for w, i in ([]string{"i1-ninx", "i1-minx", "1i^n", "wi-1-n"}) { album.recipe[i], _ = hi.read(w); album.n += 1 }
	s.own.world = s.x[0]
	best := hi.invent(&s.own, s.shelf, &album, ha.REST, &s.spare)
	hf.think(&s.z, who, &s.own, &best, &album, s.shelf, &s.spare, 5)
	return hf.decide(&s.z, who, ha.REST, &s.x[1], hf.LISTEN, &s.spare, {s, answer, allowed, false})
}
right_with :: proc(s: ^Stage, f: ^hf.Idea) -> (right: int) {
	x := s.x[1]
	hf.dress(f, x[:], hf.LISTEN, s.n.wires)
	b := ha.body_start()
	s.n.wake(s.n.inside)
	for v, t in x { word, _ := ha.together(f.shape, &b, &s.n, v); right += int(word == s.truth[1][t]) }
	return
}

@(test)
ferryman_finds_the_plugs_when_he_knows_the_words :: proc(t: ^testing.T) {
	for seed in u32(1) ..= 4 {
		s := set_up(seed, true, false)
		defer take_down(s)
		pins: [10]hf.Answer
		for &p, i in pins { p = {i * 97 + 3, s.truth[0][i * 97 + 3]} }
		hf.sort_plugs(&s.z.desk, &s.x[0], s.z.bed.voice[:s.n.words], s.n.wires, pins[:], 6, &s.z.dice)
		testing.expect(t, s.z.desk.n > 0 && s.z.desk.sorted >= 6)
		f := hf.Idea{order = s.z.desk.best[0].order, sorted = true, shape = ha.REST}
		testing.expectf(t, right_with(s, &f) > 700, "toy %d: %d right", seed, right_with(s, &f))
		seen: u64
		for o in f.order[:s.n.wires] { seen |= 1 << o }
		testing.expect_value(t, seen, ha.low_wires(s.n.wires)) // every wire has one place
	}
}

@(test)
she_hears_the_rule_before_the_plugs_are_sorted :: proc(t: ^testing.T) {
	a, b := set_up(21, false, false), set_up(21, true, false)
	defer { take_down(a); take_down(b) }
	// the same moments, other plugs, and only then the leak: distances after taking the leak away must be the same
	for v in 0 ..< 40 { for w in 0 ..< v { testing.expect_value(t, bits.count_ones(a.x[0][v] ~ a.x[0][w]), bits.count_ones(b.x[0][v] ~ b.x[0][w])) } }
	// Only where the words are few. 64 words on 15 wires (seed 23) are so many that nearly every muddle keeps distances like theirs: there the
	// leak is not among the ten best, and only her notebook, in which it stands, brings it to the table.
	heard := 0
	for seed in u32(21) ..= 28 {
		s := set_up(seed, true, true, 2)
		defer take_down(s)
		if s.n.words > 16 { continue }
		heard += 1
		s.shelf = hi.make_shelf(s.n.wires)
		hf.blind_look(&s.z.blind, &s.z.bed, s.shelf)
		found := false
		for &c in s.z.blind.base[:s.z.blind.n] {
			x := s.x[0]
			g := hi.Glasses{{c.recipe, {}}, 1}
			hi.wear(&g, x[:], 0, s.n.wires)
			// does it undo the leak? Then every arriving moment is the plugged one again,
			good := 0
			plain := s.x[0]
			for &v in plain { y := u64(0); c := u64(0); for i in 0 ..< s.n.wires { c ~= v >> uint(i) & 1; y |= c << uint(i) }; v = y } // the leak undone by adding along
			// or the plugged one in another order: then all distances are the same, and Ferryman does the rest
			for v in 0 ..< hf.LISTEN - 1 { good += int(bits.count_ones(x[v] ~ x[(v * 7 + 1) % hf.LISTEN]) == bits.count_ones(plain[v] ~ plain[(v * 7 + 1) % hf.LISTEN])) }
			found ||= good == hf.LISTEN - 1
		}
		testing.expectf(t, found, "toy %d: the leak was not heard among %d", seed, s.z.blind.n)
	}
	testing.expect(t, heard >= 3)
}

@(test)
no_two_bases_differ_only_in_their_plugs :: proc(t: ^testing.T) {
	s := set_up(31, true, true)
	defer take_down(s)
	s.shelf = hi.make_shelf(s.n.wires)
	hf.blind_look(&s.z.blind, &s.z.bed, s.shelf)
	testing.expect(t, s.z.blind.n > 1)
	for b, i in s.z.blind.base[:s.z.blind.n] { for c in s.z.blind.base[:i] { testing.expect(t, b.far != c.far && c.off <= b.off) } }
}

@(test)
three_do_what_no_two_can :: proc(t: ^testing.T) {
	sum: [4]int
	for seed in u32(41) ..= 43 {
		s := set_up(seed, true, true)
		defer take_down(s)
		for who, k in ([4]hf.Company{{.RECIPES, .FERRYMAN, .PRISMATIC}, {.RECIPES, .FERRYMAN}, {.RECIPES, .PRISMATIC}, {.FERRYMAN, .PRISMATIC}}) {
			r := together(s, who)
			if r.new { sum[k] += right_with(s, &r.idea) }
		}
	}
	testing.expectf(t, sum[0] > 2600, "three together: %d of 3072", sum[0])
	for v, k in sum[1:] { testing.expectf(t, v < sum[0] - 900, "company %d: %d, three together: %d", k + 1, v, sum[0]) }
}

@(test)
every_question_is_counted :: proc(t: ^testing.T) {
	s := set_up(51, true, true)
	defer take_down(s)
	for allowed in ([]int{0, 2, 8, 99}) {
		s.asked = 0
		r := together(s, {.RECIPES, .FERRYMAN, .PRISMATIC}, allowed)
		testing.expect_value(t, r.asked, s.asked)
		testing.expectf(t, r.asked <= min(allowed, hf.QUESTIONS), "asked %d, allowed %d", r.asked, allowed)
		for p, i in s.z.pins[:r.asked] { // never twice about the same moment, and the answer is kept as given
			testing.expect_value(t, p.word, s.truth[0][p.at])
			for q in s.z.pins[:i] { testing.expect(t, p.at != q.at) }
		}
	}
	s.asked = 0
	_ = together(s, {.RECIPES, .FERRYMAN}) // without Prismatic nobody asks
	testing.expect_value(t, s.asked, 0)
}

@(test)
nothing_wrong_nothing_changed :: proc(t: ^testing.T) {
	for seed in u32(61) ..= 63 {
		s := set_up(seed, false, false)
		defer take_down(s)
		me := hf.Idea{shape = ha.REST}
		was := right_with(s, &me)
		r := together(s, {.RECIPES, .FERRYMAN, .PRISMATIC})
		testing.expectf(t, right_with(s, &r.idea) >= was - 10 if r.new else true, "toy %d", seed)
	}
}

@(test)
an_answer_speaks_only_for_older_ideas :: proc(t: ^testing.T) {
	s := set_up(71, true, true)
	defer take_down(s)
	r := together(s, {.RECIPES, .FERRYMAN, .PRISMATIC})
	testing.expect(t, r.asked > 0)
	late := 0
	for &f in s.z.world[1:s.z.n] {
		testing.expect(t, f.since <= r.asked && (f.sorted || f.since == 0))
		late += int(f.since > 0)
	}
	testing.expect(t, late > 0) // Ferryman sorted again with the answers, and says when
}

@(test)
the_world_says_no_to_nonsense_and_counts_ticks_rightly :: proc(t: ^testing.T) {
	for seed in u32(81) ..= 83 {
		s := set_up(seed, false, false, 2)
		defer take_down(s)
		straight := hf.Idea{shape = ha.REST}
		_ = hf.world_says(&s.z.bed, &s.x[1], hf.LISTEN, ha.REST, &straight, &s.spare)
		for &part, p in s.x { for &v, k in part { v = ha.turn_back(v, (p * hf.LISTEN + k) % s.n.wires, s.n.wires) } } // the plug rolls
		follow, _ := hi.read("it-n")
		same, _ := hi.read("ib")
		good, bad := hf.Idea{glasses = {{follow, {}}, 1}, shape = ha.REST}, hf.Idea{glasses = {{same, {}}, 1}, shape = ha.REST}
		testing.expectf(t, right_with(s, &good) > 850, "toy %d: %d right", seed, right_with(s, &good))
		says := hf.world_says(&s.z.bed, &s.x[1], hf.LISTEN, ha.REST, &good, &s.spare)
		testing.expect_value(t, good.is, straight.is) // she counts the ticks rightly: it sounds exactly as if the plug had never rolled
		testing.expectf(t, says == .SOUNDS_BETTER, "toy %d: %v, %d after %d", seed, says, good.is, good.was)
		testing.expect_value(t, hf.world_says(&s.z.bed, &s.x[1], hf.LISTEN, ha.REST, &bad, &s.spare), hf.Says.NO)
	}
}
