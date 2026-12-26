package cold

import "core:testing"
import fm "../src"

// Files with a correct digest that are still wrong.
@(test)
test_redigested_files_are_refused :: proc(t: ^testing.T) {
	c := fm.chain_begin()
	s: fm.State
	_ = fm.state_init(&s, 1)
	cost := [1]i32{7}
	list := [2]fm.Ferryman_Receipt_64{fm.op_lapjv(&c, &s, cost[:]), fm.op_lapjv(&c, &s, nil)}
	good := encode(list[:], fm.FERRYMAN_ORIGIN)
	defer delete(good)
	redigest :: proc(data: []u8) {
		sum := sha256(data[:len(data) - DIGEST])
		copy(data[len(data) - DIGEST:], sum[:])
	}
	back, ok := decode(good)
	testing.expect(t, ok && back[0] == list[0] && back[1] == list[1])
	delete(back)
	for at in ([10]int{0, 8, 16, 24, HEADER, HEADER + 40, HEADER + 60, HEADER + 61, HEADER + 62, HEADER + 63}) {
		old := good[at]
		good[at] = old + 100
		redigest(good)
		_, ok = decode(good)
		testing.expectf(t, !ok, "byte %d", at)
		good[at] = old
	}
	redigest(good)
	back, ok = decode(good)
	testing.expect(t, ok)
	delete(back)
	swapped := encode({list[1], list[0]}, fm.FERRYMAN_ORIGIN)
	defer delete(swapped)
	_, ok = decode(swapped)
	testing.expect(t, !ok, "receipts in the wrong order")
	none := encode(nil, fm.FERRYMAN_ORIGIN)
	defer delete(none)
	back, ok = decode(none)
	testing.expect(t, ok && len(back) == 0)
	delete(back)
	_, ok = load("no such file")
	testing.expect(t, !ok)
}
