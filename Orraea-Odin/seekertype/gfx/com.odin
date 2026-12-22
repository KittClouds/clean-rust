// SeekerType graphics: hand-written Direct2D / DirectWrite COM bindings (only the
// methods we call are typed; the rest are placeholders that keep vtable order exact)
// plus a small immediate-mode painter with a per-block text layout cache.
package seeker_gfx

import win "core:sys/windows"

HRESULT :: win.HRESULT
GUID :: win.GUID

SUCCEEDED :: #force_inline proc "contextless" (hr: HRESULT) -> bool {return hr >= 0}

IUnknown_VT :: struct {
	QueryInterface: proc "system" (this: rawptr, riid: ^GUID, out: ^rawptr) -> HRESULT,
	AddRef:         proc "system" (this: rawptr) -> u32,
	Release:        proc "system" (this: rawptr) -> u32,
}

com_release :: proc "contextless" (p: ^$T) {
	if p^ != nil {
		vt := (^^IUnknown_VT)(p^)^
		vt.Release(p^)
		p^ = nil
	}
}

// ---------------------------------------------------------------- Direct2D types

D2D_POINT :: struct {x, y: f32}
D2D_SIZE_U :: struct {w, h: u32}
D2D_RECT :: struct {left, top, right, bottom: f32}
D2D_ROUNDED_RECT :: struct {rect: D2D_RECT, rx, ry: f32}
D2D_COLOR :: struct {r, g, b, a: f32}
D2D_MATRIX :: struct {m11, m12, m21, m22, dx, dy: f32}

D2D_PIXEL_FORMAT :: struct {format: u32, alpha_mode: u32}

D2D_RENDER_TARGET_PROPERTIES :: struct {
	type:         u32,
	pixel_format: D2D_PIXEL_FORMAT,
	dpi_x, dpi_y: f32,
	usage:        u32,
	min_level:    u32,
}

D2D_HWND_RENDER_TARGET_PROPERTIES :: struct {
	hwnd:            win.HWND,
	pixel_size:      D2D_SIZE_U,
	present_options: u32,
}

D2D1_TEXT_ANTIALIAS_MODE_GRAYSCALE :: 2
D2D1_TEXT_ANTIALIAS_MODE_CLEARTYPE :: 1
D2D1_ANTIALIAS_MODE_PER_PRIMITIVE :: 0
D2D1_ANTIALIAS_MODE_ALIASED :: 1
D2D1_DRAW_TEXT_OPTIONS_CLIP :: 2
D2D1_DRAW_TEXT_OPTIONS_ENABLE_COLOR_FONT :: 4
D2DERR_RECREATE_TARGET :: HRESULT(-2003238900) // 0x8899000C

ID2D1Factory_VT :: struct {
	using unknown:              IUnknown_VT,
	ReloadSystemMetrics:        rawptr,
	GetDesktopDpi:              rawptr,
	CreateRectangleGeometry:    rawptr,
	CreateRoundedRectangleGeometry: rawptr,
	CreateEllipseGeometry:      rawptr,
	CreateGeometryGroup:        rawptr,
	CreateTransformedGeometry:  rawptr,
	CreatePathGeometry:         rawptr,
	CreateStrokeStyle:          rawptr,
	CreateDrawingStateBlock:    rawptr,
	CreateWicBitmapRenderTarget: rawptr,
	CreateHwndRenderTarget:     proc "system" (this: ^ID2D1Factory, props: ^D2D_RENDER_TARGET_PROPERTIES, hwnd_props: ^D2D_HWND_RENDER_TARGET_PROPERTIES, out: ^^ID2D1HwndRenderTarget) -> HRESULT,
	CreateDxgiSurfaceRenderTarget: rawptr,
	CreateDCRenderTarget:       rawptr,
}
ID2D1Factory :: struct {vt: ^ID2D1Factory_VT}

ID2D1RenderTarget_VT :: struct {
	using unknown:          IUnknown_VT,
	GetFactory:             rawptr,
	CreateBitmap:           rawptr,
	CreateBitmapFromWicBitmap: rawptr,
	CreateSharedBitmap:     rawptr,
	CreateBitmapBrush:      rawptr,
	CreateSolidColorBrush:  proc "system" (this: rawptr, color: ^D2D_COLOR, props: rawptr, out: ^^ID2D1SolidColorBrush) -> HRESULT,
	CreateGradientStopCollection: rawptr,
	CreateLinearGradientBrush: rawptr,
	CreateRadialGradientBrush: rawptr,
	CreateCompatibleRenderTarget: rawptr,
	CreateLayer:            rawptr,
	CreateMesh:             rawptr,
	DrawLine:               proc "system" (this: rawptr, p0, p1: D2D_POINT, brush: ^ID2D1SolidColorBrush, width: f32, style: rawptr),
	DrawRectangle:          proc "system" (this: rawptr, rect: ^D2D_RECT, brush: ^ID2D1SolidColorBrush, width: f32, style: rawptr),
	FillRectangle:          proc "system" (this: rawptr, rect: ^D2D_RECT, brush: ^ID2D1SolidColorBrush),
	DrawRoundedRectangle:   proc "system" (this: rawptr, rr: ^D2D_ROUNDED_RECT, brush: ^ID2D1SolidColorBrush, width: f32, style: rawptr),
	FillRoundedRectangle:   proc "system" (this: rawptr, rr: ^D2D_ROUNDED_RECT, brush: ^ID2D1SolidColorBrush),
	DrawEllipse:            rawptr,
	FillEllipse:            proc "system" (this: rawptr, e: ^[4]f32, brush: ^ID2D1SolidColorBrush),
	DrawGeometry:           rawptr,
	FillGeometry:           rawptr,
	FillMesh:               rawptr,
	FillOpacityMask:        rawptr,
	DrawBitmap:             rawptr,
	DrawText:               rawptr,
	DrawTextLayout:         proc "system" (this: rawptr, origin: D2D_POINT, layout: ^IDWriteTextLayout, brush: ^ID2D1SolidColorBrush, options: u32),
	DrawGlyphRun:           rawptr,
	SetTransform:           proc "system" (this: rawptr, m: ^D2D_MATRIX),
	GetTransform:           rawptr,
	SetAntialiasMode:       proc "system" (this: rawptr, mode: u32),
	GetAntialiasMode:       rawptr,
	SetTextAntialiasMode:   proc "system" (this: rawptr, mode: u32),
	GetTextAntialiasMode:   rawptr,
	SetTextRenderingParams: rawptr,
	GetTextRenderingParams: rawptr,
	SetTags:                rawptr,
	GetTags:                rawptr,
	PushLayer:              rawptr,
	PopLayer:               rawptr,
	Flush:                  rawptr,
	SaveDrawingState:       rawptr,
	RestoreDrawingState:    rawptr,
	PushAxisAlignedClip:    proc "system" (this: rawptr, rect: ^D2D_RECT, mode: u32),
	PopAxisAlignedClip:     proc "system" (this: rawptr),
	Clear:                  proc "system" (this: rawptr, color: ^D2D_COLOR),
	BeginDraw:              proc "system" (this: rawptr),
	EndDraw:                proc "system" (this: rawptr, tag1, tag2: ^u64) -> HRESULT,
	GetPixelFormat:         rawptr,
	SetDpi:                 proc "system" (this: rawptr, dpi_x, dpi_y: f32),
	GetDpi:                 rawptr,
	GetSize:                rawptr, // returns a struct by hidden pointer: never call
	GetPixelSize:           rawptr,
	GetMaximumBitmapSize:   rawptr,
	IsSupported:            rawptr,
	// ID2D1HwndRenderTarget
	CheckWindowState:       rawptr,
	Resize:                 proc "system" (this: rawptr, size: ^D2D_SIZE_U) -> HRESULT,
	GetHwnd:                rawptr,
}
ID2D1HwndRenderTarget :: struct {vt: ^ID2D1RenderTarget_VT}

ID2D1SolidColorBrush_VT :: struct {
	using unknown: IUnknown_VT,
	GetFactory:    rawptr,
	SetOpacity:    proc "system" (this: rawptr, a: f32),
	SetTransform:  rawptr,
	GetOpacity:    rawptr,
	GetTransform:  rawptr,
	SetColor:      proc "system" (this: rawptr, color: ^D2D_COLOR),
	GetColor:      rawptr,
}
ID2D1SolidColorBrush :: struct {vt: ^ID2D1SolidColorBrush_VT}

// ---------------------------------------------------------------- DirectWrite types

DWRITE_FONT_WEIGHT_NORMAL :: 400
DWRITE_FONT_WEIGHT_MEDIUM :: 500
DWRITE_FONT_WEIGHT_SEMIBOLD :: 600
DWRITE_FONT_WEIGHT_BOLD :: 700
DWRITE_FONT_STYLE_NORMAL :: 0
DWRITE_FONT_STYLE_ITALIC :: 2
DWRITE_FONT_STRETCH_NORMAL :: 5
DWRITE_WORD_WRAPPING_WRAP :: 0
DWRITE_WORD_WRAPPING_NO_WRAP :: 1
DWRITE_LINE_SPACING_METHOD_UNIFORM :: 1
DWRITE_TEXT_ALIGNMENT_LEADING :: 0
DWRITE_TEXT_ALIGNMENT_CENTER :: 2
DWRITE_PARAGRAPH_ALIGNMENT_NEAR :: 0
DWRITE_PARAGRAPH_ALIGNMENT_CENTER :: 2

DWRITE_TEXT_RANGE :: struct {start, length: u32}

DWRITE_TEXT_METRICS :: struct {
	left, top, width, width_incl_trailing, height, layout_width, layout_height: f32,
	max_bidi_depth, line_count: u32,
}

DWRITE_HIT_TEST_METRICS :: struct {
	text_position, length: u32,
	left, top, width, height: f32,
	bidi_level: u32,
	is_text, is_trimmed: win.BOOL,
}

DWRITE_LINE_METRICS :: struct {
	length, trailing_whitespace, newline_length: u32,
	height, baseline: f32,
	is_trimmed: win.BOOL,
}

IDWriteFactory_VT :: struct {
	using unknown:                IUnknown_VT,
	GetSystemFontCollection:      rawptr,
	CreateCustomFontCollection:   rawptr,
	RegisterFontCollectionLoader: rawptr,
	UnregisterFontCollectionLoader: rawptr,
	CreateFontFileReference:      rawptr,
	CreateCustomFontFileReference: rawptr,
	CreateFontFace:               rawptr,
	CreateRenderingParams:        rawptr,
	CreateMonitorRenderingParams: rawptr,
	CreateCustomRenderingParams:  rawptr,
	RegisterFontFileLoader:       rawptr,
	UnregisterFontFileLoader:     rawptr,
	CreateTextFormat:             proc "system" (this: rawptr, family: win.LPCWSTR, collection: rawptr, weight, style, stretch: u32, size: f32, locale: win.LPCWSTR, out: ^^IDWriteTextFormat) -> HRESULT,
	CreateTypography:             rawptr,
	GetGdiInterop:                rawptr,
	CreateTextLayout:             proc "system" (this: rawptr, text: [^]u16, length: u32, format: ^IDWriteTextFormat, max_w, max_h: f32, out: ^^IDWriteTextLayout) -> HRESULT,
	CreateGdiCompatibleTextLayout: rawptr,
	CreateEllipsisTrimmingSign:   rawptr,
	CreateTextAnalyzer:           rawptr,
	CreateNumberSubstitution:     rawptr,
	CreateGlyphRunAnalysis:       rawptr,
}
IDWriteFactory :: struct {vt: ^IDWriteFactory_VT}

// IDWriteTextFormat methods, shared as the head of IDWriteTextLayout's vtable.
IDWriteTextFormat_VT :: struct {
	using unknown:          IUnknown_VT,
	SetTextAlignment:       proc "system" (this: rawptr, a: u32) -> HRESULT,
	SetParagraphAlignment:  proc "system" (this: rawptr, a: u32) -> HRESULT,
	SetWordWrapping:        proc "system" (this: rawptr, w: u32) -> HRESULT,
	SetReadingDirection:    rawptr,
	SetFlowDirection:       rawptr,
	SetIncrementalTabStop:  rawptr,
	SetTrimming:            rawptr,
	SetLineSpacing:         proc "system" (this: rawptr, method: u32, spacing, baseline: f32) -> HRESULT,
	GetTextAlignment:       rawptr,
	GetParagraphAlignment:  rawptr,
	GetWordWrapping:        rawptr,
	GetReadingDirection:    rawptr,
	GetFlowDirection:       rawptr,
	GetIncrementalTabStop:  rawptr,
	GetTrimming:            rawptr,
	GetLineSpacing:         rawptr,
	GetFontCollection:      rawptr,
	GetFontFamilyNameLength: rawptr,
	GetFontFamilyName:      rawptr,
	GetFontWeight:          rawptr,
	GetFontStyle:           rawptr,
	GetFontStretch:         rawptr,
	GetFontSize:            rawptr,
	GetLocaleNameLength:    rawptr,
	GetLocaleName:          rawptr,
}
IDWriteTextFormat :: struct {vt: ^IDWriteTextFormat_VT}

IDWriteTextLayout_VT :: struct {
	using format:           IDWriteTextFormat_VT,
	SetMaxWidth:            proc "system" (this: rawptr, w: f32) -> HRESULT,
	SetMaxHeight:           rawptr,
	SetFontCollection:      rawptr,
	SetFontFamilyName:      proc "system" (this: rawptr, name: win.LPCWSTR, r: DWRITE_TEXT_RANGE) -> HRESULT,
	SetFontWeight:          proc "system" (this: rawptr, w: u32, r: DWRITE_TEXT_RANGE) -> HRESULT,
	SetFontStyle:           proc "system" (this: rawptr, s: u32, r: DWRITE_TEXT_RANGE) -> HRESULT,
	SetFontStretch:         rawptr,
	SetFontSize:            proc "system" (this: rawptr, size: f32, r: DWRITE_TEXT_RANGE) -> HRESULT,
	SetUnderline:           proc "system" (this: rawptr, on: win.BOOL, r: DWRITE_TEXT_RANGE) -> HRESULT,
	SetStrikethrough:       proc "system" (this: rawptr, on: win.BOOL, r: DWRITE_TEXT_RANGE) -> HRESULT,
	SetDrawingEffect:       proc "system" (this: rawptr, effect: rawptr, r: DWRITE_TEXT_RANGE) -> HRESULT,
	SetInlineObject:        rawptr,
	SetTypography:          rawptr,
	SetLocaleName:          rawptr,
	GetMaxWidth:            rawptr,
	GetMaxHeight:           rawptr,
	GetFontCollection2:     rawptr,
	GetFontFamilyNameLength2: rawptr,
	GetFontFamilyName2:     rawptr,
	GetFontWeight2:         rawptr,
	GetFontStyle2:          rawptr,
	GetFontStretch2:        rawptr,
	GetFontSize2:           rawptr,
	GetUnderline:           rawptr,
	GetStrikethrough:       rawptr,
	GetDrawingEffect:       rawptr,
	GetInlineObject:        rawptr,
	GetTypography:          rawptr,
	GetLocaleNameLength2:   rawptr,
	GetLocaleName2:         rawptr,
	Draw:                   rawptr,
	GetLineMetrics:         proc "system" (this: rawptr, metrics: [^]DWRITE_LINE_METRICS, max_count: u32, actual: ^u32) -> HRESULT,
	GetMetrics:             proc "system" (this: rawptr, m: ^DWRITE_TEXT_METRICS) -> HRESULT,
	GetOverhangMetrics:     rawptr,
	GetClusterMetrics:      rawptr,
	DetermineMinWidth:      rawptr,
	HitTestPoint:           proc "system" (this: rawptr, x, y: f32, trailing: ^win.BOOL, inside: ^win.BOOL, m: ^DWRITE_HIT_TEST_METRICS) -> HRESULT,
	HitTestTextPosition:    proc "system" (this: rawptr, pos: u32, trailing: win.BOOL, x, y: ^f32, m: ^DWRITE_HIT_TEST_METRICS) -> HRESULT,
	HitTestTextRange:       proc "system" (this: rawptr, pos, length: u32, ox, oy: f32, m: [^]DWRITE_HIT_TEST_METRICS, max_count: u32, actual: ^u32) -> HRESULT,
}
IDWriteTextLayout :: struct {vt: ^IDWriteTextLayout_VT}

IID_ID2D1Factory := GUID{0x06152247, 0x6f50, 0x465a, {0x92, 0x45, 0x11, 0x8b, 0xfd, 0x3b, 0x60, 0x07}}
IID_IDWriteFactory := GUID{0xb859ee5a, 0xd838, 0x4b5b, {0xa2, 0xe8, 0x1a, 0xdc, 0x7d, 0x93, 0xdb, 0x48}}

foreign import d2d1 "system:d2d1.lib"
foreign import dwrite "system:dwrite.lib"

@(default_calling_convention = "system")
foreign d2d1 {
	D2D1CreateFactory :: proc(factory_type: u32, riid: ^GUID, options: rawptr, out: ^rawptr) -> HRESULT ---
}

@(default_calling_convention = "system")
foreign dwrite {
	DWriteCreateFactory :: proc(factory_type: u32, riid: ^GUID, out: ^rawptr) -> HRESULT ---
}

D2D1_PRESENT_OPTIONS_IMMEDIATELY :: 2
