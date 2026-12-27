package wave1_tests

import "core:testing"
import w1 ".."

@(test)
test_wave1_hereditas_and_ouroboros :: proc(t: ^testing.T) {
	ops: u64 = 0
	h1 := w1.run_h1_hereditas(&ops)
	h2 := w1.run_h2_ouroboros(&ops)
	testing.expect(t, h1.abs_beats_distill_comp, "H1 novel composition must distinguish abstraction from distillation")
	testing.expect(t, h1.rev_beats_raw_false, "H1 certified revision must defeat false ancestral misinformation")
	testing.expect(t, h1.het_xfer_no_ckpt, "H1 weight-free transfer must work across heterologous minds where ckpt fails")
	testing.expect(t, h1.random_wall_honest, "H1 random LUT negative control must abstain cleanly")
	testing.expect(t, h2.g6_cert_beats_dist, "H2 Six Generations certified revision beats un-audited distillation")
	testing.expect(t, h2.g32_accumulates, "H2 32-generation cumulative skill retention")
	testing.expect(t, h2.misinfo_resisted, "H2 resists Red #1 false ancestral law lock-in")
	testing.expect(t, ops > 0, "ops must be accounted")
}
