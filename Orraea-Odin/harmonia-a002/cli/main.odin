package main

import "core:fmt"
import "core:os"

main :: proc() {
	switch os.args[1] if len(os.args) > 1 else "" {
	case "climb": climb(2 if len(os.args) > 2 && os.args[2] == "2" else 1)
	case "judge":
		ways := judged_ways(WHOLE)
		judge(os.args[2], ways[:], LIVES)
	case "join":
		ways := joined_ways()
		judge(os.args[2], ways[:], LIVES, SEED + 5_000_000)
	case "sample":
		ways := judged_ways(WHOLE)
		judge(os.args[2], ways[:], 1, 5)
		transfer(os.args[3], 1, 6) // other dice, to try the page and the clock before the judging
	case "room":
		ways := judged_ways(WHOLE)
		compare(ways[:], 480, 1_000_000)
	case "speech": // after the judging: the partner's question, on toys
		list: [dynamic]Way
		append(&list, Way{name = "whole", manners = WHOLE})
		for v in ([]int{4, 8, 16, 24, 36}) {
			m := WHOLE
			m.speech = v
			append(&list, Way{name = fmt.tprint("speech", v), manners = m})
		}
		compare(list[:], 480, 3_000_000)
	case "practice": // small and quick, the same every time
		ways := judged_ways(WHOLE)
		compare(ways[:], 24, 2_000_000)
		joined := joined_ways()
		compare(joined[:], 24, 2_100_000)
	case "transfer": transfer(os.args[2], 2)
	case:
		fmt.eprintln("climb | room | practice | sample FILE FILE | judge FILE | join FILE | transfer FILE | speech")
		os.exit(2)
	}
}
