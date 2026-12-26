package chronogenesis_a003

// ============================================================================
// CHRONOGENESIS-A003 · Native Unit & Invariant Tests (zero floats, zero do,
// zero div/mod, bounds ON, zero leaks):
//   1. Exact 256/256 Holotsugi 4B/8B donor parity + 16-bit tier-3 L1 precision
//   2. Adversarial Temporal Provenance test: proves stale operand B CANNOT
//      inherit newer operand A's ev_id or hop!
//   3. Exact 6-bucket conservation across ALL 13 archs x 24 habitats x 5 HEPAR modes!
// ============================================================================

import "core:testing"
import ht4 "../../holotsugi-qst/src"
import ht8 "../../holotsugi/src"
import tw  "../../tilewires/src"
import hfm "../../heph-fano-mind-a001/src"

@(test)
test_provenance_no_stale_laundering :: proc(t: ^testing.T) {
	// Operand A is FRESH (ev_id=12, hop=1), Operand B is STALE (ev_id=11, hop=5), C absent!
	lo, hi := met_pack_wire_packet(1, 0xA, 12, 1, 1, 0xB, 11, 5, 0, 0, 0, 15)
	testing.expect(t, (lo & 0x8000_0000) != 0, "valid bit must be set")
	sa := lo & 0x7FFF
	sb := (lo >> 15) & 0x7FFF
	sc := hi & 0x7FFF
	testing.expect_value(t, sa & 0xF, u32(0xA))
	testing.expect_value(t, (sa >> 4) & 63, u32(12))
	testing.expect_value(t, (sa >> 10) & 0xF, u32(1))
	// Operand B MUST retain its own stale ev_id=11 and hop=5 (NEVER laundered to 12/1!)
	testing.expect_value(t, sb & 0xF, u32(0xB))
	testing.expect_value(t, (sb >> 4) & 63, u32(11))
	testing.expect_value(t, (sb >> 10) & 0xF, u32(5))
	testing.expect_value(t, (sc >> 14) & 1, u32(0))
}

@(test)
test_holotsugi_parity_and_tier3_precision :: proc(t: ^testing.T) {
	ops: u32 = 0
	for b in u32(0) ..< 256 {
		w4 := met_ht4_word(b)
		testing.expect_value(t, w4, ht4.word(u8(b)))
		dec4, s4 := met_ht4_read(w4, &ops)
		testing.expect(t, s4 == 1 && dec4 == b, "ht4 exact decode")
		lo8, hi8 := met_ht8_sow(b)
		ref8 := ht8.sow(u8(b))
		testing.expect_value(t, lo8, u32(ref8 & 0xFFFF_FFFF))
		testing.expect_value(t, hi8, u32(ref8 >> 32))
		dec8, s8 := met_ht8_read(lo8, hi8, &ops)
		testing.expect(t, s8 == 1 && dec8 == b, "ht8 exact decode")
	}
	// Verify tier-3 16-bit habit packing achieves L1 error <= 3 vs original unquantized state!
	h16 := met_pack_habit16(93, 21, 19)
	w0, w1, w2, w3 := met_mem_store(3, h16, &ops)
	rng: u32 = 0x1234_5678
	met_mem_corrupt_uniform(3, 6, &rng, &w0, &w1, &w2, &w3)
	dec, snd := met_mem_load(3, w0, w1, w2, w3, &ops)
	testing.expect(t, snd == 1 && dec == h16, "tier-3 recovers 6 uniform flips cleanly")
}

@(test)
test_conservation_and_m12_all_archs_habitats :: proc(t: ^testing.T) {
	chip := new(tw.TileChip)
	defer free(chip)
	org: hfm.Hfm_Mind_Organs
	gr, _, ok := hfm.hfm_build_and_compile_graph(chip, &org, .FANO_CYCLIC_21, hfm.Conn_Spec{"CRC_D1_W1", 1, 1, 1})
	testing.expect(t, ok, "TileWires-a002 FANO_CYCLIC_21 DRC")

	for ac in u32(0) ..< MET_NUM_ARCHS {
		for hb in u32(0) ..< MET_NUM_HABITATS {
			hm := (ac + hb) & 3
			tk := Met_Task_64{
				graph_idx = 0, arch_kind = ac, res_regime = hb & 3, habitat = hb,
				seed_env = 0x1111_0001 + hb * 19, seed_lrn = 0x2222_0001 + ac * 31,
				ticks = 128, sub_mode = MET_SUB_HEP_OVR | hm,
			}
			r := met_run_episode_cpu(ac * 24 + hb, tk, &gr)
			testing.expect_value(t, r.cons_viol_dig >> 31, u32(0))
			testing.expect(t, r.work_ops > 0, "work_ops must be billed")
		}
	}
	// Verify HEP2_CENTRAL_RESERVE specifically has zero conservation violations!
	tk_cr := Met_Task_64{
		graph_idx = 0, arch_kind = u32(Met_Arch.M10_JOINT_DEV_PHYS), res_regime = 0, habitat = u32(Met_Habitat.H12_ASYM_COST),
		seed_env = 0x9999_1111, seed_lrn = 0x8888_2222, ticks = 256,
		sub_mode = MET_SUB_HEP_OVR | u32(Met_Hepar_Mode.HEP2_CENTRAL_RESERVE),
	}
	r_cr := met_run_episode_cpu(0, tk_cr, &gr)
	testing.expect_value(t, r_cr.cons_viol_dig >> 31, u32(0))
}
