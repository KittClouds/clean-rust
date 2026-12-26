package fano_autopoiesis

// PANTHEON · FANO-AUTOPOIESIS-a001 ("The Geometry of Learning")
// Zero-float, zero-inline-do playground wiring real live frozen donors:
//   - glasswing-tempest-a002/src (GW_BoolTensor12)
//   - dendrite_axon/src (Axon_Window_16, Axon_Lineage_16)
//   - axon_tile/src (Axon_Event_64 CRC32)
//   - tubulina-v2/src + tubulina/src (reversible XOR-syndrome repair lattice)
// Across 7 topologies (incl. exact PG(2,2) Fano Plane!) x 8 organ configs = 56 combos
// and all 5 Reality Omega frontiers (AXIOMATICA, NOOGENESIS, COSMOGENESIS, ANASTASIS, AUTOTHEORIA).

FA_N_NODES :: 7

Topo_Id :: enum u8 {
	T0_Solo_7    = 0,
	T1_Chain_7   = 1,
	T2_Ring_7    = 2,
	T3_Star_7    = 3,
	T4_Sparse3_7 = 4, // 7 triples of size 3, deliberately non-Steiner control!
	T5_Fano_PG22 = 5, // Exact PG(2,2) / STS(7): 7 triples, lambda=1, load=3!
	T6_K7_Full   = 6, // All C(7,3) = 35 triples (5x Fano room cost ceiling!)
}

TOPO_NAMES := [7]string{
	"T0_Solo_7", "T1_Chain_7", "T2_Ring_7", "T3_Star_7",
	"T4_Sparse3_7", "T5_Fano_PG22", "T6_K7_Full",
}

// 8 Organ Configurations (bit0 = Glasswing, bit1 = Dendrite/Axon, bit2 = Tubulina)
Organ_Cfg :: enum u8 {
	C0_Base      = 0,
	C1_GW        = 1,
	C2_Axon      = 2,
	C3_Tubu      = 3,
	C4_GW_Axon   = 4,
	C5_GW_Tubu   = 5,
	C6_Axon_Tubu = 6,
	C7_Trinity   = 7,
}

CFG_NAMES := [8]string{
	"C0_Base", "C1_GW", "C2_Axon", "C3_Tubu",
	"C4_GW_Axon", "C5_GW_Tubu", "C6_Axon_Tubu", "C7_Trinity",
}

// Explicit Organ_Cfg capability checks (zero ambiguity with bit numbering!)
cfg_uses_gw :: proc "contextless" (c: Organ_Cfg) -> bool {
	return c == .C1_GW || c == .C4_GW_Axon || c == .C5_GW_Tubu || c == .C7_Trinity
}
cfg_uses_axon :: proc "contextless" (c: Organ_Cfg) -> bool {
	return c == .C2_Axon || c == .C4_GW_Axon || c == .C6_Axon_Tubu || c == .C7_Trinity
}
cfg_uses_tubu :: proc "contextless" (c: Organ_Cfg) -> bool {
	return c == .C3_Tubu || c == .C5_GW_Tubu || c == .C6_Axon_Tubu || c == .C7_Trinity
}

// Micro-opcodes for the general executable zero-float operator bytecode IR (NOT a target-law enum!)
Micro_Op :: enum u8 {
	NOP   = 0,
	XOR   = 1, // Seed basis (always available)
	AND   = 2, // Seed basis (always available)
	OR    = 3, // Seed basis (always available)
	NOT   = 4, // Seed basis (1 - a)
	MACRO = 5, // Calls a previously invented & admitted operator slot!
}

// Single 4-byte instruction operating over 1-bit registers (r0..r3 = inputs x0..x3, r4..r7 = temps/macros)
Op_Instr :: struct {
	op:  Micro_Op,
	dst: u8, // 4..7
	a:   u8, // 0..7
	b:   u8, // 0..7
}
#assert(size_of(Op_Instr) == 4)

// General 16-byte executable operator program (4 instructions max per operator macro!)
Op_Program_16 :: struct #align(16) {
	ins: [4]Op_Instr,
}
#assert(size_of(Op_Program_16) == 16 && align_of(Op_Program_16) == 16)

// Held-out Level-V target laws (DELIBERATELY absent as single opcodes from Micro_Op!)
Target_Law :: enum u8 {
	L0_Xor2   = 0, // x0 ^ x1 (easy 1-op baseline)
	L1_Maj3   = 1, // (x0&x1) | (x1&x2) | (x0&x2) (requires 4 ops!)
	L2_Xnor2  = 2, // ~(x0 ^ x1) (requires NOT+XOR)
	L3_Carry  = 3, // x0 & (x1 ^ x2) | (x1 & x2) (3-var carry bit!)
	L4_Parity4 = 4, // x0 ^ x1 ^ x2 ^ x3 (4-var parity!)
	L5_ChMux  = 5, // (x0 & x1) ^ ((~x0) & x2) (SHA-style Choose/Mux!)
}

TARGET_NAMES := [6]string{
	"L0_Xor2", "L1_Maj3", "L2_Xnor2", "L3_Carry", "L4_Parity4", "L5_ChMux",
}

// Compact 64 B experiment receipt
Fa_Receipt_64 :: struct #align(64) {
	topo_id:      u8,
	cfg_id:       u8,
	fault_pct:    u8,
	frontier_id:  u8,
	exact_cnt:    u16,
	total_trials: u16,
	acc_pm:       u32, // permille 0..1000
	msgs_sent:    u32,
	evals_work:   u64,
	repaired_cnt: u32,
	rejected_cnt: u32,
	macros_born:  u32,
	reuse_hits:   u32,
	swap_ok:      u32,
	swap_rolled:  u32,
	reserved:     [16]u8,
}
#assert(size_of(Fa_Receipt_64) == 64 && align_of(Fa_Receipt_64) == 64)

// Deterministic SplitMix64 PRNG
Fa_Rng :: struct {
	s: u64,
}

fa_rng_init :: proc "contextless" (seed: u64) -> Fa_Rng {
	return Fa_Rng{s = seed ~ 0x9E37_79B9_7F4A_7C15}
}

fa_rng_next :: proc "contextless" (r: ^Fa_Rng) -> u64 {
	r.s += 0x9E37_79B9_7F4A_7C15
	z := r.s
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

fa_rng_range :: proc "contextless" (r: ^Fa_Rng, n: int) -> int {
	if n <= 1 {
		return 0
	}
	return int(fa_rng_next(r) % u64(n))
}

fa_mix64 :: proc "contextless" (h, x: u64) -> u64 {
	z := h ~ (x + 0x9E37_79B9_7F4A_7C15 + (h << 6) + (h >> 2))
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

fa_permille :: proc "contextless" (num, den: u64) -> u32 {
	if den == 0 {
		return 0
	}
	return u32((num * 1000) / den)
}

fa_iabs32 :: proc "contextless" (x: i32) -> i32 {
	if x < 0 {
		return -x
	}
	return x
}
