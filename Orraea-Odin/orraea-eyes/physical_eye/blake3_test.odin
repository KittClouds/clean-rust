package physical_eye

import "core:testing"

b3_test_hex_digit :: proc "contextless" (value: u8) -> u8 {
	if value >= '0' && value <= '9' { return value-'0' }
	if value >= 'a' && value <= 'f' { return value-'a'+10 }
	return 0xff
}

b3_test_parse_hex :: proc "contextless" (text: string) -> ([32]u8, bool) {
	digest: [32]u8
	if len(text) != 64 { return digest, false }
	for i in 0 ..< 32 {
		hi := b3_test_hex_digit(text[i*2])
		lo := b3_test_hex_digit(text[i*2+1])
		if hi == 0xff || lo == 0xff { return digest, false }
		digest[i] = (hi<<4)|lo
	}
	return digest, true
}

@(test)
test_blake3_official_empty_and_abc_vectors :: proc(t: ^testing.T) {
	empty, empty_err := blake3_hash_32(nil)
	empty_expected, empty_ok := b3_test_parse_hex("af1349b9f5f9a1a6a0404dea36dcc9499bcb25c9adc112b7cc9a93cae41f3262")
	testing.expect_value(t, empty_err, B3_Error.None)
	testing.expect(t, empty_ok && empty == empty_expected, "official BLAKE3 empty-message digest")
	abc := [?]u8{'a','b','c'}
	abc_hash, abc_err := blake3_hash_32(abc[:])
	abc_expected, abc_ok := b3_test_parse_hex("6437b3ac38465133ffb63b75273a8db548c558465d79db03fd359c6cd5bd9d85")
	testing.expect_value(t, abc_err, B3_Error.None)
	testing.expect(t, abc_ok && abc_hash == abc_expected, "official BLAKE3 abc digest")
}

@(test)
test_blake3_chunk_boundaries_and_bound :: proc(t: ^testing.T) {
	data: [1_025]u8
	for i in 0 ..< len(data) { data[i] = u8((i*37+11)%256) }
	left, left_err := blake3_hash_32(data[:1_024])
	right, right_err := blake3_hash_32(data[:])
	testing.expect_value(t, left_err, B3_Error.None)
	testing.expect_value(t, right_err, B3_Error.None)
	testing.expect(t, left != right, "crossing a BLAKE3 chunk boundary changes the digest")
	too_large: [B3_MAX_BYTES+1]u8
	_, large_err := blake3_hash_32(too_large[:])
	testing.expect_value(t, large_err, B3_Error.Too_Large)
}
