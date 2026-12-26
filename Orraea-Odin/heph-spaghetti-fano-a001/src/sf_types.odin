package heph_spaghetti_fano

// ============================================================================
// HEPH-SPAGHETTI-FANO-A001 (Tile #108) · Exploratory Geometry & Layout Wall-Test
//
// Throws SYMBIOGENESIS, Fano Plane PG(2,2), Glasswing, Chronospindle,
// Phantomwing, Spectre, Prismatic, NTT, CBWA, and Palindromia at the exact
// same 8 Mahoraga habitats (H0..H7, Clean + 20% Noise), focusing on GEOMETRY
// & LAYOUT:
//   - 8 Geometries (G0..G7): Chain, Ring, Star, Fano Cyclic, Fano Bidir,
//                            Fano Pruned, Braided Serpent, Complete Bus K7
//   - 6 Organ Loadouts (P0..P5): Symbio Homog, Glasswing+Chronospindle,
//                                Phantom+Spectre, Prismatic+NTT,
//                                Palindromia+CBWA, Full 7-Organ Pantheon Soup
//   - 2 Routing Modes (M0..M1): Unweighted Readout vs Symbio-Weighted Line Quorum
//   - 2 Noise (E0..E1) x 8 Habitats (H0..H7)
//   = 1,536 cells x 2,048 episodes = 3,145,728 episodes (402.7M ticks) on RTX 3080!
//
// Pure exploratory ("spaghetti at the wall"), proposed / HOLD / ai_only_self_audit.
// Zero floats, zero `do`, zero `/` or `%` in `src/*.odin`.
// ============================================================================

SF_WG_SIZE       :: u32(128)
SF_TICKS         :: u32(128)
SF_EPISODES_CELL :: u32(2048)

SF_NUM_G :: 8 // Geometries
SF_NUM_P :: 6 // Organ Loadouts
SF_NUM_M :: 2 // Routing / Aggregation Modes
SF_NUM_E :: 2 // Noise Regimes
SF_NUM_H :: 8 // Habitats H0..H7

SF_NUM_CELLS :: SF_NUM_G * SF_NUM_P * SF_NUM_M * SF_NUM_E * SF_NUM_H // 1,536

Sf_Task_32 :: struct {
	geom_id:  u32, // 0..7
	pack_id:  u32, // 0..5
	route_id: u32, // 0..1
	noise_id: u32, // 0..1
	habitat:  u32, // 0..7
	seed:     u32,
	ticks:    u32,
	pad0:     u32,
}

Sf_Result_32 :: struct {
	correct_all:  u32,
	correct_post: u32,
	switches:     u32,
	quorum_wins:  u32,
	work_ops:     u32,
	msg_hops:     u32,
	fano_agrees:  u32,
	state_digest: u32,
}

#assert(size_of(Sf_Task_32) == 32)
#assert(size_of(Sf_Result_32) == 32)
