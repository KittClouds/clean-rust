//! Verification suite (test only): hand-calculated fixtures, oracle parity,
//! randomized parity, compiler and scan refusals, explicit completion,
//! determinism, concurrency and fault sensitivity.

use crate::error::{CompileError, ScanError};
use crate::exec::{Fault, Scratch};
use crate::input::{PreparedInput, Region, Token};
use crate::limits::{CompileLimits, ScanLimits};
use crate::matches::{Limit, Matches, Status};
use crate::oracle::{self, Tuple};
use crate::pattern::{Boundary, Pattern, Rule, RuleId};
use crate::program::Program;
use std::collections::BTreeSet;

type Cap = Option<(u32, u32, u32, u32)>;

/// Hand-calculated capture for the fixture layout: token `i` spans bytes `[3i, 3i+2)`.
fn cap(start: u32, end: u32) -> Cap {
    let byte_start = 3 * start;
    if start < end {
        Some((start, end, byte_start, 3 * (end - 1) + 2))
    } else {
        Some((start, end, byte_start, byte_start))
    }
}

/// Hand-calculated tuple for the fixture layout.
fn expect(rule: u32, region: u32, start: u32, end: u32, captures: Vec<Cap>) -> Tuple {
    Tuple {
        rule,
        region,
        token_start: start,
        token_end: end,
        byte_start: 3 * start,
        byte_end: 3 * (end - 1) + 2,
        captures,
    }
}

/// Consecutive tokens; token `i` spans bytes `[3i, 3i+2)`.
fn toks(ids: &[u32]) -> Vec<Token> {
    ids.iter()
        .enumerate()
        .map(|(i, &id)| Token {
            id,
            start: 3 * i as u32,
            end: 3 * i as u32 + 2,
            classes: 0,
        })
        .collect()
}

fn one_region(count: usize) -> Vec<Region> {
    vec![Region {
        first: 0,
        end: count as u32,
    }]
}

fn lit(id: u32) -> Pattern {
    Pattern::literal(id)
}

fn compile(rules: &[Rule]) -> Program {
    Program::compile(rules, &CompileLimits::default()).expect("fixture compiles")
}

fn scan_with(
    program: &Program,
    input: &PreparedInput<'_>,
    fault: Fault,
    limits: &ScanLimits,
) -> Matches {
    let mut scratch = Scratch::new();
    scratch.fault = fault;
    let mut out = Matches::new();
    program
        .scan(input, &mut scratch, limits, &mut out)
        .expect("valid input");
    out
}

fn engine_tuples(out: &Matches) -> BTreeSet<Tuple> {
    out.iter()
        .map(|m| Tuple {
            rule: m.rule.0,
            region: m.region,
            token_start: m.token_start,
            token_end: m.token_end,
            byte_start: m.byte_start,
            byte_end: m.byte_end,
            captures: m
                .captures
                .iter()
                .map(|c| c.map(|c| (c.token_start, c.token_end, c.byte_start, c.byte_end)))
                .collect(),
        })
        .collect()
}

/// Output is in the contract order: token start, token end, rule, captures.
fn assert_ordered(out: &Matches) {
    let views: Vec<_> = out.iter().collect();
    for pair in views.windows(2) {
        let left = (
            pair[0].token_start,
            pair[0].token_end,
            pair[0].rule,
            pair[0].captures,
        );
        let right = (
            pair[1].token_start,
            pair[1].token_end,
            pair[1].rule,
            pair[1].captures,
        );
        assert!(
            left < right,
            "matches out of contract order: {left:?} then {right:?}"
        );
    }
}

/// Engine agrees exactly with the oracle on complete tuples, and the scan is complete.
fn check(rules: &[Rule], tokens: &[Token], regions: &[Region]) -> BTreeSet<Tuple> {
    let program = compile(rules);
    let input = PreparedInput {
        tokens,
        regions,
        normalization: 1,
        generation: 1,
    };
    let out = scan_with(&program, &input, Fault::None, &ScanLimits::default());
    assert_eq!(out.status(), Status::Complete);
    assert_ordered(&out);
    let engine = engine_tuples(&out);
    let reference = oracle::enumerate(rules, tokens, regions);
    assert_eq!(
        engine, reference,
        "engine disagrees with the independent oracle"
    );
    engine
}

fn assert_fixture(rules: &[Rule], tokens: &[Token], regions: &[Region], expected: Vec<Tuple>) {
    let got = check(rules, tokens, regions);
    let want: BTreeSet<Tuple> = expected.into_iter().collect();
    assert_eq!(got, want, "fixture differs from the hand calculation");
}

fn compile_refusal(rules: Vec<Rule>) -> CompileError {
    Program::compile(&rules, &CompileLimits::default()).expect_err("expected a refusal")
}

// ---------------------------------------------------------------------------
// Hand-calculated fixtures (checked against both the engine and the oracle).
// ---------------------------------------------------------------------------

#[test]
fn fixture_exact_sequence_overlaps() {
    // Seq[1,1] over 1 1 1: starts 0 and 1 overlap.
    assert_fixture(
        &[Rule::new(1, Pattern::seq(vec![lit(1), lit(1)]))],
        &toks(&[1, 1, 1]),
        &one_region(3),
        vec![expect(1, 0, 0, 2, vec![]), expect(1, 0, 1, 3, vec![])],
    );
}

#[test]
fn fixture_alternatives() {
    assert_fixture(
        &[Rule::new(2, Pattern::alt(vec![lit(1), lit(2)]))],
        &toks(&[1, 2, 3]),
        &one_region(3),
        vec![expect(2, 0, 0, 1, vec![]), expect(2, 0, 1, 2, vec![])],
    );
}

#[test]
fn fixture_optional_element() {
    let rule = Rule::new(
        3,
        Pattern::seq(vec![lit(1), Pattern::optional(lit(2)), lit(3)]),
    );
    assert_fixture(
        std::slice::from_ref(&rule),
        &toks(&[1, 3]),
        &one_region(2),
        vec![expect(3, 0, 0, 2, vec![])],
    );
    assert_fixture(
        std::slice::from_ref(&rule),
        &toks(&[1, 2, 3]),
        &one_region(3),
        vec![expect(3, 0, 0, 3, vec![])],
    );
}

#[test]
fn fixture_repetition_bounds() {
    // Repeat(1, 2, 3) over 1 1 1 1: starts 0 and 1 take two or three; start 2 takes two.
    assert_fixture(
        &[Rule::new(
            4,
            Pattern::seq(vec![Pattern::repeat(lit(1), 2, 3)]),
        )],
        &toks(&[1, 1, 1, 1]),
        &one_region(4),
        vec![
            expect(4, 0, 0, 2, vec![]),
            expect(4, 0, 0, 3, vec![]),
            expect(4, 0, 1, 3, vec![]),
            expect(4, 0, 1, 4, vec![]),
            expect(4, 0, 2, 4, vec![]),
        ],
    );
}

#[test]
fn fixture_zero_width_optional_boundary_deduplicates() {
    // Opt(RegionStart) then 1: the two derivations at start 0 are identical and merge.
    let rule = Rule::new(
        5,
        Pattern::seq(vec![
            Pattern::optional(Pattern::boundary(Boundary::RegionStart)),
            lit(1),
        ]),
    );
    assert_fixture(
        std::slice::from_ref(&rule),
        &toks(&[1]),
        &one_region(1),
        vec![expect(5, 0, 0, 1, vec![])],
    );
    assert_fixture(
        std::slice::from_ref(&rule),
        &toks(&[1, 1]),
        &one_region(2),
        vec![expect(5, 0, 0, 1, vec![]), expect(5, 0, 1, 2, vec![])],
    );
}

#[test]
fn fixture_bounded_gap() {
    // 1, gap of at most two, then 2: only the gap of two reaches the 2 at token 3.
    let rule = Rule::new(6, Pattern::seq(vec![lit(1), Pattern::gap(0, 2), lit(2)]));
    assert_fixture(
        std::slice::from_ref(&rule),
        &toks(&[1, 3, 3, 2, 2]),
        &one_region(5),
        vec![expect(6, 0, 0, 4, vec![])],
    );
}

#[test]
fn fixture_nested_captures() {
    // Cap0 over [1 2], inside it Cap1 over [2]; then 3.
    let rule = Rule::new(
        7,
        Pattern::seq(vec![
            Pattern::capture(0, Pattern::seq(vec![lit(1), Pattern::capture(1, lit(2))])),
            lit(3),
        ]),
    );
    assert_fixture(
        std::slice::from_ref(&rule),
        &toks(&[1, 2, 3]),
        &one_region(3),
        vec![expect(7, 0, 0, 3, vec![cap(0, 2), cap(1, 2)])],
    );
}

#[test]
fn fixture_repeated_capture_keeps_last_occurrence() {
    let rule = Rule::new(8, Pattern::repeat(Pattern::capture(0, lit(1)), 2, 2));
    assert_fixture(
        std::slice::from_ref(&rule),
        &toks(&[1, 1]),
        &one_region(2),
        vec![expect(8, 0, 0, 2, vec![cap(1, 2)])],
    );
}

#[test]
fn fixture_empty_capture_is_a_zero_width_point() {
    // Cap0(Opt(1)) consumes nothing at position 0; the match is [0,1) with an empty capture.
    let rule = Rule::new(
        9,
        Pattern::seq(vec![Pattern::capture(0, Pattern::optional(lit(1))), lit(2)]),
    );
    assert_fixture(
        std::slice::from_ref(&rule),
        &toks(&[2]),
        &one_region(1),
        vec![expect(9, 0, 0, 1, vec![cap(0, 0)])],
    );
}

#[test]
fn fixture_ambiguous_captures_are_not_merged() {
    // Two derivations share the interval [0,1) and differ only in captures; both are kept.
    let rule = Rule::new(
        10,
        Pattern::alt(vec![
            Pattern::capture(0, lit(1)),
            Pattern::capture(1, lit(1)),
        ]),
    );
    assert_fixture(
        std::slice::from_ref(&rule),
        &toks(&[1, 1]),
        &one_region(2),
        vec![
            expect(10, 0, 0, 1, vec![cap(0, 1), None]),
            expect(10, 0, 0, 1, vec![None, cap(0, 1)]),
            expect(10, 0, 1, 2, vec![cap(1, 2), None]),
            expect(10, 0, 1, 2, vec![None, cap(1, 2)]),
        ],
    );
}

#[test]
fn fixture_rules_sharing_an_interval_are_both_reported() {
    let rules = [
        Rule::new(11, Pattern::seq(vec![lit(1)])),
        Rule::new(12, Pattern::seq(vec![lit(1)])),
    ];
    assert_fixture(
        &rules,
        &toks(&[1]),
        &one_region(1),
        vec![expect(11, 0, 0, 1, vec![]), expect(12, 0, 0, 1, vec![])],
    );
}

#[test]
fn fixture_matches_never_cross_regions() {
    let rule = Rule::new(13, Pattern::seq(vec![lit(1), lit(2)]));
    let regions = [Region { first: 0, end: 1 }, Region { first: 1, end: 2 }];
    assert_fixture(
        std::slice::from_ref(&rule),
        &toks(&[1, 2]),
        &regions,
        vec![],
    );
}

#[test]
fn fixture_region_end_assertion() {
    let rule = Rule::new(
        14,
        Pattern::seq(vec![lit(1), Pattern::boundary(Boundary::RegionEnd)]),
    );
    assert_fixture(
        std::slice::from_ref(&rule),
        &toks(&[1, 1]),
        &one_region(2),
        vec![expect(14, 0, 1, 2, vec![])],
    );
    let split = [Region { first: 0, end: 1 }, Region { first: 1, end: 2 }];
    assert_fixture(
        std::slice::from_ref(&rule),
        &toks(&[1, 1]),
        &split,
        vec![expect(14, 0, 0, 1, vec![]), expect(14, 1, 1, 2, vec![])],
    );
}

#[test]
fn fixture_region_start_assertion_per_region() {
    let rule = Rule::new(
        17,
        Pattern::seq(vec![Pattern::boundary(Boundary::RegionStart), lit(1)]),
    );
    let split = [Region { first: 0, end: 1 }, Region { first: 1, end: 2 }];
    assert_fixture(
        std::slice::from_ref(&rule),
        &toks(&[1, 1]),
        &split,
        vec![expect(17, 0, 0, 1, vec![]), expect(17, 1, 1, 2, vec![])],
    );
}

#[test]
fn fixture_utf8_byte_intervals() {
    // A two-byte token followed by a one-byte token: the match spans bytes [0, 3).
    let tokens = [
        Token {
            id: 1,
            start: 0,
            end: 2,
            classes: 0,
        },
        Token {
            id: 2,
            start: 2,
            end: 3,
            classes: 0,
        },
    ];
    let rule = Rule::new(15, Pattern::seq(vec![lit(1), lit(2)]));
    let expected = Tuple {
        rule: 15,
        region: 0,
        token_start: 0,
        token_end: 2,
        byte_start: 0,
        byte_end: 3,
        captures: vec![],
    };
    assert_fixture(
        std::slice::from_ref(&rule),
        &tokens,
        &one_region(2),
        vec![expected],
    );
}

#[test]
fn fixture_class_predicates() {
    let tokens = [
        Token {
            id: 7,
            start: 0,
            end: 2,
            classes: 0b100,
        },
        Token {
            id: 8,
            start: 3,
            end: 5,
            classes: 0b010,
        },
    ];
    let rule = Rule::new(16, Pattern::seq(vec![Pattern::class(2), Pattern::class(1)]));
    assert_fixture(
        std::slice::from_ref(&rule),
        &tokens,
        &one_region(2),
        vec![expect(16, 0, 0, 2, vec![])],
    );
}

#[test]
fn fixture_empty_input() {
    let rule = Rule::new(18, lit(1));
    let out = scan_with(
        &compile(std::slice::from_ref(&rule)),
        &PreparedInput {
            tokens: &[],
            regions: &[],
            normalization: 0,
            generation: 0,
        },
        Fault::None,
        &ScanLimits::default(),
    );
    assert_eq!(out.status(), Status::Complete);
    assert!(out.is_empty());
}

// ---------------------------------------------------------------------------
// Compiler refusals.
// ---------------------------------------------------------------------------

#[test]
fn compiler_refuses_unsupported_rules() {
    let rule = |id: u32, p: Pattern| Rule::new(id, p);
    assert!(matches!(
        compile_refusal(vec![rule(1, Pattern::seq(vec![Pattern::optional(lit(1))]))]),
        CompileError::NullableRule(RuleId(1))
    ));
    assert!(matches!(
        compile_refusal(vec![rule(1, Pattern::class(64))]),
        CompileError::ClassOutOfRange { .. }
    ));
    assert!(matches!(
        compile_refusal(vec![rule(1, Pattern::capture(8, lit(1)))]),
        CompileError::CaptureOutOfRange { id: 8, .. }
    ));
    assert!(matches!(
        compile_refusal(vec![rule(
            1,
            Pattern::capture(0, Pattern::capture(0, lit(1)))
        )]),
        CompileError::NestedCapture { id: 0, .. }
    ));
    assert!(matches!(
        compile_refusal(vec![rule(1, Pattern::alt(vec![]))]),
        CompileError::EmptyAlternation(_)
    ));
    assert!(matches!(
        compile_refusal(vec![rule(1, Pattern::repeat(lit(1), 3, 2))]),
        CompileError::InvertedBounds(_)
    ));
    assert!(matches!(
        compile_refusal(vec![rule(1, Pattern::repeat(lit(1), 0, 65))]),
        CompileError::RepetitionTooLarge { count: 65, .. }
    ));
    assert!(matches!(
        compile_refusal(vec![rule(1, Pattern::seq(vec![lit(1); 65]))]),
        CompileError::MatchTooLong { length: 65, .. }
    ));
    assert!(matches!(
        compile_refusal(vec![rule(1, lit(1)), rule(1, lit(2))]),
        CompileError::DuplicateRule(RuleId(1))
    ));
    let many: Vec<Rule> = (0..257).map(|i| rule(i, lit(1))).collect();
    assert!(matches!(
        compile_refusal(many),
        CompileError::TooManyRules { count: 257, .. }
    ));
    let mut deep = lit(1);
    for _ in 0..70 {
        deep = Pattern::seq(vec![deep, lit(1)]);
    }
    assert!(matches!(
        compile_refusal(vec![rule(1, deep)]),
        CompileError::PatternTooDeep { .. }
    ));
    // Eighteen rules of 64 Alt-of-8 items exceed 16,384 instructions.
    let item = || Pattern::alt((1..=8).map(lit).collect());
    let big: Vec<Rule> = (0..18)
        .map(|i| rule(i, Pattern::seq((0..64).map(|_| item()).collect())))
        .collect();
    assert!(matches!(
        compile_refusal(big),
        CompileError::ProgramTooLarge { .. }
    ));
}

#[test]
fn compiled_program_is_small_and_packed() {
    let rules = [Rule::new(
        1,
        Pattern::seq(vec![lit(1), Pattern::gap(0, 2), lit(2)]),
    )];
    let program = compile(&rules);
    assert_eq!(program.packed_bytes(), program.instruction_count() * 12);
    assert_eq!(program.rule_count(), 1);
}

// ---------------------------------------------------------------------------
// Scan refusals and explicit completion.
// ---------------------------------------------------------------------------

fn scan_error(tokens: &[Token], regions: &[Region], limits: &ScanLimits) -> ScanError {
    let program = compile(&[Rule::new(1, lit(1))]);
    let input = PreparedInput {
        tokens,
        regions,
        normalization: 0,
        generation: 0,
    };
    let mut scratch = Scratch::new();
    let mut out = Matches::new();
    program
        .scan(&input, &mut scratch, limits, &mut out)
        .expect_err("expected a refusal")
}

#[test]
fn scan_refuses_invalid_input() {
    let one = Region { first: 0, end: 1 };
    let limits = ScanLimits::default();
    let inverted = [Token {
        id: 1,
        start: 5,
        end: 2,
        classes: 0,
    }];
    assert_eq!(
        scan_error(&inverted, &[one], &limits),
        ScanError::InvalidToken { index: 0 }
    );
    let overlapping = [
        Token {
            id: 1,
            start: 0,
            end: 4,
            classes: 0,
        },
        Token {
            id: 1,
            start: 2,
            end: 5,
            classes: 0,
        },
    ];
    assert_eq!(
        scan_error(&overlapping, &[Region { first: 0, end: 2 }], &limits),
        ScanError::TokensOutOfOrder { index: 1 }
    );
    assert_eq!(
        scan_error(&toks(&[1, 1]), &[Region { first: 0, end: 1 }], &limits),
        ScanError::RegionsNotPartition { index: 1 }
    );
    assert_eq!(
        scan_error(&toks(&[1]), &[Region { first: 0, end: 0 }], &limits),
        ScanError::RegionsNotPartition { index: 0 }
    );
    let small = ScanLimits {
        max_input_tokens: 2,
        ..ScanLimits::default()
    };
    assert!(matches!(
        scan_error(&toks(&[1, 1, 1]), &one_region(3), &small),
        ScanError::TooManyTokens { count: 3, limit: 2 }
    ));
}

#[test]
fn exhausted_limits_are_reported_explicitly() {
    // Four matches in total; the buffer keeps one and says so.
    let rule = Rule::new(
        10,
        Pattern::alt(vec![
            Pattern::capture(0, lit(1)),
            Pattern::capture(1, lit(1)),
        ]),
    );
    let program = compile(std::slice::from_ref(&rule));
    let tokens = toks(&[1, 1]);
    let regions = one_region(2);
    let input = PreparedInput {
        tokens: &tokens,
        regions: &regions,
        normalization: 0,
        generation: 0,
    };
    let out = scan_with(
        &program,
        &input,
        Fault::None,
        &ScanLimits {
            max_matches: 1,
            ..ScanLimits::default()
        },
    );
    assert_eq!(out.status(), Status::Incomplete(Limit::Matches));
    assert_eq!(out.len(), 1);

    let rule = Rule::new(4, Pattern::seq(vec![Pattern::repeat(lit(1), 2, 3)]));
    let program = compile(std::slice::from_ref(&rule));
    let tokens = toks(&[1, 1, 1, 1]);
    let regions = one_region(4);
    let input = PreparedInput {
        tokens: &tokens,
        regions: &regions,
        normalization: 0,
        generation: 0,
    };
    let out = scan_with(
        &program,
        &input,
        Fault::None,
        &ScanLimits {
            max_work: 3,
            ..ScanLimits::default()
        },
    );
    assert_eq!(out.status(), Status::Incomplete(Limit::Work));

    let rule = Rule::new(
        19,
        Pattern::alt(vec![
            Pattern::seq(vec![lit(1), lit(2)]),
            Pattern::seq(vec![lit(1), lit(3)]),
        ]),
    );
    let program = compile(std::slice::from_ref(&rule));
    let tokens = toks(&[1, 2]);
    let regions = one_region(2);
    let input = PreparedInput {
        tokens: &tokens,
        regions: &regions,
        normalization: 0,
        generation: 0,
    };
    let out = scan_with(
        &program,
        &input,
        Fault::None,
        &ScanLimits {
            max_active: 1,
            ..ScanLimits::default()
        },
    );
    assert_eq!(
        out.status(),
        Status::Incomplete(Limit::ActiveConfigurations)
    );
}

#[test]
fn scratch_and_output_reuse_is_deterministic() {
    let rules = [Rule::new(
        10,
        Pattern::alt(vec![
            Pattern::capture(0, lit(1)),
            Pattern::capture(1, lit(1)),
        ]),
    )];
    let program = compile(&rules);
    let tokens = toks(&[1, 1, 1]);
    let regions = one_region(3);
    let input = PreparedInput {
        tokens: &tokens,
        regions: &regions,
        normalization: 9,
        generation: 4,
    };
    let mut scratch = Scratch::new();
    let mut out = Matches::new();
    program
        .scan(&input, &mut scratch, &ScanLimits::default(), &mut out)
        .unwrap();
    let first = engine_tuples(&out);
    for _ in 0..3 {
        program
            .scan(&input, &mut scratch, &ScanLimits::default(), &mut out)
            .unwrap();
        assert_eq!(engine_tuples(&out), first);
        assert_eq!(out.normalization(), 9);
        assert_eq!(out.generation(), 4);
    }
}

#[test]
fn immutable_program_serves_concurrent_scans() {
    let rules = [
        Rule::new(1, Pattern::seq(vec![lit(1), Pattern::gap(0, 2), lit(2)])),
        Rule::new(
            2,
            Pattern::alt(vec![
                Pattern::capture(0, lit(1)),
                Pattern::capture(1, lit(2)),
            ]),
        ),
    ];
    let program = compile(&rules);
    let tokens = toks(&[1, 3, 2, 1, 2, 2, 1]);
    let regions = one_region(7);
    let reference = check(&rules, &tokens, &regions);
    std::thread::scope(|scope| {
        for _ in 0..4 {
            scope.spawn(|| {
                let input = PreparedInput {
                    tokens: &tokens,
                    regions: &regions,
                    normalization: 1,
                    generation: 1,
                };
                let mut scratch = Scratch::new();
                let mut out = Matches::new();
                for _ in 0..25 {
                    program
                        .scan(&input, &mut scratch, &ScanLimits::default(), &mut out)
                        .unwrap();
                    assert_eq!(engine_tuples(&out), reference);
                }
            });
        }
    });
}

// ---------------------------------------------------------------------------
// Randomized parity and fault sensitivity (deterministic, fixed seed).
// ---------------------------------------------------------------------------

struct Rng(u64);

impl Rng {
    fn next(&mut self) -> u64 {
        let mut x = self.0;
        x ^= x >> 12;
        x ^= x << 25;
        x ^= x >> 27;
        self.0 = x;
        x.wrapping_mul(0x2545_F491_4F6C_DD1D)
    }

    fn below(&mut self, bound: u64) -> u64 {
        self.next() % bound
    }
}

const SEED: u64 = 0x9E37_79B9_7F4A_7C15;

fn random_leaf(rng: &mut Rng) -> Pattern {
    match rng.below(4) {
        0 => Pattern::class(rng.below(3) as u8),
        1 => Pattern::any(),
        _ => lit(1 + rng.below(3) as u32),
    }
}

fn random_pattern(rng: &mut Rng, depth: u32, active: u8) -> Pattern {
    if depth == 0 || rng.below(3) == 0 {
        return random_leaf(rng);
    }
    match rng.below(10) {
        0 | 1 => {
            let count = 1 + rng.below(3) as usize;
            Pattern::seq(
                (0..count)
                    .map(|_| random_pattern(rng, depth - 1, active))
                    .collect(),
            )
        }
        2 => {
            let count = 2 + rng.below(2) as usize;
            Pattern::alt(
                (0..count)
                    .map(|_| random_pattern(rng, depth - 1, active))
                    .collect(),
            )
        }
        3 => Pattern::optional(random_pattern(rng, depth - 1, active)),
        4 => {
            let min = rng.below(3) as u32;
            let max = min + rng.below(3) as u32;
            Pattern::repeat(random_pattern(rng, depth - 1, active), min, max)
        }
        5 => {
            let min = rng.below(3) as u32;
            let max = min + rng.below(3) as u32;
            Pattern::gap(min, max)
        }
        6 | 7 => {
            let free: Vec<u8> = (0u8..3).filter(|id| active & (1u8 << id) == 0).collect();
            if free.is_empty() {
                return random_leaf(rng);
            }
            let id = free[rng.below(free.len() as u64) as usize];
            Pattern::capture(id, random_pattern(rng, depth - 1, active | (1u8 << id)))
        }
        8 => Pattern::boundary(if rng.below(2) == 0 {
            Boundary::RegionStart
        } else {
            Boundary::RegionEnd
        }),
        _ => Pattern::seq(vec![
            random_pattern(rng, depth - 1, active),
            random_pattern(rng, depth - 1, active),
        ]),
    }
}

struct Case {
    rules: Vec<Rule>,
    tokens: Vec<Token>,
    regions: Vec<Region>,
}

fn random_case(rng: &mut Rng) -> Case {
    let rule_count = 1 + rng.below(3) as u32;
    let rules = (0..rule_count)
        .map(|i| Rule::new(i + 1, random_pattern(rng, 3, 0)))
        .collect();
    let count = rng.below(8) as usize;
    let tokens = (0..count)
        .map(|i| Token {
            id: 1 + rng.below(3) as u32,
            start: 3 * i as u32,
            end: 3 * i as u32 + 2,
            classes: rng.below(8),
        })
        .collect();
    let regions = if count >= 2 && rng.below(2) == 1 {
        let cut = 1 + rng.below(count as u64 - 1) as u32;
        vec![
            Region { first: 0, end: cut },
            Region {
                first: cut,
                end: count as u32,
            },
        ]
    } else if count > 0 {
        one_region(count)
    } else {
        Vec::new()
    };
    Case {
        rules,
        tokens,
        regions,
    }
}

/// Every case that compiles, with the number of refusals of each kind.
fn compilable_cases(seed: u64, total: usize) -> (Vec<Case>, usize, usize) {
    let mut rng = Rng(seed);
    let mut kept = Vec::new();
    let (mut nullable, mut too_long) = (0, 0);
    for _ in 0..total {
        let case = random_case(&mut rng);
        match Program::compile(&case.rules, &CompileLimits::default()) {
            Ok(_) => kept.push(case),
            Err(CompileError::NullableRule(_)) => nullable += 1,
            Err(CompileError::MatchTooLong { .. }) => too_long += 1,
            Err(other) => panic!("unexpected refusal of generated pattern: {other:?}"),
        }
    }
    (kept, nullable, too_long)
}

#[test]
fn randomized_parity_with_oracle() {
    let (cases, nullable, too_long) = compilable_cases(SEED, 3000);
    let mut matches = 0;
    for case in &cases {
        matches += check(&case.rules, &case.tokens, &case.regions).len();
    }
    println!(
        "randomized parity: {} compiled cases, {} nullable refused, {} over-long refused, {} oracle-agreeing matches",
        cases.len(),
        nullable,
        too_long,
        matches
    );
    assert!(cases.len() > 1000, "too few compilable cases");
    assert!(matches > 1000, "suite exercised too few matches");
}

#[test]
fn scratch_reuse_matches_fresh_scratch_on_random_cases() {
    let (cases, _, _) = compilable_cases(SEED ^ 0x55, 400);
    let mut scratch = Scratch::new();
    let mut out = Matches::new();
    for case in &cases {
        let program = compile(&case.rules);
        let input = PreparedInput {
            tokens: &case.tokens,
            regions: &case.regions,
            normalization: 0,
            generation: 0,
        };
        program
            .scan(&input, &mut scratch, &ScanLimits::default(), &mut out)
            .unwrap();
        let reused = engine_tuples(&out);
        let fresh = scan_with(&program, &input, Fault::None, &ScanLimits::default());
        assert_eq!(reused, engine_tuples(&fresh));
    }
}

/// Drops the last branch of every alternation with two or more branches.
fn drop_last_branch(pattern: &Pattern) -> Pattern {
    match pattern {
        Pattern::Alt(branches) if branches.len() >= 2 => Pattern::Alt(
            branches[..branches.len() - 1]
                .iter()
                .map(drop_last_branch)
                .collect(),
        ),
        Pattern::Seq(items) => Pattern::Seq(items.iter().map(drop_last_branch).collect()),
        Pattern::Alt(items) => Pattern::Alt(items.iter().map(drop_last_branch).collect()),
        Pattern::Optional(body) => Pattern::optional(drop_last_branch(body)),
        Pattern::Repeat { body, min, max } => Pattern::repeat(drop_last_branch(body), *min, *max),
        Pattern::Capture { id, body } => Pattern::Capture {
            id: *id,
            body: Box::new(drop_last_branch(body)),
        },
        other => other.clone(),
    }
}

/// Lowers the maximum of every repetition that has room, which shortens the repetition boundary.
fn shrink_repeat_max(pattern: &Pattern) -> Pattern {
    match pattern {
        Pattern::Repeat { body, min, max } if max > min => {
            Pattern::repeat(shrink_repeat_max(body), *min, max - 1)
        }
        Pattern::Repeat { body, min, max } => Pattern::repeat(shrink_repeat_max(body), *min, *max),
        Pattern::Seq(items) => Pattern::Seq(items.iter().map(shrink_repeat_max).collect()),
        Pattern::Alt(items) => Pattern::Alt(items.iter().map(shrink_repeat_max).collect()),
        Pattern::Optional(body) => Pattern::optional(shrink_repeat_max(body)),
        Pattern::Capture { id, body } => Pattern::Capture {
            id: *id,
            body: Box::new(shrink_repeat_max(body)),
        },
        other => other.clone(),
    }
}

/// A pattern rewrite that seeds a compile-side fault.
type Rewrite = fn(&Pattern) -> Pattern;

/// Number of cases in which the faulty configuration disagrees with the original oracle.
fn detections(fault: Fault, rewrite: Option<Rewrite>) -> usize {
    let (cases, _, _) = compilable_cases(SEED, 1500);
    let mut found = 0;
    for case in &cases {
        let rules: Vec<Rule> = match rewrite {
            None => case.rules.clone(),
            Some(rewrite) => case
                .rules
                .iter()
                .map(|rule| Rule {
                    id: rule.id,
                    pattern: rewrite(&rule.pattern),
                })
                .collect(),
        };
        let Ok(program) = Program::compile(&rules, &CompileLimits::default()) else {
            continue;
        };
        let input = PreparedInput {
            tokens: &case.tokens,
            regions: &case.regions,
            normalization: 0,
            generation: 0,
        };
        let out = scan_with(&program, &input, fault, &ScanLimits::default());
        let reference = oracle::enumerate(&case.rules, &case.tokens, &case.regions);
        if engine_tuples(&out) != reference {
            found += 1;
        }
    }
    found
}

#[test]
fn control_run_shows_no_disagreement() {
    assert_eq!(detections(Fault::None, None), 0);
}

#[test]
fn targeted_faults_are_detected_by_the_suite() {
    let executor_faults = [
        (
            "missing capture (capture close dropped)",
            Fault::DropCaptureClose,
        ),
        (
            "incorrect capture endpoint (end off by one)",
            Fault::CaptureEndOffByOne,
        ),
        (
            "missing overlapping result (even seeds only)",
            Fault::SeedEvenOnly,
        ),
        (
            "incorrect configuration merge (captures ignored)",
            Fault::MergeIgnoresCaptures,
        ),
        (
            "boundary violation (region end not enforced)",
            Fault::IgnoreBoundaryEnd,
        ),
        (
            "incorrect rule identifier (index reported)",
            Fault::WrongRuleId,
        ),
    ];
    for (name, fault) in executor_faults {
        let found = detections(fault, None);
        println!("fault detected: {name}: {found} disagreeing cases");
        assert!(found > 0, "fault not detected: {name}");
    }
    let rewrites: [(&str, Rewrite); 2] = [
        (
            "missing branch (last alternative dropped)",
            drop_last_branch,
        ),
        (
            "incorrect repetition boundary (maximum lowered)",
            shrink_repeat_max,
        ),
    ];
    for (name, rewrite) in rewrites {
        let found = detections(Fault::None, Some(rewrite));
        println!("fault detected: {name}: {found} disagreeing cases");
        assert!(found > 0, "fault not detected: {name}");
    }
}
