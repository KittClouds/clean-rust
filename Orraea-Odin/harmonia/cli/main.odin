package main

import "core:fmt"
import "core:os"
import "core:sync"
import "core:thread"

HANDS :: 8

// Does jobs 0 to n - 1, eight at a time, each hand in a room of its own. A job's result may depend on its number only.
in_parallel :: proc(n: int, data: rawptr, job: proc(room: ^Room, i: int, data: rawptr)) {
	Work :: struct {
		n, next: int,
		data:    rawptr,
		job:     proc(room: ^Room, i: int, data: rawptr),
	}
	work := Work{n = n, data = data, job = job}
	hands: [HANDS]^thread.Thread
	for &h in hands {
		h = thread.create_and_start_with_poly_data(&work, proc(work: ^Work) {
			room := new(Room)
			defer free(room)
			for {
				i := sync.atomic_add(&work.next, 1)
				if i >= work.n { return }
				work.job(room, i, work.data)
			}
		})
	}
	for h in hands { thread.join(h); thread.destroy(h) }
}

main :: proc() {
	args := os.args[1:]
	switch {
	case len(args) == 1 && args[0] == "practice": practice()
	case len(args) == 2 && args[0] == "judge": judge(args[1])
	case len(args) == 2 && args[0] == "scenes": scenes(args[1])
	case:
		fmt.eprintln("harmonia practice | harmonia judge FOLDER | harmonia scenes FOLDER")
		os.exit(2)
	}
}
