package lst_qst_vk

// ============================================================================
// LST-QST-VK · Standard Tile ABI for Bit-Exact Vulkan 1.3 Acceleration
// Imports frozen liquid_transducer-a003/src and qst/src strictly read-only.
// Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

import "core:math/bits"
import lst "../../liquid_transducer-a003/src"
import qst "../../qst/src"

LK_MAGIC :: u32(0x4C51_564B) // "LQVK"

Lk_Kernel :: enum u8 {
	LST_A003_BATCH = 0,
	QST_A001_BATCH = 1,
}

Lk_Backend :: enum u8 {
	CPU_ONLY    = 0,
	GPU_VULKAN  = 1,
	PARITY_BOTH = 2,
}

Lk_Status :: enum u8 {
	UNSET           = 0,
	OK_EXACT        = 1,
	FALLBACK_CPU    = 2,
	REFUSED_MISMATCH = 3,
	REFUSED_VK_ERR  = 4,
}

Lk_Receipt_64 :: struct #align(64) {
	items_u64:      u64,
	ticks_u64:      u64,
	mismatches_u64: u64,
	gpu_ns_u64:     u64,
	cpu_ns_u64:     u64,
	origin_root:    u64,
	val_errors_u32: u32,
	kernel:         Lk_Kernel,
	backend:        Lk_Backend,
	status:         Lk_Status,
	flags_u8:       u8,
	state_epoch:    u32,
	magic_u32:      u32,
}
#assert(size_of(Lk_Receipt_64) == 64 && align_of(Lk_Receipt_64) == 64)

// Exact GPU slot mirroring qst/src.Qst_State + Qst_Chain (320 B, align 64).
Qst_Vk_Slot_320 :: struct #align(64) {
	re:          [qst.N]i64, // 0..128
	im:          [qst.N]i64, // 128..256
	packed0:     u32,        // 256: frozen | (crystal_sym << 8) | (suspicion_u4 << 16) | (win_streak << 24)
	prev_best:   i32,        // 260
	epoch_ticks: u32,        // 264
	pad_u:       u32,        // 268
	chain_root:  u64,        // 272
	chain_epoch: u64,        // 280
	pad0:        u64,        // 288
	pad1:        u64,        // 296
	pad2:        u64,        // 304..312 -> align(64) rounds to 320!
}
#assert(size_of(Qst_Vk_Slot_320) == 320 && align_of(Qst_Vk_Slot_320) == 64)
#assert(offset_of(Qst_Vk_Slot_320, re) == 0)
#assert(offset_of(Qst_Vk_Slot_320, im) == 128)
#assert(offset_of(Qst_Vk_Slot_320, packed0) == 256)
#assert(offset_of(Qst_Vk_Slot_320, prev_best) == 260)
#assert(offset_of(Qst_Vk_Slot_320, epoch_ticks) == 264)
#assert(offset_of(Qst_Vk_Slot_320, chain_root) == 272)
#assert(offset_of(Qst_Vk_Slot_320, chain_epoch) == 280)

// Compile-time proofs that shaders/lst_a003_batch.comp byte offsets match frozen Lst_Cell_640 EXACTLY!
#assert(size_of(lst.Lst_Cell_640) == 640 && align_of(lst.Lst_Cell_640) == 64)
#assert(size_of(lst.Lst_Receipt_64) == 64 && align_of(lst.Lst_Receipt_64) == 64)
#assert(size_of(lst.Lst_Slot_40) == 40)
#assert(offset_of(lst.Lst_Cell_640, re) == 0)
#assert(offset_of(lst.Lst_Cell_640, im) == 16)
#assert(offset_of(lst.Lst_Cell_640, res_re) == 32)
#assert(offset_of(lst.Lst_Cell_640, res_im) == 48)
#assert(offset_of(lst.Lst_Cell_640, latch) == 64)
#assert(offset_of(lst.Lst_Cell_640, clock) == 80)
#assert(offset_of(lst.Lst_Cell_640, latch_held) == 112)
#assert(offset_of(lst.Lst_Cell_640, shelter_len) == 113)
#assert(offset_of(lst.Lst_Cell_640, active_shelter) == 114)
#assert(offset_of(lst.Lst_Cell_640, phase) == 115)
#assert(offset_of(lst.Lst_Cell_640, probe_ticks) == 116)
#assert(offset_of(lst.Lst_Cell_640, window_len) == 117)
#assert(offset_of(lst.Lst_Cell_640, freeze_wait) == 118)
#assert(offset_of(lst.Lst_Cell_640, rearm_ticks) == 119)
#assert(offset_of(lst.Lst_Cell_640, journal_root) == 120)
#assert(offset_of(lst.Lst_Cell_640, lut) == 128)
#assert(offset_of(lst.Lst_Cell_640, known) == 136)
#assert(offset_of(lst.Lst_Cell_640, conf) == 144)
#assert(offset_of(lst.Lst_Cell_640, journal_len) == 176)
#assert(offset_of(lst.Lst_Cell_640, quarantine) == 184)
#assert(offset_of(lst.Lst_Cell_640, errors) == 192)
#assert(offset_of(lst.Lst_Cell_640, env_errors) == 200)
#assert(offset_of(lst.Lst_Cell_640, fast) == 208)
#assert(offset_of(lst.Lst_Cell_640, slow) == 212)
#assert(offset_of(lst.Lst_Cell_640, mu_q16) == 216)
#assert(offset_of(lst.Lst_Cell_640, plasticity) == 220)
#assert(offset_of(lst.Lst_Cell_640, env_w) == 224)
#assert(offset_of(lst.Lst_Cell_640, shelter) == 256)
#assert(offset_of(lst.Lst_Cell_640, last) == 576)

// Compile-time proofs for Lst_Receipt_64 fields!
#assert(offset_of(lst.Lst_Receipt_64, active_lut64) == 0)
#assert(offset_of(lst.Lst_Receipt_64, crystal_known) == 8)
#assert(offset_of(lst.Lst_Receipt_64, liquid_signs) == 16)
#assert(offset_of(lst.Lst_Receipt_64, liquid_active) == 18)
#assert(offset_of(lst.Lst_Receipt_64, latch_signs) == 20)
#assert(offset_of(lst.Lst_Receipt_64, latch_held) == 21)
#assert(offset_of(lst.Lst_Receipt_64, status) == 22)
#assert(offset_of(lst.Lst_Receipt_64, flags) == 23)
#assert(offset_of(lst.Lst_Receipt_64, tick_committed) == 24)
#assert(offset_of(lst.Lst_Receipt_64, cusum_fast) == 32)
#assert(offset_of(lst.Lst_Receipt_64, cusum_slow) == 36)
#assert(offset_of(lst.Lst_Receipt_64, mu_q8) == 40)
#assert(offset_of(lst.Lst_Receipt_64, probe_cost) == 44)
#assert(offset_of(lst.Lst_Receipt_64, phase) == 48)
#assert(offset_of(lst.Lst_Receipt_64, event) == 49)
#assert(offset_of(lst.Lst_Receipt_64, active_shelter) == 50)
#assert(offset_of(lst.Lst_Receipt_64, viscosity_k) == 51)
#assert(offset_of(lst.Lst_Receipt_64, in_gain) == 52)
#assert(offset_of(lst.Lst_Receipt_64, out_symbol) == 54)
#assert(offset_of(lst.Lst_Receipt_64, origin_root) == 56)

// Compile-time proofs for Qst_Receipt_64 (64 B)!
#assert(size_of(qst.Qst_Receipt_64) == 64 && align_of(qst.Qst_Receipt_64) == 64)
#assert(offset_of(qst.Qst_Receipt_64, result_u64) == 0)
#assert(offset_of(qst.Qst_Receipt_64, aux_u64) == 8)
#assert(offset_of(qst.Qst_Receipt_64, peak_mag_u64) == 16)
#assert(offset_of(qst.Qst_Receipt_64, norm_sq_u64) == 24)
#assert(offset_of(qst.Qst_Receipt_64, state_epoch) == 32)
#assert(offset_of(qst.Qst_Receipt_64, origin_root) == 40)
#assert(offset_of(qst.Qst_Receipt_64, wht_ops_u32) == 48)
#assert(offset_of(qst.Qst_Receipt_64, emitted_sym_u8) == 52)
#assert(offset_of(qst.Qst_Receipt_64, suspicion_u4_u8) == 53)
#assert(offset_of(qst.Qst_Receipt_64, epoch_ticks_u8) == 54)
#assert(offset_of(qst.Qst_Receipt_64, mode) == 55)
#assert(offset_of(qst.Qst_Receipt_64, status) == 56)
#assert(offset_of(qst.Qst_Receipt_64, flags_u16) == 58)
#assert(offset_of(qst.Qst_Receipt_64, magic_u32) == 60)

qst_pack_slot :: proc "contextless" (s: ^qst.Qst_State, ch: ^qst.Qst_Chain) -> (out: Qst_Vk_Slot_320) {
	out.re = s.re
	out.im = s.im
	fz := u32(1) if s.frozen else u32(0)
	out.packed0 = fz | (u32(s.crystal_sym) << 8) | (u32(s.suspicion_u4) << 16) | (u32(s.win_streak) << 24)
	out.prev_best = i32(s.prev_best)
	out.epoch_ticks = u32(s.epoch_ticks)
	out.chain_root = ch.root
	out.chain_epoch = ch.epoch
	return
}

qst_unpack_slot :: proc "contextless" (sl: ^Qst_Vk_Slot_320) -> (s: qst.Qst_State, ch: qst.Qst_Chain) {
	s.re = sl.re
	s.im = sl.im
	s.frozen = (sl.packed0 & 0xFF) != 0
	s.crystal_sym = u8((sl.packed0 >> 8) & 0xFF)
	s.suspicion_u4 = u8((sl.packed0 >> 16) & 0xFF)
	s.win_streak = u8((sl.packed0 >> 24) & 0xFF)
	s.prev_best = i8(sl.prev_best)
	s.epoch_ticks = u8(sl.epoch_ticks)
	ch.root = sl.chain_root
	ch.epoch = sl.chain_epoch
	return
}

lk_sm64_next :: #force_inline proc "contextless" (state: ^u64) -> u64 {
	state^ += 0x9E37_79B9_7F4A_7C15
	z := state^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

Lk_Chain :: struct {
	root:  u64,
	epoch: u32,
}

lk_mix :: #force_inline proc "contextless" (h, word: u64) -> u64 {
	z := (h ~ word) * 0x9E37_79B9_7F4A_7C15
	z = (z ~ (z >> 32)) * 0xD6E8_FEB8_6659_FD93
	return bits.rotate_left64(z ~ (z >> 29), 23) + 0x632B_E59B_D9B4_E019
}

lk_receipt_emit :: proc "contextless" (
	ch: ^Lk_Chain, kernel: Lk_Kernel, backend: Lk_Backend, status: Lk_Status,
	items, ticks, mismatches, gpu_ns, cpu_ns: u64, val_errors: u32, flags: u8 = 0,
) -> (r: Lk_Receipt_64) {
	ch.epoch += 1
	r = Lk_Receipt_64{
		items_u64      = items,
		ticks_u64      = ticks,
		mismatches_u64 = mismatches,
		gpu_ns_u64     = gpu_ns,
		cpu_ns_u64     = cpu_ns,
		val_errors_u32 = val_errors,
		kernel         = kernel,
		backend        = backend,
		status         = status,
		flags_u8       = flags,
		state_epoch    = ch.epoch,
		magic_u32      = LK_MAGIC,
	}
	h := lk_mix(ch.root, r.items_u64)
	h = lk_mix(h, r.ticks_u64)
	h = lk_mix(h, r.mismatches_u64)
	h = lk_mix(h, r.gpu_ns_u64)
	h = lk_mix(h, r.cpu_ns_u64)
	h = lk_mix(h, u64(r.val_errors_u32) | u64(r.kernel) << 32 | u64(r.backend) << 40 | u64(r.status) << 48 | u64(r.flags_u8) << 56)
	h = lk_mix(h, u64(r.state_epoch) | u64(r.magic_u32) << 32)
	r.origin_root = h
	ch.root = h
	return
}

// Inspectable CPU/GPU dispatch policy (mirrors hephaestus H09)
lk_select_backend :: proc "contextless" (
	req: Lk_Backend, gpu_ok: bool, items: u64, ticks: u64, kernel: Lk_Kernel,
) -> (chosen: Lk_Backend, fallback: bool) {
	if req == .CPU_ONLY { return .CPU_ONLY, false }
	if !gpu_ok { return .CPU_ONLY, true }
	if req == .GPU_VULKAN || req == .PARITY_BOTH { return req, false }
	// Default work threshold
	work := items * ticks
	thr: u64 = 32768 if kernel == .LST_A003_BATCH else 16384
	if work >= thr { return .GPU_VULKAN, false }
	return .CPU_ONLY, false
}
