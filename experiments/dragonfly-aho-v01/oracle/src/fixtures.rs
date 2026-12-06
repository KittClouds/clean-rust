//! Mandatory behavioural fixture families (directive §18). Every fixture is deterministic and
//! carries its family, so that receipts can count coverage per family.

use crate::Pattern;

#[derive(Clone, Debug)]
pub struct Fixture {
    pub family: &'static str,
    pub name: &'static str,
    pub patterns: Vec<Pattern>,
    pub texts: Vec<Vec<u8>>,
    /// `Some("empty")` or `Some("duplicate")` when the inventory must be refused.
    pub expect_refusal: Option<&'static str>,
}

fn pat(bytes: &[u8], id: u32) -> Pattern {
    Pattern {
        bytes: bytes.to_vec(),
        id,
    }
}

fn fixture(
    family: &'static str,
    name: &'static str,
    patterns: Vec<Pattern>,
    texts: Vec<&[u8]>,
) -> Fixture {
    Fixture {
        family,
        name,
        patterns,
        texts: texts.into_iter().map(|t| t.to_vec()).collect(),
        expect_refusal: None,
    }
}

pub fn all() -> Vec<Fixture> {
    let long_pattern: Vec<u8> = (0..256u32).map(|i| b'a' + (i % 3) as u8).collect();
    let mut long_text = long_pattern.clone();
    long_text.extend_from_slice(b"zz");
    long_text.extend_from_slice(&long_pattern);
    let run_256: Vec<u8> = vec![b'a'; 256];
    let run_300: Vec<u8> = vec![b'a'; 300];

    let mut out = vec![
        fixture(
            "empty-input",
            "no-input-bytes",
            vec![pat(b"a", 1), pat(b"ab", 2)],
            vec![b""],
        ),
        fixture(
            "empty-inventory",
            "no-patterns",
            vec![],
            vec![b"anything at all", b""],
        ),
        fixture(
            "single-pattern",
            "single",
            vec![pat(b"needle", 7)],
            vec![b"a needle in a haystack", b"needle"],
        ),
        fixture(
            "exact-match",
            "whole-text",
            vec![pat(b"exact", 9)],
            vec![b"exact", b"exactly", b"not exact"],
        ),
        fixture(
            "absent",
            "no-occurrence",
            vec![pat(b"zebra", 3)],
            vec![b"aardvark and bear", b"zebr"],
        ),
        fixture(
            "prefix-suffix",
            "historical a/aa/aaa/aaaa",
            vec![pat(b"a", 1), pat(b"aa", 2), pat(b"aaa", 3), pat(b"aaaa", 4)],
            vec![b"aaaaaaa", b"aaa", b"baab"],
        ),
        fixture(
            "prefix-suffix",
            "historical abc/bc/c",
            vec![pat(b"abc", 1), pat(b"bc", 2), pat(b"c", 3)],
            vec![b"abc", b"xabcx", b"cbc"],
        ),
        fixture(
            "shared-interior",
            "historical foo/foobar/bar",
            vec![pat(b"foo", 1), pat(b"foobar", 2), pat(b"bar", 3)],
            vec![b"foobar", b"barfoo", b"foobarfoo"],
        ),
        fixture(
            "multiple-outputs-at-endpoint",
            "historical he/she/his/hers",
            vec![
                pat(b"he", 1),
                pat(b"she", 2),
                pat(b"his", 3),
                pat(b"hers", 4),
            ],
            vec![b"ushers", b"she sells his hers", b"hishe"],
        ),
        fixture(
            "repeated-occurrences",
            "repeats",
            vec![pat(b"ab", 1)],
            vec![b"ababababab", b"aabbaab"],
        ),
        fixture(
            "overlapping",
            "aba in ababa",
            vec![pat(b"aba", 1), pat(b"bab", 2)],
            vec![b"ababa", b"bababab"],
        ),
        fixture(
            "embedded-null",
            "nul bytes",
            vec![pat(b"a\x00b", 1), pat(b"\x00\x00", 2)],
            vec![b"x a\x00b \x00\x00 a\x00b\x00\x00", b"\x00"],
        ),
        fixture(
            "non-utf8",
            "arbitrary bytes",
            vec![pat(b"\xff\xfe", 1), pat(b"\x80a", 2), pat(b"\xc3", 3)],
            vec![b"\xff\xfe\x80a\xc3\xff", b"\xc3\xa9"],
        ),
        fixture(
            "multilingual",
            "utf-8 surfaces",
            vec![
                pat("café".as_bytes(), 1),
                pat("日本".as_bytes(), 2),
                pat("ß".as_bytes(), 3),
                pat("é".as_bytes(), 4),
            ],
            vec![
                "un café à Paris, 日本語 and straße".as_bytes(),
                "日本日本".as_bytes(),
            ],
        ),
        fixture(
            "long-pattern",
            "256 bytes",
            vec![pat(&long_pattern, 1), pat(b"zz", 2)],
            vec![&long_text],
        ),
        fixture(
            "dense-repeat",
            "a^256 and a^300",
            vec![pat(&run_256, 1), pat(b"aa", 2)],
            vec![&run_300],
        ),
        fixture(
            "equal-length",
            "same length at one start",
            vec![pat(b"he", 1), pat(b"hi", 2)],
            vec![b"hihe", b"hehi"],
        ),
        fixture(
            "boundary-adjacent",
            "first and last byte",
            vec![pat(b"x", 1), pat(b"end", 2)],
            vec![b"xmiddlexend", b"end"],
        ),
        fixture(
            "final-byte",
            "match ends at last byte",
            vec![pat(b"z", 1), pat(b"yz", 2)],
            vec![b"abcyz", b"z"],
        ),
    ];

    out.push(Fixture {
        family: "duplicate-surface-policy",
        name: "duplicate byte strings refused",
        patterns: vec![pat(b"dup", 1), pat(b"dup", 2)],
        texts: vec![b"dup".to_vec()],
        expect_refusal: Some("duplicate"),
    });
    out.push(Fixture {
        family: "empty-pattern-policy",
        name: "empty pattern refused",
        patterns: vec![pat(b"ok", 1), pat(b"", 2)],
        texts: vec![b"ok".to_vec()],
        expect_refusal: Some("empty"),
    });
    out
}
