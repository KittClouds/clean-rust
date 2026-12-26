// What is written into the cells: the healing rule, the list of cells to ask, the table to compute with, the values.
package theseus

import "core:strconv"
import "core:strings"

CODE :: 24 // words of instructions, four in each
ASKS :: 24 // word at which 32 bytes begin, one per cell to ask: dx in the low four bits, dy in the high
TABLE :: 28 // 64 bytes: the next value, for the own symbol + 16 * the lane of the place before
RING :: 36 // four values: time << 6 | lane << 4 | symbol, each in slot time % 4
BEFORE :: 40 // the same, as heard from the place before
AFTER :: 44

HEALER :: #load("../rules/healer.rule", string)
ONE_HAND :: #load("../rules/one-hand.rule", string) // the healing rule of theseus-a003, which mends one neighbour at a time
GREEDY :: #load("../rules/greedy.rule", string)
QUIET :: #load("../rules/quiet.rule", string)
THRIFTY :: #load("../rules/thrifty.rule", string)
BRED :: #load("../rules/bred.rule", string)
SCRIBBLER :: #load("../rules/scribbler.rule", string)

// Turns the text of a rule into instructions. `name = r4` and `name = 36` give names; `label:` marks a place to jump to.
assemble :: proc(text: string) -> (code: [CODE]u64, size: int) {
	names: map[string]string
	labels: map[string]int
	defer delete(names)
	defer delete(labels)
	Line :: struct {
		at:   int,
		text: string,
	}
	lines: [dynamic]Line
	defer delete(lines)
	rest := text
	for raw in strings.split_lines_iterator(&rest) {
		s := raw
		if k := strings.index_byte(s, '#'); k >= 0 do s = s[:k]
		s = strings.trim_space(s)
		if k := strings.index_byte(s, '='); k >= 0 {
			names[strings.trim_space(s[:k])] = strings.trim_space(s[k + 1:])
			continue
		}
		if k := strings.index_byte(s, ':'); k >= 0 {
			labels[s[:k]] = len(lines)
			s = strings.trim_space(s[k + 1:])
		}
		if s != "" do append(&lines, Line{len(lines), s})
	}
	assert(len(lines) <= 4 * CODE, "the rule is too long")
	OPS := [Op]string{.Rest = "rest", .Set = "set", .Inc = "inc", .Get = "get", .Put = "put", .Byte = "byte", .Add = "add", .Sub = "sub", .And = "and", .Or = "or", .Xor = "xor", .Shr = "shr", .Shl = "shl", .Less = "less", .Jz = "jz", .Jnz = "jnz"}
	number :: proc(names: map[string]string, word: string) -> int {
		s := names[word] or_else word
		if s[0] == 'r' do s = s[1:]
		n, ok := strconv.parse_int(s, 10)
		assert(ok, "not a number or a name")
		return n
	}
	for l in lines {
		words := strings.fields(l.text)
		defer delete(words)
		found := false
		for name, op in OPS do if name == words[0] {
			found = true
			v := int(op) << 12
			if op != .Rest do v |= number(names, words[1]) << 8
			#partial switch op {
			case .Rest:
			case .Set, .Inc: v |= number(names, words[2]) & 255
			case .Jz, .Jnz:
				to, ok := labels[words[2]]
				assert(ok, "no such label")
				assert(abs(to - l.at - 1) < 128, "too far to jump")
				v |= (to - l.at - 1) & 255
			case: v |= number(names, words[2]) << 4 | number(names, words[3])
			}
			code[l.at / 4] |= u64(v) << uint(16 * (l.at % 4))
		}
		assert(found, "no such instruction")
	}
	return code, len(lines)
}

// The 32 cells every cell asks: the 31 of theseus-a001 and one more.
PATTERN :: "###.....#/##.....##/###...###/..#######/....#..../...#...../..#.#..../...##..../#.###...."

ask_list :: proc() -> (words: [4]u64) {
	n := uint(0)
	put :: proc(words: ^[4]u64, n: ^uint, x, y: int) {
		words[n^ / 8] |= u64(u8((x & 15) | (y & 15) << 4)) << (8 * (n^ % 8))
		n^ += 1
	}
	x, y := -4, -4
	for c in PATTERN {
		if c == '/' {
			x, y = -4, y + 1
			continue
		}
		if c == '#' do put(&words, &n, x, y)
		x += 1
	}
	put(&words, &n, EXTRA.x, EXTRA.y)
	assert(n == 32)
	return
}

EXTRA :: [2]int{1, 2}

BLANK :: 15 // a place of the queue
SINK :: 14 // swallows what reaches it

// Multiplies the decimal number on the line by m (2 or 3) for each token that passes. A token is lane 1 to 3: one more than the
// carry it brings. Digits pass it on with their own carry, blank places pass it on unchanged, the sink swallows it. When the
// last token has passed, nothing changes any more: the answer stands on the line.
multiply_table :: proc(m: int) -> (table: [64]u8) {
	for at in 0 ..< 64 {
		symbol, token := at & 15, at >> 4
		out := symbol
		switch {
		case symbol == BLANK: out |= token << 4
		case symbol == SINK || token == 0 || symbol > 9:
		case:
			whole := m * symbol + token - 1
			out = whole % 10 | (whole / 10 + 1) << 4
		}
		table[at] = u8(out)
	}
	return
}

// The start of m ^ n: an empty place, n tokens, the number 1 with room for `digits` digits, a sink.
start_line :: proc(n, digits: int, allocator := context.allocator) -> []u8 {
	line := make([]u8, n + digits + 2, allocator)
	line[0] = BLANK
	for i in 1 ..= n do line[i] = BLANK | 1 << 4
	line[n + 1] = 1
	line[n + digits + 1] = SINK
	return line
}

// Everything about a healthy cell that does not change: the first 36 words.
make_dna :: proc(rule: string, table: [64]u8) -> (dna: [RING]u64) {
	code, _ := assemble(rule)
	copy(dna[:CODE], code[:])
	asks := ask_list()
	copy(dna[ASKS:], asks[:])
	for v, k in table do dna[TABLE + k / 8] |= u64(v) << uint(8 * (k % 8))
	return
}
