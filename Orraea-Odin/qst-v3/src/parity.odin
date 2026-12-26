package qst_v3

import "core:math/bits"
import "core:simd"

// A hidden key behind K = 64 * WORDS noisy signs (or 16 in one word). Every guess collects evidence against the current
// answer, never below zero. Three things differ from QST-V2:
//
//   1. A key with its signs as they are and the same key with all signs turned are two guesses, not one. V2 drops the sign
//      of every correlation, and with it the fact that the sign stays put.
//   2. When the answer changes, nothing is forgotten: every guess keeps its distance to the new answer, down to zero.
//      Evidence is so a counter with a floor (zero) and a ceiling (the threshold, where the answer itself stands).
//   3. The threshold is the evidence at which a change becomes likelier than bad luck, for the share of wrong signs seen
//      so far.

Sign :: enum u8 {
	EITHER, // the signal may arrive with all signs turned
	KNOWN, // it never does
}

Parity :: struct($K: int, $W: int) {
	code:    [W]u64, // signs of the current answer, turned if it is turned
	as_is:   [K]i16, // evidence for each key
	turned:  [K]i16, // and for each key with all signs turned; stays zero when the sign is known
	level:   i32, // average share of signs that disagree with the answer, in 1/65536
	seen:    i32,
	top:     i16, // largest evidence
	key:     u16,
	is_turned: bool,
}

LEVEL_START :: i32(9830) // 15 %

// Ticks over which the share of wrong signs is averaged. A tick of 64 signs says enough by itself to be quick about it, and
// a slow average trusts a clean past too long when noise sets in. WIN is for trials/tune_window.odin only.
@(private)
WIN :: i32(#config(WIN, 0))
window_of :: proc "contextless" ($K: int) -> i32 { return WIN if WIN != 0 else 24 if K == 16 else 8 }

// Evidence needed at a share of wrong signs of i/128: 7 / ln((1 - p) / p) * 2, rounded down, at most 64.
NEED := [65]i16{2, 3, 3, 3, 4, 4, 4, 5, 5, 5, 5, 6, 6, 6, 6, 7, 7, 7, 7, 8, 8, 8, 9, 9, 9, 10, 10, 10, 11, 11, 12, 12, 12, 13, 14, 14, 15, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 26, 28, 30, 32, 35, 38, 42, 46, 52, 59, 64, 64, 64, 64, 64, 64, 64, 64}

need_at :: proc "contextless" (level: i32, $K: int) -> i16 {
	need := NEED[clamp(level >> 9, 0, 64)]
	return min(need, 40) when K == 16 else need
}

// Moves the average: a plain mean over the first ticks, then a fading one.
@(private)
follow :: proc "contextless" (level, seen: ^i32, share, window: i32) {
	w := window
	if seen^ < window {
		seen^ += 1
		w = min(seen^ + 3, window)
	}
	level^ += (share - level^) / w
}

// `eager` transforms on every tick; the state must come out the same.
//
// Without a transform: if d of K signs disagree with the answer, it scores K - 2d. Walsh rows differ in exactly K/2 places,
// so no other guess, turned or not, scores above 2d, and no evidence grows by more than 4d - K. When that wipes out the
// largest one, all of it becomes exactly zero and the answer stays.
parity_step :: proc "contextless" (s: ^Parity($K, $W), sign: Sign, mask: [W]u64, eager := false) -> (key: u16, transforms: u32) {
	score: [K]i16 = ---
	if s.seen == 0 {
		spectrum(K, W, mask, &score)
		best := 0
		for v, i in score {
			if size(v, sign) > size(score[best], sign) { best = i }
		}
		settle(s, u16(best), sign == .EITHER && score[best] < 0)
		s.level, s.seen = LEVEL_START, 1
		return s.key, 1
	}
	d := i32(0)
	for c, w in s.code { d += i32(bits.count_ones(c ~ mask[w])) }
	SHARE :: i32(65536 / K)
	follow(&s.level, &s.seen, d * SHARE, window_of(K))
	if !eager && i32(s.top) <= i32(K) - 4 * d {
		if s.top != 0 { s.as_is, s.turned, s.top = 0, 0, 0 }
		return s.key, 0
	}
	spectrum(K, W, mask, &score)
	own := i16(i32(K) - 2 * d)
	rows := transmute([K >> 4]Row)score
	a, b := transmute([K >> 4]Row)s.as_is, transmute([K >> 4]Row)s.turned
	high := Row(0)
	for &e, i in a {
		e = simd.max(Row(0), e + rows[i] - Row(own))
		high = simd.max(high, e)
	}
	if sign == .EITHER {
		for &e, i in b {
			e = simd.max(Row(0), e - rows[i] - Row(own))
			high = simd.max(high, e)
		}
	}
	top := simd.reduce_max(high)
	need := need_at(s.level, K)
	if top > need {
		// The leader becomes the answer and stands at the threshold; everybody else keeps the distance to it.
		over := top - need
		s.as_is, s.turned = transmute([K]i16)a, transmute([K]i16)b
		new, new_turned := 0, false
		for i in 0 ..< 2 * K {
			if (s.as_is[i] if i < K else s.turned[i - K]) == top {
				new, new_turned = i & (K - 1), i >= K
				break
			}
		}
		high = Row(0)
		for &e in a { e = simd.max(Row(0), e - Row(over)) }
		for &e in b { e = simd.max(Row(0), e - Row(over)) }
		s.as_is, s.turned = transmute([K]i16)a, transmute([K]i16)b
		old := int(s.key)
		if s.is_turned { s.turned[old] = max(0, need - over) } else { s.as_is[old] = max(0, need - over) }
		if new_turned { s.turned[new] = 0 } else { s.as_is[new] = 0 }
		settle(s, u16(new), new_turned)
		a, b = transmute([K >> 4]Row)s.as_is, transmute([K >> 4]Row)s.turned
		for e, i in a { high = simd.max(high, simd.max(e, b[i])) }
		s.top = simd.reduce_max(high)
		return s.key, 1
	}
	s.as_is, s.turned, s.top = transmute([K]i16)a, transmute([K]i16)b, top
	return s.key, 1
}

@(private)
size :: #force_inline proc "contextless" (v: i16, sign: Sign) -> i16 { return abs(v) if sign == .EITHER else v }

@(private)
settle :: proc "contextless" (s: ^Parity($K, $W), key: u16, turned: bool) {
	s.key, s.is_turned = key, turned
	s.code = walsh_code(key, K, W)
	if turned {
		for &c in s.code { c = ~c }
		when K < 64 { s.code[0] &= 1 << uint(K) - 1 }
	}
}
