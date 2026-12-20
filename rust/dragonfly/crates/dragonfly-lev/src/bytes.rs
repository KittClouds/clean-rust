//! Incremental UTF-8 byte adapter (DL-00 section 7).
//!
//! The dictionary consumes bytes. The edit automaton consumes complete Unicode scalar
//! values. A scalar is decoded only when all of its bytes have arrived and the result
//! passes `core::str::from_utf8`, which refuses overlong forms, surrogates and values
//! above `U+10FFFF`. Malformed bytes never reach replacement-character decoding.

use crate::matcher::{EditState, Matcher, Verdict};
use crate::policy::{LevError, Policy, Radius};
use crate::verify::{injected, Fault};

/// A byte-level matcher. Cheap to copy and shareable.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ByteMatcher {
    matcher: Matcher,
}

/// The state after some prefix of bytes. It holds no heap data.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ByteState {
    edit: EditState,
    pending: [u8; 4],
    pending_len: u8,
    need: u8,
    broken: bool,
}

impl ByteMatcher {
    /// Prepares a byte-level matcher. The query is a Rust string and is valid UTF-8 by type.
    pub fn new(query: &str, policy: Policy, radius: Radius) -> Result<Self, LevError> {
        Ok(Self {
            matcher: Matcher::new(query, policy, radius)?,
        })
    }

    /// The scalar-level matcher underneath.
    pub fn matcher(&self) -> &Matcher {
        &self.matcher
    }

    /// The state before any byte is consumed.
    pub fn start(&self) -> ByteState {
        ByteState {
            edit: self.matcher.start(),
            pending: [0; 4],
            pending_len: 0,
            need: 0,
            broken: false,
        }
    }

    /// A state that neither accepts nor continues. Used when an execution budget refuses a
    /// transition, so that traversal prunes the refused branch.
    pub fn dead(&self) -> ByteState {
        ByteState {
            broken: true,
            ..self.start()
        }
    }

    fn advance(&self, state: &ByteState, c: char) -> ByteState {
        ByteState {
            edit: self.matcher.step(&state.edit, c),
            pending: [0; 4],
            pending_len: 0,
            need: 0,
            broken: false,
        }
    }

    fn broken(state: &ByteState) -> ByteState {
        ByteState {
            broken: true,
            ..*state
        }
    }

    /// Consumes one byte.
    pub fn step(&self, state: &ByteState, byte: u8) -> ByteState {
        if state.broken {
            return *state;
        }
        if state.pending_len == 0 {
            return match byte {
                0x00..=0x7F => self.advance(state, char::from(byte)),
                0xC2..=0xDF => ByteState {
                    pending: [byte, 0, 0, 0],
                    pending_len: 1,
                    need: 2,
                    ..*state
                },
                0xE0..=0xEF => ByteState {
                    pending: [byte, 0, 0, 0],
                    pending_len: 1,
                    need: 3,
                    ..*state
                },
                0xF0..=0xF4 => ByteState {
                    pending: [byte, 0, 0, 0],
                    pending_len: 1,
                    need: 4,
                    ..*state
                },
                _ => Self::broken(state),
            };
        }

        // Continuation byte of an incomplete scalar.
        if !(0x80..=0xBF).contains(&byte) {
            return Self::broken(state);
        }
        let index = usize::from(state.pending_len);
        if index == 1 {
            let lead = state.pending[0];
            let second_ok = match lead {
                0xE0 => (0xA0..=0xBF).contains(&byte),
                0xED => (0x80..=0x9F).contains(&byte),
                0xF0 => (0x90..=0xBF).contains(&byte),
                0xF4 => (0x80..=0x8F).contains(&byte),
                _ => true,
            };
            if !second_ok {
                return Self::broken(state);
            }
        }

        let mut next = *state;
        next.pending[index] = byte;
        next.pending_len += 1;

        if injected(Fault::Utf8Incomplete) && next.pending_len < next.need {
            return Self::broken(state);
        }

        if next.pending_len == next.need {
            let width = usize::from(next.need);
            return match core::str::from_utf8(&next.pending[..width]) {
                Ok(text) => match text.chars().next() {
                    Some(c) => self.advance(state, c),
                    None => Self::broken(state),
                },
                Err(_) => Self::broken(state),
            };
        }
        next
    }

    /// The verdict of a byte state. A state with an incomplete scalar cannot accept.
    pub fn verdict(&self, state: &ByteState) -> Verdict {
        if state.broken {
            return Verdict::DEAD;
        }
        let edit = self.matcher.verdict(&state.edit);
        if state.pending_len != 0 {
            return Verdict {
                accept: None,
                viable: edit.viable,
            };
        }
        edit
    }

    /// The distance of a complete byte key, if it is a well-formed admitted key.
    pub fn distance(&self, key: &[u8]) -> Option<u8> {
        let mut state = self.start();
        for &byte in key {
            state = self.step(&state, byte);
            if state.broken {
                return None;
            }
        }
        self.verdict(&state).accept
    }
}
