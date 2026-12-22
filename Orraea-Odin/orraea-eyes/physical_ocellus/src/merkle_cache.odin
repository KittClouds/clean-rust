package physical_ocellus

// ============================================================================
// Blade 4 · [Multiscale Merkle Spine]
// - 256-leaf (h=8) domain-separated BLAKE3 Merkle tree (0x00 leaf / 0x01 internal)
// - Exact multiproof occupancy: p = 2 + sum_{l=1}^{h-1} a_l - k
//   and internal rehashes: h_int = 1 + sum_{l=1}^{h-1} a_l
// - Zero-alloc u64-indexed compact wire serializer & strict fail-closed parser
// - Verified 64-slot LRU Chunk Cache (gen_id, page_id, page_digest) +
//   cache_slots == 0 Cold Audit Mode forcing full leaf-to-root verify every read
// ============================================================================

mask256_get :: proc "contextless" (mask: [4]u64, idx: int) -> bool {
	return ((mask[idx >> 6] >> u64(idx & 63)) & 1) != 0
}

mask256_set :: proc "contextless" (mask: ^[4]u64, idx: int) {
	mask[idx >> 6] |= u64(1) << u64(idx & 63)
}

digest_equal :: proc "contextless" (a, b: [DIGEST_LEN]u8) -> bool {
	diff := u8(0)
	for i := 0; i < DIGEST_LEN; i += 1 {
		diff |= a[i] ~ b[i]
	}
	return diff == 0
}

merkle_build_256 :: proc "contextless" (tree: ^Merkle_Tree_256, leaf_payloads: [][64]u8, gen_id: u32) -> bool {
	if len(leaf_payloads) != MERKLE_LEAVES {
		return false
	}
	tree.gen_id = gen_id
	for i := 0; i < MERKLE_LEAVES; i += 1 {
		h, ok := blake3_leaf_hash(leaf_payloads[i][:])
		if !ok {
			return false
		}
		tree.nodes[MERKLE_LEAVES + i] = h
	}
	for i := MERKLE_LEAVES - 1; i >= 1; i -= 1 {
		tree.nodes[i] = blake3_node_hash(tree.nodes[2 * i], tree.nodes[2 * i + 1])
	}
	return true
}

merkle_root :: proc "contextless" (tree: ^Merkle_Tree_256) -> [DIGEST_LEN]u8 {
	return tree.nodes[1]
}

// Builds a canonical multiproof for any nonempty leaf mask (1 <= k <= 256).
// Siblings are emitted bottom-up, left-to-right at each level.
// Also returns exact sum_a_l = sum_{l=1}^{h-1} a_l for occupancy identity check.
merkle_build_multiproof :: proc "contextless" (
	tree: ^Merkle_Tree_256,
	mask: [4]u64,
) -> (proof: Merkle_Multiproof, sum_a_l: int, ok: bool) {
	k := 0
	active: [2 * MERKLE_LEAVES]bool
	for i := 0; i < MERKLE_LEAVES; i += 1 {
		if mask256_get(mask, i) {
			active[MERKLE_LEAVES + i] = true
			k += 1
		}
	}
	if k == 0 {
		return {}, 0, false
	}
	proof.mask = mask
	proof.leaf_count = u16(k)

	sib_idx := 0
	rehashes := 0
	// Levels l = 0 (size 256, start 256) up to l = h-1 (size 2, start 2).
	level_start := MERKLE_LEAVES
	level_size := MERKLE_LEAVES
	for level := 0; level < MERKLE_HEIGHT; level += 1 {
		next_start := level_start >> 1
		next_size := level_size >> 1
		for j := 0; j < next_size; j += 1 {
			p := next_start + j
			lc := 2 * p
			rc := 2 * p + 1
			la := active[lc]
			ra := active[rc]
			if la || ra {
				active[p] = true
				rehashes += 1
				if la && !ra {
					proof.siblings[sib_idx] = tree.nodes[rc]
					sib_idx += 1
				} else if !la && ra {
					proof.siblings[sib_idx] = tree.nodes[lc]
					sib_idx += 1
				}
			}
		}
		level_start = next_start
		level_size = next_size
	}
	for p := 2; p < MERKLE_LEAVES; p += 1 {
		if active[p] {
			sum_a_l += 1
		}
	}
	proof.sib_count = u16(sib_idx)
	proof.internal_hash = u16(rehashes)
	return proof, sum_a_l, true
}

// Reconstructs root strictly from leaf payloads + multiproof; refuses any malformed/extra/truncated proof.
merkle_verify_multiproof :: proc "contextless" (
	expected_root: [DIGEST_LEN]u8,
	proof:         ^Merkle_Multiproof,
	leaf_payloads: [][64]u8,
) -> (valid: bool, rehash_count: int) {
	if len(leaf_payloads) != MERKLE_LEAVES {
		return false, 0
	}
	k := 0
	active: [2 * MERKLE_LEAVES]bool
	work: [2 * MERKLE_LEAVES][DIGEST_LEN]u8
	for i := 0; i < MERKLE_LEAVES; i += 1 {
		if mask256_get(proof.mask, i) {
			h, ok := blake3_leaf_hash(leaf_payloads[i][:])
			if !ok {
				return false, 0
			}
			active[MERKLE_LEAVES + i] = true
			work[MERKLE_LEAVES + i] = h
			k += 1
		}
	}
	if k == 0 || k != int(proof.leaf_count) {
		return false, 0
	}
	sib_pos := 0
	level_start := MERKLE_LEAVES
	level_size := MERKLE_LEAVES
	for level := 0; level < MERKLE_HEIGHT; level += 1 {
		next_start := level_start >> 1
		next_size := level_size >> 1
		for j := 0; j < next_size; j += 1 {
			p := next_start + j
			lc := 2 * p
			rc := 2 * p + 1
			la := active[lc]
			ra := active[rc]
			if la || ra {
				active[p] = true
				rehash_count += 1
				lh := work[lc]
				rh := work[rc]
				if la && !ra {
					if sib_pos >= int(proof.sib_count) {
						return false, rehash_count
					}
					rh = proof.siblings[sib_pos]
					sib_pos += 1
				} else if !la && ra {
					if sib_pos >= int(proof.sib_count) {
						return false, rehash_count
					}
					lh = proof.siblings[sib_pos]
					sib_pos += 1
				}
				work[p] = blake3_node_hash(lh, rh)
			}
		}
		level_start = next_start
		level_size = next_size
	}
	// Reject extra trailing siblings!
	if sib_pos != int(proof.sib_count) {
		return false, rehash_count
	}
	return digest_equal(work[1], expected_root), rehash_count
}

// Compact zero-alloc u64-indexed wire serializer (Hillclimb Expansion).
multiproof_serialize :: proc "contextless" (proof: ^Merkle_Multiproof, dst: []u8) -> (written: int, ok: bool) {
	sc := int(proof.sib_count)
	need := MULTIPROOF_WIRE_HDR + sc * DIGEST_LEN
	if sc > MERKLE_LEAVES || len(dst) < need {
		return 0, false
	}
	m := MULTIPROOF_WIRE_MAGIC
	dst[0] = u8(m); dst[1] = u8(m >> 8); dst[2] = u8(m >> 16); dst[3] = u8(m >> 24)
	dst[4] = u8(proof.leaf_count); dst[5] = u8(proof.leaf_count >> 8)
	dst[6] = u8(proof.sib_count); dst[7] = u8(proof.sib_count >> 8)
	for w := 0; w < 4; w += 1 {
		v := proof.mask[w]
		for b := 0; b < 8; b += 1 {
			dst[8 + w * 8 + b] = u8(v >> u64(b * 8))
		}
	}
	for s := 0; s < sc; s += 1 {
		off := MULTIPROOF_WIRE_HDR + s * DIGEST_LEN
		for b := 0; b < DIGEST_LEN; b += 1 {
			dst[off + b] = proof.siblings[s][b]
		}
	}
	return need, true
}

multiproof_deserialize :: proc "contextless" (src: []u8) -> (proof: Merkle_Multiproof, ok: bool) {
	if len(src) < MULTIPROOF_WIRE_HDR {
		return {}, false
	}
	m := u32(src[0]) | (u32(src[1]) << 8) | (u32(src[2]) << 16) | (u32(src[3]) << 24)
	if m != MULTIPROOF_WIRE_MAGIC {
		return {}, false
	}
	lc := u16(src[4]) | (u16(src[5]) << 8)
	sc := u16(src[6]) | (u16(src[7]) << 8)
	if lc == 0 || lc > MERKLE_LEAVES || sc > MERKLE_LEAVES {
		return {}, false
	}
	need := MULTIPROOF_WIRE_HDR + int(sc) * DIGEST_LEN
	// Strict exact-length check rejects both truncated and extra-sibling wire frames!
	if len(src) != need {
		return {}, false
	}
	proof.leaf_count = lc
	proof.sib_count = sc
	cnt := 0
	for w := 0; w < 4; w += 1 {
		v := u64(0)
		for b := 0; b < 8; b += 1 {
			v |= u64(src[8 + w * 8 + b]) << u64(b * 8)
		}
		proof.mask[w] = v
		tmp := v
		for tmp != 0 {
			tmp &= tmp - 1
			cnt += 1
		}
	}
	if cnt != int(lc) {
		return {}, false
	}
	for s := 0; s < int(sc); s += 1 {
		off := MULTIPROOF_WIRE_HDR + s * DIGEST_LEN
		for b := 0; b < DIGEST_LEN; b += 1 {
			proof.siblings[s][b] = src[off + b]
		}
	}
	return proof, true
}

// ============================================================================
// Verified Read-Only LRU Chunk Cache (0-slot == Cold Audit Mode!)
// ============================================================================

cache_init :: proc "contextless" (c: ^Verified_Chunk_Cache, capacity: u32) {
	c^ = Verified_Chunk_Cache{
		capacity = min(capacity, u32(CACHE_SLOTS)),
	}
}

cache_read_verified :: proc "contextless" (
	c:             ^Verified_Chunk_Cache,
	tree:          ^Merkle_Tree_256,
	leaf_payloads: [][64]u8,
	page_id:       u32,
	expected_root: [DIGEST_LEN]u8,
) -> (valid: bool, cache_hit: bool) {
	if int(page_id) >= MERKLE_LEAVES {
		return false, false
	}
	c.clock += 1
	// Fast lookup ONLY if capacity > 0 (cache_slots == 0 forces full re-hash Cold Audit Mode!).
	cap_n := int(c.capacity)
	if cap_n > 0 {
		// Compare against exact (gen_id, page_id, leaf_digest) in LRU slots.
		// Note: checking stored leaf digest vs tree.nodes[256+page_id] ensures generation bumps
		// and silent tampering cannot reuse stale cache entries!
		target_dig := tree.nodes[MERKLE_LEAVES + int(page_id)]
		for i := 0; i < cap_n; i += 1 {
			sl := &c.slots[i]
			if sl.valid && sl.gen_id == tree.gen_id && sl.page_id == page_id && digest_equal(sl.digest, target_dig) {
				// Root must still match cached tree generation (extra safeguard against root spoof).
				if digest_equal(tree.nodes[1], expected_root) {
					sl.last_use = c.clock
					c.hits += 1
					return true, true
				}
			}
		}
	}
	c.misses += 1
	mask: [4]u64
	mask256_set(&mask, int(page_id))
	proof, _, ok_b := merkle_build_multiproof(tree, mask)
	if !ok_b {
		return false, false
	}
	ok_v, rh := merkle_verify_multiproof(expected_root, &proof, leaf_payloads)
	c.rehashes += u64(rh)
	if !ok_v {
		return false, false
	}
	if cap_n > 0 {
		// Insert into empty or LRU slot.
		victim := 0
		oldest := c.slots[0].last_use
		for i := 0; i < cap_n; i += 1 {
			if !c.slots[i].valid {
				victim = i
				break
			}
			if c.slots[i].last_use < oldest {
				oldest = c.slots[i].last_use
				victim = i
			}
		}
		c.slots[victim] = Cache_Slot{
			digest   = tree.nodes[MERKLE_LEAVES + int(page_id)],
			gen_id   = tree.gen_id,
			page_id  = page_id,
			last_use = c.clock,
			valid    = true,
		}
	}
	return true, false
}
