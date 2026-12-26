// Tries every pair of looking distances on random two-way traffic. Seed 1 picks, seed 2 (other tracks) judges.
// delay: ticks that all motors together needed beyond the height they had to cover.
package main

import "core:fmt"
import "core:slice"
import tb "../../../tubulina/src"
import tb2 "../../src"

Row :: struct { delay, waiting, stuck, motors: int, policy: tb2.Policy }

rush :: proc(s: ^u64) -> tb.Track {
	draw :: proc(s: ^u64, below: int) -> int { s^ += 0x9e37_79b9_7f4a_7c15; return int(u128(tb.mix(s^, 0)) * u128(below) >> 64) }
	t, _ := tb.track_init(48 + draw(s, 17))
	for _ in 0..<12 { t.tau[draw(s, 13)] |= 1 << uint(1 + draw(s, t.tip_len - 1)) }
	for t.count < 16 { _ = tb.motor_add(&t, .KINESIN, draw(s, 13), draw(s, 16)) }
	for t.count < 32 { _ = tb.motor_add(&t, .DYNEIN, draw(s, 13), t.tip_len - 1 - draw(s, 16)) }
	return t
}

judge :: proc(policy: tb2.Policy, seed: u64, tracks: int) -> (r: Row) {
	s := seed << 32
	r.policy = policy
	for _ in 0..<tracks {
		t := rush(&s)
		need, spent := 0, 0
		for m in t.motor[:t.count] { need += t.tip_len - 1 - int(m.z) if m.kind == .KINESIN else int(m.z) }
		for t.tick < 400 && tb.track_tally(&t).active > 0 {
			moves := t.moves
			tb2.traffic_step(&t, policy)
			a := tb.track_tally(&t).active
			spent += a
			r.waiting += a - (t.moves - moves)
		}
		r.delay += spent - need
		r.stuck += tb.track_tally(&t).active
		r.motors += t.count
	}
	return r
}

main :: proc() {
	rows: [dynamic]Row
	for a in 1..=16 { for b in 0..=16 { append(&rows, judge({a, b}, 1, 400)) } }
	slice.sort_by(rows[:], proc(a, b: Row) -> bool { return a.delay < b.delay })
	for r in rows[:5] { x := judge(r.policy, 2, 4000); fmt.println("picked", r, "judged", x) }
	fmt.println("a001 rule", judge({1, 0}, 1, 400), judge({1, 0}, 2, 4000))
	fmt.println("(1,1)", judge({1, 1}, 2, 4000))
}
