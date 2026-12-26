package qst_v3

EPISODES :: 100
TICKS :: 200

Rng :: struct {
	state: u64,
}

next :: proc "contextless" (r: ^Rng) -> u64 {
	r.state += 0x9E37_79B9_7F4A_7C15
	z := r.state
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

chance :: proc "contextless" (r: ^Rng, pct: u32) -> bool { return u32(u128(next(r)) * 100 >> 64) < pct }

below :: proc "contextless" (r: ^Rng, n: u32) -> u32 { return u32(u128(next(r)) * u128(n) >> 64) }

Track :: struct {
	hits, transforms: u32,
	each:             [EPISODES]i32, // hits by episode
}

Parity_Result :: struct {
	v3, v3_known, v2, v2_signed, clipped: Track, // clipped: 16 signs only
	eager_differs:                        u32,
}

@(private)
count :: proc "contextless" (t: ^Track, episode: int, hit: bool, transforms: u32) {
	t.hits += u32(hit)
	t.each[episode] += i32(hit)
	t.transforms += transforms
}

// Episodes of 200 ticks, a new nonzero key every `dwell` ticks, pct in 100 of the signs wrong, `late` in the second half; with `turning` each key
// arrives as it is or with all signs turned, evenly. Without it a seed gives the streams of QST-V2.
parity_tournament :: proc "contextless" ($K, $W: int, seed: u64, pct, late: u32, dwell: int, turning: bool, out: ^Parity_Result) {
	out^ = {}
	rng := Rng{seed}
	for e in 0 ..< EPISODES {
		s, known, eager: Parity(K, W)
		old, old_signed: V2(K, W)
		when K == 16 { r: [16]i32 }
		key, left, turned := u16(0), 0, false
		for t in 0 ..< TICKS {
			if left == 0 {
				was := key
				for key == was || key == 0 { key = u16(below(&rng, u32(K))) }
				left = dwell
				turned = turning && below(&rng, 2) == 1
			}
			left -= 1
			mask := walsh_code(key, K, W)
			if turned {
				for &m in mask { m = ~m }
				when K < 64 { mask[0] &= 1 << uint(K) - 1 }
			}
			for i in 0 ..< K {
				if chance(&rng, pct if t < TICKS / 2 else late) { mask[i >> 6] ~= 1 << uint(i & 63) }
			}
			got, n := parity_step(&s, Sign.EITHER, mask)
			count(&out.v3, e, got == key, n)
			parity_step(&eager, Sign.EITHER, mask, true)
			out.eager_differs += u32(eager != s)
			got, n = parity_step(&known, Sign.KNOWN, mask)
			count(&out.v3_known, e, got == key, n)
			got, n = v2_step(&old, false, mask)
			count(&out.v2, e, got == key, n)
			got, n = v2_step(&old_signed, true, mask)
			count(&out.v2_signed, e, got == key, n)
			when K == 16 {
				score: [16]i16
				spectrum(K, W, mask, &score)
				count(&out.clipped, e, clipped_signed_step(&r, &score) == key, 1)
			}
		}
	}
}

One_Hot_Result :: struct {
	v3, strikes, clipped, last_seen: Track,
}

one_hot_tournament :: proc "contextless" (seed: u64, pct, late: u32, dwell: int, out: ^One_Hot_Result) {
	out^ = {}
	rng := Rng{seed}
	for e in 0 ..< EPISODES {
		s: One_Hot
		two: Strikes
		r: [16]i32
		target, left := u8(255), 0
		for t in 0 ..< TICKS {
			if left == 0 {
				was := target
				for target == was || target > 15 { target = u8(below(&rng, 16)) }
				left = dwell
			}
			left -= 1
			seen := target
			if chance(&rng, pct if t < TICKS / 2 else late) { seen = (target + 1 + u8(below(&rng, 15))) & 15 }
			count(&out.v3, e, one_hot_step(&s, seen) == target, 0)
			count(&out.strikes, e, strikes_step(&two, seen) == target, 0)
			count(&out.clipped, e, clipped_hot_step(&r, seen) == u16(target), 0)
			count(&out.last_seen, e, seen == target, 0)
		}
	}
}

// Whole-number form of "more than three standard errors", over paired episodes: S^2 > 9 * sum of d^2.
clearly_better :: proc "contextless" (ours, theirs: ^[EPISODES]i32) -> bool {
	sum, squares := i64(0), i64(0)
	for a, i in ours {
		d := i64(a - theirs[i])
		sum += d
		squares += d * d
	}
	return sum > 0 && sum * sum > 9 * squares
}

// ---- the streams on which nemesis-a001 tried every program ----

Nemesis_Game :: enum u8 {
	PARITY,
	SIGNED,
	ONE_HOT,
}

// 32 episodes a block, with its seeds: part 0 is where it searched, part 2 where it judged. Hits of V3 and of the tile that was the target there.
nemesis_streams :: proc "contextless" (game: Nemesis_Game, part: u64, pct: u32, blocks: int) -> (v3, target: int) {
	for n in 0 ..< blocks {
		rng := Rng{mix(part << 32 | u64(game) << 24 | 50 << 16 | u64(pct) << 8, u64(n))}
		for _ in 0 ..< 32 {
			s: Parity(16, 1)
			hot: One_Hot
			old: V2(16, 1)
			two: Strikes
			key := u8(0) if game != .ONE_HOT else 255
			for t in 0 ..< TICKS {
				if t % 50 == 0 {
					was := key
					for key == was || (game != .ONE_HOT && key == 0) || key > 15 { key = u8(below(&rng, 16)) }
				}
				if game == .ONE_HOT {
					lane := key
					if chance(&rng, pct) { lane = (key + 1 + u8(below(&rng, 15))) & 15 }
					v3 += int(one_hot_step(&hot, lane) == key)
					target += int(strikes_step(&two, lane) == key)
					continue
				}
				mask := walsh_code(u16(key), 16, 1)
				for i in uint(0) ..< 16 { if chance(&rng, pct) { mask[0] ~= 1 << i } }
				got, _ := parity_step(&s, Sign.KNOWN if game == .SIGNED else Sign.EITHER, mask)
				v3 += int(got == u16(key))
				got, _ = v2_step(&old, game == .SIGNED, mask)
				target += int(got == u16(key))
			}
		}
	}
	return
}
