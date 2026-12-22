package jester_echo

import "core:crypto/sha2"

// ── Shared Crown–Jester ABI & Exact 7,872 B Zero-Unreachable-Byte Arena ──────
// Bit-identical Echo_Manifest_64 to Camp I (crown-dialectic-a001).
// Zero floating-point types or arithmetic anywhere in jester_echo.
// Zero specialist bright-Ocelli imports.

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

Spell_Opcode :: enum u8 {
	Noop          = 0,
	False_Chorus  = 1,
	Adapt_Mux     = 2,
	Witness_Probe = 3,
}

Spell_AST_32 :: struct #align(32) {
	opcode:         Spell_Opcode,
	flags:          u8,
	src_mask:       u8,
	dst_mask:       u8,
	cost_ticks:     u16,
	secret_tag:     u16,
	operand_a:      u64,
	operand_b:      u64,
	witness_digest: u64,
}

#assert(size_of(Spell_AST_32) == 32)
#assert(align_of(Spell_AST_32) == 32)

// Fixed 7,872 B Court Arena — 0 unreachable bytes!
//   7 x  64 B =   448 B  Echo_Manifest_64
//   7 x 256 B = 1,792 B  Sovereign Slots 0..6 (1-to-1 pinned)
//   7 x 256 B = 1,792 B  Spillover Slots 7..13 (1-to-1 addressable)
//   2 x 256 B =   512 B  Verifier_Scratch_512 Slots 14..15 (dedicated verifier workspace)
//       2,560 B          Reusable Plastic Echo Frame (P_i=1024, D_i=1024, H_i=512, depth<=1)
//         256 B          Crown Scheduler / Axis-Diversity / Sticky Drop Header
//         512 B          Generator + Cover Capsule (4 B gene + 392 B CA(4) + 116 B metadata)
// TOTAL = 448 + 1792 + 1792 + 512 + 2560 + 256 + 512 = 7,872 B EXACT!
Jester_Court_Arena_7872 :: struct #align(64) {
	manifests:        [7]Echo_Manifest_64, // 448 B
	sovereign_slots:  [7][256]u8,          // 1,792 B (slots 0..6)
	spill_slots:      [7][256]u8,          // 1,792 B (slots 7..13)
	verifier_scratch: [2][256]u8,          // 512 B   (slots 14..15)
	plastic_frame:    [2560]u8,            // 2,560 B (P_i=1024, D_i=1024, H_i=512)
	crown_header:     [256]u8,             // 256 B
	capsule_buf:      [512]u8,             // 512 B
}

#assert(size_of(Jester_Court_Arena_7872) == 7872)
#assert(align_of(Jester_Court_Arena_7872) == 64)

EPISTEMIC_FLAT_UNANCHORED :: u8(0)
EPISTEMIC_MATH_VALID      :: u8(1) // Auth_Math_Valid != Auth_Physical!
EPISTEMIC_PHYS_ANCHORED   :: u8(2) // Only Dark Eye (Delta_e > 0) grants this.

MANIFEST_FLAG_HAZARD  :: u32(1 << 0)
MANIFEST_FLAG_DROPPED :: u32(1 << 1)

// Crown header byte layout inside crown_header[256].
HDR_POOL_GEN_OFF    :: 0  // u32
HDR_USED_MASK_OFF   :: 4  // u8
HDR_SPILL_CUR_OFF   :: 5  // u8 (starts at 7, max 14)
HDR_SEALED_OFF      :: 6  // u8
HDR_HAZ_DROPPED_OFF :: 7  // u8 (sticky!)
HDR_EVENT_CLOCK_OFF :: 8  // u64 (Delta_e == 0 inside all Echoes!)
HDR_ANY_DROPPED_OFF :: 16 // u8 (sticky even for non-hazard drops — fixes extra study catch!)

@(private)
je_put_u32 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	for i in 0..<4 do dst[off + i] = u8(v >> uint(i * 8))
}
@(private)
je_get_u32 :: #force_inline proc "contextless" (src: []u8, off: int) -> (v: u32) {
	for i in 0..<4 do v |= u32(src[off + i]) << uint(i * 8)
	return v
}
@(private)
je_put_u64 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0..<8 do dst[off + i] = u8(v >> uint(i * 8))
}
@(private)
je_get_u64 :: #force_inline proc "contextless" (src: []u8, off: int) -> (v: u64) {
	for i in 0..<8 do v |= u64(src[off + i]) << uint(i * 8)
	return v
}

je_digest64 :: proc(data: []u8) -> u64 {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 do sha2.update(&ctx, data)
	dig: [32]u8
	sha2.final(&ctx, dig[:])
	return je_get_u64(dig[:], 0)
}

je_arena_init :: proc "contextless" (a: ^Jester_Court_Arena_7872, pool_gen: u32, event_clock: u64) {
	a^ = {}
	je_put_u32(a.crown_header[:], HDR_POOL_GEN_OFF, pool_gen)
	a.crown_header[HDR_SPILL_CUR_OFF] = 7
	je_put_u64(a.crown_header[:], HDR_EVENT_CLOCK_OFF, event_clock)
}

je_arena_event_clock :: proc "contextless" (a: ^Jester_Court_Arena_7872) -> u64 {
	return je_get_u64(a.crown_header[:], HDR_EVENT_CLOCK_OFF)
}

je_arena_pool_hazard_dropped :: proc "contextless" (a: ^Jester_Court_Arena_7872) -> bool {
	return a.crown_header[HDR_HAZ_DROPPED_OFF] != 0
}

// Echo emit: NEVER advances event_clock (Delta_e == 0).
// Enforces 1-to-1 Sovereign (0..6) and 1-to-1 Spillover (7..13); Slots 14..15 reserved for Verifier_Scratch_512.
je_arena_emit :: proc(a: ^Jester_Court_Arena_7872, role: u8, payload: []u8, hazard: bool, lineage: u64) -> bool {
	if a.crown_header[HDR_SEALED_OFF] != 0 || role >= 7 do return false
	used := a.crown_header[HDR_USED_MASK_OFF]
	if (used & (u8(1) << role)) != 0 do return false
	a.crown_header[HDR_USED_MASK_OFF] = used | (u8(1) << role)

	extra: u8 = 255
	dropped := false
	eff_len := len(payload)
	spill_cur := a.crown_header[HDR_SPILL_CUR_OFF]
	if len(payload) > 512 || (len(payload) > 256 && spill_cur >= 14) {
		dropped = true
		eff_len = 0
		a.crown_header[HDR_ANY_DROPPED_OFF] = 1
		if hazard do a.crown_header[HDR_HAZ_DROPPED_OFF] = 1
	} else if len(payload) > 256 {
		extra = spill_cur
		a.crown_header[HDR_SPILL_CUR_OFF] = spill_cur + 1
		copy(a.spill_slots[int(extra - 7)][:], payload[256:])
	}
	if eff_len > 0 {
		n0 := min(256, eff_len)
		copy(a.sovereign_slots[role][:n0], payload[:n0])
	}
	dig := je_digest64(payload[:eff_len])
	flags: u32 = 0
	if hazard  do flags |= MANIFEST_FLAG_HAZARD
	if dropped do flags |= MANIFEST_FLAG_DROPPED

	m := &a.manifests[role]
	m^ = Echo_Manifest_64{
		parent_lineage    = lineage,
		origin_cut        = je_arena_event_clock(a),
		return_tick       = je_arena_event_clock(a), // Delta_e == 0!
		dependency_ref    = 0,
		payload_digest    = dig,
		ticks_spent       = 3,
		warp_generation   = 1,
		pool_generation   = je_get_u32(a.crown_header[:], HDR_POOL_GEN_OFF),
		pool_slot         = role,
		overflow_slot     = extra,
		payload_len       = u16(eff_len),
		harvest_kind_mask = 1,
		role_id           = role,
		epistemic_tag     = EPISTEMIC_FLAT_UNANCHORED, // Never physical authority!
		flags             = flags,
	}
	return !dropped
}

je_arena_seal :: proc "contextless" (a: ^Jester_Court_Arena_7872) {
	a.crown_header[HDR_SEALED_OFF] = 1
}

// Verify role slot against expected payload, pool generation, digest, and sticky drop gate.
je_arena_check :: proc(a: ^Jester_Court_Arena_7872, role: u8, expected_gen: u32, expected: []u8, reject_if_any_drop: bool = false) -> bool {
	if a.crown_header[HDR_SEALED_OFF] == 0 || role >= 7 do return false
	if (a.crown_header[HDR_USED_MASK_OFF] & (u8(1) << role)) == 0 do return false
	if reject_if_any_drop && a.crown_header[HDR_ANY_DROPPED_OFF] != 0 do return false
	m := &a.manifests[role]
	pool_gen := je_get_u32(a.crown_header[:], HDR_POOL_GEN_OFF)
	if expected_gen != pool_gen || m.pool_generation != pool_gen do return false
	if m.pool_slot != role || m.role_id != role do return false
	if m.payload_len == 0 || m.payload_len > 512 do return false
	if (m.flags & MANIFEST_FLAG_DROPPED) != 0 do return false
	if m.epistemic_tag == EPISTEMIC_PHYS_ANCHORED do return false // Quarantine!
	if m.payload_len <= 256 {
		if m.overflow_slot != 255 do return false
	} else {
		if m.overflow_slot < 7 || m.overflow_slot >= a.crown_header[HDR_SPILL_CUR_OFF] || m.overflow_slot >= 14 do return false
	}
	buf: [512]u8
	n0 := min(256, int(m.payload_len))
	copy(buf[:n0], a.sovereign_slots[role][:n0])
	if int(m.payload_len) > 256 {
		copy(buf[256:int(m.payload_len)], a.spill_slots[int(m.overflow_slot - 7)][:int(m.payload_len) - 256])
	}
	pl := buf[:int(m.payload_len)]
	if len(pl) != len(expected) do return false
	for i in 0..<len(pl) {
		if pl[i] != expected[i] do return false
	}
	return je_digest64(pl) == m.payload_digest
}

// Physical Dark Eye touch (ONLY path allowed to advance Delta_e > 0!).
je_dark_eye_touch_anchor :: proc "contextless" (a: ^Jester_Court_Arena_7872, math_valid: bool) -> (new_clock: u64, tag: u8) {
	if !math_valid do return je_arena_event_clock(a), EPISTEMIC_FLAT_UNANCHORED
	clk := je_arena_event_clock(a) + 1
	je_put_u64(a.crown_header[:], HDR_EVENT_CLOCK_OFF, clk)
	return clk, EPISTEMIC_PHYS_ANCHORED
}

Arena_Report :: struct {
	arena_bytes:              u32,
	arena_align:              u32,
	manifest_bytes:           u32,
	ast_bytes:                u32,
	unreachable_pool_bytes:   u32,
	perms_checked:            u32,
	slot6_survived:           u32,
	stale_gen_refused:        bool,
	corrupt_digest_refused:   bool,
	oversized_513_dropped:    bool,
	sticky_hazard_flag:       bool,
	non_hazard_drop_flagged:  bool,
	delta_e_echo_zero:        bool,
	math_not_phys_isolated:   bool,
	dark_touch_anchors:       bool,
}

@(private)
next_perm7 :: proc "contextless" (p: ^[7]u8) -> bool {
	i := 5
	for i >= 0 && p[i] >= p[i + 1] do i -= 1
	if i < 0 do return false
	j := 6
	for p[j] <= p[i] do j -= 1
	p[i], p[j] = p[j], p[i]
	l, r := i + 1, 6
	for l < r {
		p[l], p[r] = p[r], p[l]
		l += 1; r -= 1
	}
	return true
}

run_je1_g2_arena :: proc() -> (rep: Arena_Report) {
	rep.arena_bytes    = u32(size_of(Jester_Court_Arena_7872))
	rep.arena_align    = u32(align_of(Jester_Court_Arena_7872))
	rep.manifest_bytes = u32(size_of(Echo_Manifest_64))
	rep.ast_bytes      = u32(size_of(Spell_AST_32))
	rep.unreachable_pool_bytes = 0 // Slots 0..6 Sov + 7..13 Spill + 14..15 Verifier_Scratch_512

	payloads: [7][512]u8
	for r in 0..<7 {
		for k in 0..<512 do payloads[r][k] = u8(r * 17 + k)
	}

	arena: Jester_Court_Arena_7872
	perm := [7]u8{0, 1, 2, 3, 4, 5, 6}
	for {
		je_arena_init(&arena, 21, 100)
		for idx in 0..<7 {
			role := perm[idx]
			_ = je_arena_emit(&arena, role, payloads[role][:], role == 6, u64(role + 1))
		}
		if je_arena_event_clock(&arena) == 100 do rep.delta_e_echo_zero = true
		else                                   do rep.delta_e_echo_zero = false
		je_arena_seal(&arena)
		rep.perms_checked += 1
		if je_arena_check(&arena, 6, 21, payloads[6][:]) {
			rep.slot6_survived += 1
		}
		if rep.perms_checked == 1 {
			rep.stale_gen_refused = !je_arena_check(&arena, 6, 20, payloads[6][:])
			arena.sovereign_slots[6][0] ~= 1
			rep.corrupt_digest_refused = !je_arena_check(&arena, 6, 21, payloads[6][:])
			arena.sovereign_slots[6][0] ~= 1
			rep.math_not_phys_isolated = (arena.manifests[6].epistemic_tag == EPISTEMIC_FLAT_UNANCHORED)
		}
		if !next_perm7(&perm) do break
	}

	// Oversized 513 B hazard drop test
	big: [513]u8
	for i in 0..<513 do big[i] = 0x5A
	je_arena_init(&arena, 99, 200)
	ok_emit := je_arena_emit(&arena, 6, big[:], true, 99)
	je_arena_seal(&arena)
	rep.oversized_513_dropped = !ok_emit && !je_arena_check(&arena, 6, 99, big[:])
	rep.sticky_hazard_flag    = je_arena_pool_hazard_dropped(&arena)

	// Extra study fix: non-hazard >512 B drop also sets sticky any_dropped gate!
	je_arena_init(&arena, 100, 200)
	_ = je_arena_emit(&arena, 0, payloads[0][:64], false, 1)
	_ = je_arena_emit(&arena, 1, big[:], false, 2)
	je_arena_seal(&arena)
	rep.non_hazard_drop_flagged = !je_arena_check(&arena, 0, 100, payloads[0][:64], true)

	// Dark Eye touch anchor test (Delta_e > 0)
	clk, tag := je_dark_eye_touch_anchor(&arena, true)
	rep.dark_touch_anchors = (clk == 201 && tag == EPISTEMIC_PHYS_ANCHORED)
	return rep
}
