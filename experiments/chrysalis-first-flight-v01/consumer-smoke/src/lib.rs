//! Consumer-side helpers for the FFQ-06 smoke test.
//!
//! Everything here is built from the public API of `incremental-fst`. Nothing reaches into the
//! crate's internals.

use incremental_fst::fst::automaton::Automaton;

/// CRC-32 (IEEE 802.3, reflected) of a byte slice.
///
/// This is an integrity check against accidental corruption. It is not authentication. A
/// consumer with a stronger requirement should use its own digest policy.
pub fn crc32(bytes: &[u8]) -> u32 {
    let mut crc = 0xFFFF_FFFFu32;
    for &byte in bytes {
        crc ^= u32::from(byte);
        for _ in 0..8 {
            if crc & 1 != 0 {
                crc = (crc >> 1) ^ 0xEDB8_8320;
            } else {
                crc >>= 1;
            }
        }
    }
    !crc
}

/// Matches every key that starts with a fixed prefix. The empty prefix matches all keys.
#[derive(Clone)]
pub struct Prefix(pub Vec<u8>);

impl Automaton for Prefix {
    type State = Option<usize>;

    fn start(&self) -> Option<usize> {
        Some(0)
    }

    fn is_match(&self, state: &Option<usize>) -> bool {
        matches!(state, Some(n) if *n == self.0.len())
    }

    fn can_match(&self, state: &Option<usize>) -> bool {
        state.is_some()
    }

    fn will_always_match(&self, state: &Option<usize>) -> bool {
        self.is_match(state)
    }

    fn accept(&self, state: &Option<usize>, byte: u8) -> Option<usize> {
        match *state {
            Some(n) if n < self.0.len() && self.0[n] == byte => Some(n + 1),
            Some(n) if n == self.0.len() => Some(n),
            _ => None,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::crc32;

    #[test]
    fn crc32_matches_the_standard_check_value() {
        // The IEEE CRC-32 check value for the ASCII string "123456789".
        assert_eq!(crc32(b"123456789"), 0xCBF4_3926);
        assert_eq!(crc32(b""), 0);
    }
}
