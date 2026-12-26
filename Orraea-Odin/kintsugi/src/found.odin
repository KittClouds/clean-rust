package kintsugi

// Designs found by `hunt`; the command for each is in the README. A is the first state of clay, then come those of gold, then
// those of the frame.

Found :: struct {
	name:        string,
	rows:        []string,
	states:      [3]int, // clay, gold, frame
	hole, wrong: int, // sides of the square holes and of the wrong patches that heal
	x, y:        int, // the seed
}

FOUND := [4]Found {
	{"cup4", CUP4, {3, 1, 0}, 3, 0, 2, 4},
	{"cup5", CUP5, {3, 1, 1}, 3, 1, 2, 2},
	{"cup7", CUP7, {3, 2, 2}, 4, 2, 4, 5},
	{"bowl6", BOWL6, {3, 2, 1}, 4, 1, 6, 3},
}

@(private)
CUP4 := []string{"CCDBBC", "BCDDCC", ".BBDB.", ".BBCB.", "..ADB."}
@(private)
CUP5 := []string{"EEEEEEEE", "EBBDCBCE", "ECADDCBE", "EECCDBEE", ".EBCBCE.", ".EECDCE.", "..EEEEE."}
@(private)
CUP7 := []string{"GGGFFGFG", "GABDBBBG", "FBBDDABG", "GGACDCGF", ".FBCBBG.", ".FFAEBF.", "..GGGFF."}
@(private)
BOWL6 := []string {
	"FFFFFFFFFFFFFFFFFF",
	"FACCCCCACBACBBBCAF",
	"FAABBBDBAAAAACBCCF",
	"FABCABEDABCCCBAACF",
	"FFBCCCBDCBAADBBCFF",
	".FABCAACDBBDDACAF.",
	".FFBBABBDDDDBBBFF.",
	"..FFCBCADCBBBBFF..",
	"...FFACCDDBBCFF...",
	"....FFBACDCAFF....",
	"....FABAAAABAF....",
	"....FFFFFFFFFF....",
}

// The design as it was found, ready to use.
load :: proc "contextless" (d: ^Design, f: Found) {
	d^ = {seed = at(f.x, f.y), frame = 3 if f.states[2] > 0 else 0}
	next := 1
	for n, c in f.states { d.first[c + 1] = next; d.many[c + 1] = n; next += n }
	d.picture = {w = len(f.rows[0]), h = len(f.rows), states = next - 1}
	for row, y in f.rows {
		for x in 0 ..< len(row) {
			if row[x] == '.' { continue }
			v := int(row[x] - 'A') + 1
			i := at(x, y)
			d.picture.cells[i] = u8(v)
			d.kind[i] = 1 if v < d.first[2] else 2 if v < d.first[3] else 3
			d.places[d.count] = u16(i)
			d.count += 1
		}
	}
	map_out(&d.atlas, &d.picture)
}
