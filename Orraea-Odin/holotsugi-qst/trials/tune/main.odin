// Constants of the rivals and of the 8-byte body, set on the streams on which our rule was found; judged on the ones it was judged on.
package tune

import hq "../../src"
import "core:fmt"

Set :: struct { sight: []u32, byte: []u8 }

draw :: proc(set, episodes: int) -> (out: [30]Set) {
	for dwell, i in ([3]int{20, 50, 200}) {
		rng := hq.Rng{u64(dwell) << 32 | u64(set)}
		for l in 0..<10 {
			s := &out[i * 10 + l]
			s.sight, s.byte = make([]u32, episodes * 200), make([]u8, episodes * 200)
			byte := u8(0)
			for t in 0..<episodes * 200 {
				wrong := hq.noise(&rng, u32(5 * l))
				if t % dwell == 0 { byte ~= u8(1 + hq.below(&rng, 255)) }
				s.sight[t], s.byte[t] = hq.word(byte) ~ wrong, byte
			}
		}
	}
	return
}

Tuning :: union { hq.Packed_Tuning, hq.All_Tuning, hq.Firm_Tuning, hq.Family }

score :: proc(sets: ^[30]Set, u: Tuning) -> (n: int) {
	for set in sets {
		p: hq.Packed; a: hq.All; f: hq.Firm; b: hq.Body
		for s, t in set.sight {
			first := t % 200 == 0
			got: u16
			switch v in u {
			case hq.Packed_Tuning: if first { p = hq.packed_start(s) } else { hq.packed_step(&p, s, v) }; got = u16(p.answer)
			case hq.All_Tuning: if first { hq.all_start(&a, s) } else { hq.all_step(&a, s, v) }; got = u16(a.answer)
			case hq.Firm_Tuning: if first { f = {hq.Body(s), 0} } else { hq.firm_see(&f, s, v) }; got, _ = hq.read(u32(f.body))
			case hq.Family: b = hq.Body(s) if first else hq.see(b, s, v); got, _ = hq.read(u32(b))
			}
			n += int(got == u16(set.byte[t]))
		}
	}
	return
}

main :: proc() {
	learn, judge := draw(1, 4), draw(2, 30)
	best_of :: proc(learn, judge: ^[30]Set, list: []Tuning) {
		best, at := -1, 0
		for u, i in list { if n := score(learn, u); n > best { best, at = n, i } }
		fmt.println(list[at], "learned", best, "of 24000, judged", score(judge, list[at]), "of 180000")
	}
	for family in hq.Family { best_of(&learn, &judge, {family}) }
	packed, all, firm: [dynamic]Tuning
	for scale in i32(2)..=10 { for shift in uint(2)..=6 { append(&packed, hq.Packed_Tuning{scale, shift}); append(&all, hq.All_Tuning{scale, shift}) } }
	for curious in 4..=8 { for slack in 0..=2 { for weight in 1..=6 { for trust in 3..=8 { append(&firm, hq.Firm_Tuning{curious, slack, weight, trust}) } } } }
	best_of(&learn, &judge, packed[:])
	best_of(&learn, &judge, all[:])
	best_of(&learn, &judge, firm[:])
}
