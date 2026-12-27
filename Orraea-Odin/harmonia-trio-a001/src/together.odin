package harmonia_trio

import hi "../../harmonia-invents-a001/src"
import ha "../../harmonia/src"
import pr "../../prismatic/src"

QUESTIONS :: 16 // room for so many answers
ALLOWED :: 8 // she may ask so often in a life: "what did you say just then?"
SURE :: #config(SURE, 4) // a short idea that was right so many times, where others were wrong, is believed
AHEAD_BY :: #config(AHEAD_BY, 2) // so many answers must speak for a new idea that sounds no better than the old
MOMENTS :: 64
BEHIND :: #config(BEHIND, 1) // behind so many glasses Ferryman sorts with patience, and behind nothing at all

Friend :: enum u8 {RECIPES, FERRYMAN, PRISMATIC}
Company :: bit_set[Friend]

Table :: struct {
	bed:    Bed,
	blind:  Blind,
	desk:   Desk,
	finds:  [hi.KEEP]Idea, // recipes only
	n_finds: int,
	base:   [1 + 16 + BASES]hi.Glasses, // over which plugs are sorted; the first is nothing at all
	n_base: int,
	from_ferryman: [2 * ORDERS]Idea,
	n_ferryman:    int,
	world:  [pr.WORLDS]Idea,
	n:      int,
	pins:   [QUESTIONS]Answer,
	asked:  int,
	dice:   ha.Dice,
}

Asking :: struct { // the way to the speaker. It is used only through ask()
	data:   rawptr,
	answer: proc "contextless" (data: rawptr, at: int) -> u16,
	allowed:   int, // so many questions
	by_chance: bool, // a control: moments by lot, not by Prismatic
}

@(private)
put_idea :: proc "contextless" (list: []Idea, n: ^int, f: ^Idea) {
	for &o in list[:n^] {
		if alike(&o, f) { if f.feels > o.feels { o = f^ }; return }
	}
	if n^ < len(list) { list[n^] = f^; n^ += 1; return }
	worst := 0
	for o, i in list { if o.feels < list[worst].feels { worst = i } }
	if f.feels > list[worst].feels { list[worst] = f^ }
}
@(private)
alike :: proc "contextless" (a, b: ^Idea) -> bool {
	same := 0
	for w, t in a.said { same += int(w == b.said[t]) }
	return same * 16 >= LISTEN * 15
}

// Ferryman sorts behind these glasses. `beginnings` tells how long he may try.
@(private)
sorted_behind :: proc(z: ^Table, g: hi.Glasses, spare: ^ha.Neighbour, beginnings, most: int) -> (best: i64) {
	g := g
	world := z.bed.world
	hi.wear(&g, world[:], 0, spare.wires)
	sort_plugs(&z.desk, &world, z.bed.voice[:z.bed.voices], spare.wires, z.pins[:z.asked], beginnings, &z.dice)
	for &o in z.desk.best[:min(z.desk.n, most)] {
		f := Idea{glasses = g, order = o.order, sorted = true, shape = ha.REST, since = z.asked}
		feel_idea(&z.bed, &f, spare)
		if f.feels <= 0 { continue }
		best = max(best, f.feels)
		listen_with(&z.bed, &f, spare)
		put_idea(z.from_ferryman[:], &z.n_ferryman, &f)
	}
	return
}

// All that she and Ferryman can think of, before anybody is asked. `made` are the finds of harmonia-invents-a001.
think :: proc(z: ^Table, who: Company, made: ^hi.Bed, best: ^hi.Find, album: ^hi.Album, s: ^hi.Shelf, spare: ^ha.Neighbour, seed: u32) {
	z.n_finds, z.n_ferryman, z.asked, z.desk.sorted = 0, 0, 0, 0
	z.dice = ha.dice_from(seed)
	if .RECIPES in who {
		add :: proc(z: ^Table, m: ^hi.Find, spare: ^ha.Neighbour) {
			if m.glasses.n == 0 || m.feels <= 0 { return }
			f := Idea{glasses = m.glasses, shape = m.shape}
			feel_idea(&z.bed, &f, spare)
			listen_with(&z.bed, &f, spare)
			put_idea(z.finds[:], &z.n_finds, &f)
		}
		add(z, best, spare)
		for &m in made.best[:made.n] { add(z, &m, spare) }
	}
	if .FERRYMAN not_in who { return }
	z.base[0], z.n_base = {}, 1
	if .RECIPES in who {
		blind_look(&z.blind, &z.bed, s)
		for r in album.recipe[:min(album.n, 8)] { z.base[z.n_base] = {{r, {}}, 1}; z.n_base += 1 }
		next: for b in z.blind.base[:z.blind.n] {
			for g in z.base[1:z.n_base] { if g.recipe[0] == b.recipe { continue next } }
			z.base[z.n_base] = {{b.recipe, {}}, 1}
			z.n_base += 1
		}
	}
	// A short try behind all, a long one behind nothing at all and behind the glasses with which his orders feel best.
	top: [BEHIND]int
	feels: [BEHIND]i64
	for g, i in z.base[1:z.n_base] {
		was := z.n_ferryman
		z.n_ferryman = 0
		f := sorted_behind(z, g, spare, 6, 1)
		z.n_ferryman = was
		for at in 0 ..< BEHIND {
			if f <= feels[at] { continue }
			for j := BEHIND - 1; j > at; j -= 1 { feels[j], top[j] = feels[j - 1], top[j - 1] }
			feels[at], top[at] = f, i + 1
			break
		}
	}
	keep: [BEHIND]hi.Glasses
	for t, at in top { keep[at] = z.base[t] }
	z.n_base = 1
	for g, at in keep { if top[at] > 0 { z.base[z.n_base] = g; z.n_base += 1 } }
	for b in z.base[:z.n_base] { _ = sorted_behind(z, b, spare, 24, ORDERS) }
	for _ in 0 ..< 2 {
		b := -1
		for f, i in z.from_ferryman[:z.n_ferryman] { if f.shape == ha.REST && (b < 0 || f.feels > z.from_ferryman[b].feels) { b = i } }
		if b >= 0 { grow_behind(&z.bed, &z.from_ferryman[b], spare); listen_with(&z.bed, &z.from_ferryman[b], spare) }
	}
}

@(private)
best_of :: proc "contextless" (list: []Idea) -> (best: int) {
	best = -1
	for f, i in list { if best < 0 || f.feels > list[best].feels { best = i } }
	return
}

@(private)
Score :: struct {right, wrong: int}
// Only answers that came after the idea can speak for it: Ferryman makes his orders so that they fit the answers he knows.
@(private)
score :: proc "contextless" (z: ^Table, f: ^Idea, since: int) -> (s: Score) {
	for p in z.pins[since:z.asked] { if f.said[p.at] == p.word { s.right += 1 } else { s.wrong += 1 } }
	return
}

// Worlds that are still possible, and the question that parts them best. `among` are the ones still in the race.
@(private)
which_moment :: proc(z: ^Table, among: u32, by_chance: bool) -> int {
	label: [pr.WORLDS]u8
	for i in 0 ..< z.n { label[i] = u8(i); for j in 0 ..< i { if alike(&z.world[i], &z.world[j]) { label[i] = label[j]; break } } }
	test: [MOMENTS]pr.World_Test
	at: [MOMENTS]int
	n := 0
	first := ha.below(&z.dice, LISTEN / MOMENTS - 4) + 2
	next: for k in 0 ..< MOMENTS {
		t := first + k * (LISTEN / MOMENTS)
		for p in z.pins[:z.asked] { if p.at == t { continue next } }
		words: [pr.WORLDS]u16
		n_words, unsteady := 0, 0
		for i in 0 ..< z.n {
			w := z.world[i].said[t]
			r := 0
			for r < n_words && words[r] != w { r += 1 }
			if r == n_words { words[r] = w; n_words += 1 }
			test[n].reads[i] = u8(r)
			if among >> uint(i) & 1 == 1 { for b in t - 2 ..= t + 2 { unsteady += int(z.world[i].said[b] != w) } }
		}
		test[n].cost = u32(4 + unsteady) // where words change just now, an answer says little
		at[n] = t
		n += 1
	}
	if by_chance { return at[ha.below(&z.dice, n)] }
	pick := pr.static_greedy(label[:z.n], test[:n], among)
	return at[pick] if pick >= 0 else -1
}

Result :: struct {idea: Idea, new: bool, asked: int, says: Says}

// Who she becomes. `old` is who she is now, `fresh` 1,024 ticks that had no part in the finding.
decide :: proc(z: ^Table, who: Company, old: ha.Shape, fresh: ^[LISTEN]u64, from: int, spare: ^ha.Neighbour, ask: Asking) -> (r: Result) {
	z.world[0] = {shape = old}
	listen_with(&z.bed, &z.world[0], spare)
	z.n = 1
	pull :: proc "contextless" (z: ^Table, list: []Idea, most: int) { // the best sounding ones
		taken: u64
		next: for _ in 0 ..< most {
			b := -1
			for f, i in list { if taken >> uint(i) & 1 == 0 && (b < 0 || f.feels > list[b].feels) { b = i } }
			if b < 0 { return }
			taken |= 1 << uint(b)
			for &o in z.world[:z.n] { if alike(&o, &list[b]) { continue next } }
			z.world[z.n] = list[b]
			z.n += 1
		}
	}
	pull(z, z.finds[:z.n_finds], 7 if .FERRYMAN in who else 15)
	pull(z, z.from_ferryman[:z.n_ferryman], pr.WORLDS - z.n)
	pick := best_of(z.world[1:z.n]) + 1
	if .PRISMATIC in who && z.n > 1 { pick = question(z, who, spare, ask) }
	r.asked = z.asked
	r.idea = z.world[pick]
	if pick == 0 { return }
	r.says = world_says(&z.bed, fresh, from, old, &r.idea, spare)
	new, was := score(z, &r.idea, r.idea.since), score(z, &z.world[0], r.idea.since)
	switch r.says {
	case .SOUNDS_BETTER: r.new = new.right >= was.right
	case .SOUNDS_RIGHT: r.new = new.right >= was.right + AHEAD_BY
	case .NO:
	}
	return
}

@(private)
question :: proc(z: ^Table, who: Company, spare: ^ha.Neighbour, ask: Asking) -> (leader: int) {
	for {
		// Who is still in the race, and who leads?
		wrong := max(int)
		s: [pr.WORLDS]Score
		for &f, i in z.world[:z.n] { s[i] = score(z, &f, f.since); wrong = min(wrong, s[i].wrong) }
		race := u32(0)
		leader = -1
		for &f, i in z.world[:z.n] {
			if s[i].wrong > wrong { continue }
			race |= 1 << uint(i)
			short := !f.sorted && s[i].right >= SURE
			if short && (leader < 0 || z.world[leader].sorted) || leader < 0 || s[i].right > s[leader].right || s[i].right == s[leader].right && f.feels > z.world[leader].feels {
				if leader >= 0 && !z.world[leader].sorted && s[leader].right >= SURE && !short { continue }
				leader = i
			}
		}
		if !z.world[leader].sorted && s[leader].right >= SURE || z.asked >= min(ask.allowed, QUESTIONS) { return }
		one := true
		for &f, i in z.world[:z.n] { if race >> uint(i) & 1 == 1 && !alike(&f, &z.world[leader]) { one = false } }
		if one {
			if leader == 0 { return }
			mine, hers := s[leader], score(z, &z.world[0], z.world[leader].since)
			if mine.right >= hers.right + AHEAD_BY { return }
			race = 1 | 1 << uint(leader) // all agree, but it must still prove itself against who she is
		}
		at := which_moment(z, race, ask.by_chance)
		if at < 0 { return }
		z.pins[z.asked] = {at, ask.answer(ask.data, at)}
		z.asked += 1
		if .FERRYMAN not_in who { continue }
		// Ferryman sorts again, now with the answer. Orders that were wrong make room.
		z.n_ferryman = 0
		for b in z.base[:z.n_base] { _ = sorted_behind(z, b, spare, 8, ORDERS) }
		for z.n_ferryman > 0 {
			b := best_of(z.from_ferryman[:z.n_ferryman])
			f := z.from_ferryman[b]
			z.n_ferryman -= 1
			z.from_ferryman[b] = z.from_ferryman[z.n_ferryman]
			known := false
			for &o in z.world[:z.n] { if alike(&o, &f) && score(z, &o, o.since).wrong == 0 { known = true } }
			if known { continue }
			seat := z.n
			for &o, i in z.world[1:z.n] { if o.sorted && score(z, &o, o.since).wrong > 0 { seat = i + 1; break } }
			if seat == pr.WORLDS { break }
			z.world[seat] = f
			z.n = max(z.n, seat + 1)
		}
	}
}

// A control: the answers alone, without any listening. Ferryman brings every wire to where it fits the answers.
lesson :: proc(z: ^Table, spare: ^ha.Neighbour, f: ^Idea) {
	wires := spare.wires
	for i in 0 ..< wires { for j in 0 ..< wires {
		c := i32(0)
		for p in z.pins[:z.asked] { c += i32((z.bed.voice[p.word] >> uint(i) ~ z.bed.world[p.at] >> uint(j)) & 1) }
		z.desk.cost[i * wires + j] = c
	} }
	f^ = {sorted = true, shape = ha.REST}
	if !carry(&z.desk, wires, &f.order) { f.sorted = false }
}
