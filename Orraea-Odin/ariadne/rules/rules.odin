// The rules as text, and what turns them into the words of a body.
package rules

import ar "../src"
import "core:strconv"
import "core:strings"

HEALER :: #load("healer.rule", string)
HASTY :: #load("hasty.rule", string)
MAD :: #load("mad.rule", string)
CANCER :: #load("cancer.rule", string)

// `name = r4` gives a name, `label:` marks a place to jump to. The list of neighbours is put behind the program,
// and the distances start as far. Uses the
// temporary allocator.
assemble :: proc(text: string) -> (body: ar.Body, size: int) {
	names := make(map[string]string, context.temp_allocator)
	labels := make(map[string]int, context.temp_allocator)
	lines := make([dynamic]string, context.temp_allocator)
	rest := text
	for raw in strings.split_lines_iterator(&rest) {
		s := raw
		if k := strings.index_byte(s, '#'); k >= 0 {s = s[:k]}
		s = strings.trim_space(s)
		if k := strings.index_byte(s, '='); k >= 0 {
			names[strings.trim_space(s[:k])] = strings.trim_space(s[k + 1:])
			continue
		}
		if k := strings.index_byte(s, ':'); k >= 0 {
			labels[s[:k]] = len(lines)
			s = strings.trim_space(s[k + 1:])
		}
		if s != "" {append(&lines, s)}
	}
	assert(len(lines) <= ar.LIST, "the rule is too long")
	number :: proc(names: map[string]string, word: string) -> int {
		s := names[word] or_else word
		if s[0] == 'r' {s = s[1:]}
		n, ok := strconv.parse_int(s, 10)
		assert(ok, "not a number or a name")
		return n
	}
	for line, at in lines {
		words := strings.fields(line, context.temp_allocator)
		found := false
		for op in ar.Op {
			if name_of(op) != words[0] {continue}
			found = true
			v := int(op) << 12
			if op != .Rest {v |= number(names, words[1]) << 8}
			#partial switch op {
			case .Rest, .Look, .Turn:
			case .Set, .Inc: v |= number(names, words[2]) & 255
			case .Jz, .Jnz:
				to, ok := labels[words[2]]
				assert(ok, "no such label")
				assert(abs(to - at - 1) < 128, "too far to jump")
				v |= (to - at - 1) & 255
			case: v |= number(names, words[2]) << 4 | number(names, words[3])
			}
			body[at] = u16(v)
		}
		assert(found, "no such instruction")
	}
	for who, k in ([8]u16{0xF1, 0x11, 0x1F, 0xFF, 0x01, 0x10, 0x0F, 0xF0}) {body[ar.LIST + k] = who}
	if len(lines) > 0 {
		for k in ar.VALUES ..< ar.AGE {body[k] = ar.FAR + 1}
	}
	return body, len(lines)
}

@(private)
name_of :: proc(op: ar.Op) -> string {
	NAMES := [ar.Op]string{.Rest = "rest", .Set = "set", .Inc = "inc", .Get = "get", .Put = "put", .Look = "look", .Turn = "turn", .Add = "add", .Sub = "sub", .And = "and", .Or = "or", .Xor = "xor", .Shr = "shr", .Less = "less", .Jz = "jz", .Jnz = "jnz"}
	return NAMES[op]
}
