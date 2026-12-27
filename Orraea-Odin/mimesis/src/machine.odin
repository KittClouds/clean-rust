package mimesis

// Small tiles with any memory, learned as a table of states (Angluin's idea, with the discrimination tree of Kearns and
// Vazirani and the shortcut of Rivest and Schapire). A state is a past; two pasts are one state until some future tells them
// apart. Futures stand at the inner nodes of a tree, states at its leaves.

MAX_FUTURES :: MAX_STATES
MAX_WALK :: 64
MAX_FUTURE :: 128 // letters of one future
MAX_NODES :: 2 * MAX_STATES + 1
MAX_PATH :: MAX_STATES + MAX_WALK + MAX_FUTURE

Node :: struct {
	state:  int, // of a leaf, or -1
	future: int, // of an inner node
	child:  int, // first child, or -1
	beside: int, // next child of the same parent, or -1
	parent: int, // or -1
	said:   u64, // what the parent's future brings out here
}

Scholar :: struct {
	letters, states, futures, nodes: int,
	limit:  int, // pokes on the box at which it gives up
	tested: int, // pokes that only checked the table
	full:   bool, // out of states, futures or pokes: the table is a guess from here on
	before: [MAX_STATES]u16, // a state is reached from the one before by its letter
	letter: [MAX_STATES]u8,
	leaf:   [MAX_STATES]int,
	word:   [MAX_FUTURES][MAX_FUTURE]u8,
	size:   [MAX_FUTURES]int,
	tree:   [MAX_NODES]Node,
	next:   [MAX_CELLS]u16,
	say:    [MAX_CELLS]u64,
}

// Wakes the tile and leads it to a state.
@(private)
lead_to :: proc "contextless" (s: ^Scholar, b: ^Box, state: int) {
	path: [MAX_STATES]u8
	n := path_to(s, state, path[:])
	wake(b)
	for a in path[:n] {poke(b, u64(a))}
}

// The state of the past "state, then letter", asked from `node` downwards. Makes a new state if none fits.
@(private)
sift :: proc "contextless" (s: ^Scholar, b: ^Box, state, letter, node: int) -> int {
	at := node
	for s.tree[at].state < 0 {
		f := s.tree[at].future
		lead_to(s, b, state)
		poke(b, u64(letter))
		said := u64(0)
		for a in s.word[f][:s.size[f]] {said = poke(b, u64(a))}
		child := s.tree[at].child
		for child >= 0 && s.tree[child].said != said {child = s.tree[child].beside}
		if child < 0 {
			if new_state(s, state, letter, at, said) {return s.states - 1}
			child = s.tree[at].child
		}
		at = child
	}
	return s.tree[at].state
}

@(private)
new_node :: proc "contextless" (s: ^Scholar, parent: int, said: u64) -> int {
	i := s.nodes
	s.nodes += 1
	s.tree[i] = {state = -1, future = -1, child = -1, beside = -1, parent = parent, said = said}
	if parent >= 0 {
		s.tree[i].beside = s.tree[parent].child
		s.tree[parent].child = i
	}
	return i
}

@(private)
new_state :: proc "contextless" (s: ^Scholar, state, letter, parent: int, said: u64) -> bool {
	if s.states == MAX_STATES || (s.states + 1) * s.letters > MAX_CELLS || s.nodes + 2 > MAX_NODES {
		s.full = true
		return false
	}
	q := s.states
	s.states += 1
	s.before[q], s.letter[q] = u16(state), u8(letter)
	s.leaf[q] = new_node(s, parent, said)
	s.tree[s.leaf[q]].state = q
	return true
}

@(private)
fill :: proc "contextless" (s: ^Scholar, b: ^Box, filled: ^int) {
	for filled^ < s.states {
		q := filled^
		filled^ += 1
		for a in 0 ..< s.letters {
			lead_to(s, b, q)
			s.say[q * s.letters + a] = poke(b, u64(a))
			s.next[q * s.letters + a] = u16(sift(s, b, q, a, 0))
			if b.pokes > s.limit {s.full = true}
		}
	}
}

// Reads a walk on which the table was wrong at the last letter. The first `known` letters are the past by which their state
// is known. False if nothing can be learned from it.
@(private)
learn_from :: proc "contextless" (s: ^Scholar, b: ^Box, walk: []u8, known: int, truth: u64, filled: ^int) -> bool {
	state_after :: proc "contextless" (s: ^Scholar, walk: []u8) -> (q: int) {
		for a in walk {q = int(s.next[q * s.letters + int(a)])}
		return
	}
	// The tile, led to the table's state after i letters and then walked on: right at i = known, wrong at the last.
	lo, hi := known, len(walk) - 1
	for hi - lo > 1 {
		mid := (lo + hi) >> 1
		lead_to(s, b, state_after(s, walk[:mid]))
		said := u64(0)
		for a in walk[mid:] {said = poke(b, u64(a))}
		if said == truth {lo = mid} else {hi = mid}
	}
	if hi <= lo || len(walk) - lo - 1 > MAX_FUTURE || s.futures == MAX_FUTURES || s.nodes + 3 > MAX_NODES || s.full {return false}
	from, a := state_after(s, walk[:lo]), int(walk[lo])
	old := int(s.next[from * s.letters + a])
	f := s.futures
	copy(s.word[f][:], walk[lo + 1:])
	s.size[f] = len(walk) - lo - 1
	// The leaf of the old state becomes a question.
	at := s.leaf[old]
	lead_to(s, b, old)
	old_said := u64(0)
	for c in s.word[f][:s.size[f]] {old_said = poke(b, u64(c))}
	lead_to(s, b, from)
	poke(b, u64(a))
	new_said := u64(0)
	for c in s.word[f][:s.size[f]] {new_said = poke(b, u64(c))}
	if old_said == new_said {return false} // the tile contradicts itself
	s.futures += 1
	s.tree[at].state, s.tree[at].future = -1, f
	s.leaf[old] = new_node(s, at, old_said)
	s.tree[s.leaf[old]].state = old
	if !new_state(s, from, a, at, new_said) {return false}
	// Whatever led to the old state is asked again.
	for q in 0 ..< filled^ {
		for c in 0 ..< s.letters {
			if int(s.next[q * s.letters + c]) == old {s.next[q * s.letters + c] = u16(sift(s, b, q, c, at))}
		}
	}
	fill(s, b, filled)
	return true
}

// The table of the tile, as good as the pokes allow. True if it passed the last check: a tile with at most one state more than
// the table is the table.
learn_machine :: proc "contextless" (m: ^Mind, b: ^Box, out: ^Mask) -> bool {
	s := &m.scholar
	s.letters, s.states, s.futures, s.nodes, s.full = 1 << uint(b.ins), 0, 0, 0, false
	s.limit, s.tested = b.pokes + m.most_pokes, 0
	s.leaf[0] = new_node(s, -1, 0)
	s.tree[s.leaf[0]].state = 0
	s.states, s.before[0], s.letter[0] = 1, 0, 0
	filled := 0
	fill(s, b, &filled)
	WALKS :: 512
	right := 0
	for right < WALKS && !s.full {
		walk: [MAX_PATH]u8
		known := 0
		if below(&m.dice, 2) == 0 {known = path_to(s, below(&m.dice, s.states), walk[:])} // half of them start deep inside
		n := known + 1 + below(&m.dice, MAX_WALK)
		held := below(&m.dice, 4) == 0 // some stay on two letters, which deep counters need
		pair := [2]u8{u8(below(&m.dice, s.letters)), u8(below(&m.dice, s.letters))}
		for &a in walk[known:n] {a = pair[below(&m.dice, 2)] if held else u8(below(&m.dice, s.letters))}
		if check_walk(s, b, walk[:n], known, &filled) {right += 1} else {right = 0}
	}
	out.checked = !s.full && one_state_more(s, b, &filled)
	number(s, out)
	return out.checked
}

// Walks the tile beside the table. False if it had something to teach.
@(private)
check_walk :: proc "contextless" (s: ^Scholar, b: ^Box, walk: []u8, known: int, filled: ^int) -> bool {
	wake(b)
	q := 0
	s.tested += len(walk)
	for a, i in walk {
		said := poke(b, u64(a))
		if said != s.say[q * s.letters + int(a)] {
			s.tested -= len(walk) - i - 1
			if !learn_from(s, b, walk[:i + 1], known, said, filled) {s.full = true}
			return false
		}
		q = int(s.next[q * s.letters + int(a)])
	}
	return true
}

// The letters that lead to a state.
@(private)
path_to :: proc "contextless" (s: ^Scholar, state: int, path: []u8) -> (n: int) {
	for q := state; q != 0; q = int(s.before[q]) {
		path[n] = s.letter[q]
		n += 1
	}
	for i in 0 ..< n >> 1 {path[i], path[n - 1 - i] = path[n - 1 - i], path[i]}
	return
}

// Every state, two letters further, and there every future that tells the state from the others. Goes round until one whole
// round has found nothing. False if the pokes do not suffice.
@(private)
one_state_more :: proc "contextless" (s: ^Scholar, b: ^Box, filled: ^int) -> bool {
	for changed := true; changed; {
		changed = false
		for q := 0; q < s.states; q += 1 {
			path: [MAX_PATH]u8
			n := path_to(s, q, path[:])
			for a in 0 ..< s.letters {
				for c := 0; c < s.letters; {
					path[n], path[n + 1] = u8(a), u8(c)
					end := int(s.next[int(s.next[q * s.letters + a]) * s.letters + c])
					right := true
					for node := s.tree[s.leaf[end]].parent; right; node = s.tree[node].parent {
						size := n + 2
						if node >= 0 {
							f := s.tree[node].future
							copy(path[size:], s.word[f][:s.size[f]])
							size += s.size[f]
						}
						right = check_walk(s, b, path[:size], n, filled)
						if node < 0 {break}
					}
					if s.full || b.pokes > s.limit {return false}
					if right {c += 1} else {changed = true} // the same letters again, with what was learned
				}
			}
		}
	}
	return true
}

// The table in the order in which the states are first reached.
@(private)
number :: proc "contextless" (s: ^Scholar, out: ^Mask) {
	name: [MAX_STATES]u16
	line: [MAX_STATES]u16
	seen: [MAX_STATES]bool
	n := 1
	seen[0] = true
	for i := 0; i < n; i += 1 {
		q := int(line[i])
		for a in 0 ..< s.letters {
			to := s.next[q * s.letters + a]
			if !seen[to] {
				seen[to], name[to], line[n] = true, u16(n), to
				n += 1
			}
		}
	}
	out.kind, out.states, out.letters = .MACHINE, n, s.letters
	for i in 0 ..< n {
		q := int(line[i])
		for a in 0 ..< s.letters {
			out.next[i * s.letters + a] = name[s.next[q * s.letters + a]]
			out.say[i * s.letters + a] = s.say[q * s.letters + a]
		}
	}
}
