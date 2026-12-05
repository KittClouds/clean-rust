use bank08_curriculum_factory::{generate, smoke_specs, FamilySpec, Representation, Split};
use bank08_exact_algebra::PublicHistory;
use std::collections::HashSet;

#[test]
fn all_smoke_specs_generate_exact_rank_and_match_exhaustive_oracle() {
    let specs = smoke_specs();
    assert_eq!(specs.len(), 48);
    for spec in specs {
        let family = generate(spec).unwrap();
        assert_eq!(family.public.support.len(), spec.support_count);
        assert_eq!(family.public.query_inputs.len(), spec.query_count);
        assert_eq!(family.evaluator.target_rank, spec.target_rank);

        let support_inputs = family
            .public
            .support
            .iter()
            .map(|example| example.input)
            .collect::<HashSet<_>>();
        let query_inputs = family
            .public
            .query_inputs
            .iter()
            .copied()
            .collect::<HashSet<_>>();
        assert_eq!(query_inputs.len(), spec.query_count);
        assert!(support_inputs.is_disjoint(&query_inputs));

        let history = PublicHistory::new(spec.dimension, family.public.support.clone()).unwrap();
        assert_eq!(history.solution_space().rank, spec.target_rank);
        for query_index in 0..spec.query_count {
            assert_eq!(
                history
                    .prediction_counts(family.public.query_inputs[query_index])
                    .unwrap(),
                bank08_curriculum_factory::enumerate_prediction_counts(&family.public, query_index)
                    .unwrap()
            );
        }
    }
}

#[test]
fn generation_is_deterministic_and_split_seed_domains_are_separate() {
    let specs = smoke_specs();
    for spec in specs {
        assert_eq!(generate(spec).unwrap(), generate(spec).unwrap());
    }

    let mut train = HashSet::new();
    let mut dev = HashSet::new();
    let mut transfer = HashSet::new();
    for spec in smoke_specs() {
        let domain = match spec.split {
            Split::Train => &mut train,
            Split::Dev => &mut dev,
            Split::Transfer => &mut transfer,
        };
        domain.insert(spec.seed);
    }
    assert!(train.is_disjoint(&dev));
    assert!(train.is_disjoint(&transfer));
    assert!(dev.is_disjoint(&transfer));
}

#[test]
fn coordinate_permutation_preserves_algebra_and_pair_structure() {
    for identity_spec in smoke_specs()
        .into_iter()
        .filter(|spec| spec.representation == Representation::Identity)
    {
        let permuted_spec = FamilySpec {
            representation: Representation::CoordinatePermutation,
            ..identity_spec
        };
        let identity = generate(identity_spec).unwrap();
        let permuted = generate(permuted_spec).unwrap();
        let map = &permuted.evaluator.coordinate_permutation;

        assert_eq!(identity.public.support.len(), permuted.public.support.len());
        for (left, right) in identity.public.support.iter().zip(&permuted.public.support) {
            assert_eq!(permute(left.input, map), right.input);
            assert_eq!(left.output, right.output);
        }
        for (left, right) in identity
            .public
            .query_inputs
            .iter()
            .zip(&permuted.public.query_inputs)
        {
            assert_eq!(permute(*left, map), *right);
        }
        assert_eq!(
            identity.evaluator.query_labels,
            permuted.evaluator.query_labels
        );

        let left_history =
            PublicHistory::new(identity.public.dimension, identity.public.support.clone()).unwrap();
        let right_history =
            PublicHistory::new(permuted.public.dimension, permuted.public.support.clone()).unwrap();
        assert_eq!(
            left_history.solution_space().compatible_rules,
            right_history.solution_space().compatible_rules
        );
        for (left, right) in identity
            .public
            .query_inputs
            .iter()
            .zip(&permuted.public.query_inputs)
        {
            assert_eq!(
                left_history.prediction_counts(*left).unwrap(),
                right_history.prediction_counts(*right).unwrap()
            );
        }
    }
}

fn permute(value: u64, old_to_new: &[u8]) -> u64 {
    old_to_new
        .iter()
        .enumerate()
        .filter(|(old, _)| value & (1_u64 << *old) != 0)
        .fold(0_u64, |acc, (_, new)| acc | (1_u64 << *new))
}
