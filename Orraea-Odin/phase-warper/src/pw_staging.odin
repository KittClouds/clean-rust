package phase_warper

// ── Deliverable D · Non-Stationary Bilateral Staging (PW1-G5) ─────────────────
// Zero-float exact integer cross-product over joint (h_both, n_both):
//   (h_both + 1) * V_timely > (n_both + 2) * (C_read + C_interf)
// With n >= 16 halving decay + 1-in-8 paid calibration probe (0 shadow tax),
// separately logging H_identity, H_timely, and H_useful across 3 drift scenarios!

Staging_Mode :: enum u8 {
	Paid_Only         = 0,
	Periodic_Probe_8  = 1,
	Decaying_Probe_8  = 2,
	Shadow_Only       = 3,
	Shadow_Wake_Joint = 4,
}

STAGING_MODE_NAMES := [5]string{
	"Paid_Only",
	"Periodic_Probe_8",
	"Decaying_Probe_8",
	"Shadow_Only",
	"Shadow_Wake_Joint",
}

Staging_Scenario_Scores :: struct {
	net:        [5]i64,
	offers:     [5]u32,
	late_waste: [5]u32,
	h_id_tot:   [5]u32,
	h_time_tot: [5]u32,
	h_use_tot:  [5]u32,
}

Staging_Report :: struct {
	scen_c1:                 [3]Staging_Scenario_Scores, // 0=Stationary, 1=Identity_Flip, 2=Timeliness_Flip
	scen_c2:                 [3]Staging_Scenario_Scores,
	total_3scen_c1:          [5]i64,
	total_3scen_c2:          [5]i64,
	decay_probe_beats_c1:    bool,
	decay_probe_beats_c2:    bool,
	paid_only_low_offers:    u32,
	shadow_only_late_waste:  u32,
	decay_probe_late_waste:  u32,
}

@(private)
sim_staging_pass :: proc "contextless" (c_shadow: i64, out: ^[3]Staging_Scenario_Scores) {
	scen_offsets := [3]u64{0, 1111, 2222}
	vs := [2]i64{14, 44}
	init_rates := [2]u64{35, 85}
	C_STAGE :: i64(10)

	for si in 0..<3 {
		sc := &out[si]
		for seed in u64(50000)..=50023 {
			rng := (seed + scen_offsets[si]) * 0x9E37_79B9_7F4A_7C15
			for v in vs {
				for init_r in init_rates {
					hi, ni, hb, nb, s_str: [5]u64
					for ep in 0..<120 {
						id_rate: u64
						time_rate: u64
						switch si {
						case 0: id_rate = init_r; time_rate = 100
						case 1: id_rate = init_r if ep < 60 else (120 - init_r); time_rate = 100
						case 2: id_rate = 85; time_rate = 100 if ep < 60 else 15
						}
						id_ok   := (pw_sm64(&rng) % 100) < id_rate
						time_ok := (pw_sm64(&rng) % 100) < time_rate
						both_ok := id_ok && time_ok
						for m in 0..<5 {
							sm := Staging_Mode(m)
							go := false
							switch sm {
							case .Paid_Only:
								go = i64(hb[m] + 1) * v > i64(nb[m] + 2) * C_STAGE
							case .Periodic_Probe_8:
								go = (i64(hb[m] + 1) * v > i64(nb[m] + 2) * C_STAGE) || (ep % 8 == 0)
							case .Decaying_Probe_8:
								go = (i64(hb[m] + 1) * v > i64(nb[m] + 2) * C_STAGE) || (ep % 8 == 0)
							case .Shadow_Only:
								go = i64(hi[m] + 1) * v > i64(ni[m] + 2) * C_STAGE
							case .Shadow_Wake_Joint:
								joint_go := i64(hb[m] + 1) * v > i64(nb[m] + 2) * C_STAGE
								swake := (!joint_go) && (s_str[m] >= 3) && (i64(hi[m] + 1) * v > i64(ni[m] + 2) * C_STAGE)
								cal := (ep % 16 == 0)
								go = joint_go || swake || cal
							}
							if go {
								sc.offers[m] += 1
								sc.net[m] += (v - C_STAGE) if both_ok else -C_STAGE
								if id_ok && !time_ok do sc.late_waste[m] += 1
								if id_ok   { hi[m] += 1; sc.h_id_tot[m] += 1 }
								if time_ok { sc.h_time_tot[m] += 1 }
								if both_ok { hb[m] += 1; sc.h_use_tot[m] += 1 }
								ni[m] += 1
								nb[m] += 1
								s_str[m] = 0
							} else if sm == .Shadow_Only || sm == .Shadow_Wake_Joint {
								sc.net[m] -= c_shadow
								if id_ok { hi[m] += 1; sc.h_id_tot[m] += 1; s_str[m] += 1 }
								else     { s_str[m] = 0 }
								ni[m] += 1
							}
							if sm == .Decaying_Probe_8 || sm == .Shadow_Wake_Joint {
								if ni[m] >= 16 { hi[m] >>= 1; ni[m] >>= 1 }
								if nb[m] >= 16 { hb[m] >>= 1; nb[m] >>= 1 }
							}
						}
					}
				}
			}
		}
	}
}

run_pw1_g5_staging :: proc() -> (rep: Staging_Report) {
	sim_staging_pass(1, &rep.scen_c1)
	sim_staging_pass(2, &rep.scen_c2)
	for si in 0..<3 {
		for m in 0..<5 {
			rep.total_3scen_c1[m] += rep.scen_c1[si].net[m]
			rep.total_3scen_c2[m] += rep.scen_c2[si].net[m]
		}
	}
	dp := int(Staging_Mode.Decaying_Probe_8)
	po := int(Staging_Mode.Paid_Only)
	so := int(Staging_Mode.Shadow_Only)
	pp := int(Staging_Mode.Periodic_Probe_8)
	sw := int(Staging_Mode.Shadow_Wake_Joint)
	rep.decay_probe_beats_c1 = rep.total_3scen_c1[dp] > rep.total_3scen_c1[po] &&
		rep.total_3scen_c1[dp] > rep.total_3scen_c1[so] &&
		rep.total_3scen_c1[dp] > rep.total_3scen_c1[pp] &&
		rep.total_3scen_c1[dp] > rep.total_3scen_c1[sw]
	rep.decay_probe_beats_c2 = rep.total_3scen_c2[dp] > rep.total_3scen_c2[po] &&
		rep.total_3scen_c2[dp] > rep.total_3scen_c2[so] &&
		rep.total_3scen_c2[dp] > rep.total_3scen_c2[pp] &&
		rep.total_3scen_c2[dp] > rep.total_3scen_c2[sw]
	rep.paid_only_low_offers   = rep.scen_c1[0].offers[po]
	rep.shadow_only_late_waste = rep.scen_c1[2].late_waste[so]
	rep.decay_probe_late_waste = rep.scen_c1[2].late_waste[dp]
	return rep
}
