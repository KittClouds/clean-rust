package chrysalis

import "core:sync"

CHECKPOINT_MAGIC :: [8]u8{'C', 'H', 'R', 'Y', 'C', 'P', '0', '1'}
CHECKPOINT_VERSION :: u16(2)

Checkpoint_Hash :: proc(data: []u8) -> u64 {
	h := u64(0xcbf29ce484222325)
	for byte in data {
		h = (h ~ u64(byte))*u64(0x100000001b3)
	}
	return h
}

Checkpoint_Put_U8 :: proc(out: ^[dynamic]u8, value: u8) {
	append(out, value)
}

Checkpoint_Put_U16 :: proc(out: ^[dynamic]u8, value: u16) {
	for i := 0; i < 2; i += 1 {
		append(out, u8(value >> u16(i*8)))
	}
}

Checkpoint_Put_U32 :: proc(out: ^[dynamic]u8, value: u32) {
	for i := 0; i < 4; i += 1 {
		append(out, u8(value >> u32(i*8)))
	}
}

Checkpoint_Put_U64 :: proc(out: ^[dynamic]u8, value: u64) {
	for i := 0; i < 8; i += 1 {
		append(out, u8(value >> u32(i*8)))
	}
}

Checkpoint_Take_U8 :: proc(data: []u8, cursor: ^int) -> (u8, bool) {
	if cursor^ >= len(data) {
		return 0, false
	}
	value := data[cursor^]
	cursor^ += 1
	return value, true
}

Checkpoint_Take_U16 :: proc(data: []u8, cursor: ^int) -> (u16, bool) {
	if cursor^+2 > len(data) { return 0, false }
	value := u16(data[cursor^]) | u16(data[cursor^+1])<<8
	cursor^ += 2
	return value, true
}

Checkpoint_Take_U32 :: proc(data: []u8, cursor: ^int) -> (u32, bool) {
	if cursor^+4 > len(data) { return 0, false }
	value := u32(0)
	for i := 0; i < 4; i += 1 {
		value |= u32(data[cursor^+i]) << u32(i*8)
	}
	cursor^ += 4
	return value, true
}

Checkpoint_Take_U64 :: proc(data: []u8, cursor: ^int) -> (u64, bool) {
	if cursor^+8 > len(data) { return 0, false }
	value := u64(0)
	for i := 0; i < 8; i += 1 {
		value |= u64(data[cursor^+i]) << u32(i*8)
	}
	cursor^ += 8
	return value, true
}

Index_Checkpoint_Encode :: proc(index: ^FST_Index) -> []u8 {
	sync.atomic_rw_mutex_shared_lock(&index.lock)
	defer sync.atomic_rw_mutex_shared_unlock(&index.lock)
	out := make([dynamic]u8)
	magic := CHECKPOINT_MAGIC
	append(&out, ..magic[:])
	Checkpoint_Put_U16(&out, CHECKPOINT_VERSION)
	Checkpoint_Put_U8(&out, u8(index.map_mode))
	Checkpoint_Put_U8(&out, 0)
	Checkpoint_Put_U64(&out, index.generation)
	Checkpoint_Put_U64(&out, index.revision)
	Checkpoint_Put_U32(&out, index.config.rebuild_adds)
	Checkpoint_Put_U32(&out, index.config.delete_ratio_n)
	Checkpoint_Put_U32(&out, index.config.delete_ratio_d)
	Checkpoint_Put_U32(&out, index.config.compact_floor)
	Checkpoint_Put_U32(&out, u32(len(index.base.fst.nodes)))
	Checkpoint_Put_U32(&out, u32(len(index.base.fst.arcs)))
	Checkpoint_Put_U32(&out, index.base.fst.root)
	Checkpoint_Put_U64(&out, index.base.fst.root_output)
	Checkpoint_Put_U64(&out, index.base.fst.key_count)
	Checkpoint_Put_U32(&out, index.overlay.entry_count)
	Checkpoint_Put_U32(&out, u32(len(index.overlay.bytes)))
	for node in index.base.fst.nodes {
		Checkpoint_Put_U32(&out, node.first_arc)
		Checkpoint_Put_U32(&out, node.arc_count)
		Checkpoint_Put_U8(&out, u8(node.final))
		Checkpoint_Put_U8(&out, 0)
		Checkpoint_Put_U8(&out, 0)
		Checkpoint_Put_U8(&out, 0)
		Checkpoint_Put_U64(&out, node.value)
	}
	for arc in index.base.fst.arcs {
		Checkpoint_Put_U8(&out, arc.label)
		Checkpoint_Put_U8(&out, 0)
		Checkpoint_Put_U8(&out, 0)
		Checkpoint_Put_U8(&out, 0)
		Checkpoint_Put_U32(&out, arc.target)
		Checkpoint_Put_U64(&out, arc.output)
	}
	for blk in index.overlay.blocks {
		cnt := int(blk.count)
		for i in 0..<cnt {
			entry := blk.entries[i]
			Checkpoint_Put_U32(&out, entry.offset)
			Checkpoint_Put_U32(&out, entry.length)
			Checkpoint_Put_U64(&out, entry.value)
			Checkpoint_Put_U8(&out, u8(entry.state))
			Checkpoint_Put_U8(&out, 0)
			Checkpoint_Put_U8(&out, 0)
			Checkpoint_Put_U8(&out, 0)
		}
	}
	append(&out, ..index.overlay.bytes[:])
	Checkpoint_Put_U64(&out, Checkpoint_Hash(out[:]))
	return out[:]
}

FST_Set_Checkpoint :: proc(set: ^FST_Set) -> []u8 {
	return Index_Checkpoint_Encode(&set.index)
}

FST_Map_Checkpoint :: proc(fst_map: ^FST_Map) -> []u8 {
	return Index_Checkpoint_Encode(&fst_map.index)
}

FST_Validate :: proc(fst: ^FST) -> bool {
	if len(fst.nodes) == 0 || fst.root >= u32(len(fst.nodes)) {
		return false
	}
	expected_first := u32(0)
	for node, node_id in fst.nodes {
		if node.first_arc != expected_first || u64(node.first_arc)+u64(node.arc_count) > u64(len(fst.arcs)) {
			return false
		}
		previous_label := u16(0)
		minimum_output := u64(0xffff_ffff_ffff_ffff)
		has_output := false
		if node.final {
			minimum_output = node.value
			has_output = true
		}
		for offset := u32(0); offset < node.arc_count; offset += 1 {
			arc := fst.arcs[int(node.first_arc+offset)]
			if offset > 0 && u16(arc.label) <= previous_label {
				return false
			}
			if arc.target >= u32(node_id) {
				return false
			}
			if !has_output || arc.output < minimum_output {
				minimum_output = arc.output
				has_output = true
			}
			previous_label = u16(arc.label)
		}
		if has_output && minimum_output != 0 {
			return false
		}
		expected_first += node.arc_count
	}
	if expected_first != u32(len(fst.arcs)) {
		return false
	}
	max_prefix := make([]u64, len(fst.nodes))
	seen_prefix := make([]bool, len(fst.nodes))
	max_prefix[int(fst.root)] = fst.root_output
	seen_prefix[int(fst.root)] = true
	maximum := u64(0xffff_ffff_ffff_ffff)
	for node_id := len(fst.nodes)-1; node_id >= 0; node_id -= 1 {
		if !seen_prefix[node_id] { continue }
		node := fst.nodes[node_id]
		prefix_output := max_prefix[node_id]
		if node.final && prefix_output > maximum-node.value {
			delete(max_prefix)
			delete(seen_prefix)
			return false
		}
		for offset := u32(0); offset < node.arc_count; offset += 1 {
			arc := fst.arcs[int(node.first_arc+offset)]
			if prefix_output > maximum-arc.output {
				delete(max_prefix)
				delete(seen_prefix)
				return false
			}
			candidate := prefix_output+arc.output
			if !seen_prefix[int(arc.target)] || candidate > max_prefix[int(arc.target)] {
				max_prefix[int(arc.target)] = candidate
				seen_prefix[int(arc.target)] = true
			}
		}
	}
	delete(max_prefix)
	delete(seen_prefix)
	visited := make([]bool, len(fst.nodes))
	stack := make([dynamic]u32)
	append(&stack, fst.root)
	visited[int(fst.root)] = true
	for len(stack) > 0 {
		id := stack[len(stack)-1]
		resize(&stack, len(stack)-1)
		node := fst.nodes[int(id)]
		for i := u32(0); i < node.arc_count; i += 1 {
			child := fst.arcs[int(node.first_arc+i)].target
			if !visited[int(child)] {
				visited[int(child)] = true
				append(&stack, child)
			}
		}
	}
	for seen in visited {
		if !seen {
			delete(visited)
			delete(stack)
			return false
		}
	}
	delete(visited)
	delete(stack)
	e, enum_ok := FST_Enumerator_Init(fst)
	if !enum_ok {
		return fst.key_count == 0
	}
	count := u64(0)
	for {
		key, _, has_next := FST_Enumerator_Next(&e)
		if !has_next { break }
		count += 1
		if count > 200_000 || len(key) > 65_536 {
			FST_Enumerator_Destroy(&e)
			return false
		}
	}
	FST_Enumerator_Destroy(&e)
	return count == fst.key_count
}

Index_Checkpoint_Decode :: proc(data: []u8, expected_map_mode: bool) -> (FST_Index, Engine_Error) {
	magic := CHECKPOINT_MAGIC
	if len(data) < 108 || !Bytes_Equal(data[:8], magic[:]) {
		return {}, .Malformed_Checkpoint
	}
	stored_hash_cursor := len(data)-8
	hash_cursor := stored_hash_cursor
	stored_hash, hash_ok := Checkpoint_Take_U64(data, &hash_cursor)
	if !hash_ok || stored_hash != Checkpoint_Hash(data[:stored_hash_cursor]) {
		return {}, .Malformed_Checkpoint
	}
	cursor := 8
	ok: bool
	version: u16
	version, ok = Checkpoint_Take_U16(data, &cursor)
	if !ok || version != CHECKPOINT_VERSION { return {}, .Malformed_Checkpoint }
	mode: u8
	mode, ok = Checkpoint_Take_U8(data, &cursor)
	if !ok || mode > 1 || (mode == 1) != expected_map_mode { return {}, .Malformed_Checkpoint }
	reserved: u8
	reserved, ok = Checkpoint_Take_U8(data, &cursor)
	if !ok || reserved != 0 { return {}, .Malformed_Checkpoint }
	generation: u64
	generation, ok = Checkpoint_Take_U64(data, &cursor)
	if !ok { return {}, .Malformed_Checkpoint }
	revision: u64
	revision, ok = Checkpoint_Take_U64(data, &cursor)
	if !ok { return {}, .Malformed_Checkpoint }
	config: Config
	config.rebuild_adds, ok = Checkpoint_Take_U32(data, &cursor)
	if !ok { return {}, .Malformed_Checkpoint }
	config.delete_ratio_n, ok = Checkpoint_Take_U32(data, &cursor)
	if !ok { return {}, .Malformed_Checkpoint }
	config.delete_ratio_d, ok = Checkpoint_Take_U32(data, &cursor)
	if !ok { return {}, .Malformed_Checkpoint }
	config.compact_floor, ok = Checkpoint_Take_U32(data, &cursor)
	if !ok || !Config_Is_Valid(config) { return {}, .Malformed_Checkpoint }
	node_count: u32
	node_count, ok = Checkpoint_Take_U32(data, &cursor)
	if !ok || node_count == 0 { return {}, .Malformed_Checkpoint }
	arc_count: u32
	arc_count, ok = Checkpoint_Take_U32(data, &cursor)
	if !ok { return {}, .Malformed_Checkpoint }
	root: u32
	root, ok = Checkpoint_Take_U32(data, &cursor)
	if !ok || root >= node_count { return {}, .Malformed_Checkpoint }
	root_output: u64
	root_output, ok = Checkpoint_Take_U64(data, &cursor)
	if !ok { return {}, .Malformed_Checkpoint }
	key_count: u64
	key_count, ok = Checkpoint_Take_U64(data, &cursor)
	if !ok { return {}, .Malformed_Checkpoint }
	entry_count: u32
	entry_count, ok = Checkpoint_Take_U32(data, &cursor)
	if !ok { return {}, .Malformed_Checkpoint }
	arena_len: u32
	arena_len, ok = Checkpoint_Take_U32(data, &cursor)
	if !ok { return {}, .Malformed_Checkpoint }
	expected_len := u64(cursor)+u64(node_count)*20+u64(arc_count)*16+u64(entry_count)*20+u64(arena_len)+8
	if expected_len != u64(len(data)) {
		return {}, .Malformed_Checkpoint
	}
	base: FST
	base.nodes = make([dynamic]FST_Node, int(node_count))
	base.arcs = make([dynamic]FST_Arc, int(arc_count))
	base.root = root
	base.root_output = root_output
	base.key_count = key_count
	for i in 0..<int(node_count) {
		node: FST_Node
		node.first_arc, _ = Checkpoint_Take_U32(data, &cursor)
		node.arc_count, _ = Checkpoint_Take_U32(data, &cursor)
		final, _ := Checkpoint_Take_U8(data, &cursor)
		r0, _ := Checkpoint_Take_U8(data, &cursor)
		r1, _ := Checkpoint_Take_U8(data, &cursor)
		r2, _ := Checkpoint_Take_U8(data, &cursor)
		node.value, _ = Checkpoint_Take_U64(data, &cursor)
		if final > 1 || r0 != 0 || r1 != 0 || r2 != 0 {
			FST_Destroy(&base)
			return {}, .Malformed_Checkpoint
		}
		node.final = final == 1
		node.lut_idx = -1
		base.nodes[i] = node
	}
	for i in 0..<int(arc_count) {
		label, _ := Checkpoint_Take_U8(data, &cursor)
		r0, _ := Checkpoint_Take_U8(data, &cursor)
		r1, _ := Checkpoint_Take_U8(data, &cursor)
		r2, _ := Checkpoint_Take_U8(data, &cursor)
		target, _ := Checkpoint_Take_U32(data, &cursor)
		output, _ := Checkpoint_Take_U64(data, &cursor)
		if r0 != 0 || r1 != 0 || r2 != 0 {
			FST_Destroy(&base)
			return {}, .Malformed_Checkpoint
		}
		base.arcs[i] = FST_Arc{label = label, target = target, output = output}
	}
	if !FST_Validate(&base) {
		FST_Destroy(&base)
		return {}, .Malformed_Checkpoint
	}
	FST_Build_Wire(&base)
	if !expected_map_mode {
		if base.root_output != 0 {
			FST_Destroy(&base)
			return {}, .Malformed_Checkpoint
		}
		for node in base.nodes {
			if node.final && node.value != 0 {
				FST_Destroy(&base)
				return {}, .Malformed_Checkpoint
			}
		}
		for arc in base.arcs {
			if arc.output != 0 {
				FST_Destroy(&base)
				return {}, .Malformed_Checkpoint
			}
		}
	}
	overlay := Overlay_Init()
	if entry_count > 0 {
		num_blocks := (int(entry_count) + OVERLAY_BLOCK_CAP - 1) / OVERLAY_BLOCK_CAP
		overlay.blocks = make([dynamic]^Overlay_Block, 0, num_blocks)
		overlay.dir_max_pfx = make([dynamic]u64, 0, num_blocks)
		cur_blk: ^Overlay_Block = nil
		for _ in 0..<int(entry_count) {
			entry: Mutation_Entry
			entry.offset, _ = Checkpoint_Take_U32(data, &cursor)
			entry.length, _ = Checkpoint_Take_U32(data, &cursor)
			entry.value, _ = Checkpoint_Take_U64(data, &cursor)
			state, _ := Checkpoint_Take_U8(data, &cursor)
			r0, _ := Checkpoint_Take_U8(data, &cursor)
			r1, _ := Checkpoint_Take_U8(data, &cursor)
			r2, _ := Checkpoint_Take_U8(data, &cursor)
			if state > 1 || r0 != 0 || r1 != 0 || r2 != 0 {
				FST_Destroy(&base)
				Overlay_Destroy(&overlay)
				return {}, .Malformed_Checkpoint
			}
			entry.state = Mutation_State(state)
			if cur_blk == nil || int(cur_blk.count) == OVERLAY_BLOCK_CAP {
				cur_blk = new(Overlay_Block)
				append(&overlay.blocks, cur_blk)
				append(&overlay.dir_max_pfx, 0)
			}
			cur_blk.entries[int(cur_blk.count)] = entry
			cur_blk.count += 1
		}
		overlay.entry_count = entry_count
	}
	arena_start := cursor
	arena_end := arena_start+int(arena_len)
	if arena_len > 0 {
		append(&overlay.bytes, ..data[arena_start:arena_end])
	}
	cursor = arena_end
	if cursor != stored_hash_cursor {
		FST_Destroy(&base)
		Overlay_Destroy(&overlay)
		return {}, .Malformed_Checkpoint
	}
	overlay.retained_bytes = 0
	has_prev_entry := false
	prev_key: []u8
	for blk, bi in overlay.blocks {
		cnt := int(blk.count)
		for si in 0..<cnt {
			entry := blk.entries[si]
			if u64(entry.offset)+u64(entry.length) > u64(len(overlay.bytes)) {
				FST_Destroy(&base)
				Overlay_Destroy(&overlay)
				return {}, .Malformed_Checkpoint
			}
			key := Overlay_Key(&overlay, entry)
			if has_prev_entry && Bytes_Compare(prev_key, key) >= 0 {
				FST_Destroy(&base)
				Overlay_Destroy(&overlay)
				return {}, .Malformed_Checkpoint
			}
			prev_key = key
			has_prev_entry = true
			pfx := Key_Prefix(key)
			blk.prefixes[si] = pfx
			if si == cnt - 1 {
				overlay.dir_max_pfx[bi] = pfx
			}
			base_value, base_found := FST_Get(&base, key)
			if entry.state == .Live {
				if !expected_map_mode && entry.value != 0 || base_found && (!expected_map_mode || base_value == entry.value) {
					FST_Destroy(&base)
					Overlay_Destroy(&overlay)
					return {}, .Malformed_Checkpoint
				}
				overlay.live_count += 1
			} else {
				if !base_found || entry.value != 0 {
					FST_Destroy(&base)
					Overlay_Destroy(&overlay)
					return {}, .Malformed_Checkpoint
				}
				overlay.tombstones += 1
			}
			overlay.retained_bytes += u64(entry.length)
		}
	}
	if overlay.retained_bytes > u64(len(overlay.bytes)) {
		FST_Destroy(&base)
		Overlay_Destroy(&overlay)
		return {}, .Malformed_Checkpoint
	}
	index, err := Index_New(expected_map_mode, config)
	if err != .None {
		FST_Destroy(&base)
		Overlay_Destroy(&overlay)
		return {}, .Malformed_Checkpoint
	}
	FST_Store_Release(index.base)
	index.base = FST_Store_New(base)
	Overlay_Destroy(&index.overlay)
	index.overlay = overlay
	index.generation = generation
	index.revision = revision
	index.buffer_touched = entry_count > 0
	return index, .None
}

FST_Set_From_Checkpoint :: proc(data: []u8) -> (FST_Set, Engine_Error) {
	index, err := Index_Checkpoint_Decode(data, false)
	return FST_Set{index = index}, err
}

FST_Map_From_Checkpoint :: proc(data: []u8) -> (FST_Map, Engine_Error) {
	index, err := Index_Checkpoint_Decode(data, true)
	return FST_Map{index = index}, err
}
