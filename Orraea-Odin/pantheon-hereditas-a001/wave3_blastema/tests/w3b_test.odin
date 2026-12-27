package wave3b_tests

import "core:testing"
import w3b ".."

@(test)
test_h5_blastema :: proc(t: ^testing.T) {
	ops: u64 = 0
	h5 := w3b.run_h5_blastema(&ops)
	testing.expect(t, h5.k_drives_noniso, "Blastema drives non-isomorphic functional regeneration")
	testing.expect(t, h5.k_beats_no_k, "Blastema K_surviving beats virgin no-K regeneration")
	testing.expect(t, h5.repeated_holds_3gen, "Repeated 3-cycle damage/regen avoids Red #7 collapse")
}
