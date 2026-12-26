package qst_cold

import qst "../src"
import "core:crypto/sha2"
import "core:encoding/endian"
import "core:mem"

// A snapshot is a run that can be repeated: start and settings, the state reached, every sealed receipt, SHA-256 over
// all of it. Receipts hold their inputs, so loading runs the whole stream again and compares it byte for byte. There is
// no key: this catches damage and patched files, not someone who writes a different but honest run.

HEAD :: 48
STATE :: 280
DIGEST :: 32
FILE_MAGIC :: u64(0x3130_4E53_5453_5131)
VERSION :: u32(1)

#assert(ODIN_ENDIAN == .Little)

Run :: struct {
	mode:  qst.Qst_Mode, // GROVER_CRYO or PARITY_CRYO
	cfg:   qst.Cryo_Config,
	seed:  u64,
	state: qst.Qst_State,
	chain: qst.Qst_Chain,
}

Fault :: enum u8 {
	NONE,
	SIZE,
	DIGEST,
	HEADER,
	RECEIPT,
	STATE,
}

snapshot_bytes :: proc(receipts: int) -> int { return HEAD + STATE + receipts * 64 + DIGEST }

start :: proc(mode: qst.Qst_Mode, cfg: qst.Cryo_Config, seed: u64) -> (r: Run) {
	r = {mode = mode, cfg = cfg, seed = seed, state = qst.state_uniform()}
	word := u64(mode) | u64(cfg.freeze_streak) << 8 | u64(cfg.thaw_suspicion) << 16 | u64(cfg.max_epoch_ticks) << 24 | u64(cfg.mean_diffusion) << 32
	r.chain.root = qst.chain_mix(qst.chain_mix(FILE_MAGIC, seed), word)
	return
}

step :: proc(r: ^Run, mask: u16) -> qst.Qst_Receipt_64 {
	if r.mode == .PARITY_CRYO { return qst.qst_parity_cryo_step(&r.state, &r.chain, r.cfg, mask) }
	return qst.qst_grover_cryo_step(&r.state, &r.chain, r.cfg, mask)
}

@(private)
head_put :: proc(r: ^Run, count: int, out: []u8) {
	mem.zero_slice(out[:HEAD])
	endian.unchecked_put_u64le(out[0:], FILE_MAGIC)
	endian.unchecked_put_u32le(out[8:], VERSION)
	out[12], out[13], out[14], out[15] = u8(r.mode), r.cfg.freeze_streak, r.cfg.thaw_suspicion, r.cfg.max_epoch_ticks
	out[16] = u8(r.cfg.mean_diffusion)
	endian.unchecked_put_u32le(out[20:], u32(count))
	endian.unchecked_put_u64le(out[24:], r.seed)
	endian.unchecked_put_u64le(out[32:], r.chain.root)
	endian.unchecked_put_u64le(out[40:], r.chain.epoch)
}

@(private)
state_put :: proc(s: ^qst.Qst_State, out: []u8) {
	mem.zero_slice(out[:STATE])
	for i in 0 ..< qst.N {
		endian.unchecked_put_u64le(out[i * 8:], u64(s.re[i]))
		endian.unchecked_put_u64le(out[128 + i * 8:], u64(s.im[i]))
	}
	out[256], out[257], out[258], out[259], out[260], out[261] = u8(s.frozen), s.crystal_sym, s.suspicion_u4, s.win_streak, u8(s.prev_best), s.epoch_ticks
}

digest :: proc(image: []u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, image[:len(image) - DIGEST])
	sha2.final(&ctx, image[len(image) - DIGEST:])
}

encode :: proc(r: ^Run, receipts: []qst.Qst_Receipt_64, out: []u8) -> bool {
	if len(out) != snapshot_bytes(len(receipts)) { return false }
	head_put(r, len(receipts), out)
	state_put(&r.state, out[HEAD:])
	copy(out[HEAD + STATE:], mem.slice_to_bytes(receipts))
	digest(out)
	return true
}

// Returns the run ready to go on.
decode :: proc(image: []u8) -> (r: Run, count: int, fault: Fault) {
	if len(image) < snapshot_bytes(0) || (len(image) - snapshot_bytes(0)) % 64 != 0 { return {}, 0, .SIZE }
	sum: [DIGEST]u8
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, image[:len(image) - DIGEST])
	sha2.final(&ctx, sum[:])
	if string(sum[:]) != string(image[len(image) - DIGEST:]) { return {}, 0, .DIGEST }
	count = (len(image) - snapshot_bytes(0)) / 64
	if image[12] > u8(qst.Qst_Mode.PARITY_CRYO) || image[16] > 1 { return {}, 0, .HEADER }
	r = start(qst.Qst_Mode(image[12]), {image[13], image[14], image[15], image[16] == 1}, endian.unchecked_get_u64le(image[24:]))
	for i in 0 ..< count {
		kept := image[HEAD + STATE + i * 64:][:64]
		mask := endian.unchecked_get_u64le(kept[8:])
		if mask > 0xFFFF { return {}, 0, .RECEIPT }
		again := step(&r, u16(mask))
		if string(mem.ptr_to_bytes(&again)) != string(kept) { return {}, 0, .RECEIPT }
	}
	head: [HEAD]u8
	head_put(&r, count, head[:])
	if string(head[:]) != string(image[:HEAD]) { return {}, 0, .HEADER }
	state: [STATE]u8
	state_put(&r.state, state[:])
	if string(state[:]) != string(image[HEAD:][:STATE]) { return {}, 0, .STATE }
	return r, count, .NONE
}
