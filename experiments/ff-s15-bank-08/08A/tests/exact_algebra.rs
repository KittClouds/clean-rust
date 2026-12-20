use bank08_exact_algebra::{
    make_public_twins, reference_twin_case, AlgebraError, Example, PublicHistory,
};

fn exhaustive_counts(history: &PublicHistory, query: u64) -> (u64, u64) {
    let limit = 1_u64 << history.dimension();
    let mut zero = 0;
    let mut one = 0;
    for rule in 0..limit {
        if history
            .examples()
            .iter()
            .all(|example| (rule & example.input).count_ones() & 1 == u32::from(example.output))
        {
            if (rule & query).count_ones() & 1 == 0 {
                zero += 1;
            } else {
                one += 1;
            }
        }
    }
    (zero, one)
}

#[test]
fn rank_and_hypothesis_count_match_exhaustive_small_oracle() {
    let history = PublicHistory::new(
        4,
        vec![
            Example {
                input: 0b0001,
                output: false,
            },
            Example {
                input: 0b0010,
                output: true,
            },
            Example {
                input: 0b0011,
                output: true,
            },
            Example {
                input: 0b0100,
                output: false,
            },
        ],
    )
    .unwrap();

    let exact = history.solution_space();
    assert!(exact.consistent);
    assert_eq!(exact.rank, 3);
    assert_eq!(exact.compatible_rules, 2);
    for query in 0..(1_u64 << history.dimension()) {
        let expected = exhaustive_counts(&history, query);
        let actual = history.prediction_counts(query).unwrap();
        assert_eq!((actual.output_zero, actual.output_one), expected);
    }
}

#[test]
fn reference_fixture_has_declared_rank_capacity_and_attainable_accuracy() {
    let (public, truth) = reference_twin_case().unwrap();
    let space = public.history.solution_space();
    assert!(space.consistent);
    assert_eq!(public.history.examples().len(), 16);
    assert_eq!(space.rank, 4);
    assert_eq!(space.compatible_rules, 16);
    assert_eq!(truth.left_rule, 0);
    assert_eq!(truth.right_rule, 1 << 4);
    assert!((public.history.uniform_query_expected_accuracy().unwrap() - 0.53125).abs() < 1e-12);
}

#[test]
fn public_twins_share_support_but_disagree_on_unseen_probe() {
    let (public, truth) = reference_twin_case().unwrap();
    for example in public.history.examples() {
        assert_eq!(
            (truth.left_rule & example.input).count_ones() & 1 == 1,
            example.output
        );
        assert_eq!(
            (truth.right_rule & example.input).count_ones() & 1 == 1,
            example.output
        );
        assert_eq!(truth.null_direction & example.input, 0);
    }
    assert_ne!(truth.left_rule, truth.right_rule);
    assert_ne!(
        (truth.left_rule & public.probe).count_ones() & 1,
        (truth.right_rule & public.probe).count_ones() & 1
    );
    assert_eq!(truth.null_direction & public.probe, public.probe);

    let posterior = public.history.prediction_counts(public.probe).unwrap();
    assert_eq!(posterior.output_zero, 8);
    assert_eq!(posterior.output_one, 8);
    assert!(!posterior.is_identifiable());
    assert_eq!(posterior.optimal_accuracy(), Some(0.5));
}

#[test]
fn acquisition_witness_identifies_probe_and_reduces_hypothesis_space() {
    let (public, truth) = reference_twin_case().unwrap();
    let observation = Example {
        input: public.probe,
        output: (truth.left_rule & public.probe).count_ones() & 1 == 1,
    };
    let (after, witness) = public.history.acquire(observation).unwrap();

    assert_eq!(witness.rank_before, 4);
    assert_eq!(witness.rank_after, 5);
    assert_eq!(witness.compatible_before, 16);
    assert_eq!(witness.compatible_after, 8);
    assert_eq!(
        (
            witness.query_before.output_zero,
            witness.query_before.output_one
        ),
        (8, 8)
    );
    assert_eq!(
        (
            witness.query_after.output_zero,
            witness.query_after.output_one
        ),
        (8, 0)
    );
    assert_eq!(witness.query_after.determined_output(), Some(false));
    assert_eq!(
        after
            .prediction_counts(public.probe)
            .unwrap()
            .determined_output(),
        Some(false)
    );
}

#[test]
fn analytic_uniform_query_accuracy_matches_exhaustive_average() {
    let history = PublicHistory::new(
        4,
        vec![
            Example {
                input: 1,
                output: true,
            },
            Example {
                input: 2,
                output: false,
            },
        ],
    )
    .unwrap();
    let posterior_size = history.solution_space().compatible_rules;
    let total_query_rule_pairs = posterior_size * (1_u64 << history.dimension());
    let mut correct_pairs = 0_u64;
    for query in 0..(1_u64 << history.dimension()) {
        let counts = history.prediction_counts(query).unwrap();
        correct_pairs += counts.output_zero.max(counts.output_one);
    }
    let brute_force = correct_pairs as f64 / total_query_rule_pairs as f64;
    assert!((history.uniform_query_expected_accuracy().unwrap() - brute_force).abs() < 1e-12);
}

#[test]
fn inconsistent_and_out_of_range_inputs_fail_closed() {
    let inconsistent = PublicHistory::new(
        2,
        vec![
            Example {
                input: 1,
                output: false,
            },
            Example {
                input: 1,
                output: true,
            },
        ],
    )
    .unwrap();
    assert!(!inconsistent.solution_space().consistent);
    assert_eq!(
        inconsistent.prediction_counts(0),
        Err(AlgebraError::InconsistentHistory)
    );

    assert_eq!(
        PublicHistory::new(
            2,
            vec![Example {
                input: 4,
                output: false
            }]
        ),
        Err(AlgebraError::InputOutOfRange)
    );
}

#[test]
fn largest_supported_dimension_keeps_counts_in_u64() {
    let history = PublicHistory::new(63, Vec::new()).unwrap();
    let space = history.solution_space();
    assert_eq!(space.compatible_rules, 1_u64 << 63);
    let counts = history.prediction_counts(1_u64 << 62).unwrap();
    assert_eq!(counts.output_zero, 1_u64 << 62);
    assert_eq!(counts.output_one, 1_u64 << 62);
}

#[test]
fn invalid_twin_witnesses_are_rejected() {
    let history = PublicHistory::new(
        3,
        vec![Example {
            input: 1,
            output: false,
        }],
    )
    .unwrap();
    assert_eq!(
        make_public_twins(history.clone(), 2, 0, 1),
        Err(AlgebraError::TwinDoesNotPreserveSupport)
    );
    assert_eq!(
        make_public_twins(history, 1, 0, 0),
        Err(AlgebraError::TwinDoesNotDisagreeOnProbe)
    );
}
