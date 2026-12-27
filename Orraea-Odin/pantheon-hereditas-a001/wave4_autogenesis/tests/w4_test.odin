package wave4_tests

import "core:testing"
import w4 ".."

@(test)
test_wave4_autogenesis :: proc(t: ^testing.T) {
	ops: u64 = 0
	h7 := w4.run_h7_autogenesis(&ops)
	testing.expect(t, h7.async_beats_script, "Zero-conductor Autogenesis must outperform rigid scripted schedule")
	testing.expect(t, h7.reg_beats_unreg, "Regulated async collaboration avoids starvation overrun and spoofed-confidence lock-in")
	testing.expect(t, h7.all_10_red_held, "All 10 Red adversarial threats must be repelled")
	testing.expect(t, h7.zero_budget_viol, "Zero resource starvation budget violations allowed under S2_AUTOGENESIS_REGULATED")
}
