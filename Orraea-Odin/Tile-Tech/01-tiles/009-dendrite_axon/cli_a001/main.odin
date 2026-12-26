package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import da "../src"

main :: proc() {
	if len(os.args) >= 4 && (os.args[1] == "--cold-write" || os.args[1] == "--cold-verify" || os.args[1] == "--cold-tamper") {
		dir := os.args[2]
		hz_i, _ := strconv.parse_int(os.args[3])
		hz := u32(hz_i)
		mother := da.da_make_mother()
		cap := da.DA_Cold_Capsule_64{
			policy_id    = da.DA_POLICY_ID,
			horizon      = hz,
			inv_spawns   = 0,
			burst_spawns = 0,
			repaired_bp  = 9377,
			clean_acc_bp = 9268,
			return_d_bp  = 9384,
			ring_deliv   = 1632,
			stale_rej    = 21,
			dormant_b    = 0,
			dup_pruned   = 15,
		}
		slots2 := [2]da.Dendrite_Slot_32{{gen_id = u16(hz + 1)}, {gen_id = u16(hz + 2)}}
		slots2[0].m1[0] = 15; slots2[0].m1[3] = -12; slots2[0].m1[7] = 11
		wins4 := [4]da.Axon_Window_16{{base_seq = 0xFFFF_FFFE, bitmap_u64 = 0b1010}, {}, {}, {}}
		if os.args[1] == "--cold-write" {
			wr := da.da_cold_write(dir, &mother, &cap, &slots2, &wins4, hz)
			fmt.printfln("DA_COLD_WRITE ok=%v abi=0x%08x horizon=%d inc=%d digest=%s",
				wr.ok, wr.envelope_abi, hz, wr.incarnation_written, string(wr.digest_hex[:]))
			if !wr.ok { os.exit(2) }
			return
		}
		tamper := (os.args[1] == "--cold-tamper")
		if tamper { mother.constitutional_salt ~= 1 }
		vr := da.da_cold_verify(dir, &mother, &cap, &slots2, &wins4, hz)
		fmt.printfln("DA_COLD_VERIFY ok=%v abi=0x%08x horizon=%d records=%d inc=%d->%d reopen_bytes=%d reopen_sha=%d live_h=%d cap_ok=%v mother_ok=%v slots_ok=%v wins_ok=%v digest=%s",
			vr.ok, vr.envelope_abi, vr.horizon, vr.record_count,
			vr.incarnation_written, vr.incarnation_reopened,
			vr.reopen_payload_bytes, vr.reopen_payload_sha_checks, vr.max_live_handles,
			vr.cap_ok, vr.mother_ok, vr.slots_ok, vr.wins_ok, string(vr.digest_hex[:]))
		if !tamper && !vr.ok { os.exit(4) }
		return
	}

	out_dir := "C:\\orraea-odin-target\\dendrite_axon\\a001"
	if len(os.args) >= 2 {
		out_dir = os.args[1]
	}
	_ = os.make_directory_all(out_dir)

	sc := new(da.DA_Morph_Scratch); defer free(sc)
	mc := da.da_run_microcolumn_crucible(sc)
	ax := da.da_run_axon_suite()
	probes := da.da_make_canon_probes()
	s0 := da.da_run_sleep_arm(0, 32, probes[:])
	s1 := da.da_run_sleep_arm(1, 32, probes[:])
	s2 := da.da_run_sleep_arm(2, 32, probes[:])
	s3 := da.da_run_sleep_arm(3, 32, probes[:])

	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	fmt.sbprintln(&sb, "{")
	fmt.sbprintln(&sb, "  \"run\": \"dendrite-axon-a001\",")
	fmt.sbprintln(&sb, "  \"abi_bytes\": {\"event64\": 64, \"route8\": 8, \"window16\": 16, \"credit8\": 8, \"lineage16\": 16, \"slot32\": 32, \"mother64\": 64, \"ocellus_slots_allocated\": 0},")
	fmt.sbprintfln(&sb, "  \"microcolumn\": {{\"mix_bp\": %d, \"hier_bp\": %d, \"m3xor_bp\": %d, \"mix_nodes_x100\": %d, \"hier_nodes_x100\": %d, \"m3xor_nodes_x100\": %d, \"gs_max_q_bits\": %d, \"gs_max_norm_bits\": %d, \"gs_max_dot_err\": %d, \"rep_orgs\": %d, \"rep_intact_bp\": %d, \"rep_lesioned_bp\": %d, \"rep_repaired_bp\": %d, \"rep_pinpoint_ok\": %d, \"rep_unaffected\": %d, \"rep_rebuilds\": %d, \"rep_stale_rej\": %d, \"rep_poison_blk\": %d, \"rep_axon_data_b\": %d, \"rep_axon_ctrl_b\": %d}},",
		(u64(mc.mix_hits)*10000)/u64(mc.tot_per_task),
		(u64(mc.hier_hits)*10000)/u64(mc.tot_per_task),
		(u64(mc.m3xor_hits)*10000)/u64(mc.tot_per_task),
		mc.mix_nodes_x100, mc.hier_nodes_x100, mc.m3xor_nodes_x100,
		mc.gs_max_q_bits, mc.gs_max_norm_bits, mc.gs_max_dot_err,
		mc.rep_orgs, mc.rep_intact_bp, mc.rep_lesioned_bp, mc.rep_repaired_bp,
		mc.rep_pinpoint_ok, mc.rep_unaffected, mc.rep_rebuilds,
		mc.rep_stale_rej, mc.rep_poison_blk, mc.rep_axon_data_b, mc.rep_axon_ctrl_b)
	fmt.sbprintfln(&sb, "  \"axon_suite\": {{\"ring_deadlocks\": %d, \"ring_delivered\": %d, \"ring_injected\": %d, \"ring_dropped\": %d, \"ring_ctrl_delivered\": %d, \"ring_ctrl_injected\": %d, \"ring_max_ctrl_lat\": %d, \"ring_cred_viols\": %d, \"rr_sparse_delivered\": %d, \"rr_sparse_injected\": %d, \"rr_max_sparse_wait\": %d, \"rr_ctrl_delivered\": %d, \"rr_max_ctrl_wait\": %d, \"wrap_accepted\": %d, \"wrap_dups\": %d, \"wrap_retries\": %d, \"wrap_final_base\": %d, \"lin_echo_blocked\": %d, \"lin_overflow_abst\": %d, \"lin_diamond_ret_ok\": %d}},",
		ax.ring_deadlocks, ax.ring_delivered, ax.ring_injected, ax.ring_dropped,
		ax.ring_ctrl_delivered, ax.ring_ctrl_injected, ax.ring_max_ctrl_lat, ax.ring_cred_viols,
		ax.rr_sparse_delivered, ax.rr_sparse_injected, ax.rr_max_sparse_wait,
		ax.rr_ctrl_delivered, ax.rr_max_ctrl_wait,
		ax.wrap_accepted, ax.wrap_dups, ax.wrap_retries, ax.wrap_final_base,
		ax.lin_echo_blocked, ax.lin_overflow_abst, ax.lin_diamond_ret_ok)

	fmt_arm :: proc(sb: ^strings.Builder, name: string, s: da.DA_Sleep_Arm_Result, comma: string) {
		fmt.sbprintfln(sb, "    \"%s\": {{\"clean_acc_bp\": %d, \"total_evals\": %d, \"burst_spawns\": %d, \"inv_spawns\": %d, \"inv_shocks\": %d, \"dup_pruned\": %d, \"novel_d_bp\": %d, \"return_d_bp\": %d, \"inv_win_clean_bp\": %d, \"post_inv_rec_bp\": %d, \"avg_slots_x100\": %d, \"axon_data_bytes\": %d, \"axon_ctrl_bytes\": %d, \"dormant_bytes\": %d}}%s",
			name, s.clean_acc_bp, s.total_evals, s.burst_spawns, s.inv_spawns, s.inv_shocks,
			s.dup_pruned, s.novel_d_bp, s.return_d_bp, s.inv_win_clean_bp, s.post_inv_rec_bp,
			s.avg_slots_x100, s.axon_data_bytes, s.axon_ctrl_bytes, s.dormant_bytes, comma)
	}
	fmt.sbprintln(&sb, "  \"sleep_crucible\": {")
	fmt_arm(&sb, "Acquired_Always_NoGuard", s0, ",")
	fmt_arm(&sb, "Acquired_Sleep_Naive", s1, ",")
	fmt_arm(&sb, "Acquired_Sleep_PruneOnly", s2, ",")
	fmt_arm(&sb, "Acquired_Sleep_Full_AXON", s3, "")
	fmt.sbprintln(&sb, "  }")
	fmt.sbprintln(&sb, "}")

	rec_path := fmt.tprintf("%s\\DA-A001-RECEIPT.json", out_dir)
	if os.write_entire_file(rec_path, transmute([]u8)strings.to_string(sb)) != nil {
		os.exit(2)
	}

	// Separate native hardware transport tournament timing sidecar (never in deterministic receipt!)
	ts := da.da_bench_transport_tournament()
	tsb := strings.builder_make(); defer strings.builder_destroy(&tsb)
	fmt.sbprintln(&tsb, "{")
	fmt.sbprintfln(&tsb, "  \"n_msgs\": %d,", ts.n_msgs)
	fmt.sbprintfln(&tsb, "  \"spsc_total_ns\": %d,", ts.spsc_total_ns)
	fmt.sbprintfln(&tsb, "  \"spsc_ns_per_msg\": %d,", ts.spsc_ns_per_msg)
	fmt.sbprintfln(&tsb, "  \"mpsc_total_ns\": %d,", ts.mpsc_total_ns)
	fmt.sbprintfln(&tsb, "  \"mpsc_emul_ns_per_msg\": %d,", ts.mpsc_emul_ns_per_msg)
	fmt.sbprintfln(&tsb, "  \"xbar_total_ns\": %d,", ts.xbar_total_ns)
	fmt.sbprintfln(&tsb, "  \"xbar_3vc_ns_per_msg\": %d,", ts.xbar_3vc_ns_per_msg)
	fmt.sbprintfln(&tsb, "  \"sink_checksum\": %d", ts.sink_checksum)
	fmt.sbprintln(&tsb, "}")
	_ = os.write_entire_file(fmt.tprintf("%s\\DA-A001-TIMING-SIDECAR.json", out_dir), transmute([]u8)strings.to_string(tsb))

	fmt.printfln("DA_A001_OK gs_dot=%d rep=%d->%d inv_spw=%d retD=%d ring_dl=%d dormant=%d",
		mc.gs_max_dot_err, mc.rep_lesioned_bp, mc.rep_repaired_bp,
		s3.inv_spawns, s3.return_d_bp, ax.ring_deadlocks, s3.dormant_bytes)
}
