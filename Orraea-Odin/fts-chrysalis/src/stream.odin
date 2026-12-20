package chrysalis

import "core:sync"

FST_Stream_Init :: proc(index: ^FST_Index) -> FST_Merged_Stream {
	stream: FST_Merged_Stream
	sync.atomic_rw_mutex_shared_lock(&index.lock)
	stream.base = index.base
	FST_Store_Retain(stream.base)
	stream.overlay = Overlay_Clone(&index.overlay)
	sync.atomic_rw_mutex_shared_unlock(&index.lock)
	if stream.base.fst.key_count > 0 {
		enumerator, enum_ok := FST_Enumerator_Init(&stream.base.fst)
		stream.enumerator = enumerator
		if enum_ok {
			stream.base_key, stream.base_value, stream.base_ok = FST_Enumerator_Next(&stream.enumerator)
		}
	}
	return stream
}

Stream_Advance_Overlay :: #force_inline proc(stream: ^FST_Merged_Stream) {
	blk := stream.overlay.blocks[stream.overlay_block]
	stream.overlay_index += 1
	if stream.overlay_index >= int(blk.count) {
		stream.overlay_block += 1
		stream.overlay_index = 0
	}
}

FST_Stream_Next :: proc(stream: ^FST_Merged_Stream) -> (key: []u8, value: u64, ok: bool) {
	if stream.overlay.entry_count == 0 {
		if !stream.base_ok {
			return nil, 0, false
		}
		if stream.advance_base {
			k, v, has_next := FST_Enumerator_Next(&stream.enumerator)
			if !has_next {
				stream.base_ok = false
				return nil, 0, false
			}
			return k, v, true
		}
		stream.advance_base = true
		return stream.base_key, stream.base_value, true
	}

	num_blocks := len(stream.overlay.blocks)
	for stream.base_ok || stream.overlay_block < num_blocks {
		if stream.advance_base {
			stream.base_key, stream.base_value, stream.base_ok = FST_Enumerator_Next(&stream.enumerator)
			stream.advance_base = false
		}
		if !stream.base_ok && stream.overlay_block >= num_blocks {
			break
		}
		if !stream.base_ok {
			entry := stream.overlay.blocks[stream.overlay_block].entries[stream.overlay_index]
			Stream_Advance_Overlay(stream)
			if entry.state == .Live {
				return Overlay_Key(&stream.overlay, entry), entry.value, true
			}
			continue
		}
		if stream.overlay_block >= num_blocks {
			stream.advance_base = true
			return stream.base_key, stream.base_value, true
		}
		blk := stream.overlay.blocks[stream.overlay_block]
		entry := blk.entries[stream.overlay_index]
		o_pfx := blk.prefixes[stream.overlay_index]
		base_pfx := Key_Prefix(stream.base_key)
		cmp: i32
		if base_pfx != o_pfx {
			cmp = -1 if base_pfx < o_pfx else 1
		} else {
			cmp = -Overlay_Compare_Tail(&stream.overlay, entry, stream.base_key)
		}
		if cmp < 0 {
			stream.advance_base = true
			return stream.base_key, stream.base_value, true
		} else if cmp > 0 {
			Stream_Advance_Overlay(stream)
			if entry.state == .Live {
				return Overlay_Key(&stream.overlay, entry), entry.value, true
			}
		} else {
			Stream_Advance_Overlay(stream)
			stream.advance_base = true
			if entry.state == .Live {
				return Overlay_Key(&stream.overlay, entry), entry.value, true
			}
		}
	}
	return nil, 0, false
}

FST_Stream_Destroy :: proc(stream: ^FST_Merged_Stream) {
	FST_Enumerator_Destroy(&stream.enumerator)
	Overlay_Destroy(&stream.overlay)
	FST_Store_Release(stream.base)
	stream^ = {}
}

FST_Set_Stream :: proc(set: ^FST_Set) -> FST_Merged_Stream {
	return FST_Stream_Init(&set.index)
}

FST_Map_Stream :: proc(fst_map: ^FST_Map) -> FST_Merged_Stream {
	return FST_Stream_Init(&fst_map.index)
}
