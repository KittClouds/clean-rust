package phantomwing_a003

// ============================================================================
// PHANTOMWING-A003 (V3.1 · Hillclimbed Algebraic-Spectral Phantomwing)
// Preserves frozen phantomwing/ (a001+v2) AND phantomwing-a002/ untouched.
// Zero floats, zero `do`, zero `/` or `%`, zero warm heap allocations.
// ============================================================================

import "core:math/bits"
import pw "../../phantomwing/src"

PW4_VERSION_ID   :: u32(0x5057_0004)
PW4_PINS5_COUNT  :: 5
PW4_PINS6_COUNT  :: 6
PW4_RM2_MAX_BAS  :: 22
PW4_MAX_MACROS   :: 8
PW4_SEEN_CAP     :: 4096
PW4_SEEN_MASK    :: PW4_SEEN_CAP - 1
PW4_MAX_CANDS    :: 2048

PW4_PINS5 := [PW4_PINS5_COUNT]u32{
	0xAAAA_AAAA,
	0xCCCC_CCCC,
	0xF0F0_F0F0,
	0xFF00_FF00,
	0xFFFF_0000,
}

PW4_PINS6 := [PW4_PINS6_COUNT]u64{
	0xAAAA_AAAA_AAAA_AAAA,
	0xCCCC_CCCC_CCCC_CCCC,
	0xF0F0_F0F0_F0F0_F0F0,
	0xFF00_FF00_FF00_FF00,
	0xFFFF_0000_FFFF_0000,
	0xFFFF_FFFF_0000_0000,
}

pw4_donor_core_bytes :: #force_inline proc "contextless" () -> u32 {
	return u32(size_of(pw.PW_Core_State))
}

pw4_pop32 :: #force_inline proc "contextless" (x: u32) -> int { return int(bits.count_ones(x)) }
pw4_pop64 :: #force_inline proc "contextless" (x: u64) -> int { return int(bits.count_ones(x)) }
pw4_err32 :: #force_inline proc "contextless" (v, y, m: u32) -> int { return int(bits.count_ones((v ~ y) & m)) }
pw4_err64 :: #force_inline proc "contextless" (v, y, m: u64) -> int { return int(bits.count_ones((v ~ y) & m)) }
pw4_ctz32 :: #force_inline proc "contextless" (x: u32) -> int { return int(bits.count_trailing_zeros(x)) }
pw4_ctz64 :: #force_inline proc "contextless" (x: u64) -> int { return int(bits.count_trailing_zeros(x)) }

pw4_fnv_init :: #force_inline proc "contextless" () -> u64 { return 0xcbf2_9ce4_8422_2325 }
pw4_fnv_u64  :: #force_inline proc "contextless" (h, v: u64) -> u64 { return (h ~ v) * 0x0000_0100_0000_01b3 }

PW4_Rng :: struct { s: u64 }

pw4_rng_seed :: #force_inline proc "contextless" (seed: u64) -> PW4_Rng {
	x := seed + 0x9e37_79b9_7f4a_7c15
	x = (x ~ (x >> 30)) * 0xbf58_476d_1ce4_e5b9
	x = (x ~ (x >> 27)) * 0x94d0_49bb_1331_11eb
	x = x ~ (x >> 31)
	if x == 0 { x = 1 }
	return PW4_Rng{s = x}
}

pw4_rng_u64 :: #force_inline proc "contextless" (r: ^PW4_Rng) -> u64 {
	r.s += 0x9e37_79b9_7f4a_7c15
	z := r.s
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

pw4_rng_u32 :: #force_inline proc "contextless" (r: ^PW4_Rng) -> u32 {
	return u32(pw4_rng_u64(r) >> 32)
}

pw4_rng_range :: #force_inline proc "contextless" (r: ^PW4_Rng, bound: int) -> int {
	if bound <= 1 { return 0 }
	return int((u128(pw4_rng_u64(r)) * u128(u64(bound))) >> 64)
}

PW4_Table64 :: struct {
	keys:  [PW4_SEEN_CAP]u64,
	used:  [PW4_SEEN_CAP]u8,
	vals:  [PW4_MAX_CANDS]u64,
	errs:  [PW4_MAX_CANDS]u8,
	count: int,
}

pw4_tbl_reset :: #force_inline proc "contextless" (t: ^PW4_Table64) {
	t.used = {}
	t.count = 0
}

pw4_tbl_put :: proc "contextless" (t: ^PW4_Table64, v: u64, e: u8) {
	h := (v * 0x9e37_79b9_7f4a_7c15) >> 52
	idx := int(h) & PW4_SEEN_MASK
	for s in 0 ..< PW4_SEEN_CAP {
		sl := (idx + s) & PW4_SEEN_MASK
		if t.used[sl] == 0 {
			if t.count < PW4_MAX_CANDS {
				t.used[sl] = 1
				t.keys[sl] = v
				t.vals[t.count] = v
				t.errs[t.count] = e
				t.count += 1
			}
			return
		}
		if t.keys[sl] == v { return }
	}
}

pw4_sort64 :: proc "contextless" (vals: []u64, errs: []u8, n: int) {
	for i in 1 ..< n {
		kv := vals[i]; ke := errs[i]
		j := i - 1
		for j >= 0 && (errs[j] > ke || (errs[j] == ke && vals[j] > kv)) {
			vals[j + 1] = vals[j]; errs[j + 1] = errs[j]
			j -= 1
		}
		vals[j + 1] = kv; errs[j + 1] = ke
	}
}
