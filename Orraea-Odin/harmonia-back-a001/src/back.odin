// harmonia-back: a friend is a try, not a move. In harmonia-why-a001 Harmonia could call for help, but then her own idea was gone, also when it had been
// the better one. Here she keeps it. Her own line of thought and that of a friend stand side by side, every answer is heard by both, and who foresaw
// more of them is worn. If the fresh world does not like that one either, the next one gets its turn, and at the very end she is simply herself.
// The signs, the friends and the race of ideas are those of harmonia-why-a001.
package harmonia_back

import hw "../../harmonia-why-a001/src"
import hi "../../harmonia-invents-a001/src"
import tr "../../harmonia-trio-a001/src"
import ha "../../harmonia/src"
import pr "../../prismatic/src"
import "core:mem"

ENOUGH_DOUBT :: 12 // these seven numbers are those of harmonia-why-a001
PRICE :: 10
PROOF :: 8
STREAK :: 4
DOUBT :: 8
MOST :: hw.MOST
GIVE_UP :: #config(BACK_GIVE_UP, 24) // new: so much doubt, and she stops although questions are left. Doubt calls a friend, but it does not end the asking
WORTH :: #config(BACK_WORTH, 256) // new: of 1,024 ticks, so many must the pictures promise that can still be named, or Snapshot is not called
LEAD :: #config(BACK_AHEAD, 2) // new: her idea and the friend's say different things. One of them must have foreseen so many more answers before she is sure
DOUBT_LINE :: #config(BACK_DOUBT_LINE, 2) // so many made-up answers stand beside the real ones of an idea, half of them right
DOUBT_NAME :: #config(BACK_DOUBT_NAME, 2) // and beside those of the names, all of them right
PROGRESS :: #config(BACK_PROGRESS, true)
GUEST_FIRST :: #config(BACK_GUEST_FIRST, 2) // new: a friend who has just come may choose so many questions before the less doubtful line does

Reason :: hw.Reason
Friends :: hw.Friends
Who :: enum u8 {HERSELF, OWN, GUEST, NAMES} // whose idea is worn. HERSELF: nothing is changed

Line :: struct { // one line of thought
	z:      tr.Table,
	bed:    hi.Bed,
	beat:   hw.Beat,
	x:      [tr.LISTEN]u64, // the world as this line sees it
	organs: ha.Shape,
	doubt:  int,
	streak: int,
	foresaw: int, // answers foreseen since the friend is there, by whichever idea led at that moment
}
Mind :: struct {
	own, guest: Line,
	has_guest:  bool,
	came:       int, // questions asked when the friend came
	picture:    hw.Pictures,
	over_beat:  bool, // the pictures are taken from the world without its beat
	names:      bool,
	self:       tr.Idea,
	muddled:    bool, // controls: she calls the other friend;
	no_way_back: bool, // or forgets her own idea when a friend comes
}
Result :: struct {
	reason: Reason,
	needs, called: Friends,
	who:    Who,
	idea:   tr.Idea,
	asked:  int,
}
View :: struct {
	pick, stake: int,
	race: u32,
	one, proven, sounds, closed: bool,
	f: tr.Idea,
}

// Two lines must not share the drawing paper on the heap.
Papers :: [4]hi.View
@(private)
papers :: proc "contextless" (l: ^Line) -> Papers { return {l.bed.view[0], l.bed.view[1], l.z.blind.view[0], l.z.blind.view[1]} }
@(private)
give_back :: proc "contextless" (l: ^Line, p: Papers) { l.bed.view = {p[0], p[1]}; l.z.blind.view = {p[2], p[3]} }
@(private)
copy_line :: proc "contextless" (to, from: ^Line) { p := papers(to); to^ = from^; give_back(to, p) }
copy_mind :: proc "contextless" (to, from: ^Mind) {
	own, guest := papers(&to.own), papers(&to.guest)
	to^ = from^
	give_back(&to.own, own); give_back(&to.guest, guest)
}
forget_all :: proc(m: ^Mind) {
	for l in ([]^Line{&m.own, &m.guest}) { for v in papers(l) { delete(v.row) } }
	mem.zero_item(m)
}

@(private)
get_ready :: proc(m: ^Line, s: ^hi.Shelf, album: ^hi.Album, spare: ^ha.Neighbour, seed: u32) {
	for i in 0 ..< ha.RECORD { m.bed.record.x[i] = m.x[tr.LISTEN - ha.RECORD + i] }
	m.organs, _ = ha.grow(spare, &m.bed.record)
	m.bed.world, m.bed.painted = m.x, false
	best := hi.invent(&m.bed, s, album, m.organs, spare)
	tr.meet(&m.z.bed, &m.x, spare)
	pins, asked := m.z.pins, m.z.asked
	tr.think(&m.z, {.RECIPES, .FERRYMAN, .PRISMATIC}, &m.bed, &best, album, s, spare, seed)
	m.z.pins, m.z.asked = pins, asked
	z := &m.z
	z.world[0] = {shape = m.organs}
	tr.listen_with(&z.bed, &z.world[0], spare)
	z.n = 1
	take_best(z, z.finds[:z.n_finds], 7)
	take_best(z, z.from_ferryman[:z.n_ferryman], pr.WORLDS - z.n)
	m.doubt, m.streak = 0, 0
}
wake_up :: proc(m: ^Mind, world: ^[tr.LISTEN]u64, s: ^hi.Shelf, album: ^hi.Album, spare: ^ha.Neighbour, seed: u32) {
	m.own.x, m.own.beat, m.own.z.asked = world^, {}, 0
	get_ready(&m.own, s, album, spare, seed)
	m.self = m.own.z.world[0]
	m.has_guest, m.names, m.over_beat = false, false, false
}

// What does this line think right now?
@(private)
see :: proc(m: ^Mind, l: ^Line, spare: ^ha.Neighbour) -> (v: View) {
	z := &l.z
	v.pick, v.race, v.one = who_leads(z)
	v.f = z.world[v.pick]
	v.stake = at_stake(z, v.race, v.pick)
	record := score(z, &v.f, v.f.since)
	bits, times := evidence(z, &v.f, v.f.since, bits_of(spare.words))
	v.proven = bits >= PROOF && times >= 2
	if !l.beat.on && v.pick == 0 { v.proven &&= record.wrong * 3 <= record.right } else { v.proven &&= better(m, l, record, v.f.since) }
	v.closed = v.one || v.stake < PRICE || l.streak >= STREAK
	v.sounds = tr.world_says(&z.bed, &l.x, 0, l.organs, &v.f, spare) != .NO
	return
}
@(private)
sure :: proc "contextless" (v: ^View) -> bool { return v.proven && v.closed && v.sounds }
@(private)
in_doubt :: proc "contextless" (l: ^Line, v: ^View, much: int) -> bool { // a new idea that sounds right gets a try of its own
	untried := v.f.since == l.z.asked && v.pick > 0 && l.doubt < ENOUGH_DOUBT && v.sounds
	return l.doubt >= much && !untried
}
// However often she was wrong: as long as she has an idea that sounds right, every further answer sorts it better.
@(private)
hopeless :: proc "contextless" (l: ^Line, v: ^View) -> bool { return in_doubt(l, v, GIVE_UP) && !(PROGRESS && v.pick > 0 && v.sounds) }
// A moment at which her idea and the friend's say different words, both for a while. -1: they say the same, or one is ahead already.
@(private)
duel :: proc(m: ^Mind, o, g: ^View) -> int {
	if abs(m.own.foresaw - m.guest.foresaw) >= LEAD { return -1 }
	differ, at, steady := 0, -1, 0
	for w, t in o.f.said { differ += int(w != g.f.said[t]) }
	if differ < PRICE { return -1 }
	next: for _ in 0 ..< tr.LISTEN {
		t := 2 + ha.below(&m.own.z.dice, tr.LISTEN - 4)
		if o.f.said[t] == g.f.said[t] { continue }
		for p in m.own.z.pins[:m.own.z.asked] { if abs(p.at - t) <= APART { continue next } }
		n := 1
		for b in t - 2 ..= t + 2 { n += int(o.f.said[b] == o.f.said[t]) + int(g.f.said[b] == g.f.said[t]) }
		if n > steady { at, steady = t, n }
	}
	return at
}
// Every line hears every answer.
@(private)
hear :: proc(l: ^Line, at: int, word: u16, s: ^hi.Shelf, album: ^hi.Album, spare: ^ha.Neighbour, seed: u32) {
	z := &l.z
	pick, _, _ := who_leads(z)
	told := false
	for p in z.pins[:z.asked] { told ||= p.word == word }
	if z.world[pick].said[at] == word { l.streak += 1; l.foresaw += 1; if !told { l.doubt = max(0, l.doubt - 1) } } else { l.streak = 0; l.doubt += 2 }
	z.pins[z.asked] = {at, word}
	z.asked += 1
	if l.beat.on && l.streak == 0 && turn_over(l, spare, seed) { get_ready(l, s, album, spare, seed); return }
	sort_again(z, spare)
}

live :: proc(m: ^Mind, fresh: ^[tr.LISTEN]u64, from: int, s: ^hi.Shelf, album: ^hi.Album, spare: ^ha.Neighbour, seed: u32, ask: tr.Asking, friends: Friends) -> (r: Result) {
	most := min(ask.allowed, MOST)
	beating := hw.has_beat(&m.own.x, spare.wires)
	for {
		o, g := see(m, &m.own, spare), View{}
		if m.has_guest { g = see(m, &m.guest, spare) }
		alone := !m.has_guest
		own_counts := alone || !m.no_way_back
		if own_counts && sure(&o) || !alone && sure(&g) { // but not while the pictures promise more
			if !m.names || max(promise(m, &m.own), promise(m, &m.guest) if !alone else 0) >= names_hope(&m.picture, most - m.own.z.asked) {
				// the two ideas say different things and are about as good as each other? Then the next question is where they differ
				at := -1
				if !alone && !m.no_way_back && m.own.z.asked < most { at = duel(m, &o, &g) }
				if at < 0 { r.reason = .SURE; break }
				word := ask.answer(ask.data, at)
				hear(&m.own, at, word, s, album, spare, seed)
				hear(&m.guest, at, word, s, album, spare, seed)
				continue
			}
		}
		if own_counts && o.proven && o.stake == 0 && alone { r.reason = .NOTHING_LEFT; break }
		if m.own.z.asked >= most { r.reason = .NOT_WORTH_IT; break }
		// Whom does she need? A beat is a sign of its own: one surprise is enough.
		wants: Friends
		if m.own.doubt > 0 && beating && .BEAT not_in r.called { wants = {.BEAT} } else if in_doubt(&m.own, &o, DOUBT) && (alone || in_doubt(&m.guest, &g, DOUBT)) && !m.names {
			m.over_beat = m.has_guest
			hw.look(&m.picture, &m.guest.x if m.has_guest else &m.own.x, spare.wires)
			names_known(m)
			if hw.returning(&m.picture) * 2 >= tr.LISTEN && names_hope(&m.picture, most - m.own.z.asked) >= WORTH { wants = {.PICTURES} }
		}
		if wants != {} {
			r.needs = wants
			if m.muddled { wants = {.BEAT, .PICTURES} - wants }
			if wants <= friends && wants & r.called == {} {
				r.called += wants
				if wants == {.BEAT} {
					copy_line(&m.guest, &m.own)
					l := &m.guest
					hw.find_beat(&l.beat, &l.z.desk, &l.x, spare.wires)
					if l.beat.on {
						m.has_guest, m.came = true, m.own.z.asked
						m.own.foresaw, l.foresaw = 0, 0
						hw.even_out(&l.beat, l.x[:], 0, spare.wires)
						turn_over(l, spare, seed)
						get_ready(l, s, album, spare, seed)
					}
				} else {
					m.names = true
					if m.muddled { m.over_beat = false; hw.look(&m.picture, &m.own.x, spare.wires); names_known(m) }
				}
				continue
			}
		}
		if m.names { // Snapshot chooses: what is the biggest picture without a name called?
			i, ticks := hw.unnamed(&m.picture)
			if i >= 0 && ticks >= PRICE {
				at := m.picture.p[i].at
				word := ask.answer(ask.data, at)
				m.picture.p[i].word = word
				hear(&m.own, at, word, s, album, spare, seed)
				if m.has_guest { hear(&m.guest, at, word, s, album, spare, seed) }
				continue
			}
		}
		if hopeless(&m.own, &o) && (alone || hopeless(&m.guest, &g)) { r.reason = .NEEDS_A_FRIEND if r.needs - r.called != {} else .NO_WORDS; break }
		l, v := &m.own, &o
		if m.has_guest && (m.own.z.asked - m.came < GUEST_FIRST || m.guest.doubt <= m.own.doubt || m.no_way_back) { l, v = &m.guest, &g }
		race := v.race
		if v.one { race = 1 | 1 << uint(v.pick) }
		at := which_moment(&l.z, race, ask.by_chance)
		if at < 0 { at = which_moment(&l.z, race, true) }
		word := ask.answer(ask.data, at)
		hear(&m.own, at, word, s, album, spare, seed)
		if m.has_guest { hear(&m.guest, at, word, s, album, spare, seed) }
	}
	if m.names { names_known(m) }
	r.asked, r.idea, r.who = m.own.z.asked, m.self, .HERSELF
	// The way back: the most promising first, and then the next, until the fresh world agrees with one.
	order, hope := [3]Who{.OWN, .GUEST, .NAMES}, [3]int{promise(m, &m.own), promise(m, &m.guest) if m.has_guest else -1, names_promise(m) if m.names else -1}
	if m.no_way_back && m.has_guest { hope[0] = -1 }
	for _ in 0 ..< 3 {
		b := 0
		for h, i in hope { if h > hope[b] { b = i } }
		if hope[b] < 0 { return }
		hope[b] = -1
		if f, ok := agrees(m, order[b], fresh, from, spare); ok {
			pick, _, _ := who_leads(&m.own.z)
			r.idea, r.who = f, .HERSELF if order[b] == .OWN && pick == 0 else order[b]
			return
		}
	}
	return
}
@(private)
names_known :: proc "contextless" (m: ^Mind) { // every answer names the picture that was there
	l := &m.guest if m.over_beat else &m.own
	for p in m.own.z.pins[:m.own.z.asked] { hw.name(&m.picture, l.x[p.at], p.word) }
}
// Ticks that have a name or could get one with so many questions.
@(private)
names_hope :: proc "contextless" (g: ^hw.Pictures, questions: int) -> (ticks: int) {
	g := g^
	for _ in 0 ..< questions { i, n := hw.unnamed(&g); if i < 0 || n < PRICE { break }; g.p[i].word = 0 }
	return hw.named(&g)
}
// The names have to foresee answers as well. The first answer names a picture; every later one at the same picture is a test of that name.
@(private)
names_promise :: proc "contextless" (m: ^Mind) -> int {
	l := &m.guest if m.over_beat else &m.own
	word: [hw.PICTURES]u16
	for &w in word { w = ha.NOBODY }
	s: Score
	for p in m.own.z.pins[:m.own.z.asked] {
		i, _ := hw.nearest(&m.picture, l.x[p.at])
		if i < 0 { continue }
		if word[i] == ha.NOBODY { word[i] = p.word } else if word[i] == p.word { s.right += 1 } else { s.wrong += 1 }
	}
	return hw.named(&m.picture) * (s.right + DOUBT_NAME) / (s.right + s.wrong + DOUBT_NAME)
}
// Of 1,024 words, how many may be expected from this line? Counted in answers foreseen before they were given; with a friend there, the same answers for both.
@(private)
promise :: proc "contextless" (m: ^Mind, l: ^Line) -> int {
	pick, _, _ := who_leads(&l.z)
	f := &l.z.world[pick]
	s := score(&l.z, f, f.since)
	if m.has_guest { s = {l.foresaw, m.own.z.asked - m.came - l.foresaw} }
	return (2 * s.right + DOUBT_LINE) * tr.LISTEN / (2 * (s.right + s.wrong + DOUBT_LINE))
}
@(private)
agrees :: proc(m: ^Mind, who: Who, fresh: ^[tr.LISTEN]u64, from: int, spare: ^ha.Neighbour) -> (f: tr.Idea, ok: bool) {
	x := fresh^
	if who == .NAMES {
		if names_promise(m) * m.own.z.asked <= score(&m.own.z, &m.self, 0).right * tr.LISTEN { return }
		if m.over_beat { hw.even_out(&m.guest.beat, x[:], from, spare.wires) }
		off := 0
		for v in x { _, d := hw.nearest(&m.picture, v); off += d }
		return {shape = ha.REST}, off * 16 / tr.LISTEN <= m.picture.loose * 3 / 2 + 8
	}
	l := &m.own if who == .OWN else &m.guest
	z := &l.z
	pick, _, _ := who_leads(z)
	f = z.world[pick]
	if l.beat.on {
		if !hw.has_beat(&x, spare.wires) { return }
		hw.even_out(&l.beat, x[:], from, spare.wires)
	} else if pick == 0 { return m.self, true } // her own idea is to change nothing
	new := score(z, &f, f.since)
	switch tr.world_says(&z.bed, &x, from, l.organs, &f, spare) {
	case .NO: return f, false
	case .SOUNDS_RIGHT: return f, better(m, l, new, f.since)
	case .SOUNDS_BETTER: return f, better(m, l, new, f.since) || !l.beat.on && new.right >= score(z, &m.self, f.since).right
	}
	return f, false
}
@(private)
better :: proc "contextless" (m: ^Mind, l: ^Line, s: Score, since: int) -> bool { return s.right >= score(&l.z, &m.self, since).right + tr.AHEAD_BY }

@(private)
turn_over :: proc(m: ^Line, spare: ^ha.Neighbour, seed: u32) -> bool {
	voice: [hi.VOICES]u64
	for c in 0 ..< spare.words { voice[c] = spare.say(spare.inside, u16(c)) }
	more := hw.right_way_up(&m.z.desk, &m.x, voice[:spare.words], spare.wires, m.z.pins[:m.z.asked], seed)
	for &v in m.x { v ~= more }
	m.beat.mask ~= more
	return more != 0
}
@(private)
at_stake :: proc "contextless" (z: ^tr.Table, race: u32, leader: int) -> (most: int) {
	for &f, i in z.world[:z.n] {
		if race >> uint(i) & 1 == 0 { continue }
		n := 0
		for w, t in f.said { n += int(w != z.world[leader].said[t]) }
		most = max(most, n)
	}
	return
}
@(private)
bits_of :: proc "contextless" (words: int) -> (n: int) { for 2 << uint(n) <= words { n += 1 }; return max(n, 1) }

// What her neighbour gets to hear from now on.
wear :: proc "contextless" (m: ^Mind, r: ^Result, x: []u64, from: int, spare: ^ha.Neighbour) {
	switch r.who {
	case .HERSELF:
	case .NAMES:
		if m.over_beat { hw.even_out(&m.guest.beat, x, from, spare.wires) }
		for &v in x { i, _ := hw.nearest(&m.picture, v); if i >= 0 && m.picture.p[i].word != ha.NOBODY { v = spare.say(spare.inside, m.picture.p[i].word) } }
	case .GUEST: hw.even_out(&m.guest.beat, x, from, spare.wires); tr.dress(&r.idea, x, from, spare.wires)
	case .OWN: tr.dress(&r.idea, x, from, spare.wires)
	}
}
