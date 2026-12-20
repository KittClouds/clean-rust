package chrysalis_code

import "core:math/bits"
import "core:mem"
import "core:simd"
import "core:slice"
import "core:sync"

MAX_INLINE_PREFIX :: 16
MAX_READERS       :: 64
ARENA_CHUNK_SIZE  :: 64 * 1024

Code_Node_Kind :: enum u8 {
	Leaf_Slab = 0,
	Node4     = 1,
	Node16    = 2,
	Node48    = 3,
	Node256   = 4,
}

Code_Ref :: distinct uintptr

cref_is_nil   :: #force_inline proc "contextless" (r: Code_Ref) -> bool             { return r == 0 }
cref_is_leaf  :: #force_inline proc "contextless" (r: Code_Ref) -> bool             { return (uintptr(r) & 1) == 1 }
make_leaf_ref :: #force_inline proc "contextless" (s: ^Code_Slab_64) -> Code_Ref    { return Code_Ref(uintptr(s) | 1) }
make_int_ref  :: #force_inline proc "contextless" (h: ^Code_Node_Header) -> Code_Ref { return Code_Ref(uintptr(h)) }
as_leaf       :: #force_inline proc "contextless" (r: Code_Ref) -> ^Code_Slab_64     { return (^Code_Slab_64)(uintptr(r) &~ uintptr(1)) }
as_header     :: #force_inline proc "contextless" (r: Code_Ref) -> ^Code_Node_Header { return (^Code_Node_Header)(uintptr(r)) }

// Hot pruning fields sit in the first 32 bytes for single-cache-line ACL + hump + char pruning!
Code_Node_Header :: struct #align(16) {
	acl_mask_or:   u64,
	char_mask_or:  u64,
	hump_mask_or:  u64,
	created_epoch: u64,
	terminals:     ^Code_Slab_64, // Linked Code_Slab_64 of symbols terminating exactly at this node
	prefix_ext:    []u8,
	min_len:       u16,
	max_len:       u16,
	prefix_len:    u16,
	child_count:   u16,
	kind:          Code_Node_Kind,
	prefix_inline: [MAX_INLINE_PREFIX]u8,
}

Code_Node4 :: struct #align(16) {
	using hdr: Code_Node_Header,
	keys:      [4]u8,
	children:  [4]Code_Ref,
}

Code_Node16 :: struct #align(16) {
	using hdr: Code_Node_Header,
	keys:      [16]u8,
	children:  [16]Code_Ref,
}

Code_Node48 :: struct #align(16) {
	using hdr: Code_Node_Header,
	index:     [256]u8, // 0xFF = empty
	children:  [48]Code_Ref,
}

Code_Node256 :: struct #align(16) {
	using hdr: Code_Node_Header,
	children:  [256]Code_Ref,
}

// ---- Per-Epoch Bump Arena ----

Arena_Chunk :: struct {
	data: []u8,
	used: int,
}

Code_Arena :: struct {
	chunks:          [dynamic]Arena_Chunk,
	total_allocated: int,
}

code_arena_create :: proc() -> ^Code_Arena {
	a := new(Code_Arena)
	a.chunks = make([dynamic]Arena_Chunk, 0, 8)
	return a
}

code_arena_destroy :: proc(a: ^Code_Arena) {
	if a == nil { return }
	for c in a.chunks { delete(c.data) }
	delete(a.chunks)
	free(a)
}

code_arena_alloc_bytes :: proc(a: ^Code_Arena, size, alignment: int) -> rawptr {
	align := max(alignment, 8)
	if len(a.chunks) > 0 {
		cur := &a.chunks[len(a.chunks) - 1]
		base := uintptr(raw_data(cur.data))
		cur_addr := base + uintptr(cur.used)
		aligned_addr := (cur_addr + uintptr(align) - 1) &~ (uintptr(align) - 1)
		aligned_off := int(aligned_addr - base)
		if aligned_off + size <= len(cur.data) {
			ptr := rawptr(aligned_addr)
			mem.zero(ptr, size)
			cur.used = aligned_off + size
			a.total_allocated += size
			return ptr
		}
	}
	chunk_sz := max(ARENA_CHUNK_SIZE, size + align)
	buf := make([]u8, chunk_sz)
	base := uintptr(raw_data(buf))
	aligned_addr := (base + uintptr(align) - 1) &~ (uintptr(align) - 1)
	aligned_off := int(aligned_addr - base)
	append(&a.chunks, Arena_Chunk{data = buf, used = aligned_off + size})
	a.total_allocated += size
	return rawptr(aligned_addr)
}

code_arena_alloc :: proc(a: ^Code_Arena, $T: typeid) -> ^T {
	return (^T)(code_arena_alloc_bytes(a, size_of(T), align_of(T)))
}

code_arena_alloc_slice :: proc(a: ^Code_Arena, $T: typeid, n: int) -> []T {
	if n <= 0 { return nil }
	p := ([^]T)(code_arena_alloc_bytes(a, size_of(T) * n, align_of(T)))
	return p[:n]
}

// ---- EBR & File-Scoped Ownership Metadata ----

Epoch_Slot :: struct #align(64) {
	pinned_epoch: u64,
}

Retired_Arena :: struct {
	retire_epoch: u64,
	arena:        ^Code_Arena,
}

File_Sym_Record :: struct {
	sym_id:    u64,
	canon_key: []u8,
}

Code_ART :: struct {
	root:          Code_Ref,
	global_epoch:  u64,
	next_tx_epoch: u64,
	write_lock:    sync.Mutex,
	cur_arena:     ^Code_Arena,
	retired:       [dynamic]Retired_Arena,
	readers:       [MAX_READERS]Epoch_Slot,
	file_index:    map[u32][dynamic]File_Sym_Record,
	symbol_count:  u64,
}

Code_Snapshot :: struct {
	root:        Code_Ref,
	epoch:       u64,
	reader_slot: int,
}

code_art_init :: proc() -> Code_ART {
	t: Code_ART
	t.global_epoch = 1
	t.next_tx_epoch = 1
	t.cur_arena = code_arena_create()
	t.retired = make([dynamic]Retired_Arena)
	t.file_index = make(map[u32][dynamic]File_Sym_Record)
	return t
}

free_file_records :: proc(recs: ^[dynamic]File_Sym_Record) {
	for r in recs^ { delete(r.canon_key) }
	delete(recs^)
}

code_art_destroy :: proc(t: ^Code_ART) {
	code_arena_destroy(t.cur_arena)
	for r in t.retired { code_arena_destroy(r.arena) }
	delete(t.retired)
	for _, &recs in t.file_index {
		free_file_records(&recs)
	}
	delete(t.file_index)
	t^ = {}
}

code_snapshot_acquire :: proc(t: ^Code_ART, slot: int = 0) -> Code_Snapshot {
	for {
		ep := sync.atomic_load_explicit(&t.global_epoch, .Acquire)
		sync.atomic_store_explicit(&t.readers[slot].pinned_epoch, ep, .Release)
		sync.atomic_thread_fence(.Seq_Cst)
		root := Code_Ref(sync.atomic_load_explicit((^uintptr)(&t.root), .Acquire))
		if sync.atomic_load_explicit(&t.global_epoch, .Acquire) == ep {
			return Code_Snapshot{root = root, epoch = ep, reader_slot = slot}
		}
	}
}

code_snapshot_release :: proc(t: ^Code_ART, snap: Code_Snapshot) {
	sync.atomic_store_explicit(&t.readers[snap.reader_slot].pinned_epoch, 0, .Release)
}

code_ebr_reclaim :: proc(t: ^Code_ART) {
	min_pinned := sync.atomic_load_explicit(&t.global_epoch, .Acquire)
	for i in 0..<MAX_READERS {
		pe := sync.atomic_load_explicit(&t.readers[i].pinned_epoch, .Acquire)
		if pe != 0 && pe < min_pinned { min_pinned = pe }
	}
	w := 0
	for r in t.retired {
		if r.retire_epoch < min_pinned {
			code_arena_destroy(r.arena)
		} else {
			t.retired[w] = r
			w += 1
		}
	}
	resize(&t.retired, w)
}

// ---- Node Helpers & Summaries ----

cnode_prefix_at :: #force_inline proc "contextless" (h: ^Code_Node_Header, idx: int) -> u8 {
	if h.prefix_len <= MAX_INLINE_PREFIX {
		return h.prefix_inline[idx]
	}
	return h.prefix_ext[idx]
}

cnode_set_prefix :: proc(a: ^Code_Arena, h: ^Code_Node_Header, pfx: []u8) {
	h.prefix_len = u16(len(pfx))
	h.prefix_ext = nil
	if len(pfx) == 0 { return }
	if len(pfx) <= MAX_INLINE_PREFIX {
		for b, i in pfx { h.prefix_inline[i] = b }
	} else {
		ext := code_arena_alloc_slice(a, u8, len(pfx))
		copy(ext, pfx)
		h.prefix_ext = ext
	}
}

slab_chain_summary :: proc "contextless" (head: ^Code_Slab_64) -> (min_l, max_l: u16, cm, am, hm: u64, has_any: bool) {
	min_l = max(u16)
	for cur := head; cur != nil; cur = cur.overflow_next {
		if cur.count == 0 { continue }
		has_any = true
		if cur.min_len < min_l { min_l = cur.min_len }
		if cur.max_len > max_l { max_l = cur.max_len }
		cm |= cur.char_mask_or
		am |= cur.acl_mask_or
		hm |= cur.hump_mask_or
	}
	if !has_any { min_l = 0 }
	return
}

cnode_recompute_summary :: proc "contextless" (h: ^Code_Node_Header) {
	min_l, max_l, cm, am, hm, has_any := slab_chain_summary(h.terminals)
	if !has_any { min_l = max(u16) }

	add_child :: #force_inline proc "contextless" (ref: Code_Ref, min_l, max_l: ^u16, cm, am, hm: ^u64, has_any: ^bool) {
		if ref == 0 { return }
		if cref_is_leaf(ref) {
			cmin, cmax, ccm, cam, chm, ok := slab_chain_summary(as_leaf(ref))
			if !ok { return }
			has_any^ = true
			if cmin < min_l^ { min_l^ = cmin }
			if cmax > max_l^ { max_l^ = cmax }
			cm^ |= ccm; am^ |= cam; hm^ |= chm
		} else {
			ch := as_header(ref)
			has_any^ = true
			if ch.min_len < min_l^ { min_l^ = ch.min_len }
			if ch.max_len > max_l^ { max_l^ = ch.max_len }
			cm^ |= ch.char_mask_or; am^ |= ch.acl_mask_or; hm^ |= ch.hump_mask_or
		}
	}

	switch h.kind {
	case .Node4:
		n := (^Code_Node4)(h)
		for i in 0..<int(n.child_count) { add_child(n.children[i], &min_l, &max_l, &cm, &am, &hm, &has_any) }
	case .Node16:
		n := (^Code_Node16)(h)
		for i in 0..<int(n.child_count) { add_child(n.children[i], &min_l, &max_l, &cm, &am, &hm, &has_any) }
	case .Node48:
		n := (^Code_Node48)(h)
		for i in 0..<48 { add_child(n.children[i], &min_l, &max_l, &cm, &am, &hm, &has_any) }
	case .Node256:
		n := (^Code_Node256)(h)
		for i in 0..<256 { add_child(n.children[i], &min_l, &max_l, &cm, &am, &hm, &has_any) }
	case .Leaf_Slab:
	}

	h.min_len = min_l if has_any else 0
	h.max_len = max_l
	h.char_mask_or = cm
	h.acl_mask_or = am
	h.hump_mask_or = hm
}

cnode_find_child :: #force_inline proc "contextless" (h: ^Code_Node_Header, b: u8) -> Code_Ref {
	switch h.kind {
	case .Node4:
		n := (^Code_Node4)(h)
		for i in 0..<int(n.child_count) {
			if n.keys[i] == b { return n.children[i] }
		}
	case .Node16:
		n := (^Code_Node16)(h)
		vec := simd.from_array(n.keys)
		eq := simd.lanes_eq(vec, (#simd[16]u8)(b))
		mask := transmute(u16)simd.extract_msbs(eq)
		valid := u16((u32(1) << uint(n.child_count)) - 1)
		hit := mask & valid
		if hit != 0 {
			return n.children[bits.trailing_zeros(hit)]
		}
	case .Node48:
		n := (^Code_Node48)(h)
		slot := n.index[b]
		if slot != 0xff { return n.children[slot] }
	case .Node256:
		return (^Code_Node256)(h).children[b]
	case .Leaf_Slab:
	}
	return 0
}

cnode_copy_common :: proc(a: ^Code_Arena, dst, src: ^Code_Node_Header) {
	dst.acl_mask_or = src.acl_mask_or
	dst.char_mask_or = src.char_mask_or
	dst.hump_mask_or = src.hump_mask_or
	dst.created_epoch = src.created_epoch
	dst.terminals = src.terminals
	dst.min_len = src.min_len
	dst.max_len = src.max_len
	dst.prefix_len = src.prefix_len
	dst.prefix_inline = src.prefix_inline
	if src.prefix_ext != nil {
		ext := code_arena_alloc_slice(a, u8, len(src.prefix_ext))
		copy(ext, src.prefix_ext)
		dst.prefix_ext = ext
	}
}

cnode_clone :: proc(a: ^Code_Arena, src: ^Code_Node_Header) -> ^Code_Node_Header {
	switch src.kind {
	case .Node4:
		dst := code_arena_alloc(a, Code_Node4)
		dst^ = (^Code_Node4)(src)^
		if src.prefix_ext != nil { cnode_set_prefix(a, &dst.hdr, src.prefix_ext) }
		return &dst.hdr
	case .Node16:
		dst := code_arena_alloc(a, Code_Node16)
		dst^ = (^Code_Node16)(src)^
		if src.prefix_ext != nil { cnode_set_prefix(a, &dst.hdr, src.prefix_ext) }
		return &dst.hdr
	case .Node48:
		dst := code_arena_alloc(a, Code_Node48)
		dst^ = (^Code_Node48)(src)^
		if src.prefix_ext != nil { cnode_set_prefix(a, &dst.hdr, src.prefix_ext) }
		return &dst.hdr
	case .Node256:
		dst := code_arena_alloc(a, Code_Node256)
		dst^ = (^Code_Node256)(src)^
		if src.prefix_ext != nil { cnode_set_prefix(a, &dst.hdr, src.prefix_ext) }
		return &dst.hdr
	case .Leaf_Slab:
	}
	return nil
}

cnode_clone_for_tx :: #force_inline proc(a: ^Code_Arena, old_h: ^Code_Node_Header, tx_epoch: u64) -> ^Code_Node_Header {
	if old_h.created_epoch == tx_epoch { return old_h }
	nh := cnode_clone(a, old_h)
	nh.created_epoch = tx_epoch
	return nh
}

cnode_replace_child :: proc "contextless" (h: ^Code_Node_Header, b: u8, child: Code_Ref) {
	switch h.kind {
	case .Node4:
		n := (^Code_Node4)(h)
		for i in 0..<int(n.child_count) { if n.keys[i] == b { n.children[i] = child; return } }
	case .Node16:
		n := (^Code_Node16)(h)
		for i in 0..<int(n.child_count) { if n.keys[i] == b { n.children[i] = child; return } }
	case .Node48:
		n := (^Code_Node48)(h)
		slot := n.index[b]
		if slot != 0xff { n.children[slot] = child }
	case .Node256:
		(^Code_Node256)(h).children[b] = child
	case .Leaf_Slab:
	}
}

cnode_insert_child :: proc(a: ^Code_Arena, h: ^Code_Node_Header, b: u8, child: Code_Ref) -> ^Code_Node_Header {
	switch h.kind {
	case .Node4:
		n := (^Code_Node4)(h)
		if int(n.child_count) < 4 {
			pos := int(n.child_count)
			for pos > 0 && n.keys[pos - 1] > b {
				n.keys[pos] = n.keys[pos - 1]
				n.children[pos] = n.children[pos - 1]
				pos -= 1
			}
			n.keys[pos] = b
			n.children[pos] = child
			n.child_count += 1
			return h
		}
		n16 := code_arena_alloc(a, Code_Node16)
		n16.kind = .Node16
		cnode_copy_common(a, &n16.hdr, h)
		n16.child_count = 4
		for i in 0..<4 { n16.keys[i] = n.keys[i]; n16.children[i] = n.children[i] }
		return cnode_insert_child(a, &n16.hdr, b, child)

	case .Node16:
		n := (^Code_Node16)(h)
		if int(n.child_count) < 16 {
			pos := int(n.child_count)
			for pos > 0 && n.keys[pos - 1] > b {
				n.keys[pos] = n.keys[pos - 1]
				n.children[pos] = n.children[pos - 1]
				pos -= 1
			}
			n.keys[pos] = b
			n.children[pos] = child
			n.child_count += 1
			return h
		}
		n48 := code_arena_alloc(a, Code_Node48)
		n48.kind = .Node48
		cnode_copy_common(a, &n48.hdr, h)
		for i in 0..<256 { n48.index[i] = 0xff }
		n48.child_count = 16
		for i in 0..<16 {
			n48.index[n.keys[i]] = u8(i)
			n48.children[i] = n.children[i]
		}
		return cnode_insert_child(a, &n48.hdr, b, child)

	case .Node48:
		n := (^Code_Node48)(h)
		if int(n.child_count) < 48 {
			slot := -1
			for i in 0..<48 { if n.children[i] == 0 { slot = i; break } }
			n.index[b] = u8(slot)
			n.children[slot] = child
			n.child_count += 1
			return h
		}
		n256 := code_arena_alloc(a, Code_Node256)
		n256.kind = .Node256
		cnode_copy_common(a, &n256.hdr, h)
		n256.child_count = n.child_count
		for c in 0..<256 {
			slot := n.index[c]
			if slot != 0xff { n256.children[c] = n.children[slot] }
		}
		return cnode_insert_child(a, &n256.hdr, b, child)

	case .Node256:
		n := (^Code_Node256)(h)
		if n.children[b] == 0 { n.child_count += 1 }
		n.children[b] = child
		return h

	case .Leaf_Slab:
	}
	return h
}

cnode_remove_child :: proc "contextless" (h: ^Code_Node_Header, b: u8) {
	switch h.kind {
	case .Node4:
		n := (^Code_Node4)(h)
		for i in 0..<int(n.child_count) {
			if n.keys[i] == b {
				for j := i; j + 1 < int(n.child_count); j += 1 {
					n.keys[j] = n.keys[j + 1]
					n.children[j] = n.children[j + 1]
				}
				n.child_count -= 1
				n.children[n.child_count] = 0
				return
			}
		}
	case .Node16:
		n := (^Code_Node16)(h)
		for i in 0..<int(n.child_count) {
			if n.keys[i] == b {
				for j := i; j + 1 < int(n.child_count); j += 1 {
					n.keys[j] = n.keys[j + 1]
					n.children[j] = n.children[j + 1]
				}
				n.child_count -= 1
				n.children[n.child_count] = 0
				return
			}
		}
	case .Node48:
		n := (^Code_Node48)(h)
		slot := n.index[b]
		if slot != 0xff {
			n.index[b] = 0xff
			n.children[slot] = 0
			n.child_count -= 1
		}
	case .Node256:
		n := (^Code_Node256)(h)
		if n.children[b] != 0 {
			n.children[b] = 0
			n.child_count -= 1
		}
	case .Leaf_Slab:
	}
}

// ---- Leaf Slab CoW / Same-Epoch Operations ----

cslab_sorted_find :: proc "contextless" (slab: ^Code_Slab_64, suffix: []u8, sym_id: u64) -> (pos: int, found: bool) {
	lo, hi := 0, int(slab.count)
	for lo < hi {
		mid := lo + ((hi - lo) >> 1)
		cmp := code_slab_cmp_slot(slab, slab.sorted_order[mid], suffix, sym_id)
		if cmp == 0 { return mid, true }
		if cmp < 0 { lo = mid + 1 } else { hi = mid }
	}
	return lo, false
}

cslab_tx_append :: proc(
	a:          ^Code_Arena,
	old_slab:   ^Code_Slab_64,
	prefix_len: u16,
	cs:         ^Canonical_Symbol,
	sym:        Code_Symbol_Input,
	tx_epoch:   u64,
) -> ^Code_Slab_64 {
	in_place := old_slab.created_epoch == tx_epoch
	ns: ^Code_Slab_64
	if in_place {
		ns = old_slab
	} else {
		ns = code_arena_alloc(a, Code_Slab_64)
		ns^ = old_slab^
		ns.created_epoch = tx_epoch
	}
	ns.prefix_len = prefix_len

	suf := cs.canon_buf[int(prefix_len) : int(cs.canon_len)]
	pos, found := cslab_sorted_find(ns, suf, sym.sym_id)
	if found {
		slot := ns.sorted_order[pos]
		ns.row_acls[slot] = sym.acl_mask
		ns.file_ids[slot] = sym.file_id
		code_slab_recompute_summary(ns)
		return ns
	}

	cnt := int(ns.count)
	slot := u8(cnt)
	need_c := int(ns.used_canon) + len(suf)
	if !in_place || need_c > len(ns.canon_buf) {
		alloc_c := max(need_c * 2, SLAB_CAP * max(len(suf), 12))
		buf := code_arena_alloc_slice(a, u8, alloc_c)
		if ns.used_canon > 0 { copy(buf[:ns.used_canon], ns.canon_buf[:ns.used_canon]) }
		ns.canon_buf = buf
	}
	need_o := int(ns.used_orig) + len(sym.qualified)
	if !in_place || need_o > len(ns.orig_buf) {
		alloc_o := max(need_o * 2, SLAB_CAP * max(len(sym.qualified), 24))
		buf := code_arena_alloc_slice(a, u8, alloc_o)
		if ns.used_orig > 0 { copy(buf[:ns.used_orig], ns.orig_buf[:ns.used_orig]) }
		ns.orig_buf = buf
	}

	ns.canon_offs[slot] = ns.used_canon
	if len(suf) > 0 {
		copy(ns.canon_buf[ns.used_canon : int(ns.used_canon) + len(suf)], suf)
		ns.used_canon += u32(len(suf))
	}
	ns.orig_offs[slot] = ns.used_orig
	if len(sym.qualified) > 0 {
		copy(ns.orig_buf[ns.used_orig : int(ns.used_orig) + len(sym.qualified)], sym.qualified)
		ns.used_orig += u32(len(sym.qualified))
	}

	ns.canon_lens[slot] = cs.canon_len
	ns.orig_lens[slot] = u16(len(sym.qualified))
	ns.leaf_starts[slot] = cs.leaf_start
	ns.sym_ids[slot] = sym.sym_id
	ns.file_ids[slot] = sym.file_id
	ns.row_acls[slot] = sym.acl_mask
	ns.row_humps[slot] = cs.hump_mask
	ns.boundary_bits[slot] = cs.boundary_bits
	code_slab_set_plane(ns, slot, cs.char_mask)

	for j := cnt; j > pos; j -= 1 { ns.sorted_order[j] = ns.sorted_order[j - 1] }
	ns.sorted_order[pos] = slot
	ns.count = u8(cnt + 1)
	if ns.count == 1 {
		ns.min_len = cs.canon_len
		ns.max_len = cs.canon_len
		ns.char_mask_or = cs.char_mask
		ns.acl_mask_or = sym.acl_mask
		ns.hump_mask_or = cs.hump_mask
	} else {
		if cs.canon_len < ns.min_len { ns.min_len = cs.canon_len }
		if cs.canon_len > ns.max_len { ns.max_len = cs.canon_len }
		ns.char_mask_or |= cs.char_mask
		ns.acl_mask_or |= sym.acl_mask
		ns.hump_mask_or |= cs.hump_mask
	}
	return ns
}

// Append into a linked terminal slab chain (handles >64 symbols with identical canonical leaf cleanly!).
cslab_chain_insert :: proc(
	a:          ^Code_Arena,
	head:       ^Code_Slab_64,
	prefix_len: u16,
	cs:         ^Canonical_Symbol,
	sym:        Code_Symbol_Input,
	tx_epoch:   u64,
	inserted:   ^bool,
) -> ^Code_Slab_64 {
	if head == nil {
		inserted^ = true
		ns := code_arena_alloc(a, Code_Slab_64)
		ns.created_epoch = tx_epoch
		ns.prefix_len = prefix_len
		return cslab_tx_append(a, ns, prefix_len, cs, sym, tx_epoch)
	}
	suf := cs.canon_buf[int(prefix_len) : int(cs.canon_len)]
	if _, found := cslab_sorted_find(head, suf, sym.sym_id); found || int(head.count) < SLAB_CAP {
		if !found { inserted^ = true }
		return cslab_tx_append(a, head, prefix_len, cs, sym, tx_epoch)
	}
	inserted^ = true
	ns := code_arena_alloc(a, Code_Slab_64)
	ns.created_epoch = tx_epoch
	ns.prefix_len = prefix_len
	ns.overflow_next = head
	return cslab_tx_append(a, ns, prefix_len, cs, sym, tx_epoch)
}

cslab_chain_remove :: proc(
	a:        ^Code_Arena,
	head:     ^Code_Slab_64,
	suffix:   []u8,
	sym_id:   u64,
	tx_epoch: u64,
	removed:  ^bool,
) -> ^Code_Slab_64 {
	if head == nil { return nil }
	if pos, found := cslab_sorted_find(head, suffix, sym_id); found {
		removed^ = true
		if head.count == 1 {
			return head.overflow_next
		}
		ns: ^Code_Slab_64
		if head.created_epoch == tx_epoch {
			ns = head
		} else {
			ns = code_arena_alloc(a, Code_Slab_64)
			ns^ = head^
			ns.created_epoch = tx_epoch
		}
		cnt := int(ns.count)
		slot := ns.sorted_order[pos]
		last := u8(cnt - 1)
		for j := pos; j + 1 < cnt; j += 1 { ns.sorted_order[j] = ns.sorted_order[j + 1] }
		ns.sorted_order[cnt - 1] = 0
		code_slab_swap_remove(ns, slot)
		if slot != last {
			for j in 0..<int(ns.count) {
				if ns.sorted_order[j] == last { ns.sorted_order[j] = slot; break }
			}
		}
		return ns
	}
	if head.overflow_next == nil { return head }
	nxt := cslab_chain_remove(a, head.overflow_next, suffix, sym_id, tx_epoch, removed)
	if !removed^ { return head }
	ns: ^Code_Slab_64
	if head.created_epoch == tx_epoch {
		ns = head
	} else {
		ns = code_arena_alloc(a, Code_Slab_64)
		ns^ = head^
		ns.created_epoch = tx_epoch
	}
	ns.overflow_next = nxt
	return ns
}

// Splits a full 64-key leaf slab + 1 incoming symbol into an internal node + child slabs (or chains if all 65 share identical canonical leaf).
cslab_split_with_insert :: proc(
	a:           ^Code_Arena,
	old_slab:    ^Code_Slab_64,
	full_prefix: []u8,
	cs:          ^Canonical_Symbol,
	sym:         Code_Symbol_Input,
	tx_epoch:    u64,
) -> Code_Ref {
	depth := int(old_slab.prefix_len)
	Entry :: struct {
		canon:         []u8,
		orig:          string,
		sym_id:        u64,
		file_id:       u32,
		acl_mask:      u64,
		char_mask:     u64,
		hump_mask:     u64,
		boundary_bits: u32,
		leaf_start:    u16,
	}
	entries := make([dynamic]Entry, 0, SLAB_CAP + 1)
	defer {
		for e in entries { delete(e.canon) }
		delete(entries)
	}

	for i in 0..<int(old_slab.count) {
		slot := old_slab.sorted_order[i]
		suf := code_slab_canon_suffix(old_slab, slot)
		fk := make([]u8, len(full_prefix) + len(suf))
		copy(fk[:len(full_prefix)], full_prefix)
		copy(fk[len(full_prefix):], suf)
		append(&entries, Entry{
			canon         = fk,
			orig          = code_slab_orig_str(old_slab, slot),
			sym_id        = old_slab.sym_ids[slot],
			file_id       = old_slab.file_ids[slot],
			acl_mask      = old_slab.row_acls[slot],
			char_mask     = old_slab.row_masks[slot],
			hump_mask     = old_slab.row_humps[slot],
			boundary_bits = old_slab.boundary_bits[slot],
			leaf_start    = old_slab.leaf_starts[slot],
		})
	}
	nk := make([]u8, int(cs.canon_len))
	copy(nk, cs.canon_buf[:int(cs.canon_len)])
	append(&entries, Entry{
		canon         = nk,
		orig          = sym.qualified,
		sym_id        = sym.sym_id,
		file_id       = sym.file_id,
		acl_mask      = sym.acl_mask,
		char_mask     = cs.char_mask,
		hump_mask     = cs.hump_mask,
		boundary_bits = cs.boundary_bits,
		leaf_start    = cs.leaf_start,
	})

	// Longest common prefix across all 65 canonical leaves starting at `depth`
	min_total := len(entries[0].canon)
	for e in entries { if len(e.canon) < min_total { min_total = len(e.canon) } }
	lcp := 0
	for depth + lcp < min_total {
		ch := entries[0].canon[depth + lcp]
		same := true
		for i in 1..<len(entries) {
			if entries[i].canon[depth + lcp] != ch { same = false; break }
		}
		if !same { break }
		lcp += 1
	}

	split_depth := depth + lcp
	// If ALL 65 entries have the exact same canonical leaf (e.g. 65 `fn open()` methods!), chain overflow slab cleanly!
	all_exact_same := true
	for e in entries {
		if len(e.canon) != split_depth { all_exact_same = false; break }
	}
	if all_exact_same {
		ns := code_arena_alloc(a, Code_Slab_64)
		ns.created_epoch = tx_epoch
		ns.prefix_len = u16(depth)
		ns.overflow_next = old_slab
		return make_leaf_ref(cslab_tx_append(a, ns, u16(depth), cs, sym, tx_epoch))
	}

	new_node := code_arena_alloc(a, Code_Node4)
	new_node.kind = .Node4
	new_node.created_epoch = tx_epoch
	cnode_set_prefix(a, &new_node.hdr, entries[0].canon[depth : split_depth])

	Group :: struct { edge: u8, items: [dynamic]int }
	groups := make([dynamic]Group)
	defer {
		for &g in groups { delete(g.items) }
		delete(groups)
	}

	term_chain: ^Code_Slab_64 = nil
	for e, idx in entries {
		if len(e.canon) == split_depth {
			e_cs := Canonical_Symbol{
				canon_len     = u16(len(e.canon)),
				leaf_start    = e.leaf_start,
				char_mask     = e.char_mask,
				hump_mask     = e.hump_mask,
				boundary_bits = e.boundary_bits,
			}
			copy(e_cs.canon_buf[:len(e.canon)], e.canon)
			dummy_ins := false
			term_chain = cslab_chain_insert(a, term_chain, u16(split_depth), &e_cs, Code_Symbol_Input{
				sym_id = e.sym_id, file_id = e.file_id, acl_mask = e.acl_mask, qualified = e.orig,
			}, tx_epoch, &dummy_ins)
			continue
		}
		ch := e.canon[split_depth]
		placed := false
		for &g in groups {
			if g.edge == ch { append(&g.items, idx); placed = true; break }
		}
		if !placed {
			ng := Group{edge = ch, items = make([dynamic]int, 0, 8)}
			append(&ng.items, idx)
			append(&groups, ng)
		}
	}
	new_node.terminals = term_chain

	cur_hdr := &new_node.hdr
	child_depth := split_depth + 1
	for g in groups {
		cslab := code_arena_alloc(a, Code_Slab_64)
		cslab.created_epoch = tx_epoch
		cslab.prefix_len = u16(child_depth)
		for idx in g.items {
			e := entries[idx]
			e_cs := Canonical_Symbol{
				canon_len     = u16(len(e.canon)),
				leaf_start    = e.leaf_start,
				char_mask     = e.char_mask,
				hump_mask     = e.hump_mask,
				boundary_bits = e.boundary_bits,
			}
			copy(e_cs.canon_buf[:len(e.canon)], e.canon)
			cslab = cslab_tx_append(a, cslab, u16(child_depth), &e_cs, Code_Symbol_Input{
				sym_id = e.sym_id, file_id = e.file_id, acl_mask = e.acl_mask, qualified = e.orig,
			}, tx_epoch)
		}
		cur_hdr = cnode_insert_child(a, cur_hdr, g.edge, make_leaf_ref(cslab))
	}
	// Preserve any pre-existing overflow chain on old_slab by re-inserting if present (rare >64 identical leaf edge)
	if old_slab.overflow_next != nil {
		// Move old_slab.overflow_next into terminals if split_depth == old_slab.prefix_len
		if split_depth == depth {
			if cur_hdr.terminals == nil {
				cur_hdr.terminals = old_slab.overflow_next
			} else {
				tail := cur_hdr.terminals
				for tail.overflow_next != nil { tail = tail.overflow_next }
				tail.overflow_next = old_slab.overflow_next
			}
		}
	}
	cnode_recompute_summary(cur_hdr)
	return make_int_ref(cur_hdr)
}

// ---- Recursive Insert & Delete with Same-Epoch In-Place Mutation & O(1) Insert Summaries ----

code_insert_rec :: proc(
	a:        ^Code_Arena,
	ref:      Code_Ref,
	cs:       ^Canonical_Symbol,
	sym:      Code_Symbol_Input,
	depth:    int,
	tx_epoch: u64,
	inserted: ^bool,
) -> Code_Ref {
	key := cs.canon_buf[:int(cs.canon_len)]
	if ref == 0 {
		inserted^ = true
		ns := code_arena_alloc(a, Code_Slab_64)
		ns.created_epoch = tx_epoch
		ns.prefix_len = u16(depth)
		return make_leaf_ref(cslab_tx_append(a, ns, u16(depth), cs, sym, tx_epoch))
	}

	if cref_is_leaf(ref) {
		slab := as_leaf(ref)
		suf := key[depth:]
		if _, found := cslab_sorted_find(slab, suf, sym.sym_id); found || int(slab.count) < SLAB_CAP {
			if !found { inserted^ = true }
			return make_leaf_ref(cslab_tx_append(a, slab, u16(depth), cs, sym, tx_epoch))
		}
		inserted^ = true
		return cslab_split_with_insert(a, slab, key[:depth], cs, sym, tx_epoch)
	}

	old_h := as_header(ref)
	plen := int(old_h.prefix_len)
	mismatch := 0
	for mismatch < plen && depth + mismatch < len(key) {
		if cnode_prefix_at(old_h, mismatch) != key[depth + mismatch] { break }
		mismatch += 1
	}

	if mismatch < plen {
		inserted^ = true
		split_n := code_arena_alloc(a, Code_Node4)
		split_n.kind = .Node4
		split_n.created_epoch = tx_epoch
		cnode_set_prefix(a, &split_n.hdr, key[depth : depth + mismatch])

		old_edge := cnode_prefix_at(old_h, mismatch)
		old_clone := cnode_clone_for_tx(a, old_h, tx_epoch)
		rem_start := mismatch + 1
		if rem_start <= plen {
			rem_buf: [MAX_CANON_LEN]u8
			rlen := plen - rem_start
			for i in 0..<rlen { rem_buf[i] = cnode_prefix_at(old_clone, rem_start + i) }
			cnode_set_prefix(a, old_clone, rem_buf[:rlen])
		}
		cur_hdr := cnode_insert_child(a, &split_n.hdr, old_edge, make_int_ref(old_clone))

		if depth + mismatch == len(key) {
			dummy := false
			cur_hdr.terminals = cslab_chain_insert(a, cur_hdr.terminals, u16(depth + mismatch), cs, sym, tx_epoch, &dummy)
		} else {
			new_leaf := code_insert_rec(a, 0, cs, sym, depth + mismatch + 1, tx_epoch, inserted)
			cur_hdr = cnode_insert_child(a, cur_hdr, key[depth + mismatch], new_leaf)
		}
		cnode_recompute_summary(cur_hdr)
		return make_int_ref(cur_hdr)
	}

	new_h := cnode_clone_for_tx(a, old_h, tx_epoch)
	next_depth := depth + plen
	klen := cs.canon_len
	if next_depth == len(key) {
		new_h.terminals = cslab_chain_insert(a, new_h.terminals, u16(next_depth), cs, sym, tx_epoch, inserted)
	} else {
		edge := key[next_depth]
		child := cnode_find_child(new_h, edge)
		if child == 0 {
			new_child := code_insert_rec(a, 0, cs, sym, next_depth + 1, tx_epoch, inserted)
			new_h = cnode_insert_child(a, new_h, edge, new_child)
		} else {
			new_child := code_insert_rec(a, child, cs, sym, next_depth + 1, tx_epoch, inserted)
			if new_child != child { cnode_replace_child(new_h, edge, new_child) }
		}
	}
	// O(1) monotonic summary update on insert (no 256-child scan!)
	if new_h.min_len == 0 || klen < new_h.min_len { new_h.min_len = klen }
	if klen > new_h.max_len { new_h.max_len = klen }
	new_h.char_mask_or |= cs.char_mask
	new_h.acl_mask_or |= sym.acl_mask
	new_h.hump_mask_or |= cs.hump_mask
	return make_int_ref(new_h)
}

code_delete_rec :: proc(
	a:        ^Code_Arena,
	ref:      Code_Ref,
	key:      []u8,
	sym_id:   u64,
	depth:    int,
	tx_epoch: u64,
	removed:  ^bool,
) -> Code_Ref {
	if ref == 0 { return 0 }
	if cref_is_leaf(ref) {
		head := as_leaf(ref)
		new_head := cslab_chain_remove(a, head, key[depth:], sym_id, tx_epoch, removed)
		if new_head == nil { return 0 }
		return make_leaf_ref(new_head)
	}

	old_h := as_header(ref)
	plen := int(old_h.prefix_len)
	if depth + plen > len(key) { return ref }
	for i in 0..<plen {
		if cnode_prefix_at(old_h, i) != key[depth + i] { return ref }
	}
	next_depth := depth + plen

	if next_depth == len(key) {
		if old_h.terminals == nil { return ref }
		new_t := cslab_chain_remove(a, old_h.terminals, nil, sym_id, tx_epoch, removed)
		if !removed^ { return ref }
		if new_t == nil && old_h.child_count == 0 { return 0 }
		new_h := cnode_clone_for_tx(a, old_h, tx_epoch)
		new_h.terminals = new_t
		cnode_recompute_summary(new_h)
		return make_int_ref(new_h)
	}

	edge := key[next_depth]
	old_child := cnode_find_child(old_h, edge)
	if old_child == 0 { return ref }
	new_child := code_delete_rec(a, old_child, key, sym_id, next_depth + 1, tx_epoch, removed)
	if !removed^ { return ref }

	new_h := cnode_clone_for_tx(a, old_h, tx_epoch)
	if new_child == 0 {
		cnode_remove_child(new_h, edge)
		if new_h.child_count == 0 && new_h.terminals == nil { return 0 }
	} else if new_child != old_child {
		cnode_replace_child(new_h, edge, new_child)
	}
	cnode_recompute_summary(new_h)
	return make_int_ref(new_h)
}

// ---- Native File-Scoped CoW Transaction ----

File_Journal_Entry :: struct {
	file_id:     u32,
	existed:     bool,
	old_records: [dynamic]File_Sym_Record,
}

Code_Txn :: struct {
	tree:         ^Code_ART,
	arena:        ^Code_Arena,
	tx_epoch:     u64,
	saved_chunks: int,
	saved_used:   int,
	saved_total:  int,
	base_root:    Code_Ref,
	work_root:    Code_Ref,
	symbol_count: u64,
	file_journal: [dynamic]File_Journal_Entry,
	touched:      map[u32]bool,
}

code_tx_begin :: proc(t: ^Code_ART) -> Code_Txn {
	sync.mutex_lock(&t.write_lock)
	a := t.cur_arena
	sc := len(a.chunks)
	su := a.chunks[sc - 1].used if sc > 0 else 0
	t.next_tx_epoch += 1
	return Code_Txn{
		tree         = t,
		arena        = a,
		tx_epoch     = t.next_tx_epoch,
		saved_chunks = sc,
		saved_used   = su,
		saved_total  = a.total_allocated,
		base_root    = t.root,
		work_root    = t.root,
		symbol_count = t.symbol_count,
		file_journal = make([dynamic]File_Journal_Entry),
		touched      = make(map[u32]bool),
	}
}

code_tx_insert_symbol :: proc(tx: ^Code_Txn, sym: Code_Symbol_Input) {
	cs := canonicalize_symbol(sym.qualified)
	if cs.canon_len == 0 { return }
	inserted := false
	tx.work_root = code_insert_rec(tx.arena, tx.work_root, &cs, sym, 0, tx.tx_epoch, &inserted)
	if inserted { tx.symbol_count += 1 }
}

// Native File-Scoped Replacement: deletes old symbols owned by `file_id`, inserts `new_syms`, all inside ONE CoW tx!
code_tx_replace_file :: proc(tx: ^Code_Txn, file_id: u32, new_syms: []Code_Symbol_Input) {
	t := tx.tree
	if !tx.touched[file_id] {
		tx.touched[file_id] = true
		if existing, ok := t.file_index[file_id]; ok {
			append(&tx.file_journal, File_Journal_Entry{
				file_id     = file_id,
				existed     = true,
				old_records = existing,
			})
			// Remove old symbols owned by file_id from work_root
			for rec in existing {
				removed := false
				tx.work_root = code_delete_rec(tx.arena, tx.work_root, rec.canon_key, rec.sym_id, 0, tx.tx_epoch, &removed)
				if removed { tx.symbol_count -= 1 }
			}
			delete_key(&t.file_index, file_id)
		} else {
			append(&tx.file_journal, File_Journal_Entry{file_id = file_id, existed = false})
		}
	} else {
		// File replaced multiple times within the same transaction: delete current uncommitted records
		if cur, ok := &t.file_index[file_id]; ok {
			for rec in cur^ {
				removed := false
				tx.work_root = code_delete_rec(tx.arena, tx.work_root, rec.canon_key, rec.sym_id, 0, tx.tx_epoch, &removed)
				if removed { tx.symbol_count -= 1 }
			}
			free_file_records(cur)
			delete_key(&t.file_index, file_id)
		}
	}

	if len(new_syms) == 0 { return }
	new_recs := make([dynamic]File_Sym_Record, 0, len(new_syms))
	for sym_in in new_syms {
		sym := sym_in
		sym.file_id = file_id
		cs := canonicalize_symbol(sym.qualified)
		if cs.canon_len == 0 { continue }
		inserted := false
		tx.work_root = code_insert_rec(tx.arena, tx.work_root, &cs, sym, 0, tx.tx_epoch, &inserted)
		if inserted { tx.symbol_count += 1 }
		kcopy := make([]u8, int(cs.canon_len))
		copy(kcopy, cs.canon_buf[:int(cs.canon_len)])
		append(&new_recs, File_Sym_Record{sym_id = sym.sym_id, canon_key = kcopy})
	}
	t.file_index[file_id] = new_recs
}

code_tx_commit :: proc(tx: ^Code_Txn) {
	t := tx.tree
	t.symbol_count = tx.symbol_count

	// Free superseded file_index records now that commit succeeds
	for &je in tx.file_journal {
		if je.existed { free_file_records(&je.old_records) }
	}
	delete(tx.file_journal)
	delete(tx.touched)

	old_ep := sync.atomic_load_explicit(&t.global_epoch, .Relaxed)
	sync.atomic_store_explicit((^uintptr)(&t.root), uintptr(tx.work_root), .Release)
	sync.atomic_store_explicit(&t.global_epoch, old_ep + 1, .Release)
	sync.atomic_thread_fence(.Seq_Cst)

	code_ebr_reclaim(t)
	sync.mutex_unlock(&t.write_lock)
	tx^ = {}
}

// Reclaims 100% of uncommitted arena memory AND restores `file_index` atomically!
code_tx_rollback :: proc(tx: ^Code_Txn) {
	t := tx.tree
	a := tx.arena
	for &je in tx.file_journal {
		if cur, ok := &t.file_index[je.file_id]; ok {
			free_file_records(cur)
			delete_key(&t.file_index, je.file_id)
		}
		if je.existed {
			t.file_index[je.file_id] = je.old_records
		}
	}
	delete(tx.file_journal)
	delete(tx.touched)

	for len(a.chunks) > tx.saved_chunks {
		chunk := pop(&a.chunks)
		delete(chunk.data)
	}
	if tx.saved_chunks > 0 {
		a.chunks[tx.saved_chunks - 1].used = tx.saved_used
	}
	a.total_allocated = tx.saved_total
	code_ebr_reclaim(t)
	sync.mutex_unlock(&t.write_lock)
	tx^ = {}
}

// ---- Unified Pre-Retrieval ACL-Native Code Search ----

Code_Match_Kind :: enum u8 {
	Exact_Qualified   = 0,
	Exact_Leaf_Case   = 1,
	Exact_Canon       = 2,
	Prefix            = 3,
	Camel_Hump        = 4,
	Qualified_Segment = 5,
	Fuzzy_Osa         = 6,
}

Code_Hit :: struct {
	sym_id:    u64,
	file_id:   u32,
	acl_mask:  u64,
	kind:      Code_Match_Kind,
	dist:      u8,
	score:     u32,
	qualified: string, // Borrows directly from pinned Code_Snapshot arena (zero alloc!)
}

Code_Search_Stats :: struct {
	visited_nodes:     u32,
	pruned_acl_nodes:  u32,
	pruned_hump_nodes: u32,
	evaluated_slabs:   u32,
}

Code_Search_Opts :: struct {
	principal_acl: u64,
	limit:         int,
	max_radius:    u8,
	policy:        Policy,
	allow_prefix:  bool,
	allow_hump:    bool,
}

Code_Wave_Frame :: struct {
	ref:         Code_Ref,
	depth:       u16,
	state:       Hyyro_State,
	prefix_done: bool,
}

Code_Search_Scratch :: struct {
	hits:       [dynamic]Code_Hit,
	seen_ids:   map[u64]int,
	wave_nodes: [MAX_RADIUS + 1][dynamic]Code_Wave_Frame,
	slab_hits:  [dynamic]Code_Slab_Hit,
}

code_scratch_init :: proc() -> Code_Search_Scratch {
	sc: Code_Search_Scratch
	sc.hits = make([dynamic]Code_Hit, 0, 64)
	sc.seen_ids = make(map[u64]int, 64)
	for c in 0..=MAX_RADIUS { sc.wave_nodes[c] = make([dynamic]Code_Wave_Frame, 0, 64) }
	sc.slab_hits = make([dynamic]Code_Slab_Hit, 0, 32)
	return sc
}

code_scratch_destroy :: proc(sc: ^Code_Search_Scratch) {
	delete(sc.hits)
	delete(sc.seen_ids)
	for c in 0..=MAX_RADIUS { delete(sc.wave_nodes[c]) }
	delete(sc.slab_hits)
	sc^ = {}
}

code_scratch_record_hit :: proc(sc: ^Code_Search_Scratch, hit: Code_Hit) {
	if idx, exists := sc.seen_ids[hit.sym_id]; exists {
		cur := &sc.hits[idx]
		better := hit.kind < cur.kind || (hit.kind == cur.kind && (hit.dist < cur.dist || (hit.dist == cur.dist && hit.score > cur.score)))
		if better { cur^ = hit }
		return
	}
	sc.seen_ids[hit.sym_id] = len(sc.hits)
	append(&sc.hits, hit)
}

has_qualifier_sep :: proc "contextless" (q: string) -> bool {
	for i in 0..<len(q) {
		b := q[i]
		if b == ':' || b == '.' || b == '/' { return true }
	}
	return false
}

// ACL-pruned prefix descent & subtree collection.
collect_prefix_subtree :: proc(
	ref:           Code_Ref,
	query_orig:    string,
	q_canon:       []u8,
	is_qualified:  bool,
	principal_acl: u64,
	limit:         int,
	sc:            ^Code_Search_Scratch,
	stats:         ^Code_Search_Stats,
) {
	if ref == 0 { return }
	if cref_is_leaf(ref) {
		for slab := as_leaf(ref); slab != nil; slab = slab.overflow_next {
			if (slab.acl_mask_or & principal_acl) == 0 {
				stats.pruned_acl_nodes += 1
				continue
			}
			stats.evaluated_slabs += 1
			for i in 0..<int(slab.count) {
				slot := slab.sorted_order[i]
				if (slab.row_acls[slot] & principal_acl) == 0 { continue }
				orig := code_slab_orig_str(slab, slot)
				if is_qualified {
					ok_q, ex_segs := match_qualified_segments(query_orig, orig)
					if !ok_q { continue }
					kind := Code_Match_Kind.Exact_Qualified if orig == query_orig else Code_Match_Kind.Qualified_Segment
					code_scratch_record_hit(sc, Code_Hit{
						sym_id = slab.sym_ids[slot], file_id = slab.file_ids[slot], acl_mask = slab.row_acls[slot],
						kind = kind, dist = 0, score = 1000 + u32(ex_segs) * 50, qualified = orig,
					})
				} else {
					clen := int(slab.canon_lens[slot])
					kind := Code_Match_Kind.Prefix
					score := u32(500)
					if clen == len(q_canon) {
						leaf_s := orig[int(slab.leaf_starts[slot]):]
						if leaf_s == query_orig {
							kind = .Exact_Leaf_Case
							score = 1000
						} else {
							kind = .Exact_Canon
							score = 900
						}
					}
					code_scratch_record_hit(sc, Code_Hit{
						sym_id = slab.sym_ids[slot], file_id = slab.file_ids[slot], acl_mask = slab.row_acls[slot],
						kind = kind, dist = 0, score = score, qualified = orig,
					})
				}
			}
		}
		return
	}

	h := as_header(ref)
	if (h.acl_mask_or & principal_acl) == 0 {
		stats.pruned_acl_nodes += 1
		return
	}
	stats.visited_nodes += 1
	if h.terminals != nil {
		collect_prefix_subtree(make_leaf_ref(h.terminals), query_orig, q_canon, is_qualified, principal_acl, limit, sc, stats)
	}
	switch h.kind {
	case .Node4:
		n := (^Code_Node4)(h)
		for i in 0..<int(n.child_count) { collect_prefix_subtree(n.children[i], query_orig, q_canon, is_qualified, principal_acl, limit, sc, stats) }
	case .Node16:
		n := (^Code_Node16)(h)
		for i in 0..<int(n.child_count) { collect_prefix_subtree(n.children[i], query_orig, q_canon, is_qualified, principal_acl, limit, sc, stats) }
	case .Node48:
		n := (^Code_Node48)(h)
		for b in 0..<256 {
			slot := n.index[b]
			if slot != 0xff { collect_prefix_subtree(n.children[slot], query_orig, q_canon, is_qualified, principal_acl, limit, sc, stats) }
		}
	case .Node256:
		n := (^Code_Node256)(h)
		for b in 0..<256 {
			if n.children[b] != 0 { collect_prefix_subtree(n.children[b], query_orig, q_canon, is_qualified, principal_acl, limit, sc, stats) }
		}
	case .Leaf_Slab:
	}
}

// Descend exact prefix `q_canon` in O(len) with 1-instruction ACL pruning at every step!
search_prefix_exact :: proc(
	root:          Code_Ref,
	query_orig:    string,
	q_canon:       []u8,
	is_qualified:  bool,
	allow_prefix:  bool,
	principal_acl: u64,
	limit:         int,
	sc:            ^Code_Search_Scratch,
	stats:         ^Code_Search_Stats,
) {
	ref := root
	depth := 0
	for ref != 0 {
		if cref_is_leaf(ref) {
			for slab := as_leaf(ref); slab != nil; slab = slab.overflow_next {
				if (slab.acl_mask_or & principal_acl) == 0 {
					stats.pruned_acl_nodes += 1
					continue
				}
				stats.evaluated_slabs += 1
				rem := q_canon[depth:]
				for i in 0..<int(slab.count) {
					slot := slab.sorted_order[i]
					if (slab.row_acls[slot] & principal_acl) == 0 { continue }
					suf := code_slab_canon_suffix(slab, slot)
					if len(suf) < len(rem) { continue }
					if !allow_prefix && len(suf) != len(rem) { continue }
					ok_p := true
					for k in 0..<len(rem) { if suf[k] != rem[k] { ok_p = false; break } }
					if !ok_p { continue }

					orig := code_slab_orig_str(slab, slot)
					if is_qualified {
						ok_q, ex_segs := match_qualified_segments(query_orig, orig)
						if !ok_q { continue }
						kind := Code_Match_Kind.Exact_Qualified if orig == query_orig else Code_Match_Kind.Qualified_Segment
						code_scratch_record_hit(sc, Code_Hit{
							sym_id = slab.sym_ids[slot], file_id = slab.file_ids[slot], acl_mask = slab.row_acls[slot],
							kind = kind, dist = 0, score = 1000 + u32(ex_segs) * 50, qualified = orig,
						})
					} else {
						kind := Code_Match_Kind.Prefix
						score := u32(500)
						if len(suf) == len(rem) {
							leaf_s := orig[int(slab.leaf_starts[slot]):]
							kind = .Exact_Leaf_Case if leaf_s == query_orig else .Exact_Canon
							score = 1000 if kind == .Exact_Leaf_Case else 900
						}
						code_scratch_record_hit(sc, Code_Hit{
							sym_id = slab.sym_ids[slot], file_id = slab.file_ids[slot], acl_mask = slab.row_acls[slot],
							kind = kind, dist = 0, score = score, qualified = orig,
						})
					}
				}
			}
			return
		}

		h := as_header(ref)
		if (h.acl_mask_or & principal_acl) == 0 {
			stats.pruned_acl_nodes += 1
			return
		}
		stats.visited_nodes += 1
		plen := int(h.prefix_len)
		rem_q := len(q_canon) - depth
		cmp_n := min(plen, rem_q)
		for i in 0..<cmp_n {
			if cnode_prefix_at(h, i) != q_canon[depth + i] { return }
		}
		if rem_q <= plen {
			if rem_q == plen && h.terminals != nil {
				collect_prefix_subtree(make_leaf_ref(h.terminals), query_orig, q_canon, is_qualified, principal_acl, limit, sc, stats)
			}
			if allow_prefix {
				collect_prefix_subtree(ref, query_orig, q_canon, is_qualified, principal_acl, limit, sc, stats)
			}
			return
		}
		depth += plen
		ref = cnode_find_child(h, q_canon[depth])
		depth += 1
	}
}

// ACL + Hump-Mask + Char-Mask + Bit-Plane pruned CamelCase / Acronym (`FBE`, `fbe`, `FastB`) and Qualified-Segment (`f::a::FBE`) search!
code_hit_better :: #force_inline proc "contextless" (a, b: Code_Hit) -> bool {
	if a.kind != b.kind { return a.kind < b.kind }
	if a.dist != b.dist { return a.dist < b.dist }
	if a.score != b.score { return a.score > b.score }
	return a.sym_id < b.sym_id
}

search_hump_rec :: proc(
	ref:           Code_Ref,
	query_orig:    string,
	q_canon:       []u8,
	q_hump_mask:   u64,
	q_char_mask:   u64,
	is_qualified:  bool,
	principal_acl: u64,
	limit:         int,
	sc:            ^Code_Search_Scratch,
	stats:         ^Code_Search_Stats,
) {
	if ref == 0 { return }
	if cref_is_leaf(ref) {
		for slab := as_leaf(ref); slab != nil; slab = slab.overflow_next {
			if (slab.acl_mask_or & principal_acl) == 0 {
				stats.pruned_acl_nodes += 1
				continue
			}
			if (q_hump_mask &~ slab.hump_mask_or) != 0 || (q_char_mask &~ slab.char_mask_or) != 0 {
				stats.pruned_hump_nodes += 1
				continue
			}
			// Intersect transposed 64-bit char_planes across all query chars in O(popcnt(q_char_mask))!
			cand := u64(0xffffffffffffffff) if slab.count == 64 else ((u64(1) << uint(slab.count)) - 1)
			m := q_char_mask
			for m != 0 && cand != 0 {
				b := bits.trailing_zeros(m)
				cand &= slab.planes[b]
				m &= m - 1
			}
			if cand == 0 {
				stats.pruned_hump_nodes += 1
				continue
			}
			stats.evaluated_slabs += 1
			for cand != 0 {
				slot := u8(bits.trailing_zeros(cand))
				cand &= cand - 1
				if (slab.row_acls[slot] & principal_acl) == 0 { continue }
				if (q_hump_mask &~ slab.row_humps[slot]) != 0 { continue }
				orig := code_slab_orig_str(slab, slot)
				if is_qualified {
					ok_q, ex_segs := match_qualified_segments(query_orig, orig)
					if !ok_q { continue }
					cand_hit := Code_Hit{
						sym_id = slab.sym_ids[slot], file_id = slab.file_ids[slot], acl_mask = slab.row_acls[slot],
						kind = .Qualified_Segment, dist = 0, score = 800 + u32(ex_segs) * 50, qualified = orig,
					}
					code_scratch_record_hit_bounded(sc, cand_hit, limit)
				} else {
					ok_h, bh := match_camel_hump_leaf(q_canon, orig[int(slab.leaf_starts[slot]):], slab.boundary_bits[slot])
					if !ok_h { continue }
					cand_hit := Code_Hit{
						sym_id = slab.sym_ids[slot], file_id = slab.file_ids[slot], acl_mask = slab.row_acls[slot],
						kind = .Camel_Hump, dist = 0, score = 700 + u32(bh) * 20, qualified = orig,
					}
					code_scratch_record_hit_bounded(sc, cand_hit, limit)
				}
			}
		}
		return
	}

	h := as_header(ref)
	if (h.acl_mask_or & principal_acl) == 0 {
		stats.pruned_acl_nodes += 1
		return
	}
	if (q_hump_mask &~ h.hump_mask_or) != 0 || (q_char_mask &~ h.char_mask_or) != 0 {
		stats.pruned_hump_nodes += 1
		return
	}
	stats.visited_nodes += 1
	if h.terminals != nil {
		search_hump_rec(make_leaf_ref(h.terminals), query_orig, q_canon, q_hump_mask, q_char_mask, is_qualified, principal_acl, limit, sc, stats)
	}
	switch h.kind {
	case .Node4:
		n := (^Code_Node4)(h)
		for i in 0..<int(n.child_count) { search_hump_rec(n.children[i], query_orig, q_canon, q_hump_mask, q_char_mask, is_qualified, principal_acl, limit, sc, stats) }
	case .Node16:
		n := (^Code_Node16)(h)
		for i in 0..<int(n.child_count) { search_hump_rec(n.children[i], query_orig, q_canon, q_hump_mask, q_char_mask, is_qualified, principal_acl, limit, sc, stats) }
	case .Node48:
		n := (^Code_Node48)(h)
		for b in 0..<256 {
			slot := n.index[b]
			if slot != 0xff { search_hump_rec(n.children[slot], query_orig, q_canon, q_hump_mask, q_char_mask, is_qualified, principal_acl, limit, sc, stats) }
		}
	case .Node256:
		n := (^Code_Node256)(h)
		for b in 0..<256 {
			if n.children[b] != 0 { search_hump_rec(n.children[b], query_orig, q_canon, q_hump_mask, q_char_mask, is_qualified, principal_acl, limit, sc, stats) }
		}
	case .Leaf_Slab:
	}
}

// Lossless top-k bounded hit recorder: avoids O(N) hash-map growth and sorting when thousands of symbols match a short acronym!
code_scratch_record_hit_bounded :: proc(sc: ^Code_Search_Scratch, hit: Code_Hit, limit: int) {
	if limit <= 0 || len(sc.hits) < limit {
		code_scratch_record_hit(sc, hit)
		return
	}
	if idx, exists := sc.seen_ids[hit.sym_id]; exists {
		if code_hit_better(hit, sc.hits[idx]) { sc.hits[idx] = hit }
		return
	}
	// Find worst hit currently in sc.hits[:limit] (limit is typically 10..50 -> tiny linear scan in L1!)
	worst_i := 0
	for i in 1..<len(sc.hits) {
		if code_hit_better(sc.hits[worst_i], sc.hits[i]) { worst_i = i }
	}
	if !code_hit_better(hit, sc.hits[worst_i]) { return }
	delete_key(&sc.seen_ids, sc.hits[worst_i].sym_id)
	sc.hits[worst_i] = hit
	sc.seen_ids[hit.sym_id] = worst_i
}

// ACL-Pruned 3-Bucket Wavefront for Fuzzy OSA k <= 2!
subtree_may_match_fuzzy :: #force_inline proc "contextless" (
	ref:           Code_Ref,
	q:             ^Code_Query_Compiled,
	principal_acl: u64,
	stats:         ^Code_Search_Stats,
) -> bool {
	if ref == 0 { return false }
	min_l, max_l: int
	mor, aor: u64
	if cref_is_leaf(ref) {
		s := as_leaf(ref)
		if s.count == 0 && s.overflow_next == nil { return false }
		cmin, cmax, ccm, cam, _, ok := slab_chain_summary(s)
		if !ok { return false }
		min_l, max_l, mor, aor = int(cmin), int(cmax), ccm, cam
	} else {
		h := as_header(ref)
		min_l, max_l, mor, aor = int(h.min_len), int(h.max_len), h.char_mask_or, h.acl_mask_or
	}
	if (aor & principal_acl) == 0 {
		stats.pruned_acl_nodes += 1
		return false
	}
	q_len := int(q.len)
	k := int(q.radius)
	if max_l + k < q_len || min_l > q_len + k { return false }
	if q_len == 0 { return min_l <= k }
	k_fwd := k - max(0, min_l - q_len)
	if k_fwd < 0 { return false }
	return int(bits.count_ones(q.mask &~ mor)) <= k_fwd
}

search_fuzzy_wavefront :: proc(
	root:          Code_Ref,
	q:             ^Code_Query_Compiled,
	principal_acl: u64,
	limit:         int,
	sc:            ^Code_Search_Scratch,
	stats:         ^Code_Search_Stats,
) {
	for c in 0..=MAX_RADIUS { clear(&sc.wave_nodes[c]) }
	if !subtree_may_match_fuzzy(root, q, principal_acl, stats) { return }
	append(&sc.wave_nodes[0], Code_Wave_Frame{ref = root, depth = 0, state = hyyro_init(q.len)})

	push_child :: #force_inline proc(
		sc: ^Code_Search_Scratch, q: ^Code_Query_Compiled, child: Code_Ref, b: u8,
		parent_st: Hyyro_State, parent_depth: u16, cur_cost: u8, principal_acl: u64, stats: ^Code_Search_Stats,
	) {
		st := parent_st
		hyyro_step(&st, q, b)
		nd := parent_depth + 1
		lb := hyyro_col_min(st, nd, q.len)
		if lb > u16(q.radius) { return }
		if !subtree_may_match_fuzzy(child, q, principal_acl, stats) { return }
		bucket := max(u8(lb), cur_cost)
		append(&sc.wave_nodes[bucket], Code_Wave_Frame{ref = child, depth = nd, state = st})
	}

	k := q.radius
	for cur_cost in u8(0)..=k {
		for len(sc.wave_nodes[cur_cost]) > 0 {
			frame := pop(&sc.wave_nodes[cur_cost])
			if cref_is_leaf(frame.ref) {
				for slab := as_leaf(frame.ref); slab != nil; slab = slab.overflow_next {
					if (slab.acl_mask_or & principal_acl) == 0 {
						stats.pruned_acl_nodes += 1
						continue
					}
					stats.evaluated_slabs += 1
					clear(&sc.slab_hits)
					code_slab_eval_fuzzy(slab, q, frame.state, principal_acl, &sc.slab_hits)
					for sh in sc.slab_hits {
						orig := code_slab_orig_str(slab, sh.slot)
						code_scratch_record_hit(sc, Code_Hit{
							sym_id = slab.sym_ids[sh.slot], file_id = slab.file_ids[sh.slot], acl_mask = slab.row_acls[sh.slot],
							kind = .Fuzzy_Osa, dist = sh.dist, score = u32(400 - int(sh.dist) * 100), qualified = orig,
						})
					}
				}
				continue
			}

			h := as_header(frame.ref)
			stats.visited_nodes += 1
			st := frame.state
			depth := frame.depth
			if !frame.prefix_done && h.prefix_len > 0 {
				for i in 0..<int(h.prefix_len) { hyyro_step(&st, q, cnode_prefix_at(h, i)) }
				depth += h.prefix_len
				lb := hyyro_col_min(st, depth, q.len)
				if lb > u16(k) { continue }
				if lb > u16(cur_cost) {
					append(&sc.wave_nodes[u8(lb)], Code_Wave_Frame{ref = frame.ref, depth = depth, state = st, prefix_done = true})
					continue
				}
			}

			if h.terminals != nil && st.score <= u64(k) {
				for ts := h.terminals; ts != nil; ts = ts.overflow_next {
					if (ts.acl_mask_or & principal_acl) == 0 { continue }
					for i in 0..<int(ts.count) {
						slot := ts.sorted_order[i]
						if (ts.row_acls[slot] & principal_acl) == 0 { continue }
						code_scratch_record_hit(sc, Code_Hit{
							sym_id = ts.sym_ids[slot], file_id = ts.file_ids[slot], acl_mask = ts.row_acls[slot],
							kind = .Fuzzy_Osa, dist = u8(st.score), score = u32(400 - int(st.score) * 100),
							qualified = code_slab_orig_str(ts, slot),
						})
					}
				}
			}

			// Exact cur_lb == k frontier shortcut: only probe unique bytes in q!
			if q.len > 0 && (h.kind == .Node48 || h.kind == .Node256 || (h.kind == .Node16 && int(h.child_count) > int(q.unique_cnt))) {
				if hyyro_col_min(st, depth, q.len) == u16(k) {
					for ui in 0..<int(q.unique_cnt) {
						b := q.unique_bytes[ui]
						if ch := cnode_find_child(h, b); ch != 0 {
							push_child(sc, q, ch, b, st, depth, cur_cost, principal_acl, stats)
						}
					}
					continue
				}
			}

			switch h.kind {
			case .Node4:
				n := (^Code_Node4)(h)
				for i in 0..<int(n.child_count) { push_child(sc, q, n.children[i], n.keys[i], st, depth, cur_cost, principal_acl, stats) }
			case .Node16:
				n := (^Code_Node16)(h)
				for i in 0..<int(n.child_count) { push_child(sc, q, n.children[i], n.keys[i], st, depth, cur_cost, principal_acl, stats) }
			case .Node48:
				n := (^Code_Node48)(h)
				for b in 0..<256 {
					slot := n.index[b]
					if slot != 0xff { push_child(sc, q, n.children[slot], u8(b), st, depth, cur_cost, principal_acl, stats) }
				}
			case .Node256:
				n := (^Code_Node256)(h)
				for b in 0..<256 {
					if n.children[b] != 0 { push_child(sc, q, n.children[b], u8(b), st, depth, cur_cost, principal_acl, stats) }
				}
			case .Leaf_Slab:
			}
		}
		// Best-first early exit: if we already have >= limit hits at strictly better distance <= cur_cost, stop!
		if limit > 0 && len(sc.hits) >= limit {
			ready_at_le := 0
			for h in sc.hits {
				if h.kind != .Fuzzy_Osa || h.dist <= cur_cost { ready_at_le += 1 }
			}
			if ready_at_le >= limit { break }
		}
	}
}

code_search :: proc(
	snap:  Code_Snapshot,
	query: string,
	opts:  Code_Search_Opts,
	sc:    ^Code_Search_Scratch,
) -> (hits: []Code_Hit, stats: Code_Search_Stats) {
	clear(&sc.hits)
	clear(&sc.seen_ids)
	if snap.root == 0 || opts.principal_acl == 0 || len(query) == 0 {
		return nil, stats
	}

	is_qual := has_qualifier_sep(query)
	cs_q := canonicalize_symbol(query)
	q_canon := cs_q.canon_buf[:int(cs_q.canon_len)]
	if len(q_canon) == 0 { return nil, stats }

	// 1. Exact & Prefix descent (1-instruction pre-retrieval ACL pruning)
	search_prefix_exact(snap.root, query, q_canon, is_qual, opts.allow_prefix || is_qual, opts.principal_acl, opts.limit, sc, &stats)

	// 2. Acronym / CamelHump & Qualified-Segment Subsequence (ACL + hump_mask_or + char_mask_or pruned!)
	if opts.allow_hump && (opts.limit <= 0 || len(sc.hits) < opts.limit) {
		hmask := cs_q.hump_mask
		cmask := cs_q.char_mask
		// Anchor at first char of leaf canonical query when root is internal (0 wasted branches!)
		start_ref := snap.root
		if !cref_is_leaf(start_ref) {
			rh := as_header(start_ref)
			if rh.prefix_len == 0 {
				if (rh.acl_mask_or & opts.principal_acl) == 0 {
					stats.pruned_acl_nodes += 1
					start_ref = 0
				} else {
					start_ref = cnode_find_child(rh, q_canon[0])
				}
			}
		}
		if start_ref != 0 {
			search_hump_rec(start_ref, query, q_canon, hmask, cmask, is_qual, opts.principal_acl, opts.limit, sc, &stats)
		}
	}

	// 3. Fuzzy OSA k <= 2 (ACL-pruned 3-bucket Wavefront, unqualified queries)
	if !is_qual && opts.max_radius > 0 && (opts.limit <= 0 || len(sc.hits) < opts.limit) {
		if qc, ok := code_query_compile(q_canon, opts.max_radius, opts.policy); ok {
			search_fuzzy_wavefront(snap.root, &qc, opts.principal_acl, opts.limit, sc, &stats)
		}
	}

	// Deterministic structural rank ordering
	slice.sort_by(sc.hits[:], proc(a, b: Code_Hit) -> bool {
		if a.kind != b.kind { return a.kind < b.kind }
		if a.dist != b.dist { return a.dist < b.dist }
		if a.score != b.score { return a.score > b.score }
		return a.sym_id < b.sym_id
	})
	if opts.limit > 0 && len(sc.hits) > opts.limit {
		return sc.hits[:opts.limit], stats
	}
	return sc.hits[:], stats
}
