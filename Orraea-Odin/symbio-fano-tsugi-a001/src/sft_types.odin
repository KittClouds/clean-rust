package sft_a001

// ============================================================================
// PANTHEON · SYMBIO-FANO-TSUGI-A001 ("The Living Tissue Kitchen-Sink Crucible")
//
// Live read-only coupling of 13 frozen Tile-Tech packages (ZERO edits to any donor):
//   - spider-vs-serpent-a001/src (7 live organs: CAP, WALSH, YGG, HOLO, CREDIT, QST, HOMEOS)
//   - dendrite_axon/src (009):   da.Axon_Live_Bus (graft, detach, send, fence)
//   - axon_tile/src (038):       axt.Axon_Event_64 (CRC32 seal/verify wire packets)
//   - tubulina/src + tubulina-v2/src: tb.Lattice, tb2.log_init/step/repair, tb2.op_route
//   - holotsugi/src:             ht.Eight (64 B self-mending T-law sheet: sow, add, regrow, doubt, recognise)
//   - kintsugi-fano/src:         kf.Sheet (PG(2,2) projective Fano sheet: draw, hurt, doubt, heal, sound)
//   - palindromia/src (060):     pal.Planes, evolve_planes, reverse_planes, pal_retrodict
//
// Zero floats, zero `do`, zero `/` or `%` inside src/*.odin.
// ============================================================================

SFT_MAGIC :: u32(0x5346_5401) // "SFT\x01"

// Exact Fano plane PG(2, 2) / STS(7): 7 projective lines of 3 nodes each!
// Every pair of nodes meets on EXACTLY 1 line; every node lies on EXACTLY 3 lines.
FANO_LINES :: [7][3]int{
	{0, 1, 3},
	{1, 2, 4},
	{2, 3, 5},
	{3, 4, 6},
	{4, 5, 0},
	{5, 6, 1},
	{6, 0, 2},
}

Sft_Receipt_64 :: struct #align(64) {
	magic_ver:        u32,
	act1_sr_beats:    u32,
	act2_crc_caught:  u32,
	act2_grafts:      u32,
	act3_ht_ok:       u32,
	act3_kf_ok:       u32,
	act4_hybrid_ok:   u32,
	act4_tub_ok:      u32,
	act4_tub_refused: u32,
	_pad0:            u32,
	origin_root:      u64,
	reserved:         [16]u8,
}
#assert(size_of(Sft_Receipt_64) == 64 && align_of(Sft_Receipt_64) == 64)

Sft_Act1_Row :: struct {
	seed_label:       string,
	sp_ae:            u64,
	sp_inv_ok:        bool,
	sr_best_order:    string,
	sr_best_ae:       u64,
	sr_worst_order:   string,
	sr_worst_ae:      u64,
	sr_beats_sp_of24: int,
	tot:              u64,
}

Sft_Topo7 :: enum u8 {
	G0_SPARSE_RING    = 0, // 7 directed ring edges (ultra-sparse 1D Symbiogenesis)
	G1_SERPENT_CAUSAL = 1, // Causal 7-stage pipeline WAL->QST->YGG->CRD->HOL->HOM->CAP + inner/outer loops (10 edges)
	G2_SERPENT_ANTI   = 2, // Anti-causal reversed order CAP->HOM->HOL->CRD->YGG->QST->WAL (10 edges)
	G3_FANO_PG22      = 3, // Fano PG(2,2) / STS(7): 7 projective 3-node lines (triadic consensus, 14 msgs/tick!)
	G4_SPIDER_K7      = 4, // Dense all-to-all mesh K_7 (42 directed msgs/tick)
	G5_PLASTIC_AX_TUB = 5, // Live da.Axon_Live_Bus dynamic graft/detach + CRC32 + live tb2 microtubule spine!
}

Sft_Hab7 :: enum u8 {
	T_H1_CHIMERA    = 0, // Simultaneous spatial chimera
	T_H2_COMP_3B    = 1, // Additive 3-basis composition
	T_H3_CASCADE    = 2, // Nonlinear sign-flip cascade
	T_H4_WIRE_STORM = 3, // Additive composition + 12.5% axonal packet bit-flip storm!
}

Sft_Act2_Row :: struct {
	topo:           Sft_Topo7,
	hab:            Sft_Hab7,
	abs_err_sum:    u64,
	near_ok:        u64,
	total:          u64,
	wire_bytes:     u64,
	msgs_sent:      u64,
	crc_caught:     u64,
	wire_corrupted: u64,
	grafts:         u32,
	detaches:       u32,
	tub_repairs:    u32,
}

Sft_Act3_Row :: struct {
	regime:         string,
	trials:         int,
	raw_ok:         int,
	tiny_holo_ok:   int,
	holotsugi_ok:   int,
	holotsugi_det:  int,
	kintsugi_ok:    int,
	kintsugi_sound: int,
}

Sft_Act4_Pal_Row :: struct {
	regime:        string,
	trials:        int,
	raw_ok:        int,
	spatial_ok:    int, // HOLOTSUGI alone
	pal_only_ok:   int, // PALINDROMIA alone
	pal_caught:    int, // corruption detected by time-rewind!
	hybrid_ok:     int, // HOLOTSUGI spatial regrow -> PALINDROMIA time-rewind!
	hybrid_rewind: int, // number of trials where time-rewind rescued spatial failure!
}

Sft_Act4_Tub_Row :: struct {
	regime:       string,
	trials:       int,
	flips_inj:    int,
	repaired_ok:  int,
	refused_ok:   int, // honest refusal (zero silent corruption!)
	silent_wrong: int,
	route_ok:     int,
}

sft_sm64 :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	s^ += 0x9E37_79B9_7F4A_7C15
	z := s^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

sft_chain :: #force_inline proc "contextless" (prev, a, b, c: u64) -> u64 {
	h := prev ~ 0xCBF2_9CE4_8422_2325
	h = (h ~ a) * 0x1000_0000_1B3
	h = (h ~ b) * 0x1000_0000_1B3
	h = (h ~ c) * 0x1000_0000_1B3
	h = (h ~ (h >> 33)) * 0xFF51_AFD7_ED55_8CCD
	h = (h ~ (h >> 33)) * 0xC4CE_B9FE_1A85_EC53
	return h ~ (h >> 33)
}

sft_abs :: #force_inline proc "contextless" (x: i32) -> i32 {
	return -x if x < 0 else x
}
