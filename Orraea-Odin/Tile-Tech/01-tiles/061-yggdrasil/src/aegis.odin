package yggdrasil

import "core:math/bits"

// AEGIS: a 16-bit address in 43 bits. Low address bits matter most, because a wrong bit d puts the address at depth d,
// so they get the strongest code:
//   address bits 0..4    RM(1,4)      16 code bits  repairs any 3
//   address bits 5..11   BCH(15,7,5)  15 code bits  repairs any 2
//   address bits 12..15  three copies 12 code bits  repairs 1 per address bit
// Both block codes are used in systematic form: re-encoding the received message bits and comparing gives the
// syndrome directly. One lookup then gives the repair.

Aegis_Tables :: struct {
	rm:  [2048]u8, // message bits to flip; 0x80 if the damage is beyond the guarantee
	bch: [256]u16, // code bits to flip; 0x8000 likewise
}
#assert(size_of(Aegis_Tables) == 2048 + 512)

@(private)
spread :: #force_inline proc(bit, pattern: u32) -> u32 { return (0 - (bit & 1)) & pattern }

rm_encode :: #force_inline proc(m: u32) -> u32 {
	return spread(m, 0xFFFF) ~ spread(m >> 1, 0xAAAA) ~ spread(m >> 2, 0xCCCC) ~ spread(m >> 3, 0xF0F0) ~ spread(m >> 4, 0xFF00)
}

// The message as code bits 0, 1, 2, 4 and 8 give it.
@(private)
rm_read :: #force_inline proc(r: u32) -> u32 {
	first := r & 1
	return first | (((r >> 1) & 1) ~ first) << 1 | (((r >> 2) & 1) ~ first) << 2 | (((r >> 4) & 1) ~ first) << 3 | (((r >> 8) & 1) ~ first) << 4
}

@(private)
rm_syndrome :: #force_inline proc(r: u32) -> u32 {
	s := r ~ rm_encode(rm_read(r)) // zero in the five places that were read; the other eleven are packed together
	return (s >> 3) & 1 | ((s >> 5) & 7) << 1 | ((s >> 9) & 127) << 4
}

// Message in code bits 8..14, remainder modulo x^8 + x^7 + x^6 + x^4 + 1 in bits 0..7.
bch_encode :: #force_inline proc(m: u32) -> u32 {
	return (m & 127) << 8 ~
	       spread(m, 0xD1) ~ spread(m >> 1, 0x73) ~ spread(m >> 2, 0xE6) ~ spread(m >> 3, 0x1D) ~
	       spread(m >> 4, 0x3A) ~ spread(m >> 5, 0x74) ~ spread(m >> 6, 0xE8)
}

@(private)
bch_syndrome :: #force_inline proc(r: u32) -> u32 { return (r ~ bch_encode(r >> 8)) & 0xFF }

// Given how many equally likely repairs call for each flip, the flip that is off by the least on average: being wrong first
// at bit d costs 2^-d.
@(private)
fairest_flip :: proc(votes: []u8) -> (flip: int) {
	best := max(int)
	for v, f in votes {
		if v == 0 { continue }
		cost := 0
		for n, g in votes { if g != f { cost += int(n) << uint(16 - depth_bin(u64(f), u64(g), 16)) } }
		if cost < best { best, flip = cost, f }
	}
	return flip
}

// For every syndrome a repair of the lightest damage that explains it. Within the guarantee there is only one.
// Beyond it there are several, and the fairest is taken.
aegis_tables :: proc(t: ^Aegis_Tables) {
	rm_weight: [2048]u32
	rm_votes: [2048][32]u8
	bch_weight: [256]u32
	bch_votes: [256][128]u8
	for weight in u32(0)..=6 {
		for e in u32(0)..<1 << 16 {
			if bits.count_ones(e) != weight { continue }
			if s := rm_syndrome(e); s != 0 && (rm_weight[s] == 0 || rm_weight[s] == weight) {
				rm_weight[s] = weight
				rm_votes[s][rm_read(e)] += 1
			}
			if e >> 15 != 0 { continue }
			if s := bch_syndrome(e); s != 0 && (bch_weight[s] == 0 || bch_weight[s] == weight) {
				bch_weight[s] = weight
				bch_votes[s][e >> 8] += 1
			}
		}
	}
	for &v, s in t.rm { v = u8(fairest_flip(rm_votes[s][:])) | (0x80 if rm_weight[s] > 3 else 0) }
	for &v, s in t.bch {
		// the message flips together with the syndrome give the whole repair
		repair := bch_encode(u32(fairest_flip(bch_votes[s][:]))) ~ u32(s)
		v = u16(repair) | (0x8000 if bch_weight[s] > 2 else 0)
	}
}

aegis_encode :: #force_inline proc(x: u16) -> u64 {
	v := u32(x)
	leaf := u64(v >> 12)
	return u64(rm_encode(v)) | u64(bch_encode(v >> 5)) << 16 | leaf << 31 | leaf << 35 | leaf << 39
}

@(private)
majority :: #force_inline proc(a, b, c: u32) -> u32 { return (a & b) | (b & c) | (a & c) }

// `certain` is false if a block code met more damage than it promises to repair. True means only that the damage looks
// repairable: enough flips can always turn one valid word into another.
aegis_decode :: #force_inline proc(t: ^Aegis_Tables, code: u64) -> (x: u16, certain: bool) {
	r, b, l := u32(code & 0xFFFF), u32(code >> 16) & 0x7FFF, u32(code >> 31)
	fix_r, fix_b := u32(t.rm[rm_syndrome(r)]), u32(t.bch[bch_syndrome(b)])
	root := (rm_read(r) ~ fix_r) & 31
	mid := ((b ~ fix_b) >> 8) & 127
	return u16(root | mid << 5 | (majority(l, l >> 4, l >> 8) & 15) << 12), fix_r & 0x80 == 0 && fix_b & 0x8000 == 0
}

// The comparison: three plain copies in 48 bits.
tmr_encode :: #force_inline proc(x: u16) -> u64 { return u64(x) * 0x0001_0001_0001 }

tmr_decode :: #force_inline proc(code: u64) -> u16 { return u16(majority(u32(code & 0xFFFF), u32(code >> 16) & 0xFFFF, u32(code >> 32) & 0xFFFF)) }

op_protect :: proc(c: ^Ygg_Chain, x: u16) -> Ygg_Receipt_64 { return exact(c, .AEGIS, aegis_encode(x)) }

// result is the address, aux the received code bits that disagree with it.
op_recover :: proc(c: ^Ygg_Chain, t: ^Aegis_Tables, code: u64) -> Ygg_Receipt_64 {
	if code >> 43 != 0 { return refuse(c, .AEGIS) }
	x, certain := aegis_decode(t, code)
	damage := code ~ aegis_encode(x)
	if !certain { return seal(c, .AEGIS, .UNRESOLVED, .INFERRED, u64(x), damage, 0, {probe = 2}, FLAG_BEYOND_GUARANTEE) }
	return exact(c, .AEGIS, u64(x), damage, 2)
}
