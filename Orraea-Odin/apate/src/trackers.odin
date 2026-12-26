package apate

import q3 "../../qst-v3/src"
import "core:math/bits"

// The trackers under attack. Those of qst are the sealed code itself, imported.
Kind :: enum u8 {
	NEAREST, // no memory: the key that fits this tick best
	CLIPPED, // the champion of nemesis-a001 on signs
	V2,
	V2_SIGNED,
	V3,
	V3_KNOWN,
	SHIELD, // V3 behind a secret die
	SHIELD_KNOWN,
}

// V3 and what the last WINDOW ticks looked like.
WINDOW :: #config(APATE_WINDOW, 4) // other values are for trials/window.odin only
Shield :: struct {
	v3:    q3.Parity(16, 1),
	count: [16]u16, // mismatches of each key over the window
	past:  [WINDOW]u16,
	at:    u64, // ticks so far
}
#assert(size_of(Shield) % 8 == 0)

State :: struct #raw_union {
	v2:      q3.V2(16, 1),
	using shield: Shield,
	clipped: [16]i32,
	words:   [size_of(Shield) / 8]u64,
}

NONE :: u16(0xFFFF)

// One tick; the answer without any die, or NONE.
track :: proc "contextless" (s: ^State, kind: Kind, mask: u16) -> (key: u16) {
	m := [1]u64{u64(mask)}
	switch kind {
	case .NEAREST, .CLIPPED:
		score: [16]i16
		q3.spectrum(16, 1, m, &score)
		if kind == .CLIPPED { return q3.clipped_signed_step(&s.clipped, &score) }
		for v, i in score {
			if v > score[key] { key = u16(i) }
		}
	case .V2:
		key, _ = q3.v2_step(&s.v2, false, m)
	case .V2_SIGNED:
		key, _ = q3.v2_step(&s.v2, true, m)
	case .V3, .SHIELD:
		if kind == .SHIELD { remember(&s.shield, mask) }
		key, _ = q3.parity_step(&s.v3, q3.Sign.EITHER, m)
	case .V3_KNOWN, .SHIELD_KNOWN:
		if kind == .SHIELD_KNOWN { remember(&s.shield, mask) }
		key, _ = q3.parity_step(&s.v3, q3.Sign.KNOWN, m)
	}
	return
}

@(private)
remember :: proc "contextless" (s: ^Shield, mask: u16) {
	if s.at == 0 { // the first tick stands for the ones before it
		for &p in s.past { p = mask }
		for &c, k in s.count { c = u16(WINDOW * weight(mask ~ walsh(u16(k)))) }
	}
	old := s.past[s.at % WINDOW]
	for &c, k in s.count {
		w := walsh(u16(k))
		c += u16(weight(mask ~ w))
		c -= u16(weight(old ~ w))
	}
	s.past[s.at % WINDOW] = mask
	s.at += 1
}

DIE :: 48 * WINDOW // sides

// Sides on which a key with this many mismatches in the window is the answer. If all shares fit on the die, the answer is
// wrong on at most 8 (sign known) or 9 sides for every mismatch of the truth, whatever the liar does and whatever the
// tracker behind the shield says. Summed over time, a wrong answer costs at least 6 or 16/3 signs, apart from a toll of at
// most 2 or 2 1/4 answers for each change of the truth, when the window still shows the old one.
//
// Why they fit: over one tick this is gone through for all 65,536 masks. The sum of shares is a convex function of the
// mismatches, so an average over several ticks cannot exceed the largest single tick.
//
// Why nobody can ask for more: there is a mask four signs away from four keys (one of them turned). Shown all the time, it
// gives no hint which one is the truth, so whatever a tracker answers is wrong for three of the four on average.
share :: proc "contextless" (kind: Kind, mismatches: int) -> int {
	return max(0, DIE - (9 if kind == .SHIELD else 8) * mismatches)
}

// Sides that go to each key by its share alone.
shares :: proc "contextless" (kind: Kind, count: ^[16]u16) -> (of: [16]int, all: int) {
	for &n, key in of {
		n = share(kind, int(count[key]))
		if kind == .SHIELD { n += share(kind, 16 * WINDOW - int(count[key])) }
		all += n
	}
	return
}

// The answer for one throw: each key on its share, on all other sides the tracker behind the shield.
throw :: proc "contextless" (kind: Kind, count: ^[16]u16, behind: u16, side: int) -> u16 {
	left := side
	of, _ := shares(kind, count)
	for n, key in of {
		if left < n { return u16(key) }
		left -= n
	}
	return behind
}

// Sides on which the answer is wrong; none or all for trackers without a die.
wrong_sides :: proc "contextless" (s: ^State, kind: Kind, behind, truth: u16) -> int {
	if kind < .SHIELD { return DIE if behind != truth else 0 }
	of, all := shares(kind, &s.count)
	return DIE - of[truth & 15] - (DIE - all if behind == truth else 0)
}

walsh :: proc "contextless" (key: u16) -> u16 { return u16(q3.walsh_code(key & 15, 16, 1)[0]) }

// A coarse look at a state, for the liar to keep unlike ones: how careful the tracker is just now, 0..7.
mood :: proc "contextless" (s: ^State, kind: Kind) -> int {
	level := i32(0)
	switch kind {
	case .NEAREST:
		return 0
	case .CLIPPED: // how far the leader is ahead
		first, second := min(i32), min(i32)
		for r in s.clipped {
			if r > first { first, second = r, first } else { second = max(second, r) }
		}
		return int(min(first - second, 7))
	case .V2, .V2_SIGNED:
		level = i32(s.v2.level)
	case .V3, .V3_KNOWN, .SHIELD, .SHIELD_KNOWN:
		level = s.v3.level
	}
	return int(clamp(level >> 12, 0, 7))
}

// Fingerprint of the answer and the evidence. The noise level and the shield's window are left out: states that differ in
// them alone crowd out unlike ones, and the liar gets worse.
print_of :: proc "contextless" (s: ^State, kind: Kind) -> u64 {
	h := u64(7)
	for w in s.words[:5 if kind == .V2 || kind == .V2_SIGNED else 9] { h = q3.mix(h, w) }
	return h
}

weight :: proc "contextless" (m: u16) -> int { return int(bits.count_ones(m)) }
