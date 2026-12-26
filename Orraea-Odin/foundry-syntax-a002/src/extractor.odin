package foundry_syntax_a002

import "base:runtime"
import "core:fmt"
import "core:slice"
import "core:strings"
import "core:unicode/utf8"
import fc "../../foundry-catalog-a002/src"
import ps "../../pharos-substrate/src"

@(private)
fnv1a_64 :: proc "contextless" (s: string, salt: u64 = 0) -> u64 {
	h: u64 = 14695981039346656037 ~ salt
	for i in 0 ..< len(s) {
		h ~= u64(s[i])
		h *= 1099511628211
	}
	if h == 0 do h = 1
	return h
}

@(private)
is_ident_char :: #force_inline proc "contextless" (b: u8) -> bool {
	return (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '_'
}

@(private)
is_keyword_call :: proc "contextless" (name: string) -> bool {
	switch name {
	case "if", "for", "switch", "while", "return", "sizeof", "size_of", "align_of", "len", "cap", "min", "max", "transmute", "cast", "proc", "fn", "def",
	     "match", "elif", "in", "not", "and", "or":
		return true
	}
	return false
}

// One pass over the source that knows comments from strings. Returns
//   code:   the source with comments and the insides of strings blanked (same length, same line breaks), and
//   digest: a hash that comments and spacing do not change, but anything inside a string does.
@(private)
read_code :: proc(src: string, lang: fc.Lang_Tag, alloc := context.temp_allocator) -> (code: string, digest: [32]u8) {
	n := len(src)
	m := make([]u8, n, alloc)
	copy(m, src)
	sb := strings.builder_make(0, n + n / 4 + 16, alloc)

	blank :: proc(m: []u8, from, to: int) {
		for k in from ..< to do if m[k] != '\n' do m[k] = ' '
	}
	// End of a quoted string that starts at `from` (first byte after the quote): the index after the closing quote.
	quoted_end :: proc(src: string, from: int, q: u8, one_line: bool) -> int {
		k := from
		for k < len(src) {
			if src[k] == '\\' {k += 2; continue}
			if src[k] == q do return k + 1
			if one_line && src[k] == '\n' do return k
			k += 1
		}
		return len(src)
	}
	find_end :: proc(src: string, from: int, what: string) -> int {
		k := strings.index(src[min(from, len(src)):], what)
		return len(src) if k < 0 else from + k + len(what)
	}

	slashes := lang == .Odin || lang == .Rust
	i := 0
	line_start := true
	for i < n {
		b := src[i]
		if b == '\n' {line_start = true; i += 1; continue}
		if b == ' ' || b == '\t' || b == '\r' {i += 1; continue}
		if (lang == .Python && b == '#') || (slashes && b == '/' && i + 1 < n && src[i + 1] == '/') {
			e := strings.index_byte(src[i:], '\n')
			e = n if e < 0 else i + e
			blank(m, i, e)
			i = e
			continue
		}
		if slashes && b == '/' && i + 1 < n && src[i + 1] == '*' {
			e, depth := i + 2, 1
			for e < n && depth > 0 { // both languages nest them
				if e + 1 < n && src[e] == '/' && src[e + 1] == '*' {depth += 1; e += 2} else if e + 1 < n && src[e] == '*' && src[e + 1] == '/' {depth -= 1; e += 2} else do e += 1
			}
			blank(m, i, e)
			i = e
			continue
		}
		if line_start && lang == .Python { // indentation is part of the program there
			ls := strings.last_index_byte(src[:i], '\n') + 1
			fmt.sbprintf(&sb, "\n%d ", i - ls)
		}
		line_start = false

		// strings
		inside, end := 0, 0 // first byte inside, and the index after the closing quote
		switch {
		case b == '"' && lang == .Python && strings.has_prefix(src[i:], `"""`): inside, end = i + 3, find_end(src, i + 3, `"""`)
		case b == '\'' && lang == .Python && strings.has_prefix(src[i:], `'''`): inside, end = i + 3, find_end(src, i + 3, `'''`)
		case b == '"' && (slashes || lang == .Python): inside, end = i + 1, quoted_end(src, i + 1, '"', lang != .Rust)
		case b == '\'' && (lang == .Python || lang == .Odin): inside, end = i + 1, quoted_end(src, i + 1, '\'', true)
		case b == '`' && lang == .Odin: inside, end = i + 1, find_end(src, i + 1, "`")
		case b == '\'' && lang == .Rust && i + 1 < n: // a character, or a lifetime such as 'a
			if src[i + 1] == '\\' {
				inside, end = i + 1, quoted_end(src, i + 1, '\'', true)
			} else {
				_, w := utf8.decode_rune_in_string(src[i + 1:])
				if i + 1 + w < n && src[i + 1 + w] == '\'' do inside, end = i + 1, i + w + 2
			}
		case b == 'r' && lang == .Rust && (i == 0 || !is_ident_char(src[i - 1]) || (src[i - 1] == 'b' && (i == 1 || !is_ident_char(src[i - 2])))):
			h := i + 1
			for h < n && src[h] == '#' do h += 1
			if h < n && src[h] == '"' {
				close := strings.concatenate({`"`, src[i + 1:h]}, alloc)
				inside, end = h + 1, find_end(src, h + 1, close)
			}
		}
		if end > 0 {
			strings.write_string(&sb, src[i:end])
			blank(m, inside, max(inside, end - 1))
			i = end
			continue
		}
		strings.write_byte(&sb, b)
		i += 1
		if is_ident_char(b) {
			from := i
			for i < n && is_ident_char(src[i]) do i += 1
			strings.write_string(&sb, src[from:i])
			strings.write_byte(&sb, ' ')
		}
	}
	return string(m), ps.blake3_hash(sb.buf[:])
}

syntax_snapshot_destroy :: proc(snap: ^Syntax_File_Snapshot, allocator := context.allocator) {
	if snap == nil do return
	delete(snap.rel_path, allocator)
	delete(snap.symbols, allocator)
	delete(snap.callees, allocator)
	delete(snap.calls, allocator)
	delete(snap.text, allocator)
	snap^ = {}
}

@(private)
folder_of :: proc(rel_path: string) -> string {
	k := strings.last_index_byte(rel_path, '/')
	return rel_path[:max(k, 0)]
}

syntax_extract_file :: proc(
	file_id:     fc.File_Id,
	rel_path:    string,
	lang:        fc.Lang_Tag,
	acl_mask:    u64,
	raw_src:     string,
	allocator := context.allocator,
	worktree_id: fc.Worktree_Id = 0,
) -> Syntax_File_Snapshot {
	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD(allocator.data == context.temp_allocator.data)
	snap := Syntax_File_Snapshot{
		file_id     = file_id,
		worktree_id = worktree_id,
		lang        = lang,
		acl_mask    = acl_mask,
		dir         = fnv1a_64(folder_of(rel_path), u64(worktree_id) * 0x9E3779B97F4A7C15),
		rel_path    = strings.clone(rel_path, allocator),
	}
	if lang != .Odin && lang != .Rust && lang != .Python {
		snap.ast_digest = ps.blake3_hash(transmute([]u8)raw_src)
		return snap
	}
	code: string
	code, snap.ast_digest = read_code(raw_src, lang)

	Sym :: struct {
		kind:                           Symbol_Kind,
		name, module, sig:              string,
		start, end, line, repeat:       u32,
	}
	syms := make([dynamic]Sym, 0, 32, context.temp_allocator)
	calls := make([dynamic]Extracted_Call, 0, 64, context.temp_allocator)
	callees := make([dynamic]Callee, 0, 32, context.temp_allocator)
	callee_idx := make(map[Callee]u32, 64, context.temp_allocator)
	repeats := make(map[string]u32, 32, context.temp_allocator)

	module := "root"
	line_no: u32 = 0
	n := len(code)
	for pos := 0; pos < n; {
		line_no += 1
		nl := strings.index_byte(code[pos:], '\n')
		line_end := n if nl < 0 else pos + nl
		line := code[pos:line_end]
		s := strings.trim_space(line)
		name, name_at := "", -1
		kind: Symbol_Kind
		if len(s) > 0 {
			at := pos + int(uintptr(raw_data(s)) - uintptr(raw_data(line)))
			take :: proc(s: string, at: int, prefix: string, paren: bool) -> (name: string, name_at: int) {
				if !strings.has_prefix(s, prefix) do return "", -1
				after := s[len(prefix):]
				e := strings.index_byte(after, '(') if paren else 0
				if !paren do for e < len(after) && is_ident_char(after[e]) do e += 1
				if e <= 0 do return "", -1
				return strings.trim_space(after[:e]), at + len(prefix)
			}
			switch lang {
			case .Odin:
				if strings.has_prefix(s, "package ") {
					module = strings.trim_space(s[8:])
				} else if sep := strings.index(s, " :: "); sep > 0 {
					lhs, rhs := strings.trim_space(s[:sep]), strings.trim_space(s[sep + 4:])
					if is_ident_char(lhs[0]) {
						kind = .Const
						if strings.contains(rhs, "proc") do kind = .Proc
						else if strings.has_prefix(rhs, "struct") do kind = .Struct
						else if strings.has_prefix(rhs, "enum") do kind = .Enum
						name, name_at = lhs, at
					}
				}
			case .Rust:
				kind = .Proc
				name, name_at = take(s, at, "pub fn ", true)
				if name == "" do name, name_at = take(s, at, "fn ", true)
				if name == "" {
					kind = .Struct
					name, name_at = take(s, at, "pub struct ", false)
					if name == "" do name, name_at = take(s, at, "struct ", false)
				}
				if g := strings.index_byte(name, '<'); g > 0 do name = name[:g] // `fn read<T>(` is called `read`
			case .Python:
				kind = .Proc
				name, name_at = take(s, at, "def ", true)
				if name == "" {
					kind = .Class
					name, name_at = take(s, at, "class ", false)
				}
			case .Unknown, .Markdown, .Config:
			}
			if name != "" {
				rep := repeats[name]
				repeats[name] = rep + 1
				append(&syms, Sym{kind, name, module, raw_src[at:at + len(s)], u32(pos), u32(line_end), line_no, rep})
			}

			for ci := 1; ci < len(line); ci += 1 {
				if line[ci] != '(' do continue
				st := ci
				for st > 0 && is_ident_char(line[st - 1]) do st -= 1
				if st == ci || pos + st == name_at do continue
				cname := line[st:ci]
				if is_keyword_call(cname) do continue
				c := Callee{cname, st > 0 && (line[st - 1] == '.' || line[st - 1] == ':')}
				k, known := callee_idx[c]
				if !known {
					k = u32(len(callees))
					callee_idx[c] = k
					append(&callees, c)
				}
				append(&calls, Extracted_Call{i32(len(syms)) - 1, k, u32(pos + st), u32(pos + ci)})
			}
		}
		pos = line_end + 1
	}

	// Copy what is kept into one block of text.
	size := 0
	for s in syms do size += len(s.module) + 1 + len(s.name) + len(s.sig)
	for c in callees do size += len(c.name)
	text := strings.builder_make(0, size, allocator)
	put :: proc(b: ^strings.Builder, parts: ..string) -> string {
		from := len(b.buf)
		for p in parts do append(&b.buf, p)
		return string(b.buf[from:])
	}
	sig_sb := strings.builder_make(context.temp_allocator)
	call_sb := strings.builder_make(context.temp_allocator)
	snap.symbols = make([]Extracted_Symbol, len(syms), allocator)
	for s, i in syms {
		q := put(&text, s.module, ".", s.name)
		salt := u64(file_id) * 0x9E3779B97F4A7C15
		snap.symbols[i] = Extracted_Symbol{
			stable_id      = fnv1a_64(q, salt) if s.repeat == 0 else fnv1a_64(fmt.tprintf("%s#%d", q, s.repeat), salt),
			name           = q[len(s.module) + 1:],
			qualified_name = q,
			signature      = put(&text, s.sig),
			span_start     = s.start,
			span_end       = s.end,
			line           = s.line,
			kind           = s.kind,
		}
		fmt.sbprintf(&sig_sb, "%s|%d|%s\n", q, u8(s.kind), s.sig)
	}
	snap.callees = make([]Callee, len(callees), allocator)
	for c, i in callees do snap.callees[i] = Callee{put(&text, c.name), c.dotted}
	snap.calls = slice.clone(calls[:], allocator)
	for c in calls do fmt.sbprintf(&call_sb, "%d->%s%v\n", c.caller, callees[c.callee].name, callees[c.callee].dotted)
	snap.text = string(text.buf[:])
	snap.sig_tree_digest = ps.blake3_hash(sig_sb.buf[:])
	snap.calls_digest = ps.blake3_hash(call_sb.buf[:])
	return snap
}

syntax_diff :: proc(old_snap, new_snap: ^Syntax_File_Snapshot) -> (d: Dirty_Lanes) {
	if old_snap == nil || new_snap == nil do return Dirty_Lanes{dirty_symbols = true, dirty_semantic = true, dirty_calls = true}
	d.ast_equivalent = old_snap.ast_digest == new_snap.ast_digest
	d.dirty_semantic = old_snap.sig_tree_digest != new_snap.sig_tree_digest
	d.dirty_calls = old_snap.calls_digest != new_snap.calls_digest
	d.dirty_symbols = len(old_snap.symbols) != len(new_snap.symbols)
	if !d.dirty_symbols do for s, i in old_snap.symbols do if s.stable_id != new_snap.symbols[i].stable_id {
		d.dirty_symbols = true
		break
	}
	return
}
