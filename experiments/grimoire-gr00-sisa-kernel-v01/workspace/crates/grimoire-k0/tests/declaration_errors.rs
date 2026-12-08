//! Bad domain members and bad STATE contexts are operation errors (packet 1.2, 2.1, 6.3, 12.7).
use grimoire_k0::fixture::run_text;

fn error_of(statement: &str) -> String {
    let text = format!("FIXTURE f\n{statement}\nASK q c @0 true\n");
    let out = run_text(&text).unwrap_or_else(|_| panic!("format error for {statement}"));
    assert_eq!(out.len(), 2, "run continues after {statement}: {out:?}");
    out[0].clone()
}

#[test]
fn bad_domain_members_are_operation_errors() {
    let long_id = "a".repeat(65);
    let long_str = "61".repeat(257);
    let cases = [
        (
            "DOMAIN c D u64 complete i64:1".to_string(),
            "RegistryRejected\tMEMBER_TYPE",
        ),
        (
            "DOMAIN c D u64 complete 1".to_string(),
            "RegistryRejected\tMEMBER_TYPE",
        ),
        (
            "DOMAIN c D u64 complete u64:01".to_string(),
            "InvalidExpression\tBAD_LITERAL",
        ),
        (
            "DOMAIN c D str complete str:ff".to_string(),
            "InvalidExpression\tBAD_UTF8",
        ),
        (
            format!("DOMAIN c D str complete str:{long_str}"),
            "ResourceLimit\tLITERAL",
        ),
        (
            "DOMAIN c D entity complete b!".to_string(),
            "InvalidExpression\tBAD_IDENTIFIER",
        ),
        (
            format!("DOMAIN c D entity complete {long_id}"),
            "ResourceLimit\tIDENTIFIER",
        ),
        ("STATE c!".to_string(), "InvalidExpression\tBAD_IDENTIFIER"),
    ];
    for (statement, want) in cases {
        assert_eq!(
            error_of(&statement),
            format!("f\tline:2\tOP_ERROR\t{want}"),
            "{statement}"
        );
    }
}

#[test]
fn duplicate_fixture_identifier_is_a_format_error() {
    assert!(run_text("FIXTURE a\nPUBLISH\nFIXTURE a\n").is_err());
}
