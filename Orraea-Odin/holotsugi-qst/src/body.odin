package holotsugi_qst

import "core:math/bits"

// The whole memory between two sightings.
Body :: distinct u32
#assert(size_of(Body) == 4)

// One sighting. Every cell counts the broken laws around it, p in the body and q in what it sees. If it sees the value it has,
// it stays. Otherwise it follows its eyes when q <= max(p, 4 - p): when what it sees is no more broken than the body, and a
// cell at peace is curious enough to forgive four. NEAR has only four laws and forgives nothing.
see :: proc "contextless" (body: Body, sighting: u32, family := Family.KIN) -> Body {
	p, q := tally(u32(body), family), tally(sighting, family)
	follow := at_most(q, p)
	if family == .KIN {
		calm := ~(p[0] | p[1] | p[2] | p[3])
		one := p[0] &~ (p[1] | p[2] | p[3])
		follow |= calm & at_most(q, all_cells(4)) | one & at_most(q, all_cells(3))
	} else {
		follow &~= p[0] &~ (p[1] | p[2]) & q[0] // one against one: stay
	}
	return body ~ Body((u32(body) ~ sighting) & follow)
}

// Nothing to see: a cell turns over if that leaves it with fewer broken laws.
rest :: proc "contextless" (body: Body, family := Family.KIN) -> Body {
	return body ~ Body(at_most(all_cells(u32(LAWS[family] >> 1 + 1)), tally(u32(body), family)))
}

// Lost cells, which are known to be lost, come back from any law whose other three cells are there. What is left over is
// reported.
regrow :: proc "contextless" (body: Body, lost: u32, family := Family.KIN) -> (healed: Body, still: u32, beats: int) {
	w := u32(body) &~ lost
	still = lost
	for still != 0 {
		found, value := u32(0), u32(0)
		for k in 0 ..< shapes_of(family) {
			for seat in 0 ..< SEATS[k] {
				sum, hole := u32(0), u32(0)
				for c, i in SHAPES[k] {
					if i == seat { continue }
					x, y := c.x - SHAPES[k][seat].x, c.y - SHAPES[k][seat].y
					sum ~= look(w, x, y)
					hole |= look(still, x, y)
				}
				value |= sum & still &~ (hole | found)
				found |= still &~ hole
			}
		}
		if found == 0 { break }
		w |= value
		still &~= found
		beats += 1
	}
	return Body(w), still, beats
}

NOBODY :: u16(256)

// Reading by resemblance: the byte whose legal sheet is nearest, or NOBODY on a tie.
read :: proc "contextless" (sheet: u32) -> (byte: u16, misses: int) {
	w, code := sheet, u8(0)
	byte, misses = 0, int(bits.count_ones(w))
	for i in u32(1) ..< 256 { // each step turns one bit of the byte
		k := u8(bits.count_trailing_zeros(i))
		code ~= 1 << k
		w ~= ROW_BITS[k]
		n := int(bits.count_ones(w))
		if n < misses { byte, misses = u16(code), n } else if n == misses { byte = NOBODY }
	}
	return
}

// The sheets of the bytes 1, 2, 4 .. 128.
@(rodata)
ROW_BITS := [8]u32{0x6D45_8301, 0xDA8A_0702, 0xB515_0E04, 0x6B2A_1C08, 0xD654_3810, 0xADA8_7020, 0x5B51_E040, 0xB6A2_C180}

// Another record on top, or the same one taken away again. What the body has not yet made up its mind about stays as it is.
add :: proc "contextless" (body: Body, byte: u8) -> Body { return body ~ Body(word(byte)) }
