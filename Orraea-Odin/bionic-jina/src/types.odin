package bionic_jina

// Frozen EuroBERT / Jina-v5-Nano constants & C6B custody
HIDDEN_SIZE          :: 768
INTERMEDIATE_SIZE    :: 3072
NUM_LAYERS           :: 12
NUM_HEADS            :: 12
HEAD_DIM             :: 64
HALF_HEAD_DIM        :: 32
VOCAB_SIZE           :: 128_256
MAX_POSITIONS        :: 8192
MAX_SEQ_LEN          :: 1024
RMS_EPS              :: f32(1e-5)
ATTN_SCALE           :: f32(0.125)
EOS_TOKEN_ID         :: i32(128001)
PAD_TOKEN_ID         :: i32(128004)
ROTATION_BLOCK_SIZE  :: 256
DEFAULT_ROTATION_SEED :: u64(0x4352_5953_5441_4C4C)

DEFAULT_GPU_MICROBATCH_SEQS   :: 24
DEFAULT_GPU_MICROBATCH_TOKENS :: 2048
CUDA_GRAPH_MAX_SEQS           :: 32
CUDA_GRAPH_MAX_TOKENS         :: 2048

// Packed crystal binary format: "BJIN01\x00\x00"
BJIN_MAGIC_0 :: u32(0x4E494A42) // "BJIN"
BJIN_MAGIC_1 :: u32(0x00003130) // "01\0\0"
BJIN_VERSION :: u32(1)
BJIN_HEADER_SIZE :: 128
BJIN_TOC_ENTRY_SIZE :: 32

FLAG_VOCAB_Q8 :: u32(1 << 0)

// SHA/BLAKE3 custody digest for c6b_frozen_v1.crbin payload:
// 77d070b80efa3039dcf07222675f1896b3eacc5eede77fa984376f598cb75da4
FROZEN_C6B_BLAKE3 :: [32]u8{
	0x77, 0xd0, 0x70, 0xb8, 0x0e, 0xfa, 0x30, 0x39,
	0xdc, 0xf0, 0x72, 0x22, 0x67, 0x5f, 0x18, 0x96,
	0xb3, 0xea, 0xcc, 0x5e, 0xed, 0xe7, 0x7f, 0xa9,
	0x84, 0x37, 0x6f, 0x59, 0x8c, 0xb7, 0x5d, 0xa4,
}

Vocab_Format :: enum u8 {
	F16_Row = 0,
	Q8_Row  = 1,
}

Jina_Profile :: enum u8 {
	G5_Compact_Host = 0,
	P3_Packed_Cpu   = 1,
	P5_Proj_Cpu     = 2,
}

Engine_Lifecycle :: enum u8 {
	Cold    = 0,
	Warm    = 1,
	Evicted = 2,
}

Crystal_Header :: struct #packed {
	magic_0:           u32,
	magic_1:           u32,
	version:           u32,
	flags:             u32,
	vocab_size:        u32,
	hidden_size:       u32,
	intermediate_size: u32,
	num_layers:        u32,
	num_heads:         u32,
	max_positions:     u32,
	eos_token_id:      u32,
	pad_token_id:      u32,
	rotation_seed:     u64,
	section_count:     u32,
	rms_eps_bits:      u32,
	c6b_blake3:        [32]u8,
	file_blake3:       [32]u8,
}
#assert(size_of(Crystal_Header) == BJIN_HEADER_SIZE)

Toc_Entry :: struct #packed {
	tag:    [8]u8,
	offset: u64,
	size:   u64,
	meta0:  u32,
	meta1:  u32,
}
#assert(size_of(Toc_Entry) == BJIN_TOC_ENTRY_SIZE)

// Header at start of BPE_TOK section
Bpe_Section_Header :: struct #packed {
	vocab_count:     u32,
	merge_count:     u32,
	added_count:     u32,
	vocab_blob_bytes: u32,
	added_blob_bytes: u32,
	reserved:        [12]u8,
}
#assert(size_of(Bpe_Section_Header) == 32)

Bpe_Merge_Record :: struct #packed {
	left_id:   u32,
	right_id:  u32,
	merged_id: u32,
}
#assert(size_of(Bpe_Merge_Record) == 12)

Bpe_Added_Record :: struct #packed {
	id:       u32,
	str_off:  u32,
	str_len:  u16,
	flags:    u8, // bit 0: lstrip, bit 1: rstrip, bit 2: special
	reserved: u8,
}
#assert(size_of(Bpe_Added_Record) == 12)

// Packed descriptor for each fused layer slab inside C6B_Q4 section:
// Per layer l in 0..11: QKV [2304, 768], O [768, 768], GateUp [6144, 768], Down [768, 3072]
C6b_Slab_Kind :: enum int {
	QKV     = 0,
	O       = 1,
	Gate_Up = 2,
	Down    = 3,
}

C6b_Slab_View :: struct {
	out_dim:    int,
	in_dim:     int,
	frag_bytes: []u8,  // [ng][N/8][32 lanes][32 bytes]
	scales_f16: []u16, // [ng][N]
}

Engine_Telemetry :: struct {
	profile:           Jina_Profile,
	vocab_format:      Vocab_Format,
	lifecycle:         Engine_Lifecycle,
	load_count:        u64,
	evict_count:       u64,
	last_load_ms:      f64,
	vram_before_bytes: u64,
	vram_after_bytes:  u64,
	vram_delta_bytes:  u64,
	vram_weights_bytes: u64,
	vram_scratch_bytes: u64,
	host_vocab_bytes:  u64,
	captured_graphs:   int,
}
