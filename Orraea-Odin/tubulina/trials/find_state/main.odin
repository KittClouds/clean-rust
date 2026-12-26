// The specification gives cone sizes (315 after 16 ticks; 109, 123 and 99 after 8) but not the starting state they
// belong to. This program looks for a state that shows them all, by annealing single bits. Not part of the library.
package main

import "core:fmt"
import "core:math/bits"
import "core:os"
import "core:strconv"
import "core:time"

State :: [13]u64

rng: u64

next_u64 :: proc() -> u64 {
	rng += 0x9E3779B97F4A7C15
	z := rng
	z = (z ~ (z >> 30)) * 0xBF58476D1CE4E5B9
	z = (z ~ (z >> 27)) * 0x94D049BB133111EB
	return z ~ (z >> 31)
}

half :: proc(w: ^State, phase: int) {
	old := w^
	for p in 0 ..< 13 {
		lt := old[p - 1] if p > 0 else bits.rotate_left64(old[12], 3)
		rt := old[p + 1] if p < 12 else bits.rotate_left64(old[0], -3)
		up := bits.rotate_left64(old[p], -1)
		dn := bits.rotate_left64(old[p], 1)
		mask := u64(0x5555_5555_5555_5555) << uint((p + phase) & 1)
		w[p] = old[p] ~ (((up & lt) ~ (dn | rt) ~ (up ~ rt)) & mask)
	}
}

apart :: proc(a, b: ^State) -> (n: int) {
	for p in 0 ..< 13 {
		n += int(bits.count_ones(a[p] ~ b[p]))
	}
	return
}

cost :: proc(s: ^State, show := false) -> (c: int) {
	base := s^
	one, eight: State
	for t in 1 ..= 16 {
		half(&base, 0)
		half(&base, 1)
		if t == 1 {
			one = base
		}
		if t == 8 {
			eight = base
		}
	}
	fresh, spread: [13]int
	last_state := s^
	last_state[6] ~= 1 << 32
	for _ in 1 ..= 16 {
		half(&last_state, 0)
		half(&last_state, 1)
	}
	last := apart(&last_state, &base)
	for p in 0 ..< 13 {
		w := s^
		w[p] ~= 1 << uint(33 - (p & 1)) // a cell that the first half-step reads
		for t in 1 ..= 8 {
			half(&w, 0)
			half(&w, 1)
			if t == 1 {
				fresh[p] = apart(&w, &one)
			}
			if t == 8 {
				spread[p] = apart(&w, &eight)
			}
		}
		c += 6 * max(0, 5 - fresh[p], fresh[p] - 7) + max(0, 99 - spread[p], spread[p] - 123)
	}
	c += abs(spread[0] - 109) + abs(spread[6] - 123) + abs(spread[12] - 99) + abs(last - 315)
	if show {
		fmt.println(fresh, spread, last)
	}
	return
}

main :: proc() {
	seed, _ := strconv.parse_int(os.args[1])
	rng = u64(seed) * 0xD1B54A32D192ED03
	start := time.tick_now()
	best := 1 << 30
	for time.duration_seconds(time.tick_since(start)) < 50 {
		s: State
		for &x in s {
			x = next_u64()
		}
		c := cost(&s)
		steps := 60000
		for i in 0 ..< steps {
			t := s
			for _ in 0 ..= int(next_u64() & 1) {
				r := next_u64()
				t[(r >> 32) % 13] ~= 1 << (r & 63)
			}
			d := cost(&t)
			heat := 6 * f64(steps - i) / f64(steps)
			if d <= c || f64(d - c) < heat * f64(next_u64() >> 40) / f64(1 << 24) * 2 {
				s, c = t, d
			}
			if c < best {
				best = c
				fmt.println("best", best, "after", int(time.duration_seconds(time.tick_since(start))), "s")
				if c == 0 {
					for x in s {
						fmt.printf("0x%16x ", x)
					}
					_ = cost(&s, true)
					return
				}
			}
			if i & 255 == 0 && time.duration_seconds(time.tick_since(start)) > 50 {
				break
			}
		}
	}
}
