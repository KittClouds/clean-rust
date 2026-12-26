package liquitsugi

import qk1 "../../quantsugi-a001/src"
import lst "../../liquid_transducer-a003/src"

// LIQUITSUGI-A001 (L-KINTSUGI · Tile #100):
// Temporal-Axis Phase-Transitioning Living Canvas with Selective Regional Melting,
// Gold-Seam Welding, 8-Slot Vernalis Shelter Bank, Live PALADIN E_8(16) Latch Armor,
// and Hash-Chained Cold-Start Journal.
//
// 100% pure integer Odin: zero floats, zero `do`, zero `/` or `%` in core src/.

SIDE       :: qk1.SIDE       // 32
SIDE_SHIFT :: qk1.SIDE_SHIFT // 5
SIDE_MASK  :: qk1.SIDE_MASK  // 31
CELLS      :: qk1.CELLS      // 1024
WORDS      :: qk1.WORDS      // 16 u64 words = 1024 bits
COLOURS    :: qk1.COLOURS    // 3
MEMBERS    :: qk1.MEMBERS    // 7

LK_SLOTS        :: lst.LST_SLOTS       // 8 sheltered canvases (never overwritten when full)
LK_NO_SLOT      :: lst.LST_NO_SLOT     // 0xFF
LK_LATCH_ON     :: lst.LST_LATCH_ON    // 128 (E_8(16) lattice point)
LK_MAX_JOURNAL  :: 128

// Selective plasticity & dual CUSUM constants lifted directly from lst-a003 into 32x32 tissue.
LK_SUSPECT_BASE :: u8(4)   // net consistent contradictions to melt a cell in clean regime
LK_REFREEZE     :: u8(4)   // consistent fresh observations to weld a melted cell into GOLD_SEAM
LK_DOUBT        :: u8(2)   // local suspicion threshold for quarantine across whole-sheet melt
LK_BROAD        :: int(32) // >= 32 distinct cells in doubt (> 3.1% of sheet) => whole-sheet melt

LK_FAST_ERROR   :: i32(4)
LK_FAST_CALM    :: i32(2)
LK_FAST_ALARM   :: i32(28) // tolerates isolated scratches & 16-cell edits; catches broad regime shifts
LK_SLOW_SLACK   :: i32(2)
LK_SLOW_ALARM   :: i32(2400)
LK_MU_START     :: i32(16) // out of 256 (~6.25% initial baseline)
LK_MU_FLOOR     :: i32(12)

LK_PROBE_TICKS  :: u16(32) // observations scored during a Shelter Bank Vernalis probe
LK_PROBE_MISSES :: u16(5)  // <= 5 misses out of 32 (~15.6%) allows waking A' with noise or 4x4 edit
LK_REARM_TICKS  :: u16(64)

LK_THICKEN_ERR  :: int(10) // <= 10 errors in last 64 ticks -> LIQUID thickens to VISCOUS
LK_FREEZE_ERR   :: int(6)  // <= 6 errors in last 64 ticks -> VISCOUS crystallizes to CRYSTAL
LK_SOFTEN_ERR   :: int(24) // >= 24 errors in last 64 ticks -> VISCOUS softens back to LIQUID

LK_FLAG_UNWITNESSED  :: u8(1 << 0)
LK_FLAG_MISMATCH     :: u8(1 << 1)
LK_FLAG_SHELTER_FULL :: u8(1 << 2)
LK_FLAG_GOLD_SEAM    :: u8(1 << 3)
LK_FLAG_QUARANTINED  :: u8(1 << 4)
LK_FLAG_NOISE_THICK  :: u8(1 << 5)

Lk_Cell_Phase :: enum u8 {
	CRYSTAL     = 0,
	LIQUID      = 1,
	GOLD_SEAM   = 2,
	QUARANTINED = 3,
}

Lk_Sheet_Phase :: enum u8 {
	LIQUID  = 0,
	VISCOUS = 1,
	CRYSTAL = 2,
}

Lk_Event :: enum u8 {
	NONE             = 0,
	LOCAL_MELT       = 1,
	GOLD_SEAM_WELDED = 2,
	MELTED_ABRUPT    = 3,
	MELTED_GRADUAL   = 4,
	VERNALIS_WAKE    = 5,
	THICKENED        = 6,
	CRYSTALLIZED     = 7,
	SOFTENED         = 8,
	LATTICE_REPAIRED = 9,
	LATTICE_REJECTED = 10,
}

Lk_Status :: enum u8 {
	UNSET            = 0,
	CLEAN_CRYSTAL    = 1,
	PLASTIC_UPDATED  = 2,
	PHASE_CHANGED    = 3,
	LATTICE_CLEAN    = 4,
	LATTICE_REPAIRED = 5,
	LATTICE_REJECTED = 6,
}

// 64-byte hash-chained phase-change receipt (1 cache line, matches lst_types.odin discipline).
Lk_Receipt_64 :: struct #align (64) {
	tick:            u64,
	canvas_digest:   u64,
	origin_root:     u64,
	cusum_fast:      i32,
	cusum_slow:      i32,
	mu_q8:           i32,
	cell_idx:        u16,
	gold_seam_count: u16,
	liquid_count:    u16,
	quarantine_cnt:  u16,
	shelter_len:     u8,
	active_shelter:  u8,
	sheet_phase:     Lk_Sheet_Phase,
	event:           Lk_Event,
	status:          Lk_Status,
	flags:           u8,
	melt_bar:        u8,
	viscosity_k:     u8,
	probe_cost:      u32,
	_pad:            u32,
}

#assert(size_of(Lk_Receipt_64) == 64 && align_of(Lk_Receipt_64) == 64)

Lk_Shelter_Slot :: struct {
	rgb:       qk1.Qk_Fano_Picture, // 3,072 B intact 32x32 picture
	known:     [WORDS]u64,          // 128 B witnessed-cell bitset
	digest:    u64,
	born_tick: u64,
	woke_tick: u64,
	wakes:     u32,
	miss:      u16,
	occupied:  bool,
	_pad:      u8,
}

// Sealed journal record: 64 B receipt plus optional shelter snapshot index for cold-start replay.
Lk_Journal_Entry :: struct {
	receipt:       Lk_Receipt_64,
	has_snapshot:  bool,
	snapshot_slot: u8,
	snapshot_rgb:  qk1.Qk_Fano_Picture,
	snapshot_known: [WORDS]u64,
}

Lk_Metrics :: struct {
	ticks:             u64,
	local_melts:       u32,
	gold_seams_welded: u32,
	whole_melts:       u32,
	vernalis_wakes:    u32,
	crystallizations:  u32,
	false_melts_guard: u32,
	shelter_full_hits: u32,
	lattice_repairs:   u32,
	lattice_rejects:   u32,
	mds_heals:         u32,
}

@(private)
lk_mix64 :: #force_inline proc "contextless" (h, word: u64) -> u64 {
	z := (h ~ word) * 0x9E37_79B9_7F4A_7C15
	return z ~ (z >> 29)
}

lk_picture_digest :: proc "contextless" (rgb: ^qk1.Qk_Fano_Picture) -> u64 {
	h := u64(0x4C4B_494E_5453_5547) // "LKINTSUG"
	for c, i in rgb {
		w := u64(c[0]) | (u64(c[1]) << 8) | (u64(c[2]) << 16) | (u64(i) << 24)
		h = lk_mix64(h, w)
	}
	return h
}

lk_receipt_root :: proc "contextless" (r: Lk_Receipt_64, prev_root: u64) -> u64 {
	words := transmute([8]u64)r
	h := prev_root ~ 0x4C4B_3031_5345_414C
	for i in 0 ..< 8 {
		if i == 2 { continue } // skip origin_root field itself
		h = lk_mix64(h, words[i])
	}
	return h
}

lk_receipt_seal :: proc "contextless" (r: ^Lk_Receipt_64, prev_root: u64) {
	r.origin_root = lk_receipt_root(r^, prev_root)
}

lk_receipt_verify :: proc "contextless" (r: Lk_Receipt_64, prev_root: u64) -> bool {
	return r.status != .UNSET && r.origin_root == lk_receipt_root(r, prev_root)
}

lk_mask_get :: #force_inline proc "contextless" (m: ^[WORDS]u64, idx: int) -> bool {
	return (m[idx >> 6] >> uint(idx & 63)) & 1 != 0
}

lk_mask_set :: #force_inline proc "contextless" (m: ^[WORDS]u64, idx: int) {
	m[idx >> 6] |= u64(1) << uint(idx & 63)
}

lk_mask_clear :: #force_inline proc "contextless" (m: ^[WORDS]u64, idx: int) {
	m[idx >> 6] &~= u64(1) << uint(idx & 63)
}

lk_mask_all :: #force_inline proc "contextless" (m: ^[WORDS]u64) {
	for &w in m {
		w = ~u64(0)
	}
}
