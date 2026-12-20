use abyss_physical_eye::{
    acquisition::{DependencyDag, coalesce, record_blocks},
    auth::{MerkleTree, verify_multi, verify_selected},
    conditional::{Observation, Scenario, World, joint_oracle, solve},
    integrated::{exact_dot_i32, lane_dot_i32},
    lifecycle::PhysicalStore,
    placement::{Placement, Request, Workload, exact_balanced, pairwise_greedy},
    reference,
};
use std::collections::BTreeMap;

fn fixed_point(edges: &[Vec<u32>], seeds: &[u32]) -> Vec<u32> {
    let mut s = seeds
        .iter()
        .copied()
        .collect::<std::collections::BTreeSet<_>>();
    loop {
        let mut n = s.clone();
        for &u in &s {
            for &v in &edges[u as usize] {
                n.insert(v);
            }
        }
        if n == s {
            return n.into_iter().collect();
        }
        s = n
    }
}
fn naive_blocks(offset: u64, len: u64, b: u64, total: u64) -> Vec<u64> {
    let mut s = std::collections::BTreeSet::new();
    for x in offset..offset + len {
        assert!(x < total);
        s.insert(x / b);
    }
    s.into_iter().collect()
}
fn interval_dp(blocks: &[u64], b: u64, setup: u64) -> u64 {
    if blocks.is_empty() {
        return 0;
    }
    let n = blocks.len();
    let mut dp = vec![u64::MAX; n + 1];
    dp[n] = 0;
    for i in (0..n).rev() {
        for j in i + 1..=n {
            let bytes = (blocks[j - 1] - blocks[i] + 1) * b;
            dp[i] = dp[i].min(setup + bytes + dp[j]);
        }
    }
    dp[0]
}

#[test]
fn candidate_closure_matches_independent_fixed_point() {
    let mut mismatches = 0;
    for n in 1..=64 {
        let mut x = (n as u64).wrapping_mul(0x9e3779b97f4a7c15);
        let mut edges = vec![Vec::new(); n];
        for i in 0..n {
            for j in i + 1..n {
                x ^= x << 13;
                x ^= x >> 7;
                x ^= x << 17;
                if x % 19 == 0 {
                    edges[i].push(j as u32)
                }
            }
        }
        let g = DependencyDag::new(edges.clone()).unwrap();
        for seed in 0..n {
            let seeds = [seed as u32];
            let a = g.closure(&seeds).unwrap();
            let b = fixed_point(&edges, &seeds);
            if a != b {
                mismatches += 1
            }
        }
    }
    assert_eq!(mismatches, 0);
}
#[test]
fn misaligned_footprint_matches_byte_bitmap() {
    let mut checks = 0;
    for b in [1, 3, 7, 16, 64] {
        for o in (0..1024u64).step_by(5) {
            for len in (0..80u64).step_by(7) {
                let total = o + len + 128 * b;
                assert_eq!(
                    record_blocks(o, len, b, total).unwrap(),
                    naive_blocks(o, len, b, total)
                );
                checks += 1
            }
        }
    }
    assert!(checks > 7000);
}
#[test]
fn coalescer_matches_exhaustive_interval_partition_reference() {
    let mut checks = 0;
    for mask in 0u16..(1 << 10) {
        let blocks: Vec<u64> = (0..10).filter(|i| mask & (1 << i) != 0).collect();
        for setup in [0, 1, 4, 8, 16, 32, 64] {
            let permit = vec![true; 16];
            let runs = coalesce(&blocks, 4, setup, &permit).unwrap();
            let cost = runs
                .iter()
                .map(|r| r.block_count() * 4 + setup)
                .sum::<u64>();
            assert_eq!(cost, interval_dp(&blocks, 4, setup));
            checks += 1
        }
    }
    assert_eq!(checks, 7168);
}
#[test]
fn merkle_candidate_and_independent_verifier_match() {
    let mut checks = 0;
    for generation in 0..16 {
        let n = 1 + (generation * 7 % 31) as usize;
        let t = MerkleTree::new(
            generation,
            (0..n).map(|i| vec![i as u8; 1 + i % 19]).collect(),
        )
        .unwrap();
        for i in 0..n {
            let p = t.selected(i as u32).unwrap();
            assert!(verify_selected(&p, generation, t.root()));
            assert!(reference::verify_single(&p, generation, t.root()));
            checks += 1
        }
        let mut ids: Vec<u32> = (0..n as u32).filter(|i| i % 3 == 0).collect();
        if ids.is_empty() {
            ids.push(0)
        }
        let p = t.multiproof(&ids).unwrap();
        assert!(verify_multi(&p, generation, t.root()));
        assert!(reference::verify_multiproof(&p, generation, t.root()));
        checks += 1
    }
    assert!(checks > 250);
}
#[test]
fn parity_workloads_have_equal_pair_marginals_but_disjoint_optima() {
    fn requests(odd: bool) -> Vec<Vec<u32>> {
        let mut r = Vec::new();
        for a in 0..2 {
            for b in 0..2 {
                for c in 0..2 {
                    if (a + b + c) % 2 == usize::from(odd) {
                        r.push(vec![a as u32, 2 + b as u32, 4 + c as u32, 7]);
                    }
                }
            }
        }
        r
    }
    fn marg(r: &[Vec<u32>]) -> BTreeMap<(u32, u32), usize> {
        let mut m = BTreeMap::new();
        for row in r {
            let mut x = row.clone();
            x.sort_unstable();
            x.dedup();
            for i in 0..x.len() {
                for j in i + 1..x.len() {
                    *m.entry((x[i], x[j])).or_default() += 1;
                }
            }
        }
        m
    }
    fn cost(groups: &[Vec<u32>], r: &[Vec<u32>]) -> u64 {
        r.iter()
            .map(|row| {
                row.iter()
                    .map(|id| groups.iter().position(|g| g.contains(id)).unwrap())
                    .collect::<std::collections::BTreeSet<_>>()
                    .len() as u64
            })
            .sum()
    }
    let e = requests(false);
    let o = requests(true);
    assert_eq!(marg(&e), marg(&o));
    let mut p = Vec::new();
    for mask in 0u16..256 {
        if mask & 1 == 0 || mask.count_ones() != 4 {
            continue;
        }
        let a: Vec<u32> = (0..8).filter(|i| mask & (1 << i) != 0).collect();
        let b: Vec<u32> = (0..8).filter(|i| mask & (1 << i) == 0).collect();
        p.push(vec![a, b]);
    }
    assert_eq!(p.len(), 35);
    let ce = p.iter().map(|x| cost(x, &e)).min().unwrap();
    let co = p.iter().map(|x| cost(x, &o)).min().unwrap();
    let oe = p.iter().filter(|x| cost(x, &e) == ce).collect::<Vec<_>>();
    let oo = p.iter().filter(|x| cost(x, &o) == co).collect::<Vec<_>>();
    assert_eq!((oe.len(), oo.len()), (4, 4));
    assert!(oe.iter().all(|x| oo.iter().all(|y| x != y)));
    let same = pairwise_greedy(
        8,
        4,
        &Workload {
            requests: e
                .iter()
                .chain(&o)
                .cloned()
                .map(|items| Request { items, weight: 1 })
                .collect(),
        },
    )
    .unwrap();
    assert!(
        same.weighted_touches(&Workload {
            requests: e
                .iter()
                .map(|items| Request {
                    items: items.clone(),
                    weight: 1
                })
                .collect()
        }) > 0
    );
    let exact = exact_balanced(
        8,
        4,
        &Workload {
            requests: e
                .iter()
                .cloned()
                .map(|items| Request { items, weight: 1 })
                .collect(),
        },
    )
    .unwrap();
    assert_eq!(exact.objective, ce as u128);
    assert_eq!(exact.partitions, 35);
}
#[test]
fn lifecycle_mutation_keeps_predecessor_and_changes_generation() {
    let p = Placement::from_order((0..8).collect(), 4).unwrap();
    let s = PhysicalStore::new(1, 3, (0..8).map(|i| vec![i as u8; 8]).collect(), p).unwrap();
    let old = s.read(0).unwrap().to_vec();
    let (t, r) = s.repack(vec![4, 5, 6, 7, 0, 1, 2, 3], 2).unwrap();
    assert_eq!(r.moved_bytes, 64);
    assert_eq!(s.read(0).unwrap(), old);
    assert_eq!(t.read(0).unwrap(), old);
    let (m, _) = t.mutate(3, vec![99; 8], 3).unwrap();
    assert_eq!(m.generation, 3);
    assert_eq!(m.read(3).unwrap(), &[99; 8]);
    assert_eq!(t.read(3).unwrap(), s.read(3).unwrap());
    for id in 0..8 {
        let expected = if id == 3 {
            &[99; 8][..]
        } else {
            s.read(id).unwrap()
        };
        assert_eq!(m.read(id).unwrap(), expected);
    }
    let old_tree = MerkleTree::new(2, t.records.clone()).unwrap();
    let old_proof = old_tree.selected(0).unwrap();
    let new_tree = MerkleTree::new(3, m.records.clone()).unwrap();
    assert!(!verify_selected(&old_proof, 3, new_tree.root()));
    let fresh = new_tree.selected(0).unwrap();
    assert!(verify_selected(&fresh, 3, new_tree.root()));
}
#[test]
fn conditional_joint_optimum_beats_fixed_layout_in_toy_model() {
    let s = Scenario {
        worlds: vec![
            World {
                prior: 1,
                answer: 0,
                facts: 0,
            },
            World {
                prior: 1,
                answer: 0,
                facts: 1,
            },
            World {
                prior: 1,
                answer: 1,
                facts: 2,
            },
            World {
                prior: 1,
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
        setup_bytes: 1,
    };
    let fixed = solve(&s, &[0, 1, 1], 0).unwrap();
    let (_, joint, _) = joint_oracle(&s, 3, 2).unwrap();
    assert_eq!(fixed.expected_numerator, 40);
    assert_eq!(joint.expected_numerator, 32);
    assert_eq!(fixed.denominator, 4);
}

#[test]
fn perfect_hierarchy_frontier_matches_independent_enumeration() {
    let leaves = 16usize;
    let mut checks = 0u64;
    for mask in 1u32..(1u32 << leaves) {
        let selected: Vec<u32> = (0..leaves)
            .filter(|i| mask & (1u32 << i) != 0)
            .map(|i| i as u32)
            .collect();
        let membership: Vec<bool> = (0..leaves).map(|i| mask & (1 << i) != 0).collect();
        let mut proof = 0u64;
        let mut internal = 0u64;
        let mut size = 2;
        while size <= leaves {
            for start in (0..leaves).step_by(size) {
                let middle = start + size / 2;
                let end = start + size;
                let left = membership[start..middle].iter().any(|&x| x);
                let right = membership[middle..end].iter().any(|&x| x);
                if left || right {
                    internal += 1;
                    proof += u64::from(left ^ right);
                }
            }
            size *= 2;
        }
        assert_eq!(
            abyss_physical_eye::placement::hierarchy_frontier(&selected, leaves).unwrap(),
            (proof, internal)
        );
        checks += 1;
    }
    assert_eq!(checks, 65_535);
}
#[test]
fn scalar_and_simd_lane_kernels_match() {
    let a: Vec<i32> = (0..1025).map(|x| x % 17 - 8).collect();
    let b: Vec<i32> = (0..1025).map(|x| x % 13 - 6).collect();
    assert_eq!(
        exact_dot_i32(&a, &b).unwrap(),
        lane_dot_i32(&a, &b).unwrap()
    );
}

#[test]
fn fixed_shared_dependency_closure_has_diminishing_marginals() {
    let g = DependencyDag::new(vec![vec![2], vec![2], vec![]]).unwrap();
    let w = [1, 1, 1];
    let a = g.weighted_cost(&[0], &w).unwrap();
    let b = g.weighted_cost(&[1], &w).unwrap();
    let ab = g.weighted_cost(&[0, 1], &w).unwrap();
    assert_eq!((a, b, ab), (2, 2, 3));
    assert!(a + b >= ab);
}
#[test]
fn minimum_over_exclusive_plans_need_not_be_submodular() {
    let f = |set: &[usize]| -> u64 {
        if set.is_empty() {
            0
        } else if set.len() == 1 {
            1
        } else {
            11
        }
    };
    assert!(f(&[0]) + f(&[1]) < f(&[0, 1]));
}
#[test]
fn resource_frontier_keeps_units_componentwise() {
    let a = abyss_physical_eye::CostVector {
        requested_bytes: 10,
        hash_ops: 100,
        ..Default::default()
    };
    let b = abyss_physical_eye::CostVector {
        requested_bytes: 20,
        hash_ops: 20,
        ..Default::default()
    };
    let c = abyss_physical_eye::CostVector {
        requested_bytes: 30,
        hash_ops: 200,
        ..Default::default()
    };
    assert_eq!(abyss_physical_eye::pareto_indices(&[a, b, c]), vec![0, 1]);
}
#[test]
fn adaptive_selector_uses_same_prefix_state_not_hidden_world() {
    let s = Scenario {
        worlds: vec![
            World {
                prior: 1,
                answer: 0,
                facts: 0,
            },
            World {
                prior: 1,
                answer: 0,
                facts: 1,
            },
            World {
                prior: 1,
                answer: 1,
                facts: 2,
            },
            World {
                prior: 1,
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
        setup_bytes: 1,
    };
    let a = abyss_physical_eye::conditional::adaptive_execute(&s, &[0, 0, 1], 0).unwrap();
    let b = abyss_physical_eye::conditional::adaptive_execute(&s, &[0, 0, 1], 3).unwrap();
    assert_eq!(a.observations[0], b.observations[0]);
    assert_eq!(a.observations[0], 0);
    assert_ne!(a.observations[1], b.observations[1]);
}
