package tb

import "core:math/bits"

// 13 protofilaments of 64 dimers. Bit z of word p is the dimer at height z on protofilament p; heights wrap at 64.
// The tube is a three-start helix: walking right across the seam from protofilament 12 to 0 raises z by 3.

Lattice :: [N_PROTO]u64

SEAM_SHIFT :: 3

@(rodata)
NEXT_P := [N_PROTO]u8{1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 0}
@(rodata)
PREV_P := [N_PROTO]u8{12, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11}

EVEN :: u64(0x5555_5555_5555_5555)
ODD  :: u64(0xAAAA_AAAA_AAAA_AAAA)

rotr64 :: #force_inline proc "contextless" (w: u64, n: int) -> u64 {
	return bits.rotate_left64(w, -n)
}

// Carries the pattern w one protofilament to the right. p must be below 13.
helical_step_right :: proc "contextless" (p: int, w: u64, seam := SEAM_SHIFT) -> (int, u64) {
	return int(NEXT_P[p]), bits.rotate_left64(w, seam) if p == N_PROTO - 1 else w
}

helical_step_left :: proc "contextless" (p: int, w: u64, seam := SEAM_SHIFT) -> (int, u64) {
	return int(PREV_P[p]), rotr64(w, seam) if p == 0 else w
}

// Half a tick. Cell (p, z) belongs to group (p + z) & 1, and all four neighbours of a cell belong to the other group.
// The seam keeps this rule: from 12 to 0 the parity of p stays, but the odd shift of 3 changes that of z. So a half-step
// reads no cell that it writes, and doing it twice undoes it.
helical_feistel_ca_substep :: proc "contextless" (l: ^Lattice, phase: int) {
	for p in 0..<N_PROTO {
		_, lt := helical_step_right(int(PREV_P[p]), l[PREV_P[p]])
		_, rt := helical_step_left(int(NEXT_P[p]), l[NEXT_P[p]])
		w := l[p]
		up := rotr64(w, 1)
		dn := bits.rotate_left64(w, 1)
		dst_mask := EVEN if (p + phase) & 1 == 0 else ODD
		l[p] = w ~ (((up & lt) ~ (dn | rt) ~ (up ~ rt)) & dst_mask)
	}
}

ca_run :: proc "contextless" (l: ^Lattice, ticks: int) {
	for _ in 0..<ticks {
		helical_feistel_ca_substep(l, 0)
		helical_feistel_ca_substep(l, 1)
	}
}

ca_unrun :: proc "contextless" (l: ^Lattice, ticks: int) {
	for _ in 0..<ticks {
		helical_feistel_ca_substep(l, 1)
		helical_feistel_ca_substep(l, 0)
	}
}

lattice_distance :: proc "contextless" (a, b: ^Lattice) -> int {
	n := 0
	for p in 0..<N_PROTO {
		n += int(bits.count_ones(a[p] ~ b[p]))
	}
	return n
}

// How many dimers differ after `ticks` when one dimer was flipped at the start.
defect_spread :: proc "contextless" (start: ^Lattice, p, z, ticks: int) -> int {
	a, b := start^, start^
	b[p] ~= 1 << uint(z)
	ca_run(&a, ticks)
	ca_run(&b, ticks)
	return lattice_distance(&a, &b)
}
