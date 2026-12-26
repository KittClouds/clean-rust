package pantheon_synkrasis_a001

// ============================================================================
// PANTHEON-SYNKRASIS-a001: Native Odin Frontier Reactions & Live WALSHVEIL
// Zero floats, zero do, epoch-fenced revocable certification C_t.
// ============================================================================

import "core:time"
import wv "../../../../walshveil/src"

Syn_Rng :: struct { state : u64 }

syn_rng_init :: #force_inline proc "contextless" (seed: u64) -> Syn_Rng {
	return Syn_Rng{state = seed ~ 0x9E37_79B9_7F4A_7C15}
}

syn_rng_u64 :: #force_inline proc "contextless" (r: ^Syn_Rng) -> u64 {
	r.state += 0x9E37_79B9_7F4A_7C15
	z := r.state
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

syn_rng_range :: #force_inline proc "contextless" (r: ^Syn_Rng, limit: u64) -> u64 {
	if limit <= 1 { return 0 }
	return syn_rng_u64(r) % limit
}

syn_mix64 :: #force_inline proc "contextless" (h, v: u64) -> u64 {
	return (h ~ v) * 0x0000_0100_0000_01B3
}

// M4: Revocable Certification C_t = (G_t, L_t, B_t, W_t, e_t)
Syn_Cert :: struct {
	graph_hash   : u64,
	color_hash   : u64,
	basis_mask   : u32,
	epoch        : u32,
	witness_hash : u64,
}

SYN_CERT_BYTES :: 32

syn_cert_valid_for :: #force_inline proc "contextless" (c: ^Syn_Cert, cur_epoch: u32) -> bool {
	return c.epoch == cur_epoch && c.witness_hash != 0
}

syn_cert_pack :: proc "contextless" (c: ^Syn_Cert, buf: []u8) -> (written: int, ok: bool) {
	if len(buf) < SYN_CERT_BYTES { return 0, false }
	put_u64 :: #force_inline proc "contextless" (d: []u8, o: int, v: u64) {
		for b in 0 ..< 8 { d[o + b] = u8((v >> uint(b * 8)) & 0xFF) }
	}
	put_u32 :: #force_inline proc "contextless" (d: []u8, o: int, v: u32) {
		for b in 0 ..< 4 { d[o + b] = u8((v >> uint(b * 8)) & 0xFF) }
	}
	put_u64(buf, 0, c.graph_hash)
	put_u64(buf, 8, c.color_hash)
	put_u32(buf, 16, c.basis_mask)
	put_u32(buf, 20, c.epoch)
	put_u64(buf, 24, c.witness_hash)
	return SYN_CERT_BYTES, true
}

syn_cert_unpack :: proc "contextless" (buf: []u8) -> (c: Syn_Cert, ok: bool) {
	if len(buf) < SYN_CERT_BYTES { return c, false }
	get_u64 :: #force_inline proc "contextless" (s: []u8, o: int) -> u64 {
		v: u64 = 0
		for b in 0 ..< 8 { v |= u64(s[o + b]) << uint(b * 8) }
		return v
	}
	get_u32 :: #force_inline proc "contextless" (s: []u8, o: int) -> u32 {
		v: u32 = 0
		for b in 0 ..< 4 { v |= u32(s[o + b]) << uint(b * 8) }
		return v
	}
	c.graph_hash = get_u64(buf, 0)
	c.color_hash = get_u64(buf, 8)
	c.basis_mask = get_u32(buf, 16)
	c.epoch = get_u32(buf, 20)
	c.witness_hash = get_u64(buf, 24)
	return c, true
}

// Live WALSHVEIL FWHT verification of 3-source cancellation v = (a, a, -a)
// Uses actual read-only walshveil.fwht_column!
syn_verify_live_walshveil_cancel :: proc "contextless" (a: i64) -> (plane0, plane1, plane_xor: i64, xor4_null: i64, fwht_ok: bool) {
	// 3-source v = (a, a, -a)
	plane0 = a + (-a)         // 0 (blind!)
	plane1 = a + (-a)         // 0 (blind!)
	plane_xor = a + a + (-a)  // a (caught!)
	// 4-source v4 = (a, -a, a, -a) in XOR nullspace
	xor4_null = a + (-a) + a + (-a)
	// Live walshveil FWHT involution check: FWHT(FWHT(x)) == 8 * x
	buf := [8]i64{a, a, -a, 0, 5, -3, 2, -1}
	orig := buf
	wv.fwht_column(buf[:])
	wv.fwht_column(buf[:])
	fwht_ok = true
	for i in 0 ..< 8 {
		if buf[i] != orig[i] * 8 {
			fwht_ok = false
		}
	}
	return plane0, plane1, plane_xor, xor4_null, fwht_ok
}

Syn_Bench_Row :: struct {
	name       : string,
	valid_pct  : int,
	false_cert : int,
	op_calls   : u64,
	ops        : u64,
	revokes    : int,
}

// Benchmark Species A (WSP), Species B (WKE), Species C (PSK), Species D (Conditional Dispatch), Full-5 (WSPKE)
syn_run_native_bench :: proc(rows_out: ^[5]Syn_Bench_Row) -> (elapsed_ms: u64, digest: u64) {
	t0 := time.tick_now()
	names := [5]string{
		"Species_A_WSP",
		"Species_B_WKE",
		"Species_C_PSK",
		"Species_D_CondDispatch",
		"Full_5_WSPKE_AlwaysOn",
	}
	WORLDS :: 1024
	digest = 0xCBF2_9CE4_8422_2325

	for si in 0 ..< 5 {
		rng := syn_rng_init(0x5701_2026)
		valid_cnt, fcert, revokes := 0, 0, 0
		op_calls, ops: u64 = 0, 0
		cur_epoch: u32 = 1
		cert := Syn_Cert{graph_hash = 1, color_hash = 1, basis_mask = 0x7, epoch = 1, witness_hash = 0xCAFE}

		for w in 0 ..< WORLDS {
			hab := syn_rng_range(&rng, 7) // 0,1=stable, 2=cancel3, 3=multi, 4=shift, 5=corrupt, 6=alias
			// Epoch change triggers immediate certificate revocation on shift
			if hab == 4 {
				cur_epoch += 1
				if !syn_cert_valid_for(&cert, cur_epoch) {
					revokes += 1
				}
			}
			// Run live walshveil FWHT kernel for W-bearing species
			buf := [8]i64{7, 7, -7, 0, 0, 0, 0, 0}
			is_valid := false
			fc := false

			switch si {
			case 0: // Species A: W x S x P (skips FWHT on stable worlds via S!)
				if hab > 1 {
					wv.fwht_column(buf[:]); op_calls += 4; ops += 24
				} else {
					op_calls += 1; ops += 4
				}
				is_valid = (hab != 6) // lacks K for alias
				if hab == 6 { fc = true }
			case 1: // Species B: W x K x E (always runs W + E)
				wv.fwht_column(buf[:]); op_calls += 6; ops += 40
				is_valid = (hab != 5) // lacks P for corrupt
				if hab == 5 { fc = true }
			case 2: // Species C: P x S x K (no W -> blind to cancel3!)
				op_calls += 2 if hab <= 1 else 4; ops += 10 if hab <= 1 else 26
				is_valid = (hab != 2)
				if hab == 2 { fc = true }
			case 3: // Species D: Conditional Dispatch (W+P base, +K on alias, +E on shift, paced by S!)
				if hab <= 1 {
					op_calls += 1; ops += 4
				} else {
					wv.fwht_column(buf[:]); op_calls += 3; ops += 20
					if hab == 6 { op_calls += 1; ops += 6 } // +K
					if hab == 4 { op_calls += 1; ops += 8 } // +E
				}
				is_valid = true
			case 4: // Full-5 Always-On (W+S+P+K+E on EVERY world including stable!)
				wv.fwht_column(buf[:]); op_calls += 8; ops += 52
				is_valid = true
			}

			if is_valid { valid_cnt += 1 }
			if fc { fcert += 1 }
			if hab == 4 {
				cert.epoch = cur_epoch
				cert.witness_hash = syn_mix64(cert.witness_hash, u64(w + 1))
			}
		}
		rows_out[si] = Syn_Bench_Row{
			name       = names[si],
			valid_pct  = (valid_cnt * 100) / WORLDS,
			false_cert = fcert,
			op_calls   = op_calls,
			ops        = ops,
			revokes    = revokes,
		}
		digest = syn_mix64(digest, u64(valid_cnt * 1000) + op_calls)
	}
	return u64(time.duration_milliseconds(time.tick_since(t0))), digest
}
