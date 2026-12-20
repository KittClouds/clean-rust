package chrysalis

import "core:testing"

Oracle_Rng :: struct { state: u64 }

Oracle_Next :: proc(rng: ^Oracle_Rng) -> u64 {
	x := rng.state
	x = x ~ (x << 13)
	x = x ~ (x >> 7)
	x = x ~ (x << 17)
	rng.state = x
	return x
}

Oracle_Init_Keys :: proc(keys: ^[32][2]u8) {
	for i in 0..<32 {
		keys[i][0] = u8(i*7)
		keys[i][1] = u8((i*31) ~ 0xa5)
	}
}

@(test)
test_incremental_set_against_independent_oracle :: proc(t: ^testing.T) {
	config := Default_Config()
	config.rebuild_adds = 13
	config.delete_ratio_n = 1
	config.delete_ratio_d = 4
	set, err := FST_Set_New(config)
	testing.expect(t, err == .None)
	defer FST_Set_Destroy(&set)
	keys: [32][2]u8
	Oracle_Init_Keys(&keys)
	present: [32]bool
	rng := Oracle_Rng{state = 0x9e37_79b9_7f4a_7c15}
	for step in 0..<2_000 {
		value := Oracle_Next(&rng)
		id := int(value % 32)
		key := keys[id][:]
		operation := (value >> 9) % 100
		if operation < 54 {
			result := FST_Set_Insert(&set, key)
			testing.expect(t, result.error == .None)
			present[id] = true
		} else if operation < 84 {
			result := FST_Set_Remove(&set, key)
			testing.expect(t, result.error == .None)
			present[id] = false
		} else {
			testing.expect(t, FST_Set_Contains(&set, key) == present[id])
		}
		want_len := u64(0)
		for is_present in present {
			if is_present { want_len += 1 }
		}
		testing.expectf(t, FST_Set_Len(&set) == want_len, "set length mismatch at step %d", step)
		if step % 29 == 0 {
			stream := FST_Set_Stream(&set)
			for i in 0..<32 {
				if present[i] {
					got, _, ok := FST_Stream_Next(&stream)
					testing.expectf(t, ok && Bytes_Equal(got, keys[i][:]), "stream mismatch at step %d id %d", step, i)
				}
			}
			_, _, ok := FST_Stream_Next(&stream)
			testing.expect(t, !ok)
			FST_Stream_Destroy(&stream)
			all, search_err := FST_Set_Search(&set, Search_Query{kind = .Match_All})
			testing.expect(t, search_err == .None && u64(len(all.hits)) == want_len)
			Search_Results_Destroy(&all)
			id = int((value >> 21) % 32)
			prefix := keys[id][0:1]
			matches: Search_Results
			matches, search_err = FST_Set_Search(&set, Search_Query{kind = .Prefix, bytes = prefix})
			expected := present[id]
			testing.expect(t, search_err == .None && len(matches.hits) == int(expected))
			Search_Results_Destroy(&matches)
		}
		if step % 113 == 0 {
			_ = FST_Set_Force_Rebuild(&set)
		}
	}
}

@(test)
test_incremental_map_against_independent_oracle :: proc(t: ^testing.T) {
	config := Default_Config()
	config.rebuild_adds = 19
	fst_map, err := FST_Map_New(config)
	testing.expect(t, err == .None)
	defer FST_Map_Destroy(&fst_map)
	keys: [32][2]u8
	Oracle_Init_Keys(&keys)
	present: [32]bool
	values: [32]u64
	rng := Oracle_Rng{state = 0xd1b5_4a32_d192_ed03}
	for step in 0..<2_000 {
		random := Oracle_Next(&rng)
		id := int(random % 32)
		key := keys[id][:]
		operation := (random >> 11) % 100
		if operation < 57 {
			value := Oracle_Next(&rng)
			result := FST_Map_Set(&fst_map, key, value)
			testing.expect(t, result.error == .None)
			present[id] = true
			values[id] = value
		} else if operation < 85 {
			result := FST_Map_Remove(&fst_map, key)
			testing.expect(t, result.error == .None)
			present[id] = false
		} else {
			got, found := FST_Map_Get(&fst_map, key)
			testing.expect(t, found == present[id] && (!found || got == values[id]))
		}
		want_len := u64(0)
		for is_present in present {
			if is_present { want_len += 1 }
		}
		testing.expectf(t, FST_Map_Len(&fst_map) == want_len, "map length mismatch at step %d", step)
		if step % 37 == 0 {
			stream := FST_Map_Stream(&fst_map)
			for i in 0..<32 {
				if present[i] {
					got_key, got_value, ok := FST_Stream_Next(&stream)
					testing.expectf(t, ok && Bytes_Equal(got_key, keys[i][:]) && got_value == values[i], "map stream mismatch at step %d id %d", step, i)
				}
			}
			_, _, ok := FST_Stream_Next(&stream)
			testing.expect(t, !ok)
			FST_Stream_Destroy(&stream)
		}
		if step % 127 == 0 {
			_ = FST_Map_Force_Rebuild(&fst_map)
		}
	}
}
