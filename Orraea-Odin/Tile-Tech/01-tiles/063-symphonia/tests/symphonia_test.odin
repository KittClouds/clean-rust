package symphonia_tests

import "core:mem"
import "core:testing"
import lab "../gates"
import sy "../src"

// Small checks beside the gates: exact edge values, no allocation, and hostile state images.

@(test)
rounding_keeps_every_unit :: proc(t: ^testing.T) {
	for s in 0..<u32(20) { for z in i32(-3000)..=3000 {
		q := sy.round_shift(z, s)
		rest := z - q << s
		testing.expect(t, abs(rest) * 2 <= 1 << s)
		testing.expect(t, sy.round_shift(-z, s) == -q)
	} }
}

@(test)
soft_division_matches_the_processor :: proc(t: ^testing.T) {
	r := sy.rng_make(3)
	for _ in 0..<20000 {
		a := sy.rng_u64(&r) >> uint(sy.rng_below(&r, 63))
		b := max(sy.rng_u64(&r) >> uint(1 + sy.rng_below(&r, 63)), 1)
		q, m := sy.soft_divmod(a, b)
		testing.expect(t, q == a / b && m == a % b)
		testing.expect(t, sy.bit_len64(a) == 64 - u32(clz(a)))
	}
}

@(private) clz :: proc(v: u64) -> int { n := 0; for i := 63; i >= 0 && (v >> uint(i)) & 1 == 0; i -= 1 { n += 1 }; return n }

@(test)
u16_wave_is_exact_everywhere :: proc(t: ^testing.T) {
	for i in 0..<65536 {
		x := i32(i)
		want := x if x < 16384 else 32768 - x if x < 49152 else x - 65536
		testing.expect_value(t, sy.tri16(u16(i)), want)
	}
}

// A counting allocator that also refuses: the coprocessor must run without it ever being asked.
@(private)
asked: int
@(private)
refuse :: proc(data: rawptr, mode: mem.Allocator_Mode, size, align: int, old: rawptr, old_size: int, loc := #caller_location) -> ([]byte, mem.Allocator_Error) {
	asked += 1
	return nil, .Out_Of_Memory
}

@(test)
ticking_never_allocates :: proc(t: ^testing.T) {
	c := lab.pipe_config()
	s := new(sy.Symphonia)
	defer free(s)
	lab.pipe_start(s, &c, 5)
	w := lab.pipe_world(5)
	ran := 0
	saved := context
	context.allocator = {refuse, nil}
	context.temp_allocator = {refuse, nil}
	probe, _ := mem.alloc(8) // the trap itself works
	for k in 0..<20000 { x := sy.sy_tick(s, &c, lab.pipe_seen(&w, k), 0, lab.ONES[:]); if x.ran != 0 { ran += 1 } }
	context = saved
	testing.expect(t, ran > 0 && probe == nil)
	testing.expect_value(t, asked, 1)
}

// Damaged images with correct checksums: the decoder may refuse or accept, but an accepted state must run on
// without leaving its bounds (a bounds violation stops the test program), and a refusal must not touch the target.
@(test)
resealed_garbage_never_escapes :: proc(t: ^testing.T) {
	c := lab.pipe_config()
	s, room, back := new(sy.Symphonia), new(sy.Symphonia), new(sy.Symphonia)
	defer { free(s); free(room); free(back) }
	lab.pipe_start(s, &c, 9)
	w := lab.pipe_world(9)
	for k in 0..<9000 { sy.sy_tick(s, &c, lab.pipe_seen(&w, k), 0, lab.ONES[:]) }
	r := sy.rng_make(77)
	image := make([]u8, sy.STATE_BYTES)
	defer delete(image)
	took, refused := 0, 0
	for _ in 0..<4000 {
		bad := s^
		raw := mem.byte_slice(&bad, size_of(bad))
		for _ in 0..=sy.rng_below(&r, 8) { raw[sy.rng_below(&r, len(raw))] = u8(sy.rng_u64(&r)) }
		_ = sy.state_encode(&bad, &c, image)
		back^ = s^
		if sy.state_decode(image, &c, room, back) == .NONE {
			took += 1
			for k in 9000..<9300 { sy.sy_tick(back, &c, lab.pipe_seen(&w, k), 0, lab.ONES[:]) }
		} else {
			refused += 1
			testing.expect(t, mem.compare(mem.byte_slice(back, size_of(back^)), mem.byte_slice(s, size_of(s^))) == 0)
		}
	}
	testing.expect(t, took > 0 && refused > 0)
}
