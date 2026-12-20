//! Bad domain members and bad STATE contexts are operation errors (packet 1.2, 2.1, 6.3, 12.7).
use grimoire_k0::fixture::run_text;

fn lines_of(body: &str) -> Vec<String> {
    let text = format!("FIXTURE f\n{body}\nASK q c @0 true\n");
    let mut out = run_text(&text).unwrap_or_else(|_| panic!("format error for {body}"));
    out.pop().expect("the run continues to the final ASK");
    out
}

fn expect(body: &str, line: usize, class_code: &str) {
    assert_eq!(
        lines_of(body),
        vec![format!("f\tline:{line}\tOP_ERROR\t{class_code}")],
        "{body}"
    );
}

#[test]
fn rejections_are_reported_at_publication_and_leave_the_batch_pending() {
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
        (
            "PREDICATE P 1 r:entity r:u64".to_string(),
            "RegistryRejected\tDUPLICATE_ROLE",
        ),
        (
            "DOMAIN c D u64 complete u64:1 u64:1".to_string(),
            "RegistryRejected\tDUPLICATE_MEMBER",
        ),
        (
            "PREDICATE P 1 r:u64\nPREDICATE P 1 r:str".to_string(),
            "RegistryRejected\tCONFLICTING_DEFINITION",
        ),
    ];
    for (declaration, want) in cases {
        let line = 2 + declaration.lines().count();
        expect(&format!("{declaration}\nPUBLISH"), line, want);
        let again = lines_of(&format!("{declaration}\nPUBLISH\nPUBLISH"));
        assert_eq!(again.len(), 2, "batch stays pending: {declaration}");
    }
}

#[test]
fn malformed_identifiers_are_reported_on_the_declaration() {
    for declaration in [
        "ENTITY b!",
        "CONCEPT b!",
        "PREDICATE b! 1 r:entity",
        "PREDICATE P 1 b!:entity",
        "PREDICATE P 01 r:entity",
        "DOMAIN c! D entity complete",
        "DOMAIN c d! entity complete",
        "STATE c!",
    ] {
        expect(declaration, 2, "InvalidExpression\tBAD_IDENTIFIER");
    }
}

#[test]
fn malformed_query_identifier_is_an_operation_error() {
    let out = run_text("FIXTURE f\nASK q! c @0 true\n").expect("not a format error");
    assert_eq!(
        out,
        vec!["f\tq!\tOP_ERROR\tInvalidExpression\tBAD_IDENTIFIER".to_string()]
    );
}

#[test]
fn fixture_identifier_problems_are_format_errors() {
    for text in [
        "FIXTURE a\nPUBLISH\nFIXTURE a\n",
        "FIXTURE b!\nPUBLISH\n",
        "# nothing\n",
    ] {
        assert!(run_text(text).is_err(), "{text}");
    }
}

#[test]
fn unsigned_decimals_are_not_bounded_by_the_host_integer() {
    let big = "99999999999999999999999";
    let text = format!(
        "FIXTURE f\nPREDICATE P {big} \nPUBLISH\nASK a c @01 budget=05 true\nASK b c @{big} true\nASK d c @1 budget={big} true\nASK e c @1 (rel P@{big})\n"
    );
    let out = run_text(&text).expect("not a format error");
    assert!(
        out[0].starts_with("f\ta\tASK\tCOMPLETE\tSUPPORTED"),
        "{out:?}"
    );
    assert_eq!(out[1], "f\tb\tOP_ERROR\tGenerationMismatch\t");
    assert_eq!(out[2], "f\td\tOP_ERROR\tResourceLimit\tSTEPS");
    assert!(
        out[3].starts_with("f\te\tASK\tCOMPLETE\tUNKNOWN"),
        "{out:?}"
    );
    assert!(run_text("FIXTURE f\nPREDICATE P 1 :entity\n").is_err());
}
