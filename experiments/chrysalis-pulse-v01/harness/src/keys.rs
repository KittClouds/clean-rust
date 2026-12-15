//! Key generator. Key `i` of a seed has a random lowercase prefix of 2..=10 letters, then a
//! fixed 6-letter base-26 encoding of `i`. The suffix alone makes every key unique, and every
//! key is 8..=16 bytes long.

use crate::rng::SplitMix64;

pub const SUFFIX_LEN: usize = 6;
/// Largest universe index the 6-letter suffix can encode.
pub const MAX_INDEX: u64 = 26u64.pow(6) - 1;

pub fn key_bytes(seed: u64, index: u64) -> Vec<u8> {
    assert!(index <= MAX_INDEX, "universe index exceeds the 6-letter suffix");
    let mut rng = SplitMix64::new(
        seed ^ index.wrapping_mul(0xD6E8_FEB8_6659_FD93) ^ 0x5851_F42D_4C95_7F2D,
    );
    let prefix_len = 2 + rng.below(9) as usize;
    let mut out = Vec::with_capacity(prefix_len + SUFFIX_LEN);
    for _ in 0..prefix_len {
        out.push(b'a' + rng.below(26) as u8);
    }
    let mut rest = index;
    let mut suffix = [0u8; SUFFIX_LEN];
    for slot in suffix.iter_mut().rev() {
        *slot = b'a' + (rest % 26) as u8;
        rest /= 26;
    }
    out.extend_from_slice(&suffix);
    out
}
