package physical_eye

MAX_MERKLE_LEAVES :: 4_096
MAX_MERKLE_LEVELS :: 12
MAX_MERKLE_PROOF_NODES :: MAX_MERKLE_LEAVES*MAX_MERKLE_LEVELS

Merkle_Error :: enum u8 {
	None,
	Bad_Count,
	Bad_Scratch,
	No_Requested_Leaf,
	Hash_Failed,
	Proof_Too_Small,
	Bad_Selection,
	Invalid_Proof,
}

Merkle_Sibling :: struct {
	level: u8,
	index: u16,
	hash:  [32]u8,
}

Merkle_Proof_Count :: struct {
	err:           Merkle_Error,
	leaf_count:    int,
	padded_count:  int,
	sibling_hashes: int,
	rehash_nodes:  int,
	levels:        int,
}

// Counts the unique sibling digests needed by a multi-leaf proof. The caller
// owns two bool workspaces so construction is allocation-free.
merkle_multiproof_count :: proc "contextless" (requested: []bool, active: []bool, next: []bool) -> Merkle_Proof_Count {
	result: Merkle_Proof_Count
	if len(requested) == 0 || len(requested) > MAX_MERKLE_LEAVES { result.err = .Bad_Count; return result }
	padded := 1
	for padded < len(requested) { padded *= 2 }
	if len(active) < padded || len(next) < padded { result.err = .Bad_Scratch; return result }
	result.leaf_count = len(requested)
	result.padded_count = padded
	any := false
	for i in 0 ..< padded {
		active[i] = i < len(requested) && requested[i]
		next[i] = false
		if active[i] { any = true }
	}
	if !any { result.err = .No_Requested_Leaf; return result }
	width := padded
	valid_width := len(requested)
	for width > 1 {
		result.levels += 1
		for node in 0 ..< width {
			if active[node] {
				sibling := node ~ 1
				if sibling < valid_width && !active[sibling] { result.sibling_hashes += 1 }
				next[node/2] = true
			}
		}
		for node in 0 ..< width/2 {
			if next[node] { result.rehash_nodes += 1 }
			active[node] = next[node]
			next[node] = false
		}
		width /= 2
		valid_width = (valid_width+1)/2
	}
	return result
}

merkle_parent_hash :: proc "contextless" (left,right: [32]u8) -> ([32]u8, Merkle_Error) {
	block: [64]u8
	for i in 0 ..< 32 { block[i] = left[i]; block[i+32] = right[i] }
	hash, err := blake3_hash_32(block[:])
	if err != .None { return {}, .Hash_Failed }
	return hash, .None
}

merkle_padding_leaf :: proc "contextless" (index,leaf_count: int) -> ([32]u8, Merkle_Error) {
	padding := [9]u8{'P','A','D',u8(index),u8(index>>8),u8(leaf_count),u8(leaf_count>>8),0,1}
	hash, err := blake3_hash_32(padding[:])
	if err != .None { return {}, .Hash_Failed }
	return hash,.None
}

merkle_padding_subtree :: proc "contextless" (node_index,level,leaf_count: int) -> ([32]u8, Merkle_Error) {
	if level < 0 || level >= MAX_MERKLE_LEVELS { return {}, .Bad_Count }
	if level == 0 { return merkle_padding_leaf(node_index,leaf_count) }
	left, left_err := merkle_padding_subtree(node_index*2,level-1,leaf_count)
	if left_err != .None { return {}, left_err }
	right, right_err := merkle_padding_subtree(node_index*2+1,level-1,leaf_count)
	if right_err != .None { return {}, right_err }
	return merkle_parent_hash(left,right)
}

merkle_build_multiproof :: proc "contextless" (
	leaves: [][32]u8,
	requested: []bool,
	proof: []Merkle_Sibling,
) -> (root: [32]u8, proof_count: int, err: Merkle_Error) {
	if len(leaves) == 0 || len(leaves) > MAX_MERKLE_LEAVES || len(requested) != len(leaves) {
		return {},0,.Bad_Count
	}
	width := 1
	for width < len(leaves) { width *= 2 }
	hashes: [MAX_MERKLE_LEAVES][32]u8
	active: [MAX_MERKLE_LEAVES]bool
	valid_width := len(leaves)
	for i in 0 ..< width {
		if i < len(leaves) {
			hashes[i] = leaves[i]
			active[i] = requested[i]
		} else {
			hashes[i], _ = merkle_padding_leaf(i,len(leaves))
		}
	}
	any := false
	for selected in requested { any = any || selected }
	if !any { return {},0,.No_Requested_Leaf }
	level := 0
	for width > 1 {
		for node in 0 ..< width {
			if !active[node] { continue }
			sibling := node ~ 1
			if sibling < valid_width && !active[sibling] {
				if proof_count >= len(proof) { return {},proof_count,.Proof_Too_Small }
				proof[proof_count] = Merkle_Sibling{level=u8(level),index=u16(sibling),hash=hashes[sibling]}
				proof_count += 1
			}
		}
		for parent in 0 ..< width/2 {
			left := hashes[parent*2]
			right := hashes[parent*2+1]
			parent_hash, hash_err := merkle_parent_hash(left,right)
			if hash_err != .None { return {},proof_count,hash_err }
			was_active := active[parent*2] || active[parent*2+1]
			hashes[parent] = parent_hash
			active[parent] = was_active
		}
		width /= 2
		valid_width = (valid_width+1)/2
		level += 1
	}
	return hashes[0],proof_count,.None
}

merkle_find_sibling :: proc "contextless" (proof: []Merkle_Sibling,level,index: int) -> int {
	lo,hi := 0,len(proof)
	for lo < hi {
		mid := lo+(hi-lo)/2
		item := proof[mid]
		if int(item.level) < level || (int(item.level) == level && int(item.index) < index) {
			lo = mid+1
		} else {
			hi = mid
		}
	}
	if lo < len(proof) && int(proof[lo].level) == level && int(proof[lo].index) == index { return lo }
	return -1
}

merkle_verify_multiproof :: proc "contextless" (
	leaf_count: int,
	selected_indices: []u16,
	selected_hashes: [][32]u8,
	proof: []Merkle_Sibling,
	expected_root: [32]u8,
) -> Merkle_Error {
	if leaf_count <= 0 || leaf_count > MAX_MERKLE_LEAVES || len(selected_indices) == 0 || len(selected_indices) != len(selected_hashes) {
		return .Bad_Selection
	}
	requested: [MAX_MERKLE_LEAVES]bool
	for position in 0 ..< len(selected_indices) {
		index := selected_indices[position]
		if int(index) >= leaf_count || (position > 0 && index <= selected_indices[position-1]) { return .Bad_Selection }
		requested[index] = true
	}
	count: [MAX_MERKLE_LEAVES]bool
	next_count: [MAX_MERKLE_LEAVES]bool
	proof_count := merkle_multiproof_count(requested[:leaf_count],count[:],next_count[:])
	if proof_count.err != .None || proof_count.sibling_hashes != len(proof) { return .Invalid_Proof }
	for i in 0 ..< len(proof) {
		item := proof[i]
		if int(item.level) >= proof_count.levels || int(item.index) >= (proof_count.padded_count >> u32(item.level)) { return .Invalid_Proof }
		if i > 0 {
			prev := proof[i-1]
			if item.level < prev.level || (item.level == prev.level && item.index <= prev.index) { return .Invalid_Proof }
		}
	}
	width := 1
	for width < leaf_count { width *= 2 }
	hashes: [MAX_MERKLE_LEAVES][32]u8
	active: [MAX_MERKLE_LEAVES]bool
	next_hashes: [MAX_MERKLE_LEAVES][32]u8
	next_active: [MAX_MERKLE_LEAVES]bool
	for i in 0 ..< len(selected_indices) {
		index := selected_indices[i]
		hashes[index] = selected_hashes[i]
		active[index] = true
	}
	valid_width := leaf_count
	for level in 0 ..< proof_count.levels {
		for parent in 0 ..< width/2 {
			left_index := parent*2
			right_index := left_index+1
			if !active[left_index] && !active[right_index] { continue }
			left_hash := hashes[left_index]
		right_hash := hashes[right_index]
			if !active[left_index] {
				if left_index >= valid_width {
					left_hash, _ = merkle_padding_subtree(left_index,level,leaf_count)
				} else {
					proof_index := merkle_find_sibling(proof,level,left_index)
					if proof_index < 0 { return .Invalid_Proof }
					left_hash = proof[proof_index].hash
				}
			}
			if !active[right_index] {
				if right_index >= valid_width {
					right_hash, _ = merkle_padding_subtree(right_index,level,leaf_count)
				} else {
					proof_index := merkle_find_sibling(proof,level,right_index)
					if proof_index < 0 { return .Invalid_Proof }
					right_hash = proof[proof_index].hash
				}
			}
			parent_hash, hash_err := merkle_parent_hash(left_hash,right_hash)
			if hash_err != .None { return .Hash_Failed }
			next_hashes[parent] = parent_hash
			next_active[parent] = true
		}
		width /= 2
		valid_width = (valid_width+1)/2
		for i in 0 ..< width {
			hashes[i] = next_hashes[i]
			active[i] = next_active[i]
			next_active[i] = false
		}
	}
	if !active[0] || hashes[0] != expected_root { return .Invalid_Proof }
	return .None
}

merkle_root_from_leaves :: proc "contextless" (leaves: [][32]u8) -> ([32]u8, Merkle_Error) {
	if len(leaves) == 0 || len(leaves) > MAX_MERKLE_LEAVES { return {}, .Bad_Count }
	width := 1
	for width < len(leaves) { width *= 2 }
	level: [MAX_MERKLE_LEAVES][32]u8
	for i in 0 ..< width {
		if i < len(leaves) {
			level[i] = leaves[i]
		} else {
			// Padding is a separately domain-tagged BLAKE3 leaf.
			padding := [9]u8{'P','A','D',u8(i),u8(i>>8),u8(len(leaves)),u8(len(leaves)>>8),0,1}
			level[i], _ = blake3_hash_32(padding[:])
		}
	}
	for width > 1 {
		for i in 0 ..< width/2 {
			parent, err := merkle_parent_hash(level[i*2],level[i*2+1])
			if err != .None { return {}, err }
			level[i] = parent
		}
		width /= 2
	}
	return level[0], .None
}
