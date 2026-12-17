//! Score observations: a comparison is reported only when the observations support it.
//!
//! Overlapping intervals are never ties. An invalid operation yields `Invalid`, never a scalar.
//! Exact ties come only from exact (Z or dyadic-rational) evidence, never from floating-point equality.

#[derive(Clone, Debug, PartialEq)]
pub enum ScoreObservation {
    /// Exact value supplied by an exact observer (e.g. rational reference).
    Exact(f64),
    /// Certified enclosure [lo, hi].
    Bounded { lo: f64, hi: f64 },
    /// Point estimate with a declared, conditional error bound.
    Estimated { value: f64, bound: f64 },
    /// The observer could not resolve the comparison.
    Unresolved { reason: String },
    /// The operation was invalid; no scalar is returned.
    Invalid { reason: String },
}

#[derive(Clone, Debug, PartialEq)]
pub enum Outcome {
    Less,
    Greater,
    ExactTie,
    Unresolved,
    Invalid,
}

impl ScoreObservation {
    /// Enclosure of the value, when one exists.
    pub fn enclosure(&self) -> Option<(f64, f64)> {
        match self {
            ScoreObservation::Exact(v) => Some((*v, *v)),
            ScoreObservation::Bounded { lo, hi } => Some((*lo, *hi)),
            ScoreObservation::Estimated { value, bound } => Some((value - bound, value + bound)),
            _ => None,
        }
    }
}

/// Compare two observations. Exact ties require both sides exact; overlapping enclosures are Unresolved.
pub fn compare(a: &ScoreObservation, b: &ScoreObservation) -> Outcome {
    if matches!(a, ScoreObservation::Invalid { .. }) || matches!(b, ScoreObservation::Invalid { .. }) {
        return Outcome::Invalid;
    }
    let (Some((alo, ahi)), Some((blo, bhi))) = (a.enclosure(), b.enclosure()) else {
        return Outcome::Unresolved;
    };
    if matches!((a, b), (ScoreObservation::Exact(x), ScoreObservation::Exact(y)) if x == y) {
        return Outcome::ExactTie;
    }
    if ahi < blo {
        Outcome::Less
    } else if alo > bhi {
        Outcome::Greater
    } else {
        Outcome::Unresolved
    }
}
