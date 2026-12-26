package main

import "core:fmt"
import "core:os"
import "core:strings"
import sft "../src"
import svs "../../spider-vs-serpent-a001/src"

org_s :: proc(k: svs.Svs_Organ_Kind) -> string {
	switch k {
	case .CAP:    return "CAP"
	case .WALSH:  return "WAL"
	case .YGG:    return "YGG"
	case .HOLO:   return "HOL"
	case .CREDIT: return "CRD"
	case .QST:    return "QST"
	case .HOMEOS: return "HOM"
	}
	return "?"
}

qlab :: proc(q: [4]svs.Svs_Organ_Kind) -> string {
	return fmt.tprintf("%s+%s+%s+%s", org_s(q[0]), org_s(q[1]), org_s(q[2]), org_s(q[3]))
}

tname :: proc(t: sft.Sft_Topo7) -> string {
	switch t {
	case .G0_SPARSE_RING:    return "G0_RING_7E"
	case .G1_SERPENT_CAUSAL: return "G1_SERP_OPT"
	case .G2_SERPENT_ANTI:   return "G2_SERP_BAD"
	case .G3_FANO_PG22:      return "G3_FANO_14E"
	case .G4_SPIDER_K7:      return "G4_SPID_42E"
	case .G5_PLASTIC_AX_TUB: return "G5_PLAS_TUB"
	}
	return "?"
}

hname :: proc(h: sft.Sft_Hab7) -> string {
	switch h {
	case .T_H1_CHIMERA:    return "T_H1_CHIM"
	case .T_H2_COMP_3B:    return "T_H2_COMP"
	case .T_H3_CASCADE:    return "T_H3_CASC"
	case .T_H4_WIRE_STORM: return "T_H4_WSTM"
	}
	return "?"
}

main :: proc() {
	out_path := ""
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--out" && i + 1 < len(os.args) { out_path = os.args[i + 1]; i += 1 }
	}

	hb := svs.svs_build_holo_basis()
	root: u64 = 0x5346_5401_0001
	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprint(&b, "{\n  \"schema\": \"symbio-fano-tsugi-a001-raw-v1\",\n")

	// ---- ACT I ----
	fmt.println("======================================================================================================")
	fmt.println("  ACT I · SETTLING THE #1 & #2 CHAMPION QUARTET MYSTERY (4!=24 Serpent Orders vs Invariant Spider)")
	fmt.println("======================================================================================================")
	fmt.println("QUARTET         | SP_MAE(inv) | BEST SERPENT ORDER (MAE)     | WORST SERPENT ORDER (MAE)    | SR>SP")
	champs := [2][4]svs.Svs_Organ_Kind{
		{.CAP, .WALSH, .YGG, .HOLO},
		{.CAP, .WALSH, .HOLO, .CREDIT},
	}
	fmt.sbprint(&b, "  \"act1_perms\": [\n")
	for ci in 0 ..< 2 {
		q := champs[ci]
		sp_ae, inv, bpi, bae, wpi, wae, beats, tot := sft.sft_run_act1_pair(&hb, q, 8, 0xAC71_0001 + u64(ci) * 0x100)
		bo := qlab(sft.sft_perm_idx_to_order(q, bpi))
		wo := qlab(sft.sft_perm_idx_to_order(q, wpi))
		root = sft.sft_chain(root, u64(ci), sp_ae, bae)
		if ci > 0 { fmt.sbprint(&b, ",\n") }
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b, "\"quartet\":\"%s\",\"sp_ae\":%d,\"sp_inv\":%v,\"best_order\":\"%s\",\"best_ae\":%d,\"worst_order\":\"%s\",\"worst_ae\":%d,\"sr_beats_of_24\":%d,\"tot\":%d",
			qlab(q), sp_ae, inv, bo, bae, wo, wae, beats, tot)
		fmt.sbprint(&b, "}")
		fmt.printf("%-15s | %5.3f (%v) | %-15s (%5.3f) | %-15s (%5.3f) | %2d/24\n",
			qlab(q), f64(sp_ae) / f64(tot), inv, bo, f64(bae) / f64(tot), wo, f64(wae) / f64(tot), beats)
	}

	// ---- ACT II ----
	fmt.println("\n======================================================================================================")
	fmt.println("  ACT II · N=7 LIVING TISSUE TOURNAMENT (Ring vs Serpent vs Fano PG(2,2) vs Spider K7 vs Plastic+Tubulina)")
	fmt.println("======================================================================================================")
	fmt.println("HABITAT   | TOPOLOGY    |  MAE  | Near+-1% | WireKB | Msgs/tk | CRC_Cat/Cor | Grft/Det | TubRep")
	fmt.sbprint(&b, "\n  ],\n  \"act2_tissue7\": [\n")
	topos := [6]sft.Sft_Topo7{.G0_SPARSE_RING, .G1_SERPENT_CAUSAL, .G2_SERPENT_ANTI, .G3_FANO_PG22, .G4_SPIDER_K7, .G5_PLASTIC_AX_TUB}
	habs7 := [4]sft.Sft_Hab7{.T_H1_CHIMERA, .T_H2_COMP_3B, .T_H3_CASCADE, .T_H4_WIRE_STORM}
	first2 := true
	for h in habs7 {
		for tp in topos {
			r := sft.sft_run_act2_row(&hb, tp, h, 10, 0xAC72_0001)
			root = sft.sft_chain(root, (u64(h) << 8) | u64(tp), r.abs_err_sum, r.wire_bytes)
			if !first2 { fmt.sbprint(&b, ",\n") }
			first2 = false
			fmt.sbprint(&b, "    {")
			fmt.sbprintf(&b, "\"hab\":\"%s\",\"topo\":\"%s\",\"ae\":%d,\"near\":%d,\"tot\":%d,\"wire_bytes\":%d,\"msgs\":%d,\"crc_caught\":%d,\"wire_corrupt\":%d,\"grafts\":%d,\"detaches\":%d,\"tub_repairs\":%d",
				hname(h), tname(tp), r.abs_err_sum, r.near_ok, r.total, r.wire_bytes, r.msgs_sent, r.crc_caught, r.wire_corrupted, r.grafts, r.detaches, r.tub_repairs)
			fmt.sbprint(&b, "}")
			fmt.printf("%-9s | %-11s | %5.3f |  %5.2f%%  | %6.1f |  %5.1f  | %4d / %4d | %3d / %2d | %4d\n",
				hname(h), tname(tp), f64(r.abs_err_sum) / f64(r.total), 100.0 * f64(r.near_ok) / f64(r.total),
				f64(r.wire_bytes) / 1024.0, f64(r.msgs_sent) / f64(r.total),
				r.crc_caught, r.wire_corrupted, r.grafts, r.detaches, r.tub_repairs)
		}
	}

	// ---- ACT III ----
	fmt.println("\n======================================================================================================")
	fmt.println("  ACT III · DISTRIBUTED SPARSE MESH MEMORY (Raw 8B vs Tiny Holo 112B vs Holotsugi 64B vs Kintsugi-Fano)")
	fmt.println("======================================================================================================")
	fmt.println("DAMAGE REGIME | RAW_8B | TINY_HOLO_112B | HOLOTSUGI_64B (det) | KINTSUGI_FANO (sound)")
	a3 := sft.sft_run_act3()
	fmt.sbprint(&b, "\n  ],\n  \"act3_memory\": [\n")
	for i in 0 ..< 5 {
		r := &a3[i]
		root = sft.sft_chain(root, u64(i), u64(r.holotsugi_ok << 16 | r.kintsugi_ok), u64(r.tiny_holo_ok))
		if i > 0 { fmt.sbprint(&b, ",\n") }
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b, "\"regime\":\"%s\",\"trials\":%d,\"raw_ok\":%d,\"tiny_holo_ok\":%d,\"holotsugi_ok\":%d,\"holotsugi_det\":%d,\"kintsugi_ok\":%d,\"kintsugi_sound\":%d",
			r.regime, r.trials, r.raw_ok, r.tiny_holo_ok, r.holotsugi_ok, r.holotsugi_det, r.kintsugi_ok, r.kintsugi_sound)
		fmt.sbprint(&b, "}")
		fmt.printf("%-13s |  %2d/32 |     %2d/32      |    %2d/32 (%2d)       |     %2d/32 (%2d)\n",
			r.regime, r.raw_ok, r.tiny_holo_ok, r.holotsugi_ok, r.holotsugi_det, r.kintsugi_ok, r.kintsugi_sound)
	}

	// ---- ACT IV-A ----
	fmt.println("\n======================================================================================================")
	fmt.println("  ACT IV-A · PALINDROMIA TIME-REWIND + HOLOTSUGI SPATIAL-TEMPORAL SELF-REPAIR (H=4, BBM, 256-bit)")
	fmt.println("======================================================================================================")
	fmt.println("REGIME               | RAW   | HOLOTSUGI_ONLY | PAL_ONLY (caught) | HYBRID_TSUGI_PAL (rew_rescues)")
	a4p := sft.sft_run_act4_pal()
	fmt.sbprint(&b, "\n  ],\n  \"act4_palindromia\": [\n")
	for i in 0 ..< 4 {
		r := &a4p[i]
		root = sft.sft_chain(root, u64(i + 10), u64(r.hybrid_ok << 16 | r.spatial_ok), u64(r.hybrid_rewind))
		if i > 0 { fmt.sbprint(&b, ",\n") }
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b, "\"regime\":\"%s\",\"trials\":%d,\"raw_ok\":%d,\"spatial_ok\":%d,\"pal_only_ok\":%d,\"pal_caught\":%d,\"hybrid_ok\":%d,\"hybrid_rewind\":%d",
			r.regime, r.trials, r.raw_ok, r.spatial_ok, r.pal_only_ok, r.pal_caught, r.hybrid_ok, r.hybrid_rewind)
		fmt.sbprint(&b, "}")
		fmt.printf("%-20s | %2d/32 |     %2d/32      |    %2d/32 (%2d)     |      %2d/32 (%2d)\n",
			r.regime, r.raw_ok, r.spatial_ok, r.pal_only_ok, r.pal_caught, r.hybrid_ok, r.hybrid_rewind)
	}

	// ---- ACT IV-B ----
	fmt.println("\n======================================================================================================")
	fmt.println("  ACT IV-B · TUBULINA-V2 MICROTUBULE TIME-REWIND SYNDROME REPAIR (104B lattice, 64 ticks, 2B/tick log)")
	fmt.println("======================================================================================================")
	fmt.println("REGIME            | FLIPS | REPAIRED_EXACT | HONEST_REFUSED | SILENT_WRONG | ROUTE_OK")
	a4t := sft.sft_run_act4_tub()
	fmt.sbprint(&b, "\n  ],\n  \"act4_tubulina\": [\n")
	for i in 0 ..< 5 {
		r := &a4t[i]
		root = sft.sft_chain(root, u64(i + 20), u64(r.repaired_ok << 16 | r.refused_ok), u64(r.silent_wrong))
		if i > 0 { fmt.sbprint(&b, ",\n") }
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b, "\"regime\":\"%s\",\"trials\":%d,\"flips\":%d,\"repaired_ok\":%d,\"refused_ok\":%d,\"silent_wrong\":%d,\"route_ok\":%d",
			r.regime, r.trials, r.flips_inj, r.repaired_ok, r.refused_ok, r.silent_wrong, r.route_ok)
		fmt.sbprint(&b, "}")
		fmt.printf("%-17s |  %2d   |     %2d/32      |     %2d/32      |     %2d/32    |  %2d/32\n",
			r.regime, r.flips_inj, r.repaired_ok, r.refused_ok, r.silent_wrong, r.route_ok)
	}

	fmt.sbprintf(&b, "\n  ],\n  \"final_receipt_root\": \"0x%016x\"\n}\n", root)
	fmt.printf("\nFINAL_RECEIPT_ROOT=0x%016x\n", root)

	if len(out_path) > 0 {
		if err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b)); err != nil {
			fmt.eprintf("write failed: %v\n", err); os.exit(1)
		}
	}
}
