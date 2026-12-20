package physical_eye

B3_MAX_BYTES :: 65_536
B3_MAX_CHUNKS :: 64
B3_BLOCK_LEN :: 64
B3_CHUNK_LEN :: 1_024
B3_CHUNK_START :: u32(1)
B3_CHUNK_END :: u32(2)
B3_PARENT :: u32(4)
B3_ROOT :: u32(8)

B3_IV :: [8]u32{0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19}
B3_PERMUTATION :: [16]int{2,6,3,10,7,0,4,13,1,11,12,5,9,14,15,8}

B3_Error :: enum u8 {
	None,
	Too_Large,
}

B3_Output :: struct {
	cv:        [8]u32,
	block:     [16]u32,
	counter:   u64,
	block_len: u32,
	flags:     u32,
}

b3_rotr32 :: proc "contextless" (value: u32, amount: u32) -> u32 {
	return (value >> amount) | (value << (32-amount))
}

b3_g :: proc "contextless" (state: ^[16]u32, a,b,c,d: int, x,y: u32) {
	state[a] = state[a]+state[b]+x
	state[d] = b3_rotr32(state[d] ~ state[a],16)
	state[c] += state[d]
	state[b] = b3_rotr32(state[b] ~ state[c],12)
	state[a] = state[a]+state[b]+y
	state[d] = b3_rotr32(state[d] ~ state[a],8)
	state[c] += state[d]
	state[b] = b3_rotr32(state[b] ~ state[c],7)
}

b3_round :: proc "contextless" (state: ^[16]u32, message: [16]u32) {
	b3_g(state,0,4,8,12,message[0],message[1])
	b3_g(state,1,5,9,13,message[2],message[3])
	b3_g(state,2,6,10,14,message[4],message[5])
	b3_g(state,3,7,11,15,message[6],message[7])
	b3_g(state,0,5,10,15,message[8],message[9])
	b3_g(state,1,6,11,12,message[10],message[11])
	b3_g(state,2,7,8,13,message[12],message[13])
	b3_g(state,3,4,9,14,message[14],message[15])
}

b3_permute :: proc "contextless" (message: [16]u32) -> [16]u32 {
	permuted: [16]u32
	permutation := B3_PERMUTATION
	for i in 0 ..< 16 { permuted[i] = message[permutation[i]] }
	return permuted
}

b3_compress :: proc "contextless" (output: B3_Output, root: bool) -> [16]u32 {
	state: [16]u32
	for i in 0 ..< 8 { state[i] = output.cv[i] }
	iv := B3_IV
	for i in 0 ..< 4 { state[8+i] = iv[i] }
	state[12] = u32(output.counter)
	state[13] = u32(output.counter >> 32)
	state[14] = output.block_len
	state[15] = output.flags
	if root { state[15] |= B3_ROOT }
	message := output.block
	for round in 0 ..< 7 {
		b3_round(&state, message)
		if round < 6 { message = b3_permute(message) }
	}
	result: [16]u32
	for i in 0 ..< 8 {
		result[i] = state[i] ~ state[i+8]
		result[i+8] = state[i+8] ~ output.cv[i]
	}
	return result
}

b3_chaining_value :: proc "contextless" (output: B3_Output) -> [8]u32 {
	words := b3_compress(output, false)
	result: [8]u32
	for i in 0 ..< 8 { result[i] = words[i] }
	return result
}

b3_block_words :: proc "contextless" (bytes: []u8) -> [16]u32 {
	words: [16]u32
	for i in 0 ..< len(bytes) {
		word := i/4
		shift := u32((i%4)*8)
		words[word] |= u32(bytes[i]) << shift
	}
	return words
}

b3_chunk_output :: proc "contextless" (bytes: []u8, chunk_counter: u64) -> B3_Output {
	block_count := max(1,(len(bytes)+B3_BLOCK_LEN-1)/B3_BLOCK_LEN)
	cv := B3_IV
	for block_index in 0 ..< block_count-1 {
		start := block_index*B3_BLOCK_LEN
		block := b3_block_words(bytes[start:start+B3_BLOCK_LEN])
		flags := u32(0)
		if block_index == 0 { flags |= B3_CHUNK_START }
		output := B3_Output{cv=cv,block=block,counter=chunk_counter,block_len=B3_BLOCK_LEN,flags=flags}
		cv = b3_chaining_value(output)
	}
	last_start := (block_count-1)*B3_BLOCK_LEN
	last_len := len(bytes)-last_start
	last: []u8
	if last_len > 0 { last = bytes[last_start:last_start+last_len] }
	flags := B3_CHUNK_END
	if block_count == 1 { flags |= B3_CHUNK_START }
	return B3_Output{cv=cv,block=b3_block_words(last),counter=chunk_counter,block_len=u32(last_len),flags=flags}
}

b3_parent_output :: proc "contextless" (left,right: [8]u32) -> B3_Output {
	block: [16]u32
	for i in 0 ..< 8 { block[i] = left[i]; block[i+8] = right[i] }
	return B3_Output{cv=B3_IV,block=block,counter=0,block_len=64,flags=B3_PARENT}
}

blake3_hash_32 :: proc "contextless" (bytes: []u8) -> ([32]u8, B3_Error) {
	if len(bytes) > B3_MAX_BYTES { return {}, .Too_Large }
	chunk_count := max(1,(len(bytes)+B3_CHUNK_LEN-1)/B3_CHUNK_LEN)
	outputs: [B3_MAX_CHUNKS]B3_Output
	for chunk_index in 0 ..< chunk_count {
		start := chunk_index*B3_CHUNK_LEN
		end := min(len(bytes),start+B3_CHUNK_LEN)
		outputs[chunk_index] = b3_chunk_output(bytes[start:end],u64(chunk_index))
	}
	count := chunk_count
	for count > 1 {
		next: [B3_MAX_CHUNKS]B3_Output
		next_count := 0
		i := 0
		for i < count {
			if i+1 < count {
				left := b3_chaining_value(outputs[i])
				right := b3_chaining_value(outputs[i+1])
				next[next_count] = b3_parent_output(left,right)
			} else {
				next[next_count] = outputs[i]
			}
			next_count += 1
			i += 2
		}
		outputs = next
		count = next_count
	}
	root_words := b3_compress(outputs[0],true)
	result: [32]u8
	for i in 0 ..< 32 {
		result[i] = u8(root_words[i/4] >> u32((i%4)*8))
	}
	return result, .None
}
