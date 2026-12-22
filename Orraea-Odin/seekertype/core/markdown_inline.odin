package seeker_core

// Inline Markdown <-> (visible text, per-byte style, per-byte link).
//
// Supported natively: **strong**, *em* / _em_, ~~strike~~, `code`, <u>underline</u>,
// [text](url) and backslash escapes. Anything else (images, other inline HTML,
// autolinks, footnote references) makes the whole block Raw so its source survives.

import "core:strings"

@(private)
Delim :: struct {
	ch:        u8,
	out_pos:   int, // index of the first delimiter byte in the scratch output
	count:     int, // original run length
	remaining: int,
	left_used: int, // consumed from the left end (closers)
	can_open:  bool,
	can_close: bool,
}

Inline_Scratch :: struct {
	text:    [dynamic]u8,
	style:   [dynamic]Style,
	link:    [dynamic]u16,
	deleted: [dynamic]bool,
	delims:  [dynamic]Delim,
}

inline_scratch_destroy :: proc(s: ^Inline_Scratch) {
	delete(s.text)
	delete(s.style)
	delete(s.link)
	delete(s.deleted)
	delete(s.delims)
}

@(private)
is_space :: #force_inline proc "contextless" (c: u8) -> bool {
	return c == ' ' || c == '\t' || c == '\n' || c == '\r'
}

@(private)
is_punct :: proc "contextless" (c: u8) -> bool {
	switch c {
	case '!' ..= '/', ':' ..= '@', '[' ..= '`', '{' ..= '~':
		return true
	}
	return false
}

// Returns false if the source uses inline syntax this editor does not model natively.
inline_supported :: proc(src: string) -> bool {
	for i := 0; i < len(src); i += 1 {
		c := src[i]
		switch c {
		case '\\':
			i += 1
		case '`':
			// skip code spans entirely: anything is allowed inside
			n := 0
			for i + n < len(src) && src[i + n] == '`' do n += 1
			j := i + n
			found := false
			for j < len(src) {
				if src[j] == '`' {
					m := 0
					for j + m < len(src) && src[j + m] == '`' do m += 1
					if m == n {
						found = true
						i = j + m - 1
						break
					}
					j += m
				} else {
					j += 1
				}
			}
			if !found do i += n - 1
		case '!':
			if i + 1 < len(src) && src[i + 1] == '[' do return false
		case '<':
			rest := src[i:]
			if strings.has_prefix(rest, "<u>") || strings.has_prefix(rest, "</u>") {
				continue
			}
			if i + 1 < len(src) {
				n := src[i + 1]
				if (n >= 'a' && n <= 'z') || (n >= 'A' && n <= 'Z') || n == '/' || n == '!' do return false
			}
		case '[':
			if i + 1 < len(src) && src[i + 1] == '^' do return false
		}
	}
	return true
}

// Finds "[text](url)" starting at src[i] == '['. Returns the index of ']' and the
// index one past ')' plus the url slice.
@(private)
match_link :: proc(src: string, i: int) -> (close_bracket: int, end: int, url: string, ok: bool) {
	depth := 0
	j := i
	for j < len(src) {
		c := src[j]
		if c == '\\' {
			j += 2
			continue
		}
		if c == '`' {
			// code spans inside link text are allowed; skip them
			n := 0
			for j + n < len(src) && src[j + n] == '`' do n += 1
			k := strings.index(src[j + n:], src[j:j + n])
			if k < 0 do return
			j = j + n + k + n
			continue
		}
		if c == '[' do depth += 1
		if c == ']' {
			depth -= 1
			if depth == 0 do break
		}
		if c == '\n' && j + 1 < len(src) && src[j + 1] == '\n' do return
		j += 1
	}
	if j >= len(src) || j + 1 >= len(src) || src[j + 1] != '(' do return
	k := j + 2
	paren := 1
	for k < len(src) {
		c := src[k]
		if c == '\\' {
			k += 2
			continue
		}
		if c == '(' do paren += 1
		if c == ')' {
			paren -= 1
			if paren == 0 do break
		}
		if c == '\n' do return
		k += 1
	}
	if k >= len(src) do return
	return j, k + 1, src[j + 2:k], true
}

@(private)
scratch_push :: proc(s: ^Inline_Scratch, c: u8, st: Style, link: u16) {
	append(&s.text, c)
	append(&s.style, st)
	append(&s.link, link)
	append(&s.deleted, false)
}

// Parse inline Markdown into the block's visible text (appended).
inline_parse_into :: proc(doc: ^Document, b: ^Block, src: string, s: ^Inline_Scratch) {
	clear(&s.text)
	clear(&s.style)
	clear(&s.link)
	clear(&s.deleted)
	clear(&s.delims)

	base: Style
	link: u16
	link_close := -1 // index of the ']' that ends the current link text
	link_end := -1

	i := 0
	for i < len(src) {
		if i == link_close {
			link = 0
			i = link_end
			link_close = -1
			continue
		}
		c := src[i]
		switch {
		case c == '\\' && i + 1 < len(src) && is_punct(src[i + 1]):
			scratch_push(s, src[i + 1], base, link)
			i += 2
		case c == '`':
			n := 0
			for i + n < len(src) && src[i + n] == '`' do n += 1
			fence := src[i:i + n]
			k := -1
			j := i + n
			for j < len(src) {
				if src[j] == '`' {
					m := 0
					for j + m < len(src) && src[j + m] == '`' do m += 1
					if m == n {
						k = j
						break
					}
					j += m
				} else {
					j += 1
				}
			}
			if k < 0 {
				for _ in 0 ..< n do scratch_push(s, '`', base, link)
				i += n
				_ = fence
				continue
			}
			inner := src[i + n:k]
			if len(inner) >= 2 && inner[0] == ' ' && inner[len(inner) - 1] == ' ' && strings.trim_space(inner) != "" {
				inner = inner[1:len(inner) - 1]
			}
			for x in 0 ..< len(inner) do scratch_push(s, inner[x], base + {.Code}, link)
			i = k + n
		case c == '<' && strings.has_prefix(src[i:], "<u>"):
			base += {.Underline}
			i += 3
		case c == '<' && strings.has_prefix(src[i:], "</u>"):
			base -= {.Underline}
			i += 4
		case c == '[' && link == 0:
			cb, end, url, ok := match_link(src, i)
			if ok {
				link = document_intern_link(doc, url)
				link_close = cb
				link_end = end
				i += 1
			} else {
				scratch_push(s, '[', base, link)
				i += 1
			}
		case c == '*' || c == '_' || (c == '~' && i + 1 < len(src) && src[i + 1] == '~'):
			n := 0
			for i + n < len(src) && src[i + n] == c do n += 1
			prev: u8 = ' '
			if i > 0 do prev = src[i - 1]
			next: u8 = ' '
			if i + n < len(src) do next = src[i + n]
			left := !is_space(next) && (!is_punct(next) || is_space(prev) || is_punct(prev))
			right := !is_space(prev) && (!is_punct(prev) || is_space(next) || is_punct(next))
			d := Delim{ch = c, out_pos = len(s.text), count = n, remaining = n}
			switch c {
			case '_':
				d.can_open = left && (!right || is_punct(prev))
				d.can_close = right && (!left || is_punct(next))
			case '~':
				d.can_open = left && n == 2
				d.can_close = right && n == 2
			case:
				d.can_open = left
				d.can_close = right
			}
			for _ in 0 ..< n do scratch_push(s, c, base, link)
			append(&s.delims, d)
			i += n
		case:
			scratch_push(s, c, base, link)
			i += 1
		}
	}

	// Resolve emphasis: closers left to right against the nearest compatible opener.
	for ci in 0 ..< len(s.delims) {
		closer := &s.delims[ci]
		for closer.can_close && closer.remaining > 0 {
			oi := -1
			for k := ci - 1; k >= 0; k -= 1 {
				o := &s.delims[k]
				if o.ch == closer.ch && o.can_open && o.remaining > 0 {
					// rule of 3 for both-flanking runs
					if (o.can_close || closer.can_open) && o.ch != '~' &&
					   (o.count + closer.count) % 3 == 0 && !(o.count % 3 == 0 && closer.count % 3 == 0) {
						continue
					}
					oi = k
					break
				}
			}
			if oi < 0 do break
			opener := &s.delims[oi]
			use := 1
			flag := Style_Flag.Italic
			if closer.ch == '~' {
				use = 2
				flag = .Strike
			} else if opener.remaining >= 2 && closer.remaining >= 2 {
				use = 2
				flag = .Bold
			}
			// opener consumes from its right end, closer from its left end
			o_end := opener.out_pos + opener.remaining
			o_start := o_end - use
			c_start := closer.out_pos + closer.left_used
			c_end := c_start + use
			for x in o_start ..< o_end do s.deleted[x] = true
			for x in c_start ..< c_end do s.deleted[x] = true
			for x in o_end ..< c_start do s.style[x] += {flag}
			opener.remaining -= use
			closer.remaining -= use
			closer.left_used += use
			// delimiters strictly between opener and closer can no longer match
			for k in oi + 1 ..< ci {
				s.delims[k].can_open = false
				s.delims[k].can_close = false
			}
		}
	}

	for x in 0 ..< len(s.text) {
		if s.deleted[x] do continue
		append(&b.text, s.text[x])
		append(&b.style, s.style[x])
		append(&b.link, s.link[x])
	}
}

// ---------------------------------------------------------------------------------
// Export

EMPHASIS :: Style{.Bold, .Italic, .Strike, .Underline}

@(private)
effective_style :: proc(b: ^Block, i: int) -> Style {
	st := b.style[i]
	if .Code in st do return st
	if !is_space(b.text[i]) do return st
	// whitespace at the edge of a run is moved outside the emphasis markers
	prev: Style
	next: Style
	has_prev, has_next := false, false
	for k := i - 1; k >= 0; k -= 1 {
		if !is_space(b.text[k]) {
			prev = b.style[k]
			has_prev = true
			break
		}
	}
	for k := i + 1; k < len(b.text); k += 1 {
		if !is_space(b.text[k]) {
			next = b.style[k]
			has_next = true
			break
		}
	}
	keep := st & EMPHASIS
	if has_prev do keep &= prev
	else do keep = {}
	if has_next do keep &= next
	else do keep = {}
	return (st - EMPHASIS) + keep
}

@(private)
marker_open :: proc(sb: ^strings.Builder, f: Style_Flag) {
	switch f {
	case .Bold:      strings.write_string(sb, "**")
	case .Italic:    strings.write_string(sb, "*")
	case .Strike:    strings.write_string(sb, "~~")
	case .Underline: strings.write_string(sb, "<u>")
	case .Code:
	}
}

@(private)
marker_close :: proc(sb: ^strings.Builder, f: Style_Flag) {
	switch f {
	case .Bold:      strings.write_string(sb, "**")
	case .Italic:    strings.write_string(sb, "*")
	case .Strike:    strings.write_string(sb, "~~")
	case .Underline: strings.write_string(sb, "</u>")
	case .Code:
	}
}

Source_Seg :: struct {
	vis: u32, // visible offset where this segment starts
	src: u32, // absolute source offset of that visible byte
}

// Serializes a block's inline content. If segs != nil, appends (visible, source)
// anchor pairs so source offsets can be projected back to visible offsets.
inline_export :: proc(doc: ^Document, b: ^Block, sb: ^strings.Builder, segs: ^[dynamic]Source_Seg, line_prefix: string) {
	ORDER :: [4]Style_Flag{.Underline, .Strike, .Bold, .Italic}
	stack: [4]Style_Flag
	depth := 0
	cur_link: u16 = 0
	n := len(b.text)
	i := 0
	line_start := true
	for i < n {
		st := effective_style(b, i)
		lk := b.link[i]
		want := st & EMPHASIS
		// link boundary: close everything
		if lk != cur_link {
			for depth > 0 {
				depth -= 1
				marker_close(sb, stack[depth])
			}
			if cur_link != 0 {
				strings.write_string(sb, "](")
				strings.write_string(sb, document_link_url(doc, cur_link))
				strings.write_string(sb, ")")
			}
			if lk != 0 do strings.write_byte(sb, '[')
			cur_link = lk
		}
		// close flags no longer wanted (and everything above them)
		for k in 0 ..< depth {
			if stack[k] not_in want {
				for depth > k {
					depth -= 1
					marker_close(sb, stack[depth])
				}
				break
			}
		}
		// open newly wanted flags in canonical order
		for f in ORDER {
			if f not_in want do continue
			open := false
			for k in 0 ..< depth do if stack[k] == f do open = true
			if !open {
				marker_open(sb, f)
				stack[depth] = f
				depth += 1
			}
		}
		if .Code in st {
			// a code span: emit the whole run raw inside a long-enough fence
			j := i
			longest, run := 0, 0
			for j < n && (.Code in b.style[j]) && b.link[j] == lk && (b.style[j] & EMPHASIS) == (b.style[i] & EMPHASIS) {
				if b.text[j] == '`' {
					run += 1
					longest = max(longest, run)
				} else {
					run = 0
				}
				j += 1
			}
			fence := longest + 1
			for _ in 0 ..< fence do strings.write_byte(sb, '`')
			pad := b.text[i] == '`' || b.text[j - 1] == '`'
			if pad do strings.write_byte(sb, ' ')
			if segs != nil do append(segs, Source_Seg{u32(i), u32(strings.builder_len(sb^))})
			strings.write_string(sb, string(b.text[i:j]))
			if pad do strings.write_byte(sb, ' ')
			for _ in 0 ..< fence do strings.write_byte(sb, '`')
			i = j
			line_start = false
			continue
		}
		c := b.text[i]
		if segs != nil do append(segs, Source_Seg{u32(i), u32(strings.builder_len(sb^))})
		if c == '\n' {
			strings.write_byte(sb, '\n')
			strings.write_string(sb, line_prefix)
			line_start = true
			i += 1
			continue
		}
		needs_escape := false
		switch c {
		case '\\', '*', '`', '[', ']':
			needs_escape = true
		case '_':
			prev_word := i > 0 && is_word_byte(b.text[i - 1])
			next_word := i + 1 < n && is_word_byte(b.text[i + 1])
			needs_escape = !(prev_word && next_word)
		case '~':
			needs_escape = (i + 1 < n && b.text[i + 1] == '~') || (i > 0 && b.text[i - 1] == '~')
		case '<':
			if i + 1 < n {
				x := b.text[i + 1]
				needs_escape = (x >= 'a' && x <= 'z') || (x >= 'A' && x <= 'Z') || x == '/' || x == '!'
			}
		case '#', '>', '+', '-', '=':
			needs_escape = line_start
		case '0' ..= '9':
			if line_start {
				j := i
				for j < n && b.text[j] >= '0' && b.text[j] <= '9' do j += 1
				if j < n && (b.text[j] == '.' || b.text[j] == ')') {
					strings.write_string(sb, string(b.text[i:j]))
					strings.write_byte(sb, '\\')
					strings.write_byte(sb, b.text[j])
					if segs != nil do append(segs, Source_Seg{u32(j), u32(strings.builder_len(sb^) - 1)})
					i = j + 1
					line_start = false
					continue
				}
			}
		}
		if needs_escape {
			strings.write_byte(sb, '\\')
			if segs != nil do segs[len(segs) - 1].src += 1
		}
		strings.write_byte(sb, c)
		line_start = false
		i += 1
	}
	for depth > 0 {
		depth -= 1
		marker_close(sb, stack[depth])
	}
	if cur_link != 0 {
		strings.write_string(sb, "](")
		strings.write_string(sb, document_link_url(doc, cur_link))
		strings.write_string(sb, ")")
	}
}
