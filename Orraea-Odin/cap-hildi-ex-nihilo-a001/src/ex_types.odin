package cap_ex_nihilo

// ============================================================================
// CAP-HILDI-EX-NIHILO-a001 · Independent Open Evolutionary Branch
//
// Challenges CAP's core assumption that computational laws must be rank-1
// outer products! Evolves a heterogeneous conservative abstraction ecology
// (C = G + E, exact conservation 0 drift, atomic rollback) over SIX distinct
// exact integer law grammars:
//   G0 · LAW_RANK1        : Ternary outer product s * u_a * v_b
//   G1 · LAW_ADDITIVE     : Additive potential / separable gauge r[a] + c[b]
//   G2 · LAW_WALSH_GF2    : Walsh-Hadamard / GF(2) spectral parity s * (-1)^pop((a&ma)^(b&mb))
//   G3 · LAW_SHIFT_BAND   : Shift-invariant Toeplitz/Hankel profile f((a +- b) mod N)
//   G4 · LAW_COUPLED_PAIR : Atomic coupled bipartite molecule sA*uA*vA + sB*uB*vB
//   G5 · LAW_MOD_GATE     : Hierarchical modulated meta-law (carrier * GF(2) parity gate)
//
// Zero floats, zero `do`, zero privileged habitat IDs, exact SplitMix64.
// Completely separate source, configs, reactor, oracle, and R02 registration
// from CAP-POLYGENESIS-a001!
// ============================================================================

import "core:math/bits"

EX_MAX_N         :: 64
EX_MAX_G         :: 12    // Active + sheltered conservative grammar atoms
EX_MAX_E         :: 4096  // Sparse residual capacity (64*64)
EX_HT_SIZE       :: 8192
EX_HT_MASK       :: EX_HT_SIZE - 1
EX_RES_LIMIT     :: i32(32767)
EX_MAGIC         :: u32(0x4558_4E48) // "EXNH"

Law_Grammar :: enum u8 {
	G0_RANK1        = 0, // Ternary rank-1 outer product s * u[a] * v[b]
	G1_ADDITIVE     = 1, // Additive separable potential r[a] + c[b] (row/col gauge!)
	G2_WALSH_GF2    = 2, // Full-rank Walsh-Hadamard GF(2) parity s * (-1)^pop((a&ma)^(b&mb))
	G3_SHIFT_BAND   = 3, // Full-rank Toeplitz (mode=0: (a-b)%N) or Hankel (mode=1: (a+b)%N)
	G4_COUPLED_PAIR = 4, // Atomic indivisible cooperative pair (sA*uA*vA + sB*uB*vB)
	G5_MOD_GATE     = 5, // Hierarchical modulated meta-law: rank-1 carrier gated by GF(2) mask!
}

NUM_GRAMMARS :: 6

GRAMMAR_NAMES := [NUM_GRAMMARS]string{
	"G0_Rank1_Outer",
	"G1_Additive_Potential",
	"G2_Walsh_GF2_Spectral",
	"G3_Shift_Toeplitz_Hankel",
	"G4_Coupled_Molecule",
	"G5_Modulated_MetaLaw",
}

Atom_State :: enum u8 {
	FREE      = 0,
	ACTIVE    = 1,
	SHELTERED = 2,
	EVICTED   = 3,
}

// Unified conservative law atom supporting ALL 6 integer grammars!
// Exact integer evaluation `ex_atom_eval(atom, a, b)` -> i32.
Ex_Law_Atom :: struct {
	grammar:  Law_Grammar,
	state:    Atom_State,
	mode:     u8,  // G3: 0=Toeplitz (a-b)%N, 1=Hankel (a+b)%N; G5: gate_parity (0 or 1)
	win_fill: u8,
	n_dim:    u16,
	flags:    u16,

	// G0, G4 (part A), G5 (carrier) bitmasks (up to N=64 -> single u64!)
	u_mask:   u64,
	u_bits:   u64,
	v_mask:   u64,
	v_bits:   u64,
	scale:    i32,

	// G4 (part B) coupled partner
	u2_mask:  u64,
	u2_bits:  u64,
	v2_mask:  u64,
	v2_bits:  u64,
	scale2:   i32,

	// G2 (Walsh-Hadamard) & G5 (modulator gate) frequency masks
	w_ma:     u8,
	w_mb:     u8,
	w_sign:   i8,  // +1 or -1 for Walsh phase
	_pad0:    u8,

	// G1 (Additive potential r[a] + c[b]) & G3 (Shift profile prof[idx])
	vec_a:    [EX_MAX_N]i16, // G1: r[a]; G3: shift profile f[idx]
	vec_b:    [EX_MAX_N]i16, // G1: c[b]

	// Lifecycle metadata (u64 counters — zero 16-bit wrap!)
	id:       u64,
	born_t:   u64,
	last_t:   u64,
	hits:     u64,
	misses:   u64,
	miss_win: u32,
	_pad1:    u32,
}

// Sparse residual E with O(1) open-addressing hash index (exact conservation C = G + E!)
Ex_Sparse_E :: struct {
	count:   u32,
	key:     [EX_MAX_E]u16, // (a << 6) | b
	val:     [EX_MAX_E]i32,
	ht_slot: [EX_HT_SIZE]i16,
}

Ex_Omega :: struct {
	n_dim: u16,
	count: u32,
	rows:  [EX_MAX_N]u64,
}

// Canonical persistent state (atomic rollback & CbWA serialization boundary!)
Ex_Canonical_State :: struct {
	n_dim:       u16,
	tick:        u64,
	next_id:     u64,
	atoms:       [EX_MAX_G]Ex_Law_Atom,
	e:           Ex_Sparse_E,
	omega:       Ex_Omega,
}

Ex_Diag :: struct {
	births:             u64,
	births_by_grammar:  [NUM_GRAMMARS]u64,
	reversals:          u64,
	wakes:              u64,
	evictions:          u64,
	refused:            u64,
	tx_commits:         u64,
	tx_rollbacks:       u64,
	conserve_checks:    u64,
	conserve_drifts:    u64,
	incomplete_acqs:    u64,
	cand_evals:         u64,
	donor_crd_calls:    u64,
	donor_cbwa_calls:   u64,
}

Ex_Workspace :: struct {
	res:          [EX_MAX_N][EX_MAX_N]i32,
	snap_omega:   [EX_MAX_N][EX_MAX_N]i32,
	backup_e:     Ex_Sparse_E,
	backup_atoms: [EX_MAX_G]Ex_Law_Atom,
}

// Evolving Discovery Genome — evolves the discovery operator itself!
Ex_Genome :: struct {
	gid:              u64,
	grammar_mask:     u8,    // Bitmask of enabled grammars (bit g = grammar g enabled)
	grammar_bonus:    [NUM_GRAMMARS]i16, // Evolved MDL preference/bonus in bits per grammar
	max_active:       u8,    // 2..10
	min_support:      u8,    // 4..8
	trim_thresh:      i32,   // Outlier clamp for robust estimation
	mdl_margin_bits:  i64,   // Net MDL admission margin
	cryst_interval:   u16,   // Online discovery cadence
	rev_win_len:      u8,
	rev_miss_thr:     u8,
	enable_lifecycle: bool,
	enable_topo:      bool,
	enable_fission:   bool,  // Allow G4/G5 synthesis from residual interactions
	parent_gid:       u64,
	generation:       u16,
}

ex_sm64 :: #force_inline proc "contextless" (state: ^u64) -> u64 {
	state^ += 0x9E37_79B9_7F4A_7C15
	z := state^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

ex_mix64 :: #force_inline proc "contextless" (h, x: u64) -> u64 {
	z := h ~ (x + 0x9E37_79B9_7F4A_7C15 + (h << 6) + (h >> 2))
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

ex_abs64 :: #force_inline proc "contextless" (x: i64) -> i64 {
	return -x if x < 0 else x
}

// Full SplitMix64 avalanche split (zero column-blinding aliasing!)
ex_split_half :: #force_inline proc "contextless" (a, b: int) -> u64 {
	z := u64((a << 6) | b) + 0x9E37_79B9_7F4A_7C15
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return ((z ~ (z >> 31)) >> 63) & 1
}

ex_mask_full :: #force_inline proc "contextless" (n: int) -> u64 {
	if n >= 64 { return max(u64) }
	return (u64(1) << uint(n)) - 1
}

// Exact integer evaluation of ANY of the 6 conservative law grammars at (a, b)!
ex_atom_eval :: #force_inline proc "contextless" (atom: ^Ex_Law_Atom, a, b: int) -> i32 {
	switch atom.grammar {
	case .G0_RANK1:
		if ((atom.u_mask >> uint(a)) & 1) == 0 || ((atom.v_mask >> uint(b)) & 1) == 0 { return 0 }
		ua: i32 = 1 if ((atom.u_bits >> uint(a)) & 1) != 0 else -1
		vb: i32 = 1 if ((atom.v_bits >> uint(b)) & 1) != 0 else -1
		return atom.scale * ua * vb

	case .G1_ADDITIVE:
		if ((atom.u_mask >> uint(a)) & 1) == 0 || ((atom.v_mask >> uint(b)) & 1) == 0 { return 0 }
		return i32(atom.vec_a[a]) + i32(atom.vec_b[b])

	case .G2_WALSH_GF2:
		if ((atom.u_mask >> uint(a)) & 1) == 0 || ((atom.v_mask >> uint(b)) & 1) == 0 { return 0 }
		p := (u32(a) & u32(atom.w_ma)) ~ (u32(b) & u32(atom.w_mb))
		par: i32 = -1 if (bits.count_ones(p) & 1) != 0 else 1
		return atom.scale * i32(atom.w_sign) * par

	case .G3_SHIFT_BAND:
		n := int(atom.n_dim)
		if n <= 0 { return 0 }
		idx := (a - b + n) % n if atom.mode == 0 else (a + b) % n
		return i32(atom.vec_a[idx])

	case .G4_COUPLED_PAIR:
		v: i32 = 0
		if ((atom.u_mask >> uint(a)) & 1) != 0 && ((atom.v_mask >> uint(b)) & 1) != 0 {
			ua: i32 = 1 if ((atom.u_bits >> uint(a)) & 1) != 0 else -1
			vb: i32 = 1 if ((atom.v_bits >> uint(b)) & 1) != 0 else -1
			v += atom.scale * ua * vb
		}
		if ((atom.u2_mask >> uint(a)) & 1) != 0 && ((atom.v2_mask >> uint(b)) & 1) != 0 {
			ua2: i32 = 1 if ((atom.u2_bits >> uint(a)) & 1) != 0 else -1
			vb2: i32 = 1 if ((atom.v2_bits >> uint(b)) & 1) != 0 else -1
			v += atom.scale2 * ua2 * vb2
		}
		return v

	case .G5_MOD_GATE:
		if ((atom.u_mask >> uint(a)) & 1) == 0 || ((atom.v_mask >> uint(b)) & 1) == 0 { return 0 }
		p := (u32(a) & u32(atom.w_ma)) ~ (u32(b) & u32(atom.w_mb))
		if u8(bits.count_ones(p) & 1) != atom.mode { return 0 }
		ua: i32 = 1 if ((atom.u_bits >> uint(a)) & 1) != 0 else -1
		vb: i32 = 1 if ((atom.v_bits >> uint(b)) & 1) != 0 else -1
		return atom.scale * ua * vb
	}
	return 0
}

// Honest exact MDL code-length in bits for each grammar atom!
ex_atom_mdl_bits :: proc "contextless" (atom: ^Ex_Law_Atom) -> i64 {
	n := i64(atom.n_dim)
	switch atom.grammar {
	case .G0_RANK1:
		su := i64(bits.count_ones(atom.u_mask))
		sv := i64(bits.count_ones(atom.v_mask))
		bu := 2 * n if su * 2 >= n else su * 8
		bv := 2 * n if sv * 2 >= n else sv * 8
		return bu + bv + 24
	case .G1_ADDITIVE:
		// 2N small-integer potentials (~3 bits each = 6N + 24 header)
		return 6 * n + 24
	case .G2_WALSH_GF2:
		// Ultra-compact! Just (w_ma, w_mb, w_sign, scale) = 4 bytes = 32 bits!
		return 36
	case .G3_SHIFT_BAND:
		// Count non-zero diagonals/anti-diagonals in profile (~10 bits per non-zero band)
		nz: i64 = 0
		for i in 0 ..< int(atom.n_dim) { if atom.vec_a[i] != 0 { nz += 1 } }
		return nz * 10 + 24
	case .G4_COUPLED_PAIR:
		// Two full-support carriers (u1,v1,s1) + (u2,v2,s2) = 4N + 48 bits
		return 4 * n + 48
	case .G5_MOD_GATE:
		// One full-support carrier (u,v,s) + 16-bit GF(2) gate mask = 2N + 24 bits!
		return 2 * n + 24
	}
	return 1000
}

ex_genome_id :: proc "contextless" (g: Ex_Genome) -> u64 {
	h := u64(0x4558_4E48_2026_0001)
	w0 := u64(g.grammar_mask) | (u64(g.max_active) << 8) | (u64(g.min_support) << 16) |
		(u64(g.rev_win_len) << 24) | (u64(g.rev_miss_thr) << 32) |
		(u64(g.enable_lifecycle) << 40) | (u64(g.enable_topo) << 41) | (u64(g.enable_fission) << 42) |
		(u64(g.cryst_interval) << 48)
	h = ex_mix64(h, w0)
	h = ex_mix64(h, u64(u32(g.trim_thresh)) | (u64(g.mdl_margin_bits) << 32))
	for i in 0 ..< NUM_GRAMMARS { h = ex_mix64(h, u64(u16(g.grammar_bonus[i]))) }
	return h
}

ex_default_genome :: proc "contextless" (mask: u8 = 0x3F) -> (g: Ex_Genome) {
	g.grammar_mask     = mask
	g.max_active       = 8
	g.min_support      = 4
	g.trim_thresh      = 12
	g.mdl_margin_bits  = 24
	g.cryst_interval   = 48
	g.rev_win_len      = 16
	g.rev_miss_thr     = 8
	g.enable_lifecycle = true
	g.enable_topo      = true
	g.enable_fission   = true
	g.gid              = ex_genome_id(g)
	return g
}
