package paladin

// PALADIN-a001 · Protected Quotient Computation Tile (Tile 13)
// Strict contract: ZERO floats, ZERO division (/ or %), ZERO `do`, ZERO bright_eye imports.
// ABI invariant: Zero syndrome != Verified logical state.

Paladin_Organ :: enum u8 {
	BCH64   = 0, // [[64, 38, 6]] doubly-even self-orthogonal CSS / EBCH blind repair
	BB72    = 1, // [[72, 12, 6]] sparse qLDPC + 6 meta-checks + 3-check ambiguity guard
	LATTICE = 2, // Z^8 (L_inf) & unimodular E_8 (L_2 / spike) zero-div stabilizers
	STREAM  = 3, // O(1) 3-word sliding-window burst repair & Period-3 Floquet reference
	MORPH   = 4, // Scrub-before-migrate & Gauge-Promotion Hazard interlock
}

Paladin_Status :: enum u8 {
	CERTIFIED_CLEAN              = 0, // The returned word needed no repair, under the declared fault contract
	REPAIRED_WITHIN_RADIUS       = 1, // Repaired inside unique bounded distance
	REJECTED_OUT_OF_RADIUS       = 2, // Detected fault beyond correction radius (fail-closed)
	AMBIGUOUS_3CHECK_REQUIRED    = 3, // BB-72 joint-wt-2 tie: re-read 3 bits in recheck_mask_u64
	UNRESOLVED_GAUGE_PROMOTED    = 4, // Morphogenetic G_1 \ G_2 hazard: discharge promoted bits
	REFUSED_UNSCRUBBED_MIGRATION = 5, // Pre-migration source syndrome nonzero -> refused
}

Lattice_Mode :: enum u8 {
	Z8_LINF = 0, // Optimal for per-coordinate L_inf box rounding
	E8_L2   = 1, // Unimodular optimal for isotropic L_2 Gaussian & sparse outlier spikes
	D4_PAIR = 2, // 2 x D_4 checkerboard lattice
}

// 64 bytes exact (1 cache line). Zero heap pointers.
Paladin_Receipt_64 :: struct #align(64) {
	// 16 B: Primary syndrome & surgical re-check mask
	syndrome_u64:            u64, // Full syndrome bitset (13b for BCH64, 36b for BB72, 16b for RM16)
	recheck_mask_u64:        u64, // BB-72 checks to read again: 3 when AMBIGUOUS_3CHECK_REQUIRED, 1 when a check was blamed

	// 16 B: Morphogenetic promoted-bit mask & repaired payload/error witness
	promoted_logical_mask:   u64, // Bit k==1 => logical observable O_k exposed to G_1 \ G_2 residue
	error_witness_u64:       u64, // Repaired error mask (low 64b) or lattice L2 displacement^2

	// 16 B: Meta-syndrome, fault contract ID, and metadata
	meta_syndrome_u16:       u16, // 6-bit BB-72 meta-syndrome (0 when clean or non-BB72)
	fault_contract_id:       u16, // Declared fault model (1=BCH64_t2, 2=BB72_2D1S_3CG, 3=E8_16, 4=MORPH)
	repaired_weight:         u16, // Hamming weight of applied correction (or L1 snap)
	auxiliary_bits_u16:      u16, // High 8b of BB-72 72-bit error witness (qubits 64..71)
	organ:                   Paladin_Organ,
	status:                  Paladin_Status,
	lattice_mode:            Lattice_Mode,
	flags:                   u8,  // PALADIN_FLAG_*
	probe_cost:              u32, // Billed physical checks / re-reads

	// 16 B: Provenance & deterministic receipt chaining
	state_epoch:             u64,
	origin_root:             u64,
}
#assert(size_of(Paladin_Receipt_64) == 64)
#assert(align_of(Paladin_Receipt_64) == 64)

PALADIN_FLAG_SCRUBBED           :: u8(1)  // the source syndrome was zero, or was repaired, before migrating
PALADIN_FLAG_DISCHARGE_REQUIRED :: u8(2)  // promoted bits still hold unknown gauge residue
PALADIN_FLAG_DISCHARGED         :: u8(4)  // promoted bits were settled by a witness or a ledger entry
PALADIN_FLAG_SIDE_FAULT         :: u8(8)  // STREAM: a neighbour or parity word is damaged, this word is not
PALADIN_FLAG_RECHECKED          :: u8(16) // BB-72: the checks in recheck_mask_u64 were read again

// Links a receipt to the one before it. Each step below is one-to-one in the word it mixes in, so a change
// to any single field always changes the root. This is not cryptographic: the cold store adds SHA-256.
receipt_root :: proc "contextless" (r: Paladin_Receipt_64, prev_root: u64) -> u64 {
	words := transmute([8]u64)r
	h := prev_root ~ 0x50414C4144494E31
	for i in 0..<7 {
		h = (h ~ words[i]) * 0x9E3779B97F4A7C15
		h ~= h >> 29
	}
	return h
}

receipt_seal :: proc "contextless" (r: ^Paladin_Receipt_64, epoch: u64, prev_root: u64) {
	r.state_epoch = epoch
	r.origin_root = receipt_root(r^, prev_root)
}

receipt_verify :: proc "contextless" (r: Paladin_Receipt_64, epoch: u64, prev_root: u64) -> bool {
	return r.state_epoch == epoch && r.origin_root == receipt_root(r, prev_root)
}

receipt_init :: #force_inline proc "contextless" (
	organ: Paladin_Organ,
	status: Paladin_Status,
	contract_id: u16,
) -> (r: Paladin_Receipt_64) {
	r.organ = organ
	r.status = status
	r.fault_contract_id = contract_id
	return r
}
