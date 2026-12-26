package lst_gates

import "core:testing"

@(test)
test_every_charter_gate :: proc(t: ^testing.T) {
	sealed: Journal
	r := run(&sealed)
	for ok, i in passed(r) { testing.expectf(t, ok, "gate LST-G%d failed: %v", i, r) }
	testing.expect(t, sealed.total == sealed.len, "the journal did not fit")
}
