package holotsugi_aegis

// ============================================================================
// HOLOTSUGI-AEGIS (a001) · The Maxed-Out Absolute-Safest Holotsugi Engine
//
// Canonical Crown Configuration: 1024 x 512 (m = 10)
//   - Cells       : n = 524,288 bits = 65,536 bytes (64 KiB, fits in L2 cache!)
//   - Row layout  : w = 1,024 bits = [16]u64 (128 B = 2 cache lines), h = 512 rows
//   - Local laws  : 9 exact Frobenius Dyadic-T scales s in {1,2,4,8,16,32,64,128,256}
//                   J = 36 parity checks per cell (17 strictly orthogonal!)
//                   4,718,592 exact 4-cell parity laws across the sheet!
//   - Four Certified Fail-Closed Safety Modes on the EXACT SAME 64 KiB sheet:
//       1. RAW_1024       : 128 B raw XOR-linear payload + 4.7M-law closure verify
//       2. AEGIS_SEAL_96B : 96 B payload + 256-bit SHA-256 seal (2^-256 miscorr!)
//       3. PLOTKIN_50_RM10: 11-bit RM(1,10) -> PROVED d = 262,144 (50.00% exact!)
//                           + extreme holographic rescue up to 47% random flips!
//       4. KERDOCK_20     : 20-bit live boundary/src Kerdock K(10) (~49.85% d!)
//                           + live walshveil/src 512-coset exact integer FWHT!
//
// Zero floats, zero `do`, zero `/` or `%` inside src/*.odin.
// Zero warm heap allocations (caller/static workspace only).
// Zero edits to any frozen or donor package.
// ============================================================================

import "core:math/bits"

AEGIS_MAGIC   :: u32(0x4841_4501) // "HAE\x01"
AEGIS_M       :: 10
AEGIS_W       :: 1024
AEGIS_H       :: 512
AEGIS_N       :: AEGIS_W * AEGIS_H // 524,288 cells = 64 KiB!
AEGIS_WORDS   :: 16                // 1024 / 64 = 16 u64 words per row
AEGIS_SCALES  :: 9                 // s = 1, 2, 4, 8, 16, 32, 64, 128, 256
AEGIS_DEGREE  :: 36                // J = 4 * (m - 1) = 36 checks/cell
AEGIS_HALF_P1 :: 19                // strict majority = (J >> 1) + 1
AEGIS_RM_D    :: 262_144           // PROVED exact minimum distance of PLOTKIN_50_RM10 (50.00%!)
AEGIS_RM_T    :: 131_071           // PROVED unique adversarial flip radius = (d - 1) >> 1!
AEGIS_R150_WT :: 45_568            // single-bit Rule-150 weight 2^9 * F_11 (upper bound on RAW d)

Row_1024   :: [AEGIS_WORDS]u64
Sheet_1024 :: [AEGIS_H]Row_1024
#assert(size_of(Row_1024) == 128)
#assert(size_of(Sheet_1024) == 65_536)

Safety_Status :: enum u8 {
	UNSET               = 0,
	CERTIFIED_UNIQUE    = 1, // 2*wrong + lost < proved_d (mathematically unique!)
	CERTIFIED_AUTHENTIC = 2, // broken == 0 && closure == true && SHA-256 256-bit seal verified!
	CERTIFIED_SOUND     = 3, // broken == 0 && Rule-150 closure verified (RAW_1024)
	REFUSED_UNSOUND     = 4, // broken != 0 after healing (fail-closed!)
	REFUSED_TAMPERED    = 5, // legal codeword, yet cryptographic/algebraic seal FAILED!
	REFUSED_AMBIGUOUS   = 6, // tie or insufficient margin in holographic ML read
}

Aegis_Receipt_64 :: struct #align(64) {
	magic_ver:     u32,
	mode_id:       u8,
	status:        u8,
	iters:         u16,
	erased_in:     u32,
	erased_left:   u32,
	flips_applied: u32,
	broken_after:  u32,
	value_u64:     u64,
	hamming_dist:  u64,
	margin_or_aux: u64,
	origin_root:   u64,
	reserved:      u64,
}
#assert(size_of(Aegis_Receipt_64) == 64 && align_of(Aegis_Receipt_64) == 64)

// Deterministic SplitMix64 PRNG (zero global state).
aegis_sm64 :: #force_inline proc "contextless" (state: ^u64) -> u64 {
	state^ += 0x9E37_79B9_7F4A_7C15
	z := state^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

aegis_chain :: #force_inline proc "contextless" (prev, a, b, c: u64) -> u64 {
	h := prev ~ 0xCBF2_9CE4_8422_2325
	h = (h ~ a) * 0x1000_0000_1B3
	h = (h ~ b) * 0x1000_0000_1B3
	h = (h ~ c) * 0x1000_0000_1B3
	h = (h ~ (h >> 33)) * 0xFF51_AFD7_ED55_8CCD
	h = (h ~ (h >> 33)) * 0xC4CE_B9FE_1A85_EC53
	return h ~ (h >> 33)
}

// Exact bit-parallel cyclic left-shift of a 1024-bit row by `s` bits (0 <= s < 1024):
//   out[bit x] = r[bit (x - s) mod 1024]  (i.e. cell x receives its left neighbor x-s!)
// Zero `/` or `%` via `>> 6` and `& 15` / `& 63`!
row_rol :: #force_inline proc "contextless" (r: ^Row_1024, s: uint) -> (out: Row_1024) {
	w_sh := int(s >> 6) & 15
	b_sh := s & 63
	if b_sh == 0 {
		for i in 0..<AEGIS_WORDS {
			out[i] = r[(i - w_sh) & 15]
		}
		return
	}
	inv_b := 64 - b_sh
	for i in 0..<AEGIS_WORDS {
		w0 := r[(i - w_sh) & 15]
		w1 := r[(i - w_sh - 1) & 15]
		out[i] = (w0 << b_sh) | (w1 >> inv_b)
	}
	return
}

// Exact bit-parallel cyclic right-shift of a 1024-bit row by `s` bits (0 <= s < 1024):
//   out[bit x] = r[bit (x + s) mod 1024]  (i.e. cell x receives its right neighbor x+s!)
row_ror :: #force_inline proc "contextless" (r: ^Row_1024, s: uint) -> (out: Row_1024) {
	w_sh := int(s >> 6) & 15
	b_sh := s & 63
	if b_sh == 0 {
		for i in 0..<AEGIS_WORDS {
			out[i] = r[(i + w_sh) & 15]
		}
		return
	}
	inv_b := 64 - b_sh
	for i in 0..<AEGIS_WORDS {
		w0 := r[(i + w_sh) & 15]
		w1 := r[(i + w_sh + 1) & 15]
		out[i] = (w0 >> b_sh) | (w1 << inv_b)
	}
	return
}

// Single Rule-150 step on a 1024-bit row: r' = rol(r, 1) XOR r XOR ror(r, 1).
row_rule150 :: #force_inline proc "contextless" (r: ^Row_1024) -> (out: Row_1024) {
	l := row_rol(r, 1)
	g := row_ror(r, 1)
	for i in 0..<AEGIS_WORDS {
		out[i] = l[i] ~ r[i] ~ g[i]
	}
	return
}

row_popcount :: #force_inline proc "contextless" (r: ^Row_1024) -> (c: u32) {
	for i in 0..<AEGIS_WORDS {
		c += u32(bits.count_ones(r[i]))
	}
	return
}

sheet_popcount :: proc "contextless" (s: ^Sheet_1024) -> (c: u32) {
	for y in 0..<AEGIS_H {
		c += row_popcount(&s[y])
	}
	return
}

sheet_hamming :: proc "contextless" (a, b: ^Sheet_1024) -> (d: u32) {
	for y in 0..<AEGIS_H {
		for i in 0..<AEGIS_WORDS {
			d += u32(bits.count_ones(a[y][i] ~ b[y][i]))
		}
	}
	return
}

sheet_hamming_unlost :: proc "contextless" (a, b, lost: ^Sheet_1024) -> (d: u32) {
	for y in 0..<AEGIS_H {
		for i in 0..<AEGIS_WORDS {
			d += u32(bits.count_ones((a[y][i] ~ b[y][i]) &~ lost[y][i]))
		}
	}
	return
}

sheet_equal :: proc "contextless" (a, b: ^Sheet_1024) -> bool {
	for y in 0..<AEGIS_H {
		for i in 0..<AEGIS_WORDS {
			if a[y][i] != b[y][i] { return false }
		}
	}
	return true
}

// Sow a 1024-bit row0 into a complete 1024x512 (64 KiB) legal Rule-150 sheet!
// Returns wrap_ok == true iff R_150^512(row0) == row0 (exact algebraic torus closure!).
sow_1024 :: proc "contextless" (row0: ^Row_1024, out: ^Sheet_1024) -> (wrap_ok: bool) {
	cur := row0^
	for y in 0..<AEGIS_H {
		out[y] = cur
		cur = row_rule150(&cur)
	}
	for i in 0..<AEGIS_WORDS {
		if cur[i] != row0[i] { return false }
	}
	return true
}

// Holographic linear superposition: XOR another record sheet on top (or remove it!).
// Works identically on damaged sheets without disturbing damage locations.
add_1024 :: proc "contextless" (dst: ^Sheet_1024, record_row0: ^Row_1024) {
	cur := record_row0^
	for y in 0..<AEGIS_H {
		for i in 0..<AEGIS_WORDS {
			dst[y][i] ~= cur[i]
		}
		cur = row_rule150(&cur)
	}
}

// Verify ALL 4,718,592 Dyadic-T parity laws across all 9 scales (s = 1,2,4,8,16,32,64,128,256)!
// Returns total broken T count (must be 0 for any sound legal sheet!).
broken_all_dyadic :: proc "contextless" (s: ^Sheet_1024) -> (total_broken: u32) {
	for si in 0..<AEGIS_SCALES {
		sc := uint(1) << uint(si)
		for y in 0..<AEGIS_H {
			ym := (y + int(sc)) & (AEGIS_H - 1)
			r := &s[y]
			l := row_rol(r, sc)
			g := row_ror(r, sc)
			d := &s[ym]
			for i in 0..<AEGIS_WORDS {
				b := l[i] ~ r[i] ~ g[i] ~ d[i]
				if b != 0 { total_broken += u32(bits.count_ones(b)) }
			}
		}
	}
	return
}

// Verify BOTH: (1) all 4,718,592 Dyadic-T laws == 0, AND (2) exact Rule-150 closure from row 0!
verify_sheet_strict :: proc "contextless" (s: ^Sheet_1024) -> (ok: bool, broken_cnt: u32) {
	broken_cnt = broken_all_dyadic(s)
	if broken_cnt != 0 { return false, broken_cnt }
	cur := s[0]
	for y in 0..<AEGIS_H {
		for i in 0..<AEGIS_WORDS {
			if cur[i] != s[y][i] { return false, 1 }
		}
		cur = row_rule150(&cur)
	}
	for i in 0..<AEGIS_WORDS {
		if cur[i] != s[0][i] { return false, 1 }
	}
	return true, 0
}

// Byte packing helpers for 128 B Row_1024 (little-endian, zero aliasing UB).
bytes_to_row1024 :: proc "contextless" (src: ^[128]u8) -> (r: Row_1024) {
	for i in 0..<AEGIS_WORDS {
		base := i << 3
		w: u64 = 0
		for b in 0..<8 {
			w |= u64(src[base + b]) << uint(b << 3)
		}
		r[i] = w
	}
	return
}

row1024_to_bytes :: proc "contextless" (r: ^Row_1024, dst: ^[128]u8) {
	for i in 0..<AEGIS_WORDS {
		base := i << 3
		w := r[i]
		for b in 0..<8 {
			dst[base + b] = u8((w >> uint(b << 3)) & 0xFF)
		}
	}
}
