package yggdrasil

import "core:math/bits"
import "core:slice"

// SEEK: keys sorted by their reversed bits. Every ball is then one contiguous slice.

bit_rev :: #force_inline proc(a: u64, w: int) -> u64 { return bits.reverse_bits(a) >> uint(64 - w) }

Seek_Entry :: struct {
	rev: u64,
	id:  u32, // position of the key in the caller's array
}

Seek_Index :: struct {
	rev: []u64,
	ids: []u32,
	w:   int,
}

// Refuses a width outside 1..64 and keys that do not fit in it. No keys at all is a valid, empty index.
seek_build :: proc(keys: []u64, w: int, allocator := context.allocator) -> (s: Seek_Index, ok: bool) {
	if w < 1 || w > 64 || len(keys) > int(max(u32)) { return {}, false }
	for x in keys { if !in_width(x, w) { return {}, false } }
	entries := make([]Seek_Entry, len(keys), allocator)
	defer delete(entries, allocator)
	for x, i in keys { entries[i] = {bit_rev(x, w), u32(i)} }
	slice.sort_by(entries, proc(a, b: Seek_Entry) -> bool { return a.rev < b.rev || (a.rev == b.rev && a.id < b.id) })
	s = {make([]u64, len(keys), allocator), make([]u32, len(keys), allocator), w}
	for e, i in entries { s.rev[i], s.ids[i] = e.rev, e.id }
	return s, true
}

seek_destroy :: proc(s: ^Seek_Index, allocator := context.allocator) {
	delete(s.rev, allocator)
	delete(s.ids, allocator)
	s^ = {}
}

// First position whose value is >= v.
bisect_left :: proc(a: []u64, v: u64) -> int {
	base, n := 0, len(a)
	for n > 0 {
		half := (n + 1) >> 1
		base += half if a[base + half - 1] < v else 0
		n -= half
	}
	return base
}

// First position whose value is > v.
bisect_right :: proc(a: []u64, v: u64) -> int {
	base, n := 0, len(a)
	for n > 0 {
		half := (n + 1) >> 1
		base += half if a[base + half - 1] <= v else 0
		n -= half
	}
	return base
}

// The keys that share at least k low bits with q, as [lo, hi). The upper end of the value range is inclusive,
// so it never has to reach 2^64.
ball_slice :: proc(rev: []u64, q: u64, k, w: int) -> (lo, hi: int) {
	if len(rev) == 0 || k <= 0 { return 0, len(rev) }
	kk := min(k, w)
	first := bit_rev(q & low_mask(kk), w)
	return bisect_left(rev, first), bisect_right(rev, first | low_mask(w - kk))
}

// The deepest keys. In reversed order they surround the place where q would go, so two neighbours are enough.
// Every key in [lo, hi) is equally near. The ends of that slice are searched outwards from the neighbour found, in
// doubling steps, because there are usually few ties.
nearest :: proc(rev: []u64, q: u64, w: int) -> (depth, lo, hi: int, ok: bool) {
	if len(rev) == 0 { return 0, 0, 0, false }
	r := bit_rev(q, w)
	at := bisect_left(rev, r)
	depth = -1
	if at < len(rev) { depth = depth_rev(rev[at], r, w) }
	if at > 0 {
		if d := depth_rev(rev[at - 1], r, w); d > depth || at == len(rev) {
			depth = d
			at -= 1
		}
	}
	first := r &~ low_mask(w - depth)
	last := r | low_mask(w - depth)
	lo, hi = at, at + 1 // rev[at] is in the ball
	step := 1
	for lo >= step && rev[lo - step] >= first {
		lo -= step
		step <<= 1
	}
	from := max(lo - step + 1, 0)
	lo = from + bisect_left(rev[from:lo], first)
	step = 1
	for hi + step <= len(rev) && rev[hi + step - 1] <= last {
		hi += step
		step <<= 1
	}
	hi += bisect_right(rev[hi:min(hi + step - 1, len(rev))], last)
	return depth, lo, hi, true
}

@(private)
depth_rev :: #force_inline proc(a, b: u64, w: int) -> int { return w - bit_len(a ~ b) }

// result is lo, aux is hi.
op_ball_slice :: proc(c: ^Ygg_Chain, s: ^Seek_Index, q: u64, k: int) -> Ygg_Receipt_64 {
	if !in_width(q, s.w) || k < 0 { return refuse(c, .SEEK) }
	lo, hi := ball_slice(s.rev, q, k, s.w)
	return exact(c, .SEEK, u64(lo), u64(hi), 2 * bit_len(u64(len(s.rev))))
}

// result is the depth, aux is lo in the low half and the width of the tie slice in the high half.
op_nearest :: proc(c: ^Ygg_Chain, s: ^Seek_Index, q: u64) -> Ygg_Receipt_64 {
	if !in_width(q, s.w) { return refuse(c, .SEEK) }
	depth, lo, hi, ok := nearest(s.rev, q, s.w)
	if !ok { return seal(c, .SEEK, .UNRESOLVED, .UNRESOLVED, 0, 0) } // nothing to be near to
	return exact(c, .SEEK, u64(depth), u64(lo) | u64(hi - lo) << 32, 3 * bit_len(u64(len(s.rev))))
}
