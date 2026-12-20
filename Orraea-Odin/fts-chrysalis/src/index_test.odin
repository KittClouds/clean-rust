package chrysalis

import "core:testing"

@(test)
test_set_mutation_overlay_rebuild_and_prefix_search :: proc(t: ^testing.T) {
	config := Default_Config()
	config.rebuild_adds = 100
	set, err := FST_Set_New(config)
	testing.expect(t, err == .None)
	defer FST_Set_Destroy(&set)

	empty := []u8{}
	a := []u8{'a'}
	a_zero := []u8{'a', 0}
	ab := []u8{'a', 'b'}
	binary := []u8{'b', 0, 0xff}
	keys := make([dynamic][]u8)
	append(&keys, empty)
	append(&keys, a)
	append(&keys, a_zero)
	append(&keys, ab)
	append(&keys, binary)
	for key in keys {
		result := FST_Set_Insert(&set, key)
		testing.expect(t, result.error == .None && result.change == .Buffer_Modified)
	}
	delete(keys)
	testing.expect(t, FST_Set_Len(&set) == 5)
	testing.expect(t, FST_Set_Force_Rebuild(&set).change == .FST_Rebuilt)
	testing.expect(t, FST_Set_Remove(&set, a_zero).change == .Buffer_Modified)
	testing.expect(t, !FST_Set_Contains(&set, a_zero))
	testing.expect(t, FST_Set_Insert(&set, a_zero).change == .Buffer_Modified)
	testing.expect(t, FST_Set_Contains(&set, a_zero))
	noop := FST_Set_Insert(&set, a)
	testing.expect(t, noop.change == .No_Change && noop.error == .None)

	results, search_err := FST_Set_Search(&set, Search_Query{kind = .Prefix, bytes = a})
	testing.expect(t, search_err == .None && len(results.hits) == 3)
	testing.expect(t, Bytes_Equal(results.bytes[int(results.hits[0].offset):int(results.hits[0].offset+results.hits[0].length)], a))
	testing.expect(t, Bytes_Equal(results.bytes[int(results.hits[1].offset):int(results.hits[1].offset+results.hits[1].length)], a_zero))
	testing.expect(t, Bytes_Equal(results.bytes[int(results.hits[2].offset):int(results.hits[2].offset+results.hits[2].length)], ab))
	Search_Results_Destroy(&results)

	results, search_err = FST_Set_Search(&set, Search_Query{kind = .Substring, bytes = []u8{0, 0xff}})
	testing.expect(t, search_err == .None && len(results.hits) == 1)
	Search_Results_Destroy(&results)
	results, search_err = FST_Set_Search(&set, Search_Query{kind = .Match_None})
	testing.expect(t, search_err == .None && len(results.hits) == 0)
	Search_Results_Destroy(&results)
}

@(test)
test_map_replacement_bulk_and_rebuild_policy :: proc(t: ^testing.T) {
	config := Default_Config()
	config.rebuild_adds = 2
	config.delete_ratio_n = 1
	config.delete_ratio_d = 3
	fst_map, err := FST_Map_New(config)
	testing.expect(t, err == .None)
	defer FST_Map_Destroy(&fst_map)

	base := []FST_Input{
		{key = []u8{'a'}, value = 10},
		{key = []u8{'b'}, value = 20},
		{key = []u8{'c'}, value = 30},
		{key = []u8{'d'}, value = 40},
	}
	result := FST_Map_Bulk_Insert(&fst_map, base)
	testing.expect(t, result.change == .Buffer_Modified && result.error == .None)
	result = FST_Map_Finish_Bulk(&fst_map)
	testing.expect(t, result.change == .FST_Rebuilt)

	testing.expect(t, FST_Map_Set(&fst_map, []u8{'b'}, 21).change == .Buffer_Modified)
	value, found := FST_Map_Get(&fst_map, []u8{'b'})
	testing.expect(t, found && value == 21)
	noop := FST_Map_Set(&fst_map, []u8{'b'}, 21)
	testing.expect(t, noop.change == .No_Change)

	bulk := []FST_Input{
		{key = []u8{'e'}, value = 50},
		{key = []u8{'f'}, value = 60},
	}
	result = FST_Map_Bulk_Insert(&fst_map, bulk)
	testing.expect(t, result.change == .Buffer_Modified)
	_, found = FST_Map_Get(&fst_map, []u8{'f'})
	testing.expect(t, found)
	result = FST_Map_Finish_Bulk(&fst_map)
	testing.expect(t, result.change == .FST_Rebuilt)

	too_many := make([dynamic]FST_Input, 4_097)
	result = FST_Map_Bulk_Insert(&fst_map, too_many[:])
	testing.expect(t, result.error == .Bulk_Limit)
	delete(too_many)
	value, found = FST_Map_Get(&fst_map, []u8{'b'})
	testing.expect(t, found && value == 21 && FST_Map_Len(&fst_map) == 6)

	result = FST_Map_Remove(&fst_map, []u8{'a'})
	testing.expect(t, result.change == .Buffer_Modified)
	result = FST_Map_Remove(&fst_map, []u8{'b'})
	testing.expect(t, result.change == .FST_Rebuilt)
	testing.expect(t, FST_Map_Len(&fst_map) == 4)
}

@(test)
test_bulk_map_last_write_wins_even_when_net_overlay_is_empty :: proc(t: ^testing.T) {
	config := Default_Config()
	fst_map, err := FST_Map_New(config)
	testing.expect(t, err == .None)
	defer FST_Map_Destroy(&fst_map)

	x := []u8{'x'}
	_ = FST_Map_Set(&fst_map, x, 1)
	_ = FST_Map_Force_Rebuild(&fst_map)
	entries := []FST_Input{
		{key = x, value = 2},
		{key = x, value = 1},
	}
	result := FST_Map_Bulk_Insert(&fst_map, entries)
	testing.expect(t, result.change == .Buffer_Modified)
	value, found := FST_Map_Get(&fst_map, x)
	testing.expect(t, found && value == 1 && Overlay_Len(&fst_map.index.overlay) == 0)
	result = FST_Map_Finish_Bulk(&fst_map)
	testing.expect(t, result.change == .Buffer_Modified)
}

@(test)
test_stream_is_detached_across_mutation_and_rebuild :: proc(t: ^testing.T) {
	set, err := FST_Set_New_Default()
	testing.expect(t, err == .None)
	defer FST_Set_Destroy(&set)
	a := []u8{'a'}
	b := []u8{'b'}
	c := []u8{'c'}
	_ = FST_Set_Insert(&set, a)
	_ = FST_Set_Insert(&set, b)
	_ = FST_Set_Force_Rebuild(&set)
	stream := FST_Set_Stream(&set)
	_ = FST_Set_Remove(&set, a)
	_ = FST_Set_Insert(&set, c)
	_ = FST_Set_Force_Rebuild(&set)
	key, _, ok := FST_Stream_Next(&stream)
	testing.expect(t, ok && Bytes_Equal(key, a))
	key, _, ok = FST_Stream_Next(&stream)
	testing.expect(t, ok && Bytes_Equal(key, b))
	_, _, ok = FST_Stream_Next(&stream)
	testing.expect(t, !ok)
	FST_Stream_Destroy(&stream)

	current := FST_Set_Stream(&set)
	key, _, ok = FST_Stream_Next(&current)
	testing.expect(t, ok && Bytes_Equal(key, b))
	key, _, ok = FST_Stream_Next(&current)
	testing.expect(t, ok && Bytes_Equal(key, c))
	_, _, ok = FST_Stream_Next(&current)
	testing.expect(t, !ok)
	FST_Stream_Destroy(&current)
}

@(test)
test_checkpoint_round_trip_preserves_base_buffer_and_revisions :: proc(t: ^testing.T) {
	config := Default_Config()
	config.rebuild_adds = 100
	set, err := FST_Set_New(config)
	testing.expect(t, err == .None)
	defer FST_Set_Destroy(&set)
	a := []u8{'a'}
	b := []u8{'b', 0, 0xff}
	c := []u8{'c'}
	_ = FST_Set_Insert(&set, a)
	_ = FST_Set_Insert(&set, b)
	_ = FST_Set_Force_Rebuild(&set)
	_ = FST_Set_Remove(&set, a)
	_ = FST_Set_Insert(&set, c)
	checkpoint := FST_Set_Checkpoint(&set)
	restored, restore_err := FST_Set_From_Checkpoint(checkpoint)
	delete(checkpoint)
	testing.expect(t, restore_err == .None)
	defer FST_Set_Destroy(&restored)
	testing.expect(t, FST_Set_Len(&restored) == 2)
	testing.expect(t, !FST_Set_Contains(&restored, a))
	testing.expect(t, FST_Set_Contains(&restored, b) && FST_Set_Contains(&restored, c))
	testing.expect(t, restored.index.generation == set.index.generation)
	testing.expect(t, restored.index.revision == set.index.revision)
	stream := FST_Set_Stream(&restored)
	key, _, ok := FST_Stream_Next(&stream)
	testing.expect(t, ok && Bytes_Equal(key, b))
	key, _, ok = FST_Stream_Next(&stream)
	testing.expect(t, ok && Bytes_Equal(key, c))
	_, _, ok = FST_Stream_Next(&stream)
	testing.expect(t, !ok)
	FST_Stream_Destroy(&stream)
}

@(test)
test_map_checkpoint_round_trip_and_corruption_refusal :: proc(t: ^testing.T) {
	fst_map, err := FST_Map_New_Default()
	testing.expect(t, err == .None)
	defer FST_Map_Destroy(&fst_map)
	x := []u8{'x'}
	y := []u8{'y', 0x80}
	_ = FST_Map_Set(&fst_map, x, 0xffff_ffff_ffff_ffff)
	_ = FST_Map_Set(&fst_map, y, 0)
	_ = FST_Map_Force_Rebuild(&fst_map)
	_ = FST_Map_Set(&fst_map, x, 7)
	_ = FST_Map_Remove(&fst_map, y)
	checkpoint := FST_Map_Checkpoint(&fst_map)
	restored, restore_err := FST_Map_From_Checkpoint(checkpoint)
	testing.expect(t, restore_err == .None)
	defer FST_Map_Destroy(&restored)
	value, found := FST_Map_Get(&restored, x)
	testing.expect(t, found && value == 7)
	_, found = FST_Map_Get(&restored, y)
	testing.expect(t, !found)

	checkpoint[30] = checkpoint[30] ~ 0x40
	corrupt, corrupt_err := FST_Map_From_Checkpoint(checkpoint)
	testing.expect(t, corrupt_err == .Malformed_Checkpoint)
	FST_Map_Destroy(&corrupt)
	delete(checkpoint)
	truncated, truncated_err := FST_Map_From_Checkpoint([]u8{'C', 'H', 'R'})
	testing.expect(t, truncated_err == .Malformed_Checkpoint)
	FST_Map_Destroy(&truncated)
}
