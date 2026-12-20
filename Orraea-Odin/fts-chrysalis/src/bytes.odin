package chrysalis

import "core:bytes"
import "core:encoding/endian"

Bytes_Compare :: #force_inline proc (a, b: []u8) -> i32 {
	return i32(bytes.compare(a, b))
}

Bytes_Equal :: #force_inline proc (a, b: []u8) -> bool {
	return bytes.equal(a, b)
}

Bytes_Has_Prefix :: #force_inline proc (value, prefix: []u8) -> bool {
	return bytes.has_prefix(value, prefix)
}

Bytes_Contains :: #force_inline proc (haystack, needle: []u8) -> bool {
	return bytes.contains(haystack, needle)
}

// Key_Prefix returns the big-endian zero-padded first 8 bytes of an arbitrary byte slice.
Key_Prefix :: #force_inline proc "contextless" (key: []u8) -> u64 {
	n := len(key)
	if n >= 8 {
		return endian.unchecked_get_u64be(key)
	}
	v := u64(0)
	for i := 0; i < n; i += 1 {
		v |= u64(key[i]) << u64((7 - i) * 8)
	}
	return v
}

// Bytes_Compare_With_Prefix compares two slices using precomputed 8-byte big-endian prefixes.
Bytes_Compare_With_Prefix :: #force_inline proc(a: []u8, a_pfx: u64, b: []u8, b_pfx: u64) -> i32 {
	if a_pfx != b_pfx {
		return -1 if a_pfx < b_pfx else 1
	}
	al := len(a)
	bl := len(b)
	if al <= 8 || bl <= 8 {
		if al < bl { return -1 }
		if al > bl { return 1 }
		return 0
	}
	return Bytes_Compare(a[8:], b[8:])
}
