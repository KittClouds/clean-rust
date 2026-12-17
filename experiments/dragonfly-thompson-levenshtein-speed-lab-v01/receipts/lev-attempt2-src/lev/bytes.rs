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

const META_BROKEN: u8 = 0x80;
const META_LEN_MASK: u8 = 0x07;
const META_NEED_SHIFT: u8 = 3;

/// The state after some prefix of bytes (20 bytes, no heap data).
///
/// `meta`: bit 7 = broken, bits 0..3 = `pending_len` (0..=3), bits 3..6 = `need` (0..=4).
/// When `meta == 0`, the state is unbroken with no pending multi-byte prefix, so `(meta | byte) < 0x80`
/// tests the ASCII fast path in one instruction.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ByteState {
    edit: EditState,
    pending: [u8; 3],
    meta: u8,
}

impl ByteState {
    const DEAD: ByteState = ByteState {
        edit: EditState::DEAD_STATE,
        pending: [0; 3],
        meta: META_BROKEN,
    };

    #[inline(always)]
    fn is_broken(self) -> bool {
        (self.meta & META_BROKEN) != 0
    }

    #[inline(always)]
    fn pending_len(self) -> u8 {
        self.meta & META_LEN_MASK
    }

    #[inline(always)]
    fn need(self) -> u8 {
        (self.meta >> META_NEED_SHIFT) & 0x07
    }

    #[inline(always)]
    fn pack_meta(pending_len: u8, need: u8) -> u8 {
        (pending_len & META_LEN_MASK) | ((need & 0x07) << META_NEED_SHIFT)
    }
}

impl ByteMatcher {
    /// Prepares a byte-level matcher. The query is a Rust string and is valid UTF-8 by type.
    #[inline]
    pub fn new(query: &str, policy: Policy, radius: Radius) -> Result<Self, LevError> {
        Ok(Self {
            matcher: Matcher::new(query, policy, radius)?,
        })
    }

    /// The scalar-level matcher underneath.
    #[inline(always)]
    pub fn matcher(&self) -> &Matcher {
        &self.matcher
    }

    /// The state before any byte is consumed.
    #[inline(always)]
    pub fn start(&self) -> ByteState {
        ByteState {
            edit: self.matcher.start(),
            pending: [0; 3],
            meta: 0,
        }
    }

    /// A state that neither accepts nor continues. Used when an execution budget refuses a
    /// transition, so that traversal prunes the refused branch.
    #[inline(always)]
    pub fn dead(&self) -> ByteState {
        ByteState::DEAD
    }

    #[inline(always)]
    fn advance(&self, state: &ByteState, c: char) -> ByteState {
        ByteState {
            edit: self.matcher.step(&state.edit, c),
            pending: [0; 3],
            meta: 0,
        }
    }

    /// Consumes one byte.
    #[inline(always)]
    pub fn step(&self, state: &ByteState, byte: u8) -> ByteState {
        // Fast path: unbroken, no pending multi-byte prefix, and ASCII byte.
        if state.meta == 0 && byte < 0x80 {
            return ByteState {
                edit: self.matcher.step(&state.edit, char::from(byte)),
                pending: [0; 3],
                meta: 0,
            };
        }
        self.step_slow(state, byte)
    }

    #[doc(hidden)]
    #[inline(always)]
    pub fn step_r0(&self, state: &ByteState, byte: u8) -> ByteState {
        if state.meta == 0 && byte < 0x80 {
            if !state.edit.is_viable() {
                return ByteState::DEAD;
            }
            return ByteState {
                edit: self.matcher.step_r0(&state.edit, u32::from(byte)),
                pending: [0; 3],
                meta: 0,
            };
        }
        self.step_slow(state, byte)
    }

    #[doc(hidden)]
    #[inline(always)]
    pub fn step_r1_lev(&self, state: &ByteState, byte: u8) -> ByteState {
        if state.meta == 0 && byte < 0x80 {
            if !state.edit.is_viable() {
                return ByteState::DEAD;
            }
            return ByteState {
                edit: self.matcher.step_r1_lev(&state.edit, u32::from(byte)),
                pending: [0; 3],
                meta: 0,
            };
        }
        self.step_slow(state, byte)
    }

    #[doc(hidden)]
    #[inline(always)]
    pub fn step_r1_osa(&self, state: &ByteState, byte: u8) -> ByteState {
        if state.meta == 0 && byte < 0x80 {
            if !state.edit.is_viable() {
                return ByteState::DEAD;
            }
            return ByteState {
                edit: self.matcher.step_r1_osa(&state.edit, u32::from(byte)),
                pending: [0; 3],
                meta: 0,
            };
        }
        self.step_slow(state, byte)
    }

    #[doc(hidden)]
    #[inline(always)]
    pub fn step_r2_lev(&self, state: &ByteState, byte: u8) -> ByteState {
        if state.meta == 0 && byte < 0x80 {
            if !state.edit.is_viable() {
                return ByteState::DEAD;
            }
            return ByteState {
                edit: self.matcher.step_r2_lev(&state.edit, u32::from(byte)),
                pending: [0; 3],
                meta: 0,
            };
        }
        self.step_slow(state, byte)
    }

    #[doc(hidden)]
    #[inline(always)]
    pub fn step_r2_osa(&self, state: &ByteState, byte: u8) -> ByteState {
        if state.meta == 0 && byte < 0x80 {
            if !state.edit.is_viable() {
                return ByteState::DEAD;
            }
            return ByteState {
                edit: self.matcher.step_r2_osa(&state.edit, u32::from(byte)),
                pending: [0; 3],
                meta: 0,
            };
        }
        self.step_slow(state, byte)
    }

    #[cold]
    fn step_slow(&self, state: &ByteState, byte: u8) -> ByteState {
        if state.is_broken() {
            return *state;
        }
        let pending_len = state.pending_len();
        if pending_len == 0 {
            return match byte {
                0xC2..=0xDF => ByteState {
                    edit: state.edit,
                    pending: [byte, 0, 0],
                    meta: ByteState::pack_meta(1, 2),
                },
                0xE0..=0xEF => ByteState {
                    edit: state.edit,
                    pending: [byte, 0, 0],
                    meta: ByteState::pack_meta(1, 3),
                },
                0xF0..=0xF4 => ByteState {
                    edit: state.edit,
                    pending: [byte, 0, 0],
                    meta: ByteState::pack_meta(1, 4),
                },
                _ => ByteState::DEAD,
            };
        }

        // Continuation byte of an incomplete scalar.
        if !(0x80..=0xBF).contains(&byte) {
            return ByteState::DEAD;
        }
        let index = usize::from(pending_len);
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
                return ByteState::DEAD;
            }
        }

        let need = state.need();
        let new_len = pending_len + 1;

        if injected(Fault::Utf8Incomplete) && new_len < need {
            return ByteState::DEAD;
        }

        if new_len == need {
            let mut buf = [state.pending[0], state.pending[1], state.pending[2], 0];
            buf[index] = byte;
            let width = usize::from(need);
            return match core::str::from_utf8(&buf[..width]) {
                Ok(text) => match text.chars().next() {
                    Some(c) => self.advance(state, c),
                    None => ByteState::DEAD,
                },
                Err(_) => ByteState::DEAD,
            };
        }

        let mut pending = state.pending;
        pending[index] = byte;
        ByteState {
            edit: state.edit,
            pending,
            meta: ByteState::pack_meta(new_len, need),
        }
    }

    /// The verdict of a byte state. A state with an incomplete scalar cannot accept.
    #[inline(always)]
    pub fn verdict(&self, state: &ByteState) -> Verdict {
        if state.meta == 0 {
            return state.edit.verdict_inline();
        }
        if state.is_broken() {
            return Verdict::DEAD;
        }
        Verdict {
            accept: None,
            viable: state.edit.is_viable(),
        }
    }

    /// The distance of a complete byte key, if it is a well-formed admitted key.
    #[inline]
    pub fn distance(&self, key: &[u8]) -> Option<u8> {
        let mut state = self.start();
        for &byte in key {
            state = self.step(&state, byte);
            if state.is_broken() {
                return None;
            }
        }
        self.verdict(&state).accept
    }
}
