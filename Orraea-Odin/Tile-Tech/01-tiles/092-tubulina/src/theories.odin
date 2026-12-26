package tb

// Whole-number models of five published ideas about microtubules. They show what the formulas say, not what cells do.

// ---- CaMKII: six feet on the six neighbours of a dimer ----

HEX_CENTRES :: [4]int{1, 4, 7, 10} // four rings side by side; protofilament 12 stays free

@(private, rodata)
HEX_FOOT := [6][2]int{{0, 1}, {1, 0}, {1, -1}, {0, -1}, {-1, 0}, {-1, 1}}

// Cell under foot k of the ring centred on (pc, zc). With helical set, a foot across the seam moves along the helix.
hex_site :: proc "contextless" (pc, zc, k: int, helical := true) -> (p, z: int) {
	p, z = pc + HEX_FOOT[k][0], zc + HEX_FOOT[k][1]
	if p >= N_PROTO {
		p -= N_PROTO
		z += SEAM_SHIFT if helical else 0
	} else if p < 0 {
		p += N_PROTO
		z -= SEAM_SHIFT if helical else 0
	}
	return p, z & 63
}

hex_write :: proc "contextless" (l: ^Lattice, pc, zc: int, value: u8) {
	for k in 0..<6 {
		p, z := hex_site(pc, zc, k)
		l[p] = l[p] &~ (1 << uint(z)) | u64(value >> uint(k) & 1) << uint(z)
	}
}

hex_read :: proc "contextless" (l: ^Lattice, pc, zc: int, helical := true) -> (value: u8) {
	for k in 0..<6 {
		p, z := hex_site(pc, zc, k, helical)
		value |= u8(l[p] >> uint(z) & 1) << uint(k)
	}
	return value
}

majority3_u6 :: #force_inline proc "contextless" (a, b, c: u8) -> u8 {
	return ((a & b) | (a & c) | (b & c)) & 63
}

// Every set foot loses its phosphate with a chance of 15 percent; empty feet stay empty.
dephosphorylate_15 :: proc "contextless" (l: ^Lattice, pc, zc: int, rng: ^u64) {
	for k in 0..<6 {
		rng^ += 0x9e37_79b9_7f4a_7c15
		draw := (mix(rng^, 0) >> 32) * 100 >> 32 // 0 to 99
		p, z := hex_site(pc, zc, k)
		if draw < 15 { l[p] &~= 1 << uint(z) }
	}
}

// Writes one value to three rings, lets all of them decay, and reads the first ring alone and the vote of the three.
camkii_trial :: proc "contextless" (value: u8, rng: ^u64) -> (raw, voted: u8) {
	l: Lattice
	copy: [3]u8
	for pc, i in ([3]int{1, 4, 7}) {
		hex_write(&l, pc, 32, value)
		dephosphorylate_15(&l, pc, 32, rng)
		copy[i] = hex_read(&l, pc, 32)
	}
	return copy[0], majority3_u6(copy[0], copy[1], copy[2])
}

// ---- Kink: the border between switched (1) and unswitched (0) dimers on one protofilament ----

// Switched dimers switch their neighbours, so every border moves one dimer per tick.
kink_step :: #force_inline proc "contextless" (w: u64) -> u64 {
	return w | w << 1 | w >> 1
}

// Bit z is set when dimers z and z + 1 differ.
kink_walls :: #force_inline proc "contextless" (w: u64) -> u64 {
	return (w ~ w >> 1) & (1 << 63 - 1)
}

// ---- Froehlich: eight modes that are pumped, pass energy to the lowest one, and lose it ----

frohlich_run :: proc "contextless" (pump: i64, ticks: int) -> (e: [8]i64) {
	e = 16
	for _ in 0..<ticks {
		e += pump
		for k in 1..<8 {
			xfer := min((e[0] * e[k]) >> 10, e[k])
			e[0] += xfer
			e[k] -= xfer
		}
		e[0] -= e[0] >> 3
		for k in 1..<8 {
			e[k] -= e[k] >> 2
		}
	}
	return e
}

// ---- Sixteen tryptophans that all couple in the same way to the light ----

wht16 :: proc "contextless" (v: ^[16]i64) {
	for bit := 1; bit < 16; bit <<= 1 {
		for i in 0..<16 {
			if i & bit == 0 { v[i], v[i | bit] = v[i] + v[i | bit], v[i] - v[i | bit] }
		}
	}
}

// Decay of a pattern of dipoles: every site sees the sum of all sites (a matrix of ones).
collective_decay :: proc "contextless" (v: ^[16]i64) -> (out: [16]i64) {
	sum := i64(0)
	for x in v {
		sum += x
	}
	out = sum
	return out
}

// One excitation shared by k sites, `hits` of which had their phase scrambled. Overlap with the undisturbed state,
// in units of 1 over k^2: a term of the density matrix survives on the diagonal or when both sites were spared.
shared_survival :: proc "contextless" (k, hits: int) -> (num: i64) {
	for i in 0..<k {
		for j in 0..<k {
			num += 1 if i == j || (i >= hits && j >= hits) else 0
		}
	}
	return num
}

// The same for a GHZ state of k sites. coherence: 1 when its off-diagonal term is left, else 0. overlap in halves.
ghz_survival :: proc "contextless" (hits: int) -> (coherence, overlap_halves: i64) {
	coherence = 1 if hits == 0 else 0
	return coherence, 1 + coherence
}

// Chance that a GHZ state of 16 sites survives one tick of a warm bath, as 1 over 2^18. The rule 2^(K + 2) is taken over
// from the specification; nothing here derives it.
GHZ_BATH_SHIFT :: 16 + 2

// ---- Hopping ring with alternating bonds 2 and 1 and a bond of its own across the seam ----

Gauss :: [2]i64 // re + i*im

Bonds :: struct {
	n:    int,
	bond: [N_PROTO]Gauss, // bond[j] leads from site j to j + 1, the last one across the seam to site 0
}

ssh_bonds :: proc "contextless" (n: int, seam: Gauss) -> (b: Bonds) {
	b.n = n
	for j in 0..<n - 1 {
		b.bond[j] = {2 - i64(j & 1), 0}
	}
	b.bond[n - 1] = seam
	return b
}

SEAM_CHIRAL :: Gauss{0, -1}
SEAM_REAL   :: Gauss{1, 0}

@(rodata)
PSI_SEAM := [N_PROTO]Gauss{{1, 0}, {0, 32}, {-2, 0}, {0, -16}, {4, 0}, {0, 8}, {-8, 0}, {0, -4}, {16, 0}, {0, 2}, {-32, 0}, {0, -1}, {64, 0}}

@(private)
gauss_mul :: #force_inline proc "contextless" (a, b: [2]i128) -> [2]i128 {
	return {a[0] * b[0] - a[1] * b[1], a[0] * b[1] + a[1] * b[0]}
}

// Row j of the matrix holds bond[j - 1] at j - 1 and the conjugate of bond[j] at j + 1.
ssh_apply :: proc "contextless" (b: ^Bonds, psi: ^[N_PROTO]Gauss) -> (out: [N_PROTO]Gauss) {
	for j in 0..<b.n {
		k := j + 1 if j + 1 < b.n else 0
		t, u := b.bond[j], psi[j]
		out[k] += {t[0] * u[0] - t[1] * u[1], t[0] * u[1] + t[1] * u[0]}
		u = psi[k]
		out[j] += {t[0] * u[0] + t[1] * u[1], t[0] * u[1] - t[1] * u[0]}
	}
	return out
}

// Determinant without a division (R. S. Bird, 2011). skip_last leaves out the last site.
ssh_det :: proc "contextless" (b: ^Bonds, skip_last := false) -> [2]i128 {
	Wide :: [2]i128
	a, x: [N_PROTO][N_PROTO]Wide
	for j in 0..<b.n {
		k := j + 1 if j + 1 < b.n else 0
		t := b.bond[j]
		a[k][j] = {i128(t[0]), i128(t[1])}
		a[j][k] = {i128(t[0]), -i128(t[1])}
	}
	n := b.n - 1 if skip_last else b.n
	x = a
	for _ in 1..<n {
		m: [N_PROTO][N_PROTO]Wide // x above the diagonal, minus the sum of the later diagonal entries on it, 0 below
		tail: Wide
		for i := n - 1; i >= 0; i -= 1 {
			m[i][i] = -tail
			tail += x[i][i]
			for j in i + 1..<n {
				m[i][j] = x[i][j]
			}
		}
		for i in 0..<n {
			for j in 0..<n {
				s: Wide
				for k in i..<n {
					s += gauss_mul(m[i][k], a[k][j])
				}
				x[i][j] = s
			}
		}
	}
	return x[0][0] if n & 1 == 1 else -x[0][0]
}

gauss_weight :: proc "contextless" (psi: ^[N_PROTO]Gauss, sites: u16) -> (sum: i64) {
	for g, p in psi {
		if sites >> uint(p) & 1 != 0 { sum += g[0] * g[0] + g[1] * g[1] }
	}
	return sum
}
