package nemesis

import "core:math/bits"
import "core:simd"

LANES :: 16
TICKS :: 200
SIDE :: 32 // episodes that run side by side

Game :: enum u8 {
	PARITY, // a hidden key behind sixteen noisy signs; x is half the size of a lane's correlation, 0 to 8
	SIGNED, // the same with the sign kept, -8 to 8
	ONE_HOT, // one lane is named on each tick, sometimes a wrong one; x is 8 there and 0 elsewhere
}

domain_of :: proc "contextless" (g: Game) -> (d: Domain) {
	switch g {
	case .PARITY:
		d.n = 9
		for i in 0 ..< 9 { d.inputs[i] = i8(i) }
	case .SIGNED:
		d.n = 17
		for i in 0 ..< 17 { d.inputs[i] = i8(i - 8) }
	case .ONE_HOT:
		d.n = 2
		d.inputs[1] = 8
	}
	return
}

// 32 episodes, turned so that one row holds the same lane and tick of all of them.
Block :: struct {
	x:      [TICKS][LANES]Row,
	is_key: [TICKS][LANES]Row, // all ones where the lane is right
	mask:   [TICKS][SIDE]u16, // what a rival with its own transform would see
	key:    [TICKS][SIDE]u8,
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

chance :: proc "contextless" (r: ^Rng, pct: u32) -> bool { return u32(u128(next(r)) * 100 >> 64) < pct }

below :: proc "contextless" (r: ^Rng, n: u32) -> u32 { return u32(u128(next(r)) * u128(n) >> 64) }

// Signs of row `key` of the Walsh matrix, as ones where negative.
walsh16 :: proc "contextless" (key: u8) -> u16 {
	BASIS := [4]u16{0xAAAA, 0xCCCC, 0xF0F0, 0xFF00}
	line := u16(0)
	for b, i in BASIS { line ~= b & -u16(key >> uint(i) & 1) }
	return line
}

// Draws episodes exactly as the tournaments of QST-V2 do, so the same seed gives the same streams.
fill :: proc "contextless" (b: ^Block, rng: ^Rng, g: Game, pct: u32, dwell: int) {
	x := cast(^[TICKS][LANES][SIDE]i8)&b.x
	is := cast(^[TICKS][LANES][SIDE]i8)&b.is_key
	for e in 0 ..< SIDE {
		key, left := u8(0) if g != .ONE_HOT else 255, 0
		for t in 0 ..< TICKS {
			if left == 0 {
				old := key
				for key == old || (g != .ONE_HOT && key == 0) || key > 15 { key = u8(below(rng, LANES)) }
				left = dwell
			}
			left -= 1
			seen: u16
			if g == .ONE_HOT {
				lane := key
				if chance(rng, pct) { lane = (key + 1 + u8(below(rng, 15))) & 15 }
				seen = 1 << lane
			} else {
				seen = walsh16(key)
				for i in uint(0) ..< LANES { if chance(rng, pct) { seen ~= 1 << i } }
			}
			b.mask[t][e], b.key[t][e] = seen, key
			for lane in 0 ..< LANES {
				v := i8(0)
				if g == .ONE_HOT {
					v = i8(seen >> uint(lane) & 1) << 3
				} else {
					v = 8 - i8(bits.count_ones(seen ~ walsh16(u8(lane))))
					if g == .PARITY { v = abs(v) }
				}
				x[t][lane][e] = v
				is[t][lane][e] = -i8(lane == int(key))
			}
		}
	}
}

// ---- running a rival ----

Bench :: struct {
	v: [LEAVES + MAX_STEPS][LANES]Row,
}

bench_start :: proc "contextless" (b: ^Bench) {
	for c, i in CONSTANTS { b.v[2 + i] = Row(c) }
}

// Hits over the blocks, or -1 as soon as `need` cannot be reached any more. A tick is a hit when the right lane alone
// holds the largest value.
play :: proc "contextless" (b: ^Bench, p: Program, blocks: []Block, need: int) -> int {
	return run_blocks(b, p, blocks, need, nil)
}

// The same without a bar, also counted per episode.
play_each :: proc "contextless" (b: ^Bench, p: Program, blocks: []Block, each: []i32) -> int {
	return run_blocks(b, p, blocks, 0, each)
}

@(private)
run_blocks :: proc "contextless" (b: ^Bench, p: Program, blocks: []Block, need: int, each: []i32) -> int {
	spare := len(blocks) * TICKS * SIDE - need
	hits := 0
	for &block, n in blocks {
		b.v[R] = Row(0)
		for t in 0 ..< TICKS {
			b.v[X] = block.x[t]
			for i in 0 ..< p.n {
				s := p.steps[i]
				out, x, y := &b.v[LEAVES + i], &b.v[s.a], &b.v[s.b]
				switch s.op {
				case .ADD:
					for &o, l in out { o = apply(.ADD, x[l], y[l]) }
				case .SUB:
					for &o, l in out { o = apply(.SUB, x[l], y[l]) }
				case .XOR:
					for &o, l in out { o = apply(.XOR, x[l], y[l]) }
				case .MIN:
					for &o, l in out { o = apply(.MIN, x[l], y[l]) }
				case .MAX:
					for &o, l in out { o = apply(.MAX, x[l], y[l]) }
				case .SAR1:
					for &o, l in out { o = apply(.SAR1, x[l], x[l]) }
				case .SAR2:
					for &o, l in out { o = apply(.SAR2, x[l], x[l]) }
				case .SAR3:
					for &o, l in out { o = apply(.SAR3, x[l], x[l]) }
				case .SAR4:
					for &o, l in out { o = apply(.SAR4, x[l], x[l]) }
				}
			}
			b.v[R] = b.v[LEAVES + p.n - 1]
			right, others := Row(0), Row(-128)
			for v, l in b.v[R] {
				is := block.is_key[t][l]
				right |= v & is
				others = simd.max(others, (v &~ is) | (is & Row(-128)))
			}
			hit := transmute(u32)simd.extract_msbs(simd.lanes_gt(right, others))
			won := int(bits.count_ones(hit))
			if each != nil {
				for e in 0 ..< SIDE { each[n * SIDE + e] += i32(hit >> uint(e) & 1) }
			}
			hits += won
			spare -= SIDE - won
			if spare < 0 { return -1 }
		}
	}
	return hits
}
