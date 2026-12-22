package seeker_core

// Block-level Markdown import and export.

import "core:strings"

@(private)
Line :: struct {
	text:   string,
	indent: int, // leading columns (tab = 4)
	body:   string,
}

@(private)
make_line :: proc(s: string) -> Line {
	col := 0
	i := 0
	for i < len(s) {
		if s[i] == ' ' do col += 1
		else if s[i] == '\t' do col += 4 - col % 4
		else do break
		i += 1
	}
	return Line{text = s, indent = col, body = s[i:]}
}

@(private)
is_blank :: proc(s: string) -> bool {
	return strings.trim_space(s) == ""
}

@(private)
is_fence :: proc(l: Line) -> (marker: u8, n: int, info: string, ok: bool) {
	if l.indent > 3 || len(l.body) < 3 do return
	c := l.body[0]
	if c != '`' && c != '~' do return
	for n < len(l.body) && l.body[n] == c do n += 1
	if n < 3 do return
	info = strings.trim_space(l.body[n:])
	if c == '`' && strings.contains_rune(info, '`') do return
	return c, n, info, true
}

@(private)
is_thematic :: proc(l: Line) -> bool {
	if l.indent > 3 || len(l.body) == 0 do return false
	c := l.body[0]
	if c != '-' && c != '*' && c != '_' do return false
	n := 0
	for x in 0 ..< len(l.body) {
		ch := l.body[x]
		if ch == c do n += 1
		else if ch != ' ' && ch != '\t' do return false
	}
	return n >= 3
}

@(private)
heading_level :: proc(l: Line) -> (level: int, rest: string) {
	if l.indent > 3 do return
	n := 0
	for n < len(l.body) && l.body[n] == '#' do n += 1
	if n < 1 || n > 6 do return
	if n < len(l.body) && l.body[n] != ' ' && l.body[n] != '\t' do return
	rest = strings.trim_space(l.body[n:])
	// strip an optional closing sequence of #'s
	t := strings.trim_right(rest, "#")
	if len(t) < len(rest) && (len(t) == 0 || t[len(t) - 1] == ' ') do rest = strings.trim_space(t)
	return n, rest
}

@(private)
List_Marker :: struct {
	kind:    Block_Kind, // Bullet, Ordered or Task
	ordinal: u32,
	checked: bool,
	content: string,
	width:   int, // columns consumed by indent + marker + space
}

@(private)
list_marker :: proc(l: Line) -> (m: List_Marker, ok: bool) {
	b := l.body
	if len(b) >= 2 && (b[0] == '-' || b[0] == '*' || b[0] == '+') && (b[1] == ' ' || b[1] == '\t') {
		rest := b[2:]
		m = List_Marker{kind = .Bullet, content = rest, width = l.indent + 2}
		if len(rest) >= 3 && rest[0] == '[' && rest[2] == ']' && (rest[1] == ' ' || rest[1] == 'x' || rest[1] == 'X') &&
		   (len(rest) == 3 || rest[3] == ' ') {
			m.kind = .Task
			m.checked = rest[1] != ' '
			m.content = len(rest) > 3 ? rest[4:] : ""
		}
		return m, true
	}
	if len(b) == 1 && (b[0] == '-' || b[0] == '*' || b[0] == '+') {
		return List_Marker{kind = .Bullet, content = "", width = l.indent + 2}, true
	}
	n := 0
	val: u32 = 0
	for n < len(b) && n < 9 && b[n] >= '0' && b[n] <= '9' {
		val = val * 10 + u32(b[n] - '0')
		n += 1
	}
	if n > 0 && n < len(b) && (b[n] == '.' || b[n] == ')') {
		if n + 1 == len(b) do return List_Marker{kind = .Ordered, ordinal = val, content = "", width = l.indent + n + 2}, true
		if b[n + 1] == ' ' || b[n + 1] == '\t' {
			return List_Marker{kind = .Ordered, ordinal = val, content = b[n + 2:], width = l.indent + n + 2}, true
		}
	}
	return
}

@(private)
starts_raw :: proc(l: Line) -> bool {
	if l.indent > 3 do return false
	b := l.body
	if len(b) == 0 do return false
	if b[0] == '|' do return true
	if strings.has_prefix(b, "$$") do return true
	if strings.has_prefix(b, "[^") && strings.contains(b, "]:") do return true
	if b[0] == '<' && len(b) > 1 {
		c := b[1]
		if (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '!' || c == '/' do return true
	}
	return false
}

@(private)
callout_kind :: proc(s: string) -> (Callout_Kind, bool) {
	t := strings.trim_space(s)
	switch t {
	case "[!NOTE]":      return .Note, true
	case "[!TIP]":       return .Tip, true
	case "[!IMPORTANT]": return .Important, true
	case "[!WARNING]":   return .Warning, true
	case "[!CAUTION]":   return .Caution, true
	}
	return .Note, false
}

callout_tag :: proc(k: Callout_Kind) -> string {
	switch k {
	case .Note:      return "NOTE"
	case .Tip:       return "TIP"
	case .Important: return "IMPORTANT"
	case .Warning:   return "WARNING"
	case .Caution:   return "CAUTION"
	}
	return "NOTE"
}

@(private)
Import_State :: struct {
	doc:     ^Document,
	scratch: Inline_Scratch,
	para:    strings.Builder, // pending inline source for the current block
	raw:     strings.Builder,
}

// Adds a block whose inline source is `src`. Falls back to a Raw block when the
// inline syntax is not modelled natively, preserving the exact source text.
@(private)
emit_inline_block :: proc(st: ^Import_State, kind: Block_Kind, src: string, raw_src: string, setup: proc(b: ^Block, data: rawptr) = nil, data: rawptr = nil) {
	if !inline_supported(src) {
		b := block_make(st.doc, .Raw)
		block_insert(&b, 0, raw_src, {}, 0)
		append(&st.doc.blocks, b)
		return
	}
	b := block_make(st.doc, kind)
	if setup != nil do setup(&b, data)
	inline_parse_into(st.doc, &b, src, &st.scratch)
	append(&st.doc.blocks, b)
}

// Replaces the document content with the parsed Markdown source.
document_load_markdown :: proc(doc: ^Document, source: string) {
	document_clear(doc)
	st := Import_State{doc = doc}
	st.para = strings.builder_make(0, 256, context.temp_allocator)
	st.raw = strings.builder_make(0, 256, context.temp_allocator)
	defer inline_scratch_destroy(&st.scratch)

	src := source
	if strings.has_prefix(src, "\ufeff") do src = src[3:]

	lines := make([dynamic]string, 0, 64, context.temp_allocator)
	{
		rest := src
		for len(rest) > 0 {
			nl := strings.index_byte(rest, '\n')
			line: string
			if nl < 0 {
				line = rest
				rest = ""
			} else {
				line = rest[:nl]
				rest = rest[nl + 1:]
			}
			line = strings.trim_suffix(line, "\r")
			append(&lines, line)
		}
	}

	i := 0
	for i < len(lines) {
		l := make_line(lines[i])
		if is_blank(l.text) {
			i += 1
			continue
		}
		// fenced code
		if marker, n, info, ok := is_fence(l); ok {
			b := block_make(doc, .Code)
			block_set_lang(&b, info)
			sb := strings.builder_make(0, 128, context.temp_allocator)
			j := i + 1
			first := true
			for j < len(lines) {
				ll := make_line(lines[j])
				if m2, n2, info2, ok2 := is_fence(ll); ok2 && m2 == marker && n2 >= n && info2 == "" {
					j += 1
					break
				}
				if !first do strings.write_byte(&sb, '\n')
				// strip up to the fence's own indent
				line := lines[j]
				strip := min(l.indent, ll.indent)
				cut := 0
				col := 0
				for cut < len(line) && col < strip && (line[cut] == ' ' || line[cut] == '\t') {
					col += 1
					cut += 1
				}
				strings.write_string(&sb, line[cut:])
				first = false
				j += 1
			}
			block_insert(&b, 0, strings.to_string(sb), {}, 0)
			append(&doc.blocks, b)
			i = j
			continue
		}
		if is_thematic(l) {
			append(&doc.blocks, block_make(doc, .Separator))
			i += 1
			continue
		}
		if level, rest := heading_level(l); level > 0 {
			lv := u8(level)
			emit_inline_block(&st, .Heading, rest, l.text, proc(b: ^Block, data: rawptr) {b.level = (^u8)(data)^}, &lv)
			i += 1
			continue
		}
		if starts_raw(l) || l.indent >= 4 {
			strings.builder_reset(&st.raw)
			j := i
			for j < len(lines) && !is_blank(lines[j]) {
				if j > i do strings.write_byte(&st.raw, '\n')
				strings.write_string(&st.raw, lines[j])
				j += 1
			}
			b := block_make(doc, .Raw)
			block_insert(&b, 0, strings.to_string(st.raw), {}, 0)
			append(&doc.blocks, b)
			i = j
			continue
		}
		if l.indent <= 3 && len(l.body) > 0 && l.body[0] == '>' {
			// quote or callout: gather the quote's lines
			strings.builder_reset(&st.para)
			strings.builder_reset(&st.raw)
			j := i
			kind := Block_Kind.Quote
			ck := Callout_Kind.Note
			first := true
			for j < len(lines) {
				ll := make_line(lines[j])
				if is_blank(ll.text) || len(ll.body) == 0 || ll.body[0] != '>' do break
				content := ll.body[1:]
				if len(content) > 0 && content[0] == ' ' do content = content[1:]
				if j > i do strings.write_byte(&st.raw, '\n')
				strings.write_string(&st.raw, lines[j])
				if j == i {
					if k, ok := callout_kind(content); ok {
						kind = .Callout
						ck = k
						j += 1
						continue
					}
				}
				if !first do strings.write_byte(&st.para, '\n')
				strings.write_string(&st.para, content)
				first = false
				j += 1
			}
			ckv := ck
			emit_inline_block(&st, kind, strings.to_string(st.para), strings.to_string(st.raw), proc(b: ^Block, data: rawptr) {b.callout = (^Callout_Kind)(data)^}, &ckv)
			i = j
			continue
		}
		if m, ok := list_marker(l); ok {
			strings.builder_reset(&st.para)
			strings.builder_reset(&st.raw)
			strings.write_string(&st.para, m.content)
			strings.write_string(&st.raw, lines[i])
			j := i + 1
			for j < len(lines) {
				ll := make_line(lines[j])
				if is_blank(ll.text) do break
				if _, ok2 := list_marker(ll); ok2 do break
				if is_fence_line(ll) || is_thematic(ll) || starts_raw(ll) do break
				if hl, _ := heading_level(ll); hl > 0 do break
				if len(ll.body) > 0 && ll.body[0] == '>' do break
				strings.write_byte(&st.para, '\n')
				strings.write_string(&st.para, ll.body)
				strings.write_byte(&st.raw, '\n')
				strings.write_string(&st.raw, lines[j])
				j += 1
			}
			mv := m
			mv.width = min(l.indent / 2, 8)
			emit_inline_block(&st, m.kind, strings.to_string(st.para), strings.to_string(st.raw), proc(b: ^Block, data: rawptr) {
				mm := (^List_Marker)(data)
				b.level = u8(mm.width)
				b.ordinal = mm.ordinal
				b.checked = mm.checked
			}, &mv)
			i = j
			continue
		}
		// paragraph (with setext heading upgrade)
		strings.builder_reset(&st.para)
		strings.builder_reset(&st.raw)
		j := i
		setext := 0
		for j < len(lines) {
			ll := make_line(lines[j])
			if is_blank(ll.text) do break
			if j > i {
				if ll.indent <= 3 && len(ll.body) > 0 {
					t := strings.trim_space(ll.body)
					if strings.trim_left(t, "=") == "" {
						setext = 1
						j += 1
						break
					}
					if strings.trim_left(t, "-") == "" && len(t) >= 1 {
						setext = 2
						j += 1
						break
					}
				}
				if is_fence_line(ll) || is_thematic(ll) || starts_raw(ll) do break
				if hl, _ := heading_level(ll); hl > 0 do break
				if len(ll.body) > 0 && ll.body[0] == '>' do break
				if mk, ok2 := list_marker(ll); ok2 && (mk.kind != .Ordered || mk.ordinal == 1) && len(strings.trim_space(mk.content)) > 0 do break
				strings.write_byte(&st.para, '\n')
				strings.write_byte(&st.raw, '\n')
			}
			strings.write_string(&st.para, ll.body)
			strings.write_string(&st.raw, lines[j])
			j += 1
		}
		if setext > 0 {
			lv := u8(setext)
			emit_inline_block(&st, .Heading, strings.to_string(st.para), strings.to_string(st.raw), proc(b: ^Block, data: rawptr) {b.level = (^u8)(data)^}, &lv)
		} else {
			emit_inline_block(&st, .Paragraph, strings.to_string(st.para), strings.to_string(st.raw))
		}
		i = j
	}
	if len(doc.blocks) == 0 do append(&doc.blocks, block_make(doc, .Paragraph))
	renumber_ordered(doc)
	doc.revision += 1
}

@(private)
is_fence_line :: proc(l: Line) -> bool {
	_, _, _, ok := is_fence(l)
	return ok
}

// Ordered list numbers follow the first item of each contiguous run per level.
renumber_ordered :: proc(doc: ^Document) {
	counters: [9]u32
	active: [9]bool
	for &b in doc.blocks {
		lv := int(min(b.level, 8))
		#partial switch b.kind {
		case .Ordered:
			if !active[lv] {
				active[lv] = true
				counters[lv] = b.ordinal == 0 ? 1 : b.ordinal
			} else {
				counters[lv] += 1
			}
			b.ordinal = counters[lv]
			for k in lv + 1 ..< 9 do active[k] = false
		case .Bullet, .Task:
			active[lv] = false
			for k in lv + 1 ..< 9 do active[k] = false
		case:
			for k in 0 ..< 9 do active[k] = false
		}
	}
}

// ---------------------------------------------------------------------------------
// Export

Block_Source :: struct {
	start:     u32, // source offset of the block's first byte
	end:       u32,
	seg_start: u32, // index into Source_Map.segs
	seg_end:   u32,
	vis_len:   u32, // visible byte length of the block
}

Source_Map :: struct {
	blocks: [dynamic]Block_Source,
	segs:   [dynamic]Source_Seg,
}

source_map_destroy :: proc(m: ^Source_Map) {
	delete(m.blocks)
	delete(m.segs)
}

@(private)
is_list_kind :: #force_inline proc "contextless" (k: Block_Kind) -> bool {
	return k == .Bullet || k == .Ordered || k == .Task
}

// Serializes the document to canonical Markdown. With `m`, also records where each
// block and each visible byte landed in the output.
// persisted_only skips Provisional agent blocks: unadopted agent text never reaches disk.
// It cannot be combined with a source map (map indices follow document blocks).
document_to_markdown :: proc(doc: ^Document, sb: ^strings.Builder, m: ^Source_Map = nil, persisted_only := false) {
	assert(!(persisted_only && m != nil))
	if m != nil {
		clear(&m.blocks)
		clear(&m.segs)
	}
	segs: ^[dynamic]Source_Seg = nil
	if m != nil do segs = &m.segs
	prefix_buf: [64]u8
	emitted := 0
	prev: Block_Kind
	for bi in 0 ..< len(doc.blocks) {
		b := &doc.blocks[bi]
		if persisted_only && b.disposition == .Provisional do continue
		if emitted > 0 {
			if is_list_kind(prev) && is_list_kind(b.kind) do strings.write_byte(sb, '\n')
			else do strings.write_string(sb, "\n\n")
		}
		emitted += 1
		prev = b.kind
		bs := Block_Source{start = u32(strings.builder_len(sb^)), vis_len = u32(len(b.text))}
		if m != nil do bs.seg_start = u32(len(m.segs))
		switch b.kind {
		case .Paragraph:
			inline_export(doc, b, sb, segs, "")
		case .Heading:
			for _ in 0 ..< int(clamp(b.level, 1, 6)) do strings.write_byte(sb, '#')
			strings.write_byte(sb, ' ')
			inline_export(doc, b, sb, segs, "")
		case .Quote:
			strings.write_string(sb, "> ")
			inline_export(doc, b, sb, segs, "> ")
		case .Callout:
			strings.write_string(sb, "> [!")
			strings.write_string(sb, callout_tag(b.callout))
			strings.write_string(sb, "]\n> ")
			inline_export(doc, b, sb, segs, "> ")
		case .Bullet, .Ordered, .Task:
			ind := int(min(b.level, 8)) * 2
			for _ in 0 ..< ind do strings.write_byte(sb, ' ')
			mark_len := 2
			switch b.kind {
			case .Bullet:
				strings.write_string(sb, "- ")
			case .Task:
				strings.write_string(sb, b.checked ? "- [x] " : "- [ ] ")
			case .Ordered:
				before := strings.builder_len(sb^)
				strings.write_uint(sb, uint(b.ordinal))
				strings.write_string(sb, ". ")
				mark_len = strings.builder_len(sb^) - before
			case .Paragraph, .Heading, .Quote, .Callout, .Code, .Separator, .Raw:
			}
			n := min(ind + mark_len, len(prefix_buf))
			for x in 0 ..< n do prefix_buf[x] = ' '
			inline_export(doc, b, sb, segs, string(prefix_buf[:n]))
		case .Code:
			// fence longer than any backtick run inside
			longest, run := 0, 0
			for c in b.text {
				if c == '`' {
					run += 1
					longest = max(longest, run)
				} else {
					run = 0
				}
			}
			fence := max(3, longest + 1)
			for _ in 0 ..< fence do strings.write_byte(sb, '`')
			strings.write_string(sb, string(b.lang[:]))
			strings.write_byte(sb, '\n')
			if segs != nil do append(segs, Source_Seg{0, u32(strings.builder_len(sb^))})
			strings.write_string(sb, string(b.text[:]))
			strings.write_byte(sb, '\n')
			for _ in 0 ..< fence do strings.write_byte(sb, '`')
		case .Separator:
			strings.write_string(sb, "---")
		case .Raw:
			if segs != nil do append(segs, Source_Seg{0, u32(strings.builder_len(sb^))})
			strings.write_string(sb, string(b.text[:]))
		}
		bs.end = u32(strings.builder_len(sb^))
		if m != nil {
			bs.seg_end = u32(len(m.segs))
			append(&m.blocks, bs)
		}
	}
	strings.write_byte(sb, '\n')
}

document_to_markdown_string :: proc(doc: ^Document, allocator := context.allocator) -> string {
	sb := strings.builder_make(0, 1024, allocator)
	document_to_markdown(doc, &sb)
	return strings.to_string(sb)
}
