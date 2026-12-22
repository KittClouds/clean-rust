package crown_dialectic

// ── Shared Crown–Jester Wire ABI & Sole Bodily Bright Eye V Types ────────────
// Zero floating-point types or arithmetic anywhere in crown_dialectic.
// Specialist bright Ocelli (Eyes I/II/III/VI/VII/VIII) are NEVER imported; they
// exist strictly as scoped, billed, lease-checked capability descriptors.

Crown_Verdict_Kind :: enum u8 {
	Unanimous_Safe_Act      = 0,
	Controlled_Retreat      = 1,
	Invoke_Probe            = 2,
	Soft_Guess_Only         = 3,
	Stay_Blind_Rent_Optimal = 4,
	Refused_Constitutional  = 5,
	Deadline_Breach         = 6,
}

// Bit-identical across Camp I (crown-dialectic-a001) and Camp II (jester-echo-a001).
Echo_Manifest_64 :: struct #align(64) {
	parent_lineage:    u64, // 0..8
	origin_cut:        u64, // 8..16
	return_tick:       u64, // 16..24
	dependency_ref:    u64, // 24..32
	payload_digest:    u64, // 32..40
	ticks_spent:       u32, // 40..44
	warp_generation:   u32, // 44..48
	pool_generation:   u32, // 48..52
	pool_slot:         u8,  // 52
	overflow_slot:     u8,  // 53 (255 = none, 7..13 = 1-to-1 spill slot)
	payload_len:       u16, // 54..56
	harvest_kind_mask: u16, // 56..58
	role_id:           u8,  // 58
	epistemic_tag:     u8,  // 59
	flags:             u32, // 60..64
}

#assert(size_of(Echo_Manifest_64) == 64)
#assert(align_of(Echo_Manifest_64) == 64)
#assert(offset_of(Echo_Manifest_64, payload_digest) == 32)
#assert(offset_of(Echo_Manifest_64, pool_slot) == 52)
#assert(offset_of(Echo_Manifest_64, overflow_slot) == 53)
#assert(offset_of(Echo_Manifest_64, payload_len) == 54)
#assert(offset_of(Echo_Manifest_64, role_id) == 58)
#assert(offset_of(Echo_Manifest_64, flags) == 60)

// Ocelli mounting / spell lease bitmasks (matches ocellus_abi roles).
OCELLUS_BIT_FOLDED    :: u8(1 << 0) // Eye I   — dismissible spell only
OCELLUS_BIT_HORIZON   :: u8(1 << 1) // Eye II  — dismissible spell only
OCELLUS_BIT_WAVEFRONT :: u8(1 << 2) // Eye III — dismissible spell only
OCELLUS_BIT_DARK      :: u8(1 << 3) // Eye IV  — native bodily Dark Eye
OCELLUS_BIT_DIALECTIC :: u8(1 << 4) // Eye V   — sole permanent bodily bright Eye
OCELLUS_BIT_FIBER     :: u8(1 << 5) // Eye VI  — dismissible spell only
OCELLUS_BIT_PHYSICAL  :: u8(1 << 6) // Eye VII — dismissible spell only
OCELLUS_BIT_BIONIC    :: u8(1 << 7) // Eye VIII — dismissible spell only

BODILY_MOUNT_MASK     :: u8(OCELLUS_BIT_DARK | OCELLUS_BIT_DIALECTIC)
SPECIALIST_SPELL_MASK :: u8(0xFF & ~BODILY_MOUNT_MASK)

// Polarity Fence restrictor bits (matches dialectic_ocellus/src/types.odin bits 0..6).
RESTRICTOR_NOT    :: u32(1 << 0)
RESTRICTOR_NEVER  :: u32(1 << 1)
RESTRICTOR_ONLY   :: u32(1 << 2)
RESTRICTOR_UNLESS :: u32(1 << 3)
RESTRICTOR_EXCEPT :: u32(1 << 4)
RESTRICTOR_BEFORE :: u32(1 << 5)
RESTRICTOR_AFTER  :: u32(1 << 6)
RESTRICTOR_ALL    :: u32(0x7F)

// Epistemic / Holonomy / Belnap status constants (zero floats).
EPISTEMIC_FLAT_UNANCHORED :: u8(0)
EPISTEMIC_FLAT_ANCHORED   :: u8(1)
EPISTEMIC_CONTESTED       :: u8(2)
EPISTEMIC_REFUSED         :: u8(3)

POL_POS :: u8(1)
POL_NEG :: u8(2)

Spell_Lease :: struct {
	incarnation:     u32,
	domain_id:       u32,
	warp_gen:        u32,
	affordance_mask: u32,
	spell_bit:       u8,
	active:          u8,
	_pad:            u16,
	ticks_budget:    u32,
}
#assert(size_of(Spell_Lease) == 24)

// Persisted calibration & lease summary inside Crown_Core_State (<= 16 KiB).
Crown_Axis_Entry :: struct {
	axis_packed: u64, // 4 axes x 16 bits packed (hist_cut, strategy_class, risk_mode, domain_class)
	outcome_tag: u32,
	_pad:        u32,
}
#assert(size_of(Crown_Axis_Entry) == 16)

CROWN_MAX_LEASES :: 8
CROWN_MAX_HIST   :: 32

Crown_Core_State :: struct #align(64) {
	incarnation:             u32,
	warp_gen:                u32,
	mounted_mask:            u8,  // MUST equal BODILY_MOUNT_MASK (Eye IV + Eye V only)
	_pad0:                   [3]u8,
	domain_affordance_mask:  u32,
	price_per_thought_tick:  i64,
	price_per_external_act:  i64,
	retreat_reserve_ticks:   i64,
	calibration_score_milli: i64,
	hist_count:              u32,
	_pad1:                   u32,
	leases:                  [CROWN_MAX_LEASES]Spell_Lease,
	diversity_hist:          [CROWN_MAX_HIST]Crown_Axis_Entry,
	total_proposals_checked: u64,
	total_proposals_vetoed:  u64,
}

#assert(size_of(Crown_Core_State) <= 16384)
#assert(align_of(Crown_Core_State) == 64)

crown_default_core :: proc "contextless" (incarnation: u32, warp_gen: u32) -> (st: Crown_Core_State) {
	st.incarnation            = incarnation
	st.warp_gen               = warp_gen
	st.mounted_mask           = BODILY_MOUNT_MASK
	st.domain_affordance_mask = 0x0000_000F
	st.price_per_thought_tick = 1
	st.price_per_external_act = 10
	st.retreat_reserve_ticks  = 1
	st.calibration_score_milli = 950
	return st
}

// Bitwise FNV-1a 64-bit helper for deterministic non-crypto manifest tags.
cd_fnv1a64 :: #force_inline proc "contextless" (data: []u8) -> u64 {
	h: u64 = 0xcbf29ce484222325
	for b in data {
		h ~= u64(b)
		h *= 0x100000001b3
	}
	return h
}
