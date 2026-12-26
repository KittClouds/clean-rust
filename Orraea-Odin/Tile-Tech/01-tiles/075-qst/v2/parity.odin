package qst_v2

import qst "../src"
import "core:math/bits"
import "core:simd"

@(private)
Row :: #simd[16]i16
@(private)
Bits :: #simd[16]u16

// Hidden parity over K = 64 * WORDS signs (or 16 in one word). Every key collects evidence against the current answer:
// its score minus the answer's score, never below zero. A key that collects enough becomes the answer.
//
// The answer alone tells when no transform is needed. If d of K signs disagree with it (or K - d, whichever is less),
// it scores K - 2d and, because Walsh rows differ in exactly K/2 places, no other key scores above 2d. So no evidence
// grows by more than 4d - K, and when that wipes out the largest one, all of them become exactly zero.
Parity :: struct($K: int, $W: int) {
	code:     [W]u64, // signs of the current answer
	evidence: [K]i16,
	top:      i16, // largest evidence
	key:      u16,
	started:  bool,
	level:    u16, // fading average of d, in 1/64 of K/256
}

Policy :: struct {
	fixed: i16, // evidence needed to switch; 0 = follow the measured noise
	eager: bool, // transform on every tick, for comparison
}

// Evidence needed, by share of wrong signs in 1/32. Fixed on the tuning seeds, see trials/tune-v2.json.
NEED := [17]i16{12, 12, 12, 12, 12, 12, 12, 14, 16, 18, 22, 26, 34, 48, 64, 80, 80}

@(private)
BASIS := [6]u64{0xAAAA_AAAA_AAAA_AAAA, 0xCCCC_CCCC_CCCC_CCCC, 0xF0F0_F0F0_F0F0_F0F0, 0xFF00_FF00_FF00_FF00, 0xFFFF_0000_FFFF_0000, 0xFFFF_FFFF_0000_0000}

walsh_code :: proc "contextless" (key: u16, $K, $W: int) -> (code: [W]u64) {
	line := u64(0)
	for b, i in BASIS { line ~= b & -u64(key >> uint(i) & 1) }
	for &c, w in code { c = line ~ -u64(bits.count_ones((key >> 6) & u16(w)) & 1) }
	when K < 64 { code[0] &= 1 << uint(K) - 1 }
	return
}

// Negates the lanes named in LANES.
@(private)
flip :: #force_inline proc "contextless" (x: Row, $LANES: u16) -> Row {
	M :: Row{-i16(LANES >> 0 & 1), -i16(LANES >> 1 & 1), -i16(LANES >> 2 & 1), -i16(LANES >> 3 & 1), -i16(LANES >> 4 & 1), -i16(LANES >> 5 & 1), -i16(LANES >> 6 & 1), -i16(LANES >> 7 & 1), -i16(LANES >> 8 & 1), -i16(LANES >> 9 & 1), -i16(LANES >> 10 & 1), -i16(LANES >> 11 & 1), -i16(LANES >> 12 & 1), -i16(LANES >> 13 & 1), -i16(LANES >> 14 & 1), -i16(LANES >> 15 & 1)}
	return (x ~ M) - M
}

// Row agreement of the observed signs with every Walsh row.
spectrum :: proc "contextless" ($K, $W: int, mask: [W]u64, out: ^[K]i16) {
	BITS :: Bits{1, 2, 4, 8, 16, 32, 64, 128, 256, 512, 1024, 2048, 4096, 8192, 16384, 32768}
	v: [K >> 4]Row = ---
	for &x, i in v {
		on := transmute(Row)simd.lanes_ne(Bits(u16(mask[i >> 2] >> (uint(i & 3) << 4))) & BITS, Bits(0)) // minus one where set
		x = Row(1) + on + on
		x = simd.shuffle(x, x, 0, 0, 2, 2, 4, 4, 6, 6, 8, 8, 10, 10, 12, 12, 14, 14) + flip(simd.shuffle(x, x, 1, 1, 3, 3, 5, 5, 7, 7, 9, 9, 11, 11, 13, 13, 15, 15), 0xAAAA)
		x = simd.shuffle(x, x, 0, 1, 0, 1, 4, 5, 4, 5, 8, 9, 8, 9, 12, 13, 12, 13) + flip(simd.shuffle(x, x, 2, 3, 2, 3, 6, 7, 6, 7, 10, 11, 10, 11, 14, 15, 14, 15), 0xCCCC)
		x = simd.shuffle(x, x, 0, 1, 2, 3, 0, 1, 2, 3, 8, 9, 10, 11, 8, 9, 10, 11) + flip(simd.shuffle(x, x, 4, 5, 6, 7, 4, 5, 6, 7, 12, 13, 14, 15, 12, 13, 14, 15), 0xF0F0)
		x = simd.shuffle(x, x, 0, 1, 2, 3, 4, 5, 6, 7, 0, 1, 2, 3, 4, 5, 6, 7) + flip(simd.shuffle(x, x, 8, 9, 10, 11, 12, 13, 14, 15, 8, 9, 10, 11, 12, 13, 14, 15), 0xFF00)
	}
	for h := 1; h < len(v); h <<= 1 {
		for i := 0; i < len(v); i += h << 1 {
			for j in i ..< i + h { v[j], v[j + h] = v[j] + v[j + h], v[j] - v[j + h] }
		}
	}
	out^ = transmute([K]i16)v
}

parity_step :: proc "contextless" (s: ^Parity($K, $W), policy: Policy, mask: [W]u64) -> (key: u16, whts: u32) {
	score: [K]i16 = ---
	if !s.started {
		spectrum(K, W, mask, &score)
		best := 0
		for v, i in score {
			if abs(v) > abs(score[best]) { best = i }
		}
		settle(s, u16(best))
		s.started = true
		return s.key, 1
	}
	d := i32(0)
	for c, w in s.code { d += i32(bits.count_ones(c ~ mask[w])) }
	d = min(d, i32(K) - d)
	SCALE :: 256 when K == 16 else 64 when K == 64 else 16
	level := i32(s.level)
	level += d * SCALE - ((level + 8) >> 4)
	s.level = u16(level)
	if !policy.eager && i32(s.top) <= i32(K) - 4 * d {
		if s.top != 0 {
			s.evidence = 0
			s.top = 0
		}
		return s.key, 0
	}
	spectrum(K, W, mask, &score)
	own := abs(score[int(s.key) & (K - 1)])
	rows := transmute([K >> 4]Row)score
	gained := transmute([K >> 4]Row)s.evidence
	high := Row(0)
	for &e, i in gained {
		e = simd.max(Row(0), e + simd.abs(rows[i]) - Row(own))
		high = simd.max(high, e)
	}
	s.evidence = transmute([K]i16)gained
	top := simd.reduce_max(high)
	s.top = top
	need := policy.fixed if policy.fixed != 0 else NEED[min(level >> 11, 16)]
	if top >= need {
		for e, i in s.evidence {
			if e == top {
				settle(s, u16(i))
				break
			}
		}
	}
	return s.key, 1
}

@(private)
settle :: proc "contextless" (s: ^Parity($K, $W), key: u16) {
	s.key = key
	s.code = walsh_code(key, K, W)
	s.evidence = 0
	s.top = 0
}

// The 16-sign form with a sealed receipt.
parity16_step :: proc "contextless" (s: ^Parity(16, 1), chain: ^qst.Qst_Chain, policy: Policy, mask: u16) -> (r: qst.Qst_Receipt_64) {
	old, started := s.key, s.started
	key, whts := parity_step(s, policy, [1]u64{u64(mask)})
	dot := i64(16) - 2 * i64(bits.count_ones(s.code[0] ~ u64(mask)))
	r = {mode = .V2_PARITY, status = .FROZEN_CRYSTAL if whts == 0 else .COHERENT_ACTIVE, result_u64 = u64(key), emitted_sym_u8 = u8(key), aux_u64 = u64(mask), peak_mag_u64 = u64(dot * dot), norm_sq_u64 = 256, wht_ops_u32 = whts}
	if whts == 0 { r.flags_u16 += {.MATCHED} }
	if started && old != key { r.flags_u16 += {.SWITCHED} }
	qst.seal(&r, chain)
	return
}
