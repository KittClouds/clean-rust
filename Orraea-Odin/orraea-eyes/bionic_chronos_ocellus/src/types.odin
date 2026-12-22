package bionic_chronos_ocellus

// ============================================================================
// BIONIC-CHRONOS-OCELLUS (Wave 2 Bronze · Chronos-Retina)
// Final Slot (11 / 11) of ocellus_abi_v2 (.Bionic_Chronos = 7)
// Pure-integer frameless event-driven sensory physics:
//   - float_hits == 0 in all core organs (dvs_ttfs, jeffress_bank,
//     microsaccade, looming_ttc).
//   - do_hits == 0 across all package source files.
//   - Zero warm steady-state heap allocations.
//   - Authority: proposed / Qualification: HOLD.
// ============================================================================

JEFFRESS_CHANNELS :: 16
JEFFRESS_SLOTS    :: 2
JEFFRESS_MAX_LAG  :: 10                         // ticks/channel (headroom for tau=8 + jitter)
JEFFRESS_BINS     :: JEFFRESS_MAX_LAG * 4 + 1   // 41 bins at 0.5-tick/ch resolution (center=20)
JEFFRESS_CENTER   :: 20

RETINA_W          :: 8
RETINA_H          :: 8
RETINA_PIXELS     :: RETINA_W * RETINA_H        // 64

EV_FLAG_SACCADE_PHASE :: u8(1 << 0)
EV_FLAG_EFF_CANCELLED :: u8(1 << 1)
EV_FLAG_TTFS_FIRST    :: u8(1 << 2)

MOTION_STASIS        :: u8(0)
MOTION_LATERAL       :: u8(1)
MOTION_LOOMING       :: u8(2)
MOTION_RECEDING      :: u8(3)
MOTION_NOISE_REFUSED :: u8(4)

BELNAP_UNKNOWN   :: u8(0)
BELNAP_TRUE      :: u8(1)
BELNAP_FALSE     :: u8(2)
BELNAP_CONTESTED :: u8(3)

// Frozen zero-padding 16-byte event record.
Chronos_Event_16 :: struct #align(16) {
	timestamp:     u32, // exact integer tick t
	channel_x:     u16, // receptor x coordinate (or 1D index)
	channel_y:     u16, // receptor y coordinate (0 for 1D)
	polarity:      i8,  // +1 ON, -1 OFF, 0 stasis
	flags:         u8,  // b0=saccade_phase, b1=efference_cancelled, b2=ttfs_first
	contrast_q8:   u16, // multiplicative log-symmetric threshold theta_q8
	ref_intensity: u32, // last latched integer intensity I_ref
}
#assert(size_of(Chronos_Event_16) == 16 && align_of(Chronos_Event_16) == 16)

// Frozen zero-padding 32-byte motion verdict record.
Chronos_Motion_32 :: struct #align(16) {
	tau_q8:        i32, // signed sub-tick lag in Q8 (ticks/channel)
	ttc_ticks:     i32, // exact projective Time-To-Contact (-1 if non-looming)
	peak_votes:    u16, // Jeffress 3-bin peak coincidence count
	total_votes:   u16, // total delay-line coincidence votes
	exo_residuals: u16, // non-zero efference-cancelled pixels
	static_edges:  u16, // static edges revealed by micro-saccade
	belnap:        u8,  // 0=Unknown, 1=True, 2=False, 3=Contested
	motion_kind:   u8,  // 0=STASIS, 1=LATERAL, 2=LOOMING, 3=RECEDING, 4=NOISE_REFUSED
	saccade_dir:   u8,  // active efference-copy tag
	pad0:          u8,
	stasis_skips:  u32, // exact zero-work ticks skipped
	epoch_digest:  u64, // deterministic FNV-1a / custody digest
}
#assert(size_of(Chronos_Motion_32) == 32 && align_of(Chronos_Motion_32) == 16)

// Deterministic FNV-1a 64-bit digest (zero float).
chronos_fnv1a_step :: #force_inline proc "contextless" (h: u64, v: u64) -> u64 {
	x := h ~ v
	return x * 0x0000_0100_0000_01b3
}

chronos_fnv1a_init :: #force_inline proc "contextless" () -> u64 {
	return 0xcbf2_9ce4_8422_2325
}
