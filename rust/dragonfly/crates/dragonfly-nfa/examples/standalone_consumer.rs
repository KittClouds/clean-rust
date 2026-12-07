//! Standalone consumer: typed patterns, compiled once, scanned over prepared tokens.
//!
//! Run with `cargo run -p dragonfly-nfa --example standalone_consumer`.
//! The expected matches below were calculated by hand before the run.

use dragonfly_nfa::{
    Boundary, CompileError, CompileLimits, Limit, Matches, Pattern, PreparedInput, Program, Region,
    Rule, ScanLimits, Scratch, Status, Token,
};

// Consumer-chosen token identifiers.
const DAY: u32 = 1;
const DASH: u32 = 2;
const TIME: u32 = 3;
const TO: u32 = 9;

fn main() {
    // Five structural rules over the same prepared tokens.
    let rules = [
        // Alternative: "day dash day" with the two days captured separately.
        Rule::new(
            1,
            Pattern::seq(vec![
                Pattern::capture(0, Pattern::literal(DAY)),
                Pattern::literal(DASH),
                Pattern::capture(1, Pattern::literal(DAY)),
            ]),
        ),
        // Bounded gap: a time, up to two arbitrary tokens, then "to".
        Rule::new(
            2,
            Pattern::seq(vec![
                Pattern::literal(TIME),
                Pattern::gap(0, 2),
                Pattern::literal(TO),
            ]),
        ),
        // Alternation over two token identifiers.
        Rule::new(
            3,
            Pattern::alt(vec![Pattern::literal(TIME), Pattern::literal(TO)]),
        ),
        // Bounded repetition: one or two days in a row.
        Rule::new(4, Pattern::repeat(Pattern::literal(DAY), 1, 2)),
        // Zero-width region-end assertion: "to" closing its region.
        Rule::new(
            5,
            Pattern::seq(vec![
                Pattern::literal(TO),
                Pattern::boundary(Boundary::RegionEnd),
            ]),
        ),
    ];
    let program = Program::compile(&rules, &CompileLimits::default()).expect("within the envelope");
    println!(
        "compiled {} rules into {} instructions ({} bytes)",
        program.rule_count(),
        program.instruction_count(),
        program.packed_bytes()
    );

    // Two regions: "1-2" then "3" as a day, and "time 4 to" plus an extra "to".
    let tokens = [
        Token {
            id: DAY,
            start: 0,
            end: 2,
            classes: 0,
        },
        Token {
            id: DASH,
            start: 2,
            end: 3,
            classes: 0,
        },
        Token {
            id: DAY,
            start: 3,
            end: 5,
            classes: 0,
        },
        Token {
            id: TIME,
            start: 6,
            end: 8,
            classes: 0,
        },
        Token {
            id: DASH,
            start: 8,
            end: 9,
            classes: 0,
        },
        Token {
            id: TO,
            start: 10,
            end: 11,
            classes: 0,
        },
    ];
    let regions = [Region { first: 0, end: 3 }, Region { first: 3, end: 6 }];
    let input = PreparedInput {
        tokens: &tokens,
        regions: &regions,
        normalization: 2,
        generation: 7,
    };

    let mut scratch = Scratch::new();
    let mut out = Matches::new();
    program
        .scan(&input, &mut scratch, &ScanLimits::default(), &mut out)
        .expect("valid input");

    let lines: Vec<String> = out
        .iter()
        .map(|m| {
            format!(
                "rule {} region {} tokens [{}, {}) bytes [{}, {})",
                m.rule.0, m.region, m.token_start, m.token_end, m.byte_start, m.byte_end
            )
        })
        .collect();
    for line in &lines {
        println!("{line}");
    }
    assert_eq!(out.status(), Status::Complete);
    assert_eq!(out.normalization(), 2);
    assert_eq!(out.generation(), 7);

    // Hand calculation, in contract order (token start, token end, rule).
    assert_eq!(
        lines,
        vec![
            "rule 4 region 0 tokens [0, 1) bytes [0, 2)".to_string(),
            "rule 1 region 0 tokens [0, 3) bytes [0, 5)".to_string(),
            "rule 4 region 0 tokens [2, 3) bytes [3, 5)".to_string(),
            "rule 3 region 1 tokens [3, 4) bytes [6, 8)".to_string(),
            "rule 2 region 1 tokens [3, 6) bytes [6, 11)".to_string(),
            "rule 3 region 1 tokens [5, 6) bytes [10, 11)".to_string(),
            "rule 5 region 1 tokens [5, 6) bytes [10, 11)".to_string(),
        ]
    );

    // Captures: rule 1 keeps both day spans, in its own slot order.
    let day_range = out.iter().find(|m| m.rule.0 == 1).expect("rule 1 matched");
    assert_eq!(day_range.captures.len(), 2);
    println!(
        "rule 1 captures: {:?} and {:?}",
        day_range.captures[0], day_range.captures[1]
    );

    // Explicit completion: a consumer that caps materialized matches sees an incomplete status.
    let capped = ScanLimits {
        max_matches: 2,
        ..ScanLimits::default()
    };
    program
        .scan(&input, &mut scratch, &capped, &mut out)
        .expect("valid input");
    assert_eq!(out.status(), Status::Incomplete(Limit::Matches));
    assert_eq!(out.len(), 2);
    println!(
        "capped scan is explicitly incomplete: {:?} with {} matches kept",
        out.status(),
        out.len()
    );

    // Typed refusal: an unsupported rule is refused, never silently dropped.
    let refused = Program::compile(
        &[Rule::new(
            9,
            Pattern::seq(vec![Pattern::optional(Pattern::literal(DAY))]),
        )],
        &CompileLimits::default(),
    );
    assert!(matches!(refused, Err(CompileError::NullableRule(_))));
    println!("nullable rule refused: {:?}", refused.expect_err("refused"));
}
