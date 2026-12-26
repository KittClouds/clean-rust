package seeker_tiles

import "core:strconv"
import "core:strings"

// The Map: every tile of the catalogue and who imports whom, written by tools/tile-map.py from the tiles' own files.

MAP_FILE :: #load("map.tsv", string)

Map_Group :: enum u8 {TILE, EYE, SEEKER, SEARCH, REACTION, OTHER}
MAP_GROUP_NAMES := [Map_Group]string{
	.TILE = "Tiles", .EYE = "Eye tiles", .SEEKER = "Seeker tiles", .SEARCH = "Search tiles", .REACTION = "Reactions",
	.OTHER = "Not in the catalogue",
}

Bench :: enum u8 {HEAL, TRICK, ALIVE, MAP}

Map_Node :: struct {
	name, made, folder, words: string, // in MAP_FILE
	group:      Map_Group,
	x, y:       f32, // 0 to 1
	hold:       bool, // its papers say proposed / HOLD
	bench:      Bench, // .MAP: it has none
	uses, used: int, // by the tile itself, not by its tests
}

Map_Edge :: struct {
	from, to: int, // `from` imports `to`
	tools:    bool, // only its tests or command line do
}

Map :: struct {
	date:  string,
	nodes: [dynamic]Map_Node,
	edges: [dynamic]Map_Edge,
}

map_load :: proc(m: ^Map, text := MAP_FILE) -> bool {
	map_destroy(m)
	rest := text
	for line in strings.split_lines_iterator(&rest) {
		f: [9]string
		n := 0
		cells := line
		for c in strings.split_by_byte_iterator(&cells, '\t') {
			if n < len(f) do f[n] = c
			n += 1
		}
		switch f[0] {
		case "D": m.date = f[1]
		case "N":
			node := Map_Node{name = f[1], made = f[5], folder = f[6], words = f[8], hold = f[7] == "hold", bench = bench_of(f[1])}
			switch f[2] {
			case "eye":      node.group = .EYE
			case "seeker":   node.group = .SEEKER
			case "search":   node.group = .SEARCH
			case "reaction": node.group = .REACTION
			case "other":    node.group = .OTHER
			}
			x := strconv.parse_f32(f[3]) or_return
			y := strconv.parse_f32(f[4]) or_return
			node.x, node.y = clamp(x, 0, 1), clamp(y, 0, 1)
			append(&m.nodes, node)
		case "E":
			a := strconv.parse_int(f[1]) or_return
			b := strconv.parse_int(f[2]) or_return
			if a < 0 || b < 0 || a >= len(m.nodes) || b >= len(m.nodes) do return false
			append(&m.edges, Map_Edge{a, b, f[3] == "tools"})
			if f[3] != "tools" {
				m.nodes[a].uses += 1
				m.nodes[b].used += 1
			}
		}
	}
	return len(m.nodes) > 0
}

map_destroy :: proc(m: ^Map) {
	delete(m.nodes)
	delete(m.edges)
	m^ = {}
}

@(private = "file")
bench_of :: proc(name: string) -> Bench {
	switch name {
	case "kintsugi-fano":   return .HEAL
	case "apate", "qst-v3": return .TRICK
	case "holotsugi-qst":   return .ALIVE
	}
	return .MAP
}
