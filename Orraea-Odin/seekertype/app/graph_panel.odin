package main

// Atlas graph canvas: the frozen Odin graph-render-v2 engine (Brick_Engine_V2, PHXG2
// archives, GPU cull + SDF node pass) drawing into a child HWND of the shell, plus a
// click-through label overlay painted with Direct2D. The shell compiles a scene per
// backend cohort and per space; the canvas only loads archives and moves the camera.

import "core:math"
import "core:time"
import win "core:sys/windows"
import core "../core"
import wgpu "vendor:wgpu"
import gr "../../graph-render-v2/src"
import sc "../scene"
import be "../backend"
import gx "../gfx"

GRAPH_BG :: 0x0a0e0e // the canvas clear colour, as the shell paints it around the canvas
GRAPH_CLEAR :: [4]f64{0.039, 0.055, 0.055, 1}
OVERLAY_KEY :: u32(0x010203)
FOV_Y :: f32(math.PI / 4) // the frozen shader's 3D pixel scale assumes a 45 degree view
LABEL_CAP :: 90

// The frozen render shader rasterises edges as aliased 1-pixel lines, so shallow edges
// stair-step. The host renders the engine at 2x into an offscreen target and box-filters
// it down (SSAA 4 samples per pixel). Camera, node pixel clamps and picking stay in canvas
// pixels: engine_prepare_frame receives the canvas size, only the raster target is larger.
SS_FACTOR :: 2

RESOLVE_WGSL :: `
@group(0) @binding(0) var src: texture_2d<f32>;
struct VO { @builtin(position) pos: vec4<f32> };
@vertex fn vs(@builtin(vertex_index) i: u32) -> VO {
	var p = array<vec2<f32>, 3>(vec2<f32>(-1.0, -1.0), vec2<f32>(3.0, -1.0), vec2<f32>(-1.0, 3.0));
	var o: VO;
	o.pos = vec4<f32>(p[i], 0.0, 1.0);
	return o;
}
@fragment fn fs(@builtin(position) pos: vec4<f32>) -> @location(0) vec4<f32> {
	let c = vec2<i32>(pos.xy) * 2;
	let s = textureLoad(src, c, 0) + textureLoad(src, c + vec2<i32>(1, 0), 0)
	      + textureLoad(src, c + vec2<i32>(0, 1), 0) + textureLoad(src, c + vec2<i32>(1, 1), 0);
	return vec4<f32>(s.rgb * 0.25, 1.0);
}
// GRID canvas (R08 canvas toggle): a screen-space grid behind the scene. The frozen engine
// is untouched; the grid shows only where the resolved pixel is still the clear colour.
@fragment fn fs_grid(@builtin(position) pos: vec4<f32>) -> @location(0) vec4<f32> {
	let c = vec2<i32>(pos.xy) * 2;
	let s = (textureLoad(src, c, 0) + textureLoad(src, c + vec2<i32>(1, 0), 0)
	      + textureLoad(src, c + vec2<i32>(0, 1), 0) + textureLoad(src, c + vec2<i32>(1, 1), 0)) * 0.25;
	let clear = vec3<f32>(0.039, 0.055, 0.055);
	let bg = max(max(abs(s.r - clear.r), abs(s.g - clear.g)), abs(s.b - clear.b)) < 0.004;
	let q = vec2<u32>(pos.xy);
	let minor = (q.x % 24u) == 0u || (q.y % 24u) == 0u;
	let major = (q.x % 120u) == 0u || (q.y % 120u) == 0u;
	var rgb = s.rgb;
	if (bg && major) { rgb = vec3<f32>(0.070, 0.135, 0.115); }
	else if (bg && minor) { rgb = vec3<f32>(0.052, 0.088, 0.080); }
	return vec4<f32>(rgb, 1.0);
}
`

Graph_Panel :: struct {
	canvas:       win.HWND,
	overlay:      win.HWND,
	ogfx:         gx.Gfx,
	overlay_ok:   bool,
	gpu_ready:    bool,
	gpu_failed:   bool,
	uncapped:     bool, // bench: present without waiting for vblank when the surface allows it
	present:      wgpu.PresentMode,
	gpu_error:    string,
	instance:     wgpu.Instance,
	adapter:      wgpu.Adapter,
	device:       wgpu.Device,
	queue:        wgpu.Queue,
	surface:      wgpu.Surface,
	surf_config:  wgpu.SurfaceConfiguration,
	format:       wgpu.TextureFormat,
	depth:        wgpu.Texture,
	depth_view:   wgpu.TextureView,
	ss_tex:       wgpu.Texture,   // the frozen engine draws here at SS_FACTOR x the canvas size
	ss_view:      wgpu.TextureView,
	ss_group:     wgpu.BindGroup,
	resolve_bgl:  wgpu.BindGroupLayout,
	resolve_pipe: wgpu.RenderPipeline,
	grid_pipe:    wgpu.RenderPipeline, // same resolve with the GRID canvas
	grid:         bool,
	telemetry:          gr.Gpu_Error_Telemetry,
	timestamps_ok:      bool,
	gpu_timer:          gr.Gpu_Frame_Timer,
	gpu_timer_ok:       bool,
	gpu_timer_collect:  bool, // bench: hold slots until graph_read_gpu_times
	gpu_compute_ms:     f64,
	gpu_render_ms:      f64,
	gpu_frame_ms:       f64,
	gpu_stamps_ordered: bool,
	adapter_name:       [96]u8,
	adapter_len:  int,
	backend_name: string,
	engine:       gr.Brick_Engine_V2,
	engine_ok:    bool,
	loaded_gen:   u64,
	loaded_space: sc.Space,
	loaded_slot:  int,
	space:        sc.Space,
	map_mode:     bool,
	show_edges:   bool,
	show_labels:  bool,
	yaw, pitch:   f32,
	dist:         f32,
	half_y:       f32,
	fit:          core.View_Fit, // the view as last fitted, to tell if the person moved it since
	target:       [3]f32,
	radius:       f32,
	hover:        i32,
	selected:     i32,
	px_w, px_h:   u32,
	x, y, w, h:   f32, // DIP rect in the shell
	visible:      bool,
	drag:         bool,
	pan:          bool,
	moved:        bool,
	last_x:       i32,
	last_y:       i32,
	pending:      u32,
	view_proj:    [4][4]f32,
	eye:          [3]f32,
	frame_ms:     f64,
	load_ms:      f64,
	frames:       u64,
	uploaded:     u64,
	resident:     u32,
}

// ------------------------------------------------------------------ math

@(private = "file")
dot3 :: #force_inline proc "contextless" (a, b: [3]f32) -> f32 { return a.x * b.x + a.y * b.y + a.z * b.z }
@(private = "file")
cross3 :: #force_inline proc "contextless" (a, b: [3]f32) -> [3]f32 { return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x} }
@(private = "file")
norm3 :: proc "contextless" (v: [3]f32) -> [3]f32 {
	l := math.sqrt(dot3(v, v))
	return l > 0 ? v / l : v
}

// column-major m[col][row], clip = M * v
@(private = "file")
mat_mul :: proc "contextless" (a, b: [4][4]f32) -> (m: [4][4]f32) {
	for c in 0 ..< 4 do for r in 0 ..< 4 {
		s: f32 = 0
		for k in 0 ..< 4 do s += a[k][r] * b[c][k]
		m[c][r] = s
	}
	return
}

graph_camera_basis :: proc(p: ^Graph_Panel) -> (eye, right, up, fwd: [3]f32) {
	cp := math.cos(p.pitch)
	dir := [3]f32{cp * math.sin(p.yaw), math.sin(p.pitch), cp * math.cos(p.yaw)}
	eye = p.target + dir * p.dist
	fwd = norm3(p.target - eye)
	right = norm3(cross3(fwd, {0, 1, 0}))
	up = cross3(right, fwd)
	return
}

graph_camera :: proc(p: ^Graph_Panel) -> (cam: gr.V2_Camera_Uniform) {
	w := f32(max(p.px_w, 1))
	h := f32(max(p.px_h, 1))
	aspect := w / h
	eye, right, up, fwd := graph_camera_basis(p)
	view: [4][4]f32
	view[0] = {right.x, up.x, -fwd.x, 0}
	view[1] = {right.y, up.y, -fwd.y, 0}
	view[2] = {right.z, up.z, -fwd.z, 0}
	view[3] = {-dot3(right, eye), -dot3(up, eye), dot3(fwd, eye), 1}
	proj: [4][4]f32
	near := max(p.dist - p.radius * 3, p.dist * 0.01)
	far := p.dist + p.radius * 3
	if p.map_mode {
		hy := p.half_y
		hx := hy * aspect
		proj[0] = {1 / hx, 0, 0, 0}
		proj[1] = {0, 1 / hy, 0, 0}
		proj[2] = {0, 0, 1 / (near - far), 0}
		proj[3] = {0, 0, near / (near - far), 1}
	} else {
		f := 1 / math.tan(FOV_Y / 2)
		proj[0] = {f / aspect, 0, 0, 0}
		proj[1] = {0, f, 0, 0}
		proj[2] = {0, 0, far / (near - far), -1}
		proj[3] = {0, 0, near * far / (near - far), 0}
	}
	vp := mat_mul(proj, view)
	p.view_proj = vp
	p.eye = eye
	cam.view_proj = vp
	cam.eye_pos = {eye.x, eye.y, eye.z, 1e9}
	wpp := 2 * p.half_y / h
	cam.view_right = {right.x, right.y, right.z, wpp}
	cam.view_up = {up.x, up.y, up.z, p.map_mode ? 1 : 0}
	if p.map_mode {
		cam.viewport_params = {w, h, h / (2 * p.half_y), 1}
		cam.lod_params = {3, 1, 1, 0}
	} else {
		cam.viewport_params = {w, h, h / (2 * math.tan(FOV_Y / 2)), 1}
		cam.lod_params = {3, p.dist, 1, 0}
	}
	row :: proc "contextless" (m: [4][4]f32, r: int) -> [4]f32 { return {m[0][r], m[1][r], m[2][r], m[3][r]} }
	r0, r1, r2, r3 := row(vp, 0), row(vp, 1), row(vp, 2), row(vp, 3)
	cam.frustum_planes = {r3 + r0, r3 - r0, r3 + r1, r3 - r1, r2, r3 - r2}
	return
}

// world -> canvas pixels; ok=false behind the camera or off the depth range
graph_project :: proc(p: ^Graph_Panel, v: [3]f32) -> (x, y, depth: f32, ok: bool) {
	m := p.view_proj
	cx := m[0][0] * v.x + m[1][0] * v.y + m[2][0] * v.z + m[3][0]
	cy := m[0][1] * v.x + m[1][1] * v.y + m[2][1] * v.z + m[3][1]
	cz := m[0][2] * v.x + m[1][2] * v.y + m[2][2] * v.z + m[3][2]
	cw := m[0][3] * v.x + m[1][3] * v.y + m[2][3] * v.z + m[3][3]
	if cw <= 1e-6 do return 0, 0, 0, false
	nx, ny, nz := cx / cw, cy / cw, cz / cw
	if nz < 0 || nz > 1 do return 0, 0, 0, false
	return (nx * 0.5 + 0.5) * f32(p.px_w), (1 - (ny * 0.5 + 0.5)) * f32(p.px_h), nz, true
}

// Frames every node of the current space: centroid target, then the nearest camera
// distance (or ortho half-height) at which all draw positions fit with a margin.
graph_fit :: proc(p: ^Graph_Panel, s: ^sc.Scene, reset_angles: bool) {
	if reset_angles {
		p.yaw = 0.62
		p.pitch = 0.34
		if p.map_mode do p.yaw, p.pitch = 0, 0
	}
	draw := s.draw[p.space]
	b := s.bounds[p.space]
	ext := b.hi - b.lo
	p.radius = max(0.5 * math.sqrt(dot3(ext, ext)), 1)
	if len(draw) == 0 {
		p.target = (b.lo + b.hi) * 0.5
		p.dist = p.radius * 3
		p.half_y = p.radius
		p.fit = {p.target, p.dist, p.half_y, p.px_h > 0 ? f32(p.px_w) / f32(p.px_h) : 1.6}
		return
	}
	c: [3]f32
	for v in draw do c += v
	p.target = c / f32(len(draw))
	p.dist = p.radius // basis only needs a direction
	_, right, up, fwd := graph_camera_basis(p)
	aspect := p.px_h > 0 ? f32(p.px_w) / f32(p.px_h) : 1.6
	ty := math.tan(FOV_Y / 2) * 0.94
	tx := ty * aspect
	dist: f32 = 0
	half: f32 = 0
	for v in draw {
		d := v - p.target
		x := abs(dot3(d, right))
		y := abs(dot3(d, up))
		z := -dot3(d, fwd) // toward the camera
		dist = max(dist, z + x / tx, z + y / ty)
		half = max(half, y, x / aspect)
	}
	p.dist = max(dist, p.radius * 0.2) + 0.5
	p.half_y = max(half * 1.12, 1)
	p.fit = {p.target, p.dist, p.half_y, aspect}
}

// ------------------------------------------------------------------ windows

graph_canvas_proc :: proc "system" (hwnd: win.HWND, msg: win.UINT, wparam: win.WPARAM, lparam: win.LPARAM) -> win.LRESULT {
	context = app_ctx
	a := &app
	p := &a.graph
	switch msg {
	case win.WM_PAINT:
		ps: win.PAINTSTRUCT
		win.BeginPaint(hwnd, &ps)
		win.EndPaint(hwnd, &ps)
		graph_render(a)
		free_all(context.temp_allocator)
		return 0
	case win.WM_ERASEBKGND:
		return 1
	case win.WM_LBUTTONDOWN, win.WM_RBUTTONDOWN, win.WM_MBUTTONDOWN:
		win.SetFocus(hwnd)
		win.SetCapture(hwnd)
		p.drag = true
		p.pan = msg != win.WM_LBUTTONDOWN || p.map_mode || (wparam & win.MK_SHIFT) != 0
		p.moved = false
		p.last_x = win.GET_X_LPARAM(lparam)
		p.last_y = win.GET_Y_LPARAM(lparam)
		return 0
	case win.WM_LBUTTONDBLCLK:
		hit := graph_pick(a, win.GET_X_LPARAM(lparam), win.GET_Y_LPARAM(lparam))
		if hit >= 0 do graph_activate(a, hit, true)
		return 0
	case win.WM_MOUSEMOVE:
		x, y := win.GET_X_LPARAM(lparam), win.GET_Y_LPARAM(lparam)
		if p.drag {
			dx, dy := f32(x - p.last_x), f32(y - p.last_y)
			if abs(dx) + abs(dy) > 2 do p.moved = true
			if p.pan {
				wpp := p.map_mode ? 2 * p.half_y / f32(max(p.px_h, 1)) : 2 * p.dist * math.tan(FOV_Y / 2) / f32(max(p.px_h, 1))
				_, right, up, _ := graph_camera_basis(p)
				p.target -= right * dx * wpp
				p.target += up * dy * wpp
			} else {
				p.yaw -= dx * 0.006
				p.pitch = clamp(p.pitch + dy * 0.006, -1.45, 1.45)
			}
			p.last_x, p.last_y = x, y
			win.InvalidateRect(hwnd, nil, false)
		} else {
			hit := graph_pick(a, x, y)
			if hit != p.hover {
				p.hover = hit
				win.InvalidateRect(hwnd, nil, false)
			}
			tme := win.TRACKMOUSEEVENT{cbSize = size_of(win.TRACKMOUSEEVENT), dwFlags = win.TME_LEAVE, hwndTrack = hwnd}
			win.TrackMouseEvent(&tme)
		}
		return 0
	case win.WM_MOUSELEAVE:
		if p.hover >= 0 {
			p.hover = -1
			win.InvalidateRect(hwnd, nil, false)
		}
		return 0
	case win.WM_LBUTTONUP, win.WM_RBUTTONUP, win.WM_MBUTTONUP:
		win.ReleaseCapture()
		was_click := p.drag && !p.moved && msg == win.WM_LBUTTONUP
		p.drag = false
		if was_click {
			hit := graph_pick(a, win.GET_X_LPARAM(lparam), win.GET_Y_LPARAM(lparam))
			graph_activate(a, hit, false)
		}
		return 0
	case win.WM_MOUSEWHEEL:
		delta := f32(i16(win.HIWORD(wparam))) / 120
		k := math.pow(f32(0.88), delta)
		if p.map_mode do p.half_y = clamp(p.half_y * k, p.radius * 0.01, p.radius * 6)
		else do p.dist = clamp(p.dist * k, p.radius * 0.05, p.radius * 12)
		win.InvalidateRect(hwnd, nil, false)
		return 0
	case win.WM_KEYDOWN:
		switch wparam {
		case win.VK_ESCAPE:
			graph_activate(a, -1, false)
		case 'F':
			if !a.atlas.worker_busy {
				graph_fit(p, &a.backend.scene, false)
				win.InvalidateRect(hwnd, nil, false)
			}
		case 'E':
			p.show_edges = !p.show_edges
			win.InvalidateRect(hwnd, nil, false)
			invalidate(a)
		case 'L':
			p.show_labels = !p.show_labels
			win.InvalidateRect(hwnd, nil, false)
			invalidate(a)
		}
		return 0
	case win.WM_TIMER:
		win.InvalidateRect(hwnd, nil, false)
		return 0
	case win.WM_SETCURSOR:
		win.SetCursor(win.LoadCursorA(nil, p.hover >= 0 ? win.IDC_HAND : win.IDC_ARROW))
		return 1
	}
	return win.DefWindowProcW(hwnd, msg, wparam, lparam)
}

overlay_proc :: proc "system" (hwnd: win.HWND, msg: win.UINT, wparam: win.WPARAM, lparam: win.LPARAM) -> win.LRESULT {
	switch msg {
	case win.WM_NCHITTEST:
		return win.LRESULT(-1) // HTTRANSPARENT: input goes to the canvas underneath
	case win.WM_MOUSEACTIVATE:
		return 3 // MA_NOACTIVATE
	case win.WM_PAINT:
		ps: win.PAINTSTRUCT
		win.BeginPaint(hwnd, &ps)
		win.EndPaint(hwnd, &ps)
		return 0
	case win.WM_ERASEBKGND:
		return 1
	}
	return win.DefWindowProcW(hwnd, msg, wparam, lparam)
}

graph_create_windows :: proc(a: ^App, hinst: win.HINSTANCE) {
	p := &a.graph
	p.show_edges = true
	p.show_labels = true
	p.hover = -1
	p.selected = -1
	p.yaw = 0.62
	p.pitch = 0.34
	cls := win.WNDCLASSEXW{
		cbSize = size_of(win.WNDCLASSEXW), style = win.CS_DBLCLKS, lpfnWndProc = graph_canvas_proc,
		hInstance = hinst, hCursor = win.LoadCursorA(nil, win.IDC_ARROW), lpszClassName = win.L("SeekerTypeAtlasCanvas"),
	}
	win.RegisterClassExW(&cls)
	p.canvas = win.CreateWindowExW(0, win.L("SeekerTypeAtlasCanvas"), nil, win.WS_CHILD | win.WS_CLIPSIBLINGS,
		0, 0, 10, 10, a.hwnd, nil, hinst, nil)
	ocls := win.WNDCLASSEXW{
		cbSize = size_of(win.WNDCLASSEXW), lpfnWndProc = overlay_proc, hInstance = hinst,
		lpszClassName = win.L("SeekerTypeAtlasLabels"),
	}
	win.RegisterClassExW(&ocls)
	ex := win.WS_EX_LAYERED | win.WS_EX_TRANSPARENT | win.WS_EX_NOACTIVATE | win.WS_EX_TOOLWINDOW
	p.overlay = win.CreateWindowExW(ex, win.L("SeekerTypeAtlasLabels"), nil, win.WS_POPUP,
		0, 0, 10, 10, a.hwnd, nil, hinst, nil)
	if p.overlay != nil {
		key := OVERLAY_KEY
		colorref := win.COLORREF((key >> 16) & 0xFF | ((key >> 8) & 0xFF) << 8 | (key & 0xFF) << 16)
		win.SetLayeredWindowAttributes(p.overlay, colorref, 255, win.LWA_COLORKEY)
		p.overlay_ok = gx.gfx_init(&p.ogfx, p.overlay, FONT_SPECS)
		if p.overlay_ok do p.ogfx.rt.vt.SetTextAntialiasMode(p.ogfx.rt, gx.D2D1_TEXT_ANTIALIAS_MODE_GRAYSCALE)
	}
}

// Places (or hides) the canvas and its overlay at a DIP rect of the shell client area.
graph_place :: proc(a: ^App, show: bool, x, y, w, h: f32) {
	p := &a.graph
	s := a.gfx.dpi / 96
	px, py := i32(x * s + 0.5), i32(y * s + 0.5)
	pw, ph := i32(max(w * s, 1) + 0.5), i32(max(h * s, 1) + 0.5)
	if !show {
		if p.visible {
			win.ShowWindow(p.canvas, win.SW_HIDE)
			if p.overlay != nil do win.ShowWindow(p.overlay, win.SW_HIDE)
			p.visible = false
		}
		return
	}
	p.x, p.y, p.w, p.h = x, y, w, h
	changed := !p.visible || u32(pw) != p.px_w || u32(ph) != p.px_h
	win.SetWindowPos(p.canvas, nil, px, py, pw, ph, win.SWP_NOZORDER | win.SWP_NOACTIVATE | win.SWP_SHOWWINDOW)
	if p.overlay != nil {
		pt := win.POINT{px, py}
		win.ClientToScreen(a.hwnd, &pt)
		visible := win.IsWindowVisible(a.hwnd) && !win.IsIconic(a.hwnd)
		flags := u32(win.SWP_NOACTIVATE | (visible ? win.SWP_SHOWWINDOW : win.SWP_HIDEWINDOW))
		win.SetWindowPos(p.overlay, nil, pt.x, pt.y, pw, ph, flags)
		if p.overlay_ok && (u32(pw) != u32(p.ogfx.width * p.ogfx.dpi / 96 + 0.5) || u32(ph) != u32(p.ogfx.height * p.ogfx.dpi / 96 + 0.5)) {
			gx.gfx_resize(&p.ogfx, pw, ph)
		}
	}
	p.visible = true
	if changed do win.InvalidateRect(p.canvas, nil, false)
}

// ------------------------------------------------------------------ GPU

@(private = "file")
graph_gpu_fail :: proc(p: ^Graph_Panel, why: string) -> bool {
	p.gpu_failed = true
	p.gpu_error = why
	return false
}

graph_gpu_init :: proc(a: ^App) -> bool {
	p := &a.graph
	if p.gpu_ready do return true
	if p.gpu_failed do return false
	p.instance = wgpu.CreateInstance()
	if p.instance == nil do return graph_gpu_fail(p, "WebGPU instance unavailable")
	request: gr.Gpu_Request_Result
	backends := [2]wgpu.BackendType{.Vulkan, .D3D12}
	for be in backends {
		request = {}
		opts := wgpu.RequestAdapterOptions{featureLevel = .Core, powerPreference = .HighPerformance, backendType = be}
		_ = wgpu.InstanceRequestAdapter(p.instance, &opts, {mode = .AllowProcessEvents, callback = gr.gpu_adapter_callback, userdata1 = &request})
		if gr.gpu_wait_process_events(p.instance, &request.adapter_done) && request.adapter_status == .Success && request.adapter != nil {
			p.backend_name = be == .Vulkan ? "Vulkan" : "D3D12"
			break
		}
	}
	if request.adapter == nil do return graph_gpu_fail(p, "no WebGPU adapter")
	p.adapter = request.adapter
	if info, st := wgpu.AdapterGetInfo(p.adapter); st == .Success {
		p.adapter_len = copy(p.adapter_name[:], transmute([]u8)info.device)
		wgpu.AdapterInfoFreeMembers(info)
	}
	p.device, p.timestamps_ok = gr.gpu_request_instrumented_device(p.instance, p.adapter, &request, &p.telemetry)
	if p.device == nil do return graph_gpu_fail(p, "WebGPU device unavailable")
	p.queue = wgpu.DeviceGetQueue(p.device)
	if p.timestamps_ok {
		p.gpu_timer, p.gpu_timer_ok = gr.gpu_frame_timer_create(p.device, p.queue)
	}
	hinst := win.HINSTANCE(win.GetModuleHandleW(nil))
	p.surface = wgpu.InstanceCreateSurface(p.instance, &wgpu.SurfaceDescriptor{
		label = "SeekerType atlas canvas",
		nextInChain = &wgpu.SurfaceSourceWindowsHWND{chain = {sType = .SurfaceSourceWindowsHWND}, hinstance = rawptr(hinst), hwnd = rawptr(p.canvas)},
	})
	if p.surface == nil do return graph_gpu_fail(p, "canvas surface unavailable")
	caps, cst := wgpu.SurfaceGetCapabilities(p.surface, p.adapter)
	if cst != .Success do return graph_gpu_fail(p, "surface capabilities unavailable")
	defer wgpu.SurfaceCapabilitiesFreeMembers(caps)
	// a UNORM swapchain, as the frozen surface helper chooses: the shader writes display colour
	p.format = .Undefined
	formats := caps.formats[:int(caps.formatCount)]
	for f in formats do if f == .RGBA8Unorm {p.format = f; break}
	if p.format == .Undefined do for f in formats do if f == .BGRA8Unorm {p.format = f; break}
	if p.format == .Undefined && len(formats) > 0 do p.format = formats[0]
	p.surf_config = wgpu.SurfaceConfiguration{
		device = p.device, format = p.format, usage = {.RenderAttachment},
		width = max(p.px_w, 1), height = max(p.px_h, 1), alphaMode = .Opaque, presentMode = .Fifo,
	}
	if caps.alphaModeCount > 0 do p.surf_config.alphaMode = caps.alphaModes[0]
	if p.uncapped {
		for m in caps.presentModes[:int(caps.presentModeCount)] do if m == .Immediate || (m == .Mailbox && p.surf_config.presentMode == .Fifo) do p.surf_config.presentMode = m
	}
	p.present = p.surf_config.presentMode
	wgpu.SurfaceConfigure(p.surface, &p.surf_config)
	if !graph_resolve_pipeline(p) do return graph_gpu_fail(p, "supersample resolve pipeline unavailable")
	p.gpu_ready = true
	return true
}

@(private = "file")
graph_depth :: proc(p: ^Graph_Panel) {
	if p.depth_view != nil do wgpu.TextureViewRelease(p.depth_view)
	if p.depth != nil do wgpu.TextureRelease(p.depth)
	if p.ss_group != nil do wgpu.BindGroupRelease(p.ss_group)
	if p.ss_view != nil do wgpu.TextureViewRelease(p.ss_view)
	if p.ss_tex != nil do wgpu.TextureRelease(p.ss_tex)
	p.ss_group, p.ss_view, p.ss_tex = nil, nil, nil
	sw, sh := p.px_w * SS_FACTOR, p.px_h * SS_FACTOR
	p.depth = wgpu.DeviceCreateTexture(p.device, &wgpu.TextureDescriptor{
		label = "SeekerType atlas depth", usage = {.RenderAttachment}, dimension = ._2D,
		size = {width = sw, height = sh, depthOrArrayLayers = 1}, format = .Depth32Float, mipLevelCount = 1, sampleCount = 1,
	})
	p.depth_view = p.depth != nil ? wgpu.TextureCreateView(p.depth) : nil
	p.ss_tex = wgpu.DeviceCreateTexture(p.device, &wgpu.TextureDescriptor{
		label = "SeekerType atlas supersample", usage = {.RenderAttachment, .TextureBinding}, dimension = ._2D,
		size = {width = sw, height = sh, depthOrArrayLayers = 1}, format = p.format, mipLevelCount = 1, sampleCount = 1,
	})
	if p.ss_tex == nil || p.resolve_bgl == nil do return
	p.ss_view = wgpu.TextureCreateView(p.ss_tex)
	entry := wgpu.BindGroupEntry{binding = 0, textureView = p.ss_view}
	p.ss_group = wgpu.DeviceCreateBindGroup(p.device, &wgpu.BindGroupDescriptor{
		label = "SeekerType atlas resolve", layout = p.resolve_bgl, entryCount = 1, entries = &entry,
	})
}

@(private = "file")
graph_resolve_pipeline :: proc(p: ^Graph_Panel) -> bool {
	src := wgpu.ShaderSourceWGSL{code = RESOLVE_WGSL}
	src.chain.sType = .ShaderSourceWGSL
	mod := wgpu.DeviceCreateShaderModule(p.device, &wgpu.ShaderModuleDescriptor{nextInChain = &src.chain, label = "SeekerType atlas resolve"})
	if mod == nil do return false
	defer wgpu.ShaderModuleRelease(mod)
	e := wgpu.BindGroupLayoutEntry{binding = 0, visibility = {.Fragment}, texture = {sampleType = .UnfilterableFloat, viewDimension = ._2D}}
	p.resolve_bgl = wgpu.DeviceCreateBindGroupLayout(p.device, &wgpu.BindGroupLayoutDescriptor{label = "SeekerType atlas resolve", entryCount = 1, entries = &e})
	if p.resolve_bgl == nil do return false
	layouts := [1]wgpu.BindGroupLayout{p.resolve_bgl}
	pl := wgpu.DeviceCreatePipelineLayout(p.device, &wgpu.PipelineLayoutDescriptor{label = "SeekerType atlas resolve", bindGroupLayoutCount = 1, bindGroupLayouts = raw_data(layouts[:])})
	if pl == nil do return false
	defer wgpu.PipelineLayoutRelease(pl)
	target := wgpu.ColorTargetState{format = p.format, writeMask = wgpu.ColorWriteMaskFlags_All}
	frag := wgpu.FragmentState{module = mod, entryPoint = "fs", targetCount = 1, targets = &target}
	p.resolve_pipe = wgpu.DeviceCreateRenderPipeline(p.device, &wgpu.RenderPipelineDescriptor{
		label = "SeekerType atlas resolve", layout = pl, vertex = {module = mod, entryPoint = "vs"},
		primitive = {topology = .TriangleList, frontFace = .CCW, cullMode = .None},
		multisample = {count = 1, mask = 0xFFFF_FFFF}, fragment = &frag,
	})
	frag_grid := wgpu.FragmentState{module = mod, entryPoint = "fs_grid", targetCount = 1, targets = &target}
	p.grid_pipe = wgpu.DeviceCreateRenderPipeline(p.device, &wgpu.RenderPipelineDescriptor{
		label = "SeekerType atlas resolve grid", layout = pl, vertex = {module = mod, entryPoint = "vs"},
		primitive = {topology = .TriangleList, frontFace = .CCW, cullMode = .None},
		multisample = {count = 1, mask = 0xFFFF_FFFF}, fragment = &frag_grid,
	})
	return p.resolve_pipe != nil && p.grid_pipe != nil
}

graph_release_engine :: proc(p: ^Graph_Panel) {
	if p.engine_ok do gr.engine_destroy(&p.engine)
	p.engine_ok = false
}

graph_read_gpu_times :: proc(p: ^Graph_Panel, out: []gr.Gpu_Frame_Times) -> (count: int, ok: bool) {
	if !p.gpu_timer_ok || p.gpu_timer.frames == 0 do return 0, false
	count, ok = gr.gpu_frame_timer_read(&p.gpu_timer, p.instance, p.device, p.queue, out)
	if ok && count > 0 {
		last := out[count - 1]
		if last.ordered {
			p.gpu_compute_ms = last.compute_ms
			p.gpu_render_ms = last.render_ms
			p.gpu_frame_ms = last.frame_ms
			p.gpu_stamps_ordered = true
		}
	}
	return
}

graph_gpu_destroy :: proc(p: ^Graph_Panel) {
	graph_release_engine(p)
	if p.gpu_timer_ok {
		gr.gpu_frame_timer_destroy(&p.gpu_timer)
		p.gpu_timer_ok = false
	}
	if p.depth_view != nil do wgpu.TextureViewRelease(p.depth_view)
	if p.depth != nil do wgpu.TextureRelease(p.depth)
	if p.ss_group != nil do wgpu.BindGroupRelease(p.ss_group)
	if p.ss_view != nil do wgpu.TextureViewRelease(p.ss_view)
	if p.ss_tex != nil do wgpu.TextureRelease(p.ss_tex)
	if p.resolve_pipe != nil do wgpu.RenderPipelineRelease(p.resolve_pipe)
	if p.grid_pipe != nil do wgpu.RenderPipelineRelease(p.grid_pipe)
	if p.resolve_bgl != nil do wgpu.BindGroupLayoutRelease(p.resolve_bgl)
	if p.surface != nil {
		wgpu.SurfaceUnconfigure(p.surface)
		wgpu.SurfaceRelease(p.surface)
	}
	if p.queue != nil do wgpu.QueueRelease(p.queue)
	if p.device != nil do wgpu.DeviceRelease(p.device)
	if p.adapter != nil do wgpu.AdapterRelease(p.adapter)
	if p.instance != nil do wgpu.InstanceRelease(p.instance)
	if p.overlay_ok do gx.gfx_destroy(&p.ogfx)
}

// (Re)loads the engine when the scene generation or the space changed.
graph_sync_engine :: proc(a: ^App) -> bool {
	if a.atlas.worker_busy do return false
	p := &a.graph
	s := &a.backend.scene
	if !s.compiled || len(s.nodes) == 0 do return false
	slot := a.atlas.slot
	if p.engine_ok && p.loaded_gen == s.generation && p.loaded_space == p.space && p.loaded_slot == slot do return true
	t0 := time.tick_now()
	graph_release_engine(p)
	if !sc.scene_ensure_space(s, p.space) do return false
	if !be.backend_archive_current(&a.backend, p.space) && !be.backend_write_archive(&a.backend, a.atlas_dir, slot, p.space) do return false
	path := be.archive_path(a.atlas_dir, p.space, slot)
	eng, err := gr.engine_create(p.device, p.queue, p.format, path, a.shader_cull, a.shader_render, .Compact_48MiB, 1, false)
	if err != .None {
		p.gpu_error = "the engine could not open the atlas archive"
		return false
	}
	first := p.loaded_gen == 0
	space_changed := p.loaded_space != p.space
	p.engine = eng
	p.engine_ok = true
	p.loaded_gen = s.generation
	p.loaded_space = p.space
	p.loaded_slot = slot
	p.pending = 1
	b := s.bounds[p.space]
	ext := b.hi - b.lo
	if first || space_changed || core.view_outgrown(p.radius, max(0.5 * math.sqrt(dot3(ext, ext)), 1)) do graph_fit(p, s, first)
	if p.selected >= i32(len(s.nodes)) do p.selected = -1
	if p.hover >= i32(len(s.nodes)) do p.hover = -1
	p.load_ms = time.duration_milliseconds(time.tick_since(t0))
	return true
}

// One frame: cull + draw through the frozen engine, then the label overlay.
graph_render :: proc(a: ^App) {
	p := &a.graph
	if !p.visible || a.atlas.worker_busy do return
	rc: win.RECT
	win.GetClientRect(p.canvas, &rc)
	w, h := u32(max(rc.right - rc.left, 1)), u32(max(rc.bottom - rc.top, 1))
	if !graph_gpu_init(a) do return
	if w != p.px_w || h != p.px_h || p.depth == nil || p.ss_group == nil {
		p.px_w, p.px_h = w, h
		// a new pane shape would crop the graph; a view the person zoomed or moved is theirs
		if core.view_refits(p.fit, {p.target, p.dist, p.half_y, f32(w) / f32(max(h, 1))}) do graph_fit(p, &a.backend.scene, false)
		p.surf_config.width, p.surf_config.height = w, h
		wgpu.SurfaceConfigure(p.surface, &p.surf_config)
		graph_depth(p)
	}
	if !graph_sync_engine(a) {
		graph_paint_overlay(a)
		return
	}
	t0 := time.tick_now()
	s := &a.backend.scene
	cam := graph_camera(p)
	draw := s.draw[p.space]
	if p.hover >= 0 && int(p.hover) < len(draw) {
		hp := draw[p.hover]
		cam.highlight_pos_rad = {hp.x, hp.y, hp.z, 1}
	}
	if p.selected >= 0 && int(p.selected) < len(draw) {
		sp := draw[p.selected]
		cam.selected_pos_rad = {sp.x, sp.y, sp.z, 1}
	}
	current := wgpu.SurfaceGetCurrentTexture(p.surface)
	if current.status != .SuccessOptimal && current.status != .SuccessSuboptimal {
		wgpu.SurfaceConfigure(p.surface, &p.surf_config)
		return
	}
	view := wgpu.TextureCreateView(current.texture)
	encoder := wgpu.DeviceCreateCommandEncoder(p.device)
	timed := p.gpu_timer_ok && p.gpu_timer.frames < gr.GPU_TIMER_MAX_FRAMES
	p.engine.compute_timestamp_writes = timed ? &p.gpu_timer.compute_writes : nil
	tel, perr := gr.engine_prepare_frame(&p.engine, encoder, cam, p.px_w, p.px_h, p.show_edges, 0.9, 64)
	p.engine.compute_timestamp_writes = nil
	p.pending = tel.pending_stream_bricks
	p.uploaded += u64(tel.uploaded_bricks)
	p.resident = tel.selected_bricks
	clear_c := GRAPH_CLEAR
	colors := [1]wgpu.RenderPassColorAttachment{{
		view = p.ss_view, depthSlice = wgpu.DEPTH_SLICE_UNDEFINED, loadOp = .Clear, storeOp = .Store,
		clearValue = {clear_c[0], clear_c[1], clear_c[2], clear_c[3]},
	}}
	depth := wgpu.RenderPassDepthStencilAttachment{view = p.depth_view, depthLoadOp = .Clear, depthStoreOp = .Store, depthClearValue = 1}
	rdesc := wgpu.RenderPassDescriptor{
		label = "SeekerType atlas", colorAttachmentCount = 1, colorAttachments = raw_data(colors[:]), depthStencilAttachment = &depth,
	}
	if timed do rdesc.timestampWrites = &p.gpu_timer.render_writes
	pass := wgpu.CommandEncoderBeginRenderPass(encoder, &rdesc)
	if perr == .None do _ = gr.engine_render_in_pass(&p.engine, pass, p.show_edges)
	wgpu.RenderPassEncoderEnd(pass)
	wgpu.RenderPassEncoderRelease(pass)
	// box-filter the 2x target into the swapchain
	out_colors := [1]wgpu.RenderPassColorAttachment{{
		view = view, depthSlice = wgpu.DEPTH_SLICE_UNDEFINED, loadOp = .Clear, storeOp = .Store,
		clearValue = {clear_c[0], clear_c[1], clear_c[2], clear_c[3]},
	}}
	rpass := wgpu.CommandEncoderBeginRenderPass(encoder, &wgpu.RenderPassDescriptor{
		label = "SeekerType atlas resolve", colorAttachmentCount = 1, colorAttachments = raw_data(out_colors[:]),
	})
	wgpu.RenderPassEncoderSetPipeline(rpass, p.grid ? p.grid_pipe : p.resolve_pipe)
	wgpu.RenderPassEncoderSetBindGroup(rpass, 0, p.ss_group)
	wgpu.RenderPassEncoderDraw(rpass, 3, 1, 0, 0)
	wgpu.RenderPassEncoderEnd(rpass)
	wgpu.RenderPassEncoderRelease(rpass)
	if timed do _ = gr.gpu_frame_timer_resolve(&p.gpu_timer, encoder)
	cmd := wgpu.CommandEncoderFinish(encoder)
	wgpu.CommandEncoderRelease(encoder)
	cmds := [1]wgpu.CommandBuffer{cmd}
	wgpu.QueueSubmit(p.queue, cmds[:])
	wgpu.CommandBufferRelease(cmd)
	wgpu.SurfacePresent(p.surface)
	wgpu.TextureViewRelease(view)
	wgpu.TextureRelease(current.texture)
	wgpu.InstanceProcessEvents(p.instance)
	if !p.gpu_timer_collect && p.gpu_timer_ok && p.gpu_timer.frames >= 64 && p.pending == 0 {
		samples: [gr.GPU_TIMER_MAX_FRAMES]gr.Gpu_Frame_Times
		_, _ = graph_read_gpu_times(p, samples[:])
	}
	p.frames += 1
	p.frame_ms = time.duration_milliseconds(time.tick_since(t0))
	graph_paint_overlay(a)
	// keep drawing while bricks are still streaming into residency
	if p.pending > 0 do win.SetTimer(p.canvas, 1, 16, nil)
	else do win.KillTimer(p.canvas, 1)
}

// ------------------------------------------------------------------ picking / labels

graph_pick :: proc(a: ^App, mx, my: i32) -> i32 {
	if a.atlas.worker_busy do return -1
	p := &a.graph
	s := &a.backend.scene
	if !p.engine_ok || !s.compiled do return -1
	draw := s.draw[p.space]
	best: i32 = -1
	best_d: f32 = max(f32)
	best_z: f32 = 2
	for pos, i in draw {
		x, y, z, ok := graph_project(p, pos)
		if !ok do continue
		dx, dy := x - f32(mx), y - f32(my)
		d := dx * dx + dy * dy
		r := graph_node_px(p, s.nodes[i].radius, z, pos) + 4
		if d <= r * r && (d < best_d - 4 || (abs(d - best_d) <= 4 && z < best_z)) {
			best, best_d, best_z = i32(i), d, z
		}
	}
	return best
}

// on-screen node radius in pixels, mirroring the shader's clamp
graph_node_px :: proc(p: ^Graph_Panel, radius, z: f32, pos: [3]f32) -> f32 {
	h := f32(max(p.px_h, 1))
	wpp: f32
	if p.map_mode {
		wpp = 2 * p.half_y / h
	} else {
		d := p.eye - pos
		wpp = math.sqrt(dot3(d, d)) * 0.8284271 / h
	}
	return clamp(radius / max(wpp, 1e-6), 1.85, 18)
}

Label_Rect :: struct {x, y, w, h: f32}

graph_paint_overlay :: proc(a: ^App) {
	p := &a.graph
	if !p.overlay_ok || p.ogfx.rt == nil do return
	g := &p.ogfx
	gx.gfx_begin(g, OVERLAY_KEY)
	defer gx.gfx_end(g)
	s := &a.backend.scene
	scale := g.dpi / 96
	if !p.engine_ok || !s.compiled || len(s.nodes) == 0 {
		msg := p.gpu_error != "" ? p.gpu_error : "No atlas yet. Tag an entity and save a note to build the story graph."
		mw, mh := gx.measure_text(g, .UI, msg)
		cx := g.width / 2 - mw / 2
		cy := g.height / 2 - mh / 2
		gx.fill_round(g, cx - 14, cy - 9, mw + 28, mh + 18, 8, 0x0c1312)
		gx.draw_text(g, .UI, msg, cx, cy, TEXT_MUTED)
		return
	}
	if !p.show_labels && p.hover < 0 && p.selected < 0 do return
	draw := s.draw[p.space]
	// candidates: hovered and selected first, then structure and entities by degree
	Cand :: struct {
		i:   int,
		pri: f32,
	}
	cands := make([dynamic]Cand, 0, 256, context.temp_allocator)
	for nd, i in s.nodes {
		pri: f32
		role := sc.node_role(nd)
		switch {
		case i32(i) == p.selected: pri = 1e9
		case i32(i) == p.hover:    pri = 1e8
		case !p.show_labels:       continue
		case role == .Document:    pri = 1e6
		case role == .Entity:      pri = 1e5 + f32(nd.degree)
		case role == .Chapter:     pri = 5e4 + f32(nd.degree)
		case:                      continue
		}
		append(&cands, Cand{i, pri})
	}
	// partial selection of the top LABEL_CAP by priority
	for k in 0 ..< min(len(cands), LABEL_CAP) {
		m := k
		for j in k + 1 ..< len(cands) do if cands[j].pri > cands[m].pri do m = j
		cands[k], cands[m] = cands[m], cands[k]
	}
	placed := make([dynamic]Label_Rect, 0, LABEL_CAP, context.temp_allocator)
	for c in cands[:min(len(cands), LABEL_CAP)] {
		x, y, z, ok := graph_project(p, draw[c.i])
		if !ok do continue
		label := sc.scene_label(s, c.i)
		if len(label) == 0 do continue
		if len(label) > 48 do label = label[:48]
		role := gx.Font_Role.UI_Small
		if c.pri >= 1e8 do role = .UI_Bold
		tw, th := gx.measure_text(g, role, label)
		r_px := graph_node_px(p, s.nodes[c.i].radius, z, draw[c.i])
		lx := x / scale + r_px / scale + 5
		ly := y / scale - th / 2 - 2
		rect := Label_Rect{lx - 5, ly - 2, tw + 10, th + 4}
		if rect.x + rect.w > g.width || rect.y < 0 || rect.y + rect.h > g.height do continue
		clash := false
		for q in placed {
			if rect.x < q.x + q.w && q.x < rect.x + rect.w && rect.y < q.y + q.h && q.y < rect.y + rect.h {
				clash = true
				break
			}
		}
		if clash && c.pri < 1e8 do continue
		append(&placed, rect)
		col := lighten(sc.node_color(&s.palette, s.nodes[c.i].kind, s.nodes[c.i].faction), 0.45)
		bg: u32 = c.pri >= 1e9 ? 0x2a1d08 : 0x0d1514
		gx.fill_round(g, rect.x, rect.y, rect.w, rect.h, 5, bg)
		if c.pri >= 1e9 do gx.stroke_round(g, rect.x, rect.y, rect.w, rect.h, 5, 1, 0xf59a06)
		else if c.pri >= 1e8 do gx.stroke_round(g, rect.x, rect.y, rect.w, rect.h, 5, 1, 0x05e3be)
		gx.draw_text(g, role, label, lx, ly, c.pri >= 1e8 ? 0xf3f6f5 : col)
	}
}

// click: select (and inspect); double-click: open the source in the editor
graph_activate :: proc(a: ^App, hit: i32, open: bool) {
	p := &a.graph
	p.selected = hit
	win.InvalidateRect(p.canvas, nil, false)
	if hit >= 0 do inspect_scene_node(a, int(hit), open)
	invalidate(a)
}
