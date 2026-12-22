package seeker_core

import "core:mem"
import "core:strings"

document_init :: proc(doc: ^Document, allocator := context.allocator) {
	doc.allocator = allocator
	doc.blocks = make([dynamic]Block, 0, 16, allocator)
	doc.links = make([dynamic]string, 0, 4, allocator)
	doc.next_id = 1
	doc.revision = 1
}

document_destroy :: proc(doc: ^Document) {
	for &b in doc.blocks do block_free(&b)
	delete(doc.blocks)
	for l in doc.links do delete(l, doc.allocator)
	delete(doc.links)
	doc^ = {}
}

document_clear :: proc(doc: ^Document) {
	for &b in doc.blocks do block_free(&b)
	clear(&doc.blocks)
	for l in doc.links do delete(l, doc.allocator)
	clear(&doc.links)
}

block_make :: proc(doc: ^Document, kind: Block_Kind) -> Block {
	b := Block{
		id   = doc.next_id,
		kind = kind,
	}
	doc.next_id += 1
	b.text = make([dynamic]u8, 0, 0, doc.allocator)
	b.style = make([dynamic]Style, 0, 0, doc.allocator)
	b.link = make([dynamic]u16, 0, 0, doc.allocator)
	b.lang = make([dynamic]u8, 0, 0, doc.allocator)
	if kind == .Heading do b.level = 1
	if kind == .Ordered do b.ordinal = 1
	return b
}

block_free :: proc(b: ^Block) {
	delete(b.text)
	delete(b.style)
	delete(b.link)
	delete(b.lang)
	b^ = {}
}

// Deep copy with a fresh id unless keep_id.
block_clone :: proc(doc: ^Document, src: ^Block, keep_id: bool) -> Block {
	b := src^
	if !keep_id {
		b.id = doc.next_id
		doc.next_id += 1
	}
	b.text = make([dynamic]u8, len(src.text), len(src.text), doc.allocator)
	copy(b.text[:], src.text[:])
	b.style = make([dynamic]Style, len(src.style), len(src.style), doc.allocator)
	copy(b.style[:], src.style[:])
	b.link = make([dynamic]u16, len(src.link), len(src.link), doc.allocator)
	copy(b.link[:], src.link[:])
	b.lang = make([dynamic]u8, len(src.lang), len(src.lang), doc.allocator)
	copy(b.lang[:], src.lang[:])
	return b
}

document_insert_block :: proc(doc: ^Document, index: int, b: Block) {
	inject_at(&doc.blocks, index, b)
}

document_remove_block :: proc(doc: ^Document, index: int) {
	block_free(&doc.blocks[index])
	ordered_remove(&doc.blocks, index)
}

document_find_block :: proc(doc: ^Document, id: Block_Id) -> int {
	for b, i in doc.blocks do if b.id == id do return i
	return -1
}

document_intern_link :: proc(doc: ^Document, url: string) -> u16 {
	for l, i in doc.links do if l == url do return u16(i + 1)
	if len(doc.links) >= 0xFFFE do return 0
	append(&doc.links, strings.clone(url, doc.allocator))
	return u16(len(doc.links))
}

document_link_url :: proc(doc: ^Document, id: u16) -> string {
	if id == 0 || int(id) > len(doc.links) do return ""
	return doc.links[id - 1]
}

// Splice text into a block with a uniform style/link. Offsets are UTF-8 byte offsets.
block_insert :: proc(b: ^Block, off: int, s: string, style: Style, link: u16) {
	n := len(s)
	if n == 0 do return
	old := len(b.text)
	resize(&b.text, old + n)
	resize(&b.style, old + n)
	resize(&b.link, old + n)
	copy(b.text[off + n:], b.text[off:old])
	copy(b.style[off + n:], b.style[off:old])
	copy(b.link[off + n:], b.link[off:old])
	copy(b.text[off:], s)
	for i in off ..< off + n {
		b.style[i] = style
		b.link[i] = link
	}
}

// Append the range [lo,hi) of src (text, style and link) to dst.
block_append_range :: proc(dst: ^Block, src: ^Block, lo, hi: int) {
	if hi <= lo do return
	old := len(dst.text)
	n := hi - lo
	resize(&dst.text, old + n)
	resize(&dst.style, old + n)
	resize(&dst.link, old + n)
	copy(dst.text[old:], src.text[lo:hi])
	copy(dst.style[old:], src.style[lo:hi])
	copy(dst.link[old:], src.link[lo:hi])
}

block_delete :: proc(b: ^Block, lo, hi: int) {
	if hi <= lo do return
	n := hi - lo
	old := len(b.text)
	copy(b.text[lo:], b.text[hi:old])
	copy(b.style[lo:], b.style[hi:old])
	copy(b.link[lo:], b.link[hi:old])
	resize(&b.text, old - n)
	resize(&b.style, old - n)
	resize(&b.link, old - n)
}

block_truncate :: proc(b: ^Block, n: int) {
	resize(&b.text, n)
	resize(&b.style, n)
	resize(&b.link, n)
}

block_text :: #force_inline proc(b: ^Block) -> string {
	return string(b.text[:])
}

block_set_lang :: proc(b: ^Block, lang: string) {
	resize(&b.lang, len(lang))
	copy(b.lang[:], lang)
}

// UTF-8 navigation helpers (codepoint granularity).
utf8_prev :: proc "contextless" (text: []u8, off: int) -> int {
	i := off - 1
	for i > 0 && editor_text_is_continuation(text[i]) do i -= 1
	return max(i, 0)
}

utf8_next :: proc "contextless" (text: []u8, off: int) -> int {
	i := off + 1
	for i < len(text) && editor_text_is_continuation(text[i]) do i += 1
	return min(i, len(text))
}

is_word_byte :: #force_inline proc "contextless" (c: u8) -> bool {
	return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c >= 0x80
}

word_left :: proc "contextless" (text: []u8, off: int) -> int {
	i := off
	for i > 0 && !is_word_byte(text[i - 1]) do i -= 1
	for i > 0 && is_word_byte(text[i - 1]) do i -= 1
	return i
}

word_right :: proc "contextless" (text: []u8, off: int) -> int {
	i := off
	for i < len(text) && !is_word_byte(text[i]) do i += 1
	for i < len(text) && is_word_byte(text[i]) do i += 1
	return i
}

@(private)
_unused_mem :: mem.Allocator
