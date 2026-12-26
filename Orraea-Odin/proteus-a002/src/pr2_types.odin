package proteus_a002

// ============================================================================
// PROTEUS-A002 · Law-Guided Spaghetti Hill-Climb Crucible (Shared ABI & Genome)
//   10-gene Architectural Genome (311,040 distinct architectures) grounded in
//   the Twelve Empirical Laws & Eight Bold Conjectures of ORRÆNIX Tiles.
//   Pure integer, zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

PR2_SLABS        :: u32(8)
PR2_NUM_E        :: u32(2)    // E0 clean, E1 noisy-20%
PR2_NUM_H        :: u32(8)    // H0..H7 (H5 = white noise quiescence gate)
PR2_CELLS_PER_G  :: u32(16)   // 2 noise x 8 habitats
PR2_WG_SIZE      :: u32(64)

PR2_TICKS_SHORT  :: u32(128)
PR2_TICKS_LONG   :: u32(1024)

// Special mode flags in task.mode_flags:
//   0 = normal proteus-a002 genome execution
//   1 = A1_ADAPTIVE_CHEAP rival (no dock, no morph, linear weights)
//   2 = A5_RANDOM_CONTROL rival (blind random mutation, no shadow scoring)
//   3 = A001_EXACT_INCUMBENT (bit-exact proteus-a001 A4 reproduction anchor!)
PR2_MODE_GENOME  :: u32(0)
PR2_MODE_A1      :: u32(1)
PR2_MODE_A5      :: u32(2)
PR2_MODE_A001_A4 :: u32(3)

Pr2_Genome :: struct {
	topo:     u32, // 0..4: FLAT_8, STATIC_STAR, STATIC_OUROBOROS_Y, MITOSIS_STAR_TO_Y, FANO_CYCLIC_21
	court:    u32, // 0..3: UNSIGNED_LIN, QST_SIGNED_CLIP, SOFT_COURT_QUAD, SOFT_COURT_ASYM
	airlock:  u32, // 0..2: IMMEDIATE, AIRLOCK_1T, AIRLOCK_2T_OOS
	hyst:     u32, // 0..3: SUSP_2, BOYER_MOORE_HYS, ADAPTIVE_MU_THERMO, ASYM_TWIN_1_4
	walsh:    u32, // 0..3: A001_T16_TH9, EARLY8_TH9, TWO_SPEED_LAZY_TH10, STRICT_QUIESCE_TH11
	dock:     u32, // 0..3: OFF, A001_SHADOW_4T, DIFF_THEN_DOCK_6T, DUAL_VERIFY_COMMUTE
	prior:    u32, // 0..2: NEUTRAL_4, FRUGAL_PRIOR, CONFIDENT_BOOST
	brick:    u32, // 0..2: A001_EXACT_BRICKS, EXT_POST_ELEM, EXT_FULL_ELEM
	echo_win: u32, // 0..2: WIN_4T, WIN_6T, ADAPT_WIN_4_8
	scope:    u32, // 0..2: A001_SLOTS, ALL_SYMMETRIC, TWIN_COMPLEMENT
}

pr2_pack_genome :: #force_inline proc(g: Pr2_Genome) -> u32 {
	return (g.topo & 7) |
		((g.court & 3) << 3) |
		((g.airlock & 3) << 5) |
		((g.hyst & 3) << 7) |
		((g.walsh & 3) << 9) |
		((g.dock & 3) << 11) |
		((g.prior & 3) << 13) |
		((g.brick & 3) << 15) |
		((g.echo_win & 3) << 17) |
		((g.scope & 3) << 19)
}

pr2_unpack_genome :: #force_inline proc(bits: u32) -> Pr2_Genome {
	g := Pr2_Genome{
		topo     = bits & 7,
		court    = (bits >> 3) & 3,
		airlock  = (bits >> 5) & 3,
		hyst     = (bits >> 7) & 3,
		walsh    = (bits >> 9) & 3,
		dock     = (bits >> 11) & 3,
		prior    = (bits >> 13) & 3,
		brick    = (bits >> 15) & 3,
		echo_win = (bits >> 17) & 3,
		scope    = (bits >> 19) & 3,
	}
	if g.topo > 4 { g.topo = 4 }
	if g.airlock > 2 { g.airlock = 2 }
	if g.prior > 2 { g.prior = 2 }
	if g.brick > 2 { g.brick = 2 }
	if g.echo_win > 2 { g.echo_win = 2 }
	if g.scope > 2 { g.scope = 2 }
	return g
}

Pr2_Task_32 :: struct {
	genome_bits: u32,
	mode_flags:  u32, // 0=genome, 1=A1, 2=A5, 3=A001_A4
	noise_id:    u32, // 0..1
	habitat:     u32, // 0..7
	seed:        u32,
	ticks:       u32, // 128 or 1024
	_pad0:       u32,
	_pad1:       u32,
}
#assert(size_of(Pr2_Task_32) == 32)

Pr2_Result_32 :: struct {
	correct_all:   u32,
	correct_post:  u32,
	echo_frozen:   u32,
	docks_made:    u32,
	docks_vetoed:  u32,
	morphs_made:   u32,
	work_ops:      u32,
	state_digest:  u32,
}
#assert(size_of(Pr2_Result_32) == 32)

@(rodata)
PR2_TOPO_NAMES := [5]string{"FLAT8", "STAR", "OURO_Y", "MITOSIS", "FANO21"}
@(rodata)
PR2_COURT_NAMES := [4]string{"LIN_U", "QST_S", "SOFT_Q", "SOFT_A"}
@(rodata)
PR2_AIRLOCK_NAMES := [3]string{"AIR0", "AIR1", "AIR2"}
@(rodata)
PR2_HYST_NAMES := [4]string{"SUSP2", "BM_HYS", "MU_THR", "ASYM14"}
@(rodata)
PR2_WALSH_NAMES := [4]string{"T16_9", "E8_9", "LAZY10", "STR11"}
@(rodata)
PR2_DOCK_NAMES := [4]string{"D_OFF", "D_A1_4", "D_DF6", "D_DUAL"}
@(rodata)
PR2_PRIOR_NAMES := [3]string{"PRI_N", "PRI_FR", "PRI_BO"}
@(rodata)
PR2_BRICK_NAMES := [3]string{"BRK0", "BRK1", "BRK2"}
@(rodata)
PR2_ECHO_NAMES := [3]string{"EW4", "EW6", "EW_AD"}
@(rodata)
PR2_SCOPE_NAMES := [3]string{"SC_A1", "SC_SYM", "SC_TWN"}
