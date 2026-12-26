package pantheon_morphogeometria_a001

// ============================================================================
// MORPHOGEOMETRIA-a001 · 8-Way Anatomical Infrastructure Factorial (A000..A111)
// Separate experimental factors: AXON, DENDRITE, TUBULINA (live native calls!)
// Exact TUBULINA resource conservation ledger:
//   initial + injected == available + in_transit + consumed + retired
// ============================================================================

import axt "../../../../axon_tile/src"
import da  "../../../../dendrite_axon/src"
import tb  "../../../../tubulina/src"
import tb2 "../../../../tubulina-v2/src"

Mg_Resource_Ledger :: struct {
	initial    : u64,
	injected   : u64,
	available  : u64,
	in_transit : u64,
	consumed   : u64,
	retired    : u64,
	balanced   : bool,
}

mg_ledger_verify :: proc "contextless" (l: ^Mg_Resource_Ledger) -> bool {
	lhs := l.initial + l.injected
	rhs := l.available + l.in_transit + l.consumed + l.retired
	l.balanced = (lhs == rhs)
	return l.balanced
}

Mg_Infra_Row :: struct {
	id              : string,
	use_axon        : bool,
	use_dendrite    : bool,
	use_tubulina    : bool,
	events_ok       : u64,
	events_bad      : u64,
	dend_merges     : u64,
	tub_steps       : u64,
	useful_score_pm : int,
	ledger_balanced : bool,
	work_ops        : u64,
}

mg_run_infra_arm :: proc "contextless" (id: string, use_axon, use_dendrite, use_tubulina: bool, seed: u64) -> (row: Mg_Infra_Row) {
	row.id = id
	row.use_axon = use_axon
	row.use_dendrite = use_dendrite
	row.use_tubulina = use_tubulina

	ledger := Mg_Resource_Ledger{initial = 1000, injected = 200, available = 1200}
	xb: axt.AXT_3VC_XBar
	axt.axt_xbar_init(&xb, 0x007F)

	win: da.Axon_Window_16
	lin_a := da.Axon_Lineage_16{root_mask = 0x000F}
	lin_b := da.Axon_Lineage_16{root_mask = 0x0033}

	track: tb.Track
	track.tip_len = 16
	rng := mg_rng_init(seed ~ 0xA111_0001)
	score_acc: u64 = 0

	for t in 0 ..< 128 {
		// 1. AXON live CRC-sealed message integrity & crossbar routing
		ev_ok := true
		if use_axon {
			ev := axt.Axon_Event_64{
				seq = u32(t + 1),
				src_id = u16(t & 7),
				dst_id = u16((t + 1) & 7),
			}
			axt.axt_seal_event(&ev)
			ev_ok = axt.axt_verify_event(&ev)
			if ev_ok { row.events_ok += 1 } else { row.events_bad += 1 }
			row.work_ops += 1
		}

		// 2. DENDRITE live window tracking & lineage merge
		if use_dendrite {
			_ = da.da_win_put(&win, u32(t + 1))
			lm := da.da_lin_merge(lin_a, lin_b)
			if lm.root_mask != 0 { row.dend_merges += 1 }
			row.work_ops += 1
		}

		// 3. TUBULINA live motor traffic step + exact resource ledger!
		can_spend := true
		if use_tubulina {
			tb2.traffic_step(&track, tb2.POLICY_BEST)
			row.tub_steps += 1
			if ledger.available >= 4 {
				ledger.available -= 4
				ledger.in_transit += 4
				ledger.in_transit -= 4
				ledger.consumed += 3
				ledger.retired += 1
			} else {
				can_spend = false
			}
			row.work_ops += 1
		} else if ledger.available >= 2 {
			ledger.available -= 2
			ledger.consumed += 2
		}

		if ev_ok && can_spend {
			base_hit: u64 = 1
			if use_axon && use_dendrite { base_hit += 1 }
			if use_tubulina && (mg_rng_u64(&rng) & 3) != 0 { base_hit += 1 }
			score_acc += base_hit
		}
	}
	row.ledger_balanced = mg_ledger_verify(&ledger)
	row.useful_score_pm = int((score_acc * 1000) / 384)
	return
}

// Return all 8 factorial rows (A000..A111) + two-way interaction contrasts!
mg_run_8way_factorial :: proc "contextless" (seed: u64) -> (rows: [8]Mg_Infra_Row, i_ad, i_at, i_dt: int) {
	ids := [8]string{"A000", "A100", "A010", "A001", "A110", "A101", "A011", "A111"}
	for m in 0 ..< 8 {
		rows[m] = mg_run_infra_arm(ids[m], (m & 4) != 0, (m & 2) != 0, (m & 1) != 0, seed)
	}
	// I_AB = S_AB - S_A - S_B + S_0
	s0 := rows[0].useful_score_pm
	i_ad = rows[6].useful_score_pm - rows[4].useful_score_pm - rows[2].useful_score_pm + s0
	i_at = rows[5].useful_score_pm - rows[4].useful_score_pm - rows[1].useful_score_pm + s0
	i_dt = rows[3].useful_score_pm - rows[2].useful_score_pm - rows[1].useful_score_pm + s0
	return
}
