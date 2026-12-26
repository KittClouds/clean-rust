package qst_v3

// Single targets among sixteen, one lane named on each tick. The same rule: a sighting of another lane adds to its
// evidence, a sighting of the answer takes the same amount from everybody. How much one sighting is worth follows the
// share of sightings that miss the answer.
One_Hot :: struct {
	evidence:    [16]i32,
	level, seen: i32,
	answer:      u8,
}

HIT_NEED :: i32(64)
MISS_START :: i32(13107) // 20 %
MISS_SHIFT :: 7

// Worth of a sighting when i/64 of them miss: 64 / 5.5 * ln(15 (1 - p) / p), rounded down, at least 1.
GAIN := [65]i32{87, 74, 68, 64, 61, 59, 56, 55, 53, 51, 50, 49, 47, 46, 45, 44, 43, 42, 41, 41, 40, 39, 38, 37, 37, 36, 35, 34, 34, 33, 32, 31, 31, 30, 29, 28, 28, 27, 26, 25, 25, 24, 23, 22, 21, 21, 20, 19, 18, 17, 16, 15, 13, 12, 11, 9, 8, 6, 4, 1, 1, 1, 1, 1, 1}

one_hot_step :: proc "contextless" (s: ^One_Hot, lane: u8) -> u8 {
	k := lane & 15
	if s.seen == 0 {
		s.answer, s.level, s.seen = k, MISS_START, 1
		return k
	}
	gain := GAIN[clamp(s.level >> 10, 0, 64)]
	if k == s.answer {
		for &e in s.evidence { e = max(0, e - gain) }
	} else {
		s.evidence[k] += gain
		if s.evidence[k] > HIT_NEED {
			over := s.evidence[k] - HIT_NEED
			for &e in s.evidence { e = max(0, e - over) }
			s.evidence[s.answer & 15] = max(0, HIT_NEED - over)
			s.evidence[k] = 0
			s.answer = k
		}
	}
	s.level += ((0 if k == s.answer else 65536) - s.level) >> MISS_SHIFT
	return s.answer
}
