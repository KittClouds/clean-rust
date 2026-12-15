use abyss_physical_eye::conditional::{
    Observation, Scenario, World, adaptive_execute, joint_oracle, solve,
};
use serde::Serialize;
use std::{fs, path::PathBuf, time::Instant};
#[derive(Serialize)]
struct WorldRun {
    world: usize,
    answer: u8,
    compiled_trace: Vec<u8>,
    compiled_bytes: u64,
    adaptive_trace: Vec<u8>,
    adaptive_bytes: u64,
}
#[derive(Serialize)]
struct Receipt {
    schema: String,
    campaign: String,
    attempt: String,
    scenario: String,
    worlds: usize,
    placements_enumerated: usize,
    independent_layout: Vec<u8>,
    joint_layout: Vec<u8>,
    independent_expected_numerator: u128,
    joint_expected_numerator: u128,
    denominator: u128,
    unconditional_pairwise_minima: usize,
    pairwise_optima_with_positive_joint_regret: usize,
    uniform_world_runs: Vec<WorldRun>,
    stale_layout_regret_after_shift: f64,
    direct_complete_cost_bytes: u64,
    shift_selected_layout: Vec<u8>,
    shift_optimal_layout: Vec<u8>,
    missing_observation_refusal: String,
    fixed_policy_build_ns: u128,
    joint_policy_build_ns: u128,
    direct_runtime_ns: u128,
    compiled_runtime_ns: u128,
    adaptive_runtime_ns: u128,
    qualification: String,
}
fn scenario(priors: [u16; 4], setup: u64) -> Scenario {
    Scenario {
        worlds: vec![
            World {
                prior: priors[0],
                answer: 0,
                facts: 0,
            },
            World {
                prior: priors[1],
                answer: 0,
                facts: 1,
            },
            World {
                prior: priors[2],
                answer: 1,
                facts: 2,
            },
            World {
                prior: priors[3],
                answer: 1,
                facts: 3,
            },
        ],
        observations: vec![
            Observation {
                fact_bit: 0,
                setup_group: 0,
                required_fact: None,
            },
            Observation {
                fact_bit: 1,
                setup_group: 1,
                required_fact: Some((0, false)),
            },
            Observation {
                fact_bit: 1,
                setup_group: 1,
                required_fact: Some((0, true)),
            },
        ],
        block_bytes: 4,
        setup_bytes: setup,
    }
}
fn direct_cost(s: &Scenario, p: &[u8], obs: &[usize]) -> u64 {
    let mut blocks = 0u64;
    let mut setups = 0u64;
    for &i in obs {
        blocks |= 1u64 << p[i];
        setups |= 1u64 << s.observations[i].setup_group;
    }
    blocks.count_ones() as u64 * s.block_bytes + setups.count_ones() as u64 * s.setup_bytes
}
fn main() -> Result<(), Box<dyn std::error::Error>> {
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let s = scenario([1, 1, 1, 1], 1);
    let independent = vec![0, 1, 1];
    let t = Instant::now();
    let fixed = solve(&s, &independent, 0)?;
    let fixed_build = t.elapsed().as_nanos();
    let t = Instant::now();
    let (joint_layout, joint, _) = joint_oracle(&s, 3, 2)?;
    let joint_build = t.elapsed().as_nanos();
    let mut worlds = Vec::new();
    for w in 0..4 {
        let (ct, cb) = fixed.execute(&s, &independent, w)?;
        let at = adaptive_execute(&s, &independent, w)?;
        if ct != at.observations
            || cb != at.acquired_bytes
            || at.terminal_answer != s.worlds[w].answer
        {
            return Err("compiled/adaptive parity failure".into());
        }
        worlds.push(WorldRun {
            world: w,
            answer: s.worlds[w].answer,
            compiled_trace: ct,
            compiled_bytes: cb,
            adaptive_trace: at.observations,
            adaptive_bytes: at.acquired_bytes,
        });
    }
    let traces: Vec<Vec<usize>> = worlds
        .iter()
        .map(|r| r.compiled_trace.iter().map(|&x| x as usize).collect())
        .collect();
    let mut pair = [[0u64; 3]; 3];
    for path in &traces {
        for a in 0..path.len() {
            for b in a + 1..path.len() {
                pair[path[a]][path[b]] += 1;
                pair[path[b]][path[a]] += 1;
            }
        }
    }
    let placements = abyss_physical_eye::conditional::enumerate_balanced_placements(3, 2)?;
    let min_pair = placements
        .iter()
        .map(|p| {
            let mut c = 0u64;
            for i in 0..3 {
                for j in i + 1..3 {
                    if p[i] == p[j] {
                        c += pair[i][j]
                    }
                }
            }
            c
        })
        .min()
        .unwrap();
    let pair_opts: Vec<_> = placements
        .iter()
        .filter(|p| {
            let mut c = 0u64;
            for i in 0..3 {
                for j in i + 1..3 {
                    if p[i] == p[j] {
                        c += pair[i][j]
                    }
                }
            }
            c == min_pair
        })
        .collect();
    let mut regret = 0;
    for p in &pair_opts {
        let pol = solve(&s, p, 0)?;
        if pol.expected_numerator > joint.expected_numerator {
            regret += 1
        }
    }
    let shifted = scenario([1, 1, 7, 7], 1);
    let shifted_fixed = solve(&shifted, &independent, 0)?;
    let (shift_layout, shift_policy, _) = joint_oracle(&shifted, 3, 2)?;
    let shift_regret = (shifted_fixed.expected_numerator as f64
        - shift_policy.expected_numerator as f64)
        / shifted_fixed.denominator as f64;
    let missing = Scenario {
        worlds: s.worlds.clone(),
        observations: s.observations[..2].to_vec(),
        block_bytes: 4,
        setup_bytes: 1,
    };
    let refusal = solve(&missing, &[0, 1], 0).unwrap_err().to_string();
    if refusal != "UNRESOLVED_NO_LAWFUL_SUFFICIENT_OBSERVATION" {
        return Err(format!("unexpected missing-observation status: {refusal}").into());
    }
    let iterations = 5000;
    let t = Instant::now();
    for i in 0..iterations {
        std::hint::black_box(fixed.execute(&s, &independent, i % 4)?);
    }
    let compiled_runtime = t.elapsed().as_nanos();
    let t = Instant::now();
    for i in 0..iterations {
        std::hint::black_box(adaptive_execute(&s, &independent, i % 4)?);
    }
    let adaptive_runtime = t.elapsed().as_nanos();
    let t = Instant::now();
    for _ in 0..iterations {
        std::hint::black_box(direct_cost(&s, &independent, &[0, 1, 2]));
    }
    let direct_runtime = t.elapsed().as_nanos();
    let r=Receipt{schema:"abyss.physical_eye.conditional_atlas.v1".into(),campaign:"abyss-physical-eye-01-v01".into(),attempt:"pe05-conditional-native-v01-a002".into(),scenario:"four equally weighted hidden worlds; observation 0 enables exactly one of observations 1 or 2; task answer is established by the lawful branch observation".into(),worlds:4,placements_enumerated:placements.len(),independent_layout:independent.clone(),joint_layout:joint_layout.clone(),independent_expected_numerator:fixed.expected_numerator,joint_expected_numerator:joint.expected_numerator,denominator:fixed.denominator,unconditional_pairwise_minima:pair_opts.len(),pairwise_optima_with_positive_joint_regret:regret,uniform_world_runs:worlds,stale_layout_regret_after_shift:shift_regret,direct_complete_cost_bytes:direct_cost(&s,&independent,&[0,1,2]),shift_selected_layout:independent,shift_optimal_layout:shift_layout,missing_observation_refusal:refusal,fixed_policy_build_ns:fixed_build,joint_policy_build_ns:joint_build,direct_runtime_ns:direct_runtime,compiled_runtime_ns:compiled_runtime,adaptive_runtime_ns:adaptive_runtime,qualification:"HOLD".into()};
    fs::write(
        root.join("results/PE-14-15-16-CONDITIONAL-ATLAS-V02.json"),
        serde_json::to_vec_pretty(&r)?,
    )?;
    println!("{}", serde_json::to_string_pretty(&r)?);
    Ok(())
}
