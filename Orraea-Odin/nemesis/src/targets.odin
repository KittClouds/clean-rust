package nemesis

import "core:math/bits"

// The tiles under attack, written out again from their own packages so that this one stands alone. The gates hold them to
// the scores in those packages' sealed receipts.

Target :: enum u8 {
	QST_V2, // evidence against the current answer, with a threshold that follows the noise
	QST_V2_SIGNED, // the same rule fed with the sign that QST throws away; ours, not part of QST
	FADING_SUM, // QST's comparator in 32 bits: pool += 16 |v| - pool / 4
	TWO_STRIKES, // QST-V2 for single targets
	RESERVOIR, // QST's comparator for single targets
	LAST_SEEN,
}

@(private)
NEED := [17]i32{12, 12, 12, 12, 12, 12, 12, 14, 16, 18, 22, 26, 34, 48, 64, 80, 80}

Tile :: struct {
	kind:                 Target,
	started, frozen:      bool,
	key, suspicion, wins: u8,
	before:               i8,
	level:                i32,
	evidence:             [LANES]i32,
	suspects:             u16,
}

tile_start :: proc "contextless" (kind: Target) -> (t: Tile) {
	t = {kind = kind, before = -1}
	if kind == .RESERVOIR { t.evidence = 4 }
	return
}

tile_step :: proc "contextless" (t: ^Tile, mask: u16) -> u8 {
	switch t.kind {
	case .QST_V2, .QST_V2_SIGNED:
		return qst_v2(t, mask, t.kind == .QST_V2_SIGNED)
	case .FADING_SUM:
		best := 0
		for &p, i in t.evidence {
			p += abs(correlation(mask, i)) * 16 - (p >> 2)
			if p > t.evidence[best] { best = i }
		}
		return u8(best)
	case .TWO_STRIKES:
		switch {
		case !t.started:
			t.key, t.started = u8(bits.count_trailing_zeros(mask)), true
		case mask >> t.key & 1 == 1:
			t.suspects &= mask
		case t.suspects & mask != 0:
			t.key, t.suspects = u8(bits.count_trailing_zeros(t.suspects & mask)), 0
		case:
			t.suspects |= mask
		}
		return t.key
	case .RESERVOIR:
		return reservoir(t, u8(bits.count_trailing_zeros(mask)) & 15)
	case .LAST_SEEN:
		return u8(bits.count_trailing_zeros(mask))
	}
	return 0
}

@(private)
correlation :: #force_inline proc "contextless" (mask: u16, lane: int) -> i32 { return 16 - 2 * i32(bits.count_ones(mask ~ walsh16(u8(lane)))) }

@(private)
qst_v2 :: proc "contextless" (t: ^Tile, mask: u16, signed: bool) -> u8 {
	size: [LANES]i32
	best := 0
	for &v, i in size {
		v = correlation(mask, i)
		if !signed { v = abs(v) }
		if v > size[best] { best = i }
	}
	if !t.started {
		t.started, t.key = true, u8(best)
		return t.key
	}
	own := size[t.key & 15]
	d := (16 - own) >> 1
	t.level += d * 256 - ((t.level + 8) >> 4)
	top, at := i32(0), 0
	for &e, i in t.evidence {
		e = max(0, e + size[i] - own)
		if e > top { top, at = e, i }
	}
	if top >= NEED[min(t.level >> 11, 16)] { t.key, t.evidence = u8(at), 0 }
	return t.key
}

@(private)
reservoir :: proc "contextless" (t: ^Tile, seen: u8) -> u8 {
	if t.frozen {
		answer := t.key
		if seen == t.key {
			if t.suspicion > 0 { t.suspicion -= 1 }
		} else {
			t.suspicion += 1
			if t.suspicion >= 3 { t^ = tile_start(.RESERVOIR) }
		}
		return answer
	}
	for &p in t.evidence { p -= p >> 2 }
	t.evidence[seen] += 32
	total, best := i32(0), 0
	for p, i in t.evidence {
		total += p
		if p > t.evidence[best] { best = i }
	}
	if t.evidence[best] << 2 >= total * 3 && (t.wins == 0 || i8(best) == t.before) {
		t.wins += 1
		t.before = i8(best)
		if t.wins >= 2 { t.frozen, t.key, t.suspicion, t.wins = true, u8(best), 0, 0 }
	} else {
		t.wins, t.before = 0, -1
	}
	return u8(best)
}

// Hits of a target; with `each`, also per episode.
play_target :: proc "contextless" (kind: Target, blocks: []Block, each: []i32 = nil) -> (hits: int) {
	for &block, n in blocks {
		for e in 0 ..< SIDE {
			tile := tile_start(kind)
			own := 0
			for t in 0 ..< TICKS { own += int(tile_step(&tile, block.mask[t][e]) == block.key[t][e]) }
			hits += own
			if each != nil { each[n * SIDE + e] = i32(own) }
		}
	}
	return
}
