//! Four-valued evidence algebra. Contract: `GR00-MATH-CONTRACT-V01.md` section 1-2.

/// Evidence as two independent flags. `pos`: positive support admitted.
/// `neg`: refutation admitted. Neither flag implies the other.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct Evidence {
    pub pos: bool,
    pub neg: bool,
}

impl Evidence {
    pub const UNKNOWN: Evidence = Evidence {
        pos: false,
        neg: false,
    };
    pub const SUPPORTED: Evidence = Evidence {
        pos: true,
        neg: false,
    };
    pub const REFUTED: Evidence = Evidence {
        pos: false,
        neg: true,
    };
    pub const BOTH: Evidence = Evidence {
        pos: true,
        neg: true,
    };

    pub const fn new(pos: bool, neg: bool) -> Self {
        Evidence { pos, neg }
    }

    pub const fn not(self) -> Self {
        Evidence {
            pos: self.neg,
            neg: self.pos,
        }
    }

    pub const fn and(self, other: Self) -> Self {
        Evidence {
            pos: self.pos && other.pos,
            neg: self.neg || other.neg,
        }
    }

    pub const fn or(self, other: Self) -> Self {
        Evidence {
            pos: self.pos || other.pos,
            neg: self.neg && other.neg,
        }
    }

    pub const fn label(self) -> &'static str {
        match (self.pos, self.neg) {
            (false, false) => "UNKNOWN",
            (true, false) => "SUPPORTED",
            (false, true) => "REFUTED",
            (true, true) => "BOTH",
        }
    }
}
