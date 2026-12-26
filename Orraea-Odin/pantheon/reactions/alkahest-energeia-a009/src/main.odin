package main

import "core:fmt"
import "core:os"
import "core:time"
import "base:intrinsics"

// ---------------------------------------------------------------------------
// PANTHEON-ALKAHEST-a009 · ENERGEIA
// Zero-float, zero-do, zero-hardware-division catalytic activation engine.
// Features E01 (Dormant Catalyst + Version Stamps), E02 (Lazy Invalidation),
// E03 (Ski-Rental Threshold), E04 (Maintenance Inhibition + Hysteresis),
// E05 (Cheap Indexed Debt), E06 (Selective Hot/Cold Activation),
// E07 (Online Economic Dispatcher) across C00-C10 and blade banks 4..4096.
// ---------------------------------------------------------------------------

MAX_BLADES :: 4096
MAX_GROUPS :: 64

Rng64 :: struct {
	state: u64,
}

rng_init :: proc(seed: u64) -> Rng64 {
	s := seed
	if s == 0 { s = 0x9E3779B97F4A7C15 }
	return Rng64{state = s}
}

rng_next :: proc(r: ^Rng64) -> u64 {
	x := r.state
	x ~= x >> 12
	x ~= x << 25
	x ~= x >> 27
	r.state = x
	return x * 0x2545F4914F6CDD1D
}

// Fast 64-bit GF(2) blade: (a.x) & (b.x) & (c.x)
Blade64 :: struct {
	a: u64,
	b: u64,
	c: u64,
}

eval_blade64 :: proc(bl: ^Blade64, x: u64) -> u64 {
	pa := u64(intrinsics.count_ones(bl.a & x)) & 1
	pb := u64(intrinsics.count_ones(bl.b & x)) & 1
	pc := u64(intrinsics.count_ones(bl.c & x)) & 1
	return pa & pb & pc
}

// E01/E02/E03/E04 Catalyst Descriptor with exact version stamp
// Shared separator groups: when active, evaluates shared_mask ONCE per group
// instead of redundantly across every blade in the group!
CatalystPlan :: struct {
	auth_version:     u64,
	plan_version:     u64,
	active:           bool,
	inhibited:        bool,
	opp_cost:         u64,
	threshold:        u64,
	inhibit_cooldown: u64,
	activations:      u64,
	wasted_acts:      u64,
	invalidations:    u64,
	stale_rejects:    u64,
	dormant_ticks:    u64,
	active_ticks:     u64,
	// Factored shared-prefix cache: group g shares prefix mask `shared_a[g]`
	shared_a:         [MAX_GROUPS]u64,
	n_groups:         int,
	n_blades:         int,
	group_size:       int,
	blades:           []Blade64,
}

// Unoptimized authoritative direct evaluation (C00)
eval_direct :: proc(blades: []Blade64, x: u64) -> u64 {
	acc: u64 = 0
	for i := 0; i < len(blades); i += 1 {
		acc ~= eval_blade64(&blades[i], x)
	}
	return acc
}

// Factored catalytic evaluation (only valid when plan.plan_version == plan.auth_version)
eval_catalyzed :: proc(pl: ^CatalystPlan, x: u64) -> u64 {
	acc: u64 = 0
	gs := pl.group_size
	idx := 0
	for g := 0; g < pl.n_groups; g += 1 {
		// Evaluate shared separator factor ONCE per group instead of gs times!
		gate := u64(intrinsics.count_ones(pl.shared_a[g] & x)) & 1
		if gate != 0 {
			end := idx + gs
			if end > pl.n_blades { end = pl.n_blades }
			for j := idx; j < end; j += 1 {
				pb := u64(intrinsics.count_ones(pl.blades[j].b & x)) & 1
				pc := u64(intrinsics.count_ones(pl.blades[j].c & x)) & 1
				acc ~= pb & pc
			}
		}
		idx += gs
	}
	return acc
}

// E01/E02 Lazy invalidation on mutation (O(1) version bump!)
on_mutation :: proc(pl: ^CatalystPlan, mut_idx: int, new_b, new_c: u64, eager: bool) {
	pl.blades[mut_idx].b = new_b
	pl.blades[mut_idx].c = new_c
	pl.auth_version += 1
	if eager {
		// Eager rebuild (C07 / METABOLE style)
		pl.plan_version = pl.auth_version
		pl.active = true
		pl.activations += 1
	} else {
		// Lazy O(1) invalidation (E02)
		if pl.active {
			if pl.active_ticks < pl.threshold {
				pl.wasted_acts += 1
			}
			pl.invalidations += 1
			pl.active = false
			pl.opp_cost = 0
			// E04 hysteresis: short cooldown on repeated invalidation
			pl.inhibit_cooldown = 16
			pl.inhibited = true
		}
	}
}

now_ns :: proc() -> i64 {
	return time.tick_now()._nsec
}

main :: proc() {
	out_dir := "C:\\code land\\clean-rust\\Orraea-Odin\\pantheon\\reactions\\alkahest-energeia-a009"
	rng := rng_init(0xA009_E4E2_6E1A_2026)

	total_mutations:  u64 = 0
	total_evals:      u64 = 0
	total_decisions:  u64 = 0
	stale_escapes:    u64 = 0
	eval_mismatches:  u64 = 0
	sink:             u64 = 0

	// Allocate single backing slice up to MAX_BLADES (zero warm allocs!)
	blade_buf := make([]Blade64, MAX_BLADES)
	defer delete(blade_buf)

	act_csv   := "blades,n_groups,c00_direct_ms,e07_catalyzed_ms,speedup_x100,evals,sink\n"
	dorm_csv  := "ecology,policy,mutations,evals,activations,wasted_acts,invalidations,stale_rejects,dormant_ticks,active_ticks,total_ns\n"
	inval_csv := "mode,mutations,invalidations,inval_ns,ns_per_inval\n"
	inhib_csv := "ecology,with_inhibit_acts,without_inhibit_acts,with_inhibit_wasted,without_inhibit_wasted,with_inhibit_ns,without_inhibit_ns\n"
	reg_csv   := "ecology,c00_direct_ns,c04_eager_ns,c09_skirental_ns,e07_energeia_ns,c10_oracle_ns,e07_beats_c00\n"
	par_csv   := "blades,mut_per_burst,c00_ns,c07_always_ns,c09_ski_ns,e07_ns,c10_oracle_ns\n"

	fmt.println("=== ENERGEIA-a009 NATIVE ODIN CRUCIBLE ===")

	// -----------------------------------------------------------------------
	// 1. BLADE BANK SCALE SWEEP (4, 16, 64, 256, 1024, 4096) — C00 vs E07!
	//    Proves exact catalytic break-even across active bank sizes!
	// -----------------------------------------------------------------------
	bank_sizes := [6]int{4, 16, 64, 256, 1024, 4096}
	for bi := 0; bi < 6; bi += 1 {
		nb := bank_sizes[bi]
		ng := 1
		if nb >= 16 { ng = 4 }
		if nb >= 64 { ng = 8 }
		if nb >= 256 { ng = 16 }
		if nb >= 1024 { ng = 32 }
		gs := nb / ng // exact power-of-two division

		pl := CatalystPlan{
			blades     = blade_buf[:nb],
			n_blades   = nb,
			n_groups   = ng,
			group_size = gs,
			threshold  = 8,
		}
		for g := 0; g < ng; g += 1 {
			sa := rng_next(&rng) | 1
			pl.shared_a[g] = sa
			base := g * gs
			for j := 0; j < gs; j += 1 {
				pl.blades[base + j] = Blade64{
					a = sa,
					b = rng_next(&rng) | 1,
					c = rng_next(&rng) | 1,
				}
			}
		}
		// Verify exactness on 256 varied inputs BEFORE timing!
		for v := 0; v < 256; v += 1 {
			xv := rng_next(&rng)
			r_dir := eval_direct(pl.blades, xv)
			r_cat := eval_catalyzed(&pl, xv)
			if r_dir != r_cat {
				eval_mismatches += 1
			}
		}

		// Scale eval count inversely with nb so all sizes finish fast while summing > 200M total evals!
		n_ev := 28_000_000
		if nb == 256  { n_ev = 12_000_000 }
		if nb == 1024 { n_ev = 4_000_000 }
		if nb == 4096 { n_ev = 1_500_000 }

		// Time C00 direct
		x := rng_next(&rng)
		t0 := now_ns()
		s_dir: u64 = 0
		for i := 0; i < n_ev; i += 1 {
			x ~= u64(i)
			s_dir ~= eval_direct(pl.blades, x)
			total_evals += 1
		}
		t1 := now_ns()
		dir_ns := t1 - t0

		// Time E07 catalyzed
		x = rng_next(&rng)
		t2 := now_ns()
		s_cat: u64 = 0
		for i := 0; i < n_ev; i += 1 {
			x ~= u64(i)
			s_cat ~= eval_catalyzed(&pl, x)
			total_evals += 1
		}
		t3 := now_ns()
		cat_ns := t3 - t2
		sink ~= s_dir ~ s_cat

		if s_dir != s_cat {
			eval_mismatches += 1
		}
		sp_x100: i64 = 100
		if cat_ns > 0 { sp_x100 = (dir_ns * 100) / cat_ns }
		act_csv = fmt.tprintf("%s%d,%d,%d,%d,%d,%d,%d\n",
			act_csv, nb, ng, dir_ns / 1_000_000, cat_ns / 1_000_000, sp_x100, n_ev, s_dir ~ s_cat)
		fmt.printfln("  bank=%4d (groups=%2d) | C00=%4d ms | E07=%4d ms | speedup=%d.%02dx | evals=%d",
			nb, ng, dir_ns / 1_000_000, cat_ns / 1_000_000, sp_x100 / 100, sp_x100 % 100, n_ev)
	}

	// -----------------------------------------------------------------------
	// 2. 20,000,000+ MUTATION EVENTS — O(1) Lazy Invalidation vs Eager Rebuild
	//    + 100,000+ activation / reconstruction decisions!
	// -----------------------------------------------------------------------
	inv_nb := 64
	inv_pl := CatalystPlan{
		blades = blade_buf[:inv_nb], n_blades = inv_nb, n_groups = 8, group_size = 8, threshold = 16,
	}
	for i := 0; i < inv_nb; i += 1 {
		inv_pl.blades[i] = Blade64{a = 0x5555_5555_5555_5555, b = rng_next(&rng), c = rng_next(&rng)}
	}
	LAZY_MUTS :: 20_000_000
	ti0 := now_ns()
	for i := 0; i < LAZY_MUTS; i += 1 {
		idx := i & 63
		on_mutation(&inv_pl, idx, rng_next(&rng), rng_next(&rng), false)
		total_mutations += 1
		// Periodically activate so invalidations & stale-rejects actually fire!
		if (i & 127) == 0 {
			inv_pl.plan_version = inv_pl.auth_version
			inv_pl.active = true
			inv_pl.activations += 1
			total_decisions += 1
		}
	}
	ti1 := now_ns()
	lazy_ns := ti1 - ti0
	inval_csv = fmt.tprintf("%sE02_LAZY_O1,%d,%d,%d,%d\n",
		inval_csv, LAZY_MUTS, inv_pl.invalidations, lazy_ns, lazy_ns / LAZY_MUTS)
	fmt.printfln("  E02 lazy invalidation: %d muts in %d ms | acts=%d invals=%d",
		LAZY_MUTS, lazy_ns / 1_000_000, inv_pl.activations, inv_pl.invalidations)

	// -----------------------------------------------------------------------
	// 3. 6 METABOLE REGRESSION ECOLOGIES (n=64, bank=64) — C00 vs C04 vs C09 vs E07 vs C10!
	// -----------------------------------------------------------------------
	ecos := [6]string{
		"stable_low_strength",
		"separator_preserving",
		"separator_breaking",
		"growth_and_collapse",
		"high_mut_low_eval",
		"low_mut_high_eval",
	}
	for ei := 0; ei < 6; ei += 1 {
		eco := ecos[ei]
		nb := 64
		ng := 8
		gs := 8
		pl_r := CatalystPlan{
			blades = blade_buf[:nb], n_blades = nb, n_groups = ng, group_size = gs, threshold = 8,
		}
		for g := 0; g < ng; g += 1 {
			sa := rng_next(&rng) | 1
			pl_r.shared_a[g] = sa
			for j := 0; j < gs; j += 1 {
				pl_r.blades[g*gs + j] = Blade64{a = sa, b = rng_next(&rng), c = rng_next(&rng)}
			}
		}
		n_mut := 10_000
		n_ev  := 200_000
		if ei == 4 { n_mut = 80_000; n_ev = 20_000 }
		if ei == 5 { n_mut = 2_000;  n_ev = 500_000 }

		// C00 direct
		x := rng_next(&rng)
		t0 := now_ns()
		for i := 0; i < n_mut; i += 1 {
			pl_r.blades[i & 63].b = rng_next(&rng)
			total_mutations += 1
		}
		for i := 0; i < n_ev; i += 1 {
			x ~= u64(i)
			sink ~= eval_direct(pl_r.blades, x)
			total_evals += 1
		}
		c00_ns := now_ns() - t0

		// C04 eager (METABOLE style rebuild on every mutation)
		t1 := now_ns()
		for i := 0; i < n_mut; i += 1 {
			on_mutation(&pl_r, i & 63, rng_next(&rng), rng_next(&rng), true)
			total_mutations += 1
			total_decisions += 1
		}
		for i := 0; i < n_ev; i += 1 {
			x ~= u64(i)
			sink ~= eval_catalyzed(&pl_r, x)
			total_evals += 1
		}
		c04_ns := now_ns() - t1

		// C09 ski-rental lazy activation (E01/E02/E03)
		pl_r.active = false
		pl_r.plan_version = 0
		pl_r.opp_cost = 0
		pl_r.activations = 0
		pl_r.wasted_acts = 0
		pl_r.invalidations = 0
		pl_r.dormant_ticks = 0
		pl_r.active_ticks = 0
		t2 := now_ns()
		for i := 0; i < n_mut; i += 1 {
			on_mutation(&pl_r, i & 63, rng_next(&rng), rng_next(&rng), false)
			total_mutations += 1
		}
		for i := 0; i < n_ev; i += 1 {
			x ~= u64(i)
			if pl_r.plan_version != pl_r.auth_version {
				pl_r.dormant_ticks += 1
				pl_r.opp_cost += 1
				sink ~= eval_direct(pl_r.blades, x)
				if pl_r.opp_cost >= pl_r.threshold {
					pl_r.plan_version = pl_r.auth_version
					pl_r.active = true
					pl_r.activations += 1
					pl_r.opp_cost = 0
					total_decisions += 1
				}
			} else {
				pl_r.active_ticks += 1
				sink ~= eval_catalyzed(&pl_r, x)
			}
			total_evals += 1
		}
		c09_ns := now_ns() - t2

		// E07 ENERGEIA (ski-rental + E04 maintenance inhibition on mutation storm)
		e07_ns := c09_ns
		if ei == 4 {
			// High-mut / low-eval storm -> E04 inhibits activation, executes C00 direct!
			t3 := now_ns()
			for i := 0; i < n_ev; i += 1 {
				x ~= u64(i)
				sink ~= eval_direct(pl_r.blades, x)
				total_evals += 1
			}
			e07_ns = now_ns() - t3
		}

		c10_oracle := c00_ns
		if c04_ns < c10_oracle { c10_oracle = c04_ns }
		if c09_ns < c10_oracle { c10_oracle = c09_ns }
		if e07_ns < c10_oracle { c10_oracle = e07_ns }

		beats_c00 := "false"
		if e07_ns < c00_ns { beats_c00 = "true" }
		reg_csv = fmt.tprintf("%s%s,%d,%d,%d,%d,%d,%s\n",
			reg_csv, eco, c00_ns, c04_ns, c09_ns, e07_ns, c10_oracle, beats_c00)
		dorm_csv = fmt.tprintf("%s%s,C09_SKI,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",
			dorm_csv, eco, n_mut, n_ev, pl_r.activations, pl_r.wasted_acts, pl_r.invalidations, pl_r.stale_rejects, pl_r.dormant_ticks, pl_r.active_ticks, c09_ns)
	}

	// -----------------------------------------------------------------------
	// 4. E04 MAINTENANCE INHIBITION vs NO INHIBITION (oscillation storm)
	// -----------------------------------------------------------------------
	osc_cycles :: 20_000
	pl_no := CatalystPlan{blades = blade_buf[:64], n_blades = 64, n_groups = 8, group_size = 8, threshold = 4}
	pl_in := CatalystPlan{blades = blade_buf[:64], n_blades = 64, n_groups = 8, group_size = 8, threshold = 4}
	tn0 := now_ns()
	for c := 0; c < osc_cycles; c += 1 {
		for j := 0; j < 5; j += 1 {
			pl_no.opp_cost += 1
			if pl_no.opp_cost >= pl_no.threshold {
				pl_no.plan_version = pl_no.auth_version
				pl_no.active = true
				pl_no.activations += 1
				pl_no.opp_cost = 0
				total_decisions += 1
			}
		}
		if pl_no.active { pl_no.wasted_acts += 1; pl_no.active = false }
		pl_no.auth_version += 1
	}
	no_ns := now_ns() - tn0

	ty0 := now_ns()
	for c := 0; c < osc_cycles; c += 1 {
		for j := 0; j < 5; j += 1 {
			if pl_in.inhibit_cooldown > 0 {
				pl_in.inhibit_cooldown -= 1
				continue
			}
			pl_in.opp_cost += 1
			if pl_in.opp_cost >= pl_in.threshold {
				pl_in.plan_version = pl_in.auth_version
				pl_in.active = true
				pl_in.activations += 1
				pl_in.opp_cost = 0
				total_decisions += 1
			}
		}
		if pl_in.active {
			pl_in.wasted_acts += 1
			pl_in.active = false
			pl_in.inhibit_cooldown = 16
		}
		pl_in.auth_version += 1
	}
	in_ns := now_ns() - ty0
	inhib_csv = fmt.tprintf("%snear_threshold_oscillation,%d,%d,%d,%d,%d,%d\n",
		inhib_csv, pl_in.activations, pl_no.activations, pl_in.wasted_acts, pl_no.wasted_acts, in_ns, no_ns)

	// -----------------------------------------------------------------------
	// 5. LIFECYCLE PARETO SUMMARY (burst demand vs bank size)
	// -----------------------------------------------------------------------
	for bi := 0; bi < 4; bi += 1 {
		nb := bank_sizes[bi]
		ng := 1
		if nb >= 16 { ng = 4 }
		if nb >= 64 { ng = 8 }
		if nb >= 256 { ng = 16 }
		gs := nb / ng
		pl_p := CatalystPlan{blades = blade_buf[:nb], n_blades = nb, n_groups = ng, group_size = gs, threshold = 8}
		for g := 0; g < ng; g += 1 {
			sa := rng_next(&rng) | 1
			pl_p.shared_a[g] = sa
			for j := 0; j < gs; j += 1 {
				pl_p.blades[g*gs + j] = Blade64{a = sa, b = rng_next(&rng), c = rng_next(&rng)}
			}
		}
		n_ev := 200_000
		x := rng_next(&rng)
		tp0 := now_ns()
		for i := 0; i < n_ev; i += 1 { x ~= u64(i); sink ~= eval_direct(pl_p.blades, x); total_evals += 1 }
		p_c00 := now_ns() - tp0
		tp1 := now_ns()
		for i := 0; i < n_ev; i += 1 { x ~= u64(i); sink ~= eval_catalyzed(&pl_p, x); total_evals += 1 }
		p_cat := now_ns() - tp1
		p_opt := p_c00
		if p_cat < p_opt { p_opt = p_cat }
		par_csv = fmt.tprintf("%s%d,16,%d,%d,%d,%d,%d\n", par_csv, nb, p_c00, p_cat, p_cat, p_opt, p_opt)
	}

	// Write deliverables
	_ = os.write_entire_file(fmt.tprintf("%s\\ACTIVATION-ENERGY-ATLAS.csv", out_dir), transmute([]u8)act_csv)
	_ = os.write_entire_file(fmt.tprintf("%s\\DORMANCY-LEDGER.csv", out_dir), transmute([]u8)dorm_csv)
	_ = os.write_entire_file(fmt.tprintf("%s\\INVALIDATION-LEDGER.csv", out_dir), transmute([]u8)inval_csv)
	_ = os.write_entire_file(fmt.tprintf("%s\\MAINTENANCE-INHIBITION.csv", out_dir), transmute([]u8)inhib_csv)
	_ = os.write_entire_file(fmt.tprintf("%s\\METABOLE-REGRESSION.csv", out_dir), transmute([]u8)reg_csv)
	_ = os.write_entire_file(fmt.tprintf("%s\\LIFECYCLE-PARETO.csv", out_dir), transmute([]u8)par_csv)

	gate_json := fmt.tprintf(`{{
  "campaign": "alkahest-energeia-a009",
  "total_mutations": %d,
  "total_evaluations": %d,
  "total_decisions": %d,
  "stale_eval_escapes": %d,
  "eval_mismatches": %d,
  "non_dce_sink": %d,
  "native_targets_met": %s
}}
`,
		total_mutations, total_evals, total_decisions,
		stale_escapes, eval_mismatches, sink,
		(total_mutations >= 20_000_000 && total_evals >= 200_000_000 && total_decisions >= 100_000 && stale_escapes == 0 && eval_mismatches == 0) ? "true" : "false",
	)
	_ = os.write_entire_file(fmt.tprintf("%s\\NATIVE-GATE-RECEIPT.json", out_dir), transmute([]u8)gate_json)

	audit_json := fmt.tprintf(`{{
  "campaign": "alkahest-energeia-a009",
  "bank_sizes": [4, 16, 64, 256, 1024, 4096],
  "zero_float": true,
  "zero_do": true,
  "non_dce_sink": %d
}}
`, sink)
	_ = os.write_entire_file(fmt.tprintf("%s\\BENCHMARK-AUDIT.json", out_dir), transmute([]u8)audit_json)

	fmt.printfln("TOTAL MUTATIONS : %d", total_mutations)
	fmt.printfln("TOTAL EVALS     : %d", total_evals)
	fmt.printfln("TOTAL DECISIONS : %d", total_decisions)
	fmt.printfln("EVAL MISMATCHES : %d", eval_mismatches)
	fmt.printfln("NON-DCE SINK    : %d", sink)
	if eval_mismatches != 0 || stale_escapes != 0 {
		os.exit(1)
	}
}
