package main

import "core:crypto/sha2"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import al "../src"

SNAP_MAGIC :: u32(0x414C_5331) // "ALS1"

write_snapshot :: proc(path: string, cryo: ^al.Attn_Law_Cryo_State_64, recs: []al.Attn_Law_Receipt_64) -> bool {
	// Layout: [4B magic][4B n_recs][64B cryo][n_recs * 64B receipts][32B sha256]
	body_len := 8 + 64 + len(recs) * 64
	buf := make([]u8, body_len + 32)
	defer delete(buf)
	m := SNAP_MAGIC
	nr := u32(len(recs))
	for i in 0 ..< 4 { buf[i] = u8(m >> uint(i * 8)) }
	for i in 0 ..< 4 { buf[4 + i] = u8(nr >> uint(i * 8)) }
	cb := transmute([64]u8)cryo^
	for i in 0 ..< 64 { buf[8 + i] = cb[i] }
	for ri in 0 ..< len(recs) {
		rb := transmute([64]u8)recs[ri]
		off := 72 + ri * 64
		for i in 0 ..< 64 { buf[off + i] = rb[i] }
	}
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, buf[:body_len])
	sha2.final(&ctx, buf[body_len:])
	return os.write_entire_file(path, buf) == nil
}

verify_snapshot_file :: proc(path: string) -> bool {
	data, err := os.read_entire_file(path, context.allocator)
	if err != nil { return false }
	defer delete(data)
	if len(data) < 8 + 64 + 32 { return false }
	m := u32(data[0]) | (u32(data[1]) << 8) | (u32(data[2]) << 16) | (u32(data[3]) << 24)
	nr := u32(data[4]) | (u32(data[5]) << 8) | (u32(data[6]) << 16) | (u32(data[7]) << 24)
	if m != SNAP_MAGIC { return false }
	body_len := 8 + 64 + int(nr) * 64
	if len(data) != body_len + 32 { return false }
	dig: [32]u8
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, data[:body_len])
	sha2.final(&ctx, dig[:])
	for i in 0 ..< 32 { if dig[i] != data[body_len + i] { return false } }
	recs := make([]al.Attn_Law_Receipt_64, int(nr))
	defer delete(recs)
	for ri in 0 ..< int(nr) {
		rb: [64]u8
		off := 72 + ri * 64
		for i in 0 ..< 64 { rb[i] = data[off + i] }
		recs[ri] = transmute(al.Attn_Law_Receipt_64)rb
	}
	ok, _ := al.verify_receipt_chain(al.AL_CHAIN_SEED, recs)
	return ok
}

main :: proc() {
	out_dir := "C:/orraea-odin-target/attn-law-a001/run1"
	verify_path := ""
	do_byte_flip := false
	for arg in os.args[1:] {
		if strings.has_prefix(arg, "--out=") {
			out_dir = arg[len("--out="):]
		} else if strings.has_prefix(arg, "--verify-snapshot=") {
			verify_path = arg[len("--verify-snapshot="):]
		} else if arg == "--byte-flip" {
			do_byte_flip = true
		}
	}

	if verify_path != "" {
		if verify_snapshot_file(verify_path) {
			fmt.printf("SNAPSHOT_VERIFY=PASS (%s)\n", verify_path)
			os.exit(0)
		}
		fmt.printf("SNAPSHOT_VERIFY=FAIL (%s)\n", verify_path)
		os.exit(4)
	}

	t0 := time.now()
	rep := al.run_full_pass3()
	elapsed_us := i64(time.duration_microseconds(time.since(t0)))

	snap_path := fmt.tprintf("%s/attn_law_snapshot.bin", out_dir)
	snap_ok := write_snapshot(snap_path, &rep.cryo_end, rep.receipts[:])
	if !snap_ok {
		fmt.printf("ERROR: failed to write snapshot %s\n", snap_path)
		os.exit(2)
	}

	if do_byte_flip {
		raw, err := os.read_entire_file(snap_path, context.allocator)
		if err != nil { os.exit(2) }
		raw[80] ~= 0x01 // flip 1 bit inside receipt payload!
		bad_path := fmt.tprintf("%s/attn_law_snapshot_tampered.bin", out_dir)
		werr := os.write_entire_file(bad_path, raw)
		delete(raw)
		if werr != nil { os.exit(2) }
		clean_ok := verify_snapshot_file(snap_path)
		bad_ok := verify_snapshot_file(bad_path)
		fmt.printf("BYTE_FLIP_PROBE clean_ok=%v tampered_ok=%v\n", clean_ok, bad_ok)
		if !clean_ok || bad_ok { os.exit(1) }
		os.exit(4) // deliberate non-zero exit proving tamper detection!
	}

	// Write canonical JSON report (pure integer fields only — zero floats!)
	sb: strings.Builder
	strings.builder_init(&sb)
	defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb, "{{\n")
	fmt.sbprintf(&sb, "  \"campaign\": \"attn-law-a001\",\n")
	fmt.sbprintf(&sb, "  \"authority\": \"proposed\",\n")
	fmt.sbprintf(&sb, "  \"qualification\": \"HOLD\",\n")
	fmt.sbprintf(&sb, "  \"review\": \"ai_only_self_audit\",\n")
	fmt.sbprintf(&sb, "  \"elapsed_us\": %d,\n", elapsed_us)
	fmt.sbprintf(&sb, "  \"final_chain_root\": \"%016x\",\n", rep.final_root)
	fmt.sbprintf(&sb, "  \"at3_t1\": {{\n")
	fmt.sbprintf(&sb, "    \"dense_monopolist_killed\": %v, \"self_derived_inhib_match\": %v,\n", rep.t1.dense_monopolist_killed, rep.t1.self_derived_inhib_match)
	fmt.sbprintf(&sb, "    \"dense_inhib_fp_killed\": %v, \"dense_inhib_fp_silent\": %d,\n", rep.t1.dense_inhib_fp_killed, rep.t1.dense_inhib_fp_silent)
	fmt.sbprintf(&sb, "    \"sym_silent_credit\": %d, \"asym_silent_credit\": %d, \"asym_excit_credit\": %d,\n", rep.t1.sym_silent_credit, rep.t1.asym_silent_credit, rep.t1.asym_excit_credit)
	fmt.sbprintf(&sb, "    \"asym_net_adv\": %d, \"asym_abs_adv\": %d\n  }},\n", rep.t1.asym_net_adv, rep.t1.asym_abs_adv)
	fmt.sbprintf(&sb, "  \"at3_t2\": {{\n")
	fmt.sbprintf(&sb, "    \"unigram_pred\": %d, \"unigram_pos\": %d, \"unigram_pair_sum\": %d,\n", rep.t2.unigram_pred, rep.t2.unigram_pos, rep.t2.unigram_pair_sum)
	fmt.sbprintf(&sb, "    \"bigram_pred\": %d, \"bigram_pos\": %d, \"no_match_pred\": %d,\n", rep.t2.bigram_pred, rep.t2.bigram_pos, rep.t2.no_match_pred)
	fmt.sbprintf(&sb, "    \"br_flat_hits\": %d, \"br_belnap_only_hits\": %d, \"br_depth_only_hits\": %d, \"br_both_hits\": %d, \"br_total_pairs\": %d,\n", rep.t2.br_flat_hits, rep.t2.br_belnap_only_hits, rep.t2.br_depth_only_hits, rep.t2.br_both_hits, rep.t2.br_total_pairs)
	fmt.sbprintf(&sb, "    \"depth6_both_hits\": %d, \"depth6_total_pairs\": %d, \"unbal_flagged\": %v\n  }},\n", rep.t2.depth6_both_hits, rep.t2.depth6_total_pairs, rep.t2.unbal_flagged)
	fmt.sbprintf(&sb, "  \"at3_t3\": {{\n")
	fmt.sbprintf(&sb, "    \"noisy_status\": %d, \"noisy_axis\": %d, \"noisy_mask\": %d, \"noisy_64_exact\": %d,\n", rep.t3.noisy_status, rep.t3.noisy_axis, rep.t3.noisy_mask, rep.t3.noisy_64_exact)
	fmt.sbprintf(&sb, "    \"multi_status\": %d, \"multi_axis\": %d, \"multi_mask\": %d, \"multi_64_exact\": %d,\n", rep.t3.multi_status, rep.t3.multi_axis, rep.t3.multi_mask, rep.t3.multi_64_exact)
	fmt.sbprintf(&sb, "    \"oblique_status\": %d, \"oblique_axis\": %d, \"oblique_conserved_100\": %v, \"oblique_64_unaligned\": %d,\n", rep.t3.oblique_status, rep.t3.oblique_axis, rep.t3.oblique_conserved_100, rep.t3.oblique_64_unaligned)
	fmt.sbprintf(&sb, "    \"noise_status\": %d, \"noise_64_false_gov\": %d, \"noise_64_false_contest\": %d, \"drift_total\": %d\n  }},\n", rep.t3.noise_status, rep.t3.noise_64_false_gov, rep.t3.noise_64_false_contest, rep.t3.drift_total)
	fmt.sbprintf(&sb, "  \"at3_t4\": {{\n")
	fmt.sbprintf(&sb, "    \"eq7_mismatches\": %d, \"base_lglg_targets_6\": %d, \"base_lglg_64_hits_384\": %d, \"norm_lglg_64_hits_384\": %d, \"targets_in_shortlist\": %d, \"writer_tau_drops_count\": %d, \"overflow_guard_status\": %d,\n", rep.t4.eq7_mismatches, rep.t4.base_lglg_targets_6, rep.t4.base_lglg_64_hits_384, rep.t4.norm_lglg_64_hits_384, rep.t4.targets_in_shortlist, rep.t4.writer_tau_drops_count, rep.t4.overflow_guard_status)
	fmt.sbprintf(&sb, "    \"cryo_hits_300\": %d, \"cryo_scans_300\": %d, \"cryo_glitch_surv_12\": %d,\n", rep.t4.cryo_hits_300, rep.t4.cryo_scans_300, rep.t4.cryo_glitch_surv_12)
	fmt.sbprintf(&sb, "    \"stateless_hits_300\": %d, \"stateless_scans_300\": %d, \"stateless_glitch_surv_12\": %d,\n", rep.t4.stateless_hits_300, rep.t4.stateless_scans_300, rep.t4.stateless_glitch_surv_12)
	fmt.sbprintf(&sb, "    \"streak1_hits_300\": %d, \"streak1_scans_300\": %d,\n", rep.t4.streak1_hits_300, rep.t4.streak1_scans_300)
	fmt.sbprintf(&sb, "    \"cryo_3tick_burst_surv\": %d, \"cryo_3tick_burst_total\": %d,\n", rep.t4.cryo_3tick_burst_surv, rep.t4.cryo_3tick_burst_total)
	fmt.sbprintf(&sb, "    \"cryo_64_hits_sum\": %d, \"cryo_64_scans_sum\": %d, \"cryo_64_glitch_sum\": %d,\n", rep.t4.cryo_64_hits_sum, rep.t4.cryo_64_scans_sum, rep.t4.cryo_64_glitch_sum)
	fmt.sbprintf(&sb, "    \"stateless_64_hits_sum\": %d, \"stateless_64_scans_sum\": %d, \"stateless_64_glitch_sum\": %d, \"cryo_64_drift\": %d,\n", rep.t4.stateless_64_hits_sum, rep.t4.stateless_64_scans_sum, rep.t4.stateless_64_glitch_sum, rep.t4.cryo_64_drift)
	fmt.sbprintf(&sb, "    \"cbwa_ok\": %v, \"cbwa_bytes\": %d, \"cbwa_sha256\": \"", rep.t4.cbwa_ok, rep.t4.cbwa_bytes)
	for b in rep.t4.cbwa_sha256 { fmt.sbprintf(&sb, "%02x", b) }
	fmt.sbprintf(&sb, "\"\n  }},\n")
	fmt.sbprintf(&sb, "  \"at3_t5\": {{\n")
	fmt.sbprintf(&sb, "    \"drop_weak_err\": %d, \"drop_strong_err\": %d, \"rand64_weak_sum\": %d, \"rand64_strong_sum\": %d,\n", rep.t5.drop_weak_err, rep.t5.drop_strong_err, rep.t5.rand64_weak_sum, rep.t5.rand64_strong_sum)
	fmt.sbprintf(&sb, "    \"belnap_noninterf\": %v, \"belnap_veto_refuse\": %v\n  }},\n", rep.t5.belnap_noninterf, rep.t5.belnap_veto_refuse)
	fmt.sbprintf(&sb, "  \"receipts\": [\n")
	for i in 0 ..< len(rep.receipts) {
		rc := rep.receipts[i]
		fmt.sbprintf(&sb, "    {{\"epoch\": %d, \"organ\": %d, \"status\": %d, \"split\": %d, \"result\": %d, \"aux\": %d, \"delta_l1\": %d, \"resid_l1\": %d, \"root\": \"%016x\"}}%s\n",
			rc.state_epoch, int(rc.organ), rc.status, rc.split_axis, rc.result_u64, rc.aux_u64, rc.delta_l1_i64, rc.resid_l1_i64, rc.origin_root,
			"," if i < len(rep.receipts) - 1 else "")
	}
	fmt.sbprintf(&sb, "  ]\n}}\n")
	res_path := fmt.tprintf("%s/attn_law_results.json", out_dir)
	if os.write_entire_file(res_path, transmute([]u8)strings.to_string(sb)) != nil {
		fmt.printf("ERROR: failed to write %s\n", res_path)
		os.exit(2)
	}

	fmt.printf("==========================================================================\n")
	fmt.printf("ATTENTION-GEN2 · attn-law-a001 (elapsed=%d us, root=%016x)\n", elapsed_us, rep.final_root)
	fmt.printf("==========================================================================\n")
	fmt.printf("  AT3-T1 Silence/Cap   : mono_kill=%v self_inhib=%v fp_kill=%v sym_sil=%d asym_sil=%d excit=%d net=%d abs=%d\n",
		rep.t1.dense_monopolist_killed, rep.t1.self_derived_inhib_match, rep.t1.dense_inhib_fp_killed,
		rep.t1.sym_silent_credit, rep.t1.asym_silent_credit, rep.t1.asym_excit_credit, rep.t1.asym_net_adv, rep.t1.asym_abs_adv)
	fmt.printf("  AT3-T2 sconv/Bracket : uni=%d@%d bi=%d@%d nm=%d | d4=[flat:%d bel:%d dep:%d both:%d]/%d d6=%d/%d unbal=%v\n",
		rep.t2.unigram_pred, rep.t2.unigram_pos, rep.t2.bigram_pred, rep.t2.bigram_pos, rep.t2.no_match_pred,
		rep.t2.br_flat_hits, rep.t2.br_belnap_only_hits, rep.t2.br_depth_only_hits, rep.t2.br_both_hits, rep.t2.br_total_pairs,
		rep.t2.depth6_both_hits, rep.t2.depth6_total_pairs, rep.t2.unbal_flagged)
	fmt.printf("  AT3-T3 CONTESTED     : noisy=(%d,%d,0x%x %d/64) multi=(%d,%d,0x%x %d/64) obl=(%d,%d %d/64 cons=%v) noise=%d (fgov=%d fcon=%d) drift=%d\n",
		rep.t3.noisy_status, rep.t3.noisy_axis, rep.t3.noisy_mask, rep.t3.noisy_64_exact,
		rep.t3.multi_status, rep.t3.multi_axis, rep.t3.multi_mask, rep.t3.multi_64_exact,
		rep.t3.oblique_status, rep.t3.oblique_axis, rep.t3.oblique_64_unaligned, rep.t3.oblique_conserved_100,
		rep.t3.noise_status, rep.t3.noise_64_false_gov, rep.t3.noise_64_false_contest, rep.t3.drift_total)
	fmt.printf("  AT3-T4 512+Cryo      : eq7_mm=%d base_lglg=%d/6(%d/384) norm_lglg=%d/6(%d/384) wtau_drop=%d ov_st=%d | cryo=%d/300(%d sc,%d/12 gl) sl=%d/300(%d sc,%d/12 gl) burst3=%d/%d\n",
		rep.t4.eq7_mismatches, rep.t4.base_lglg_targets_6, rep.t4.base_lglg_64_hits_384,
		rep.t4.targets_in_shortlist, rep.t4.norm_lglg_64_hits_384,
		rep.t4.writer_tau_drops_count, rep.t4.overflow_guard_status,
		rep.t4.cryo_hits_300, rep.t4.cryo_scans_300, rep.t4.cryo_glitch_surv_12,
		rep.t4.stateless_hits_300, rep.t4.stateless_scans_300, rep.t4.stateless_glitch_surv_12,
		rep.t4.cryo_3tick_burst_surv, rep.t4.cryo_3tick_burst_total)
	fmt.printf("  AT3-T4 64-Seed       : cryo=%d/19200(%d sc,%d/768 gl,drift=%d) vs sl=%d/19200(%d sc,%d/768 gl) | cbwa=%v(%d B)\n",
		rep.t4.cryo_64_hits_sum, rep.t4.cryo_64_scans_sum, rep.t4.cryo_64_glitch_sum, rep.t4.cryo_64_drift,
		rep.t4.stateless_64_hits_sum, rep.t4.stateless_64_scans_sum, rep.t4.stateless_64_glitch_sum,
		rep.t4.cbwa_ok, rep.t4.cbwa_bytes)
	fmt.printf("  AT3-T5 Potency/NI    : weak_err=%d strong_err=%d rand64=(%d vs %d) belnap_ni=%v veto_ref=%v\n",
		rep.t5.drop_weak_err, rep.t5.drop_strong_err, rep.t5.rand64_weak_sum, rep.t5.rand64_strong_sum,
		rep.t5.belnap_noninterf, rep.t5.belnap_veto_refuse)
}
