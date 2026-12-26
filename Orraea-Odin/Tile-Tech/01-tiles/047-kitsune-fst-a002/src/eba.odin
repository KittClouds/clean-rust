package kitsune_fst_a002

import "core:slice"
import "core:strings"

RUNE_MIN :: rune(0)
RUNE_MAX :: rune(0x10ffff)

Char_Range :: struct {
	lo: rune,
	hi: rune,
}

// Canonical Symbolic Predicate over Unicode scalar space [0..=0x10ffff]:
// disjoint, strictly ascending, coalesced inclusive ranges.
Pred :: struct {
	ranges: []Char_Range,
}

pred_destroy :: proc(p: ^Pred) {
	delete(p.ranges)
	p^ = {}
}

pred_clone :: proc(p: Pred) -> Pred {
	if len(p.ranges) == 0 {
		return {}
	}
	out := make([]Char_Range, len(p.ranges))
	copy(out, p.ranges)
	return Pred{ranges = out}
}

pred_empty :: proc() -> Pred {
	return {}
}

pred_full :: proc() -> Pred {
	out := make([]Char_Range, 1)
	out[0] = Char_Range{lo = RUNE_MIN, hi = RUNE_MAX}
	return Pred{ranges = out}
}

pred_single :: proc(r: rune) -> Pred {
	out := make([]Char_Range, 1)
	out[0] = Char_Range{lo = r, hi = r}
	return Pred{ranges = out}
}

pred_range :: proc(lo, hi: rune) -> Pred {
	if lo > hi {
		return {}
	}
	c_lo := max(lo, RUNE_MIN)
	c_hi := min(hi, RUNE_MAX)
	if c_lo > c_hi {
		return {}
	}
	out := make([]Char_Range, 1)
	out[0] = Char_Range{lo = c_lo, hi = c_hi}
	return Pred{ranges = out}
}

pred_from_ranges :: proc(raw: []Char_Range) -> Pred {
	if len(raw) == 0 {
		return {}
	}
	tmp := make([dynamic]Char_Range, 0, len(raw))
	defer delete(tmp)
	for r in raw {
		c_lo := max(r.lo, RUNE_MIN)
		c_hi := min(r.hi, RUNE_MAX)
		if c_lo <= c_hi {
			append(&tmp, Char_Range{lo = c_lo, hi = c_hi})
		}
	}
	if len(tmp) == 0 {
		return {}
	}
	slice.sort_by(tmp[:], proc(a, b: Char_Range) -> bool {
		if a.lo != b.lo { return a.lo < b.lo }
		return a.hi < b.hi
	})
	merged := make([dynamic]Char_Range, 0, len(tmp))
	cur := tmp[0]
	for i in 1..<len(tmp) {
		nxt := tmp[i]
		if i64(nxt.lo) <= i64(cur.hi) + 1 {
			if nxt.hi > cur.hi {
				cur.hi = nxt.hi
			}
		} else {
			append(&merged, cur)
			cur = nxt
		}
	}
	append(&merged, cur)
	return Pred{ranges = merged[:]}
}

pred_is_sat :: #force_inline proc "contextless" (p: Pred) -> bool {
	return len(p.ranges) > 0
}

pred_witness :: proc "contextless" (p: Pred) -> (rune, bool) {
	if len(p.ranges) == 0 {
		return 0, false
	}
	return p.ranges[0].lo, true
}

pred_matches :: #force_inline proc "contextless" (p: Pred, r: rune) -> bool {
	lo := 0
	hi := len(p.ranges)
	for lo < hi {
		mid := lo + ((hi - lo) >> 1)
		rg := p.ranges[mid]
		if r < rg.lo {
			hi = mid
		} else if r > rg.hi {
			lo = mid + 1
		} else {
			return true
		}
	}
	return false
}

pred_equals :: proc "contextless" (a, b: Pred) -> bool {
	if len(a.ranges) != len(b.ranges) {
		return false
	}
	for i in 0..<len(a.ranges) {
		if a.ranges[i] != b.ranges[i] {
			return false
		}
	}
	return true
}

pred_hash :: proc "contextless" (p: Pred) -> u64 {
	h := u64(0xcbf29ce484222325)
	for rg in p.ranges {
		packed := (u64(u32(rg.lo)) << 32) | u64(u32(rg.hi))
		h = (h ~ packed) * u64(0x9e37_79b9_7f4a_7c15)
		h ~= h >> 31
	}
	return h ~ u64(len(p.ranges))
}

pred_not :: proc(p: Pred) -> Pred {
	if len(p.ranges) == 0 {
		return pred_full()
	}
	out := make([dynamic]Char_Range, 0, len(p.ranges) + 1)
	cur := RUNE_MIN
	for rg in p.ranges {
		if cur < rg.lo {
			append(&out, Char_Range{lo = cur, hi = rune(i32(rg.lo) - 1)})
		}
		if rg.hi == RUNE_MAX {
			cur = rune(i32(RUNE_MAX) + 1)
			break
		}
		cur = rune(i32(rg.hi) + 1)
	}
	if cur <= RUNE_MAX {
		append(&out, Char_Range{lo = cur, hi = RUNE_MAX})
	}
	return Pred{ranges = out[:]}
}

pred_and :: proc(a, b: Pred) -> Pred {
	if len(a.ranges) == 0 || len(b.ranges) == 0 {
		return {}
	}
	out := make([dynamic]Char_Range, 0, min(len(a.ranges) + len(b.ranges), 64))
	ia, ib := 0, 0
	for ia < len(a.ranges) && ib < len(b.ranges) {
		ra := a.ranges[ia]
		rb := b.ranges[ib]
		lo := max(ra.lo, rb.lo)
		hi := min(ra.hi, rb.hi)
		if lo <= hi {
			append(&out, Char_Range{lo = lo, hi = hi})
		}
		if ra.hi < rb.hi {
			ia += 1
		} else if rb.hi < ra.hi {
			ib += 1
		} else {
			ia += 1
			ib += 1
		}
	}
	return Pred{ranges = out[:]}
}

pred_or :: proc(a, b: Pred) -> Pred {
	if len(a.ranges) == 0 { return pred_clone(b) }
	if len(b.ranges) == 0 { return pred_clone(a) }
	out := make([dynamic]Char_Range, 0, len(a.ranges) + len(b.ranges))
	ia, ib := 0, 0
	emit := proc(out: ^[dynamic]Char_Range, r: Char_Range) {
		if len(out^) == 0 {
			append(out, r)
			return
		}
		last := &out^[len(out^) - 1]
		if i64(r.lo) <= i64(last.hi) + 1 {
			if r.hi > last.hi { last.hi = r.hi }
		} else {
			append(out, r)
		}
	}
	for ia < len(a.ranges) && ib < len(b.ranges) {
		if a.ranges[ia].lo <= b.ranges[ib].lo {
			emit(&out, a.ranges[ia])
			ia += 1
		} else {
			emit(&out, b.ranges[ib])
			ib += 1
		}
	}
	for ia < len(a.ranges) {
		emit(&out, a.ranges[ia])
		ia += 1
	}
	for ib < len(b.ranges) {
		emit(&out, b.ranges[ib])
		ib += 1
	}
	return Pred{ranges = out[:]}
}

pred_diff :: proc(a, b: Pred) -> Pred {
	nb := pred_not(b)
	defer pred_destroy(&nb)
	return pred_and(a, nb)
}

Minterm :: struct {
	pred: Pred,
	mask: u64, // Bit i is 1 iff pred satisfies preds[i]. Covers the first 64 predicates only when there are more.
}

minterms_destroy :: proc(ms: []Minterm) {
	for &m in ms {
		pred_destroy(&m.pred)
	}
	delete(ms)
}

// Exact minterms for any number of predicates. The bit set is as wide as the predicate list.
@(private)
pred_minterms_wide :: proc(preds: []Pred) -> []Minterm {
	Event :: struct {
		pos: i32,
		idx: i32,
		add: bool,
	}
	events := make([dynamic]Event, 0, len(preds) * 4)
	defer delete(events)
	for p, pi in preds {
		for rg in p.ranges {
			append(&events, Event{pos = i32(rg.lo), idx = i32(pi), add = true})
			append(&events, Event{pos = i32(rg.hi) + 1, idx = i32(pi), add = false})
		}
	}
	slice.sort_by(events[:], proc(a, b: Event) -> bool {
		return a.pos < b.pos
	})

	Bucket :: struct {
		ranges: [dynamic]Char_Range,
		mask:   u64,
	}
	words := make([]u64, (len(preds) + 63) / 64)
	defer delete(words)
	index := make(map[string]int) // bit set -> bucket
	buckets := make([dynamic]Bucket)
	defer {
		for key in index { delete(key) }
		delete(index)
		delete(buckets)
	}

	cur := i32(RUNE_MIN)
	end := i32(RUNE_MAX) + 1
	ei := 0
	for cur < end {
		for ei < len(events) && events[ei].pos == cur {
			ev := events[ei]
			bit := u64(1) << uint(ev.idx % 64)
			if ev.add { words[ev.idx / 64] |= bit } else { words[ev.idx / 64] &~= bit }
			ei += 1
		}
		next := events[ei].pos if ei < len(events) else end
		key := string(slice.to_bytes(words))
		bi, found := index[key]
		if !found {
			bi = len(buckets)
			append(&buckets, Bucket{mask = words[0]})
			index[strings.clone(key)] = bi
		}
		append(&buckets[bi].ranges, Char_Range{lo = rune(cur), hi = rune(next - 1)})
		cur = next
	}

	out := make([]Minterm, len(buckets)) // already ordered by first range
	for b, i in buckets { out[i] = Minterm{pred = Pred{ranges = b.ranges[:]}, mask = b.mask} }
	return out
}

// Sweep-line exact minterm partitioning.
// Produces a mutually disjoint complete partition of [0..=0x10ffff] whose masks identify
// which input predicates each elementary interval region satisfies; merges identical masks.
pred_minterms :: proc(preds: []Pred) -> []Minterm {
	if len(preds) > 64 { return pred_minterms_wide(preds) }
	if len(preds) == 0 {
		out := make([]Minterm, 1)
		out[0] = Minterm{pred = pred_full(), mask = 0}
		return out
	}

	Event :: struct {
		pos:  i32,
		bit:  u64,
		add:  bool,
	}
	events := make([dynamic]Event, 0, len(preds) * 4)
	defer delete(events)
	for p, pi in preds {
		bit := u64(1) << uint(pi)
		for rg in p.ranges {
			append(&events, Event{pos = i32(rg.lo), bit = bit, add = true})
			append(&events, Event{pos = i32(rg.hi) + 1, bit = bit, add = false})
		}
	}
	slice.sort_by(events[:], proc(a, b: Event) -> bool {
		return a.pos < b.pos
	})

	buckets := make(map[u64][dynamic]Char_Range)
	defer {
		for _, &arr in buckets { delete(arr) }
		delete(buckets)
	}

	cur_pos := i32(RUNE_MIN)
	end_pos := i32(RUNE_MAX) + 1
	cur_mask := u64(0)
	ei := 0

	add_segment :: proc(buckets: ^map[u64][dynamic]Char_Range, mask: u64, lo, hi: rune) {
		if lo > hi { return }
		arr, ok := &buckets^[mask]
		if !ok {
			buckets^[mask] = make([dynamic]Char_Range, 0, 4)
			arr = &buckets^[mask]
		}
		if len(arr^) > 0 {
			last := &arr^[len(arr^) - 1]
			if i64(lo) == i64(last.hi) + 1 {
				last.hi = hi
				return
			}
		}
		append(arr, Char_Range{lo = lo, hi = hi})
	}

	for ei < len(events) {
		nxt_pos := events[ei].pos
		if cur_pos < nxt_pos {
			add_segment(&buckets, cur_mask, rune(cur_pos), rune(nxt_pos - 1))
			cur_pos = nxt_pos
		}
		for ei < len(events) && events[ei].pos == nxt_pos {
			if events[ei].add {
				cur_mask |= events[ei].bit
			} else {
				cur_mask &~= events[ei].bit
			}
			ei += 1
		}
	}
	if cur_pos < end_pos {
		add_segment(&buckets, cur_mask, rune(cur_pos), rune(end_pos - 1))
	}

	out := make([dynamic]Minterm, 0, len(buckets))
	for mask, arr in buckets {
		copied := make([]Char_Range, len(arr))
		copy(copied, arr[:])
		append(&out, Minterm{pred = Pred{ranges = copied}, mask = mask})
	}
	slice.sort_by(out[:], proc(a, b: Minterm) -> bool {
		return a.pred.ranges[0].lo < b.pred.ranges[0].lo
	})
	return out[:]
}

// Symbolic output transform paired with EBA predicates.
Output_Kind :: enum u8 {
	Drop,       // Outputs nothing (epsilon)
	Echo,       // Outputs matched scalar r as-is
	Offset,     // Outputs rune(i32(r) + delta)
	Constant,   // Outputs fixed constant scalar sequence
}

Output_Fn :: struct {
	kind:     Output_Kind,
	delta:    i32,
	constant: []rune,
}

output_fn_apply :: proc(f: Output_Fn, input: rune, out: ^[dynamic]rune) {
	switch f.kind {
	case .Drop:
	case .Echo:
		append(out, input)
	case .Offset:
		append(out, rune(i32(input) + f.delta))
	case .Constant:
		if len(f.constant) > 0 {
			append(out, ..f.constant)
		}
	}
}

output_fn_equals :: proc "contextless" (a, b: Output_Fn) -> bool {
	if a.kind != b.kind { return false }
	switch a.kind {
	case .Drop, .Echo: return true
	case .Offset:      return a.delta == b.delta
	case .Constant:
		if len(a.constant) != len(b.constant) { return false }
		for i in 0..<len(a.constant) {
			if a.constant[i] != b.constant[i] { return false }
		}
		return true
	}
	return false
}

output_fn_hash :: proc "contextless" (f: Output_Fn) -> u64 {
	h := u64(f.kind) * 0x9e37_79b9_7f4a_7c15
	switch f.kind {
	case .Drop, .Echo:
	case .Offset:
		h ~= u64(u32(f.delta)) * 0xbf58_476d_1ce4_e5b9
	case .Constant:
		for r in f.constant {
			h = (h ~ u64(u32(r))) * 0x94d0_49bb_1331_11eb
		}
	}
	return h
}
