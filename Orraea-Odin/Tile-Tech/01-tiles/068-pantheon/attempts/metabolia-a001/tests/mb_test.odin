package mb_tests

import "core:testing"
import mb "../src"

@(test)
test_eval_deterministic_and_live_lst :: proc(t: ^testing.T) {
	g := mb.Mb_Genome{topology = .Serial_LST_Gate, a_gain = 2, b_decay = 1, theta_expr = 6, theta_rest = 4, use_shelter = 1, use_lst = 1}
	s1 := mb.mb_eval_genome(g, 0x7777, 4, true)
	s2 := mb.mb_eval_genome(g, 0x7777, 4, true)
	testing.expect_value(t, s1, s2)
	testing.expect(t, s1.lst_calls > 0 && s1.fwht_calls == 4)
}

@(test)
test_coldh_genome_roundtrip :: proc(t: ^testing.T) {
	g := mb.Mb_Genome{topology = .Feedback_Coex, order = 1, a_gain = 3, b_decay = 2, theta_expr = 7, theta_rest = 4, fast_gain = 4, slow_thresh = 9, skip_mode = 1, use_shelter = 1, use_lst = 1}
	ch := mb.mb_run_coldh_check(g, 12345)
	testing.expect(t, ch.verified)
}
