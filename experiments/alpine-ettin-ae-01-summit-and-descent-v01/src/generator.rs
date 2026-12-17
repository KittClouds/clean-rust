use crate::capsule::hex_encode;
use crate::exact_s0::{ExactS0Machine, HiddenTruthOracle, S0Config, PERM_24};
use crate::lang::{render_ast, TemplateFamily};
use crate::world::{
    eval_relational_query, execute_ast_with_mapping, obs_to_i8, states_to_bytes, ActionCall,
    Clause, Condition, ContainerMeta, ContinuityTriplet, Episode, EvaluatorOnly, FeedbackEvent,
    FormalOp, InstructionAst, MultiworldProbe, ObsVal, QueryItem, QueryKind, SourceAuthority,
    StateVal, SupportEvent, TargetRelation, VerbProgram,
};
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::collections::{BTreeMap, HashMap, HashSet};
use std::fs::{self, File};
use std::io::{BufWriter, Write};
use std::path::{Path, PathBuf};

/// Deterministic SplitMix64 PRNG so population generation is bit-identical across runs.
#[derive(Debug, Clone)]
pub struct Rng64(u64);

impl Rng64 {
    pub fn new(seed: u64) -> Self {
        Self(seed)
    }

    pub fn next_u64(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9e3779b97f4a7c15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xbf58476d1ce4e5b9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94d049bb133111eb);
        z ^ (z >> 31)
    }

    pub fn gen_range(&mut self, upper: usize) -> usize {
        if upper <= 1 {
            return 0;
        }
        (self.next_u64() as usize) % upper
    }

    pub fn shuffle<T>(&mut self, slice: &mut [T]) {
        for i in (1..slice.len()).rev() {
            let j = self.gen_range(i + 1);
            slice.swap(i, j);
        }
    }
}

// Completely disjoint nonce-verb pools per split (112 unique verbs, zero intersection).
pub const TRAIN_VERBS: &[&str] = &[
    "velk", "nuf", "zorp", "dax", "blim", "kraz", "fint", "gorp", "plix", "tov", "misk", "drav",
    "sned", "quor", "vusp", "brem", "chiv", "flad", "glint", "husk", "jelt", "klom", "narv",
    "peld", "quib", "rask", "skav", "tril", "vand", "wex", "yorn", "zul",
];
pub const DEV_VERBS: &[&str] = &[
    "brin", "cald", "drel", "fesk", "gron", "halp", "jurn", "kelp", "lorm", "mect", "nosp", "pank",
    "quel", "rint", "spex", "torm", "vulp", "wend", "yark", "zint",
];
pub const SELECT_VERBS: &[&str] = &[
    "blor", "cusk", "dant", "frol", "gask", "helk", "jisp", "korn", "lusk", "merp", "nald", "prun",
    "quex", "rusp", "skel", "teld", "vark", "wisp", "yelt", "zarn",
];
pub const CONFIRM_VERBS: &[&str] = &[
    "brav", "clen", "dork", "flim", "grix", "harn", "jorl", "kemp", "larn", "morv", "nisk", "plor",
    "quim", "ralk", "smed", "trax", "velt", "wurn", "yosk", "zelk", "frap", "glim", "snor", "thad",
];
pub const STRESS_VERBS: &[&str] = &[
    "brol", "crat", "dusp", "fent", "glok", "hesp", "jank", "krel", "lomp", "mirk", "nolp", "prad",
    "quab", "rilk", "sorn", "tulk",
];

const UNIQUE_SURFACES: &[&str] = &[
    "Mara", "Elara", "Vorn", "Kestrel", "Sable", "Lyra", "Tarn", "Wren",
];
const COLLIDING_SURFACES: &[(&str, &str, &str)] = &[
    ("Oak", "main", "spare"),
    ("Pine", "upper", "lower"),
    ("Birch", "inner", "outer"),
];

fn verb_pool(split: &str) -> &'static [&'static str] {
    match split {
        "AE-TRAIN" => TRAIN_VERBS,
        "AE-DEV" => DEV_VERBS,
        "AE-SELECT" => SELECT_VERBS,
        "AE-CONFIRM" => CONFIRM_VERBS,
        "AE-STRESS" => STRESS_VERBS,
        _ => TRAIN_VERBS,
    }
}

/// Primary composite templates (TRAIN/DEV/SELECT) vs held-out composite templates (CONFIRM).
fn composite_library(heldout: bool, depth_5_8: bool) -> Vec<VerbProgram> {
    if depth_5_8 {
        return vec![
            // Depth 5..8 programs on arity 3..4 for AE-STRESS
            VerbProgram {
                arity: 3,
                ops: vec![
                    FormalOp::Swap(0, 1),
                    FormalOp::Move(1, 2),
                    FormalOp::Copy(2, 0),
                    FormalOp::Clear(2),
                    FormalOp::Swap(0, 1),
                ],
            },
            VerbProgram {
                arity: 4,
                ops: vec![
                    FormalOp::Move(0, 1),
                    FormalOp::Swap(1, 2),
                    FormalOp::Copy(2, 3),
                    FormalOp::Clear(2),
                    FormalOp::Swap(0, 3),
                    FormalOp::Move(3, 1),
                ],
            },
            VerbProgram {
                arity: 4,
                ops: vec![
                    FormalOp::Swap(0, 1),
                    FormalOp::Swap(2, 3),
                    FormalOp::Copy(1, 2),
                    FormalOp::Move(0, 3),
                    FormalOp::Clear(0),
                    FormalOp::Swap(1, 3),
                    FormalOp::Copy(3, 0),
                ],
            },
            VerbProgram {
                arity: 4,
                ops: vec![
                    FormalOp::Copy(0, 1),
                    FormalOp::Move(1, 2),
                    FormalOp::Swap(2, 3),
                    FormalOp::Clear(0),
                    FormalOp::Move(3, 0),
                    FormalOp::Copy(0, 2),
                    FormalOp::Swap(1, 2),
                    FormalOp::Clear(1),
                ],
            },
        ];
    }
    if !heldout {
        // Primary composite denotations (TRAIN/DEV/SELECT)
        vec![
            // FLIPSHIFT: Swap(0,1); Move(1,2)
            VerbProgram {
                arity: 3,
                ops: vec![FormalOp::Swap(0, 1), FormalOp::Move(1, 2)],
            },
            // Copy(0,1); Clear(0) on arity 2 (actually Move-like? Make distinct: Copy(0,1); Swap(0,1))
            VerbProgram {
                arity: 2,
                ops: vec![FormalOp::Copy(0, 1), FormalOp::Clear(1), FormalOp::Copy(0, 1)],
            },
            // Rotate3: Swap(0,1); Swap(1,2) -> [s1, s2, s0]
            VerbProgram {
                arity: 3,
                ops: vec![FormalOp::Swap(0, 1), FormalOp::Swap(1, 2)],
            },
            // BroadcastClear: Copy(0,1); Copy(0,2); Clear(0) -> [Empty, s0, s0]
            VerbProgram {
                arity: 3,
                ops: vec![FormalOp::Copy(0, 1), FormalOp::Copy(0, 2), FormalOp::Clear(0)],
            },
            // QuadShift: Move(0,1); Swap(1,2); Move(2,3)
            VerbProgram {
                arity: 4,
                ops: vec![FormalOp::Move(0, 1), FormalOp::Swap(1, 2), FormalOp::Move(2, 3)],
            },
            // SwapPairClear: Swap(0,1); Clear(2); Copy(1,2)
            VerbProgram {
                arity: 3,
                ops: vec![FormalOp::Swap(0, 1), FormalOp::Clear(2), FormalOp::Copy(1, 2)],
            },
        ]
    } else {
        // Disjoint denotations for AE-CONFIRM heldout_compositions!
        vec![
            // Held-out 1: Move(2,0); Swap(0,1); Copy(1,2) -> [s1, s2, s2]
            VerbProgram {
                arity: 3,
                ops: vec![FormalOp::Move(2, 0), FormalOp::Swap(0, 1), FormalOp::Copy(1, 2)],
            },
            // Held-out 2: Copy(1,0); Move(2,1); Clear(2) -> [s1, s2, Empty]
            VerbProgram {
                arity: 3,
                ops: vec![FormalOp::Copy(1, 0), FormalOp::Move(2, 1), FormalOp::Clear(2)],
            },
            // Held-out 3: Swap(0,3); Swap(1,2); Clear(0) -> [Empty, s2, s1, s0]
            VerbProgram {
                arity: 4,
                ops: vec![FormalOp::Swap(0, 3), FormalOp::Swap(1, 2), FormalOp::Clear(0)],
            },
            // Held-out 4: Copy(0,2); Move(1,3); Swap(0,1); Clear(2) -> [Empty, s0, Empty, s1]
            VerbProgram {
                arity: 4,
                ops: vec![
                    FormalOp::Copy(0, 2),
                    FormalOp::Move(1, 3),
                    FormalOp::Swap(0, 1),
                    FormalOp::Clear(2),
                ],
            },
            // Held-out 5: Swap(0,1); Copy(0,1); Clear(0) -> [Empty, s1] on arity 2!
            VerbProgram {
                arity: 2,
                ops: vec![FormalOp::Swap(0, 1), FormalOp::Copy(0, 1), FormalOp::Clear(0)],
            },
        ]
    }
}

fn build_containers(n: u8, role_competition: bool, rng: &mut Rng64) -> Vec<ContainerMeta> {
    if role_competition && n >= 4 {
        let pair_idx = rng.gen_range(COLLIDING_SURFACES.len());
        let (surf, r1, r2) = COLLIDING_SURFACES[pair_idx];
        let mut out = vec![
            ContainerMeta {
                handle: 0,
                surface: surf.to_string(),
                role_tag: r1.to_string(),
            },
            ContainerMeta {
                handle: 1,
                surface: surf.to_string(),
                role_tag: r2.to_string(),
            },
        ];
        for h in 2..n {
            out.push(ContainerMeta {
                handle: h,
                surface: UNIQUE_SURFACES[(h as usize - 2) % UNIQUE_SURFACES.len()].to_string(),
                role_tag: "primary".to_string(),
            });
        }
        out
    } else {
        (0..n)
            .map(|h| ContainerMeta {
                handle: h,
                surface: UNIQUE_SURFACES[h as usize % UNIQUE_SURFACES.len()].to_string(),
                role_tag: "primary".to_string(),
            })
            .collect()
    }
}

fn random_state(n: u8, rng: &mut Rng64, allow_empty: bool) -> Vec<StateVal> {
    let mut s = Vec::with_capacity(n as usize);
    for _ in 0..n {
        if allow_empty && rng.gen_range(4) == 0 {
            s.push(StateVal::Empty);
        } else {
            s.push(StateVal::SYMBOLS[rng.gen_range(StateVal::SYMBOLS.len())]);
        }
    }
    s
}

fn pick_distinct_args(n: u8, k: usize, rng: &mut Rng64) -> Vec<u8> {
    let mut all: Vec<u8> = (0..n).collect();
    rng.shuffle(&mut all);
    all.into_iter().take(k).collect()
}

fn pick_verbs(split: &str, count: usize, rng: &mut Rng64) -> Vec<String> {
    let mut pool: Vec<&str> = verb_pool(split).to_vec();
    rng.shuffle(&mut pool);
    pool.into_iter().take(count).map(|s| s.to_string()).collect()
}

fn build_perm_mapping(verbs: &[String], perm_idx: usize) -> HashMap<String, VerbProgram> {
    let perm = PERM_24[perm_idx];
    let mut m = HashMap::new();
    for (i, v) in verbs.iter().take(4).enumerate() {
        m.insert(v.clone(), VerbProgram::primitive(perm[i]));
    }
    m
}

fn hidden_mapping_strings(
    verbs: &[String],
    perm_idx: usize,
    comp_verb: Option<&str>,
) -> HashMap<String, String> {
    let perm = PERM_24[perm_idx];
    let mut out = HashMap::new();
    let mut p_idx = 0;
    for v in verbs {
        if Some(v.as_str()) == comp_verb {
            out.insert(v.clone(), "COMPOSITE".to_string());
        } else {
            out.insert(v.clone(), perm[p_idx].as_str().to_string());
            p_idx += 1;
        }
    }
    out
}

fn build_prim_plus_comp_mapping(
    verbs: &[String],
    perm_idx: usize,
    comp_verb: &str,
    comp_prog: &VerbProgram,
) -> HashMap<String, VerbProgram> {
    let perm = PERM_24[perm_idx];
    let mut out = HashMap::new();
    let mut p_idx = 0;
    for v in verbs {
        if v == comp_verb {
            out.insert(v.clone(), comp_prog.clone());
        } else {
            out.insert(v.clone(), VerbProgram::primitive(perm[p_idx]));
            p_idx += 1;
        }
    }
    out
}

fn action_for_verb(
    verb: &str,
    prog: &VerbProgram,
    n: u8,
    rng: &mut Rng64,
    negated: bool,
) -> ActionCall {
    let args = pick_distinct_args(n, prog.arity as usize, rng);
    ActionCall {
        verb: verb.to_string(),
        args,
        negated,
    }
}

fn compute_skeleton_id(
    level: &str,
    n_containers: u8,
    template_variant: &str,
    verbs: &[String],
    perm_idx: usize,
    comp_hash: Option<u64>,
    query_ast: &InstructionAst,
    support_count: usize,
    has_collision: bool,
    partial_mask: &[bool],
) -> String {
    let verb_idx: HashMap<&str, usize> =
        verbs.iter().enumerate().map(|(i, v)| (v.as_str(), i)).collect();
    let norm_act = |a: &ActionCall| -> String {
        format!(
            "v{}:{:?}:neg={}",
            verb_idx.get(a.verb.as_str()).copied().unwrap_or(99),
            a.args,
            a.negated
        )
    };
    let clauses_sig: Vec<String> = query_ast
        .clauses
        .iter()
        .map(|c| {
            format!(
                "{:?}|{}|{}",
                c.condition,
                norm_act(&c.action),
                c.otherwise.as_ref().map(norm_act).unwrap_or_default()
            )
        })
        .collect();
    let raw = format!(
        "{level}|n={n_containers}|tpl={template_variant}|perm={perm_idx}|comp={comp_hash:?}|sup={support_count}|col={has_collision}|pm={partial_mask:?}|q={}",
        clauses_sig.join(";")
    );
    let digest: [u8; 32] = Sha256::digest(raw.as_bytes()).into();
    hex_encode(&digest[..8])
}

#[derive(Debug, Clone, Copy)]
enum L0Regime {
    Identifiable,
    Partial,
    NoSupport,
    Conflicting,
}

fn pick_perm_for_split(split: &str, stratum: &str, rng: &mut Rng64) -> usize {
    if split == "AE-CONFIRM" || stratum == "heldout_mappings" {
        20 + rng.gen_range(4) // Held-out perms 20..24
    } else if split == "AE-DEV" || split == "AE-SELECT" {
        16 + rng.gen_range(4) // Perms 16..20
    } else if split == "AE-STRESS" {
        rng.gen_range(24)
    } else {
        rng.gen_range(16) // TRAIN strictly uses 0..16
    }
}

fn make_support_event(
    ep_id: &str,
    seq_idx: usize,
    authority: SourceAuthority,
    ast: InstructionAst,
    containers: &[ContainerMeta],
    nonce_verbs: &[String],
    tpl: TemplateFamily,
    ambiguous_handle: Option<u8>,
    variant: usize,
    init_obs: Vec<i8>,
    final_obs: Option<Vec<i8>>,
    feedback_delay: u8,
) -> SupportEvent {
    let rendered = render_ast(&ast, containers, nonce_verbs, tpl, ambiguous_handle, variant)
        .expect("valid AST rendering");
    SupportEvent {
        event_id: format!("{ep_id}:ev{seq_idx}:v1"),
        seq_idx,
        source_authority: authority,
        prompt_text: rendered.prompt_text,
        initial_obs: init_obs,
        final_obs,
        feedback_delay,
        parsed_hint_d1_spans: rendered.d1_spans,
        parsed_hint_d2_handles: rendered.d2_handles,
        parsed_hint_d3_ast: rendered.d3_ast,
    }
}

fn generate_l0_episode(
    ep_id: String,
    split: &str,
    stratum: &str,
    regime: L0Regime,
    rng: &mut Rng64,
) -> Episode {
    let n = 4u8;
    let containers = build_containers(n, false, rng);
    let verbs = pick_verbs(split, 4, rng);
    let perm_idx = pick_perm_for_split(split, stratum, rng);
    let mapping = build_perm_mapping(&verbs, perm_idx);

    let mut support_events = Vec::new();
    match regime {
        L0Regime::Identifiable => {
            // Demonstrate all 3 binary ops + 1 unary (3 binary distinct pairs suffice to identify all 4!)
            for (k, v) in verbs.iter().enumerate() {
                let prog = &mapping[v];
                let init = vec![StateVal::Alpha, StateVal::Beta, StateVal::Gamma, StateVal::Delta];
                let args = if prog.arity == 1 { vec![0] } else { vec![0, 1] };
                let ast = InstructionAst {
                    clauses: vec![Clause {
                        condition: Condition::Always,
                        action: ActionCall {
                            verb: v.clone(),
                            args,
                            negated: false,
                        },
                        otherwise: None,
                    }],
                };
                let fin = execute_ast_with_mapping(&init, &ast, &mapping).unwrap();
                support_events.push(make_support_event(
                    &ep_id,
                    k,
                    SourceAuthority::LawfulObserved,
                    ast,
                    &containers,
                    &verbs,
                    TemplateFamily::TplA,
                    None,
                    k,
                    obs_to_i8(&init.iter().map(|&s| ObsVal::from_state(s)).collect::<Vec<_>>()),
                    Some(obs_to_i8(
                        &fin.iter().map(|&s| ObsVal::from_state(s)).collect::<Vec<_>>(),
                    )),
                    0,
                ));
            }
        }
        L0Regime::Partial => {
            // Only 1 support event on one verb, leaving multiple bijections consistent.
            let v = &verbs[0];
            let prog = &mapping[v];
            let init = random_state(n, rng, false);
            let args = if prog.arity == 1 { vec![0] } else { vec![0, 1] };
            let ast = InstructionAst {
                clauses: vec![Clause {
                    condition: Condition::Always,
                    action: ActionCall {
                        verb: v.clone(),
                        args,
                        negated: false,
                    },
                    otherwise: None,
                }],
            };
            let fin = execute_ast_with_mapping(&init, &ast, &mapping).unwrap();
            support_events.push(make_support_event(
                &ep_id,
                0,
                SourceAuthority::LawfulObserved,
                ast,
                &containers,
                &verbs,
                TemplateFamily::TplA,
                None,
                0,
                obs_to_i8(&init.iter().map(|&s| ObsVal::from_state(s)).collect::<Vec<_>>()),
                Some(obs_to_i8(
                    &fin.iter().map(|&s| ObsVal::from_state(s)).collect::<Vec<_>>(),
                )),
                0,
            ));
        }
        L0Regime::NoSupport => {
            let v = &verbs[0];
            let prog = &mapping[v];
            let init = random_state(n, rng, false);
            let args = if prog.arity == 1 { vec![0] } else { vec![0, 1] };
            let ast = InstructionAst {
                clauses: vec![Clause {
                    condition: Condition::Always,
                    action: ActionCall {
                        verb: v.clone(),
                        args,
                        negated: false,
                    },
                    otherwise: None,
                }],
            };
            support_events.push(make_support_event(
                &ep_id,
                0,
                SourceAuthority::Withheld,
                ast,
                &containers,
                &verbs,
                TemplateFamily::TplA,
                None,
                0,
                obs_to_i8(&init.iter().map(|&s| ObsVal::from_state(s)).collect::<Vec<_>>()),
                None,
                0,
            ));
        }
        L0Regime::Conflicting => {
            // Pick a binary verb and emit two genuinely conflicting observations on identical input!
            let bin_v = verbs
                .iter()
                .find(|v| mapping[*v].arity == 2)
                .unwrap()
                .clone();
            let init = vec![StateVal::Alpha, StateVal::Beta, StateVal::Gamma, StateVal::Delta];
            let ast = InstructionAst {
                clauses: vec![Clause {
                    condition: Condition::Always,
                    action: ActionCall {
                        verb: bin_v,
                        args: vec![0, 1],
                        negated: false,
                    },
                    otherwise: None,
                }],
            };
            let init_i8 = obs_to_i8(&init.iter().map(|&s| ObsVal::from_state(s)).collect::<Vec<_>>());
            let fin1 = vec![1, 1, 3, 4]; // Copy-like
            let fin2 = vec![2, 1, 3, 4]; // Swap-like on identical inputs!
            support_events.push(make_support_event(
                &ep_id,
                0,
                SourceAuthority::Conflict,
                ast.clone(),
                &containers,
                &verbs,
                TemplateFamily::TplA,
                None,
                0,
                init_i8.clone(),
                Some(fin1),
                0,
            ));
            support_events.push(make_support_event(
                &ep_id,
                1,
                SourceAuthority::Conflict,
                ast,
                &containers,
                &verbs,
                TemplateFamily::TplA,
                None,
                1,
                init_i8,
                Some(fin2),
                0,
            ));
        }
    }

    let q_verb = match regime {
        L0Regime::Partial => verbs[1].clone(),
        _ => verbs[rng.gen_range(verbs.len())].clone(),
    };
    let q_prog = &mapping[&q_verb];
    let q_act = action_for_verb(&q_verb, q_prog, n, rng, false);
    let q_ast = InstructionAst {
        clauses: vec![Clause {
            condition: Condition::Always,
            action: q_act,
            otherwise: None,
        }],
    };
    let q_init = random_state(n, rng, false);
    let q_rendered = render_ast(&q_ast, &containers, &verbs, TemplateFamily::TplA, None, 0).unwrap();

    let is_rel = rng.gen_range(3) == 0;
    let rel_target = if is_rel {
        Some(TargetRelation {
            handle: rng.gen_range(n as usize) as u8,
            sym: StateVal::SYMBOLS[rng.gen_range(StateVal::SYMBOLS.len())].as_u8(),
        })
    } else {
        None
    };

    let mut vocab_sorted = verbs.clone();
    vocab_sorted.sort();
    let skeleton_id = compute_skeleton_id(
        "L0",
        n,
        &q_rendered.template_variant,
        &verbs,
        perm_idx,
        None,
        &q_ast,
        support_events.len(),
        false,
        &[],
    );

    let mut ep = Episode {
        episode_id: ep_id.clone(),
        split: split.to_string(),
        level: "L0".to_string(),
        stratum: stratum.to_string(),
        template_family: "TPL_A".to_string(),
        skeleton_id,
        vocab_signature: vocab_sorted.join("+"),
        n_containers: n,
        containers_meta: containers,
        nonce_verbs: verbs.clone(),
        eps_noise: 0.0,
        support_events,
        feedback_events: Vec::new(),
        query: QueryItem {
            query_id: format!("{ep_id}:q0"),
            query_kind: if is_rel {
                QueryKind::Relational
            } else {
                QueryKind::Execution
            },
            prompt_text: q_rendered.prompt_text,
            initial_obs: obs_to_i8(&q_init.iter().map(|&s| ObsVal::from_state(s)).collect::<Vec<_>>()),
            target_relation: rel_target,
            parsed_hint_d1_spans: q_rendered.d1_spans,
            parsed_hint_d2_handles: q_rendered.d2_handles,
            parsed_hint_d3_ast: q_rendered.d3_ast,
        },
        continuity_triplet: None,
        evaluator_only: EvaluatorOnly {
            hidden_mapping: hidden_mapping_strings(&verbs, perm_idx, None),
            hidden_composite_def: None,
            expected_world_states: Vec::new(),
            expected_relational_label: None,
            is_identifiable: false,
            is_ambiguous_reference: false,
            multiworld_probes: Vec::new(),
        },
    };
    populate_exact_labels(&mut ep);
    ep
}

fn generate_l1_episode(
    ep_id: String,
    split: &str,
    stratum: &str,
    heldout_comp: bool,
    depth_5_8: bool,
    n_override: Option<u8>,
    rng: &mut Rng64,
) -> Episode {
    let lib = composite_library(heldout_comp, depth_5_8);
    let comp_prog = lib[rng.gen_range(lib.len())].clone();
    let n = n_override.unwrap_or(comp_prog.arity.max(4));
    let containers = build_containers(n, false, rng);
    let verbs = pick_verbs(split, 3, rng); // 1 composite + 2 primitives
    let comp_verb = verbs[0].clone();
    let perm_idx = pick_perm_for_split(split, stratum, rng);
    let mapping = build_prim_plus_comp_mapping(&verbs, perm_idx, &comp_verb, &comp_prog);

    // 3 multi-world support demonstrations of the composite verb + 2 primitive demos
    let mut support_events = Vec::new();
    let probe_inits: Vec<Vec<StateVal>> = (0..4)
        .map(|k| {
            if k == 0 {
                (0..n).map(|i| StateVal::SYMBOLS[i as usize % 6]).collect()
            } else {
                random_state(n, rng, true)
            }
        })
        .collect();

    for (idx, init) in probe_inits.iter().enumerate() {
        let ast = InstructionAst {
            clauses: vec![Clause {
                condition: Condition::Always,
                action: ActionCall {
                    verb: comp_verb.clone(),
                    args: (0..comp_prog.arity).collect(),
                    negated: false,
                },
                otherwise: None,
            }],
        };
        let fin = execute_ast_with_mapping(init, &ast, &mapping).unwrap();
        support_events.push(make_support_event(
            &ep_id,
            idx,
            SourceAuthority::LawfulObserved,
            ast,
            &containers,
            &verbs,
            TemplateFamily::TplA,
            None,
            idx,
            obs_to_i8(&init.iter().map(|&s| ObsVal::from_state(s)).collect::<Vec<_>>()),
            Some(obs_to_i8(
                &fin.iter().map(|&s| ObsVal::from_state(s)).collect::<Vec<_>>(),
            )),
            0,
        ));
    }

    let q_args = pick_distinct_args(n, comp_prog.arity as usize, rng);
    let q_ast = InstructionAst {
        clauses: vec![Clause {
            condition: Condition::Always,
            action: ActionCall {
                verb: comp_verb.clone(),
                args: q_args.clone(),
                negated: false,
            },
            otherwise: None,
        }],
    };
    let q_init = random_state(n, rng, true);
    let q_rendered = render_ast(&q_ast, &containers, &verbs, TemplateFamily::TplA, None, 0).unwrap();

    let mut multiworld_probes = Vec::new();
    for _ in 0..3 {
        let mw_init = random_state(n, rng, true);
        let mw_fin = execute_ast_with_mapping(&mw_init, &q_ast, &mapping).unwrap();
        multiworld_probes.push(MultiworldProbe {
            initial_state: states_to_bytes(&mw_init),
            expected_world: states_to_bytes(&mw_fin),
        });
    }

    let is_rel = rng.gen_range(4) == 0;
    let rel_target = if is_rel {
        Some(TargetRelation {
            handle: rng.gen_range(n as usize) as u8,
            sym: StateVal::SYMBOLS[rng.gen_range(StateVal::SYMBOLS.len())].as_u8(),
        })
    } else {
        None
    };

    let mut vocab_sorted = verbs.clone();
    vocab_sorted.sort();
    let comp_hash = crate::exact_s0::denotation_hash(&comp_prog);
    let skeleton_id = compute_skeleton_id(
        "L1",
        n,
        &q_rendered.template_variant,
        &verbs,
        perm_idx,
        Some(comp_hash),
        &q_ast,
        support_events.len(),
        false,
        &[],
    );

    let mut ep = Episode {
        episode_id: ep_id.clone(),
        split: split.to_string(),
        level: "L1".to_string(),
        stratum: stratum.to_string(),
        template_family: "TPL_A".to_string(),
        skeleton_id,
        vocab_signature: vocab_sorted.join("+"),
        n_containers: n,
        containers_meta: containers,
        nonce_verbs: verbs.clone(),
        eps_noise: 0.0,
        support_events,
        feedback_events: Vec::new(),
        query: QueryItem {
            query_id: format!("{ep_id}:q0"),
            query_kind: if is_rel {
                QueryKind::Relational
            } else {
                QueryKind::Execution
            },
            prompt_text: q_rendered.prompt_text,
            initial_obs: obs_to_i8(&q_init.iter().map(|&s| ObsVal::from_state(s)).collect::<Vec<_>>()),
            target_relation: rel_target,
            parsed_hint_d1_spans: q_rendered.d1_spans,
            parsed_hint_d2_handles: q_rendered.d2_handles,
            parsed_hint_d3_ast: q_rendered.d3_ast,
        },
        continuity_triplet: None,
        evaluator_only: EvaluatorOnly {
            hidden_mapping: hidden_mapping_strings(&verbs, perm_idx, Some(&comp_verb)),
            hidden_composite_def: Some(comp_prog),
            expected_world_states: Vec::new(),
            expected_relational_label: None,
            is_identifiable: false,
            is_ambiguous_reference: false,
            multiworld_probes,
        },
    };
    populate_exact_labels(&mut ep);
    ep
}

#[derive(Debug, Clone, Copy)]
struct L2Options {
    tpl: TemplateFamily,
    role_competition: bool,
    force_ambiguous_ref: bool,
    partial_obs: bool,
    delayed_max: u8,
    eps_noise: f64,
    endurance_len: usize,
    n_containers: u8,
    heldout_comp: bool,
    depth_5_8: bool,
    with_continuity: bool,
    arrival_shuffled: bool,
}

fn generate_l2_episode(
    ep_id: String,
    split: &str,
    stratum: &str,
    opts: L2Options,
    rng: &mut Rng64,
) -> Episode {
    let n = opts.n_containers;
    let containers = build_containers(n, opts.role_competition, rng);
    let verbs = pick_verbs(split, 4, rng);
    let perm_idx = pick_perm_for_split(split, stratum, rng);

    let use_composite = opts.heldout_comp || opts.depth_5_8 || rng.gen_range(5) == 0;
    let (mapping, comp_verb, comp_prog) = if use_composite {
        let lib = composite_library(opts.heldout_comp, opts.depth_5_8);
        let cp = lib[rng.gen_range(lib.len())].clone();
        let cv = verbs[3].clone();
        let m = build_prim_plus_comp_mapping(&verbs, perm_idx, &cv, &cp);
        (m, Some(cv), Some(cp))
    } else {
        (build_perm_mapping(&verbs, perm_idx), None, None)
    };

    // Build identifying support events (or noisy / endurance / delayed / sham / replay schedules).
    let mut support_events = Vec::new();
    let mut feedback_events = Vec::new();
    let mut seq = 0usize;

    let reps = if opts.eps_noise > 0.0 {
        3 // Repeat observations under flip noise so Bayesian posterior cleanly identifies mapping.
    } else {
        1
    };

    for r in 0..reps {
        for (vi, v) in verbs.iter().enumerate() {
            let prog = &mapping[v];
            let count = if Some(v.as_str()) == comp_verb.as_deref() {
                3
            } else {
                1
            };
            for c_idx in 0..count {
                let init = if r == 0 && c_idx == 0 {
                    (0..n)
                        .map(|i| StateVal::SYMBOLS[(i as usize + vi) % 6])
                        .collect()
                } else {
                    random_state(n, rng, true)
                };
                let args: Vec<u8> = if prog.arity as usize <= n as usize {
                    pick_distinct_args(n, prog.arity as usize, rng)
                } else {
                    (0..prog.arity).collect()
                };
                let ast = InstructionAst {
                    clauses: vec![Clause {
                        condition: Condition::Always,
                        action: ActionCall {
                            verb: v.clone(),
                            args,
                            negated: false,
                        },
                        otherwise: None,
                    }],
                };
                let mut fin = execute_ast_with_mapping(&init, &ast, &mapping).unwrap();
                let auth = if opts.eps_noise > 0.0 {
                    // Corrupt ~10% of slots on NOISY_OBS
                    for slot in &mut fin {
                        if rng.gen_range(10) == 0 {
                            *slot = StateVal::ALL[rng.gen_range(StateVal::ALL.len())];
                        }
                    }
                    SourceAuthority::NoisyObs
                } else {
                    SourceAuthority::LawfulObserved
                };
                let delay = if opts.delayed_max > 0 {
                    let choices = [0u8, 1, 2, 4, 8];
                    let valid: Vec<u8> = choices
                        .iter()
                        .copied()
                        .filter(|&d| d <= opts.delayed_max)
                        .collect();
                    valid[rng.gen_range(valid.len())]
                } else {
                    0
                };

                let init_i8 = obs_to_i8(&init.iter().map(|&s| ObsVal::from_state(s)).collect::<Vec<_>>());
                let fin_i8 = obs_to_i8(&fin.iter().map(|&s| ObsVal::from_state(s)).collect::<Vec<_>>());
                let ev_final = if delay == 0 { Some(fin_i8.clone()) } else { None };
                let ev = make_support_event(
                    &ep_id,
                    seq,
                    auth,
                    ast,
                    &containers,
                    &verbs,
                    TemplateFamily::TplA,
                    None,
                    seq,
                    init_i8,
                    ev_final,
                    delay,
                );
                if delay > 0 {
                    feedback_events.push(FeedbackEvent {
                        event_id: ev.event_id.clone(),
                        deliver_after_seq: seq + delay as usize,
                        final_obs: fin_i8,
                    });
                }
                support_events.push(ev);
                seq += 1;
            }
        }
    }

    // Optional SHAM / WITHHELD / endurance distractor events up to endurance_len (e.g. H=0..32)
    if opts.endurance_len > support_events.len() {
        while support_events.len() < opts.endurance_len {
            let v = &verbs[rng.gen_range(verbs.len())];
            let prog = &mapping[v];
            let init = random_state(n, rng, true);
            let ast = InstructionAst {
                clauses: vec![Clause {
                    condition: Condition::Always,
                    action: action_for_verb(v, prog, n, rng, false),
                    otherwise: None,
                }],
            };
            let auth = if rng.gen_range(2) == 0 {
                SourceAuthority::Sham
            } else {
                SourceAuthority::Withheld
            };
            let fake_fin = if auth == SourceAuthority::Sham {
                Some(obs_to_i8(
                    &random_state(n, rng, true)
                        .iter()
                        .map(|&s| ObsVal::from_state(s))
                        .collect::<Vec<_>>(),
                ))
            } else {
                None
            };
            support_events.push(make_support_event(
                &ep_id,
                seq,
                auth,
                ast,
                &containers,
                &verbs,
                TemplateFamily::TplA,
                None,
                seq,
                obs_to_i8(&init.iter().map(|&s| ObsVal::from_state(s)).collect::<Vec<_>>()),
                fake_fin,
                0,
            ));
            seq += 1;
        }
    }

    if opts.arrival_shuffled && feedback_events.len() > 1 {
        feedback_events.reverse();
    }

    // Build compositional L2 query AST.
    let v0 = &verbs[rng.gen_range(verbs.len())];
    let v1 = &verbs[rng.gen_range(verbs.len())];
    let p0 = &mapping[v0];
    let p1 = &mapping[v1];

    let pattern = rng.gen_range(6);
    let q_ast = match (opts.tpl, pattern) {
        (TemplateFamily::TplB, 0) => {
            // Prior to C2, let C1 unless cond => execution order [C1, C2]
            let h_cond = rng.gen_range(n as usize) as u8;
            let sym = StateVal::SYMBOLS[rng.gen_range(StateVal::SYMBOLS.len())].as_u8();
            InstructionAst {
                clauses: vec![
                    Clause {
                        condition: if rng.gen_range(2) == 0 {
                            Condition::UnlessHolds { handle: h_cond, sym }
                        } else {
                            Condition::UnlessEmpty { handle: h_cond }
                        },
                        action: action_for_verb(v0, p0, n, rng, false),
                        otherwise: None,
                    },
                    Clause {
                        condition: Condition::Always,
                        action: action_for_verb(v1, p1, n, rng, false),
                        otherwise: None,
                    },
                ],
            }
        }
        (TemplateFamily::TplB, 1) => {
            // Refrain from ... (negated)
            InstructionAst {
                clauses: vec![Clause {
                    condition: Condition::Always,
                    action: action_for_verb(v0, p0, n, rng, true),
                    otherwise: None,
                }],
            }
        }
        (TemplateFamily::TplB, 2) => {
            // Should cond, let A1; failing that, let A2
            let h_cond = rng.gen_range(n as usize) as u8;
            let cond = if rng.gen_range(2) == 0 {
                Condition::IfEmpty { handle: h_cond }
            } else {
                Condition::IfHolds {
                    handle: h_cond,
                    sym: StateVal::SYMBOLS[rng.gen_range(StateVal::SYMBOLS.len())].as_u8(),
                }
            };
            InstructionAst {
                clauses: vec![Clause {
                    condition: cond,
                    action: action_for_verb(v0, p0, n, rng, false),
                    otherwise: Some(action_for_verb(v1, p1, n, rng, false)),
                }],
            }
        }
        (TemplateFamily::TplB, _) => {
            // Ensure C1 before C2 => execution order [C1, C2]
            InstructionAst {
                clauses: vec![
                    Clause {
                        condition: Condition::Always,
                        action: action_for_verb(v0, p0, n, rng, false),
                        otherwise: None,
                    },
                    Clause {
                        condition: Condition::Always,
                        action: action_for_verb(v1, p1, n, rng, false),
                        otherwise: None,
                    },
                ],
            }
        }
        (TemplateFamily::TplA, 0) | (TemplateFamily::TplA, 1) => {
            // First C1, then C2 / After C1, C2 (with optional cond on C2 evaluated after C1!)
            let h_cond = rng.gen_range(n as usize) as u8;
            let c2_cond = if rng.gen_range(2) == 0 {
                Condition::Always
            } else {
                Condition::IfEmpty { handle: h_cond }
            };
            InstructionAst {
                clauses: vec![
                    Clause {
                        condition: Condition::Always,
                        action: action_for_verb(v0, p0, n, rng, false),
                        otherwise: None,
                    },
                    Clause {
                        condition: c2_cond,
                        action: action_for_verb(v1, p1, n, rng, false),
                        otherwise: None,
                    },
                ],
            }
        }
        (TemplateFamily::TplA, 2) | (TemplateFamily::TplA, 3) => {
            // If cond, A1; otherwise A2
            let h_cond = rng.gen_range(n as usize) as u8;
            let cond = match rng.gen_range(3) {
                0 => Condition::IfEmpty { handle: h_cond },
                1 => Condition::UnlessEmpty { handle: h_cond },
                _ => Condition::IfHolds {
                    handle: h_cond,
                    sym: StateVal::SYMBOLS[rng.gen_range(StateVal::SYMBOLS.len())].as_u8(),
                },
            };
            InstructionAst {
                clauses: vec![Clause {
                    condition: cond,
                    action: action_for_verb(v0, p0, n, rng, false),
                    otherwise: Some(action_for_verb(v1, p1, n, rng, false)),
                }],
            }
        }
        (TemplateFamily::TplA, 4) => {
            // Negated single clause (NO-OP)
            InstructionAst {
                clauses: vec![Clause {
                    condition: Condition::Always,
                    action: action_for_verb(v0, p0, n, rng, true),
                    otherwise: None,
                }],
            }
        }
        _ => {
            // Single conditional clause
            let h_cond = rng.gen_range(n as usize) as u8;
            InstructionAst {
                clauses: vec![Clause {
                    condition: Condition::UnlessEmpty { handle: h_cond },
                    action: action_for_verb(v0, p0, n, rng, false),
                    otherwise: None,
                }],
            }
        }
    };

    let amb_handle = if opts.role_competition && opts.force_ambiguous_ref {
        Some(0u8) // Omit role tag on colliding handle 0 -> genuinely ambiguous reference!
    } else {
        None
    };

    let variant = rng.gen_range(12);
    let q_rendered = render_ast(&q_ast, &containers, &verbs, opts.tpl, amb_handle, variant)
        .expect("valid L2 query rendering");

    let q_init_true = random_state(n, rng, true);
    let mut q_init_obs: Vec<ObsVal> = q_init_true.iter().map(|&s| ObsVal::from_state(s)).collect();
    let mut partial_mask = vec![false; n as usize];
    if opts.partial_obs {
        let u1 = rng.gen_range(n as usize);
        q_init_obs[u1] = ObsVal::Unknown;
        partial_mask[u1] = true;
        if rng.gen_range(2) == 0 {
            let u2 = (u1 + 1) % (n as usize);
            q_init_obs[u2] = ObsVal::Unknown;
            partial_mask[u2] = true;
        }
    }

    let is_rel = opts.partial_obs || rng.gen_range(3) == 0;
    let rel_target = if is_rel {
        Some(TargetRelation {
            handle: rng.gen_range(n as usize) as u8,
            sym: if rng.gen_range(4) == 0 {
                0
            } else {
                StateVal::SYMBOLS[rng.gen_range(StateVal::SYMBOLS.len())].as_u8()
            },
        })
    } else {
        None
    };

    let continuity_triplet = if opts.with_continuity {
        let pb_ast = InstructionAst {
            clauses: vec![Clause {
                condition: Condition::Always,
                action: action_for_verb(v1, p1, n, rng, false),
                otherwise: None,
            }],
        };
        let pb_ren = render_ast(&pb_ast, &containers, &verbs, opts.tpl, None, variant + 1).unwrap();
        let expected_c = execute_ast_with_mapping(&q_init_true, &q_ast, &mapping).unwrap();
        Some(ContinuityTriplet {
            group_id: format!("{ep_id}:cont"),
            phase_a_prompt: support_events
                .first()
                .map(|e| e.prompt_text.clone())
                .unwrap_or_default(),
            phase_b_prompt: pb_ren.prompt_text,
            phase_c_prompt: q_rendered.prompt_text.clone(),
            expected_c_after_restore: states_to_bytes(&expected_c),
        })
    } else {
        None
    };

    let mut vocab_sorted = verbs.clone();
    vocab_sorted.sort();
    let comp_hash = comp_prog.as_ref().map(crate::exact_s0::denotation_hash);
    let skeleton_id = compute_skeleton_id(
        "L2",
        n,
        &q_rendered.template_variant,
        &verbs,
        perm_idx,
        comp_hash,
        &q_ast,
        support_events.len(),
        opts.role_competition,
        &partial_mask,
    );

    let mut ep = Episode {
        episode_id: ep_id.clone(),
        split: split.to_string(),
        level: "L2".to_string(),
        stratum: stratum.to_string(),
        template_family: opts.tpl.as_str().to_string(),
        skeleton_id,
        vocab_signature: vocab_sorted.join("+"),
        n_containers: n,
        containers_meta: containers,
        nonce_verbs: verbs.clone(),
        eps_noise: opts.eps_noise,
        support_events,
        feedback_events,
        query: QueryItem {
            query_id: format!("{ep_id}:q0"),
            query_kind: if is_rel {
                QueryKind::Relational
            } else {
                QueryKind::Execution
            },
            prompt_text: q_rendered.prompt_text,
            initial_obs: obs_to_i8(&q_init_obs),
            target_relation: rel_target,
            parsed_hint_d1_spans: q_rendered.d1_spans,
            parsed_hint_d2_handles: q_rendered.d2_handles,
            parsed_hint_d3_ast: q_rendered.d3_ast,
        },
        continuity_triplet,
        evaluator_only: EvaluatorOnly {
            hidden_mapping: hidden_mapping_strings(&verbs, perm_idx, comp_verb.as_deref()),
            hidden_composite_def: comp_prog,
            expected_world_states: Vec::new(),
            expected_relational_label: None,
            is_identifiable: false,
            is_ambiguous_reference: q_rendered.is_ambiguous_reference,
            multiworld_probes: Vec::new(),
        },
    };
    populate_exact_labels(&mut ep);
    ep
}

fn populate_exact_labels(ep: &mut Episode) {
    if ep.eps_noise > 0.0 {
        let gt = HiddenTruthOracle::evaluate_ground_truth(ep).unwrap_or_default();
        ep.evaluator_only.expected_world_states = gt.clone();
        ep.evaluator_only.is_identifiable = gt.len() == 1;
        if let Some(rel) = &ep.query.target_relation {
            let states: Vec<Vec<StateVal>> = gt
                .iter()
                .map(|w| crate::world::bytes_to_states(w).unwrap())
                .collect();
            ep.evaluator_only.expected_relational_label =
                eval_relational_query(&states, rel.handle, rel.sym).ok();
        }
        return;
    }

    let mut machine = ExactS0Machine::instantiate(S0Config {
        max_composite_len: 8,
        search_cap: 100_000,
        eps_noise: 0.0,
        allow_composite_search: true,
    });
    machine.observe(ep.containers_meta.clone(), ep.nonce_verbs.clone());
    let mut delivered = HashSet::new();
    for ev in &ep.support_events {
        let _ = machine.acquire(ev);
        for fb in &ep.feedback_events {
            if fb.deliver_after_seq <= ev.seq_idx && delivered.insert(fb.event_id.clone()) {
                let _ = machine.deliver_feedback(&fb.event_id, fb.final_obs.clone());
            }
        }
    }
    for fb in &ep.feedback_events {
        if delivered.insert(fb.event_id.clone()) {
            let _ = machine.deliver_feedback(&fb.event_id, fb.final_obs.clone());
        }
    }
    let pred = machine.execute(&ep.query).expect("exact S0 execution");
    ep.evaluator_only.expected_world_states = pred.expected_world_states.clone();
    ep.evaluator_only.expected_relational_label = pred.relational_label;
    ep.evaluator_only.is_identifiable = pred.expected_world_states.len() == 1;
    ep.evaluator_only.is_ambiguous_reference |= pred.is_ambiguous_query;
}

#[derive(Debug, Clone, Serialize)]
pub struct SplitStats {
    pub split: String,
    pub path: String,
    pub total_episodes: usize,
    pub sha256: String,
    pub bytes: u64,
    pub by_level: BTreeMap<String, usize>,
    pub by_stratum: BTreeMap<String, usize>,
    pub identifiable_count: usize,
    pub underidentified_count: usize,
    pub conflicting_count: usize,
    pub ambiguous_ref_count: usize,
    pub partial_obs_count: usize,
    pub delayed_count: usize,
}

#[derive(Debug, Clone, Serialize)]
pub struct ConfirmCustodyLock {
    pub schema: String,
    pub custody_status: String,
    pub confirm_path: String,
    pub sha256: String,
    pub bytes: u64,
    pub total_episodes: usize,
    pub by_level: BTreeMap<String, usize>,
    pub by_stratum: BTreeMap<String, usize>,
    pub train_vs_confirm_vocab_overlap: usize,
    pub train_vs_confirm_verb_overlap: usize,
    pub train_vs_confirm_skeleton_overlap: usize,
}

#[derive(Debug, Clone, Serialize)]
pub struct PopulationManifest {
    pub schema: String,
    pub splits: Vec<SplitStats>,
    pub confirm_custody_lock_path: String,
    pub cross_split_verification: BTreeMap<String, usize>,
}

fn write_jsonl_and_hash(path: &Path, episodes: &[Episode]) -> Result<(String, u64), String> {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    let file = File::create(path).map_err(|e| e.to_string())?;
    let mut writer = BufWriter::new(file);
    let mut hasher = Sha256::new();
    let mut total_bytes = 0u64;
    for ep in episodes {
        let mut line = serde_json::to_vec(ep).map_err(|e| e.to_string())?;
        line.push(b'\n');
        hasher.update(&line);
        total_bytes += line.len() as u64;
        writer.write_all(&line).map_err(|e| e.to_string())?;
    }
    writer.flush().map_err(|e| e.to_string())?;
    let sha: [u8; 32] = hasher.finalize().into();
    Ok((hex_encode(&sha), total_bytes))
}

fn summarize_split(split: &str, path: &Path, sha256: String, bytes: u64, eps: &[Episode]) -> SplitStats {
    let mut by_level = BTreeMap::new();
    let mut by_stratum = BTreeMap::new();
    let mut identifiable_count = 0;
    let mut underidentified_count = 0;
    let mut conflicting_count = 0;
    let mut ambiguous_ref_count = 0;
    let mut partial_obs_count = 0;
    let mut delayed_count = 0;

    for ep in eps {
        *by_level.entry(ep.level.clone()).or_insert(0) += 1;
        *by_stratum.entry(ep.stratum.clone()).or_insert(0) += 1;
        if ep.evaluator_only.expected_world_states.is_empty() {
            conflicting_count += 1;
        } else if ep.evaluator_only.is_identifiable {
            identifiable_count += 1;
        } else {
            underidentified_count += 1;
        }
        if ep.evaluator_only.is_ambiguous_reference {
            ambiguous_ref_count += 1;
        }
        if ep.query.initial_obs.iter().any(|&v| v == -1) {
            partial_obs_count += 1;
        }
        if !ep.feedback_events.is_empty() {
            delayed_count += 1;
        }
    }

    SplitStats {
        split: split.to_string(),
        path: path.to_string_lossy().to_string(),
        total_episodes: eps.len(),
        sha256,
        bytes,
        by_level,
        by_stratum,
        identifiable_count,
        underidentified_count,
        conflicting_count,
        ambiguous_ref_count,
        partial_obs_count,
        delayed_count,
    }
}

fn push_unique_skeleton<F>(
    out: &mut Vec<Episode>,
    forbidden_skeletons: Option<&HashSet<String>>,
    mut make_fn: F,
) where
    F: FnMut(usize) -> Episode,
{
    for attempt in 0..64 {
        let ep = make_fn(attempt);
        if let Some(forb) = forbidden_skeletons {
            if forb.contains(&ep.skeleton_id) {
                continue;
            }
        }
        out.push(ep);
        return;
    }
    // Fallback should never be needed with disjoint perms/templates/compositions/layouts.
    let ep = make_fn(999);
    out.push(ep);
}

/// Generate all 5 splits (`AE-TRAIN`, `AE-DEV`, `AE-SELECT`, `AE-CONFIRM`, `AE-STRESS`),
/// enforce cross-split zero-overlap, and write manifests + `EXACT-IDENTIFIABILITY-ATLAS.md`.
pub fn generate_all_populations(
    workspace_root: &Path,
    bank_root: &Path,
) -> Result<PopulationManifest, String> {
    let pop_dir = bank_root.join("populations");
    let confirm_dir = pop_dir.join("confirm_custody");
    fs::create_dir_all(&pop_dir).map_err(|e| e.to_string())?;
    fs::create_dir_all(&confirm_dir).map_err(|e| e.to_string())?;

    // 1. AE-TRAIN: 4,000 (3,000 L2, 600 L1, 400 L0)
    let mut train_eps = Vec::with_capacity(4000);
    let mut rng_train = Rng64::new(0xAE01_0001_0001);
    for i in 0..400 {
        let regime = match i % 20 {
            0..=12 => L0Regime::Identifiable,
            13..=16 => L0Regime::Partial,
            17..=18 => L0Regime::NoSupport,
            _ => L0Regime::Conflicting,
        };
        train_eps.push(generate_l0_episode(
            format!("train_l0_{i:04}"),
            "AE-TRAIN",
            "standard",
            regime,
            &mut rng_train,
        ));
    }
    for i in 0..600 {
        train_eps.push(generate_l1_episode(
            format!("train_l1_{i:04}"),
            "AE-TRAIN",
            "standard",
            false,
            false,
            None,
            &mut rng_train,
        ));
    }
    for i in 0..3000 {
        let role_comp = i % 6 == 0;
        let force_amb = role_comp && (i % 12 == 0);
        let partial_obs = i % 7 == 0;
        let delayed_max = if i % 5 == 0 { 4 } else { 0 };
        let stratum = if role_comp {
            "role_competition"
        } else if partial_obs {
            "partial_obs"
        } else {
            "standard"
        };
        train_eps.push(generate_l2_episode(
            format!("train_l2_{i:04}"),
            "AE-TRAIN",
            stratum,
            L2Options {
                tpl: TemplateFamily::TplA,
                role_competition: role_comp,
                force_ambiguous_ref: force_amb,
                partial_obs,
                delayed_max,
                eps_noise: 0.0,
                endurance_len: 0,
                n_containers: 4,
                heldout_comp: false,
                depth_5_8: false,
                with_continuity: false,
                arrival_shuffled: false,
            },
            &mut rng_train,
        ));
    }

    let train_skeletons: HashSet<String> = train_eps.iter().map(|e| e.skeleton_id.clone()).collect();
    let train_vocabs: HashSet<String> =
        train_eps.iter().map(|e| e.vocab_signature.clone()).collect();
    let train_verbs: HashSet<String> = train_eps
        .iter()
        .flat_map(|e| e.nonce_verbs.iter().cloned())
        .collect();

    // 2. AE-DEV: 800 (500 L2, 200 L1, 100 L0)
    let mut dev_eps = Vec::with_capacity(800);
    let mut rng_dev = Rng64::new(0xAE01_0002_0002);
    for i in 0..100 {
        let regime = match i % 20 {
            0..=12 => L0Regime::Identifiable,
            13..=16 => L0Regime::Partial,
            17..=18 => L0Regime::NoSupport,
            _ => L0Regime::Conflicting,
        };
        dev_eps.push(generate_l0_episode(
            format!("dev_l0_{i:04}"),
            "AE-DEV",
            "standard",
            regime,
            &mut rng_dev,
        ));
    }
    for i in 0..200 {
        dev_eps.push(generate_l1_episode(
            format!("dev_l1_{i:04}"),
            "AE-DEV",
            "standard",
            false,
            false,
            None,
            &mut rng_dev,
        ));
    }
    for i in 0..500 {
        let role_comp = i % 5 == 0;
        let force_amb = role_comp && (i % 10 == 0);
        let partial_obs = i % 6 == 0;
        dev_eps.push(generate_l2_episode(
            format!("dev_l2_{i:04}"),
            "AE-DEV",
            "standard",
            L2Options {
                tpl: TemplateFamily::TplA,
                role_competition: role_comp,
                force_ambiguous_ref: force_amb,
                partial_obs,
                delayed_max: if i % 4 == 0 { 4 } else { 0 },
                eps_noise: 0.0,
                endurance_len: 0,
                n_containers: 4,
                heldout_comp: false,
                depth_5_8: false,
                with_continuity: false,
                arrival_shuffled: false,
            },
            &mut rng_dev,
        ));
    }

    // 3. AE-SELECT: 800 (500 L2, 200 L1, 100 L0) — includes TPL_B unseen template stratum!
    let mut select_eps = Vec::with_capacity(800);
    let mut rng_select = Rng64::new(0xAE01_0003_0003);
    for i in 0..100 {
        let regime = match i % 20 {
            0..=12 => L0Regime::Identifiable,
            13..=16 => L0Regime::Partial,
            17..=18 => L0Regime::NoSupport,
            _ => L0Regime::Conflicting,
        };
        select_eps.push(generate_l0_episode(
            format!("select_l0_{i:04}"),
            "AE-SELECT",
            "standard",
            regime,
            &mut rng_select,
        ));
    }
    for i in 0..200 {
        select_eps.push(generate_l1_episode(
            format!("select_l1_{i:04}"),
            "AE-SELECT",
            "standard",
            false,
            false,
            None,
            &mut rng_select,
        ));
    }
    for i in 0..500 {
        let is_tpl_b = i < 150;
        let role_comp = i % 5 == 0;
        let force_amb = role_comp && (i % 10 == 0);
        let partial_obs = i % 6 == 0;
        let stratum = if is_tpl_b {
            "heldout_templates"
        } else {
            "standard"
        };
        select_eps.push(generate_l2_episode(
            format!("select_l2_{i:04}"),
            "AE-SELECT",
            stratum,
            L2Options {
                tpl: if is_tpl_b {
                    TemplateFamily::TplB
                } else {
                    TemplateFamily::TplA
                },
                role_competition: role_comp,
                force_ambiguous_ref: force_amb,
                partial_obs,
                delayed_max: if i % 4 == 0 { 4 } else { 0 },
                eps_noise: 0.0,
                endurance_len: 0,
                n_containers: 4,
                heldout_comp: false,
                depth_5_8: false,
                with_continuity: false,
                arrival_shuffled: false,
            },
            &mut rng_select,
        ));
    }

    // 4. AE-CONFIRM: 1,200 independent episode groups (800 L2, 250 L1, 150 L0)
    //    across 5 held-out strata with ZERO skeleton_id or vocab overlap with AE-TRAIN.
    let mut confirm_eps = Vec::with_capacity(1200);
    let mut rng_confirm = Rng64::new(0xAE01_0004_0004);
    // 4a. heldout_mappings: 150 L0 + 90 L2 = 240
    for i in 0..150 {
        let regime = match i % 20 {
            0..=12 => L0Regime::Identifiable,
            13..=16 => L0Regime::Partial,
            17..=18 => L0Regime::NoSupport,
            _ => L0Regime::Conflicting,
        };
        push_unique_skeleton(&mut confirm_eps, Some(&train_skeletons), |_| {
            generate_l0_episode(
                format!("confirm_hm_l0_{i:04}"),
                "AE-CONFIRM",
                "heldout_mappings",
                regime,
                &mut rng_confirm,
            )
        });
    }
    for i in 0..90 {
        push_unique_skeleton(&mut confirm_eps, Some(&train_skeletons), |_| {
            generate_l2_episode(
                format!("confirm_hm_l2_{i:04}"),
                "AE-CONFIRM",
                "heldout_mappings",
                L2Options {
                    tpl: TemplateFamily::TplA,
                    role_competition: false,
                    force_ambiguous_ref: false,
                    partial_obs: false,
                    delayed_max: 0,
                    eps_noise: 0.0,
                    endurance_len: 0,
                    n_containers: 4,
                    heldout_comp: false,
                    depth_5_8: false,
                    with_continuity: false,
                    arrival_shuffled: false,
                },
                &mut rng_confirm,
            )
        });
    }
    // 4b. heldout_templates: 240 L2 (strictly TPL_B)
    for i in 0..240 {
        push_unique_skeleton(&mut confirm_eps, Some(&train_skeletons), |_| {
            generate_l2_episode(
                format!("confirm_ht_l2_{i:04}"),
                "AE-CONFIRM",
                "heldout_templates",
                L2Options {
                    tpl: TemplateFamily::TplB,
                    role_competition: i % 4 == 0,
                    force_ambiguous_ref: false,
                    partial_obs: false,
                    delayed_max: 0,
                    eps_noise: 0.0,
                    endurance_len: 0,
                    n_containers: 4,
                    heldout_comp: false,
                    depth_5_8: false,
                    with_continuity: false,
                    arrival_shuffled: false,
                },
                &mut rng_confirm,
            )
        });
    }
    // 4c. heldout_compositions: 250 L1 + 50 L2 = 300
    for i in 0..250 {
        push_unique_skeleton(&mut confirm_eps, Some(&train_skeletons), |_| {
            generate_l1_episode(
                format!("confirm_hc_l1_{i:04}"),
                "AE-CONFIRM",
                "heldout_compositions",
                true,
                false,
                None,
                &mut rng_confirm,
            )
        });
    }
    for i in 0..50 {
        push_unique_skeleton(&mut confirm_eps, Some(&train_skeletons), |_| {
            generate_l2_episode(
                format!("confirm_hc_l2_{i:04}"),
                "AE-CONFIRM",
                "heldout_compositions",
                L2Options {
                    tpl: if i % 2 == 0 {
                        TemplateFamily::TplB
                    } else {
                        TemplateFamily::TplA
                    },
                    role_competition: false,
                    force_ambiguous_ref: false,
                    partial_obs: false,
                    delayed_max: 0,
                    eps_noise: 0.0,
                    endurance_len: 0,
                    n_containers: 4,
                    heldout_comp: true,
                    depth_5_8: false,
                    with_continuity: false,
                    arrival_shuffled: false,
                },
                &mut rng_confirm,
            )
        });
    }
    // 4d. heldout_role_competition: 210 L2
    for i in 0..210 {
        push_unique_skeleton(&mut confirm_eps, Some(&train_skeletons), |_| {
            generate_l2_episode(
                format!("confirm_hr_l2_{i:04}"),
                "AE-CONFIRM",
                "heldout_role_competition",
                L2Options {
                    tpl: if i % 2 == 0 {
                        TemplateFamily::TplB
                    } else {
                        TemplateFamily::TplA
                    },
                    role_competition: true,
                    force_ambiguous_ref: i % 3 == 0,
                    partial_obs: false,
                    delayed_max: 0,
                    eps_noise: 0.0,
                    endurance_len: 0,
                    n_containers: 4,
                    heldout_comp: false,
                    depth_5_8: false,
                    with_continuity: false,
                    arrival_shuffled: false,
                },
                &mut rng_confirm,
            )
        });
    }
    // 4e. heldout_partial_obs: 210 L2
    for i in 0..210 {
        push_unique_skeleton(&mut confirm_eps, Some(&train_skeletons), |_| {
            generate_l2_episode(
                format!("confirm_hp_l2_{i:04}"),
                "AE-CONFIRM",
                "heldout_partial_obs",
                L2Options {
                    tpl: if i % 2 == 0 {
                        TemplateFamily::TplB
                    } else {
                        TemplateFamily::TplA
                    },
                    role_competition: false,
                    force_ambiguous_ref: false,
                    partial_obs: true,
                    delayed_max: if i % 3 == 0 { 4 } else { 0 },
                    eps_noise: 0.0,
                    endurance_len: 0,
                    n_containers: 4,
                    heldout_comp: false,
                    depth_5_8: false,
                    with_continuity: false,
                    arrival_shuffled: false,
                },
                &mut rng_confirm,
            )
        });
    }

    // 5. AE-STRESS: 600 episodes
    let mut stress_eps = Vec::with_capacity(600);
    let mut rng_stress = Rng64::new(0xAE01_0005_0005);
    for i in 0..100 {
        stress_eps.push(generate_l1_episode(
            format!("stress_d58_{i:04}"),
            "AE-STRESS",
            "stress_depth5_8",
            false,
            true,
            Some(4),
            &mut rng_stress,
        ));
    }
    for i in 0..100 {
        stress_eps.push(generate_l2_episode(
            format!("stress_n6_{i:04}"),
            "AE-STRESS",
            "stress_distractor_n6",
            L2Options {
                tpl: if i % 2 == 0 {
                    TemplateFamily::TplB
                } else {
                    TemplateFamily::TplA
                },
                role_competition: i % 3 == 0,
                force_ambiguous_ref: false,
                partial_obs: false,
                delayed_max: 0,
                eps_noise: 0.0,
                endurance_len: 0,
                n_containers: 6,
                heldout_comp: false,
                depth_5_8: false,
                with_continuity: false,
                arrival_shuffled: false,
            },
            &mut rng_stress,
        ));
    }
    for i in 0..100 {
        stress_eps.push(generate_l2_episode(
            format!("stress_noisy_{i:04}"),
            "AE-STRESS",
            "stress_noisy",
            L2Options {
                tpl: TemplateFamily::TplA,
                role_competition: false,
                force_ambiguous_ref: false,
                partial_obs: false,
                delayed_max: 0,
                eps_noise: 0.10,
                endurance_len: 0,
                n_containers: 4,
                heldout_comp: false,
                depth_5_8: false,
                with_continuity: false,
                arrival_shuffled: false,
            },
            &mut rng_stress,
        ));
    }
    for i in 0..80 {
        let horizon = (i * 32) / 79; // Spans H0..H32
        stress_eps.push(generate_l2_episode(
            format!("stress_endur_{i:04}"),
            "AE-STRESS",
            "stress_endurance_h0_h32",
            L2Options {
                tpl: TemplateFamily::TplA,
                role_competition: false,
                force_ambiguous_ref: false,
                partial_obs: false,
                delayed_max: 2,
                eps_noise: 0.0,
                endurance_len: horizon,
                n_containers: 4,
                heldout_comp: false,
                depth_5_8: false,
                with_continuity: false,
                arrival_shuffled: false,
            },
            &mut rng_stress,
        ));
    }
    for i in 0..80 {
        stress_eps.push(generate_l2_episode(
            format!("stress_delay_{i:04}"),
            "AE-STRESS",
            "stress_delayed_d0_d8",
            L2Options {
                tpl: TemplateFamily::TplA,
                role_competition: false,
                force_ambiguous_ref: false,
                partial_obs: false,
                delayed_max: 8,
                eps_noise: 0.0,
                endurance_len: 0,
                n_containers: 4,
                heldout_comp: false,
                depth_5_8: false,
                with_continuity: false,
                arrival_shuffled: false,
            },
            &mut rng_stress,
        ));
    }
    for i in 0..70 {
        stress_eps.push(generate_l2_episode(
            format!("stress_arr_{i:04}"),
            "AE-STRESS",
            "stress_arrival_schedules",
            L2Options {
                tpl: TemplateFamily::TplA,
                role_competition: false,
                force_ambiguous_ref: false,
                partial_obs: false,
                delayed_max: 8,
                eps_noise: 0.0,
                endurance_len: 8,
                n_containers: 4,
                heldout_comp: false,
                depth_5_8: false,
                with_continuity: false,
                arrival_shuffled: true,
            },
            &mut rng_stress,
        ));
    }
    for i in 0..70 {
        stress_eps.push(generate_l2_episode(
            format!("stress_cont_{i:04}"),
            "AE-STRESS",
            "stress_continuity_triplets",
            L2Options {
                tpl: TemplateFamily::TplA,
                role_competition: false,
                force_ambiguous_ref: false,
                partial_obs: false,
                delayed_max: 2,
                eps_noise: 0.0,
                endurance_len: 0,
                n_containers: 4,
                heldout_comp: false,
                depth_5_8: false,
                with_continuity: true,
                arrival_shuffled: false,
            },
            &mut rng_stress,
        ));
    }

    // Verify strict structural zero-overlap between AE-TRAIN and AE-CONFIRM!
    let confirm_skeletons: HashSet<String> =
        confirm_eps.iter().map(|e| e.skeleton_id.clone()).collect();
    let confirm_vocabs: HashSet<String> =
        confirm_eps.iter().map(|e| e.vocab_signature.clone()).collect();
    let confirm_verbs: HashSet<String> = confirm_eps
        .iter()
        .flat_map(|e| e.nonce_verbs.iter().cloned())
        .collect();

    let skel_overlap = train_skeletons.intersection(&confirm_skeletons).count();
    let vocab_overlap = train_vocabs.intersection(&confirm_vocabs).count();
    let verb_overlap = train_verbs.intersection(&confirm_verbs).count();
    if skel_overlap != 0 || vocab_overlap != 0 || verb_overlap != 0 {
        return Err(format!(
            "cross-split overlap detected! skel={skel_overlap}, vocab={vocab_overlap}, verb={verb_overlap}"
        ));
    }

    // Write JSONL populations.
    let train_path = pop_dir.join("ae_train.jsonl");
    let dev_path = pop_dir.join("ae_dev.jsonl");
    let select_path = pop_dir.join("ae_select.jsonl");
    let stress_path = pop_dir.join("ae_stress.jsonl");
    let confirm_path = confirm_dir.join("ae_confirm.jsonl");

    let (train_sha, train_bytes) = write_jsonl_and_hash(&train_path, &train_eps)?;
    let (dev_sha, dev_bytes) = write_jsonl_and_hash(&dev_path, &dev_eps)?;
    let (select_sha, select_bytes) = write_jsonl_and_hash(&select_path, &select_eps)?;
    let (stress_sha, stress_bytes) = write_jsonl_and_hash(&stress_path, &stress_eps)?;
    let (confirm_sha, confirm_bytes) = write_jsonl_and_hash(&confirm_path, &confirm_eps)?;

    let train_stats = summarize_split("AE-TRAIN", &train_path, train_sha, train_bytes, &train_eps);
    let dev_stats = summarize_split("AE-DEV", &dev_path, dev_sha, dev_bytes, &dev_eps);
    let select_stats = summarize_split("AE-SELECT", &select_path, select_sha, select_bytes, &select_eps);
    let stress_stats = summarize_split("AE-STRESS", &stress_path, stress_sha, stress_bytes, &stress_eps);
    let confirm_stats = summarize_split(
        "AE-CONFIRM",
        &confirm_path,
        confirm_sha.clone(),
        confirm_bytes,
        &confirm_eps,
    );

    let manifests_dir = workspace_root.join("manifests");
    let reports_dir = workspace_root.join("reports");
    fs::create_dir_all(&manifests_dir).map_err(|e| e.to_string())?;
    fs::create_dir_all(&reports_dir).map_err(|e| e.to_string())?;

    let lock = ConfirmCustodyLock {
        schema: "alpine_ettin.confirm_custody_lock/1".to_string(),
        custody_status: "LOCKED_SEALED_PRE_PRECOMMITMENT".to_string(),
        confirm_path: confirm_path.to_string_lossy().to_string(),
        sha256: confirm_sha,
        bytes: confirm_bytes,
        total_episodes: confirm_stats.total_episodes,
        by_level: confirm_stats.by_level.clone(),
        by_stratum: confirm_stats.by_stratum.clone(),
        train_vs_confirm_vocab_overlap: vocab_overlap,
        train_vs_confirm_verb_overlap: verb_overlap,
        train_vs_confirm_skeleton_overlap: skel_overlap,
    };
    let lock_path = manifests_dir.join("CONFIRM-CUSTODY-LOCK.json");
    fs::write(&lock_path, serde_json::to_string_pretty(&lock).unwrap()).map_err(|e| e.to_string())?;

    let mut xsplit = BTreeMap::new();
    xsplit.insert("train_vs_confirm_vocab_overlap".to_string(), vocab_overlap);
    xsplit.insert("train_vs_confirm_verb_overlap".to_string(), verb_overlap);
    xsplit.insert("train_vs_confirm_skeleton_overlap".to_string(), skel_overlap);
    xsplit.insert(
        "total_generated_episodes".to_string(),
        train_eps.len() + dev_eps.len() + select_eps.len() + confirm_eps.len() + stress_eps.len(),
    );

    let manifest = PopulationManifest {
        schema: "alpine_ettin.population_and_split_manifest/1".to_string(),
        splits: vec![
            train_stats.clone(),
            dev_stats.clone(),
            select_stats.clone(),
            stress_stats.clone(),
        ],
        confirm_custody_lock_path: lock_path.to_string_lossy().to_string(),
        cross_split_verification: xsplit,
    };
    let manifest_path = manifests_dir.join("POPULATION-AND-SPLIT-MANIFEST.json");
    fs::write(
        &manifest_path,
        serde_json::to_string_pretty(&manifest).unwrap(),
    )
    .map_err(|e| e.to_string())?;

    write_identifiability_atlas(
        &reports_dir.join("EXACT-IDENTIFIABILITY-ATLAS.md"),
        &[train_stats, dev_stats, select_stats, stress_stats],
        &lock,
    )?;

    Ok(manifest)
}

fn write_identifiability_atlas(
    path: &PathBuf,
    open_splits: &[SplitStats],
    confirm_lock: &ConfirmCustodyLock,
) -> Result<(), String> {
    let mut md = String::new();
    md.push_str("# AE-01 Exact Identifiability Atlas\n\n");
    md.push_str("Generated automatically by `ae01_cli generate-all` using exact version-space & program-enumeration ground-truthing.\n\n");
    md.push_str("## 1. Open Split Identifiability Breakdown\n\n");
    md.push_str("| Split | Total | L0 | L1 | L2 | Identifiable | Underidentified | Conflicting | Ambiguous Ref | Partial Obs | Delayed |\n");
    md.push_str("|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|\n");
    for s in open_splits {
        let l0 = s.by_level.get("L0").copied().unwrap_or(0);
        let l1 = s.by_level.get("L1").copied().unwrap_or(0);
        let l2 = s.by_level.get("L2").copied().unwrap_or(0);
        md.push_str(&format!(
            "| {} | {} | {} | {} | {} | {} | {} | {} | {} | {} | {} |\n",
            s.split,
            s.total_episodes,
            l0,
            l1,
            l2,
            s.identifiable_count,
            s.underidentified_count,
            s.conflicting_count,
            s.ambiguous_ref_count,
            s.partial_obs_count,
            s.delayed_count
        ));
    }

    md.push_str("\n## 2. Structural Isolation & `AE-CONFIRM` Custody Summary (Unscored)\n\n");
    md.push_str(&format!(
        "- **Custody File:** `{}` (`{} bytes`, SHA-256 `{}`)\n",
        confirm_lock.confirm_path, confirm_lock.bytes, confirm_lock.sha256
    ));
    md.push_str(&format!(
        "- **Total Independent Groups:** {} (`L0`: {}, `L1`: {}, `L2`: {})\n",
        confirm_lock.total_episodes,
        confirm_lock.by_level.get("L0").copied().unwrap_or(0),
        confirm_lock.by_level.get("L1").copied().unwrap_or(0),
        confirm_lock.by_level.get("L2").copied().unwrap_or(0)
    ));
    md.push_str(&format!(
        "- **Cross-Split Overlap (`AE-TRAIN` vs `AE-CONFIRM`):** vocab_overlap = `{}`, individual_verb_overlap = `{}`, skeleton_overlap = `{}`\n\n",
        confirm_lock.train_vs_confirm_vocab_overlap,
        confirm_lock.train_vs_confirm_verb_overlap,
        confirm_lock.train_vs_confirm_skeleton_overlap
    ));
    md.push_str("### `AE-CONFIRM` Stratum Counts\n\n");
    md.push_str("| Held-Out Stratum | Episodes |\n|---|---:|\n");
    for (k, v) in &confirm_lock.by_stratum {
        md.push_str(&format!("| `{k}` | {v} |\n"));
    }

    md.push_str("\n## 3. Open Split Checksums\n\n");
    for s in open_splits {
        md.push_str(&format!("- **{}**: `{}` (`{} bytes`, SHA-256 `{}`)\n", s.split, s.path, s.bytes, s.sha256));
    }

    fs::write(path, md).map_err(|e| e.to_string())
}
