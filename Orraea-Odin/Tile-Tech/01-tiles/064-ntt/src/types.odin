// Exact number-theoretic transforms, convolution, polynomials and big integers. Integers only, no division.
package ntt

Mode :: enum u8 {
	UNSET           = 0,
	CYCLIC          = 1,
	NEGACYCLIC      = 2,
	OVERLAP_SAVE    = 3,
	CORRELATION     = 4,
	HANKEL          = 5,
	POLY_DIVMOD     = 6,
	POLY_MULTIPOINT = 7,
	BIGINT_MUL      = 8,
	SWIFFT_12289    = 9,
}

Status :: enum u8 {
	UNSET                  = 0,
	OK_EXACT_GOLDILOCKS    = 1, // exact integers, one prime
	OK_EXACT_CRT2          = 2, // exact integers, two primes
	OK_MODULAR_RING        = 3, // exact residues modulo the ring's prime
	OK_DIRECT_FASTPATH     = 4, // exact, computed without a transform
	REFUSED_OVERFLOW       = 5,
	REFUSED_INVALID_SIZE   = 6,
	REFUSED_NON_INVERTIBLE = 7,
	REFUSED_DIV_BY_ZERO    = 8,
}

FLAG_TIED_PEAK :: u8(1) // correlation: another delay reaches the same peak

// One per public call. On a refusal the output is left untouched, and result and aux are 0.
Ntt_Receipt_64 :: struct #align (64) {
	result_u64:     u64, // digest of the output; the best delay for CORRELATION
	aux_u64:        u64, // digest of the inputs; the low 64 bits of the peak for CORRELATION
	bound_lo_u64:   u64, // ||x||_1 * ||y||_1, which no output can exceed; all ones if over 128 bits
	bound_hi_u64:   u64,
	state_epoch:    u64, // 1 for the first call on a context, then one more each time
	origin_root:    u64, // chains every other field to the previous receipt
	n_len_u32:      u32, // transform length, or the output length if none was used
	field_muls_u32: u32, // modular multiplications; plain word multiplications on the direct path
	mode:           Mode,
	status:         Status,
	flags:          u8,
	reserved:       [5]u8,
}
#assert(size_of(Ntt_Receipt_64) == 64 && align_of(Ntt_Receipt_64) == 64)

is_ok :: proc "contextless" (s: Status) -> bool { return s >= .OK_EXACT_GOLDILOCKS && s <= .OK_DIRECT_FASTPATH }

// Reversible in z, so two different values never collide here.
mix64 :: proc "contextless" (x: u64) -> u64 {
	z := x
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

absorb :: proc "contextless" (h, w: u64) -> u64 { return mix64((h ~ w) + 0x9E37_79B9_7F4A_7C15) }

// Four independent lanes, then the lanes and the length. Finds accidents; it is not a signature.
digest :: proc "contextless" (words: []u64) -> u64 {
	h := [4]u64{0x243F_6A88_85A3_08D3, 0x1319_8A2E_0370_7344, 0xA409_3822_299F_31D0, 0x082E_FA98_EC4E_6C89}
	n := len(words) & ~int(3)
	for i := 0; i < n; i += 4 {
		w := words[i:][:4]
		for k in 0 ..< 4 { h[k] = (h[k] ~ w[k]) * 0x9E37_79B9_7F4A_7C15; h[k] ~= h[k] >> 32 }
	}
	for w, k in words[n:] { h[k] = (h[k] ~ w) * 0x9E37_79B9_7F4A_7C15; h[k] ~= h[k] >> 32 }
	root := u64(len(words))
	for x in h { root = absorb(root, x) }
	return root
}

as_words :: proc "contextless" (s: []$T) -> []u64 { return ([^]u64)(raw_data(s))[:len(s) * size_of(T) >> 3] }

receipt_root :: proc "contextless" (r: Ntt_Receipt_64, previous: u64) -> u64 {
	w := transmute([8]u64)r
	h := previous
	for x, i in w { if i != 5 { h = absorb(h, x) } }
	return h
}

// Number of receipts, from the first, that continue `start` without a break.
chain_length :: proc "contextless" (receipts: []Ntt_Receipt_64, start: u64) -> int {
	root := start
	for r, i in receipts {
		if receipt_root(r, root) != r.origin_root || (i > 0 && r.state_epoch != receipts[i - 1].state_epoch + 1) { return i }
		root = r.origin_root
	}
	return len(receipts)
}

// Tables, working memory and the receipt chain. One per thread. Nothing below allocates after ctx_make
// except fir_make, which builds a filter.
Ctx :: struct {
	plan:    Plan,
	q:       Q_Plan,
	scratch: []u64,
	used:    int,
	peak:    int,
	epoch:   u64,
	root:    u64,
}

GENESIS_ROOT :: u64(0x4E54_5441_3030_3131)

// Transforms up to 2^logn_max points.
ctx_make :: proc(logn_max: uint, allocator := context.allocator) -> (c: Ctx, ok: bool) {
	if logn_max > 26 { return {}, false }
	c.plan = plan_make(logn_max, allocator) or_return
	words, err := make([]u64, max(int(10 + logn_max) << logn_max, 256), allocator)
	if err != nil {
		plan_destroy(&c.plan, allocator)
		return {}, false
	}
	c.scratch = words
	q_plan_init(&c.q)
	c.root = GENESIS_ROOT
	return c, true
}

ctx_destroy :: proc(c: ^Ctx, allocator := context.allocator) {
	plan_destroy(&c.plan, allocator)
	delete(c.scratch, allocator)
	c^ = {}
}

// Working memory, given back by restoring c.used.
@(private)
take :: proc "contextless" (c: ^Ctx, n: int) -> []u64 {
	at := c.used
	c.used += (n + 7) & ~int(7)
	c.peak = max(c.peak, c.used)
	return c.scratch[at:][:n]
}

@(private)
seal :: proc "contextless" (c: ^Ctx, r: Ntt_Receipt_64) -> Ntt_Receipt_64 {
	r := r
	c.epoch += 1
	r.state_epoch = c.epoch
	r.origin_root = receipt_root(r, c.root)
	c.root = r.origin_root
	return r
}

@(private)
refuse :: proc "contextless" (c: ^Ctx, mode: Mode, status: Status, n: int, bound: u128 = 0) -> Ntt_Receipt_64 {
	return seal(c, {mode = mode, status = status, n_len_u32 = u32(n), bound_lo_u64 = u64(bound), bound_hi_u64 = u64(bound >> 64)})
}

@(private)
log2_ceil :: proc "contextless" (n: int) -> uint {
	k: uint = 0
	for 1 << k < n { k += 1 }
	return k
}
