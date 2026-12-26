package main

// ============================================================================
// SYNAPTOGENESIS a001 CLI · Reaction Crucible Runner
// Runs 8 independent seeds x 4 habitats x 13 arms (zero-float integer only!).
// Emits strictly deterministic synaptogenesis_raw.json.
// Zero `do`.
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strings"
import sg "../src"

SEEDS :: 8

@(private)
g_dp: sg.Sg_Dict_Pair

@(private)
g_gm: sg.Cr_Graph_Model

@(private)
g_dn: sg.Cr_DeltaNet

init_graph_arm :: proc(m: ^sg.Cr_Graph_Model, arm: sg.Sg_Arm, seed: u64) {
	m^ = {}
	rng := seed
	if arm == .NBA_STATIC_RAND {
		for c in 0..<sg.CR_CLS {
			for a in 0..<sg.CR_M {
				for b in 0..<sg.CR_M {
					// ~6% random non-zero static sparse weights
					if (sg.sg_sm64(&rng) & 15) == 0 {
						m.c_pair[c][a][b] = i8(int(sg.sg_sm64(&rng) & 7) - 3)
					}
				}
			}
		}
	} else if arm == .NBA_FACTORIZED_FIXED || arm == .NBA_FACTORIZED_PLASTIC {
		for c in 0..<sg.CR_CLS {
			for a in 0..<sg.CR_M {
				for d in 0..<sg.CR_D {
					m.dq[c][a][d] = i8(int(sg.sg_sm64(&rng) & 7) - 3)
				}
			}
		}
		for b in 0..<sg.CR_M {
			for d in 0..<sg.CR_D {
				m.dk[b][d] = i8(int(sg.sg_sm64(&rng) & 7) - 3)
			}
		}
	}
}

is_dn_arm :: proc(arm: sg.Sg_Arm) -> bool {
	return arm >= .DN_FIXED
}

Arm_Result :: struct {
	h1_ok, h1_tot:         u32,
	h2_ok, h2_tot:         u32,
	h3_ok, h3_tot:         u32,
	h4_a_ok, h4_a_tot:     u32, // Rule A acquisition (last 64 ticks of phase 1)
	h4_b_ok, h4_b_tot:     u32, // Rule B adaptation (last 64 ticks of phase 2 w/ 10% noise)
	h4_ret_ok, h4_ret_tot: u32, // Return-to-A retention (FIRST 64 ticks of phase 3!)
	h4_ret_end, h4_ret_et: u32, // Return-to-A final (last 64 ticks of phase 3)
	edge_ops:              u64,
	nz_edges:              u64,
	state_bytes:           u64,
}

run_arm :: proc(arm: sg.Sg_Arm) -> (res: Arm_Result) {
	dn_mode := is_dn_arm(arm)
	sparse_dn := (arm == .DN_DENDRITE || arm == .DN_FULL)

	for s in 0..<SEEDS {
		seed := u64(0x56A0_0001 + s * 997 + int(arm) * 31)
		rng := seed
		// Random target permutations per seed (zero hardcoded mappings!)
		rule_a: [16]int
		rule_b: [16]int
		rule_c1: [16]int
		for k in 0..<16 {
			rule_a[k] = int(sg.sg_sm64(&rng) & (sg.CR_CLS - 1))
			rule_b[k] = (rule_a[k] + 1 + int(sg.sg_sm64(&rng) & 6)) & (sg.CR_CLS - 1)
			rule_c1[k] = (rule_a[k] + 1 + int(sg.sg_sm64(&rng) & 6)) & (sg.CR_CLS - 1)
		}

		// --- H1: Associative Recall (16 keys, bind then query after 16 distractors) ---
		if dn_mode { sg.cr_dn_init(&g_dn, sparse_dn) } else { init_graph_arm(&g_gm, arm, seed ~ 0x1111) }
		for ep in 0..<24 {
			// Train phase: bind 4 keys
			keys: [4]int
			for j in 0..<4 {
				k := int(sg.sg_sm64(&rng) & 15)
				keys[j] = k
				zq, zk := sg.cr_encode_key(k, 0)
				want := rule_a[k]
				if dn_mode {
					p, _ := sg.cr_dn_predict(&g_dn, arm, &zk)
					sg.cr_dn_update(&g_dn, arm, &zk, p, want)
				} else {
					p, _ := sg.cr_graph_predict(&g_gm, arm, &zq, &zk, 0)
					sg.cr_graph_update(&g_gm, arm, &zq, &zk, 0, p, want)
				}
			}
			// 12 distractor updates on other keys (never overwriting keys[0])
			for _ in 0..<12 {
				dk := int(sg.sg_sm64(&rng) & 15)
				if dk == keys[0] { dk = (dk + 1) & 15 }
				zq, zk := sg.cr_encode_key(dk, 0)
				dw := rule_a[dk]
				if dn_mode {
					p, _ := sg.cr_dn_predict(&g_dn, arm, &zk)
					sg.cr_dn_update(&g_dn, arm, &zk, p, dw)
				} else {
					p, _ := sg.cr_graph_predict(&g_gm, arm, &zq, &zk, 0)
					sg.cr_graph_update(&g_gm, arm, &zq, &zk, 0, p, dw)
				}
			}
			// Eval query on keys[0] strictly without update
			if ep >= 8 {
				zq, zk := sg.cr_encode_key(keys[0], 0)
				p := 0
				if dn_mode { p, _ = sg.cr_dn_predict(&g_dn, arm, &zk) }
				else { p, _ = sg.cr_graph_predict(&g_gm, arm, &zq, &zk, 0) }
				if p == rule_a[keys[0]] { res.h1_ok += 1 }
				res.h1_tot += 1
			}
		}

		// --- H2: Sequence Induction ([..., A, B, ..., A -> B]) ---
		if dn_mode { sg.cr_dn_init(&g_dn, sparse_dn) } else { init_graph_arm(&g_gm, arm, seed ~ 0x2222) }
		prev_tok := int(sg.sg_sm64(&rng) & 7)
		for t in 0..<256 {
			// Deterministic Markov transition A -> rule_a[A] (with 1/8 exploration jump)
			tok := rule_a[prev_tok] if (sg.sg_sm64(&rng) & 7) != 0 else int(sg.sg_sm64(&rng) & 7)
			zq, zk := sg.cr_encode_key(prev_tok, 0)
			p := 0
			if dn_mode {
				p, _ = sg.cr_dn_predict(&g_dn, arm, &zk)
				sg.cr_dn_update(&g_dn, arm, &zk, p, tok)
			} else {
				p, _ = sg.cr_graph_predict(&g_gm, arm, &zq, &zk, 0)
				sg.cr_graph_update(&g_gm, arm, &zq, &zk, 0, p, tok)
			}
			if t >= 128 {
				if p == tok { res.h2_ok += 1 }
				res.h2_tot += 1
			}
			prev_tok = tok
		}

		// --- H3: Context-Dependent Matching (same key -> different target under ctx in {0, 1}) ---
		if dn_mode { sg.cr_dn_init(&g_dn, sparse_dn) } else { init_graph_arm(&g_gm, arm, seed ~ 0x3333) }
		for t in 0..<384 {
			k := int(sg.sg_sm64(&rng) & 7)
			ctx_b := int(sg.sg_sm64(&rng) & 1)
			zq, zk := sg.cr_encode_pair(k, ctx_b)
			want := rule_c1[k] if ctx_b == 1 else rule_a[k]
			p := 0
			if dn_mode {
				// Fair apples-to-apples: DeltaNet uses context-tagged query vector zq as its memory coordinate!
				p, _ = sg.cr_dn_predict(&g_dn, arm, &zq)
				sg.cr_dn_update(&g_dn, arm, &zq, p, want)
			} else {
				p, _ = sg.cr_graph_predict(&g_gm, arm, &zq, &zk, ctx_b)
				sg.cr_graph_update(&g_gm, arm, &zq, &zk, ctx_b, p, want)
			}
			if t >= 256 {
				if p == want { res.h3_ok += 1 }
				res.h3_tot += 1
			}
		}

		// --- H4: Unannounced ABA Regime Switch & 10% Noise Interference (ctx_b=0 everywhere!) ---
		if dn_mode { sg.cr_dn_init(&g_dn, sparse_dn) } else { init_graph_arm(&g_gm, arm, seed ~ 0x4444) }
		P_LEN :: 240
		for t in 0..<(3 * P_LEN) {
			k := int(sg.sg_sm64(&rng) & 7)
			phase := 0 if t < P_LEN else (1 if t < 2 * P_LEN else 2)
			ctx_b := 0 // unannounced switch: zero context cue!
			zq, zk := sg.cr_encode_pair(k, ctx_b)
			clean_want := rule_b[k] if phase == 1 else rule_a[k]
			// 10% label noise during Phase 1 (B) to test noise immunity of Cryostasis/QST!
			noisy_want := clean_want
			if phase == 1 && (sg.sg_sm64(&rng) % 10) == 0 {
				noisy_want = (clean_want + 1 + int(sg.sg_sm64(&rng) & 6)) & (sg.CR_CLS - 1)
			}
			p := 0
			if dn_mode {
				p, _ = sg.cr_dn_predict(&g_dn, arm, &zq)
				sg.cr_dn_update(&g_dn, arm, &zq, p, noisy_want)
			} else {
				p, _ = sg.cr_graph_predict(&g_gm, arm, &zq, &zk, ctx_b)
				sg.cr_graph_update(&g_gm, arm, &zq, &zk, ctx_b, p, noisy_want)
			}
			// Measure clean accuracy on key windows
			if phase == 0 && t >= P_LEN - 64 {
				if p == clean_want { res.h4_a_ok += 1 }
				res.h4_a_tot += 1
			} else if phase == 1 && t >= 2 * P_LEN - 64 {
				if p == clean_want { res.h4_b_ok += 1 }
				res.h4_b_tot += 1
			} else if phase == 2 {
				off := t - 2 * P_LEN
				if off < 64 {
					if p == clean_want { res.h4_ret_ok += 1 }
					res.h4_ret_tot += 1
				}
				if off >= P_LEN - 64 {
					if p == clean_want { res.h4_ret_end += 1 }
					res.h4_ret_et += 1
				}
			}
		}

		// Record economy from final H4 state on seed 0
		if s == 0 {
			if dn_mode {
				res.nz_edges, res.state_bytes = sg.cr_dn_count_nz(&g_dn, sparse_dn)
				res.edge_ops = g_dn.edge_ops
			} else {
				res.nz_edges, res.state_bytes = sg.cr_graph_count_nz(&g_gm, arm)
				res.edge_ops = g_gm.edge_ops
			}
		}
	}
	return
}

main :: proc() {
	out_path := `C:\orraea-odin-target\synaptogenesis\synaptogenesis_raw.json`
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--out" && i + 1 < len(os.args) { i += 1; out_path = os.args[i] }
	}

	// SG-G1: Exact Goodfire Bilinear Identity Proof (M=256, d=128, |A_Q|=12, |A_K|=15)
	sg.sg_build_dict(&g_dp, 0x600D_F18E_2026)
	bi_mm, bi_sp_ops, bi_dense_ops := sg.sg_verify_bilinear_seam(&g_dp, 1000, 0xBEEF_1234)
	fmt.printf("BILINEAR_SEAM mismatches=%d sparse_edges=%d dense_edges=%d reduction=%.2fx\n",
		bi_mm, bi_sp_ops, bi_dense_ops, f64(bi_dense_ops) / f64(bi_sp_ops))

	ch := sg.Sg_Chain{}
	names := [13]string{
		"NBA_STATIC_RAND",
		"NBA_FACTORIZED_FIXED",
		"NBA_FACTORIZED_PLASTIC",
		"SYN_SPARSE_RAW",
		"SYN_SPARSE_HOMEO",
		"SYN_SPARSE_QST",
		"SYN_SPARSE_DENDRITE",
		"SYN_FULL_ORGAN",
		"GDA2_FIXED",
		"GDA2_HOMEO",
		"GDA2_QST",
		"GDA2_DENDRITE",
		"GDA2_FULL",
	}

	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	fmt.sbprint(&b, "{\n")
	fmt.sbprint(&b, "  \"schema\": \"synaptogenesis-a001-raw-v1\",\n")
	fmt.sbprint(&b, "  \"authority\": \"proposed\",\n")
	fmt.sbprint(&b, "  \"qualification\": \"HOLD\",\n")
	fmt.sbprintf(&b, "  \"seeds\": %d,\n", SEEDS)
	fmt.sbprintf(&b, "  \"bilinear_mismatches\": %d,\n", bi_mm)
	fmt.sbprintf(&b, "  \"bilinear_sparse_edges\": %d,\n", bi_sp_ops)
	fmt.sbprintf(&b, "  \"bilinear_dense_edges\": %d,\n", bi_dense_ops)
	fmt.sbprint(&b, "  \"arms\": [\n")

	fmt.println("ARM                      | H1_Rec  | H2_Ind  | H3_Ctx  | H4_A    | H4_B10% | H4_RetA | H4_EndA | NZ     | Bytes")
	fmt.println("-------------------------+---------+---------+---------+---------+---------+---------+---------+--------+-------")
	for ai in 0..<13 {
		arm := sg.Sg_Arm(ai)
		r := run_arm(arm)
		rc := sg.sg_receipt_emit(&ch, arm, .H4_ABA_SWITCH, .OK_CRUCIBLE, u64(r.h4_ret_ok), u64(r.h3_ok), r.edge_ops, r.nz_edges, r.state_bytes, u16(r.h4_ret_ok), u16(r.h4_ret_tot))
		_ = rc
		fmt.printf("%-24s | %6.2f%% | %6.2f%% | %6.2f%% | %6.2f%% | %6.2f%% | %6.2f%% | %6.2f%% | %6d | %5d\n",
			names[ai],
			100.0 * f64(r.h1_ok) / f64(r.h1_tot),
			100.0 * f64(r.h2_ok) / f64(r.h2_tot),
			100.0 * f64(r.h3_ok) / f64(r.h3_tot),
			100.0 * f64(r.h4_a_ok) / f64(r.h4_a_tot),
			100.0 * f64(r.h4_b_ok) / f64(r.h4_b_tot),
			100.0 * f64(r.h4_ret_ok) / f64(r.h4_ret_tot),
			100.0 * f64(r.h4_ret_end) / f64(r.h4_ret_et),
			r.nz_edges, r.state_bytes)
		comma := "," if ai + 1 < 13 else ""
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b, "\"arm\": \"%s\", \"h1\": [%d, %d], \"h2\": [%d, %d], \"h3\": [%d, %d], \"h4_a\": [%d, %d], \"h4_b\": [%d, %d], \"h4_ret\": [%d, %d], \"h4_end\": [%d, %d], \"edge_ops\": %d, \"nz_edges\": %d, \"state_bytes\": %d}%s\n",
			names[ai],
			r.h1_ok, r.h1_tot, r.h2_ok, r.h2_tot, r.h3_ok, r.h3_tot,
			r.h4_a_ok, r.h4_a_tot, r.h4_b_ok, r.h4_b_tot, r.h4_ret_ok, r.h4_ret_tot, r.h4_ret_end, r.h4_ret_et,
			r.edge_ops, r.nz_edges, r.state_bytes, comma)
	}
	fmt.sbprint(&b, "  ],\n")
	fmt.sbprintf(&b, "  \"receipt_root\": \"0x%016x\",\n", ch.root)
	fmt.sbprintf(&b, "  \"receipt_bytes\": %d\n", size_of(sg.Sg_Receipt_64))
	fmt.sbprint(&b, "}\n")

	_ = os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
	fmt.printf("SYNAPTOGENESIS_OK receipt_root=0x%016x out=%s\n", ch.root, out_path)
	if bi_mm != 0 { os.exit(1) }
}
