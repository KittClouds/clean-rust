package main

import mi "../src"
import "core:fmt"

// The hill: made-up toys in made-up weather, new lives for every question. One habit changes at a time. The change is kept if it is
// clearly better (twice its spread), or saves a fifth of the questions and is not worse by more than a tenth of a point.
// She may ask her spare copy at most DEAR questions in a life: a first climb without this rule bought every step with more thinking.

FOOT :: mi.Manners{first = 64, pace = 128, ahead = 4, heard = 20, clearly = 48, hunches = 0, proof = 4, glance = true, recall = false, fresh = 128, dreams = 2, court = 12}
// after the first lap
HALFWAY :: mi.Manners{first = 32, pace = 128, ahead = 4, heard = 20, clearly = 24, hunches = 0, proof = 4, glance = true, recall = false, fresh = 128, dreams = 2, court = 12}
WHOLE :: HALFWAY // the second lap found nothing better. Judged with these
CLIMB_SEED :: 21_000_000
DEAR :: 700_000

climb :: proc(round: int) { // the second lap tries nearer values
	at := FOOT if round == 1 else HALFWAY
	seed := u32(CLIMB_SEED + (round - 1) * 100_000)
	{
		for habit in 0 ..< 9 {
			choices: []int
			switch habit {
			case 0: choices = {32, 96, 128} if round == 1 else {64}
			case 1: choices = {64, 192, 256} if round == 1 else {96, 192}
			case 2: choices = {2, 3, 6} if round == 1 else {3, 6}
			case 3: choices = {10, 40, 100} if round == 1 else {10, 40}
			case 4: choices = {24, 36, 64} if round == 1 else {12, 18, 30}
			case 5: choices = {0, 1} if round == 1 else {1}
			case 6: choices = {64, 96, 192} if round == 1 else {96, 192}
			case 7: choices = {1, 2, 4} if round == 1 else {1, 4}
			case 8: choices = {6, 24, 40} if round == 1 else {6, 24}
			}
			for v in choices {
				to := at
				field := [?]^int{&to.first, &to.pace, &to.ahead, &to.heard, &to.clearly, &to.hunches, &to.fresh, &to.dreams, &to.court}[habit]
				if field^ == v { continue }
				field^ = v
				if to.fresh > 0 && to.first > to.pace { continue }
				ways := []Way{{name = "at", manners = at}, {name = "to", manners = to}}
				lead, spread, was, asks := race(ways, 240, seed)
				seed += 240
				tested := 240
				cheap := asks * 5 <= was * 4
				if asks <= DEAR && lead > (-2 * spread if cheap else 0) { // worth a longer look, on new lives only
					lead, spread, was, asks = race(ways, 720, seed)
					seed += 720
					tested = 720
				}
				keep := tested == 720 && asks <= DEAR && (lead > 2 * spread || cheap && lead > -0.1)
				fmt.printfln("round %d habit %d -> %d  lead %+.2f spread %.2f lives %d asked %d -> %d %s", round, habit, v, lead, spread, tested, was, asks, "KEPT" if keep else "")
				if keep { at = to }
			}
		}
		fmt.println("AT", at)
	}
}
