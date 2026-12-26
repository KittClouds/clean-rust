package main

import "core:fmt"
import "core:os"
import "core:time"

// ---------------------------------------------------------------------------
// PANTHEON-PROMETHEUS-a001 · Layer I · The Living Circuit
// Real 600-second (10-minute) 5-phase native Odin experimental reactor!
// Zero-float, zero-do, zero-hardware-division in computational kernels.
//
// Layers: Observation (QST/WALSHVEIL/NEMESIS) -> Reception (DENDRITE Belnap)
//         -> Communication (AXON 64B ring) -> Integration -> Adaptive Response
//
// Phases (monotonic clock):
//   I   ( 60 s): Calibration & throughput characterization
//   II  (180 s): Broad exploration across P01-P06
//   III (180 s): Parameter mutation & topology variation (+ P06 program search)
//   IV  (120 s): Stress, interference, recurrence & component ablations
//   V   ( 60 s): Frozen holdout evaluation (independent seed!)
// ---------------------------------------------------------------------------

// Local 64-byte ABI-matched AXON event frame (mirrors axon_tile::Axon_Event_64)
AxonEvent64 :: struct #align(64) {
	seq:       u32,
	epoch:     u32,
	root_mask: u64,
	payload:   [2]i64,
	src_id:    u16,
	dst_id:    u16,
	vc:        u8,
	op:        u8,
	belnap:    u8, // 0=UNK, 1=TRUE, 2=FALSE, 3=CONTESTED
	hops:      u8,
	flags:     u16,
	reserved0: u16,
	crc32:     u32,
	tag_u64:   u64,
	lin_epoch: u32,
	lin_flags: u16,
	reserved1: u16,
}
#assert(size_of(AxonEvent64) == 64 && align_of(AxonEvent64) == 64)

BELNAP_UNK       :: u8(0)
BELNAP_TRUE      :: u8(1)
BELNAP_FALSE     :: u8(2)
BELNAP_CONTESTED :: u8(3)

RING_CAP  :: 64
RING_MASK :: u32(RING_CAP - 1)

AxonRing :: struct {
	buf:   [RING_CAP]AxonEvent64,
	head:  u32,
	tail:  u32,
	sent:  u64,
	drops: u64,
}

axon_push :: proc(r: ^AxonRing, ev: AxonEvent64) -> bool {
	next := (r.head + 1) & RING_MASK
	if next == r.tail {
		r.drops += 1
		return false
	}
	r.buf[r.head] = ev
	r.head = next
	r.sent += 1
	return true
}

axon_pop :: proc(r: ^AxonRing) -> (AxonEvent64, bool) {
	if r.tail == r.head {
		return AxonEvent64{}, false
	}
	ev := r.buf[r.tail]
	r.tail = (r.tail + 1) & RING_MASK
	return ev, true
}

// DENDRITE Belnap 4-valued selective reception integrator
dendrite_merge_belnap :: proc(a, b: u8) -> u8 {
	if a == BELNAP_UNK { return b }
	if b == BELNAP_UNK { return a }
	if a == b          { return a }
	return BELNAP_CONTESTED
}

// Bounded P06 NEMESIS-style 6-op register machine program (4 steps packed in u32)
// ops: 0=HOLD, 1=ADD_OBS, 2=ADD_2OBS, 3=DECAY_HALF, 4=CLAMP_8, 5=FLIP_ON_CONTEST
nemesis_run_prog :: proc(prog: u32, acc: i32, obs: i32, contested: bool) -> i32 {
	v := acc
	for s := u32(0); s < 4; s += 1 {
		op := (prog >> (s * 4)) & 7
		switch op {
		case 1: v += obs
		case 2: v += obs + obs
		case 3: v = v >> 1
		case 4:
			if v > 8 { v = 8 }
			else if v < -8 { v = -8 }
		case 5:
			if contested { v = v >> 1 }
		}
	}
	if v > 64 { v = 64 }
	else if v < -64 { v = -64 }
	return v
}

Rng64 :: struct { state: u64 }
rng_init :: proc(seed: u64) -> Rng64 { return Rng64{state = seed == 0 ? 0x9E3779B97F4A7C15 : seed} }
rng_next :: proc(r: ^Rng64) -> u64 {
	x := r.state
	x ~= x >> 12
	x ~= x << 25
	x ~= x >> 27
	r.state = x
	return x * 0x2545F4914F6CDD1D
}

now_ns :: proc() -> i64 { return time.tick_now()._nsec }

fnv1a64 :: proc(data: []u8) -> u64 {
	h: u64 = 14695981039346656037
	for b in data {
		h ~= u64(b)
		h *= 1099511628211
	}
	return h
}

// Run one complete Layer I Living Circuit trial (256 ticks)
// Returns (correct_ticks, false_alarms, missed_events, axon_msgs, dendrite_receptions)
run_trial :: proc(
	rng: ^Rng64,
	hab: int,
	fam: int,      // 0..5 (P01..P06)
	topo: int,     // 0=DIRECT, 1=SERIAL, 2=PARALLEL, 3=BROADCAST, 4=RECIPROCAL
	thresh: i32,
	cd_len: i32,
	event_gate: bool,
	use_axon: bool,
	use_dendrite: bool,
	use_feedback: bool,
	prog: u32,
) -> (u64, u64, u64, u64, u64) {
	ring := AxonRing{}
	env: u8 = u8(rng_next(rng) & 1)
	cur_mode: u8 = 0
	accum: i32 = 0
	cd: i32 = 0
	last_sent_b: u8 = BELNAP_UNK
	qst_susp: i32 = 0
	correct: u64 = 0
	fa: u64 = 0
	missed: u64 = 0
	receptions: u64 = 0

	// Habitat transition & noise rates (NO label passed to circuit!)
	flip_mask: u64 = 63
	noise_a: u64 = 7   // 1/8 noise on observer A (QST)
	noise_b: u64 = 7   // 1/8 noise on observer B (WALSHVEIL)
	conflict_mode := false
	switch hab {
	case 0: flip_mask = 511; noise_a = 63; noise_b = 63 // clean stable
	case 1: flip_mask = 127; noise_a = 15; noise_b = 15 // prolonged + reversal
	case 2: flip_mask = 3;   noise_a = 7;  noise_b = 7  // rapid storm
	case 3: flip_mask = 31;  noise_a = 3;  noise_b = 7  // noisy obs A
	case 4: flip_mask = 31;  noise_a = 7;  noise_b = 3  // noisy obs B
	case 5: flip_mask = 63;  noise_a = 7;  noise_b = 7; conflict_mode = true // conflicting sources
	case 6: flip_mask = 15;  noise_a = 3;  noise_b = 3  // correlated high noise
	case 7: flip_mask = 63;  noise_a = 15; noise_b = 15 // recurring regime
	}

	delay_buf: [4]u8
	d_idx := 0

	for t := 0; t < 256; t += 1 {
		rn := rng_next(rng)
		if (rn & flip_mask) == 0 { env ~= 1 }

		// Observer A (QST-style directional)
		obs_a := env
		if ((rn >> 12) & noise_a) == 0 { obs_a ~= 1 }
		ba := obs_a == 1 ? BELNAP_TRUE : BELNAP_FALSE

		// Observer B (WALSHVEIL-style parity/spectral)
		obs_b := env
		if ((rn >> 24) & noise_b) == 0 { obs_b ~= 1 }
		if conflict_mode && (t & 7) == 0 { obs_b = obs_a ~ 1 }
		bb := obs_b == 1 ? BELNAP_TRUE : BELNAP_FALSE

		// P01/P03: DENDRITE Belnap selective reception
		merged := ba
		if use_dendrite && (fam == 0 || fam == 2 || fam == 4 || topo == 2 || topo == 4) {
			merged = dendrite_merge_belnap(ba, bb)
			receptions += 2
		} else {
			receptions += 1
		}

		// P04: Bounded feedback delay
		if use_feedback && topo == 4 {
			prev_fb := delay_buf[(d_idx + 1) & 3]
			if prev_fb == BELNAP_CONTESTED {
				qst_susp += 1
			} else if qst_susp > 0 {
				qst_susp -= 1
			}
			delay_buf[d_idx] = merged
			d_idx = (d_idx + 1) & 3
		}

		// P02: AXON event-driven propagation
		delivered := merged
		if use_axon && topo != 0 {
			should_send := !event_gate || (merged != last_sent_b) || ((t & 7) == 0)
			if should_send {
				ev := AxonEvent64{seq = u32(t), epoch = 1, src_id = 1, dst_id = 2, vc = 0, belnap = merged}
				if axon_push(&ring, ev) {
					last_sent_b = merged
				}
				if popped, ok := axon_pop(&ring); ok {
					delivered = popped.belnap
				}
			}
		}

		// Signed observation from Belnap tag (CONTESTED -> 0 abstention!)
		sig: i32 = 0
		if delivered == BELNAP_TRUE      { sig = 1 }
		else if delivered == BELNAP_FALSE { sig = -1 }

		// P05: Adaptive reception suppresses update during high suspicion
		eff_thresh := thresh
		if fam == 4 && qst_susp > 4 {
			eff_thresh = thresh + 4
		}

		if cd > 0 {
			cd -= 1
		} else if fam == 5 {
			// P06: Bounded NEMESIS program drives accumulator!
			accum = nemesis_run_prog(prog, accum, sig, delivered == BELNAP_CONTESTED)
		} else {
			accum += sig
		}

		if accum >= eff_thresh && cur_mode == 0 {
			cur_mode = 1; accum = 0; cd = cd_len
		} else if accum <= -eff_thresh && cur_mode == 1 {
			cur_mode = 0; accum = 0; cd = cd_len
		}

		if cur_mode == env {
			correct += 1
		} else if cur_mode == 1 {
			fa += 1
		} else {
			missed += 1
		}
	}
	return correct, fa, missed, ring.sent, receptions
}

main :: proc() {
	out_dir := "C:\\code land\\clean-rust\\Orraea-Odin\\pantheon\\reactions\\prometheus-a001"
	rng := rng_init(0x9203_E74E_0500_2026)

	// Allow optional quick smoke-test override via env var PROMETHEUS_SCALE_DIV (default 1 = FULL 600s!)
	phase_secs := [5]i64{60, 180, 180, 120, 60}
	if val, ok := os.lookup_env("PROMETHEUS_FAST", context.allocator); ok && val == "1" {
		phase_secs = [5]i64{1, 1, 1, 1, 1}
	}

	total_trials:     u64 = 0
	total_ticks:      u64 = 0
	total_axon_msgs:  u64 = 0
	total_receptions: u64 = 0
	total_correct:    u64 = 0
	best_prog:        u32 = 0x0000_0351
	best_prog_score:  u64 = 0

	fam_correct: [6]u64
	fam_trials:  [6]u64
	topo_correct: [5]u64
	topo_trials:  [5]u64
	ablation_correct: [5]u64 // 0=FULL, 1=NO_AXON, 2=NO_DENDRITE, 3=DIRECT_CALL, 4=NO_FEEDBACK
	ablation_trials:  [5]u64
	phase_elapsed_ms: [5]i64

	// Pre-run Phase names
	p_names := [5]string{"I_CALIBRATION", "II_EXPLORATION", "III_MUTATION_TOPO", "IV_STRESS_ABLATION", "V_FROZEN_HOLDOUT"}

	fmt.println("=== PANTHEON-PROMETHEUS-a001 · LAYER I REACTOR ===")
	fmt.printfln("  AxonEvent64 = %d B (align %d)", size_of(AxonEvent64), align_of(AxonEvent64))
	fmt.printfln("  Phase budget (s): [%d, %d, %d, %d, %d] (total %d s)",
		phase_secs[0], phase_secs[1], phase_secs[2], phase_secs[3], phase_secs[4],
		phase_secs[0]+phase_secs[1]+phase_secs[2]+phase_secs[3]+phase_secs[4])

	BATCH :: 1024
	holdout_rng := rng_init(0x401D_0077_9203_2026)

	for p := 0; p < 5; p += 1 {
		pt0 := now_ns()
		budget_ns := phase_secs[p] * 1_000_000_000
		p_trials: u64 = 0

		for (now_ns() - pt0) < budget_ns {
			for b := 0; b < BATCH; b += 1 {
				use_rng := &rng
				if p == 4 { use_rng = &holdout_rng }

				hab  := int(total_trials & 7)
				fam  := int((total_trials >> 3) % 6)
				topo := int((total_trials >> 6) % 5)
				th   := i32(2 + ((total_trials >> 9) & 15))
				cd   := i32((total_trials >> 13) & 15)
				ev_g := ((total_trials >> 17) & 1) == 1
				use_ax := true
				use_de := true
				use_fb := true
				prog   := best_prog

				if p == 2 && fam == 5 {
					// P06 mutate bounded NEMESIS program
					prog = u32(rng_next(use_rng) & 0x7777)
				}
				if p == 3 {
					// IV: Matched component ablations!
					ab := int(total_trials % 5)
					if ab == 1      { use_ax = false }
					else if ab == 2 { use_de = false }
					else if ab == 3 { topo = 0; use_ax = false }
					else if ab == 4 { use_fb = false }
					c, _, _, ax, rc := run_trial(use_rng, hab, 2, topo, 6, 8, true, use_ax, use_de, use_fb, best_prog)
					ablation_correct[ab] += c
					ablation_trials[ab]  += 1
					total_correct    += c
					total_axon_msgs  += ax
					total_receptions += rc
				} else {
					c, _, _, ax, rc := run_trial(use_rng, hab, fam, topo, th, cd, ev_g, use_ax, use_de, use_fb, prog)
					if p == 2 && fam == 5 && c > best_prog_score {
						best_prog_score = c
						best_prog = prog
					}
					fam_correct[fam]   += c
					fam_trials[fam]    += 1
					topo_correct[topo] += c
					topo_trials[topo]  += 1
					total_correct      += c
					total_axon_msgs    += ax
					total_receptions   += rc
				}
				total_trials += 1
				total_ticks  += 256
				p_trials     += 1
			}
		}
		phase_elapsed_ms[p] = (now_ns() - pt0) / 1_000_000
		fmt.printfln("  Phase %-18s | %6d ms | trials=%d | total_trials=%d",
			p_names[p], phase_elapsed_ms[p], p_trials, total_trials)
	}

	// Fault injection on AXON event frame checksum
	ev_orig := AxonEvent64{seq = 42, epoch = 7, belnap = BELNAP_TRUE, src_id = 1, dst_id = 2}
	ev_bytes := transmute([64]u8)ev_orig
	h1 := fnv1a64(ev_bytes[:])
	ev_bytes[12] ~= 0x01
	h2 := fnv1a64(ev_bytes[:])
	fault_detected := (h1 != h2)

	// Write CSV & JSON deliverables
	pop_csv := "family,trials,correct_ticks,avg_correct_per_256\n"
	fam_names := [6]string{"P01_SELECTIVE", "P02_EVENT_DRIVEN", "P03_PARALLEL_OBS", "P04_RECURRENT", "P05_ADAPTIVE_REC", "P06_NEMESIS_SEARCH"}
	for f := 0; f < 6; f += 1 {
		avg: u64 = 0
		if fam_trials[f] > 0 { avg = fam_correct[f] / fam_trials[f] }
		pop_csv = fmt.tprintf("%s%s,%d,%d,%d\n", pop_csv, fam_names[f], fam_trials[f], fam_correct[f], avg)
	}
	_ = os.write_entire_file(fmt.tprintf("%s\\REACTION-POPULATION.csv", out_dir), transmute([]u8)pop_csv)

	fr_csv := "kind,name,trials,avg_correct_per_256\n"
	topo_names := [5]string{"DIRECT_CALL", "SERIAL", "PARALLEL_CONV", "BROADCAST", "RECIPROCAL_FB"}
	for tp := 0; tp < 5; tp += 1 {
		avg: u64 = 0
		if topo_trials[tp] > 0 { avg = topo_correct[tp] / topo_trials[tp] }
		fr_csv = fmt.tprintf("%sTOPOLOGY,%s,%d,%d\n", fr_csv, topo_names[tp], topo_trials[tp], avg)
	}
	ab_names := [5]string{"FULL_CIRCUIT", "NO_AXON", "NO_DENDRITE", "DIRECT_CALL", "NO_FEEDBACK"}
	for ab := 0; ab < 5; ab += 1 {
		avg: u64 = 0
		if ablation_trials[ab] > 0 { avg = ablation_correct[ab] / ablation_trials[ab] }
		fr_csv = fmt.tprintf("%sABLATION,%s,%d,%d\n", fr_csv, ab_names[ab], ablation_trials[ab], avg)
	}
	_ = os.write_entire_file(fmt.tprintf("%s\\FUNCTIONAL-FRONTIERS.csv", out_dir), transmute([]u8)fr_csv)

	tot_ms := phase_elapsed_ms[0]+phase_elapsed_ms[1]+phase_elapsed_ms[2]+phase_elapsed_ms[3]+phase_elapsed_ms[4]
	rt_json := fmt.tprintf(`{{
  "campaign": "prometheus-a001",
  "phase_elapsed_ms": [%d, %d, %d, %d, %d],
  "total_elapsed_ms": %d,
  "total_trials": %d,
  "total_ticks": %d,
  "total_axon_messages": %d,
  "total_dendrite_receptions": %d,
  "best_nemesis_prog_hex": "0x%x",
  "best_nemesis_score_256": %d,
  "fault_byte_flip_detected": %s
}}
`, phase_elapsed_ms[0], phase_elapsed_ms[1], phase_elapsed_ms[2], phase_elapsed_ms[3], phase_elapsed_ms[4],
		tot_ms, total_trials, total_ticks, total_axon_msgs, total_receptions,
		best_prog, best_prog_score, fault_detected ? "true" : "false")
	_ = os.write_entire_file(fmt.tprintf("%s\\RUNTIME-ACCOUNTING.json", out_dir), transmute([]u8)rt_json)

	ret_json := fmt.tprintf(`{{
  "campaign": "prometheus-a001",
  "best_nemesis_program": "0x%x",
  "best_score_of_256": %d,
  "axon_event_bytes": 64,
  "fault_detected": %s
}}
`, best_prog, best_prog_score, fault_detected ? "true" : "false")
	_ = os.write_entire_file(fmt.tprintf("%s\\RETAINED-SPECIMENS.json", out_dir), transmute([]u8)ret_json)

	fmt.printfln("TOTAL: %d ms | trials=%d | ticks=%d | axon=%d | dendrite=%d | best_prog=0x%x (%d/256)",
		tot_ms, total_trials, total_ticks, total_axon_msgs, total_receptions, best_prog, best_prog_score)
}
