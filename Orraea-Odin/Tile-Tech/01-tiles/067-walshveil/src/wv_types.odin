// WALSHVEIL: exact integer interference control for operators that can only be called.
// The core never allocates, divides, uses floats or calls back with a context. Callers supply every buffer.
package walshveil

import "core:math/bits"

MAX_BLOCKS :: 256
MAX_DIM :: 2048
MAX_LOG :: 13 // up to 8,192 probes
WORDS :: 4
// No sum may need more bits than this besides the sign. At 58, the squares of all responses and of all channels still
// fit in 128 bits at the largest size: 2 * 58 + 11.
MAX_BITS :: 58

Block_Set :: [WORDS]u64

Wv_Status :: enum u8 {
	UNSET, // a zeroed receipt never reads as valid
	CERTIFIED_EXACT,
	CERTIFIED_CONDITIONAL, // exact if the stated structural assumption holds
	EXACT_DYADIC, // exact, with a power-of-two denominator that does not cancel
	PARTIAL_SHIELD,
	UNRESOLVED_ALIAS,
	UNRESOLVED_AUDIT,
	REFUSED_GRAPH_MISMATCH,
	REFUSED_OPERATOR_CONTRACT,
	REFUSED_EPOCH_MISMATCH,
	REFUSED_OVERFLOW,
	REFUSED_CAPACITY,
	REFUSED_BUDGET,
	REFUSED_CORRUPTION,
	REFUSED_UNSUPPORTED,
}

Wv_Faculty :: enum u8 {
	NONE,
	PINCH,
	NORMLOCK,
	SPECTRAL,
	CHROMATIC,
	CODEVEIL,
	HOLO_DEMUX,
	PARALLAX,
	PRISM,
	AEGIS,
	RENT,
}

Wv_Route :: enum u8 {
	REFUSE,
	DIRECT_MASK,
	DIRECT_ISOLATE,
	GAIN_CORRECTED_ISOLATE,
	PAIRED_SIGN, // added: one full call plus one call per block with that block negated
	STREAM_PINCH,
	SELECTIVE_SPECTRAL,
	FULL_FWHT,
	CHROMATIC,
	AUDITED_CHROMATIC,
	CODING_SHIELD,
	HOLO_DEMUX,
}

// Separate facts about a result, kept apart from the status.
FLAG_COMPLETE :: u16(1 << 0) // every scheduled probe ran
FLAG_INTEGER :: u16(1 << 1) // every numerator divided evenly
FLAG_DYADIC :: u16(1 << 2)
FLAG_ASSUMES_GRAPH :: u16(1 << 3) // exact only if the declared interference graph is complete
FLAG_ASSUMES_LINEAR :: u16(1 << 4)
FLAG_ASSUMES_GAIN :: u16(1 << 5) // exact only if the gain ignores the sign changes
FLAG_PARSEVAL :: u16(1 << 6)
FLAG_AUDITED :: u16(1 << 7)
FLAG_REPROBED :: u16(1 << 8) // probe 0 was asked again at the end and answered the same

Wv_Receipt_64 :: struct #align (64) {
	tick:           u64,
	payload_digest: u64,
	root:           u64, // chains this receipt to the one before it
	sched_digest:   u64,
	op_epoch:       u64,
	work:           u64, // integer element operations, as counted by the library
	calls:          u32, // operator calls
	blocks:         u16,
	dim:            u16,
	flags:          u16,
	faculty:        Wv_Faculty,
	route:          Wv_Route,
	status:         Wv_Status,
	coverage:       u8, // audited share of same-label block pairs that were excited, 0 to 255
	log_probes:     u8,
	shift:          u8, // denominator is 2^shift
}
#assert(size_of(Wv_Receipt_64) == 64 && align_of(Wv_Receipt_64) == 64)

// Which evaluation a response belongs to. Two responses may be combined only if these agree.
Wv_Epoch_Slot :: struct #align (64) {
	op_epoch:        u64,
	input_digest:    u64,
	sched_digest:    u64,
	contract_digest: u64,
	payload_digest:  u64,
	slot_digest:     u64, // covers all other fields
	probe:           u32,
	arithmetic:      u32, // ARITH_I64
	_pad:            u64,
}
#assert(size_of(Wv_Epoch_Slot) == 64)
ARITH_I64 :: u32(64)

Wv_Cap :: enum u8 {
	LINEAR,
	SIGN_INVARIANT_GAIN, // F(x) = g(x) A x, with g unchanged by flipping whole blocks
	GAIN_READABLE,
	ZEROED_BLOCKS_OK, // inputs with zeroed blocks are legal
	STATELESS,
	RESETTABLE,
	POLYNOMIAL,
}
Wv_Caps :: bit_set[Wv_Cap;u8]

Wv_Domain :: enum u8 {
	SIGNED,
	BIPOLAR, // every entry is +1 or -1
	BLOCK_BALANCED, // every block sums to zero; makes mean subtraction harmless
}

Wv_Operator_Contract :: struct {
	revision:     u64,
	call_cost_ps: u64,
	dim:          u32,
	caps:         Wv_Caps,
	domain:       Wv_Domain,
	in_bits:      u8, // every input entry fits in this many bits besides the sign
	out_bits:     u8,
}

Wv_Operator :: struct {
	ctx:      rawptr,
	contract: Wv_Operator_Contract,
	eval:     proc "contextless" (ctx: rawptr, x, y: []i64) -> bool,
	epoch:    proc "contextless" (ctx: rawptr) -> u64,
	gain:     proc "contextless" (ctx: rawptr, x: []i64) -> i64, // only with GAIN_READABLE
	reset:    proc "contextless" (ctx: rawptr), // only with RESETTABLE
}

Wv_Partition :: struct {
	k:     int,
	start: [MAX_BLOCKS + 1]u32,
}

Wv_Label_Family :: enum u8 {
	STANDARD, // 0, 1, 2, ...
	NONZERO, // 1, 2, 3, ...
	ODD_PARITY, // distinct labels with an odd number of ones
	EXTENDED_HAMMING, // 2i + 1
	EBCH16, // columns of the EBCH(16,7,6) parity check
	EBCH64, // columns of the EBCH(64,51,6) parity check
	COLORS, // one label per colour of an interference graph
	INDEPENDENT, // one bit per block: every sign pattern
	CUSTOM,
}

Wv_Label_Schedule :: struct {
	k:        int,
	m:        uint, // 2^m probes
	family:   Wv_Label_Family,
	injective: bool, // no two blocks share a label
	digest:   u64,
	label:    [MAX_BLOCKS]u16,
	plane:    [MAX_LOG]Block_Set, // plane[b] = the blocks whose label has bit b
}

Wv_Audit_State :: struct {
	pairs, excited: u32, // same-label ordered block pairs; those whose source block is nonzero
	edges:          u32, // undeclared edges located
	ambiguous_rows: u32,
	calls:          u32,
	noted:          u32,
	edge:           [16][2]u16, // {row block, source block}
}

// Read-only view of a full or partial set of character numerators, channel-major.
Wv_Spectral_View :: struct {
	numerators: []i64,
	channels:   int,
	dim:        int,
	shift:      uint, // divide by 2^shift
	first_log:  uint, // channels are 0 ..< 2^first_log of the full 2^shift
}

Wv_Thread :: struct {
	root, tick: u64,
}

mix64 :: #force_inline proc "contextless" (x: u64) -> u64 {
	z := x
	z = (z ~ (z >> 30)) * 0xbf58476d1ce4e5b9
	z = (z ~ (z >> 27)) * 0x94d049bb133111eb
	return z ~ (z >> 31)
}

// An integrity digest against accidents. It is not a signature.
absorb :: #force_inline proc "contextless" (h, word: u64) -> u64 {
	return mix64((h ~ word) + 0x9e3779b97f4a7c15)
}

digest_i64 :: proc "contextless" (start: u64, xs: []i64) -> u64 {
	h := absorb(start, u64(len(xs)))
	for x in xs { h = absorb(h, u64(x)) }
	return h
}

contract_digest :: proc "contextless" (c: Wv_Operator_Contract) -> u64 {
	h := absorb(absorb(1, c.revision), u64(c.dim))
	return absorb(h, u64(transmute(u8)c.caps) | u64(c.domain) << 8 | u64(c.in_bits) << 16 | u64(c.out_bits) << 24)
}

receipt_root :: proc "contextless" (previous: u64, r: ^Wv_Receipt_64) -> u64 {
	words := transmute([8]u64)r^
	h := previous
	for w, i in words {
		if i != 2 { h = absorb(h, w) }
	}
	return h
}

receipt_seal :: proc "contextless" (t: ^Wv_Thread, r: ^Wv_Receipt_64) {
	t.tick += 1
	r.tick = t.tick
	r.root = receipt_root(t.root, r)
	t.root = r.root
}

// Bits needed for |x|. The most negative number needs 64, which no bound admits.
bits_of :: #force_inline proc "contextless" (x: i64) -> uint {
	return 64 - uint(bits.count_leading_zeros(u64(abs(x)))) // abs(min(i64)) stays min(i64), read here as 2^63
}

// Bits needed by the largest |x|. OR keeps the top bit of every magnitude, so one pass is enough.
bits_of_all :: proc "contextless" (xs: []i64) -> uint {
	fold := u64(0)
	for x in xs {
		s := x >> 63
		fold |= u64((x ~ s) - s)
	}
	return 64 - uint(bits.count_leading_zeros(fold))
}

set_has :: #force_inline proc "contextless" (s: Block_Set, i: int) -> bool {
	return s[i >> 6] >> uint(i & 63) & 1 == 1
}

set_put :: #force_inline proc "contextless" (s: ^Block_Set, i: int) {
	s[i >> 6] |= u64(1) << uint(i & 63)
}

next_log :: proc "contextless" (n: int) -> (m: uint) {
	for 1 << m < n { m += 1 }
	return
}
