package heph_spaghetti_fano_a002

// ============================================================================
// HEPH-SPAGHETTI-FANO-A002 · Seed-Reinforcement Crucible (6 Seeds x 4 Upgrades)
//
// Takes the 6 winning geometry seeds from a001 (STAR, RING, FANO_BI28, SERPENT,
// CHAIN, BUS_K7) and shores up each seed's exact measured weak spots across:
//   - R0_RAW_SEED       : exact a001 baseline (P5_FULL_SOUP, M1_QUORUM)
//   - R1_WIRE_PATCH     : targeted geometric wire patch (Wheel W_7 rim, 3-chord Ring,
//                         Fano dual-cover, Serpent chrono-loop, Chain feedback 6->0)
//   - R2_ORGAN_FUSE_TR  : high-centrality organ placement + reversible partition fusion
//                         + high-trust gated adoption (stops noisy neighbor flooding!)
//   - R3_FULL_REINFORCED: R1 + R2 combined!
//
// 6 Seeds x 4 Upgrades x 2 Noise x 8 Habitats = 384 cells x 4,096 episodes
// = 1,572,864 episodes (201.3M ticks) on RTX 3080!
// Zero floats, zero `do`, zero `/` or `%` in `src/*.odin`.
// ============================================================================

SF2_WG_SIZE       :: u32(128)
SF2_TICKS         :: u32(128)
SF2_EPISODES_CELL :: u32(4096)

SF2_NUM_S :: 6 // 0=STAR, 1=RING, 2=FANO_BI28, 3=SERPENT, 4=CHAIN, 5=BUS_K7
SF2_NUM_R :: 4 // 0=RAW, 1=WIRE_PATCH, 2=ORGAN+FUSE+TRUST, 3=FULL_REINFORCED
SF2_NUM_E :: 2 // 0=CLEAN, 1=NOISY_20PCT
SF2_NUM_H :: 8 // H0..H7

SF2_NUM_CELLS :: SF2_NUM_S * SF2_NUM_R * SF2_NUM_E * SF2_NUM_H // 384

Sf2_Task_32 :: struct {
	seed_geom: u32, // 0..5
	reinf_id:  u32, // 0..3
	noise_id:  u32, // 0..1
	habitat:   u32, // 0..7
	seed:      u32,
	ticks:     u32,
	pad0:      u32,
	pad1:      u32,
}

Sf2_Result_32 :: struct {
	correct_all:  u32,
	correct_post: u32,
	switches:     u32,
	fusions:      u32,
	work_ops:     u32,
	msg_hops:     u32,
	trust_blocks: u32,
	state_digest: u32,
}

#assert(size_of(Sf2_Task_32) == 32)
#assert(size_of(Sf2_Result_32) == 32)
