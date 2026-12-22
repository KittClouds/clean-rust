package wavefront_ocellus

import "core:math/bits"
import "core:mem"
import "core:simd"
import "core:sync"

node_is_nil   :: #force_inline proc "contextless" (r: Node_Ref) -> bool        { return r == 0 }
node_is_leaf  :: #force_inline proc "contextless" (r: Node_Ref) -> bool        { return (uintptr(r) & 1) == 1 }
make_leaf_ref :: #force_inline proc "contextless" (s: ^Slab_64) -> Node_Ref    { return Node_Ref(uintptr(s) | 1) }
make_int_ref  :: #force_inline proc "contextless" (h: ^Node_Header) -> Node_Ref { return Node_Ref(uintptr(h)) }
as_leaf       :: #force_inline proc "contextless" (r: Node_Ref) -> ^Slab_64     { return (^Slab_64)(uintptr(r) &~ uintptr(1)) }
as_header     :: #force_inline proc "contextless" (r: Node_Ref) -> ^Node_Header { return (^Node_Header)(uintptr(r)) }

node_region_mask :: #force_inline proc "contextless" (r: Node_Ref) -> u32 {
	if r == 0 { return 0 }
	if node_is_leaf(r) { return as_leaf(r).region_mask }
	return as_header(r).region_mask
}

// ---- Per-Epoch Bump Arena ----

epoch_arena_create :: proc() -> ^Epoch_Arena {
	a := new(Epoch_Arena)
	a.chunks = make([dynamic]Arena_Chunk, 0, 4)
	return a
}

epoch_arena_destroy :: proc(a: ^Epoch_Arena) {
	if a == nil { return }
	for c in a.chunks {
		delete(c.data)
	}
	delete(a.chunks)
	free(a)
}

epoch_arena_used_bytes :: proc "contextless" (a: ^Epoch_Arena) -> int {
	if a == nil { return 0 }
	total := 0
	for c in a.chunks { total += c.used }
	return total
}

epoch_arena_alloc_bytes :: proc(a: ^Epoch_Arena, size: int, align: int = 16) -> rawptr {
	if size <= 0 { return nil }
	req_align := max(align, 8)
	if len(a.chunks) > 0 {
		last := &a.chunks[len(a.chunks) - 1]
		base_addr := uintptr(raw_data(last.data)) + uintptr(last.used)
		aligned := (base_addr + uintptr(req_align - 1)) &~ uintptr(req_align - 1)
		pad := int(aligned - base_addr)
		if last.used + pad + size <= len(last.data) {
			ptr := rawptr(aligned)
			last.used += pad + size
			mem.zero(ptr, size)
			return ptr
		}
	}
	cap_bytes := max(ARENA_CHUNK_SIZE, size + req_align)
	buf := make([]u8, cap_bytes)
	a.total_allocated += cap_bytes
	base_addr := uintptr(raw_data(buf))
	aligned := (base_addr + uintptr(req_align - 1)) &~ uintptr(req_align - 1)
	pad := int(aligned - base_addr)
	append(&a.chunks, Arena_Chunk{data = buf, used = pad + size})
	ptr := rawptr(aligned)
	mem.zero(ptr, size)
	return ptr
}

epoch_arena_alloc :: proc(a: ^Epoch_Arena, $T: typeid) -> ^T {
	return (^T)(epoch_arena_alloc_bytes(a, size_of(T), align_of(T)))
}

epoch_arena_alloc_slice :: proc(a: ^Epoch_Arena, $T: typeid, count: int) -> []T {
	if count <= 0 { return nil }
	ptr := epoch_arena_alloc_bytes(a, size_of(T) * count, max(align_of(T), 8))
	return ([^]T)(ptr)[:count]
}

// ---- Persistent EBR Scalar ART ----

Wavefront_ART :: struct {
	write_lock:       sync.Mutex,
	root:             Node_Ref,
	global_epoch:     u64,
	global_stat_ep:   u64,
	cur_arena:        ^Epoch_Arena,
	retired:          [dynamic]Retired_Arena,
	readers:          [MAX_READERS]Epoch_Slot,
	key_count:        u64,
	next_tx_epoch:    u64,
}

art_init :: proc() -> Wavefront_ART {
	return Wavefront_ART{
		global_epoch   = 1,
		global_stat_ep = 1,
		next_tx_epoch  = 1,
		cur_arena      = epoch_arena_create(),
		retired        = make([dynamic]Retired_Arena),
	}
}

art_destroy :: proc(t: ^Wavefront_ART) {
	epoch_arena_destroy(t.cur_arena)
	for r in t.retired {
		epoch_arena_destroy(r.arena)
	}
	delete(t.retired)
	t^ = {}
}

snapshot_acquire :: proc(t: ^Wavefront_ART, slot: int) -> Snapshot {
	assert(slot >= 0 && slot < MAX_READERS)
	for {
		ep := sync.atomic_load_explicit(&t.global_epoch, .Acquire)
		sync.atomic_store_explicit(&t.readers[slot].pinned_epoch, ep, .Release)
		sync.atomic_thread_fence(.Seq_Cst)
		root := Node_Ref(sync.atomic_load_explicit((^uintptr)(&t.root), .Acquire))
		if sync.atomic_load_explicit(&t.global_epoch, .Acquire) == ep {
			return Snapshot{root = root, epoch = ep, reader_slot = slot}
		}
	}
}

snapshot_release :: proc(t: ^Wavefront_ART, snap: Snapshot) {
	sync.atomic_store_explicit(&t.readers[snap.reader_slot].pinned_epoch, 0, .Release)
}

ebr_try_reclaim :: proc(t: ^Wavefront_ART) {
	min_pinned := sync.atomic_load_explicit(&t.global_epoch, .Acquire)
	for i in 0 ..< MAX_READERS {
		pe := sync.atomic_load_explicit(&t.readers[i].pinned_epoch, .Acquire)
		if pe != 0 && pe < min_pinned {
			min_pinned = pe
		}
	}
	w := 0
	for r in t.retired {
		if r.retire_epoch < min_pinned {
			epoch_arena_destroy(r.arena)
		} else {
			t.retired[w] = r
			w += 1
		}
	}
	resize(&t.retired, w)
}

// ---- Node Helpers & Exact Summaries ----

node_prefix_at :: #force_inline proc "contextless" (h: ^Node_Header, idx: int) -> rune {
	if h.prefix_width == .U8 && h.prefix_len <= MAX_INLINE_PREFIX {
		return rune(h.prefix_inline[idx])
	}
	return h.prefix_ext[idx]
}

node_set_prefix :: proc(a: ^Epoch_Arena, h: ^Node_Header, pfx: []rune) {
	h.prefix_len = u16(len(pfx))
	if len(pfx) == 0 {
		h.prefix_width = .U8
		h.prefix_ext = nil
		return
	}
	w := min_scalar_width_for_runes(pfx)
	h.prefix_width = w
	if w == .U8 && len(pfx) <= MAX_INLINE_PREFIX {
		for r, i in pfx { h.prefix_inline[i] = u8(r) }
		h.prefix_ext = nil
	} else {
		ext := epoch_arena_alloc_slice(a, rune, len(pfx))
		copy(ext, pfx)
		h.prefix_ext = ext
	}
}

node16_find :: #force_inline proc "contextless" (n: ^Node16, r: rune) -> Node_Ref {
	tag_vec := (#simd[16]u8)(u8(u32(r) & 0xff))
	loaded := simd.from_array(n.tags)
	eq_mask := u32(transmute(u16)simd.extract_msbs(simd.lanes_eq(loaded, tag_vec)))
	live := u32(0xffff) if n.child_count >= 16 else (u32(1) << uint(n.child_count)) - 1
	for m := eq_mask & live; m != 0; m &= m - 1 {
		slot := bits.trailing_zeros(m)
		if n.keys[slot] == r {
			return n.children[slot]
		}
	}
	return 0
}

node_find_child :: #force_inline proc "contextless" (h: ^Node_Header, r: rune) -> Node_Ref {
	switch h.kind {
	case .Node4:
		n := (^Node4)(h)
		for i in 0 ..< int(n.child_count) {
			if n.keys[i] == r { return n.children[i] }
		}
	case .Node16:
		return node16_find((^Node16)(h), r)
	case .Node48:
		if u32(r) < 256 {
			slot := (^Node48)(h).index[u32(r)]
			if slot != 0xff { return (^Node48)(h).children[slot] }
		}
	case .Node256:
		if u32(r) < 256 {
			return (^Node256)(h).children[u32(r)]
		}
	case .Node_Wide:
		n := (^Node_Wide)(h)
		lo := 0
		hi := int(n.child_count)
		for lo < hi {
			mid := lo + ((hi - lo) >> 1)
			kr := n.keys[mid]
			if kr == r { return n.children[mid] }
			if kr < r { lo = mid + 1 } else { hi = mid }
		}
	case .Leaf_Slab:
	}
	return 0
}

node_children_summary :: proc "contextless" (ref: Node_Ref) -> (min_l: u16, max_l: u16, mor: u64, reg: u32, nonempty: bool) {
	if ref == 0 { return 0, 0, 0, 0, false }
	if node_is_leaf(ref) {
		s := as_leaf(ref)
		if s.count == 0 { return 0, 0, 0, 0, false }
		return s.min_len, s.max_len, s.char_mask_or, s.region_mask, true
	}
	h := as_header(ref)
	if h.min_len == 0 && h.max_len == 0 && !h.has_terminal && h.child_count == 0 {
		return 0, 0, 0, 0, false
	}
	return h.min_len, h.max_len, h.char_mask_or, h.region_mask, true
}

// Recomputes (min_len, max_len, char_mask_or, region_mask) from terminal key AND all children.
node_recompute_summary :: proc "contextless" (h: ^Node_Header, node_path_runes: []rune) {
	has_any := false
	min_l := u16(0xffff)
	max_l := u16(0)
	mor := u64(0)
	reg := u32(0)

	if h.has_terminal {
		tl := u16(len(node_path_runes))
		tm := compute_runes_mask(node_path_runes)
		has_any = true
		min_l = tl
		max_l = tl
		mor = tm
		reg = h.terminal_region
	}

	accum :: #force_inline proc "contextless" (child: Node_Ref, has_any: ^bool, min_l, max_l: ^u16, mor: ^u64, reg: ^u32) {
		cmn, cmx, cmor, creg, ok := node_children_summary(child)
		if !ok { return }
		if !has_any^ {
			has_any^ = true
			min_l^ = cmn
			max_l^ = cmx
			mor^ = cmor
			reg^ = creg
		} else {
			if cmn < min_l^ { min_l^ = cmn }
			if cmx > max_l^ { max_l^ = cmx }
			mor^ |= cmor
			reg^ |= creg
		}
	}

	switch h.kind {
	case .Node4:
		n := (^Node4)(h)
		for i in 0 ..< int(n.child_count) { accum(n.children[i], &has_any, &min_l, &max_l, &mor, &reg) }
	case .Node16:
		n := (^Node16)(h)
		for i in 0 ..< int(n.child_count) { accum(n.children[i], &has_any, &min_l, &max_l, &mor, &reg) }
	case .Node48:
		n := (^Node48)(h)
		for i in 0 ..< 48 {
			if n.children[i] != 0 { accum(n.children[i], &has_any, &min_l, &max_l, &mor, &reg) }
		}
	case .Node256:
		n := (^Node256)(h)
		for i in 0 ..< 256 {
			if n.children[i] != 0 { accum(n.children[i], &has_any, &min_l, &max_l, &mor, &reg) }
		}
	case .Node_Wide:
		n := (^Node_Wide)(h)
		for i in 0 ..< int(n.child_count) { accum(n.children[i], &has_any, &min_l, &max_l, &mor, &reg) }
	case .Leaf_Slab:
	}

	if !has_any {
		h.min_len = 0
		h.max_len = 0
		h.char_mask_or = 0
		h.region_mask = 0
	} else {
		h.min_len = min_l
		h.max_len = max_l
		h.char_mask_or = mor
		h.region_mask = reg
	}
}

node_clone :: proc(a: ^Epoch_Arena, src: ^Node_Header) -> ^Node_Header {
	switch src.kind {
	case .Node4:
		dst := epoch_arena_alloc(a, Node4)
		dst^ = (^Node4)(src)^
		if src.prefix_ext != nil {
			ext := epoch_arena_alloc_slice(a, rune, len(src.prefix_ext))
			copy(ext, src.prefix_ext)
			dst.prefix_ext = ext
		}
		return &dst.hdr
	case .Node16:
		dst := epoch_arena_alloc(a, Node16)
		dst^ = (^Node16)(src)^
		if src.prefix_ext != nil {
			ext := epoch_arena_alloc_slice(a, rune, len(src.prefix_ext))
			copy(ext, src.prefix_ext)
			dst.prefix_ext = ext
		}
		return &dst.hdr
	case .Node48:
		dst := epoch_arena_alloc(a, Node48)
		dst^ = (^Node48)(src)^
		if src.prefix_ext != nil {
			ext := epoch_arena_alloc_slice(a, rune, len(src.prefix_ext))
			copy(ext, src.prefix_ext)
			dst.prefix_ext = ext
		}
		return &dst.hdr
	case .Node256:
		dst := epoch_arena_alloc(a, Node256)
		dst^ = (^Node256)(src)^
		if src.prefix_ext != nil {
			ext := epoch_arena_alloc_slice(a, rune, len(src.prefix_ext))
			copy(ext, src.prefix_ext)
			dst.prefix_ext = ext
		}
		return &dst.hdr
	case .Node_Wide:
		s := (^Node_Wide)(src)
		dst := epoch_arena_alloc(a, Node_Wide)
		dst.hdr = s.hdr
		if src.prefix_ext != nil {
			ext := epoch_arena_alloc_slice(a, rune, len(src.prefix_ext))
			copy(ext, src.prefix_ext)
			dst.prefix_ext = ext
		}
		cap_w := max(int(s.child_count) + 8, len(s.keys))
		dst.keys = epoch_arena_alloc_slice(a, rune, cap_w)
		dst.children = epoch_arena_alloc_slice(a, Node_Ref, cap_w)
		copy(dst.keys[:int(s.child_count)], s.keys[:int(s.child_count)])
		copy(dst.children[:int(s.child_count)], s.children[:int(s.child_count)])
		return &dst.hdr
	case .Leaf_Slab:
	}
	return nil
}

node_clone_for_tx :: #force_inline proc(a: ^Epoch_Arena, old_h: ^Node_Header, tx_epoch: u64) -> ^Node_Header {
	if old_h.created_epoch == tx_epoch {
		return old_h
	}
	nh := node_clone(a, old_h)
	nh.created_epoch = tx_epoch
	return nh
}

node_copy_common_hdr :: proc(a: ^Epoch_Arena, dst, src: ^Node_Header) {
	dst.char_mask_or = src.char_mask_or
	dst.terminal_val = src.terminal_val
	dst.created_epoch = src.created_epoch
	dst.region_mask = src.region_mask
	dst.terminal_region = src.terminal_region
	dst.min_len = src.min_len
	dst.max_len = src.max_len
	dst.has_terminal = src.has_terminal
	dst.prefix_len = src.prefix_len
	dst.prefix_width = src.prefix_width
	dst.prefix_inline = src.prefix_inline
	if src.prefix_ext != nil {
		ext := epoch_arena_alloc_slice(a, rune, len(src.prefix_ext))
		copy(ext, src.prefix_ext)
		dst.prefix_ext = ext
	}
}

node_replace_child :: proc(h: ^Node_Header, r: rune, child: Node_Ref) {
	switch h.kind {
	case .Node4:
		n := (^Node4)(h)
		for i in 0 ..< int(n.child_count) {
			if n.keys[i] == r { n.children[i] = child; return }
		}
	case .Node16:
		n := (^Node16)(h)
		for i in 0 ..< int(n.child_count) {
			if n.keys[i] == r { n.children[i] = child; return }
		}
	case .Node48:
		n := (^Node48)(h)
		slot := n.index[u32(r)]
		if slot != 0xff { n.children[slot] = child }
	case .Node256:
		(^Node256)(h).children[u32(r)] = child
	case .Node_Wide:
		n := (^Node_Wide)(h)
		lo := 0
		hi := int(n.child_count)
		for lo < hi {
			mid := lo + ((hi - lo) >> 1)
			if n.keys[mid] == r { n.children[mid] = child; return }
			if n.keys[mid] < r { lo = mid + 1 } else { hi = mid }
		}
	case .Leaf_Slab:
	}
}

node_insert_child :: proc(a: ^Epoch_Arena, h: ^Node_Header, r: rune, child: Node_Ref) -> ^Node_Header {
	switch h.kind {
	case .Node4:
		n := (^Node4)(h)
		if int(n.child_count) < 4 {
			pos := int(n.child_count)
			for pos > 0 && n.keys[pos - 1] > r {
				n.keys[pos] = n.keys[pos - 1]
				n.children[pos] = n.children[pos - 1]
				pos -= 1
			}
			n.keys[pos] = r
			n.children[pos] = child
			n.child_count += 1
			return h
		}
		n16 := epoch_arena_alloc(a, Node16)
		n16.kind = .Node16
		node_copy_common_hdr(a, &n16.hdr, h)
		n16.child_count = 4
		for i in 0 ..< 4 {
			n16.keys[i] = n.keys[i]
			n16.tags[i] = u8(u32(n.keys[i]) & 0xff)
			n16.children[i] = n.children[i]
		}
		return node_insert_child(a, &n16.hdr, r, child)

	case .Node16:
		n := (^Node16)(h)
		if int(n.child_count) < 16 {
			pos := int(n.child_count)
			for pos > 0 && n.keys[pos - 1] > r {
				n.keys[pos] = n.keys[pos - 1]
				n.tags[pos] = n.tags[pos - 1]
				n.children[pos] = n.children[pos - 1]
				pos -= 1
			}
			n.keys[pos] = r
			n.tags[pos] = u8(u32(r) & 0xff)
			n.children[pos] = child
			n.child_count += 1
			return h
		}
		all_latin := u32(r) < 256
		if all_latin {
			for i in 0 ..< 16 {
				if u32(n.keys[i]) >= 256 { all_latin = false; break }
			}
		}
		if all_latin {
			n48 := epoch_arena_alloc(a, Node48)
			n48.kind = .Node48
			node_copy_common_hdr(a, &n48.hdr, h)
			for i in 0 ..< 256 { n48.index[i] = 0xff }
			n48.child_count = 16
			for i in 0 ..< 16 {
				n48.index[u32(n.keys[i])] = u8(i)
				n48.children[i] = n.children[i]
			}
			return node_insert_child(a, &n48.hdr, r, child)
		}
		nw := epoch_arena_alloc(a, Node_Wide)
		nw.kind = .Node_Wide
		node_copy_common_hdr(a, &nw.hdr, h)
		nw.keys = epoch_arena_alloc_slice(a, rune, 32)
		nw.children = epoch_arena_alloc_slice(a, Node_Ref, 32)
		nw.child_count = 16
		copy(nw.keys[:16], n.keys[:16])
		copy(nw.children[:16], n.children[:16])
		return node_insert_child(a, &nw.hdr, r, child)

	case .Node48:
		if u32(r) >= 256 {
			n := (^Node48)(h)
			nw := epoch_arena_alloc(a, Node_Wide)
			nw.kind = .Node_Wide
			node_copy_common_hdr(a, &nw.hdr, h)
			cap_w := max(64, int(n.child_count) + 8)
			nw.keys = epoch_arena_alloc_slice(a, rune, cap_w)
			nw.children = epoch_arena_alloc_slice(a, Node_Ref, cap_w)
			w := 0
			for b in 0 ..< 256 {
				slot := n.index[b]
				if slot != 0xff {
					nw.keys[w] = rune(b)
					nw.children[w] = n.children[slot]
					w += 1
				}
			}
			nw.child_count = u16(w)
			return node_insert_child(a, &nw.hdr, r, child)
		}
		n := (^Node48)(h)
		if int(n.child_count) < 48 {
			slot := -1
			for i in 0 ..< 48 {
				if n.children[i] == 0 { slot = i; break }
			}
			n.index[u32(r)] = u8(slot)
			n.children[slot] = child
			n.child_count += 1
			return h
		}
		n256 := epoch_arena_alloc(a, Node256)
		n256.kind = .Node256
		node_copy_common_hdr(a, &n256.hdr, h)
		n256.child_count = n.child_count
		for b in 0 ..< 256 {
			slot := n.index[b]
			if slot != 0xff {
				n256.children[b] = n.children[slot]
			}
		}
		return node_insert_child(a, &n256.hdr, r, child)

	case .Node256:
		if u32(r) >= 256 {
			n := (^Node256)(h)
			nw := epoch_arena_alloc(a, Node_Wide)
			nw.kind = .Node_Wide
			node_copy_common_hdr(a, &nw.hdr, h)
			cap_w := int(n.child_count) + 16
			nw.keys = epoch_arena_alloc_slice(a, rune, cap_w)
			nw.children = epoch_arena_alloc_slice(a, Node_Ref, cap_w)
			w := 0
			for b in 0 ..< 256 {
				if n.children[b] != 0 {
					nw.keys[w] = rune(b)
					nw.children[w] = n.children[b]
					w += 1
				}
			}
			nw.child_count = u16(w)
			return node_insert_child(a, &nw.hdr, r, child)
		}
		n := (^Node256)(h)
		n.children[u32(r)] = child
		n.child_count += 1
		return h

	case .Node_Wide:
		n := (^Node_Wide)(h)
		cnt := int(n.child_count)
		if cnt >= len(n.keys) {
			new_cap := max(32, len(n.keys) * 2)
			nkeys := epoch_arena_alloc_slice(a, rune, new_cap)
			nch := epoch_arena_alloc_slice(a, Node_Ref, new_cap)
			copy(nkeys[:cnt], n.keys[:cnt])
			copy(nch[:cnt], n.children[:cnt])
			n.keys = nkeys
			n.children = nch
		}
		pos := cnt
		for pos > 0 && n.keys[pos - 1] > r {
			n.keys[pos] = n.keys[pos - 1]
			n.children[pos] = n.children[pos - 1]
			pos -= 1
		}
		n.keys[pos] = r
		n.children[pos] = child
		n.child_count += 1
		return h

	case .Leaf_Slab:
	}
	return h
}

node_remove_child :: proc(h: ^Node_Header, r: rune) {
	switch h.kind {
	case .Node4:
		n := (^Node4)(h)
		for i in 0 ..< int(n.child_count) {
			if n.keys[i] == r {
				for j := i; j + 1 < int(n.child_count); j += 1 {
					n.keys[j] = n.keys[j + 1]
					n.children[j] = n.children[j + 1]
				}
				n.child_count -= 1
				n.children[int(n.child_count)] = 0
				return
			}
		}
	case .Node16:
		n := (^Node16)(h)
		for i in 0 ..< int(n.child_count) {
			if n.keys[i] == r {
				for j := i; j + 1 < int(n.child_count); j += 1 {
					n.keys[j] = n.keys[j + 1]
					n.tags[j] = n.tags[j + 1]
					n.children[j] = n.children[j + 1]
				}
				n.child_count -= 1
				n.children[int(n.child_count)] = 0
				return
			}
		}
	case .Node48:
		if u32(r) < 256 {
			n := (^Node48)(h)
			slot := n.index[u32(r)]
			if slot != 0xff {
				n.index[u32(r)] = 0xff
				n.children[slot] = 0
				n.child_count -= 1
			}
		}
	case .Node256:
		if u32(r) < 256 {
			n := (^Node256)(h)
			if n.children[u32(r)] != 0 {
				n.children[u32(r)] = 0
				n.child_count -= 1
			}
		}
	case .Node_Wide:
		n := (^Node_Wide)(h)
		cnt := int(n.child_count)
		for i in 0 ..< cnt {
			if n.keys[i] == r {
				for j := i; j + 1 < cnt; j += 1 {
					n.keys[j] = n.keys[j + 1]
					n.children[j] = n.children[j + 1]
				}
				n.child_count -= 1
				n.children[cnt - 1] = 0
				return
			}
		}
	case .Leaf_Slab:
	}
}

node_first_child :: proc "contextless" (h: ^Node_Header) -> (rune, Node_Ref) {
	switch h.kind {
	case .Node4:     n := (^Node4)(h);     return n.keys[0], n.children[0]
	case .Node16:    n := (^Node16)(h);    return n.keys[0], n.children[0]
	case .Node_Wide: n := (^Node_Wide)(h); return n.keys[0], n.children[0]
	case .Node48:
		n := (^Node48)(h)
		for b in 0 ..< 256 {
			slot := n.index[b]
			if slot != 0xff { return rune(b), n.children[slot] }
		}
	case .Node256:
		n := (^Node256)(h)
		for b in 0 ..< 256 {
			if n.children[b] != 0 { return rune(b), n.children[b] }
		}
	case .Leaf_Slab:
	}
	return 0, 0
}

// One-way sound internal/leaf summary pruning:
// checks min_len, max_len, and forward (q.mask &~ char_mask_or) ONLY (never reverse check on internal nodes!).
subtree_may_match :: #force_inline proc "contextless" (ref: Node_Ref, q: ^Query_Compiled) -> bool {
	if ref == 0 { return false }
	k := int(q.radius)
	q_len := int(q.len)
	min_l, max_l: int
	mor: u64
	if node_is_leaf(ref) {
		s := as_leaf(ref)
		if s.count == 0 { return false }
		min_l, max_l, mor = int(s.min_len), int(s.max_len), s.char_mask_or
	} else {
		h := as_header(ref)
		min_l, max_l, mor = int(h.min_len), int(h.max_len), h.char_mask_or
	}
	if max_l + k < q_len || min_l > q_len + k { return false }
	if q_len == 0 { return min_l <= k }
	k_fwd := k - max(0, min_l - q_len)
	if k_fwd < 0 { return false }
	return int(bits.count_ones(q.mask &~ mor)) <= k_fwd
}

// ---- Exact Lookup on Immutable Snapshot ----

art_get_ref :: proc(root: Node_Ref, key: []rune) -> (u64, bool) {
	ref := root
	depth := 0
	for ref != 0 {
		if node_is_leaf(ref) {
			slab := as_leaf(ref)
			suf := key[depth:]
			lo := 0
			hi := int(slab.count)
			for lo < hi {
				mid := lo + ((hi - lo) >> 1)
				slot := slab.sorted_order[mid]
				cmp := slab_cmp_slot_suffix(slab, slot, suf)
				if cmp == 0 {
					return slab.values[slot], true
				}
				if cmp < 0 { lo = mid + 1 } else { hi = mid }
			}
			return 0, false
		}
		h := as_header(ref)
		plen := int(h.prefix_len)
		if depth + plen > len(key) {
			return 0, false
		}
		for i in 0 ..< plen {
			if node_prefix_at(h, i) != key[depth + i] {
				return 0, false
			}
		}
		depth += plen
		if depth == len(key) {
			if h.has_terminal {
				return h.terminal_val, true
			}
			return 0, false
		}
		ref = node_find_child(h, key[depth])
		depth += 1
	}
	return 0, false
}

// ---- Sorted ART Leaf Operations (CoW into Per-Epoch Arena) ----

slab_sorted_find :: proc "contextless" (slab: ^Slab_64, suffix: []rune) -> (pos: int, found: bool) {
	lo := 0
	hi := int(slab.count)
	for lo < hi {
		mid := lo + ((hi - lo) >> 1)
		cmp := slab_cmp_slot_suffix(slab, slab.sorted_order[mid], suffix)
		if cmp == 0 { return mid, true }
		if cmp < 0 { lo = mid + 1 } else { hi = mid }
	}
	return lo, false
}

slab_extract_suffix :: proc(slab: ^Slab_64, slot: u8, out: ^[dynamic]rune) {
	clear(out)
	slen := int(slab.lens[slot]) - int(slab.prefix_len)
	off := int(slab.offsets[slot])
	w := slab.width
	for i in 0 ..< slen {
		append(out, slab_scalar_at(slab.scalars, w, off + i))
	}
}

slab_tx_append :: proc(
	a:           ^Epoch_Arena,
	old_slab:    ^Slab_64,
	prefix_len:  u16,
	full_key:    []rune,
	value:       u64,
	key_mask:    u64,
	region_mask: u32,
	tx_epoch:    u64,
) -> ^Slab_64 {
	in_place := old_slab.created_epoch == tx_epoch
	ns: ^Slab_64
	if in_place {
		ns = old_slab
	} else {
		ns = epoch_arena_alloc(a, Slab_64)
		ns^ = old_slab^
		ns.created_epoch = tx_epoch
	}
	ns.prefix_len = prefix_len
	ns.region_mask |= region_mask

	suf := full_key[int(prefix_len):]
	old_w := ns.width
	new_w := max(old_w, min_scalar_width_for_runes(suf))
	pos, found := slab_sorted_find(ns, suf)
	if found {
		slot := ns.sorted_order[pos]
		ns.values[slot] = value
		return ns
	}

	cnt := int(ns.count)
	slot := u8(cnt)
	need_scalars := int(ns.used_scalars) + len(suf)
	stride := 1 << uint(new_w)
	if new_w != old_w {
		alloc_sc := max(need_scalars * 2, SLAB_CAP * max(len(suf), 8))
		buf := epoch_arena_alloc_slice(a, u8, alloc_sc * stride)
		tmp := make([dynamic]rune, 0, 32)
		defer delete(tmp)
		cursor := u32(0)
		for i in 0 ..< cnt {
			slab_extract_suffix(ns, u8(i), &tmp)
			ns.offsets[i] = cursor
			slab_write_scalars(buf, new_w, cursor, tmp[:])
			cursor += u32(len(tmp))
		}
		ns.scalars = buf
		ns.used_scalars = cursor
		ns.width = new_w
	} else if !in_place || need_scalars * stride > len(ns.scalars) {
		alloc_sc := max(need_scalars * 2, SLAB_CAP * max(len(suf), 8))
		buf := epoch_arena_alloc_slice(a, u8, alloc_sc * stride)
		used_bytes := int(ns.used_scalars) * stride
		if used_bytes > 0 {
			copy(buf[:used_bytes], ns.scalars[:used_bytes])
		}
		ns.scalars = buf
	}

	ns.offsets[slot] = ns.used_scalars
	ns.lens[slot] = u16(len(full_key))
	ns.values[slot] = value
	if len(suf) > 0 {
		slab_write_scalars(ns.scalars, new_w, ns.used_scalars, suf)
		ns.used_scalars += u32(len(suf))
	}
	for j := cnt; j > pos; j -= 1 {
		ns.sorted_order[j] = ns.sorted_order[j - 1]
	}
	ns.sorted_order[pos] = slot
	slab_set_slot_plane(ns, slot, key_mask)
	ns.count = u8(cnt + 1)
	if ns.count == 1 {
		ns.min_len = u16(len(full_key))
		ns.max_len = u16(len(full_key))
		ns.char_mask_or = key_mask
	} else {
		if u16(len(full_key)) < ns.min_len { ns.min_len = u16(len(full_key)) }
		if u16(len(full_key)) > ns.max_len { ns.max_len = u16(len(full_key)) }
		ns.char_mask_or |= key_mask
	}
	return ns
}

slab_tx_remove :: proc(a: ^Epoch_Arena, old_slab: ^Slab_64, pos: int, tx_epoch: u64) -> ^Slab_64 {
	cnt := int(old_slab.count)
	slot := old_slab.sorted_order[pos]
	last := u8(cnt - 1)

	ns: ^Slab_64
	if old_slab.created_epoch == tx_epoch {
		ns = old_slab
	} else {
		ns = epoch_arena_alloc(a, Slab_64)
		ns^ = old_slab^
		ns.created_epoch = tx_epoch
		ns.scalars = old_slab.scalars
	}

	for j := pos; j + 1 < cnt; j += 1 {
		ns.sorted_order[j] = ns.sorted_order[j + 1]
	}
	ns.sorted_order[cnt - 1] = 0

	slab_swap_remove_planes(ns, slot)
	if slot != last {
		for j in 0 ..< int(ns.count) {
			if ns.sorted_order[j] == last {
				ns.sorted_order[j] = slot
				break
			}
		}
	}
	return ns
}

slab_split_with_insert :: proc(
	a:           ^Epoch_Arena,
	old_slab:    ^Slab_64,
	full_prefix: []rune,
	new_key:     []rune,
	new_val:     u64,
	key_mask:    u64,
	new_region:  u32,
	tx_epoch:    u64,
) -> Node_Ref {
	depth := int(old_slab.prefix_len)
	Entry :: struct {
		full_k: []rune,
		val:    u64,
		mask:   u64,
		is_new: bool,
	}
	entries := make([dynamic]Entry, 0, SLAB_CAP + 1)
	defer {
		for e in entries { delete(e.full_k) }
		delete(entries)
	}

	tmp := make([dynamic]rune, 0, 32)
	defer delete(tmp)
	for i in 0 ..< int(old_slab.count) {
		slot := old_slab.sorted_order[i]
		slab_extract_suffix(old_slab, slot, &tmp)
		fk := make([]rune, len(full_prefix) + len(tmp))
		copy(fk[:len(full_prefix)], full_prefix)
		copy(fk[len(full_prefix):], tmp[:])
		append(&entries, Entry{full_k = fk, val = old_slab.values[slot], mask = old_slab.row_masks[slot], is_new = false})
	}
	nk := make([]rune, len(new_key))
	copy(nk, new_key)
	append(&entries, Entry{full_k = nk, val = new_val, mask = key_mask, is_new = true})

	min_total := len(entries[0].full_k)
	for e in entries {
		if len(e.full_k) < min_total { min_total = len(e.full_k) }
	}
	lcp := 0
	for depth + lcp < min_total {
		ch := entries[0].full_k[depth + lcp]
		same := true
		for i in 1 ..< len(entries) {
			if entries[i].full_k[depth + lcp] != ch {
				same = false
				break
			}
		}
		if !same { break }
		lcp += 1
	}

	split_depth := depth + lcp
	new_node := epoch_arena_alloc(a, Node4)
	new_node.kind = .Node4
	new_node.created_epoch = tx_epoch
	node_set_prefix(a, &new_node.hdr, entries[0].full_k[depth : split_depth])

	Branch_Group :: struct {
		edge:  rune,
		items: [dynamic]int,
	}
	groups := make([dynamic]Branch_Group)
	defer {
		for &g in groups { delete(g.items) }
		delete(groups)
	}

	for e, idx in entries {
		if len(e.full_k) == split_depth {
			new_node.has_terminal = true
			new_node.terminal_val = e.val
			new_node.terminal_region = new_region if e.is_new else old_slab.region_mask
			continue
		}
		ch := e.full_k[split_depth]
		placed := false
		for &g in groups {
			if g.edge == ch {
				append(&g.items, idx)
				placed = true
				break
			}
		}
		if !placed {
			bg := Branch_Group{edge = ch, items = make([dynamic]int, 0, 8)}
			append(&bg.items, idx)
			append(&groups, bg)
		}
	}

	cur_hdr := &new_node.hdr
	child_depth := split_depth + 1
	for g in groups {
		cs := epoch_arena_alloc(a, Slab_64)
		cs.created_epoch = tx_epoch
		cs.prefix_len = u16(child_depth)
		w := Scalar_Width.U8
		tot_sc := 0
		g_reg := u32(0)
		for idx in g.items {
			e := entries[idx]
			suf := e.full_k[child_depth:]
			tot_sc += len(suf)
			w = max(w, min_scalar_width_for_runes(suf))
			g_reg |= new_region if e.is_new else old_slab.region_mask
		}
		cs.width = w
		cs.region_mask = g_reg
		alloc_sc := max(tot_sc * 2, SLAB_CAP * 8)
		sc_bytes := alloc_sc * (1 << uint(w))
		cs.scalars = epoch_arena_alloc_slice(a, u8, sc_bytes)
		for idx, slot in g.items {
			e := entries[idx]
			suf := e.full_k[child_depth:]
			cs.offsets[slot] = cs.used_scalars
			cs.lens[slot] = u16(len(e.full_k))
			cs.values[slot] = e.val
			if len(suf) > 0 {
				slab_write_scalars(cs.scalars, w, cs.used_scalars, suf)
				cs.used_scalars += u32(len(suf))
			}
			slab_set_slot_plane(cs, u8(slot), e.mask)
			pos := slot
			for pos > 0 && slab_cmp_slot_suffix(cs, cs.sorted_order[pos - 1], suf) > 0 {
				cs.sorted_order[pos] = cs.sorted_order[pos - 1]
				pos -= 1
			}
			cs.sorted_order[pos] = u8(slot)
			cs.count += 1
		}
		slab_recompute_summary(cs)
		cur_hdr = node_insert_child(a, cur_hdr, g.edge, make_leaf_ref(cs))
	}

	node_recompute_summary(cur_hdr, entries[0].full_k[:split_depth])
	return make_int_ref(cur_hdr)
}

art_insert_rec :: proc(
	a:           ^Epoch_Arena,
	ref:         Node_Ref,
	key:         []rune,
	val:         u64,
	key_mask:    u64,
	region_mask: u32,
	depth:       int,
	tx_epoch:    u64,
	inserted:    ^bool,
) -> Node_Ref {
	if ref == 0 {
		inserted^ = true
		cs := epoch_arena_alloc(a, Slab_64)
		cs.created_epoch = tx_epoch
		cs.prefix_len = u16(depth)
		cs.region_mask = region_mask
		suf := key[depth:]
		w := min_scalar_width_for_runes(suf)
		cs.width = w
		alloc_sc := max(len(suf) * 2, SLAB_CAP * max(len(suf), 8))
		sc_bytes := alloc_sc * (1 << uint(w))
		cs.scalars = epoch_arena_alloc_slice(a, u8, sc_bytes)
		cs.offsets[0] = 0
		cs.lens[0] = u16(len(key))
		cs.values[0] = val
		if len(suf) > 0 {
			slab_write_scalars(cs.scalars, w, 0, suf)
			cs.used_scalars = u32(len(suf))
		}
		cs.sorted_order[0] = 0
		cs.count = 1
		slab_set_slot_plane(cs, 0, key_mask)
		cs.min_len = u16(len(key))
		cs.max_len = u16(len(key))
		cs.char_mask_or = key_mask
		return make_leaf_ref(cs)
	}

	if node_is_leaf(ref) {
		slab := as_leaf(ref)
		suf := key[depth:]
		_, found := slab_sorted_find(slab, suf)
		if found || int(slab.count) < SLAB_CAP {
			if !found { inserted^ = true }
			return make_leaf_ref(slab_tx_append(a, slab, u16(depth), key, val, key_mask, region_mask, tx_epoch))
		}
		inserted^ = true
		return slab_split_with_insert(a, slab, key[:depth], key, val, key_mask, region_mask, tx_epoch)
	}

	old_h := as_header(ref)
	plen := int(old_h.prefix_len)
	mismatch := 0
	for mismatch < plen && depth + mismatch < len(key) {
		if node_prefix_at(old_h, mismatch) != key[depth + mismatch] { break }
		mismatch += 1
	}

	if mismatch < plen {
		inserted^ = true
		split_n := epoch_arena_alloc(a, Node4)
		split_n.kind = .Node4
		split_n.created_epoch = tx_epoch
		node_set_prefix(a, &split_n.hdr, key[depth : depth + mismatch])

		old_edge := node_prefix_at(old_h, mismatch)
		old_clone := node_clone_for_tx(a, old_h, tx_epoch)
		rem_start := mismatch + 1
		if rem_start <= plen {
			rem_runes := make([]rune, plen - rem_start)
			defer delete(rem_runes)
			for i in rem_start ..< plen {
				rem_runes[i - rem_start] = node_prefix_at(old_clone, i)
			}
			node_set_prefix(a, old_clone, rem_runes)
		}
		cur_hdr := node_insert_child(a, &split_n.hdr, old_edge, make_int_ref(old_clone))

		if depth + mismatch == len(key) {
			cur_hdr.has_terminal = true
			cur_hdr.terminal_val = val
			cur_hdr.terminal_region = region_mask
		} else {
			new_leaf := art_insert_rec(a, 0, key, val, key_mask, region_mask, depth + mismatch + 1, tx_epoch, inserted)
			cur_hdr = node_insert_child(a, cur_hdr, key[depth + mismatch], new_leaf)
		}
		node_recompute_summary(cur_hdr, key[:depth + mismatch])
		return make_int_ref(cur_hdr)
	}

	new_h := node_clone_for_tx(a, old_h, tx_epoch)
	next_depth := depth + plen
	klen := u16(len(key))
	if next_depth == len(key) {
		if !new_h.has_terminal { inserted^ = true }
		new_h.has_terminal = true
		new_h.terminal_val = val
		new_h.terminal_region |= region_mask
		if klen < new_h.min_len { new_h.min_len = klen }
		if klen > new_h.max_len { new_h.max_len = klen }
		new_h.char_mask_or |= key_mask
		new_h.region_mask |= region_mask
		return make_int_ref(new_h)
	}

	edge := key[next_depth]
	child := node_find_child(new_h, edge)
	if child == 0 {
		new_child := art_insert_rec(a, 0, key, val, key_mask, region_mask, next_depth + 1, tx_epoch, inserted)
		new_h = node_insert_child(a, new_h, edge, new_child)
	} else {
		new_child := art_insert_rec(a, child, key, val, key_mask, region_mask, next_depth + 1, tx_epoch, inserted)
		if new_child != child {
			node_replace_child(new_h, edge, new_child)
		}
	}
	if klen < new_h.min_len { new_h.min_len = klen }
	if klen > new_h.max_len { new_h.max_len = klen }
	new_h.char_mask_or |= key_mask
	new_h.region_mask |= region_mask
	return make_int_ref(new_h)
}

art_delete_rec :: proc(
	a:        ^Epoch_Arena,
	ref:      Node_Ref,
	key:      []rune,
	depth:    int,
	tx_epoch: u64,
	removed:  ^bool,
) -> Node_Ref {
	if ref == 0 { return 0 }
	if node_is_leaf(ref) {
		slab := as_leaf(ref)
		pos, found := slab_sorted_find(slab, key[depth:])
		if !found { return ref }
		removed^ = true
		if slab.count == 1 { return 0 }
		return make_leaf_ref(slab_tx_remove(a, slab, pos, tx_epoch))
	}

	old_h := as_header(ref)
	plen := int(old_h.prefix_len)
	if depth + plen > len(key) { return ref }
	for i in 0 ..< plen {
		if node_prefix_at(old_h, i) != key[depth + i] { return ref }
	}
	next_depth := depth + plen

	if next_depth == len(key) {
		if !old_h.has_terminal { return ref }
		removed^ = true
		if old_h.child_count == 0 { return 0 }
		new_h := node_clone_for_tx(a, old_h, tx_epoch)
		new_h.has_terminal = false
		new_h.terminal_val = 0
		new_h.terminal_region = 0
		if new_h.child_count == 1 {
			edge, only_child := node_first_child(new_h)
			if !node_is_leaf(only_child) {
				ch := node_clone_for_tx(a, as_header(only_child), tx_epoch)
				merged := make([]rune, int(new_h.prefix_len) + 1 + int(ch.prefix_len))
				defer delete(merged)
				for i in 0 ..< int(new_h.prefix_len) { merged[i] = node_prefix_at(new_h, i) }
				merged[int(new_h.prefix_len)] = edge
				for i in 0 ..< int(ch.prefix_len) { merged[int(new_h.prefix_len) + 1 + i] = node_prefix_at(ch, i) }
				node_set_prefix(a, ch, merged)
				return make_int_ref(ch)
			}
		}
		node_recompute_summary(new_h, key[:next_depth])
		return make_int_ref(new_h)
	}

	edge := key[next_depth]
	old_child := node_find_child(old_h, edge)
	if old_child == 0 { return ref }

	new_child := art_delete_rec(a, old_child, key, next_depth + 1, tx_epoch, removed)
	if !removed^ { return ref }

	new_h := node_clone_for_tx(a, old_h, tx_epoch)
	if new_child == 0 {
		node_remove_child(new_h, edge)
		if new_h.child_count == 0 && !new_h.has_terminal {
			return 0
		}
		if new_h.child_count == 1 && !new_h.has_terminal {
			rem_edge, only_child := node_first_child(new_h)
			if !node_is_leaf(only_child) {
				ch := node_clone_for_tx(a, as_header(only_child), tx_epoch)
				merged := make([]rune, int(new_h.prefix_len) + 1 + int(ch.prefix_len))
				defer delete(merged)
				for i in 0 ..< int(new_h.prefix_len) { merged[i] = node_prefix_at(new_h, i) }
				merged[int(new_h.prefix_len)] = rem_edge
				for i in 0 ..< int(ch.prefix_len) { merged[int(new_h.prefix_len) + 1 + i] = node_prefix_at(ch, i) }
				node_set_prefix(a, ch, merged)
				return make_int_ref(ch)
			}
		}
	} else if new_child != old_child {
		node_replace_child(new_h, edge, new_child)
	}
	node_recompute_summary(new_h, key[:next_depth])
	return make_int_ref(new_h)
}

art_clone_live :: proc(a: ^Epoch_Arena, ref: Node_Ref) -> Node_Ref {
	if ref == 0 { return 0 }
	if node_is_leaf(ref) {
		old_s := as_leaf(ref)
		ns := epoch_arena_alloc(a, Slab_64)
		ns^ = old_s^
		ns.created_epoch = 0
		used_bytes := int(old_s.used_scalars) * (1 << uint(old_s.width))
		alloc_bytes := max(used_bytes, 32)
		buf := epoch_arena_alloc_slice(a, u8, alloc_bytes)
		if used_bytes > 0 {
			copy(buf[:used_bytes], old_s.scalars[:used_bytes])
		}
		ns.scalars = buf
		return make_leaf_ref(ns)
	}
	old_h := as_header(ref)
	nh := node_clone(a, old_h)
	nh.created_epoch = 0
	switch nh.kind {
	case .Node4:
		n := (^Node4)(nh)
		for i in 0 ..< int(n.child_count) { n.children[i] = art_clone_live(a, n.children[i]) }
	case .Node16:
		n := (^Node16)(nh)
		for i in 0 ..< int(n.child_count) { n.children[i] = art_clone_live(a, n.children[i]) }
	case .Node48:
		n := (^Node48)(nh)
		for i in 0 ..< 48 {
			if n.children[i] != 0 { n.children[i] = art_clone_live(a, n.children[i]) }
		}
	case .Node256:
		n := (^Node256)(nh)
		for i in 0 ..< 256 {
			if n.children[i] != 0 { n.children[i] = art_clone_live(a, n.children[i]) }
		}
	case .Node_Wide:
		n := (^Node_Wide)(nh)
		for i in 0 ..< int(n.child_count) { n.children[i] = art_clone_live(a, n.children[i]) }
	case .Leaf_Slab:
	}
	return make_int_ref(nh)
}

// ---- Transactions (Atomic Commit + Genuine Rollback Arena Reclamation) ----

ART_Txn :: struct {
	tree:         ^Wavefront_ART,
	arena:        ^Epoch_Arena,
	tx_epoch:     u64,
	saved_chunks: int,
	saved_used:   int,
	saved_total:  int,
	base_root:    Node_Ref,
	work_root:    Node_Ref,
	key_count:    u64,
	bump_stat_ep: bool,
}

art_txn_begin :: proc(t: ^Wavefront_ART) -> ART_Txn {
	sync.mutex_lock(&t.write_lock)
	a := t.cur_arena
	sc := len(a.chunks)
	su := a.chunks[sc - 1].used if sc > 0 else 0
	t.next_tx_epoch += 1
	return ART_Txn{
		tree         = t,
		arena        = a,
		tx_epoch     = t.next_tx_epoch,
		saved_chunks = sc,
		saved_used   = su,
		saved_total  = a.total_allocated,
		base_root    = t.root,
		work_root    = t.root,
		key_count    = t.key_count,
	}
}

art_txn_insert :: proc(tx: ^ART_Txn, key: []rune, val: u64) {
	art_txn_insert_region(tx, key, val, 1)
}

art_txn_insert_region :: proc(tx: ^ART_Txn, key: []rune, val: u64, region_mask: u32) {
	inserted := false
	km := compute_runes_mask(key)
	tx.work_root = art_insert_rec(tx.arena, tx.work_root, key, val, km, region_mask, 0, tx.tx_epoch, &inserted)
	if inserted { tx.key_count += 1 }
}

art_txn_delete :: proc(tx: ^ART_Txn, key: []rune) -> bool {
	removed := false
	tx.work_root = art_delete_rec(tx.arena, tx.work_root, key, 0, tx.tx_epoch, &removed)
	if removed { tx.key_count -= 1 }
	return removed
}

art_txn_commit :: proc(tx: ^ART_Txn, bump_global_stat: bool = false) {
	t := tx.tree
	t.key_count = tx.key_count

	est_live := max(65_536, int(t.key_count) * 128)
	final_root := tx.work_root
	old_arena: ^Epoch_Arena = nil
	if t.cur_arena.total_allocated >= 512 * 1024 && t.cur_arena.total_allocated > est_live * 4 {
		fresh := epoch_arena_create()
		final_root = art_clone_live(fresh, tx.work_root)
		old_arena = t.cur_arena
		t.cur_arena = fresh
	}

	old_ep := sync.atomic_load_explicit(&t.global_epoch, .Relaxed)
	sync.atomic_store_explicit((^uintptr)(&t.root), uintptr(final_root), .Release)
	if bump_global_stat || tx.bump_stat_ep {
		old_se := sync.atomic_load_explicit(&t.global_stat_ep, .Relaxed)
		sync.atomic_store_explicit(&t.global_stat_ep, old_se + 1, .Release)
	}
	sync.atomic_store_explicit(&t.global_epoch, old_ep + 1, .Release)
	sync.atomic_thread_fence(.Seq_Cst)

	if old_arena != nil {
		append(&t.retired, Retired_Arena{retire_epoch = old_ep, arena = old_arena})
	}
	ebr_try_reclaim(t)
	sync.mutex_unlock(&t.write_lock)
	tx^ = {}
}

// Reclaims 100% of uncommitted transaction memory immediately (0 retention on rollback).
art_txn_rollback :: proc(tx: ^ART_Txn) {
	t := tx.tree
	a := tx.arena
	for len(a.chunks) > tx.saved_chunks {
		chunk := pop(&a.chunks)
		delete(chunk.data)
	}
	if tx.saved_chunks > 0 {
		a.chunks[tx.saved_chunks - 1].used = tx.saved_used
	}
	a.total_allocated = tx.saved_total
	ebr_try_reclaim(t)
	sync.mutex_unlock(&t.write_lock)
	tx^ = {}
}

art_insert :: proc(t: ^Wavefront_ART, key: []rune, val: u64, region_mask: u32 = 1) {
	tx := art_txn_begin(t)
	art_txn_insert_region(&tx, key, val, region_mask)
	art_txn_commit(&tx)
}

art_delete :: proc(t: ^Wavefront_ART, key: []rune) -> bool {
	tx := art_txn_begin(t)
	ok := art_txn_delete(&tx, key)
	if ok {
		art_txn_commit(&tx)
	} else {
		art_txn_rollback(&tx)
	}
	return ok
}

// ---- Ordered Range / Prefix Collection ----

cmp_runes_lex :: proc "contextless" (x, y: []rune) -> int {
	n := min(len(x), len(y))
	for i in 0 ..< n {
		if x[i] < y[i] { return -1 }
		if x[i] > y[i] { return 1 }
	}
	if len(x) < len(y) { return -1 }
	if len(x) > len(y) { return 1 }
	return 0
}

art_collect_sorted :: proc(ref: Node_Ref, out: ^[dynamic]ART_KV, buf: ^[dynamic]rune) {
	if ref == 0 { return }
	if node_is_leaf(ref) {
		slab := as_leaf(ref)
		for i in 0 ..< int(slab.count) {
			slot := slab.sorted_order[i]
			slen := int(slab.lens[slot]) - int(slab.prefix_len)
			off := int(slab.offsets[slot])
			k := make([]rune, len(buf^) + slen)
			copy(k[:len(buf^)], buf[:])
			for j in 0 ..< slen {
				k[len(buf^) + j] = slab_scalar_at(slab.scalars, slab.width, off + j)
			}
			append(out, ART_KV{key = k, value = slab.values[slot]})
		}
		return
	}
	h := as_header(ref)
	base_len := len(buf^)
	for i in 0 ..< int(h.prefix_len) {
		append(buf, node_prefix_at(h, i))
	}
	if h.has_terminal {
		k := make([]rune, len(buf^))
		copy(k, buf[:])
		append(out, ART_KV{key = k, value = h.terminal_val})
	}
	switch h.kind {
	case .Node4:
		n := (^Node4)(h)
		for i in 0 ..< int(n.child_count) {
			append(buf, n.keys[i])
			art_collect_sorted(n.children[i], out, buf)
			resize(buf, len(buf^) - 1)
		}
	case .Node16:
		n := (^Node16)(h)
		for i in 0 ..< int(n.child_count) {
			append(buf, n.keys[i])
			art_collect_sorted(n.children[i], out, buf)
			resize(buf, len(buf^) - 1)
		}
	case .Node48:
		n := (^Node48)(h)
		for b in 0 ..< 256 {
			slot := n.index[b]
			if slot != 0xff {
				append(buf, rune(b))
				art_collect_sorted(n.children[slot], out, buf)
				resize(buf, len(buf^) - 1)
			}
		}
	case .Node256:
		n := (^Node256)(h)
		for b in 0 ..< 256 {
			if n.children[b] != 0 {
				append(buf, rune(b))
				art_collect_sorted(n.children[b], out, buf)
				resize(buf, len(buf^) - 1)
			}
		}
	case .Node_Wide:
		n := (^Node_Wide)(h)
		for i in 0 ..< int(n.child_count) {
			append(buf, n.keys[i])
			art_collect_sorted(n.children[i], out, buf)
			resize(buf, len(buf^) - 1)
		}
	case .Leaf_Slab:
	}
	resize(buf, base_len)
}

// Fast allocation-free prefix count/checksum (for benchmarks and prefix queries).
art_prefix_scan :: proc(root: Node_Ref, prefix: []rune, limit: int = 0) -> (count: int, checksum: u64) {
	ref := root
	depth := 0
	for ref != 0 {
		if node_is_leaf(ref) {
			slab := as_leaf(ref)
			rem := prefix[depth:]
			for i in 0 ..< int(slab.count) {
				slot := slab.sorted_order[i]
				slen := int(slab.lens[slot]) - int(slab.prefix_len)
				if slen < len(rem) { continue }
				off := int(slab.offsets[slot])
				match := true
				for j in 0 ..< len(rem) {
					if slab_scalar_at(slab.scalars, slab.width, off + j) != rem[j] {
						match = false
						break
					}
				}
				if match {
					count += 1
					checksum ~= slab.values[slot]
					if limit > 0 && count >= limit { return }
				}
			}
			return
		}
		h := as_header(ref)
		plen := int(h.prefix_len)
		cmp_n := min(plen, len(prefix) - depth)
		for i in 0 ..< cmp_n {
			if node_prefix_at(h, i) != prefix[depth + i] {
				return
			}
		}
		depth += plen
		if depth >= len(prefix) {
			return art_count_subtree(ref, count, checksum, limit)
		}
		ref = node_find_child(h, prefix[depth])
		depth += 1
	}
	return
}

art_count_subtree :: proc(ref: Node_Ref, cur_cnt: int, cur_chk: u64, limit: int) -> (count: int, checksum: u64) {
	count = cur_cnt
	checksum = cur_chk
	if ref == 0 || (limit > 0 && count >= limit) { return }
	if node_is_leaf(ref) {
		slab := as_leaf(ref)
		for i in 0 ..< int(slab.count) {
			slot := slab.sorted_order[i]
			count += 1
			checksum ~= slab.values[slot]
			if limit > 0 && count >= limit { return }
		}
		return
	}
	h := as_header(ref)
	if h.has_terminal {
		count += 1
		checksum ~= h.terminal_val
		if limit > 0 && count >= limit { return }
	}
	switch h.kind {
	case .Node4:
		n := (^Node4)(h)
		for i in 0 ..< int(n.child_count) {
			count, checksum = art_count_subtree(n.children[i], count, checksum, limit)
			if limit > 0 && count >= limit { return }
		}
	case .Node16:
		n := (^Node16)(h)
		for i in 0 ..< int(n.child_count) {
			count, checksum = art_count_subtree(n.children[i], count, checksum, limit)
			if limit > 0 && count >= limit { return }
		}
	case .Node48:
		n := (^Node48)(h)
		for b in 0 ..< 256 {
			slot := n.index[b]
			if slot != 0xff {
				count, checksum = art_count_subtree(n.children[slot], count, checksum, limit)
				if limit > 0 && count >= limit { return }
			}
		}
	case .Node256:
		n := (^Node256)(h)
		for b in 0 ..< 256 {
			if n.children[b] != 0 {
				count, checksum = art_count_subtree(n.children[b], count, checksum, limit)
				if limit > 0 && count >= limit { return }
			}
		}
	case .Node_Wide:
		n := (^Node_Wide)(h)
		for i in 0 ..< int(n.child_count) {
			count, checksum = art_count_subtree(n.children[i], count, checksum, limit)
			if limit > 0 && count >= limit { return }
		}
	case .Leaf_Slab:
	}
	return
}

// Ordered inclusive range scan [lo_key, hi_key] returning count and checksum (for benchmarks).
art_range_scan :: proc(root: Node_Ref, lo_key, hi_key: []rune, limit: int = 0) -> (count: int, checksum: u64) {
	pbuf := make([dynamic]rune, 0, 32)
	defer delete(pbuf)
	rec :: proc(ref: Node_Ref, lo_key, hi_key: []rune, pbuf: ^[dynamic]rune, count: ^int, checksum: ^u64, limit: int) {
		if ref == 0 || (limit > 0 && count^ >= limit) { return }
		if node_is_leaf(ref) {
			slab := as_leaf(ref)
			for i in 0 ..< int(slab.count) {
				slot := slab.sorted_order[i]
				slen := int(slab.lens[slot]) - int(slab.prefix_len)
				off := int(slab.offsets[slot])
				base := len(pbuf^)
				for j in 0 ..< slen {
					append(pbuf, slab_scalar_at(slab.scalars, slab.width, off + j))
				}
				c_lo := cmp_runes_lex(pbuf[:], lo_key)
				c_hi := cmp_runes_lex(pbuf[:], hi_key)
				resize(pbuf, base)
				if c_hi > 0 { return }
				if c_lo >= 0 {
					count^ += 1
					checksum^ ~= slab.values[slot]
					if limit > 0 && count^ >= limit { return }
				}
			}
			return
		}
		h := as_header(ref)
		base := len(pbuf^)
		for i in 0 ..< int(h.prefix_len) {
			append(pbuf, node_prefix_at(h, i))
		}
		// Prune subtree if prefix strictly precedes lo_key or exceeds hi_key.
		cmp_lo_pfx := cmp_runes_lex(pbuf[:min(len(pbuf^), len(lo_key))], lo_key[:min(len(pbuf^), len(lo_key))])
		if cmp_lo_pfx < 0 {
			resize(pbuf, base)
			return
		}
		cmp_hi_pfx := cmp_runes_lex(pbuf[:min(len(pbuf^), len(hi_key))], hi_key[:min(len(pbuf^), len(hi_key))])
		if cmp_hi_pfx > 0 {
			resize(pbuf, base)
			return
		}
		if h.has_terminal {
			if cmp_runes_lex(pbuf[:], lo_key) >= 0 && cmp_runes_lex(pbuf[:], hi_key) <= 0 {
				count^ += 1
				checksum^ ~= h.terminal_val
				if limit > 0 && count^ >= limit {
					resize(pbuf, base)
					return
				}
			}
		}
		step_child :: proc(edge: rune, ch: Node_Ref, lo_key, hi_key: []rune, pbuf: ^[dynamic]rune, count: ^int, checksum: ^u64, limit: int) {
			append(pbuf, edge)
			rec(ch, lo_key, hi_key, pbuf, count, checksum, limit)
			resize(pbuf, len(pbuf^) - 1)
		}
		switch h.kind {
		case .Node4:
			n := (^Node4)(h)
			for i in 0 ..< int(n.child_count) {
				step_child(n.keys[i], n.children[i], lo_key, hi_key, pbuf, count, checksum, limit)
				if limit > 0 && count^ >= limit { break }
			}
		case .Node16:
			n := (^Node16)(h)
			for i in 0 ..< int(n.child_count) {
				step_child(n.keys[i], n.children[i], lo_key, hi_key, pbuf, count, checksum, limit)
				if limit > 0 && count^ >= limit { break }
			}
		case .Node48:
			n := (^Node48)(h)
			for b in 0 ..< 256 {
				slot := n.index[b]
				if slot != 0xff {
					step_child(rune(b), n.children[slot], lo_key, hi_key, pbuf, count, checksum, limit)
					if limit > 0 && count^ >= limit { break }
				}
			}
		case .Node256:
			n := (^Node256)(h)
			for b in 0 ..< 256 {
				if n.children[b] != 0 {
					step_child(rune(b), n.children[b], lo_key, hi_key, pbuf, count, checksum, limit)
					if limit > 0 && count^ >= limit { break }
				}
			}
		case .Node_Wide:
			n := (^Node_Wide)(h)
			for i in 0 ..< int(n.child_count) {
				step_child(n.keys[i], n.children[i], lo_key, hi_key, pbuf, count, checksum, limit)
				if limit > 0 && count^ >= limit { break }
			}
		case .Leaf_Slab:
		}
		resize(pbuf, base)
	}
	rec(root, lo_key, hi_key, &pbuf, &count, &checksum, limit)
	return
}

// ---- Streaming O(Delta log N) Structural Diff_Iter ----

diff_collect_children :: proc(h: ^Node_Header) -> []Diff_Edge_Child {
	out := make([dynamic]Diff_Edge_Child, 0, int(h.child_count))
	switch h.kind {
	case .Node4:
		n := (^Node4)(h)
		for i in 0 ..< int(n.child_count) { append(&out, Diff_Edge_Child{n.keys[i], n.children[i]}) }
	case .Node16:
		n := (^Node16)(h)
		for i in 0 ..< int(n.child_count) { append(&out, Diff_Edge_Child{n.keys[i], n.children[i]}) }
	case .Node48:
		n := (^Node48)(h)
		for c in 0 ..< 256 {
			s := n.index[c]
			if s != 0xff { append(&out, Diff_Edge_Child{rune(c), n.children[s]}) }
		}
	case .Node256:
		n := (^Node256)(h)
		for c in 0 ..< 256 {
			if n.children[c] != 0 { append(&out, Diff_Edge_Child{rune(c), n.children[c]}) }
		}
	case .Node_Wide:
		n := (^Node_Wide)(h)
		for i in 0 ..< int(n.child_count) { append(&out, Diff_Edge_Child{n.keys[i], n.children[i]}) }
	case .Leaf_Slab:
	}
	return out[:]
}

diff_iter_init :: proc(it: ^Diff_Iter, old_root, new_root: Node_Ref) {
	it.stack = make([dynamic]Diff_Frame, 0, 32)
	it.pfx = make([dynamic]rune, 0, 32)
	it.skipped_subtrees = 0
	it.finished = false
	append(&it.stack, Diff_Frame{kind = .Pair, a = old_root, b = new_root, depth = 0})
}

diff_frame_free_unconsumed :: proc(f: ^Diff_Frame) {
	if f.ca != nil { delete(f.ca); f.ca = nil }
	if f.cb != nil { delete(f.cb); f.cb = nil }
	if f.kva != nil {
		for idx in f.ia ..< len(f.kva) { delete(f.kva[idx].key) }
		delete(f.kva)
		f.kva = nil
	}
	if f.kvb != nil {
		for idx in f.ib ..< len(f.kvb) { delete(f.kvb[idx].key) }
		delete(f.kvb)
		f.kvb = nil
	}
}

diff_iter_destroy :: proc(it: ^Diff_Iter) {
	for i in 0 ..< len(it.stack) {
		diff_frame_free_unconsumed(&it.stack[i])
	}
	delete(it.stack)
	delete(it.pfx)
	it^ = {}
}

diff_iter_next :: proc(it: ^Diff_Iter) -> (entry: Diff_Entry, ok: bool) {
	if it.finished { return {}, false }

	make_full_key_from_slab :: proc(pfx: []rune, slab: ^Slab_64, slot: u8) -> []rune {
		slen := int(slab.lens[slot]) - int(slab.prefix_len)
		off := int(slab.offsets[slot])
		k := make([]rune, len(pfx) + slen)
		copy(k[:len(pfx)], pfx)
		for j in 0 ..< slen {
			k[len(pfx) + j] = slab_scalar_at(slab.scalars, slab.width, off + j)
		}
		return k
	}

	for len(it.stack) > 0 {
		top_idx := len(it.stack) - 1
		f := &it.stack[top_idx]

		switch f.kind {
		case .Restore_Prefix:
			tlen := f.target_len
			pop(&it.stack)
			resize(&it.pfx, tlen)

		case .Pair:
			a := f.a
			b := f.b
			depth := f.depth
			pop(&it.stack)

			// O(1) structural subtree skip for identical CoW pointers!
			if a == b {
				if a != 0 { it.skipped_subtrees += 1 }
				continue
			}
			if a == 0 {
				items := make([dynamic]ART_KV)
				art_collect_sorted(b, &items, &it.pfx)
				append(&it.stack, Diff_Frame{kind = .Merge_KV, kvb = items[:]})
				continue
			}
			if b == 0 {
				items := make([dynamic]ART_KV)
				art_collect_sorted(a, &items, &it.pfx)
				append(&it.stack, Diff_Frame{kind = .Merge_KV, kva = items[:]})
				continue
			}
			if node_is_leaf(a) && node_is_leaf(b) {
				append(&it.stack, Diff_Frame{kind = .Merge_Leaf, a = a, b = b})
				continue
			}
			if !node_is_leaf(a) && !node_is_leaf(b) {
				ha := as_header(a)
				hb := as_header(b)
				if ha.prefix_len == hb.prefix_len {
					same_pfx := true
					for i in 0 ..< int(ha.prefix_len) {
						if node_prefix_at(ha, i) != node_prefix_at(hb, i) { same_pfx = false; break }
					}
					if same_pfx {
						base_len := len(it.pfx)
						for i in 0 ..< int(ha.prefix_len) {
							append(&it.pfx, node_prefix_at(ha, i))
						}
						ca := diff_collect_children(ha)
						cb := diff_collect_children(hb)
						append(&it.stack, Diff_Frame{kind = .Restore_Prefix, target_len = base_len})
						append(&it.stack, Diff_Frame{
							kind       = .Merge_Children,
							depth      = depth + int(ha.prefix_len) + 1,
							target_len = len(it.pfx),
							ca         = ca,
							cb         = cb,
						})
						if ha.has_terminal && !hb.has_terminal {
							k := make([]rune, len(it.pfx)); copy(k, it.pfx[:])
							return Diff_Entry{op = .Delete, key = k, old_val = ha.terminal_val}, true
						} else if !ha.has_terminal && hb.has_terminal {
							k := make([]rune, len(it.pfx)); copy(k, it.pfx[:])
							return Diff_Entry{op = .Insert, key = k, new_val = hb.terminal_val}, true
						} else if ha.has_terminal && hb.has_terminal && ha.terminal_val != hb.terminal_val {
							k := make([]rune, len(it.pfx)); copy(k, it.pfx[:])
							return Diff_Entry{op = .Update, key = k, old_val = ha.terminal_val, new_val = hb.terminal_val}, true
						}
						continue
					}
				}
			}
			// Mismatched split/leaf boundary: sorted merge of the two subtrees.
			va := make([dynamic]ART_KV)
			vb := make([dynamic]ART_KV)
			art_collect_sorted(a, &va, &it.pfx)
			art_collect_sorted(b, &vb, &it.pfx)
			append(&it.stack, Diff_Frame{kind = .Merge_KV, kva = va[:], kvb = vb[:]})

		case .Subtree:
			ref := f.a
			op := f.op
			pop(&it.stack)
			items := make([dynamic]ART_KV)
			art_collect_sorted(ref, &items, &it.pfx)
			if op == .Insert {
				append(&it.stack, Diff_Frame{kind = .Merge_KV, kvb = items[:]})
			} else {
				append(&it.stack, Diff_Frame{kind = .Merge_KV, kva = items[:]})
			}

		case .Merge_Leaf:
			la := as_leaf(f.a)
			lb := as_leaf(f.b)
			na := int(la.count)
			nb := int(lb.count)
			for f.ia < na || f.ib < nb {
				if f.ia >= na {
					slb := lb.sorted_order[f.ib]
					f.ib += 1
					k := make_full_key_from_slab(it.pfx[:], lb, slb)
					return Diff_Entry{op = .Insert, key = k, new_val = lb.values[slb]}, true
				} else if f.ib >= nb {
					sla := la.sorted_order[f.ia]
					f.ia += 1
					k := make_full_key_from_slab(it.pfx[:], la, sla)
					return Diff_Entry{op = .Delete, key = k, old_val = la.values[sla]}, true
				} else {
					sla := la.sorted_order[f.ia]
					slb := lb.sorted_order[f.ib]
					sb := make([dynamic]rune, 0, int(lb.lens[slb]) - int(lb.prefix_len))
					slab_extract_suffix(lb, slb, &sb)
					cmp := slab_cmp_slot_suffix(la, sla, sb[:])
					delete(sb)
					if cmp < 0 {
						f.ia += 1
						k := make_full_key_from_slab(it.pfx[:], la, sla)
						return Diff_Entry{op = .Delete, key = k, old_val = la.values[sla]}, true
					} else if cmp > 0 {
						f.ib += 1
						k := make_full_key_from_slab(it.pfx[:], lb, slb)
						return Diff_Entry{op = .Insert, key = k, new_val = lb.values[slb]}, true
					} else {
						f.ia += 1
						f.ib += 1
						if la.values[sla] != lb.values[slb] {
							k := make_full_key_from_slab(it.pfx[:], lb, slb)
							return Diff_Entry{op = .Update, key = k, old_val = la.values[sla], new_val = lb.values[slb]}, true
						}
					}
				}
			}
			pop(&it.stack)

		case .Merge_Children:
			if f.ia >= len(f.ca) && f.ib >= len(f.cb) {
				delete(f.ca)
				delete(f.cb)
				f.ca = nil
				f.cb = nil
				pop(&it.stack)
				continue
			}
			base_len := f.target_len
			depth := f.depth
			if f.ia >= len(f.ca) {
				ch := f.cb[f.ib]
				f.ib += 1
				append(&it.pfx, ch.r)
				append(&it.stack, Diff_Frame{kind = .Restore_Prefix, target_len = base_len})
				append(&it.stack, Diff_Frame{kind = .Subtree, a = ch.ref, op = .Insert, depth = depth})
			} else if f.ib >= len(f.cb) {
				ch := f.ca[f.ia]
				f.ia += 1
				append(&it.pfx, ch.r)
				append(&it.stack, Diff_Frame{kind = .Restore_Prefix, target_len = base_len})
				append(&it.stack, Diff_Frame{kind = .Subtree, a = ch.ref, op = .Delete, depth = depth})
			} else if f.ca[f.ia].r < f.cb[f.ib].r {
				ch := f.ca[f.ia]
				f.ia += 1
				append(&it.pfx, ch.r)
				append(&it.stack, Diff_Frame{kind = .Restore_Prefix, target_len = base_len})
				append(&it.stack, Diff_Frame{kind = .Subtree, a = ch.ref, op = .Delete, depth = depth})
			} else if f.cb[f.ib].r < f.ca[f.ia].r {
				ch := f.cb[f.ib]
				f.ib += 1
				append(&it.pfx, ch.r)
				append(&it.stack, Diff_Frame{kind = .Restore_Prefix, target_len = base_len})
				append(&it.stack, Diff_Frame{kind = .Subtree, a = ch.ref, op = .Insert, depth = depth})
			} else {
				ea := f.ca[f.ia]
				eb := f.cb[f.ib]
				f.ia += 1
				f.ib += 1
				if ea.ref == eb.ref {
					if ea.ref != 0 { it.skipped_subtrees += 1 }
					continue
				}
				append(&it.pfx, ea.r)
				append(&it.stack, Diff_Frame{kind = .Restore_Prefix, target_len = base_len})
				append(&it.stack, Diff_Frame{kind = .Pair, a = ea.ref, b = eb.ref, depth = depth})
			}

		case .Merge_KV:
			na := len(f.kva)
			nb := len(f.kvb)
			for f.ia < na || f.ib < nb {
				if f.ia >= na {
					item := f.kvb[f.ib]
					f.ib += 1
					return Diff_Entry{op = .Insert, key = item.key, new_val = item.value}, true
				} else if f.ib >= nb {
					item := f.kva[f.ia]
					f.ia += 1
					return Diff_Entry{op = .Delete, key = item.key, old_val = item.value}, true
				} else {
					ka := f.kva[f.ia]
					kb := f.kvb[f.ib]
					c := cmp_runes_lex(ka.key, kb.key)
					if c < 0 {
						f.ia += 1
						return Diff_Entry{op = .Delete, key = ka.key, old_val = ka.value}, true
					} else if c > 0 {
						f.ib += 1
						return Diff_Entry{op = .Insert, key = kb.key, new_val = kb.value}, true
					} else {
						f.ia += 1
						f.ib += 1
						if ka.value != kb.value {
							delete(ka.key)
							return Diff_Entry{op = .Update, key = kb.key, old_val = ka.value, new_val = kb.value}, true
						}
						delete(ka.key)
						delete(kb.key)
					}
				}
			}
			if f.kva != nil { delete(f.kva); f.kva = nil }
			if f.kvb != nil { delete(f.kvb); f.kvb = nil }
			pop(&it.stack)
		}
	}

	it.finished = true
	return {}, false
}

diff_destroy :: proc(entries: []Diff_Entry) {
	for e in entries { delete(e.key) }
	delete(entries)
}

art_diff :: proc(old_root, new_root: Node_Ref, skipped_subtrees: ^int = nil) -> []Diff_Entry {
	it: Diff_Iter
	diff_iter_init(&it, old_root, new_root)
	defer diff_iter_destroy(&it)
	out := make([dynamic]Diff_Entry)
	for {
		e, ok := diff_iter_next(&it)
		if !ok { break }
		append(&out, e)
	}
	if skipped_subtrees != nil {
		skipped_subtrees^ = it.skipped_subtrees
	}
	return out[:]
}
