package gates

import "core:testing"

@(test)
test_all_gates :: proc(t: ^testing.T) {
	r := new(Report)
	defer free(r)
	run(r, true)
	for ok, g in passed(r) { testing.expectf(t, ok || g == 0 || g == 7, "FM-G%d", g) } // gates after the first failure count as failed
	j: Journal
	testing.expect(t, tour(&j), "tour")
}
