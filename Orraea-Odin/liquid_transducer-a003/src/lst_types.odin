package liquid_transducer

import chr "../../chronocyte/src"

// LST-a003 · Liquid State Transducer (Tile 14), descendant of lst-a002: selective plasticity
//
// One cell is a learned rule from a 6-bit address to one output bit. The caller builds the address from whatever
// the rule should look at (recent symbols, a context bit). The rule moves between three phases:
//   LIQUID   learns fast
//   VISCOUS  consolidates
//   CRYSTAL  is frozen, while a monitor watches for errors
// A crystal can be liquid at single addresses. When one address keeps being wrong, only that address is melted,
// relearned and frozen again. The rule as it was stays in the shelter. Many wrong addresses still melt all of it.
// A crystal that stops fitting is put in the shelter and can be woken again when its regime returns.
// While nothing is frozen, a small readout of the liquid envelope answers instead of the rule if its recent record is
// clearly better. It can follow input older than the address holds.
//
// Integers only, no division, no heap.

Lst_Phase :: enum u8 {
	LIQUID  = 0,
	VISCOUS = 1,
	CRYSTAL = 2,
}

Lst_Event :: enum u8 {
	NONE           = 0,
	THICKENED      = 1, // LIQUID to VISCOUS
	CRYSTALLIZED   = 2, // VISCOUS to CRYSTAL
	MELTED_ABRUPT  = 3, // fast error alarm
	MELTED_GRADUAL = 4, // slow error alarm
	VERNALIS_WAKE  = 5, // a sheltered crystal fitted again
	SOFTENED       = 6, // VISCOUS back to LIQUID: the rule changed before it was frozen
	LOCAL_MELT     = 7, // one address of a crystal became liquid
	LOCAL_FROZEN   = 8, // one address of a crystal froze again, with the old answer or a new one
}

Lst_Plasticity :: enum u8 {
	OFF       = 0, // a crystal melts as a whole or not at all: behaves exactly as lst-a002
	RELEARN   = 1, // single addresses melt, but a rule woken from the shelter comes back whole
	SELECTIVE = 2, // and addresses under suspicion when a crystal melted are not restored with it
}

Lst_Status :: enum u8 {
	UNSET            = 0, // no receipt written yet; a zeroed receipt must not read as clean
	CLEAN_CRYSTAL    = 1, // answered by a frozen rule, nothing written
	PLASTIC_UPDATED  = 2, // the rule learned from this tick's label
	PHASE_CHANGED    = 3, // see event
	PREDICTED_ONLY   = 4, // LIQUID or VISCOUS answer with no label to learn from
	INPUT_HELD       = 5, // out-of-vocabulary input: every state but the clock held still
	LATTICE_CLEAN    = 6, // latches are exactly what was written
	LATTICE_REPAIRED = 7, // latches were disturbed and put back
	LATTICE_REJECTED = 8, // latches are damaged beyond certain repair, left unchanged
}

Lst_Label :: enum u8 {
	NONE = 0,
	ZERO = 1,
	ONE  = 2,
}

LST_OOD       :: u8(0xFF) // any address above 63 is treated the same way
LST_NO_SLOT   :: u8(0xFF)
LST_SLOTS     :: 8
LST_LATCH_ON  :: i32(128) // a multiple of 16, so every legal latch pattern is an E_8(16) lattice point

LST_FLAG_UNWITNESSED  :: u8(1) // this address was never trained: the answer is a guess
LST_FLAG_MISMATCH     :: u8(2) // the label disagreed with the answer
LST_FLAG_SHELTER_FULL :: u8(4) // a crystal melted and could not be kept
LST_FLAG_ENVELOPE     :: u8(8) // the envelope's readout gave this answer, not the rule

// 64 bytes, one cache line
Lst_Receipt_64 :: struct #align(64) {
	active_lut64:   u64, // rule that is in force after this tick
	crystal_known:  u64, // addresses backed by training. In CRYSTAL the others are liquid
	liquid_signs:   u16, // bits 0..7 re < 0, bits 8..15 im < 0
	liquid_active:  u16, // same layout, magnitude at least 32
	latch_signs:    u8,
	latch_held:     u8,
	status:         Lst_Status,
	flags:          u8,  // LST_FLAG_*
	tick_committed: u64, // labelled in-vocabulary ticks so far
	cusum_fast:     i32,
	cusum_slow:     i32,
	mu_q8:          i32,
	probe_cost:     u32, // rule writes plus shelter comparisons this tick; 0 at a frozen address
	phase:          Lst_Phase,
	event:          Lst_Event,
	active_shelter: u8,  // slot of the rule this one was woken from or grew out of, or LST_NO_SLOT
	viscosity_k:    u8,  // 1, 3 or 5: the leak of the fastest lanes
	in_gain:        u16, // 128, 64 or 32
	out_symbol:     u16,
	origin_root:    u64, // 0 until sealed
}
#assert(size_of(Lst_Receipt_64) == 64 && align_of(Lst_Receipt_64) == 64)

Lst_Slot_40 :: struct {
	lut:       u64,
	known:     u64,
	born_tick: u64,
	woke_tick: u64,
	wakes:     u32,
	miss:      u8, // mismatches in the current probe
	_pad:      [3]u8,
}
#assert(size_of(Lst_Slot_40) == 40)

// 640 bytes, ten cache lines
Lst_Cell_640 :: struct #align(64) {
	// line 0: liquid envelope, eight complex pairs with conserved residuals
	re, im, res_re, res_im: [8]i16,
	// line 1: hold latches and clock
	latch:          [8]i16,
	clock:          chr.Chr_Clock_32,
	latch_held:     u8,
	shelter_len:    u8,
	active_shelter: u8,
	phase:          Lst_Phase,
	probe_ticks:    u8, // 24 when no probe is running
	window_len:     u8,
	freeze_wait:    u8, // ticks spent waiting for weak answers before freezing
	rearm_ticks:    u8, // LIQUID ticks since the last probe ended
	journal_root:   u64,
	// line 2: readout
	lut:            u64,
	known:          u64,
	conf:           [32]u8, // 64 4-bit counters: evidence for 1 against 0, or errors against a frozen address
	journal_len:    u64,
	quarantine:     u64, // addresses not to be restored by the next wake
	// line 3: monitor
	errors:         u64, // the rule's last 64 errors, newest in bit 0
	env_errors:     u64, // the envelope readout's, over the same ticks
	fast, slow:     i32,
	mu_q16:         i32, // normal error rate of the frozen rule
	plasticity:     Lst_Plasticity,
	_pad2:          [3]u8,
	env_w:          [16]i16, // readout weights: eight real parts, then eight imaginary
	// lines 4..8
	shelter:        [LST_SLOTS]Lst_Slot_40,
	// line 9
	last:           Lst_Receipt_64,
}
#assert(size_of(Lst_Cell_640) == 640 && align_of(Lst_Cell_640) == 64)

lst_conf_get :: #force_inline proc "contextless" (c: ^[32]u8, i: u8) -> i32 {
	nib := (c[(i >> 1) & 31] >> ((i & 1) << 2)) & 15
	return (i32(nib) ~ 8) - 8
}

lst_conf_set :: #force_inline proc "contextless" (c: ^[32]u8, i: u8, v: i32) {
	sh := (i & 1) << 2
	b := &c[(i >> 1) & 31]
	b^ = (b^ & ~(u8(15) << sh)) | (u8(v & 15) << sh)
}

// Links a receipt to the one before it. Every step is one-to-one in the word it mixes in, so changing any single
// field changes the root. This finds accidents, not attackers; the cold store adds SHA-256.
lst_receipt_root :: proc "contextless" (r: Lst_Receipt_64, prev_root: u64) -> u64 {
	words := transmute([8]u64)r
	h := prev_root ~ 0x4C53542D41303031
	for i in 0..<7 {
		h = (h ~ words[i]) * 0x9E3779B97F4A7C15
		h ~= h >> 29
	}
	return h
}

lst_receipt_seal :: proc "contextless" (r: ^Lst_Receipt_64, prev_root: u64) {
	r.origin_root = lst_receipt_root(r^, prev_root)
}

lst_receipt_verify :: proc "contextless" (r: Lst_Receipt_64, prev_root: u64) -> bool {
	return r.status != .UNSET && r.origin_root == lst_receipt_root(r, prev_root)
}
