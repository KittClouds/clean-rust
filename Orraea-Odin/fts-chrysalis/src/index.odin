package chrysalis

import "core:sync"

Index_New :: proc(map_mode: bool, config: Config) -> (FST_Index, Engine_Error) {
	if !Config_Is_Valid(config) {
		return {}, .Invalid_Config
	}
	index: FST_Index
	index.map_mode = map_mode
	index.config = config
	index.base = FST_Store_New(FST_Build(nil, map_mode))
	index.overlay = Overlay_Init()
	return index, .None
}

FST_Set_New :: proc(config: Config) -> (FST_Set, Engine_Error) {
	index, err := Index_New(false, config)
	return FST_Set{index = index}, err
}

FST_Map_New :: proc(config: Config) -> (FST_Map, Engine_Error) {
	index, err := Index_New(true, config)
	return FST_Map{index = index}, err
}

FST_Set_New_Default :: proc() -> (FST_Set, Engine_Error) {
	return FST_Set_New(Default_Config())
}

FST_Map_New_Default :: proc() -> (FST_Map, Engine_Error) {
	return FST_Map_New(Default_Config())
}

Index_Destroy :: proc(index: ^FST_Index) {
	sync.atomic_rw_mutex_lock(&index.lock)
	FST_Store_Release(index.base)
	Overlay_Destroy(&index.overlay)
	sync.atomic_rw_mutex_unlock(&index.lock)
	index^ = {}
}

FST_Set_Destroy :: proc(set: ^FST_Set) {
	Index_Destroy(&set.index)
}

FST_Map_Destroy :: proc(fst_map: ^FST_Map) {
	Index_Destroy(&fst_map.index)
}

Index_Base_Lookup :: #force_inline proc(index: ^FST_Index, key: []u8) -> (u64, bool) {
	index.metrics.base_lookups += 1
	if !index.map_mode {
		return 0, FST_Contains(&index.base.fst, key)
	}
	return FST_Get(&index.base.fst, key)
}

Index_Build_View :: proc(index: ^FST_Index) -> FST {
	est := index.base.fst.key_count + u64(index.overlay.live_count)
	sb := FST_Stream_Builder_Begin(est, index.map_mode)

	if index.base.fst.key_count == 0 {
		for blk in index.overlay.blocks {
			cnt := int(blk.count)
			for i in 0..<cnt {
				entry := blk.entries[i]
				if entry.state == .Live {
					FST_Stream_Builder_Add(&sb, Overlay_Key(&index.overlay, entry), entry.value)
				}
			}
		}
		return FST_Stream_Builder_End(&sb)
	}

	enumerator, enum_ok := FST_Enumerator_Init(&index.base.fst)
	if index.overlay.entry_count == 0 {
		if enum_ok {
			for {
				base_key, base_value, ok := FST_Enumerator_Next(&enumerator)
				if !ok { break }
				FST_Stream_Builder_Add(&sb, base_key, base_value)
			}
			FST_Enumerator_Destroy(&enumerator)
		}
		return FST_Stream_Builder_End(&sb)
	}

	base_key, base_value, base_ok := FST_Enumerator_Next(&enumerator)
	base_pfx := Key_Prefix(base_key) if base_ok else 0
	bi := 0
	si := 0
	num_blocks := len(index.overlay.blocks)
	blk := index.overlay.blocks[0]
	blk_cnt := int(blk.count)

	for base_ok && bi < num_blocks {
		o_pfx := blk.prefixes[si]
		entry := blk.entries[si]
		cmp: i32
		if base_pfx != o_pfx {
			cmp = -1 if base_pfx < o_pfx else 1
		} else {
			cmp = -Overlay_Compare_Tail(&index.overlay, entry, base_key)
		}
		if cmp < 0 {
			FST_Stream_Builder_Add(&sb, base_key, base_value)
			base_key, base_value, base_ok = FST_Enumerator_Next(&enumerator)
			if base_ok { base_pfx = Key_Prefix(base_key) }
		} else {
			if entry.state == .Live {
				FST_Stream_Builder_Add(&sb, Overlay_Key(&index.overlay, entry), entry.value)
			}
			if cmp == 0 {
				base_key, base_value, base_ok = FST_Enumerator_Next(&enumerator)
				if base_ok { base_pfx = Key_Prefix(base_key) }
			}
			si += 1
			if si >= blk_cnt {
				bi += 1
				si = 0
				if bi < num_blocks {
					blk = index.overlay.blocks[bi]
					blk_cnt = int(blk.count)
				}
			}
		}
	}
	for base_ok {
		FST_Stream_Builder_Add(&sb, base_key, base_value)
		base_key, base_value, base_ok = FST_Enumerator_Next(&enumerator)
	}
	for bi < num_blocks {
		for si < blk_cnt {
			entry := blk.entries[si]
			if entry.state == .Live {
				FST_Stream_Builder_Add(&sb, Overlay_Key(&index.overlay, entry), entry.value)
			}
			si += 1
		}
		bi += 1
		si = 0
		if bi < num_blocks {
			blk = index.overlay.blocks[bi]
			blk_cnt = int(blk.count)
		}
	}
	if enum_ok {
		FST_Enumerator_Destroy(&enumerator)
	}
	return FST_Stream_Builder_End(&sb)
}

Index_Is_Rebuild_Due :: proc(index: ^FST_Index) -> bool {
	if index.overlay.live_count >= index.config.rebuild_adds {
		return true
	}
	if index.overlay.tombstones == 0 || index.base.fst.key_count == 0 {
		return false
	}
	left := u64(index.overlay.tombstones)*u64(index.config.delete_ratio_d)
	right := index.base.fst.key_count*u64(index.config.delete_ratio_n)
	return left >= right
}

Index_Rebuild :: proc(index: ^FST_Index) {
	candidate := Index_Build_View(index)
	old_base := index.base
	index.base = FST_Store_New(candidate)
	FST_Store_Release(old_base)
	Overlay_Destroy(&index.overlay)
	index.overlay = Overlay_Init()
	index.buffer_touched = false
	index.generation += 1
	index.revision += 1
	index.metrics.num_rebuilds += 1
}

Index_Apply_Insert :: proc(index: ^FST_Index, overlay: ^Mutation_Buffer, key: []u8, value: u64) -> (bool, bool, Engine_Error) {
	key_pfx := Key_Prefix(key)
	pos: Overlay_Pos
	buffered := false
	if overlay.entry_count != 0 {
		pos, buffered = Overlay_Find_With_Prefix(overlay, key, key_pfx)
		if buffered {
			entry := overlay.blocks[pos.block].entries[pos.index]
			if entry.state == .Live && (!index.map_mode || entry.value == value) {
				return false, false, .None
			}
		}
	}
	base_value, base_found := Index_Base_Lookup(index, key)
	logical_found := base_found
	logical_value := base_value
	if buffered {
		entry := overlay.blocks[pos.block].entries[pos.index]
		logical_found = entry.state == .Live
		logical_value = entry.value
	}
	if logical_found && (!index.map_mode || logical_value == value) {
		return false, false, .None
	}
	if base_found && (!index.map_mode || base_value == value) {
		if buffered {
			Overlay_Remove_At(overlay, pos)
			return true, true, .None
		}
		return false, false, .None
	}
	changed, err := Overlay_Set_At_With_Prefix(overlay, key, key_pfx, value, .Live, pos, buffered)
	return changed, false, err
}

Index_Insert :: proc(index: ^FST_Index, key: []u8, value: u64) -> Mutation_Result {
	sync.atomic_rw_mutex_lock(&index.lock)
	defer sync.atomic_rw_mutex_unlock(&index.lock)
	stored_value := value
	if !index.map_mode {
		stored_value = 0
	}
	changed, cancelled, err := Index_Apply_Insert(index, &index.overlay, key, stored_value)
	if err != .None {
		return Mutation_Result{change = .No_Change, error = err}
	}
	if !changed {
		index.metrics.noop_count += 1
		return Mutation_Result{change = .No_Change}
	}
	index.metrics.mutation_count += 1
	index.buffer_touched = true
	if cancelled {
		index.metrics.cancelled_entries += 1
	}
	if Overlay_Compact_If_Sparse(&index.overlay, index.config.compact_floor) {
		index.metrics.compactions += 1
	}
	index.revision += 1
	if Index_Is_Rebuild_Due(index) {
		Index_Rebuild(index)
		return Mutation_Result{change = .FST_Rebuilt}
	}
	return Mutation_Result{change = .Buffer_Modified}
}

Index_Remove :: proc(index: ^FST_Index, key: []u8) -> Mutation_Result {
	sync.atomic_rw_mutex_lock(&index.lock)
	defer sync.atomic_rw_mutex_unlock(&index.lock)
	key_pfx := Key_Prefix(key)
	pos: Overlay_Pos
	buffered := false
	if index.overlay.entry_count != 0 {
		pos, buffered = Overlay_Find_With_Prefix(&index.overlay, key, key_pfx)
		if buffered && index.overlay.blocks[pos.block].entries[pos.index].state == .Tombstone {
			index.metrics.noop_count += 1
			return Mutation_Result{change = .No_Change}
		}
	}
	_, base_found := Index_Base_Lookup(index, key)
	if !buffered && !base_found {
		index.metrics.noop_count += 1
		return Mutation_Result{change = .No_Change}
	}
	if buffered && !base_found {
		Overlay_Remove_At(&index.overlay, pos)
		index.metrics.cancelled_entries += 1
	} else {
		_, err := Overlay_Set_At_With_Prefix(&index.overlay, key, key_pfx, 0, .Tombstone, pos, buffered)
		if err != .None {
			return Mutation_Result{change = .No_Change, error = err}
		}
	}
	index.metrics.mutation_count += 1
	index.buffer_touched = true
	if Overlay_Compact_If_Sparse(&index.overlay, index.config.compact_floor) {
		index.metrics.compactions += 1
	}
	index.revision += 1
	if Index_Is_Rebuild_Due(index) {
		Index_Rebuild(index)
		return Mutation_Result{change = .FST_Rebuilt}
	}
	return Mutation_Result{change = .Buffer_Modified}
}

Index_Get :: proc(index: ^FST_Index, key: []u8) -> (u64, bool) {
	sync.atomic_rw_mutex_shared_lock(&index.lock)
	defer sync.atomic_rw_mutex_shared_unlock(&index.lock)
	if index.overlay.entry_count != 0 {
		pos, found := Overlay_Find(&index.overlay, key)
		if found {
			entry := index.overlay.blocks[pos.block].entries[pos.index]
			if entry.state == .Tombstone {
				return 0, false
			}
			return entry.value, true
		}
	}
	return FST_Get(&index.base.fst, key)
}

Index_Contains :: proc(index: ^FST_Index, key: []u8) -> bool {
	sync.atomic_rw_mutex_shared_lock(&index.lock)
	defer sync.atomic_rw_mutex_shared_unlock(&index.lock)
	if index.overlay.entry_count != 0 {
		pos, found := Overlay_Find(&index.overlay, key)
		if found {
			return index.overlay.blocks[pos.block].entries[pos.index].state == .Live
		}
	}
	return FST_Contains(&index.base.fst, key)
}

Index_Len :: proc(index: ^FST_Index) -> u64 {
	sync.atomic_rw_mutex_shared_lock(&index.lock)
	defer sync.atomic_rw_mutex_shared_unlock(&index.lock)
	if index.overlay.entry_count == 0 {
		return index.base.fst.key_count
	}
	if !index.map_mode || index.base.fst.key_count == 0 {
		return u64(i64(index.base.fst.key_count) + i64(index.overlay.live_count) - i64(index.overlay.tombstones))
	}
	logical := i64(index.base.fst.key_count) - i64(index.overlay.tombstones)
	for blk in index.overlay.blocks {
		cnt := int(blk.count)
		for i in 0..<cnt {
			entry := blk.entries[i]
			if entry.state == .Live {
				key := Overlay_Key(&index.overlay, entry)
				if !FST_Contains(&index.base.fst, key) {
					logical += 1
				}
			}
		}
	}
	return u64(logical)
}

Index_Finish_Bulk :: proc(index: ^FST_Index) -> Mutation_Result {
	sync.atomic_rw_mutex_lock(&index.lock)
	defer sync.atomic_rw_mutex_unlock(&index.lock)
	if !index.buffer_touched && index.overlay.entry_count == 0 {
		return Mutation_Result{change = .No_Change}
	}
	if Index_Is_Rebuild_Due(index) {
		Index_Rebuild(index)
		return Mutation_Result{change = .FST_Rebuilt}
	}
	return Mutation_Result{change = .Buffer_Modified}
}

Index_Force_Rebuild :: proc(index: ^FST_Index) -> Mutation_Result {
	sync.atomic_rw_mutex_lock(&index.lock)
	defer sync.atomic_rw_mutex_unlock(&index.lock)
	Index_Rebuild(index)
	return Mutation_Result{change = .FST_Rebuilt}
}

FST_Set_Bulk_Insert :: proc(set: ^FST_Set, keys: [][]u8) -> Mutation_Result {
	inputs := make([dynamic]FST_Input, 0, len(keys))
	for key in keys {
		append(&inputs, FST_Input{key = key})
	}
	result := Index_Bulk_Insert(&set.index, inputs[:])
	delete(inputs)
	return result
}

FST_Map_Bulk_Insert :: proc(fst_map: ^FST_Map, entries: []FST_Input) -> Mutation_Result {
	return Index_Bulk_Insert(&fst_map.index, entries)
}

FST_Set_Insert :: proc(set: ^FST_Set, key: []u8) -> Mutation_Result {
	return Index_Insert(&set.index, key, 0)
}

FST_Set_Remove :: proc(set: ^FST_Set, key: []u8) -> Mutation_Result {
	return Index_Remove(&set.index, key)
}

FST_Set_Contains :: proc(set: ^FST_Set, key: []u8) -> bool {
	return Index_Contains(&set.index, key)
}

FST_Set_Len :: proc(set: ^FST_Set) -> u64 {
	return Index_Len(&set.index)
}

FST_Set_Force_Rebuild :: proc(set: ^FST_Set) -> Mutation_Result {
	return Index_Force_Rebuild(&set.index)
}

FST_Set_Finish_Bulk :: proc(set: ^FST_Set) -> Mutation_Result {
	return Index_Finish_Bulk(&set.index)
}

FST_Map_Set :: proc(fst_map: ^FST_Map, key: []u8, value: u64) -> Mutation_Result {
	return Index_Insert(&fst_map.index, key, value)
}

FST_Map_Remove :: proc(fst_map: ^FST_Map, key: []u8) -> Mutation_Result {
	return Index_Remove(&fst_map.index, key)
}

FST_Map_Get :: proc(fst_map: ^FST_Map, key: []u8) -> (u64, bool) {
	return Index_Get(&fst_map.index, key)
}

FST_Map_Contains :: proc(fst_map: ^FST_Map, key: []u8) -> bool {
	return Index_Contains(&fst_map.index, key)
}

FST_Map_Len :: proc(fst_map: ^FST_Map) -> u64 {
	return Index_Len(&fst_map.index)
}

FST_Map_Force_Rebuild :: proc(fst_map: ^FST_Map) -> Mutation_Result {
	return Index_Force_Rebuild(&fst_map.index)
}

FST_Map_Finish_Bulk :: proc(fst_map: ^FST_Map) -> Mutation_Result {
	return Index_Finish_Bulk(&fst_map.index)
}

Search_Query_Matches :: proc(query: Search_Query, key: []u8) -> bool {
	switch query.kind {
	case .Match_All:
		return true
	case .Match_None:
		return false
	case .Prefix:
		return Bytes_Has_Prefix(key, query.bytes)
	case .Substring:
		return Bytes_Contains(key, query.bytes)
	}
	return false
}

Search_Append :: #force_inline proc(results: ^Search_Results, key: []u8, value: u64) -> Engine_Error {
	if u64(len(results.bytes))+u64(len(key)) > u64(NO_INDEX) {
		return .Arena_Limit
	}
	offset := u32(len(results.bytes))
	if len(key) > 0 {
		append(&results.bytes, ..key)
	}
	append(&results.hits, Search_Hit{offset = offset, length = u32(len(key)), value = value})
	return .None
}

Index_Search :: proc(index: ^FST_Index, query: Search_Query) -> (Search_Results, Engine_Error) {
	results: Search_Results
	if query.kind == .Match_None {
		return results, .None
	}
	eff_kind := query.kind
	if eff_kind == .Substring && len(query.bytes) == 0 {
		eff_kind = .Match_All
	}
	sync.atomic_rw_mutex_shared_lock(&index.lock)
	defer sync.atomic_rw_mutex_shared_unlock(&index.lock)

	if index.overlay.entry_count == 0 {
		err: Engine_Error = .None
		switch eff_kind {
		case .Match_All:
			err = FST_Search_Match_All(&index.base.fst, &results)
		case .Prefix:
			err = FST_Search_Prefix(&index.base.fst, query.bytes, &results)
		case .Substring:
			err = FST_Search_Substring(&index.base.fst, query.bytes, &results)
		case .Match_None:
		}
		if err != .None {
			Search_Results_Destroy(&results)
			return {}, err
		}
		return results, .None
	}

	use_substr_enum := eff_kind == .Substring
	enumerator: FST_Enumerator
	sub_enum: FST_Substr_Enumerator
	enum_ok := false
	base_key: []u8
	base_value: u64
	base_ok := false
	if use_substr_enum {
		sub_enum, enum_ok = FST_Substr_Enumerator_Init(&index.base.fst, query.bytes)
		if enum_ok {
			base_key, base_value, base_ok = FST_Substr_Enumerator_Next(&sub_enum)
		}
	} else {
		prefix: []u8 = nil
		if eff_kind == .Prefix {
			prefix = query.bytes
		}
		enumerator, enum_ok = FST_Enumerator_Init(&index.base.fst, prefix)
		if enum_ok {
			base_key, base_value, base_ok = FST_Enumerator_Next(&enumerator)
		}
	}
	defer if enum_ok {
		if use_substr_enum {
			FST_Substr_Enumerator_Destroy(&sub_enum)
		} else {
			FST_Enumerator_Destroy(&enumerator)
		}
	}
	base_pfx := Key_Prefix(base_key) if base_ok else 0

	bi := 0
	si := 0
	num_blocks := len(index.overlay.blocks)
	if eff_kind == .Prefix {
		pos, _ := Overlay_Find(&index.overlay, query.bytes)
		bi = pos.block
		si = pos.index
		if bi < num_blocks && si >= int(index.overlay.blocks[bi].count) {
			bi += 1
			si = 0
		}
	}
	blk := index.overlay.blocks[bi] if bi < num_blocks else nil
	blk_cnt := int(blk.count) if blk != nil else 0

	advance_overlay := #force_inline proc(blocks: [dynamic]^Overlay_Block, bi_ptr, si_ptr, cnt_ptr: ^int, blk_ptr: ^^Overlay_Block) {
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

	for base_ok || bi < num_blocks {
		if !base_ok {
			entry := blk.entries[si]
			key := Overlay_Key(&index.overlay, entry)
			if eff_kind == .Prefix && !Bytes_Has_Prefix(key, query.bytes) {
				break
			}
			if entry.state == .Live && (eff_kind != .Substring || Bytes_Contains(key, query.bytes)) {
				if err := Search_Append(&results, key, entry.value); err != .None {
					Search_Results_Destroy(&results)
					return {}, err
				}
			}
			advance_overlay(index.overlay.blocks, &bi, &si, &blk_cnt, &blk)
			continue
		}
		if bi >= num_blocks {
			if err := Search_Append(&results, base_key, base_value); err != .None {
				Search_Results_Destroy(&results)
				return {}, err
			}
			if use_substr_enum {
				base_key, base_value, base_ok = FST_Substr_Enumerator_Next(&sub_enum)
			} else {
				base_key, base_value, base_ok = FST_Enumerator_Next(&enumerator)
			}
			continue
		}
		entry := blk.entries[si]
		o_pfx := blk.prefixes[si]
		overlay_key := Overlay_Key(&index.overlay, entry)
		if eff_kind == .Prefix && !Bytes_Has_Prefix(overlay_key, query.bytes) {
			bi = num_blocks
			continue
		}
		cmp: i32
		if base_pfx != o_pfx {
			cmp = -1 if base_pfx < o_pfx else 1
		} else {
			cmp = -Overlay_Compare_Tail(&index.overlay, entry, base_key)
		}
		if cmp < 0 {
			if err := Search_Append(&results, base_key, base_value); err != .None {
				Search_Results_Destroy(&results)
				return {}, err
			}
			if use_substr_enum {
				base_key, base_value, base_ok = FST_Substr_Enumerator_Next(&sub_enum)
			} else {
				base_key, base_value, base_ok = FST_Enumerator_Next(&enumerator)
			}
			if base_ok { base_pfx = Key_Prefix(base_key) }
		} else if cmp > 0 {
			if entry.state == .Live && (eff_kind != .Substring || Bytes_Contains(overlay_key, query.bytes)) {
				if err := Search_Append(&results, overlay_key, entry.value); err != .None {
					Search_Results_Destroy(&results)
					return {}, err
				}
			}
			advance_overlay(index.overlay.blocks, &bi, &si, &blk_cnt, &blk)
		} else {
			if entry.state == .Live && (eff_kind != .Substring || Bytes_Contains(overlay_key, query.bytes)) {
				if err := Search_Append(&results, overlay_key, entry.value); err != .None {
					Search_Results_Destroy(&results)
					return {}, err
				}
			}
			advance_overlay(index.overlay.blocks, &bi, &si, &blk_cnt, &blk)
			if use_substr_enum {
				base_key, base_value, base_ok = FST_Substr_Enumerator_Next(&sub_enum)
			} else {
				base_key, base_value, base_ok = FST_Enumerator_Next(&enumerator)
			}
			if base_ok { base_pfx = Key_Prefix(base_key) }
		}
	}
	return results, .None
}

Search_Results_Destroy :: proc(results: ^Search_Results) {
	delete(results.bytes)
	delete(results.hits)
	results^ = {}
}

FST_Set_Search :: proc(set: ^FST_Set, query: Search_Query) -> (Search_Results, Engine_Error) {
	return Index_Search(&set.index, query)
}

FST_Map_Search :: proc(fst_map: ^FST_Map, query: Search_Query) -> (Search_Results, Engine_Error) {
	return Index_Search(&fst_map.index, query)
}

