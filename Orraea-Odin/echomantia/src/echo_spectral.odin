package echomantia

// ---- arithmetic modulo 257 and 263 without division ----

// 256 = -1 (mod 257), so bytes are added with alternating signs. Valid below 2^24.
mod257 :: #force_inline proc "contextless" (x: u32) -> u32 {
	r := i32(x & 255) - i32((x >> 8) & 255) + i32(x >> 16)
	if r < 0 {
		r += 257
	}
	if r >= 257 {
		r -= 257
	}
	return u32(r)
}

// Barrett: 63791 = floor(2^24 divided by 263). Valid below 2^24.
mod263 :: #force_inline proc "contextless" (x: u32) -> u32 {
	q := u32((u64(x) * 63791) >> 24)
	r := x - q * 263
	if r >= 263 {
		r -= 263
	}
	return r
}

mod257_signed :: proc "contextless" (x: i32) -> u16 {
	if x >= 0 {
		return u16(mod257(u32(x)))
	}
	r := mod257(u32(-x))
	return u16(257 - r) if r != 0 else 0
}

@(rodata)
INV_257 := [257]u16{
	0, 1, 129, 86, 193, 103, 43, 147, 225, 200, 180, 187, 150, 178, 202, 120, 241, 121, 100, 230,
	90, 49, 222, 190, 75, 72, 89, 238, 101, 195, 60, 199, 249, 148, 189, 235, 50, 132, 115, 145,
	45, 163, 153, 6, 111, 40, 95, 175, 166, 21, 36, 126, 173, 97, 119, 243, 179, 248, 226, 61,
	30, 59, 228, 102, 253, 87, 74, 234, 223, 149, 246, 181, 25, 169, 66, 24, 186, 247, 201, 244,
	151, 165, 210, 96, 205, 127, 3, 65, 184, 26, 20, 209, 176, 152, 216, 46, 83, 53, 139, 135,
	18, 28, 63, 5, 215, 164, 177, 245, 188, 224, 250, 44, 218, 116, 124, 38, 113, 134, 159, 54,
	15, 17, 158, 140, 114, 220, 51, 85, 255, 2, 172, 206, 37, 143, 117, 99, 240, 242, 203, 98,
	123, 144, 219, 133, 141, 39, 213, 7, 33, 69, 12, 80, 93, 42, 252, 194, 229, 239, 122, 118,
	204, 174, 211, 41, 105, 81, 48, 237, 231, 73, 192, 254, 130, 52, 161, 47, 92, 106, 13, 56,
	10, 71, 233, 191, 88, 232, 76, 11, 108, 34, 23, 183, 170, 4, 155, 29, 198, 227, 196, 31,
	9, 78, 14, 138, 160, 84, 131, 221, 236, 91, 82, 162, 217, 146, 251, 104, 94, 212, 112, 142,
	125, 207, 22, 68, 109, 8, 58, 197, 62, 156, 19, 168, 185, 182, 67, 35, 208, 167, 27, 157,
	136, 16, 137, 55, 79, 107, 70, 77, 57, 32, 110, 214, 154, 64, 171, 128, 256,
}

// ---- recurrence recovery ----

Spectral_Result :: struct {
	order:  int, // linear complexity
	rank:   int, // Hankel rank, found independently
	cert:   bool, // 2 * order + 1 <= samples, and rank = order
	status: Echo_Status,
	poly:   [MAX_SERIES + 1]u16, // 1 + c1 x + ... : h[t] + c1 h[t-1] + ... = 0 (mod 257)
}

// Berlekamp-Massey over GF(257). Series of at most MAX_SERIES reduced values.
berlekamp_massey_257 :: proc "contextless" (s: []u16, c: ^[MAX_SERIES + 1]u16) -> (order: int) {
	b, saved: [MAX_SERIES + 1]u16
	c^ = {}
	c[0], b[0] = 1, 1
	gap := 1
	last_inv := u32(1)
	for n in 0 ..< len(s) {
		d := u32(0)
		for i in 0 ..= order {
			d += u32(c[i]) * u32(s[n - i])
		}
		d = mod257(d)
		if d == 0 {
			gap += 1
			continue
		}
		grow := order << 1 <= n
		if grow {
			saved = c^
		}
		minus := 257 - mod257(d * last_inv)
		for i in 0 ..= n - gap + 1 { // b was saved at least gap samples ago, so it is no longer than this
			if b[i] != 0 {
				c[i + gap] = u16(mod257(u32(c[i + gap]) + minus * u32(b[i])))
			}
		}
		if grow {
			order = n + 1 - order
			b = saved
			last_inv = u32(INV_257[d])
			gap = 1
		} else {
			gap += 1
		}
	}
	return
}

// Rank over GF(257) of the largest square Hankel matrix h[i + j] the samples can fill.
hankel_rank_257 :: proc "contextless" (s: []u16) -> (rank: int) {
	K :: (MAX_SERIES + 1) >> 1
	m: [K][K]u16
	k := (len(s) + 1) >> 1
	for i in 0 ..< k {
		for j in 0 ..< k {
			m[i][j] = s[i + j]
		}
	}
	for col in 0 ..< k {
		pivot := rank
		for pivot < k && m[pivot][col] == 0 {
			pivot += 1
		}
		if pivot == k {
			continue
		}
		m[rank], m[pivot] = m[pivot], m[rank]
		inv := u32(INV_257[m[rank][col]])
		for i in rank + 1 ..< k {
			if m[i][col] == 0 {
				continue
			}
			minus := 257 - mod257(u32(m[i][col]) * inv)
			for j in col ..< k {
				m[i][j] = u16(mod257(u32(m[i][j]) + minus * u32(m[rank][j])))
			}
		}
		rank += 1
	}
	return
}

// order_bound is the longest recurrence an honest linear world of this size could need. Enough samples to expose
// such a recurrence, and still none, means the signal is not linear. Fewer samples only mean "listen longer".
spectral_certify :: proc "contextless" (s: []u16, order_bound: int, res: ^Spectral_Result) {
	res^ = {}
	if len(s) == 0 || len(s) > MAX_SERIES {
		res.status = .REFUSED_INSUFFICIENT_LEN
		return
	}
	res.order = berlekamp_massey_257(s, &res.poly)
	res.rank = hankel_rank_257(s)
	switch {
	case res.order == 0: // silence proves nothing
		res.status = .REFUSED_INSUFFICIENT_LEN
	case (res.order << 1) + 1 <= len(s) && res.rank == res.order:
		res.cert = true
		res.status = .OK_EXACT
	case len(s) >= (order_bound << 1) + 1:
		res.status = .REFUSED_NON_LINEAR_DRIFT
	case:
		res.status = .REFUSED_INSUFFICIENT_LEN
	}
}

// Continues the series: known holds at least res.order samples, ahead receives the next ones.
spectral_rollout :: proc "contextless" (res: ^Spectral_Result, known: []u16, ahead: []u16) {
	for t in 0 ..< len(ahead) {
		sum := u32(0)
		for i in 1 ..= res.order {
			at := len(known) + t - i
			h := known[at] if at < len(known) else ahead[at - len(known)]
			sum += u32(res.poly[i]) * u32(h)
		}
		r := mod257(sum)
		ahead[t] = u16(257 - r) if r != 0 else 0
	}
}

// Listens to <receiver| A^t |source> for both primes and tries to recover the recurrence.
resonate :: proc(port: Probe_Port, source, receiver: u16, m257, m263: []u16, thread: ^Echo_Thread, res: ^Spectral_Result) -> (r: Echo_Receipt_64) {
	r.stage_op = .RESONANCE
	r.aperture_kind = .LIN_1PT if source == receiver else .LIN_2PT
	r.probes_billed = 1
	res^ = {}
	if len(m257) != len(m263) || !port.emit_linear_mod(port.ctx, source, receiver, .LINEAR, m257, m263) {
		r.status = .REFUSED_INVALID_PORT
		res.status = r.status
		receipt_seal(thread, &r)
		return
	}
	spectral_certify(m257, int(port.n_ports), res)
	r.status = res.status
	r.echo_digest = digest_u16(digest_u16(0, m257), m263)
	r.aux_digest = digest_u16(0, res.poly[:res.order + 1])
	r.bm_order_l = u16(res.order)
	r.hankel_rank = u16(res.rank)
	if res.cert {
		r.flags |= ECHO_FLAG_BM_CERT
	}
	receipt_seal(thread, &r)
	return
}

// Asks whether a wave echo still follows an exact recurrence. A leapfrog wave carries two time levels, hence 2N.
resonate_wave :: proc(echo: []i32, n_ports: int, thread: ^Echo_Thread, res: ^Spectral_Result) -> (r: Echo_Receipt_64) {
	s: [MAX_SERIES]u16
	n := min(len(echo), MAX_SERIES)
	for i in 0 ..< n {
		s[i] = mod257_signed(echo[i])
	}
	spectral_certify(s[:n], n_ports << 1, res)
	r.stage_op = .RESONANCE
	r.aperture_kind = .WAVE_1D_OR_GRAPH
	r.status = res.status
	r.echo_digest = digest_i32(0, echo)
	r.aux_digest = digest_u16(0, res.poly[:res.order + 1])
	r.bm_order_l = u16(res.order)
	r.hankel_rank = u16(res.rank)
	r.l2_energy_lo = energy_i32(echo)
	if res.cert {
		r.flags |= ECHO_FLAG_BM_CERT
	}
	receipt_seal(thread, &r)
	return
}
