package chrysalis

import "core:testing"

@(test)
test_fst_build_lookup_and_sorted_enumeration :: proc(t: ^testing.T) {
	inputs := []FST_Input{
		{key = []u8{}, value = 0},
		{key = []u8{'a'}, value = 11},
		{key = []u8{'a', 'b'}, value = 22},
		{key = []u8{'a', 'd'}, value = 33},
		{key = []u8{'b', 0, 0xff}, value = 44},
		{key = []u8{'b', 0x80}, value = 55},
	}
	fst := FST_Build(inputs)
	for input in inputs {
		value, found := FST_Get(&fst, input.key)
		testing.expectf(t, found && value == input.value, "lookup failed for %v", input.key)
	}
	_, found := FST_Get(&fst, []u8{'a', 'c'})
	testing.expect(t, !found)

	e, ok := FST_Enumerator_Init(&fst)
	testing.expect(t, ok)
	for input in inputs {
		key, value, has_next := FST_Enumerator_Next(&e)
		testing.expect(t, has_next)
		testing.expect(t, Bytes_Equal(key, input.key) && value == input.value)
	}
	_, _, has_more := FST_Enumerator_Next(&e)
	testing.expect(t, !has_more)
	FST_Enumerator_Destroy(&e)
	FST_Destroy(&fst)
}

@(test)
test_fst_prefix_enumeration :: proc(t: ^testing.T) {
	inputs := []FST_Input{
		{key = []u8{'a'}, value = 1},
		{key = []u8{'a', 'b'}, value = 2},
		{key = []u8{'b', 'a'}, value = 3},
	}
	fst := FST_Build(inputs)
	e, ok := FST_Enumerator_Init(&fst, []u8{'a'})
	testing.expect(t, ok)
	key, value, has_next := FST_Enumerator_Next(&e)
	testing.expect(t, has_next && value == 1 && Bytes_Equal(key, []u8{'a'}))
	key, value, has_next = FST_Enumerator_Next(&e)
	testing.expect(t, has_next && value == 2 && Bytes_Equal(key, []u8{'a', 'b'}))
	_, _, has_next = FST_Enumerator_Next(&e)
	testing.expect(t, !has_next)
	FST_Enumerator_Destroy(&e)
	FST_Destroy(&fst)
}

@(test)
test_overlay_base_relative_states_and_arena_compaction :: proc(t: ^testing.T) {
	b := Overlay_Init()
	key := []u8{'k', 0, 0xff}
	changed, err := Overlay_Set(&b, key, 9, .Live)
	testing.expect(t, changed && err == .None && b.live_count == 1)
	changed, err = Overlay_Set(&b, key, 10, .Live)
	testing.expect(t, changed && err == .None && b.live_count == 1)
	position, found := Overlay_Find(&b, key)
	testing.expect(t, found && Overlay_Entry(&b, position).value == 10)
	changed, err = Overlay_Set(&b, key, 0, .Tombstone)
	testing.expect(t, changed && err == .None && b.live_count == 0 && b.tombstones == 1)
	changed, err = Overlay_Set(&b, key, 0, .Tombstone)
	testing.expect(t, !changed && err == .None)
	Overlay_Remove_At(&b, position)
	testing.expect(t, Overlay_Len(&b) == 0 && b.tombstones == 0)
	compacted := Overlay_Compact_If_Sparse(&b, 1)
	testing.expect(t, compacted && len(b.bytes) == 0)
	Overlay_Destroy(&b)
}

@(test)
test_wire_dense256_fixed_width_and_checked_decode :: proc(t: ^testing.T) {
	inputs := make([]FST_Input, 256)
	defer {
		for inp in inputs { delete(inp.key) }
		delete(inputs)
	}
	for i in 0..<256 {
		k := make([]u8, 2)
		k[0] = u8(i)
		k[1] = u8(i ~ 0x55)
		val := u64(i) * 17 + 3
		if i == 250 { val = 0x1_0000_0001 }
		inputs[i] = FST_Input{key = k, value = val}
	}
	fst := FST_Build(inputs, true)
	defer FST_Destroy(&fst)

	wire := FST_Wire_Encode(&fst)
	defer delete(wire)
	decoded, ok := FST_Wire_Decode_Checked(wire)
	testing.expect(t, ok && decoded.key_count == 256)
	defer FST_Destroy(&decoded)

	for inp in inputs {
		v, found := FST_Get(&decoded, inp.key)
		testing.expect(t, found && v == inp.value)
		testing.expect(t, FST_Contains(&decoded, inp.key))
	}
	testing.expect(t, !FST_Contains(&decoded, []u8{0, 0}))

	bad := make([]u8, len(wire))
	copy(bad, wire)
	bad[0] = 'X'
	b_dec, b_ok := FST_Wire_Decode_Checked(bad)
	testing.expect(t, !b_ok)
	FST_Destroy(&b_dec)
	delete(bad)
}


