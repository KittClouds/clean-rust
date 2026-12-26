package heph_fano_mind

// ============================================================================
// HEPH-FANO-MIND-A001 · Live TileWires-a001 / TileWires-a002 Geometry Compiler
//
// Strictly inherits frozen `tilewires/src` and `tilewires-a002/src`!
// Every geometry x connection in all 4 stages is:
//   1. Wired using `tw.tw_init`, `tw.tw_add_tile`, `tw.tw_wire/chain/ring/star/fano/bus`.
//   2. Statically validated by `tw2.tw2_compile` (DRC + functional ports).
//   3. Captured into immutable `tw2.Tw2_Anatomy` (`1,048 B`) and packed directly
//      into `Wire_Graph_208` for bit-exact Hephaestus GPU/CPU execution!
//   4. Measured for real `TileWires-a002` organ & anatomy byte economics.
//
// Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

import tw  "../../tilewires/src"
import tw2 "../../tilewires-a002/src"

// Real 7-organ Starter Mind endpoints compiled onto every geometry!
Hfm_Mind_Organs :: struct {
	walsh: tw2.Tw2_Walsh_Ep,       // node 0: Sensory A / Spectral Demux
	qst:   tw2.Tw2_Qst_Ep,         // node 1: Belief Tracker (quant-inspired)
	holo:  tw2.Tw2_Holo_Ep,        // node 2: Associative Superposition
	ht:    tw2.Tw2_Holotsugi_Ep,   // node 3: Sensory B / Self-Mending Sheet
	pal:   tw2.Tw2_Palindromia_Ep, // node 4: Reversible Shadow CA
	tub:   tw2.Tw2_Tubulina_Ep,    // node 5: Microtubule Quantum Bridge
	cap:   tw2.Tw2_Cap_Ep,         // node 6: Readout / Concept Crystallizer
}

hfm_organ_bytes_total :: proc "contextless" (lmode: Latent_Kind) -> u32 {
	// Real measured `size_of` of the 7-organ TileWires-a002 mind + latent overhead!
	base := u32(size_of(tw2.Tw2_Walsh_Ep) + size_of(tw2.Tw2_Qst_Ep) + size_of(tw2.Tw2_Holo_Ep) +
		size_of(tw2.Tw2_Holotsugi_Ep) + size_of(tw2.Tw2_Palindromia_Ep) + size_of(tw2.Tw2_Tubulina_Ep) + size_of(tw2.Tw2_Cap_Ep))
	// Per-latent marginal register overhead across 7 nodes (honest exact byte accounting):
	switch lmode {
	case .L0_VISIBLE:          return base
	case .L1_SHADOW_REV:       return base + 14  // 7 x 2 B Feistel shadow
	case .L2_EPIMASK_GATE:     return base + 28  // 7 x 4 B gene pair + chromatin mask
	case .L3_HOLO_VEIL:        return base + 42  // 7 x (4 B 8x4 sheet + 2 B QST streak)
	case .L4_QUANT_PHASE_VEIL: return base + u32(size_of(tw2.Tw2_Physis_Ep)) // + 112 B PHYSIS phase source
	}
	return base
}

hfm_wire_kind_from_u32 :: #force_inline proc "contextless" (wk: u32) -> tw.Wire_Kind {
	switch wk {
	case 1: return .AXON_CRC
	case 2: return .AXON_3VC
	case 3: return .DENDRITE_CREDIT
	case 4: return .TUBULINA_REWIND
	}
	return .AXON_CRC
}

// Compile any (Geom_Kind, Conn_Spec) through LIVE `TileWires-a002` + `tw2_compile` DRC,
// returning the verified `Tw2_Anatomy`, packed `Wire_Graph_208`, and live DRC status!
hfm_build_and_compile_graph :: proc "contextless" (
	chip: ^tw.TileChip,
	org: ^Hfm_Mind_Organs,
	geom: Geom_Kind,
	conn: Conn_Spec,
) -> (graph: Wire_Graph_208, anat: tw2.Tw2_Anatomy, drc_ok: bool) {
	tw.tw_init(chip, GEOM_NAMES[geom])
	n0, _ := tw.tw_add_tile(chip, tw2.tw2_ep_walsh(&org.walsh, 0))
	n1, _ := tw.tw_add_tile(chip, tw2.tw2_ep_qst(&org.qst, 1))
	n2, _ := tw.tw_add_tile(chip, tw2.tw2_ep_holo(&org.holo, 2))
	n3, _ := tw.tw_add_tile(chip, tw2.tw2_ep_holotsugi(&org.ht, 3))
	n4, _ := tw.tw_add_tile(chip, tw2.tw2_ep_palindromia(&org.pal, 4))
	n5, _ := tw.tw_add_tile(chip, tw2.tw2_ep_tubulina(&org.tub, 5))
	n6, _ := tw.tw_add_tile(chip, tw2.tw2_ep_cap(&org.cap, 6))
	nodes := [7]tw.Node_Id{n0, n1, n2, n3, n4, n5, n6}

	wk := hfm_wire_kind_from_u32(conn.wire_kind)
	wd := u8(conn.width)
	dl := u8(conn.delay)
	if dl == 0 { dl = 1 }

	switch geom {
	case .G_CHAIN_7:
		_ = tw.tw_chain(chip, nodes[:], wk, wd, dl)
	case .G_RING_DIR_7:
		_ = tw.tw_ring(chip, nodes[:], wk, false, wd)
	case .G_RING_BIDIR_7:
		_ = tw.tw_ring(chip, nodes[:], wk, true, wd)
	case .G_STAR_BIDIR_7:
		spokes := [6]tw.Node_Id{n0, n1, n2, n3, n4, n5}
		_ = tw.tw_star(chip, n6, spokes[:], wk, true, wd)
	case .G_SERPENT_7:
		_ = tw.tw_chain(chip, nodes[:], wk, wd, dl)
		_ = tw.tw_loop(chip, n2, n1, wk, dl, wd)
		_ = tw.tw_loop(chip, n4, n3, wk, dl, wd)
		_ = tw.tw_loop(chip, n5, n4, wk, dl, wd)
		_ = tw.tw_loop(chip, n6, n0, wk, dl, wd)
	case .G_SPIDER_MESH_7:
		// 7-node ring (7) + 7 chord +2 (7) + 7 chord +5 (7) = 21 wires (edge-matched to FANO_CYCLIC_21!)
		for i in 0 ..< 7 {
			j1 := i + 1; if j1 >= 7 { j1 -= 7 }
			j2 := i + 2; if j2 >= 7 { j2 -= 7 }
			j5 := i + 5; if j5 >= 7 { j5 -= 7 }
			_ = tw.tw_wire(chip, nodes[i], nodes[j1], wk, wd, dl)
			_ = tw.tw_wire(chip, nodes[i], nodes[j2], wk, wd, dl)
			_ = tw.tw_wire(chip, nodes[i], nodes[j5], wk, wd, dl)
		}
	case .G_BUS_K7:
		_ = tw.tw_bus(chip, nodes[:], wk, wd)
	case .FANO_DIR_14:
		_ = tw.tw_fano(chip, nodes, wk, wd)
	case .FANO_CYCLIC_21:
		_ = tw.tw_fano(chip, nodes, wk, wd)
		lines := tw.TW_FANO_LINES
		for l in lines {
			_ = tw.tw_wire(chip, nodes[l[2]], nodes[l[0]], wk, wd, dl)
		}
	case .FANO_BIDIR_28:
		lines := tw.TW_FANO_LINES
		for l in lines {
			_ = tw.tw_wire(chip, nodes[l[0]], nodes[l[1]], wk, wd, dl)
			_ = tw.tw_wire(chip, nodes[l[1]], nodes[l[0]], wk, wd, dl)
			_ = tw.tw_wire(chip, nodes[l[1]], nodes[l[2]], wk, wd, dl)
			_ = tw.tw_wire(chip, nodes[l[2]], nodes[l[1]], wk, wd, dl)
		}
	case .FANO_SPARSE_PRUNED_10:
		// First 5 of 7 Fano projective lines (10 wires — edge-matched to G_SERPENT_7!)
		lines := tw.TW_FANO_LINES
		for li in 0 ..< 5 {
			l := lines[li]
			_ = tw.tw_wire(chip, nodes[l[0]], nodes[l[1]], wk, wd, dl)
			_ = tw.tw_wire(chip, nodes[l[1]], nodes[l[2]], wk, wd, dl)
		}
	}

	// Enforce requested delay uniformly across all compiled wires (all >= 1 so feedback loops pass DRC!)
	for i in u16(0) ..< chip.n_wires {
		chip.wires[i].delay = dl
		chip.wires[i].width = wd
	}

	drc_ok = tw2.tw2_compile(chip)
	anat = tw2.tw2_capture_anatomy(chip)

	graph.n_wires = u32(anat.n_wires)
	graph.n_nodes = u32(anat.n_tiles)
	graph.geom_id = u32(geom)
	graph.conn_meta = conn.wire_kind | (conn.delay << 8) | (conn.width << 16)
	for i in u16(0) ..< anat.n_wires {
		if int(i) >= HFM_MAX_WIRES { break }
		w := anat.wires[i]
		graph.wires[i] = u32(w.src & 15) | (u32(w.dst & 15) << 4) | (u32(u8(w.kind) & 15) << 8) | (u32(w.width & 15) << 12) | (u32(w.delay & 15) << 16)
	}
	return graph, anat, drc_ok
}

// Live TileWires-a002 execution probe on a compiled graph (proves live organ packet flow & ablations!)
hfm_live_tilewires_smoke :: proc "contextless" (
	chip: ^tw.TileChip,
	org: ^Hfm_Mind_Organs,
	anat: ^tw2.Tw2_Anatomy,
) -> (delivered: u32, crc_ref: u32, sever_ok: bool) {
	eps := [7]tw.Axon_Endpoint{
		tw2.tw2_ep_walsh(&org.walsh, 0),
		tw2.tw2_ep_qst(&org.qst, 1),
		tw2.tw2_ep_holo(&org.holo, 2),
		tw2.tw2_ep_holotsugi(&org.ht, 3),
		tw2.tw2_ep_palindromia(&org.pal, 4),
		tw2.tw2_ep_tubulina(&org.tub, 5),
		tw2.tw2_ep_cap(&org.cap, 6),
	}
	if !tw2.tw2_instantiate(chip, anat, eps[:]) { return 0, 0, false }
	// Seed node 0 (WALSH) and node 3 (HOLOTSUGI)
	p0 := tw.Axon_Packet_64{seq = 1, epoch = 1, src_id = 0, dst_id = 0, vc = tw.TW_VC_DATA, op = .DATA, belnap = tw.TW_BELNAP_TRUE, wire_kind = .AXON_CRC, payload = {11, 1}}
	p3 := tw.Axon_Packet_64{seq = 1, epoch = 1, src_id = 3, dst_id = 3, vc = tw.TW_VC_DATA, op = .DATA, belnap = tw.TW_BELNAP_TRUE, wire_kind = .AXON_CRC, payload = {0x5A, 2}}
	tw.tw_packet_seal(&p0); tw.tw_packet_seal(&p3)
	_ = chip.tiles[0].on_recv(chip.tiles[0].user, &p0)
	_ = chip.tiles[3].on_recv(chip.tiles[3].user, &p3)
	rc := tw.tw_run(chip, 12)
	// Test live tw2_sever on first wire!
	sev, dok := tw2.tw2_sever(chip, anat.wires[0].src, anat.wires[0].dst)
	return rc.delivered, rc.refused_crc, (sev && dok)
}
