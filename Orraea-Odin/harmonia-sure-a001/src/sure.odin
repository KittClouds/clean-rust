// harmonia-sure: when may Harmonia stop asking? In harmonia-trio-a001 she fell silent too early, in three ways: an idea was two answers ahead
// but only half sorted, or no question could part the ideas that were left, or she had no idea at all and did not dare to ask.
// Here one rule holds for all three: nothing ends the asking until something sounds right, in the world she has already listened to.
// The table for three, Ferryman's part, the feeling and the last word of the fresh world are those of harmonia-trio-a001, imported.
package harmonia_sure

import tr "../../harmonia-trio-a001/src"
import hi "../../harmonia-invents-a001/src"
import ha "../../harmonia/src"
import pr "../../prismatic/src"

Habit :: enum u8 {
	TRY_ON, // an idea that is ahead ends the asking only if it sounds right when tried on
	GO_ON, // when no question parts the ideas that are left, she asks about any moment
	DARE, // who she is now ends the asking only if that sounds right. Without this she asks nobody when she has no idea
	SPEND, // for a control: nothing ends the asking before all questions are used
	PEEK, // for a control that is not allowed: she tries it on in the fresh world, which is to decide
}
Habits :: bit_set[Habit]
UNTIL_SURE :: Habits{.TRY_ON, .GO_ON, .DARE}

Result :: struct {
	idea:  tr.Idea,
	new:   bool,
	asked: int,
	says:  tr.Says,
	tried: int, // how often she tried an idea on before she could stop
}

// Who she becomes. As tr.decide, with a habit.
decide :: proc(z: ^tr.Table, old: ha.Shape, fresh: ^[tr.LISTEN]u64, from: int, spare: ^ha.Neighbour, ask: tr.Asking, habit: Habits) -> (r: Result) {
	z.world[0] = {shape = old}
	tr.listen_with(&z.bed, &z.world[0], spare)
	z.n = 1
	pull :: proc "contextless" (z: ^tr.Table, list: []tr.Idea, most: int) { // the best sounding ones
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
	pull(z, z.finds[:z.n_finds], 7)
	pull(z, z.from_ferryman[:z.n_ferryman], pr.WORLDS - z.n)
	if z.n == 1 && .DARE not_in habit { r.idea = z.world[0]; return }
	pick: int
	pick, r.tried = question(z, old, fresh, from, spare, ask, habit)
	r.asked = z.asked
	r.idea = z.world[pick]
	if pick == 0 { return }
	r.says = tr.world_says(&z.bed, fresh, from, old, &r.idea, spare)
	new, was := score(z, &r.idea, r.idea.since), score(z, &z.world[0], r.idea.since)
	switch r.says {
	case .SOUNDS_BETTER: r.new = new.right >= was.right
	case .SOUNDS_RIGHT: r.new = new.right >= was.right + tr.AHEAD_BY
	case .NO:
	}
	return
}

@(private)
Score :: struct {right, wrong: int}
@(private)
score :: proc "contextless" (z: ^tr.Table, f: ^tr.Idea, since: int) -> (s: Score) { // only answers that came after the idea can speak for it
	for p in z.pins[since:z.asked] { if f.said[p.at] == p.word { s.right += 1 } else { s.wrong += 1 } }
	return
}
@(private)
alike :: proc "contextless" (a, b: ^tr.Idea) -> bool {
	same := 0
	for w, t in a.said { same += int(w == b.said[t]) }
	return same * 16 >= tr.LISTEN * 15
}

@(private)
question :: proc(z: ^tr.Table, old: ha.Shape, fresh: ^[tr.LISTEN]u64, from: int, spare: ^ha.Neighbour, ask: tr.Asking, habit: Habits) -> (leader, tried: int) {
	for {
		wrong := max(int)
		s: [pr.WORLDS]Score
		for &f, i in z.world[:z.n] { s[i] = score(z, &f, f.since); wrong = min(wrong, s[i].wrong) }
		race := u32(0)
		leader = -1
		for &f, i in z.world[:z.n] {
			if s[i].wrong > wrong { continue }
			race |= 1 << uint(i)
			short := !f.sorted && s[i].right >= tr.SURE
			if short && (leader < 0 || z.world[leader].sorted) || leader < 0 || s[i].right > s[leader].right || s[i].right == s[leader].right && f.feels > z.world[leader].feels {
				if leader >= 0 && !z.world[leader].sorted && s[leader].right >= tr.SURE && !short { continue }
				leader = i
			}
		}
		if z.asked >= min(ask.allowed, tr.QUESTIONS) { return }
		stop := !z.world[leader].sorted && s[leader].right >= tr.SURE
		one := true
		for &f, i in z.world[:z.n] { if race >> uint(i) & 1 == 1 && !alike(&f, &z.world[leader]) { one = false } }
		if one && !stop { stop = leader == 0 || s[leader].right >= score(z, &z.world[0], z.world[leader].since).right + tr.AHEAD_BY }
		if stop && .SPEND not_in habit {
			if (.DARE if leader == 0 else .TRY_ON) not_in habit { return }
			tried += 1
			f := z.world[leader]
			peek := .PEEK in habit
			if tr.world_says(&z.bed, fresh if peek else &z.bed.world, from if peek else 0, old, &f, spare) != .NO { return }
		}
		if one { race = 1 | 1 << uint(leader) } // all agree, but it must still prove itself against who she is
		at := which_moment(z, race, ask.by_chance)
		if at < 0 && .GO_ON in habit { at = which_moment(z, race, true) }
		if at < 0 { return }
		z.pins[z.asked] = {at, ask.answer(ask.data, at)}
		z.asked += 1
		// Ferryman sorts again, now with the answer. Orders that were wrong make room.
		z.n_ferryman = 0
		for b in z.base[:z.n_base] { sorted_behind(z, b, spare, 8, tr.ORDERS) }
		for z.n_ferryman > 0 {
			b := 0
			for f, i in z.from_ferryman[:z.n_ferryman] { if f.feels > z.from_ferryman[b].feels { b = i } }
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

@(private)
sorted_behind :: proc(z: ^tr.Table, g: hi.Glasses, spare: ^ha.Neighbour, beginnings, most: int) {
	g := g
	world := z.bed.world
	hi.wear(&g, world[:], 0, spare.wires)
	tr.sort_plugs(&z.desk, &world, z.bed.voice[:z.bed.voices], spare.wires, z.pins[:z.asked], beginnings, &z.dice)
	next: for &o in z.desk.best[:min(z.desk.n, most)] {
		f := tr.Idea{glasses = g, order = o.order, sorted = true, shape = ha.REST, since = z.asked}
		tr.feel_idea(&z.bed, &f, spare)
		if f.feels <= 0 { continue }
		tr.listen_with(&z.bed, &f, spare)
		list, n := z.from_ferryman[:], &z.n_ferryman
		for &p in list[:n^] { if alike(&p, &f) { if f.feels > p.feels { p = f }; continue next } }
		if n^ < len(list) { list[n^] = f; n^ += 1; continue }
		worst := 0
		for p, i in list { if p.feels < list[worst].feels { worst = i } }
		if f.feels > list[worst].feels { list[worst] = f }
	}
}

// The question that parts the worlds still in the race best. `among` are the ones in it.
@(private)
which_moment :: proc(z: ^tr.Table, among: u32, by_chance: bool) -> int {
	label: [pr.WORLDS]u8
	for i in 0 ..< z.n { label[i] = u8(i); for j in 0 ..< i { if alike(&z.world[i], &z.world[j]) { label[i] = label[j]; break } } }
	test: [tr.MOMENTS]pr.World_Test
	at: [tr.MOMENTS]int
	n := 0
	first := ha.below(&z.dice, tr.LISTEN / tr.MOMENTS - 4) + 2
	next: for k in 0 ..< tr.MOMENTS {
		t := first + k * (tr.LISTEN / tr.MOMENTS)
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
