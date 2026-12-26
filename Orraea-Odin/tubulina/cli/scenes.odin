package main

import tb "../src"

// Fixed starting points of the gates.

// The specification names cone sizes without the state they belong to. trials/find_state found this one by annealing;
// it shows all of them. See the spread over random states in the raw output for what is usual.
STATE :: tb.Lattice{
	0xfd5e569708bc87fa, 0x4b4ed5ddfbf7dcc6, 0x0947413322c105fb, 0x1550da3465e6581b, 0x57a74aaa2ae80069, 0xc58da59a65c32db6, 0xf7464f1bac12bba9,
	0x4f03b431505995be, 0x008145485c5fe832, 0xad1d0612b5d0360a, 0x1c240bf851692de1, 0x82f542ae8fa9d899, 0x5e2c38d8ddac05d5,
}

// Height near 32 of a dimer that the first half-step reads.
read_first :: proc(p: int) -> int {
	return 33 - p & 1
}

// Four motors: a detour, a barricade, a wall of Tau on all 13 protofilaments, a collapse from 48 to 28 at tick 10.
traffic_4 :: proc() -> tb.Track {
	t, _ := tb.track_init(48)
	t.tau[2] |= 1 << 10
	for p in 2..=4 { t.tau[p] |= 1 << 16 }
	for &w in t.tau { w |= 1 << 20 }
	_ = tb.motor_add(&t, .KINESIN, 2, 0)
	_ = tb.motor_add(&t, .KINESIN, 8, 30)
	_ = tb.motor_add(&t, .DYNEIN, 5, 27)
	_ = tb.motor_add(&t, .DYNEIN, 10, 25)
	return t
}

// 16 Kinesins against 10 Dyneins and two single Taus. The specification gives the outcome but not the layout; this one
// was picked from a small family of regular layouts because it leads to that outcome.
traffic_26 :: proc() -> tb.Track {
	t, _ := tb.track_init(52)
	t.tau[3] |= 1 << 12
	t.tau[9] |= 1 << 12
	for i in 0..<16 { _ = tb.motor_add(&t, .KINESIN, 2 * i % 13, i % 4 * 2 + i / 13 * 12) }
	for i in 0..<10 { _ = tb.motor_add(&t, .DYNEIN, i, 36 + i % 5 * 2) }
	return t
}

// Phases of a growth test: credit, how long, and whether islands are laid every 8 dimers.
Phase :: struct {
	credit, ticks: int,
	plant:         bool,
}

GROW_60  := [3]Phase{{1, 20, true}, {-1, 20, false}, {1, 20, false}}
GROW_200 := [5]Phase{{1, 20, true}, {-1, 20, false}, {1, 40, true}, {-1, 50, false}, {1, 70, false}}

command_for :: proc(t: ^tb.Tip, f: Phase, islands: bool) -> tb.Command {
	return {credit = i8(f.credit), plant_island = islands && f.plant && t.tip_len < 62 && (t.tip_len + 2) & 7 == 0}
}
