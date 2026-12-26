package kitsune_trace_a002

import "base:intrinsics"
import "base:runtime"
import "core:math/bits"
import "core:slice"

MAX_FAST_RESOURCES :: 64

Footprint :: struct {
	reads:      u64,   // Fast-path resource bitmask (IDs 0..63)
	writes:     u64,   // Fast-path resource bitmask (IDs 0..63)
	ext_reads:  []u64, // Strictly ascending unique resource IDs >= 64 (nil on fast path)
	ext_writes: []u64, // Strictly ascending unique resource IDs >= 64 (nil on fast path)
}

Trace_Event :: struct {
	op:        u16,
	flags:     u16,
	event_id:  u32, // Provenance / correlation tag (excluded from equivalence cmp)
	payload:   u64,
	footprint: Footprint,
}

sort_dedup_ext :: proc(ids: []u64) -> []u64 {
	if len(ids) == 0 { return nil }
	tmp := make([]u64, len(ids))
	copy(tmp, ids)
	slice.sort(tmp)
	w := 1
	for i in 1..<len(tmp) {
		if tmp[i] != tmp[w - 1] {
			tmp[w] = tmp[i]
			w += 1
		}
	}
	if w == len(tmp) { return tmp }
	out := make([]u64, w)
	copy(out, tmp[:w])
	delete(tmp)
	return out
}

footprint_make :: proc(reads, writes: u64, ext_reads: []u64 = nil, ext_writes: []u64 = nil) -> Footprint {
	return Footprint{
		reads      = reads,
		writes     = writes,
		ext_reads  = sort_dedup_ext(ext_reads),
		ext_writes = sort_dedup_ext(ext_writes),
	}
}

footprint_clone :: proc(f: Footprint) -> Footprint {
	out := f
	if len(f.ext_reads) > 0 {
		out.ext_reads = slice.clone(f.ext_reads)
	} else {
		out.ext_reads = nil
	}
	if len(f.ext_writes) > 0 {
		out.ext_writes = slice.clone(f.ext_writes)
	} else {
		out.ext_writes = nil
	}
	return out
}

footprint_destroy :: proc(f: ^Footprint) {
	if f.ext_reads != nil { delete(f.ext_reads) }
	if f.ext_writes != nil { delete(f.ext_writes) }
	f^ = {}
}

ext_sorted_intersect :: proc "contextless" (a, b: []u64) -> bool {
	i, j := 0, 0
	for i < len(a) && j < len(b) {
		if a[i] == b[j] { return true }
		if a[i] < b[j] { i += 1 } else { j += 1 }
	}
	return false
}

ext_sorted_union :: proc(a, b: []u64) -> []u64 {
	if len(a) == 0 && len(b) == 0 { return nil }
	if len(a) == 0 { return slice.clone(b) }
	if len(b) == 0 { return slice.clone(a) }
	buf := make([dynamic]u64, 0, len(a) + len(b))
	i, j := 0, 0
	for i < len(a) && j < len(b) {
		if a[i] < b[j] {
			append(&buf, a[i]); i += 1
		} else if b[j] < a[i] {
			append(&buf, b[j]); j += 1
		} else {
			append(&buf, a[i]); i += 1; j += 1
		}
	}
	for i < len(a) { append(&buf, a[i]); i += 1 }
	for j < len(b) { append(&buf, b[j]); j += 1 }
	return buf[:]
}

footprint_union :: proc(a, b: Footprint) -> Footprint {
	return Footprint{
		reads      = a.reads | b.reads,
		writes     = a.writes | b.writes,
		ext_reads  = ext_sorted_union(a.ext_reads, b.ext_reads),
		ext_writes = ext_sorted_union(a.ext_writes, b.ext_writes),
	}
}

footprint_union_inplace :: proc(dst: ^Footprint, src: Footprint) {
	dst.reads |= src.reads
	dst.writes |= src.writes
	if len(src.ext_reads) > 0 {
		merged := ext_sorted_union(dst.ext_reads, src.ext_reads)
		if dst.ext_reads != nil { delete(dst.ext_reads) }
		dst.ext_reads = merged
	}
	if len(src.ext_writes) > 0 {
		merged := ext_sorted_union(dst.ext_writes, src.ext_writes)
		if dst.ext_writes != nil { delete(dst.ext_writes) }
		dst.ext_writes = merged
	}
}

ext_footprints_conflict :: proc "contextless" (a, b: Footprint) -> bool {
	if len(a.ext_writes) > 0 {
		if ext_sorted_intersect(a.ext_writes, b.ext_writes) { return true }
		if ext_sorted_intersect(a.ext_writes, b.ext_reads) { return true }
	}
	if len(b.ext_writes) > 0 {
		if ext_sorted_intersect(a.ext_reads, b.ext_writes) { return true }
	}
	return false
}

footprints_conflict :: #force_inline proc "contextless" (a, b: Footprint) -> bool {
	if ((a.writes & b.writes) | (a.writes & b.reads) | (a.reads & b.writes)) != 0 {
		return true
	}
	if len(a.ext_writes) == 0 && len(b.ext_writes) == 0 { return false }
	return ext_footprints_conflict(a, b)
}

footprints_conflict_strict :: #force_inline proc "contextless" (a, b: Footprint, strict_read_order: bool) -> bool {
	if footprints_conflict(a, b) { return true }
	if !strict_read_order { return false }
	if (a.reads & b.reads) != 0 { return true }
	if len(a.ext_reads) > 0 && len(b.ext_reads) > 0 {
		return ext_sorted_intersect(a.ext_reads, b.ext_reads)
	}
	return false
}

footprint_equals :: proc "contextless" (a, b: Footprint) -> bool {
	if a.reads != b.reads || a.writes != b.writes { return false }
	if len(a.ext_reads) != len(b.ext_reads) || len(a.ext_writes) != len(b.ext_writes) { return false }
	for i in 0..<len(a.ext_reads) {
		if a.ext_reads[i] != b.ext_reads[i] { return false }
	}
	for i in 0..<len(a.ext_writes) {
		if a.ext_writes[i] != b.ext_writes[i] { return false }
	}
	return true
}

trace_event_clone :: proc(e: Trace_Event) -> Trace_Event {
	out := e
	out.footprint = footprint_clone(e.footprint)
	return out
}

trace_event_destroy :: proc(e: ^Trace_Event) {
	footprint_destroy(&e.footprint)
}

trace_event_cmp_canonical :: proc "contextless" (a, b: Trace_Event) -> int {
	if a.op != b.op { return -1 if a.op < b.op else 1 }
	if a.flags != b.flags { return -1 if a.flags < b.flags else 1 }
	if a.footprint.writes != b.footprint.writes { return -1 if a.footprint.writes < b.footprint.writes else 1 }
	if a.footprint.reads != b.footprint.reads { return -1 if a.footprint.reads < b.footprint.reads else 1 }
	if a.payload != b.payload { return -1 if a.payload < b.payload else 1 }
	if len(a.footprint.ext_writes) != len(b.footprint.ext_writes) {
		return -1 if len(a.footprint.ext_writes) < len(b.footprint.ext_writes) else 1
	}
	for i in 0..<len(a.footprint.ext_writes) {
		if a.footprint.ext_writes[i] != b.footprint.ext_writes[i] {
			return -1 if a.footprint.ext_writes[i] < b.footprint.ext_writes[i] else 1
		}
	}
	if len(a.footprint.ext_reads) != len(b.footprint.ext_reads) {
		return -1 if len(a.footprint.ext_reads) < len(b.footprint.ext_reads) else 1
	}
	for i in 0..<len(a.footprint.ext_reads) {
		if a.footprint.ext_reads[i] != b.footprint.ext_reads[i] {
			return -1 if a.footprint.ext_reads[i] < b.footprint.ext_reads[i] else 1
		}
	}
	return 0
}

trace_event_equals :: proc "contextless" (a, b: Trace_Event) -> bool {
	return trace_event_cmp_canonical(a, b) == 0
}

// ---- Online Cartier-Foata Normalizer ----

BIT_SHIFTS_8 :: #simd[8]i32{1, 2, 4, 8, 16, 32, 64, 128}
ZERO_8       :: #simd[8]i32{0, 0, 0, 0, 0, 0, 0, 0}
NEG1_8       :: #simd[8]i32{-1, -1, -1, -1, -1, -1, -1, -1}

Foata_Layer :: struct {
	start:  u32,
	count:  u32,
	sorted: bool,
	events: []Trace_Event, // View into fn.events populated by fnf_finalize
}

Foata_Normalizer :: struct {
	last_read:         [8]#simd[8]i32,
	last_write:        [8]#simd[8]i32,
	ext_read:          map[u64]i32,
	ext_write:         map[u64]i32,
	events:            [dynamic]Trace_Event,
	item_layers:       [dynamic]i32,
	perm_scratch:      [dynamic]u32,
	layers:            [dynamic]Foata_Layer,
	strict_read_order: bool,
	has_ext:           bool,
	total_events:      int,
	finalized:         bool,
}

fnf_init :: proc(strict_read_order := false, reserve_layers := 16, reserve_events := 64) -> Foata_Normalizer {
	fn: Foata_Normalizer
	fn.strict_read_order = strict_read_order
	for i in 0..<8 {
		fn.last_read[i] = NEG1_8
		fn.last_write[i] = NEG1_8
	}
	fn.layers = make([dynamic]Foata_Layer, 0, reserve_layers)
	fn.events = make([dynamic]Trace_Event, 0, reserve_events)
	fn.item_layers = make([dynamic]i32, 0, reserve_events)
	fn.perm_scratch = make([dynamic]u32)
	return fn
}

fnf_clear_events_mem :: proc(fn: ^Foata_Normalizer) {
	if !fn.has_ext { return }
	for &ev in fn.events {
		trace_event_destroy(&ev)
	}
}

fnf_destroy :: proc(fn: ^Foata_Normalizer) {
	fnf_clear_events_mem(fn)
	delete(fn.events)
	delete(fn.item_layers)
	delete(fn.perm_scratch)
	delete(fn.layers)
	delete(fn.ext_read)
	delete(fn.ext_write)
	fn^ = {}
}

fnf_reset :: proc(fn: ^Foata_Normalizer) {
	fnf_clear_events_mem(fn)
	clear(&fn.events)
	clear(&fn.item_layers)
	clear(&fn.layers)
	for i in 0..<8 {
		fn.last_read[i] = NEG1_8
		fn.last_write[i] = NEG1_8
	}
	if fn.has_ext {
		clear(&fn.ext_read)
		clear(&fn.ext_write)
		fn.has_ext = false
	}
	fn.total_events = 0
	fn.finalized = false
}

// Fast-path event copy: zero allocations when ext slices are nil.
trace_event_fast_copy :: #force_inline proc(e: Trace_Event) -> Trace_Event {
	if len(e.footprint.ext_reads) == 0 && len(e.footprint.ext_writes) == 0 {
		out := e
		out.footprint.ext_reads = nil
		out.footprint.ext_writes = nil
		return out
	}
	return trace_event_clone(e)
}

simd_max_i32 :: #force_inline proc "contextless" (a, b: #simd[8]i32) -> #simd[8]i32 {
	return intrinsics.simd_select(intrinsics.simd_lanes_gt(a, b), a, b)
}

// Compute exact Cartier-Foata layer and advance watermarks using scalar fast-path (popcnt<=2) + AVX2 SIMD (dense).
fnf_step_watermarks :: #force_inline proc(fn: ^Foata_Normalizer, fp: Footprint) -> int {
	lr_arr := (^[MAX_FAST_RESOURCES]i32)(&fn.last_read[0])
	lw_arr := (^[MAX_FAST_RESOURCES]i32)(&fn.last_write[0])
	dep: i32 = -1

	// Writes max query
	wc := bits.count_ones(fp.writes)
	if wc == 1 {
		r := bits.trailing_zeros(fp.writes)
		dep = max(dep, max(lw_arr[r], lr_arr[r]))
	} else if wc > 1 {
		if wc <= 3 {
			for m := fp.writes; m != 0; m &= m - 1 {
				r := bits.trailing_zeros(m)
				dep = max(dep, max(lw_arr[r], lr_arr[r]))
			}
		} else {
			// Branchless 32-bit AVX2 fast path (zero per-byte branch misprediction!)
			if (fp.reads >> 32) == 0 {
				w0 := intrinsics.simd_lanes_ne((#simd[8]i32)(i32(u8(fp.writes))) & BIT_SHIFTS_8, ZERO_8)
				w1 := intrinsics.simd_lanes_ne((#simd[8]i32)(i32(u8(fp.writes >> 8))) & BIT_SHIFTS_8, ZERO_8)
				w2 := intrinsics.simd_lanes_ne((#simd[8]i32)(i32(u8(fp.writes >> 16))) & BIT_SHIFTS_8, ZERO_8)
				w3 := intrinsics.simd_lanes_ne((#simd[8]i32)(i32(u8(fp.writes >> 24))) & BIT_SHIFTS_8, ZERO_8)
				v0 := simd_max_i32(fn.last_write[0], fn.last_read[0])
				v1 := simd_max_i32(fn.last_write[1], fn.last_read[1])
				v2 := simd_max_i32(fn.last_write[2], fn.last_read[2])
				v3 := simd_max_i32(fn.last_write[3], fn.last_read[3])
				m0 := simd_max_i32(intrinsics.simd_select(w0, v0, NEG1_8), intrinsics.simd_select(w1, v1, NEG1_8))
				m1 := simd_max_i32(intrinsics.simd_select(w2, v2, NEG1_8), intrinsics.simd_select(w3, v3, NEG1_8))
				dep = max(dep, intrinsics.simd_reduce_max(simd_max_i32(m0, m1)))
			} else {
				acc := NEG1_8
				for k in 0..<8 {
					b := u8(fp.writes >> uint(k * 8))
					if b == 0 { continue }
					sel := intrinsics.simd_lanes_ne((#simd[8]i32)(i32(b)) & BIT_SHIFTS_8, ZERO_8)
					v := simd_max_i32(fn.last_write[k], fn.last_read[k])
					acc = simd_max_i32(acc, intrinsics.simd_select(sel, v, NEG1_8))
				}
				dep = max(dep, intrinsics.simd_reduce_max(acc))
			}
		}
	}

	// Reads max query
	rc := bits.count_ones(fp.reads)
	if rc == 1 {
		r := bits.trailing_zeros(fp.reads)
		dep = max(dep, lw_arr[r])
		if fn.strict_read_order { dep = max(dep, lr_arr[r]) }
	} else if rc > 1 {
		if rc <= 2 && !fn.strict_read_order {
			r0 := bits.trailing_zeros(fp.reads)
			r1 := bits.trailing_zeros(fp.reads & (fp.reads - 1))
			dep = max(dep, max(lw_arr[r0], lw_arr[r1]))
		} else if (fp.reads >> 32) == 0 && !fn.strict_read_order {
			// Branchless 4-chunk AVX2 reduction across 0..31
			s0 := intrinsics.simd_lanes_ne((#simd[8]i32)(i32(u8(fp.reads))) & BIT_SHIFTS_8, ZERO_8)
			s1 := intrinsics.simd_lanes_ne((#simd[8]i32)(i32(u8(fp.reads >> 8))) & BIT_SHIFTS_8, ZERO_8)
			s2 := intrinsics.simd_lanes_ne((#simd[8]i32)(i32(u8(fp.reads >> 16))) & BIT_SHIFTS_8, ZERO_8)
			s3 := intrinsics.simd_lanes_ne((#simd[8]i32)(i32(u8(fp.reads >> 24))) & BIT_SHIFTS_8, ZERO_8)
			m0 := simd_max_i32(intrinsics.simd_select(s0, fn.last_write[0], NEG1_8), intrinsics.simd_select(s1, fn.last_write[1], NEG1_8))
			m1 := simd_max_i32(intrinsics.simd_select(s2, fn.last_write[2], NEG1_8), intrinsics.simd_select(s3, fn.last_write[3], NEG1_8))
			dep = max(dep, intrinsics.simd_reduce_max(simd_max_i32(m0, m1)))
		} else {
			acc := NEG1_8
			hi_lim := 4 if (fp.reads >> 32) == 0 else 8
			strict := fn.strict_read_order
			for k in 0..<hi_lim {
				b := u8(fp.reads >> uint(k * 8))
				if b == 0 { continue }
				sel := intrinsics.simd_lanes_ne((#simd[8]i32)(i32(b)) & BIT_SHIFTS_8, ZERO_8)
				v := simd_max_i32(fn.last_write[k], fn.last_read[k]) if strict else fn.last_write[k]
				acc = simd_max_i32(acc, intrinsics.simd_select(sel, v, NEG1_8))
			}
			dep = max(dep, intrinsics.simd_reduce_max(acc))
		}
	}

	if len(fp.ext_writes) > 0 || len(fp.ext_reads) > 0 {
		fn.has_ext = true
		for rid in fp.ext_writes {
			if w_last, ok := fn.ext_write[rid]; ok && w_last > dep { dep = w_last }
			if r_last, ok := fn.ext_read[rid]; ok && r_last > dep { dep = r_last }
		}
		for rid in fp.ext_reads {
			if w_last, ok := fn.ext_write[rid]; ok && w_last > dep { dep = w_last }
			if fn.strict_read_order {
				if r_last, ok := fn.ext_read[rid]; ok && r_last > dep { dep = r_last }
			}
		}
	}

	layer_idx := int(dep + 1)
	li := i32(layer_idx)
	li_v := (#simd[8]i32)(li)

	// Advance writes watermarks
	if wc == 1 {
		r := bits.trailing_zeros(fp.writes)
		if li > lw_arr[r] { lw_arr[r] = li }
	} else if wc > 1 {
		if wc <= 2 {
			r0 := bits.trailing_zeros(fp.writes)
			r1 := bits.trailing_zeros(fp.writes & (fp.writes - 1))
			if li > lw_arr[r0] { lw_arr[r0] = li }
			if li > lw_arr[r1] { lw_arr[r1] = li }
		} else {
			hi_lim := 4 if (fp.writes >> 32) == 0 else 8
			for k in 0..<hi_lim {
				b := u8(fp.writes >> uint(k * 8))
				if b == 0 { continue }
				sel := intrinsics.simd_lanes_ne((#simd[8]i32)(i32(b)) & BIT_SHIFTS_8, ZERO_8)
				fn.last_write[k] = intrinsics.simd_select(sel, simd_max_i32(fn.last_write[k], li_v), fn.last_write[k])
			}
		}
	}

	// Advance reads watermarks
	if rc == 1 {
		r := bits.trailing_zeros(fp.reads)
		if li > lr_arr[r] { lr_arr[r] = li }
	} else if rc > 1 {
		if rc <= 2 {
			r0 := bits.trailing_zeros(fp.reads)
			r1 := bits.trailing_zeros(fp.reads & (fp.reads - 1))
			if li > lr_arr[r0] { lr_arr[r0] = li }
			if li > lr_arr[r1] { lr_arr[r1] = li }
		} else if (fp.reads >> 32) == 0 {
			// Branchless 4-chunk AVX2 watermark advance across 0..31
			s0 := intrinsics.simd_lanes_ne((#simd[8]i32)(i32(u8(fp.reads))) & BIT_SHIFTS_8, ZERO_8)
			s1 := intrinsics.simd_lanes_ne((#simd[8]i32)(i32(u8(fp.reads >> 8))) & BIT_SHIFTS_8, ZERO_8)
			s2 := intrinsics.simd_lanes_ne((#simd[8]i32)(i32(u8(fp.reads >> 16))) & BIT_SHIFTS_8, ZERO_8)
			s3 := intrinsics.simd_lanes_ne((#simd[8]i32)(i32(u8(fp.reads >> 24))) & BIT_SHIFTS_8, ZERO_8)
			fn.last_read[0] = intrinsics.simd_select(s0, simd_max_i32(fn.last_read[0], li_v), fn.last_read[0])
			fn.last_read[1] = intrinsics.simd_select(s1, simd_max_i32(fn.last_read[1], li_v), fn.last_read[1])
			fn.last_read[2] = intrinsics.simd_select(s2, simd_max_i32(fn.last_read[2], li_v), fn.last_read[2])
			fn.last_read[3] = intrinsics.simd_select(s3, simd_max_i32(fn.last_read[3], li_v), fn.last_read[3])
		} else {
			for k in 0..<8 {
				b := u8(fp.reads >> uint(k * 8))
				if b == 0 { continue }
				sel := intrinsics.simd_lanes_ne((#simd[8]i32)(i32(b)) & BIT_SHIFTS_8, ZERO_8)
				fn.last_read[k] = intrinsics.simd_select(sel, simd_max_i32(fn.last_read[k], li_v), fn.last_read[k])
			}
		}
	}

	if len(fp.ext_writes) > 0 || len(fp.ext_reads) > 0 {
		fn.has_ext = true
		for rid in fp.ext_writes {
			prev, ok := fn.ext_write[rid]
			if !ok || li > prev { fn.ext_write[rid] = li }
		}
		for rid in fp.ext_reads {
			prev, ok := fn.ext_read[rid]
			if !ok || li > prev { fn.ext_read[rid] = li }
		}
	}
	return layer_idx
}

// Push a single event in O(popcnt(R) + popcnt(W)) / AVX2 SIMD with single-buffer storage.
fnf_push :: proc(fn: ^Foata_Normalizer, ev_in: Trace_Event) -> int {
	if fn.finalized {
		resize(&fn.item_layers, len(fn.events))
		idx := 0
		for &L, li in fn.layers {
			for _ in 0..<int(L.count) {
				fn.item_layers[idx] = i32(li)
				idx += 1
			}
			L.events = nil
		}
		fn.finalized = false
	}

	layer_idx := fnf_step_watermarks(fn, ev_in.footprint)
	for len(fn.layers) <= layer_idx {
		append(&fn.layers, Foata_Layer{sorted = true})
	}

	append(&fn.events, trace_event_fast_copy(ev_in))
	append(&fn.item_layers, i32(layer_idx))
	L := &fn.layers[layer_idx]
	L.count += 1
	L.sorted = L.count <= 1
	fn.total_events += 1
	return layer_idx
}

fnf_finalize :: proc(fn: ^Foata_Normalizer) {
	if fn.finalized { return }
	n := len(fn.events)
	if n > 0 {
		cursor := u32(0)
		for &L in fn.layers {
			L.start = cursor
			cursor += L.count
		}
		// Compute target destination indices in 4-byte scratch and cycle-sort in place (0 extra Trace_Event buffer!)
		resize(&fn.perm_scratch, n)
		for i in 0..<n {
			li := fn.item_layers[i]
			dst := fn.layers[li].start
			fn.layers[li].start = dst + 1
			fn.perm_scratch[i] = dst
		}
		for &L in fn.layers {
			end := L.start
			start := end - L.count
			L.start = start
			L.events = fn.events[start:end]
		}
		for i in 0..<u32(n) {
			for fn.perm_scratch[i] != i {
				j := fn.perm_scratch[i]
				fn.events[i], fn.events[j] = fn.events[j], fn.events[i]
				fn.perm_scratch[i], fn.perm_scratch[j] = fn.perm_scratch[j], fn.perm_scratch[i]
			}
		}
		for &L in fn.layers {
			if !L.sorted && len(L.events) > 1 {
				slice.sort_by(L.events, proc(a, b: Trace_Event) -> bool {
					return trace_event_cmp_canonical(a, b) < 0
				})
			}
			L.sorted = true
		}
	} else {
		for &L in fn.layers {
			L.start = 0
			L.events = nil
			L.sorted = true
		}
	}
	clear(&fn.item_layers)
	fn.finalized = true
}

dyn_set_len_uninit :: #force_inline proc(arr: ^[dynamic]$T, n: int) {
	if cap(arr^) < n {
		reserve(arr, n)
	}
	(^runtime.Raw_Dynamic_Array)(arr).len = n
}

// Fast slice normalizer: scatters 4B indices in L2 cache then sequential-writes `fn.events` with zero redundant memset.
fnf_normalize_into :: proc(fn: ^Foata_Normalizer, events: []Trace_Event) {
	fnf_reset(fn)
	n := len(events)
	if n == 0 {
		fn.finalized = true
		return
	}
	dyn_set_len_uninit(&fn.item_layers, n)
	max_li := -1
	for &ev, i in events {
		li := fnf_step_watermarks(fn, ev.footprint)
		if li > max_li {
			old_l := len(fn.layers)
			if cap(fn.layers) <= li {
				reserve(&fn.layers, max(li + 1, cap(fn.layers) * 2))
			}
			(^runtime.Raw_Dynamic_Array)(&fn.layers).len = li + 1
			for j in old_l..=li {
				fn.layers[j] = Foata_Layer{sorted = true}
			}
			max_li = li
		}
		fn.item_layers[i] = i32(li)
		fn.layers[li].count += 1
	}
	cursor := u32(0)
	for &L in fn.layers {
		L.start = cursor
		cursor += L.count
	}
	// Scatter 4-byte source indices inside L2 cache, then sequential-store 56B Trace_Events!
	dyn_set_len_uninit(&fn.perm_scratch, n)
	for i in 0..<n {
		li := fn.item_layers[i]
		dst := fn.layers[li].start
		fn.layers[li].start = dst + 1
		fn.perm_scratch[dst] = u32(i)
	}
	dyn_set_len_uninit(&fn.events, n)
	for dst in 0..<n {
		fn.events[dst] = trace_event_fast_copy(events[fn.perm_scratch[dst]])
	}
	for &L in fn.layers {
		end := L.start
		start := end - L.count
		L.start = start
		L.events = fn.events[start:end]
		if len(L.events) > 1 {
			slice.sort_by(L.events, proc(a, b: Trace_Event) -> bool {
				return trace_event_cmp_canonical(a, b) < 0
			})
		}
		L.sorted = true
	}
	fn.total_events = n
	fn.finalized = true
}

fnf_normalize_slice :: proc(events: []Trace_Event, strict_read_order := false) -> Foata_Normalizer {
	res_e := max(16, len(events))
	res_l := min(res_e, 64) if len(events) <= 64 else max(16, len(events))
	fn := fnf_init(strict_read_order, res_l, res_e)
	fnf_normalize_into(&fn, events)
	return fn
}

fnf_equal :: proc(a, b: ^Foata_Normalizer) -> bool {
	if a.total_events != b.total_events { return false }
	if len(a.layers) != len(b.layers) { return false }
	fnf_finalize(a)
	fnf_finalize(b)
	for i in 0..<len(a.layers) {
		la := &a.layers[i]
		lb := &b.layers[i]
		if len(la.events) != len(lb.events) { return false }
		for j in 0..<len(la.events) {
			if !trace_event_equals(la.events[j], lb.events[j]) { return false }
		}
	}
	return true
}

fnf_flatten :: proc(fn: ^Foata_Normalizer) -> []Trace_Event {
	fnf_finalize(fn)
	out := make([dynamic]Trace_Event, 0, fn.total_events)
	for L in fn.layers {
		for ev in L.events {
			append(&out, trace_event_clone(ev))
		}
	}
	return out[:]
}

// Quadratic reference oracle: explicitly scans prior layers to find earliest layer without conflict.
fnf_normalize_reference :: proc(events: []Trace_Event, strict_read_order := false) -> Foata_Normalizer {
	fn := fnf_init(strict_read_order)
	for ev in events {
		dep := -1
		fnf_finalize(&fn)
		for li in 0..<len(fn.layers) {
			for prev in fn.layers[li].events {
				if footprints_conflict_strict(prev.footprint, ev.footprint, strict_read_order) {
					dep = li
					break
				}
			}
		}
		target := dep + 1
		resize(&fn.item_layers, len(fn.events))
		idx := 0
		for &L, li in fn.layers {
			for _ in 0..<int(L.count) {
				fn.item_layers[idx] = i32(li)
				idx += 1
			}
			L.events = nil
		}
		fn.finalized = false
		for len(fn.layers) <= target {
			append(&fn.layers, Foata_Layer{sorted = true})
		}
		if len(ev.footprint.ext_reads) > 0 || len(ev.footprint.ext_writes) > 0 {
			fn.has_ext = true
		}
		append(&fn.events, trace_event_fast_copy(ev))
		append(&fn.item_layers, i32(target))
		L := &fn.layers[target]
		L.count += 1
		L.sorted = L.count <= 1
		fn.total_events += 1
	}
	fnf_finalize(&fn)
	return fn
}
