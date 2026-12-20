package chrysalis

Default_Config :: proc() -> Config {
	return Config{
		rebuild_adds = 10_000,
		delete_ratio_n = 3,
		delete_ratio_d = 10,
		compact_floor = 4_096,
	}
}

Config_Is_Valid :: proc(config: Config) -> bool {
	return config.rebuild_adds > 0 &&
		config.delete_ratio_d > 0 &&
		config.delete_ratio_n <= config.delete_ratio_d
}

Overlay_Init :: proc() -> Mutation_Buffer {
	return {}
}

Overlay_Len :: #force_inline proc "contextless" (b: ^Mutation_Buffer) -> int {
	return int(b.entry_count)
}

Overlay_Entry :: #force_inline proc(b: ^Mutation_Buffer, pos: Overlay_Pos) -> ^Mutation_Entry {
	return &b.blocks[pos.block].entries[pos.index]
}

Overlay_Key :: #force_inline proc(b: ^Mutation_Buffer, entry: Mutation_Entry) -> []u8 {
	start := int(entry.offset)
	end := start + int(entry.length)
	return b.bytes[start:end]
}

// Overlay_Compare_Tail resolves ordering when entry_pfx == Key_Prefix(key).
// Keys with min(len_a, len_b) <= 8 are ordered strictly by length without dereferencing b.bytes.
Overlay_Compare_Tail :: #force_inline proc(b: ^Mutation_Buffer, entry: Mutation_Entry, key: []u8) -> i32 {
	a_len := int(entry.length)
	b_len := len(key)
	if a_len <= 8 || b_len <= 8 {
		if a_len < b_len { return -1 }
		if a_len > b_len { return 1 }
		return 0
	}
	a_tail := b.bytes[int(entry.offset)+8 : int(entry.offset)+a_len]
	return Bytes_Compare(a_tail, key[8:])
}

Overlay_Compare_Key :: #force_inline proc(b: ^Mutation_Buffer, entry: Mutation_Entry, entry_pfx: u64, key: []u8, key_pfx: u64) -> i32 {
	if entry_pfx != key_pfx {
		return -1 if entry_pfx < key_pfx else 1
	}
	return Overlay_Compare_Tail(b, entry, key)
}

Overlay_Find_With_Prefix :: proc(b: ^Mutation_Buffer, key: []u8, key_pfx: u64) -> (Overlay_Pos, bool) {
	num_blocks := len(b.blocks)
	if num_blocks == 0 {
		return {}, false
	}
	lo := 0
	hi := num_blocks - 1
	for lo < hi {
		mid := lo + ((hi - lo) >> 1)
		mp := b.dir_max_pfx[mid]
		if mp < key_pfx {
			lo = mid + 1
		} else if mp > key_pfx {
			hi = mid
		} else {
			blk := b.blocks[mid]
			last_idx := int(blk.count) - 1
			cmp := Overlay_Compare_Tail(b, blk.entries[last_idx], key)
			if cmp < 0 {
				lo = mid + 1
			} else if cmp > 0 {
				hi = mid
			} else {
				return Overlay_Pos{block = mid, index = last_idx}, true
			}
		}
	}
	bi := lo
	blk := b.blocks[bi]
	lo = 0
	hi = int(blk.count)
	for lo < hi {
		mid := lo + ((hi - lo) >> 1)
		ep := blk.prefixes[mid]
		if ep < key_pfx {
			lo = mid + 1
		} else if ep > key_pfx {
			hi = mid
		} else {
			cmp := Overlay_Compare_Tail(b, blk.entries[mid], key)
			if cmp < 0 {
				lo = mid + 1
			} else if cmp > 0 {
				hi = mid
			} else {
				return Overlay_Pos{block = bi, index = mid}, true
			}
		}
	}
	return Overlay_Pos{block = bi, index = lo}, false
}

Overlay_Find :: proc(b: ^Mutation_Buffer, key: []u8) -> (Overlay_Pos, bool) {
	return Overlay_Find_With_Prefix(b, key, Key_Prefix(key))
}

Overlay_Dir_Insert :: proc(b: ^Mutation_Buffer, dir_idx: int, max_pfx: u64, blk: ^Overlay_Block) {
	old_len := len(b.blocks)
	resize(&b.dir_max_pfx, old_len + 1)
	resize(&b.blocks, old_len + 1)
	if dir_idx < old_len {
		copy(b.dir_max_pfx[dir_idx+1:], b.dir_max_pfx[dir_idx:old_len])
		copy(b.blocks[dir_idx+1:], b.blocks[dir_idx:old_len])
	}
	b.dir_max_pfx[dir_idx] = max_pfx
	b.blocks[dir_idx] = blk
}

Overlay_Dir_Remove :: proc(b: ^Mutation_Buffer, dir_idx: int) {
	blk := b.blocks[dir_idx]
	old_len := len(b.blocks)
	if dir_idx + 1 < old_len {
		copy(b.dir_max_pfx[dir_idx:], b.dir_max_pfx[dir_idx+1:])
		copy(b.blocks[dir_idx:], b.blocks[dir_idx+1:])
	}
	resize(&b.dir_max_pfx, old_len - 1)
	resize(&b.blocks, old_len - 1)
	free(blk)
}

Overlay_Block_Insert_At :: #force_inline proc(blk: ^Overlay_Block, idx: int, key_pfx: u64, entry: Mutation_Entry) {
	cnt := int(blk.count)
	if idx < cnt {
		copy(blk.prefixes[idx+1:cnt+1], blk.prefixes[idx:cnt])
		copy(blk.entries[idx+1:cnt+1], blk.entries[idx:cnt])
	}
	blk.prefixes[idx] = key_pfx
	blk.entries[idx] = entry
	blk.count = u16(cnt + 1)
}

Overlay_Set_At_With_Prefix :: proc(b: ^Mutation_Buffer, key: []u8, key_pfx: u64, value: u64, state: Mutation_State, pos: Overlay_Pos, found: bool) -> (bool, Engine_Error) {
	if found {
		entry := &b.blocks[pos.block].entries[pos.index]
		if entry.state == state && (state == .Tombstone || entry.value == value) {
			return false, .None
		}
		if entry.state == .Live {
			b.live_count -= 1
		} else {
			b.tombstones -= 1
		}
		entry.state = state
		entry.value = value
		if state == .Live {
			b.live_count += 1
		} else {
			entry.value = 0
			b.tombstones += 1
		}
		return true, .None
	}
	requested := u64(len(b.bytes)) + u64(len(key))
	if requested > u64(NO_INDEX) {
		return false, .Arena_Limit
	}
	offset := u32(len(b.bytes))
	append(&b.bytes, ..key)
	entry := Mutation_Entry{offset = offset, length = u32(len(key)), value = value, state = state}
	if state == .Live {
		b.live_count += 1
	} else {
		entry.value = 0
		b.tombstones += 1
	}
	b.retained_bytes += u64(len(key))
	b.entry_count += 1

	if len(b.blocks) == 0 {
		blk := new(Overlay_Block)
		blk.prefixes[0] = key_pfx
		blk.entries[0] = entry
		blk.count = 1
		append(&b.dir_max_pfx, key_pfx)
		append(&b.blocks, blk)
		return true, .None
	}

	blk := b.blocks[pos.block]
	if int(blk.count) < OVERLAY_BLOCK_CAP {
		Overlay_Block_Insert_At(blk, pos.index, key_pfx, entry)
		if pos.index == int(blk.count) - 1 {
			b.dir_max_pfx[pos.block] = key_pfx
		}
		return true, .None
	}

	half :: OVERLAY_BLOCK_CAP / 2
	right := new(Overlay_Block)
	copy(right.prefixes[0:half], blk.prefixes[half:OVERLAY_BLOCK_CAP])
	copy(right.entries[0:half], blk.entries[half:OVERLAY_BLOCK_CAP])
	blk.count = half
	right.count = half
	b.dir_max_pfx[pos.block] = blk.prefixes[half - 1]
	Overlay_Dir_Insert(b, pos.block + 1, right.prefixes[half - 1], right)

	if pos.index <= half {
		Overlay_Block_Insert_At(blk, pos.index, key_pfx, entry)
		if pos.index == int(blk.count) - 1 {
			b.dir_max_pfx[pos.block] = key_pfx
		}
	} else {
		r_idx := pos.index - half
		Overlay_Block_Insert_At(right, r_idx, key_pfx, entry)
		if r_idx == int(right.count) - 1 {
			b.dir_max_pfx[pos.block + 1] = key_pfx
		}
	}
	return true, .None
}

Overlay_Set_At :: proc(b: ^Mutation_Buffer, key: []u8, value: u64, state: Mutation_State, pos: Overlay_Pos, found: bool) -> (bool, Engine_Error) {
	return Overlay_Set_At_With_Prefix(b, key, Key_Prefix(key), value, state, pos, found)
}

Overlay_Set :: proc(b: ^Mutation_Buffer, key: []u8, value: u64, state: Mutation_State) -> (bool, Engine_Error) {
	key_pfx := Key_Prefix(key)
	pos, found := Overlay_Find_With_Prefix(b, key, key_pfx)
	return Overlay_Set_At_With_Prefix(b, key, key_pfx, value, state, pos, found)
}

Overlay_Remove_At :: proc(b: ^Mutation_Buffer, pos: Overlay_Pos) {
	blk := b.blocks[pos.block]
	entry := blk.entries[pos.index]
	if entry.state == .Live {
		b.live_count -= 1
	} else {
		b.tombstones -= 1
	}
	b.retained_bytes -= u64(entry.length)
	b.entry_count -= 1

	cnt := int(blk.count)
	if pos.index + 1 < cnt {
		copy(blk.prefixes[pos.index:cnt-1], blk.prefixes[pos.index+1:cnt])
		copy(blk.entries[pos.index:cnt-1], blk.entries[pos.index+1:cnt])
	}
	blk.count = u16(cnt - 1)
	if blk.count == 0 {
		Overlay_Dir_Remove(b, pos.block)
		return
	}
	if pos.index == int(blk.count) {
		b.dir_max_pfx[pos.block] = blk.prefixes[int(blk.count) - 1]
	}
	if int(blk.count) <= OVERLAY_MERGE_THRESHOLD {
		if pos.block + 1 < len(b.blocks) {
			right := b.blocks[pos.block + 1]
			if int(blk.count) + int(right.count) <= OVERLAY_MERGE_MAX {
				lc := int(blk.count)
				rc := int(right.count)
				copy(blk.prefixes[lc:lc+rc], right.prefixes[:rc])
				copy(blk.entries[lc:lc+rc], right.entries[:rc])
				blk.count = u16(lc + rc)
				b.dir_max_pfx[pos.block] = blk.prefixes[int(blk.count) - 1]
				Overlay_Dir_Remove(b, pos.block + 1)
				return
			}
		}
		if pos.block > 0 {
			left := b.blocks[pos.block - 1]
			if int(left.count) + int(blk.count) <= OVERLAY_MERGE_MAX {
				lc := int(left.count)
				rc := int(blk.count)
				copy(left.prefixes[lc:lc+rc], blk.prefixes[:rc])
				copy(left.entries[lc:lc+rc], blk.entries[:rc])
				left.count = u16(lc + rc)
				b.dir_max_pfx[pos.block - 1] = left.prefixes[int(left.count) - 1]
				Overlay_Dir_Remove(b, pos.block)
			}
		}
	}
}

Overlay_Compact_If_Sparse :: proc(b: ^Mutation_Buffer, floor: u32) -> bool {
	if len(b.bytes) < int(floor) {
		return false
	}
	dead := u64(len(b.bytes)) - b.retained_bytes
	if dead*2 <= u64(len(b.bytes)) {
		return false
	}
	compacted := make([dynamic]u8, 0, int(b.retained_bytes))
	for blk in b.blocks {
		cnt := int(blk.count)
		for i in 0..<cnt {
			entry := &blk.entries[i]
			old_start := int(entry.offset)
			old_end := old_start + int(entry.length)
			entry.offset = u32(len(compacted))
			append(&compacted, ..b.bytes[old_start:old_end])
		}
	}
	delete(b.bytes)
	b.bytes = compacted
	return true
}

Overlay_Clone :: proc(b: ^Mutation_Buffer) -> Mutation_Buffer {
	if b.entry_count == 0 {
		return {}
	}
	clone: Mutation_Buffer
	clone.bytes = make([dynamic]u8, 0, len(b.bytes))
	append(&clone.bytes, ..b.bytes[:])
	clone.dir_max_pfx = make([dynamic]u64, 0, len(b.dir_max_pfx))
	append(&clone.dir_max_pfx, ..b.dir_max_pfx[:])
	clone.blocks = make([dynamic]^Overlay_Block, 0, len(b.blocks))
	for src in b.blocks {
		dst := new(Overlay_Block)
		cnt := int(src.count)
		copy(dst.prefixes[:cnt], src.prefixes[:cnt])
		copy(dst.entries[:cnt], src.entries[:cnt])
		dst.count = src.count
		append(&clone.blocks, dst)
	}
	clone.entry_count = b.entry_count
	clone.live_count = b.live_count
	clone.tombstones = b.tombstones
	clone.retained_bytes = b.retained_bytes
	return clone
}

Overlay_Destroy :: proc(b: ^Mutation_Buffer) {
	for blk in b.blocks {
		free(blk)
	}
	delete(b.blocks)
	delete(b.dir_max_pfx)
	delete(b.bytes)
	b^ = {}
}

