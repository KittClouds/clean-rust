// On foot, with chalk and a map: always to the nearest cell that was seen through a door but never entered, by the shortest known way.
package labyrinthia2

import old "../../labyrinthia/src"

// Moves until the door is reached. entered and near hold one number for each cell, queue too.
map_maker :: proc "contextless" (wire: []u32, entered: []bool, near, queue: []i32, start, door: int, dice: ^old.Dice) -> int {
	for &v in entered {v = false}
	entered[start] = true
	cell, moves := start, 0
	for cell != door {
		for &v in near {v = -1}
		near[cell], queue[0] = 0, i32(cell)
		first, last := 0, 1
		reach: i32 = -1
		found, chosen := 0, 0
		search: for first < last {
			c := int(queue[first])
			first += 1
			if reach >= 0 && near[c] >= reach {break}
			for to in wire[4 * c:][:4] {
				there := int(to >> 2)
				if near[there] >= 0 {continue}
				near[there] = near[c] + 1
				if entered[there] {
					queue[last] = i32(there)
					last += 1
				} else {
					reach = near[there]
					found += 1
					if old.below(dice, found) == 0 {chosen = there} // each of the nearest with the same chance
				}
			}
		}
		if found == 0 {return -1}
		moves += int(reach)
		cell = chosen
		entered[cell] = true
	}
	return moves
}

// No walker of any kind does better than this on average, in halves of a move: if the door can be in every cell but the first, the first
// new cell is entered after one move at the earliest, the second after two, and so on.
best_on_foot_twice :: proc "contextless" (cells: int) -> int {return cells}
