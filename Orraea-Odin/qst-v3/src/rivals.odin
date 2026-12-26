package qst_v3

import "core:math/bits"
import "core:simd"

// What V3 is measured against, written out again so that this package stands alone. The gates hold V2 and the two strikes
// to the scores in the sealed receipt of qst, and the clipped counters to those in the sealed receipt of nemesis.

V2 :: struct($K: int, $W: int) {
	code:     [W]u64,
	evidence: [K]i16,
	top:      i16,
	key:      u16,
	started:  bool,
	level:    u16,
}

V2_NEED := [17]i16{12, 12, 12, 12, 12, 12, 12, 14, 16, 18, 22, 26, 34, 48, 64, 80, 80}

@(private)
v2_size :: #force_inline proc "contextless" (v: i16, signed: bool) -> i16 { return v if signed else abs(v) }

// QST-V2; with `signed` the same rule on correlations that keep their sign.
v2_step :: proc "contextless" (s: ^V2($K, $W), signed: bool, mask: [W]u64) -> (key: u16, whts: u32) {
	score: [K]i16
	if !s.started {
		spectrum(K, W, mask, &score)
		best := 0
		for v, i in score {
			if v2_size(v, signed) > v2_size(score[best], signed) { best = i }
		}
		v2_settle(s, u16(best))
		s.started = true
		return s.key, 1
	}
	d := i32(0)
	for c, w in s.code { d += i32(bits.count_ones(c ~ mask[w])) }
	if !signed { d = min(d, i32(K) - d) }
	SCALE :: 256 when K == 16 else 64 when K == 64 else 16
	level := i32(s.level)
	level += d * SCALE - ((level + 8) >> 4)
	s.level = u16(level)
	if i32(s.top) <= i32(K) - 4 * d {
		if s.top != 0 {
			s.evidence = 0
			s.top = 0
		}
		return s.key, 0
	}
	spectrum(K, W, mask, &score)
	own := v2_size(score[int(s.key) & (K - 1)], signed)
	rows := transmute([K >> 4]Row)score
	gained := transmute([K >> 4]Row)s.evidence
	high := Row(0)
	for &e, i in gained {
		e = simd.max(Row(0), e + (rows[i] if signed else simd.abs(rows[i])) - Row(own))
		high = simd.max(high, e)
	}
	s.evidence = transmute([K]i16)gained
	top := simd.reduce_max(high)
	s.top = top
	need := V2_NEED[min(level >> 11, 16)]
	if top >= need {
		for e, i in s.evidence {
			if e == top {
				v2_settle(s, u16(i))
				break
			}
		}
	}
	return s.key, 1
}

@(private)
v2_settle :: proc "contextless" (s: ^V2($K, $W), key: u16) {
	s.key = key
	s.code = walsh_code(key, K, W)
	s.evidence = 0
	s.top = 0
}

Strikes :: struct {
	suspects: u16,
	answer:   u8,
	started:  bool,
}

strikes_step :: proc "contextless" (s: ^Strikes, lane: u8) -> u8 {
	bit := u16(1) << (lane & 15)
	switch {
	case !s.started:
		s.answer, s.started = lane, true
	case lane == s.answer:
		s.suspects = 0
	case s.suspects & bit != 0:
		s.answer, s.suspects = lane, 0
	case:
		s.suspects |= bit
	}
	return s.answer
}

// The champions of nemesis-a001 for all noise levels; a tie is no answer.
CLIPPED_NONE :: u16(0xFFFF)

@(private)
alone :: proc "contextless" (r: ^[16]i32) -> u16 {
	best, many := 0, 0
	for v, i in r { if v > r[best] { best = i } }
	for v in r { many += int(v == r[best]) }
	return u16(best) if many == 1 else CLIPPED_NONE
}

// r = x - min(8, 1 - min(r, 8)) on half the correlation.
clipped_signed_step :: proc "contextless" (r: ^[16]i32, score: ^[16]i16) -> u16 {
	for &v, i in r { v = i32(score[i] >> 1) - min(8, 1 - min(v, 8)) }
	return alone(r)
}

// r = max(1, min(16, r + x)) - 2, x = 8 for the lane named.
clipped_hot_step :: proc "contextless" (r: ^[16]i32, lane: u8) -> u16 {
	for &v, i in r { v = max(1, min(16, v + (8 if i == int(lane) else 0))) - 2 }
	return alone(r)
}
