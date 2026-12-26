package holotheca_bench

import "base:runtime"
import "core:mem"
import "core:slice"
import crystal "../src/crystal"

Id :: crystal.Id
Triple :: crystal.Triple

// The two obvious ways to hold the same graph in memory. Neither has transactions, rollback, snapshots, reference checks
// or anything on disk, so their figures are what those things are measured against.

// Counts what goes through an allocator, so a baseline's memory can be stated in bytes.
Counting :: struct { backing: mem.Allocator, live: int }

counting :: proc(c: ^Counting) -> mem.Allocator {
	return {data = c, procedure = proc(data: rawptr, mode: mem.Allocator_Mode, size, alignment: int, old: rawptr, old_size: int, loc: runtime.Source_Code_Location) -> ([]u8, mem.Allocator_Error) {
		c := (^Counting)(data)
		out, err := c.backing.procedure(c.backing.data, mode, size, alignment, old, old_size, loc)
		if err == nil {
			#partial switch mode {
			case .Alloc, .Alloc_Non_Zeroed: c.live += size
			case .Free: c.live -= old_size
			case .Resize, .Resize_Non_Zeroed: c.live += size - old_size
			}
		}
		return out, err
	}}
}

// 1. Hash everything: a map for membership, and a map of unsorted lists in each direction.
Hashed :: struct {
	born:    map[Triple]u64,
	out, in_: map[u64][dynamic]Id,
}

pair :: #force_inline proc(a, r: Id) -> u64 { return u64(a) << 32 | u64(r) }

hashed_insert :: proc(h: ^Hashed, t: Triple, born: u64) -> bool {
	if t in h.born { return false }
	h.born[t] = born
	for side in 0 ..< 2 {
		m := side == 0 ? &h.out : &h.in_
		k, v := side == 0 ? pair(t.s, t.r) : pair(t.o, t.r), side == 0 ? t.o : t.s
		if k not_in m^ { m^[k] = make([dynamic]Id, 0, 2) }
		append(&m^[k], v)
	}
	return true
}

hashed_delete :: proc(h: ^Hashed, t: Triple) -> bool {
	if t not_in h.born { return false }
	delete_key(&h.born, t)
	for side in 0 ..< 2 {
		m := side == 0 ? &h.out : &h.in_
		k, v := side == 0 ? pair(t.s, t.r) : pair(t.o, t.r), side == 0 ? t.o : t.s
		list := &m^[k]
		if at, ok := slice.linear_search(list[:], v); ok { unordered_remove(list, at) }
	}
	return true
}

hashed_free :: proc(h: ^Hashed) {
	for _, l in h.out { delete(l) }
	for _, l in h.in_ { delete(l) }
	delete(h.out); delete(h.in_); delete(h.born)
}

// 2. Two sorted arrays and binary search: the smallest honest form, and it cannot be changed without rewriting it.
Packed :: struct {
	key, back:       []u64, // (s, r) and (o, r)
	object, subject: []Id,
	born:            []u64,
}

packed_make :: proc(triples: []Triple) -> (p: Packed) {
	n := len(triples)
	p = {make([]u64, n), make([]u64, n), make([]Id, n), make([]Id, n), make([]u64, n)}
	work := slice.clone(triples)
	defer delete(work)
	slice.sort_by(work, proc(a, b: Triple) -> bool { return a.s != b.s ? a.s < b.s : a.r != b.r ? a.r < b.r : a.o < b.o })
	for t, i in work { p.key[i], p.object[i], p.born[i] = pair(t.s, t.r), t.o, 1 }
	slice.sort_by(work, proc(a, b: Triple) -> bool { return a.o != b.o ? a.o < b.o : a.r != b.r ? a.r < b.r : a.s < b.s })
	for t, i in work { p.back[i], p.subject[i] = pair(t.o, t.r), t.s }
	return
}

packed_free :: proc(p: ^Packed) { delete(p.key); delete(p.back); delete(p.object); delete(p.subject); delete(p.born) }

packed_has :: proc(p: ^Packed, t: Triple) -> bool {
	i := crystal.upper(raw_data(p.key), ([^]u32)(raw_data(p.object)), len(p.key), {pair(t.s, t.r), u32(t.o)}) - 1
	return i >= 0 && p.key[i] == pair(t.s, t.r) && p.object[i] == t.o
}

packed_list :: proc(keys: []u64, values: []Id, k: u64, out: []Id) -> int {
	lo := crystal.upper(raw_data(keys), ([^]u32)(raw_data(values)), len(keys), {k, 0})
	hi := crystal.upper(raw_data(keys), ([^]u32)(raw_data(values)), len(keys), {k, max(u32)})
	copy(out, values[lo:hi])
	return hi - lo
}
