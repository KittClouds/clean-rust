use abyss_gf05r_lab::lifecycle::run_lifecycle;
use std::path::Path;

#[test]
fn process_publication_recovery_reclamation_and_disclosure_gates() {
    let binary = Path::new(env!("CARGO_BIN_EXE_gf05r_fault_child"));
    let receipt = run_lifecycle(binary, 12).unwrap();
    assert_eq!(receipt.single_winner_races, 12);
    assert_eq!(receipt.crash_stages.len(), 6);
    assert!(receipt
        .crash_stages
        .iter()
        .all(|stage| stage.valid_generation_only));
    assert!(receipt.reclaim_preserved_history_pin_and_restore);
    assert!(receipt.corruption_fails_closed);
}
