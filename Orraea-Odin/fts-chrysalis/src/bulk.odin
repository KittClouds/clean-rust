package chrysalis

import "core:sync"

Bulk_Input :: struct {
	key:   []u8,
	value: u64,
	pfx:   u64,
}

Bulk_Change :: struct {
	key:   []u8,
	pfx:   u64,
	keep:  bool,
	state: Mutation_State,
	value: u64,
}

Bulk_Compare :: #force_inline proc(a, b: Bulk_Input) -> i32 {
	if a.pfx != b.pfx {
		return -1 if a.pfx < b.pfx else 1
	}
	al := len(a.key)
	bl := len(b.key)
	if al <= 8 || bl <= 8 {
		if al < bl { return -1 }
		if al > bl { return 1 }
		return 0
	}
	return Bytes_Compare(a.key[8:], b.key[8:])
}

Bulk_Equal_Inputs :: #force_inline proc(a, b: Bulk_Input) -> bool {
	if a.pfx != b.pfx || len(a.key) != len(b.key) {
		return false
	}
	if len(a.key) <= 8 {
		return true
	}
	return Bytes_Equal(a.key[8:], b.key[8:])
}

Bulk_Sort_Inputs :: proc(inputs: ^[dynamic]Bulk_Input) {
	n := len(inputs^)
	if n < 2 { return }
	RUN :: 24
	arr := inputs^[:]
	for lo := 0; lo < n; lo += RUN {
		hi := min(lo + RUN, n)
		for i := lo + 1; i < hi; i += 1 {
			cur := arr[i]
			j := i
			for j > lo && Bulk_Compare(arr[j - 1], cur) > 0 {
				arr[j] = arr[j - 1]
				j -= 1
			}
			arr[j] = cur
		}
	}
	if n <= RUN { return }
	scratch := make([]Bulk_Input, n)
	defer delete(scratch)
	src := arr
	dst := scratch
	width := RUN
	for width < n {
		for start := 0; start < n; start += width * 2 {
			mid := min(start + width, n)
			end := min(start + width * 2, n)
			if mid >= end {
				copy(dst[start:end], src[start:end])
				continue
			}
			left := start
			right := mid
			out := start
			for left < mid && right < end {
				if Bulk_Compare(src[left], src[right]) <= 0 {
					dst[out] = src[left]
					left += 1
				} else {
					dst[out] = src[right]
					right += 1
				}
				out += 1
			}
			if left < mid {
				copy(dst[out:end], src[left:mid])
			} else if right < end {
				copy(dst[out:end], src[right:end])
			}
		}
		src, dst = dst, src
		width *= 2
	}
	if raw_data(src) != raw_data(arr) {
		copy(arr, src)
	}
}

Bulk_Buffer_Append :: proc(buffer: ^Mutation_Buffer, key: []u8, key_pfx: u64, value: u64, state: Mutation_State) -> Engine_Error {
	requested := u64(len(buffer.bytes)) + u64(len(key))
	if requested > u64(NO_INDEX) { return .Arena_Limit }
	offset := u32(len(buffer.bytes))
	if len(key) > 0 {
		append(&buffer.bytes, ..key)
	}
	entry := Mutation_Entry{offset = offset, length = u32(len(key)), value = value, state = state}
	if state == .Live {
		buffer.live_count += 1
	} else {
		entry.value = 0
		buffer.tombstones += 1
	}
	buffer.retained_bytes += u64(len(key))
	buffer.entry_count += 1

	nb := len(buffer.blocks)
	if nb == 0 || int(buffer.blocks[nb - 1].count) == OVERLAY_BLOCK_CAP {
		blk := new(Overlay_Block)
		blk.prefixes[0] = key_pfx
		blk.entries[0] = entry
		blk.count = 1
		append(&buffer.blocks, blk)
		append(&buffer.dir_max_pfx, key_pfx)
	} else {
		bi := nb - 1
		blk := buffer.blocks[bi]
		idx := int(blk.count)
		blk.prefixes[idx] = key_pfx
		blk.entries[idx] = entry
		blk.count = u16(idx + 1)
		buffer.dir_max_pfx[bi] = key_pfx
	}
	return .None
}

Index_Bulk_Insert :: proc(index: ^FST_Index, inputs: []FST_Input) -> Mutation_Result {
	if len(inputs) > 4_096 {
		return Mutation_Result{change = .No_Change, error = .Bulk_Limit}
	}
	sync.atomic_rw_mutex_lock(&index.lock)
	defer sync.atomic_rw_mutex_unlock(&index.lock)
	if len(inputs) == 0 {
		return Mutation_Result{change = .No_Change}
	}
	before_metrics := index.metrics
	sorted := make([dynamic]Bulk_Input, 0, len(inputs))
	for input in inputs {
		value := input.value
		if !index.map_mode { value = 0 }
		append(&sorted, Bulk_Input{key = input.key, value = value, pfx = Key_Prefix(input.key)})
	}
	Bulk_Sort_Inputs(&sorted)

	changes := make([dynamic]Bulk_Change)
	changed_count := u64(0)
	cancelled_count := u64(0)
	noop_count := u64(0)
	added_bytes := u64(0)
	overlay_empty := index.overlay.entry_count == 0
	start := 0
	for start < len(sorted) {
		end := start + 1
		for end < len(sorted) && Bulk_Equal_Inputs(sorted[start], sorted[end]) {
			end += 1
		}
		key := sorted[start].key
		key_pfx := sorted[start].pfx
		old_pos: Overlay_Pos
		old_buffered := false
		if !overlay_empty {
			old_pos, old_buffered = Overlay_Find_With_Prefix(&index.overlay, key, key_pfx)
		}
		base_value, base_found := Index_Base_Lookup(index, key)
		logical_found := base_found
		logical_value := base_value
		if old_buffered {
			old_entry := index.overlay.blocks[old_pos.block].entries[old_pos.index]
			logical_found = old_entry.state == .Live
			logical_value = old_entry.value
		}
		for i in start..<end {
			value := sorted[i].value
			if logical_found && (!index.map_mode || logical_value == value) {
				noop_count += 1
				continue
			}
			changed_count += 1
			logical_found = true
			logical_value = value
			if base_found && (!index.map_mode || base_value == value) {
				cancelled_count += 1
			}
		}
		target: Bulk_Change
		target.key = key
		target.pfx = key_pfx
		if logical_found {
			if base_found && (!index.map_mode || base_value == logical_value) {
				target.keep = false
			} else {
				target.keep = true
				target.state = .Live
				target.value = logical_value
			}
		} else if base_found {
			target.keep = true
			target.state = .Tombstone
		}
		old_matches := false
		if !target.keep {
			old_matches = !old_buffered
		} else if old_buffered {
			old_entry := index.overlay.blocks[old_pos.block].entries[old_pos.index]
			old_matches = old_entry.state == target.state && (target.state == .Tombstone || old_entry.value == target.value)
		}
		if !old_matches {
			append(&changes, target)
			if target.keep {
				added_bytes += u64(len(key))
			}
		}
		start = end
	}
	delete(sorted)
	if changed_count == 0 {
		delete(changes)
		index.metrics.noop_count += noop_count
		return Mutation_Result{change = .No_Change}
	}
	if len(changes) == 0 {
		delete(changes)
		index.metrics.mutation_count += changed_count
		index.metrics.cancelled_entries += cancelled_count
		index.metrics.noop_count += noop_count
		index.buffer_touched = true
		index.revision += 1
		return Mutation_Result{change = .Buffer_Modified}
	}

	merged := Overlay_Init()
	if overlay_empty {
		if added_bytes > u64(NO_INDEX) {
			delete(changes)
			index.metrics = before_metrics
			return Mutation_Result{change = .No_Change, error = .Arena_Limit}
		}
		merged.bytes = make([dynamic]u8, 0, int(added_bytes))
		num_blocks_est := (len(changes) + OVERLAY_BLOCK_CAP - 1) / OVERLAY_BLOCK_CAP
		merged.blocks = make([dynamic]^Overlay_Block, 0, num_blocks_est)
		merged.dir_max_pfx = make([dynamic]u64, 0, num_blocks_est)
		for change in changes {
			if change.keep {
				if err := Bulk_Buffer_Append(&merged, change.key, change.pfx, change.value, change.state); err != .None {
					Overlay_Destroy(&merged)
					delete(changes)
					index.metrics = before_metrics
					return Mutation_Result{change = .No_Change, error = err}
				}
			}
		}
	} else {
		cap_est := min(index.overlay.retained_bytes + added_bytes, u64(1 << 24))
		merged.bytes = make([dynamic]u8, 0, int(cap_est))
		change_i := 0
		bi := 0
		si := 0
		num_blocks := len(index.overlay.blocks)
		blk := index.overlay.blocks[0]
		blk_cnt := int(blk.count)

		advance_old := #force_inline proc(blocks: [dynamic]^Overlay_Block, bi_ptr, si_ptr, cnt_ptr: ^int, blk_ptr: ^^Overlay_Block) {
			si_ptr^ += 1
			if si_ptr^ >= cnt_ptr^ {
				bi_ptr^ += 1
				si_ptr^ = 0
				if bi_ptr^ < len(blocks) {
					b := blocks[bi_ptr^]
					blk_ptr^ = b
					cnt_ptr^ = int(b.count)
				}
			}
		}

		for bi < num_blocks || change_i < len(changes) {
			if bi >= num_blocks {
				change := changes[change_i]
				if change.keep {
					if err := Bulk_Buffer_Append(&merged, change.key, change.pfx, change.value, change.state); err != .None {
						Overlay_Destroy(&merged)
						delete(changes)
						index.metrics = before_metrics
						return Mutation_Result{change = .No_Change, error = err}
					}
				}
				change_i += 1
				continue
			}
			if change_i >= len(changes) {
				entry := blk.entries[si]
				o_pfx := blk.prefixes[si]
				if err := Bulk_Buffer_Append(&merged, Overlay_Key(&index.overlay, entry), o_pfx, entry.value, entry.state); err != .None {
					Overlay_Destroy(&merged)
					delete(changes)
					index.metrics = before_metrics
					return Mutation_Result{change = .No_Change, error = err}
				}
				advance_old(index.overlay.blocks, &bi, &si, &blk_cnt, &blk)
				continue
			}
			old_entry := blk.entries[si]
			old_pfx := blk.prefixes[si]
			change := changes[change_i]
			cmp := Overlay_Compare_Key(&index.overlay, old_entry, old_pfx, change.key, change.pfx)
			if cmp < 0 {
				if err := Bulk_Buffer_Append(&merged, Overlay_Key(&index.overlay, old_entry), old_pfx, old_entry.value, old_entry.state); err != .None {
					Overlay_Destroy(&merged)
					delete(changes)
					index.metrics = before_metrics
					return Mutation_Result{change = .No_Change, error = err}
				}
				advance_old(index.overlay.blocks, &bi, &si, &blk_cnt, &blk)
			} else if cmp > 0 {
				if change.keep {
					if err := Bulk_Buffer_Append(&merged, change.key, change.pfx, change.value, change.state); err != .None {
						Overlay_Destroy(&merged)
						delete(changes)
						index.metrics = before_metrics
						return Mutation_Result{change = .No_Change, error = err}
					}
				}
				change_i += 1
			} else {
				if change.keep {
					if err := Bulk_Buffer_Append(&merged, change.key, change.pfx, change.value, change.state); err != .None {
						Overlay_Destroy(&merged)
						delete(changes)
						index.metrics = before_metrics
						return Mutation_Result{change = .No_Change, error = err}
					}
				}
				advance_old(index.overlay.blocks, &bi, &si, &blk_cnt, &blk)
				change_i += 1
			}
		}
	}

	delete(changes)
	Overlay_Destroy(&index.overlay)
	index.overlay = merged
	index.metrics.mutation_count += changed_count
	index.metrics.cancelled_entries += cancelled_count
	index.metrics.noop_count += noop_count
	index.buffer_touched = true
	index.revision += 1
	return Mutation_Result{change = .Buffer_Modified}
}
