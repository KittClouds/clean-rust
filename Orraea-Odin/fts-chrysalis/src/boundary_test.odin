package chrysalis

import "core:testing"

@(test)
test_output_pushing_shares_map_suffixes_without_changing_values :: proc(t: ^testing.T) {
	inputs := []FST_Input{
		{key = []u8{'a'}, value = 10},
		{key = []u8{'b'}, value = 30},
	}
	fst := FST_Build(inputs)
	defer FST_Destroy(&fst)
	testing.expect(t, len(fst.nodes) == 2)
	testing.expect(t, fst.root_output == 10)
	for input in inputs {
		value, found := FST_Get(&fst, input.key)
		testing.expect(t, found && value == input.value)
	}
	e, ok := FST_Enumerator_Init(&fst)
	testing.expect(t, ok)
	for input in inputs {
		key, value, found := FST_Enumerator_Next(&e)
		testing.expect(t, found && Bytes_Equal(key, input.key) && value == input.value)
	}
	FST_Enumerator_Destroy(&e)
}

@(test)
test_maximum_operating_key_and_checkpoint_overflow_refusal :: proc(t: ^testing.T) {
	set, err := FST_Set_New_Default()
	testing.expect(t, err == .None)
	defer FST_Set_Destroy(&set)
	long_key: [256]u8
	for i in 0..<len(long_key) { long_key[i] = u8(i) }
	result := FST_Set_Insert(&set, long_key[:])
	testing.expect(t, result.error == .None && FST_Set_Contains(&set, long_key[:]))
	_ = FST_Set_Force_Rebuild(&set)
	stream := FST_Set_Stream(&set)
	key, _, found := FST_Stream_Next(&stream)
	testing.expect(t, found && Bytes_Equal(key, long_key[:]))
	FST_Stream_Destroy(&stream)

	fst_map, map_err := FST_Map_New_Default()
	testing.expect(t, map_err == .None)
	defer FST_Map_Destroy(&fst_map)
	_ = FST_Map_Set(&fst_map, []u8{'a'}, 1)
	_ = FST_Map_Set(&fst_map, []u8{'b'}, 2)
	_ = FST_Map_Force_Rebuild(&fst_map)
	checkpoint := FST_Map_Checkpoint(&fst_map)
	for i in 0..<8 { checkpoint[56+i] = 0xff }
	hash := Checkpoint_Hash(checkpoint[:len(checkpoint)-8])
	for i in 0..<8 { checkpoint[len(checkpoint)-8+i] = u8(hash >> u64(i*8)) }
	corrupt, corrupt_err := FST_Map_From_Checkpoint(checkpoint)
	testing.expect(t, corrupt_err == .Malformed_Checkpoint)
	FST_Map_Destroy(&corrupt)
	delete(checkpoint)
}
