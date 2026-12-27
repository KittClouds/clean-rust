package wave3n_tests

import "core:testing"
import w3n ".."

@(test)
test_h6_nomos :: proc(t: ^testing.T) {
	ops: u64 = 0
	h6 := w3n.run_h6_nomos(&ops)
	testing.expect(t, h6.n_useful_laws == 7, "All 7 liberated NOMOS Law Tiles prove independent utility")
	testing.expect(t, h6.credit_identifies_k, "CREDIT-LAW identifies genuine vs freeloader ancestor")
	testing.expect(t, h6.forage_saves_probes, "FORAGE-LAW gates expensive Mimesis probes cleanly")
	testing.expect(t, h6.attn_selects_anc, "ATTN-LAW routes relevant ancestral laws without sequence tokens")
	testing.expect(t, h6.holo_liar_caught, "HOLO-LAW blocks concerted liar misinformation via external probes")
}
