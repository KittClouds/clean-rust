package symbiogenesis_p2

import "core:mem"
import "core:testing"
import cap "../../cap-frozen/src"
import sg  "../../synaptogenesis-frozen/src"

@(test)
test_p2_fano_pg22_exact_axioms :: proc(t: ^testing.T) {
	cfg: P2_Config
	p2_build_config(&cfg, .FANO_HYPER, 0, 1)
	testing.expect(t, cfg.is_fano_pg22, "FANO_HYPER must satisfy PG(2,2) axioms (7 lines x 3, every pair exactly once)")
	testing.expect_value(t, cfg.pairs_covered, u32(21))
	p2_eval_config_on_all_pairs(&cfg, 99)
	testing.expect_value(t, cfg.static_solved, u32(21))
	testing.expect_value(t, cfg.plastic_solved, u32(21))
	testing.expect_value(t, cfg.plastic_rewires, u32(0))
}

@(test)
test_p2_fano_drawing_exact_15_edges :: proc(t: ^testing.T) {
	cfg: P2_Config
	p2_build_config(&cfg, .FANO_DRAWING, 0, 1)
	testing.expect_value(t, cfg.edges, u32(15))
	testing.expect_value(t, cfg.diam, i32(2))
	cm: P2_Config
	p2_build_config(&cm, .FANO_MUTANT, 0, 0xC300_0001)
	testing.expect(t, cm.edges > 0 && cm.pairs_covered > 0, "FANO_MUTANT must stay populated")
}

@(test)
test_p2_live_coupled_cap_synapto_zero_drift :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(P2_Receipt_64), 64)
	testing.expect_value(t, align_of(P2_Receipt_64), 64)
	testing.expect(t, size_of(cap.Cap_Model) > 0 && size_of(sg.Ctx_Bank) > 0)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }

	base := track.total_allocation_count
	rep := p2_run_coupled_arm(.COUPLED_CAP_SYNAPTO, 0x1234)
	testing.expect_value(t, track.total_allocation_count - base, 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
	testing.expect_value(t, rep.cap_drifts, u64(0))
	testing.expect(t, rep.cap_checks > 0 && rep.cap_revs > 0 && rep.cap_wakes > 0)
	testing.expect(t, rep.b1_ok > 0 && rep.r1_ok > 0)
}
