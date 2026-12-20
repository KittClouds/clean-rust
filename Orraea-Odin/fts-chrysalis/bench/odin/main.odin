package main

import "core:fmt"
import "core:os"
import "core:time"
import chrysalis "chrysalis:."

N :: 50_000
SCALE_N :: 200_000

Rng :: struct { state: u64 }

Rng_Next :: proc(rng: ^Rng) -> u64 {
	x := rng.state
	x = x ~ (x << 13)
	x = x ~ (x >> 7)
	x = x ~ (x << 17)
	rng.state = x
	return x
}

Key_Pool :: proc(count: int) -> [dynamic][8]u8 {
	keys := make([dynamic][8]u8, 0, count)
	for id in 0..<count {
		key: [8]u8
		value := u64(id)
		for i in 0..<8 {
			key[i] = u8(value >> u64(i*8))
		}
		append(&keys, key)
	}
	return keys
}

Build_Set :: proc(keys: [][8]u8) -> chrysalis.FST_Set {
	set, err := chrysalis.FST_Set_New_Default()
	assert(err == .None)
	for i in 0..<len(keys) {
		result := chrysalis.FST_Set_Insert(&set, keys[i][:])
		assert(result.error == .None)
	}
	_ = chrysalis.FST_Set_Force_Rebuild(&set)
	return set
}

Build_Map :: proc(keys: [][8]u8) -> chrysalis.FST_Map {
	fst_map, err := chrysalis.FST_Map_New_Default()
	assert(err == .None)
	for id in 0..<len(keys) {
		result := chrysalis.FST_Map_Set(&fst_map, keys[id][:], u64(id)*3+7)
		assert(result.error == .None)
	}
	_ = chrysalis.FST_Map_Force_Rebuild(&fst_map)
	return fst_map
}

Base_Bytes :: proc(index: ^chrysalis.FST_Index) -> u64 {
	fst := &index.base.fst
	return u64(cap(fst.nodes))*u64(size_of(chrysalis.FST_Node)) + u64(cap(fst.arcs))*u64(size_of(chrysalis.FST_Arc))
}

Emit :: proc(scenario: string, elapsed: i64, count: u64, checksum: u64, final_len: u64, rebuilds: u64, base_bytes: u64) {
	fmt.printf("engine=odin scenario=%s elapsed_ns=%d count=%d checksum=%d final_len=%d rebuilds=%d base_bytes=%d\n", scenario, elapsed, count, checksum, final_len, rebuilds, base_bytes)
}

Run_Build :: proc() {
	keys := Key_Pool(N)
	defer delete(keys)
	set, err := chrysalis.FST_Set_New_Default()
	assert(err == .None)
	defer chrysalis.FST_Set_Destroy(&set)
	started := time.tick_now()
	for i in 0..<len(keys) {
		result := chrysalis.FST_Set_Insert(&set, keys[i][:])
		assert(result.error == .None)
	}
	_ = chrysalis.FST_Set_Force_Rebuild(&set)
	Emit("build", i64(time.tick_since(started)), u64(N), 0, chrysalis.FST_Set_Len(&set), set.index.metrics.num_rebuilds, Base_Bytes(&set.index))
}

Run_Lookup :: proc() {
	keys := Key_Pool(N*2)
	defer delete(keys)
	set := Build_Set(keys[:N])
	defer chrysalis.FST_Set_Destroy(&set)
	rng := Rng{state = 0x9e37_79b9_7f4a_7c15}
	hits := u64(0)
	started := time.tick_now()
	for _ in 0..<500_000 {
		key := keys[int(Rng_Next(&rng) % u64(len(keys)))]
		if chrysalis.FST_Set_Contains(&set, key[:]) { hits += 1 }
	}
	Emit("lookup", i64(time.tick_since(started)), 500_000, hits, chrysalis.FST_Set_Len(&set), set.index.metrics.num_rebuilds, Base_Bytes(&set.index))
}

Run_Mixed :: proc() {
	keys := Key_Pool(25_000)
	defer delete(keys)
	set, err := chrysalis.FST_Set_New_Default()
	assert(err == .None)
	defer chrysalis.FST_Set_Destroy(&set)
	rng := Rng{state = 0xd1b5_4a32_d192_ed03}
	hits := u64(0)
	started := time.tick_now()
	for _ in 0..<100_000 {
		key := keys[int(Rng_Next(&rng) % u64(len(keys)))]
		switch Rng_Next(&rng) % 10 {
		case 0..=3:
			_ = chrysalis.FST_Set_Insert(&set, key[:])
		case 4..=7:
			_ = chrysalis.FST_Set_Remove(&set, key[:])
		case:
			if chrysalis.FST_Set_Contains(&set, key[:]) { hits += 1 }
		}
	}
	Emit("mixed", i64(time.tick_since(started)), 100_000, hits, chrysalis.FST_Set_Len(&set), set.index.metrics.num_rebuilds, Base_Bytes(&set.index))
}

Run_Map_Mixed :: proc() {
	keys := Key_Pool(N)
	defer delete(keys)
	fst_map := Build_Map(keys[:])
	defer chrysalis.FST_Map_Destroy(&fst_map)
	rng := Rng{state = 0xe703_7ed1_a0b4_28db}
	hits := u64(0)
	checksum := u64(0)
	started := time.tick_now()
	for _ in 0..<100_000 {
		key := keys[int(Rng_Next(&rng) % u64(len(keys)))]
		switch Rng_Next(&rng) % 10 {
		case 0..=3:
			value := Rng_Next(&rng)
			_ = chrysalis.FST_Map_Set(&fst_map, key[:], value)
		case 4..=7:
			_ = chrysalis.FST_Map_Remove(&fst_map, key[:])
		case:
			value, found := chrysalis.FST_Map_Get(&fst_map, key[:])
			if found {
				hits += 1
				checksum += value
			}
		}
	}
	Emit("map_mixed", i64(time.tick_since(started)), hits, checksum, chrysalis.FST_Map_Len(&fst_map), fst_map.index.metrics.num_rebuilds, Base_Bytes(&fst_map.index))
}

Run_Map_Lookup :: proc() {
	keys := Key_Pool(N)
	defer delete(keys)
	fst_map := Build_Map(keys[:])
	defer chrysalis.FST_Map_Destroy(&fst_map)
	rng := Rng{state = 0xa076_1d64_78bd_642f}
	checksum := u64(0)
	started := time.tick_now()
	for _ in 0..<500_000 {
		key := keys[int(Rng_Next(&rng) % u64(len(keys)))]
		value, found := chrysalis.FST_Map_Get(&fst_map, key[:])
		if found { checksum += value }
	}
	Emit("map_lookup", i64(time.tick_since(started)), 500_000, checksum, chrysalis.FST_Map_Len(&fst_map), fst_map.index.metrics.num_rebuilds, Base_Bytes(&fst_map.index))
}

Run_Prefix :: proc() {
	keys := Key_Pool(N)
	defer delete(keys)
	set := Build_Set(keys[:])
	defer chrysalis.FST_Set_Destroy(&set)
	prefix := []u8{0}
	count := u64(0)
	checksum := u64(0)
	started := time.tick_now()
	for _ in 0..<100 {
		results, err := chrysalis.FST_Set_Search(&set, chrysalis.Search_Query{kind = .Prefix, bytes = prefix})
		assert(err == .None)
		count += u64(len(results.hits))
		for hit in results.hits {
			start := int(hit.offset)
			end := start+int(hit.length)
			for byte in results.bytes[start:end] { checksum += u64(byte) }
		}
		chrysalis.Search_Results_Destroy(&results)
	}
	Emit("prefix", i64(time.tick_since(started)), count, checksum, chrysalis.FST_Set_Len(&set), set.index.metrics.num_rebuilds, Base_Bytes(&set.index))
}

Run_Substring :: proc() {
	keys := Key_Pool(N)
	defer delete(keys)
	set := Build_Set(keys[:])
	defer chrysalis.FST_Set_Destroy(&set)
	needle := []u8{42}
	count := u64(0)
	checksum := u64(0)
	started := time.tick_now()
	for _ in 0..<20 {
		results, err := chrysalis.FST_Set_Search(&set, chrysalis.Search_Query{kind = .Substring, bytes = needle})
		assert(err == .None)
		count += u64(len(results.hits))
		for hit in results.hits {
			start := int(hit.offset)
			end := start+int(hit.length)
			for byte in results.bytes[start:end] { checksum += u64(byte) }
		}
		chrysalis.Search_Results_Destroy(&results)
	}
	Emit("substring", i64(time.tick_since(started)), count, checksum, chrysalis.FST_Set_Len(&set), set.index.metrics.num_rebuilds, Base_Bytes(&set.index))
}

Run_Match_All :: proc() {
	keys := Key_Pool(N)
	defer delete(keys)
	set := Build_Set(keys[:])
	defer chrysalis.FST_Set_Destroy(&set)
	count := u64(0)
	checksum := u64(0)
	started := time.tick_now()
	results, err := chrysalis.FST_Set_Search(&set, chrysalis.Search_Query{kind = .Match_All})
	assert(err == .None)
	count = u64(len(results.hits))
	for hit in results.hits {
		start := int(hit.offset)
		end := start+int(hit.length)
		for byte in results.bytes[start:end] { checksum += u64(byte) }
	}
	chrysalis.Search_Results_Destroy(&results)
	Emit("match_all", i64(time.tick_since(started)), count, checksum, chrysalis.FST_Set_Len(&set), set.index.metrics.num_rebuilds, Base_Bytes(&set.index))
}

Run_Match_None :: proc() {
	keys := Key_Pool(N)
	defer delete(keys)
	set := Build_Set(keys[:])
	defer chrysalis.FST_Set_Destroy(&set)
	started := time.tick_now()
	results, err := chrysalis.FST_Set_Search(&set, chrysalis.Search_Query{kind = .Match_None})
	assert(err == .None)
	count := u64(len(results.hits))
	chrysalis.Search_Results_Destroy(&results)
	Emit("match_none", i64(time.tick_since(started)), count, 0, chrysalis.FST_Set_Len(&set), set.index.metrics.num_rebuilds, Base_Bytes(&set.index))
}

Run_Stream :: proc() {
	keys := Key_Pool(N)
	defer delete(keys)
	set := Build_Set(keys[:])
	defer chrysalis.FST_Set_Destroy(&set)
	count := u64(0)
	checksum := u64(0)
	started := time.tick_now()
	stream := chrysalis.FST_Set_Stream(&set)
	for {
		key, _, ok := chrysalis.FST_Stream_Next(&stream)
		if !ok { break }
		count += 1
		for byte in key { checksum += u64(byte) }
	}
	chrysalis.FST_Stream_Destroy(&stream)
	Emit("stream", i64(time.tick_since(started)), count, checksum, chrysalis.FST_Set_Len(&set), set.index.metrics.num_rebuilds, Base_Bytes(&set.index))
}

Run_Bulk :: proc() {
	keys := Key_Pool(N+4_096)
	defer delete(keys)
	set := Build_Set(keys[:N])
	defer chrysalis.FST_Set_Destroy(&set)
	inputs := make([][]u8, 4_096)
	for i in 0..<4_096 {
		inputs[i] = keys[N+i][:]
	}
	started := time.tick_now()
	result := chrysalis.FST_Set_Bulk_Insert(&set, inputs[:])
	assert(result.error == .None)
	bulk_ns := i64(time.tick_since(started))
	finish_started := time.tick_now()
	_ = chrysalis.FST_Set_Finish_Bulk(&set)
	finish_ns := i64(time.tick_since(finish_started))
	fmt.printf("engine=odin scenario=bulk elapsed_ns=%d finish_ns=%d count=4096 checksum=0 final_len=%d rebuilds=%d base_bytes=%d\n", bulk_ns, finish_ns, chrysalis.FST_Set_Len(&set), set.index.metrics.num_rebuilds, Base_Bytes(&set.index))
	delete(inputs)
}

Run_Rebuild :: proc() {
	keys := Key_Pool(N+10_000)
	defer delete(keys)
	set := Build_Set(keys[:N])
	defer chrysalis.FST_Set_Destroy(&set)
	for i in 0..<9_999 {
		result := chrysalis.FST_Set_Insert(&set, keys[N+i][:])
		assert(result.error == .None)
	}
	started := time.tick_now()
	result := chrysalis.FST_Set_Insert(&set, keys[N+9_999][:])
	elapsed := i64(time.tick_since(started))
	assert(result.error == .None && result.change == .FST_Rebuilt)
	Emit("rebuild", elapsed, 1, 0, chrysalis.FST_Set_Len(&set), set.index.metrics.num_rebuilds, Base_Bytes(&set.index))
}

Run_Scale_200K :: proc() {
	keys := Key_Pool(SCALE_N)
	defer delete(keys)
	set, set_err := chrysalis.FST_Set_New_Default()
	assert(set_err == .None)
	set_started := time.tick_now()
	for id in 0..<len(keys) {
		result := chrysalis.FST_Set_Insert(&set, keys[id][:])
		assert(result.error == .None)
	}
	_ = chrysalis.FST_Set_Force_Rebuild(&set)
	set_ns := i64(time.tick_since(set_started))
	set_bytes := Base_Bytes(&set.index)
	set_rebuilds := set.index.metrics.num_rebuilds
	assert(chrysalis.FST_Set_Len(&set) == SCALE_N)
	chrysalis.FST_Set_Destroy(&set)

	fst_map, map_err := chrysalis.FST_Map_New_Default()
	assert(map_err == .None)
	map_started := time.tick_now()
	for id in 0..<SCALE_N {
		result := chrysalis.FST_Map_Set(&fst_map, keys[id][:], u64(id)*3+7)
		assert(result.error == .None)
	}
	_ = chrysalis.FST_Map_Force_Rebuild(&fst_map)
	map_ns := i64(time.tick_since(map_started))
	map_bytes := Base_Bytes(&fst_map.index)
	map_rebuilds := fst_map.index.metrics.num_rebuilds
	assert(chrysalis.FST_Map_Len(&fst_map) == SCALE_N)
	checksum := u64(0)
	for id := 0; id < SCALE_N; id += 997 {
		value, found := chrysalis.FST_Map_Get(&fst_map, keys[id][:])
		assert(found && value == u64(id)*3+7)
		checksum += value
	}
	fmt.printf("engine=odin scenario=scale200 elapsed_ns=%d set_build_ns=%d map_build_ns=%d count=%d checksum=%d final_len=%d rebuilds=%d base_bytes=%d set_base_bytes=%d map_base_bytes=%d\n", set_ns+map_ns, set_ns, map_ns, SCALE_N*2, checksum, chrysalis.FST_Map_Len(&fst_map), set_rebuilds+map_rebuilds, set_bytes+map_bytes, set_bytes, map_bytes)
	chrysalis.FST_Map_Destroy(&fst_map)
}

main :: proc() {
	scenario := "build"
	if len(os.args) > 1 { scenario = os.args[1] }
	switch scenario {
	case "build": Run_Build()
	case "lookup": Run_Lookup()
	case "mixed": Run_Mixed()
	case "map_mixed": Run_Map_Mixed()
	case "map_lookup": Run_Map_Lookup()
	case "prefix": Run_Prefix()
	case "substring": Run_Substring()
	case "match_all": Run_Match_All()
	case "match_none": Run_Match_None()
	case "stream": Run_Stream()
	case "bulk": Run_Bulk()
	case "rebuild": Run_Rebuild()
	case "scale200": Run_Scale_200K()
	case: panic("unknown scenario")
	}
}
