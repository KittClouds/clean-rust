package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import mg2 "../src"

OUT_DIR :: "C:/orraea-odin-target/pantheon/runs/morphogeometria-a002"

hex32 :: proc(b: [32]u8, buf: ^[64]u8) -> string {
	digits := "0123456789abcdef"
	for i in 0 ..< 32 {
		buf[i * 2] = digits[(b[i] >> 4) & 0xF]
		buf[i * 2 + 1] = digits[b[i] & 0xF]
	}
	return string(buf[:])
}

write_file_str :: proc(path: string, content: string) {
	if os.write_entire_file(path, transmute([]u8)content) != nil {
		fmt.eprintfln("WRITE_ERR %s", path); os.exit(1)
	}
}

main :: proc() {
	os.make_directory(OUT_DIR)
	SEEDS :: 64
	target_s: u64 = 0
	if len(os.args) == 3 && os.args[1] == "--principal" {
		v, ok := strconv.parse_u64(os.args[2])
		if ok { target_s = v }
	}
	t0 := time.tick_now()

	fano := mg2.MG2_FANO_7; pyr := mg2.MG2_PYRAMID_3; ring := mg2.MG2_RING_7; star := mg2.MG2_STAR_7; disj := mg2.MG2_DISJOINT_7

	// 1. ALL 21 Byte-Pair Territories x 5 Geometries (2-XOR target spanning EVERY byte pair!)
	gb := strings.builder_make(); defer strings.builder_destroy(&gb)
	fmt.sbprintf(&gb, "byte_a,byte_b,fano_pm,pyramid_pm,ring_pm,star_pm,disjoint_pm\n")
	fano_21_ok, ring_21_ok, star_21_ok, pyr_21_ok: int
	for a in 0 ..< 7 {
		for b in (a + 1) ..< 7 {
			bt := [4]u8{u8(a * 8 + 1), u8(b * 8 + 2), 0, 0}
			_, fp, fx, _ := mg2.mg2_train_lattice(fano[:], 2, 0, bt, u64(0x1000 + a * 17 + b))
			_, pp, px, _ := mg2.mg2_train_lattice(pyr[:],  2, 0, bt, u64(0x1000 + a * 17 + b))
			_, rp, rx, _ := mg2.mg2_train_lattice(ring[:], 2, 0, bt, u64(0x1000 + a * 17 + b))
			_, sp, sx, _ := mg2.mg2_train_lattice(star[:], 2, 0, bt, u64(0x1000 + a * 17 + b))
			_, dp, _,  _ := mg2.mg2_train_lattice(disj[:], 2, 0, bt, u64(0x1000 + a * 17 + b))
			if fx { fano_21_ok += 1 }
			if px { pyr_21_ok += 1 }
			if rx { ring_21_ok += 1 }
			if sx { star_21_ok += 1 }
			fmt.sbprintf(&gb, "%d,%d,%d,%d,%d,%d,%d\n", a, b, fp, pp, rp, sp, dp)
		}
	}
	write_file_str(OUT_DIR + "/TERRITORY-21-SWEEP.csv", strings.to_string(gb))

	// 2. Repaired Primary Reactions R01..R05 (64 paired seeds!)
	r1_w6_ex, r1_w6_pm, r1_w16_ex, r1_w16_pm, r1_tt_pm, r1_unobs, r1_contr: int
	r2_ex, r2_csgw_pm, r2_gw_pm, r2_bad_pm: int
	r3_ex, r3_pass_pm, r3_jgw_pm, r3_drop_pm, r3_q_sum: int
	r5_orig_pm, r5_dest_pm, r5_reg_pm, r5_exact_feat: int
	r4 := mg2.mg2_run_r04_shared_cap(5, false)
	sup_list := [6]u8{0x0F, 0x17, 0x1B, 0x1D, 0x2D, 0x3C}

	for s in 0 ..< SEEDS {
		seed := u64(0xA200_0000 + s * 131)
		// R01: Compare beam_w=6 (a001) vs beam_w=16 diverse=true (a002), evaluating ACTUAL pw_res.tt!
		r1a := mg2.mg2_run_r01_gw_pw({0, 9, 17, 25}, seed, 6, false)
		r1b := mg2.mg2_run_r01_gw_pw({0, 9, 17, 25}, seed, 16, true)
		if r1a.compile_exact { r1_w6_ex += 1 }; r1_w6_pm += r1a.compiled_acc_pm
		if r1b.compile_exact { r1_w16_ex += 1 }; r1_w16_pm += r1b.compiled_acc_pm
		r1_tt_pm += r1b.tt_acc_pm; r1_unobs += r1b.unobserved; r1_contr += r1b.contradictory

		// R02: Serial CS -> GW vs GW-only vs corrupted-lag control
		r2 := mg2.mg2_run_r02_cs_gw(1 + (s % 8), seed, 0, 0)
		r2b := mg2.mg2_run_r02_cs_gw(1 + (s % 8), seed, 0, 1)
		if r2.lag_exact { r2_ex += 1 }
		r2_csgw_pm += r2.cs_gw_acc_pm; r2_gw_pm += r2.gw_only_acc_pm; r2_bad_pm += r2b.cs_gw_acc_pm

		// R03: Blind-support JESTER-V2 -> GW vs passive GW vs feature-removed control
		sup := sup_list[s % 6]
		r3 := mg2.mg2_run_r03_blind_jester(sup, seed, false)
		r3d := mg2.mg2_run_r03_blind_jester(sup, seed, true)
		if r3.support_exact { r3_ex += 1 }
		r3_pass_pm += r3.passive_gw_pm; r3_jgw_pm += r3.jester_gw_pm; r3_drop_pm += r3d.jester_gw_pm; r3_q_sum += int(r3.queries_billed)

		// R05: Actual acquired GW lattice -> HOLO -> destroy leaf -> virgin replace
		r5 := mg2.mg2_run_r05_gw_holo_regen({0, 9, 17, 25}, seed, s % 7, false)
		r5_orig_pm += r5.orig_acc_pm; r5_dest_pm += r5.destroyed_acc_pm; r5_reg_pm += r5.regen_acc_pm
		if r5.exact_feature_match { r5_exact_feat += 1 }
	}

	pb := strings.builder_make(); defer strings.builder_destroy(&pb)
	fmt.sbprintf(&pb,
		"reaction,seeds,primary_pm,control_pm,exact_count,aux_metric,status\nR01_GW_x_PW_w6,%d,%d,%d,%d,%d,completed\nR01_GW_x_PW_w16_div,%d,%d,%d,%d,%d,completed\nR02_CS_to_GW,%d,%d,%d,%d,%d,completed\nR03_BLIND_JESTER_to_GW,%d,%d,%d,%d,%d,completed\nR04_SHARED_CAP_F_plus_E,3,%d,0,%d,%d,completed\nR05_GW_HOLO_REGEN,%d,%d,%d,%d,%d,completed\n",
		SEEDS, r1_w6_pm / SEEDS, r1_tt_pm / SEEDS, r1_w6_ex, r1_unobs,
		SEEDS, r1_w16_pm / SEEDS, r1_tt_pm / SEEDS, r1_w16_ex, r1_contr,
		SEEDS, r2_csgw_pm / SEEDS, r2_gw_pm / SEEDS, r2_ex, r2_bad_pm / SEEDS,
		SEEDS, r3_jgw_pm / SEEDS, r3_pass_pm / SEEDS, r3_ex, r3_q_sum,
		int(r4.shared_mdl_saved), r4.leaves_conserved, r4.total_drifts,
		SEEDS, r5_reg_pm / SEEDS, r5_dest_pm / SEEDS, r5_exact_feat, r5_orig_pm / SEEDS)
	write_file_str(OUT_DIR + "/PRIMARY-REACTIONS-A002.csv", strings.to_string(pb))

	// 3. Real 8-Way Infrastructure Factorial (A000..A111, ZERO synthetic bonuses!)
	ib := strings.builder_make(); defer strings.builder_destroy(&ib)
	fmt.sbprintf(&ib, "id,axon,dendrite,tubulina,real_acc_pm,events_ok,events_blocked,pruned_links,credits_arrived,credits_denied,ledger_balanced\n")
	for m in 0 ..< 8 {
		r := mg2.mg2_run_infra_real((m & 4) != 0, (m & 2) != 0, (m & 1) != 0, {0, 9, 17, 25}, 0x2026_1224)
		fmt.sbprintf(&ib, "%s,%v,%v,%v,%d,%d,%d,%d,%d,%d,%v\n",
			r.id, r.use_axon, r.use_dendrite, r.use_tubulina, r.real_acc_pm,
			r.events_ok, r.events_blocked, r.pruned_links, r.credits_arrived, r.credits_denied, r.ledger_balanced)
	}
	// Causal negative controls appended explicitly
	blk_a := mg2.mg2_run_infra_real(true, false, false, {0, 9, 17, 25}, 0x2026_1224, true, -1, false)
	prn_d := mg2.mg2_run_infra_real(false, true, false, {0, 9, 17, 25}, 0x2026_1224, false, 0, false)
	blk_t := mg2.mg2_run_infra_real(false, false, true, {0, 9, 17, 25}, 0x2026_1224, false, -1, true)
	fmt.sbprintf(&ib, "CTRL_AXON_BLOCKED,true,false,false,%d,%d,%d,%d,%d,%d,%v\n", blk_a.real_acc_pm, blk_a.events_ok, blk_a.events_blocked, blk_a.pruned_links, blk_a.credits_arrived, blk_a.credits_denied, blk_a.ledger_balanced)
	fmt.sbprintf(&ib, "CTRL_DEND_PRUNED,false,true,false,%d,%d,%d,%d,%d,%d,%v\n", prn_d.real_acc_pm, prn_d.events_ok, prn_d.events_blocked, prn_d.pruned_links, prn_d.credits_arrived, prn_d.credits_denied, prn_d.ledger_balanced)
	fmt.sbprintf(&ib, "CTRL_TUB_BLOCKED,false,false,true,%d,%d,%d,%d,%d,%d,%v\n", blk_t.real_acc_pm, blk_t.events_ok, blk_t.events_blocked, blk_t.pruned_links, blk_t.credits_arrived, blk_t.credits_denied, blk_t.ledger_balanced)
	write_file_str(OUT_DIR + "/INFRASTRUCTURE-FACTORIAL-A002.csv", strings.to_string(ib))

	// 4. Optional Principal Extended Sweep (e.g. --principal 4200 for full 70-min run!)
	ext_iters: u64 = 0
	if target_s > 0 {
		target_ns := i64(target_s) * 1_000_000_000
		for {
			sd := u64(0xE000_0000 + ext_iters * 257)
			_ = mg2.mg2_run_r01_gw_pw({0, 9, 17, 25}, sd, 16, true)
			_ = mg2.mg2_run_r02_cs_gw(1 + int(ext_iters & 7), sd, 5, 0)
			_ = mg2.mg2_run_r03_blind_jester(sup_list[int(ext_iters) % 6], sd, false)
			_ = mg2.mg2_run_r05_gw_holo_regen({0, 9, 17, 25}, sd, int(ext_iters % 7), false)
			ext_iters += 1
			if (ext_iters & 7) == 0 && i64(time.duration_nanoseconds(time.tick_since(t0))) >= target_ns {
				break
			}
		}
	}

	// 5. Cold-H full mutable-state continuation receipt
	lat_s, _, _, _ := mg2.mg2_train_lattice(fano[:], 2, 1, {0, 9, 17, 25}, 0x2026_1224)
	snap := mg2.Mg2_Snapshot{
		tick = 8192, lat = lat_s, bits_t = {0, 9, 17, 25}, seed = 0x2026_1224,
		ledger = mg2.Mg2_Ledger{initial = 1024, available = 512, consumed = 512},
	}
	ch := mg2.mg2_run_coldh_check(&snap)
	fhb, ehb: [64]u8
	hb := strings.builder_make(); defer strings.builder_destroy(&hb)
	fmt.sbprintf(&hb,
		"{{\n  \"schema\": \"MORPHOGEOMETRIA-A002-COLDH-V01\",\n  \"abi_version\": \"0x%08x\",\n  \"state_bytes\": %d,\n  \"frontier_digest\": \"%s\",\n  \"envelope_digest\": \"%s\",\n  \"seal_verdict\": \"%v\",\n  \"verify_ok\": \"%v\",\n  \"verify_tamper\": \"%v\",\n  \"verify_broken_chain\": \"%v\",\n  \"reject_malformed\": %v,\n  \"reject_ledger\": %v,\n  \"restore_exact\": %v,\n  \"pred_parity\": %v,\n  \"verified\": %v\n}}\n",
		ch.abi_version, ch.state_bytes, hex32(ch.frontier_digest, &fhb), hex32(ch.envelope_digest, &ehb),
		ch.seal_verdict, ch.verify_ok, ch.verify_tamper, ch.verify_broken,
		ch.reject_malformed, ch.reject_ledger, ch.restore_exact, ch.pred_parity, ch.verified)
	write_file_str(OUT_DIR + "/COLDH-CONTINUATION-RECEIPT.json", strings.to_string(hb))

	if !ch.verified || r4.total_drifts != 0 { os.exit(1) }
	ms := u64(time.duration_milliseconds(time.tick_since(t0)))
	fmt.printfln("MORPHOGEOMETRIA_A002_OK elapsed_ms=%d ext_iters=%d t21_fano=%d/21 t21_ring=%d/21 t21_star=%d/21 t21_pyr=%d/21 r1_w6=%d(%d/64) r1_w16=%d(%d/64) r2=%d(%d/64) r3=%d(%d/64,q=%d) r4_drifts=%d r5=%d(feat=%d/64) coldh=%v",
		ms, ext_iters, fano_21_ok, ring_21_ok, star_21_ok, pyr_21_ok,
		r1_w6_pm / SEEDS, r1_w6_ex, r1_w16_pm / SEEDS, r1_w16_ex,
		r2_csgw_pm / SEEDS, r2_ex, r3_jgw_pm / SEEDS, r3_ex, r3_q_sum, r4.total_drifts, r5_reg_pm / SEEDS, r5_exact_feat, ch.verified)
}
