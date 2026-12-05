use bank08_curriculum_factory::{generate, smoke_specs};
use bank08_exact_algebra::Example;
use bank08_operational_worlds::{
    choose_route, empty_public_task, render_family, smoke_matrix, RouteDecision, RouteQuery,
    WorldError,
};

#[test]
fn operational_projection_preserves_query_truth_without_exposing_it_to_reader() {
    let identifiable_spec = *smoke_specs()
        .iter()
        .find(|spec| spec.target_rank == spec.dimension)
        .expect("full-rank reference family");
    let family = generate(identifiable_spec).expect("factory family");
    let projected = render_family(family).expect("operational projection");
    let mut checked = 0;
    for (index, expected) in projected.evaluator.correct_destinations.iter().enumerate() {
        if let RouteDecision::Choose { destination } =
            choose_route(&projected.public, index).expect("route decision")
        {
            assert_eq!(destination, *expected);
            checked += 1;
        }
    }
    assert!(checked > 0);
}

#[test]
fn no_support_does_not_invent_a_route() {
    let query = RouteQuery {
        location_feature: 0b01,
        left_destination: 11,
        right_destination: 12,
    };
    let task = empty_public_task(2, query);
    assert!(matches!(
        choose_route(&task, 0),
        Ok(RouteDecision::Unknown { .. })
    ));
}

#[test]
fn acquired_transition_can_make_a_new_location_identifiable() {
    let support = vec![
        Example {
            input: 0b01,
            output: true,
        },
        Example {
            input: 0b10,
            output: false,
        },
    ];
    let family = generate(smoke_specs()[0]).expect("base factory family");
    let mut projected = render_family(family).expect("projected family");
    projected.public.dimension = 2;
    projected.public.transition_history = support
        .into_iter()
        .map(|example| bank08_operational_worlds::TransitionObservation {
            location_feature: example.input,
            selected_exit: example.output,
        })
        .collect();
    projected.public.route_queries = vec![RouteQuery {
        location_feature: 0b11,
        left_destination: 21,
        right_destination: 22,
    }];
    assert_eq!(
        choose_route(&projected.public, 0),
        Ok(RouteDecision::Choose { destination: 22 })
    );
}

#[test]
fn all_factory_families_form_consistent_operational_smoke() {
    let summary = smoke_matrix().expect("operational matrix");
    assert_eq!(summary.families, 48);
    assert_eq!(summary.queries, 1_152);
    assert!(summary.is_consistent());
    assert_eq!(summary.incorrect, 0);
}

#[test]
fn reader_reports_bad_query_index() {
    let task = empty_public_task(
        1,
        RouteQuery {
            location_feature: 0,
            left_destination: 1,
            right_destination: 2,
        },
    );
    assert_eq!(choose_route(&task, 1), Err(WorldError::InvalidQueryIndex));
}
