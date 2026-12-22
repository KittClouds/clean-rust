package bionic_llm

import "core:fmt"
import "core:mem"
import "core:strings"
import win "core:sys/windows"
import vk "vendor:vulkan"

// Pure Odin GGUF v2/v3 parser + zero-mmap streaming VRAM slab uploader.
// Reads metadata via buffered File I/O and streams tensor payloads directly through
// the reusable 64 MiB host-visible staging buffer via Windows OVERLAPPED ReadFile.

Gguf_Val_Type :: enum u32 {
	U8      = 0,
	I8      = 1,
	U16     = 2,
	I16     = 3,
	U32     = 4,
	I32     = 5,
	F32     = 6,
	Bool    = 7,
	String  = 8,
	Array   = 9,
	U64     = 10,
	I64     = 11,
	F64     = 12,
}

File_Reader :: struct {
	handle: win.HANDLE,
	event:  win.HANDLE,
	pos:    u64,
	buf:    []u8,
	b_pos:  int,
	b_len:  int,
	size:   u64,
}

file_reader_open :: proc(path: string, buf_size := 256 * 1024) -> (r: File_Reader, err: Llm_Error) {
	wide: [4096]u16
	wp := win.utf8_to_wstring_buf(wide[:], path)
	if wp == nil do return {}, .Io_Open
	h := win.CreateFileW(
		wp,
		win.GENERIC_READ,
		win.FILE_SHARE_READ,
		nil,
		win.OPEN_EXISTING,
		win.FILE_FLAG_OVERLAPPED | win.FILE_FLAG_SEQUENTIAL_SCAN,
		nil,
	)
	if h == nil || h == win.INVALID_HANDLE_VALUE do return {}, .Io_Open
	ev := win.CreateEventW(nil, win.TRUE, win.FALSE, nil)
	if ev == nil || ev == win.INVALID_HANDLE_VALUE {
		win.CloseHandle(h)
		return {}, .Io_Open
	}
	sz: win.LARGE_INTEGER
	if !win.GetFileSizeEx(h, &sz) || sz < 0 {
		win.CloseHandle(ev)
		win.CloseHandle(h)
		return {}, .Io_Read
	}
	r.handle = h
	r.event = ev
	r.size = u64(sz)
	r.buf = make([]u8, buf_size)
	return r, .None
}

file_reader_close :: proc(r: ^File_Reader) {
	if len(r.buf) > 0 do delete(r.buf)
	if r.event != nil && r.event != win.INVALID_HANDLE_VALUE do win.CloseHandle(r.event)
	if r.handle != nil && r.handle != win.INVALID_HANDLE_VALUE do win.CloseHandle(r.handle)
	r^ = {}
}

file_read_at_raw :: proc(h: win.HANDLE, ev: win.HANDLE, offset: u64, dst: [^]u8, count: u64) -> Llm_Error {
	done := u64(0)
	for done < count {
		want := win.DWORD(min(count - done, 64 * 1024 * 1024))
		ov := win.OVERLAPPED{OffsetFull = offset + done, hEvent = ev}
		win.ResetEvent(ev)
		got: win.DWORD
		ok := win.ReadFile(h, dst[done:], want, &got, &ov)
		if !ok {
			if win.GetLastError() != win.ERROR_IO_PENDING do return .Io_Read
			if !win.GetOverlappedResult(h, &ov, &got, win.TRUE) do return .Io_Read
		}
		if got == 0 do return .Io_Read
		done += u64(got)
	}
	return .None
}

@(private = "file")
rd_bytes :: proc(r: ^File_Reader, dst: []u8) -> bool {
	need := len(dst)
	off := 0
	for off < need {
		avail := r.b_len - r.b_pos
		if avail == 0 {
			rem := r.size - r.pos
			if rem == 0 do return false
			want := min(u64(len(r.buf)), rem)
			if file_read_at_raw(r.handle, r.event, r.pos, raw_data(r.buf), want) != .None do return false
			r.pos += want
			r.b_pos = 0
			r.b_len = int(want)
			avail = r.b_len
		}
		take := min(need - off, avail)
		copy(dst[off : off + take], r.buf[r.b_pos : r.b_pos + take])
		r.b_pos += take
		off += take
	}
	return true
}

@(private = "file")
rd_skip :: proc(r: ^File_Reader, n: u64) -> bool {
	avail := u64(r.b_len - r.b_pos)
	if n <= avail {
		r.b_pos += int(n)
		return true
	}
	left := n - avail
	if r.pos + left > r.size do return false
	r.pos += left
	r.b_pos = 0
	r.b_len = 0
	return true
}

@(private = "file")
rd_u32 :: proc(r: ^File_Reader) -> (u32, bool) {
	b: [4]u8
	if !rd_bytes(r, b[:]) do return 0, false
	return (cast(^u32)&b[0])^, true
}

@(private = "file")
rd_i32 :: proc(r: ^File_Reader) -> (i32, bool) {
	u, ok := rd_u32(r)
	return i32(u), ok
}

@(private = "file")
rd_u64 :: proc(r: ^File_Reader) -> (u64, bool) {
	b: [8]u8
	if !rd_bytes(r, b[:]) do return 0, false
	return (cast(^u64)&b[0])^, true
}

@(private = "file")
rd_f32 :: proc(r: ^File_Reader) -> (f32, bool) {
	u, ok := rd_u32(r)
	return transmute(f32)u, ok
}

@(private = "file")
rd_bool :: proc(r: ^File_Reader) -> (bool, bool) {
	b: [1]u8
	if !rd_bytes(r, b[:]) do return false, false
	return b[0] != 0, true
}

@(private = "file")
rd_string :: proc(r: ^File_Reader, allocator := context.allocator) -> (string, bool) {
	n, ok := rd_u64(r)
	if !ok || n > 64 * 1024 * 1024 do return "", false
	if n == 0 do return "", true
	buf := make([]u8, int(n), allocator)
	if !rd_bytes(r, buf) {
		delete(buf, allocator)
		return "", false
	}
	return string(buf), true
}

@(private = "file")
scalar_size :: proc "contextless" (vt: Gguf_Val_Type) -> u64 {
	#partial switch vt {
	case .U8, .I8, .Bool: return 1
	case .U16, .I16:      return 2
	case .U32, .I32, .F32: return 4
	case .U64, .I64, .F64: return 8
	}
	return 0
}

@(private = "file")
rd_skip_val :: proc(r: ^File_Reader, vt: Gguf_Val_Type) -> bool {
	if sz := scalar_size(vt); sz > 0 do return rd_skip(r, sz)
	if vt == .String {
		n, ok := rd_u64(r)
		if !ok do return false
		return rd_skip(r, n)
	}
	if vt == .Array {
		et_u, ok1 := rd_u32(r)
		cnt, ok2 := rd_u64(r)
		if !ok1 || !ok2 do return false
		et := Gguf_Val_Type(et_u)
		if sz := scalar_size(et); sz > 0 do return rd_skip(r, sz * cnt)
		for _ in 0 ..< cnt {
			if !rd_skip_val(r, et) do return false
		}
		return true
	}
	return false
}

Gguf_Tok_Data :: struct {
	tokens:      [dynamic]string, // owned
	token_types: [dynamic]i32,
	merges:      [dynamic]string, // owned
}

gguf_tok_data_destroy :: proc(td: ^Gguf_Tok_Data) {
	for s in td.tokens do delete(s)
	for s in td.merges do delete(s)
	delete(td.tokens)
	delete(td.token_types)
	delete(td.merges)
	td^ = {}
}

Gguf_Model :: struct {
	path:             string, // owned
	version:          u32,
	alignment:        u64,
	data_offset:      u64,
	total_tensor_bytes: u64,
	config:           Model_Config,
	tensors:          [dynamic]Tensor_Ref,
	tensor_map:       map[string]int,
	layers:           []Layer_Weights,
	tok_embd:         Tensor_Ref,
	output_norm:      Tensor_Ref,
	output_weight:    Tensor_Ref,
	has_output_weight: bool,
	slabs:            [dynamic]Vk_Slab,
	tok_data:         Gguf_Tok_Data,
	uploaded:         bool,
	uploaded_bytes:   u64,
}

gguf_model_destroy :: proc(ctx: ^Vk_Context, m: ^Gguf_Model) {
	if ctx != nil && ctx.device != nil {
		for &s in m.slabs do vk_buffer_destroy(ctx, &s.buf)
	}
	delete(m.slabs)
	for &t in m.tensors do delete(t.name)
	delete(m.tensors)
	delete(m.tensor_map)
	if len(m.layers) > 0 do delete(m.layers)
	if len(m.config.arch) > 0 do delete(m.config.arch)
	if len(m.config.name) > 0 do delete(m.config.name)
	if len(m.config.tokenizer_model) > 0 do delete(m.config.tokenizer_model)
	if len(m.config.tokenizer_pre) > 0 do delete(m.config.tokenizer_pre)
	if len(m.path) > 0 do delete(m.path)
	gguf_tok_data_destroy(&m.tok_data)
	m^ = {}
}

gguf_open_header :: proc(path: string, load_tokenizer := true) -> (m: Gguf_Model, err: Llm_Error) {
	r, rerr := file_reader_open(path)
	if rerr != .None do return {}, rerr
	defer file_reader_close(&r)

	magic, ok := rd_u32(&r)
	if !ok || magic != GGUF_MAGIC do return {}, .Bad_Gguf
	ver, ok_v := rd_u32(&r)
	if !ok_v || (ver != 2 && ver != 3) do return {}, .Bad_Gguf
	n_tensors, ok_nt := rd_u64(&r)
	n_kv, ok_kv := rd_u64(&r)
	if !ok_nt || !ok_kv || n_tensors > 100_000 || n_kv > 100_000 do return {}, .Bad_Gguf

	m.path = strings.clone(path)
	m.version = ver
	m.alignment = 32
	m.config.rope_freq_base = 10000.0
	m.config.rope_freq_scale = 1.0
	m.config.rms_eps = 1e-5
	m.config.bos_token_id = 1
	m.config.eos_token_id = 2
	m.config.unk_token_id = -1
	m.config.pad_token_id = -1
	m.config.rope_mode = .NeoX_Half_Split
	defer if err != .None do gguf_model_destroy(nil, &m)

	// Pass through KV entries; match arch-prefixed keys cleanly.
	for _ in 0 ..< n_kv {
		key, ok_k := rd_string(&r, context.temp_allocator)
		if !ok_k do return {}, .Bad_Gguf
		vt_u, ok_vt := rd_u32(&r)
		if !ok_vt do return {}, .Bad_Gguf
		vt := Gguf_Val_Type(vt_u)

		switch key {
		case "general.architecture":
			if vt != .String do return {}, .Bad_Gguf
			s, oks := rd_string(&r)
			if !oks do return {}, .Bad_Gguf
			m.config.arch = s
		case "general.name":
			if vt == .String {
				s, oks := rd_string(&r)
				if !oks do return {}, .Bad_Gguf
				m.config.name = s
			} else if !rd_skip_val(&r, vt) do return {}, .Bad_Gguf
		case "general.alignment":
			if vt == .U32 {
				v, okv := rd_u32(&r)
				if !okv || v == 0 do return {}, .Bad_Gguf
				m.alignment = u64(v)
			} else if !rd_skip_val(&r, vt) do return {}, .Bad_Gguf
		case "tokenizer.ggml.model":
			if vt == .String {
				s, oks := rd_string(&r)
				if !oks do return {}, .Bad_Gguf
				m.config.tokenizer_model = s
			} else if !rd_skip_val(&r, vt) do return {}, .Bad_Gguf
		case "tokenizer.ggml.pre":
			if vt == .String {
				s, oks := rd_string(&r)
				if !oks do return {}, .Bad_Gguf
				m.config.tokenizer_pre = s
			} else if !rd_skip_val(&r, vt) do return {}, .Bad_Gguf
		case "tokenizer.ggml.bos_token_id":
			if vt == .U32 {
				v, okv := rd_u32(&r); if !okv do return {}, .Bad_Gguf
				m.config.bos_token_id = i32(v)
			} else if !rd_skip_val(&r, vt) do return {}, .Bad_Gguf
		case "tokenizer.ggml.eos_token_id":
			if vt == .U32 {
				v, okv := rd_u32(&r); if !okv do return {}, .Bad_Gguf
				m.config.eos_token_id = i32(v)
			} else if !rd_skip_val(&r, vt) do return {}, .Bad_Gguf
		case "tokenizer.ggml.unknown_token_id":
			if vt == .U32 {
				v, okv := rd_u32(&r); if !okv do return {}, .Bad_Gguf
				m.config.unk_token_id = i32(v)
			} else if !rd_skip_val(&r, vt) do return {}, .Bad_Gguf
		case "tokenizer.ggml.padding_token_id":
			if vt == .U32 {
				v, okv := rd_u32(&r); if !okv do return {}, .Bad_Gguf
				m.config.pad_token_id = i32(v)
			} else if !rd_skip_val(&r, vt) do return {}, .Bad_Gguf
		case "tokenizer.ggml.add_bos_token":
			if vt == .Bool {
				v, okv := rd_bool(&r); if !okv do return {}, .Bad_Gguf
				m.config.add_bos = v
			} else if !rd_skip_val(&r, vt) do return {}, .Bad_Gguf
		case "tokenizer.ggml.add_eos_token":
			if vt == .Bool {
				v, okv := rd_bool(&r); if !okv do return {}, .Bad_Gguf
				m.config.add_eos = v
			} else if !rd_skip_val(&r, vt) do return {}, .Bad_Gguf
		case "tokenizer.ggml.tokens":
			if load_tokenizer && vt == .Array {
				et_u, ok1 := rd_u32(&r); cnt, ok2 := rd_u64(&r)
				if !ok1 || !ok2 || Gguf_Val_Type(et_u) != .String do return {}, .Bad_Gguf
				m.tok_data.tokens = make([dynamic]string, 0, int(cnt))
				for _ in 0 ..< cnt {
					s, oks := rd_string(&r)
					if !oks do return {}, .Bad_Gguf
					append(&m.tok_data.tokens, s)
				}
			} else if !rd_skip_val(&r, vt) do return {}, .Bad_Gguf
		case "tokenizer.ggml.token_type":
			if load_tokenizer && vt == .Array {
				et_u, ok1 := rd_u32(&r); cnt, ok2 := rd_u64(&r)
				if !ok1 || !ok2 || Gguf_Val_Type(et_u) != .I32 do return {}, .Bad_Gguf
				m.tok_data.token_types = make([dynamic]i32, int(cnt))
				if cnt > 0 && !rd_bytes(&r, mem.slice_to_bytes(m.tok_data.token_types[:])) do return {}, .Bad_Gguf
			} else if !rd_skip_val(&r, vt) do return {}, .Bad_Gguf
		case "tokenizer.ggml.merges":
			if load_tokenizer && vt == .Array {
				et_u, ok1 := rd_u32(&r); cnt, ok2 := rd_u64(&r)
				if !ok1 || !ok2 || Gguf_Val_Type(et_u) != .String do return {}, .Bad_Gguf
				m.tok_data.merges = make([dynamic]string, 0, int(cnt))
				for _ in 0 ..< cnt {
					s, oks := rd_string(&r)
					if !oks do return {}, .Bad_Gguf
					append(&m.tok_data.merges, s)
				}
			} else if !rd_skip_val(&r, vt) do return {}, .Bad_Gguf
		case:
			// Check architecture-prefixed hyperparameters
			matched := false
			if len(m.config.arch) > 0 && strings.has_prefix(key, m.config.arch) && len(key) > len(m.config.arch) + 1 && key[len(m.config.arch)] == '.' {
				sub_k := key[len(m.config.arch) + 1:]
				switch sub_k {
				case "block_count":
					if vt == .U32 { v, okv := rd_u32(&r); if !okv do return {}, .Bad_Gguf; m.config.n_layers = v; matched = true }
				case "embedding_length":
					if vt == .U32 { v, okv := rd_u32(&r); if !okv do return {}, .Bad_Gguf; m.config.dim = v; matched = true }
				case "feed_forward_length":
					if vt == .U32 { v, okv := rd_u32(&r); if !okv do return {}, .Bad_Gguf; m.config.ffn_dim = v; matched = true }
				case "attention.head_count":
					if vt == .U32 { v, okv := rd_u32(&r); if !okv do return {}, .Bad_Gguf; m.config.n_heads = v; matched = true }
				case "attention.head_count_kv":
					if vt == .U32 { v, okv := rd_u32(&r); if !okv do return {}, .Bad_Gguf; m.config.n_kv_heads = v; matched = true }
				case "attention.key_length":
					if vt == .U32 { v, okv := rd_u32(&r); if !okv do return {}, .Bad_Gguf; m.config.head_dim = v; matched = true }
				case "rope.dimension_count":
					if vt == .U32 { v, okv := rd_u32(&r); if !okv do return {}, .Bad_Gguf; m.config.rope_dim = v; matched = true }
				case "rope.freq_base":
					if vt == .F32 { v, okv := rd_f32(&r); if !okv do return {}, .Bad_Gguf; m.config.rope_freq_base = v; matched = true }
				case "attention.layer_norm_rms_epsilon":
					if vt == .F32 { v, okv := rd_f32(&r); if !okv do return {}, .Bad_Gguf; m.config.rms_eps = v; matched = true }
				case "context_length":
					if vt == .U32 { v, okv := rd_u32(&r); if !okv do return {}, .Bad_Gguf; m.config.context_len = v; matched = true }
				case "vocab_size":
					if vt == .U32 { v, okv := rd_u32(&r); if !okv do return {}, .Bad_Gguf; m.config.vocab_size = v; matched = true }
				}
			}
			if !matched && !rd_skip_val(&r, vt) do return {}, .Bad_Gguf
		}
	}

	if m.config.arch == "llama" || m.config.arch == "mistral" || m.config.arch == "gemma" || m.config.arch == "gemma2" {
		m.config.rope_mode = .Interleaved
	} else {
		m.config.rope_mode = .NeoX_Half_Split
	}

	if m.config.head_dim == 0 && m.config.n_heads > 0 {
		m.config.head_dim = m.config.dim / m.config.n_heads
	}
	if m.config.n_kv_heads == 0 do m.config.n_kv_heads = m.config.n_heads
	if m.config.rope_dim == 0 do m.config.rope_dim = m.config.head_dim
	if m.config.vocab_size == 0 && len(m.tok_data.tokens) > 0 {
		m.config.vocab_size = u32(len(m.tok_data.tokens))
	}

	// Read tensor table
	m.tensors = make([dynamic]Tensor_Ref, 0, int(n_tensors))
	m.tensor_map = make(map[string]int, int(n_tensors))
	for _ in 0 ..< n_tensors {
		tname, ok_n := rd_string(&r)
		if !ok_n do return {}, .Bad_Gguf
		nd, ok_d := rd_u32(&r)
		if !ok_d || nd == 0 || nd > 4 {
			delete(tname)
			return {}, .Bad_Gguf
		}
		tr := Tensor_Ref{name = tname, n_dims = nd, slab_idx = -1}
		elems := u64(1)
		for d in 0 ..< nd {
			dv, ok_dv := rd_u64(&r)
			if !ok_dv {
				delete(tname)
				return {}, .Bad_Gguf
			}
			tr.dims[d] = dv
			elems *= dv
		}
		tt_u, ok_tt := rd_u32(&r)
		off, ok_off := rd_u64(&r)
		if !ok_tt || !ok_off {
			delete(tname)
			return {}, .Bad_Gguf
		}
		tr.qtype = Ggml_Type(tt_u)
		tr.elems = elems
		tr.file_off = off
		nb, nb_ok := ggml_tensor_bytes(tr.qtype, elems)
		if !nb_ok {
			// Leave bytes=0 so header inspection still works; upload fails closed on unsupported quant.
			tr.bytes = 0
		} else {
			tr.bytes = nb
			m.total_tensor_bytes += nb
		}
		idx := len(m.tensors)
		append(&m.tensors, tr)
		m.tensor_map[tr.name] = idx
	}

	// Exact file offset where tensor data begins
	cur_pos := r.pos - u64(r.b_len - r.b_pos)
	m.data_offset = align_up(cur_pos, m.alignment)
	return m, .None
}

@(private = "file")
resolve_tensor :: proc(m: ^Gguf_Model, name: string) -> (tr: Tensor_Ref, found: bool) {
	idx, ok := m.tensor_map[name]
	if !ok do return {}, false
	return m.tensors[idx], true
}

// Plans <= 1 GiB DEVICE_LOCAL VRAM slabs and streams every tensor through the 64 MiB
// staging buffer using Windows OVERLAPPED ReadFile (zero mmap, flat host RAM).
gguf_upload_to_gpu :: proc(ctx: ^Vk_Context, m: ^Gguf_Model) -> Llm_Error {
	if m.uploaded do return .None
	if m.config.n_layers == 0 || m.config.dim == 0 do return .Bad_Gguf

	// Validate all tensors we need are supported formats.
	for t in m.tensors {
		if t.bytes == 0 do return .Unsupported_Quant
	}

	// Plan slabs (each <= VRAM_SLAB_BYTES, or exact aligned tensor size if larger).
	cur_slab := -1
	cur_off := u64(0)
	slab_sizes := make([dynamic]u64, 0, 8, context.temp_allocator)
	for &t in m.tensors {
		sz := align_up(t.bytes, TENSOR_ALIGN)
		if cur_slab < 0 || cur_off + sz > VRAM_SLAB_BYTES {
			if cur_slab >= 0 do slab_sizes[cur_slab] = cur_off
			append(&slab_sizes, max(sz, 0))
			cur_slab = len(slab_sizes) - 1
			cur_off = 0
		}
		t.slab_idx = i32(cur_slab)
		t.slab_off = cur_off
		cur_off += sz
	}
	if cur_slab >= 0 do slab_sizes[cur_slab] = cur_off

	m.slabs = make([dynamic]Vk_Slab, len(slab_sizes))
	for s_sz, si in slab_sizes {
		buf, err := vk_buffer_create(ctx, s_sz, {.STORAGE_BUFFER, .TRANSFER_DST, .TRANSFER_SRC}, {.DEVICE_LOCAL}, true)
		if err != .None do return err
		m.slabs[si] = Vk_Slab{buf = buf, used = s_sz}
	}

	// Stream tensors from disk -> reusable 64 MiB staging ring -> VRAM slab.
	// Batches multiple tensors per single vkQueueSubmit + fence wait (dramatically fewer stalls).
	r, rerr := file_reader_open(m.path, 4096)
	if rerr != .None do return rerr
	defer file_reader_close(&r)

	MAX_BATCH_COPIES :: 128
	copies: [MAX_BATCH_COPIES]vk.BufferCopy
	copy_count := 0
	staged_used := u64(0)
	cur_copy_slab := -1

	flush_copies :: proc(ctx: ^Vk_Context, dst_buf: vk.Buffer, copies: []vk.BufferCopy) -> Llm_Error {
		if len(copies) == 0 do return .None
		_ = vk.ResetCommandBuffer(ctx.copy_cmd_buf, {})
		bi := vk.CommandBufferBeginInfo{
			sType = .COMMAND_BUFFER_BEGIN_INFO,
			flags = {.ONE_TIME_SUBMIT},
		}
		if vk.BeginCommandBuffer(ctx.copy_cmd_buf, &bi) != .SUCCESS do return .Vulkan_Submit
		vk.CmdCopyBuffer(ctx.copy_cmd_buf, ctx.staging.handle, dst_buf, u32(len(copies)), raw_data(copies))
		if vk.EndCommandBuffer(ctx.copy_cmd_buf) != .SUCCESS do return .Vulkan_Submit
		return vk_submit_and_wait(ctx, ctx.copy_cmd_buf)
	}

	for &t in m.tensors {
		slab := &m.slabs[t.slab_idx]
		t.gpu_addr = slab.buf.addr + t.slab_off

		if cur_copy_slab >= 0 && cur_copy_slab != int(t.slab_idx) {
			if err := flush_copies(ctx, m.slabs[cur_copy_slab].buf.handle, copies[:copy_count]); err != .None do return err
			copy_count = 0
			staged_used = 0
		}
		cur_copy_slab = int(t.slab_idx)

		pos := u64(0)
		file_base := m.data_offset + t.file_off
		for pos < t.bytes {
			rem_stage := STAGING_RING_BYTES - staged_used
			if rem_stage < 256 || copy_count >= MAX_BATCH_COPIES {
				if err := flush_copies(ctx, slab.buf.handle, copies[:copy_count]); err != .None do return err
				copy_count = 0
				staged_used = 0
				rem_stage = STAGING_RING_BYTES
			}
			chunk := min(t.bytes - pos, rem_stage)
			if err := file_read_at_raw(r.handle, r.event, file_base + pos, ctx.staging.mapped[staged_used:], chunk); err != .None {
				return err
			}
			copies[copy_count] = vk.BufferCopy{
				srcOffset = vk.DeviceSize(staged_used),
				dstOffset = vk.DeviceSize(t.slab_off + pos),
				size      = vk.DeviceSize(chunk),
			}
			copy_count += 1
			staged_used = align_up(staged_used + chunk, 256)
			if staged_used > STAGING_RING_BYTES do staged_used = STAGING_RING_BYTES
			pos += chunk
		}
		m.uploaded_bytes += t.bytes
	}
	if cur_copy_slab >= 0 && copy_count > 0 {
		if err := flush_copies(ctx, m.slabs[cur_copy_slab].buf.handle, copies[:copy_count]); err != .None do return err
	}

	// Bind standard decoder tensors (supports optional QK-norm for Qwen3 and tied output.weight).
	ok: bool
	if m.tok_embd, ok = resolve_tensor(m, "token_embd.weight"); !ok do return .Missing_Tensor
	if m.output_norm, ok = resolve_tensor(m, "output_norm.weight"); !ok do return .Missing_Tensor
	if m.output_weight, ok = resolve_tensor(m, "output.weight"); ok {
		m.has_output_weight = true
	} else {
		m.output_weight = m.tok_embd
		m.has_output_weight = false
	}

	m.layers = make([]Layer_Weights, int(m.config.n_layers))
	for li in 0 ..< int(m.config.n_layers) {
		lw := &m.layers[li]
		if lw.attn_norm, ok   = resolve_tensor(m, fmt.tprintf("blk.%d.attn_norm.weight", li)); !ok do return .Missing_Tensor
		if lw.attn_q, ok      = resolve_tensor(m, fmt.tprintf("blk.%d.attn_q.weight", li)); !ok do return .Missing_Tensor
		if lw.attn_k, ok      = resolve_tensor(m, fmt.tprintf("blk.%d.attn_k.weight", li)); !ok do return .Missing_Tensor
		if lw.attn_v, ok      = resolve_tensor(m, fmt.tprintf("blk.%d.attn_v.weight", li)); !ok do return .Missing_Tensor
		if lw.attn_output, ok = resolve_tensor(m, fmt.tprintf("blk.%d.attn_output.weight", li)); !ok do return .Missing_Tensor
		if lw.ffn_norm, ok    = resolve_tensor(m, fmt.tprintf("blk.%d.ffn_norm.weight", li)); !ok do return .Missing_Tensor
		if lw.ffn_gate, ok    = resolve_tensor(m, fmt.tprintf("blk.%d.ffn_gate.weight", li)); !ok do return .Missing_Tensor
		if lw.ffn_up, ok      = resolve_tensor(m, fmt.tprintf("blk.%d.ffn_up.weight", li)); !ok do return .Missing_Tensor
		if lw.ffn_down, ok    = resolve_tensor(m, fmt.tprintf("blk.%d.ffn_down.weight", li)); !ok do return .Missing_Tensor

		qn, qok := resolve_tensor(m, fmt.tprintf("blk.%d.attn_q_norm.weight", li))
		kn, kok := resolve_tensor(m, fmt.tprintf("blk.%d.attn_k_norm.weight", li))
		if qok && kok {
			lw.attn_q_norm = qn
			lw.attn_k_norm = kn
			lw.has_qk_norm = true
		}
	}

	m.uploaded = true
	return .None
}
