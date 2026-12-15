use greenfield_gf0_a::api::{
    BlockedReason, CandidateId, CandidateMenu, InputError, LegacyAction, ObserverAction,
    TerminalEvidence, TypedAction, UnknownReason,
};
use greenfield_gf0_a::compose::{gf_c0_legacy, gf_c0_legacy_q_first, gf_c0_typed};
use greenfield_gf0_a::reference::{reference_legacy, reference_typed};

static IDS: [CandidateId; 2] = [CandidateId(1), CandidateId(2)];

fn menu() -> CandidateMenu<'static> {
    CandidateMenu::new(&IDS).expect("test menu is unique")
}

fn action_domain() -> [ObserverAction; 5] {
    [
        ObserverAction::Select(CandidateId(1)),
        ObserverAction::Select(CandidateId(2)),
        ObserverAction::Select(CandidateId(99)),
        ObserverAction::Stop,
        ObserverAction::Unavailable,
    ]
}

fn well_formed_action_domain() -> [ObserverAction; 4] {
    [
        ObserverAction::Select(CandidateId(1)),
        ObserverAction::Select(CandidateId(2)),
        ObserverAction::Stop,
        ObserverAction::Unavailable,
    ]
}

fn evidence_domain() -> [TerminalEvidence; 4] {
    [
        TerminalEvidence::Unobserved,
        TerminalEvidence::GoalReached,
        TerminalEvidence::NoApplicableContinuation,
        TerminalEvidence::Unavailable,
    ]
}

#[test]
fn exhaustive_finite_domain_matches_independent_reference() {
    let mut cases = 0_u32;
    for q in action_domain() {
        for n in action_domain() {
            assert_eq!(gf_c0_legacy(q, n, menu()), reference_legacy(q, n, menu()));
            for terminal in evidence_domain() {
                assert_eq!(
                    gf_c0_typed(q, n, terminal, menu()),
                    reference_typed(q, n, terminal, menu()),
                    "q={q:?}, n={n:?}, terminal={terminal:?}"
                );
                cases += 1;
            }
        }
    }
    assert_eq!(cases, 100);
}

#[test]
fn q_first_legacy_is_equivalent_and_short_circuits_only_when_allowed() {
    let mut cases = 0_u32;
    for q in well_formed_action_domain() {
        for n in well_formed_action_domain() {
            let mut called = false;
            let short = gf_c0_legacy_q_first(
                q,
                || {
                    called = true;
                    n
                },
                menu(),
            );
            let full = gf_c0_legacy(q, n, menu());
            assert_eq!(short, full);
            let q_selects_valid = matches!(
                q,
                ObserverAction::Select(CandidateId(id)) if id == 1 || id == 2
            );
            assert_eq!(called, q_selects_valid);
            cases += 1;
        }
    }
    assert_eq!(cases, 16);
}

#[test]
fn q_first_rejects_invalid_q_before_observing_n() {
    let mut called = false;
    let result = gf_c0_legacy_q_first(
        ObserverAction::Select(CandidateId(99)),
        || {
            called = true;
            ObserverAction::Select(CandidateId(1))
        },
        menu(),
    );
    assert_eq!(
        result,
        Err(InputError::SelectedCandidateOutsideMenu(CandidateId(99)))
    );
    assert!(!called);
}

#[test]
fn typed_and_legacy_compositions_are_observer_symmetric() {
    for q in action_domain() {
        for n in action_domain() {
            assert_eq!(gf_c0_legacy(q, n, menu()), gf_c0_legacy(n, q, menu()));
            for terminal in evidence_domain() {
                assert_eq!(
                    gf_c0_typed(q, n, terminal, menu()),
                    gf_c0_typed(n, q, terminal, menu())
                );
            }
        }
    }
}

#[test]
fn candidate_renaming_preserves_status_and_renames_only_selected_output() {
    let old_ids = [CandidateId(1), CandidateId(2)];
    let new_ids = [CandidateId(101), CandidateId(202)];
    let old_menu = CandidateMenu::new(&old_ids).unwrap();
    let new_menu = CandidateMenu::new(&new_ids).unwrap();
    for terminal in evidence_domain() {
        for (old, new) in [
            (CandidateId(1), CandidateId(101)),
            (CandidateId(2), CandidateId(202)),
        ] {
            let old_result = gf_c0_typed(
                ObserverAction::Select(old),
                ObserverAction::Select(old),
                terminal,
                old_menu,
            )
            .unwrap();
            let expected = match old_result {
                TypedAction::Continue(_) => TypedAction::Continue(new),
                other => other,
            };
            assert_eq!(
                gf_c0_typed(
                    ObserverAction::Select(new),
                    ObserverAction::Select(new),
                    terminal,
                    new_menu,
                )
                .unwrap(),
                expected
            );
        }
    }
}

#[test]
fn menu_order_and_unused_candidates_do_not_change_identity_based_composition() {
    let reordered_ids = [CandidateId(2), CandidateId(1)];
    let extended_ids = [CandidateId(1), CandidateId(2), CandidateId(3)];
    let reordered = CandidateMenu::new(&reordered_ids).unwrap();
    let extended = CandidateMenu::new(&extended_ids).unwrap();
    let original = gf_c0_typed(
        ObserverAction::Select(CandidateId(2)),
        ObserverAction::Select(CandidateId(2)),
        TerminalEvidence::Unobserved,
        menu(),
    );
    assert_eq!(
        original,
        gf_c0_typed(
            ObserverAction::Select(CandidateId(2)),
            ObserverAction::Select(CandidateId(2)),
            TerminalEvidence::Unobserved,
            reordered
        )
    );
    assert_eq!(
        original,
        gf_c0_typed(
            ObserverAction::Select(CandidateId(2)),
            ObserverAction::Select(CandidateId(2)),
            TerminalEvidence::Unobserved,
            extended
        )
    );
}

#[test]
fn stop_is_not_completion_without_an_independent_goal_witness() {
    assert_eq!(
        gf_c0_typed(
            ObserverAction::Stop,
            ObserverAction::Stop,
            TerminalEvidence::Unobserved,
            menu()
        ),
        Ok(TypedAction::Unknown(
            UnknownReason::StopWithoutTerminalEvidence
        ))
    );
    assert_eq!(
        gf_c0_typed(
            ObserverAction::Stop,
            ObserverAction::Stop,
            TerminalEvidence::GoalReached,
            menu()
        ),
        Ok(TypedAction::Complete)
    );
    assert_eq!(
        gf_c0_typed(
            ObserverAction::Stop,
            ObserverAction::Stop,
            TerminalEvidence::NoApplicableContinuation,
            menu()
        ),
        Ok(TypedAction::Blocked(
            BlockedReason::NoApplicableContinuation
        ))
    );
}

#[test]
fn unavailable_inputs_are_blocked_and_explicit_terminal_evidence_takes_precedence() {
    assert_eq!(
        gf_c0_typed(
            ObserverAction::Unavailable,
            ObserverAction::Select(CandidateId(1)),
            TerminalEvidence::Unobserved,
            menu()
        ),
        Ok(TypedAction::Blocked(BlockedReason::ObserverUnavailable))
    );
    assert_eq!(
        gf_c0_typed(
            ObserverAction::Unavailable,
            ObserverAction::Stop,
            TerminalEvidence::Unavailable,
            menu()
        ),
        Ok(TypedAction::Blocked(
            BlockedReason::TerminalEvidenceUnavailable
        ))
    );
    assert_eq!(
        gf_c0_typed(
            ObserverAction::Unavailable,
            ObserverAction::Select(CandidateId(1)),
            TerminalEvidence::GoalReached,
            menu()
        ),
        Ok(TypedAction::Complete)
    );
}

#[test]
fn invalid_candidate_and_duplicate_menu_id_are_rejected() {
    assert_eq!(
        gf_c0_legacy(
            ObserverAction::Select(CandidateId(99)),
            ObserverAction::Select(CandidateId(99)),
            menu()
        ),
        Err(InputError::SelectedCandidateOutsideMenu(CandidateId(99)))
    );
    assert_eq!(
        CandidateMenu::new(&[CandidateId(1), CandidateId(1)]).map(|_| ()),
        Err(InputError::DuplicateCandidateId(CandidateId(1)))
    );
}

#[test]
fn legacy_stop_remains_a_binary_compatibility_action() {
    assert_eq!(
        gf_c0_legacy(ObserverAction::Stop, ObserverAction::Stop, menu()),
        Ok(LegacyAction::Stop)
    );
    assert_eq!(
        gf_c0_legacy(
            ObserverAction::Select(CandidateId(1)),
            ObserverAction::Select(CandidateId(2)),
            menu()
        ),
        Ok(LegacyAction::Stop)
    );
}
