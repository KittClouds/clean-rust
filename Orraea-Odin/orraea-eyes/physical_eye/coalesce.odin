package physical_eye

MAX_COALESCE_RANGES :: 32

Byte_Range :: struct {
	start: u64,
	end:   u64,
}

Coalesce_Error :: enum u8 {
	None,
	Bad_Count,
	Bad_Range,
	Bad_Order,
	Short_Output,
}

Coalesce_Result :: struct {
	err:          Coalesce_Error,
	count:        int,
	input_ranges: int,
	input_bytes:  u64,
	output_bytes: u64,
	gap_bytes:    u64,
}

// Merge adjacent requests exactly when the intervening gap is no more costly
// than starting another cold read. The caller owns output storage.
coalesce_ranges :: proc "contextless" (input: []Byte_Range, lambda_bytes: u64, output: []Byte_Range) -> Coalesce_Result {
	result: Coalesce_Result
	result.input_ranges = len(input)
	if len(input) == 0 || len(input) > MAX_COALESCE_RANGES { result.err = .Bad_Count; return result }
	if len(output) < len(input) { result.err = .Short_Output; return result }
	for range, i in input {
		if range.start >= range.end { result.err = .Bad_Range; return result }
		if i > 0 && range.start < input[i-1].end { result.err = .Bad_Order; return result }
		result.input_bytes += range.end-range.start
	}
	current := input[0]
	for i in 1 ..< len(input) {
		next := input[i]
		gap := next.start-current.end
		if gap <= lambda_bytes {
			current.end = next.end
			result.gap_bytes += gap
		} else {
			output[result.count] = current
			result.count += 1
			current = next
		}
	}
	output[result.count] = current
	result.count += 1
	for range in output[:result.count] { result.output_bytes += range.end-range.start }
	return result
}

coalesced_objective :: proc "contextless" (ranges: []Byte_Range, lambda_bytes: u64) -> u64 {
	bytes: u64 = 0
	for range in ranges { bytes += range.end-range.start }
	return bytes+u64(len(ranges))*lambda_bytes
}
