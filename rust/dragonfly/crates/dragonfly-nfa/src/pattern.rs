//! Typed structural pattern builder, rule identifiers and static analysis.

use crate::error::CompileError;
use crate::limits::{CompileLimits, CAPTURE_SLOTS, CLASS_IDS};

/// Stable, caller-supplied rule identifier. Unique within one program.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct RuleId(pub u32);

/// Token class identifier, in `0..64`.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct ClassId(pub u8);

/// Capture identifier, in `0..8`.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct CaptureId(pub u8);

/// Zero-width assertion at a region boundary.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Boundary {
    /// The position is the first token of its region.
    RegionStart,
    /// The position is the token after the last token of its region.
    RegionEnd,
}

/// A bounded structural pattern over prepared tokens.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Pattern {
    /// Exactly one token whose identifier equals the value.
    Literal(u32),
    /// Exactly one token whose class bitset contains the class.
    Class(ClassId),
    /// Exactly one token of any identifier and class set.
    Any,
    /// Ordered concatenation. An empty sequence is zero-width.
    Seq(Vec<Pattern>),
    /// Exactly one branch; every branch is explored.
    Alt(Vec<Pattern>),
    /// Zero or one occurrence of the body.
    Optional(Box<Pattern>),
    /// Between `min` and `max` occurrences of the body.
    Repeat {
        /// Repeated body.
        body: Box<Pattern>,
        /// Minimum occurrences.
        min: u32,
        /// Maximum occurrences.
        max: u32,
    },
    /// Between `min` and `max` arbitrary tokens.
    Gap {
        /// Minimum tokens.
        min: u32,
        /// Maximum tokens.
        max: u32,
    },
    /// Records the token span of the body under the capture identifier.
    Capture {
        /// Capture identifier.
        id: CaptureId,
        /// Captured body.
        body: Box<Pattern>,
    },
    /// Zero-width assertion at a region boundary.
    Boundary(Boundary),
}

impl Pattern {
    /// One token with this identifier.
    pub fn literal(token: u32) -> Self {
        Pattern::Literal(token)
    }

    /// One token whose class bitset contains `class`.
    pub fn class(class: u8) -> Self {
        Pattern::Class(ClassId(class))
    }

    /// One token of any kind.
    pub fn any() -> Self {
        Pattern::Any
    }

    /// Ordered concatenation of `items`.
    pub fn seq(items: Vec<Pattern>) -> Self {
        Pattern::Seq(items)
    }

    /// Alternation over `branches`.
    pub fn alt(branches: Vec<Pattern>) -> Self {
        Pattern::Alt(branches)
    }

    /// Zero or one occurrence of `body`.
    pub fn optional(body: Pattern) -> Self {
        Pattern::Optional(Box::new(body))
    }

    /// Between `min` and `max` occurrences of `body`.
    pub fn repeat(body: Pattern, min: u32, max: u32) -> Self {
        Pattern::Repeat {
            body: Box::new(body),
            min,
            max,
        }
    }

    /// Between `min` and `max` arbitrary tokens.
    pub fn gap(min: u32, max: u32) -> Self {
        Pattern::Gap { min, max }
    }

    /// Capture `body` under identifier `id`.
    pub fn capture(id: u8, body: Pattern) -> Self {
        Pattern::Capture {
            id: CaptureId(id),
            body: Box::new(body),
        }
    }

    /// Zero-width region-boundary assertion.
    pub fn boundary(boundary: Boundary) -> Self {
        Pattern::Boundary(boundary)
    }
}

/// A recognition rule: stable identifier and structural pattern.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Rule {
    /// Stable rule identifier.
    pub id: RuleId,
    /// Structural pattern.
    pub pattern: Pattern,
}

impl Rule {
    /// Builds a rule with identifier `id`.
    pub fn new(id: u32, pattern: Pattern) -> Self {
        Self {
            id: RuleId(id),
            pattern,
        }
    }
}

/// Minimum and maximum consumed token counts of a sub-pattern.
#[derive(Clone, Copy, Debug)]
struct Shape {
    min: u64,
    max: u64,
}

struct Checker<'a> {
    rule: RuleId,
    limits: &'a CompileLimits,
    used: u8,
    active: u8,
}

/// Validates one rule and returns its capture slot count
/// (highest used capture identifier plus one, or zero).
pub(crate) fn analyze(rule: &Rule, limits: &CompileLimits) -> Result<u8, CompileError> {
    let mut checker = Checker {
        rule: rule.id,
        limits,
        used: 0,
        active: 0,
    };
    let shape = checker.shape(&rule.pattern, 1)?;
    if shape.min == 0 {
        return Err(CompileError::NullableRule(rule.id));
    }
    if shape.max > u64::from(limits.max_match_tokens) {
        return Err(CompileError::MatchTooLong {
            rule: rule.id,
            length: shape.max,
            limit: limits.max_match_tokens,
        });
    }
    Ok((u8::BITS - checker.used.leading_zeros()) as u8)
}

fn check_bounds(
    rule: RuleId,
    min: u32,
    max: u32,
    limits: &CompileLimits,
) -> Result<(), CompileError> {
    if min > max {
        return Err(CompileError::InvertedBounds(rule));
    }
    if max > limits.max_repetition {
        return Err(CompileError::RepetitionTooLarge {
            rule,
            count: max,
            limit: limits.max_repetition,
        });
    }
    Ok(())
}

impl Checker<'_> {
    fn shape(&mut self, pattern: &Pattern, depth: u32) -> Result<Shape, CompileError> {
        let rule = self.rule;
        let limits = self.limits;
        if depth > limits.max_depth {
            return Err(CompileError::PatternTooDeep {
                rule,
                limit: limits.max_depth,
            });
        }
        match pattern {
            Pattern::Literal(_) | Pattern::Any => Ok(Shape { min: 1, max: 1 }),
            Pattern::Class(class) => {
                if class.0 >= CLASS_IDS {
                    return Err(CompileError::ClassOutOfRange {
                        rule,
                        class: class.0,
                    });
                }
                Ok(Shape { min: 1, max: 1 })
            }
            Pattern::Seq(items) => {
                let mut total = Shape { min: 0, max: 0 };
                for item in items {
                    let shape = self.shape(item, depth + 1)?;
                    total.min = total.min.saturating_add(shape.min);
                    total.max = total.max.saturating_add(shape.max);
                }
                Ok(total)
            }
            Pattern::Alt(branches) => {
                if branches.is_empty() {
                    return Err(CompileError::EmptyAlternation(rule));
                }
                let mut span = Shape {
                    min: u64::MAX,
                    max: 0,
                };
                for branch in branches {
                    let shape = self.shape(branch, depth + 1)?;
                    span.min = span.min.min(shape.min);
                    span.max = span.max.max(shape.max);
                }
                Ok(span)
            }
            Pattern::Optional(body) => {
                let shape = self.shape(body, depth + 1)?;
                Ok(Shape {
                    min: 0,
                    max: shape.max,
                })
            }
            Pattern::Repeat { body, min, max } => {
                check_bounds(rule, *min, *max, limits)?;
                let shape = self.shape(body, depth + 1)?;
                Ok(Shape {
                    min: u64::from(*min).saturating_mul(shape.min),
                    max: u64::from(*max).saturating_mul(shape.max),
                })
            }
            Pattern::Gap { min, max } => {
                check_bounds(rule, *min, *max, limits)?;
                Ok(Shape {
                    min: u64::from(*min),
                    max: u64::from(*max),
                })
            }
            Pattern::Capture { id, body } => {
                if id.0 >= CAPTURE_SLOTS {
                    return Err(CompileError::CaptureOutOfRange { rule, id: id.0 });
                }
                let bit = 1u8 << id.0;
                if self.active & bit != 0 {
                    return Err(CompileError::NestedCapture { rule, id: id.0 });
                }
                self.active |= bit;
                let shape = self.shape(body, depth + 1)?;
                self.active &= !bit;
                self.used |= bit;
                Ok(shape)
            }
            Pattern::Boundary(_) => Ok(Shape { min: 0, max: 0 }),
        }
    }
}
