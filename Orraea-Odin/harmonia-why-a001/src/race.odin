package harmonia_why

import hi "../../harmonia-invents-a001/src"
import tr "../../harmonia-trio-a001/src"
import ha "../../harmonia/src"
import pr "../../prismatic/src"

// The race of ideas, as in harmonia-trio-a001 and harmonia-sure-a001. There it is private and one long loop; here it is taken apart, so that
// she can think between two questions.

@(private)
Score :: struct {right, wrong: int}
@(private)
score :: proc "contextless" (z: ^tr.Table, f: ^tr.Idea, since: int) -> (s: Score) { // only answers that came after the idea can speak for it
	for p in z.pins[since:z.asked] { if f.said[p.at] == p.word { s.right += 1 } else { s.wrong += 1 } }
	return
}
// What foreseen answers prove, in bits. A word nobody had told her yet proves as much as it is hard to guess. A word she was told before proves
// one bit, because Ferryman sorts so that told words fit. The speaker holds a word for a while: the same word close by proves nothing.
@(private)
evidence :: proc "contextless" (z: ^tr.Table, f: ^tr.Idea, since, a_word: int) -> (bits, times: int) {
	next: for p, i in z.pins[since:z.asked] {
		if f.said[p.at] != p.word { continue }
		told := false
		for q in z.pins[:since + i] { if q.word == p.word { told = true; if abs(q.at - p.at) < HELD { continue next } } }
		bits += 1 if told else a_word
		times += 1
	}
	return
}
HELD :: 64 // ticks
APART :: 16 // ticks: no question this close to an earlier one
@(private)
alike :: proc "contextless" (a, b: ^tr.Idea) -> bool {
	same := 0
	for w, t in a.said { same += int(w == b.said[t]) }
	return same * 16 >= tr.LISTEN * 15
}

@(private)
take_best :: proc "contextless" (z: ^tr.Table, list: []tr.Idea, most: int) { // the best sounding ones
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
// Who is still in the race, who leads, and do all in it say the same?
@(private)
who_leads :: proc "contextless" (z: ^tr.Table) -> (leader: int, race: u32, one: bool) {
	wrong := max(int)
	s: [pr.WORLDS]Score
	for &f, i in z.world[:z.n] { s[i] = score(z, &f, f.since); wrong = min(wrong, s[i].wrong) }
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
	one = true
	for &f, i in z.world[:z.n] { if race >> uint(i) & 1 == 1 && !alike(&f, &z.world[leader]) { one = false } }
	return
}
// Ferryman sorts again, now with the answer. Orders that were wrong make room.
@(private)
sort_again :: proc(z: ^tr.Table, spare: ^ha.Neighbour) {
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
		for p in z.pins[:z.asked] { if abs(p.at - t) <= APART { continue next } }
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
