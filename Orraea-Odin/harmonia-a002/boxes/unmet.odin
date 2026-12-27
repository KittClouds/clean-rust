// Tiles neither Harmonia has met. Chosen and wired up before the judging, by reading their code only.
package unmet

import ak "../../anamnesis_kodi/src"
import ha "../../harmonia/src"
import pa "../../paladin/src"
import qs "../../qst/src"
import tw "../../twintsugi-beam-a001/src"
import yg "../../yggdrasil/src"
import "base:runtime"

Tile :: enum u8 {
	ADDRESS_GUARD, // yggdrasil: a 16-bit address in 43 wires, three codes of different strength; says nothing beyond its guarantee
	THREE_COPIES, // yggdrasil: the plain comparison, 48 wires
	LATTICE_BOOK, // anamnesis_kodi: the nearest of 256 origins after 16 steps of a reversible world; says nothing beyond 7 wrong wires
	PALADIN, // paladin: 64 wires, repairs two and refuses the rest
	SMALL_ARRAY_CELL, // twintsugi-beam: 8 wires, repairs one, refuses two
	EIGHT_CELLS, // twintsugi-beam: eight of these cells that vote
	FIRST_QST, // qst: the first tracker, which freezes on an answer and thaws. It has a memory of its own
}

Home :: struct {
	voice:  [256]u64,
	guard:  yg.Aegis_Tables,
	book:   ak.Codebook,
	pal:    pa.Bch64_Tables,
	state:  qs.Qst_State,
	chain:  qs.Qst_Chain,
	kind:   Tile,
}
STEPS :: 16

move_in :: proc(h: ^Home, kind: Tile) -> (n: ha.Neighbour) {
	h^ = {kind = kind}
	n = {inside = h, wake = wake, hear = hear, say = say}
	switch kind {
	case .ADDRESS_GUARD:
		yg.aegis_tables(&h.guard)
		n.wires, n.words = 43, 256
		for w in 0 ..< 256 { h.voice[w] = yg.aegis_encode(address(u16(w))) }
	case .THREE_COPIES:
		n.wires, n.words = 48, 256
		for w in 0 ..< 256 { h.voice[w] = yg.tmr_encode(address(u16(w))) }
	case .LATTICE_BOOK:
		n.wires, n.words = 64, 256
		assert(ak.codebook_fill(&h.book, STEPS) == .OK_EXACT)
		h.voice = h.book
	case .PALADIN: // sums of its own first eight rows
		pa.bch64_tables_init(&h.pal)
		n.wires, n.words = 64, 256
		for w in 0 ..< 256 {
			for r in 0 ..< 8 { if w >> uint(r) & 1 == 1 { h.voice[w] ~= pa.BCH64_MASKS[r] } }
			assert(pa.bch64_syndrome(h.voice[w]) == 0)
		}
	case .SMALL_ARRAY_CELL:
		n.wires, n.words = 8, 16
		for w in 0 ..< 16 { h.voice[w] = u64(tw.tta_encode(u8(w))) }
	case .EIGHT_CELLS:
		n.wires, n.words = 64, 16
		for w in 0 ..< 16 {
			s: tw.TwinTsugi_Sheet_8
			tw.tt_sheet_init(&s, u8(w))
			h.voice[w] = transmute(u64)s.cells
		}
	case .FIRST_QST:
		n.wires, n.words = 16, 15 // key 0 is left out, as with its children
		for w in 0 ..< 15 { h.voice[w] = u64(qs.parity_code(u8(w + 1))) }
	}
	wake(h)
	return
}

@(private)
address :: proc "contextless" (w: u16) -> u16 { return w | w << 8 } // so that every wire has something to say

@(private)
say :: proc "contextless" (p: rawptr, w: u16) -> u64 { return (^Home)(p).voice[w] }
@(private)
wake :: proc "contextless" (p: rawptr) {
	h := (^Home)(p)
	h.state, h.chain = qs.state_uniform(), {}
}

@(private)
hear :: proc "contextless" (p: rawptr, x: u64) -> u16 {
	h := (^Home)(p)
	switch h.kind {
	case .ADDRESS_GUARD:
		context = runtime.default_context()
		a, certain := yg.aegis_decode(&h.guard, x)
		return a & 255 if certain && a == address(a & 255) else ha.NOBODY
	case .THREE_COPIES:
		context = runtime.default_context()
		a := yg.tmr_decode(x)
		return a & 255 if a == address(a & 255) else ha.NOBODY
	case .LATTICE_BOOK:
		r := ak.codebook_decode(&h.book, x, 7)
		return u16(r.origin) if r.status == .OK_EXACT || r.status == .OK_REPAIRED else ha.NOBODY
	case .PALADIN:
		fixed, r := pa.bch64_repair_blind(&h.pal, x)
		if r.status == .REJECTED_OUT_OF_RADIUS { return ha.NOBODY }
		for v, w in h.voice { if v == fixed { return u16(w) } }
		return ha.NOBODY // a proper word of its own, but none that is said here
	case .SMALL_ARRAY_CELL:
		c := tw.TwinTsugi_Array_Cell(x)
		v, st := tw.tta_heal(&c)
		return u16(v) if st != .CONTESTED_2BIT else ha.NOBODY
	case .EIGHT_CELLS:
		s: tw.TwinTsugi_Sheet_8
		s.cells = transmute([8]tw.TwinTsugi_Array_Cell)x
		v, _, _, _ := tw.tt_sheet_read_and_mend(&s)
		return u16(v)
	case .FIRST_QST:
		r := qs.qst_parity_cryo_step(&h.state, &h.chain, qs.PARITY_DEFAULT, u16(x))
		return u16(r.emitted_sym_u8) - 1 if r.emitted_sym_u8 > 0 else ha.NOBODY
	}
	return ha.NOBODY
}
