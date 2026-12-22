package cbwa_v2

import "core:math"
import "core:slice"

// H4 Scope Contract:
// Rank-1 additive radar handles Type A (linear) signals at 0.000 distractor FP via L2 normalization.
// Declared same-entity and multi-entity rule families are indexed under Join_Key{scope_or_family_id, parity_bit}.
// Undeclared cross-entity pure XOR synergies remain outside linear/family radar scope and belong to the exact solver.

Join_Key :: struct {
	scope_or_family_id: u64,
	parity_bit:         u8,
}

Radar_Candidate :: struct {
	event_id: u32,
	score:    f32,
}

Xor_Pair_Hit :: struct {
	e1_id: u32,
	e2_id: u32,
}

// Zero-alloc warm Rank-1 L2-normalized additive radar
radar_rank1_topk_into :: proc(
	events: []Cbwa_Event,
	q:      []f32,
	k:      int,
	out:    ^[dynamic]Radar_Candidate,
) {
	clear(out)
	dim := min(len(q), 16)
	q_norm_sq: f32 = 0
	for i in 0..<dim do q_norm_sq += q[i] * q[i]
	q_inv := 1.0 / math.sqrt(q_norm_sq) if q_norm_sq > 1e-12 else 0.0

	for e in events {
		edim := min(dim, e.vec_dim)
		e_norm_sq: f32 = 0
		dot: f32 = 0
		for i in 0..<edim {
			e_norm_sq += e.vec_a[i] * e.vec_a[i]
			dot += e.vec_a[i] * q[i]
		}
		if e_norm_sq <= 1e-12 || q_inv == 0.0 do continue
		cos := dot * (1.0 / math.sqrt(e_norm_sq)) * q_inv
		append(out, Radar_Candidate{event_id = e.id, score = cos})
	}

	slice.sort_by(out^[:], proc(a, b: Radar_Candidate) -> bool {
		if a.score != b.score do return a.score > b.score
		return a.event_id < b.event_id
	})
	if len(out^) > k {
		resize(out, k)
	}
}

radar_rank1_topk :: proc(
	events: []Cbwa_Event,
	q:      []f32,
	k:      int,
	allocator := context.temp_allocator,
) -> []Radar_Candidate {
	cands := make([dynamic]Radar_Candidate, 0, len(events), allocator)
	radar_rank1_topk_into(events, q, k, &cands)
	return cands[:]
}

// Inverted Join_Key{scope_or_family_id, parity_bit} co-occurrence join
// Supports both same-entity (family_id == 0 -> uses entity_key) and declared multi-entity rule families.
radar_xor_synergy_join :: proc(
	events:             []Cbwa_Event,
	scope_or_family_id: u64,
	target_val:         u8,
	allocator := context.temp_allocator,
) -> []Xor_Pair_Hit {
	zeros := make([dynamic]u32, 0, 8, context.temp_allocator)
	ones  := make([dynamic]u32, 0, 8, context.temp_allocator)
	for e in events {
		key := e.family_id if e.family_id != 0 else e.entity_key
		if key != scope_or_family_id do continue
		if (e.root_var & 1) == 0 {
			append(&zeros, e.id)
		} else {
			append(&ones, e.id)
		}
	}

	hits := make([dynamic]Xor_Pair_Hit, 0, 16, allocator)
	if target_val == 1 {
		for z in zeros {
			for o in ones {
				a, b := min(z, o), max(z, o)
				append(&hits, Xor_Pair_Hit{e1_id = a, e2_id = b})
			}
		}
	} else {
		for i in 0..<len(zeros) {
			for j := i + 1; j < len(zeros); j += 1 {
				append(&hits, Xor_Pair_Hit{e1_id = zeros[i], e2_id = zeros[j]})
			}
		}
		for i in 0..<len(ones) {
			for j := i + 1; j < len(ones); j += 1 {
				append(&hits, Xor_Pair_Hit{e1_id = ones[i], e2_id = ones[j]})
			}
		}
	}
	return hits[:]
}
