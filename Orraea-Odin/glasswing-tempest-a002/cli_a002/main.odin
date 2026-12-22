package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:time"
import gw "../src"

@(private) g_cli_tw_ch: gw.GW_TinyWing

write_text :: proc(dir, name, content: string) {
	p, err := filepath.join({dir, name}, context.temp_allocator)
	assert(err == nil)
	werr := os.write_entire_file(p, transmute([]u8)content)
	assert(werr == nil)
}

main :: proc() {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig; mem.tracking_allocator_destroy(&track) }

	args := os.args[1:]
	out_dir := ""
	cold_dir := ""
	cold_write := false
	cold_verify := false
	cold_corrupt_verify := false

	for i := 0; i < len(args); i += 1 {
		switch args[i] {
		case "--out-dir":
			if i + 1 < len(args) { i += 1; out_dir = args[i] }
		case "--cold-dir":
			if i + 1 < len(args) { i += 1; cold_dir = args[i] }
		case "--cold-write": cold_write = true
		case "--cold-verify": cold_verify = true
		case "--cold-corrupt-verify": cold_corrupt_verify = true
		}
	}

	mother := gw.gw_make_mother()
	mother_hex := gw.gw_hex32(gw.gw_mother_sha256(&mother))
	base_cap := gw.GW_Capsule_64{
		knob_packed   = 0x0F,
		skill_slots   = [4]u8{1, 2, 3, 4},
		skill_cap     = 4,
		skill_cnt     = 4,
		faculty_flags = 0x001F,
		incarnation   = 2,
		policy_id     = gw.GW_POLICY_ID,
		lineage_tag   = 0x4757_5445_0001_A002,
		seq           = 2,
	}
	base_rec, rok := gw.gw_ocellus_emit_lut6_escalated(
		0x4757_A002, 32, 0x4757_C01D_0002,
		gw.Causal_Stamp{source_epoch = 4096, available_epoch = 4096, origin_root = 0x4757_0002},
		202, true,
	)
	assert(rok)

	if cold_write {
		assert(cold_dir != "")
		res := gw.gw_cold_write(cold_dir, &mother, &base_cap, &base_rec, &g_cli_tw_ch)
		fmt.printfln("COLD_WRITE ok=%v abi=0x%08x records=%d inc=%d mother_ok=%v receipt_ok=%v replay_ok=%d/%d shifts=%d digest=0x%016x cap_sha=%s",
			res.ok, res.envelope_abi, res.record_count, res.incarnation_written, res.mother_ok, res.receipt_ok,
			res.replay_bits_ok, res.replay_bits_tot, res.replay_shifts, res.replay_etho_digest, string(res.digest_hex[:]))
		if !res.ok { os.exit(2) }
		return
	}
	if cold_verify {
		assert(cold_dir != "")
		res := gw.gw_cold_verify(cold_dir, &mother, &base_rec, &g_cli_tw_ch)
		fmt.printfln("COLD_VERIFY ok=%v abi=0x%08x records=%d inc=%d->%d reopen_bytes=%d reopen_sha=%d live_h=%d mother_ok=%v receipt_ok=%v replay_ok=%d/%d shifts=%d digest=0x%016x cap_sha=%s",
			res.ok, res.envelope_abi, res.record_count, res.incarnation_written, res.incarnation_reopened,
			res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles,
			res.mother_ok, res.receipt_ok, res.replay_bits_ok, res.replay_bits_tot, res.replay_shifts,
			res.replay_etho_digest, string(res.digest_hex[:]))
		if !res.ok { os.exit(3) }
		return
	}
	if cold_corrupt_verify {
		assert(cold_dir != "")
		res := gw.gw_cold_verify(cold_dir, &mother, &base_rec, &g_cli_tw_ch)
		fmt.printfln("COLD_CORRUPT_VERIFY rejected=%v ok=%v mother_ok=%v receipt_ok=%v",
			!res.ok, res.ok, res.mother_ok, res.receipt_ok)
		if res.ok { os.exit(4) }
		return
	}

	assert(out_dir != "")
	_ = os.make_directory_all(out_dir)

	t0 := time.tick_now()
	v5_sb: strings.Builder
	strings.builder_init(&v5_sb)
	sum := gw.gw_run_v5_all(&v5_sb, &mother)
	dur_ns := time.duration_nanoseconds(time.tick_since(t0))

	mother_after_hex := gw.gw_hex32(gw.gw_mother_sha256(&mother))
	mother_immutable := (mother_after_hex == mother_hex)

	write_text(out_dir, "GLASSWING-TEMPEST-A002-V5.csv", strings.to_string(v5_sb))
	strings.builder_destroy(&v5_sb)
	free_all(context.temp_allocator)
	live_after_csv := len(track.allocation_map)

	gr_sb: strings.Builder
	strings.builder_init(&gr_sb)
	fmt.sbprintf(&gr_sb,
`{{
  "schema": "glasswing-tempest-a002-gate-receipt-v1",
  "tag": "Tempest",
  "campaign": "ginger-kitsune-odin-lab-v01",
  "run_slug": "glasswing-tempest-a002",
  "attempt": "a002",
  "authority": "proposed",
  "scientific_qualification": "HOLD",
  "review_kind": "ai_only_self_audit",
  "mother_sha256": "%s",
  "mother_immutable": %v,
  "sizeof_tiny_wing_v5": %d,
  "sizeof_tiny_wing_a001": %d,
  "sizeof_bool_tensor_3": %d,
  "sizeof_t3_bank_10_i8": %d,
  "sizeof_support_lut_6": %d,
  "sizeof_cusum_gate": %d,
  "sizeof_two_speed_cusum": %d,
  "v5_rows": %d,
  "leakage_5k_ok": %d,
  "stat_fa_single": %d,
  "stat_fa_fast": %d,
  "stat_fa_slow": %d,
  "abrupt_det": %d,
  "abrupt_mean_lat_x100": %d,
  "ramp_a001_det": %d,
  "ramp_a001_last256_bps": %d,
  "ramp_oneshot_last256_bps": %d,
  "ramp_v5_det": %d,
  "ramp_v5_relock": %d,
  "ramp_v5_last256_bps": %d,
  "mild20_single_det": %d,
  "mild20_tsc_det": %d,
  "decoy_off_exact": %d,
  "decoy_anti_exact": %d,
  "decoy_dual_exact": %d,
  "ov2_dual_exact": %d,
  "t3_full_off_exact": %d,
  "t3_full_anti_exact": %d,
  "t3_full_dual_exact": %d,
  "t3_full_total": %d,
`,
		string(mother_hex[:]), mother_immutable,
		sum.tw5_bytes, sum.tw4_bytes, sum.bt3_bytes, sum.t3bank_bytes, sum.lut6_bytes, sum.cusum_bytes, sum.tsc_bytes,
		sum.rows, sum.leakage_5k_ok,
		sum.stat_fa_single, sum.stat_fa_fast, sum.stat_fa_slow,
		sum.abrupt_det, sum.abrupt_mean_lat_x100,
		sum.ramp_a001_det, sum.ramp_a001_last256_bps, sum.ramp_oneshot_last256,
		sum.ramp_v5_det, sum.ramp_v5_relock, sum.ramp_v5_last256_bps,
		sum.mild20_single_det, sum.mild20_tsc_det,
		sum.decoy_off_exact, sum.decoy_anti_exact, sum.decoy_dual_exact, sum.ov2_dual_exact,
		sum.t3_full_off_exact, sum.t3_full_anti_exact, sum.t3_full_dual_exact, sum.t3_full_total,
	)
	fmt.sbprintf(&gr_sb,
`  "pure3xor_v4_last256_bps": %d,
  "pure3xor_v5_last256_bps": %d,
  "joint_v4_last256_bps": %d,
  "joint_v5_last256_bps": %d,
  "unbal_v4_last256_bps": %d,
  "unbal_v5_last256_bps": %d,
  "paired_v4_last256_bps": %d,
  "paired_v5_last256_bps": %d,
  "newsk_v4_last256_bps": %d,
  "newsk_v5_last256_bps": %d,
  "ltf_true_maj5_esc": %d,
  "ltf_21111_bps": %d,
  "ltf_321mm_bps": %d,
  "ltf_42111_nores_bps": %d,
  "ltf_42111_nores_sup": %d,
  "ltf_42111_res_bps": %d,
  "ltf_42111_res_sup": %d,
  "nonmaj_mixed_bps": %d,
  "v55_torture_last256_bps": %d,
  "v55_torture_stall_cnt": %d,
  "mw4_tail512_bps": %d,
  "mw4_alarms": %d,
  "mw4_cost": %d,
  "mw5_tail512_bps": %d,
  "mw5_alarms": %d,
  "mw5_cost": %d,
  "mw5_sh_hits": %d,
  "mw5_fresh_tail512_bps": %d,
  "mw5_fresh_alarms": %d,
  "mw5_fresh_cost": %d,
  "ocellus_checks": {{
    "gauge_13_tie_confirmed": %v,
    "gauge_swap_tie_confirmed": %v,
    "causal_refused": %v,
    "missing_witness_refused": %v,
    "missing_hyp_contested": %v,
    "dormant_shelter_neither": %v,
    "s256_perm_invariant": %v,
    "cusum_settling_neither": %v,
    "lut6_escalation_witness": %v
  }},
  "live_allocs_after_csv_free": %d,
  "bad_frees": %d
}}
`,
		sum.pure3xor_v4_last256, sum.pure3xor_v5_last256,
		sum.joint_v4_last256, sum.joint_v5_last256,
		sum.unbal_v4_last256, sum.unbal_v5_last256,
		sum.paired_v4_last256, sum.paired_v5_last256,
		sum.newsk_v4_last256, sum.newsk_v5_last256,
		sum.ltf_true_maj5_esc, sum.ltf_21111_bps, sum.ltf_321mm_bps,
		sum.ltf_42111_nores_bps, sum.ltf_42111_nores_sup,
		sum.ltf_42111_res_bps, sum.ltf_42111_res_sup,
		sum.nonmaj_mixed_bps, sum.v55_torture_last256, sum.v55_torture_stall_cnt,
		sum.mw4_tail512_bps, sum.mw4_alarms, sum.mw4_cost,
		sum.mw5_tail512_bps, sum.mw5_alarms, sum.mw5_cost, sum.mw5_sh_hits,
		sum.mw5_fresh_tail512_bps, sum.mw5_fresh_alarms, sum.mw5_fresh_cost,
		sum.ocellus.gauge_13_tie_confirmed, sum.ocellus.gauge_swap_tie_confirmed,
		sum.ocellus.causal_refused, sum.ocellus.missing_witness_refused,
		sum.ocellus.missing_hyp_contested, sum.ocellus.dormant_shelter_neither,
		sum.ocellus.s256_perm_invariant, sum.ocellus.cusum_settling_neither, sum.ocellus.lut6_escalation_witness,
		live_after_csv, len(track.bad_free_array),
	)
	write_text(out_dir, "GATE-RECEIPT.json", strings.to_string(gr_sb))
	strings.builder_destroy(&gr_sb)

	oc_sb: strings.Builder
	strings.builder_init(&oc_sb)
	strings.write_string(&oc_sb, "{\n  \"schema\": \"glasswing-tempest-a002-ocellus-v1\",\n  \"abi_size_bytes\": 64,\n  \"abi_align_bytes\": 64,\n  \"receipts\": [\n")
	for i in 0..<sum.ocellus.count {
		r := sum.ocellus.receipts[i]
		comma := "," if i + 1 < sum.ocellus.count else ""
		fmt.sbprintf(&oc_sb,
			"    {{\"subject_a\": %d, \"subject_b\": %d, \"bound_lo\": %d, \"bound_hi\": %d, \"available_epoch\": %d, \"origin_and_witness\": %d, \"probe_cost\": %d, \"consult_mask\": %d, \"ocellus\": %d, \"belnap\": %d, \"identity\": %d, \"gear\": %d, \"flags\": %d}}%s\n",
			r.subject_a, r.subject_b, r.bound_lo, r.bound_hi, r.available_epoch,
			r.origin_and_witness, r.probe_cost, r.consult_mask,
			u8(r.ocellus), u8(r.belnap), u8(r.identity), r.gear, r.flags, comma,
		)
	}
	strings.write_string(&oc_sb, "  ]\n}\n")
	write_text(out_dir, "GLASSWING-TEMPEST-A002-OCELLUS.json", strings.to_string(oc_sb))
	strings.builder_destroy(&oc_sb)

	et_sb: strings.Builder
	strings.builder_init(&et_sb)
	fmt.sbprintf(&et_sb,
`{{
  "schema": "glasswing-tempest-a002-ethogram-v1",
  "tag": "Tempest",
  "zero_float_locked": true,
  "mother_sha256": "%s",
  "v5_rows": %d,
  "ocellus_receipt_count": %d,
  "tiny_wing_v5_bytes": %d,
  "tiny_wing_a001_bytes": %d,
  "ramp_v5_last256_bps": %d,
  "pure3xor_v5_last256_bps": %d,
  "v55_torture_last256_bps": %d,
  "mw5_tail512_bps": %d
}}
`,
		string(mother_hex[:]), sum.rows, sum.ocellus.count, sum.tw5_bytes, sum.tw4_bytes,
		sum.ramp_v5_last256_bps, sum.pure3xor_v5_last256, sum.v55_torture_last256, sum.mw5_tail512_bps,
	)
	write_text(out_dir, "GLASSWING-TEMPEST-A002-ETHOGRAM.json", strings.to_string(et_sb))
	strings.builder_destroy(&et_sb)

	ts_sb: strings.Builder
	strings.builder_init(&ts_sb)
	fmt.sbprintf(&ts_sb, "{{\"schema\":\"glasswing-tempest-a002-timing-v1\",\"elapsed_ns\":%d}}\n", dur_ns)
	write_text(out_dir, "GLASSWING-TEMPEST-A002-TIMING-SIDECAR.json", strings.to_string(ts_sb))
	strings.builder_destroy(&ts_sb)
	free_all(context.temp_allocator)

	fmt.printfln("GLASSWING_TEMPEST_A002_OK rows=%d tw5_bytes=%d leaks=%d bad_frees=%d elapsed_ms=%d",
		sum.rows, sum.tw5_bytes, len(track.allocation_map), len(track.bad_free_array), dur_ns / 1_000_000)
}
