package heph_fano_mind

import "core:mem"
import "core:testing"
import tw  "../../tilewires/src"

@(test)
test_hfm_all_11_geometries_compile_via_tilewires_and_zero_leaks :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)

	chip := new(tw.TileChip); defer free(chip)
	org := new(Hfm_Mind_Organs); defer free(org)

	base := track.total_allocation_count
	expected_wires := [HFM_NUM_GEOMS]u32{6, 7, 14, 12, 10, 21, 42, 14, 21, 28, 10}
	for g_i in 0 ..< HFM_NUM_GEOMS {
		g := Geom_Kind(g_i)
		conn := Conn_Spec{name = "CRC_D1_W1", wire_kind = 1, delay = 1, width = 1}
		wg, anat, ok := hfm_build_and_compile_graph(chip, org, g, conn)
		testing.expect(t, ok, "geometry compiles via live tw2_compile")
		testing.expect_value(t, wg.n_wires, expected_wires[g_i])
		del, crc_r, sev_ok := hfm_live_tilewires_smoke(chip, org, &anat)
		testing.expect(t, del > 0 && crc_r == 0 && sev_ok, "live TileWires smoke & tw2_sever pass")
	}
	testing.expect_value(t, track.total_allocation_count - base, 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
}

@(test)
test_hfm_primitives_holotsugi_feistel_and_latent_separation :: proc(t: ^testing.T) {
	// 1. Exact 8x4 Holotsugi Rule-150 1-bit healing across all 32 bit positions!
	s := hfm_ht32_sow(0x5A)
	testing.expect_value(t, hfm_ht32_broken(s), 0)
	for b in u32(0) ..< 32 {
		healed := hfm_ht32_mend(s ~ (u32(1) << b))
		testing.expect_value(t, healed, s)
	}
	// 2. Exact Feistel-16 bijective inverse!
	for x in u32(0) ..< 256 {
		y := hfm_feistel16_fwd(x | ((x ~ 0xA5) << 8), 3)
		testing.expect_value(t, hfm_feistel16_inv(y, 3), x | ((x ~ 0xA5) << 8))
	}
	// 3. Verify L4_QUANT_PHASE_VEIL separates H5_PHASE_INTERF over TUBULINA_REWIND, decoheres over AXON_CRC!
	chip := new(tw.TileChip); defer free(chip)
	org := new(Hfm_Mind_Organs); defer free(org)
	g_tub, _, _ := hfm_build_and_compile_graph(chip, org, .FANO_DIR_14, Conn_Spec{"TUB", 4, 1, 1})
	g_crc, _, _ := hfm_build_and_compile_graph(chip, org, .FANO_DIR_14, Conn_Spec{"CRC", 1, 1, 1})
	r_tub := hfm_run_episode_cpu(0, Task_Spec_32{0, u32(Latent_Kind.L4_QUANT_PHASE_VEIL), u32(Habitat_Kind.H5_PHASE_INTERF), 12345, 0, HFM_TICKS, 0, 0}, &g_tub)
	r_crc := hfm_run_episode_cpu(0, Task_Spec_32{0, u32(Latent_Kind.L4_QUANT_PHASE_VEIL), u32(Habitat_Kind.H5_PHASE_INTERF), 12345, 0, HFM_TICKS, 0, 0}, &g_crc)
	testing.expectf(t, r_tub.correct_ret_a > 0 && r_crc.abstains > r_tub.abstains, "L4 H5: tub=(ca=%d,cr=%d,er=%d,ab=%d,w0=0x%x) crc=(ca=%d,cr=%d,er=%d,ab=%d,w0=0x%x)",
		r_tub.correct_all, r_tub.correct_ret_a, r_tub.eval_ret_a, r_tub.abstains, g_tub.wires[0],
		r_crc.correct_all, r_crc.correct_ret_a, r_crc.eval_ret_a, r_crc.abstains, g_crc.wires[0])
}
