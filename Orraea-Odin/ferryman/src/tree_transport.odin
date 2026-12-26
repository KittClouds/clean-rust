package ferryman

MAX_W      :: 10
MAX_LEAVES :: 1 << MAX_W

// Transport between addresses of `width` bits whose distance is the weight of the tree path between them. The ball of
// all addresses with the same k low bits p sits at 2^k + p; its parent has the same bits but one. Ball 1 is the root.
Tide :: struct {
	width:          int,
	weight:         [2 * MAX_LEAVES]i32, // of the edge from a ball to its parent
	up:             [2 * MAX_LEAVES]i64, // weight of the path from a ball to the root
	delta:          [2 * MAX_LEAVES]i64, // supply minus demand inside a ball
	supply, demand: [MAX_LEAVES]i64,
	work:           i64, // sum of weight * |delta|: the least cost of moving supply onto demand
	epoch:          u64,
}

Side :: enum u8 { SUPPLY, DEMAND }

Move :: struct { from, to: u16, mass: i64 }

// weight has 2 * 2^width entries, of which 0 and 1 are not used.
op_tide_init :: proc(c: ^Chain, t: ^Tide, width: int, weight: []i32, supply, demand: []i64) -> Ferryman_Receipt_64 {
	n := 1 << uint(clamp(width, 0, MAX_W))
	if width < 0 || width > MAX_W || len(weight) != 2 * n || len(supply) != n || len(demand) != n { return refuse(c, .TREE_TIDE, .REFUSED_CAPACITY, n) }
	total, wanted, heavy := i128(0), i128(0), i128(0)
	for x in 0..<n {
		if supply[x] < 0 || demand[x] < 0 { return refuse(c, .TREE_TIDE, .REFUSED_CAPACITY, n) }
		total += i128(supply[x])
		wanted += i128(demand[x])
	}
	for b in weight[2:] {
		if b < 0 { return refuse(c, .TREE_TIDE, .REFUSED_CAPACITY, n) }
		heavy += i128(b)
	}
	if total != wanted { return refuse(c, .TREE_TIDE, .REFUSED_UNBALANCED, n) }
	if total * max(heavy, 1) > i128(max(i64)) { return refuse(c, .TREE_TIDE, .REFUSED_OVERFLOW, n) }
	t.width, t.epoch, t.work = width, 1, 0
	copy(t.weight[:], weight)
	copy(t.supply[:], supply)
	copy(t.demand[:], demand)
	t.up[1] = 0
	for k in 1..=width {
		for p in 0..<1 << uint(k) { t.up[1 << uint(k) + p] = t.up[parent(k, p)] + i64(weight[1 << uint(k) + p]) }
	}
	for x in 0..<n { t.delta[n + x] = supply[x] - demand[x] }
	for k := width; k > 0; k -= 1 {
		half := 1 << uint(k - 1)
		for p in 0..<half { t.delta[half + p] = t.delta[2 * half + p] + t.delta[3 * half + p] }
	}
	for b in 2..<2 * n { t.work += i64(t.weight[b]) * abs(t.delta[b]) }
	return seal(c, {objective_i64 = t.work, state_epoch = 1, n_dim_u16 = u16(n), solver_used = .TREE_TIDE, status = .OK_EXACT}, {evals = 2 * n - 1})
}

@(private)
parent :: #force_inline proc(k, p: int) -> int { return 1 << uint(k - 1) + p & (1 << uint(k - 1) - 1) }

// Moves mass from address x to y on one side and updates the balls that hold only one of the two: at most 2 * width.
op_relocate :: proc(c: ^Chain, t: ^Tide, side: Side, x, y: int, mass: i64) -> Ferryman_Receipt_64 {
	n := 1 << uint(t.width)
	held := &t.supply if side == .SUPPLY else &t.demand
	if t.epoch == 0 || x < 0 || y < 0 || x >= n || y >= n || mass < 0 || mass > held[x] { return refuse(c, .TREE_TIDE, .REFUSED_CAPACITY, n, t.epoch) }
	held[x] -= mass
	held[y] += mass
	d := mass if side == .SUPPLY else -mass
	touched := 0
	for k := t.width; k > 0; k -= 1 {
		mask := 1 << uint(k) - 1
		if x & mask == y & mask { break } // from here up both are in the same ball
		for change, end in ([2]i64{-d, d}) {
			b := 1 << uint(k) + (x if end == 0 else y) & mask
			after := t.delta[b] + change
			t.work += i64(t.weight[b]) * (abs(after) - abs(t.delta[b]))
			t.delta[b] = after
			touched += 1
		}
	}
	t.epoch += 1
	return seal(c, {objective_i64 = t.work, state_epoch = t.epoch, n_dim_u16 = u16(n), solver_used = .TREE_TIDE, status = .OK_EXACT}, {evals = touched, augs = 1})
}

// An optimal plan, from the leaves up: inside each ball everything is matched that can be, and only the rest goes on.
// Linear in the number of leaves, because every move uses up what one leaf has left. `out` needs room for 2 * 2^width.
op_plan :: proc(c: ^Chain, t: ^Tide, out: []Move) -> (moves: []Move, r: Ferryman_Receipt_64) {
	n := 1 << uint(t.width)
	if t.epoch == 0 || len(out) < 2 * n { return nil, refuse(c, .TREE_TIDE, .REFUSED_CAPACITY, n, t.epoch) }
	End :: struct { first, last: u16 }
	rest: [MAX_LEAVES]i64   // what a leaf has left over; negative: what it still needs
	follow: [MAX_LEAVES]u16 // the next leaf in the same list
	list: [MAX_LEAVES]End   // leaves of a ball with something left, all of one sign
	EMPTY :: max(u16)
	used := 0
	total := i64(0)
	for x in 0..<n {
		if stay := min(t.supply[x], t.demand[x]); stay > 0 {
			out[used] = {u16(x), u16(x), stay}
			used += 1
		}
		rest[x] = t.delta[n + x]
		list[x] = {u16(x), u16(x)} if rest[x] != 0 else {EMPTY, EMPTY}
	}
	for k := t.width; k > 0; k -= 1 {
		half := 1 << uint(k - 1)
		for p in 0..<half {
			a, b := list[p], list[half + p]
			for a.first != EMPTY && b.first != EMPTY && (rest[a.first] > 0) != (rest[b.first] > 0) {
				x, y := int(a.first), int(b.first)
				mass := min(abs(rest[x]), abs(rest[y]))
				from, to := x, y
				if rest[x] < 0 { from, to = y, x }
				out[used] = {u16(from), u16(to), mass}
				used += 1
				total += mass * (t.up[n + x] + t.up[n + y] - 2 * t.up[half + p])
				rest[from] -= mass
				rest[to] += mass
				if rest[x] == 0 { a.first = follow[x] if a.first != a.last else EMPTY }
				if rest[y] == 0 { b.first = follow[y] if b.first != b.last else EMPTY }
			}
			if a.first == EMPTY {
				a = b
			} else if b.first != EMPTY {
				follow[a.last] = b.first
				a.last = b.last
			}
			list[p] = a
		}
	}
	return out[:used], seal(c, {objective_i64 = total, state_epoch = t.epoch, n_dim_u16 = u16(n), solver_used = .TREE_TIDE, status = .OK_EXACT}, {evals = 2 * n - 1, augs = used})
}
