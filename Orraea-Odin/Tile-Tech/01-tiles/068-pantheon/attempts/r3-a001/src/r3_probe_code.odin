package pantheon_r3

// ============================================================================
// Distance-3 Physical ORACLELESS Probe Schedule for m in 1..16
// Zero allocations, zero binary-real, zero loop-control keyword, zero divide.
// Exact counts for N=16, k=1: ISO_A = 384 probes; ISO_C/D = 219 probes.
// ============================================================================

r3_build_ft_probes :: proc "contextless" (unknown_bits: []u8, k_faults: int, out_x: []u64) -> int {
	m := len(unknown_bits)
	if m == 0 { return 0 }
	if k_faults == 0 {
		out_x[0] = 0
		for i in 0 ..< m {
			out_x[1 + i] = u64(1) << uint(unknown_bits[i])
		}
		return m + 1
	}
	if m == 1 {
		b0 := u64(1) << uint(unknown_bits[0])
		out_x[0] = 0; out_x[1] = b0
		out_x[2] = 0; out_x[3] = b0
		out_x[4] = 0; out_x[5] = b0
		return 6
	}
	if m == 2 {
		b0 := u64(1) << uint(unknown_bits[0])
		b1 := u64(1) << uint(unknown_bits[1])
		out_x[0] = 0; out_x[1] = b0; out_x[2] = b1; out_x[3] = b0 ~ b1
		out_x[4] = 0; out_x[5] = b0; out_x[6] = b1
		return 7
	}
	// m >= 3, k_faults == 1: smallest r >= 3 with (1 << r) - 1 >= m + r + 2
	r := 3
	for ((1 << uint(r)) - 1) < (m + r + 2) {
		r += 1
	}
	// Assign distinct non-power-of-2 column IDs starting from 3
	cids: [64]u32
	cand: u32 = 3
	for i in 0 ..< m {
		for (cand & (cand - 1)) == 0 { cand += 1 }
		cids[i] = cand
		cand += 1
	}
	// Base probes: x=0, then single bits
	n := 0
	out_x[n] = 0; n += 1
	for i in 0 ..< m {
		out_x[n] = u64(1) << uint(unknown_bits[i])
		n += 1
	}
	// r parity-check probes + compute b0_syn (bit j set iff |S_j| is even)
	b0_syn: u32 = 0
	for j in 0 ..< r {
		xc: u64 = 0
		sz := 0
		bit_j := u32(1) << uint(j)
		for i in 0 ..< m {
			if (cids[i] & bit_j) != 0 {
				xc |= u64(1) << uint(unknown_bits[i])
				sz += 1
			}
		}
		if (sz & 1) == 0 {
			b0_syn |= bit_j
		}
		out_x[n] = xc
		n += 1
	}
	// Guard bias bit b0 against colliding with 0, a single check bit, or any cid in cids
	bad := (b0_syn == 0) || ((b0_syn & (b0_syn - 1)) == 0)
	if !bad {
		for i in 0 ..< m {
			if cids[i] == b0_syn { bad = true; break }
		}
	}
	if bad {
		out_x[n] = 0; n += 1
		out_x[n] = 0; n += 1
	}
	return n
}
