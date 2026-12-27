package mimesis

import "core:math/bits"

// Tiles with a memory in which bits are only ever added (mod 2). After any past, what counts is how the tile would answer if
// it were poked with nothing from now on. Those futures form a space; its reduced basis is unique, and so is the mask.

LOOK :: 32 // how many answers of a future are compared at most
Future :: [LOOK + 1]u64 // one word of output wires per moment

Space :: struct {
	n:      int,
	basis:  [MAX_MEMORY]Future,
	moment: [MAX_MEMORY]int, // where the leading bit of each basis future is, and in which wire
	wire:   [MAX_MEMORY]uint,
}

// Whether answers add up: y(u + v) = y(u) + y(v) + y(nothing), over eight pairs of walks.
adds_up :: proc "contextless" (m: ^Mind, b: ^Box) -> bool {
	STEPS :: 16
	quiet: [STEPS]u64
	wake(b)
	for &y in quiet {y = poke(b, 0)}
	for _ in 0 ..< 8 {
		u, v: [STEPS]u64
		sum := quiet
		for &x in u {x = roll64(&m.dice)}
		for &x in v {x = roll64(&m.dice)}
		wake(b)
		for x, t in u {sum[t] ~= poke(b, x)}
		wake(b)
		for x, t in v {sum[t] ~= poke(b, x)}
		wake(b)
		for t in 0 ..< STEPS {
			if poke(b, u[t] ~ v[t]) != sum[t] {return false}
		}
	}
	return true
}

learn_odd_even :: proc "contextless" (m: ^Mind, b: ^Box, out: ^Mask) -> bool {
	for look := 2; look <= LOOK; look <<= 1 {
		switch odd_even_with(m, b, out, look) {
		case .FITS: return true
		case .TOO_BIG: return false
		case .LOOK_FURTHER:
		}
	}
	return false
}

@(private)
Outcome :: enum u8 {FITS, LOOK_FURTHER, TOO_BIG}

@(private)
odd_even_with :: proc "contextless" (m: ^Mind, b: ^Box, out: ^Mask, look: int) -> Outcome {
	steps := 2 * look + 1
	quiet: [2 * LOOK + 1]u64
	wake(b)
	for t in 0 ..< steps {quiet[t] = poke(b, 0)}
	for j in 0 ..< b.ins {
		wake(b)
		for t in 0 ..< steps {m.runs[j][t] = poke(b, 1 << uint(j) if t == 0 else 0) ~ quiet[t]}
	}
	s := &m.space
	s.n = 0
	part :: proc "contextless" (run: []u64, look: int) -> (f: Future) {
		copy(f[:look + 1], run)
		return
	}
	for from in 0 ..< look {
		if r := space_add(s, part(quiet[from:], look), look); r != .FITS {return r}
		for j in 0 ..< b.ins {
			if r := space_add(s, part(m.runs[j][1 + from:], look), look); r != .FITS {return r}
		}
	}
	space_sort(s)

	out.kind, out.memory = .ODD_EVEN, s.n
	out.reads, out.passes, out.turn, out.feeds = {}, {}, {}, {}
	ok: bool
	out.start, ok = place_in(s, part(quiet[:], look), look)
	if !ok {return .LOOK_FURTHER}
	for j in 0 ..< b.ins {
		out.feeds[j], ok = place_in(s, part(m.runs[j][1:], look), look)
		if !ok {return .LOOK_FURTHER}
		for left := m.runs[j][0]; left != 0; left &= left - 1 {out.passes[bits.count_trailing_zeros(left)] |= 1 << uint(j)}
	}
	for i in 0 ..< s.n {
		moved: Future
		copy(moved[:look], s.basis[i][1:look + 1])
		out.turn[i], ok = place_in(s, moved, look)
		if !ok {return .LOOK_FURTHER}
		for left := s.basis[i][0]; left != 0; left &= left - 1 {out.reads[bits.count_trailing_zeros(left)] |= 1 << uint(i)}
	}
	for _ in 0 ..< 16 {
		wake(b)
		z := begin(out)
		for _ in 0 ..< 32 {
			x := roll64(&m.dice) & low_bits(b.ins)
			if poke(b, x) != answer(out, &z, x) {return .LOOK_FURTHER}
		}
	}
	return .FITS
}

@(private)
space_add :: proc "contextless" (s: ^Space, f: Future, look: int) -> Outcome {
	v := f
	for i in 0 ..< s.n {
		if v[s.moment[i]] >> s.wire[i] & 1 == 1 {v ~= s.basis[i]}
	}
	at := 0
	for at < look && v[at] == 0 {at += 1}
	if at == look {return .FITS} // nothing new so far; if it shows later, the walks at the end find it
	if s.n == MAX_MEMORY {return .TOO_BIG}
	wire := uint(bits.count_trailing_zeros(v[at]))
	for i in 0 ..< s.n {
		if s.basis[i][at] >> wire & 1 == 1 {s.basis[i] ~= v}
	}
	s.basis[s.n], s.moment[s.n], s.wire[s.n] = v, at, wire
	s.n += 1
	return .FITS
}

// Reduced and in order of the leading bits, the basis no longer depends on the order of the pokes.
@(private)
space_sort :: proc "contextless" (s: ^Space) {
	for i in 1 ..< s.n {
		for k := i; k > 0 && (s.moment[k] << 6 | int(s.wire[k])) < (s.moment[k - 1] << 6 | int(s.wire[k - 1])); k -= 1 {
			s.basis[k], s.basis[k - 1] = s.basis[k - 1], s.basis[k]
			s.moment[k], s.moment[k - 1] = s.moment[k - 1], s.moment[k]
			s.wire[k], s.wire[k - 1] = s.wire[k - 1], s.wire[k]
		}
	}
}

@(private)
place_in :: proc "contextless" (s: ^Space, f: Future, look: int) -> (z: u64, ok: bool) {
	rest := f
	for i in 0 ..< s.n {
		if f[s.moment[i]] >> s.wire[i] & 1 == 1 {
			z |= 1 << uint(i)
			rest ~= s.basis[i]
		}
	}
	for t in 0 ..< look {
		if rest[t] != 0 {return z, false}
	}
	return z, true
}
