package heph_fano_mind

// ============================================================================
// HEPH-FANO-MIND-A001 · Shared std430 ABI, Factor Enums & Economics Types
//
// Strictly inherits frozen `tilewires`, `tilewires-a002`, and `hephaestus`!
// Zero floats in all computational structs/kernels. Zero `do`.
// Matches `shaders/fano_mind_factorial.comp` std430 byte-for-byte.
// ============================================================================

HFM_NODES       :: 7
HFM_MAX_WIRES   :: 48
HFM_TICKS       :: 128
HFM_WG_SIZE     :: 128

Geom_Kind :: enum u32 {
	// Stage 1: 1D Chain & Ring
	G_CHAIN_7             = 0,
	G_RING_DIR_7          = 1,
	G_RING_BIDIR_7        = 2,
	// Stage 2: Hub & Serpent
	G_STAR_BIDIR_7        = 3,
	G_SERPENT_7           = 4,
	// Stage 3: Spatial Mesh & Dense Crossbar Bus
	G_SPIDER_MESH_7       = 5,
	G_BUS_K7              = 6,
	// Stage 4: Fano PG(2,2) Factorial
	FANO_DIR_14           = 7,
	FANO_CYCLIC_21        = 8,
	FANO_BIDIR_28         = 9,
	FANO_SPARSE_PRUNED_10 = 10,
}

HFM_NUM_GEOMS :: 11

Latent_Kind :: enum u32 {
	L0_VISIBLE          = 0, // Pure visible state (baseline)
	L1_SHADOW_REV       = 1, // Reversible Feistel shadow (PALINDROMIA / JANUS)
	L2_EPIMASK_GATE     = 2, // Immutable gene pair + masked chromatin latch (EPIGENESIS / WALSHVEIL)
	L3_HOLO_VEIL        = 3, // 8x4 Rule-150 Holotsugi parity sheet + QST streak (HOLOTSUGI / QST)
	L4_QUANT_PHASE_VEIL = 4, // Exact Z[zeta_8] octant phase across QUANT_BRIDGE (PHYSIS / TUBULINA-V2)
}

HFM_NUM_LATENTS :: 5

Habitat_Kind :: enum u32 {
	H0_CLEAN_SYNC       = 0, // Clean multi-hop compositional binding
	H1_NOISY_25         = 1, // 25% obs noise + 12.5% wire flips
	H2_ABA_FORGET       = 2, // Unannounced A -> B -> Return-A regime switch
	H3_MASKED_OCCLUSION = 3, // 50% alternating masked/blind sensory channels
	H4_SCRIBBLE_BURST   = 4, // Silent internal state corruption bursts at t=32, 64
	H5_PHASE_INTERF     = 5, // Identical classical marginals; differs only by hidden octant phase
}

HFM_NUM_HABITATS :: 6

// Wire_Kind codes matching frozen tilewires/src/tw_axon.odin:
//   1 = AXON_CRC, 2 = AXON_3VC, 3 = DENDRITE_CREDIT, 4 = TUBULINA_REWIND
Conn_Spec :: struct {
	name:      string,
	wire_kind: u32,
	delay:     u32,
	width:     u32,
}

// Compiled from live `TileWires-a002` `Tw2_Anatomy` -> uploaded to Vulkan binding 1!
// Exact 208 bytes std430 (52 x u32).
Wire_Graph_208 :: struct {
	n_wires:    u32,
	n_nodes:    u32,
	geom_id:    u32,
	conn_meta:  u32, // wire_kind | (delay << 8) | (width << 16)
	wires:      [HFM_MAX_WIRES]u32, // packed: src(0..3) | dst(4..7) | kind(8..11) | width(12..15) | delay(16..19)
}
#assert(size_of(Wire_Graph_208) == 208)
#assert(offset_of(Wire_Graph_208, wires) == 16)

// Input task buffer (binding 0): one 32 B record per parallel mind episode!
Task_Spec_32 :: struct {
	graph_idx:   u32,
	latent_kind: u32,
	habitat:     u32,
	seed:        u32,
	conn_flags:  u32, // wire_kind(0..7) | delay(8..15) | width(16..23) | ablation(24..31)
	ticks:       u32,
	aux0:        u32,
	aux1:        u32,
}
#assert(size_of(Task_Spec_32) == 32)
#assert(offset_of(Task_Spec_32, aux1) == 28)

// Output buffer (binding 2): one 32 B record per parallel mind episode!
Cell_Result_32 :: struct {
	correct_all:   u32, // exact 4-bit matches over evaluated ticks (t >= 8)
	eval_all:      u32, // total evaluated ticks
	correct_ret_a: u32, // Return-A / post-shock / phase-window exact matches
	eval_ret_a:    u32, // evaluated ticks in shock/return window
	msgs_sent:     u32, // total packets transmitted (economics)
	crc_or_rep:    u32, // packets repaired or CRC-caught
	abstains:      u32, // honest UNKNOWN / CONTESTED abstentions
	state_digest:  u32, // exact integer digest of final 7-node mind state (bit-exact parity check!)
}
#assert(size_of(Cell_Result_32) == 32)
#assert(offset_of(Cell_Result_32, state_digest) == 28)

// Aggregated factorial cell record (measured economics kept separate from quality!)
Cell_Summary :: struct {
	stage:         u32,
	geom:          Geom_Kind,
	latent:        Latent_Kind,
	conn_name:     string,
	wire_kind:     u32,
	delay:         u32,
	width:         u32,
	habitat:       Habitat_Kind,
	n_wires:       u32,
	anatomy_bytes: u32,
	organ_bytes:   u32,
	episodes:      u32,
	acc_ppm:       u64, // accuracy in parts-per-million (0..1_000_000, pure integer!)
	ret_ppm:       u64, // Return-A / post-shock window accuracy in ppm
	abstain_ppm:   u64, // honest abstain rate in ppm
	msgs_per_ep:   u64, // exact integer mean messages per episode
	repairs_per_ep:u64, // mean repairs/CRC catches per episode
	digest_xor:    u32, // XOR digest across all episodes in cell
	drc_ok:        bool,
}

GEOM_NAMES := [HFM_NUM_GEOMS]string{
	"G_CHAIN_7", "G_RING_DIR_7", "G_RING_BIDIR_7",
	"G_STAR_BIDIR_7", "G_SERPENT_7",
	"G_SPIDER_MESH_7", "G_BUS_K7",
	"FANO_DIR_14", "FANO_CYCLIC_21", "FANO_BIDIR_28", "FANO_SPARSE_PRUNED_10",
}

LATENT_NAMES := [HFM_NUM_LATENTS]string{
	"L0_VISIBLE", "L1_SHADOW_REV", "L2_EPIMASK_GATE", "L3_HOLO_VEIL", "L4_QUANT_PHASE_VEIL",
}

HABITAT_NAMES := [HFM_NUM_HABITATS]string{
	"H0_CLEAN_SYNC", "H1_NOISY_25", "H2_ABA_FORGET", "H3_MASKED_OCCLUSION", "H4_SCRIBBLE_BURST", "H5_PHASE_INTERF",
}
