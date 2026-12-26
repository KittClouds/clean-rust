package qst_v2

import qst "../src"

EPISODES :: 100

Track :: struct {
	hits, whts, switches: u32,
}

Wide_Parity_Result :: struct {
	v2, v2_fixed, always, leaky: Track,
	v1:                          qst.Score, // 16 signs only
	eager_differs:               u32, // ticks on which skipping transforms changed any part of the state
}

Rng :: struct {
	state: u64,
}

// True with probability pct in 100 up to 2^-64.
chance :: proc "contextless" (r: ^Rng, pct: u32) -> bool { return u32(u128(qst.sm64(&r.state)) * 100 >> 64) < pct }

below :: proc "contextless" (r: ^Rng, n: u32) -> u32 { return u32(u128(qst.sm64(&r.state)) * u128(n) >> 64) }

// Episodes of 200 ticks with a new nonzero key every `dwell` ticks and pct in 100 of the signs wrong.
parity_tournament :: proc "contextless" ($K, $W: int, seed: u64, pct: u32, dwell: int, fixed: i16, chain: ^qst.Qst_Chain) -> (out: Wide_Parity_Result) {
	rng := Rng{seed}
	for _ in 0 ..< EPISODES {
		s, e, f: Parity(K, W)
		when K == 16 { v1 := qst.state_uniform() }
		pool: [K]i32
		key, left := u16(0), 0
		for _ in 0 ..< 200 {
			if left == 0 {
				old := key
				for key == old || key == 0 { key = u16(below(&rng, u32(K))) }
				left = dwell
			}
			left -= 1
			mask := walsh_code(key, K, W)
			for i in 0 ..< K {
				if chance(&rng, pct) { mask[i >> 6] ~= 1 << uint(i & 63) }
			}
			before := s.key
			got, n := parity_step(&s, Policy{}, mask)
			out.v2.hits += u32(got == key)
			out.v2.whts += n
			out.v2.switches += u32(got != before)
			parity_step(&e, Policy{eager = true}, mask)
			out.eager_differs += u32(e != s)
			got, n = parity_step(&f, Policy{fixed = fixed}, mask)
			out.v2_fixed.hits += u32(got == key)
			out.v2_fixed.whts += n

			// Two fair comparators that keep the signs: decode each tick alone; add up fading scores.
			score: [K]i16
			spectrum(K, W, mask, &score)
			best, lead := 0, 0
			for v, i in score {
				if abs(v) > abs(score[best]) { best = i }
				pool[i] += i32(abs(v)) * 16 - (pool[i] >> 2)
				if pool[i] > pool[lead] { lead = i }
			}
			out.always.hits += u32(best == int(key))
			out.leaky.hits += u32(lead == int(key))
			out.always.whts += 1
			out.leaky.whts += 1
			when K == 16 {
				r := qst.qst_parity_cryo_step(&v1, chain, qst.PARITY_DEFAULT, u16(mask[0]))
				qst.tally(&out.v1, &r, u8(key))
			}
		}
	}
	return
}

One_Hot_Result :: struct {
	v2, last_seen: Track,
	v1, lst:       qst.Score,
}

one_hot_tournament :: proc "contextless" (seed: u64, pct: u32, dwell: int, chain: ^qst.Qst_Chain) -> (out: One_Hot_Result) {
	rng := Rng{seed}
	for _ in 0 ..< EPISODES {
		s: One_Hot
		v1, lst := qst.state_uniform(), qst.lst_start()
		target, left := u8(255), 0
		for _ in 0 ..< 200 {
			if left == 0 {
				old := target
				for target == old || target > 15 { target = u8(below(&rng, 16)) }
				left = dwell
			}
			left -= 1
			seen := target
			if chance(&rng, pct) { seen = (target + 1 + u8(below(&rng, 15))) & 15 }
			before := s.answer
			got, _ := one_hot_step(&s, 1 << seen)
			out.v2.hits += u32(got == target)
			out.v2.switches += u32(got != before)
			out.last_seen.hits += u32(seen == target)
			r := qst.qst_grover_cryo_step(&v1, chain, qst.GROVER_DEFAULT, 1 << seen)
			qst.tally(&out.v1, &r, target)
			r = qst.lst_cryo_step(&lst, chain, qst.LST_DEFAULT, seen)
			qst.tally(&out.lst, &r, target)
		}
	}
	return
}
