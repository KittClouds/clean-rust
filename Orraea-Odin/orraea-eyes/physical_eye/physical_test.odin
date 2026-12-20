package physical_eye

import "core:testing"
import "core:mem"

coalesce_test_rng :: proc(state: ^u64) -> u64 {
	value := state^
	value = value ~ (value << 13)
	value = value ~ (value >> 7)
	value = value ~ (value << 17)
	state^ = value
	return value
}

coalesce_bruteforce :: proc(input: []Byte_Range, lambda: u64) -> u64 {
	base_bytes: u64 = 0
	for range in input { base_bytes += range.end-range.start }
	best := u64(0xffff_ffff_ffff_ffff)
	partition_count := u64(1) << u64(max(0,len(input)-1))
	for mask in u64(0) ..< partition_count {
		// Every partition opens at least one cold-read operation.
		cost := base_bytes+lambda
		for gap_index in 0 ..< len(input)-1 {
			gap := input[gap_index+1].start-input[gap_index].end
			if (mask & (u64(1)<<u64(gap_index))) != 0 {
				cost += gap
			} else {
				cost += lambda
			}
		}
		best = min(best,cost)
	}
	return best
}

@(test)
test_product_tile_4_by_4_beats_1_by_16_and_16_by_1_page_count :: proc(t: ^testing.T) {
	input: [16]Product_Entry
	for s in 0 ..< 4 {
		for m in 0 ..< 4 {
			index := s*4+m
			input[index] = {entity_id=u64(index+1),structural_bin=u8(s),semantic_bin=u8(m),payload_index=u32(index)}
		}
	}
	whole: [16]Product_Entry
	row_pages: [16]Product_Entry
	col_pages: [16]Product_Entry
	balanced := product_tile_directory(input[:],whole[:],4,4,4,4)
	row := product_tile_directory(input[:],row_pages[:],4,4,1,16)
	col := product_tile_directory(input[:],col_pages[:],4,4,16,1)
	testing.expect_value(t, balanced.err, Tile_Error.None)
	testing.expect_value(t, balanced.page_count, 1)
	testing.expect_value(t, row.page_count, 4)
	testing.expect_value(t, col.page_count, 4)
}

@(test)
test_pairwise_marginals_do_not_determine_joint_cells :: proc(t: ^testing.T) {
	diagonal: [8]Product_Entry
	off_diagonal: [8]Product_Entry
	for cell in 0 ..< 4 {
		s := cell/2
		m := cell/2
		diagonal[cell*2] = {entity_id=u64(cell*2+1),structural_bin=u8(s),semantic_bin=u8(m)}
		diagonal[cell*2+1] = {entity_id=u64(cell*2+2),structural_bin=u8(s),semantic_bin=u8(m)}
		s2 := cell/2
		m2 := (cell/2) ~ 1
		off_diagonal[cell*2] = {entity_id=u64(cell*2+1),structural_bin=u8(s2),semantic_bin=u8(m2)}
		off_diagonal[cell*2+1] = {entity_id=u64(cell*2+2),structural_bin=u8(s2),semantic_bin=u8(m2)}
	}
	struct_a: [4]int
	struct_b: [4]int
	semantic_a: [4]int
	semantic_b: [4]int
	for a in diagonal { struct_a[a.structural_bin] += 1; semantic_a[a.semantic_bin] += 1 }
	for b in off_diagonal { struct_b[b.structural_bin] += 1; semantic_b[b.semantic_bin] += 1 }
	testing.expect(t, struct_a == struct_b && semantic_a == semantic_b, "one-dimensional marginals match exactly")
	joint_a: [4][4]int
	joint_b: [4][4]int
	for a in diagonal { joint_a[a.structural_bin][a.semantic_bin] += 1 }
	for b in off_diagonal { joint_b[b.structural_bin][b.semantic_bin] += 1 }
	testing.expect(t, joint_a != joint_b, "joint product occupancy differs despite identical marginals")
}

@(test)
test_rank4_local_cap_is_tier_gated :: proc(t: ^testing.T) {
	cap := Local_PCA_Cap{valid=true,subspace_radius=0.5,residual_radius=0.125}
	cap.basis[0][0] = 1
	cap.basis[1][1] = 1
	cap.basis[2][2] = 1
	cap.basis[3][3] = 1
	query: [PCA_DIMENSIONS]f64
	query[0] = 1
	warm := rank4_subspace_upper(cap,query,.Warm)
	cold := rank4_subspace_upper(cap,query,.Cold)
	testing.expect(t, !warm.enabled, "warm tier avoids local subspace screening")
	testing.expect(t, cold.enabled && cold.upper > 0.5 && cold.upper < 0.626, "cold tier uses conservative rank-four and residual support bounds")
	point: [PCA_DIMENSIONS]f64
	point[0] = 0.5
	point[4] = 0.125
	point_score := 0.0
	for d in 0 ..< PCA_DIMENSIONS { point_score += query[d]*point[d] }
	testing.expect(t, cold.upper >= point_score, "bound encloses a point within the configured rank-four and residual radii")
}

@(test)
test_gap_coalescing_matches_exact_partition_oracle_1280_cases :: proc(t: ^testing.T) {
	state := u64(0x6a09e667f3bcc909)
	for case_id in 0 ..< 1_280 {
		n := 1+int(coalesce_test_rng(&state)%8)
		lambda := coalesce_test_rng(&state)%21
		input: [MAX_COALESCE_RANGES]Byte_Range
		cursor := u64(case_id*17)
		for i in 0 ..< n {
			length := 1+coalesce_test_rng(&state)%17
			input[i] = {start=cursor,end=cursor+length}
			cursor = input[i].end+coalesce_test_rng(&state)%21
		}
		output: [MAX_COALESCE_RANGES]Byte_Range
		result := coalesce_ranges(input[:n],lambda,output[:])
		testing.expect_value(t, result.err, Coalesce_Error.None)
		expected := coalesce_bruteforce(input[:n],lambda)
		actual := coalesced_objective(output[:result.count],lambda)
		testing.expect_value(t, actual, expected)
	}
}

@(test)
test_merkle_multiproof_counts_unique_siblings :: proc(t: ^testing.T) {
	requested := [?]bool{false,true,false,false,true,false,false,false}
	active: [8]bool
	next: [8]bool
	result := merkle_multiproof_count(requested[:],active[:],next[:])
	testing.expect_value(t, result.err, Merkle_Error.None)
	testing.expect_value(t, result.sibling_hashes, 4)
	testing.expect_value(t, result.rehash_nodes, 5)
	testing.expect_value(t, result.levels, 3)
}

@(test)
test_merkle_multiproof_omits_deterministic_padding_siblings :: proc(t: ^testing.T) {
	requested := [?]bool{false,false,false,false,true}
	active: [8]bool
	next: [8]bool
	result := merkle_multiproof_count(requested[:],active[:],next[:])
	testing.expect_value(t,result.err,Merkle_Error.None)
	testing.expect_value(t,result.sibling_hashes,1)
	testing.expect_value(t,result.rehash_nodes,3)
}

@(test)
test_merkle_root_uses_blake3_parent_hashes :: proc(t: ^testing.T) {
	leaves: [4][32]u8
	for i in 0 ..< 4 {
		payload := [?]u8{u8(i),u8(i+1),u8(i+2)}
		leaves[i], _ = blake3_hash_32(payload[:])
	}
	root, err := merkle_root_from_leaves(leaves[:])
	testing.expect_value(t, err, Merkle_Error.None)
	testing.expect(t, root != leaves[0], "Merkle root combines leaf digests")
	root_again, err_again := merkle_root_from_leaves(leaves[:])
	testing.expect_value(t, err_again, Merkle_Error.None)
	testing.expect(t, root == root_again, "same page leaves produce deterministic root")
}

@(test)
test_merkle_multiproof_verifies_and_refuses_corruption :: proc(t: ^testing.T) {
	leaves: [5][32]u8
	for i in 0 ..< len(leaves) {
		payload := [?]u8{u8(i),u8(i+1),u8(i+2),u8(i+3)}
		leaves[i], _ = blake3_hash_32(payload[:])
	}
	requested := [?]bool{false,false,false,false,true}
	proof: [32]Merkle_Sibling
	root, proof_count, build_err := merkle_build_multiproof(leaves[:],requested[:],proof[:])
	testing.expect_value(t,build_err,Merkle_Error.None)
	testing.expect_value(t,proof_count,1)
	selected_indices := [?]u16{4}
	selected_hashes := [?][32]u8{leaves[4]}
	verify_err := merkle_verify_multiproof(5,selected_indices[:],selected_hashes[:],proof[:proof_count],root)
	testing.expect_value(t,verify_err,Merkle_Error.None)
	corrupted := proof
	corrupted[0].hash[0] = corrupted[0].hash[0] ~ 1
	corrupt_err := merkle_verify_multiproof(5,selected_indices[:],selected_hashes[:],corrupted[:proof_count],root)
	testing.expect_value(t,corrupt_err,Merkle_Error.Invalid_Proof)
}

@(test)
test_merkle_full_and_two_leaf_proofs_reconstruct_root :: proc(t: ^testing.T) {
	leaves: [8][32]u8
	for i in 0 ..< len(leaves) {
		payload := [?]u8{u8(i),u8(i>>1),u8(i+17)}
		leaves[i], _ = blake3_hash_32(payload[:])
	}
	requested := [?]bool{false,true,false,false,true,false,false,false}
	proof: [32]Merkle_Sibling
	root, proof_count, build_err := merkle_build_multiproof(leaves[:],requested[:],proof[:])
	testing.expect_value(t,build_err,Merkle_Error.None)
	testing.expect_value(t,proof_count,4)
	indices := [?]u16{1,4}
	hashes := [?][32]u8{leaves[1],leaves[4]}
	verify_err := merkle_verify_multiproof(8,indices[:],hashes[:],proof[:proof_count],root)
	testing.expect_value(t,verify_err,Merkle_Error.None)
}

@(test)
test_physical_warm_kernels_allocate_nothing :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track,context.allocator)
	old_context := context
	context.allocator = mem.tracking_allocator(&track)
	input := [?]Byte_Range{{0,8},{10,18},{40,48}}
	coalesced: [MAX_COALESCE_RANGES]Byte_Range
	entries: [16]Product_Entry
	for i in 0 ..< len(entries) { entries[i] = {entity_id=u64(i+1),structural_bin=u8(i/4),semantic_bin=u8(i%4)} }
	tiled: [16]Product_Entry
	requested := [?]bool{false,true,false,true,false,false,false,false}
	active: [8]bool
	next: [8]bool
	short_data := [?]u8{1,2,3,4,5,6,7,8}
	before := track.total_allocation_count
	for _ in 0 ..< 1_000 {
		if coalesce_ranges(input[:],8,coalesced[:]).err != .None { break }
		if product_tile_directory(entries[:],tiled[:],4,4,2,2).err != .None { break }
		if merkle_multiproof_count(requested[:],active[:],next[:]).err != .None { break }
		_, hash_err := blake3_hash_32(short_data[:])
		if hash_err != .None { break }
	}
	after := track.total_allocation_count
	context = old_context
	testing.expect_value(t,after-before,i64(0))
	testing.expect_value(t,len(track.bad_free_array),0)
	testing.expect_value(t,len(track.allocation_map),0)
	mem.tracking_allocator_destroy(&track)
}
