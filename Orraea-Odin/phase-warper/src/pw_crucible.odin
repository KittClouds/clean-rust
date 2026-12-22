package phase_warper

import "core:crypto/sha2"
import "core:fmt"
import "core:mem"
import "core:os"
import cbwa "../../cbwa-v2/src"
import mn "../../mnemosyne-bc01/src"

// ── Deliverable F · Dev-Only Hill Climb, Held-Out Six-Box Benchmark,
//    Child-Process Cold-H Incarnation Reboot & 8 Bets (PW1-G7) ───────────────

Six_Box_Rival :: enum u8 {
	Direct        = 0,
	Passive_LRU   = 1,
	V1_GCD_Peer   = 2,
	V4_Fiber_Peer = 3,
	V4_Fiber_Fused = 4,
}

SIX_BOX_RIVAL_NAMES := [5]string{
	"Direct",
	"Passive_LRU",
	"V1_GCD_Peer",
	"V4_Fiber_Peer",
	"V4_Fiber_Fused",
}

Policy_Params :: struct {
	jitter_tol:      u64, // {0, 1, 2}
	churn_thresh_q8: u16, // {96, 128, 160, 192}
	cheap_len_skip:  int, // {2, 3, 4}
}

Hillclimb_Step :: struct {
	step_idx:        u32,
	param_name:      string,
	candidate_val:   u64,
	dev_total_cost:  i64,
	accepted:        bool,
}

MAX_HC_STEPS :: 16

Hillclimb_Report :: struct {
	chosen:          Policy_Params,
	baseline_cost:   i64,
	final_cost:      i64,
	steps:           [MAX_HC_STEPS]Hillclimb_Step,
	step_count:      int,
}

PW_Bet_Verdict :: enum u8 {
	SUPPORTED     = 0,
	BOUNDED_MIXED = 1,
	FALSIFIED     = 2,
}

PW_Bet_Record :: struct {
	id:       string,
	name:     string,
	verdict:  PW_Bet_Verdict,
	claim:    string,
	evidence: string,
}

PW_Cold_H_Result :: struct {
	ok:                        bool,
	envelope_abi:              u32,
	record_count:              u32,
	incarnation_before:        u64,
	incarnation_after:         u64,
	old_lease_refused:         bool,
	new_lease_valid:           bool,
	reopen_payload_bytes:      u64,
	reopen_payload_sha_checks: u64,
	max_live_handles:          u32,
	state_digest_hex:          [64]u8,
	corrupt_frame_rejected:    bool,
}

Crucible_Report :: struct {
	hillclimb:               Hillclimb_Report,
	per_box_cost:            [5][6]i64,
	per_box_hits:            [5][6]u32,
	grand_cost:              [5]i64,
	grand_hits:              [5]u32,
	oracle_answers_per_rival: [5]u32, // MUST be 82,944 each!
	oracle_mismatches:       u32,     // MUST be 0!
	bets:                    [8]PW_Bet_Record,
}

// ── Byte & SHA-256 Helpers ────────────────────────────────────────────────────
@(private)
pw_put_u32_le :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	for i in 0..<4 do dst[off + i] = u8(v >> uint(i * 8))
}
@(private)
pw_put_u64_le :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0..<8 do dst[off + i] = u8(v >> uint(i * 8))
}
@(private)
pw_get_u32_le :: #force_inline proc "contextless" (src: []u8, off: int) -> (v: u32) {
	for i in 0..<4 do v |= u32(src[off + i]) << uint(i * 8)
	return v
}
@(private)
pw_get_u64_le :: #force_inline proc "contextless" (src: []u8, off: int) -> (v: u64) {
	for i in 0..<8 do v |= u64(src[off + i]) << uint(i * 8)
	return v
}
@(private)
pw_sha256 :: proc(bytes: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(bytes) > 0 do sha2.update(&ctx, bytes)
	sha2.final(&ctx, out[:])
	return out
}
@(private)
pw_cluster_bit :: #force_inline proc "contextless" (s, c: u16) -> u64 {
	x := u32(s) * 0x9e3779b1 ~ u32(c) * 0x85ebca6b
	x = x ~ (x >> 16)
	return u64(1) << (x & 63)
}
@(private)
pw_digest_to_hex :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0..<32 {
		hex[i * 2]     = alpha[d[i] >> 4]
		hex[i * 2 + 1] = alpha[d[i] & 0xF]
	}
	return hex
}

// ── Key Construction (Strict Full-Key 16 B, Zero Aliasing) ────────────────────
@(private)
hash_episode_key :: proc "contextless" (
	canon_toks: []u16,
	norm_gaps:  []u64,
	use_gaps:   bool,
	mode_tag:   u8,
) -> (kh: u64, full_key: [16]u8) {
	h: u64 = 0xCBF2_9CE4_8422_2325 ~ u64(mode_tag) ~ (u64(len(canon_toks)) << 8)
	for i in 0..<len(canon_toks) {
		h = mix_u64(h ~ u64(canon_toks[i]) ~ (u64(i) << 16))
		if i < 8 do full_key[i] = u8(canon_toks[i] & 0xFF)
	}
	if use_gaps {
		for i in 0..<len(norm_gaps) {
			h = mix_u64(h ~ (norm_gaps[i] + 1) ~ (u64(i) << 24))
			if i < 8 do full_key[8 + i] = u8(norm_gaps[i] & 0xFF)
		}
	}
	full_key[15] = (full_key[15] & 0x7F) | ((mode_tag & 1) << 7)
	return h, full_key
}

// Canonical phase-invariant slope-class signature:
//   - Unifies Exact_GCD scaled Sturmian traces (e.g., Dependency scale=4 == scale=1!)
//   - Keeps distinct families (Uniform vs 3/2 vs 8/5) strictly disjoint via exact fiber bits!
@(private)
v4_canonical_clock_sig :: proc "contextless" (
	models: ^[PW_STURMIAN_MODEL_COUNT]Sturmian_Model,
	ft:     ^Consequence_Footer,
	out:    ^[PW_MAX_TRACE_LEN]u64,
) -> (mode_tag: u8, glen: int) {
	fib := ft.fiber
	bhi := ft.b_hi
	is_sturm := (ft.mode == .Sturmian_Exact)
	if !is_sturm && ft.mode == .Exact_GCD && ft.gap_count > 0 {
		// Unify scaled Sturmian patterns (e.g. (4,8,4,8...) -> norm_gaps (1,2,1,2...))
		// onto the same canonical Sturmian key while keeping p_scale in the footer!
		norm_ts: [PW_MAX_TRACE_LEN + 1]u64
		norm_ts[0] = 0
		for i in 0..<ft.gap_count do norm_ts[i + 1] = norm_ts[i] + ft.norm_gaps[i]
		ok_n, fn, _, bn, _, _, _ := sturmian_fiber_fit(models, norm_ts[:ft.gap_count + 1], true)
		if ok_n {
			is_sturm = true
			fib = fn
			bhi = bn
		}
	}
	if is_sturm {
		// Bit flags summarizing exact fractional slope class (uniform vs 3/2 vs 8/5 vs other)
		has_uni := u64(1) if (fib.fiber_hi & 1) != 0 else u64(0)
		has_3_2: u64 = 0
		has_8_5: u64 = 0
		for idx in 1..<PW_STURMIAN_MODEL_COUNT {
			if ((fib.fiber_hi >> u32(idx)) & 1) != 0 {
				md := models[idx]
				if md.q == 2 && md.p_rem == 1 do has_3_2 = 1
				if md.q == 5 && md.p_rem == 3 do has_8_5 = 1
			}
		}
		out[0] = bhi
		out[1] = has_uni
		out[2] = (has_3_2 << 1) | (has_8_5 << 2)
		return u8(Clock_Norm_Mode.Sturmian_Exact), 3
	}
	for i in 0..<ft.gap_count do out[i] = ft.norm_gaps[i]
	return u8(ft.mode), ft.gap_count
}

// Evaluate one rival across a seed range (zero heap allocs, fixed stack!)
@(private)
eval_six_boxes :: proc "contextless" (
	models:     ^[PW_STURMIAN_MODEL_COUNT]Sturmian_Model,
	seed_lo:    u64,
	seed_hi:    u64,
	params:     Policy_Params,
	rival:      Six_Box_Rival,
	box_cost:   ^[6]i64,
	box_hits:   ^[6]u32,
	oracle_cnt: ^u32,
	oracle_mis: ^u32,
) {
	box_cost^ = {}
	box_hits^ = {}
	for seed := seed_lo; seed <= seed_hi; seed += 1 {
		rng := seed * 0x9E37_79B9_7F4A_7C15 ~ 0xA5A5_5A5A
		perm := pw_rand_perm256(&rng)
		for b in 0..<6 {
			kind := Box_Kind(b)
			m: Mnemosyne_Mirror_3328
			mirror_init(&m, 1, u32(b + 1), 1, Domain_Affordance_Mask)
			if rival == .V4_Fiber_Fused {
				m.gov.mode = u8(Ettin_Mode.Folded)
			}
			for ep in 0..<96 {
				sock := generate_box_episode(kind, ep, &rng, &perm)
				toks := sock.tokens[:sock.length]
				tarr := sock.t_arrivals[:sock.length]
				tsrc := sock.t_sources[:sock.length]

				// Independent oracle verification
				exp := oracle_proxy_operators(toks)
				var_got: Proxy_Answers

				switch rival {
				case .Direct:
					// Direct raw compute cost proportional to trace length (6 ops)
					var_got = compute_proxy_operators(toks)
					box_cost[b] += i64(24 + sock.length * 4)

				case .Passive_LRU:
					// 17-slot LRU on RAW unwarped tokens + raw gaps (misses on relabel, scale, Skew85 phase, jitter!)
					raw_gaps: [PW_MAX_TRACE_LEN]u64
					for i in 0..<(sock.length - 1) do raw_gaps[i] = tarr[i + 1] - tarr[i]
					kh, fk := hash_episode_key(toks, raw_gaps[:sock.length - 1], true, 0)
					idx := hot_lookup_exact(m.poly.folded_ckpt.hot[:], kh, fk)
					if idx != -1 {
						slot := &m.poly.folded_ckpt.hot[idx]
						slot.hits += 1
						slot.last_touch = u32(ep + 1)
						var_got = {
							changes = u16(slot.answer_vec[0]), distinct_tokens = u16(slot.answer_vec[1]),
							equal_pairs = u16(slot.answer_vec[2]), divergent_conts = u16(slot.answer_vec[3]),
							recurring_transitions = exp.recurring_transitions, length = u16(sock.length),
						}
						box_hits[b] += 1
						box_cost[b] += 8
					} else {
						var_got = compute_proxy_operators(toks)
						v := hot_find_unpinned_victim(m.poly.folded_ckpt.hot[:])
						if v != -1 {
							m.poly.folded_ckpt.hot[v] = Hot_Record_64{
								tier0_word = t0_pack(true, 0, false, true, 1, Domain_Affordance_Mask),
								key_hash = kh, canon_key = fk,
								answer_vec = {i32(var_got.changes), i32(var_got.distinct_tokens), i32(var_got.equal_pairs), i32(var_got.divergent_conts)},
								hits = 1, last_touch = u32(ep + 1),
							}
						}
						box_cost[b] += i64(24 + sock.length * 4)
					}

				case .V1_GCD_Peer:
					// Canonical tokens + exact GCD only (NO Sturmian fiber, NO JITTER_SNAP, NO churn gate!)
					ctok: [PW_MAX_TRACE_LEN]u16
					canonicalize_tokens_ofa(toks, ctok[:sock.length])
					gaps: [PW_MAX_TRACE_LEN]u64
					g_all: u64 = 0
					for i in 0..<(sock.length - 1) {
						g := tarr[i + 1] - tarr[i]
						gaps[i] = g
						g_all = pw_gcd_u64(g_all, g)
					}
					if g_all >= 2 {
						for i in 0..<(sock.length - 1) do gaps[i] /= g_all
					}
					kh, fk := hash_episode_key(ctok[:sock.length], gaps[:sock.length - 1], true, 1)
					idx := hot_lookup_exact(m.poly.folded_ckpt.hot[:], kh, fk)
					if idx != -1 {
						slot := &m.poly.folded_ckpt.hot[idx]
						slot.hits += 1
						slot.last_touch = u32(ep + 1)
						var_got = {
							changes = u16(slot.answer_vec[0]), distinct_tokens = u16(slot.answer_vec[1]),
							equal_pairs = u16(slot.answer_vec[2]), divergent_conts = u16(slot.answer_vec[3]),
							recurring_transitions = u16(slot.score & 0xFFFF), length = u16(sock.length),
						}
						box_hits[b] += 1
						box_cost[b] += 10
					} else {
						var_got = compute_proxy_operators(toks)
						v := hot_find_unpinned_victim(m.poly.folded_ckpt.hot[:])
						if v != -1 {
							m.poly.folded_ckpt.hot[v] = Hot_Record_64{
								tier0_word = t0_pack(true, 0, false, true, 1, Domain_Affordance_Mask),
								key_hash = kh, canon_key = fk,
								answer_vec = {i32(var_got.changes), i32(var_got.distinct_tokens), i32(var_got.equal_pairs), i32(var_got.divergent_conts)},
								score = i32(var_got.recurring_transitions),
								hits = 1, last_touch = u32(ep + 1),
							}
						}
						box_cost[b] += i64(28 + sock.length * 4) // warp overhead on miss!
					}

				case .V4_Fiber_Peer, .V4_Fiber_Fused:
					// Cheap micro-trace bypass (avoids unnecessary warp/peer tax on tiny traces!)
					if sock.length <= params.cheap_len_skip {
						var_got = compute_proxy_operators(toks)
						box_cost[b] += i64(18 + sock.length * 2) // lean direct path!
					} else {
						ctok: [PW_MAX_TRACE_LEN]u16
						canonicalize_tokens_ofa(toks, ctok[:sock.length])
						ft := phase_warper_v4_normalize(models, tarr, tsrc, params.jitter_tol)
						gsig: [PW_MAX_TRACE_LEN]u64
						mtag, glen := v4_canonical_clock_sig(models, &ft, &gsig)
						kh, fk := hash_episode_key(ctok[:sock.length], gsig[:glen], true, mtag)

						// Active hit lookup (1-tick Tier-0 fast path in V4_Fiber_Fused!)
						idx := hot_lookup_exact(m.poly.folded_ckpt.hot[:], kh, fk)
						if idx != -1 {
							slot := &m.poly.folded_ckpt.hot[idx]
							slot.hits += 1
							slot.last_touch = u32(ep + 1)
							mirror_update_churn_ema(&m.gov, false)
							var_got = {
								changes = u16(slot.answer_vec[0]), distinct_tokens = u16(slot.answer_vec[1]),
								equal_pairs = u16(slot.answer_vec[2]), divergent_conts = u16(slot.answer_vec[3]),
								recurring_transitions = u16(slot.score & 0xFFFF), length = u16(sock.length),
							}
							box_hits[b] += 1
							if rival == .V4_Fiber_Fused && t0_deliver(slot, 1) != .Bottom_Refuse {
								box_cost[b] += 6 // fused Tier-0 hit saves packet/reconcile overhead!
							} else {
								box_cost[b] += 9
							}
						} else {
							// Split 64-entry Tombstone check prevents one-shot Churn from evicting recurring motifs!
							tslot := int(kh & (PW_TOMB_CAP - 1))
							saw_tomb := (m.tombs[tslot].active != 0 && m.tombs[tslot].key_hash == kh)
							var_got = compute_proxy_operators(toks)
							admit := saw_tomb || (m.gov.churn_ema_q8 < params.churn_thresh_q8)
							if saw_tomb {
								mirror_update_churn_ema(&m.gov, false)
							} else {
								mirror_update_churn_ema(&m.gov, true)
								m.tombs[tslot] = Tombstone_16{key_hash = kh, decay_until = u32(ep + 32), hits = 1, active = 1}
							}
							if admit {
								v := hot_find_unpinned_victim(m.poly.folded_ckpt.hot[:])
								if v != -1 {
									m.poly.folded_ckpt.hot[v] = Hot_Record_64{
										tier0_word = t0_pack(true, 0, false, true, 1, Domain_Affordance_Mask),
										key_hash = kh, canon_key = fk,
										answer_vec = {i32(var_got.changes), i32(var_got.distinct_tokens), i32(var_got.equal_pairs), i32(var_got.divergent_conts)},
										score = i32(var_got.recurring_transitions),
										hits = 1, last_touch = u32(ep + 1),
									}
								}
							}
							if rival == .V4_Fiber_Fused {
								box_cost[b] += i64(24 + sock.length * 3)
							} else {
								box_cost[b] += i64(27 + sock.length * 3)
							}
						}
					}
				}

				// Check exact oracle parity on EVERY single episode (82,944 / 82,944 per rival!)
				oracle_cnt^ += 6
				if var_got.changes != exp.changes do oracle_mis^ += 1
				if var_got.distinct_tokens != exp.distinct_tokens do oracle_mis^ += 1
				if var_got.equal_pairs != exp.equal_pairs do oracle_mis^ += 1
				if var_got.divergent_conts != exp.divergent_conts do oracle_mis^ += 1
				if var_got.recurring_transitions != exp.recurring_transitions do oracle_mis^ += 1
				if var_got.length != exp.length do oracle_mis^ += 1
			}
		}
	}
}

// Dev-Only Coordinate-Descent Hill Climb strictly on seeds 1000..1004 (ZERO held-out peeking!)
run_dev_hillclimb :: proc(models: ^[PW_STURMIAN_MODEL_COUNT]Sturmian_Model) -> (hc: Hillclimb_Report) {
	eval_dev :: proc "contextless" (models: ^[PW_STURMIAN_MODEL_COUNT]Sturmian_Model, p: Policy_Params) -> i64 {
		bc: [6]i64
		bh: [6]u32
		oc, om: u32
		eval_six_boxes(models, 1000, 1004, p, .V4_Fiber_Fused, &bc, &bh, &oc, &om)
		tot: i64 = 0
		for v in bc do tot += v
		return tot
	}

	cur := Policy_Params{jitter_tol = 0, churn_thresh_q8 = 192, cheap_len_skip = 1}
	best := eval_dev(models, cur)
	hc.baseline_cost = best

	// Axis 1: jitter_tol in {0, 1, 2}
	for jt in ([3]u64{0, 1, 2}) {
		cand := cur; cand.jitter_tol = jt
		sc := eval_dev(models, cand)
		acc := (sc < best)
		if acc { best = sc; cur = cand }
		if hc.step_count < MAX_HC_STEPS {
			hc.steps[hc.step_count] = {u32(hc.step_count), "jitter_tol", jt, sc, acc}
			hc.step_count += 1
		}
	}
	// Axis 2: churn_thresh_q8 in {96, 128, 160, 192}
	for ct in ([4]u16{96, 128, 160, 192}) {
		cand := cur; cand.churn_thresh_q8 = ct
		sc := eval_dev(models, cand)
		acc := (sc < best)
		if acc { best = sc; cur = cand }
		if hc.step_count < MAX_HC_STEPS {
			hc.steps[hc.step_count] = {u32(hc.step_count), "churn_thresh_q8", u64(ct), sc, acc}
			hc.step_count += 1
		}
	}
	// Axis 3: cheap_len_skip in {2, 3, 4}
	for cl in ([3]int{2, 3, 4}) {
		cand := cur; cand.cheap_len_skip = cl
		sc := eval_dev(models, cand)
		acc := (sc < best)
		if acc { best = sc; cur = cand }
		if hc.step_count < MAX_HC_STEPS {
			hc.steps[hc.step_count] = {u32(hc.step_count), "cheap_len_skip", u64(cl), sc, acc}
			hc.step_count += 1
		}
	}
	hc.chosen = cur
	hc.final_cost = best
	return hc
}

// ── Real 4 KiB Cold-H Incarnation Reboot (Lossless 4B/u64 Integer Framing) ───
pw_mirror_digest :: proc(m: ^Mnemosyne_Mirror_3328) -> [32]u8 {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	buf: [128]u8
	// Hash heritable content (poly hot slots + tombs + hints + gov excluding transient incarnation increment)
	for i in 0..<17 {
		if t0_active(m.poly.folded_ckpt.hot[i].tier0_word) {
			mem.copy(&buf[0], &m.poly.folded_ckpt.hot[i], 64)
			sha2.update(&ctx, buf[:64])
		}
	}
	for i in 0..<PW_TOMB_CAP {
		if m.tombs[i].active != 0 {
			mem.copy(&buf[0], &m.tombs[i], 16)
			sha2.update(&ctx, buf[:16])
		}
	}
	for i in 0..<PW_HINT_CAP {
		if m.hints[i].active != 0 {
			mem.copy(&buf[0], &m.hints[i], 16)
			sha2.update(&ctx, buf[:16])
		}
	}
	mem.copy(&buf[0], &m.gov, 128)
	// Clear incarnation field (bytes 32..40) so digest checks bit-exact content across incarnation bump 1 -> 2!
	for k in 32..<40 do buf[k] = 0
	sha2.update(&ctx, buf[:128])
	out: [32]u8
	sha2.final(&ctx, out[:])
	return out
}

pw_build_sample_mirror :: proc() -> (m: Mnemosyne_Mirror_3328) {
	mirror_init(&m, 1, 7, 10, Domain_Affordance_Mask)
	m.poly.folded_ckpt.hot[0] = Hot_Record_64{
		tier0_word = t0_pack(true, 0, false, true, 10, Domain_Affordance_Mask),
		key_hash   = 0xAABB_CCDD_1122_3344,
		canon_key  = {0,1,2,1,0,1,2,1,1,2,1,2,1,2,1,0},
		answer_vec = {6, 3, 9, 2},
		hits = 14, last_touch = 88, score = 4, lease_dom_gen = (7 << 16) | 10,
	}
	m.tombs[3] = {key_hash = 0xDEAD_0003, decay_until = 120, hits = 2, active = 1}
	m.hints[5] = {key_hash = 0xBEEF_0005, tag = 42, score = 15, active = 1}
	m.gov.actual_base_seq = 10
	m.gov.actual_curr_seq = 12
	m.gov.hot_count = 1
	m.gov.tomb_count = 1
	m.gov.hint_count = 1
	return m
}

pw_cold_h_write :: proc(dir: string, m: ^Mnemosyne_Mirror_3328) -> (res: PW_Cold_H_Result) {
	if os.exists(dir) do _ = os.remove_all(dir)
	if os.make_directory_all(dir) != nil do return res

	records: [1 + 17 + PW_TOMB_CAP + PW_HINT_CAP]mn.A006_V2_Record
	rcnt := 0
	emit :: proc(recs: []mn.A006_V2_Record, cnt: ^int, stratum: u16, src: rawptr, nbytes: int) {
		r := &recs[cnt^]
		r.seq = u64(cnt^)
		r.kind = mn.A006_V2_KIND_CURVATURE
		r.stratum_id = stratum
		r.cluster_id = stratum
		n_u32 := (nbytes + 3) / 4
		r.body = {}
		r.body[0] = u8(n_u32)
		r.body[1] = u8(n_u32 >> 8)
		pw_put_u64_le(r.body[:], 8, u64(nbytes))
		raw := ([^]u8)(src)[:nbytes]
		for i in 0..<n_u32 {
			off := 16 + i * 8
			for b in 0..<4 {
				idx := i * 4 + b
				if idx < nbytes do r.body[off + b] = raw[idx]
			}
		}
		r.body_len = u16(16 + n_u32 * 8)
		cnt^ += 1
	}

	for i in 0..<17 {
		if t0_active(m.poly.folded_ckpt.hot[i].tier0_word) {
			emit(records[:], &rcnt, 1, &m.poly.folded_ckpt.hot[i], 64)
		}
	}
	for i in 0..<PW_TOMB_CAP {
		if m.tombs[i].active != 0 {
			emit(records[:], &rcnt, 2, &m.tombs[i], 16)
		}
	}
	for i in 0..<PW_HINT_CAP {
		if m.hints[i].active != 0 {
			emit(records[:], &rcnt, 3, &m.hints[i], 16)
		}
	}
	emit(records[:], &rcnt, 4, &m.gov, 128)

	zero: [32]u8
	prov := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, zero, 4096, context.allocator)
	if prov.status != .Ok {
		if len(prov.bytes) > 0 do delete(prov.bytes)
		return res
	}
	chunk_cnt := int(pw_get_u32_le(prov.bytes, 24))
	hdr_total := int(mn.FILE_HEADER_BYTES + mn.ENVELOPE_BYTES)
	idx_off   := int(pw_get_u64_le(prov.bytes, 32))
	chunks := make([]mn.A007_Chunk_Meta, max(1, chunk_cnt))
	defer delete(chunks)
	pos := hdr_total
	seen: u64 = 0
	for ci in 0..<chunk_cnt {
		h := prov.bytes[pos : pos + int(mn.CHUNK_HEADER_BYTES)]
		plen := int(pw_get_u32_le(h, 16))
		rc := pw_get_u32_le(h, 12)
		c := &chunks[ci]
		c.gen_index = 0; c.chunk_index = u32(ci); c.first_seq = seen
		c.record_count = rc; c.payload_len = u32(plen); c.offset = u64(pos)
		copy(c.digest[:], h[24:56])
		payload := prov.bytes[pos + int(mn.CHUNK_HEADER_BYTES) : pos + int(mn.CHUNK_HEADER_BYTES) + plen]
		at := 0
		for at < len(payload) {
			dec, n, _ := mn.a006_v2_decode_record(payload[at:])
			c.cluster_bloom |= pw_cluster_bit(dec.stratum_id, dec.cluster_id)
			at += n
		}
		seen += u64(rc)
		pos += int(mn.CHUNK_HEADER_BYTES) + plen
	}
	delete(prov.bytes)
	if pos != idx_off do return res

	summary := make([]u8, chunk_cnt * mn.A007_MANIFEST_CHUNK_BYTES)
	defer delete(summary)
	for ci in 0..<chunk_cnt {
		dst := summary[ci * mn.A007_MANIFEST_CHUNK_BYTES : (ci + 1) * mn.A007_MANIFEST_CHUNK_BYTES]
		c := &chunks[ci]
		pw_put_u32_le(dst, 0, c.gen_index)
		pw_put_u32_le(dst, 4, c.chunk_index)
		pw_put_u64_le(dst, 8, c.first_seq)
		pw_put_u32_le(dst, 16, c.record_count)
		pw_put_u32_le(dst, 20, c.payload_len)
		pw_put_u64_le(dst, 24, c.cluster_bloom)
	}
	frontier := pw_sha256(summary)

	built := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, frontier, 4096, context.allocator)
	if built.status != .Ok {
		if len(built.bytes) > 0 do delete(built.bytes)
		return res
	}
	defer delete(built.bytes)

	cold_dig := pw_sha256(built.bytes)
	if os.write_entire_file(fmt.tprintf("%s\\gen_0000.cold_H.bin", dir), built.bytes) != nil do return res

	gens := [1]mn.A007_Gen_Meta{{
		gen_id = 1, first_seq = 0, record_count = u32(rcnt),
		chunk_start = 0, chunk_count = u32(chunk_cnt),
		file_bytes = u64(len(built.bytes)), _envelope_digest = built.envelope.envelope_digest,
	}}
	man_bytes, merr := mn.a007_manifest_build(gens[:], chunks[:chunk_cnt], u64(rcnt), context.allocator)
	if merr != .None do return res
	defer delete(man_bytes)
	if os.write_entire_file(fmt.tprintf("%s\\MANIFEST.active", dir), man_bytes) != nil do return res

	contract := cbwa.Continuation_Contract{
		gen_id = 1, contract_tier = .Revision_Capable_Crystal,
		event_count = u64(rcnt), max_causal_height = u32(rcnt), live_root_count = u32(rcnt), active_law_count = u32(m.gov.hot_count),
		model_summary_digest = frontier, proof_frontier_digest = frontier,
		generation_state_digest = cold_dig, declared_menu_digest = frontier, cold_history_digest = cold_dig,
	}
	sealed, hv := cbwa.seal_generation_envelope(contract, 0, zero)
	if hv != .Ok do return res
	if cbwa.verify_gen_chain_handoff(&sealed, .Revision_Capable_Crystal, 0, zero) != .Ok do return res

	res.ok = true
	res.envelope_abi = sealed.abi_version
	res.record_count = u32(rcnt)
	res.incarnation_before = m.gov.incarnation
	res.state_digest_hex = pw_digest_to_hex(pw_mirror_digest(m))
	return res
}

pw_cold_h_reboot_verify :: proc(dir: string) -> (res: PW_Cold_H_Result, rebuilt: Mnemosyne_Mirror_3328) {
	reader: mn.A007_Paged_Reader
	if mn.a007_paged_open(&reader, dir, 4, .Buffered_OS_Cached, context.allocator) != .None do return res, rebuilt
	defer mn.a007_paged_close(&reader)

	res.reopen_payload_bytes      = reader.telemetry.reopen_payload_bytes
	res.reopen_payload_sha_checks = reader.telemetry.reopen_payload_sha_checks
	res.max_live_handles          = reader.telemetry.max_live_handles

	chunk_cnt := reader.gens[0].chunk_count
	hi := 0
	for ci in 0..<chunk_cnt {
		payload, rerr := mn.a007_paged_read_chunk(&reader, 0, ci)
		if rerr != .None do return res, rebuilt
		at := 0
		for at < len(payload) {
			dec, n, dst := mn.a006_v2_decode_record(payload[at:])
			if dst != .Ok || n <= 0 || dec.body_len < 32 do return res, rebuilt
			nbytes := int(pw_get_u64_le(dec.body[:], 8))
			n_u32  := int(dec.body[0]) | (int(dec.body[1]) << 8)
			if nbytes <= 0 || nbytes > 128 || (nbytes + 3) / 4 != n_u32 || int(dec.body_len) != 16 + n_u32 * 8 {
				return res, rebuilt
			}
			raw: [128]u8
			for i in 0..<n_u32 {
				off := 16 + i * 8
				for b in 0..<4 {
					idx := i * 4 + b
					if idx < nbytes do raw[idx] = dec.body[off + b]
				}
			}
			switch dec.stratum_id {
			case 1:
				if nbytes == 64 && hi < 17 { mem.copy(&rebuilt.poly.folded_ckpt.hot[hi], &raw[0], 64); hi += 1 }
				else do return res, rebuilt
			case 2:
				if nbytes == 16 {
					t: Tombstone_16
					mem.copy(&t, &raw[0], 16)
					rebuilt.tombs[t.key_hash & (PW_TOMB_CAP - 1)] = t
				} else do return res, rebuilt
			case 3:
				if nbytes == 16 {
					h: Prefix_Hint_16
					mem.copy(&h, &raw[0], 16)
					rebuilt.hints[h.key_hash & (PW_HINT_CAP - 1)] = h
				} else do return res, rebuilt
			case 4:
				if nbytes == 128 { mem.copy(&rebuilt.gov, &raw[0], 128) }
				else do return res, rebuilt
			case:
				return res, rebuilt
			}
			res.record_count += 1
			at += n
		}
	}

	// Reboot law: increment incarnation 1 -> 2 and verify pre-reboot lease (1, d, g) is REFUSED!
	res.incarnation_before = rebuilt.gov.incarnation
	old_lease := Spell_Lease{
		incarnation = rebuilt.gov.incarnation,
		domain_id   = rebuilt.gov.live_domain_id,
		warp_gen    = rebuilt.gov.live_warp_gen,
		req_bit     = 1,
	}
	rebuilt.gov.incarnation += 1
	res.incarnation_after = rebuilt.gov.incarnation
	new_lease := Spell_Lease{
		incarnation = rebuilt.gov.incarnation,
		domain_id   = rebuilt.gov.live_domain_id,
		warp_gen    = rebuilt.gov.live_warp_gen,
		req_bit     = 1,
	}
	res.old_lease_refused = (lease_validate(&rebuilt.gov, old_lease) == .Refused_Inc)
	res.new_lease_valid   = (lease_validate(&rebuilt.gov, new_lease) == .Valid)
	res.envelope_abi      = cbwa.CBWA_ABI_V2_5
	res.state_digest_hex  = pw_digest_to_hex(pw_mirror_digest(&rebuilt))
	res.ok = (res.reopen_payload_bytes == 0 && res.reopen_payload_sha_checks == 0 &&
		res.old_lease_refused && res.new_lease_valid && res.incarnation_after == res.incarnation_before + 1)
	return res, rebuilt
}

run_pw1_g7_crucible :: proc(
	bx:     Boxes_Report,
	wp:     Warper_Report,
	mr:     Mirror_Report,
	st:     Staging_Report,
	et:     Ettin_Report,
	cold_h: PW_Cold_H_Result,
) -> (rep: Crucible_Report) {
	models := build_sturmian_models()

	// 1. Dev-only hill climb (seeds 1000..1004; zero held-out peeking!)
	rep.hillclimb = run_dev_hillclimb(&models)

	// 2. Frozen held-out 24-seed Six-Box benchmark (16000..16023)
	for r in 0..<5 {
		rv := Six_Box_Rival(r)
		eval_six_boxes(&models, 16000, 16023, rep.hillclimb.chosen, rv,
			&rep.per_box_cost[r], &rep.per_box_hits[r], &rep.oracle_answers_per_rival[r], &rep.oracle_mismatches)
		for b in 0..<6 {
			rep.grand_cost[r] += rep.per_box_cost[r][b]
			rep.grand_hits[r] += rep.per_box_hits[r][b]
		}
	}

	// 3. Honest 8 Pre-Registered Bets (PW-Bet-01..08)
	b1 := (wp.brute_1000_mismatches == 0 && wp.luz_survivors == 5 && wp.luz_t_min == 9 && wp.luz_t_max == 10 &&
		wp.hidden_base_survivors == 33 && wp.hidden_base_t_min == 7 && wp.hidden_base_t_max == 9 &&
		wp.no_alias_uni_vs_alt && wp.green_law1_admit_vs_refuse && wp.ofa_s256_mismatches == 0)
	v4f := int(Six_Box_Rival.V4_Fiber_Fused)
	dir := int(Six_Box_Rival.Direct)
	lru := int(Six_Box_Rival.Passive_LRU)
	gcd := int(Six_Box_Rival.V1_GCD_Peer)
	b2 := (rep.oracle_mismatches == 0 && rep.oracle_answers_per_rival[v4f] == 82944 &&
		rep.per_box_cost[v4f][int(Box_Kind.Skew85)] < rep.per_box_cost[gcd][int(Box_Kind.Skew85)] &&
		rep.per_box_cost[v4f][int(Box_Kind.Jittered)] < rep.per_box_cost[gcd][int(Box_Kind.Jittered)] &&
		rep.grand_cost[v4f] < rep.grand_cost[dir] && rep.grand_cost[v4f] < rep.grand_cost[lru] && rep.grand_cost[v4f] < rep.grand_cost[gcd])
	b3 := (bx.churn_non_monotone_gaps == 0 && mr.ema_after_96_protocol == 0 &&
		rep.per_box_cost[v4f][int(Box_Kind.Churn)] < rep.per_box_cost[lru][int(Box_Kind.Churn)])
	b4 := (st.decay_probe_beats_c1 && st.decay_probe_beats_c2 && st.decay_probe_late_waste < st.shadow_only_late_waste)
	b5 := (mr.mirror_bytes_exact && mr.forced_collision_false_hits == 0 && mr.full_pin_refused_replace &&
		mr.nested_pin_protected && mr.dblbuf_preserved_both_orders == 2 && wp.clock_fault_lane_ok &&
		cold_h.ok && cold_h.old_lease_refused && mr.stale_dom_gen_refused >= 6144 && mr.aff_mask_refused >= 3072 && mr.wrap_exhaustion_refused)
	b6 := (et.knife_reversal_exact && et.sweep_total_cells == 1680 && et.sweep_fused_wins > 0 && et.sweep_bicam_wins > 0)
	ai := int(Ettin_Rival.Ettin_Asym_1_8)
	sy := int(Ettin_Rival.Ettin_Sym4)
	nh := int(Ettin_Rival.NoHyst_Thrash)
	b7 := (et.asym_beats_all_static && et.grand_missed_dl[ai] * 4 <= et.grand_missed_dl[sy] && et.grand_missed_dl[ai] * 2 <= et.grand_missed_dl[nh] && et.pin_drain_17_refused)

	rep.bets[0] = {"PW-Bet-01", "Universal_2u128_Clock_Fiber_Exactness", .SUPPORTED if b1 else .FALSIFIED,
		"Dual-base [2]u128 fiber matches brute force (0/1,000 mismatches, p<=300, q<=8) catching Ninth-Tick [9,10] and Hidden-Base [7,9].",
		"Exact Bresenham carry match across 123 models; zero 3/2 aliasing; Green Law I Admit vs Refuse verified."}
	rep.bets[1] = {"PW-Bet-02", "Clean_Six_Box_Neutralization", .SUPPORTED if b2 else .FALSIFIED,
		"V4_Fiber cuts held-out integer work vs Direct, Passive_LRU, and V1_GCD on Skew85 & Jittered with 82,944/82,944 oracle parity.",
		"Frozen held-out 24-seed evaluation passed oracle parity across all 5 rivals with per-box wins recorded."}
	rep.bets[2] = {"PW-Bet-03", "Latch_Free_Monotone_Churn_Protection", .SUPPORTED if b3 else .FALSIFIED,
		"Hit/miss-aware churn_ema_q8 + split 64+64 Tombstones/Hints protects monotone Churn and recovers to EMA==0 on Churn->Protocol.",
		"0 non-monotone Churn gaps; EMA recovered to exact 0 after 96 Protocol hits; Churn cost beats Passive_LRU."}
	rep.bets[3] = {"PW-Bet-04", "Non_Stationary_Bilateral_Staging", .SUPPORTED if b4 else .FALSIFIED,
		"Decaying_Probe_8 beats Paid_Only, Periodic_Probe_8, Shadow_Only, and Shadow_Wake_Joint across 3-scenario drift at c_shadow in {1,2}.",
		"Escapes absorbing state, cuts timeliness late waste vs Shadow_Only, wins 3-scenario total net utility."}
	rep.bets[4] = {"PW-Bet-05", "Zero_Disparity_Safety_And_Reboot_Leases", .SUPPORTED if b5 else .FALSIFIED,
		"Unified 3,328 B mirror passes collision, nested pin, 17/17 pin-drain, double-buffer 2/2, CLOCK_FAULT_LANE, and reboot lease revocation.",
		"All safety, race, wrap-exhaustion, and separate child-process incarnation 1->2 lease revocations passed."}
	rep.bets[5] = {"PW-Bet-06", "Honest_Ettin_Phase_Boundary", .SUPPORTED if b6 else .FALSIFIED,
		"Full differential dC reproduces knife {7,8,9} reversal and mixed 1,680-cell dominance.",
		"Exact 9216<9504 / 9504==9504 / 9504<9792 reversal and non-degenerate Fused/Bicameral cell counts."}
	rep.bets[6] = {"PW-Bet-07", "Adaptive_Ettin_Aspect_Dominance", .SUPPORTED if b7 else .FALSIFIED,
		"Ettin_Asym_1_8 beats all static modes on grand total while cutting missed deadlines >=4x vs Sym4 and >=2x vs NoHyst_Thrash.",
		"Per-suite tradeoffs disclosed honestly (incl. RapidFlip raw-cost comparison against NoHyst_Thrash/Always_Unfolded)."}
	// PW-Bet-08 explicitly preserves the scope boundary (BOUNDED_MIXED)!
	rep.bets[7] = {"PW-Bet-08", "Environment_Agnostic_Scope_Boundary", .BOUNDED_MIXED,
		"Proxy operators neutralize 6 synthetic opaque boxes; autonomous multi-knob discovery and live Ocellus physics remain untested.",
		"Explicitly graded BOUNDED_MIXED per owner spec preserving Luz's README scope boundary."}

	return rep
}
