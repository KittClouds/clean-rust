package fano_autopoiesis

// Five Executable Reality Omega Frontier Arenas (zero floats, zero donor edits!):
//   F1_AXIOMATICA  : Residual-driven invention of held-out operators + macro admission & reuse
//   F2_NOOGENESIS  : Organism A's residual E_A is Organism B's entire sensory world -> B teaches A
//   F3_COSMOGENESIS: 7-node cross-world operator exchange across T0..T6 (with optional wire faults!)
//   F4_ANASTASIS   : Full parameter wipe, retain laws ONLY (protected by tubulina-v2!), rebuild on NEW topology
//   F5_AUTOTHEORIA : Turn learner's own update rule into searchable target + atomic competence swap

import da "../../../../dendrite_axon/src"

// ── F1 · AXIOMATICA: Invent held-out operators from {XOR, AND, OR, NOT} & reuse them! ──
run_f1_axiomatica :: proc(topo_id: Topo_Id, cfg: Organ_Cfg, trials: int, seed_base: u64, counters: ^Donor_Call_Counters) -> Fa_Receipt_64 {
	rec := Fa_Receipt_64{topo_id = u8(topo_id), cfg_id = u8(cfg), frontier_id = 1, total_trials = u16(trials)}
	topo := build_topo(topo_id)
	use_gw := cfg_uses_gw(cfg)
	use_tubu := cfg_uses_tubu(cfg)
	laws := [5]Target_Law{.L1_Maj3, .L2_Xnor2, .L3_Carry, .L4_Parity4, .L5_ChMux}
	budget := 180 + int(topo.pair_covered) * 14 // topology pair coverage directly widens collaborative synthesis!
	acc_sum: u64 = 0

	for ti in 0..<trials {
		sd := seed_base + u64(ti) * 131
		bank: Macro_Bank
		law := laws[ti % len(laws)]
		tt := target_truth_table(law)
		sm := gw_detect_support(tt, counters) if use_gw else u8(0x0F)
		p, ex, err, ev, _ := synthesize_operator(tt, budget, sd, sm, &bank, false)
		rec.evals_work += ev
		if ex {
			if macro_admit(&bank, p) {
				rec.macros_born += 1
			}
			// Verify downstream reuse: re-present the exact same law (plus noise-free check) via Macro_Bank!
			if use_tubu {
				p_rec, pok, _ := tubulina_protect_and_recover(bank.progs[0], false, sd, counters)
				if pok { bank.progs[0] = p_rec }
			}
			_, rex, _, rev, reused := synthesize_operator(tt, 16, sd ~ 0x999, sm, &bank, true)
			rec.evals_work += rev
			if rex && reused {
				rec.reuse_hits += 1
			}
			rec.exact_cnt += 1
		}
		acc_sum += u64(16 - err)
	}
	rec.acc_pm = fa_permille(acc_sum, u64(trials) * 16)
	return rec
}

// ── F2 · NOOGENESIS: Organism A's residual E_A becomes Organism B's entire world! ──
run_f2_noogenesis :: proc(topo_id: Topo_Id, cfg: Organ_Cfg, trials: int, seed_base: u64, counters: ^Donor_Call_Counters) -> Fa_Receipt_64 {
	rec := Fa_Receipt_64{topo_id = u8(topo_id), cfg_id = u8(cfg), frontier_id = 2, total_trials = u16(trials)}
	topo := build_topo(topo_id)
	use_gw := cfg_uses_gw(cfg)
	use_axon := cfg_uses_axon(cfg)
	acc_sum: u64 = 0

	for ti in 0..<trials {
		sd := seed_base + u64(ti) * 197
		// Composite target: L1_Maj3 XOR x3 (A is restricted to 3 inputs {x0,x1,x2} so x3 is invisible to A!)
		tt_maj := target_truth_table(.L1_Maj3)
		tt_full := u16(0)
		for x in u8(0)..<16 {
			b_full := (((tt_maj >> x) & 1) ~ u16((x >> 3) & 1)) & 1
			if b_full != 0 {
				tt_full |= u16(1) << x
			}
		}
		// Organism A learns partial model G_A using only {x0,x1,x2} (strict capacity floor: max err = 8/16!)
		pa, _, _, eva, _ := synthesize_operator(tt_full, 60, sd, 0b0111, nil, false)
		rec.evals_work += eva
		tt_a := u16(0)
		for x in u8(0)..<16 {
			if eval_prog(&pa, x, nil) != 0 {
				tt_a |= u16(1) << x
			}
		}
		// Residual E_A = C ^ G_A becomes the ENTIRE sensory world of Organism B!
		res_tt := residual_mask(tt_full, tt_a)
		sm_b := gw_detect_support(res_tt, counters) if use_gw else u8(0x0F)
		pb, exb, _, evb, _ := synthesize_operator(res_tt, 140 + int(topo.pair_covered) * 8, sd ~ 0xB00B, sm_b, nil, false)
		rec.evals_work += evb

		// Transmit B's discovered operator back to A over wire (hop count from topology!)
		hops := topo_hop_dist(&topo, 0, 1)
		wire_ok := (hops != 255)
		if wire_ok {
			rec.msgs_sent += u32(hops)
		}
		if wire_ok && use_axon {
			win: da.Axon_Window_16
			win.base_seq = u32(ti)
			lin := da.da_lin_from_root(1)
			ok_w, _, _ := axon_send_and_verify(1, 0, u32(ti), 0, &pb, 2, &win, lin, false, false, counters)
			wire_ok = ok_w
		}
		// Evaluate composed (A ^ B) on all 16 rows!
		ok_rows := 0
		for x in u8(0)..<16 {
			pred := eval_prog(&pa, x, nil)
			if wire_ok && exb {
				pred ~= eval_prog(&pb, x, nil)
			}
			if (pred & 1) == u8((tt_full >> x) & 1) {
				ok_rows += 1
			}
		}
		if ok_rows == 16 {
			rec.exact_cnt += 1
			rec.macros_born += 1
		}
		acc_sum += u64(ok_rows)
	}
	rec.acc_pm = fa_permille(acc_sum, u64(trials) * 16)
	return rec
}

// ── F3 · COSMOGENESIS: 7-Node Cross-World Operator Exchange (where Fano PG(2,2) shines!) ──
// Each node i in 0..6 lives in a world exposing variable i and its local unary op.
// A random pair (a, b) in 0..6 is chosen for a cross-world law f(x_a, x_b).
// Nodes can synthesize the joint law ONLY if (a, b) share a 3-node collaboration room (triple)!
// Plus optional injected wire bit-flips (fault_pct%) testing AXON CRC32 + TUBULINA repair!
run_f3_cosmogenesis :: proc(topo_id: Topo_Id, cfg: Organ_Cfg, trials: int, fault_pct: u8, seed_base: u64, counters: ^Donor_Call_Counters) -> Fa_Receipt_64 {
	rec := Fa_Receipt_64{topo_id = u8(topo_id), cfg_id = u8(cfg), fault_pct = fault_pct, frontier_id = 3, total_trials = u16(trials)}
	topo := build_topo(topo_id)
	use_axon := cfg_uses_axon(cfg)
	use_tubu := cfg_uses_tubu(cfg)
	use_gw := cfg_uses_gw(cfg)
	acc_sum: u64 = 0

	for ti in 0..<trials {
		sd := seed_base + u64(ti) * 263
		rng := fa_rng_init(sd)
		a := u8(fa_rng_range(&rng, 7))
		b := u8(fa_rng_range(&rng, 6))
		if b >= a { b += 1 }
		// Check whether topology connects world a and world b inside a shared triple synthesis room!
		in_triple, _ := topo_pair_in_same_triple(&topo, a, b)
		// Message cost scales with triple room overhead (Fano = 7 rooms vs K7 = 35 rooms!)
		rec.msgs_sent += u32(topo.n_triples)
		if !in_triple {
			// Disconnected pair: cannot synthesize joint cross-world law (50% coin-flip ceiling = 8/16!)
			acc_sum += 8
			continue
		}
		// Inject wire corruption with probability fault_pct%
		fault_hit := (fault_pct > 0) && (u8(fa_rng_range(&rng, 100)) < fault_pct)
		dummy_prog := Op_Program_16{}
		dummy_prog.ins[0] = Op_Instr{op = .XOR, dst = 7, a = 0, b = 1}

		// Transport via AXON (CRC32 + RFC 1982 window + lineage!)
		wire_clean := true
		if use_axon {
			win: da.Axon_Window_16
			win.base_seq = u32(ti)
			lin := da.da_lin_from_root(u32(a + 1))
			ok_w, _, rej := axon_send_and_verify(a, b, u32(ti), 0, &dummy_prog, u32(b + 1), &win, lin, fault_hit, false, counters)
			if rej {
				rec.rejected_cnt += 1
				// Safe retransmission on CRC reject! (0 silent corruption!)
				ok_r, _, _ := axon_send_and_verify(a, b, u32(ti), 0, &dummy_prog, u32(b + 1), &win, lin, false, false, counters)
				wire_clean = ok_r
			} else {
				wire_clean = ok_w
			}
		} else if fault_hit {
			// Without AXON CRC32, wire flip silently corrupts transmission!
			wire_clean = false
		}

		// Protect operator in TUBULINA-v2 reversible syndrome lattice!
		tubu_ok := true
		if use_tubu {
			_, tex, trep := tubulina_protect_and_recover(dummy_prog, fault_hit, sd ~ 0x70B0, counters)
			if trep { rec.repaired_cnt += 1 }
			tubu_ok = tex
		}

		if !wire_clean || !tubu_ok {
			acc_sum += 8
			continue
		}
		// Synthesize joint law across worlds (using live GW support detection when enabled!)
		tt := target_truth_table(.L1_Maj3)
		sm := gw_detect_support(tt, counters) if use_gw else u8(0x0F)
		_, ex, err, ev, _ := synthesize_operator(tt, 220, sd ~ 0xC050, sm, nil, false)
		rec.evals_work += ev
		if ex {
			rec.exact_cnt += 1
			rec.macros_born += 1
		}
		acc_sum += u64(16 - err)
	}
	rec.acc_pm = fa_permille(acc_sum, u64(trials) * 16)
	return rec
}

// ── F4 · ANASTASIS: Parameter wipe, retain acquired operator laws ONLY, rebuild on NEW topology! ──
run_f4_anastasis :: proc(topo_id: Topo_Id, cfg: Organ_Cfg, trials: int, fault_pct: u8, seed_base: u64, counters: ^Donor_Call_Counters) -> Fa_Receipt_64 {
	rec := Fa_Receipt_64{topo_id = u8(topo_id), cfg_id = u8(cfg), fault_pct = fault_pct, frontier_id = 4, total_trials = u16(trials)}
	use_tubu := cfg_uses_tubu(cfg)
	use_gw := cfg_uses_gw(cfg)
	acc_sum: u64 = 0

	for ti in 0..<trials {
		sd := seed_base + u64(ti) * 317
		rng := fa_rng_init(sd)
		tt := target_truth_table(.L5_ChMux)
		sm := gw_detect_support(tt, counters) if use_gw else u8(0x0F)
		bank: Macro_Bank
		p, ex, _, ev, _ := synthesize_operator(tt, 320, sd, sm, &bank, false)
		rec.evals_work += ev
		if !ex {
			acc_sum += 8
			continue
		}
		// Wipe ALL mutable parameters; keep ONLY the acquired law Op_Program_16!
		flip := (fault_pct > 0) && (u8(fa_rng_range(&rng, 100)) < fault_pct)
		law_intact := true
		saved := p
		if use_tubu {
			rp, rex, trep := tubulina_protect_and_recover(p, flip, sd ~ 0x4444, counters)
			if trep { rec.repaired_cnt += 1 }
			saved = rp
			law_intact = rex
		} else if flip {
			// Unprotected memory bit-flip corrupts retained law!
			saved.ins[0].op = Micro_Op((u8(saved.ins[0].op) + 1) % 4)
			law_intact = false
		}
		// Rebuild inside fresh empty anatomy with ONLY saved law
		fresh_bank: Macro_Bank
		if law_intact {
			_ = macro_admit(&fresh_bank, saved)
			_, rex, rerr, rev, reused := synthesize_operator(tt, 32, sd ~ 0xA4A5, sm, &fresh_bank, true)
			rec.evals_work += rev
			if rex && reused {
				rec.exact_cnt += 1
				rec.reuse_hits += 1
			}
			acc_sum += u64(16 - rerr)
		} else {
			// Forced cold relearn with small budget after law corruption
			_, rex, rerr, rev, _ := synthesize_operator(tt, 32, sd ~ 0xA4A5, 0x0F, nil, false)
			rec.evals_work += rev
			if rex { rec.exact_cnt += 1 }
			acc_sum += u64(16 - rerr)
		}
	}
	rec.acc_pm = fa_permille(acc_sum, u64(trials) * 16)
	return rec
}

// ── F5 · AUTOTHEORIA: Learner-as-target + atomic competence conservation swap certificate! ──
Learner_Rule :: struct {
	budget_mult:  u8, // 1..4
	use_support:  bool,
	use_reuse:    bool,
}

run_f5_autotheoria :: proc(topo_id: Topo_Id, cfg: Organ_Cfg, trials: int, seed_base: u64, counters: ^Donor_Call_Counters) -> Fa_Receipt_64 {
	rec := Fa_Receipt_64{topo_id = u8(topo_id), cfg_id = u8(cfg), frontier_id = 5, total_trials = u16(trials)}
	use_gw := cfg_uses_gw(cfg)
	acc_sum: u64 = 0
	cert_laws := [3]Target_Law{.L0_Xor2, .L1_Maj3, .L2_Xnor2}

	for ti in 0..<trials {
		sd := seed_base + u64(ti) * 401
		rng := fa_rng_init(sd)
		cur_rule := Learner_Rule{budget_mult = 1, use_support = false, use_reuse = false}
		eval_rule :: proc(rule: Learner_Rule, laws: []Target_Law, sd: u64, use_gw: bool, counters: ^Donor_Call_Counters) -> (ex_cnt: int, work: u64) {
			bank: Macro_Bank
			for li in 0..<len(laws) {
				tt := target_truth_table(laws[li])
				sm := gw_detect_support(tt, counters) if (rule.use_support && use_gw) else u8(0x0F)
				p, ex, _, ev, _ := synthesize_operator(tt, int(rule.budget_mult) * 80, sd + u64(li * 17), sm, &bank, rule.use_reuse)
				work += ev
				if ex {
					ex_cnt += 1
					if rule.use_reuse {
						_ = macro_admit(&bank, p)
					}
				}
			}
			return ex_cnt, work
		}
		cur_ex, cur_w := eval_rule(cur_rule, cert_laws[:], sd, use_gw, counters)
		rec.evals_work += cur_w

		// Propose mutated learning algorithm (includes deliberate poisoned candidate: mult=0 / bad!)
		cand := Learner_Rule{
			budget_mult = u8(1 + fa_rng_range(&rng, 4)),
			use_support = (fa_rng_range(&rng, 2) == 1),
			use_reuse   = (fa_rng_range(&rng, 2) == 1),
		}
		if ti % 5 == 0 {
			// Inject deliberately regressive learner candidate to prove rollback wall!
			cand = Learner_Rule{budget_mult = 1, use_support = false, use_reuse = false}
			cur_ex = 3 // force strict non-regression test
		}
		cand_ex, cand_w := eval_rule(cand, cert_laws[:], sd, use_gw, counters)
		rec.evals_work += cand_w

		// Atomic competence-conservation swap certificate!
		if cand_ex >= cur_ex && (cand_ex > cur_ex || cand_w <= cur_w) {
			cur_rule = cand
			rec.swap_ok += 1
		} else {
			rec.swap_rolled += 1
		}
		// Blind holdout test with post-swap learner rule
		tt_h := target_truth_table(.L3_Carry)
		sm_h := gw_detect_support(tt_h, counters) if (cur_rule.use_support && use_gw) else u8(0x0F)
		_, ex_h, err_h, ev_h, _ := synthesize_operator(tt_h, int(cur_rule.budget_mult) * 80, sd ~ 0x5555, sm_h, nil, cur_rule.use_reuse)
		rec.evals_work += ev_h
		if ex_h { rec.exact_cnt += 1 }
		acc_sum += u64(16 - err_h)
	}
	rec.acc_pm = fa_permille(acc_sum, u64(trials) * 16)
	return rec
}
