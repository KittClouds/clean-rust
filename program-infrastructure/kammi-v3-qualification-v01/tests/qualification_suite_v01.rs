use kammi_v3_qualification_v01::run_full_qualification_v01;

#[test]
fn phase_1_5_full_qualification_and_failure_injection_suite() {
    let bundle = run_full_qualification_v01().expect("run qualification v01");
    assert_eq!(bundle.matrix.disposition, "PHASE_1_5_QUALIFIED_AND_FROZEN");
    assert_eq!(bundle.matrix.total_cases, 28);
    assert_eq!(bundle.matrix.passed_cases, 28);
    assert!(bundle.interop.all_passed);
    assert_eq!(bundle.failures.total_injections, 10);
    assert_eq!(bundle.failures.passed_injections, 10);
    assert!(bundle.failures.all_passed);
}
