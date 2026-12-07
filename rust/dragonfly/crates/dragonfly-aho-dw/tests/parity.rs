//! Independent parity: the kernel against a direct-comparison reference over seeded corpora.
//!
//! The reference lives in `common`. The heavy oracle (`dragonfly-oracle`) is used in the DW harness.

mod common;

use common::*;

#[test]
fn seeded_small_alphabet_corpus_matches_the_reference() {
    let mut rng = Rng(20261206);
    for case in 0..1_500 {
        let count = 1 + rng.below(12);
        let inventory = random_inventory(&mut rng, b"abc", count, 6);
        let text_len = rng.below(120);
        let text = random_bytes(&mut rng, b"abc", text_len);
        check_case(&inventory, &text, &format!("small alphabet case {case}"));
    }
}

#[test]
fn seeded_full_byte_corpus_matches_the_reference() {
    let mut rng = Rng(7);
    let alphabet: Vec<u8> = (0..=255u8).collect();
    for case in 0..400 {
        let count = 1 + rng.below(40);
        let inventory = random_inventory(&mut rng, &alphabet, count, 5);
        let text_len = rng.below(400);
        let text = random_bytes(&mut rng, &alphabet, text_len);
        check_case(&inventory, &text, &format!("full byte case {case}"));
    }
}

#[test]
fn seeded_long_repeat_corpus_matches_the_reference() {
    let mut rng = Rng(99);
    for case in 0..200 {
        let mut inventory = random_inventory(&mut rng, b"ab", 6, 12);
        // Long surfaces over a two-letter alphabet, including the 256-byte limit.
        let long_len = 200 + rng.below(57);
        let long = vec![b'a'; long_len];
        inventory.push((long, 9_001));
        let text_len = 200 + rng.below(300);
        let text = random_bytes(&mut rng, b"ab", text_len);
        check_case(&inventory, &text, &format!("long repeat case {case}"));
    }
}

#[test]
fn empty_and_non_utf8_inputs_match_the_reference() {
    let patterns = vec![(vec![0u8], 1), (vec![0xFF], 2), (vec![0x00, 0xFF], 3)];
    check_case(&patterns, &[], "empty text");
    check_case(
        &patterns,
        &[0x00, 0xFF, 0x00, 0xFF, 0xFF],
        "bytes 0 and 255",
    );
    check_case(&patterns, "é日本".as_bytes(), "multi-byte text");
}
