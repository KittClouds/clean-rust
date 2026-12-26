package gates

import "core:testing"

@(test)
test_all_gates :: proc(t: ^testing.T) {
	rep := new(Report)
	defer free(rep)
	rows: [ZOOM_ROWS]Zoom_Row
	run(rep, &rows)
	for ok, g in passed(rep, &rows) { testing.expectf(t, ok, "YG-G%d", g) }
	j: Journal
	testing.expect(t, tour(&j), "tour")
}
