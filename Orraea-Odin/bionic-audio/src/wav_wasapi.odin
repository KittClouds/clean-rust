package bionic_audio

import "core:math"
import "core:mem"
import "core:os"
import win "core:sys/windows"

// Deterministic 24 kHz mono s16le WAV writer + optional native Windows WASAPI sink.
// WASAPI playback is strictly gated behind CLI --play and never runs during tests.

wav_write_s16_mono :: proc(path: string, samples_i16: []i16, sample_rate: u32 = SAMPLE_RATE) -> Audio_Error {
	data_bytes := u32(len(samples_i16) * 2)
	hdr: [44]u8
	copy(hdr[0:4], "RIFF")
	store_u32_le(hdr[:], 4, 36 + data_bytes)
	copy(hdr[8:12], "WAVE")
	copy(hdr[12:16], "fmt ")
	store_u32_le(hdr[:], 16, 16)              // PCM fmt chunk size
	store_u16_le(hdr[:], 20, 1)               // PCM uncompressed
	store_u16_le(hdr[:], 22, 1)               // mono
	store_u32_le(hdr[:], 24, sample_rate)
	store_u32_le(hdr[:], 28, sample_rate * 2) // byte rate
	store_u16_le(hdr[:], 32, 2)               // block align
	store_u16_le(hdr[:], 34, 16)              // bits per sample
	copy(hdr[36:40], "data")
	store_u32_le(hdr[:], 40, data_bytes)

	f, ferr := os.open(path, {.Write, .Create, .Trunc})
	if ferr != nil do return .Io_Write
	defer os.close(f)
	if n, err := os.write(f, hdr[:]); err != nil || n != 44 do return .Io_Write
	if data_bytes > 0 {
		raw := mem.slice_to_bytes(samples_i16)
		if n, err := os.write(f, raw); err != nil || n != len(raw) do return .Io_Write
	}
	return .None
}

// Optional native Windows WASAPI shared-mode playback (only invoked with --play).
// Minimal COM vtable calls for IMMDeviceEnumerator -> IMMDevice -> IAudioClient -> IAudioRenderClient.
@(private = "file")
GUID :: struct {
	Data1: u32,
	Data2: u16,
	Data3: u16,
	Data4: [8]u8,
}

@(private = "file")
CLSID_MMDeviceEnumerator := GUID{0xBCDE0395, 0xE52F, 0x467C, {0x8E, 0x3D, 0xC4, 0x57, 0x92, 0x91, 0x69, 0x2E}}
@(private = "file")
IID_IMMDeviceEnumerator  := GUID{0xA95664D2, 0x9614, 0x4F35, {0xA7, 0x46, 0xDE, 0x8D, 0xB6, 0x36, 0x17, 0xE6}}
@(private = "file")
IID_IAudioClient         := GUID{0x1CB9AD4C, 0xDBFA, 0x4C32, {0xB1, 0x78, 0xC2, 0xF5, 0x68, 0xA7, 0x03, 0xB2}}
@(private = "file")
IID_IAudioRenderClient   := GUID{0xF294ACFC, 0x3146, 0x4483, {0xA7, 0xBF, 0xAD, 0xDC, 0xA7, 0xC2, 0x60, 0xE2}}

@(private = "file")
WAVEFORMATEX :: struct #packed {
	wFormatTag:      u16,
	nChannels:       u16,
	nSamplesPerSec:  u32,
	nAvgBytesPerSec: u32,
	nBlockAlign:     u16,
	wBitsPerSample:  u16,
	cbSize:          u16,
}

@(private = "file")
Com_Obj :: struct {
	vtbl: [^]rawptr,
}

foreign import ole32 "system:Ole32.lib"
@(default_calling_convention = "system")
foreign ole32 {
	CoInitializeEx    :: proc(pvReserved: rawptr, dwCoInit: u32) -> i32 ---
	CoUninitialize    :: proc() ---
	CoCreateInstance  :: proc(rclsid: ^GUID, pUnkOuter: rawptr, dwClsContext: u32, riid: ^GUID, ppv: ^rawptr) -> i32 ---
	CoTaskMemFree     :: proc(pv: rawptr) ---
}

@(private = "file")
com_release :: proc(p: ^Com_Obj) {
	if p == nil do return
	fn := cast(proc "system" (self: ^Com_Obj) -> u32)p.vtbl[2]
	_ = fn(p)
}

wasapi_play_pcm_s16_mono :: proc(samples_i16: []i16, src_rate: u32 = SAMPLE_RATE) -> Audio_Error {
	if len(samples_i16) == 0 do return .None
	_ = CoInitializeEx(nil, 0x0) // COINIT_MULTITHREADED
	defer CoUninitialize()

	enum_raw: rawptr
	if CoCreateInstance(&CLSID_MMDeviceEnumerator, nil, 23, &IID_IMMDeviceEnumerator, &enum_raw) < 0 || enum_raw == nil {
		return .Wasapi_Error
	}
	dev_enum := (^Com_Obj)(enum_raw)
	defer com_release(dev_enum)

	// IMMDeviceEnumerator::GetDefaultAudioEndpoint (vtbl[4]): eRender=0, eConsole=0
	get_def := cast(proc "system" (self: ^Com_Obj, dataFlow: i32, role: i32, ppDev: ^rawptr) -> i32)dev_enum.vtbl[4]
	dev_raw: rawptr
	if get_def(dev_enum, 0, 0, &dev_raw) < 0 || dev_raw == nil do return .Wasapi_Error
	dev := (^Com_Obj)(dev_raw)
	defer com_release(dev)

	// IMMDevice::Activate (vtbl[3])
	activate := cast(proc "system" (self: ^Com_Obj, iid: ^GUID, clsCtx: u32, params: rawptr, ppIface: ^rawptr) -> i32)dev.vtbl[3]
	ac_raw: rawptr
	if activate(dev, &IID_IAudioClient, 23, nil, &ac_raw) < 0 || ac_raw == nil do return .Wasapi_Error
	ac := (^Com_Obj)(ac_raw)
	defer com_release(ac)

	// IAudioClient::GetMixFormat (vtbl[8])
	get_mix := cast(proc "system" (self: ^Com_Obj, ppFmt: ^^WAVEFORMATEX) -> i32)ac.vtbl[8]
	mix: ^WAVEFORMATEX
	if get_mix(ac, &mix) < 0 || mix == nil do return .Wasapi_Error
	defer CoTaskMemFree(mix)

	// IAudioClient::Initialize (vtbl[3]) - shared mode, 200ms buffer
	init_ac := cast(proc "system" (self: ^Com_Obj, shareMode: i32, streamFlags: u32, hnsDur: i64, hnsPer: i64, pFmt: ^WAVEFORMATEX, guid: rawptr) -> i32)ac.vtbl[3]
	if init_ac(ac, 0, 0, 2_000_000, 0, mix, nil) < 0 do return .Wasapi_Error

	get_buf_sz := cast(proc "system" (self: ^Com_Obj, pFrames: ^u32) -> i32)ac.vtbl[4]
	buf_frames: u32
	if get_buf_sz(ac, &buf_frames) < 0 do return .Wasapi_Error

	get_svc := cast(proc "system" (self: ^Com_Obj, riid: ^GUID, ppv: ^rawptr) -> i32)ac.vtbl[14]
	rc_raw: rawptr
	if get_svc(ac, &IID_IAudioRenderClient, &rc_raw) < 0 || rc_raw == nil do return .Wasapi_Error
	rc := (^Com_Obj)(rc_raw)
	defer com_release(rc)

	get_pad := cast(proc "system" (self: ^Com_Obj, pPad: ^u32) -> i32)ac.vtbl[6]
	start_ac := cast(proc "system" (self: ^Com_Obj) -> i32)ac.vtbl[10]
	stop_ac := cast(proc "system" (self: ^Com_Obj) -> i32)ac.vtbl[11]
	get_buf := cast(proc "system" (self: ^Com_Obj, nFrames: u32, ppData: ^[^]u8) -> i32)rc.vtbl[3]
	rel_buf := cast(proc "system" (self: ^Com_Obj, nFrames: u32, flags: u32) -> i32)rc.vtbl[4]

	if start_ac(ac) < 0 do return .Wasapi_Error
	defer _ = stop_ac(ac)

	dst_rate := mix.nSamplesPerSec
	dst_ch := int(mix.nChannels)
	is_f32 := (mix.wFormatTag == 3) || (mix.wFormatTag == 0xFFFE && mix.wBitsPerSample == 32)
	total_dst := int(f64(len(samples_i16)) * f64(dst_rate) / f64(src_rate))
	cursor := 0
	for cursor < total_dst {
		pad: u32
		if get_pad(ac, &pad) < 0 do return .Wasapi_Error
		avail := int(buf_frames - pad)
		if avail <= 0 {
			win.Sleep(5)
			continue
		}
		write_n := min(avail, total_dst - cursor)
		dst_ptr: [^]u8
		if get_buf(rc, u32(write_n), &dst_ptr) < 0 do return .Wasapi_Error
		for i in 0 ..< write_n {
			pos := f64(cursor + i) * f64(src_rate) / f64(dst_rate)
			idx0 := min(int(pos), len(samples_i16) - 1)
			idx1 := min(idx0 + 1, len(samples_i16) - 1)
			frac := f32(pos - math.floor(pos))
			s0 := f32(samples_i16[idx0]) / 32767.0
			s1 := f32(samples_i16[idx1]) / 32767.0
			val := s0 + (s1 - s0) * frac
			if is_f32 {
				fp := cast([^]f32)dst_ptr
				for c in 0 ..< dst_ch do fp[i * dst_ch + c] = val
			} else {
				ip := cast([^]i16)dst_ptr
				qv := i16(clamp(math.round(val * 32767.0), -32768.0, 32767.0))
				for c in 0 ..< dst_ch do ip[i * dst_ch + c] = qv
			}
		}
		_ = rel_buf(rc, u32(write_n), 0)
		cursor += write_n
	}
	win.Sleep(220)
	return .None
}
