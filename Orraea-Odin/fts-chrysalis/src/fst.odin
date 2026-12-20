package chrysalis

import "base:intrinsics"
import "core:math/bits"
import "core:sync"

Frontier_Node :: struct {
	arcs:  [dynamic]FST_Arc,
	final: bool,
	value: u64,
}

FST_Builder :: struct {
	fst:      FST,
	slots:    [dynamic]u32,
	hashes:   [dynamic]u64,
	map_mode: bool,
}

FST_Hash_Mix :: #force_inline proc "contextless" (h, val: u64) -> u64 {
	x := (h ~ val) * u64(0x9e37_79b9_7f4a_7c15)
	return x ~ (x >> 31)
}

FST_Node_Hash_Set :: #force_inline proc(fn: ^Frontier_Node) -> u64 {
	h := u64(0xcbf29ce484222325)
	h = FST_Hash_Mix(h, u64(fn.final))
	for arc in fn.arcs {
		packed := (u64(arc.label) << 56) ~ u64(arc.target)
		h = FST_Hash_Mix(h, packed)
	}
	return FST_Hash_Mix(h, u64(len(fn.arcs)))
}

FST_Node_Hash_Map :: #force_inline proc(fn: ^Frontier_Node) -> u64 {
	h := u64(0xcbf29ce484222325)
	if fn.final {
		h = FST_Hash_Mix(h, fn.value ~ u64(1))
	} else {
		h = FST_Hash_Mix(h, 0)
	}
	for arc in fn.arcs {
		packed := (u64(arc.label) << 56) ~ u64(arc.target)
		h = FST_Hash_Mix(h, packed)
		if arc.output != 0 {
			h = FST_Hash_Mix(h, arc.output)
		}
	}
	return FST_Hash_Mix(h, u64(len(fn.arcs)))
}

FST_Node_Equals_Set :: #force_inline proc(b: ^FST_Builder, fst_node_id: u32, fn: ^Frontier_Node) -> bool {
	n := b.fst.nodes[int(fst_node_id)]
	if n.final != fn.final || int(n.arc_count) != len(fn.arcs) {
		return false
	}
	fa := b.fst.arcs[int(n.first_arc) : int(n.first_arc + n.arc_count)]
	ba := fn.arcs[:]
	for i in 0..<len(ba) {
		if ba[i].label != fa[i].label || ba[i].target != fa[i].target {
			return false
		}
	}
	return true
}

FST_Node_Equals_Map :: #force_inline proc(b: ^FST_Builder, fst_node_id: u32, fn: ^Frontier_Node) -> bool {
	n := b.fst.nodes[int(fst_node_id)]
	if n.final != fn.final || int(n.arc_count) != len(fn.arcs) || (n.final && n.value != fn.value) {
		return false
	}
	fa := b.fst.arcs[int(n.first_arc) : int(n.first_arc + n.arc_count)]
	ba := fn.arcs[:]
	for i in 0..<len(ba) {
		if ba[i].label != fa[i].label || ba[i].target != fa[i].target || ba[i].output != fa[i].output {
			return false
		}
	}
	return true
}

FST_Table_Insert :: proc(slots: []u32, hash_value: u64, id: u32) {
	mask := len(slots) - 1
	slot := int(hash_value & u64(mask))
	for slots[slot] != 0 {
		slot = (slot + 1) & mask
	}
	slots[slot] = id + 1
}

FST_Builder_Rehash :: proc(b: ^FST_Builder, capacity: int) {
	new_slots := make([dynamic]u32, capacity)
	for h, id in b.hashes {
		FST_Table_Insert(new_slots[:], u64(h), u32(id))
	}
	delete(b.slots)
	b.slots = new_slots
}

FST_Builder_Register :: proc(b: ^FST_Builder, fn: ^Frontier_Node) -> (u32, u64) {
	min_output := u64(0)
	if b.map_mode {
		has_output := false
		if fn.final {
			min_output = fn.value
			has_output = true
		}
		for arc in fn.arcs {
			if !has_output || arc.output < min_output {
				min_output = arc.output
				has_output = true
			}
		}
		if !has_output { min_output = 0 }
		if min_output != 0 {
			if fn.final { fn.value -= min_output }
			for &arc in fn.arcs {
				arc.output -= min_output
			}
		}
	}

	if (len(b.hashes) + 1) * 10 >= len(b.slots) * 7 {
		FST_Builder_Rehash(b, max(16, len(b.slots) * 2))
	}

	h := FST_Node_Hash_Map(fn) if b.map_mode else FST_Node_Hash_Set(fn)
	mask := len(b.slots) - 1
	slot := int(h & u64(mask))
	for {
		entry := b.slots[slot]
		if entry == 0 {
			first_arc := u32(len(b.fst.arcs))
			arc_count := u32(len(fn.arcs))
			if arc_count > 0 {
				append(&b.fst.arcs, ..fn.arcs[:])
			}
			canonical_id := u32(len(b.fst.nodes))
			append(&b.fst.nodes, FST_Node{
				first_arc = first_arc,
				arc_count = arc_count,
				final     = fn.final,
				lut_idx   = -1,
				value     = fn.value if b.map_mode else 0,
			})
			append(&b.hashes, h)
			b.slots[slot] = canonical_id + 1
			return canonical_id, min_output
		}
		candidate_id := entry - 1
		if b.hashes[int(candidate_id)] == h {
			matched := FST_Node_Equals_Map(b, candidate_id, fn) if b.map_mode else FST_Node_Equals_Set(b, candidate_id, fn)
			if matched {
				return candidate_id, min_output
			}
		}
		slot = (slot + 1) & mask
	}
}

FST_Stream_Builder :: struct {
	builder:    FST_Builder,
	frontier:   [dynamic]Frontier_Node,
	active_len: int,
	previous:   [dynamic]u8,
	prev_len:   int,
	key_count:  u64,
	has_prev:   bool,
}

FST_Stream_Builder_Begin :: proc(est_keys: u64 = 0, map_mode: bool = true) -> FST_Stream_Builder {
	sb: FST_Stream_Builder
	sb.builder.map_mode = map_mode
	slot_cap := 16
	if est_keys > 16 {
		slot_cap = 256
		target := int(min(est_keys / 8, u64(16_384)))
		for slot_cap < target {
			slot_cap *= 2
		}
	}
	sb.builder.slots = make([dynamic]u32, slot_cap)
	sb.builder.hashes = make([dynamic]u64)
	sb.frontier = make([dynamic]Frontier_Node, 1, 16)
	sb.active_len = 1
	sb.previous = make([dynamic]u8, 64)
	return sb
}

FST_Stream_Builder_Add :: proc(sb: ^FST_Stream_Builder, key: []u8, value: u64) {
	prev := sb.previous[:sb.prev_len]
	limit := min(len(prev), len(key))
	common := 0
	for common + 8 <= limit {
		va := bits.from_le_u64(intrinsics.unaligned_load((^u64)(raw_data(prev[common:]))))
		vb := bits.from_le_u64(intrinsics.unaligned_load((^u64)(raw_data(key[common:]))))
		diff := va ~ vb
		if diff != 0 {
			common += int(bits.count_trailing_zeros(diff) >> 3)
			break
		}
		common += 8
	}
	for common < limit && prev[common] == key[common] {
		common += 1
	}
	if sb.has_prev {
		assert((common < limit && prev[common] < key[common]) || (common == len(prev) && len(prev) < len(key)), "FST input keys must be unique and sorted")
	}
	for depth := sb.active_len - 1; depth > common; depth -= 1 {
		fn := &sb.frontier[depth]
		canonical_id, min_output := FST_Builder_Register(&sb.builder, fn)
		append(&sb.frontier[depth - 1].arcs, FST_Arc{
			label  = prev[depth - 1],
			target = canonical_id,
			output = min_output,
		})
		fn.final = false
		fn.value = 0
		clear(&fn.arcs)
	}
	needed := len(key) + 1
	for len(sb.frontier) < needed {
		append(&sb.frontier, Frontier_Node{})
	}
	sb.active_len = needed
	terminal := &sb.frontier[len(key)]
	terminal.final = true
	terminal.value = value if sb.builder.map_mode else 0
	if len(key) > len(sb.previous) {
		resize(&sb.previous, max(len(sb.previous) * 2, len(key)))
	}
	if len(key) > 0 {
		copy(sb.previous[:len(key)], key)
	}
	sb.prev_len = len(key)
	sb.has_prev = true
	sb.key_count += 1
}

WIRE_MAGIC0 :: u8('C')
WIRE_MAGIC1 :: u8('F')
WIRE_MAGIC2 :: u8('S')
WIRE_MAGIC3 :: u8('T')
WIRE_HEADER_LEN :: 8
WIRE_TRAILER_LEN :: 20 // key_count:u64 + root_off:u32 + root_output:u64

WIRE_FLAG_FINAL     :: u8(0x80)
WIRE_FLAG_FINAL_OUT :: u8(0x40)
WIRE_FLAG_EDGE_OUTS :: u8(0x20)
WIRE_OUT_W_MASK     :: u8(0x18)
WIRE_OUT_W_SHIFT    :: u8(3)
WIRE_RESERVED_MASK  :: u8(0x04)
WIRE_KIND_MASK      :: u8(0x03)

WIRE_KIND_EMPTY :: u8(0)
WIRE_KIND_ONE   :: u8(1)
WIRE_KIND_LIST  :: u8(2)
WIRE_KIND_LUT   :: u8(3)
WIRE_LUT_MIN    :: u32(16)

Wire_Load_U16 :: #force_inline proc(data: []u8, at: int) -> u16 {
	return bits.from_le_u16(intrinsics.unaligned_load((^u16)(raw_data(data[at:]))))
}

Wire_Load_U32 :: #force_inline proc(data: []u8, at: int) -> u32 {
	return bits.from_le_u32(intrinsics.unaligned_load((^u32)(raw_data(data[at:]))))
}

Wire_Load_U64 :: #force_inline proc(data: []u8, at: int) -> u64 {
	return bits.from_le_u64(intrinsics.unaligned_load((^u64)(raw_data(data[at:]))))
}

Wire_Read_Uleb :: #force_inline proc(data: []u8, pos: ^int) -> u64 {
	b0 := data[pos^]
	pos^ += 1
	if b0 < 0x80 { return u64(b0) }
	val := u64(b0 & 0x7f)
	shift := uint(7)
	for {
		b := data[pos^]
		pos^ += 1
		val |= u64(b & 0x7f) << shift
		if b < 0x80 { return val }
		shift += 7
	}
}

Wire_Skip_Uleb :: #force_inline proc(data: []u8, pos: ^int) {
	if data[pos^] < 0x80 {
		pos^ += 1
		return
	}
	pos^ += 1
	for data[pos^] >= 0x80 {
		pos^ += 1
	}
	pos^ += 1
}

Wire_Load_Out :: #force_inline proc(data: []u8, outs_start: int, hit: int, w_code: int) -> u64 {
	switch w_code {
	case 0: return u64(data[outs_start + hit])
	case 1: return u64(Wire_Load_U16(data, outs_start + hit * 2))
	case 2: return u64(Wire_Load_U32(data, outs_start + hit * 4))
	case:   return Wire_Load_U64(data, outs_start + hit * 8)
	}
}

Wire_Write_Uleb :: proc(out: ^[dynamic]u8, v_in: u64) {
	v := v_in
	for {
		b := u8(v & 0x7f)
		v >>= 7
		if v == 0 {
			append(out, b)
			return
		}
		append(out, b | 0x80)
	}
}

Wire_Write_U32 :: proc(out: ^[dynamic]u8, v: u32) {
	append(out, u8(v), u8(v >> 8), u8(v >> 16), u8(v >> 24))
}

Wire_Write_U64 :: proc(out: ^[dynamic]u8, v: u64) {
	append(out,
		u8(v), u8(v >> 8), u8(v >> 16), u8(v >> 24),
		u8(v >> 32), u8(v >> 40), u8(v >> 48), u8(v >> 56),
	)
}

Wire_Write_Out :: proc(out: ^[dynamic]u8, v: u64, w_code: int) {
	switch w_code {
	case 0: append(out, u8(v))
	case 1: append(out, u8(v), u8(v >> 8))
	case 2: Wire_Write_U32(out, u32(v))
	case:   Wire_Write_U64(out, v)
	}
}

Wire_Emit_Node :: proc(fst: ^FST, wire: ^[dynamic]u8, offsets: []u32, node_id: u32) {
	node := fst.nodes[int(node_id)]
	n := node.arc_count
	arcs := fst.arcs[int(node.first_arc) : int(node.first_arc + n)]

	max_out := u64(0)
	for arc in arcs {
		if arc.output > max_out { max_out = arc.output }
	}
	has_edge_outs := max_out != 0
	w_code := 0
	if has_edge_outs {
		if max_out <= 0xff { w_code = 0 }
		else if max_out <= 0xffff { w_code = 1 }
		else if max_out <= 0xffff_ffff { w_code = 2 }
		else { w_code = 3 }
	}

	flags := u8(0)
	if node.final { flags |= WIRE_FLAG_FINAL }
	if node.final && node.value != 0 { flags |= WIRE_FLAG_FINAL_OUT }
	if has_edge_outs { flags |= WIRE_FLAG_EDGE_OUTS | (u8(w_code) << WIRE_OUT_W_SHIFT) }

	kind := WIRE_KIND_EMPTY
	if n == 1 { kind = WIRE_KIND_ONE }
	else if n >= WIRE_LUT_MIN { kind = WIRE_KIND_LUT }
	else if n > 1 { kind = WIRE_KIND_LIST }
	flags |= kind

	offsets[int(node_id)] = u32(len(wire^))
	append(wire, flags)
	if (flags & WIRE_FLAG_FINAL_OUT) != 0 {
		Wire_Write_Uleb(wire, node.value)
	}

	switch kind {
	case WIRE_KIND_EMPTY:
	case WIRE_KIND_ONE:
		append(wire, arcs[0].label)
		Wire_Write_U32(wire, offsets[int(arcs[0].target)])
		if has_edge_outs { Wire_Write_Out(wire, arcs[0].output, w_code) }
	case WIRE_KIND_LIST:
		append(wire, u8(n - 1))
		for arc in arcs { append(wire, arc.label) }
		for arc in arcs { Wire_Write_U32(wire, offsets[int(arc.target)]) }
		if has_edge_outs {
			for arc in arcs { Wire_Write_Out(wire, arc.output, w_code) }
		}
	case WIRE_KIND_LUT:
		if n == 256 {
			append(wire, u8(0))
			for arc in arcs { Wire_Write_U32(wire, offsets[int(arc.target)]) }
			if has_edge_outs {
				for arc in arcs { Wire_Write_Out(wire, arc.output, w_code) }
			}
		} else {
			append(wire, u8(n))
			lut_start := len(wire^)
			resize(wire, lut_start + 256)
			for i in 0..<int(n) {
				lb := arcs[i].label
				wire^[lut_start + int(lb)] = u8(i + 1)
				append(wire, lb)
			}
			for arc in arcs { Wire_Write_U32(wire, offsets[int(arc.target)]) }
			if has_edge_outs {
				for arc in arcs { Wire_Write_Out(wire, arc.output, w_code) }
			}
		}
	}
}

FST_Build_Wire :: proc(fst: ^FST) {
	delete(fst.wire)
	fst.wire = make([dynamic]u8, 0, max(64, len(fst.nodes) * 8))
	append(&fst.wire, WIRE_MAGIC0, WIRE_MAGIC1, WIRE_MAGIC2, WIRE_MAGIC3, 1, 0, 0, 0)
	if fst.key_count == 0 || len(fst.nodes) == 0 {
		fst.wire_root = 0
		Wire_Write_U64(&fst.wire, fst.key_count)
		Wire_Write_U32(&fst.wire, 0)
		Wire_Write_U64(&fst.wire, fst.root_output)
		return
	}

	num_nodes := len(fst.nodes)
	offsets := make([]u32, num_nodes)
	defer delete(offsets)

	// Fast check: FST_Stream_Builder always emits nodes in reverse-topological order (children < parent).
	in_postorder := fst.root == u32(num_nodes - 1)
	if in_postorder {
		for nid in 0..<num_nodes {
			node := fst.nodes[nid]
			arcs := fst.arcs[int(node.first_arc) : int(node.first_arc + node.arc_count)]
			for arc in arcs {
				if int(arc.target) >= nid {
					in_postorder = false
					break
				}
			}
			if !in_postorder { break }
		}
	}

	if in_postorder {
		for nid in 0..<num_nodes {
			Wire_Emit_Node(fst, &fst.wire, offsets, u32(nid))
		}
	} else {
		// General acyclic DAG post-order emission
		state := make([]u8, num_nodes) // 0=unvisited, 1=visiting, 2=done
		defer delete(state)
		Stack_Item :: struct { nid: u32, arc_i: u32 }
		stk := make([dynamic]Stack_Item, 0, 64)
		defer delete(stk)
		state[int(fst.root)] = 1
		append(&stk, Stack_Item{nid = fst.root, arc_i = 0})
		for len(stk) > 0 {
			top := &stk[len(stk) - 1]
			node := fst.nodes[int(top.nid)]
			if top.arc_i < node.arc_count {
				child := fst.arcs[int(node.first_arc + top.arc_i)].target
				top.arc_i += 1
				if state[int(child)] == 0 {
					state[int(child)] = 1
					append(&stk, Stack_Item{nid = child, arc_i = 0})
				}
			} else {
				nid := top.nid
				pop(&stk)
				state[int(nid)] = 2
				Wire_Emit_Node(fst, &fst.wire, offsets, nid)
			}
		}
	}

	fst.wire_root = offsets[int(fst.root)]
	Wire_Write_U64(&fst.wire, fst.key_count)
	Wire_Write_U32(&fst.wire, fst.wire_root)
	Wire_Write_U64(&fst.wire, fst.root_output)
}

FST_Stream_Builder_End :: proc(sb: ^FST_Stream_Builder) -> FST {
	for depth := sb.active_len - 1; depth > 0; depth -= 1 {
		fn := &sb.frontier[depth]
		canonical_id, min_output := FST_Builder_Register(&sb.builder, fn)
		append(&sb.frontier[depth - 1].arcs, FST_Arc{
			label  = sb.previous[depth - 1],
			target = canonical_id,
			output = min_output,
		})
		fn.final = false
		fn.value = 0
		clear(&fn.arcs)
	}
	sb.builder.fst.root, sb.builder.fst.root_output = FST_Builder_Register(&sb.builder, &sb.frontier[0])
	sb.builder.fst.key_count = sb.key_count
	for &fn in sb.frontier {
		delete(fn.arcs)
	}
	delete(sb.frontier)
	delete(sb.builder.slots)
	delete(sb.builder.hashes)
	delete(sb.previous)
	FST_Build_Wire(&sb.builder.fst)
	return sb.builder.fst
}

FST_Build :: proc(inputs: []FST_Input, map_mode: bool = true) -> FST {
	sb := FST_Stream_Builder_Begin(u64(len(inputs)), map_mode)
	for input in inputs {
		FST_Stream_Builder_Add(&sb, input.key, input.value)
	}
	return FST_Stream_Builder_End(&sb)
}

FST_Destroy :: proc(fst: ^FST) {
	delete(fst.nodes)
	delete(fst.arcs)
	delete(fst.wire)
	fst^ = {}
}

FST_Store_New :: proc(fst: FST) -> ^FST_Store {
	store := new(FST_Store)
	store.refs = 1
	store.fst = fst
	return store
}

FST_Store_Retain :: proc(store: ^FST_Store) {
	_ = sync.atomic_add_explicit(&store.refs, 1, .Relaxed)
}

FST_Store_Release :: proc(store: ^FST_Store) {
	if store == nil {
		return
	}
	old := sync.atomic_sub_explicit(&store.refs, 1, .Acq_Rel)
	assert(old > 0)
	if old == 1 {
		FST_Destroy(&store.fst)
		free(store)
	}
}

FST_Find_Arc_Idx :: #force_inline proc(fst: ^FST, node: FST_Node, label: u8) -> (int, bool) {
	if node.arc_count == 256 {
		return int(node.first_arc) + int(label), true
	}
	if node.arc_count == 1 {
		idx := int(node.first_arc)
		if fst.arcs[idx].label == label {
			return idx, true
		}
		return 0, false
	}
	if node.arc_count <= 16 {
		end := int(node.first_arc + node.arc_count)
		for idx := int(node.first_arc); idx < end; idx += 1 {
			arc_label := fst.arcs[idx].label
			if arc_label == label {
				return idx, true
			}
			if arc_label > label {
				return 0, false
			}
		}
		return 0, false
	}
	lo := u32(0)
	hi := node.arc_count
	for lo < hi {
		mid := lo + ((hi - lo) >> 1)
		idx := int(node.first_arc + mid)
		arc_label := fst.arcs[idx].label
		if arc_label == label {
			return idx, true
		}
		if arc_label < label {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	return 0, false
}

FST_Find_Arc :: #force_inline proc(fst: ^FST, node_id: u32, label: u8) -> (u32, u64, bool) {
	node := fst.nodes[int(node_id)]
	idx, ok := FST_Find_Arc_Idx(fst, node, label)
	if !ok {
		return 0, 0, false
	}
	arc := fst.arcs[idx]
	return arc.target, arc.output, true
}

FST_Contains :: proc(fst: ^FST, key: []u8) -> bool {
	if fst.key_count == 0 || fst.wire_root == 0 {
		return false
	}
	data := fst.wire[:]
	off := int(fst.wire_root)
	for b in key {
		flags := data[off]
		p := off + 1
		if (flags & WIRE_FLAG_FINAL_OUT) != 0 {
			Wire_Skip_Uleb(data, &p)
		}
		kind := flags & WIRE_KIND_MASK
		switch kind {
		case WIRE_KIND_EMPTY:
			return false
		case WIRE_KIND_ONE:
			if data[p] != b { return false }
			off = int(Wire_Load_U32(data, p + 1))
		case WIRE_KIND_LIST:
			n := int(data[p]) + 1
			labels := data[p + 1 : p + 1 + n]
			hit := -1
			for j in 0..<n {
				lb := labels[j]
				if lb == b { hit = j; break }
				if lb > b { break }
			}
			if hit < 0 { return false }
			off = int(Wire_Load_U32(data, p + 1 + n + hit * 4))
		case WIRE_KIND_LUT:
			raw_n := int(data[p])
			if raw_n == 0 {
				off = int(Wire_Load_U32(data, p + 1 + int(b) * 4))
			} else {
				slot := int(data[p + 1 + int(b)])
				if slot == 0 { return false }
				off = int(Wire_Load_U32(data, p + 257 + raw_n + (slot - 1) * 4))
			}
		}
	}
	return (data[off] & WIRE_FLAG_FINAL) != 0
}

FST_Get :: proc(fst: ^FST, key: []u8) -> (u64, bool) {
	if fst.key_count == 0 || fst.wire_root == 0 {
		return 0, false
	}
	data := fst.wire[:]
	off := int(fst.wire_root)
	acc := fst.root_output
	for b in key {
		flags := data[off]
		p := off + 1
		if (flags & WIRE_FLAG_FINAL_OUT) != 0 {
			Wire_Skip_Uleb(data, &p)
		}
		kind := flags & WIRE_KIND_MASK
		has_outs := (flags & WIRE_FLAG_EDGE_OUTS) != 0
		w_code := int((flags & WIRE_OUT_W_MASK) >> WIRE_OUT_W_SHIFT)

		switch kind {
		case WIRE_KIND_EMPTY:
			return 0, false
		case WIRE_KIND_ONE:
			if data[p] != b { return 0, false }
			off = int(Wire_Load_U32(data, p + 1))
			if has_outs {
				acc += Wire_Load_Out(data, p + 5, 0, w_code)
			}
		case WIRE_KIND_LIST:
			n := int(data[p]) + 1
			labels := data[p + 1 : p + 1 + n]
			hit := -1
			for j in 0..<n {
				lb := labels[j]
				if lb == b { hit = j; break }
				if lb > b { break }
			}
			if hit < 0 { return 0, false }
			targets_start := p + 1 + n
			off = int(Wire_Load_U32(data, targets_start + hit * 4))
			if has_outs {
				acc += Wire_Load_Out(data, targets_start + n * 4, hit, w_code)
			}
		case WIRE_KIND_LUT:
			raw_n := int(data[p])
			if raw_n == 0 {
				hit := int(b)
				targets_start := p + 1
				off = int(Wire_Load_U32(data, targets_start + hit * 4))
				if has_outs {
					acc += Wire_Load_Out(data, targets_start + 1024, hit, w_code)
				}
			} else {
				slot := int(data[p + 1 + int(b)])
				if slot == 0 { return 0, false }
				hit := slot - 1
				targets_start := p + 257 + raw_n
				off = int(Wire_Load_U32(data, targets_start + hit * 4))
				if has_outs {
					acc += Wire_Load_Out(data, targets_start + raw_n * 4, hit, w_code)
				}
			}
		}
	}
	flags := data[off]
	if (flags & WIRE_FLAG_FINAL) == 0 {
		return 0, false
	}
	if (flags & WIRE_FLAG_FINAL_OUT) != 0 {
		p := off + 1
		acc += Wire_Read_Uleb(data, &p)
	}
	return acc, true
}

FST_Wire_Encode :: proc(fst: ^FST) -> []u8 {
	out := make([]u8, len(fst.wire))
	copy(out, fst.wire[:])
	return out
}

FST_Wire_Decode_Checked :: proc(raw: []u8) -> (FST, bool) {
	if len(raw) < WIRE_HEADER_LEN + WIRE_TRAILER_LEN {
		return {}, false
	}
	if raw[0] != WIRE_MAGIC0 || raw[1] != WIRE_MAGIC1 || raw[2] != WIRE_MAGIC2 || raw[3] != WIRE_MAGIC3 {
		return {}, false
	}
	if raw[4] != 1 || raw[5] != 0 || raw[6] != 0 || raw[7] != 0 {
		return {}, false
	}
	states_end := len(raw) - WIRE_TRAILER_LEN
	key_count := Wire_Load_U64(raw, states_end)
	root_off := Wire_Load_U32(raw, states_end + 8)
	root_output := Wire_Load_U64(raw, states_end + 12)

	if root_off == 0 {
		if key_count != 0 || states_end != WIRE_HEADER_LEN {
			return {}, false
		}
		res: FST
		res.key_count = 0
		res.root_output = root_output
		res.wire = make([dynamic]u8, len(raw))
		copy(res.wire[:], raw)
		return res, true
	}
	if int(root_off) < WIRE_HEADER_LEN || int(root_off) >= states_end {
		return {}, false
	}

	starts := make([]u8, states_end)
	defer delete(starts)
	off_to_nid := make([]u32, states_end)
	defer delete(off_to_nid)

	nodes := make([dynamic]FST_Node)
	arcs := make([dynamic]FST_Arc)

	read_uleb_checked :: proc(data: []u8, pos: ^int, limit: int) -> (u64, bool) {
		val := u64(0)
		shift := uint(0)
		for i in 0..<10 {
			if pos^ >= limit { return 0, false }
			b := data[pos^]
			pos^ += 1
			if shift == 63 && b > 1 { return 0, false }
			val |= u64(b & 0x7f) << shift
			if b < 0x80 { return val, true }
			shift += 7
		}
		return 0, false
	}

	pos := WIRE_HEADER_LEN
	last_state := 0
	for pos < states_end {
		state_off := pos
		starts[state_off] = 1
		off_to_nid[state_off] = u32(len(nodes))
		last_state = state_off

		flags := raw[pos]
		pos += 1
		if (flags & WIRE_RESERVED_MASK) != 0 {
			delete(nodes); delete(arcs); return {}, false
		}
		is_final := (flags & WIRE_FLAG_FINAL) != 0
		has_final_out := (flags & WIRE_FLAG_FINAL_OUT) != 0
		if !is_final && has_final_out {
			delete(nodes); delete(arcs); return {}, false
		}
		has_outs := (flags & WIRE_FLAG_EDGE_OUTS) != 0
		if !has_outs && (flags & WIRE_OUT_W_MASK) != 0 {
			delete(nodes); delete(arcs); return {}, false
		}
		w_code := int((flags & WIRE_OUT_W_MASK) >> WIRE_OUT_W_SHIFT)
		out_bytes := 1 << uint(w_code)

		final_val := u64(0)
		if has_final_out {
			ok_f: bool
			final_val, ok_f = read_uleb_checked(raw, &pos, states_end)
			if !ok_f { delete(nodes); delete(arcs); return {}, false }
		}

		kind := flags & WIRE_KIND_MASK
		first_arc := u32(len(arcs))
		arc_count := u32(0)

		switch kind {
		case WIRE_KIND_EMPTY:
			if has_outs || !is_final {
				delete(nodes); delete(arcs); return {}, false
			}
		case WIRE_KIND_ONE:
			if pos + 5 > states_end { delete(nodes); delete(arcs); return {}, false }
			lb := raw[pos]
			tgt_off := int(Wire_Load_U32(raw, pos + 1))
			if tgt_off < WIRE_HEADER_LEN || tgt_off >= state_off || starts[tgt_off] == 0 {
				delete(nodes); delete(arcs); return {}, false
			}
			pos += 5
			out_v := u64(0)
			if has_outs {
				if pos + out_bytes > states_end { delete(nodes); delete(arcs); return {}, false }
				out_v = Wire_Load_Out(raw, pos, 0, w_code)
				pos += out_bytes
			}
			append(&arcs, FST_Arc{label = lb, target = off_to_nid[tgt_off], output = out_v})
			arc_count = 1
		case WIRE_KIND_LIST:
			if pos >= states_end { delete(nodes); delete(arcs); return {}, false }
			n := int(raw[pos]) + 1
			pos += 1
			if pos + n + n * 4 > states_end { delete(nodes); delete(arcs); return {}, false }
			labels_pos := pos
			targets_pos := pos + n
			outs_pos := targets_pos + n * 4
			prev_lb := -1
			for j in 0..<n {
				lb := int(raw[labels_pos + j])
				if lb <= prev_lb { delete(nodes); delete(arcs); return {}, false }
				prev_lb = lb
				tgt_off := int(Wire_Load_U32(raw, targets_pos + j * 4))
				if tgt_off < WIRE_HEADER_LEN || tgt_off >= state_off || starts[tgt_off] == 0 {
					delete(nodes); delete(arcs); return {}, false
				}
			}
			if has_outs && outs_pos + n * out_bytes > states_end {
				delete(nodes); delete(arcs); return {}, false
			}
			for j in 0..<n {
				out_v := Wire_Load_Out(raw, outs_pos, j, w_code) if has_outs else 0
				tgt_off := int(Wire_Load_U32(raw, targets_pos + j * 4))
				append(&arcs, FST_Arc{label = raw[labels_pos + j], target = off_to_nid[tgt_off], output = out_v})
			}
			pos = outs_pos + (n * out_bytes if has_outs else 0)
			arc_count = u32(n)
		case WIRE_KIND_LUT:
			if pos >= states_end { delete(nodes); delete(arcs); return {}, false }
			raw_n := int(raw[pos])
			pos += 1
			if raw_n == 0 {
				n := 256
				if pos + n * 4 > states_end { delete(nodes); delete(arcs); return {}, false }
				targets_pos := pos
				outs_pos := targets_pos + n * 4
				if has_outs && outs_pos + n * out_bytes > states_end {
					delete(nodes); delete(arcs); return {}, false
				}
				for j in 0..<n {
					tgt_off := int(Wire_Load_U32(raw, targets_pos + j * 4))
					if tgt_off < WIRE_HEADER_LEN || tgt_off >= state_off || starts[tgt_off] == 0 {
						delete(nodes); delete(arcs); return {}, false
					}
					out_v := Wire_Load_Out(raw, outs_pos, j, w_code) if has_outs else 0
					append(&arcs, FST_Arc{label = u8(j), target = off_to_nid[tgt_off], output = out_v})
				}
				pos = outs_pos + (n * out_bytes if has_outs else 0)
				arc_count = 256
			} else {
				n := raw_n
				if n < int(WIRE_LUT_MIN) || n >= 256 { delete(nodes); delete(arcs); return {}, false }
				if pos + 256 + n + n * 4 > states_end { delete(nodes); delete(arcs); return {}, false }
				lut_pos := pos
				labels_pos := pos + 256
				targets_pos := labels_pos + n
				outs_pos := targets_pos + n * 4
				non_zero := 0
				for b in 0..<256 {
					slot := int(raw[lut_pos + b])
					if slot > n { delete(nodes); delete(arcs); return {}, false }
					if slot != 0 { non_zero += 1 }
				}
				if non_zero != n { delete(nodes); delete(arcs); return {}, false }
				if has_outs && outs_pos + n * out_bytes > states_end {
					delete(nodes); delete(arcs); return {}, false
				}
				prev_lb := -1
				for j in 0..<n {
					lb := int(raw[labels_pos + j])
					if lb <= prev_lb { delete(nodes); delete(arcs); return {}, false }
					prev_lb = lb
					if int(raw[lut_pos + lb]) != j + 1 { delete(nodes); delete(arcs); return {}, false }
					tgt_off := int(Wire_Load_U32(raw, targets_pos + j * 4))
					if tgt_off < WIRE_HEADER_LEN || tgt_off >= state_off || starts[tgt_off] == 0 {
						delete(nodes); delete(arcs); return {}, false
					}
					out_v := Wire_Load_Out(raw, outs_pos, j, w_code) if has_outs else 0
					append(&arcs, FST_Arc{label = u8(lb), target = off_to_nid[tgt_off], output = out_v})
				}
				pos = outs_pos + (n * out_bytes if has_outs else 0)
				arc_count = u32(n)
			}
		}

		append(&nodes, FST_Node{
			first_arc = first_arc,
			arc_count = arc_count,
			final     = is_final,
			lut_idx   = -1,
			value     = final_val,
		})
	}
	if pos != states_end || last_state != int(root_off) {
		delete(nodes); delete(arcs); return {}, false
	}

	wire_copy := make([dynamic]u8, len(raw))
	copy(wire_copy[:], raw)
	return FST{
		nodes       = nodes,
		arcs        = arcs,
		wire        = wire_copy,
		wire_root   = root_off,
		root        = off_to_nid[int(root_off)],
		root_output = root_output,
		key_count   = key_count,
	}, true
}

FST_Enumerator_Init :: proc(fst: ^FST, prefix: []u8 = nil) -> (FST_Enumerator, bool) {
	if fst.key_count == 0 {
		return {}, false
	}
	node_id := fst.root
	output := fst.root_output
	for label in prefix {
		node := fst.nodes[int(node_id)]
		idx, ok := FST_Find_Arc_Idx(fst, node, label)
		if !ok {
			return {}, false
		}
		arc := fst.arcs[idx]
		output += arc.output
		node_id = arc.target
	}
	e: FST_Enumerator
	e.fst = fst
	key_cap := max(len(prefix) + 32, 64)
	e.key = make([dynamic]u8, key_cap)
	if len(prefix) > 0 {
		copy(e.key[:len(prefix)], prefix)
	}
	e.key_len = len(prefix)
	e.prefix_key_len = len(prefix)
	e.frames = make([dynamic]FST_Enumerator_Frame, max(len(prefix) + 32, 32))
	start_node := fst.nodes[int(node_id)]
	e.frames[0] = FST_Enumerator_Frame{
		first_arc     = start_node.first_arc,
		arc_count     = start_node.arc_count,
		output_prefix = output,
		value         = start_node.value,
		final         = start_node.final,
	}
	e.depth = 1
	return e, true
}

FST_Enumerator_Destroy :: proc(e: ^FST_Enumerator) {
	delete(e.key)
	delete(e.frames)
	e^ = {}
}

FST_Enumerator_Next :: proc(e: ^FST_Enumerator) -> (key: []u8, value: u64, ok: bool) {
	if e.pop_leaf {
		e.pop_leaf = false
		e.key_len -= 1
	}
	for e.depth > 0 {
		frame := &e.frames[e.depth - 1]
		if !frame.yielded_it {
			frame.yielded_it = true
			if frame.final {
				return e.key[:e.key_len], frame.output_prefix + frame.value, true
			}
		}
		if frame.next_arc < frame.arc_count {
			arc := e.fst.arcs[int(frame.first_arc + frame.next_arc)]
			frame.next_arc += 1
			next_output := frame.output_prefix + arc.output
			child := e.fst.nodes[int(arc.target)]
			if e.key_len >= len(e.key) {
				resize(&e.key, max(len(e.key) * 2, e.key_len + 16))
			}
			if child.arc_count == 0 {
				if child.final {
					e.key[e.key_len] = arc.label
					e.key_len += 1
					e.pop_leaf = true
					return e.key[:e.key_len], next_output + child.value, true
				}
				continue
			}
			e.key[e.key_len] = arc.label
			e.key_len += 1
			if e.depth >= len(e.frames) {
				resize(&e.frames, max(len(e.frames) * 2, e.depth + 16))
			}
			e.frames[e.depth] = FST_Enumerator_Frame{
				first_arc     = child.first_arc,
				arc_count     = child.arc_count,
				output_prefix = next_output,
				value         = child.value,
				final         = child.final,
			}
			e.depth += 1
			continue
		}
		e.depth -= 1
		if e.depth > 0 && e.key_len > e.prefix_key_len {
			e.key_len -= 1
		}
	}
	return nil, 0, false
}

Search_Append_Plus_Byte :: #force_inline proc(results: ^Search_Results, prefix: []u8, last_byte: u8, value: u64) -> Engine_Error {
	key_len := len(prefix) + 1
	if u64(len(results.bytes)) + u64(key_len) > u64(NO_INDEX) {
		return .Arena_Limit
	}
	offset := u32(len(results.bytes))
	if len(prefix) > 0 {
		append(&results.bytes, ..prefix)
	}
	append(&results.bytes, last_byte)
	append(&results.hits, Search_Hit{offset = offset, length = u32(key_len), value = value})
	return .None
}

FST_Search_Collect_From :: proc(fst: ^FST, start_node_id: u32, start_output: u64, prefix: []u8, results: ^Search_Results) -> Engine_Error {
	start_node := fst.nodes[int(start_node_id)]
	if start_node.arc_count == 0 {
		if start_node.final {
			return Search_Append(results, prefix, start_output + start_node.value)
		}
		return .None
	}
	prefix_len := len(prefix)
	key_buf := make([dynamic]u8, max(prefix_len + 32, 64))
	defer delete(key_buf)
	if prefix_len > 0 {
		copy(key_buf[:prefix_len], prefix)
	}
	key_len := prefix_len
	frames := make([dynamic]FST_Enumerator_Frame, 32)
	defer delete(frames)
	frames[0] = FST_Enumerator_Frame{
		first_arc     = start_node.first_arc,
		arc_count     = start_node.arc_count,
		output_prefix = start_output,
		value         = start_node.value,
		final         = start_node.final,
	}
	depth := 1
	for depth > 0 {
		frame := &frames[depth - 1]
		if !frame.yielded_it {
			frame.yielded_it = true
			if frame.final {
				if err := Search_Append(results, key_buf[:key_len], frame.output_prefix + frame.value); err != .None {
					return err
				}
			}
		}
		if frame.next_arc < frame.arc_count {
			arc := fst.arcs[int(frame.first_arc + frame.next_arc)]
			frame.next_arc += 1
			next_output := frame.output_prefix + arc.output
			child := fst.nodes[int(arc.target)]
			if child.arc_count == 0 {
				if child.final {
					if err := Search_Append_Plus_Byte(results, key_buf[:key_len], arc.label, next_output + child.value); err != .None {
						return err
					}
				}
				continue
			}
			if key_len >= len(key_buf) {
				resize(&key_buf, max(len(key_buf) * 2, key_len + 16))
			}
			key_buf[key_len] = arc.label
			key_len += 1
			if depth >= len(frames) {
				resize(&frames, max(len(frames) * 2, depth + 16))
			}
			frames[depth] = FST_Enumerator_Frame{
				first_arc     = child.first_arc,
				arc_count     = child.arc_count,
				output_prefix = next_output,
				value         = child.value,
				final         = child.final,
			}
			depth += 1
			continue
		}
		depth -= 1
		if depth > 0 && key_len > prefix_len {
			key_len -= 1
		}
	}
	return .None
}

FST_Search_Match_All :: proc(fst: ^FST, results: ^Search_Results) -> Engine_Error {
	if fst.key_count == 0 {
		return .None
	}
	reserve(&results.hits, int(fst.key_count))
	reserve(&results.bytes, min(int(fst.key_count) * 8, 4 << 20))
	return FST_Search_Collect_From(fst, fst.root, fst.root_output, nil, results)
}

FST_Search_Prefix :: proc(fst: ^FST, prefix: []u8, results: ^Search_Results) -> Engine_Error {
	if fst.key_count == 0 {
		return .None
	}
	node_id := fst.root
	output := fst.root_output
	for label in prefix {
		node := fst.nodes[int(node_id)]
		idx, ok := FST_Find_Arc_Idx(fst, node, label)
		if !ok {
			return .None
		}
		arc := fst.arcs[idx]
		output += arc.output
		node_id = arc.target
	}
	return FST_Search_Collect_From(fst, node_id, output, prefix, results)
}

Substr_Byte_Frame :: struct {
	first_arc:     u32,
	arc_count:     u32,
	next_arc:      u32,
	output_prefix: u64,
	base_key_len:  u32,
}

Substr_KMP_Frame :: struct {
	first_arc:     u32,
	arc_count:     u32,
	next_arc:      u32,
	output_prefix: u64,
	match_state:   u32,
	base_key_len:  u32,
}

Build_KMP_Table :: proc(needle: []u8) -> []u32 {
	lps := make([]u32, len(needle))
	length := u32(0)
	for i := 1; i < len(needle); {
		if needle[i] == needle[length] {
			length += 1
			lps[i] = length
			i += 1
		} else if length != 0 {
			length = lps[length - 1]
		} else {
			lps[i] = 0
			i += 1
		}
	}
	return lps
}

KMP_Step :: #force_inline proc(needle: []u8, lps: []u32, state: u32, b: u8) -> u32 {
	s := state
	for s > 0 && needle[s] != b {
		s = lps[s - 1]
	}
	if needle[s] == b {
		s += 1
	}
	return s
}

FST_Search_Substring :: proc(fst: ^FST, needle: []u8, results: ^Search_Results) -> Engine_Error {
	if fst.key_count == 0 {
		return .None
	}
	if len(needle) == 0 {
		return FST_Search_Match_All(fst, results)
	}
	root := fst.nodes[int(fst.root)]
	if root.arc_count == 0 {
		return .None
	}
	key_buf := make([dynamic]u8, 64)
	defer delete(key_buf)

	if len(needle) == 1 {
		target := needle[0]
		frames := make([dynamic]Substr_Byte_Frame, 32)
		defer delete(frames)
		frames[0] = Substr_Byte_Frame{
			first_arc     = root.first_arc,
			arc_count     = root.arc_count,
			output_prefix = fst.root_output,
			base_key_len  = 0,
		}
		depth := 1
		key_len := 0
		for depth > 0 {
			frame := &frames[depth - 1]
			if frame.next_arc < frame.arc_count {
				arc := fst.arcs[int(frame.first_arc + frame.next_arc)]
				frame.next_arc += 1
				saved_key_len := key_len
				if key_len >= len(key_buf) {
					resize(&key_buf, max(len(key_buf) * 2, key_len + 16))
				}
				key_buf[key_len] = arc.label
				key_len += 1
				next_matched := arc.label == target
				next_output := frame.output_prefix + arc.output
				child_id := arc.target
				child := fst.nodes[int(child_id)]

				for !next_matched && child.arc_count == 1 && !child.final {
					ca := fst.arcs[int(child.first_arc)]
					if key_len >= len(key_buf) {
						resize(&key_buf, max(len(key_buf) * 2, key_len + 16))
					}
					key_buf[key_len] = ca.label
					key_len += 1
					next_matched = ca.label == target
					next_output += ca.output
					child_id = ca.target
					child = fst.nodes[int(child_id)]
				}

				if next_matched {
					if err := FST_Search_Collect_From(fst, child_id, next_output, key_buf[:key_len], results); err != .None {
						return err
					}
					key_len = saved_key_len
					continue
				}
				if child.arc_count == 0 {
					key_len = saved_key_len
					continue
				}
				if depth >= len(frames) {
					resize(&frames, max(len(frames) * 2, depth + 16))
				}
				frames[depth] = Substr_Byte_Frame{
					first_arc     = child.first_arc,
					arc_count     = child.arc_count,
					output_prefix = next_output,
					base_key_len  = u32(saved_key_len),
				}
				depth += 1
				continue
			}
			key_len = int(frame.base_key_len)
			depth -= 1
		}
		return .None
	}

	lps := Build_KMP_Table(needle)
	defer delete(lps)
	m := u32(len(needle))
	frames := make([dynamic]Substr_KMP_Frame, 32)
	defer delete(frames)
	frames[0] = Substr_KMP_Frame{
		first_arc     = root.first_arc,
		arc_count     = root.arc_count,
		output_prefix = fst.root_output,
		match_state   = 0,
		base_key_len  = 0,
	}
	depth := 1
	key_len := 0
	for depth > 0 {
		frame := &frames[depth - 1]
		if frame.next_arc < frame.arc_count {
			arc := fst.arcs[int(frame.first_arc + frame.next_arc)]
			frame.next_arc += 1
			saved_key_len := key_len
			if key_len >= len(key_buf) {
				resize(&key_buf, max(len(key_buf) * 2, key_len + 16))
			}
			key_buf[key_len] = arc.label
			key_len += 1
			next_state := KMP_Step(needle, lps, frame.match_state, arc.label)
			next_output := frame.output_prefix + arc.output
			child_id := arc.target
			child := fst.nodes[int(child_id)]

			for next_state < m && child.arc_count == 1 && !child.final {
				ca := fst.arcs[int(child.first_arc)]
				if key_len >= len(key_buf) {
					resize(&key_buf, max(len(key_buf) * 2, key_len + 16))
				}
				key_buf[key_len] = ca.label
				key_len += 1
				next_state = KMP_Step(needle, lps, next_state, ca.label)
				next_output += ca.output
				child_id = ca.target
				child = fst.nodes[int(child_id)]
			}

			if next_state == m {
				if err := FST_Search_Collect_From(fst, child_id, next_output, key_buf[:key_len], results); err != .None {
					return err
				}
				key_len = saved_key_len
				continue
			}
			if child.arc_count == 0 {
				key_len = saved_key_len
				continue
			}
			if depth >= len(frames) {
				resize(&frames, max(len(frames) * 2, depth + 16))
			}
			frames[depth] = Substr_KMP_Frame{
				first_arc     = child.first_arc,
				arc_count     = child.arc_count,
				output_prefix = next_output,
				match_state   = next_state,
				base_key_len  = u32(saved_key_len),
			}
			depth += 1
			continue
		}
		key_len = int(frame.base_key_len)
		depth -= 1
	}
	return .None
}

Substr_Enum_Frame :: struct {
	first_arc:     u32,
	arc_count:     u32,
	next_arc:      u32,
	output_prefix: u64,
	value:         u64,
	match_state:   u32,
	final:         bool,
	yielded_it:    bool,
}

FST_Substr_Enumerator :: struct {
	fst:      ^FST,
	needle:   []u8,
	lps:      []u32,
	key:      [dynamic]u8,
	key_len:  int,
	frames:   [dynamic]Substr_Enum_Frame,
	depth:    int,
	pop_leaf: bool,
}

FST_Substr_Enumerator_Init :: proc(fst: ^FST, needle: []u8) -> (FST_Substr_Enumerator, bool) {
	if fst.key_count == 0 {
		return {}, false
	}
	e: FST_Substr_Enumerator
	e.fst = fst
	e.needle = needle
	if len(needle) > 1 {
		e.lps = Build_KMP_Table(needle)
	}
	e.key = make([dynamic]u8, 64)
	e.frames = make([dynamic]Substr_Enum_Frame, 32)
	root := fst.nodes[int(fst.root)]
	e.frames[0] = Substr_Enum_Frame{
		first_arc     = root.first_arc,
		arc_count     = root.arc_count,
		output_prefix = fst.root_output,
		value         = root.value,
		final         = root.final,
	}
	e.depth = 1
	return e, true
}

FST_Substr_Enumerator_Destroy :: proc(e: ^FST_Substr_Enumerator) {
	delete(e.lps)
	delete(e.key)
	delete(e.frames)
	e^ = {}
}

FST_Substr_Enumerator_Next :: proc(e: ^FST_Substr_Enumerator) -> (key: []u8, value: u64, ok: bool) {
	if e.pop_leaf {
		e.pop_leaf = false
		e.key_len -= 1
	}
	m := u32(len(e.needle))
	for e.depth > 0 {
		frame := &e.frames[e.depth - 1]
		if !frame.yielded_it {
			frame.yielded_it = true
			if frame.match_state == m && frame.final {
				return e.key[:e.key_len], frame.output_prefix + frame.value, true
			}
		}
		if frame.next_arc < frame.arc_count {
			arc := e.fst.arcs[int(frame.first_arc + frame.next_arc)]
			frame.next_arc += 1
			next_state := frame.match_state
			if next_state < m {
				if m == 1 {
					next_state = 1 if arc.label == e.needle[0] else 0
				} else {
					next_state = KMP_Step(e.needle, e.lps, next_state, arc.label)
				}
			}
			child := e.fst.nodes[int(arc.target)]
			if e.key_len >= len(e.key) {
				resize(&e.key, max(len(e.key) * 2, e.key_len + 16))
			}
			if child.arc_count == 0 {
				if next_state == m && child.final {
					e.key[e.key_len] = arc.label
					e.key_len += 1
					e.pop_leaf = true
					return e.key[:e.key_len], frame.output_prefix + arc.output + child.value, true
				}
				continue
			}
			e.key[e.key_len] = arc.label
			e.key_len += 1
			if e.depth >= len(e.frames) {
				resize(&e.frames, max(len(e.frames) * 2, e.depth + 16))
			}
			e.frames[e.depth] = Substr_Enum_Frame{
				first_arc     = child.first_arc,
				arc_count     = child.arc_count,
				output_prefix = frame.output_prefix + arc.output,
				value         = child.value,
				match_state   = next_state,
				final         = child.final,
			}
			e.depth += 1
			continue
		}
		e.depth -= 1
		if e.depth > 0 && e.key_len > 0 {
			e.key_len -= 1
		}
	}
	return nil, 0, false
}

