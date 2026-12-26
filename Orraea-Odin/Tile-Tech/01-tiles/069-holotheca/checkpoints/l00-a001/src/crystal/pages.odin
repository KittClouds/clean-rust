package holotheca_crystal

import "base:runtime"
import "core:mem/virtual"

// Memory comes from address ranges that are reserved once and then backed by real memory a step at a time. Nothing moves
// when it grows, and running out is a status, never a crash.

Region :: struct {
	base:                 [^]u8,
	reserved, committed:  u64,
}

STEP :: u64(1) << 18

region_open :: proc(r: ^Region, bytes: u64) -> bool {
	size := (bytes + STEP - 1) &~ (STEP - 1)
	data, err := virtual.reserve(uint(size))
	if err != .None { return false }
	r^ = {base = raw_data(data), reserved = size}
	return true
}

region_close :: proc(r: ^Region) {
	if r.base != nil { virtual.release(r.base, uint(r.reserved)) }
	r^ = {}
}

// Makes the first `bytes` usable. Steps grow with the region, so committing stays rare.
region_need :: #force_inline proc(r: ^Region, bytes: u64) -> bool { return bytes <= r.committed || region_grow(r, bytes) }

@(private)
region_grow :: proc(r: ^Region, bytes: u64) -> bool {
	if bytes > r.reserved { return false }
	want := max(bytes, r.committed + (r.committed >> 3))
	want = min((want + STEP - 1) &~ (STEP - 1), r.reserved)
	if virtual.commit(r.base[r.committed:], uint(want - r.committed)) != .None { return false }
	r.committed = want
	return true
}

PAGE :: 4096
PAGE_SHIFT :: 12

// A page written in the current transaction may be changed in place. Any other page may be part of a committed state, so
// a changed copy takes its place and the old page retires.
Pool :: struct {
	pages, epochs:  Region,
	max:            u32,
	used:           u32, // pages 1 to used-1 have been handed out at some time; page 0 is "none"
	epoch:          u64,
	free:           Stack, // no state refers to these
	fresh:          Stack, // written first in this transaction
	spare:          Stack, // fresh, and given up again in the same transaction
	retired:        Region, // Retired entries, oldest first
	retired_head:   u64,
	retired_len:    u64,
	copied:         u64, // copy-on-write copies ever made, for the cost report
}

Retired :: struct { until: u64, page: u32, _: u32 } // states before revision `until` still use the page

Stack :: struct { items: Region, len: u64 }

@(private)
stack_push :: #force_inline proc(s: ^Stack, page: u32) { ([^]u32)(s.items.base)[s.len] = page; s.len += 1 }
@(private)
stack_pop :: #force_inline proc(s: ^Stack) -> u32 { s.len -= 1; return ([^]u32)(s.items.base)[s.len] }

pool_open :: proc(p: ^Pool, max_pages: u32) -> bool {
	p.max, p.used, p.epoch = max_pages, 1, 1
	n := u64(max_pages)
	ok := region_open(&p.pages, n << PAGE_SHIFT) && region_open(&p.epochs, n << 3)
	ok = ok && region_open(&p.free.items, n << 2) && region_open(&p.fresh.items, n << 2) && region_open(&p.spare.items, n << 2)
	return ok && region_open(&p.retired, n << 5) // twice the live need: the front is reclaimed lazily
}

pool_close :: proc(p: ^Pool) {
	for r in ([?]^Region{&p.pages, &p.epochs, &p.free.items, &p.fresh.items, &p.spare.items, &p.retired}) { region_close(r) }
}

pool_bytes :: proc(p: ^Pool) -> u64 {
	return p.pages.committed + p.epochs.committed + p.free.items.committed + p.fresh.items.committed + p.spare.items.committed + p.retired.committed
}

// Pages that hold something now, in any state still in use.
pool_live :: proc(p: ^Pool) -> u64 { return u64(p.used) - 1 - p.free.len - p.spare.len }

// Asks for n pages before an operation starts, so it can never stop half way.
pool_can :: proc(p: ^Pool, n: u32) -> bool {
	ready := p.free.len + p.spare.len
	grow := ready >= u64(n) ? 0 : n - u32(ready)
	if grow > p.max - p.used { return false }
	top := u64(p.used + grow)
	m := u64(n)
	return region_need(&p.pages, top << PAGE_SHIFT) && region_need(&p.epochs, top << 3) && region_need(&p.free.items, top << 2) &&
	       region_need(&p.fresh.items, (p.fresh.len + m) << 2) && region_need(&p.spare.items, (p.spare.len + m) << 2) &&
	       region_need(&p.retired, (p.retired_len + m) << 4)
}

page_ptr :: #force_inline proc "contextless" (p: ^Pool, page: u32) -> rawptr { return &p.pages.base[u64(page) << PAGE_SHIFT] }
@(private)
epoch_of :: #force_inline proc "contextless" (p: ^Pool, page: u32) -> ^u64 { return &([^]u64)(p.epochs.base)[page] }

@(private)
page_new :: proc(p: ^Pool) -> u32 {
	page: u32
	if p.spare.len > 0 {
		page = stack_pop(&p.spare) // already on the fresh list
	} else {
		if p.free.len > 0 { page = stack_pop(&p.free) } else { page = p.used; p.used += 1 }
		stack_push(&p.fresh, page)
	}
	epoch_of(p, page)^ = p.epoch
	return page
}

@(private)
page_drop :: proc(p: ^Pool, page: u32, until: u64) {
	if epoch_of(p, page)^ == p.epoch {
		epoch_of(p, page)^ = 0
		stack_push(&p.spare, page)
		return
	}
	([^]Retired)(p.retired.base)[p.retired_len] = {until = until, page = page}
	p.retired_len += 1
}

// The page itself if this transaction wrote it, else a copy to write in its place.
@(private)
page_writable :: proc(p: ^Pool, page: u32, until: u64) -> u32 {
	if epoch_of(p, page)^ == p.epoch { return page }
	copied := page_new(p)
	runtime.mem_copy_non_overlapping(page_ptr(p, copied), page_ptr(p, page), PAGE)
	page_drop(p, page, until)
	p.copied += 1
	return copied
}

// Frees the retired pages that no state from revision `oldest` on can reach.
@(private)
pool_reclaim :: proc(p: ^Pool, oldest: u64) {
	list := ([^]Retired)(p.retired.base)
	for p.retired_head < p.retired_len && list[p.retired_head].until <= oldest {
		stack_push(&p.free, list[p.retired_head].page)
		p.retired_head += 1
	}
	rest := p.retired_len - p.retired_head
	if p.retired_head >= rest {
		if rest > 0 { runtime.mem_copy_non_overlapping(list, &list[p.retired_head], int(rest * size_of(Retired))) }
		p.retired_head, p.retired_len = 0, rest
	}
}
