package tsugi_gauntlet_a001

// Shared 32-byte Vulkan / CPU ABI for Part B: Tsugi-A003 Creature & Transport Gauntlet.
// Pure integer, zero floats, zero `do`, zero `/` or `%`.

TG_NUM_K         :: u32(12)   // 12 creature/transport configs (K0..K11)
TG_NUM_E         :: u32(2)    // E0 clean, E1 noisy-20%
TG_NUM_H         :: u32(8)    // H0..H7 habitats (identical to heph-spaghetti-fano-a006)
TG_NUM_CELLS     :: int(TG_NUM_K * TG_NUM_E * TG_NUM_H) // 192 cells
TG_EPISODES_CELL :: u32(4096) // 192 * 4096 = 786,432 episodes (100.6M ticks!)
TG_TICKS         :: u32(128)
TG_WG_SIZE       :: u32(64)

Tg_Task_32 :: struct {
	cfg_id:   u32,
	noise_id: u32,
	habitat:  u32,
	seed:     u32,
	ticks:    u32,
	_pad0:    u32,
	_pad1:    u32,
	_pad2:    u32,
}
#assert(size_of(Tg_Task_32) == 32)

Tg_Result_32 :: struct {
	correct_all:  u32,
	correct_post: u32,
	switches:     u32,
	wv_vetoes:    u32,
	work_ops:     u32,
	msg_hops:     u32,
	perp_syncs:   u32,
	state_digest: u32,
}
#assert(size_of(Tg_Result_32) == 32)

@(rodata)
TG_CFG_NAMES := [12]string{
	"K00_STORM_SERPENT_A002",
	"K01_CRYSTAL_SERPENT_A002",
	"K02_STORM_SERPENT_A003",
	"K03_CRYSTAL_SERPENT_A003",
	"K04_SWAP_LK3_ON_ECHO",
	"K05_SWAP_ECHO_ON_LK3",
	"K06_TUBULINA_ONLY_RING",
	"K07_AXON_ONLY_CHORDS",
	"K08_SWAP_TUB_ON_AXON",
	"K09_SWAP_AXON_ON_TUB",
	"K10_PERP_TUB_X_AXON",
	"K11_PERP_BINOCULAR_EYE_A003",
}

@(rodata)
TG_HAB_NAMES := [8]string{
	"H0_BASE", "H1_PER", "H2_LAG4", "H3_CTX3",
	"H4_OOD", "H5_NOIS", "H6_LAG", "H7_PAR",
}
