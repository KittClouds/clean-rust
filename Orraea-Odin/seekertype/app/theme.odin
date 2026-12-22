package main

import gx "../gfx"

// Shell palette (Phoenix shell) and editor tokens (Velotype default dark theme), 1:1.
CANVAS         :: 0x151718
SURFACE        :: 0x1a1c1d
BORDER         :: 0x303534
TEXT           :: 0xdde2e0
TEXT_MUTED     :: 0x858f8c
ACCENT         :: 0x57e2bb
ACCENT_DIM     :: 0x173b32
SIDEBAR_BG     :: 0x151918
SIDEBAR_SEL    :: 0x10332a
SIDEBAR_HOVER  :: 0x172522
SIDEBAR_TEXT   :: 0xa3b0ac

EDITOR_BG      :: 0x191919
TEXT_DEFAULT   :: 0xf0efed
TEXT_LINK      :: 0x60a5fa
BORDER_H1      :: 0xe0e0e0
TEXT_QUOTE     :: 0xd1d5db
BORDER_QUOTE   :: 0x6b7280
CODE_BG        :: 0x23272e
CODE_TEXT      :: 0xe5e7eb
CODE_LANG_BG   :: 0x343941
CODE_LANG_TEXT :: 0x9ca3af
TASK_BORDER    :: 0x71717a
TASK_CHECKED   :: 0xf0efed
TASK_CHECK     :: 0x18181b
SEPARATOR      :: 0x71717a
SELECTION      :: 0x1c3651
CURSOR         :: 0xf0efed
SCROLL_THUMB   :: 0xd1d5db
RAW_BG         :: 0x313131
NARRATION_BG   :: 0x262a33
NARRATION_WORD :: 0x34405c
AGENT_BAR      :: 0x57e2bb

CALLOUT_BORDER := [5]u32{0x94a3b4, 0x60a5fa, 0xa78bfa, 0xfb7185, 0xf87171}
CALLOUT_ALPHA  :: 0.12

TOOLBAR_BG          :: 0x091310
TOOLBAR_BORDER      :: 0x245448
TOOLBAR_TEXT        :: 0xaac1ba
TOOLBAR_TEXT_ACTIVE :: 0x78f5d3
TOOLBAR_ACTIVE_BG   :: 0x123d34
TOOLBAR_HOVER_BG    :: 0x102720
TOOLBAR_ERROR       :: 0xf48c83
PANEL_BG            :: 0x050b09

// Dimensions (DIPs)
HEADER_H            :: 44
RAIL_W              :: 6
EDITOR_PAD          :: 24
BLOCK_GAP           :: 6
BLOCK_PAD_Y         :: 4
BLOCK_PAD_X         :: 12
NEST_INDENT         :: 20
LIST_MARKER_GAP     :: 8
LIST_MARKER_W       :: 12
ORDERED_MARKER_W    :: 20
TASK_BOX            :: 14
QUOTE_BAR           :: 3
QUOTE_PAD           :: 12
CALLOUT_PAD_X       :: 14
CALLOUT_PAD_Y       :: 10
CALLOUT_RADIUS      :: 10
CALLOUT_BAR         :: 4
CODE_PAD_X          :: 12
CODE_PAD_Y          :: 8
SEPARATOR_INSET     :: 40
SEPARATOR_MARGIN    :: 10
CURSOR_W            :: 2
SCROLLBAR_W         :: 6
CENTER_SHRINK_START :: 1100
CENTER_SHRINK_END   :: 2200
CENTER_MIN_RATIO    :: 0.58
TOOLBAR_H           :: 40

TEXT_SIZE :: 17

FONT_SPECS := [gx.Font_Role]gx.Font_Spec{
	.Body     = {"Segoe UI", TEXT_SIZE, 400, 1.6},
	.H1       = {"Segoe UI", 32, 700, 1.35},
	.H2       = {"Segoe UI", 24, 700, 1.4},
	.H3       = {"Segoe UI", 20, 600, 1.45},
	.H4       = {"Segoe UI", 18, 600, 1.5},
	.H5       = {"Segoe UI", 16, 600, 1.5},
	.H6       = {"Segoe UI", 14, 600, 1.5},
	.Code     = {"Cascadia Mono", 15, 400, 1.55},
	.UI       = {"Segoe UI", 13, 400, 0},
	.UI_Small = {"Segoe UI", 12, 400, 0},
	.UI_Bold  = {"Segoe UI", 13, 600, 0},
	.UI_Mono  = {"Cascadia Mono", 12, 400, 0},
	.Icon     = {"Segoe UI Emoji", 14, 400, 0},
}

lighten :: proc "contextless" (c: u32, t: f32) -> u32 {
	r := f32((c >> 16) & 0xFF)
	g := f32((c >> 8) & 0xFF)
	b := f32(c & 0xFF)
	r += (255 - r) * t
	g += (255 - g) * t
	b += (255 - b) * t
	return u32(r) << 16 | u32(g) << 8 | u32(b)
}
