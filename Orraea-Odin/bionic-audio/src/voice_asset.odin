package bionic_audio

import "core:math"
import "core:strings"
import "core:unicode/utf8"

// Exact zero-mmap pure-Odin port of phoenix-tts-native/src/voice.rs (BRZV)
// plus QWNV voice asset reader.
//
// Memory layouts discovered & verified on local enrolled voices:
//   BRZV: 24 B header ("BRZV" | ver=1 | rate=24000 | books=16 | frames | text_len)
//         + UTF-8 transcript[text_len]
//         + i32 codes[frames * 16] laid out [frame][book]
//   QWNV: 28 B header ("QWNV" | ver=1 | rate=24000 | books=16 | frames | text_len | speaker_dim)
//         + UTF-8 transcript[text_len]
//         + f32 speaker[speaker_dim] (all finite)
//         + i32 codes[16 * frames] laid out [book][frame]

Voice_Asset :: struct {
	engine:          Voice_Engine,
	raw:             []u8, // owned
	frames:          int,
	books:           int,
	rate:            int,
	speaker_dim:     int,
	transcript_off:  int,
	transcript_end:  int,
	speaker_off:     int,
	codes_off:       int,
	hash:            [32]u8,
	transcript_hash: [32]u8,
}

voice_asset_destroy :: proc(a: ^Voice_Asset) {
	if len(a.raw) > 0 do delete(a.raw)
	a^ = {}
}

voice_transcript :: proc "contextless" (a: ^Voice_Asset) -> string {
	return string(a.raw[a.transcript_off:a.transcript_end])
}

voice_speaker_f32 :: proc(a: ^Voice_Asset) -> []f32 {
	if a.speaker_dim == 0 do return nil
	return (cast([^]f32)&a.raw[a.speaker_off])[:a.speaker_dim]
}

// Validate & parse raw BRZV or QWNV bytes without copying payload on failure.
voice_validate_bytes :: proc(bytes: []u8) -> (engine: Voice_Engine, frames, books, rate, spk_dim, text_off, text_end, spk_off, codes_off: int, ok: bool) {
	if len(bytes) < 24 || len(bytes) > MAX_VOICE_BYTES do return
	magic := string(bytes[:4])
	if magic == "BRZV" {
		ver      := load_u32_le(bytes, 4)
		r_u      := load_u32_le(bytes, 8)
		b_u      := load_u32_le(bytes, 12)
		f_u      := load_u32_le(bytes, 16)
		text_len := load_u32_le(bytes, 20)
		if ver != 1 || r_u != SAMPLE_RATE || b_u != NUM_CODEBOOKS ||
		   f_u < 1 || f_u > MAX_VOICE_FRAMES || text_len < 1 || text_len > MAX_VOICE_TEXT {
			return
		}
		t_off := 24
		t_end := t_off + int(text_len)
		c_bytes := int(f_u) * int(b_u) * 4
		if len(bytes) != t_end + c_bytes do return
		tr := bytes[t_off:t_end]
		if !utf8.valid_string(string(tr)) do return
		s := string(tr)
		if len(strings.trim_space(s)) == 0 || strings.index_byte(s, 0) >= 0 do return
		for off := t_end; off < len(bytes); off += 4 {
			if load_u32_le(bytes, off) >= CODEBOOK_SIZE do return
		}
		return .Breeze_BRZV, int(f_u), int(b_u), int(r_u), 0, t_off, t_end, 0, t_end, true
	}
	if magic == "QWNV" {
		if len(bytes) < 28 do return
		ver      := load_u32_le(bytes, 4)
		r_u      := load_u32_le(bytes, 8)
		b_u      := load_u32_le(bytes, 12)
		f_u      := load_u32_le(bytes, 16)
		text_len := load_u32_le(bytes, 20)
		s_dim    := load_u32_le(bytes, 24)
		if ver != 1 || r_u != SAMPLE_RATE || b_u != NUM_CODEBOOKS ||
		   f_u < 1 || f_u > MAX_VOICE_FRAMES || text_len < 1 || text_len > MAX_VOICE_TEXT ||
		   s_dim < 1 || s_dim > MAX_SPEAKER_DIM {
			return
		}
		t_off := 28
		t_end := t_off + int(text_len)
		s_bytes := int(s_dim) * 4
		c_off := t_end + s_bytes
		c_bytes := int(f_u) * int(b_u) * 4
		if len(bytes) != c_off + c_bytes do return
		tr := bytes[t_off:t_end]
		if !utf8.valid_string(string(tr)) do return
		s := string(tr)
		if len(strings.trim_space(s)) == 0 || strings.index_byte(s, 0) >= 0 do return
		for off := t_end; off < c_off; off += 4 {
			fv := transmute(f32)load_u32_le(bytes, off)
			if math.is_nan(fv) || math.is_inf(fv) do return
		}
		for off := c_off; off < len(bytes); off += 4 {
			if load_u32_le(bytes, off) >= CODEBOOK_SIZE do return
		}
		return .Qwen_QWNV, int(f_u), int(b_u), int(r_u), int(s_dim), t_off, t_end, t_end, c_off, true
	}
	return
}

voice_parse_bytes :: proc(data: []u8, expected_hash: [32]u8 = {}, check_hash := false) -> (a: Voice_Asset, err: Audio_Error) {
	eng, frames, books, rate, spk_dim, t_off, t_end, s_off, c_off, ok := voice_validate_bytes(data)
	if !ok do return {}, .Bad_Voice
	h := blake3_sum_256(data)
	if check_hash && h != expected_hash do return {}, .Voice_Hash_Mismatch
	th := blake3_sum_256(data[t_off:t_end])
	buf := make([]u8, len(data))
	copy(buf, data)
	return Voice_Asset{
		engine          = eng,
		raw             = buf,
		frames          = frames,
		books           = books,
		rate            = rate,
		speaker_dim     = spk_dim,
		transcript_off  = t_off,
		transcript_end  = t_end,
		speaker_off     = s_off,
		codes_off       = c_off,
		hash            = h,
		transcript_hash = th,
	}, .None
}

// Zero-mmap positional OVERLAPPED ReadFile loader for BRZV/QWNV files.
voice_open_file :: proc(path: string, expected_hash: [32]u8 = {}, check_hash := false) -> (a: Voice_Asset, err: Audio_Error) {
	r, oerr := file_reader_open(path, 64 * 1024)
	if oerr != .None do return {}, oerr
	defer file_reader_close(&r)
	if r.size < 24 || r.size > MAX_VOICE_BYTES do return {}, .Bad_Voice
	buf := make([]u8, int(r.size))
	defer if err != .None do delete(buf)
	if rerr := file_read_at_raw(r.handle, r.event, 0, raw_data(buf), r.size); rerr != .None {
		return {}, rerr
	}
	eng, frames, books, rate, spk_dim, t_off, t_end, s_off, c_off, ok := voice_validate_bytes(buf)
	if !ok do return {}, .Bad_Voice
	h := blake3_sum_256(buf)
	if check_hash && h != expected_hash do return {}, .Voice_Hash_Mismatch
	th := blake3_sum_256(buf[t_off:t_end])
	return Voice_Asset{
		engine          = eng,
		raw             = buf,
		frames          = frames,
		books           = books,
		rate            = rate,
		speaker_dim     = spk_dim,
		transcript_off  = t_off,
		transcript_end  = t_end,
		speaker_off     = s_off,
		codes_off       = c_off,
		hash            = h,
		transcript_hash = th,
	}, .None
}

// Transposes BRZV ([frame][book]) or QWNV ([book][frame]) into canonical [frame][16] i32.
voice_to_canonical_frame_major :: proc(a: ^Voice_Asset, out_codes: []i32, max_frames := 0) -> int {
	n := a.frames
	if max_frames > 0 && max_frames < n do n = max_frames
	if len(out_codes) < n * a.books do return 0
	switch a.engine {
	case .Breeze_BRZV:
		for f in 0 ..< n {
			for b in 0 ..< a.books {
				off := a.codes_off + (f * a.books + b) * 4
				out_codes[f * a.books + b] = i32(load_u32_le(a.raw, off))
			}
		}
	case .Qwen_QWNV:
		for f in 0 ..< n {
			for b in 0 ..< a.books {
				off := a.codes_off + (b * a.frames + f) * 4
				out_codes[f * a.books + b] = i32(load_u32_le(a.raw, off))
			}
		}
	}
	return n
}
