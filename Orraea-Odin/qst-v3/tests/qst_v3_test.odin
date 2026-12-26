package qst_v3_test

import cold "../cold"
import q3 "../src"
import "core:math/bits"
import "core:testing"

@(test)
spectrum_counts_agreements :: proc(t: ^testing.T) {
	rng := q3.Rng{4}
	score: [256]i16
	for _ in 0 ..< 20 {
		mask: [4]u64
		for &m in mask { m = q3.next(&rng) }
		q3.spectrum(256, 4, mask, &score)
		for k in 0 ..< 256 {
			sum := 0
			for i in 0 ..< 256 { sum += 1 - 2 * int((mask[i >> 6] >> uint(i & 63) & 1) ~ u64(bits.count_ones(uint(i & k)) & 1)) }
			testing.expect_value(t, int(score[k]), sum)
		}
	}
}

// The rule written out one guess at a time: 2K guesses, the second half with all signs turned.
Slow :: struct {
	evidence: [128]int,
	answer:   int,
	level:    int,
	seen:     int,
}

slow_step :: proc(s: ^Slow, k: int, either: bool, mask: u64) -> int {
	guesses := 2 * k if either else k
	score: [128]int
	for g in 0 ..< guesses {
		for i in 0 ..< k { score[g] += 1 - 2 * int((mask >> uint(i) & 1) ~ u64(bits.count_ones(uint(i & g & (k - 1))) & 1) ~ u64(g / k)) }
	}
	best := 0
	if s.seen == 0 {
		for v, g in score[:guesses] { if v > score[best] { best = g } }
		// Of two equal sizes the smaller key counts.
		for g in 0 ..< guesses { if score[g] == score[best] && g % k < best % k { best = g } }
		s.answer, s.seen, s.level = best, 1, 9830
		return best % k
	}
	own := score[s.answer]
	window := 24 if k == 16 else 8
	w := window
	if s.seen < window {
		s.seen += 1
		w = min(s.seen + 3, window)
	}
	s.level += ((k - own) / 2 * (65536 / k) - s.level) / w
	for &e, g in s.evidence[:guesses] { e = max(0, e + score[g] - own) }
	for e, g in s.evidence[:guesses] { if e > s.evidence[best] { best = g } }
	need := min(int(q3.NEED[min(s.level >> 9, 64)]), 40 if k == 16 else 64)
	if over := s.evidence[best] - need; over > 0 {
		for &e in s.evidence[:guesses] { e = max(0, e - over) }
		s.evidence[s.answer] = max(0, need - over)
		s.evidence[best] = 0
		s.answer = best
	}
	return s.answer % k
}

@(test)
fast_rule_is_the_slow_rule :: proc(t: ^testing.T) {
	compare :: proc(t: ^testing.T, $K: int, sign: q3.Sign) {
		rng := q3.Rng{u64(K) * 3 + u64(sign)}
		s: q3.Parity(K, 1)
		slow: Slow
		changes := 0
		for n in 0 ..< 6000 {
			if n % 300 == 0 { s, slow = {}, {} }
			mask := q3.walsh_code(u16(n / 40 * 7) % u16(K), K, 1)[0]
			for i in uint(0) ..< uint(K) { if q3.chance(&rng, u32(n / 300) * 3 % 50) { mask ~= 1 << i } }
			if n / 90 % 2 == 1 { mask = ~mask }
			when K < 64 { mask &= 1 << uint(K) - 1 }
			was := s.key
			key, _ := q3.parity_step(&s, sign, [1]u64{mask})
			changes += int(was != key)
			want := slow_step(&slow, K, sign == .EITHER, mask)
			same := int(key) == want && int(s.level) == slow.level && int(s.is_turned) == slow.answer / K
			for g in 0 ..< K { same &&= int(s.as_is[g]) == slow.evidence[g] && int(s.turned[g]) == slow.evidence[g + K] }
			testing.expect(t, same)
			if !same { return }
		}
		testing.expect(t, changes > 100)
	}
	compare(t, 16, .EITHER)
	compare(t, 16, .KNOWN)
	compare(t, 64, .EITHER)
	compare(t, 64, .KNOWN)
}

@(test)
threshold_grows_with_noise :: proc(t: ^testing.T) {
	testing.expect_value(t, q3.need_at(0, 16), i16(2))
	testing.expect_value(t, q3.need_at(65536, 16), i16(40))
	testing.expect_value(t, q3.need_at(65536, 64), i16(64))
	for i in 1 ..= 64 { testing.expect(t, q3.NEED[i] >= q3.NEED[i - 1] && q3.GAIN[i] <= q3.GAIN[i - 1] && q3.GAIN[i] > 0) }
}

@(test)
sign_is_part_of_the_answer :: proc(t: ^testing.T) {
	either, known: q3.Parity(16, 1)
	code := q3.walsh_code(9, 16, 1)
	turned := [1]u64{~code[0] & 65535}
	for _ in 0 ..< 5 {
		key, _ := q3.parity_step(&either, q3.Sign.EITHER, turned)
		testing.expect(t, key == 9 && either.is_turned)
		key, _ = q3.parity_step(&known, q3.Sign.KNOWN, turned)
		testing.expect(t, key != 9 && !known.is_turned)
	}
	key, n := q3.parity_step(&either, q3.Sign.EITHER, turned)
	testing.expect(t, key == 9 && n == 0) // nothing to weigh, no transform
	for _ in 0 ..< 4 { key, _ = q3.parity_step(&either, q3.Sign.EITHER, code) }
	testing.expect(t, key == 9 && !either.is_turned)
}

@(test)
one_hot_waits_longer_in_noise :: proc(t: ^testing.T) {
	calm, wild: q3.One_Hot
	for _ in 0 ..< 400 {
		q3.one_hot_step(&calm, 3)
		q3.one_hot_step(&wild, 3)
	}
	wild.level = 45000
	until :: proc(s: ^q3.One_Hot) -> (n: int) {
		for q3.one_hot_step(s, 8) != 8 { n += 1 }
		return n + 1
	}
	testing.expect_value(t, until(&calm), 1)
	testing.expect_value(t, until(&wild), 4)
	testing.expect(t, calm.evidence[3] > 0 && calm.evidence[8] == 0) // the old answer is not forgotten
	s: q3.One_Hot
	testing.expect_value(t, q3.one_hot_step(&s, 5), u8(5))
	q3.one_hot_step(&s, 7)
	testing.expect_value(t, s.evidence[7], q3.GAIN[q3.MISS_START >> 10])
	q3.one_hot_step(&s, 5)
	testing.expect_value(t, s.evidence[7], i32(1)) // the miss made a sighting worth one less
}

@(test)
rivals_do_what_they_say :: proc(t: ^testing.T) {
	two: q3.Strikes
	answers := [?]u8{3, 3, 7, 7, 7, 7}
	for lane, i in ([?]u8{3, 7, 7, 4, 7, 4}) { testing.expect_value(t, q3.strikes_step(&two, lane), answers[i]) }
	r: [16]i32
	testing.expect_value(t, q3.clipped_hot_step(&r, 6), u16(6))
	testing.expect_value(t, r[6], i32(6))
	testing.expect_value(t, r[5], i32(-1))
	r = {}
	testing.expect_value(t, q3.clipped_hot_step(&r, 99), q3.CLIPPED_NONE)
}

@(test)
clear_means_three_standard_errors :: proc(t: ^testing.T) {
	a, b: [q3.EPISODES]i32
	testing.expect(t, !q3.clearly_better(&a, &b))
	for i in 0 ..< 9 { a[i] = 1 }
	testing.expect(t, !q3.clearly_better(&a, &b)) // 81 against 9 * 9
	a[9] = 1
	testing.expect(t, q3.clearly_better(&a, &b))
	testing.expect(t, !q3.clearly_better(&b, &a))
}

@(test)
receipts_replay_from_their_inputs :: proc(t: ^testing.T) {
	for mode in q3.Mode {
		s := q3.Tracker{mode = mode}
		chain := cold.start(mode)
		receipts: [6]q3.Receipt_64
		for &r, i in receipts { r = q3.step(&s, &chain, u64(i * i) if i != 4 else 1 << 20) }
		testing.expect(t, receipts[4].status == .REFUSED && receipts[4].answer == 0)
		image := make([]u8, cold.snapshot_bytes(6))
		defer delete(image)
		testing.expect(t, cold.encode(mode, chain, receipts[:], image))
		back, c, fault := cold.decode(image)
		testing.expect(t, fault == .NONE && back == s && c == chain)
		testing.expect(t, !cold.encode(mode, chain, receipts[:5], image[:cold.snapshot_bytes(5)]))
	}
}

@(test)
unknown_mode_is_refused :: proc(t: ^testing.T) {
	image: [cold.HEAD + cold.DIGEST]u8
	for mode in 0 ..< 4 {
		m := q3.Mode(mode)
		testing.expect(t, cold.encode(m, cold.start(m), {}, image[:]))
		_, _, fault := cold.decode(image[:])
		testing.expect_value(t, fault, cold.Fault.HEADER if mode == 3 else cold.Fault.NONE)
	}
}
