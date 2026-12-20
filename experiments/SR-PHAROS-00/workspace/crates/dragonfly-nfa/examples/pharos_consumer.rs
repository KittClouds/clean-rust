//! Pharos-oriented consumer: prepared lexical tokens, supplied annotations and
//! source-bound structural evidence.
//!
//! The kernel does not infer people, organizations or relations. The consumer
//! supplies class bits (bit 0 = person annotation, bit 1 = organization
//! annotation) and the kernel reports where a relationship-shaped arrangement
//! occurs. That is candidate evidence only: it is not proof of the relationship,
//! not identity resolution, and not publication authority.
//!
//! Run with `cargo run -p dragonfly-nfa --example pharos_consumer`.

use dragonfly_nfa::{
    CompileLimits, Matches, Pattern, PreparedInput, Program, Region, Rule, ScanLimits, Scratch,
    Token,
};

const PERSON: u8 = 0;
const ORG: u8 = 1;
const JOINED: u32 = 20;

fn main() {
    // Person annotation (one or two tokens), a verb token, organization annotation (one or two tokens).
    let rule = Rule::new(
        100,
        Pattern::seq(vec![
            Pattern::capture(0, Pattern::repeat(Pattern::class(PERSON), 1, 2)),
            Pattern::literal(JOINED),
            Pattern::capture(1, Pattern::repeat(Pattern::class(ORG), 1, 2)),
        ]),
    );
    let program =
        Program::compile(std::slice::from_ref(&rule), &CompileLimits::default()).expect("compiles");

    // "Ada Lovelace joined Analytical Engine ."  with consumer annotations as class bits.
    let person = 1u64 << PERSON;
    let org = 1u64 << ORG;
    let tokens = [
        Token {
            id: 10,
            start: 0,
            end: 3,
            classes: person,
        },
        Token {
            id: 11,
            start: 4,
            end: 12,
            classes: person,
        },
        Token {
            id: JOINED,
            start: 13,
            end: 19,
            classes: 0,
        },
        Token {
            id: 30,
            start: 20,
            end: 30,
            classes: org,
        },
        Token {
            id: 31,
            start: 31,
            end: 37,
            classes: org,
        },
        Token {
            id: 40,
            start: 38,
            end: 39,
            classes: 0,
        },
    ];
    let regions = [Region { first: 0, end: 6 }];
    let input = PreparedInput {
        tokens: &tokens,
        regions: &regions,
        normalization: 3,
        generation: 1,
    };

    let mut scratch = Scratch::new();
    let mut out = Matches::new();
    program
        .scan(&input, &mut scratch, &ScanLimits::default(), &mut out)
        .expect("valid input");

    let text = "Ada Lovelace joined Analytical Engine .";
    for m in out.iter() {
        let person_span = m.captures[0].expect("person slot set");
        let org_span = m.captures[1].expect("organization slot set");
        println!(
            "candidate: person {:?} joined organization {:?} (match bytes {}..{}, normalization {}, generation {})",
            &text[person_span.byte_start as usize..person_span.byte_end as usize],
            &text[org_span.byte_start as usize..org_span.byte_end as usize],
            m.byte_start,
            m.byte_end,
            out.normalization(),
            out.generation(),
        );
    }

    // Hand calculation: the person spans [0,2) or [1,2), the organization spans [3,4) or [3,5).
    // Four distinct candidates, each source-bound. Overlap is reported, not resolved.
    let spans: Vec<(u32, u32)> = out.iter().map(|m| (m.token_start, m.token_end)).collect();
    assert_eq!(spans, vec![(0, 4), (0, 5), (1, 4), (1, 5)]);
    assert_eq!(out.len(), 4);

    println!("note: these are structural candidates. Identity, relation and publication are decided downstream.");
}
