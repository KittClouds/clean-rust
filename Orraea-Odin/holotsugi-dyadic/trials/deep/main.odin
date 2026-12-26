// The smallest stuck loss of 32 x 16 under the doubling laws, without a budget, on many threads.
// Usage: deep <w> <h> <limit> <threads>. Prints one line per limit tried, lowering it while something is found.
package deep

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:time"
import dy "../../src"

main :: proc() {
	w, _ := strconv.parse_int(os.args[1])
	h, _ := strconv.parse_int(os.args[2])
	limit, _ := strconv.parse_int(os.args[3])
	threads, _ := strconv.parse_int(os.args[4])
	shapes := dy.doubling_shapes(w, h)
	ts := dy.laws_of(w, h, shapes[:])
	for {
		t := time.now()
		rs, r, looked, tasks := dy.row_stuck_parallel(w, h, shapes[:], limit, threads)
		if r == 0 {
			fmt.printfln("%dx%d up to %d: none, %d looks, %d tasks, %.0f s", w, h, limit, looked, tasks, time.duration_seconds(time.since(t)))
			return
		}
		s := dy.rows_to_set(w, h, rs.found)
		fmt.printfln("%dx%d up to %d: found %d cells, stuck %v, %d looks, %.0f s, rows %v", w, h, limit, rs.found_size, dy.is_stuck(&ts, &s), looked, time.duration_seconds(time.since(t)), rs.found[:h])
		limit = rs.found_size - 1
	}
}
