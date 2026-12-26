package paladin_gates

import "core:testing"

@(test)
test_every_charter_gate :: proc(t: ^testing.T) {
	tables := new(Tables)
	defer free(tables)
	tables_init(tables)
	r := run(tables)
	for ok, i in passed(r) { testing.expectf(t, ok, "gate PA-G%d failed: %v", i, r) }
}
