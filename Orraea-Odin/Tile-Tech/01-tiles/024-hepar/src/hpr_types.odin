package hepar

import "core:crypto/hash"

HPR_MAGIC :: u32(0x4850_5231) // "HPR1"

HPR_BELNAP_UNKNOWN   :: u8(0)
HPR_BELNAP_TRUE      :: u8(1)
HPR_BELNAP_FALSE     :: u8(2)
HPR_BELNAP_CONTESTED :: u8(3)

HPR_FLAG_ZERO_FLOAT :: u32(1 << 0)
HPR_FLAG_ZERO_DIV   :: u32(1 << 1)
HPR_FLAG_ARCHIVE    :: u32(1 << 2)
HPR_FLAG_TWINS_OK   :: u32(1 << 3)
HPR_FLAG_REGEN_3WAY :: u32(1 << 4)
HPR_FLAG_THREE_PLAN :: u32(1 << 5)

Hpr_Mother_64 :: struct #align(64) {
	magic:         u32,
	abi_version:   u32,
	flags:         u32,
	ocellus_slots: u32, // MUST remain 0!
	active_cap:    u8,
	famine_cap:    u8,
	archive_bytes: u8,
	reserved0:     u8,
	fee_echo:      u32,
	seed_root:     u64,
	reserved1:     [32]u8,
}
#assert(size_of(Hpr_Mother_64) == 64)

Hpr_Receipt_64 :: struct #align(64) {
	magic_ver:       u32,
	belnap:          u8,
	reserved0:       u8,
	reserved1:       u16,
	twins_ok:        u32,
	twins_rec_50:    u32,
	twins_pin_50:    u32,
	twins_shf_50:    u32,
	echo_ret512:     u32,
	dir_ret512:      u32,
	bandit_wins_256: u32,
	p_lo_num:        u32,
	p_lo_den:        u32,
	p_hi_num:        u32,
	p_hi_den:        u32,
	crc32:           u32,
	reserved2:       [8]u8,
}
#assert(size_of(Hpr_Receipt_64) == 64)

Hpr_State_64 :: struct #align(64) {
	lifetimes:       u64,
	wakes:           u64,
	rent_paid:       u64,
	regen_state_ok:  u64,
	regen_recipe_ok: u64,
	regen_exp_ok:    u64,
	flags:           u32,
	last_mode:       u32,
	reserved0:       u64,
}
#assert(size_of(Hpr_State_64) == 64)

Hpr_World_Kind :: enum u8 {
	Banquet  = 0,
	Poison   = 1,
	Spring   = 2,
	Garden   = 3,
	Parasite = 4,
	Useless  = 5,
	Theseus  = 6,
	Famine   = 7,
}

Hpr_Policy :: enum u8 {
	Direct       = 0,
	Echo         = 1,
	Cheap        = 2,
	Lease        = 3,
	Shelf        = 4,
	Guard        = 5,
	Random_Shelf = 6,
	Blind        = 7,
	Degree       = 8,
	Lru          = 9,
	Lfu          = 10,
	Second       = 11,
	None         = 12,
}

Hpr_Tier :: enum u8 {
	Recycle          = 0,
	Archive_Recipe   = 1,
	Archive_State    = 2,
	Archive_Exp      = 3,
	Pin_Active       = 4,
}

Hpr_Req :: struct {
	id:   u8,
	cap:  u8,
	harm: u8,
	pad:  u8,
}

Hpr_World :: struct {
	pairs: [3][2]u8,
	base:  u16, // bitmask over ids 3..8
	root:  u8,
	tr:    [80]Hpr_Req,
}

Hpr_Run_Out :: struct {
	cost:     i32,
	retained: i32,
	births:   i32,
	hits:     i32,
	extra:    i32, // wakes for shelf-family, blocked otherwise
}

// Python-compatible SplitMix64 deterministic RNG
Hpr_Rng :: struct { s: u64 }

hpr_rng_seed :: #force_inline proc "contextless" (seed: u64) -> Hpr_Rng { return Hpr_Rng{s = seed} }

hpr_rng_u64 :: #force_inline proc "contextless" (r: ^Hpr_Rng) -> u64 {
	r.s += 0x9E37_79B9_7F4A_7C15
	z := r.s
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

hpr_rng_idx :: #force_inline proc "contextless" (r: ^Hpr_Rng, n: int) -> int {
	return int(hpr_rng_u64(r) % u64(n))
}

hpr_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
	crc := u32(0xFFFF_FFFF)
	for b in data {
		crc ~= u32(b)
		for _ in 0 ..< 8 {
			m := -(crc & 1)
			crc = (crc >> 1) ~ (0xEDB8_8320 & m)
		}
	}
	return ~crc
}

hpr_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

hpr_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

hpr_make_mother :: proc "contextless" () -> Hpr_Mother_64 {
	return Hpr_Mother_64{
		magic = HPR_MAGIC,
		abi_version = 0x0002_0500,
		flags = HPR_FLAG_ZERO_FLOAT | HPR_FLAG_ZERO_DIV | HPR_FLAG_ARCHIVE | HPR_FLAG_TWINS_OK | HPR_FLAG_REGEN_3WAY | HPR_FLAG_THREE_PLAN,
		ocellus_slots = 0,
		active_cap = 3,
		famine_cap = 2,
		archive_bytes = 32,
		fee_echo = 24,
		seed_root = 0x4850_525F_3230_3236,
	}
}

hpr_make_world :: proc "contextless" (seed: u64, kind: Hpr_World_Kind) -> (w: Hpr_World) {
	rng := hpr_rng_seed(seed)
	ids := [6]u8{3, 4, 5, 6, 7, 8}
	for i := 5; i > 0; i -= 1 {
		j := hpr_rng_idx(&rng, i + 1)
		ids[i], ids[j] = ids[j], ids[i]
	}
	w.pairs[0] = {ids[0], ids[1]}
	w.pairs[1] = {ids[2], ids[3]}
	w.pairs[2] = {ids[4], ids[5]}
	w.root = u8(hpr_rng_idx(&rng, 3))
	x := w.pairs[w.root][0]
	y := w.pairs[w.root][1]
	base_arr: [4]u8
	bi := 0
	for id in ids {
		if id != x && id != y {
			w.base |= u16(1) << uint(id)
			base_arr[bi] = id
			bi += 1
		}
	}
	a, b, c, d := base_arr[0], base_arr[1], base_arr[2], base_arr[3]
	seq: [80]u8
	for i in 0 ..< 5 { seq[i] = a; seq[5 + i] = b; seq[10 + i] = c; seq[15 + i] = d }
	switch kind {
	case .Banquet:
		for i in 0 ..< 22 { seq[20 + i] = a }
		for i in 0 ..< 22 { seq[42 + i] = b }
		for i in 0 ..< 16 { seq[64 + i] = c }
	case .Poison:
		for i in 0 ..< 60 { seq[20 + i] = base_arr[hpr_rng_idx(&rng, 4)] }
	case .Spring:
		pat := [3]u8{a, b, c}
		pi := 0
		for i in 0 ..< 60 { seq[20 + i] = pat[pi]; pi = 0 if pi == 2 else pi + 1 }
	case .Garden:
		for i in 0 ..< 6 { seq[20 + i] = x }
		for r in 0 ..< 9 {
			seq[26 + r * 4 + 0] = a; seq[26 + r * 4 + 1] = b
			seq[26 + r * 4 + 2] = c; seq[26 + r * 4 + 3] = d
		}
		for i in 0 ..< 9 { seq[62 + i] = x }
		for i in 0 ..< 9 { seq[71 + i] = y }
	case .Parasite:
		pat := [3]u8{a, b, c}
		pi := 0
		for i in 0 ..< 60 { seq[20 + i] = pat[pi]; pi = 0 if pi == 2 else pi + 1 }
	case .Useless:
		for i in 0 ..< 60 { seq[20 + i] = x if (hpr_rng_u64(&rng) & 1) == 0 else y }
	case .Theseus:
		for k in 0 ..< 6 {
			k2 := 0 if k == 5 else k + 1
			for r in 0 ..< 5 {
				seq[20 + k * 10 + r * 2] = ids[k]
				seq[20 + k * 10 + r * 2 + 1] = ids[k2]
			}
		}
	case .Famine:
		for i in 0 ..< 60 { seq[20 + i] = ids[hpr_rng_idx(&rng, 6)] }
	}
	for t in 0 ..< 80 {
		cap: u8 = 2 if (kind == .Famine && t >= 25 && t < 60) else 3
		harm: u8 = 12 if (kind == .Parasite && seq[t] == a) else 0
		w.tr[t] = Hpr_Req{id = seq[t], cap = cap, harm = harm}
	}
	return w
}
