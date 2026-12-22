package arachne

// ── Track C · ARACHNE-a001 Canonical Types & Shared Plastic_Edge_32 Wire ABI ──
// BIT-IDENTICAL to Track B (SYZYGY-a001) — zero adapter overhead, zero floats!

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

Rim_Portal_16 :: struct {
	local_slot:       u8,  //  0
	flags:            u8,  //  1 (bit 0 = active)
	min_retreat_out:  u16, //  2..4
	obligation_pins:  u32, //  4..8 (live unrecovered tether obligations!)
	cold_tile_digest: u64, //  8..16
}
#assert(size_of(Rim_Portal_16) == 16)

Pareto_Label_8 :: struct {
	c_phys:     u16, // 0..2 (Slot 0 ALWAYS pins strict min c_phys!)
	oppose_sum: u16, // 2..4 (non-canceling Belnap opposition!)
	c_nav:      u32, // 4..8
}
#assert(size_of(Pareto_Label_8) == 8)

Nav_State :: enum u8 {
	Exact          = 0,
	Nav_Unresolved = 1,
}

Web_Node_32 :: struct {
	world_id:       u32, //  0..4
	deg:            u16, //  4..6
	clean_passes:   u16, //  6..8 (reset to 0 on ANY opposition!)
	oppose_count:   u16, //  8..10
	friction_f:     u16, // 10..12
	nav_state:      Nav_State, // 12
	flags:          u8,  // 13 (bit 0 = occupied)
	rim_portal_idx: u8,  // 14 (0xFF = none)
	pad:            u8,  // 15
	retreat_dist:   u32, // 16..20
	last_phys_tick: u32, // 20..24
	reserved:       [8]u8, // 24..32
}
#assert(size_of(Web_Node_32) == 32)

AR_NODE_CAP   :: 32
AR_EDGE_CAP   :: 64
AR_PORTAL_CAP :: 8

Arachne_Core_State :: struct {
	nodes:   [AR_NODE_CAP]Web_Node_32,         // 1,024 B
	edges:   [AR_EDGE_CAP]Plastic_Edge_32,     // 2,048 B
	pareto:  [AR_NODE_CAP][4]Pareto_Label_8,   // 1,024 B
	portals: [AR_PORTAL_CAP]Rim_Portal_16,     //   128 B
	pq_buf:  [64]u32,                          //   256 B
	ledger:  [128]u8,                          //   128 B (tether/stealth + incarnation)
}
#assert(size_of(Arachne_Core_State) == 4608)
#assert(size_of(Arachne_Core_State) <= 32768)

// SplitMix64 deterministic PRNG (zero floats!)
ar_sm64 :: #force_inline proc "contextless" (state: ^u64) -> u64 {
	state^ += 0x9E37_79B9_7F4A_7C15
	z := state^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

// ── Immutable Constitutional Kind Seal & Read-Only c_phys Guard ───────────────
well_floor :: #force_inline proc "contextless" (base_w: u16) -> u16 {
	w := base_w if base_w >= 1 else u16(1)
	f := (w + 3) >> 2 // exact ceil(W_e / 4) -> W=3 floors to 1, never 0!
	return f if f >= 1 else u16(1)
}

silk_reinforce :: proc "contextless" (e: ^Plastic_Edge_32, phys_t: u32, ev: u16) {
	// Preserves e.kind identically; NEVER mutates e.lag_or_cost (c_phys_ub)!
	fl := well_floor(e.base_weight)
	if e.active_weight > fl {
		dec := u16(1)
		e.active_weight = e.active_weight - dec if e.active_weight > fl + dec else fl
	}
	if e.support_count < max(u16) do e.support_count += 1
	e.last_phys_tick = phys_t
	e.last_event_clock = ev
}

silk_inhibit :: proc "contextless" (e: ^Plastic_Edge_32, phys_t: u32, ev: u16) {
	if e.active_weight < e.base_weight do e.active_weight += 1
	if e.oppose_count < max(u16) do e.oppose_count += 1
	e.belnap_state = 3 if e.support_count > 0 else 2
	e.last_phys_tick = phys_t
	e.last_event_clock = ev
}

silk_relax :: proc "contextless" (e: ^Plastic_Edge_32, now_phys_t: u32, t_relax: u32) -> u16 {
	if now_phys_t <= e.last_phys_tick || t_relax == 0 do return e.active_weight
	dt := now_phys_t - e.last_phys_tick
	inc := dt / t_relax
	v := u32(e.active_weight) + inc
	eff := u16(v) if v < u32(e.base_weight) else e.base_weight
	return eff
}

silk_fold :: proc "contextless" (e: ^Plastic_Edge_32) {
	// Read-only fold tag preservation (immutable kind, untouched c_phys)
	_ = e.kind
}

silk_dissolve :: proc "contextless" (e: ^Plastic_Edge_32) -> bool {
	if e.pin_count > 0 do return false
	e.active_weight = e.base_weight
	e.support_count = 0
	return true
}
