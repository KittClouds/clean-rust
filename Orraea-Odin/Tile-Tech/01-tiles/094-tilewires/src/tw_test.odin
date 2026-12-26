package tilewires

import "core:mem"
import "core:testing"
import da "../../dendrite_axon/src"
import tb "../../tubulina/src"

@(test)
test_tw_axon_dendrite_seams_and_zero_alloc :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Axon_Packet_64), 64)
	testing.expect_value(t, align_of(Axon_Packet_64), 64)
	testing.expect_value(t, size_of(TileWires_Receipt_64), 64)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }
	base := track.total_allocation_count

	// 1. Lossless Dendrite_Slot_32 wire roundtrip + CRC catch
	slot := da.Dendrite_Slot_32{pol_flip = 1, phase = 2, gen_id = 7, react_cnt = 99}
	slot.m1[0] = -123; slot.m1[11] = 456
	lo, hi := tw_pack_dendrite_slot_pair(&slot, 1, 2, 0, 1)
	got, ok := tw_unpack_dendrite_slot_pair(&lo, &hi)
	testing.expect(t, ok && got == slot, "Dendrite_Slot_32 lossless roundtrip")
	hi.payload[0] ~= 1
	_, ok_bad := tw_unpack_dendrite_slot_pair(&lo, &hi)
	testing.expect(t, !ok_bad, "CRC catches corrupted Dendrite_Slot_32 half")

	// 2. Unified Axon_Fabric: explicit dormant zero-BW drop, fence, dup, lineage abstain, CREDIT return
	fab: Axon_Fabric
	tw_fabric_init(&fab, 0x0003) // only nodes 0 & 1 active
	p := Axon_Packet_64{seq = 0, epoch = 1, src_id = 0, dst_id = 1, op = .DATA, wire_kind = .AXON_CRC, payload = {42, 0}}
	tw_packet_seal(&p)
	testing.expect_value(t, tw_fabric_push(&fab, &p), Axon_Status.OK_DELIVERED)
	testing.expect_value(t, tw_fabric_push(&fab, &p), Axon_Status.REFUSED_DUPLICATE)
	out: Axon_Packet_64
	pop_ok, cred := tw_fabric_pop_rr(&fab, &out)
	testing.expect(t, pop_ok && cred.op == .CREDIT && cred.dst_id == 0 && tw_packet_verify(&cred), "credit return sealed")

	// Dormant node 5 -> explicit DROPPED_DORMANT_ZERO_BW (never silent true!)
	p_dorm := Axon_Packet_64{seq = 0, epoch = 1, src_id = 0, dst_id = 5, op = .DATA, wire_kind = .AXON_CRC}
	tw_packet_seal(&p_dorm)
	testing.expect_value(t, tw_fabric_push(&fab, &p_dorm), Axon_Status.DROPPED_DORMANT_ZERO_BW)

	// Fence rejects stale epoch
	new_gen := tw_fabric_fence_node(&fab, 1)
	testing.expect(t, new_gen == 1, "fence bumped node gen")
	p_stale := Axon_Packet_64{seq = 1, epoch = 0, src_id = 0, dst_id = 1, op = .DATA, wire_kind = .AXON_CRC}
	tw_packet_seal(&p_stale)
	testing.expect_value(t, tw_fabric_push(&fab, &p_stale), Axon_Status.REFUSED_STALE_FENCE)

	// Cross-epoch lineage abstain
	la := tw_lin_from_root(5)
	lb := tw_lin_from_root(70)
	lc := tw_lin_merge(la, lb)
	_, abst, bel := tw_lin_count(lc, 0, 0)
	testing.expect(t, abst && bel == TW_BELNAP_CONTESTED, "cross-epoch lineage abstains CONTESTED")

	testing.expect_value(t, track.total_allocation_count - base, 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
}

@(test)
test_tw_tubulina_all_four_seam_fixes :: proc(t: ^testing.T) {
	tc: Tubulina_Core
	tw_tub_init(&tc, 2, 0)
	pkts: [4]Axon_Packet_64

	// Seam 1: deploy_tau_quiesce plants Tau barricade & emits QUIESCE packet!
	n, _ := tw_tub_step(&tc, tb.Command{credit = 1, deploy_tau_quiesce = true}, 0, pkts[:])
	testing.expect(t, tc.tau_quiesced && n == 1 && pkts[0].op == .QUIESCE, "Tau quiesce honored")

	// Grow tip then force catastrophe -> auto-syncs Track + emits FENCE!
	_, _ = tw_tub_step(&tc, tb.Command{credit = 1, deploy_tau_quiesce = false}, 0, pkts[:])
	_, _ = tw_tub_step(&tc, tb.Command{credit = 1}, 0, pkts[:])
	// Place kinesin at tip_len - 3 so after advancing +1 on catastrophe tick it is still on-track and gets detached by tip shrink.
	_ = tb.motor_add(&tc.track, .KINESIN, 0, int(tc.tip.tip_len) - 3)
	nf, _ := tw_tub_step(&tc, tb.Command{force_catastrophe = true}, 0, pkts[:])
	_, _ = tw_tub_step(&tc, tb.Command{credit = 0}, 0, pkts[:]) // shrinks tip, detaches stranded motor!
	testing.expect(t, nf == 1 && pkts[0].op == .FENCE, "catastrophe emits Axon FENCE")
	testing.expect(t, tc.detached_events >= 1, "tip shrink auto-detaches stranded motor")

	// Seam 3: live waveguide routing to Axon destinations + decohered UNKNOWN abstain!
	rt, rp := tw_tub_route_to_axon(&tc, 1, false, {10, 11, 12, 13})
	testing.expect(t, rt == .SYNAPSE_R1_Z24 && rp.dst_id == 11 && rp.belnap == TW_BELNAP_TRUE, "coherent route->Axon")
	rt2, rp2 := tw_tub_route_to_axon(&tc, 1, true, {10, 11, 12, 13})
	testing.expect(t, rt2 == .NONE_DECOHERED && rp2.belnap == TW_BELNAP_UNKNOWN, "decohered route abstains UNKNOWN")

	// Seam 4: log_repair rescues 1 flip cleanly, refuses 2 same-tick flips with FENCE+CONTESTED!
	tc2: Tubulina_Core
	tw_tub_init(&tc2, 3, 0)
	for tk in 1 ..< 10 {
		_, _ = tw_tub_step(&tc2, tb.Command{credit = 1}, 0, pkts[:])
		if tk == 5 { tc2.lat[2] ~= u64(1) << 11 }
	}
	ok_r, nf_r, al_r := tw_tub_repair_with_alert(&tc2)
	testing.expect(t, ok_r && nf_r == 1 && al_r.op == .ACK && al_r.belnap == TW_BELNAP_TRUE, "1-flip rewind ACK")

	// 2 flips on exact same tick -> FENCE + CONTESTED!
	tc2.lat[0] ~= 1; tc2.lat[1] ~= 1
	ok_b, _, al_b := tw_tub_repair_with_alert(&tc2)
	testing.expect(t, !ok_b && al_b.op == .FENCE && al_b.belnap == TW_BELNAP_CONTESTED, "2-same-tick flips raise FENCE/CONTESTED")
}

@(test)
test_tw_drc_and_four_chip_demos :: proc(t: ^testing.T) {
	sa, sb, sc, sd: Tw_Adapter_State
	chip := new(TileChip)
	defer free(chip)

	// DRC MUST catch zero-delay combinational loop!
	tw_init(chip, "BAD_LOOP")
	a, _ := tw_add_tile(chip, tw_ep_walsh(&sa, 0))
	b, _ := tw_add_tile(chip, tw_ep_cap(&sb, 1))
	tw_wire(chip, a, b, .AXON_CRC, 1, 0)
	tw_wire(chip, b, a, .AXON_CRC, 1, 0)
	testing.expect(t, !tw_compile(chip) && chip.drc.codes[0] == .ERR_ZERO_DELAY_LOOP, "DRC catches zero-delay loop")

	// DRC MUST catch illegal QUANT_PHASE wire directly into classical CAP!
	tw_init(chip, "BAD_QUANT")
	qa, _ := tw_add_tile(chip, tw_ep_physis(&sc, 0))
	qb, _ := tw_add_tile(chip, tw_ep_cap(&sd, 1))
	tw_wire(chip, qa, qb, .QUANT_PHASE, 1, 1)
	testing.expect(t, !tw_compile(chip) && chip.drc.codes[0] == .ERR_QUANT_DOMAIN, "DRC catches unbridged QUANT_PHASE")

	// Valid Quantum-to-Classical Bridged Chip: PHYSIS[.QUANT] ==QUANT_PHASE==> TUBULINA-V2[.QUANT|.QUANT_BRIDGE] --> HOLOTSUGI --> CAP
	s0, s1, s2, s3: Tw_Adapter_State
	tw_init(chip, "QUANT_BRIDGE_CHIP")
	n0, _ := tw_add_tile(chip, tw_ep_physis(&s0, 0))
	n1, _ := tw_add_tile(chip, tw_ep_tubulina(&s1, 1))
	n2, _ := tw_add_tile(chip, tw_ep_holotsugi(&s2, 2))
	n3, _ := tw_add_tile(chip, tw_ep_cap(&s3, 3))
	tw_wire(chip, n0, n1, .QUANT_PHASE, 2, 1)     // legal: both .QUANT!
	tw_wire(chip, n1, n2, .TUBULINA_REWIND, 1, 1) // legal: bridge -> self-mending
	tw_wire(chip, n2, n3, .AXON_CRC, 1, 0)        // legal: classical CRC
	testing.expect(t, tw_compile(chip), "valid quant bridge chip compiles")
	rc := tw_run(chip, 16)
	testing.expect(t, rc.delivered > 0 && rc.refused_crc == 0 && s3.recv_count > 0, "packets flow end-to-end")
}
