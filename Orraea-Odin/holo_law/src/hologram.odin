// The memory of relations. A relation src -> dst with number m is written as the vector node[src] ^ turned node[dst] ^
// morph[m]; a bank is the bitwise majority of the vectors that fall into it. Asking takes the key off again and looks
// for the one stored relation that stands out clearly enough.
package holo_law

Edge :: struct {
	src, dst, morph: u8,
}

Hologram :: struct {
	banks:   [MAX_BANKS]Holo_Vec_Max,
	n_banks: int,
	n_words: int,
	dot_min: int, // about 4.5 standard deviations of a chance agreement
	margin:  int, // how far the best has to be ahead of the second
}

Snap :: struct {
	ok:     bool,
	index:  int,
	dot:    int,
	margin: int,
}

hologram_shape :: proc "contextless" (dim_bits, n_banks: int) -> (h: Hologram, ok: bool) {
	switch dim_bits {
	case 512:
		h.n_words, h.dot_min, h.margin = 8, 108, 36
	case 1024:
		h.n_words, h.dot_min, h.margin = 16, 152, 52
	case 2048:
		h.n_words, h.dot_min, h.margin = 32, 204, 72
	case:
		return {}, false
	}
	switch n_banks {
	case 4, 8, 16, 32:
		h.n_banks = n_banks
		return h, true
	}
	return {}, false
}

hv_from_seed :: proc "contextless" (seed: u64, n_words: int) -> (v: Holo_Vec_Max) {
	s := seed
	for &w in v[:n_words] {
		s = mix64(s)
		w = s
	}
	return
}

hv_bind :: proc "contextless" (a, b: ^Holo_Vec_Max, n_words: int) -> (v: Holo_Vec_Max) {
	#no_bounds_check for i in 0 ..< n_words {v[i] = a[i] ~ b[i]}
	return
}

hv_rot_words :: proc "contextless" (a: ^Holo_Vec_Max, shift, n_words: int) -> (v: Holo_Vec_Max) {
	for i in 0 ..< n_words {v[i] = a[(i - shift) & (n_words - 1)]}
	return
}

// Agreeing bits minus differing bits.
hv_dot :: proc "contextless" (a, b: ^Holo_Vec_Max, n_words: int) -> int {
	diff := 0
	for i in 0 ..< n_words {diff += ones(a[i] ~ b[i])}
	return (n_words << 6) - (diff << 1)
}

// Bitwise majority. An even split takes the bit of the tie vector.
hv_bundle_binarize :: proc "contextless" (vecs: []Holo_Vec_Max, n_words: int, tie_seed: u64) -> (v: Holo_Vec_Max) {
	tie := hv_from_seed(tie_seed, n_words)
	for w in 0 ..< n_words {
		for b in 0 ..< 64 {
			set := 0
			for &one in vecs {set += int(one[w] >> uint(b) & 1)}
			on := set << 1 > len(vecs) || set << 1 == len(vecs) && tie[w] >> uint(b) & 1 == 1
			v[w] |= u64(on) << uint(b)
		}
	}
	return
}

bank_index :: #force_inline proc "contextless" (src, dst, n_banks: int) -> int {return (dst * 3 + src) & (n_banks - 1)}

edge_key :: proc "contextless" (nodes: []Holo_Vec_Max, src, dst, n_words: int) -> Holo_Vec_Max {
	turned := hv_rot_words(&nodes[dst], 1, n_words)
	return hv_bind(&nodes[src], &turned, n_words)
}

encode_banked_hologram :: proc(h: ^Hologram, edges: []Edge, nodes, morphs: []Holo_Vec_Max) -> bool {
	if len(edges) > MAX_EDGES {return false}
	for e in edges {
		if int(e.src) >= len(nodes) || int(e.dst) >= len(nodes) || int(e.morph) >= len(morphs) {return false}
	}
	inside: [MAX_EDGES]Holo_Vec_Max
	for b in 0 ..< h.n_banks {
		n := 0
		for e in edges {
			if bank_index(int(e.src), int(e.dst), h.n_banks) != b {continue}
			key := edge_key(nodes, int(e.src), int(e.dst), h.n_words)
			inside[n] = hv_bind(&key, &morphs[e.morph], h.n_words)
			n += 1
		}
		h.banks[b] = hv_bundle_binarize(inside[:n], h.n_words, 0x484F_4C33_0001 + u64(b)) if n > 0 else hv_from_seed(0x484F_4C33_9000 + u64(b), h.n_words)
	}
	return true
}

recall_edge_exact_snap :: proc(h: ^Hologram, src, dst: int, nodes, morphs: []Holo_Vec_Max) -> Snap {
	key := edge_key(nodes, src, dst, h.n_words)
	probe := hv_bind(&h.banks[bank_index(src, dst, h.n_banks)], &key, h.n_words)
	NONE :: -100000
	best, second, index := NONE, NONE, -1
	for &m, i in morphs {
		d := hv_dot(&probe, &m, h.n_words)
		if d > best {
			second, best, index = best, d, i
		} else if d > second {
			second = d
		}
	}
	s := Snap{index = -1, dot = best, margin = best - second}
	if best >= h.dot_min && s.margin >= h.margin {s.ok, s.index = true, index}
	return s
}

snap_receipt :: proc "contextless" (l: ^Ledger, h: ^Hologram, s: Snap, n_morphs: int) -> Holo_Law_Receipt_64 {
	st := Status.OK if s.ok else Status.ORPHAN_UNRECOVERABLE
	return seal(l, {organ = .HOLO_SNAP, status_u8 = st, belnap_u8 = belnap_of(st), result_u64 = u64(s.index), metric_a_i64 = i64(s.dot), metric_b_i64 = i64(s.margin), ops_u32 = u32(n_morphs * h.n_words)})
}
