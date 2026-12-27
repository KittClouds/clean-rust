package chiralia_a001

// CHIRALIA-A001 Module 1: Core Types & Exact Zero-Float Conventions.
// Implements the Rudner-Lindner-Berg-Levin (RLBL) 4-phase Anomalous Floquet Topological Insulator
// on a 32x32 bipartite lattice (1,024 cells, 1:1 aligned with QUANTSUGI-A003 / PALINDROMIA-V3).
// Zero floats, zero heap allocations, zero `do` statements.

CHI_H :: 32
CHI_W :: 32

// Domain_Map assigns every cell:
//    0 -> dead / crater / void (no bonds cross into or out of dead cells)
//   +1 -> clockwise chiral Floquet domain (W = +1, cyclic A-bond order E -> N -> W -> S)
//   -1 -> counter-clockwise chiral Floquet domain (W = -1, cyclic A-bond order E -> S -> W -> N)
// Bonds activate ONLY between two live neighbors with IDENTICAL non-zero domain ID,
// guaranteeing a 100% disjoint perfect matching (strict unitarity / exact bijection) at every sub-step!
Domain_Map :: [CHI_H][CHI_W]i8
#assert(size_of(Domain_Map) == 1024)

// Bit-exact 64-bit packet grid for the chiral fixed-point wire (p=0, q=1, s=1).
Wire_Grid64 :: [CHI_H][CHI_W]u64
#assert(size_of(Wire_Grid64) == 8192)

// Fixed-point Q28 Gaussian integer amplitude for Pythagorean unitary wave interference.
WAVE_SHIFT :: 28
WAVE_ONE   :: i64(1) << WAVE_SHIFT

Zi64 :: struct {
	re: i64,
	im: i64,
}
#assert(size_of(Zi64) == 16)

Wave_Grid :: [CHI_H][CHI_W]Zi64
#assert(size_of(Wave_Grid) == 16384)

// Random on-site Z_4 Anderson phase disorder: 0 -> +1, 1 -> +i, 2 -> -1, 3 -> -i (exact norm-preserving!).
Disorder_Map :: [CHI_H][CHI_W]u8

// Schedule_Mode contrasts the EXACT SAME 4 bond sets in two different temporal orders:
//   CHIRAL_ENWS     -> E, N, W, S (Winding W = +1 for dom=+1; E, S, W, N for dom=-1)
//   RECIPROCAL_EWNS -> E, W, N, S (Winding W = 0 non-chiral control using the exact same 4 bonds!)
Schedule_Mode :: enum u8 {
	CHIRAL_ENWS     = 0,
	RECIPROCAL_EWNS = 1,
}

// Exact Pythagorean bond unitary U(p, q, s) = (1/s) * [[p, i*q], [i*q, p]] with p^2 + q^2 == s^2.
Pythag_Bond :: struct {
	p: i64,
	q: i64,
	s: i64,
}

BOND_FIXED_PT  :: Pythag_Bond{0, 1, 1}    // theta = 90.0 deg (exact swap fixed point)
BOND_5_12_13   :: Pythag_Bond{5, 12, 13}  // theta = 67.4 deg (strong topological wave)
BOND_3_4_5     :: Pythag_Bond{3, 4, 5}    // theta = 53.1 deg (intermediate topological wave)
BOND_4_3_5     :: Pythag_Bond{4, 3, 5}    // theta = 36.9 deg (weak coupling wave)
BOND_12_5_13   :: Pythag_Bond{12, 5, 13}  // theta = 22.6 deg (very weak coupling wave)

// Sub-step neighbor offset (dr, dc) for an A-site ((r + c) & 1 == 0) at phase ph in 0..3.
phase_dir :: #force_inline proc "contextless" (mode: Schedule_Mode, domain: i8, ph: int) -> (dr, dc: int) {
	if mode == .RECIPROCAL_EWNS {
		// Non-chiral order: E, W, N, S (zero net circulation!)
		switch ph {
		case 0: return 0, 1
		case 1: return 0, -1
		case 2: return -1, 0
		case:   return 1, 0
		}
	}
	if domain >= 0 {
		// Clockwise chiral order (W = +1): E, N, W, S
		switch ph {
		case 0: return 0, 1
		case 1: return -1, 0
		case 2: return 0, -1
		case:   return 1, 0
		}
	}
	// Counter-clockwise chiral order (W = -1): E, S, W, N
	switch ph {
	case 0: return 0, 1
	case 1: return 1, 0
	case 2: return 0, -1
	case:   return -1, 0
	}
}

domain_fill_rect :: proc "contextless" (dom: ^Domain_Map, r0, r1, c0, c1: int, val: i8) {
	for r in r0 ..< r1 {
		if r < 0 || r >= CHI_H { continue }
		for c in c0 ..< c1 {
			if c < 0 || c >= CHI_W { continue }
			dom[r][c] = val
		}
	}
}
