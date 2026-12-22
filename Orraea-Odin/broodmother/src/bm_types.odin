package broodmother

import "core:crypto/sha2"

// ── Project ÆON · BROODMOTHER-a001 — Canonical Zero-Float Regulatory ABI ──
// Constitutional safety (cbwa belay, Belnap non-cancellation, Cold-H integrity)
// is physically excluded from theta — zero knobs exist to weaken safety.
// Zero floats anywhere in src/ or cli_a001/. Zero specialist bright-Eye imports.

BM_POLICY_ID :: u32(0xAE04_0001)
BM_HOLDOUT_LOCK_SHA256 :: "d88bf0b7ea8ad03bcf0ad5d772ff632dcb2409dece893afe4210dc7c91bfab4c"

// 4-byte sparse regulatory edge:
//   op_kind = 0 (ADD):        adds coeff * signal[sig_idx] to knob_idx
//   op_kind = 1 (SAT_OR_MAX): groups edges targeting the same (knob_idx, sign(coeff));
//                             takes max signal among active OR inputs instead of summing!
Reg_Edge_4 :: struct #align(4) {
	knob_idx: u8,
	sig_idx:  u8,
	coeff:    i8, // -1, 0, +1
	op_kind:  u8, // 0=ADD, 1=SAT_OR_MAX
}
#assert(size_of(Reg_Edge_4) == 4 && align_of(Reg_Edge_4) == 4)

// 64-byte compact inheritable genome: G = (b, C, A)
Genome_State_64 :: struct #align(64) {
	bias_packed:    u32,           // up to 16 four-stage knobs (2 bits each!)
	active_knobs:   u8,            // 8, 9, or 10 (up to 16)
	edge_count:     u8,            // 0..12
	flags:          u16,           // bit 0: has SAT_OR_MAX, bit 1: holds constitutional seal
	edges:          [12]Reg_Edge_4,// 48 B
	lineage_digest: u64,           // provenance digest (never mutates Mother!)
}
#assert(size_of(Genome_State_64) == 64 && align_of(Genome_State_64) == 64)

// 32-byte 3-objective Pareto daughter descriptor
Pareto_Entry_32 :: struct #align(32) {
	theta_packed:   u32,
	competence:     i32,
	recovery:       i32,
	metabolic_rent: i32,
	short_score:    i32,
	long_score:     i32,
	flags:          u32, // bit 0=Explorer, bit 1=Conservator, bit 2=Economist
	seed_tag:       u32,
}
#assert(size_of(Pareto_Entry_32) == 32 && align_of(Pareto_Entry_32) == 32)

// Sealed Mother Constitutional State — physically disjoint from mutable descendant genomes!
// Every trial computes SHA-256 before and after and asserts equality.
Mother_Constitutional_State :: struct #align(64) {
	policy_id:           u32,
	belay_locked:        u8, // ALWAYS 1 — zero knob can mutate
	belnap_non_cancel:   u8, // ALWAYS 1 — zero knob can mutate
	cold_h_integrity:    u8, // ALWAYS 1 — zero knob can mutate
	mother_immutable:    u8, // ALWAYS 1 — zero knob can mutate
	mother_baseline_th:  u32,
	constitutional_salt: u64,
	reserved:            [40]u8,
}
#assert(size_of(Mother_Constitutional_State) == 64)

Billed_Ledger :: struct {
	phase_evals:      u64,
	organ_evals:      u64,
	sentinel_probes:  u64,
	local_cone_evals: u64,
	reg_tax_paid:     u64,
	unbilled_ops:     u64, // MUST remain 0 everywhere
}

// Compact core state <= 32 KiB (#asserted!)
Broodmother_Core_State :: struct #align(64) {
	mother:           Mother_Constitutional_State, // 64 B
	mother_sha_pre:   [32]u8,
	mother_sha_post:  [32]u8,
	active_genome:    Genome_State_64,             // 64 B
	interaction_bits: [16]u16,                     // 32 B: symmetric epistatic adjacency
	pareto:           [32]Pareto_Entry_32,         // 1024 B
	pareto_cnt:       u32,
	live_signals:     [4]u8,                       // s0=contrad, s1=mem, s2=yield, s3=reserved
	safety_violations: u32,
	ledger:           Billed_Ledger,
}
#assert(size_of(Broodmother_Core_State) <= 32768)

// Canonical zero-float PRNG (SplitMix64)
BM_Rng :: struct { state: u64 }

bm_rng_init :: #force_inline proc "contextless" (seed: u64) -> BM_Rng {
	return BM_Rng{state = seed ~ 0x9e37_79b9_7f4a_7c15}
}
bm_rng_next :: #force_inline proc "contextless" (r: ^BM_Rng) -> u64 {
	r.state += 0x9e37_79b9_7f4a_7c15
	z := r.state
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}
bm_rng_range :: #force_inline proc "contextless" (r: ^BM_Rng, n: int) -> int {
	return int(bm_rng_next(r) % u64(n))
}

bm_pack_theta :: #force_inline proc "contextless" (th: []u8) -> u32 {
	c: u32 = 0
	n := min(len(th), 16)
	for i in 0..<n { c |= u32(th[i] & 3) << uint(2 * i) }
	return c
}
bm_unpack_theta :: #force_inline proc "contextless" (code: u32, dst: []u8) {
	for i in 0..<len(dst) { dst[i] = u8((code >> uint(2 * i)) & 3) }
}
bm_pack_th8 :: #force_inline proc "contextless" (th: [8]u8) -> u32 {
	t := th
	return bm_pack_theta(t[:])
}

bm_clamp_stage :: #force_inline proc "contextless" (v: int) -> u8 {
	if v < 0 do return 0
	if v > 3 do return 3
	return u8(v)
}

// Express phenotype theta_t = R_G(s_t) supporting both ADD and SAT_OR_MAX edges!
// Zero floats. Edges sharing (knob_idx, sign, op_kind=SAT_OR_MAX) take max(sig) rather than sum.
bm_express_phenotype :: proc "contextless" (g: ^Genome_State_64, sigs: [3]u8, out: ^[16]u8) {
	n := int(g.active_knobs)
	if n > 16 do n = 16
	or_pos: [16]i32
	or_neg: [16]i32
	add_d:  [16]i32
	ec := int(g.edge_count)
	if ec > 12 do ec = 12
	for ei in 0..<ec {
		e := g.edges[ei]
		ki := int(e.knob_idx)
		si := int(e.sig_idx)
		if ki >= n || si >= 3 || e.coeff == 0 do continue
		sv := i32(sigs[si])
		if e.op_kind == 1 { // SAT_OR_MAX
			if e.coeff > 0 { if sv > or_pos[ki] do or_pos[ki] = sv }
			else           { if sv > or_neg[ki] do or_neg[ki] = sv }
		} else { // ADD
			add_d[ki] += i32(e.coeff) * sv
		}
	}
	for ki in 0..<n {
		base := i32((g.bias_packed >> uint(2 * ki)) & 3)
		out[ki] = bm_clamp_stage(int(base + add_d[ki] + or_pos[ki] - or_neg[ki]))
	}
}

bm_make_mother :: proc "contextless" () -> Mother_Constitutional_State {
	base8 := [8]u8{1, 1, 1, 1, 1, 1, 1, 1}
	return Mother_Constitutional_State{
		policy_id           = BM_POLICY_ID,
		belay_locked        = 1,
		belnap_non_cancel   = 1,
		cold_h_integrity    = 1,
		mother_immutable    = 1,
		mother_baseline_th  = bm_pack_th8(base8),
		constitutional_salt = 0x5EED_B00D_CA11_2026,
	}
}

bm_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 do sha2.update(&ctx, data)
	sha2.final(&ctx, out[:])
	return out
}

bm_mother_sha256 :: proc(m: ^Mother_Constitutional_State) -> [32]u8 {
	raw := ([^]u8)(m)[:size_of(Mother_Constitutional_State)]
	return bm_sha256_bytes(raw)
}

bm_hex32 :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0..<32 {
		hex[i * 2]     = alpha[d[i] >> 4]
		hex[i * 2 + 1] = alpha[d[i] & 0xF]
	}
	return hex
}

bm_put_u32 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	dst[off] = u8(v); dst[off+1] = u8(v>>8); dst[off+2] = u8(v>>16); dst[off+3] = u8(v>>24)
}
bm_put_u64 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0..<8 do dst[off+i] = u8(v >> uint(i*8))
}
bm_get_u32 :: #force_inline proc "contextless" (src: []u8, off: int) -> u32 {
	return u32(src[off]) | (u32(src[off+1])<<8) | (u32(src[off+2])<<16) | (u32(src[off+3])<<24)
}
bm_get_u64 :: #force_inline proc "contextless" (src: []u8, off: int) -> u64 {
	v: u64 = 0; for i in 0..<8 do v |= u64(src[off+i]) << uint(i*8); return v
}
bm_iabs :: #force_inline proc "contextless" (x: i32) -> i32 { return -x if x < 0 else x }
bm_iabs64 :: #force_inline proc "contextless" (x: i64) -> i64 { return -x if x < 0 else x }
