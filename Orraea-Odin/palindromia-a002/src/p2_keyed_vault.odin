package palindromia_a002

// Palindromia V2 Module 1: Keyed Bijective Physics (FEISTEL2X2_KEYED) + Authenticated 8x8 Origin Vault!
// Solves V1 Ceilings #1 (12,870-word 5.3% rate cage) & #4 (unkeyed offline collision pairs + silent codeword swaps):
//   - Round-tweaked FEISTEL2X2: XORs deterministic per-tick 256-bit round key K_t before forward step
//     (and after reverse step) -> 100% bit-exact bijection on {0,1}^256, ZERO history stored!
//   - Authenticated 8x8 Origin Vault: packs 32-bit payload (4,294,967,296 messages — 333,719x larger than V1's 12,870!)
//     + 32-bit keyed authentication tag inside pal.VAULT_8X8 (64 bits of the 256-bit grid).
//   - Tier-1 verification = ONE reverse run (O(T), zero table!): checks vault_leak == 0 AND tag == auth_tag(payload, key),
//     catching 100% of valid-codeword swaps (forged origins pass with probability 2^-32).
// Zero floats, zero heap, zero division, zero `do`.

import pal "../../palindromia/src"

Key256 :: [4]u64

// Derive 256-bit round key for tick `t` from master key using SplitMix64 (pure integer, zero table).
round_key_at :: #force_inline proc "contextless" (key: Key256, t: u64) -> pal.Planes {
	s := pal.absorb(0x4B45_5950_414C_5632, t)
	return {
		pal.absorb(s ~ 0x01, key[0]),
		pal.absorb(s ~ 0x02, key[1]),
		pal.absorb(s ~ 0x03, key[2]),
		pal.absorb(s ~ 0x04, key[3]),
	}
}

// One forward keyed FEISTEL2X2 step at tick `t`: XOR round key K_t, then apply exact Margolus step at phase (t & 1).
step_keyed_forward :: #force_inline proc "contextless" (p: pal.Planes, key: Key256, t: u64) -> pal.Planes {
	rk := round_key_at(key, t)
	mixed := pal.Planes{p[0] ~ rk[0], p[1] ~ rk[1], p[2] ~ rk[2], p[3] ~ rk[3]}
	return pal.evolve_planes(.FEISTEL2X2, mixed, t, 1)
}

// Exact algebraic inverse of step_keyed_forward for tick `t` (going from t+1 back to t):
// reverse Margolus step, then XOR the exact same round key K_t!
step_keyed_reverse :: #force_inline proc "contextless" (p: pal.Planes, key: Key256, t_after: u64) -> pal.Planes {
	t := t_after - 1
	rev := pal.reverse_planes(.FEISTEL2X2, p, t_after, 1)
	rk := round_key_at(key, t)
	return {rev[0] ~ rk[0], rev[1] ~ rk[1], rev[2] ~ rk[2], rev[3] ~ rk[3]}
}

evolve_keyed :: proc "contextless" (start: pal.Planes, key: Key256, t0: u64, steps: u32) -> pal.Planes {
	p := start
	for i in u32(0) ..< steps {
		p = step_keyed_forward(p, key, t0 + u64(i))
	}
	return p
}

reverse_keyed :: proc "contextless" (end: pal.Planes, key: Key256, t_end: u64, steps: u32) -> pal.Planes {
	p := end
	for i in u32(0) ..< steps {
		p = step_keyed_reverse(p, key, t_end - u64(i))
	}
	return p
}

// Keyed 32-bit authentication tag bound to (payload, horizon, key) via pure integer Feistel mixing.
auth_tag32 :: #force_inline proc "contextless" (payload: u32, horizon: u32, key: Key256) -> u32 {
	h := pal.absorb(0x4155_5448_5041_4C32, u64(payload) | (u64(horizon) << 32))
	h = pal.absorb(h, key[0])
	h = pal.absorb(h, key[1])
	h = pal.absorb(h, key[2])
	h = pal.absorb(h, key[3])
	return u32(h ~ (h >> 32))
}

// Pack a 64-bit word (low 32 = payload, high 32 = tag) cleanly into pal.VAULT_8X8 (rows 0..7, cols 0..7 -> 16 bits/plane).
// Each plane of VAULT_8X8 has mask 0x0F0F_0F0F = 4 rows x 4 cols = 16 bits!
pack_vault_8x8 :: proc "contextless" (word64: u64) -> (p: pal.Planes) {
	for k in 0 ..< 4 {
		chunk := (word64 >> uint(16 * k)) & 0xFFFF
		// Spread 4 nibbles into rows 0, 1, 2, 3 (bit offsets 0, 8, 16, 24)
		p[k] = (chunk & 0x000F) |
		       (((chunk >> 4) & 0x000F) << 8) |
		       (((chunk >> 8) & 0x000F) << 16) |
		       (((chunk >> 12) & 0x000F) << 24)
	}
	return p
}

// Unpack pal.VAULT_8X8 back to 64-bit word; returns ok=false if ANY bit outside VAULT_8X8 is non-zero!
unpack_vault_8x8 :: proc "contextless" (p: pal.Planes) -> (word64: u64, ok: bool) {
	for k in 0 ..< 4 {
		if (p[k] & ~u64(0x0F0F_0F0F)) != 0 {
			return 0, false
		}
		chunk := (p[k] & 0x000F) |
		         (((p[k] >> 8) & 0x000F) << 4) |
		         (((p[k] >> 16) & 0x000F) << 8) |
		         (((p[k] >> 24) & 0x000F) << 12)
		word64 |= chunk << uint(16 * k)
	}
	return word64, true
}

Auth_Status :: enum u8 {
	OK_AUTHENTICATED = 1,
	REFUSED_VAULT_LEAK = 2,
	REFUSED_BAD_TAG = 3,
}

Auth_Verify_Result :: struct {
	status:     Auth_Status,
	payload:    u32,
	tag_got:    u32,
	tag_exp:    u32,
	vault_leak: u16,
	origin:     pal.Planes,
}

// Encode 32-bit payload into an authenticated keyed reversible codeword at tick `horizon` (zero table!).
encode_auth_origin :: proc "contextless" (payload: u32, key: Key256, horizon: u32) -> pal.Planes {
	tag := auth_tag32(payload, horizon, key)
	origin := pack_vault_8x8(u64(payload) | (u64(tag) << 32))
	return evolve_keyed(origin, key, 0, horizon)
}

// Verify & extract payload in ONE reverse run (O(T), zero table!).
// Distinguishes vault-leak corruption from valid-vault forged-tag swaps!
verify_auth_origin :: proc "contextless" (y: pal.Planes, key: Key256, horizon: u32) -> (res: Auth_Verify_Result) {
	origin := reverse_keyed(y, key, u64(horizon), horizon)
	res.origin = origin
	res.vault_leak = u16(pal.popcount(pal.Planes{
		origin[0] & ~pal.VAULT_8X8[0],
		origin[1] & ~pal.VAULT_8X8[1],
		origin[2] & ~pal.VAULT_8X8[2],
		origin[3] & ~pal.VAULT_8X8[3],
	}))
	w64, clean := unpack_vault_8x8(origin)
	if !clean {
		res.status = .REFUSED_VAULT_LEAK
		return res
	}
	res.payload = u32(w64 & 0xFFFF_FFFF)
	res.tag_got = u32(w64 >> 32)
	res.tag_exp = auth_tag32(res.payload, horizon, key)
	if res.tag_got != res.tag_exp {
		res.status = .REFUSED_BAD_TAG
		return res
	}
	res.status = .OK_AUTHENTICATED
	return res
}
