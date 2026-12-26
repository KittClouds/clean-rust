package holotsugi_qst

import "core:math/bits"

// Rivals that get the same number of noisy signs. All start with the first sighting as it is.

// ---- four copies of the byte, also 4 bytes ----

copies_word :: proc "contextless" (byte: u8) -> u32 { return u32(byte) * 0x0101_0101 }

// Per bit the majority of its four copies; two against two is no answer.
copies_read :: proc "contextless" (w: u32) -> u16 {
	out := u16(0)
	for i in uint(0) ..< 8 {
		n := bits.count_ones(w >> i & 0x0101_0101)
		if n == 2 { return NOBODY }
		if n > 2 { out |= 1 << i }
	}
	return out
}

// Copies with a rule of their own. Per cell: do I see something else, how many of the other copies in the body differ from me, how
// many of the other sighted copies from my sighting; each of the 50 cases flips or stays. trials/rivals climbs over all 50; eight
// climbs in different orders ended here.
COPIES_RULE :: u64(0x6_B18C_2040_008)

copies_see :: proc "contextless" (body, sighting: u32) -> (out: u32) {
	out = body
	for c in uint(0) ..< 32 {
		p, q := u32(0), u32(0)
		for k in uint(1) ..< 4 {
			o := (c + 8 * k) & 31
			p += (body >> c ~ body >> o) & 1
			q += (sighting >> c ~ sighting >> o) & 1
		}
		d := (body ~ sighting) >> c & 1
		out ~= u32(COPIES_RULE >> ((d * 5 + p) * 5 + q) & 1) << c
	}
	return
}

// ---- QST-V3's threshold: evidence at which a change is likelier than bad luck, by the share of wrong signs in 1/128 ----

@(rodata)
NEED := [65]i32{2, 3, 3, 3, 4, 4, 4, 5, 5, 5, 5, 6, 6, 6, 6, 7, 7, 7, 7, 8, 8, 8, 9, 9, 9, 10, 10, 10, 11, 11, 12, 12, 12, 13, 14, 14, 15, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 26, 28, 30, 32, 35, 38, 42, 46, 52, 59, 64, 64, 64, 64, 64, 64, 64, 64}

// ---- an ordinary program in 4 bytes: answer, challenger, evidence, noise ----

Packed :: struct {
	answer, challenger, evidence, level: u8, // level: average share of misses in 1/256
}
#assert(size_of(Packed) == 4)

Packed_Tuning :: struct { scale: i32, shift: uint } // threshold in quarters, memory of the noise average
PACKED_TUNING :: Packed_Tuning{7, 6}

packed_start :: proc "contextless" (sighting: u32) -> Packed {
	b := nearest_low(sighting)
	return {b, b, 0, 38}
}

packed_step :: proc "contextless" (s: ^Packed, sighting: u32, u := PACKED_TUNING) {
	miss :: proc "contextless" (byte: u8, sighting: u32) -> i32 { return i32(bits.count_ones(word(byte) ~ sighting)) }
	own := miss(s.answer, sighting)
	level := i32(s.level)
	level += (own * 8 - level + 1 << (u.shift - 1)) >> u.shift
	s.level = u8(clamp(level, 0, 255))
	evidence := max(0, i32(s.evidence) + 2 * (own - miss(s.challenger, sighting))) if s.challenger != s.answer else 0
	best := nearest_low(sighting)
	if gain := 2 * (own - miss(best, sighting)); gain > evidence { evidence, s.challenger = gain, best }
	need := NEED[min(level >> 1, 64)] * u.scale >> 2
	if evidence > need {
		evidence = max(0, 2 * need - evidence)
		s.answer, s.challenger = s.challenger, s.answer
	}
	s.evidence = u8(min(evidence, 255))
}

// The nearest byte; on a tie the first one that a walk over the bytes in Gray order meets.
nearest_low :: proc "contextless" (sheet: u32) -> u8 {
	w, code, best, misses := sheet, u8(0), u8(0), bits.count_ones(sheet)
	for i in u32(1) ..< 256 {
		k := u8(bits.count_trailing_zeros(i))
		code ~= 1 << k
		w ~= ROW_BITS[k]
		if n := bits.count_ones(w); n < misses { best, misses = code, n }
	}
	return best
}

// ---- the rule of QST-V3 on our 256 sheets: evidence for every byte ----

All :: struct {
	evidence: [256]i16,
	level:    i32, // 1/65536
	answer:   u8,
}

All_Tuning :: struct { scale: i32, shift: uint }
ALL_TUNING :: All_Tuning{4, 3}

all_start :: proc "contextless" (s: ^All, sighting: u32) { s^ = {level = 9830, answer = nearest_low(sighting)} }

all_step :: proc "contextless" (s: ^All, sighting: u32, u := ALL_TUNING) {
	own := i32(bits.count_ones(word(s.answer) ~ sighting))
	s.level += (own * 2048 - s.level) >> u.shift
	w, code, top, leader := sighting, u8(0), i16(0), u8(0)
	for i in u32(0) ..< 256 {
		if i != 0 {
			k := u8(bits.count_trailing_zeros(i))
			code ~= 1 << k
			w ~= ROW_BITS[k]
		}
		e := &s.evidence[code]
		e^ = max(0, e^ + i16(2 * (own - i32(bits.count_ones(w)))))
		if e^ > top { top, leader = e^, code }
	}
	need := i16(NEED[clamp(s.level >> 9, 0, 64)] * u.scale >> 2)
	if top <= need { return }
	over := top - need
	for &e in s.evidence { e = max(0, e - over) }
	s.evidence[s.answer] = max(0, need - over)
	s.answer = leader
	s.evidence[leader] = 0
}

// ---- our own body with one more bit per cell: 8 bytes ----

Firm :: struct {
	body: Body,
	sure: u32,
}
#assert(size_of(Firm) == 8)

Firm_Tuning :: struct { curious, slack, weight, trust: int }
FIRM_TUNING :: Firm_Tuning{7, 1, 5, 8}

// A sure cell counts the sighting's broken laws as `weight` more. A sighting with at most `trust` broken laws makes a cell sure
// if it agrees and unsure if it does not.
firm_see :: proc "contextless" (s: ^Firm, sighting: u32, u := FIRM_TUNING) {
	p, q := tally(u32(s.body), .KIN), tally(sighting, .KIN)
	differs := u32(s.body) ~ sighting
	turn := u32(0)
	for c in uint(0) ..< 32 {
		mine, seen := at(p, c), at(q, c)
		bit := u32(1) << c
		if differs & bit != 0 && seen + u.weight * int(s.sure >> c & 1) <= (u.curious if mine == 0 else mine + u.slack) {
			turn |= bit
		} else if seen <= u.trust {
			s.sure = s.sure | bit if differs & bit == 0 else s.sure &~ bit
		}
	}
	s.body ~= Body(turn)
}
