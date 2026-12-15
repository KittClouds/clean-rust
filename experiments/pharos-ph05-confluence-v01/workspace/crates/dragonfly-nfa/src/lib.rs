//! Dragonfly II: a packed, tagged Thompson NFA over prepared lexical tokens.
//!
//! The kernel recognizes bounded structural patterns and reports candidate
//! evidence: rule identifier, token and byte intervals, and tagged capture
//! spans. It is dependency-free, forbids `unsafe` code, and shares no code with
//! Dragonfly I or Chrysalis.
//!
//! Recognition is evidence only. It is not identity resolution, semantic
//! interpretation or publication authority. The frozen contract is
//! `DN-00-FROZEN-CONTRACT-V01`; the production guide is
//! `DRAGONFLY-II-PRODUCTION-GUIDE.md`.
//!
//! # Example
//!
//! ```
//! use dragonfly_nfa::{CompileLimits, Matches, Pattern, PreparedInput, Program, Region, Rule, Scratch, ScanLimits, Token};
//!
//! // Rule 7: a token 1, then any one or two tokens, then token 2.
//! let rules = [Rule::new(7, Pattern::seq(vec![
//!     Pattern::literal(1),
//!     Pattern::gap(0, 2),
//!     Pattern::literal(2),
//! ]))];
//! let program = Program::compile(&rules, &CompileLimits::default()).expect("within limits");
//!
//! let tokens = [
//!     Token { id: 1, start: 0, end: 3, classes: 0 },
//!     Token { id: 9, start: 4, end: 6, classes: 0 },
//!     Token { id: 2, start: 7, end: 9, classes: 0 },
//! ];
//! let regions = [Region { first: 0, end: 3 }];
//! let input = PreparedInput { tokens: &tokens, regions: &regions, normalization: 1, generation: 1 };
//!
//! let mut scratch = Scratch::new();
//! let mut out = Matches::new();
//! program.scan(&input, &mut scratch, &ScanLimits::default(), &mut out).expect("valid input");
//!
//! let found: Vec<_> = out.iter().map(|m| (m.rule.0, m.token_start, m.token_end, m.byte_start, m.byte_end)).collect();
//! assert_eq!(found, vec![(7, 0, 3, 0, 9)]);
//! ```

#![forbid(unsafe_code)]
#![warn(missing_docs)]

mod error;
mod exec;
mod input;
mod limits;
mod matches;
mod pattern;
mod program;

#[cfg(test)]
mod oracle;
#[cfg(test)]
mod verify;

pub use error::{CompileError, ScanError};
pub use exec::Scratch;
pub use input::{PreparedInput, Region, Token};
pub use limits::{CompileLimits, ScanLimits, CAPTURE_SLOTS, CLASS_IDS};
pub use matches::{CaptureSpan, Limit, MatchView, Matches, Status};
pub use pattern::{Boundary, CaptureId, ClassId, Pattern, Rule, RuleId};
pub use program::Program;
