package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:time"
import gw "../src"

@(private) g_cli_tw: gw.GW_TinyWing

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
	defer {
		context.allocator = orig
		mem.tracking_allocator_destroy(&track)
	}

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
		case "--cold-write":
			cold_write = true
		case "--cold-verify":
			cold_verify = true
		case "--cold-corrupt-verify":
			cold_corrupt_verify = true
		}
	}

	mother := gw.gw_make_mother()
	mother_sha := gw.gw_mother_sha256(&mother)
	mother_hex := gw.gw_hex32(mother_sha)
	base_cap := gw.GW_Capsule_64{
		knob_packed   = 0x0F,
		skill_slots   = [4]u8{1, 2, 3, 4},
		skill_cap     = 4,
		skill_cnt     = 4,
		faculty_flags = 0x000F,
		incarnation   = 1,
		policy_id     = gw.GW_POLICY_ID,
		lineage_tag   = 0x4757_5445_0001_A001,
		seq           = 1,
	}
	base_rec, rok := gw.gw_ocellus_emit_discovery(
		0x4757_A001, 10000, 10000,
		gw.Causal_Stamp{source_epoch = 4096, available_epoch = 4096, origin_root = 0x4757_0001},
		0x4757_C01D_0001, 2024, 0x00FF_FFFF, true,
	)
	assert(rok)

	if cold_write {
		assert(cold_dir != "")
		res := gw.gw_cold_write(cold_dir, &mother, &base_cap, &base_rec, &g_cli_tw)
		fmt.printfln("COLD_WRITE ok=%v abi=0x%08x records=%d inc=%d mother_ok=%v receipt_ok=%v replay_ok=%d/%d shifts=%d digest=0x%016x cap_sha=%s",
			res.ok, res.envelope_abi, res.record_count, res.incarnation_written, res.mother_ok, res.receipt_ok,
			res.replay_bits_ok, res.replay_bits_tot, res.replay_shifts, res.replay_etho_digest, string(res.digest_hex[:]))
		if !res.ok { os.exit(2) }
		return
	}
	if cold_verify {
		assert(cold_dir != "")
		res := gw.gw_cold_verify(cold_dir, &mother, &base_rec, &g_cli_tw)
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
		res := gw.gw_cold_verify(cold_dir, &mother, &base_rec, &g_cli_tw)
		fmt.printfln("COLD_CORRUPT_VERIFY rejected=%v ok=%v mother_ok=%v receipt_ok=%v",
			!res.ok, res.ok, res.mother_ok, res.receipt_ok)
		if res.ok { os.exit(4) }
		return
	}

	assert(out_dir != "")
	_ = os.make_directory_all(out_dir)

	t0 := time.tick_now()
	v3_sb: strings.Builder
	v4_sb: strings.Builder
	strings.builder_init(&v3_sb)
	strings.builder_init(&v4_sb)
	defer strings.builder_destroy(&v3_sb)
	defer strings.builder_destroy(&v4_sb)

	sum := gw.gw_run_all_suites(&v3_sb, &v4_sb, &mother)
	dur_ns := time.duration_nanoseconds(time.tick_since(t0))

	// Check Mother immutability after full run.
	mother_after_hex := gw.gw_hex32(gw.gw_mother_sha256(&mother))
	mother_immutable := (mother_after_hex == mother_hex)

	write_text(out_dir, "GLASSWING-TEMPEST-A001-V3.csv", strings.to_string(v3_sb))
	write_text(out_dir, "GLASSWING-TEMPEST-A001-V4.csv", strings.to_string(v4_sb))
	strings.builder_destroy(&v3_sb)
	strings.builder_destroy(&v4_sb)
	v3_sb = {}
	v4_sb = {}
	free_all(context.temp_allocator)
	live_after_csv := len(track.allocation_map)

	// Emit GATE-RECEIPT.json (deterministic, zero timestamps).
	gr_sb: strings.Builder
	strings.builder_init(&gr_sb)
	defer strings.builder_destroy(&gr_sb)
	fmt.sbprintf(&gr_sb,
`{{
  "schema": "glasswing-tempest-a001-gate-receipt-v1",
  "tag": "Tempest",
  "campaign": "ginger-kitsune-odin-lab-v01",
  "run_slug": "glasswing-tempest-a001",
  "attempt": "a001",
  "authority": "proposed",
  "scientific_qualification": "HOLD",
  "scientific_passing_gate": "NONE",
  "review_kind": "ai_only_self_audit",
  "mother_sha256": "%s",
  "mother_immutable": %v,
  "sizeof_mother": %d,
  "sizeof_capsule_64": %d,
  "sizeof_event_32": %d,
  "sizeof_ocellus_receipt": %d,
  "sizeof_bool_tensor_3": %d,
  "sizeof_bool_tensor_4": %d,
  "sizeof_support_lut_6": %d,
  "sizeof_mini_hist": %d,
  "sizeof_fallback_scratch": %d,
  "sizeof_shortlist_pool": %d,
  "sizeof_shortlist_sim_learner": %d,
  "sizeof_tiny_wing": %d,
  "sizeof_meta_wing_v4": %d,
  "index_pair_count": %d,
  "index_triple_count": %d,
  "index_quad_count": %d,
  "v3_rows": %d,
  "v4_rows": %d,
  "v3_leakage_ok": %d,
  "v4_leakage_ok": %d,
  "v3_3xor_disj_exact": %d,
  "gauge_13_equiv": %d,
  "gauge_swap_ext_diffs": %d,
  "v4_4xor_disj_exact": %d,
  "v4_lut6_all_full": %d,
  "v4_metawing_tail512_bps": %d,
  "v4_metawing_cost": %d,
  "v4_metawing_sh_hits": %d,
  "v4_metawing_alarms": %d,
  "v4_3layer_l2_bps": %d,
  "v4_3layer_l3_bps": %d,
  "v4_3layer_word_bps": %d,
  "v4_3layer_lin_bps": %d,
  "ocellus_checks": {{
    "gauge_13_tie_confirmed": %v,
    "gauge_swap_tie_confirmed": %v,
    "causal_refused": %v,
    "missing_witness_refused": %v,
    "missing_hyp_contested": %v,
    "dormant_shelter_neither": %v,
    "s256_perm_invariant": %v
  }},
  "live_allocs_after_csv_free": %d,
  "bad_frees": %d
}}
`,
		string(mother_hex[:]), mother_immutable,
		size_of(gw.GW_Mother_Constitutional_State), size_of(gw.GW_Capsule_64), size_of(gw.GW_Event_32),
		size_of(gw.Ocellus_Receipt), size_of(gw.GW_BoolTensor3), size_of(gw.GW_BoolTensor4),
		size_of(gw.GW_SupportLut6), size_of(gw.GW_MiniHist), size_of(gw.GW_FallbackScratch),
		size_of(gw.GW_ShortlistPool), size_of(gw.GW_ShortlistSimLearner),
		size_of(gw.GW_TinyWing), size_of(gw.GW_MetaWingV4),
		sum.index_pair_count, sum.index_triple_count, sum.index_quad_count,
		sum.v3_rows, sum.v4_rows, sum.v3_leakage_ok, sum.v4_leakage_ok,
		sum.v3_3xor_disj_exact, sum.gauge_13_equiv, sum.gauge_swap_ext_diffs,
		sum.v4_4xor_disj_exact, sum.v4_lut6_all_full,
		sum.v4_metawing_tail512, sum.v4_metawing_cost, sum.v4_metawing_sh_hits, sum.v4_metawing_alarms,
		sum.v4_3layer_l2_bps, sum.v4_3layer_l3_bps, sum.v4_3layer_word_bps, sum.v4_3layer_lin_bps,
		sum.ocellus.gauge_13_tie_confirmed, sum.ocellus.gauge_swap_tie_confirmed,
		sum.ocellus.causal_refused, sum.ocellus.missing_witness_refused,
		sum.ocellus.missing_hyp_contested, sum.ocellus.dormant_shelter_neither,
		sum.ocellus.s256_perm_invariant,
		live_after_csv, len(track.bad_free_array),
	)
	write_text(out_dir, "GATE-RECEIPT.json", strings.to_string(gr_sb))
	strings.builder_destroy(&gr_sb)
	gr_sb = {}

	// Emit GLASSWING-TEMPEST-A001-OCELLUS.json (deterministic receipt dump).
	oc_sb: strings.Builder
	strings.builder_init(&oc_sb)
	defer strings.builder_destroy(&oc_sb)
	strings.write_string(&oc_sb, "{\n  \"schema\": \"glasswing-tempest-a001-ocellus-v1\",\n  \"abi_size_bytes\": 64,\n  \"abi_align_bytes\": 64,\n  \"receipts\": [\n")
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
	write_text(out_dir, "GLASSWING-TEMPEST-A001-OCELLUS.json", strings.to_string(oc_sb))
	strings.builder_destroy(&oc_sb)
	oc_sb = {}

	// Emit GLASSWING-TEMPEST-A001-ETHOGRAM.json (deterministic summary).
	et_sb: strings.Builder
	strings.builder_init(&et_sb)
	defer strings.builder_destroy(&et_sb)
	fmt.sbprintf(&et_sb,
`{{
  "schema": "glasswing-tempest-a001-ethogram-v1",
  "tag": "Tempest",
  "zero_float_locked": true,
  "mother_sha256": "%s",
  "v3_rows": %d,
  "v4_rows": %d,
  "ocellus_receipt_count": %d,
  "tiny_wing_bytes": %d,
  "shortlist_sim_bytes": %d,
  "meta_wing_v4_bytes": %d,
  "v4_metawing_tail512_bps": %d,
  "v4_metawing_cost": %d
}}
`,
		string(mother_hex[:]), sum.v3_rows, sum.v4_rows, sum.ocellus.count,
		size_of(gw.GW_TinyWing), size_of(gw.GW_ShortlistSimLearner), size_of(gw.GW_MetaWingV4),
		sum.v4_metawing_tail512, sum.v4_metawing_cost,
	)
	write_text(out_dir, "GLASSWING-TEMPEST-A001-ETHOGRAM.json", strings.to_string(et_sb))
	strings.builder_destroy(&et_sb)
	et_sb = {}

	// Non-deterministic timing sidecar kept separate (MALLABOR-a002 convention).
	ts_sb: strings.Builder
	strings.builder_init(&ts_sb)
	defer strings.builder_destroy(&ts_sb)
	fmt.sbprintf(&ts_sb, "{{\"schema\":\"glasswing-tempest-a001-timing-v1\",\"elapsed_ns\":%d}}\n", dur_ns)
	write_text(out_dir, "GLASSWING-TEMPEST-A001-TIMING-SIDECAR.json", strings.to_string(ts_sb))
	strings.builder_destroy(&ts_sb)
	ts_sb = {}
	free_all(context.temp_allocator)

	fmt.printfln("GLASSWING_TEMPEST_A001_OK v3_rows=%d v4_rows=%d leaks=%d bad_frees=%d elapsed_ms=%d",
		sum.v3_rows, sum.v4_rows, len(track.allocation_map), len(track.bad_free_array), dur_ns / 1_000_000)
}
