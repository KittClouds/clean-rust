package holotheca_crystal

import "base:intrinsics"
import "base:runtime"

// A sorted set of 96-bit keys in 4 KiB pages. The forward set also keeps one 64-bit value per key.
// Inner pages hold a lower bound for each child, the first child included: a stale first bound could pass the second one
// after a split, and then the binary search would be wrong.

Tree :: struct { page, height: u32 } // height 0 is empty, 1 is a single leaf

Key :: struct { hi: u64, lo: u32 }

Header :: struct { count: u16, level: u8, valued: bool, _: u32 }

VALUED_CAP :: 204
PLAIN_CAP :: 340
INNER_CAP :: 255
MAX_HEIGHT :: 8

Valued_Leaf :: struct { h: Header, hi: [VALUED_CAP]u64, lo: [VALUED_CAP]u32, val: [VALUED_CAP]u64 }
Plain_Leaf :: struct { h: Header, hi: [PLAIN_CAP]u64, lo: [PLAIN_CAP]u32 }
Inner :: struct { h: Header, hi: [INNER_CAP]u64, lo: [INNER_CAP]u32, child: [INNER_CAP]u32 }
#assert(size_of(Valued_Leaf) <= PAGE && size_of(Plain_Leaf) <= PAGE && size_of(Inner) <= PAGE)

// One page seen as arrays, whatever its shape.
Node :: struct {
	h:     ^Header,
	hi:    [^]u64,
	lo:    [^]u32,
	val:   [^]u64, // valued leaves only
	child: [^]u32, // inner pages only
	cap:   int,
}

node :: #force_inline proc "contextless" (p: ^Pool, page: u32) -> Node {
	h := (^Header)(page_ptr(p, page))
	if h.level > 0 { n := (^Inner)(h); return {h, &n.hi[0], &n.lo[0], nil, &n.child[0], INNER_CAP} }
	if h.valued { n := (^Valued_Leaf)(h); return {h, &n.hi[0], &n.lo[0], &n.val[0], nil, VALUED_CAP} }
	n := (^Plain_Leaf)(h)
	return {h, &n.hi[0], &n.lo[0], nil, nil, PLAIN_CAP}
}

// How many keys are at or below k. No branches on the data. (Reading lo only where hi is equal was measured: no better.)
upper :: #force_inline proc "contextless" (hi: [^]u64, lo: [^]u32, count: int, k: Key) -> int {
	at, rest := 0, count
	for rest > 0 {
		half := (rest + 1) >> 1
		i := at + half - 1
		h, l := hi[i], lo[i]
		below := int(h < k.hi) | (int(h == k.hi) & int(l <= k.lo))
		at += half & -below
		rest -= half
	}
	return at
}

tree_get :: proc "contextless" (p: ^Pool, t: Tree, k: Key) -> (val: u64, found: bool) {
	if t.height == 0 { return 0, false }
	page := t.page
	for _ in 1 ..< t.height {
		n := (^Inner)(page_ptr(p, page))
		page = n.child[max(upper(&n.hi[0], &n.lo[0], int(n.h.count), k) - 1, 0)]
	}
	n := node(p, page)
	i := upper(n.hi, n.lo, int(n.h.count), k) - 1
	if i < 0 || n.hi[i] != k.hi || n.lo[i] != k.lo { return 0, false }
	return n.val != nil ? n.val[i] : 0, true
}

// The most pages one insert or delete can ask for: a copy and a split at each level, and a new root.
TREE_PAGES :: 2 * MAX_HEIGHT + 1

@(private)
shift :: #force_inline proc "contextless" (n: Node, to, from, count: int) {
	if count <= 0 { return }
	intrinsics.mem_copy(&n.hi[to], &n.hi[from], count * 8)
	intrinsics.mem_copy(&n.lo[to], &n.lo[from], count * 4)
	if n.val != nil { intrinsics.mem_copy(&n.val[to], &n.val[from], count * 8) }
	if n.child != nil { intrinsics.mem_copy(&n.child[to], &n.child[from], count * 4) }
}

@(private)
move :: #force_inline proc "contextless" (dst: Node, to: int, src: Node, from, count: int) {
	if count <= 0 { return }
	runtime.mem_copy_non_overlapping(&dst.hi[to], &src.hi[from], count * 8)
	runtime.mem_copy_non_overlapping(&dst.lo[to], &src.lo[from], count * 4)
	if src.val != nil { runtime.mem_copy_non_overlapping(&dst.val[to], &src.val[from], count * 8) }
	if src.child != nil { runtime.mem_copy_non_overlapping(&dst.child[to], &src.child[from], count * 4) }
}

@(private)
put :: #force_inline proc "contextless" (n: Node, at: int, k: Key, val: u64, child: u32) {
	shift(n, at + 1, at, int(n.h.count) - at)
	n.hi[at], n.lo[at] = k.hi, k.lo
	if n.val != nil { n.val[at] = val }
	if n.child != nil { n.child[at] = child }
	n.h.count += 1
}

@(private)
node_new :: proc(p: ^Pool, level: u8, valued: bool) -> (u32, Node) {
	page := page_new(p)
	(^Header)(page_ptr(p, page))^ = {level = level, valued = valued}
	return page, node(p, page)
}

Step :: struct { page: u32, at: int }

// Goes down to the leaf for k, making every page on the way writable, and lowers the first bounds that k is below.
@(private)
descend :: proc(p: ^Pool, t: ^Tree, k: Key, until: u64, path: ^[MAX_HEIGHT]Step) {
	t.page = page_writable(p, t.page, until)
	page := t.page
	for d in 0 ..< int(t.height) - 1 {
		n := (^Inner)(page_ptr(p, page))
		at := max(upper(&n.hi[0], &n.lo[0], int(n.h.count), k) - 1, 0)
		if at == 0 && (k.hi < n.hi[0] || (k.hi == n.hi[0] && k.lo < n.lo[0])) { n.hi[0], n.lo[0] = k.hi, k.lo }
		path[d] = {page, at}
		page = page_writable(p, n.child[at], until)
		n.child[at] = page
	}
	path[t.height - 1] = {page, 0}
}

// k must not be there yet, and pool_can(TREE_PAGES) must have been asked.
tree_insert :: proc(p: ^Pool, t: ^Tree, k: Key, val: u64, valued: bool, until: u64) {
	if t.height == 0 {
		page, n := node_new(p, 0, valued)
		put(n, 0, k, val, 0)
		t^ = {page, 1}
		return
	}
	path: [MAX_HEIGHT]Step
	descend(p, t, k, until, &path)
	key, value, child := k, val, u32(0)
	for d := int(t.height) - 1; ; d -= 1 {
		n := node(p, path[d].page)
		count := int(n.h.count)
		at := upper(n.hi, n.lo, count, key)
		if n.child != nil { at = path[d].at + 1 } // right after the child that split
		if count < n.cap { put(n, at, key, value, child); return }
		// Full. Keys that arrive in rising order leave full pages behind; anything else splits in the middle.
		page, right := node_new(p, n.h.level, n.h.valued)
		keep := at == count ? count : count >> 1
		move(right, 0, n, keep, count - keep)
		right.h.count, n.h.count = u16(count - keep), u16(keep)
		if at > keep || (at == keep && keep == count) { put(right, at - keep, key, value, child) } else { put(n, at, key, value, child) }
		key, value, child = {right.hi[0], right.lo[0]}, 0, page
		if d == 0 {
			top, root := node_new(p, n.h.level + 1, false)
			left := path[0].page
			put(root, 0, {n.hi[0], n.lo[0]}, 0, left)
			put(root, 1, key, 0, child)
			t^ = {top, t.height + 1}
			return
		}
	}
}

// k must be there. Small pages join a neighbour when the two fit in three quarters of a page.
tree_delete :: proc(p: ^Pool, t: ^Tree, k: Key, until: u64) {
	path: [MAX_HEIGHT]Step
	descend(p, t, k, until, &path)
	d := int(t.height) - 1
	leaf := node(p, path[d].page)
	at := upper(leaf.hi, leaf.lo, int(leaf.h.count), k) - 1
	for {
		n := node(p, path[d].page)
		shift(n, at, at + 1, int(n.h.count) - at - 1)
		n.h.count -= 1
		count := int(n.h.count)
		if d == 0 { break }
		up := node(p, path[d - 1].page)
		at = path[d - 1].at
		if count == 0 {
			page_drop(p, path[d].page, until)
		} else {
			if count >= n.cap >> 2 { return }
			limit := n.cap - (n.cap >> 2)
			if at + 1 < int(up.h.count) && count + int(node(p, up.child[at + 1]).h.count) <= limit {
				next := node(p, up.child[at + 1]) // read only: it may be shared
				move(n, count, next, 0, int(next.h.count))
				n.h.count += next.h.count
				page_drop(p, up.child[at + 1], until)
				at += 1
			} else if at > 0 && count + int(node(p, up.child[at - 1]).h.count) <= limit {
				up.child[at - 1] = page_writable(p, up.child[at - 1], until)
				before := node(p, up.child[at - 1])
				held := int(before.h.count)
				move(before, held, n, 0, count)
				before.h.count += u16(count)
				page_drop(p, path[d].page, until)
			} else {
				return
			}
		}
		d -= 1
	}
	for t.height > 0 { // the root has no neighbour; it shrinks from the top
		n := node(p, t.page)
		if n.h.count == 0 {
			page_drop(p, t.page, until)
			t^ = {}
		} else if n.child != nil && n.h.count == 1 {
			only := n.child[0]
			page_drop(p, t.page, until)
			t^ = {only, t.height - 1}
		} else {
			return
		}
	}
}

// Reads a tree in order, one run of a leaf at a time.
Cursor :: struct {
	pool:  ^Pool,
	depth: int,
	path:  [MAX_HEIGHT]Step,
}

cursor_at :: proc "contextless" (p: ^Pool, t: Tree, k: Key) -> (c: Cursor) {
	c.pool, c.depth = p, int(t.height)
	page := t.page
	for d in 0 ..< c.depth {
		n := node(p, page)
		at := upper(n.hi, n.lo, int(n.h.count), k)
		if n.child != nil {
			at = max(at - 1, 0)
			page = n.child[at]
			c.path[d] = {(d == 0 ? t.page : c.path[d].page), at}
			c.path[d + 1].page = page
		} else {
			if at > 0 && n.hi[at - 1] == k.hi && n.lo[at - 1] == k.lo { at -= 1 }
			c.path[d] = {page, at}
		}
	}
	return
}

// The rest of the current leaf. ok is false at the end of the tree.
cursor_run :: proc "contextless" (c: ^Cursor) -> (n: Node, from, to: int, ok: bool) {
	if c.depth == 0 { return }
	d := c.depth - 1
	for {
		n = node(c.pool, c.path[d].page)
		from, to = c.path[d].at, int(n.h.count)
		if from < to { c.path[d].at = to; return n, from, to, true }
		u := d - 1
		for ; u >= 0; u -= 1 {
			c.path[u].at += 1
			if c.path[u].at < int(node(c.pool, c.path[u].page).h.count) { break }
		}
		if u < 0 { return {}, 0, 0, false }
		for ; u < d; u += 1 { c.path[u + 1] = {node(c.pool, c.path[u].page).child[c.path[u].at], 0} }
	}
}

// Builds a tree from keys in rising order, bottom up. `next` returns false at the end. Leaves are left one eighth empty.
Tree_Builder :: struct {
	pool:   ^Pool,
	valued: bool,
	height: int,
	open:   [MAX_HEIGHT]u32, // the page being filled at each level
}

// Asks for its own pages; false means no room.
builder_add :: proc(b: ^Tree_Builder, k: Key, val: u64) -> bool {
	if b.height == 0 {
		if !pool_can(b.pool, TREE_PAGES) { return false }
		b.open[0], _ = node_new(b.pool, 0, b.valued)
		b.height = 1
	}
	n := node(b.pool, b.open[0])
	if int(n.h.count) < n.cap - (n.cap >> 3) { put(n, int(n.h.count), k, val, 0); return true }
	if !pool_can(b.pool, TREE_PAGES) { return false }
	page, fresh := node_new(b.pool, 0, b.valued)
	put(fresh, 0, k, val, 0)
	for level := 1; ; level += 1 {
		done := b.open[level - 1]
		b.open[level - 1] = page
		if level == b.height {
			first := node(b.pool, done)
			b.open[level], fresh = node_new(b.pool, u8(level), false)
			put(fresh, 0, {first.hi[0], first.lo[0]}, 0, done)
			put(fresh, 1, k, 0, page)
			b.height += 1
			return true
		}
		up := node(b.pool, b.open[level])
		if int(up.h.count) < up.cap { put(up, int(up.h.count), k, 0, page); return true }
		inner: Node
		child := page
		page, inner = node_new(b.pool, u8(level), false)
		put(inner, 0, k, 0, child)
	}
}

builder_done :: proc(b: ^Tree_Builder) -> Tree { return b.height == 0 ? {} : {b.open[b.height - 1], u32(b.height)} }
