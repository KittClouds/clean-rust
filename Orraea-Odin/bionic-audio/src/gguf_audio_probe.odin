package bionic_audio

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strings"
import win "core:sys/windows"

// Zero-mmap streaming GGUF v2/v3 reader using Windows OVERLAPPED ReadFile
// plus deterministic local audio schema audit (Qwen 12Hz vs Talker vs Breeze 2).

Gguf_Val_Type :: enum u32 {
	U8     = 0,
	I8     = 1,
	U16    = 2,
	I16    = 3,
	U32    = 4,
	I32    = 5,
	F32    = 6,
	Bool   = 7,
	String = 8,
	Array  = 9,
	U64    = 10,
	I64    = 11,
	F64    = 12,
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

file_reader_open :: proc(path: string, buf_size := 256 * 1024) -> (r: File_Reader, err: Audio_Error) {
	wide := make([]u16, 4096, context.temp_allocator)
	wp := win.utf8_to_wstring_buf(wide, path)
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

file_read_at_raw :: proc(h: win.HANDLE, ev: win.HANDLE, offset: u64, dst: [^]u8, count: u64) -> Audio_Error {
	done := u64(0)
	for done < count {
		want := win.DWORD(min(count - done, u64(64 * 1024 * 1024)))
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
rd_u8 :: proc(r: ^File_Reader) -> (u8, bool) { b: [1]u8; return b[0], rd_bytes(r, b[:]) }
@(private = "file")
rd_u16 :: proc(r: ^File_Reader) -> (u16, bool) { b: [2]u8; ok := rd_bytes(r, b[:]); return load_u16_le(b[:], 0), ok }
@(private = "file")
rd_u32 :: proc(r: ^File_Reader) -> (u32, bool) { b: [4]u8; ok := rd_bytes(r, b[:]); return load_u32_le(b[:], 0), ok }
@(private = "file")
rd_i32 :: proc(r: ^File_Reader) -> (i32, bool) { u, ok := rd_u32(r); return i32(u), ok }
@(private = "file")
rd_f32 :: proc(r: ^File_Reader) -> (f32, bool) { u, ok := rd_u32(r); return transmute(f32)u, ok }
@(private = "file")
rd_u64 :: proc(r: ^File_Reader) -> (u64, bool) {
	b: [8]u8
	if !rd_bytes(r, b[:]) do return 0, false
	return u64(load_u32_le(b[:], 0)) | (u64(load_u32_le(b[:], 4)) << 32), true
}
@(private = "file")
rd_f64 :: proc(r: ^File_Reader) -> (f64, bool) { u, ok := rd_u64(r); return transmute(f64)u, ok }

@(private = "file")
rd_string :: proc(r: ^File_Reader) -> (string, bool) {
	n, ok := rd_u64(r)
	if !ok || n > 64 * 1024 * 1024 do return "", false
	if n == 0 do return "", true
	buf := make([]u8, int(n))
	if !rd_bytes(r, buf) {
		delete(buf)
		return "", false
	}
	return string(buf), true
}

@(private = "file")
scalar_sz :: proc "contextless" (vt: Gguf_Val_Type) -> u64 {
	#partial switch vt {
	case .U8, .I8, .Bool:   return 1
	case .U16, .I16:        return 2
	case .U32, .I32, .F32:  return 4
	case .U64, .I64, .F64:  return 8
	}
	return 0
}

@(private = "file")
rd_skip_val :: proc(r: ^File_Reader, vt: Gguf_Val_Type) -> bool {
	if sz := scalar_sz(vt); sz > 0 do return rd_skip(r, sz)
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
		if sz := scalar_sz(et); sz > 0 do return rd_skip(r, sz * cnt)
		for _ in 0 ..< cnt {
			if !rd_skip_val(r, et) do return false
		}
		return true
	}
	return false
}

Gguf_KV_Entry :: struct {
	key:   string, // owned
	value: string, // JSON-encoded scalar/string/summary value (owned)
}

Gguf_Tensor_Desc :: struct {
	name:    string, // owned
	n_dims:  u32,
	dims:    [4]u64,
	qtype:   Ggml_Type,
	offset:  u64,
	n_bytes: u64,
	// Filled once uploaded to VRAM:
	gpu_addr: u64,
}

Gguf_Info :: struct {
	path:        string, // owned
	file_bytes:  u64,
	version:     u32,
	alignment:   u64,
	data_offset: u64,
	kvs:         [dynamic]Gguf_KV_Entry,
	tensors:     [dynamic]Gguf_Tensor_Desc,
	tensor_map:  map[string]int,
}

gguf_info_destroy :: proc(g: ^Gguf_Info) {
	delete(g.path)
	for kv in g.kvs {
		delete(kv.key)
		delete(kv.value)
	}
	delete(g.kvs)
	for t in g.tensors do delete(t.name)
	delete(g.tensors)
	delete(g.tensor_map)
	g^ = {}
}

gguf_info_kv_str :: proc(g: ^Gguf_Info, key: string) -> (string, bool) {
	for kv in g.kvs {
		if kv.key == key do return kv.value, true
	}
	return "", false
}

@(private = "file")
read_kv_as_json :: proc(r: ^File_Reader, vt: Gguf_Val_Type) -> (string, bool) {
	#partial switch vt {
	case .U8:   v, ok := rd_u8(r);  return fmt.aprintf("%d", v), ok
	case .I8:   v, ok := rd_u8(r);  return fmt.aprintf("%d", i8(v)), ok
	case .U16:  v, ok := rd_u16(r); return fmt.aprintf("%d", v), ok
	case .I16:  v, ok := rd_u16(r); return fmt.aprintf("%d", i16(v)), ok
	case .U32:  v, ok := rd_u32(r); return fmt.aprintf("%d", v), ok
	case .I32:  v, ok := rd_i32(r); return fmt.aprintf("%d", v), ok
	case .U64:  v, ok := rd_u64(r); return fmt.aprintf("%d", v), ok
	case .I64:  v, ok := rd_u64(r); return fmt.aprintf("%d", i64(v)), ok
	case .F32:  v, ok := rd_f32(r); return fmt.aprintf("%.8g", v), ok
	case .F64:  v, ok := rd_f64(r); return fmt.aprintf("%.8g", v), ok
	case .Bool: v, ok := rd_u8(r);  return strings.clone(v != 0 ? "true" : "false"), ok
	case .String:
		s, ok := rd_string(r)
		if !ok do return "", false
		defer delete(s)
		if len(s) > 256 do return fmt.aprintf("\"<str len=%d>\"", len(s)), true
		return fmt.aprintf("%q", s), true
	case .Array:
		et_u, ok1 := rd_u32(r)
		cnt, ok2 := rd_u64(r)
		if !ok1 || !ok2 do return "", false
		et := Gguf_Val_Type(et_u)
		if cnt > 16 {
			if sz := scalar_sz(et); sz > 0 {
				if !rd_skip(r, sz * cnt) do return "", false
			} else {
				for _ in 0 ..< cnt {
					if !rd_skip_val(r, et) do return "", false
				}
			}
			return fmt.aprintf("\"<array type=%d len=%d>\"", et_u, cnt), true
		}
		sb := strings.builder_make(context.temp_allocator)
		strings.write_byte(&sb, '[')
		for i in 0 ..< cnt {
			if i > 0 do strings.write_string(&sb, ", ")
			elem, eok := read_kv_as_json(r, et)
			if !eok do return "", false
			strings.write_string(&sb, elem)
			delete(elem)
		}
		strings.write_byte(&sb, ']')
		return strings.clone(strings.to_string(sb)), true
	}
	return "", false
}

// Parse GGUF v2/v3 header + metadata KVs + full tensor descriptors via zero-mmap OVERLAPPED ReadFile.
gguf_probe_file :: proc(path: string) -> (info: Gguf_Info, err: Audio_Error) {
	r, oerr := file_reader_open(path)
	if oerr != .None do return {}, oerr
	defer file_reader_close(&r)

	magic: [4]u8
	if !rd_bytes(&r, magic[:]) || string(magic[:]) != "GGUF" do return {}, .Bad_Gguf
	ver, ok_v := rd_u32(&r)
	if !ok_v || (ver != 2 && ver != 3) do return {}, .Bad_Gguf
	n_tensors, ok_t := rd_u64(&r)
	n_kv, ok_k := rd_u64(&r)
	if !ok_t || !ok_k || n_tensors > 100_000 || n_kv > 10_000 do return {}, .Bad_Gguf

	info.path = strings.clone(path)
	info.file_bytes = r.size
	info.version = ver
	info.alignment = 32
	defer if err != .None do gguf_info_destroy(&info)

	for _ in 0 ..< n_kv {
		k, kok := rd_string(&r)
		if !kok do return {}, .Bad_Gguf
		vt_u, vok := rd_u32(&r)
		if !vok { delete(k); return {}, .Bad_Gguf }
		val, val_ok := read_kv_as_json(&r, Gguf_Val_Type(vt_u))
		if !val_ok { delete(k); return {}, .Bad_Gguf }
		if k == "general.alignment" {
			// Parse alignment integer if present
			av: u64 = 0
			for ch in val {
				if ch >= '0' && ch <= '9' do av = av * 10 + u64(ch - '0')
				else do break
			}
			if av > 0 && (av & (av - 1)) == 0 do info.alignment = av
		}
		append(&info.kvs, Gguf_KV_Entry{key = k, value = val})
	}

	reserve(&info.tensors, int(n_tensors))
	for i in 0 ..< n_tensors {
		name, nok := rd_string(&r)
		if !nok do return {}, .Bad_Gguf
		nd, dok := rd_u32(&r)
		if !dok || nd == 0 || nd > 4 { delete(name); return {}, .Bad_Gguf }
		dims: [4]u64 = {1, 1, 1, 1}
		n_elems: u64 = 1
		for d in 0 ..< nd {
			dv, dvok := rd_u64(&r)
			if !dvok { delete(name); return {}, .Bad_Gguf }
			dims[d] = dv
			n_elems *= dv
		}
		tt_u, tok := rd_u32(&r)
		off, ook := rd_u64(&r)
		if !tok || !ook { delete(name); return {}, .Bad_Gguf }
		qt := Ggml_Type(tt_u)
		nb, _ := ggml_tensor_bytes(qt, n_elems)
		info.tensor_map[name] = int(i)
		append(&info.tensors, Gguf_Tensor_Desc{
			name    = name,
			n_dims  = nd,
			dims    = dims,
			qtype   = qt,
			offset  = off,
			n_bytes = nb,
		})
	}

	hdr_end := r.pos - u64(r.b_len - r.b_pos)
	info.data_offset = align_up(hdr_end, info.alignment)
	return info, .None
}

@(private = "file")
write_gguf_summary_json :: proc(sb: ^strings.Builder, g: ^Gguf_Info, prefix_filter: string, include_full_map: bool) {
	strings.write_string(sb, "{\n")
	fmt.sbprintf(sb, "    \"path\": %q,\n", g.path)
	fmt.sbprintf(sb, "    \"file_bytes\": %d,\n", g.file_bytes)
	fmt.sbprintf(sb, "    \"gguf_version\": %d,\n", g.version)
	fmt.sbprintf(sb, "    \"alignment\": %d,\n", g.alignment)
	fmt.sbprintf(sb, "    \"data_offset\": %d,\n", g.data_offset)
	fmt.sbprintf(sb, "    \"tensor_count\": %d,\n", len(g.tensors))
	fmt.sbprintf(sb, "    \"kv_count\": %d,\n", len(g.kvs))

	// Dtype counts (sorted)
	dtype_counts := make(map[string]int, 16, context.temp_allocator)
	for &t in g.tensors {
		dn := ggml_type_name(t.qtype)
		dtype_counts[dn] = dtype_counts[dn] + 1
	}
	dkeys := make([dynamic]string, 0, len(dtype_counts), context.temp_allocator)
	for k in dtype_counts do append(&dkeys, k)
	slice.sort(dkeys[:])
	strings.write_string(sb, "    \"dtypes\": {")
	for k, i in dkeys {
		if i > 0 do strings.write_string(sb, ", ")
		fmt.sbprintf(sb, "%q: %d", k, dtype_counts[k])
	}
	strings.write_string(sb, "},\n")

	// Prefix counts (sorted)
	pref_counts := make(map[string]int, 32, context.temp_allocator)
	for &t in g.tensors {
		dot1 := strings.index_byte(t.name, '.')
		p := t.name
		if dot1 >= 0 {
			rest := t.name[dot1 + 1:]
			dot2 := strings.index_byte(rest, '.')
			if dot2 >= 0 do p = t.name[:dot1 + 1 + dot2]
		}
		pref_counts[p] = pref_counts[p] + 1
	}
	pkeys := make([dynamic]string, 0, len(pref_counts), context.temp_allocator)
	for k in pref_counts do append(&pkeys, k)
	slice.sort(pkeys[:])
	strings.write_string(sb, "    \"tensor_prefixes\": {")
	for k, i in pkeys {
		if i > 0 do strings.write_string(sb, ", ")
		fmt.sbprintf(sb, "%q: %d", k, pref_counts[k])
	}
	strings.write_string(sb, "},\n")

	// Metadata KVs (sorted by key for determinism)
	k_sorted := make([]string, len(g.kvs), context.temp_allocator)
	kv_lookup := make(map[string]string, len(g.kvs), context.temp_allocator)
	for kv, i in g.kvs {
		k_sorted[i] = kv.key
		kv_lookup[kv.key] = kv.value
	}
	slice.sort(k_sorted)
	strings.write_string(sb, "    \"metadata_kv\": {\n")
	for k, i in k_sorted {
		comma := i + 1 < len(k_sorted) ? "," : ""
		fmt.sbprintf(sb, "      %q: %s%s\n", k, kv_lookup[k], comma)
	}
	strings.write_string(sb, "    }")

	if include_full_map {
		strings.write_string(sb, ",\n    \"filtered_tensors\": [\n")
		t_idxs := make([dynamic]string, 0, len(g.tensors), context.temp_allocator)
		for &t in g.tensors {
			if len(prefix_filter) == 0 || strings.has_prefix(t.name, prefix_filter) {
				append(&t_idxs, t.name)
			}
		}
		slice.sort(t_idxs[:])
		for nm, i in t_idxs {
			t := &g.tensors[g.tensor_map[nm]]
			comma := i + 1 < len(t_idxs) ? "," : ""
			fmt.sbprintf(sb, "      {{\"name\": %q, \"dims\": [", t.name)
			for d in 0 ..< t.n_dims {
				if d > 0 do strings.write_string(sb, ", ")
				fmt.sbprintf(sb, "%d", t.dims[d])
			}
			fmt.sbprintf(sb, "], \"type\": %q, \"offset\": %d, \"bytes\": %d}%s\n",
				ggml_type_name(t.qtype), t.offset, t.n_bytes, comma)
		}
		strings.write_string(sb, "    ]\n")
	} else {
		strings.write_string(sb, "\n")
	}
	strings.write_string(sb, "  }")
}

@(private = "file")
count_prefix :: proc(g: ^Gguf_Info, prefixes: []string) -> int {
	cnt := 0
	for &t in g.tensors {
		for p in prefixes {
			if strings.has_prefix(t.name, p) {
				cnt += 1
				break
			}
		}
	}
	return cnt
}

// Deterministic audit of all three local audio GGUFs -> GGUF-AUDIO-SCHEMA-AUDIT-A001.json.
audit_local_audio_ggufs :: proc(qwen_tok_path, qwen_talker_path, breeze_path, out_json_path: string) -> Audio_Error {
	qt, e1 := gguf_probe_file(qwen_tok_path)
	if e1 != .None do return e1
	defer gguf_info_destroy(&qt)

	qtk, e2 := gguf_probe_file(qwen_talker_path)
	if e2 != .None do return e2
	defer gguf_info_destroy(&qtk)

	br, e3 := gguf_probe_file(breeze_path)
	if e3 != .None do return e3
	defer gguf_info_destroy(&br)

	q_vq  := count_prefix(&qt, {"tok_dec.vq_first.", "tok_dec.vq_rest.", "tok_dec.pre_conv."})
	q_tfm := count_prefix(&qt, {"tok_dec.pre_tfm."})
	q_up  := count_prefix(&qt, {"tok_dec.upsample."})
	q_dec := count_prefix(&qt, {"tok_dec.dec."})

	b_vq  := count_prefix(&br, {"codec.dq.", "codec.dpre."})
	b_tfm := count_prefix(&br, {"codec.dtf."})
	b_up  := count_prefix(&br, {"codec.dup."})
	b_dec := count_prefix(&br, {"codec.dhead.", "codec.dblk.", "codec.dfin."})

	q_total := q_vq + q_tfm + q_up + q_dec
	b_total := b_vq + b_tfm + b_up + b_dec

	// Verify exact hyperparam equality between Qwen 12Hz decoder & Breeze 2 bundled codec decoder
	check_pairs := [][2]string{
		{"qwen3-tts-tokenizer.output_sample_rate", "breeze.sample_rate"},
		{"qwen3-tts-tokenizer.decode_upsample_rate", "breeze.samples_per_frame"},
		{"qwen3-tts-tokenizer.decoder.hidden_size", "breeze.codec.dec.hidden_size"},
		{"qwen3-tts-tokenizer.decoder.num_hidden_layers", "breeze.codec.dec.block_count"},
		{"qwen3-tts-tokenizer.decoder.num_attention_heads", "breeze.codec.dec.head_count"},
		{"qwen3-tts-tokenizer.decoder.num_key_value_heads", "breeze.codec.dec.head_count_kv"},
		{"qwen3-tts-tokenizer.decoder.head_dim", "breeze.codec.dec.head_dim"},
		{"qwen3-tts-tokenizer.decoder.intermediate_size", "breeze.codec.dec.feed_forward_length"},
		{"qwen3-tts-tokenizer.decoder.rms_norm_eps", "breeze.codec.dec.rms_eps"},
		{"qwen3-tts-tokenizer.decoder.rope_theta", "breeze.codec.dec.rope_theta"},
		{"qwen3-tts-tokenizer.decoder.sliding_window", "breeze.codec.dec.sliding_window"},
		{"qwen3-tts-tokenizer.decoder.latent_dim", "breeze.codec.dec.latent_dim"},
		{"qwen3-tts-tokenizer.decoder.decoder_dim", "breeze.codec.dec.decoder_dim"},
		{"qwen3-tts-tokenizer.decoder.upsample_rates", "breeze.codec.dec.upsample_rates"},
		{"qwen3-tts-tokenizer.decoder.upsampling_ratios", "breeze.codec.dec.upsampling_ratios"},
	}
	hp_match := true
	for pair in check_pairs {
		vq, okq := gguf_info_kv_str(&qt, pair[0])
		vb, okb := gguf_info_kv_str(&br, pair[1])
		if !okq || !okb || vq != vb do hp_match = false
	}

	sb := strings.builder_make(context.temp_allocator)
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"schema\": \"bionic-audio.gguf-schema-audit.v1\",\n")
	strings.write_string(&sb, "  \"attempt\": \"bionic-audio-a001\",\n")
	strings.write_string(&sb, "  \"codec_alignment_qwen12hz_vs_breeze2\": {\n")
	fmt.sbprintf(&sb, "    \"architecture_identical\": %v,\n", hp_match && q_total == b_total)
	fmt.sbprintf(&sb, "    \"hyperparameters_exact_match\": %v,\n", hp_match)
	fmt.sbprintf(&sb, "    \"qwen_decoder_tensors\": %d,\n", q_total)
	fmt.sbprintf(&sb, "    \"breeze_decoder_tensors\": %d,\n", b_total)
	strings.write_string(&sb, "    \"submodule_counts\": {\n")
	fmt.sbprintf(&sb, "      \"rvq_and_pre_conv\": {{\"qwen\": %d, \"breeze\": %d}},\n", q_vq, b_vq)
	fmt.sbprintf(&sb, "      \"pre_transformer\": {{\"qwen\": %d, \"breeze\": %d}},\n", q_tfm, b_tfm)
	fmt.sbprintf(&sb, "      \"upsample_convnext\": {{\"qwen\": %d, \"breeze\": %d}},\n", q_up, b_up)
	fmt.sbprintf(&sb, "      \"dac_seanet\": {{\"qwen\": %d, \"breeze\": %d}}\n", q_dec, b_dec)
	strings.write_string(&sb, "    },\n")
	strings.write_string(&sb, "    \"packaging_differences\": [\n")
	strings.write_string(&sb, "      \"Qwen uses tok_dec.{vq_first,vq_rest,pre_conv,pre_tfm,upsample,dec}; Breeze uses codec.{dq,dpre,dtf,dup,dhead,dblk,dfin}.\",\n")
	strings.write_string(&sb, "      \"Qwen stores 1x1 out_proj as [1,256,512] F32; Breeze stores [256,512] Q8_0.\",\n")
	strings.write_string(&sb, "      \"Qwen stores ConvNeXt dwconv as [7,1,1024] F16; Breeze stores [1024,7] F32.\",\n")
	strings.write_string(&sb, "      \"Qwen stores conv/conv_t weights in F16 and pre_tfm/pwconv in Q8_0; Breeze stores conv/conv_t in F32 and pre_tfm/pwconv/vq_proj in Q8_0.\"\n")
	strings.write_string(&sb, "    ]\n")
	strings.write_string(&sb, "  },\n")

	strings.write_string(&sb, "  \"qwen_tokenizer_12hz\": ")
	write_gguf_summary_json(&sb, &qt, "tok_dec.", true)
	strings.write_string(&sb, ",\n  \"qwen_talker_0_6b_base\": ")
	write_gguf_summary_json(&sb, &qtk, "", false)
	strings.write_string(&sb, ",\n  \"breeze_tts_2\": ")
	write_gguf_summary_json(&sb, &br, "codec.d", true)
	strings.write_string(&sb, "\n}\n")

	f, ferr := os.open(out_json_path, {.Write, .Create, .Trunc})
	if ferr != nil do return .Io_Write
	defer os.close(f)
	data := transmute([]u8)strings.to_string(sb)
	n, werr := os.write(f, data)
	if werr != nil || n != len(data) do return .Io_Write
	return .None
}
