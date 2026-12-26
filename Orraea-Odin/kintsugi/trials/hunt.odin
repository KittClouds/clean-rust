// Looks for a design: hunt PICTURE CLAY GOLD FRAME HOLE BLOCK SEED WRONG LOOKS RNG. The designs in src/found.odin came from here.
package main

import k "../src"
import "core:fmt"
import "core:os"
import "core:strconv"

main :: proc() {
	if len(os.args) != 11 { os.exit(2) }
	n: [9]int
	for &v, i in n { v, _ = strconv.parse_int(os.args[i + 2]) }
	rows := k.SQUARE
	switch os.args[1] {
	case "cup":
		rows = k.CUP
	case "cup+":
		rows = k.CUP_FRAMED
	case "bowl":
		rows = k.BOWL
	case "bowl+":
		rows = k.BOWL_FRAMED
	}
	d := new(k.Design)
	if !k.draw(d, rows, {n[0], n[1], n[2]}, u64(n[8])) { os.exit(2) }
	found, used := k.hunt(d, {hole = n[3], block = n[4], seed = n[5] != 0}, n[6], n[7])
	fmt.println(os.args[1:], "FOUND" if found else "not found", "looks", used, "seed", d.seed % k.WIDE - 1, d.seed / k.WIDE - 1)
	if found {
		for y in 0 ..< d.picture.h {
			fmt.print("\t\"")
			for x in 0 ..< d.picture.w { c := d.picture.cells[k.at(x, y)]; fmt.printf("%c", rune('.') if c == 0 else rune(c + 64)) }
			fmt.println("\",")
		}
	}
}
