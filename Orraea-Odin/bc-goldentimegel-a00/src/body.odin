// The body: a sheet in which letters travel from any place to any other, while wounds open and close.
//
//   goo    a letter can wade through goo, slowly. Where letters wade, crumbs are drawn together, and thirteen of them close a tube. Through a tube
//          a letter runs. Idle tubes melt where goo is missing. No crumb is ever made or lost.
//   scent  a goal that is called often calls out itself, again and again. The call runs through goo as slowly as a letter would and through tubes as
//          quickly, and every place remembers from where it came first. That is the quickest way there. It is an advice, no more: when it leads
//          into a wound that is new, the letter puts its hand on the wall and goes on.
//   twins  a letter that meets a wall for the first time does not know which hand is better. So it goes both ways at once. Whoever of the two
//          arrives first has the better hand, and the goal writes that to the place where they parted.
//   names  every wound has a name, and a line runs from it to the edge. Who crosses the line takes the name with it, or gives it back. The difference
//          between two letters that went different ways is the sum of the names of all wounds between the ways, and it is nothing when they
//          only went different ways through the same gap. No letter has to remember where it was.
package golden

CLOSED :: 13
FEED :: 3
Tube :: struct {thick, life: i16}
Habits :: struct {
	wade:   int, // ticks for one step through goo, 16 at most. Through a tube it is one
	lanes:  int, // letters that pass a tube or its place in one tick and direction
	life:   int, // ticks that a tube is kept after use
	hunger: int, // so far away it is heard that goo is missing
	call:   int, // ticks between two calls, at least
	tubes, twins, posts, armour: bool,
	slip:   bool, // a letter where a wound opens is pushed to the rim, like the goo. Otherwise it is lost
}
SCENTS :: 16 // goals that can call at the same time
GOOD_HABITS :: Habits{wade = 3, lanes = 6, life = 64, hunger = 24, call = 32, tubes = true, armour = true} // twins and signposts help where nobody calls, and only there

Kind_Of_Letter :: enum u8 {NONE, LETTER, VERDICT}
Letter :: struct {
	using walk: Walker,
	kind:   Kind_Of_Letter,
	from:   i32,
	name:   u16,
	load:   u32,
	twin:   u8, // 0 not split. 1: took the right hand where they parted, 2: the left one
	post:   i32, // where that was
	sector: u8, // and in which direction the goal lay, a quarter of the sheet
	names:  u8, // sum of the names of the wounds it went round
	weather: u16, // which world it met the wall in. When the world has changed since, the wall may be gone
	rest:   u8, // ticks before the next step
	steps:  u16,
	trail:  u16, // how far it was by the scent at the last step it took by it, and which call that was
	heard:  u8,
}
pack :: proc "contextless" (l: ^Letter) -> [PLAIN]u64 {
	return {
		u64(l.at) | u64(l.to) << 20 | u64(l.from) << 40 | u64(l.mode) << 60 | u64(l.head) << 62,
		u64(l.met) | u64(l.post) << 20 | u64(l.best) << 40 | u64(l.first) << 52 | u64(l.sector) << 54 | u64(l.twin) << 56 | u64(l.kind) << 58 | u64(l.rest) << 60,
		u64(l.load) | u64(l.name) << 32 | u64(u8(l.turns)) << 48 | u64(l.names) << 56,
		u64(l.weather) | u64(l.steps) << 16 | u64(l.trail) << 32 | u64(l.heard) << 48,
	}
}
unpack :: proc "contextless" (w: [PLAIN]u64) -> (l: Letter) {
	l.at, l.to, l.from, l.mode, l.head = i32(w[0] & 0xFFFFF), i32(w[0] >> 20 & 0xFFFFF), i32(w[0] >> 40 & 0xFFFFF), Mode(min(w[0] >> 60 & 3, 2)), u8(w[0] >> 62)
	l.met, l.post, l.best = i32(w[1] & 0xFFFFF), i32(w[1] >> 20 & 0xFFFFF), i32(w[1] >> 40 & 0xFFF)
	l.first, l.sector, l.twin, l.kind, l.rest = u8(w[1] >> 52 & 3), u8(w[1] >> 54 & 3), u8(w[1] >> 56 & 3), Kind_Of_Letter(min(w[1] >> 58 & 3, 2)), u8(w[1] >> 60)
	l.load, l.name, l.turns, l.names = u32(w[2]), u16(w[2] >> 32), i8(u8(w[2] >> 48)), u8(w[2] >> 56)
	l.weather, l.steps, l.trail, l.heard = u16(w[3]), u16(w[3] >> 16), u16(w[3] >> 32), u8(w[3] >> 48)
	return
}

News :: enum u8 {ARRIVED, AGAIN, NO_WAY, TORN_LETTER, FELL_IN} // AGAIN: the second twin. NO_WAY: certain, for the world as it is
Report :: struct {
	news:    News,
	shut_in: bool, // NO_WAY: the goal is behind a wall that goes all round it. Otherwise the letter is
	letter:  Letter,
	between: u8, // AGAIN: names of the wounds between the two ways
}
Memory :: struct {names: u8, twin: u8, known: bool, done: bool} // what a goal remembers of a letter that came, by its name

Mark :: struct {far: u16, call, way: u8} // way 4: nothing heard yet
Scent :: struct {
	goal:   i32, // -1: nobody
	heat:   i32, // letters that came, fading
	since:  int, // tick of the last call
	call:   u8, // its number
	mark:   []Mark,
	front:  []i32, // places in the order in which they heard the call
	tube_at, goo_at, end: int, // up to here the call has been passed on through tubes, through goo; heard by so many
}

Body :: struct { // all lines are given by the caller: side * side places, unless it says otherwise
	size:    Size,
	habits:  Habits,
	dead:    []u8, // how many wounds lie over a place. The last place of the square is always dead
	goo:     []i32,
	tube:    [2][]Tube, // to the right, down
	hunger:  [2][]u8, // now, and working space
	line:    []u8, // sum of names whose line lies between a place and the one to its right
	post:    [][2]u8, // signposts, armoured: the better hand for each quarter, and whether it is known
	used:    [][4]u8,
	scent:   [SCENTS]Scent, // mark and front may be left empty, then nobody calls
	letters: []Armoured,
	memory:  []Memory, // 65,536
	reports: []Report, // at least twice as many as letters
	n_reports: int,
	now:     int,
	weather: u16,
	split, verdicts, healed: int,
}
wake :: proc "contextless" (b: ^Body, k: uint, h: Habits, crumbs: i32) { // on zeroed lines
	b.size, b.habits = size_of_sheet(k), h
	for &g in b.goo { g = crumbs }
	b.dead[b.size.n] = 1
	b.goo[b.size.n] = 0
	for &s in b.scent { s.goal = -1 }
}
matter :: proc "contextless" (b: ^Body) -> (n: int) { for g, p in b.goo { n += int(g) + int(b.tube[0][p].thick) + int(b.tube[1][p].thick) }; return }

// ---- Letters ----
@(private)
free_slot :: proc "contextless" (b: ^Body) -> int { for &a, i in b.letters { if is_free(&a) { return i } }; return -1 }
@(private)
is_free :: #force_inline proc "contextless" (a: ^Armoured) -> bool { return a^ == {} }
@(private)
store :: #force_inline proc "contextless" (b: ^Body, i: int, l: ^Letter) { b.letters[i] = put_on(pack(l)) }
send :: proc "contextless" (b: ^Body, from, to: int, name: u16, load: u32) -> bool {
	if b.dead[from] != 0 { return false }
	i := free_slot(b)
	if i < 0 { return false }
	b.memory[name] = {}
	l := Letter{at = i32(from), to = i32(to), from = i32(from), kind = .LETTER, name = name, load = load}
	store(b, i, &l)
	return true
}
@(private)
tell :: proc "contextless" (b: ^Body, r: Report) { if b.n_reports < len(b.reports) { b.reports[b.n_reports] = r; b.n_reports += 1 } }
@(private)
sector_of :: #force_inline proc "contextless" (z: Size, p, to: int) -> u8 { return u8(to & (z.side - 1) >= p & (z.side - 1)) | u8(to >> z.k >= p >> z.k) << 1 }

@(private)
arrive :: proc "contextless" (b: ^Body, l: ^Letter) {
	if l.kind == .VERDICT { // a signpost changes its mind slowly: one word against it makes it doubt, the next one turns it
		p := &b.post[l.at]
		hand, s1 := bare(&p[0])
		known, s2 := bare(&p[1])
		if s1 == .TORN || s2 == .TORN { known = 0 }
		bit := u8(1) << (l.load & 3)
		left := l.load >> 2 & 1 != 0
		if known & bit != 0 && (hand & bit != 0) != left { known &~= bit } else { known |= bit; hand = hand | bit if left else hand &~ bit }
		p^ = {armour_byte(hand), armour_byte(known)}
		return
	}
	warm(b, int(l.at))
	m := &b.memory[l.name]
	if !m.known { m^ = {l.names, l.twin, true, false}; tell(b, {news = .ARRIVED, letter = l^}); return }
	between := l.names - m.names
	tell(b, {news = .AGAIN, letter = l^, between = between})
	if m.done || l.twin == 0 || m.twin == 0 || l.twin == m.twin || between == 0 || !b.habits.posts { return } // the same side of every wound: nothing to learn
	m.done = true
	i := free_slot(b)
	if i < 0 { return }
	v := Letter{at = l.at, to = l.post, from = l.at, kind = .VERDICT, load = u32(l.sector) | u32(m.twin == 2) << 2}
	store(b, i, &v)
	b.verdicts += 1
}
// ---- Scent ----
@(private)
warm :: proc "contextless" (b: ^Body, goal: int) { // somebody came. Who is called twice in a while begins to call; the coldest one makes room
	coldest := &b.scent[0]
	for &s in b.scent { if int(s.goal) == goal { s.heat = min(s.heat + 256, 4096); return }; if s.heat < coldest.heat { coldest = &s } }
	if len(coldest.mark) == 0 || coldest.heat > 0 { return }
	coldest.goal, coldest.heat, coldest.since, coldest.end = i32(goal), 256, -1, 0
	for &m in coldest.mark { m = {way = 4} }
}
@(private)
call_out :: proc "contextless" (b: ^Body) {
	for &s in b.scent {
		if s.goal < 0 { continue }
		if s.heat > 0 { s.heat -= 1 }
		if b.dead[s.goal] != 0 { continue }
		hear :: #force_inline proc "contextless" (s: ^Scent, p: int, m: Mark) { s.mark[p] = m; s.front[s.end] = i32(p); s.end += 1 }
		if s.since < 0 || s.goo_at == s.end && b.now - s.since >= b.habits.call && s.heat > 0 { // the last call has died away
			s.since, s.tube_at, s.goo_at, s.end = b.now, 0, 0, 0
			s.call += 1
			hear(&s, int(s.goal), {0, s.call, 0})
			continue
		}
		pass :: proc "contextless" (b: ^Body, s: ^Scent, p: int, tubes: bool) {
			for w in 0 ..< 4 {
				q := beside(b.size, p, w)
				if q < 0 || b.dead[q] != 0 || s.mark[q].call == s.call && s.mark[q].way < 4 || tubes && tube_of(b, p, w).thick < CLOSED { continue }
				hear(s, q, {u16(min(b.now - s.since, 65535)), s.call, u8((w + 2) & 3)})
			}
		}
		end := s.end
		for ; s.tube_at < end; s.tube_at += 1 { if b.dead[s.front[s.tube_at]] == 0 { pass(b, &s, int(s.front[s.tube_at]), b.habits.wade > 1) } }
		for ; s.goo_at < end && b.now - s.since - int(s.mark[s.front[s.goo_at]].far) >= b.habits.wade; s.goo_at += 1 { if b.dead[s.front[s.goo_at]] == 0 { pass(b, &s, int(s.front[s.goo_at]), false) } }
	}
}
// The way by the scent, -1 when there is none that helps. Within one call every step has to bring the letter nearer, so it cannot go round in circles.
@(private)
sniff :: proc "contextless" (b: ^Body, l: ^Letter) -> int {
	for &s in b.scent {
		if s.goal != l.to { continue }
		m := s.mark[l.at]
		if m.way > 3 || m.call == l.heard && m.far >= l.trail || !open(b.size, b.dead, int(l.at), int(m.way)) { return -1 }
		if m.call != l.heard && i8(m.call - l.heard) < 0 && l.trail != 0 { return -1 } // older than what it knows
		return int(m.way)
	}
	return -1
}

// A wall. Which hand? The signpost knows, or both.
@(private)
choose :: proc "contextless" (b: ^Body, l: ^Letter) -> (next: Next, way: int) {
	z := b.size
	l.weather = b.weather
	if l.twin != 0 && l.at == l.post { return take_hand(z, b.dead, &l.walk, l.twin == 2) } // it had no room for its first step, or came back: its own hand
	s := sector_of(z, int(l.at), int(l.to))
	left, sure := false, false
	if b.habits.posts {
		p := &b.post[l.at]
		hand, s1 := bare(&p[0])
		known, s2 := bare(&p[1])
		sure = s1 != .TORN && s2 != .TORN && known >> s & 1 != 0
		left = sure && hand >> s & 1 != 0
	}
	alone := l.kind != .LETTER || l.twin != 0 || !b.habits.twins || sure && l.name & 15 != 0 // now and then even a sure one is tried again
	for &c in b.scent { alone ||= c.goal == l.to } // a goal that calls will be heard soon
	j := -1 if alone else free_slot(b)
	if j < 0 { return take_hand(z, b.dead, &l.walk, left) }
	l.twin, l.post, l.sector = 1, l.at, s
	other := l^
	other.twin = 2
	next, way = take_hand(z, b.dead, &other.walk, true)
	if next == .STEP {
		if !step_to(b, &other, way) { other.mode = .FREE } // it did not move, so it has not begun to go round
		store(b, j, &other)
		b.split += 1
	}
	return take_hand(z, b.dead, &l.walk, false)
}
@(private)
tube_of :: #force_inline proc "contextless" (b: ^Body, p, way: int) -> ^Tube {
	switch way {
	case RIGHT: return &b.tube[0][p]
	case DOWN: return &b.tube[1][p]
	case LEFT: return &b.tube[0][p - 1]
	}
	return &b.tube[1][p - b.size.side]
}
@(private)
step_to :: proc "contextless" (b: ^Body, l: ^Letter, way: int) -> bool {
	p := int(l.at)
	lane := &b.used[p][way]
	if int(lane^) >= b.habits.lanes { return false }
	lane^ += 1
	t := tube_of(b, p, way)
	t.life = i16(b.habits.life)
	l.rest = 0 if t.thick >= CLOSED else u8(b.habits.wade - 1)
	if way == RIGHT { l.names += b.line[p] }
	if way == LEFT { l.names -= b.line[p - 1] }
	go(b.size, &l.walk, way)
	l.steps += 1
	return true
}
@(private)
letters :: proc "contextless" (b: ^Body) {
	z := b.size
	for &u in b.used { u = {} }
	for &a, i in b.letters {
		if is_free(&a) { continue }
		plain, healed, ok := take_off(&a)
		l := unpack(plain)
		b.healed += healed
		if !b.habits.armour && healed > 0 { ok = false }
		if !ok || int(l.at) >= z.n || int(l.to) >= z.n || l.kind == .NONE { tell(b, {news = .TORN_LETTER}); a = {}; continue }
		if b.dead[l.at] != 0 { if l.kind == .LETTER { tell(b, {news = .FELL_IN, letter = l}) }; a = {}; continue }
		if l.rest > 0 { l.rest -= 1; store(b, i, &l); continue }
		if l.mode != .FREE && l.weather != b.weather { l.mode = .FREE } // the world has changed: look again
		likes := u8(0)
		if b.habits.tubes { for w in 0 ..< 4 { if beside(z, int(l.at), w) >= 0 && tube_of(b, int(l.at), w).thick >= CLOSED { likes |= 1 << uint(w) } } }
		before := l
		if way := sniff(b, &l); way >= 0 && l.at != l.to {
			for &s in b.scent { if s.goal == l.to { l.trail, l.heard = s.mark[l.at].far, s.mark[l.at].call } }
			l.mode = .FREE
			if step_to(b, &l, way) { store(b, i, &l) }
			continue
		}
		next, way := think(z, b.dead, &l.walk, likes)
		if next == .WALL { next, way = choose(b, &l) }
		switch next {
		case .ARRIVED: arrive(b, &l); a = {}
		case .NO_WAY, .WALL: if l.kind == .LETTER { tell(b, {news = .NO_WAY, shut_in = goal_is_shut_in(&l.walk), letter = l}) }; a = {}
		case .STEP: if step_to(b, &l, way) { store(b, i, &l) } else if before.mode == .FREE && l.mode != .FREE { l.mode = .FREE; store(b, i, &l) } else { before.weather = l.weather; store(b, i, &before) }
		}
	}
}

// ---- Wounds ----
// Tears a round hole. What was there is pushed to its rim. The name must not be 0.
tear :: proc "contextless" (b: ^Body, middle, radius: int, name: u8) {
	z := b.size
	x, y := where_(z, middle)
	near :: #force_inline proc "contextless" (z: Size, p, x, y, r: int) -> bool { dx, dy := p & (z.side - 1) - x, p >> z.k - y; return dx * dx + dy * dy <= r * r }
	for p in 0 ..< z.n { if near(z, p, x, y, radius) { b.dead[p] += 1; b.post[p] = {} } }
	pushed := i32(0)
	for p in 0 ..< z.n {
		if b.dead[p] != 0 { pushed += b.goo[p]; b.goo[p] = 0 }
		for w in 0 ..< 2 {
			q := beside(z, p, w)
			t := &b.tube[w][p]
			if q < 0 || t.thick == 0 || b.dead[p] == 0 && b.dead[q] == 0 { continue }
			if b.dead[p] == 0 { b.goo[p] += i32(t.thick) } else if b.dead[q] == 0 { b.goo[q] += i32(t.thick) } else { pushed += i32(t.thick) }
			t^ = {}
		}
	}
	for wide := radius + 1; pushed > 0 && wide < 3 * z.side; wide += 1 {
		for again := true; again && pushed > 0; { again = false; for p in 0 ..< z.n { if pushed > 0 && b.dead[p] == 0 && near(z, p, x, y, wide) { b.goo[p] += 1; pushed -= 1; again = true } } }
	}
	draw_line(b, middle, name)
	b.weather += 1
	if !b.habits.slip { return }
	for &a, i in b.letters { // to the nearest living place
		if is_free(&a) { continue }
		plain, _, ok := take_off(&a)
		l := unpack(plain)
		if !ok || int(l.at) >= z.n || b.dead[l.at] == 0 { continue }
		best := 1 << 30
		x0, y0 := where_(z, int(l.at))
		for y1 in max(0, y0 - radius - 2) ..= min(z.side - 1, y0 + radius + 2) { for x1 in max(0, x0 - radius - 2) ..= min(z.side - 1, x0 + radius + 2) {
			q := y1 << z.k + x1
			d := (x1 - x0) * (x1 - x0) + (y1 - y0) * (y1 - y0)
			if b.dead[q] == 0 && d < best { best = d; l.at = i32(q) }
		} }
		l.mode, l.trail = .FREE, 0
		store(b, i, &l)
	}
}
close :: proc "contextless" (b: ^Body, middle, radius: int, name: u8) {
	x, y := where_(b.size, middle)
	for p in 0 ..< b.size.n { dx, dy := p & (b.size.side - 1) - x, p >> b.size.k - y; if dx * dx + dy * dy <= radius * radius { b.dead[p] -= 1 } }
	draw_line(b, middle, 0 - name)
	b.weather += 1
}
@(private)
draw_line :: proc "contextless" (b: ^Body, middle: int, name: u8) { for p := middle; p >= 0; p -= b.size.side { b.line[p] += name } }

// ---- Goo ----
@(private)
crumbs :: proc "contextless" (b: ^Body) {
	z := b.size
	b.hunger[0], b.hunger[1] = b.hunger[1], b.hunger[0]
	hungry, old := b.hunger[0], b.hunger[1]
	for p in 0 ..< z.n { h := u8(1); for w in 0 ..< 4 { if q := beside(z, p, w); q >= 0 { h = max(h, old[q]) } }; hungry[p] = h - 1 }
	for w in 0 ..< 2 { for p in 0 ..< z.n {
		t := &b.tube[w][p]
		if t.thick == 0 && t.life == 0 { continue }
		q := p + 1 if w == 0 else p + z.side
		if t.life > 0 {
			t.life -= 1
			if t.thick >= CLOSED || b.dead[p] != 0 || b.dead[q] != 0 { continue }
			for e in ([2]int{p, q}) { n := min(i32(CLOSED - t.thick), FEED, b.goo[e]); b.goo[e] -= n; t.thick += i16(n) }
			if t.thick < CLOSED { for e in ([2]int{p, q}) { if b.goo[e] < FEED { hungry[e] = u8(b.habits.hunger) } } }
		} else if t.thick < CLOSED || max(hungry[p], hungry[q]) > 0 {
			n := min(t.thick, FEED)
			t.thick -= n
			b.goo[p] += i32(n >> 1)
			b.goo[q] += i32(n - (n >> 1))
		}
	} }
	// A quarter of all neighbours share alike at every tick. Where hunger is louder on one side, it all goes there.
	w, second := b.now & 1, b.now >> 1 & 1
	for p in 0 ..< z.n {
		if (p & (z.side - 1) if w == 0 else p >> z.k) & 1 != second { continue }
		q := beside(z, p, w)
		if q < 0 || b.dead[p] != 0 || b.dead[q] != 0 { continue }
		all := b.goo[p] + b.goo[q]
		b.goo[p] = 0 if hungry[q] > hungry[p] else all if hungry[p] > hungry[q] else (all + i32(b.now >> 2 & 1)) >> 1
		b.goo[q] = all - b.goo[p]
	}
}
live :: proc "contextless" (b: ^Body) {
	b.n_reports = 0
	call_out(b)
	letters(b)
	if b.habits.tubes { crumbs(b) }
	b.now += 1
}
