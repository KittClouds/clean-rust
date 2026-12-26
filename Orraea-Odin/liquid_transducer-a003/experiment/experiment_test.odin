package lst_experiment

import "core:testing"

@(test)
test_plasticity_off_is_exactly_lst_a002 :: proc(t: ^testing.T) {
	ticks, different := off_differs_from_a002(1, 40)
	testing.expect(t, ticks > 900_000)
	testing.expect_value(t, different, 0)
}
