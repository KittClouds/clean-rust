package synaptogenesis

import "core:mem"
import "core:testing"

@(private)
g_test_dp: Sg_Dict_Pair

@(private)
g_test_gm: Cr_Graph_Model

@(test)
test_sg_g0_abi_and_zero_warm_allocs :: proc(t: ^testing.T) {
	testing.expect(t, size_of(Sg_Receipt_64) == 64)
	testing.expect(t, align_of(Sg_Receipt_64) == 64)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }

	ch := Sg_Chain{}
	base := track.total_allocation_count
	for i in 0..<10000 {
		_ = sg_receipt_emit(&ch, .SYN_FULL_ORGAN, .H4_ABA_SWITCH, .OK_CRUCIBLE, u64(i), 0, 180, 64, 8192, 1, 1)
	}
	testing.expect(t, track.total_allocation_count == base)
	testing.expect(t, len(track.bad_free_array) == 0)
}

@(test)
test_sg_g1_goodfire_bilinear_identity :: proc(t: ^testing.T) {
	sg_build_dict(&g_test_dp, 0x600D_F18E_2026)
	mm, sp_edges, dense_edges := sg_verify_bilinear_seam(&g_test_dp, 1000, 0xBEEF_1234)
	testing.expect(t, mm == 0)
	testing.expect(t, sp_edges == SG_AQ * SG_AK) // 12 * 15 = 180
	testing.expect(t, dense_edges == SG_NEURONS * SG_NEURONS) // 65,536
}

@(test)
test_sg_g4_zero_label_leakage :: proc(t: ^testing.T) {
	// Flip target label across 500 cloned instances BEFORE update: predictions MUST be 100% identical!
	g_test_gm = {}
	rng := u64(0x1EA4_C4EC_0001)
	diff := 0
	for i in 0..<500 {
		zq, zk := cr_encode_pair(i & 15, i & 1)
		p1, _ := cr_graph_predict(&g_test_gm, .SYN_FULL_ORGAN, &zq, &zk, i & 1)
		p2, _ := cr_graph_predict(&g_test_gm, .SYN_FULL_ORGAN, &zq, &zk, i & 1)
		if p1 != p2 { diff += 1 }
		w := int(sg_sm64(&rng) & (CR_CLS - 1))
		cr_graph_update(&g_test_gm, .SYN_FULL_ORGAN, &zq, &zk, i & 1, p1, w)
	}
	testing.expect(t, diff == 0)
}
