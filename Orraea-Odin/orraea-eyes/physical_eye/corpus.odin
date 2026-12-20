package physical_eye

import "core:fmt"
import "core:os"
import "core:strings"

E2_CORPUS_SEED :: u64(0x6a09e667f3bcc909)
E2_COALESCE_CASES :: 1_280
E2_MERKLE_CASES :: 1_000

E2_Rng :: struct { state: u64 }

e2_rng_next :: proc "contextless" (rng: ^E2_Rng) -> u64 {
	value := rng.state
	value = value ~ (value << 13)
	value = value ~ (value >> 7)
	value = value ~ (value << 17)
	rng.state = value
	return value
}

append_range_list :: proc(builder: ^strings.Builder, ranges: []Byte_Range) {
	for range, i in ranges {
		if i > 0 { strings.write_byte(builder, ',') }
		fmt.sbprintf(builder, "%d:%d", range.start, range.end)
	}
}

append_indices :: proc(builder: ^strings.Builder, requested: []bool) {
	first := true
	for is_requested, i in requested {
		if !is_requested { continue }
		if !first { strings.write_byte(builder, ',') }
		fmt.sbprintf(builder, "%d", i)
		first = false
	}
}

write_e2_candidate :: proc(output_path: string) -> (bool, int, int) {
	builder: strings.Builder
	strings.builder_init(&builder)
	defer strings.builder_destroy(&builder)
	fmt.sbprintf(&builder, "#E2PHYSICALV1\tseed=%016x\tcoalesce=%d\tmerkle=%d\n", E2_CORPUS_SEED, E2_COALESCE_CASES, E2_MERKLE_CASES)
	rng := E2_Rng{state=E2_CORPUS_SEED}
	for case_id in 0 ..< E2_COALESCE_CASES {
		n := 1+int(e2_rng_next(&rng)%8)
		lambda := e2_rng_next(&rng)%21
		input: [MAX_COALESCE_RANGES]Byte_Range
		cursor := u64(case_id*17)
		for i in 0 ..< n {
			length := 1+e2_rng_next(&rng)%17
			input[i] = {start=cursor,end=cursor+length}
			cursor = input[i].end+e2_rng_next(&rng)%21
		}
		output: [MAX_COALESCE_RANGES]Byte_Range
		result := coalesce_ranges(input[:n],lambda,output[:])
		if result.err != .None { return false, case_id, 0 }
		fmt.sbprintf(&builder,"COALESCE\t%d\t%d\t",case_id,lambda)
		append_range_list(&builder,input[:n])
		strings.write_byte(&builder,'\t')
		append_range_list(&builder,output[:result.count])
		fmt.sbprintf(&builder,"\t%d\n",coalesced_objective(output[:result.count],lambda))
	}
	lengths := [?]int{0,3,64,1_024,1_025,65_536}
	for length in lengths {
		data: [B3_MAX_BYTES]u8
		for i in 0 ..< length { data[i] = u8((i*37+11)%256) }
		digest, err := blake3_hash_32(data[:length])
		if err != .None { return false, 0, 0 }
		fmt.sbprintf(&builder,"B3\t%d\t",length)
		for byte in digest { fmt.sbprintf(&builder,"%02x",byte) }
		strings.write_byte(&builder,'\n')
	}
	root_leaf_counts := [?]int{2,3,5,8,17}
	for leaf_count in root_leaf_counts {
		leaves: [32][32]u8
		for i in 0 ..< leaf_count {
			payload := [?]u8{u8(i),u8(i>>8),u8(leaf_count),0xa5}
			leaves[i], _ = blake3_hash_32(payload[:])
		}
		root, err := merkle_root_from_leaves(leaves[:leaf_count])
		if err != .None { return false, 0, 0 }
		fmt.sbprintf(&builder,"MROOT\t%d\t",leaf_count)
		for byte in root { fmt.sbprintf(&builder,"%02x",byte) }
		strings.write_byte(&builder,'\n')
	}
	for case_id in 0 ..< E2_MERKLE_CASES {
		leaf_count := 1+int(e2_rng_next(&rng)%257)
		requested: [MAX_MERKLE_LEAVES]bool
		any := false
		for i in 0 ..< leaf_count {
			requested[i] = e2_rng_next(&rng)%7 == 0
			any = any || requested[i]
		}
		if !any { requested[e2_rng_next(&rng)%u64(leaf_count)] = true }
		padded := 1
		for padded < leaf_count { padded *= 2 }
		active: [MAX_MERKLE_LEAVES]bool
		next: [MAX_MERKLE_LEAVES]bool
		result := merkle_multiproof_count(requested[:leaf_count],active[:padded],next[:padded])
		if result.err != .None { return false, 0, case_id }
		fmt.sbprintf(&builder,"MERKLE\t%d\t%d\t",case_id,leaf_count)
		append_indices(&builder,requested[:leaf_count])
		fmt.sbprintf(&builder,"\t%d\t%d\t%d\n",result.sibling_hashes,result.rehash_nodes,result.levels)
	}
	tiles: [16]Product_Entry
	for s in 0 ..< 4 {
		for m in 0 ..< 4 {
			index := s*4+m
			tiles[index] = {entity_id=u64(index+1),structural_bin=u8(s),semantic_bin=u8(m),payload_index=u32(index)}
		}
	}
	tile_shapes := [?][2]int{{4,4},{1,16},{16,1}}
	for shape in tile_shapes {
		out: [16]Product_Entry
		res := product_tile_directory(tiles[:],out[:],4,4,shape[0],shape[1])
		if res.err != .None { return false, 0, 0 }
		fmt.sbprintf(&builder,"TILE\t%d\t%d\n",shape[0],res.page_count)
	}
	strings.write_string(&builder,"PAIR\t")
	for cell in 0 ..< 4 {
		for repeat in 0 ..< 2 {
			if cell != 0 || repeat != 0 { strings.write_byte(&builder,',') }
			fmt.sbprintf(&builder,"%d:%d",cell/2,cell/2)
		}
	}
	strings.write_byte(&builder,'\t')
	for cell in 0 ..< 4 {
		for repeat in 0 ..< 2 {
			if cell != 0 || repeat != 0 { strings.write_byte(&builder,',') }
			fmt.sbprintf(&builder,"%d:%d",cell/2,(cell/2) ~ 1)
		}
	}
	strings.write_byte(&builder,'\n')
	data := strings.to_string(builder)
	write_err := os.write_entire_file(output_path,data)
	return write_err == nil,E2_COALESCE_CASES,E2_MERKLE_CASES
}
