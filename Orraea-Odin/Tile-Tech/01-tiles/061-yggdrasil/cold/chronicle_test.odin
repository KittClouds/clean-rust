package chronicle

import "core:testing"
import ygg "../src"

// Files with a correct digest that are still wrong.
@(test)
test_redigested_files_are_refused :: proc(t: ^testing.T) {
	c := ygg.chain_begin()
	list := [2]ygg.Ygg_Receipt_64{ygg.op_inv64(&c, 3), ygg.op_inv64(&c, 4)}
	good := encode(list[:], ygg.YGG_ORIGIN)
	defer delete(good)
	redigest :: proc(data: []u8) {
		sum := sha256(data[:len(data) - DIGEST])
		copy(data[len(data) - DIGEST:], sum[:])
	}
	back, ok := decode(good)
	testing.expect(t, ok && back[0] == list[0] && back[1] == list[1])
	delete(back)
	for at in ([9]int{0, 8, 16, 24, HEADER, HEADER + 56, HEADER + 57, HEADER + 58, HEADER + 60}) {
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
	swapped := encode({list[1], list[0]}, ygg.YGG_ORIGIN)
	defer delete(swapped)
	_, ok = decode(swapped)
	testing.expect(t, !ok, "receipts in the wrong order")
	none := encode(nil, ygg.YGG_ORIGIN)
	defer delete(none)
	back, ok = decode(none)
	testing.expect(t, ok && len(back) == 0)
	delete(back)
	_, ok = load("no such file")
	testing.expect(t, !ok)
}
