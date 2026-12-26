package holotsugi_qst

import q3 "../../qst-v3/src"

EPISODES :: 100
TICKS :: 200

Player :: enum u8 {
	BODY, // 4 bytes, 13 laws a cell
	NEAR, // 4 bytes, the T only
	LATEST, // the last sighting alone, read by resemblance
	COPIES_LATEST, // the last sighting of four copies
	COPIES, // 4 bytes
	PACKED, // 4 bytes, an ordinary program
	FIRM, // 8 bytes
	QST_V3, // two sealed QST-V3 trackers, each half a byte in 16 signs
	ALL, // the rule of QST-V3 for all 256 sheets
}

// Bytes kept between sightings. LATEST keeps nothing.
KEPT := [Player]int {
	.BODY = 4, .NEAR = 4, .LATEST = 0, .COPIES_LATEST = 0, .COPIES = 4, .PACKED = 4, .FIRM = 8,
	.QST_V3 = 2 * size_of(q3.Parity(16, 1)),
	.ALL = size_of(All),
}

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

below :: proc "contextless" (r: ^Rng, n: u32) -> u32 { return u32(u128(next(r)) * u128(n) >> 64) }

noise :: proc "contextless" (r: ^Rng, pct: u32) -> (w: u32) {
	for i in uint(0) ..< 32 { w |= u32(below(r, 100) < pct) << i }
	return
}

Score :: [EPISODES]i32 // right answers by episode

// Episodes of 200 sightings of 32 signs, a new byte every `dwell` sightings, pct in 100 signs wrong, `late` in the second half.
// Everybody gets the same bytes and the same wrong signs, each in its own code.
tournament :: proc "contextless" (seed: u64, pct, late: u32, dwell: int, out: ^[Player]Score) {
	out^ = {}
	rng := Rng{seed}
	for e in 0 ..< EPISODES {
		body, near: Body
		copies: u32
		packed: Packed
		firm: Firm
		v3: [2]q3.Parity(16, 1)
		all: All
		byte, left := u8(0), 0
		for t in 0 ..< TICKS {
			if left == 0 {
				byte ~= u8(1 + below(&rng, 255))
				left = dwell
			}
			left -= 1
			wrong := noise(&rng, pct if t < TICKS >> 1 else late)
			s, c := word(byte) ~ wrong, copies_word(byte) ~ wrong
			if t == 0 {
				body, near, copies, packed, firm = Body(s), Body(s), c, packed_start(s), Firm{Body(s), 0}
				all_start(&all, s)
			} else {
				body, near, copies = see(body, s), see(near, s, .NEAR), copies_see(copies, c)
				packed_step(&packed, s)
				firm_see(&firm, s)
				all_step(&all, s)
			}
			half: [2]u16
			for &h, i in half {
				nibble := u16(byte >> uint(4 * i) & 15)
				h, _ = q3.parity_step(&v3[i], q3.Sign.KNOWN, [1]u64{q3.walsh_code(nibble, 16, 1)[0] ~ u64(wrong >> uint(16 * i) & 65535)})
			}
			got: [Player]u16
			got[.BODY], _ = read(u32(body))
			got[.NEAR], _ = read(u32(near))
			got[.LATEST], _ = read(s)
			got[.COPIES_LATEST] = copies_read(c)
			got[.COPIES] = copies_read(copies)
			got[.PACKED] = u16(packed.answer)
			got[.FIRM], _ = read(u32(firm.body))
			got[.QST_V3] = half[0] | half[1] << 4
			got[.ALL] = u16(all.answer)
			for g, who in got { out[who][e] += i32(g == u16(byte)) }
		}
	}
}

total :: proc "contextless" (s: ^Score) -> (n: i32) {
	for v in s { n += v }
	return
}

// Whole-number form of "more than three standard errors", over paired episodes: S^2 > 9 * sum of d^2.
clearly_better :: proc "contextless" (ours, theirs: ^Score) -> bool {
	sum, squares := i64(0), i64(0)
	for a, i in ours {
		d := i64(a - theirs[i])
		sum += d
		squares += d * d
	}
	return sum > 0 && sum * sum > 9 * squares
}
