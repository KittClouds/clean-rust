package via_invicta_cli

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import vi "../src"

main :: proc() {
	mode := "smoke"
	out_dir := `C:\orraea-odin-target\pantheon\runs\via-invicta-a001`
	n_threads := 16
	min_seconds := i64(0)
	coldh_file := ""

	for i := 1; i < len(os.args); i += 1 {
		arg := os.args[i]
		if strings.has_prefix(arg, "--mode=") {
			mode = arg[len("--mode="):]
		} else if strings.has_prefix(arg, "--out=") {
			out_dir = arg[len("--out="):]
		} else if strings.has_prefix(arg, "--threads=") {
			if v, ok := strconv.parse_int(arg[len("--threads="):]); ok && v >= 1 {
				n_threads = v
			}
		} else if strings.has_prefix(arg, "--min-seconds=") {
			if v, ok := strconv.parse_i64(arg[len("--min-seconds="):]); ok && v >= 0 {
				min_seconds = v
			}
		} else if strings.has_prefix(arg, "--coldh-file=") {
			coldh_file = arg[len("--coldh-file="):]
		}
	}

	if mode == "coldh-child" {
		if coldh_file == "" {
			fmt.eprintln("MISSING --coldh-file")
			os.exit(2)
		}
		snap, ok, reason := vi.coldh_read_verify(coldh_file)
		if !ok {
			fmt.eprintf("COLDH_CHILD_REFUSED reason=%s\n", reason)
			os.exit(4)
		}
		// Resume exactly from snapshot state inside fresh OS process
		m := vi.maze_build(.M20_Proteus, u8(snap.checkpoint_kind % 3), 64, u64(0xC01D_0000 + int(snap.checkpoint_kind) * 777))
		m.proteus_done = snap.proteus_done
		m.subgoal_done = snap.subgoal_done
		res := vi.agent_run_episode(&snap.agent, &m, 64)
		vi.maze_destroy(&m)
		fmt.printf("COLDH_CHILD_OK ck=%d exited=%t steps=%d cost=%d mother_ok=%t trace=%016x\n",
			snap.checkpoint_kind, res.exited, res.phys_steps, res.phys_cost, res.mother_ok, res.trace_digest)
		return
	}

	if mode == "faults" {
		caught, ok := vi.run_planted_fault_suite(out_dir)
		fmt.printf("PLANTED_FAULTS caught=%d/10 all_caught=%t\n", caught, ok)
		if !ok {
			os.exit(5)
		}
		return
	}

	if mode == "room07" {
		r07 := vi.run_room07_exact_replay()
		fmt.printf("ROOM07_REPLAY direct=%d opt=%d exact_match=%d vib_bug_blind=%d\n",
			r07.exited_direct_cnt, r07.entered_opt_cnt, r07.exact_digest_match, r07.vib_bug_blind_cnt)
		return
	}

	if mode == "smoke" {
		t0 := time.tick_now()
		// 1. Export binary logs, exemplars, Room 07 replay, and Geometry verification
		vi.export_smoke_bundle(out_dir)
		// 2. Planted faults (10/10 required!)
		caught, fok := vi.run_planted_fault_suite(out_dir)
		// 3. Cold-H all 5 checkpoints + corrupt rejection
		ch_ok, ch_json := vi.run_coldh_suite(out_dir)
		_ = os.write_entire_file(fmt.tprintf("%s/COLDH-CONTINUATION-RECEIPT.json", out_dir), transmute([]u8)ch_json)
		delete(ch_json)
		// 4. Determinism check: 1T == NT on epoch 0
		s1 := vi.run_epoch_mt(1, 0, 1, 64)
		sn := vi.run_epoch_mt(n_threads, 0, 1, 64)
		det_ok := (s1.total_eps == sn.total_eps && s1.arms[7].sum_phys_cost == sn.arms[7].sum_phys_cost && s1.arms[0].exits == sn.arms[0].exits)
		// 5. Quick hillclimb smoke
		hc, _, hex, hep, hcst := vi.run_dual_hillclimb(1, 8)
		defer delete(hc)
		elapsed_ms := i64(time.duration_milliseconds(time.tick_since(t0)))
		vi.write_all_reports(out_dir, &sn, elapsed_ms, 1, hc[:], true, hex, hep, hcst)
		fmt.printf("SMOKE_OK eps=%d mother_bad=%d det_1t_nt=%t faults=%d/10 coldh_ok=%t elapsed_ms=%d\n",
			sn.total_eps, sn.mother_bad, det_ok, caught, ch_ok, elapsed_ms)
		if !fok || !ch_ok || !det_ok || sn.mother_bad != 0 {
			os.exit(6)
		}
		return
	}

	if mode == "principal" {
		t0 := time.tick_now()
		fmt.printf("PRINCIPAL_START threads=%d min_seconds=%d out=%s\n", n_threads, min_seconds, out_dir)
		// Ensure smoke bundles, faults, and Cold-H are also freshly written
		vi.export_smoke_bundle(out_dir)
		caught, fok := vi.run_planted_fault_suite(out_dir)
		if !fok {
			fmt.eprintf("PLANTED_FAULTS_FAILED %d/10\n", caught)
			os.exit(5)
		}
		ch_ok, ch_json := vi.run_coldh_suite(out_dir)
		_ = os.write_entire_file(fmt.tprintf("%s/COLDH-CONTINUATION-RECEIPT.json", out_dir), transmute([]u8)ch_json)
		delete(ch_json)
		if !ch_ok {
			fmt.eprintln("COLDH_FAILED")
			os.exit(6)
		}

		// Accumulate across genuine independent epochs until active native compute >= min_seconds!
		total: vi.Epoch_Stats
		epoch: u64 = 0
		last_log_s := i64(-60)
		// Alternate explicit graph sizes across scale ladder (64, 128, 256, 512, 1024)!
		sizes := [5]u32{64, 128, 256, 512, 1024}
		for {
			n_nodes := sizes[epoch % 5]
			// Keep larger graphs crisp on seed count so checkpoints land every ~30-60s
			seeds_per_m := 4
			if n_nodes == 256 { seeds_per_m = 2 }
			if n_nodes >= 512 { seeds_per_m = 1 }
			ep_stats := vi.run_epoch_mt(n_threads, epoch, seeds_per_m, n_nodes)
			vi.stats_merge(&total, &ep_stats)
			epoch += 1
			el_s := i64(time.duration_seconds(time.tick_since(t0)))
			if el_s - last_log_s >= 60 || el_s >= min_seconds {
				fmt.printf("PROGRESS epoch=%d n_nodes=%d elapsed_s=%d total_eps=%d mother_bad=%d a07_ex=%d/%d\n",
					epoch, n_nodes, el_s, total.total_eps, total.mother_bad, total.arms[7].exits, total.arms[7].episodes)
				last_log_s = el_s
				// Periodic safe checkpoint write
				hc_tmp: [0]vi.Hillclimb_Entry
				vi.write_all_reports(out_dir, &total, el_s * 1000, epoch, hc_tmp[:], false, 0, 0, 0)
			}
			if el_s >= min_seconds && epoch >= 5 {
				break
			}
		}

		// Run Dual Hillclimb (dev pool only!) + single sealed holdout check
		hc, best_cfg, hex, hep, hcst := vi.run_dual_hillclimb(42, 64)
		defer delete(hc)
		elapsed_ms := i64(time.duration_milliseconds(time.tick_since(t0)))
		vi.write_all_reports(out_dir, &total, elapsed_ms, epoch, hc[:], true, hex, hep, hcst)
		fmt.printf("PRINCIPAL_DONE epochs=%d total_eps=%d elapsed_ms=%d mother_bad=%d best_depth=%d best_echoes=%d holdout=%d/%d\n",
			epoch, total.total_eps, elapsed_ms, total.mother_bad, best_cfg.echo_depth, best_cfg.max_echoes, hex, hep)
		if total.mother_bad != 0 {
			os.exit(7)
		}
		return
	}

	fmt.eprintf("UNKNOWN_MODE=%s\n", mode)
	os.exit(2)
}
