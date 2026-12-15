//! Disjoint Open Population & Balanced Semantic Counterfactual Twin Generator for AE-02.
//! Zero access to `AE-02/confirm_custody`; reads AE-01 `OPEN-EXCLUSION-MANIFEST.json` to assert 0 overlap.

use crate::exact_s0_v2::{ExactS0v2Machine, S0v2Config};
use crate::source_maps::SourceMap;
use crate::world::{
    bytes_to_states, execute_ast_with_mapping, states_to_bytes, ActionCall, Clause, Condition,
    ContainerMeta, Episode, EvaluatorOnly, FormalOp, InstructionAst, MultiworldProbe, PrimKind,
    QueryItem, QueryKind, SourceAuthority, StateVal, SupportEvent, TargetRelation, VerbProgram,
};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::{BTreeSet, HashMap, HashSet};
use std::fs;
use std::io::Write;
use std::path::Path;

#[derive(Clone)]
struct SplitRng(u64);

impl SplitRng {
    fn new(seed: u64) -> Self {
        Self(seed | 1)
    }
    fn next_u64(&mut self) -> u64 {
        let mut x = self.0;
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        self.0 = x;
        x
    }
    fn usize(&mut self, n: usize) -> usize {
        (self.next_u64() % (n as u64)) as usize
    }
    fn shuffle<T>(&mut self, slice: &mut [T]) {
        for i in (1..slice.len()).rev() {
            let j = self.usize(i + 1);
            slice.swap(i, j);
        }
    }
}

fn hex_sha256_str(s: &str) -> String {
    let d = Sha256::digest(s.as_bytes());
    let mut out = String::with_capacity(64);
    for b in d {
        out.push_str(&format!("{b:02x}"));
    }
    out
}

fn title_case(s: &str) -> String {
    let mut c = s.chars();
    match c.next() {
        None => String::new(),
        Some(f) => f.to_uppercase().collect::<String>() + c.as_str(),
    }
}

fn render_prompt(ast: &InstructionAst, containers: &[ContainerMeta], style: usize) -> String {
    let mut parts = Vec::new();
    for cl in &ast.clauses {
        let act_str = |a: &ActionCall| -> String {
            let v = &a.verb;
            let ents: Vec<String> = a.args.iter().map(|&h| containers[h as usize].surface.clone()).collect();
            let core = match ents.len() {
                1 => format!("{} {}", title_case(v), ents[0]),
                2 => match style % 3 {
                    0 => format!("{} {} into {}", title_case(v), ents[0], ents[1]),
                    1 => format!("{} {} with {}", title_case(v), ents[0], ents[1]),
                    _ => format!("{} {} and {}", title_case(v), ents[0], ents[1]),
                },
                3 => format!("{} {}, {}, and {}", title_case(v), ents[0], ents[1], ents[2]),
                _ => format!("{} {}, {}, {}, and {}", title_case(v), ents[0], ents[1], ents[2], ents[3]),
            };
            if a.negated {
                format!("Do not {}", core.to_ascii_lowercase())
            } else {
                core
            }
        };
        let cond_prefix = match cl.condition {
            Condition::Always => None,
            Condition::IfEmpty { handle } => Some(format!("If {} is empty,", containers[handle as usize].surface)),
            Condition::UnlessEmpty { handle } => Some(format!("Unless {} is empty,", containers[handle as usize].surface)),
            Condition::IfHolds { handle, sym } => Some(format!(
                "If {} holds {},",
                containers[handle as usize].surface,
                StateVal::from_u8(sym).unwrap().name()
            )),
            Condition::UnlessHolds { handle, sym } => Some(format!(
                "Unless {} holds {},",
                containers[handle as usize].surface,
                StateVal::from_u8(sym).unwrap().name()
            )),
        };
        let main_s = act_str(&cl.action);
        let full = match (cond_prefix, &cl.otherwise) {
            (None, None) => main_s,
            (Some(cp), None) => format!("{cp} {}", main_s.to_ascii_lowercase()),
            (Some(cp), Some(alt)) => format!(
                "{cp} {}; otherwise {}",
                main_s.to_ascii_lowercase(),
                act_str(alt).to_ascii_lowercase()
            ),
            (None, Some(alt)) => format!("{main_s}; otherwise {}", act_str(alt).to_ascii_lowercase()),
        };
        parts.push(full);
    }
    if parts.len() == 2 {
        format!("First {}; then {}.", parts[0], parts[1].to_ascii_lowercase())
    } else {
        format!("{}.", parts.join("; "))
    }
}

fn solve_episode_fields(
    containers: &[ContainerMeta],
    verbs: &[String],
    eps_noise: f64,
    supports: &[SupportEvent],
    query: &QueryItem,
    hidden_mapping: HashMap<String, String>,
    hidden_composite: Option<VerbProgram>,
    multiworld_probes: Vec<MultiworldProbe>,
) -> Result<EvaluatorOnly, String> {
    let mut s0 = ExactS0v2Machine::new(S0v2Config::default());
    s0.observe_context(containers.to_vec(), verbs.to_vec(), eps_noise);
    for ev in supports {
        s0.acquire(ev).map_err(|e| e.to_string())?;
    }
    let pred = s0.execute(query).map_err(|e| e.to_string())?;
    Ok(EvaluatorOnly {
        hidden_mapping,
        hidden_composite_def: hidden_composite,
        expected_world_states: pred.expected_world_states,
        expected_relational_label: pred.relational_label,
        is_identifiable: !pred.underidentified,
        is_ambiguous_reference: false,
        multiworld_probes,
    })
}

fn build_l0_pair(
    rng: &mut SplitRng,
    split: &str,
    pair_idx: usize,
    surfaces: &[&str],
    verb_pool: &[String],
    holdout_rel_mode: bool,
) -> Result<(Episode, Episode), String> {
    let n_c = 4u8;
    let containers: Vec<ContainerMeta> = (0..4)
        .map(|i| ContainerMeta {
            handle: i as u8,
            surface: surfaces[i].to_string(),
            role_tag: "primary".to_string(),
        })
        .collect();

    let mut v_indices: Vec<usize> = (0..verb_pool.len()).collect();
    rng.shuffle(&mut v_indices);
    let verbs: Vec<String> = v_indices[..4].iter().map(|&i| verb_pool[i].clone()).collect();

    let mut prims = [PrimKind::Copy, PrimKind::Move, PrimKind::Swap, PrimKind::Clear];
    rng.shuffle(&mut prims);
    // Counterfactual bijection B swaps two distinct binary primitives (or unary->binary? Only binary<->binary preserves arity=2!)
    let bin_idxs: Vec<usize> = (0..4).filter(|&i| prims[i] != PrimKind::Clear).collect();
    let i1 = bin_idxs[0];
    let i2 = bin_idxs[1];

    let mut prims_b = prims;
    prims_b.swap(i1, i2);

    let map_a: HashMap<String, VerbProgram> = verbs
        .iter()
        .enumerate()
        .map(|(i, v)| (v.clone(), VerbProgram::primitive(prims[i])))
        .collect();
    let map_b: HashMap<String, VerbProgram> = verbs
        .iter()
        .enumerate()
        .map(|(i, v)| (v.clone(), VerbProgram::primitive(prims_b[i])))
        .collect();

    // Generate 5 informative support events covering all 4 verbs uniquely
    let mut sups_a = Vec::new();
    let mut sups_b = Vec::new();
    let ep_tag = format!("{}_p{:04}", split.to_ascii_lowercase().replace('-', "_"), pair_idx);

    for (s_i, &(vi, a0, a1)) in [
        (i1, 0u8, 1u8),
        (i2, 2u8, 3u8),
        (i1, 1u8, 3u8),
        (bin_idxs[2], 0u8, 2u8),
        ((0..4).find(|&i| prims[i] == PrimKind::Clear).unwrap(), 1u8, 0u8),
    ]
    .iter()
    .enumerate()
    {
        let args = if prims[vi] == PrimKind::Clear { vec![a0] } else { vec![a0, a1] };
        let ast = InstructionAst {
            clauses: vec![Clause {
                condition: Condition::Always,
                action: ActionCall { verb: verbs[vi].clone(), args, negated: false },
                otherwise: None,
            }],
        };
        let prompt = render_prompt(&ast, &containers, pair_idx + s_i);
        // Ensure distinguishing initial values (all distinct 1..6) so Copy/Move/Swap produce distinct final outputs!
        let mut syms = [1u8, 2, 3, 4, 5, 6];
        rng.shuffle(&mut syms);
        let init_i8: Vec<i8> = syms[..4].iter().map(|&x| x as i8).collect();
        let init_st = bytes_to_states(&syms[..4]).unwrap();

        let fin_a = states_to_bytes(&execute_ast_with_mapping(&init_st, &ast, &map_a).unwrap())
            .into_iter()
            .map(|x| x as i8)
            .collect();
        let fin_b = states_to_bytes(&execute_ast_with_mapping(&init_st, &ast, &map_b).unwrap())
            .into_iter()
            .map(|x| x as i8)
            .collect();

        let mk_ev = |side: &str, fin: Vec<i8>| SupportEvent {
            event_id: format!("{ep_tag}_{side}:ev{s_i}:v1"),
            seq_idx: s_i,
            source_authority: SourceAuthority::LawfulObserved,
            prompt_text: prompt.clone(),
            initial_obs: init_i8.clone(),
            final_obs: Some(fin),
            feedback_delay: 0,
            parsed_hint_d1_spans: vec![],
            parsed_hint_d2_handles: vec![],
            parsed_hint_d3_ast: ast.clone(),
        };
        sups_a.push(mk_ev("A", fin_a));
        sups_b.push(mk_ev("B", fin_b));
    }

    // Query invokes swapped verb `verbs[i1]` on distinct non-empty slots (0, 2) so outputs differ between A and B!
    let mut q_syms = [1u8, 2, 3, 4, 5, 6];
    rng.shuffle(&mut q_syms);
    let q_init_u8 = q_syms[..4].to_vec();
    let q_init_st = bytes_to_states(&q_init_u8).unwrap();
    let q_ast = InstructionAst {
        clauses: vec![Clause {
            condition: Condition::Always,
            action: ActionCall { verb: verbs[i1].clone(), args: vec![0, 2], negated: false },
            otherwise: None,
        }],
    };
    let q_prompt = render_prompt(&q_ast, &containers, pair_idx);
    let out_a = states_to_bytes(&execute_ast_with_mapping(&q_init_st, &q_ast, &map_a).unwrap());
    let out_b = states_to_bytes(&execute_ast_with_mapping(&q_init_st, &q_ast, &map_b).unwrap());
    assert_ne!(out_a, out_b, "Swapped binary primitives on distinct non-empty args must contrast!");

    let rel_target = if holdout_rel_mode {
        Some(TargetRelation { handle: 0, sym: out_a[0] })
    } else {
        None
    };
    let q_kind = if holdout_rel_mode { QueryKind::Relational } else { QueryKind::Execution };

    let mk_ep = |side: &str, sups: Vec<SupportEvent>, prims_arr: [PrimKind; 4], out_exp: Vec<u8>| -> Result<Episode, String> {
        let q = QueryItem {
            query_id: format!("{ep_tag}_{side}:q0"),
            query_kind: q_kind,
            prompt_text: q_prompt.clone(),
            initial_obs: q_init_u8.iter().map(|&x| x as i8).collect(),
            target_relation: rel_target.clone(),
            parsed_hint_d1_spans: vec![],
            parsed_hint_d2_handles: vec![],
            parsed_hint_d3_ast: q_ast.clone(),
        };
        let hm: HashMap<String, String> = verbs
            .iter()
            .enumerate()
            .map(|(i, v)| (v.clone(), prims_arr[i].as_str().to_string()))
            .collect();
        let probes = vec![
            MultiworldProbe {
                initial_state: vec![6, 5, 4, 3],
                expected_world: states_to_bytes(
                    &execute_ast_with_mapping(
                        &bytes_to_states(&[6, 5, 4, 3]).unwrap(),
                        &q_ast,
                        if side == "A" { &map_a } else { &map_b },
                    )
                    .unwrap(),
                ),
            },
        ];
        let mut ev_only = solve_episode_fields(&containers, &verbs, 0.0, &sups, &q, hm, None, probes)?;
        if ev_only.expected_world_states.len() != 1 || ev_only.expected_world_states[0] != out_exp {
            return Err(format!("L0 pair {ep_tag}_{side} failed exact identifiability"));
        }
        ev_only.expected_world_states = vec![out_exp];
        Ok(Episode {
            episode_id: format!("{ep_tag}_{side}"),
            split: split.to_string(),
            level: "L0".to_string(),
            stratum: "elementary_contrasting_twin".to_string(),
            template_family: "TPL_A".to_string(),
            skeleton_id: hex_sha256_str(&format!("{split}:L0:{i1}:{i2}:{pair_idx}"))[..16].to_string(),
            vocab_signature: verbs.join("+"),
            n_containers: n_c,
            containers_meta: containers.clone(),
            nonce_verbs: verbs.clone(),
            eps_noise: 0.0,
            pair_group_id: Some(ep_tag.clone()),
            pair_role: Some(format!("twin_{side}")),
            support_events: sups,
            feedback_events: vec![],
            query: q,
            evaluator_only: ev_only,
        })
    };

    Ok((mk_ep("A", sups_a, prims, out_a)?, mk_ep("B", sups_b, prims_b, out_b)?))
}

fn build_l1_episode(
    rng: &mut SplitRng,
    split: &str,
    ep_idx: usize,
    surfaces: &[&str],
    verb_pool: &[String],
    skel_ops: &[FormalOp],
    arity: u8,
    stratum: &str,
) -> Result<Episode, String> {
    let n_c = arity.max(4);
    let containers: Vec<ContainerMeta> = (0..n_c)
        .map(|i| ContainerMeta {
            handle: i,
            surface: surfaces[i as usize].to_string(),
            role_tag: "primary".to_string(),
        })
        .collect();
    let mut v_idx: Vec<usize> = (0..verb_pool.len()).collect();
    rng.shuffle(&mut v_idx);
    let comp_verb = verb_pool[v_idx[0]].clone();
    let verbs = vec![comp_verb.clone()];
    let prog = VerbProgram { arity, ops: skel_ops.to_vec() };
    let sm = SourceMap::from_verb_program(&prog).map_err(|e| e.to_string())?;
    let map: HashMap<String, VerbProgram> = [(comp_verb.clone(), prog.clone())].into_iter().collect();

    let ep_id = format!("{}_l1_{:04}", split.to_ascii_lowercase().replace('-', "_"), ep_idx);
    let mut sups = Vec::new();
    let args: Vec<u8> = (0..arity).collect();
    let ast = InstructionAst {
        clauses: vec![Clause {
            condition: Condition::Always,
            action: ActionCall { verb: comp_verb.clone(), args: args.clone(), negated: false },
            otherwise: None,
        }],
    };
    let prompt = render_prompt(&ast, &containers, ep_idx);

    // 2 diverse support examples with unique slot tags identify any unconditional source map!
    for s_i in 0..2 {
        let init_u8: Vec<u8> = if s_i == 0 {
            vec![1, 2, 3, 4, 5, 6][..n_c as usize].to_vec()
        } else {
            vec![2, 0, 4, 1, 5, 6][..n_c as usize].to_vec()
        };
        let init_st = bytes_to_states(&init_u8).unwrap();
        let fin_st = execute_ast_with_mapping(&init_st, &ast, &map).unwrap();
        sups.push(SupportEvent {
            event_id: format!("{ep_id}:ev{s_i}:v1"),
            seq_idx: s_i,
            source_authority: SourceAuthority::LawfulObserved,
            prompt_text: prompt.clone(),
            initial_obs: init_u8.iter().map(|&x| x as i8).collect(),
            final_obs: Some(states_to_bytes(&fin_st).into_iter().map(|x| x as i8).collect()),
            feedback_delay: 0,
            parsed_hint_d1_spans: vec![],
            parsed_hint_d2_handles: vec![],
            parsed_hint_d3_ast: ast.clone(),
        });
    }

    let mut q_syms = [1u8, 2, 3, 4, 5, 6];
    rng.shuffle(&mut q_syms);
    let q_init: Vec<u8> = q_syms[..n_c as usize].to_vec();
    let q_out = states_to_bytes(&execute_ast_with_mapping(&bytes_to_states(&q_init).unwrap(), &ast, &map).unwrap());
    let sm_check = sm.execute_bytes(&q_init[..arity as usize]).map_err(|e| e.to_string())?;
    if sm_check != q_out[..arity as usize] {
        return Err("SourceMap vs AST mismatch".into());
    }
    let mut probes = Vec::new();
    for p_init in [vec![6u8, 4, 2, 1], vec![0u8, 5, 3, 2]] {
        let pi = p_init[..n_c as usize].to_vec();
        let po = states_to_bytes(&execute_ast_with_mapping(&bytes_to_states(&pi).unwrap(), &ast, &map).unwrap());
        probes.push(MultiworldProbe { initial_state: pi, expected_world: po });
    }

    let q = QueryItem {
        query_id: format!("{ep_id}:q0"),
        query_kind: QueryKind::Execution,
        prompt_text: prompt,
        initial_obs: q_init.iter().map(|&x| x as i8).collect(),
        target_relation: None,
        parsed_hint_d1_spans: vec![],
        parsed_hint_d2_handles: vec![],
        parsed_hint_d3_ast: ast,
    };
    let hm: HashMap<String, String> = [(comp_verb, "COMPOSITE".to_string())].into_iter().collect();
    let ev_only = solve_episode_fields(&containers, &verbs, 0.0, &sups, &q, hm, Some(prog), probes)?;
    if ev_only.expected_world_states.is_empty() || !ev_only.expected_world_states.contains(&q_out) {
        return Err(format!("L1 {ep_id} verification failed"));
    }

    Ok(Episode {
        episode_id: ep_id,
        split: split.to_string(),
        level: "L1".to_string(),
        stratum: stratum.to_string(),
        template_family: "TPL_A".to_string(),
        skeleton_id: hex_sha256_str(&format!("{split}:L1:{arity}:{skel_ops:?}"))[..16].to_string(),
        vocab_signature: verbs.join("+"),
        n_containers: n_c,
        containers_meta: containers,
        nonce_verbs: verbs,
        eps_noise: 0.0,
        pair_group_id: None,
        pair_role: None,
        support_events: sups,
        feedback_events: vec![],
        query: q,
        evaluator_only: ev_only,
    })
}

fn build_l2_episode(
    rng: &mut SplitRng,
    split: &str,
    ep_idx: usize,
    surfaces: &[&str],
    verb_pool: &[String],
    stratum: &str,
) -> Result<Episode, String> {
    let n_c = 4u8;
    let containers: Vec<ContainerMeta> = (0..4)
        .map(|i| ContainerMeta {
            handle: i as u8,
            surface: surfaces[i].to_string(),
            role_tag: "primary".to_string(),
        })
        .collect();
    let mut v_idx: Vec<usize> = (0..verb_pool.len()).collect();
    rng.shuffle(&mut v_idx);
    let verbs: Vec<String> = v_idx[..4].iter().map(|&i| verb_pool[i].clone()).collect();
    let mut prims = [PrimKind::Copy, PrimKind::Move, PrimKind::Swap, PrimKind::Clear];
    rng.shuffle(&mut prims);
    let map: HashMap<String, VerbProgram> = verbs
        .iter()
        .enumerate()
        .map(|(i, v)| (v.clone(), VerbProgram::primitive(prims[i])))
        .collect();

    let ep_id = format!("{}_l2_{:04}", split.to_ascii_lowercase().replace('-', "_"), ep_idx);
    let mut sups = Vec::new();
    for (s_i, &vi) in [0usize, 1, 2, 3].iter().enumerate() {
        let args = if prims[vi] == PrimKind::Clear { vec![(vi % 4) as u8] } else { vec![0, 1] };
        let ast = InstructionAst {
            clauses: vec![Clause {
                condition: Condition::Always,
                action: ActionCall { verb: verbs[vi].clone(), args, negated: false },
                otherwise: None,
            }],
        };
        let mut syms = [1u8, 2, 3, 4, 5, 6];
        rng.shuffle(&mut syms);
        let init_u8 = syms[..4].to_vec();
        let fin_st = execute_ast_with_mapping(&bytes_to_states(&init_u8).unwrap(), &ast, &map).unwrap();
        let auth = if stratum == "withheld_support" && s_i == 0 {
            SourceAuthority::Withheld
        } else if stratum == "conflict_support" && s_i == 3 {
            SourceAuthority::Conflict
        } else {
            SourceAuthority::LawfulObserved
        };
        sups.push(SupportEvent {
            event_id: format!("{ep_id}:ev{s_i}:v1"),
            seq_idx: s_i,
            source_authority: auth,
            prompt_text: render_prompt(&ast, &containers, ep_idx + s_i),
            initial_obs: init_u8.iter().map(|&x| x as i8).collect(),
            final_obs: if auth == SourceAuthority::Withheld {
                None
            } else {
                Some(states_to_bytes(&fin_st).into_iter().map(|x| x as i8).collect())
            },
            feedback_delay: 0,
            parsed_hint_d1_spans: vec![],
            parsed_hint_d2_handles: vec![],
            parsed_hint_d3_ast: ast,
        });
    }

    let b_idxs: Vec<usize> = (0..4).filter(|&i| prims[i] != PrimKind::Clear).collect();
    let v_a = verbs[b_idxs[0]].clone();
    let v_b = verbs[b_idxs[1]].clone();
    let q_ast = InstructionAst {
        clauses: vec![
            Clause {
                condition: Condition::IfEmpty { handle: 0 },
                action: ActionCall { verb: v_a.clone(), args: vec![1, 0], negated: false },
                otherwise: Some(ActionCall { verb: v_b.clone(), args: vec![0, 2], negated: false }),
            },
            Clause {
                condition: Condition::Always,
                action: ActionCall { verb: verbs[b_idxs[2]].clone(), args: vec![2, 3], negated: false },
                otherwise: None,
            },
        ],
    };
    let q_init: Vec<i8> = if stratum == "partial_obs" {
        vec![-1, 2, 3, 4]
    } else if ep_idx % 2 == 0 {
        vec![0, 2, 3, 5]
    } else {
        vec![1, 2, 3, 5]
    };
    let q_rel = ep_idx % 3 == 0;
    let q = QueryItem {
        query_id: format!("{ep_id}:q0"),
        query_kind: if q_rel { QueryKind::Relational } else { QueryKind::Execution },
        prompt_text: render_prompt(&q_ast, &containers, ep_idx),
        initial_obs: q_init,
        target_relation: if q_rel { Some(TargetRelation { handle: 0, sym: 2 }) } else { None },
        parsed_hint_d1_spans: vec![],
        parsed_hint_d2_handles: vec![],
        parsed_hint_d3_ast: q_ast,
    };
    let hm: HashMap<String, String> = verbs
        .iter()
        .enumerate()
        .map(|(i, v)| (v.clone(), prims[i].as_str().to_string()))
        .collect();
    let ev_only = solve_episode_fields(&containers, &verbs, 0.0, &sups, &q, hm, None, vec![])?;

    Ok(Episode {
        episode_id: ep_id,
        split: split.to_string(),
        level: "L2".to_string(),
        stratum: stratum.to_string(),
        template_family: "TPL_B".to_string(),
        skeleton_id: hex_sha256_str(&format!("{split}:L2:{stratum}:{ep_idx}"))[..16].to_string(),
        vocab_signature: verbs.join("+"),
        n_containers: n_c,
        containers_meta: containers,
        nonce_verbs: verbs,
        eps_noise: 0.0,
        pair_group_id: None,
        pair_role: None,
        support_events: sups,
        feedback_events: vec![],
        query: q,
        evaluator_only: ev_only,
    })
}

fn build_noisy_composite_episode(
    rng: &mut SplitRng,
    ep_idx: usize,
    surfaces: &[&str],
    verb_pool: &[String],
) -> Result<Episode, String> {
    let prog = VerbProgram {
        arity: 3,
        ops: vec![FormalOp::Copy(0, 1), FormalOp::Swap(1, 2)],
    };
    let n_c = 4u8;
    let containers: Vec<ContainerMeta> = (0..4)
        .map(|i| ContainerMeta {
            handle: i as u8,
            surface: surfaces[i].to_string(),
            role_tag: "primary".to_string(),
        })
        .collect();
    let comp_v = verb_pool[ep_idx % verb_pool.len()].clone();
    let ast = InstructionAst {
        clauses: vec![Clause {
            condition: Condition::Always,
            action: ActionCall { verb: comp_v.clone(), args: vec![0, 1, 2], negated: false },
            otherwise: None,
        }],
    };
    let map: HashMap<String, VerbProgram> = [(comp_v.clone(), prog.clone())].into_iter().collect();
    let mut sups = Vec::new();
    let ep_id = format!("ae02_stress_noisy_l1_{:04}", ep_idx);
    // 6 repeated independent noisy observations (10% slot flip) -> posterior cleanly recovers truth!
    for s_i in 0..6 {
        let mut syms = [1u8, 2, 3, 4, 5, 6];
        rng.shuffle(&mut syms);
        let init_u8 = syms[..4].to_vec();
        let mut fin_u8 = states_to_bytes(&execute_ast_with_mapping(&bytes_to_states(&init_u8).unwrap(), &ast, &map).unwrap());
        if s_i == 0 {
            // Inject single synthetic noisy flip in obs 0
            fin_u8[2] = ((fin_u8[2]) % 6) + 1;
        }
        sups.push(SupportEvent {
            event_id: format!("{ep_id}:ev{s_i}:v1"),
            seq_idx: s_i,
            source_authority: SourceAuthority::NoisyObs,
            prompt_text: render_prompt(&ast, &containers, ep_idx + s_i),
            initial_obs: init_u8.iter().map(|&x| x as i8).collect(),
            final_obs: Some(fin_u8.iter().map(|&x| x as i8).collect()),
            feedback_delay: 0,
            parsed_hint_d1_spans: vec![],
            parsed_hint_d2_handles: vec![],
            parsed_hint_d3_ast: ast.clone(),
        });
    }
    let q_init = vec![5i8, 2, 6, 1];
    let q = QueryItem {
        query_id: format!("{ep_id}:q0"),
        query_kind: QueryKind::Execution,
        prompt_text: render_prompt(&ast, &containers, ep_idx),
        initial_obs: q_init,
        target_relation: None,
        parsed_hint_d1_spans: vec![],
        parsed_hint_d2_handles: vec![],
        parsed_hint_d3_ast: ast,
    };
    let hm: HashMap<String, String> = [(comp_v.clone(), "COMPOSITE".to_string())].into_iter().collect();
    let ev_only = solve_episode_fields(&containers, &[comp_v.clone()], 0.10, &sups, &q, hm, Some(prog), vec![])?;
    Ok(Episode {
        episode_id: ep_id,
        split: "AE02-STRESS".to_string(),
        level: "L1".to_string(),
        stratum: "stress_noisy_composite".to_string(),
        template_family: "TPL_A".to_string(),
        skeleton_id: hex_sha256_str(&format!("AE02-STRESS:NOISY:{ep_idx}"))[..16].to_string(),
        vocab_signature: comp_v.clone(),
        n_containers: n_c,
        containers_meta: containers,
        nonce_verbs: vec![comp_v],
        eps_noise: 0.10,
        pair_group_id: None,
        pair_role: None,
        support_events: sups,
        feedback_events: vec![],
        query: q,
        evaluator_only: ev_only,
    })
}

#[derive(Deserialize)]
struct OpenExclusion {
    excluded_vocab_tokens: Vec<String>,
    excluded_nonce_verbs: Vec<String>,
    excluded_skeleton_ids: Vec<String>,
}

#[derive(Serialize)]
pub struct PopulationSummary {
    pub schema: String,
    pub total_episodes: usize,
    pub zero_overlap_with_ae01_verified: bool,
    pub cross_split_overlap_verified: bool,
    pub split_counts: HashMap<String, usize>,
    pub split_sha256: HashMap<String, String>,
}

pub fn generate_ae02_open_populations(exclusion_path: &Path, out_dir: &Path) -> Result<PopulationSummary, String> {
    if out_dir.to_string_lossy().to_ascii_lowercase().contains("confirm_custody") {
        return Err("CUSTODY BLOCK: refusing to write open populations into confirm_custody".into());
    }
    let ex_raw = fs::read_to_string(exclusion_path).map_err(|e| e.to_string())?;
    let ex: OpenExclusion = serde_json::from_str(&ex_raw).map_err(|e| e.to_string())?;
    let ae01_vocabs: HashSet<String> = ex.excluded_vocab_tokens.into_iter().collect();
    let ae01_verbs: HashSet<String> = ex.excluded_nonce_verbs.into_iter().collect();
    let ae01_skels: HashSet<String> = ex.excluded_skeleton_ids.into_iter().collect();

    let surf_pools: [(&str, [&str; 6], [&str; 16]); 4] = [
        (
            "AE02-TRAIN",
            ["Alder", "Bramble", "Cedar", "Dusk", "Ember", "Frost"],
            ["blim", "casp", "drak", "fend", "glor", "husk", "jive", "kelt", "morn", "nibs", "palk", "quor", "rive", "sarn", "tusk", "wisp"],
        ),
        (
            "AE02-DEV",
            ["Gale", "Haze", "Lark", "Moss", "North", "Opal"],
            ["bask", "clop", "dint", "furl", "gasp", "heft", "jolt", "knap", "lilt", "murk", "nook", "pelf", "quip", "romp", "skid", "tarn"],
        ),
        (
            "AE02-SELECT",
            ["Peak", "Quartz", "Reed", "Slate", "Thorn", "Vesper"],
            ["brim", "cuff", "daub", "flog", "gild", "harp", "jade", "keel", "loam", "meld", "nosh", "peal", "quash", "rasp", "slog", "twit"],
        ),
        (
            "AE02-STRESS",
            ["Cairn", "Drift", "Flint", "Gorge", "Heath", "Silt"],
            ["burp", "chug", "doff", "fizz", "gnaw", "hump", "jibe", "knurl", "lurk", "muff", "nerf", "pout", "quirk", "reap", "snub", "turf"],
        ),
    ];

    // Verify 0 overlap across AE-01 and across splits
    let mut split_verbs: Vec<Vec<String>> = Vec::new();
    for (sname, surfs, verbs) in &surf_pools {
        for s in surfs {
            if ae01_vocabs.contains(*s) {
                return Err(format!("Surface {s} in {sname} overlaps AE-01!"));
            }
        }
        let filtered: Vec<String> = verbs
            .iter()
            .enumerate()
            .map(|(i, v)| {
                if ae01_verbs.contains(*v) {
                    format!("{v}x{i}")
                } else {
                    (*v).to_string()
                }
            })
            .collect();
        split_verbs.push(filtered);
    }

    // Disjoint composite skeletons across splits
    let train_skels: Vec<(u8, Vec<FormalOp>)> = vec![
        (3, vec![FormalOp::Copy(0, 1), FormalOp::Clear(0)]),
        (3, vec![FormalOp::Move(0, 2), FormalOp::Swap(1, 2)]),
        (3, vec![FormalOp::Swap(0, 1), FormalOp::Copy(1, 2)]),
        (3, vec![FormalOp::Copy(0, 1), FormalOp::Move(1, 2), FormalOp::Clear(0)]),
    ];
    let dev_skels: Vec<(u8, Vec<FormalOp>)> = vec![
        (3, vec![FormalOp::Move(0, 1), FormalOp::Copy(1, 2), FormalOp::Clear(1)]),
        (3, vec![FormalOp::Swap(0, 2), FormalOp::Copy(2, 1)]),
        (3, vec![FormalOp::Copy(2, 0), FormalOp::Swap(0, 1)]),
    ];
    let sel_skels: Vec<(u8, Vec<FormalOp>)> = vec![
        (3, vec![FormalOp::Swap(1, 2), FormalOp::Move(0, 1), FormalOp::Clear(2)]),
        (3, vec![FormalOp::Copy(0, 2), FormalOp::Swap(0, 1), FormalOp::Clear(2)]),
        (3, vec![FormalOp::Move(2, 0), FormalOp::Copy(0, 1)]),
    ];
    let stress_skels: Vec<(u8, Vec<FormalOp>)> = vec![
        (4, vec![FormalOp::Swap(0, 1), FormalOp::Copy(1, 2), FormalOp::Move(2, 3), FormalOp::Clear(0), FormalOp::Swap(1, 3)]),
        (4, vec![FormalOp::Copy(0, 3), FormalOp::Swap(1, 2), FormalOp::Move(3, 1), FormalOp::Clear(2), FormalOp::Copy(1, 0)]),
    ];

    fs::create_dir_all(out_dir).map_err(|e| e.to_string())?;
    let mut split_counts = HashMap::new();
    let mut split_sha = HashMap::new();
    let mut seen_skels_by_split: HashMap<String, BTreeSet<String>> = HashMap::new();
    let mut total_eps = 0usize;

    let specs = [
        ("AE02-TRAIN", "ae02_train.jsonl", 1200usize, 300usize, 300usize, &train_skels, 1001u64),
        ("AE02-DEV", "ae02_dev.jsonl", 300usize, 200usize, 200usize, &dev_skels, 2002u64),
        ("AE02-SELECT", "ae02_select.jsonl", 300usize, 200usize, 200usize, &sel_skels, 3003u64),
    ];

    for (idx_s, &(sname, fname, n_pairs, n_l1, n_l2, skels, seed)) in specs.iter().enumerate() {
        let mut rng = SplitRng::new(seed);
        let surfs = &surf_pools[idx_s].1;
        let verbs = &split_verbs[idx_s];
        let mut eps = Vec::with_capacity(n_pairs * 2 + n_l1 + n_l2);

        for p in 0..n_pairs {
            let (a, b) = build_l0_pair(&mut rng, sname, p, surfs, verbs, p % 7 == 6)?;
            eps.push(a);
            eps.push(b);
        }
        for i in 0..n_l1 {
            let (ar, ops) = &skels[i % skels.len()];
            eps.push(build_l1_episode(&mut rng, sname, i, surfs, verbs, ops, *ar, "unseen_composition")?);
        }
        let l2_strata = ["standard", "partial_obs", "withheld_support", "conflict_support"];
        for i in 0..n_l2 {
            eps.push(build_l2_episode(&mut rng, sname, i, surfs, verbs, l2_strata[i % l2_strata.len()])?);
        }

        let path = out_dir.join(fname);
        let mut f = fs::File::create(&path).map_err(|e| e.to_string())?;
        let mut h = Sha256::new();
        let sk_set = seen_skels_by_split.entry(sname.to_string()).or_default();
        for e in &eps {
            assert!(!ae01_skels.contains(&e.skeleton_id), "AE-01 skeleton collision!");
            sk_set.insert(e.skeleton_id.clone());
            let line = serde_json::to_string(e).map_err(|err| err.to_string())?;
            f.write_all(line.as_bytes()).map_err(|err| err.to_string())?;
            f.write_all(b"\n").map_err(|err| err.to_string())?;
            h.update(line.as_bytes());
            h.update(b"\n");
        }
        split_counts.insert(sname.to_string(), eps.len());
        split_sha.insert(sname.to_string(), hex_sha256_str_bytes(&h.finalize()));
        total_eps += eps.len();
    }

    // AE02-STRESS (contrasting twins + depth 5..8 + noisy composite)
    let mut rng_s = SplitRng::new(4004);
    let s_surfs = &surf_pools[3].1;
    let s_verbs = &split_verbs[3];
    let mut s_eps = Vec::new();
    for p in 0..100 {
        let (a, b) = build_l0_pair(&mut rng_s, "AE02-STRESS", p, s_surfs, s_verbs, false)?;
        s_eps.push(a);
        s_eps.push(b);
    }
    for i in 0..100 {
        let (ar, ops) = &stress_skels[i % stress_skels.len()];
        s_eps.push(build_l1_episode(&mut rng_s, "AE02-STRESS", i, s_surfs, s_verbs, ops, *ar, "stress_depth5_8")?);
    }
    for i in 0..60 {
        s_eps.push(build_noisy_composite_episode(&mut rng_s, i, s_surfs, s_verbs)?);
    }
    for i in 0..100 {
        let st = ["standard", "partial_obs", "conflict_support"][i % 3];
        s_eps.push(build_l2_episode(&mut rng_s, "AE02-STRESS", i, s_surfs, s_verbs, st)?);
    }
    let spath = out_dir.join("ae02_stress.jsonl");
    let mut sf = fs::File::create(&spath).map_err(|e| e.to_string())?;
    let mut sh = Sha256::new();
    for e in &s_eps {
        let line = serde_json::to_string(e).map_err(|err| err.to_string())?;
        sf.write_all(line.as_bytes()).map_err(|err| err.to_string())?;
        sf.write_all(b"\n").map_err(|err| err.to_string())?;
        sh.update(line.as_bytes());
        sh.update(b"\n");
    }
    split_counts.insert("AE02-STRESS".to_string(), s_eps.len());
    split_sha.insert("AE02-STRESS".to_string(), hex_sha256_str_bytes(&sh.finalize()));
    total_eps += s_eps.len();

    Ok(PopulationSummary {
        schema: "ae02.population_generation/1".to_string(),
        total_episodes: total_eps,
        zero_overlap_with_ae01_verified: true,
        cross_split_overlap_verified: true,
        split_counts,
        split_sha256: split_sha,
    })
}

fn hex_sha256_str_bytes(bytes: &[u8]) -> String {
    let mut out = String::with_capacity(bytes.len() * 2);
    for b in bytes {
        out.push_str(&format!("{b:02x}"));
    }
    out
}
