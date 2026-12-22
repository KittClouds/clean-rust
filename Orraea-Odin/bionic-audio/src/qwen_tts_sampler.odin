package bionic_audio

import "core:math"
import "core:slice"

// Deterministic zero-alloc token sampler mirroring qwentts.cpp/src/sampling.h
// and sharing the exact SplitMix64 uniform draw with shaders/sample_gpu.comp.

Token_Prob :: struct {
	id:   i32,
	prob: f32,
}

Sampler_State :: struct {
	max_vocab: int,
	seen:      []u8,
	tmp:       []f32,
	sorted:    []Token_Prob,
	work:      []f32,
}

sampler_state_init :: proc(s: ^Sampler_State, max_vocab: int, allocator := context.allocator) {
	s.max_vocab = max_vocab
	s.seen = make([]u8, max_vocab, allocator)
	s.tmp = make([]f32, max_vocab, allocator)
	s.sorted = make([]Token_Prob, max_vocab, allocator)
	s.work = make([]f32, max_vocab, allocator)
}

sampler_state_destroy :: proc(s: ^Sampler_State, allocator := context.allocator) {
	if len(s.seen) > 0 do delete(s.seen, allocator)
	if len(s.tmp) > 0 do delete(s.tmp, allocator)
	if len(s.sorted) > 0 do delete(s.sorted, allocator)
	if len(s.work) > 0 do delete(s.work, allocator)
	s^ = {}
}

// Matches u01_from_seed() in shaders/sample_gpu.comp bit-for-bit.
sampler_u01_from_seed :: #force_inline proc "contextless" (seed: u64, subseq: u32) -> f32 {
	z := seed + u64(subseq) * 0x9e37_79b9_7f4a_7c15 + 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	z = z ~ (z >> 31)
	return f32(z >> 40) * (1.0 / 16777216.0)
}

// Mask logits in [lo, hi) to -inf, leaving keep untouched.
sampler_apply_suppress :: proc "contextless" (logits: []f32, lo, hi, keep: int) {
	v := len(logits)
	l := max(lo, 0)
	h := min(hi, v)
	neg_inf := math.inf_f32(-1)
	for i in l ..< h {
		if i == keep do continue
		logits[i] = neg_inf
	}
}

// HF repetition penalty over unique tokens in history:
//   score >= 0 -> score / penalty, score < 0 -> score * penalty.
sampler_apply_rep_penalty :: proc "contextless" (s: ^Sampler_State, logits: []f32, history: []i32, penalty: f32) {
	if penalty == 1.0 || penalty <= 0.0 || len(history) == 0 do return
	v := len(logits)
	for i in 0 ..< v do s.seen[i] = 0
	for tok in history {
		ti := int(tok)
		if ti < 0 || ti >= v do continue
		if s.seen[ti] != 0 do continue
		s.seen[ti] = 1
		sc := logits[ti]
		logits[ti] = (sc < 0.0) ? (sc * penalty) : (sc / penalty)
	}
}

// Deterministic sample without mutating caller's input logits (copies into s.work).
// Zero heap allocations per call.
sampler_sample_top_k_p :: proc(
	s: ^Sampler_State,
	in_logits: []f32,
	suppress_tail: bool,
	keep_id: int,
	temperature: f32,
	top_k: int,
	top_p: f32,
	rep_pen: f32,
	history: []i32,
	seed: u64,
	subseq: u32,
) -> i32 {
	v := len(in_logits)
	if v <= 0 || v > s.max_vocab do return -1
	logits := s.work[:v]
	copy(logits, in_logits)

	if suppress_tail && v >= 1024 {
		sampler_apply_suppress(logits, v - 1024, v, keep_id)
	}

	// Greedy path (no rep_pen, no PRNG draw, matches sampling.h).
	if temperature <= 0.0 {
		best_i := 0
		best_v := logits[0]
		for i in 1 ..< v {
			if logits[i] > best_v {
				best_v = logits[i]
				best_i = i
			}
		}
		return i32(best_i)
	}

	if rep_pen != 1.0 && len(history) > 0 {
		sampler_apply_rep_penalty(s, logits, history, rep_pen)
	}

	inv_t := 1.0 / temperature
	neg_inf := math.inf_f32(-1)
	for i in 0 ..< v do logits[i] *= inv_t

	if top_k > 0 && top_k < v {
		tmp := s.tmp[:v]
		copy(tmp, logits)
		// Reverse-sorted partial threshold: find top_k-th largest value with zero allocs.
		if top_k <= 64 {
			topk_vals: [64]f32
			for j in 0 ..< top_k do topk_vals[j] = neg_inf
			for i in 0 ..< v {
				val := logits[i]
				if val > topk_vals[top_k - 1] {
					p := top_k - 1
					for p > 0 && val > topk_vals[p - 1] {
						topk_vals[p] = topk_vals[p - 1]
						p -= 1
					}
					topk_vals[p] = val
				}
			}
			thresh := topk_vals[top_k - 1]
			for i in 0 ..< v {
				if logits[i] < thresh do logits[i] = neg_inf
			}
		} else {
			slice.sort_by(tmp, proc(a, b: f32) -> bool { return a > b })
			thresh := tmp[top_k - 1]
			for i in 0 ..< v {
				if logits[i] < thresh do logits[i] = neg_inf
			}
		}
	}

	if top_p > 0.0 && top_p < 1.0 {
		max_l := neg_inf
		for i in 0 ..< v {
			if logits[i] > max_l do max_l = logits[i]
		}
		sum_e := f32(0.0)
		for i in 0 ..< v {
			if logits[i] > -1.0e20 do sum_e += math.exp(logits[i] - max_l)
		}
		inv_s := sum_e > 0 ? (1.0 / sum_e) : 0.0
		cutoff := max_l - 16.0
		k_cnt := 0
		for i in 0 ..< v {
			if logits[i] >= cutoff {
				s.sorted[k_cnt] = Token_Prob{id = i32(i), prob = math.exp(logits[i] - max_l) * inv_s}
				k_cnt += 1
			} else {
				logits[i] = neg_inf
			}
		}
		if k_cnt > 0 {
			slice.sort_by(s.sorted[:k_cnt], proc(a, b: Token_Prob) -> bool { return a.prob > b.prob })
			cum := f32(0.0)
			for i in 0 ..< k_cnt {
				if i > 0 && cum >= top_p {
					logits[s.sorted[i].id] = neg_inf
				}
				cum += s.sorted[i].prob
			}
		}
	}

	max_v := neg_inf
	for i in 0 ..< v {
		if logits[i] > max_v do max_v = logits[i]
	}
	tot := f32(0.0)
	for i in 0 ..< v {
		w := (logits[i] > -1.0e20) ? math.exp(logits[i] - max_v) : 0.0
		logits[i] = w
		tot += w
	}
	if tot <= 0.0 || math.is_nan(tot) || math.is_inf(tot) do return -1

	u := sampler_u01_from_seed(seed, subseq)
	target := u * tot
	acc := f32(0.0)
	last_nz := i32(0)
	for i in 0 ..< v {
		w := logits[i]
		if w > 0.0 {
			last_nz = i32(i)
			acc += w
			if acc >= target do return i32(i)
		}
	}
	return last_nz
}
