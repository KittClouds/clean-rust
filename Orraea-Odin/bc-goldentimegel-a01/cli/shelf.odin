package main

import g "../../bc-goldentimegel-a00/src"
import n "../src"

Dice :: struct {s: u64}
roll :: proc(d: ^Dice) -> u64 { d.s += 0x9E37_79B9_7F4A_7C15; z := d.s; z = (z ~ z >> 30) * 0xBF58_476D_1CE4_E5B9; z = (z ~ z >> 27) * 0x94D0_49BB_1331_11EB; return z ~ z >> 31 }
below :: proc(d: ^Dice, m: int) -> int { return int(roll(d) >> 33) % m }

Shelf :: struct {t: n.Nest, keep: []g.Cell, w: n.Bench, e: n.Echo, side: int}
shelf :: proc(ks: []uint, d: ^Dice) -> (s: ^Shelf) {
	s = new(Shelf)
	total, most := n.places_of(ks), uint(0)
	fibres: [n.LAYERS][]g.Cell
	s.side = 1
	for k, i in ks { fibres[i] = make([]g.Cell, g.RUNGS_MAX << (2 * k)); most = max(most, k); s.side <<= k }
	s.t = n.nest_on(ks, make([]g.Cell, n.rungs_of(ks) * total), make([]u32, total), fibres[:len(ks)])
	for i in 0 ..< len(ks) { for &x in s.e.at[i] { x = make([]i32, len(s.t.book[i].cells)) } }
	n.echoes(&s.t, &s.e)
	m := 1 << (2 * most)
	s.w = {{make([]u8, g.CHECKS_MAX * m), make([]g.Cell, g.CHECKS_MAX * m), make([]i32, g.CHECKS_MAX * m), make([]g.Cell, g.RUNGS_MAX * m), make([]u32, m)}, make([]u32, m), make([]u8, total), make([]u8, total), make([][n.LAYERS]u64, total)}
	for r in 0 ..< 2 { for p in 0 ..< total { if n.exists(&s.t, p) { s.t.cells[r * total + p] = roll(d) } } }
	n.settle(&s.t)
	s.keep = make([]g.Cell, len(s.t.cells))
	copy(s.keep, s.t.cells)
	return
}
fresh :: proc(s: ^Shelf) { copy(s.t.cells, s.keep); for &l in s.t.lost { l = 0 } }
same :: proc(s: ^Shelf) -> bool { for c, i in s.keep { if c != s.t.cells[i] { return false } }; return true }
// Where a place lies on the whole picture, and back
where_ :: proc(t: ^n.Nest, p: int) -> (x, y: int) { for i := t.layers - 1; i >= 0; i -= 1 { z := t.book[i].size; c := n.coordinate(t, p, i); x = x << z.k | c & (z.side - 1); y = y << z.k | c >> z.k }; return }
spot :: proc(t: ^n.Nest, x, y: int) -> (p: int) { x, y := x, y; for i in 0 ..< t.layers { z := t.book[i].size; p |= ((y & (z.side - 1)) << z.k | x & (z.side - 1)) << t.shift[i]; x >>= z.k; y >>= z.k }; return }

Hurt :: enum {HOLE, CELLS_GONE, CELLS_WRONG, BITS_WRONG, SAME_WRONG, GONE_AND_WRONG, GELS_GONE, GEL_BLOCK, GELS_LIE, COMB}
// much: side of the hole in 64ths of the picture, or parts of a thousand. COMB: the same places in every small gel, which is where the nest is blind.
hurt :: proc(s: ^Shelf, d: ^Dice, how: Hurt, much: int) -> (gone: int) {
	t := &s.t
	z0 := t.book[0].size
	x0, y0, all := below(d, s.side), below(d, s.side), u32(1) << uint(t.rungs) - 1
	inside :: proc(x, y, x0, y0, side, m: int) -> bool { return (x - x0) & (side - 1) < m && (y - y0) & (side - 1) < m }
	fate := make([]bool, t.total >> (2 * z0.k)); defer delete(fate)
	for &f in fate { f = below(d, 1000) < much }
	for p in 0 ..< t.total {
		if !n.exists(t, p) { continue }
		x, y := where_(t, p)
		#partial switch how {
		case .HOLE: if inside(x, y, x0, y0, s.side, much * s.side >> 6) { t.lost[p] = all }
		case .GEL_BLOCK: o := s.side >> z0.k; if inside(x >> z0.k, y >> z0.k, x0 & (o - 1), y0 & (o - 1), o, much * o >> 6) { t.lost[p] = all }
		case .GELS_GONE: if fate[p >> (2 * z0.k)] { t.lost[p] = all }
		case .COMB: if inside(x & (z0.side - 1), y & (z0.side - 1), x0 & (z0.side - 1), y0 & (z0.side - 1), z0.side, much * z0.side >> 6) { t.lost[p] = all }
		case .GELS_LIE: if fate[p >> (2 * z0.k)] { for r in 0 ..< t.rungs { t.cells[r * t.total + p] = roll(d) } }
		case: for r in 0 ..< t.rungs {
			if below(d, 1000) >= much { continue }
			c := &t.cells[r * t.total + p]
			#partial switch how {
			case .CELLS_GONE: t.lost[p] |= 1 << uint(r)
			case .CELLS_WRONG: c^ ~= roll(d) | 1
			case .BITS_WRONG: c^ ~= 1 << (roll(d) & 63)
			case .SAME_WRONG: c^ ~= 0xFF
			case .GONE_AND_WRONG: if below(d, 2) == 0 { t.lost[p] |= 1 << uint(r) } else { c^ ~= roll(d) | 1 }
			}
		}
		}
	}
	for l, p in t.lost { for r in 0 ..< t.rungs { if l >> uint(r) & 1 != 0 { t.cells[r * t.total + p] = 0xDEAD; gone += 1 } } }
	return
}
