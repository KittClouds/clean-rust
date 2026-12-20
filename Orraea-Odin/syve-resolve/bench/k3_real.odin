package main

// Gate R4-K3 real-corpus emitter. Reads a packet of runtime-observable fields only
// (title/sig/path/body text, attachment_bytes, query text, budgets) and prints, per query
// and per frozen Ring 2 profile: the R4-D vector + router state, the rankings of every
// R4-R arm and R4-Full, and the R4-A selections over the R4-0 and R4-Full menus.
// Grading (nDCG/Recall/MRR, Complete@Budget, AUROC, paired bootstrap) happens in
// scripts/k3.py, which alone reads the qrels / witness files.

import "core:fmt"
import sw "../../syve-weave/src"
import sp "../../syve-span/src"
import r "../src"

Real_Packet :: struct {
	mode:    string,
	docs:    [][4]string,
	attach:  []u32,
	queries: []string,
	budget:  [3]i64,
	ring3:   bool,
	n:       int,
	reps:    int,
	seed:    u64,
	gs:      []int,
}

run_real :: proc(p: ^Real_Packet) {
	inputs := make([]r.Resolve_Corpus_Input, len(p.docs))
	defer delete(inputs)
	for d, i in p.docs {
		inputs[i].acl_mask = 1
		inputs[i].fields = d
		if i < len(p.attach) do inputs[i].attachment_bytes = p.attach[i]
	}
	c := new(r.Resolve_Corpus)
	defer free(c)
	assert(r.resolve_corpus_build(c, inputs, .ZF_BXQ_Plus, p.ring3))
	defer r.resolve_corpus_destroy(c)
	ws := new(r.Resolve_Workspace)
	defer free(ws)
	r.resolve_workspace_init(ws, u32(len(inputs)))
	defer r.resolve_workspace_destroy(ws)

	for m, i in c.meta {
		qd := 0
		if c.ring3 {
			if qdoc, ok := sp.quantum_doc_for_id(&c.span_idx.quantum, u32(i)); ok do qd = int(qdoc.quantum_count)
		}
		fmt.println("meta", i, m.text_bytes, m.text_tokens, m.attachment_bytes, qd)
	}
	budget := r.Assembly_Budget{item_budget = int(p.budget[0]), byte_budget = u64(p.budget[1]), token_budget = u64(p.budget[2])}
	profiles := [2]r.Resolve_Profile{r.PROFILE_R2_E_ZFBXQ_RIDF, r.PROFILE_R2_B_OLXQ}
	arms := [5]r.Resolve_Arm{.R4_0, .R4_R, .R4_R_Always, .R4_R_WholeDoc, .R4_Full}
	for prof, pi in profiles {
		r.resolve_corpus_retune(c, prof.scorer)
		for q, qi in p.queries {
			plan := sw.weave_compile_query(c.ctx.weave, q, prof.cov_cfg)
			for arm in arms {
				st: r.Resolve_Stats
				ranked := r.resolve_query(&c.ctx, ws, &plan, q, prof, 1, arm, &st)
				if arm == .R4_R {
					v := st.diag
					fmt.printfln("diag %d %d %d %d %.9g %.9g %.9g %.9g %.9g %.9g %.9g %.9g %d %d %d", qi, pi, int(v.state), v.hits,
						v.s_vis_hat, v.c_full, v.u_rare, v.delta_12, v.clarity_1, v.top2_c_full, v.u_oov, v.m_vis,
						plan.visible_groups, plan.oov_groups, v.g_rare)
				}
				fmt.printf("rank %d %d %d %d %d %d %d %d %d %d %d %d", qi, pi, int(arm), int(st.pass2_used), st.tie_clusters, st.tie_3b_invocations,
					int(st.tie_trigger_suppressed_plateau), int(st.abstained), st.tie_reordered, st.rm3.terms, st.rm3.anchored_docs, st.rm3.new_candidates)
				for h in ranked[:min(len(ranked), 32)] do fmt.printf(" %d", h.doc_id)
				fmt.println()
				if arm == .R4_0 || arm == .R4_Full {
					src := 0 if arm == .R4_0 else 1
					for variant in 0 ..< 4 {
						b := budget
						b.atomic_objects = (variant & 1) == 0
						b.adaptive_stop = (variant & 2) != 0
						res := r.resolve_assemble(&c.ctx, ws, &plan, q, prof, ranked, b)
						fmt.printf("asm %d %d %d %d %d %d", qi, pi, src, variant, res.count, int(res.stopped_adaptive))
						for k in 0 ..< res.count do fmt.printf(" %d", res.ids[k])
						fmt.println()
					}
				}
			}
		}
	}
}
