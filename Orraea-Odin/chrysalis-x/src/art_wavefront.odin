package chrysalis_x

import "base:intrinsics"
import "core:math/bits"
import "core:mem"
import "core:simd"
import "core:sync"

MAX_INLINE_PREFIX :: 16
MAX_READERS       :: 64
ARENA_CHUNK_SIZE  :: 64 * 1024

Node_Kind :: enum u8 {
	Leaf_Slab = 0,
	Node4     = 1,
	Node16    = 2,
	Node48    = 3,
	Node256   = 4,
	Node_Wide = 5,
}

Node_Ref :: distinct uintptr

node_is_nil   :: #force_inline proc "contextless" (r: Node_Ref) -> bool        { return r == 0 }
node_is_leaf  :: #force_inline proc "contextless" (r: Node_Ref) -> bool        { return (uintptr(r) & 1) == 1 }
make_leaf_ref :: #force_inline proc "contextless" (s: ^Slab_64) -> Node_Ref    { return Node_Ref(uintptr(s) | 1) }
make_int_ref  :: #force_inline proc "contextless" (h: ^Node_Header) -> Node_Ref { return Node_Ref(uintptr(h)) }
as_leaf       :: #force_inline proc "contextless" (r: Node_Ref) -> ^Slab_64     { return (^Slab_64)(uintptr(r) &~ uintptr(1)) }
as_header     :: #force_inline proc "contextless" (r: Node_Ref) -> ^Node_Header { return (^Node_Header)(uintptr(r)) }

Node_Header :: struct #align(16) {
	char_mask_or:  u64,
	terminal_val:  u64,
	created_epoch: u64,
	min_len:       u16,
	max_len:       u16,
	prefix_len:    u16,
	child_count:   u16,
	kind:          Node_Kind,
	prefix_width:  Scalar_Width,
	has_terminal:  bool,
	prefix_inline: [MAX_INLINE_PREFIX]u8,
	prefix_ext:    []rune,
}

Node4 :: struct #align(16) {
	using hdr: Node_Header,
	keys:      [4]rune,
	children:  [4]Node_Ref,
}

Node16 :: struct #align(16) {
	using hdr: Node_Header,
	tags:      [16]u8,
	keys:      [16]rune,
	children:  [16]Node_Ref,
}

Node48 :: struct #align(16) {
	using hdr: Node_Header,
	index:     [256]u8, // 0xFF = empty; 0..47 = slot in `children`
	children:  [48]Node_Ref,
}

Node256 :: struct #align(16) {
	using hdr: Node_Header,
	children:  [256]Node_Ref,
}

Node_Wide :: struct #align(16) {
	using hdr: Node_Header,
	keys:      []rune,
	children:  []Node_Ref,
}

// ---- Per-Epoch Bump Arena ----

Arena_Chunk :: struct {
	data: []u8,
	used: int,
}

Epoch_Arena :: struct {
	chunks:          [dynamic]Arena_Chunk,
	total_allocated: int,
}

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

// ---- Persistent Epoch-Based ART Root & Lifecycle ----

Epoch_Slot :: struct #align(64) {
	pinned_epoch: u64,
}

Retired_Arena :: struct {
	retire_epoch: u64,
	arena:        ^Epoch_Arena,
}

Chrysalis_ART :: struct {
	write_lock:   sync.Mutex,
	root:         Node_Ref,
	global_epoch: u64,
	cur_arena:    ^Epoch_Arena,
	live_bytes:   int,
	retired:       [dynamic]Retired_Arena,
	readers:       [MAX_READERS]Epoch_Slot,
	key_count:     u64,
	next_tx_epoch: u64,
}

Snapshot :: struct {
	root:        Node_Ref,
	epoch:       u64,
	reader_slot: int,
}

art_init :: proc() -> Chrysalis_ART {
	t: Chrysalis_ART
	t.global_epoch = 1
	t.next_tx_epoch = 1
	t.cur_arena = epoch_arena_create()
	t.retired = make([dynamic]Retired_Arena)
	return t
}

art_destroy :: proc(t: ^Chrysalis_ART) {
	epoch_arena_destroy(t.cur_arena)
	for r in t.retired {
		epoch_arena_destroy(r.arena)
	}
	delete(t.retired)
	t^ = {}
}

snapshot_acquire :: proc(t: ^Chrysalis_ART, slot: int) -> Snapshot {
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

snapshot_release :: proc(t: ^Chrysalis_ART, snap: Snapshot) {
	sync.atomic_store_explicit(&t.readers[snap.reader_slot].pinned_epoch, 0, .Release)
}

ebr_try_reclaim :: proc(t: ^Chrysalis_ART) {
	min_pinned := sync.atomic_load_explicit(&t.global_epoch, .Acquire)
	for i in 0..<MAX_READERS {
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

// ---- Node Helpers & Summaries ----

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
		for i in 0..<int(n.child_count) {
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

node_children_summary :: proc "contextless" (ref: Node_Ref) -> (min_l: u16, max_l: u16, mor: u64, nonempty: bool) {
	if ref == 0 { return 0, 0, 0, false }
	if node_is_leaf(ref) {
		s := as_leaf(ref)
		if s.count == 0 { return 0, 0, 0, false }
		return s.min_len, s.max_len, s.char_mask_or, true
	}
	h := as_header(ref)
	if h.min_len == 0 && h.max_len == 0 && !h.has_terminal && h.child_count == 0 {
		return 0, 0, 0, false
	}
	return h.min_len, h.max_len, h.char_mask_or, true
}

// Recomputes (min_len, max_len, char_mask_or) from children AND terminal key if has_terminal!
node_recompute_summary :: proc "contextless" (h: ^Node_Header, node_path_runes: []rune) {
	has_any := false
	min_l := u16(0xffff)
	max_l := u16(0)
	mor := u64(0)

	if h.has_terminal {
		tl := u16(len(node_path_runes))
		tm := compute_runes_mask(node_path_runes)
		has_any = true
		min_l = tl
		max_l = tl
		mor = tm
	}

	accum :: #force_inline proc "contextless" (child: Node_Ref, has_any: ^bool, min_l, max_l: ^u16, mor: ^u64) {
		cmn, cmx, cmor, ok := node_children_summary(child)
		if !ok { return }
		if !has_any^ {
			has_any^ = true
			min_l^ = cmn
			max_l^ = cmx
			mor^ = cmor
		} else {
			if cmn < min_l^ { min_l^ = cmn }
			if cmx > max_l^ { max_l^ = cmx }
			mor^ |= cmor
		}
	}

	switch h.kind {
	case .Node4:
		n := (^Node4)(h)
		for i in 0..<int(n.child_count) { accum(n.children[i], &has_any, &min_l, &max_l, &mor) }
	case .Node16:
		n := (^Node16)(h)
		for i in 0..<int(n.child_count) { accum(n.children[i], &has_any, &min_l, &max_l, &mor) }
	case .Node48:
		n := (^Node48)(h)
		for i in 0..<48 {
			if n.children[i] != 0 { accum(n.children[i], &has_any, &min_l, &max_l, &mor) }
		}
	case .Node256:
		n := (^Node256)(h)
		for i in 0..<256 {
			if n.children[i] != 0 { accum(n.children[i], &has_any, &min_l, &max_l, &mor) }
		}
	case .Node_Wide:
		n := (^Node_Wide)(h)
		for i in 0..<int(n.child_count) { accum(n.children[i], &has_any, &min_l, &max_l, &mor) }
	case .Leaf_Slab:
	}

	if !has_any {
		h.min_len = 0
		h.max_len = 0
		h.char_mask_or = 0
	} else {
		h.min_len = min_l
		h.max_len = max_l
		h.char_mask_or = mor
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
		for i in 0..<int(n.child_count) {
			if n.keys[i] == r { n.children[i] = child; return }
		}
	case .Node16:
		n := (^Node16)(h)
		for i in 0..<int(n.child_count) {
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
		lo := 0; hi := int(n.child_count)
		for lo < hi {
			mid := lo + ((hi - lo) >> 1)
			if n.keys[mid] == r { n.children[mid] = child; return }
			if n.keys[mid] < r { lo = mid + 1 } else { hi = mid }
		}
	case .Leaf_Slab:
	}
}

// Inserts a new child (may promote Node4 -> Node16 -> Node48/Node_Wide -> Node256).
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
		for i in 0..<4 {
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
		// Check if all existing + new rune fit < 256 (Node48), else Node_Wide
		all_latin := u32(r) < 256
		if all_latin {
			for i in 0..<16 {
				if u32(n.keys[i]) >= 256 { all_latin = false; break }
			}
		}
		if all_latin {
			n48 := epoch_arena_alloc(a, Node48)
			n48.kind = .Node48
			node_copy_common_hdr(a, &n48.hdr, h)
			for i in 0..<256 { n48.index[i] = 0xff }
			n48.child_count = 16
			for i in 0..<16 {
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
			// Rare upgrade from Node48 to Node_Wide upon inserting non-Latin-1 sibling
			n := (^Node48)(h)
			nw := epoch_arena_alloc(a, Node_Wide)
			nw.kind = .Node_Wide
			node_copy_common_hdr(a, &nw.hdr, h)
			cap_w := max(64, int(n.child_count) + 8)
			nw.keys = epoch_arena_alloc_slice(a, rune, cap_w)
			nw.children = epoch_arena_alloc_slice(a, Node_Ref, cap_w)
			w := 0
			for b in 0..<256 {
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
			for i in 0..<48 {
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
		for b in 0..<256 {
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
			for b in 0..<256 {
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
		for i in 0..<int(n.child_count) {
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
		for i in 0..<int(n.child_count) {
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
		for i in 0..<cnt {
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
		for b in 0..<256 {
			slot := n.index[b]
			if slot != 0xff { return rune(b), n.children[slot] }
		}
	case .Node256:
		n := (^Node256)(h)
		for b in 0..<256 {
			if n.children[b] != 0 { return rune(b), n.children[b] }
		}
	case .Leaf_Slab:
	}
	return 0, 0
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
		for i in 0..<plen {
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

// ---- Sorted ART Leaf Operations (Copy-on-Write into Arena) ----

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
	for i in 0..<slen {
		append(out, slab_scalar_at(slab.scalars, w, off + i))
	}
}

slab_tx_append :: proc(
	a:          ^Epoch_Arena,
	old_slab:   ^Slab_64,
	prefix_len: u16,
	full_key:   []rune,
	value:      u64,
	key_mask:   u64,
	tx_epoch:   u64,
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
		for i in 0..<cnt {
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

	// Shift sorted_order to drop `pos`, AND fix up `last` slot id if swapped!
	for j := pos; j + 1 < cnt; j += 1 {
		ns.sorted_order[j] = ns.sorted_order[j + 1]
	}
	ns.sorted_order[cnt - 1] = 0

	slab_swap_remove_planes(ns, slot)
	if slot != last {
		// Physical slot `last` moved to `slot`: update sorted_order entry pointing to `last`
		for j in 0..<int(ns.count) {
			if ns.sorted_order[j] == last {
				ns.sorted_order[j] = slot
				break
			}
		}
	}
	return ns
}

// Splits a full 64-key Slab_64 + 1 incoming key into a compressed internal node + child Slab_64s.
slab_split_with_insert :: proc(
	a:           ^Epoch_Arena,
	old_slab:    ^Slab_64,
	full_prefix: []rune,
	new_key:     []rune,
	new_val:     u64,
	key_mask:    u64,
	tx_epoch:    u64,
) -> Node_Ref {
	depth := int(old_slab.prefix_len)
	Entry :: struct {
		full_k: []rune,
		val:    u64,
		mask:   u64,
	}
	entries := make([dynamic]Entry, 0, SLAB_CAP + 1)
	defer {
		for e in entries { delete(e.full_k) }
		delete(entries)
	}

	tmp := make([dynamic]rune, 0, 32)
	defer delete(tmp)
	for i in 0..<int(old_slab.count) {
		slot := old_slab.sorted_order[i]
		slab_extract_suffix(old_slab, slot, &tmp)
		fk := make([]rune, len(full_prefix) + len(tmp))
		copy(fk[:len(full_prefix)], full_prefix)
		copy(fk[len(full_prefix):], tmp[:])
		append(&entries, Entry{full_k = fk, val = old_slab.values[slot], mask = old_slab.row_masks[slot]})
	}
	nk := make([]rune, len(new_key))
	copy(nk, new_key)
	append(&entries, Entry{full_k = nk, val = new_val, mask = key_mask})

	// Find longest common prefix across all 65 entries starting at `depth`
	min_total := len(entries[0].full_k)
	for e in entries {
		if len(e.full_k) < min_total { min_total = len(e.full_k) }
	}
	lcp := 0
	for depth + lcp < min_total {
		ch := entries[0].full_k[depth + lcp]
		same := true
		for i in 1..<len(entries) {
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

	// Group remaining entries by rune at `split_depth`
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
		// Create child Slab_64 (guaranteed <= 64 entries unless identical -> lcp prevented all-65 share)
		if len(g.items) <= SLAB_CAP {
			cs := epoch_arena_alloc(a, Slab_64)
			cs.created_epoch = tx_epoch
			cs.prefix_len = u16(child_depth)
			w := Scalar_Width.U8
			tot_sc := 0
			for idx in g.items {
				suf := entries[idx].full_k[child_depth:]
				tot_sc += len(suf)
				w = max(w, min_scalar_width_for_runes(suf))
			}
			cs.width = w
			alloc_sc := max(tot_sc * 2, SLAB_CAP * 8)
			sc_bytes := alloc_sc * (1 << uint(w))
			cs.scalars = epoch_arena_alloc_slice(a, u8, sc_bytes)
			// Sort group items into canonical sorted_order
			// Note: old entries were already sorted, only 1 new entry might need ordering!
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
				// Insert into sorted_order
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
	}

	node_recompute_summary(cur_hdr, entries[0].full_k[:split_depth])
	return make_int_ref(cur_hdr)
}

// ---- CoW Insert & Delete Transactions (with Same-Epoch In-Place Mutation) ----

art_insert_rec :: proc(
	a:        ^Epoch_Arena,
	ref:      Node_Ref,
	key:      []rune,
	val:      u64,
	key_mask: u64,
	depth:    int,
	tx_epoch: u64,
	inserted: ^bool,
) -> Node_Ref {
	if ref == 0 {
		inserted^ = true
		cs := epoch_arena_alloc(a, Slab_64)
		cs.created_epoch = tx_epoch
		cs.prefix_len = u16(depth)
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
			return make_leaf_ref(slab_tx_append(a, slab, u16(depth), key, val, key_mask, tx_epoch))
		}
		inserted^ = true
		return slab_split_with_insert(a, slab, key[:depth], key, val, key_mask, tx_epoch)
	}

	old_h := as_header(ref)
	plen := int(old_h.prefix_len)
	mismatch := 0
	for mismatch < plen && depth + mismatch < len(key) {
		if node_prefix_at(old_h, mismatch) != key[depth + mismatch] { break }
		mismatch += 1
	}

	// Prefix mismatch or key terminates strictly inside old_h's compressed prefix -> split internal edge!
	if mismatch < plen {
		inserted^ = true
		split_n := epoch_arena_alloc(a, Node4)
		split_n.kind = .Node4
		split_n.created_epoch = tx_epoch
		node_set_prefix(a, &split_n.hdr, key[depth : depth + mismatch])

		// Clone old_h (or mutate in place if same tx_epoch) with shortened suffix prefix
		old_edge := node_prefix_at(old_h, mismatch)
		old_clone := node_clone_for_tx(a, old_h, tx_epoch)
		rem_start := mismatch + 1
		if rem_start <= plen {
			rem_runes := make([]rune, plen - rem_start)
			defer delete(rem_runes)
			for i in rem_start..<plen {
				rem_runes[i - rem_start] = node_prefix_at(old_clone, i)
			}
			node_set_prefix(a, old_clone, rem_runes)
		}
		cur_hdr := node_insert_child(a, &split_n.hdr, old_edge, make_int_ref(old_clone))

		if depth + mismatch == len(key) {
			cur_hdr.has_terminal = true
			cur_hdr.terminal_val = val
		} else {
			new_leaf := art_insert_rec(a, 0, key, val, key_mask, depth + mismatch + 1, tx_epoch, inserted)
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
		if klen < new_h.min_len { new_h.min_len = klen }
		if klen > new_h.max_len { new_h.max_len = klen }
		new_h.char_mask_or |= key_mask
		return make_int_ref(new_h)
	}

	edge := key[next_depth]
	child := node_find_child(new_h, edge)
	if child == 0 {
		new_child := art_insert_rec(a, 0, key, val, key_mask, next_depth + 1, tx_epoch, inserted)
		new_h = node_insert_child(a, new_h, edge, new_child)
	} else {
		new_child := art_insert_rec(a, child, key, val, key_mask, next_depth + 1, tx_epoch, inserted)
		if new_child != child {
			node_replace_child(new_h, edge, new_child)
		}
	}
	if klen < new_h.min_len { new_h.min_len = klen }
	if klen > new_h.max_len { new_h.max_len = klen }
	new_h.char_mask_or |= key_mask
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
	for i in 0..<plen {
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
		if new_h.child_count == 1 {
			edge, only_child := node_first_child(new_h)
			if !node_is_leaf(only_child) {
				ch := node_clone_for_tx(a, as_header(only_child), tx_epoch)
				merged := make([]rune, int(new_h.prefix_len) + 1 + int(ch.prefix_len))
				defer delete(merged)
				for i in 0..<int(new_h.prefix_len) { merged[i] = node_prefix_at(new_h, i) }
				merged[int(new_h.prefix_len)] = edge
				for i in 0..<int(ch.prefix_len) { merged[int(new_h.prefix_len) + 1 + i] = node_prefix_at(ch, i) }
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
				for i in 0..<int(new_h.prefix_len) { merged[i] = node_prefix_at(new_h, i) }
				merged[int(new_h.prefix_len)] = rem_edge
				for i in 0..<int(ch.prefix_len) { merged[int(new_h.prefix_len) + 1 + i] = node_prefix_at(ch, i) }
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

// Deep-clones only live reachable nodes into a fresh compacted Epoch_Arena so old arenas can be retired safely via EBR.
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
		for i in 0..<int(n.child_count) { n.children[i] = art_clone_live(a, n.children[i]) }
	case .Node16:
		n := (^Node16)(nh)
		for i in 0..<int(n.child_count) { n.children[i] = art_clone_live(a, n.children[i]) }
	case .Node48:
		n := (^Node48)(nh)
		for i in 0..<48 {
			if n.children[i] != 0 { n.children[i] = art_clone_live(a, n.children[i]) }
		}
	case .Node256:
		n := (^Node256)(nh)
		for i in 0..<256 {
			if n.children[i] != 0 { n.children[i] = art_clone_live(a, n.children[i]) }
		}
	case .Node_Wide:
		n := (^Node_Wide)(nh)
		for i in 0..<int(n.child_count) { n.children[i] = art_clone_live(a, n.children[i]) }
	case .Leaf_Slab:
	}
	return make_int_ref(nh)
}

// Explicit Writer Transaction supporting atomic Commit AND zero-retention watermark Rollback!
ART_Txn :: struct {
	tree:         ^Chrysalis_ART,
	arena:        ^Epoch_Arena,
	tx_epoch:     u64,
	saved_chunks: int,
	saved_used:   int,
	saved_total:  int,
	base_root:    Node_Ref,
	work_root:    Node_Ref,
	key_count:    u64,
}

art_txn_begin :: proc(t: ^Chrysalis_ART) -> ART_Txn {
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
	inserted := false
	km := compute_runes_mask(key)
	tx.work_root = art_insert_rec(tx.arena, tx.work_root, key, val, km, 0, tx.tx_epoch, &inserted)
	if inserted { tx.key_count += 1 }
}

art_txn_delete :: proc(tx: ^ART_Txn, key: []rune) -> bool {
	removed := false
	tx.work_root = art_delete_rec(tx.arena, tx.work_root, key, 0, tx.tx_epoch, &removed)
	if removed { tx.key_count -= 1 }
	return removed
}

art_txn_commit :: proc(tx: ^ART_Txn) {
	t := tx.tree
	t.key_count = tx.key_count

	// Compact when arena has grown well beyond live footprint (>= 512 KiB and >4x estimated live data)
	est_live := max(65_536, int(t.key_count) * 128)
	final_root := tx.work_root
	var_old_arena: ^Epoch_Arena = nil
	if t.cur_arena.total_allocated >= 512 * 1024 && t.cur_arena.total_allocated > est_live * 4 {
		fresh := epoch_arena_create()
		final_root = art_clone_live(fresh, tx.work_root)
		var_old_arena = t.cur_arena
		t.cur_arena = fresh
	}

	old_ep := sync.atomic_load_explicit(&t.global_epoch, .Relaxed)
	sync.atomic_store_explicit((^uintptr)(&t.root), uintptr(final_root), .Release)
	sync.atomic_store_explicit(&t.global_epoch, old_ep + 1, .Release)
	sync.atomic_thread_fence(.Seq_Cst)

	if var_old_arena != nil {
		append(&t.retired, Retired_Arena{retire_epoch = old_ep, arena = var_old_arena})
	}
	ebr_try_reclaim(t)
	sync.mutex_unlock(&t.write_lock)
	tx^ = {}
}

// Reclaims 100% of uncommitted transaction memory immediately (0 retention on rollback!).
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

art_insert :: proc(t: ^Chrysalis_ART, key: []rune, val: u64) {
	tx := art_txn_begin(t)
	art_txn_insert(&tx, key, val)
	art_txn_commit(&tx)
}

art_delete :: proc(t: ^Chrysalis_ART, key: []rune) -> bool {
	tx := art_txn_begin(t)
	ok := art_txn_delete(&tx, key)
	if ok {
		art_txn_commit(&tx)
	} else {
		art_txn_rollback(&tx)
	}
	return ok
}

// ---- Best-First 3-Bucket Wavefront Iterator ----

Wave_Frame :: struct {
	ref:         Node_Ref,
	depth:       u16,
	state:       Hyyro_State,
	prefix_done: bool,
}

Wavefront_Match :: struct {
	dist:  u8,
	value: u64,
}

Wave_Status :: enum u8 {
	Complete,
	Incomplete_Work,
	Incomplete_Results,
}

Wavefront_Iter :: struct {
	q:             Query_Compiled,
	nodes:         [MAX_RADIUS + 1][dynamic]Wave_Frame,
	ready:         [MAX_RADIUS + 1][dynamic]Wavefront_Match,
	slab_matches:  [dynamic]Slab_Match,
	cur_cost:      u8,
	work_used:     u32,
	work_limit:    u32,
	results_used:  u32,
	results_limit: u32,
	status:        Wave_Status,
	finished:      bool,
}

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

wavefront_init :: proc(
	it:            ^Wavefront_Iter,
	root:          Node_Ref,
	q:             Query_Compiled,
	work_limit:    u32 = 0,
	results_limit: u32 = 0,
) {
	it.q = q
	it.cur_cost = 0
	it.work_used = 0
	it.work_limit = work_limit
	it.results_used = 0
	it.results_limit = results_limit
	it.status = .Complete
	it.finished = false
	for c in 0..=MAX_RADIUS {
		it.nodes[c] = make([dynamic]Wave_Frame, 0, 32)
		it.ready[c] = make([dynamic]Wavefront_Match, 0, 16)
	}
	it.slab_matches = make([dynamic]Slab_Match, 0, 16)
	if subtree_may_match(root, &it.q) {
		append(&it.nodes[0], Wave_Frame{
			ref   = root,
			depth = 0,
			state = hyyro_init(q.len),
		})
	}
}

wavefront_reset :: proc(
	it:            ^Wavefront_Iter,
	root:          Node_Ref,
	q:             Query_Compiled,
	work_limit:    u32 = 0,
	results_limit: u32 = 0,
) {
	it.q = q
	it.cur_cost = 0
	it.work_used = 0
	it.work_limit = work_limit
	it.results_used = 0
	it.results_limit = results_limit
	it.status = .Complete
	it.finished = false
	for c in 0..=MAX_RADIUS {
		clear(&it.nodes[c])
		clear(&it.ready[c])
	}
	clear(&it.slab_matches)
	if subtree_may_match(root, &it.q) {
		append(&it.nodes[0], Wave_Frame{
			ref   = root,
			depth = 0,
			state = hyyro_init(q.len),
		})
	}
}

wavefront_destroy :: proc(it: ^Wavefront_Iter) {
	for c in 0..=MAX_RADIUS {
		delete(it.nodes[c])
		delete(it.ready[c])
	}
	delete(it.slab_matches)
	it^ = {}
}

step_node_prefix :: #force_inline proc "contextless" (st: ^Hyyro_State, depth: ^u16, h: ^Node_Header, q: ^Query_Compiled) {
	n := int(h.prefix_len)
	if n == 0 { return }
	for i in 0..<n {
		hyyro_step(st, q, node_prefix_at(h, i))
	}
	depth^ += h.prefix_len
}

wavefront_push_child :: #force_inline proc(it: ^Wavefront_Iter, child: Node_Ref, r: rune, parent_st: Hyyro_State, parent_depth: u16) {
	// Register-only Hyyro bound BEFORE touching child cache line!
	st := parent_st
	hyyro_step(&st, &it.q, r)
	next_depth := parent_depth + 1
	lb := hyyro_col_min(st, next_depth, it.q.len)
	if lb > u16(it.q.radius) { return }
	if !subtree_may_match(child, &it.q) { return }
	bucket := max(u8(lb), it.cur_cost)
	append(&it.nodes[bucket], Wave_Frame{
		ref   = child,
		depth = next_depth,
		state = st,
	})
}

wavefront_next :: proc(it: ^Wavefront_Iter) -> (match: Wavefront_Match, ok: bool) {
	if it.finished { return {}, false }
	k := it.q.radius

	emit_ready :: #force_inline proc(it: ^Wavefront_Iter, c: u8) -> (Wavefront_Match, bool) {
		if it.results_limit > 0 && it.results_used >= it.results_limit {
			it.status = .Incomplete_Results
			it.finished = true
			return {}, false
		}
		it.results_used += 1
		return pop(&it.ready[c]), true
	}

	for it.cur_cost <= k {
		c := it.cur_cost
		if len(it.ready[c]) > 0 {
			return emit_ready(it, c)
		}

		for len(it.nodes[c]) > 0 {
			if it.work_limit > 0 && it.work_used >= it.work_limit {
				it.status = .Incomplete_Work
				it.finished = true
				return {}, false
			}
			it.work_used += 1
			frame := pop(&it.nodes[c])

			if node_is_leaf(frame.ref) {
				slab := as_leaf(frame.ref)
				clear(&it.slab_matches)
				slab_eval_matches(slab, &it.q, frame.state, &it.slab_matches)
				for sm in it.slab_matches {
					append(&it.ready[sm.dist], Wavefront_Match{dist = sm.dist, value = sm.value})
				}
				if len(it.ready[c]) > 0 {
					return emit_ready(it, c)
				}
				continue
			}

			h := as_header(frame.ref)
			st := frame.state
			depth := frame.depth

			if !frame.prefix_done && h.prefix_len > 0 {
				step_node_prefix(&st, &depth, h, &it.q)
				lb := hyyro_col_min(st, depth, it.q.len)
				if lb > u16(k) { continue }
				// Catch #8: Re-bucket post-prefix frame if lower bound exceeded cur_cost!
				if lb > u16(c) {
					append(&it.nodes[u8(lb)], Wave_Frame{
						ref         = frame.ref,
						depth       = depth,
						state       = st,
						prefix_done = true,
					})
					continue
				}
			}

			if h.has_terminal && st.score <= u64(k) {
				append(&it.ready[u8(st.score)], Wavefront_Match{
					dist  = u8(st.score),
					value = h.terminal_val,
				})
			}

			// Exact frontier shortcut: when cur_lb == k, only characters present in q (peq(r) != 0) can keep lb <= k!
			if it.q.len > 0 && (h.kind == .Node48 || h.kind == .Node256 || h.kind == .Node_Wide || (h.kind == .Node16 && int(h.child_count) > int(it.q.unique_cnt))) {
				cur_lb := hyyro_col_min(st, depth, it.q.len)
				if cur_lb == u16(k) {
					for ui in 0..<int(it.q.unique_cnt) {
						r := it.q.unique_runes[ui]
						if child := node_find_child(h, r); child != 0 {
							wavefront_push_child(it, child, r, st, depth)
						}
					}
					if len(it.ready[c]) > 0 {
						return emit_ready(it, c)
					}
					continue
				}
			}

			switch h.kind {
			case .Node4:
				n := (^Node4)(h)
				for i in 0..<int(n.child_count) { wavefront_push_child(it, n.children[i], n.keys[i], st, depth) }
			case .Node16:
				n := (^Node16)(h)
				for i in 0..<int(n.child_count) { wavefront_push_child(it, n.children[i], n.keys[i], st, depth) }
			case .Node48:
				n := (^Node48)(h)
				for b in 0..<256 {
					slot := n.index[b]
					if slot != 0xff { wavefront_push_child(it, n.children[slot], rune(b), st, depth) }
				}
			case .Node256:
				n := (^Node256)(h)
				for b in 0..<256 {
					if n.children[b] != 0 { wavefront_push_child(it, n.children[b], rune(b), st, depth) }
				}
			case .Node_Wide:
				n := (^Node_Wide)(h)
				for i in 0..<int(n.child_count) { wavefront_push_child(it, n.children[i], n.keys[i], st, depth) }
			case .Leaf_Slab:
			}

			if len(it.ready[c]) > 0 {
				return emit_ready(it, c)
			}
		}

		// Any pending match in future ready buckets? Check before advancing cur_cost!
		it.cur_cost += 1
	}
	it.finished = true
	return {}, false
}

// ---- Ordered Snapshot Range & O(Δ log N) Structural Diff Streams ----

ART_KV :: struct {
	key:   []rune,
	value: u64,
}

art_collect_sorted :: proc(ref: Node_Ref, out: ^[dynamic]ART_KV, buf: ^[dynamic]rune) {
	if ref == 0 { return }
	if node_is_leaf(ref) {
		slab := as_leaf(ref)
		for i in 0..<int(slab.count) {
			slot := slab.sorted_order[i]
			slen := int(slab.lens[slot]) - int(slab.prefix_len)
			off := int(slab.offsets[slot])
			k := make([]rune, len(buf^) + slen)
			copy(k[:len(buf^)], buf[:])
			for j in 0..<slen {
				k[len(buf^) + j] = slab_scalar_at(slab.scalars, slab.width, off + j)
			}
			append(out, ART_KV{key = k, value = slab.values[slot]})
		}
		return
	}
	h := as_header(ref)
	base_len := len(buf^)
	for i in 0..<int(h.prefix_len) {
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
		for i in 0..<int(n.child_count) {
			append(buf, n.keys[i])
			art_collect_sorted(n.children[i], out, buf)
			resize(buf, len(buf^) - 1)
		}
	case .Node16:
		n := (^Node16)(h)
		for i in 0..<int(n.child_count) {
			append(buf, n.keys[i])
			art_collect_sorted(n.children[i], out, buf)
			resize(buf, len(buf^) - 1)
		}
	case .Node48:
		n := (^Node48)(h)
		for b in 0..<256 {
			slot := n.index[b]
			if slot != 0xff {
				append(buf, rune(b))
				art_collect_sorted(n.children[slot], out, buf)
				resize(buf, len(buf^) - 1)
			}
		}
	case .Node256:
		n := (^Node256)(h)
		for b in 0..<256 {
			if n.children[b] != 0 {
				append(buf, rune(b))
				art_collect_sorted(n.children[b], out, buf)
				resize(buf, len(buf^) - 1)
			}
		}
	case .Node_Wide:
		n := (^Node_Wide)(h)
		for i in 0..<int(n.child_count) {
			append(buf, n.keys[i])
			art_collect_sorted(n.children[i], out, buf)
			resize(buf, len(buf^) - 1)
		}
	case .Leaf_Slab:
	}
	resize(buf, base_len)
}

Diff_Op :: enum u8 { Insert, Delete, Update }

Diff_Entry :: struct {
	op:      Diff_Op,
	key:     []rune,
	old_val: u64,
	new_val: u64,
}

diff_destroy :: proc(entries: []Diff_Entry) {
	for e in entries { delete(e.key) }
	delete(entries)
}

// O(Δ log N) Structural Diff: skips unchanged subtrees in O(1) when old_ref == new_ref!
art_diff :: proc(old_root, new_root: Node_Ref, skipped_subtrees: ^int = nil) -> []Diff_Entry {
	out := make([dynamic]Diff_Entry)
	prefix := make([dynamic]rune)
	defer delete(prefix)

	emit_subtree :: proc(ref: Node_Ref, op: Diff_Op, out: ^[dynamic]Diff_Entry, pfx: ^[dynamic]rune) {
		items := make([dynamic]ART_KV)
		defer delete(items)
		art_collect_sorted(ref, &items, pfx)
		for kv in items {
			if op == .Insert {
				append(out, Diff_Entry{op = .Insert, key = kv.key, new_val = kv.value})
			} else {
				append(out, Diff_Entry{op = .Delete, key = kv.key, old_val = kv.value})
			}
		}
	}

	diff_rec :: proc(a, b: Node_Ref, depth: int, pfx: ^[dynamic]rune, out: ^[dynamic]Diff_Entry, skipped: ^int) {
		if a == b {
			if skipped != nil && a != 0 { skipped^ += 1 }
			return
		}
		if a == 0 {
			emit_subtree(b, .Insert, out, pfx)
			return
		}
		if b == 0 {
			emit_subtree(a, .Delete, out, pfx)
			return
		}
		if node_is_leaf(a) && node_is_leaf(b) {
			la := as_leaf(a)
			lb := as_leaf(b)
			ia, ib := 0, 0
			na, nb := int(la.count), int(lb.count)
			sa := make([dynamic]rune, 0, 16)
			sb := make([dynamic]rune, 0, 16)
			defer { delete(sa); delete(sb) }
			for ia < na || ib < nb {
				if ia >= na {
					slb := lb.sorted_order[ib]
					slab_extract_suffix(lb, slb, &sb)
					k := make([]rune, len(pfx^) + len(sb))
					copy(k[:len(pfx^)], pfx[:]); copy(k[len(pfx^):], sb[:])
					append(out, Diff_Entry{op = .Insert, key = k, new_val = lb.values[slb]})
					ib += 1
				} else if ib >= nb {
					sla := la.sorted_order[ia]
					slab_extract_suffix(la, sla, &sa)
					k := make([]rune, len(pfx^) + len(sa))
					copy(k[:len(pfx^)], pfx[:]); copy(k[len(pfx^):], sa[:])
					append(out, Diff_Entry{op = .Delete, key = k, old_val = la.values[sla]})
					ia += 1
				} else {
					sla := la.sorted_order[ia]
					slb := lb.sorted_order[ib]
					slab_extract_suffix(lb, slb, &sb)
					cmp := slab_cmp_slot_suffix(la, sla, sb[:])
					if cmp < 0 {
						slab_extract_suffix(la, sla, &sa)
						k := make([]rune, len(pfx^) + len(sa))
						copy(k[:len(pfx^)], pfx[:]); copy(k[len(pfx^):], sa[:])
						append(out, Diff_Entry{op = .Delete, key = k, old_val = la.values[sla]})
						ia += 1
					} else if cmp > 0 {
						k := make([]rune, len(pfx^) + len(sb))
						copy(k[:len(pfx^)], pfx[:]); copy(k[len(pfx^):], sb[:])
						append(out, Diff_Entry{op = .Insert, key = k, new_val = lb.values[slb]})
						ib += 1
					} else {
						if la.values[sla] != lb.values[slb] {
							k := make([]rune, len(pfx^) + len(sb))
							copy(k[:len(pfx^)], pfx[:]); copy(k[len(pfx^):], sb[:])
							append(out, Diff_Entry{op = .Update, key = k, old_val = la.values[sla], new_val = lb.values[slb]})
						}
						ia += 1; ib += 1
					}
				}
			}
			return
		}

		// When at least one side is internal with a prefix or leaf-vs-internal:
		// If internal node prefixes differ or one is leaf, fall back to ordered merge of the two small subtrees
		// ONLY when not aligned, OR recursively descend sorted children when aligned!
		if !node_is_leaf(a) && !node_is_leaf(b) {
			ha := as_header(a)
			hb := as_header(b)
			if ha.prefix_len == hb.prefix_len {
				same_pfx := true
				for i in 0..<int(ha.prefix_len) {
					if node_prefix_at(ha, i) != node_prefix_at(hb, i) { same_pfx = false; break }
				}
				if same_pfx {
					base_len := len(pfx^)
					for i in 0..<int(ha.prefix_len) { append(pfx, node_prefix_at(ha, i)) }
					if ha.has_terminal && !hb.has_terminal {
						k := make([]rune, len(pfx^)); copy(k, pfx[:])
						append(out, Diff_Entry{op = .Delete, key = k, old_val = ha.terminal_val})
					} else if !ha.has_terminal && hb.has_terminal {
						k := make([]rune, len(pfx^)); copy(k, pfx[:])
						append(out, Diff_Entry{op = .Insert, key = k, new_val = hb.terminal_val})
					} else if ha.has_terminal && hb.has_terminal && ha.terminal_val != hb.terminal_val {
						k := make([]rune, len(pfx^)); copy(k, pfx[:])
						append(out, Diff_Entry{op = .Update, key = k, old_val = ha.terminal_val, new_val = hb.terminal_val})
					}

					// Gather sorted (edge, ref) children for a and b and merge walk!
					Edge_Child :: struct { r: rune, ref: Node_Ref }
					collect_children :: proc(h: ^Node_Header, dst: ^[dynamic]Edge_Child) {
						switch h.kind {
						case .Node4:
							n := (^Node4)(h)
							for i in 0..<int(n.child_count) { append(dst, Edge_Child{n.keys[i], n.children[i]}) }
						case .Node16:
							n := (^Node16)(h)
							for i in 0..<int(n.child_count) { append(dst, Edge_Child{n.keys[i], n.children[i]}) }
						case .Node48:
							n := (^Node48)(h)
							for c in 0..<256 {
								s := n.index[c]
								if s != 0xff { append(dst, Edge_Child{rune(c), n.children[s]}) }
							}
						case .Node256:
							n := (^Node256)(h)
							for c in 0..<256 {
								if n.children[c] != 0 { append(dst, Edge_Child{rune(c), n.children[c]}) }
							}
						case .Node_Wide:
							n := (^Node_Wide)(h)
							for i in 0..<int(n.child_count) { append(dst, Edge_Child{n.keys[i], n.children[i]}) }
						case .Leaf_Slab:
						}
					}
					ca := make([dynamic]Edge_Child, 0, int(ha.child_count))
					cb := make([dynamic]Edge_Child, 0, int(hb.child_count))
					defer { delete(ca); delete(cb) }
					collect_children(ha, &ca)
					collect_children(hb, &cb)

					ia, ib := 0, 0
					for ia < len(ca) || ib < len(cb) {
						if ia >= len(ca) {
							append(pfx, cb[ib].r)
							emit_subtree(cb[ib].ref, .Insert, out, pfx)
							resize(pfx, len(pfx^) - 1)
							ib += 1
						} else if ib >= len(cb) {
							append(pfx, ca[ia].r)
							emit_subtree(ca[ia].ref, .Delete, out, pfx)
							resize(pfx, len(pfx^) - 1)
							ia += 1
						} else if ca[ia].r < cb[ib].r {
							append(pfx, ca[ia].r)
							emit_subtree(ca[ia].ref, .Delete, out, pfx)
							resize(pfx, len(pfx^) - 1)
							ia += 1
						} else if cb[ib].r < ca[ia].r {
							append(pfx, cb[ib].r)
							emit_subtree(cb[ib].ref, .Insert, out, pfx)
							resize(pfx, len(pfx^) - 1)
							ib += 1
						} else {
							append(pfx, ca[ia].r)
							diff_rec(ca[ia].ref, cb[ib].ref, depth + int(ha.prefix_len) + 1, pfx, out, skipped)
							resize(pfx, len(pfx^) - 1)
							ia += 1; ib += 1
						}
					}
					resize(pfx, base_len)
					return
				}
			}
		}

		// Mismatched split/leaf boundary: sorted merge of the two subtrees
		va := make([dynamic]ART_KV)
		vb := make([dynamic]ART_KV)
		defer {
			delete(va); delete(vb)
		}
		art_collect_sorted(a, &va, pfx)
		art_collect_sorted(b, &vb, pfx)
		ia, ib := 0, 0
		cmp_runes :: proc "contextless" (x, y: []rune) -> int {
			n := min(len(x), len(y))
			for i in 0..<n {
				if x[i] < y[i] { return -1 }
				if x[i] > y[i] { return 1 }
			}
			if len(x) < len(y) { return -1 }
			if len(x) > len(y) { return 1 }
			return 0
		}
		for ia < len(va) || ib < len(vb) {
			if ia >= len(va) {
				append(out, Diff_Entry{op = .Insert, key = vb[ib].key, new_val = vb[ib].value})
				ib += 1
			} else if ib >= len(vb) {
				append(out, Diff_Entry{op = .Delete, key = va[ia].key, old_val = va[ia].value})
				ia += 1
			} else {
				c := cmp_runes(va[ia].key, vb[ib].key)
				if c < 0 {
					append(out, Diff_Entry{op = .Delete, key = va[ia].key, old_val = va[ia].value})
					ia += 1
				} else if c > 0 {
					append(out, Diff_Entry{op = .Insert, key = vb[ib].key, new_val = vb[ib].value})
					ib += 1
				} else {
					if va[ia].value != vb[ib].value {
						append(out, Diff_Entry{op = .Update, key = vb[ib].key, old_val = va[ia].value, new_val = vb[ib].value})
						delete(va[ia].key)
					} else {
						delete(va[ia].key)
						delete(vb[ib].key)
					}
					ia += 1; ib += 1
				}
			}
		}
	}

	diff_rec(old_root, new_root, 0, &prefix, &out, skipped_subtrees)
	return out[:]
}

// ---- Checked Snapshot Wire Persistence ("CXAR01" + FNV-1a checksum) ----

@(rodata)
CX_WIRE_MAGIC := [8]u8{'C', 'X', 'A', 'R', '0', '1', 0, 1}

cx_fnv1a :: proc(data: []u8) -> u64 {
	h := u64(0xcbf29ce484222325)
	for b in data { h = (h ~ u64(b)) * u64(0x100000001b3) }
	return h
}

art_wire_encode :: proc(root: Node_Ref) -> []u8 {
	items := make([dynamic]ART_KV)
	pfx := make([dynamic]rune)
	defer {
		for kv in items { delete(kv.key) }
		delete(items); delete(pfx)
	}
	art_collect_sorted(root, &items, &pfx)

	out := make([dynamic]u8, 0, 64 + len(items) * 20)
	m := CX_WIRE_MAGIC
	append(&out, ..m[:])
	put_u64 := proc(o: ^[dynamic]u8, v: u64) {
		append(o, u8(v), u8(v>>8), u8(v>>16), u8(v>>24), u8(v>>32), u8(v>>40), u8(v>>48), u8(v>>56))
	}
	put_u32 := proc(o: ^[dynamic]u8, v: u32) {
		append(o, u8(v), u8(v>>8), u8(v>>16), u8(v>>24))
	}
	put_u64(&out, u64(len(items)))
	for kv in items {
		put_u32(&out, u32(len(kv.key)))
		put_u64(&out, kv.value)
		for r in kv.key { put_u32(&out, u32(r)) }
	}
	chk := cx_fnv1a(out[:])
	put_u64(&out, chk)
	return out[:]
}

art_wire_decode_checked :: proc(raw: []u8) -> (Chrysalis_ART, bool) {
	if len(raw) < 24 { return {}, false }
	for i in 0..<8 {
		if raw[i] != CX_WIRE_MAGIC[i] { return {}, false }
	}
	take_u64 := proc(d: []u8, pos: int) -> u64 {
		return u64(bits.from_le_u64(intrinsics.unaligned_load((^u64)(raw_data(d[pos:])))))
	}
	take_u32 := proc(d: []u8, pos: int) -> u32 {
		return bits.from_le_u32(intrinsics.unaligned_load((^u32)(raw_data(d[pos:]))))
	}
	expected_chk := take_u64(raw, len(raw) - 8)
	if cx_fnv1a(raw[:len(raw) - 8]) != expected_chk { return {}, false }

	cursor := 8
	limit := len(raw) - 8
	if cursor + 8 > limit { return {}, false }
	cnt := take_u64(raw, cursor)
	cursor += 8

	tree := art_init()
	tx := art_txn_begin(&tree)
	prev_key := make([dynamic]rune)
	cur_key := make([dynamic]rune)
	defer { delete(prev_key); delete(cur_key) }
	has_prev := false

	for _ in 0..<cnt {
		if cursor + 12 > limit {
			art_txn_rollback(&tx); art_destroy(&tree); return {}, false
		}
		klen := int(take_u32(raw, cursor))
		val := take_u64(raw, cursor + 4)
		cursor += 12
		if klen < 0 || cursor + klen * 4 > limit {
			art_txn_rollback(&tx); art_destroy(&tree); return {}, false
		}
		clear(&cur_key)
		for _ in 0..<klen {
			r := rune(take_u32(raw, cursor))
			cursor += 4
			if u32(r) > 0x10ffff {
				art_txn_rollback(&tx); art_destroy(&tree); return {}, false
			}
			append(&cur_key, r)
		}
		// Verify strict ascending sorted key invariant in checkpoint!
		if has_prev {
			n := min(len(prev_key), len(cur_key))
			gt := false
			eq := true
			for j in 0..<n {
				if cur_key[j] < prev_key[j] { eq = false; break }
				if cur_key[j] > prev_key[j] { eq = false; gt = true; break }
			}
			if eq { gt = len(cur_key) > len(prev_key) }
			if !gt {
				art_txn_rollback(&tx); art_destroy(&tree); return {}, false
			}
		}
		clear(&prev_key); append(&prev_key, ..cur_key[:]); has_prev = true
		art_txn_insert(&tx, cur_key[:], val)
	}
	if cursor != limit {
		art_txn_rollback(&tx); art_destroy(&tree); return {}, false
	}
	art_txn_commit(&tx)
	return tree, true
}
