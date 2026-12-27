// harmonia-why: why does Harmonia stop asking? In harmonia-sure-a001 she simply went on, and that hardly helped, because she can be stuck for
// different reasons. Here she tells five apart, by signs that she can see herself, and each leads to something else.
// The table for three, Ferryman's sorting, the feeling and the last word of the fresh world are those of harmonia-trio-a001, imported.
package harmonia_why

import hi "../../harmonia-invents-a001/src"
import tr "../../harmonia-trio-a001/src"
import ha "../../harmonia/src"
import pr "../../prismatic/src"

ENOUGH_DOUBT :: #config(ENOUGH_DOUBT, 12) // up to here an idea that is new and sounds right gets a try of its own
PRICE :: #config(PRICE, 10) // a question must be good for so many right words in 1,024
PROOF :: #config(PROOF, 8) // bits. A foreseen answer proves the more, the more words there are: a new one of 16 is worth 4 bits
STREAK :: #config(STREAK, 4) // so many foreseen in a row end the asking even if a rival foresaw them too
DOUBT :: #config(DOUBT, 8) // an answer she had not foreseen adds 2, a foreseen word that is new takes 1 away. So much doubt, and she has no words for this world
MOST :: 16 // questions in a life

Reason :: enum u8 {
	SURE, // enough evidence to act: one idea has foreseen the answers and sounds right
	NOTHING_LEFT, // all ideas left say the same, or every picture has its name: no question could change her mind
	NOT_WORTH_IT, // too little is at stake for another question, or the purse is empty
	NO_WORDS, // nothing she can say foresees the answers, and there is no sign for a friend
	NEEDS_A_FRIEND, // the same, but something shows who could help. If that friend may be called, he comes, and it goes on
}
Friend :: enum u8 {BEAT, PICTURES}
Friends :: bit_set[Friend]

Mind :: struct {
	z:       tr.Table,
	bed:     hi.Bed,
	beat:    Beat,
	picture: Pictures,
	x:       [tr.LISTEN]u64, // the listened world, evened out if there is a beat
	organs:  ha.Shape,
	self:    tr.Idea, // what she heard before she changed anything
	doubt:   int,
	streak:  int,
	muddled: bool, // a control: she sees the signs, but calls the other friend
}
Result :: struct {
	reason:   Reason,
	needs:    Friends, // what she saw a sign of when her own words failed
	called:   Friends,
	idea:     tr.Idea,
	new:      bool, // is anything worn that she did not have before?
	by_picture: bool, // then it is the pictures
	asked:    int,
}
@(private)
get_ready :: proc(m: ^Mind, s: ^hi.Shelf, album: ^hi.Album, spare: ^ha.Neighbour, seed: u32) {
	for i in 0 ..< ha.RECORD { m.bed.record.x[i] = m.x[tr.LISTEN - ha.RECORD + i] }
	m.organs, _ = ha.grow(spare, &m.bed.record)
	m.bed.world, m.bed.painted = m.x, false
	best := hi.invent(&m.bed, s, album, m.organs, spare)
	tr.meet(&m.z.bed, &m.x, spare)
	pins, asked := m.z.pins, m.z.asked
	tr.think(&m.z, {.RECIPES, .FERRYMAN, .PRISMATIC}, &m.bed, &best, album, s, spare, seed)
	m.z.pins, m.z.asked = pins, asked // these ideas were made without looking at the answers, so all answers may speak for them
	z := &m.z
	z.world[0] = {shape = m.organs}
	tr.listen_with(&z.bed, &z.world[0], spare)
	z.n = 1
	take_best(z, z.finds[:z.n_finds], 7)
	take_best(z, z.from_ferryman[:z.n_ferryman], pr.WORLDS - z.n)
	m.doubt, m.streak = 0, 0
}

// She listens to the world and thinks. No question yet.
wake_up :: proc(m: ^Mind, world: ^[tr.LISTEN]u64, s: ^hi.Shelf, album: ^hi.Album, spare: ^ha.Neighbour, seed: u32) {
	m.x, m.beat, m.z.asked = world^, {}, 0
	get_ready(m, s, album, spare, seed)
	m.self = m.z.world[0]
}
// She asks until she knows why to stop, and then the fresh ticks decide.
live :: proc(m: ^Mind, fresh: ^[tr.LISTEN]u64, from: int, s: ^hi.Shelf, album: ^hi.Album, spare: ^ha.Neighbour, seed: u32, ask: tr.Asking, friends: Friends) -> (r: Result) {
	z := &m.z
	most := min(ask.allowed, MOST)
	pick := 0
	beating := has_beat(&m.x, spare.wires)
	for {
		race: u32
		one: bool
		pick, race, one = who_leads(z)
		f := z.world[pick]
		record := score(z, &f, f.since)
		stake := at_stake(z, race, pick)
		itself := !m.beat.on && pick == 0
		bits, times := evidence(z, &f, f.since, bits_of(spare.words))
		proven := bits >= PROOF && times >= 2
		if itself { proven &&= record.wrong * 3 <= record.right } else { proven &&= better(m, record, f.since) }
		if proven && (one || stake < PRICE || m.streak >= STREAK) {
			if tr.world_says(&z.bed, &m.x, 0, m.organs, &f, spare) != .NO { r.reason = .SURE if one || m.streak >= STREAK else .NOT_WORTH_IT; break }
			if stake == 0 { r.reason = .NOTHING_LEFT; break }
		}
		if z.asked >= most { r.reason = .NOT_WORTH_IT; break }
		untried := f.since == z.asked && pick > 0 && m.doubt < ENOUGH_DOUBT && tr.world_says(&z.bed, &m.x, 0, m.organs, &f, spare) != .NO // the doubt is not about this one
		if m.doubt >= DOUBT && !untried || m.doubt > 0 && beating && !m.beat.on && .BEAT not_in r.called { // a beat is a sign of its own: one surprise is enough
			r.needs = {}
			if beating && !m.beat.on { r.needs = {.BEAT} } else {
				look(&m.picture, &m.x, spare.wires)
				if returning(&m.picture) * 2 >= tr.LISTEN { r.needs = {.PICTURES} }
			}
			r.reason = .NO_WORDS if r.needs == {} else .NEEDS_A_FRIEND
			calls := r.needs
			if m.muddled && calls != {} { calls = {.BEAT, .PICTURES} - calls }
			if calls == {} || calls - friends != {} || .BEAT in calls && m.beat.on { break }
			r.called += calls
			if calls == {.PICTURES} { ask_for_names(m, &r, most, ask); break }
			find_beat(&m.beat, &z.desk, &m.x, spare.wires)
			if !m.beat.on { break }
			even_out(&m.beat, m.x[:], 0, spare.wires)
			turn_over(m, spare, seed)
			get_ready(m, s, album, spare, seed)
			continue
		}
		if one { race = 1 | 1 << uint(pick) }
		at := which_moment(z, race, ask.by_chance)
		if at < 0 {
			at = which_moment(z, race, true)
		}
		word := ask.answer(ask.data, at)
		told := false
		for p in z.pins[:z.asked] { told ||= p.word == word }
		if z.world[pick].said[at] == word { m.streak += 1; if !told { m.doubt = max(0, m.doubt - 1) } } else { m.streak = 0; m.doubt += 2 }
		z.pins[z.asked] = {at, word}
		z.asked += 1
		if m.beat.on && m.streak == 0 && turn_over(m, spare, seed) { // the answer says that other wires are upside down
			get_ready(m, s, album, spare, seed)
			continue
		}
		sort_again(z, spare)
	}
	r.asked = z.asked
	r.idea = m.self
	x := fresh^
	if r.by_picture {
		even_out(&m.beat, x[:], from, spare.wires)
		off := 0
		for v in x { _, d := nearest(&m.picture, v); off += d }
		r.new = off * 16 / tr.LISTEN <= m.picture.loose * 3 / 2 + 8 // are they still the same pictures?
		if r.new { r.idea = {shape = ha.REST} }
		return
	}
	f := z.world[pick]
	if pick == 0 && !m.beat.on { return }
	if m.beat.on {
		if !has_beat(&x, spare.wires) { return } // the beat is gone
		even_out(&m.beat, x[:], from, spare.wires)
	}
	new := score(z, &f, f.since)
	switch tr.world_says(&z.bed, &x, from, m.organs, &f, spare) {
	case .NO: return
	case .SOUNDS_RIGHT: if !better(m, new, f.since) { return }
	case .SOUNDS_BETTER: if !better(m, new, f.since) && (m.beat.on || new.right < score(z, &m.self, f.since).right) { return }
	}
	r.idea, r.new = f, true
	return
}
// Did it foresee at least two answers more than she did when she had just woken up?
@(private)
better :: proc "contextless" (m: ^Mind, s: Score, since: int) -> bool { return s.right >= score(&m.z, &m.self, since).right + tr.AHEAD_BY }

// Which wires are upside down? Changes the evened world if that is another set than before.
@(private)
turn_over :: proc(m: ^Mind, spare: ^ha.Neighbour, seed: u32) -> bool {
	voice: [hi.VOICES]u64
	for c in 0 ..< spare.words { voice[c] = spare.say(spare.inside, u16(c)) }
	more := right_way_up(&m.z.desk, &m.x, voice[:spare.words], spare.wires, m.z.pins[:m.z.asked], seed)
	for &v in m.x { v ~= more }
	m.beat.mask ~= more
	return more != 0
}

// At so many of the listened moments somebody in the race says another word than the leader. More cannot be won by asking.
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

@(private)
ask_for_names :: proc(m: ^Mind, r: ^Result, most: int, ask: tr.Asking) {
	z, g := &m.z, &m.picture
	for p in z.pins[:z.asked] { name(g, m.x[p.at], p.word) }
	for {
		i, ticks := unnamed(g)
		if i < 0 { r.reason = .NOTHING_LEFT; break }
		if ticks < PRICE || z.asked >= most { r.reason = .NOT_WORTH_IT; break }
		word := ask.answer(ask.data, g.p[i].at)
		z.pins[z.asked] = {g.p[i].at, word}
		z.asked += 1
		g.p[i].word = word
	}
	// Do the names promise more than she had without them?
	was := score(z, &m.self, 0).right
	r.by_picture = named(g) * z.asked > was * tr.LISTEN
}

// What her neighbour gets to hear from now on.
wear :: proc "contextless" (m: ^Mind, r: ^Result, x: []u64, from: int, spare: ^ha.Neighbour) {
	even_out(&m.beat, x, from, spare.wires)
	if r.by_picture {
		for &v in x { i, _ := nearest(&m.picture, v); if i >= 0 && m.picture.p[i].word != ha.NOBODY { v = spare.say(spare.inside, m.picture.p[i].word) } }
		return
	}
	tr.dress(&r.idea, x, from, spare.wires)
}
