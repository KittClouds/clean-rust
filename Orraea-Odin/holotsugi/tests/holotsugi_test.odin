package holotsugi_tests

import "core:testing"
import ht "../src"

@(test)
one_row_brings_back_the_rest :: proc(t: ^testing.T) {
	for v in 0..<256 {
		s := ht.sow(u8(v))
		for y in uint(0)..<8 {
			row := u64(0xFF) << (8 * y)
			got, lost, beats := ht.regrow(ht.Sheet(u64(s) & row), ht.Cells(~row))
			testing.expect(t, got == s && lost == 0 && beats == 7)
		}
	}
}

@(test)
nothing_wrong_nothing_done :: proc(t: ^testing.T) {
	for v in 0..<256 {
		s := ht.sow(u8(v))
		got, sound := ht.doubt(s)
		testing.expect(t, sound && got == s && ht.broken(s) == 0)
		same, lost, beats := ht.regrow(s, 0)
		testing.expect(t, same == s && lost == 0 && beats == 0)
	}
}

@(test)
a_wrong_cell_breaks_its_four_ts :: proc(t: ^testing.T) {
	for i in uint(0)..<64 {
		x, y := i & 7, i >> 3
		want := u64(1) << i | 1 << ((x + 1) & 7 + 8 * y) | 1 << ((x + 7) & 7 + 8 * y) | 1 << (x + 8 * ((y + 7) & 7))
		testing.expect(t, u64(ht.broken(ht.Sheet(1 << i))) == want)
	}
}

@(test)
piles_do_not_care_for_order :: proc(t: ^testing.T) {
	a := ht.add(ht.add(ht.sow(1), 200), 77)
	b := ht.add(ht.add(ht.sow(77), 1), 200)
	testing.expect(t, a == b && ht.add(ht.add(a, 200), 77) == ht.sow(1))
}

@(test)
damage_beyond_the_limit_is_not_hidden :: proc(t: ^testing.T) {
	// 24 cells changed in the right places make another sheet. No check inside the 8 bytes can see that.
	other, sound := ht.read(ht.add(ht.sow(9), 1))
	testing.expect(t, sound && other == 8)
}
