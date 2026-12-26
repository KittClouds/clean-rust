package symphonia

// Ω06 TEMPOLOGOS: temporal algebra over ticks 0, 1, 2, ... An atom fires when t mod period == offset.
// Compiling folds AND of atoms by the generalised Chinese remainder rule, so a coincidence becomes one
// countdown. What cannot be folded within capacity stays as a small program of countdowns.

TL_MAX_PERIOD :: u64(1) << 40
TL_NODES      :: 32
TL_UNION      :: 8

Atom :: struct { period, offset: u64 }

atom_make :: proc "contextless" (period, offset: u64) -> (a: Atom, s: Status) {
	if period == 0 || period > TL_MAX_PERIOD { return a, .REFUSED_CAPACITY }
	_, r := soft_divmod(offset, period)
	return Atom{period, r}, .OK
}

// Common firing times of two atoms. INCOMPATIBLE means provably never; CAPACITY means the joint period is too long.
atom_and :: proc "contextless" (x, y: Atom) -> (r: Atom, s: Status) {
	a, b := x, y
	if a.period < b.period { a, b = b, a }
	g := gcd(a.period, b.period)
	hi, lo := max(a.offset, b.offset), min(a.offset, b.offset)
	if _, rem := soft_divmod(hi - lo, g); rem != 0 { return r, .REFUSED_INCOMPATIBLE }
	bg, _ := soft_divmod(b.period, g)
	period, ok := mul_checked(a.period, bg, TL_MAX_PERIOD)
	if !ok { return r, .REFUSED_CAPACITY }
	// want k with a.offset + k * a.period == b.offset (mod b.period); solve modulo bg
	ag, _ := soft_divmod(a.period, g)
	_, step := soft_divmod(ag, bg)
	_, ao := soft_divmod(a.offset, b.period)
	need := b.offset - ao if b.offset >= ao else b.period - ao + b.offset
	need, _ = soft_divmod(need, g)
	k := mul_mod(need, inverse_mod(step, bg), bg) if bg > 1 else 0
	return Atom{period, a.offset + k * a.period}, .OK // below 2^40 by the period check
}

// Extended Euclid with soft division; a and m coprime.
@(private)
inverse_mod :: proc "contextless" (a, m: u64) -> u64 {
	r0, r1 := m, a
	t0, t1 := u64(0), u64(1)
	for r1 > 1 {
		q, r := soft_divmod(r0, r1)
		x := mul_mod(q, t1, m)
		t0, t1 = t1, t0 - x if t0 >= x else m - x + t0
		r0, r1 = r1, r
	}
	return t1
}

// Moves every firing later by k ticks. Firings start again at t = offset; the pattern is periodic from tick 0.
atom_shift :: proc "contextless" (a: Atom, k: u64) -> Atom {
	_, r := soft_divmod(k, a.period)
	o := a.offset + r
	return Atom{a.period, o - a.period if o >= a.period else o}
}

// inner counts the firings of outer: fires at outer's n-th tick when n mod inner.period == inner.offset.
atom_compose :: proc "contextless" (inner, outer: Atom) -> (r: Atom, s: Status) {
	p, ok := mul_checked(inner.period, outer.period, TL_MAX_PERIOD)
	if !ok { return r, .REFUSED_CAPACITY }
	return Atom{p, outer.offset + outer.period * inner.offset}, .OK
}

Op :: enum u8 { ATOM, NEVER, AND, OR, NOT, GATE, LOCK, WINDOW, SEQUENCE }

// ATOM: x = period, y = offset. WINDOW: x = period, y = start, z = width; on for width ticks each period.
// GATE a by b: a, but only while b is on. LOCK a with b: AND that refuses to compile when they never meet.
// SEQUENCE a then b: b, but only if a fired strictly earlier and since the last accepted b.
Tl_Node :: struct { x, y, z: u64, a, b: u8, op: Op, pad: [5]u8 }

Tl_Expr :: struct { node: [TL_NODES]Tl_Node, count: u32, pad: u32 }

tl_add :: proc "contextless" (e: ^Tl_Expr, op: Op, a: int = 0, b: int = 0, x: u64 = 0, y: u64 = 0, z: u64 = 0) -> (id: int, s: Status) {
	id = int(e.count)
	if id >= TL_NODES { return 0, .REFUSED_CAPACITY }
	n := Tl_Node{x = x, y = y, z = z, a = u8(a), b = u8(b), op = op}
	switch op {
	case .ATOM, .WINDOW:
		at := atom_make(x, y) or_return
		n.y = at.offset
		if op == .WINDOW && (z == 0 || z > x) { return 0, .REFUSED_INPUT }
	case .NEVER:
	case .NOT: if a >= id || a < 0 { return 0, .REFUSED_INPUT }
	case .AND, .OR, .GATE, .LOCK, .SEQUENCE: if a >= id || b >= id || a < 0 || b < 0 { return 0, .REFUSED_INPUT }
	}
	e.node[id] = n
	e.count += 1
	return id, .OK
}

tl_shift :: proc "contextless" (e: ^Tl_Expr, a: int, k: u64) -> (id: int, s: Status) {
	// shifting distributes over every stateless operator, so it is pushed down to the leaves
	if a < 0 || a >= int(e.count) { return 0, .REFUSED_INPUT }
	n := e.node[a]
	#partial switch n.op {
	case .ATOM, .WINDOW:
		v := atom_shift(Atom{n.x, n.y}, k)
		return tl_add(e, n.op, x = n.x, y = v.offset, z = n.z)
	case .NEVER: return a, .OK
	case .SEQUENCE: return 0, .REFUSED_UNSAFE // it has memory; shift its parts before building it
	case .NOT:
		x := tl_shift(e, int(n.a), k) or_return
		return tl_add(e, .NOT, x)
	}
	x := tl_shift(e, int(n.a), k) or_return
	y := tl_shift(e, int(n.b), k) or_return
	return tl_add(e, n.op, x, y)
}

// A folded value: a union of atoms, or not foldable.
@(private)
Fold :: struct { atom: [TL_UNION]Atom, count: u8, ok: bool }

Tl_Receipt :: struct { folded, incompatible, over_capacity: u32 }

@(private)
fold_add :: proc "contextless" (f: ^Fold, a: Atom) {
	for x in f.atom[:f.count] {
		// a is inside x when x's period divides a's and the offsets agree
		if x.period <= a.period {
			_, r := soft_divmod(a.period, x.period)
			_, o := soft_divmod(a.offset, x.period)
			if r == 0 && o == x.offset { return }
		}
	}
	if int(f.count) == TL_UNION { f.ok = false; return }
	f.atom[f.count] = a
	f.count += 1
}

// Program: leaves are countdowns, the rest is boolean glue in topological order.
Tl_Leaf :: struct { down, period, width, on_left: u64 }

Tl_Prog :: struct {
	leaf:   [TL_NODES]Tl_Leaf,
	code:   [TL_NODES]Tl_Node, // ATOM/WINDOW: x = leaf index
	memory: u32,               // SEQUENCE bits, by code index
	leaves, codes: u16,
	union_only: b8,            // every code line is a leaf and the answer is their OR
	pad:    [7]u8,
	t:      u64,
}

@(private)
prog_leaf :: proc "contextless" (p: ^Tl_Prog, period, offset, width: u64) -> (line: int, ok: bool) {
	if p.leaves >= TL_NODES || p.codes >= TL_NODES { return 0, false }
	l := Tl_Leaf{down = offset, period = period, width = width}
	// a window that wraps past the end of its period is already open at tick 0
	if offset + width > period { l.on_left = offset + width - period }
	p.leaf[p.leaves] = l
	p.code[p.codes] = Tl_Node{op = .ATOM, x = u64(p.leaves)}
	p.leaves += 1
	p.codes += 1
	return int(p.codes) - 1, true
}

@(private)
prog_op :: proc "contextless" (p: ^Tl_Prog, op: Op, a, b: int) -> (line: int, ok: bool) {
	if p.codes >= TL_NODES { return 0, false }
	p.code[p.codes] = Tl_Node{op = op, a = u8(a), b = u8(b)}
	p.codes += 1
	return int(p.codes) - 1, true
}

// Compiles node `root`. NEVER results compile to an empty program with a receipt; LOCK refuses instead.
tl_compile :: proc "contextless" (e: ^Tl_Expr, root: int, p: ^Tl_Prog) -> (rec: Tl_Receipt, s: Status) {
	p^ = {}
	if root < 0 || root >= int(e.count) { return rec, .REFUSED_INPUT }
	fold: [TL_NODES]Fold
	line: [TL_NODES]i32
	need: u32 = 1 << uint(root)
	for i := root; i >= 0; i -= 1 {
		if (need >> uint(i)) & 1 == 0 { continue }
		n := e.node[i]
		#partial switch n.op {
		case .AND, .OR, .GATE, .LOCK, .SEQUENCE: need |= 1 << n.a; need |= 1 << n.b
		case .NOT: need |= 1 << n.a
		}
	}
	for i in 0..=root {
		if (need >> uint(i)) & 1 == 0 { continue }
		n, f := e.node[i], &fold[i]
		#partial switch n.op {
		case .NEVER: f.ok = true
		case .ATOM: f.ok = true; fold_add(f, Atom{n.x, n.y})
		case .OR:
			if fold[n.a].ok && fold[n.b].ok {
				f.ok = true
				for k in 0..<2 { src := &fold[n.a if k == 0 else n.b]; for a in src.atom[:src.count] { fold_add(f, a) } }
			}
		case .AND, .GATE, .LOCK:
			if !fold[n.a].ok || !fold[n.b].ok { break }
			f.ok = true
			met := false
			for a in fold[n.a].atom[:fold[n.a].count] { for b in fold[n.b].atom[:fold[n.b].count] {
				c, st := atom_and(a, b)
				#partial switch st {
				case .OK: fold_add(f, c); rec.folded += 1; met = true
				case .REFUSED_INCOMPATIBLE: rec.incompatible += 1
				case: rec.over_capacity += 1; f.ok = false; met = true
				}
			}}
			if n.op == .LOCK && !met { return rec, .REFUSED_INCOMPATIBLE }
		}
	}
	// second pass: only unfolded nodes on the live path emit glue; folded ones emit their atoms once
	emit: u32 = 1 << uint(root)
	for i := root; i >= 0; i -= 1 {
		if (emit >> uint(i)) & 1 == 0 || fold[i].ok { continue }
		n := e.node[i]
		#partial switch n.op {
		case .AND, .OR, .GATE, .LOCK, .SEQUENCE: emit |= 1 << n.a; emit |= 1 << n.b
		case .NOT: emit |= 1 << n.a
		}
	}
	p.union_only = b8(fold[root].ok)
	for i in 0..=root {
		if (emit >> uint(i)) & 1 == 0 { continue }
		n, ok := e.node[i], true
		at := -1
		if fold[i].ok {
			for a in fold[i].atom[:fold[i].count] {
				l: int
				l, ok = prog_leaf(p, a.period, a.offset, 1)
				if ok && at >= 0 && !p.union_only { at, ok = prog_op(p, .OR, at, l) } else { at = l }
				if !ok { break }
			}
			if fold[i].count == 0 && !p.union_only { at, ok = prog_op(p, .NEVER, 0, 0) }
		} else if n.op == .WINDOW { at, ok = prog_leaf(p, n.x, n.y, n.z) } else {
			at, ok = prog_op(p, n.op, int(line[n.a]), int(line[n.b]))
		}
		if !ok { return rec, .REFUSED_CAPACITY }
		line[i] = i32(at)
	}
	return rec, .OK
}

@(private)
leaf_tick :: #force_inline proc "contextless" (l: ^Tl_Leaf) -> bool {
	if l.down == 0 { l.down = l.period; l.on_left = l.width }
	l.down -= 1
	if l.on_left == 0 { return false }
	l.on_left -= 1
	return true
}

// One tick; true when the obligation fires now.
tl_tick :: proc "contextless" (p: ^Tl_Prog) -> bool {
	p.t += 1
	if p.leaves == 1 && p.union_only {
		// one folded obligation is one countdown
		l := &p.leaf[0]
		if l.down != 0 { l.down -= 1; return false }
		l.down = l.period - 1
		return true
	}
	if p.union_only {
		hit := false
		for &l in p.leaf[:p.leaves] { if leaf_tick(&l) { hit = true } }
		return hit
	}
	v: u32 = 0
	for n, i in p.code[:p.codes] {
		a, b, r := (v >> n.a) & 1, (v >> n.b) & 1, u32(0)
		switch n.op {
		case .ATOM, .WINDOW: r = 1 if leaf_tick(&p.leaf[n.x]) else 0
		case .NEVER:
		case .AND, .GATE, .LOCK: r = a & b
		case .OR: r = a | b
		case .NOT: r = a ~ 1
		case .SEQUENCE:
			armed := (p.memory >> uint(i)) & 1
			r = armed & b
			if r != 0 { p.memory &= ~(1 << uint(i)) }
			if a != 0 { p.memory |= 1 << uint(i) }
		}
		v |= r << uint(i)
	}
	return (v >> uint(p.codes - 1)) & 1 != 0
}

// Unions of atoms can jump straight to the next firing. Returns the ticks skipped before it (0 = fires on the
// very next tick) and leaves the program just past that firing. budget bounds the jump.
tl_next :: proc "contextless" (p: ^Tl_Prog, budget: u64) -> (skipped: u64, s: Status) {
	if !p.union_only { return 0, .REFUSED_UNSAFE }
	if p.leaves == 0 { return 0, .REFUSED_INCOMPATIBLE }
	least := max(u64)
	for l in p.leaf[:p.leaves] { least = min(least, l.down) }
	if least >= budget { return 0, .REFUSED_BUDGET }
	for &l in p.leaf[:p.leaves] { l.down = l.down - least - 1 if l.down > least else l.period - 1 }
	p.t += least + 1
	return least, .OK
}
