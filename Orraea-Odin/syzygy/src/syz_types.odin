package syzygy

// ── Track B · SYZYGY-a001 Canonical Types & Shared Plastic_Edge_32 Wire ABI ───
// BIT-IDENTICAL to Track C (ARACHNE-a001) — zero adapter overhead, zero floats!

Silk_Domain_Kind :: enum u8 {
	Info_Silk = 0,
	Comp_Silk = 1,
	Phys_Silk = 2,
}

Plastic_Edge_32 :: struct #align(32) {
	src_slot:         u8,               //  0: 0..31 (ARACHNE) or 0..63 (SYZYGY)
	dst_slot:         u8,               //  1: target slot / cell
	kind:             Silk_Domain_Kind, //  2: IMMUTABLE constitutional lane tag
	belnap_state:     u8,               //  3: 0=Neither, 1=True, 2=False, 3=Contested
	base_weight:      u16,              //  4..6: W_e (>= 1)
	active_weight:    u16,              //  6..8: m_e in [ceil(W_e / 4), W_e]
	support_count:    u16,              //  8..10: event-clock-gated corroborations
	oppose_count:     u16,              // 10..12: non-canceling opposition / friction
	pin_count:        u16,              // 12..14: Non-Oblivion pin count
	lag_or_cost:      u16,              // 14..16: lag d (SYZYGY) or read-only c_phys_ub (ARACHNE)
	last_phys_tick:   u32,              // 16..20: physical clock t
	last_event_clock: u16,              // 20..22: event clock e
	horizon_verified: u16,              // 22..24: verified stability / wear horizon
	dep_sig_64:       u64,              // 24..32: dependency / guard digest
}
#assert(size_of(Plastic_Edge_32) == 32)
#assert(align_of(Plastic_Edge_32) == 32)

Combiner_Op :: enum u8 {
	XOR       = 0,
	AND       = 1,
	THRESH    = 2,
	LAG_COINC = 3,
}

Algebraic_Cell_32 :: struct {
	pos_trace:   u64,         //  0..8
	neg_trace:   u64,         //  8..16
	val_trace:   u64,         // 16..24
	state:       u8,          // 24
	combiner_op: Combiner_Op, // 25
	flags:       u8,          // 26
	lane:        u8,          // 27
	cell_id:     u16,         // 28..30
	last_event:  u16,         // 30..32
}
#assert(size_of(Algebraic_Cell_32) == 32)

Overlay_Lane :: enum u8 {
	Anchor  = 0, // slots 0..3  (protected Sector A!)
	Working = 1, // slots 4..11 (parallel live Comp_Silk wires!)
	Probe   = 2, // slots 12..15 (transient noise shield!)
}

Plastic_Overlay_Slot_64 :: struct {
	edge:       Plastic_Edge_32, //  0..32
	lane:       Overlay_Lane,    // 32
	rule_kind:  u8,              // 33 (1=R1, 2=R2, 3=R3, 4=R4)
	h0:         u8,              // 34
	h1:         u8,              // 35
	h2:         u8,              // 36
	lag:        u8,              // 37
	active:     u8,              // 38
	pad:        u8,              // 39
	guard_mask: u64,             // 40..48
	hits:       u32,             // 48..52
	misses:     u32,             // 52..56
	last_e:     u32,             // 56..60
	reserved:   u32,             // 60..64
}
#assert(size_of(Plastic_Overlay_Slot_64) == 64)

Four_Clocks_64 :: struct {
	t_phys:        u64, //  0..8: physical time / braking deadlines
	e_event:       u64, //  8..16: admitted external receipts
	tau_thought:   u64, // 16..24: internal thought ticks
	kappa_consol:  u64, // 24..32: persistent consolidation epoch
	last_sync_e:   u64, // 32..40
	witness_count: u32, // 40..44
	pe_writes:     u32, // 44..48
	sigma_x_sum:   i64, // 48..56
	sigma_x_on:    u8,  // 56
	sigma_x_mod:   u8,  // 57
	reserved:      [6]u8, // 58..64
}
#assert(size_of(Four_Clocks_64) == 64)

SYZ_CELL_CAP    :: 64 // 32 Base + 16 Motif W + 16 Plastic P_e
SYZ_WIRE_CAP    :: 64
SYZ_OVERLAY_CAP :: 16 // 4 Anchor + 8 Working + 4 Probe = 1,024 B

Syzygy_Core_State :: struct {
	cells:       [SYZ_CELL_CAP]Algebraic_Cell_32,         // 2,048 B
	wires:       [SYZ_WIRE_CAP]Plastic_Edge_32,           // 2,048 B
	overlay:     [SYZ_OVERLAY_CAP]Plastic_Overlay_Slot_64,// 1,024 B
	digest_ring: [8]u64,                                  //    64 B
	clocks:      Four_Clocks_64,                          //    64 B
	g_col:       [16]u64,                                 //   128 B
	g_lcol:      [16]u64,                                 //   128 B
}
#assert(size_of(Syzygy_Core_State) == 5504)
#assert(size_of(Syzygy_Core_State) <= 32768)

// SplitMix64 deterministic PRNG (zero floats!)
syz_sm64 :: #force_inline proc "contextless" (state: ^u64) -> u64 {
	state^ += 0x9E37_79B9_7F4A_7C15
	z := state^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}
