package lst_gates

import "core:testing"

@(test)
test_every_charter_gate :: proc(t: ^testing.T) {
	sealed: Journal
	r := run(&sealed)
	for ok, i in passed(r) { testing.expectf(t, ok, "gate %d failed (0 to 5: LST-G0 to G5, 6: repairs): %v", i, r) }
	testing.expect(t, sealed.total == sealed.len, "the journal did not fit")
}
