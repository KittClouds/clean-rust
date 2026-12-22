package main

// Streaming audio out: WASAPI shared mode on the default render endpoint, fed from the
// narration PCM buffer (24 kHz mono s16) as the Vulkan worker produces it. Linear resampling
// to the mix format; Stop resets the endpoint at once instead of waiting out the buffer.
// Minimal COM through vtable slots (IMMDeviceEnumerator → IMMDevice → IAudioClient →
// IAudioRenderClient).

import win "core:sys/windows"

@(private = "file")
CLSID_MMDeviceEnumerator := win.GUID{0xBCDE0395, 0xE52F, 0x467C, {0x8E, 0x3D, 0xC4, 0x57, 0x92, 0x91, 0x69, 0x2E}}
@(private = "file")
IID_IMMDeviceEnumerator := win.GUID{0xA95664D2, 0x9614, 0x4F35, {0xA7, 0x46, 0xDE, 0x8D, 0xB6, 0x36, 0x17, 0xE6}}
@(private = "file")
IID_IAudioClient := win.GUID{0x1CB9AD4C, 0xDBFA, 0x4C32, {0xB1, 0x78, 0xC2, 0xF5, 0x68, 0xA7, 0x03, 0xB2}}
@(private = "file")
IID_IAudioRenderClient := win.GUID{0xF294ACFC, 0x3146, 0x4483, {0xA7, 0xBF, 0xAD, 0xDC, 0xA7, 0xC2, 0x60, 0xE2}}

@(private = "file")
Wave_Format :: struct #packed {
	tag:         u16,
	channels:    u16,
	rate:        u32,
	avg_bytes:   u32,
	block_align: u16,
	bits:        u16,
	cb_size:     u16,
}

@(private = "file")
Com :: struct {vtbl: [^]rawptr}

@(private = "file")
com_rel :: proc(p: ^Com) {
	if p == nil do return
	f := cast(proc "system" (self: ^Com) -> u32)p.vtbl[2]
	_ = f(p)
}

Audio_Out :: struct {
	enumr, dev, client, render: ^Com,
	mix:        ^Wave_Format,
	rate:       u32,
	channels:   int,
	is_f32:     bool,
	buf_frames: u32,
	running:    bool,
	ok:         bool,
}

audio_out_open :: proc(o: ^Audio_Out) -> bool {
	raw: rawptr
	if win.CoCreateInstance(&CLSID_MMDeviceEnumerator, nil, win.CLSCTX_ALL, &IID_IMMDeviceEnumerator, &raw) < 0 || raw == nil do return false
	o.enumr = (^Com)(raw)
	get_def := cast(proc "system" (self: ^Com, flow: i32, role: i32, dev: ^rawptr) -> i32)o.enumr.vtbl[4]
	raw = nil
	if get_def(o.enumr, 0, 1, &raw) < 0 || raw == nil do return false // eRender, eMultimedia
	o.dev = (^Com)(raw)
	activate := cast(proc "system" (self: ^Com, iid: ^win.GUID, ctx: u32, params: rawptr, out: ^rawptr) -> i32)o.dev.vtbl[3]
	raw = nil
	if activate(o.dev, &IID_IAudioClient, u32(win.CLSCTX_ALL), nil, &raw) < 0 || raw == nil do return false
	o.client = (^Com)(raw)
	get_mix := cast(proc "system" (self: ^Com, f: ^^Wave_Format) -> i32)o.client.vtbl[8]
	if get_mix(o.client, &o.mix) < 0 || o.mix == nil do return false
	init := cast(proc "system" (self: ^Com, share: i32, flags: u32, dur, period: i64, f: ^Wave_Format, sess: rawptr) -> i32)o.client.vtbl[3]
	if init(o.client, 0, 0, 2_000_000, 0, o.mix, nil) < 0 do return false // shared, 200 ms
	get_size := cast(proc "system" (self: ^Com, n: ^u32) -> i32)o.client.vtbl[4]
	if get_size(o.client, &o.buf_frames) < 0 do return false
	get_svc := cast(proc "system" (self: ^Com, iid: ^win.GUID, out: ^rawptr) -> i32)o.client.vtbl[14]
	raw = nil
	if get_svc(o.client, &IID_IAudioRenderClient, &raw) < 0 || raw == nil do return false
	o.render = (^Com)(raw)
	o.rate = o.mix.rate
	o.channels = int(o.mix.channels)
	o.is_f32 = o.mix.tag == 3 || (o.mix.tag == 0xFFFE && o.mix.bits == 32)
	o.ok = o.channels > 0 && (o.is_f32 || o.mix.bits == 16)
	return o.ok
}

audio_out_close :: proc(o: ^Audio_Out) {
	audio_out_stop(o)
	com_rel(o.render)
	com_rel(o.client)
	com_rel(o.dev)
	com_rel(o.enumr)
	if o.mix != nil do win.CoTaskMemFree(o.mix)
	o^ = {}
}

audio_out_start :: proc(o: ^Audio_Out) {
	if !o.ok || o.running do return
	start := cast(proc "system" (self: ^Com) -> i32)o.client.vtbl[10]
	o.running = start(o.client) >= 0
}

// Stops and drops whatever is queued in the endpoint.
audio_out_stop :: proc(o: ^Audio_Out) {
	if !o.ok do return // also when paused: audio may still be queued
	stop := cast(proc "system" (self: ^Com) -> i32)o.client.vtbl[11]
	reset := cast(proc "system" (self: ^Com) -> i32)o.client.vtbl[12]
	_ = stop(o.client)
	_ = reset(o.client)
	o.running = false
}

// Pauses without dropping what is queued (Stop, no Reset).
audio_out_pause :: proc(o: ^Audio_Out) {
	if !o.ok || !o.running do return
	stop := cast(proc "system" (self: ^Com) -> i32)o.client.vtbl[11]
	_ = stop(o.client)
	o.running = false
}

audio_out_padding :: proc(o: ^Audio_Out) -> u32 {
	pad: u32
	get_pad := cast(proc "system" (self: ^Com, n: ^u32) -> i32)o.client.vtbl[6]
	if get_pad(o.client, &pad) < 0 do return o.buf_frames
	return pad
}

// Writes `frames` output frames resampled from src (24 kHz mono) starting at output frame
// `dst_pos` of the stream. The caller guarantees src covers them.
audio_out_write :: proc(o: ^Audio_Out, src: []i16, src_rate: u32, dst_pos: int, frames: int) -> bool {
	if frames <= 0 do return true
	get_buf := cast(proc "system" (self: ^Com, n: u32, data: ^[^]u8) -> i32)o.render.vtbl[3]
	rel_buf := cast(proc "system" (self: ^Com, n: u32, flags: u32) -> i32)o.render.vtbl[4]
	dst: [^]u8
	if get_buf(o.render, u32(frames), &dst) < 0 do return false
	step := f64(src_rate) / f64(o.rate)
	for i in 0 ..< frames {
		pos := f64(dst_pos + i) * step
		i0 := min(int(pos), len(src) - 1)
		i1 := min(i0 + 1, len(src) - 1)
		fr := f32(pos - f64(int(pos)))
		v := (f32(src[i0]) + (f32(src[i1]) - f32(src[i0])) * fr) / 32768.0
		if o.is_f32 {
			fp := cast([^]f32)dst
			for c in 0 ..< o.channels do fp[i * o.channels + c] = v
		} else {
			ip := cast([^]i16)dst
			q := i16(clamp(v * 32767.0, -32768.0, 32767.0))
			for c in 0 ..< o.channels do ip[i * o.channels + c] = q
		}
	}
	return rel_buf(o.render, u32(frames), 0) >= 0
}
