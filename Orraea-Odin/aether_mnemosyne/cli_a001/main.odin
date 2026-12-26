package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import am "../src"

main :: proc() {
	if len(os.args) >= 4 && (os.args[1] == "--cold-write" || os.args[1] == "--cold-verify" || os.args[1] == "--cold-tamper") {
		dir := os.args[2]
		hz_i, _ := strconv.parse_int(os.args[3])
		hz := u32(hz_i)
		mother := am.am_make_mother()
		reg := am.Aether_Region_64{
			region_id = 1, n_qubits = 3, p2_norm = 1, active_basis = 2,
			belnap = am.AM_BELNAP_TRUE, flags = am.AM_RF_UNITARY_OK | am.AM_RF_DELTA_LOCKED,
			hop_count = 3, witness_snr_q4 = 960, last_op_id = 4, tick_t = u64(hz) * 100,
			amp = {1, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0},
		}
		rec := am.Aether_Receipt_64{
			magic_ver = am.AM_MAGIC, machine_id = am.AM_M_S4_FIELD, dim_d = 64,
			belnap = am.AM_BELNAP_TRUE, norm_ok = 1, recall_hits = 123, recall_total = 128,
			bogus_refused = 128, bogus_total = 128, comp_exact = 256, comp_total = 256,
			payload_bytes = 64,
		}
		ops4 := [4]am.AM_Fast_Op_16{
			{op_id = 1, gate_len = 2, n_qubits = 3, gates = {am.am_enc_1q(am.AM_G_H, 0), am.am_enc_cx(0, 1), 0, 0, 0, 0, 0, 0}},
			{op_id = 2, gate_len = 2, n_qubits = 3, gates = {am.am_enc_1q(am.AM_G_H, 1), am.am_enc_cx(1, 2), 0, 0, 0, 0, 0, 0}},
			{}, {},
		}
		if os.args[1] == "--cold-write" {
			wr := am.am_cold_write(dir, &mother, &reg, &rec, &ops4, hz)
			fmt.printfln("AM_COLD_WRITE ok=%v abi=0x%08x horizon=%d inc=%d digest=%s",
				wr.ok, wr.envelope_abi, hz, wr.incarnation_written, string(wr.digest_hex[:]))
			if !wr.ok { os.exit(2) }
			return
		}
		tamper := (os.args[1] == "--cold-tamper")
		if tamper { mother.constitutional_salt ~= 1 }
		vr := am.am_cold_verify(dir, &mother, &reg, &rec, &ops4, hz)
		fmt.printfln("AM_COLD_VERIFY ok=%v abi=0x%08x horizon=%d records=%d inc=%d->%d reopen_bytes=%d reopen_sha=%d live_h=%d region_ok=%v mother_ok=%v receipt_ok=%v ops_ok=%v digest=%s",
			vr.ok, vr.envelope_abi, vr.horizon, vr.record_count,
			vr.incarnation_written, vr.incarnation_reopened,
			vr.reopen_payload_bytes, vr.reopen_payload_sha_checks, vr.max_live_handles,
			vr.region_ok, vr.mother_ok, vr.receipt_ok, vr.ops_ok, string(vr.digest_hex[:]))
		if !tamper && !vr.ok { os.exit(4) }
		return
	}

	out_dir := "C:\\orraea-odin-target\\aether_mnemosyne\\a001"
	if len(os.args) >= 2 { out_dir = os.args[1] }
	_ = os.make_directory_all(out_dir)

	core := new(am.Aether_Core); defer free(core)
	core.mother = am.am_make_mother()

	t0 := time.now()
	foem := am.am_run_foem_bench(core)
	t_foem := u64(time.duration_microseconds(time.since(t0)))
	t1 := time.now()
	spec := am.am_run_spectral_bench(core)
	t_spec := u64(time.duration_microseconds(time.since(t1)))
	t2 := time.now()
	fld := am.am_run_compositional_field(core)
	t_fld := u64(time.duration_microseconds(time.since(t2)))
	t3 := time.now()
	rec := am.am_run_recurrent_bench(core)
	t_rec := u64(time.duration_microseconds(time.since(t3)))
	t4 := time.now()
	lat := am.am_run_lattice_bench(core)
	t_lat := u64(time.duration_microseconds(time.since(t4)))

	// 1. AM-A001-CAPACITY.csv
	csb := strings.builder_make(); defer strings.builder_destroy(&csb)
	fmt.sbprintln(&csb, "n_items,total_bits,s0_kv_hits,s1_hebb_hits,s1p_delta_hits,s2_fact_hits")
	for i in 0 ..< 5 {
		r := foem.rows[i]
		fmt.sbprintfln(&csb, "%d,%d,%d,%d,%d,%d", r.n_items, r.total_bits, r.s0_hits, r.s1_heb_hits, r.s1p_del_hits, r.s2_fac_hits)
	}
	fmt.sbprintfln(&csb, "overwrite_8of24,%d,0,%d,%d,0", foem.overwrite_total, foem.overwrite_heb_hits, foem.overwrite_del_hits)
	_ = os.write_entire_file(fmt.tprintf("%s\\AM-A001-CAPACITY.csv", out_dir), transmute([]u8)strings.to_string(csb))

	// 2. AM-A001-SPECTRAL.csv
	ssb := strings.builder_make(); defer strings.builder_destroy(&ssb)
	fmt.sbprintln(&ssb, "regime,total_bits,s0_kv_hits,s1p_dense_hits,s3_wht_diag_hits,diag_bytes,dense_bytes,coherence_q8")
	fmt.sbprintfln(&ssb, "xor_conv_unseen,%d,%d,%d,%d,%d,%d,%d",
		spec.struct_total_bits, spec.struct_s0_hits, spec.struct_s1p_hits, spec.struct_s3_hits,
		spec.diag_payload_bytes, spec.dense_payload_bytes, spec.struct_coherence_q8)
	fmt.sbprintfln(&ssb, "random_neg_ctrl,%d,0,%d,%d,%d,%d,%d",
		spec.rand_total_bits, spec.rand_s1p_hits, spec.rand_s3_hits,
		spec.diag_payload_bytes, spec.dense_payload_bytes, spec.rand_coherence_q8)
	_ = os.write_entire_file(fmt.tprintf("%s\\AM-A001-SPECTRAL.csv", out_dir), transmute([]u8)strings.to_string(ssb))

	// 3. AM-A001-RECURRENT.csv
	rsb := strings.builder_make(); defer strings.builder_destroy(&rsb)
	fmt.sbprintln(&rsb, "arm,valid_ok,valid_total,bogus_refused,bogus_total,mean_hops_q8")
	fmt.sbprintfln(&rsb, "s0_1shot_kv,%d,%d,0,%d,256", rec.s0_hop3_ok, rec.valid_total, rec.bogus_total)
	fmt.sbprintfln(&rsb, "ungoverned_recurrent,%d,%d,%d,%d,768", rec.ungov_valid_ok, rec.valid_total, rec.ungov_bogus_abst, rec.bogus_total)
	fmt.sbprintfln(&rsb, "s4b_governed_dual_hop_charter,%d,%d,%d,%d,%d", rec.gov_valid_ok, rec.valid_total, rec.gov_bogus_abst, rec.bogus_total, rec.mean_valid_hops_q8)
	fmt.sbprintfln(&rsb, "s4b_tri_hop_500_640_800,%d,%d,%d,%d,768", rec.tri_valid_ok, rec.valid_total, rec.tri_bogus_abst, rec.bogus_total)
	fmt.sbprintfln(&rsb, "s4b_ho128_charter,%d,%d,%d,%d,768", rec.ho_charter_valid_ok, rec.ho_total, rec.ho_charter_bogus_abs, rec.ho_total)
	fmt.sbprintfln(&rsb, "s4b_ho128_tri_hop,%d,%d,%d,%d,768", rec.ho_tri_valid_ok, rec.ho_total, rec.ho_tri_bogus_abs, rec.ho_total)
	_ = os.write_entire_file(fmt.tprintf("%s\\AM-A001-RECURRENT.csv", out_dir), transmute([]u8)strings.to_string(rsb))

	// 4. Deterministic GATE-RECEIPT.json (ZERO timings!)
	gsb := strings.builder_make(); defer strings.builder_destroy(&gsb)
	fmt.sbprintln(&gsb, "{")
	fmt.sbprintln(&gsb, "  \"run\": \"aether-mnemosyne-a001\",")
	fmt.sbprintfln(&gsb, "  \"abi_bytes\": {{\"region64\": %d, \"factor32\": %d, \"receipt64\": %d, \"fast_op16\": %d, \"mother64\": %d, \"core_bytes\": %d, \"ocellus_slots_allocated\": 0}},",
		size_of(am.Aether_Region_64), size_of(am.FOEM_Factor_32), size_of(am.Aether_Receipt_64),
		size_of(am.AM_Fast_Op_16), size_of(am.AM_Mother_64), size_of(am.Aether_Core))
	fmt.sbprintfln(&gsb, "  \"am_g1_foem\": {{\"overwrite_heb_hits\": %d, \"overwrite_del_hits\": %d, \"overwrite_total\": %d, \"max_abs_mdel\": %d, \"overflow\": %v}},",
		foem.overwrite_heb_hits, foem.overwrite_del_hits, foem.overwrite_total, foem.max_abs_mdel, foem.overflow_detected)
	fmt.sbprintfln(&gsb, "  \"am_g2_spectral\": {{\"fwht_mismatches\": %d, \"max_abs_diag\": %d, \"struct_s0\": %d, \"struct_s1p\": %d, \"struct_s3\": %d, \"struct_total\": %d, \"rand_s1p\": %d, \"rand_s3\": %d, \"rand_total\": %d, \"struct_coh_q8\": %d, \"rand_coh_q8\": %d}},",
		spec.fwht_involution_mismatches, spec.max_abs_diag,
		spec.struct_s0_hits, spec.struct_s1p_hits, spec.struct_s3_hits, spec.struct_total_bits,
		spec.rand_s1p_hits, spec.rand_s3_hits, spec.rand_total_bits,
		spec.struct_coherence_q8, spec.rand_coherence_q8)
	fmt.sbprintfln(&gsb, "  \"am_g3_s4a\": {{\"ops_recovered\": %d, \"s0_exact\": %d, \"s4_exact\": %d, \"comp_total\": %d, \"norm_viols\": %d, \"ops_bytes\": %d}},",
		fld.ops_recovered, fld.s0_exact, fld.s4_exact, fld.comp_total, fld.norm_viols, fld.ops_bytes)
	fmt.sbprintfln(&gsb, "  \"am_g4_s4b\": {{\"s0_hop3_ok\": %d, \"ungov_valid_ok\": %d, \"ungov_bogus_abst\": %d, \"gov_valid_ok\": %d, \"gov_bogus_abst\": %d, \"tri_valid_ok\": %d, \"tri_bogus_abst\": %d, \"valid_total\": %d, \"bogus_total\": %d, \"mean_valid_hops_q8\": %d, \"ho_charter_valid_ok\": %d, \"ho_charter_bogus_abs\": %d, \"ho_tri_valid_ok\": %d, \"ho_tri_bogus_abs\": %d, \"ho_total\": %d}},",
		rec.s0_hop3_ok, rec.ungov_valid_ok, rec.ungov_bogus_abst,
		rec.gov_valid_ok, rec.gov_bogus_abst, rec.tri_valid_ok, rec.tri_bogus_abst,
		rec.valid_total, rec.bogus_total, rec.mean_valid_hops_q8,
		rec.ho_charter_valid_ok, rec.ho_charter_bogus_abs, rec.ho_tri_valid_ok, rec.ho_tri_bogus_abs, rec.ho_total)
	fmt.sbprintfln(&gsb, "  \"am_g5_lattice\": {{\"seeds\": %d, \"axon_ops_sent\": %d, \"axon_wire_bytes\": %d, \"dormant_region_bytes\": %d, \"stale_rejected\": %d, \"stale_leaked\": %d, \"echo_poisons_blocked\": %d, \"dup_suppressed\": %d, \"norm_viols\": %d, \"ops_applied_ok\": %d}}",
		lat.seeds, lat.axon_ops_sent, lat.axon_wire_bytes, lat.dormant_region_bytes,
		lat.stale_ops_rejected, lat.stale_ops_leaked, lat.echo_poisons_blocked,
		lat.dup_ops_suppressed, lat.norm_viols, lat.ops_applied_ok)
	fmt.sbprintln(&gsb, "}")
	if os.write_entire_file(fmt.tprintf("%s\\GATE-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(gsb)) != nil { os.exit(2) }

	// 5. Timing Sidecar (quarantined!)
	tsb := strings.builder_make(); defer strings.builder_destroy(&tsb)
	fmt.sbprintln(&tsb, "{")
	fmt.sbprintfln(&tsb, "  \"foem_us\": %d,", t_foem)
	fmt.sbprintfln(&tsb, "  \"spectral_us\": %d,", t_spec)
	fmt.sbprintfln(&tsb, "  \"s4a_field_us\": %d,", t_fld)
	fmt.sbprintfln(&tsb, "  \"s4b_recurrent_us\": %d,", t_rec)
	fmt.sbprintfln(&tsb, "  \"lattice_us\": %d", t_lat)
	fmt.sbprintln(&tsb, "}")
	_ = os.write_entire_file(fmt.tprintf("%s\\AM-A001-TIMING-SIDECAR.json", out_dir), transmute([]u8)strings.to_string(tsb))

	fmt.printfln("AM_A001_OK core=%dB ov_del=%d/%d s3=%d/%d s4a=%d/%d s4b=%d/%d+bogus=%d/%d lat_stale=%d/%d",
		size_of(am.Aether_Core), foem.overwrite_del_hits, foem.overwrite_total,
		spec.struct_s3_hits, spec.struct_total_bits, fld.s4_exact, fld.comp_total,
		rec.gov_valid_ok, rec.valid_total, rec.gov_bogus_abst, rec.bogus_total,
		lat.stale_ops_rejected, lat.stale_ops_leaked)
}
