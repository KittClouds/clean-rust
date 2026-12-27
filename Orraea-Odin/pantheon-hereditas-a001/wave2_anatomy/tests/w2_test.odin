package wave2_tests

import "core:testing"
import w2 ".."

@(test)
test_wave2_anatomy_and_homeostasis :: proc(t: ^testing.T) {
	ops: u64 = 0
	h3 := w2.run_h3_synaptogenesis(&ops)
	h4 := w2.run_h4_homeostasis(&ops)
	testing.expect(t, h4.frozen_w5_evap_pkts < 64, "Frozen V3 W5 stealth evaporation reproduced (<64)")
	testing.expect(t, h4.w6.frozen_pore_stalled, "Frozen V3 W6 RFC-1982 pore stall reproduced")
	testing.expect(t, h4.p3_beats_traffic_only, "Usefulness-gated homeostasis beats traffic-only runaway junk")
	testing.expect(t, h4.p3_beats_blind_decay, "Usefulness shelter prevents Red #4 quiet-pathway pruning")
	testing.expect(t, h4.w6.separation_ok, "Intentional pore drop separated from actual packet loss")
	testing.expect(t, h3.discovers_diamond, "Adaptive GOO discovers canonical diamond without gifted prior")
	testing.expect(t, h3.beats_fixed_on_shift, "Adaptive GOO beats fixed diamond on inverted/poisoned envs")
	testing.expect(t, h3.lower_energy_than_k4, "Adaptive GOO uses strictly less energy than dense K4")
}
