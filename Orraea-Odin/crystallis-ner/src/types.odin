package crystallis_ner

GRBIN01_MAGIC :: "GRBIN01\x00"
TOKBIN01_MAGIC :: "TOKBIN01"
GRBIN01_VERSION :: u32(1)
GRBIN01_HEADER_BYTES :: 128
GRBIN01_TOC_COUNT :: 8
GRBIN01_PAYLOAD_START :: 128

FLAG_ENC_Q4   :: u32(1 << 0)
FLAG_VOCAB_Q8 :: u32(1 << 1)
FLAG_ENC_Q8   :: u32(1 << 2)

VOCAB_ROWS        :: 128011
HIDDEN_SIZE       :: 384
INTERMEDIATE_SIZE :: 1536
NUM_LAYERS        :: 12
NUM_HEADS         :: 6
HEAD_DIM          :: 64
REL_POS_LEN       :: 512
BOUNDARY_DIM      :: 128
POOL_SIZE         :: 192
Q4_GROUP          :: 128
MAX_SEQ_LEN       :: 512
BUCKET_COUNT      :: 7

LENGTH_BUCKETS :: [BUCKET_COUNT]int{64, 128, 256, 320, 384, 448, 512}

// File binary structures matching pack_grbin01.py bit-for-bit.
GRBIN01_Header :: struct #packed {
	magic:             [8]u8,
	version:           u32,
	flags:             u32,
	vocab_rows:        u32,
	hidden_size:       u32,
	intermediate_size: u32,
	num_layers:        u32,
	num_heads:         u32,
	q4_group_size:     u32,
	total_bytes:       u64,
	payload_blake3:    [32]u8,
	reserved:          [48]u8,
}
#assert(size_of(GRBIN01_Header) == 128)

Toc_Entry :: struct #packed {
	tag:    [8]u8,
	offset: u64,
	size:   u64,
	extra:  u64,
}
#assert(size_of(Toc_Entry) == 32)

Tokbin_Header :: struct #packed {
	magic:       [8]u8,
	vocab_size:  u32,
	added_count: u32,
	node_count:  u32,
	edge_count:  u32,
	unk_score:   f32,
	unk_id:      u32,
}
#assert(size_of(Tokbin_Header) == 32)

Tok_Trie_Node :: struct #packed {
	edge_start: u32,
	edge_count: u16,
	_pad:       u16,
	token_id:   i32,
}
#assert(size_of(Tok_Trie_Node) == 12)

Tok_Added :: struct #packed {
	id:   u32,
	len:  u16,
	text: [34]u8,
}
#assert(size_of(Tok_Added) == 40)

Ner_Mode :: enum u8 {
	FP16        = 0,
	Q4_F16Vocab = 1,
	Q4_Q8Vocab  = 2,
	Q8_Q8Vocab  = 3,
	CPU_Q4      = 4,
}

Word_Token :: struct {
	start_byte: u32,
	end_byte:   u32,
	text:       string, // slice into input UTF-8 text
}

Mention :: struct {
	text:       string, // slice into source text
	label:      string, // label string (caller-owned slice)
	score:      f32,
	start_byte: u32,
	end_byte:   u32,
	word_start: u16,
	word_end:   u16,
	query_id:   u16,
}

Viterbi_DP :: struct {
	score: [2048]f64,
	len:   [2048]i32,
	id:    [2048]i32,
	path:  [2048]i32,
}

Ner_Scratch :: struct {
	words:      [dynamic]Word_Token,
	lower_buf:  [dynamic]u8,
	input_ids:  [dynamic]i32,
	attn_mask:  [dynamic]i32,
	word_idx:   [dynamic]i32,
	word_mask:  [dynamic]i32,
	query_idx:  [dynamic]i32,
	query_mask: [dynamic]i32,
	viterbi:    ^Viterbi_DP, // heap allocated once in init so stack stays small
	cand_tmp:   [dynamic]Mention,
	wis_p:      [dynamic]int,
	wis_dp:     [dynamic]f64,
	wis_take:   [dynamic]bool,
	results:    [dynamic]Mention,
}

Crystal_Telemetry :: struct {
	mode:               Ner_Mode,
	file_bytes:         u64,
	blake3:             [32]u8,
	verified:           bool,
	loaded:             bool,
	ready:              bool,
	vram_weights_bytes: u64,
	vram_scratch_bytes: u64,
	vram_total_delta:   u64,
	host_vocab_bytes:   u64,
}
